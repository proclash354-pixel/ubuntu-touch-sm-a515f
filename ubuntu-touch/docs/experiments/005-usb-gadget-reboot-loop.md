# 005 - reboot loop: a container out of inodes and a gadget with two owners

Date: 2026-09-20. Image: kernel 4.14.150, Halium 13.

## Symptom

After enabling `CONFIG_USB_CONFIGFS_MASS_STORAGE` and the narrowed SELinux
stubs, the device showed nothing on screen, did not appear on USB, and
rebooted. Boots in the journal lasted 11 and 30 seconds.

## Two unrelated defects

### 1. The Android image ran out of inodes

```
lxc-start: android: lxc_rootfs_init: 380 No space left on device
           - Failed to pin rootfs
lxc-start: android: __lxc_start: 2090 Failed to handle rootfs pinning
```

There was free space:

```
/dev/block/loop0  459M  409M   50M  90% /tmp/ar
/dev/block/loop0  Inodes 2752 IUsed 2752 IFree 0 IUse% 100%
```

Zero free inodes. LXC creates a file inside the rootfs when starting (rootfs
pinning), which needs an inode, not blocks.

The cause was our own build script: the GSI image is full, and we grew it with
`truncate` + `resize2fs`. `resize2fs` adds blocks but never extends the ext4
inode table, neither online nor offline. The first few added files (an fstab
and three `.rc` files) used up the remainder.

Fixed by `scripts/release/make-android-rootfs.sh`, which creates the
filesystem from scratch with `mkfs.ext4 -N 16384` and copies the contents in.
All the edits that used to be made by hand on the device moved there too.

Result: `Free inodes: 13673`, and `Started lxc-android-config.service`.

### 2. Samsung's UEVENT flow versus usb_moded

As soon as the container came up, the kernel crashed about 17 seconds in:

```
[16.789] ubports-usb-mod: configfs-gadget 13200000.dwc3: failed to start g1: -22
[17.612] WARNING drivers/usb/gadget/configfs.c:765 config_usb_cfg_unlink+0xa4
         ("Unable to locate function to unbind")
[17.617] Internal error: Accessing user space memory outside uaccess.h routines
         PC is at strcmp+0x88   LR is at config_usb_cfg_link+0x304
         strcmp <- check_symboliclink_change_mode <- config_usb_cfg_link
         <- configfs_symlink <- vfs_symlink2 <- SyS_symlinkat  (usb_moded)
```

Reading `drivers/usb/gadget/configfs.c` in this tree:

* `config_usb_cfg_link()` under `#ifdef CONFIG_USB_CONFIGFS_UEVENT` puts the
  function on `gi->linked_func` (line 721) rather than `cfg->func_list` as
  mainline does;
* the only code that moves them back is `functions_store()`, the
  `/sys/class/android_usb/android0/functions` attribute, which is written with
  strings like `"mtp,adb"` by the Android init and nothing else;
* `configfs_composite_bind()` checks `list_empty(&cfg->func_list)` and returns
  `-EINVAL` with
  `pr_err("Config %s/%d of %s needs at least one function.")`. That is the
  `failed to start g1: -22`.

usb_moded plays by mainline rules: it creates `configs/c.1`, links
`rndis.usb0` into it and writes the UDC. Its functions stay on `linked_func`
forever and the gadget never starts. It then removes the symlink -
`config_usb_cfg_unlink()` looks for the function on `cfg->func_list`, does not
find it (WARNING) - and on the next link
`check_symboliclink_change_mode()` walks `cfg->string_list` and hands `strcmp`
a garbage pointer.

Fixed by disabling `CONFIG_USB_CONFIGFS_UEVENT`. The option does not turn off
cleanly - several places use declarations from inside its `#ifdef` - which is
what `kernel/patches/0003-usb-gadget-build-without-configfs-uevent.patch`
addresses. A sixth site, `f_ss_mon_gadget.c`, is handled by disabling
`CONFIG_USB_CONFIGFS_F_SS_MON_GADGET` instead.

## Separately: the vendor drives the same gadget

`/vendor/etc/init/init.exynos9611.usb.rc` creates `/config/usb_gadget/g1` on
`on init`, with its own `configs/b.1`, the string `"Conf 1"` and symlinks for
`ffs.adb`, `ffs.mtp`, `acm.0`, `uts.0`, `conn_gadget.0`, `ss_mon.0`. usb_moded
builds `configs/c.1` in the same `g1`. Two owners of one gadget is a race
regardless of the kernel, so that `.rc` is replaced with an empty file through
the container mount hook.

The A50 port does the same; there the symptom was different -
`f_conn_gadget.c` calls `misc_register()` on a static `miscdevice` with no
already-registered guard, making `misc_list` circular so that any misc-device
open hangs.

## What this does not explain

The display. The Mir graphics probe returned priority 0 in boots where the
container never started at all, so that measurement was taken under invalid
conditions and proves nothing. Repeat once the device stops rebooting - see
[006](006-display.md).

## Method note

The first comment in `40-usb-gadget.config` blamed `failed to start g1: -22`
on the missing `mass_storage` function. That was a guess from two adjacent log
lines, not analysis. The real cause only appeared on reading
`configfs_composite_bind()`. A `-22` from configfs-gadget does not name its
own cause - the `pr_err` one level up does, and that is what should have been
looked at.

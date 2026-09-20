# 002 - why halium-initramfs crashes the kernel

Date: 2026-09-19. Follows [001](001-first-boot.md), which showed the kernel is
fine and the initramfs is not.

## Getting a trace out

The kernel console is useless here: on panic the handler recurses over its own
backtrace and fills the whole 512 KB `console-ramoops` within seconds,
overwriting everything earlier. A bigger buffer does not help - the recursion
is unbounded. `dmesg-ramoops-0.enc.z` is encrypted by Samsung and unreadable.

The channel that works is **`pmsg`**: a separate 512 KB ramoops area, writable
from userspace, surviving reboot and untouched by the panic.
`CONFIG_PSTORE_PMSG=y` is set and `/dev/pmsg0` exists.

The debug initramfs adds, inside `init` and **right after it mounts devtmpfs
itself**:

```sh
exec 2>/dev/pmsg0
set -x
```

Two traps on the way, each costing one reflash:

* **With an initramfs the kernel does not mount `/dev` itself.**
  `devtmpfs_mount()` is called from `prepare_namespace()`, which is not on the
  initramfs path, so `CONFIG_DEVTMPFS_MOUNT=y` is irrelevant. A wrapper around
  `init` did not work because `/dev/pmsg0` did not exist yet. The redirect has
  to go inside `init`, after its own `mount -t devtmpfs`.
* **`scripts/halium:452` does `exec &>/dev/kmsg`**, taking stderr with it and
  cutting the trace off right before the interesting part. For the debug build
  it was changed to `exec >/dev/kmsg`.

## What actually happens

```
mount: mounting /dev on /root/dev failed: No such file or directory
run-init: current directory on the same filesystem as the root
+ panic No init found. Try passing init= bootarg.
+ /scripts/panic/telnet
mkdir: can't create directory '/config/usb_gadget/g1/functions/rndis_bam.rndis'
ln: /config/usb_gadget/g1/configs/c.1/rndis.usb0
sh: write error: Invalid argument
ifconfig: SIOCSIFADDR: No such device
```

1. There is no `rootfs.img` on `/data`, so `/root` stays empty and `run-init`
   finds no `/sbin/init`.
2. The initramfs calls `panic "No init found"`.
3. The `scripts/panic/telnet` handler tries to bring up USB networking through
   configfs.
4. **That is where the kernel hits `BUG()`** - the panic at 17 seconds from
   experiment 001, with a `panic -> die -> bug_handler -> brk_handler` trace.
   `oops=panic` in the bootloader command line turns any oops into a panic.

## Two independent conclusions

### A missing rootfs is not a defect

It had not been built yet. With a `rootfs.img` on `/data` the panic branch is
never reached.

### The panic handler crashing the kernel is a real defect

It removes the debug channel on every failed boot, so it has to be dealt with
regardless of the rootfs.

The reason the gadget fails is visible too: the script first tries
**`rndis_bam`**, a Qualcomm function that does not exist on Exynos, then
`rndis.usb0`, also absent, then writes to configfs and gets `Invalid
argument`.

The Sailfish port for this device recorded the same ("the gadget panics this
kernel") and solved it by patching the init script to use Samsung's legacy
**`android_usb`** interface instead of configfs.

## Other findings

* `/data` was formatted by TWRP as **f2fs**, while `scripts/halium` expects
  ext4: it mounts without `-t` and then runs `e2fsck -y` on the same
  partition. Execution never got that far, but it would have been the next
  problem.
* `load_kernel_modules` runs `cat modules.load`, and no such file exists in
  the initramfs - a harmless error, not a crash. There are no modules there at
  all.
* Board: `Samsung A51 EUR OPEN REV01 based on Exynos9611 (DT)` - REV01, which
  means the Richtek RT5510 amplifier, matching the DTBO analysis.

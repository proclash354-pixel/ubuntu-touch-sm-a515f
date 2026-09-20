# Kernel

## Source

Pinned in `kernel/source.lock`:

| | |
|---|---|
| repository | `LineageOS/android_kernel_samsung_universal9611` |
| branch | `lineage-20` |
| commit | `9850a8e91d062bb23652fbb8c86eb2c26d43f198` |
| version | Linux 4.14.150 |
| defconfig | `vendor/a51-aosp_defconfig` |
| toolchain | `clang-r450784e`, provided by the Halium build tools |

`PLATFORM_VERSION=12` is hardcoded in the tree's Makefile (line 489) and
cannot be overridden from the environment.

`build/prepare-kernel-tree.sh` resets the tree to the pin, applies every patch
from `kernel/patches/` and copies every fragment from `kernel/config/` into
the tree's `kernel/configs/`, where the defconfig machinery picks them up.

## Patches

**0001 - binderfs major/minor as `__u32`.** Mainline declares them that way;
the Samsung tree does not, and binderfs fails to build.

**0002 - restore the Bluetooth HCI socket layer.** Samsung gutted it; without
the restore, `CONFIG_BT` cannot be enabled.

**0003 - build with `CONFIG_USB_CONFIGFS_UEVENT` disabled.** See below.

## Config fragments

Listed in `deviceinfo_kernel_defconfig` of the Ubuntu Touch repository, in
this order after the defconfig.

### 10-halium-ut.config

The baseline Halium/Ubuntu Touch requirements: SysV IPC, fhandle, devtmpfs,
autofs4, VT (without framebuffer console), Unix98 PTYs and the loop device.

`CONFIG_CMDLINE` carries `console=tty0`, `loop.max_part=7` and
`systemd.unified_cgroup_hierarchy=0`. It has to be built into the kernel
because **S-Boot on this device ignores the command line from the boot image
header** - verified by comparing the header against a live `/proc/cmdline`.

`systemd.unified_cgroup_hierarchy=0` switches systemd to cgroup v1. On this
4.14 kernel cgroup v2 exposes only `io` and `memory`; the `cpu` controller
arrived in 4.15 and `cpuset` in 5.0. Worse, the cgroup v2 device controller is
implemented with eBPF and needs `BPF_PROG_QUERY`, which is also 4.15, so
containers do not start at all:

    runc create failed: unable to start container process:
    error setting cgroup config for procHooks process:
    bpf_prog_query(BPF_CGROUP_DEVICE) failed: invalid argument

On cgroup v1 the device controller is the classic one and `cpu`/`cpuset` work.
The Android LXC container tolerates both; on v2 it was already logging
`cgroup2_devices: Failed to load bpf program`, so its device controller was
not working there either.

### 20-bluetooth.config

Bluetooth stack plus `CONFIG_BT_HCIVHCI` and `CONFIG_RFKILL=y` (built in, not
a module). **Not currently enabled** in `deviceinfo_kernel_defconfig`;
`bluebinder` restart-storms without it, which is why the port ships a drop-in
that stops the restarts.

### 30-containers.config

`CONFIG_VETH`, `CONFIG_BRIDGE`, `CONFIG_NETFILTER_XT_TARGET_CHECKSUM` and
`CONFIG_USER_NS`.

`CONFIG_USER_NS` was initially left off, copied from a note in another port.
`upower` then failed with `217/USER`. The lesson stands on its own: a config
note from a different port is only valid if its userspace matches.

### 40-usb-gadget.config

Disables `CONFIG_USB_CONFIGFS_UEVENT` and enables the `mass_storage` and `ecm`
gadget functions.

Samsung rewrote `drivers/usb/gadget/configfs.c` under that option:
`config_usb_cfg_link()` puts the function on `gi->linked_func` instead of
`cfg->func_list`, and only `functions_store()` - fed from
`/sys/class/android_usb/android0/functions`, which only the Android init
writes - moves it back. `configfs_composite_bind()` then always sees an empty
`cfg->func_list` and returns `-EINVAL`:

    configfs-gadget 13200000.dwc3: failed to start g1: -22

and the following unlink/link pair crashes the kernel in `strcmp` inside
`check_symboliclink_change_mode`. With `usb_moded`, which uses configfs the
mainline way, USB can never work while this option is on. Patch 0003 makes the
tree build with it off; `CONFIG_USB_CONFIGFS_F_SS_MON_GADGET` is disabled
along with it.

`CONFIG_USB_CONFIGFS_MASS_STORAGE` is needed because `usb_moded` starts in
charging mode, which requires the `mass_storage` function; when it is missing,
usb_moded abandons every mode including rndis and adb.

### 50-docker.config

The options `contrib/check-config.sh` from moby reports as missing:
`CGROUP_DEVICE`, `CGROUP_PIDS`, `POSIX_MQUEUE`,
`NETFILTER_XT_MATCH_ADDRTYPE`, `NETFILTER_XT_MATCH_IPVS`, `IP6_NF_NAT`,
`IP6_NF_TARGET_MASQUERADE`. Everything else Docker needs - namespaces,
seccomp, netfilter, bridge, veth, `USER_NS`, `OVERLAY_FS` for overlay2 - is
already present.

## Boot image

Header version 2, page size 2048, board `SRPSG30B008KU`.

The DTB in this device's boot image is wrapped in a `dt_table`. The Halium
build tools call `python2 mkdtboimg.py`, and Ubuntu 24.04 has no python2 at
all, so `build/mk-dt-table.py` does it instead. Its `--verify-against` compares
the generated header and entry fields with the `dt_table` from the stock boot
image of firmware `A515FXXU8HWI1`: `custom0 = 0x00000000`,
`custom1 = 0x000000ff`.

`build/check-boot-image.sh` refuses an image larger than the boot partition.
`dd` would not report an error - it would silently truncate the image and the
device would not boot.

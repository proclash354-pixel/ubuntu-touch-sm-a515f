# Samsung Galaxy A51 (SM-A515F, `a51`) - device facts

Everything here was read from one physical phone (serial `R58N75ADBBE`).
Each item carries its provenance:

* **[V]** verified - read from this device, or from an image this device
  actually runs
* **[C]** convention - taken from upstream (LineageOS, pmaports, another
  port) and not yet checked here
* **[?]** unverified - a guess. Treat as a bug until confirmed.

First capture: 2026-09-19. Partition backups: `backups/as-found-2026-09-19/`.

---

## Identification

| | |
|---|---|
| [V] Model | SM-A515F (`ro.boot.em.model`) |
| [V] Codename | `a51`, vendor product name `a51nsxx` |
| [V] SoC | Exynos 9611, `ro.boot.hardware=exynos9611`, `ro.board.platform=universal9611` |
| [V] RAM | `MemTotal: 5 705 220 kB` - the **6 GB** variant (`ro.boot.dram_info=01,06,01,6G`) |
| [V] Board revision | `ro.boot.revision=6` |
| [V] Region | `sales_code=SER`, `region1=EUR region2=OPEN` |
| [V] SKU | `hcesim` (NFC: HCE + SIM) |
| [V] Display | 1080x2400, reported by Mir as `Output 1: LVDS connected` |

## Firmware as found

```
[V] ro.boot.bootloader              A515FXXU8HWI1        bootloader revision 8
[V] ro.vendor.build.fingerprint     samsung/a51nsxx/a51:13/TP1A.220624.014/A515FXXU8HWI1:user/release-keys
[V] ro.vendor.build.version.release 13    (SDK 33)
[V] ro.vendor.build.date            Thu Sep 21 13:26:04 +07 2023
```

**[V] Downgrading to Android 11 is impossible.** Samsung refuses to flash
binaries with a lower revision. Android 11 firmware for the A51 carries
revision 4-5, this unit is fused at 8, so Odin answers `SW REV CHECK FAIL`.
That is why the port is built on **Halium 13 with the stock Android 13
vendor** rather than Halium 11.

## Bootloader and security state

```
[V] ro.boot.vbmeta.device_state   unlocked
[V] ro.boot.verifiedbootstate     orange
[V] ro.boot.veritymode            disabled
[V] ro.boot.vbmeta.avb_version    1.1
[V] ro.boot.warranty_bit          1        (Knox tripped)
[V] ro.boot.dynamic_partitions    true
[V] ro.boot.dtbo_idx              2
```

### [V] S-Boot IGNORES the cmdline from the boot image header

Established by direct experiment, not inherited from the A50 port:

* the header of the running `recovery.img` (TWRP) contains
  `cmdline = 'androidboot.hardware=exynos9611 buildvariant=eng'`;
* the live `/proc/cmdline` **does not contain `buildvariant=eng`**.
  `androidboot.hardware=exynos9611` is there, but S-Boot supplies that itself.

**Consequence:** anything that must reach the kernel command line has to be
compiled into `CONFIG_CMDLINE` (with `CMDLINE_EXTEND`). Passing it through
`mkbootimg --cmdline` silently does nothing. Always verify with a live
`cat /proc/cmdline`.

### [V] What S-Boot supplies by itself (excerpt)

```
root=/dev/ram0 androidboot.boot_devices=13520000.ufs console=ram loglevel=4
printk.devkmsg=on consoleblank=0 oops=panic firmware_class.path=/vendor/firmware
androidboot.selinux=enforcing androidboot.hardware=exynos9611
androidboot.dtbo_idx=2 androidboot.revision=6 androidboot.serialno=R58N75ADBBE
androidboot.veritymode=disabled androidboot.vbmeta.device_state=unlocked
snd_soc_core.pmdown_time=1000 s3cfb.bootloaderfb=0xca000000 lcdtype=8388739
```

Note `console=ram` rather than tty0, `firmware_class.path` already set, and
`androidboot.selinux=enforcing` coming from the bootloader.

## Partitions

UFS, platform path `/dev/block/platform/13520000.ufs/by-name/`.
`/dev/block/by-name/` symlinks are present.

| Partition | Node | Bytes | Note |
|---|---|---:|---|
| [V] boot | `/dev/block/sda12` | **61 865 984** | matches LineageOS `BOARD_BOOTIMAGE_PARTITION_SIZE` |
| [V] recovery | `/dev/block/sda13` | 71 106 560 | currently TWRP |
| [V] dtbo | `/dev/block/sda10` | 8 388 608 | |
| [V] super | `/dev/block/sda25` | 6 836 715 520 | dynamic, matches `BOARD_SUPER_PARTITION_SIZE` |
| [V] userdata | `/dev/block/sda32` | 119 491 526 656 | ~111 GiB |
| [V] metadata | `/dev/block/sda24` | 33 554 432 | |
| [V] vbmeta | `/dev/block/sda22` | 65 536 | |
| [V] vbmeta_samsung | `/dev/block/sda23` | 65 536 | |
| [V] misc | `/dev/block/sda18` | 1 048 576 | |
| [V] cache | `/dev/block/sda28` | 209 715 200 | |
| [V] param | `/dev/block/sda3` | 8 388 608 | |
| [V] up_param | `/dev/block/sda4` | 8 388 608 | boot logo |
| [V] efs | `/dev/block/sda1` | 20 971 520 | modem calibration |
| [V] cpefs | `/dev/block/sdd1` | - | |

### [V] Dynamic partitions work in TWRP

`/dev/block/mapper/{system,vendor,product,odm}` map to `dm-0..dm-3` and are
already set up by recovery. `vendor` mounts as ext4, not erofs.

The port therefore mounts `/vendor` from `/dev/block/mapper/vendor`. The
fstab in this directory names the devices so that their basenames match the
ext4 volume labels, because the initramfs resolves each entry by the last
path component through `/dev/disk/by-label`.

### [V] `/data` must be ext4

Ubuntu Touch needs an unencrypted, ext4 `/data`. As found it was f2fs and was
reformatted.

## Boot image

### [V] Header geometry

```
header_version   2
page_size        2048
kernel_addr      0x10008000
ramdisk_addr     0x11000000
second_addr      0x00000000   (second_size = 0)
tags_addr        0x10000100
dtb_addr         0x10000000
```

With `base=0x10000000` these give the LineageOS offsets: kernel `0x00008000`,
ramdisk `0x01000000`, tags `0x00000100`.

### [V] The DTB lives inside the boot image as its own section

Not inside `Image` (as on the A50) and not as `second`. The section is wrapped
in a `dt_table` (magic `d7b7ab1e`).

### [V] `custom0`/`custom1` in the `dt_table`, from the stock image

Three sources disagreed; unpacking stock firmware `A515FXXU8HWI1`
(AP -> `boot.img.lz4` -> `boot.img`) settled it:

| Source | custom0 | custom1 |
|---|---|---|
| **stock `boot.img`** | `0x00000000` | **`0x000000ff`** |
| pmaports `exynos9611.cfg` | `0x00000000` | `0x000000ff` - matches |
| LineageOS BoardConfig | `0x00000000` | `0xff000000` |
| `recovery.img` (TWRP) | `0x00000000` | `0xff000000` |

pmaports was right. Images built with `0xff000000` did boot, so the field is
not fatal, but matching stock is safer.

### [V] `recovery_dtbo` is zero in the stock boot image

This confirms the diagnosis from experiment 001: a `recovery_dtbo` section in
the `boot` partition breaks booting, because on the normal path S-Boot
computes the DTB offset without accounting for it. Repacking TWRP without
that section makes it boot from `boot`.

### [V] The `SEANDROIDENFORCE` tail IS present

**Correction.** An earlier version of this file said the opposite. That
conclusion came from `recovery.img` (TWRP) and from a Sailfish image found on
the device - neither of which is a stock boot image, so the basis was wrong.
The stock `boot.img` from `A515FXXU8HWI1` does contain the string, so
`deviceinfo_bootimg_tailtype="SEAndroid"` should be set.

Images without the tail still boot, so S-Boot does not require it while the
bootloader is unlocked.

### [V] Board name in the header: `SRPSG30B008KU`

From the stock boot image. TWRP carries `SRPSG30B004RU`, which is the name of
its own build, not a property of the device.

### [V] Command line in the stock boot image

```
androidboot.selinux=permissive androidboot.selinux=permissive loop.max_part=7
```

The repetition is not a typo - it really is there twice, and pmaports records
the same. S-Boot ignores this string anyway; only `CONFIG_CMDLINE` matters.

### [V] The partition truncates silently

61 865 984 bytes. `dd` does not fail on a larger image - it truncates it and
the device simply does not boot. The packer must check the size itself.

## DTBO

[V] The dumped `dtbo.img` holds 4 entries, page size 2048.

| # | size | custom0 | custom1 | amplifier in the overlay |
|---|---:|---|---|---|
| 0 | 118 088 | 0x00000000 | 0x00000000 | RT5510 |
| 1 | 117 672 | 0x00000001 | 0x00000002 | RT5510 |
| 2 | 119 480 | 0x00000003 | 0x00000006 | RT5510 |
| 3 | 121 544 | 0x00000007 | 0x000000ff | RT5510 + TAS2562 |

This matches `a51.cfg` from pmaports/LineageOS.

**[V] The bootloader selects entry 2** (`androidboot.dtbo_idx=2`), that is
`exynos9611-a51_eur_open_03.dtbo`, which declares a **Richtek RT5510**, not a
TI TAS2562. Audio work should follow the RT5510 branch.

## Audio

**[V] The audio HAL is 32-bit only**, exactly as on the A50.

```
/vendor/lib/hw/audio.primary.exynos9611.so     100 600 bytes   present
/vendor/lib64/hw/audio.primary.exynos9611.so                   MISSING
/vendor/lib64/hw/audio.primary.default.so       11 408 bytes   AOSP stub only
```

A 64-bit audio server cannot load the real HAL and silently falls back to the
stub, which returns a stream with an empty operation table. That does not look
like an error - there is simply no sound.

[V] `/vendor/etc/` carries two routing files: `mixer_paths.xml` and
`mixer_paths_ti.xml` (the latter is for the TAS2562 and is not used here).

## Traces of multidisabler: zero-length files in /vendor

multidisabler truncates files instead of deleting them, and that is not the
same thing. [V] As of 2026-09-20 these are zero bytes:

    /vendor/etc/fstab.exynos9611
    /vendor/etc/fstab.ramplus
    /vendor/etc/fs_config_files
    /vendor/etc/fs_config_dirs
    /vendor/etc/selinux/selinux_denial_metadata
    /vendor/etc/wifi/mx
    /vendor/etc/vintf/manifest/vaultkeeper_manifest.xml

The last one cost the most time. libvintf cannot parse an empty XML file, and
a failure in **any** fragment makes `VintfObject::GetDeviceHalManifest()`
return nullptr for the whole manifest. hwservicemanager then answers EMPTY to
`getTransport` for every vendor HAL and HIDL refuses them all - including the
gralloc mapper, which is why there was no display. Full analysis in
`ubuntu-touch/docs/experiments/006-display.md`.

`/vendor/etc/vintf/manifest.xml` itself was also zeroed and was restored from
stock firmware.

Worth running on any device that has been through multidisabler:

    find /vendor -size 0 -type f

## Graphics

* [V] The kernel is 4.14, which predates dma-buf heaps, so legacy ION
  (`/dev/ion`) is the only buffer allocator Mali's gralloc has - and the node
  is created `0600 root:root`. Anything touching graphics as a non-root user
  trips over this; the greeter failed with `buffer allocation failed`.
* [V] The only mapper is `android.hardware.graphics.mapper@2.1`, passthrough,
  `/vendor/lib64/hw/android.hardware.graphics.mapper@2.0-impl-2.1.so`.
* [V] QtWebEngine does not deliver a frame through GPU compositing on this
  hybris + Mali stack; pages render blank until
  `QtWebEngineNoGpuCompositing` is set in deviceinfo.

## USB

* [V] `CONFIG_USB_CONFIGFS_UEVENT` in this tree is **not** the ordinary AOSP
  option. Samsung rewrote `drivers/usb/gadget/configfs.c` under it so that a
  configfs gadget can only be assembled through
  `/sys/class/android_usb/android0/functions`. That is incompatible with
  usb_moded and crashes the kernel. See `halium/docs/kernel.md`.
* [V] `/vendor/etc/init/init.exynos9611.usb.rc` creates the same `g1` gadget
  that usb_moded does, and has to be neutralised inside the container.
* [V] usb_moded decides at startup whether a PC is attached and never
  re-evaluates; without `-f` it stays in charging mode
  (`SAMSUNG File-Stor Gadget`).

## What was on the device before

[V] The `boot` partition held a **hybris-boot from the Sailfish OS port for
the a51**:

```
Linux version 4.14.150-Grass@759221b16f (kotoxik@192.168.100.24)
  clang 14.0.6, #9 SMP PREEMPT Sun Aug 23 03:20:08 UTC 2026
initramfs: Mer Boat Loader, DEFAULT_OS=sailfishos, DATA_PARTITION=/dev/sda32
```

**[V] That system did not work on this unit: it hung on the splash screen
with its rootfs installed.** The owner then reformatted `/data` and the image
was deleted.

What follows from that, and what does not:

* **Follows:** S-Boot accepted the image and handed over control. There was no
  bootloop and no refusal, so the header geometry is acceptable to the
  bootloader.
* **Does not follow:** that the kernel kept running. A frozen splash screen
  cannot distinguish "kernel alive, userspace stuck" from "kernel died early",
  because hybris-boot never touches the screen.

[V] Recovery is TWRP, kernel `4.14.113-Grass@242f8e91ca`, built 2023-08-28.
It is the one image this device is known to run, which is why the early facts
were read from it.

## Sources

* `backups/as-found-2026-09-19/` - partition images plus `SHA256SUMS`
* `vendor-reference/` - `build.prop`, `vintf/`, `mixer_paths*.xml`,
  `fstab.exynos9611`, `audio_policy_configuration.xml` taken from `/vendor`

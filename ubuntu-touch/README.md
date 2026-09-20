# Ubuntu Touch port

Ubuntu Touch port for the Samsung Galaxy A51 (SM-A515F, `a51`).

Base: Halium 13 with the stock Android 13 vendor, Ubuntu Touch 26.04-1.x.
The device-agnostic half - kernel pin, patches, device facts - lives in
`../halium`.

## Status

Working: display, touch input, shell and app launching, on-screen keyboard,
Wi-Fi, USB (RNDIS, ssh over it), Docker.

Not working yet: telephony (RIL does not connect), Bluetooth (`CONFIG_BT` is
not enabled in the kernel), audio, GPS, fingerprint.

## Layout

    deviceinfo              build configuration for the Halium build tools
    gsi.lock                pinned Halium GSI build and its sha256
    overlay/system/         files copied into the rootfs image
    scripts/build.sh        kernel and boot image
    scripts/release/        image assembly and installation
    docs/                   what was measured, and why each workaround exists

## Building

    halium/scripts/workspace/mount-build.sh
    scripts/build.sh
    sudo scripts/release/build-rootfs-image.sh \
        --device-tarball /mnt/a51-build/port/out/device_a51.tar.xz --devel

`scripts/build.sh` runs the Halium build tools twice: the first pass compiles
the kernel, then `halium/build/mk-dt-table.py` wraps the DTB, and the
second pass produces the boot image **and the device tarball**. The second
pass must not use `-k`: that flag means kernel-only and skips the tarball, so
nothing from `overlay/` would reach the device. The script fails if the
tarball contains no overlay entries.

`build-rootfs-image.sh` assembles the rootfs image from the Ubuntu Touch
rootfs, the pinned GSI, the device tarball and a version tarball, then:

* rebuilds the Android container image with a sane inode count
  (`make-android-rootfs.sh`);
* installs compatibility SONAMEs that preinstalled clicks need
  (`install-compat-libs.sh`);
* installs packages missing from the stock rootfs, including the browser and
  Docker (`install-extra-packages.sh`).

## Installing

End users install a single flashable zip from TWRP; the procedure is in
[docs/install.md](docs/install.md). Build everything - kernel, images, zip and
checksums - with one command:

    scripts/ci/build-release.sh

or repackage an existing release directory with:

    scripts/release/make-flashable-zip.sh /mnt/a51-build/out/release-YYYYMMDD

For development, with the device in TWRP:

    scripts/release/install-to-device.sh --boot /mnt/a51-build/out/boot-a51.img

This pushes `rootfs.img` and `android-rootfs.img` with checksum verification,
installs the ssh key onto the data partition and writes the boot partition.

## Documentation

`docs/install.md` is the end-user installation guide.
`docs/system-tweaks.md` explains every file under `overlay/` - what it does
and what breaks without it. `docs/ci.md` describes the build workflow.
`docs/experiments/` records the diagnoses in the order they were made.

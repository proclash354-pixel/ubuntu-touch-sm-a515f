# Device base

Device-agnostic base for the Samsung Galaxy A51 (SM-A515F, `a51`,
Exynos 9611) Ubuntu Touch port: kernel pin, patches, config fragments,
device facts and the scripts that talk to the device.

The Ubuntu Touch side lives in `../ubuntu-touch`.

## Layout

    build/                 host-side build helpers
    device/samsung-a51/    facts and files specific to this device
    docs/                  build environment and kernel notes
    kernel/                source pin, patches, Kconfig fragments
    scripts/device/        operations against a device in TWRP
    scripts/workspace/     the ext4 build container

## Why a build container

Kbuild refuses any path containing a space:

    Makefile:128: main directory cannot contain spaces nor colons

This project normally lives under a path that has one, so
`scripts/workspace/mount-build.sh` creates a sparse ext4 image and mounts it
at `/mnt/a51-build`. Everything that kbuild touches happens inside it.

## Kernel

Pinned in `kernel/source.lock` to a LineageOS `lineage-20` commit of
`android_kernel_samsung_universal9611` (Linux 4.14.150). Patches in
`kernel/patches/` and Kconfig fragments in `kernel/config/` are applied by
`build/prepare-kernel-tree.sh`. See `docs/kernel.md`.

## Device facts

`device/samsung-a51/device-facts.md` records what was measured on the actual
phone: partition layout, bootloader behaviour, HAL quirks. Anything stated
there was verified on hardware, not inferred from other ports.

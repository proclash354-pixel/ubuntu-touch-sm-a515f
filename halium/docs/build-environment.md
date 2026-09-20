# Build environment

## Host

Ubuntu 24.04 or newer, x86_64. Required packages:

    build-essential bc bison flex libssl-dev libelf-dev python3 \
    e2fsprogs android-sdk-platform-tools heimdall-flash curl git xz-utils

`libssl-dev` is not optional: without it the kernel build dies inside
`scripts/extract-cert.c`, and the failure looks like a broken kernel tree
rather than a missing header.

## The build container

    halium/scripts/workspace/mount-build.sh

Creates a sparse ext4 image and mounts it at `/mnt/a51-build`, then creates a
`build` symlink in the project directory. The script refuses a mount point
whose path contains a space or a colon, because kbuild does.

Everything the build produces lives inside the container:

    /mnt/a51-build/port/     halium-generic-adaptation-build-tools workspace
    /mnt/a51-build/cache/    downloaded rootfs and GSI tarballs
    /mnt/a51-build/out/      finished images
    /mnt/a51-build/refs/     reference repositories

Unmount with `scripts/workspace/umount-build.sh`.

    halium/scripts/workspace/clean-build.sh [--yes]

Deletes everything in the container except the kernel tree, the port
workspace, the tools, the caches and `out/release-*`. It lists what it would
remove and does nothing without `--yes`, and it refuses to run while anything
inside the container is still mounted.

## Device access

All device scripts expect the phone in TWRP with `adb get-state` returning
`recovery`.

Flashing over Odin has one non-obvious constraint: **one Odin session per
Download-mode entry**. A `heimdall print-pit` consumes the session, and the
next command in the same session fails with "Protocol initialisation failed".
The command you actually want must be the first one after entering Download
mode.

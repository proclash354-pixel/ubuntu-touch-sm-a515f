#!/bin/bash
# See device/samsung-a51/device-facts.md

set -euo pipefail
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$HERE/kernel/source.lock"

IMG="${1:?usage: flash-boot.sh BOOT_IMAGE [reboot]}"
REBOOT="${2:-}"
[ -f "$IMG" ] || { echo "file not found: $IMG" >&2; exit 1; }

say() { printf '\n== %s\n' "$*"; }

state=$(adb get-state 2>/dev/null || true)
[ "$state" = "recovery" ] || { echo "device must be in TWRP (current state '$state')" >&2; exit 1; }

dev=$(adb shell "readlink -f /dev/block/by-name/boot" | tr -d '\r')
[ -n "$dev" ] || { echo "no boot partition on the device" >&2; exit 1; }
part_bytes=$(adb shell "cat /sys/class/block/\$(basename $dev)/size" | tr -d '\r')
part_bytes=$((part_bytes * 512))

say "device"
printf '  serial   %s\n' "$(adb get-serialno | tr -d '\r')"
printf '  partition %s  %s bytes\n' "$dev" "$part_bytes"

if [ "$part_bytes" -ne "$BOOT_PARTITION_BYTES" ]; then
    echo "REFUSING: boot partition is $part_bytes bytes, this port expects $BOOT_PARTITION_BYTES." >&2
    echo "         This is not an SM-A515F, or the partition layout was changed." >&2
    exit 1
fi

img_bytes=$(stat -c%s "$IMG")
img_sha=$(sha256sum "$IMG" | cut -d' ' -f1)
say "image"
printf '  %s\n  %s bytes (%s spare)\n  sha256 %s\n' \
    "$(basename "$IMG")" "$img_bytes" "$((part_bytes - img_bytes))" "$img_sha"

if [ "$img_bytes" -gt "$part_bytes" ]; then
    echo "REFUSING: image exceeds the partition by $((img_bytes - part_bytes)) bytes." >&2
    exit 1
fi

say "writing"
adb push "$IMG" /tmp/flash-boot.img >/dev/null
pushed=$(adb shell "sha256sum /tmp/flash-boot.img" | cut -d' ' -f1 | tr -d '\r')
[ "$pushed" = "$img_sha" ] || { echo "REFUSING: image was corrupted while pushing to the device" >&2; exit 1; }
echo "  pushed and verified"

adb shell "dd if=/tmp/flash-boot.img of=$dev bs=1048576 2>/dev/null; sync"
echo "  written"

say "reading the partition back"
back=$(adb shell "dd if=$dev bs=512 count=$(( (img_bytes + 511) / 512 )) 2>/dev/null | head -c $img_bytes | sha256sum" | cut -d' ' -f1 | tr -d '\r')
printf '  in partition %s\n  expected     %s\n' "$back" "$img_sha"

if [ "$back" != "$img_sha" ]; then
    echo >&2
    echo "REFUSING: partition contents do NOT match the image." >&2
    echo "         DO NOT REBOOT. Restore a known-good image first." >&2
    exit 1
fi
adb shell "rm -f /tmp/flash-boot.img"
echo "  match"

say "done"
if [ "$REBOOT" = "--reboot" ]; then
    echo "rebooting"
    adb reboot
else
    echo "device was NOT rebooted. When ready:  adb reboot"
fi

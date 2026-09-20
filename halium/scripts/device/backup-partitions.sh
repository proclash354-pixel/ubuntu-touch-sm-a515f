#!/bin/bash
# See docs/build-environment.md

set -euo pipefail

LABEL="${1:-$(date -u +%F)}"
OUT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)/backups/$LABEL"

state=$(adb get-state 2>/dev/null || true)
[ "$state" = "recovery" ] || { echo "device must be in TWRP (current state '$state')" >&2; exit 1; }

mkdir -p "$OUT"; cd "$OUT"
for p in boot recovery dtbo vbmeta vbmeta_samsung param up_param misc; do
    dev=$(adb shell "readlink -f /dev/block/by-name/$p" | tr -d '\r')
    [ -n "$dev" ] || { echo "  no $p partition, skipping"; continue; }
    sz=$(adb shell "cat /sys/class/block/\$(basename $dev)/size" | tr -d '\r')
    echo "  $p  $dev  $((sz/2)) KiB"
    adb exec-out "dd if=$dev bs=1048576 2>/dev/null" > "$p.img"
done
sha256sum *.img > SHA256SUMS
sha256sum -c SHA256SUMS >/dev/null && echo "checksums verified"
echo "done: $OUT"

#!/bin/bash
# See docs/build-environment.md

set -euo pipefail

OUT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/device/samsung-a51/vendor-reference"

state=$(adb get-state 2>/dev/null || true)
[ "$state" = "recovery" ] || { echo "device must be in TWRP (adb get-state = recovery, current state '$state')" >&2; exit 1; }

mkdir -p "$OUT"
cd "$OUT"

adb shell 'mountpoint -q /tmp/v || { mkdir -p /tmp/v; mount -o ro /dev/block/mapper/vendor /tmp/v; }'

for f in etc/vintf etc/mixer_paths.xml etc/mixer_paths_ti.xml \
         etc/fstab.exynos9611 etc/audio_policy_configuration.xml build.prop; do
    adb pull "/tmp/v/$f" . >/dev/null 2>&1 && echo "  $f" || echo "  SKIPPED $f"
done

adb shell 'cat /proc/cmdline' | tr ' ' '\n' | grep -v '^$' > proc-cmdline-as-seen-by-twrp.txt
adb shell 'getprop'                   > getprop-twrp.txt
adb shell 'ls -l /dev/block/by-name/' > partitions-by-name.txt

echo "done: $OUT"

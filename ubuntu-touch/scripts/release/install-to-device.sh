#!/bin/bash
# See README.md

set -euo pipefail
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PROJECT_HALIUM="$(cd "$HERE/../halium" && pwd)"
OUT="${A51_OUT_DIR:-/mnt/a51-build/out}"

BOOT_IMG=""
while [ $# -gt 0 ]; do
    case "$1" in
        --boot) BOOT_IMG="$2"; shift 2 ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done

say() { printf '\n== %s\n' "$*"; }

state=$(adb get-state 2>/dev/null || true)
[ "$state" = "recovery" ] || { echo "device must be in TWRP (current state '$state')" >&2; exit 1; }

say "checking /data"
adb shell 'mountpoint -q /data || mount -t ext4 /dev/block/sda32 /data' >/dev/null 2>&1 || true
fstype=$(adb shell "grep -w /data /proc/mounts | awk '{print \$3}'" | tr -d '\r')
[ "$fstype" = "ext4" ] || {
    echo "  /data is '$fstype', ext4 required." >&2
    echo "  Reformat: adb shell 'umount /data; mke2fs -t ext4 -m 0 -L data -F /dev/block/sda32'" >&2
    exit 1; }
printf '  ext4, %s free\n' "$(adb shell 'df -h /data | tail -1' | awk '{print $4}' | tr -d '\r')"

push_verified() {
    local src=$1 dst=$2
    [ -f "$src" ] || { echo "$src not found" >&2; exit 1; }
    local want; want=$(sha256sum "$src" | cut -d' ' -f1)
    printf '  %-22s %s bytes\n' "$(basename "$src")" "$(stat -c%s "$src")"
    adb push "$src" "$dst" >/dev/null
    local got; got=$(adb shell "sha256sum $dst" | cut -d' ' -f1 | tr -d '\r')
    [ "$got" = "$want" ] || { echo "  CHECKSUM MISMATCH for $dst" >&2; exit 1; }
    echo "    verified $want"
}

say "pushing images to /data"
push_verified "$OUT/rootfs.img"         /data/rootfs.img
push_verified "$OUT/android-rootfs.img" /data/android-rootfs.img

if [ -f "$OUT/ssh/authorized_keys" ]; then
    say "installing ssh key on /data"
    adb push "$OUT/ssh/authorized_keys" /data/.ak >/dev/null
    adb shell 'set -e
        for h in /data/system-data/root /data/user-data/phablet; do
            mkdir -p $h/.ssh
            cp /data/.ak $h/.ssh/authorized_keys
            chmod 700 $h/.ssh; chmod 600 $h/.ssh/authorized_keys
        done
        chown -R 0:0 /data/system-data/root/.ssh
        chown -R 32011:32011 /data/user-data/phablet/.ssh
        rm -f /data/.ak; sync'
    echo "  root and phablet"
fi

if [ -z "$BOOT_IMG" ]; then
    BOOT_IMG=$(ls -t "$OUT"/boot-a51-*.img 2>/dev/null | head -1 || true)
fi
[ -n "$BOOT_IMG" ] || { echo "no boot image found, pass --boot" >&2; exit 1; }

say "writing boot"
"$PROJECT_HALIUM/scripts/device/flash-boot.sh" "$BOOT_IMG"

say "done"
echo "  reboot with:  adb reboot"
echo
echo "  NOTE: do not press the power button while the device boots - logind"
echo "  treats a short press as a shutdown request and the system powers off."

#!/bin/bash
# See docs/experiments/005-usb-gadget-reboot-loop.md

set -euo pipefail
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PROJECT_HALIUM="$(cd "$HERE/../halium" && pwd)"
DEVICE_DIR="$PROJECT_HALIUM/device/samsung-a51"

SRC="${1:-}"
DST="${2:-}"
[ -f "$SRC" ] || { echo "source image not found: $SRC" >&2; exit 1; }
[ -n "$DST" ] || { echo "usage: make-android-rootfs.sh SRC.img OUT.img" >&2; exit 2; }
[ "$(id -u)" -eq 0 ] || { echo "root required (loop mounts)" >&2; exit 1; }

SIZE="${ANDROID_IMG_SIZE:-640M}"
INODES="${ANDROID_IMG_INODES:-16384}"

say() { printf '\n== %s\n' "$*"; }

SMNT="$(mktemp -d)"; DMNT="$(mktemp -d)"
cleanup() {
    mountpoint -q "$SMNT" && umount "$SMNT" || true
    mountpoint -q "$DMNT" && umount "$DMNT" || true
    rmdir "$SMNT" "$DMNT" 2>/dev/null || true
}
trap cleanup EXIT

LABEL="$(blkid -s LABEL -o value "$SRC" 2>/dev/null || true)"

say "creating a fresh ext4 ($SIZE, $INODES inodes)"
rm -f "$DST"
truncate -s "$SIZE" "$DST"
mkfs.ext4 -q -F -N "$INODES" ${LABEL:+-L "$LABEL"} "$DST"

say "copying GSI image contents"
mount -o ro,loop "$SRC" "$SMNT"
mount -o loop "$DST" "$DMNT"
cp -a "$SMNT/." "$DMNT/"
umount "$SMNT"

FSTAB="$DEVICE_DIR/fstab.exynos9611"
[ -f "$FSTAB" ] || { echo "$FSTAB not found" >&2; exit 1; }
cp "$FSTAB" "$DMNT/$(basename "$FSTAB")"

for rc in servicemanager hwservicemanager; do
    f="$DMNT/system/etc/init/$rc.rc"
    [ -f "$f" ] || { echo "$f not found" >&2; exit 1; }
    if grep -q 'libselinux_stubs.so' "$f"; then
        echo "  $rc.rc: stub already present"
    else
        tmp="$(mktemp)"
        awk -v svc="$rc" 'BEGIN{ins=0}
             {print}
             !ins && $1=="service" && $2==svc {
                 print "    setenv LD_PRELOAD libselinux_stubs.so"; ins=1 }' "$f" > "$tmp"
        cat "$tmp" > "$f"; rm -f "$tmp"
        grep -q '^    setenv LD_PRELOAD libselinux_stubs.so$' "$f" || {
            echo "failed to patch $f" >&2; exit 1; }
        echo "  $rc.rc: added setenv LD_PRELOAD"
    fi
done

sync
printf '  free space: %s, free inodes: %s\n' \
    "$(df -h --output=avail "$DMNT" | tail -1 | tr -d ' ')" \
    "$(df -i "$DMNT" | tail -1 | awk '{print $4}')"
umount "$DMNT"

e2fsck -f -y "$DST" >/dev/null 2>&1 || true
say "done"
ls -l "$DST"
sha256sum "$DST"

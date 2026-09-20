#!/bin/bash
# See docs/build-environment.md

set -euo pipefail

PROJECT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
IMG="$PROJECT/build.ext4"
MNT="${A51_BUILD_MNT:-/mnt/a51-build}"
LINK="$PROJECT/build"
SIZE="${BUILD_IMAGE_SIZE:-80G}"

case "$MNT" in
    *" "*|*:*) echo "ERROR: mount point '$MNT' contains a space or colon; kbuild refuses such paths" >&2; exit 1 ;;
esac

if [ ! -f "$IMG" ]; then
    echo "creating $IMG ($SIZE, sparse)"
    truncate -s "$SIZE" "$IMG"
    mkfs.ext4 -q -m 0 -L a51-build -E lazy_itable_init=1,lazy_journal_init=1 "$IMG"
fi

if mountpoint -q "$MNT"; then
    echo "already mounted: $MNT"
else
    sudo -S -p '' bash -c '
        set -e
        mkdir -p "$2"
        mount -o loop,noatime "$1" "$2"
        chown "$3:$4" "$2"
    ' _ "$IMG" "$MNT" "$(id -u)" "$(id -g)"
    echo "mounted: $MNT"
fi

if [ ! -L "$LINK" ]; then
    [ -e "$LINK" ] && { echo "ERROR: $LINK exists and is not a symlink" >&2; exit 1; }
    ln -s "$MNT" "$LINK"
    echo "symlink: build -> $MNT"
fi

t="$MNT/.mount-check"
rm -rf "$t"; mkdir -p "$t"
touch "$t/f"; chmod 750 "$t/f"; ln -s f "$t/l"
[ "$(stat -c %a "$t/f")" = "750" ] || { echo "ERROR: permissions are not preserved" >&2; exit 1; }
[ -L "$t/l" ] || { echo "ERROR: symlinks do not work" >&2; exit 1; }
rm -rf "$t"
echo "permission and symlink checks passed"

df -h "$MNT" | tail -1

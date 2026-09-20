#!/bin/bash
# See README.md
set -euo pipefail
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="${A51_OUT_DIR:-/mnt/a51-build/out}"
SRC="${1:-}"
[ -d "$SRC" ] || { echo "usage: make-flashable-zip.sh RELEASE_DIR" >&2; exit 2; }

for f in boot.img rootfs.img android-rootfs.img; do
    [ -f "$SRC/$f" ] || { echo "$SRC/$f not found" >&2; exit 1; }
done

NAME="ubuntu-touch-a51-$(date +%Y%m%d).zip"
ZIP="$OUT/$NAME"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

cp -a "$HERE/installer/META-INF" "$STAGE/"
chmod 755 "$STAGE/META-INF/com/google/android/update-binary"
for f in boot.img rootfs.img android-rootfs.img; do
    ln -s "$(readlink -f "$SRC/$f")" "$STAGE/$f"
done

rm -f "$ZIP"
( cd "$STAGE" && zip -r -1 -q "$ZIP" META-INF boot.img rootfs.img android-rootfs.img )

printf 'package: %s\n' "$ZIP"
printf 'size:    %s bytes\n' "$(stat -c%s "$ZIP")"
sha256sum "$ZIP"

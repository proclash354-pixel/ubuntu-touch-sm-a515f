#!/bin/bash
# See docs/ci.md
set -euo pipefail
export LC_ALL=C

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

BUILD="${A51_BUILD_DIR:-/mnt/a51-build}"
export A51_BUILD_DIR="$BUILD"
export A51_PORT_DIR="${A51_PORT_DIR:-$BUILD/port}"
export A51_REFS_DIR="${A51_REFS_DIR:-$BUILD/refs}"
export A51_OUT_DIR="${A51_OUT_DIR:-$BUILD/out}"
export A51_CACHE_DIR="${A51_CACHE_DIR:-$BUILD/cache}"
OUT="$A51_OUT_DIR"

RELEASE="${A51_RELEASE_DIR:-$OUT/release-$(date +%Y%m%d)}"
ROOTFS_ARGS=("$@")

say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
    sudo -n true 2>/dev/null || { echo "ERROR: passwordless sudo is required (loop mounts)" >&2; exit 1; }
    SUDO="sudo -E"
fi

mkdir -p "$OUT" "$A51_CACHE_DIR"

say "kernel, boot image and device tarball"
"$REPO/scripts/build.sh"

say "rootfs image"
$SUDO "$REPO/scripts/release/build-rootfs-image.sh" ${ROOTFS_ARGS[@]+"${ROOTFS_ARGS[@]}"}
# The root pass writes into $OUT; make sure $OUT is still ours to write to.
[ -z "$SUDO" ] || sudo chown "$(id -u):$(id -g)" "$OUT"

say "assembling $RELEASE"
mkdir -p "$RELEASE"
for f in boot.img rootfs.img android-rootfs.img; do
    [ -f "$OUT/$f" ] || { echo "ERROR: $OUT/$f was not produced" >&2; exit 1; }
    $SUDO mv "$OUT/$f" "$RELEASE/$f"
done
[ -z "$SUDO" ] || sudo chown -R "$(id -u):$(id -g)" "$RELEASE"
cp "$REPO/docs/install.md" "$RELEASE/INSTALL.md"

say "flashable package"
"$REPO/scripts/release/make-flashable-zip.sh" "$RELEASE"
mv "$OUT"/ubuntu-touch-a51-*.zip "$RELEASE/"

( cd "$RELEASE" && sha256sum ubuntu-touch-a51-*.zip boot.img rootfs.img android-rootfs.img > SHA256SUMS )

say "done"
ls -l "$RELEASE"
cat "$RELEASE/SHA256SUMS"
echo "$RELEASE" > "$OUT/.last-release"

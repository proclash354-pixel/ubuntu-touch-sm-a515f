#!/bin/bash
# See README.md and halium/docs/kernel.md

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="$(cd "$REPO/.." && pwd)"
HALIUM="$PROJECT/halium"
PORT="${A51_PORT_DIR:-/mnt/a51-build/port}"
REFS="${A51_REFS_DIR:-/mnt/a51-build/refs}"

case "$PORT" in
    *" "*|*:*)
        echo "ERROR: '$PORT' contains a space or colon; kbuild refuses such paths" >&2
        exit 1 ;;
esac
if [ -z "${A51_NO_BUILD_CONTAINER:-}" ]; then
    mountpoint -q "$(dirname "$PORT")" || {
        echo "ERROR: build container is not mounted. Run halium/scripts/workspace/mount-build.sh" >&2
        echo "       Set A51_NO_BUILD_CONTAINER=1 to build outside it, as CI does." >&2
        exit 1
    }
fi

say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }

[ "${1:-}" = "--clean" ] && { say "cleaning $PORT"; rm -rf "$PORT"; }

mkdir -p "$PORT/generated" "$PORT/out"
cp "$REPO/deviceinfo" "$PORT/deviceinfo"
for d in overlay ramdisk-overlay; do
    [ -d "$REPO/$d" ] && { rm -rf "${PORT:?}/$d"; cp -a "$REPO/$d" "$PORT/$d"; }
    if [ -d "$PORT/$d" ]; then
        find "$PORT/$d" -type d -exec chmod 755 {} +
        find "$PORT/$d" -type f -exec chmod 644 {} +
        find "$PORT/$d" -type f \( -name '*.sh' -o -path '*/user-environment-generators/*' \) \
            -exec chmod 755 {} +
    fi
done

if [ ! -d "$PORT/build" ]; then
    if [ -d "$REFS/hgabt" ]; then
        cp -r "$REFS/hgabt" "$PORT/build"
    else
        git clone https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools "$PORT/build"
    fi
fi

TMPDOWN="$PORT/workdir/downloads"
KERNEL_DIR="$TMPDOWN/android_kernel_samsung_universal9611"
KERNEL_OBJ="$TMPDOWN/KERNEL_OBJ"

say "preparing kernel tree (pin + patches + config fragments)"
mkdir -p "$TMPDOWN"
"$HALIUM/build/prepare-kernel-tree.sh" "$KERNEL_DIR"

rm -f "$PORT/deviceinfo.local"
say "pass 1: kernel"
( cd "$PORT" && ./build/build.sh -k -o out )

DTB="$KERNEL_OBJ/arch/arm64/boot/dts/exynos/exynos9610.dtb"
[ -f "$DTB" ] || { echo "ERROR: kernel built but $DTB is missing" >&2; exit 1; }

say "generating dt_table"
REF_DT="${A51_OUT_DIR:-/mnt/a51-build/out}/stock-dt-table-reference.img"
VERIFY=()
[ -f "$REF_DT" ] && VERIFY=(--verify-against "$REF_DT")
python3 "$HALIUM/build/mk-dt-table.py" "$DTB" "$PORT/generated/a51-dtb.img" \
    --page-size 2048 --custom0 0x00000000 --custom1 0x000000ff "${VERIFY[@]}"

cat > "$PORT/deviceinfo.local" <<'EOF'
deviceinfo_bootimg_prebuilt_dtb="generated/a51-dtb.img"
EOF

say "pass 2: boot image and device tarball"
( cd "$PORT" && ./build/build.sh -o out )

TARBALL="$(ls -t "$PORT"/out/device_*.tar.xz 2>/dev/null | grep -v usrmerge | head -1 || true)"
if [ -n "$TARBALL" ] && [ -f "$TARBALL" ]; then
    n_overlay=$(tar tJf "$TARBALL" | grep -cE "^system/(etc|usr/lib/udev|var/lib/lxc)/" || true)
    printf '  device tarball: %s entries from overlay/\n' "$n_overlay"
    [ "$n_overlay" -gt 0 ] || { echo "ERROR: overlay/ did not reach the device tarball" >&2; exit 1; }
else
    echo "ERROR: device tarball was not built" >&2
    exit 1
fi

BOOT="$PORT/workdir/tmp/partitions/boot.img"
[ -f "$BOOT" ] || BOOT="$PORT/out/boot.img"
say "result"
"$HALIUM/build/check-boot-image.sh" "$BOOT"

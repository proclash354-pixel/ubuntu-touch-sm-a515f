#!/bin/bash
# See README.md

set -euo pipefail
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PROJECT_HALIUM="$(cd "$HERE/../halium" && pwd)"
BUILD="${A51_BUILD_DIR:-/mnt/a51-build}"
OUT="${A51_OUT_DIR:-$BUILD/out}"
CACHE="${A51_CACHE_DIR:-$BUILD/cache}"

DEVICE_TARBALL=""
DEVEL=""
GSI_BUILD_OVERRIDE=""
while [ $# -gt 0 ]; do
    case "$1" in
        --device-tarball) DEVICE_TARBALL="$2"; shift 2 ;;
        --devel)          DEVEL=1; shift ;;
        --gsi-build)      GSI_BUILD_OVERRIDE="$2"; shift 2 ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done

[ -n "$DEVICE_TARBALL" ] || DEVICE_TARBALL="$BUILD/port/out/device_a51.tar.xz"
[ -f "$DEVICE_TARBALL" ] || { echo "device tarball not found: $DEVICE_TARBALL" >&2; exit 1; }
[ "$(id -u)" -eq 0 ] || { echo "root required (loop mounts)" >&2; exit 1; }

source "$HERE/deviceinfo"

SIZE="${SIZE:-${deviceinfo_system_partition_size:-3584M}}"
CHANNEL="${CHANNEL:-daily}"
OTA_CHANNEL="${deviceinfo_ubuntu_touch_release}/${deviceinfo_arch/aarch64/arm64}/android9plus/${CHANNEL}"

INDEX_DEVICE="${INDEX_DEVICE:-FP5}"

mkdir -p "$OUT" "$CACHE"
say() { printf '\n== %s\n' "$*"; }

say "resolving rootfs for channel $OTA_CHANNEL"
IDX="$CACHE/index-$(echo "$OTA_CHANNEL" | tr / _).json"
curl -fsSL -o "$IDX" \
    "https://system-image.ubports.com/${OTA_CHANNEL}/${INDEX_DEVICE}/index.json"

read -r ROOTFS_PATH ROOTFS_VERSION <<<"$(python3 - "$IDX" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
full = [i for i in d.get('images', []) if i.get('type') == 'full']
if not full:
    sys.exit("no full image in the index")
last = full[-1]
for f in last['files']:
    if '/pool/rootfs-' in f['path']:
        print(f['path'], last.get('version'))
        break
else:
    sys.exit("no rootfs in the latest image")
PY
)"
ROOTFS_URL="https://system-image.ubports.com${ROOTFS_PATH}"
ROOTFS_TAR="$CACHE/$(basename "$ROOTFS_PATH")"
printf '  version %s\n  %s\n' "$ROOTFS_VERSION" "$ROOTFS_URL"
[ -f "$ROOTFS_TAR" ] || curl -fL --retry 3 -o "$ROOTFS_TAR" "$ROOTFS_URL"

{
    echo "channel=$OTA_CHANNEL"
    echo "index_device=$INDEX_DEVICE"
    echo "version=$ROOTFS_VERSION"
    echo "url=$ROOTFS_URL"
    echo "sha256=$(sha256sum "$ROOTFS_TAR" | cut -d' ' -f1)"
    echo "fetched=$(date -u +%FT%TZ)"
} > "$OUT/rootfs-source.txt"

say "Halium GSI"
GSI_LOCK="$HERE/gsi.lock"
gsi_get() { grep -E "^$1=" "$GSI_LOCK" | head -1 | cut -d= -f2-; }
GSI_JOB="$(gsi_get GSI_JOB)"
GSI_BUILD="${GSI_BUILD_OVERRIDE:-$(gsi_get GSI_BUILD)}"
GSI_SHA256="$(gsi_get GSI_SHA256)"
[ -n "$GSI_JOB" ] && [ -n "$GSI_BUILD" ] || { echo "gsi.lock is incomplete" >&2; exit 1; }

if [ "$GSI_BUILD" = latest ]; then
    GSI_BUILD=lastSuccessfulBuild; GSI_SHA256=""
    echo "  WARNING: --gsi-build latest, the build is NOT pinned" >&2
fi
GSI_TAR="$CACHE/halium_halium_arm64-${GSI_BUILD}.tar.xz"
[ -f "$GSI_TAR" ] || curl -fL --retry 3 -o "$GSI_TAR" \
    "$GSI_JOB/$GSI_BUILD/artifact/halium_halium_arm64.tar.xz"

GSI_GOT="$(sha256sum "$GSI_TAR" | cut -d' ' -f1)"
if [ -n "$GSI_SHA256" ]; then
    [ "$GSI_GOT" = "$GSI_SHA256" ] || {
        echo "  GSI does not match the pin in gsi.lock" >&2
        echo "    build    $GSI_BUILD" >&2
        echo "    expected $GSI_SHA256" >&2
        echo "    got      $GSI_GOT" >&2
        echo "  A numbered build must not change: either the pin or the download is wrong." >&2
        rm -f "$GSI_TAR"; exit 1; }
    echo "  build $GSI_BUILD verified against gsi.lock"
else
    echo "  build $GSI_BUILD: $GSI_GOT"
    echo "  record this in gsi.lock as GSI_SHA256 to pin it"
fi

say "version-tarball"
VER="$CACHE/version"
rm -rf "$VER"; mkdir -p "$VER/system/etc/system-image/config.d"
cat > "$VER/system/etc/system-image/channel.ini" <<EOF
[service]
base: system-image.ubports.com
http_port: 80
https_port: 443
channel: $OTA_CHANNEL
device: ${deviceinfo_codename}
EOF
ln -sf ../client.ini "$VER/system/etc/system-image/config.d/00_default.ini"
ln -sf ../channel.ini "$VER/system/etc/system-image/config.d/01_channel.ini"
tar -cJf "$CACHE/version.tar.xz" --owner=root --group=root -C "$VER" system

say "building image ($SIZE)"
IMG="$OUT/rootfs.img"
STAGE="$OUT/.stage"
rm -rf "$STAGE"; mkdir -p "$STAGE/system"
cleanup() { mountpoint -q "$STAGE/system" && umount "$STAGE/system" || true; }
trap cleanup EXIT

rm -f "$IMG"
truncate -s "$SIZE" "$IMG"
mkfs.ext4 -q -F -L ubuntu-touch \
    ${deviceinfo_rootfs_image_sector_size:+-b 4096} "$IMG"
mount -o loop "$IMG" "$STAGE/system"
MNT="$STAGE/system"

for t in "$ROOTFS_TAR" "$GSI_TAR" "$DEVICE_TARBALL" "$CACHE/version.tar.xz"; do
    printf '  unpacking %-52s' "$(basename "$t")"
    tar --numeric-owner -xJf "$t" -C "$STAGE"
    printf 'free %s\n' "$(df -h --output=avail "$MNT" | tail -1 | tr -d ' ')"
done

if [ -d "$STAGE/partitions" ]; then
    # Not `cp -a partitions/. "$OUT/"`: that re-applies the tarball's root
    # ownership to $OUT itself and locks the non-root caller out of it.
    find "$STAGE/partitions" -mindepth 1 -maxdepth 1 -exec cp -a -t "$OUT/" {} +
    rm -rf "$STAGE/partitions"
fi

if [ -e "$MNT/var/lib/lxc/android/system.img" ]; then
    mv "$MNT/var/lib/lxc/android/system.img" "$MNT/var/lib/lxc/android/android-rootfs.img"
    echo "  renamed system.img -> android-rootfs.img"
fi

MOUNTSH="$MNT/var/lib/lxc/android/mount.sh"
HOOKS="/var/lib/lxc/android/a51-mount-hooks.sh"
if [ -f "$MOUNTSH" ] && [ -f "$MNT$HOOKS" ]; then
    if grep -q 'a51-mount-hooks.sh' "$MOUNTSH"; then
        echo "  mount.sh: container hooks already wired"
    else
        printf '\n[ -f %s ] && . %s\n' \
            "$HOOKS" "$HOOKS" >> "$MOUNTSH"
        echo "  mount.sh: container hooks wired"
    fi
elif [ -f "$MOUNTSH" ]; then
    echo "  WARNING: $MNT$HOOKS missing, container hooks not wired" >&2
fi

"$HERE/scripts/release/install-compat-libs.sh" "$MNT"

"$HERE/scripts/release/install-extra-packages.sh" "$MNT"

touch "$MNT/.writable_image"

touch "$MNT/.writable_device_image"

ANDROID_IMG_SRC="$MNT/var/lib/lxc/android/android-rootfs.img"
ANDROID_IMG="$OUT/android-rootfs.img"
if [ -f "$ANDROID_IMG_SRC" ]; then
    say "building the Android image for /data"
    "$HERE/scripts/release/make-android-rootfs.sh" "$ANDROID_IMG_SRC" "$ANDROID_IMG"
else
    echo "  WARNING: var/lib/lxc/android/android-rootfs.img is missing from the image" >&2
fi

if [ -n "$DEVEL" ]; then
    say "devel variant: ssh and adb enabled"
    _keyhome="$HOME"
    [ -n "${SUDO_USER:-}" ] && _keyhome="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
    SSH_PUBKEY="${SSH_PUBKEY:-$_keyhome/.ssh/id_ed25519.pub}"
    if [ -f "$SSH_PUBKEY" ]; then
        mkdir -p "$OUT/ssh"
        cat "$SSH_PUBKEY" > "$OUT/ssh/authorized_keys"
        printf '  ssh key staged for /data: %s\n' "$SSH_PUBKEY"
    else
        echo "  WARNING: $SSH_PUBKEY not found, there will be no ssh access" >&2
    fi
    mkdir -p "$MNT/etc/ssh/sshd_config.d"
    cat > "$MNT/etc/ssh/sshd_config.d/99-a51-devel.conf" <<'SSHD'
PermitRootLogin prohibit-password
PubkeyAuthentication yes
SSHD
    rm -f "$MNT/etc/systemd/system/multi-user.target.wants/ssh.service" 2>/dev/null || true
    ln -sf /lib/systemd/system/ssh.service \
        "$MNT/etc/systemd/system/multi-user.target.wants/ssh.service" 2>/dev/null || true
    echo 'ADBD_SECURE=0' > "$MNT/etc/default/adbd" 2>/dev/null || true
    ln -sf /dev/null "$MNT/etc/systemd/system/systemd-pstore.service"
    printf 'variant=devel\nssh=on\n' > "$MNT/etc/a51-image-variant"
else
    printf 'variant=release\nssh=off\n' > "$MNT/etc/a51-image-variant"
fi

sync
say "done"
df -h "$MNT" | tail -1
cleanup
rm -rf "$STAGE"
trap - EXIT
ls -l "$IMG"
sha256sum "$IMG"

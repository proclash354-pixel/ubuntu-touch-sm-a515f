#!/bin/sh
# See ubuntu-touch/docs/system-tweaks.md in the source repository

set -eu

TARGET_GB="${A51_ROOT_SIZE_GB:-24}"
IMG=/userdata/rootfs.img

[ -f "$IMG" ] || { echo "$IMG not found, skipping"; exit 0; }

LOOP=$(awk '$2=="/" {print $1}' /proc/mounts | head -1)
case "$LOOP" in
    /dev/loop*) ;;
    *) echo "root is not on a loop device ($LOOP), skipping"; exit 0 ;;
esac

CUR_BYTES=$(stat -c%s "$IMG")
TARGET_BYTES=$((TARGET_GB * 1024 * 1024 * 1024))
if [ "$CUR_BYTES" -ge "$TARGET_BYTES" ]; then
    echo "root is already $((CUR_BYTES / 1024 / 1024 / 1024)) GB, nothing to do"
    exit 0
fi

AVAIL_KB=$(df -Pk /userdata | awk 'NR==2 {print $4}')
NEED_KB=$(( (TARGET_BYTES - CUR_BYTES) / 1024 ))
if [ "$NEED_KB" -gt "$AVAIL_KB" ]; then
    echo "not enough space on /userdata ($AVAIL_KB KB available), skipping"
    exit 0
fi

echo "growing root to ${TARGET_GB} GB"
mount -o remount,rw /
truncate -s "${TARGET_GB}G" "$IMG"
losetup -c "$LOOP"
resize2fs "$LOOP"
df -h /

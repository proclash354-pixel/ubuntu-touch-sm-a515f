#!/bin/bash
# See docs/build-environment.md

set -euo pipefail
MNT="${A51_BUILD_MNT:-/mnt/a51-build}"
if mountpoint -q "$MNT"; then
    sudo -S -p '' umount "$MNT"
    echo "unmounted: $MNT"
else
    echo "was not mounted"
fi

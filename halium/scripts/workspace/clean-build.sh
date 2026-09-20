#!/bin/bash
# See halium/docs/build-environment.md
set -euo pipefail

BUILD="${BUILD_DIR:-/mnt/a51-build}"
APPLY=0
[ "${1:-}" = "--yes" ] && APPLY=1

mountpoint -q "$BUILD" || { echo "ERROR: $BUILD is not mounted" >&2; exit 1; }

KEEP_TOP="kernel port tools refs cache logs out lost+found"
KEEP_OUT="sailfish-dt-table-reference.img stock-dt-table-reference.img pit-full.txt rootfs-source.txt ssh"

victims=()

for e in "$BUILD"/* "$BUILD"/.[!.]*; do
    [ -e "$e" ] || continue
    name=$(basename "$e")
    case " $KEEP_TOP " in *" $name "*) continue ;; esac
    victims+=("$e")
done

for e in "$BUILD"/out/*; do
    [ -e "$e" ] || continue
    name=$(basename "$e")
    case "$name" in release-*) continue ;; esac
    case " $KEEP_OUT " in *" $name "*) continue ;; esac
    victims+=("$e")
done

if [ ${#victims[@]} -eq 0 ]; then
    echo "nothing to clean"
    exit 0
fi

echo "would remove:"
for v in "${victims[@]}"; do
    printf '  %8s  %s\n' "$(du -sh "$v" 2>/dev/null | cut -f1)" "${v#$BUILD/}"
done

mounted=$(findmnt -rn -o TARGET | grep "^$BUILD/" || true)
if [ -n "$mounted" ]; then
    echo
    echo "still mounted, unmount first:"
    echo "$mounted" | sed 's/^/  /'
    exit 1
fi

if [ "$APPLY" -eq 0 ]; then
    echo
    echo "dry run. Re-run with --yes to delete."
    exit 0
fi

before=$(df -m "$BUILD" | awk 'NR==2{print $4}')
rm -rf -- "${victims[@]}"
after=$(df -m "$BUILD" | awk 'NR==2{print $4}')
echo "freed $(( (after - before) / 1024 )) GiB"

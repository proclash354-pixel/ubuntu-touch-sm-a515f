#!/bin/bash
# See docs/kernel.md

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="$(cd "$HERE/.." && pwd)"
DEST="${1:-$PROJECT/build/kernel/src}"

source "$HERE/kernel/source.lock"

say() { printf '\n== %s\n' "$*"; }

say "pin: $KERNEL_REPO @ $KERNEL_BRANCH / ${KERNEL_COMMIT:0:12} (Linux $KERNEL_VERSION)"

if [ ! -d "$DEST/.git" ]; then
    say "cloning into $DEST"
    mkdir -p "$(dirname "$DEST")"
    git clone --depth 1 -b "$KERNEL_BRANCH" "$KERNEL_REPO" "$DEST"
fi

cd "$DEST"

if ! git cat-file -e "$KERNEL_COMMIT^{commit}" 2>/dev/null; then
    say "fetching ${KERNEL_COMMIT:0:12}"
    git fetch --depth 1 origin "$KERNEL_COMMIT"
fi

say "resetting the tree to the pin (local changes will be lost)"
git checkout -q --detach "$KERNEL_COMMIT"
git reset -q --hard "$KERNEL_COMMIT"
git clean -qxfd

say "applying patches"
shopt -s nullglob
patches=("$HERE/kernel/patches"/*.patch)
if [ ${#patches[@]} -eq 0 ]; then
    echo "  (no patches)"
else
    for p in "${patches[@]}"; do
        printf '  %-72s ' "$(basename "$p")"
        git apply --check "$p" || { echo "DOES NOT APPLY"; exit 1; }
        git apply "$p"
        echo "ok"
    done
fi

say "installing Kconfig fragments into kernel/configs/"
mkdir -p kernel/configs
for f in "$HERE/kernel/config"/*.config; do
    cp "$f" kernel/configs/
    printf '  %s\n' "$(basename "$f")"
done

say "done"
cat <<EOF
  tree:       $DEST
  commit:     $(git rev-parse --short=12 HEAD) (detached, + $(git diff --name-only | wc -l) files changed by patches)
  defconfig:  $KERNEL_DEFCONFIG
  fragments:  $(cd "$HERE/kernel/config" && ls *.config | tr '\n' ' ')

  Check the config without building the kernel:
    make -C "$DEST" O=/tmp/a51-cfg ARCH=arm64 $KERNEL_DEFCONFIG 10-halium-ut.config
EOF

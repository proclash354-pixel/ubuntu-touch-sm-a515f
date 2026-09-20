#!/bin/bash
# See docs/system-tweaks.md

set -euo pipefail
export LC_ALL=C

MNT="${1:-}"; shift || true
[ -d "$MNT" ] || { echo "usage: install-extra-packages.sh MOUNTED_IMAGE_ROOT [package ...]" >&2; exit 2; }
PKGS=("$@")
[ ${#PKGS[@]} -gt 0 ] || PKGS=(
    morph-browser-qt6
    morph-webapp-container-qt6
    docker.io
    containerd
    runc
)

[ -f "$MNT/var/lib/dpkg/status" ] || { echo "$MNT/var/lib/dpkg/status not found" >&2; exit 1; }

APTDIR="$(mktemp -d)"
cleanup() { rm -rf "$APTDIR"; }
trap cleanup EXIT

mkdir -p "$APTDIR"/etc/apt/{sources.list.d,preferences.d,apt.conf.d,keyrings} \
         "$APTDIR"/var/lib/apt/lists/partial \
         "$APTDIR"/var/cache/apt/archives/partial

for k in "$MNT"/etc/apt/trusted.gpg.d/*.gpg "$MNT"/usr/share/keyrings/*.gpg; do
    [ -f "$k" ] && cp "$k" "$APTDIR/etc/apt/keyrings/"
done

UB_KEY="$APTDIR/etc/apt/keyrings/ubports.gpg"
UBUNTU_KEY="$APTDIR/etc/apt/keyrings/ubuntu-archive-keyring.gpg"
[ -f "$UB_KEY" ] || { echo "ubports.gpg not found in the image" >&2; exit 1; }

{
    echo "deb [arch=arm64 signed-by=$UB_KEY] http://repo.ubports.com/ 26.04-1.x main"
    echo "deb [arch=arm64 signed-by=$UBUNTU_KEY] http://ports.ubuntu.com/ubuntu-ports/ resolute main universe"
    echo "deb [arch=arm64 signed-by=$UBUNTU_KEY] http://ports.ubuntu.com/ubuntu-ports/ resolute-updates main universe"
} > "$APTDIR/etc/apt/sources.list"

APT_OPTS=(
    -o Dir::Etc="$APTDIR/etc/apt"
    -o Dir::Etc::sourcelist="$APTDIR/etc/apt/sources.list"
    -o Dir::Etc::sourceparts="$APTDIR/etc/apt/sources.list.d"
    -o Dir::Etc::preferencesparts="$APTDIR/etc/apt/preferences.d"
    -o Dir::State="$APTDIR/var/lib/apt"
    -o Dir::State::status="$MNT/var/lib/dpkg/status"
    -o Dir::Cache="$APTDIR/var/cache/apt"
    -o APT::Architecture=arm64
    -o APT::Architectures::=arm64
    -o Acquire::Languages=none
    -o Acquire::ForceIPv4=true
)

echo "updating package indexes (arm64)"
apt-get "${APT_OPTS[@]}" -qq update

echo "downloading: ${PKGS[*]}"
DLDIR="$APTDIR/deb"; mkdir -p "$DLDIR"
for p in "${PKGS[@]}"; do
    ( cd "$DLDIR" && apt-get "${APT_OPTS[@]}" -qq download "$p" )
done

DEBS=("$DLDIR"/*.deb)
[ -e "${DEBS[0]}" ] || { echo "nothing was downloaded" >&2; exit 1; }
printf '  packages to install: %d\n' "${#DEBS[@]}"

python3 - "$MNT" "${DEBS[@]}" <<'PY'
import io, os, re, subprocess, sys, tarfile

mnt, debs = sys.argv[1], sys.argv[2:]
status_path = os.path.join(mnt, "var/lib/dpkg/status")
entries = []

for deb in debs:
    data = subprocess.run(["dpkg-deb", "--fsys-tarfile", deb],
                          capture_output=True, check=True).stdout
    tf = tarfile.open(fileobj=io.BytesIO(data))
    for m in tf.getmembers():
        rel = m.name.lstrip("./")
        if not rel:
            continue
        dst = os.path.join(mnt, rel)
        if m.isdir():
            os.makedirs(dst, exist_ok=True)
        elif m.issym():
            if os.path.lexists(dst):
                os.remove(dst)
            os.symlink(m.linkname, dst)
        elif m.islnk():
            src = os.path.join(mnt, m.linkname.lstrip("./"))
            if os.path.lexists(dst):
                os.remove(dst)
            os.link(src, dst)
        elif m.isfile():
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            with open(dst, "wb") as f:
                f.write(tf.extractfile(m).read())
            os.chmod(dst, m.mode)

    ctrl = subprocess.run(["dpkg-deb", "-f", deb], capture_output=True,
                          check=True).stdout.decode("utf-8", "replace")
    lines, seen = [], False
    for line in ctrl.splitlines():
        lines.append(line)
        if not seen and line.startswith("Package:"):
            lines.append("Status: install ok installed")
            seen = True
    if seen:
        entries.append("\n".join(lines) + "\n")

def key_of(block):
    mp = re.search(r"^Package: (\S+)", block, re.M)
    ma = re.search(r"^Architecture: (\S+)", block, re.M)
    if not mp:
        return None
    return (mp.group(1), ma.group(1) if ma else "")

with open(status_path, encoding="utf-8", errors="replace") as f:
    blocks = [b for b in f.read().split("\n\n") if b.strip()]

index = {}
for i, b in enumerate(blocks):
    k = key_of(b)
    if k and k not in index:
        index[k] = i

replaced = added = 0
for e in entries:
    k = key_of(e)
    if k in index:
        blocks[index[k]] = e.rstrip("\n")
        replaced += 1
    else:
        blocks.append(e.rstrip("\n"))
        index[k] = len(blocks) - 1
        added += 1

with open(status_path, "w", encoding="utf-8") as f:
    f.write("\n\n".join(blocks).rstrip("\n") + "\n")

print("  dpkg status: %d added, %d replaced" % (added, replaced))
PY

for g in docker; do
    if grep -q "^$g:" "$MNT/etc/group"; then
        printf '  group %s already exists\n' "$g"
    else
        gid=$(awk -F: '$3 ~ /^[0-9]+$/ {u[$3]=1} END {for (i=999; i>=100; i--) if (!(i in u)) {print i; exit}}' "$MNT/etc/group")
        printf '%s:x:%s:\n' "$g" "$gid" >> "$MNT/etc/group"
        [ -f "$MNT/etc/gshadow" ] && printf '%s:!::\n' "$g" >> "$MNT/etc/gshadow"
        printf '  created group %s (gid %s)\n' "$g" "$gid"
    fi
    tmp="$(mktemp)"
    awk -F: -v g="$g" -v u=phablet 'BEGIN { OFS = ":" }
        $1 == g {
            n = split($4, a, ",")
            for (i = 1; i <= n; i++) if (a[i] == u) { print; next }
            $4 = ($4 == "" ? u : $4 "," u)
        }
        { print }' "$MNT/etc/group" > "$tmp"
    cat "$tmp" > "$MNT/etc/group"; rm -f "$tmp"
    printf '  %s\n' "$(grep "^$g:" "$MNT/etc/group")"
done

echo "done"

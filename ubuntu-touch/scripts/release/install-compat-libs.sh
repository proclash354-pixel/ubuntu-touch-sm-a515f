#!/bin/bash
# See docs/system-tweaks.md

set -euo pipefail
export LC_ALL=C

MNT="${1:-}"
[ -d "$MNT" ] || { echo "usage: install-compat-libs.sh MOUNTED_IMAGE_ROOT" >&2; exit 2; }

BASE="https://snapshot.ubuntu.com/ubuntu/20260920T000000Z/pool/main"
LIBDIR="$MNT/usr/lib/aarch64-linux-gnu"
[ -d "$LIBDIR" ] || { echo "$LIBDIR not found" >&2; exit 1; }

fetch_and_install() {
    local url="$1" want="$2" pattern="$3" tmp
    tmp="$(mktemp)"
    printf '  %s\n' "$(basename "$url")"
    curl -fsSL -o "$tmp" "$url"
    local got; got="$(sha256sum "$tmp" | cut -d' ' -f1)"
    [ "$got" = "$want" ] || { echo "    sha256 MISMATCH: $got" >&2; rm -f "$tmp"; exit 1; }

    python3 - "$tmp" "$LIBDIR" "$pattern" <<'PY'
import io, os, subprocess, sys, tarfile
deb, dst, pattern = sys.argv[1], sys.argv[2], sys.argv[3]
data = subprocess.run(["dpkg-deb", "--fsys-tarfile", deb], capture_output=True, check=True).stdout
tf = tarfile.open(fileobj=io.BytesIO(data))
n = 0
for m in tf.getmembers():
    b = os.path.basename(m.name)
    if not b.startswith(pattern) or ".so." not in b:
        continue
    p = os.path.join(dst, b)
    if m.issym():
        if not os.path.lexists(p):
            os.symlink(m.linkname, p); n += 1
    elif m.isfile():
        with open(p, "wb") as f:
            f.write(tf.extractfile(m).read())
        os.chmod(p, 0o644); n += 1
print("    files: %d" % n)
PY
    rm -f "$tmp"
}

echo "installing compatibility SONAMEs"
fetch_and_install \
    "$BASE/libx/libxml2/libxml2_2.9.14+dfsg-1.3ubuntu3.8_arm64.deb" \
    "f833e07c5dffb9f7a26084522ef58854c4297982439a2affc94e20dbb495c696" \
    "libxml2"
fetch_and_install \
    "$BASE/i/icu/libicu74_74.2-1ubuntu3_arm64.deb" \
    "041df33ab32c57287a62ba141890a82512bf092854be455259c8034ab7ae9fbc" \
    "libicu"

ls -1 "$LIBDIR"/libxml2.so.2 "$LIBDIR"/libicuuc.so.74 >/dev/null
echo "done"

#!/bin/bash
# See docs/kernel.md

set -euo pipefail

export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$HERE/kernel/source.lock"

IMG="${1:?usage: check-boot-image.sh BOOT_IMAGE}"
[ -f "$IMG" ] || { echo "file not found: $IMG" >&2; exit 1; }

bytes=$(stat -c%s "$IMG")
printf 'image:     %s\n' "$IMG"
printf 'size:      %s bytes (%.1f MiB)\n' "$bytes" "$(echo "$bytes/1048576" | bc -l)"
printf 'partition: %s bytes (%s)\n' "$BOOT_PARTITION_BYTES" "$BOOT_PARTITION_DEV"
printf 'sha256:  %s\n' "$(sha256sum "$IMG" | cut -d' ' -f1)"

if [ "$bytes" -gt "$BOOT_PARTITION_BYTES" ]; then
    echo
    echo "REFUSING: image exceeds the partition by $((bytes - BOOT_PARTITION_BYTES)) bytes." >&2
    echo "         dd will not report an error; it truncates the image and the device will not boot." >&2
    exit 1
fi
printf 'spare:     %s bytes\n' "$((BOOT_PARTITION_BYTES - bytes))"

echo
python3 - "$IMG" <<'PY'
import struct, sys
d = open(sys.argv[1], 'rb').read()
if d[:8] != b'ANDROID!':
    raise SystemExit('not a boot image: ANDROID! magic missing')
(ks, ka, rs, ra, ss, sa, ta, ps, hv, osv) = struct.unpack('<10I', d[8:48])
name = d[48:64].rstrip(b'\0').decode(errors='replace')
cmdline = d[64:576].rstrip(b'\0').decode(errors='replace')
ver, pl = osv >> 11, osv & 0x7ff
print(f'header_version {hv}   page_size {ps}')
print(f'kernel  {ks:>12,} @ 0x{ka:08x}')
print(f'ramdisk {rs:>12,} @ 0x{ra:08x}')
print(f'second  {ss:>12,} @ 0x{sa:08x}')
print(f'tags                 @ 0x{ta:08x}')
if hv >= 2:
    (ds,) = struct.unpack('<I', d[1648:1652])
    (da,) = struct.unpack('<Q', d[1652:1660])
    print(f'dtb     {ds:>12,} @ 0x{da:016x}')
print(f'os_version {(ver>>14)&0x7f}.{(ver>>7)&0x7f}.{ver&0x7f}  '
      f'patch_level {2000+((pl>>4)&0x7f)}-{pl&0xf:02d}')
print(f'board   {name!r}')
print(f'cmdline {cmdline!r}')
print()
print('NOTE: S-Boot on this device ignores the cmdline from the header.')
print('Verify with a live `cat /proc/cmdline` after boot.')
if b'SEANDROIDENFORCE' in d:
    print('NOTE: this image carries SEANDROIDENFORCE, TWRP does not.')
PY

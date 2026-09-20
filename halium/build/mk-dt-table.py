#!/usr/bin/env python3
# See docs/kernel.md

import argparse
import struct
import sys

MAGIC = 0xD7B7AB1E
HEADER_SIZE = 32
ENTRY_SIZE = 32

def build(dtb: bytes, page_size: int, id_: int, rev: int, customs) -> bytes:
    entries_offset = HEADER_SIZE
    dt_offset = HEADER_SIZE + ENTRY_SIZE
    total = dt_offset + len(dtb)
    header = struct.pack(
        ">8I", MAGIC, total, HEADER_SIZE, ENTRY_SIZE, 1, entries_offset, page_size, 0
    )
    entry = struct.pack(">8I", len(dtb), dt_offset, id_, rev, *customs)
    return header + entry + dtb

def describe(blob: bytes):
    magic, total, hdr, es, ec, eo, ps, ver = struct.unpack(">8I", blob[:32])
    if magic != MAGIC:
        raise SystemExit(f"not a dt_table: magic 0x{magic:08x}")
    out = {
        "magic": magic, "header_size": hdr, "entry_size": es,
        "entry_count": ec, "entries_offset": eo, "page_size": ps, "version": ver,
        "entries": [],
    }
    for i in range(ec):
        o = eo + i * es
        out["entries"].append(struct.unpack(">8I", blob[o:o + 32]))
    return out

def main():
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("dtb", help="input .dtb")
    p.add_argument("out", help="output dt_table")
    p.add_argument("--page-size", type=lambda s: int(s, 0), default=2048)
    p.add_argument("--id", type=lambda s: int(s, 0), default=0)
    p.add_argument("--rev", type=lambda s: int(s, 0), default=0)
    p.add_argument("--custom0", type=lambda s: int(s, 0), default=0)
    p.add_argument("--custom1", type=lambda s: int(s, 0), default=0)
    p.add_argument("--custom2", type=lambda s: int(s, 0), default=0)
    p.add_argument("--custom3", type=lambda s: int(s, 0), default=0)
    p.add_argument("--verify-against", metavar="DT_TABLE",
                   help="verify the header and entry fields against a reference "
                        "(the DTB size itself is not compared)")
    a = p.parse_args()

    dtb = open(a.dtb, "rb").read()
    if dtb[:4] != b"\xd0\x0d\xfe\xed":
        raise SystemExit(f"{a.dtb}: does not look like a DTB (magic {dtb[:4].hex()})")

    blob = build(dtb, a.page_size, a.id, a.rev,
                 (a.custom0, a.custom1, a.custom2, a.custom3))
    got = describe(blob)

    print(f"dt_table: {got['entry_count']} entries, page_size {got['page_size']}, "
          f"{len(blob):,} bytes total")
    for i, e in enumerate(got["entries"]):
        print(f"  [{i}] size={e[0]} offset={e[1]} id=0x{e[2]:08x} rev=0x{e[3]:08x} "
              f"custom0=0x{e[4]:08x} custom1=0x{e[5]:08x}")

    if a.verify_against:
        ref = describe(open(a.verify_against, "rb").read())
        problems = []
        for k in ("header_size", "entry_size", "entry_count", "entries_offset",
                  "page_size", "version"):
            if got[k] != ref[k]:
                problems.append(f"{k}: ours {got[k]} != reference {ref[k]}")
        for i, (g, r) in enumerate(zip(got["entries"], ref["entries"])):
            for j, name in enumerate(("dt_size", "dt_offset", "id", "rev",
                                      "custom0", "custom1", "custom2", "custom3")):
                if name == "dt_size":
                    continue
                if g[j] != r[j]:
                    problems.append(f"entry[{i}].{name}: ours 0x{g[j]:08x} "
                                    f"!= reference 0x{r[j]:08x}")
        if problems:
            print("\nMISMATCHES AGAINST THE REFERENCE:", file=sys.stderr)
            for x in problems:
                print(f"  {x}", file=sys.stderr)
            raise SystemExit(1)
        print(f"verified against {a.verify_against}: header and entry fields match")

    with open(a.out, "wb") as f:
        f.write(blob)
    print(f"written: {a.out}")

if __name__ == "__main__":
    main()

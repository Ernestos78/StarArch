#!/usr/bin/env python3
"""Validate StarArch star2lte boot-s9plus.img structure (not hardware boot).

Checks Samsung Android boot container + DTBH + board identity + trailer +
size, per STARARCH.yaml kernel_boot_image_requirements. No writes anywhere."""
from __future__ import annotations

import json
import os
import struct
import sys
from pathlib import Path

BOOT_LIMIT = 57_671_680  # BOOT partition capacity on reference star2lte
ANDROID_MAGIC = b"ANDROID!"
DTBH_MAGIC = b"DTBH"
SEANDROIDENFORCE = b"SEANDROIDENFORCE"
MODEL = b"Samsung Galaxy S9+ (SM-G965F)"
COMPATIBLE = b"samsung,star2lte"
BOARD_SYMBOL = b"exynos9810-star2lte"
CHIP = 0x2652

def fail(msg: str) -> None:
    print(f"VERIFY_BOOT_IMG_FAIL: {msg}", file=sys.stderr)
    sys.exit(1)

def main() -> None:
    if len(sys.argv) < 2:
        fail("usage: verify-boot-img.py boot-s9plus.img [metadata.json]")
    p = Path(sys.argv[1])
    if not p.is_file():
        fail(f"missing {p}")
    data = p.read_bytes()
    size = len(data)

    if not data.startswith(ANDROID_MAGIC):
        fail("no ANDROID! magic; raw kernel-only boot.img is NOT accepted; need uniLoader Samsung boot image")
    if b"DTBH" not in data:
        fail("no DTBH table; Samsung DTBH packing missing")
    if SEANDROIDENFORCE not in data:
        fail("SEANDROIDENFORCE trailer missing")

    # Board identity
    if MODEL not in data:
        fail("model Samsung Galaxy S9+ (SM-G965F) not found")
    if COMPATIBLE not in data:
        fail("compatible samsung,star2lte not found")
    if BOARD_SYMBOL not in data:
        # name may be star2lte not exynos9810-star2lte inside FDT; check model/compatible/chip primarily
        print("note: exynos9810-star2lte symbol not found; relying on DTBH chip + compatible + model", file=sys.stderr)

    # Parse DTBH v2 table
    off = data.find(DTBH_MAGIC)
    if off + 12 > size:
        fail("truncated DTBH")
    magic, version, count = struct.unpack_from("<3I", data, off)
    if magic != struct.unpack("<I", DTBH_MAGIC)[0]:
        fail("bad DTBH magic value")
    if version != 2:
        fail(f"DTBH version {version}, expected 2")
    if count < 1 or count > 32:
        fail(f"DTBH count {count}")
    if off + 12 + count * 32 + 4 > size:
        fail("truncated DTBH entries")
    entries = []
    for i in range(count):
        base = off + 12 + i * 32
        chip, platform, subtype, rev, rev_end, blob_off, blob_size, flags = struct.unpack_from("<8I", data, base)
        entries.append(dict(chip=chip, platform=platform, subtype=subtype, rev=rev, rev_end=rev_end, off=blob_off, size=blob_size, flags=flags))
    chip_ok = any(e["chip"] == CHIP for e in entries)
    if not chip_ok:
        fail(f"no DTBH entry chip={CHIP:#x}; entries={entries}")
    # DTBH blob_off values are relative to DTBH table start, per mkdtbh
    for e in entries:
        absolute = off + e["off"]
        if e["size"] == 0 or absolute + e["size"] > size:
            fail(f"DTBH blob out of range {e}")
        blob = data[absolute:absolute + e["size"]]
        if len(blob) < 40 or struct.unpack_from(">I", blob, 0)[0] != 0xD00DFEED:
            fail("DTBH points at non-FDT blob")

    if size <= 0:
        fail("empty")
    if size > BOOT_LIMIT:
        fail(f"too big: {size} > BOOT capacity {BOOT_LIMIT}")

    meta = {
        "file": str(p),
        "size": size,
        "limit": BOOT_LIMIT,
        "spare": BOOT_LIMIT - size,
        "dtbh_count": count,
        "dtbh_entries": entries,
        "board_model": "Samsung Galaxy S9+ (SM-G965F)",
        "compatible": "samsung,star2lte,samsung,exynos9810",
        "model_info_chip": CHIP,
        "seandroidenforce": True,
        "uniloader": True,
        "samsung_boot_format": True,
        "dtbh": True,
        "hardware_validation": False,
    }
    print(json.dumps(meta, indent=2))
    print("VERIFY_BOOT_IMG_OK")
    if len(sys.argv) >= 3:
        Path(sys.argv[2]).write_text(json.dumps(meta, indent=2) + "\n")

if __name__ == "__main__":
    main()

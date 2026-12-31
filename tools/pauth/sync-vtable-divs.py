#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause-Patent
"""Synchronize the 248 vtable PAC diversifiers (200 NativeLegacyDisplay + 48 FireflyHid)
in a freshly emitted Sequoia MH_FILESET raw image before running rewrite-xnu.py.
"""
import argparse
import hashlib
import json
import struct
import subprocess
from pathlib import Path

NM_BIN = "/opt/unixnu-linux/CommandLineTools/usr/bin/nm"
OTOOL_BIN = "/opt/unixnu-linux/CommandLineTools/usr/bin/otool"

VTABLE_SPECS = (
    ("__ZTV19NativeLegacyDisplay", "platform/drivers/core/Rk3588Display/nld-vtable-divs.json"),
    ("__ZTV10FireflyHid", "platform/drivers/core/Rk3588Hid/hid-vtable-divs.json"),
)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("raw_macho", type=Path)
    ap.add_argument("report_json", type=Path)
    ap.add_argument("native_kernel", type=Path)
    ap.add_argument("out_macho", type=Path)
    ap.add_argument("--out-report", type=Path, required=True)
    args = ap.parse_args()

    repo = Path(__file__).resolve().parents[2]
    buf = bytearray(args.raw_macho.read_bytes())
    rep = json.loads(args.report_json.read_text())
    dc_old = int(rep["statistics"]["segment_layout"]["__DATA_CONST"]["old"], 16)

    ot = subprocess.check_output([OTOOL_BIN, "-l", str(args.raw_macho)], text=True)
    cur = None
    dc_foff = None
    for line in ot.splitlines():
        if "segname __DATA_CONST" in line:
            cur = "DC"
        elif cur == "DC" and "fileoff " in line:
            dc_foff = int(line.split()[-1])
            break
    if dc_foff is None:
        raise SystemExit("ERROR: __DATA_CONST fileoff not found in raw_macho")

    nm = subprocess.check_output([NM_BIN, "-n", str(args.native_kernel)], text=True)
    wanted = {sym for sym, _ in VTABLE_SPECS}
    sym_map = {}
    for line in nm.splitlines():
        parts = line.split()
        if len(parts) == 3 and parts[2] in wanted:
            sym_map[parts[2]] = int(parts[0], 16)
    missing = wanted - set(sym_map)
    if missing:
        raise SystemExit(f"ERROR: missing vtable symbols: {sorted(missing)}")

    total_patched = 0
    for sym, jrel in VTABLE_SPECS:
        sfoff = dc_foff + (sym_map[sym] - dc_old)
        divs = {int(k, 16): int(v, 16) for k, v in json.loads((repo / jrel).read_text()).items()}
        patched = 0
        already = 0
        for off, want in sorted(divs.items()):
            pos = sfoff + off + 4
            hi = struct.unpack_from("<I", buf, pos)[0]
            if (hi & 0x80000000) == 0:
                raise SystemExit(f"ERROR: non-authenticated pointer at {sym}+{off:#x}: {hi:#010x}")
            if (hi & 0xFFFF) == want:
                already += 1
            else:
                struct.pack_into("<I", buf, pos, (hi & 0xFFFF0000) | want)
                patched += 1
        print(f"[sync-vtable-divs] {sym}: total={len(divs)} patched={patched} already={already}")
        total_patched += patched

    args.out_macho.write_bytes(buf)
    sha = hashlib.sha256(buf).hexdigest()
    rep["candidate_sha256"] = sha
    rep["output"] = str(args.out_macho)
    args.out_report.write_text(json.dumps(rep, indent=2) + "\n")
    print(f"[sync-vtable-divs] total_patched={total_patched} sha256={sha}")


if __name__ == "__main__":
    main()

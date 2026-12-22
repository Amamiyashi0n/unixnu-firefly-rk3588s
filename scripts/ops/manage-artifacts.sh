#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Zero-clutter artifact & /tmp governance: records SHA256SUMS, keeps latest N images, sweeps *.bak* & scratch.
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)/common.sh"

KEEP_IMGS=5
DRY_RUN=0
while [ $# -gt 0 ]; do
  case "$1" in
    --keep) KEEP_IMGS="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    *) echo "Usage: ./firefly.sh prune [--keep N] [--dry-run]" >&2; exit 2 ;;
  esac
done

python3 - "$REPO_ROOT" "$KEEP_IMGS" "$DRY_RUN" "$FROZEN_KERNEL_REL" <<'PY'
import hashlib, os, re, shutil, sys
from pathlib import Path

root = Path(sys.argv[1])
keep_n = int(sys.argv[2])
dry = sys.argv[3] == "1"
frozen_kernel_name = Path(sys.argv[4]).name
reclaimed = 0
actions = []

def remove(p: Path):
    global reclaimed
    if not p.exists() and not p.is_symlink():
        return
    sz = 0
    if p.is_dir() and not p.is_symlink():
        for s in p.rglob("*"):
            if s.is_file() and not s.is_symlink():
                sz += s.stat().st_size
        actions.append(f"rmdir {p} ({sz} B)")
        if not dry:
            shutil.rmtree(p, ignore_errors=True)
    else:
        if not p.is_symlink():
            sz = p.stat().st_size
        actions.append(f"rm {p} ({sz} B)")
        if not dry:
            p.unlink(missing_ok=True)
    reclaimed += sz

# 1. Remove .agent-tmp
if (root / ".agent-tmp").exists():
    remove(root / ".agent-tmp")

# 2. Sweep *.bak*, *.orig, *~, __pycache__ across repo & plugin trees
for rel in ("tools", "scripts", "platform", "firmware", "patches", "docs", "build/sequoia-metal"):
    b = root / rel
    if not b.exists():
        continue
    for p in list(b.rglob("*")):
        if ".bak" in p.name or p.name.endswith(".orig") or p.name.endswith("~"):
            remove(p)
        elif p.is_dir() and p.name == "__pycache__":
            remove(p)

# 3. Update SHA256SUMS & prune old sequoia-probe-*.img beyond keep_n
bxnu = root / "build/sequoia-xnu"
existing_ledger = {}
for ledger_p in (bxnu / "SHA256SUMS", root / "inventory/SHA256SUMS"):
    if ledger_p.is_file():
        for ln in ledger_p.read_text().splitlines():
            if ln and not ln.startswith("#") and len(ln.split()) == 2:
                h, name = ln.split()
                existing_ledger[name] = h

imgs = sorted(
    bxnu.glob("sequoia-probe-*.img"),
    key=lambda x: int(re.search(r"(\d+)", x.stem).group(1)) if re.search(r"(\d+)", x.stem) else 0,
)
for p in imgs:
    existing_ledger[p.name] = hashlib.sha256(p.read_bytes()).hexdigest()

macho_dir = bxnu / "arm64-fileset"
machos = sorted(
    macho_dir.glob("24H241-soft-pauth-apfs-v*.macho"),
    key=lambda x: int(re.search(r"v(\d+)", x.stem).group(1)) if re.search(r"v(\d+)", x.stem) else 0,
) if macho_dir.is_dir() else []
for p in machos:
    key = f"arm64-fileset/{p.name}"
    if key not in existing_ledger:
        existing_ledger[key] = hashlib.sha256(p.read_bytes()).hexdigest()

if not dry and existing_ledger:
    out = ["# Firefly RK3588S macOS Sequoia 15.8.3 (24H241) Historical Artifact SHA-256 Ledger\n"]
    for name in sorted(existing_ledger):
        out.append(f"{existing_ledger[name]}  {name}\n")
    (bxnu / "SHA256SUMS").write_text("".join(out))
    (root / "inventory/SHA256SUMS").write_text("".join(out))

keep_set = {p.name for p in imgs[-keep_n:]}
for p in imgs:
    if p.name not in keep_set:
        remove(p)

keep_macho_set = {p.name for p in machos[-keep_n:]} | {frozen_kernel_name}
for p in machos:
    if p.name not in keep_macho_set:
        remove(p)

# 4. Sweep stray Firefly scratch files in /tmp (whitelist-protected)
keep_prefixes = (
    ".X", ".com.google.Chrome", "org.chromium.Chromium", "scoped_dir",
    "RustDesk", "adb.", "unixnu-firefly-rk3588s-push", "boot-backup",
    "codex-", "node-compile-cache", "systemd-", "ssh-", "tmux-", "pulse-", "snap-", "mcp-", "web2", "esp_idf_", "hsperfdata_", "wowtype-", "xauth_"
)
for p in sorted(Path("/tmp").iterdir()):
    try:
        st = p.lstat()
    except OSError:
        continue
    if st.st_uid != os.getuid():
        continue
    if p.name.startswith(".") or p.name.startswith(keep_prefixes) or p.is_dir():
        continue
    remove(p)

mode = "DRY-RUN" if dry else "PRUNED"
print(f"[{mode}] actions={len(actions)} reclaimed={reclaimed / 1048576:.2f} MiB (kept_probes={sorted(keep_set)}, kept_machos={sorted(keep_macho_set)})")
PY

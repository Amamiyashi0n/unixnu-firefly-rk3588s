#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Deterministic 148 MiB SEQUOIAPRB FAT32 image packager with frozen-kernel bit-identity enforcement.
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)/common.sh"

PROBE_ID="${1:-}"
init_scratch

python3 - "$REPO_ROOT" "$FIREFLY_SCRATCH" "$FROZEN_KERNEL_TRANSLATED_SHA256" "$FROZEN_ADT_BYTES" "$PROBE_ID" <<'PY'
import hashlib, json, shutil, struct, subprocess, sys, uuid
from pathlib import Path

root = Path(sys.argv[1])
scratch = Path(sys.argv[2])
exp_ksha = sys.argv[3]
exp_adt = int(sys.argv[4])
probe_id = sys.argv[5]

sys.path.insert(0, str(root / "refs/UniXNU-latest/scripts"))
from unixnu.ipsw import im4p_payload

cd_map = json.loads((root / "build/sequoia-metal/plugin-macos/cdhashes.json").read_text())
addon_path = root / "build/sequoia-metal/plugin-macos/NativeMaliMetal.gpuaddon"
assert addon_path.is_file() and addon_path.read_bytes()[:8] == b"NGPUADD2"

inputs = root / "inputs/macos-15.8.3"
manifest = json.loads((inputs / "manifest-verified.json").read_text())
modules = []
for tc_key in ("StaticTrustCache", "Cryptex1,SystemTrustCache", "Cryptex1,AppTrustCache"):
    entry = manifest["members"][tc_key]
    wrapped = (inputs / Path(entry["manifest_path"]).name).read_bytes()
    assert hashlib.sha384(wrapped).hexdigest() == entry["sha384"]
    mod = im4p_payload(wrapped)
    assert len(mod) >= 24 and struct.unpack_from("<I", mod)[0] == 2
    modules.append(mod)

own_hashes = sorted({bytes.fromhex(h) for h in cd_map.values()})
own_uuid = uuid.uuid5(uuid.NAMESPACE_URL, "org.firefly.NativeMaliMetal:" + "".join(h.hex() for h in own_hashes))
own_mod = struct.pack("<I16sI", 2, own_uuid.bytes, len(own_hashes)) + b"".join(h + bytes([2, 0, 0, 0]) for h in own_hashes)
modules.insert(0, own_mod)
cursor = 4 + 4 * len(modules)
offsets = []
for m in modules:
    offsets.append(cursor)
    cursor += len(m)
tc_bundle = struct.pack(f"<{1 + len(modules)}I", len(modules), *offsets) + b"".join(modules)

base_img = root / "build/sequoia-xnu/sequoia-probe.img"
assert base_img.is_file(), "Base build/sequoia-xnu/sequoia-probe.img missing"
toml_b = subprocess.check_output(["mtype", "-i", str(base_img), "::/EFI/UniXNU/unixnu.toml"])
toml_s = toml_b.decode("utf-8")
if "firefly-hdmi-audio=1" not in toml_s:
    toml_s = toml_s.replace("firefly-early-pauth=1\"", "firefly-early-pauth=1 firefly-hdmi-audio=1\"")
if "cpumask=31" in toml_s:
    toml_s = toml_s.replace("cpumask=31", "cpumask=255")
if "rk3588-gpu=0" in toml_s:
    toml_s = toml_s.replace("rk3588-gpu=0", "rk3588-gpu=1 rk3588-gpu-min=300 rk3588-gpu-max=800")
toml_b = toml_s.encode("utf-8")
kern_b = subprocess.check_output(["mtype", "-i", str(base_img), "::/EFI/UniXNU/Payloads/kernel.macho"])
adt_b = subprocess.check_output(["mtype", "-i", str(base_img), "::/EFI/UniXNU/Payloads/kernel.macho.adt"])

assert hashlib.sha256(kern_b).hexdigest() == exp_ksha, "Frozen kernel SHA-256 mismatch!"
assert len(adt_b) == exp_adt, "Frozen ADT byte size mismatch!"

pay = scratch / "EFI/UniXNU/Payloads"
pay.mkdir(parents=True)
(scratch / "EFI/UniXNU/unixnu.toml").write_bytes(toml_b)
(pay / "kernel.macho").write_bytes(kern_b)
(pay / "kernel.macho.adt").write_bytes(adt_b)
(pay / "kernel.macho.trustcache").write_bytes(tc_bundle)
shutil.copyfile(addon_path, pay / "kernel.macho.gpuaddon")

out_img = scratch / "payload.img"
subprocess.run(["mformat", "-C", "-F", "-d", "1", "-T", str(148 * 2048), "-v", "SEQUOIAPRB", "-i", str(out_img), "::"], check=True)
subprocess.run(["mcopy", "-i", str(out_img), "-s", str(scratch / "EFI"), "::/"], check=True)

assert subprocess.check_output(["mtype", "-i", str(out_img), "::/EFI/UniXNU/Payloads/kernel.macho"]) == kern_b
assert subprocess.check_output(["mtype", "-i", str(out_img), "::/EFI/UniXNU/Payloads/kernel.macho.adt"]) == adt_b
assert subprocess.check_output(["mtype", "-i", str(out_img), "::/EFI/UniXNU/Payloads/kernel.macho.trustcache"]) == tc_bundle
assert subprocess.check_output(["mtype", "-i", str(out_img), "::/EFI/UniXNU/Payloads/kernel.macho.gpuaddon"]) == addon_path.read_bytes()

img_sha = hashlib.sha256(out_img.read_bytes()).hexdigest()
shutil.copyfile(out_img, base_img)
if probe_id:
    numbered = root / f"build/sequoia-xnu/sequoia-probe-{probe_id}.img"
    shutil.copyfile(out_img, numbered)
    print(f"[pack-probe] Wrote {numbered.name} (148 MiB, sha256={img_sha})")
else:
    print(f"[pack-probe] Updated sequoia-probe.img (148 MiB, sha256={img_sha})")
PY

if [ -n "$PROBE_ID" ]; then
  "$REPO_ROOT/scripts/ops/manage-artifacts.sh" --keep 5
fi

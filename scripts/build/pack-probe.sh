#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Deterministic 148 MiB SEQUOIAPRB FAT32 image packager with frozen-kernel bit-identity enforcement.
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)/common.sh"

PROBE_ID="${1:-}"
init_scratch

python3 - "$REPO_ROOT" "$FIREFLY_SCRATCH" "$FROZEN_KERNEL_TRANSLATED_SHA256" "$FROZEN_ADT_BYTES" "$PROBE_ID" "$FROZEN_KERNEL_REL" <<'PY'
import hashlib, json, shutil, struct, subprocess, sys, uuid, zlib
from pathlib import Path

root = Path(sys.argv[1])
scratch = Path(sys.argv[2])
exp_ksha = sys.argv[3]
exp_adt = int(sys.argv[4])
probe_id = sys.argv[5]
frozen_kernel_rel = sys.argv[6]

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
    toml_s = toml_s.replace("rk3588-gpu=0", "rk3588-gpu=1 rk3588-gpu-min=300 rk3588-gpu-max=900")
if "rk3588-gpu-max=800" in toml_s:
    toml_s = toml_s.replace("rk3588-gpu-max=800", "rk3588-gpu-max=900")
if "mali-pool=320" in toml_s:
    toml_s = toml_s.replace("mali-pool=320", "mali-pool=1024")
if "mali-pool=512" in toml_s:
    toml_s = toml_s.replace("mali-pool=512", "mali-pool=1024")
if "mali-pool=768" in toml_s:
    toml_s = toml_s.replace("mali-pool=768", "mali-pool=1024")
if "vsync=60 " in toml_s and "vsync-fixed=" not in toml_s:
    toml_s = toml_s.replace("vsync=60 ", "vsync=60 vsync-fixed=1 ")
if "bt-transport-override=" not in toml_s:
    toml_s = toml_s.replace("rk3588-lowram=1\"", "rk3588-lowram=1 bt-transport-override=0\"")
toml_b = toml_s.encode("utf-8")
kern_b = (root / frozen_kernel_rel).read_bytes()
adt_b = subprocess.check_output(["mtype", "-i", str(base_img), "::/EFI/UniXNU/Payloads/kernel.macho.adt"])

assert hashlib.sha256(kern_b).hexdigest() == exp_ksha, "Frozen kernel SHA-256 mismatch!"

def ensure_adt_sysinfo(raw: bytes) -> bytes:
    """Idempotently ensure /product/product-soc-name, /chosen/dram-*, and /efi/platform in ADT."""
    def parse(off):
        nprops, nch = struct.unpack_from("<II", raw, off)
        pos = off + 8
        props = []
        for _ in range(nprops):
            nm = raw[pos:pos+32].split(b"\x00", 1)[0]
            ln_raw = struct.unpack_from("<I", raw, pos+32)[0]
            ln = ln_raw & 0x7fffffff
            val = raw[pos+36:pos+36+ln]
            props.append((nm, ln_raw & 0x80000000, val))
            pos += 36 + ((ln + 3) & ~3)
        children = []
        for _ in range(nch):
            ch, pos = parse(pos)
            children.append(ch)
        return [props, children], pos
    def node_name(node):
        for nm, _, val in node[0]:
            if nm == b"name":
                return val.split(b"\x00", 1)[0]
        return b""
    def set_prop(node, key: bytes, val: bytes):
        for i, (nm, fl, _) in enumerate(node[0]):
            if nm == key:
                node[0][i] = (nm, fl, val)
                return
        node[0].append((key, 0, val))
    def find_child(node, name: bytes):
        for ch in node[1]:
            if node_name(ch) == name:
                return ch
        return None
    def encode(node) -> bytes:
        out = bytearray(struct.pack("<II", len(node[0]), len(node[1])))
        for nm, fl, val in node[0]:
            assert len(nm) < 32
            out += nm.ljust(32, b"\x00")
            out += struct.pack("<I", fl | len(val))
            out += val + bytes((-len(val)) & 3)
        for ch in node[1]:
            out += encode(ch)
        return bytes(out)

    tree, end = parse(0)
    assert end == len(raw), f"ADT parse trailing bytes: {end} != {len(raw)}"
    defaults = find_child(tree, b"defaults")
    if defaults is not None:
        # Bare-metal RK3588S: clear vmm-present so unmodified bluetoothd enables bm3_usb
        # instead of exiting with APPLE_VIRTUAL ("running inside a Virtual Machine").
        # com.apple.watchdogd is disabled via launchctl.
        set_prop(defaults, b"vmm-present", struct.pack("<I", 0))
    prod = find_child(tree, b"product")
    if prod is not None:
        set_prop(prod, b"product-soc-name", b"Rockchip RK3588S\x00")
        set_prop(prod, b"udid-version", struct.pack("<I", 2))
    chosen = find_child(tree, b"chosen")
    if chosen is not None:
        set_prop(chosen, b"dram-type", b"LPDDR4")
        set_prop(chosen, b"dram-vendor", b"Rockchip 64-bit")
        for nm, fl, val in chosen[0]:
            if nm == b"nvram-proxy-data" and len(val) == 8192 and val[0x24:0x2a] == b"common":
                nb = bytearray(val)
                # CHRP common partition (0x0030..0x0830): 0xFF NN encodes NN zero bytes per IONVRAMCHRPHandler.cpp.
                entries = (
                    b"bluetoothExternalDongleFailed=\xff\x01\x00"
                    b"bluetoothInternalControllerInfo=\xff\x0e\x00"
                    b"bluetoothHostControllerSwitchBehavior=never\x00"
                )
                nb[0x30:0x830] = b"\x00" * 0x800
                nb[0x30:0x30 + len(entries)] = entries
                struct.pack_into("<I", nb, 0x10, zlib.adler32(bytes(nb[0x14:])) & 0xffffffff)
                set_prop(chosen, b"nvram-proxy-data", bytes(nb))
                break
    efi = find_child(tree, b"efi")
    if efi is None:
        efi = [[(b"name", 0, b"efi\x00")], []]
        tree[1].append(efi)
    plat = find_child(efi, b"platform")
    if plat is None:
        plat = [[(b"name", 0, b"platform\x00")], []]
        efi[1].append(plat)
    set_prop(plat, b"chassis-type", b"Mini")
    set_prop(plat, b"Model", b"ROC-RK3588S-PC V12\x00")
    set_prop(plat, b"SystemSerialNumber", b"FFRK3588S008\x00")
    return encode(tree)

adt_b = ensure_adt_sysinfo(adt_b)
assert len(adt_b) == exp_adt, f"ADT byte size mismatch: {len(adt_b)} != {exp_adt}"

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

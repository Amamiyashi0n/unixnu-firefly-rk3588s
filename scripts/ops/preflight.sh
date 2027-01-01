#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# 16-point Repository Hygiene, Dual-Directive, Toolchain & Frozen-Kernel Doctor.
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)/common.sh"

PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); printf '  [PASS %02d] %s\n' "$PASS" "$1"; }
fail() { FAIL=$((FAIL + 1)); printf '  [FAIL]    %s\n' "$1" >&2; }

echo "=== Firefly RK3588S macOS Sequoia Repository & Hardware Preflight Doctor ==="

# 1. Root directory whitelist check (no misplaced files in repo root!)
stray_root=()
while IFS= read -r item; do
  [ "$item" = "." ] || [ "$item" = ".." ] || [ "$item" = ".agent-tmp" ] && continue
  allowed=0
  for a in "${ALLOWED_ROOT_ITEMS[@]}"; do
    if [ "$item" = "$a" ]; then allowed=1; break; fi
  done
  [ "$allowed" -eq 1 ] || stray_root+=("$item")
done < <(ls -a "$REPO_ROOT")
if [ "${#stray_root[@]}" -eq 0 ]; then
  ok "Workspace root strictly clean (zero misplaced files)"
else
  fail "Misplaced items in workspace root: ${stray_root[*]}"
fi

# 2. .gitignore present & covers .agent-tmp/, *.bak*, __pycache__/
if [ -f "$REPO_ROOT/.gitignore" ] && grep -q '\.agent-tmp/' "$REPO_ROOT/.gitignore" && grep -q '\*\.bak' "$REPO_ROOT/.gitignore"; then
  ok "Root .gitignore present and enforces anti-clutter exclusions"
else
  fail "Root .gitignore missing or incomplete"
fi

# 3. No lingering .agent-tmp directory at rest
if [ ! -e "$REPO_ROOT/.agent-tmp" ]; then
  ok "No lingering .agent-tmp scratch directory at rest"
else
  fail ".agent-tmp exists at rest (run './firefly.sh prune')"
fi

# 4. Zero *.bak*, *.orig, *~, or __pycache__ across source/tool/plugin trees
bak_hits="$(find "$REPO_ROOT/tools" "$REPO_ROOT/scripts" "$REPO_ROOT/platform" "$REPO_ROOT/firmware" "$REPO_ROOT/patches" "$REPO_ROOT/docs" "$REPO_ROOT/build/sequoia-metal/plugin-macos" -maxdepth 5 \( -name '*.bak*' -o -name '*.orig' -o -name '*~' -o -name '__pycache__' \) 2>/dev/null | head -n 10 || true)"
if [ -z "$bak_hits" ]; then
  ok "Zero *.bak*, *.orig, *~, or __pycache__ across source, tool & plugin trees"
else
  fail "Backup/cache clutter detected: $bak_hits"
fi

# 5. Host /tmp hygiene check (zero stray Firefly probe/uart scratch files)
tmp_stray="$(python3 - <<'PY'
import os
from pathlib import Path
keep = (".X", ".com.google.Chrome", "org.chromium.Chromium", "scoped_dir", "RustDesk", "adb.", "unixnu-firefly-rk3588s-push", "boot-backup", "codex-", "node-compile-cache", "systemd-", "ssh-", "tmux-", "pulse-", "snap-", "mcp-", "web2", "esp_idf_", "hsperfdata_", "wowtype-", "xauth_")
bad = []
for p in Path("/tmp").iterdir():
    try:
        st = p.lstat()
    except OSError:
        continue
    if st.st_uid == os.getuid() and not p.name.startswith(".") and not p.name.startswith(keep):
        bad.append(p.name)
print(" ".join(sorted(bad)[:10]))
PY
)"
if [ -z "$tmp_stray" ]; then
  ok "Host /tmp clean of stray Firefly debug/probe scratch files"
else
  fail "Stray files in /tmp: $tmp_stray (run './firefly.sh prune')"
fi

# 6. Build directory artifact cap (<= 6 sequoia-probe-*.img + SHA256SUMS ledger present)
img_cnt="$(find "$REPO_ROOT/build/sequoia-xnu" -maxdepth 1 -name 'sequoia-probe-*.img' 2>/dev/null | wc -l)"
if [ -s "$REPO_ROOT/build/sequoia-xnu/SHA256SUMS" ] && [ "$img_cnt" -le 6 ]; then
  ok "build/sequoia-xnu pruned ($img_cnt milestone images retained) with SHA256SUMS ledger"
else
  fail "build/sequoia-xnu unpruned (count=$img_cnt) or missing SHA256SUMS"
fi

# 7. Inventory INDEX.md & zero empty logs
empty_inv="$(find "$REPO_ROOT/inventory" -maxdepth 2 -type f -empty 2>/dev/null | head -n 5 || true)"
if [ -s "$REPO_ROOT/inventory/INDEX.md" ] && [ -s "$REPO_ROOT/inventory/SHA256SUMS" ] && [ -z "$empty_inv" ]; then
  ok "inventory/ indexed (INDEX.md + SHA256SUMS) with zero empty logs"
else
  fail "inventory/ missing INDEX.md/SHA256SUMS or has empty logs: $empty_inv"
fi

# 8. Standing Directive #1 across all 6 .agent/ files: 尽量不要我进行手动重启操作
miss_reset=()
for af in "${AGENT_FILES[@]}"; do
  grep -q '尽量不要我进行手动重启操作' "$REPO_ROOT/$af" || miss_reset+=("$af")
done
if [ "${#miss_reset[@]}" -eq 0 ]; then
  ok "All 6 .agent/ files record permanent Zero-Manual-Reset rule (尽量不要我进行手动重启操作)"
else
  fail "Missing 尽量不要我进行手动重启操作 in: ${miss_reset[*]}"
fi

# 9. Standing Directive #2 across all 6 .agent/ files: 注意进行仓库文件的管理 / 不要东西乱放
miss_hyg=()
for af in "${AGENT_FILES[@]}"; do
  grep -q '不要东西乱放' "$REPO_ROOT/$af" || miss_hyg+=("$af")
done
if [ "${#miss_hyg[@]}" -eq 0 ]; then
  ok "All 6 .agent/ files record permanent Repository Hygiene rule (不要东西乱放)"
else
  fail "Missing 不要东西乱放 in: ${miss_hyg[*]}"
fi

# 10. Safe Linux DTB safety in tools/recovery/rescue*.py (never mount mmcblk0p7!)
if grep -q '/rk-kernel\.dtb' "$REPO_ROOT/tools/recovery/rescue-linux.py" "$REPO_ROOT/tools/recovery/rescue-to-linux.py" 2>/dev/null; then
  fail "Unsafe /rk-kernel.dtb found in tools/recovery/rescue*.py"
else
  ok "All rescue scripts enforce /rk-kernel-no-userdata.dtb (APFS mmcblk0p7 protected)"
fi

# 11. Cross-compiler & SDK availability
SDK_PATH="$(find_macos_sdk || true)"
if [ -x "$FIREFLY_LLVM_CLANG" ] && [ -x "$FIREFLY_CLT_BIN/ld" ] && [ -n "$SDK_PATH" ] && [ -d "$FIREFLY_SDK_STUBS/System/Library/Frameworks" ]; then
  ok "arm64e Cross-Toolchain (clang-24 + cctools ld64 + macOS SDK + sdk-stubs) ready"
else
  fail "Missing cross-toolchain or macOS SDK"
fi

# 12. Frozen prelinked kernel SHA-256 invariant
if [ -f "$REPO_ROOT/$FROZEN_KERNEL_REL" ] && [ "$(sha256sum "$REPO_ROOT/$FROZEN_KERNEL_REL" | awk '{print $1}')" = "$FROZEN_KERNEL_TRANSLATED_SHA256" ]; then
  ok "Frozen prelinked kernel ($(basename "$FROZEN_KERNEL_REL")) SHA-256 verified"
else
  fail "Frozen prelinked kernel missing or modified"
fi

# 13. NGPUADD2 & TrustCache CDHash 1-to-1 integrity
if python3 - "$REPO_ROOT" <<'PY'
import hashlib, importlib.util, json, struct, sys
from pathlib import Path
root = Path(sys.argv[1])
spec = importlib.util.spec_from_file_location("aad", str(root / "build/sequoia-xnu/tree-sequoia-clean/scripts/addon-add-dir.py"))
aad = importlib.util.module_from_spec(spec)
spec.loader.exec_module(aad)
files = dict((n, b) for n, m, b in aad.read(str(root / "build/sequoia-metal/plugin-macos/NativeMaliMetal.gpuaddon")))
cd_map = json.loads((root / "build/sequoia-metal/plugin-macos/cdhashes.json").read_text())
def cdhash(b):
    _, _, _, _, ncmds = struct.unpack_from("<IIIII", b, 0)
    off, cs_off = 32, 0
    for _ in range(ncmds):
        cmd, sz = struct.unpack_from("<II", b, off)
        if cmd == 0x1d:
            cs_off = struct.unpack_from("<I", b, off + 8)[0]
            break
        off += sz
    _, _, cnt = struct.unpack_from(">III", b, cs_off)
    for i in range(cnt):
        _, so = struct.unpack_from(">II", b, cs_off + 12 + i * 8)
        p = cs_off + so
        cm, cl = struct.unpack_from(">II", b, p)
        if cm == 0xfade0c02 and b[p + 37] == 2:
            return hashlib.sha256(b[p:p+cl]).hexdigest()[:40]
    return None
for k in ("FireflyPlayer", "FireflyGicTmr64Studio", "FireflyPinNoc64Studio", "FireflyCruPll64Studio", "FireflyPhpAud64Studio", "FireflyUsbSys64Studio", "FireflyMipiVi64Studio", "FireflyPvtmCodecStudio", "FireflyGpuAudStudio", "FireflyVopUsbStudio", "FireflyVoDphyStudio", "FireflySramStudio", "FireflyEmmcStudio", "FireflyGicStudio", "FireflyPmuStudio", "FireflyIommuStudio", "FireflyKernelStudio", "FireflyFabricStudio", "FireflySiliconStudio", "FireflyMaritimeStudio", "FireflyDispatchStudio", "FireflyBroadcastStudio", "FireflyCinemaStudio", "FireflyLithoStudio", "FireflyCortexStudio", "FireflyGridStudio", "FireflyRoboticsStudio", "FireflyAeroStudio", "FireflyOceanStudio", "FireflyAstroStudio", "FireflyClimateStudio", "FireflyMaterialsStudio", "FireflyBioChemStudio", "FireflyOrbitStudio", "FireflySeismicStudio", "FireflyAcousticStudio", "FireflyPlasmaStudio", "FireflyPhotonicsStudio", "FireflyQuantumStudio", "FireflyLatticeStudio", "FireflyDynamicsStudio", "FireflySpatialStudio", "FireflySemanticStudio", "FireflyScriptStudio", "FireflyRenderStudio", "FireflySignalLab", "firefly-4k-codec-bench", "firefly-hdr10-vt-bench", "firefly-avfoundation-bench", "firefly-venc-bench", "firefly-vdec-bench", "firefly-av1d-bench", "FireflyNeuralForge", "FireflyVaultHub", "FireflyReportStudio", "FireflyBenchLab", "FireflyEdgeServer", "FireflyControlDeck", "FireflyMediaForge", "FireflyAudioStudio", "FireflyVision", "FireflyMonitor", "FireflyWireless", "firefly-wireless-bench", "firefly-wifi-scan", "firefly-adbd", "firefly-netd", "firefly-net-bench", "firefly-gmac-bench", "firefly-usb-bench", "firefly-drivers-e2e", "firefly-fabric-e2e", "firefly-cdev-mmap-e2e", "firefly-iommu-kqueue-e2e", "firefly-pmucru-ioctl-e2e", "firefly-gicphy-iov-e2e", "firefly-emmcphy-atgcd-e2e", "firefly-sramcpu-vmdup-e2e", "firefly-vodphy-sig-e2e", "firefly-vopusb-poll-e2e", "firefly-gpuaud-vnode-e2e", "firefly-pvtmcap-full32-e2e", "firefly-mipivi64-e2e", "firefly-usbsys64-e2e", "firefly-phpaud64-e2e", "firefly-crupll64-e2e", "firefly-pinnoc64-e2e", "firefly-gictmr64-e2e"):
    assert cdhash(files[f"GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/{k}"]) == cd_map[k], k
PY
then
  ok "NativeMaliMetal.gpuaddon & cdhashes.json 1-to-1 CDHash audit verified"
else
  fail "gpuaddon / cdhashes.json mismatch"
fi

# 14. Active sequoia-probe.img kernel & ADT bit-identity
if python3 - "$REPO_ROOT" "$FROZEN_KERNEL_TRANSLATED_SHA256" "$FROZEN_ADT_BYTES" <<'PY'
import hashlib, subprocess, sys
from pathlib import Path
root, exp_ksha, exp_adt = Path(sys.argv[1]), sys.argv[2], int(sys.argv[3])
img = root / "build/sequoia-xnu/sequoia-probe.img"
assert img.is_file() and img.stat().st_size == 155189248
kb = subprocess.check_output(["mtype", "-i", str(img), "::/EFI/UniXNU/Payloads/kernel.macho"])
ab = subprocess.check_output(["mtype", "-i", str(img), "::/EFI/UniXNU/Payloads/kernel.macho.adt"])
assert hashlib.sha256(kb).hexdigest() == exp_ksha
assert len(ab) == exp_adt
PY
then
  ok "Active sequoia-probe.img (148 MiB) carries bit-identical translated kernel & ADT"
else
  fail "sequoia-probe.img kernel/ADT verification failed"
fi

# 15. UART2 host device presence
if [ -c "$FIREFLY_UART_DEV" ]; then
  ok "UART2 console adapter ($FIREFLY_UART_DEV @ $FIREFLY_UART_BAUD) present"
else
  fail "UART2 device $FIREFLY_UART_DEV missing"
fi

# 16. Non-intrusive ADB board online check
if adb devices | grep -q "^$FIREFLY_ADB_SERIAL[[:space:]]*device$"; then
  ok "Firefly ROC-RK3588S-PC ($FIREFLY_ADB_SERIAL) online on macOS Sequoia ADB"
else
  fail "ADB device $FIREFLY_ADB_SERIAL not online (run './firefly.sh heal-adb')"
fi

echo "=== Preflight Summary: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]

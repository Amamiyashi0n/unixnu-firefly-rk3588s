#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Clean zero-clutter data-driven cross-compiler for Firefly macOS Sequoia userspace packages.
# Profiles: core (15 essential daemons/benches/apps) | e2e (17 cdev suites) | studios (49 coverage apps) | all (81) | <target...>
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)/common.sh"

TARGET="${1:-all}"
SDK_PATH="$(find_macos_sdk)"
init_scratch

# --- Target Profiles ---
CORE_TARGETS=(
  FireflyWireless FireflyStatusBar FireflyMonitor FireflyVision FireflyAudioStudio
  FireflyMediaForge FireflyControlDeck FireflyEdgeServer FireflyAudio
  firefly-adbd firefly-netd firefly-net-bench
  firefly-wifi-scan firefly-wifi-sta firefly-wifi-xpc-stub firefly-sp-hook firefly-bt firefly-wireless-bench
  firefly-gmac-bench firefly-usb-bench firefly-usbhci firefly-drivers-e2e
)

E2E_TARGETS=(
  firefly-fabric-e2e firefly-cdev-mmap-e2e firefly-iommu-kqueue-e2e
  firefly-pmucru-ioctl-e2e firefly-gicphy-iov-e2e firefly-emmcphy-atgcd-e2e
  firefly-sramcpu-vmdup-e2e firefly-vodphy-sig-e2e firefly-vopusb-poll-e2e
  firefly-gpuaud-vnode-e2e firefly-pvtmcap-full32-e2e firefly-mipivi64-e2e
  firefly-usbsys64-e2e firefly-phpaud64-e2e firefly-crupll64-e2e
  firefly-pinnoc64-e2e firefly-gictmr64-e2e
)

STUDIO_TARGETS=(
  FireflyGicTmr64Studio FireflyPinNoc64Studio FireflyCruPll64Studio FireflyPhpAud64Studio
  FireflyUsbSys64Studio FireflyMipiVi64Studio FireflyPvtmCodecStudio FireflyGpuAudStudio
  FireflyVopUsbStudio FireflyVoDphyStudio FireflySramStudio FireflyEmmcStudio
  FireflyGicStudio FireflyPmuStudio FireflyIommuStudio FireflyKernelStudio
  FireflyFabricStudio FireflySiliconStudio FireflyMaritimeStudio FireflyDispatchStudio
  FireflyBroadcastStudio FireflyCinemaStudio FireflyLithoStudio FireflyCortexStudio
  FireflyGridStudio FireflyRoboticsStudio FireflyAeroStudio FireflyOceanStudio
  FireflyAstroStudio FireflyClimateStudio FireflyMaterialsStudio FireflyBioChemStudio
  FireflyOrbitStudio FireflySeismicStudio FireflyAcousticStudio FireflyPlasmaStudio
  FireflyPhotonicsStudio FireflyQuantumStudio FireflyLatticeStudio FireflyDynamicsStudio
  FireflySpatialStudio FireflySemanticStudio FireflyScriptStudio FireflyRenderStudio
  FireflySignalLab FireflyNeuralForge FireflyVaultHub FireflyReportStudio FireflyBenchLab
)

ALL_TARGETS=("${STUDIO_TARGETS[@]}" "${CORE_TARGETS[@]}" "${E2E_TARGETS[@]}")

# --- Compilation Helpers (exact flag parity with historical recipes) ---
resolve_app_dir() {
  local name="$1"
  if [ -d "$REPO_ROOT/platform/apps/core/$name" ]; then
    printf '%s\n' "$REPO_ROOT/platform/apps/core/$name"
  else
    printf '%s\n' "$REPO_ROOT/platform/apps/studios/$name"
  fi
}

build_mm_app() {
  local name="$1"; shift
  local app_dir
  app_dir="$(resolve_app_dir "$name")"
  "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
    -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
    "$@" \
    -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
    -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
    -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
    -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
    -Wall -Wextra -Wno-deprecated-declarations \
    -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
    -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
    -framework AppKit -framework Foundation -framework CoreFoundation \
    -framework Metal -framework QuartzCore -framework IOSurface \
    -framework CoreGraphics -framework ImageIO -framework IOKit \
    "$app_dir/$name.mm" \
    -o "$FIREFLY_SCRATCH/$name"
}

build_c_bin() {
  local arch="$1" pkg_rel="$2" name="$3"; shift 3
  "$FIREFLY_LLVM_CLANG" \
    -target "${arch}-apple-macos15.0" -isysroot "$SDK_PATH" \
    -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
    -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
    -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
    "$@" \
    "$REPO_ROOT/platform/drivers/$pkg_rel/$name.c" \
    -o "$FIREFLY_SCRATCH/$name"
}

build_one() {
  local name="$1"
  case "$name" in
    # Group A: arm64e Aqua apps with -framework Security
    FireflyGicTmr64Studio|FireflyPinNoc64Studio|FireflyCruPll64Studio|FireflyPhpAud64Studio|\
    FireflyUsbSys64Studio|FireflyMipiVi64Studio|FireflyPvtmCodecStudio|FireflyGpuAudStudio|\
    FireflyVopUsbStudio|FireflyVoDphyStudio|FireflySramStudio|FireflyEmmcStudio|\
    FireflyGicStudio|FireflyPmuStudio|FireflyIommuStudio|FireflyKernelStudio|\
    FireflyFabricStudio|FireflySiliconStudio|FireflyMaritimeStudio|FireflyDispatchStudio|\
    FireflyBroadcastStudio|FireflyCinemaStudio|FireflyLithoStudio)
      build_mm_app "$name" -framework Security
      ;;
    # Group B: arm64e Aqua apps with libxml2 include
    FireflyRoboticsStudio|FireflyPlasmaStudio)
      build_mm_app "$name" -I"$SDK_PATH/usr/include/libxml2"
      ;;
    # Group C: arm64e Aqua apps with CoreAudio + pthread
    FireflySignalLab|FireflyAudioStudio|FireflyStatusBar)
      build_mm_app "$name" -lpthread -framework CoreAudio
      ;;
    # Group D: arm64e Aqua app with pthread
    FireflyEdgeServer)
      build_mm_app "$name" -lpthread
      ;;
    # Group E: Standard arm64e Aqua apps
    FireflyCortexStudio|FireflyGridStudio|FireflyAeroStudio|FireflyOceanStudio|\
    FireflyAstroStudio|FireflyClimateStudio|FireflyMaterialsStudio|FireflyBioChemStudio|\
    FireflyOrbitStudio|FireflySeismicStudio|FireflyAcousticStudio|FireflyPhotonicsStudio|\
    FireflyQuantumStudio|FireflyLatticeStudio|FireflyDynamicsStudio|FireflySpatialStudio|\
    FireflySemanticStudio|FireflyScriptStudio|FireflyRenderStudio|FireflyNeuralForge|\
    FireflyVaultHub|FireflyReportStudio|FireflyBenchLab|FireflyControlDeck|\
    FireflyMediaForge|FireflyVision|FireflyMonitor|FireflyWireless)
      build_mm_app "$name"
      ;;
    # Group E2: arm64e CoreAudio HAL AudioServerPlugIn bundle
    FireflyAudio)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations -B"$FIREFLY_CLT_BIN" \
        -bundle -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -Wl,-exported_symbol,_FireflyAudio_Create \
        -framework CoreFoundation -framework IOKit \
        "$REPO_ROOT/platform/drivers/core/Rk3588Audio/FireflyAudioPlugIn.c" \
        -o "$FIREFLY_SCRATCH/FireflyAudio"
      ;;
    # Group F: arm64/arm64e C daemons & wireless tools
    firefly-wifi-scan|firefly-bt|firefly-wireless-bench) build_c_bin arm64 core/Rk3588Wireless "$name" ;;
    firefly-wifi-xpc-stub|firefly-sp-hook)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -fobjc-arc -fno-objc-exceptions -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework Foundation -framework CoreFoundation \
        "$REPO_ROOT/platform/drivers/core/Rk3588Wireless/$name.m" \
        -o "$FIREFLY_SCRATCH/$name"
      ;;
    firefly-wifi-sta)
      build_c_bin arm64e core/Rk3588Wireless "$name" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" -framework CoreFoundation -lpthread
      ;;
    firefly-adbd)                             build_c_bin arm64 core/Rk3588UsbAdb "$name" ;;
    # Group G: Networking daemon & bench
    firefly-netd)
      build_c_bin arm64e core/Rk3588Net "$name" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" -framework CoreFoundation
      ;;
    firefly-net-bench)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework Foundation -framework CoreFoundation \
        "$REPO_ROOT/platform/drivers/core/Rk3588Net/firefly-net-bench.mm" \
        -o "$FIREFLY_SCRATCH/firefly-net-bench"
      ;;
    # Group H: arm64e C hardware benchmarks & /dev/rk* E2E suites
    firefly-gmac-bench)         build_c_bin arm64e core/Rk3588Gmac1 "$name" ;;
    firefly-usb-bench)          build_c_bin arm64e core/Rk3588UsbHost "$name" ;;
    firefly-usbhci)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -fobjc-arc -fno-objc-exceptions -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework Foundation -framework CoreFoundation -framework IOKit -framework IOUSBHost \
        "$REPO_ROOT/platform/drivers/core/Rk3588UsbHost/firefly-usbhci.m" \
        -o "$FIREFLY_SCRATCH/$name"
      ;;
    firefly-drivers-e2e)        build_c_bin arm64e telemetry/Rk3588BoardIo "$name" ;;
    firefly-fabric-e2e)         build_c_bin arm64e telemetry/Rk3588SysFabric "$name" ;;
    firefly-cdev-mmap-e2e)      build_c_bin arm64e telemetry/Rk3588NocQos "$name" ;;
    firefly-iommu-kqueue-e2e)   build_c_bin arm64e telemetry/Rk3588IommuCru "$name" ;;
    firefly-pmucru-ioctl-e2e)   build_c_bin arm64e telemetry/Rk3588PmuCru "$name" ;;
    firefly-gicphy-iov-e2e)     build_c_bin arm64e telemetry/Rk3588GicPinPhy "$name" ;;
    firefly-emmcphy-atgcd-e2e)  build_c_bin arm64e telemetry/Rk3588EmmcPhyGrf "$name" ;;
    firefly-sramcpu-vmdup-e2e)  build_c_bin arm64e telemetry/Rk3588SramCpuTopo "$name" ;;
    firefly-vodphy-sig-e2e)     build_c_bin arm64e telemetry/Rk3588VoDphyClk "$name" ;;
    firefly-vopusb-poll-e2e)    build_c_bin arm64e telemetry/Rk3588VopUsbDisp "$name" ;;
    firefly-gpuaud-vnode-e2e)   build_c_bin arm64e telemetry/Rk3588GpuAudSpi "$name" ;;
    firefly-pvtmcap-full32-e2e) build_c_bin arm64e telemetry/Rk3588PvtmCodecCap "$name" ;;
    firefly-mipivi64-e2e)       build_c_bin arm64e telemetry/Rk3588MipiDispVi64 "$name" ;;
    firefly-usbsys64-e2e)       build_c_bin arm64e telemetry/Rk3588UsbSysBus64 "$name" ;;
    firefly-phpaud64-e2e)       build_c_bin arm64e telemetry/Rk3588PhpAudPwr64 "$name" ;;
    firefly-crupll64-e2e)       build_c_bin arm64e telemetry/Rk3588CruPllClk64 "$name" ;;
    firefly-pinnoc64-e2e)       build_c_bin arm64e telemetry/Rk3588PinNocDdr64 "$name" ;;
    firefly-gictmr64-e2e)       build_c_bin arm64e telemetry/Rk3588GicTmrWdt64 "$name" ;;
    *)
      echo "Unknown target: $name (profiles: core, e2e, studios, all; or any package target name)" >&2
      exit 2
      ;;
  esac
}

case "$TARGET" in
  all)     TARGETS=("${ALL_TARGETS[@]}") ;;
  core)    TARGETS=("${CORE_TARGETS[@]}") ;;
  e2e)     TARGETS=("${E2E_TARGETS[@]}") ;;
  studios) TARGETS=("${STUDIO_TARGETS[@]}") ;;
  *)       TARGETS=("$@") ;;
esac

for t in "${TARGETS[@]}"; do
  echo "[build-userland] Compiling $t -> ephemeral scratch..."
  build_one "$t"
done

python3 - "$REPO_ROOT" "$FIREFLY_SCRATCH" "${TARGETS[@]}" <<'PY'
import hashlib, importlib.util, json, struct, subprocess, sys
from pathlib import Path

root = Path(sys.argv[1])
scratch = Path(sys.argv[2])
targets = sys.argv[3:]

def calc_cdhash(b: bytes) -> str:
    _, _, _, _, ncmds = struct.unpack_from("<IIIII", b, 0)
    off, cs_off = 32, 0
    for _ in range(ncmds):
        cmd, sz = struct.unpack_from("<II", b, off)
        if cmd == 0x1d:
            cs_off = struct.unpack_from("<I", b, off + 8)[0]
            break
        off += sz
    assert cs_off > 0
    _, _, cnt = struct.unpack_from(">III", b, cs_off)
    for i in range(cnt):
        _, so = struct.unpack_from(">II", b, cs_off + 12 + i * 8)
        p = cs_off + so
        cm, cl = struct.unpack_from(">II", b, p)
        if cm == 0xfade0c02 and b[p + 37] == 2:
            return hashlib.sha256(b[p:p+cl]).hexdigest()[:40]
    raise RuntimeError("Missing SHA-256 CodeDirectory")

spec = importlib.util.spec_from_file_location("aad", str(root / "build/sequoia-xnu/tree-sequoia-clean/scripts/addon-add-dir.py"))
aad = importlib.util.module_from_spec(spec)
spec.loader.exec_module(aad)
addon_path = root / "build/sequoia-metal/plugin-macos/NativeMaliMetal.gpuaddon"
cd_path = root / "build/sequoia-metal/plugin-macos/cdhashes.json"

files = aad.read(str(addon_path))
cd_map = json.loads(cd_path.read_text())

def put_file(name: str, mode: int, data: bytes):
    global files
    files = [(n, m & 0o777, b) for (n, m, b) in files if n != name] + [(name, mode, data)]

for t in targets:
    data = (scratch / t).read_bytes()
    h = calc_cdhash(data)
    cd_map[t] = h
    if t == "FireflyAudio":
        put_file("Audio/Plug-Ins/HAL/FireflyAudio.driver/Contents/MacOS/FireflyAudio", 0o755, data)
        ap = root / "platform/drivers/core/Rk3588Audio/Info.plist"
        if ap.is_file():
            put_file("Audio/Plug-Ins/HAL/FireflyAudio.driver/Contents/Info.plist", 0o644, ap.read_bytes())
        print(f"  [OK] {t} (CoreAudio HAL bundle): {len(data)} B, CDHash={h}")
        continue
    put_file(f"GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/{t}", 0o755, data)
    plist_src = root / "platform/apps/core" / t / "Info.plist"
    if not plist_src.is_file():
        plist_src = root / "platform/apps/studios" / t / "Info.plist"
    if t.startswith("Firefly") and plist_src.is_file():
        put_file(f"GPUBundles/NativeMaliMetal.bundle/Contents/Resources/{t}-Info.plist", 0o644, plist_src.read_bytes())
    elif t == "firefly-netd":
        ld_src = root / "platform/drivers/core/Rk3588Net/org.unixnu.firefly.netd.plist"
        put_file("GPUBundles/NativeMaliMetal.bundle/Contents/Resources/org.unixnu.firefly.netd.plist", 0o644, ld_src.read_bytes())
    elif t == "firefly-wifi-sta":
        wl_src = root / "platform/drivers/core/Rk3588Wireless/org.unixnu.firefly.wifista.plist"
        put_file("GPUBundles/NativeMaliMetal.bundle/Contents/Resources/org.unixnu.firefly.wifista.plist", 0o644, wl_src.read_bytes())
    elif t == "firefly-wifi-xpc-stub":
        wx_src = root / "platform/drivers/core/Rk3588Wireless/org.unixnu.firefly.wifixpcstub.plist"
        put_file("GPUBundles/NativeMaliMetal.bundle/Contents/Resources/org.unixnu.firefly.wifixpcstub.plist", 0o644, wx_src.read_bytes())
    elif t == "firefly-usbhci":
        uh_src = root / "platform/drivers/core/Rk3588UsbHost/org.unixnu.firefly.usbhci.plist"
        put_file("GPUBundles/NativeMaliMetal.bundle/Contents/Resources/org.unixnu.firefly.usbhci.plist", 0o644, uh_src.read_bytes())
    print(f"  [OK] {t}: {len(data)} B, CDHash={h}")

# Always keep LaunchDaemon & LaunchAgent plists synchronized in the addon bundle
for ld_rel, ld_name in (
    ("platform/drivers/core/Rk3588Net/org.unixnu.firefly.netd.plist", "org.unixnu.firefly.netd.plist"),
    ("platform/drivers/core/Rk3588Wireless/org.unixnu.firefly.wifista.plist", "org.unixnu.firefly.wifista.plist"),
    ("platform/drivers/core/Rk3588Wireless/org.unixnu.firefly.wifixpcstub.plist", "org.unixnu.firefly.wifixpcstub.plist"),
    ("platform/drivers/core/Rk3588UsbHost/org.unixnu.firefly.usbhci.plist", "org.unixnu.firefly.usbhci.plist"),
    ("platform/apps/core/FireflyStatusBar/org.unixnu.firefly.statusbar.plist", "org.unixnu.firefly.statusbar.plist"),
):
    lp = root / ld_rel
    if lp.is_file():
        put_file(f"GPUBundles/NativeMaliMetal.bundle/Contents/Resources/{ld_name}", 0o644, lp.read_bytes())

SETUP_APPS = [
    ("FireflyGicTmr64Studio", "firefly-gictmr64-studio", "firefly-gictmr64-e2e"),
    ("FireflyPinNoc64Studio", "firefly-pinnoc64-studio", "firefly-pinnoc64-e2e"),
    ("FireflyCruPll64Studio", "firefly-crupll64-studio", "firefly-crupll64-e2e"),
    ("FireflyPhpAud64Studio", "firefly-phpaud64-studio", "firefly-phpaud64-e2e"),
    ("FireflyUsbSys64Studio", "firefly-usbsys64-studio", "firefly-usbsys64-e2e"),
    ("FireflyMipiVi64Studio", "firefly-mipivi64-studio", "firefly-mipivi64-e2e"),
    ("FireflyPvtmCodecStudio", "firefly-pvtmcodec-studio", "firefly-pvtmcap-full32-e2e"),
    ("FireflyGpuAudStudio", "firefly-gpuaud-studio", "firefly-gpuaud-vnode-e2e"),
    ("FireflyVopUsbStudio", "firefly-vopusb-studio", "firefly-vopusb-poll-e2e"),
    ("FireflyVoDphyStudio", "firefly-vodphy-studio", "firefly-vodphy-sig-e2e"),
    ("FireflySramStudio", "firefly-sram-studio", "firefly-sramcpu-vmdup-e2e"),
    ("FireflyEmmcStudio", "firefly-emmc-studio", "firefly-emmcphy-atgcd-e2e"),
    ("FireflyGicStudio", "firefly-gic-studio", "firefly-gicphy-iov-e2e"),
    ("FireflyPmuStudio", "firefly-pmu-studio", "firefly-pmucru-ioctl-e2e"),
    ("FireflyIommuStudio", "firefly-iommu-studio", "firefly-iommu-kqueue-e2e"),
    ("FireflyKernelStudio", "firefly-kernel-studio", "firefly-cdev-mmap-e2e"),
    ("FireflyFabricStudio", "firefly-fabric-studio", "firefly-fabric-e2e"),
    ("FireflySiliconStudio", "firefly-silicon-studio", None),
    ("FireflyMaritimeStudio", "firefly-maritime-studio", None),
    ("FireflyDispatchStudio", "firefly-dispatch-studio", None),
    ("FireflyBroadcastStudio", "firefly-broadcast-studio", None),
    ("FireflyCinemaStudio", "firefly-cinema-studio", None),
    ("FireflyLithoStudio", "firefly-litho-studio", None),
    ("FireflyCortexStudio", "firefly-cortex-studio", None),
    ("FireflyGridStudio", "firefly-grid-studio", None),
    ("FireflyRoboticsStudio", "firefly-robotics-studio", None),
    ("FireflyAeroStudio", "firefly-aero-studio", None),
    ("FireflyOceanStudio", "firefly-ocean-studio", None),
    ("FireflyAstroStudio", "firefly-astro-studio", None),
    ("FireflyClimateStudio", "firefly-climate-studio", None),
    ("FireflyMaterialsStudio", "firefly-materials-studio", None),
    ("FireflyBioChemStudio", "firefly-biochem-studio", None),
    ("FireflyOrbitStudio", "firefly-orbit-studio", None),
    ("FireflySeismicStudio", "firefly-seismic-studio", None),
    ("FireflyAcousticStudio", "firefly-acoustic-studio", None),
    ("FireflyPlasmaStudio", "firefly-plasma-studio", None),
    ("FireflyPhotonicsStudio", "firefly-photonics-studio", None),
    ("FireflyQuantumStudio", "firefly-quantum-studio", None),
    ("FireflyLatticeStudio", "firefly-lattice-studio", None),
    ("FireflyDynamicsStudio", "firefly-dynamics-studio", None),
    ("FireflySpatialStudio", "firefly-spatial-studio", None),
    ("FireflySemanticStudio", "firefly-semantic-studio", None),
    ("FireflyScriptStudio", "firefly-script-studio", None),
    ("FireflyRenderStudio", "firefly-render-studio", None),
    ("FireflySignalLab", "firefly-signal-lab", None),
    ("FireflyNeuralForge", "firefly-neural-forge", None),
    ("FireflyVaultHub", "firefly-vault-hub", None),
    ("FireflyReportStudio", "firefly-report-studio", None),
    ("FireflyBenchLab", "firefly-bench-lab", None),
    ("FireflyEdgeServer", "firefly-edge-server", None),
    ("FireflyControlDeck", "firefly-control-deck", None),
    ("FireflyMediaForge", "firefly-media-forge", None),
    ("FireflyAudioStudio", "firefly-audio-studio", None),
    ("FireflyVision", "firefly-vision", None),
    ("FireflyMonitor", "firefly-monitor", None),
    ("FireflyWireless", "firefly-wireless", None),
    ("FireflyStatusBar", "firefly-statusbar", None),
]

STANDALONE_BINS = [
    "firefly-gmac-bench", "firefly-usb-bench", "firefly-usbhci", "firefly-drivers-e2e",
    "firefly-netd", "firefly-net-bench", "firefly-wifi-sta", "firefly-wifi-xpc-stub",
    "firefly-sp-hook", "firefly-bt",
]

setup_map = {n: (m & 0o777, b) for (n, m, b) in files}
if "desktop/setup.sh" in setup_map:
    s_mode, s_bytes = setup_map["desktop/setup.sh"]
    s_txt = s_bytes.decode("utf-8").replace(
        "/bin/cp -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-adbd",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-adbd"
    ).replace(
        "/usr/bin/pmset -a displaysleep 0 sleep 0 2>/dev/null || true",
        "/usr/bin/pmset -g 2>/dev/null | /usr/bin/grep -q 'displaysleep[[:space:]]*0' || /usr/bin/pmset -a displaysleep 0 sleep 0 2>/dev/null || true"
    ).replace(
        "/bin/launchctl disable system/com.apple.chronod gui/501/com.apple.chronod 2>/dev/null || true\n",
        ""
    ).replace(
        "/bin/launchctl disable system/com.apple.ReportCrash.Root gui/501/com.apple.ReportCrash gui/501/com.apple.mediaanalysisd gui/501/com.apple.mediaanalysisd-access gui/501/com.apple.photoanalysisd gui/501/com.apple.parsec-fbf gui/501/com.apple.siriactionsd gui/501/com.apple.assistantd gui/501/com.apple.siriknowledged 2>/dev/null || true\n",
        ""
    )
    net_marker = "# --- FIREFLY_PROBE_220_NET_STACK ---"
    net_end = "# --- END_FIREFLY_PROBE_220_NET_STACK ---"
    block_lines = [net_marker]
    for app, cli, e2e in SETUP_APPS:
        block_lines.extend([
            f"/bin/mkdir -p /Applications/{app}.app/Contents/MacOS 2>/dev/null || true",
            f"/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/{app} /Applications/{app}.app/Contents/MacOS/{app} 2>/dev/null || true",
            f"/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/{app}-Info.plist /Applications/{app}.app/Contents/Info.plist 2>/dev/null || true",
            f"/bin/chmod 0644 /Applications/{app}.app/Contents/Info.plist 2>/dev/null || true",
            f"/bin/ln -sf /Applications/{app}.app/Contents/MacOS/{app} /usr/local/bin/{cli}",
        ])
        if e2e:
            block_lines.append(f"/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/{e2e} /usr/local/bin/{e2e}")
    for bname in STANDALONE_BINS:
        block_lines.append(f"/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/{bname} /usr/local/bin/{bname}")
    block_lines.append("/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-sp-hook /usr/local/bin/system_profiler")
    block_lines.append("/usr/local/bin/firefly-sp-hook --mount-overlay >/private/var/log/firefly-sp-overlay.log 2>&1 || true")
    block_lines.extend([
        "/bin/launchctl bootout system/org.unixnu.firefly.netd 2>/dev/null || true",
        "/bin/rm -f /Library/LaunchDaemons/org.unixnu.firefly.netd.plist /private/var/run/firefly-netd.json /private/var/run/firefly-netd.dns 2>/dev/null || true",
        "/usr/bin/killall -TERM firefly-netd 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/org.unixnu.firefly.wifista.plist /Library/LaunchDaemons/org.unixnu.firefly.wifista.plist 2>/dev/null || true",
        "/usr/sbin/chown root:wheel /Library/LaunchDaemons/org.unixnu.firefly.wifista.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Library/LaunchDaemons/org.unixnu.firefly.wifista.plist 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/org.unixnu.firefly.wifixpcstub.plist /Library/LaunchDaemons/org.unixnu.firefly.wifixpcstub.plist 2>/dev/null || true",
        "/usr/sbin/chown root:wheel /Library/LaunchDaemons/org.unixnu.firefly.wifixpcstub.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Library/LaunchDaemons/org.unixnu.firefly.wifixpcstub.plist 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/org.unixnu.firefly.usbhci.plist /Library/LaunchDaemons/org.unixnu.firefly.usbhci.plist 2>/dev/null || true",
        "/usr/sbin/chown root:wheel /Library/LaunchDaemons/org.unixnu.firefly.usbhci.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Library/LaunchDaemons/org.unixnu.firefly.usbhci.plist 2>/dev/null || true",
        "/bin/mkdir -p /Library/LaunchAgents 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/org.unixnu.firefly.statusbar.plist /Library/LaunchAgents/org.unixnu.firefly.statusbar.plist 2>/dev/null || true",
        "/usr/sbin/chown root:wheel /Library/LaunchAgents/org.unixnu.firefly.statusbar.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Library/LaunchAgents/org.unixnu.firefly.statusbar.plist 2>/dev/null || true",
        "/bin/launchctl bootstrap system /Library/LaunchDaemons/org.unixnu.firefly.wifixpcstub.plist 2>/dev/null || true",
        "/bin/launchctl bootstrap system /Library/LaunchDaemons/org.unixnu.firefly.wifista.plist 2>/dev/null || (",
        "  if [ -f /private/etc/firefly-wifi.conf ] && ! /bin/ps ax -o comm= | /usr/bin/grep -q 'firefly-wifi-sta'; then",
        "    (/usr/local/bin/firefly-wifi-sta --config=/private/etc/firefly-wifi.conf >/private/var/tmp/firefly-wifi-sta.log 2>&1) </dev/null >/dev/null 2>&1 &",
        "  fi",
        ")",
        "/bin/rm -f /private/var/tmp/firefly-usbhci.retries 2>/dev/null || true",
        "/bin/launchctl bootstrap system /Library/LaunchDaemons/org.unixnu.firefly.usbhci.plist 2>/dev/null || (",
        "  if ! /bin/ps ax -o comm= | /usr/bin/grep -q 'firefly-usbhci'; then",
        "    (/usr/local/bin/firefly-usbhci >/private/var/tmp/firefly-usbhci.log 2>&1) </dev/null >/dev/null 2>&1 &",
        "  fi",
        ")",
        "if [ -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyPlayer ] && [ -d /Applications/FireflyPlayer.app/Contents/MacOS ]; then",
        "  /bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyPlayer /Applications/FireflyPlayer.app/Contents/MacOS/FireflyPlayer 2>/dev/null || true",
        "fi",
        "for svc in com.apple.oahd com.apple.oahd-root-helper com.apple.RosettaUpdateService com.apple.iomfb_fdr_loader com.apple.ucupdate.plist com.apple.remotemanagementd com.apple.accessoryupdaterd com.apple.mdmclient.daemon com.apple.mobile.NRDUpdated com.apple.bridgeOSUpdateProxy com.apple.idleassetsd com.apple.usbctelemetryd com.apple.AssetCache.builtin com.apple.AssetCacheLocatorService com.apple.AssetCacheTetheratorService com.apple.InstallerDiagnostics.installerdiagd com.apple.SoftwareUpdateNotificationManager com.apple.liquiddetectiond com.apple.modelmanagerd com.apple.dprivacyd com.apple.mobileactivationd com.apple.security.cryptexd com.apple.nfcd com.apple.scsid com.apple.airportd com.apple.AirPlayXPCHelper com.apple.dasd com.apple.deviceinterfaced com.apple.PerfPowerServices com.apple.PerfPowerServicesExtended com.apple.PerfPowerTelemetryClientRegistrationService com.apple.spindump com.apple.watchdogd com.apple.fairplayd com.apple.thermalmonitord; do",
        "  /bin/launchctl disable \"system/$svc\" 2>/dev/null || true",
        "done",
        "for dom in user/0 user/202 gui/501; do",
        "  /bin/launchctl disable \"$dom/com.apple.contactsd\" 2>/dev/null || true",
        "done",
        "for gsvc in com.apple.dprivacyd com.apple.SoftwareUpdateNotificationManager com.apple.chronod com.apple.siriknowledged com.apple.networkserviceproxy com.apple.assistantd com.apple.corespeechd com.apple.siriinferenced com.apple.siriactionsd com.apple.BiomeAgent com.apple.homed com.apple.coreservices.useractivityd com.apple.AppSSOAgent com.apple.CoreLocationAgent com.apple.KeyboardSetupAssistant com.apple.metadata.mdwrite; do",
        "  /bin/launchctl disable \"gui/501/$gsvc\" 2>/dev/null || true",
        "done",
        "if [ -d /Applications/Safari.app ] && [ -f /Users/unixnu/Library/Preferences/com.apple.dock.plist ] && [ -x /usr/bin/python3 ]; then",
        "  /usr/bin/python3 -c 'import os,pathlib,plistlib; p=pathlib.Path(\"/Users/unixnu/Library/Preferences/com.apple.dock.plist\"); d=plistlib.loads(p.read_bytes()); c=0\nfor a in d.get(\"persistent-apps\",[]):\n td=a.get(\"tile-data\",{}); fd=td.get(\"file-data\",{})\n if \"FireflyBrowser.app\" in fd.get(\"_CFURLString\",\"\") or \"Safari.app\" in fd.get(\"_CFURLString\",\"\"): td[\"file-label\"]=\"Safari\"; td[\"bundle-identifier\"]=\"com.apple.Safari\"; fd[\"_CFURLString\"]=\"file:///System/Cryptexes/App/System/Applications/Safari.app/\"; c+=1\nif c: p.write_bytes(plistlib.dumps(d,fmt=plistlib.FMT_BINARY)); os.chown(p,501,20)' 2>/dev/null || true",
        "fi",
        "/usr/bin/defaults write /Library/Preferences/com.apple.loginwindow autoLoginUserScreenLocked -bool false 2>/dev/null || true",
        "/usr/bin/defaults write /Library/Preferences/com.apple.loginwindow askForPassword -int 0 2>/dev/null || true",
        "/usr/bin/defaults write /Library/Preferences/com.apple.loginwindow idleTime -int 0 2>/dev/null || true",
        "/usr/bin/defaults write /Library/Preferences/com.apple.Bluetooth.plist ControllerPowerState -int 1 2>/dev/null || true",
        "/bin/mkdir -p /private/etc/bluetool 2>/dev/null || true",
        "/usr/bin/touch /private/etc/bluetool/SkipBluetoothAutomaticFirmwareUpdate /private/etc/bluetool/SkipBluetoothFirmwareBoot 2>/dev/null || true",
        "if [ ! -f /Library/Preferences/com.apple.keyboardtype.plist ] && [ -x /usr/bin/python3 ]; then",
        "  /usr/bin/python3 -c 'import plistlib; open(\"/Library/Preferences/com.apple.keyboardtype.plist\",\"wb\").write(plistlib.dumps({\"keyboardtype\":{\"7-8711-0\":40}},fmt=plistlib.FMT_BINARY))' 2>/dev/null || true",
        "fi",
        "/usr/bin/defaults write /Users/unixnu/Library/Preferences/com.apple.finder ShowExternalHardDrivesOnDesktop -bool false 2>/dev/null || true",
        "/usr/sbin/chown 501:20 /Users/unixnu/Library/Preferences/com.apple.finder.plist 2>/dev/null || true",
        "if [ -x /usr/libexec/ApplicationFirewall/socketfilterfw ] && [ -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-wifi-sta ]; then",
        "  /usr/libexec/ApplicationFirewall/socketfilterfw --add /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-wifi-sta --unblockapp /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-wifi-sta --setallowsigned on --setglobalstate on >/dev/null 2>&1 || true",
        "fi",
        "/usr/sbin/systemsetup -gettimezone 2>/dev/null | /usr/bin/grep -q 'Asia/Shanghai' || /usr/sbin/systemsetup -settimezone Asia/Shanghai 2>/dev/null || true",
        "if [ -f /Users/unixnu/Library/Preferences/com.apple.HIToolbox.plist ] && [ -x /usr/bin/python3 ]; then",
        "  /usr/bin/python3 -c 'import os,pathlib,plistlib; p=pathlib.Path(\"/Users/unixnu/Library/Preferences/com.apple.HIToolbox.plist\"); d=plistlib.loads(p.read_bytes()); s=d.get(\"AppleEnabledInputSources\",[]); (not any(x.get(\"Bundle ID\")==\"com.apple.inputmethod.SCIM\" for x in s)) and (s.extend([{\"Bundle ID\":\"com.apple.inputmethod.SCIM\",\"Input Mode\":\"com.apple.inputmethod.SCIM.ITABC\",\"InputSourceKind\":\"Input Mode\"},{\"Bundle ID\":\"com.apple.inputmethod.SCIM\",\"InputSourceKind\":\"Keyboard Input Method\"}]), d.__setitem__(\"AppleEnabledInputSources\",s), p.write_bytes(plistlib.dumps(d,fmt=plistlib.FMT_BINARY)), os.chown(p,501,20))' 2>/dev/null || true",
        "fi",
        "/usr/bin/pmset -g 2>/dev/null | /usr/bin/grep -q 'powernap[[:space:]]*0' || /usr/bin/pmset -a powernap 0 2>/dev/null || true",
        "# Switch Sequoia default animated video wallpaper (100% CPU in WallpaperVideoExtension) to static Sonoma.heic once.",
        "if [ -d /Users/unixnu/Library/Application\\ Support/com.apple.wallpaper/Store ] && [ -x /usr/bin/python3 ]; then",
        "  /usr/bin/python3 -c 'import datetime,os,pathlib,plistlib; p=pathlib.Path(\"/Users/unixnu/Library/Application Support/com.apple.wallpaper/Store/Index.plist\"); cur=plistlib.loads(p.read_bytes()) if p.exists() else {}; prov=cur.get(\"AllSpacesAndDisplays\",{}).get(\"Linked\",{}).get(\"Content\",{}).get(\"Choices\",[{}])[0].get(\"Provider\",\"default\"); (prov==\"default\" and (lambda u,now,cfg: (p.write_bytes(plistlib.dumps({\"AllSpacesAndDisplays\":{\"Linked\":{\"Content\":{\"Choices\":[{\"Configuration\":cfg,\"Files\":[{\"relative\":u}],\"Provider\":\"com.apple.wallpaper.choice.image\"}],\"Shuffle\":\"$null\"},\"LastSet\":now,\"LastUse\":now},\"Type\":\"linked\"},\"Displays\":{},\"Spaces\":{},\"SystemDefault\":{\"Linked\":{\"Content\":{\"Choices\":[{\"Configuration\":cfg,\"Files\":[{\"relative\":u}],\"Provider\":\"com.apple.wallpaper.choice.image\"}],\"Shuffle\":\"$null\"},\"LastSet\":now,\"LastUse\":now},\"Type\":\"linked\"}},fmt=plistlib.FMT_BINARY)), os.chown(p,501,20), print(\"WALLPAPER_STATIC_SET\")))(\"file:///System/Library/Desktop%20Pictures/Sonoma.heic\", datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None), plistlib.dumps({\"type\":\"imageFile\",\"url\":{\"relative\":\"file:///System/Library/Desktop%20Pictures/Sonoma.heic\"}},fmt=plistlib.FMT_BINARY)))' 2>/dev/null | /usr/bin/grep -q WALLPAPER_STATIC_SET && /usr/bin/killall WallpaperAgent WallpaperVideoExtension 2>/dev/null || true",
        "fi",
        "/bin/rm -f /private/var/vm/sleepimage /private/var/tmp/kernel_panics/*.core.gz /var/db/timed/.dat.nosync* 2>/dev/null || true",
        net_end,
    ])
    net_block = "\n".join(block_lines)
    if net_marker in s_txt and net_end in s_txt:
        i0 = s_txt.index(net_marker)
        i1 = s_txt.index(net_end) + len(net_end)
        s_txt = s_txt[:i0] + net_block + s_txt[i1:]
    else:
        s_txt = s_txt.replace("echo DESKTOP_ADMIN_OK", net_block + "\necho DESKTOP_ADMIN_OK")
    put_file("desktop/setup.sh", s_mode, s_txt.encode("utf-8"))

clt = Path("/opt/unixnu-linux/CommandLineTools/usr/bin")
def parse_cs_meta(b: bytes):
    cpusub, ft, nc = struct.unpack_from("<III", b, 8)
    off = 32; cs_off = 0; cs_sz = 0; t_off = 0; t_sz = 0
    for _ in range(nc):
        cmd, sz = struct.unpack_from("<II", b, off)
        if cmd == 0x19 and b[off+8:off+24].split(b"\x00", 1)[0] == b"__TEXT":
            t_off, t_sz = struct.unpack_from("<QQ", b, off + 40)
        elif cmd == 0x1d:
            cs_off, cs_sz = struct.unpack_from("<II", b, off + 8)
        off += sz
    return cpusub, ft, t_off, t_sz, cs_off, cs_sz

def build_ld64_adhoc_cs(code_b: bytes, ident: str, exec_base: int, exec_lim: int, exec_flags: int, alloc_sz: int, ent_xml: bytes = None) -> bytes:
    clim = len(code_b)
    nslots = (clim + 4095) // 4096
    idb = ident.encode("utf-8") + b"\x00"
    idoff = 88
    nspec = 5 if ent_xml is not None else 0
    ent_blob = (struct.pack(">II", 0xfade7171, 8 + len(ent_xml)) + ent_xml) if ent_xml is not None else b""
    spec_hashes = (hashlib.sha256(ent_blob).digest() + bytes(4 * 32)) if ent_xml is not None else b""
    hoff = idoff + len(idb) + nspec * 32
    cdlen = hoff + nslots * 32
    nblobs = 2 if ent_xml is not None else 1
    hdr_sz = 12 + nblobs * 8
    sblen = hdr_sz + cdlen + len(ent_blob)
    assert sblen <= alloc_sz, f"sblen {sblen} > alloc_sz {alloc_sz}"
    hashes = b"".join(hashlib.sha256(code_b[i*4096:min((i+1)*4096, clim)]).digest() for i in range(nslots))
    flags = 0x00002 if ent_xml is not None else 0x20002
    if ent_xml is not None:
        sb = struct.pack(">IIIIIII", 0xfade0cc0, sblen, 2, 0, hdr_sz, 5, hdr_sz + cdlen)
    else:
        sb = struct.pack(">IIIII", 0xfade0cc0, sblen, 1, 0, hdr_sz)
    cd = struct.pack(">IIIIIIIIIBBBBIIIIQQQQ", 0xfade0c02, cdlen, 0x20400, flags, hoff, idoff, nspec, nslots, clim, 32, 2, 0, 12, 0, 0, 0, 0, 0, exec_base, exec_lim, exec_flags)
    raw = sb + cd + idb + spec_hashes + hashes + ent_blob
    return raw + bytes(alloc_sz - len(raw))

ENTITLEMENTS_MAP = {
    "firefly-usbhci": root / "platform/drivers/core/Rk3588UsbHost/firefly-usbhci.entitlements",
    "firefly-sp-hook": root / "platform/drivers/core/Rk3588Wireless/firefly-sp-hook.entitlements",
}

STRIP_BINS = (
    [a for a, _, _ in SETUP_APPS]
    + [e for _, _, e in SETUP_APPS if e]
    + STANDALONE_BINS
    + [
        "FireflyWireless", "FireflyPlayer",
        "firefly-wifi-scan", "firefly-wireless-bench", "firefly-adbd",
        "firefly-4k-codec-bench", "firefly-hdr10-vt-bench", "firefly-avfoundation-bench",
        "firefly-venc-bench", "firefly-vdec-bench", "firefly-av1d-bench",
        "mali-vk-bench", "firefly-avf-pure-client", "firefly-iep-bench",
        "firefly-rga2-bench", "firefly-dma-bench", "firefly-jpegd-bench",
        "firefly-vpu-bench", "firefly-rga-bench", "firefly-npu-bench", "firefly-audio-bench",
    ]
)

fmap = {n: (m, b) for (n, m, b) in files}
for bk in STRIP_BINS:
    dest = f"GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/{bk}"
    if dest not in fmap:
        continue
    _, orig = fmap[dest]
    csub, _, _, _, _, _ = parse_cs_meta(orig)
    arch = "arm64e" if (csub & 0xff) == 2 else "arm64"
    pin = scratch / f"{bk}.orig"; pst = scratch / f"{bk}.st"; pal = scratch / f"{bk}.al"
    pin.write_bytes(orig)
    subprocess.check_call([str(clt / "strip"), "-u", "-r", "-o", str(pst), str(pin)], stderr=subprocess.DEVNULL)
    st_len = pst.stat().st_size
    ent_path = ENTITLEMENTS_MAP.get(bk)
    ent_xml = ent_path.read_bytes() if ent_path and ent_path.is_file() else None
    est = (st_len + 4095) // 4096 + 2
    nspec_pad = (5 * 32 + 8 + len(ent_xml) + 8) if ent_xml is not None else 0
    asz = ((20 + 88 + len(bk) + 1 + est * 32 + nspec_pad) + 15) & ~15
    subprocess.check_call([str(clt / "codesign_allocate"), "-i", str(pst), "-a", arch, str(asz), "-o", str(pal)], stderr=subprocess.DEVNULL)
    alb = pal.read_bytes()
    _, ft2, to2, ts2, cso2, css2 = parse_cs_meta(alb)
    signed = alb[:cso2] + build_ld64_adhoc_cs(alb[:cso2], bk, to2, ts2, 1 if ft2 == 2 else 0, css2, ent_xml=ent_xml)
    if ent_xml is not None or len(signed) + 512 < len(orig):
        nh = calc_cdhash(signed)
        cd_map[bk] = nh
        put_file(dest, 0o755, signed)
        tag = "entitled" if ent_xml is not None else "stripped"
        print(f"[build-userland] Signed ({tag}) {bk}: {len(orig)} -> {len(signed)} B (cdhash={nh[:12]}...)")

cd_path.write_text(json.dumps(cd_map, indent=2) + "\n")
aad.write(str(addon_path), files)
print(f"[build-userland] Updated NativeMaliMetal.gpuaddon ({len(files)} entries, {addon_path.stat().st_size} B)")
PY

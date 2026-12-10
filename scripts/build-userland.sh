#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Clean zero-clutter cross-compiler for Firefly macOS Sequoia userspace packages.
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"

TARGET="${1:-all}"
SDK_PATH="$(find_macos_sdk)"
init_scratch

build_one() {
  local name="$1"
  case "$name" in
    FireflySignalLab)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -Os -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -lpthread -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework CoreAudio -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit \
        "$REPO_ROOT/UniXNU-firefly/package/FireflySignalLab/FireflySignalLab.mm" \
        -o "$FIREFLY_SCRATCH/FireflySignalLab"
      ;;
    FireflyNeuralForge)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -Os -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyNeuralForge/FireflyNeuralForge.mm" \
        -o "$FIREFLY_SCRATCH/FireflyNeuralForge"
      ;;
    FireflyVaultHub)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -Os -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyVaultHub/FireflyVaultHub.mm" \
        -o "$FIREFLY_SCRATCH/FireflyVaultHub"
      ;;
 FireflyReportStudio)
   "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
     -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
     -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
     -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
     -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
     -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -Os -g0 \
     -Wall -Wextra -Wno-deprecated-declarations \
     -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
     -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
     -framework AppKit -framework Foundation -framework CoreFoundation \
     -framework Metal -framework QuartzCore -framework IOSurface \
     -framework CoreGraphics -framework ImageIO -framework IOKit \
     "$REPO_ROOT/UniXNU-firefly/package/FireflyReportStudio/FireflyReportStudio.mm" \
     -o "$FIREFLY_SCRATCH/FireflyReportStudio"
   ;;
 FireflyBenchLab)
   "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
     -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
     -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
     -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
     -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
     -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -Os -g0 \
     -Wall -Wextra -Wno-deprecated-declarations \
     -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
     -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
     -framework AppKit -framework Foundation -framework CoreFoundation \
     -framework Metal -framework QuartzCore -framework IOSurface \
     -framework CoreGraphics -framework ImageIO -framework IOKit \
     "$REPO_ROOT/UniXNU-firefly/package/FireflyBenchLab/FireflyBenchLab.mm" \
     -o "$FIREFLY_SCRATCH/FireflyBenchLab"
   ;;
 FireflyEdgeServer)
 "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
 -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
 -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
 -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
 -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
 -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -Os -g0 \
 -Wall -Wextra -Wno-deprecated-declarations \
 -stdlib=libc++ -lc++abi -lpthread -B"$FIREFLY_CLT_BIN" \
 -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
 -framework AppKit -framework Foundation -framework CoreFoundation \
 -framework Metal -framework QuartzCore -framework IOSurface \
 -framework CoreGraphics -framework ImageIO -framework IOKit \
 "$REPO_ROOT/UniXNU-firefly/package/FireflyEdgeServer/FireflyEdgeServer.mm" \
 -o "$FIREFLY_SCRATCH/FireflyEdgeServer"
 ;;
 FireflyControlDeck)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -Os -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyControlDeck/FireflyControlDeck.mm" \
        -o "$FIREFLY_SCRATCH/FireflyControlDeck"
      ;;
    FireflyMediaForge)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -Os -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyMediaForge/FireflyMediaForge.mm" \
        -o "$FIREFLY_SCRATCH/FireflyMediaForge"
      ;;
    FireflyAudioStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -Os -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -lpthread -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework CoreAudio -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyAudioStudio/FireflyAudioStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyAudioStudio"
      ;;
    FireflyVision)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -Os -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyVision/FireflyVision.mm" \
        -o "$FIREFLY_SCRATCH/FireflyVision"
      ;;
    FireflyMonitor)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -Os -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyMonitor/FireflyMonitor.mm" \
        -o "$FIREFLY_SCRATCH/FireflyMonitor"
      ;;
    FireflyWireless)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -Os -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyWireless/FireflyWireless.mm" \
        -o "$FIREFLY_SCRATCH/FireflyWireless"
      ;;
    firefly-wifi-scan)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -Os -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588Wireless/firefly-wifi-scan.c" \
        -o "$FIREFLY_SCRATCH/firefly-wifi-scan"
      ;;
    firefly-wireless-bench)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -Os -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588Wireless/firefly-wireless-bench.c" \
        -o "$FIREFLY_SCRATCH/firefly-wireless-bench"
      ;;
    firefly-adbd)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -Os -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588UsbAdb/firefly-adbd.c" \
        -o "$FIREFLY_SCRATCH/firefly-adbd"
      ;;
    firefly-netd)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -Os -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework CoreFoundation \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588Net/firefly-netd.c" \
        -o "$FIREFLY_SCRATCH/firefly-netd"
      ;;
    firefly-net-bench)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -Os -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework Foundation -framework CoreFoundation \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588Net/firefly-net-bench.mm" \
        -o "$FIREFLY_SCRATCH/firefly-net-bench"
      ;;
    *)
      echo "Unknown target: $name (supported: FireflySignalLab, FireflyNeuralForge, FireflyVaultHub, FireflyReportStudio, FireflyBenchLab, FireflyEdgeServer, FireflyControlDeck, FireflyMediaForge, FireflyAudioStudio, FireflyVision, FireflyMonitor, FireflyWireless, firefly-wifi-scan, firefly-wireless-bench, firefly-adbd, firefly-netd, firefly-net-bench, all)" >&2
      exit 2
      ;;
  esac
}

if [ "$TARGET" = "all" ]; then
  TARGETS=(FireflySignalLab FireflyNeuralForge FireflyVaultHub FireflyReportStudio FireflyBenchLab FireflyEdgeServer FireflyControlDeck FireflyMediaForge FireflyAudioStudio FireflyVision FireflyMonitor FireflyWireless firefly-wifi-scan firefly-wireless-bench firefly-adbd firefly-netd firefly-net-bench)
else
  TARGETS=("$TARGET")
fi

for t in "${TARGETS[@]}"; do
  echo "[build-userland] Compiling $t -> ephemeral scratch..."
  build_one "$t"
done

python3 - "$REPO_ROOT" "$FIREFLY_SCRATCH" "${TARGETS[@]}" <<'PY'
import hashlib, importlib.util, json, struct, sys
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

for t in targets:
    data = (scratch / t).read_bytes()
    h = calc_cdhash(data)
    cd_map[t] = h
    dest = f"GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/{t}"
    files = [(n, m & 0o777, b) for (n, m, b) in files if n != dest] + [(dest, 0o755, data)]
    if t == "FireflySignalLab":
        slplist_b = (root / "UniXNU-firefly/package/FireflySignalLab/Info.plist").read_bytes()
        slpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflySignalLab-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != slpdest] + [(slpdest, 0o644, slplist_b)]
    elif t == "FireflyNeuralForge":
        nfplist_b = (root / "UniXNU-firefly/package/FireflyNeuralForge/Info.plist").read_bytes()
        nfpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyNeuralForge-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != nfpdest] + [(nfpdest, 0o644, nfplist_b)]
    elif t == "FireflyVaultHub":
        vhplist_b = (root / "UniXNU-firefly/package/FireflyVaultHub/Info.plist").read_bytes()
        vhpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyVaultHub-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != vhpdest] + [(vhpdest, 0o644, vhplist_b)]
    elif t == "FireflyReportStudio":
        rplist_b = (root / "UniXNU-firefly/package/FireflyReportStudio/Info.plist").read_bytes()
        rpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyReportStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != rpdest] + [(rpdest, 0o644, rplist_b)]
    elif t == "FireflyBenchLab":
        bplist_b = (root / "UniXNU-firefly/package/FireflyBenchLab/Info.plist").read_bytes()
        bpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyBenchLab-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != bpdest] + [(bpdest, 0o644, bplist_b)]
    elif t == "FireflyEdgeServer":
        eplist_b = (root / "UniXNU-firefly/package/FireflyEdgeServer/Info.plist").read_bytes()
        epdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyEdgeServer-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != epdest] + [(epdest, 0o644, eplist_b)]
    elif t == "FireflyControlDeck":
        cplist_b = (root / "UniXNU-firefly/package/FireflyControlDeck/Info.plist").read_bytes()
        cpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyControlDeck-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != cpdest] + [(cpdest, 0o644, cplist_b)]
    elif t == "FireflyMediaForge":
        fplist_b = (root / "UniXNU-firefly/package/FireflyMediaForge/Info.plist").read_bytes()
        fpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyMediaForge-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != fpdest] + [(fpdest, 0o644, fplist_b)]
    elif t == "FireflyAudioStudio":
        aplist_b = (root / "UniXNU-firefly/package/FireflyAudioStudio/Info.plist").read_bytes()
        apdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyAudioStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != apdest] + [(apdest, 0o644, aplist_b)]
    elif t == "FireflyVision":
        vplist_b = (root / "UniXNU-firefly/package/FireflyVision/Info.plist").read_bytes()
        vpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyVision-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != vpdest] + [(vpdest, 0o644, vplist_b)]
    elif t == "FireflyMonitor":
        mplist_b = (root / "UniXNU-firefly/package/FireflyMonitor/Info.plist").read_bytes()
        mpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyMonitor-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != mpdest] + [(mpdest, 0o644, mplist_b)]
    elif t == "FireflyWireless":
        plist_b = (root / "UniXNU-firefly/package/FireflyWireless/Info.plist").read_bytes()
        pdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyWireless-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != pdest] + [(pdest, 0o644, plist_b)]
    elif t == "firefly-netd":
        ld_b = (root / "UniXNU-firefly/package/Rk3588Net/org.unixnu.firefly.netd.plist").read_bytes()
        ldest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/org.unixnu.firefly.netd.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != ldest] + [(ldest, 0o644, ld_b)]
    print(f"  [OK] {t}: {len(data)} B, CDHash={h}")

setup_map = dict((n, (m & 0o777, b)) for (n, m, b) in files)
if "desktop/setup.sh" in setup_map:
    s_mode, s_bytes = setup_map["desktop/setup.sh"]
    s_txt = s_bytes.decode("utf-8").replace(
        "/bin/cp -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-adbd",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-adbd"
    )
    net_marker = "# --- FIREFLY_PROBE_220_NET_STACK ---"
    net_end = "# --- END_FIREFLY_PROBE_220_NET_STACK ---"
    net_block = "\n".join([
        net_marker,
        "/bin/mkdir -p /Applications/FireflySignalLab.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflySignalLab /Applications/FireflySignalLab.app/Contents/MacOS/FireflySignalLab 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflySignalLab.app/Contents/MacOS/FireflySignalLab 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflySignalLab-Info.plist /Applications/FireflySignalLab.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflySignalLab.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflySignalLab.app/Contents/MacOS/FireflySignalLab /usr/local/bin/firefly-signal-lab",
        "/bin/mkdir -p /Applications/FireflyNeuralForge.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyNeuralForge /Applications/FireflyNeuralForge.app/Contents/MacOS/FireflyNeuralForge 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyNeuralForge.app/Contents/MacOS/FireflyNeuralForge 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyNeuralForge-Info.plist /Applications/FireflyNeuralForge.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyNeuralForge.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyNeuralForge.app/Contents/MacOS/FireflyNeuralForge /usr/local/bin/firefly-neural-forge",
        "/bin/mkdir -p /Applications/FireflyVaultHub.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyVaultHub /Applications/FireflyVaultHub.app/Contents/MacOS/FireflyVaultHub 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyVaultHub.app/Contents/MacOS/FireflyVaultHub 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyVaultHub-Info.plist /Applications/FireflyVaultHub.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyVaultHub.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyVaultHub.app/Contents/MacOS/FireflyVaultHub /usr/local/bin/firefly-vault-hub",
        "/bin/mkdir -p /Applications/FireflyReportStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyReportStudio /Applications/FireflyReportStudio.app/Contents/MacOS/FireflyReportStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyReportStudio.app/Contents/MacOS/FireflyReportStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyReportStudio-Info.plist /Applications/FireflyReportStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyReportStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyReportStudio.app/Contents/MacOS/FireflyReportStudio /usr/local/bin/firefly-report-studio",
        "/bin/mkdir -p /Applications/FireflyBenchLab.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyBenchLab /Applications/FireflyBenchLab.app/Contents/MacOS/FireflyBenchLab 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyBenchLab.app/Contents/MacOS/FireflyBenchLab 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyBenchLab-Info.plist /Applications/FireflyBenchLab.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyBenchLab.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyBenchLab.app/Contents/MacOS/FireflyBenchLab /usr/local/bin/firefly-bench-lab",
        "/bin/mkdir -p /Applications/FireflyEdgeServer.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyEdgeServer /Applications/FireflyEdgeServer.app/Contents/MacOS/FireflyEdgeServer 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyEdgeServer.app/Contents/MacOS/FireflyEdgeServer 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyEdgeServer-Info.plist /Applications/FireflyEdgeServer.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyEdgeServer.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyEdgeServer.app/Contents/MacOS/FireflyEdgeServer /usr/local/bin/firefly-edge-server",
        "/bin/mkdir -p /Applications/FireflyControlDeck.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyControlDeck /Applications/FireflyControlDeck.app/Contents/MacOS/FireflyControlDeck 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyControlDeck.app/Contents/MacOS/FireflyControlDeck 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyControlDeck-Info.plist /Applications/FireflyControlDeck.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyControlDeck.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyControlDeck.app/Contents/MacOS/FireflyControlDeck /usr/local/bin/firefly-control-deck",
        "/bin/mkdir -p /Applications/FireflyMediaForge.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyMediaForge /Applications/FireflyMediaForge.app/Contents/MacOS/FireflyMediaForge 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyMediaForge.app/Contents/MacOS/FireflyMediaForge 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyMediaForge-Info.plist /Applications/FireflyMediaForge.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyMediaForge.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyMediaForge.app/Contents/MacOS/FireflyMediaForge /usr/local/bin/firefly-media-forge",
        "/bin/mkdir -p /Applications/FireflyAudioStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyAudioStudio /Applications/FireflyAudioStudio.app/Contents/MacOS/FireflyAudioStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyAudioStudio.app/Contents/MacOS/FireflyAudioStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyAudioStudio-Info.plist /Applications/FireflyAudioStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyAudioStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyAudioStudio.app/Contents/MacOS/FireflyAudioStudio /usr/local/bin/firefly-audio-studio",
        "/bin/mkdir -p /Applications/FireflyVision.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyVision /Applications/FireflyVision.app/Contents/MacOS/FireflyVision 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyVision.app/Contents/MacOS/FireflyVision 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyVision-Info.plist /Applications/FireflyVision.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyVision.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyVision.app/Contents/MacOS/FireflyVision /usr/local/bin/firefly-vision",
        "/bin/mkdir -p /Applications/FireflyMonitor.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyMonitor /Applications/FireflyMonitor.app/Contents/MacOS/FireflyMonitor 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyMonitor.app/Contents/MacOS/FireflyMonitor 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyMonitor-Info.plist /Applications/FireflyMonitor.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyMonitor.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyMonitor.app/Contents/MacOS/FireflyMonitor /usr/local/bin/firefly-monitor",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-netd /usr/local/bin/firefly-netd",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-net-bench /usr/local/bin/firefly-net-bench",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/org.unixnu.firefly.netd.plist /Library/LaunchDaemons/org.unixnu.firefly.netd.plist 2>/dev/null || true",
        "/usr/sbin/chown root:wheel /Library/LaunchDaemons/org.unixnu.firefly.netd.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Library/LaunchDaemons/org.unixnu.firefly.netd.plist 2>/dev/null || true",
        "if ! /bin/ps ax -o comm= | /usr/bin/grep -q 'firefly-netd'; then",
        "  /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-netd >/private/var/tmp/firefly-netd.log 2>&1 </dev/null &",
        "fi",
        net_end
    ])
    if net_marker in s_txt and net_end in s_txt:
        i0 = s_txt.index(net_marker)
        i1 = s_txt.index(net_end) + len(net_end)
        s_txt = s_txt[:i0] + net_block + s_txt[i1:]
    else:
        s_txt = s_txt.replace("echo DESKTOP_ADMIN_OK", net_block + "\necho DESKTOP_ADMIN_OK")
    files = [(n, m & 0o777, b) for (n, m, b) in files if n != "desktop/setup.sh"] + [("desktop/setup.sh", s_mode, s_txt.encode("utf-8"))]

cd_path.write_text(json.dumps(cd_map, indent=2) + "\n")
aad.write(str(addon_path), files)
print(f"[build-userland] Updated NativeMaliMetal.gpuaddon ({len(files)} entries, {addon_path.stat().st_size} B)")
PY

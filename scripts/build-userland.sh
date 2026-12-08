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
    FireflyWireless)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -O2 -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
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
        -std=gnu11 -O2 -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588Wireless/firefly-wifi-scan.c" \
        -o "$FIREFLY_SCRATCH/firefly-wifi-scan"
      ;;
    firefly-wireless-bench)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -O2 -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588Wireless/firefly-wireless-bench.c" \
        -o "$FIREFLY_SCRATCH/firefly-wireless-bench"
      ;;
    *)
      echo "Unknown target: $name (supported: FireflyWireless, firefly-wifi-scan, firefly-wireless-bench, all)" >&2
      exit 2
      ;;
  esac
}

if [ "$TARGET" = "all" ]; then
  TARGETS=(FireflyWireless firefly-wifi-scan firefly-wireless-bench)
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
    if t == "FireflyWireless":
        plist_b = (root / "UniXNU-firefly/package/FireflyWireless/Info.plist").read_bytes()
        pdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyWireless-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != pdest] + [(pdest, 0o644, plist_b)]
    print(f"  [OK] {t}: {len(data)} B, CDHash={h}")

cd_path.write_text(json.dumps(cd_map, indent=2) + "\n")
aad.write(str(addon_path), files)
print(f"[build-userland] Updated NativeMaliMetal.gpuaddon ({len(files)} entries, {addon_path.stat().st_size} B)")
PY

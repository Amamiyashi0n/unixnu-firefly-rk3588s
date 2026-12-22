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
    FireflyPinNoc64Studio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyPinNoc64Studio/FireflyPinNoc64Studio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyPinNoc64Studio"
      ;;
    FireflyCruPll64Studio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyCruPll64Studio/FireflyCruPll64Studio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyCruPll64Studio"
      ;;
    FireflyPhpAud64Studio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyPhpAud64Studio/FireflyPhpAud64Studio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyPhpAud64Studio"
      ;;
    FireflyUsbSys64Studio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyUsbSys64Studio/FireflyUsbSys64Studio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyUsbSys64Studio"
      ;;
    FireflyMipiVi64Studio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyMipiVi64Studio/FireflyMipiVi64Studio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyMipiVi64Studio"
      ;;
    FireflyPvtmCodecStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyPvtmCodecStudio/FireflyPvtmCodecStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyPvtmCodecStudio"
      ;;
    FireflyGpuAudStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyGpuAudStudio/FireflyGpuAudStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyGpuAudStudio"
      ;;
    FireflyVopUsbStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyVopUsbStudio/FireflyVopUsbStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyVopUsbStudio"
      ;;
    FireflyVoDphyStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyVoDphyStudio/FireflyVoDphyStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyVoDphyStudio"
      ;;
    FireflySramStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflySramStudio/FireflySramStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflySramStudio"
      ;;
    FireflyEmmcStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyEmmcStudio/FireflyEmmcStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyEmmcStudio"
      ;;
    FireflyGicStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyGicStudio/FireflyGicStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyGicStudio"
      ;;
    FireflyPmuStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyPmuStudio/FireflyPmuStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyPmuStudio"
      ;;
    FireflyIommuStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyIommuStudio/FireflyIommuStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyIommuStudio"
      ;;
    FireflyKernelStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyKernelStudio/FireflyKernelStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyKernelStudio"
      ;;
    FireflyFabricStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyFabricStudio/FireflyFabricStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyFabricStudio"
      ;;
    FireflySiliconStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflySiliconStudio/FireflySiliconStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflySiliconStudio"
      ;;
    FireflyMaritimeStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyMaritimeStudio/FireflyMaritimeStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyMaritimeStudio"
      ;;
    FireflyDispatchStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyDispatchStudio/FireflyDispatchStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyDispatchStudio"
      ;;
    FireflyBroadcastStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyBroadcastStudio/FireflyBroadcastStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyBroadcastStudio"
      ;;
    FireflyCinemaStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyCinemaStudio/FireflyCinemaStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyCinemaStudio"
      ;;
    FireflyLithoStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework AppKit -framework Foundation -framework CoreFoundation \
        -framework Metal -framework QuartzCore -framework IOSurface \
        -framework CoreGraphics -framework ImageIO -framework IOKit -framework Security \
        "$REPO_ROOT/UniXNU-firefly/package/FireflyLithoStudio/FireflyLithoStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyLithoStudio"
      ;;
    FireflyCortexStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyCortexStudio/FireflyCortexStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyCortexStudio"
      ;;
    FireflyGridStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyGridStudio/FireflyGridStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyGridStudio"
      ;;
    FireflyRoboticsStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -I"$SDK_PATH/usr/include/libxml2" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyRoboticsStudio/FireflyRoboticsStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyRoboticsStudio"
      ;;
    FireflyAeroStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyAeroStudio/FireflyAeroStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyAeroStudio"
      ;;
    FireflyOceanStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyOceanStudio/FireflyOceanStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyOceanStudio"
      ;;
    FireflyAstroStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyAstroStudio/FireflyAstroStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyAstroStudio"
      ;;
    FireflyClimateStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyClimateStudio/FireflyClimateStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyClimateStudio"
      ;;
    FireflyMaterialsStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyMaterialsStudio/FireflyMaterialsStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyMaterialsStudio"
      ;;
    FireflyBioChemStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyBioChemStudio/FireflyBioChemStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyBioChemStudio"
      ;;
    FireflyOrbitStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyOrbitStudio/FireflyOrbitStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyOrbitStudio"
      ;;
    FireflySeismicStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflySeismicStudio/FireflySeismicStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflySeismicStudio"
      ;;
    FireflyAcousticStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyAcousticStudio/FireflyAcousticStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyAcousticStudio"
      ;;
    FireflyPlasmaStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -I"$SDK_PATH/usr/include/libxml2" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyPlasmaStudio/FireflyPlasmaStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyPlasmaStudio"
      ;;
    FireflyPhotonicsStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyPhotonicsStudio/FireflyPhotonicsStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyPhotonicsStudio"
      ;;
    FireflyQuantumStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyQuantumStudio/FireflyQuantumStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyQuantumStudio"
      ;;
    FireflyLatticeStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyLatticeStudio/FireflyLatticeStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyLatticeStudio"
      ;;
    FireflyDynamicsStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyDynamicsStudio/FireflyDynamicsStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyDynamicsStudio"
      ;;
    FireflySpatialStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflySpatialStudio/FireflySpatialStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflySpatialStudio"
      ;;
    FireflySemanticStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflySemanticStudio/FireflySemanticStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflySemanticStudio"
      ;;
    FireflyScriptStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyScriptStudio/FireflyScriptStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyScriptStudio"
      ;;
    FireflyRenderStudio)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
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
        "$REPO_ROOT/UniXNU-firefly/package/FireflyRenderStudio/FireflyRenderStudio.mm" \
        -o "$FIREFLY_SCRATCH/FireflyRenderStudio"
      ;;
    FireflySignalLab)
      "$FIREFLY_LLVM_CLANG" --driver-mode=g++ \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" \
        -Wl,-F,"$FIREFLY_SDK_STUBS/System/Library/Frameworks" \
        -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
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
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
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
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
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
     -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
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
     -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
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
 -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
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
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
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
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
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
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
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
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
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
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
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
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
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
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588Wireless/firefly-wifi-scan.c" \
        -o "$FIREFLY_SCRATCH/firefly-wifi-scan"
      ;;
    firefly-wireless-bench)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588Wireless/firefly-wireless-bench.c" \
        -o "$FIREFLY_SCRATCH/firefly-wireless-bench"
      ;;
    firefly-adbd)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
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
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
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
        -std=gnu++20 -fobjc-arc -fno-exceptions -fno-objc-exceptions -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 \
        -Wall -Wextra -Wno-deprecated-declarations \
        -stdlib=libc++ -lc++abi -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        -framework Foundation -framework CoreFoundation \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588Net/firefly-net-bench.mm" \
        -o "$FIREFLY_SCRATCH/firefly-net-bench"
      ;;
    firefly-gmac-bench)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588Gmac1/firefly-gmac-bench.c" \
        -o "$FIREFLY_SCRATCH/firefly-gmac-bench"
      ;;
    firefly-usb-bench)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588UsbHost/firefly-usb-bench.c" \
        -o "$FIREFLY_SCRATCH/firefly-usb-bench"
      ;;
    firefly-drivers-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588BoardIo/firefly-drivers-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-drivers-e2e"
      ;;
    firefly-gicphy-iov-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588GicPinPhy/firefly-gicphy-iov-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-gicphy-iov-e2e"
      ;;
    firefly-pmucru-ioctl-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588PmuCru/firefly-pmucru-ioctl-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-pmucru-ioctl-e2e"
      ;;
    firefly-iommu-kqueue-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588IommuCru/firefly-iommu-kqueue-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-iommu-kqueue-e2e"
      ;;
    firefly-cdev-mmap-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588NocQos/firefly-cdev-mmap-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-cdev-mmap-e2e"
      ;;
    firefly-pinnoc64-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588PinNocDdr64/firefly-pinnoc64-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-pinnoc64-e2e"
      ;;
    firefly-crupll64-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588CruPllClk64/firefly-crupll64-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-crupll64-e2e"
      ;;
    firefly-phpaud64-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588PhpAudPwr64/firefly-phpaud64-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-phpaud64-e2e"
      ;;
    firefly-usbsys64-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588UsbSysBus64/firefly-usbsys64-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-usbsys64-e2e"
      ;;
    firefly-mipivi64-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588MipiDispVi64/firefly-mipivi64-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-mipivi64-e2e"
      ;;
    firefly-pvtmcap-full32-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588PvtmCodecCap/firefly-pvtmcap-full32-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-pvtmcap-full32-e2e"
      ;;
    firefly-gpuaud-vnode-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588GpuAudSpi/firefly-gpuaud-vnode-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-gpuaud-vnode-e2e"
      ;;
    firefly-vopusb-poll-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588VopUsbDisp/firefly-vopusb-poll-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-vopusb-poll-e2e"
      ;;
    firefly-vodphy-sig-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588VoDphyClk/firefly-vodphy-sig-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-vodphy-sig-e2e"
      ;;
    firefly-sramcpu-vmdup-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588SramCpuTopo/firefly-sramcpu-vmdup-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-sramcpu-vmdup-e2e"
      ;;
    firefly-emmcphy-atgcd-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588EmmcPhyGrf/firefly-emmcphy-atgcd-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-emmcphy-atgcd-e2e"
      ;;
    firefly-fabric-e2e)
      "$FIREFLY_LLVM_CLANG" \
        -target arm64e-apple-macos15.0 -isysroot "$SDK_PATH" \
        -Wl,-syslibroot,"$FIREFLY_SDK_STUBS" -Wl,-L,"$FIREFLY_SDK_STUBS/usr/lib" \
        -std=gnu11 -fno-unwind-tables -fno-asynchronous-unwind-tables -Oz -g0 -Wall -Wextra -B"$FIREFLY_CLT_BIN" \
        -Wl,-dead_strip -Wl,-adhoc_codesign -Wl,-S -Wl,-x \
        "$REPO_ROOT/UniXNU-firefly/package/Rk3588SysFabric/firefly-fabric-e2e.c" \
        -o "$FIREFLY_SCRATCH/firefly-fabric-e2e"
      ;;
    *)
      echo "Unknown target: $name (supported: FireflyPinNoc64Studio, FireflyCruPll64Studio, FireflyPhpAud64Studio, FireflyUsbSys64Studio, FireflyMipiVi64Studio, FireflyPvtmCodecStudio, FireflyGpuAudStudio, FireflyVopUsbStudio, FireflyVoDphyStudio, FireflySramStudio, FireflyEmmcStudio, FireflyGicStudio, FireflyPmuStudio, FireflyIommuStudio, FireflyKernelStudio, FireflyFabricStudio, FireflySiliconStudio, FireflyMaritimeStudio, FireflyDispatchStudio, FireflyBroadcastStudio, FireflyCinemaStudio, FireflyLithoStudio, FireflyCortexStudio, FireflyGridStudio, FireflyRoboticsStudio, FireflyAeroStudio, FireflyOceanStudio, FireflyAstroStudio, FireflyClimateStudio, FireflyMaterialsStudio, FireflyBioChemStudio, FireflyOrbitStudio, FireflySeismicStudio, FireflyAcousticStudio, FireflyPlasmaStudio, FireflyPhotonicsStudio, FireflyQuantumStudio, FireflyLatticeStudio, FireflyDynamicsStudio, FireflySpatialStudio, FireflySemanticStudio, FireflyScriptStudio, FireflyRenderStudio, FireflySignalLab, FireflyNeuralForge, FireflyVaultHub, FireflyReportStudio, FireflyBenchLab, FireflyEdgeServer, FireflyControlDeck, FireflyMediaForge, FireflyAudioStudio, FireflyVision, FireflyMonitor, FireflyWireless, firefly-wifi-scan, firefly-wireless-bench, firefly-adbd, firefly-netd, firefly-net-bench, firefly-gmac-bench, firefly-usb-bench, firefly-drivers-e2e, firefly-fabric-e2e, firefly-cdev-mmap-e2e, firefly-iommu-kqueue-e2e, firefly-pmucru-ioctl-e2e, firefly-gicphy-iov-e2e, firefly-emmcphy-atgcd-e2e, firefly-sramcpu-vmdup-e2e, firefly-vodphy-sig-e2e, firefly-vopusb-poll-e2e, firefly-gpuaud-vnode-e2e, firefly-pvtmcap-full32-e2e, firefly-mipivi64-e2e, firefly-usbsys64-e2e, firefly-phpaud64-e2e, firefly-crupll64-e2e, firefly-pinnoc64-e2e, all)" >&2
      exit 2
      ;;
  esac
}

if [ "$TARGET" = "all" ]; then
  TARGETS=(FireflyPinNoc64Studio FireflyCruPll64Studio FireflyPhpAud64Studio FireflyUsbSys64Studio FireflyMipiVi64Studio FireflyPvtmCodecStudio FireflyGpuAudStudio FireflyVopUsbStudio FireflyVoDphyStudio FireflySramStudio FireflyEmmcStudio FireflyGicStudio FireflyPmuStudio FireflyIommuStudio FireflyKernelStudio FireflyFabricStudio FireflySiliconStudio FireflyMaritimeStudio FireflyDispatchStudio FireflyBroadcastStudio FireflyCinemaStudio FireflyLithoStudio FireflyCortexStudio FireflyGridStudio FireflyRoboticsStudio FireflyAeroStudio FireflyOceanStudio FireflyAstroStudio FireflyClimateStudio FireflyMaterialsStudio FireflyBioChemStudio FireflyOrbitStudio FireflySeismicStudio FireflyAcousticStudio FireflyPlasmaStudio FireflyPhotonicsStudio FireflyQuantumStudio FireflyLatticeStudio FireflyDynamicsStudio FireflySpatialStudio FireflySemanticStudio FireflyScriptStudio FireflyRenderStudio FireflySignalLab FireflyNeuralForge FireflyVaultHub FireflyReportStudio FireflyBenchLab FireflyEdgeServer FireflyControlDeck FireflyMediaForge FireflyAudioStudio FireflyVision FireflyMonitor FireflyWireless firefly-wifi-scan firefly-wireless-bench firefly-adbd firefly-netd firefly-net-bench firefly-gmac-bench firefly-usb-bench firefly-drivers-e2e firefly-fabric-e2e firefly-cdev-mmap-e2e firefly-iommu-kqueue-e2e firefly-pmucru-ioctl-e2e firefly-gicphy-iov-e2e firefly-emmcphy-atgcd-e2e firefly-sramcpu-vmdup-e2e firefly-vodphy-sig-e2e firefly-vopusb-poll-e2e firefly-gpuaud-vnode-e2e firefly-pvtmcap-full32-e2e firefly-mipivi64-e2e firefly-usbsys64-e2e firefly-phpaud64-e2e firefly-crupll64-e2e firefly-pinnoc64-e2e)
else
  TARGETS=("$@")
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
    if t == "FireflyPinNoc64Studio":
        pnplist_b = (root / "UniXNU-firefly/package/FireflyPinNoc64Studio/Info.plist").read_bytes()
        pndest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyPinNoc64Studio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != pndest] + [(pndest, 0o644, pnplist_b)]
    elif t == "FireflyCruPll64Studio":
        cpplist_b = (root / "UniXNU-firefly/package/FireflyCruPll64Studio/Info.plist").read_bytes()
        cppdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyCruPll64Studio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != cppdest] + [(cppdest, 0o644, cpplist_b)]
    elif t == "FireflyPhpAud64Studio":
        paplist_b = (root / "UniXNU-firefly/package/FireflyPhpAud64Studio/Info.plist").read_bytes()
        papdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyPhpAud64Studio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != papdest] + [(papdest, 0o644, paplist_b)]
    elif t == "FireflyUsbSys64Studio":
        usplist_b = (root / "UniXNU-firefly/package/FireflyUsbSys64Studio/Info.plist").read_bytes()
        uspdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyUsbSys64Studio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != uspdest] + [(uspdest, 0o644, usplist_b)]
    elif t == "FireflyMipiVi64Studio":
        mvplist_b = (root / "UniXNU-firefly/package/FireflyMipiVi64Studio/Info.plist").read_bytes()
        mvpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyMipiVi64Studio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != mvpdest] + [(mvpdest, 0o644, mvplist_b)]
    elif t == "FireflyPvtmCodecStudio":
        pcplist_b = (root / "UniXNU-firefly/package/FireflyPvtmCodecStudio/Info.plist").read_bytes()
        pcpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyPvtmCodecStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != pcpdest] + [(pcpdest, 0o644, pcplist_b)]
    elif t == "FireflyGpuAudStudio":
        gaplist_b = (root / "UniXNU-firefly/package/FireflyGpuAudStudio/Info.plist").read_bytes()
        gapdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyGpuAudStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != gapdest] + [(gapdest, 0o644, gaplist_b)]
    elif t == "FireflyVopUsbStudio":
        vuplist_b = (root / "UniXNU-firefly/package/FireflyVopUsbStudio/Info.plist").read_bytes()
        vupdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyVopUsbStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != vupdest] + [(vupdest, 0o644, vuplist_b)]
    elif t == "FireflyVoDphyStudio":
        vdplist_b = (root / "UniXNU-firefly/package/FireflyVoDphyStudio/Info.plist").read_bytes()
        vdpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyVoDphyStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != vdpdest] + [(vdpdest, 0o644, vdplist_b)]
    elif t == "FireflySramStudio":
        srplist_b = (root / "UniXNU-firefly/package/FireflySramStudio/Info.plist").read_bytes()
        srpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflySramStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != srpdest] + [(srpdest, 0o644, srplist_b)]
    elif t == "FireflyEmmcStudio":
        emplist_b = (root / "UniXNU-firefly/package/FireflyEmmcStudio/Info.plist").read_bytes()
        empdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyEmmcStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != empdest] + [(empdest, 0o644, emplist_b)]
    elif t == "FireflyGicStudio":
        gcplist_b = (root / "UniXNU-firefly/package/FireflyGicStudio/Info.plist").read_bytes()
        gcpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyGicStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != gcpdest] + [(gcpdest, 0o644, gcplist_b)]
    elif t == "FireflyPmuStudio":
        pmplist_b = (root / "UniXNU-firefly/package/FireflyPmuStudio/Info.plist").read_bytes()
        pmpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyPmuStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != pmpdest] + [(pmpdest, 0o644, pmplist_b)]
    elif t == "FireflyIommuStudio":
        implist_b = (root / "UniXNU-firefly/package/FireflyIommuStudio/Info.plist").read_bytes()
        impdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyIommuStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != impdest] + [(impdest, 0o644, implist_b)]
    elif t == "FireflyKernelStudio":
        ksplist_b = (root / "UniXNU-firefly/package/FireflyKernelStudio/Info.plist").read_bytes()
        kspdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyKernelStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != kspdest] + [(kspdest, 0o644, ksplist_b)]
    elif t == "FireflyFabricStudio":
        fbplist_b = (root / "UniXNU-firefly/package/FireflyFabricStudio/Info.plist").read_bytes()
        fbpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyFabricStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != fbpdest] + [(fbpdest, 0o644, fbplist_b)]
    elif t == "FireflySiliconStudio":
        siplist_b = (root / "UniXNU-firefly/package/FireflySiliconStudio/Info.plist").read_bytes()
        sipdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflySiliconStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != sipdest] + [(sipdest, 0o644, siplist_b)]
    elif t == "FireflyMaritimeStudio":
        mrplist_b = (root / "UniXNU-firefly/package/FireflyMaritimeStudio/Info.plist").read_bytes()
        mrpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyMaritimeStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != mrpdest] + [(mrpdest, 0o644, mrplist_b)]
    elif t == "FireflyDispatchStudio":
        dpplist_b = (root / "UniXNU-firefly/package/FireflyDispatchStudio/Info.plist").read_bytes()
        dppdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyDispatchStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != dppdest] + [(dppdest, 0o644, dpplist_b)]
    elif t == "FireflyBroadcastStudio":
        bcplist_b = (root / "UniXNU-firefly/package/FireflyBroadcastStudio/Info.plist").read_bytes()
        bcpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyBroadcastStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != bcpdest] + [(bcpdest, 0o644, bcplist_b)]
    elif t == "FireflyCinemaStudio":
        cnplist_b = (root / "UniXNU-firefly/package/FireflyCinemaStudio/Info.plist").read_bytes()
        cnpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyCinemaStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != cnpdest] + [(cnpdest, 0o644, cnplist_b)]
    elif t == "FireflyLithoStudio":
        ltplist_b = (root / "UniXNU-firefly/package/FireflyLithoStudio/Info.plist").read_bytes()
        ltpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyLithoStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != ltpdest] + [(ltpdest, 0o644, ltplist_b)]
    elif t == "FireflyCortexStudio":
        cxplist_b = (root / "UniXNU-firefly/package/FireflyCortexStudio/Info.plist").read_bytes()
        cxpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyCortexStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != cxpdest] + [(cxpdest, 0o644, cxplist_b)]
    elif t == "FireflyGridStudio":
        gdplist_b = (root / "UniXNU-firefly/package/FireflyGridStudio/Info.plist").read_bytes()
        gdpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyGridStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != gdpdest] + [(gdpdest, 0o644, gdplist_b)]
    elif t == "FireflyRoboticsStudio":
        rbplist_b = (root / "UniXNU-firefly/package/FireflyRoboticsStudio/Info.plist").read_bytes()
        rbpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyRoboticsStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != rbpdest] + [(rbpdest, 0o644, rbplist_b)]
    elif t == "FireflyAeroStudio":
        aeplist_b = (root / "UniXNU-firefly/package/FireflyAeroStudio/Info.plist").read_bytes()
        aepdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyAeroStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != aepdest] + [(aepdest, 0o644, aeplist_b)]
    elif t == "FireflyOceanStudio":
        ocplist_b = (root / "UniXNU-firefly/package/FireflyOceanStudio/Info.plist").read_bytes()
        ocpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyOceanStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != ocpdest] + [(ocpdest, 0o644, ocplist_b)]
    elif t == "FireflyAstroStudio":
        asplist_b = (root / "UniXNU-firefly/package/FireflyAstroStudio/Info.plist").read_bytes()
        aspdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyAstroStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != aspdest] + [(aspdest, 0o644, asplist_b)]
    elif t == "FireflyClimateStudio":
        clplist_b = (root / "UniXNU-firefly/package/FireflyClimateStudio/Info.plist").read_bytes()
        clpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyClimateStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != clpdest] + [(clpdest, 0o644, clplist_b)]
    elif t == "FireflyMaterialsStudio":
        mtplist_b = (root / "UniXNU-firefly/package/FireflyMaterialsStudio/Info.plist").read_bytes()
        mtpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyMaterialsStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != mtpdest] + [(mtpdest, 0o644, mtplist_b)]
    elif t == "FireflyBioChemStudio":
        bcplist_b = (root / "UniXNU-firefly/package/FireflyBioChemStudio/Info.plist").read_bytes()
        bcpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyBioChemStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != bcpdest] + [(bcpdest, 0o644, bcplist_b)]
    elif t == "FireflyOrbitStudio":
        orplist_b = (root / "UniXNU-firefly/package/FireflyOrbitStudio/Info.plist").read_bytes()
        orpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyOrbitStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != orpdest] + [(orpdest, 0o644, orplist_b)]
    elif t == "FireflySeismicStudio":
        seplist_b = (root / "UniXNU-firefly/package/FireflySeismicStudio/Info.plist").read_bytes()
        sepdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflySeismicStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != sepdest] + [(sepdest, 0o644, seplist_b)]
    elif t == "FireflyAcousticStudio":
        acplist_b = (root / "UniXNU-firefly/package/FireflyAcousticStudio/Info.plist").read_bytes()
        acpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyAcousticStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != acpdest] + [(acpdest, 0o644, acplist_b)]
    elif t == "FireflyPlasmaStudio":
        plplist_b = (root / "UniXNU-firefly/package/FireflyPlasmaStudio/Info.plist").read_bytes()
        plpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyPlasmaStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != plpdest] + [(plpdest, 0o644, plplist_b)]
    elif t == "FireflyPhotonicsStudio":
        phplist_b = (root / "UniXNU-firefly/package/FireflyPhotonicsStudio/Info.plist").read_bytes()
        phpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyPhotonicsStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != phpdest] + [(phpdest, 0o644, phplist_b)]
    elif t == "FireflyQuantumStudio":
        qtplist_b = (root / "UniXNU-firefly/package/FireflyQuantumStudio/Info.plist").read_bytes()
        qtpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyQuantumStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != qtpdest] + [(qtpdest, 0o644, qtplist_b)]
    elif t == "FireflyLatticeStudio":
        ltplist_b = (root / "UniXNU-firefly/package/FireflyLatticeStudio/Info.plist").read_bytes()
        ltpdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyLatticeStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != ltpdest] + [(ltpdest, 0o644, ltplist_b)]
    elif t == "FireflyDynamicsStudio":
        dyplist_b = (root / "UniXNU-firefly/package/FireflyDynamicsStudio/Info.plist").read_bytes()
        dypdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyDynamicsStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != dypdest] + [(dypdest, 0o644, dyplist_b)]
    elif t == "FireflySpatialStudio":
        spplist_b = (root / "UniXNU-firefly/package/FireflySpatialStudio/Info.plist").read_bytes()
        sppdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflySpatialStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != sppdest] + [(sppdest, 0o644, spplist_b)]
    elif t == "FireflySemanticStudio":
        semplist_b = (root / "UniXNU-firefly/package/FireflySemanticStudio/Info.plist").read_bytes()
        sempdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflySemanticStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != sempdest] + [(sempdest, 0o644, semplist_b)]
    elif t == "FireflyScriptStudio":
        ssplist_b = (root / "UniXNU-firefly/package/FireflyScriptStudio/Info.plist").read_bytes()
        sspdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyScriptStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != sspdest] + [(sspdest, 0o644, ssplist_b)]
    elif t == "FireflyRenderStudio":
        rsplist_b = (root / "UniXNU-firefly/package/FireflyRenderStudio/Info.plist").read_bytes()
        rspdest = "GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyRenderStudio-Info.plist"
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != rspdest] + [(rspdest, 0o644, rsplist_b)]
    elif t == "FireflySignalLab":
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
               "/bin/mkdir -p /Applications/FireflyPinNoc64Studio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyPinNoc64Studio /Applications/FireflyPinNoc64Studio.app/Contents/MacOS/FireflyPinNoc64Studio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyPinNoc64Studio.app/Contents/MacOS/FireflyPinNoc64Studio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyPinNoc64Studio-Info.plist /Applications/FireflyPinNoc64Studio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyPinNoc64Studio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyPinNoc64Studio.app/Contents/MacOS/FireflyPinNoc64Studio /usr/local/bin/firefly-pinnoc64-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-pinnoc64-e2e /usr/local/bin/firefly-pinnoc64-e2e",
        "/bin/mkdir -p /Applications/FireflyCruPll64Studio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyCruPll64Studio /Applications/FireflyCruPll64Studio.app/Contents/MacOS/FireflyCruPll64Studio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyCruPll64Studio.app/Contents/MacOS/FireflyCruPll64Studio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyCruPll64Studio-Info.plist /Applications/FireflyCruPll64Studio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyCruPll64Studio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyCruPll64Studio.app/Contents/MacOS/FireflyCruPll64Studio /usr/local/bin/firefly-crupll64-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-crupll64-e2e /usr/local/bin/firefly-crupll64-e2e",
        "/bin/mkdir -p /Applications/FireflyPhpAud64Studio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyPhpAud64Studio /Applications/FireflyPhpAud64Studio.app/Contents/MacOS/FireflyPhpAud64Studio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyPhpAud64Studio.app/Contents/MacOS/FireflyPhpAud64Studio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyPhpAud64Studio-Info.plist /Applications/FireflyPhpAud64Studio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyPhpAud64Studio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyPhpAud64Studio.app/Contents/MacOS/FireflyPhpAud64Studio /usr/local/bin/firefly-phpaud64-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-phpaud64-e2e /usr/local/bin/firefly-phpaud64-e2e",
        "/bin/mkdir -p /Applications/FireflyUsbSys64Studio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyUsbSys64Studio /Applications/FireflyUsbSys64Studio.app/Contents/MacOS/FireflyUsbSys64Studio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyUsbSys64Studio.app/Contents/MacOS/FireflyUsbSys64Studio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyUsbSys64Studio-Info.plist /Applications/FireflyUsbSys64Studio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyUsbSys64Studio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyUsbSys64Studio.app/Contents/MacOS/FireflyUsbSys64Studio /usr/local/bin/firefly-usbsys64-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-usbsys64-e2e /usr/local/bin/firefly-usbsys64-e2e",
        "/bin/mkdir -p /Applications/FireflyMipiVi64Studio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyMipiVi64Studio /Applications/FireflyMipiVi64Studio.app/Contents/MacOS/FireflyMipiVi64Studio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyMipiVi64Studio.app/Contents/MacOS/FireflyMipiVi64Studio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyMipiVi64Studio-Info.plist /Applications/FireflyMipiVi64Studio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyMipiVi64Studio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyMipiVi64Studio.app/Contents/MacOS/FireflyMipiVi64Studio /usr/local/bin/firefly-mipivi64-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-mipivi64-e2e /usr/local/bin/firefly-mipivi64-e2e",
        "/bin/mkdir -p /Applications/FireflyPvtmCodecStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyPvtmCodecStudio /Applications/FireflyPvtmCodecStudio.app/Contents/MacOS/FireflyPvtmCodecStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyPvtmCodecStudio.app/Contents/MacOS/FireflyPvtmCodecStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyPvtmCodecStudio-Info.plist /Applications/FireflyPvtmCodecStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyPvtmCodecStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyPvtmCodecStudio.app/Contents/MacOS/FireflyPvtmCodecStudio /usr/local/bin/firefly-pvtmcodec-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-pvtmcap-full32-e2e /usr/local/bin/firefly-pvtmcap-full32-e2e",
        "/bin/mkdir -p /Applications/FireflyGpuAudStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyGpuAudStudio /Applications/FireflyGpuAudStudio.app/Contents/MacOS/FireflyGpuAudStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyGpuAudStudio.app/Contents/MacOS/FireflyGpuAudStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyGpuAudStudio-Info.plist /Applications/FireflyGpuAudStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyGpuAudStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyGpuAudStudio.app/Contents/MacOS/FireflyGpuAudStudio /usr/local/bin/firefly-gpuaud-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-gpuaud-vnode-e2e /usr/local/bin/firefly-gpuaud-vnode-e2e",
        "/bin/mkdir -p /Applications/FireflyVopUsbStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyVopUsbStudio /Applications/FireflyVopUsbStudio.app/Contents/MacOS/FireflyVopUsbStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyVopUsbStudio.app/Contents/MacOS/FireflyVopUsbStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyVopUsbStudio-Info.plist /Applications/FireflyVopUsbStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyVopUsbStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyVopUsbStudio.app/Contents/MacOS/FireflyVopUsbStudio /usr/local/bin/firefly-vopusb-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-vopusb-poll-e2e /usr/local/bin/firefly-vopusb-poll-e2e",
        "/bin/mkdir -p /Applications/FireflyVoDphyStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyVoDphyStudio /Applications/FireflyVoDphyStudio.app/Contents/MacOS/FireflyVoDphyStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyVoDphyStudio.app/Contents/MacOS/FireflyVoDphyStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyVoDphyStudio-Info.plist /Applications/FireflyVoDphyStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyVoDphyStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyVoDphyStudio.app/Contents/MacOS/FireflyVoDphyStudio /usr/local/bin/firefly-vodphy-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-vodphy-sig-e2e /usr/local/bin/firefly-vodphy-sig-e2e",
        "/bin/mkdir -p /Applications/FireflySramStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflySramStudio /Applications/FireflySramStudio.app/Contents/MacOS/FireflySramStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflySramStudio.app/Contents/MacOS/FireflySramStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflySramStudio-Info.plist /Applications/FireflySramStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflySramStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflySramStudio.app/Contents/MacOS/FireflySramStudio /usr/local/bin/firefly-sram-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-sramcpu-vmdup-e2e /usr/local/bin/firefly-sramcpu-vmdup-e2e",
        "/bin/mkdir -p /Applications/FireflyEmmcStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyEmmcStudio /Applications/FireflyEmmcStudio.app/Contents/MacOS/FireflyEmmcStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyEmmcStudio.app/Contents/MacOS/FireflyEmmcStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyEmmcStudio-Info.plist /Applications/FireflyEmmcStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyEmmcStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyEmmcStudio.app/Contents/MacOS/FireflyEmmcStudio /usr/local/bin/firefly-emmc-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-emmcphy-atgcd-e2e /usr/local/bin/firefly-emmcphy-atgcd-e2e",
        "/bin/mkdir -p /Applications/FireflyGicStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyGicStudio /Applications/FireflyGicStudio.app/Contents/MacOS/FireflyGicStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyGicStudio.app/Contents/MacOS/FireflyGicStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyGicStudio-Info.plist /Applications/FireflyGicStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyGicStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyGicStudio.app/Contents/MacOS/FireflyGicStudio /usr/local/bin/firefly-gic-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-gicphy-iov-e2e /usr/local/bin/firefly-gicphy-iov-e2e",
        "/bin/mkdir -p /Applications/FireflyPmuStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyPmuStudio /Applications/FireflyPmuStudio.app/Contents/MacOS/FireflyPmuStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyPmuStudio.app/Contents/MacOS/FireflyPmuStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyPmuStudio-Info.plist /Applications/FireflyPmuStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyPmuStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyPmuStudio.app/Contents/MacOS/FireflyPmuStudio /usr/local/bin/firefly-pmu-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-pmucru-ioctl-e2e /usr/local/bin/firefly-pmucru-ioctl-e2e",
        "/bin/mkdir -p /Applications/FireflyIommuStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyIommuStudio /Applications/FireflyIommuStudio.app/Contents/MacOS/FireflyIommuStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyIommuStudio.app/Contents/MacOS/FireflyIommuStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyIommuStudio-Info.plist /Applications/FireflyIommuStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyIommuStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyIommuStudio.app/Contents/MacOS/FireflyIommuStudio /usr/local/bin/firefly-iommu-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-iommu-kqueue-e2e /usr/local/bin/firefly-iommu-kqueue-e2e",
        "/bin/mkdir -p /Applications/FireflyKernelStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyKernelStudio /Applications/FireflyKernelStudio.app/Contents/MacOS/FireflyKernelStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyKernelStudio.app/Contents/MacOS/FireflyKernelStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyKernelStudio-Info.plist /Applications/FireflyKernelStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyKernelStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyKernelStudio.app/Contents/MacOS/FireflyKernelStudio /usr/local/bin/firefly-kernel-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-cdev-mmap-e2e /usr/local/bin/firefly-cdev-mmap-e2e",
        "/bin/mkdir -p /Applications/FireflyFabricStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyFabricStudio /Applications/FireflyFabricStudio.app/Contents/MacOS/FireflyFabricStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyFabricStudio.app/Contents/MacOS/FireflyFabricStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyFabricStudio-Info.plist /Applications/FireflyFabricStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyFabricStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyFabricStudio.app/Contents/MacOS/FireflyFabricStudio /usr/local/bin/firefly-fabric-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-fabric-e2e /usr/local/bin/firefly-fabric-e2e",
        "/bin/mkdir -p /Applications/FireflySiliconStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflySiliconStudio /Applications/FireflySiliconStudio.app/Contents/MacOS/FireflySiliconStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflySiliconStudio.app/Contents/MacOS/FireflySiliconStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflySiliconStudio-Info.plist /Applications/FireflySiliconStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflySiliconStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflySiliconStudio.app/Contents/MacOS/FireflySiliconStudio /usr/local/bin/firefly-silicon-studio",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-gmac-bench /usr/local/bin/firefly-gmac-bench",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-usb-bench /usr/local/bin/firefly-usb-bench",
        "/bin/ln -sf /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-drivers-e2e /usr/local/bin/firefly-drivers-e2e",
        "/bin/mkdir -p /Applications/FireflyMaritimeStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyMaritimeStudio /Applications/FireflyMaritimeStudio.app/Contents/MacOS/FireflyMaritimeStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyMaritimeStudio.app/Contents/MacOS/FireflyMaritimeStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyMaritimeStudio-Info.plist /Applications/FireflyMaritimeStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyMaritimeStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyMaritimeStudio.app/Contents/MacOS/FireflyMaritimeStudio /usr/local/bin/firefly-maritime-studio",
        "/bin/mkdir -p /Applications/FireflyDispatchStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyDispatchStudio /Applications/FireflyDispatchStudio.app/Contents/MacOS/FireflyDispatchStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyDispatchStudio.app/Contents/MacOS/FireflyDispatchStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyDispatchStudio-Info.plist /Applications/FireflyDispatchStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyDispatchStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyDispatchStudio.app/Contents/MacOS/FireflyDispatchStudio /usr/local/bin/firefly-dispatch-studio",
        "/bin/mkdir -p /Applications/FireflyBroadcastStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyBroadcastStudio /Applications/FireflyBroadcastStudio.app/Contents/MacOS/FireflyBroadcastStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyBroadcastStudio.app/Contents/MacOS/FireflyBroadcastStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyBroadcastStudio-Info.plist /Applications/FireflyBroadcastStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyBroadcastStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyBroadcastStudio.app/Contents/MacOS/FireflyBroadcastStudio /usr/local/bin/firefly-broadcast-studio",
        "/bin/mkdir -p /Applications/FireflyCinemaStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyCinemaStudio /Applications/FireflyCinemaStudio.app/Contents/MacOS/FireflyCinemaStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyCinemaStudio.app/Contents/MacOS/FireflyCinemaStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyCinemaStudio-Info.plist /Applications/FireflyCinemaStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyCinemaStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyCinemaStudio.app/Contents/MacOS/FireflyCinemaStudio /usr/local/bin/firefly-cinema-studio",
        "/bin/mkdir -p /Applications/FireflyLithoStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyLithoStudio /Applications/FireflyLithoStudio.app/Contents/MacOS/FireflyLithoStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyLithoStudio.app/Contents/MacOS/FireflyLithoStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyLithoStudio-Info.plist /Applications/FireflyLithoStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyLithoStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyLithoStudio.app/Contents/MacOS/FireflyLithoStudio /usr/local/bin/firefly-litho-studio",
        "/bin/mkdir -p /Applications/FireflyCortexStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyCortexStudio /Applications/FireflyCortexStudio.app/Contents/MacOS/FireflyCortexStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyCortexStudio.app/Contents/MacOS/FireflyCortexStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyCortexStudio-Info.plist /Applications/FireflyCortexStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyCortexStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyCortexStudio.app/Contents/MacOS/FireflyCortexStudio /usr/local/bin/firefly-cortex-studio",
        "/bin/mkdir -p /Applications/FireflyGridStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyGridStudio /Applications/FireflyGridStudio.app/Contents/MacOS/FireflyGridStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyGridStudio.app/Contents/MacOS/FireflyGridStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyGridStudio-Info.plist /Applications/FireflyGridStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyGridStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyGridStudio.app/Contents/MacOS/FireflyGridStudio /usr/local/bin/firefly-grid-studio",
        "/bin/mkdir -p /Applications/FireflyRoboticsStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyRoboticsStudio /Applications/FireflyRoboticsStudio.app/Contents/MacOS/FireflyRoboticsStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyRoboticsStudio.app/Contents/MacOS/FireflyRoboticsStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyRoboticsStudio-Info.plist /Applications/FireflyRoboticsStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyRoboticsStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyRoboticsStudio.app/Contents/MacOS/FireflyRoboticsStudio /usr/local/bin/firefly-robotics-studio",
        "/bin/mkdir -p /Applications/FireflyAeroStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyAeroStudio /Applications/FireflyAeroStudio.app/Contents/MacOS/FireflyAeroStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyAeroStudio.app/Contents/MacOS/FireflyAeroStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyAeroStudio-Info.plist /Applications/FireflyAeroStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyAeroStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyAeroStudio.app/Contents/MacOS/FireflyAeroStudio /usr/local/bin/firefly-aero-studio",
        "/bin/mkdir -p /Applications/FireflyOceanStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyOceanStudio /Applications/FireflyOceanStudio.app/Contents/MacOS/FireflyOceanStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyOceanStudio.app/Contents/MacOS/FireflyOceanStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyOceanStudio-Info.plist /Applications/FireflyOceanStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyOceanStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyOceanStudio.app/Contents/MacOS/FireflyOceanStudio /usr/local/bin/firefly-ocean-studio",
        "/bin/mkdir -p /Applications/FireflyAstroStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyAstroStudio /Applications/FireflyAstroStudio.app/Contents/MacOS/FireflyAstroStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyAstroStudio.app/Contents/MacOS/FireflyAstroStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyAstroStudio-Info.plist /Applications/FireflyAstroStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyAstroStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyAstroStudio.app/Contents/MacOS/FireflyAstroStudio /usr/local/bin/firefly-astro-studio",
        "/bin/mkdir -p /Applications/FireflyClimateStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyClimateStudio /Applications/FireflyClimateStudio.app/Contents/MacOS/FireflyClimateStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyClimateStudio.app/Contents/MacOS/FireflyClimateStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyClimateStudio-Info.plist /Applications/FireflyClimateStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyClimateStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyClimateStudio.app/Contents/MacOS/FireflyClimateStudio /usr/local/bin/firefly-climate-studio",
        "/bin/mkdir -p /Applications/FireflyMaterialsStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyMaterialsStudio /Applications/FireflyMaterialsStudio.app/Contents/MacOS/FireflyMaterialsStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyMaterialsStudio.app/Contents/MacOS/FireflyMaterialsStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyMaterialsStudio-Info.plist /Applications/FireflyMaterialsStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyMaterialsStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyMaterialsStudio.app/Contents/MacOS/FireflyMaterialsStudio /usr/local/bin/firefly-materials-studio",
        "/bin/mkdir -p /Applications/FireflyBioChemStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyBioChemStudio /Applications/FireflyBioChemStudio.app/Contents/MacOS/FireflyBioChemStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyBioChemStudio.app/Contents/MacOS/FireflyBioChemStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyBioChemStudio-Info.plist /Applications/FireflyBioChemStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyBioChemStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyBioChemStudio.app/Contents/MacOS/FireflyBioChemStudio /usr/local/bin/firefly-biochem-studio",
        "/bin/mkdir -p /Applications/FireflyOrbitStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyOrbitStudio /Applications/FireflyOrbitStudio.app/Contents/MacOS/FireflyOrbitStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyOrbitStudio.app/Contents/MacOS/FireflyOrbitStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyOrbitStudio-Info.plist /Applications/FireflyOrbitStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyOrbitStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyOrbitStudio.app/Contents/MacOS/FireflyOrbitStudio /usr/local/bin/firefly-orbit-studio",
        "/bin/mkdir -p /Applications/FireflySeismicStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflySeismicStudio /Applications/FireflySeismicStudio.app/Contents/MacOS/FireflySeismicStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflySeismicStudio.app/Contents/MacOS/FireflySeismicStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflySeismicStudio-Info.plist /Applications/FireflySeismicStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflySeismicStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflySeismicStudio.app/Contents/MacOS/FireflySeismicStudio /usr/local/bin/firefly-seismic-studio",
        "/bin/mkdir -p /Applications/FireflyAcousticStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyAcousticStudio /Applications/FireflyAcousticStudio.app/Contents/MacOS/FireflyAcousticStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyAcousticStudio.app/Contents/MacOS/FireflyAcousticStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyAcousticStudio-Info.plist /Applications/FireflyAcousticStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyAcousticStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyAcousticStudio.app/Contents/MacOS/FireflyAcousticStudio /usr/local/bin/firefly-acoustic-studio",
        "/bin/mkdir -p /Applications/FireflyPlasmaStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyPlasmaStudio /Applications/FireflyPlasmaStudio.app/Contents/MacOS/FireflyPlasmaStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyPlasmaStudio.app/Contents/MacOS/FireflyPlasmaStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyPlasmaStudio-Info.plist /Applications/FireflyPlasmaStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyPlasmaStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyPlasmaStudio.app/Contents/MacOS/FireflyPlasmaStudio /usr/local/bin/firefly-plasma-studio",
        "/bin/mkdir -p /Applications/FireflyPhotonicsStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyPhotonicsStudio /Applications/FireflyPhotonicsStudio.app/Contents/MacOS/FireflyPhotonicsStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyPhotonicsStudio.app/Contents/MacOS/FireflyPhotonicsStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyPhotonicsStudio-Info.plist /Applications/FireflyPhotonicsStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyPhotonicsStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyPhotonicsStudio.app/Contents/MacOS/FireflyPhotonicsStudio /usr/local/bin/firefly-photonics-studio",
        "/bin/mkdir -p /Applications/FireflyQuantumStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyQuantumStudio /Applications/FireflyQuantumStudio.app/Contents/MacOS/FireflyQuantumStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyQuantumStudio.app/Contents/MacOS/FireflyQuantumStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyQuantumStudio-Info.plist /Applications/FireflyQuantumStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyQuantumStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyQuantumStudio.app/Contents/MacOS/FireflyQuantumStudio /usr/local/bin/firefly-quantum-studio",
        "/bin/mkdir -p /Applications/FireflyLatticeStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyLatticeStudio /Applications/FireflyLatticeStudio.app/Contents/MacOS/FireflyLatticeStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyLatticeStudio.app/Contents/MacOS/FireflyLatticeStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyLatticeStudio-Info.plist /Applications/FireflyLatticeStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyLatticeStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyLatticeStudio.app/Contents/MacOS/FireflyLatticeStudio /usr/local/bin/firefly-lattice-studio",
        "/bin/mkdir -p /Applications/FireflyDynamicsStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyDynamicsStudio /Applications/FireflyDynamicsStudio.app/Contents/MacOS/FireflyDynamicsStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyDynamicsStudio.app/Contents/MacOS/FireflyDynamicsStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyDynamicsStudio-Info.plist /Applications/FireflyDynamicsStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyDynamicsStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyDynamicsStudio.app/Contents/MacOS/FireflyDynamicsStudio /usr/local/bin/firefly-dynamics-studio",
        "/bin/mkdir -p /Applications/FireflySpatialStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflySpatialStudio /Applications/FireflySpatialStudio.app/Contents/MacOS/FireflySpatialStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflySpatialStudio.app/Contents/MacOS/FireflySpatialStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflySpatialStudio-Info.plist /Applications/FireflySpatialStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflySpatialStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflySpatialStudio.app/Contents/MacOS/FireflySpatialStudio /usr/local/bin/firefly-spatial-studio",
        "/bin/mkdir -p /Applications/FireflySemanticStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflySemanticStudio /Applications/FireflySemanticStudio.app/Contents/MacOS/FireflySemanticStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflySemanticStudio.app/Contents/MacOS/FireflySemanticStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflySemanticStudio-Info.plist /Applications/FireflySemanticStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflySemanticStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflySemanticStudio.app/Contents/MacOS/FireflySemanticStudio /usr/local/bin/firefly-semantic-studio",
        "/bin/mkdir -p /Applications/FireflyScriptStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyScriptStudio /Applications/FireflyScriptStudio.app/Contents/MacOS/FireflyScriptStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyScriptStudio.app/Contents/MacOS/FireflyScriptStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyScriptStudio-Info.plist /Applications/FireflyScriptStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyScriptStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyScriptStudio.app/Contents/MacOS/FireflyScriptStudio /usr/local/bin/firefly-script-studio",
        "/bin/mkdir -p /Applications/FireflyRenderStudio.app/Contents/MacOS 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/FireflyRenderStudio /Applications/FireflyRenderStudio.app/Contents/MacOS/FireflyRenderStudio 2>/dev/null || true",
        "/bin/chmod 0755 /Applications/FireflyRenderStudio.app/Contents/MacOS/FireflyRenderStudio 2>/dev/null || true",
        "/bin/cp -X -f /Library/GPUBundles/NativeMaliMetal.bundle/Contents/Resources/FireflyRenderStudio-Info.plist /Applications/FireflyRenderStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/chmod 0644 /Applications/FireflyRenderStudio.app/Contents/Info.plist 2>/dev/null || true",
        "/bin/ln -sf /Applications/FireflyRenderStudio.app/Contents/MacOS/FireflyRenderStudio /usr/local/bin/firefly-render-studio",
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


import subprocess as _sp
_clt = Path("/opt/unixnu-linux/CommandLineTools/usr/bin")
def _parse_cs_meta(b: bytes):
    cpusub, ft, nc = struct.unpack_from("<III", b, 8)
    off = 32; cs_off = 0; cs_sz = 0; t_off = 0; t_sz = 0
    for _ in range(nc):
        cmd, sz = struct.unpack_from("<II", b, off)
        if cmd == 0x19 and b[off+8:off+24].split(bytes([0]), 1)[0] == b"__TEXT":
            t_off, t_sz = struct.unpack_from("<QQ", b, off + 40)
        elif cmd == 0x1d:
            cs_off, cs_sz = struct.unpack_from("<II", b, off + 8)
        off += sz
    return cpusub, ft, t_off, t_sz, cs_off, cs_sz

def _build_ld64_adhoc_cs(code_b: bytes, ident: str, exec_base: int, exec_lim: int, exec_flags: int, alloc_sz: int) -> bytes:
    clim = len(code_b)
    nslots = (clim + 4095) // 4096
    idb = ident.encode("utf-8") + bytes([0])
    idoff = 88
    hoff = idoff + len(idb)
    cdlen = hoff + nslots * 32
    sblen = 20 + cdlen
    assert sblen <= alloc_sz
    hashes = b"".join(hashlib.sha256(code_b[i*4096:min((i+1)*4096, clim)]).digest() for i in range(nslots))
    sb = struct.pack(">IIIII", 0xfade0cc0, sblen, 1, 0, 20)
    cd = struct.pack(">IIIIIIIIIBBBBIIIIQQQQ", 0xfade0c02, cdlen, 0x20400, 0x20002, hoff, idoff, 0, nslots, clim, 32, 2, 0, 12, 0, 0, 0, 0, 0, exec_base, exec_lim, exec_flags)
    raw = sb + cd + idb + hashes
    return raw + bytes(alloc_sz - len(raw))

_fmap = {n: (m, b) for (n, m, b) in files}
for _bk in ("FireflyPinNoc64Studio", "firefly-pinnoc64-e2e", "FireflyCruPll64Studio", "firefly-crupll64-e2e", "FireflyPhpAud64Studio", "firefly-phpaud64-e2e", "FireflyUsbSys64Studio", "firefly-usbsys64-e2e", "FireflyMipiVi64Studio", "firefly-mipivi64-e2e", "FireflyPvtmCodecStudio", "firefly-pvtmcap-full32-e2e", "FireflyGpuAudStudio", "firefly-gpuaud-vnode-e2e", "FireflyVopUsbStudio", "firefly-vopusb-poll-e2e", "FireflyVoDphyStudio", "firefly-vodphy-sig-e2e", "FireflySramStudio", "firefly-sramcpu-vmdup-e2e", "FireflyEmmcStudio", "firefly-emmcphy-atgcd-e2e", "FireflyNeuralForge", "FireflyVaultHub", "FireflyReportStudio", "FireflyBenchLab", "FireflyEdgeServer", "FireflyControlDeck", "FireflyMediaForge", "FireflyAudioStudio", "FireflyVision", "FireflyMonitor", "FireflyWireless", "FireflyGicStudio", "firefly-gicphy-iov-e2e", "FireflyPmuStudio", "firefly-pmucru-ioctl-e2e", "FireflyIommuStudio", "firefly-iommu-kqueue-e2e", "FireflyKernelStudio", "firefly-cdev-mmap-e2e", "FireflyFabricStudio", "firefly-fabric-e2e", "FireflySiliconStudio", "FireflyClimateStudio", "FireflyMaterialsStudio", "FireflyBioChemStudio", "FireflyOrbitStudio", "FireflySeismicStudio", "FireflyAcousticStudio", "FireflyPlasmaStudio", "FireflyPhotonicsStudio", "FireflyQuantumStudio", "FireflyLatticeStudio", "FireflyDynamicsStudio", "FireflySpatialStudio", "FireflySemanticStudio", "FireflyScriptStudio", "FireflyRenderStudio", "FireflySignalLab", "firefly-gmac-bench", "firefly-usb-bench", "firefly-drivers-e2e", "FireflyMaritimeStudio", "FireflyDispatchStudio", "FireflyBroadcastStudio", "FireflyCinemaStudio", "FireflyLithoStudio", "FireflyCortexStudio", "FireflyGridStudio", "FireflyRoboticsStudio", "FireflyAeroStudio", "FireflyOceanStudio", "FireflyAstroStudio", "FireflyPlayer", "firefly-wifi-scan", "firefly-wireless-bench", "firefly-adbd", "firefly-netd", "firefly-net-bench", "firefly-4k-codec-bench", "firefly-hdr10-vt-bench", "firefly-avfoundation-bench", "firefly-venc-bench", "firefly-vdec-bench", "firefly-av1d-bench", "mali-vk-bench", "firefly-avf-pure-client", "firefly-iep-bench", "firefly-rga2-bench", "firefly-dma-bench", "firefly-jpegd-bench", "firefly-vpu-bench", "firefly-rga-bench", "firefly-npu-bench", "firefly-audio-bench"):
    _dest = f"GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/{_bk}"
    if _dest not in _fmap:
        continue
    _m, _orig = _fmap[_dest]
    _csub, _, _, _, _, _ = _parse_cs_meta(_orig)
    _arch = "arm64e" if (_csub & 0xff) == 2 else "arm64"
    _pin = scratch / f"{_bk}.orig"; _pst = scratch / f"{_bk}.st"; _pal = scratch / f"{_bk}.al"
    _pin.write_bytes(_orig)
    _sp.check_call([str(_clt / "strip"), "-u", "-r", "-o", str(_pst), str(_pin)], stderr=_sp.DEVNULL)
    _st_len = _pst.stat().st_size
    _est = (_st_len + 4095) // 4096 + 2
    _asz = ((20 + 88 + len(_bk) + 1 + _est * 32) + 15) & ~15
    _sp.check_call([str(_clt / "codesign_allocate"), "-i", str(_pst), "-a", _arch, str(_asz), "-o", str(_pal)], stderr=_sp.DEVNULL)
    _alb = _pal.read_bytes()
    _, _ft2, _to2, _ts2, _cso2, _css2 = _parse_cs_meta(_alb)
    _signed = _alb[:_cso2] + _build_ld64_adhoc_cs(_alb[:_cso2], _bk, _to2, _ts2, 1 if _ft2 == 2 else 0, _css2)
    if len(_signed) + 512 < len(_orig):
        _nh = calc_cdhash(_signed)
        cd_map[_bk] = _nh
        files = [(n, m & 0o777, b) for (n, m, b) in files if n != _dest] + [(_dest, 0o755, _signed)]
        print(f"[build-userland] Stripped LC_SYMTAB & re-signed {_bk}: {len(_orig)} -> {len(_signed)} B (saved {len(_orig)-len(_signed)} B, cdhash={_nh[:12]}...)")

cd_path.write_text(json.dumps(cd_map, indent=2) + "\n")
aad.write(str(addon_path), files)
print(f"[build-userland] Updated NativeMaliMetal.gpuaddon ({len(files)} entries, {addon_path.stat().st_size} B)")
PY

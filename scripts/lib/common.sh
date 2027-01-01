#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Shared constants, ephemeral scratch management & safety invariants.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
if [ -f "$REPO_ROOT/.env" ]; then
  # shellcheck disable=SC1091
  source "$REPO_ROOT/.env"
fi

FIREFLY_ADB_SERIAL="${FIREFLY_ADB_SERIAL:-522485aca1eb578e}"
FIREFLY_UART_DEV="${FIREFLY_UART_DEV:-/dev/ttyUSB0}"
FIREFLY_UART_BAUD="${FIREFLY_UART_BAUD:-1500000}"

FIREFLY_LLVM_CLANG="${FIREFLY_LLVM_CLANG:-/opt/unixnu-linux/llvm/bin/clang-24}"
FIREFLY_CLT_BIN="${FIREFLY_CLT_BIN:-/opt/unixnu-linux/CommandLineTools/usr/bin}"
FIREFLY_SDK_STUBS="$REPO_ROOT/build/sequoia-metal/sdk-stubs"

# Frozen Prelinked Kernel Invariants (Probe 305 + v306 perflevels + v307 Mali bundle mmap + v308 FJCVTZS + v309 FRINTTS/FlagM2 + v313 CS_TILER_OOM + v315-v317 7.65 GiB 5-bank lowram & dynamic 40-bit Venc/Vdec/Av1d IOMMUs + v318 DWC3 ADB recovery + v319 dynamic 512MB VRAM + v320 957MHz@850mV GPU + v324 13 dynamic low4g WC DMA drivers + v325 7.67 GiB 5-bank merged LOWRAM2 & 0 static DMA below 0x31400000 + v326 7.69 GiB / 99.16% 7-bank UEFI BootServices reclaim + v327 SavePanicInfo null-guard & NativeMaliMetal deferral.rs deadlock fix + v328 Rk3588GicPinPhy 8-core awake mask fix + v329 native macOS L2 en1 Wi-Fi ifnet retiring utun0/utun1/utun5 + v330 NativeEmmc internal eMMC/SSD metadata, AGX vendor/device IDs & firefly-sp-hook + v331 NativeEmmc whole-disk GUID_partition_scheme tag & bindfs /usr/sbin/system_profiler overlay + v332 Rk3588Gmac1 KEV_DL_LINK_ON/OFF events & Rk3588PcieSata auto hotplug thread + v333 Rk3588Wireless EHCI1 Periodic Frame List + 1ms iTD SCO Alt 0..5 isochronous engine + v334 Rk3588UsbHost composite BOT fix, xHCI Disable Slot cleanup, 512B cfg descriptor + v335 live 5-ctrl PORTSC/RhPortStatus0 telemetry in debug.firefly_usb + v336 Rk3588Wireless EHCI1 HS external hub/nested-hub/BOT/HID split-transaction host engine + v337 FIREFLY_WL_IOC_EXT_LIST real USB descriptor export for native AppleUSBUserHCI enumeration + v338 VirtualGpt IOGUIDPartitionScheme slices + hybrid 64-bit hw.physmem/overflow-free hw.usermem + v339 Content Hint GPT sync & PortPowerOn mask telemetry + v340 dynamic ID_AA64ISAR0 ARMv8 Crypto AES/PMULL/SHA1/SHA256, real CPU/bus clock frequencies, Jpegd cold-init fix, NPU 1000 MHz OPP + v341 rebuilt kern_mib.o + v342 rebuilt 6 stale drivers into libRk3588Emmc.a restoring full v332-v339 parity + v344 NativeLegacyDisplay IOMFBDisplayRefresh at 60Hz with 17 call-site PAC divs restored fixing WindowServer 100% cursor timer spin + v345 real LPDDR4 hw.memfrequency*, 64-bit hw.cachesize[0], pipelined 16-frame EQoS DMA loopback + v346 RK3588S hw.l2cachesize=128KiB/hw.l3cachesize=3MiB, adaptive ehciRxDeqLocked idle backoff, live SCDynamicStore ServiceOrder dedupe, lower usbhci/wifi idle polling, SPDisplays HDMI0 fix, quiet NativeMaliMetal stderr + v347 RKNPU PC_DMA contiguous chaining up to 64 tasks with scratch-output proof & hoisted batch polling, relaxed firefly-usbhci wake-keeper post-enum sleeps, disabled thermalmonitord SMC spam)
FROZEN_KERNEL_REL="build/sequoia-xnu/arm64-fileset/24H241-soft-pauth-apfs-v347.macho"
FROZEN_KERNEL_ORIG_SHA256="57e689fc5b7648894eb13fd316d307b17719408c4456fb7f23b74f4df45f4771"
FROZEN_KERNEL_TRANSLATED_SHA256="82dc5d75defcd7bd05e1a41ba769a4f3f6a72686bc067fbd686fa1d9f7251988"
FROZEN_ADT_BYTES=15304

AGENT_FILES=(
  ".agent/README.md"
  ".agent/architecture.md"
  ".agent/workflows.md"
  ".agent/progress-and-todos.md"
  "platform/.agent/README.md"
  "firmware/.agent/README.md"
)

ALLOWED_ROOT_ITEMS=(
  ".agent"
  ".env"
  ".gitignore"
  "Makefile"
  "README.md"
  "build"
  "docs"
  "firefly.sh"
  "firmware"
  "inputs"
  "inventory"
  "patches"
  "platform"
  "refs"
  "scripts"
  "tools"
)

find_macos_sdk() {
  if [ -n "${FIREFLY_MACOS_SDK:-}" ] && [ -d "$FIREFLY_MACOS_SDK/System/Library/Frameworks" ]; then
    printf '%s\n' "$FIREFLY_MACOS_SDK"
    return 0
  fi
  local cand
  for cand in /opt/*-sdk/macos-sdk/MacOSX15.5.sdk /opt/*-sdk/macos-sdk/MacOSX*.sdk "$HOME/rk3588-tools/sdk/MacOSX15.5.sdk" "$HOME/rk3588-tools/sdk"/MacOSX*.sdk "/opt/unixnu-linux/CommandLineTools/SDKs/MacOSX.sdk"; do
    if [ -d "$cand/System/Library/Frameworks" ]; then
      printf '%s\n' "$cand"
      return 0
    fi
  done
  return 1
}

# Ephemeral scratch inside <repo>/.agent-tmp/run-XXXXXX — auto-removed on EXIT so zero clutter remains!
FIREFLY_SCRATCH=""
init_scratch() {
  mkdir -p "$REPO_ROOT/.agent-tmp"
  FIREFLY_SCRATCH="$(mktemp -d "$REPO_ROOT/.agent-tmp/run-XXXXXX")"
  trap 'cleanup_scratch' EXIT
}

cleanup_scratch() {
  if [ -n "${FIREFLY_SCRATCH:-}" ] && [ -d "$FIREFLY_SCRATCH" ]; then
    rm -rf -- "$FIREFLY_SCRATCH"
  fi
  if [ -d "$REPO_ROOT/.agent-tmp" ] && [ -z "$(ls -A "$REPO_ROOT/.agent-tmp" 2>/dev/null)" ]; then
    rmdir "$REPO_ROOT/.agent-tmp" 2>/dev/null || true
  fi
}

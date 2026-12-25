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

# Frozen Prelinked Kernel Invariants (Probe 305 + Probe 340 RK3588S hw.nperflevels=2 4P/4E topology)
FROZEN_KERNEL_REL="build/sequoia-xnu/arm64-fileset/24H241-soft-pauth-apfs-v306.macho"
FROZEN_KERNEL_ORIG_SHA256="359d778e3df508c15ebcfdca2a60b6a7aabce5bbc56006c24327da8f9ce72c34"
FROZEN_KERNEL_TRANSLATED_SHA256="980809a5da76d3fde1efef0d8ece49cf786e28a6c4c9c5bb39cb1151b3674287"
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

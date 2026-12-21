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

# Frozen Prelinked Kernel Invariants (Probe 216+ baseline: 0 B g_io_map growth)
FROZEN_KERNEL_REL="build/sequoia-xnu/arm64-fileset/24H241-soft-pauth-apfs-v271.macho"
FROZEN_KERNEL_ORIG_SHA256="f4b75a54dc0a842c5a0c79778ed9226ec16e1faff804ac389fde2f9e98be82e7"
FROZEN_KERNEL_TRANSLATED_SHA256="d8751f148b3bab6f9f8d15a31cb923cb687338184144372f8366a1ea658620b4"
FROZEN_ADT_BYTES=14860

AGENT_FILES=(
  ".agent/README.md"
  ".agent/architecture.md"
  ".agent/workflows.md"
  ".agent/progress-and-todos.md"
  "UniXNU-firefly/.agent/README.md"
  "uefi-firefly/.agent/README.md"
)

ALLOWED_ROOT_ITEMS=(
  ".agent"
  ".env"
  ".gitignore"
  "Makefile"
  "README.md"
  "UNIXNU-PORT.md"
  "UniXNU-firefly"
  "build"
  "firefly.sh"
  "inputs"
  "inventory"
  "patches"
  "refs"
  "scripts"
  "tools"
  "uefi-firefly"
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

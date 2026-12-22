#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Top-level modular dispatcher for Firefly ROC-RK3588S-PC macOS Sequoia 15.8.3 port.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$REPO_ROOT"

cmd="${1:-help}"
shift || true

case "$cmd" in
  doctor|preflight)
    exec "$REPO_ROOT/scripts/ops/preflight.sh" "$@"
    ;;
  status)
    exec "$REPO_ROOT/scripts/device/device-status.sh" "$@"
    ;;
  build|build-userland|build-app)
    exec "$REPO_ROOT/scripts/build/build-userland.sh" "$@"
    ;;
  pack|package)
    exec "$REPO_ROOT/scripts/build/pack-probe.sh" "$@"
    ;;
  flash)
    exec "$REPO_ROOT/scripts/device/device-flash.sh" "$@"
    ;;
  heal|heal-adb)
    exec "$REPO_ROOT/scripts/device/device-heal-adb.sh" "$@"
    ;;
  net|network)
    exec "$REPO_ROOT/scripts/device/device-net.sh" "$@"
    ;;
  verify|test)
    exec "$REPO_ROOT/scripts/device/device-verify.sh" "$@"
    ;;
  prune|clean|hygiene)
    exec "$REPO_ROOT/scripts/ops/manage-artifacts.sh" "$@"
    ;;
  sync-git|sync)
    exec "$REPO_ROOT/scripts/ops/sync-git.sh" "$@"
    ;;
  help|-h|--help)
    cat <<'EOF'
Usage: ./firefly.sh <command> [options]

Commands:
  doctor                          Run 16-point repository hygiene, directive & toolchain audit
  status                          Show live RK3588S macOS Sequoia hardware & artifact telemetry
  build-userland [profile|target] Cross-compile userspace (profiles: core, e2e, studios, all) via .agent-tmp
  pack [PROBE_ID]                 Rebuild TrustCache + NGPUADD2 & pack 148 MiB sequoia-probe-<ID>.img
  flash [IMAGE_PATH]              100% hands-free (0 manual resets) Tier-1 PSCI -> Safe Linux RAM flash
  heal-adb                        Zero-reboot UART2 firefly-adbd soft-reconnect & USB self-heal
  net [--start|--stop|--bench]    Manage zero-sudo host SLIRP gateway & run UID 501 HTTPS/DNS bench
  verify [--quick|--core|--full]  Run sysctl check, 29/29 core hardware suite, or 94/94 full SoC regression
  prune [--keep N] [--dry-run]    Record SHA256SUMS, prune old images/backups & clean stray /tmp clutter
  sync-git [--check|--push MSG]   Audit 6-file .agent/ rules + zero-leak diff & sync clean git push clone
EOF
    ;;
  *)
    echo "Unknown command: $cmd (run './firefly.sh help')" >&2
    exit 2
    ;;
esac

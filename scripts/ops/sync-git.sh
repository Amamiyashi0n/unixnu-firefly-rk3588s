#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Audited sync from workspace to clean push clone enforcing preflight doctor, 6-file dual directives & zero-leak diff.
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)/common.sh"

PUSH_CLONE="${FIREFLY_PUSH_CLONE:-/tmp/unixnu-firefly-rk3588s-push}"
ACTION="${1:---check}"
COMMIT_MSG="${2:-}"

if ! git -C "$PUSH_CLONE" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  rm -rf "$PUSH_CLONE"
  git clone --quiet git@github.com:Amamiyashi0n/unixnu-firefly-rk3588s.git "$PUSH_CLONE"
fi
if [ -z "$(git -C "$PUSH_CLONE" config user.email || true)" ]; then
  git -C "$PUSH_CLONE" config user.name "$(git -C "$PUSH_CLONE" log -1 --format=%an)"
  git -C "$PUSH_CLONE" config user.email "$(git -C "$PUSH_CLONE" log -1 --format=%ae)"
fi

# 1. Run full 16-point preflight doctor first!
"$REPO_ROOT/scripts/ops/preflight.sh"

# 2. Sync tracked top-level files & trees cleanly (excluding nested .git/.cache/out/build-*)
for top in .gitignore Makefile firefly.sh README.md; do
  [ -f "$REPO_ROOT/$top" ] && cp -f "$REPO_ROOT/$top" "$PUSH_CLONE/$top"
done
chmod +x "$PUSH_CLONE/firefly.sh"
rm -rf "$PUSH_CLONE/UniXNU-firefly" "$PUSH_CLONE/uefi-firefly" "$PUSH_CLONE/UNIXNU-PORT.md"

rsync -a --delete "$REPO_ROOT/.agent/" "$PUSH_CLONE/.agent/"
rsync -a --delete "$REPO_ROOT/docs/" "$PUSH_CLONE/docs/"
rsync -a --delete "$REPO_ROOT/scripts/" "$PUSH_CLONE/scripts/"
rsync -a --delete "$REPO_ROOT/patches/" "$PUSH_CLONE/patches/"
rsync -a --delete --exclude='__pycache__' --exclude='*.o' --exclude='*.so' --exclude='*.bak*' "$REPO_ROOT/tools/" "$PUSH_CLONE/tools/"
rsync -a --delete --exclude='.git' --exclude='.cache' --exclude='__pycache__' --exclude='local.toml' --exclude='.env' --exclude='*.bak*' "$REPO_ROOT/platform/" "$PUSH_CLONE/platform/"
rsync -a --delete --exclude='.git' --exclude='.env' --exclude='out' --exclude='build-*' --exclude='*.bak*' "$REPO_ROOT/firmware/" "$PUSH_CLONE/firmware/"

git -C "$PUSH_CLONE" add -A

# 3. Hard Security & Hygiene Gate: zero personal paths, usernames, LAN/VPS IPs, or tokens in staged diff
CUR_USER="$(id -un)"
LEAK_HITS="$(git -C "$PUSH_CLONE" diff --cached | grep -E "^\+.*(${CUR_USER}|/home/[a-zA-Z0-9_]+|192\.168\.|100\.84\.|PRIVATE[[:space:]]KEY|ghp_[A-Za-z0-9]|github_pat_[A-Za-z0-9])" || true)"
if [ -n "$LEAK_HITS" ]; then
  echo "[sync-git] SECURITY GATE BLOCKED — sensitive path/token in staged diff:" >&2
  echo "$LEAK_HITS" >&2
  exit 1
fi

echo "[sync-git] ZERO_LEAKS_OK & ALL_6_AGENT_DUAL_DIRECTIVES_OK"
git -C "$PUSH_CLONE" status --short --branch

if [ "$ACTION" = "--push" ]; then
  [ -n "$COMMIT_MSG" ] || { echo "Usage: ./firefly.sh sync-git --push '<commit message>'" >&2; exit 2; }
  git -C "$PUSH_CLONE" commit -m "$COMMIT_MSG"
  git -C "$PUSH_CLONE" push origin main
  echo "[sync-git] Pushed HEAD=$(git -C "$PUSH_CLONE" rev-parse HEAD) == origin/main"
fi

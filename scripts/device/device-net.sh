#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Zero-sudo Host SLIRP Gateway & macOS Sequoia XNU utun Network Controller (zero repo or /tmp clutter).
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)/common.sh"

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/firefly-rk3588"
mkdir -p "$CACHE_DIR"
PID_FILE="$CACHE_DIR/net-gateway.pid"
LOG_FILE="$CACHE_DIR/net-gateway.log"
NET_PORT="${FIREFLY_NETD_PORT:-17358}"

ACTION="${1:---status}"

is_running() {
  if [ -f "$PID_FILE" ]; then
    local pid
    pid="$(cat "$PID_FILE" 2>/dev/null || true)"
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      return 0
    fi
  fi
  return 1
}

start_gw() {
  if is_running && adb forward --list 2>/dev/null | grep -q "$FIREFLY_ADB_SERIAL tcp:$NET_PORT" && timeout 4 adb -s "$FIREFLY_ADB_SERIAL" shell '/sbin/ping -c 1 -t 1 10.241.0.1 >/dev/null 2>&1' 2>/dev/null; then
    echo "[net] Host SLIRP gateway already running (PID $(cat "$PID_FILE"), forward tcp:$NET_PORT active)"
  else
    if is_running; then
      kill "$(cat "$PID_FILE")" 2>/dev/null || true
    fi
    pkill -f "$REPO_ROOT/scripts/device/net-gateway.py" 2>/dev/null || true
    sleep 0.3
    rm -f "$PID_FILE"
    "$REPO_ROOT/scripts/device/device-heal-adb.sh" >/dev/null
    adb -s "$FIREFLY_ADB_SERIAL" forward "tcp:$NET_PORT" "tcp:$NET_PORT" >/dev/null
    nohup python3 "$REPO_ROOT/scripts/device/net-gateway.py" >"$LOG_FILE" 2>&1 </dev/null &
    echo $! >"$PID_FILE"
    for _ in $(seq 1 12); do
      grep -q "Connected to firefly-netd" "$LOG_FILE" 2>/dev/null && break
      sleep 0.5
    done
    # Verify device-side firefly-netd actually accepted the forwarded TCP session (link_up:1).
    for _ in $(seq 1 8); do
      if timeout 4 adb -s "$FIREFLY_ADB_SERIAL" shell 'grep -q "\"link_up\":1" /private/var/run/firefly-netd.json 2>/dev/null' >/dev/null 2>&1; then
        break
      fi
      sleep 0.5
    done
    sleep 0.5
    if is_running; then
      echo "[net] Started zero-sudo host SLIRP gateway (PID $(cat "$PID_FILE"), port $NET_PORT)"
    else
      echo "[net] ERROR: gateway exited early:" >&2
      cat "$LOG_FILE" >&2 || true
      exit 1
    fi
  fi
}

stop_gw() {
  if is_running; then
    kill "$(cat "$PID_FILE")" 2>/dev/null || true
  fi
  pkill -f "$REPO_ROOT/scripts/device/net-gateway.py" 2>/dev/null || true
  sleep 0.3
  rm -f "$PID_FILE"
  adb -s "$FIREFLY_ADB_SERIAL" forward --remove "tcp:$NET_PORT" >/dev/null 2>&1 || true
  echo "[net] Stopped host SLIRP gateway."
}

case "$ACTION" in
  --start|start)
    start_gw
    ;;
  --stop|stop)
    stop_gw
    ;;
  --status|status)
    if is_running; then
      echo "[net] Host SLIRP gateway: RUNNING (PID $(cat "$PID_FILE"))"
      tail -n 5 "$LOG_FILE" 2>/dev/null || true
    else
      echo "[net] Host SLIRP gateway: STOPPED"
    fi
    adb -s "$FIREFLY_ADB_SERIAL" shell 'cat /private/var/run/firefly-netd.json 2>/dev/null || echo NETD_NOT_ACTIVE; head -n 12 /private/var/run/firefly-netd.dns 2>/dev/null || true'
    ;;
  --bench|bench)
    start_gw
    sleep 1.0
    adb -s "$FIREFLY_ADB_SERIAL" shell '/usr/local/bin/firefly-net-bench --uid501'
    ;;
  *)
    echo "Usage: ./firefly.sh net [--start|--stop|--status|--bench]" >&2
    exit 2
    ;;
esac

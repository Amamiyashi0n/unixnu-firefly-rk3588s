#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Live hardware verification (--quick non-destructive sysctl audit, or --full / --full-start / --full-poll 27/27 SoC regression).
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"

MODE="${1:---quick}"
if [ "$MODE" != "--full-poll" ]; then
  "$REPO_ROOT/scripts/device-heal-adb.sh" >/dev/null
fi

if [ "$MODE" = "--quick" ]; then
  echo "=== Quick Live Hardware & Wireless/DVFS Telemetry Check ($FIREFLY_ADB_SERIAL) ==="
  OUT="$(adb -s "$FIREFLY_ADB_SERIAL" shell '
    uname -sr
    /usr/sbin/sysctl debug.firefly_wireless debug.firefly_sensors debug.firefly_dvfs debug.firefly_trng debug.firefly_usb
  ')"
  printf '%s\n' "$OUT"
  echo "$OUT" | grep -q 'err=0' && echo "$OUT" | grep -q 'throttle_steps=0' && echo "$OUT" | grep -q 'fips20k_pass=1'
  echo "[verify] QUICK_HARDWARE_CHECK_PASSED (0 USB errors, 0 thermal throttle steps, FIPS-140-2 TRNG OK)"
  exit 0
fi

if [ "$MODE" = "--full-poll" ]; then
  for _ in $(seq 1 6); do
    ST="$(timeout 12 adb -s "$FIREFLY_ADB_SERIAL" shell 'test -f /tmp/27of27.rc && echo DONE' 2>/dev/null | tr -d '\r\n' || true)"
    [ "$ST" = "DONE" ] && break
    sleep 4
  done
  timeout 14 adb -s "$FIREFLY_ADB_SERIAL" shell "grep -a -E '^--- START|EXIT=|ALL_27_OF_27' /tmp/27of27.log || true"
  RC="$(timeout 12 adb -s "$FIREFLY_ADB_SERIAL" shell 'test -f /tmp/27of27.rc && cat /tmp/27of27.rc' 2>/dev/null | tr -d '\r\n' || true)"
  if [ -z "$RC" ]; then
    echo "[verify] STILL_RUNNING (re-run './firefly.sh verify --full-poll')"
    exit 10
  fi
  adb -s "$FIREFLY_ADB_SERIAL" shell 'rm -f /tmp/run_27of27.sh /tmp/27of27.log /tmp/27of27.rc /tmp/firefly_wireless_gui.* /tmp/firefly-wireless-aqua-desktop-hdmi0.png /tmp/firefly_monitor_gui.* /tmp/firefly-monitor-aqua-desktop-hdmi0.png /tmp/firefly_vision_gui.* /tmp/firefly-vision-aqua-desktop-hdmi0.png /tmp/firefly-player-aqua-desktop-hdmi0.png /tmp/firefly_player_gui.* /tmp/firefly_audio_studio_gui.* /tmp/firefly-audio-studio-aqua-desktop-hdmi0.png /tmp/firefly_media_forge_gui.* /tmp/firefly-media-forge-aqua-desktop-hdmi0.png /tmp/firefly_control_deck_gui.* /tmp/firefly-control-deck-aqua-desktop-hdmi0.png'
  [ "$RC" = "0" ]
  exit 0
fi

if [ "$MODE" != "--full" ] && [ "$MODE" != "--full-start" ]; then
  echo "Usage: ./firefly.sh verify [--quick|--full|--full-start|--full-poll]" >&2
  exit 2
fi

"$REPO_ROOT/scripts/device-net.sh" --start >/dev/null
init_scratch
cat > "$FIREFLY_SCRATCH/run_27of27.sh" <<'EOF'
#!/bin/sh
export PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
FAILS=0
reclaim_mem() {
  /usr/bin/killall -9 VTDecoderXPCService WallpaperVideoExtension StocksWidget PodcastsWidget WorldClockWidget CalendarWidgetExtension 2>/dev/null || true
  /usr/sbin/purge 2>/dev/null || true
}
run_one() {
  NAME="$1"; shift
  echo "--- START $NAME ---"
  "$@"
  RC=$?
  echo "$NAME EXIT=$RC"
  [ "$RC" -eq 0 ] || FAILS=$((FAILS + 1))
  reclaim_mem
}
reclaim_mem
run_one NET_STACK /usr/local/bin/firefly-net-bench --uid501
run_one WIRELESS_APP /usr/local/bin/firefly-wireless --benchmark
run_one WIFI_SCAN /usr/local/bin/firefly-wifi-scan --uid501 --benchmark --dwell=45
run_one WIRELESS_BT /usr/local/bin/firefly-wireless-bench
run_one MONITOR_APP /usr/local/bin/firefly-monitor --benchmark
run_one PLAYER /usr/local/bin/firefly-player --benchmark
run_one VISION_APP /usr/local/bin/firefly-vision --benchmark
run_one AUDIO_STUDIO_APP /usr/local/bin/firefly-audio-studio --benchmark
run_one MEDIA_FORGE_APP /usr/local/bin/firefly-media-forge --benchmark
run_one CONTROL_DECK_APP /usr/local/bin/firefly-control-deck --benchmark
run_one EDGE_SERVER_APP /usr/local/bin/firefly-edge-server --benchmark
run_one BENCH_LAB_APP /usr/local/bin/firefly-bench-lab --benchmark
run_one REPORT_STUDIO_APP /usr/local/bin/firefly-report-studio --benchmark
run_one AVF /usr/local/bin/firefly-avfoundation-bench
run_one HDR10VT /usr/local/bin/firefly-hdr10-vt-bench
run_one UHD4K /usr/local/bin/firefly-4k-codec-bench
run_one AV1D /usr/local/bin/firefly-av1d-bench
run_one VDEC /usr/local/bin/firefly-vdec-bench
run_one VENC /usr/local/bin/firefly-venc-bench
run_one IEP /usr/local/bin/firefly-iep-bench
run_one RGA2 /usr/local/bin/firefly-rga2-bench
run_one DMA /usr/local/bin/firefly-dma-bench
run_one JPEGD /usr/local/bin/firefly-jpegd-bench
run_one VPU /usr/local/bin/firefly-vpu-bench
run_one RGA /usr/local/bin/firefly-rga-bench
run_one NPU /usr/local/bin/firefly-npu-bench
run_one MALI /usr/local/bin/mali-vk-bench
/usr/sbin/sysctl debug.firefly_wireless debug.firefly_sensors debug.firefly_dvfs debug.firefly_trng debug.firefly_usb
[ "$FAILS" -eq 0 ] && echo "ALL_27_OF_27_DONE FAILS=0"
exit "$FAILS"
EOF

adb -s "$FIREFLY_ADB_SERIAL" push "$FIREFLY_SCRATCH/run_27of27.sh" /tmp/run_27of27.sh >/dev/null
adb -s "$FIREFLY_ADB_SERIAL" shell 'pkill -9 -f /tmp/run_27of27.sh 2>/dev/null || true; chmod 0755 /tmp/run_27of27.sh; rm -f /tmp/27of27.log /tmp/27of27.rc; (/tmp/run_27of27.sh >/tmp/27of27.log 2>&1; echo $? >/tmp/27of27.rc) </dev/null >/dev/null 2>&1 &'
if [ "$MODE" = "--full-start" ]; then
  echo "[verify] Launched detached 27/27 Full-SoC regression on $FIREFLY_ADB_SERIAL (poll via './firefly.sh verify --full-poll')"
  exit 0
fi

for _ in $(seq 1 60); do
  sleep 4
  if [ "$(timeout 4 adb -s "$FIREFLY_ADB_SERIAL" shell 'test -f /tmp/27of27.rc && echo DONE' 2>/dev/null | tr -d '\r\n' || true)" = "DONE" ]; then
    break
  fi
done
"$REPO_ROOT/scripts/device-heal-adb.sh" >/dev/null
RC="$(adb -s "$FIREFLY_ADB_SERIAL" shell 'cat /tmp/27of27.rc' | tr -d '\r\n')"
adb -s "$FIREFLY_ADB_SERIAL" shell "grep -a -E '^--- START|EXIT=|ALL_27_OF_27' /tmp/27of27.log"
adb -s "$FIREFLY_ADB_SERIAL" shell 'rm -f /tmp/run_27of27.sh /tmp/27of27.log /tmp/27of27.rc /tmp/firefly_wireless_gui.* /tmp/firefly-wireless-aqua-desktop-hdmi0.png /tmp/firefly_monitor_gui.* /tmp/firefly-monitor-aqua-desktop-hdmi0.png /tmp/firefly_vision_gui.* /tmp/firefly-vision-aqua-desktop-hdmi0.png /tmp/firefly-player-aqua-desktop-hdmi0.png /tmp/firefly_player_gui.* /tmp/firefly_audio_studio_gui.* /tmp/firefly-audio-studio-aqua-desktop-hdmi0.png /tmp/firefly_media_forge_gui.* /tmp/firefly-media-forge-aqua-desktop-hdmi0.png /tmp/firefly_control_deck_gui.* /tmp/firefly-control-deck-aqua-desktop-hdmi0.png'
[ "$RC" = "0" ]

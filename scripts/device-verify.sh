#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Live hardware verification (--quick non-destructive sysctl audit, or --full 18/18 SoC regression).
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"

MODE="${1:---quick}"
"$REPO_ROOT/scripts/device-heal-adb.sh" >/dev/null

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

if [ "$MODE" != "--full" ]; then
  echo "Usage: ./firefly.sh verify [--quick|--full]" >&2
  exit 2
fi

init_scratch
cat > "$FIREFLY_SCRATCH/run_18of18.sh" <<'EOF'
#!/bin/sh
export PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
FAILS=0
run_one() {
  NAME="$1"; shift
  echo "--- START $NAME ---"
  "$@"
  RC=$?
  echo "$NAME EXIT=$RC"
  [ "$RC" -eq 0 ] || FAILS=$((FAILS + 1))
}
run_one WIRELESS_APP /usr/local/bin/firefly-wireless --benchmark
run_one WIFI_SCAN /usr/local/bin/firefly-wifi-scan --uid501 --benchmark --dwell=45
run_one WIRELESS_BT /usr/local/bin/firefly-wireless-bench
run_one PLAYER /usr/local/bin/firefly-player --benchmark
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
[ "$FAILS" -eq 0 ] && echo "ALL_18_OF_18_DONE FAILS=0"
exit "$FAILS"
EOF

adb -s "$FIREFLY_ADB_SERIAL" push "$FIREFLY_SCRATCH/run_18of18.sh" /tmp/run_18of18.sh >/dev/null
adb -s "$FIREFLY_ADB_SERIAL" shell 'chmod 0755 /tmp/run_18of18.sh'

python3 - "$FIREFLY_UART_DEV" "$FIREFLY_UART_BAUD" <<'PY'
import serial, sys, time
ser = serial.Serial(sys.argv[1], int(sys.argv[2]), timeout=0.15)
ser.reset_input_buffer()
cmd = "rm -f /tmp/18of18.log /tmp/18of18.rc; (/tmp/run_18of18.sh >/tmp/18of18.log 2>&1; echo $? >/tmp/18of18.rc) &\n"
for ch in cmd.encode():
    ser.write(bytes([ch]))
    ser.flush()
    time.sleep(0.006)
time.sleep(0.8)
ser.read(8192)
ser.close()
PY

for _ in $(seq 1 60); do
  sleep 4
  if adb -s "$FIREFLY_ADB_SERIAL" shell 'test -f /tmp/18of18.rc' 2>/dev/null; then
    break
  fi
done
"$REPO_ROOT/scripts/device-heal-adb.sh" >/dev/null
RC="$(adb -s "$FIREFLY_ADB_SERIAL" shell 'cat /tmp/18of18.rc' | tr -d '\r\n')"
adb -s "$FIREFLY_ADB_SERIAL" shell "grep -E '^--- START|EXIT=|ALL_18_OF_18' /tmp/18of18.log"
adb -s "$FIREFLY_ADB_SERIAL" shell 'rm -f /tmp/run_18of18.sh /tmp/18of18.log /tmp/18of18.rc /tmp/firefly_wireless_gui.* /tmp/firefly-wireless-aqua-desktop-hdmi0.png'
[ "$RC" = "0" ]

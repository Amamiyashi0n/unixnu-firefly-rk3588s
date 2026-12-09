#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Zero-reboot, zero-manual-reset ADB soft-reconnect via UART2 firefly-shell + host USB fallback.
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"

python3 - "$FIREFLY_ADB_SERIAL" "$FIREFLY_UART_DEV" "$FIREFLY_UART_BAUD" <<'PY'
import fcntl, glob, os, serial, struct, subprocess, sys, time

adb_ser, uart_dev, baud = sys.argv[1], sys.argv[2], int(sys.argv[3])
try:
    r = subprocess.run(["adb", "-s", adb_ser, "shell", "echo ADB_OK"], capture_output=True, text=True, timeout=4)
    ok0 = (r.returncode == 0 and "ADB_OK" in r.stdout)
except subprocess.TimeoutExpired:
    ok0 = False
if ok0:
    print(f"[heal-adb] {adb_ser} already healthy and online.")
    raise SystemExit(0)

print("[heal-adb] Triggering board-side firefly-adbd soft-reconnect via UART2...", flush=True)
ser = serial.Serial(uart_dev, baud, timeout=0.15)
ser.reset_input_buffer()
for ch in b"\x03\n/usr/bin/killall -9 firefly-adbd 2>/dev/null || true\n":
    ser.write(bytes([ch]))
    ser.flush()
    time.sleep(0.006)
time.sleep(2.5)
ser.read(16384)
ser.close()

for _ in range(6):
    try:
        r = subprocess.run(["adb", "-s", adb_ser, "shell", "echo ADB_HEALED_OK"], capture_output=True, text=True, timeout=4)
        ok1 = (r.returncode == 0 and "ADB_HEALED_OK" in r.stdout)
    except subprocess.TimeoutExpired:
        ok1 = False
    if ok1:
        print(f"[heal-adb] {adb_ser} restored via UART2 soft-reconnect (0 reboots).")
        raise SystemExit(0)
    time.sleep(1.0)

# Fallback: host USB SETCONFIGURATION(0) -> sleep 3s -> SETCONFIGURATION(1)
subprocess.run(["adb", "kill-server"], check=False)
for d in glob.glob("/sys/bus/usb/devices/*"):
    vp, pp = os.path.join(d, "idVendor"), os.path.join(d, "idProduct")
    if os.path.isfile(vp) and os.path.isfile(pp):
        if open(vp).read().strip() == "2207" and open(pp).read().strip() == "0006":
            bus = int(open(os.path.join(d, "busnum")).read().strip())
            dev = int(open(os.path.join(d, "devnum")).read().strip())
            fd = os.open(f"/dev/bus/usb/{bus:03d}/{dev:03d}", os.O_RDWR)
            fcntl.ioctl(fd, 0x80045505, struct.pack("i", 0))
            os.close(fd)
            time.sleep(3.0)
            dev2 = int(open(os.path.join(d, "devnum")).read().strip())
            fd = os.open(f"/dev/bus/usb/{bus:03d}/{dev2:03d}", os.O_RDWR)
            fcntl.ioctl(fd, 0x80045505, struct.pack("i", 1))
            os.close(fd)
            break
time.sleep(2.0)
subprocess.run(["adb", "start-server"], check=True)
time.sleep(2.0)
subprocess.run(["adb", "-s", adb_ser, "shell", "echo ADB_USB_HEALED_OK"], check=True, timeout=10)
PY

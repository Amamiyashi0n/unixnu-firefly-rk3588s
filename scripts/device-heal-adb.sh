#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Zero-reboot, zero-manual-reset ADB soft-reconnect (.agent/workflows.md: NEVER call adb reconnect offline).
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"

python3 - "$FIREFLY_ADB_SERIAL" "$FIREFLY_UART_DEV" "$FIREFLY_UART_BAUD" <<'PY'
import fcntl, glob, os, serial, struct, subprocess, sys, time

adb_ser, uart_dev, baud = sys.argv[1], sys.argv[2], int(sys.argv[3])

def check_adb():
    try:
        r = subprocess.run(["adb", "-s", adb_ser, "shell", "echo ADB_OK"], capture_output=True, text=True, timeout=12)
        return r.returncode == 0 and "ADB_OK" in r.stdout
    except subprocess.TimeoutExpired:
        return False

def usb_reconfig():
    subprocess.run(["adb", "kill-server"], check=False, timeout=5)
    time.sleep(0.8)
    for d in glob.glob("/sys/bus/usb/devices/*"):
        vp, pp = os.path.join(d, "idVendor"), os.path.join(d, "idProduct")
        if os.path.isfile(vp) and os.path.isfile(pp):
            if open(vp).read().strip() == "2207" and open(pp).read().strip() == "0006":
                bus = int(open(os.path.join(d, "busnum")).read().strip())
                dev = int(open(os.path.join(d, "devnum")).read().strip())
                fd = os.open(f"/dev/bus/usb/{bus:03d}/{dev:03d}", os.O_RDWR)
                try:
                    fcntl.ioctl(fd, 0x80045505, struct.pack("i", 0))
                except OSError:
                    pass
                os.close(fd)
                time.sleep(2.5)
                dev2 = int(open(os.path.join(d, "devnum")).read().strip())
                fd = os.open(f"/dev/bus/usb/{bus:03d}/{dev2:03d}", os.O_RDWR)
                try:
                    fcntl.ioctl(fd, 0x80045505, struct.pack("i", 1))
                except OSError:
                    pass
                os.close(fd)
                break
    time.sleep(1.8)
    subprocess.run(["adb", "start-server"], check=True, timeout=5)

def uart_kick_adbd():
    ser = serial.Serial(uart_dev, baud, timeout=0.15)
    ser.reset_input_buffer()
    for ch in b"\x03\n/usr/bin/killall -9 firefly-adbd 2>/dev/null || true\n":
        ser.write(bytes([ch]))
        ser.flush()
        time.sleep(0.006)
    time.sleep(3.5)
    ser.read(16384)
    ser.close()

if check_adb():
    print(f"[heal-adb] {adb_ser} already healthy and online.")
    raise SystemExit(0)

print("[heal-adb] Stage 1: Non-destructive USB SETCONFIGURATION(0)->(1) + adb start-server...", flush=True)
usb_reconfig()
for _ in range(6):
    if check_adb():
        print(f"[heal-adb] {adb_ser} restored non-destructively via USB SETCONFIGURATION(0)->(1) (0 reboots).")
        raise SystemExit(0)
    time.sleep(1.0)

print("[heal-adb] Stage 2: UART firefly-adbd restart BEFORE USB SETCONFIGURATION(0)->(1)...", flush=True)
uart_kick_adbd()
usb_reconfig()
for _ in range(10):
    if check_adb():
        print(f"[heal-adb] {adb_ser} restored via UART kick + USB SETCONFIGURATION(0)->(1) (0 reboots).")
        raise SystemExit(0)
    time.sleep(1.0)

raise SystemExit("ERROR: Failed to heal ADB without reboot")
PY

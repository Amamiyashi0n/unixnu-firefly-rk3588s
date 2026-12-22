#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Zero-reboot, zero-manual-reset 1.0s single-step USB SETCONFIGURATION(0) ADB soft-reconnect.
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)/common.sh"

python3 - "$FIREFLY_ADB_SERIAL" <<'PY'
import fcntl, glob, os, struct, subprocess, sys, time

adb_ser = sys.argv[1]

def check_adb():
    try:
        r = subprocess.run(["adb", "-s", adb_ser, "shell", "echo ADB_OK"], capture_output=True, text=True, timeout=3)
        return r.returncode == 0 and "ADB_OK" in r.stdout
    except subprocess.TimeoutExpired:
        return False

def find_rk_usb():
    for d in glob.glob("/sys/bus/usb/devices/*"):
        try:
            vp, pp = os.path.join(d, "idVendor"), os.path.join(d, "idProduct")
            if os.path.isfile(vp) and os.path.isfile(pp):
                if open(vp).read().strip() == "2207" and open(pp).read().strip() == "0006":
                    bus = int(open(os.path.join(d, "busnum")).read().strip())
                    dev = int(open(os.path.join(d, "devnum")).read().strip())
                    cfg = open(os.path.join(d, "bConfigurationValue")).read().strip()
                    return bus, dev, cfg
        except OSError:
            continue
    return None

if check_adb():
    print(f"[heal-adb] {adb_ser} already healthy and online.")
    raise SystemExit(0)

# Stage 0: Clean host adb server re-handshake (zero USB disturbance)
subprocess.run(["adb", "kill-server"], check=False, timeout=5)
time.sleep(0.5)
subprocess.run(["adb", "start-server"], check=False, timeout=5)
time.sleep(1.5)
if check_adb():
    print(f"[heal-adb] {adb_ser} restored via clean host adb re-handshake (0 USB resets, 0 reboots).")
    raise SystemExit(0)

# Stage 1: Unbind composite interface + single-step SETCONFIGURATION(0) -> wait for DWC3 soft re-enumeration (do NOT write 1 back-to-back)
print("[heal-adb] Stage 1: Single-step USB SETCONFIGURATION(0) soft re-enumeration...", flush=True)
subprocess.run(["adb", "kill-server"], check=False, timeout=5)
time.sleep(0.5)
loc = find_rk_usb()
if loc is not None:
    bus, dev0, _ = loc
    try:
        fd = os.open(f"/dev/bus/usb/{bus:03d}/{dev0:03d}", os.O_RDWR)
        for ifno in range(4):
            try:
                fcntl.ioctl(fd, 0xc0105512, struct.pack("iiP", ifno, 0x5516, 0))
            except OSError:
                pass
        try:
            fcntl.ioctl(fd, 0x80045505, struct.pack("i", 0))
        except OSError:
            pass
        os.close(fd)
    except OSError:
        pass
    t0 = time.time()
    while time.time() - t0 < 4.0:
        cur = find_rk_usb()
        if cur is not None and cur[1] != dev0 and cur[2] == "1":
            break
        time.sleep(0.2)
    cur = find_rk_usb()
    if cur is not None and cur[2] != "1":
        try:
            fd2 = os.open(f"/dev/bus/usb/{cur[0]:03d}/{cur[1]:03d}", os.O_RDWR)
            try:
                fcntl.ioctl(fd2, 0x80045505, struct.pack("i", 1))
            finally:
                os.close(fd2)
        except OSError:
            pass
time.sleep(2.5)
subprocess.run(["adb", "start-server"], check=True, timeout=5)
for _ in range(3):
    if check_adb():
        print(f"[heal-adb] {adb_ser} restored non-destructively via single-step SETCONFIGURATION(0) (0 reboots).")
        raise SystemExit(0)
    time.sleep(1.0)

# Stage 2: Single-port USBDEVFS_RESET (0x5514) SE0 bus reset (0 reboots, 0 manual resets)
print("[heal-adb] Stage 2: Single-port USBDEVFS_RESET (0x5514) soft bus reset...", flush=True)
subprocess.run(["adb", "kill-server"], check=False, timeout=5)
time.sleep(0.5)
for d in glob.glob("/sys/bus/usb/devices/*"):
    try:
        vp, pp = os.path.join(d, "idVendor"), os.path.join(d, "idProduct")
        if os.path.isfile(vp) and os.path.isfile(pp) and open(vp).read().strip() == "2207" and open(pp).read().strip() == "0006":
            bus = int(open(os.path.join(d, "busnum")).read().strip())
            dev = int(open(os.path.join(d, "devnum")).read().strip())
            fd = os.open(f"/dev/bus/usb/{bus:03d}/{dev:03d}", os.O_RDWR)
            try:
                fcntl.ioctl(fd, 0x5514, 0)
            finally:
                os.close(fd)
            break
    except OSError:
        continue
time.sleep(3.5)
subprocess.run(["adb", "start-server"], check=True, timeout=5)
for _ in range(6):
    if check_adb():
        print(f"[heal-adb] {adb_ser} restored non-destructively via USBDEVFS_RESET (0 reboots).")
        raise SystemExit(0)
    time.sleep(1.0)

raise SystemExit("ERROR: Failed to heal ADB without reboot")
PY

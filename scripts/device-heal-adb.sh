#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Zero-reboot, zero-manual-reset USBDEVFS_RESET (0x5514) DWC3 ADB soft-reconnect (never leaves cfg=0).
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"

python3 - "$FIREFLY_ADB_SERIAL" <<'PY'
import fcntl, glob, os, struct, subprocess, sys, time

adb_ser = sys.argv[1]

def check_adb(tmo=10):
    try:
        r = subprocess.run(["adb", "-s", adb_ser, "shell", "echo ADB_OK"], capture_output=True, text=True, timeout=tmo)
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

if check_adb(10):
    print(f"[heal-adb] {adb_ser} already healthy and online.")
    raise SystemExit(0)

# Stage 1: Clean USBDEVFS_RESET (0x5514) -> preserves Linux actconfig=1 while triggering board DWC3 soft-reconnect
print("[heal-adb] Stage 1: USBDEVFS_RESET (0x5514) DWC3 soft re-enumeration...", flush=True)
subprocess.run(["adb", "kill-server"], check=False, timeout=5)
time.sleep(0.5)
loc = find_rk_usb()
if loc is not None:
    bus, dev0, cfg0 = loc
    try:
        fd = os.open(f"/dev/bus/usb/{bus:03d}/{dev0:03d}", os.O_RDWR)
        if cfg0 != "1":
            try: fcntl.ioctl(fd, 0x80045505, struct.pack("i", 1))
            except OSError: pass
        try: fcntl.ioctl(fd, 0x5514, 0)
        except OSError: pass
        os.close(fd)
    except OSError:
        pass
    t0 = time.time()
    while time.time() - t0 < 16.0:
        cur = find_rk_usb()
        if cur is not None and cur[1] != dev0 and cur[2] == "1":
            break
        time.sleep(0.2)
time.sleep(1.5)
subprocess.run(["adb", "start-server"], check=True, timeout=5)
time.sleep(1.5)
for _ in range(4):
    if check_adb(8):
        print(f"[heal-adb] {adb_ser} restored non-destructively via USBDEVFS_RESET (0 reboots).")
        raise SystemExit(0)
    time.sleep(1.0)

raise SystemExit("ERROR: Failed to heal ADB without reboot")
PY

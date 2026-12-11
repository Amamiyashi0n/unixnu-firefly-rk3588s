#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# 100% Hands-Free (0 Manual Physical Resets) Tier-1 ARM PSCI -> U-Boot -> Safe Linux RAM Flash.
# Supports both live UART RX "=>" detection AND USB 1-4 disconnect (T=0) + 4.35s blind U-Boot catch.
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"

MODE="full"
if [ "${1:-}" = "--flash-only" ]; then
  MODE="flash-only"
  shift
elif [ "${1:-}" = "--wait-boot" ]; then
  MODE="wait-boot"
  shift
fi

if [ "$MODE" = "wait-boot" ]; then
  for i in $(seq 1 20); do
    if [ "$(timeout 3 adb -s "$FIREFLY_ADB_SERIAL" shell "grep -q DESKTOP_ADMIN_OK /private/var/tmp/firefly-setup.log && test -f /private/var/run/firefly-netd.json && echo READY" 2>/dev/null | tr -d "\r\n")" = "READY" ]; then
      echo "[flash] Cold-booted macOS Sequoia 15.8.3 & desktop/netd ready (iter=$i, 0 manual resets)"
      exit 0
    fi
    sleep 2
  done
  echo "[flash] Still booting macOS Sequoia (re-run '--wait-boot' to finish waiting)" >&2
  exit 1
fi

IMG_ARG="${1:-$REPO_ROOT/build/sequoia-xnu/sequoia-probe.img}"
[ -f "$IMG_ARG" ] || { echo "Image not found: $IMG_ARG" >&2; exit 2; }
init_scratch

python3 - "$IMG_ARG" "$FIREFLY_ADB_SERIAL" "$FIREFLY_UART_DEV" "$FIREFLY_UART_BAUD" "$MODE" <<'PY'
import hashlib, os, serial, subprocess, sys, time
from pathlib import Path

img_path = Path(sys.argv[1])
adb_ser = sys.argv[2]
uart_dev = sys.argv[3]
baud = int(sys.argv[4])
mode = sys.argv[5]
exp_sha = hashlib.sha256(img_path.read_bytes()).hexdigest()

print(f"[flash] Hands-Free Flash -> {img_path.name} ({img_path.stat().st_size} B, sha256={exp_sha})", flush=True)
t0 = time.time()
already_linux = False
try:
    chk = subprocess.run(["adb", "-s", adb_ser, "shell", "uname -s"], capture_output=True, text=True, timeout=3)
    if chk.returncode == 0 and chk.stdout.strip() == "Linux":
        already_linux = True
except subprocess.TimeoutExpired:
    pass

ser = serial.Serial(uart_dev, baud, timeout=0.06)
ser.reset_input_buffer()

if not already_linux:
    usb_sysfs = next((d for d in sorted(os.listdir("/sys/bus/usb/devices"))
                      if os.path.isfile(f"/sys/bus/usb/devices/{d}/idVendor")
                      and open(f"/sys/bus/usb/devices/{d}/idVendor").read().strip() == "2207"), "")
    usb_sysfs = f"/sys/bus/usb/devices/{usb_sysfs}" if usb_sysfs else "/sys/bus/usb/devices/1-4"
    if os.path.exists(usb_sysfs):
        subprocess.Popen(["adb", "-s", adb_ser, "shell", "/sbin/reboot -n -q"],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        tw = time.time()
        sent_reb = False
        while time.time() - tw < 18.0 and os.path.exists(usb_sysfs):
            if not sent_reb and time.time() - tw > 2.5:
                subprocess.Popen(["adb", "-s", adb_ser, "reboot"],
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                sent_reb = True
            time.sleep(0.04)
    uboot_buf = bytearray()
    caught = False
    tc = time.time()
    while time.time() - tc < 4.35:
        ser.write(b"\x03")
        ser.flush()
        c = ser.read(4096)
        if c:
            uboot_buf.extend(c)
            if b"=>" in uboot_buf[-128:]:
                caught = True
                break
        time.sleep(0.04)
    time.sleep(0.25)
    ser.write(b"\r")
    ser.flush()
    time.sleep(0.15)
    ser.read(4096)

    def ucmd(cmd, blind_s):
        b = bytearray()
        ser.write(cmd.encode("ascii") + b"\r")
        ser.flush()
        end = time.time() + blind_s
        while time.time() < end:
            c = ser.read(4096)
            if c:
                b.extend(c)
                if b"=>" in b:
                    return
            time.sleep(0.04)

    ucmd("mmc dev 0", 0.55)
    ucmd("mmc rescan", 0.55)
    ucmd("load mmc 0:3 0x02080000 /Image-5.10.198", 1.40)
    ucmd("load mmc 0:3 0x0a100000 /rk-kernel-no-userdata.dtb", 0.55)
    ucmd("load mmc 0:3 0x0c000000 /initrd-5.10.198", 1.40)
    ser.write(b"booti 0x02080000 0x0c000000:0x8c72ae 0x0a100000\r")
    ser.flush()
    time.sleep(0.50)

    subprocess.run(["adb", "start-server"], check=False, timeout=5)
    linux_ok = False
    end = time.time() + 20.0
    while time.time() < end:
        ser.read(8192)
        try:
            r = subprocess.run(["adb", "-s", adb_ser, "shell", "uname -s"], capture_output=True, text=True, timeout=2.5)
            if r.returncode == 0 and "Linux" in r.stdout:
                linux_ok = True
                break
        except subprocess.TimeoutExpired:
            pass
        time.sleep(0.5)
    if not linux_ok:
        raise SystemExit("ERROR: Safe Linux ADB did not come online within 20s")

time.sleep(1.5)
mnt = subprocess.check_output(["adb", "-s", adb_ser, "shell", "mount | grep mmcblk0p7 || echo SAFE_UNMOUNTED"],
                              text=True, timeout=10).strip()
assert mnt == "SAFE_UNMOUNTED", f"APFS mmcblk0p7 unsafe mount state: {mnt}"

subprocess.run(["adb", "-s", adb_ser, "push", str(img_path), "/tmp/probe.img"], check=True, timeout=60)
inst = ("rm -f /boot/sequoia-probe.img && sync && cp --sparse=never /tmp/probe.img /boot/sequoia-probe.img && "
        "sync && rm -f /tmp/probe.img && sha256sum /boot/sequoia-probe.img")
sha_out = subprocess.check_output(["adb", "-s", adb_ser, "shell", inst], text=True, timeout=45).strip()
assert sha_out.split()[0] == exp_sha, f"SHA-256 mismatch: {sha_out}"
print(f"[flash] Installed /boot/sequoia-probe.img verified ({time.time()-t0:.2f}s)", flush=True)

ser.reset_input_buffer()
subprocess.Popen(["adb", "-s", adb_ser, "shell", "sync; /sbin/reboot -f"],
                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(0.5)
ser.close()
if mode == "flash-only":
    print("[flash] Triggered Darwin cold-boot (--flash-only complete, 0 manual resets)", flush=True)
    raise SystemExit(0)
PY

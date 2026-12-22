#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# 100% Hands-Free (0 Manual Physical Resets) Tier-1 ARM PSCI -> U-Boot -> Safe Linux RAM Flash.
# Supports both live UART RX "=>" detection AND USB 1-4 disconnect (T=0) + 4.35s blind U-Boot catch.
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)/common.sh"

MODE="full"
if [ "${1:-}" = "--flash-only" ]; then
  MODE="flash-only"
  shift
elif [ "${1:-}" = "--wait-boot" ]; then
  MODE="wait-boot"
  shift
elif [ "${1:-}" = "--await-reset" ]; then
  MODE="await-reset"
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
if mode != "await-reset":
    try:
        chk = subprocess.run(["adb", "-s", adb_ser, "shell", "uname -s"], capture_output=True, text=True, timeout=3)
        if chk.returncode == 0 and chk.stdout.strip() == "Linux":
            already_linux = True
    except subprocess.TimeoutExpired:
        pass

ser = serial.Serial(port=None, baudrate=baud, timeout=0.04, write_timeout=2)
ser.dtr = False
ser.rts = False
ser.port = uart_dev
ser.open()
ser.reset_input_buffer()

if not already_linux:
    usb_sysfs = next((d for d in sorted(os.listdir("/sys/bus/usb/devices"))
                      if os.path.isfile(f"/sys/bus/usb/devices/{d}/idVendor")
                      and open(f"/sys/bus/usb/devices/{d}/idVendor").read().strip() == "2207"), "")
    usb_sysfs = f"/sys/bus/usb/devices/{usb_sysfs}" if usb_sysfs else "/sys/bus/usb/devices/1-4"
    if mode != "await-reset":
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
    else:
        import fcntl, glob, struct
        subprocess.run(["adb", "kill-server"], check=False, timeout=5)
        def find_2207():
            for d in glob.glob("/sys/bus/usb/devices/*"):
                vp = os.path.join(d, "idVendor")
                if os.path.isfile(vp):
                    try:
                        if open(vp).read().strip() == "2207": return d
                    except OSError: pass
            return None
        tw = time.time()
        saw_2207 = False
        absent_since = None
        uboot_buf = bytearray()
        caught = False
        last_clamp = 0.0
        print("[flash] Clamping USB 2207:0006 cfg=0 & awaiting WDT hardware reset (T=0)...", flush=True)
        while time.time() - tw < 240.0:
            cur_d = find_2207()
            now = time.time()
            if cur_d is not None:
                saw_2207 = True
                absent_since = None
                uboot_buf.clear()
                if now - last_clamp >= 0.4:
                    last_clamp = now
                    try:
                        cfg_now = open(f"{cur_d}/bConfigurationValue").read().strip()
                        if cfg_now not in ("", "0"):
                            bus = int(open(f"{cur_d}/busnum").read().strip())
                            dev = int(open(f"{cur_d}/devnum").read().strip())
                            fd = os.open(f"/dev/bus/usb/{bus:03d}/{dev:03d}", os.O_RDWR)
                            for ifno in range(4):
                                try: fcntl.ioctl(fd, 0xc0105512, struct.pack("iiP", ifno, 0x5516, 0))
                                except OSError: pass
                            try: fcntl.ioctl(fd, 0x80045505, struct.pack("i", 0))
                            finally: os.close(fd)
                    except OSError:
                        pass
                time.sleep(0.05)
            else:
                if absent_since is None:
                    absent_since = now
                    print(f"[flash] USB disconnect candidate (T=0) at +{now-tw:.2f}s; sending Ctrl+C...", flush=True)
                ser.write(b"\x03")
                ser.flush()
                c = ser.read(4096)
                if c:
                    uboot_buf.extend(c)
                    if b"=>" in uboot_buf[-128:]:
                        caught = True
                        break
                if saw_2207 and now - absent_since >= 4.35:
                    print(f"[flash] Confirmed WDT reset (4.35s blind U-Boot window complete at +{now-tw:.2f}s)!", flush=True)
                    caught = True
                    break
                time.sleep(0.04)
        if not caught:
            ser.close()
            raise SystemExit("ERROR: --await-reset timed out waiting for WDT reset")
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
    end = time.time() + 28.0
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
        raise SystemExit("ERROR: Safe Linux ADB did not come online within 28s")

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
subprocess.Popen(["adb", "-s", adb_ser, "shell",
                  "sync; nohup sh -c 'exec 3>/dev/watchdog; printf x >&3; sleep 120' >/dev/null 2>&1 & "
                  "sleep 0.2; echo 1 >/proc/sys/kernel/sysrq; echo s >/proc/sysrq-trigger; echo u >/proc/sysrq-trigger; echo b >/proc/sysrq-trigger"],
                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(1.0)
ser.close()
if mode in ("flash-only", "await-reset"):
    subprocess.run(["notify-send", f"Firefly {img_path.stem}", f"Flashed {img_path.name} & triggered macOS Sequoia 15.8.3 cold-boot"], check=False)
    print(f"[flash] Triggered Darwin cold-boot (--{mode} complete, 0 additional resets)", flush=True)
    raise SystemExit(0)
PY

#!/usr/bin/env python3
"""rescue-to-linux.py <secs>: 40ms high-cadence CTRL+C U-Boot catcher -> Safe-Linux (/rk-kernel-no-userdata.dtb) RAM boot."""
import serial, sys, time

secs = int(sys.argv[1]) if len(sys.argv) > 1 else 600
end = time.time() + secs
p = serial.Serial(port=None, baudrate=1500000, timeout=0.04, write_timeout=2)
p.dtr = False
p.rts = False
p.port = "/dev/ttyUSB0"
p.open()
p.reset_input_buffer()

tail = bytearray()
caught = False
while time.time() < end:
    p.write(b"\x03")
    p.flush()
    d = p.read(4096)
    if d:
        sys.stdout.buffer.write(d)
        sys.stdout.buffer.flush()
        tail.extend(d)
        if len(tail) > 512:
            del tail[:-512]
        if b"=>" in tail[-128:]:
            caught = True
            print("\n[U-BOOT SHELL CAUGHT]", file=sys.stderr, flush=True)
            break
    time.sleep(0.04)

if not caught:
    p.close()
    sys.exit(1)

time.sleep(0.25)
p.write(b"\r")
p.flush()
time.sleep(0.15)
p.read(4096)

def ucmd(cmd, wait_s):
    b = bytearray()
    p.write(cmd.encode("ascii") + b"\r")
    p.flush()
    t1 = time.time() + wait_s
    while time.time() < t1:
        c = p.read(4096)
        if c:
            sys.stdout.buffer.write(c)
            sys.stdout.buffer.flush()
            b.extend(c)
            if b"=>" in b:
                return
        time.sleep(0.03)

ucmd("mmc dev 0", 1.0)
ucmd("mmc rescan", 1.0)
ucmd("load mmc 0:3 0x02080000 /Image-5.10.198", 4.0)
ucmd("load mmc 0:3 0x0a100000 /rk-kernel-no-userdata.dtb", 1.2)
ucmd("load mmc 0:3 0x0c000000 /initrd-5.10.198", 4.0)
p.write(b"booti 0x02080000 0x0c000000:0x8c72ae 0x0a100000\r")
p.flush()
print("\n[Safe-Linux boot command sent (/rk-kernel-no-userdata.dtb)]", file=sys.stderr, flush=True)
t_boot = time.time() + 20.0
while time.time() < t_boot:
    c = p.read(4096)
    if c:
        sys.stdout.buffer.write(c)
        sys.stdout.buffer.flush()
p.close()

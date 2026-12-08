#!/usr/bin/env python3
import sys
"""rescue-to-linux.py <秒>：持续 CTRL+C 拦截 U-Boot，进 shell 后引导 Linux。
启动后立即开始发 CTRL+C（在板子每次重启时都能赶上窗口），等 '=>' 后自动加载引导。"""
import serial, time
SECS = int(sys.argv[1])
end = time.time() + SECS
p = serial.Serial('/dev/ttyUSB0', 1500000, timeout=0.3)
p.reset_input_buffer()
inshell = False
while time.time() < end:
    d = p.read(4096)
    if d:
        import sys; sys.stdout.buffer.write(d); sys.stdout.buffer.flush()
    if not inshell:
        p.write(b'\x03'); p.flush()
        time.sleep(0.5)
    if b'=> ' in d[-100:] or b'=>\x00' in d[-50:]:
        inshell = True
        print('\n[U-BOOT SHELL CAUGHT]', file=sys.stderr)
        break
if not inshell: sys.exit(1)
# 引导 Linux：逐条发命令
CMDS = [
    ('mmc dev 0', 3),
    ('mmc rescan', 3),
    ('load mmc 0:3 0x02080000 /Image-5.10.198', 15),
    ('load mmc 0:3 0x0a100000 /rk-kernel-no-userdata.dtb', 5),
    ('load mmc 0:3 0x0c000000 /initrd-5.10.198', 15),
    ('booti 0x02080000 0x0c000000:0x8c72ae 0x0a100000', 3),
]
for cmd, wait in CMDS:
    p.write(cmd.encode() + b'\r'); p.flush()
    time.sleep(wait)
print('\n[Linux boot commands sent]', file=sys.stderr)
# 等待 Linux 完全启动
time.sleep(120)

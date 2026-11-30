#!/usr/bin/env python3
"""uboot-run.py <总秒> <命令1> [命令2...]
重启前的唤醒写交给调用方；本脚本从当前位置开始：轮询串口流，见到 '=>'
提示符后逐条发命令（每条等 '=> ' 回来），总窗口 SECS 秒，日志出 stdout。"""
import serial, sys, time, re
SECS = int(sys.argv[1]); CMDS = sys.argv[2:]
end = time.time() + SECS
buf = bytearray()
out = bytearray()
p = serial.Serial('/dev/ttyUSB0', 1500000, timeout=0.2)
p.reset_input_buffer()
p.write(b'\x03'); p.flush(); time.sleep(0.3); p.write(b'\x03'); p.flush()
def pump(dur):
    stop = time.time() + dur
    while time.time() < stop:
        d = p.read(4096)
        if d:
            buf.extend(d); out.extend(d)
            sys.stdout.buffer.write(d); sys.stdout.buffer.flush()
def wait_for(pat, dur, n=1):
    seen = out.count(pat.encode())
    stop = time.time() + dur
    while time.time() < stop:
        pump(0.5)
        if out.count(pat.encode()) >= seen + n:
            return True
    return False
# 等待 shell 提示符（首轮可能已经在）
if not re.search(rb'=>\s*$', bytes(out[-200:])):
    wait_for('=>', 30)
time.sleep(0.5)
for cmd in CMDS:
    p.reset_input_buffer(); buf.clear()
    p.write(cmd.encode() + b'\r'); p.flush()
    # 等待回显结束 => 提示符
    for _ in range(40):
        pump(0.5)
        if buf.count(b'=> ') >= 1: break
    time.sleep(0.3)
pump(max(3, end - time.time()))

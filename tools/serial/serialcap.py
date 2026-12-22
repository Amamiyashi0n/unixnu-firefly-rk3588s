#!/usr/bin/env python3
"""可靠串口探测：重试打开、DTR/RTS 不动、收发兼可。用法: serialcap.py <秒> [要发送的字符串(\\xHH 转义)]"""
import sys, time
import serial
secs = int(sys.argv[1]); send = sys.argv[2].encode().decode('unicode_escape').encode('latin1') if len(sys.argv) > 2 else b''
port = None
for _ in range(10):
    try:
        port = serial.Serial('/dev/ttyUSB0', 1500000, timeout=0.2,
                             bytesize=8, parity='N', stopbits=1,
                             dsrdtr=False, rtscts=False, xonxoff=False)
        break
    except Exception as e:
        print('open retry:', e, file=sys.stderr); time.sleep(0.5)
if not port: sys.exit(2)
try:
    port.reset_input_buffer()
    if send:
        time.sleep(0.5)
        port.write(send); port.flush()
    end = time.time() + secs
    n = 0
    while time.time() < end:
        data = port.read(4096)
        if data:
            n += len(data)
            sys.stdout.buffer.write(data); sys.stdout.buffer.flush()
finally:
    port.close()

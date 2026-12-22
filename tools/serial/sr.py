#!/usr/bin/env python3
"""sr.py <秒> [发送串\\xHH]：可靠串口记录器。EOF/异常持续即重开设备（重枚举自愈）。"""
import serial, sys, time
secs = int(sys.argv[1])
send = sys.argv[2].encode().decode('unicode_escape').encode('latin1') if len(sys.argv) > 2 else b''
end = time.time() + secs
sent = False
while time.time() < end:
    try:
        p = serial.Serial('/dev/ttyUSB0', 1500000, timeout=0.2,
                          bytesize=serial.EIGHTBITS, parity=serial.PARITY_NONE, stopbits=1)
        p.reset_input_buffer()
        if send and not sent:
            time.sleep(0.5); p.write(send); p.flush(); sent = True
        empty_since = None
        while time.time() < end:
            d = p.read(4096)
            if d:
                empty_since = None
                sys.stdout.buffer.write(d); sys.stdout.buffer.flush()
            else:
                if empty_since is None: empty_since = time.time()
                elif time.time() - empty_since > 2.0:
                    raise IOError('stale EOF')
        p.close(); break
    except Exception:
        try: p.close()
        except Exception: pass
        time.sleep(0.3)

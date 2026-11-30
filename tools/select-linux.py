#!/usr/bin/env python3
"""select-linux.py <秒>：监视串口，见到 extlinux 选择提示自动发 '2' 选 Linux。
处理 U-Boot 提示符与 extlinux 两种形态；全程输出串口日志。"""
import serial, sys, time
SECS = int(sys.argv[1])
end = time.time() + SECS
sent = False
while time.time() < end:
    try:
        p = serial.Serial('/dev/ttyUSB0', 1500000, timeout=0.3)
        p.reset_input_buffer()
        empty = None
        while time.time() < end:
            d = p.read(4096)
            if d:
                empty = None
                sys.stdout.buffer.write(d); sys.stdout.buffer.flush()
                tail = bytes(d[-400:])
                if (not sent and (b'Enter choice' in tail or b'boot:' in tail
                                  or b'1:' in tail or b'2:' in tail)):
                    p.write(b'2\r'); p.flush()
                    sent = True
                    sys.stderr.write('[已发送选择 2]\n')
            else:
                if empty is None: empty = time.time()
                elif time.time() - empty > 2: raise IOError('EOF')
    except Exception:
        try: p.close()
        except Exception: pass
        time.sleep(0.4)

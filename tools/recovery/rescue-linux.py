#!/usr/bin/env python3
import serial, time
end = time.time() + 600
p = serial.Serial('/dev/ttyUSB0', 1500000, timeout=0.3)
p.reset_input_buffer()
inshell = False
while time.time() < end:
    d = p.read(4096)
    if d:
        import sys; sys.stdout.buffer.write(d); sys.stdout.buffer.flush()
    if not inshell:
        p.write(b'\x03'); p.flush()
        time.sleep(0.8)
    if b'=> ' in d[-50:]:
        inshell = True
        for cmd in ['mmc dev 0', 'mmc rescan',
                    'load mmc 0:3 0x02080000 /Image-5.10.198',
                    'load mmc 0:3 0x0a100000 /rk-kernel-no-userdata.dtb',
                    'load mmc 0:3 0x0c000000 /initrd-5.10.198',
                    'booti 0x02080000 0x0c000000:0x8c72ae 0x0a100000']:
            p.write(cmd.encode() + b'\r'); p.flush()
            time.sleep(5)
        print('\n[BOOTED]', file=sys.stderr)
        break

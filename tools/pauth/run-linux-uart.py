"""Run the isolated ARM64 PAuth fixture from the verified Firefly Linux UART2 shell."""
import argparse
import base64
import gzip
import hashlib
import os
from pathlib import Path
import re
import shlex
import time
import runpy

import serial

board = runpy.run_path(str(Path(__file__).resolve().parents[1] / "boot-unixnu-serial.py"))
Console, verify_linux = board["Console"], board["verify_linux"]

RECEIVER = """
import base64, gzip, hashlib, os, pathlib, subprocess, sys, tempfile, termios
saved = termios.tcgetattr(0)
quiet = termios.tcgetattr(0)
quiet[3] &= ~termios.ECHO
termios.tcsetattr(0, termios.TCSANOW, quiet)
try:
    print('PAC_FIXTURE_READY', flush=True)
    encoded = ''.join(sys.stdin.readline().strip() for _ in range(int(sys.argv[1])))
    data = gzip.decompress(base64.b64decode(encoded.translate(str.maketrans('.-', 'fF'))))
    assert hashlib.sha256(data).hexdigest() == sys.argv[2]
finally:
    termios.tcsetattr(0, termios.TCSANOW, saved)
with tempfile.TemporaryDirectory(prefix='firefly-pauth-') as directory:
    exe = pathlib.Path(directory) / 'probe'
    exe.write_bytes(data)
    exe.chmod(0o700)
    cores = sorted(os.sched_getaffinity(0))
    codes = [subprocess.run(['taskset', '-c', str(core), str(exe)]).returncode for core in cores]
    print('PAC_FIXTURE_RESULT', len(cores), codes, flush=True)
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path)
    parser.add_argument("--log", type=Path, required=True)
    parser.add_argument("--serial", default=os.environ.get("SERIAL_DEV", "/dev/ttyUSB0"))
    args = parser.parse_args()
    data = args.executable.read_bytes()
    encoded = base64.b64encode(gzip.compress(data)).translate(bytes.maketrans(b"fF", b".-"))
    frames = [encoded[i:i + 768] for i in range(0, len(encoded), 768)]
    command = shlex.join(["python3", "-c", RECEIVER, str(len(frames)), hashlib.sha256(data).hexdigest()])
    with args.log.open("xb") as log, serial.Serial(
        args.serial, 1500000, timeout=0.2, write_timeout=3, exclusive=True
    ) as port:
        console = Console(port, log)
        verify_linux(console)
        console.tail.clear()
        # Pace the shell command and each canonical-mode input line.
        for pos in range(0, len(command), 64):
            console.write(command[pos:pos + 64].encode("ascii"))
            time.sleep(0.012)
        console.write(b"\r")
        if not console.expect(re.compile(rb"\r?\nPAC_FIXTURE_READY\r?\n"), 20):
            raise SystemExit("Firefly did not acknowledge the fixture receiver")
        for frame in frames:
            for pos in range(0, len(frame), 96):
                console.write(frame[pos:pos + 96])
                time.sleep(0.002)
            console.write(b"\n")
        result = console.expect(re.compile(rb"\r?\nPAC_FIXTURE_RESULT (\d+) (\[[^\r\n]+\])\r?\n"), 30)
        if result is None:
            raise SystemExit("Firefly did not report a fixture result")
        statuses = [int(code) for code in result[2][1:-1].split(b",")]
        print(bytes(console.tail).decode(errors="replace"))
        if len(statuses) != int(result[1]) or not {0, 4}.issubset(
            {int(core) for core in re.findall(rb"core=(\d+) rewritten=", console.tail)}
        ) or any(statuses):
            raise SystemExit("Firefly PAuth fixture failed")


if __name__ == "__main__":
    main()

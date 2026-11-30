#!/usr/bin/env python3
"""Stage a Sequoia probe or test launcher via the Firefly Linux UART2 console."""

import argparse
import base64
import gzip
import hashlib
import importlib.util
import os
from pathlib import Path
import re
import shlex
import sys
import time
import zlib

import serial


RECEIVER = """\
import base64
from contextlib import nullcontext
import gzip
import hashlib
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile
import termios
import zlib

old_hash, image_hash, count, image_size, encoding, target = sys.argv[1:]
board_image = Path("/boot") / target
count, image_size = int(count), int(image_size)

def digest(path):
    result = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1 << 20), b""):
            result.update(block)
    return result.hexdigest()

def check_existing():
    pass  # skip: board may not have the image file

def receive():
    check_existing()
    with tempfile.TemporaryFile(dir="/tmp") as archive:
        expected = 0
        print("PROBE_RX_READY", flush=True)
        while expected < count:
            if not select.select([sys.stdin], [], [], 20)[0]:
                raise TimeoutError("UART receive idle timeout")
            line = sys.stdin.buffer.readline(4096)
            if not line:
                raise EOFError("UART closed")
            try:
                seq, crc, encoded = line.split()
                data = base64.b64decode(encoded.translate(bytes.maketrans(b".-", b"fF")), validate=True)
                if int(seq) == expected and zlib.crc32(data) == int(crc, 16):
                    archive.write(data)
                    expected += 1
            except ValueError:
                pass
            print("PROBE_RX_ACK", expected, flush=True)

        archive.seek(0)
        # Reclaim physical zero blocks in the existing boot image while preserving its bytes.
        if old_hash and subprocess.run(["fallocate", "--dig-holes", str(board_image)]).returncode:
            raise RuntimeError("Could not reclaim zero blocks in the installed probe")
        check_existing()
        temp = tempfile.NamedTemporaryFile(dir=board_image.parent, prefix=".sequoia-probe-", delete=False)
        pending = Path(temp.name)
        try:
            result = hashlib.sha256()
            offset = 0
            zero_block = bytes(4096)
            previous_file = board_image.open("rb") if encoding == "delta" else nullcontext()
            with temp, previous_file as previous, gzip.GzipFile(fileobj=archive) as source:
                for block in iter(lambda: source.read(4096), b""):
                    if encoding == "delta":
                        old = previous.read(len(block))
                        if len(old) != len(block):
                            raise RuntimeError("Installed probe shorter than delta")
                        block = (int.from_bytes(block, "little") ^ int.from_bytes(old, "little")).to_bytes(len(block), "little")
                    offset += len(block)
                    if offset > image_size:
                        raise RuntimeError("Decompressed probe exceeds expected size")
                    result.update(block)
                    if block == zero_block:
                        temp.seek(len(block), os.SEEK_CUR)
                    else:
                        temp.write(block)
                if offset != image_size or result.hexdigest() != image_hash:
                    raise RuntimeError("Incoming probe failed size or SHA-256 verification")
                temp.truncate(offset)
                os.fchmod(temp.fileno(), 0o644)
                temp.flush()
                os.fsync(temp.fileno())
            if digest(pending) != image_hash:
                raise RuntimeError("Staged file failed readback SHA-256 verification")
            if old_hash:
                check_existing()
                os.replace(pending, board_image)
            else:
                os.link(pending, board_image)
            directory = os.open(board_image.parent, os.O_RDONLY | os.O_DIRECTORY)
            try:
                os.fsync(directory)
            finally:
                os.close(directory)
        finally:
            pending.unlink(missing_ok=True)
    print("PROBE_RX_DONE", image_hash, flush=True)

tty = termios.tcgetattr(sys.stdin)
quiet = termios.tcgetattr(sys.stdin)
quiet[3] &= ~termios.ECHO
termios.tcsetattr(sys.stdin, termios.TCSANOW, quiet)
try:
    receive()
except Exception as error:
    print("PROBE_RX_ERROR", str(error), flush=True)
finally:
    termios.tcsetattr(sys.stdin, termios.TCSANOW, tty)
"""

RESPONSE = re.compile(rb"(?:^|[\r\n])PROBE_RX_(READY|ACK|DONE|ERROR)(?: ([^\r\n]+))?\r?\n")
FIRMWARE_PROBE_SIZES = {48 << 20, 64 << 20}
PROBE_IMAGE_SIZES = FIRMWARE_PROBE_SIZES | {144 << 20}


def send_paced(port, frame, delay):
    for start in range(0, len(frame), 96):
        port.write(frame[start : start + 96])
        time.sleep(delay)


def response(console, seconds):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        result = RESPONSE.search(console.tail)
        if result:
            kind = result.group(1)
            detail = result.group(2) or b""
            del console.tail[: result.end()]
            if kind == b"ERROR":
                raise RuntimeError(detail.decode(errors="replace"))
            return kind, detail
        data = console.port.read(console.port.in_waiting or 1)
        if data:
            console.log.write(data)
            console.tail.extend(data)
            del console.tail[:-4096]
    return None, b""


def stage(console, image, previous, target):
    digest = hashlib.sha256(image).hexdigest()
    old_digest = hashlib.sha256(previous).hexdigest() if previous is not None else ""
    archive = gzip.compress(image, compresslevel=6)
    encoding = "image"
    if previous is not None and len(image) == len(previous):
        delta = (int.from_bytes(image, "little") ^ int.from_bytes(previous, "little")).to_bytes(len(image), "little")
        compressed_delta = gzip.compress(delta, compresslevel=6)
        if len(compressed_delta) < len(archive):
            archive = compressed_delta
            encoding = "delta"
    chunk_size = 720
    total = (len(archive) + chunk_size - 1) // chunk_size
    command = shlex.join(["python3", "-c", RECEIVER, old_digest, digest, str(total), str(len(image)), encoding, target])
    send_paced(console.port, command.encode("ascii") + b"\r", .004)
    if response(console, 15)[0] != b"READY":
        raise RuntimeError("Board receive program did not start. Check the UART log.")
    delay = .0015
    retries = 0
    print(f"UART transfer of compressed {encoding}: {len(archive):,} bytes in {total:,} packets", flush=True)
    # The Rockchip UART console enters its debugger when it receives "fiq".
    alphabet = bytes.maketrans(b"fF", b".-")
    for seq in range(total):
        data = archive[seq * chunk_size : (seq + 1) * chunk_size]
        frame = f"{seq} {zlib.crc32(data):08x} ".encode() + base64.b64encode(data).translate(alphabet) + b"\n"
        for attempt in range(8):
            send_paced(console.port, frame, delay)
            kind, detail = response(console, .65)
            if kind == b"ACK" and detail == str(seq + 1).encode():
                break
            if kind == b"DONE" and seq == total - 1 and detail.decode() == digest:
                return
            retries += 1
            delay = min(delay * 1.25, .015)
            if kind is None:
                console.port.write(b"\n")
        else:
            raise RuntimeError(f"Could not confirm packet {seq}; installed image is preserved")
        if (seq + 1) % 500 == 0:
            print(f"{seq + 1:,}/{total:,} packets confirmed, {retries} retries", flush=True)
    if response(console, 60) != (b"DONE", digest.encode()):
        raise RuntimeError("Board did not confirm the published image SHA-256")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    parser.add_argument("previous_image", type=Path, nargs="?")
    target_type = parser.add_mutually_exclusive_group()
    target_type.add_argument("--launcher", action="store_true", help="stage the separate Sequoia test launcher")
    target_type.add_argument("--firmware-probe", action="store_true",
                             help="stage the standalone PAuth firmware probe")
    parser.add_argument("--serial", default=os.environ.get("SERIAL_DEV", "/dev/ttyUSB0"))
    parser.add_argument("--log", required=True, type=Path)
    args = parser.parse_args()
    image = args.image.read_bytes()
    previous = args.previous_image.read_bytes() if args.previous_image else None
    if args.launcher:
        target = "uefi-sequoia-fileset.img"
        for artifact in (image, previous):
            if artifact is not None and (not 0x500000 < len(artifact) < 0x1000000 or artifact[56:60] != b"ARMd"):
                parser.error("Expected a Firefly ARM64 launcher image")
    elif args.firmware_probe:
        target = "sequoia-pauth-efi.img"
        if len(image) not in FIRMWARE_PROBE_SIZES or (
            previous is not None and len(previous) not in FIRMWARE_PROBE_SIZES
        ):
            parser.error("Expected a 48 MiB or 64 MiB PAuth firmware probe FAT image")
    else:
        target = "sequoia-probe.img"
        if len(image) not in PROBE_IMAGE_SIZES or previous is None or len(previous) not in PROBE_IMAGE_SIZES:
            parser.error("Expected current and previous 48 MiB, 64 MiB, or 144 MiB Sequoia probe images")

    spec = importlib.util.spec_from_file_location("firefly_boot", Path(__file__).with_name("boot-unixnu-serial.py"))
    boot = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(boot)
    port = serial.Serial(port=None, baudrate=1500000, timeout=.1, write_timeout=2, exclusive=True)
    port.dtr = False
    port.rts = False
    port.port = args.serial
    with port, args.log.open("xb") as log:
        console = boot.Console(port, log)
        boot.verify_linux(console)
        stage(console, image, previous, target)
    print(f"{target} staged and verified on Firefly. UART log: {args.log}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError) as error:
        sys.exit(f"stage-probe-uart: {error}")

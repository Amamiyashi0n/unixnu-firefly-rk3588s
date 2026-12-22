#!/usr/bin/env python3
"""Observe or boot the Firefly baseline through one UART2/U-Boot connection.

The default is read-only observation. Boot modes interrupt a fresh U-Boot
autoboot, or verify an existing prompt with --at-prompt. Use --from-linux
to reboot from a verified serial root shell on stock Linux. Use --from-uefi
when the board is waiting in the UEFI menu. Before booti, the loaded size
and CRC32 must match the selected host image.
"""

import argparse
import datetime
import os
from pathlib import Path
import re
import secrets
import sys
import time
import zlib

import serial


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_PAYLOAD = ROOT / "refs/UniXNU/out/firefly/ipados-17.7.11-21H461/firefly/payload/payload.img"
PROMPT = re.compile(rb"(?:^|[\r\n])=> $")
MAIN_UBOOT = re.compile(rb"(?:^|[\r\n])U-Boot 2017\.09\(")
AUTOBOOT = b"Hit key to stop autoboot"


def crc32_file(path):
    value = 0
    with path.open("rb") as source:
        for block in iter(lambda: source.read(4 << 20), b""):
            value = zlib.crc32(block, value)
    return value & 0xFFFFFFFF


class Console:
    def __init__(self, port, log):
        self.port = port
        self.log = log
        self.tail = bytearray()

    def read(self):
        data = self.port.read(65536)
        if data:
            self.log.write(data)
            self.log.flush()
            self.tail.extend(data)
            del self.tail[:-4096]
        return data

    def write(self, data):
        self.port.write(data)
        self.port.flush()

    def wait_prompt(self, seconds, interrupt_autoboot=False):
        until = time.monotonic() + seconds
        saw_uboot = False
        banner_visible = False
        sent = 0
        last_interrupt = 0.0
        while time.monotonic() < until:
            self.read()
            if PROMPT.search(self.tail):
                return True
            banner_now = bool(MAIN_UBOOT.search(self.tail) or AUTOBOOT in self.tail)
            if interrupt_autoboot and banner_now and not banner_visible:
                saw_uboot = True
                sent = 0
                last_interrupt = 0.0
            banner_visible = banner_now
            if saw_uboot and sent < 20 and time.monotonic() - last_interrupt >= 0.1:
                self.write(b"\x03")
                sent += 1
                last_interrupt = time.monotonic()
                if sent == 1:
                    print("Main U-Boot banner observed; interrupting autoboot", flush=True)
        return False

    def command(self, value, seconds):
        self.tail.clear()
        self.write(value.encode("ascii") + b"\r")
        if not self.wait_prompt(seconds):
            raise RuntimeError(f"U-Boot did not return a prompt after: {value}")
        output = bytes(self.tail)
        if re.search(rb"(?i)(?:file not found|failed to load|error reading|unknown command)", output):
            raise RuntimeError(f"U-Boot rejected: {value}")
        return output

    def expect(self, pattern, seconds):
        until = time.monotonic() + seconds
        while time.monotonic() < until:
            match = pattern.search(self.tail)
            if match:
                return match
            self.read()
        return None


def verify_linux(console):
    nonce = secrets.token_hex(8)
    console.tail.clear()
    console.write(f"printf '\\nFIREFLY_LINUX_%s_%s\\n' '{nonce}' \"$(id -u)\"\r".encode("ascii"))
    expected = re.compile(rb"(?:^|[\r\n])FIREFLY_LINUX_" + nonce.encode("ascii") + rb"_0\r?\n")
    if not console.expect(expected, 5):
        raise RuntimeError("No verified Linux root console on UART")


def load_bytes(output):
    matches = re.findall(rb"(\d+) bytes read", output)
    if not matches:
        raise RuntimeError("U-Boot load did not report a byte count")
    return int(matches[-1])


def verify_loaded_image(console, address, size, expected_crc, label):
    crc_output = console.command(f"crc32 {address} 0x{size:x}", 120)
    match = re.search(rb"==> ([0-9a-fA-F]{8})", crc_output)
    if not match:
        raise RuntimeError(f"U-Boot did not report a CRC32 for {label}")
    actual_crc = int(match.group(1), 16)
    if actual_crc != expected_crc:
        raise RuntimeError(f"eMMC {label} CRC32 {actual_crc:08x} differs from host image {expected_crc:08x}")


def boot_unixnu(console, payload, board_payload, launcher):
    expected_size = payload.stat().st_size
    if expected_size <= 0 or expected_size > 0x60000000:
        raise RuntimeError("payload size is empty or exceeds the configured RAM safety bound")
    expected_crc = crc32_file(payload)
    launcher_path = "/uefi-sequoia-fileset.img" if launcher else "/uefi-launcher.img"
    print(f"host payload: {expected_size} bytes, CRC32 {expected_crc:08x}", flush=True)
    for command in ("mmc dev 0", "mmc rescan"):
        console.command(command, 15)
    for address, path, timeout in (
        ("0x0a000000", launcher_path, 30),
        ("0x0b000000", "/roc-rk3588s-pc.dtb", 30),
        ("0x10000000", board_payload, 180),
    ):
        output = console.command(f"load mmc 0:3 {address} {path}", timeout)
        size = load_bytes(output)
        print(f"eMMC {path}: {size} bytes", flush=True)
        if address == "0x0a000000" and launcher:
            if size != launcher.stat().st_size:
                raise RuntimeError(f"eMMC launcher size {size} differs from host image")
            verify_loaded_image(console, address, size, crc32_file(launcher), "launcher")
            print("launcher size and CRC32 match", flush=True)
        if address == "0x10000000" and size != expected_size:
            raise RuntimeError(f"eMMC payload size {size} differs from host image {expected_size}")
    size_hex = f"0x{expected_size:x}"
    verify_loaded_image(console, "0x10000000", expected_size, expected_crc, "payload")
    print(f"payload size and CRC32 match; booti initrd length {size_hex}", flush=True)
    console.tail.clear()
    console.write(f"booti 0x0a000000 0x10000000:{size_hex} 0x0b000000\r".encode("ascii"))


def boot_linux(console):
    """Return to stock Linux with a tmpfs overlay, leaving p7 untouched."""
    for command in ("mmc dev 0", "mmc rescan"):
        console.command(command, 15)
    sizes = {}
    for address, name, timeout in (
        ("0x02080000", "Image-5.10.198", 45),
        ("0x0a100000", "rk-kernel-no-userdata.dtb", 30),
        ("0x0c000000", "initrd-5.10.198", 45),
    ):
        output = console.command(f"load mmc 0:3 {address} /{name}", timeout)
        sizes[name] = load_bytes(output)
        print(f"eMMC {name}: {sizes[name]} bytes", flush=True)
    if not 1_000_000 < sizes["Image-5.10.198"] < 128_000_000:
        raise RuntimeError("Linux kernel size outside the expected range")
    if not 1_000 < sizes["rk-kernel-no-userdata.dtb"] < 1_000_000:
        raise RuntimeError("Linux DTB size outside the expected range")
    if not 1_000_000 < sizes["initrd-5.10.198"] < 128_000_000:
        raise RuntimeError("Linux initrd size outside the expected range")
    initrd_size = f"0x{sizes['initrd-5.10.198']:x}"
    print(f"booting stock Linux with initrd length {initrd_size}", flush=True)
    console.tail.clear()
    console.write(f"booti 0x02080000 0x0c000000:{initrd_size} 0x0a100000\r".encode("ascii"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=os.environ.get("SERIAL_DEV", "/dev/ttyUSB0"))
    parser.add_argument("--log", type=Path, default=ROOT / "inventory" /
                        f"serial-{datetime.datetime.now().strftime('%Y%m%d-%H%M%S')}.log")
    parser.add_argument("--wait", type=int, default=30, help="seconds to watch for a new U-Boot prompt")
    parser.add_argument("--capture", type=int, default=240, help="seconds to capture after booti")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--boot", action="store_true", help="boot UniXNU only after observing a U-Boot prompt")
    mode.add_argument("--linux", action="store_true", help="boot the stock eMMC Linux image")
    entry = parser.add_mutually_exclusive_group()
    entry.add_argument("--at-prompt", action="store_true", help="send CR once to verify an existing U-Boot prompt")
    entry.add_argument("--from-linux", action="store_true", help="reboot from a verified UART Linux root shell")
    entry.add_argument("--from-uefi", action="store_true", help="warm-reset a board known to be in the UEFI menu")
    parser.add_argument("--payload", type=Path, default=DEFAULT_PAYLOAD)
    parser.add_argument("--launcher", type=Path, help="verify and boot the separate Sequoia test launcher")
    parser.add_argument("--board-payload", default="/payload.img",
                        help="payload filename at the root of the eMMC boot partition")
    args = parser.parse_args()
    if not re.fullmatch(r"/[A-Za-z0-9][A-Za-z0-9_.-]*", args.board_payload):
        parser.error("--board-payload must be an absolute filename at the root of the boot partition")
    if (args.at_prompt or args.from_linux or args.from_uefi) and not (args.boot or args.linux):
        parser.error("An explicit starting state requires --boot or --linux")
    if args.boot and not args.payload.is_file():
        parser.error(f"host payload not found: {args.payload}")
    if args.launcher and (not args.boot or not args.launcher.is_file()):
        parser.error("--launcher requires --boot and an existing host launcher")
    args.log.parent.mkdir(parents=True, exist_ok=True)
    port = serial.Serial(port=None, baudrate=1500000, timeout=0.2, write_timeout=2, exclusive=True)
    port.dtr = False
    port.rts = False
    port.port = args.serial
    with port, args.log.open("wb") as log:
        console = Console(port, log)
        if args.from_linux:
            verify_linux(console)
            console.tail.clear()
            console.write(b"/sbin/reboot\r")
        if args.from_uefi:
            # EDK II TerminalDxe accepts this sequence as a warm reset.
            console.write(b"\x1bR\x1br\x1bR")
        if args.at_prompt:
            console.write(b"\r")
        found = console.wait_prompt(args.wait, interrupt_autoboot=(args.boot or args.linux) and not args.at_prompt)
        if not found:
            print(f"No U-Boot prompt observed; no boot command sent. Serial log: {args.log}", file=sys.stderr)
            return 2 if (args.boot or args.linux) else 0
        print(f"U-Boot prompt observed; serial log: {args.log}", flush=True)
        if not args.boot and not args.linux:
            return 0
        if args.boot:
            boot_unixnu(console, args.payload, args.board_payload, args.launcher)
        else:
            boot_linux(console)
        until = time.monotonic() + args.capture
        while time.monotonic() < until:
            console.read()
    print(f"Capture finished: {args.log}", flush=True)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, RuntimeError, serial.SerialException) as error:
        print(f"boot-unixnu-serial: {error}", file=sys.stderr)
        sys.exit(1)

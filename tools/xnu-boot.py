#!/usr/bin/env python3
"""Compatibility entry point for the UART2/U-Boot boot helper, without ADB."""
from pathlib import Path
import os
import sys


def main():
    capture = sys.argv[1] if len(sys.argv) > 1 else "600"
    log = sys.argv[2] if len(sys.argv) > 2 else "inventory/xnu-boot.log"
    if len(sys.argv) > 3:
        raise SystemExit("usage: xnu-boot.py [capture-seconds [log-path]]")
    script = Path(__file__).with_name("boot-unixnu-serial.py")
    os.execv(sys.executable, [sys.executable, str(script), "--boot", "--wait", "120",
                              "--capture", capture, "--log", log])


if __name__ == "__main__":
    main()

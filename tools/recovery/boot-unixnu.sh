#!/bin/sh
# Firefly UART2/U-Boot entry point; does not require ADB.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec python3 "$HERE/boot-unixnu-serial.py" "$@"

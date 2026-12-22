#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Non-intrusive live hardware & workspace status report (0 reboots).
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)/common.sh"

echo "=== Workspace & Active Probe Image ==="
if [ -f "$REPO_ROOT/build/sequoia-xnu/sequoia-probe.img" ]; then
 sha256sum "$REPO_ROOT/build/sequoia-xnu/sequoia-probe.img"
fi
du -sh "$REPO_ROOT/platform" "$REPO_ROOT/firmware" "$REPO_ROOT/tools" "$REPO_ROOT/scripts" "$REPO_ROOT/inventory" "$REPO_ROOT/build/sequoia-xnu" "$REPO_ROOT/build/sequoia-metal" 2>/dev/null

echo "=== Live Board Status ($FIREFLY_ADB_SERIAL) ==="
adb -s "$FIREFLY_ADB_SERIAL" shell '
  uname -a
  /usr/sbin/sysctl kern.osproductversion kern.osversion hw.activecpu
  /usr/sbin/sysctl debug.firefly_wireless debug.firefly_sensors debug.firefly_dvfs debug.firefly_trng debug.firefly_usb
  ls -la /Applications/FireflyPlayer.app/Contents/MacOS/FireflyPlayer /Applications/FireflyWireless.app/Contents/MacOS/FireflyWireless
'

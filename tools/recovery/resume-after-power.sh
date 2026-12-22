#!/bin/bash
# 板子上电后的全流程：等 adb → 推 payload → 刷 userdata → 引导 XNU
set -euo pipefail
cd "$(cd "$(dirname "$0")/../.." && pwd)"
echo '== 1/4 等待板子回 Linux'
for i in $(seq 1 120); do adb devices 2>/dev/null | grep -q 522485 && break; sleep 5; done
adb devices | grep -q 522485 || { echo '板子未回来'; exit 1; }
sleep 10   # 等 adbd 稳定
echo '== 2/4 推送修正版 payload（bundle 信任缓存）'
adb -s 522485aca1eb578e push refs/UniXNU/out/firefly/ipados-17.7.11-21H461/firefly/payload/payload.img /boot/payload.img
echo '== 3/4 刷 userdata（~15-25 分钟）'
FLASH_ONLY=${FLASH_ONLY:-1} tools/recovery/flash-userdata.sh
echo '== 4/4 引导 XNU'
LOG=inventory/logs/xnu-firstboot-$(date +%H%M%S).log tools/recovery/boot-unixnu.sh 300

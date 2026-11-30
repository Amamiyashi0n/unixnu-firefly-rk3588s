#!/bin/bash
# 把 userdata-root.img 分块写入 eMMC p7（LBA 21864448 起）。
# 方案：512MiB 分块 adb push 进 /dev/shm（RAM 7.7G 够），板上 dd 到目标偏移后删除，
# 逐块 md5 校验。可靠、可断点（SKIP_CHUNKS=N 跳过前 N 块）、不依赖二进制流。
set -euo pipefail
S=${S:-522485aca1eb578e}
IMG=${IMG:-$(cd "$(dirname "$0")/.." && pwd)/refs/UniXNU/out/firefly/ipados-17.7.11-21H461/firefly/userdata/userdata-root.img}
CHUNK_MB=${CHUNK_MB:-512}
SKIP_CHUNKS=${SKIP_CHUNKS:-0}
PART_START=21864448
[ "$(adb -s $S shell cat /sys/block/mmcblk0/mmcblk0p7/start | tr -d '\r')" = "$PART_START" ] || { echo 'p7 起始 LBA 与预期不符，中止'; exit 1; }
IMG_MB=$(( $(stat -c%s "$IMG") / 1048576 ))
NCHUNKS=$(( (IMG_MB + CHUNK_MB - 1) / CHUNK_MB ))
echo "== 镜像 ${IMG_MB}MiB / ${CHUNK_MB}MiB x ${NCHUNKS} 块（跳过前 $SKIP_CHUNKS）"
[ "$SKIP_CHUNKS" = 0 ] && {
  adb -s $S shell "dd if=/dev/mmcblk0p7 bs=1M count=4 2>/dev/null" > inventory/userdata-p7-head-backup.bin
  echo "== p7 头 4MiB 已备份到 inventory/userdata-p7-head-backup.bin"
}
for i in $(seq 0 $((NCHUNKS-1))); do
  [ "$i" -lt "$SKIP_CHUNKS" ] && continue
  OFF=$(( i * CHUNK_MB ))
  dd if="$IMG" bs=1M skip=$OFF count=$CHUNK_MB 2>/dev/null | md5sum | read H1 _
  adb -s $S push <(dd if="$IMG" bs=1M skip=$OFF count=$CHUNK_MB 2>/dev/null) /dev/shm/chunk.img >/dev/null 2>&1 || {
    # process substitution 在部分 adb 下不稳，退回临时文件
    dd if="$IMG" bs=1M skip=$OFF count=$CHUNK_MB 2>/dev/null > /tmp/chunk.img
    adb -s $S push /tmp/chunk.img /dev/shm/chunk.img >/dev/null; rm -f /tmp/chunk.img
  }
  H2=$(adb -s $S shell "md5sum /dev/shm/chunk.img" | awk '{print $1}')
  [ "$H1" != "$H2" ] && { echo "块 $i 上传校验失败 ($H1 vs $H2)，重跑并 SKIP_CHUNKS=$i"; exit 1; }
  adb -s $S shell "dd if=/dev/shm/chunk.img of=/dev/mmcblk0p7 bs=1M seek=$OFF conv=fsync 2>/dev/null && rm -f /dev/shm/chunk.img && sync"
  echo "  块 $i/$((NCHUNKS-1)) @ ${OFF}MiB ✓ $H1"
done
echo "== 抽检首尾块"
adb -s $S shell "dd if=/dev/mmcblk0p7 bs=1M count=1 2>/dev/null | md5sum" | awk '{print "板上首块:",$1}'
dd if="$IMG" bs=1M count=1 2>/dev/null | md5sum | awk '{print "镜像首块:",$1}'
echo "== 完成"

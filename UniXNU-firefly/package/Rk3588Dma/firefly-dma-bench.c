// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-dma-bench.c: End-to-End Verification & Benchmark for RK3588S Dual-PL330 (16-Ch),
//                      64-Slot HWSpinlock, and 5-Island 25-Ring PVTM Silicon Monitor
#include "Rk3588Dma.h"
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static uint32_t ref_crc32(const uint8_t *p, size_t len) {
  uint32_t crc = 0xffffffffu;
  for (size_t i = 0; i < len; ++i) {
    crc ^= p[i];
    for (unsigned b = 0; b < 8u; ++b) {
      uint32_t m = -(crc & 1u);
      crc = (crc >> 1u) ^ (0xedb88320u & m);
    }
  }
  return ~crc;
}

int main(int argc, char **argv) {
  uint32_t iters = 256u;
  if (argc > 1) {
    int v = atoi(argv[1]);
    if (v > 0 && v <= 2048) iters = (uint32_t)v;
  }

  // Touch /dev/rknpu info if available so PD_NPUTOP is powered for all 5 PVTM islands
  int npu_fd = open("/dev/rknpu", O_RDONLY);
  if (npu_fd >= 0) close(npu_fd);

  int fd = open("/dev/rkdma", O_RDWR);
  if (fd < 0) {
    perror("open(/dev/rkdma)");
    return 1;
  }

  FireflyDmaInfo info;
  memset(&info, 0, sizeof(info));
  if (ioctl(fd, FIREFLY_DMA_IOC_INFO, &info) != 0) {
    perror("FIREFLY_DMA_IOC_INFO");
    close(fd);
    return 2;
  }
  printf("[1/6] PL330 Silicon Identity & Carveout:\n");
  printf("  dmac0 @ 0xfea10000: periph=0x%08x pcell=0x%08x bus=%u-bit fifo=%u chans=%u peri=%u ns=%u boot_pass=%u\n",
         info.periph_id[0], info.pcell_id[0], info.bus_bits[0], info.fifo_depth[0],
         info.num_chan[0], info.num_peri[0], info.man_ns[0], info.boot_pass_mask & 1u);
  printf("  dmac1 @ 0xfea30000: periph=0x%08x pcell=0x%08x bus=%u-bit fifo=%u chans=%u peri=%u ns=%u boot_pass=%u\n",
         info.periph_id[1], info.pcell_id[1], info.bus_bits[1], info.fifo_depth[1],
         info.num_chan[1], info.num_peri[1], info.man_ns[1], (info.boot_pass_mask >> 1) & 1u);
  if (info.ready_mask != 0x3u || info.boot_pass_mask != 0x3u) {
    fprintf(stderr, "FAIL: expected ready_mask=0x3 boot_pass=0x3 (got 0x%x / 0x%x)\n", info.ready_mask, info.boot_pass_mask);
    close(fd);
    return 3;
  }

  // 2. Test chained 8-segment Scatter-Gather + unaligned tail microcode on both DMAC0 and DMAC1
  printf("[2/6] Chained 8-Segment Scatter-Gather & DMASTZ Zero-Fill Verification:\n");
  const size_t bufSz = 65536;
  uint8_t *inBuf  = (uint8_t *)malloc(bufSz);
  uint8_t *outBuf = (uint8_t *)malloc(bufSz);
  uint8_t *expBuf = (uint8_t *)malloc(bufSz);
  if (!inBuf || !outBuf || !expBuf) return 4;
  for (size_t i = 0; i < bufSz; ++i) inBuf[i] = (uint8_t)((i * 131u + 0x5au) & 0xffu);
  if (write(fd, inBuf, bufSz) != (ssize_t)bufSz) { perror("write"); return 5; }

  for (uint32_t d = 0; d < 2u; ++d) {
    FireflyDmaXferReq xreq;
    memset(&xreq, 0, sizeof(xreq));
    xreq.op       = FIREFLY_DMA_OP_SG;
    xreq.dmac_idx = d;
    xreq.chan_idx = (d == 0u) ? 3u : 5u;
    xreq.num_segs = 8u;
    const uint32_t lens[8] = { 4096u, 2048u, 1536u, 3333u, 512u, 4096u, 777u, 8192u };
    uint32_t dstCursor = 0u;
    for (uint32_t s = 0; s < 8u; ++s) {
      uint32_t srcOff = (7u - s) * 6144u + (s * 64u);
      xreq.segs[s].src_off = srcOff;
      xreq.segs[s].dst_off = dstCursor;
      xreq.segs[s].bytes   = lens[s];
      memcpy(expBuf + dstCursor, inBuf + srcOff, lens[s]);
      dstCursor += lens[s];
    }
    if (ioctl(fd, FIREFLY_DMA_IOC_XFER, &xreq) != 0) { perror("IOC_XFER SG"); return 6; }
    if (pread(fd, outBuf, dstCursor, 0) != (ssize_t)dstCursor) { perror("pread SG"); return 7; }
    uint32_t expCrc = ref_crc32(expBuf, dstCursor);
    printf("  dmac%u ch%u 8-seg SG (%u B, unaligned+aligned): %u us, mcode=%u B, crc=0x%08x (exp=0x%08x) fsc=0x%x\n",
           d, xreq.chan_idx, dstCursor, xreq.elapsed_us, xreq.mcode_bytes, xreq.crc32_out, expCrc, xreq.fault_fsc);
    if (xreq.crc32_out != expCrc || memcmp(outBuf, expBuf, dstCursor) != 0 || xreq.fault_fsc != 0u) {
      fprintf(stderr, "FAIL: SG mismatch on dmac%u\n", d);
      return 8;
    }
  }

  // Verify hardware DMASTZ zero-fill
  {
    FireflyDmaXferReq zreq;
    memset(&zreq, 0, sizeof(zreq));
    zreq.op       = FIREFLY_DMA_OP_ZERO;
    zreq.dmac_idx = 1u;
    zreq.chan_idx = 7u;
    zreq.bytes    = 32768u;
    if (ioctl(fd, FIREFLY_DMA_IOC_XFER, &zreq) != 0) { perror("IOC_XFER ZERO"); return 9; }
    if (pread(fd, outBuf, 32768u, 0) != 32768) { perror("pread ZERO"); return 10; }
    for (size_t i = 0; i < 32768u; ++i) {
      if (outBuf[i] != 0u) { fprintf(stderr, "FAIL: non-zero byte at %zu\n", i); return 11; }
    }
    printf("  dmac1 ch7 DMASTZ zero-fill (32768 B): %u us, mcode=%u B, crc=0x%08x OK\n",
           zreq.elapsed_us, zreq.mcode_bytes, zreq.crc32_out);
  }

  // 3. Multi-Channel Parallel PL330 Scaling Benchmark (1-ch, 8-ch single-DMAC, 16-ch dual-DMAC, 16-ch DMASTZ)
  printf("[3/6] Parallel PL330 AXI Burst Scaling (%u iters x 32 KiB/chan):\n", iters);
  const uint32_t chConfigs[3] = { 1u, 8u, 16u };
  double bw[3] = { 0.0, 0.0, 0.0 };
  for (int k = 0; k < 3; ++k) {
    FireflyDmaBenchReq br;
    memset(&br, 0, sizeof(br));
    br.op             = FIREFLY_DMA_OP_MEMCPY;
    br.num_channels   = chConfigs[k];
    br.bytes_per_chan = 32768u;
    br.iterations     = iters;
    br.verify         = 1u;
    if (ioctl(fd, FIREFLY_DMA_IOC_BENCH, &br) != 0) { perror("IOC_BENCH"); return 12; }
    double gbs = ((double)br.total_bytes / ((double)br.elapsed_us * 1e-6)) / (1024.0 * 1024.0);
    bw[k] = gbs;
    printf("  MEMCPY %2u-ch: %8.1f MiB/s (%6.2f GB/s, %.2fx vs 1-ch) | %llu MiB in %.2f ms | mism=%u fault=0x%x\n",
           br.num_channels, gbs, gbs / 1024.0, (k == 0 ? 1.0 : gbs / bw[0]),
           (unsigned long long)(br.total_bytes / (1024ULL * 1024ULL)),
           (double)br.elapsed_us / 1000.0, br.mismatches, br.fault_mask);
    if (br.mismatches != 0u || br.fault_mask != 0u) return 13;
  }

  {
    FireflyDmaBenchReq zb;
    memset(&zb, 0, sizeof(zb));
    zb.op             = FIREFLY_DMA_OP_ZERO;
    zb.num_channels   = 16u;
    zb.bytes_per_chan = 32768u;
    zb.iterations     = iters;
    zb.verify         = 1u;
    if (ioctl(fd, FIREFLY_DMA_IOC_BENCH, &zb) != 0) { perror("IOC_BENCH ZERO"); return 14; }
    double mbs = ((double)zb.total_bytes / ((double)zb.elapsed_us * 1e-6)) / (1024.0 * 1024.0);
    printf("  DMASTZ 16-ch: %8.1f MiB/s (%6.2f GB/s zero-read AXI write) | %llu MiB in %.2f ms | mism=%u fault=0x%x\n",
           mbs, mbs / 1024.0, (unsigned long long)(zb.total_bytes / (1024ULL * 1024ULL)),
           (double)zb.elapsed_us / 1000.0, zb.mismatches, zb.fault_mask);
    if (zb.mismatches != 0u || zb.fault_mask != 0u) return 15;
  }

  // 4. 64-Slot Hardware Spinlock Verification
  printf("[4/6] 64-Slot Hardware Spinlock (hwspinlock@fe5a0000):\n");
  FireflyDmaHwlockReq hl;
  memset(&hl, 0, sizeof(hl));
  hl.iterations = 8192u;
  if (ioctl(fd, FIREFLY_DMA_IOC_HWLOCK, &hl) != 0) { perror("IOC_HWLOCK"); return 16; }
  printf("  locks=%u contention_reject=%u handoff_ok=%u | 8192 lock/unlock cycles in %u us (%u ops/s)\n",
         hl.num_locks, hl.contention_ok, hl.handoff_ok, hl.elapsed_us, hl.ops_per_sec);
  if (!hl.contention_ok || !hl.handoff_ok) return 17;

  // 5. 5-Island 25-Ring Silicon PVTM Telemetry
  printf("[5/6] 5-Island Silicon PVTM Ring-Oscillator Characterization (500 us window):\n");
  FireflyDmaPvtmReq pv;
  memset(&pv, 0, sizeof(pv));
  pv.time_us = 500u;
  if (ioctl(fd, FIREFLY_DMA_IOC_PVTM, &pv) != 0) { perror("IOC_PVTM"); return 18; }
  const char *names[5] = { "bigcore0 (A76_0)", "bigcore1 (A76_1)", "litcore  (A55)  ", "npu      (RKNN) ", "gpu      (G610) " };
  for (unsigned i = 0; i < 5u; ++i) {
    printf("  %s [%u rings]:", names[i], pv.num_rings[i]);
    for (unsigned r = 0; r < pv.num_rings[i]; ++r) printf(" r%u=%ukHz", r, pv.ring_khz[i][r]);
    printf("\n");
  }
  if ((pv.ready_mask & 0x17u) != 0x17u) {
    fprintf(stderr, "FAIL: expected CPU+GPU PVTM islands active (got mask=0x%x)\n", pv.ready_mask);
    return 19;
  }

  printf("[6/6] ALL_FIREFLY_PL330_DMA_HWLOCK_PVTM_CHECKS_PASSED\n");
  free(inBuf); free(outBuf); free(expBuf);
  close(fd);
  return 0;
}

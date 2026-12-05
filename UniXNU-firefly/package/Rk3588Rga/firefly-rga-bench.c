// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-rga-bench: Native macOS Sequoia 15.8.3 RK3588S Dual-Core RGA3 2D Blit/CSC Benchmark
#include "Rk3588Rga.h"
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

int main(int argc, char **argv) {
  unsigned iters = 256;
  if (argc > 1) {
    unsigned v = 0;
    for (const char *p = argv[1]; *p >= '0' && *p <= '9'; ++p) v = v * 10u + (unsigned)(*p - '0');
    if (v >= 1 && v <= 4096) iters = v;
  }

  printf("=== Firefly RK3588S macOS Sequoia Dual-Core RGA3 2D Hardware Benchmark ===\n");
  int fd = open("/dev/rkrga", O_RDWR);
  if (fd < 0) {
    perror("open(/dev/rkrga)");
    return 1;
  }

  struct FireflyRgaInfo info;
  memset(&info, 0, sizeof(info));
  if (ioctl(fd, FIREFLY_RGA_IOC_INFO, &info) != 0 || info.magic != FIREFLY_RGA_MAGIC) {
    perror("ioctl(FIREFLY_RGA_IOC_INFO)");
    close(fd);
    return 2;
  }

  printf("RGA3_HW_OK ready_mask=0x%x ver=[0x%08x,0x%08x] mmu=[0x%x,0x%x] clk=%u_MHz surf=%ux%u boot_pass=0x%x\n",
         info.ready_mask, info.hw_version[0], info.hw_version[1],
         info.mmu_status[0], info.mmu_status[1], info.freq_mhz,
         info.surface_w, info.surface_h, info.boot_pass_mask);

  if (info.ready_mask != 0x3u) {
    fprintf(stderr, "ERROR: expected both RGA3 cores ready (got 0x%x)\n", info.ready_mask);
    close(fd);
    return 3;
  }

  struct FireflyRgaBenchReq req1;
  memset(&req1, 0, sizeof(req1));
  req1.core_mask = 0x1u;
  req1.iterations = iters;
  if (ioctl(fd, FIREFLY_RGA_IOC_BENCH, &req1) != 0 || req1.mismatches != 0) {
    fprintf(stderr, "ERROR: 1-core RGA3 blit failed (mismatches=%u)\n", req1.mismatches);
    close(fd);
    return 4;
  }
  double mpix1 = req1.elapsed_us ? ((double)req1.total_pixels / (double)req1.elapsed_us) : 0.0;
  double gbs1  = req1.elapsed_us ? ((double)req1.total_bytes / ((double)req1.elapsed_us * 1000.0)) : 0.0;
  printf("RGA3_1CORE_BLIT_CSC_OK iters=%u pixels=%llu elapsed_us=%u avg_us=%.2f mpix_s=%.1f bw_gbs=%.2f mismatches=%u\n",
         iters, (unsigned long long)req1.total_pixels, req1.elapsed_us,
         (double)req1.elapsed_us / (double)iters, mpix1, gbs1, req1.mismatches);

  struct FireflyRgaBenchReq req2;
  memset(&req2, 0, sizeof(req2));
  req2.core_mask = 0x3u;
  req2.iterations = iters;
  if (ioctl(fd, FIREFLY_RGA_IOC_BENCH, &req2) != 0 || req2.mismatches != 0) {
    fprintf(stderr, "ERROR: 2-core parallel RGA3 blit failed (mismatches=%u)\n", req2.mismatches);
    close(fd);
    return 5;
  }
  double mpix2 = req2.elapsed_us ? ((double)req2.total_pixels / (double)req2.elapsed_us) : 0.0;
  double gbs2  = req2.elapsed_us ? ((double)req2.total_bytes / ((double)req2.elapsed_us * 1000.0)) : 0.0;
  double speedup = mpix1 > 0.0 ? (mpix2 / mpix1) : 0.0;
  printf("RGA3_2CORE_PARALLEL_OK iters_per_core=%u total_pixels=%llu wall_us=%u core_us=[%u,%u] mpix_s=%.1f bw_gbs=%.2f speedup=%.2fx mismatches=%u\n",
         iters, (unsigned long long)req2.total_pixels, req2.elapsed_us,
         req2.core_us[0], req2.core_us[1], mpix2, gbs2, speedup, req2.mismatches);

  close(fd);
  printf("ALL_FIREFLY_RGA3_DUALCORE_CHECKS_PASSED\n");
  return 0;
}

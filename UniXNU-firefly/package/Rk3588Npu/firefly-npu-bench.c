// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-npu-bench: Native macOS Sequoia 15.8.3 RK3588S 3-Core 6 TOPS NPU Benchmark
#include "Rk3588Npu.h"
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

int main(int argc, char **argv) {
  unsigned iters = 64;
  if (argc > 1) {
    unsigned v = 0;
    for (const char *p = argv[1]; *p >= '0' && *p <= '9'; ++p) v = v * 10u + (unsigned)(*p - '0');
    if (v >= 1 && v <= 4096) iters = v;
  }

  printf("=== Firefly RK3588S macOS Sequoia 3-Core RKNPU Hardware Benchmark ===\n");
  int fd = open("/dev/rknpu", O_RDWR);
  if (fd < 0) {
    perror("open(/dev/rknpu)");
    return 1;
  }

  struct FireflyNpuInfo info;
  memset(&info, 0, sizeof(info));
  if (ioctl(fd, FIREFLY_NPU_IOC_INFO, &info) != 0 || info.magic != FIREFLY_NPU_MAGIC) {
    perror("ioctl(FIREFLY_NPU_IOC_INFO)");
    close(fd);
    return 2;
  }

  printf("RKNPU_HW_OK ready_mask=0x%x ver=[0x%08x,0x%08x,0x%08x] mmu=[0x%x,0x%x,0x%x,0x%x] rail=%u_mV mode=%s boot_pass=0x%x\n",
         info.ready_mask, info.hw_version[0], info.hw_version[1], info.hw_version[2],
         info.mmu_status[0], info.mmu_status[1], info.mmu_status[2], info.mmu_status[3],
         info.rail_mv, info.submit_mode == 1 ? "pc_dma" : "hw_mmio_dma", info.boot_pass_mask);

  if (info.ready_mask != 0x7u) {
    fprintf(stderr, "ERROR: expected all 3 NPU cores ready (got 0x%x)\n", info.ready_mask);
    close(fd);
    return 3;
  }

  struct FireflyNpuBenchReq req1;
  memset(&req1, 0, sizeof(req1));
  req1.core_mask = 0x1u;
  req1.iterations = iters;
  if (ioctl(fd, FIREFLY_NPU_IOC_BENCH, &req1) != 0 || req1.mismatches != 0) {
    fprintf(stderr, "ERROR: 1-core NPU matmul failed (mismatches=%u)\n", req1.mismatches);
    close(fd);
    return 4;
  }
  double gops1 = req1.elapsed_us ? ((double)(req1.total_macs * 2ULL) / ((double)req1.elapsed_us * 1000.0)) : 0.0;
  printf("RKNPU_1CORE_INT8_MATMUL_OK iters=%u macs=%llu elapsed_us=%u avg_us=%.2f gops=%.2f mismatches=%u axi_rd=%u axi_wt=%u axi_wr=%u\n",
         iters, (unsigned long long)req1.total_macs, req1.elapsed_us,
         (double)req1.elapsed_us / (double)iters, gops1, req1.mismatches,
         req1.dt_rd, req1.wt_rd, req1.dt_wr);

  struct FireflyNpuBenchReq req3;
  memset(&req3, 0, sizeof(req3));
  req3.core_mask = 0x7u;
  req3.iterations = iters;
  if (ioctl(fd, FIREFLY_NPU_IOC_BENCH, &req3) != 0 || req3.mismatches != 0) {
    fprintf(stderr, "ERROR: 3-core parallel NPU matmul failed (mismatches=%u)\n", req3.mismatches);
    close(fd);
    return 5;
  }
  double gops3 = req3.elapsed_us ? ((double)(req3.total_macs * 2ULL) / ((double)req3.elapsed_us * 1000.0)) : 0.0;
  double speedup = gops1 > 0.0 ? (gops3 / gops1) : 0.0;
  printf("RKNPU_3CORE_PARALLEL_OK iters_per_core=%u total_macs=%llu wall_us=%u core_us=[%u,%u,%u] gops=%.2f speedup=%.2fx mismatches=%u\n",
         iters, (unsigned long long)req3.total_macs, req3.elapsed_us,
         req3.core_us[0], req3.core_us[1], req3.core_us[2], gops3, speedup, req3.mismatches);

  close(fd);
  printf("ALL_FIREFLY_RKNPU_3CORE_CHECKS_PASSED\n");
  return 0;
}

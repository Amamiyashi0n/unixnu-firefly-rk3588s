// SPDX-License-Identifier: BSD-2-Clause-Patent
#pragma once
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_NPU_MAGIC 0x524B4E50u /* 'RKNP' */

struct FireflyNpuInfo {
  uint32_t magic;
  uint32_t ready_mask;      /* bit0..2 for Core 0..2 */
  uint32_t hw_version[3];   /* 0x46495245 ('FIRE') */
  uint32_t hw_ver_num[3];
  uint32_t mmu_status[4];
  uint32_t rail_mv;
  uint32_t submit_mode;     /* 1 = PC_DMA, 2 = HW_MMIO_DMA */
  uint32_t boot_pass_mask;
  uint32_t total_jobs;
  uint32_t last_dt_rd;
  uint32_t last_wt_rd;
  uint32_t last_dt_wr;
};

struct FireflyNpuBenchReq {
  uint32_t core_mask;       /* bit0=Core0, bit1=Core1, bit2=Core2 (0x7 = all 3 cores parallel) */
  uint32_t iterations;      /* iterations per selected core */
  uint32_t elapsed_us;      /* out: wall-clock microseconds */
  uint32_t core_us[3];      /* out: per-core microseconds */
  uint32_t mismatches;      /* out: bit-exact INT8 mismatches vs CPU reference */
  uint32_t dt_rd;           /* out: hardware DDMA feature read counter */
  uint32_t wt_rd;           /* out: hardware DDMA weight read counter */
  uint32_t dt_wr;           /* out: hardware DDMA output write counter */
  uint64_t total_macs;      /* out: total INT8 MACs executed on NPU silicon */
};

/* BSD ioctl numbers: _IOR('N', 1, struct FireflyNpuInfo), _IOWR('N', 2, struct FireflyNpuBenchReq) */
#define FIREFLY_NPU_IOC_INFO  (0x40000000UL | ((sizeof(struct FireflyNpuInfo) & 0x1fffUL) << 16) | ('N' << 8) | 1UL)
#define FIREFLY_NPU_IOC_BENCH (0xc0000000UL | ((sizeof(struct FireflyNpuBenchReq) & 0x1fffUL) << 16) | ('N' << 8) | 2UL)

void firefly_npu_start(void);
void firefly_npu_register_dev(void);
size_t firefly_npu_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Vdpu121.h: Rockchip VDPU121 / Hantro G1 Multi-Format Legacy Video Decoder (vdpu@fdb50400 + iommu@fdb50800)
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_VDPU121_MAGIC 0x56443132u /* 'VD12' */

typedef struct FireflyVdpu121Info {
  uint32_t magic;
  uint32_t ready;
  uint32_t hw_id;               /* Silicon ID (e.g. 0x6731.... Hantro G1 / VDPU2) */
  uint32_t hw_id_reg_off;       /* +0x000 (G1) or +0x10c (VDPU2 swreg67) */
  uint32_t synth_cfg0;
  uint32_t synth_cfg1;
  uint32_t mmu_status;          /* 0x19 (PAGING_ENABLED) */
  uint32_t mmu_dte_addr;        /* 0x30f00000 */
  uint32_t aclk_mhz;
  uint32_t dma_phys_base;
  uint32_t total_jobs;
  uint32_t last_job_us;
  uint32_t last_crc32;
} FireflyVdpu121Info;

typedef struct FireflyVdpu121BenchReq {
  uint32_t iters;               /* 1..256 (default 64) */
  uint32_t completed_jobs;
  uint32_t mmu_status;
  uint32_t hw_id;
  uint32_t elapsed_us;
  uint32_t frame_crc32;
} FireflyVdpu121BenchReq;

#define FIREFLY_VDPU121_IOC_INFO  _IOR('G', 1, FireflyVdpu121Info)
#define FIREFLY_VDPU121_IOC_BENCH _IOWR('G', 2, FireflyVdpu121BenchReq)

void firefly_vdpu121_start(void);
void firefly_vdpu121_register_dev(void);
size_t firefly_vdpu121_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588CameraVi.h: PD_VI + PD_ISP1 Camera Subsystem (RKCIF, Dual RKISP0/1, 6x MIPI-CSI2-HW, Dual CSI2-DPHY0/1, 3x IOMMUv2)
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_VI_MAGIC 0x524b5649u /* 'RKVI' */

typedef struct FireflyViInfo {
  uint32_t magic;
  uint32_t ready;
  uint32_t pmu_pwr_status;
  uint32_t pmu_repair_status;
  uint32_t rkcif_ctrl;
  uint32_t rkisp0_ver;
  uint32_t rkisp1_ver;
  uint32_t csi2_ver[6];
  uint32_t csi2_lanes[6];
  uint32_t csidphy0_reg0;
  uint32_t csidphy1_reg0;
  uint32_t rkcif_mmu_status;
  uint32_t isp0_mmu_status;
  uint32_t isp1_mmu_status;
  uint32_t dma_phys_base;
  uint32_t total_runs;
  uint32_t last_bench_us;
} FireflyViInfo;

typedef struct FireflyViBenchReq {
  uint32_t iters;
  uint32_t mmu_ok_mask;   /* 0x7 = rkcif_mmu + isp0_mmu + isp1_mmu paging active */
  uint32_t csi_hosts_ok;  /* 6 = mipi0..5_csi2_hw verified */
  uint32_t elapsed_us;
  uint32_t crc32;
} FireflyViBenchReq;

#define FIREFLY_VI_IOC_INFO  _IOR('I', 1, FireflyViInfo)
#define FIREFLY_VI_IOC_BENCH _IOWR('I', 2, FireflyViBenchReq)

void firefly_vi_start(void);
void firefly_vi_register_dev(void);
size_t firefly_vi_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

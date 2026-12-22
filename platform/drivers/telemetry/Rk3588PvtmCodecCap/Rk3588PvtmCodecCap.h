// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588PvtmCodecCap.h: Probe 269 32nd Capstone /dev/rk* Kernel Driver (Full 32-Bit 0xffffffff Matrix)
//                       5-Island 25-Ring Silicon PVTMv2 Process-Voltage-Temperature Monitors,
//                       17-Instance Unified NPU/VPU/RGA/IEP/JPEG/RKVENC/RKVDEC/AV1D Codec Matrix,
//                       Complete 3/3 ARM CoreLink PL330 DMACs (24/24 Channels), TRNGv1 & UART2
//                       (/dev/rkpvtmcap 0666 slot 31, 34th sysctl debug.firefly_pvtmcap, 0 B g_io_map & 0 B kernel growth)

#ifndef FIREFLY_RK3588_PVTM_CODEC_CAP_H
#define FIREFLY_RK3588_PVTM_CODEC_CAP_H

#include <stdint.h>
#include <stddef.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_PVTMCAP_MAGIC        0x50565443u /* 'PVTC' */
#define FIREFLY_PVTMCAP_ISLAND_COUNT 5u          /* BigCore0(7), BigCore1(7), LitCore(7), NPU(2), GPU(2) */
#define FIREFLY_PVTMCAP_RING_COUNT   25u         /* 7 + 7 + 7 + 2 + 2 = 25 silicon ring oscillators */
#define FIREFLY_PVTMCAP_ENGINE_COUNT 17u         /* 3xRKNPU + 4xJPEGE + JPEGD + 2xRGA3 + RGA2 + IEPv2 + 2xRKVENC + 2xRKVDEC + AV1D */
#define FIREFLY_PVTMCAP_DMAC_COUNT   3u          /* dmac0@fea10000, dmac1@fea30000, dmac2@fed10000 (24/24 ch) */

typedef struct FireflyPvtmCapInfo {
  uint32_t magic;                                    /* FIREFLY_PVTMCAP_MAGIC ('PVTC') */
  uint32_t ready;                                    /* 1 when 5/5 PVTM (25/25 rings) + 17/17 engines + 3/3 PL330 + TRNG + UART2 pass */

  /* 1. 5-Island 25-Ring Silicon PVTMv2 Process-Voltage-Temperature Monitors */
  uint32_t pvtm_islands_ok;                          /* 5 */
  uint32_t pvtm_island_mask;                         /* 0x1f */
  uint32_t pvtm_rings_ok;                            /* 25 */
  uint32_t pvtm_ring_mask;                           /* 0x01ffffff */
  uint32_t pvtm_island_ring0_khz[FIREFLY_PVTMCAP_ISLAND_COUNT];
  uint32_t pvtm_ring_khz[FIREFLY_PVTMCAP_RING_COUNT];/* all 25 silicon ring frequencies in kHz */
  uint32_t pvtm_min_khz;
  uint32_t pvtm_max_khz;

  /* 2. 17-Instance Heterogeneous AI & Multimedia Codec Hardware Matrix */
  uint32_t npu_rail_mv;                              /* RK8602 vdd_npu_s0 rail in mV */
  uint32_t npu_grf_con0;                             /* npu_grf@fd5a2000 + 0x0000 */
  uint32_t pmu_repair_mask;                          /* PMU + 0x0290 */
  uint32_t engines_ok;                               /* 17 */
  uint32_t engine_mask;                              /* 0x0001ffff */
  uint32_t engine_hw_id[FIREFLY_PVTMCAP_ENGINE_COUNT];

  /* 3. Complete 3/3 ARM CoreLink PL330 DMACs (24/24 Ch), TRNGv1, UART2 & Full 32/32 /dev/rk* Matrix */
  uint32_t dmac_ok;                                  /* 3 */
  uint32_t dmac_mask;                                /* 0x07 */
  uint32_t dmac_total_channels;                      /* 24 */
  uint32_t dmac_periph_id[FIREFLY_PVTMCAP_DMAC_COUNT]; /* 0x00241330 */
  uint32_t dmac_pcell_id[FIREFLY_PVTMCAP_DMAC_COUNT];  /* 0xb105f00d */
  uint32_t dmac_cr0[FIREFLY_PVTMCAP_DMAC_COUNT];
  uint32_t trng_version;                             /* 0x46bc */
  uint32_t trng_stat;                                /* TRNG + 0x0004 */
  uint32_t uart2_ucv;                                /* 0x3430322a ('402*') */
  uint32_t uart2_cpr;                                /* UART2 + 0x00f4 */
  uint32_t cdev_slot_count;                          /* 32 */
  uint32_t cdev_full32_mask;                         /* 0xffffffffu */
  uint32_t cdev_summary_phys;                        /* 0x314d0000u */

  uint64_t total_writes;
  uint32_t total_runs;
  uint32_t last_bench_us;
  uint32_t last_crc32;
} FireflyPvtmCapInfo;

typedef struct FireflyPvtmCapBenchReq {
  uint32_t iters;
  uint32_t pvtm_rings_ok;
  uint32_t engines_ok;
  uint32_t dmac_total_channels;
  uint32_t trng_version;
  uint32_t uart2_ucv;
  uint32_t cdev_full32_mask;
  uint32_t elapsed_us;
  uint32_t crc32;
} FireflyPvtmCapBenchReq;

#define FIREFLY_PVTMCAP_IOC_INFO        _IOR('V', 1, FireflyPvtmCapInfo)
#define FIREFLY_PVTMCAP_IOC_AUDIT_BENCH _IOWR('V', 2, FireflyPvtmCapBenchReq)

#ifdef KERNEL
void   firefly_pvtmcap_start(void);
void   firefly_pvtmcap_register_dev(void);
size_t firefly_pvtmcap_format(char *buf, size_t cap);
#endif

#ifdef __cplusplus
}
#endif

#endif /* FIREFLY_RK3588_PVTM_CODEC_CAP_H */

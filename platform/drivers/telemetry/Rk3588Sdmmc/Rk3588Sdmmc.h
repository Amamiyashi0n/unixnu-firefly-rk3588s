// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Sdmmc.h: Synopsys DesignWare MSHC (mmc@fe2c0000) UHS-I MicroSD Host Controller & 32-bit IDMAC Driver
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_SDMMC_MAGIC 0x53444d43u /* 'SDMC' */

typedef struct FireflySdmmcInfo {
  uint32_t magic;
  uint32_t ready;
  uint32_t verid;               /* 0x5342270a (Synopsys DWC_MSHC 2.70a) */
  uint32_t hcon;                /* 0x04c434c1 */
  uint32_t fifo_depth_words;    /* 256 words (1,024 B) */
  uint32_t card_present;        /* GPIO0_PA4 & CDETECT */
  uint32_t cdetect_reg;
  uint32_t gpio0_pa4;
  uint32_t ciu_clk_upd_ok;      /* 1 when CMD_UPD_CLK handshake succeeds */
  uint32_t fifo_test_ok;        /* 1 when 64-word hardware SRAM FIFO R/W test passes */
  uint32_t idmac_ring_ok;       /* 1 when 16-descriptor <4 GiB IDMAC DBADDR/BMOD passes */
  uint32_t dma_phys_base;       /* 0x30e10000 */
  uint32_t total_tests;
  uint32_t last_fifo_mbs;
  uint32_t last_mism;
} FireflySdmmcInfo;

typedef struct FireflySdmmcBenchReq {
  uint32_t iters;               /* 1..512 (default 128) */
  uint32_t words_tested;
  uint32_t idmac_descs;
  uint32_t elapsed_us;
  uint32_t fifo_mbs;
  uint32_t mismatches;
} FireflySdmmcBenchReq;

#define FIREFLY_SDMMC_IOC_INFO  _IOR('M', 1, FireflySdmmcInfo)
#define FIREFLY_SDMMC_IOC_BENCH _IOWR('M', 2, FireflySdmmcBenchReq)

void firefly_sdmmc_start(void);
void firefly_sdmmc_register_dev(void);
size_t firefly_sdmmc_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

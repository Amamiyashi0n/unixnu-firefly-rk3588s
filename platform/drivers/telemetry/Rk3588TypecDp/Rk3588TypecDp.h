// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588TypecDp.h: FUSB302B Type-C PD (I2C2@0x22), USBDP ComboPHY0 (0xfed80000), DP0 (0xfde50000), DW-MIPI-DSI2 (0xfde20000) & MIPI-DCPHY0/1
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_TYPECDP_MAGIC 0x54434450u /* 'TCDP' */

typedef struct FireflyTypecDpInfo {
  uint32_t magic;
  uint32_t ready;
  uint32_t fusb_dev_id;
  uint32_t fusb_switches0;
  uint32_t fusb_measure;
  uint32_t fusb_status0;
  uint32_t fusb_status1;
  uint32_t usbdp_grf_sts0;
  uint32_t usbdp_grf_sts1;
  uint32_t dp0_ver_num;      /* 0x3231312a ("211*") */
  uint32_t dp0_ver_type;     /* 0x65613038 ("ea08") */
  uint32_t dp0_id;           /* 0x900116c3 */
  uint32_t dp0_cfg1;         /* 0x0221250d */
  uint32_t dp0_cctl;
  uint32_t dsi0_version;
  uint32_t dsi0_mode_sts;
  uint32_t dsi0_core_sts;
  uint32_t dsi0_latch_ok;
  uint32_t dcphy0_reg0;
  uint32_t dcphy1_reg0;
  uint32_t total_runs;
  uint32_t last_bench_us;
} FireflyTypecDpInfo;

typedef struct FireflyTypecDpBenchReq {
  uint32_t iters;
  uint32_t completed;
  uint32_t dp0_id;
  uint32_t dsi0_version;
  uint32_t fusb_dev_id;
  uint32_t elapsed_us;
  uint32_t crc32;
} FireflyTypecDpBenchReq;

#define FIREFLY_TYPECDP_IOC_INFO  _IOR('Y', 1, FireflyTypecDpInfo)
#define FIREFLY_TYPECDP_IOC_BENCH _IOWR('Y', 2, FireflyTypecDpBenchReq)

void firefly_typecdp_start(void);
void firefly_typecdp_register_dev(void);
size_t firefly_typecdp_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

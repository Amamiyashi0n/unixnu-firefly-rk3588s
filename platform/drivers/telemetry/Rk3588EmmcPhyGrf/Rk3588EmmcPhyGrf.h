// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588EmmcPhyGrf.h: Lazy Zero-g_io_map RK3588S DWCMSHC eMMC 5.1 HS400ES & 6-Tap Strobe DLL (mmc@fe2e0000),
//                     Type-C0 SuperSpeed+ USB3.1/DP1.4 4-Lane Combo PMA/PCS PHY (phy@fed80000 + usbdpphy0_grf),
//                     10-Bank Cluster/Accelerator/Display-CSI GRF Syscon Matrix (26/26 Total SoC GRF/IOC),
//                     12-Block VI/ISP/NPU/SDMMC NoC QoS Extension (42/42 Active SoC QoS) & PWM14 Telemetry
//                     (/dev/rkemmcphy slot 26 + 29th sysctl debug.firefly_emmcphy)
#pragma once

#include <stddef.h>
#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_EMMCPHY_MAGIC          0x524b4550u /* 'RKEP' */
#define FIREFLY_EMMCPHY_GRF_BANK_COUNT 10u
#define FIREFLY_EMMCPHY_QOS_EXT_COUNT  12u
#define FIREFLY_EMMCPHY_LANE_COUNT     4u

typedef struct FireflyEmmcPhyInfo {
  uint32_t magic;                  /* FIREFLY_EMMCPHY_MAGIC ('RKEP') */
  uint32_t ready;                  /* 1 when DWCMSHC + USBDP_PHY0 + 10 GRF + 12 QoS verified */

  /* 1. Synopsys DWCMSHC eMMC 5.1 HS400ES Host & 6-Tap Strobe DLL (0xfe2e0000, passive read-only) */
  uint32_t emmc_sdhci_ver;         /* +0xfe (16-bit SDHCI host version) */
  uint32_t emmc_ver_id;            /* vendor +0x00 ('170*' 0x3137302a) */
  uint32_t emmc_ver_type;          /* vendor +0x04 */
  uint32_t emmc_vendor_ctrl;       /* vendor +0x2c (bit 0 CARD_IS_EMMC, bit 8 ENHANCED_STROBE) */
  uint32_t emmc_present_state;     /* +0x24 */
  uint32_t emmc_host_ctrl1;        /* +0x28 low8 (bus width 8-bit, ADMA2) */
  uint32_t emmc_pwr_ctrl;          /* +0x29 */
  uint32_t emmc_clk_ctrl;          /* +0x2c low16 (internal clk en/stable + card clk en) */
  uint32_t emmc_host_ctrl2;        /* +0x3e (UHS/HS400 + V4 mode) */
  uint32_t emmc_cap0;              /* +0x40 */
  uint32_t emmc_cap1;              /* +0x44 */
  uint32_t emmc_adma_addr_lo;      /* +0x58 (< 4 GiB static bounce table) */
  uint32_t emmc_bus_width_bits;    /* 8 */
  uint32_t emmc_adma2_enabled;     /* 1 */
  uint32_t emmc_hs400_es;          /* 1 when HS400 / Enhanced Strobe active */
  uint32_t dll_ctrl;               /* +0x800 */
  uint32_t dll_rxclk;              /* +0x804 */
  uint32_t dll_txclk;              /* +0x808 */
  uint32_t dll_strbin;             /* +0x80c */
  uint32_t dll_cmdout;             /* +0x810 */
  uint32_t dll_status0;            /* +0x840 (bit 8 DLL_LOCK, bit 9 TIMEOUT, bits 7:0 taps) */
  uint32_t dll_status1;            /* +0x844 */
  uint32_t dll_locked;             /* 1 when (dll_status0 & 0x300) == 0x100 */
  uint32_t dll_lock_taps;          /* calibrated master delay-line taps (dll_status0 & 0xff) */

  /* 2. Type-C0 SuperSpeed+ USB3.1/DP1.4 4-Lane Combo PMA/CMN/TRSV/PCS PHY (0xfed80000 + 0xfd5c8000) */
  uint32_t usbdp_ready;            /* 1 when CMN + 4 TRSV lanes + PCS + GRF readable */
  uint32_t usbdp_lanes_ok;         /* 4 */
  uint32_t usbdp_grf_con0;         /* 0xfd5c8000 + 0x0000 */
  uint32_t usbdp_grf_sts0;         /* 0xfd5c8000 + 0x0004 */
  uint32_t usbdp_cmn_reg0;         /* 0xfed80000 + 0x0000 */
  uint32_t usbdp_cmn_reg1;         /* 0xfed80000 + 0x00c0 */
  uint32_t usbdp_trsv_lane[FIREFLY_EMMCPHY_LANE_COUNT]; /* +0x0800, +0x0c00, +0x1000, +0x1400 */
  uint32_t usbdp_pcs_reg0;         /* 0xfed80000 + 0x4000 */
  uint32_t usbdp_crc32;

  /* 3. 10-Bank Cluster / Accelerator / Camera-Display GRF Matrix (completing 26/26 SoC GRF/IOC) */
  uint32_t grf_banks_total;        /* 10 */
  uint32_t grf_banks_ok;           /* 10 */
  uint32_t grf_ready_mask;         /* 0x3ff */
  uint32_t grf_sample[FIREFLY_EMMCPHY_GRF_BANK_COUNT];
  uint32_t grf_crc32;

  /* 4. 12-Block VI/ISP/NPU/SDMMC NoC QoS Extension (completing 42/42 Active SoC QoS) & PWM14 */
  uint32_t qos_ext_total;          /* 12 */
  uint32_t qos_ext_ok;             /* 12 */
  uint32_t qos_ext_latch_ok;       /* 1 (non-destructive QOS_BANDWIDTH latch verify on NPU0_MRO) */
  uint32_t qos_ext_prio[FIREFLY_EMMCPHY_QOS_EXT_COUNT];
  uint32_t qos_ext_mode[FIREFLY_EMMCPHY_QOS_EXT_COUNT];
  uint32_t qos_ext_crc32;
  uint32_t pwm14_period;           /* 0xfebf0024 */
  uint32_t pwm14_duty;             /* 0xfebf0028 */
  uint32_t pwm14_ctrl;             /* 0xfebf002c */

  uint64_t total_writes;
  uint32_t total_runs;
  uint32_t last_bench_us;
  uint32_t last_crc32;
} FireflyEmmcPhyInfo;

typedef struct FireflyEmmcPhyBenchReq {
  uint32_t iters;                  /* in: 1..64 */
  uint32_t emmc_dll_locked;        /* out: 1 */
  uint32_t emmc_lock_taps;         /* out: > 0 */
  uint32_t emmc_bus_width_bits;    /* out: 8 */
  uint32_t usbdp_lanes_ok;         /* out: 4 */
  uint32_t grf_banks_ok;           /* out: 10 */
  uint32_t qos_ext_ok;             /* out: 12 */
  uint32_t qos_ext_latch_ok;       /* out: 1 */
  uint32_t elapsed_us;             /* out */
  uint32_t crc32;                  /* out */
} FireflyEmmcPhyBenchReq;

#define FIREFLY_EMMCPHY_IOC_INFO        _IOR('E', 1, FireflyEmmcPhyInfo)
#define FIREFLY_EMMCPHY_IOC_AUDIT_BENCH _IOWR('E', 2, FireflyEmmcPhyBenchReq)

void   firefly_emmcphy_register_dev(void);
void   firefly_emmcphy_start(void);
size_t firefly_emmcphy_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588VoDphyClk.h: Probe 266 Display/Video Output GRF Syscons (vop_grf/vo0_grf/vo1_grf -> 29/29 Non-Secure GRF/IOC),
//                    Dual Physical MIPI CSI-2 D-PHY Hardware Receivers (csi2-dphy0..1-hw @ 0xfedc0000/0xfedc8000),
//                    4-Ch SYS_GRF I2S MCLKOUT Gates (0xfd58c318), 20 Non-HDCP Top-CRU Clock-Gate-Links & PWM14 Latch
//                    (/dev/rkvodphy 0666 slot 28, 31st sysctl debug.firefly_vodphy, 0 B g_io_map & 0 B kernel growth)

#ifndef FIREFLY_RK3588_VO_DPHY_CLK_H
#define FIREFLY_RK3588_VO_DPHY_CLK_H

#include <stdint.h>
#include <stddef.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_VODPHY_MAGIC            0x564f4450u /* 'VODP' */
#define FIREFLY_VODPHY_VO_GRF_COUNT     3u          /* vop_grf, vo0_grf, vo1_grf -> completes 29/29 NS GRF/IOC */
#define FIREFLY_VODPHY_CSIDPHY_COUNT    2u          /* csi2-dphy0-hw, csi2-dphy1-hw -> completes 2/2 CSI2 D-PHY */
#define FIREFLY_VODPHY_MCLKOUT_COUNT    4u          /* mclkout-i2s0..3 @ SYS_GRF + 0x0318 */
#define FIREFLY_VODPHY_GATE_LINK_COUNT  20u         /* 20/20 non-HDCP rockchip,rk3588-clock-gate-link */

typedef struct FireflyVoDphyInfo {
  uint32_t magic;                /* FIREFLY_VODPHY_MAGIC */
  uint32_t ready;                /* 1 when all VO GRFs, CSI2 D-PHYs, gate-links & PWM14 pass */

  /* 1. Remaining 3/3 Non-Secure Display/VO GRF Syscon Banks (0xfd5a4000..0xfd5a80ff -> 29/29 Total GRF/IOC) */
  uint32_t vo_grf_ok;            /* 3 (vop_grf, vo0_grf, vo1_grf) */
  uint32_t vo_grf_mask;          /* 0x07 */
  uint32_t total_ns_grf_banks;   /* 29 (16 NocQos + 10 EmmcPhyGrf + 3 VoDphyClk) */
  uint32_t vo_grf_sample[FIREFLY_VODPHY_VO_GRF_COUNT];
  uint32_t vo_grf_crc32;

  /* 2. Dual Physical MIPI CSI-2 D-PHY Hardware Receivers (0xfedc0000 & 0xfedc8000) + CSIDPHY0..1_GRF */
  uint32_t csidphy_ok;           /* 2 */
  uint32_t csidphy_mask;         /* 0x03 */
  uint32_t csidphy_ctrl[FIREFLY_VODPHY_CSIDPHY_COUNT];
  uint32_t csidphy_clk_lane[FIREFLY_VODPHY_CSIDPHY_COUNT];
  uint32_t csidphy_data_lane[FIREFLY_VODPHY_CSIDPHY_COUNT];
  uint32_t csidphy_grf_con0[FIREFLY_VODPHY_CSIDPHY_COUNT];

  /* 3. 4-Ch SYS_GRF I2S MCLKOUT Gates (0xfd58c318) & 20/20 Non-HDCP Top-CRU Clock-Gate-Links */
  uint32_t sys_grf_mclkout_raw;  /* raw word at 0xfd58c318 */
  uint32_t i2s_mclkout_count;    /* 4 (i2s0..3_mclkout_to_io) */
  uint32_t i2s_mclkout_en_mask;  /* bits [3:0] active-low (0=enabled -> inverted mask) */
  uint32_t gate_links_total;     /* 20 */
  uint32_t gate_links_ungated;   /* <= 20 */
  uint32_t gate_links_mask;      /* 20-bit ungated bitmap */
  uint32_t gate_links_crc32;

  /* 4. Non-Destructive PWM14 (pwm3 ch2 @ 0xfebf0020) Hardware Register Latch Verification */
  uint32_t pwm14_version;
  uint32_t pwm14_period;
  uint32_t pwm14_duty;
  uint32_t pwm14_latch_ok;       /* 1 */

  uint64_t total_writes;
  uint32_t total_runs;
  uint32_t last_bench_us;
  uint32_t last_crc32;
} FireflyVoDphyInfo;

typedef struct FireflyVoDphyBenchReq {
  uint32_t iters;                /* in: benchmark iterations (1..64, default 8) */
  uint32_t vo_grf_ok;            /* out: 3 */
  uint32_t total_ns_grf_banks;   /* out: 29 */
  uint32_t csidphy_ok;           /* out: 2 */
  uint32_t csidphy_mask;         /* out: 0x03 */
  uint32_t gate_links_total;     /* out: 20 */
  uint32_t gate_links_ungated;   /* out */
  uint32_t pwm14_latch_ok;       /* out: 1 */
  uint32_t elapsed_us;           /* out */
  uint32_t crc32;                /* out */
} FireflyVoDphyBenchReq;

#define FIREFLY_VODPHY_IOC_INFO        _IOR('V', 1, FireflyVoDphyInfo)
#define FIREFLY_VODPHY_IOC_AUDIT_BENCH _IOWR('V', 2, FireflyVoDphyBenchReq)

void   firefly_vodphy_start(void);
void   firefly_vodphy_register_dev(void);
size_t firefly_vodphy_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

#endif /* FIREFLY_RK3588_VO_DPHY_CLK_H */

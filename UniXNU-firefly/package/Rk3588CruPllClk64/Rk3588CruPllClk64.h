// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588CruPllClk64.h: Probe 273 36th /dev/rk* Kernel Driver (64-Bit Dual-Arena 36/36 Matrix)
// 6-PLL Fractional/Integer Synthesizer (V0PLL, AUPLL, CPLL, GPLL, NPLL, PPLL),
// 6-Domain SCMI Firmware Clock Tree (CPUL, DSU, CPUB01, CPUB23, GPU, NPU),
// 8-Domain Multi-CRU/Cluster-GRF/PMU2-BISR/HDPTX Clock-Reset Topology &
// 64-Bit 0xfffffffffULL Dual-Arena /dev/rk* Matrix (/dev/rkcrupll64 0666 slot 35 @ 0x3150c000,
// cdevsw major 0x3d minor-1 mux, 38th sysctl debug.firefly_crupll64, 0 B Mach-O segment growth)

#ifndef FIREFLY_RK3588_CRU_PLL_CLK64_H
#define FIREFLY_RK3588_CRU_PLL_CLK64_H

#include <stdint.h>
#include <stddef.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_CRUPLL64_MAGIC      0x43503634u /* 'CP64' */
#define FIREFLY_CRUPLL64_PLL_COUNT  6u          /* V0PLL, AUPLL, CPLL, GPLL, NPLL, PPLL */
#define FIREFLY_CRUPLL64_SCMI_COUNT 6u          /* CPUL, DSU, CPUB01, CPUB23, GPU, NPU */
#define FIREFLY_CRUPLL64_TOPO_COUNT 8u          /* TopCRU, PhpCru, Pmu1Cru, Lit/B0/B1/DsuGRF, HdptxPmu2 */

typedef struct FireflyCruPll64Info {
  uint32_t magic;            /* FIREFLY_CRUPLL64_MAGIC ('CP64') */
  uint32_t ready;            /* 1 when 6/6 pll + 6/6 scmi + 8/8 topo pass */

  /* 1. 6-PLL Top-CRU & PHPTOPCRU Fractional/Integer Synthesizer */
  uint32_t pll_ok;           /* 6 */
  uint32_t pll_lock_mask;    /* 0x3f */
  uint32_t pll_mhz[FIREFLY_CRUPLL64_PLL_COUNT];  /* V0, AU, C, G, N, P PLL in MHz */
  uint32_t pll_con0[FIREFLY_CRUPLL64_PLL_COUNT]; /* raw PLL_CON0 words */
  uint32_t cru_mode_con00;   /* Top CRU + 0x0280 */

  /* 2. 6-Domain ARM SCMI Clock Protocol Live Frequency Tree */
  uint32_t scmi_ok;          /* 6 */
  uint32_t scmi_mask;        /* 0x3f */
  uint32_t scmi_mhz[FIREFLY_CRUPLL64_SCMI_COUNT]; /* CPUL, DSU, B01, B23, GPU, NPU MHz */

  /* 3. 8-Domain Multi-CRU / 78-Bank Gate-Reset / 4-Cluster GRF / PMU2 / HDPTX Topology */
  uint32_t topo_ok;          /* 8 */
  uint32_t topo_mask;        /* 0xff */
  uint32_t cru_gate_banks;   /* 78 */
  uint32_t cru_ungated_clks; /* out of 1248 */
  uint32_t cru_deassert_rsts;/* out of 1248 */
  uint32_t cru_link_mask;    /* 0xfffff (20/20 non-HDCP clock-gate-link) */
  uint32_t pmu1cru_clksel0;  /* PMU1CRU @ 0xfd7f0000 + 0x0300 */
  uint32_t clus_grf_reg[4];  /* LITCORE, BIGCORE0, BIGCORE1, DSU GRF +0x00 */
  uint32_t pmu2_bisr_status; /* PMU2 @ 0xfd8d8000 + 0x0290 */
  uint32_t hdptx_grf_status; /* HDPTXPHY0_GRF @ 0xfd5e0000 + 0x0080 */

  uint32_t cdev_slot_count;  /* 36 */
  uint32_t cdev_slot_id;     /* 35 (FIREFLY_CDEV_SLOT_CRUPLL64) */
  uint32_t cdev_slot_phys;   /* 0x3150c000u */
  uint32_t cdev_arena0_phys; /* 0x31400000u */
  uint32_t cdev_arena1_phys; /* 0x31500000u */
  uint32_t cdev_summary_phys;/* 0x314d0000u */
  uint64_t cdev_full64_mask; /* 0x0000000fffffffffULL */

  uint64_t total_writes;
  uint32_t total_runs;
  uint32_t last_bench_us;
  uint32_t last_crc32;
} FireflyCruPll64Info;

typedef struct FireflyCruPll64BenchReq {
  uint32_t iters;
  uint32_t pll_ok;
  uint32_t scmi_ok;
  uint32_t topo_ok;
  uint32_t cdev_slot_count;
  uint64_t cdev_full64_mask;
  uint32_t elapsed_us;
  uint32_t crc32;
} FireflyCruPll64BenchReq;

#define FIREFLY_CRUPLL64_IOC_INFO        _IOR('K', 1, FireflyCruPll64Info)
#define FIREFLY_CRUPLL64_IOC_AUDIT_BENCH _IOWR('K', 2, FireflyCruPll64BenchReq)

#ifdef KERNEL
void   firefly_crupll64_start(void);
void   firefly_crupll64_register_dev(void);
size_t firefly_crupll64_format(char *buf, size_t cap);
#endif

#ifdef __cplusplus
}
#endif

#endif /* FIREFLY_RK3588_CRU_PLL_CLK64_H */

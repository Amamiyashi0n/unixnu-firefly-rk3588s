// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588GicPinPhy.h: RK3588S ARM GIC-600 (gic@fe600000 GICD + 5 Online GICR Redistributors),
//                    Full 5-Bank 160-Pin GPIO0..4 + 8-Subbank IOC@fd5f0000 Pinmux/Electrical Matrix,
//                    5/5 Enabled rockchip,clk-out MCLKOUT, 3/3 Enabled USB2PHY & 2/2 Enabled Naneng CombPHY
//                    (/dev/rkgicphy slot 25 + 28th sysctl debug.firefly_gicphy)
#pragma once

#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_GICPHY_MAGIC          0x524b4750u /* 'RKGP' */
#define FIREFLY_GIC_MAX_CPUS          8u
#define FIREFLY_GPIO_BANK_COUNT       5u
#define FIREFLY_GPIO_PIN_COUNT        160u
#define FIREFLY_IOC_SUBBANK_COUNT     8u
#define FIREFLY_U2PHY_ENABLED_COUNT   3u
#define FIREFLY_COMBPHY_ENABLED_COUNT 2u
#define FIREFLY_MCLKOUT_COUNT         5u

typedef struct FireflyGicRedistEntry {
  uint32_t cpu_id;
  uint32_t mpidr;
  uint32_t online;
  uint32_t gicr_waker;
  uint32_t sgi_isenabler0;
  uint32_t sgi_igroupr0;
  uint32_t routed_spis;
  uint32_t reserved;
} FireflyGicRedistEntry;

typedef struct FireflyGpioBankSummary {
  uint32_t phys_base;
  uint32_t ver_id;
  uint32_t dr;
  uint32_t ddr;
  uint32_t ext_port;
  uint32_t int_en;
  uint16_t gpio_func_pins;
  uint16_t alt_func_pins;
  uint16_t pullup_pins;
  uint16_t pulldown_pins;
} FireflyGpioBankSummary;

typedef struct FireflyGicPinPhyInfo {
  uint32_t magic;                  /* FIREFLY_GICPHY_MAGIC ('RKGP') */
  uint32_t ready;                  /* 1 when GIC-600 + 160-pin GPIO/IOC + 3 USB2PHY + 2 CombPHY verified */
  uint32_t gicd_ctlr;              /* GICD + 0x0000 */
  uint32_t gicd_typer;             /* GICD + 0x0004 */
  uint32_t gicd_iidr;              /* GICD + 0x0008 (ARM 0x43b GIC-600) */
  uint32_t gicd_pidr2;             /* GICD + 0xffe8 (ArchRev bits[7:4] == 3) */
  uint32_t gicd_arch_rev;          /* 3 = ARM GICv3 */
  uint32_t gicd_intids_total;      /* ((typer & 0x1f) + 1) * 32 */
  uint32_t gicd_spis_enabled;      /* enabled SPIs across GICD_ISENABLER1..30 */
  uint32_t gicd_spis_group1;       /* Group-1 NS SPIs across GICD_IGROUPR1..30 */
  uint32_t gicd_spis_pending;      /* pending SPIs across GICD_ISPENDR1..30 */
  uint32_t gicd_spis_active;       /* active SPIs across GICD_ISACTIVER1..30 */
  uint32_t gicr_online_cpus;       /* 5 online CPUs (cpumask=0x1f) */
  uint32_t gicr_online_mask;       /* bitmask of online CPUs (0x1f) */
  uint32_t gicr_awake_mask;        /* bitmask of online CPUs with GICR_WAKER awake (0x1f) */
  uint32_t boot_mpidr;             /* boot CPU MPIDR affinity */
  FireflyGicRedistEntry redists[FIREFLY_GIC_MAX_CPUS];

  uint32_t gpio_banks_ok;          /* 5 (all ver_id == 0x0101157c) */
  uint32_t pins_total;             /* 160 (5 x 32) */
  uint32_t pins_gpio_func;         /* iomux == 0 */
  uint32_t pins_alt_func;          /* iomux in 1..15 */
  uint32_t pins_output_dir;        /* DDR bit == 1 */
  uint32_t pins_input_dir;         /* DDR bit == 0 */
  uint32_t pins_high_level;        /* EXT_PORT bit == 1 */
  uint32_t pins_int_enabled;       /* INT_EN bit == 1 */
  uint32_t pins_pull_up;           /* pull == 1 */
  uint32_t pins_pull_down;         /* pull == 2 */
  uint32_t pins_pull_none;         /* pull == 0 or 3 */
  uint32_t ioc_subbanks_ok;        /* 8 (PMU1/PMU2/BUS/VCCIO1_4/VCCIO3_5/VCCIO2/VCCIO6/EMMC) */
  uint32_t ioc_matrix_crc32;       /* CRC32 across all 160 pin mux+electrical descriptors */
  uint32_t mclkout_nodes_total;    /* 5 enabled rockchip,clk-out nodes */
  uint32_t mclkout_sys_grf_0318;   /* sys_grf + 0x0318 */
  uint32_t mclkout_pmu1_grf_0000;  /* pmu1_grf + 0x0000 */
  FireflyGpioBankSummary gpio_banks[FIREFLY_GPIO_BANK_COUNT];
  uint8_t  pin_iomux[FIREFLY_GPIO_PIN_COUNT];
  uint8_t  pin_elec[FIREFLY_GPIO_PIN_COUNT];

  uint32_t u2phy_enabled_total;    /* 3 (u2phy0, u2phy2, u2phy3) */
  uint32_t u2phy_ready_mask;       /* 0x7 */
  uint32_t u2phy_con0[FIREFLY_U2PHY_ENABLED_COUNT];
  uint32_t u2phy_con1[FIREFLY_U2PHY_ENABLED_COUNT];
  uint32_t combphy_enabled_total;  /* 2 (combphy0_ps, combphy2_psu) */
  uint32_t combphy_ready_mask;     /* 0x3 */
  uint32_t combphy_pipe_con0[FIREFLY_COMBPHY_ENABLED_COUNT];
  uint32_t combphy_pipe_status[FIREFLY_COMBPHY_ENABLED_COUNT];
  uint32_t combphy_reg05[FIREFLY_COMBPHY_ENABLED_COUNT];
  uint32_t combphy_reg1f[FIREFLY_COMBPHY_ENABLED_COUNT];

  uint32_t total_runs;
  uint32_t total_iov_writes;
  uint32_t last_bench_us;
  uint32_t last_crc32;
} FireflyGicPinPhyInfo;

typedef struct FireflyGicPinPhyBenchReq {
  uint32_t iters;              /* in: 1..64 */
  uint32_t gicd_arch_rev;      /* out: 3 */
  uint32_t gicd_spis_enabled;  /* out: >= 4 */
  uint32_t gicr_online_cpus;   /* out: 5 */
  uint32_t gpio_banks_ok;      /* out: 5 */
  uint32_t pins_audited;       /* out: 160 */
  uint32_t ioc_subbanks_ok;    /* out: 8 */
  uint32_t u2phy_ready_mask;   /* out: 0x7 */
  uint32_t combphy_ready_mask; /* out: 0x3 */
  uint32_t elapsed_us;         /* out */
  uint32_t crc32;              /* out */
} FireflyGicPinPhyBenchReq;

#define FIREFLY_GICPHY_IOC_INFO        _IOR('G', 1, FireflyGicPinPhyInfo)
#define FIREFLY_GICPHY_IOC_AUDIT_BENCH _IOWR('G', 2, FireflyGicPinPhyBenchReq)

#ifdef __cplusplus
}
#endif

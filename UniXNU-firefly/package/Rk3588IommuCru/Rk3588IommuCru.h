// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588IommuCru.h: Lazy Zero-g_io_map RK3588S 19-Node (28-Port) Hardware IOMMU Matrix,
//                   Live 2-Level DTE->PTE IOVA Walk & TLB Shootdown (iommu@fdce0800),
//                   Samsung HDPTX HDMI0 2.1 PHY Lock Audit & 6-PLL Top CRU / PHPTOPCRU Synthesizer
#pragma once

#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_IOMMU_MAGIC          0x524b4d4du /* 'RKMM' */
#define FIREFLY_IOMMU_NODE_COUNT     19u
#define FIREFLY_IOMMU_PORT_COUNT     28u
#define FIREFLY_CRU_HW_PLL_COUNT     6u
#define FIREFLY_CRU_SCMI_CLK_COUNT   6u
#define FIREFLY_IOMMU_PT_PHYS_BASE   0x31480000u
#define FIREFLY_IOMMU_PT_PHYS_BYTES  0x00040000u /* 256 KiB <4 GiB WC carveout */

typedef struct FireflyIommuPortSnap {
  uint32_t phys_base;   /* e.g. 0xfdab9000..0xfdd97f00 */
  uint8_t  node_idx;    /* 0..18 */
  uint8_t  arch_kind;   /* 2 = rockchip,iommu-v2, 3 = rockchip,iommu-av1 */
  uint8_t  powered_on;  /* 1 = SYS_PMU + CRU gates open */
  uint8_t  paging_on;   /* 1 = active translation enabled */
  uint32_t dte_reg;     /* MMU_DTE_ADDR (+0x00) or AV1 MMU base */
  uint32_t status_reg;  /* MMU_STATUS (+0x04) or AV1 MMU config */
  uint32_t gating_reg;  /* MMU_AUTO_GATING (+0x24) or AV1 MMU status */
} FireflyIommuPortSnap;

typedef struct FireflyCruPllSnap {
  char     name[8];     /* V0PLL, AUPLL, CPLL, GPLL, NPLL, PPLL */
  uint32_t phys_reg;    /* MMIO register base */
  uint32_t mode;        /* 0=SLOW(24MHz), 1=NORMAL, 2=DEEP */
  uint32_t locked;      /* CON6[15] == 1 */
  uint32_t fbdiv_m;     /* CON0[9:0] */
  uint32_t prediv_p;    /* CON1[5:0] */
  uint32_t postdiv_s;   /* CON1[8:6] */
  uint32_t frac_k;      /* CON2[15:0] */
  uint64_t rate_hz;     /* synthesized frequency from 24 MHz crystal */
} FireflyCruPllSnap;

typedef struct FireflyIommuCruInfo {
  uint32_t magic;              /* FIREFLY_IOMMU_MAGIC */
  uint32_t ready;              /* 1 when initialized */
  uint32_t nodes_total;        /* 19 enabled DTS IOMMU nodes */
  uint32_t nodes_online;       /* powered & audited IOMMU nodes (up to 19) */
  uint32_t ports_total;        /* 28 MMU register ports */
  uint32_t ports_online;       /* powered & audited MMU ports (up to 28) */
  uint32_t ports_paging_on;    /* ports with active paging bit */
  uint32_t pt_carveout_phys;   /* 0x31480000 */
  uint32_t rkcif_dte_phys;     /* 0x31480000 */
  uint32_t rkcif_mmu_status0;  /* 0xfdce0800 MMU_STATUS */
  uint32_t rkcif_mmu_status1;  /* 0xfdce0900 MMU_STATUS */
  uint32_t rkcif_walk_pages;   /* 48 verified 2-level DTE->PTE pages */
  uint32_t rkcif_walk_ok;      /* 1 when all 48 pages + TLB zaps pass */
  uint32_t rkcif_ctrl_reg;     /* rkcif@fdce0000 +0x00 */
  uint32_t rkvdec_ccu_reg;     /* rkvdec-ccu@fdc30000 +0x00 */
  uint32_t hdptx_grf_con0;     /* hdptxphy0_grf@fd5e0000 +0x00 */
  uint32_t hdptx_grf_status;   /* hdptxphy0_grf@fd5e0000 +0x80 (0xf == locked & ready) */
  uint32_t hdptx_cmn_reg0008;  /* hdmiphy@fed60000 +0x20 */
  uint32_t hdptx_ready;        /* 1 when (hdptx_grf_status & 0xf) == 0xf */
  uint32_t cru_mode_con00;     /* CRU@fd7c0000 +0x280 */
  uint32_t pll_locked_mask;    /* 6-bit lock mask (0x3f == all 6 HW PLLs locked) */
  FireflyCruPllSnap    plls[FIREFLY_CRU_HW_PLL_COUNT];
  uint64_t             scmi_hz[FIREFLY_CRU_SCMI_CLK_COUNT]; /* CPUL, DSU, CPUB01, CPUB23, GPU, NPU */
  FireflyIommuPortSnap ports[FIREFLY_IOMMU_PORT_COUNT];
  uint32_t total_runs;
  uint32_t last_bench_us;
  uint32_t last_crc32;
} FireflyIommuCruInfo;

typedef struct FireflyIommuWalkReq {
  uint32_t iters;         /* input: iterations (1..64) */
  uint32_t wake_all;      /* input: 1 = wake sleeping domains for 19/19 full silicon audit */
  uint32_t nodes_online;  /* output: online IOMMU nodes */
  uint32_t ports_online;  /* output: online MMU ports */
  uint32_t walk_pages_ok; /* output: 48 * iters verified IOVA translations */
  uint32_t tlb_zaps;      /* output: hardware ZAP_CACHE + ZAP_ONE_LINE count */
  uint32_t pll_lock_mask; /* output: 0x3f when all 6 CRU/PHPTOPCRU PLLs locked */
  uint32_t hdptx_status;  /* output: GRF_HDPTX_STATUS */
  uint32_t elapsed_us;    /* output: benchmark wall time in us */
  uint32_t crc32;         /* output: deterministic hardware register + PTE walk digest */
} FireflyIommuWalkReq;

#define FIREFLY_IOMMU_IOC_INFO       _IOR('M', 1, FireflyIommuCruInfo)
#define FIREFLY_IOMMU_IOC_WALK_BENCH _IOWR('M', 2, FireflyIommuWalkReq)

#ifdef __cplusplus
}
#endif

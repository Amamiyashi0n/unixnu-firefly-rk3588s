// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Iep.h: RK3588S IEPv2 (iep@fdbb0000 + iep_mmu@fdbb0800) Hardware Video
//              Deinterlacer (EEDI / MEMC I5O2), Comb/Pulldown Detector & NV12 Post-Processor
#pragma once
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_IEP_MAGIC 0x49455032u /* 'IEP2' */

enum FireflyIepDilMode {
  FIREFLY_IEP_DIL_DISABLE = 0,
  FIREFLY_IEP_DIL_I5O2    = 1, /* 5-field motion-compensated temporal -> 2 progressive frames */
  FIREFLY_IEP_DIL_I5O1T   = 2, /* 5-field motion-compensated -> top frame */
  FIREFLY_IEP_DIL_I5O1B   = 3, /* 5-field motion-compensated -> bottom frame */
  FIREFLY_IEP_DIL_I2O2    = 4, /* 2-field temporal -> 2 progressive frames */
  FIREFLY_IEP_DIL_I1O1T   = 5, /* 1-field EEDI spatial edge-directed -> top frame */
  FIREFLY_IEP_DIL_I1O1B   = 6, /* 1-field EEDI spatial edge-directed -> bottom frame */
  FIREFLY_IEP_DIL_PD      = 7, /* 3:2 pulldown weave reconstruction */
  FIREFLY_IEP_DIL_BYPASS  = 8, /* pure hardware NV12 DMA pass-through */
  FIREFLY_IEP_DIL_DECT    = 9  /* field-order / comb / pulldown detection */
};

typedef struct FireflyIepInfo {
  uint32_t magic;
  uint32_t ready;
  uint32_t mmu_status;      /* iep_mmu@fdbb0800 DTE/paging status (0x19) */
  uint32_t clk_mhz;         /* 594 MHz clk_iep2p0_core (GPLL / 2) */
  uint32_t boot_pass_mask;  /* bit0=BYPASS, bit1=I1O1T EEDI, bit2=I5O2 MEMC (0x7) */
  uint32_t hw_frm_cnt;      /* IEP2_REG_DBG_FRM_CNT (0x0058) */
  uint32_t dma_phys_base;   /* 0x30c00000 */
  uint32_t dma_phys_size;   /* 0x00100000 */
  uint32_t total_jobs;
  uint32_t last_bypass_mpix;
  uint32_t last_eedi_mpix;
  uint32_t last_memc_mpix;
} FireflyIepInfo;

typedef struct FireflyIepProcReq {
  uint32_t dil_mode;        /* in: FireflyIepDilMode */
  uint32_t field_order;     /* in: 0=TFF, 1=BFF */
  uint32_t width;           /* in/out: multiple of 16 (default 256) */
  uint32_t height;          /* in/out: multiple of 4 (default 256) */
  uint32_t eedi_thr0;       /* in: 0 -> default 12 */
  uint32_t irq_status;      /* out: IEP2_REG_INT_STS (0x1 = FRM_DONE) */
  uint32_t elapsed_us;      /* out: hardware execution microseconds */
  uint32_t out_bytes;       /* out: staged NV12 bytes (1x or 2x frame for I5O2/I2O2) */
  uint32_t out_comb_cnt;    /* out: IEP2_REG_RO_COMB_CNT */
  uint32_t ff_gradt_tcnt;   /* out: IEP2_REG_RO_FF_GRADT_TCNT */
  uint32_t ff_gradt_bcnt;   /* out: IEP2_REG_RO_FF_GRADT_BCNT */
  uint32_t pd_tcnt;         /* out: IEP2_REG_RO_PD_TCNT */
  uint32_t pd_bcnt;         /* out: IEP2_REG_RO_PD_BCNT */
  uint32_t mv_hist_sum;     /* out: sum of 56-bin hardware motion-vector histogram */
  uint32_t mv_zero_bin;     /* out: zero-motion bin (mv_hist[28]) */
  uint32_t mv_peak_bin;     /* out: dominant motion-vector bin index (0..55) */
} FireflyIepProcReq;

typedef struct FireflyIepBenchReq {
  uint32_t dil_mode;        /* in: BYPASS(8), I1O1T(5), or I5O2(1) */
  uint32_t width;           /* in/out: default 256 */
  uint32_t height;          /* in/out: default 256 */
  uint32_t iterations;      /* in/out: hardware passes (1..2048) */
  uint32_t elapsed_us;      /* out: wall-clock microseconds */
  uint32_t errors;          /* out: bus/timeout/IRQ errors */
  uint32_t mpix_s;          /* out: output megapixels/sec */
  uint32_t bw_mbs;          /* out: AXI read+write MiB/s */
  uint64_t out_frames;      /* out: reconstructed progressive frames (2x iters for I5O2/I2O2) */
  uint64_t total_pixels;    /* out: total output pixels */
  uint64_t total_bytes;     /* out: total AXI YUV + MV/MD bytes transferred */
} FireflyIepBenchReq;

#define FIREFLY_IEP_IOC_INFO    (0x40000000UL | ((sizeof(FireflyIepInfo) & 0x1fffUL) << 16) | ('I' << 8) | 1UL)
#define FIREFLY_IEP_IOC_PROCESS (0xc0000000UL | ((sizeof(FireflyIepProcReq) & 0x1fffUL) << 16) | ('I' << 8) | 2UL)
#define FIREFLY_IEP_IOC_BENCH   (0xc0000000UL | ((sizeof(FireflyIepBenchReq) & 0x1fffUL) << 16) | ('I' << 8) | 3UL)

void firefly_iep_start(void);
void firefly_iep_register_dev(void);
unsigned long firefly_iep_format(char *buf, unsigned long cap);

#ifdef __cplusplus
}
#endif

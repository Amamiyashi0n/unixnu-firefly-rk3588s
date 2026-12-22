// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Av1d.h: RK3588S Dedicated Hardware AV1 Video Decoder Driver
//               (av1d@fdc70000 VeriSilicon VPU981 + cache@fdc80000 + av1d_mmu@fdca0000 on PD_AV1,
//                AV1 Main Profile @ L5.1 8-bit 4:2:0: 256x256, 640x360, 1920x1080 & 4K Ultra-HD 3840x2160 GOP4)
#pragma once
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_AV1D_MAGIC 0x41563144u /* 'AV1D' */

enum FireflyAv1dResMode {
  FIREFLY_AV1D_RES_256x256   = 0,
  FIREFLY_AV1D_RES_640x360   = 1,
  FIREFLY_AV1D_RES_1920x1080 = 2,
  FIREFLY_AV1D_RES_3840x2160     = 3,
  FIREFLY_AV1D_RES_10B_1920x1080 = 4,
  FIREFLY_AV1D_RES_10B_3840x2160 = 5
};

#define FIREFLY_AV1D_PACK_GOP(gop_idx) ((uint32_t)(gop_idx) & 0xffffu)

typedef struct FireflyAv1dInfo {
  uint32_t magic;
  uint32_t ready;
  uint32_t clk_mhz;
  uint32_t hw_id;
  uint32_t hw_build_id;
  uint32_t hw_syn_id;
  uint32_t mmu_cfg;
  uint32_t boot_pass_mask;   /* 0xf = 256p + 360p + 1080p GOP4 + 2160p 4K GOP4 armed */
  uint32_t dma_phys_base;    /* 0x32000000 */
  uint32_t dma_phys_size;    /* 0x06000000 (96 MiB WC + 20 MiB WB stage @ 0x2e800000, 0 B IOMalloc) */
  uint32_t total_frames;
  uint32_t last_fps_x10;
  uint32_t last_mpix_s;
} FireflyAv1dInfo;

typedef struct FireflyAv1dDecodeReq {
  uint32_t flags;
  uint32_t res_mode;
  uint32_t in_bytes;
  uint32_t width;
  uint32_t height;
  uint32_t irq_status;
  uint32_t elapsed_us;
  uint32_t axi_rd_words;
  uint32_t axi_wr_words;
  uint32_t pkt_bytes;
  uint32_t out_nv12_bytes;
} FireflyAv1dDecodeReq;

typedef struct FireflyAv1dBenchReq {
  uint32_t res_mode;
  uint32_t gop_len;
  uint32_t in_bytes;
  uint32_t frames;
  uint32_t total_frames;
  uint32_t elapsed_us;
  uint32_t errors;
  uint32_t fps_x10;
  uint32_t mpix_s;
  uint64_t total_pixels;
  uint64_t total_axi_words;
} FireflyAv1dBenchReq;

#define FIREFLY_AV1D_IOC_INFO   (0x40000000UL | ((sizeof(FireflyAv1dInfo) & 0x1fffUL) << 16) | ('A' << 8) | 1UL)
#define FIREFLY_AV1D_IOC_DECODE (0xc0000000UL | ((sizeof(FireflyAv1dDecodeReq) & 0x1fffUL) << 16) | ('A' << 8) | 2UL)
#define FIREFLY_AV1D_IOC_BENCH  (0xc0000000UL | ((sizeof(FireflyAv1dBenchReq) & 0x1fffUL) << 16) | ('A' << 8) | 3UL)

void firefly_av1d_start(void);
void firefly_av1d_register_dev(void);
unsigned long firefly_av1d_format(char *buf, unsigned long cap);

#ifdef __cplusplus
}
#endif

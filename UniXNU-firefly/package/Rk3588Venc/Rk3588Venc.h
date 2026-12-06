// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Venc.h: RK3588S Dual-Core RKVENC v2 / VEPU580 (rkvenc0@fdbd0000 + rkvenc1@fdbe0000)
//               Hardware H.264/AVC High@L5.1 & HEVC/H.265 Main@L5.1 Video Encoder Driver
//               (256x256, 640x360, Full-HD 1920x1080, 4K Ultra-HD 3840x2160 & Multi-Frame IDR+P GOP)
#pragma once
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_VENC_MAGIC 0x56454e32u /* 'VEN2' */

enum FireflyVencResMode {
  FIREFLY_VENC_RES_256x256        = 0, /* 256x256 NV12, H.264/AVC High@L4.0 CABAC 8x8DCT QP=20 */
  FIREFLY_VENC_RES_640x360        = 1, /* 640x360 NV12, H.264/AVC High@L4.0 16:9 360p QP=20 */
  FIREFLY_VENC_RES_HEVC_256x256   = 2, /* 256x256 NV12, HEVC/H.265 Main@L4.0 CTU64 SAO QP=20 */
  FIREFLY_VENC_RES_HEVC_640x360   = 3, /* 640x360 NV12, HEVC/H.265 Main@L4.0 16:9 360p QP=20 */
  FIREFLY_VENC_RES_1920x1080      = 4, /* 1920x1080 NV12, H.264/AVC High@L4.0 Full-HD 1080p (IDR + P GOP) */
  FIREFLY_VENC_RES_HEVC_1920x1080 = 5, /* 1920x1080 NV12, HEVC/H.265 Main@L4.0 Full-HD 1080p (IDR + P GOP) */
  FIREFLY_VENC_RES_3840x2160      = 6, /* 3840x2160 NV12, H.264/AVC High@L5.1 4K Ultra-HD (IDR + P GOP) */
  FIREFLY_VENC_RES_HEVC_3840x2160 = 7  /* 3840x2160 NV12, HEVC/H.265 Main@L5.1 4K Ultra-HD (IDR + P GOP) */
};

#define FIREFLY_VENC_PACK_CORE_GOP(core, gop_idx) (((uint32_t)(core) & 1u) | (((uint32_t)(gop_idx) & 0xffffu) << 16))
#define FIREFLY_VENC_BENCH_GOP_FLAG 0x100u

typedef struct FireflyVencInfo {
  uint32_t magic;
  uint32_t ready;
  uint32_t core_mask;        /* 0x3 = rkvenc0 + rkvenc1 online */
  uint32_t clk_mhz;          /* 594 MHz (GPLL / 2) */
  uint32_t hw_version[2];    /* 0x0000 VERSION reg on core0 & core1 */
  uint32_t mmu_status[4];    /* rkvenc0_mmu0/1 + rkvenc1_mmu0/1 status */
  uint32_t boot_pass_mask;   /* 0xfff = 256/360/1080p/2160p IDR+P H.264 & HEVC self-tests passed */
  uint32_t dma_phys_base;    /* 0x18000000 */
  uint32_t dma_phys_size;    /* 0x08000000 (128 MiB WC + 20 MiB WB stage @ 0x2c000000, 0 B IOMalloc) */
  uint32_t total_frames;
  uint32_t last_1c_fps_x10;
  uint32_t last_2c_fps_x10;
  uint32_t last_2c_mpix;
} FireflyVencInfo;

typedef struct FireflyVencEncodeReq {
  uint32_t core_sel;         /* in: bit0 = core (0..1), bits[31:16] = gop_idx (0=IDR, 1..N=P) */
  uint32_t res_mode;         /* in: FireflyVencResMode (0..7) */
  uint32_t width;            /* out */
  uint32_t height;           /* out */
  uint32_t irq_status;       /* out */
  uint32_t elapsed_us;       /* out */
  uint32_t hdr_bytes;        /* out */
  uint32_t slice_bytes;      /* out */
  uint32_t total_bytes;      /* out */
  uint32_t qp_sum;           /* out */
  uint64_t hw_sse;           /* out */
} FireflyVencEncodeReq;

typedef struct FireflyVencBenchReq {
  uint32_t num_cores;        /* in: 1 or 2 (or | FIREFLY_VENC_BENCH_GOP_FLAG) */
  uint32_t res_mode;         /* in: FireflyVencResMode (0..7) */
  uint32_t frames_per_core;  /* in: 1..2048 */
  uint32_t total_frames;     /* out */
  uint32_t elapsed_us;       /* out */
  uint32_t errors;           /* out */
  uint32_t fps_x10;          /* out */
  uint32_t mpix_s;           /* out */
  uint64_t total_pixels;     /* out */
  uint64_t total_bs_bytes;   /* out */
} FireflyVencBenchReq;

#define FIREFLY_VENC_IOC_INFO   (0x40000000UL | ((sizeof(FireflyVencInfo) & 0x1fffUL) << 16) | ('V' << 8) | 1UL)
#define FIREFLY_VENC_IOC_ENCODE (0xc0000000UL | ((sizeof(FireflyVencEncodeReq) & 0x1fffUL) << 16) | ('V' << 8) | 2UL)
#define FIREFLY_VENC_IOC_BENCH  (0xc0000000UL | ((sizeof(FireflyVencBenchReq) & 0x1fffUL) << 16) | ('V' << 8) | 3UL)

void firefly_venc_start(void);
void firefly_venc_register_dev(void);
unsigned long firefly_venc_format(char *buf, unsigned long cap);

#ifdef __cplusplus
}
#endif

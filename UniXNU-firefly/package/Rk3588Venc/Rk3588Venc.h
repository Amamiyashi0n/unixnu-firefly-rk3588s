// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Venc.h: RK3588S Dual-Core RKVENC v2 / VEPU580 (rkvenc0@fdbd0000 + rkvenc1@fdbe0000)
//               Hardware H.264/AVC High-Profile Video Encoder Driver for macOS Sequoia
#pragma once
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_VENC_MAGIC 0x56454e32u /* 'VEN2' */

enum FireflyVencResMode {
  FIREFLY_VENC_RES_256x256 = 0, /* 256x256 NV12 (98,304 B), High@L4.0 CABAC 8x8DCT QP=20 */
  FIREFLY_VENC_RES_640x360 = 1  /* 640x360 NV12 (345,600 B, ver_stride=368), 16:9 360p QP=20 */
};

typedef struct FireflyVencInfo {
  uint32_t magic;
  uint32_t ready;
  uint32_t core_mask;        /* 0x3 = rkvenc0 + rkvenc1 online */
  uint32_t clk_mhz;          /* 594 MHz (GPLL / 2) */
  uint32_t hw_version[2];    /* 0x0000 VERSION reg on core0 & core1 */
  uint32_t mmu_status[4];    /* rkvenc0_mmu0/1 + rkvenc1_mmu0/1 status (0x19) */
  uint32_t boot_pass_mask;   /* bit0=core0_256, bit1=core1_256, bit2=bit_exact, bit3=640x360 (0xf) */
  uint32_t dma_phys_base;    /* 0x30d00000 */
  uint32_t dma_phys_size;    /* 0x00200000 (2 MiB: 1 MiB/core) */
  uint32_t total_frames;
  uint32_t last_1c_fps_x10;
  uint32_t last_2c_fps_x10;
  uint32_t last_2c_mpix;
} FireflyVencInfo;

typedef struct FireflyVencEncodeReq {
  uint32_t core_sel;         /* in: 0 = rkvenc0, 1 = rkvenc1 */
  uint32_t res_mode;         /* in: FireflyVencResMode (0=256x256, 1=640x360) */
  uint32_t width;            /* out: 256 or 640 */
  uint32_t height;           /* out: 256 or 360 */
  uint32_t irq_status;       /* out: 0x002c INT_STA (0x1 = ENC_DONE) */
  uint32_t elapsed_us;       /* out: hardware encode microseconds */
  uint32_t hdr_bytes;        /* out: Annex-B SPS+PPS header bytes (38 or 40) */
  uint32_t slice_bytes;      /* out: VEPU580 0x4000 bs_lgth_l32 IDR NALU bytes */
  uint32_t total_bytes;      /* out: hdr_bytes + slice_bytes ready for pread() */
  uint32_t qp_sum;           /* out: VEPU580 0x400c hardware macroblock QP sum */
  uint64_t hw_sse;           /* out: VEPU580 0x4004/0x4008 48-bit hardware SSE distortion */
} FireflyVencEncodeReq;

typedef struct FireflyVencBenchReq {
  uint32_t num_cores;        /* in: 1 (rkvenc0) or 2 (rkvenc0 + rkvenc1 parallel) */
  uint32_t res_mode;         /* in: 0=256x256, 1=640x360 */
  uint32_t frames_per_core;  /* in: 1..2048 */
  uint32_t total_frames;     /* out: num_cores * frames_per_core */
  uint32_t elapsed_us;       /* out: wall-clock microseconds */
  uint32_t errors;           /* out: IRQ/timeout/bitstream errors */
  uint32_t fps_x10;          /* out: encoded frames/sec * 10 */
  uint32_t mpix_s;           /* out: encoded megapixels/sec */
  uint64_t total_pixels;     /* out: total pixels encoded */
  uint64_t total_bs_bytes;   /* out: total H.264 bytes emitted by hardware */
} FireflyVencBenchReq;

#define FIREFLY_VENC_IOC_INFO   (0x40000000UL | ((sizeof(FireflyVencInfo) & 0x1fffUL) << 16) | ('E' << 8) | 1UL)
#define FIREFLY_VENC_IOC_ENCODE (0xc0000000UL | ((sizeof(FireflyVencEncodeReq) & 0x1fffUL) << 16) | ('E' << 8) | 2UL)
#define FIREFLY_VENC_IOC_BENCH  (0xc0000000UL | ((sizeof(FireflyVencBenchReq) & 0x1fffUL) << 16) | ('E' << 8) | 3UL)

void firefly_venc_start(void);
void firefly_venc_register_dev(void);
unsigned long firefly_venc_format(char *buf, unsigned long cap);

#ifdef __cplusplus
}
#endif

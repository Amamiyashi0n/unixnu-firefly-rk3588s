// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Vdec.h: RK3588S Dual-Core RKVDEC2 / VDPU381 (rkvdec0@fdc38000 + rkvdec1@fdc48000)
//               Hardware H.264/AVC High@L4.0 & HEVC/H.265 Main@L4.0 Video Decoder Driver
#pragma once
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_VDEC_MAGIC 0x56444543u /* 'VDEC' */

enum FireflyVdecResMode {
  FIREFLY_VDEC_RES_256x256      = 0, /* 256x256 NV12, H.264/AVC High@L4.0 CABAC 8x8DCT */
  FIREFLY_VDEC_RES_640x360      = 1, /* 640x360 NV12, H.264/AVC High@L4.0 (ver_stride=368 -> 360) */
  FIREFLY_VDEC_RES_HEVC_256x256 = 2, /* 256x256 NV12, HEVC/H.265 Main@L4.0 CTU64 SAO */
  FIREFLY_VDEC_RES_HEVC_640x360 = 3  /* 640x360 NV12, HEVC/H.265 Main@L4.0 (ver_stride=360 contiguous) */
};

typedef struct FireflyVdecInfo {
  uint32_t magic;
  uint32_t ready;
  uint32_t core_mask;        /* 0x3 = rkvdec0 + rkvdec1 online */
  uint32_t clk_mhz;          /* 594 MHz (GPLL / 2) */
  uint32_t hw_id[2];         /* 0x0000 HW_ID reg on rkvdec0 & rkvdec1 */
  uint32_t mmu_status[4];    /* rkvdec0_mmu0/1 + rkvdec1_mmu0/1 status */
  uint32_t boot_pass_mask;   /* 0x3 = core0 + core1 initialized (H.264 + HEVC tables loaded) */
  uint32_t dma_phys_base;    /* 0x31000000 */
  uint32_t dma_phys_size;    /* 0x00400000 (4 MiB: 2 MiB/core) */
  uint32_t total_frames;
  uint32_t last_1c_fps_x10;
  uint32_t last_2c_fps_x10;
  uint32_t last_2c_mpix;
} FireflyVdecInfo;

typedef struct FireflyVdecDecodeReq {
  uint32_t core_sel;         /* in: 0 = rkvdec0, 1 = rkvdec1 */
  uint32_t res_mode;         /* in: FireflyVdecResMode (0..3) */
  uint32_t in_bytes;         /* in: Annex-B H.264/HEVC byte length staged via pwrite() */
  uint32_t width;            /* out: 256 or 640 */
  uint32_t height;           /* out: 256 or 360 */
  uint32_t irq_status;       /* out: 0x0380 RKVDEC_REG_INT_EN (0x4 = READY_STA) */
  uint32_t elapsed_us;       /* out: hardware decode microseconds */
  uint32_t hw_cycles;        /* out: 0x041c RKVDEC_PERF_WORKING_CNT cycles */
  uint32_t slice_bytes;      /* out: 3-byte-startcode IDR slice length */
  uint32_t out_nv12_bytes;   /* out: packed NV12 bytes ready for pread() */
} FireflyVdecDecodeReq;

typedef struct FireflyVdecBenchReq {
  uint32_t num_cores;        /* in: 1 (rkvdec0) or 2 (rkvdec0 + rkvdec1 parallel) */
  uint32_t res_mode;         /* in: FireflyVdecResMode (0..3) */
  uint32_t in_bytes;         /* in: Annex-B H.264/HEVC byte length staged via pwrite() */
  uint32_t frames_per_core;  /* in: 1..2048 */
  uint32_t total_frames;     /* out: num_cores * frames_per_core */
  uint32_t elapsed_us;       /* out: wall-clock microseconds */
  uint32_t errors;           /* out: IRQ/timeout/decode errors */
  uint32_t fps_x10;          /* out: decoded frames/sec * 10 */
  uint32_t mpix_s;           /* out: decoded megapixels/sec */
  uint64_t total_pixels;     /* out: total pixels decoded */
  uint64_t total_hw_cycles;  /* out: sum of hardware PERF_WORKING_CNT cycles */
} FireflyVdecBenchReq;

#define FIREFLY_VDEC_IOC_INFO   (0x40000000UL | ((sizeof(FireflyVdecInfo) & 0x1fffUL) << 16) | ('D' << 8) | 1UL)
#define FIREFLY_VDEC_IOC_DECODE (0xc0000000UL | ((sizeof(FireflyVdecDecodeReq) & 0x1fffUL) << 16) | ('D' << 8) | 2UL)
#define FIREFLY_VDEC_IOC_BENCH  (0xc0000000UL | ((sizeof(FireflyVdecBenchReq) & 0x1fffUL) << 16) | ('D' << 8) | 3UL)

void firefly_vdec_start(void);
void firefly_vdec_register_dev(void);
unsigned long firefly_vdec_format(char *buf, unsigned long cap);

#ifdef __cplusplus
}
#endif

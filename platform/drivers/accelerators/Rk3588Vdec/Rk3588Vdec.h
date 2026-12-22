// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Vdec.h: RK3588S Dual-Core RKVDEC2 / VDPU381 (rkvdec0@fdc38000 + rkvdec1@fdc48000)
//               Hardware H.264/AVC High@L5.1 & HEVC/H.265 Main@L5.1 Video Decoder Driver
//               (256x256, 640x360, Full-HD 1920x1080, 4K Ultra-HD 3840x2160 & Multi-Frame IDR+P DPB)
#pragma once
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_VDEC_MAGIC 0x56444532u /* 'VDE2' */

enum FireflyVdecResMode {
  FIREFLY_VDEC_RES_256x256        = 0,
  FIREFLY_VDEC_RES_640x360        = 1,
  FIREFLY_VDEC_RES_HEVC_256x256   = 2,
  FIREFLY_VDEC_RES_HEVC_640x360   = 3,
  FIREFLY_VDEC_RES_1920x1080      = 4,
  FIREFLY_VDEC_RES_HEVC_1920x1080 = 5,
  FIREFLY_VDEC_RES_3840x2160      = 6,
  FIREFLY_VDEC_RES_HEVC_3840x2160   = 7,
  FIREFLY_VDEC_RES_HEVC10_1920x1080 = 8,
  FIREFLY_VDEC_RES_HEVC10_3840x2160 = 9
};

#define FIREFLY_VDEC_PACK_CORE_GOP(core, gop_idx) (((uint32_t)(core) & 1u) | (((uint32_t)(gop_idx) & 0xffffu) << 16))

typedef struct FireflyVdecInfo {
  uint32_t magic;
  uint32_t ready;
  uint32_t core_mask;
  uint32_t clk_mhz;
  uint32_t hw_id[2];
  uint32_t mmu_status[4];
  uint32_t boot_pass_mask;
  uint32_t dma_phys_base;    /* 0x20000000 */
  uint32_t dma_phys_size;    /* 0x08000000 (128 MiB WC + 20 MiB WB stage @ 0x2d400000, 0 B IOMalloc) */
  uint32_t total_frames;
  uint32_t last_1c_fps_x10;
  uint32_t last_2c_fps_x10;
  uint32_t last_2c_mpix;
} FireflyVdecInfo;

typedef struct FireflyVdecDecodeReq {
  uint32_t core_sel;
  uint32_t res_mode;
  uint32_t in_bytes;
  uint32_t width;
  uint32_t height;
  uint32_t irq_status;
  uint32_t elapsed_us;
  uint32_t hw_cycles;
  uint32_t slice_bytes;
  uint32_t out_nv12_bytes;
} FireflyVdecDecodeReq;

typedef struct FireflyVdecBenchReq {
  uint32_t num_cores;
  uint32_t res_mode;
  uint32_t in_bytes;
  uint32_t frames_per_core;
  uint32_t total_frames;
  uint32_t elapsed_us;
  uint32_t errors;
  uint32_t fps_x10;
  uint32_t mpix_s;
  uint64_t total_pixels;
  uint64_t total_cycles;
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

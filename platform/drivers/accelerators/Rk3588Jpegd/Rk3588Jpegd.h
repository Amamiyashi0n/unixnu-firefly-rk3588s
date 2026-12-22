// SPDX-License-Identifier: BSD-2-Clause-Patent
#pragma once
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_JPEGD_MAGIC 0x4a504744u /* 'JPGD' */

struct FireflyJpegdInfo {
  uint32_t magic;
  uint32_t ready;          /* 1 when jpegd@fdb90000 + iommu@fdb90480 initialized */
  uint32_t hw_version;     /* VDPU720_REG_VERSION (0xdb1f0005 on RK3588S) */
  uint32_t mmu_status;     /* jpegd_mmu (0xfdb90480) DTE/paging status (0x19) */
  uint32_t aclk_mhz;       /* ~594-600 MHz aclk_jpeg_decoder */
  uint32_t boot_pass;      /* 1 when hardware self-test decode passed */
  uint32_t last_width;
  uint32_t last_height;
  uint32_t last_mode;      /* VDPU720_JPEG_MODE_* (2=YUV420, 3=YUV422, 5=YUV444) */
  uint32_t last_axi_rd;    /* per-frame AXI read bytes (0x094) */
  uint32_t last_axi_wr;    /* per-frame AXI write bytes (0x098) */
  uint32_t last_cycles;    /* per-frame hardware clock cycles (0x09c) */
  uint32_t total_frames;   /* cumulative hardware-decoded JPEG frames */
  uint32_t last_fps;       /* benchmark FPS */
  uint32_t last_mpix_s;    /* benchmark MPix/s */
};

struct FireflyJpegdDecodeReq {
  uint32_t in_jpeg_bytes;  /* in: staged JPEG size (0 -> use last written bytes) */
  uint32_t out_width;      /* out: decoded width */
  uint32_t out_height;     /* out: decoded height */
  uint32_t out_stride;     /* out: NV12 row pitch in bytes (ALIGN(width, 16)) */
  uint32_t out_nv12_bytes; /* out: NV12 byte count staged for read(/dev/rkjpegd) */
  uint32_t jpeg_mode;      /* out: VDPU720_JPEG_MODE_* */
  uint32_t irq_status;     /* out: raw VDPU720_REG_INT status */
  uint32_t elapsed_us;     /* out: single-frame hardware decode microseconds */
  uint32_t axi_rd_bytes;   /* out: VDPU720_REG_PERF_RD_BYTES */
  uint32_t axi_wr_bytes;   /* out: VDPU720_REG_PERF_WR_BYTES */
  uint32_t hw_cycles;      /* out: VDPU720_REG_PERF_CYCLES */
};

struct FireflyJpegdBenchReq {
  uint32_t iterations;     /* in: frames to decode in hardware (1..4096) */
  uint32_t width;          /* out: frame width */
  uint32_t height;         /* out: frame height */
  uint32_t elapsed_us;     /* out: total wall-clock microseconds */
  uint32_t errors;         /* out: hardware IRQ / status errors */
  uint64_t total_frames;   /* out: frames decoded */
  uint64_t total_pixels;   /* out: pixels decoded */
  uint64_t total_axi_rd;   /* out: cumulative AXI read bytes */
  uint64_t total_axi_wr;   /* out: cumulative AXI write bytes */
};

#define FIREFLY_JPEGD_IOC_INFO   (0x40000000UL | ((sizeof(struct FireflyJpegdInfo) & 0x1fffUL) << 16) | ('J' << 8) | 1UL)
#define FIREFLY_JPEGD_IOC_DECODE (0xc0000000UL | ((sizeof(struct FireflyJpegdDecodeReq) & 0x1fffUL) << 16) | ('J' << 8) | 2UL)
#define FIREFLY_JPEGD_IOC_BENCH  (0xc0000000UL | ((sizeof(struct FireflyJpegdBenchReq) & 0x1fffUL) << 16) | ('J' << 8) | 3UL)

void firefly_jpegd_start(void);
void firefly_jpegd_register_dev(void);
size_t firefly_jpegd_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

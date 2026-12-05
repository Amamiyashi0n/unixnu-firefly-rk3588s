// SPDX-License-Identifier: BSD-2-Clause-Patent
#pragma once
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_VPU_MAGIC 0x56455055u /* 'VEPU' */

struct FireflyVpuInfo {
  uint32_t magic;
  uint32_t ready_mask;         /* bits 0..3 = vepu121_0..3 (0xfdba0000..0xfdbac000) */
  uint32_t vpu121_ready;       /* 1 when vdpu121_mmu (0xfdb50800) detected */
  uint32_t mmu_status[5];      /* [0..3]=vepu121_0..3_mmu, [4]=vdpu121_mmu */
  uint32_t aclk_mhz;           /* 396 MHz (aclk_vdpu_low_root = GPLL/3) */
  uint32_t boot_pass_mask;     /* 0xf when all 4 VEPU121 cores pass hardware JPEG encode */
  uint32_t frame_w;            /* 256 */
  uint32_t frame_h;            /* 256 */
  uint32_t default_quality;    /* 90 */
  uint32_t boot_jpeg_bytes[4]; /* hardware-encoded JFIF .jpg byte sizes per core */
  uint32_t total_frames;       /* cumulative hardware-encoded JPEG frames */
};

struct FireflyVpuBenchReq {
  uint32_t core_mask;          /* 0x1 = Core0, 0xf = 4-Core Parallel Cluster */
  uint32_t iterations;         /* frames per selected core */
  uint32_t quality;            /* JPEG quality 1..100 (0 -> 90) */
  uint32_t elapsed_us;         /* out: wall-clock microseconds */
  uint32_t core_us[4];         /* out: per-core microseconds */
  uint32_t jpeg_bytes[4];      /* out: per-core encoded JFIF byte lengths */
  uint32_t errors;             /* out: hardware status / JFIF SOI-EOI errors */
  uint64_t total_frames;       /* out: total frames encoded */
  uint64_t total_pixels;       /* out: total pixels encoded */
  uint64_t total_out_bytes;    /* out: total compressed JPEG bytes produced */
};

struct FireflyVpuSampleReq {
  uint32_t core_index;         /* in: 0..3 */
  uint32_t quality;            /* in: 1..100 (0 -> 90) */
  uint32_t jpeg_bytes;         /* out: exact JFIF byte length staged for read(/dev/rkvpu) */
  uint32_t status;             /* out: raw VEPU_REG_INTERRUPT completion status */
};

struct FireflyVpuDiagReq {
  uint32_t step;               /* 1=clocks/pmu, 2=probe_regs, 3=iommu, 4=encode_c0, 5=full_init */
  uint32_t out_status;
  uint32_t out_vals[4];
};

#define FIREFLY_VPU_IOC_INFO   (0x40000000UL | ((sizeof(struct FireflyVpuInfo) & 0x1fffUL) << 16) | ('V' << 8) | 1UL)
#define FIREFLY_VPU_IOC_BENCH  (0xc0000000UL | ((sizeof(struct FireflyVpuBenchReq) & 0x1fffUL) << 16) | ('V' << 8) | 2UL)
#define FIREFLY_VPU_IOC_SAMPLE (0xc0000000UL | ((sizeof(struct FireflyVpuSampleReq) & 0x1fffUL) << 16) | ('V' << 8) | 3UL)
#define FIREFLY_VPU_IOC_DIAG   (0xc0000000UL | ((sizeof(struct FireflyVpuDiagReq) & 0x1fffUL) << 16) | ('V' << 8) | 4UL)

void firefly_vpu_start(void);
void firefly_vpu_register_dev(void);
size_t firefly_vpu_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

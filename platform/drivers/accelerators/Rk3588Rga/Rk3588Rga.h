// SPDX-License-Identifier: BSD-2-Clause-Patent
#pragma once
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_RGA_MAGIC 0x52474133u /* 'RGA3' */

struct FireflyRgaInfo {
  uint32_t magic;
  uint32_t ready_mask;      /* bit0=RGA3_0 (0xfdb60000), bit1=RGA3_1 (0xfdb70000) */
  uint32_t hw_version[2];   /* RGA3_VERSION_NUM (0x018), e.g. 0x302xxxxx */
  uint32_t mmu_status[2];   /* rga3_0_mmu (0xfdb60f00), rga3_1_mmu (0xfdb70f00) */
  uint32_t freq_mhz;        /* 594 MHz (GPLL / 2) */
  uint32_t boot_pass_mask;  /* 0x3 when both cores pass bit-exact 256x256 BGRA->RGBA blit */
  uint32_t surface_w;
  uint32_t surface_h;
  uint32_t total_blits;
};

struct FireflyRgaBenchReq {
  uint32_t core_mask;       /* 0x1 = Core0, 0x2 = Core1, 0x3 = Dual-Core Parallel */
  uint32_t iterations;      /* iterations per selected core */
  uint32_t elapsed_us;      /* out: wall-clock microseconds */
  uint32_t core_us[2];      /* out: per-core microseconds */
  uint32_t mismatches;      /* out: 32-bit pixel mismatches vs CPU reference */
  uint64_t total_pixels;    /* out: total 32-bpp pixels processed */
  uint64_t total_bytes;     /* out: total AXI read + write bytes transferred */
};

#define FIREFLY_RGA_IOC_INFO  (0x40000000UL | ((sizeof(struct FireflyRgaInfo) & 0x1fffUL) << 16) | ('R' << 8) | 1UL)
#define FIREFLY_RGA_IOC_BENCH (0xc0000000UL | ((sizeof(struct FireflyRgaBenchReq) & 0x1fffUL) << 16) | ('R' << 8) | 2UL)

void firefly_rga_start(void);
void firefly_rga_register_dev(void);
size_t firefly_rga_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

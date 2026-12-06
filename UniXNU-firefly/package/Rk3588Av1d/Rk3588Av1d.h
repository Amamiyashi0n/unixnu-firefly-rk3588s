// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Av1d.h: RK3588S Dedicated Hardware AV1 Video Decoder Driver
//               (av1d@fdc70000 VeriSilicon VPU981 + cache@fdc80000 + av1d_mmu@fdca0000 on PD_AV1,
//                AV1 Main Profile @ L4.0 8-bit 4:2:0: 256x256, 640x360, Full-HD 1920x1080 Intra KEY
//                & 4-Frame KEY0->P1->P2->P3 Multi-Reference Tiled DPB Loop)
#pragma once
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_AV1D_MAGIC 0x41563144u /* 'AV1D' */

enum FireflyAv1dResMode {
  FIREFLY_AV1D_RES_256x256   = 0, /* 256x256 NV12, AV1 Main@L4.0 Intra KEY */
  FIREFLY_AV1D_RES_640x360   = 1, /* 640x360 NV12, AV1 Main@L4.0 Intra KEY */
  FIREFLY_AV1D_RES_1920x1080 = 2  /* 1920x1080 NV12, AV1 Main@L4.0 Full-HD (Intra KEY + GOP4 KEY0+3P DPB) */
};

#define FIREFLY_AV1D_PACK_GOP(gop_idx) ((uint32_t)(gop_idx) & 0xffffu)

typedef struct FireflyAv1dInfo {
  uint32_t magic;            /* 0x41563144 ('AV1D') */
  uint32_t ready;            /* 1 when VPU981 online on PD_AV1 */
  uint32_t clk_mhz;          /* 396 MHz (GPLL 1188 MHz / 3) */
  uint32_t hw_id;            /* vcd swreg[0] @ 0xfdc70000 */
  uint32_t hw_build_id;      /* vcd swreg[309] @ 0xfdc704d4 */
  uint32_t hw_syn_id;        /* vcd swreg[310] @ 0xfdc704d8 */
  uint32_t mmu_cfg;          /* av1d_mmu 0xfdca01ac (0 = 1:1 bypass) */
  uint32_t boot_pass_mask;   /* 0x7 = 256p + 360p + 1080p GOP4 DMA descriptors armed */
  uint32_t dma_phys_base;    /* 0x36000000 */
  uint32_t dma_phys_size;    /* 0x02000000 (32 MiB on kernel_map, 0 B in g_io_map) */
  uint32_t total_frames;
  uint32_t last_fps_x10;
  uint32_t last_mpix_s;
} FireflyAv1dInfo;

typedef struct FireflyAv1dDecodeReq {
  uint32_t flags;            /* in: bits[15:0] = gop_idx (0..3) */
  uint32_t res_mode;         /* in: FireflyAv1dResMode (0..2) */
  uint32_t in_bytes;         /* in: IVF file or raw OBU byte length staged via pwrite() */
  uint32_t width;            /* out: 256, 640, or 1920 */
  uint32_t height;           /* out: 256, 360, or 1080 */
  uint32_t irq_status;       /* out: vcd swreg[1] @ 0xfdc70004 (0x1000 = AV1DEC_DEC_INT) */
  uint32_t elapsed_us;       /* out: hardware decode microseconds */
  uint32_t axi_rd_words;     /* out: vcd swreg[301] AXI read data count */
  uint32_t axi_wr_words;     /* out: vcd swreg[305] AXI write data count */
  uint32_t pkt_bytes;        /* out: Temporal Unit OBU byte length decoded */
  uint32_t out_nv12_bytes;   /* out: contiguous linear NV12 bytes ready for pread() */
} FireflyAv1dDecodeReq;

typedef struct FireflyAv1dBenchReq {
  uint32_t res_mode;         /* in: FireflyAv1dResMode (0..2) */
  uint32_t gop_len;          /* in: 1 (Intra KEY) or 4 (1080p KEY0+P1+P2+P3 GOP4 loop) */
  uint32_t in_bytes;         /* in: IVF file or raw OBU byte length staged via pwrite() */
  uint32_t frames;           /* in: 1..4096 */
  uint32_t total_frames;     /* out: completed frames */
  uint32_t elapsed_us;       /* out: wall-clock microseconds */
  uint32_t errors;           /* out: IRQ/timeout/bus errors */
  uint32_t fps_x10;          /* out: decoded frames/sec * 10 */
  uint32_t mpix_s;           /* out: decoded megapixels/sec */
  uint64_t total_pixels;     /* out: total pixels decoded */
  uint64_t total_axi_words;  /* out: sum of AXI read + write data words */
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

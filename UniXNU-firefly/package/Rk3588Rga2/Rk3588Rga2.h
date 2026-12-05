// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Rga2.h: Native RK3588S RGA2 2D Compositor/Rotator/CSC Engine & 24 MHz 64-Bit RKTIMER
#pragma once
#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_RGA2_OP_FILL     0u
#define FIREFLY_RGA2_OP_BLIT_ROT 1u
#define FIREFLY_RGA2_OP_BLEND    2u
#define FIREFLY_RGA2_OP_NV12_CSC 3u

typedef struct FireflyRga2Info {
  uint32_t ready;          // 1 when rga2@fdb80000 initialized
  uint32_t hw_version;     // RGA2_VERSION_NUM (0x028)
  uint32_t ver_major;
  uint32_t ver_minor;
  uint32_t freq_mhz;       // 594 MHz (GPLL / 2)
  uint32_t boot_pass_mask; // bit0=fill, bit1=rot90, bit2=blend, bit3=nv12_csc (0xf)
  uint32_t timer_ready;    // rktimer@feae0000 24 MHz 64-bit hardware counter
  uint32_t timer_hz;       // measured crystal frequency vs XNU uptime (~24000000)
  uint64_t timer_ticks;    // live 64-bit monotonic crystal tick reading
  uint32_t dma_phys_base;  // 0x30b00000
  uint32_t dma_phys_size;  // 0x00100000 (1 MiB)
  uint32_t total_ops;
  uint32_t last_fill_mpix;
  uint32_t last_blit_mpix;
  uint32_t last_blend_mpix;
  uint32_t last_csc_mpix;
} FireflyRga2Info;

typedef struct FireflyRga2OpReq {
  uint32_t op;             // FILL=0, BLIT_ROT=1, BLEND=2, NV12_CSC=3
  uint32_t width;          // 64..512 (default 256)
  uint32_t height;         // 64..512 (default 256)
  uint32_t rotate_deg;     // 0, 90, 180, 270 (for BLIT_ROT)
  uint32_t fill_color;     // 32-bit ABGR/BGRA solid color (for FILL)
  uint32_t csc_full_range; // 1 = JFIF BT.601 full-range R1, 0 = BT.709 video R0
  uint32_t elapsed_us;     // XNU monotonic microseconds
  uint32_t timer_ticks_24m;// exact 24 MHz hardware timer ticks (41.67 ns/tick)
  uint32_t irq_status;     // RGA2_INT completion status
  uint32_t out_bytes;      // staged output bytes for read(/dev/rkrga2)
} FireflyRga2OpReq;

typedef struct FireflyRga2BenchReq {
  uint32_t op;             // FILL=0, BLIT_ROT=1, BLEND=2, NV12_CSC=3
  uint32_t width;          // default 256
  uint32_t height;         // default 256
  uint32_t iterations;     // 1..1024 chained Master-Mode hardware command slots!
  uint32_t elapsed_us;
  uint32_t timer_ticks_24m;
  uint64_t total_pixels;
  uint64_t total_bytes;
  uint32_t mpix_s;
  uint32_t bw_mbs;
  uint32_t errors;
} FireflyRga2BenchReq;

#define FIREFLY_RGA2_IOC_INFO  _IOR('G', 1, FireflyRga2Info)
#define FIREFLY_RGA2_IOC_OP    _IOWR('G', 2, FireflyRga2OpReq)
#define FIREFLY_RGA2_IOC_BENCH _IOWR('G', 3, FireflyRga2BenchReq)

void firefly_rga2_start(void);
void firefly_rga2_register_dev(void);
unsigned long firefly_rga2_format(char *buf, unsigned long cap);

#ifdef __cplusplus
}
#endif

// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Dma.h: Dual ARM PL330 16-Channel System DMA, 64-Slot HWSpinlock & 5-Island PVTM
#pragma once
#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_DMA_OP_MEMCPY 0u
#define FIREFLY_DMA_OP_ZERO   1u
#define FIREFLY_DMA_OP_SG     2u

typedef struct FireflyDmaInfo {
  uint32_t ready_mask;      // bit0=dmac0(0xfea10000), bit1=dmac1(0xfea30000)
  uint32_t boot_pass_mask;  // bit0=dmac0 self-test, bit1=dmac1 self-test
  uint32_t periph_id[2];    // ARM PrimeCell PL330 ID (0x00x41330)
  uint32_t pcell_id[2];     // 0xb105f00d
  uint32_t cr0[2];
  uint32_t crd[2];
  uint32_t bus_bits[2];     // 64 or 128 bits
  uint32_t fifo_depth[2];
  uint32_t num_chan[2];     // 8 + 8 = 16 hardware channels
  uint32_t num_peri[2];     // 32 + 32 peripheral request lines
  uint32_t man_ns[2];       // Manager Non-Secure boot state
  uint32_t hwlock_ready;    // hwspinlock@fe5a0000 (64 hardware mutexes)
  uint32_t hwlock_pass;
  uint32_t pvtm_ready_mask; // bits 0..4: bigcore0, bigcore1, litcore, npu, gpu
  uint32_t pvtm_khz[5];     // Ring-0 silicon frequency (kHz) per island
  uint32_t dma_phys_base;   // 0x30900000
  uint32_t dma_phys_size;   // 0x00200000 (2 MiB)
  uint32_t total_xfers;
  uint64_t total_bytes;
  uint32_t last_1ch_mbs;
  uint32_t last_8ch_mbs;
  uint32_t last_16ch_mbs;
  uint32_t last_zero_mbs;
} FireflyDmaInfo;

typedef struct FireflyDmaSeg {
  uint32_t src_off;
  uint32_t dst_off;
  uint32_t bytes;
} FireflyDmaSeg;

typedef struct FireflyDmaXferReq {
  uint32_t op;              // MEMCPY=0, ZERO=1, SG=2
  uint32_t dmac_idx;        // 0 or 1
  uint32_t chan_idx;        // 0..7
  uint32_t bytes;           // for MEMCPY / ZERO (1..262144)
  uint32_t num_segs;        // for SG (1..8)
  FireflyDmaSeg segs[8];
  uint32_t elapsed_us;
  uint32_t mcode_bytes;
  uint32_t end_cpc;
  uint32_t fault_fsc;
  uint32_t fault_ftc;
  uint32_t crc32_out;
} FireflyDmaXferReq;

typedef struct FireflyDmaBenchReq {
  uint32_t op;              // MEMCPY=0 or ZERO=1
  uint32_t num_channels;    // 1..16 (1..8 on dmac0, 9..16 across dmac0+dmac1)
  uint32_t bytes_per_chan;  // 256..32768
  uint32_t iterations;      // 1..2048
  uint32_t verify;          // 1 = full word-by-word verification
  uint32_t elapsed_us;
  uint64_t total_bytes;
  uint32_t bandwidth_mbs;   // MiB/s
  uint32_t mismatches;
  uint32_t fault_mask;
} FireflyDmaBenchReq;

typedef struct FireflyDmaHwlockReq {
  uint32_t iterations;      // lock/contend/unlock cycles across slots 56..63
  uint32_t num_locks;       // 64
  uint32_t contention_ok;   // 1 = owner=2 rejected while owner=1 holds lock
  uint32_t handoff_ok;      // 1 = unlock -> owner=2 acquire -> release passed
  uint32_t elapsed_us;
  uint32_t ops_per_sec;
} FireflyDmaHwlockReq;

typedef struct FireflyDmaPvtmReq {
  uint32_t time_us;         // gate window in us (100..2000, default 500)
  uint32_t ready_mask;      // bit0=big0, bit1=big1, bit2=lit, bit3=npu, bit4=gpu
  uint32_t num_rings[5];    // [7, 7, 7, 2, 2] = 25 silicon ring oscillators
  uint32_t ring_khz[5][8];  // measured silicon ring frequency in kHz
} FireflyDmaPvtmReq;

#define FIREFLY_DMA_IOC_INFO   _IOR('D', 1, FireflyDmaInfo)
#define FIREFLY_DMA_IOC_XFER   _IOWR('D', 2, FireflyDmaXferReq)
#define FIREFLY_DMA_IOC_BENCH  _IOWR('D', 3, FireflyDmaBenchReq)
#define FIREFLY_DMA_IOC_HWLOCK _IOWR('D', 4, FireflyDmaHwlockReq)
#define FIREFLY_DMA_IOC_PVTM   _IOWR('D', 5, FireflyDmaPvtmReq)

void firefly_dma_start(void);
void firefly_dma_register_dev(void);
unsigned long firefly_dma_format(char *buf, unsigned long cap);

#ifdef __cplusplus
}
#endif

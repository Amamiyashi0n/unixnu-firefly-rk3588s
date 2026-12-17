// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588SramCpuTopo.h: RK3588S On-Die 956 KiB System Multimedia SRAM (sram@ff001000),
//                      ARMv8.2-A Heterogeneous Cluster / DSU-110 L3 / Cache & ISA Topology + 4 Cluster GRFs,
//                      All 6 MIPI-CSI2 Packet Host Receivers (0xfdd10000..0xfdd60000) &
//                      6-Ch 24 MHz 64-Bit RKTIMER vs CNTPCT_EL0 Cross-Calibration Driver
//                      (/dev/rksramcpu slot 27 + 30th sysctl debug.firefly_sramcpu)

#ifndef FIREFLY_RK3588_SRAM_CPU_TOPO_H
#define FIREFLY_RK3588_SRAM_CPU_TOPO_H

#include <stddef.h>
#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_SRAMCPU_MAGIC          0x53524350u /* 'SRCP' */
#define FIREFLY_SRAMCPU_CSI_HOST_COUNT 6u
#define FIREFLY_SRAMCPU_CLUS_GRF_COUNT 4u

typedef struct FireflySramCpuInfo {
  uint32_t magic;                /* FIREFLY_SRAMCPU_MAGIC */
  uint32_t ready;                /* 1 when all 4 silicon domains pass */

  /* 1. On-Die 956 KiB System Multimedia SRAM (syssram: sram@ff001000..0xff0effff, 978,944 B) */
  uint32_t sram_phys_base;       /* 0xff001000 */
  uint32_t sram_total_bytes;     /* 0x000ef000 (978,944 B = 956 KiB) */
  uint32_t sram_p0_bytes;        /* 0x00078000 (480 KiB rkvdec0-sram@0) */
  uint32_t sram_p1_bytes;        /* 0x00077000 (476 KiB rkvdec1-sram@78000) */
  uint32_t sram_p0_crc32;        /* passive 64-word sample CRC32 of partition 0 */
  uint32_t sram_p1_crc32;        /* passive 64-word sample CRC32 of partition 1 */
  uint32_t sram_bench_phys;      /* 0xff0ec000 (16 KiB-aligned interior 4 KiB march window) */
  uint32_t sram_march_words;     /* 1024 (4 KiB = 1,024 x 32-bit words) */
  uint32_t sram_mismatches;      /* 0 when dual-pattern march passes bit-exact */
  uint32_t sram_restored_ok;     /* 1 when all 1,024 original words restored bit-exact */
  uint32_t sram_march_ticks;     /* 24 MHz CNTPCT_EL0 ticks for 16 KiB R/W march */
  uint32_t sram_bw_mbs;          /* measured Device-nGnRnE MMIO SRAM R/W MiB/s */

  /* 2. ARMv8.2-A Heterogeneous Cluster, DSU-110 L3, Cache Geometry, ISA & 4 Cluster GRFs */
  uint64_t midr_el1;
  uint64_t mpidr_el1;
  uint64_t revidr_el1;
  uint64_t clidr_el1;
  uint64_t ctr_el0;
  uint64_t id_aa64isar0_el1;
  uint64_t id_aa64mmfr0_el1;
  uint64_t id_aa64pfr0_el1;
  uint32_t cntfrq_hz;            /* 24,000,000 Hz */
  uint32_t icache_line_bytes;    /* 64 */
  uint32_t dcache_line_bytes;    /* 64 */
  uint32_t l1i_kb;               /* 32 or 64 KiB depending on executing core */
  uint32_t l1d_kb;               /* 32 or 64 KiB */
  uint32_t l2_kb;                /* 128 or 512 KiB */
  uint32_t l3_dsu_kb;            /* 3,072 KiB (3 MiB shared DSU-110 L3) */
  uint32_t pa_bits;              /* 40-bit physical address space */
  uint32_t tgran16_ok;           /* 1 (16 KiB translation granule supported) */
  uint32_t isa_feat_mask;        /* 0x7f: AES|PMULL|SHA1|SHA256|CRC32|LSE|DotProd */
  uint32_t cluster_grf_ok;       /* 4 (litcore, bigcore0, bigcore1, dsu GRFs) */
  uint32_t cluster_grf_mask;     /* 0x0f */
  uint32_t cluster_grf_sample[FIREFLY_SRAMCPU_CLUS_GRF_COUNT];

  /* 3. All 6 Hardware MIPI-CSI2 Packet Host Receivers (0xfdd10000..0xfdd60000) */
  uint32_t csi2_hosts_ok;        /* 6 */
  uint32_t csi2_ready_mask;      /* 0x3f */
  uint32_t csi2_latch_mask;      /* 0x3f (non-destructive ERR_INTR_MSK1 latch verify) */
  uint32_t csi2_version[FIREFLY_SRAMCPU_CSI_HOST_COUNT];
  uint32_t csi2_lanes[FIREFLY_SRAMCPU_CSI_HOST_COUNT];
  uint32_t csi2_phy_state[FIREFLY_SRAMCPU_CSI_HOST_COUNT];

  /* 4. 6-Ch 24 MHz 64-Bit RKTIMER (0xfeae0000) vs ARM Generic Timer (CNTPCT_EL0) */
  uint32_t timer_ch_mask;        /* 0x3f (6/6 channels active @ 24 MHz) */
  uint32_t timer_sync_ok;        /* 1 when RKTIMER0 & CNTPCT_EL0 track 24 MHz crystal */
  uint32_t cntpct_delta_ticks;   /* ~2,400 ticks over 100 us calibration window */
  uint32_t rktimer_delta_ticks;  /* ~2,400 ticks over 100 us calibration window */

  uint64_t total_writes;
  uint32_t total_runs;
  uint32_t last_bench_us;
  uint32_t last_crc32;
} FireflySramCpuInfo;

typedef struct FireflySramCpuBenchReq {
  uint32_t iters;                /* in: benchmark iterations (1..32, default 4) */
  uint32_t sram_march_words;     /* out: 1024 * iters */
  uint32_t sram_mismatches;      /* out: 0 */
  uint32_t sram_restored_ok;     /* out: 1 */
  uint32_t sram_bw_mbs;          /* out: measured MMIO SRAM R/W MiB/s */
  uint32_t l3_dsu_kb;            /* out: 3072 */
  uint32_t isa_feat_mask;        /* out: 0x7f */
  uint32_t cluster_grf_ok;       /* out: 4 */
  uint32_t csi2_hosts_ok;        /* out: 6 */
  uint32_t csi2_latch_mask;      /* out: 0x3f */
  uint32_t timer_ch_mask;        /* out: 0x3f */
  uint32_t timer_sync_ok;        /* out: 1 */
  uint32_t elapsed_us;           /* out */
  uint32_t crc32;                /* out */
} FireflySramCpuBenchReq;

#define FIREFLY_SRAMCPU_IOC_INFO        _IOR('S', 1, FireflySramCpuInfo)
#define FIREFLY_SRAMCPU_IOC_AUDIT_BENCH _IOWR('S', 2, FireflySramCpuBenchReq)

void   firefly_sramcpu_start(void);
void   firefly_sramcpu_register_dev(void);
size_t firefly_sramcpu_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

#endif /* FIREFLY_RK3588_SRAM_CPU_TOPO_H */

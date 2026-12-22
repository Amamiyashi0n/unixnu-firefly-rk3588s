// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588GicTmrWdt64.h: Probe 275 38th /dev/rk* Kernel Driver (64-Bit Dual-Arena 38/38 Matrix)
// 8-Unit ARM GIC-600 Interrupt Fabric (GICD@fe600000 + 2xGITS@fe640000/fe660000 + 5xGICR@fe680000..fe71ffff),
// 8-Unit 24 MHz Precision Timer, DesignWare WDT0 & Persistent FPST Pstore Matrix (6xRKTIMER@feae0000 + WDT0@feaf0000 + Pstore@314c0000),
// 6-Unit 4-Cluster CPU/DSU GRF + HWSPINLOCK Slot-60 + 956 KiB Multimedia SysSRAM Topology &
// 64-Bit 0x3fffffffffULL Dual-Arena /dev/rk* Matrix (/dev/rkgictmr64 0666 slot 37 @ 0x31514000,
// cdevsw major 0x3b minor-1 mux on Rk3588GpuAudSpi, 40th sysctl debug.firefly_gictmr64, 0 B segment growth)

#ifndef FIREFLY_RK3588_GIC_TMR_WDT64_H
#define FIREFLY_RK3588_GIC_TMR_WDT64_H

#include <stdint.h>
#include <stddef.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_GICTMR64_MAGIC      0x47543634u /* 'GT64' */
#define FIREFLY_GICTMR64_GIC_COUNT  8u          /* GICD + GITS0 + GITS1 + GICR0..GICR4 */
#define FIREFLY_GICTMR64_TMR_COUNT  8u          /* RKTIMER0..5 + WDT0 + FPST_PSTORE */
#define FIREFLY_GICTMR64_TOPO_COUNT 6u          /* LIT_GRF + BIG0_GRF + BIG1_GRF + DSU_GRF + HWLOCK60 + SYSSRAM */

typedef struct FireflyGicTmr64Info {
  uint32_t magic;            /* FIREFLY_GICTMR64_MAGIC */
  uint32_t ready;            /* 1 when 8/8 gic + 8/8 tmr + 6/6 topo pass */

  /* 1. 8-Unit ARM GIC-600 Interrupt Fabric (GICD + 2xITS + 5xGICR) */
  uint32_t gic_ok;           /* 8 */
  uint32_t gic_mask;         /* 0xff */
  uint32_t gicd_iidr;        /* 0x0201743b */
  uint32_t gicd_intids;      /* 512 */
  uint32_t gits_iidr[2];     /* 0x0201743b, 0x0201743b */
  uint32_t gicr_awake_mask;  /* 0x1f (5 online CPUs) */
  uint32_t gicr_sgi_ppi_tot; /* ~75 enabled NS SGI/PPIs across 5 CPUs */

  /* 2. 8-Unit 24 MHz Precision Timer, DesignWare WDT0 & Persistent FPST Pstore Matrix */
  uint32_t tmr_ok;           /* 8 */
  uint32_t tmr_mask;         /* 0xff */
  uint32_t cntfrq_hz;        /* 24000000 */
  uint32_t rktimer_mask;     /* 0x3f (6 channels active) */
  uint32_t rktimer0_lo;      /* RKTIMER0 CURRENT_VALUE0 */
  uint32_t wdt_comp_ver;     /* 0x3131302a */
  uint32_t wdt_comp_type;    /* 0x44570120 */
  uint32_t wdt_torr;         /* WDT0 timeout range */
  uint32_t pstore_magic;     /* 0x46505354 ('FPST') or non-FF word0 */

  /* 3. 6-Unit 4-Cluster CPU/DSU GRF + HWSPINLOCK Slot-60 + 956 KiB Multimedia SysSRAM */
  uint32_t topo_ok;          /* 6 */
  uint32_t topo_mask;        /* 0x3f */
  uint32_t clus_grf[4];      /* litcore, big0, big1, dsu GRF words */
  uint32_t hwlock_slot60_ok; /* 1 */
  uint32_t syssram_crc32;    /* 16-word passive signature across 0xff001000 */

  /* 4. 64-Bit Dual-Arena 38/38 Matrix */
  uint32_t cdev_slot_count;  /* 38 */
  uint32_t cdev_slot_id;     /* 37 (FIREFLY_CDEV_SLOT_GICTMR64) */
  uint32_t cdev_slot_phys;   /* 0x31514000u */
  uint32_t cdev_arena0_phys; /* 0x31400000u */
  uint32_t cdev_arena1_phys; /* 0x31500000u */
  uint32_t cdev_summary_phys;/* 0x314d0000u */
  uint64_t cdev_full64_mask; /* 0x0000003fffffffffULL */

  uint64_t total_writes;
  uint32_t total_runs;
  uint32_t last_bench_us;
  uint32_t last_crc32;
} FireflyGicTmr64Info;

typedef struct FireflyGicTmr64BenchReq {
  uint32_t iters;
  uint32_t gic_ok;
  uint32_t tmr_ok;
  uint32_t topo_ok;
  uint32_t cdev_slot_count;
  uint64_t cdev_full64_mask;
  uint32_t elapsed_us;
  uint32_t crc32;
} FireflyGicTmr64BenchReq;

#define FIREFLY_GICTMR64_IOC_INFO        _IOR('T', 1, FireflyGicTmr64Info)
#define FIREFLY_GICTMR64_IOC_AUDIT_BENCH _IOWR('T', 2, FireflyGicTmr64BenchReq)

#ifdef KERNEL
void   firefly_gictmr64_start(void);
void   firefly_gictmr64_register_dev(void);
size_t firefly_gictmr64_format(char *buf, size_t cap);
#endif

#ifdef __cplusplus
}
#endif

#endif /* FIREFLY_RK3588_GIC_TMR_WDT64_H */

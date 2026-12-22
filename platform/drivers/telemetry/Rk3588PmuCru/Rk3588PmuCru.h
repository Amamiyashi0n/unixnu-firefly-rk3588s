// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588PmuCru.h: Lazy Zero-g_io_map RK3588S 28-Node (26-Domain) SYS_PMU Power Matrix,
//                 78-Bank Top CRU Clock-Gate/Soft-Reset + 20 Clock-Gate-Link Topology,
//                 Non-Secure OTPC 7-Domain Leakage + 8-Domain Silicon OPP/PVT Binning (48 B),
//                 DesignWare WDT0 Read-Only Audit & 64 KiB < 4 GiB Persistent Pstore Ring
//                 (/dev/rkpmucru slot 24 + 27th sysctl debug.firefly_pmucru)
#pragma once

#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_PMUCRU_MAGIC           0x524b504du /* 'RKPM' */
#define FIREFLY_PSTORE_MAGIC           0x46505354u /* 'FPST' */
#define FIREFLY_PMU_DTS_NODE_COUNT     28u
#define FIREFLY_PMU_UNIQUE_DOM_COUNT   26u
#define FIREFLY_CRU_GATE_BANK_COUNT    78u
#define FIREFLY_CRU_GATE_LINK_COUNT    20u
#define FIREFLY_OTP_LEAKAGE_COUNT      7u
#define FIREFLY_OTP_OPP_DOMAIN_COUNT   8u
#define FIREFLY_PSTORE_PHYS_BASE       0x314c0000u
#define FIREFLY_PSTORE_PHYS_BYTES      0x00010000u /* 64 KiB (< 4 GiB non-secure DRAM) */
#define FIREFLY_PSTORE_RING_SLOTS      64u

typedef struct FireflyPmuDomainEntry {
  uint8_t  dt_domain_id;   /* RK3588_PD_* ID from rk3588-power.h (8..40) */
  uint8_t  dts_node_count; /* 1 or 2 (RKVDEC0/1 appear under VCODEC & VDPU) */
  uint8_t  powered_on;     /* 1 = PWR_GATE_SFTCON bit == 0 */
  uint8_t  repaired_on;    /* 1 = BISR repair bit == 1 (or no memory repair array) */
  uint8_t  biu_active;     /* 1 = BIU NOC idle bit == 0 (or always-active fabric) */
  uint8_t  pwr_reg_idx;    /* 0 = PMU+0x14c, 1 = PMU+0x150 */
  uint8_t  pwr_bit;        /* bit index 0..15 */
  uint8_t  reserved0;
} FireflyPmuDomainEntry;

typedef struct FireflyPstoreRecord {
  uint32_t rec_magic;      /* FIREFLY_PSTORE_MAGIC ('FPST') */
  uint32_t seq;            /* monotonic record sequence */
  uint64_t timestamp_us;   /* mach_absolute_time() microseconds */
  uint32_t pmu_pwr0;
  uint32_t pmu_pwr1;
  uint32_t pmu_repair;
  uint32_t cru_ungated;
  uint32_t wdt_comp_type;
  uint32_t rec_crc32;      /* IEEE 802.3 CRC32 over header + summary */
  char     tag[208];       /* structured non-sensitive health record */
} FireflyPstoreRecord;

typedef struct FireflyPmuCruInfo {
  uint32_t magic;                  /* FIREFLY_PMUCRU_MAGIC ('RKPM') */
  uint32_t ready;                  /* 1 when PMU + CRU + OTP + WDT0 + Pstore verified */
  uint32_t dts_nodes_total;        /* 28 enabled power-domain@* nodes in firefly-live.dts */
  uint32_t dts_nodes_powered;      /* >= 26 powered DTS nodes */
  uint32_t unique_domains_total;   /* 26 distinct RK3588_PD_* domains */
  uint32_t unique_domains_powered; /* >= 24 powered distinct domains */
  uint32_t unique_domains_repaired;/* repaired/ready domains */
  uint32_t unique_domains_active;  /* BIU NOC active domains */
  uint32_t pmu_pwr_con0;           /* SYS_PMU + 0x014c */
  uint32_t pmu_pwr_con1;           /* SYS_PMU + 0x0150 */
  uint32_t pmu_pwr_status;         /* SYS_PMU + 0x0180 */
  uint32_t pmu_mem_status0;        /* SYS_PMU + 0x01f0 */
  uint32_t pmu_mem_status1;        /* SYS_PMU + 0x01f8 */
  uint32_t pmu_bisr_repair;        /* SYS_PMU + 0x0290 */
  uint32_t pmu_bus_idle_req0;      /* SYS_PMU + 0x010c */
  uint32_t pmu_bus_idle_ack0;      /* SYS_PMU + 0x0118 */
  uint32_t pmu_bus_idle_st0;       /* SYS_PMU + 0x0120 */
  uint32_t cru_gate_banks;         /* 78 (CLKGATE_CON00..77) */
  uint32_t cru_clocks_total;       /* 1248 (78 * 16) */
  uint32_t cru_clocks_ungated;     /* active ungated clock lines */
  uint32_t cru_resets_deasserted;  /* active deasserted reset lines */
  uint32_t cru_gate_links_total;   /* 20 non-HDCP rockchip,rk3588-clock-gate-link nodes */
  uint32_t cru_gate_links_active;  /* active clock-gate-link nodes */
  uint32_t cru_gate_crc32;         /* CRC32 across CLKGATE_CON + SOFTRST_CON */
  uint32_t otp_ready;              /* 1 when 28-word non-secure OTPC read succeeded */
  uint32_t otp_chip_code;          /* 0x3588 */
  uint32_t otp_cpu_version;        /* byte 0x1c */
  uint8_t  otp_leakage_ma[8];      /* cpub0, cpub1, cpul, log, gpu, npu, codec, pad */
  uint8_t  otp_opp_info[8][6];     /* 48 B: cpul, cpub01, cpub23, gpu, npu, dmc, vop, venc */
  uint32_t otp_opp_crc32;          /* CRC32 over 48 B OPP + 7 B leakage */
  uint32_t wdt_comp_type;          /* 0x44570120 ('DW\x01 ') */
  uint32_t wdt_comp_version;       /* DesignWare WDT version */
  uint32_t wdt_cr;                 /* WDT_CR (+0x00, read-only) */
  uint32_t wdt_torr;               /* WDT_TORR (+0x04, read-only) */
  uint32_t wdt_ccvr;               /* WDT_CCVR (+0x08, read-only) */
  uint32_t pstore_phys_base;       /* 0x314c0000 */
  uint32_t pstore_records_written; /* cumulative records committed to 64 KiB ring */
  uint32_t pstore_last_crc32;      /* CRC32 of latest pstore record */
  uint32_t total_runs;
  uint32_t last_bench_us;
  uint32_t last_crc32;
  FireflyPmuDomainEntry domains[FIREFLY_PMU_UNIQUE_DOM_COUNT];
} FireflyPmuCruInfo;

typedef struct FireflyPmuCruBenchReq {
  uint32_t iters;                  /* in: 1..64 */
  uint32_t wake_safe_domains;      /* in: 1 = idempotently ensure safe domains awake */
  uint32_t commit_pstore;          /* in: 1 = append health record into 0x314c0000 ring */
  uint32_t dts_nodes_powered;      /* out: >= 26 (of 28) */
  uint32_t unique_domains_powered; /* out: >= 24 (of 26) */
  uint32_t cru_clocks_ungated;     /* out */
  uint32_t otp_chip_code;          /* out: 0x3588 */
  uint32_t wdt_comp_type;          /* out: 0x44570120 */
  uint32_t pstore_seq;             /* out: >= 1 */
  uint32_t elapsed_us;             /* out */
  uint32_t crc32;                  /* out */
} FireflyPmuCruBenchReq;

#define FIREFLY_PMUCRU_IOC_INFO        _IOR('P', 1, FireflyPmuCruInfo)
#define FIREFLY_PMUCRU_IOC_AUDIT_BENCH _IOWR('P', 2, FireflyPmuCruBenchReq)

#ifdef __cplusplus
}
#endif

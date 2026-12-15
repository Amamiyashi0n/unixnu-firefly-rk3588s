// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588NocQos.h: RK3588S 30-Block NoC/NIC-400 QoS Shapers, SCMI sram@10f000 Mailbox,
//                 6-Ch 24 MHz 64-Bit RKTIMER, 13-Bank GRF/IOC Syscon, /dev/rksensors &
//                 23/23 /dev/rk* Zero-Copy 16 KiB d_mmap Shared Telemetry Matrix
#pragma once
#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_CDEV_MMAP_MAGIC      0x464d4d50u /* 'FMMP' */
#define FIREFLY_CDEV_SUMMARY_MAGIC   0x464d534du /* 'FMSM' */
#define FIREFLY_CDEV_MMAP_VERSION    260u
#define FIREFLY_CDEV_MMAP_PAGE_BYTES 16384u
#define FIREFLY_CDEV_MMAP_PHYS_BASE  0x31400000u
#define FIREFLY_CDEV_SLOT_COUNT      23u

enum FireflyCdevSlotId {
  FIREFLY_CDEV_SLOT_NPU      = 0u,
  FIREFLY_CDEV_SLOT_RGA      = 1u,
  FIREFLY_CDEV_SLOT_VPU      = 2u,
  FIREFLY_CDEV_SLOT_JPEGD    = 3u,
  FIREFLY_CDEV_SLOT_DMA      = 4u,
  FIREFLY_CDEV_SLOT_RGA2     = 5u,
  FIREFLY_CDEV_SLOT_IEP      = 6u,
  FIREFLY_CDEV_SLOT_VENC     = 7u,
  FIREFLY_CDEV_SLOT_VDEC     = 8u,
  FIREFLY_CDEV_SLOT_AV1D     = 9u,
  FIREFLY_CDEV_SLOT_WIRELESS = 10u,
  FIREFLY_CDEV_SLOT_GMAC     = 11u,
  FIREFLY_CDEV_SLOT_USB      = 12u,
  FIREFLY_CDEV_SLOT_PCIESATA = 13u,
  FIREFLY_CDEV_SLOT_SDMMC    = 14u,
  FIREFLY_CDEV_SLOT_SPDIF    = 15u,
  FIREFLY_CDEV_SLOT_VDPU121  = 16u,
  FIREFLY_CDEV_SLOT_TYPECDP  = 17u,
  FIREFLY_CDEV_SLOT_VI       = 18u,
  FIREFLY_CDEV_SLOT_BOARDIO  = 19u,
  FIREFLY_CDEV_SLOT_FABRIC   = 20u,
  FIREFLY_CDEV_SLOT_SENSORS  = 21u,
  FIREFLY_CDEV_SLOT_NOCQOS   = 22u,
};

// Exact 16,384-byte (16 KiB ARM64e PAGE_SIZE) zero-copy shared kernel->userland page
typedef struct FireflyCdevMmapPage {
  uint32_t magic;           /* FIREFLY_CDEV_MMAP_MAGIC ('FMMP') */
  uint32_t version;         /* 260 */
  uint32_t slot_id;         /* 0..22 */
  uint32_t page_phys;       /* 0x31400000 + slot_id * 0x4000 */
  uint32_t ready;           /* 1 when live telemetry populated */
  uint32_t update_seq;      /* monotonically incremented on mmap/read/write/ioctl */
  uint64_t timestamp_us;    /* mach_absolute_time() in microseconds */
  uint32_t telemetry_len;   /* strlen(telemetry) */
  uint32_t telemetry_crc32; /* IEEE 802.3 CRC32 over telemetry[0..telemetry_len-1] */
  char     dev_name[32];    /* device basename without /dev/ */
  char     telemetry[1976]; /* NUL-terminated live hardware telemetry */
  uint8_t  reserved[16384 - 2048];
} FireflyCdevMmapPage;

typedef struct FireflyCdevSlotDigest {
  uint32_t slot_id;
  uint32_t page_phys;
  uint32_t ready;
  uint32_t update_seq;
  uint32_t telemetry_len;
  uint32_t telemetry_crc32;
  char     dev_name[24];
} FireflyCdevSlotDigest;

// Page 1 (offset 0x4000) of /dev/rknocqos: 23-slot zero-copy directory summary
typedef struct FireflyCdevSummaryPage {
  uint32_t magic;            /* FIREFLY_CDEV_SUMMARY_MAGIC ('FMSM') */
  uint32_t version;          /* 260 */
  uint32_t slot_count;       /* 23 */
  uint32_t active_slots;     /* count of slots synced >= 1 */
  uint64_t total_mmap_calls; /* cumulative d_mmap invocations */
  uint64_t total_sync_calls; /* cumulative page refreshes */
  FireflyCdevSlotDigest slots[32];
  uint8_t  reserved[16384 - 32 - 32 * sizeof(FireflyCdevSlotDigest)];
} FireflyCdevSummaryPage;

#define FIREFLY_NOCQOS_MAGIC  0x524b4e51u /* 'RKNQ' */
#define FIREFLY_SENSORS_MAGIC 0x524b534eu /* 'RKSN' */

typedef struct FireflyNocQosInfo {
  uint32_t magic;
  uint32_t ready;
  uint32_t mmap_arena_phys;    /* 0x31400000 */
  uint32_t mmap_slot_count;    /* 23 */
  uint32_t qos_total_dts;      /* 48 */
  uint32_t qos_active_audited; /* >= 24 (up to 30 active powered NoC QoS blocks) */
  uint32_t qos_always_on_ok;   /* 9/9 always-on Center/MSCH/Fabric QoS */
  uint32_t qos_latch_ok;       /* 1 when non-destructive priority save-latch-restore passes */
  uint32_t qos_sample_prio[8]; /* sample PRIORITY regs across GPU/VOP/USB/NVM/MSCH */
  uint32_t qos_sample_mode[8]; /* sample MODE regs */
  uint32_t scmi_ready;         /* 1 when sram@10f000 SCMI mailbox query succeeds */
  uint32_t scmi_impl_ver;      /* firmware SCMI implementation version */
  uint32_t scmi_clk_ver;       /* SCMI clock protocol version (e.g. 0x10000 / 0x20000) */
  uint32_t scmi_clk_count;     /* SCMI managed clock domain count */
  char     scmi_vendor[16];    /* e.g. ROCKCHIP */
  uint32_t timer_hz;           /* 24000000 */
  uint32_t timer_online_mask;  /* 0x3f = 6/6 64-bit 24 MHz RKTIMER0..5 channels */
  uint64_t timer_ticks[6];     /* live 64-bit ticks across TIMER0..5 */
  uint32_t grf_ioc_banks_ok;   /* 13/13 GRF & IOC syscon banks */
  uint32_t pmu1_soc_con0;
  uint32_t sys_grf_chip_id;
  uint32_t total_runs;
  uint32_t last_bench_us;
  uint32_t last_crc32;
} FireflyNocQosInfo;

typedef struct FireflyNocQosBenchReq {
  uint32_t iters;
  uint32_t qos_audited;
  uint32_t qos_latch_ok;
  uint32_t scmi_ok;
  uint32_t timer_mask;
  uint32_t grf_banks_ok;
  uint32_t mmap_slots_synced;
  uint32_t elapsed_us;
  uint32_t crc32;
} FireflyNocQosBenchReq;

typedef struct FireflySensorsSnapshot {
  uint32_t magic;       /* FIREFLY_SENSORS_MAGIC */
  uint32_t ready;
  uint32_t sensors_len;
  uint32_t dvfs_len;
  char     sensors_str[640];
  char     dvfs_str[384];
} FireflySensorsSnapshot;

#define FIREFLY_NOCQOS_IOC_INFO      _IOR('Q', 1, FireflyNocQosInfo)
#define FIREFLY_NOCQOS_IOC_BENCH     _IOWR('Q', 2, FireflyNocQosBenchReq)
#define FIREFLY_SENSORS_IOC_SNAPSHOT _IOR('Q', 3, FireflySensorsSnapshot)

#ifdef KERNEL
int  firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
void firefly_cdev_sync_slot(uint32_t slot);
#endif

#ifdef __cplusplus
}
#endif

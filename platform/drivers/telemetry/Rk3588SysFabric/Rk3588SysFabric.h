// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588SysFabric.h: Lazy Zero-g_io_map RK3588S 3rd PL330 (dmac2 @ 0xfed10000, 24/24 DMA ch),
//                    HDMI0 8-Ch I2S5_8CH Digital Audio TX (i2s@fddf0000), Dual GICv3 ITS0/ITS1
//                    (0xfe640000 / 0xfe660000) & ARMv8.2 DynamIQ CoreSight PMUv3 Telemetry

#pragma once
#include <stddef.h>
#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_FABRIC_MAGIC 0x46464142u /* "FFAB" */

typedef struct FireflyFabricInfo {
  uint32_t magic;              /* FIREFLY_FABRIC_MAGIC */
  uint32_t ready;              /* 1 once dmac2 + i2s5_8ch + its0/1 initialized */
  /* 3rd ARM PrimeCell PL330 (dma-controller@fed10000, phandle 0xee) */
  uint32_t dmac2_periph_id;    /* 0x00241330 */
  uint32_t dmac2_pcell_id;     /* 0xb105f00d */
  uint32_t dmac2_bus_bits;     /* 128 or 64 */
  uint32_t dmac2_num_chan;     /* 8 (completes 24/24 PL330 channels across dmac0..2) */
  uint32_t dmac2_num_peri;     /* 32 */
  uint32_t dmac2_man_ns;       /* 1 (Non-Secure manager) */
  uint32_t dmac2_boot_pass;    /* 1 if 8-channel parallel boot self-test passed */
  uint32_t dmac2_dma_phys;     /* 0x30e40000 (<4 GiB 512 KiB WC carveout) */
  uint32_t dmac2_last_mbs;     /* 8-channel parallel MEMCPY MB/s */
  uint32_t dmac2_zero_mbs;     /* 8-channel parallel DMASTZ MB/s */
  /* HDMI0 8-Channel I2S5_8CH Digital Audio TX (i2s@fddf0000 -> dw-hdmi-qp@fde80000) */
  uint32_t i2s5_version;       /* Rockchip I2S-TDM IP version @ 0x058 */
  uint32_t i2s5_mclk_hz;       /* 12288000 Hz (256 * 48000) */
  uint32_t i2s5_measured_fs;   /* ~48000 Hz hardware FIFO drain rate */
  uint32_t i2s5_txcr;          /* TXCR 24-bit 8-ch / stereo config */
  uint32_t i2s5_ckr;           /* CKR BCLK/LRCK divider config */
  uint32_t i2s5_underflows;    /* Cumulative TX FIFO underruns (0) */
  uint32_t hdmi0_link_cfg;     /* DW-HDMI-QP LINK_CONFIG0 (read-only video-safe audit) */
  uint32_t hdmi0_cmu_status;   /* DW-HDMI-QP CMU_STATUS @ 0x0b0 */
  /* Dual ARM GIC-600 Interrupt Translation Service (0xfe640000 & 0xfe660000) */
  uint32_t its_online_mask;    /* 0x3 = ITS0 + ITS1 online */
  uint32_t its_iidr[2];        /* GITS_IIDR @ 0x0004 (ARM 0x43b) */
  uint32_t its_typer_lo[2];    /* GITS_TYPER[31:0] @ 0x0008 */
  uint32_t its_pidr2[2];       /* GITS_PIDR2 @ 0xffe8 (ArchRev 3 = GICv3) */
  /* ARMv8.2-A DynamIQ CoreSight / PMUv3 Architectural Telemetry */
  uint32_t pmu_ver;            /* ID_AA64DFR0_EL1.PMUVer (0x5 = PMUv3p5) */
  uint32_t pmu_num_cnt;        /* PMCR_EL0.N hardware counters (6) */
  uint32_t pmu_ceid0_lo;       /* PMCEID0_EL0[31:0] supported events */
  uint32_t cpu_midr;           /* MIDR_EL1 */
  /* Cumulative Counters */
  uint32_t total_dma_xfers;
  uint32_t total_i2s_frames;
  uint32_t last_bench_us;
  uint32_t last_crc32;
} FireflyFabricInfo;

typedef struct FireflyFabricBenchReq {
  uint32_t dma_iters;          /* IN: 8-ch x 16 KiB parallel passes (default 8 -> 1 MiB) */
  uint32_t i2s_frames;         /* IN: 48 kHz stereo/TDM frames (default 512) */
  uint32_t tone_hz;            /* IN: test tone Hz (default 1000) */
  uint32_t dmac2_chan_mask;    /* OUT: 0xff (all 8 channels verified) */
  uint32_t dmac2_mism;         /* OUT: 0 */
  uint32_t dmac2_memcpy_mbs;   /* OUT: parallel MEMCPY MB/s */
  uint32_t dmac2_zero_mbs;     /* OUT: parallel DMASTZ MB/s */
  uint32_t i2s5_measured_fs;   /* OUT: ~48000 Hz */
  uint32_t i2s5_underflows;    /* OUT: 0 */
  uint32_t its_online_mask;    /* OUT: 0x3 */
  uint32_t elapsed_us;         /* OUT: total elapsed microseconds */
  uint32_t crc32;              /* OUT: verified DMA payload CRC-32 */
} FireflyFabricBenchReq;

#define FIREFLY_FABRIC_IOC_INFO  _IOR('F', 0x60, FireflyFabricInfo)
#define FIREFLY_FABRIC_IOC_BENCH _IOWR('F', 0x61, FireflyFabricBenchReq)

void   firefly_fabric_start(void);
void   firefly_fabric_register_dev(void);
size_t firefly_fabric_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

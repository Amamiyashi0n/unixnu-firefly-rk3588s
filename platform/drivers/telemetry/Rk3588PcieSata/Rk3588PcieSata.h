// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588PcieSata.h: M.2 High-Speed ComboPhy0 (0xfee00000) Dual-Mode PCIe 2.0 x1 (0xfe190000) & SATA 3.0 DWC-AHCI (0xfe210000)
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_PCIESATA_MAGIC 0x50534154u /* 'PSAT' */

typedef struct FireflyPcieSataInfo {
  uint32_t magic;
  uint32_t ready;
  uint32_t pmu_pwr1;
  uint32_t combophy0_mode_mask; /* bit0=PCIe2.0 verified, bit1=SATA3.0 verified -> 0x3 */
  uint32_t pcie_apb_con;        /* 0xfe190000 PCIE_CLIENT_GENERAL_CON (RC mode = 0x40) */
  uint32_t pcie_pwr_con;
  uint32_t pcie_ltssm;          /* PCIE_CLIENT_LTSSM_STATUS (+0x300) */
  uint32_t pcie_link_up;
  uint32_t ahci_cap;            /* 0x6737ff80 (6 Gbps Gen3, NCQ, 32 slots, 64-bit) */
  uint32_t ahci_ghc;            /* 0x80000000+ (AE=1) */
  uint32_t ahci_vs;             /* 0x00010300 (AHCI 1.30) */
  uint32_t ahci_pi;             /* 0x00000001 */
  uint32_t ahci_cap2;
  uint32_t port0_cmd;
  uint32_t port0_ssts;
  uint32_t port0_clb;           /* 0x30e00000 (<4 GiB Command List DMA) */
  uint32_t port0_fb;            /* 0x30e01000 (<4 GiB FIS Receive DMA) */
  uint32_t dma_phys_base;
  uint32_t fis_dma_ok;          /* 1 when Port 0 FIS Receive DMA engine (PxCMD.FR) verified */
  uint32_t total_runs;
  uint32_t last_bench_us;
} FireflyPcieSataInfo;

typedef struct FireflyPcieSataBenchReq {
  uint32_t iters;               /* 1..128 (default 32) */
  uint32_t completed_slots;
  uint32_t ahci_vs;
  uint32_t fis_engine_ok;
  uint32_t elapsed_us;
  uint32_t ring_crc32;
} FireflyPcieSataBenchReq;

#define FIREFLY_PCIESATA_IOC_INFO  _IOR('P', 1, FireflyPcieSataInfo)
#define FIREFLY_PCIESATA_IOC_BENCH _IOWR('P', 2, FireflyPcieSataBenchReq)

void firefly_pciesata_start(void);
void firefly_pciesata_register_dev(void);
size_t firefly_pciesata_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588UsbSysBus64.h: Probe 271 34th /dev/rk* Kernel Driver (64-Bit Dual-Arena 34/34 Matrix)
//                      6-Controller Multi-Protocol USB3/USB2 Host & Device Fabric (DWC3 OTG0 + DWC3 HOST2 xHCI +
//                      2x EHCI + 2x OHCI) + 5 Enabled USB/Combo PHYs (3x USB2PHY + USBDPPHY0 + PIPEPHY2),
//                      Complete 26-Bank RK3588S Non-Secure GRF & IOC Syscon Crossbar (0xfd588000..0xfd5f0000),
//                      12-Block Storage/GICv3-ITS/HWSPINLOCK-Slot61/6x64-Bit-RKTIMER/DW-WDT Coherency Fabric &
//                      64-Bit 0x3ffffffffULL Dual-Arena /dev/rk* Matrix (/dev/rkusbsys64 0666 slot 33 @ 0x31504000,
//                      36th sysctl debug.firefly_usbsys64, 0 B Mach-O segment growth)

#ifndef FIREFLY_RK3588_USB_SYS_BUS64_H
#define FIREFLY_RK3588_USB_SYS_BUS64_H

#include <stdint.h>
#include <stddef.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_USBSYS64_MAGIC         0x55533634u /* 'US64' */
#define FIREFLY_USBSYS64_USB_COUNT     6u          /* otg0, host2_xhci, ehci0, ohci0, ehci1, ohci1 */
#define FIREFLY_USBSYS64_PHY_COUNT     5u          /* u2phy0_grf, u2phy2_grf, u2phy3_grf, usbdp0_grf, pipephy2_grf */
#define FIREFLY_USBSYS64_SYSCON_COUNT  26u         /* all 26 enabled DTS syscon@fd588000..fd5f0000 banks */
#define FIREFLY_USBSYS64_TIMER_COUNT   6u          /* 6x 64-bit 24 MHz RKTIMER0..5 */
#define FIREFLY_USBSYS64_BUS_COUNT     12u         /* emmc + gicd + 2xits + hwlock61 + 6xtimer + dwwdt */

typedef struct FireflyUsbSys64Info {
  uint32_t magic;                                       /* FIREFLY_USBSYS64_MAGIC ('US64') */
  uint32_t ready;                                       /* 1 when 6/6 usb + 5/5 phy + 26/26 syscon + 12/12 bus pass */

  /* 1. 6-Controller Multi-Protocol USB3/USB2 Fabric & 5 Enabled USB/Combo PHYs */
  uint32_t usb_ctrls_ok;                                /* 6 */
  uint32_t usb_ctrl_mask;                               /* 0x3f */
  uint32_t usb_ctrl_id[FIREFLY_USBSYS64_USB_COUNT];     /* GSNPSID / HCIVERSION / HcRevision */
  uint32_t usb_ctrl_aux[FIREFLY_USBSYS64_USB_COUNT];    /* DSTS / xHCI_CAP / HCSPARAMS / HcRhDescA */
  uint32_t usb_phys_ok;                                 /* 5 */
  uint32_t usb_phy_mask;                                /* 0x1f */
  uint32_t usb_phy_regs[FIREFLY_USBSYS64_PHY_COUNT];    /* u2phy0/2/3, usbdp0, pipephy2 */
  uint32_t usb_grf_status;                              /* usb_grf@fd5ac000 + 0x0000 */

  /* 2. Complete 26-Bank Non-Secure GRF & IOC Syscon Crossbar (0xfd588000..0xfd5f0000) */
  uint32_t syscon_banks_ok;                             /* 26 */
  uint32_t syscon_bank_mask;                            /* 0x03ffffff */
  uint32_t syscon_chip_id;                              /* 0x3588 from sys_grf */
  uint32_t pmu0_grf_soc_con0;                           /* 0xfd588000 */
  uint32_t pmu1_grf_soc_con0;                           /* 0xfd58a000 */
  uint32_t syscon_sample[8];                            /* pmu0, sys, dsu, gpu, npu, vop, php, ioc */

  /* 3. 12-Block Coherent Storage/GICv3-ITS/HWSPINLOCK-61/6xRKTIMER/DW-WDT Fabric & 64-Bit Dual-Arena 34/34 */
  uint32_t bus_blocks_ok;                               /* 12 */
  uint32_t bus_block_mask;                              /* 0x0fff */
  uint32_t emmc_ver_id;                                 /* 0x3137302a */
  uint32_t emmc_dll_status0;                            /* mmc@fe2e0000 + 0x0840 */
  uint32_t gicd_iidr;                                   /* gicd@fe600000 + 0x0004 */
  uint32_t gicd_typer;                                  /* gicd@fe600000 + 0x0008 */
  uint32_t its_iidr[2];                                 /* its0@fe640000, its1@fe660000 */
  uint32_t hwlock_slot61_ok;                            /* 1 when atomic acquire/contend/release/handoff on slot 61 passes */
  uint32_t timer_online_mask;                           /* 0x3f */
  uint64_t timer_ticks[FIREFLY_USBSYS64_TIMER_COUNT];   /* live 64-bit 24 MHz ticks */
  uint32_t wdt_comp_version;                            /* 0x3130392a */
  uint32_t wdt_ccvr;                                    /* live DW-WDT countdown */

  uint32_t cdev_slot_count;                             /* 34 */
  uint32_t cdev_slot_id;                                /* 33 (FIREFLY_CDEV_SLOT_USBSYS64) */
  uint32_t cdev_slot_phys;                              /* 0x31504000u */
  uint32_t cdev_arena0_phys;                            /* 0x31400000u */
  uint32_t cdev_arena1_phys;                            /* 0x31500000u */
  uint32_t cdev_summary_phys;                           /* 0x314d0000u */
  uint64_t cdev_full64_mask;                            /* 0x00000003ffffffffULL */

  uint64_t total_writes;
  uint32_t total_runs;
  uint32_t last_bench_us;
  uint32_t last_crc32;
} FireflyUsbSys64Info;

typedef struct FireflyUsbSys64BenchReq {
  uint32_t iters;
  uint32_t usb_ctrls_ok;
  uint32_t usb_phys_ok;
  uint32_t syscon_banks_ok;
  uint32_t bus_blocks_ok;
  uint32_t cdev_slot_count;
  uint64_t cdev_full64_mask;
  uint32_t elapsed_us;
  uint32_t crc32;
} FireflyUsbSys64BenchReq;

#define FIREFLY_USBSYS64_IOC_INFO        _IOR('U', 1, FireflyUsbSys64Info)
#define FIREFLY_USBSYS64_IOC_AUDIT_BENCH _IOWR('U', 2, FireflyUsbSys64BenchReq)

#ifdef KERNEL
void   firefly_usbsys64_start(void);
void   firefly_usbsys64_register_dev(void);
size_t firefly_usbsys64_format(char *buf, size_t cap);
#endif

#ifdef __cplusplus
}
#endif

#endif /* FIREFLY_RK3588_USB_SYS_BUS64_H */

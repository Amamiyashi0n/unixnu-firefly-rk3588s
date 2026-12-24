// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588UsbHost.h: 5-Controller RK3588S USB Host Stack (xHCI 1.10 + EHCI0 + OHCI0 + EHCI1 + OHCI1) & BOT Storage
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_USB_MAGIC 0x55534235u /* 'USB5' */

typedef struct FireflyUsbInfo {
  uint32_t magic;
  uint32_t controller_mask;     /* bit0=xHCI, bit1=EHCI0, bit2=OHCI0, bit3=EHCI1, bit4=OHCI1 -> 0x1f */
  uint32_t xhci_ready;
  uint32_t snpsid;              /* 0x5533300a (DWC3 3.00a) */
  uint32_t hci_ver;             /* 0x0110 (xHCI 1.10) */
  uint32_t ctx_size;
  uint32_t max_ports;
  uint32_t max_slots;
  uint32_t noop_dma_passes;
  uint32_t ehci0_ready;
  uint32_t ehci0_hciver;        /* 0x0100 */
  uint32_t ehci0_handoffs;
  uint32_t ohci0_ready;
  uint32_t ohci0_rev;           /* 0x00000010 (OHCI 1.0) */
  uint32_t ohci0_rh_desca;
  uint32_t ehci1_ready;
  uint32_t ehci1_hciver;        /* 0x0100 */
  uint32_t ehci1_companion_safe;/* 1 when CONFIGFLAG==0 so OHCI1 owns wireless+HID */
  uint32_t ohci1_ready;
  uint32_t ohci1_rev;           /* 0x00000010 */
  uint32_t ohci1_control;       /* Live OHCI1 HcControl (HCFS/CLE/BLE) */
  uint32_t ohci1_port0_sts;
  uint32_t active_port;
  uint32_t active_speed;
  uint16_t active_vid;
  uint16_t active_pid;
  uint32_t msc_block_bytes;
  uint64_t msc_blocks;
  uint32_t last_trb_iters;
  uint32_t last_trb_avg_ns;
} FireflyUsbInfo;

typedef struct FireflyUsbTrbBenchReq {
  uint32_t iters;               /* 1..256 (default 64) */
  uint32_t completed;
  uint32_t elapsed_us;
  uint32_t avg_rtt_ns;
  uint32_t trbs_per_sec;
} FireflyUsbTrbBenchReq;

#define FIREFLY_USB_IOC_INFO          _IOR('U', 1, FireflyUsbInfo)
#define FIREFLY_USB_IOC_TRB_BENCH     _IOWR('U', 2, FireflyUsbTrbBenchReq)
#define FIREFLY_USB_IOC_TEST_EXT_DISK _IOWR('U', 3, uint32_t)

void firefly_usb_host_start(void);
void firefly_usb_register_dev(void);
size_t firefly_usb_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

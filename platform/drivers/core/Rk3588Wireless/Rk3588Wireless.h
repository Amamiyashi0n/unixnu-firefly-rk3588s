// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Wireless.h: Bare-Metal macOS Sequoia 15.8.3 XNU Driver & UAPI for Onboard
//                   Realtek RTL8821CU (0bda:c820) 802.11ac Wi-Fi + Bluetooth 4.2 Combo
//                   on RK3588S OHCI1 (0xfc8c0000, Hub 1a40:0101 Port 1, addr=4)
#pragma once
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_WL_MAGIC          0x52543838u /* 'RT88' */
#define FIREFLY_WL_MAX_CTRL_BYTES 4096u
#define FIREFLY_WL_MAX_PIPE_BYTES 4608u

typedef struct FireflyWlInfo {
  uint32_t magic;
  uint32_t ready;
  uint32_t ohci_rev;
  uint32_t ohci_hc_control;
  uint32_t dma_phys_base;    /* 0x30d00000 */
  uint32_t dma_phys_size;    /* 0x00040000 */
  uint16_t usb_vid;          /* 0x0bda */
  uint16_t usb_pid;          /* 0xc820 */
  uint16_t bcd_device;       /* 0x0200 */
  uint8_t  usb_addr;         /* 4 */
  uint8_t  ep0_mps;          /* 64 */
  uint8_t  cfg_value;        /* 1 */
  uint8_t  num_interfaces;   /* 3 */
  uint8_t  bt_evt_ep;        /* 0x81 */
  uint8_t  bt_evt_mps;       /* 16 */
  uint8_t  bt_acl_in_ep;     /* 0x82 */
  uint8_t  bt_acl_out_ep;    /* 0x02 */
  uint8_t  wl_bulk_in_ep;    /* 0x84 */
  uint8_t  wl_bulk_out_cnt;  /* 2 or 3 */
  uint8_t  wl_bulk_out_ep[4];
  uint32_t ctrl_xfers;
  uint32_t pipe_xfers;
  uint32_t xfer_errors;
  uint8_t  bt_ready;
  uint8_t  bt_rom_ver;
  uint16_t bt_hci_rev;
  uint16_t bt_lmp_subver;
  uint8_t  bt_bdaddr[6];
  uint32_t bt_ble_adv_cnt;
  int32_t  bt_best_rssi_dbm;
  uint8_t  wl_ready;
  uint8_t  wl_xtal_cap;
  uint8_t  wl_thermal_meter;
  uint8_t  wl_rfe_option;
  uint8_t  wl_mac_addr[6];
  uint16_t wl_mcufw_ctrl;    /* 0xc078 when 8051/MIPS Wi-Fi MCU is running */
  uint32_t wl_sys_cfg1;      /* REG_SYS_CFG1 (0x00f0) */
  uint16_t wl_fw_ver;        /* e.g. 0x0018 (v24) */
  uint16_t wl_fw_subver;     /* e.g. 0x000b (.11) */
  char     usb_manufacturer[32];
  char     usb_product[48];
  char     usb_serial[32];
} FireflyWlInfo;

typedef struct FireflyWlCtrlReq {
  uint8_t  addr;             /* in: 0 -> default 4 (0bda:c820) */
  uint8_t  mps;              /* in: 0 -> default 64 */
  uint8_t  setup[8];         /* in: USB 8-byte SETUP packet */
  uint16_t len;              /* in: 0..4096 */
  uint16_t actual_len;       /* out: bytes transferred */
  uint32_t timeout_ms;       /* in: 0 -> default 500 ms */
  uint32_t ohci_cc;          /* out: OHCI completion code (0 = NoError) */
  uint8_t  data[FIREFLY_WL_MAX_CTRL_BYTES];
} FireflyWlCtrlReq;

typedef struct FireflyWlPipeReq {
  uint8_t  addr;             /* in: 0 -> default 4 */
  uint8_t  ep;               /* in: endpoint address (e.g. 0x81, 0x02, 0x82, 0x84, 0x05) */
  uint16_t mps;              /* in: max packet size (16 or 64) */
  uint16_t len;              /* in: 0..4608 */
  uint16_t actual_len;       /* out: bytes transferred */
  uint32_t timeout_ms;       /* in: timeout in ms */
  uint32_t ohci_cc;          /* out: OHCI completion code (0 = NoError, 0xf = NAK timeout) */
  uint8_t  data[FIREFLY_WL_MAX_PIPE_BYTES];
} FireflyWlPipeReq;

typedef struct FireflyWlStateUpdate {
  uint8_t  bt_ready;
  uint8_t  bt_rom_ver;
  uint16_t bt_hci_rev;
  uint16_t bt_lmp_subver;
  uint8_t  bt_bdaddr[6];
  uint32_t bt_ble_adv_cnt;
  int32_t  bt_best_rssi_dbm;
  uint8_t  wl_ready;
  uint8_t  wl_xtal_cap;
  uint8_t  wl_thermal_meter;
  uint8_t  wl_rfe_option;
  uint8_t  wl_mac_addr[6];
  uint16_t wl_mcufw_ctrl;
  uint32_t wl_sys_cfg1;
  uint16_t wl_fw_ver;
  uint16_t wl_fw_subver;
} FireflyWlStateUpdate;

typedef struct FireflyWlPipePtrReq {
  uint64_t user_buf;         /* in: userland buffer pointer (up to 16384 B) */
  uint32_t len;              /* in: transfer length (0..16384) */
  uint32_t actual_len;       /* out: bytes transferred */
  uint32_t timeout_ms;       /* in: timeout in ms */
  uint32_t status;           /* out: OHCI CC or EHCI qTD status (0 = OK, 0xf = NAK timeout) */
  uint16_t mps;              /* in: max packet size (0 = auto: 512 HS / 64 FS) */
  uint8_t  addr;             /* in: 0 -> default 4 */
  uint8_t  ep;               /* in: endpoint address */
} FireflyWlPipePtrReq;

#define FIREFLY_WL_MAX_PIPE16_BYTES 16384u
#define FIREFLY_WL_ETH_MAX_FRAME    1522u
#define FIREFLY_WL_ETH_BATCH_MAX    64u
#define FIREFLY_WL_ETH_BATCH_BUF    32768u

typedef struct FireflyWlEthAttachReq {
  uint8_t  mac[6];           /* in: hardware MAC address */
  uint16_t unit;             /* in: requested unit (1 -> en1); out: actual unit */
  uint32_t mtu;              /* in: 0 -> 1500 */
  char     ifname[16];       /* out: e.g. "en1" */
} FireflyWlEthAttachReq;

typedef struct FireflyWlEthLinkReq {
  uint32_t up;               /* in: 1 = link up, 0 = link down */
  uint32_t speed_mbps;       /* in: negotiated speed in Mbps */
} FireflyWlEthLinkReq;

typedef struct FireflyWlEthBatchReq {
  uint64_t user_buf;         /* in: packed [uint16_t len][uint8_t frame[len]] records */
  uint32_t buf_len;          /* in: buffer capacity (TX_DEQ) or valid bytes (RX_ENQ) */
  uint32_t max_frames;       /* in: max frames to dequeue (TX_DEQ) or frame count (RX_ENQ) */
  uint32_t timeout_ms;       /* in: TX_DEQ wait timeout ms (0 = non-blocking) */
  uint32_t out_frames;       /* out: frames dequeued/injected */
  uint32_t out_bytes;        /* out: bytes copied */
} FireflyWlEthBatchReq;

typedef struct FireflyWlScoXferReq {
  uint8_t  addr;             /* in: 0 -> default 4 */
  uint8_t  ep;               /* in: 0x03 (OUT) or 0x83 (IN) */
  uint16_t mps;              /* in: 0 -> derived from active alt (9/17/25/33/49) */
  uint16_t len;              /* in: payload length (0..64) */
  uint16_t actual_len;       /* out: bytes transferred */
  uint32_t timeout_ms;       /* in: 0 -> default 12 ms */
  uint32_t status;           /* out: EHCI iTD status (0=OK, 1=DataBufErr, 2=Babble, 4=XactErr, 0xf=timeout) */
  uint8_t  data[64];         /* in (OUT) / out (IN) */
} FireflyWlScoXferReq;

#define FIREFLY_WL_MAX_EXT_ENTRIES 11u /* 3 hubs + 8 leaves on EHCI1 Terminus p2..p4 */

typedef struct FireflyWlExtEntry {
  uint8_t  present;
  uint8_t  is_hub;           /* 1 = Hub directly on Terminus p2..p4, 0 = leaf device */
  uint8_t  root_port;        /* Terminus port 2..4 */
  uint8_t  hub_port;         /* 0 if directly on Terminus, else 1..7 on nested hub */
  uint8_t  speed;            /* 0=FS(12M), 1=LS(1.5M), 2=HS(480M) */
  uint8_t  num_ports;        /* Hub port count if is_hub */
  uint8_t  dev_class;
  uint8_t  if_class;
  uint16_t vid;
  uint16_t pid;
  uint16_t bcd_device;
  uint8_t  mps0;
  uint8_t  flags;            /* bit0=isBot, bit1=hasKbd, bit2=hasMouse */
  char     manufacturer[32];
  char     product[48];
  char     serial[32];
} FireflyWlExtEntry;

typedef struct FireflyWlExtList {
  uint32_t count;
  uint32_t gen;
  FireflyWlExtEntry entries[FIREFLY_WL_MAX_EXT_ENTRIES];
} FireflyWlExtList;

#define FIREFLY_WL_IOC_INFO       (0x40000000UL | ((sizeof(FireflyWlInfo) & 0x1fffUL) << 16) | ('W' << 8) | 1UL)
#define FIREFLY_WL_IOC_CTRL       (0xc0000000UL | ((sizeof(FireflyWlCtrlReq) & 0x1fffUL) << 16) | ('W' << 8) | 2UL)
#define FIREFLY_WL_IOC_PIPE       (0xc0000000UL | ((sizeof(FireflyWlPipeReq) & 0x1fffUL) << 16) | ('W' << 8) | 3UL)
#define FIREFLY_WL_IOC_SET_STATE  (0x80000000UL | ((sizeof(FireflyWlStateUpdate) & 0x1fffUL) << 16) | ('W' << 8) | 4UL)
#define FIREFLY_WL_IOC_RESET_TOG  (0x20000000UL | ('W' << 8) | 5UL)
#define FIREFLY_WL_IOC_SET_HS     (0xc0000000UL | ((sizeof(uint32_t) & 0x1fffUL) << 16) | ('W' << 8) | 6UL)
#define FIREFLY_WL_IOC_PIPE_PTR   (0xc0000000UL | ((sizeof(FireflyWlPipePtrReq) & 0x1fffUL) << 16) | ('W' << 8) | 7UL)
#define FIREFLY_WL_IOC_RX_STREAM  (0xc0000000UL | ((sizeof(uint32_t) & 0x1fffUL) << 16) | ('W' << 8) | 8UL)
#define FIREFLY_WL_IOC_RX_DEQ     (0xc0000000UL | ((sizeof(FireflyWlPipePtrReq) & 0x1fffUL) << 16) | ('W' << 8) | 9UL)
#define FIREFLY_WL_IOC_ETH_ATTACH (0xc0000000UL | ((sizeof(FireflyWlEthAttachReq) & 0x1fffUL) << 16) | ('W' << 8) | 10UL)
#define FIREFLY_WL_IOC_ETH_LINK   (0x80000000UL | ((sizeof(FireflyWlEthLinkReq) & 0x1fffUL) << 16) | ('W' << 8) | 11UL)
#define FIREFLY_WL_IOC_ETH_TX_DEQ (0xc0000000UL | ((sizeof(FireflyWlEthBatchReq) & 0x1fffUL) << 16) | ('W' << 8) | 12UL)
#define FIREFLY_WL_IOC_ETH_RX_ENQ (0xc0000000UL | ((sizeof(FireflyWlEthBatchReq) & 0x1fffUL) << 16) | ('W' << 8) | 13UL)
#define FIREFLY_WL_IOC_SCO_XFER   (0xc0000000UL | ((sizeof(FireflyWlScoXferReq) & 0x1fffUL) << 16) | ('W' << 8) | 14UL)
#define FIREFLY_WL_IOC_SET_SCO_ALT (0xc0000000UL | ((sizeof(uint32_t) & 0x1fffUL) << 16) | ('W' << 8) | 15UL)
#define FIREFLY_WL_IOC_EXT_LIST   (0x40000000UL | ((sizeof(FireflyWlExtList) & 0x1fffUL) << 16) | ('W' << 8) | 16UL)

void firefly_wireless_start(void);
void firefly_wireless_register_dev(void);
unsigned long firefly_wireless_format(char *buf, unsigned long cap);

#ifdef __cplusplus
}
#endif

// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588VopUsbDisp.h: Probe 267 30th Capstone /dev/rk* Kernel Driver
//                     Live VOP2 Display Processor (vop@fdd90000 VP2 1920x1080@60Hz, Esmart2/Esmart3, Dual vop_mmu),
//                     DesignWare HDMI 2.1 QP TX (hdmi@fde80000) + Samsung HDPTX PHY (hdptxphy0_grf@fd5e0000 -> 30/30 NS GRF/IOC),
//                     Dual Samsung MIPI D/C-PHY Combo (phy@feda0000 & phy@fedb0000), and Complete 6/6 Active SoC USB Matrix
//                     (/dev/rkvopusb 0666 slot 29, 32nd sysctl debug.firefly_vopusb, 0 B g_io_map & 0 B kernel growth)

#ifndef FIREFLY_RK3588_VOP_USB_DISP_H
#define FIREFLY_RK3588_VOP_USB_DISP_H

#include <stdint.h>
#include <stddef.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_VOPUSB_MAGIC        0x56505542u /* 'VPUB' */
#define FIREFLY_VOPUSB_MMU_COUNT    2u          /* vop_mmu0 @ +0x7e00, vop_mmu1 @ +0x7f00 */
#define FIREFLY_VOPUSB_DCPHY_COUNT  2u          /* mipidcphy0 @ 0xfeda0000, mipidcphy1 @ 0xfedb0000 */
#define FIREFLY_VOPUSB_USB_COUNT    6u          /* OTG0, HOST2 xHCI, EHCI0, OHCI0, EHCI1, OHCI1 */
#define FIREFLY_VOPUSB_U2PHY_COUNT  3u          /* usb2phy0_grf, usb2phy2_grf, usb2phy3_grf */

typedef struct FireflyVopUsbInfo {
  uint32_t magic;                /* FIREFLY_VOPUSB_MAGIC ('VPUB') */
  uint32_t ready;                /* 1 when VOP2 1080p60 + HDMI2.1/HDPTX + 2xDCPHY + 6/6 USB pass */

  /* 1. Live VOP2 Display Processor (vop@fdd90000) & Direct Scanout Telemetry */
  uint32_t vop_direct_ready;     /* firefly_vop_direct_stats[0] == 1 */
  uint32_t vop_sys_ctrl;         /* VOP2 + 0x0008 */
  uint32_t vop_vp2_int;          /* VOP2 + 0x00c8 */
  uint32_t vop_ovl_layer_sel;    /* VOP2 + 0x0604 */
  uint32_t vop_ovl_port_sel;     /* VOP2 + 0x0608 */
  uint32_t esmart2_iova;         /* VOP2 + 0x1c14 primary Aqua scanout IOVA */
  uint32_t esmart2_stride_bytes; /* (VOP2 + 0x1c1c & 0xffff) * 4 == 7680 */
  uint32_t disp_width;           /* 1920 */
  uint32_t disp_height;          /* 1080 */
  uint32_t esmart3_ctrl1;        /* VOP2 + 0x1e04 unique AXI read IDs */
  uint32_t esmart3_reg0_ctrl;    /* VOP2 + 0x1e10 hardware cursor control */
  uint32_t vop_mmu_status[FIREFLY_VOPUSB_MMU_COUNT]; /* 0x19 paging active */
  uint32_t vop_mmu_paging_mask;  /* 0x03 (2/2 MMU banks paging enabled) */
  uint32_t vop_remaps;           /* firefly_vop_direct_stats[3] */
  uint32_t vop_flips;            /* firefly_vop_direct_stats[5] */

  /* 2. DW-HDMI 2.1 QP TX (0xfde80000), Samsung HDPTX (0xfd5e0000 -> 30/30 GRF) & Dual MIPI D/C-PHY */
  uint32_t hdmi_core_id;         /* HDMI0 + 0x0000 */
  uint32_t hdmi_ver_num;         /* HDMI0 + 0x0004 */
  uint32_t hdmi_ver_type;        /* HDMI0 + 0x0008 */
  uint32_t hdmi_config;          /* HDMI0 + 0x000c */
  uint32_t hdmi_cmu_status;      /* HDMI0 + 0x00b0 */
  uint32_t hdmi_link_cfg;        /* HDMI0 + 0x0968 */
  uint32_t hdptx_grf_con0;       /* hdptxphy0_grf + 0x0000 */
  uint32_t hdptx_grf_status;     /* hdptxphy0_grf + 0x0080 (bits[3:1] == 0x7 -> 0x0e+) */
  uint32_t hdptx_pll_locked;     /* 1 when PLL_LOCK_DONE | PHY_CLK_RDY | PHY_RDY */
  uint32_t total_ns_grf_banks;   /* 30 (29 prior + hdptxphy0_grf) */
  uint32_t dcphy_ok;             /* 2 (mipidcphy0, mipidcphy1) */
  uint32_t dcphy_mask;           /* 0x03 */
  uint32_t dcphy_reg0[FIREFLY_VOPUSB_DCPHY_COUNT];
  uint32_t dcphy_grf_con0[FIREFLY_VOPUSB_DCPHY_COUNT];

  /* 3. Complete 6/6 Active SoC USB Controller Matrix & usb_grf + 3/3 usb2phy_grf */
  uint32_t usb_ctrl_ok;          /* 6 */
  uint32_t usb_ctrl_mask;        /* 0x3f */
  uint32_t usb_ctrl_id[FIREFLY_VOPUSB_USB_COUNT];
  uint32_t usb_ctrl_aux[FIREFLY_VOPUSB_USB_COUNT];
  uint32_t usb_grf_sts;          /* usb_grf + 0x0000 */
  uint32_t u2phy_grf_ok;         /* 3 */
  uint32_t u2phy_grf_con0[FIREFLY_VOPUSB_U2PHY_COUNT];

  uint64_t total_writes;
  uint32_t total_runs;
  uint32_t last_bench_us;
  uint32_t last_crc32;
} FireflyVopUsbInfo;

typedef struct FireflyVopUsbBenchReq {
  uint32_t iters;                /* in: benchmark iterations (1..64, default 8) */
  uint32_t disp_width;           /* out: 1920 */
  uint32_t disp_height;          /* out: 1080 */
  uint32_t vop_mmu_paging_mask;  /* out: 0x03 */
  uint32_t hdptx_pll_locked;     /* out: 1 */
  uint32_t total_ns_grf_banks;   /* out: 30 */
  uint32_t dcphy_ok;             /* out: 2 */
  uint32_t usb_ctrl_ok;          /* out: 6 */
  uint32_t usb_ctrl_mask;        /* out: 0x3f */
  uint32_t elapsed_us;           /* out */
  uint32_t crc32;                /* out */
} FireflyVopUsbBenchReq;

#define FIREFLY_VOPUSB_IOC_INFO        _IOR('W', 1, FireflyVopUsbInfo)
#define FIREFLY_VOPUSB_IOC_AUDIT_BENCH _IOWR('W', 2, FireflyVopUsbBenchReq)

void   firefly_vopusb_start(void);
void   firefly_vopusb_register_dev(void);
size_t firefly_vopusb_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

#endif /* FIREFLY_RK3588_VOP_USB_DISP_H */

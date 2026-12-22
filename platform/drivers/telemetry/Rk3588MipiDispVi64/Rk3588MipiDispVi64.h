// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588MipiDispVi64.h: Probe 270 33rd /dev/rk* Kernel Driver (64-Bit Dual-Arena 33/33 Matrix)
//                       4-Endpoint Display Crossbar (DW-MIPI-DSI2 dsi0@fde20000 + DW-DP 1.4a dp0@fde50000 +
//                       VOP2 1920x1080@60Hz vop@fdd90000 + DW-HDMI 2.1 QP TX hdmi0@fde80000 + 4 Display PHYs),
//                       11-Block Vision/Camera Pipeline (RKCIF + Dual RKISP0/1 + 6x MIPI-CSI2 Host + 2x CSI2-DPHY),
//                       27-Port Active SoC IOMMUv2/AV1-MMU Matrix & 64-Bit 0x1ffffffffULL Dual-Arena /dev/rk* Matrix
//                       (/dev/rkmipivi64 0666 slot 32 @ 0x31500000, 35th sysctl debug.firefly_mipivi64, 0 B growth)

#ifndef FIREFLY_RK3588_MIPI_DISP_VI64_H
#define FIREFLY_RK3588_MIPI_DISP_VI64_H

#include <stdint.h>
#include <stddef.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_MIPIVI64_MAGIC          0x4d563634u /* 'MV64' */
#define FIREFLY_MIPIVI64_DISP_COUNT     4u          /* dsi0@fde20000, dp0@fde50000, vop@fdd90000, hdmi0@fde80000 */
#define FIREFLY_MIPIVI64_PHY_COUNT      4u          /* hdptx0_grf, usbdp0_grf, mipidcphy0, mipidcphy1 */
#define FIREFLY_MIPIVI64_CSI_COUNT      6u          /* mipi0..5-csi2-hw@fdd10000..fdd60000 */
#define FIREFLY_MIPIVI64_CSIDPHY_COUNT  2u          /* csi2-dphy0..1-hw@fedc0000..fedc8000 */
#define FIREFLY_MIPIVI64_MMU_COUNT      27u         /* 27 active MMU ports across 18 enabled DTS IOMMU nodes */

typedef struct FireflyMipiVi64Info {
  uint32_t magic;                                     /* FIREFLY_MIPIVI64_MAGIC ('MV64') */
  uint32_t ready;                                     /* 1 when 4/4 disp + 4/4 phy + 11/11 vi + 27/27 mmu + 64-bit arena pass */

  /* 1. 4-Endpoint Display Crossbar & 4 Display Combo PHYs */
  uint32_t disp_endpoints_ok;                         /* 4 */
  uint32_t disp_endpoint_mask;                        /* 0x0f */
  uint32_t dsi0_version;                              /* 0x3130302a */
  uint32_t dsi0_mode_sts;                             /* dsi0 + 0x001c */
  uint32_t dsi0_pkt_sts;                              /* dsi0 + 0x0020 */
  uint32_t dsi0_latch_ok;                             /* 1 when TO_CNT_CFG save-latch-restore passes */
  uint32_t dp0_ver_num;                               /* 0x3231312a */
  uint32_t dp0_id;                                    /* 0x900116c3 */
  uint32_t dp0_cctl;                                  /* dp0 + 0x0200 */
  uint32_t vop_sys_ctrl;                              /* vop + 0x0008 */
  uint32_t vop_ovl_port_sel;                          /* vop + 0x0608 */
  uint32_t vop_disp_width;                            /* 1920 */
  uint32_t vop_disp_height;                           /* 1080 */
  uint32_t hdmi0_core_id;                             /* 0x48515458 ('HQTX') */
  uint32_t disp_phys_ok;                              /* 4 */
  uint32_t disp_phy_mask;                             /* 0x0f */
  uint32_t disp_phy_regs[FIREFLY_MIPIVI64_PHY_COUNT]; /* hdptx0_sts, usbdp0_sts, dcphy0_r0, dcphy1_r0 */
  uint32_t vo_grf_con0[3];                            /* vop_grf, vo0_grf, vo1_grf */

  /* 2. 11-Block Camera / Video-Input Vision Pipeline (RKCIF + 2xRKISP + 6xCSI2 + 2xCSIDPHY) */
  uint32_t vi_blocks_ok;                              /* 11 */
  uint32_t rkcif_ctrl;                                /* rkcif@fdce0000 + 0x0000 */
  uint32_t rkisp0_ver;                                /* rkisp0@fdcb0000 version */
  uint32_t rkisp1_ver;                                /* rkisp1@fdcc0000 version */
  uint32_t csi_hosts_ok;                              /* 6 */
  uint32_t csi_host_mask;                             /* 0x3f */
  uint32_t csi_host_ver[FIREFLY_MIPIVI64_CSI_COUNT];  /* 0x3130342a x 6 */
  uint32_t csi_dphys_ok;                              /* 2 */
  uint32_t csi_dphy_mask;                             /* 0x03 */
  uint32_t csi_dphy_reg0[FIREFLY_MIPIVI64_CSIDPHY_COUNT];

  /* 3. 27-Port Active SoC IOMMUv2/AV1-MMU Matrix & 64-Bit Dual-Arena /dev/rk* Matrix */
  uint32_t mmu_ports_ok;                              /* 27 */
  uint32_t mmu_port_mask;                             /* 0x07ffffff */
  uint32_t mmu_paging_active;                         /* count of MMUs with active paging/status */
  uint32_t vop_mmu_status[2];                         /* 0xfdd97e04, 0xfdd97f04 */
  uint32_t vi_mmu_status[4];                          /* isp0_mmu, isp1_mmu, rkcif_mmu0, rkcif_mmu1 */
  uint32_t cdev_slot_count;                           /* 33 */
  uint32_t cdev_slot_id;                              /* 32 (FIREFLY_CDEV_SLOT_MIPIVI64) */
  uint32_t cdev_arena0_phys;                          /* 0x31400000u */
  uint32_t cdev_arena1_phys;                          /* 0x31500000u */
  uint32_t cdev_summary_phys;                         /* 0x314d0000u */
  uint64_t cdev_full64_mask;                          /* 0x00000001ffffffffULL */

  uint64_t total_writes;
  uint32_t total_runs;
  uint32_t last_bench_us;
  uint32_t last_crc32;
} FireflyMipiVi64Info;

typedef struct FireflyMipiVi64BenchReq {
  uint32_t iters;
  uint32_t disp_endpoints_ok;
  uint32_t vi_blocks_ok;
  uint32_t mmu_ports_ok;
  uint32_t cdev_slot_count;
  uint64_t cdev_full64_mask;
  uint32_t elapsed_us;
  uint32_t crc32;
} FireflyMipiVi64BenchReq;

#define FIREFLY_MIPIVI64_IOC_INFO        _IOR('M', 1, FireflyMipiVi64Info)
#define FIREFLY_MIPIVI64_IOC_AUDIT_BENCH _IOWR('M', 2, FireflyMipiVi64BenchReq)

#ifdef KERNEL
void   firefly_mipivi64_start(void);
void   firefly_mipivi64_register_dev(void);
size_t firefly_mipivi64_format(char *buf, size_t cap);
#endif

#ifdef __cplusplus
}
#endif

#endif /* FIREFLY_RK3588_MIPI_DISP_VI64_H */

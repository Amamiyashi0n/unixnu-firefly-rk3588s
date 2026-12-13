// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Gmac1.h: Synopsys DWC EQoS 4.20a Gigabit Ethernet (en0 @ 0xfe1c0000) & RTL8211F-VD MDIO E2E
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_GMAC_MAGIC 0x474d4143u /* 'GMAC' */

typedef struct FireflyGmacInfo {
  uint32_t magic;
  uint32_t ready;
  uint32_t mac_version;       /* 0x00001042 (Synopsys EQoS 4.20a, userver 0x10) */
  uint32_t hw_feature1;
  int32_t  phy_addr;          /* RTL8211F-VD Clause-22 MDIO address (1) */
  uint32_t phy_id;            /* 0x001cc916 */
  uint32_t phy_bmcr;
  uint32_t phy_bmsr;
  uint32_t link_up;
  uint32_t speed_mbps;
  uint32_t full_duplex;
  uint32_t dma_phys_base;
  uint8_t  mac_addr[6];
  uint16_t pad0;
  uint64_t tx_pkts;
  uint64_t rx_pkts;
  uint32_t last_loop_frames;
  uint32_t last_loop_bytes;
  uint32_t last_loop_us;
  uint32_t last_loop_mbps;
  uint32_t last_loop_mism;
} FireflyGmacInfo;

typedef struct FireflyGmacLoopReq {
  uint32_t frame_count;       /* 1..256 (default 64) */
  uint32_t min_frame_bytes;   /* 64..1514 */
  uint32_t max_frame_bytes;   /* 64..1514 */
  uint32_t seed;
  uint32_t rx_ok_frames;
  uint32_t total_bytes;
  uint32_t elapsed_us;
  uint32_t throughput_mbps;
  uint32_t mismatches;
  uint32_t payload_crc32;
} FireflyGmacLoopReq;

#define FIREFLY_GMAC_IOC_INFO     _IOR('E', 1, FireflyGmacInfo)
#define FIREFLY_GMAC_IOC_LOOPBACK _IOWR('E', 2, FireflyGmacLoopReq)

void firefly_gmac1_start(void);
void firefly_gmac1_register_dev(void);
size_t firefly_gmac_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

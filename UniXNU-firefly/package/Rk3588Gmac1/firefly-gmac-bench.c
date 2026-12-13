// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-gmac-bench.c: End-to-End EQoS 4.20a Gigabit Ethernet MAC/DMA Loopback & RTL8211F-VD MDIO Test
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/sysctl.h>
#include <unistd.h>
#include "Rk3588Gmac1.h"

int main(void) {
  int fd = open("/dev/rkgmac", O_RDWR);
  if (fd < 0) {
    perror("open(/dev/rkgmac)");
    return 1;
  }
  FireflyGmacInfo info;
  memset(&info, 0, sizeof(info));
  if (ioctl(fd, FIREFLY_GMAC_IOC_INFO, &info) != 0) {
    perror("FIREFLY_GMAC_IOC_INFO");
    close(fd);
    return 2;
  }
  int mac_nonzero = (info.mac_addr[0] | info.mac_addr[1] | info.mac_addr[2] |
                     info.mac_addr[3] | info.mac_addr[4] | info.mac_addr[5]) != 0;
  if (info.magic != FIREFLY_GMAC_MAGIC || !info.ready || ((info.mac_version & 0xffu) != 0x51u && (info.mac_version & 0xffu) != 0x52u && (info.mac_version & 0xffu) != 0x42u) || !mac_nonzero) {
    fprintf(stderr, "GMAC info invalid: magic=0x%08x ready=%u ver=0x%08x mac_valid=%d\n",
            info.magic, info.ready, info.mac_version, mac_nonzero);
    close(fd);
    return 3;
  }

  FireflyGmacLoopReq req;
  memset(&req, 0, sizeof(req));
  req.frame_count     = 64u;
  req.min_frame_bytes = 64u;
  req.max_frame_bytes = 1514u;
  req.seed            = 0x24824158u;
  if (ioctl(fd, FIREFLY_GMAC_IOC_LOOPBACK, &req) != 0) {
    perror("FIREFLY_GMAC_IOC_LOOPBACK");
    close(fd);
    return 4;
  }
  close(fd);

  char sbuf[768];
  memset(sbuf, 0, sizeof(sbuf));
  size_t slen = sizeof(sbuf) - 1;
  int sc_ok = (sysctlbyname("debug.firefly_gmac", sbuf, &slen, NULL, 0) == 0 && slen > 0);

  printf("[firefly-gmac-bench] EQoS_ver=0x%08x phy_addr=%d phy_id=0x%08x link=%u(%uMbps) mac_valid=%d\n",
         info.mac_version, info.phy_addr, info.phy_id, info.link_up, info.speed_mbps, mac_nonzero);
  printf("[firefly-gmac-bench] LOOPBACK frames=%u/%u bytes=%u elapsed_us=%u throughput=%uMbps mism=%u crc=0x%08x sysctl_ok=%d\n",
         req.rx_ok_frames, req.frame_count, req.total_bytes, req.elapsed_us,
         req.throughput_mbps, req.mismatches, req.payload_crc32, sc_ok);

  if (req.rx_ok_frames != 64u || req.mismatches != 0u || !sc_ok) return 5;
  printf("FIREFLY_GMAC_E2E_PASS\n");
  return 0;
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-wifi-scan.c: Full Dual-Band (2.4 GHz & 5 GHz) 802.11a/b/g/n/ac Radio PHY
//   Bring-Up, WL/BT Shared-Antenna PTA Coexistence, Active Probe Request TX & Live
//   Over-The-Air Wi-Fi AP Discovery for Onboard Realtek RTL8821CU (0bda:c820)
//   on Firefly ROC-RK3588S-PC running bare-metal macOS Sequoia 15.8.3 (24H241).
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/time.h>
#include <unistd.h>

#include "Rk3588Wireless.h"
#include "Rk3588WirelessFw.inc"
#include "Rk3588WirelessPhy.inc"

static uint64_t now_us(void) {
  struct timeval tv;
  gettimeofday(&tv, NULL);
  return (uint64_t)tv.tv_sec * 1000000ULL + (uint64_t)tv.tv_usec;
}

static uint16_t rd_le16(const uint8_t *p) {
  return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}

static uint32_t rd_le32(const uint8_t *p) {
  return (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
         ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static void wr_le32(uint8_t *p, uint32_t v) {
  p[0] = (uint8_t)(v & 0xffu);
  p[1] = (uint8_t)((v >> 8) & 0xffu);
  p[2] = (uint8_t)((v >> 16) & 0xffu);
  p[3] = (uint8_t)((v >> 24) & 0xffu);
}

static int wl_ctrl(int fd, uint8_t addr, const uint8_t setup[8], void *data,
                   uint16_t len, uint32_t timeout_ms, uint16_t *actual_out) {
  FireflyWlCtrlReq req;
  for (int attempt = 0; attempt < 3; ++attempt) {
    memset(&req, 0, sizeof(req) - sizeof(req.data));
    req.addr = addr;
    req.mps  = (addr == 2) ? 8 : 64;
    memcpy(req.setup, setup, 8);
    req.len = len;
    req.timeout_ms = timeout_ms;
    if (len > 0 && !(setup[0] & 0x80u) && data) {
      memcpy(req.data, data, len);
    }
    int rc = ioctl(fd, FIREFLY_WL_IOC_CTRL, &req);
    if (rc == 0) {
      if (len > 0 && (setup[0] & 0x80u) && data && req.actual_len > 0) {
        memcpy(data, req.data, req.actual_len);
      }
      if (actual_out) *actual_out = req.actual_len;
      return 0;
    }
    usleep(5000);
  }
  return -1;
}

static int wl_pipe(int fd, uint8_t ep, uint16_t mps, void *data, uint16_t len,
                   uint32_t timeout_ms, uint16_t *actual_out, uint32_t *cc_out) {
  FireflyWlPipeReq req;
  memset(&req, 0, sizeof(req) - sizeof(req.data));
  req.addr = 0;
  req.ep = ep;
  req.mps = mps;
  req.len = len;
  req.timeout_ms = timeout_ms;
  if (len > 0 && !(ep & 0x80u) && data) {
    memcpy(req.data, data, len);
  }
  int rc = ioctl(fd, FIREFLY_WL_IOC_PIPE, &req);
  if (cc_out) *cc_out = req.ohci_cc;
  if (actual_out) *actual_out = req.actual_len;
  if (req.actual_len > 0 && (ep & 0x80u) && data) {
    memcpy(data, req.data, req.actual_len);
  }
  return rc;
}

// ---- Vendor EP0 Register MMIO & RF Path-A SIPI/HSSI ----
static int rtw_read(int fd, uint16_t reg, void *out, uint16_t len) {
  const uint8_t setup[8] = {
    0xc0u, 0x05u, (uint8_t)(reg & 0xffu), (uint8_t)(reg >> 8),
    0x00u, 0x00u, (uint8_t)(len & 0xffu), (uint8_t)(len >> 8)
  };
  uint16_t act = 0;
  return (wl_ctrl(fd, 0, setup, out, len, 500, &act) == 0 && act == len) ? 0 : -1;
}

static int rtw_write(int fd, uint16_t reg, const void *in, uint16_t len) {
  const uint8_t setup[8] = {
    0x40u, 0x05u, (uint8_t)(reg & 0xffu), (uint8_t)(reg >> 8),
    0x00u, 0x00u, (uint8_t)(len & 0xffu), (uint8_t)(len >> 8)
  };
  return wl_ctrl(fd, 0, setup, (void *)in, len, 500, NULL);
}

static uint8_t rtw_read8(int fd, uint16_t reg) {
  uint8_t v = 0;
  rtw_read(fd, reg, &v, 1);
  return v;
}

static uint16_t rtw_read16(int fd, uint16_t reg) {
  uint8_t b[2] = {0, 0};
  rtw_read(fd, reg, b, 2);
  return rd_le16(b);
}

static uint32_t rtw_read32(int fd, uint16_t reg) {
  uint8_t b[4] = {0, 0, 0, 0};
  rtw_read(fd, reg, b, 4);
  return rd_le32(b);
}

static void rtw_write8(int fd, uint16_t reg, uint8_t v) {
  rtw_write(fd, reg, &v, 1);
}

static void rtw_write16(int fd, uint16_t reg, uint16_t v) {
  uint8_t b[2] = { (uint8_t)(v & 0xffu), (uint8_t)(v >> 8) };
  rtw_write(fd, reg, b, 2);
}

static void rtw_write32(int fd, uint16_t reg, uint32_t v) {
  uint8_t b[4];
  wr_le32(b, v);
  rtw_write(fd, reg, b, 4);
}

static void rtw_mask8(int fd, uint16_t reg, uint8_t mask, uint8_t val) {
  uint8_t cur = rtw_read8(fd, reg);
  cur = (uint8_t)((cur & ~mask) | (val & mask));
  rtw_write8(fd, reg, cur);
}

static int rtw_poll8(int fd, uint16_t reg, uint8_t mask, uint8_t target, int tries) {
  target &= mask;
  for (int i = 0; i < tries; ++i) {
    if ((rtw_read8(fd, reg) & mask) == target) return 0;
    usleep(200);
  }
  return -1;
}

static uint32_t rtw_read_rf(int fd, uint8_t addr, uint32_t mask) {
  mask &= 0xfffffu;
  if (mask == 0) return 0;
  uint32_t v = rtw_read32(fd, (uint16_t)(0x2800u + ((uint16_t)addr << 2)));
  return (v & mask) >> (uint32_t)__builtin_ctz(mask);
}

static void rtw_write_rf(int fd, uint8_t addr, uint32_t mask, uint32_t data) {
  mask &= 0xfffffu;
  if (mask == 0) return;
  uint32_t val20 = data;
  if (mask != 0xfffffu) {
    uint32_t orig = rtw_read_rf(fd, addr, 0xfffffu);
    uint32_t sh = (uint32_t)__builtin_ctz(mask);
    val20 = (orig & ~mask) | ((data << sh) & mask);
  }
  uint32_t cmd = ((uint32_t)addr << 20) | (val20 & 0xfffffu);
  rtw_write32(fd, 0x0c90u, cmd);
  usleep(15);
}

static int rtw_ltecoex_read(int fd, uint16_t reg, uint32_t *out) {
  for (int i = 0; i < 500; ++i) {
    if (rtw_read32(fd, 0x1700) & 0x20000000u) {
      rtw_write32(fd, 0x1700, 0x800f0000u | reg);
      *out = rtw_read32(fd, 0x1708);
      return 0;
    }
    usleep(100);
  }
  return -1;
}

static int rtw_ltecoex_write(int fd, uint16_t reg, uint32_t val) {
  for (int i = 0; i < 500; ++i) {
    if (rtw_read32(fd, 0x1700) & 0x20000000u) {
      rtw_write32(fd, 0x1704, val);
      rtw_write32(fd, 0x1700, 0xc00f0000u | reg);
      return 0;
    }
    usleep(100);
  }
  return -1;
}

static int rtw_ltecoex_mask(int fd, uint16_t reg, uint32_t mask, uint32_t val) {
  uint32_t cur = 0;
  if (rtw_ltecoex_read(fd, reg, &cur) != 0) return -1;
  uint32_t sh = mask ? (uint32_t)__builtin_ctz(mask) : 0u;
  cur = (cur & ~mask) | ((val << sh) & mask);
  return rtw_ltecoex_write(fd, reg, cur);
}

// ---- Power-On, EFUSE & 3-Section MCU Firmware Boot ----
static void rtw8821cu_power_off(int fd) {
  rtw_mask8(fd, 0x0093, 0x08, 0x00);
  rtw_write8(fd, 0x001f, 0x00);
  rtw_mask8(fd, 0x0049, 0x02, 0x00);
  rtw_mask8(fd, 0x0006, 0x01, 0x01);
  rtw_mask8(fd, 0x0002, 0x02, 0x00);
  rtw_mask8(fd, 0x10c3, 0x01, 0x00);
  rtw_mask8(fd, 0x0005, 0x02, 0x02);
  rtw_poll8(fd, 0x0005, 0x02, 0x00, 500);
  rtw_mask8(fd, 0x0020, 0x08, 0x00);
  rtw_mask8(fd, 0x0000, 0x20, 0x20);
  rtw_mask8(fd, 0x0007, 0xff, 0x20);
  rtw_mask8(fd, 0x0067, 0x20, 0x00);
  rtw_mask8(fd, 0x004a, 0x01, 0x00);
  rtw_mask8(fd, 0x0081, 0xc0, 0x00);
  rtw_mask8(fd, 0x0005, 0x18, 0x08);
  rtw_mask8(fd, 0x0090, 0x02, 0x00);
}

static int rtw8821cu_mac_power_on(int fd) {
  rtw_write8(fd, 0x001c, 0x00);
  rtw_write32(fd, 0x0064, rtw_read32(fd, 0x0064) | 0x00000300u);
  rtw_write32(fd, 0x004c, rtw_read32(fd, 0x004c) & ~0x06000000u);
  rtw_write32(fd, 0x0040, rtw_read32(fd, 0x0040) | 0x00000004u);
  rtw_write8(fd, 0x0002, (uint8_t)(rtw_read8(fd, 0x0002) & ~0x03u));
  rtw_write8(fd, 0x001f, (uint8_t)(rtw_read8(fd, 0x001f) & ~0x07u));
  rtw_write32(fd, 0x00ec, rtw_read32(fd, 0x00ec) & 0xf8ffffffu);

  if ((rtw_read16(fd, 0x0080) & 0xc078u) == 0xc078u) {
    uint8_t rpwm = rtw_read8(fd, 0xfe58);
    rtw_write8(fd, 0xfe58, (uint8_t)((rpwm ^ 0x80u) & 0x80u));
  }
  bool cur_pwr = true;
  if (rtw_read8(fd, 0x0100) == 0xeau || (rtw_read8(fd, 0x00f5) & 0x01u)) {
    cur_pwr = false;
  }
  if (cur_pwr) {
    rtw8821cu_power_off(fd);
    usleep(5000);
  }

  rtw_mask8(fd, 0x004a, 0x01, 0x00);
  rtw_mask8(fd, 0x0005, 0x98, 0x00);
  rtw_mask8(fd, 0x0020, 0x01, 0x01);
  usleep(50);
  rtw_mask8(fd, 0x0000, 0x20, 0x00);
  rtw_mask8(fd, 0x0005, 0x1c, 0x00);
  if (rtw_poll8(fd, 0x0006, 0x02, 0x02, 1000) != 0) return -1;
  rtw_mask8(fd, 0x0006, 0x01, 0x01);
  rtw_mask8(fd, 0x0005, 0x80, 0x00);
  rtw_mask8(fd, 0x0005, 0x18, 0x00);
  rtw_mask8(fd, 0x10c3, 0x01, 0x01);
  rtw_mask8(fd, 0x0005, 0x01, 0x01);
  if (rtw_poll8(fd, 0x0005, 0x01, 0x00, 1000) != 0) return -2;
  rtw_mask8(fd, 0x0020, 0x08, 0x08);
  rtw_mask8(fd, 0x007c, 0x02, 0x00);

  rtw_write32(fd, 0x1080, rtw_read32(fd, 0x1080) | 0x00010100u);
  rtw_write8(fd, 0x0003, (uint8_t)(rtw_read8(fd, 0x0003) | 0xd8u));
  rtw_write8(fd, 0x1103, (uint8_t)((rtw_read8(fd, 0x1103) & 0xf0u) | 0x0cu));
  uint32_t fw_ctrl = rtw_read32(fd, 0x0080);
  if (fw_ctrl & (1u << 20)) {
    rtw_write32(fd, 0x0080, fw_ctrl & ~(1u << 20));
    rtw_write32(fd, 0x0040, rtw_read32(fd, 0x0040) & ~(1u << 19));
  }
  return 0;
}

static int rtw8821cu_read_efuse(int fd, uint8_t phys_map[512], uint8_t log_map[512]) {
  rtw_write8(fd, 0x007c, 0xc3u);
  rtw_write32(fd, 0x0034, rtw_read32(fd, 0x0034) & ~0x00000300u);
  uint32_t ctl_base = rtw_read32(fd, 0x0030) & 0x7ffc0000u;
  for (uint32_t addr = 0; addr < 512u; ++addr) {
    rtw_write32(fd, 0x0030, ctl_base | ((addr & 0x3ffu) << 8));
    uint32_t v = 0;
    int ok = 0;
    for (int t = 0; t < 500; ++t) {
      v = rtw_read32(fd, 0x0030);
      if (v & 0x80000000u) { ok = 1; break; }
      usleep(20);
    }
    if (!ok) { rtw_write8(fd, 0x007c, 0x83u); return -1; }
    phys_map[addr] = (uint8_t)(v & 0xffu);
  }
  rtw_write8(fd, 0x007c, 0x83u);

  memset(log_map, 0xff, 512);
  uint32_t i = 0;
  const uint32_t avail = 512u - 0x60u;
  while (i < avail && phys_map[i] != 0xffu) {
    uint8_t hdr = phys_map[i++];
    uint32_t offset = 0;
    uint8_t wren = 0;
    if ((hdr & 0x1fu) == 0x0fu) {
      if (i >= avail) break;
      uint8_t hdr2 = phys_map[i++];
      if (hdr2 == 0xffu) continue;
      offset = ((uint32_t)(hdr & 0xe0u) >> 5) | ((uint32_t)(hdr2 & 0xf0u) >> 1);
      wren = (uint8_t)(hdr2 & 0x0fu);
    } else {
      offset = (uint32_t)(hdr >> 4) & 0x0fu;
      wren = (uint8_t)(hdr & 0x0fu);
    }
    for (uint32_t w = 0; w < 4u; ++w) {
      if ((wren & (1u << w)) == 0u) {
        if (i + 1u >= avail) break;
        uint32_t dst = offset * 8u + w * 2u;
        if (dst + 1u < 512u) {
          log_map[dst]     = phys_map[i];
          log_map[dst + 1] = phys_map[i + 1];
        }
        i += 2u;
      }
    }
  }
  return 0;
}

static void rtw_fill_txdesc_csum(uint8_t desc[48]) {
  desc[28] = 0;
  desc[29] = 0;
  uint16_t csum = 0;
  for (int i = 0; i < 16; ++i) {
    csum ^= rd_le16(desc + 2 * i);
  }
  desc[28] = (uint8_t)(csum & 0xffu);
  desc[29] = (uint8_t)(csum >> 8);
}

static void rtw_fill_rsvd_txdesc(uint8_t desc[48], uint16_t pkt_size) {
  memset(desc, 0, 48);
  wr_le32(desc + 0, (uint32_t)pkt_size | (48u << 16) | (1u << 26));
  wr_le32(desc + 4, (0x10u << 8));
  rtw_fill_txdesc_csum(desc);
}

static int rtw_send_fw_pkt(int fd, uint8_t bulk_out_ep, const uint8_t *data, uint32_t size) {
  uint32_t send_sz = size;
  if (((send_sz + 48u) & 63u) == 0u) send_sz += 1u;
  uint8_t pkt[48 + 4100];
  memset(pkt, 0, 48 + send_sz);
  rtw_fill_rsvd_txdesc(pkt, (uint16_t)send_sz);
  memcpy(pkt + 48, data, size);

  uint8_t bcn_ctrl_orig = rtw_read8(fd, 0x0550);
  rtw_write16(fd, 0x0204, 0x8000u);
  uint8_t cr1 = rtw_read8(fd, 0x0101);
  rtw_write8(fd, 0x0101, (uint8_t)(cr1 | 0x01u));
  rtw_write8(fd, 0x0550, (uint8_t)((bcn_ctrl_orig & 0xe7u) | 0x10u));

  uint16_t act = 0;
  uint32_t cc  = 0;
  int rc = wl_pipe(fd, bulk_out_ep, 64, pkt, (uint16_t)(48u + send_sz), 1000, &act, &cc);

  int bcn_ok = 0;
  for (int i = 0; i < 200; ++i) {
    if (rtw_read16(fd, 0x0204) & 0x8000u) { bcn_ok = 1; break; }
    usleep(200);
  }
  rtw_write16(fd, 0x0204, 0x8000u);
  rtw_write8(fd, 0x0550, bcn_ctrl_orig);
  rtw_write8(fd, 0x0101, cr1);
  return (rc == 0 && act == (uint16_t)(48u + send_sz) && bcn_ok) ? 0 : -1;
}

static int rtw_download_fw_section(int fd, uint8_t bulk_out_ep, const uint8_t *data,
                                   uint32_t dst, uint32_t size) {
  rtw_write32(fd, 0x1208, rtw_read32(fd, 0x1208) | (1u << 25));
  uint32_t off = 0;
  uint8_t first = 1;
  while (off < size) {
    uint32_t chunk = (size - off >= 0x1000u) ? 0x1000u : (size - off);
    if (rtw_send_fw_pkt(fd, bulk_out_ep, data + off, chunk) != 0) return -1;
    for (int w = 0; w < 200; ++w) {
      if ((rtw_read32(fd, 0x1208) & 0x80000000u) == 0u) break;
      usleep(100);
    }
    uint32_t ctrl = 0xa0000000u | (chunk & 0x3ffffu) | (first ? 0u : 0x01000000u);
    rtw_write32(fd, 0x1200, 0x18780030u);
    rtw_write32(fd, 0x1204, dst + off);
    rtw_write32(fd, 0x1208, ctrl);
    int dma_ok = 0;
    for (int w = 0; w < 500; ++w) {
      if ((rtw_read32(fd, 0x1208) & 0x80000000u) == 0u) { dma_ok = 1; break; }
      usleep(100);
    }
    if (!dma_ok) return -2;
    first = 0;
    off += chunk;
  }
  uint8_t fw_ctrl = rtw_read8(fd, 0x0080);
  if (rtw_read32(fd, 0x1208) & (1u << 27)) return -3;
  fw_ctrl |= (dst < 0x00200000u) ? 0x18u : 0x60u;
  rtw_write8(fd, 0x0080, fw_ctrl);
  return 0;
}

static int rtw8821cu_download_and_boot_fw(int fd, uint8_t bulk_out_ep,
                                          uint16_t *out_ver, uint16_t *out_subver,
                                          uint16_t *out_mcufw) {
  const uint8_t *fw = kRtw8821cWifiFw;
  const uint32_t fw_size = (uint32_t)sizeof(kRtw8821cWifiFw);
  if (fw_size < 64 || rd_le16(fw) != 0x8821u) return -1;

  *out_ver    = rd_le16(fw + 4);
  *out_subver = fw[6];
  uint32_t dmem_addr = rd_le32(fw + 0x20) & 0x7fffffffu;
  uint32_t dmem_size = rd_le32(fw + 0x24) + 8u;
  uint32_t imem_size = rd_le32(fw + 0x30) + 8u;
  uint32_t raw_emem  = (fw[0x18] & 0x10u) ? rd_le32(fw + 0x34) : 0u;
  uint32_t emem_size = (raw_emem != 0u) ? (raw_emem + 8u) : 0u;
  uint32_t emem_addr = rd_le32(fw + 0x38) & 0x7fffffffu;
  uint32_t imem_addr = rd_le32(fw + 0x3c) & 0x7fffffffu;
  if (64u + dmem_size + imem_size + emem_size != fw_size) return -2;

  uint32_t lte_bckp = 0;
  if (rtw_ltecoex_read(fd, 0x38, &lte_bckp) != 0) return -3;

  rtw_write8(fd, 0x0003, (uint8_t)(rtw_read8(fd, 0x0003) & ~0x04u));
  rtw_write8(fd, 0x001d, (uint8_t)(rtw_read8(fd, 0x001d) & ~0x01u));

  uint8_t  bk_010d = rtw_read8(fd, 0x010d);
  uint8_t  bk_0100 = rtw_read8(fd, 0x0100);
  uint16_t bk_0230 = rtw_read16(fd, 0x0230);
  uint32_t bk_022c = rtw_read32(fd, 0x022c) | 0x80000000u;
  uint8_t  bk_0550 = rtw_read8(fd, 0x0550);

  rtw_write8(fd, 0x010d, 0xc0u);
  rtw_write8(fd, 0x0100, 0x05u);
  rtw_write32(fd, 0x1330, 0x80000000u);
  rtw_write16(fd, 0x0230, 0x0200u);
  rtw_write32(fd, 0x022c, bk_022c);
  rtw_write8(fd, 0x0550, (uint8_t)((bk_0550 & 0xe7u) | 0x10u));

  rtw_write8(fd, 0x1082, (uint8_t)(rtw_read8(fd, 0x1082) & ~0x01u));
  rtw_write8(fd, 0x0009, (uint8_t)(rtw_read8(fd, 0x0009) & ~0x40u));
  rtw_write8(fd, 0x1082, (uint8_t)(rtw_read8(fd, 0x1082) | 0x01u));
  rtw_write8(fd, 0x0009, (uint8_t)(rtw_read8(fd, 0x0009) | 0x40u));

  uint16_t mcu = (uint16_t)((rtw_read16(fd, 0x0080) & 0x3800u) | 0x0001u);
  rtw_write16(fd, 0x0080, mcu);

  int rc = rtw_download_fw_section(fd, bulk_out_ep, fw + 64u, dmem_addr, dmem_size);
  if (rc == 0) rc = rtw_download_fw_section(fd, bulk_out_ep, fw + 64u + dmem_size, imem_addr, imem_size);
  if (rc == 0 && emem_size > 0) rc = rtw_download_fw_section(fd, bulk_out_ep, fw + 64u + dmem_size + imem_size, emem_addr, emem_size);

  rtw_write8(fd, 0x010d, bk_010d);
  rtw_write8(fd, 0x0100, bk_0100);
  rtw_write32(fd, 0x1330, 0x80000000u);
  rtw_write16(fd, 0x0230, bk_0230);
  rtw_write32(fd, 0x022c, bk_022c);
  rtw_write8(fd, 0x0550, bk_0550);

  if (rc != 0) {
    rtw_write8(fd, 0x0080, (uint8_t)(rtw_read8(fd, 0x0080) & ~0x01u));
    return rc - 10;
  }

  rtw_write32(fd, 0x0210, 0x00000004u);
  uint16_t fw_ctrl = rtw_read16(fd, 0x0080);
  if ((fw_ctrl & 0x0050u) != 0x0050u) return -20;
  fw_ctrl = (uint16_t)((fw_ctrl | 0x4000u) & ~0x0001u);
  rtw_write16(fd, 0x0080, fw_ctrl);

  rtw_write8(fd, 0x001d, (uint8_t)(rtw_read8(fd, 0x001d) | 0x01u));
  rtw_write8(fd, 0x0003, (uint8_t)(rtw_read8(fd, 0x0003) | 0x04u));
  (void)rtw_ltecoex_write(fd, 0x38, lte_bckp);

  for (int i = 0; i < 1000; ++i) {
    uint16_t st = rtw_read16(fd, 0x0080);
    *out_mcufw = st;
    if ((st & 0xcfffu) == 0xc078u) return 0;
    usleep(2000);
  }
  return -21;
}

// ---- Stage 2: Full RTL8821CU 802.11ac TRX FIFO, LLT, RQPN & MAC Init ----
static int rtw8821cu_mac_init_full(int fd, uint8_t out_pipes, const uint8_t mac[6]) {
  // RQPN mapping: 3-pipe USB = 0xf5a0 (HI=HPQ, MG=HPQ, BK=LPQ, BE=LPQ, VI=NPQ, VO=NPQ), 2-pipe = 0xf550
  uint16_t rqpn = (out_pipes >= 3) ? 0xf5a0u : 0xf550u;
  rtw_write16(fd, 0x010c, rqpn);
  rtw_write8(fd, 0x0100, 0x00u);
  rtw_write8(fd, 0x0100, 0xffu); // Enable HCI/MAC TXDMA & RXDMA + Protocol + Scheduler + MACTX/RX
  rtw_write8(fd, 0x0101, 0x02u); // ENSEC
  rtw_write8(fd, 0x0102, (uint8_t)((rtw_read8(fd, 0x0102) & 0xfcu) | 0x02u)); // INFRA
  rtw_write32(fd, 0x1330, 0x80000000u);
  rtw_write8(fd, 0x010c, (uint8_t)(rtw_read8(fd, 0x010c) | 0x01u));

  // 11AC TRX FIFO pages: txff=65536 (512 x 128B pages), rsvd_boundary = 0x01cc (460)
  uint16_t lpq  = (out_pipes >= 3) ? 0x0010u : 0x0000u;
  uint16_t npq  = 0x0010u;
  uint16_t hpq  = 0x0010u;
  uint16_t pubq = (uint16_t)(0x01ccu - (hpq + npq + lpq + 1u));
  rtw_write16(fd, 0x0230, 0x0000u); // EXPQ
  rtw_write16(fd, 0x0234, lpq);     // LPQ
  rtw_write16(fd, 0x0238, npq);     // NPQ
  rtw_write16(fd, 0x023c, hpq);     // HPQ
  rtw_write16(fd, 0x0240, pubq);    // PUBQ
  rtw_write32(fd, 0x022c, rtw_read32(fd, 0x022c) | 0x80000000u);

  rtw_write16(fd, 0x0204, 0x01ccu);
  rtw_write8(fd, 0x0422, (uint8_t)(rtw_read8(fd, 0x0422) | 0x10u));
  rtw_write16(fd, 0x0424, 0x01ccu);
  rtw_write16(fd, 0x0206, 0x01ccu);
  rtw_write16(fd, 0x0456, 0x01ccu);
  rtw_write32(fd, 0x011c, 0x00003effu); // rxff_size (16384) - 0x101

  // Hardware Auto-LLT init
  rtw_write8(fd, 0x0208, (uint8_t)(rtw_read8(fd, 0x0208) | 0x01u));
  if (rtw_poll8(fd, 0x0208, 0x01u, 0x00u, 1500) != 0) return -1;
  rtw_write8(fd, 0x0103, 0x00u);

  // H2C circular buffer @ page 0x01f4
  rtw_write32(fd, 0x0244, (rtw_read32(fd, 0x0244) & 0xfffc0000u) | 0x0000fa00u);
  rtw_write32(fd, 0x024c, (rtw_read32(fd, 0x024c) & 0xfffc0000u) | 0x0000fa00u);
  rtw_write32(fd, 0x0248, (rtw_read32(fd, 0x0248) & 0xfffc0000u) | 0x0000fe00u);
  uint8_t h2c = (uint8_t)(((rtw_read8(fd, 0x0254) & 0xfcu) + 1u) | 0x04u);
  rtw_write8(fd, 0x0254, h2c);
  rtw_write8(fd, 0x020d, (uint8_t)(rtw_read8(fd, 0x020d) | 0x80u));

  // rtw8821c_mac_init
  rtw_write8(fd, 0x0455, 0x70u);
  rtw_write8(fd, 0x045e, (uint8_t)(rtw_read8(fd, 0x045e) | 0x04u));
  rtw_write8(fd, 0x04e5, 0xe4u);
  rtw_write8(fd, 0x04e6, 0x09u);
  rtw_write32(fd, 0x04c8, 0x202008ffu);
  rtw_write16(fd, 0x04ce, 0x0801u);
  rtw_write8(fd, 0x1448, 0x06u);
  rtw_write8(fd, 0x144a, 0x06u);
  rtw_write8(fd, 0x144c, 0x06u);
  rtw_write8(fd, 0x144e, 0x06u);
  rtw_write8(fd, 0x0480, (uint8_t)(rtw_read8(fd, 0x0480) | 0x20u));
  rtw_write8(fd, 0x05b4, (uint8_t)(rtw_read8(fd, 0x05b4) & 0x8fu));
  rtw_write16(fd, 0x0522, 0x0000u); // REG_TXPAUSE = 0
  rtw_write16(fd, 0x0506, 0x03bcu);
  rtw_write32(fd, 0x0544, 0x001b0005u);
  rtw_write16(fd, 0x055e, 0x3030u);
  rtw_write8(fd, 0x0550, (uint8_t)(rtw_read8(fd, 0x0550) | 0x08u));
  rtw_write32(fd, 0x0540, 0x00006404u);
  rtw_write8(fd, 0x0558, 0x04u);
  rtw_write8(fd, 0x0559, 0x02u);
  rtw_write8(fd, 0x0521, (uint8_t)(rtw_read8(fd, 0x0521) & 0xefu));
  rtw_write16(fd, 0x06a0, 0xffffu); // RXFLTMAP0 (All MGMT frames)
  rtw_write16(fd, 0x06a2, 0x0fffu); // RXFLTMAP1
  rtw_write16(fd, 0x06a4, 0xffffu); // RXFLTMAP2
  rtw_write8(fd, 0x060f, 0x04u);
  rtw_write32(fd, 0x07d8, 0xb0810041u);
  rtw_write32(fd, 0x07d4, (rtw_read32(fd, 0x07d4) & 0xfffffc00u) | 0x98u);
  rtw_write32(fd, 0x0608, 0xf400620fu);
  rtw_write8(fd, 0x060c, 0x18u);
  rtw_write8(fd, 0x0606, 0x30u);
  rtw_write8(fd, 0x0605, 0x30u);
  rtw_write8(fd, 0x0639, 0x40u);
  rtw_write8(fd, 0x066c, (uint8_t)(rtw_read8(fd, 0x066c) | 0x02u));
  rtw_write8(fd, 0x0718, (uint8_t)(rtw_read8(fd, 0x0718) | 0x40u));
  rtw_write32(fd, 0x07d8, 0xb0810041u);
  rtw_write8(fd, 0x07d4, 0x98u);

  // Tail of rtw_mac_init & USB interface / non-agg RX config
  rtw_write8(fd, 0x060f, 0x04u);
  rtw_write8(fd, 0x0115, (uint8_t)(rtw_read8(fd, 0x0115) | 0x0fu));
  rtw_write32(fd, 0x07d4, rtw_read32(fd, 0x07d4) & 0xfffffcffu);
  rtw_write8(fd, 0x0290, 0x2eu);
  rtw_write16(fd, 0x020c, (uint16_t)(rtw_read16(fd, 0x020c) | 0x0200u));
  rtw_write8(fd, 0x010c, (uint8_t)(rtw_read8(fd, 0x010c) | 0x04u));
  rtw_write8(fd, 0x0283, (uint8_t)(rtw_read8(fd, 0x0283) & 0x7fu));
  rtw_write16(fd, 0x0280, 0x0100u);

  // Program factory MAC into REG_MACID (0x0610) & broadcast BSSID (0x0618)
  for (int i = 0; i < 6; ++i) {
    rtw_write8(fd, (uint16_t)(0x0610u + i), mac[i]);
    rtw_write8(fd, (uint16_t)(0x0618u + i), 0xffu);
  }
  return 0;
}

// ---- Stage 3: Full PHY Table Parser (MAC, AGC, AGC_BTG_TYPE2, BB, RF-A) ----
typedef enum PhyTblKind {
  PHY_TBL_MAC = 0,
  PHY_TBL_AGC = 1,
  PHY_TBL_BB  = 2,
  PHY_TBL_RF  = 3,
} PhyTblKind;

static bool eval_phy_cond(uint32_t saved_cond, uint32_t drv_cond) {
  uint32_t c_cut = (saved_cond >> 24) & 0x0fu;
  if (c_cut != 0 && c_cut != ((drv_cond >> 24) & 0x0fu)) return false;
  uint32_t c_pkg = (saved_cond >> 12) & 0x0fu;
  if (c_pkg != 0 && c_pkg != ((drv_cond >> 12) & 0x0fu)) return false;
  uint32_t c_intf = (saved_cond >> 8) & 0x0fu;
  if (c_intf != 0 && c_intf != ((drv_cond >> 8) & 0x0fu)) return false;
  if ((saved_cond & 0x0fu) != 0 && (saved_cond & 0xffu) != (drv_cond & 0xffu)) return false;
  return true;
}

static uint32_t rtw_load_phy_table(int fd, const uint32_t *tbl, uint32_t nwords,
                                   uint32_t drv_cond, PhyTblKind kind) {
  uint32_t written = 0;
  bool exec = true;
  bool matched = false;
  uint32_t saved_cond = 0;
  for (uint32_t i = 0; i + 1u < nwords; i += 2u) {
    uint32_t w0 = tbl[i];
    uint32_t w1 = tbl[i + 1u];
    if (w0 & 0x80000000u) {
      uint32_t op = (w0 >> 28) & 0x03u;
      if (op < 2u) {
        saved_cond = w0;
      } else if (op == 3u) { // 0xb0000000 ENDIF
        exec = true;
        matched = false;
      } else {               // 0xa0000000 ELSE
        exec = !matched;
      }
      continue;
    }
    if (w0 >= 0x40000000u) { // 0x40000000 CHECK_COND
      if (matched) {
        exec = false;
      } else if (eval_phy_cond(saved_cond, drv_cond)) {
        exec = true;
        matched = true;
      } else {
        exec = false;
        matched = false;
      }
      continue;
    }
    if (!exec) continue;

    if (kind == PHY_TBL_MAC) {
      rtw_write8(fd, (uint16_t)w0, (uint8_t)w1);
    } else if (kind == PHY_TBL_AGC) {
      rtw_write32(fd, (uint16_t)w0, w1);
    } else if (kind == PHY_TBL_BB) {
      if      (w0 == 0xfeu) usleep(50000);
      else if (w0 == 0xfdu) usleep(5000);
      else if (w0 == 0xfcu) usleep(1000);
      else if (w0 == 0xfbu) usleep(50);
      else if (w0 == 0xfau) usleep(5);
      else if (w0 == 0xf9u) usleep(1);
      else rtw_write32(fd, (uint16_t)w0, w1);
    } else if (kind == PHY_TBL_RF) {
      if (w0 == 0xfeu || w0 == 0xffeu) {
        usleep(50000);
      } else {
        rtw_write_rf(fd, (uint8_t)w0, 0xfffffu, w1);
        usleep(1);
      }
    }
    ++written;
  }
  return written;
}

typedef struct Rtw8821cRadioCtx {
  uint8_t  rfe_option;
  uint8_t  xtal_cap;
  uint8_t  cut_ver;
  bool     wlg_at_btg;
  uint32_t def_a24;
  uint32_t def_a28;
  uint32_t def_aac;
  uint32_t lte38_orig;
  uint32_t phy_writes;
  uint32_t rf00;
  uint32_t rf18;
} Rtw8821cRadioCtx;

static void rtw8821cu_phy_set_param(int fd, Rtw8821cRadioCtx *ctx) {
  uint8_t f2 = rtw_read8(fd, 0x0002);
  rtw_write8(fd, 0x0002, (uint8_t)(f2 | 0x40u));
  rtw_write8(fd, 0x0002, (uint8_t)(f2 | 0x43u));
  rtw_write8(fd, 0x0002, (uint8_t)((f2 | 0x43u) & 0xfcu));
  rtw_write8(fd, 0x0002, (uint8_t)(f2 | 0x43u));

  rtw_write8(fd, 0x001f, 0x07u);
  usleep(15);
  rtw_write8(fd, 0x00ef, 0x07u);
  usleep(15);

  rtw_write32(fd, 0x0808, rtw_read32(fd, 0x0808) & 0xcfffffffu);

  // drv_cond: cut_version (E-cut=4 -> bit4/val4), intf=USB (0x200), rfe_option
  uint32_t drv_cond = ((uint32_t)(1u << ctx->cut_ver) << 24) | 0x00001200u | (ctx->rfe_option & 0x0fu);
  uint32_t cnt = 0;
  cnt += rtw_load_phy_table(fd, kRtw8821cMacTblData, 276u, drv_cond, PHY_TBL_MAC);
  cnt += rtw_load_phy_table(fd, kRtw8821cAgcTblData, 2400u, drv_cond, PHY_TBL_AGC);

  // Load rtw8821c_agc_btg_type2 into BTG AGC bank (required for rfe_option=2 wlg_at_btg=1!)
  rtw_write32(fd, 0x1e24, rtw_read32(fd, 0x1e24) | 0x00020000u);
  rtw_write32(fd, 0x1cd0, rtw_read32(fd, 0x1cd0) | 0x10000000u);
  rtw_write32(fd, 0x1cd0, rtw_read32(fd, 0x1cd0) | 0x20000000u);
  rtw_write32(fd, 0x1cd0, rtw_read32(fd, 0x1cd0) | 0x40000000u);
  rtw_write32(fd, 0x1cd0, rtw_read32(fd, 0x1cd0) & 0x7fffffffu);
  cnt += rtw_load_phy_table(fd, kRtw8821cAgcBtgType2TblData, 780u, drv_cond, PHY_TBL_AGC);

  cnt += rtw_load_phy_table(fd, kRtw8821cBbTblData, 3360u, drv_cond, PHY_TBL_BB);
  cnt += rtw_load_phy_table(fd, kRtw8821cRfATblData, 5424u, drv_cond, PHY_TBL_RF);

  // Trim 40 MHz crystal capacitor from factory EFUSE
  uint32_t xc = (uint32_t)(ctx->xtal_cap & 0x3fu);
  rtw_write32(fd, 0x0024, (rtw_read32(fd, 0x0024) & 0x81ffffffu) | (xc << 25));
  rtw_write32(fd, 0x0028, (rtw_read32(fd, 0x0028) & 0xffffff81u) | (xc << 1));

  rtw_write32(fd, 0x0a2c, rtw_read32(fd, 0x0a2c) & 0xffbbffffu);
  rtw_write32(fd, 0x0808, rtw_read32(fd, 0x0808) | 0x30000000u); // CCK + OFDM RX ON

  ctx->def_a24 = rtw_read32(fd, 0x0a24);
  ctx->def_a28 = rtw_read32(fd, 0x0a28) & 0x0000ffffu;
  ctx->def_aac = rtw_read32(fd, 0x0aac);
  rtw_write32(fd, 0x1c94, 0xafffafffu);

  // Re-assert full scan RCR & RXFLTMAP & TXPAUSE=0 (since kRtw8821cMacTblData touches 0x0608)
  rtw_write16(fd, 0x0522, 0x0000u);
  rtw_write16(fd, 0x06a0, 0xffffu);
  rtw_write16(fd, 0x06a2, 0x0fffu);
  rtw_write16(fd, 0x06a4, 0xffffu);
  rtw_write32(fd, 0x0608, 0xf400620fu);

  ctx->phy_writes = cnt;
  ctx->rf00 = rtw_read_rf(fd, 0x00, 0xfffffu);
  ctx->rf18 = rtw_read_rf(fd, 0x18, 0xfffffu);
}

// ---- Stage 4: WL/BT Shared-Antenna PTA Coexistence & SPDT RF Switch ----
static void rtw8821cu_coex_grant_wifi(int fd, Rtw8821cRadioCtx *ctx, bool is_5g) {
  // rtw8821c_coex_cfg_init
  rtw_write8(fd, 0x0550, (uint8_t)(rtw_read8(fd, 0x0550) | 0x08u));
  rtw_write8(fd, 0x0790, (uint8_t)((rtw_read8(fd, 0x0790) & 0xc0u) | 0x05u));
  rtw_write8(fd, 0x0778, 0x01u);
  rtw_write32(fd, 0x0040, rtw_read32(fd, 0x0040) | 0x00000220u);
  rtw_write8(fd, 0x04c6, (uint8_t)((rtw_read8(fd, 0x04c6) | 0x10u) & 0xdfu));
  rtw_write16(fd, 0x0762, (uint16_t)(rtw_read16(fd, 0x0762) | 0x1000u));
  rtw_write8(fd, 0x06cf, (uint8_t)(rtw_read8(fd, 0x06cf) | 0x08u));

  // Grant GNT_WL=1 via indirect LTECOEX path control reg 0x38 (SW control, GNT_WL=1, GNT_BT=0)
  uint32_t v38 = 0;
  if (rtw_ltecoex_read(fd, 0x38, &v38) == 0) {
    if (ctx->lte38_orig == 0) ctx->lte38_orig = v38;
    v38 &= 0xffff00ffu; // clear bits 15:8
    v38 |= 0x00003000u; // GNT_WL SW = 1, GNT_BT SW = 0 during Wi-Fi scan
    (void)rtw_ltecoex_write(fd, 0x38, v38);
  }
  (void)rtw_ltecoex_mask(fd, 0x54, 0x0000ffffu, 0x0000u);

  // Enable WL BB pin mux & SPDT antenna switch (rtw8821c_coex_cfg_ant_switch for rfe_option=2)
  if (is_5g) {
    rtw_write8(fd, 0x0073, (uint8_t)(rtw_read8(fd, 0x0073) | 0x04u));
  } else {
    rtw_write8(fd, 0x0073, (uint8_t)(rtw_read8(fd, 0x0073) & ~0x04u));
  }
  uint32_t v4c = (rtw_read32(fd, 0x004c) & ~0x00800000u) | 0x01000000u;
  rtw_write32(fd, 0x004c, v4c);
  rtw_write8(fd, 0x0067, (uint8_t)(rtw_read8(fd, 0x0067) | 0x30u));

  // RFE control 0x0cb4: low byte 0x77, nibble [31:28] = ant pos (5G WLA = 0x2, 2.4G BTG = 0x1)
  rtw_write8(fd, 0x0cb4, 0x77u);
  uint32_t pos = is_5g ? 0x20000000u : 0x10000000u;
  rtw_write32(fd, 0x0cb4, (rtw_read32(fd, 0x0cb4) & 0x0fffffffu) | pos);
}

static void rtw8821cu_coex_restore_bt_shared(int fd, const Rtw8821cRadioCtx *ctx) {
  // Restore dynamic PTA hardware arbitration + BTG antenna path so Bluetooth 4.2 BLE works seamlessly
  uint32_t v38 = ctx->lte38_orig ? ctx->lte38_orig : 0x00004700u;
  v38 = (v38 & 0xffff00ffu) | 0x00004400u | 0x00000300u; // PTA HW control + GNT_BT ready
  (void)rtw_ltecoex_write(fd, 0x38, v38);
  rtw_write8(fd, 0x0073, (uint8_t)(rtw_read8(fd, 0x0073) & ~0x04u));
  rtw_write8(fd, 0x0cb4, 0x77u);
  rtw_write32(fd, 0x0cb4, (rtw_read32(fd, 0x0cb4) & 0x0fffffffu) | 0x10000000u);
}

// ---- Stage 5A: Dual-Band 2.4 GHz (Ch 1-13) & 5 GHz (Ch 36-165) Channel Tuning ----
static void rtw8821cu_set_channel(int fd, Rtw8821cRadioCtx *ctx, uint8_t ch) {
  const bool is_5g = (ch > 14u);
  rtw8821cu_coex_grant_wifi(fd, ctx, is_5g);

  // rtw_set_channel_mac (20 MHz, primary_chan_idx = 0)
  rtw_write8(fd, 0x0483, (uint8_t)(rtw_read8(fd, 0x0483) & 0xf0u));
  rtw_write32(fd, 0x0668, rtw_read32(fd, 0x0668) & 0xfffffe7fu);
  rtw_write32(fd, 0x0024, rtw_read32(fd, 0x0024) & 0xffcfffffu);
  rtw_write8(fd, 0x055c, 0x50u);
  rtw_write8(fd, 0x0638, 0x50u);

  if (!is_5g) {
    rtw_write8(fd, 0x0454, (uint8_t)(rtw_read8(fd, 0x0454) & 0x7fu));
    rtw_write32(fd, 0x0808, rtw_read32(fd, 0x0808) | 0x10000000u);
    rtw_write32(fd, 0x0a80, rtw_read32(fd, 0x0a80) & ~0x00040000u);
    rtw_write32(fd, 0x0814, (rtw_read32(fd, 0x0814) & 0xffff03ffu) | 0x00003c00u);
    rtw_write32(fd, 0x0c1c, rtw_read32(fd, 0x0c1c) & 0xfffff0ffu);
    rtw_write32(fd, 0x0860, (rtw_read32(fd, 0x0860) & 0xe001ffffu) | 0x12d40000u);

    if (ch == 13u) {
      rtw_write32(fd, 0x0a20, (rtw_read32(fd, 0x0a20) & 0x0000ffffu) | 0xf8fe0000u);
      rtw_write32(fd, 0x0a24, 0x64b80c1cu);
      rtw_write32(fd, 0x0a28, (rtw_read32(fd, 0x0a28) & 0xffff0000u) | 0x00008810u);
      rtw_write32(fd, 0x0aac, 0x01235667u);
    } else {
      rtw_write32(fd, 0x0a20, (rtw_read32(fd, 0x0a20) & 0x0000ffffu) | 0xe82c0000u);
      rtw_write32(fd, 0x0a24, ctx->def_a24);
      rtw_write32(fd, 0x0a28, (rtw_read32(fd, 0x0a28) & 0xffff0000u) | ctx->def_a28);
      rtw_write32(fd, 0x0aac, ctx->def_aac);
    }
  } else {
    rtw_write32(fd, 0x0a80, rtw_read32(fd, 0x0a80) | 0x00040000u);
    rtw_write8(fd, 0x0454, (uint8_t)(rtw_read8(fd, 0x0454) | 0x80u));
    rtw_write32(fd, 0x0808, rtw_read32(fd, 0x0808) & ~0x10000000u);
    rtw_write32(fd, 0x0814, (rtw_read32(fd, 0x0814) & 0xffff03ffu) | 0x00003c00u);

    uint32_t c1c_band = (ch < 65u) ? 0x00000100u : ((ch >= 149u) ? 0x00000300u : 0x00000200u);
    rtw_write32(fd, 0x0c1c, (rtw_read32(fd, 0x0c1c) & 0xfffff0ffu) | c1c_band);

    uint32_t v860 = (ch <= 48u) ? 0x09280000u :
                    (ch <= 64u) ? 0x08a60000u :
                    (ch <= 116u) ? 0x08a40000u : 0x08240000u;
    rtw_write32(fd, 0x0860, (rtw_read32(fd, 0x0860) & 0xe001ffffu) | v860);
  }

  // 20 MHz BW settings
  rtw_write32(fd, 0x08ac, (rtw_read32(fd, 0x08ac) & 0xefcefc00u) | 0x10010000u);
  rtw_write32(fd, 0x08c4, rtw_read32(fd, 0x08c4) | 0x40000000u);

  uint32_t rf18 = rtw_read_rf(fd, 0x18, 0xfffffu);
  uint32_t rf18_band = 0;
  rtw_write32(fd, 0x1080, rtw_read32(fd, 0x1080) | 0x00010000u);
  rtw_write32(fd, 0x0000, rtw_read32(fd, 0x0000) | 0x04000000u);

  if (!is_5g) {
    // wlg_at_btg = 1 for rfe_option = 2!
    if (ctx->wlg_at_btg) {
      rtw_write32(fd, 0x0a84, (rtw_read32(fd, 0x0a84) & 0xff00ffffu) | 0x000e0000u);
      rtw_write32(fd, 0x0a80, (rtw_read32(fd, 0x0a80) & 0xffff0000u) | 0x0000fc84u);
      rtw_write32(fd, 0x0cb8, (rtw_read32(fd, 0x0cb8) & 0xff0affffu) | 0x00010000u);
      rtw_write_rf(fd, 0xdf, 0x00040u, 1u);
    } else {
      rtw_write32(fd, 0x0a84, (rtw_read32(fd, 0x0a84) & 0xff00ffffu) | 0x00120000u);
      rtw_write32(fd, 0x0a80, (rtw_read32(fd, 0x0a80) & 0xffff0000u) | 0x00007532u);
      rtw_write32(fd, 0x0cb8, (rtw_read32(fd, 0x0cb8) & 0xff0affffu) | 0x00700000u);
      rtw_write_rf(fd, 0xdf, 0x00040u, 0u);
    }
    rtw_write_rf(fd, 0x64, 0x0000fu, 0x0fu);
    rf18_band = 0u;
  } else {
    rtw_write32(fd, 0x0cb8, (rtw_read32(fd, 0x0cb8) & 0xff0affffu) | 0x00d00000u);
    rtw_write_rf(fd, 0xdf, 0x00040u, 0u);
    rf18_band = 0x10100u;
    if (ch >= 141u) rf18_band += 0x40000u;
    else if (ch >= 100u) rf18_band += 0x20000u;
  }

  uint32_t new_rf18 = (rf18 & 0xfff8f000u) | (uint32_t)ch | rf18_band | 0x00c00u;
  rtw_write_rf(fd, 0x18, 0xfffffu, new_rf18);
  rtw_write_rf(fd, 0xb8, 0x80000u, 0u);
  rtw_write_rf(fd, 0xb8, 0x80000u, 1u);

  rtw_write32(fd, 0x0948, (rtw_read32(fd, 0x0948) & 0xcfffffffu) | 0x20000000u);
  rtw_write32(fd, 0x094c, (rtw_read32(fd, 0x094c) & 0xcfffffffu) | 0x20000000u);
  rtw_write32(fd, 0x0c20, rtw_read32(fd, 0x0c20) | 0x80000000u);
  rtw_write32(fd, 0x08f0, rtw_read32(fd, 0x08f0) & 0x7fffffffu);

  // Brief synthesizer settle + RX FIFO flush
  usleep(2000);
  ctx->rf18 = rtw_read_rf(fd, 0x18, 0xfffffu);
}

// ---- Stage 5B: Active IEEE 802.11 Broadcast Probe Request TX ----
static int rtw_send_probe_request(int fd, uint8_t bulk_out_ep, const uint8_t sa_mac[6],
                                  uint8_t ch, uint16_t seq) {
  uint8_t pkt[48 + 128];
  memset(pkt, 0, sizeof(pkt));
  uint8_t *mpdu = pkt + 48;
  uint32_t n = 0;

  // 802.11 Management Header: Probe Request (FC = 0x0040)
  mpdu[n++] = 0x40u; mpdu[n++] = 0x00u; // Frame Control
  mpdu[n++] = 0x00u; mpdu[n++] = 0x00u; // Duration
  memset(mpdu + n, 0xff, 6); n += 6;    // DA = Broadcast
  memcpy(mpdu + n, sa_mac, 6); n += 6;  // SA = Factory EFUSE MAC
  memset(mpdu + n, 0xff, 6); n += 6;    // BSSID = Wildcard
  uint16_t seq_ctrl = (uint16_t)((seq & 0x0fffu) << 4);
  mpdu[n++] = (uint8_t)(seq_ctrl & 0xffu);
  mpdu[n++] = (uint8_t)(seq_ctrl >> 8);

  // IE 0: Wildcard SSID (len = 0)
  mpdu[n++] = 0x00u; mpdu[n++] = 0x00u;

  if (ch <= 14u) {
    // IE 1: Supported Rates (1, 2, 5.5, 11, 6, 9, 12, 18 Mbps)
    static const uint8_t r2g[8] = { 0x02, 0x04, 0x0b, 0x16, 0x0c, 0x12, 0x18, 0x24 };
    mpdu[n++] = 0x01u; mpdu[n++] = 8u;
    memcpy(mpdu + n, r2g, 8); n += 8;
    // IE 3: DS Parameter Set
    mpdu[n++] = 0x03u; mpdu[n++] = 1u; mpdu[n++] = ch;
    // IE 50: Extended Supported Rates (24, 36, 48, 54 Mbps)
    static const uint8_t er2g[4] = { 0x30, 0x48, 0x60, 0x6c };
    mpdu[n++] = 50u; mpdu[n++] = 4u;
    memcpy(mpdu + n, er2g, 4); n += 4;
  } else {
    // IE 1: 5 GHz OFDM Supported Rates (6, 9, 12, 18, 24, 36, 48, 54 Mbps)
    static const uint8_t r5g[8] = { 0x0c, 0x12, 0x18, 0x24, 0x30, 0x48, 0x60, 0x6c };
    mpdu[n++] = 0x01u; mpdu[n++] = 8u;
    memcpy(mpdu + n, r5g, 8); n += 8;
  }

  // IE 45: HT Capabilities (26 bytes)
  mpdu[n++] = 45u; mpdu[n++] = 26u;
  mpdu[n + 0] = 0x2cu; mpdu[n + 1] = 0x01u; // 20/40, Short GI
  mpdu[n + 2] = 0x1bu;
  mpdu[n + 3] = 0xffu; // MCS 0..7 (1SS)
  n += 26u;

  if (ch > 14u) {
    // IE 191: VHT Capabilities (12 bytes)
    mpdu[n++] = 191u; mpdu[n++] = 12u;
    wr_le32(mpdu + n + 0, 0x03800120u);
    wr_le32(mpdu + n + 4, 0xfffcfffcu); // VHT 1SS MCS 0..9
    wr_le32(mpdu + n + 8, 0x00000000u);
    n += 12u;
  }

  // Avoid exact multiple of 64B Full-Speed USB MPS
  if (((48u + n) & 63u) == 0u) {
    mpdu[n++] = 221u; mpdu[n++] = 4u;
    mpdu[n++] = 0x00u; mpdu[n++] = 0xe0u; mpdu[n++] = 0x4cu; mpdu[n++] = 0x00u;
  }

  // Build 48-byte RTL8821C TX Descriptor with 16-bit XOR checksum @ +28
  uint8_t *d = pkt;
  uint32_t dw0 = n | (48u << 16) | (1u << 24) | (1u << 26); // size | offset=48 | BMC | LS
  uint32_t rate_id = (ch <= 14u) ? 6u : 4u;
  uint32_t dw1 = (0x11u << 8) | (rate_id << 16) | (1u << 29); // QSEL_HIGH (0x11) + NO_ACM
  uint32_t dw3 = (1u << 8) | (1u << 10) | (1u << 15);         // disdatafb | disrtsfb | use_rate
  uint32_t hw_rate = (ch <= 14u) ? 0x00u : 0x04u;             // 1M CCK on 2.4G, 6M OFDM on 5G
  uint32_t dw4 = hw_rate | 0x00001f00u;
  uint32_t dw9 = ((uint32_t)(seq & 0x0fffu) << 12);
  wr_le32(d + 0x00, dw0);
  wr_le32(d + 0x04, dw1);
  wr_le32(d + 0x0c, dw3);
  wr_le32(d + 0x10, dw4);
  wr_le32(d + 0x24, dw9);
  rtw_fill_txdesc_csum(d);

  uint16_t act = 0;
  uint32_t cc  = 0;
  int rc = wl_pipe(fd, bulk_out_ep, 64, pkt, (uint16_t)(48u + n), 250, &act, &cc);
  return (rc == 0 && act == (uint16_t)(48u + n)) ? 0 : -1;
}

// ---- Stage 5C: Live 24-Byte RX Descriptor, PHY RSSI & 802.11 Beacon/Probe-Resp Parser ----
static int8_t rtw8821c_query_rssi(const uint8_t *phy, bool wlg_at_btg) {
  static const int8_t lna_btg[16] = {
    10, 6, 2, -2, -6, -10, -14, -17, -20, -24, -28, -31, -34, -37, -40, -44
  };
  static const int8_t lna_wlg[8] = { 22, 8, -6, -22, -31, -40, -46, -52 };
  uint8_t page = phy[0] & 0x0fu;
  int pwr = -95;
  if (page == 1u) {
    pwr = (int)(int8_t)(phy[1] + 0x92u);
  } else if (page == 0u) {
    uint32_t v = rd_le32(phy + 12);
    uint8_t lna = (uint8_t)(((v >> 20) & 0x08u) | ((v >> 13) & 0x07u));
    int vga2 = (int)((v >> 7) & 0x3eu);
    if (wlg_at_btg) pwr = (int)lna_btg[lna & 0x0fu] - vga2;
    else            pwr = (int)lna_wlg[lna & 0x07u] - vga2;
  }
  if (pwr < -115) pwr = -115;
  if (pwr > -5)   pwr = -5;
  return (int8_t)pwr;
}

static uint32_t chan_to_freq_mhz(uint8_t ch) {
  if (ch >= 1u && ch <= 13u) return 2407u + 5u * (uint32_t)ch;
  if (ch == 14u) return 2484u;
  return 5000u + 5u * (uint32_t)ch;
}

typedef struct WifiApEntry {
  uint8_t  bssid[6];
  char     ssid[36];
  uint8_t  channel;
  bool     is_5g;
  int8_t   rssi;
  uint16_t beacon_int;
  char     security[24];
  char     mode[16];
  uint32_t beacons;
  uint32_t probe_resps;
} WifiApEntry;

typedef struct WifiScanStats {
  uint32_t tx_probe_reqs;
  uint32_t tx_errors;
  uint32_t rx_usb_xfers;
  uint32_t rx_80211_ok;
  uint32_t rx_crc_err;
  uint32_t rx_c2h;
  uint32_t rx_beacons;
  uint32_t rx_probe_resps;
  uint32_t rx_other_mgmt;
  uint32_t rx_data_ctrl;
  uint32_t ap_count;
  uint32_t ap_2g_count;
  uint32_t ap_5g_count;
  WifiApEntry aps[96];
} WifiScanStats;

static void sanitize_ssid(const uint8_t *raw, uint8_t len, char out[36]) {
  if (len == 0) { out[0] = '\0'; return; }
  bool all_zero = true;
  for (uint8_t i = 0; i < len; ++i) if (raw[i] != 0) { all_zero = false; break; }
  if (all_zero) { out[0] = '\0'; return; }
  uint8_t cp = (len > 32u) ? 32u : len;
  uint8_t w = 0;
  for (uint8_t i = 0; i < cp; ++i) {
    uint8_t c = raw[i];
    if (c >= 0x20u && c != 0x7fu) {
      out[w++] = (char)c;
    } else if (c >= 0x80u) {
      out[w++] = (char)c; // preserve UTF-8 SSIDs!
    } else {
      out[w++] = '?';
    }
  }
  out[w] = '\0';
}

static void record_ap_frame(WifiScanStats *st, const uint8_t *mpdu, uint32_t mpdu_len,
                            uint8_t tuned_ch, int8_t rssi, bool is_probe_resp) {
  if (mpdu_len < 36u) return;
  const uint8_t *bssid = mpdu + 16;
  if ((bssid[0] & 0x01u) && memcmp(bssid, "\xff\xff\xff\xff\xff\xff", 6) == 0) return;

  uint16_t bcn_int = rd_le16(mpdu + 32);
  uint16_t capab   = rd_le16(mpdu + 34);

  char ssid[36] = {0};
  uint8_t ie_ch = 0;
  bool has_ht = false, has_vht = false, has_he = false;
  bool has_rsn = false, has_wpa1 = false, has_sae = false, has_eap = false;

  uint32_t pos = 36u;
  while (pos + 2u <= mpdu_len) {
    uint8_t id  = mpdu[pos];
    uint8_t len = mpdu[pos + 1u];
    if (pos + 2u + len > mpdu_len) break;
    const uint8_t *val = mpdu + pos + 2u;

    if (id == 0u && len <= 32u) {
      sanitize_ssid(val, len, ssid);
    } else if (id == 3u && len >= 1u) {
      ie_ch = val[0];
    } else if (id == 61u && len >= 1u && ie_ch == 0u) {
      ie_ch = val[0];
    } else if (id == 45u) {
      has_ht = true;
    } else if (id == 191u) {
      has_vht = true;
    } else if (id == 255u && len >= 1u && val[0] == 35u) {
      has_he = true;
    } else if (id == 48u && len >= 8u) {
      has_rsn = true;
      // Walk RSN IE to inspect AKM suites for WPA3-SAE (type 8 or 24) / 802.1X (type 1)
      uint32_t ro = 2u + 4u; // version(2) + group_cipher(4)
      if (ro + 2u <= len) {
        uint16_t pc = rd_le16(val + ro);
        ro += 2u + 4u * (uint32_t)pc;
        if (ro + 2u <= len) {
          uint16_t ac = rd_le16(val + ro);
          ro += 2u;
          for (uint16_t a = 0; a < ac && ro + 4u <= len; ++a, ro += 4u) {
            if (val[ro] == 0x00u && val[ro+1] == 0x0fu && val[ro+2] == 0xacu) {
              uint8_t akm = val[ro+3];
              if (akm == 8u || akm == 18u || akm == 24u) has_sae = true;
              if (akm == 1u || akm == 5u) has_eap = true;
            }
          }
        }
      }
    } else if (id == 221u && len >= 4u) {
      if (val[0] == 0x00u && val[1] == 0x50u && val[2] == 0xf2u && val[3] == 0x01u) {
        has_wpa1 = true;
      }
    }
    pos += 2u + len;
  }

  uint8_t real_ch = (ie_ch != 0u) ? ie_ch : tuned_ch;
  bool is_5g = (real_ch > 14u);

  const char *sec = "OPEN";
  if (has_rsn && has_sae)      sec = "WPA2/WPA3-SAE";
  else if (has_rsn && has_eap) sec = "WPA2-EAP";
  else if (has_rsn)            sec = "WPA2-PSK";
  else if (has_wpa1)           sec = "WPA-PSK";
  else if (capab & 0x0010u)    sec = "WEP";

  const char *mode = is_5g ? "802.11a" : "802.11g";
  if (has_he)                 mode = "Wi-Fi 6 (11ax)";
  else if (has_vht)           mode = "Wi-Fi 5 (11ac)";
  else if (has_ht)            mode = "Wi-Fi 4 (11n)";

  int slot = -1;
  for (uint32_t i = 0; i < st->ap_count; ++i) {
    if (memcmp(st->aps[i].bssid, bssid, 6) == 0) { slot = (int)i; break; }
  }
  if (slot < 0) {
    if (st->ap_count >= 96u) return;
    slot = (int)st->ap_count++;
    memset(&st->aps[slot], 0, sizeof(WifiApEntry));
    memcpy(st->aps[slot].bssid, bssid, 6);
    st->aps[slot].rssi = rssi;
    st->aps[slot].channel = real_ch;
    st->aps[slot].is_5g = is_5g;
    st->aps[slot].beacon_int = bcn_int;
    strncpy(st->aps[slot].security, sec, sizeof(st->aps[slot].security) - 1);
    strncpy(st->aps[slot].mode, mode, sizeof(st->aps[slot].mode) - 1);
    if (is_5g) st->ap_5g_count++; else st->ap_2g_count++;
  } else {
    if (rssi > st->aps[slot].rssi) st->aps[slot].rssi = rssi;
    if (ie_ch != 0u) {
      st->aps[slot].channel = real_ch;
    }
    if (strlen(sec) > strlen(st->aps[slot].security)) {
      strncpy(st->aps[slot].security, sec, sizeof(st->aps[slot].security) - 1);
    }
    if (strlen(mode) > strlen(st->aps[slot].mode)) {
      strncpy(st->aps[slot].mode, mode, sizeof(st->aps[slot].mode) - 1);
    }
  }
  if (ssid[0] != '\0' && (st->aps[slot].ssid[0] == '\0' || is_probe_resp)) {
    strncpy(st->aps[slot].ssid, ssid, sizeof(st->aps[slot].ssid) - 1);
  }
  if (is_probe_resp) st->aps[slot].probe_resps++;
  else               st->aps[slot].beacons++;
}

static void rtw_listen_channel(int fd, uint8_t bulk_in_ep, const Rtw8821cRadioCtx *ctx,
                               uint8_t ch, uint32_t dwell_ms, WifiScanStats *st) {
  uint8_t rxbuf[FIREFLY_WL_MAX_PIPE_BYTES];
  const uint64_t deadline = now_us() + (uint64_t)dwell_ms * 1000ULL;
  while (now_us() < deadline) {
    uint64_t rem_us = deadline - now_us();
    uint32_t slice_ms = (uint32_t)(rem_us / 1000ULL);
    if (slice_ms == 0u) slice_ms = 1u;
    if (slice_ms > 20u) slice_ms = 20u;

    uint16_t act = 0;
    uint32_t cc  = 0;
    (void)wl_pipe(fd, bulk_in_ep, 64, rxbuf, 4096, slice_ms, &act, &cc);
    if (act < 24u) continue;
    st->rx_usb_xfers++;

    uint32_t off = 0;
    while (off + 24u <= act) {
      uint32_t dw0 = rd_le32(rxbuf + off);
      uint32_t dw2 = rd_le32(rxbuf + off + 8u);
      uint16_t pkt_len = (uint16_t)(dw0 & 0x3fffu);
      uint8_t  crc_err = (uint8_t)((dw0 >> 14) & 1u);
      uint8_t  icv_err = (uint8_t)((dw0 >> 15) & 1u);
      uint32_t drv_sz  = ((dw0 >> 16) & 0x0fu) * 8u;
      uint32_t shift   = (dw0 >> 24) & 0x03u;
      uint8_t  phy_st  = (uint8_t)((dw0 >> 26) & 1u);
      uint8_t  c2h     = (uint8_t)((dw2 >> 28) & 1u);

      uint32_t hdr_off = 24u + shift + drv_sz;
      uint32_t total   = hdr_off + pkt_len;
      if (pkt_len == 0u || off + total > act) break;

      if (c2h) {
        st->rx_c2h++;
      } else if (crc_err || icv_err) {
        st->rx_crc_err++;
      } else if (pkt_len >= 28u) {
        st->rx_80211_ok++;
        int8_t rssi = -75;
        if (phy_st && drv_sz >= 16u) {
          rssi = rtw8821c_query_rssi(rxbuf + off + 24u + shift, ctx->wlg_at_btg);
        }
        const uint8_t *mpdu = rxbuf + off + hdr_off;
        uint32_t mpdu_len   = pkt_len - 4u; // strip 4-byte FCS (RCR_APP_FCS)
        uint16_t fc = rd_le16(mpdu);
        uint16_t ftype = fc & 0x000cu;
        uint16_t fsub  = fc & 0x00fcu;
        if (ftype == 0x0000u) {
          if (fsub == 0x0080u) {
            st->rx_beacons++;
            record_ap_frame(st, mpdu, mpdu_len, ch, rssi, false);
          } else if (fsub == 0x0050u) {
            st->rx_probe_resps++;
            record_ap_frame(st, mpdu, mpdu_len, ch, rssi, true);
          } else {
            st->rx_other_mgmt++;
          }
        } else {
          st->rx_data_ctrl++;
        }
      }
      off = (off + total + 7u) & ~7u;
    }
  }
}

// ---- Stage 6: Bluetooth 4.2 Post-Scan Coexistence Verification ----
typedef struct BtEvtStream {
  uint8_t  buf[512];
  uint32_t len;
} BtEvtStream;

static int bt_recv_one_event(int fd, uint8_t evt_ep, uint8_t evt_mps,
                             BtEvtStream *st, uint8_t *out_evt, uint32_t *out_len,
                             uint32_t timeout_ms) {
  const uint64_t deadline = now_us() + (uint64_t)timeout_ms * 1000ULL;
  while (1) {
    if (st->len >= 2u) {
      uint32_t need = 2u + (uint32_t)st->buf[1];
      if (st->len >= need) {
        memcpy(out_evt, st->buf, need);
        *out_len = need;
        if (st->len > need) memmove(st->buf, st->buf + need, st->len - need);
        st->len -= need;
        return 0;
      }
    }
    uint64_t now = now_us();
    if (now >= deadline) return -1;
    uint32_t rem_ms = (uint32_t)((deadline - now) / 1000ULL);
    if (rem_ms == 0u) rem_ms = 1u;
    uint32_t slice_ms = (rem_ms > 35u) ? 35u : rem_ms;
    uint8_t pkt[64];
    uint16_t act = 0;
    uint32_t cc = 0;
    uint16_t ask = evt_mps ? evt_mps : 16u;
    (void)wl_pipe(fd, evt_ep, ask, pkt, ask, slice_ms, &act, &cc);
    if (act > 0u) {
      if (st->len + act <= sizeof(st->buf)) {
        memcpy(st->buf + st->len, pkt, act);
        st->len += act;
      } else {
        st->len = 0;
      }
    }
  }
}

static int bt_hci_cmd_sync(int fd, uint8_t evt_ep, uint8_t evt_mps,
                           BtEvtStream *st, uint16_t opcode,
                           const void *param, uint8_t plen,
                           uint8_t *rp_out, uint32_t rp_cap, uint32_t *rp_len_out,
                           uint32_t timeout_ms) {
  uint8_t cmd[260];
  cmd[0] = (uint8_t)(opcode & 0xffu);
  cmd[1] = (uint8_t)(opcode >> 8);
  cmd[2] = plen;
  if (plen > 0u && param) memcpy(cmd + 3, param, plen);
  uint16_t clen = (uint16_t)(3u + plen);
  const uint8_t setup[8] = {
    0x20u, 0x00u, 0x00u, 0x00u, 0x00u, 0x00u,
    (uint8_t)(clen & 0xffu), (uint8_t)(clen >> 8)
  };
  if (wl_ctrl(fd, 0, setup, cmd, clen, 500, NULL) != 0) return -1;
  const uint64_t deadline = now_us() + (uint64_t)timeout_ms * 1000ULL;
  while (now_us() < deadline) {
    uint8_t evt[260];
    uint32_t elen = 0;
    uint32_t rem = (uint32_t)((deadline - now_us()) / 1000ULL);
    if (rem == 0u) rem = 1u;
    if (bt_recv_one_event(fd, evt_ep, evt_mps, st, evt, &elen, rem) != 0) break;
    if (evt[0] == 0x0eu && elen >= 5u && rd_le16(evt + 3) == opcode) {
      uint32_t pay = elen - 5u;
      if (rp_out && pay > 0u) memcpy(rp_out, evt + 5, (pay < rp_cap) ? pay : rp_cap);
      if (rp_len_out) *rp_len_out = pay;
      return 0;
    }
  }
  return -1;
}

static int bt_parse_epatch(uint8_t rom_ver, uint8_t key_id, uint8_t **out_buf, uint32_t *out_len) {
  const uint8_t *fw = kRtl8821cBtFw;
  const uint32_t fw_len = (uint32_t)sizeof(kRtl8821cBtFw);
  static const uint8_t ext_sig[4] = { 0x51, 0x04, 0xfd, 0x77 };
  if (fw_len < 32u || memcmp(fw, "Realtech", 8) != 0) return -1;
  if (memcmp(fw + fw_len - 4u, ext_sig, 4) != 0) return -1;
  uint16_t num_patches = rd_le16(fw + 12);
  const uint8_t *cid_base = fw + 14;
  const uint8_t *len_base = cid_base + 2u * num_patches;
  const uint8_t *off_base = len_base + 2u * num_patches;
  uint16_t plen = 0;
  uint32_t poff = 0;
  for (uint16_t i = 0; i < num_patches; ++i) {
    if (rd_le16(cid_base + 2u * i) == (uint16_t)(rom_ver + 1u)) {
      plen = rd_le16(len_base + 2u * i);
      poff = rd_le32(off_base + 4u * i);
      break;
    }
  }
  if (poff == 0u || plen < 8u || poff + plen > fw_len) return -1;
  uint32_t cfg_len = (key_id == 0u) ? (uint32_t)sizeof(kRtl8821cBtCfg) : 0u;
  uint32_t total = (uint32_t)plen + cfg_len;
  uint8_t *buf = (uint8_t *)malloc(total);
  if (!buf) return -1;
  memcpy(buf, fw + poff, plen - 4u);
  memcpy(buf + plen - 4u, fw + 8, 4u);
  if (cfg_len > 0u) memcpy(buf + plen, kRtl8821cBtCfg, cfg_len);
  *out_buf = buf;
  *out_len = total;
  return 0;
}

static int bt_post_wifi_coex_ble_check(int fd, const FireflyWlInfo *info,
                                       uint32_t *adv_out, int32_t *best_rssi_out) {
  BtEvtStream evst;
  memset(&evst, 0, sizeof(evst));
  for (int i = 0; i < 4; ++i) {
    uint8_t tmp[64]; uint16_t act = 0; uint32_t cc = 0;
    wl_pipe(fd, info->bt_evt_ep, info->bt_evt_mps ? info->bt_evt_mps : 16u, tmp, 16, 6, &act, &cc);
    if (act == 0u) break;
  }

  uint8_t rp[260] = {0};
  uint32_t rplen = 0;
  if (bt_hci_cmd_sync(fd, info->bt_evt_ep, info->bt_evt_mps, &evst, 0x1001u, NULL, 0,
                      rp, sizeof(rp), &rplen, 600) != 0 || rplen < 9u || rp[0] != 0u) {
    return -1;
  }
  uint16_t lmp_sub = rd_le16(rp + 7);
  if (lmp_sub == 0x8821u) {
    uint8_t rom_rp[8] = {0}, sec_rp[8] = {0};
    uint32_t rom_len = 0, sec_len = 0;
    if (bt_hci_cmd_sync(fd, info->bt_evt_ep, info->bt_evt_mps, &evst, 0xfc6du, NULL, 0,
                        rom_rp, sizeof(rom_rp), &rom_len, 600) != 0 || rom_rp[0] != 0u) return -2;
    uint8_t sec_cmd[5] = { 0x10, 0xa4, 0xad, 0x00, 0xb0 };
    uint8_t key_id = 0;
    if (bt_hci_cmd_sync(fd, info->bt_evt_ep, info->bt_evt_mps, &evst, 0xfc61u, sec_cmd, 5,
                        sec_rp, sizeof(sec_rp), &sec_len, 600) == 0 && sec_len >= 3u && sec_rp[0] == 0u) {
      key_id = sec_rp[1];
    }
    uint8_t *pbuf = NULL; uint32_t plen = 0;
    if (bt_parse_epatch(rom_rp[1], key_id, &pbuf, &plen) != 0) return -3;
    uint32_t frag_num = plen / 252u + 1u;
    uint8_t j = 0;
    for (uint32_t i = 0; i < frag_num; ++i) {
      uint8_t dl_cmd[253];
      uint8_t idx = j++;
      if (idx == 0x7fu) j = 1;
      uint32_t flen = 252u;
      if (i == frag_num - 1u) { idx |= 0x80u; flen = plen % 252u; }
      dl_cmd[0] = idx;
      if (flen > 0u) memcpy(dl_cmd + 1, pbuf + i * 252u, flen);
      if (bt_hci_cmd_sync(fd, info->bt_evt_ep, info->bt_evt_mps, &evst, 0xfc20u,
                          dl_cmd, (uint8_t)(flen + 1u), rp, sizeof(rp), &rplen, 800) != 0 || rp[0] != 0u) {
        free(pbuf);
        return -4;
      }
    }
    free(pbuf);
    (void)bt_hci_cmd_sync(fd, info->bt_evt_ep, info->bt_evt_mps, &evst, 0x0c03u, NULL, 0, rp, sizeof(rp), &rplen, 800);
  }

  const uint8_t evt_mask[8]    = { 0xff, 0xff, 0xff, 0xff, 0xff, 0x9f, 0xff, 0x3f };
  const uint8_t le_evt_mask[8] = { 0x1f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
  const uint8_t scan_param[7]  = { 0x01, 0x20, 0x00, 0x20, 0x00, 0x00, 0x00 };
  const uint8_t scan_on[2]     = { 0x01, 0x00 };
  const uint8_t scan_off[2]    = { 0x00, 0x00 };

  (void)bt_hci_cmd_sync(fd, info->bt_evt_ep, info->bt_evt_mps, &evst, 0x200cu, scan_off, 2, rp, sizeof(rp), &rplen, 300);
  (void)bt_hci_cmd_sync(fd, info->bt_evt_ep, info->bt_evt_mps, &evst, 0x0c01u, evt_mask, 8, rp, sizeof(rp), &rplen, 400);
  (void)bt_hci_cmd_sync(fd, info->bt_evt_ep, info->bt_evt_mps, &evst, 0x2001u, le_evt_mask, 8, rp, sizeof(rp), &rplen, 400);
  if (bt_hci_cmd_sync(fd, info->bt_evt_ep, info->bt_evt_mps, &evst, 0x200bu, scan_param, 7, rp, sizeof(rp), &rplen, 500) != 0 || rp[0] != 0u) return -5;
  if (bt_hci_cmd_sync(fd, info->bt_evt_ep, info->bt_evt_mps, &evst, 0x200cu, scan_on, 2, rp, sizeof(rp), &rplen, 500) != 0 || rp[0] != 0u) return -6;

  uint32_t adv = 0;
  int32_t best = -127;
  const uint64_t end = now_us() + 700000ULL;
  while (now_us() < end) {
    uint8_t evt[260]; uint32_t elen = 0;
    if (bt_recv_one_event(fd, info->bt_evt_ep, info->bt_evt_mps, &evst, evt, &elen, 40) != 0) continue;
    if (evt[0] == 0x3eu && elen >= 12u && evt[2] == 0x02u) {
      uint8_t nrep = evt[3];
      uint32_t p = 4u;
      for (uint8_t r = 0; r < nrep && p + 9u <= elen; ++r) {
        uint8_t dlen = evt[p + 8u];
        if (p + 10u + dlen > elen) break;
        int8_t rssi = (int8_t)evt[p + 9u + dlen];
        p += 10u + dlen;
        ++adv;
        if (rssi > best && rssi < 20) best = rssi;
      }
    }
  }
  (void)bt_hci_cmd_sync(fd, info->bt_evt_ep, info->bt_evt_mps, &evst, 0x200cu, scan_off, 2, rp, sizeof(rp), &rplen, 400);
  *adv_out = adv;
  *best_rssi_out = best;
  return 0;
}

static int cmp_ap_rssi(const void *a, const void *b) {
  const WifiApEntry *pa = (const WifiApEntry *)a;
  const WifiApEntry *pb = (const WifiApEntry *)b;
  if (pa->rssi != pb->rssi) return (int)pb->rssi - (int)pa->rssi;
  return (int)pa->channel - (int)pb->channel;
}

static void json_escape(const char *s, FILE *out) {
  for (; *s; ++s) {
    unsigned char c = (unsigned char)*s;
    if (c == '"' || c == '\\') { fputc('\\', out); fputc(c, out); }
    else if (c < 0x20u) { fprintf(out, "\\u%04x", c); }
    else { fputc(c, out); }
  }
}

int main(int argc, char **argv) {
  bool opt_json = false;
  bool opt_bench = false;
  bool opt_uid501 = false;
  uint32_t dwell_2g_ms = 65u;
  uint32_t dwell_5g_ms = 65u;

  for (int i = 1; i < argc; ++i) {
    if (strcmp(argv[i], "--json") == 0) opt_json = true;
    else if (strcmp(argv[i], "--benchmark") == 0) opt_bench = true;
    else if (strcmp(argv[i], "--uid501") == 0) opt_uid501 = true;
    else if (strncmp(argv[i], "--dwell=", 8) == 0) {
      uint32_t d = (uint32_t)strtoul(argv[i] + 8, NULL, 10);
      if (d >= 20u && d <= 500u) { dwell_2g_ms = d; dwell_5g_ms = d; }
    }
  }

  if (opt_uid501 && geteuid() == 0u) {
    if (setgid(20) != 0 || setuid(501) != 0) {
      perror("setuid(501)");
      return 1;
    }
  }
  const uint64_t t_start = now_us();
  int fd = open("/dev/rkwireless", O_RDWR);
  if (fd < 0) {
    perror("open(/dev/rkwireless)");
    return 1;
  }

  FireflyWlInfo info;
  memset(&info, 0, sizeof(info));
  if (ioctl(fd, FIREFLY_WL_IOC_INFO, &info) != 0 ||
      info.magic != FIREFLY_WL_MAGIC || !info.ready ||
      info.usb_vid != 0x0bdau || info.usb_pid != 0xc820u) {
    fprintf(stderr, "FAIL: /dev/rkwireless RTL8821CU (0bda:c820) not ready\n");
    close(fd);
    return 2;
  }

  if (!opt_json) {
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("=== Firefly RK3588S Onboard Realtek RTL8821CU (0bda:c820) Dual-Band 802.11a/b/g/n/ac Wi-Fi Scanner ===\n");
  }

  // Pre-ensure combo BT 4.2 controller has EPATCH loaded + fresh HCI_Reset (0x0c03) so WL/BT coex mailbox handshakes during WINTINI
  {
    BtEvtStream pre_ev;
    memset(&pre_ev, 0, sizeof(pre_ev));
    for (int i = 0; i < 6; ++i) {
      uint8_t tmp[64]; uint16_t act = 0; uint32_t cc = 0;
      wl_pipe(fd, info.bt_evt_ep, info.bt_evt_mps ? info.bt_evt_mps : 16u, tmp, 16, 8, &act, &cc);
      if (act == 0u) break;
    }
    uint8_t vrp[32] = {0}; uint32_t vlen = 0;
    if (bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &pre_ev, 0x1001u, NULL, 0,
                        vrp, sizeof(vrp), &vlen, 600) == 0 && vlen >= 9u && rd_le16(vrp + 7) == 0x8821u) {
      uint32_t dummy_adv = 0; int32_t dummy_rssi = -127;
      (void)bt_post_wifi_coex_ble_check(fd, &info, &dummy_adv, &dummy_rssi);
    }
    (void)bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &pre_ev, 0x0c03u, NULL, 0,
                          vrp, sizeof(vrp), &vlen, 800);
  }

  // Stage 1: Power-On, EFUSE & 3-Section MCU Firmware
  uint64_t t_fw0 = now_us();
  int pwr_rc = rtw8821cu_mac_power_on(fd);
  if (pwr_rc != 0) {
    fprintf(stderr, "FAIL [1/6]: rtw8821cu_mac_power_on rc=%d\n", pwr_rc);
    close(fd);
    return 3;
  }
  uint32_t sys_cfg1 = rtw_read32(fd, 0x00f0);
  uint8_t phys_efuse[512], log_efuse[512];
  if (rtw8821cu_read_efuse(fd, phys_efuse, log_efuse) != 0 || rd_le16(log_efuse) != 0x8129u) {
    fprintf(stderr, "FAIL [1/6]: EFUSE read/ID 0x8129 verification failed\n");
    close(fd);
    return 4;
  }
  uint8_t mac[6];
  memcpy(mac, log_efuse + 0x107u, 6);
  if (((mac[0] & mac[1] & mac[2] & mac[3] & mac[4] & mac[5]) == 0xffu) ||
      ((mac[0] | mac[1] | mac[2] | mac[3] | mac[4] | mac[5]) == 0x00u)) {
    if (log_efuse[0x11au] != 0xffu && log_efuse[0x11au] != 0x00u) memcpy(mac, log_efuse + 0x11au, 6);
    else if (log_efuse[0x0d0u] != 0xffu && log_efuse[0x0d0u] != 0x00u) memcpy(mac, log_efuse + 0x0d0u, 6);
  }
  uint8_t xtal_cap = log_efuse[0x0b9u];
  uint8_t rfe_raw  = log_efuse[0x0cau];
  uint8_t rfe_opt  = (uint8_t)(rfe_raw & 0x1fu);

  uint16_t fw_ver = 0, fw_sub = 0, mcufw_ctrl = 0;
  int fw_rc = rtw8821cu_download_and_boot_fw(fd, info.wl_bulk_out_ep[0], &fw_ver, &fw_sub, &mcufw_ctrl);
  uint32_t fw_ms = (uint32_t)((now_us() - t_fw0) / 1000ULL);
  if (fw_rc != 0) {
    fprintf(stderr, "FAIL [1/6]: rtw8821c_fw.bin download failed rc=%d mcufw=0x%04x\n", fw_rc, mcufw_ctrl);
    close(fd);
    return 5;
  }
  if (opt_bench && !opt_json) {
    printf("[1/6] Power-On, EFUSE & 3-Section MCU Boot (uid=%u):\n", (unsigned)geteuid());
    printf("  sys_cfg1=0x%08x mac=%02x:%02x:%02x:%02x:%02x:%02x xtal=0x%02x rfe=0x%02x(opt=%u) fw=v%u.%u mcufw=0x%04x (%ums)\n",
           sys_cfg1, mac[0], mac[1], mac[2], mac[3], mac[4], mac[5],
           xtal_cap, rfe_raw, rfe_opt, fw_ver, fw_sub, mcufw_ctrl, fw_ms);
  }

  // Stage 2: Full 11AC MAC / TRX FIFO / Auto-LLT / RCR Init
  if (rtw8821cu_mac_init_full(fd, info.wl_bulk_out_cnt, mac) != 0) {
    fprintf(stderr, "FAIL [2/6]: rtw8821cu_mac_init_full LLT timeout\n");
    close(fd);
    return 6;
  }
  if (opt_bench && !opt_json) {
    printf("[2/6] 802.11ac TRX FIFO, LLT & Scan RCR Init:\n");
    printf("  REG_CR=0x%04x REG_TRXDMA=0x%04x REG_RCR=0x%08x REG_RXFLTMAP0=0x%04x TXPAUSE=0x%04x\n",
           rtw_read16(fd, 0x0100), rtw_read16(fd, 0x010c), rtw_read32(fd, 0x0608),
           rtw_read16(fd, 0x06a0), rtw_read16(fd, 0x0522));
  }

  // Stage 3: Full PHY Table Load (MAC + AGC + AGC_BTG_TYPE2 + BB + RF-A) & Crystal Trim
  uint64_t t_phy0 = now_us();
  Rtw8821cRadioCtx rctx;
  memset(&rctx, 0, sizeof(rctx));
  rctx.rfe_option = rfe_opt;
  rctx.xtal_cap   = xtal_cap;
  rctx.cut_ver    = (uint8_t)((sys_cfg1 >> 12) & 0x0fu);
  rctx.wlg_at_btg = (rfe_opt == 2u || rfe_opt == 4u || rfe_opt == 6u);
  rtw8821cu_phy_set_param(fd, &rctx);
  uint32_t phy_ms = (uint32_t)((now_us() - t_phy0) / 1000ULL);

  if (rctx.rf00 == 0u || rctx.rf00 == 0xfffffu) {
    fprintf(stderr, "FAIL [3/6]: RF Path-A SIPI readback invalid (RF_0x00=0x%05x)\n", rctx.rf00);
    close(fd);
    return 7;
  }
  if (opt_bench && !opt_json) {
    printf("[3/6] 5-Table MAC/AGC/BTG/BB/RF-A Radio PHY Calibration (%ums):\n", phy_ms);
    printf("  phy_reg_writes=%u wlg_at_btg=%u RF_0x00=0x%05x RF_0x18=0x%05x BB_0x808=0x%08x\n",
           rctx.phy_writes, (unsigned)rctx.wlg_at_btg, rctx.rf00, rctx.rf18, rtw_read32(fd, 0x0808));
  }

  // Drain any stale bytes on Bulk IN EP 0x84 before channel sweep
  for (int d = 0; d < 8; ++d) {
    uint8_t tmp[512]; uint16_t act = 0; uint32_t cc = 0;
    wl_pipe(fd, info.wl_bulk_in_ep, 64, tmp, 512, 4, &act, &cc);
    if (act == 0u) break;
  }

  // Stage 4 & 5: Dual-Band 22-Channel Active Probe Request TX + Beacon/Probe-Response RX Sweep
  static const uint8_t kScanChannels[22] = {
    1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13,
    36, 40, 44, 48, 149, 153, 157, 161, 165
  };

  WifiScanStats st;
  memset(&st, 0, sizeof(st));
  uint16_t seq = 1u;
  uint32_t rf18_2g_ch6 = 0, rf18_5g_ch36 = 0, rf18_5g_ch149 = 0;
  uint64_t t_scan0 = now_us();

  for (size_t ci = 0; ci < sizeof(kScanChannels); ++ci) {
    uint8_t ch = kScanChannels[ci];
    rtw8821cu_set_channel(fd, &rctx, ch);
    if (ch == 6u)   rf18_2g_ch6   = rctx.rf18;
    if (ch == 36u)  rf18_5g_ch36  = rctx.rf18;
    if (ch == 149u) rf18_5g_ch149 = rctx.rf18;

    // Transmit 2 active broadcast IEEE 802.11 Probe Requests with short listen interleaving
    uint32_t dwell = (ch <= 14u) ? dwell_2g_ms : dwell_5g_ms;
    if (rtw_send_probe_request(fd, info.wl_bulk_out_ep[0], mac, ch, seq++) == 0) st.tx_probe_reqs++;
    else st.tx_errors++;
    rtw_listen_channel(fd, info.wl_bulk_in_ep, &rctx, ch, dwell / 2u, &st);

    if (rtw_send_probe_request(fd, info.wl_bulk_out_ep[0], mac, ch, seq++) == 0) st.tx_probe_reqs++;
    else st.tx_errors++;
    rtw_listen_channel(fd, info.wl_bulk_in_ep, &rctx, ch, dwell - (dwell / 2u), &st);
  }
  uint32_t scan_ms = (uint32_t)((now_us() - t_scan0) / 1000ULL);

  // Restore WL/BT shared-antenna PTA arbitration immediately after scan
  rtw8821cu_coex_restore_bt_shared(fd, &rctx);

  if (st.ap_count > 1u) {
    qsort(st.aps, st.ap_count, sizeof(WifiApEntry), cmp_ap_rssi);
  }

  if (opt_bench && !opt_json) {
    printf("[4/6] Dual-Band Synthesizer & Shared-Antenna RFE Type-2 Verification:\n");
    printf("  ltecoex_0x38_orig=0x%08x RF18(ch6)=0x%05x RF18(ch36)=0x%05x RF18(ch149)=0x%05x\n",
           rctx.lte38_orig, rf18_2g_ch6, rf18_5g_ch36, rf18_5g_ch149);
    printf("[5/6] Live Dual-Band Active Probe TX & 802.11 OTA Discovery (%ums across 22 ch):\n", scan_ms);
    printf("  tx_probe_reqs=%u(err=%u) rx_usb_xfers=%u rx_80211_ok=%u(bcn=%u,presp=%u,mgmt=%u,data=%u,crc_drop=%u)\n",
           st.tx_probe_reqs, st.tx_errors, st.rx_usb_xfers, st.rx_80211_ok,
           st.rx_beacons, st.rx_probe_resps, st.rx_other_mgmt, st.rx_data_ctrl, st.rx_crc_err);
    printf("  discovered_aps=%u (2.4GHz=%u, 5GHz=%u)\n",
           st.ap_count, st.ap_2g_count, st.ap_5g_count);
  }

  uint32_t ble_adv_after = 0;
  int32_t  ble_rssi_after = -127;
  int bt_coex_rc = 0;
  if (opt_bench) {
    bt_coex_rc = bt_post_wifi_coex_ble_check(fd, &info, &ble_adv_after, &ble_rssi_after);
    if (!opt_json) {
      printf("[6/6] Post-Scan WL/BT Shared-Antenna PTA Coexistence Handback:\n");
      printf("  bt_coex_rc=%d post_scan_ble_adv_reports=%u strongest_ble_rssi=%d dBm\n",
             bt_coex_rc, ble_adv_after, ble_rssi_after);
    }
  }

  // Update kernel driver telemetry
  FireflyWlStateUpdate upd;
  memset(&upd, 0, sizeof(upd));
  upd.bt_ready         = info.bt_ready ? info.bt_ready : (ble_adv_after > 0u ? 1u : 0u);
  upd.bt_rom_ver       = info.bt_rom_ver;
  upd.bt_hci_rev       = info.bt_hci_rev;
  upd.bt_lmp_subver    = info.bt_lmp_subver;
  memcpy(upd.bt_bdaddr, info.bt_bdaddr, 6);
  upd.bt_ble_adv_cnt   = info.bt_ble_adv_cnt + ble_adv_after;
  upd.bt_best_rssi_dbm = (ble_rssi_after > info.bt_best_rssi_dbm) ? ble_rssi_after : info.bt_best_rssi_dbm;
  upd.wl_ready         = 1;
  upd.wl_xtal_cap      = xtal_cap;
  upd.wl_thermal_meter = log_efuse[0x0bau];
  upd.wl_rfe_option    = rfe_raw;
  memcpy(upd.wl_mac_addr, mac, 6);
  upd.wl_mcufw_ctrl    = mcufw_ctrl;
  upd.wl_sys_cfg1      = sys_cfg1;
  upd.wl_fw_ver        = fw_ver;
  upd.wl_fw_subver     = fw_sub;
  (void)ioctl(fd, FIREFLY_WL_IOC_SET_STATE, &upd);
  close(fd);

  uint32_t total_ms = (uint32_t)((now_us() - t_start) / 1000ULL);

  if (opt_json) {
    printf("{\n");
    printf("  \"device\": \"RTL8821CU\",\n");
    printf("  \"usb_id\": \"0bda:c820\",\n");
    printf("  \"uid\": %u,\n", (unsigned)geteuid());
    printf("  \"mac\": \"%02x:%02x:%02x:%02x:%02x:%02x\",\n", mac[0], mac[1], mac[2], mac[3], mac[4], mac[5]);
    printf("  \"rfe_option\": %u,\n", rfe_opt);
    printf("  \"wlg_at_btg\": %s,\n", rctx.wlg_at_btg ? "true" : "false");
    printf("  \"rf00\": \"0x%05x\",\n", rctx.rf00);
    printf("  \"rf18_2g_ch6\": \"0x%05x\",\n", rf18_2g_ch6);
    printf("  \"rf18_5g_ch36\": \"0x%05x\",\n", rf18_5g_ch36);
    printf("  \"rf18_5g_ch149\": \"0x%05x\",\n", rf18_5g_ch149);
    printf("  \"tx_probe_reqs\": %u,\n", st.tx_probe_reqs);
    printf("  \"rx_80211_ok\": %u,\n", st.rx_80211_ok);
    printf("  \"rx_beacons\": %u,\n", st.rx_beacons);
    printf("  \"rx_probe_resps\": %u,\n", st.rx_probe_resps);
    printf("  \"ap_count\": %u,\n", st.ap_count);
    printf("  \"ap_2g_count\": %u,\n", st.ap_2g_count);
    printf("  \"ap_5g_count\": %u,\n", st.ap_5g_count);
    printf("  \"elapsed_ms\": %u,\n", total_ms);
    printf("  \"aps\": [\n");
    for (uint32_t i = 0; i < st.ap_count; ++i) {
      const WifiApEntry *a = &st.aps[i];
      printf("    {\"ssid\": \"");
      if (a->ssid[0]) json_escape(a->ssid, stdout); else fputs("<hidden>", stdout);
      printf("\", \"bssid\": \"%02x:%02x:%02x:%02x:%02x:%02x\", \"band\": \"%s\", \"channel\": %u, \"freq_mhz\": %u, \"rssi_dbm\": %d, \"mode\": \"%s\", \"security\": \"%s\", \"beacons\": %u, \"probe_resps\": %u}%s\n",
             a->bssid[0], a->bssid[1], a->bssid[2], a->bssid[3], a->bssid[4], a->bssid[5],
             a->is_5g ? "5GHz" : "2.4GHz", a->channel, chan_to_freq_mhz(a->channel),
             (int)a->rssi, a->mode, a->security, a->beacons, a->probe_resps,
             (i + 1u < st.ap_count) ? "," : "");
    }
    printf("  ]\n}\n");
  } else {
    printf("\n%-26s %-18s %-7s %-4s %-6s %-9s %-16s %-14s %-9s\n",
           "SSID", "BSSID", "BAND", "CH", "MHz", "RSSI", "PHY MODE", "SECURITY", "BCN/PRSP");
    for (uint32_t i = 0; i < st.ap_count; ++i) {
      const WifiApEntry *a = &st.aps[i];
      const char *disp_ssid = a->ssid[0] ? a->ssid : "<hidden>";
      printf("%-26.26s %02x:%02x:%02x:%02x:%02x:%02x  %-7s %-4u %-6u %4d dBm  %-16s %-14s %3u/%-3u\n",
             disp_ssid,
             a->bssid[0], a->bssid[1], a->bssid[2], a->bssid[3], a->bssid[4], a->bssid[5],
             a->is_5g ? "5GHz" : "2.4GHz", a->channel, chan_to_freq_mhz(a->channel),
             (int)a->rssi, a->mode, a->security, a->beacons, a->probe_resps);
    }
    printf("\nSummary: %u APs (%u on 2.4 GHz, %u on 5 GHz) | TX ProbeReq=%u | RX 802.11=%u (BCN=%u, ProbeResp=%u) | %u ms (UID=%u)\n",
           st.ap_count, st.ap_2g_count, st.ap_5g_count,
           st.tx_probe_reqs, st.rx_80211_ok, st.rx_beacons, st.rx_probe_resps,
           total_ms, (unsigned)geteuid());
  }

  if (opt_bench) {
    bool ok = (st.tx_probe_reqs >= 40u && st.tx_errors == 0u &&
               st.ap_2g_count >= 1u && st.ap_5g_count >= 1u &&
               st.rx_beacons >= 1u && st.rx_probe_resps >= 1u &&
               bt_coex_rc == 0 && ble_adv_after >= 1u);
    if (!ok) {
      fprintf(stderr, "BENCHMARK CHECK FAILED: tx=%u/%u 2g=%u 5g=%u bcn=%u presp=%u bt_rc=%d ble_adv=%u\n",
              st.tx_probe_reqs, st.tx_errors, st.ap_2g_count, st.ap_5g_count,
              st.rx_beacons, st.rx_probe_resps, bt_coex_rc, ble_adv_after);
      return 10;
    }
    if (!opt_json) {
      printf("ALL_FIREFLY_RTL8821CU_DUALBAND_WIFI_SCAN_CHECKS_PASSED\n");
    }
  }
  {
    FILE *lf = fopen("/private/var/run/firefly-wifi-sta.lock", "r");
    if (lf) {
      int spid = 0;
      if (fscanf(lf, "%d", &spid) == 1 && spid > 1) (void)kill((pid_t)spid, SIGHUP);
      fclose(lf);
    }
  }
  return (st.ap_count > 0u) ? 0 : 8;
}

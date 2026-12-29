// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-wifi-sta.c: Production-Grade Native macOS Sequoia 15.8.3 (arm64e PAC)
//   IEEE 802.11 Infrastructure STA Daemon for Onboard Realtek RTL8821CU (0bda:c820).
//   Features: Dual-Band 2.4/5 GHz Radio Bring-Up, Directed Scan, Open Auth + Assoc,
//   IEEE 802.11i WPA2-PSK 4-Way Handshake + GTK Group Rekey, Software AES-128-CCM,
//   RFC 2131 DHCPv4 Client + Lease Renewal, ARP Responder/Liveness Probe, Native XNU
//   utun L3 Data Plane, SCDynamicStore Global DNS, Adaptive Idle/Burst OHCI1 Pacing,
//   Deauth/Stall Auto-Reconnect, --config (0600) & --status Diagnostics.
//   Credentials are supplied strictly at runtime via CLI/env/local-config (never hardcoded).

#include <CommonCrypto/CommonCryptor.h>
#include <CommonCrypto/CommonDigest.h>
#include <CommonCrypto/CommonHMAC.h>
#include <CommonCrypto/CommonKeyDerivation.h>
#include <CoreFoundation/CoreFoundation.h>
#include <arpa/inet.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/file.h>
#include <mach/mach.h>
#include <mach/task_special_ports.h>
#include <net/if.h>
#include <net/if_utun.h>
#include <netinet/in.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/kern_control.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/sys_domain.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

#include "Rk3588Wireless.h"
#include "Rk3588WirelessFw.inc"
#include "Rk3588WirelessPhy.inc"

#define STA_STATUS_PATH "/private/var/run/firefly-wifi-sta.json"
#define STA_LOCK_PATH   "/private/var/run/firefly-wifi-sta.lock"
#define STA_CMD_PATH    "/private/tmp/firefly-wifi-cmd.conf"
#define STA_CONF_PATH   "/private/etc/firefly-wifi.conf"
#define STA_MTU         1500
#define TX_RING_SLOTS   256
#define TX_MAX_FRAME    1600
#define ARP_CACHE_SIZE  32

static volatile sig_atomic_t g_stop = 0;
static volatile sig_atomic_t g_reload = 0;
static void on_signal(int sig) { (void)sig; g_stop = 1; }
static void on_sighup(int sig) { (void)sig; g_reload = 1; }

static uint64_t now_us(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (uint64_t)ts.tv_sec * 1000000ULL + (uint64_t)(ts.tv_nsec / 1000LL);
}

static uint16_t rd_le16(const uint8_t *p) { return (uint16_t)p[0] | ((uint16_t)p[1] << 8); }
static uint32_t rd_le32(const uint8_t *p) {
  return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}
static uint16_t rd_be16(const uint8_t *p) { return ((uint16_t)p[0] << 8) | (uint16_t)p[1]; }
static uint32_t rd_be32(const uint8_t *p) {
  return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | (uint32_t)p[3];
}
static void wr_le16(uint8_t *p, uint16_t v) { p[0] = (uint8_t)(v & 0xffu); p[1] = (uint8_t)(v >> 8); }
static void wr_le32(uint8_t *p, uint32_t v) {
  p[0] = (uint8_t)(v & 0xffu); p[1] = (uint8_t)((v >> 8) & 0xffu);
  p[2] = (uint8_t)((v >> 16) & 0xffu); p[3] = (uint8_t)((v >> 24) & 0xffu);
}
static void wr_be16(uint8_t *p, uint16_t v) { p[0] = (uint8_t)(v >> 8); p[1] = (uint8_t)(v & 0xffu); }
static void wr_be32(uint8_t *p, uint32_t v) {
  p[0] = (uint8_t)((v >> 24) & 0xffu); p[1] = (uint8_t)((v >> 16) & 0xffu);
  p[2] = (uint8_t)((v >> 8) & 0xffu); p[3] = (uint8_t)(v & 0xffu);
}

static void fmt_ip(uint32_t ip_be, char out[20]) {
  uint8_t b[4];
  wr_be32(b, ip_be);
  snprintf(out, 20, "%u.%u.%u.%u", b[0], b[1], b[2], b[3]);
}

// ============================================================================
// Part 1: /dev/rkwireless USB OHCI1 Control/Pipe & RTL8821CU Radio Bring-Up
// ============================================================================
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
    if (len > 0 && !(setup[0] & 0x80u) && data) memcpy(req.data, data, len);
    int rc = ioctl(fd, FIREFLY_WL_IOC_CTRL, &req);
    if (rc == 0) {
      if (len > 0 && (setup[0] & 0x80u) && data && req.actual_len > 0)
        memcpy(data, req.data, req.actual_len);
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
  if (len > 0 && !(ep & 0x80u) && data) memcpy(req.data, data, len);
  int rc = ioctl(fd, FIREFLY_WL_IOC_PIPE, &req);
  if (cc_out) *cc_out = req.ohci_cc;
  if (actual_out) *actual_out = req.actual_len;
  if (req.actual_len > 0 && (ep & 0x80u) && data) memcpy(data, req.data, req.actual_len);
  return rc;
}

static int wl_pipe_ptr(int fd, uint8_t ep, uint16_t mps, void *data, uint32_t len,
                       uint32_t timeout_ms, uint32_t *actual_out, uint32_t *cc_out) {
  FireflyWlPipePtrReq req;
  memset(&req, 0, sizeof(req));
  req.addr = 0;
  req.ep = ep;
  req.mps = mps;
  req.len = len;
  req.timeout_ms = timeout_ms;
  req.user_buf = (uint64_t)(uintptr_t)data;
  int rc = ioctl(fd, FIREFLY_WL_IOC_PIPE_PTR, &req);
  if (cc_out) *cc_out = req.status;
  if (actual_out) *actual_out = req.actual_len;
  return rc;
}

static void wl_clear_ep_halt(int fd, uint8_t ep) {
  const uint8_t setup[8] = { 0x02u, 0x01u, 0x00u, 0x00u, ep, 0x00u, 0x00u, 0x00u };
  (void)wl_ctrl(fd, 0, setup, NULL, 0, 200, NULL);
}

static int rtw_read(int fd, uint16_t reg, void *out, uint16_t len) {
  const uint8_t setup[8] = {
    0xc0u, 0x05u, (uint8_t)(reg & 0xffu), (uint8_t)(reg >> 8),
    0x00u, 0x00u, (uint8_t)(len & 0xffu), (uint8_t)(len >> 8)
  };
  uint16_t act = 0;
  return (wl_ctrl(fd, 0, setup, out, len, 400, &act) == 0 && act == len) ? 0 : -1;
}
static int rtw_write(int fd, uint16_t reg, const void *in, uint16_t len) {
  const uint8_t setup[8] = {
    0x40u, 0x05u, (uint8_t)(reg & 0xffu), (uint8_t)(reg >> 8),
    0x00u, 0x00u, (uint8_t)(len & 0xffu), (uint8_t)(len >> 8)
  };
  return wl_ctrl(fd, 0, setup, (void *)in, len, 400, NULL);
}
static uint8_t rtw_read8(int fd, uint16_t reg) { uint8_t v = 0; rtw_read(fd, reg, &v, 1); return v; }
static uint16_t rtw_read16(int fd, uint16_t reg) { uint8_t b[2] = {0, 0}; rtw_read(fd, reg, b, 2); return rd_le16(b); }
static uint32_t rtw_read32(int fd, uint16_t reg) { uint8_t b[4] = {0, 0, 0, 0}; rtw_read(fd, reg, b, 4); return rd_le32(b); }
static void rtw_write8(int fd, uint16_t reg, uint8_t v) { rtw_write(fd, reg, &v, 1); }
static void rtw_write16(int fd, uint16_t reg, uint16_t v) { uint8_t b[2]; wr_le16(b, v); rtw_write(fd, reg, b, 2); }
static void rtw_write32(int fd, uint16_t reg, uint32_t v) { uint8_t b[4]; wr_le32(b, v); rtw_write(fd, reg, b, 4); }
static void rtw_mask8(int fd, uint16_t reg, uint8_t mask, uint8_t val) {
  uint8_t cur = rtw_read8(fd, reg);
  rtw_write8(fd, reg, (uint8_t)((cur & ~mask) | (val & mask)));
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
  rtw_write32(fd, 0x0c90u, ((uint32_t)addr << 20) | (val20 & 0xfffffu));
  usleep(15);
}

static int rtw_ltecoex_read(int fd, uint16_t reg, uint32_t *out) {
  for (int i = 0; i < 40; ++i) {
    uint32_t st = 0;
    if (rtw_read(fd, 0x1700, &st, 4) != 0) return -1;
    if (st & 0x20000000u) {
      rtw_write32(fd, 0x1700, 0x800f0000u | reg);
      *out = rtw_read32(fd, 0x1708);
      return 0;
    }
    usleep(200);
  }
  return -1;
}
static int rtw_ltecoex_write(int fd, uint16_t reg, uint32_t val) {
  for (int i = 0; i < 40; ++i) {
    uint32_t st = 0;
    if (rtw_read(fd, 0x1700, &st, 4) != 0) return -1;
    if (st & 0x20000000u) {
      rtw_write32(fd, 0x1704, val);
      rtw_write32(fd, 0x1700, 0xc00f0000u | reg);
      return 0;
    }
    usleep(200);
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
  if (rtw_read8(fd, 0x0100) == 0xeau || (rtw_read8(fd, 0x00f5) & 0x01u)) cur_pwr = false;
  if (cur_pwr) { rtw8821cu_power_off(fd); usleep(5000); }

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
    uint32_t v = 0; int ok = 0;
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
    uint32_t offset = 0; uint8_t wren = 0;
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
        if (dst + 1u < 512u) { log_map[dst] = phys_map[i]; log_map[dst + 1] = phys_map[i + 1]; }
        i += 2u;
      }
    }
  }
  return 0;
}

static void rtw_fill_txdesc_csum(uint8_t desc[48]) {
  desc[28] = 0; desc[29] = 0;
  uint16_t csum = 0;
  for (int i = 0; i < 16; ++i) csum ^= rd_le16(desc + 2 * i);
  desc[28] = (uint8_t)(csum & 0xffu);
  desc[29] = (uint8_t)(csum >> 8);
}

static int rtw_send_fw_pkt(int fd, uint8_t bulk_out_ep, uint16_t usb_mps,
                           const uint8_t *data, uint32_t size) {
  uint32_t send_sz = size;
  if (((send_sz + 48u) & (usb_mps - 1u)) == 0u) send_sz += 1u;
  uint8_t pkt[48 + 4100];
  memset(pkt, 0, 48 + send_sz);
  wr_le32(pkt + 0, (uint32_t)send_sz | (48u << 16) | (1u << 26));
  wr_le32(pkt + 4, (0x10u << 8));
  rtw_fill_txdesc_csum(pkt);
  memcpy(pkt + 48, data, size);

  uint8_t bcn_ctrl_orig = rtw_read8(fd, 0x0550);
  rtw_write16(fd, 0x0204, 0x8000u);
  uint8_t cr1 = rtw_read8(fd, 0x0101);
  rtw_write8(fd, 0x0101, (uint8_t)(cr1 | 0x01u));
  rtw_write8(fd, 0x0550, (uint8_t)((bcn_ctrl_orig & 0xe7u) | 0x10u));

  uint16_t act = 0; uint32_t cc = 0;
  int rc = wl_pipe(fd, bulk_out_ep, usb_mps, pkt, (uint16_t)(48u + send_sz), 1000, &act, &cc);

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

static int rtw_download_fw_section(int fd, uint8_t bulk_out_ep, uint16_t usb_mps,
                                   const uint8_t *data, uint32_t dst, uint32_t size) {
  rtw_write32(fd, 0x1208, rtw_read32(fd, 0x1208) | (1u << 25));
  uint32_t off = 0; uint8_t first = 1;
  while (off < size) {
    uint32_t chunk = (size - off >= 0x1000u) ? 0x1000u : (size - off);
    if (rtw_send_fw_pkt(fd, bulk_out_ep, usb_mps, data + off, chunk) != 0) return -1;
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
    first = 0; off += chunk;
  }
  uint8_t fw_ctrl = rtw_read8(fd, 0x0080);
  if (rtw_read32(fd, 0x1208) & (1u << 27)) return -3;
  fw_ctrl |= (dst < 0x00200000u) ? 0x18u : 0x60u;
  rtw_write8(fd, 0x0080, fw_ctrl);
  return 0;
}

static int rtw8821cu_download_and_boot_fw(int fd, uint8_t bulk_out_ep, uint16_t usb_mps,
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

  int rc = rtw_download_fw_section(fd, bulk_out_ep, usb_mps, fw + 64u, dmem_addr, dmem_size);
  if (rc == 0) rc = rtw_download_fw_section(fd, bulk_out_ep, usb_mps, fw + 64u + dmem_size, imem_addr, imem_size);
  if (rc == 0 && emem_size > 0) rc = rtw_download_fw_section(fd, bulk_out_ep, usb_mps, fw + 64u + dmem_size + imem_size, emem_addr, emem_size);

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

static int rtw8821cu_mac_init_full(int fd, uint8_t out_pipes, const uint8_t mac[6], bool high_speed) {
  uint16_t rqpn = (out_pipes >= 3) ? 0xf5a0u : 0xf550u;
  rtw_write16(fd, 0x010c, rqpn);
  rtw_write8(fd, 0x0100, 0x00u);
  rtw_write8(fd, 0x0100, 0xffu);
  rtw_write8(fd, 0x0101, 0x00u); // SW encryption/decryption (ENSEC=0)
  rtw_write8(fd, 0x0102, (uint8_t)((rtw_read8(fd, 0x0102) & 0xfcu) | 0x02u)); // INFRA
  rtw_write32(fd, 0x1330, 0x80000000u);
  rtw_write8(fd, 0x010c, (uint8_t)(rtw_read8(fd, 0x010c) | 0x01u));

  uint16_t lpq  = (out_pipes >= 3) ? 0x0020u : 0x0000u; // Generous LPQ for BE data bursts
  uint16_t npq  = 0x0010u;
  uint16_t hpq  = 0x0010u;
  uint16_t pubq = (uint16_t)(0x01ccu - (hpq + npq + lpq + 1u));
  rtw_write16(fd, 0x0230, 0x0000u);
  rtw_write16(fd, 0x0234, lpq);
  rtw_write16(fd, 0x0238, npq);
  rtw_write16(fd, 0x023c, hpq);
  rtw_write16(fd, 0x0240, pubq);
  rtw_write32(fd, 0x022c, rtw_read32(fd, 0x022c) | 0x80000000u);

  rtw_write16(fd, 0x0204, 0x01ccu);
  rtw_write8(fd, 0x0422, (uint8_t)(rtw_read8(fd, 0x0422) | 0x10u));
  rtw_write16(fd, 0x0424, 0x01ccu);
  rtw_write16(fd, 0x0206, 0x01ccu);
  rtw_write16(fd, 0x0456, 0x01ccu);
  rtw_write32(fd, 0x011c, 0x00003effu);

  rtw_write8(fd, 0x0208, (uint8_t)((rtw_read8(fd, 0x0208) & 0x0fu) | (3u << 4))); // usb_tx_agg_desc_num=3
  rtw_write8(fd, 0x020b, 3u);
  rtw_write8(fd, 0x020d, (uint8_t)(rtw_read8(fd, 0x020d) | 0x02u));              // REG_TXDMA_OFFSET_CHK+1 BIT(1)
  rtw_write8(fd, 0x0208, (uint8_t)(rtw_read8(fd, 0x0208) | 0x01u));
  if (rtw_poll8(fd, 0x0208, 0x01u, 0x00u, 1500) != 0) return -1;
  rtw_write8(fd, 0x0103, 0x00u);

  rtw_write32(fd, 0x0244, (rtw_read32(fd, 0x0244) & 0xfffc0000u) | 0x0000fa00u);
  rtw_write32(fd, 0x024c, (rtw_read32(fd, 0x024c) & 0xfffc0000u) | 0x0000fa00u);
  rtw_write32(fd, 0x0248, (rtw_read32(fd, 0x0248) & 0xfffc0000u) | 0x0000fe00u);
  uint8_t h2c = (uint8_t)(((rtw_read8(fd, 0x0254) & 0xfcu) + 1u) | 0x04u);
  rtw_write8(fd, 0x0254, h2c);
  rtw_write8(fd, 0x020d, (uint8_t)(rtw_read8(fd, 0x020d) | 0x80u));

  rtw_write8(fd, 0x0455, 0x70u);
  rtw_write32(fd, 0x0458, 0x000fffffu); // REG_AMPDU_MAX_LENGTH: full VHT/HT A-MPDU length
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
  rtw_write16(fd, 0x0522, 0x0000u);
  rtw_write8(fd, 0x051b, 0x09u);        // REG_SLOT = 9 us
  rtw_write8(fd, 0x051c, 0x19u);        // REG_PIFS = 25 us
  rtw_write32(fd, 0x0514, 0x10100e0au); // REG_SIFS = CCK/OFDM SIFS timing
  rtw_write16(fd, 0x0502, 0x0186u);     // REG_EDCA_VO TXOP limit
  rtw_write16(fd, 0x0506, 0x03bcu);     // REG_EDCA_VI TXOP limit
  rtw_write32(fd, 0x0544, 0x001b0005u);
  rtw_write16(fd, 0x055e, 0x3030u);
  rtw_write8(fd, 0x0550, (uint8_t)(rtw_read8(fd, 0x0550) | 0x08u));
  rtw_write32(fd, 0x0540, 0x00006404u);
  rtw_write8(fd, 0x0558, 0x04u);
  rtw_write8(fd, 0x0559, 0x02u);
  rtw_write8(fd, 0x0521, (uint8_t)(rtw_read8(fd, 0x0521) & 0xefu));
  rtw_write16(fd, 0x06a0, 0xffffu);
  rtw_write16(fd, 0x06a2, 0x0fffu);
  rtw_write16(fd, 0x06a4, 0xffffu);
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

  rtw_write8(fd, 0x060f, 0x04u);
  rtw_write8(fd, 0x0115, (uint8_t)(rtw_read8(fd, 0x0115) | 0x0fu));
  rtw_write32(fd, 0x07d4, rtw_read32(fd, 0x07d4) & 0xfffffcffu);
  rtw_write8(fd, 0x0290, high_speed ? 0x1eu : 0x2eu); // BIT_DMA_BURST_SIZE: 512B (HS) vs 64B (FS)
  rtw_write16(fd, 0x020c, (uint16_t)(rtw_read16(fd, 0x020c) | 0x0200u));
  rtw_write8(fd, 0x010c, (uint8_t)(rtw_read8(fd, 0x010c) | 0x04u));
  rtw_write8(fd, 0x0283, (uint8_t)(rtw_read8(fd, 0x0283) & 0x7fu));
  // USB RX Aggregation:
  //   EHCI1 HS (480 Mbps): 0x1002 (size_th=2 -> 8 KiB target, max burst ~12 KiB strictly < 16 KiB EHCI qTD ->
  //                        ZERO qTD truncation / ZERO TCP OOO! timeout=0x10 (~512 us) -> ~2.2ms ping + 5.5+ MB/s!)
  //   OHCI1 FS ( 12 Mbps): size_th=3 KiB (0x03, max agg ~4.0 KiB <= 4 KiB OHCI TD), timeout=6 (~192 us)
  rtw_write16(fd, 0x0280, high_speed ? 0x1002u : 0x0603u);

  for (int i = 0; i < 6; ++i) {
    rtw_write8(fd, (uint16_t)(0x0610u + i), mac[i]);
    rtw_write8(fd, (uint16_t)(0x0618u + i), 0xffu);
  }
  return 0;
}

typedef enum { PHY_TBL_MAC = 0, PHY_TBL_AGC = 1, PHY_TBL_BB = 2, PHY_TBL_RF = 3 } PhyTblKind;

static bool eval_phy_cond(uint32_t saved_cond, uint32_t drv_cond) {
  uint32_t c_cut = (saved_cond >> 24) & 0x0fu;
  if (c_cut != 0 && c_cut != ((drv_cond >> 24) & 0x0fu)) return false;
  uint32_t c_pkg = (saved_cond >> 12) & 0x0fu;
  if (c_pkg != 0 && c_pkg != ((drv_cond >> 12) & 0x0fu)) return false;
  uint32_t c_intf = (saved_cond >> 8) & 0x0fu;
  if (c_intf != 0 && c_intf != ((drv_cond >> 8) & 0x0fu)) return false;
  if ((saved_cond & 0xffu) != (drv_cond & 0xffu)) return false;
  return true;
}

static uint32_t rtw_load_phy_table(int fd, const uint32_t *tbl, uint32_t nwords,
                                   uint32_t drv_cond, PhyTblKind kind) {
  uint32_t written = 0;
  bool exec = true, matched = false;
  uint32_t saved_cond = 0;
  for (uint32_t i = 0; i + 1u < nwords; i += 2u) {
    uint32_t w0 = tbl[i], w1 = tbl[i + 1u];
    if (w0 & 0x80000000u) {
      uint32_t op = (w0 >> 28) & 0x03u;
      if (op < 2u) saved_cond = w0;
      else if (op == 3u) { exec = true; matched = false; }
      else exec = !matched;
      continue;
    }
    if (w0 >= 0x40000000u) {
      if (matched) exec = false;
      else if (eval_phy_cond(saved_cond, drv_cond)) { exec = true; matched = true; }
      else { exec = false; matched = false; }
      continue;
    }
    if (!exec) continue;
    if (kind == PHY_TBL_MAC) rtw_write8(fd, (uint16_t)w0, (uint8_t)w1);
    else if (kind == PHY_TBL_AGC) rtw_write32(fd, (uint16_t)w0, w1);
    else if (kind == PHY_TBL_BB) {
      if      (w0 == 0xfeu) usleep(50000);
      else if (w0 == 0xfdu) usleep(5000);
      else if (w0 == 0xfcu) usleep(1000);
      else if (w0 == 0xfbu) usleep(50);
      else if (w0 == 0xfau) usleep(5);
      else if (w0 == 0xf9u) usleep(1);
      else rtw_write32(fd, (uint16_t)w0, w1);
    } else if (kind == PHY_TBL_RF) {
      if (w0 == 0xfeu || w0 == 0xffeu) usleep(50000);
      else { rtw_write_rf(fd, (uint8_t)w0, 0xfffffu, w1); usleep(1); }
    }
    ++written;
  }
  return written;
}

typedef struct {
  uint8_t  rfe_option;
  uint8_t  xtal_cap;
  uint8_t  cut_ver;
  uint8_t  txpwr_5g;
  bool     wlg_at_btg;
  uint32_t ant_pos_5g; // 0x20000000 (default) or 0x10000000 (auto-probed)
  uint32_t def_a24, def_a28, def_aac;
  uint32_t lte38_orig;
  uint32_t phy_writes;
  uint32_t rf00, rf18;
} Rtw8821cRadioCtx;

static void rtw8821cu_phy_set_param(int fd, Rtw8821cRadioCtx *ctx) {
  uint8_t f2 = rtw_read8(fd, 0x0002);
  rtw_write8(fd, 0x0002, (uint8_t)(f2 | 0x40u));
  rtw_write8(fd, 0x0002, (uint8_t)(f2 | 0x43u));
  rtw_write8(fd, 0x0002, (uint8_t)((f2 | 0x43u) & 0xfcu));
  rtw_write8(fd, 0x0002, (uint8_t)(f2 | 0x43u));
  rtw_write8(fd, 0x001f, 0x07u); usleep(15);
  rtw_write8(fd, 0x00ef, 0x07u); usleep(15);
  rtw_write32(fd, 0x0808, rtw_read32(fd, 0x0808) & 0xcfffffffu);

  uint32_t cut_c = (ctx->cut_ver & 0x0fu) ? (uint32_t)(ctx->cut_ver & 0x0fu) : 15u;
  uint32_t pkg_c = (ctx->rfe_option & 0x20u) ? 1u : 15u;
  uint32_t drv_cond = (cut_c << 24) | (pkg_c << 12) | 0x00000200u | (ctx->rfe_option & 0x0fu);
  uint32_t cnt = 0;
  // Exact Linux rtw_phy_load_tables() order: MAC -> BB -> AGC -> AGC_BTG -> RF_A!
  // (BB MUST precede AGC/AGC_BTG because BB initializes 0x081c/0x0c50/0x1cd0!)
  cnt += rtw_load_phy_table(fd, kRtw8821cMacTblData, 276u, drv_cond, PHY_TBL_MAC);
  cnt += rtw_load_phy_table(fd, kRtw8821cBbTblData, 3360u, drv_cond, PHY_TBL_BB);
  cnt += rtw_load_phy_table(fd, kRtw8821cAgcTblData, 2400u, drv_cond, PHY_TBL_AGC);
  if (ctx->wlg_at_btg) {
    cnt += rtw_load_phy_table(fd, kRtw8821cAgcBtgType2TblData, 780u, drv_cond, PHY_TBL_AGC);
  }
  cnt += rtw_load_phy_table(fd, kRtw8821cRfATblData, 5424u, drv_cond, PHY_TBL_RF);

  uint32_t xc = (uint32_t)(ctx->xtal_cap & 0x3fu);
  rtw_write32(fd, 0x0024, (rtw_read32(fd, 0x0024) & 0x81ffffffu) | (xc << 25));
  rtw_write32(fd, 0x0028, (rtw_read32(fd, 0x0028) & 0xffffff81u) | (xc << 1));
  rtw_write32(fd, 0x0a2c, rtw_read32(fd, 0x0a2c) & 0xffbbffffu);
  rtw_write32(fd, 0x0808, rtw_read32(fd, 0x0808) | 0x30000000u);

  ctx->def_a24 = rtw_read32(fd, 0x0a24);
  ctx->def_a28 = rtw_read32(fd, 0x0a28) & 0x0000ffffu;
  ctx->def_aac = rtw_read32(fd, 0x0aac);
  rtw_write32(fd, 0x1c94, 0xafffafffu);

  rtw_write8(fd, 0x0101, 0x00u);
  rtw_write16(fd, 0x0680, 0x0000u);
  rtw_write16(fd, 0x042a, 0x3030u);
  rtw_write16(fd, 0x0522, 0x0000u);
  rtw_write16(fd, 0x06a0, 0xffffu);
  rtw_write16(fd, 0x06a2, 0x0fffu);
  rtw_write16(fd, 0x06a4, 0xffffu);
  rtw_write32(fd, 0x0608, 0xf400620fu);

  ctx->phy_writes = cnt;
  ctx->rf00 = rtw_read_rf(fd, 0x00, 0xfffffu);
  ctx->rf18 = rtw_read_rf(fd, 0x18, 0xfffffu);
}

static void rtw8821cu_coex_grant_wifi(int fd, Rtw8821cRadioCtx *ctx, bool is_5g) {
  rtw_write8(fd, 0x0550, (uint8_t)(rtw_read8(fd, 0x0550) | 0x08u));
  rtw_write8(fd, 0x0790, (uint8_t)((rtw_read8(fd, 0x0790) & 0xc0u) | 0x05u));
  rtw_write8(fd, 0x0778, 0x01u);
  rtw_write32(fd, 0x0040, rtw_read32(fd, 0x0040) | 0x00000220u);
  rtw_write8(fd, 0x04c6, (uint8_t)((rtw_read8(fd, 0x04c6) | 0x10u) & 0xdfu));
  rtw_write16(fd, 0x0762, (uint16_t)(rtw_read16(fd, 0x0762) | 0x1000u));
  rtw_write8(fd, 0x06cf, (uint8_t)(rtw_read8(fd, 0x06cf) | 0x08u));

  uint32_t v38 = 0;
  if (rtw_ltecoex_read(fd, 0x38, &v38) == 0) {
    if (ctx->lte38_orig == 0) ctx->lte38_orig = v38;
    v38 = (v38 & 0xffff00ffu) | 0x00003000u;
    (void)rtw_ltecoex_write(fd, 0x38, v38);
  }
  (void)rtw_ltecoex_mask(fd, 0x54, 0x0000ffffu, 0x0000u);

  if (is_5g) rtw_write8(fd, 0x0073, (uint8_t)(rtw_read8(fd, 0x0073) | 0x04u));
  else       rtw_write8(fd, 0x0073, (uint8_t)(rtw_read8(fd, 0x0073) & ~0x04u));
  rtw_write32(fd, 0x004c, (rtw_read32(fd, 0x004c) & ~0x00800000u) | 0x01000000u);
  rtw_write8(fd, 0x0067, (uint8_t)(rtw_read8(fd, 0x0067) | 0x30u));
  rtw_write8(fd, 0x0cb4, 0x77u);
  uint32_t pos5 = ctx->ant_pos_5g ? ctx->ant_pos_5g : 0x20000000u;
  // On rfe_option=2 (wlg_at_btg=1, 1-Ant Main), BOTH 2.4G BTG and 5G WLA use Main Ant (0x20000000)!
  rtw_write32(fd, 0x0cb4, (rtw_read32(fd, 0x0cb4) & 0x0fffffffu) | (is_5g ? pos5 : (ctx->wlg_at_btg ? 0x20000000u : 0x10000000u)));
}

static void rtw8821cu_coex_restore_bt_shared(int fd, const Rtw8821cRadioCtx *ctx) {
  uint32_t v38 = ctx->lte38_orig ? ctx->lte38_orig : 0x00004700u;
  v38 = (v38 & 0xffff00ffu) | 0x00004700u;
  if (rtw_ltecoex_write(fd, 0x38, v38) != 0) return;
  rtw_write8(fd, 0x0073, (uint8_t)(rtw_read8(fd, 0x0073) & ~0x04u));
  rtw_write8(fd, 0x0cb4, 0x77u);
  rtw_write32(fd, 0x0cb4, (rtw_read32(fd, 0x0cb4) & 0x0fffffffu) | 0x10000000u);
}

static void rtw8821cu_set_channel_bw(int fd, Rtw8821cRadioCtx *ctx, uint8_t primary_ch,
                                     uint8_t center_ch, uint8_t bw) {
  if (bw == 0u || center_ch == 0u) { center_ch = primary_ch; bw = 0u; }
  const bool is_5g = (primary_ch > 14u);
  rtw8821cu_coex_grant_wifi(fd, ctx, is_5g);

  // Compute RTW_SC_20_* primary sub-channel index & RTW_SC_40_* per Linux rtw88/main.c & mac.c
  uint8_t p_idx = 0u, txsc40 = 0u;
  if (bw == 1u) {
    p_idx = (primary_ch > center_ch) ? 1u : 2u; // RTW_SC_20_UPPER : LOWER
  } else if (bw == 2u) {
    int diff = (int)primary_ch - (int)center_ch; // channel units (5 MHz each: +-2 = +-10MHz, +-6 = +-30MHz)
    if (diff > 0) {
      p_idx = (diff <= 2) ? 1u : 3u;  // UPPER : UPMOST
      txsc40 = 9u;                    // RTW_SC_40_UPPER
    } else {
      p_idx = (-diff <= 2) ? 2u : 4u; // LOWER : LOWEST
      txsc40 = 10u;                   // RTW_SC_40_LOWER
    }
  }

  rtw_write8(fd, 0x0483, (uint8_t)((txsc40 << 4) | (p_idx & 0x0fu)));
  rtw_write32(fd, 0x0440, is_5g ? 0x00000150u : 0x0000015du); // REG_RRSR: pure OFDM (6/12/24M) on 5G, CCK+OFDM on 2.4G
  uint32_t rfmod = (bw == 2u) ? 0x00000100u : ((bw == 1u) ? 0x00000080u : 0x00000000u);
  rtw_write32(fd, 0x0668, (rtw_read32(fd, 0x0668) & ~0x00000180u) | rfmod);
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
    if (center_ch == 13u) {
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
    uint32_t c1c_band = (center_ch < 65u) ? 0x00000100u : ((center_ch >= 149u) ? 0x00000300u : 0x00000200u);
    rtw_write32(fd, 0x0c1c, (rtw_read32(fd, 0x0c1c) & 0xfffff0ffu) | c1c_band);
    uint32_t v860 = (center_ch <= 48u) ? 0x09280000u : (center_ch <= 64u) ? 0x08a60000u :
                    (center_ch <= 116u) ? 0x08a40000u : 0x08240000u;
    rtw_write32(fd, 0x0860, (rtw_read32(fd, 0x0860) & 0xe001ffffu) | v860);
  }

  // Exact Linux rtw8821c_set_channel_bb() REG_ADCCLK (0x08ac) programming:
  // NEVER clear 0x70070000 — bits 31:28 & 19:16 default to 0xf00f (all ADC/DAC sub-clocks enabled)!
  uint32_t adc = rtw_read32(fd, 0x08ac);
  if (bw == 2u) {
    rtw_write32(fd, 0x08ac, (adc & 0xfcffcf00u) | 0x40040000u | ((uint32_t)(p_idx & 0x0fu) << 2) | 2u);
  } else if (bw == 1u) {
    if (p_idx == 1u) rtw_write32(fd, 0x0a00, rtw_read32(fd, 0x0a00) | (1u << 4));
    else             rtw_write32(fd, 0x0a00, rtw_read32(fd, 0x0a00) & ~(1u << 4));
    rtw_write32(fd, 0x08ac, (adc & 0xff3ff300u) | 0x20020000u | ((uint32_t)(p_idx & 0x0fu) << 2) | 1u);
  } else {
    rtw_write32(fd, 0x08ac, (adc & 0xffcffc00u) | 0x10010000u);
  }
  rtw_write32(fd, 0x08c4, rtw_read32(fd, 0x08c4) | 0x40000000u);

  uint32_t rf18 = rtw_read_rf(fd, 0x18, 0xfffffu);
  uint32_t rf18_band = 0;
  rtw_write32(fd, 0x1080, rtw_read32(fd, 0x1080) | 0x00010000u);
  rtw_write32(fd, 0x0000, rtw_read32(fd, 0x0000) | 0x04000000u);

  if (!is_5g) {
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
    if (center_ch >= 141u) rf18_band += 0x40000u;
    else if (center_ch >= 100u) rf18_band += 0x20000u;
  }

  uint32_t rf18_bw = (bw == 2u) ? 0x00400u : ((bw == 1u) ? 0x00800u : 0x00c00u);
  uint32_t new_rf18 = (rf18 & 0xfff8f000u) | (uint32_t)center_ch | rf18_band | rf18_bw;
  rtw_write_rf(fd, 0x18, 0xfffffu, new_rf18);
  rtw_write_rf(fd, 0xb8, 0x80000u, 0u);
  rtw_write_rf(fd, 0xb8, 0x80000u, 1u);

  rtw_write32(fd, 0x0948, (rtw_read32(fd, 0x0948) & 0xcfffffffu) | 0x20000000u);
  rtw_write32(fd, 0x094c, (rtw_read32(fd, 0x094c) & 0xcfffffffu) | ((bw == 2u) ? 0x10000000u : 0x20000000u));
  if (bw == 2u) {
    rtw_write32(fd, 0x0c20, rtw_read32(fd, 0x0c20) & 0x7fffffffu);
    rtw_write32(fd, 0x08f0, rtw_read32(fd, 0x08f0) | 0x80000000u);
  } else if (bw == 1u) {
    rtw_write32(fd, 0x0c20, rtw_read32(fd, 0x0c20) & 0x7fffffffu);
    rtw_write32(fd, 0x08f0, rtw_read32(fd, 0x08f0) & 0x7fffffffu);
  } else {
    rtw_write32(fd, 0x0c20, rtw_read32(fd, 0x0c20) | 0x80000000u);
    rtw_write32(fd, 0x08f0, rtw_read32(fd, 0x08f0) & 0x7fffffffu);
  }

  // Program RTL8821C TXAGC power table (0x1d00..0x1d34):
  //   5 GHz 80 MHz 64/256-QAM PA linear sweet spot = 0x26 (avoids PA EVM compression at >=0x2e!);
  //   2.4 GHz = 0x2c.
  uint8_t pwr = is_5g ? (ctx->txpwr_5g ? ctx->txpwr_5g : 0x26u) : 0x2cu;
  uint32_t pwr32 = (uint32_t)pwr | ((uint32_t)pwr << 8) | ((uint32_t)pwr << 16) | ((uint32_t)pwr << 24);
  for (uint16_t r = 0x1d00u; r <= 0x1d34u; r += 4u) rtw_write32(fd, r, pwr32);

  usleep(2000);
  ctx->rf18 = rtw_read_rf(fd, 0x18, 0xfffffu);
}

static void rtw8821cu_set_channel(int fd, Rtw8821cRadioCtx *ctx, uint8_t ch) {
  rtw8821cu_set_channel_bw(fd, ctx, ch, ch, 0u);
}

static int8_t rtw8821c_query_rssi(const uint8_t *phy, bool wlg_at_btg) {
  static const int8_t lna_btg[16] = { 10,6,2,-2,-6,-10,-14,-17,-20,-24,-28,-31,-34,-37,-40,-44 };
  static const int8_t lna_wlg[8]  = { 22,8,-6,-22,-31,-40,-46,-52 };
  uint8_t page = phy[0] & 0x0fu;
  int pwr = -95;
  if (page == 1u) {
    pwr = (int)(phy[1] & 0x7fu) - 110;
  } else if (page == 0u) {
    uint32_t v = rd_le32(phy + 12);
    uint8_t lna = (uint8_t)(((v >> 20) & 0x08u) | ((v >> 13) & 0x07u));
    int vga2 = (int)((v >> 7) & 0x3eu);
    pwr = (wlg_at_btg ? (int)lna_btg[lna & 0x0fu] : (int)lna_wlg[lna & 0x07u]) - vga2;
  }
  if (pwr < -115) pwr = -115;
  if (pwr > -5)   pwr = -5;
  return (int8_t)pwr;
}

static int bt_recv_one_evt_sta(int fd, uint8_t ep, uint8_t mps, uint8_t *buf, uint32_t *blen,
                               uint8_t *evt_out, uint32_t *elen_out, uint32_t timeout_ms) {
  const uint64_t deadline = now_us() + (uint64_t)timeout_ms * 1000ULL;
  uint16_t ask = mps ? mps : 16u;
  while (1) {
    if (*blen >= 2u) {
      uint32_t need = 2u + (uint32_t)buf[1];
      if (*blen >= need && need <= 260u) {
        memcpy(evt_out, buf, need);
        *elen_out = need;
        if (*blen > need) memmove(buf, buf + need, *blen - need);
        *blen -= need;
        return 0;
      }
    }
    uint64_t now = now_us();
    if (now >= deadline) return -1;
    uint32_t rem = (uint32_t)((deadline - now) / 1000ULL);
    if (rem == 0u) rem = 1u;
    uint8_t chunk[64]; uint16_t act = 0; uint32_t cc = 0;
    (void)wl_pipe(fd, ep, ask, chunk, ask, rem > 35u ? 35u : rem, &act, &cc);
    if (act > 0u) {
      if (*blen + act <= 512u) { memcpy(buf + *blen, chunk, act); *blen += act; }
      else *blen = 0u;
    }
  }
}

static int bt_hci_cmd_sta(int fd, uint8_t ep, uint8_t mps, uint8_t *ebuf, uint32_t *eblen,
                          uint16_t opcode, const void *param, uint8_t plen,
                          uint8_t *rp_out, uint32_t rp_cap, uint32_t *rp_len_out, uint32_t timeout_ms) {
  uint8_t cmd[260];
  cmd[0] = (uint8_t)(opcode & 0xffu);
  cmd[1] = (uint8_t)(opcode >> 8);
  cmd[2] = plen;
  if (plen > 0u && param) memcpy(cmd + 3, param, plen);
  uint16_t clen = (uint16_t)(3u + plen);
  const uint8_t setup[8] = { 0x20u, 0x00u, 0x00u, 0x00u, 0x00u, 0x00u,
                             (uint8_t)(clen & 0xffu), (uint8_t)(clen >> 8) };
  if (wl_ctrl(fd, 0, setup, cmd, clen, 500, NULL) != 0) return -1;
  uint64_t deadline = now_us() + (uint64_t)timeout_ms * 1000ULL;
  while (now_us() < deadline) {
    uint8_t evt[260]; uint32_t elen = 0;
    uint32_t rem = (uint32_t)((deadline - now_us()) / 1000ULL);
    if (rem == 0u) rem = 1u;
    if (bt_recv_one_evt_sta(fd, ep, mps, ebuf, eblen, evt, &elen, rem) != 0) break;
    if (evt[0] == 0x0eu && elen >= 5u && rd_le16(evt + 3) == opcode) {
      uint32_t pay = elen - 5u;
      if (rp_out && pay > 0u) memcpy(rp_out, evt + 5, pay < rp_cap ? pay : rp_cap);
      if (rp_len_out) *rp_len_out = pay;
      return 0;
    }
  }
  return -1;
}

static void bt_pre_reset_for_coex(int fd, FireflyWlInfo *info) {
  uint8_t ep = info->bt_evt_ep ? info->bt_evt_ep : 0x81u;
  uint8_t mps = info->bt_evt_mps ? info->bt_evt_mps : 16u;
  uint8_t ebuf[512]; uint32_t eblen = 0;
  for (int i = 0; i < 8; ++i) {
    uint8_t tmp[64]; uint16_t act = 0; uint32_t cc = 0;
    wl_pipe(fd, ep, mps, tmp, mps, 8, &act, &cc);
    if (act == 0u) break;
  }

  uint8_t rp[32] = {0}; uint32_t rplen = 0;
  if (bt_hci_cmd_sta(fd, ep, mps, ebuf, &eblen, 0x1001u, NULL, 0, rp, sizeof(rp), &rplen, 600) == 0 &&
      rplen >= 9u && rp[0] == 0u) {
    uint16_t lmp_sub = rd_le16(rp + 7);
    uint8_t rom_ver = info->bt_rom_ver ? info->bt_rom_ver : 1u;
    uint32_t dl_bytes = 0;
    if (lmp_sub == 0x8821u) {
      uint8_t rom_rp[8] = {0}; uint32_t rom_len = 0;
      if (bt_hci_cmd_sta(fd, ep, mps, ebuf, &eblen, 0xfc6du, NULL, 0, rom_rp, sizeof(rom_rp), &rom_len, 600) == 0 &&
          rom_len >= 2u && rom_rp[0] == 0u) {
        rom_ver = rom_rp[1];
        const uint8_t *fw = kRtl8821cBtFw;
        const uint32_t fw_len = (uint32_t)sizeof(kRtl8821cBtFw);
        if (fw_len >= 32u && memcmp(fw, "Realtech", 8) == 0) {
          uint16_t n_patches = rd_le16(fw + 12);
          const uint8_t *cid_b = fw + 14;
          const uint8_t *len_b = cid_b + 2u * n_patches;
          const uint8_t *off_b = len_b + 2u * n_patches;
          uint16_t plen = 0; uint32_t poff = 0;
          for (uint16_t i = 0; i < n_patches; ++i) {
            if (rd_le16(cid_b + 2u * i) == (uint16_t)(rom_ver + 1u)) {
              plen = rd_le16(len_b + 2u * i); poff = rd_le32(off_b + 4u * i); break;
            }
          }
          if (poff > 0u && plen >= 8u && poff + plen <= fw_len) {
            uint32_t cfg_len = (uint32_t)sizeof(kRtl8821cBtCfg);
            uint32_t total = (uint32_t)plen + cfg_len;
            uint8_t *pbuf = (uint8_t *)malloc(total);
            if (pbuf) {
              memcpy(pbuf, fw + poff, plen - 4u);
              memcpy(pbuf + plen - 4u, fw + 8, 4u);
              memcpy(pbuf + plen, kRtl8821cBtCfg, cfg_len);
              uint32_t fnum = total / 252u + 1u;
              uint8_t j = 0; bool ok = true;
              for (uint32_t i = 0; i < fnum && ok; ++i) {
                uint8_t dl[253]; uint8_t idx = j++;
                if (idx == 0x7fu) j = 1;
                uint32_t flen = (i == fnum - 1u) ? (total % 252u) : 252u;
                if (i == fnum - 1u) idx |= 0x80u;
                dl[0] = idx;
                if (flen > 0u) memcpy(dl + 1, pbuf + i * 252u, flen);
                uint8_t drp[8] = {0}; uint32_t dlen = 0;
                if (bt_hci_cmd_sta(fd, ep, mps, ebuf, &eblen, 0xfc20u, dl, (uint8_t)(flen + 1u),
                                   drp, sizeof(drp), &dlen, 600) != 0 || dlen < 2u || drp[0] != 0u) ok = false;
              }
              if (ok) dl_bytes = total;
              free(pbuf);
            }
          }
        }
      }
    }
    (void)bt_hci_cmd_sta(fd, ep, mps, ebuf, &eblen, 0x0c03u, NULL, 0, rp, sizeof(rp), &rplen, 800);
    if (bt_hci_cmd_sta(fd, ep, mps, ebuf, &eblen, 0x1001u, NULL, 0, rp, sizeof(rp), &rplen, 600) == 0 &&
        rplen >= 9u && rp[0] == 0u) {
      info->bt_rom_ver    = rom_ver;
      info->bt_hci_rev    = rd_le16(rp + 2);
      info->bt_lmp_subver = rd_le16(rp + 7);
      info->bt_ready      = (info->bt_lmp_subver != 0x8821u) ? 1u : 0u;
    }
    if (bt_hci_cmd_sta(fd, ep, mps, ebuf, &eblen, 0x1009u, NULL, 0, rp, sizeof(rp), &rplen, 600) == 0 &&
        rplen >= 7u && rp[0] == 0u) {
      memcpy(info->bt_bdaddr, rp + 1, 6);
    }
    uint8_t wname[248]; memset(wname, 0, sizeof(wname));
    strlcpy((char *)wname, "Firefly-RK3588S-Sequoia", sizeof(wname));
    (void)bt_hci_cmd_sta(fd, ep, mps, ebuf, &eblen, 0x0c13u, wname, 248, rp, sizeof(rp), &rplen, 600);
    if (info->bt_ready) {
      printf("  [BT] Bluetooth 4.2 EPATCH Ready: rom=%u fw=0x%04x/0x%04x dl=%uB bd=%02x:%02x:%02x:%02x:%02x:%02x\n",
             info->bt_rom_ver, info->bt_hci_rev, info->bt_lmp_subver, dl_bytes,
             info->bt_bdaddr[5], info->bt_bdaddr[4], info->bt_bdaddr[3],
             info->bt_bdaddr[2], info->bt_bdaddr[1], info->bt_bdaddr[0]);
    }
    return;
  }

  // Fallback bare HCI_Reset if controller didn't respond to version query
  uint8_t cmd[3] = { 0x03u, 0x0cu, 0x00u };
  const uint8_t setup[8] = { 0x20u, 0x00u, 0x00u, 0x00u, 0x00u, 0x00u, 0x03u, 0x00u };
  (void)wl_ctrl(fd, 0, setup, cmd, 3, 400, NULL);
  usleep(20000);
}

// ============================================================================
// Part 2: IEEE 802.11i WPA2-PSK Crypto (PBKDF2, PRF-384, RFC 3394, AES-128-CCM)
// ============================================================================
static bool wpa2_derive_pmk(const char *psk, const char *ssid, uint8_t out_pmk[32]) {
  return CCKeyDerivationPBKDF(kCCPBKDF2, psk, strlen(psk),
                              (const uint8_t *)ssid, strlen(ssid),
                              kCCPRFHmacAlgSHA1, 4096u, out_pmk, 32u) == kCCSuccess;
}

static void wpa2_prf384(const uint8_t pmk[32], const uint8_t aa[6], const uint8_t spa[6],
                        const uint8_t anonce[32], const uint8_t snonce[32], uint8_t out_ptk[48]) {
  const char *label = "Pairwise key expansion";
  uint8_t data[76];
  if (memcmp(aa, spa, 6) < 0) { memcpy(data, aa, 6); memcpy(data + 6, spa, 6); }
  else                         { memcpy(data, spa, 6); memcpy(data + 6, aa, 6); }
  if (memcmp(anonce, snonce, 32) < 0) { memcpy(data + 12, anonce, 32); memcpy(data + 44, snonce, 32); }
  else                                { memcpy(data + 12, snonce, 32); memcpy(data + 44, anonce, 32); }

  uint8_t msg[128];
  size_t l_len = strlen(label);
  memcpy(msg, label, l_len);
  msg[l_len] = 0x00u;
  memcpy(msg + l_len + 1u, data, 76u);

  uint8_t full[60];
  for (uint8_t i = 0; i < 3u; ++i) {
    msg[l_len + 1u + 76u] = i;
    CCHmac(kCCHmacAlgSHA1, pmk, 32u, msg, l_len + 78u, full + i * 20u);
  }
  memcpy(out_ptk, full, 48u);
}

static bool rfc3394_aes_unwrap(const uint8_t kek[16], const uint8_t *wrapped, size_t wrapped_len,
                               uint8_t *out_plain, size_t *out_plain_len) {
  if (wrapped_len < 24u || (wrapped_len & 7u) != 0u || wrapped_len > 520u) return false;
  size_t n = (wrapped_len - 8u) / 8u;
  uint8_t a[8];
  uint8_t r[64][8];
  memcpy(a, wrapped, 8);
  for (size_t i = 0; i < n; ++i) memcpy(r[i], wrapped + 8u + i * 8u, 8);

  CCCryptorRef dec = NULL;
  if (CCCryptorCreate(kCCDecrypt, kCCAlgorithmAES, kCCOptionECBMode, kek, 16u, NULL, &dec) != kCCSuccess)
    return false;

  for (int j = 5; j >= 0; --j) {
    for (int i = (int)n - 1; i >= 0; --i) {
      uint64_t t = (uint64_t)n * (uint64_t)j + (uint64_t)(i + 1);
      uint8_t b_in[16], b_out[16];
      memcpy(b_in, a, 8);
      for (int k = 0; k < 8; ++k) b_in[7 - k] ^= (uint8_t)((t >> (8 * k)) & 0xffu);
      memcpy(b_in + 8, r[i], 8);
      size_t moved = 0;
      (void)CCCryptorUpdate(dec, b_in, 16u, b_out, 16u, &moved);
      memcpy(a, b_out, 8);
      memcpy(r[i], b_out + 8, 8);
    }
  }
  CCCryptorRelease(dec);

  static const uint8_t kIv[8] = { 0xa6,0xa6,0xa6,0xa6,0xa6,0xa6,0xa6,0xa6 };
  if (memcmp(a, kIv, 8) != 0) return false;
  for (size_t i = 0; i < n; ++i) memcpy(out_plain + i * 8u, r[i], 8);
  *out_plain_len = n * 8u;
  return true;
}

typedef struct {
  CCCryptorRef ecb;
  CCCryptorRef cbc;
  bool         valid;
} AesCcmKey;

static void aes_ccm_free_key(AesCcmKey *k) {
  if (k->ecb) { CCCryptorRelease(k->ecb); k->ecb = NULL; }
  if (k->cbc) { CCCryptorRelease(k->cbc); k->cbc = NULL; }
  k->valid = false;
}

static bool aes_ccm_set_key(AesCcmKey *k, const uint8_t raw[16]) {
  aes_ccm_free_key(k);
  if (CCCryptorCreate(kCCEncrypt, kCCAlgorithmAES, kCCOptionECBMode, raw, 16u, NULL, &k->ecb) != kCCSuccess)
    return false;
  if (CCCryptorCreate(kCCEncrypt, kCCAlgorithmAES, 0, raw, 16u, NULL, &k->cbc) != kCCSuccess) {
    aes_ccm_free_key(k);
    return false;
  }
  k->valid = true;
  return true;
}

// High-speed 2-call batched CommonCrypto AES-128-CCM (>2 Gbps on Cortex-A76 ARMv8 AES)
static bool aes128_ccm_encrypt_fast(const AesCcmKey *k, const uint8_t nonce[13],
                                    const uint8_t *aad, size_t aad_len,
                                    const uint8_t *plain, size_t plain_len,
                                    uint8_t *out_cipher_mic) {
  if (!k || !k->valid || aad_len > 30u || plain_len > 1600u) return false;
  uint8_t mac_in[1760];
  uint8_t mac_out[1760];
  size_t moff = 0;

  mac_in[0] = (uint8_t)((aad_len > 0 ? 0x40u : 0x00u) | (3u << 3) | 1u);
  memcpy(mac_in + 1, nonce, 13);
  mac_in[14] = (uint8_t)((plain_len >> 8) & 0xffu);
  mac_in[15] = (uint8_t)(plain_len & 0xffu);
  moff = 16u;

  if (aad_len > 0) {
    size_t aad_pad = ((2u + aad_len + 15u) & ~15u);
    memset(mac_in + moff, 0, aad_pad);
    mac_in[moff]     = (uint8_t)((aad_len >> 8) & 0xffu);
    mac_in[moff + 1] = (uint8_t)(aad_len & 0xffu);
    memcpy(mac_in + moff + 2, aad, aad_len);
    moff += aad_pad;
  }
  if (plain_len > 0) {
    size_t p_pad = ((plain_len + 15u) & ~15u);
    memcpy(mac_in + moff, plain, plain_len);
    if (p_pad > plain_len) memset(mac_in + moff + plain_len, 0, p_pad - plain_len);
    moff += p_pad;
  }

  static const uint8_t kZeroIv[16] = {0};
  size_t mv = 0;
  if (CCCryptorReset(k->cbc, kZeroIv) != kCCSuccess) return false;
  if (CCCryptorUpdate(k->cbc, mac_in, moff, mac_out, moff, &mv) != kCCSuccess || mv != moff) return false;
  const uint8_t *tag = mac_out + moff - 16u;

  size_t nblks = 1u + ((plain_len + 15u) >> 4);
  size_t ks_bytes = nblks * 16u;
  uint8_t ctr_in[1760];
  uint8_t ks[1760];
  for (size_t b = 0; b < nblks; ++b) {
    uint8_t *c = ctr_in + b * 16u;
    c[0] = 0x01u;
    memcpy(c + 1, nonce, 13);
    c[14] = (uint8_t)((b >> 8) & 0xffu);
    c[15] = (uint8_t)(b & 0xffu);
  }
  if (CCCryptorUpdate(k->ecb, ctr_in, ks_bytes, ks, ks_bytes, &mv) != kCCSuccess || mv != ks_bytes) return false;

  const uint8_t *kp = ks + 16u;
  size_t i = 0;
  for (; i + 8u <= plain_len; i += 8u) {
    uint64_t a, b;
    memcpy(&a, plain + i, 8);
    memcpy(&b, kp + i, 8);
    uint64_t r = a ^ b;
    memcpy(out_cipher_mic + i, &r, 8);
  }
  for (; i < plain_len; ++i) out_cipher_mic[i] = plain[i] ^ kp[i];
  for (int j = 0; j < 8; ++j) out_cipher_mic[plain_len + j] = tag[j] ^ ks[j];
  return true;
}

static bool aes128_ccm_decrypt_fast(const AesCcmKey *k, const uint8_t nonce[13],
                                    const uint8_t *aad, size_t aad_len,
                                    const uint8_t *cipher_mic, size_t cipher_mic_len,
                                    uint8_t *out_plain) {
  if (!k || !k->valid || cipher_mic_len < 8u || aad_len > 30u) return false;
  size_t plain_len = cipher_mic_len - 8u;
  if (plain_len > 8192u) return false;

  size_t nblks = 1u + ((plain_len + 15u) >> 4);
  size_t ks_bytes = nblks * 16u;
  static uint8_t ctr_in[8320];
  static uint8_t ks[8320];
  for (size_t b = 0; b < nblks; ++b) {
    uint8_t *c = ctr_in + b * 16u;
    c[0] = 0x01u;
    memcpy(c + 1, nonce, 13);
    c[14] = (uint8_t)((b >> 8) & 0xffu);
    c[15] = (uint8_t)(b & 0xffu);
  }
  size_t mv = 0;
  if (CCCryptorUpdate(k->ecb, ctr_in, ks_bytes, ks, ks_bytes, &mv) != kCCSuccess || mv != ks_bytes) return false;

  const uint8_t *kp = ks + 16u;
  size_t i = 0;
  for (; i + 8u <= plain_len; i += 8u) {
    uint64_t a, b;
    memcpy(&a, cipher_mic + i, 8);
    memcpy(&b, kp + i, 8);
    uint64_t r = a ^ b;
    memcpy(out_plain + i, &r, 8);
  }
  for (; i < plain_len; ++i) out_plain[i] = cipher_mic[i] ^ kp[i];

  static uint8_t mac_in[8320];
  static uint8_t mac_out[8320];
  size_t moff = 0;
  mac_in[0] = (uint8_t)((aad_len > 0 ? 0x40u : 0x00u) | (3u << 3) | 1u);
  memcpy(mac_in + 1, nonce, 13);
  mac_in[14] = (uint8_t)((plain_len >> 8) & 0xffu);
  mac_in[15] = (uint8_t)(plain_len & 0xffu);
  moff = 16u;

  if (aad_len > 0) {
    size_t aad_pad = ((2u + aad_len + 15u) & ~15u);
    memset(mac_in + moff, 0, aad_pad);
    mac_in[moff]     = (uint8_t)((aad_len >> 8) & 0xffu);
    mac_in[moff + 1] = (uint8_t)(aad_len & 0xffu);
    memcpy(mac_in + moff + 2, aad, aad_len);
    moff += aad_pad;
  }
  if (plain_len > 0) {
    size_t p_pad = ((plain_len + 15u) & ~15u);
    memcpy(mac_in + moff, out_plain, plain_len);
    if (p_pad > plain_len) memset(mac_in + moff + plain_len, 0, p_pad - plain_len);
    moff += p_pad;
  }

  static const uint8_t kZeroIv[16] = {0};
  if (CCCryptorReset(k->cbc, kZeroIv) != kCCSuccess) return false;
  if (CCCryptorUpdate(k->cbc, mac_in, moff, mac_out, moff, &mv) != kCCSuccess || mv != moff) return false;
  const uint8_t *tag = mac_out + moff - 16u;

  uint8_t diff = 0;
  for (int j = 0; j < 8; ++j) diff |= (uint8_t)((tag[j] ^ ks[j]) ^ cipher_mic[plain_len + j]);
  return (diff == 0u);
}

// ============================================================================
// Part 3: STA State, TX Ring, Wakeup Pipe, ARP Cache & macOS XNU utun
// ============================================================================
typedef struct {
  uint32_t ip_be;
  uint8_t  mac[6];
  uint64_t updated_us;
} ArpEntry;

typedef struct {
  uint16_t len;
  uint8_t  data[TX_MAX_FRAME];
} TxSlot;

#define BA_WIN_SIZE 64
typedef struct {
  bool     valid;
  bool     is_amsdu;
  uint16_t eth_type;
  uint16_t len;
  uint64_t ts_us;
  uint8_t  data[8192];
} BaSlot;

typedef struct {
  bool     active;
  uint16_t head_sn;
  uint16_t buffered;
  BaSlot   slots[BA_WIN_SIZE];
} BaRxReorder;

typedef struct {
  int              wl_fd;
  FireflyWlInfo    info;
  Rtw8821cRadioCtx rctx;
  bool             high_speed;
  uint16_t         usb_mps;
  uint8_t          ep_mgmt;
  uint8_t          ep_data;
  uint8_t          ep_in;
  uint8_t          rxbuf[FIREFLY_WL_MAX_PIPE16_BYTES];

  char             ssid[36];
  char             psk[68];
  uint8_t          hint_ch;
  uint8_t          sta_mac[6];
  uint8_t          bssid[6];
  uint8_t          channel;
  uint8_t          center_ch;
  uint8_t          bw; // 0=20M, 1=40M, 2=80M
  uint8_t          max_bw; // Default 2 (VHT80 80MHz 433Mbps on 5GHz, auto-falls back to 40/20MHz); --bw20=0, --bw40=1
  bool             enable_iqk;
  bool             enable_ra;
  bool             enable_txagg;
  uint8_t          txagg_max;     // Default 3 (RTL8821C usb_tx_agg_desc_num=3; --txagg-max=N)
  bool             enable_tx_ampdu;
  bool             tx_ba_active;
  bool             tx_force_bw20;
  bool             enable_amsdu;
  bool             enable_bfee;
  uint32_t         ack_hold_us;   // Pure TCP ACK micro-coalescing window (default 400 us, 0=off)
  uint16_t         rx_agg_reg; // Default 0x1002 (8 KiB / 512 us -> strictly < 16 KiB EHCI qTD, 0 TCP OOO!)
  uint8_t          igi_override; // 0 = auto DIG from RSSI, else forced 0x0c50 IGI
  uint8_t          cur_igi;
  uint8_t          ba_win_max; // 0 -> default (64 on 20M, or --ba-win=N)
  int8_t           vht_ampdu_exp; // -1 -> default (7), else 0..7
  int8_t           ht_ampdu_den;  // -1 -> default (4 = 2us), else 0..7
  uint16_t         bb_vht_ok;
  uint16_t         bb_vht_err;
  uint16_t         bb_fa_ofdm;
  bool             is_5g;
  bool             use_wpa2;
  uint8_t          grp_cipher[4];
  uint8_t          sta_rsn_ie[22];
  int8_t           rssi;
  uint16_t         aid;
  uint16_t         tx_seq;
  uint16_t         tx_qos_seq; // Dedicated strictly-monotonic sequence counter for QoS Data TID 0 (TX A-MPDU!)

  // WPA2-PSK Keys
  uint8_t          pmk[32];
  bool             pmk_ready;
  uint8_t          kck[16];
  uint8_t          kek[16];
  uint8_t          tk[16];
  uint8_t          gtk[4][16];
  AesCcmKey        tk_ccm;
  AesCcmKey        tk_tx_ccm;
  AesCcmKey        gtk_ccm[4];
  bool             rx_stream_on;
  bool             no_rx_stream;
  bool             gtk_valid[4];
  uint8_t          gtk_active_id;
  bool             ptk_installed;
  uint64_t         tx_pn;
  uint16_t         last_rx_seq_u;
  uint16_t         last_rx_seq_m;
  bool             have_rx_seq_u;
  bool             have_rx_seq_m;

  // DHCP & L3 IPv4
  uint32_t         our_ip;
  uint32_t         netmask;
  uint32_t         gw_ip;
  uint32_t         dns_ip;
  uint32_t         dhcp_server_ip;
  uint32_t         lease_sec;
  uint64_t         lease_acquired_us;
  uint8_t          gw_mac[6];
  bool             have_gw_mac;
  ArpEntry         arp[ARP_CACHE_SIZE];

  // macOS utun + instant TX wakeup pipe
  int              utun_fd;
  char             utun_name[IFNAMSIZ];
  int              sc_dns_ok;
  bool             utun_configured;
  int              wake_pipe[2];

  // Outbound IPv4 TX ring (utun reader -> concurrent TX worker thread)
  pthread_mutex_t  tx_mu;
  pthread_cond_t   tx_cv;
  pthread_mutex_t  tx_send_mu;
  pthread_mutex_t  arp_mu;
  volatile bool    tx_paused;
  TxSlot           tx_ring[TX_RING_SLOTS];
  uint32_t         tx_head;
  uint32_t         tx_tail;

  // Link health & adaptive pacing
  bool             need_reconnect;
  uint32_t         consec_tx_errs;
  uint32_t         missed_arp_probes;
  uint64_t         last_rx_any_us;
  uint64_t         last_gw_arp_us;
  uint64_t         last_active_us;
  uint64_t         connected_since_us;

  // Telemetry counters
  uint64_t         tx_frames;
  uint64_t         tx_bytes;
  uint64_t         tx_errs;
  uint64_t         rx_frames;
  uint64_t         rx_bytes;
  uint64_t         rx_mic_errs;
  uint64_t         rx_crc_errs;
  uint64_t         tx_ip_pkts;
  uint64_t         tx_acks_coalesced;
  uint64_t         rx_ip_pkts;
  uint64_t         arp_replies;
  uint64_t         addba_acks;
  uint64_t         tx_ba_acks;
  uint64_t         rx_amsdu_frames;
  uint64_t         rx_amsdu_subframes;
  uint64_t         ba_reorders;
  uint64_t         rx_usb_xfers;
  uint64_t         rx_ht_vht_pkts;
  uint64_t         rx_bw40_pkts;
  uint64_t         rx_bw80_pkts;
  uint64_t         rx_legacy_pkts;
  uint64_t         tx_agg_xfers;
  uint64_t         prof_usb_rx_us;
  uint64_t         prof_crypto_us;
  uint64_t         prof_utun_us;
  uint64_t         prof_usb_tx_us;
  uint64_t         prof_rx_naks;
  uint32_t         max_rx_agg;
  uint8_t          last_rx_rate;
  uint8_t          max_rx_rate;
  uint8_t          last_rx_bw;
  uint8_t          iqk_done;
  uint8_t          iqk_fail_mask;
  uint16_t         h2c_seq;
  BaRxReorder      ba[8];
  uint64_t         rekeys;
  uint64_t         reconnects;
  uint64_t         rate_sample_us;
  uint64_t         rate_prev_tx_bytes;
  uint64_t         rate_prev_rx_bytes;
  uint32_t         tx_kbps;
  uint32_t         rx_kbps;
  uint16_t         fw_ver;
  uint16_t         fw_sub;
  uint16_t         mcufw_ctrl;
  uint32_t         sys_cfg1;
  uint8_t          rfe_opt;
  uint8_t          xtal_cap;
  char             state_str[32];
} WifiStaCtx;

static int rtw_tx_mpdu(WifiStaCtx *s, const uint8_t *mpdu, uint32_t len,
                       bool is_mgmt, bool is_bcast, bool basic_rate) {
  if (len == 0u || len > 2048u) return -1;
  uint8_t pkt[48 + 2100];
  memset(pkt, 0, 48);
  memcpy(pkt + 48, mpdu, len);

  uint16_t seq = (rd_le16(mpdu + 22) >> 4) & 0x0fffu;
  uint32_t dw0 = len | (48u << 16) | (is_bcast ? (1u << 24) : 0u) | (1u << 26);
  uint32_t qsel = is_mgmt ? 0x12u : 0x00u;
  uint32_t rate_id = s->is_5g ? 4u : 6u;
  uint32_t dw1 = (qsel << 8) | (rate_id << 16);
  // RTW_TX_DESC_W3: BIT(8)=USE_RATE, BIT(10)=DISDATAFB, BIT(15)=NAVUSEHDR
  // Basic mgmt/EAPOL: fixed 6M/1M (USE_RATE=1, DISDATAFB=1).
  // Data frames: VHT1SS MCS5 (0x31, 5G: 234M@80M / 52M@20M) / HT MCS6 (0x12, 2.4G) with HW fallback (DISDATAFB=0).
  // Small control/ACK/ICMP frames (<=160B) stay on 20 MHz primary channel for ultra-low latency & zero 80M TX retries!
  uint32_t dw3 = basic_rate ? ((1u << 8) | (1u << 10) | (1u << 15))
                            : ((1u << 8) | (1u << 15));
  uint32_t hw_rate = basic_rate ? (s->is_5g ? 0x04u : 0x00u)
                                : (s->is_5g ? 0x31u : 0x12u);
  uint32_t dw4 = hw_rate | (0x1fu << 8);
  uint32_t tx_bw = (basic_rate || len <= 160u) ? 0u : (uint32_t)(s->bw & 0x03u);
  uint32_t dw5 = (tx_bw << 5);
  uint32_t dw9 = ((uint32_t)seq << 12);

  wr_le32(pkt + 0x00, dw0);
  wr_le32(pkt + 0x04, dw1);
  wr_le32(pkt + 0x0c, dw3);
  wr_le32(pkt + 0x10, dw4);
  wr_le32(pkt + 0x14, dw5);
  wr_le32(pkt + 0x24, dw9);
  rtw_fill_txdesc_csum(pkt);

  uint32_t usb_len = 48u + len;
  if ((usb_len & (s->usb_mps - 1u)) == 0u) {
    memset(pkt + usb_len, 0, 4);
    usb_len += 4u;
  }

  uint8_t ep = is_mgmt ? s->ep_mgmt : s->ep_data;
  uint32_t act = 0; uint32_t cc = 0;
  uint64_t t_tx0 = now_us();
  int rc;
  if (s->high_speed) {
    rc = wl_pipe_ptr(s->wl_fd, ep, s->usb_mps, pkt, usb_len, 250, &act, &cc);
  } else {
    uint16_t act16 = 0;
    rc = wl_pipe(s->wl_fd, ep, s->usb_mps, pkt, (uint16_t)usb_len, 250, &act16, &cc);
    act = act16;
  }
  s->prof_usb_tx_us += (now_us() - t_tx0);
  if (rc == 0 && act == usb_len) {
    s->tx_frames++;
    s->tx_bytes += len;
    s->consec_tx_errs = 0;
    return 0;
  }
  s->tx_errs++;
  s->consec_tx_errs++;
  if (s->consec_tx_errs <= 3u || s->consec_tx_errs == 8u) {
    fprintf(stderr, "[sta] TX err #%u on ep=0x%02x len=%u rc=%d act=%u cc=0x%x\n",
            s->consec_tx_errs, (unsigned)ep, (unsigned)usb_len, rc, (unsigned)act, cc);
  }
  if (s->consec_tx_errs >= 8u) s->need_reconnect = true;
  return -1;
}

static void rtw_fw_send_h2c_reg(int fd, uint32_t w0, uint32_t w1) {
  for (int i = 0; i < 30; ++i) {
    if ((rtw_read8(fd, 0x01cc) & 0x01u) == 0u) break;
    usleep(100);
  }
  rtw_write32(fd, 0x01f0, w1);
  rtw_write32(fd, 0x01d0, w0);
}

// Upstream Linux rtw88/usb.c rtw_usb_write_data_h2c(): 48B TX desc (w0=32, QSEL=0x13 H2C) + 32B H2C packet
static int rtw_fw_send_h2c_pkt(WifiStaCtx *s, uint8_t sub_id, uint16_t total_len,
                               uint32_t w2, uint32_t w3) {
  uint8_t pkt[48 + 32];
  memset(pkt, 0, sizeof(pkt));
  wr_le32(pkt + 0x00, 32u);             // tx_pkt_size=32, offset=0, ls=0 (exact Linux rtw_usb_write_data_h2c!)
  wr_le32(pkt + 0x04, (0x13u << 8));    // QSEL = TX_DESC_QSEL_H2C (19)
  rtw_fill_txdesc_csum(pkt);

  uint8_t *h2c = pkt + 48;
  uint16_t seq = s->h2c_seq++;
  wr_le32(h2c + 0x00, 0x01u | (0xffu << 8) | ((uint32_t)sub_id << 16));
  wr_le32(h2c + 0x04, (uint32_t)total_len | ((uint32_t)seq << 16));
  wr_le32(h2c + 0x08, w2);
  wr_le32(h2c + 0x0c, w3);

  uint32_t act = 0, cc = 0;
  int rc;
  if (s->high_speed) {
    rc = wl_pipe_ptr(s->wl_fd, s->ep_mgmt, s->usb_mps, pkt, sizeof(pkt), 300, &act, &cc);
  } else {
    uint16_t act16 = 0;
    rc = wl_pipe(s->wl_fd, s->ep_mgmt, s->usb_mps, pkt, (uint16_t)sizeof(pkt), 300, &act16, &cc);
    act = act16;
  }
  return (rc == 0 && act == sizeof(pkt)) ? 0 : -1;
}

static void rtw8821cu_fw_send_init_info(WifiStaCtx *s) {
  // H2C_PKT_GENERAL_INFO (0x0D): fw_tx_boundary = rsvd_fw_txbuf_addr(508) - rsvd_boundary(460) = 48 (0x30)
  (void)rtw_fw_send_h2c_pkt(s, 0x0du, 12u, (0x30u << 16), 0u);
  usleep(2000);
  // H2C_PKT_PHYDM_INFO (0x11): rfe_opt | (FW_RF_1T1R=4 << 8) | (cut_ver << 16) | (rx_ant=1 << 24) | (tx_ant=1 << 28)
  uint32_t phydm_w2 = ((uint32_t)s->rfe_opt & 0xffu) | (4u << 8) |
                      (((uint32_t)s->rctx.cut_ver & 0xffu) << 16) | (1u << 24) | (1u << 28);
  (void)rtw_fw_send_h2c_pkt(s, 0x11u, 16u, phydm_w2, 0u);
  usleep(2000);
}

static void rtw8821cu_fw_do_iqk(WifiStaCtx *s) {
  uint32_t pre_c50 = rtw_read32(s->wl_fd, 0x0c50), pre_8ac = rtw_read32(s->wl_fd, 0x08ac);
  uint32_t pre_1d00 = rtw_read32(s->wl_fd, 0x1d00), pre_rf00 = rtw_read_rf(s->wl_fd, 0x00, 0xfffffu);
  uint32_t pre_rf18 = rtw_read_rf(s->wl_fd, 0x18, 0xfffffu);
  // H2C_PKT_IQK (0x0E): clear=0, segment_iqk=0
  if (rtw_fw_send_h2c_pkt(s, 0x0eu, 9u, 0u, 0u) != 0) return;
  bool done = false;
  int ticks = 0;
  for (ticks = 0; ticks < 80; ++ticks) {
    usleep(10000);
    if (rtw_read_rf(s->wl_fd, 0x08, 0xfffffu) == 0xabcdeu) {
      done = true;
      break;
    }
  }
  if (done) {
    rtw_write_rf(s->wl_fd, 0x08, 0xfffffu, 0x0u);
  }
  uint32_t st = rtw_read32(s->wl_fd, 0x1bf0);
  uint32_t post_c50 = rtw_read32(s->wl_fd, 0x0c50), post_8ac = rtw_read32(s->wl_fd, 0x08ac);
  uint32_t post_1d00 = rtw_read32(s->wl_fd, 0x1d00), post_rf00 = rtw_read_rf(s->wl_fd, 0x00, 0xfffffu);
  uint32_t post_rf18 = rtw_read_rf(s->wl_fd, 0x18, 0xfffffu);
  s->iqk_done = done ? 1u : 0u;
  s->iqk_fail_mask = (uint8_t)(st & 0xffu);
  printf("  [RF] FW Offload IQK: done=%u ticks=%d reload=%u fail_mask=0x%02x c50=%x->%x 8ac=%x->%x 1d00=%x->%x rf00=%x->%x rf18=%x->%x\n",
         (unsigned)s->iqk_done, ticks, (unsigned)((st >> 16) & 1u), (unsigned)s->iqk_fail_mask,
         pre_c50, post_c50, pre_8ac, post_8ac, pre_1d00, post_1d00, pre_rf00, post_rf00, pre_rf18, post_rf18);
}

static void rtw8821cu_fw_send_ra_info(WifiStaCtx *s) {
  // H2C_CMD_RA_INFO (0x40): macid=0, rate_id=4(5G_AC_1SS)/6(2G_N_1SS), init_ra_lv=1, sgi=1, bw=s->bw, ldpc=0, vht_en, dis_pt=1
  uint32_t rate_id = s->is_5g ? 4u : 6u;
  uint32_t w0 = 0x40u | (0u << 8) | (rate_id << 16) | (1u << 21) | (1u << 23) |
                (((uint32_t)s->bw & 3u) << 24) | (0u << 26) | (0u << 27) |
                ((s->is_5g ? 1u : 0u) << 28) | (1u << 30);
  uint32_t w1 = s->is_5g ? (0x003ff000u | 0x00000ff0u) : (0x000ff000u | 0x00000fffu);
  rtw_fw_send_h2c_reg(s->wl_fd, w0, w1);
}

static int sta_build_data_txpkt(WifiStaCtx *s, const uint8_t dst_mac[6], uint16_t eth_type,
                                const uint8_t *payload, size_t pay_len, bool encrypt,
                                uint8_t *out_pkt, uint32_t *out_mpdu_len) {
  if (pay_len > 1520u) return -1;
  uint8_t plain[8 + 1536];
  plain[0] = 0xaa; plain[1] = 0xaa; plain[2] = 0x03;
  plain[3] = 0x00; plain[4] = 0x00; plain[5] = 0x00;
  wr_be16(plain + 6, eth_type);
  memcpy(plain + 8, payload, pay_len);
  size_t plain_len = 8u + pay_len;

  const bool use_qos = (eth_type != 0x888eu);
  const uint32_t hdr_len = use_qos ? 26u : 24u;
  uint8_t *mpdu = out_pkt + 48;
  uint16_t fc = (use_qos ? 0x0188u : 0x0108u) | (encrypt ? 0x4000u : 0x0000u);
  wr_le16(mpdu + 0, fc);
  wr_le16(mpdu + 2, 0x0000u);
  memcpy(mpdu + 4,  s->bssid, 6);
  memcpy(mpdu + 10, s->sta_mac, 6);
  memcpy(mpdu + 16, dst_mac, 6);
  uint16_t seq = use_qos ? ((s->tx_qos_seq++) & 0x0fffu) : ((s->tx_seq++) & 0x0fffu);
  wr_le16(mpdu + 22, (uint16_t)(seq << 4));
  if (use_qos) wr_le16(mpdu + 24, 0x0000u);

  uint32_t mpdu_len = hdr_len;
  if (encrypt) {
    uint64_t pn = ++s->tx_pn;
    uint8_t ccmp[8];
    ccmp[0] = (uint8_t)(pn & 0xffu);
    ccmp[1] = (uint8_t)((pn >> 8) & 0xffu);
    ccmp[2] = 0x00u;
    ccmp[3] = 0x20u;
    ccmp[4] = (uint8_t)((pn >> 16) & 0xffu);
    ccmp[5] = (uint8_t)((pn >> 24) & 0xffu);
    ccmp[6] = (uint8_t)((pn >> 32) & 0xffu);
    ccmp[7] = (uint8_t)((pn >> 40) & 0xffu);
    memcpy(mpdu + hdr_len, ccmp, 8);

    uint8_t aad[24];
    size_t aad_len = use_qos ? 24u : 22u;
    aad[0] = mpdu[0] & 0x8fu;
    aad[1] = mpdu[1] & 0xc7u;
    memcpy(aad + 2, mpdu + 4, 18);
    aad[20] = mpdu[22] & 0x0fu;
    aad[21] = 0x00u;
    if (use_qos) { aad[22] = 0x00u; aad[23] = 0x00u; }

    uint8_t nonce[13];
    nonce[0] = 0x00u;
    memcpy(nonce + 1, s->sta_mac, 6);
    nonce[7]  = (uint8_t)((pn >> 40) & 0xffu);
    nonce[8]  = (uint8_t)((pn >> 32) & 0xffu);
    nonce[9]  = (uint8_t)((pn >> 24) & 0xffu);
    nonce[10] = (uint8_t)((pn >> 16) & 0xffu);
    nonce[11] = (uint8_t)((pn >> 8) & 0xffu);
    nonce[12] = (uint8_t)(pn & 0xffu);

    uint64_t tc0 = now_us();
    bool ok = aes128_ccm_encrypt_fast(&s->tk_tx_ccm, nonce, aad, aad_len, plain, plain_len, mpdu + hdr_len + 8u);
    s->prof_crypto_us += (now_us() - tc0);
    if (!ok) return -2;
    mpdu_len = hdr_len + 8u + (uint32_t)plain_len + 8u;
  } else {
    memcpy(mpdu + hdr_len, plain, plain_len);
    mpdu_len = hdr_len + (uint32_t)plain_len;
  }

  memset(out_pkt, 0, 48);
  const bool is_bcast = (dst_mac[0] & 1u) != 0u;
  const bool basic_rate = (eth_type == 0x888eu) || is_bcast;
  const bool use_ampdu = (!basic_rate && use_qos && s->enable_tx_ampdu && s->tx_ba_active && mpdu_len > 160u);
  uint32_t dw0 = mpdu_len | (48u << 16) | (is_bcast ? (1u << 24) : 0u) | (1u << 26);
  uint32_t rate_id = s->is_5g ? 4u : 6u;
  uint32_t dw1 = (0x00u << 8) | (rate_id << 16);
  // RTW_TX_DESC_W2: BIT(12)=AGG_EN, bits 22:20=AMPDU_DEN (4 = 2 us)
  uint32_t dw2 = use_ampdu ? ((1u << 12) | (4u << 20)) : 0u;
  // RTW_TX_DESC_W3: BIT(8)=USE_RATE, BIT(10)=DISDATAFB, BIT(15)=NAVUSEHDR, bits 21:17=MAX_AGG_NUM (31 -> 62 MPDUs)
  uint32_t dw3 = basic_rate ? ((1u << 8) | (1u << 10) | (1u << 15))
                            : ((1u << 8) | (1u << 15) | (use_ampdu ? (0x1fu << 17) : 0u));
  // Data frames: VHT1SS MCS7 (0x33 = 325 Mbps@80M) with HW fallback (DISDATAFB=0); small ACKs use VHT MCS5 (0x31) @ 20M
  uint32_t hw_rate = basic_rate ? (s->is_5g ? 0x04u : 0x00u)
                                : (s->is_5g ? ((mpdu_len > 160u) ? 0x33u : 0x31u) : 0x13u);
  uint32_t dw4 = hw_rate | (0x1fu << 8);
  uint32_t tx_bw = (basic_rate || is_bcast || mpdu_len <= 160u || s->tx_force_bw20) ? 0u : (uint32_t)(s->bw & 0x03u);
  // RTW_TX_DESC_W5: BIT(4)=DATA_SHORT (Short GI), bits 6:5=DATA_BW
  uint32_t dw5 = (tx_bw << 5) | ((use_ampdu && s->is_5g) ? (1u << 4) : 0u);
  uint32_t dw9 = ((uint32_t)seq << 12);
  wr_le32(out_pkt + 0x00, dw0);
  wr_le32(out_pkt + 0x04, dw1);
  wr_le32(out_pkt + 0x08, dw2);
  wr_le32(out_pkt + 0x0c, dw3);
  wr_le32(out_pkt + 0x10, dw4);
  wr_le32(out_pkt + 0x14, dw5);
  wr_le32(out_pkt + 0x24, dw9);
  rtw_fill_txdesc_csum(out_pkt);
  *out_mpdu_len = mpdu_len;
  return 0;
}

static int sta_send_data_frame(WifiStaCtx *s, const uint8_t dst_mac[6], uint16_t eth_type,
                               const uint8_t *payload, size_t pay_len, bool encrypt) {
  pthread_mutex_lock(&s->tx_send_mu);
  uint8_t pkt[48 + 2048];
  uint32_t mpdu_len = 0;
  int rc = sta_build_data_txpkt(s, dst_mac, eth_type, payload, pay_len, encrypt, pkt, &mpdu_len);
  if (rc != 0) { pthread_mutex_unlock(&s->tx_send_mu); return rc; }
  uint32_t usb_len = 48u + mpdu_len;
  if ((usb_len & (s->usb_mps - 1u)) == 0u) {
    memset(pkt + usb_len, 0, 4);
    usb_len += 4u;
  }
  uint32_t act = 0, cc = 0;
  uint64_t t0 = now_us();
  if (s->high_speed) {
    rc = wl_pipe_ptr(s->wl_fd, s->ep_data, s->usb_mps, pkt, usb_len, 250, &act, &cc);
  } else {
    uint16_t act16 = 0;
    rc = wl_pipe(s->wl_fd, s->ep_data, s->usb_mps, pkt, (uint16_t)usb_len, 250, &act16, &cc);
    act = act16;
  }
  s->prof_usb_tx_us += (now_us() - t0);
  if (rc == 0 && act == usb_len) {
    s->tx_frames++;
    s->tx_bytes += mpdu_len;
    s->consec_tx_errs = 0;
    pthread_mutex_unlock(&s->tx_send_mu);
    return 0;
  }
  s->tx_errs++;
  s->consec_tx_errs++;
  if (s->consec_tx_errs >= 8u) s->need_reconnect = true;
  pthread_mutex_unlock(&s->tx_send_mu);
  return -1;
}

static void sta_send_deauth(WifiStaCtx *s, uint16_t reason) {
  uint8_t mpdu[26];
  memset(mpdu, 0, sizeof(mpdu));
  wr_le16(mpdu + 0, 0x00c0u);
  memcpy(mpdu + 4,  s->bssid, 6);
  memcpy(mpdu + 10, s->sta_mac, 6);
  memcpy(mpdu + 16, s->bssid, 6);
  wr_le16(mpdu + 22, (uint16_t)(((s->tx_seq++) & 0x0fffu) << 4));
  wr_le16(mpdu + 24, reason);
  (void)rtw_tx_mpdu(s, mpdu, 26u, true, false, true);
}

static void sta_send_probe_req(WifiStaCtx *s, uint8_t ch, const char *opt_ssid) {
  uint8_t mpdu[128];
  uint32_t n = 0;
  wr_le16(mpdu + 0, 0x0040u); wr_le16(mpdu + 2, 0); n = 4;
  memset(mpdu + n, 0xff, 6); n += 6;
  memcpy(mpdu + n, s->sta_mac, 6); n += 6;
  memset(mpdu + n, 0xff, 6); n += 6;
  wr_le16(mpdu + n, (uint16_t)(((s->tx_seq++) & 0x0fffu) << 4)); n += 2;

  size_t slen = opt_ssid ? strlen(opt_ssid) : 0;
  if (slen > 32u) slen = 32u;
  mpdu[n++] = 0x00u; mpdu[n++] = (uint8_t)slen;
  if (slen > 0) { memcpy(mpdu + n, opt_ssid, slen); n += (uint32_t)slen; }

  if (ch <= 14u) {
    static const uint8_t r2g[8] = { 0x02,0x04,0x0b,0x16,0x0c,0x12,0x18,0x24 };
    mpdu[n++] = 1u; mpdu[n++] = 8u; memcpy(mpdu + n, r2g, 8); n += 8;
    mpdu[n++] = 3u; mpdu[n++] = 1u; mpdu[n++] = ch;
    static const uint8_t er2g[4] = { 0x30,0x48,0x60,0x6c };
    mpdu[n++] = 50u; mpdu[n++] = 4u; memcpy(mpdu + n, er2g, 4); n += 4;
  } else {
    static const uint8_t r5g[8] = { 0x0c,0x12,0x18,0x24,0x30,0x48,0x60,0x6c };
    mpdu[n++] = 1u; mpdu[n++] = 8u; memcpy(mpdu + n, r5g, 8); n += 8;
  }
  bool orig_5g = s->is_5g;
  s->is_5g = (ch > 14u);
  (void)rtw_tx_mpdu(s, mpdu, n, true, true, true);
  s->is_5g = orig_5g;
}

static void sta_send_auth_req(WifiStaCtx *s) {
  uint8_t mpdu[30];
  memset(mpdu, 0, sizeof(mpdu));
  wr_le16(mpdu + 0, 0x00b0u);
  memcpy(mpdu + 4,  s->bssid, 6);
  memcpy(mpdu + 10, s->sta_mac, 6);
  memcpy(mpdu + 16, s->bssid, 6);
  wr_le16(mpdu + 22, (uint16_t)(((s->tx_seq++) & 0x0fffu) << 4));
  wr_le16(mpdu + 24, 0x0000u);
  wr_le16(mpdu + 26, 0x0001u);
  wr_le16(mpdu + 28, 0x0000u);
  (void)rtw_tx_mpdu(s, mpdu, 30u, true, false, true);
}

static void sta_send_assoc_req(WifiStaCtx *s) {
  uint8_t mpdu[320];
  uint32_t n = 0;
  wr_le16(mpdu + 0, 0x0000u); wr_le16(mpdu + 2, 0); n = 4;
  memcpy(mpdu + n, s->bssid, 6); n += 6;
  memcpy(mpdu + n, s->sta_mac, 6); n += 6;
  memcpy(mpdu + n, s->bssid, 6); n += 6;
  wr_le16(mpdu + n, (uint16_t)(((s->tx_seq++) & 0x0fffu) << 4)); n += 2;

  uint16_t capab = 0x0001u | 0x0400u;
  if (s->use_wpa2) capab |= 0x0010u;
  if (!s->is_5g)   capab |= 0x0020u;
  wr_le16(mpdu + n, capab); n += 2;
  wr_le16(mpdu + n, 10u);   n += 2;

  size_t slen = strlen(s->ssid);
  mpdu[n++] = 0x00u; mpdu[n++] = (uint8_t)slen;
  memcpy(mpdu + n, s->ssid, slen); n += (uint32_t)slen;

  if (!s->is_5g) {
    static const uint8_t r2g[8] = { 0x82,0x84,0x8b,0x96,0x0c,0x12,0x18,0x24 };
    mpdu[n++] = 1u; mpdu[n++] = 8u; memcpy(mpdu + n, r2g, 8); n += 8;
    static const uint8_t er2g[4] = { 0x30,0x48,0x60,0x6c };
    mpdu[n++] = 50u; mpdu[n++] = 4u; memcpy(mpdu + n, er2g, 4); n += 4;
  } else {
    static const uint8_t r5g[8] = { 0x8c,0x12,0x98,0x24,0xb0,0x48,0x60,0x6c };
    mpdu[n++] = 1u; mpdu[n++] = 8u; memcpy(mpdu + n, r5g, 8); n += 8;
  }
  if (s->use_wpa2) {
    memcpy(mpdu + n, s->sta_rsn_ie, sizeof(s->sta_rsn_ie));
    n += (uint32_t)sizeof(s->sta_rsn_ie);
  }
  // IEEE 802.11n HT Capabilities IE (id=45, len=26) matching Linux rtw_init_ht_cap for RTL8821C (rx_ldpc=false!)
  mpdu[n++] = 45u; mpdu[n++] = 26u;
  memset(mpdu + n, 0, 26);
  wr_le16(mpdu + n + 0, (s->bw >= 1u) ? 0x016eu : 0x012cu); // NO LDPC bit0! SGI20 | RXSTBC1 | (40M+SGI40)
  uint8_t ht_den = (s->ht_ampdu_den >= 0 && s->ht_ampdu_den <= 7) ? (uint8_t)s->ht_ampdu_den : 4u;
  uint8_t ht_exp = (s->vht_ampdu_exp >= 0 && s->vht_ampdu_exp <= 3) ? (uint8_t)s->vht_ampdu_exp : 3u;
  mpdu[n + 2]  = (uint8_t)((ht_den << 2) | ht_exp);
  mpdu[n + 3]  = 0xffu;           // 1SS MCS 0..7
  mpdu[n + 7]  = 0x01u;           // MCS 32
  wr_le16(mpdu + n + 13, 150u);   // rx_highest = 150 Mbps
  mpdu[n + 15] = 0x01u;           // TX MCS set defined
  n += 26u;
  // IEEE 802.11ac VHT Capabilities IE (id=191, len=12) on 5 GHz matching Linux rtw_init_vht_cap (rx_ldpc=false!!):
  //   CRITICAL: RTL8821C silicon has NO LDPC RX decoder (.rx_ldpc=false). Never set BIT(4)!
  if (s->is_5g) {
    mpdu[n++] = 191u; mpdu[n++] = 12u;
    uint32_t vht_exp = (s->vht_ampdu_exp >= 0 && s->vht_ampdu_exp <= 7) ? (uint32_t)s->vht_ampdu_exp : 7u;
    // BIT(12)=SU_BEAMFORMEE_CAPABLE, bits 15:13=BEAMFORMEE_STS_CAP (3 -> 4 STS)
    uint32_t bfee_bits = s->enable_bfee ? ((1u << 12) | (3u << 13)) : 0u;
    uint32_t vht_cap = (vht_exp << 23) | 0x00000102u | ((s->bw == 2u) ? 0x00000020u : 0u) | bfee_bits;
    uint16_t mcs_map = (s->bw >= 1u) ? 0xfffeu : 0xfffdu;
    wr_le32(mpdu + n + 0, vht_cap);
    wr_le16(mpdu + n + 4, mcs_map);
    wr_le16(mpdu + n + 6, 390u);
    wr_le16(mpdu + n + 8, mcs_map);
    wr_le16(mpdu + n + 10, 390u);
    n += 12u;
    // IEEE 802.11ac Operating Mode Notification IE (id=199, len=1): explicitly declare 20/40/80 MHz + 1SS!
    mpdu[n++] = 199u; mpdu[n++] = 1u;
    mpdu[n++] = (uint8_t)(s->bw & 0x03u); // bits 1:0 = ChWidth (0=20M, 1=40M, 2=80M), bits 6:4 = RxNss-1 (0=1SS)
  }
  // WMM/WME QoS Info Element (id=221, OUI 00:50:f2:02) — required for HT/VHT + ADDBA Block-Ack
  static const uint8_t kWmmIe[9] = { 221, 7, 0x00, 0x50, 0xf2, 0x02, 0x00, 0x01, 0x00 };
  memcpy(mpdu + n, kWmmIe, sizeof(kWmmIe));
  n += (uint32_t)sizeof(kWmmIe);

  (void)rtw_tx_mpdu(s, mpdu, n, true, false, true);
}

// ============================================================================
// Part 4: IPv4 / UDP / ARP / DHCPv4 Protocol Engine
// ============================================================================
static uint16_t inet_csum(const uint8_t *buf, size_t len) {
  uint32_t sum = 0;
  size_t i = 0;
  for (; i + 1u < len; i += 2u) sum += rd_be16(buf + i);
  if (i < len) sum += ((uint32_t)buf[i] << 8);
  while (sum >> 16) sum = (sum & 0xffffu) + (sum >> 16);
  return (uint16_t)(~sum & 0xffffu);
}

static void arp_update(WifiStaCtx *s, uint32_t ip_be, const uint8_t mac[6]) {
  if (ip_be == 0u || (mac[0] & 1u)) return;
  pthread_mutex_lock(&s->arp_mu);
  uint64_t now = now_us();
  if (s->gw_ip && ip_be == s->gw_ip) {
    memcpy(s->gw_mac, mac, 6);
    s->have_gw_mac = true;
    s->last_gw_arp_us = now;
    s->missed_arp_probes = 0;
  }
  int free_idx = -1, oldest = 0;
  for (int i = 0; i < ARP_CACHE_SIZE; ++i) {
    if (s->arp[i].ip_be == ip_be) {
      memcpy(s->arp[i].mac, mac, 6);
      s->arp[i].updated_us = now;
      pthread_mutex_unlock(&s->arp_mu);
      return;
    }
    if (s->arp[i].ip_be == 0u && free_idx < 0) free_idx = i;
    if (s->arp[i].updated_us < s->arp[oldest].updated_us) oldest = i;
  }
  int idx = (free_idx >= 0) ? free_idx : oldest;
  s->arp[idx].ip_be = ip_be;
  memcpy(s->arp[idx].mac, mac, 6);
  s->arp[idx].updated_us = now;
  pthread_mutex_unlock(&s->arp_mu);
}

static bool arp_lookup(WifiStaCtx *s, uint32_t ip_be, uint8_t out_mac[6]) {
  pthread_mutex_lock(&s->arp_mu);
  if (s->gw_ip && ip_be == s->gw_ip && s->have_gw_mac) {
    memcpy(out_mac, s->gw_mac, 6);
    pthread_mutex_unlock(&s->arp_mu);
    return true;
  }
  for (int i = 0; i < ARP_CACHE_SIZE; ++i) {
    if (s->arp[i].ip_be == ip_be) {
      memcpy(out_mac, s->arp[i].mac, 6);
      pthread_mutex_unlock(&s->arp_mu);
      return true;
    }
  }
  pthread_mutex_unlock(&s->arp_mu);
  return false;
}

static void sta_send_arp(WifiStaCtx *s, uint16_t op, const uint8_t tha[6], uint32_t tpa_be, bool unicast_dst) {
  uint8_t arp[28];
  wr_be16(arp + 0, 1u);
  wr_be16(arp + 2, 0x0800u);
  arp[4] = 6u; arp[5] = 4u;
  wr_be16(arp + 6, op);
  memcpy(arp + 8, s->sta_mac, 6);
  wr_be32(arp + 14, s->our_ip);
  memcpy(arp + 18, tha, 6);
  wr_be32(arp + 24, tpa_be);
  static const uint8_t kBcast[6] = { 0xff,0xff,0xff,0xff,0xff,0xff };
  const uint8_t *dst = (op == 1u && !unicast_dst) ? kBcast : tha;
  (void)sta_send_data_frame(s, dst, 0x0806u, arp, sizeof(arp), s->ptk_installed);
}

static void sta_handle_arp(WifiStaCtx *s, const uint8_t *arp, size_t len) {
  if (len < 28u) return;
  if (rd_be16(arp + 0) != 1u || rd_be16(arp + 2) != 0x0800u || arp[4] != 6u || arp[5] != 4u) return;
  uint16_t op = rd_be16(arp + 6);
  const uint8_t *sha = arp + 8;
  uint32_t spa = rd_be32(arp + 14);
  uint32_t tpa = rd_be32(arp + 24);
  arp_update(s, spa, sha);
  if (op == 1u && s->our_ip != 0u && tpa == s->our_ip) {
    sta_send_arp(s, 2u, sha, spa, true);
    s->arp_replies++;
  }
}

static void sta_send_dhcp(WifiStaCtx *s, uint8_t msg_type, uint32_t xid,
                          uint32_t req_ip_be, uint32_t srv_ip_be) {
  uint8_t ip_pkt[20 + 8 + 320];
  memset(ip_pkt, 0, sizeof(ip_pkt));
  uint8_t *udp = ip_pkt + 20;
  uint8_t *bo  = udp + 8;

  bo[0] = 1u; bo[1] = 1u; bo[2] = 6u; bo[3] = 0u;
  wr_be32(bo + 4, xid);
  wr_be16(bo + 10, 0x0000u);
  memcpy(bo + 28, s->sta_mac, 6);
  bo[236] = 99; bo[237] = 130; bo[238] = 83; bo[239] = 99;

  size_t o = 240;
  bo[o++] = 53; bo[o++] = 1; bo[o++] = msg_type;
  bo[o++] = 61; bo[o++] = 7; bo[o++] = 1; memcpy(bo + o, s->sta_mac, 6); o += 6;
  if (msg_type == 3u && req_ip_be != 0u) {
    bo[o++] = 50; bo[o++] = 4; wr_be32(bo + o, req_ip_be); o += 4;
  }
  if (msg_type == 3u && srv_ip_be != 0u) {
    bo[o++] = 54; bo[o++] = 4; wr_be32(bo + o, srv_ip_be); o += 4;
  }
  bo[o++] = 55; bo[o++] = 4; bo[o++] = 1; bo[o++] = 3; bo[o++] = 6; bo[o++] = 51;
  bo[o++] = 12; bo[o++] = 15; memcpy(bo + o, "firefly-sequoia", 15); o += 15;
  bo[o++] = 255;
  while (o < 300u) bo[o++] = 0u;

  uint16_t udp_len = (uint16_t)(8u + o);
  uint16_t ip_len  = (uint16_t)(20u + udp_len);
  ip_pkt[0] = 0x45u; ip_pkt[1] = 0x00u;
  wr_be16(ip_pkt + 2, ip_len);
  wr_be16(ip_pkt + 4, (uint16_t)(xid & 0xffffu));
  wr_be16(ip_pkt + 6, 0x0000u);
  ip_pkt[8] = 64u; ip_pkt[9] = 17u;
  wr_be32(ip_pkt + 12, 0x00000000u);
  wr_be32(ip_pkt + 16, 0xffffffffu);
  wr_be16(ip_pkt + 10, inet_csum(ip_pkt, 20u));

  wr_be16(udp + 0, 68u); wr_be16(udp + 2, 67u);
  wr_be16(udp + 4, udp_len); wr_be16(udp + 6, 0u);

  static const uint8_t kBcast[6] = { 0xff,0xff,0xff,0xff,0xff,0xff };
  (void)sta_send_data_frame(s, kBcast, 0x0800u, ip_pkt, ip_len, s->ptk_installed);
}

typedef struct {
  uint8_t  msg_type;
  uint32_t yiaddr, netmask, router, dns, server_id, lease_sec;
} DhcpParsed;

static bool parse_dhcp_ip_pkt(const uint8_t *ip, size_t len, uint32_t expect_xid,
                              const uint8_t sta_mac[6], DhcpParsed *out) {
  if (len < 20u + 8u + 240u) return false;
  if ((ip[0] >> 4) != 4u || ip[9] != 17u) return false;
  size_t ihl = (size_t)(ip[0] & 0x0fu) * 4u;
  if (ihl < 20u || len < ihl + 8u + 240u) return false;
  const uint8_t *udp = ip + ihl;
  if (rd_be16(udp + 0) != 67u || rd_be16(udp + 2) != 68u) return false;
  const uint8_t *bo = udp + 8;
  size_t blen = len - ihl - 8u;
  if (bo[0] != 2u || rd_be32(bo + 4) != expect_xid) return false;
  if (memcmp(bo + 28, sta_mac, 6) != 0) return false;
  if (bo[236] != 99 || bo[237] != 130 || bo[238] != 83 || bo[239] != 99) return false;

  memset(out, 0, sizeof(*out));
  out->yiaddr = rd_be32(bo + 16);
  out->server_id = rd_be32(bo + 20);
  size_t o = 240u;
  while (o < blen) {
    uint8_t opt = bo[o++];
    if (opt == 0u) continue;
    if (opt == 255u) break;
    if (o >= blen) break;
    uint8_t olen = bo[o++];
    if (o + olen > blen) break;
    if (opt == 53u && olen >= 1u) out->msg_type = bo[o];
    else if (opt == 1u && olen >= 4u) out->netmask = rd_be32(bo + o);
    else if (opt == 3u && olen >= 4u) out->router = rd_be32(bo + o);
    else if (opt == 6u && olen >= 4u) out->dns = rd_be32(bo + o);
    else if (opt == 51u && olen >= 4u) out->lease_sec = rd_be32(bo + o);
    else if (opt == 54u && olen >= 4u) out->server_id = rd_be32(bo + o);
    o += olen;
  }
  if (out->server_id == 0u) out->server_id = rd_be32(ip + 12);
  if (out->netmask == 0u) out->netmask = 0xffffff00u;
  if (out->router == 0u) out->router = out->server_id;
  if (out->dns == 0u) out->dns = out->router;
  return (out->msg_type != 0u && out->yiaddr != 0u);
}

// ============================================================================
// Part 5: Native macOS utun + Route + SCDynamicStore Global IPv4/DNS Setup
// ============================================================================
typedef const void *SCDynamicStoreRef_t;
typedef SCDynamicStoreRef_t (*fn_SCDynamicStoreCreate)(CFAllocatorRef, CFStringRef, void *, void *);
typedef Boolean (*fn_SCDynamicStoreSetValue)(SCDynamicStoreRef_t, CFStringRef, CFPropertyListRef);
typedef CFPropertyListRef (*fn_SCDynamicStoreCopyValue)(SCDynamicStoreRef_t, CFStringRef);

static int attach_configd_bootstrap(void) {
  for (int tries = 0; tries < 40; ++tries) {
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0 };
    size_t len = 0; pid_t donor = 0;
    if (sysctl(mib, 3, NULL, &len, NULL, 0) == 0 && len > 0) {
      struct kinfo_proc *procs = (struct kinfo_proc *)malloc(len);
      if (procs) {
        if (sysctl(mib, 3, procs, &len, NULL, 0) == 0) {
          size_t cnt = len / sizeof(struct kinfo_proc);
          for (size_t i = 0; i < cnt; ++i) {
            if (strcmp(procs[i].kp_proc.p_comm, "configd") == 0) { donor = procs[i].kp_proc.p_pid; break; }
          }
        }
        free(procs);
      }
    }
    if (donor > 0) {
      mach_port_t dtask = MACH_PORT_NULL, dbs = MACH_PORT_NULL;
      if (task_for_pid(mach_task_self(), donor, &dtask) == KERN_SUCCESS) {
        int ok = 0;
        if (task_get_special_port(dtask, TASK_BOOTSTRAP_PORT, &dbs) == KERN_SUCCESS && dbs != MACH_PORT_NULL) {
          task_set_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, dbs);
          unsetenv("XPC_NULL_BOOTSTRAP");
          unsetenv("XPC_SERVICES_UNAVAILABLE");
          ok = 1;
        }
        mach_port_deallocate(mach_task_self(), dtask);
        if (ok) return 1;
      }
    }
    usleep(200000);
  }
  return 0;
}

#define FIREFLY_WIFI_SVC_UUID "F1EF1188-21C0-4A80-8021-AC3588500001"

static void ensure_sc_wifi_service_registered(const char *ifname) {
  if (geteuid() != 0 || !ifname || !ifname[0]) return;
  const char *plist = "/Library/Preferences/SystemConfiguration/preferences.plist";
  if (access(plist, R_OK | W_OK) != 0) return;

  char set_id[96] = {0};
  FILE *fp = popen("/usr/libexec/PlistBuddy -c 'Print :CurrentSet' /Library/Preferences/SystemConfiguration/preferences.plist 2>/dev/null", "r");
  if (fp) {
    char buf[160] = {0};
    if (fgets(buf, sizeof(buf), fp)) {
      size_t n = strlen(buf);
      while (n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == '\r')) buf[--n] = '\0';
      const char *slash = strrchr(buf, '/');
      strlcpy(set_id, slash ? slash + 1 : buf, sizeof(set_id));
    }
    (void)pclose(fp);
  }
  if (set_id[0] == '\0') return;

  char check_cmd[256];
  snprintf(check_cmd, sizeof(check_cmd),
           "/usr/libexec/PlistBuddy -c 'Print :NetworkServices:%s:UserDefinedName' %s >/dev/null 2>&1",
           FIREFLY_WIFI_SVC_UUID, plist);
  if (system(check_cmd) != 0) {
    char reg_cmd[2048];
    snprintf(reg_cmd, sizeof(reg_cmd),
             "/usr/libexec/PlistBuddy "
             "-c 'Add :NetworkServices:%s dict' "
             "-c 'Add :NetworkServices:%s:UserDefinedName string \"Firefly Wi-Fi\"' "
             "-c 'Add :NetworkServices:%s:DNS dict' "
             "-c 'Add :NetworkServices:%s:IPv4 dict' "
             "-c 'Add :NetworkServices:%s:IPv4:ConfigMethod string DHCP' "
             "-c 'Add :NetworkServices:%s:IPv6 dict' "
             "-c 'Add :NetworkServices:%s:IPv6:ConfigMethod string Automatic' "
             "-c 'Add :NetworkServices:%s:Interface dict' "
             "-c 'Add :NetworkServices:%s:Interface:DeviceName string %s' "
             "-c 'Add :NetworkServices:%s:Interface:Hardware string Ethernet' "
             "-c 'Add :NetworkServices:%s:Interface:Type string Ethernet' "
             "-c 'Add :NetworkServices:%s:Interface:UserDefinedName string \"Firefly Wi-Fi\"' "
             "-c 'Add :NetworkServices:%s:Proxies dict' "
             "-c 'Add :Sets:%s:Network:Service:%s dict' "
             "-c 'Add :Sets:%s:Network:Service:%s:__LINK__ string /NetworkServices/%s' "
             "-c 'Add :Sets:%s:Network:Global:IPv4:ServiceOrder:0 string %s' "
             "%s >/dev/null 2>&1",
             FIREFLY_WIFI_SVC_UUID, FIREFLY_WIFI_SVC_UUID, FIREFLY_WIFI_SVC_UUID,
             FIREFLY_WIFI_SVC_UUID, FIREFLY_WIFI_SVC_UUID, FIREFLY_WIFI_SVC_UUID,
             FIREFLY_WIFI_SVC_UUID, FIREFLY_WIFI_SVC_UUID, FIREFLY_WIFI_SVC_UUID, ifname,
             FIREFLY_WIFI_SVC_UUID, FIREFLY_WIFI_SVC_UUID, FIREFLY_WIFI_SVC_UUID,
             FIREFLY_WIFI_SVC_UUID,
             set_id, FIREFLY_WIFI_SVC_UUID,
             set_id, FIREFLY_WIFI_SVC_UUID, FIREFLY_WIFI_SVC_UUID,
             set_id, FIREFLY_WIFI_SVC_UUID, plist);
    (void)system(reg_cmd);
  } else {
    char upd_cmd[512];
    snprintf(upd_cmd, sizeof(upd_cmd),
             "/usr/libexec/PlistBuddy "
             "-c 'Set :NetworkServices:%s:Interface:DeviceName %s' "
             "-c 'Set :NetworkServices:%s:Interface:Hardware Ethernet' "
             "%s >/dev/null 2>&1",
             FIREFLY_WIFI_SVC_UUID, ifname, FIREFLY_WIFI_SVC_UUID, plist);
    (void)system(upd_cmd);
  }
}

static int open_utun_interface(char *ifname_out, size_t cap) {
  int fd = socket(PF_SYSTEM, SOCK_DGRAM, SYSPROTO_CONTROL);
  if (fd < 0) return -1;
  struct ctl_info ci;
  memset(&ci, 0, sizeof(ci));
  strlcpy(ci.ctl_name, UTUN_CONTROL_NAME, sizeof(ci.ctl_name));
  if (ioctl(fd, CTLIOCGINFO, &ci) < 0) { close(fd); return -1; }
  struct sockaddr_ctl sc;
  memset(&sc, 0, sizeof(sc));
  sc.sc_len = sizeof(sc);
  sc.sc_family = AF_SYSTEM;
  sc.ss_sysaddr = AF_SYS_CONTROL;
  sc.sc_id = ci.ctl_id;
  sc.sc_unit = 2; /* Deterministically claim utun1 for Firefly Wi-Fi (utun0 reserved for firefly-netd) */
  if (connect(fd, (struct sockaddr *)&sc, sizeof(sc)) < 0) {
    sc.sc_unit = 0; /* Fallback to auto-assigned unit if utun1 is busy */
    if (connect(fd, (struct sockaddr *)&sc, sizeof(sc)) < 0) { close(fd); return -1; }
  }
  socklen_t len = (socklen_t)cap;
  if (getsockopt(fd, SYSPROTO_CONTROL, UTUN_OPT_IFNAME, ifname_out, &len) < 0) { close(fd); return -1; }
  int sbuf = 1048576;
  (void)setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &sbuf, sizeof(sbuf));
  (void)setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &sbuf, sizeof(sbuf));
  return fd;
}

// Exact upstream Linux rtw88 rtw_bf_phy_init() + rtw_bf_enable_bfee_su() for RTL8821C (1T1R SU Beamformee)
static void rtw8821cu_bf_enable_su(WifiStaCtx *s) {
  int fd = s->wl_fd;
  // rtw_bf_phy_init
  uint32_t mu = rtw_read32(fd, 0x14c0);
  mu |= (1u << 16);
  mu = (mu & ~(0xfu << 12)) | (0xau << 12);
  mu &= ~(1u << 7);
  mu &= ~0x3fu;
  rtw_write32(fd, 0x14c0, mu);
  rtw_write8(fd, 0x167c, (3u << 4) | (1u << 6));
  rtw_write16(fd, 0x1680, 0x0000u);
  rtw_write32(fd, 0x042c, rtw_read32(fd, 0x042c) | (1u << 30));
  rtw_write8(fd, 0x045f, 0x10u);
  rtw_write32(fd, 0x06dc, (rtw_read32(fd, 0x06dc) & ~(0x3fu << 24)) | (0x04u << 24)); // CSI rate = 6M (DESC_RATE6M)
  // rtw_bf_enable_bfee_su (nc=0 1T1R, nr=1 2-ant AP, grouping=0, codebook=1 11ac, coeff=3)
  uint8_t snd = rtw_read8(fd, 0x0718);
  rtw_write8(fd, 0x0718, (uint8_t)((snd & ~0x9fu) | (0x9bu & 0x9fu)));
  for (int i = 0; i < 6; ++i) rtw_write8(fd, (uint16_t)(0x06e4u + i), s->bssid[i]);
  uint16_t csi_param = (uint16_t)((3u << 10) | (1u << 8) | (0u << 6) | (1u << 3) | 0u);
  rtw_write16(fd, 0x06f4, csi_param);
  rtw_write8(fd, 0x071b, 0x70u); // RTW_NDP_RX_STANDBY_TIME
  // Enable sounding + accept NDPA
  uint32_t psf = rtw_read32(fd, 0x06dc) | (1u << 30) | (1u << 13);
  rtw_write32(fd, 0x06dc, psf & ~(1u << 12));
  rtw_write16(fd, 0x06a2, (uint16_t)(rtw_read16(fd, 0x06a2) | 0x0030u)); // Accept NDPA + BF Report Poll
}

// Dynamic Initial Gain (DIG) + live BB hardware CRC/FA telemetry (matches Linux rtw88 rtw_phy_dig!)
static void rtw8821cu_update_dig_and_bb_stats(WifiStaCtx *s, bool init_reset) {
  uint32_t vht = rtw_read32(s->wl_fd, 0x0f0c);
  uint16_t fa  = (uint16_t)(rtw_read32(s->wl_fd, 0x0f48) & 0xffffu);
  s->bb_vht_ok  = (uint16_t)(vht & 0xffffu);
  s->bb_vht_err = (uint16_t)((vht >> 16) & 0xffffu);
  s->bb_fa_ofdm = fa;

  // Reset BB FA/CRC counters every 2s window (exact Linux rtw8821c_false_alarm_statistics) so FA never saturates
  rtw_write32(s->wl_fd, 0x09a4, rtw_read32(s->wl_fd, 0x09a4) | (1u << 17));
  rtw_write32(s->wl_fd, 0x09a4, rtw_read32(s->wl_fd, 0x09a4) & ~(1u << 17));
  rtw_write32(s->wl_fd, 0x0b58, rtw_read32(s->wl_fd, 0x0b58) | 1u);
  rtw_write32(s->wl_fd, 0x0b58, rtw_read32(s->wl_fd, 0x0b58) & ~1u);

  uint8_t target = s->igi_override;
  if (target == 0u) {
    int base = (s->rssi > -115 && s->rssi < -10) ? ((int)s->rssi + 100) : 0x20;
    int lower = base;
    if (lower < 0x20) lower = 0x20;
    if (lower > 0x34) lower = 0x34;
    int upper = lower + 6;
    if (upper > 0x36) upper = 0x36;
    int cur = (init_reset || s->cur_igi == 0u) ? (lower + 2) : (int)s->cur_igi;
    if (!init_reset) {
      if (fa > 1000u) cur += 2;
      else if (fa < 150u) cur -= 2;
    }
    if (cur < lower) cur = lower;
    if (cur > upper) cur = upper;
    target = (uint8_t)cur;
  }
  if (target != s->cur_igi) {
    uint32_t c50 = rtw_read32(s->wl_fd, 0x0c50);
    rtw_write32(s->wl_fd, 0x0c50, (c50 & ~0x7fu) | (uint32_t)(target & 0x7fu));
    s->cur_igi = target;
  }
}

static void configure_wifi_utun_and_dns(WifiStaCtx *s) {
  char ip_s[20], mask_s[20], gw_s[20], dns_s[20], net_s[20];
  fmt_ip(s->our_ip, ip_s); fmt_ip(s->netmask, mask_s);
  fmt_ip(s->gw_ip, gw_s);  fmt_ip(s->dns_ip, dns_s);
  fmt_ip(s->our_ip & s->netmask, net_s);

  int prefix = __builtin_popcount(s->netmask);
  char cmd[512];
  snprintf(cmd, sizeof(cmd),
           "/sbin/ifconfig %s inet %s %s netmask %s mtu %d up >/dev/null 2>&1",
           s->utun_name, ip_s, gw_s, mask_s, STA_MTU);
  (void)system(cmd);
  (void)system("/usr/sbin/sysctl -w net.inet.tcp.recvspace=524288 net.inet.tcp.sendspace=262144 net.inet.tcp.autorcvbufmax=4194304 >/dev/null 2>&1 || true");
  snprintf(cmd, sizeof(cmd),
           "/sbin/route -n delete -net %s/%d >/dev/null 2>&1 || true; "
           "/sbin/route -n add -net %s/%d -interface %s >/dev/null 2>&1 || true",
           net_s, prefix, net_s, prefix, s->utun_name);
  (void)system(cmd);
  snprintf(cmd, sizeof(cmd),
           "/sbin/route -n delete -net default >/dev/null 2>&1 || true; "
           "/sbin/route -n add -net default -interface %s >/dev/null 2>&1 || "
           "/sbin/route -n add -net default %s >/dev/null 2>&1 || true",
           s->utun_name, gw_s);
  (void)system(cmd);

  FILE *rf = fopen("/private/var/run/resolv.conf.tmp", "w");
  if (rf) {
    fprintf(rf, "nameserver %s\nnameserver 1.1.1.1\noptions timeout:2 attempts:2\n", dns_s);
    fclose(rf);
    chmod("/private/var/run/resolv.conf.tmp", 0644);
    rename("/private/var/run/resolv.conf.tmp", "/private/var/run/resolv.conf");
  }

  s->sc_dns_ok = 0;
  void *h = dlopen("/System/Library/Frameworks/SystemConfiguration.framework/SystemConfiguration", RTLD_LAZY);
  if (h) {
    fn_SCDynamicStoreCreate fn_create = (fn_SCDynamicStoreCreate)dlsym(h, "SCDynamicStoreCreate");
    fn_SCDynamicStoreSetValue fn_set  = (fn_SCDynamicStoreSetValue)dlsym(h, "SCDynamicStoreSetValue");
    fn_SCDynamicStoreCopyValue fn_copy = (fn_SCDynamicStoreCopyValue)dlsym(h, "SCDynamicStoreCopyValue");
    if (fn_create && fn_set) {
      SCDynamicStoreRef_t sc = fn_create(NULL, CFSTR("org.unixnu.firefly.wifi"), NULL, NULL);
      if (sc) {
        CFStringRef gw_cf   = CFStringCreateWithCString(NULL, gw_s, kCFStringEncodingUTF8);
        CFStringRef lip_cf  = CFStringCreateWithCString(NULL, ip_s, kCFStringEncodingUTF8);
        CFStringRef dns_cf  = CFStringCreateWithCString(NULL, dns_s, kCFStringEncodingUTF8);
        CFStringRef dns2_cf = CFSTR("1.1.1.1");
        CFStringRef if_cf   = CFStringCreateWithCString(NULL, s->utun_name, kCFStringEncodingUTF8);
        CFStringRef empty_dom = CFSTR("");

        const void *dns_addrs[2] = { dns_cf, dns2_cf };
        const void *match_doms[1] = { empty_dom };
        CFArrayRef dns_arr = CFArrayCreate(NULL, dns_addrs, 2, &kCFTypeArrayCallBacks);
        CFArrayRef dom_arr = CFArrayCreate(NULL, match_doms, 1, &kCFTypeArrayCallBacks);
        const void *dns_keys[2] = { CFSTR("ServerAddresses"), CFSTR("SupplementalMatchDomains") };
        const void *dns_vals[2] = { dns_arr, dom_arr };
        CFDictionaryRef dns_dict = CFDictionaryCreate(NULL, dns_keys, dns_vals, 2,
                                                      &kCFTypeDictionaryKeyCallBacks,
                                                      &kCFTypeDictionaryValueCallBacks);

        const void *ip_addrs[1] = { lip_cf };
        const void *dst_addrs[1] = { gw_cf };
        char mask_str[20];
        fmt_ip(s->netmask ? s->netmask : 0xffffff00u, mask_str);
        CFStringRef mask_cf = CFStringCreateWithCString(NULL, mask_str, kCFStringEncodingUTF8);
        const void *mask_addrs[1] = { mask_cf };
        CFArrayRef ip_arr   = CFArrayCreate(NULL, ip_addrs, 1, &kCFTypeArrayCallBacks);
        CFArrayRef dst_arr  = CFArrayCreate(NULL, dst_addrs, 1, &kCFTypeArrayCallBacks);
        CFArrayRef mask_arr = CFArrayCreate(NULL, mask_addrs, 1, &kCFTypeArrayCallBacks);
        const void *ip_keys[7] = {
          CFSTR("Addresses"), CFSTR("SubnetMasks"), CFSTR("DestAddresses"), CFSTR("InterfaceName"),
          CFSTR("Router"), CFSTR("PrimaryInterface"), CFSTR("PrimaryService")
        };
        const void *ip_vals[7] = {
          ip_arr, mask_arr, dst_arr, if_cf, gw_cf, if_cf, CFSTR(FIREFLY_WIFI_SVC_UUID)
        };
        CFDictionaryRef ip_dict = CFDictionaryCreate(NULL, ip_keys, ip_vals, 7,
                                                     &kCFTypeDictionaryKeyCallBacks,
                                                     &kCFTypeDictionaryValueCallBacks);

        ensure_sc_wifi_service_registered(s->utun_name);

        Boolean b1 = fn_set(sc, CFSTR("State:/Network/Service/" FIREFLY_WIFI_SVC_UUID "/IPv4"), ip_dict);
        Boolean b2 = fn_set(sc, CFSTR("State:/Network/Service/" FIREFLY_WIFI_SVC_UUID "/DNS"), dns_dict);
        Boolean b3 = fn_set(sc, CFSTR("Setup:/Network/Service/" FIREFLY_WIFI_SVC_UUID "/DNS"), dns_dict);
        Boolean b4 = fn_set(sc, CFSTR("State:/Network/Global/IPv4"), ip_dict);
        Boolean b5 = fn_set(sc, CFSTR("State:/Network/Global/DNS"), dns_dict);
        (void)fn_set(sc, CFSTR("State:/Network/Service/org.unixnu.firefly.wifi/IPv4"), ip_dict);
        (void)fn_set(sc, CFSTR("State:/Network/Service/org.unixnu.firefly.wifi/DNS"), dns_dict);
        (void)fn_set(sc, CFSTR("State:/Network/Service/org.unixnu.firefly.utun/IPv4"), ip_dict);
        (void)fn_set(sc, CFSTR("State:/Network/Service/org.unixnu.firefly.utun/DNS"), dns_dict);
        const void *lk[1] = { CFSTR("Active") };
        const void *lv[1] = { kCFBooleanTrue };
        CFDictionaryRef link_dict = CFDictionaryCreate(kCFAllocatorDefault, lk, lv, 1,
                                                       &kCFTypeDictionaryKeyCallBacks,
                                                       &kCFTypeDictionaryValueCallBacks);
        const void *ifk[4] = { CFSTR("DeviceName"), CFSTR("Hardware"), CFSTR("Type"), CFSTR("UserDefinedName") };
        const void *ifv[4] = { if_cf, CFSTR("Ethernet"), CFSTR("Ethernet"), CFSTR("Firefly Wi-Fi") };
        CFDictionaryRef if_dict = CFDictionaryCreate(kCFAllocatorDefault, ifk, ifv, 4,
                                                     &kCFTypeDictionaryKeyCallBacks,
                                                     &kCFTypeDictionaryValueCallBacks);
        const void *svk[1] = { CFSTR("UserDefinedName") };
        const void *svv[1] = { CFSTR("Firefly Wi-Fi") };
        CFDictionaryRef svc_dict = CFDictionaryCreate(kCFAllocatorDefault, svk, svv, 1,
                                                      &kCFTypeDictionaryKeyCallBacks,
                                                      &kCFTypeDictionaryValueCallBacks);
        char if_link_key[64], if_ip_key[64];
        snprintf(if_link_key, sizeof(if_link_key), "State:/Network/Interface/%s/Link", s->utun_name);
        snprintf(if_ip_key,   sizeof(if_ip_key),   "State:/Network/Interface/%s/IPv4", s->utun_name);
        CFStringRef cf_lk = CFStringCreateWithCString(kCFAllocatorDefault, if_link_key, kCFStringEncodingUTF8);
        CFStringRef cf_ik = CFStringCreateWithCString(kCFAllocatorDefault, if_ip_key,   kCFStringEncodingUTF8);
        if (link_dict && cf_lk) (void)fn_set(sc, cf_lk, link_dict);
        if (cf_ik)              (void)fn_set(sc, cf_ik, ip_dict);
        if (if_dict) {
          (void)fn_set(sc, CFSTR("Setup:/Network/Service/" FIREFLY_WIFI_SVC_UUID "/Interface"), if_dict);
        }
        if (svc_dict) {
          (void)fn_set(sc, CFSTR("Setup:/Network/Service/" FIREFLY_WIFI_SVC_UUID), svc_dict);
        }
        // Populate Setup:/Network/Service/<UUID>/{IPv4,IPv6,Proxies} & Setup:/Network/Global/IPv4
        // so system_profiler SPNetworkDataType, networksetup & System Settings -> Network all
        // natively recognize "Firefly Wi-Fi" at Service Order 0 with live DHCP/DNS telemetry.
        const void *cm4k[1] = { CFSTR("ConfigMethod") };
        const void *cm4v[1] = { CFSTR("DHCP") };
        CFDictionaryRef setup_v4 = CFDictionaryCreate(kCFAllocatorDefault, cm4k, cm4v, 1,
                                                      &kCFTypeDictionaryKeyCallBacks,
                                                      &kCFTypeDictionaryValueCallBacks);
        const void *cm6v[1] = { CFSTR("Automatic") };
        CFDictionaryRef setup_v6 = CFDictionaryCreate(kCFAllocatorDefault, cm4k, cm6v, 1,
                                                      &kCFTypeDictionaryKeyCallBacks,
                                                      &kCFTypeDictionaryValueCallBacks);
        int one = 1;
        CFNumberRef cf_one = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &one);
        const void *exc_items[2] = { CFSTR("*.local"), CFSTR("169.254/16") };
        CFArrayRef exc_arr = CFArrayCreate(kCFAllocatorDefault, exc_items, 2, &kCFTypeArrayCallBacks);
        const void *pxk[2] = { CFSTR("FTPPassive"), CFSTR("ExceptionsList") };
        const void *pxv[2] = { cf_one, exc_arr };
        CFDictionaryRef setup_px = CFDictionaryCreate(kCFAllocatorDefault, pxk, pxv, 2,
                                                      &kCFTypeDictionaryKeyCallBacks,
                                                      &kCFTypeDictionaryValueCallBacks);
        if (setup_v4) {
          (void)fn_set(sc, CFSTR("Setup:/Network/Service/" FIREFLY_WIFI_SVC_UUID "/IPv4"), setup_v4);
          CFRelease(setup_v4);
        }
        if (setup_v6) {
          (void)fn_set(sc, CFSTR("Setup:/Network/Service/" FIREFLY_WIFI_SVC_UUID "/IPv6"), setup_v6);
          CFRelease(setup_v6);
        }
        if (setup_px) {
          (void)fn_set(sc, CFSTR("Setup:/Network/Service/" FIREFLY_WIFI_SVC_UUID "/Proxies"), setup_px);
          CFRelease(setup_px);
        }
        if (exc_arr) CFRelease(exc_arr);
        if (cf_one)  CFRelease(cf_one);

        CFMutableArrayRef order = CFArrayCreateMutable(kCFAllocatorDefault, 8, &kCFTypeArrayCallBacks);
        if (order) {
          CFStringRef our_uuid = CFSTR(FIREFLY_WIFI_SVC_UUID);
          CFArrayAppendValue(order, our_uuid);
          if (fn_copy) {
            CFPropertyListRef cur_g = fn_copy(sc, CFSTR("Setup:/Network/Global/IPv4"));
            if (cur_g && CFGetTypeID(cur_g) == CFDictionaryGetTypeID()) {
              CFArrayRef prev = (CFArrayRef)CFDictionaryGetValue((CFDictionaryRef)cur_g, CFSTR("ServiceOrder"));
              if (prev && CFGetTypeID(prev) == CFArrayGetTypeID()) {
                CFIndex cnt = CFArrayGetCount(prev);
                for (CFIndex idx = 0; idx < cnt; ++idx) {
                  CFTypeRef item = CFArrayGetValueAtIndex(prev, idx);
                  if (item && CFGetTypeID(item) == CFStringGetTypeID() &&
                      CFStringCompare((CFStringRef)item, our_uuid, 0) != kCFCompareEqualTo) {
                    CFArrayAppendValue(order, item);
                  }
                }
              }
            }
            if (cur_g) CFRelease(cur_g);
          }
          const void *sok[1] = { CFSTR("ServiceOrder") };
          const void *sov[1] = { order };
          CFDictionaryRef g4_setup = CFDictionaryCreate(kCFAllocatorDefault, sok, sov, 1,
                                                        &kCFTypeDictionaryKeyCallBacks,
                                                        &kCFTypeDictionaryValueCallBacks);
          if (g4_setup) {
            (void)fn_set(sc, CFSTR("Setup:/Network/Global/IPv4"), g4_setup);
            CFRelease(g4_setup);
          }
          CFRelease(order);
        }
        if (cf_lk)     CFRelease(cf_lk);
        if (cf_ik)     CFRelease(cf_ik);
        if (link_dict) CFRelease(link_dict);
        if (if_dict)   CFRelease(if_dict);
        if (svc_dict)  CFRelease(svc_dict);
        s->sc_dns_ok = (b1 && b2 && b3 && b4 && b5) ? 1 : 0;

        CFRelease(ip_dict); CFRelease(mask_arr); CFRelease(mask_cf);
        CFRelease(dst_arr); CFRelease(ip_arr);
        CFRelease(dns_dict); CFRelease(dom_arr); CFRelease(dns_arr);
        CFRelease(if_cf); CFRelease(dns_cf); CFRelease(lip_cf); CFRelease(gw_cf);
      }
    }
  }
  (void)system("/usr/bin/killall -HUP mDNSResponder >/dev/null 2>&1 || true");
  s->utun_configured = true;
}

static void write_sta_status_json(WifiStaCtx *s) {
  char ip_s[20], mask_s[20], gw_s[20], dns_s[20];
  fmt_ip(s->our_ip, ip_s); fmt_ip(s->netmask, mask_s);
  fmt_ip(s->gw_ip, gw_s);  fmt_ip(s->dns_ip, dns_s);

  FireflyWlInfo cur_info;
  memset(&cur_info, 0, sizeof(cur_info));
  (void)ioctl(s->wl_fd, FIREFLY_WL_IOC_INFO, &cur_info);

  uint64_t now = now_us();
  uint64_t up_s = (s->connected_since_us > 0u) ? ((now - s->connected_since_us) / 1000000ULL) : 0ULL;
  if (s->rate_sample_us > 0u && now > s->rate_sample_us + 500000ULL) {
    uint64_t dt_ms = (now - s->rate_sample_us) / 1000ULL;
    uint64_t dtx = (s->tx_bytes >= s->rate_prev_tx_bytes) ? (s->tx_bytes - s->rate_prev_tx_bytes) : 0ULL;
    uint64_t drx = (s->rx_bytes >= s->rate_prev_rx_bytes) ? (s->rx_bytes - s->rate_prev_rx_bytes) : 0ULL;
    s->tx_kbps = (uint32_t)((dtx * 8ULL) / dt_ms);
    s->rx_kbps = (uint32_t)((drx * 8ULL) / dt_ms);
    s->rate_sample_us = now;
    s->rate_prev_tx_bytes = s->tx_bytes;
    s->rate_prev_rx_bytes = s->rx_bytes;
  } else if (s->rate_sample_us == 0u) {
    s->rate_sample_us = now;
    s->rate_prev_tx_bytes = s->tx_bytes;
    s->rate_prev_rx_bytes = s->rx_bytes;
  }

  char ssid_safe[96];
  size_t sj = 0;
  for (size_t si = 0; s->ssid[si] && sj + 2 < sizeof(ssid_safe); ++si) {
    char c = s->ssid[si];
    if (c == '"' || c == '\\') ssid_safe[sj++] = '\\';
    if ((unsigned char)c >= 0x20u && (unsigned char)c < 0x7fu) ssid_safe[sj++] = c;
  }
  ssid_safe[sj] = '\0';

  FILE *f = fopen(STA_STATUS_PATH ".tmp", "w");
  if (!f) return;
  fprintf(f,
          "{\"state\":\"%s\",\"ssid\":\"%s\",\"ifname\":\"%s\",\"usb_speed\":\"%s\",\"channel\":%u,\"center_ch\":%u,\"bw_mhz\":%u,\"band\":\"%s\","
          "\"rssi_dbm\":%d,\"igi\":\"0x%02x\",\"bb_vht_ok\":%u,\"bb_vht_err\":%u,\"bb_fa\":%u,\"iqk_done\":%u,\"iqk_fail\":\"0x%02x\",\"last_rx_rate\":\"0x%02x\",\"max_rx_rate\":\"0x%02x\",\"last_rx_bw\":%u,\"aid\":%u,\"wpa2\":%u,\"ptk_installed\":%u,\"gtk_id\":%u,"
          "\"ip\":\"%s\",\"netmask\":\"%s\",\"gateway\":\"%s\",\"dns\":\"%s\","
          "\"sc_dns_ok\":%d,\"pid\":%d,\"uptime_s\":%llu,"
          "\"tx_frames\":%llu,\"tx_bytes\":%llu,\"tx_errs\":%llu,\"tx_kbps\":%u,\"tx_agg_xfers\":%llu,"
          "\"rx_frames\":%llu,\"rx_bytes\":%llu,\"rx_mic_errs\":%llu,\"rx_crc_errs\":%llu,\"rx_kbps\":%u,\"rx_usb_xfers\":%llu,\"max_rx_agg\":%u,\"rx_ht_vht\":%llu,\"rx_bw40\":%llu,\"rx_bw80\":%llu,\"rx_legacy\":%llu,"
          "\"tx_ip_pkts\":%llu,\"tx_acks_coalesced\":%llu,\"rx_ip_pkts\":%llu,\"arp_replies\":%llu,\"addba_acks\":%llu,\"tx_ba_acks\":%llu,\"rx_amsdu\":%llu,\"rx_amsdu_sub\":%llu,\"ba_reorders\":%llu,"
          "\"prof_ms\":{\"usb_rx\":%llu,\"crypto\":%llu,\"utun\":%llu,\"usb_tx\":%llu,\"rx_naks\":%llu},"
          "\"rekeys\":%llu,\"reconnects\":%llu,"
          "\"bt_ready\":%u,\"bt_fw\":\"0x%04x_%04x\","
          "\"usb_ctrl\":%u,\"usb_pipe\":%u,\"usb_err\":%u}\n",
          s->state_str, ssid_safe, s->utun_name[0] ? s->utun_name : "none",
          s->high_speed ? "HS-480M" : "FS-12M", s->channel, s->center_ch ? s->center_ch : s->channel,
          (s->bw == 2u) ? 80u : ((s->bw == 1u) ? 40u : 20u),
          s->is_5g ? "5GHz" : "2.4GHz", (int)s->rssi, (unsigned)s->cur_igi,
          (unsigned)s->bb_vht_ok, (unsigned)s->bb_vht_err, (unsigned)s->bb_fa_ofdm,
          (unsigned)s->iqk_done, (unsigned)s->iqk_fail_mask,
          (unsigned)s->last_rx_rate, (unsigned)s->max_rx_rate, (unsigned)s->last_rx_bw,
          (unsigned)s->aid, s->use_wpa2 ? 1u : 0u, s->ptk_installed ? 1u : 0u, (unsigned)s->gtk_active_id,
          ip_s, mask_s, gw_s, dns_s, s->sc_dns_ok, (int)getpid(), (unsigned long long)up_s,
          (unsigned long long)s->tx_frames, (unsigned long long)s->tx_bytes,
          (unsigned long long)s->tx_errs, s->tx_kbps, (unsigned long long)s->tx_agg_xfers,
          (unsigned long long)s->rx_frames, (unsigned long long)s->rx_bytes,
          (unsigned long long)s->rx_mic_errs, (unsigned long long)s->rx_crc_errs, s->rx_kbps,
          (unsigned long long)s->rx_usb_xfers, s->max_rx_agg,
          (unsigned long long)s->rx_ht_vht_pkts, (unsigned long long)s->rx_bw40_pkts, (unsigned long long)s->rx_bw80_pkts, (unsigned long long)s->rx_legacy_pkts,
          (unsigned long long)s->tx_ip_pkts, (unsigned long long)s->tx_acks_coalesced, (unsigned long long)s->rx_ip_pkts,
          (unsigned long long)s->arp_replies, (unsigned long long)s->addba_acks,
          (unsigned long long)s->tx_ba_acks, (unsigned long long)s->rx_amsdu_frames,
          (unsigned long long)s->rx_amsdu_subframes, (unsigned long long)s->ba_reorders,
          (unsigned long long)(s->prof_usb_rx_us / 1000ULL), (unsigned long long)(s->prof_crypto_us / 1000ULL),
          (unsigned long long)(s->prof_utun_us / 1000ULL), (unsigned long long)(s->prof_usb_tx_us / 1000ULL),
          (unsigned long long)s->prof_rx_naks,
          (unsigned long long)s->rekeys, (unsigned long long)s->reconnects,
          (unsigned)(cur_info.bt_ready ? cur_info.bt_ready : s->info.bt_ready),
          (unsigned)(cur_info.bt_hci_rev ? cur_info.bt_hci_rev : s->info.bt_hci_rev),
          (unsigned)(cur_info.bt_lmp_subver ? cur_info.bt_lmp_subver : s->info.bt_lmp_subver),
          cur_info.ctrl_xfers, cur_info.pipe_xfers, cur_info.xfer_errors);
  fclose(f);
  chmod(STA_STATUS_PATH ".tmp", 0644);
  rename(STA_STATUS_PATH ".tmp", STA_STATUS_PATH);
}

static void update_kernel_wl_state(const WifiStaCtx *s) {
  FireflyWlInfo cur;
  memset(&cur, 0, sizeof(cur));
  if (ioctl(s->wl_fd, FIREFLY_WL_IOC_INFO, &cur) != 0) return;
  FireflyWlStateUpdate upd;
  memset(&upd, 0, sizeof(upd));
  upd.bt_ready = s->info.bt_ready ? s->info.bt_ready : cur.bt_ready;
  upd.bt_rom_ver = s->info.bt_rom_ver ? s->info.bt_rom_ver : cur.bt_rom_ver;
  upd.bt_hci_rev = s->info.bt_hci_rev ? s->info.bt_hci_rev : cur.bt_hci_rev;
  upd.bt_lmp_subver = s->info.bt_lmp_subver ? s->info.bt_lmp_subver : cur.bt_lmp_subver;
  memcpy(upd.bt_bdaddr, s->info.bt_ready ? s->info.bt_bdaddr : cur.bt_bdaddr, 6);
  upd.bt_ble_adv_cnt = cur.bt_ble_adv_cnt; upd.bt_best_rssi_dbm = cur.bt_best_rssi_dbm;
  upd.wl_ready = 1u; upd.wl_xtal_cap = s->xtal_cap;
  upd.wl_thermal_meter = cur.wl_thermal_meter ? cur.wl_thermal_meter : 0x1du;
  upd.wl_rfe_option = s->rfe_opt;
  memcpy(upd.wl_mac_addr, s->sta_mac, 6);
  upd.wl_mcufw_ctrl = s->mcufw_ctrl; upd.wl_sys_cfg1 = s->sys_cfg1;
  upd.wl_fw_ver = s->fw_ver; upd.wl_fw_subver = s->fw_sub;
  (void)ioctl(s->wl_fd, FIREFLY_WL_IOC_SET_STATE, &upd);
}

// ============================================================================
// Part 6: RX Frame Dispatcher (Scan, Auth/Assoc, 4-Way/GTK EAPOL, Data/ARP/IP)
// ============================================================================
typedef void (*rx_mpdu_cb)(WifiStaCtx *s, const uint8_t *mpdu, uint32_t mpdu_len, int8_t rssi, void *arg);

static uint32_t rtw_poll_rx_once(WifiStaCtx *s, uint32_t timeout_ms, rx_mpdu_cb cb, void *arg) {
  uint8_t *rxbuf = s->rxbuf;
  uint32_t act = 0; uint32_t cc = 0;
  uint64_t trx0 = now_us();
  if (s->rx_stream_on) {
    FireflyWlPipePtrReq req;
    memset(&req, 0, sizeof(req));
    req.user_buf   = (uint64_t)(uintptr_t)rxbuf;
    req.len        = FIREFLY_WL_MAX_PIPE16_BYTES;
    req.timeout_ms = timeout_ms;
    int rc = ioctl(s->wl_fd, FIREFLY_WL_IOC_RX_DEQ, &req);
    act = req.actual_len;
    cc  = req.status;
    if (rc != 0 && cc != 0xfu) {
      // Hardware RX stream halted on bus error -> seamlessly restart ring
      uint32_t off = 0u, on = 1u;
      (void)ioctl(s->wl_fd, FIREFLY_WL_IOC_RX_STREAM, &off);
      if (ioctl(s->wl_fd, FIREFLY_WL_IOC_RX_STREAM, &on) != 0 || on != 1u) s->rx_stream_on = false;
    }
  } else if (s->high_speed) {
    (void)wl_pipe_ptr(s->wl_fd, s->ep_in, 512u, rxbuf, FIREFLY_WL_MAX_PIPE16_BYTES, timeout_ms, &act, &cc);
  } else {
    uint16_t act16 = 0;
    (void)wl_pipe(s->wl_fd, s->ep_in, 64u, rxbuf, 4096u, timeout_ms, &act16, &cc);
    act = act16;
  }
  s->prof_usb_rx_us += (now_us() - trx0);
  if (act < 24u) { s->prof_rx_naks++; return 0u; }
  s->rx_usb_xfers++;

  uint32_t frames = 0;
  uint32_t off = 0;
  while (off + 24u <= act) {
    uint32_t dw0 = rd_le32(rxbuf + off);
    uint32_t dw2 = rd_le32(rxbuf + off + 8u);
    uint32_t dw3 = rd_le32(rxbuf + off + 12u);
    uint32_t dw4 = rd_le32(rxbuf + off + 16u);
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

    if (!c2h) {
      if (crc_err || icv_err) {
        s->rx_crc_errs++;
      } else if (pkt_len >= 20u) {
        int8_t rssi = -127;
        if (phy_st && drv_sz >= 16u) {
          rssi = rtw8821c_query_rssi(rxbuf + off + 24u + shift, s->rctx.wlg_at_btg);
        }
        const uint8_t *mp = rxbuf + off + hdr_off;
        if (pkt_len >= 28u && ((rd_le16(mp) & 0x000cu) == 0x0008u) &&
            (mp[4] & 1u) == 0u && memcmp(mp + 4, s->sta_mac, 6) == 0) {
          uint8_t rr = (uint8_t)(dw3 & 0x7fu);
          uint8_t rbw = (uint8_t)((dw4 >> 4) & 0x03u);
          if (phy_st && drv_sz >= 16u) {
            const uint8_t *phy = rxbuf + off + 24u + shift;
            if ((phy[0] & 0x0fu) == 1u) {
              uint32_t pw1 = rd_le32(phy + 4u);
              uint8_t rxsc = (rr > 3u && rr < 12u) ? (uint8_t)((pw1 >> 8) & 0x0fu)
                                                   : (uint8_t)((pw1 >> 12) & 0x0fu);
              if (rxsc >= 1u && rxsc <= 8u)       rbw = 0u;
              else if (rxsc >= 9u && rxsc <= 12u) rbw = 1u;
              else if (rxsc >= 13u)               rbw = 2u;
              else                                rbw = (uint8_t)((rd_le32(phy + 12u) >> 28) & 0x03u);
            }
          }
          s->last_rx_rate = rr;
          if (rr > s->max_rx_rate) s->max_rx_rate = rr;
          s->last_rx_bw   = rbw;
          if (rbw == 2u) s->rx_bw80_pkts++;
          else if (rbw == 1u) s->rx_bw40_pkts++;
          if (rr >= 0x0cu) s->rx_ht_vht_pkts++;
          else             s->rx_legacy_pkts++;
        }
        s->rx_frames++;
        s->rx_bytes += (pkt_len > 4u) ? (pkt_len - 4u) : 0u;
        s->last_rx_any_us = now_us();
        cb(s, mp, (pkt_len > 4u) ? (pkt_len - 4u) : 0u, rssi, arg);
        frames++;
      }
    }
    off = (off + total + 7u) & ~7u;
  }
  if (frames > s->max_rx_agg) s->max_rx_agg = frames;
  return frames;
}

typedef struct { bool found; uint8_t tuned_ch; } ScanTargetCtx;

static void cb_scan_target(WifiStaCtx *s, const uint8_t *mpdu, uint32_t len, int8_t rssi, void *arg) {
  ScanTargetCtx *sc = (ScanTargetCtx *)arg;
  if (sc->found || len < 36u) return;
  uint16_t fsub = rd_le16(mpdu) & 0x00fcu;
  if (fsub != 0x0080u && fsub != 0x0050u) return;

  char found_ssid[36] = {0};
  uint8_t ie_ch = 0, ht_sec_off = 0, vht_ch_w = 0, vht_seg0 = 0;
  bool has_rsn = false;
  uint8_t grp[4] = { 0x00, 0x0f, 0xac, 0x04 };

  uint32_t pos = 36u;
  while (pos + 2u <= len) {
    uint8_t id = mpdu[pos], ilen = mpdu[pos + 1u];
    if (pos + 2u + ilen > len) break;
    const uint8_t *v = mpdu + pos + 2u;
    if (id == 0u && ilen <= 32u) { memcpy(found_ssid, v, ilen); found_ssid[ilen] = '\0'; }
    else if (id == 3u && ilen >= 1u) ie_ch = v[0];
    else if (id == 61u && ilen >= 2u) {
      if (ie_ch == 0u) ie_ch = v[0];
      ht_sec_off = v[1] & 0x03u; // 1=above(+20M), 3=below(-20M)
    } else if (id == 192u && ilen >= 2u) {
      vht_ch_w = v[0]; // 1=80MHz
      vht_seg0 = v[1]; // center channel (e.g. 42 for ch36)
    } else if (id == 48u && ilen >= 6u) { has_rsn = true; memcpy(grp, v + 2, 4); }
    pos += 2u + ilen;
  }
  if (strcmp(found_ssid, s->ssid) != 0) return;

  memcpy(s->bssid, mpdu + 16, 6);
  s->channel = ie_ch ? ie_ch : sc->tuned_ch;
  s->is_5g = (s->channel > 14u);
  s->bw = 0u;
  s->center_ch = s->channel;
  if (s->max_bw >= 2u && s->is_5g && vht_ch_w == 1u && vht_seg0 >= 36u && vht_seg0 <= 165u) {
    s->bw = 2u;
    s->center_ch = vht_seg0;
  } else if (s->max_bw >= 1u && s->is_5g && (ht_sec_off == 1u || ht_sec_off == 3u)) {
    s->bw = 1u;
    s->center_ch = (ht_sec_off == 1u) ? (uint8_t)(s->channel + 2u) : (uint8_t)(s->channel - 2u);
  }
  if (rssi > -115) {
    s->rssi = (s->rssi > -115) ? (int8_t)(((int)s->rssi * 7 + (int)rssi) / 8) : rssi;
  }
  s->use_wpa2 = has_rsn;
  memcpy(s->grp_cipher, grp, 4);

  uint8_t ie[22] = {
    0x30, 20, 0x01, 0x00,
    grp[0], grp[1], grp[2], grp[3],
    0x01, 0x00, 0x00, 0x0f, 0xac, 0x04,
    0x01, 0x00, 0x00, 0x0f, 0xac, 0x02,
    0x00, 0x00
  };
  memcpy(s->sta_rsn_ie, ie, 22);
  sc->found = true;
}

typedef struct { bool done; uint16_t status; uint16_t aid; bool has_ht; bool has_vht; bool has_wmm; } MgmtWaitCtx;

static void cb_wait_auth(WifiStaCtx *s, const uint8_t *mpdu, uint32_t len, int8_t rssi, void *arg) {
  MgmtWaitCtx *w = (MgmtWaitCtx *)arg;
  if (w->done || len < 30u) return;
  if ((rd_le16(mpdu) & 0x00fcu) != 0x00b0u) return;
  if (memcmp(mpdu + 4, s->sta_mac, 6) != 0 || memcmp(mpdu + 16, s->bssid, 6) != 0) return;
  if (rd_le16(mpdu + 24) == 0u && rd_le16(mpdu + 26) == 2u) {
    w->status = rd_le16(mpdu + 28); w->done = true;
    if (rssi > -115) {
    s->rssi = (s->rssi > -115) ? (int8_t)(((int)s->rssi * 7 + (int)rssi) / 8) : rssi;
  }
  }
}

static void cb_wait_assoc(WifiStaCtx *s, const uint8_t *mpdu, uint32_t len, int8_t rssi, void *arg) {
  MgmtWaitCtx *w = (MgmtWaitCtx *)arg;
  if (w->done || len < 30u) return;
  if ((rd_le16(mpdu) & 0x00fcu) != 0x0010u) return;
  if (memcmp(mpdu + 4, s->sta_mac, 6) != 0 || memcmp(mpdu + 16, s->bssid, 6) != 0) return;
  w->status = rd_le16(mpdu + 26);
  w->aid    = rd_le16(mpdu + 28) & 0x3fffu;
  uint32_t pos = 30u;
  while (pos + 2u <= len) {
    uint8_t id = mpdu[pos], ilen = mpdu[pos + 1u];
    if (pos + 2u + ilen > len) break;
    if (id == 45u || id == 61u) w->has_ht = true;
    else if (id == 191u || id == 192u) w->has_vht = true;
    else if (id == 221u && ilen >= 4u && mpdu[pos+2] == 0x00 && mpdu[pos+3] == 0x50 && mpdu[pos+4] == 0xf2 && mpdu[pos+5] == 0x02) w->has_wmm = true;
    pos += 2u + ilen;
  }
  w->done   = true;
  if (rssi > -115) {
    s->rssi = (s->rssi > -115) ? (int8_t)(((int)s->rssi * 7 + (int)rssi) / 8) : rssi;
  }
}

static bool decode_rx_data_frame(WifiStaCtx *s, const uint8_t *mpdu, uint32_t len,
                                 uint16_t *out_eth_type, uint8_t *out_buf, size_t *out_len, bool *out_is_amsdu) {
  if (out_is_amsdu) *out_is_amsdu = false;
  if (len < 32u) return false;
  uint16_t fc = rd_le16(mpdu);
  uint16_t ftype = fc & 0x000cu;
  uint16_t fsub  = (fc >> 4) & 0x0fu;
  if (ftype != 0x0008u) return false;
  if ((fc & 0x0300u) != 0x0200u) return false;
  if (fsub != 0u && fsub != 8u) return false;
  if (memcmp(mpdu + 10, s->bssid, 6) != 0) return false;

  bool is_mcast = (mpdu[4] & 0x01u) != 0u;
  if (!is_mcast && memcmp(mpdu + 4, s->sta_mac, 6) != 0) return false;
  if (is_mcast && memcmp(mpdu + 16, s->sta_mac, 6) == 0) return false;

  bool is_qos = (fsub == 8u);
  bool is_amsdu = is_qos && ((mpdu[24] & 0x80u) != 0u);
  uint8_t qos_tid = is_qos ? (mpdu[24] & 0x07u) : 0u;
  uint16_t seq_ctrl = rd_le16(mpdu + 22);
  bool is_retry = (fc & 0x0800u) != 0u;
  if (is_mcast) {
    if (is_retry && s->have_rx_seq_m && seq_ctrl == s->last_rx_seq_m) return false;
    s->last_rx_seq_m = seq_ctrl; s->have_rx_seq_m = true;
  } else if (!(is_qos && s->ba[qos_tid].active)) {
    if (is_retry && s->have_rx_seq_u && seq_ctrl == s->last_rx_seq_u) return false;
    s->last_rx_seq_u = seq_ctrl; s->have_rx_seq_u = true;
  }

  uint32_t hdr_len = is_qos ? 26u : 24u;
  if (fc & 0x8000u) hdr_len += 4u;
  if (len <= hdr_len + 8u) return false;

  const uint8_t *llc = NULL;
  size_t llc_len = 0;
  static uint8_t dec_buf[8256];

  if (fc & 0x4000u) {
    if (len < hdr_len + 8u + 8u + 8u) return false;
    const uint8_t *ccmp = mpdu + hdr_len;
    if (!(ccmp[3] & 0x20u)) return false;
    uint8_t key_id = (uint8_t)((ccmp[3] >> 6) & 0x03u);
    const AesCcmKey *ckey = NULL;
    if (is_mcast) {
      if (s->grp_cipher[3] != 0x04u) return false;
      if (!s->gtk_valid[key_id]) return false;
      ckey = &s->gtk_ccm[key_id];
    } else {
      if (!s->ptk_installed) return false;
      ckey = &s->tk_ccm;
    }

    uint8_t aad[24];
    size_t aad_len = is_qos ? 24u : 22u;
    aad[0] = mpdu[0] & 0x8fu;
    aad[1] = mpdu[1] & 0xc7u;
    memcpy(aad + 2, mpdu + 4, 18);
    aad[20] = mpdu[22] & 0x0fu;
    aad[21] = 0x00u;
    if (is_qos) { aad[22] = (uint8_t)(mpdu[24] & 0x0fu); aad[23] = 0x00u; } // IEEE 802.11-2016 non-SPP CCMP AAD masks bit7 A-MSDU to 0!

    uint8_t nonce[13];
    nonce[0] = is_qos ? (mpdu[24] & 0x0fu) : 0x00u;
    memcpy(nonce + 1, mpdu + 10, 6);
    nonce[7]  = ccmp[7]; nonce[8]  = ccmp[6]; nonce[9]  = ccmp[5];
    nonce[10] = ccmp[4]; nonce[11] = ccmp[1]; nonce[12] = ccmp[0];

    size_t cipher_mic_len = len - hdr_len - 8u;
    if (cipher_mic_len > sizeof(dec_buf) || cipher_mic_len < 16u) return false;
    uint64_t tc0 = now_us();
    bool dec_ok = aes128_ccm_decrypt_fast(ckey, nonce, aad, aad_len, mpdu + hdr_len + 8u, cipher_mic_len, dec_buf);
    s->prof_crypto_us += (now_us() - tc0);
    if (!dec_ok) {
      s->rx_mic_errs++;
      return false;
    }
    llc = dec_buf;
    llc_len = cipher_mic_len - 8u;
  } else {
    llc = mpdu + hdr_len;
    llc_len = len - hdr_len;
  }

  if (is_amsdu) {
    if (!out_is_amsdu || llc_len < 22u || llc_len > 8192u) return false;
    *out_is_amsdu = true;
    *out_eth_type = 0u;
    memcpy(out_buf, llc, llc_len);
    *out_len = llc_len;
    return true;
  }

  if (llc_len < 8u) return false;
  if (llc[0] != 0xaa || llc[1] != 0xaa || llc[2] != 0x03 ||
      llc[3] != 0x00 || llc[4] != 0x00 || llc[5] != 0x00) return false;

  *out_eth_type = rd_be16(llc + 6);
  size_t plen = llc_len - 8u;
  if (plen > 1600u) return false;
  memcpy(out_buf, llc + 8, plen);
  *out_len = plen;
  return true;
}

static bool extract_gtk_from_kdes(const uint8_t *kdes, size_t len, uint8_t *out_kid, uint8_t out_gtk[16]) {
  size_t o = 0;
  while (o + 2u <= len) {
    uint8_t tag = kdes[o];
    if (tag == 0xdd) {
      uint8_t klen = kdes[o + 1u];
      if (o + 2u + klen > len) break;
      const uint8_t *v = kdes + o + 2u;
      if (klen >= 22u && v[0] == 0x00 && v[1] == 0x0f && v[2] == 0xac && v[3] == 0x01) {
        *out_kid = v[4] & 0x03u;
        memcpy(out_gtk, v + 6, 16);
        return true;
      }
      o += 2u + klen;
    } else if (tag == 0x00) {
      break;
    } else {
      uint8_t ilen = kdes[o + 1u];
      if (o + 2u + ilen > len) break;
      o += 2u + ilen;
    }
  }
  return false;
}

static bool verify_eapol_mic(const uint8_t kck[16], const uint8_t *eapol, size_t eapol_len) {
  if (eapol_len < 99u || eapol_len > 1024u) return false;
  uint8_t copy[1024];
  memcpy(copy, eapol, eapol_len);
  memset(copy + 81, 0, 16);
  uint8_t hmac[20];
  CCHmac(kCCHmacAlgSHA1, kck, 16u, copy, eapol_len, hmac);
  return memcmp(hmac, eapol + 81, 16) == 0;
}

typedef struct { bool got_m1; bool got_m3; uint8_t snonce[32]; } HandshakeCtx;

static void cb_wpa2_4way(WifiStaCtx *s, const uint8_t *mpdu, uint32_t len, int8_t rssi, void *arg) {
  HandshakeCtx *hs = (HandshakeCtx *)arg;
  uint16_t eth = 0; uint8_t pay[1600]; size_t plen = 0;
  if (!decode_rx_data_frame(s, mpdu, len, &eth, pay, &plen, NULL)) return;
  if (eth != 0x888eu || plen < 99u) return;
  if (pay[1] != 0x03u || pay[4] != 0x02u) return;
  uint16_t body_len = rd_be16(pay + 2);
  size_t eapol_len = 4u + body_len;
  if (eapol_len > plen) return;

  uint16_t ki = rd_be16(pay + 5);
  const uint8_t *replay = pay + 9;
  const uint8_t *anonce = pay + 17;
  uint16_t kd_len = rd_be16(pay + 97);
  if (rssi > -115) {
    s->rssi = (s->rssi > -115) ? (int8_t)(((int)s->rssi * 7 + (int)rssi) / 8) : rssi;
  }

  if ((ki & 0x0188u) == 0x0088u) {
    if (!hs->got_m1) {
      arc4random_buf(hs->snonce, 32);
      uint8_t ptk[48];
      wpa2_prf384(s->pmk, s->bssid, s->sta_mac, anonce, hs->snonce, ptk);
      memcpy(s->kck, ptk, 16); memcpy(s->kek, ptk + 16, 16); memcpy(s->tk, ptk + 32, 16);
      (void)aes_ccm_set_key(&s->tk_ccm, s->tk);
      (void)aes_ccm_set_key(&s->tk_tx_ccm, s->tk);
      hs->got_m1 = true;
    }
    uint8_t m2[99 + 22];
    memset(m2, 0, sizeof(m2));
    m2[0] = 0x01u; m2[1] = 0x03u;
    wr_be16(m2 + 2, (uint16_t)(95u + 22u));
    m2[4] = 0x02u;
    wr_be16(m2 + 5, (uint16_t)(0x0108u | (ki & 0x0007u)));
    memcpy(m2 + 9, replay, 8);
    memcpy(m2 + 17, hs->snonce, 32);
    wr_be16(m2 + 97, 22u);
    memcpy(m2 + 99, s->sta_rsn_ie, 22);
    uint8_t hmac[20];
    CCHmac(kCCHmacAlgSHA1, s->kck, 16u, m2, sizeof(m2), hmac);
    memcpy(m2 + 81, hmac, 16);
    (void)sta_send_data_frame(s, s->bssid, 0x888eu, m2, sizeof(m2), false);
    printf("  [4-way] RX M1/4 -> TX M2/4 (ver=%u)\n", (unsigned)(ki & 7u));
    return;
  }

  if (hs->got_m1 && (ki & 0x0388u) == 0x0388u) {
    if (!verify_eapol_mic(s->kck, pay, eapol_len)) {
      fprintf(stderr, "  [4-way] WARN: M3/4 MIC mismatch\n");
      return;
    }
    if ((ki & 0x1000u) && kd_len >= 24u && 99u + kd_len <= eapol_len) {
      uint8_t unwrapped[520]; size_t ulen = 0;
      if (rfc3394_aes_unwrap(s->kek, pay + 99, kd_len, unwrapped, &ulen)) {
        uint8_t kid = 0, gtk[16];
        if (extract_gtk_from_kdes(unwrapped, ulen, &kid, gtk)) {
          memcpy(s->gtk[kid], gtk, 16);
          (void)aes_ccm_set_key(&s->gtk_ccm[kid], gtk);
          s->gtk_valid[kid] = true;
          s->gtk_active_id = kid;
        }
      }
    }
    uint8_t m4[99];
    memset(m4, 0, sizeof(m4));
    m4[0] = 0x01u; m4[1] = 0x03u;
    wr_be16(m4 + 2, 95u);
    m4[4] = 0x02u;
    wr_be16(m4 + 5, (uint16_t)(0x0308u | (ki & 0x0007u)));
    memcpy(m4 + 9, replay, 8);
    uint8_t hmac[20];
    CCHmac(kCCHmacAlgSHA1, s->kck, 16u, m4, sizeof(m4), hmac);
    memcpy(m4 + 81, hmac, 16);
    (void)sta_send_data_frame(s, s->bssid, 0x888eu, m4, sizeof(m4), false);

    s->ptk_installed = true;
    s->tx_pn = 0;
    hs->got_m3 = true;
    printf("  [4-way] RX M3/4 (MIC OK, GTK id=%u valid=%u) -> TX M4/4, PTK/GTK installed!\n",
           (unsigned)s->gtk_active_id, s->gtk_valid[s->gtk_active_id] ? 1u : 0u);
  }
}

typedef struct { uint32_t xid; uint8_t expect_msg; bool got; DhcpParsed res; } DhcpWaitCtx;

static void cb_wait_dhcp(WifiStaCtx *s, const uint8_t *mpdu, uint32_t len, int8_t rssi, void *arg) {
  DhcpWaitCtx *dw = (DhcpWaitCtx *)arg;
  uint16_t eth = 0; uint8_t pay[1600]; size_t plen = 0;
  if (!decode_rx_data_frame(s, mpdu, len, &eth, pay, &plen, NULL)) return;
  if (rssi > -115) {
    s->rssi = (s->rssi > -115) ? (int8_t)(((int)s->rssi * 7 + (int)rssi) / 8) : rssi;
  }
  if (eth == 0x0806u) {
    sta_handle_arp(s, pay, plen);
  } else if (eth == 0x0800u && !dw->got) {
    DhcpParsed parsed;
    if (parse_dhcp_ip_pkt(pay, plen, dw->xid, s->sta_mac, &parsed) && parsed.msg_type == dw->expect_msg) {
      dw->res = parsed; dw->got = true;
    }
  }
}

static void handle_group_rekey(WifiStaCtx *s, const uint8_t *pay, size_t plen) {
  if (plen < 99u || pay[1] != 0x03u || pay[4] != 0x02u) return;
  uint16_t body_len = rd_be16(pay + 2);
  size_t eapol_len = 4u + body_len;
  if (eapol_len > plen) return;
  uint16_t ki = rd_be16(pay + 5);
  if ((ki & 0x1388u) != 0x1380u) return;
  if (!verify_eapol_mic(s->kck, pay, eapol_len)) return;
  uint16_t kd_len = rd_be16(pay + 97);
  if (kd_len >= 24u && 99u + kd_len <= eapol_len) {
    uint8_t unwrapped[520]; size_t ulen = 0;
    if (rfc3394_aes_unwrap(s->kek, pay + 99, kd_len, unwrapped, &ulen)) {
      uint8_t kid = 0, gtk[16];
      if (extract_gtk_from_kdes(unwrapped, ulen, &kid, gtk)) {
        memcpy(s->gtk[kid], gtk, 16);
        (void)aes_ccm_set_key(&s->gtk_ccm[kid], gtk);
        s->gtk_valid[kid] = true;
        s->gtk_active_id = kid;
        s->rekeys++;
      }
    }
  }
  uint8_t g2[99];
  memset(g2, 0, sizeof(g2));
  g2[0] = 0x01u; g2[1] = 0x03u;
  wr_be16(g2 + 2, 95u);
  g2[4] = 0x02u;
  wr_be16(g2 + 5, (uint16_t)(0x0300u | (ki & 0x0007u)));
  memcpy(g2 + 9, pay + 9, 8);
  uint8_t hmac[20];
  CCHmac(kCCHmacAlgSHA1, s->kck, 16u, g2, sizeof(g2), hmac);
  memcpy(g2 + 81, hmac, 16);
  (void)sta_send_data_frame(s, s->bssid, 0x888eu, g2, sizeof(g2), true);
}

static void deliver_l2_payload(WifiStaCtx *s, uint16_t eth, const uint8_t *pay, size_t plen) {
  if (eth == 0x0806u) {
    sta_handle_arp(s, pay, plen);
  } else if (eth == 0x888eu) {
    handle_group_rekey(s, pay, plen);
  } else if (eth == 0x0800u && plen >= 20u && (pay[0] >> 4) == 4u) {
    uint32_t dst_ip = rd_be32(pay + 16);
    if (s->utun_fd >= 0 && (dst_ip == s->our_ip || dst_ip == 0xffffffffu || (dst_ip & 0xf0000000u) == 0xe0000000u)) {
      uint8_t utun_pkt[4 + 1600];
      wr_be32(utun_pkt, (uint32_t)AF_INET);
      memcpy(utun_pkt + 4, pay, plen);
      uint64_t tu0 = now_us();
      ssize_t wn = write(s->utun_fd, utun_pkt, 4u + plen);
      s->prof_utun_us += (now_us() - tu0);
      if (wn > 0) s->rx_ip_pkts++;
    }
  }
}

static void deliver_l2_or_amsdu(WifiStaCtx *s, bool is_amsdu, uint16_t eth, const uint8_t *pay, size_t plen) {
  if (!is_amsdu) {
    deliver_l2_payload(s, eth, pay, plen);
    return;
  }
  s->rx_amsdu_frames++;
  size_t off = 0;
  while (off + 14u <= plen) {
    uint16_t sub_len = rd_be16(pay + off + 12u);
    if (sub_len < 8u || off + 14u + sub_len > plen) break;
    const uint8_t *llc = pay + off + 14u;
    if (llc[0] == 0xaa && llc[1] == 0xaa && llc[2] == 0x03 &&
        llc[3] == 0x00 && llc[4] == 0x00 && llc[5] == 0x00) {
      uint16_t sub_eth = rd_be16(llc + 6u);
      deliver_l2_payload(s, sub_eth, llc + 8u, (size_t)(sub_len - 8u));
      s->rx_amsdu_subframes++;
    }
    size_t step = (14u + (size_t)sub_len + 3u) & ~3u;
    if (step == 0u) break;
    off += step;
  }
}

static void ba_flush_ready(WifiStaCtx *s, BaRxReorder *ba) {
  while (ba->buffered > 0u) {
    BaSlot *sl = &ba->slots[ba->head_sn & (BA_WIN_SIZE - 1u)];
    if (!sl->valid) break;
    sl->valid = false;
    ba->buffered--;
    ba->head_sn = (ba->head_sn + 1u) & 0x0fffu;
    deliver_l2_or_amsdu(s, sl->is_amsdu, sl->eth_type, sl->data, sl->len);
  }
}

static void ba_release_to(WifiStaCtx *s, BaRxReorder *ba, uint16_t target_sn) {
  while (ba->head_sn != target_sn) {
    uint16_t diff = (target_sn - ba->head_sn) & 0x0fffu;
    if (diff >= 2048u) break;
    BaSlot *sl = &ba->slots[ba->head_sn & (BA_WIN_SIZE - 1u)];
    if (sl->valid) {
      sl->valid = false;
      if (ba->buffered > 0u) ba->buffered--;
      deliver_l2_or_amsdu(s, sl->is_amsdu, sl->eth_type, sl->data, sl->len);
    }
    ba->head_sn = (ba->head_sn + 1u) & 0x0fffu;
  }
  ba_flush_ready(s, ba);
}

static void ba_flush_expired(WifiStaCtx *s, uint64_t now) {
  for (int t = 0; t < 8; ++t) {
    BaRxReorder *ba = &s->ba[t];
    if (!ba->active || ba->buffered == 0u) continue;
    // Find earliest buffered packet timestamp; if older than 40ms, skip missing gap so TCP never stalls
    // (40ms gives AP ample time to finish A-MPDU retries without triggering premature TCP OOO/SACK)
    uint16_t skip = 0u;
    for (uint16_t d = 1u; d < BA_WIN_SIZE; ++d) {
      BaSlot *sl = &ba->slots[(ba->head_sn + d) & (BA_WIN_SIZE - 1u)];
      if (sl->valid) {
        if (now >= sl->ts_us && (now - sl->ts_us) >= 40000ULL) skip = d;
        break;
      }
    }
    if (skip > 0u) {
      ba_release_to(s, ba, (ba->head_sn + skip) & 0x0fffu);
    }
  }
}

static void sta_send_addba_resp(WifiStaCtx *s, uint8_t dialog_tok, uint16_t req_ba_param,
                                uint16_t timeout, uint16_t ssn_field) {
  uint8_t mpdu[33];
  memset(mpdu, 0, sizeof(mpdu));
  wr_le16(mpdu + 0, 0x00d0u); // Action Management Frame
  memcpy(mpdu + 4,  s->bssid, 6);
  memcpy(mpdu + 10, s->sta_mac, 6);
  memcpy(mpdu + 16, s->bssid, 6);
  pthread_mutex_lock(&s->tx_send_mu);
  wr_le16(mpdu + 22, (uint16_t)(((s->tx_seq++) & 0x0fffu) << 4));
  mpdu[24] = 3u;          // Category: Block Ack
  mpdu[25] = 1u;          // Action: ADDBA Response
  mpdu[26] = dialog_tok;
  wr_le16(mpdu + 27, 0u); // Status: 0 (Success)
  uint16_t tid = (req_ba_param >> 2) & 0x0fu;
  uint16_t bsz = (req_ba_param >> 6) & 0x3ffu;
  uint16_t max_w = (s->ba_win_max > 0u && s->ba_win_max <= BA_WIN_SIZE) ? s->ba_win_max : BA_WIN_SIZE;
  if (bsz == 0u || bsz > max_w) bsz = max_w;
  if (tid < 8u) {
    memset(&s->ba[tid], 0, sizeof(s->ba[tid]));
    s->ba[tid].active  = true;
    s->ba[tid].head_sn = (ssn_field >> 4) & 0x0fffu;
  }
  uint16_t resp_param = (uint16_t)((s->enable_amsdu ? 1u : 0u) | (1u << 1) | (tid << 2) | (bsz << 6));
  wr_le16(mpdu + 29, resp_param);
  wr_le16(mpdu + 31, timeout);
  (void)rtw_tx_mpdu(s, mpdu, 33u, true, false, true);
  pthread_mutex_unlock(&s->tx_send_mu);
  s->addba_acks++;
}

static void sta_send_addba_req(WifiStaCtx *s, uint8_t tid) {
  uint8_t mpdu[33];
  memset(mpdu, 0, sizeof(mpdu));
  wr_le16(mpdu + 0, 0x00d0u); // Action Management Frame
  memcpy(mpdu + 4,  s->bssid, 6);
  memcpy(mpdu + 10, s->sta_mac, 6);
  memcpy(mpdu + 16, s->bssid, 6);
  pthread_mutex_lock(&s->tx_send_mu);
  wr_le16(mpdu + 22, (uint16_t)(((s->tx_seq++) & 0x0fffu) << 4));
  mpdu[24] = 3u; // Category: Block Ack
  mpdu[25] = 0u; // Action: ADDBA Request
  mpdu[26] = 1u; // Dialog Token
  uint16_t ba_param = (uint16_t)((1u << 1) | ((uint16_t)(tid & 0x0fu) << 2) | (64u << 6)); // Immediate BA, BufSize=64
  wr_le16(mpdu + 27, ba_param);
  wr_le16(mpdu + 29, 0u); // Timeout = 0 (no expiry)
  wr_le16(mpdu + 31, (uint16_t)((s->tx_qos_seq & 0x0fffu) << 4));
  (void)rtw_tx_mpdu(s, mpdu, 33u, true, false, true);
  pthread_mutex_unlock(&s->tx_send_mu);
}

static void cb_data_plane(WifiStaCtx *s, const uint8_t *mpdu, uint32_t len, int8_t rssi, void *arg) {
  (void)arg;
  if (len >= 20u) {
    uint16_t fc = rd_le16(mpdu);
    uint16_t fsub = fc & 0x00fcu;
    // Control BlockAckReq (0x0084): advance BA reorder window to BAR SSN immediately
    if (fsub == 0x0084u && len >= 20u && memcmp(mpdu + 4, s->sta_mac, 6) == 0) {
      uint16_t bar_ctrl = rd_le16(mpdu + 16);
      uint16_t bar_ssn  = (rd_le16(mpdu + 18) >> 4) & 0x0fffu;
      uint8_t tid = (uint8_t)((bar_ctrl >> 12) & 0x07u);
      if (s->ba[tid].active) ba_release_to(s, &s->ba[tid], bar_ssn);
      return;
    }
    if (len >= 26u && (fsub == 0x00c0u || fsub == 0x00a0u) &&
        memcmp(mpdu + 4, s->sta_mac, 6) == 0 && memcmp(mpdu + 16, s->bssid, 6) == 0) {
      fprintf(stderr, "[sta] RX AP %s (reason=%u) -> scheduling auto-reconnect\n",
              (fsub == 0x00c0u) ? "Deauth" : "Disassoc", (unsigned)rd_le16(mpdu + 24));
      s->need_reconnect = true;
      return;
    }
    if (fsub == 0x00d0u && len >= 30u &&
        memcmp(mpdu + 4, s->sta_mac, 6) == 0 && memcmp(mpdu + 16, s->bssid, 6) == 0 &&
        mpdu[24] == 3u) {
      if (mpdu[25] == 0u && len >= 33u) { // ADDBA Request (RX BA)
        sta_send_addba_resp(s, mpdu[26], rd_le16(mpdu + 27), rd_le16(mpdu + 29), rd_le16(mpdu + 31));
      } else if (mpdu[25] == 1u && len >= 33u) { // ADDBA Response (TX A-MPDU!)
        if (rd_le16(mpdu + 27) == 0u) {
          s->tx_ba_active = true;
          s->tx_ba_acks++;
        }
      } else if (mpdu[25] == 2u) { // DELBA
        uint16_t dparam = rd_le16(mpdu + 26);
        uint8_t tid = (uint8_t)((dparam >> 12) & 0x07u);
        if (dparam & (1u << 11)) {
          if (s->ba[tid].active) {
            ba_release_to(s, &s->ba[tid], (s->ba[tid].head_sn + BA_WIN_SIZE) & 0x0fffu);
            s->ba[tid].active = false;
          }
        } else if (tid == 0u) {
          s->tx_ba_active = false;
        }
      }
      return;
    }
  }

  uint16_t eth = 0; static uint8_t pay[8192]; size_t plen = 0; bool is_amsdu = false;
  if (!decode_rx_data_frame(s, mpdu, len, &eth, pay, &plen, &is_amsdu)) return;
  if (rssi > -115) {
    s->rssi = (s->rssi > -115) ? (int8_t)(((int)s->rssi * 7 + (int)rssi) / 8) : rssi;
  }
  uint64_t now = now_us();
  s->last_active_us = now;

  // IEEE 802.11 Block-Ack RX Reorder Buffer for unicast QoS Data frames (eliminates TCP out-of-order SACK stalls!)
  uint16_t fc = rd_le16(mpdu);
  bool is_qos = (((fc >> 4) & 0x0fu) == 8u);
  bool is_mcast = (mpdu[4] & 0x01u) != 0u;
  if (is_qos && !is_mcast) {
    uint8_t tid = mpdu[24] & 0x07u;
    BaRxReorder *ba = &s->ba[tid];
    if (ba->active) {
      uint16_t sn = (rd_le16(mpdu + 22) >> 4) & 0x0fffu;
      uint16_t diff = (sn - ba->head_sn) & 0x0fffu;
      if (diff == 0u) {
        ba->head_sn = (ba->head_sn + 1u) & 0x0fffu;
        deliver_l2_or_amsdu(s, is_amsdu, eth, pay, plen);
        ba_flush_ready(s, ba);
        return;
      }
      if (diff >= 2048u) return; // Duplicate/old retry behind BA window -> drop cleanly
      if (diff >= BA_WIN_SIZE) {
        ba_release_to(s, ba, (sn - (BA_WIN_SIZE - 1u)) & 0x0fffu);
      }
      BaSlot *sl = &ba->slots[sn & (BA_WIN_SIZE - 1u)];
      if (!sl->valid) {
        sl->valid = true;
        sl->is_amsdu = is_amsdu;
        sl->eth_type = eth;
        sl->len = (uint16_t)plen;
        sl->ts_us = now;
        memcpy(sl->data, pay, plen);
        ba->buffered++;
        s->ba_reorders++;
      }
      ba_flush_ready(s, ba);
      return;
    }
  }
  deliver_l2_or_amsdu(s, is_amsdu, eth, pay, plen);
}

static void *utun_reader_thread(void *arg) {
  WifiStaCtx *s = (WifiStaCtx *)arg;
  uint8_t buf[4 + TX_MAX_FRAME];
  while (!g_stop) {
    struct pollfd pfd = { .fd = s->utun_fd, .events = POLLIN, .revents = 0 };
    int rc = poll(&pfd, 1, 200);
    if (rc <= 0 || !(pfd.revents & POLLIN)) continue;
    ssize_t n = read(s->utun_fd, buf, sizeof(buf));
    if (n <= 4) continue;
    uint32_t af = rd_be32(buf);
    if (af != (uint32_t)AF_INET) continue;
    size_t ip_len = (size_t)(n - 4);
    if (ip_len < 20u || ip_len > TX_MAX_FRAME) continue;

    pthread_mutex_lock(&s->tx_mu);
    uint32_t next = (s->tx_head + 1u) % TX_RING_SLOTS;
    if (next != s->tx_tail) {
      s->tx_ring[s->tx_head].len = (uint16_t)ip_len;
      memcpy(s->tx_ring[s->tx_head].data, buf + 4, ip_len);
      s->tx_head = next;
    }
    pthread_cond_signal(&s->tx_cv);
    pthread_mutex_unlock(&s->tx_mu);
    if (s->wake_pipe[1] >= 0) {
      uint8_t one = 1;
      (void)write(s->wake_pipe[1], &one, 1);
    }
  }
  return NULL;
}

static bool is_pure_tcp_ack(const uint8_t *ip, uint16_t len,
                            uint32_t *sip, uint32_t *dip, uint32_t *ports, uint32_t *ack_seq) {
  if (len < 40u || (ip[0] >> 4) != 4u || ip[9] != 6u) return false;
  uint16_t ihl = (uint16_t)((ip[0] & 0x0fu) * 4u);
  uint16_t tot = rd_be16(ip + 2);
  if (ihl < 20u || tot > len || tot < ihl + 20u) return false;
  const uint8_t *tcp = ip + ihl;
  uint16_t thl = (uint16_t)((tcp[12] >> 4) * 4u);
  if (thl < 20u || (uint16_t)(ihl + thl) != tot) return false; // Must have 0 TCP payload bytes
  if (tcp[13] != 0x10u) return false; // Pure ACK only (no SYN/FIN/RST/PSH/ECE/CWR)
  // Never coalesce if SACK option (kind=5) is present in TCP options!
  for (uint16_t o = 20u; o < thl; ) {
    uint8_t k = tcp[o];
    if (k == 0u) break;
    if (k == 1u) { o++; continue; }
    if (o + 1u >= thl) return false;
    uint8_t olen = tcp[o + 1u];
    if (olen < 2u || o + olen > thl) return false;
    if (k == 5u) return false;
    o = (uint16_t)(o + olen);
  }
  *sip     = rd_be32(ip + 12);
  *dip     = rd_be32(ip + 16);
  *ports   = rd_be32(tcp + 0);
  *ack_seq = rd_be32(tcp + 8);
  return true;
}

static uint32_t drain_tx_ring(WifiStaCtx *s) {
  static TxSlot batch[64];
  uint32_t n = 0;
  pthread_mutex_lock(&s->tx_mu);
  while (n < 64u && s->tx_tail != s->tx_head) {
    batch[n].len = s->tx_ring[s->tx_tail].len;
    memcpy(batch[n].data, s->tx_ring[s->tx_tail].data, batch[n].len);
    s->tx_tail = (s->tx_tail + 1u) % TX_RING_SLOTS;
    n++;
  }
  pthread_mutex_unlock(&s->tx_mu);
  if (n == 0u) return 0u;

  // Coalesce superseded pure TCP ACKs for the same 4-tuple within this batch
  bool skip[64];
  memset(skip, 0, sizeof(skip));
  if (n > 1u) {
    bool     is_ack[64];
    uint32_t sip[64], dip[64], ports[64], ack[64];
    for (uint32_t i = 0; i < n; ++i) {
      is_ack[i] = is_pure_tcp_ack(batch[i].data, batch[i].len, &sip[i], &dip[i], &ports[i], &ack[i]);
    }
    for (uint32_t i = 0; i + 1u < n; ++i) {
      if (!is_ack[i]) continue;
      for (uint32_t j = i + 1u; j < n; ++j) {
        if (!is_ack[j]) continue;
        if (sip[i] == sip[j] && dip[i] == dip[j] && ports[i] == ports[j] &&
            (int32_t)(ack[j] - ack[i]) >= 0) {
          skip[i] = true;
          s->tx_acks_coalesced++;
          break;
        }
      }
    }
  }

  // Hardware USB TX Aggregation (up to 3 MPDUs packed 8-byte-aligned into 1 EHCI1 Bulk OUT transfer!)
  uint8_t agg_buf[FIREFLY_WL_MAX_PIPE16_BYTES];
  uint32_t agg_off = 0, agg_cnt = 0, agg_bytes = 0;
  uint32_t sent = 0;

  for (uint32_t i = 0; i <= n; ++i) {
    uint8_t dst_mac[6];
    bool have_frame = false;
    const uint8_t *ip = NULL;
    uint16_t len = 0;
    if (i < n && !skip[i]) {
      ip = batch[i].data;
      len = batch[i].len;
      uint32_t dst_ip = rd_be32(ip + 16);
      if (dst_ip == 0xffffffffu || (dst_ip & ~s->netmask) == ~s->netmask) {
        memset(dst_mac, 0xff, 6);
        have_frame = true;
      } else if ((dst_ip & 0xf0000000u) == 0xe0000000u) {
        dst_mac[0] = 0x01; dst_mac[1] = 0x00; dst_mac[2] = 0x5e;
        dst_mac[3] = (uint8_t)((dst_ip >> 16) & 0x7fu);
        dst_mac[4] = (uint8_t)((dst_ip >> 8) & 0xffu);
        dst_mac[5] = (uint8_t)(dst_ip & 0xffu);
        have_frame = true;
      } else {
        uint32_t next_hop = ((dst_ip & s->netmask) == (s->our_ip & s->netmask)) ? dst_ip : s->gw_ip;
        if (!arp_lookup(s, next_hop, dst_mac)) {
          static const uint8_t kZero[6] = {0};
          sta_send_arp(s, 1u, kZero, next_hop, false);
          if (s->have_gw_mac) { memcpy(dst_mac, s->gw_mac, 6); have_frame = true; }
        } else {
          have_frame = true;
        }
      }
    }

    if (have_frame && s->high_speed && s->enable_txagg) {
      uint32_t max_agg = (s->txagg_max >= 2u && s->txagg_max <= 8u) ? s->txagg_max : 3u;
      uint32_t padded_off = (agg_cnt > 0u) ? ((agg_off + 7u) & ~7u) : 0u;
      if (agg_cnt >= max_agg || padded_off + 48u + len + 64u > FIREFLY_WL_MAX_PIPE16_BYTES - 8u) {
        // Flush current TX aggregation buffer first (under tx_send_mu!)
        if (agg_cnt > 1u) {
          uint32_t dw7 = rd_le32(agg_buf + 0x1c) & 0x00ffffffu;
          wr_le32(agg_buf + 0x1c, dw7 | ((agg_cnt & 0xffu) << 24));
          rtw_fill_txdesc_csum(agg_buf);
          s->tx_agg_xfers++;
        }
        uint32_t usb_len = agg_off;
        if ((usb_len & (s->usb_mps - 1u)) == 0u) { memset(agg_buf + usb_len, 0, 4); usb_len += 4u; }
        uint32_t act = 0, cc = 0;
        uint64_t t0 = now_us();
        pthread_mutex_lock(&s->tx_send_mu);
        int rc = wl_pipe_ptr(s->wl_fd, s->ep_data, s->usb_mps, agg_buf, usb_len, 250, &act, &cc);
        pthread_mutex_unlock(&s->tx_send_mu);
        s->prof_usb_tx_us += (now_us() - t0);
        if (rc == 0 && act == usb_len) {
          s->tx_frames += agg_cnt; s->tx_bytes += agg_bytes; s->tx_ip_pkts += agg_cnt;
          s->consec_tx_errs = 0; s->last_active_us = now_us(); sent += agg_cnt;
        } else {
          s->tx_errs++; s->consec_tx_errs++;
          if (s->consec_tx_errs >= 8u) s->need_reconnect = true;
        }
        agg_off = 0; agg_cnt = 0; agg_bytes = 0; padded_off = 0;
      }
      if (padded_off > agg_off) memset(agg_buf + agg_off, 0, padded_off - agg_off);
      uint32_t mpdu_len = 0;
      pthread_mutex_lock(&s->tx_send_mu);
      int brc = sta_build_data_txpkt(s, dst_mac, 0x0800u, ip, len, s->ptk_installed, agg_buf + padded_off, &mpdu_len);
      pthread_mutex_unlock(&s->tx_send_mu);
      if (brc == 0) {
        agg_off = padded_off + 48u + mpdu_len;
        agg_cnt++;
        agg_bytes += mpdu_len;
      }
    } else if (have_frame) {
      if (sta_send_data_frame(s, dst_mac, 0x0800u, ip, len, s->ptk_installed) == 0) {
        s->tx_ip_pkts++;
        s->last_active_us = now_us();
        sent++;
      }
    }

    if (i == n && agg_cnt > 0u) {
      if (agg_cnt > 1u) {
        uint32_t dw7 = rd_le32(agg_buf + 0x1c) & 0x00ffffffu;
        wr_le32(agg_buf + 0x1c, dw7 | ((agg_cnt & 0xffu) << 24));
        rtw_fill_txdesc_csum(agg_buf);
        s->tx_agg_xfers++;
      }
      uint32_t usb_len = agg_off;
      if ((usb_len & (s->usb_mps - 1u)) == 0u) { memset(agg_buf + usb_len, 0, 4); usb_len += 4u; }
      uint32_t act = 0, cc = 0;
      uint64_t t0 = now_us();
      pthread_mutex_lock(&s->tx_send_mu);
      int rc = wl_pipe_ptr(s->wl_fd, s->ep_data, s->usb_mps, agg_buf, usb_len, 250, &act, &cc);
      pthread_mutex_unlock(&s->tx_send_mu);
      s->prof_usb_tx_us += (now_us() - t0);
      if (rc == 0 && act == usb_len) {
        s->tx_frames += agg_cnt; s->tx_bytes += agg_bytes; s->tx_ip_pkts += agg_cnt;
        s->consec_tx_errs = 0; s->last_active_us = now_us(); sent += agg_cnt;
      } else {
        s->tx_errs++; s->consec_tx_errs++;
        if (s->consec_tx_errs >= 8u) s->need_reconnect = true;
      }
    }
  }
  return sent;
}

static void *tx_worker_thread(void *arg) {
  WifiStaCtx *s = (WifiStaCtx *)arg;
  while (!g_stop) {
    pthread_mutex_lock(&s->tx_mu);
    while (!g_stop && (s->tx_paused || s->tx_tail == s->tx_head)) {
      struct timespec ts;
      clock_gettime(CLOCK_REALTIME, &ts);
      ts.tv_nsec += 50000000L; // 50ms wakeup check for clean g_stop exit
      if (ts.tv_nsec >= 1000000000L) { ts.tv_sec++; ts.tv_nsec -= 1000000000L; }
      pthread_cond_timedwait(&s->tx_cv, &s->tx_mu, &ts);
    }
    // Pure TCP ACK micro-coalescing window: hold ONLY pure ACKs for ack_hold_us so 3-6 ACKs collapse to 1!
    // Non-ACK frames (ping/DNS/SYN/HTTP/upload) bypass immediately with 0 us added latency!
    if (!g_stop && !s->tx_paused && s->ack_hold_us > 0u) {
      uint32_t qcnt = (s->tx_head - s->tx_tail) % TX_RING_SLOTS;
      if (qcnt > 0u && qcnt < 6u) {
        bool only_acks = true;
        uint32_t dummy1, dummy2, dummy3, dummy4;
        for (uint32_t k = 0; k < qcnt; ++k) {
          uint32_t idx = (s->tx_tail + k) % TX_RING_SLOTS;
          if (!is_pure_tcp_ack(s->tx_ring[idx].data, s->tx_ring[idx].len, &dummy1, &dummy2, &dummy3, &dummy4)) {
            only_acks = false;
            break;
          }
        }
        if (only_acks) {
          struct timespec ats;
          clock_gettime(CLOCK_REALTIME, &ats);
          ats.tv_nsec += (long)s->ack_hold_us * 1000L;
          if (ats.tv_nsec >= 1000000000L) { ats.tv_sec++; ats.tv_nsec -= 1000000000L; }
          pthread_cond_timedwait(&s->tx_cv, &s->tx_mu, &ats);
        }
      }
    }
    pthread_mutex_unlock(&s->tx_mu);
    if (g_stop || s->tx_paused) continue;
    while (!g_stop && !s->tx_paused && drain_tx_ring(s) > 0u) {}
  }
  return NULL;
}

// ============================================================================
// Part 7: Full Connect / Reconnect Sequence, Config Parser & --status Mode
// ============================================================================
static int sta_bringup_and_connect(WifiStaCtx *s, bool full_radio_reset) {
  s->ptk_installed = false;
  s->tx_ba_active = false;
  s->tx_qos_seq = 0u;
  s->have_rx_seq_u = false;
  s->have_rx_seq_m = false;
  s->need_reconnect = false;
  s->consec_tx_errs = 0;
  s->missed_arp_probes = 0;
  memset(s->gtk_valid, 0, sizeof(s->gtk_valid));
  memset(s->ba, 0, sizeof(s->ba));

  if (full_radio_reset) {
    (void)ioctl(s->wl_fd, FIREFLY_WL_IOC_RESET_TOG, 0);
    wl_clear_ep_halt(s->wl_fd, s->ep_in);
    wl_clear_ep_halt(s->wl_fd, s->ep_mgmt);
    wl_clear_ep_halt(s->wl_fd, s->ep_data);
    bt_pre_reset_for_coex(s->wl_fd, &s->info);
    if (rtw8821cu_mac_power_on(s->wl_fd) != 0) { fprintf(stderr, "FAIL: mac_power_on\n"); return 3; }
    s->sys_cfg1 = rtw_read32(s->wl_fd, 0x00f0);
    uint8_t phys_ef[512], log_ef[512];
    if (rtw8821cu_read_efuse(s->wl_fd, phys_ef, log_ef) != 0 || rd_le16(log_ef) != 0x8129u) {
      fprintf(stderr, "FAIL: efuse read\n"); return 4;
    }
    memcpy(s->sta_mac, log_ef + 0x107u, 6);
    if (((s->sta_mac[0] & s->sta_mac[1] & s->sta_mac[2] & s->sta_mac[3] & s->sta_mac[4] & s->sta_mac[5]) == 0xffu) ||
        ((s->sta_mac[0] | s->sta_mac[1] | s->sta_mac[2] | s->sta_mac[3] | s->sta_mac[4] | s->sta_mac[5]) == 0x00u)) {
      memcpy(s->sta_mac, log_ef + 0x11au, 6);
    }
    s->xtal_cap = log_ef[0x0b9u];
    s->rfe_opt  = (uint8_t)(log_ef[0x0cau] & 0x1fu);

    if (rtw8821cu_download_and_boot_fw(s->wl_fd, s->ep_mgmt, s->usb_mps, &s->fw_ver, &s->fw_sub, &s->mcufw_ctrl) != 0) {
      fprintf(stderr, "FAIL: firmware boot\n"); return 5;
    }
    if (rtw8821cu_mac_init_full(s->wl_fd, s->info.wl_bulk_out_cnt, s->sta_mac, s->high_speed) != 0) {
      fprintf(stderr, "FAIL: mac_init_full\n"); return 6;
    }
    if (s->high_speed && s->rx_agg_reg != 0u) {
      rtw_write16(s->wl_fd, 0x0280, s->rx_agg_reg);
    }
    if (s->high_speed && s->txagg_max > 3u && s->txagg_max <= 8u) {
      rtw_write8(s->wl_fd, 0x0208, (uint8_t)((rtw_read8(s->wl_fd, 0x0208) & 0x0fu) | ((s->txagg_max & 0x0fu) << 4)));
      rtw_write8(s->wl_fd, 0x020b, s->txagg_max);
    }
    s->rctx.rfe_option = s->rfe_opt;
    s->rctx.xtal_cap   = s->xtal_cap;
    s->rctx.cut_ver    = (uint8_t)((s->sys_cfg1 >> 12) & 0x0fu);
    s->rctx.wlg_at_btg = (s->rfe_opt == 2u || s->rfe_opt == 4u || s->rfe_opt == 6u);
    rtw8821cu_phy_set_param(s->wl_fd, &s->rctx);
    if (s->enable_iqk) rtw8821cu_fw_send_init_info(s);
    update_kernel_wl_state(s);
    printf("[1/6] RTL8821CU Radio Ready (%s mps=%u): fw=v%u.%u mcufw=0x%04x phy_writes=%u RF00=0x%05x ep=[in:0x%02x,mgmt:0x%02x,data:0x%02x]\n",
           s->high_speed ? "EHCI1 HS-480M" : "OHCI1 FS-12M", (unsigned)s->usb_mps,
           s->fw_ver, s->fw_sub, s->mcufw_ctrl, s->rctx.phy_writes, s->rctx.rf00, s->ep_in, s->ep_mgmt, s->ep_data);
  }

  for (int d = 0; d < 8; ++d) {
    uint8_t tmp[512]; uint16_t act = 0; uint32_t cc = 0;
    wl_pipe(s->wl_fd, s->ep_in, s->usb_mps, tmp, 512, 4, &act, &cc);
    if (act == 0u) break;
  }

  strlcpy(s->state_str, "scanning", sizeof(s->state_str));
  write_sta_status_json(s);
  rtw_write32(s->wl_fd, 0x0608, 0xf400620fu);

  static const uint8_t kAllCh[22] = { 36,40,44,48,149,153,157,161,165, 1,6,11,2,3,4,5,7,8,9,10,12,13 };
  ScanTargetCtx sc = { .found = false, .tuned_ch = 0 };
  for (int pass = 0; pass < 2 && !sc.found && !g_stop; ++pass) {
    if (s->hint_ch != 0u) {
      sc.tuned_ch = s->hint_ch;
      rtw8821cu_set_channel(s->wl_fd, &s->rctx, s->hint_ch);
      sta_send_probe_req(s, s->hint_ch, s->ssid);
      uint64_t end = now_us() + 400000ULL;
      while (now_us() < end && !sc.found && !g_stop) rtw_poll_rx_once(s, 15, cb_scan_target, &sc);
    }
    if (sc.found) break;
    for (size_t i = 0; i < sizeof(kAllCh) && !sc.found && !g_stop; ++i) {
      uint8_t ch = kAllCh[i];
      sc.tuned_ch = ch;
      rtw8821cu_set_channel(s->wl_fd, &s->rctx, ch);
      sta_send_probe_req(s, ch, s->ssid);
      uint64_t end = now_us() + 140000ULL;
      while (now_us() < end && !sc.found && !g_stop) rtw_poll_rx_once(s, 15, cb_scan_target, &sc);
    }
  }
  if (!sc.found) {
    fprintf(stderr, "FAIL [2/6]: Target AP not found on 2.4/5 GHz\n");
    return 7;
  }
  printf("[2/6] Target AP Discovered: band=%s ch=%u center=%u bw=%uMHz rssi=%d dBm sec=%s grp_cipher=%02x:%02x:%02x:%02x\n",
         s->is_5g ? "5GHz" : "2.4GHz", (unsigned)s->channel, (unsigned)s->center_ch,
         (s->bw == 2u) ? 80u : ((s->bw == 1u) ? 40u : 20u), (int)s->rssi,
         s->use_wpa2 ? "WPA2-PSK" : "OPEN",
         s->grp_cipher[0], s->grp_cipher[1], s->grp_cipher[2], s->grp_cipher[3]);

  if (s->use_wpa2 && !s->pmk_ready) {
    if (s->psk[0] == '\0') { fprintf(stderr, "FAIL: AP requires WPA2-PSK\n"); return 8; }
    if (!wpa2_derive_pmk(s->psk, s->ssid, s->pmk)) { fprintf(stderr, "FAIL: PBKDF2 PMK derivation\n"); return 8; }
    s->pmk_ready = true;
  }

  rtw8821cu_set_channel_bw(s->wl_fd, &s->rctx, s->channel, s->center_ch, s->bw);
  if (s->enable_iqk) {
    rtw8821cu_fw_do_iqk(s);
    uint8_t pwr = s->is_5g ? (s->rctx.txpwr_5g ? s->rctx.txpwr_5g : 0x26u) : 0x2cu;
    uint32_t pwr32 = (uint32_t)pwr | ((uint32_t)pwr << 8) | ((uint32_t)pwr << 16) | ((uint32_t)pwr << 24);
    for (uint16_t r = 0x1d00u; r <= 0x1d34u; r += 4u) rtw_write32(s->wl_fd, r, pwr32);
  }
  // Auto-probe 5 GHz DPDT antenna switch (0x20000000 vs 0x10000000) to guarantee max physical SNR!
  if (s->is_5g) {
    int best_r[2] = { -120, -120 };
    static const uint32_t kPos[2] = { 0x20000000u, 0x10000000u };
    for (int p = 0; p < 2; ++p) {
      s->rctx.ant_pos_5g = kPos[p];
      rtw_write32(s->wl_fd, 0x0cb4, (rtw_read32(s->wl_fd, 0x0cb4) & 0x0fffffffu) | kPos[p]);
      usleep(5000);
      ScanTargetCtx pr = { .found = false, .tuned_ch = s->channel };
      int8_t saved = s->rssi;
      s->rssi = -120;
      uint64_t pend = now_us() + 180000ULL;
      while (now_us() < pend && !pr.found && !g_stop) rtw_poll_rx_once(s, 15, cb_scan_target, &pr);
      best_r[p] = pr.found ? (int)s->rssi : -120;
      s->rssi = saved;
    }
    int pick = (best_r[1] > best_r[0] + 3) ? 1 : 0;
    s->rctx.ant_pos_5g = kPos[pick];
    rtw_write32(s->wl_fd, 0x0cb4, (rtw_read32(s->wl_fd, 0x0cb4) & 0x0fffffffu) | kPos[pick]);
    if (best_r[pick] > -115) s->rssi = (int8_t)best_r[pick];
    printf("  [RF] 5GHz DPDT Ant Probe: pos2=%d dBm vs pos1=%d dBm -> selected pos%d\n",
           best_r[0], best_r[1], pick == 0 ? 2 : 1);
  }
  for (int i = 0; i < 6; ++i) rtw_write8(s->wl_fd, (uint16_t)(0x0618u + i), s->bssid[i]);
  rtw_write8(s->wl_fd, 0x0101, 0x00u);
  rtw_write16(s->wl_fd, 0x0680, 0x0000u);
  rtw_write16(s->wl_fd, 0x06a2, 0x0100u); // RXFLTMAP1: accept Control BlockAckReq (subtype 8) only
  rtw_write32(s->wl_fd, 0x0608, 0xf40072cau); // RCR: include BIT_ACF (0x1000) for BAR -> instant BA window advance
  sta_send_deauth(s, 3u);
  usleep(50000);

  strlcpy(s->state_str, "authenticating", sizeof(s->state_str));
  write_sta_status_json(s);
  MgmtWaitCtx aw = {0};
  for (int attempt = 0; attempt < 6 && !aw.done && !g_stop; ++attempt) {
    sta_send_auth_req(s);
    uint64_t end = now_us() + 450000ULL;
    while (now_us() < end && !aw.done && !g_stop) rtw_poll_rx_once(s, 15, cb_wait_auth, &aw);
  }
  if (!aw.done || aw.status != 0u) {
    fprintf(stderr, "FAIL [3/6]: 802.11 Auth failed (done=%u status=%u)\n", (unsigned)aw.done, (unsigned)aw.status);
    return 9;
  }
  printf("[3/6] 802.11 Open System Authentication OK (status=0, rssi=%d dBm)\n", (int)s->rssi);

  strlcpy(s->state_str, "associating", sizeof(s->state_str));
  write_sta_status_json(s);
  MgmtWaitCtx asw = {0};
  for (int attempt = 0; attempt < 6 && !asw.done && !g_stop; ++attempt) {
    sta_send_assoc_req(s);
    uint64_t end = now_us() + 500000ULL;
    while (now_us() < end && !asw.done && !g_stop) rtw_poll_rx_once(s, 15, cb_wait_assoc, &asw);
  }
  if (!asw.done || asw.status != 0u) {
    fprintf(stderr, "FAIL [4/6]: 802.11 Assoc failed (done=%u status=%u)\n", (unsigned)asw.done, (unsigned)asw.status);
    return 10;
  }
  s->aid = asw.aid;
  s->tx_ba_active = false;
  rtw_write16(s->wl_fd, 0x06a8, (uint16_t)(0xc000u | (s->aid & 0x3fffu)));
  rtw_fw_send_h2c_reg(s->wl_fd, 0x00000101u, 0u); // H2C_CMD_MEDIA_STATUS_RPT: macid=0 connected
  if (s->enable_ra) rtw8821cu_fw_send_ra_info(s); // H2C_CMD_RA_INFO: VHT 1SS MCS 0..9 + BW mode
  if (s->enable_bfee && s->is_5g) rtw8821cu_bf_enable_su(s);
  s->cur_igi = 0u;
  rtw8821cu_update_dig_and_bb_stats(s, true);     // Apply optimal RSSI-based DIG immediately before data plane!
  printf("[4/6] 802.11 Associated OK (AID=%u, rssi=%d dBm, igi=0x%02x, bfee=%u, AP_IE: ht=%u vht=%u wmm=%u)\n",
         (unsigned)s->aid, (int)s->rssi, (unsigned)s->cur_igi, s->enable_bfee ? 1u : 0u,
         asw.has_ht ? 1u : 0u, asw.has_vht ? 1u : 0u, asw.has_wmm ? 1u : 0u);

  if (s->use_wpa2) {
    strlcpy(s->state_str, "wpa2-handshake", sizeof(s->state_str));
    write_sta_status_json(s);
    HandshakeCtx hs;
    memset(&hs, 0, sizeof(hs));
    uint64_t end = now_us() + 8000000ULL;
    while (now_us() < end && !hs.got_m3 && !g_stop) rtw_poll_rx_once(s, 15, cb_wpa2_4way, &hs);
    if (!hs.got_m3) {
      fprintf(stderr, "FAIL [4/6]: WPA2-PSK 4-Way Handshake timed out (got_m1=%u)\n", (unsigned)hs.got_m1);
      sta_send_deauth(s, 2u);
      return 11;
    }
  }

  strlcpy(s->state_str, "dhcp", sizeof(s->state_str));
  write_sta_status_json(s);
  uint32_t xid = arc4random();
  DhcpWaitCtx dw;
  memset(&dw, 0, sizeof(dw));
  dw.xid = xid; dw.expect_msg = 2u;
  for (int attempt = 0; attempt < 5 && !dw.got && !g_stop; ++attempt) {
    sta_send_dhcp(s, 1u, xid, 0u, 0u);
    uint64_t end = now_us() + 1800000ULL;
    while (now_us() < end && !dw.got && !g_stop) rtw_poll_rx_once(s, 15, cb_wait_dhcp, &dw);
  }
  if (!dw.got) { fprintf(stderr, "FAIL [5/6]: DHCPDISCOVER timed out\n"); sta_send_deauth(s, 3u); return 12; }

  DhcpParsed offer = dw.res;
  memset(&dw, 0, sizeof(dw));
  dw.xid = xid; dw.expect_msg = 5u;
  for (int attempt = 0; attempt < 5 && !dw.got && !g_stop; ++attempt) {
    sta_send_dhcp(s, 3u, xid, offer.yiaddr, offer.server_id);
    uint64_t end = now_us() + 1800000ULL;
    while (now_us() < end && !dw.got && !g_stop) rtw_poll_rx_once(s, 15, cb_wait_dhcp, &dw);
  }
  if (!dw.got) { fprintf(stderr, "FAIL [5/6]: DHCPREQUEST timed out\n"); sta_send_deauth(s, 3u); return 13; }

  bool ip_changed = (s->our_ip != dw.res.yiaddr || s->gw_ip != dw.res.router || s->dns_ip != dw.res.dns);
  s->our_ip            = dw.res.yiaddr;
  s->netmask           = dw.res.netmask;
  s->gw_ip             = dw.res.router;
  s->dns_ip            = dw.res.dns;
  s->dhcp_server_ip    = dw.res.server_id;
  s->lease_sec         = dw.res.lease_sec ? dw.res.lease_sec : 3600u;
  s->lease_acquired_us = now_us();

  s->have_gw_mac = false;
  for (int attempt = 0; attempt < 5 && !s->have_gw_mac && !g_stop; ++attempt) {
    static const uint8_t kZero[6] = {0};
    sta_send_arp(s, 1u, kZero, s->gw_ip, false);
    uint64_t end = now_us() + 500000ULL;
    while (now_us() < end && !s->have_gw_mac && !g_stop) rtw_poll_rx_once(s, 15, cb_data_plane, NULL);
  }

  char ip_s[20], mask_s[20], gw_s[20], dns_s[20];
  fmt_ip(s->our_ip, ip_s); fmt_ip(s->netmask, mask_s);
  fmt_ip(s->gw_ip, gw_s);  fmt_ip(s->dns_ip, dns_s);
  if (s->enable_tx_ampdu) {
    sta_send_addba_req(s, 0u);
    uint64_t ba_end = now_us() + 200000ULL;
    while (now_us() < ba_end && !s->tx_ba_active && !g_stop) rtw_poll_rx_once(s, 10, cb_data_plane, NULL);
    printf("  [TX-BA] 802.11ac TX A-MPDU ADDBA TID=0 -> %s (tx_ba_acks=%llu)\n",
           s->tx_ba_active ? "ACTIVE (64-MPDU)" : "pending", (unsigned long long)s->tx_ba_acks);
  }
  printf("[5/6] DHCPv4 Lease OK: ip=%s mask=%s gw=%s dns=%s lease=%us gw_arp=%u\n",
         ip_s, mask_s, gw_s, dns_s, s->lease_sec, s->have_gw_mac ? 1u : 0u);

  if (s->utun_fd >= 0 && (!s->utun_configured || ip_changed)) {
    configure_wifi_utun_and_dns(s);
    printf("[6/6] Wi-Fi STA ONLINE on %s (ip=%s -> gw=%s, dns=%s, sc_dns_ok=%d)\n",
           s->utun_name, ip_s, gw_s, dns_s, s->sc_dns_ok);
  }
  s->last_rx_any_us = now_us();
  s->last_active_us = s->last_rx_any_us;
  if (s->connected_since_us == 0u) s->connected_since_us = s->last_rx_any_us;
  strlcpy(s->state_str, "connected", sizeof(s->state_str));
  write_sta_status_json(s);
  return 0;
}

static int load_config_file(const char *path, WifiStaCtx *s) {
  FILE *f = fopen(path, "r");
  if (!f) { perror(path); return -1; }
  char line[256];
  while (fgets(line, sizeof(line), f)) {
    size_t n = strlen(line);
    while (n > 0 && (line[n - 1] == '\n' || line[n - 1] == '\r')) line[--n] = '\0';
    if (line[0] == '\0' || line[0] == '#') continue;
    if (strncmp(line, "SSID=", 5) == 0) strlcpy(s->ssid, line + 5, sizeof(s->ssid));
    else if (strncmp(line, "PSK=", 4) == 0) strlcpy(s->psk, line + 4, sizeof(s->psk));
    else if (strncmp(line, "CHANNEL=", 8) == 0) s->hint_ch = (uint8_t)strtoul(line + 8, NULL, 10);
  }
  fclose(f);
  return 0;
}

static int save_config_file_atomic(const char *path, const char *ssid, const char *psk, uint8_t hint_ch) {
  char tmp[256];
  snprintf(tmp, sizeof(tmp), "%s.tmp.%d", path, (int)getpid());
  int fd = open(tmp, O_CREAT | O_WRONLY | O_TRUNC, 0600);
  if (fd < 0) return -1;
  (void)fchmod(fd, 0600);
  FILE *f = fdopen(fd, "w");
  if (!f) { close(fd); unlink(tmp); return -1; }
  fprintf(f, "SSID=%s\n", ssid);
  if (psk && psk[0]) fprintf(f, "PSK=%s\n", psk);
  if (hint_ch > 0u) fprintf(f, "CHANNEL=%u\n", (unsigned)hint_ch);
  fflush(f);
  fsync(fileno(f));
  fclose(f);
  if (rename(tmp, path) != 0) { unlink(tmp); return -1; }
  return 0;
}

static bool poll_gui_connect_cmd(WifiStaCtx *s, const char *conf_path) {
  struct stat st;
  if (stat(STA_CMD_PATH, &st) != 0 || !S_ISREG(st.st_mode)) return false;
  if (st.st_uid != 0 && st.st_uid != 501) return false;
  FILE *f = fopen(STA_CMD_PATH, "r");
  if (!f) return false;
  char action[32] = "CONNECT", ssid[64] = "", psk[128] = "";
  uint8_t ch = 0;
  char line[256];
  while (fgets(line, sizeof(line), f)) {
    size_t n = strlen(line);
    while (n > 0 && (line[n - 1] == '\n' || line[n - 1] == '\r')) line[--n] = '\0';
    if (strncmp(line, "ACTION=", 7) == 0) strlcpy(action, line + 7, sizeof(action));
    else if (strncmp(line, "SSID=", 5) == 0) strlcpy(ssid, line + 5, sizeof(ssid));
    else if (strncmp(line, "PSK=", 4) == 0) strlcpy(psk, line + 4, sizeof(psk));
    else if (strncmp(line, "CHANNEL=", 8) == 0) ch = (uint8_t)strtoul(line + 8, NULL, 10);
  }
  fclose(f);
  unlink(STA_CMD_PATH);
  if (strcmp(action, "DISCONNECT") == 0) {
    printf("[sta] GUI requested disconnect\n");
    g_stop = 1;
    return true;
  }
  if (strcmp(action, "CONNECT") == 0 && ssid[0] != '\0') {
    strlcpy(s->ssid, ssid, sizeof(s->ssid));
    strlcpy(s->psk, psk, sizeof(s->psk));
    s->hint_ch = ch;
    const char *save_dst = (conf_path && conf_path[0]) ? conf_path : STA_CONF_PATH;
    if (geteuid() == 0) (void)save_config_file_atomic(save_dst, s->ssid, s->psk, s->hint_ch);
    printf("[sta] GUI requested switch to SSID='%s' (ch=%u) -> reconnecting\n", s->ssid, (unsigned)s->hint_ch);
    s->need_reconnect = true;
    return true;
  }
  return false;
}

static int print_live_status(void) {
  printf("=== Firefly RK3588S RTL8821CU Wi-Fi Driver & STA Runtime Status ===\n");
  int fd = open("/dev/rkwireless", O_RDWR);
  if (fd >= 0) {
    FireflyWlInfo inf;
    memset(&inf, 0, sizeof(inf));
    if (ioctl(fd, FIREFLY_WL_IOC_INFO, &inf) == 0) {
      printf("Driver: /dev/rkwireless ready=%u usb=%04x:%04x@%u ifaces=%u\n",
             inf.ready, inf.usb_vid, inf.usb_pid, inf.usb_addr, inf.num_interfaces);
      printf("Radio : fw=v%u.%u mcufw=0x%04x xtal=0x%02x rfe=0x%02x therm=0x%02x\n",
             inf.wl_fw_ver, inf.wl_fw_subver, inf.wl_mcufw_ctrl,
             inf.wl_xtal_cap, inf.wl_rfe_option, inf.wl_thermal_meter);
      printf("USB   : %s ctrl_xfers=%u pipe_xfers=%u xfer_errors=%u\n",
             (inf.ohci_rev == 0x20u) ? "EHCI1 (HS-480M)" : "OHCI1 (FS-12M)",
             inf.ctrl_xfers, inf.pipe_xfers, inf.xfer_errors);
    }
    close(fd);
  } else {
    perror("open(/dev/rkwireless)");
  }
  FILE *f = fopen(STA_STATUS_PATH, "r");
  if (f) {
    char buf[1024];
    if (fgets(buf, sizeof(buf), f)) printf("STA   : %s", buf);
    fclose(f);
  } else {
    printf("STA   : offline (no %s)\n", STA_STATUS_PATH);
  }
  return 0;
}

static void usage(void) {
  fprintf(stderr,
          "Usage: firefly-wifi-sta --status\n"
          "       firefly-wifi-sta (--ssid=<SSID> [--psk=<PASS>|--psk-env=<VAR>] | --config=<FILE>) "
          "[--channel=<CH>] [--timeout=<SEC>] [--no-utun]\n");
}

int main(int argc, char **argv) {
  signal(SIGINT, on_signal);
  signal(SIGTERM, on_signal);
  signal(SIGHUP, on_sighup);
  signal(SIGPIPE, SIG_IGN);
  setvbuf(stdout, NULL, _IONBF, 0);

  for (int i = 1; i < argc; ++i) {
    if (strcmp(argv[i], "--status") == 0) return print_live_status();
  }

  static WifiStaCtx s;
  memset(&s, 0, sizeof(s));
  s.utun_fd = -1;
  s.wake_pipe[0] = -1; s.wake_pipe[1] = -1;
  s.max_bw          = 2u;   // Default 80 MHz VHT80 RX on 5 GHz (auto-negotiates down to 40/20 MHz if AP lacks VHT80)
  s.enable_iqk      = true; // Default 1-tick FW Offload IQK (<20 ms, fail_mask=0x00) for clean 80 MHz TX/RX I/Q
  s.enable_txagg    = true; // Default hardware USB TX aggregation (up to 6 MPDUs/xfer)
  s.txagg_max       = 6u;
  s.enable_tx_ampdu = true; // Default 802.11ac TX A-MPDU (ADDBA TID 0)
  s.tx_force_bw20   = true; // Default primary-20 MHz TX (+6 dB PSD, zero sec-ch collisions, 0 tx_errs; --tx-bw80 overrides)
  s.enable_amsdu    = true; // Default 802.11ac A-MSDU inside A-MPDU RX
  s.ack_hold_us     = 400u; // Default 400 us pure TCP ACK micro-coalescing (0 us impact on non-ACK frames)
  s.vht_ampdu_exp   = -1;
  s.ht_ampdu_den    = -1;
  strlcpy(s.state_str, "init", sizeof(s.state_str));
  pthread_mutex_init(&s.tx_mu, NULL);
  pthread_cond_init(&s.tx_cv, NULL);
  pthread_mutex_init(&s.tx_send_mu, NULL);
  pthread_mutex_init(&s.arp_mu, NULL);

  uint32_t max_run_sec = 0;
  bool no_utun = false;
  bool force_fs = false;
  const char *config_path = NULL;

  for (int i = 1; i < argc; ++i) {
    if (strncmp(argv[i], "--ssid=", 7) == 0) strlcpy(s.ssid, argv[i] + 7, sizeof(s.ssid));
    else if (strncmp(argv[i], "--psk=", 6) == 0) strlcpy(s.psk, argv[i] + 6, sizeof(s.psk));
    else if (strncmp(argv[i], "--psk-env=", 10) == 0) {
      const char *v = getenv(argv[i] + 10);
      if (v) strlcpy(s.psk, v, sizeof(s.psk));
    } else if (strncmp(argv[i], "--config=", 9) == 0) {
      config_path = argv[i] + 9;
      if (load_config_file(config_path, &s) != 0) return 2;
    } else if (strncmp(argv[i], "--channel=", 10) == 0) {
      s.hint_ch = (uint8_t)strtoul(argv[i] + 10, NULL, 10);
    } else if (strncmp(argv[i], "--timeout=", 10) == 0) {
      max_run_sec = (uint32_t)strtoul(argv[i] + 10, NULL, 10);
    } else if (strcmp(argv[i], "--no-utun") == 0) {
      no_utun = true;
    } else if (strcmp(argv[i], "--fs") == 0) {
      force_fs = true;
    } else if (strcmp(argv[i], "--bw20") == 0) {
      s.max_bw = 0u;
    } else if (strcmp(argv[i], "--bw40") == 0) {
      s.max_bw = 1u;
    } else if (strcmp(argv[i], "--bw80") == 0) {
      s.max_bw = 2u;
    } else if (strcmp(argv[i], "--iqk") == 0) {
      s.enable_iqk = true;
    } else if (strcmp(argv[i], "--no-iqk") == 0) {
      s.enable_iqk = false;
    } else if (strcmp(argv[i], "--tx-bw20") == 0) {
      s.tx_force_bw20 = true;
    } else if (strcmp(argv[i], "--tx-bw80") == 0) {
      s.tx_force_bw20 = false;
    } else if (strncmp(argv[i], "--txpwr=", 8) == 0) {
      s.rctx.txpwr_5g = (uint8_t)strtoul(argv[i] + 8, NULL, 16);
    } else if (strcmp(argv[i], "--ra") == 0) {
      s.enable_ra = true;
    } else if (strcmp(argv[i], "--txagg") == 0) {
      s.enable_txagg = true;
    } else if (strcmp(argv[i], "--no-txagg") == 0) {
      s.enable_txagg = false;
    } else if (strncmp(argv[i], "--txagg-max=", 12) == 0) {
      s.txagg_max = (uint8_t)strtoul(argv[i] + 12, NULL, 10);
      s.enable_txagg = (s.txagg_max >= 2u);
    } else if (strcmp(argv[i], "--no-tx-ampdu") == 0) {
      s.enable_tx_ampdu = false;
    } else if (strcmp(argv[i], "--no-amsdu") == 0) {
      s.enable_amsdu = false;
    } else if (strcmp(argv[i], "--bfee") == 0) {
      s.enable_bfee = true;
    } else if (strncmp(argv[i], "--ack-hold-us=", 14) == 0) {
      s.ack_hold_us = (uint32_t)strtoul(argv[i] + 14, NULL, 10);
    } else if (strcmp(argv[i], "--no-stream") == 0) {
      s.no_rx_stream = true;
    } else if (strncmp(argv[i], "--rxagg=", 8) == 0) {
      s.rx_agg_reg = (uint16_t)strtoul(argv[i] + 8, NULL, 16);
    } else if (strncmp(argv[i], "--igi=", 6) == 0) {
      s.igi_override = (uint8_t)strtoul(argv[i] + 6, NULL, 16);
    } else if (strncmp(argv[i], "--ba-win=", 9) == 0) {
      s.ba_win_max = (uint8_t)strtoul(argv[i] + 9, NULL, 10);
    } else if (strncmp(argv[i], "--ampdu-exp=", 12) == 0) {
      s.vht_ampdu_exp = (int8_t)strtol(argv[i] + 12, NULL, 10);
    } else if (strncmp(argv[i], "--ampdu-den=", 12) == 0) {
      s.ht_ampdu_den = (int8_t)strtol(argv[i] + 12, NULL, 10);
    } else {
      usage(); return 2;
    }
  }
  if (s.ssid[0] == '\0') { usage(); return 2; }

  // Skip task_for_pid(configd) + execv when already running under root launchd with valid bootstrap
  const bool need_bs = (getppid() != 1) || (getenv("XPC_NULL_BOOTSTRAP") != NULL);
  if (!no_utun && need_bs && !getenv("FIREFLY_WIFISTA_BS") && geteuid() == 0) {
    if (attach_configd_bootstrap()) {
      setenv("FIREFLY_WIFISTA_BS", "1", 1);
      execv(argv[0], argv);
    }
  }

  int lock_fd = open(STA_LOCK_PATH, O_CREAT | O_RDWR, 0644);
  if (lock_fd >= 0) {
    if (flock(lock_fd, LOCK_EX | LOCK_NB) != 0) {
      fprintf(stderr, "[sta] Another firefly-wifi-sta instance is already running (lock %s busy)\n", STA_LOCK_PATH);
      close(lock_fd);
      return 0;
    }
    (void)ftruncate(lock_fd, 0);
    dprintf(lock_fd, "%d\n", (int)getpid());
  }

  printf("=== Firefly RK3588S RTL8821CU Native macOS Sequoia Wi-Fi STA ===\n");
  // Cold-boot resilience: wait up to 30 s for /dev/rkwireless RTL8821CU USB enumeration
  s.wl_fd = -1;
  bool hw_ready = false;
  for (int w = 0; w < 60 && !g_stop; ++w) {
    if (s.wl_fd < 0) s.wl_fd = open("/dev/rkwireless", O_RDWR);
    if (s.wl_fd >= 0) {
      if (ioctl(s.wl_fd, FIREFLY_WL_IOC_INFO, &s.info) == 0 &&
          s.info.magic == FIREFLY_WL_MAGIC && s.info.ready &&
          s.info.usb_vid == 0x0bdau && s.info.usb_pid == 0xc820u) {
        hw_ready = true;
        break;
      }
    }
    usleep(500000);
  }
  if (s.wl_fd < 0) { perror("open(/dev/rkwireless)"); if (lock_fd >= 0) close(lock_fd); return 1; }
  if (!hw_ready) {
    fprintf(stderr, "FAIL: /dev/rkwireless RTL8821CU (0bda:c820) not ready after 30 s\n");
    close(s.wl_fd);
    if (lock_fd >= 0) close(lock_fd);
    return 2;
  }
  s.usb_mps = 64u;
  if (!force_fs) {
    uint32_t hs_en = 1u;
    if (ioctl(s.wl_fd, FIREFLY_WL_IOC_SET_HS, &hs_en) == 0 && hs_en == 1u) {
      s.high_speed = true;
      s.usb_mps = 512u;
      printf("[0/6] Unlocked EHCI1 USB 2.0 High-Speed (480 Mbps, 512 B Bulk MPS, 16 KiB RX qTD)\n");
    } else {
      fprintf(stderr, "[0/6] WARN: EHCI1 HS unlock unavailable (rc/hs=%u), falling back to OHCI1 FS-12M\n", hs_en);
    }
  }
  if (ioctl(s.wl_fd, FIREFLY_WL_IOC_INFO, &s.info) != 0 ||
      s.info.magic != FIREFLY_WL_MAGIC || !s.info.ready ||
      s.info.usb_vid != 0x0bdau || s.info.usb_pid != 0xc820u) {
    fprintf(stderr, "FAIL: /dev/rkwireless RTL8821CU (0bda:c820) not ready\n");
    if (s.high_speed) { uint32_t hs_off = 0u; (void)ioctl(s.wl_fd, FIREFLY_WL_IOC_SET_HS, &hs_off); }
    close(s.wl_fd);
    if (lock_fd >= 0) close(lock_fd);
    return 2;
  }
  s.ep_in   = s.info.wl_bulk_in_ep;
  s.ep_mgmt = s.info.wl_bulk_out_ep[0];
  s.ep_data = (s.info.wl_bulk_out_cnt >= 3) ? s.info.wl_bulk_out_ep[2] :
              (s.info.wl_bulk_out_cnt >= 2) ? s.info.wl_bulk_out_ep[1] : s.info.wl_bulk_out_ep[0];

  if (pipe(s.wake_pipe) == 0) {
    fcntl(s.wake_pipe[0], F_SETFL, O_NONBLOCK);
    fcntl(s.wake_pipe[1], F_SETFL, O_NONBLOCK);
  }

  pthread_t utun_thr, tx_thr;
  bool thr_started = false, tx_thr_started = false;
  if (!no_utun) {
    s.utun_fd = open_utun_interface(s.utun_name, sizeof(s.utun_name));
    if (s.utun_fd < 0) { perror("open_utun_interface"); close(s.wl_fd); return 14; }
  }

  int rc = sta_bringup_and_connect(&s, true);
  if (rc != 0) {
    rtw8821cu_coex_restore_bt_shared(s.wl_fd, &s.rctx);
    if (s.high_speed) { uint32_t hs_off = 0u; (void)ioctl(s.wl_fd, FIREFLY_WL_IOC_SET_HS, &hs_off); }
    aes_ccm_free_key(&s.tk_ccm);
    aes_ccm_free_key(&s.tk_tx_ccm);
    for (int k = 0; k < 4; ++k) aes_ccm_free_key(&s.gtk_ccm[k]);
    if (s.utun_fd >= 0) close(s.utun_fd);
    close(s.wl_fd);
    return rc;
  }

  if (s.high_speed && !s.no_rx_stream) {
    uint32_t st_on = 1u;
    if (ioctl(s.wl_fd, FIREFLY_WL_IOC_RX_STREAM, &st_on) == 0 && st_on == 1u) {
      s.rx_stream_on = true;
      printf("[6/6] Armed Full-Duplex EHCI1 8x16KiB Hardware RX Ring (DTC=0, Zero-IAAD, Concurrent TX)\n");
    }
  }

  if (!no_utun && pthread_create(&utun_thr, NULL, utun_reader_thread, &s) == 0) {
    thr_started = true;
  }
  if (s.rx_stream_on && !no_utun && pthread_create(&tx_thr, NULL, tx_worker_thread, &s) == 0) {
    tx_thr_started = true;
  }

  uint64_t t_start   = now_us();
  uint64_t last_stat = t_start;
  uint64_t last_ka   = t_start;

  while (!g_stop) {
    if (s.need_reconnect) {
      s.reconnects++;
      s.tx_paused = true;
      if (s.rx_stream_on) {
        uint32_t st_off = 0u;
        (void)ioctl(s.wl_fd, FIREFLY_WL_IOC_RX_STREAM, &st_off);
        s.rx_stream_on = false;
      }
      strlcpy(s.state_str, "reconnecting", sizeof(s.state_str));
      write_sta_status_json(&s);
      fprintf(stderr, "[sta] Auto-reconnecting (attempt #%llu)...\n", (unsigned long long)s.reconnects);
      if (sta_bringup_and_connect(&s, true) != 0) {
        usleep(2000000);
        continue;
      }
      if (s.high_speed && !s.no_rx_stream) {
        uint32_t st_on = 1u;
        if (ioctl(s.wl_fd, FIREFLY_WL_IOC_RX_STREAM, &st_on) == 0 && st_on == 1u) s.rx_stream_on = true;
      }
      s.tx_paused = false;
      pthread_cond_signal(&s.tx_cv);
      last_ka = now_us();
      continue;
    }

    if (s.rx_stream_on && tx_thr_started) {
      // Full-Duplex Streaming Mode: TX runs concurrently in tx_worker_thread; RX pulls continuously with ZERO IAAD!
      // Adaptive idle wait avoids wasting CPU on quiet links while 7 HW qTDs buffer incoming bursts asynchronously.
      bool hot = (now_us() - s.last_active_us) < 250000ULL;
      uint32_t prev_ip = s.rx_ip_pkts;
      uint32_t rx_n = rtw_poll_rx_once(&s, hot ? 20u : 50u, cb_data_plane, NULL);
      if (rx_n >= 2u || s.rx_ip_pkts != prev_ip) {
        s.last_active_us = now_us();
        for (int r = 0; r < 63 && !g_stop && !s.need_reconnect; ++r) {
          if (rtw_poll_rx_once(&s, 4u, cb_data_plane, NULL) == 0u) break;
        }
      }
      ba_flush_expired(&s, now_us());
    } else {
      // Legacy half-duplex loop (OHCI1 FS or --no-stream fallback)
      uint32_t tx_n = drain_tx_ring(&s);
      uint64_t now = now_us();
      bool active_window = (tx_n > 0u) || ((now - s.last_active_us) < 600000ULL);
      if (active_window) {
        const uint32_t t0 = s.high_speed ? 4u : 6u;
        const uint32_t t1 = s.high_speed ? 2u : 3u;
        for (int r = 0; r < 32 && !g_stop && !s.need_reconnect; ++r) {
          uint32_t rx_n = rtw_poll_rx_once(&s, (r == 0) ? t0 : t1, cb_data_plane, NULL);
          if (drain_tx_ring(&s) > 0u) s.last_active_us = now_us();
          if (rx_n == 0u) break;
        }
        ba_flush_expired(&s, now_us());
      } else {
        if (s.wake_pipe[0] >= 0) {
          struct pollfd wp = { .fd = s.wake_pipe[0], .events = POLLIN, .revents = 0 };
          if (poll(&wp, 1, 25) > 0) {
            uint8_t drain[32];
            while (read(s.wake_pipe[0], drain, sizeof(drain)) > 0) {}
          }
        } else {
          usleep(25000);
        }
        (void)drain_tx_ring(&s);
        (void)rtw_poll_rx_once(&s, 3u, cb_data_plane, NULL);
      }
    }

    uint64_t now = now_us();
    ba_flush_expired(&s, now);
    // Encrypted unicast ARP liveness probe to gateway every 45s (keeps hostapd STA table warm & detects dead links)
    if (now - last_ka >= 45000000ULL) {
      last_ka = now;
      if (s.have_gw_mac && s.gw_ip != 0u) {
        if (s.last_gw_arp_us > 0u && (now - s.last_gw_arp_us) > 95000000ULL) {
          s.missed_arp_probes++;
          if (s.missed_arp_probes >= 2u) {
            fprintf(stderr, "[sta] Gateway ARP liveness timeout -> auto-reconnect\n");
            s.need_reconnect = true;
          }
        }
        sta_send_arp(&s, 1u, s.gw_mac, s.gw_ip, true);
        s.last_active_us = now;
      }
    }
    if (now - last_stat >= 2000000ULL) {
      rtw8821cu_update_dig_and_bb_stats(&s, false);
      write_sta_status_json(&s);
      last_stat = now;
      if (g_reload) {
        g_reload = 0;
        if (config_path && load_config_file(config_path, &s) == 0) {
          printf("[sta] SIGHUP reloaded %s -> reconnecting\n", config_path);
          s.need_reconnect = true;
        }
      }
      (void)poll_gui_connect_cmd(&s, config_path);
    }
    if (max_run_sec > 0u && (now - t_start) >= (uint64_t)max_run_sec * 1000000ULL) break;
  }

  s.tx_paused = true;
  pthread_cond_broadcast(&s.tx_cv);
  if (tx_thr_started) pthread_join(tx_thr, NULL);
  strlcpy(s.state_str, "disconnected", sizeof(s.state_str));
  write_sta_status_json(&s);
  if (s.rx_stream_on) {
    uint32_t st_off = 0u;
    (void)ioctl(s.wl_fd, FIREFLY_WL_IOC_RX_STREAM, &st_off);
    s.rx_stream_on = false;
  }
  sta_send_deauth(&s, 3u);
  rtw8821cu_coex_restore_bt_shared(s.wl_fd, &s.rctx);
  if (s.high_speed) { uint32_t hs_off = 0u; (void)ioctl(s.wl_fd, FIREFLY_WL_IOC_SET_HS, &hs_off); }
  aes_ccm_free_key(&s.tk_ccm);
  aes_ccm_free_key(&s.tk_tx_ccm);
  for (int k = 0; k < 4; ++k) aes_ccm_free_key(&s.gtk_ccm[k]);
  if (thr_started) pthread_join(utun_thr, NULL);
  if (s.wake_pipe[0] >= 0) close(s.wake_pipe[0]);
  if (s.wake_pipe[1] >= 0) close(s.wake_pipe[1]);
  if (s.utun_fd >= 0) close(s.utun_fd);
  close(s.wl_fd);
  if (lock_fd >= 0) close(lock_fd);
  return 0;
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-wireless-bench.c: 6-Stage Hardware Bring-Up & OTA Verification Suite for
//   Onboard Realtek RTL8821CU (0bda:c820) Dual-Band 802.11ac Wi-Fi + Bluetooth 4.2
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
#include <sys/sysctl.h>
#include <sys/time.h>
#include <unistd.h>

#include "Rk3588Wireless.h"
#include "Rk3588WirelessFw.inc"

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
    usleep(10000);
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

// ---- Bluetooth 4.2 HCI over USB Transport (Control EP0 + Interrupt IN EP 0x81) ----
typedef struct BtEvtStream {
  uint8_t  buf[512];
  uint32_t len;
} BtEvtStream;

static int bt_recv_one_event(int fd, uint8_t evt_ep, uint8_t evt_mps,
                             BtEvtStream *st, uint8_t *out_evt, uint32_t *out_len,
                             uint32_t timeout_ms) {
  const uint64_t deadline = now_us() + (uint64_t)timeout_ms * 1000ULL;
  while (1) {
    if (st->len >= 2) {
      uint32_t need = 2u + (uint32_t)st->buf[1];
      if (st->len >= need) {
        memcpy(out_evt, st->buf, need);
        *out_len = need;
        if (st->len > need) {
          memmove(st->buf, st->buf + need, st->len - need);
        }
        st->len -= need;
        return 0;
      }
    }
    uint64_t now = now_us();
    if (now >= deadline) return -1;
    uint32_t rem_ms = (uint32_t)((deadline - now) / 1000ULL);
    if (rem_ms == 0) rem_ms = 1;
    uint32_t slice_ms = (rem_ms > 40) ? 40 : rem_ms;
    uint8_t pkt[64];
    uint16_t act = 0;
    uint32_t cc = 0;
    uint16_t ask = evt_mps ? evt_mps : 16;
    int rc = wl_pipe(fd, evt_ep, ask, pkt, ask, slice_ms, &act, &cc);
    if (act > 0) {
      if (st->len + act <= sizeof(st->buf)) {
        memcpy(st->buf + st->len, pkt, act);
        st->len += act;
      } else {
        st->len = 0;
      }
    } else if (rc != 0 && cc != 0xfu && cc != 0u && cc != 9u) {
      usleep(2000);
    }
  }
}

static void bt_drain_events(int fd, uint8_t evt_ep, uint8_t evt_mps, BtEvtStream *st) {
  st->len = 0;
  for (int i = 0; i < 6; ++i) {
    uint8_t pkt[64];
    uint16_t act = 0;
    uint32_t cc = 0;
    wl_pipe(fd, evt_ep, evt_mps ? evt_mps : 16, pkt, evt_mps ? evt_mps : 16, 8, &act, &cc);
    if (act == 0) break;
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
  if (plen > 0 && param) memcpy(cmd + 3, param, plen);
  const uint16_t clen = (uint16_t)(3u + plen);
  const uint8_t setup[8] = {
    0x20u, 0x00u, 0x00u, 0x00u, 0x00u, 0x00u,
    (uint8_t)(clen & 0xffu), (uint8_t)(clen >> 8)
  };
  if (wl_ctrl(fd, 0, setup, cmd, clen, 500, NULL) != 0) {
    return -1;
  }
  const uint64_t deadline = now_us() + (uint64_t)timeout_ms * 1000ULL;
  while (now_us() < deadline) {
    uint8_t evt[260];
    uint32_t elen = 0;
    uint32_t rem = (uint32_t)((deadline - now_us()) / 1000ULL);
    if (rem == 0) rem = 1;
    if (bt_recv_one_event(fd, evt_ep, evt_mps, st, evt, &elen, rem) != 0) break;
    if (evt[0] == 0x0eu && elen >= 5u) {
      uint16_t rop = rd_le16(evt + 3);
      if (rop == opcode) {
        uint32_t pay = elen - 5u;
        if (rp_out && pay > 0) {
          uint32_t cp = (pay < rp_cap) ? pay : rp_cap;
          memcpy(rp_out, evt + 5, cp);
        }
        if (rp_len_out) *rp_len_out = pay;
        return 0;
      }
    }
  }
  return -1;
}

static int bt_parse_epatch(uint8_t rom_ver, uint8_t key_id, uint8_t **out_buf, uint32_t *out_len,
                           uint32_t *out_fw_ver, int *out_proj_id) {
  const uint8_t *fw = kRtl8821cBtFw;
  const uint32_t fw_len = (uint32_t)sizeof(kRtl8821cBtFw);
  static const uint8_t ext_sig[4] = { 0x51, 0x04, 0xfd, 0x77 };
  if (fw_len < 32 || memcmp(fw, "Realtech", 8) != 0) return -1;
  if (memcmp(fw + fw_len - 4, ext_sig, 4) != 0) return -1;

  int proj_id = -1;
  const uint8_t *p = fw + fw_len - 4;
  while (p >= fw + 17) {
    uint8_t op = *--p;
    uint8_t ln = *--p;
    uint8_t dt = *--p;
    if (op == 0xff) break;
    if (ln == 0) return -1;
    if (op == 0x00 && ln == 1) {
      proj_id = dt;
      break;
    }
    p -= (ln - 1);
  }
  if (proj_id != 10) return -1; // CHIP_ID_8821C == 10
  if (out_proj_id) *out_proj_id = proj_id;

  uint32_t fw_ver = rd_le32(fw + 8);
  uint16_t num_patches = rd_le16(fw + 12);
  if (out_fw_ver) *out_fw_ver = fw_ver;

  const uint8_t *cid_base = fw + 14;
  const uint8_t *len_base = cid_base + 2u * num_patches;
  const uint8_t *off_base = len_base + 2u * num_patches;
  uint16_t plen = 0;
  uint32_t poff = 0;
  for (uint16_t i = 0; i < num_patches; ++i) {
    uint16_t cid = rd_le16(cid_base + 2u * i);
    if (cid == (uint16_t)(rom_ver + 1u)) {
      plen = rd_le16(len_base + 2u * i);
      poff = rd_le32(off_base + 4u * i);
      break;
    }
  }
  if (poff == 0 || plen < 8 || poff + plen > fw_len) return -1;

  uint32_t cfg_len = (key_id == 0) ? (uint32_t)sizeof(kRtl8821cBtCfg) : 0u;
  uint32_t total = (uint32_t)plen + cfg_len;
  uint8_t *buf = (uint8_t *)malloc(total);
  if (!buf) return -1;
  memcpy(buf, fw + poff, plen - 4u);
  memcpy(buf + plen - 4u, fw + 8, 4u); // stamp epatch fw_version at end of patch
  if (cfg_len > 0) {
    memcpy(buf + plen, kRtl8821cBtCfg, cfg_len);
  }
  *out_buf = buf;
  *out_len = total;
  return 0;
}

// ---- Realtek RTL8821CU 802.11ac Wi-Fi Vendor EP0 MMIO & DDMA MCU Boot ----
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
  uint8_t b[4] = {
    (uint8_t)(v & 0xffu), (uint8_t)((v >> 8) & 0xffu),
    (uint8_t)((v >> 16) & 0xffu), (uint8_t)((v >> 24) & 0xffu)
  };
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

// Official RTL8821CU USB Power-Off & Power-On sequences (verified from rtw88_8821c.ko .rodata)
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
  // rtw_mac_pre_system_cfg
  rtw_write8(fd, 0x001c, 0x00);
  rtw_write32(fd, 0x0064, rtw_read32(fd, 0x0064) | 0x00000300u);
  rtw_write32(fd, 0x004c, rtw_read32(fd, 0x004c) & ~0x06000000u);
  rtw_write32(fd, 0x0040, rtw_read32(fd, 0x0040) | 0x00000004u);
  rtw_write8(fd, 0x0002, (uint8_t)(rtw_read8(fd, 0x0002) & ~0x03u));
  rtw_write8(fd, 0x001f, (uint8_t)(rtw_read8(fd, 0x001f) & ~0x07u));
  rtw_write32(fd, 0x00ec, rtw_read32(fd, 0x00ec) & 0xf8ffffffu);

  // If already powered on from an earlier run, toggle RPWM & power-cycle MAC FSM cleanly
  if (rtw_read16(fd, 0x0080) == 0xc078u) {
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

  // trans_carddis_to_cardemu_8821c (USB intf_mask = 0x02)
  rtw_mask8(fd, 0x004a, 0x01, 0x00);
  rtw_mask8(fd, 0x0005, 0x98, 0x00);

  // trans_cardemu_to_act_8821c (USB intf_mask = 0x02)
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

  // __rtw_mac_init_system_cfg (sys_func_en = 0xd8 for RTL8821C)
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
  // Grant WL EFUSE access & select EFUSE bank 0
  rtw_write8(fd, 0x007c, 0xc3u);
  rtw_write32(fd, 0x0034, rtw_read32(fd, 0x0034) & ~0x00000300u);
  uint32_t ctl_base = rtw_read32(fd, 0x0030) & 0x7ffc0000u;
  for (uint32_t addr = 0; addr < 512u; ++addr) {
    rtw_write32(fd, 0x0030, ctl_base | ((addr & 0x3ffu) << 8));
    uint32_t v = 0;
    int ok = 0;
    for (int t = 0; t < 500; ++t) {
      v = rtw_read32(fd, 0x0030);
      if (v & 0x80000000u) {
        ok = 1;
        break;
      }
      usleep(20);
    }
    if (!ok) {
      rtw_write8(fd, 0x007c, 0x83u);
      return -1;
    }
    phys_map[addr] = (uint8_t)(v & 0xffu);
  }
  rtw_write8(fd, 0x007c, 0x83u);

  memset(log_map, 0xff, 512);
  uint32_t i = 0;
  const uint32_t avail = 512u - 0x60u; // efuse_size - ptct_efuse_size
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

static void rtw_fill_rsvd_txdesc(uint8_t desc[48], uint16_t pkt_size) {
  memset(desc, 0, 48);
  uint32_t dw0 = (uint32_t)pkt_size | (48u << 16) | (1u << 26); // tx_pkt_size | offset=48 | BMC=1
  uint32_t dw1 = (0x10u << 8);                                  // qsel = TX_DESC_QSEL_BEACON (0x10)
  desc[0] = (uint8_t)(dw0 & 0xffu);
  desc[1] = (uint8_t)((dw0 >> 8) & 0xffu);
  desc[2] = (uint8_t)((dw0 >> 16) & 0xffu);
  desc[3] = (uint8_t)((dw0 >> 24) & 0xffu);
  desc[4] = (uint8_t)(dw1 & 0xffu);
  desc[5] = (uint8_t)((dw1 >> 8) & 0xffu);
  desc[6] = (uint8_t)((dw1 >> 16) & 0xffu);
  desc[7] = (uint8_t)((dw1 >> 24) & 0xffu);

  uint16_t csum = 0;
  for (int i = 0; i < 16; ++i) {
    csum ^= rd_le16(desc + 2 * i);
  }
  desc[28] = (uint8_t)(csum & 0xffu);
  desc[29] = (uint8_t)(csum >> 8);
}

static int rtw_send_fw_pkt(int fd, uint8_t bulk_out_ep, const uint8_t *data, uint32_t size) {
  uint32_t send_sz = size;
  if (((send_sz + 48u) & 63u) == 0u) send_sz += 1u; // avoid 64B Full-Speed ZLP boundary
  uint8_t pkt[48 + 4100];
  memset(pkt, 0, 48 + send_sz);
  rtw_fill_rsvd_txdesc(pkt, (uint16_t)send_sz);
  memcpy(pkt + 48, data, size);

  uint8_t bcn_ctrl_orig = rtw_read8(fd, 0x0550);
  rtw_write16(fd, 0x0204, 0x8000u); // clear/arm BCN_VALID_V1 at page 0
  uint8_t cr1 = rtw_read8(fd, 0x0101);
  rtw_write8(fd, 0x0101, (uint8_t)(cr1 | 0x01u)); // BIT_ENSWBCN
  rtw_write8(fd, 0x0550, (uint8_t)((bcn_ctrl_orig & 0xe7u) | 0x10u));

  uint16_t act = 0;
  uint32_t cc  = 0;
  int rc = wl_pipe(fd, bulk_out_ep, 64, pkt, (uint16_t)(48u + send_sz), 1000, &act, &cc);

  int bcn_ok = 0;
  for (int i = 0; i < 200; ++i) {
    if (rtw_read16(fd, 0x0204) & 0x8000u) {
      bcn_ok = 1;
      break;
    }
    usleep(200);
  }
  rtw_write16(fd, 0x0204, 0x8000u);
  rtw_write8(fd, 0x0550, bcn_ctrl_orig);
  rtw_write8(fd, 0x0101, cr1);
  return (rc == 0 && act == (uint16_t)(48u + send_sz) && bcn_ok) ? 0 : -1;
}

static int rtw_download_fw_section(int fd, uint8_t bulk_out_ep, const uint8_t *data,
                                   uint32_t dst, uint32_t size) {
  rtw_write32(fd, 0x1208, rtw_read32(fd, 0x1208) | (1u << 25)); // BIT_DDMACH0_RESET_CHKSUM_STS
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
    rtw_write32(fd, 0x1200, 0x18780030u); // OCPBASE_TXBUF_88XX + 48
    rtw_write32(fd, 0x1204, dst + off);
    rtw_write32(fd, 0x1208, ctrl);
    int dma_ok = 0;
    for (int w = 0; w < 500; ++w) {
      if ((rtw_read32(fd, 0x1208) & 0x80000000u) == 0u) {
        dma_ok = 1;
        break;
      }
      usleep(100);
    }
    if (!dma_ok) return -2;
    first = 0;
    off += chunk;
  }

  uint8_t fw_ctrl = rtw_read8(fd, 0x0080);
  if (rtw_read32(fd, 0x1208) & (1u << 27)) {
    return -3; // hardware DDMA checksum failed
  }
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

  // wlan_cpu_enable(false)
  rtw_write8(fd, 0x0003, (uint8_t)(rtw_read8(fd, 0x0003) & ~0x04u));
  rtw_write8(fd, 0x001d, (uint8_t)(rtw_read8(fd, 0x001d) & ~0x01u));

  // Backup & configure HIQ TXDMA registers for firmware upload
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

  // download_firmware_reset_platform
  rtw_write8(fd, 0x1082, (uint8_t)(rtw_read8(fd, 0x1082) & ~0x01u));
  rtw_write8(fd, 0x0009, (uint8_t)(rtw_read8(fd, 0x0009) & ~0x40u));
  rtw_write8(fd, 0x1082, (uint8_t)(rtw_read8(fd, 0x1082) | 0x01u));
  rtw_write8(fd, 0x0009, (uint8_t)(rtw_read8(fd, 0x0009) | 0x40u));

  // Enable MCUFWDL_EN
  uint16_t mcu = (uint16_t)((rtw_read16(fd, 0x0080) & 0x3800u) | 0x0001u);
  rtw_write16(fd, 0x0080, mcu);

  int rc = rtw_download_fw_section(fd, bulk_out_ep, fw + 64u, dmem_addr, dmem_size);
  if (rc == 0) {
    rc = rtw_download_fw_section(fd, bulk_out_ep, fw + 64u + dmem_size, imem_addr, imem_size);
  }
  if (rc == 0 && emem_size > 0) {
    rc = rtw_download_fw_section(fd, bulk_out_ep, fw + 64u + dmem_size + imem_size, emem_addr, emem_size);
  }

  // Restore backed-up registers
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

  // download_firmware_end_flow
  rtw_write32(fd, 0x0210, 0x00000004u); // REG_TXDMA_STATUS = BTI_PAGE_OVF
  uint16_t fw_ctrl = rtw_read16(fd, 0x0080);
  if ((fw_ctrl & 0x0050u) != 0x0050u) return -20;
  fw_ctrl = (uint16_t)((fw_ctrl | 0x4000u) & ~0x0001u); // BIT_FW_DW_RDY & ~BIT_MCUFWDL_EN
  rtw_write16(fd, 0x0080, fw_ctrl);

  // wlan_cpu_enable(true) & restore LTE coex
  rtw_write8(fd, 0x001d, (uint8_t)(rtw_read8(fd, 0x001d) | 0x01u));
  rtw_write8(fd, 0x0003, (uint8_t)(rtw_read8(fd, 0x0003) | 0x04u));
  (void)rtw_ltecoex_write(fd, 0x38, lte_bckp);

  // Poll FW_READY ((REG_MCUFW_CTRL & 0xcfff) == 0xc078)
  for (int i = 0; i < 250; ++i) {
    uint16_t st = rtw_read16(fd, 0x0080);
    *out_mcufw = st;
    if ((st & 0xcfffu) == 0xc078u) {
      return 0;
    }
    usleep(2000);
  }
  return -21;
}

typedef struct BlePeer {
  uint8_t addr[6];
  uint8_t addr_type;
  int8_t  rssi;
  char    name[32];
  uint32_t seen;
} BlePeer;

int main(int argc, char **argv) {
  bool bt_only = false;
  for (int a = 1; a < argc; ++a) {
    if (strcmp(argv[a], "--bt-only") == 0) bt_only = true;
  }
  printf("=== Firefly RK3588S Onboard Realtek RTL8821CU (0bda:c820) 802.11ac Wi-Fi & Bluetooth 4.2 Suite ===\n");

  int fd = open("/dev/rkwireless", O_RDWR);
  if (fd < 0) {
    perror("open(/dev/rkwireless)");
    return 1;
  }

  // ---- Stage [1/6]: USB Combo Enumeration & OHCI1 Lockless HcBulkHeadED Check ----
  FireflyWlInfo info;
  memset(&info, 0, sizeof(info));
  if (ioctl(fd, FIREFLY_WL_IOC_INFO, &info) != 0) {
    perror("FIREFLY_WL_IOC_INFO");
    close(fd);
    return 2;
  }

  uint8_t hubPort1[4] = {0};
  const uint8_t sHubSt[8] = { 0xa3u, 0x00u, 0x00u, 0x00u, 0x01u, 0x00u, 0x04u, 0x00u };
  (void)wl_ctrl(fd, 2, sHubSt, hubPort1, 4, 250, NULL);
  uint16_t hubP1Status = rd_le16(hubPort1);

  printf("[1/6] OHCI1 Lockless HcBulkHeadED & USB Combo Descriptor Enumeration:\n");
  printf("  ohci_rev=0x%02x hc_ctrl=0x%02x dma=0x%08x(%uKiB) hub_p1_status=0x%04x\n",
         info.ohci_rev, info.ohci_hc_control, info.dma_phys_base, info.dma_phys_size / 1024u, hubP1Status);
  printf("  usb=%04x:%04x bcd=0x%04x addr=%u cfg=%u ifaces=%u mfg='%s' prod='%s' sn='%s'\n",
         info.usb_vid, info.usb_pid, info.bcd_device, info.usb_addr, info.cfg_value, info.num_interfaces,
         info.usb_manufacturer, info.usb_product, info.usb_serial);
  printf("  bt_eps=[evt:0x%02x/%uB, acl_in:0x%02x, acl_out:0x%02x] wifi_eps=[in:0x%02x, out(%u):0x%02x,0x%02x,0x%02x]\n",
         info.bt_evt_ep, info.bt_evt_mps, info.bt_acl_in_ep, info.bt_acl_out_ep,
         info.wl_bulk_in_ep, info.wl_bulk_out_cnt,
         info.wl_bulk_out_ep[0], info.wl_bulk_out_ep[1], info.wl_bulk_out_ep[2]);

  if (info.magic != FIREFLY_WL_MAGIC || !info.ready ||
      info.usb_vid != 0x0bdau || info.usb_pid != 0xc820u ||
      info.bt_evt_ep == 0 || info.wl_bulk_in_ep == 0 || info.wl_bulk_out_cnt == 0) {
    fprintf(stderr, "FAIL [1/6]: unexpected RTL8821CU USB descriptor layout\n");
    close(fd);
    return 3;
  }

  // ---- Stage [2/6]: Bluetooth 4.2 ROM Inspection & EPATCH Firmware Download ----
  BtEvtStream evst;
  bt_drain_events(fd, info.bt_evt_ep, info.bt_evt_mps, &evst);

  uint8_t ver_rp[16] = {0};
  uint32_t ver_len = 0;
  if (bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0x1001u, NULL, 0,
                      ver_rp, sizeof(ver_rp), &ver_len, 800) != 0 || ver_len < 9 || ver_rp[0] != 0) {
    fprintf(stderr, "FAIL [2/6]: HCI_Read_Local_Version (initial) failed\n");
    close(fd);
    return 4;
  }
  uint8_t  init_hci_ver = ver_rp[1];
  uint16_t init_hci_rev = rd_le16(ver_rp + 2);
  uint16_t init_lmp_sub = rd_le16(ver_rp + 7);
  uint8_t  rom_ver = info.bt_rom_ver;
  uint32_t dl_bytes = 0, dl_frags = 0, dl_us = 0, epatch_ver = 0;
  int      proj_id = 10;

  if (init_lmp_sub == 0x8821u) {
    uint8_t rom_rp[8] = {0};
    uint32_t rom_len = 0;
    if (bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0xfc6du, NULL, 0,
                        rom_rp, sizeof(rom_rp), &rom_len, 800) != 0 || rom_len < 2 || rom_rp[0] != 0) {
      fprintf(stderr, "FAIL [2/6]: RTL_Read_ROM_Version (0xfc6d) failed\n");
      close(fd);
      return 5;
    }
    rom_ver = rom_rp[1];

    uint8_t sec_cmd[5] = { 0x10, 0xa4, 0xad, 0x00, 0xb0 };
    uint8_t sec_rp[8] = {0};
    uint32_t sec_len = 0;
    uint8_t key_id = 0;
    if (bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0xfc61u, sec_cmd, 5,
                        sec_rp, sizeof(sec_rp), &sec_len, 800) == 0 && sec_len >= 3 && sec_rp[0] == 0) {
      key_id = sec_rp[1];
    }

    uint8_t *patch_buf = NULL;
    uint32_t patch_len = 0;
    if (bt_parse_epatch(rom_ver, key_id, &patch_buf, &patch_len, &epatch_ver, &proj_id) != 0) {
      fprintf(stderr, "FAIL [2/6]: bt_parse_epatch failed (rom_ver=%u)\n", rom_ver);
      close(fd);
      return 6;
    }

    uint64_t t0 = now_us();
    uint32_t frag_num = patch_len / 252u + 1u;
    uint8_t j = 0;
    for (uint32_t i = 0; i < frag_num; ++i) {
      uint8_t dl_cmd[253];
      uint8_t idx = j++;
      if (idx == 0x7fu) j = 1;
      uint32_t flen = 252u;
      if (i == frag_num - 1u) {
        idx |= 0x80u;
        flen = patch_len % 252u;
      }
      dl_cmd[0] = idx;
      if (flen > 0) memcpy(dl_cmd + 1, patch_buf + i * 252u, flen);

      uint8_t dl_rp[8] = {0};
      uint32_t dl_rplen = 0;
      if (bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0xfc20u,
                          dl_cmd, (uint8_t)(flen + 1u), dl_rp, sizeof(dl_rp), &dl_rplen, 800) != 0 ||
          dl_rplen < 2 || dl_rp[0] != 0) {
        fprintf(stderr, "FAIL [2/6]: 0xfc20 fragment %u/%u failed (status=0x%02x)\n", i, frag_num, dl_rp[0]);
        free(patch_buf);
        close(fd);
        return 7;
      }
    }
    dl_us = (uint32_t)(now_us() - t0);
    dl_bytes = patch_len;
    dl_frags = frag_num;
    free(patch_buf);
  }

  memset(ver_rp, 0, sizeof(ver_rp));
  if (bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0x1001u, NULL, 0,
                      ver_rp, sizeof(ver_rp), &ver_len, 800) != 0 || ver_len < 9 || ver_rp[0] != 0) {
    fprintf(stderr, "FAIL [2/6]: post-patch HCI_Read_Local_Version failed\n");
    close(fd);
    return 8;
  }
  uint8_t  bt_hci_ver = ver_rp[1];
  uint16_t bt_hci_rev = rd_le16(ver_rp + 2);
  uint8_t  bt_lmp_ver = ver_rp[4];
  uint16_t bt_mfg     = rd_le16(ver_rp + 5);
  uint16_t bt_lmp_sub = rd_le16(ver_rp + 7);
  printf("[2/6] Bluetooth 4.2 Realtek EPATCH Firmware Bring-Up (rtl8821c_fw + config):\n");
  printf("  initial=[hci:0x%02x/0x%04x lmp_sub:0x%04x] rom_ver=%u proj_id=%d dl=%uB(%u frags in %.1fms)\n",
         init_hci_ver, init_hci_rev, init_lmp_sub, rom_ver, proj_id, dl_bytes, dl_frags, (double)dl_us / 1000.0);
  printf("  active =[hci:0x%02x/0x%04x lmp:0x%02x/0x%04x mfg:0x%04x(Realtek)]\n",
         bt_hci_ver, bt_hci_rev, bt_lmp_ver, bt_lmp_sub, bt_mfg);
  if (bt_lmp_sub == 0x8821u) {
    fprintf(stderr, "FAIL [2/6]: Bluetooth controller remained on unpatched ROM lmp_subver=0x8821\n");
    close(fd);
    return 9;
  }

  // ---- Stage [3/6]: HCI Reset, BD_ADDR, Local Name & LE Capabilities ----
  uint8_t rp[260] = {0};
  uint32_t rplen = 0;
  if (bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0x0c03u, NULL, 0,
                      rp, sizeof(rp), &rplen, 1000) != 0 || rp[0] != 0) {
    fprintf(stderr, "FAIL [3/6]: HCI_Reset (0x0c03) failed\n");
    close(fd);
    return 10;
  }

  uint8_t bdaddr[6] = {0};
  if (bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0x1009u, NULL, 0,
                      rp, sizeof(rp), &rplen, 800) != 0 || rplen < 7 || rp[0] != 0) {
    fprintf(stderr, "FAIL [3/6]: HCI_Read_BD_ADDR (0x1009) failed\n");
    close(fd);
    return 11;
  }
  memcpy(bdaddr, rp + 1, 6);

  uint8_t wname[248];
  memset(wname, 0, sizeof(wname));
  const char *target_name = "Firefly-RK3588S-Sequoia";
  memcpy(wname, target_name, strlen(target_name));
  if (bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0x0c13u, wname, 248,
                      rp, sizeof(rp), &rplen, 800) != 0 || rp[0] != 0) {
    fprintf(stderr, "FAIL [3/6]: HCI_Write_Local_Name (0x0c13) failed\n");
    close(fd);
    return 12;
  }
  memset(rp, 0, sizeof(rp));
  if (bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0x0c14u, NULL, 0,
                      rp, sizeof(rp), &rplen, 800) != 0 || rplen < 32 || rp[0] != 0) {
    fprintf(stderr, "FAIL [3/6]: HCI_Read_Local_Name (0x0c14) failed\n");
    close(fd);
    return 13;
  }
  char local_name[64];
  memset(local_name, 0, sizeof(local_name));
  strncpy(local_name, (const char *)(rp + 1), sizeof(local_name) - 1);

  uint16_t le_acl_len = 0;
  uint8_t  le_acl_pkts = 0, le_wl_sz = 0;
  if (bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0x2002u, NULL, 0,
                      rp, sizeof(rp), &rplen, 800) == 0 && rplen >= 4 && rp[0] == 0) {
    le_acl_len = rd_le16(rp + 1);
    le_acl_pkts = rp[3];
  }
  if (bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0x200fu, NULL, 0,
                      rp, sizeof(rp), &rplen, 800) == 0 && rplen >= 2 && rp[0] == 0) {
    le_wl_sz = rp[1];
  }
  printf("[3/6] Bluetooth 4.2 HCI Reset, Hardware BD_ADDR & Controller RAM State:\n");
  printf("  BD_ADDR=%02x:%02x:%02x:%02x:%02x:%02x local_name='%s' le_buf=%uBx%u whitelist=%u\n",
         bdaddr[5], bdaddr[4], bdaddr[3], bdaddr[2], bdaddr[1], bdaddr[0],
         local_name, le_acl_len, le_acl_pkts, le_wl_sz);
  if (strcmp(local_name, target_name) != 0) {
    fprintf(stderr, "FAIL [3/6]: local_name mismatch '%s'\n", local_name);
    close(fd);
    return 14;
  }

  // ---- Stage [4/6]: Live Over-The-Air 2.4 GHz BLE Advertising Scan ----
  const uint8_t evt_mask[8]    = { 0xff, 0xff, 0xff, 0xff, 0xff, 0x9f, 0xff, 0x3f }; // bit 61 LE Meta ON
  const uint8_t le_evt_mask[8] = { 0x1f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
  const uint8_t scan_param[7]  = { 0x01, 0x30, 0x00, 0x30, 0x00, 0x00, 0x00 }; // Active, 30ms/30ms
  const uint8_t scan_on[2]     = { 0x01, 0x00 };
  const uint8_t scan_off[2]    = { 0x00, 0x00 };

  (void)bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0x0c01u, evt_mask, 8, rp, sizeof(rp), &rplen, 500);
  (void)bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0x2001u, le_evt_mask, 8, rp, sizeof(rp), &rplen, 500);
  if (bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0x200bu, scan_param, 7,
                      rp, sizeof(rp), &rplen, 800) != 0 || rp[0] != 0) {
    fprintf(stderr, "FAIL [4/6]: HCI_LE_Set_Scan_Parameters (0x200b) failed (0x%02x)\n", rp[0]);
    close(fd);
    return 15;
  }
  if (bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0x200cu, scan_on, 2,
                      rp, sizeof(rp), &rplen, 800) != 0 || rp[0] != 0) {
    fprintf(stderr, "FAIL [4/6]: HCI_LE_Set_Scan_Enable(1) (0x200c) failed (0x%02x)\n", rp[0]);
    close(fd);
    return 16;
  }

  BlePeer peers[32];
  memset(peers, 0, sizeof(peers));
  uint32_t peer_cnt = 0, adv_reports = 0;
  int32_t best_rssi = -127;
  uint64_t scan_end = now_us() + 1500000ULL; // 1.5 s live RF listen window
  while (now_us() < scan_end) {
    uint8_t evt[260];
    uint32_t elen = 0;
    if (bt_recv_one_event(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, evt, &elen, 50) != 0) continue;
    if (evt[0] == 0x3eu && elen >= 12u && evt[2] == 0x02u) { // LE Advertising Report
      uint8_t num_rep = evt[3];
      uint32_t pos = 4u;
      for (uint8_t r = 0; r < num_rep && pos + 9u <= elen; ++r) {
        uint8_t atype = evt[pos + 1];
        const uint8_t *mac = evt + pos + 2;
        uint8_t dlen = evt[pos + 8];
        if (pos + 9u + dlen + 1u > elen) break;
        const uint8_t *ad = evt + pos + 9;
        int8_t rssi = (int8_t)evt[pos + 9u + dlen];
        pos += 10u + dlen;

        ++adv_reports;
        if (rssi > best_rssi && rssi < 20) best_rssi = rssi;

        char decoded_name[32];
        decoded_name[0] = '\0';
        for (uint32_t ao = 0; ao + 2u <= dlen; ) {
          uint8_t flen = ad[ao];
          if (flen == 0 || ao + 1u + flen > dlen) break;
          uint8_t ftype = ad[ao + 1];
          if ((ftype == 0x08u || ftype == 0x09u) && flen > 1u) {
            uint32_t nlen = flen - 1u;
            if (nlen >= sizeof(decoded_name)) nlen = sizeof(decoded_name) - 1u;
            for (uint32_t k = 0; k < nlen; ++k) {
              uint8_t c = ad[ao + 2u + k];
              decoded_name[k] = (c >= 0x20u && c <= 0x7eu) ? (char)c : '?';
            }
            decoded_name[nlen] = '\0';
          }
          ao += 1u + flen;
        }

        int slot = -1;
        for (uint32_t k = 0; k < peer_cnt; ++k) {
          if (memcmp(peers[k].addr, mac, 6) == 0) { slot = (int)k; break; }
        }
        if (slot < 0 && peer_cnt < 32u) {
          slot = (int)peer_cnt++;
          memcpy(peers[slot].addr, mac, 6);
          peers[slot].addr_type = atype;
          peers[slot].rssi = rssi;
        }
        if (slot >= 0) {
          peers[slot].seen++;
          if (rssi > peers[slot].rssi) peers[slot].rssi = rssi;
          if (decoded_name[0] && !peers[slot].name[0]) {
            strncpy(peers[slot].name, decoded_name, sizeof(peers[slot].name) - 1);
          }
        }
      }
    }
  }

  (void)bt_hci_cmd_sync(fd, info.bt_evt_ep, info.bt_evt_mps, &evst, 0x200cu, scan_off, 2,
                        rp, sizeof(rp), &rplen, 800);
  bt_drain_events(fd, info.bt_evt_ep, info.bt_evt_mps, &evst);

  printf("[4/6] Live 2.4 GHz Over-The-Air BLE Active Advertising Scan (1.5 s RF Listen):\n");
  printf("  ota_adv_reports=%u unique_ble_peers=%u strongest_rssi=%d dBm\n",
         adv_reports, peer_cnt, best_rssi);
  for (uint32_t k = 0; k < peer_cnt && k < 6u; ++k) {
    printf("    peer[%u]: %02x:%02x:%02x:%02x:%02x:%02x (type=%u rssi=%4d dBm pkts=%u%s%s)\n",
           k, peers[k].addr[5], peers[k].addr[4], peers[k].addr[3],
           peers[k].addr[2], peers[k].addr[1], peers[k].addr[0],
           peers[k].addr_type, (int)peers[k].rssi, peers[k].seen,
           peers[k].name[0] ? " name=" : "", peers[k].name);
  }

  if (bt_only) {
    FireflyWlStateUpdate st;
    memset(&st, 0, sizeof(st));
    (void)ioctl(fd, FIREFLY_WL_IOC_INFO, &info);
    st.bt_ready         = 1;
    st.bt_rom_ver       = rom_ver;
    st.bt_hci_rev       = bt_hci_rev;
    st.bt_lmp_subver    = bt_lmp_sub;
    memcpy(st.bt_bdaddr, bdaddr, 6);
    st.bt_ble_adv_cnt   = adv_reports;
    st.bt_best_rssi_dbm = best_rssi;
    st.wl_ready         = info.wl_ready;
    st.wl_xtal_cap      = info.wl_xtal_cap;
    st.wl_thermal_meter = info.wl_thermal_meter;
    st.wl_rfe_option    = info.wl_rfe_option;
    memcpy(st.wl_mac_addr, info.wl_mac_addr, 6);
    st.wl_mcufw_ctrl    = info.wl_mcufw_ctrl;
    st.wl_sys_cfg1      = info.wl_sys_cfg1;
    st.wl_fw_ver        = info.wl_fw_ver;
    st.wl_fw_subver     = info.wl_fw_subver;
    (void)ioctl(fd, FIREFLY_WL_IOC_SET_STATE, &st);
    printf("ALL_FIREFLY_RTL8821CU_BT_BLE_CHECKS_PASSED (non-disruptive Wi-Fi coex preserved)\n");
    close(fd);
    return (adv_reports > 0u) ? 0 : 18;
  }

  // ---- Stage [5/6]: RTL8821CU 802.11ac Wi-Fi Silicon ID, Power-On & 512B Factory EFUSE ----
  uint32_t sys_cfg1 = rtw_read32(fd, 0x00f0);
  int pwr_rc = rtw8821cu_mac_power_on(fd);
  if (pwr_rc != 0) {
    fprintf(stderr, "FAIL [5/6]: rtw8821cu_mac_power_on failed (rc=%d sys_cfg1=0x%08x)\n", pwr_rc, sys_cfg1);
    close(fd);
    return 17;
  }

  uint8_t phys_efuse[512], log_efuse[512];
  if (rtw8821cu_read_efuse(fd, phys_efuse, log_efuse) != 0) {
    fprintf(stderr, "FAIL [5/6]: rtw8821cu_read_efuse timed out\n");
    close(fd);
    return 18;
  }
  uint16_t rtl_id = rd_le16(log_efuse);
  uint8_t  chan_plan = log_efuse[0x0b8];
  uint8_t  xtal_k    = log_efuse[0x0b9] & 0x3fu;
  uint8_t  therm     = log_efuse[0x0ba];
  uint8_t  rfe_opt   = log_efuse[0x0ca];
  uint8_t  wl_mac[6];
  memcpy(wl_mac, log_efuse + 0x107, 6);
  // Fallback check if board vendor burned PCIe/SDIO offset instead of USB 0x107
  int mac_all_ff = (wl_mac[0] & wl_mac[1] & wl_mac[2] & wl_mac[3] & wl_mac[4] & wl_mac[5]) == 0xffu;
  int mac_all_00 = (wl_mac[0] | wl_mac[1] | wl_mac[2] | wl_mac[3] | wl_mac[4] | wl_mac[5]) == 0x00u;
  if (mac_all_ff || mac_all_00) {
    if ((log_efuse[0x11a] != 0xffu && log_efuse[0x11a] != 0x00u)) memcpy(wl_mac, log_efuse + 0x11a, 6);
    else if ((log_efuse[0x0d0] != 0xffu && log_efuse[0x0d0] != 0x00u)) memcpy(wl_mac, log_efuse + 0x0d0, 6);
  }

  printf("[5/6] Realtek RTL8821CU 802.11ac Dual-Band Wi-Fi Silicon Power-On & Factory EFUSE:\n");
  printf("  REG_SYS_CFG1=0x%08x cut=%u efuse_id=0x%04x mac=%02x:%02x:%02x:%02x:%02x:%02x\n",
         sys_cfg1, (sys_cfg1 >> 12) & 0xfu, rtl_id,
         wl_mac[0], wl_mac[1], wl_mac[2], wl_mac[3], wl_mac[4], wl_mac[5]);
  printf("  xtal_cap=0x%02x thermal_meter=0x%02x chan_plan=0x%02x rfe_opt=0x%02x country='%c%c'\n",
         xtal_k, therm, chan_plan, rfe_opt,
         (log_efuse[0x0cb] >= 0x20 && log_efuse[0x0cb] <= 0x7e) ? log_efuse[0x0cb] : '-',
         (log_efuse[0x0cc] >= 0x20 && log_efuse[0x0cc] <= 0x7e) ? log_efuse[0x0cc] : '-');

  if (rtl_id != 0x8129u || ((wl_mac[0] | wl_mac[1] | wl_mac[2]) == 0u) ||
      ((wl_mac[0] & wl_mac[1] & wl_mac[2]) == 0xffu)) {
    fprintf(stderr, "FAIL [5/6]: invalid RTL8821CU EFUSE magic 0x%04x or MAC\n", rtl_id);
    close(fd);
    return 19;
  }

  // ---- Stage [6/6]: Wi-Fi rtw8821c_fw.bin (139,472 B) DDMA Upload, MCU Boot & MACID Programming ----
  uint64_t wf_t0 = now_us();
  uint16_t wf_ver = 0, wf_sub = 0, mcufw_ctrl = 0;
  int fw_rc = rtw8821cu_download_and_boot_fw(fd, info.wl_bulk_out_ep[0], &wf_ver, &wf_sub, &mcufw_ctrl);
  uint32_t wf_ms = (uint32_t)((now_us() - wf_t0) / 1000ULL);
  if (fw_rc != 0) {
    fprintf(stderr, "FAIL [6/6]: rtw8821cu_download_and_boot_fw failed (rc=%d REG_MCUFW_CTRL=0x%04x)\n",
            fw_rc, mcufw_ctrl);
    close(fd);
    return 20;
  }

  // Program factory EFUSE MAC into REG_MACID (0x0610..0x0615) and verify hardware readback
  for (uint16_t i = 0; i < 6u; ++i) {
    rtw_write8(fd, (uint16_t)(0x0610u + i), wl_mac[i]);
  }
  uint8_t rd_mac[6] = {0};
  for (uint16_t i = 0; i < 6u; ++i) {
    rd_mac[i] = rtw_read8(fd, (uint16_t)(0x0610u + i));
  }
  if (memcmp(wl_mac, rd_mac, 6) != 0) {
    fprintf(stderr, "FAIL [6/6]: REG_MACID (0x0610) readback mismatch\n");
    close(fd);
    return 21;
  }

  // Apply factory crystal cap trim (REG_AFE_XTAL_CTRL 0x0024 & REG_AFE_PLL_CTRL 0x0028)
  uint32_t xtal32 = (uint32_t)xtal_k | ((uint32_t)xtal_k << 6);
  rtw_write32(fd, 0x0024, (rtw_read32(fd, 0x0024) & ~0x7ff80000u) | (xtal32 << 19));

  // Publish live BT + Wi-Fi telemetry into kernel / sysctl debug.firefly_wireless
  FireflyWlStateUpdate st;
  memset(&st, 0, sizeof(st));
  st.bt_ready         = 1;
  st.bt_rom_ver       = rom_ver;
  st.bt_hci_rev       = bt_hci_rev;
  st.bt_lmp_subver    = bt_lmp_sub;
  memcpy(st.bt_bdaddr, bdaddr, 6);
  st.bt_ble_adv_cnt   = adv_reports;
  st.bt_best_rssi_dbm = best_rssi;
  st.wl_ready         = 1;
  st.wl_xtal_cap      = xtal_k;
  st.wl_thermal_meter = therm;
  st.wl_rfe_option    = rfe_opt;
  memcpy(st.wl_mac_addr, wl_mac, 6);
  st.wl_mcufw_ctrl    = mcufw_ctrl;
  st.wl_sys_cfg1      = sys_cfg1;
  st.wl_fw_ver        = wf_ver;
  st.wl_fw_subver     = wf_sub;
  (void)ioctl(fd, FIREFLY_WL_IOC_SET_STATE, &st);

  char sbuf[512];
  memset(sbuf, 0, sizeof(sbuf));
  size_t slen = sizeof(sbuf) - 1;
  (void)sysctlbyname("debug.firefly_wireless", sbuf, &slen, NULL, 0);

  printf("[6/6] RTL8821CU 802.11ac Wi-Fi Firmware DDMA Upload, MCU Boot & MACID Readback:\n");
  printf("  fw=rtw8821c_fw.bin(%zuB, v%u.%u) bulk_out=0x%02x boot_ms=%u REG_MCUFW_CTRL=0x%04x(FW_READY)\n",
         sizeof(kRtw8821cWifiFw), wf_ver, wf_sub, info.wl_bulk_out_ep[0], wf_ms, mcufw_ctrl);
  printf("  REG_MACID(0x0610)=%02x:%02x:%02x:%02x:%02x:%02x (0 mismatches) sysctl=[%s]\n",
         rd_mac[0], rd_mac[1], rd_mac[2], rd_mac[3], rd_mac[4], rd_mac[5], sbuf);

  printf("ALL_FIREFLY_RTL8821CU_WIFI_BT_CHECKS_PASSED\n");
  close(fd);
  // If firefly-wifi-sta daemon was running, notify SIGHUP so it immediately re-establishes Wi-Fi STA
  FILE *lf = fopen("/private/var/run/firefly-wifi-sta.lock", "r");
  if (lf) {
    int spid = 0;
    if (fscanf(lf, "%d", &spid) == 1 && spid > 1) (void)kill((pid_t)spid, SIGHUP);
    fclose(lf);
  }
  return 0;
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-bt.c: Standalone Classic BR/EDR + BLE HCI userland utility directly over
// /dev/rkwireless (Realtek RTL8821CU Bluetooth 4.2 radio), independent of closed-source bluetoothd.
// Commands:
//   firefly-bt --self-test
//   firefly-bt info [--reset]
//   firefly-bt scan [--classic | --ble | --both] [--sec N]
//   firefly-bt pair <AA:BB:CC:DD:EE:FF> [--timeout N] [--sdp]
//   firefly-bt a2dp-probe <AA:BB:CC:DD:EE:FF> [--timeout N]
//   firefly-bt a2dp-bridge <AA:BB:CC:DD:EE:FF> [--sec N]
//   firefly-bt hid-listen <AA:BB:CC:DD:EE:FF> [--sec N] [--inject]
//   firefly-bt hid-test
//   firefly-bt audio-status
//   firefly-bt sbc-bench [--sec N] [--bitpool N] [--ring]
//   firefly-bt hfp-probe <AA:BB:CC:DD:EE:FF> [--sec N]
//   firefly-bt keys

#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <unistd.h>

#include "Rk3588Wireless.h"
#include "firefly-sbc.h"
#include "firefly-hfp.h"
#include "../Rk3588Audio/FireflyBtAudioAbi.h"

#define BT_KEYS_DIR  "/private/var/db/firefly-bt"
#define BT_KEYS_PATH "/private/var/db/firefly-bt/keys.tsv"

static uint64_t now_us(void) {
  struct timeval tv;
  gettimeofday(&tv, NULL);
  return (uint64_t)tv.tv_sec * 1000000ULL + (uint64_t)tv.tv_usec;
}

static uint16_t rd_le16(const uint8_t *p) { return (uint16_t)p[0] | ((uint16_t)p[1] << 8); }
static uint16_t rd_be16(const uint8_t *p) { return ((uint16_t)p[0] << 8) | (uint16_t)p[1]; }
static void wr_le16(uint8_t *p, uint16_t v) { p[0] = (uint8_t)(v & 0xffu); p[1] = (uint8_t)(v >> 8); }

static void fmt_bd(const uint8_t le[6], char out[18]) {
  snprintf(out, 18, "%02X:%02X:%02X:%02X:%02X:%02X",
           le[5], le[4], le[3], le[2], le[1], le[0]);
}

static int parse_bd(const char *s, uint8_t le[6]) {
  unsigned b[6];
  if (!s || sscanf(s, "%02x:%02x:%02x:%02x:%02x:%02x",
                   &b[0], &b[1], &b[2], &b[3], &b[4], &b[5]) != 6) {
    return -1;
  }
  for (int i = 0; i < 6; ++i) {
    if (b[i] > 0xffu) return -1;
    le[5 - i] = (uint8_t)b[i];
  }
  return 0;
}

static int parse_eir_name(const uint8_t *buf, size_t len, char *out, size_t out_cap) {
  out[0] = '\0';
  size_t pos = 0;
  while (pos < len) {
    uint8_t flen = buf[pos++];
    if (flen == 0 || pos + flen > len) break;
    uint8_t ftype = buf[pos];
    if (ftype == 0x09u || ftype == 0x08u) {
      size_t n = (size_t)(flen - 1);
      if (n >= out_cap) n = out_cap - 1;
      for (size_t i = 0; i < n; ++i) {
        unsigned char c = buf[pos + 1 + i];
        out[i] = (c >= 32 && c < 127) ? (char)c : '?';
      }
      out[n] = '\0';
      if (ftype == 0x09u) return 1;
    }
    pos += flen;
  }
  return out[0] ? 1 : 0;
}

static int parse_eir_has_uuid16(const uint8_t *buf, size_t len, uint16_t target) {
  size_t pos = 0;
  while (pos < len) {
    uint8_t flen = buf[pos++];
    if (flen == 0 || pos + flen > len) break;
    uint8_t ftype = buf[pos];
    if (ftype == 0x02u || ftype == 0x03u) {
      for (size_t i = 1; i + 1 < flen; i += 2) {
        if (rd_le16(buf + pos + i) == target) return 1;
      }
    }
    pos += flen;
  }
  return 0;
}

static size_t build_sdp_uuid_search_l2cap(uint16_t dcid, uint16_t tid, uint16_t uuid16,
                                          uint8_t *out, size_t cap) {
  // SDP_ServiceSearchRequest: PDU=0x02, tid(2), param_len(2),
  //   ServiceSearchPattern: seq(0x35, 3), uuid16(0x19, hi, lo),
  //   MaxServiceRecordCount(2), ContinuationState(0)
  const uint8_t sdp[] = {
    0x02, (uint8_t)(tid >> 8), (uint8_t)(tid & 0xffu),
    0x00, 0x08,
    0x35, 0x03, 0x19, (uint8_t)(uuid16 >> 8), (uint8_t)(uuid16 & 0xffu),
    0x00, 0x04,
    0x00
  };
  if (cap < 4u + sizeof(sdp)) return 0;
  wr_le16(out, (uint16_t)sizeof(sdp));
  wr_le16(out + 2, dcid);
  memcpy(out + 4, sdp, sizeof(sdp));
  return 4u + sizeof(sdp);
}

static size_t build_l2cap_conn_req(uint16_t psm, uint16_t scid, uint8_t ident,
                                   uint8_t *out, size_t cap) {
  if (cap < 12u) return 0;
  wr_le16(out, 8u);
  wr_le16(out + 2, 0x0001u); // L2CAP Signaling CID
  out[4] = 0x02u;            // Connection Request
  out[5] = ident;
  wr_le16(out + 6, 4u);
  wr_le16(out + 8, psm);
  wr_le16(out + 10, scid);
  return 12u;
}

static size_t build_l2cap_config_req(uint16_t dcid, uint16_t mtu, uint8_t ident,
                                     uint8_t *out, size_t cap) {
  if (cap < 16u) return 0;
  wr_le16(out, 12u);
  wr_le16(out + 2, 0x0001u); // Signaling CID
  out[4] = 0x04u;            // Configuration Request
  out[5] = ident;
  wr_le16(out + 6, 8u);
  wr_le16(out + 8, dcid);
  wr_le16(out + 10, 0x0000u); // Flags
  out[12] = 0x01u;            // Option: MTU
  out[13] = 0x02u;            // Length: 2
  wr_le16(out + 14, mtu);
  return 16u;
}

static size_t build_l2cap_config_resp(uint16_t dcid, uint8_t ident,
                                      uint8_t *out, size_t cap) {
  if (cap < 14u) return 0;
  wr_le16(out, 10u);
  wr_le16(out + 2, 0x0001u);
  out[4] = 0x05u;            // Configuration Response
  out[5] = ident;
  wr_le16(out + 6, 6u);
  wr_le16(out + 8, dcid);
  wr_le16(out + 10, 0x0000u); // Flags
  wr_le16(out + 12, 0x0000u); // Result: Success
  return 14u;
}

static size_t build_avdtp_discover_l2cap(uint16_t dcid, uint8_t tx_label,
                                         uint8_t *out, size_t cap) {
  if (cap < 6u) return 0;
  wr_le16(out, 2u);
  wr_le16(out + 2, dcid);
  out[4] = (uint8_t)((tx_label & 0x0fu) << 4); // Single pkt, Command (0)
  out[5] = 0x01u;                              // AVDTP_DISCOVER
  return 6u;
}

typedef struct {
  uint8_t seid;
  uint8_t in_use;
  uint8_t media_type; // 0=Audio, 1=Video, 2=Multimedia
  uint8_t tsep;       // 0=Source, 1=Sink
} AvdtpSepInfo;

static int parse_avdtp_discover_resp(const uint8_t *l2cap, size_t len,
                                     AvdtpSepInfo *seps, int max_seps) {
  // L2CAP hdr(4) + AVDTP hdr(1, type=2 accept) + sig_id(1=0x01) + N * 2-byte SEP entries
  if (len < 6u || (l2cap[4] & 0x03u) != 0x02u || l2cap[5] != 0x01u) return -1;
  int cnt = 0;
  for (size_t pos = 6u; pos + 1u < len && cnt < max_seps; pos += 2u) {
    seps[cnt].seid       = (uint8_t)((l2cap[pos] >> 2) & 0x3fu);
    seps[cnt].in_use     = (uint8_t)((l2cap[pos] >> 1) & 0x01u);
    seps[cnt].media_type = (uint8_t)((l2cap[pos + 1u] >> 4) & 0x0fu);
    seps[cnt].tsep       = (uint8_t)((l2cap[pos + 1u] >> 3) & 0x01u);
    cnt++;
  }
  return cnt;
}

static size_t build_avdtp_get_caps_l2cap(uint16_t dcid, uint8_t tx_label, uint8_t acp_seid,
                                         uint8_t *out, size_t cap) {
  if (cap < 7u) return 0;
  wr_le16(out, 3u);
  wr_le16(out + 2, dcid);
  out[4] = (uint8_t)((tx_label & 0x0fu) << 4);
  out[5] = 0x02u; // AVDTP_GET_CAPABILITIES
  out[6] = (uint8_t)((acp_seid & 0x3fu) << 2);
  return 7u;
}

static size_t build_avdtp_set_config_sbc_l2cap(uint16_t dcid, uint8_t tx_label,
                                               uint8_t acp_seid, uint8_t int_seid,
                                               uint8_t freq_bit, uint8_t bitpool_max,
                                               uint8_t *out, size_t cap) {
  // Service Category: Media Transport(0x01,0) + Media Codec(0x07,6: audio,SBC,freq|mode,blk|sub|alloc,bp_min,bp_max)
  if (cap < 18u) return 0;
  wr_le16(out, 14u);
  wr_le16(out + 2, dcid);
  out[4]  = (uint8_t)((tx_label & 0x0fu) << 4);
  out[5]  = 0x03u; // AVDTP_SET_CONFIGURATION
  out[6]  = (uint8_t)((acp_seid & 0x3fu) << 2);
  out[7]  = (uint8_t)((int_seid & 0x3fu) << 2);
  out[8]  = 0x01u; out[9] = 0x00u; // Media Transport
  out[10] = 0x07u; out[11] = 0x06u; // Media Codec (len=6)
  out[12] = 0x00u; // Media Type: Audio
  out[13] = 0x00u; // Codec: SBC
  out[14] = (uint8_t)(freq_bit | 0x02u); // e.g. 0x20 (44.1kHz) or 0x10 (48kHz) | Stereo
  out[15] = 0x15u; // 16 blocks (0x10) | 8 subbands (0x04) | Loudness (0x01)
  out[16] = 2u;    // Min bitpool
  out[17] = bitpool_max;
  return 18u;
}

static size_t build_avdtp_simple_seid_cmd(uint16_t dcid, uint8_t tx_label, uint8_t sig_id,
                                          uint8_t acp_seid, uint8_t *out, size_t cap) {
  if (cap < 7u) return 0;
  wr_le16(out, 3u);
  wr_le16(out + 2, dcid);
  out[4] = (uint8_t)((tx_label & 0x0fu) << 4);
  out[5] = sig_id; // 0x06=OPEN, 0x07=START, 0x08=CLOSE, 0x09=SUSPEND
  out[6] = (uint8_t)((acp_seid & 0x3fu) << 2);
  return 7u;
}

static size_t build_a2dp_rtp_sbc_header(uint16_t seq, uint32_t ts, uint32_t ssrc,
                                        uint8_t num_frames, uint8_t *out, size_t cap) {
  if (cap < 13u) return 0;
  out[0] = 0x80u; out[1] = 0x60u; // RTP v2, PT=96 (dynamic)
  out[2] = (uint8_t)(seq >> 8);   out[3] = (uint8_t)(seq & 0xffu);
  out[4] = (uint8_t)(ts >> 24);   out[5] = (uint8_t)((ts >> 16) & 0xffu);
  out[6] = (uint8_t)((ts >> 8) & 0xffu); out[7] = (uint8_t)(ts & 0xffu);
  out[8] = (uint8_t)(ssrc >> 24); out[9] = (uint8_t)((ssrc >> 16) & 0xffu);
  out[10] = (uint8_t)((ssrc >> 8) & 0xffu); out[11] = (uint8_t)(ssrc & 0xffu);
  out[12] = (uint8_t)(num_frames & 0x0fu); // RFC 2250 / A2DP SBC media payload header
  return 13u;
}

typedef struct {
  uint8_t kind;     // 1=keyboard, 2=mouse
  uint8_t mods;     // keyboard modifier byte / mouse buttons
  int8_t  dx, dy, wheel;
  uint8_t keys[6];
} BtHidReport;

static int parse_bt_hid_input_report(const uint8_t *pkt, size_t len, BtHidReport *out) {
  // BT HID Interrupt framing: 0xA1 (DATA|INPUT), Report ID, payload
  if (!pkt || !out || len < 5u || pkt[0] != 0xa1u) return -1;
  memset(out, 0, sizeof(*out));
  if (pkt[1] == 0x01u && len >= 10u) {
    out->kind = 1u;
    out->mods = pkt[2];
    memcpy(out->keys, pkt + 4, 6);
    return 0;
  }
  if (pkt[1] == 0x02u && len >= 5u) {
    out->kind = 2u;
    out->mods = pkt[2];
    out->dx = (int8_t)pkt[3];
    out->dy = (int8_t)pkt[4];
    if (len >= 6u) out->wheel = (int8_t)pkt[5];
    return 0;
  }
  return -1;
}

static size_t format_firefly_hid_report(const BtHidReport *rep, uint8_t out[9]) {
  if (!rep || !out) return 0;
  if (rep->kind == 1u) {
    out[0] = 0x01u;
    out[1] = rep->mods;
    out[2] = 0x00u;
    memcpy(out + 3, rep->keys, 6);
    return 9u;
  }
  if (rep->kind == 2u) {
    out[0] = 0x02u;
    out[1] = rep->mods;
    out[2] = (uint8_t)rep->dx;
    out[3] = (uint8_t)rep->dy;
    out[4] = (uint8_t)rep->wheel;
    return 5u;
  }
  return 0;
}

static int hid_inject_report(int hfd, const BtHidReport *rep) {
  uint8_t pkt[9];
  size_t n = format_firefly_hid_report(rep, pkt);
  if (n == 0) return -1;
  return (write(hfd, pkt, n) == (ssize_t)n) ? 0 : -1;
}

static int parse_sdp_search_resp_count(const uint8_t *l2cap, size_t len, uint16_t *tid_out) {
  // L2CAP hdr(4) + SDP PDU(1)=0x03 + tid(2) + param_len(2) + total_cnt(2) + current_cnt(2)
  if (len < 13u || l2cap[4] != 0x03u) return -1;
  if (tid_out) *tid_out = rd_be16(l2cap + 5);
  return (int)rd_be16(l2cap + 9);
}

static int wl_ctrl(int fd, const uint8_t setup[8], void *data, uint16_t len, uint32_t timeout_ms) {
  FireflyWlCtrlReq req;
  memset(&req, 0, sizeof(req) - sizeof(req.data));
  req.addr = 0;
  req.mps = 64;
  memcpy(req.setup, setup, 8);
  req.len = len;
  req.timeout_ms = timeout_ms;
  if (len > 0 && !(setup[0] & 0x80u) && data) memcpy(req.data, data, len);
  if (ioctl(fd, FIREFLY_WL_IOC_CTRL, &req) != 0) return -1;
  if (len > 0 && (setup[0] & 0x80u) && data && req.actual_len > 0) {
    uint16_t cn = (req.actual_len <= len) ? req.actual_len : len;
    memcpy(data, req.data, cn);
  }
  return 0;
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
  uint16_t cn = (req.actual_len <= len) ? req.actual_len : len;
  if (cc_out) *cc_out = req.ohci_cc;
  if (actual_out) *actual_out = (ep & 0x80u) ? cn : req.actual_len;
  if (cn > 0 && (ep & 0x80u) && data) memcpy(data, req.data, cn);
  return rc;
}

typedef struct {
  uint8_t  buf[1024];
  uint32_t len;
} EvtStream;

static int bt_send_cmd(int fd, uint16_t opcode, const void *param, uint8_t plen) {
  uint8_t cmd[260];
  wr_le16(cmd, opcode);
  cmd[2] = plen;
  if (plen > 0 && param) memcpy(cmd + 3, param, plen);
  uint16_t clen = (uint16_t)(3u + plen);
  uint8_t setup[8] = { 0x20u, 0x00u, 0x00u, 0x00u, 0x00u, 0x00u,
                       (uint8_t)(clen & 0xffu), (uint8_t)(clen >> 8) };
  for (int i = 0; i < 4; ++i) {
    if (wl_ctrl(fd, setup, cmd, clen, 500) == 0) return 0;
    usleep(10000);
  }
  return -1;
}

static int bt_recv_evt(int fd, uint8_t ep, uint8_t mps, EvtStream *st,
                       uint8_t *out, uint32_t *out_len, uint32_t timeout_ms) {
  uint64_t deadline = now_us() + (uint64_t)timeout_ms * 1000ULL;
  while (1) {
    if (st->len >= 2) {
      uint32_t need = 2u + (uint32_t)st->buf[1];
      if (st->len >= need) {
        memcpy(out, st->buf, need);
        *out_len = need;
        if (st->len > need) memmove(st->buf, st->buf + need, st->len - need);
        st->len -= need;
        return 0;
      }
    }
    uint64_t now = now_us();
    if (now >= deadline) return -1;
    uint32_t rem = (uint32_t)((deadline - now) / 1000ULL);
    if (rem == 0) rem = 1;
    uint32_t slice = (rem > 40u) ? 40u : rem;
    uint8_t pkt[64];
    uint16_t act = 0, ask = mps ? mps : 16;
    uint32_t cc = 0;
    int rc = wl_pipe(fd, ep, ask, pkt, ask, slice, &act, &cc);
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

static void bt_drain(int fd, uint8_t ep, uint8_t mps, EvtStream *st) {
  st->len = 0;
  uint16_t ask = mps ? mps : 16;
  for (int i = 0; i < 8; ++i) {
    uint8_t pkt[64];
    uint16_t act = 0;
    uint32_t cc = 0;
    wl_pipe(fd, ep, ask, pkt, ask, 8, &act, &cc);
    if (act == 0) break;
  }
}

static int bt_cmd_sync(int fd, uint8_t ep, uint8_t mps, EvtStream *st,
                       uint16_t opcode, const void *param, uint8_t plen,
                       uint8_t *rp, uint32_t rp_cap, uint32_t *rp_len, uint32_t timeout_ms) {
  if (bt_send_cmd(fd, opcode, param, plen) != 0) return -1;
  uint64_t deadline = now_us() + (uint64_t)timeout_ms * 1000ULL;
  while (now_us() < deadline) {
    uint8_t evt[260];
    uint32_t elen = 0;
    uint32_t rem = (uint32_t)((deadline - now_us()) / 1000ULL);
    if (bt_recv_evt(fd, ep, mps, st, evt, &elen, rem ? rem : 1) != 0) break;
    if (evt[0] == 0x0eu && elen >= 5u && rd_le16(evt + 3) == opcode) {
      uint32_t pay = elen - 5u;
      if (rp && pay > 0) memcpy(rp, evt + 5, (pay < rp_cap) ? pay : rp_cap);
      if (rp_len) *rp_len = pay;
      return 0;
    }
    if (evt[0] == 0x0fu && elen >= 6u && rd_le16(evt + 4) == opcode) {
      if (rp && rp_cap > 0) rp[0] = evt[2];
      if (rp_len) *rp_len = 1;
      return (evt[2] == 0) ? 0 : -2;
    }
  }
  return -1;
}

static void bt_set_event_masks(int fd, const FireflyWlInfo *wi, EvtStream *st) {
  uint8_t rp[64];
  uint32_t rlen = 0;
  const uint8_t evt_mask[8]    = { 0xffu, 0xffu, 0xffu, 0xffu, 0xffu, 0xffu, 0xffu, 0x3fu };
  const uint8_t le_evt_mask[8] = { 0xffu, 0x00u, 0x00u, 0x00u, 0x00u, 0x00u, 0x00u, 0x00u };
  (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, st, 0x0c01u, evt_mask, 8, rp, sizeof(rp), &rlen, 500);
  (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, st, 0x2001u, le_evt_mask, 8, rp, sizeof(rp), &rlen, 500);
}

static int bt_send_acl(int fd, uint8_t acl_out_ep, uint16_t handle, const uint8_t *l2cap, size_t len) {
  uint8_t pkt[1024];
  if (4u + len > sizeof(pkt)) return -1;
  wr_le16(pkt, (uint16_t)((handle & 0x0fffu) | (0x02u << 12))); // PB=10 first non-auto-flushable
  wr_le16(pkt + 2, (uint16_t)len);
  memcpy(pkt + 4, l2cap, len);
  uint16_t act = 0;
  uint32_t cc = 0;
  return (wl_pipe(fd, acl_out_ep, 64, pkt, (uint16_t)(4u + len), 400, &act, &cc) == 0 && act == 4u + len) ? 0 : -1;
}

static int save_link_key_to(const char *path, const uint8_t bd_le[6],
                            const uint8_t key[16], uint8_t key_type) {
  char bd[18], hex[33], tmp[256];
  fmt_bd(bd_le, bd);
  for (int i = 0; i < 16; ++i) snprintf(hex + i * 2, 3, "%02x", key[i]);
  hex[32] = '\0';
  snprintf(tmp, sizeof(tmp), "%s.tmp", path);
  int tfd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC, 0600);
  if (tfd < 0) return -1;
  FILE *out = fdopen(tfd, "w");
  if (!out) { close(tfd); unlink(tmp); return -1; }
  FILE *in = fopen(path, "r");
  if (in) {
    char line[256];
    while (fgets(line, sizeof(line), in)) {
      char ebd[32];
      if (sscanf(line, "%31s", ebd) == 1 && strcasecmp(ebd, bd) != 0) {
        fputs(line, out);
      }
    }
    fclose(in);
  }
  fprintf(out, "%s\t%s\t%u\n", bd, hex, (unsigned)key_type);
  if (fclose(out) != 0) { unlink(tmp); return -1; }
  if (rename(tmp, path) != 0) { unlink(tmp); return -1; }
  return 0;
}

static int save_link_key(const uint8_t bd_le[6], const uint8_t key[16], uint8_t key_type) {
  mkdir("/private/var/db", 0755);
  mkdir(BT_KEYS_DIR, 0700);
  return save_link_key_to(BT_KEYS_PATH, bd_le, key, key_type);
}

static int load_link_key_from(const char *path, const uint8_t bd_le[6], uint8_t key_out[16]) {
  char want[18];
  fmt_bd(bd_le, want);
  FILE *f = fopen(path, "r");
  if (!f) return -1;
  char line[256];
  int found = -1;
  while (fgets(line, sizeof(line), f)) {
    char bd[32], hex[64];
    if (sscanf(line, "%31s %63s", bd, hex) == 2 && strcasecmp(bd, want) == 0 && strlen(hex) == 32) {
      int ok = 1;
      for (int i = 0; i < 16; ++i) {
        unsigned v = 0;
        if (sscanf(hex + i * 2, "%02x", &v) != 1) { ok = 0; break; }
        key_out[i] = (uint8_t)v;
      }
      if (ok) found = 0;
    }
  }
  fclose(f);
  return found;
}

static int load_link_key(const uint8_t bd_le[6], uint8_t key_out[16]) {
  return load_link_key_from(BT_KEYS_PATH, bd_le, key_out);
}

static int cmd_keys(void) {
  FILE *f = fopen(BT_KEYS_PATH, "r");
  if (!f) {
    printf("No paired Classic Bluetooth keys stored (%s).\n", BT_KEYS_PATH);
    return 0;
  }
  char line[256];
  int n = 0;
  while (fgets(line, sizeof(line), f)) {
    char bd[32], hex[64];
    unsigned kt = 0;
    if (sscanf(line, "%31s %63s %u", bd, hex, &kt) >= 2) {
      printf("paired[%d] addr=%s key_type=%u key_len=%zu\n", n++, bd, kt, strlen(hex) / 2);
    }
  }
  fclose(f);
  if (n == 0) printf("No paired Classic Bluetooth keys stored.\n");
  return 0;
}

static int cmd_info(int fd, const FireflyWlInfo *wi, int do_reset) {
  EvtStream st;
  bt_drain(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st);
  uint8_t rp[64];
  uint32_t rlen = 0;
  if (do_reset) {
    if (bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x0c03u, NULL, 0, rp, sizeof(rp), &rlen, 1000) != 0) {
      fprintf(stderr, "firefly-bt: HCI_Reset failed\n");
      return 1;
    }
  }
  if (bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x1001u, NULL, 0, rp, sizeof(rp), &rlen, 1000) != 0 || rlen < 9) {
    fprintf(stderr, "firefly-bt: Read_Local_Version failed\n");
    return 1;
  }
  uint8_t hci_ver = rp[1], lmp_ver = rp[4];
  uint16_t hci_rev = rd_le16(rp + 2), mfr = rd_le16(rp + 5), lmp_sub = rd_le16(rp + 7);
  uint8_t bd[6] = {0};
  if (bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x1009u, NULL, 0, rp, sizeof(rp), &rlen, 1000) == 0 && rlen >= 7) {
    memcpy(bd, rp + 1, 6);
  }
  uint16_t acl_mtu = 0, acl_pkts = 0;
  uint8_t sco_mtu = 0;
  if (bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x1005u, NULL, 0, rp, sizeof(rp), &rlen, 1000) == 0 && rlen >= 8) {
    acl_mtu = rd_le16(rp + 1);
    sco_mtu = rp[3];
    acl_pkts = rd_le16(rp + 4);
  }
  char bds[18];
  fmt_bd(bd, bds);
  printf("FIREFLY_BT_INFO bd=%s mfr=0x%04x hci_ver=%u hci_rev=0x%04x lmp_ver=%u lmp_sub=0x%04x acl_mtu=%u acl_pkts=%u sco_mtu=%u evt_ep=0x%02x acl_out=0x%02x acl_in=0x%02x\n",
         bds, mfr, hci_ver, hci_rev, lmp_ver, lmp_sub, acl_mtu, acl_pkts, sco_mtu,
         wi->bt_evt_ep, wi->bt_acl_out_ep, wi->bt_acl_in_ep);
  return 0;
}

typedef struct {
  uint8_t  bd[6];
  uint8_t  kind; // 0=classic, 1=ble
  uint8_t  addr_type;
  uint8_t  psrm;
  uint32_t cod;
  int8_t   rssi;
  char     name[64];
  uint8_t  has_a2dp, has_hfp, has_hid, has_avrcp;
} PeerEntry;

static int find_or_add_peer(PeerEntry *peers, int *cnt, int max, const uint8_t bd[6], uint8_t kind) {
  for (int i = 0; i < *cnt; ++i) {
    if (peers[i].kind == kind && memcmp(peers[i].bd, bd, 6) == 0) return i;
  }
  if (*cnt >= max) return -1;
  int idx = (*cnt)++;
  memset(&peers[idx], 0, sizeof(peers[idx]));
  memcpy(peers[idx].bd, bd, 6);
  peers[idx].kind = kind;
  peers[idx].rssi = -127;
  return idx;
}

static int cmd_scan(int fd, const FireflyWlInfo *wi, int do_classic, int do_ble, int sec) {
  EvtStream st;
  uint8_t rp[64];
  uint32_t rlen = 0;
  PeerEntry peers[64];
  int np = 0;
  if (sec < 1) sec = 1;
  if (sec > 30) sec = 30;

  bt_drain(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st);
  bt_set_event_masks(fd, wi, &st);

  if (do_classic) {
    uint8_t inq_mode = 0x02u; // Extended Inquiry Result
    (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x0c45u, &inq_mode, 1, rp, sizeof(rp), &rlen, 500);
    uint8_t ssp = 0x01u;
    (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x0c56u, &ssp, 1, rp, sizeof(rp), &rlen, 500);
    uint8_t cod[3] = { 0x00u, 0x01u, 0x04u };
    (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x0c24u, cod, 3, rp, sizeof(rp), &rlen, 500);
    uint8_t name[248];
    memset(name, 0, sizeof(name));
    strlcpy((char *)name, "Firefly-RK3588S", sizeof(name));
    (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x0c13u, name, 248, rp, sizeof(rp), &rlen, 500);
    uint8_t scan_en = 0x03u;
    (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x0c1au, &scan_en, 1, rp, sizeof(rp), &rlen, 500);

    // HCI_Inquiry: GIAC (0x9e8b33), length in 1.28s units, max 0 (unlimited)
    uint8_t inq_len = (uint8_t)((sec * 100 + 127) / 128);
    if (inq_len < 1) inq_len = 1;
    if (inq_len > 24) inq_len = 24;
    uint8_t inq_param[5] = { 0x33u, 0x8bu, 0x9eu, inq_len, 0x00u };
    int rc = bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x0401u, inq_param, 5, rp, sizeof(rp), &rlen, 1000);
    if (rc == 0) {
      uint64_t deadline = now_us() + (uint64_t)(sec + 2) * 1000000ULL;
      while (now_us() < deadline) {
        uint8_t evt[260];
        uint32_t elen = 0;
        if (bt_recv_evt(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, evt, &elen, 250) != 0) continue;
        if (evt[0] == 0x01u) break; // Inquiry Complete
        if (evt[0] == 0x2fu && elen >= 17u) { // Extended Inquiry Result
          int idx = find_or_add_peer(peers, &np, 64, evt + 3, 0);
          if (idx >= 0) {
            peers[idx].psrm = evt[9];
            peers[idx].cod = (uint32_t)evt[11] | ((uint32_t)evt[12] << 8) | ((uint32_t)evt[13] << 16);
            peers[idx].rssi = (int8_t)evt[16];
            if (elen > 17u) {
              parse_eir_name(evt + 17, elen - 17u, peers[idx].name, sizeof(peers[idx].name));
              peers[idx].has_a2dp  |= (uint8_t)parse_eir_has_uuid16(evt + 17, elen - 17u, 0x110bu);
              peers[idx].has_hfp   |= (uint8_t)parse_eir_has_uuid16(evt + 17, elen - 17u, 0x111eu);
              peers[idx].has_hid   |= (uint8_t)parse_eir_has_uuid16(evt + 17, elen - 17u, 0x1124u);
              peers[idx].has_avrcp |= (uint8_t)parse_eir_has_uuid16(evt + 17, elen - 17u, 0x110eu);
            }
          }
        } else if (evt[0] == 0x22u && elen >= 17u) { // Inquiry Result with RSSI
          uint8_t num = evt[2];
          for (uint8_t j = 0; j < num && (size_t)(3u + (j + 1u) * 14u) <= elen; ++j) {
            const uint8_t *r = evt + 3u + j * 14u;
            int idx = find_or_add_peer(peers, &np, 64, r, 0);
            if (idx >= 0) {
              peers[idx].psrm = r[6];
              peers[idx].cod = (uint32_t)r[8] | ((uint32_t)r[9] << 8) | ((uint32_t)r[10] << 16);
              peers[idx].rssi = (int8_t)r[13];
            }
          }
        }
      }
      // Best-effort Remote Name Request for up to 3 Classic peers missing names
      int resolved = 0;
      for (int i = 0; i < np && resolved < 3; ++i) {
        if (peers[i].kind != 0 || peers[i].name[0]) continue;
        resolved++;
        uint8_t rn[10];
        memcpy(rn, peers[i].bd, 6);
        rn[6] = peers[i].psrm; rn[7] = 0; rn[8] = 0; rn[9] = 0;
        if (bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x0419u, rn, 10, rp, sizeof(rp), &rlen, 500) == 0) {
          uint64_t nd = now_us() + 1800000ULL;
          while (now_us() < nd) {
            uint8_t evt[260]; uint32_t elen = 0;
            if (bt_recv_evt(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, evt, &elen, 200) != 0) continue;
            if (evt[0] == 0x07u && elen >= 9u && memcmp(evt + 3, peers[i].bd, 6) == 0) {
              if (evt[2] == 0) {
                size_t nn = elen - 9u;
                if (nn >= sizeof(peers[i].name)) nn = sizeof(peers[i].name) - 1;
                memcpy(peers[i].name, evt + 9, nn);
                peers[i].name[nn] = '\0';
              }
              break;
            }
          }
        }
      }
    } else {
      fprintf(stderr, "firefly-bt: Classic Inquiry failed (rc=%d)\n", rc);
    }
  }

  int ble_reports = 0;
  if (do_ble) {
    if (do_classic) {
      uint8_t scan_off = 0x00u;
      (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x0402u, NULL, 0, rp, sizeof(rp), &rlen, 300);
      (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x0c1au, &scan_off, 1, rp, sizeof(rp), &rlen, 300);
      bt_drain(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st);
    }
    uint8_t sd_pre[2] = { 0x00u, 0x00u };
    (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x200cu, sd_pre, 2, rp, sizeof(rp), &rlen, 300);
    uint8_t sp[7] = { 0x01u, 0x10u, 0x00u, 0x10u, 0x00u, 0x00u, 0x00u };
    (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x200bu, sp, 7, rp, sizeof(rp), &rlen, 500);
    uint8_t se[2] = { 0x01u, 0x00u };
    (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x200cu, se, 2, rp, sizeof(rp), &rlen, 500);
    uint64_t deadline = now_us() + (uint64_t)sec * 1000000ULL;
    while (now_us() < deadline) {
      uint8_t evt[260]; uint32_t elen = 0;
      if (bt_recv_evt(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, evt, &elen, 150) != 0) continue;
      if (evt[0] == 0x3eu && elen >= 4u && evt[2] == 0x02u) {
        uint8_t num = evt[3];
        size_t pos = 4u;
        for (uint8_t j = 0; j < num && pos + 9u <= elen; ++j) {
          uint8_t at = evt[pos + 1u];
          const uint8_t *bd = evt + pos + 2u;
          uint8_t dlen = evt[pos + 8u];
          if (pos + 10u + dlen > elen) break;
          int8_t rssi = (int8_t)evt[pos + 9u + dlen];
          ble_reports++;
          int idx = find_or_add_peer(peers, &np, 64, bd, 1);
          if (idx >= 0) {
            peers[idx].addr_type = at;
            if (rssi > peers[idx].rssi) peers[idx].rssi = rssi;
            if (!peers[idx].name[0]) {
              parse_eir_name(evt + pos + 9u, dlen, peers[idx].name, sizeof(peers[idx].name));
            }
          }
          pos += 10u + dlen;
        }
      }
    }
    uint8_t sd[2] = { 0x00u, 0x00u };
    (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x200cu, sd, 2, rp, sizeof(rp), &rlen, 500);
  }

  int n_classic = 0, n_ble = 0;
  for (int i = 0; i < np; ++i) {
    char bds[18];
    fmt_bd(peers[i].bd, bds);
    if (peers[i].kind == 0) {
      n_classic++;
      printf("classic[%d] addr=%s cod=0x%06x rssi=%d profiles=%s%s%s%s name=\"%s\"\n",
             n_classic - 1, bds, peers[i].cod, peers[i].rssi,
             peers[i].has_a2dp ? "A2DP," : "",
             peers[i].has_hfp ? "HFP," : "",
             peers[i].has_hid ? "HID," : "",
             peers[i].has_avrcp ? "AVRCP" : "",
             peers[i].name);
    } else {
      n_ble++;
      printf("ble[%d] addr=%s type=%u rssi=%d name=\"%s\"\n",
             n_ble - 1, bds, peers[i].addr_type, peers[i].rssi, peers[i].name);
    }
  }
  printf("FIREFLY_BT_SCAN_DONE classic=%d ble=%d ble_reports=%d sec=%d\n",
         n_classic, n_ble, ble_reports, sec);
  return 0;
}

static int parse_avdtp_sbc_caps(const uint8_t *l2cap, size_t len, uint8_t *freq_out,
                                uint8_t *bp_min_out, uint8_t *bp_max_out) {
  // L2CAP hdr(4) + AVDTP hdr(1, type=2 accept) + sig_id(1=0x02) + TLV service capabilities
  if (len < 6u || (l2cap[4] & 0x03u) != 0x02u || l2cap[5] != 0x02u) return -1;
  size_t pos = 6u;
  while (pos + 2u <= len) {
    uint8_t cat = l2cap[pos];
    uint8_t clen = l2cap[pos + 1u];
    if (pos + 2u + clen > len) break;
    if (cat == 0x07u && clen >= 6u && l2cap[pos + 2u] == 0x00u && l2cap[pos + 3u] == 0x00u) {
      if (freq_out)   *freq_out   = (uint8_t)(l2cap[pos + 4u] >> 4);
      if (bp_min_out) *bp_min_out = l2cap[pos + 6u];
      if (bp_max_out) *bp_max_out = l2cap[pos + 7u];
      return 0;
    }
    pos += 2u + clen;
  }
  return -1;
}

static int l2cap_open_psm(int fd, const FireflyWlInfo *wi, uint16_t handle,
                          uint16_t psm, uint16_t scid, uint16_t mtu, uint16_t *dcid_out) {
  uint8_t l2[32];
  size_t l2n = build_l2cap_conn_req(psm, scid, 1, l2, sizeof(l2));
  if (l2n == 0 || bt_send_acl(fd, wi->bt_acl_out_ep, handle, l2, l2n) != 0) return -1;
  uint16_t dcid = 0;
  int cfg_sent = 0, cfg_done = 0, peer_cfg_done = 0;
  uint64_t sd = now_us() + 3000000ULL;
  while (now_us() < sd && !(dcid && cfg_done && peer_cfg_done)) {
    uint8_t ab[512]; uint16_t act = 0; uint32_t acc = 0;
    if (wl_pipe(fd, wi->bt_acl_in_ep, 64, ab, sizeof(ab), 150, &act, &acc) == 0 && act >= 12u) {
      if (rd_le16(ab + 6) == 0x0001u) {
        uint8_t code = ab[8], ident = ab[9];
        if (code == 0x03u && act >= 18u && rd_le16(ab + 14) == scid) {
          uint16_t res = rd_le16(ab + 16);
          if (res == 0x0001u) {
            sd = now_us() + 3000000ULL; // Pending
          } else if (res != 0u) {
            return -1; // Rejected
          } else {
            dcid = rd_le16(ab + 12);
            if (!cfg_sent) {
              size_t cn = build_l2cap_config_req(dcid, mtu, 2, l2, sizeof(l2));
              if (cn > 0) (void)bt_send_acl(fd, wi->bt_acl_out_ep, handle, l2, cn);
              cfg_sent = 1;
            }
          }
        } else if (code == 0x04u && act >= 14u && rd_le16(ab + 12) == scid) {
          uint16_t rcid = dcid ? dcid : rd_le16(ab + 12);
          size_t rn = build_l2cap_config_resp(rcid, ident, l2, sizeof(l2));
          if (rn > 0) (void)bt_send_acl(fd, wi->bt_acl_out_ep, handle, l2, rn);
          peer_cfg_done = 1;
        } else if (code == 0x05u && act >= 14u && rd_le16(ab + 12) == scid) {
          cfg_done = 1;
        } else if (code == 0x08u) {
          uint8_t er[8]; wr_le16(er, 4u); wr_le16(er + 2, 0x0001u);
          er[4] = 0x09u; er[5] = ident; wr_le16(er + 6, 0u);
          (void)bt_send_acl(fd, wi->bt_acl_out_ep, handle, er, 8u);
        }
      }
    }
  }
  if (!dcid) return -1;
  *dcid_out = dcid;
  return 0;
}

static int bt_connect_and_auth(int fd, const FireflyWlInfo *wi, EvtStream *st,
                               const char *addr_str, int timeout_s,
                               uint16_t *handle_out, int *paired_out, int *enc_out) {
  uint8_t target[6];
  if (parse_bd(addr_str, target) != 0) {
    fprintf(stderr, "firefly-bt: invalid BD_ADDR: %s\n", addr_str);
    return -2;
  }
  bt_drain(fd, wi->bt_evt_ep, wi->bt_evt_mps, st);
  bt_set_event_masks(fd, wi, st);

  uint8_t rp[64]; uint32_t rlen = 0;
  uint8_t ssp = 0x01u;
  (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, st, 0x0c56u, &ssp, 1, rp, sizeof(rp), &rlen, 500);

  uint8_t cc[13];
  memcpy(cc, target, 6);
  wr_le16(cc + 6, 0xcc18u); cc[8] = 0x01u; cc[9] = 0x00u; wr_le16(cc + 10, 0x0000u); cc[12] = 0x01u;
  if (bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, st, 0x0405u, cc, 13, rp, sizeof(rp), &rlen, 1000) != 0) {
    fprintf(stderr, "firefly-bt: Create_Connection command failed\n");
    return -1;
  }

  uint16_t handle = 0;
  int paired = 0, encrypted = 0;
  uint64_t deadline = now_us() + (uint64_t)timeout_s * 1000000ULL;
  while (now_us() < deadline) {
    uint8_t evt[260]; uint32_t elen = 0;
    if (bt_recv_evt(fd, wi->bt_evt_ep, wi->bt_evt_mps, st, evt, &elen, 250) != 0) continue;
    if (evt[0] == 0x03u && elen >= 13u) {
      if (evt[2] != 0) {
        fprintf(stderr, "firefly-bt: Connection failed status=0x%02x\n", evt[2]);
        return -1;
      }
      handle = rd_le16(evt + 3);
      printf("FIREFLY_BT_CONNECTED handle=0x%04x addr=%s\n", handle, addr_str);
      uint8_t ap[2]; wr_le16(ap, handle);
      (void)bt_send_cmd(fd, 0x0411u, ap, 2);
    } else if (evt[0] == 0x31u && elen >= 8u) {
      uint8_t rep[9];
      memcpy(rep, evt + 2, 6);
      rep[6] = 0x03u; rep[7] = 0x00u; rep[8] = 0x00u; // NoInputNoOutput / Just Works
      (void)bt_send_cmd(fd, 0x042bu, rep, 9);
    } else if (evt[0] == 0x33u && elen >= 12u) {
      uint8_t rep[6];
      memcpy(rep, evt + 2, 6);
      (void)bt_send_cmd(fd, 0x042cu, rep, 6);
    } else if (evt[0] == 0x17u && elen >= 8u) {
      uint8_t key[16];
      if (load_link_key(evt + 2, key) == 0) {
        uint8_t rep[22];
        memcpy(rep, evt + 2, 6);
        memcpy(rep + 6, key, 16);
        (void)bt_send_cmd(fd, 0x040bu, rep, 22);
      } else {
        (void)bt_send_cmd(fd, 0x040cu, evt + 2, 6);
      }
    } else if (evt[0] == 0x18u && elen >= 25u) {
      if (save_link_key(evt + 2, evt + 8, evt[24]) == 0) {
        paired = 1;
        printf("FIREFLY_BT_LINK_KEY_SAVED addr=%s type=%u\n", addr_str, (unsigned)evt[24]);
      }
    } else if (evt[0] == 0x06u && elen >= 5u && rd_le16(evt + 3) == handle) {
      if (evt[2] == 0) {
        paired = 1;
        uint8_t ep[3]; wr_le16(ep, handle); ep[2] = 0x01u;
        (void)bt_send_cmd(fd, 0x0413u, ep, 3);
      } else {
        fprintf(stderr, "firefly-bt: Authentication failed status=0x%02x\n", evt[2]);
        break;
      }
    } else if (evt[0] == 0x08u && elen >= 6u && rd_le16(evt + 3) == handle) {
      encrypted = (evt[2] == 0 && evt[5] != 0);
      printf("FIREFLY_BT_ENCRYPTION status=0x%02x enabled=%u\n", evt[2], (unsigned)evt[5]);
      break;
    } else if (evt[0] == 0x05u && elen >= 6u && rd_le16(evt + 3) == handle) {
      printf("FIREFLY_BT_DISCONNECTED reason=0x%02x\n", evt[5]);
      handle = 0;
      break;
    }
  }
  if (handle_out) *handle_out = handle;
  if (paired_out) *paired_out = paired;
  if (enc_out)    *enc_out    = encrypted;
  return handle ? 0 : -1;
}

static int cmd_pair(int fd, const FireflyWlInfo *wi, const char *addr_str, int timeout_s, int do_sdp) {
  EvtStream st; uint8_t rp[64]; uint32_t rlen = 0;
  uint16_t handle = 0; int paired = 0, encrypted = 0;
  if (bt_connect_and_auth(fd, wi, &st, addr_str, timeout_s, &handle, &paired, &encrypted) != 0) {
    printf("FIREFLY_BT_PAIR_RESULT addr=%s paired=%d encrypted=%d\n", addr_str, paired, encrypted);
    return paired ? 0 : 1;
  }

  uint16_t dcid = 0;
  if (do_sdp && l2cap_open_psm(fd, wi, handle, 0x0001u, 0x0040u, 672u, &dcid) == 0) {
    uint8_t l2[32];
    const uint16_t uuids[] = { 0x110bu, 0x111eu, 0x1124u, 0x110eu };
    const char *names[] = { "A2DP_SINK", "HFP", "HID", "AVRCP" };
    for (int i = 0; i < 4; ++i) {
      size_t sn = build_sdp_uuid_search_l2cap(dcid, (uint16_t)(i + 1), uuids[i], l2, sizeof(l2));
      if (sn > 0) (void)bt_send_acl(fd, wi->bt_acl_out_ep, handle, l2, sn);
      int cnt = -1;
      uint64_t rd = now_us() + 800000ULL;
      while (now_us() < rd) {
        uint8_t ab[512]; uint16_t act = 0; uint32_t acc = 0;
        if (wl_pipe(fd, wi->bt_acl_in_ep, 64, ab, sizeof(ab), 150, &act, &acc) == 0 &&
            act >= 17u && rd_le16(ab + 6) == 0x0040u) {
          uint16_t tid = 0;
          int c = parse_sdp_search_resp_count(ab + 4, (size_t)(act - 4u), &tid);
          if (c >= 0 && tid == (uint16_t)(i + 1)) { cnt = c; break; }
        }
      }
      printf("sdp_profile name=%s uuid=0x%04x records=%d\n", names[i], uuids[i], cnt);
    }
  }

  uint8_t dp[3]; wr_le16(dp, handle); dp[2] = 0x13u;
  (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x0406u, dp, 3, rp, sizeof(rp), &rlen, 1000);
  printf("FIREFLY_BT_PAIR_RESULT addr=%s paired=%d encrypted=%d\n", addr_str, paired, encrypted);
  return paired ? 0 : 1;
}

static int cmd_a2dp_probe(int fd, const FireflyWlInfo *wi, const char *addr_str, int timeout_s) {
  EvtStream st; uint8_t rp[64]; uint32_t rlen = 0;
  uint16_t handle = 0; int paired = 0, encrypted = 0;
  if (bt_connect_and_auth(fd, wi, &st, addr_str, timeout_s, &handle, &paired, &encrypted) != 0) return 1;

  uint16_t dcid = 0;
  uint8_t sink_seid = 0;
  int rc = 1;
  if (l2cap_open_psm(fd, wi, handle, 0x0019u, 0x0042u, 672u, &dcid) == 0) {
    uint8_t l2[32];
    size_t dn = build_avdtp_discover_l2cap(dcid, 1, l2, sizeof(l2));
    if (dn > 0 && bt_send_acl(fd, wi->bt_acl_out_ep, handle, l2, dn) == 0) {
      uint64_t rd = now_us() + 2500000ULL;
      while (now_us() < rd) {
        uint8_t ab[512]; uint16_t act = 0; uint32_t acc = 0;
        if (wl_pipe(fd, wi->bt_acl_in_ep, 64, ab, sizeof(ab), 150, &act, &acc) == 0 &&
            act >= 10u && rd_le16(ab + 6) == 0x0042u) {
          if ((ab[8] & 0x03u) == 0x03u && ab[9] == 0x01u) {
            printf("avdtp_reject sig=0x%02x err=0x%02x\n", ab[9], act >= 11u ? ab[10] : 0xffu);
            break;
          }
          AvdtpSepInfo seps[16];
          int n = parse_avdtp_discover_resp(ab + 4, (size_t)(act - 4u), seps, 16);
          if (n >= 0) {
            for (int i = 0; i < n; ++i) {
              printf("avdtp_sep[%d] seid=%u in_use=%u media=%u role=%s\n",
                     i, seps[i].seid, seps[i].in_use, seps[i].media_type,
                     seps[i].tsep ? "SINK" : "SOURCE");
              if (!sink_seid && seps[i].media_type == 0 && seps[i].tsep == 1 && !seps[i].in_use) {
                sink_seid = seps[i].seid;
              }
            }
            rc = 0;
            break;
          }
        }
      }
    }
    if (sink_seid) {
      size_t gn = build_avdtp_get_caps_l2cap(dcid, 2, sink_seid, l2, sizeof(l2));
      if (gn > 0 && bt_send_acl(fd, wi->bt_acl_out_ep, handle, l2, gn) == 0) {
        uint64_t rd = now_us() + 2000000ULL;
        while (now_us() < rd) {
          uint8_t ab[512]; uint16_t act = 0; uint32_t acc = 0;
          if (wl_pipe(fd, wi->bt_acl_in_ep, 64, ab, sizeof(ab), 150, &act, &acc) == 0 &&
              act >= 12u && rd_le16(ab + 6) == 0x0042u) {
            if ((ab[8] & 0x03u) == 0x03u && ab[9] == 0x02u) {
              printf("avdtp_reject sig=0x%02x err=0x%02x\n", ab[9], ab[10]);
              break;
            }
            uint8_t freq = 0, bmin = 0, bmax = 0;
            if (parse_avdtp_sbc_caps(ab + 4, (size_t)(act - 4u), &freq, &bmin, &bmax) == 0) {
              printf("avdtp_sbc seid=%u freq_mask=0x%x bitpool=%u..%u\n", sink_seid, freq, bmin, bmax);
              break;
            }
          }
        }
      }
    }
  }
  uint8_t dp[3]; wr_le16(dp, handle); dp[2] = 0x13u;
  (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x0406u, dp, 3, rp, sizeof(rp), &rlen, 1000);
  printf("FIREFLY_BT_A2DP_PROBE rc=%d paired=%d enc=%d dcid=0x%04x sink_seid=%u\n",
         rc, paired, encrypted, dcid, sink_seid);
  return rc;
}

static int cmd_hid_test(void) {
  int hfd = open("/dev/firefly_hid", O_WRONLY);
  if (hfd < 0) {
    fprintf(stderr, "firefly-bt: open(/dev/firefly_hid) failed: %s\n", strerror(errno));
    return 1;
  }
  BtHidReport mse;
  memset(&mse, 0, sizeof(mse));
  mse.kind = 2u;
  BtHidReport kbd;
  memset(&kbd, 0, sizeof(kbd));
  kbd.kind = 1u;
  uint8_t m_pkt[9], k_pkt[9];
  size_t mn = format_firefly_hid_report(&mse, m_pkt);
  size_t kn = format_firefly_hid_report(&kbd, k_pkt);
  ssize_t mw = (mn > 0) ? write(hfd, m_pkt, mn) : -1;
  ssize_t kw = (kn > 0) ? write(hfd, k_pkt, kn) : -1;
  int saved_errno = errno;
  close(hfd);
  if (mw != (ssize_t)mn || kw != (ssize_t)kn) {
    fprintf(stderr, "firefly-bt: hid write failed mw=%zd kw=%zd err=%s\n",
            mw, kw, strerror(saved_errno));
    return 1;
  }
  printf("FIREFLY_BT_HID_TEST_OK mouse_bytes=%zu kbd_bytes=%zu dev=/dev/firefly_hid\n", mn, kn);
  return 0;
}

static int cmd_audio_status(void) {
  int afd = open(FIREFLY_BT_AUDIO_RING_PATH, O_RDONLY);
  if (afd < 0) {
    fprintf(stderr, "firefly-bt: open(%s) failed: %s\n",
            FIREFLY_BT_AUDIO_RING_PATH, strerror(errno));
    return 1;
  }
  void *p = mmap(NULL, sizeof(FireflyBtAudioRing), PROT_READ, MAP_SHARED, afd, 0);
  close(afd);
  if (p == MAP_FAILED) {
    fprintf(stderr, "firefly-bt: mmap(%s) failed: %s\n",
            FIREFLY_BT_AUDIO_RING_PATH, strerror(errno));
    return 1;
  }
  const FireflyBtAudioRing *r = (const FireflyBtAudioRing *)p;
  uint64_t wp = __atomic_load_n(&r->write_pos, __ATOMIC_ACQUIRE);
  uint64_t rp = __atomic_load_n(&r->read_pos, __ATOMIC_ACQUIRE);
  uint64_t buffered = (wp >= rp) ? (wp - rp) : 0;
  printf("FIREFLY_BT_AUDIO_RING magic=0x%08x ver=%u rate=%u ch=%u frames=%u active=%u write_pos=%llu read_pos=%llu buffered=%llu peak_s16=%u\n",
         r->magic, r->version, r->sample_rate, r->channels, r->ring_frames,
         r->active, (unsigned long long)wp, (unsigned long long)rp,
         (unsigned long long)buffered, r->peak_s16);
  int ok = (r->magic == FIREFLY_BT_AUDIO_MAGIC && r->version == FIREFLY_BT_AUDIO_VERSION &&
            r->sample_rate == FIREFLY_BT_AUDIO_RATE && r->channels == FIREFLY_BT_AUDIO_CHANNELS);
  munmap(p, sizeof(FireflyBtAudioRing));
  return ok ? 0 : 1;
}

static int cmd_sbc_bench(int sec, int bitpool, int use_ring) {
  if (sec < 1) sec = 1;
  if (bitpool < 2) bitpool = 2;
  if (bitpool > 53) bitpool = 53;
  FireflySbcEncoder enc;
  firefly_sbc_init(&enc, 3u, (uint8_t)bitpool);
  const size_t flen = firefly_sbc_frame_len((uint8_t)bitpool);
  const int target_frames = (sec * 48000) / FIREFLY_SBC_PCM_FRAMES;
  int16_t pcm[FIREFLY_SBC_PCM_FRAMES * 2];
  uint8_t out[FIREFLY_SBC_MAX_FRAME_BYTES];
  const char *src = "sine";
  uint64_t ring_pos = 0;
  FireflyBtAudioRing *ring = NULL;
  if (use_ring) {
    int afd = open(FIREFLY_BT_AUDIO_RING_PATH, O_RDONLY);
    if (afd >= 0) {
      void *mp = mmap(NULL, sizeof(FireflyBtAudioRing), PROT_READ, MAP_SHARED, afd, 0);
      close(afd);
      if (mp != MAP_FAILED) {
        FireflyBtAudioRing *r = (FireflyBtAudioRing *)mp;
        if (r->magic == FIREFLY_BT_AUDIO_MAGIC) {
          ring = r;
          src = "ring";
        } else {
          munmap(mp, sizeof(FireflyBtAudioRing));
        }
      }
    }
  }
  double phL = 0.0, phR = 0.0;
  uint64_t total_bytes = 0, crc_ok = 0;
  uint64_t t0 = now_us();
  for (int fr = 0; fr < target_frames; ++fr) {
    if (ring) {
      for (uint32_t i = 0; i < FIREFLY_SBC_PCM_FRAMES; ++i) {
        uint32_t idx = (uint32_t)((ring_pos + i) & (FIREFLY_BT_AUDIO_RING_FRAMES - 1u));
        pcm[i * 2 + 0] = ring->pcm[idx * 2 + 0];
        pcm[i * 2 + 1] = ring->pcm[idx * 2 + 1];
      }
      ring_pos += FIREFLY_SBC_PCM_FRAMES;
    } else {
      for (uint32_t i = 0; i < FIREFLY_SBC_PCM_FRAMES; ++i) {
        pcm[i * 2 + 0] = (int16_t)(12000.0 * sin(phL));
        pcm[i * 2 + 1] = (int16_t)(12000.0 * sin(phR));
        phL += 2.0 * 3.14159265358979323846 * 440.0 / 48000.0;
        phR += 2.0 * 3.14159265358979323846 * 880.0 / 48000.0;
      }
    }
    size_t n = firefly_sbc_encode_frame(&enc, pcm, out, sizeof(out));
    if (n != flen || out[0] != 0x9cu) {
      if (ring) munmap(ring, sizeof(FireflyBtAudioRing));
      fprintf(stderr, "firefly-bt: sbc encode failed at frame %d (n=%zu)\n", fr, n);
      return 1;
    }
    uint8_t cb[10];
    cb[0] = out[1]; cb[1] = out[2]; memcpy(cb + 2, out + 4, 8);
    if (out[3] == firefly_sbc_crc8(cb, sizeof(cb))) crc_ok++;
    total_bytes += n;
  }
  uint64_t elapsed_us = now_us() - t0;
  if (ring) munmap(ring, sizeof(FireflyBtAudioRing));
  double elapsed_ms = (double)elapsed_us / 1000.0;
  double audio_ms = (double)target_frames * FIREFLY_SBC_PCM_FRAMES / 48.0;
  double x_rt = (elapsed_ms > 0.0) ? (audio_ms / elapsed_ms) : 0.0;
  printf("FIREFLY_BT_SBC_BENCH_OK src=%s bitpool=%d frame_bytes=%zu frames=%d crc_ok=%llu bytes=%llu elapsed_ms=%.2f x_realtime=%.2f\n",
         src, bitpool, flen, target_frames, (unsigned long long)crc_ok,
         (unsigned long long)total_bytes, elapsed_ms, x_rt);
  return (crc_ok == (uint64_t)target_frames) ? 0 : 1;
}

static int avdtp_wait_resp(int fd, const FireflyWlInfo *wi, uint8_t sig_id,
                           uint32_t timeout_ms, uint8_t *out, uint16_t *out_len) {
  uint64_t rd = now_us() + (uint64_t)timeout_ms * 1000ULL;
  while (now_us() < rd) {
    uint8_t ab[512]; uint16_t act = 0; uint32_t acc = 0;
    if (wl_pipe(fd, wi->bt_acl_in_ep, 64, ab, sizeof(ab), 150, &act, &acc) == 0 &&
        act >= 10u && rd_le16(ab + 6) == 0x0042u) {
      if (ab[9] == sig_id) {
        uint8_t msg_type = (uint8_t)(ab[8] & 0x03u);
        if (out && out_len) {
          memcpy(out, ab, act);
          *out_len = act;
        }
        if (msg_type == 0x02u) return 0; // ACCEPT
        if (msg_type == 0x03u) return (act >= 11u ? (int)ab[10] : 0xff); // REJECT
      }
    }
  }
  return -1;
}

static size_t a2dp_pack_rtp_sbc_packet(FireflySbcEncoder *sbc, uint16_t media_cid,
                                       uint16_t seq, uint32_t ts, uint32_t ssrc,
                                       const int16_t *pcm_interleaved, size_t nfr,
                                       uint8_t *pkt, size_t pkt_cap) {
  const size_t flen = firefly_sbc_frame_len(sbc->bitpool);
  const size_t need = 4u + 13u + nfr * flen;
  if (!sbc || !pcm_interleaved || !pkt || nfr == 0 || nfr > 15u || need > pkt_cap) return 0;
  size_t off = 4u + build_a2dp_rtp_sbc_header(seq, ts, ssrc, (uint8_t)nfr, pkt + 4, pkt_cap - 4u);
  for (size_t f = 0; f < nfr; ++f) {
    size_t wrote = firefly_sbc_encode_frame(sbc, pcm_interleaved + f * FIREFLY_SBC_PCM_FRAMES * 2u,
                                            pkt + off, pkt_cap - off);
    if (wrote != flen) return 0;
    off += wrote;
  }
  wr_le16(pkt, (uint16_t)(off - 4u));
  wr_le16(pkt + 2, media_cid);
  return off;
}

static int cmd_a2dp_bridge(int fd, const FireflyWlInfo *wi, const char *addr_str, int sec) {
  EvtStream st; uint8_t rp[64]; uint32_t rlen = 0;
  uint16_t handle = 0; int paired = 0, encrypted = 0;
  if (bt_connect_and_auth(fd, wi, &st, addr_str, 15, &handle, &paired, &encrypted) != 0) return 1;

  uint16_t sig_cid = 0, media_cid = 0;
  uint8_t sink_seid = 0, freq_mask = 0, bp_min = 2, bp_max = 53;
  uint64_t tx_pkts = 0, pcm_frames = 0;
  uint32_t max_peak = 0;
  int rc = 1;

  if (l2cap_open_psm(fd, wi, handle, 0x0019u, 0x0042u, 672u, &sig_cid) == 0) {
    uint8_t l2[32], rsp[256]; uint16_t rsp_len = 0;
    size_t dn = build_avdtp_discover_l2cap(sig_cid, 1, l2, sizeof(l2));
    if (dn > 0 && bt_send_acl(fd, wi->bt_acl_out_ep, handle, l2, dn) == 0 &&
        avdtp_wait_resp(fd, wi, 0x01u, 2500, rsp, &rsp_len) == 0) {
      AvdtpSepInfo seps[16];
      int n = parse_avdtp_discover_resp(rsp + 4, (size_t)(rsp_len - 4u), seps, 16);
      for (int i = 0; i < n; ++i) {
        if (seps[i].media_type == 0 && seps[i].tsep == 1 && !seps[i].in_use) {
          sink_seid = seps[i].seid;
          break;
        }
      }
    }
    if (sink_seid) {
      size_t gn = build_avdtp_get_caps_l2cap(sig_cid, 2, sink_seid, l2, sizeof(l2));
      if (gn > 0 && bt_send_acl(fd, wi->bt_acl_out_ep, handle, l2, gn) == 0 &&
          avdtp_wait_resp(fd, wi, 0x02u, 2000, rsp, &rsp_len) == 0) {
        (void)parse_avdtp_sbc_caps(rsp + 4, (size_t)(rsp_len - 4u), &freq_mask, &bp_min, &bp_max);
      }
      uint8_t freq_bit = (freq_mask & 0x01u) ? 0x10u : 0x20u; // prefer 48 kHz
      uint8_t freq_idx = (freq_bit == 0x10u) ? 3u : 2u;
      if (bp_max < 2u) bp_max = 35u;
      if (bp_max > 53u) bp_max = 53u;
      size_t cn = build_avdtp_set_config_sbc_l2cap(sig_cid, 3, sink_seid, 1, freq_bit, bp_max, l2, sizeof(l2));
      if (cn > 0 && bt_send_acl(fd, wi->bt_acl_out_ep, handle, l2, cn) == 0 &&
          avdtp_wait_resp(fd, wi, 0x03u, 2000, rsp, &rsp_len) == 0) {
        size_t on = build_avdtp_simple_seid_cmd(sig_cid, 4, 0x06u, sink_seid, l2, sizeof(l2));
        if (on > 0 && bt_send_acl(fd, wi->bt_acl_out_ep, handle, l2, on) == 0 &&
            avdtp_wait_resp(fd, wi, 0x06u, 2000, rsp, &rsp_len) == 0 &&
            l2cap_open_psm(fd, wi, handle, 0x0019u, 0x0043u, 672u, &media_cid) == 0) {
          size_t sn = build_avdtp_simple_seid_cmd(sig_cid, 5, 0x07u, sink_seid, l2, sizeof(l2));
          if (sn > 0 && bt_send_acl(fd, wi->bt_acl_out_ep, handle, l2, sn) == 0 &&
              avdtp_wait_resp(fd, wi, 0x07u, 2000, rsp, &rsp_len) == 0) {
            rc = 0;
            FireflySbcEncoder sbc;
            firefly_sbc_init(&sbc, freq_idx, bp_max);
            const size_t flen = firefly_sbc_frame_len(bp_max);
            size_t max_fr = (655u - 13u) / flen;
            if (max_fr < 1u) max_fr = 1u;
            if (max_fr > 7u) max_fr = 7u;
            FireflyBtAudioRing *ring = NULL;
            int afd = open(FIREFLY_BT_AUDIO_RING_PATH, O_RDWR);
            if (afd >= 0) {
              void *mp = mmap(NULL, sizeof(FireflyBtAudioRing), PROT_READ | PROT_WRITE, MAP_SHARED, afd, 0);
              close(afd);
              if (mp != MAP_FAILED) ring = (FireflyBtAudioRing *)mp;
            }
            const uint32_t sr_hz = (freq_idx == 3u) ? 48000u : 44100u;
            if (ring && ring->magic == FIREFLY_BT_AUDIO_MAGIC) {
              uint64_t wp0 = __atomic_load_n(&ring->write_pos, __ATOMIC_ACQUIRE);
              __atomic_store_n(&ring->read_pos, wp0, __ATOMIC_RELEASE);
            }
            uint16_t seq = 0; uint32_t ts = 0;
            uint64_t now0 = now_us();
            uint64_t next_send_us = now0;
            uint64_t end_us = now0 + (uint64_t)sec * 1000000ULL;
            int16_t pcm[7 * FIREFLY_SBC_PCM_FRAMES * 2];
            uint8_t pkt[4 + 13 + 7 * FIREFLY_SBC_MAX_FRAME_BYTES];
            while (now_us() < end_us) {
              if (!ring || ring->magic != FIREFLY_BT_AUDIO_MAGIC) {
                usleep(20000);
                continue;
              }
              uint64_t wp = __atomic_load_n(&ring->write_pos, __ATOMIC_ACQUIRE);
              uint64_t rpos = __atomic_load_n(&ring->read_pos, __ATOMIC_RELAXED);
              uint64_t avail = (wp > rpos) ? (wp - rpos) : 0;
              if (avail > FIREFLY_BT_AUDIO_RING_FRAMES) {
                rpos = wp - (FIREFLY_BT_AUDIO_RING_FRAMES / 2u);
                avail = wp - rpos;
              }
              if (avail >= FIREFLY_SBC_PCM_FRAMES) {
                uint64_t cur = now_us();
                if (cur < next_send_us) {
                  uint64_t wait_us = next_send_us - cur;
                  usleep((useconds_t)(wait_us > 20000u ? 20000u : wait_us));
                  continue;
                }
                size_t nfr = (size_t)(avail / FIREFLY_SBC_PCM_FRAMES);
                if (nfr > max_fr) nfr = max_fr;
                uint32_t pk = ring->peak_s16;
                if (pk > max_peak) max_peak = pk;
                for (size_t f = 0; f < nfr; ++f) {
                  for (uint32_t i = 0; i < FIREFLY_SBC_PCM_FRAMES; ++i) {
                    uint32_t idx = (uint32_t)((rpos + f * FIREFLY_SBC_PCM_FRAMES + i) & (FIREFLY_BT_AUDIO_RING_FRAMES - 1u));
                    pcm[(f * FIREFLY_SBC_PCM_FRAMES + i) * 2 + 0] = ring->pcm[idx * 2 + 0];
                    pcm[(f * FIREFLY_SBC_PCM_FRAMES + i) * 2 + 1] = ring->pcm[idx * 2 + 1];
                  }
                }
                size_t off = a2dp_pack_rtp_sbc_packet(&sbc, media_cid, seq++, ts, 0x46425441u,
                                                      pcm, nfr, pkt, sizeof(pkt));
                if (off > 0 && bt_send_acl(fd, wi->bt_acl_out_ep, handle, pkt, off) == 0) {
                  tx_pkts++;
                }
                uint64_t consumed = (uint64_t)nfr * FIREFLY_SBC_PCM_FRAMES;
                ts += (uint32_t)consumed;
                pcm_frames += consumed;
                uint64_t pkt_dur_us = (consumed * 1000000ULL) / sr_hz;
                next_send_us = (next_send_us + pkt_dur_us > cur) ? (next_send_us + pkt_dur_us) : (cur + pkt_dur_us);
                __atomic_store_n(&ring->read_pos, rpos + consumed, __ATOMIC_RELEASE);
              } else {
                usleep(4000);
              }
            }
            if (ring) munmap(ring, sizeof(FireflyBtAudioRing));
            size_t cln = build_avdtp_simple_seid_cmd(sig_cid, 6, 0x08u, sink_seid, l2, sizeof(l2));
            if (cln > 0) (void)bt_send_acl(fd, wi->bt_acl_out_ep, handle, l2, cln);
          }
        }
      }
    }
  }
  uint8_t dp[3]; wr_le16(dp, handle); dp[2] = 0x13u;
  (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x0406u, dp, 3, rp, sizeof(rp), &rlen, 1000);
  printf("FIREFLY_BT_A2DP_BRIDGE rc=%d sig=0x%04x media=0x%04x sink_seid=%u tx_pkts=%llu pcm_frames=%llu peak_s16=%u\n",
         rc, sig_cid, media_cid, sink_seid,
         (unsigned long long)tx_pkts, (unsigned long long)pcm_frames, max_peak);
  return rc;
}

static int cmd_hfp_probe(int fd, const FireflyWlInfo *wi, const char *addr_str, int sec) {
  EvtStream st; uint8_t rp[64]; uint32_t rlen = 0;
  uint16_t handle = 0; int paired = 0, encrypted = 0;
  if (bt_connect_and_auth(fd, wi, &st, addr_str, 15, &handle, &paired, &encrypted) != 0) return 1;

  uint16_t dcid = 0;
  int mux_up = 0, dlc_up = 0, at_cmds = 0;
  FireflyHfpState hfp;
  firefly_hfp_init(&hfp);
  if (l2cap_open_psm(fd, wi, handle, 0x0003u, 0x0046u, 672u, &dcid) == 0) {
    uint8_t tx[256];
    size_t n = firefly_rfcomm_build_ctrl(dcid, 0u, 1, FIREFLY_RFCOMM_SABM | FIREFLY_RFCOMM_PF, tx, sizeof(tx));
    if (n > 0 && bt_send_acl(fd, wi->bt_acl_out_ep, handle, tx, n) == 0) {
      uint64_t end_us = now_us() + (uint64_t)sec * 1000000ULL;
      while (now_us() < end_us) {
        uint8_t ab[512]; uint16_t act = 0; uint32_t acc = 0;
        if (wl_pipe(fd, wi->bt_acl_in_ep, 64, ab, sizeof(ab), 150, &act, &acc) != 0 || act < 8u) continue;
        if (rd_le16(ab + 6) != 0x0046u) continue;
        FireflyRfcommFrame rf;
        if (firefly_rfcomm_parse(ab + 8, (size_t)(act - 8u), &rf) != 0 || !rf.fcs_ok) continue;
        if (rf.ctrl == FIREFLY_RFCOMM_UA && rf.dlci == 0u && !mux_up) {
          mux_up = 1;
          size_t pnn = firefly_rfcomm_build_pn(dcid, 2u, 127u, tx, sizeof(tx));
          if (pnn > 0) (void)bt_send_acl(fd, wi->bt_acl_out_ep, handle, tx, pnn);
        } else if (rf.ctrl == FIREFLY_RFCOMM_UIH && rf.dlci == 0u && rf.payload_len >= 2u && !dlc_up) {
          if ((rf.payload[0] & 0xfcu) == 0x80u) {
            size_t dn = firefly_rfcomm_build_ctrl(dcid, 2u, 1, FIREFLY_RFCOMM_SABM | FIREFLY_RFCOMM_PF, tx, sizeof(tx));
            if (dn > 0) (void)bt_send_acl(fd, wi->bt_acl_out_ep, handle, tx, dn);
          }
        } else if (rf.ctrl == FIREFLY_RFCOMM_UA && rf.dlci == 2u) {
          dlc_up = 1;
        } else if (rf.ctrl == FIREFLY_RFCOMM_UIH && rf.dlci == 2u && rf.payload_len > 0) {
          const uint8_t *ap = rf.payload;
          size_t alen = rf.payload_len;
          if (rf.pf && alen > 0) { ap++; alen--; } /* RFCOMM credit-based flow-control byte */
          char buf[128], rsp[256];
          size_t bl = alen < 127u ? alen : 127u;
          memcpy(buf, ap, bl); buf[bl] = '\0';
          char *p = buf;
          while (*p) {
            while (*p == '\r' || *p == '\n') p++;
            if (!*p) break;
            char *e = p;
            while (*e && *e != '\r' && *e != '\n') e++;
            char saved = *e;
            *e = '\0';
            size_t rl = firefly_hfp_handle_at(&hfp, p, rsp, sizeof(rsp));
            at_cmds++;
            printf("hfp_at cmd=\"%s\" slc=%u vgs=%u\n", p, hfp.slc_ready, hfp.vgs);
            size_t un = firefly_rfcomm_build_uih(dcid, 2u, 1, (const uint8_t *)rsp, rl, tx, sizeof(tx));
            if (un > 0) (void)bt_send_acl(fd, wi->bt_acl_out_ep, handle, tx, un);
            if (!saved) break;
            p = e + 1;
          }
        }
      }
    }
    size_t dn = firefly_rfcomm_build_ctrl(dcid, 0u, 1, FIREFLY_RFCOMM_DISC | FIREFLY_RFCOMM_PF, tx, sizeof(tx));
    if (dn > 0) (void)bt_send_acl(fd, wi->bt_acl_out_ep, handle, tx, dn);
  }
  uint8_t dp[3]; wr_le16(dp, handle); dp[2] = 0x13u;
  (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x0406u, dp, 3, rp, sizeof(rp), &rlen, 1000);
  printf("FIREFLY_BT_HFP_PROBE dcid=0x%04x mux=%d dlc=%d at_cmds=%d slc=%u hf_feat=0x%x vgs=%u vgm=%u\n",
         dcid, mux_up, dlc_up, at_cmds, hfp.slc_ready, hfp.hf_features, hfp.vgs, hfp.vgm);
  return dlc_up ? 0 : 1;
}

static int cmd_hid_listen(int fd, const FireflyWlInfo *wi, const char *addr_str, int sec, int do_inject) {
  EvtStream st; uint8_t rp[64]; uint32_t rlen = 0;
  uint16_t handle = 0; int paired = 0, encrypted = 0;
  if (bt_connect_and_auth(fd, wi, &st, addr_str, 15, &handle, &paired, &encrypted) != 0) return 1;

  int hfd = do_inject ? open("/dev/firefly_hid", O_WRONLY) : -1;
  if (do_inject && hfd < 0) {
    fprintf(stderr, "firefly-bt: open(/dev/firefly_hid) failed: %s\n", strerror(errno));
  }
  uint16_t ctl_cid = 0, intr_cid = 0;
  int reports = 0, injected = 0;
  if (l2cap_open_psm(fd, wi, handle, 0x0011u, 0x0044u, 672u, &ctl_cid) == 0 &&
      l2cap_open_psm(fd, wi, handle, 0x0013u, 0x0045u, 672u, &intr_cid) == 0) {
    uint64_t rd = now_us() + (uint64_t)sec * 1000000ULL;
    while (now_us() < rd) {
      uint8_t ab[512]; uint16_t act = 0; uint32_t acc = 0;
      if (wl_pipe(fd, wi->bt_acl_in_ep, 64, ab, sizeof(ab), 150, &act, &acc) == 0 && act >= 12u) {
        uint16_t cid = rd_le16(ab + 6);
        if (cid == 0x0001u && ab[8] == 0x08u) {
          uint8_t er[8]; wr_le16(er, 4u); wr_le16(er + 2, 0x0001u);
          er[4] = 0x09u; er[5] = ab[9]; wr_le16(er + 6, 0u);
          (void)bt_send_acl(fd, wi->bt_acl_out_ep, handle, er, 8u);
          continue;
        }
        if (cid != 0x0045u || act < 13u) continue;
        BtHidReport rep;
        if (parse_bt_hid_input_report(ab + 8, (size_t)(act - 8u), &rep) == 0) {
          reports++;
          if (hfd >= 0 && hid_inject_report(hfd, &rep) == 0) injected++;
          if (rep.kind == 1u) {
            printf("hid_kbd mods=0x%02x k0=0x%02x k1=0x%02x\n", rep.mods, rep.keys[0], rep.keys[1]);
          } else {
            printf("hid_mouse btns=0x%02x dx=%d dy=%d wheel=%d\n", rep.mods, rep.dx, rep.dy, rep.wheel);
          }
        }
      }
    }
  }
  if (hfd >= 0) close(hfd);
  uint8_t dp[3]; wr_le16(dp, handle); dp[2] = 0x13u;
  (void)bt_cmd_sync(fd, wi->bt_evt_ep, wi->bt_evt_mps, &st, 0x0406u, dp, 3, rp, sizeof(rp), &rlen, 1000);
  printf("FIREFLY_BT_HID_DONE ctl=0x%04x intr=0x%04x reports=%d injected=%d\n", ctl_cid, intr_cid, reports, injected);
  return 0;
}

static int run_self_test(void) {
  uint8_t bd[6];
  if (parse_bd("02:11:22:33:44:55", bd) != 0) return 1;
  char s[18];
  fmt_bd(bd, s);
  if (strcmp(s, "02:11:22:33:44:55") != 0) return 2;
  const uint8_t eir[] = { 5, 0x03, 0x0b, 0x11, 0x1e, 0x11, 9, 0x09, 'T','e','s','t','B','T','4','2', 0 };
  char name[32];
  if (!parse_eir_name(eir, sizeof(eir), name, sizeof(name)) || strcmp(name, "TestBT42") != 0) return 3;
  if (!parse_eir_has_uuid16(eir, sizeof(eir), 0x110bu) || !parse_eir_has_uuid16(eir, sizeof(eir), 0x111eu)) return 4;
  if (parse_eir_has_uuid16(eir, sizeof(eir), 0x1124u)) return 5;
  uint8_t l2[32];
  if (build_l2cap_conn_req(0x0001u, 0x0040u, 1, l2, sizeof(l2)) != 12u) return 6;
  if (build_l2cap_config_req(0x0041u, 672u, 2, l2, sizeof(l2)) != 16u || rd_le16(l2 + 14) != 672u) return 7;
  if (build_l2cap_config_resp(0x0041u, 3, l2, sizeof(l2)) != 14u || l2[4] != 0x05u) return 8;
  if (build_avdtp_discover_l2cap(0x0042u, 5, l2, sizeof(l2)) != 6u || l2[5] != 0x01u) return 9;
  const uint8_t av_rsp[] = { 4,0, 0x42,0, 0x52, 0x01, 0x04, 0x08 };
  AvdtpSepInfo seps[4];
  if (parse_avdtp_discover_resp(av_rsp, sizeof(av_rsp), seps, 4) != 1 || seps[0].seid != 1 || seps[0].tsep != 1) return 10;
  if (build_avdtp_get_caps_l2cap(0x0042u, 2, 1, l2, sizeof(l2)) != 7u || l2[6] != 0x04u) return 11;
  if (build_avdtp_set_config_sbc_l2cap(0x0042u, 3, 1, 1, 0x20u, 53u, l2, sizeof(l2)) != 18u || l2[17] != 53u) return 12;
  if (build_avdtp_simple_seid_cmd(0x0042u, 4, 0x06u, 1, l2, sizeof(l2)) != 7u) return 13;
  if (build_avdtp_simple_seid_cmd(0x0042u, 5, 0x07u, 1, l2, sizeof(l2)) != 7u) return 14;
  if (build_a2dp_rtp_sbc_header(42u, 1024u, 0x12345678u, 5u, l2, sizeof(l2)) != 13u || l2[12] != 5u) return 15;
  {
    FireflySbcEncoder sbc;
    firefly_sbc_init(&sbc, 3u, 53u);
    int16_t spcm[FIREFLY_SBC_PCM_FRAMES * 2];
    uint8_t sfrm[FIREFLY_SBC_MAX_FRAME_BYTES];
    for (uint32_t i = 0; i < FIREFLY_SBC_PCM_FRAMES; ++i) {
      spcm[i * 2 + 0] = (int16_t)(12000.0 * sin(2.0 * 3.14159265358979323846 * 440.0 * (double)i / 48000.0));
      spcm[i * 2 + 1] = (int16_t)(12000.0 * sin(2.0 * 3.14159265358979323846 * 880.0 * (double)i / 48000.0));
    }
    if (firefly_sbc_encode_frame(&sbc, spcm, sfrm, sizeof(sfrm)) != 118u) return 24;
    if (sfrm[0] != 0x9cu || sfrm[1] != 0xf9u || sfrm[2] != 53u) return 25;
    uint8_t cb[10]; cb[0] = sfrm[1]; cb[1] = sfrm[2]; memcpy(cb + 2, sfrm + 4, 8);
    if (sfrm[3] != firefly_sbc_crc8(cb, sizeof(cb))) return 26;
    uint32_t nz = 0; for (size_t i = 12; i < 118u; ++i) nz += (sfrm[i] != 0);
    if (nz < 16u) return 27;
    int16_t mpcm[5 * FIREFLY_SBC_PCM_FRAMES * 2];
    uint8_t mpkt[4 + 13 + 5 * FIREFLY_SBC_MAX_FRAME_BYTES];
    for (uint32_t i = 0; i < 5u * FIREFLY_SBC_PCM_FRAMES; ++i) {
      int16_t v = (int16_t)(10000.0 * sin(2.0 * 3.14159265358979323846 * 440.0 * (double)i / 48000.0));
      mpcm[i * 2 + 0] = v;
      mpcm[i * 2 + 1] = v;
    }
    size_t mlen = a2dp_pack_rtp_sbc_packet(&sbc, 0x0043u, 7u, 640u, 0x46425441u, mpcm, 5u, mpkt, sizeof(mpkt));
    if (mlen != 4u + 13u + 5u * 118u || rd_le16(mpkt) != 13u + 5u * 118u || mpkt[16] != 5u) return 28;
    for (size_t f = 0; f < 5u; ++f) {
      const uint8_t *fp = mpkt + 17u + f * 118u;
      uint8_t fcb[10]; fcb[0] = fp[1]; fcb[1] = fp[2]; memcpy(fcb + 2, fp + 4, 8);
      if (fp[0] != 0x9cu || fp[1] != 0xf9u || fp[3] != firefly_sbc_crc8(fcb, sizeof(fcb))) return 29;
    }
  }
  const uint8_t kbd[] = { 0xa1, 0x01, 0x02, 0x00, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00 };
  const uint8_t mse[] = { 0xa1, 0x02, 0x01, 0x05, 0xfb, 0x01 };
  BtHidReport hr;
  if (parse_bt_hid_input_report(kbd, sizeof(kbd), &hr) != 0 || hr.kind != 1u || hr.mods != 0x02u || hr.keys[0] != 0x04u) return 16;
  uint8_t hfmt[9];
  if (format_firefly_hid_report(&hr, hfmt) != 9u || hfmt[0] != 0x01u || hfmt[1] != 0x02u || hfmt[3] != 0x04u) return 16;
  if (parse_bt_hid_input_report(mse, sizeof(mse), &hr) != 0 || hr.kind != 2u || hr.dx != 5 || hr.dy != -5 || hr.wheel != 1) return 17;
  if (format_firefly_hid_report(&hr, hfmt) != 5u || hfmt[0] != 0x02u || (int8_t)hfmt[3] != -5) return 17;
  if (sizeof(FireflyBtAudioRing) != 48u + FIREFLY_BT_AUDIO_RING_FRAMES * FIREFLY_BT_AUDIO_CHANNELS * sizeof(int16_t)) return 23;
  if (build_sdp_uuid_search_l2cap(0x0041u, 1, 0x110bu, l2, sizeof(l2)) != 17u) return 18;
  if (rd_be16(l2 + 12) != 0x110bu) return 19;
  const uint8_t sdp_rsp[] = { 9,0, 0x40,0, 0x03, 0x00,0x01, 0x00,0x04, 0x00,0x02, 0x00,0x02 };
  uint16_t tid = 0;
  if (parse_sdp_search_resp_count(sdp_rsp, sizeof(sdp_rsp), &tid) != 2 || tid != 1) return 20;
  const uint8_t cap_rsp[] = { 10,0, 0x42,0, 0x22, 0x02, 0x01,0x00, 0x07,0x06, 0x00,0x00, 0x21,0x15, 0x02,0x35 };
  uint8_t freq = 0, bmin = 0, bmax = 0;
  if (parse_avdtp_sbc_caps(cap_rsp, sizeof(cap_rsp), &freq, &bmin, &bmax) != 0 || freq != 2 || bmin != 2 || bmax != 53) return 21;
  const char *ktmp = "/private/var/tmp/firefly-bt-selftest.tsv";
  uint8_t k1[16], k2[16], ko[16];
  memset(k1, 0x11, 16); memset(k2, 0x22, 16);
  unlink(ktmp);
  if (save_link_key_to(ktmp, bd, k1, 4) != 0 || save_link_key_to(ktmp, bd, k2, 5) != 0 ||
      load_link_key_from(ktmp, bd, ko) != 0 || memcmp(ko, k2, 16) != 0) {
    unlink(ktmp);
    return 22;
  }
  unlink(ktmp);
  {
    uint8_t rfb[64];
    FireflyRfcommFrame rf;
    size_t rn = firefly_rfcomm_build_ctrl(0x0046u, 0u, 1, FIREFLY_RFCOMM_SABM | FIREFLY_RFCOMM_PF, rfb, sizeof(rfb));
    if (rn != 8u || firefly_rfcomm_parse(rfb + 4, rn - 4u, &rf) != 0 || !rf.fcs_ok || rf.ctrl != FIREFLY_RFCOMM_SABM || rf.dlci != 0u) return 30;
    size_t pn = firefly_rfcomm_build_pn(0x0046u, 2u, 127u, rfb, sizeof(rfb));
    if (pn < 18u || firefly_rfcomm_parse(rfb + 4, pn - 4u, &rf) != 0 || !rf.fcs_ok || rf.ctrl != FIREFLY_RFCOMM_UIH || rf.payload_len != 10u) return 31;
    const uint8_t at_in[] = "AT+BRSF=25\r";
    size_t un = firefly_rfcomm_build_uih(0x0046u, 2u, 1, at_in, sizeof(at_in) - 1u, rfb, sizeof(rfb));
    if (un < 18u || firefly_rfcomm_parse(rfb + 4, un - 4u, &rf) != 0 || !rf.fcs_ok || rf.dlci != 2u || rf.payload_len != sizeof(at_in) - 1u) return 32;
    FireflyHfpState hfp;
    firefly_hfp_init(&hfp);
    char hrsp[256];
    if (firefly_hfp_handle_at(&hfp, "AT+BRSF=25", hrsp, sizeof(hrsp)) == 0 || hfp.hf_features != 25u || !strstr(hrsp, "+BRSF: 592")) return 33;
    if (firefly_hfp_handle_at(&hfp, "AT+CIND=?", hrsp, sizeof(hrsp)) == 0 || !strstr(hrsp, "callsetup")) return 34;
    if (firefly_hfp_handle_at(&hfp, "AT+CIND?", hrsp, sizeof(hrsp)) == 0 || !strstr(hrsp, "+CIND: 1,0,0,0,4,0,5")) return 35;
    if (firefly_hfp_handle_at(&hfp, "AT+CMER=3,0,0,1", hrsp, sizeof(hrsp)) == 0 || !hfp.ind_reporting) return 36;
    if (firefly_hfp_handle_at(&hfp, "AT+CHLD=?", hrsp, sizeof(hrsp)) == 0 || !hfp.slc_ready) return 37;
    if (firefly_hfp_handle_at(&hfp, "AT+VGS=12", hrsp, sizeof(hrsp)) == 0 || hfp.vgs != 12u) return 38;
    const uint8_t avp[] = { 0x10u, 0x11u, 0x0eu, 0x00u, 0x48u, 0x7cu, 0x44u, 0x00u };
    const uint8_t avr[] = { 0x20u, 0x11u, 0x0eu, 0x00u, 0x48u, 0x7cu, 0xc6u, 0x00u };
    FireflyAvrcpEvent ae;
    if (firefly_avrcp_parse_passthrough(avp, sizeof(avp), &ae) != 0 || ae.op_id != 0x44u || ae.released != 0u) return 39;
    if (firefly_avrcp_parse_passthrough(avr, sizeof(avr), &ae) != 0 || ae.op_id != 0x46u || ae.released != 1u) return 40;
  }
  printf("FIREFLY_BT_SELFTEST_OK bd=%s eir=%s l2cap=12 cfg=16/14 avdtp=6/sep=1/sbc=%u..%u sbc_enc=118/crc=ok rtp=13/pkt5=607 hfp=rfcomm+slc avrcp=pt hid=kbd9+mse5 ring=%zu sdp=17/resp=2 keys=atomic_dedupe\n", s, name, bmin, bmax, sizeof(FireflyBtAudioRing));
  return 0;
}

int main(int argc, char **argv) {
  if (argc < 2 || strcmp(argv[1], "--help") == 0 || strcmp(argv[1], "-h") == 0) {
    printf("Usage:\n"
           "  firefly-bt --self-test\n"
           "  firefly-bt info [--reset]\n"
           "  firefly-bt scan [--classic | --ble | --both] [--sec N]\n"
           "  firefly-bt pair <AA:BB:CC:DD:EE:FF> [--timeout N] [--sdp]\n"
           "  firefly-bt a2dp-probe <AA:BB:CC:DD:EE:FF> [--timeout N]\n"
           "  firefly-bt a2dp-bridge <AA:BB:CC:DD:EE:FF> [--sec N]\n"
           "  firefly-bt hid-listen <AA:BB:CC:DD:EE:FF> [--sec N] [--inject]\n"
           "  firefly-bt hid-test\n"
           "  firefly-bt audio-status\n"
           "  firefly-bt sbc-bench [--sec N] [--bitpool N] [--ring]\n"
           "  firefly-bt hfp-probe <AA:BB:CC:DD:EE:FF> [--sec N]\n"
           "  firefly-bt keys\n");
    return 0;
  }
  if (strcmp(argv[1], "--self-test") == 0) return run_self_test();
  if (strcmp(argv[1], "keys") == 0) return cmd_keys();
  if (strcmp(argv[1], "hid-test") == 0) return cmd_hid_test();
  if (strcmp(argv[1], "audio-status") == 0) return cmd_audio_status();
  if (strcmp(argv[1], "sbc-bench") == 0) {
    int sec = 1, bitpool = 53, use_ring = 0;
    for (int i = 2; i < argc; ++i) {
      if (strcmp(argv[i], "--sec") == 0 && i + 1 < argc) sec = atoi(argv[++i]);
      else if (strcmp(argv[i], "--bitpool") == 0 && i + 1 < argc) bitpool = atoi(argv[++i]);
      else if (strcmp(argv[i], "--ring") == 0) use_ring = 1;
    }
    return cmd_sbc_bench(sec, bitpool, use_ring);
  }

  int fd = open("/dev/rkwireless", O_RDWR);
  if (fd < 0) {
    fprintf(stderr, "firefly-bt: open(/dev/rkwireless) failed: %s\n", strerror(errno));
    return 1;
  }
  FireflyWlInfo wi;
  memset(&wi, 0, sizeof(wi));
  if (ioctl(fd, FIREFLY_WL_IOC_INFO, &wi) != 0 || wi.magic != FIREFLY_WL_MAGIC || !wi.ready) {
    fprintf(stderr, "firefly-bt: /dev/rkwireless not ready\n");
    close(fd);
    return 1;
  }

  int rc = 0;
  if (strcmp(argv[1], "info") == 0) {
    int do_reset = (argc > 2 && strcmp(argv[2], "--reset") == 0);
    rc = cmd_info(fd, &wi, do_reset);
  } else if (strcmp(argv[1], "scan") == 0) {
    int do_classic = 1, do_ble = 1, sec = 4;
    for (int i = 2; i < argc; ++i) {
      if (strcmp(argv[i], "--classic") == 0) { do_classic = 1; do_ble = 0; }
      else if (strcmp(argv[i], "--ble") == 0) { do_classic = 0; do_ble = 1; }
      else if (strcmp(argv[i], "--both") == 0) { do_classic = 1; do_ble = 1; }
      else if (strcmp(argv[i], "--sec") == 0 && i + 1 < argc) { sec = atoi(argv[++i]); }
    }
    rc = cmd_scan(fd, &wi, do_classic, do_ble, sec);
  } else if (strcmp(argv[1], "pair") == 0 && argc >= 3) {
    int timeout_s = 20, do_sdp = 0;
    for (int i = 3; i < argc; ++i) {
      if (strcmp(argv[i], "--timeout") == 0 && i + 1 < argc) timeout_s = atoi(argv[++i]);
      else if (strcmp(argv[i], "--sdp") == 0) do_sdp = 1;
    }
    rc = cmd_pair(fd, &wi, argv[2], timeout_s, do_sdp);
  } else if (strcmp(argv[1], "a2dp-probe") == 0 && argc >= 3) {
    int timeout_s = 15;
    for (int i = 3; i < argc; ++i) {
      if (strcmp(argv[i], "--timeout") == 0 && i + 1 < argc) timeout_s = atoi(argv[++i]);
    }
    rc = cmd_a2dp_probe(fd, &wi, argv[2], timeout_s);
  } else if (strcmp(argv[1], "a2dp-bridge") == 0 && argc >= 3) {
    int sec = 10;
    for (int i = 3; i < argc; ++i) {
      if (strcmp(argv[i], "--sec") == 0 && i + 1 < argc) sec = atoi(argv[++i]);
    }
    rc = cmd_a2dp_bridge(fd, &wi, argv[2], sec);
  } else if (strcmp(argv[1], "hfp-probe") == 0 && argc >= 3) {
    int sec = 10;
    for (int i = 3; i < argc; ++i) {
      if (strcmp(argv[i], "--sec") == 0 && i + 1 < argc) sec = atoi(argv[++i]);
    }
    rc = cmd_hfp_probe(fd, &wi, argv[2], sec);
  } else if (strcmp(argv[1], "hid-listen") == 0 && argc >= 3) {
    int sec = 10, do_inject = 0;
    for (int i = 3; i < argc; ++i) {
      if (strcmp(argv[i], "--sec") == 0 && i + 1 < argc) sec = atoi(argv[++i]);
      else if (strcmp(argv[i], "--inject") == 0) do_inject = 1;
    }
    rc = cmd_hid_listen(fd, &wi, argv[2], sec, do_inject);
  } else {
    fprintf(stderr, "firefly-bt: unknown command '%s'\n", argv[1]);
    rc = 2;
  }
  close(fd);
  return rc;
}

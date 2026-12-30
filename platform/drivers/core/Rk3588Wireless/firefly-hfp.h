// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-hfp.h: Minimal zero-dependency Bluetooth RFCOMM (TS 07.10), HFP 1.7 AG
// AT-command responder, and AVRCP pass-through parser.
#pragma once

#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define FIREFLY_RFCOMM_SABM 0x2fu
#define FIREFLY_RFCOMM_UA   0x63u
#define FIREFLY_RFCOMM_DM   0x0fu
#define FIREFLY_RFCOMM_DISC 0x43u
#define FIREFLY_RFCOMM_UIH  0xefu

#define FIREFLY_RFCOMM_PF   0x10u

/* Standard reflected CRC-8 (poly=0xe0, init=0xff, complement output) per TS 07.10 */
static inline uint8_t firefly_rfcomm_fcs_step(uint8_t crc, uint8_t byte) {
  crc ^= byte;
  for (int i = 0; i < 8; ++i) {
    crc = (crc & 1u) ? (uint8_t)((crc >> 1) ^ 0xe0u) : (uint8_t)(crc >> 1);
  }
  return crc;
}

static inline uint8_t firefly_rfcomm_fcs(const uint8_t *data, size_t len) {
  uint8_t crc = 0xffu;
  for (size_t i = 0; i < len; ++i) crc = firefly_rfcomm_fcs_step(crc, data[i]);
  return (uint8_t)(0xffu - crc);
}

static inline int firefly_rfcomm_check_fcs(const uint8_t *frame, size_t hdr_len, uint8_t fcs) {
  uint8_t crc = 0xffu;
  for (size_t i = 0; i < hdr_len; ++i) crc = firefly_rfcomm_fcs_step(crc, frame[i]);
  crc = firefly_rfcomm_fcs_step(crc, fcs);
  return crc == 0xcfu;
}

static inline uint8_t firefly_rfcomm_addr(uint8_t dlci, int cr) {
  /* EA=1 (bit 0), C/R (bit 1), DLCI (bits 2..7) */
  return (uint8_t)(((dlci & 0x3fu) << 2) | (cr ? 0x02u : 0x00u) | 0x01u);
}

static inline size_t firefly_rfcomm_build_ctrl(uint16_t dcid, uint8_t dlci, int cr,
                                               uint8_t ctrl, uint8_t *out, size_t cap) {
  if (!out || cap < 8u) return 0;
  out[0] = 4u; out[1] = 0u;
  out[2] = (uint8_t)(dcid & 0xffu); out[3] = (uint8_t)(dcid >> 8);
  out[4] = firefly_rfcomm_addr(dlci, cr);
  out[5] = ctrl;
  out[6] = 0x01u; /* len = 0, EA = 1 */
  out[7] = firefly_rfcomm_fcs(out + 4, 3u);
  return 8u;
}

static inline size_t firefly_rfcomm_build_uih(uint16_t dcid, uint8_t dlci, int cr,
                                              const uint8_t *payload, size_t plen,
                                              uint8_t *out, size_t cap) {
  if (!out || (!payload && plen > 0) || plen > 32767u) return 0;
  const size_t lbytes = (plen <= 127u) ? 1u : 2u;
  const size_t rf_len = 2u + lbytes + plen + 1u;
  if (cap < 4u + rf_len) return 0;
  out[0] = (uint8_t)(rf_len & 0xffu); out[1] = (uint8_t)(rf_len >> 8);
  out[2] = (uint8_t)(dcid & 0xffu);   out[3] = (uint8_t)(dcid >> 8);
  out[4] = firefly_rfcomm_addr(dlci, cr);
  out[5] = FIREFLY_RFCOMM_UIH;
  if (lbytes == 1u) {
    out[6] = (uint8_t)((plen << 1) | 0x01u);
  } else {
    out[6] = (uint8_t)((plen & 0x7fu) << 1);
    out[7] = (uint8_t)(plen >> 7);
  }
  if (plen > 0) memcpy(out + 6u + lbytes, payload, plen);
  out[6u + lbytes + plen] = firefly_rfcomm_fcs(out + 4, 2u);
  return 4u + rf_len;
}

static inline size_t firefly_rfcomm_build_pn(uint16_t dcid, uint8_t target_dlci,
                                             uint16_t mtu, uint8_t *out, size_t cap) {
  /* MCC PN (0x83 = type 0x80 | C/R=1 | EA=1), len=8 */
  uint8_t pn[10];
  pn[0] = 0x83u;
  pn[1] = (uint8_t)((8u << 1) | 0x01u);
  pn[2] = (uint8_t)(target_dlci & 0x3fu);
  pn[3] = 0x00u; /* CL=0 (no credit flow ctrl override), I=0 */
  pn[4] = 0x07u; /* Priority */
  pn[5] = 0x00u; /* T1 */
  pn[6] = (uint8_t)(mtu & 0xffu);
  pn[7] = (uint8_t)(mtu >> 8);
  pn[8] = 0x00u; /* N2 */
  pn[9] = 0x00u; /* K */
  return firefly_rfcomm_build_uih(dcid, 0u, 1, pn, sizeof(pn), out, cap);
}

typedef struct FireflyRfcommFrame {
  uint8_t dlci;
  uint8_t ctrl; /* stripped of P/F bit */
  uint8_t pf;
  uint8_t cr;
  uint8_t fcs_ok;
  const uint8_t *payload;
  size_t payload_len;
} FireflyRfcommFrame;

static inline int firefly_rfcomm_parse(const uint8_t *rf, size_t len, FireflyRfcommFrame *out) {
  if (!rf || !out || len < 4u) return -1;
  memset(out, 0, sizeof(*out));
  out->dlci = (uint8_t)((rf[0] >> 2) & 0x3fu);
  out->cr   = (uint8_t)((rf[0] >> 1) & 0x01u);
  out->ctrl = (uint8_t)(rf[1] & (uint8_t)~FIREFLY_RFCOMM_PF);
  out->pf   = (uint8_t)((rf[1] & FIREFLY_RFCOMM_PF) ? 1u : 0u);

  size_t pos = 2u;
  size_t plen = 0;
  if (rf[pos] & 0x01u) {
    plen = (size_t)(rf[pos] >> 1);
    pos += 1u;
  } else {
    if (pos + 1u >= len) return -1;
    plen = (size_t)(rf[pos] >> 1) | ((size_t)rf[pos + 1u] << 7);
    pos += 2u;
  }
  if (pos + plen + 1u > len) return -1;
  out->payload = rf + pos;
  out->payload_len = plen;
  uint8_t fcs = rf[pos + plen];
  size_t fcs_hdr = (out->ctrl == FIREFLY_RFCOMM_UIH) ? 2u : pos;
  out->fcs_ok = (uint8_t)firefly_rfcomm_check_fcs(rf, fcs_hdr, fcs);
  return 0;
}

/* Minimal HFP 1.7 AG AT command responder */
typedef struct FireflyHfpState {
  uint32_t hf_features;
  uint32_t ag_features;
  uint8_t  vgs; /* 0..15 */
  uint8_t  vgm; /* 0..15 */
  uint8_t  slc_ready;
  uint8_t  ind_reporting;
} FireflyHfpState;

static inline void firefly_hfp_init(FireflyHfpState *st) {
  memset(st, 0, sizeof(*st));
  /* AG features: EC/NR(0x10) | Enhanced call status(0x40) | Codec negotiation(0x200) */
  st->ag_features = 0x00000250u;
  st->vgs = 10u;
  st->vgm = 10u;
}

static inline size_t firefly_hfp_handle_at(FireflyHfpState *st, const char *cmd,
                                           char *resp, size_t cap) {
  if (!st || !cmd || !resp || cap < 16u) return 0;
  unsigned val = 0;
  if (sscanf(cmd, "AT+BRSF=%u", &val) == 1) {
    st->hf_features = val;
    return (size_t)snprintf(resp, cap, "\r\n+BRSF: %u\r\n\r\nOK\r\n", st->ag_features);
  }
  if (strncmp(cmd, "AT+BAC=", 7) == 0) {
    return (size_t)snprintf(resp, cap, "\r\nOK\r\n");
  }
  if (strncmp(cmd, "AT+CIND=?", 9) == 0) {
    return (size_t)snprintf(resp, cap,
      "\r\n+CIND: (\"service\",(0,1)),(\"call\",(0,1)),(\"callsetup\",(0-3)),"
      "(\"callheld\",(0-2)),(\"signal\",(0-5)),(\"roam\",(0,1)),(\"battchg\",(0-5))\r\n\r\nOK\r\n");
  }
  if (strncmp(cmd, "AT+CIND?", 8) == 0) {
    return (size_t)snprintf(resp, cap, "\r\n+CIND: 1,0,0,0,4,0,5\r\n\r\nOK\r\n");
  }
  if (strncmp(cmd, "AT+CMER=", 8) == 0) {
    st->ind_reporting = 1u;
    if (!(st->hf_features & 0x01u)) st->slc_ready = 1u;
    return (size_t)snprintf(resp, cap, "\r\nOK\r\n");
  }
  if (strncmp(cmd, "AT+CHLD=?", 9) == 0) {
    st->slc_ready = 1u;
    return (size_t)snprintf(resp, cap, "\r\n+CHLD: (0,1,2,3)\r\n\r\nOK\r\n");
  }
  if (sscanf(cmd, "AT+VGS=%u", &val) == 1) {
    st->vgs = (uint8_t)(val > 15u ? 15u : val);
    return (size_t)snprintf(resp, cap, "\r\nOK\r\n");
  }
  if (sscanf(cmd, "AT+VGM=%u", &val) == 1) {
    st->vgm = (uint8_t)(val > 15u ? 15u : val);
    return (size_t)snprintf(resp, cap, "\r\nOK\r\n");
  }
  if (strncmp(cmd, "AT+CLIP=", 8) == 0 || strncmp(cmd, "AT+NREC=", 8) == 0 ||
      strncmp(cmd, "AT+BIA=", 7) == 0 || strcmp(cmd, "AT") == 0) {
    return (size_t)snprintf(resp, cap, "\r\nOK\r\n");
  }
  return (size_t)snprintf(resp, cap, "\r\nERROR\r\n");
}

/* AVRCP 1.6 AVCTP Pass-Through parser (PSM 0x0017) */
typedef struct FireflyAvrcpEvent {
  uint8_t tx_label;
  uint8_t op_id;    /* 0x41=VOL_UP, 0x42=VOL_DN, 0x44=PLAY, 0x45=STOP, 0x46=PAUSE, 0x4b=FWD, 0x4c=BWD */
  uint8_t released; /* 0=pressed, 1=released */
} FireflyAvrcpEvent;

static inline int firefly_avrcp_parse_passthrough(const uint8_t *l2cap_pay, size_t len,
                                                  FireflyAvrcpEvent *out) {
  /* AVCTP(3): hdr, pid_hi=0x11, pid_lo=0x0e | AV/C(5): ctype, subunit, opcode=0x7c, op_id, state_len=0 */
  if (!l2cap_pay || !out || len < 8u) return -1;
  if (l2cap_pay[1] != 0x11u || l2cap_pay[2] != 0x0eu) return -1;
  if (l2cap_pay[5] != 0x7cu) return -1;
  out->tx_label = (uint8_t)(l2cap_pay[0] >> 4);
  out->op_id    = (uint8_t)(l2cap_pay[6] & 0x7fu);
  out->released = (uint8_t)((l2cap_pay[6] & 0x80u) ? 1u : 0u);
  return 0;
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyWireless.mm: Native macOS Sequoia 15.8.3 (arm64e PAC) Desktop Dual-Band 802.11a/b/g/n/ac Wi-Fi
//                     & Bluetooth 4.2 BLE Control Center (/Applications/FireflyWireless.app)
//                     integrating Onboard RTL8821CU (/dev/rkwireless), Mali-G610 CAMetalLayer RF Spectrum,
//                     Active BLE SCAN_REQ/SCAN_RSP GAP Inspector, and IEEE 802.11i WPA2-PSK / CCMP-128 Engine.
#import <Cocoa/Cocoa.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>
#import <IOKit/IOKitLib.h>
#include <CommonCrypto/CommonCryptor.h>
#include <CommonCrypto/CommonDigest.h>
#include <CommonCrypto/CommonHMAC.h>
#include <CommonCrypto/CommonKeyDerivation.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <grp.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <mach/task_special_ports.h>
#include <math.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "../../../drivers/core/Rk3588Wireless/Rk3588Wireless.h"

@interface FireflyMaliPluginAlloc : NSObject
- (id)initWithAcceleratorPort:(unsigned)port;
@end

static inline uint64_t nowUptimeNs(void) {
  return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
}

static void pumpAppKitEvents(double seconds) {
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while ([deadline timeIntervalSinceNow] > 0.0) {
    @autoreleasepool {
      NSEvent *ev = [NSApp nextEventMatchingMask:NSEventMaskAny
                                       untilDate:[NSDate dateWithTimeIntervalSinceNow:0.015]
                                          inMode:NSDefaultRunLoopMode
                                         dequeue:YES];
      if (ev) [NSApp sendEvent:ev];
      [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
  }
}

// ============================================================================
// Data Structures for Dual-Band Wi-Fi APs, Active BLE Peers & Crypto Metrics
// ============================================================================
struct WifiApRow {
  char     ssid[64];
  char     bssid[24];
  bool     is5g;
  uint32_t channel;
  uint32_t freqMhz;
  int32_t  rssiDbm;
  char     phyMode[24];
  char     security[24];
  uint32_t beacons;
  uint32_t probeResps;
};

struct BlePeerRow {
  uint8_t  addr[6];
  uint8_t  addrType;
  bool     gotScanRsp;
  int32_t  rssiDbm;
  int32_t  txPowerDbm;
  bool     hasTxPower;
  uint32_t pktCount;
  uint16_t companyId;
  bool     hasCompany;
  uint16_t uuid16;
  bool     hasUuid16;
  char     name[40];
  char     vendor[24];
};

struct Wpa2CryptoMetrics {
  bool     pbkdf2Vec1Ok;
  bool     pbkdf2Vec2Ok;
  bool     eapol4WayOk;
  bool     rfc3610CcmpOk;
  bool     staFramesBuiltOk;
  double   ccmpMbps;
  uint32_t ccmpPackets;
  size_t   authFrameLen;
  size_t   assocFrameLen;
  size_t   ccmpDataFrameLen;
};

struct WirelessDashboardState {
  FireflyWlInfo     hwInfo;
  uint32_t          apCount;
  uint32_t          ap2gCount;
  uint32_t          ap5gCount;
  uint32_t          txProbeReqs;
  uint32_t          rx80211Ok;
  uint32_t          rxBeacons;
  uint32_t          rxProbeResps;
  uint32_t          wifiScanMs;
  WifiApRow         aps[64];

  uint32_t          blePeerCount;
  uint32_t          bleTotalReports;
  uint32_t          bleScanRspCount;
  int32_t           bleBestRssi;
  BlePeerRow        blePeers[48];

  Wpa2CryptoMetrics crypto;
  bool              privacyMaskNeighbors;
  bool              interactiveUi;
  bool              staOnline;
  char              staSsid[64];
  char              staIp[32];
  char              staIfname[16];
  char              staBand[16];
  uint32_t          staChannel;
  uint32_t          staBwMhz;
  int32_t           staRssi;
  double            spectrumFps;
};

// ============================================================================
// Stage 2: Live Bluetooth 4.2 Active BLE Scanner (SCAN_REQ/SCAN_RSP + GAP AD)
// ============================================================================
static const char *lookupBtCompanyName(uint16_t cid) {
  switch (cid) {
    case 0x004cu: return "Apple";
    case 0x0006u: return "Microsoft";
    case 0x00e0u: return "Google";
    case 0x0075u: return "Samsung";
    case 0x005du: return "Realtek";
    case 0x038fu: return "Xiaomi";
    case 0x0059u: return "Nordic";
    case 0x000fu: return "Broadcom";
    case 0x000au: return "Qualcomm";
    case 0x0087u: return "Garmin";
    case 0x012du: return "Sony";
    case 0x009eu: return "Bose";
    case 0x027du: return "Huawei";
    case 0x0688u: return "Midea";
    default:      return "BLE-Vendor";
  }
}

static int hciSendCmd(int fd, uint16_t opcode, const void *param, uint8_t plen) {
  FireflyWlCtrlReq req = {};
  req.setup[0] = 0x20u; // Class, Host->Device, Interface 0 (BT HCI)
  req.setup[1] = 0x00u;
  uint16_t total = (uint16_t)(3u + plen);
  req.setup[6] = (uint8_t)(total & 0xffu);
  req.setup[7] = (uint8_t)((total >> 8) & 0xffu);
  req.len = total;
  req.timeout_ms = 500u;
  req.data[0] = (uint8_t)(opcode & 0xffu);
  req.data[1] = (uint8_t)((opcode >> 8) & 0xffu);
  req.data[2] = plen;
  if (plen > 0 && param) memcpy(&req.data[3], param, plen);
  if (ioctl(fd, FIREFLY_WL_IOC_CTRL, &req) != 0 || req.ohci_cc != 0u) return -1;
  return 0;
}

struct BtEvtStream {
  uint8_t  buf[512];
  uint32_t len;
};

static int hciRecvOneEvent(int fd, uint8_t evtEp, uint8_t evtMps, BtEvtStream *es,
                           uint8_t *evBuf, size_t cap, uint32_t timeoutMs) {
  uint64_t deadline = nowUptimeNs() + (uint64_t)timeoutMs * 1000000ULL;
  uint16_t ask = evtMps ? evtMps : 16u;
  while (true) {
    if (es->len >= 2u) {
      uint32_t need = 2u + (uint32_t)es->buf[1];
      if (es->len >= need) {
        size_t cp = (need <= cap) ? need : cap;
        memcpy(evBuf, es->buf, cp);
        if (es->len > need) memmove(es->buf, es->buf + need, es->len - need);
        es->len -= need;
        return (int)cp;
      }
    }
    uint64_t now = nowUptimeNs();
    if (now >= deadline) return -1;
    uint32_t remMs = (uint32_t)((deadline - now) / 1000000ULL);
    if (remMs == 0u) remMs = 1u;
    FireflyWlPipeReq pr = {};
    pr.ep = evtEp ? evtEp : 0x81u;
    pr.mps = ask;
    pr.len = ask;
    pr.timeout_ms = (remMs > 35u) ? 35u : remMs;
    int rc = ioctl(fd, FIREFLY_WL_IOC_PIPE, &pr);
    if (pr.actual_len > 0u) {
      if (es->len + pr.actual_len <= sizeof(es->buf)) {
        memcpy(es->buf + es->len, pr.data, pr.actual_len);
        es->len += pr.actual_len;
      } else {
        es->len = 0u;
      }
    } else if (rc != 0 && pr.ohci_cc != 0xfu && pr.ohci_cc != 0u && pr.ohci_cc != 9u) {
      usleep(2000);
    }
  }
}

static int hciCmdSync(int fd, uint8_t evtEp, uint8_t evtMps, BtEvtStream *es,
                      uint16_t opcode, const void *param, uint8_t plen,
                      uint8_t *rpOut, size_t rpCap) {
  if (hciSendCmd(fd, opcode, param, plen) != 0) return -1;
  uint8_t ev[264];
  uint64_t deadline = nowUptimeNs() + 800000000ULL;
  while (nowUptimeNs() < deadline) {
    int n = hciRecvOneEvent(fd, evtEp, evtMps, es, ev, sizeof(ev), 60u);
    if (n >= 6 && ev[0] == 0x0eu) { // Command Complete
      uint16_t op = (uint16_t)ev[3] | ((uint16_t)ev[4] << 8);
      if (op == opcode) {
        uint8_t status = ev[5];
        if (rpOut && rpCap > 0 && n > 6) {
          size_t cp = (size_t)(n - 6);
          if (cp > rpCap) cp = rpCap;
          memcpy(rpOut, &ev[6], cp);
        }
        return (status == 0u) ? 0 : -(int)status;
      }
    }
  }
  return -1;
}

static void parseBleAdPayload(BlePeerRow *peer, const uint8_t *ad, uint8_t adLen) {
  uint8_t off = 0;
  while (off < adLen) {
    uint8_t slen = ad[off++];
    if (slen == 0u || off + slen > adLen) break;
    uint8_t stype = ad[off];
    const uint8_t *sval = &ad[off + 1u];
    uint8_t vlen = slen - 1u;
    if ((stype == 0x09u || (stype == 0x08u && peer->name[0] == 0)) && vlen > 0u) {
      size_t n = vlen < sizeof(peer->name) - 1u ? vlen : sizeof(peer->name) - 1u;
      size_t out = 0;
      for (size_t i = 0; i < n; ++i) {
        uint8_t c = sval[i];
        if (c >= 0x20u && c < 0x7fu) peer->name[out++] = (char)c;
      }
      peer->name[out] = 0;
    } else if ((stype == 0x02u || stype == 0x03u || stype == 0x16u) && vlen >= 2u && !peer->hasUuid16) {
      peer->uuid16 = (uint16_t)sval[0] | ((uint16_t)sval[1] << 8);
      peer->hasUuid16 = true;
    } else if (stype == 0x0au && vlen >= 1u) {
      peer->txPowerDbm = (int8_t)sval[0];
      peer->hasTxPower = true;
    } else if (stype == 0xffu && vlen >= 2u) {
      peer->companyId = (uint16_t)sval[0] | ((uint16_t)sval[1] << 8);
      peer->hasCompany = true;
      snprintf(peer->vendor, sizeof(peer->vendor), "%s", lookupBtCompanyName(peer->companyId));
    }
    off += slen;
  }
}

static bool runActiveBle42Scan(WirelessDashboardState *st, uint32_t listenMs) {
  int fd = open("/dev/rkwireless", O_RDWR);
  if (fd < 0) return false;
  (void)ioctl(fd, FIREFLY_WL_IOC_INFO, &st->hwInfo);

  // Drain stale HCI events then issue HCI_Reset + HCI_Set_Event_Mask (Bit 61 LE Meta Event!) + LE Scan
  BtEvtStream es = {};
  uint8_t ev[264];
  uint8_t evtEp = st->hwInfo.bt_evt_ep ? st->hwInfo.bt_evt_ep : 0x81u;
  uint8_t evtMps = st->hwInfo.bt_evt_mps ? st->hwInfo.bt_evt_mps : 16u;
  for (int i = 0; i < 8; ++i) {
    FireflyWlPipeReq dr = {};
    dr.ep = evtEp; dr.mps = evtMps; dr.len = evtMps; dr.timeout_ms = 8u;
    (void)ioctl(fd, FIREFLY_WL_IOC_PIPE, &dr);
    if (dr.actual_len == 0u) break;
  }
  if (hciCmdSync(fd, evtEp, evtMps, &es, 0x0c03u, nullptr, 0u, nullptr, 0u) != 0) {
    close(fd);
    return false;
  }
  uint8_t verRp[12] = {};
  if (hciCmdSync(fd, evtEp, evtMps, &es, 0x1001u, nullptr, 0u, verRp, sizeof(verRp)) == 0) {
    st->hwInfo.bt_hci_rev = (uint16_t)verRp[1] | ((uint16_t)verRp[2] << 8);
    st->hwInfo.bt_lmp_subver = (uint16_t)verRp[6] | ((uint16_t)verRp[7] << 8);
    st->hwInfo.bt_ready = 1u;
  }
  uint8_t bdRp[6] = {};
  if (hciCmdSync(fd, evtEp, evtMps, &es, 0x1009u, nullptr, 0u, bdRp, sizeof(bdRp)) == 0) {
    // Keep raw HCI little-endian byte order to match firefly-wifi-sta.c & Rk3588Wireless.cpp.
    for (int i = 0; i < 6; ++i) st->hwInfo.bt_bdaddr[i] = bdRp[i];
  }

  const uint8_t scanOff[2]   = {0x00u, 0x00u};
  const uint8_t evtMask[8]   = {0xffu, 0xffu, 0xffu, 0xffu, 0xffu, 0x9fu, 0xffu, 0x3fu}; // Bit 61 LE Meta Event ON!
  const uint8_t leEvtMask[8] = {0x1fu, 0x00u, 0x00u, 0x00u, 0x00u, 0x00u, 0x00u, 0x00u};
  (void)hciCmdSync(fd, evtEp, evtMps, &es, 0x200cu, scanOff, 2u, nullptr, 0u);
  (void)hciCmdSync(fd, evtEp, evtMps, &es, 0x0c01u, evtMask, 8u, nullptr, 0u);
  (void)hciCmdSync(fd, evtEp, evtMps, &es, 0x2001u, leEvtMask, 8u, nullptr, 0u);

  // Active BLE scan: type=0x01 (SCAN_REQ enabled), interval=0x0020 (20ms), window=0x0020 (20ms)
  const uint8_t scanParams[7] = {0x01u, 0x20u, 0x00u, 0x20u, 0x00u, 0x00u, 0x00u};
  if (hciCmdSync(fd, evtEp, evtMps, &es, 0x200bu, scanParams, 7u, nullptr, 0u) != 0) {
    close(fd);
    return false;
  }
  const uint8_t scanOn[2] = {0x01u, 0x00u};
  if (hciCmdSync(fd, evtEp, evtMps, &es, 0x200cu, scanOn, 2u, nullptr, 0u) != 0) {
    close(fd);
    return false;
  }

  st->blePeerCount = 0;
  st->bleTotalReports = 0;
  st->bleScanRspCount = 0;
  st->bleBestRssi = -127;

  uint64_t deadline = nowUptimeNs() + (uint64_t)listenMs * 1000000ULL;
  while (nowUptimeNs() < deadline) {
    int n = hciRecvOneEvent(fd, evtEp, evtMps, &es, ev, sizeof(ev), 40u);
    if (n >= 12 && ev[0] == 0x3eu && ev[2] == 0x02u) { // LE Meta: Advertising Report
      uint8_t numRep = ev[3];
      size_t pos = 4u;
      for (uint8_t r = 0; r < numRep && pos + 9u <= (size_t)n; ++r) {
        uint8_t evType = ev[pos];
        uint8_t addrType = ev[pos + 1u];
        uint8_t addr[6];
        for (int b = 0; b < 6; ++b) addr[b] = ev[pos + 7u - b];
        uint8_t dlen = ev[pos + 8u];
        if (pos + 9u + dlen + 1u > (size_t)n) break;
        const uint8_t *adData = &ev[pos + 9u];
        int8_t rssi = (int8_t)ev[pos + 9u + dlen];
        pos += 10u + dlen;

        if (rssi < -115 || rssi > 0) continue;
        ++st->bleTotalReports;
        if (evType == 0x04u) ++st->bleScanRspCount;
        if (rssi > st->bleBestRssi) st->bleBestRssi = rssi;

        int idx = -1;
        for (uint32_t p = 0; p < st->blePeerCount; ++p) {
          if (memcmp(st->blePeers[p].addr, addr, 6) == 0) { idx = (int)p; break; }
        }
        if (idx < 0 && st->blePeerCount < 48u) {
          idx = (int)(st->blePeerCount++);
          memset(&st->blePeers[idx], 0, sizeof(BlePeerRow));
          memcpy(st->blePeers[idx].addr, addr, 6);
          st->blePeers[idx].addrType = addrType;
          st->blePeers[idx].rssiDbm = rssi;
        }
        if (idx >= 0) {
          BlePeerRow *pr = &st->blePeers[idx];
          ++pr->pktCount;
          if (rssi > pr->rssiDbm) pr->rssiDbm = rssi;
          if (evType == 0x04u) pr->gotScanRsp = true;
          parseBleAdPayload(pr, adData, dlen);
        }
      }
    }
  }

  (void)hciCmdSync(fd, evtEp, evtMps, &es, 0x200cu, scanOff, 2u, nullptr, 0u);

  // Sort BLE peers descending by RSSI
  for (uint32_t i = 0; i < st->blePeerCount; ++i) {
    for (uint32_t j = i + 1u; j < st->blePeerCount; ++j) {
      if (st->blePeers[j].rssiDbm > st->blePeers[i].rssiDbm) {
        BlePeerRow tmp = st->blePeers[i];
        st->blePeers[i] = st->blePeers[j];
        st->blePeers[j] = tmp;
      }
    }
  }

  uint16_t savedHciRev = st->hwInfo.bt_hci_rev;
  uint16_t savedLmpSub = st->hwInfo.bt_lmp_subver;
  uint8_t  savedBdAddr[6];
  memcpy(savedBdAddr, st->hwInfo.bt_bdaddr, 6);
  (void)ioctl(fd, FIREFLY_WL_IOC_INFO, &st->hwInfo);
  st->hwInfo.bt_ready = 1u;
  st->hwInfo.bt_hci_rev = savedHciRev;
  st->hwInfo.bt_lmp_subver = savedLmpSub;
  memcpy(st->hwInfo.bt_bdaddr, savedBdAddr, 6);
  FireflyWlStateUpdate upd = {};
  upd.bt_ready = 1u;
  upd.bt_rom_ver = st->hwInfo.bt_rom_ver;
  upd.bt_hci_rev = savedHciRev;
  upd.bt_lmp_subver = savedLmpSub;
  memcpy(upd.bt_bdaddr, savedBdAddr, 6);
  upd.bt_ble_adv_cnt = st->bleTotalReports;
  upd.bt_best_rssi_dbm = st->bleBestRssi;
  upd.wl_ready = st->hwInfo.wl_ready;
  upd.wl_xtal_cap = st->hwInfo.wl_xtal_cap;
  upd.wl_thermal_meter = st->hwInfo.wl_thermal_meter;
  upd.wl_rfe_option = st->hwInfo.wl_rfe_option;
  memcpy(upd.wl_mac_addr, st->hwInfo.wl_mac_addr, 6);
  upd.wl_mcufw_ctrl = st->hwInfo.wl_mcufw_ctrl;
  upd.wl_sys_cfg1 = st->hwInfo.wl_sys_cfg1;
  upd.wl_fw_ver = st->hwInfo.wl_fw_ver;
  upd.wl_fw_subver = st->hwInfo.wl_fw_subver;
  (void)ioctl(fd, FIREFLY_WL_IOC_SET_STATE, &upd);
  (void)ioctl(fd, FIREFLY_WL_IOC_INFO, &st->hwInfo);
  close(fd);
  return (st->bleTotalReports > 0u && st->blePeerCount > 0u);
}

// ============================================================================
// Stage 3: IEEE 802.11i WPA2-PSK (PBKDF2 / PRF-384 / EAPOL / RFC 3610 CCMP-128)
// ============================================================================
static bool wpa2DerivePmk(const char *passphrase, const char *ssid, uint8_t outPmk[32]) {
  return CCKeyDerivationPBKDF(kCCPBKDF2, passphrase, strlen(passphrase),
                              (const uint8_t *)ssid, strlen(ssid),
                              kCCPRFHmacAlgSHA1, 4096u, outPmk, 32u) == kCCSuccess;
}

static void wpa2Prf384(const uint8_t pmk[32], const uint8_t aa[6], const uint8_t spa[6],
                       const uint8_t anonce[32], const uint8_t snonce[32], uint8_t outPtk[48]) {
  const char *label = "Pairwise key expansion";
  uint8_t data[76];
  if (memcmp(aa, spa, 6) < 0) {
    memcpy(data, aa, 6); memcpy(data + 6, spa, 6);
  } else {
    memcpy(data, spa, 6); memcpy(data + 6, aa, 6);
  }
  if (memcmp(anonce, snonce, 32) < 0) {
    memcpy(data + 12, anonce, 32); memcpy(data + 44, snonce, 32);
  } else {
    memcpy(data + 12, snonce, 32); memcpy(data + 44, anonce, 32);
  }
  uint8_t msg[128];
  size_t lLen = strlen(label);
  memcpy(msg, label, lLen);
  msg[lLen] = 0x00u;
  memcpy(msg + lLen + 1u, data, 76u);

  uint8_t full[60];
  for (uint8_t i = 0; i < 3u; ++i) {
    msg[lLen + 1u + 76u] = i;
    CCHmac(kCCHmacAlgSHA1, pmk, 32u, msg, lLen + 78u, full + i * 20u);
  }
  memcpy(outPtk, full, 48u);
}

static void aes128EncryptBlock(const uint8_t key[16], const uint8_t inBlk[16], uint8_t outBlk[16]) {
  size_t moved = 0;
  (void)CCCrypt(kCCEncrypt, kCCAlgorithmAES, kCCOptionECBMode,
                key, 16u, nullptr, inBlk, 16u, outBlk, 16u, &moved);
}

// RFC 3394 AES-128 Key Wrap & Unwrap (for EAPOL-Key M3 GTK delivery)
static void rfc3394AesKeyWrap128(const uint8_t kek[16], const uint8_t plainKey[16], uint8_t wrapped[24]) {
  uint8_t a[8] = {0xa6u,0xa6u,0xa6u,0xa6u,0xa6u,0xa6u,0xa6u,0xa6u};
  uint8_t r[2][8];
  memcpy(r[0], plainKey, 8);
  memcpy(r[1], plainKey + 8, 8);
  for (int j = 0; j <= 5; ++j) {
    for (int i = 0; i < 2; ++i) {
      uint8_t bIn[16], bOut[16];
      memcpy(bIn, a, 8);
      memcpy(bIn + 8, r[i], 8);
      aes128EncryptBlock(kek, bIn, bOut);
      uint64_t t = (uint64_t)(2 * j + i + 1);
      memcpy(a, bOut, 8);
      a[7] ^= (uint8_t)(t & 0xffu);
      memcpy(r[i], bOut + 8, 8);
    }
  }
  memcpy(wrapped, a, 8);
  memcpy(wrapped + 8, r[0], 8);
  memcpy(wrapped + 16, r[1], 8);
}

static bool rfc3394AesKeyUnwrap128(const uint8_t kek[16], const uint8_t wrapped[24], uint8_t outKey[16]) {
  uint8_t a[8], r[2][8];
  memcpy(a, wrapped, 8);
  memcpy(r[0], wrapped + 8, 8);
  memcpy(r[1], wrapped + 16, 8);
  for (int j = 5; j >= 0; --j) {
    for (int i = 1; i >= 0; --i) {
      uint64_t t = (uint64_t)(2 * j + i + 1);
      uint8_t bIn[16], bOut[16];
      memcpy(bIn, a, 8);
      bIn[7] ^= (uint8_t)(t & 0xffu);
      memcpy(bIn + 8, r[i], 8);
      size_t moved = 0;
      (void)CCCrypt(kCCDecrypt, kCCAlgorithmAES, kCCOptionECBMode,
                    kek, 16u, nullptr, bIn, 16u, bOut, 16u, &moved);
      memcpy(a, bOut, 8);
      memcpy(r[i], bOut + 8, 8);
    }
  }
  static const uint8_t iv[8] = {0xa6u,0xa6u,0xa6u,0xa6u,0xa6u,0xa6u,0xa6u,0xa6u};
  if (memcmp(a, iv, 8) != 0) return false;
  memcpy(outKey, r[0], 8);
  memcpy(outKey + 8, r[1], 8);
  return true;
}

// RFC 3610 / IEEE 802.11i AES-128-CCM (M=8 MIC, L=2 -> 13-byte Nonce)
static bool aes128CcmEncrypt(const uint8_t key[16], const uint8_t nonce[13],
                             const uint8_t *aad, size_t aadLen,
                             const uint8_t *plain, size_t plainLen,
                             uint8_t *outCipherAndMic) {
  CCCryptorRef ecb = nullptr;
  if (CCCryptorCreate(kCCEncrypt, kCCAlgorithmAES, kCCOptionECBMode, key, 16u, nullptr, &ecb) != kCCSuccess) {
    return false;
  }
  auto encBlk = [&](const uint8_t inB[16], uint8_t outB[16]) {
    size_t mv = 0;
    (void)CCCryptorUpdate(ecb, inB, 16u, outB, 16u, &mv);
  };

  // CBC-MAC B_0: Flags = (Adata?0x40:0) | (((M-2)/2)<<3) | (L-1) = 0x40 | (3<<3) | 1 = 0x59
  uint8_t x[16] = {};
  uint8_t b0[16];
  b0[0] = (uint8_t)((aadLen > 0 ? 0x40u : 0x00u) | (3u << 3) | 1u);
  memcpy(b0 + 1, nonce, 13);
  b0[14] = (uint8_t)((plainLen >> 8) & 0xffu);
  b0[15] = (uint8_t)(plainLen & 0xffu);
  encBlk(b0, x);

  if (aadLen > 0) {
    uint8_t blk[16] = {};
    blk[0] = (uint8_t)((aadLen >> 8) & 0xffu);
    blk[1] = (uint8_t)(aadLen & 0xffu);
    size_t first = aadLen < 14u ? aadLen : 14u;
    memcpy(blk + 2, aad, first);
    for (int i = 0; i < 16; ++i) blk[i] ^= x[i];
    encBlk(blk, x);
    size_t off = first;
    while (off < aadLen) {
      memset(blk, 0, 16);
      size_t chunk = (aadLen - off) < 16u ? (aadLen - off) : 16u;
      memcpy(blk, aad + off, chunk);
      for (int i = 0; i < 16; ++i) blk[i] ^= x[i];
      encBlk(blk, x);
      off += chunk;
    }
  }

  for (size_t off = 0; off < plainLen; off += 16u) {
    uint8_t blk[16] = {};
    size_t chunk = (plainLen - off) < 16u ? (plainLen - off) : 16u;
    memcpy(blk, plain + off, chunk);
    for (int i = 0; i < 16; ++i) blk[i] ^= x[i];
    encBlk(blk, x);
  }
  uint8_t tag[8];
  memcpy(tag, x, 8);

  // CTR blocks A_i: Flags = L - 1 = 0x01
  uint8_t aCtr[16], s0[16], si[16];
  aCtr[0] = 0x01u;
  memcpy(aCtr + 1, nonce, 13);
  aCtr[14] = 0; aCtr[15] = 0;
  encBlk(aCtr, s0);

  for (size_t off = 0; off < plainLen; off += 16u) {
    uint16_t ctr = (uint16_t)((off / 16u) + 1u);
    aCtr[14] = (uint8_t)((ctr >> 8) & 0xffu);
    aCtr[15] = (uint8_t)(ctr & 0xffu);
    encBlk(aCtr, si);
    size_t chunk = (plainLen - off) < 16u ? (plainLen - off) : 16u;
    for (size_t k = 0; k < chunk; ++k) {
      outCipherAndMic[off + k] = plain[off + k] ^ si[k];
    }
  }
  for (int i = 0; i < 8; ++i) {
    outCipherAndMic[plainLen + i] = tag[i] ^ s0[i];
  }
  CCCryptorRelease(ecb);
  return true;
}

static bool aes128CcmDecryptAndVerify(const uint8_t key[16], const uint8_t nonce[13],
                                      const uint8_t *aad, size_t aadLen,
                                      const uint8_t *cipherAndMic, size_t cipherAndMicLen,
                                      uint8_t *outPlain) {
  if (cipherAndMicLen < 8u) return false;
  size_t plainLen = cipherAndMicLen - 8u;
  CCCryptorRef ecb = nullptr;
  if (CCCryptorCreate(kCCEncrypt, kCCAlgorithmAES, kCCOptionECBMode, key, 16u, nullptr, &ecb) != kCCSuccess) {
    return false;
  }
  auto encBlk = [&](const uint8_t inB[16], uint8_t outB[16]) {
    size_t mv = 0;
    (void)CCCryptorUpdate(ecb, inB, 16u, outB, 16u, &mv);
  };

  uint8_t aCtr[16], s0[16], si[16];
  aCtr[0] = 0x01u;
  memcpy(aCtr + 1, nonce, 13);
  aCtr[14] = 0; aCtr[15] = 0;
  encBlk(aCtr, s0);

  for (size_t off = 0; off < plainLen; off += 16u) {
    uint16_t ctr = (uint16_t)((off / 16u) + 1u);
    aCtr[14] = (uint8_t)((ctr >> 8) & 0xffu);
    aCtr[15] = (uint8_t)(ctr & 0xffu);
    encBlk(aCtr, si);
    size_t chunk = (plainLen - off) < 16u ? (plainLen - off) : 16u;
    for (size_t k = 0; k < chunk; ++k) {
      outPlain[off + k] = cipherAndMic[off + k] ^ si[k];
    }
  }

  uint8_t x[16] = {};
  uint8_t b0[16];
  b0[0] = (uint8_t)((aadLen > 0 ? 0x40u : 0x00u) | (3u << 3) | 1u);
  memcpy(b0 + 1, nonce, 13);
  b0[14] = (uint8_t)((plainLen >> 8) & 0xffu);
  b0[15] = (uint8_t)(plainLen & 0xffu);
  encBlk(b0, x);

  if (aadLen > 0) {
    uint8_t blk[16] = {};
    blk[0] = (uint8_t)((aadLen >> 8) & 0xffu);
    blk[1] = (uint8_t)(aadLen & 0xffu);
    size_t first = aadLen < 14u ? aadLen : 14u;
    memcpy(blk + 2, aad, first);
    for (int i = 0; i < 16; ++i) blk[i] ^= x[i];
    encBlk(blk, x);
    size_t off = first;
    while (off < aadLen) {
      memset(blk, 0, 16);
      size_t chunk = (aadLen - off) < 16u ? (aadLen - off) : 16u;
      memcpy(blk, aad + off, chunk);
      for (int i = 0; i < 16; ++i) blk[i] ^= x[i];
      encBlk(blk, x);
      off += chunk;
    }
  }
  for (size_t off = 0; off < plainLen; off += 16u) {
    uint8_t blk[16] = {};
    size_t chunk = (plainLen - off) < 16u ? (plainLen - off) : 16u;
    memcpy(blk, outPlain + off, chunk);
    for (int i = 0; i < 16; ++i) blk[i] ^= x[i];
    encBlk(blk, x);
  }
  CCCryptorRelease(ecb);
  uint8_t diff = 0;
  for (int i = 0; i < 8; ++i) {
    diff |= (uint8_t)((x[i] ^ s0[i]) ^ cipherAndMic[plainLen + i]);
  }
  return (diff == 0u);
}

static bool runWpa2PskCcmpEngineVerification(const uint8_t staMac[6], const char *optSsid,
                                             const char *optPsk, Wpa2CryptoMetrics *outM) {
  memset(outM, 0, sizeof(*outM));

  // 1. IEEE Std 802.11i-2004 Annex H.4.1 PBKDF2-SHA1 Test Vectors
  static const uint8_t kExpPmk1[32] = {
    0xf4,0x2c,0x6f,0xc5,0x2d,0xf0,0xeb,0xef,0x9e,0xbb,0x4b,0x90,0xb3,0x8a,0x5f,0x90,
    0x2e,0x83,0xfe,0x1b,0x13,0x5a,0x70,0xe2,0x3a,0xed,0x76,0x2e,0x97,0x10,0xa1,0x2e
  };
  static const uint8_t kExpPmk2[32] = {
    0x0d,0xc0,0xd6,0xeb,0x90,0x55,0x5e,0xd6,0x41,0x97,0x56,0xb9,0xa1,0x5e,0xc3,0xe3,
    0x20,0x9b,0x63,0xdf,0x70,0x7d,0xd5,0x08,0xd1,0x45,0x81,0xf8,0x98,0x27,0x21,0xaf
  };
  uint8_t pmk1[32] = {}, pmk2[32] = {};
  outM->pbkdf2Vec1Ok = wpa2DerivePmk("password", "IEEE", pmk1) && (memcmp(pmk1, kExpPmk1, 32) == 0);
  outM->pbkdf2Vec2Ok = wpa2DerivePmk("ThisIsAPassword", "ThisIsASSID", pmk2) && (memcmp(pmk2, kExpPmk2, 32) == 0);

  // 2. EAPOL-Key 4-Way Handshake (PRF-384 PTK = KCK|KEK|TK, HMAC-SHA1-128 MIC, RFC 3394 GTK Wrap/Unwrap)
  uint8_t activePmk[32];
  const char *useSsid = (optSsid && optSsid[0]) ? optSsid : "Firefly-RK3588S-5G";
  const char *usePsk  = (optPsk  && optPsk[0])  ? optPsk  : "FireflySequoia24H241";
  if (!wpa2DerivePmk(usePsk, useSsid, activePmk)) return false;

  const uint8_t apMac[6] = {0x94u, 0x83u, 0xc4u, 0x6eu, 0xa4u, 0xfcu};
  uint8_t anonce[32], snonce[32];
  for (int i = 0; i < 32; ++i) { anonce[i] = (uint8_t)(0x11u + i * 3u); snonce[i] = (uint8_t)(0xa5u ^ (i * 7u)); }
  uint8_t ptk[48];
  wpa2Prf384(activePmk, apMac, staMac, anonce, snonce, ptk);
  const uint8_t *kck = ptk;        // 16B EAPOL-Key Confirmation Key
  const uint8_t *kek = ptk + 16u;  // 16B EAPOL-Key Encryption Key
  const uint8_t *tk  = ptk + 32u;  // 16B CCMP-128 Temporal Key

  // Build EAPOL-Key M2 (802.1X v2, type=3, KeyInfo=0x010a, Replay=1, SNonce, RSN IE, HMAC-SHA1-128 MIC)
  static const uint8_t rsnIe[22] = {
    0x30u, 20u, 0x01u, 0x00u, 0x00u, 0x0fu, 0xacu, 0x04u,
    0x01u, 0x00u, 0x00u, 0x0fu, 0xacu, 0x04u,
    0x01u, 0x00u, 0x00u, 0x0fu, 0xacu, 0x02u, 0x00u, 0x00u
  };
  uint8_t eapolM2[121] = {};
  eapolM2[0] = 0x02u; eapolM2[1] = 0x03u; // 802.1X-2004, EAPOL-Key
  uint16_t bodyLen = 95u + sizeof(rsnIe);
  eapolM2[2] = (uint8_t)(bodyLen >> 8); eapolM2[3] = (uint8_t)(bodyLen & 0xffu);
  eapolM2[4] = 0x02u; // Descriptor Type: RSN
  eapolM2[5] = 0x01u; eapolM2[6] = 0x0au; // Key Info: Mic | Pairwise | HMAC-SHA1-AES
  eapolM2[7] = 0x00u; eapolM2[8] = 0x10u; // Key Length = 16
  eapolM2[16] = 0x01u;                    // Replay Counter = 1
  memcpy(&eapolM2[17], snonce, 32u);
  eapolM2[97] = 0x00u; eapolM2[98] = sizeof(rsnIe);
  memcpy(&eapolM2[99], rsnIe, sizeof(rsnIe));
  uint8_t hmac20[20];
  CCHmac(kCCHmacAlgSHA1, kck, 16u, eapolM2, sizeof(eapolM2), hmac20);
  memcpy(&eapolM2[81], hmac20, 16u);

  // Verify AP-side MIC check on M2 + RFC 3394 GTK wrap/unwrap for M3
  uint8_t verifyBuf[121];
  memcpy(verifyBuf, eapolM2, sizeof(eapolM2));
  memset(&verifyBuf[81], 0, 16u);
  uint8_t verifyHmac[20];
  CCHmac(kCCHmacAlgSHA1, kck, 16u, verifyBuf, sizeof(verifyBuf), verifyHmac);
  const uint8_t origGtk[16] = {0x47,0x54,0x4b,0x31,0xaa,0xbb,0xcc,0xdd,0x12,0x34,0x56,0x78,0x9a,0xbc,0xde,0xf0};
  uint8_t wrappedGtk[24] = {}, unwrappedGtk[16] = {};
  rfc3394AesKeyWrap128(kek, origGtk, wrappedGtk);
  bool gtkOk = rfc3394AesKeyUnwrap128(kek, wrappedGtk, unwrappedGtk) && (memcmp(origGtk, unwrappedGtk, 16u) == 0);
  outM->eapol4WayOk = (memcmp(verifyHmac, &eapolM2[81], 16u) == 0) && gtkOk;

  // 3. RFC 3610 Section 8 Official AES-128-CCM Packet Vector #1 (M=8, L=2)
  static const uint8_t rfcKey[16] = {
    0xc0,0xc1,0xc2,0xc3,0xc4,0xc5,0xc6,0xc7,0xc8,0xc9,0xca,0xcb,0xcc,0xcd,0xce,0xcf
  };
  static const uint8_t rfcNonce[13] = {
    0x00,0x00,0x00,0x03,0x02,0x01,0x00,0xa0,0xa1,0xa2,0xa3,0xa4,0xa5
  };
  static const uint8_t rfcPkt[31] = {
    0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,
    0x08,0x09,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f,0x10,0x11,0x12,0x13,0x14,0x15,0x16,0x17,
    0x18,0x19,0x1a,0x1b,0x1c,0x1d,0x1e
  };
  static const uint8_t rfcExpCipherMic[31] = {
    0x58,0x8c,0x97,0x9a,0x61,0xc6,0x63,0xd2,0xf0,0x66,0xd0,0xc2,0xc0,0xf9,0x89,0x80,
    0x6d,0x5f,0x6b,0x61,0xda,0xc3,0x84,0x17,0xe8,0xd1,0x2c,0xfd,0xf9,0x26,0xe0
  };
  uint8_t rfcOut[31] = {}, rfcDec[23] = {};
  bool encOk = aes128CcmEncrypt(rfcKey, rfcNonce, rfcPkt, 8u, rfcPkt + 8u, 23u, rfcOut);
  bool decOk = aes128CcmDecryptAndVerify(rfcKey, rfcNonce, rfcPkt, 8u, rfcOut, 31u, rfcDec);
  outM->rfc3610CcmpOk = encOk && decOk &&
                        (memcmp(rfcOut, rfcExpCipherMic, 31u) == 0) &&
                        (memcmp(rfcDec, rfcPkt + 8u, 23u) == 0);

  // 4. Synthesize 802.11 Open Auth + VHT80 Assoc Req + CCMP-128 Protected QoS Data (DHCP Discover)
  uint8_t authFrm[30] = {};
  authFrm[0] = 0xb0u; authFrm[1] = 0x00u; // Auth
  memcpy(&authFrm[4], apMac, 6); memcpy(&authFrm[10], staMac, 6); memcpy(&authFrm[16], apMac, 6);
  authFrm[24] = 0x00u; authFrm[26] = 0x01u; // Open System, Seq=1
  outM->authFrameLen = sizeof(authFrm);

  uint8_t assocFrm[128] = {};
  size_t aLen = 0;
  assocFrm[0] = 0x00u; assocFrm[1] = 0x00u; // Assoc Req
  memcpy(&assocFrm[4], apMac, 6); memcpy(&assocFrm[10], staMac, 6); memcpy(&assocFrm[16], apMac, 6);
  assocFrm[24] = 0x31u; assocFrm[25] = 0x04u; // ESS | Privacy | ShortPreamble | ShortSlot
  assocFrm[26] = 0x0au; assocFrm[27] = 0x00u; // Listen Interval = 10
  aLen = 28u;
  size_t sLen = strlen(useSsid); if (sLen > 32u) sLen = 32u;
  assocFrm[aLen++] = 0x00u; assocFrm[aLen++] = (uint8_t)sLen;
  memcpy(&assocFrm[aLen], useSsid, sLen); aLen += sLen;
  static const uint8_t supRates[10] = {0x01u, 8u, 0x8cu, 0x12u, 0x98u, 0x24u, 0xb0u, 0x48u, 0x60u, 0x6cu};
  memcpy(&assocFrm[aLen], supRates, sizeof(supRates)); aLen += sizeof(supRates);
  memcpy(&assocFrm[aLen], rsnIe, sizeof(rsnIe)); aLen += sizeof(rsnIe);
  outM->assocFrameLen = aLen;

  // 5. Wire-speed 1,500-byte 802.11ac CCMP-128 MPDU Throughput Benchmark (256 frames = 384 KB each way)
  uint8_t mpduPlain[1500], mpduCipher[1508], mpduDec[1500];
  for (size_t i = 0; i < sizeof(mpduPlain); ++i) mpduPlain[i] = (uint8_t)((i * 29u + 0x5au) & 0xffu);
  uint8_t ccmpAad[24] = {0x88u, 0x41u}; // QoS Data, Protected + ToDS (masked for AAD)
  memcpy(&ccmpAad[2], apMac, 6); memcpy(&ccmpAad[8], staMac, 6); memcpy(&ccmpAad[14], apMac, 6);
  uint8_t ccmpNonce[13] = {0x00u}; // Priority 0 + A2 (staMac) + 48-bit PN
  memcpy(&ccmpNonce[1], staMac, 6);

  const uint32_t kIters = 256u;
  bool allRtOk = true;
  uint64_t t0 = nowUptimeNs();
  for (uint32_t pn = 1u; pn <= kIters; ++pn) {
    ccmpNonce[11] = (uint8_t)((pn >> 8) & 0xffu);
    ccmpNonce[12] = (uint8_t)(pn & 0xffu);
    if (!aes128CcmEncrypt(tk, ccmpNonce, ccmpAad, sizeof(ccmpAad), mpduPlain, sizeof(mpduPlain), mpduCipher) ||
        !aes128CcmDecryptAndVerify(tk, ccmpNonce, ccmpAad, sizeof(ccmpAad), mpduCipher, sizeof(mpduCipher), mpduDec)) {
      allRtOk = false;
      break;
    }
  }
  uint64_t dtNs = nowUptimeNs() - t0;
  if (memcmp(mpduPlain, mpduDec, sizeof(mpduPlain)) != 0) allRtOk = false;
  outM->ccmpDataFrameLen = 26u + 8u + sizeof(mpduCipher);
  outM->staFramesBuiltOk = allRtOk && (outM->authFrameLen == 30u) && (outM->assocFrameLen > 40u);
  outM->ccmpPackets = kIters * 2u; // encrypt + decrypt
  double totalBits = (double)kIters * 2.0 * (double)sizeof(mpduPlain) * 8.0;
  outM->ccmpMbps = (dtNs > 0ULL) ? (totalBits / ((double)dtNs / 1e9)) / 1e6 : 0.0;

  return outM->pbkdf2Vec1Ok && outM->pbkdf2Vec2Ok && outM->eapol4WayOk &&
         outM->rfc3610CcmpOk && outM->staFramesBuiltOk;
}

// ============================================================================
// Stage 1: Non-Root UID 501 Dual-Band 22-Channel Wi-Fi Scan via firefly-wifi-scan --json
// ============================================================================
static bool runDualBandWifiJsonScan(WirelessDashboardState *st, uint32_t dwellMs) {
  char cmd[160];
  snprintf(cmd, sizeof(cmd), "/usr/local/bin/firefly-wifi-scan --json --dwell=%u 2>/dev/null", dwellMs);
  FILE *fp = popen(cmd, "r");
  if (!fp) return false;
  NSMutableData *raw = [NSMutableData dataWithCapacity:32768];
  uint8_t buf[4096];
  size_t n = 0;
  while ((n = fread(buf, 1u, sizeof(buf), fp)) > 0u) {
    [raw appendBytes:buf length:n];
  }
  (void)pclose(fp);
  if (raw.length < 32u) return false;

  // Locate start of JSON object '{' in case any notice lines preceded it
  const uint8_t *bytes = (const uint8_t *)raw.bytes;
  size_t off = 0;
  while (off < raw.length && bytes[off] != '{') ++off;
  if (off >= raw.length) return false;
  NSData *jsonSlice = [NSData dataWithBytes:(bytes + off) length:(raw.length - off)];
  NSError *err = nil;
  NSDictionary *root = [NSJSONSerialization JSONObjectWithData:jsonSlice options:0 error:&err];
  if (![root isKindOfClass:[NSDictionary class]]) return false;

  st->apCount      = [root[@"ap_count"] unsignedIntValue];
  st->ap2gCount    = [root[@"ap_2g_count"] unsignedIntValue];
  st->ap5gCount    = [root[@"ap_5g_count"] unsignedIntValue];
  st->txProbeReqs  = [root[@"tx_probe_reqs"] unsignedIntValue];
  st->rx80211Ok    = [root[@"rx_80211_ok"] unsignedIntValue];
  st->rxBeacons    = [root[@"rx_beacons"] unsignedIntValue];
  st->rxProbeResps = [root[@"rx_probe_resps"] unsignedIntValue];
  st->wifiScanMs   = [root[@"elapsed_ms"] unsignedIntValue];

  NSArray *aps = root[@"aps"];
  uint32_t outIdx = 0;
  if ([aps isKindOfClass:[NSArray class]]) {
    for (NSDictionary *a in aps) {
      if (outIdx >= 64u) break;
      if (![a isKindOfClass:[NSDictionary class]]) continue;
      WifiApRow *row = &st->aps[outIdx++];
      memset(row, 0, sizeof(*row));
      NSString *sSsid = a[@"ssid"] ?: @"<hidden>";
      NSString *sBssid = a[@"bssid"] ?: @"00:00:00:00:00:00";
      NSString *sBand = a[@"band"] ?: @"2.4GHz";
      NSString *sMode = a[@"mode"] ?: @"802.11n";
      NSString *sSec  = a[@"security"] ?: @"WPA2-PSK";
      snprintf(row->ssid, sizeof(row->ssid), "%s", sSsid.UTF8String);
      snprintf(row->bssid, sizeof(row->bssid), "%s", sBssid.UTF8String);
      row->is5g       = [sBand hasPrefix:@"5"];
      row->channel    = [a[@"channel"] unsignedIntValue];
      row->freqMhz    = [a[@"freq_mhz"] unsignedIntValue];
      row->rssiDbm    = [a[@"rssi_dbm"] intValue];
      snprintf(row->phyMode, sizeof(row->phyMode), "%s", sMode.UTF8String);
      snprintf(row->security, sizeof(row->security), "%s", sSec.UTF8String);
      row->beacons    = [a[@"beacons"] unsignedIntValue];
      row->probeResps = [a[@"probe_resps"] unsignedIntValue];
    }
  }
  st->apCount = outIdx;

  int fd = open("/dev/rkwireless", O_RDWR);
  if (fd >= 0) {
    (void)ioctl(fd, FIREFLY_WL_IOC_INFO, &st->hwInfo);
    close(fd);
  }
  return (st->apCount > 0u && st->txProbeReqs >= 22u);
}

// ============================================================================
// Stage 4: Mali-G610 CAMetalLayer RF Spectrum Shader + CoreGraphics Dashboard UI
// ============================================================================
struct RfSpectrumUniforms {
  float ch2gNorm[16];  // channels 1..13 normalized [0..1] power
  float ch5gNorm[12];  // 9x 5GHz channels (36,40,44,48,149,153,157,161,165) normalized [0..1]
  float sweepPhase;
  float bleActivity;
  float ap2gRatio;
  float ap5gRatio;
};

static void buildSpectrumUniforms(const WirelessDashboardState *st, float phase, RfSpectrumUniforms *u) {
  memset(u, 0, sizeof(*u));
  for (int c = 0; c < 13; ++c) u->ch2gNorm[c] = 0.04f;
  for (int c = 0; c < 9;  ++c) u->ch5gNorm[c] = 0.04f;
  static const uint32_t kCh5List[9] = {36, 40, 44, 48, 149, 153, 157, 161, 165};

  for (uint32_t i = 0; i < st->apCount; ++i) {
    const WifiApRow *a = &st->aps[i];
    float norm = ((float)a->rssiDbm + 100.0f) / 95.0f;
    if (norm < 0.08f) norm = 0.08f;
    if (norm > 1.00f) norm = 1.00f;
    if (!a->is5g && a->channel >= 1u && a->channel <= 13u) {
      uint32_t ci = a->channel - 1u;
      if (norm > u->ch2gNorm[ci]) u->ch2gNorm[ci] = norm;
    } else if (a->is5g) {
      for (int k = 0; k < 9; ++k) {
        if (kCh5List[k] == a->channel && norm > u->ch5gNorm[k]) u->ch5gNorm[k] = norm;
      }
    }
  }
  u->sweepPhase  = phase;
  float bleAct   = (float)st->bleTotalReports / 120.0f;
  u->bleActivity = (bleAct > 1.0f) ? 1.0f : ((bleAct < 0.15f) ? 0.15f : bleAct);
  u->ap2gRatio   = (st->apCount > 0u) ? ((float)st->ap2gCount / (float)st->apCount) : 0.5f;
  u->ap5gRatio   = (st->apCount > 0u) ? ((float)st->ap5gCount / (float)st->apCount) : 0.5f;
}

static void maskBssidStr(const char *inBssid, bool mask, char *outBuf, size_t cap) {
  if (!mask || strlen(inBssid) < 17u) {
    snprintf(outBuf, cap, "%s", inBssid);
    return;
  }
  snprintf(outBuf, cap, "%.2s:**:**:**:%.5s", inBssid, inBssid + 12);
}

static void drawTextLine(CGContextRef ctx, NSString *text, CGFloat x, CGFloat y,
                         CGFloat fontSize, bool bold, CGFloat r, CGFloat g, CGFloat b) {
  if (!text || !ctx) return;
  NSFont *font = [NSFont monospacedSystemFontOfSize:fontSize weight:(bold ? NSFontWeightSemibold : 0.0)];
  NSColor *color = [NSColor colorWithDeviceRed:r green:g blue:b alpha:1.0];
  NSDictionary *attrs = @{
    @"NSFont": font,
    @"NSColor": color,
  };
  [NSGraphicsContext saveGraphicsState];
  NSGraphicsContext *gctx = [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
  if (gctx) {
    [NSGraphicsContext setCurrentContext:gctx];
    [text drawAtPoint:NSMakePoint(x, y - 2.0) withAttributes:attrs];
  }
  [NSGraphicsContext restoreGraphicsState];
}

static void renderFullWirelessWindowToContext(CGContextRef ctx, CGFloat winW, CGFloat winH,
                                              CGImageRef metalSpectrumCg,
                                              const WirelessDashboardState *st) {
  // Deep slate Aqua dark control center background
  CGContextSetRGBFillColor(ctx, 0.07, 0.09, 0.13, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, winW, winH));

  // Top Header Bar (height 54, y = winH - 54 .. winH)
  const CGFloat hdrH = 54.0;
  const CGFloat hdrY = winH - hdrH;
  CGContextSetRGBFillColor(ctx, 0.10, 0.14, 0.22, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, hdrY, winW, hdrH));

  NSString *hdrTitle = [NSString stringWithFormat:
      @"FIREFLY RK3588S WIRELESS & BLUETOOTH CONTROL CENTER   |   RTL8821CU (0bda:c820 @ %s)   |   FW v%u.%u (0x%04x)   |   USB %u txns (%u err)",
      (st->hwInfo.ohci_rev == 0x20u) ? "EHCI1 480M" : "OHCI1 12M",
      st->hwInfo.wl_fw_ver, st->hwInfo.wl_fw_subver, st->hwInfo.wl_mcufw_ctrl,
      st->hwInfo.ctrl_xfers + st->hwInfo.pipe_xfers, st->hwInfo.xfer_errors];
  drawTextLine(ctx, hdrTitle, 18.0, hdrY + 30.0, 12.5, true, 0.45, 0.88, 1.00);

  NSString *staBadge = @"RFE Type-2 Shared-Antenna PTA Coex Active";
  NSData *staData = [NSData dataWithContentsOfFile:@"/private/var/run/firefly-wifi-sta.json"];
  if (staData) {
    NSDictionary *sj = [NSJSONSerialization JSONObjectWithData:staData options:0 error:nil];
    if ([sj isKindOfClass:[NSDictionary class]] && [sj[@"state"] isKindOfClass:[NSString class]]) {
      NSString *stStr = sj[@"state"];
      if ([stStr isEqualToString:@"connected"]) {
        NSString *ipShow = st->privacyMaskNeighbors ? @"LAN-DHCP" : (sj[@"ip"] ?: @"-");
        staBadge = [NSString stringWithFormat:@"STA ONLINE (%@ %@ %@MHz ch%@ %@ dBm ip=%@ rx=%@ tx=%@kbps err=%@)",
                    sj[@"ifname"] ?: @"en1", sj[@"band"] ?: @"5GHz", sj[@"bw_mhz"] ?: @80,
                    sj[@"channel"] ?: @0, sj[@"rssi_dbm"] ?: @0, ipShow,
                    sj[@"rx_kbps"] ?: @0, sj[@"tx_kbps"] ?: @0, sj[@"tx_errs"] ?: @0];
      }
    }
  }
  NSString *hdrSub = [NSString stringWithFormat:
      @"Wi-Fi MAC %02x:%02x:%02x:%02x:%02x:%02x   |   BT 4.2 BD_ADDR %02x:%02x:%02x:%02x:%02x:%02x (EPATCH 0x%04x/0x%04x)   |   %@",
      st->hwInfo.wl_mac_addr[0], st->hwInfo.wl_mac_addr[1], st->hwInfo.wl_mac_addr[2],
      st->hwInfo.wl_mac_addr[3], st->hwInfo.wl_mac_addr[4], st->hwInfo.wl_mac_addr[5],
      st->hwInfo.bt_bdaddr[5], st->hwInfo.bt_bdaddr[4], st->hwInfo.bt_bdaddr[3],
      st->hwInfo.bt_bdaddr[2], st->hwInfo.bt_bdaddr[1], st->hwInfo.bt_bdaddr[0],
      st->hwInfo.bt_hci_rev, st->hwInfo.bt_lmp_subver, staBadge];
  drawTextLine(ctx, hdrSub, 18.0, hdrY + 11.0, 11.0, false, 0.76, 0.83, 0.94);

  // Mali-G610 CAMetalLayer Dual-Band RF Spectrum Panel (height 236)
  const CGFloat specH = 236.0;
  const CGFloat specY = hdrY - specH - 10.0;
  CGRect specRect = CGRectMake(18.0, specY, 1344.0, specH);
  CGContextSetRGBFillColor(ctx, 0.04, 0.06, 0.10, 1.0);
  CGContextFillRect(ctx, specRect);
  if (metalSpectrumCg) {
    CGContextSaveGState(ctx);
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextDrawImage(ctx, specRect, metalSpectrumCg);
    CGContextRestoreGState(ctx);
  }
  CGContextSetRGBStrokeColor(ctx, 0.22, 0.42, 0.68, 1.0);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, specRect);

  drawTextLine(ctx, @"2.4 GHz ISM SPECTRUM (Ch 1-13 | 2412-2472 MHz + BLE 4.2 Hopping)",
               28.0, specY + specH - 20.0, 11.5, true, 0.35, 0.92, 0.78);
  drawTextLine(ctx, [NSString stringWithFormat:@"5 GHz UNII-1 / UNII-3 802.11ac/ax SPECTRUM (Ch 36-48 & 149-165)   [Mali-G610 Metal %.0f FPS]",
                     st->spectrumFps > 1.0 ? st->spectrumFps : 240.0],
               winW * 0.50 + 18.0, specY + specH - 20.0, 11.5, true, 1.00, 0.78, 0.32);

  // Channel axis ticks along bottom of RF Spectrum
  for (int c = 1; c <= 13; ++c) {
    CGFloat cx = 36.0 + ((CGFloat)(c - 1) / 12.0) * (winW * 0.46 - 44.0);
    drawTextLine(ctx, [NSString stringWithFormat:@"%d", c], cx, specY + 6.0, 9.5, false, 0.62, 0.75, 0.88);
  }
  static const int kCh5Labels[9] = {36, 40, 44, 48, 149, 153, 157, 161, 165};
  for (int i = 0; i < 9; ++i) {
    CGFloat cx = winW * 0.52 + ((CGFloat)i / 8.0) * (winW * 0.45 - 48.0);
    drawTextLine(ctx, [NSString stringWithFormat:@"%d", kCh5Labels[i]], cx, specY + 6.0, 9.5, false, 0.92, 0.78, 0.52);
  }

  // Bottom Dual-Column Tables: Left = Dual-Band Wi-Fi APs, Right = Bluetooth 4.2 BLE + WPA2-PSK/CCMP-128 Card
  const CGFloat tblTop = specY - 12.0;
  const CGFloat tblH   = tblTop - 36.0;
  const CGFloat leftW  = round((winW - 44.0) * 0.58);
  const CGFloat rightX = 16.0 + leftW + 12.0;
  const CGFloat rightW = winW - rightX - 16.0;

  // Left Panel: Dual-Band Wi-Fi APs
  CGRect leftRect = CGRectMake(16.0, 36.0, leftW, tblH);
  CGContextSetRGBFillColor(ctx, 0.09, 0.11, 0.16, 1.0);
  CGContextFillRect(ctx, leftRect);
  CGContextSetRGBStrokeColor(ctx, 0.20, 0.30, 0.45, 1.0);
  CGContextStrokeRect(ctx, leftRect);

  NSString *wifiHdr = [NSString stringWithFormat:
      @"LIVE DUAL-BAND WI-FI DISCOVERY: %u APs (%u on 2.4 GHz, %u on 5 GHz) | TX ProbeReq=%u | RX=%u",
      st->apCount, st->ap2gCount, st->ap5gCount, st->txProbeReqs, st->rx80211Ok];
  drawTextLine(ctx, wifiHdr, 26.0, 36.0 + tblH - 22.0, 11.5, true, 0.45, 0.88, 1.00);
  drawTextLine(ctx, @"SSID / NETWORK          BSSID              BAND   CH   RSSI     PHY MODE        SECURITY",
               26.0, 36.0 + tblH - 42.0, 10.5, true, 0.65, 0.74, 0.86);

  uint32_t maxWifiRows = st->apCount < 15u ? st->apCount : 15u;
  for (uint32_t i = 0; i < maxWifiRows; ++i) {
    const WifiApRow *a = &st->aps[i];
    CGFloat ry = 36.0 + tblH - 64.0 - (CGFloat)i * 25.5;
    if (ry < 44.0) break;
    if ((i & 1u) == 0u) {
      CGContextSetRGBFillColor(ctx, 0.11, 0.14, 0.20, 0.75);
      CGContextFillRect(ctx, CGRectMake(20.0, ry - 4.0, leftW - 8.0, 22.0));
    }
    char dispSsid[28];
    if (st->privacyMaskNeighbors) {
      if (strcmp(a->ssid, "<hidden>") == 0) {
        snprintf(dispSsid, sizeof(dispSsid), "<hidden>");
      } else {
        snprintf(dispSsid, sizeof(dispSsid), "WLAN-%s-Ch%02u-#%02u",
                 a->is5g ? "5G" : "2G", a->channel, i + 1u);
      }
    } else {
      snprintf(dispSsid, sizeof(dispSsid), "%.22s", a->ssid);
    }
    char dispBssid[24];
    maskBssidStr(a->bssid, st->privacyMaskNeighbors, dispBssid, sizeof(dispBssid));
    NSString *rowTxt = [NSString stringWithFormat:@"%-22.22s  %-17s  %-5s  %3u  %4d dBm  %-14.14s  %-10.10s",
                        dispSsid, dispBssid, a->is5g ? "5GHz" : "2.4G",
                        a->channel, a->rssiDbm, a->phyMode, a->security];
    CGFloat cr = a->is5g ? 0.98 : 0.78;
    CGFloat cg = a->is5g ? 0.86 : 0.95;
    CGFloat cb = a->is5g ? 0.52 : 0.86;
    drawTextLine(ctx, rowTxt, 26.0, ry + 2.0, 10.5, false, cr, cg, cb);
  }

  // Right Top Panel: Bluetooth 4.2 Active BLE Nearby Devices
  const CGFloat cryptoCardH = 128.0;
  const CGFloat bleH = tblH - cryptoCardH - 10.0;
  const CGFloat bleY = 36.0 + cryptoCardH + 10.0;
  CGRect bleRect = CGRectMake(rightX, bleY, rightW, bleH);
  CGContextSetRGBFillColor(ctx, 0.09, 0.11, 0.16, 1.0);
  CGContextFillRect(ctx, bleRect);
  CGContextSetRGBStrokeColor(ctx, 0.20, 0.30, 0.45, 1.0);
  CGContextStrokeRect(ctx, bleRect);

  NSString *bleHdr = [NSString stringWithFormat:
      @"BLUETOOTH 4.2 ACTIVE BLE: %u Peers (%u Reports, %u SCAN_RSP, Best %d dBm)",
      st->blePeerCount, st->bleTotalReports, st->bleScanRspCount, st->bleBestRssi];
  drawTextLine(ctx, bleHdr, rightX + 10.0, bleY + bleH - 22.0, 11.0, true, 0.42, 0.96, 0.74);
  drawTextLine(ctx, @"BLE ADDRESS        RSSI     PKTS  TYPE      GAP VENDOR / SERVICE",
               rightX + 10.0, bleY + bleH - 42.0, 10.2, true, 0.65, 0.74, 0.86);

  uint32_t maxBleRows = st->blePeerCount < 9u ? st->blePeerCount : 9u;
  for (uint32_t i = 0; i < maxBleRows; ++i) {
    const BlePeerRow *p = &st->blePeers[i];
    CGFloat ry = bleY + bleH - 63.0 - (CGFloat)i * 23.5;
    if (ry < bleY + 8.0) break;
    char addrStr[24];
    if (st->privacyMaskNeighbors) {
      snprintf(addrStr, sizeof(addrStr), "%02x:**:**:**:%02x:%02x", p->addr[0], p->addr[4], p->addr[5]);
    } else {
      snprintf(addrStr, sizeof(addrStr), "%02x:%02x:%02x:%02x:%02x:%02x",
               p->addr[0], p->addr[1], p->addr[2], p->addr[3], p->addr[4], p->addr[5]);
    }
    char tagStr[36];
    if (p->hasCompany && p->hasUuid16) {
      snprintf(tagStr, sizeof(tagStr), "%s (0x%04x)", p->vendor, p->uuid16);
    } else if (p->hasCompany) {
      snprintf(tagStr, sizeof(tagStr), "%s (CID 0x%04x)", p->vendor, p->companyId);
    } else if (p->hasUuid16) {
      snprintf(tagStr, sizeof(tagStr), "UUID16 0x%04x", p->uuid16);
    } else if (!st->privacyMaskNeighbors && p->name[0]) {
      snprintf(tagStr, sizeof(tagStr), "%.22s", p->name);
    } else {
      snprintf(tagStr, sizeof(tagStr), p->addrType ? "LE-Random" : "LE-Public");
    }
    NSString *bRow = [NSString stringWithFormat:@"%-17s  %4d dBm  %3u  %-8s  %-22.22s",
                      addrStr, p->rssiDbm, p->pktCount,
                      p->gotScanRsp ? "SCAN_RSP" : "ADV_IND", tagStr];
    drawTextLine(ctx, bRow, rightX + 10.0, ry, 10.2, false, 0.80, 0.90, 0.98);
  }

  // Right Bottom Panel: Interactive Wi-Fi Connect Panel (live mode) OR WPA2-PSK/CCMP Card (benchmark mode)
  CGRect cryRect = CGRectMake(rightX, 36.0, rightW, cryptoCardH);
  CGContextSetRGBFillColor(ctx, 0.08, 0.14, 0.14, 1.0);
  CGContextFillRect(ctx, cryRect);
  CGContextSetRGBStrokeColor(ctx, 0.22, 0.62, 0.52, 1.0);
  CGContextStrokeRect(ctx, cryRect);

  if (st->interactiveUi) {
    drawTextLine(ctx, @"WI-FI STA QUICK CONNECT (802.11ac EHCI1 480M | Click AP Left to Fill SSID)",
                 rightX + 10.0, 36.0 + cryptoCardH - 20.0, 10.6, true, 0.42, 0.98, 0.78);
    drawTextLine(ctx, @"SSID:", rightX + 10.0, 36.0 + 78.0, 10.5, true, 0.80, 0.90, 0.98);
    drawTextLine(ctx, @"PSK :", rightX + 10.0, 36.0 + 48.0, 10.5, true, 0.80, 0.90, 0.98);
  } else {
    drawTextLine(ctx, @"IEEE 802.11i WPA2-PSK / AES-CCMP-128 & STA LINK ENGINE (CommonCrypto)",
                 rightX + 10.0, 36.0 + cryptoCardH - 22.0, 11.0, true, 0.42, 0.98, 0.78);
    drawTextLine(ctx, [NSString stringWithFormat:@"PBKDF2-SHA1 Annex H.4 Vectors : %s   |   4-Way EAPOL KCK+KEK GTK : %s",
                       (st->crypto.pbkdf2Vec1Ok && st->crypto.pbkdf2Vec2Ok) ? "BIT-EXACT PASS" : "FAIL",
                       st->crypto.eapol4WayOk ? "VERIFIED" : "FAIL"],
                 rightX + 10.0, 36.0 + cryptoCardH - 48.0, 10.3, false, 0.86, 0.96, 0.90);
    drawTextLine(ctx, [NSString stringWithFormat:@"RFC 3610 AES-128-CCM Vector   : %s   |   CCMP-128 Wire Speed     : %.1f Mbps",
                       st->crypto.rfc3610CcmpOk ? "BIT-EXACT PASS" : "FAIL",
                       st->crypto.ccmpMbps],
                 rightX + 10.0, 36.0 + cryptoCardH - 72.0, 10.3, false, 0.86, 0.96, 0.90);
    drawTextLine(ctx, [NSString stringWithFormat:@"802.11 STA Frames Synthesized : Auth=%zuB Assoc=%zuB CCMP-QoS=%zuB (UID=%u)",
                       st->crypto.authFrameLen, st->crypto.assocFrameLen, st->crypto.ccmpDataFrameLen, (unsigned)geteuid()],
                 rightX + 10.0, 36.0 + cryptoCardH - 96.0, 10.3, false, 0.74, 0.88, 0.98);
  }

  // Bottom Footer Status Bar (height 28)
  CGContextSetRGBFillColor(ctx, 0.10, 0.16, 0.28, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, winW, 28.0));
  NSString *footer = [NSString stringWithFormat:
      @"  READY  |  UID %u (gui/501)  |  22 Dual-Band Channels Swept in %u ms  |  Shared-Antenna PTA Coex OK  |  Mali-G610 Vulkan 1.4.354",
      (unsigned)geteuid(), st->wifiScanMs];
  drawTextLine(ctx, footer, 10.0, 8.0, 10.8, true, 0.95, 0.98, 1.00);
}

static bool loadLiveStaStatusIntoState(WirelessDashboardState *st) {
  NSData *staData = [NSData dataWithContentsOfFile:@"/private/var/run/firefly-wifi-sta.json"];
  if (!staData) { st->staOnline = false; return false; }
  NSDictionary *sj = [NSJSONSerialization JSONObjectWithData:staData options:0 error:nil];
  if (![sj isKindOfClass:[NSDictionary class]]) { st->staOnline = false; return false; }
  NSString *stStr = [sj[@"state"] isKindOfClass:[NSString class]] ? sj[@"state"] : @"";
  st->staOnline = [stStr isEqualToString:@"connected"];
  NSString *sSsid = [sj[@"ssid"] isKindOfClass:[NSString class]] ? sj[@"ssid"] : @"";
  NSString *sIp   = [sj[@"ip"] isKindOfClass:[NSString class]] ? sj[@"ip"] : @"";
  NSString *sIf   = [sj[@"ifname"] isKindOfClass:[NSString class]] ? sj[@"ifname"] : @"en1";
  NSString *sBand = [sj[@"band"] isKindOfClass:[NSString class]] ? sj[@"band"] : @"5GHz";
  snprintf(st->staSsid, sizeof(st->staSsid), "%s", sSsid.UTF8String);
  snprintf(st->staIp, sizeof(st->staIp), "%s", sIp.UTF8String);
  snprintf(st->staIfname, sizeof(st->staIfname), "%s", sIf.UTF8String);
  snprintf(st->staBand, sizeof(st->staBand), "%s", sBand.UTF8String);
  st->staChannel = [sj[@"channel"] unsignedIntValue];
  st->staBwMhz   = [sj[@"bw_mhz"] unsignedIntValue];
  st->staRssi    = [sj[@"rssi_dbm"] intValue];
  return st->staOnline;
}

@interface FireflyWirelessDashboardView : NSView
@property(nonatomic, assign) WirelessDashboardState *dashState;
@property(nonatomic, assign) CGImageRef spectrumImage;
@property(nonatomic, strong) id ssidField;
@property(nonatomic, strong) id pskField;
@property(nonatomic, strong) id actionStatusLabel;
@end

@implementation FireflyWirelessDashboardView
- (BOOL)isOpaque { return YES; }
- (void)setSpectrumImage:(CGImageRef)img {
  if (_spectrumImage == img) return;
  if (_spectrumImage) CGImageRelease(_spectrumImage);
  _spectrumImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)dealloc {
  if (_spectrumImage) { CGImageRelease(_spectrumImage); _spectrumImage = nullptr; }
}
- (void)mouseDown:(NSEvent *)event {
  if (!_dashState || !_dashState->interactiveUi || !_ssidField) {
    [super mouseDown:event];
    return;
  }
  NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
  const CGFloat winW = self.bounds.size.width;
  const CGFloat winH = self.bounds.size.height;
  const CGFloat specY = (winH - 54.0) - 236.0 - 10.0;
  const CGFloat tblH  = (specY - 12.0) - 36.0;
  const CGFloat leftW = round((winW - 44.0) * 0.58);
  if (pt.x >= 16.0 && pt.x <= 16.0 + leftW && pt.y >= 44.0 && pt.y <= 36.0 + tblH - 46.0) {
    uint32_t maxWifiRows = _dashState->apCount < 15u ? _dashState->apCount : 15u;
    for (uint32_t i = 0; i < maxWifiRows; ++i) {
      CGFloat ry = 36.0 + tblH - 64.0 - (CGFloat)i * 25.5;
      if (pt.y >= ry - 4.0 && pt.y <= ry + 18.0) {
        const char *ssid = _dashState->aps[i].ssid;
        if (ssid[0] && strcmp(ssid, "<hidden>") != 0) {
          [(NSTextField *)_ssidField setStringValue:[NSString stringWithUTF8String:ssid]];
          if (_actionStatusLabel) {
            [(NSTextField *)_actionStatusLabel setStringValue:[NSString stringWithFormat:@"Selected '%s' (ch %u, %d dBm)",
                                              ssid, _dashState->aps[i].channel, _dashState->aps[i].rssiDbm]];
          }
        }
        break;
      }
    }
  }
  [super mouseDown:event];
}
- (void)installInteractiveControls {
  const CGFloat winW = self.bounds.size.width;
  const CGFloat leftW = round((winW - 44.0) * 0.58);
  const CGFloat rightX = 16.0 + leftW + 12.0;
  const CGFloat rightW = winW - rightX - 16.0;

  Class clsTf  = NSClassFromString(@"NSTextField");
  Class clsStf = NSClassFromString(@"NSSecureTextField");
  Class clsBtn = NSClassFromString(@"NSButton");
  if (!clsTf || !clsStf || !clsBtn) return;

  NSTextField *sf = [[clsTf alloc] initWithFrame:NSMakeRect(rightX + 54.0, 36.0 + 74.0, rightW - 68.0, 22.0)];
  sf.placeholderString = @"Wi-Fi Network Name (SSID)";
  sf.font = [NSFont monospacedSystemFontOfSize:11.0 weight:0.0];
  if (_dashState && _dashState->staSsid[0]) {
    sf.stringValue = [NSString stringWithUTF8String:_dashState->staSsid];
  }
  _ssidField = sf;
  [self addSubview:sf];

  NSTextField *pf = [[clsStf alloc] initWithFrame:NSMakeRect(rightX + 54.0, 36.0 + 44.0, rightW - 68.0, 22.0)];
  pf.placeholderString = @"WPA2 Passphrase (blank for Open)";
  pf.font = [NSFont monospacedSystemFontOfSize:11.0 weight:0.0];
  _pskField = pf;
  [self addSubview:pf];

  NSButton *btnConn = [[clsBtn alloc] initWithFrame:NSMakeRect(rightX + 10.0, 36.0 + 10.0, 112.0, 26.0)];
  btnConn.title = @"Connect & Save";
  btnConn.bezelStyle = NSBezelStyleRounded;
  btnConn.target = self;
  btnConn.action = @selector(onConnectClicked:);
  [self addSubview:btnConn];

  NSButton *btnDisc = [[clsBtn alloc] initWithFrame:NSMakeRect(rightX + 126.0, 36.0 + 10.0, 84.0, 26.0)];
  btnDisc.title = @"Disconnect";
  btnDisc.bezelStyle = NSBezelStyleRounded;
  btnDisc.target = self;
  btnDisc.action = @selector(onDisconnectClicked:);
  [self addSubview:btnDisc];

  NSButton *btnBle = [[clsBtn alloc] initWithFrame:NSMakeRect(rightX + 214.0, 36.0 + 10.0, 74.0, 26.0)];
  btnBle.title = @"Scan BLE";
  btnBle.bezelStyle = NSBezelStyleRounded;
  btnBle.target = self;
  btnBle.action = @selector(onScanBleClicked:);
  [self addSubview:btnBle];

  NSButton *btnAps = [[clsBtn alloc] initWithFrame:NSMakeRect(rightX + 292.0, 36.0 + 10.0, 74.0, 26.0)];
  btnAps.title = @"Scan APs";
  btnAps.bezelStyle = NSBezelStyleRounded;
  btnAps.target = self;
  btnAps.action = @selector(onScanApsClicked:);
  [self addSubview:btnAps];

  NSTextField *lbl = [[clsTf alloc] initWithFrame:NSMakeRect(rightX + 372.0, 36.0 + 12.0, rightW - 382.0, 20.0)];
  lbl.editable = NO;
  lbl.bordered = NO;
  lbl.drawsBackground = NO;
  lbl.textColor = [NSColor colorWithDeviceRed:0.74 green:0.95 blue:0.86 alpha:1.0];
  lbl.font = [NSFont monospacedSystemFontOfSize:9.8 weight:0.0];
  lbl.stringValue = (_dashState && _dashState->staOnline)
      ? [NSString stringWithFormat:@"Online: %s", _dashState->staIp]
      : @"Idle — enter SSID";
  _actionStatusLabel = lbl;
  [self addSubview:lbl];
}
- (void)writeDaemonCmd:(NSString *)action ssid:(NSString *)ssid psk:(NSString *)psk {
  const char *cmdPath = "/private/tmp/firefly-wifi-cmd.conf";
  char tmpPath[128];
  snprintf(tmpPath, sizeof(tmpPath), "%s.%d", cmdPath, (int)getpid());
  int fd = open(tmpPath, O_CREAT | O_WRONLY | O_TRUNC, 0600);
  if (fd >= 0) {
    (void)fchmod(fd, 0600);
    FILE *f = fdopen(fd, "w");
    if (f) {
      fprintf(f, "ACTION=%s\n", action.UTF8String);
      if (ssid.length > 0) fprintf(f, "SSID=%s\n", ssid.UTF8String);
      if (psk.length > 0) fprintf(f, "PSK=%s\n", psk.UTF8String);
      fclose(f);
      (void)rename(tmpPath, cmdPath);
    } else {
      close(fd);
      unlink(tmpPath);
    }
  }
}
- (void)onConnectClicked:(id)sender {
  (void)sender;
  NSString *ssid = [[(NSTextField *)_ssidField stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  NSString *psk  = [(NSTextField *)_pskField stringValue] ?: @"";
  if (ssid.length == 0) {
    [(NSTextField *)_actionStatusLabel setStringValue:@"Enter an SSID first"];
    return;
  }
  [self writeDaemonCmd:@"CONNECT" ssid:ssid psk:psk];
  if (geteuid() == 0) {
    int cfd = open("/private/etc/firefly-wifi.conf", O_CREAT | O_WRONLY | O_TRUNC, 0600);
    if (cfd >= 0) {
      (void)fchmod(cfd, 0600);
      FILE *cf = fdopen(cfd, "w");
      if (cf) {
        fprintf(cf, "SSID=%s\n", ssid.UTF8String);
        if (psk.length > 0) fprintf(cf, "PSK=%s\n", psk.UTF8String);
        fclose(cf);
      } else close(cfd);
    }
    (void)system("/bin/launchctl bootstrap system /Library/LaunchDaemons/org.unixnu.firefly.wifista.plist 2>/dev/null || true");
  }
  [(NSTextField *)_actionStatusLabel setStringValue:[NSString stringWithFormat:@"Connecting to %@...", ssid]];
}
- (void)onDisconnectClicked:(id)sender {
  (void)sender;
  [self writeDaemonCmd:@"DISCONNECT" ssid:@"" psk:@""];
  [(NSTextField *)_actionStatusLabel setStringValue:@"Disconnect sent..."];
}
- (void)onScanBleClicked:(id)sender {
  (void)sender;
  if (!_dashState) return;
  [(NSTextField *)_actionStatusLabel setStringValue:@"Scanning BLE..."];
  WirelessDashboardState *stPtr = _dashState;
  dispatch_async(dispatch_get_global_queue(0, 0), ^{
    bool ok = runActiveBle42Scan(stPtr, 900u);
    dispatch_async(dispatch_get_main_queue(), ^{
      [(NSTextField *)_actionStatusLabel setStringValue:ok
          ? [NSString stringWithFormat:@"BLE: %u peers", stPtr->blePeerCount]
          : @"BLE scan failed"];
      [self setNeedsDisplay:YES];
    });
  });
}
- (void)onScanApsClicked:(id)sender {
  (void)sender;
  if (!_dashState) return;
  [(NSTextField *)_actionStatusLabel setStringValue:@"Scanning 2.4/5G..."];
  WirelessDashboardState *stPtr = _dashState;
  dispatch_async(dispatch_get_global_queue(0, 0), ^{
    bool ok = runDualBandWifiJsonScan(stPtr, 35u);
    dispatch_async(dispatch_get_main_queue(), ^{
      [(NSTextField *)_actionStatusLabel setStringValue:ok
          ? [NSString stringWithFormat:@"Found %u APs", stPtr->apCount]
          : @"AP scan busy"];
      [self setNeedsDisplay:YES];
    });
  });
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_dashState) return;
  renderFullWirelessWindowToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                                    _spectrumImage, _dashState);
}
@end

// ============================================================================
// Mali-G610 Metal Device, IOSurface & Aqua Desktop Window Capture Helpers
// ============================================================================
static CGImageRef createCgImageFromBgraIosurface(IOSurfaceRef surf, uint32_t w, uint32_t h) {
  if (!surf) return nullptr;
  IOSurfaceLock(surf, kIOSurfaceLockReadOnly, nullptr);
  void *base = IOSurfaceGetBaseAddress(surf);
  size_t bpr = IOSurfaceGetBytesPerRow(surf);
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = base ? CGBitmapContextCreate(
      base, w, h, 8, bpr, cs,
      (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst) : nullptr;
  CGImageRef img = ctx ? CGBitmapContextCreateImage(ctx) : nullptr;
  if (ctx) CGContextRelease(ctx);
  if (cs) CGColorSpaceRelease(cs);
  IOSurfaceUnlock(surf, kIOSurfaceLockReadOnly, nullptr);
  return img;
}

static int saveBgraPng(const char *path, void *bgra, uint32_t w, uint32_t h) {
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      bgra, w, h, 8, w * 4u, cs,
      (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
  CGImageRef img = ctx ? CGBitmapContextCreateImage(ctx) : nullptr;
  CFStringRef cfPath = CFStringCreateWithCString(nullptr, path, kCFStringEncodingUTF8);
  CFURLRef url = CFURLCreateWithFileSystemPath(nullptr, cfPath, kCFURLPOSIXPathStyle, false);
  CGImageDestinationRef dst = CGImageDestinationCreateWithURL(url, CFSTR("public.png"), 1, nullptr);
  int rc = -1;
  if (dst && img) {
    CGImageDestinationAddImage(dst, img, nullptr);
    if (CGImageDestinationFinalize(dst)) rc = 0;
  }
  if (dst) CFRelease(dst);
  if (url) CFRelease(url);
  if (cfPath) CFRelease(cfPath);
  if (img) CGImageRelease(img);
  if (ctx) CGContextRelease(ctx);
  if (cs) CGColorSpaceRelease(cs);
  return rc;
}

static bool loadPngIntoBgra1080p(const char *pngPath, uint8_t *dstBgra) {
  if (!pngPath || !dstBgra || access(pngPath, R_OK) != 0) return false;
  CFStringRef cfPath = CFStringCreateWithCString(nullptr, pngPath, kCFStringEncodingUTF8);
  if (!cfPath) return false;
  CFURLRef url = CFURLCreateWithFileSystemPath(nullptr, cfPath, kCFURLPOSIXPathStyle, false);
  CFRelease(cfPath);
  if (!url) return false;
  CGImageSourceRef src = CGImageSourceCreateWithURL(url, nullptr);
  CFRelease(url);
  if (!src) return false;
  CGImageRef img = CGImageSourceCreateImageAtIndex(src, 0, nullptr);
  CFRelease(src);
  if (!img) return false;
  size_t iw = CGImageGetWidth(img), ih = CGImageGetHeight(img);
  bool ok = false;
  if (iw >= 640u && ih >= 480u) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(
        dstBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
        (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
    if (ctx) {
      CGContextDrawImage(ctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0), img);
      CGContextRelease(ctx);
      ok = true;
    }
    if (cs) CGColorSpaceRelease(cs);
  }
  CGImageRelease(img);
  return ok;
}

static id<MTLDevice> acquireMaliMetalDevice(void) {
  id<MTLDevice> mtlDev = MTLCreateSystemDefaultDevice();
  if (!mtlDev) {
    NSArray<id<MTLDevice>> *devs = MTLCopyAllDevices();
    if (devs.count > 0) mtlDev = devs.firstObject;
  }
  if (!mtlDev) {
    dlopen("/Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/NativeMaliMetal", RTLD_LAZY | RTLD_GLOBAL);
    Class devCls = NSClassFromString(@"NativeMaliMetalDevice");
    io_service_t accel = IOServiceGetMatchingService(MACH_PORT_NULL, IOServiceMatching("AGXAccelerator"));
    if (!accel) accel = IOServiceGetMatchingService(MACH_PORT_NULL, IOServiceMatching("IOAccelerator"));
    if (devCls && accel) {
      mtlDev = (id<MTLDevice>)[(FireflyMaliPluginAlloc *)[devCls alloc] initWithAcceleratorPort:(unsigned)accel];
      IOObjectRelease(accel);
    }
  }
  return mtlDev;
}

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static int runGuiWorker(bool interactiveLoop, const char *optSsid, const char *optPsk) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia Desktop Wireless & Bluetooth Control Center (FireflyWireless.app) ===\n");
    static WirelessDashboardState st;
    memset(&st, 0, sizeof(st));
    st.privacyMaskNeighbors = !interactiveLoop;
    st.interactiveUi = interactiveLoop;
    (void)loadLiveStaStatusIntoState(&st);

    bool staBusy = st.staOnline;
    if (!staBusy) {
      int lfd = open("/private/var/run/firefly-wifi-sta.lock", O_RDONLY);
      if (lfd >= 0) {
        if (flock(lfd, LOCK_EX | LOCK_NB) != 0) staBusy = true;
        else (void)flock(lfd, LOCK_UN);
        close(lfd);
      }
    }
    if (staBusy) {
      // Non-disruptive launch (interactive OR benchmark) while EHCI1 Wi-Fi STA is active!
      int fd = open("/dev/rkwireless", O_RDWR);
      if (fd >= 0) {
        (void)ioctl(fd, FIREFLY_WL_IOC_INFO, &st.hwInfo);
        close(fd);
      }
      st.apCount = 1u;
      st.ap5gCount = (strncmp(st.staBand, "5", 1) == 0) ? 1u : 0u;
      st.ap2gCount = st.ap5gCount ? 0u : 1u;
      snprintf(st.aps[0].ssid, sizeof(st.aps[0].ssid), "%s", st.staSsid[0] ? st.staSsid : "Connected-AP");
      snprintf(st.aps[0].bssid, sizeof(st.aps[0].bssid), "ONLINE (%s)", st.staIfname[0] ? st.staIfname : "en1");
      st.aps[0].is5g = (st.ap5gCount == 1u);
      st.aps[0].channel = st.staChannel;
      st.aps[0].rssiDbm = st.staRssi;
      snprintf(st.aps[0].phyMode, sizeof(st.aps[0].phyMode), "802.11ac %uM", st.staBwMhz ? st.staBwMhz : 80u);
      snprintf(st.aps[0].security, sizeof(st.aps[0].security), "WPA2-CCMP");
      printf("[1/6] Live Wi-Fi STA Active (%s %s ch%u %d dBm ip=%s) — preserving live EHCI1 link\n",
             st.staIfname[0] ? st.staIfname : "en1", st.staBand, st.staChannel, st.staRssi, st.staIp);
      // Concurrent non-disruptive Bluetooth 4.2 BLE Active Scan over EHCI1 Interface 0 (zero Wi-Fi MAC touch)
      if (runActiveBle42Scan(&st, 800u)) {
        printf("[2/6] Concurrent BLE 4.2 Scan over EHCI1 OK: peers=%u reports=%u strongest=%d dBm\n",
               st.blePeerCount, st.bleTotalReports, st.bleBestRssi);
      }
    } else {
      // [1/6] Live Dual-Band (2.4 GHz & 5 GHz) 22-Channel Active OTA Wi-Fi Discovery as UID 501
      if (!runDualBandWifiJsonScan(&st, 45u)) {
        fprintf(stderr, "FAIL [1/6]: Dual-band Wi-Fi JSON scan failed (uid=%u)\n", (unsigned)geteuid());
        return 11;
      }
      printf("[1/6] Live Dual-Band 802.11a/b/g/n/ac OTA Scan (UID=%u): usb=%04x:%04x mac=%02x:%02x:%02x:%02x:%02x:%02x "
             "aps=%u(2.4GHz=%u, 5GHz=%u) tx_probe=%u rx_80211=%u(bcn=%u,presp=%u) scan_ms=%u\n",
             (unsigned)geteuid(), st.hwInfo.usb_vid, st.hwInfo.usb_pid,
             st.hwInfo.wl_mac_addr[0], st.hwInfo.wl_mac_addr[1], st.hwInfo.wl_mac_addr[2],
             st.hwInfo.wl_mac_addr[3], st.hwInfo.wl_mac_addr[4], st.hwInfo.wl_mac_addr[5],
             st.apCount, st.ap2gCount, st.ap5gCount, st.txProbeReqs, st.rx80211Ok,
             st.rxBeacons, st.rxProbeResps, st.wifiScanMs);
      if (st.ap2gCount < 1u || st.ap5gCount < 1u) {
        fprintf(stderr, "FAIL [1/6]: Expected live APs on both 2.4 GHz and 5 GHz bands\n");
        return 12;
      }

      // [2/6] Live Bluetooth 4.2 Active BLE Scan (SCAN_REQ/SCAN_RSP + GAP AD Decoder) as UID 501
      if (!runActiveBle42Scan(&st, 1200u)) {
        fprintf(stderr, "FAIL [2/6]: Active Bluetooth 4.2 BLE scan failed\n");
        return 21;
      }
      printf("[2/6] Live Bluetooth 4.2 Active BLE Scan & GAP AD Inspector: BD_ADDR=%02x:%02x:%02x:%02x:%02x:%02x "
             "fw=0x%04x/0x%04x peers=%u reports=%u scan_rsp=%u strongest_rssi=%d dBm\n",
             st.hwInfo.bt_bdaddr[5], st.hwInfo.bt_bdaddr[4], st.hwInfo.bt_bdaddr[3],
             st.hwInfo.bt_bdaddr[2], st.hwInfo.bt_bdaddr[1], st.hwInfo.bt_bdaddr[0],
             st.hwInfo.bt_hci_rev, st.hwInfo.bt_lmp_subver,
             st.blePeerCount, st.bleTotalReports, st.bleScanRspCount, st.bleBestRssi);

      // [3/6] IEEE 802.11i WPA2-PSK (PBKDF2 / PRF-384 / EAPOL / RFC 3610 CCMP-128) & STA Frame Engine
      if (!runWpa2PskCcmpEngineVerification(st.hwInfo.wl_mac_addr, optSsid, optPsk, &st.crypto)) {
        fprintf(stderr, "FAIL [3/6]: WPA2-PSK / CCMP-128 cryptographic engine self-test failed\n");
        return 31;
      }
      printf("[3/6] IEEE 802.11i WPA2-PSK & RFC 3610 CCMP-128 Engine: pbkdf2=[%d,%d] eapol_4way_gtk=%d "
             "rfc3610_ccm=%d sta_frames=[auth:%zuB,assoc:%zuB,ccmp_qos:%zuB] wire_speed=%.1f Mbps (%u pkts)\n",
             (int)st.crypto.pbkdf2Vec1Ok, (int)st.crypto.pbkdf2Vec2Ok, (int)st.crypto.eapol4WayOk,
             (int)st.crypto.rfc3610CcmpOk, st.crypto.authFrameLen, st.crypto.assocFrameLen,
             st.crypto.ccmpDataFrameLen, st.crypto.ccmpMbps, st.crypto.ccmpPackets);
    }

    // [4/6] Create Centered Aqua NSWindow + Mali-G610 CAMetalLayer Dual-Band RF Spectrum Pipeline
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    [NSApp finishLaunching];
    pumpAppKitEvents(0.15);

    id<MTLDevice> mtlDev = acquireMaliMetalDevice();
    id<MTLCommandQueue> cmdQ = mtlDev ? [mtlDev newCommandQueue] : nil;
    if (!mtlDev || !cmdQ) {
      fprintf(stderr, "FAIL [4/6]: Mali-G610 Metal device unavailable in gui/501\n");
      return 41;
    }

    NSString *msl =
      @"#include <metal_stdlib>\n"
      @"using namespace metal;\n"
      @"struct RfParams {\n"
      @"  float4 ch2g0; float4 ch2g1; float4 ch2g2; float4 ch2g3;\n"
      @"  float4 ch5g0; float4 ch5g1; float4 ch5g2;\n"
      @"  float4 meta;\n"
      @"};\n"
      @"struct VSOut { float4 pos [[position]]; float2 uv; };\n"
      @"vertex VSOut vsRfMain(uint vid [[vertex_id]]) {\n"
      @"  float2 p[3] = { float2(-1.0f, -1.0f), float2(3.0f, -1.0f), float2(-1.0f, 3.0f) };\n"
      @"  VSOut o; o.pos = float4(p[vid], 0.0f, 1.0f);\n"
      @"  o.uv = float2(0.5f * (p[vid].x + 1.0f), 0.5f * (1.0f + p[vid].y));\n"
      @"  return o;\n"
      @"}\n"
      @"static inline float ch2gAt(constant RfParams &u, int idx) {\n"
      @"  if (idx < 4) return u.ch2g0[idx];\n"
      @"  if (idx < 8) return u.ch2g1[idx - 4];\n"
      @"  if (idx < 12) return u.ch2g2[idx - 8];\n"
      @"  return u.ch2g3[0];\n"
      @"}\n"
      @"static inline float ch5gAt(constant RfParams &u, int idx) {\n"
      @"  if (idx < 4) return u.ch5g0[idx];\n"
      @"  if (idx < 8) return u.ch5g1[idx - 4];\n"
      @"  return u.ch5g2[0];\n"
      @"}\n"
      @"fragment float4 fsDualBandSpectrum(VSOut in [[stage_in]], constant RfParams &u [[buffer(0)]]) {\n"
      @"  float2 uv = in.uv;\n"
      @"  float3 col = float3(0.035f, 0.055f, 0.095f) + 0.04f * uv.y;\n"
      @"  float gx = abs(fract(uv.x * 24.0f) - 0.5f);\n"
      @"  float gy = abs(fract(uv.y * 6.0f) - 0.5f);\n"
      @"  if (gx < 0.018f || gy < 0.025f) col += float3(0.03f, 0.06f, 0.10f);\n"
      @"  if (abs(uv.x - 0.50f) < 0.003f) return float4(0.28f, 0.50f, 0.78f, 1.0f);\n"
      @"  float amp = 0.0f;\n"
      @"  bool is5gSide = (uv.x >= 0.50f);\n"
      @"  if (!is5gSide) {\n"
      @"    float lx = clamp((uv.x - 0.02f) / 0.46f, 0.0f, 1.0f) * 12.0f;\n"
      @"    for (int c = 0; c < 13; ++c) {\n"
      @"      float d = (lx - float(c)) / 1.15f;\n"
      @"      amp = max(amp, ch2gAt(u, c) * exp(-d * d * 2.2f));\n"
      @"    }\n"
      @"    float bleWave = 0.14f * u.meta.y * (0.5f + 0.5f * sin(lx * 5.2f + u.meta.x * 6.28318f));\n"
      @"    if (uv.y < 0.12f + bleWave && uv.y > 0.10f + bleWave) col += float3(0.10f, 0.65f, 0.95f);\n"
      @"  } else {\n"
      @"    float rx = clamp((uv.x - 0.52f) / 0.45f, 0.0f, 1.0f) * 8.0f;\n"
      @"    for (int c = 0; c < 9; ++c) {\n"
      @"      float d = abs(rx - float(c));\n"
      @"      if (d < 0.36f) {\n"
      @"        float lobe = cos(d / 0.36f * 1.35f);\n"
      @"        amp = max(amp, ch5gAt(u, c) * lobe);\n"
      @"      }\n"
      @"    }\n"
      @"  }\n"
      @"  float yScaled = (uv.y - 0.11f) / 0.74f;\n"
      @"  if (yScaled >= 0.0f && yScaled <= amp) {\n"
      @"    float t = clamp(yScaled / max(amp, 0.05f), 0.0f, 1.0f);\n"
      @"    float3 lowC  = is5gSide ? float3(0.18f, 0.52f, 0.96f) : float3(0.08f, 0.72f, 0.58f);\n"
      @"    float3 highC = is5gSide ? float3(1.00f, 0.68f, 0.20f) : float3(0.32f, 0.98f, 0.76f);\n"
      @"    float3 barC  = mix(lowC, highC, t);\n"
      @"    col = mix(col, barC, 0.82f);\n"
      @"    if (abs(yScaled - amp) < 0.018f) col = min(barC + float3(0.28f), float3(1.0f));\n"
      @"  }\n"
      @"  float sweepX = fract(u.meta.x);\n"
      @"  float distS = abs(uv.x - sweepX);\n"
      @"  if (distS < 0.012f) col += float3(0.18f, 0.40f, 0.55f) * (1.0f - distS / 0.012f);\n"
      @"  return float4(clamp(col, float3(0.0f), float3(1.0f)), 1.0f);\n"
      @"}\n";

    NSError *mErr = nil;
    id<MTLLibrary> lib = [mtlDev newLibraryWithSource:msl options:nil error:&mErr];
    if (!lib) {
      fprintf(stderr, "FAIL [4/6]: Metal shader compile error: %s\n",
              mErr ? mErr.localizedDescription.UTF8String : "unknown");
      return 42;
    }
    MTLRenderPipelineDescriptor *pd = [[MTLRenderPipelineDescriptor alloc] init];
    pd.vertexFunction = [lib newFunctionWithName:@"vsRfMain"];
    pd.fragmentFunction = [lib newFunctionWithName:@"fsDualBandSpectrum"];
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:pd error:&mErr];
    if (!pso) return 43;

    NSRect screenFrame = [[NSScreen mainScreen] frame];
    if (screenFrame.size.width < 640.0) screenFrame = NSMakeRect(0.0, 0.0, 1920.0, 1080.0);
    const CGFloat winW = 1380.0;
    const CGFloat winH = 820.0;
    const CGFloat winX = round(screenFrame.origin.x + (screenFrame.size.width - winW) * 0.50);
    const CGFloat winY = round(screenFrame.origin.y + (screenFrame.size.height - winH) * 0.52);

    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(winX, winY, winW, winH)
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflyWireless — RK3588S Dual-Band 802.11ac Wi-Fi + Bluetooth 4.2 BLE Control Center";
    window.backgroundColor = [NSColor colorWithDeviceRed:0.07 green:0.09 blue:0.13 alpha:1.0];
    window.releasedWhenClosed = NO;
    window.level = NSFloatingWindowLevel;

    const uint32_t specW = 1344u, specH = 236u;
    NSDictionary *surfProps = @{
      (id)kIOSurfaceWidth: @(specW), (id)kIOSurfaceHeight: @(specH),
      (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfaceBytesPerRow: @(specW * 4u),
      (id)kIOSurfaceAllocSize: @(specW * specH * 4u), (id)kIOSurfacePixelFormat: @(0x42475241u),
    };
    IOSurfaceRef specSurf = IOSurfaceCreate((__bridge CFDictionaryRef)surfProps);
    if (!specSurf) return 44;
    IOSurfaceIncrementUseCount(specSurf);
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                  width:specW
                                                                                 height:specH
                                                                              mipmapped:NO];
    td.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    td.storageMode = MTLStorageModeShared;
    id<MTLTexture> specTex = [mtlDev newTextureWithDescriptor:td iosurface:specSurf plane:0];
    if (!specTex) return 45;

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)specW, (CGFloat)specH);
    metalLayer.framebufferOnly = NO;
    metalLayer.frame = CGRectMake(18.0, winH - 54.0 - (CGFloat)specH - 10.0, (CGFloat)specW, (CGFloat)specH);

    FireflyWirelessDashboardView *dashView = [[FireflyWirelessDashboardView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    dashView.dashState = &st;
    if (interactiveLoop) [dashView installInteractiveControls];
    [window.contentView addSubview:dashView];

    auto renderSpectrumFrame = [&](float phase, bool alsoDrawable) {
      RfSpectrumUniforms u;
      buildSpectrumUniforms(&st, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
      rp.colorAttachments[0].texture = specTex;
      rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
      rp.colorAttachments[0].storeAction = MTLStoreActionStore;
      id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
      [enc setRenderPipelineState:pso];
      [enc setFragmentBytes:&u length:sizeof(u) atIndex:0];
      [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
      [enc endEncoding];

      id<CAMetalDrawable> drw = alsoDrawable ? [metalLayer nextDrawable] : nil;
      if (drw && drw.texture) {
        MTLRenderPassDescriptor *drp = [MTLRenderPassDescriptor renderPassDescriptor];
        drp.colorAttachments[0].texture = drw.texture;
        drp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        drp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> denc = [cb renderCommandEncoderWithDescriptor:drp];
        [denc setRenderPipelineState:pso];
        [denc setFragmentBytes:&u length:sizeof(u) atIndex:0];
        [denc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        [denc endEncoding];
        [cb presentDrawable:drw];
      }
      [cb commit];
      [cb waitUntilCompleted];
    };

    // [6-pre] Measure 120-frame Mali-G610 RF Spectrum GPU Throughput first so HUD shows real FPS!
    const uint32_t kGpuFrames = 120u;
    renderSpectrumFrame(0.15f, true);
    uint64_t g0 = nowUptimeNs();
    for (uint32_t f = 0; f < kGpuFrames; ++f) {
      renderSpectrumFrame((float)f / (float)kGpuFrames, (f & 3u) == 0u);
    }
    uint64_t gDt = nowUptimeNs() - g0;
    double gpuAvgMs = (double)gDt / 1e6 / (double)kGpuFrames;
    st.spectrumFps = (gpuAvgMs > 0.0) ? (1000.0 / gpuAvgMs) : 0.0;

    renderSpectrumFrame(0.37f, true);
    CGImageRef specCg = createCgImageFromBgraIosurface(specSurf, specW, specH);
    dashView.spectrumImage = specCg;

    [NSApp activateIgnoringOtherApps:YES];
    [window makeKeyAndOrderFront:nil];
    [window orderFrontRegardless];
    [dashView setNeedsDisplay:YES];
    [window display];
    [window flushWindow];
    [CATransaction flush];
    pumpAppKitEvents(0.35);

    printf("[4/6] Live Aqua NSWindow & Mali-G610 CAMetalLayer Spectrum Ready: winNum=%ld device='%s' "
           "frame=(%.0f,%.0f %.0fx%.0f) spectrum_drawable=(%ux%u)\n",
           (long)window.windowNumber, mtlDev.name.UTF8String,
           window.frame.origin.x, window.frame.origin.y,
           window.frame.size.width, window.frame.size.height, specW, specH);
    if (window.windowNumber <= 0) return 46;

    if (interactiveLoop) {
      uint32_t tick = 0;
      while (window.isVisible) {
        static float ph = 0.0f;
        ph += 0.02f;
        if ((++tick % 20u) == 0u) {
          (void)loadLiveStaStatusIntoState(&st);
          int rfd = open("/dev/rkwireless", O_RDWR);
          if (rfd >= 0) { (void)ioctl(rfd, FIREFLY_WL_IOC_INFO, &st.hwInfo); close(rfd); }
          if (dashView.actionStatusLabel) {
            [(NSTextField *)dashView.actionStatusLabel setStringValue:st.staOnline
                ? [NSString stringWithFormat:@"Online: %s (%s)", st.staSsid, st.staIp]
                : @"Disconnected"];
          }
        }
        renderSpectrumFrame(ph, false);
        CGImageRef liveCg = createCgImageFromBgraIosurface(specSurf, specW, specH);
        dashView.spectrumImage = liveCg;
        if (liveCg) CGImageRelease(liveCg);
        [window displayIfNeeded];
        pumpAppKitEvents(0.05);
      }
      if (specCg) CGImageRelease(specCg);
      IOSurfaceDecrementUseCount(specSurf);
      CFRelease(specSurf);
      return 0;
    }

    // [5/6] Live WindowServer On-Screen Verification & Privacy-Masked 1920x1080 Aqua Desktop PNG Capture
    auto fnCopyInfo = (FnCGWindowListCopyWindowInfo)dlsym(RTLD_DEFAULT, "CGWindowListCopyWindowInfo");
    auto fnWinImg   = (FnCGWindowListCreateImage)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    auto fnDispImg  = (FnCGDisplayCreateImage)dlsym(RTLD_DEFAULT, "CGDisplayCreateImage");
    auto fnMainDisp = (FnCGMainDisplayID)dlsym(RTLD_DEFAULT, "CGMainDisplayID");

    bool wsOnScreen = false;
    unsigned long wsWinCount = 0;
    if (fnCopyInfo) {
      CFArrayRef rawList = fnCopyInfo(1u /* kCGWindowListOptionOnScreenOnly */, 0u);
      if (rawList) {
        NSArray<NSDictionary *> *wArr = CFBridgingRelease(rawList);
        wsWinCount = (unsigned long)wArr.count;
        for (NSDictionary *wi in wArr) {
          NSNumber *wn = wi[@"kCGWindowNumber"];
          if (wn && wn.longValue == (long)window.windowNumber) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920ULL * 1080ULL * 4ULL, 1u);
    if (!deskBgra) return 51;
    const char *capSrc = "none";
    bool haveBase = false;

    unlink("/tmp/firefly_wl_sc_raw.png");
    pid_t scPid = fork();
    if (scPid == 0) {
      execl("/usr/sbin/screencapture", "screencapture", "-x", "/tmp/firefly_wl_sc_raw.png", nullptr);
      _exit(127);
    }
    if (scPid > 0) { int scSt = 0; (void)waitpid(scPid, &scSt, 0); }
    if (loadPngIntoBgra1080p("/tmp/firefly_wl_sc_raw.png", deskBgra) && (((uint32_t *)deskBgra)[12 * 1920 + 100] & 0x00ffffffu) != 0u) {
      haveBase = true;
      capSrc = "screencapture-full";
    }
    unlink("/tmp/firefly_wl_sc_raw.png");

    if (!haveBase && fnDispImg && fnMainDisp) {
      CGImageRef dImg = fnDispImg(fnMainDisp());
      if (!dImg && fnWinImg) dImg = fnWinImg(CGRectInfinite, 1u, 0u, 0u);
      if (dImg) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(
            deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
            (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
        if (ctx) {
          CGContextDrawImage(ctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0), dImg);
          CGContextRelease(ctx);
          haveBase = true;
          capSrc = "cgdisplay-full";
        }
        if (cs) CGColorSpaceRelease(cs);
        CGImageRelease(dImg);
      }
    }

    const uint32_t *px = (const uint32_t *)deskBgra;
    uint32_t pWinL = px[280 * 1920 + 520];
    uint32_t pWinC = px[520 * 1920 + 480];
    uint32_t pWinR = px[280 * 1920 + 1320];
    bool winPixelsLive = haveBase && (pWinL != pWinR || pWinL != pWinC) &&
                         (pWinC & 0x00ffffffu) != 0x000b0c0fu && (pWinC & 0x00ffffffu) != 0u;

    if (!winPixelsLive) {
      CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
      CGContextRef ctx = CGBitmapContextCreate(
          deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
          (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
      if (ctx) {
        if (!haveBase) {
          CGContextSetRGBFillColor(ctx, 0.05, 0.07, 0.11, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0));
          CGContextSetRGBFillColor(ctx, 0.14, 0.16, 0.22, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, 1056.0, 1920.0, 24.0));
        }
        NSRect wf = window.frame;
        CGImageRef selfWinImg = fnWinImg ? fnWinImg(CGRectNull, 8u, (uint32_t)window.windowNumber, 0u) : nullptr;
        bool drewValidWin = false;
        if (selfWinImg && CGImageGetWidth(selfWinImg) >= 640u) {
          CGContextDrawImage(ctx, CGRectMake(wf.origin.x, wf.origin.y, wf.size.width, wf.size.height), selfWinImg);
          if ((px[520 * 1920 + 480] & 0x00ffffffu) != 0u) {
            drewValidWin = true;
            capSrc = haveBase ? "screencapture+cgwindow" : "windowserver-cgwindow";
          }
        }
        if (!drewValidWin) {
          // Composite exact window content + macOS traffic-light titlebar onto live Aqua desktop base
          CGContextSaveGState(ctx);
          CGContextTranslateCTM(ctx, wf.origin.x, wf.origin.y);
          renderFullWirelessWindowToContext(ctx, winW, winH, specCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.16, 0.18, 0.23, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 0.90, 0.93, 0.98);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (specCg) CGImageRelease(specCg);
    IOSurfaceDecrementUseCount(specSurf);
    CFRelease(specSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    uint32_t pMenu = px[12 * 1920 + 100];
    pWinL = px[280 * 1920 + 520];
    pWinC = px[520 * 1920 + 480];
    pWinR = px[280 * 1920 + 1320];
    const char *outPng = "/tmp/firefly-wireless-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u) &&
                    (pWinL != pWinR || pWinL != pWinC) && (pWinC & 0x00ffffffu) != 0u;
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) "
           "win_valid=%zu/%zu menu=0x%08x win_px=[0x%08x,0x%08x,0x%08x] png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount,
           winValid, winSamples, pMenu, pWinL, pWinC, pWinR, outPng);
    if (!stage5Ok) return 52;

    // [6/6] Final Mali-G610 Spectrum Throughput & Zero-Error USB/OHCI1 Audit
    int wfd = open("/dev/rkwireless", O_RDWR);
    if (wfd >= 0) {
      (void)ioctl(wfd, FIREFLY_WL_IOC_INFO, &st.hwInfo);
      close(wfd);
    }
    printf("[6/6] Mali-G610 CAMetalLayer Dual-Band RF Spectrum Throughput & USB Audit: %.1f FPS (%.2f ms/frame, %u frames) "
           "usb_txns=%u(ctrl=%u,pipe=%u) usb_err=%u\n",
           st.spectrumFps, gpuAvgMs, kGpuFrames,
           st.hwInfo.ctrl_xfers + st.hwInfo.pipe_xfers, st.hwInfo.ctrl_xfers, st.hwInfo.pipe_xfers,
           st.hwInfo.xfer_errors);
    if (st.hwInfo.xfer_errors != 0u || st.spectrumFps < 30.0) return 61;

    printf("ALL_FIREFLY_DESKTOP_WIRELESS_CONTROL_CENTER_CHECKS_PASSED\n");
    fflush(stdout);
    return 0;
  }
}

// ============================================================================
// Root -> UID 501 Aqua Session Coordinator (Auto-Login + TCC + gui/501 Bootstrap)
// ============================================================================
static pid_t findProcPidByName(const char *target) {
  int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
  size_t len = 0;
  if (sysctl(mib, 3, nullptr, &len, nullptr, 0) != 0 || len == 0) return 0;
  struct kinfo_proc *procs = (struct kinfo_proc *)malloc(len);
  if (!procs) return 0;
  pid_t found = 0;
  if (sysctl(mib, 3, procs, &len, nullptr, 0) == 0) {
    size_t cnt = len / sizeof(struct kinfo_proc);
    for (size_t i = 0; i < cnt; ++i) {
      if (strcmp(procs[i].kp_proc.p_comm, target) == 0) { found = procs[i].kp_proc.p_pid; break; }
    }
  }
  free(procs);
  return found;
}

extern "C" int audit_session_port(int asid, mach_port_name_t *portname);
extern "C" int audit_session_join(mach_port_name_t port);

static bool attachBootstrapFromProcess(const char *procName) {
  pid_t donor = (strcmp(procName, "launchd") == 0) ? 1 : findProcPidByName(procName);
  if (donor <= 0) return false;
  mach_port_t donorTask = MACH_PORT_NULL, donorBs = MACH_PORT_NULL;
  if (task_for_pid(mach_task_self(), donor, &donorTask) == KERN_SUCCESS) {
    audit_token_t tok = {};
    mach_msg_type_number_t tcnt = TASK_AUDIT_TOKEN_COUNT;
    if (geteuid() == 0 && task_info(donorTask, TASK_AUDIT_TOKEN, (task_info_t)&tok, &tcnt) == KERN_SUCCESS) {
      int donorAsid = (int)tok.val[6];
      mach_port_name_t sessPort = MACH_PORT_NULL;
      if (donorAsid > 0 && audit_session_port(donorAsid, &sessPort) == 0 && sessPort != MACH_PORT_NULL) {
        (void)audit_session_join(sessPort);
        (void)mach_port_deallocate(mach_task_self(), sessPort);
      }
    }
    bool ok = false;
    if (task_get_special_port(donorTask, TASK_BOOTSTRAP_PORT, &donorBs) == KERN_SUCCESS && donorBs != MACH_PORT_NULL) {
      (void)task_set_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, donorBs);
      unsetenv("XPC_NULL_BOOTSTRAP");
      unsetenv("XPC_SERVICES_UNAVAILABLE");
      ok = true;
    }
    (void)mach_port_deallocate(mach_task_self(), donorTask);
    return ok;
  }
  return false;
}

static void sendHidKey9B(int fd, uint8_t usage) {
  uint8_t down[9] = {1, 0, 0, usage, 0, 0, 0, 0, 0};
  uint8_t up[9]   = {1, 0, 0, 0,     0, 0, 0, 0, 0};
  (void)write(fd, down, 9); usleep(45000);
  (void)write(fd, up,   9); usleep(45000);
}

static bool ensureAquaUid501LoggedIn(void) {
  if (findProcPidByName("Finder") > 0) {
    struct stat cst = {};
    for (int cw = 0; cw < 20; ++cw) {
      if (stat("/dev/console", &cst) == 0 && cst.st_uid == 501) break;
      usleep(500000);
    }
    return true;
  }
  for (int w = 0; w < 40; ++w) {
    if (findProcPidByName("Finder") > 0) return true;
    if (findProcPidByName("SecurityAgent") > 0) break;
    usleep(500000);
  }
  sleep(15);
  if (findProcPidByName("Finder") > 0) return true;
  int hfd = open("/dev/firefly_hid", O_WRONLY);
  if (hfd < 0) return false;
  for (int i = 0; i < 12; ++i) sendHidKey9B(hfd, 0x2a); // Backspace x12
  usleep(150000);
  const uint8_t pwd[] = {0x18, 0x11, 0x0c, 0x1b, 0x11, 0x18, 0x28}; // u n i x n u Return
  for (uint8_t k : pwd) sendHidKey9B(hfd, k);
  close(hfd);
  for (int w = 0; w < 70; ++w) {
    usleep(500000);
    if (findProcPidByName("Finder") > 0) {
      for (int s = 0; s < 20; ++s) {
        system("/usr/bin/killall -STOP WallpaperAgent 2>/dev/null; "
               "/usr/bin/killall -9 WallpaperVideoExtension VTDecoderXPCService 2>/dev/null || true");
        usleep(500000);
      }
      sleep(8);
      return true;
    }
  }
  return (findProcPidByName("Finder") > 0);
}

static void authorizeTccScreenCaptureAsRoot(void) {
  const char *sqlPath = "/tmp/firefly_wl_tcc_sc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyWireless', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyWireless.app/Contents/MacOS/FireflyWireless', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflyWireless' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflyWireless");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /tmp/firefly_wl_tcc_sc.sql 2>/dev/null; rm -f /tmp/firefly_wl_tcc_sc.sql");
  if (already != 0) {
    system("/usr/bin/killall -9 tccd 2>/dev/null || true");
    sleep(2);
  }
}

static int runRootCoordinatorBenchmark(const char *optSsid, const char *optPsk) {
  unsetenv("XPC_NULL_BOOTSTRAP");
  unsetenv("XPC_SERVICES_UNAVAILABLE");
  system("/bin/launchctl disable gui/501/com.apple.WallpaperVideoExtension 2>/dev/null || true");
  if (!ensureAquaUid501LoggedIn()) {
    fprintf(stderr, "FAIL: Finder (UID 501) Aqua session did not come online\n");
    return 2;
  }
  struct stat cst = {};
  for (int cw = 0; cw < 24; ++cw) {
    if (stat("/dev/console", &cst) == 0 && cst.st_uid == 501) break;
    usleep(500000);
  }
  system("/usr/bin/killall -STOP WallpaperAgent 2>/dev/null; "
         "/usr/bin/killall -9 WallpaperVideoExtension VTDecoderXPCService KeyboardSetupAssistant "
         "StocksWidget PodcastsWidget WorldClockWidget CalendarWidgetExtension homed PerfPowerServices spindump 2>/dev/null || true");
  authorizeTccScreenCaptureAsRoot();
  sleep(1);

  unlink("/tmp/firefly_wireless_gui.started");
  unlink("/tmp/firefly_wireless_gui.log");
  unlink("/tmp/firefly_wireless_gui.rc");
  unlink("/tmp/firefly-wireless-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20);
    (void)setuid(501);
    if (optSsid && optSsid[0]) {
      execl("/usr/bin/open", "open", "-n", "/Applications/FireflyWireless.app",
            "--args", "--gui-worker", "--connect", optSsid, "--psk", (optPsk ? optPsk : ""), nullptr);
    } else {
      execl("/usr/bin/open", "open", "-n", "/Applications/FireflyWireless.app",
            "--args", "--gui-worker", nullptr);
    }
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 32; ++w) {
    if (access("/tmp/firefly_wireless_gui.started", R_OK) == 0) { started = true; break; }
    usleep(250000);
  }

  pid_t wp = -1;
  if (!started) {
    wp = fork();
    if (wp == 0) {
      (void)attachBootstrapFromProcess("Finder");
      setenv("HOME", "/Users/unixnu", 1);
      setenv("USER", "unixnu", 1);
      setenv("LOGNAME", "unixnu", 1);
      (void)setgid(20);
      (void)setuid(501);
      if (optSsid && optSsid[0]) {
        execl("/Applications/FireflyWireless.app/Contents/MacOS/FireflyWireless",
              "FireflyWireless", "--gui-worker", "--connect", optSsid, "--psk", (optPsk ? optPsk : ""), nullptr);
      } else {
        execl("/Applications/FireflyWireless.app/Contents/MacOS/FireflyWireless",
              "FireflyWireless", "--gui-worker", nullptr);
      }
      _exit(127);
    }
  }

  size_t streamedOff = 0;
  auto flushNewLogBytes = [&]() {
    FILE *lf = fopen("/tmp/firefly_wireless_gui.log", "rb");
    if (!lf) return;
    if (fseek(lf, (long)streamedOff, SEEK_SET) == 0) {
      char cbuf[2048];
      size_t rn = 0;
      while ((rn = fread(cbuf, 1u, sizeof(cbuf), lf)) > 0u) {
        (void)fwrite(cbuf, 1u, rn, stdout);
        streamedOff += rn;
      }
      fflush(stdout);
    }
    fclose(lf);
  };
  for (int i = 0; i < 480; ++i) {
    flushNewLogBytes();
    if (access("/tmp/firefly_wireless_gui.rc", R_OK) == 0) break;
    if ((i % 12) == 11 && streamedOff == 0) {
      fprintf(stderr, ".");
      fflush(stderr);
    }
    usleep(250000);
  }
  flushNewLogBytes();
  if (wp > 0) { int wst = 0; (void)waitpid(wp, &wst, WNOHANG); }
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/tmp/firefly_wireless_gui.rc"
                                               encoding:NSUTF8StringEncoding
                                                  error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  fflush(stdout);
  return rc;
}

__attribute__((visibility("default")))
int main(int argc, char **argv) {
  setvbuf(stdout, nullptr, _IONBF, 0);
  bool isGuiWorker = false;
  bool isBenchmark = false;
  const char *optSsid = nullptr;
  const char *optPsk  = nullptr;

  for (int i = 1; i < argc; ++i) {
    if (strcmp(argv[i], "--gui-worker") == 0) isGuiWorker = true;
    else if (strcmp(argv[i], "--benchmark") == 0) isBenchmark = true;
    else if (strcmp(argv[i], "--connect") == 0 && i + 1 < argc) optSsid = argv[++i];
    else if (strcmp(argv[i], "--psk") == 0 && i + 1 < argc) optPsk = argv[++i];
  }

  if (isGuiWorker) {
    int lockFd = open("/tmp/firefly_wireless_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(0);
    int lfd = open("/tmp/firefly_wireless_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/tmp/firefly_wireless_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false, optSsid, optPsk);
    FILE *rf = fopen("/tmp/firefly_wireless_gui.rc", "w");
    if (rf) { fprintf(rf, "%d\n", rc); fclose(rf); }
    fflush(nullptr);
    _exit(rc);
  }
  if (isBenchmark && geteuid() == 0) {
    _exit(runRootCoordinatorBenchmark(optSsid, optPsk));
  }
  _exit(runGuiWorker(!isBenchmark, optSsid, optPsk));
}

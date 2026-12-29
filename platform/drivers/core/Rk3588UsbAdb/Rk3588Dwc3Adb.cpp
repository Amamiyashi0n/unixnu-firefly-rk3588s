// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// Rk3588Dwc3Adb: Synopsys DWC3 USB 2.0 High-Speed Device + /dev/firefly_adb
// for Firefly ROC-RK3588S-PC V12 (RK3588S Type-C OTG0 @ 0xfc000000).

#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOBufferMemoryDescriptor.h>
#include <kern/clock.h>
#include <kern/thread.h>
#include <pexpert/pexpert.h>
#include <stdint.h>
#include <string.h>

#include "firefly_adbd_blob.h"

extern "C" {
extern const unsigned char firefly_adbd_blob_data[];
extern const unsigned int  firefly_adbd_blob_size;
const unsigned char *firefly_adbd_get_blob(unsigned int *out_size) {
  if (out_size) *out_size = static_cast<unsigned int>(sizeof(firefly_adbd_blob));
  return firefly_adbd_blob;
}

vm_offset_t ml_io_map(vm_offset_t phys_addr, vm_size_t size);
vm_offset_t ml_io_map_wcomb(vm_offset_t phys_addr, vm_size_t size);

// Minimal BSD cdevsw / devfs / uio declarations (matching XNU bsd/sys/conf.h)
struct uio;
struct proc;
typedef int32_t dev_t;
typedef uint32_t uid_t;
typedef uint32_t gid_t;
typedef int64_t user_ssize_t;

typedef int open_close_fcn_t(dev_t dev, int flags, int devtype, struct proc *p);
typedef int read_write_fcn_t(dev_t dev, struct uio *uio, int ioflag);
typedef int ioctl_fcn_t(dev_t dev, unsigned long cmd, char *data, int fflag, struct proc *p);
typedef int stop_fcn_t(void *tp, int rw);
typedef int reset_fcn_t(int uban);
typedef int select_fcn_t(dev_t dev, int which, void *wql, struct proc *p);
typedef int mmap_fcn_t(dev_t dev, int64_t off, int prot);
typedef void strategy_fcn_t(void *bp);

struct cdevsw {
  open_close_fcn_t *d_open;
  open_close_fcn_t *d_close;
  read_write_fcn_t *d_read;
  read_write_fcn_t *d_write;
  ioctl_fcn_t      *d_ioctl;
  stop_fcn_t       *d_stop;
  reset_fcn_t      *d_reset;
  void             *d_ttys;
  select_fcn_t     *d_select;
  mmap_fcn_t       *d_mmap;
  strategy_fcn_t   *d_strategy;
  void             *d_reserved_1;
  void             *d_reserved_2;
  int               d_type;
};

int cdevsw_add(int index, const struct cdevsw *csw);
void *devfs_make_node(dev_t dev, int chrblk, uid_t uid, gid_t gid, int perms, const char *fmt, ...);
int uiomove(const char *cp, int n, struct uio *uio);
user_ssize_t uio_resid(struct uio *a_uio);
int enodev(void);
int nulldev(void);
} // extern "C"

namespace {

constexpr int kErrBusy  = 16; // EBUSY
constexpr int kErrInval = 22; // EINVAL
constexpr int kErrIO    = 5;  // EIO
constexpr int kErrIntr  = 4;  // EINTR

// RK3588S physical bases
constexpr uint64_t kGpio1Phys      = 0xfec20000ULL;
constexpr uint64_t kU2Phy0GrfPhys  = 0xfd5d0000ULL;
constexpr uint64_t kUsbGrfPhys     = 0xfd5ac000ULL;
constexpr uint64_t kDwc3Phys       = 0xfc000000ULL;

// DWC3 Global registers
constexpr uint32_t kGSBUSCFG0      = 0xc100;
constexpr uint32_t kGSBUSCFG1      = 0xc104;
constexpr uint32_t kGCTL           = 0xc110;
constexpr uint32_t kGSNPSID        = 0xc120;
constexpr uint32_t kGUSB2PHYCFG0   = 0xc200;
constexpr uint32_t kGUSB3PIPECTL0  = 0xc2c0;
constexpr uint32_t kGEVNTADRLO0    = 0xc400;
constexpr uint32_t kGEVNTADRHI0    = 0xc404;
constexpr uint32_t kGEVNTSIZ0      = 0xc408;
constexpr uint32_t kGEVNTCOUNT0    = 0xc40c;

// DWC3 Device registers
constexpr uint32_t kDCFG           = 0xc700;
constexpr uint32_t kDCTL           = 0xc704;
constexpr uint32_t kDEVTEN         = 0xc708;
constexpr uint32_t kDSTS           = 0xc70c;
constexpr uint32_t kDALEPENA       = 0xc720;

// DWC3 Endpoint Command registers
constexpr uint32_t kDEPCMDPAR2(uint32_t n) { return 0xc800 + n * 0x10 + 0x00; }
constexpr uint32_t kDEPCMDPAR1(uint32_t n) { return 0xc800 + n * 0x10 + 0x04; }
constexpr uint32_t kDEPCMDPAR0(uint32_t n) { return 0xc800 + n * 0x10 + 0x08; }
constexpr uint32_t kDEPCMD(uint32_t n)     { return 0xc800 + n * 0x10 + 0x0c; }

constexpr uint32_t kCMD_SETEPCONFIG      = 1;
constexpr uint32_t kCMD_SETTRANSFRESOURCE = 2;
constexpr uint32_t kCMD_SETSTALL         = 4;
constexpr uint32_t kCMD_CLEARSTALL       = 5;
constexpr uint32_t kCMD_STARTTRANSFER    = 6;
constexpr uint32_t kCMD_ENDTRANSFER      = 8;
constexpr uint32_t kCMD_STARTNEWCONFIG   = 9;
constexpr uint32_t kCMD_ACT              = (1u << 10);
constexpr uint32_t kCMD_HIPRI_FORCERM    = (1u << 11);

constexpr uint32_t kTRB_HWO              = (1u << 0);
constexpr uint32_t kTRB_LST              = (1u << 1);
constexpr uint32_t kTRB_ISP_IMI          = (1u << 10);
constexpr uint32_t kTRB_IOC              = (1u << 11);
constexpr uint32_t kTRBCTL_NORMAL        = (1u << 4);
constexpr uint32_t kTRBCTL_CONTROL_SETUP = (2u << 4);
constexpr uint32_t kTRBCTL_CONTROL_STAT2 = (3u << 4);
constexpr uint32_t kTRBCTL_CONTROL_STAT3 = (4u << 4);
constexpr uint32_t kTRBCTL_CONTROL_DATA  = (5u << 4);

struct alignas(16) Dwc3Trb {
  uint32_t bpl;
  uint32_t bph;
  uint32_t size;
  uint32_t ctrl;
};

struct __attribute__((packed)) UsbSetupPacket {
  uint8_t  bmRequestType;
  uint8_t  bRequest;
  uint16_t wValue;
  uint16_t wIndex;
  uint16_t wLength;
};

constexpr uint32_t kDmaSize       = 65536;
constexpr uint32_t kOffEvBuf      = 0x0000;
constexpr uint32_t kEvBufSize     = 4096;
constexpr uint32_t kOffSetup      = 0x1000;
constexpr uint32_t kOffEp0Data    = 0x1100;
constexpr uint32_t kOffTrbSetup   = 0x1800;
constexpr uint32_t kOffTrbData    = 0x1810;
constexpr uint32_t kOffTrbStatus  = 0x1820;
constexpr uint32_t kOffTrbEp1Out  = 0x1830;
constexpr uint32_t kOffTrbEp1In   = 0x1840;
constexpr uint32_t kOffEp1OutBuf  = 0x2000;
constexpr uint32_t kEp1BufSize    = 16384;
constexpr uint32_t kOffEp1InBuf   = 0x6000;

constexpr uint32_t kRxRingSize    = 65536;

static const uint8_t kDevDesc[18] = {
  18, 0x01, 0x00, 0x02, 0x00, 0x00, 0x00, 64,
  0x07, 0x22, 0x06, 0x00, 0x00, 0x04, 1, 2, 3, 1
};

static const uint8_t kDevQualDesc[10] = {
  10, 0x06, 0x00, 0x02, 0x00, 0x00, 0x00, 64, 1, 0
};

static const uint8_t kCfgDesc[32] = {
  9, 0x02, 32, 0, 1, 1, 0, 0x80, 250,
  9, 0x04, 0, 0, 2, 0xff, 0x42, 0x01, 4,
  7, 0x05, 0x01, 0x02, 0x00, 0x02, 0,
  7, 0x05, 0x81, 0x02, 0x00, 0x02, 0
};

static const char *kStrings[] = {
  nullptr,
  "Firefly",
  "ROC-RK3588S-PC macOS",
  "522485aca1eb578e",
  "ADB Interface",
};

struct __attribute__((packed)) AdbMessage {
  uint32_t command;
  uint32_t arg0;
  uint32_t arg1;
  uint32_t data_length;
  uint32_t data_check;
  uint32_t magic;
};

constexpr uint32_t kAdbCNXN = 0x4e584e43u;

struct Dwc3State {
  volatile uint32_t *gpio1;
  volatile uint32_t *u2phy0;
  volatile uint32_t *usbgrf;
  volatile uint32_t *dwc3;

  IOBufferMemoryDescriptor *dmaMem;
  uint8_t  *dmaVirt;
  uint32_t  dmaBus;

  uint32_t evPos;
  enum Ep0State { EP0_SETUP, EP0_DATA_IN, EP0_STATUS_2, EP0_STATUS_3_OUT } ep0State;
  bool configured;
  uint8_t ep1OutRsc;
  uint8_t ep1InRsc;
  bool ep1OutBusy;
  bool ep1InBusy;

  // Early-boot fallback CNXN state (before userspace adbd opens /dev/firefly_adb)
  uint32_t adbPendingPayload;
  uint32_t adbPendingCmd;
  bool adbSendPayloadNext;
  uint32_t adbTxPayloadLen;
  uint8_t adbTxPayload[256];

  // Userspace /dev/firefly_adb state
  IOLock  *lock;
  bool     userspaceOpen;
  bool     wantReconnect;
  bool     wantAbortEp1In;
  bool     sessionConfigured;
  bool     sessionDisconnected;

  uint8_t  rxRing[kRxRingSize];
  uint32_t rxHead;
  uint32_t rxTail;
  bool     rxStalled;

  uint8_t  txBuf[kEp1BufSize];
  uint8_t  rxTmp[4096];
  uint32_t txLen;
  bool     txWriting;
  bool     txPending;
  bool     txDone;
  int      txErr;

  int      devMajor;
  bool     devRegistered;
  volatile uint64_t pollHeartbeat;
};

static Dwc3State gUsb = {};
static bool gUsbStarted = false;

inline uint32_t rd32(volatile uint32_t *base, uint32_t off) {
  uint32_t v = base[off / 4];
  __asm__ volatile("dsb ld" ::: "memory");
  return v;
}

inline void wr32(volatile uint32_t *base, uint32_t off, uint32_t val) {
  __asm__ volatile("dsb st" ::: "memory");
  base[off / 4] = val;
  __asm__ volatile("dsb sy" ::: "memory");
}

void dmaCleanInv(void *virt, size_t bytes) {
  uint64_t ctr;
  __asm__ volatile("mrs %0, ctr_el0" : "=r"(ctr));
  const uintptr_t line = static_cast<uintptr_t>(4) << ((ctr >> 16) & 15);
  const uintptr_t end = reinterpret_cast<uintptr_t>(virt) + bytes;
  __asm__ volatile("dsb sy" ::: "memory");
  for (uintptr_t a = reinterpret_cast<uintptr_t>(virt) & ~(line - 1); a < end; a += line)
    __asm__ volatile("dc civac, %0" ::"r"(a) : "memory");
  __asm__ volatile("dsb sy" ::: "memory");
}

inline uint32_t rxUsedLocked() {
  return (gUsb.rxHead - gUsb.rxTail) & (kRxRingSize - 1);
}

inline uint32_t rxFreeLocked() {
  return (kRxRingSize - 1) - rxUsedLocked();
}

bool epCmd(uint32_t ep, uint32_t cmd, uint32_t p0, uint32_t p1, uint32_t p2, uint32_t *outCmd = nullptr) {
  wr32(gUsb.dwc3, kDEPCMDPAR2(ep), p2);
  wr32(gUsb.dwc3, kDEPCMDPAR1(ep), p1);
  wr32(gUsb.dwc3, kDEPCMDPAR0(ep), p0);
  wr32(gUsb.dwc3, kDEPCMD(ep), cmd | kCMD_ACT);
  for (int i = 0; i < 10000; ++i) {
    uint32_t v = rd32(gUsb.dwc3, kDEPCMD(ep));
    if ((v & kCMD_ACT) == 0) {
      if (outCmd) *outCmd = v;
      return true;
    }
    IODelay(1);
  }
  IOLog("FireflyUsb: epCmd timeout ep=%u cmd=0x%x\n", ep, cmd);
  return false;
}

void ep0Config(uint32_t ep, uint32_t maxpkt, uint32_t action) {
  uint32_t p0 = (action << 30) | (maxpkt << 3) | (0u << 1);
  uint32_t p1 = (ep << 25) | (1u << 8) | (1u << 10);
  epCmd(ep, kCMD_SETEPCONFIG, p0, p1, 0);
}

void ep0StartTrb(uint32_t ep, uint32_t trbOff, uint32_t bufOff, uint32_t len, uint32_t trbctl) {
  auto *trb = reinterpret_cast<Dwc3Trb *>(gUsb.dmaVirt + trbOff);
  trb->bpl  = gUsb.dmaBus + bufOff;
  trb->bph  = 0;
  trb->size = len & 0x00ffffffu;
  trb->ctrl = kTRB_HWO | kTRB_LST | kTRB_IOC | trbctl;
  dmaCleanInv(trb, sizeof(Dwc3Trb));
  epCmd(ep, kCMD_STARTTRANSFER, 0, gUsb.dmaBus + trbOff, 0);
}

void ep0ArmSetup() {
  gUsb.ep0State = Dwc3State::EP0_SETUP;
  dmaCleanInv(gUsb.dmaVirt + kOffSetup, 64);
  ep0StartTrb(0, kOffTrbSetup, kOffSetup, 8, kTRBCTL_CONTROL_SETUP);
}

void ep1ArmOut() {
  if (!gUsb.configured || gUsb.ep1OutBusy) return;
  dmaCleanInv(gUsb.dmaVirt + kOffEp1OutBuf, kEp1BufSize);
  auto *trb = reinterpret_cast<Dwc3Trb *>(gUsb.dmaVirt + kOffTrbEp1Out);
  trb->bpl  = gUsb.dmaBus + kOffEp1OutBuf;
  trb->bph  = 0;
  trb->size = kEp1BufSize;
  trb->ctrl = kTRB_HWO | kTRB_LST | kTRB_IOC | kTRB_ISP_IMI | kTRBCTL_NORMAL;
  dmaCleanInv(trb, sizeof(Dwc3Trb));
  uint32_t res = 0;
  if (epCmd(2, kCMD_STARTTRANSFER, 0, gUsb.dmaBus + kOffTrbEp1Out, 0, &res)) {
    gUsb.ep1OutRsc = static_cast<uint8_t>((res >> 16) & 0x7f);
    gUsb.ep1OutBusy = true;
  }
}

bool ep1SendIn(const void *data, uint32_t len) {
  if (!gUsb.configured || gUsb.ep1InBusy || len > kEp1BufSize) return false;
  if (len) memcpy(gUsb.dmaVirt + kOffEp1InBuf, data, len);
  dmaCleanInv(gUsb.dmaVirt + kOffEp1InBuf, len ? len : 64);
  auto *trb = reinterpret_cast<Dwc3Trb *>(gUsb.dmaVirt + kOffTrbEp1In);
  trb->bpl  = gUsb.dmaBus + kOffEp1InBuf;
  trb->bph  = 0;
  trb->size = len & 0x00ffffffu;
  trb->ctrl = kTRB_HWO | kTRB_LST | kTRB_IOC | kTRBCTL_NORMAL;
  dmaCleanInv(trb, sizeof(Dwc3Trb));
  uint32_t res = 0;
  if (epCmd(3, kCMD_STARTTRANSFER, 0, gUsb.dmaBus + kOffTrbEp1In, 0, &res)) {
    gUsb.ep1InRsc = static_cast<uint8_t>((res >> 16) & 0x7f);
    gUsb.ep1InBusy = true;
    return true;
  }
  return false;
}

void ep1Disable();

void ep1Enable() {
  if (gUsb.configured || gUsb.ep1OutBusy || gUsb.ep1InBusy) {
    ep1Disable();
  }
  epCmd(0, kCMD_STARTNEWCONFIG | (2u << 16), 0, 0, 0);
  epCmd(2, kCMD_SETEPCONFIG, (512u << 3) | (2u << 1), (2u << 25) | (1u << 8), 0);
  epCmd(2, kCMD_SETTRANSFRESOURCE, 1, 0, 0);
  epCmd(3, kCMD_SETEPCONFIG, (1u << 17) | (512u << 3) | (2u << 1), (3u << 25) | (1u << 8), 0);
  epCmd(3, kCMD_SETTRANSFRESOURCE, 1, 0, 0);

  wr32(gUsb.dwc3, kDALEPENA, 0x0000000fu);
  gUsb.configured = true;
  gUsb.ep1OutBusy = false;
  gUsb.ep1InBusy = false;
  gUsb.adbPendingPayload = 0;
  gUsb.adbSendPayloadNext = false;

  IOLockLock(gUsb.lock);
  gUsb.rxHead = 0;
  gUsb.rxTail = 0;
  gUsb.rxStalled = false;
  if (gUsb.userspaceOpen) {
    gUsb.sessionConfigured = true;
    gUsb.sessionDisconnected = false;
  }
  IOLockWakeup(gUsb.lock, &gUsb.txDone, false);
  IOLockUnlock(gUsb.lock);

  IOLog("FireflyUsb: CONFIGURED (userspace=%d)\n", gUsb.userspaceOpen ? 1 : 0);
  ep1ArmOut();
}

void ep1Disable() {
  if (gUsb.ep1OutBusy && gUsb.ep1OutRsc) {
    epCmd(2, kCMD_ENDTRANSFER | kCMD_HIPRI_FORCERM | (static_cast<uint32_t>(gUsb.ep1OutRsc) << 16), 0, 0, 0);
  }
  if (gUsb.ep1InBusy && gUsb.ep1InRsc) {
    epCmd(3, kCMD_ENDTRANSFER | kCMD_HIPRI_FORCERM | (static_cast<uint32_t>(gUsb.ep1InRsc) << 16), 0, 0, 0);
  }
  wr32(gUsb.dwc3, kDALEPENA, 0x00000003u);
  gUsb.configured = false;
  gUsb.ep1OutBusy = false;
  gUsb.ep1InBusy = false;
  gUsb.ep1OutRsc = 0;
  gUsb.ep1InRsc = 0;

  IOLockLock(gUsb.lock);
  if (gUsb.userspaceOpen && gUsb.sessionConfigured) {
    gUsb.sessionDisconnected = true;
  }
  if (gUsb.txPending) {
    gUsb.txPending = false;
    gUsb.txDone = true;
    gUsb.txErr = kErrIO;
  }
  IOLockWakeup(gUsb.lock, &gUsb.rxHead, false);
  IOLockWakeup(gUsb.lock, &gUsb.txDone, false);
  IOLockUnlock(gUsb.lock);
}

uint32_t buildStringDesc(uint8_t idx, uint8_t *dst) {
  if (idx == 0) {
    dst[0] = 4; dst[1] = 0x03; dst[2] = 0x09; dst[3] = 0x04;
    return 4;
  }
  if (idx >= sizeof(kStrings) / sizeof(kStrings[0]) || !kStrings[idx]) return 0;
  const char *s = kStrings[idx];
  uint32_t n = static_cast<uint32_t>(strlen(s));
  if (n > 60) n = 60;
  dst[0] = static_cast<uint8_t>(2 + n * 2);
  dst[1] = 0x03;
  for (uint32_t i = 0; i < n; ++i) {
    dst[2 + i * 2] = static_cast<uint8_t>(s[i]);
    dst[3 + i * 2] = 0;
  }
  return 2 + n * 2;
}

void handleSetup() {
  dmaCleanInv(gUsb.dmaVirt + kOffSetup, 64);
  UsbSetupPacket req;
  memcpy(&req, gUsb.dmaVirt + kOffSetup, sizeof(req));

  uint8_t *dataBuf = gUsb.dmaVirt + kOffEp0Data;
  uint32_t respLen = 0;
  bool stall = false;

  if ((req.bmRequestType & 0x60) == 0x00) {
    switch (req.bRequest) {
      case 0x00:
        dataBuf[0] = 0; dataBuf[1] = 0;
        respLen = 2;
        break;
      case 0x01:
        if ((req.bmRequestType & 0x1f) == 0x02 && req.wValue == 0) {
          uint32_t epAddr = req.wIndex & 0xff;
          if (epAddr == 0x01) epCmd(2, kCMD_CLEARSTALL, 0, 0, 0);
          else if (epAddr == 0x81) epCmd(3, kCMD_CLEARSTALL, 0, 0, 0);
        }
        break;
      case 0x03:
        break;
      case 0x05: {
        uint32_t addr = req.wValue & 0x7fu;
        uint32_t dcfg = rd32(gUsb.dwc3, kDCFG);
        dcfg = (dcfg & ~(0x7fu << 3)) | (addr << 3);
        wr32(gUsb.dwc3, kDCFG, dcfg);
        break;
      }
      case 0x06: {
        uint8_t descType = static_cast<uint8_t>(req.wValue >> 8);
        uint8_t descIdx  = static_cast<uint8_t>(req.wValue & 0xff);
        if (descType == 0x01) {
          memcpy(dataBuf, kDevDesc, sizeof(kDevDesc));
          respLen = sizeof(kDevDesc);
        } else if (descType == 0x02) {
          memcpy(dataBuf, kCfgDesc, sizeof(kCfgDesc));
          respLen = sizeof(kCfgDesc);
        } else if (descType == 0x03) {
          respLen = buildStringDesc(descIdx, dataBuf);
          if (respLen == 0) stall = true;
        } else if (descType == 0x06) {
          memcpy(dataBuf, kDevQualDesc, sizeof(kDevQualDesc));
          respLen = sizeof(kDevQualDesc);
        } else {
          stall = true;
        }
        break;
      }
      case 0x08:
        dataBuf[0] = gUsb.configured ? 1 : 0;
        respLen = 1;
        break;
      case 0x09: {
        uint8_t cfg = static_cast<uint8_t>(req.wValue & 0xff);
        if (cfg == 1) ep1Enable();
        else if (cfg == 0) ep1Disable();
        else stall = true;
        break;
      }
      default:
        stall = true;
        break;
    }
  } else {
    stall = true;
  }

  if (stall) {
    epCmd(0, kCMD_SETSTALL, 0, 0, 0);
    ep0ArmSetup();
    return;
  }

  if (req.wLength > 0 && (req.bmRequestType & 0x80)) {
    if (respLen > req.wLength) respLen = req.wLength;
    dmaCleanInv(dataBuf, respLen ? respLen : 64);
    gUsb.ep0State = Dwc3State::EP0_DATA_IN;
    ep0StartTrb(1, kOffTrbData, kOffEp0Data, respLen, kTRBCTL_CONTROL_DATA);
  } else if (req.wLength == 0) {
    gUsb.ep0State = Dwc3State::EP0_STATUS_2;
  } else {
    epCmd(0, kCMD_SETSTALL, 0, 0, 0);
    ep0ArmSetup();
  }
}

void sendAdbCnxnReply() {
  static const char kBanner[] =
      "device::ro.product.name=firefly-sequoia;ro.product.model=ROC-RK3588S-PC;ro.product.device=rk3588s;";
  const uint32_t len = static_cast<uint32_t>(sizeof(kBanner));
  uint32_t sum = 0;
  for (uint32_t i = 0; i < len; ++i) sum += static_cast<uint8_t>(kBanner[i]);

  AdbMessage hdr = {};
  hdr.command = kAdbCNXN;
  hdr.arg0 = 0x01000001u;
  hdr.arg1 = 0x4000u;
  hdr.data_length = len;
  hdr.data_check = sum;
  hdr.magic = kAdbCNXN ^ 0xffffffffu;

  memcpy(gUsb.adbTxPayload, kBanner, len);
  gUsb.adbTxPayloadLen = len;
  gUsb.adbSendPayloadNext = true;
  ep1SendIn(&hdr, sizeof(hdr));
}

void handleEp1OutComplete() {
  gUsb.ep1OutBusy = false;
  auto *trb = reinterpret_cast<Dwc3Trb *>(gUsb.dmaVirt + kOffTrbEp1Out);
  dmaCleanInv(trb, sizeof(Dwc3Trb));
  uint32_t rem = trb->size & 0x00ffffffu;
  uint32_t got = (rem <= kEp1BufSize) ? (kEp1BufSize - rem) : 0;
  uint8_t *buf = gUsb.dmaVirt + kOffEp1OutBuf;
  if (got) dmaCleanInv(buf, got);

  IOLockLock(gUsb.lock);
  bool us = gUsb.userspaceOpen;
  if (us) {
    for (uint32_t i = 0; i < got; ++i) {
      uint32_t next = (gUsb.rxHead + 1) & (kRxRingSize - 1);
      if (next == gUsb.rxTail) break;
      gUsb.rxRing[gUsb.rxHead] = buf[i];
      gUsb.rxHead = next;
    }
    bool canRearm = (rxFreeLocked() >= kEp1BufSize);
    gUsb.rxStalled = !canRearm;
    IOLockWakeup(gUsb.lock, &gUsb.rxHead, false);
    IOLockUnlock(gUsb.lock);
    if (canRearm) ep1ArmOut();
    return;
  }
  IOLockUnlock(gUsb.lock);

  // Early-boot fallback before adbd opens /dev/firefly_adb
  if (gUsb.adbPendingPayload > 0) {
    if (got >= gUsb.adbPendingPayload) gUsb.adbPendingPayload = 0;
    else gUsb.adbPendingPayload -= got;
    if (gUsb.adbPendingPayload == 0 && gUsb.adbPendingCmd == kAdbCNXN) {
      gUsb.adbPendingCmd = 0;
      sendAdbCnxnReply();
    }
  } else if (got == sizeof(AdbMessage)) {
    AdbMessage msg;
    memcpy(&msg, buf, sizeof(msg));
    if ((msg.command ^ 0xffffffffu) == msg.magic && msg.command == kAdbCNXN) {
      if (msg.data_length == 0) sendAdbCnxnReply();
      else { gUsb.adbPendingCmd = kAdbCNXN; gUsb.adbPendingPayload = msg.data_length; }
    }
  }
  ep1ArmOut();
}

void handleEp1InComplete() {
  gUsb.ep1InBusy = false;
  IOLockLock(gUsb.lock);
  if (gUsb.userspaceOpen && gUsb.txPending) {
    gUsb.txPending = false;
    gUsb.txDone = true;
    gUsb.txErr = 0;
    IOLockWakeup(gUsb.lock, &gUsb.txDone, false);
    IOLockUnlock(gUsb.lock);
    return;
  }
  IOLockUnlock(gUsb.lock);

  if (gUsb.adbSendPayloadNext) {
    gUsb.adbSendPayloadNext = false;
    ep1SendIn(gUsb.adbTxPayload, gUsb.adbTxPayloadLen);
  }
}

void processEvent(uint32_t ev) {
  if (ev & 1u) {
    uint32_t type = (ev >> 8) & 0xfu;
    if (type == 0) {
      ep1Disable();
    } else if (type == 1) {
      ep1Disable();
      uint32_t dcfg = rd32(gUsb.dwc3, kDCFG);
      wr32(gUsb.dwc3, kDCFG, dcfg & ~(0x7fu << 3));
    } else if (type == 2) {
      ep0Config(0, 64, 2);
      ep0Config(1, 64, 2);
    }
    return;
  }

  uint32_t ep     = (ev >> 1) & 0x1fu;
  uint32_t type   = (ev >> 6) & 0xfu;
  uint32_t status = (ev >> 12) & 0xfu;

  if (ep == 0 || ep == 1) {
    if (type == 1) {
      if (gUsb.ep0State == Dwc3State::EP0_SETUP && ep == 0) {
        handleSetup();
      } else if (gUsb.ep0State == Dwc3State::EP0_DATA_IN && ep == 1) {
        gUsb.ep0State = Dwc3State::EP0_STATUS_3_OUT;
      } else if (gUsb.ep0State == Dwc3State::EP0_STATUS_2 ||
                 gUsb.ep0State == Dwc3State::EP0_STATUS_3_OUT) {
        ep0ArmSetup();
      }
    } else if (type == 3 && status == 2) {
      if (gUsb.ep0State == Dwc3State::EP0_STATUS_2 && ep == 1) {
        ep0StartTrb(1, kOffTrbStatus, kOffEp0Data, 0, kTRBCTL_CONTROL_STAT2);
      } else if (gUsb.ep0State == Dwc3State::EP0_STATUS_3_OUT && ep == 0) {
        ep0StartTrb(0, kOffTrbStatus, kOffEp0Data, 0, kTRBCTL_CONTROL_STAT3);
      }
    }
  } else if (ep == 2 && type == 1) {
    handleEp1OutComplete();
  } else if (ep == 3 && type == 1) {
    handleEp1InComplete();
  }
}

void doSoftReconnect() {
  IOLog("FireflyUsb: soft-reconnect for userspace adbd (full CSFTRST)\n");
  wr32(gUsb.dwc3, kDCTL, rd32(gUsb.dwc3, kDCTL) & ~(1u << 31));
  ep1Disable();

  IOLockLock(gUsb.lock);
  gUsb.rxHead = 0;
  gUsb.rxTail = 0;
  gUsb.rxStalled = false;
  gUsb.sessionConfigured = false;
  gUsb.sessionDisconnected = false;
  IOLockUnlock(gUsb.lock);

  IOSleep(150);

  // Full DWC3 Device Soft Reset so hardware event write pointer resets to 0
  wr32(gUsb.dwc3, kDCTL, (1u << 30));
  for (int i = 0; i < 200; ++i) {
    if ((rd32(gUsb.dwc3, kDCTL) & (1u << 30)) == 0) break;
    IOSleep(1);
  }

  wr32(gUsb.dwc3, kGSBUSCFG0, 0x00000001u);
  wr32(gUsb.dwc3, kGSBUSCFG1, 0x00000300u);
  uint32_t gctl = rd32(gUsb.dwc3, kGCTL);
  wr32(gUsb.dwc3, kGCTL, (gctl & ~(3u << 12)) | (2u << 12));

  uint32_t u2cfg = rd32(gUsb.dwc3, kGUSB2PHYCFG0);
  wr32(gUsb.dwc3, kGUSB2PHYCFG0, (u2cfg & ~((1u << 6) | (0xfu << 10))) | (1u << 3) | (5u << 10));

  uint32_t u3ctl = rd32(gUsb.dwc3, kGUSB3PIPECTL0);
  wr32(gUsb.dwc3, kGUSB3PIPECTL0, u3ctl & ~(1u << 17));

  bzero(gUsb.dmaVirt + kOffEvBuf, kEvBufSize);
  dmaCleanInv(gUsb.dmaVirt + kOffEvBuf, kEvBufSize);
  wr32(gUsb.dwc3, kGEVNTADRLO0, gUsb.dmaBus + kOffEvBuf);
  wr32(gUsb.dwc3, kGEVNTADRHI0, 0);
  wr32(gUsb.dwc3, kGEVNTSIZ0, kEvBufSize | (1u << 31));
  uint32_t stale = rd32(gUsb.dwc3, kGEVNTCOUNT0) & 0xffffu;
  if (stale) wr32(gUsb.dwc3, kGEVNTCOUNT0, stale);
  gUsb.evPos = 0;

  uint32_t dcfg = rd32(gUsb.dwc3, kDCFG);
  dcfg = (dcfg & ~((7u << 0) | (0x7fu << 3) | (0x1fu << 17))) | (4u << 17);
  wr32(gUsb.dwc3, kDCFG, dcfg);
  wr32(gUsb.dwc3, kDEVTEN, 0x00000017u);

  epCmd(0, kCMD_STARTNEWCONFIG, 0, 0, 0);
  ep0Config(0, 64, 0);
  ep0Config(1, 64, 0);
  epCmd(0, kCMD_SETTRANSFRESOURCE, 1, 0, 0);
  epCmd(1, kCMD_SETTRANSFRESOURCE, 1, 0, 0);
  wr32(gUsb.dwc3, kDALEPENA, 0x00000003u);
  ep0ArmSetup();

  wr32(gUsb.dwc3, kDCTL, rd32(gUsb.dwc3, kDCTL) | (1u << 31));
  IOLog("FireflyUsb: soft-reconnect done, RUN_STOP re-armed\n");
}

// BSD /dev/firefly_adb cdevsw callbacks
int adbDevOpen(dev_t, int, int, struct proc *) {
  if (!gUsb.lock) return kErrIO;
  IOLockLock(gUsb.lock);
  if (gUsb.userspaceOpen) {
    IOLockUnlock(gUsb.lock);
    return kErrBusy;
  }
  gUsb.userspaceOpen = true;
  gUsb.wantReconnect = true;
  gUsb.sessionConfigured = false;
  gUsb.sessionDisconnected = false;
  gUsb.rxHead = 0;
  gUsb.rxTail = 0;
  gUsb.rxStalled = false;
  gUsb.txWriting = false;
  gUsb.txPending = false;
  gUsb.txDone = true;
  gUsb.txErr = 0;
  IOLockUnlock(gUsb.lock);
  return 0;
}

int adbDevClose(dev_t, int, int, struct proc *) {
  if (!gUsb.lock) return 0;
  IOLockLock(gUsb.lock);
  gUsb.userspaceOpen = false;
  gUsb.txWriting = false;
  gUsb.txPending = false;
  gUsb.txDone = true;
  IOLockWakeup(gUsb.lock, &gUsb.rxHead, false);
  IOLockWakeup(gUsb.lock, &gUsb.txDone, false);
  IOLockUnlock(gUsb.lock);
  return 0;
}

int adbDevRead(dev_t, struct uio *uio, int) {
  if (!gUsb.lock) return kErrIO;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;

  IOLockLock(gUsb.lock);
  while (rxUsedLocked() == 0) {
    if (!gUsb.userspaceOpen || gUsb.sessionDisconnected) {
      IOLockUnlock(gUsb.lock);
      return 0; // EOF -> adbd reopens
    }
    int w = IOLockSleep(gUsb.lock, &gUsb.rxHead, THREAD_INTERRUPTIBLE);
    if (w == THREAD_INTERRUPTED) {
      IOLockUnlock(gUsb.lock);
      return kErrIntr;
    }
  }

  uint32_t avail = rxUsedLocked();
  uint32_t want = (static_cast<uint64_t>(resid) < avail) ? static_cast<uint32_t>(resid) : avail;
  if (want > kEp1BufSize) want = kEp1BufSize;

  uint8_t tmp[256];
  uint32_t copied = 0;
  while (copied < want) {
    uint32_t chunk = want - copied;
    if (chunk > sizeof(tmp)) chunk = sizeof(tmp);
    uint32_t first = kRxRingSize - gUsb.rxTail;
    if (first > chunk) first = chunk;
    memcpy(tmp, gUsb.rxRing + gUsb.rxTail, first);
    if (chunk > first) {
      memcpy(tmp + first, gUsb.rxRing, chunk - first);
    }
    gUsb.rxTail = (gUsb.rxTail + chunk) & (kRxRingSize - 1);
    IOLockUnlock(gUsb.lock);

    int err = uiomove(reinterpret_cast<const char *>(tmp), static_cast<int>(chunk), uio);
    if (err) return err;
    copied += chunk;

    IOLockLock(gUsb.lock);
  }
  IOLockUnlock(gUsb.lock);
  return 0;
}

int adbDevWrite(dev_t, struct uio *uio, int) {
  if (!gUsb.lock) return kErrIO;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > static_cast<user_ssize_t>(kEp1BufSize)) return kErrInval;

  uint32_t len = static_cast<uint32_t>(resid);

  IOLockLock(gUsb.lock);
  while ((gUsb.txWriting || gUsb.txPending) && gUsb.userspaceOpen && !gUsb.sessionDisconnected) {
    int w = IOLockSleep(gUsb.lock, &gUsb.txDone, THREAD_INTERRUPTIBLE);
    if (w == THREAD_INTERRUPTED) {
      IOLockUnlock(gUsb.lock);
      return kErrIntr;
    }
  }
  if (!gUsb.userspaceOpen || gUsb.sessionDisconnected || !gUsb.configured) {
    IOLockUnlock(gUsb.lock);
    return kErrIO;
  }
  gUsb.txWriting = true;
  IOLockUnlock(gUsb.lock);

  int err = uiomove(reinterpret_cast<const char *>(gUsb.txBuf), static_cast<int>(len), uio);

  IOLockLock(gUsb.lock);
  if (err || !gUsb.userspaceOpen || gUsb.sessionDisconnected || !gUsb.configured) {
    gUsb.txWriting = false;
    IOLockWakeup(gUsb.lock, &gUsb.txDone, false);
    IOLockUnlock(gUsb.lock);
    return err ? err : kErrIO;
  }

  gUsb.txLen = len;
  gUsb.txPending = true;
  gUsb.txDone = false;
  gUsb.txErr = 0;

  uint64_t txDeadline = 0;
  clock_interval_to_deadline(5000, kMillisecondScale, &txDeadline);
  while (!gUsb.txDone && gUsb.userspaceOpen && !gUsb.sessionDisconnected) {
    int w = IOLockSleepDeadline(gUsb.lock, &gUsb.txDone, txDeadline, THREAD_INTERRUPTIBLE);
    if (w == THREAD_TIMED_OUT) {
      // Host stopped draining EP1 IN (e.g. adb pull timeout / flaky cable): abort EP1 IN & trigger clean reconnect.
      gUsb.txPending = false;
      gUsb.txDone = true;
      gUsb.txErr = kErrIO;
      gUsb.sessionDisconnected = true;
      gUsb.wantAbortEp1In = true;
      gUsb.wantReconnect = true;
      gUsb.txWriting = false;
      IOLockWakeup(gUsb.lock, &gUsb.rxHead, false);
      IOLockWakeup(gUsb.lock, &gUsb.txDone, false);
      IOLockUnlock(gUsb.lock);
      return kErrIO;
    }
    if (w == THREAD_INTERRUPTED) {
      gUsb.txWriting = false;
      IOLockWakeup(gUsb.lock, &gUsb.txDone, false);
      IOLockUnlock(gUsb.lock);
      return kErrIntr;
    }
  }
  int txErr = gUsb.txErr;
  gUsb.txWriting = false;
  IOLockWakeup(gUsb.lock, &gUsb.txDone, false);
  IOLockUnlock(gUsb.lock);
  return txErr;
}

static const struct cdevsw gAdbCdevsw = {
  adbDevOpen,
  adbDevClose,
  adbDevRead,
  adbDevWrite,
  reinterpret_cast<ioctl_fcn_t *>(enodev),
  reinterpret_cast<stop_fcn_t *>(nulldev),
  reinterpret_cast<reset_fcn_t *>(nulldev),
  nullptr,
  reinterpret_cast<select_fcn_t *>(enodev),
  reinterpret_cast<mmap_fcn_t *>(enodev),
  reinterpret_cast<strategy_fcn_t *>(enodev),
  nullptr,
  nullptr,
  0
};

void usbPollThread(void *, wait_result_t) {
  IOLog("FireflyUsb: initializing RK3588S Type-C DWC3 Device (ADB + /dev/firefly_adb)\n");

  gUsb.lock   = IOLockAlloc();
  gUsb.gpio1  = reinterpret_cast<volatile uint32_t *>(ml_io_map(kGpio1Phys, 0x1000));
  gUsb.u2phy0 = reinterpret_cast<volatile uint32_t *>(ml_io_map(kU2Phy0GrfPhys, 0x1000));
  gUsb.usbgrf = reinterpret_cast<volatile uint32_t *>(ml_io_map(kUsbGrfPhys, 0x1000));
  gUsb.dwc3   = reinterpret_cast<volatile uint32_t *>(ml_io_map(kDwc3Phys, 0x10000));
  if (!gUsb.lock || !gUsb.gpio1 || !gUsb.u2phy0 || !gUsb.usbgrf || !gUsb.dwc3) {
    IOLog("FireflyUsb: init map/lock failed\n");
    return;
  }

  gUsb.dmaMem = IOBufferMemoryDescriptor::inTaskWithPhysicalMask(
      kernel_task,
      static_cast<IOOptionBits>(kIODirectionInOut) | static_cast<IOOptionBits>(kIOMemoryMapperNone) | kIOMemoryPhysicallyContiguous,
      kDmaSize, 0x00000000ffff0000ULL);
  if (gUsb.dmaMem && gUsb.dmaMem->prepare() == kIOReturnSuccess) {
    IOByteCount len = 0;
    uint64_t bus = gUsb.dmaMem->getPhysicalSegment(0, &len, kIOMemoryMapperNone);
    gUsb.dmaVirt = static_cast<uint8_t *>(gUsb.dmaMem->getBytesNoCopy());
    if (!gUsb.dmaVirt || !bus || len < kDmaSize || bus + kDmaSize > 0x100000000ULL) {
      IOLog("FireflyUsb: DMA segment invalid\n");
      return;
    }
    gUsb.dmaBus = static_cast<uint32_t>(bus);
  } else {
    constexpr uint64_t kLowStaticUsbPhys = 0x30100000ULL;
    vm_offset_t mapped = ml_io_map_wcomb(static_cast<vm_offset_t>(kLowStaticUsbPhys), kDmaSize);
    if (!mapped) {
      IOLog("FireflyUsb: DMA alloc failed (and static low-4G map failed)\n");
      return;
    }
    gUsb.dmaVirt = reinterpret_cast<uint8_t *>(mapped);
    gUsb.dmaBus = static_cast<uint32_t>(kLowStaticUsbPhys);
    IOLog("FireflyUsb: using static low-4G wcomb DMA @ 0x%llx (%u B)\n", (unsigned long long)kLowStaticUsbPhys, kDmaSize);
  }
  bzero(gUsb.dmaVirt, kDmaSize);
  dmaCleanInv(gUsb.dmaVirt, kDmaSize);

  // 1. Disable Type-C 5V VBUS output (GPIO1_PB1)
  wr32(gUsb.gpio1, 0x000, (0x0200u << 16) | 0x0000u);
  wr32(gUsb.gpio1, 0x008, (0x0200u << 16) | 0x0200u);

  // 2. USB2-only Device B-Valid
  wr32(gUsb.usbgrf, 0x01c, 0xffff0188u);
  wr32(gUsb.u2phy0, 0x000, 0xffff7066u);
  wr32(gUsb.u2phy0, 0x008, 0x00030003u);
  wr32(gUsb.u2phy0, 0x010, 0x000c000cu);
  IOSleep(20);

  // 3. Soft-reset DWC3 Device
  wr32(gUsb.dwc3, kDCTL, rd32(gUsb.dwc3, kDCTL) & ~(1u << 31));
  wr32(gUsb.dwc3, kDCTL, (1u << 30));
  for (int i = 0; i < 200; ++i) {
    if ((rd32(gUsb.dwc3, kDCTL) & (1u << 30)) == 0) break;
    IOSleep(1);
  }

  wr32(gUsb.dwc3, kGSBUSCFG0, 0x00000001u);
  wr32(gUsb.dwc3, kGSBUSCFG1, 0x00000300u);
  uint32_t gctl = rd32(gUsb.dwc3, kGCTL);
  gctl = (gctl & ~(3u << 12)) | (2u << 12);
  wr32(gUsb.dwc3, kGCTL, gctl);

  uint32_t u2cfg = rd32(gUsb.dwc3, kGUSB2PHYCFG0);
  u2cfg = (u2cfg & ~((1u << 6) | (0xfu << 10))) | (1u << 3) | (5u << 10);
  wr32(gUsb.dwc3, kGUSB2PHYCFG0, u2cfg);

  uint32_t u3ctl = rd32(gUsb.dwc3, kGUSB3PIPECTL0);
  wr32(gUsb.dwc3, kGUSB3PIPECTL0, u3ctl & ~(1u << 17));

  wr32(gUsb.dwc3, kGEVNTADRLO0, gUsb.dmaBus + kOffEvBuf);
  wr32(gUsb.dwc3, kGEVNTADRHI0, 0);
  wr32(gUsb.dwc3, kGEVNTSIZ0, kEvBufSize | (1u << 31));
  uint32_t stale = rd32(gUsb.dwc3, kGEVNTCOUNT0) & 0xffffu;
  if (stale) wr32(gUsb.dwc3, kGEVNTCOUNT0, stale);
  gUsb.evPos = 0;

  uint32_t dcfg = rd32(gUsb.dwc3, kDCFG);
  dcfg = (dcfg & ~((7u << 0) | (0x7fu << 3) | (0x1fu << 17))) | (4u << 17);
  wr32(gUsb.dwc3, kDCFG, dcfg);
  wr32(gUsb.dwc3, kDEVTEN, 0x00000017u);

  epCmd(0, kCMD_STARTNEWCONFIG, 0, 0, 0);
  ep0Config(0, 64, 0);
  ep0Config(1, 64, 0);
  epCmd(0, kCMD_SETTRANSFRESOURCE, 1, 0, 0);
  epCmd(1, kCMD_SETTRANSFRESOURCE, 1, 0, 0);
  wr32(gUsb.dwc3, kDALEPENA, 0x00000003u);
  ep0ArmSetup();

  wr32(gUsb.dwc3, kDCTL, rd32(gUsb.dwc3, kDCTL) | (1u << 31));
  IOLog("FireflyUsb: RUN_STOP set! GSNPSID=0x%08x dma=0x%08x\n", rd32(gUsb.dwc3, kGSNPSID), gUsb.dmaBus);

  uint32_t idleSpins = 0;
  while (true) {
    ++gUsb.pollHeartbeat;
    // 1. Check reconnect / abort request from open("/dev/firefly_adb") or TX timeout
    bool reconnect = false;
    bool abortIn = false;
    bool needRearmRx = false;
    bool kickTx = false;
    uint32_t txLen = 0;

    IOLockLock(gUsb.lock);
    if (gUsb.wantAbortEp1In) {
      gUsb.wantAbortEp1In = false;
      abortIn = true;
    }
    if (gUsb.wantReconnect) {
      gUsb.wantReconnect = false;
      reconnect = true;
    } else if (gUsb.configured) {
      if (gUsb.rxStalled && rxFreeLocked() >= kEp1BufSize) {
        gUsb.rxStalled = false;
        needRearmRx = true;
      }
      if (gUsb.txPending && !gUsb.ep1InBusy) {
        kickTx = true;
        txLen = gUsb.txLen;
      }
    }
    IOLockUnlock(gUsb.lock);

    if (abortIn && gUsb.ep1InBusy && gUsb.ep1InRsc) {
      epCmd(3, kCMD_ENDTRANSFER | kCMD_HIPRI_FORCERM | (static_cast<uint32_t>(gUsb.ep1InRsc) << 16), 0, 0, 0);
      gUsb.ep1InBusy = false;
      gUsb.ep1InRsc = 0;
    }
    if (reconnect) {
      doSoftReconnect();
      idleSpins = 0;
      continue;
    }
    if (needRearmRx) {
      ep1ArmOut();
      idleSpins = 0;
    }
    if (kickTx) {
      if (!ep1SendIn(gUsb.txBuf, txLen)) {
        IOLockLock(gUsb.lock);
        if (gUsb.txPending) {
          gUsb.txPending = false;
          gUsb.txDone = true;
          gUsb.txErr = kErrIO;
          IOLockWakeup(gUsb.lock, &gUsb.txDone, false);
        }
        IOLockUnlock(gUsb.lock);
      }
      idleSpins = 0;
    }

    uint32_t cnt = rd32(gUsb.dwc3, kGEVNTCOUNT0) & 0xfffcu;
    if (cnt > 0) {
      uint32_t processed = 0;
      while (processed < cnt) {
        uint32_t *slot = reinterpret_cast<uint32_t *>(gUsb.dmaVirt + kOffEvBuf + gUsb.evPos);
        dmaCleanInv(slot, 4);
        uint32_t ev = *slot;
        gUsb.evPos = (gUsb.evPos + 4) % kEvBufSize;
        processed += 4;
        processEvent(ev);
      }
      wr32(gUsb.dwc3, kGEVNTCOUNT0, processed);
      idleSpins = 0;
    } else {
      if (gUsb.ep1InBusy || idleSpins < 20) {
        IODelay(25);
        ++idleSpins;
      } else if (idleSpins < 100) {
        IOSleep(1);
        ++idleSpins;
      } else {
        IOSleep(4);
      }
    }
  }
}

} // namespace

extern "C" void firefly_usb_adb_start(void) {
  if (gUsbStarted) return;
  uint32_t enable = 1;
  PE_parse_boot_argn("firefly-adb", &enable, sizeof(enable));
  if (!enable) return;
  gUsbStarted = true;
  thread_t th = nullptr;
  if (kernel_thread_start(usbPollThread, nullptr, &th) == KERN_SUCCESS && th) {
    thread_deallocate(th);
  }
}

extern "C" void firefly_usb_adb_register_dev(void) {
  if (gUsb.devRegistered) return;
  int major = cdevsw_add(-1, &gAdbCdevsw);
  if (major < 0) {
    IOLog("FireflyUsb: cdevsw_add failed (%d)\n", major);
    return;
  }
  dev_t dev = (major << 24) | 0;
  void *node = devfs_make_node(dev, 0 /* DEVFS_CHAR */, 0 /* UID_ROOT */, 0 /* GID_WHEEL */, 0660, "firefly_adb");
  gUsb.devMajor = major;
  gUsb.devRegistered = (node != nullptr);
  IOLog("FireflyUsb: registered /dev/firefly_adb (major=%d node=%p)\n", major, node);
}

extern "C" bool firefly_usb_adb_is_alive(void) {
  if (!gUsbStarted || !gUsb.lock) return false;
  static uint64_t lastBeat = 0;
  uint64_t beat = gUsb.pollHeartbeat;
  bool progressing = (beat != lastBeat);
  lastBeat = beat;
  IOLockLock(gUsb.lock);
  bool alive = gUsb.userspaceOpen && gUsb.configured && !gUsb.sessionDisconnected;
  IOLockUnlock(gUsb.lock);
  return alive && progressing;
}

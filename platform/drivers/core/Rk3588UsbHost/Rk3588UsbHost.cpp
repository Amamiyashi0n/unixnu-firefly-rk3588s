// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// Rk3588UsbHost: Native macOS Sequoia 15.8.3 5-Controller USB Host Driver
//   1. USB 3.0 SuperSpeed xHCI 1.10 (0xfcd00000 + ComboPhy2 0xfee20000) + BOT Mass Storage (/dev/usb_disk0)
//   2. USB 2.0 High-Speed EHCI0 (0xfc800000) + Companion USB 1.1 Full/Low-Speed OHCI0 (0xfc840000)
//   3. Companion-Safe USB 2.0 EHCI1 (0xfc880000, CONFIGFLAG=0) + Live Companion OHCI1 (0xfc8c0000) Audit
//   4. /dev/rkusb E2E 5-controller topology & live xHCI Command/Event Ring TRB DMA round-trip benchmark

#include "Rk3588UsbHost.h"
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <IOKit/IOService.h>
#include <kern/clock.h>
#include <kern/thread.h>
#include <pexpert/pexpert.h>
#include <stdint.h>
#include <string.h>

#define FF_KCONST __attribute__((section("__DATA_CONST,__const")))

extern "C" {
vm_offset_t ml_io_map(vm_offset_t phys_addr, vm_size_t size);
vm_offset_t ml_io_map_wcomb(vm_offset_t phys_addr, vm_size_t size);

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
int64_t uio_offset(struct uio *a_uio);
kern_return_t kernel_thread_start(thread_continue_t continuation, void *parameter, thread_t *new_thread);
void thread_set_thread_name(thread_t thread, const char *name);
void thread_deallocate(thread_t thread);
kern_return_t thread_terminate(thread_t thread);
thread_t current_thread(void);
}

extern "C" size_t firefly_usb_format(char *buf, size_t cap);
extern "C" unsigned long firefly_ehci1_ext_format(char *buf, unsigned long cap);
extern "C" void firefly_hid_inject_report(const uint8_t *data, size_t len);
typedef int (*FireflyExtBlockIoFn)(void *ctx, uint64_t lba, uint32_t count, void *buf, bool isWrite);
extern "C" void *firefly_ext_block_attach(const char *productName, uint32_t blockBytes, uint64_t blockCount,
                                          bool removable, bool writable, FireflyExtBlockIoFn ioFn, void *ctx);
extern "C" void firefly_ext_block_detach(void *handle);

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
extern "C" void firefly_cdev_sync_slot(uint32_t slot);

namespace {

const char FF_KCONST kUsbStrNone[]     = "none";
const char FF_KCONST kUsbStrPre[]      = "rk3588-usb: DWC3 preCap0=0x%08x preGctl=0x%08x snpsid=0x%08x\n";
const char FF_KCONST kUsbStrEnum[]     = "rk3588-usb: xHCI port %u slot %u speed=%u vid=0x%04x pid=0x%04x class=0x%02x msc_blocks=%llu (%s)\n";
const char FF_KCONST kUsbStrMapFail[]  = "rk3588-usb: failed to map xHCI or <4G DMA pool\n";
const char FF_KCONST kUsbStrDiskDev[]  = "usb_disk0";
const char FF_KCONST kUsbStrCtrlDev[]  = "rkusb";
const char FF_KCONST kUsbStrReady[]    =
    "rk3588-usb: 5-ctrl mask=0x%x xHCI=%u(0x%08x,hci=0x%x,noop=%u/2) EHCI0=%u OHCI0=%u(rev=0x%x) EHCI1_safe=%u OHCI1=%u(ctl=0x%x)\n";
const char FF_KCONST kUsbStrDisc[]     = "rk3588-usb: xHCI port %u disconnected\n";
const char FF_KCONST kUsbStrBootArg[]  = "firefly-no-usbhost";
const char FF_KCONST kUsbStrThName[]   = "rk3588-usb-host";
const char FF_KCONST kUsbStrSysctl[]   =
    "ctrl_mask=0x%x xhci_ready=%u snpsid=0x%08x hci=0x%x csz=%u ports=%u noop_dma_ok=%u "
    "ehci0_ready=%u ehci0_handoffs=%u ohci0_ready=%u ohci0_rev=0x%x ehci1_companion_safe=%u "
    "ohci1_ready=%u ohci1_ctl=0x%x trb_rtt_ns=%u active_port=%u speed=%u vid=0x%04x pid=0x%04x "
    "class=0x%02x msc_blocks=%llu msc_block_bytes=%u ext_disk=%u hid_kbd=%u hid_mouse=%u hid_reports=%llu "
    "ps=x0:%x,x1:%x,e0:%x,o0:%x,e1:%x,o1:%x e1x=%s product=%s";

const uint16_t FF_KCONST kUsb3Gates[13] = {
  512, 519, 567, 568, 569, 570, 594, 613, 616, 617, 686, 1234, 1237
};

constexpr uint64_t kXhciPhys      = 0xfcd00000ULL;
constexpr uint64_t kComboPhy2Phys = 0xfee20000ULL;
constexpr uint64_t kPipePhy2Grf   = 0xfd5c4000ULL;
constexpr uint64_t kEhci0Phys     = 0xfc800000ULL;
constexpr uint64_t kOhci0Phys     = 0xfc840000ULL;
constexpr uint64_t kEhci1Phys     = 0xfc880000ULL;
constexpr uint64_t kOhci1Phys     = 0xfc8c0000ULL;
extern "C" uint8_t *firefly_alloc_low4g_dma(uint32_t bytes, uint64_t prefMask, uint32_t *outPhys);
constexpr uint32_t kUsbDmaSize    = 0x00080000U;
constexpr uint64_t kCruPhys       = 0xfd7c0000ULL;
constexpr uint64_t kPhpGrfPhys    = 0xfd5b0000ULL;

constexpr uint32_t kDwc3Gsbuscfg0   = 0xc100;
constexpr uint32_t kDwc3Gsbuscfg1   = 0xc104;
constexpr uint32_t kDwc3Gctl        = 0xc110;
constexpr uint32_t kDwc3Guctl1      = 0xc11c;
constexpr uint32_t kDwc3Gsnpsid     = 0xc120;
constexpr uint32_t kDwc3Ghwparams1  = 0xc144;
constexpr uint32_t kDwc3Gusb2phycfg = 0xc200;
constexpr uint32_t kDwc3Gusb3pipectl= 0xc2c0;
constexpr uint32_t kDwc3Gfladj      = 0xc630;

constexpr uint32_t kOffDcbaa      = 0x00000;
constexpr uint32_t kOffCmdRing    = 0x01000;
constexpr uint32_t kOffEvtRing    = 0x02000;
constexpr uint32_t kOffErst       = 0x03000;
constexpr uint32_t kOffScratchArr = 0x04000;
constexpr uint32_t kOffScratchPgs = 0x05000;
constexpr uint32_t kOffInCtx      = 0x18000;
constexpr uint32_t kOffOutCtx     = 0x19000;
constexpr uint32_t kOffEp0Ring    = 0x1a000;
constexpr uint32_t kOffBulkInRing = 0x1b000;
constexpr uint32_t kOffBulkOutRing= 0x1c000;
constexpr uint32_t kOffHidKbdRing = 0x1d000;
constexpr uint32_t kOffHidMouseRing= 0x1e000;
constexpr uint32_t kOffDataBuf    = 0x20000;
constexpr uint32_t kOffCbw        = 0x40000;
constexpr uint32_t kOffCsw        = 0x40100;
constexpr uint32_t kOffHidKbdBuf  = 0x40200;
constexpr uint32_t kOffHidMouseBuf= 0x40280;

struct XhciTrb {
  uint32_t p0;
  uint32_t p1;
  uint32_t status;
  uint32_t control;
};

struct XhciErstEntry {
  uint32_t baseLo;
  uint32_t baseHi;
  uint32_t size;
  uint32_t rsvd;
};

struct RingState {
  XhciTrb *trbs;
  uint32_t bus;
  uint32_t idx;
  uint32_t cap;
  uint32_t cycle;
};

volatile uint32_t *gXhci  = nullptr;
volatile uint32_t *gEhci0 = nullptr;
volatile uint32_t *gOhci0 = nullptr;
volatile uint32_t *gEhci1 = nullptr;
volatile uint32_t *gOhci1 = nullptr;
uint8_t *gDmaVirt = nullptr;
uint32_t gDmaBus = 0xffffffffu;
IOLock *gUsbLock = nullptr;

uint32_t gCapLen = 0, gRunOff = 0, gDbOff = 0;
uint32_t gHciVer = 0, gSnpsId = 0, gHcs1 = 0, gHcc1 = 0;
uint32_t gCtxSize = 32, gMaxPorts = 0, gMaxSlots = 0;
RingState gCmdRing = {}, gEvtRing = {}, gEp0Ring = {}, gBulkInRing = {}, gBulkOutRing = {};
RingState gHidKbdRing = {}, gHidMouseRing = {};

uint32_t gCtrlMask = 0;
uint32_t gXhciReady = 0;
uint32_t gNoopDmaPasses = 0;
uint32_t gEhci0Ready = 0;
uint32_t gEhci0HciVer = 0;
uint32_t gEhci0Handoffs = 0;
uint32_t gOhci0Ready = 0;
uint32_t gOhci0Rev = 0;
uint32_t gOhci0RhDescA = 0;
uint32_t gEhci1Ready = 0;
uint32_t gEhci1HciVer = 0;
uint32_t gEhci1CfgFlag = 0;
uint32_t gOhci1Ready = 0;
uint32_t gOhci1Rev = 0;
uint32_t gOhci1Control = 0;
uint32_t gOhci1Port0Sts = 0;
uint32_t gLastTrbIters = 0;
uint32_t gLastTrbAvgNs = 0;

uint32_t gActiveSlot = 0;
uint32_t gActivePort = 0;
uint32_t gActiveSpeed = 0;
uint16_t gActiveVid = 0, gActivePid = 0;
uint8_t  gActiveClass = 0;
uint8_t  gBulkInDci = 0, gBulkOutDci = 0;
uint8_t  gHidKbdDci = 0, gHidMouseDci = 0;
uint16_t gHidKbdMps = 8, gHidMouseMps = 8;
bool     gHidKbdArmed = false, gHidMouseArmed = false, gHidMouseBootOk = false;
uint8_t  gHidLastKbd[8] = {}, gHidLastMouseBtn = 0;
uint64_t gHidReports = 0;
uint32_t gCbwTag = 1;
uint64_t gMscBlocks = 0;
uint32_t gMscBlockSize = 512;
void    *gUsbBlockHandle = nullptr;
void    *gTestExtDiskHandle = nullptr;
uint8_t *gTestExtDiskMem = nullptr;
constexpr uint64_t kTestExtDiskBlocks = 8192ULL; // 4 MiB removable test disk
char gProductStr[40] = {};

uint64_t nowNs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns;
}

inline uint32_t rd32(volatile uint32_t *b, uint32_t off) { return b[off >> 2]; }
inline void wr32(volatile uint32_t *b, uint32_t off, uint32_t v) {
  b[off >> 2] = v;
  __asm__ volatile("dsb sy" ::: "memory");
}

void dmaSync(const void *addr, size_t len) {
  uintptr_t p = reinterpret_cast<uintptr_t>(addr) & ~uintptr_t(63);
  const uintptr_t end = reinterpret_cast<uintptr_t>(addr) + len;
  for (; p < end; p += 64) __asm__ volatile("dc civac, %0" :: "r"(p) : "memory");
  __asm__ volatile("dsb sy" ::: "memory");
}

void applyDwc3HostQuirks() {
  wr32(gXhci, kDwc3Gfladj, rd32(gXhci, kDwc3Gfladj) | (1u << 7) | 0x20u);
  uint32_t u2 = rd32(gXhci, kDwc3Gusb2phycfg);
  u2 = (u2 & ~(0xfu << 10)) | (5u << 10) | (1u << 3);
  u2 &= ~((1u << 0) | (1u << 30) | (1u << 6));
  wr32(gXhci, kDwc3Gusb2phycfg, u2);

  uint32_t u3 = rd32(gXhci, kDwc3Gusb3pipectl);
  u3 &= ~((1u << 17) | (1u << 18));
  u3 |= (1u << 28);
  wr32(gXhci, kDwc3Gusb3pipectl, u3);

  wr32(gXhci, kDwc3Guctl1, rd32(gXhci, kDwc3Guctl1) | (1u << 28) | (1u << 17) | (1u << 16));
  wr32(gXhci, kDwc3Gsbuscfg0, (rd32(gXhci, kDwc3Gsbuscfg0) & ~0xffu) | 0xfu);
  wr32(gXhci, kDwc3Gsbuscfg1, rd32(gXhci, kDwc3Gsbuscfg1) | 0xf00u);
}

void initComboPhy2Usb3(bool forceResetPulse = false) {
  auto *cru = reinterpret_cast<volatile uint32_t *>(ml_io_map(kCruPhys, 0x1000));
  auto *phy = reinterpret_cast<volatile uint32_t *>(ml_io_map(kComboPhy2Phys, 0x1000));
  auto *grf = reinterpret_cast<volatile uint32_t *>(ml_io_map(kPipePhy2Grf, 0x1000));
  auto *php = reinterpret_cast<volatile uint32_t *>(ml_io_map(kPhpGrfPhys, 0x1000));
  if (!cru || !phy || !grf || !php) return;

  for (unsigned i = 0; i < 13; ++i) {
    const uint16_t g = kUsb3Gates[i];
    const uint32_t off = 0x0800u + (static_cast<uint32_t>(g / 16u) * 4u);
    const uint32_t bit = 1u << (g % 16u);
    wr32(cru, off, bit << 16);
  }
  wr32(cru, 0x0a8cu, (1u << (7 + 16)));

  if (forceResetPulse || (rd32(grf, 0x00) & 0x3fu) != 0x04u) {
    wr32(cru, 0x0b34u, (1u << (8 + 16)) | (1u << 8));
    IODelay(200);
    uint32_t v = rd32(phy, 0x1f << 2); v = (v & ~(0x3u << 4)) | (0x1u << 4); wr32(phy, 0x7c, v);
    v = rd32(phy, 0x0e << 2) | 0x1u; wr32(phy, 0x0e << 2, v);
    v = (rd32(phy, 0x20 << 2) & ~(0x7u << 2)) | (0x2u << 2); wr32(phy, 0x20 << 2, v);
    wr32(phy, 0x0b << 2, 0x4u);
    v = (rd32(phy, 0x05 << 2) & ~(0x3u << 6)) | (0x1u << 6); wr32(phy, 0x05 << 2, v);
    wr32(phy, 0x11 << 2, 0x32u);
    wr32(phy, 0x0a << 2, 0xf0u);
    wr32(phy, 0x14 << 2, 0x0du);
    wr32(grf, 0x08, 0x80000000u);
    wr32(grf, 0x08, 0x10000000u);
    wr32(grf, 0x00, 0x003f0004u);
    wr32(grf, 0x04, 0x60004000u);
    wr32(php, 0x00, (0x3u << (9 + 16)) | (0x2u << 9));
    wr32(php, 0x04, (0x1u << (1 + 16)) | (0x1u << 1));
    wr32(cru, 0x0b34u, (1u << (8 + 16)));
    IODelay(3000);
  }
}

bool initDwc3HostCore() {
  gSnpsId = rd32(gXhci, kDwc3Gsnpsid);
  if ((gSnpsId & 0xffff0000u) != 0x55330000u) return false;

  const uint32_t preCap0 = rd32(gXhci, 0x00);
  const uint32_t preGctl = rd32(gXhci, kDwc3Gctl);
  printf(kUsbStrPre, preCap0, preGctl, gSnpsId);

  if (((preCap0 >> 16) & 0xffffu) >= 0x0096u && ((preGctl >> 12) & 3u) == 1u) {
    uint32_t gctl = preGctl & ~((1u << 11) | (3u << 4) | (1u << 3));
    if (((rd32(gXhci, kDwc3Ghwparams1) >> 24) & 3u) == 1u) gctl &= ~(1u << 0);
    wr32(gXhci, kDwc3Gctl, gctl);
    applyDwc3HostQuirks();
    IODelay(1000);
    return true;
  }

  initComboPhy2Usb3(true);
  applyDwc3HostQuirks();
  IODelay(500);

  wr32(gXhci, kDwc3Gctl, rd32(gXhci, kDwc3Gctl) | (1u << 11));
  wr32(gXhci, kDwc3Gusb3pipectl, rd32(gXhci, kDwc3Gusb3pipectl) | (1u << 31));
  wr32(gXhci, kDwc3Gusb2phycfg, rd32(gXhci, kDwc3Gusb2phycfg) | (1u << 31));
  IODelay(1000);
  wr32(gXhci, kDwc3Gusb3pipectl, rd32(gXhci, kDwc3Gusb3pipectl) & ~(1u << 31));
  wr32(gXhci, kDwc3Gusb2phycfg, rd32(gXhci, kDwc3Gusb2phycfg) & ~(1u << 31));
  IODelay(1000);
  uint32_t gctl = rd32(gXhci, kDwc3Gctl) & ~((1u << 11) | (3u << 4) | (1u << 3));
  if (((rd32(gXhci, kDwc3Ghwparams1) >> 24) & 3u) == 1u) gctl &= ~(1u << 0);
  wr32(gXhci, kDwc3Gctl, gctl);
  IODelay(1000);
  gctl = (rd32(gXhci, kDwc3Gctl) & ~(3u << 12)) | (1u << 12);
  wr32(gXhci, kDwc3Gctl, gctl);
  IODelay(2000);
  applyDwc3HostQuirks();
  for (unsigned i = 0; i < 250; ++i) {
    if (((rd32(gXhci, 0x00) >> 16) & 0xffffu) >= 0x0096u) break;
    IODelay(100);
  }
  return ((rd32(gXhci, 0x00) >> 16) & 0xffffu) >= 0x0096u;
}

void initProducerRing(RingState &r, uint32_t off, uint32_t cap) {
  r.trbs = reinterpret_cast<XhciTrb *>(gDmaVirt + off);
  r.bus = gDmaBus + off;
  r.idx = 0;
  r.cap = cap;
  r.cycle = 1;
  memset(r.trbs, 0, cap * sizeof(XhciTrb));
  r.trbs[cap - 1].p0 = r.bus;
  r.trbs[cap - 1].p1 = 0;
  r.trbs[cap - 1].status = 0;
  r.trbs[cap - 1].control = (6u << 10) | (1u << 1) | 1u;
  dmaSync(r.trbs, cap * sizeof(XhciTrb));
}

uint32_t enqueueTrb(RingState &r, uint32_t p0, uint32_t p1, uint32_t status, uint32_t ctrlNoCycle) {
  const uint32_t slotIdx = r.idx;
  const uint32_t trbBus = r.bus + slotIdx * sizeof(XhciTrb);
  XhciTrb &t = r.trbs[slotIdx];
  t.p0 = p0;
  t.p1 = p1;
  t.status = status;
  t.control = (ctrlNoCycle & ~1u) | (r.cycle & 1u);
  dmaSync(&t, sizeof(XhciTrb));
  if (++r.idx == r.cap - 1) {
    XhciTrb &lnk = r.trbs[r.cap - 1];
    lnk.control = (lnk.control & ~1u) | (r.cycle & 1u);
    dmaSync(&lnk, sizeof(XhciTrb));
    r.idx = 0;
    r.cycle ^= 1u;
  }
  return trbBus;
}

bool pollEvent(uint32_t wantType, XhciTrb &outEvt, unsigned timeoutMs) {
  const uint32_t ir0 = gRunOff + 0x20;
  for (unsigned t = 0; t < timeoutMs * 50; ++t) {
    XhciTrb &ev = gEvtRing.trbs[gEvtRing.idx];
    dmaSync(&ev, sizeof(XhciTrb));
    if ((ev.control & 1u) == gEvtRing.cycle) {
      outEvt = ev;
      if (++gEvtRing.idx >= gEvtRing.cap) {
        gEvtRing.idx = 0;
        gEvtRing.cycle ^= 1u;
      }
      const uint32_t erdp = gEvtRing.bus + gEvtRing.idx * sizeof(XhciTrb);
      wr32(gXhci, ir0 + 0x18, erdp | (1u << 3));
      wr32(gXhci, ir0 + 0x1c, 0);
      const uint32_t evType = (outEvt.control >> 10) & 0x3fu;
      if (evType == wantType) return true;
      continue;
    }
    IODelay(20);
  }
  return false;
}

bool submitCmd(uint32_t p0, uint32_t p1, uint32_t ctrlNoCycle, XhciTrb &evt) {
  (void)enqueueTrb(gCmdRing, p0, p1, 0, ctrlNoCycle);
  wr32(gXhci, gDbOff, 0);
  if (!pollEvent(33u, evt, 250)) return false;
  const uint32_t cc = (evt.status >> 24) & 0xffu;
  return cc == 1u;
}

bool initXhciOperational() {
  const uint32_t cap0 = rd32(gXhci, 0x00);
  gCapLen = cap0 & 0xffu;
  gHciVer = (cap0 >> 16) & 0xffffu;
  gHcs1 = rd32(gXhci, 0x04);
  const uint32_t hcs2 = rd32(gXhci, 0x08);
  gHcc1 = rd32(gXhci, 0x10);
  gDbOff = rd32(gXhci, 0x14) & ~0x3u;
  gRunOff = rd32(gXhci, 0x18) & ~0x1fu;
  gCtxSize = (gHcc1 & (1u << 2)) ? 64u : 32u;
  gMaxSlots = gHcs1 & 0xffu;
  gMaxPorts = (gHcs1 >> 24) & 0xffu;
  if (gMaxSlots == 0 || gMaxPorts == 0) return false;
  const uint32_t useSlots = gMaxSlots > 16 ? 16 : gMaxSlots;

  wr32(gXhci, gCapLen + 0x00, rd32(gXhci, gCapLen + 0x00) & ~1u);
  for (unsigned i = 0; i < 200; ++i) {
    if (rd32(gXhci, gCapLen + 0x04) & 1u) break;
    IODelay(100);
  }
  wr32(gXhci, gCapLen + 0x00, rd32(gXhci, gCapLen + 0x00) | (1u << 1));
  IODelay(2000);
  for (unsigned i = 0; i < 1000; ++i) {
    if ((rd32(gXhci, gCapLen + 0x00) & (1u << 1)) == 0 &&
        (rd32(gXhci, gCapLen + 0x04) & (1u << 11)) == 0) break;
    IODelay(100);
  }
  applyDwc3HostQuirks();
  IODelay(500);

  memset(gDmaVirt, 0, kUsbDmaSize);
  auto *dcbaa = reinterpret_cast<uint64_t *>(gDmaVirt + kOffDcbaa);
  uint32_t maxScratch = (((hcs2 >> 21) & 0x1fu) << 5) | ((hcs2 >> 27) & 0x1fu);
  if (maxScratch > 4) maxScratch = 4;
  if (maxScratch > 0) {
    auto *spArr = reinterpret_cast<uint64_t *>(gDmaVirt + kOffScratchArr);
    for (uint32_t i = 0; i < maxScratch; ++i) {
      spArr[i] = static_cast<uint64_t>(gDmaBus + kOffScratchPgs + i * 16384u);
    }
    dcbaa[0] = static_cast<uint64_t>(gDmaBus + kOffScratchArr);
  }
  dmaSync(gDmaVirt, 0x18000);

  initProducerRing(gCmdRing, kOffCmdRing, 64);
  gEvtRing.trbs = reinterpret_cast<XhciTrb *>(gDmaVirt + kOffEvtRing);
  gEvtRing.bus = gDmaBus + kOffEvtRing;
  gEvtRing.idx = 0;
  gEvtRing.cap = 128;
  gEvtRing.cycle = 1;
  memset(gEvtRing.trbs, 0, 128 * sizeof(XhciTrb));
  dmaSync(gEvtRing.trbs, 128 * sizeof(XhciTrb));

  auto *erst = reinterpret_cast<XhciErstEntry *>(gDmaVirt + kOffErst);
  erst[0].baseLo = gEvtRing.bus;
  erst[0].baseHi = 0;
  erst[0].size = gEvtRing.cap;
  erst[0].rsvd = 0;
  dmaSync(erst, sizeof(XhciErstEntry));

  wr32(gXhci, gCapLen + 0x38, useSlots);
  wr32(gXhci, gCapLen + 0x30, gDmaBus + kOffDcbaa);
  wr32(gXhci, gCapLen + 0x34, 0);
  wr32(gXhci, gCapLen + 0x18, gCmdRing.bus | 1u);
  wr32(gXhci, gCapLen + 0x1c, 0);

  const uint32_t ir0 = gRunOff + 0x20;
  wr32(gXhci, ir0 + 0x08, 1u);
  wr32(gXhci, ir0 + 0x18, gEvtRing.bus | (1u << 3));
  wr32(gXhci, ir0 + 0x1c, 0);
  wr32(gXhci, ir0 + 0x10, gDmaBus + kOffErst);
  wr32(gXhci, ir0 + 0x14, 0);
  wr32(gXhci, ir0 + 0x00, rd32(gXhci, ir0 + 0x00) | 0x2u);

  wr32(gXhci, gCapLen + 0x00, rd32(gXhci, gCapLen + 0x00) | 1u | (1u << 2));
  for (unsigned i = 0; i < 200; ++i) {
    if ((rd32(gXhci, gCapLen + 0x04) & 1u) == 0) break;
    IODelay(50);
  }
  if (rd32(gXhci, gCapLen + 0x04) & 1u) return false;

  for (uint32_t p = 0; p < gMaxPorts; ++p) {
    const uint32_t poff = gCapLen + 0x400 + p * 0x10;
    uint32_t psc = rd32(gXhci, poff) & ~0x00fe0000u;
    wr32(gXhci, poff, psc | (1u << 9));
  }

  uint32_t okCnt = 0;
  const uint64_t t0 = nowNs();
  for (unsigned k = 0; k < 2; ++k) {
    XhciTrb evt = {};
    if (submitCmd(0, 0, 23u << 10, evt)) ++okCnt;
  }
  const uint64_t dtNs = nowNs() - t0;
  gNoopDmaPasses = okCnt;
  if (okCnt == 2) {
    gLastTrbIters = 2;
    gLastTrbAvgNs = static_cast<uint32_t>(dtNs / 2ULL);
  }
  return okCnt == 2;
}

bool gUsb2Inited = false;

vm_offset_t mapUsbKernelPhys(IOPhysicalAddress phys, IOByteCount len) {
  IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(phys, len, kIODirectionInOut);
  if (!md) return 0;
  IOMemoryMap *m = md->createMappingInTask(kernel_task, 0, kIOMapAnywhere | kIOMapInhibitCache);
  if (!m) { md->release(); return 0; }
  return static_cast<vm_offset_t>(m->getVirtualAddress());
}

void updateUsbCtrlMask() {
  gCtrlMask = (__atomic_load_n(&gXhciReady, __ATOMIC_RELAXED) ? 1u : 0u) |
              (__atomic_load_n(&gEhci0Ready, __ATOMIC_RELAXED) ? 2u : 0u) |
              (gOhci0Ready ? 4u : 0u) |
              (gEhci1Ready ? 8u : 0u) |
              (gOhci1Ready ? 16u : 0u);
}

void ensureUsb2HostControllersLocked() {
  if (gUsb2Inited) {
    if (gEhci1) {
      const uint32_t capw = rd32(gEhci1, 0x00);
      const uint32_t cap1 = capw & 0xffu;
      gEhci1HciVer = (capw >> 16) & 0xffffu;
      gEhci1CfgFlag = rd32(gEhci1, cap1 + 0x40) & 1u;
      gEhci1Ready = (gEhci1HciVer == 0x0100u) ? 1u : 0u;
    }
    updateUsbCtrlMask();
    return;
  }
  gUsb2Inited = true;
  // Ensure USB2 Host0/Host1 CRU gates (682..688) are open without pulsing active HOST1 resets (0 bytes in g_io_map)
  if (auto *cru = reinterpret_cast<volatile uint32_t *>(mapUsbKernelPhys(kCruPhys, 0x4000))) {
    wr32(cru, 0x08a8u, 0xfc0f0000u); // ACLK/HCLK_USB_ROOT+NIU, HCLK_HOST0/ARB0, HCLK_HOST1/ARB1, USB_GRF, OHCI_CLK48_0
    wr32(cru, 0x08acu, 0x00010000u); // UTMI_OHCI_CLK48_HOST1
    if (rd32(cru, 0x0aa8u) & ((3u << 10) | (1u << 15))) {
      wr32(cru, 0x0aa8u, ((3u << 10) | (1u << 15)) << 16); // Deassert HOST0 resets only if asserted
    }
    IODelay(20);
  }

  gEhci0 = reinterpret_cast<volatile uint32_t *>(mapUsbKernelPhys(kEhci0Phys, 0x4000));
  gOhci0 = reinterpret_cast<volatile uint32_t *>(mapUsbKernelPhys(kOhci0Phys, 0x4000));
  gEhci1 = reinterpret_cast<volatile uint32_t *>(mapUsbKernelPhys(kEhci1Phys, 0x4000));
  gOhci1 = reinterpret_cast<volatile uint32_t *>(mapUsbKernelPhys(kOhci1Phys, 0x4000));

  if (gEhci1) {
    const uint32_t capw = rd32(gEhci1, 0x00);
    const uint32_t cap1 = capw & 0xffu;
    gEhci1HciVer = (capw >> 16) & 0xffffu;
    gEhci1CfgFlag = rd32(gEhci1, cap1 + 0x40) & 1u;
    if (gEhci1HciVer == 0x0100u) {
      gEhci1Ready = 1u;
    }
  }

  // Non-intrusive read-only audit of OHCI1 (actively driving FireflyHid + Rk3588Wireless RTL8821CU)
  if (gOhci1) {
    gOhci1Rev      = rd32(gOhci1, 0x00) & 0xffu;
    gOhci1Control  = rd32(gOhci1, 0x04);
    gOhci1Port0Sts = rd32(gOhci1, 0x54);
    if (gOhci1Rev == 0x10u) {
      gOhci1Ready = 1u;
    }
  }

  if (gEhci0) {
    const uint32_t capw0 = rd32(gEhci0, 0x00);
    const uint32_t op0 = capw0 & 0xffu;
    gEhci0HciVer = (capw0 >> 16) & 0xffffu;
    wr32(gEhci0, op0 + 0x00, rd32(gEhci0, op0 + 0x00) & ~1u);
    IODelay(1000);
    wr32(gEhci0, op0 + 0x00, 1u << 1);
    for (unsigned i = 0; i < 200; ++i) {
      if ((rd32(gEhci0, op0 + 0x00) & (1u << 1)) == 0) break;
      IODelay(50);
    }
    // Keep EHCI0 CONFIGFLAG=0 so companion OHCI0 (FireflyHid) retains continuous hot-plug
    // visibility for USB 1.1/2.0 mice, keyboards & hubs on the USB 2.0 Type-A port!
    wr32(gEhci0, op0 + 0x40, 0u);
    __atomic_store_n(&gEhci0Ready, 1u, __ATOMIC_RELEASE);
  }

  if (gOhci0) {
    gOhci0Rev     = rd32(gOhci0, 0x00) & 0xffu;
    gOhci0RhDescA = rd32(gOhci0, 0x48);
    if (gOhci0Rev == 0x10u) {
      // Ensure Root Hub port power enabled on OHCI0 companion
      wr32(gOhci0, 0x50, 0x00010000u); // SetGlobalPower
      gOhci0Ready = 1u;
    }
  }
  updateUsbCtrlMask();
}

bool xhciControlIn(uint32_t slotId, uint8_t bmReq, uint8_t bReq, uint16_t wVal, uint16_t wIdx, uint16_t wLen, void *out) {
  memset(gDmaVirt + kOffDataBuf, 0, wLen);
  dmaSync(gDmaVirt + kOffDataBuf, wLen);
  const uint32_t setup0 = static_cast<uint32_t>(bmReq) | (static_cast<uint32_t>(bReq) << 8) | (static_cast<uint32_t>(wVal) << 16);
  const uint32_t setup1 = static_cast<uint32_t>(wIdx) | (static_cast<uint32_t>(wLen) << 16);
  const uint32_t trt = wLen ? 3u : 0u;
  enqueueTrb(gEp0Ring, setup0, setup1, 8u, (2u << 10) | (1u << 6) | (trt << 16));
  if (wLen) {
    enqueueTrb(gEp0Ring, gDmaBus + kOffDataBuf, 0, wLen, (3u << 10) | (1u << 16));
  }
  enqueueTrb(gEp0Ring, 0, 0, 0, (4u << 10) | (1u << 5) | ((wLen ? 0u : 1u) << 16));
  wr32(gXhci, gDbOff + slotId * 4u, 1u);
  XhciTrb evt = {};
  if (!pollEvent(32u, evt, 300)) return false;
  const uint32_t cc = (evt.status >> 24) & 0xffu;
  if (cc != 1u && cc != 13u) return false;
  if (wLen && out) {
    dmaSync(gDmaVirt + kOffDataBuf, wLen);
    memcpy(out, gDmaVirt + kOffDataBuf, wLen);
  }
  return true;
}

bool xhciBulkXfer(uint32_t slotId, RingState &ring, uint8_t dci, uint32_t bufBus, uint32_t len) {
  enqueueTrb(ring, bufBus, 0, len, (1u << 10) | (1u << 5));
  wr32(gXhci, gDbOff + slotId * 4u, dci);
  XhciTrb evt = {};
  if (!pollEvent(32u, evt, 1500)) return false;
  const uint32_t cc = (evt.status >> 24) & 0xffu;
  return cc == 1u || cc == 13u;
}

bool botCommand(const uint8_t *cdb, uint8_t cdbLen, void *data, uint32_t dataLen, bool dirIn) {
  if (!gActiveSlot || !gBulkInDci || !gBulkOutDci || dataLen > 0x20000u) return false;
  uint8_t *cbw = gDmaVirt + kOffCbw;
  memset(cbw, 0, 32);
  const uint32_t sig = 0x43425355u, tag = ++gCbwTag;
  memcpy(cbw + 0, &sig, 4);
  memcpy(cbw + 4, &tag, 4);
  memcpy(cbw + 8, &dataLen, 4);
  cbw[12] = dirIn ? 0x80u : 0x00u;
  cbw[13] = 0;
  cbw[14] = cdbLen;
  memcpy(cbw + 15, cdb, cdbLen);
  dmaSync(cbw, 64);
  if (!xhciBulkXfer(gActiveSlot, gBulkOutRing, gBulkOutDci, gDmaBus + kOffCbw, 31)) return false;

  if (dataLen > 0) {
    if (!dirIn && data) memcpy(gDmaVirt + kOffDataBuf, data, dataLen);
    dmaSync(gDmaVirt + kOffDataBuf, dataLen);
    RingState &r = dirIn ? gBulkInRing : gBulkOutRing;
    const uint8_t dci = dirIn ? gBulkInDci : gBulkOutDci;
    if (!xhciBulkXfer(gActiveSlot, r, dci, gDmaBus + kOffDataBuf, dataLen)) return false;
    if (dirIn && data) {
      dmaSync(gDmaVirt + kOffDataBuf, dataLen);
      memcpy(data, gDmaVirt + kOffDataBuf, dataLen);
    }
  }

  uint8_t *csw = gDmaVirt + kOffCsw;
  memset(csw, 0, 64);
  dmaSync(csw, 64);
  if (!xhciBulkXfer(gActiveSlot, gBulkInRing, gBulkInDci, gDmaBus + kOffCsw, 13)) return false;
  dmaSync(csw, 64);
  uint32_t cswSig = 0; memcpy(&cswSig, csw, 4);
  return cswSig == 0x53425355u && csw[12] == 0;
}

int usbMscBlockIo(void *, uint64_t lba, uint32_t count, void *buf, bool isWrite) {
  if (!gUsbLock || !buf || !count) return -1;
  IOLockLock(gUsbLock);
  if (!gMscBlocks || !gActiveSlot || !gBulkInDci || !gBulkOutDci || !gMscBlockSize ||
      lba >= gMscBlocks || count > gMscBlocks - lba || lba > 0xffffffffULL) {
    IOLockUnlock(gUsbLock);
    return -1;
  }
  const uint32_t bytes = count * gMscBlockSize;
  const uint32_t lba32 = static_cast<uint32_t>(lba);
  uint8_t cdb[10] = {
    static_cast<uint8_t>(isWrite ? 0x2au : 0x28u), 0,
    static_cast<uint8_t>(lba32 >> 24), static_cast<uint8_t>(lba32 >> 16),
    static_cast<uint8_t>(lba32 >> 8),  static_cast<uint8_t>(lba32),
    0, static_cast<uint8_t>(count >> 8), static_cast<uint8_t>(count), 0
  };
  const bool ok = botCommand(cdb, 10, buf, bytes, !isWrite);
  IOLockUnlock(gUsbLock);
  return ok ? 0 : -1;
}

int testExtDiskIo(void *, uint64_t lba, uint32_t count, void *buf, bool isWrite) {
  if (!gTestExtDiskMem || !buf || !count || lba >= kTestExtDiskBlocks || count > kTestExtDiskBlocks - lba) return -1;
  uint8_t *slot = gTestExtDiskMem + lba * 512ULL;
  const size_t bytes = static_cast<size_t>(count) * 512u;
  if (isWrite) memcpy(slot, buf, bytes);
  else memcpy(buf, slot, bytes);
  return 0;
}

uint32_t encodeXhciIntInterval(uint32_t speed, uint8_t bInterval) {
  if (speed >= 3u) { // HS/SS: bInterval is 1..16 (exponent = bInterval - 1)
    uint32_t v = (bInterval >= 1u && bInterval <= 16u) ? static_cast<uint32_t>(bInterval - 1u) : 6u;
    return v;
  }
  // FS/LS: bInterval in ms (1..255) -> 125us frames: floor(log2(bInterval * 8))
  uint32_t frames = (bInterval ? static_cast<uint32_t>(bInterval) : 8u) * 8u;
  uint32_t exp = 3u;
  while (exp < 10u && (1u << (exp + 1u)) <= frames) ++exp;
  return exp;
}

void armHidIntInLocked(RingState &ring, uint8_t dci, uint32_t bufOff, uint16_t mps, bool &armed) {
  if (!gActiveSlot || !dci || armed) return;
  const uint16_t len = (mps > 64u) ? 64u : (mps ? mps : 8u);
  memset(gDmaVirt + bufOff, 0, 64);
  dmaSync(gDmaVirt + bufOff, 64);
  enqueueTrb(ring, gDmaBus + bufOff, 0, len, (1u << 10) | (1u << 5) | (1u << 2));
  wr32(gXhci, gDbOff + gActiveSlot * 4u, dci);
  armed = true;
}

void handleXhciMouseReport(const uint8_t *raw, uint32_t actual) {
  uint8_t btns = 0, dx = 0, dy = 0, wheel = 0;
  if (actual == 7u && raw[0] == 0x01u) {
    btns = static_cast<uint8_t>(raw[1] & 0x07u);
    int16_t dx12 = static_cast<int16_t>(raw[2] | ((raw[3] & 0x0fu) << 8));
    if (dx12 & 0x0800) dx12 = static_cast<int16_t>(dx12 | 0xf000);
    int16_t dy12 = static_cast<int16_t>((raw[3] >> 4) | (raw[4] << 4));
    if (dy12 & 0x0800) dy12 = static_cast<int16_t>(dy12 | 0xf000);
    if (dx12 > 127) dx12 = 127; else if (dx12 < -127) dx12 = -127;
    if (dy12 > 127) dy12 = 127; else if (dy12 < -127) dy12 = -127;
    dx = static_cast<uint8_t>(static_cast<int8_t>(dx12));
    dy = static_cast<uint8_t>(static_cast<int8_t>(dy12));
    wheel = raw[5];
  } else if (!gHidMouseBootOk && actual >= 5u && raw[0] >= 1u && raw[0] <= 4u) {
    btns = static_cast<uint8_t>(raw[1] & 0x07u);
    dx = raw[2]; dy = raw[3]; wheel = raw[4];
  } else if (actual >= 3u) {
    btns = static_cast<uint8_t>(raw[0] & 0x07u);
    dx = raw[1]; dy = raw[2];
    wheel = static_cast<uint8_t>((actual >= 4u) ? raw[3] : 0);
  }
  if (btns != gHidLastMouseBtn || dx != 0 || dy != 0 || wheel != 0) {
    gHidLastMouseBtn = btns;
    uint8_t rep[5] = { 2, btns, dx, dy, wheel };
    firefly_hid_inject_report(rep, sizeof(rep));
    ++gHidReports;
  }
}

void pollXhciHidEventsLocked() {
  if (!gActiveSlot || (!gHidKbdDci && !gHidMouseDci)) return;
  if (gHidKbdDci && !gHidKbdArmed) armHidIntInLocked(gHidKbdRing, gHidKbdDci, kOffHidKbdBuf, gHidKbdMps, gHidKbdArmed);
  if (gHidMouseDci && !gHidMouseArmed) armHidIntInLocked(gHidMouseRing, gHidMouseDci, kOffHidMouseBuf, gHidMouseMps, gHidMouseArmed);
  const uint32_t ir0 = gRunOff + 0x20;
  for (unsigned n = 0; n < 16; ++n) {
    XhciTrb &ev = gEvtRing.trbs[gEvtRing.idx];
    dmaSync(&ev, sizeof(XhciTrb));
    if ((ev.control & 1u) != gEvtRing.cycle) break;
    XhciTrb cur = ev;
    if (++gEvtRing.idx >= gEvtRing.cap) {
      gEvtRing.idx = 0;
      gEvtRing.cycle ^= 1u;
    }
    const uint32_t erdp = gEvtRing.bus + gEvtRing.idx * sizeof(XhciTrb);
    wr32(gXhci, ir0 + 0x18, erdp | (1u << 3));
    wr32(gXhci, ir0 + 0x1c, 0);
    const uint32_t evType = (cur.control >> 10) & 0x3fu;
    if (evType != 32u) continue;
    const uint32_t epId = (cur.control >> 16) & 0x1fu;
    const uint32_t cc   = (cur.status >> 24) & 0xffu;
    const uint32_t rem  = cur.status & 0xffffffu;
    if (epId == gHidKbdDci) {
      gHidKbdArmed = false;
      const uint16_t ask = (gHidKbdMps > 64u) ? 64u : (gHidKbdMps ? gHidKbdMps : 8u);
      if ((cc == 1u || cc == 13u) && rem <= ask) {
        const uint32_t actual = ask - rem;
        dmaSync(gDmaVirt + kOffHidKbdBuf, 64);
        const uint8_t *raw = gDmaVirt + kOffHidKbdBuf;
        if (actual >= 8u && memcmp(raw, gHidLastKbd, 8) != 0) {
          memcpy(gHidLastKbd, raw, 8);
          uint8_t rep[9]; rep[0] = 1; memcpy(rep + 1, raw, 8);
          firefly_hid_inject_report(rep, sizeof(rep));
          ++gHidReports;
        }
      }
      armHidIntInLocked(gHidKbdRing, gHidKbdDci, kOffHidKbdBuf, gHidKbdMps, gHidKbdArmed);
    } else if (epId == gHidMouseDci) {
      gHidMouseArmed = false;
      const uint16_t ask = (gHidMouseMps > 64u) ? 64u : (gHidMouseMps ? gHidMouseMps : 8u);
      if ((cc == 1u || cc == 13u) && rem <= ask) {
        const uint32_t actual = ask - rem;
        dmaSync(gDmaVirt + kOffHidMouseBuf, 64);
        handleXhciMouseReport(gDmaVirt + kOffHidMouseBuf, actual);
      }
      armHidIntInLocked(gHidMouseRing, gHidMouseDci, kOffHidMouseBuf, gHidMouseMps, gHidMouseArmed);
    }
  }
}

void disableXhciSlotLocked(uint32_t slotId) {
  if (!slotId || slotId > 16u || !gXhci || !gDmaVirt) return;
  XhciTrb evt = {};
  (void)submitCmd(0, 0, (10u << 10) | (slotId << 24), evt);
  auto *dcbaa = reinterpret_cast<uint64_t *>(gDmaVirt + kOffDcbaa);
  dcbaa[slotId] = 0ULL;
  dmaSync(&dcbaa[slotId], 8);
}

void tryEnumerateXhciPort(uint32_t portIdx) {
  const uint32_t poff = gCapLen + 0x400 + portIdx * 0x10;
  uint32_t psc = rd32(gXhci, poff);
  if ((psc & 1u) == 0) return;
  if ((psc & (1u << 1)) == 0) {
    wr32(gXhci, poff, (psc & ~0x00fe0000u) | (1u << 4));
    for (unsigned i = 0; i < 200; ++i) {
      IOSleep(2);
      if ((rd32(gXhci, poff) & (1u << 4)) == 0) break;
    }
    IOSleep(20);
  }
  psc = rd32(gXhci, poff);
  wr32(gXhci, poff, (psc & ~0x00fe0000u) | 0x00fe0000u);
  if ((psc & 0x3u) != 0x3u) return;
  const uint32_t speed = (psc >> 10) & 0xfu;
  const uint32_t ep0Mps = (speed >= 4) ? 512u : (speed == 3 ? 64u : (speed == 2 ? 8u : 64u));

  XhciTrb evt = {};
  if (!submitCmd(0, 0, 9u << 10, evt)) return;
  const uint32_t slotId = (evt.control >> 24) & 0xffu;
  if (!slotId) return;

  memset(gDmaVirt + kOffInCtx, 0, 33 * gCtxSize);
  memset(gDmaVirt + kOffOutCtx, 0, 32 * gCtxSize);
  auto *dcbaa = reinterpret_cast<uint64_t *>(gDmaVirt + kOffDcbaa);
  dcbaa[slotId] = static_cast<uint64_t>(gDmaBus + kOffOutCtx);
  dmaSync(&dcbaa[slotId], 8);

  initProducerRing(gEp0Ring, kOffEp0Ring, 64);
  auto *icc = reinterpret_cast<uint32_t *>(gDmaVirt + kOffInCtx);
  icc[1] = 0x3u;
  auto *sctx = reinterpret_cast<uint32_t *>(gDmaVirt + kOffInCtx + 1 * gCtxSize);
  sctx[0] = (1u << 27) | (speed << 20);
  sctx[1] = (portIdx + 1u) << 16;
  auto *ep0 = reinterpret_cast<uint32_t *>(gDmaVirt + kOffInCtx + 2 * gCtxSize);
  ep0[1] = (3u << 1) | (4u << 3) | (ep0Mps << 16);
  ep0[2] = gEp0Ring.bus | 1u;
  ep0[3] = 0;
  ep0[4] = 8u;
  dmaSync(gDmaVirt + kOffInCtx, 33 * gCtxSize);
  dmaSync(gDmaVirt + kOffOutCtx, 32 * gCtxSize);

  if (!submitCmd(gDmaBus + kOffInCtx, 0, (11u << 10) | (slotId << 24), evt)) {
    disableXhciSlotLocked(slotId);
    return;
  }
  IOSleep(10);

  uint8_t devDesc[18] = {};
  if (!xhciControlIn(slotId, 0x80, 6, 0x0100, 0, 18, devDesc)) {
    disableXhciSlotLocked(slotId);
    return;
  }
  gActiveSlot = slotId;
  gActivePort = portIdx + 1u;
  gActiveSpeed = speed;
  gActiveVid = static_cast<uint16_t>(devDesc[8] | (devDesc[9] << 8));
  gActivePid = static_cast<uint16_t>(devDesc[10] | (devDesc[11] << 8));
  gActiveClass = devDesc[4];

  uint8_t cfg[512] = {};
  if (xhciControlIn(slotId, 0x80, 6, 0x0200, 0, 9, cfg)) {
    uint16_t total = static_cast<uint16_t>(cfg[2] | (cfg[3] << 8));
    if (total > sizeof(cfg)) total = sizeof(cfg);
    if (xhciControlIn(slotId, 0x80, 6, 0x0200, 0, total, cfg)) {
      uint8_t cfgVal = cfg[5];
      bool isBot = false, foundBot = false;
      uint8_t curHidProto = 0, curIf = 0;
      uint8_t epInAddr = 0, epOutAddr = 0;
      uint16_t epInMps = 512, epOutMps = 512;
      uint8_t kbdEpAddr = 0, mouseEpAddr = 0, kbdIf = 0xff, mouseIf = 0xff;
      uint8_t kbdIntv = 8, mouseIntv = 8;
      uint16_t kbdMps = 8, mouseMps = 8;
      for (uint16_t pos = 0; pos + 2 <= total; ) {
        const uint8_t bLen = cfg[pos], bType = cfg[pos + 1];
        if (!bLen) break;
        if (bType == 4 && pos + 9 <= total) {
          if (gActiveClass == 0) gActiveClass = cfg[pos + 5];
          curIf = cfg[pos + 2];
          isBot = (!foundBot && cfg[pos + 5] == 0x08 && cfg[pos + 6] == 0x06 && cfg[pos + 7] == 0x50);
          curHidProto = (cfg[pos + 5] == 0x03 && (cfg[pos + 7] == 0x01 || cfg[pos + 7] == 0x02)) ? cfg[pos + 7] : 0u;
        } else if (bType == 5 && pos + 7 <= total) {
          const uint8_t addr = cfg[pos + 2];
          const uint8_t attr = cfg[pos + 3] & 3u;
          const uint16_t mps = static_cast<uint16_t>(cfg[pos + 4] | (cfg[pos + 5] << 8));
          if (isBot && attr == 2u) {
            if (addr & 0x80u) { if (!epInAddr) { epInAddr = addr; epInMps = mps; } }
            else { if (!epOutAddr) { epOutAddr = addr; epOutMps = mps; } }
            if (epInAddr && epOutAddr) foundBot = true;
          } else if (curHidProto != 0 && attr == 3u && (addr & 0x80u)) {
            if (curHidProto == 1u && !kbdEpAddr) {
              kbdEpAddr = addr; kbdMps = mps ? mps : 8u; kbdIntv = cfg[pos + 6]; kbdIf = curIf;
            } else if (curHidProto == 2u && !mouseEpAddr) {
              mouseEpAddr = addr; mouseMps = mps ? mps : 8u; mouseIntv = cfg[pos + 6]; mouseIf = curIf;
            }
            curHidProto = 0;
          }
        }
        pos += bLen;
      }
      if (foundBot && epInAddr && epOutAddr) {
        (void)xhciControlIn(slotId, 0x00, 9, cfgVal, 0, 0, nullptr);
        gBulkInDci = static_cast<uint8_t>(((epInAddr & 0xfu) * 2u) + 1u);
        gBulkOutDci = static_cast<uint8_t>((epOutAddr & 0xfu) * 2u);
        const uint8_t maxDci = gBulkInDci > gBulkOutDci ? gBulkInDci : gBulkOutDci;
        initProducerRing(gBulkInRing, kOffBulkInRing, 64);
        initProducerRing(gBulkOutRing, kOffBulkOutRing, 64);
        memset(gDmaVirt + kOffInCtx, 0, 33 * gCtxSize);
        icc[1] = 1u | (1u << gBulkInDci) | (1u << gBulkOutDci);
        sctx[0] = (static_cast<uint32_t>(maxDci) << 27) | (speed << 20);
        sctx[1] = (portIdx + 1u) << 16;
        auto *inEp = reinterpret_cast<uint32_t *>(gDmaVirt + kOffInCtx + (gBulkInDci + 1u) * gCtxSize);
        inEp[1] = (3u << 1) | (6u << 3) | (static_cast<uint32_t>(epInMps) << 16);
        inEp[2] = gBulkInRing.bus | 1u;
        inEp[4] = 1024u;
        auto *outEp = reinterpret_cast<uint32_t *>(gDmaVirt + kOffInCtx + (gBulkOutDci + 1u) * gCtxSize);
        outEp[1] = (3u << 1) | (2u << 3) | (static_cast<uint32_t>(epOutMps) << 16);
        outEp[2] = gBulkOutRing.bus | 1u;
        outEp[4] = 1024u;
        dmaSync(gDmaVirt + kOffInCtx, 33 * gCtxSize);
        if (submitCmd(gDmaBus + kOffInCtx, 0, (12u << 10) | (slotId << 24), evt)) {
          uint8_t inq[36] = {}, inqCdb[6] = {0x12, 0, 0, 0, 36, 0};
          if (botCommand(inqCdb, 6, inq, 36, true)) {
            memcpy(gProductStr, inq + 16, 16); gProductStr[16] = 0;
            for (int k = 15; k >= 0 && (gProductStr[k] == ' ' || gProductStr[k] == 0); --k) gProductStr[k] = 0;
          }
          uint8_t tur[6] = {};
          for (unsigned r = 0; r < 4; ++r) {
            if (botCommand(tur, 6, nullptr, 0, false)) break;
            uint8_t sen[18] = {}, senCdb[6] = {0x03, 0, 0, 0, 18, 0};
            (void)botCommand(senCdb, 6, sen, 18, true);
            IOSleep(20);
          }
          uint8_t capBuf[8] = {}, capCdb[10] = {0x25, 0, 0, 0, 0, 0, 0, 0, 0, 0};
          if (botCommand(capCdb, 10, capBuf, 8, true)) {
            const uint32_t lastLba = (static_cast<uint32_t>(capBuf[0]) << 24) | (static_cast<uint32_t>(capBuf[1]) << 16) |
                                     (static_cast<uint32_t>(capBuf[2]) << 8)  | static_cast<uint32_t>(capBuf[3]);
            const uint32_t blkSz   = (static_cast<uint32_t>(capBuf[4]) << 24) | (static_cast<uint32_t>(capBuf[5]) << 16) |
                                     (static_cast<uint32_t>(capBuf[6]) << 8)  | static_cast<uint32_t>(capBuf[7]);
            if (blkSz >= 512) {
              gMscBlockSize = blkSz;
              gMscBlocks = static_cast<uint64_t>(lastLba) + 1ULL;
            }
          }
        }
      } else if (kbdEpAddr || mouseEpAddr) {
        (void)xhciControlIn(slotId, 0x00, 9, cfgVal, 0, 0, nullptr);
        if (kbdEpAddr && kbdIf != 0xff) {
          (void)xhciControlIn(slotId, 0x21, 0x0b, 0, kbdIf, 0, nullptr); // SET_PROTOCOL(Boot)
          (void)xhciControlIn(slotId, 0x21, 0x0a, 0, kbdIf, 0, nullptr); // SET_IDLE(0)
        }
        if (mouseEpAddr && mouseIf != 0xff) {
          gHidMouseBootOk = xhciControlIn(slotId, 0x21, 0x0b, 0, mouseIf, 0, nullptr);
          (void)xhciControlIn(slotId, 0x21, 0x0a, 0, mouseIf, 0, nullptr);
        }
        uint8_t kDci = kbdEpAddr ? static_cast<uint8_t>(((kbdEpAddr & 0xfu) * 2u) + 1u) : 0u;
        uint8_t mDci = mouseEpAddr ? static_cast<uint8_t>(((mouseEpAddr & 0xfu) * 2u) + 1u) : 0u;
        uint8_t maxDci = (kDci > mDci) ? kDci : mDci;
        memset(gDmaVirt + kOffInCtx, 0, 33 * gCtxSize);
        icc[1] = 1u | (kDci ? (1u << kDci) : 0u) | (mDci ? (1u << mDci) : 0u);
        sctx[0] = (static_cast<uint32_t>(maxDci) << 27) | (speed << 20);
        sctx[1] = (portIdx + 1u) << 16;
        if (kDci) {
          initProducerRing(gHidKbdRing, kOffHidKbdRing, 64);
          auto *ep = reinterpret_cast<uint32_t *>(gDmaVirt + kOffInCtx + (kDci + 1u) * gCtxSize);
          ep[0] = encodeXhciIntInterval(speed, kbdIntv) << 16;
          ep[1] = (3u << 1) | (7u << 3) | (static_cast<uint32_t>(kbdMps) << 16);
          ep[2] = gHidKbdRing.bus | 1u;
          ep[4] = static_cast<uint32_t>(kbdMps) | (static_cast<uint32_t>(kbdMps) << 16);
        }
        if (mDci) {
          initProducerRing(gHidMouseRing, kOffHidMouseRing, 64);
          auto *ep = reinterpret_cast<uint32_t *>(gDmaVirt + kOffInCtx + (mDci + 1u) * gCtxSize);
          ep[0] = encodeXhciIntInterval(speed, mouseIntv) << 16;
          ep[1] = (3u << 1) | (7u << 3) | (static_cast<uint32_t>(mouseMps) << 16);
          ep[2] = gHidMouseRing.bus | 1u;
          ep[4] = static_cast<uint32_t>(mouseMps) | (static_cast<uint32_t>(mouseMps) << 16);
        }
        dmaSync(gDmaVirt + kOffInCtx, 33 * gCtxSize);
        if (submitCmd(gDmaBus + kOffInCtx, 0, (12u << 10) | (slotId << 24), evt)) {
          gHidKbdDci = kDci; gHidKbdMps = kbdMps; gHidKbdArmed = false;
          gHidMouseDci = mDci; gHidMouseMps = mouseMps; gHidMouseArmed = false;
          bzero(gHidLastKbd, sizeof(gHidLastKbd)); gHidLastMouseBtn = 0;
          strlcpy(gProductStr, "USB-HID", sizeof(gProductStr));
        }
      }
    }
  }
  printf(kUsbStrEnum, gActivePort, gActiveSlot, gActiveSpeed, gActiveVid, gActivePid, gActiveClass,
         static_cast<unsigned long long>(gMscBlocks), gProductStr);
}

int usbDiskOpenClose(dev_t, int, int, struct proc *) { return 0; }
int usbDiskRead(dev_t dev, struct uio *uio, int) {
  if ((dev & 0xffffff) == 1) {
    if (!uio) return 22;
    char kbuf[640];
    size_t len = firefly_usb_format(kbuf, sizeof(kbuf) - 2u);
    kbuf[len++] = 0x0a;
    kbuf[len] = 0;
    const off_t off = uio_offset(uio);
    if (off < 0 || static_cast<size_t>(off) >= len) return 0;
    const user_ssize_t resid = uio_resid(uio);
    if (resid <= 0) return 0;
    const size_t avail = len - static_cast<size_t>(off);
    const int chunk = (static_cast<size_t>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail);
    return uiomove(kbuf + off, chunk, uio);
  }
  if (!gMscBlocks || !gUsbLock || !uio || !gMscBlockSize) return 6;
  int64_t byteOff = uio_offset(uio);
  user_ssize_t want = uio_resid(uio);
  if (byteOff < 0 || (byteOff % gMscBlockSize) != 0 || (want % gMscBlockSize) != 0) return 22;
  uint8_t bounce[4096];
  while (want > 0) {
    const uint64_t lba = static_cast<uint64_t>(byteOff) / gMscBlockSize;
    if (lba >= gMscBlocks || lba > 0xffffffffULL) break;
    uint32_t maxCnt = static_cast<uint32_t>(sizeof(bounce) / gMscBlockSize);
    uint32_t reqCnt = static_cast<uint32_t>(want / gMscBlockSize);
    uint32_t stepCnt = reqCnt < maxCnt ? reqCnt : maxCnt;
    if (lba + stepCnt > gMscBlocks) stepCnt = static_cast<uint32_t>(gMscBlocks - lba);
    if (!stepCnt) break;
    const uint32_t lba32 = static_cast<uint32_t>(lba);
    uint8_t cdb[10] = {
      0x28, 0,
      static_cast<uint8_t>(lba32 >> 24), static_cast<uint8_t>(lba32 >> 16),
      static_cast<uint8_t>(lba32 >> 8),  static_cast<uint8_t>(lba32),
      0, static_cast<uint8_t>(stepCnt >> 8), static_cast<uint8_t>(stepCnt), 0
    };
    IOLockLock(gUsbLock);
    const bool ok = botCommand(cdb, 10, bounce, stepCnt * gMscBlockSize, true);
    IOLockUnlock(gUsbLock);
    if (!ok) return 5;
    int err = uiomove(reinterpret_cast<const char *>(bounce), static_cast<int>(stepCnt * gMscBlockSize), uio);
    if (err) return err;
    byteOff += static_cast<int64_t>(stepCnt * gMscBlockSize);
    want -= static_cast<user_ssize_t>(stepCnt * gMscBlockSize);
  }
  return 0;
}
int usbStubWrite(dev_t dev, struct uio *uio, int) {
  if ((dev & 0xffffff) != 1) return 19;
  if (!uio) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 4096) return 22;
  if (!gUsb2Inited && gUsbLock) {
    IOLockLock(gUsbLock);
    ensureUsb2HostControllersLocked();
    IOLockUnlock(gUsbLock);
  }
  char sink[256];
  while (resid > 0) {
    const int step = (resid > static_cast<user_ssize_t>(sizeof(sink))) ? static_cast<int>(sizeof(sink)) : static_cast<int>(resid);
    int err = uiomove(sink, step, uio);
    if (err) return err;
    resid -= step;
  }
  firefly_cdev_sync_slot(12u);
  return 0;
}
int usbStubStop(void *, int) { return 0; }
int usbStubReset(int) { return 0; }
int usbStubSelect(dev_t dev, int, void *, struct proc *) { return ((dev & 0xffffff) == 1 || gMscBlocks) ? 1 : 0; }
int usbStubMmap(dev_t dev, int64_t off, int prot) { return ((dev & 0xffffff) == 1) ? firefly_cdev_mmap_slot(12u, off, prot) : -1; }
void usbStubStrategy(void *) {}

int usbCtrlIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data) return 22;
  if (cmd == FIREFLY_USB_IOC_INFO) {
    auto *info = reinterpret_cast<FireflyUsbInfo *>(data);
    bzero(info, sizeof(*info));
    if (gUsbLock) {
      IOLockLock(gUsbLock);
      ensureUsb2HostControllersLocked();
      if (gOhci1) {
        gOhci1Control  = rd32(gOhci1, 0x04);
        gOhci1Port0Sts = rd32(gOhci1, 0x54);
      }
      IOLockUnlock(gUsbLock);
    }
    info->magic                = FIREFLY_USB_MAGIC;
    info->controller_mask      = gCtrlMask;
    info->xhci_ready           = __atomic_load_n(&gXhciReady, __ATOMIC_ACQUIRE);
    info->snpsid               = gSnpsId;
    info->hci_ver              = gHciVer;
    info->ctx_size             = gCtxSize;
    info->max_ports            = gMaxPorts;
    info->max_slots            = gMaxSlots;
    info->noop_dma_passes      = gNoopDmaPasses;
    info->ehci0_ready          = __atomic_load_n(&gEhci0Ready, __ATOMIC_ACQUIRE);
    info->ehci0_hciver         = gEhci0HciVer;
    info->ehci0_handoffs       = __atomic_load_n(&gEhci0Handoffs, __ATOMIC_RELAXED);
    info->ohci0_ready          = gOhci0Ready;
    info->ohci0_rev            = gOhci0Rev;
    info->ohci0_rh_desca       = gOhci0RhDescA;
    info->ehci1_ready          = gEhci1Ready;
    info->ehci1_hciver         = gEhci1HciVer;
    info->ehci1_companion_safe = (gEhci1CfgFlag == 0u) ? 1u : 0u;
    info->ohci1_ready          = gOhci1Ready;
    info->ohci1_rev            = gOhci1Rev;
    info->ohci1_control        = gOhci1Control;
    info->ohci1_port0_sts      = gOhci1Port0Sts;
    info->active_port          = gActivePort;
    info->active_speed         = gActiveSpeed;
    info->active_vid           = gActiveVid;
    info->active_pid           = gActivePid;
    info->msc_block_bytes      = gMscBlockSize;
    info->msc_blocks           = gMscBlocks;
    info->last_trb_iters       = gLastTrbIters;
    info->last_trb_avg_ns      = gLastTrbAvgNs;
    return 0;
  }
  if (cmd == FIREFLY_USB_IOC_TRB_BENCH) {
    if (!__atomic_load_n(&gXhciReady, __ATOMIC_ACQUIRE) || !gUsbLock) return 6;
    auto *req = reinterpret_cast<FireflyUsbTrbBenchReq *>(data);
    uint32_t iters = req->iters ? req->iters : 64u;
    if (iters > 256u) iters = 256u;
    IOLockLock(gUsbLock);
    uint32_t done = 0u;
    const uint64_t t0 = nowNs();
    for (uint32_t i = 0; i < iters; ++i) {
      XhciTrb evt = {};
      if (submitCmd(0, 0, 23u << 10, evt)) ++done;
      else break;
    }
    uint64_t dtNs = nowNs() - t0;
    if (dtNs == 0ULL) dtNs = 1ULL;
    IOLockUnlock(gUsbLock);
    const uint32_t elapsedUs = static_cast<uint32_t>(dtNs / 1000ULL);
    const uint32_t avgNs = done ? static_cast<uint32_t>(dtNs / done) : 0u;
    if (done == iters) {
      gNoopDmaPasses += done;
      gLastTrbIters  = done;
      gLastTrbAvgNs  = avgNs;
    }
    req->completed    = done;
    req->elapsed_us   = elapsedUs ? elapsedUs : 1u;
    req->avg_rtt_ns   = avgNs;
    req->trbs_per_sec = static_cast<uint32_t>((static_cast<uint64_t>(done) * 1000000000ULL) / dtNs);
    return (done == iters) ? 0 : 5;
  }
  if (cmd == FIREFLY_USB_IOC_TEST_EXT_DISK) {
    uint32_t *op = reinterpret_cast<uint32_t *>(data);
    if (*op != 0u) {
      if (!gTestExtDiskHandle) {
        if (!gTestExtDiskMem) {
          gTestExtDiskMem = static_cast<uint8_t *>(IOMallocData(kTestExtDiskBlocks * 512u));
          if (gTestExtDiskMem) bzero(gTestExtDiskMem, kTestExtDiskBlocks * 512u);
        }
        if (!gTestExtDiskMem) return 12;
        gTestExtDiskHandle = firefly_ext_block_attach("Firefly ExtTestDisk", 512u, kTestExtDiskBlocks,
                                                      true, true, testExtDiskIo, nullptr);
      }
      *op = gTestExtDiskHandle ? 1u : 0u;
      return gTestExtDiskHandle ? 0 : 5;
    } else {
      if (gTestExtDiskHandle) {
        void *h = gTestExtDiskHandle;
        gTestExtDiskHandle = nullptr;
        firefly_ext_block_detach(h);
      }
      if (gTestExtDiskMem) {
        IOFreeData(gTestExtDiskMem, kTestExtDiskBlocks * 512u);
        gTestExtDiskMem = nullptr;
      }
      *op = 0u;
      return 0;
    }
  }
  return 25;
}

const struct cdevsw FF_KCONST gUsbDiskCdevsw = {
  usbDiskOpenClose, usbDiskOpenClose, usbDiskRead, usbStubWrite,
  usbCtrlIoctl, usbStubStop, usbStubReset, nullptr,
  usbStubSelect, usbStubMmap, usbStubStrategy, nullptr, nullptr, 0
};

void usbHostWorkerMain(void *, wait_result_t) {
  strlcpy(gProductStr, kUsbStrNone, sizeof(gProductStr));
  gUsbLock = IOLockAlloc();
  gXhci = reinterpret_cast<volatile uint32_t *>(ml_io_map(kXhciPhys, 0x10000));
  gDmaVirt = firefly_alloc_low4g_dma(kUsbDmaSize, 0x000000fffffff000ULL, &gDmaBus);
  if (!gUsbLock || !gXhci || !gDmaVirt) {
    printf(kUsbStrMapFail);
    thread_terminate(current_thread());
    return;
  }

  initComboPhy2Usb3();
  if (initDwc3HostCore() && initXhciOperational()) {
    __atomic_store_n(&gXhciReady, 1u, __ATOMIC_RELEASE);
  }
  updateUsbCtrlMask();

  printf(kUsbStrReady, gCtrlMask, gXhciReady, gSnpsId, gHciVer, gNoopDmaPasses,
         gEhci0Ready, gOhci0Ready, gOhci0Rev, (gEhci1CfgFlag == 0u ? 1u : 0u), gOhci1Ready, gOhci1Control);

  uint32_t portCheckMs = 500;
  for (;;) {
    void *toAttachBlocks = nullptr;
    uint64_t attachCnt = 0;
    uint32_t attachBlkSz = 512;
    char attachName[40] = {};
    void *toDetachHandle = nullptr;
    bool hidActive = false;

    if (__atomic_load_n(&gXhciReady, __ATOMIC_ACQUIRE)) {
      IOLockLock(gUsbLock);
      if (gActiveSlot) {
        if (gHidKbdDci || gHidMouseDci) {
          pollXhciHidEventsLocked();
          hidActive = true;
        }
        if (portCheckMs >= 250) {
          portCheckMs = 0;
          const uint32_t poff = gCapLen + 0x400 + (gActivePort - 1u) * 0x10;
          if ((rd32(gXhci, poff) & 1u) == 0) {
            printf(kUsbStrDisc, gActivePort);
            disableXhciSlotLocked(gActiveSlot);
            gActiveSlot = 0; gActivePort = 0; gActiveVid = 0; gActivePid = 0; gMscBlocks = 0;
            gBulkInDci = 0; gBulkOutDci = 0;
            gHidKbdDci = 0; gHidMouseDci = 0; gHidKbdArmed = false; gHidMouseArmed = false;
            hidActive = false;
            strlcpy(gProductStr, kUsbStrNone, sizeof(gProductStr));
            if (gUsbBlockHandle) {
              toDetachHandle = gUsbBlockHandle;
              gUsbBlockHandle = nullptr;
            }
          }
        }
      } else if (portCheckMs >= 500) {
        portCheckMs = 0;
        for (uint32_t p = 0; p < gMaxPorts; ++p) {
          tryEnumerateXhciPort(p);
          if (gActiveSlot) break;
        }
        if (gMscBlocks > 0 && !gUsbBlockHandle) {
          attachCnt = gMscBlocks;
          attachBlkSz = gMscBlockSize;
          strlcpy(attachName, gProductStr[0] ? gProductStr : "Firefly USB Storage", sizeof(attachName));
          toAttachBlocks = reinterpret_cast<void *>(1);
        }
        if (gHidKbdDci || gHidMouseDci) {
          pollXhciHidEventsLocked();
          hidActive = true;
        }
      }
      IOLockUnlock(gUsbLock);
    }
    // Always attach/detach IOBlockStorageDevice OUTSIDE gUsbLock to avoid lock recursion during partition probing
    if (toDetachHandle) {
      firefly_ext_block_detach(toDetachHandle);
    }
    if (toAttachBlocks) {
      void *h = firefly_ext_block_attach(attachName, attachBlkSz, attachCnt, true, true, usbMscBlockIo, nullptr);
      IOLockLock(gUsbLock);
      if (gActiveSlot && gMscBlocks > 0) gUsbBlockHandle = h;
      else toDetachHandle = h;
      IOLockUnlock(gUsbLock);
      if (toDetachHandle) firefly_ext_block_detach(toDetachHandle);
    }
    const uint32_t dt = hidActive ? 8u : 250u;
    IOSleep(dt);
    portCheckMs += dt;
  }
}

} // namespace

extern "C" void firefly_usb_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  int major = cdevsw_add(-1, &gUsbDiskCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0660, kUsbStrDiskDev);
    (void)devfs_make_node((major << 24) | 1, 0, 0, 0, 0666, kUsbStrCtrlDev);
  }
}

extern "C" void firefly_usb_host_start(void) {
  static bool started = false;
  if (started) return;
  unsigned disable = 0;
  if (PE_parse_boot_argn(kUsbStrBootArg, &disable, sizeof disable) && disable == 1) return;
  started = true;
  thread_t t = nullptr;
  if (kernel_thread_start(usbHostWorkerMain, nullptr, &t) == KERN_SUCCESS && t) {
    thread_set_thread_name(t, kUsbStrThName);
    thread_deallocate(t);
  }
}

extern "C" size_t firefly_usb_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  if (!gUsb2Inited && gUsbLock) {
    IOLockLock(gUsbLock);
    ensureUsb2HostControllersLocked();
    IOLockUnlock(gUsbLock);
  }
  if (!gProductStr[0]) strlcpy(gProductStr, kUsbStrNone, sizeof(gProductStr));
  uint32_t x0ps = (gXhci && gCapLen && gMaxPorts >= 1u) ? rd32(gXhci, gCapLen + 0x400u) : 0u;
  uint32_t x1ps = (gXhci && gCapLen && gMaxPorts >= 2u) ? rd32(gXhci, gCapLen + 0x410u) : 0u;
  uint32_t e0ps = 0u, e1ps = 0u;
  if (gEhci0) {
    uint32_t cap0 = rd32(gEhci0, 0x00u) & 0xffu;
    if (cap0 >= 0x10u && cap0 <= 0x40u) e0ps = rd32(gEhci0, cap0 + 0x44u);
  }
  if (gEhci1) {
    uint32_t cap1 = rd32(gEhci1, 0x00u) & 0xffu;
    if (cap1 >= 0x10u && cap1 <= 0x40u) e1ps = rd32(gEhci1, cap1 + 0x44u);
  }
  uint32_t o0ps = gOhci0 ? rd32(gOhci0, 0x54u) : 0u;
  uint32_t o1ps = gOhci1 ? rd32(gOhci1, 0x54u) : 0u;
  char e1x[88] = {};
  (void)firefly_ehci1_ext_format(e1x, sizeof(e1x));
  int n = snprintf(buf, cap, kUsbStrSysctl,
      gCtrlMask,
      __atomic_load_n(&gXhciReady, __ATOMIC_RELAXED), gSnpsId, gHciVer, gCtxSize, gMaxPorts, gNoopDmaPasses,
      __atomic_load_n(&gEhci0Ready, __ATOMIC_RELAXED), __atomic_load_n(&gEhci0Handoffs, __ATOMIC_RELAXED),
      gOhci0Ready, gOhci0Rev,
      gEhci1CfgFlag == 0 ? 1u : 0u,
      gOhci1Ready, gOhci1Control, gLastTrbAvgNs,
      gActivePort, gActiveSpeed, gActiveVid, gActivePid, gActiveClass,
      static_cast<unsigned long long>(gMscBlocks), gMscBlockSize,
      (gUsbBlockHandle || gTestExtDiskHandle) ? 1u : 0u,
      gHidKbdDci, gHidMouseDci, static_cast<unsigned long long>(gHidReports),
      x0ps, x1ps, e0ps, o0ps, e1ps, o1ps, e1x,
      gProductStr);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

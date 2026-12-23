// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Wireless.cpp: Bare-Metal macOS Sequoia 15.8.3 XNU Driver for Onboard
//                     Realtek RTL8821CU (0bda:c820) 802.11ac Wi-Fi + Bluetooth 4.2
//                     Lockless OHCI1 (0xfc8c0000) HcBulkHeadED (0x28) USB Engine
#include "Rk3588Wireless.h"
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <kern/clock.h>
#include <kern/task.h>
#include <kern/thread.h>
#include <pexpert/pexpert.h>
#include <sys/systm.h>

extern "C" {
struct proc;
struct uio;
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
typedef int64_t user_ssize_t;
typedef int64_t off_t;
int uiomove(const char *cp, int n, struct uio *uio);
user_ssize_t uio_resid(struct uio *a_uio);
off_t uio_offset(struct uio *a_uio);

}

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
extern "C" void firefly_cdev_sync_slot(uint32_t slot);
extern "C" unsigned long firefly_wireless_format(char *buf, unsigned long cap);

namespace {
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrDev[]   = "rkwireless";
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrBoot[]  = "firefly-no-wireless";
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrThrd[]  = "rk3588-wl-init";
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrReg[]   = "rk3588-wireless: /dev/rkwireless registered (major=%d, lazy OHCI1 HcBulkHeadED @ 0x30d00000 armed)\n";
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrFail[]  = "rk3588-wireless: failed to map OHCI1 @ 0xfc8c0000 or DMA carveout @ 0x30d00000\n";
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrProbe[] = "rk3588-wireless: RTL8821CU %04x:%04x @ OHCI1 addr=%u ifaces=%u bt_ep=[0x%02x,0x%02x,0x%02x] wl_ep=[in:0x%02x,out:%u:0x%02x/0x%02x]\n";
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrFmt[]   = "ready=%u usb=%04x:%04x@%u ifaces=%u ctrl=%u pipe=%u err=%u bt=[ready:%u,rom:%u,fw:0x%04x_%04x,bd:%02x:%02x:%02x:%02x:%02x:%02x,ble_adv:%u,rssi:%d] wifi=[ready:%u,chip:0x%x,mcufw:0x%04x,fw:v%u.%u,mac:%02x:%02x:%02x:%02x:%02x:%02x,xtal:0x%02x,therm:0x%02x]";

constexpr uint64_t kOhci1Phys       = 0xfc8c0000ULL;
constexpr uint32_t kOhciMmioSize    = 0x00001000u;
constexpr uint32_t kDmaPhysBase     = 0x30d00000u;
constexpr uint32_t kDmaPhysSize     = 0x00040000u; // 256 KiB WC carveout on kernel_map (0 B in g_io_map)

// DMA offsets inside 0x30d00000..0x30d3ffff
constexpr uint32_t kOffEd           = 0x00000u;
constexpr uint32_t kOffTd0          = 0x00100u;
constexpr uint32_t kOffTd1          = 0x00140u;
constexpr uint32_t kOffTd2          = 0x00180u;
constexpr uint32_t kOffTdDummy      = 0x001c0u;
constexpr uint32_t kOffSetupBuf     = 0x00200u;
constexpr uint32_t kOffDataBuf      = 0x04000u; // 16 KiB-aligned -> 8 KiB contiguous 2-page OHCI TD window!

// OHCI 1.0a registers (FireflyHid uses ONLY 0x20/0x24 + CLF bit 1; Rk3588Wireless uses ONLY 0x28/0x2c + BLF bit 2)
constexpr uint32_t kHcRevision        = 0x00u;
constexpr uint32_t kHcControl         = 0x04u;
constexpr uint32_t kHcCommandStatus   = 0x08u;
constexpr uint32_t kHcInterruptStatus = 0x0cu;
constexpr uint32_t kHcControlHeadED   = 0x20u;
constexpr uint32_t kHcControlCurrED   = 0x24u;
constexpr uint32_t kHcBulkHeadED      = 0x28u;
constexpr uint32_t kHcBulkCurrED      = 0x2cu;

constexpr uint8_t  kDefaultDevAddr  = 4u;
constexpr uint8_t  kDefaultEp0Mps   = 64u;

struct alignas(16) OhciEd {
  uint32_t info;
  uint32_t tailP;
  uint32_t headP;
  uint32_t nextED;
};

struct alignas(16) OhciTd {
  uint32_t info;
  uint32_t cbp;
  uint32_t nextTD;
  uint32_t be;
};

IOLock            *gMutex     = nullptr;
volatile uint32_t *gOhci1     = nullptr;
uint8_t           *gDmaVirt   = nullptr;
int                gDevMajor  = -1;
bool               gMapped    = false;
bool               gEnumerated = false;

uint8_t            gToggleIn[16]  = {};
uint8_t            gToggleOut[16] = {};
FireflyWlInfo      gInfo          = {};

inline uint32_t rd32(volatile uint32_t *base, uint32_t off) {
  uint32_t v = base[off / 4u];
  __asm__ volatile("dsb ld" ::: "memory");
  return v;
}

inline void wr32(volatile uint32_t *base, uint32_t off, uint32_t val) {
  __asm__ volatile("dsb st" ::: "memory");
  base[off / 4u] = val;
  __asm__ volatile("dsb sy" ::: "memory");
}

void dmaCleanInv(void *virt, size_t bytes) {
  uint64_t ctr = 0;
  __asm__ volatile("mrs %0, ctr_el0" : "=r"(ctr));
  const uintptr_t line = static_cast<uintptr_t>(4u) << ((ctr >> 16) & 15u);
  const uintptr_t end = reinterpret_cast<uintptr_t>(virt) + bytes;
  __asm__ volatile("dsb sy" ::: "memory");
  for (uintptr_t a = reinterpret_cast<uintptr_t>(virt) & ~(line - 1u); a < end; a += line) {
    __asm__ volatile("dc civac, %0" ::"r"(a) : "memory");
  }
  __asm__ volatile("dsb sy" ::: "memory");
}

vm_offset_t mapPhysKernelVa(uint64_t phys, uint32_t size, IOOptionBits cacheMode) {
  IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(
      static_cast<IOPhysicalAddress>(phys), size, kIODirectionInOut);
  if (!md) return 0;
  IOMemoryMap *mm = md->createMappingInTask(kernel_task, 0, kIOMapAnywhere | cacheMode);
  if (!mm) {
    md->release();
    return 0;
  }
  // Retain mapping intentionally for driver lifetime (0 B in g_io_map)
  return static_cast<vm_offset_t>(mm->getVirtualAddress());
}

void resetAllTogglesLocked() {
  for (int i = 0; i < 16; ++i) {
    gToggleIn[i] = 0;
    gToggleOut[i] = 0;
  }
}

bool ensureMappedLocked() {
  if (gMapped) return true;
  vm_offset_t ohciVa = mapPhysKernelVa(kOhci1Phys, kOhciMmioSize, kIOMapInhibitCache);
  vm_offset_t dmaVa  = mapPhysKernelVa(kDmaPhysBase, kDmaPhysSize, kIOMapWriteCombineCache);
  if (!ohciVa || !dmaVa) {
    printf(kWlStrFail);
    return false;
  }
  gOhci1   = reinterpret_cast<volatile uint32_t *>(ohciVa);
  gDmaVirt = reinterpret_cast<uint8_t *>(dmaVa);
  for (uint32_t o = 0; o < 0x8000u; o += 8u) {
    *reinterpret_cast<uint64_t *>(gDmaVirt + o) = 0ULL;
  }
  dmaCleanInv(gDmaVirt, 0x8000u);

  gInfo.magic         = FIREFLY_WL_MAGIC;
  gInfo.dma_phys_base = kDmaPhysBase;
  gInfo.dma_phys_size = kDmaPhysSize;
  gInfo.usb_addr      = kDefaultDevAddr;
  gInfo.ep0_mps       = kDefaultEp0Mps;
  gInfo.bt_best_rssi_dbm = -127;
  gMapped = true;
  return true;
}

// Spec-compliant OHCI 1.0a (§5.2.7.1.2) HcBulkHeadED runner coexisting with FireflyHid:
//   - Yields while FireflyHid's HcControlHeadED/CurrED is active (~1 ms every 250 ms)
//   - Stops Bulk list in strict OHCI order: set ED.sKip -> clear BLE -> wait next SOF (SF) -> zero Head/CurrED
void waitOhciSofLocked() {
  wr32(gOhci1, kHcInterruptStatus, (1u << 2)); // W1C StartOfFrame
  for (int s = 0; s < 50; ++s) {
    if ((rd32(gOhci1, kHcInterruptStatus) & (1u << 2)) != 0u) break;
    IODelay(25);
  }
}

void stopBulkListLocked(OhciEd *ed, bool wasDone) {
  // OHCI 1.0a §6.4.2.5 fastpath: if transfer retired cleanly (headP == tailP) and HC already
  // advanced HcBulkCurrentED to 0 (end of list), no active Bulk TD remains -> skip 1ms SOF wait!
  const bool hwIdle = wasDone && (rd32(gOhci1, kHcBulkCurrED) == 0u);
  if (!hwIdle && ed) {
    ed->info |= (1u << 14); // sKip bit: prevent HC from fetching any further TDs on this ED
    dmaCleanInv(ed, sizeof(OhciEd));
  }
  for (int w = 0; w < 40; ++w) {
    uint32_t ctrl = rd32(gOhci1, kHcControl);
    if (ctrl == 0x80u) {
      IODelay(50);
      continue;
    }
    if ((ctrl & (1u << 5)) != 0u) {
      wr32(gOhci1, kHcControl, ctrl & ~(1u << 5));
    }
    break;
  }
  if (!hwIdle) {
    // MUST wait for Start-of-Frame AFTER clearing BLE before modifying HcBulkHeadED/HcBulkCurrED!
    waitOhciSofLocked();
    if (!wasDone) IODelay(50);
  }
  wr32(gOhci1, kHcBulkHeadED, 0u);
  wr32(gOhci1, kHcBulkCurrED, 0u);
}

bool runBulkHeadEdLocked(OhciEd *ed, uint32_t edPhys, uint32_t timeoutMs) {
  if (timeoutMs == 0u) timeoutMs = 1u;
  if (timeoutMs > 5000u) timeoutMs = 5000u;

  // Wait up to 2.5s if OHCI1 is not yet in Operational state at early boot
  for (int w = 0; w < 250; ++w) {
    if ((rd32(gOhci1, kHcControl) & 0xc0u) == 0x80u) break;
    IOSleep(10);
  }
  if ((rd32(gOhci1, kHcControl) & 0xc0u) != 0x80u) return false;

  // Yield briefly while FireflyHid's OHCI1 Hub/HID Control list is executing (~0.5-1 ms / 250 ms)
  for (int w = 0; w < 150; ++w) {
    uint32_t ctrl = rd32(gOhci1, kHcControl);
    if ((ctrl & 0xd0u) == 0x90u &&
        rd32(gOhci1, kHcControlHeadED) == 0u &&
        rd32(gOhci1, kHcControlCurrED) == 0u) {
      break;
    }
    IODelay(100);
  }

  wr32(gOhci1, kHcBulkCurrED, 0u);
  wr32(gOhci1, kHcBulkHeadED, edPhys);
  if (rd32(gOhci1, kHcControl) == 0x90u) {
    wr32(gOhci1, kHcControl, 0xb0u); // Operational | BLE | CLE
  }
  if ((rd32(gOhci1, kHcControl) & 0xe0u) == 0xa0u) {
    wr32(gOhci1, kHcCommandStatus, (1u << 2)); // BulkListFilled (W1S)
  }

  bool done = false;
  const uint32_t fastTicks = (timeoutMs < 2u ? timeoutMs : 2u) * 20u;
  for (uint32_t t = 0; t < fastTicks; ++t) {
    IODelay(50);
    dmaCleanInv(ed, sizeof(OhciEd));
    const uint32_t hp = ed->headP;
    if ((hp & ~0xfu) == ed->tailP) { done = true; break; }
    if ((hp & 1u) != 0u) break;
    if (rd32(gOhci1, kHcControl) == 0x90u) {
      wr32(gOhci1, kHcControl, 0xb0u);
      wr32(gOhci1, kHcCommandStatus, (1u << 2));
    }
  }
  if (!done && (ed->headP & 1u) == 0u && timeoutMs > 2u) {
    const uint32_t sleepMs = timeoutMs - 2u;
    for (uint32_t m = 0; m < sleepMs; ++m) {
      IOSleep(1);
      dmaCleanInv(ed, sizeof(OhciEd));
      const uint32_t hp = ed->headP;
      if ((hp & ~0xfu) == ed->tailP) { done = true; break; }
      if ((hp & 1u) != 0u) break;
      if (rd32(gOhci1, kHcControl) == 0x90u) {
        wr32(gOhci1, kHcControl, 0xb0u);
        wr32(gOhci1, kHcCommandStatus, (1u << 2));
      }
    }
  }

  stopBulkListLocked(ed, done);
  dmaCleanInv(ed, sizeof(OhciEd));
  if ((ed->headP & ~0xfu) == ed->tailP) {
    done = true;
  }
  return done;
}

int doControlXferLocked(uint8_t addr, uint8_t mps, const uint8_t setup[8],
                        uint8_t *data, uint16_t len, uint32_t timeoutMs,
                        uint16_t *actualOut, uint32_t *ccOut) {
  if (len > FIREFLY_WL_MAX_CTRL_BYTES) return 22; // EINVAL
  if (!ensureMappedLocked()) return 6;            // ENXIO
  if (addr == 0u) addr = gInfo.usb_addr ? gInfo.usb_addr : kDefaultDevAddr;
  if (mps == 0u)  mps  = gInfo.ep0_mps  ? gInfo.ep0_mps  : kDefaultEp0Mps;
  if (timeoutMs == 0u) timeoutMs = 500u;

  const bool dirIn = (setup[0] & 0x80u) != 0u;
  auto *ed    = reinterpret_cast<OhciEd *>(gDmaVirt + kOffEd);
  auto *td0   = reinterpret_cast<OhciTd *>(gDmaVirt + kOffTd0);
  auto *td1   = reinterpret_cast<OhciTd *>(gDmaVirt + kOffTd1);
  auto *td2   = reinterpret_cast<OhciTd *>(gDmaVirt + kOffTd2);
  auto *tdDum = reinterpret_cast<OhciTd *>(gDmaVirt + kOffTdDummy);

  for (int i = 0; i < 8; ++i) gDmaVirt[kOffSetupBuf + i] = setup[i];
  dmaCleanInv(gDmaVirt + kOffSetupBuf, 64u);

  if (len > 0u) {
    if (!dirIn && data) {
      for (uint16_t i = 0; i < len; ++i) gDmaVirt[kOffDataBuf + i] = data[i];
    } else {
      for (uint16_t i = 0; i < len; ++i) gDmaVirt[kOffDataBuf + i] = 0u;
    }
    dmaCleanInv(gDmaVirt + kOffDataBuf, len);
  }

  tdDum->info = 0u; tdDum->cbp = 0u; tdDum->nextTD = 0u; tdDum->be = 0u;

  td0->info   = (0xfu << 28) | (2u << 24) | (0u << 19) | (1u << 18); // SETUP, DATA0
  td0->cbp    = kDmaPhysBase + kOffSetupBuf;
  td0->be     = kDmaPhysBase + kOffSetupBuf + 7u;
  td0->nextTD = (len > 0u) ? (kDmaPhysBase + kOffTd1) : (kDmaPhysBase + kOffTd2);

  if (len > 0u) {
    const uint32_t pid = dirIn ? (2u << 19) : (1u << 19);
    td1->info   = (0xfu << 28) | (3u << 24) | pid | (1u << 18); // DATA1 + bufferRounding
    td1->cbp    = kDmaPhysBase + kOffDataBuf;
    td1->be     = kDmaPhysBase + kOffDataBuf + len - 1u;
    td1->nextTD = kDmaPhysBase + kOffTd2;
  } else {
    td1->info = 0u; td1->cbp = 0u; td1->nextTD = 0u; td1->be = 0u;
  }

  const uint32_t stPid = (len > 0u && dirIn) ? (1u << 19) : (2u << 19);
  td2->info   = (0xfu << 28) | (3u << 24) | stPid; // Status stage, DATA1
  td2->cbp    = 0u;
  td2->be     = 0u;
  td2->nextTD = kDmaPhysBase + kOffTdDummy;

  ed->info   = (static_cast<uint32_t>(mps) << 16) | (static_cast<uint32_t>(addr) & 0x7fu);
  ed->tailP  = kDmaPhysBase + kOffTdDummy;
  ed->headP  = kDmaPhysBase + kOffTd0;
  ed->nextED = 0u;

  dmaCleanInv(gDmaVirt + kOffEd, 0x240u);
  const bool ok = runBulkHeadEdLocked(ed, kDmaPhysBase + kOffEd, timeoutMs);
  dmaCleanInv(gDmaVirt + kOffTd0, 0x100u);

  uint32_t cc = (td2->info >> 28) & 0xfu;
  if (!ok) {
    uint32_t cc0 = (td0->info >> 28) & 0xfu;
    uint32_t cc1 = (len > 0u) ? ((td1->info >> 28) & 0xfu) : 0u;
    if (cc0 != 0u) cc = cc0;
    else if (len > 0u && cc1 != 0u && cc1 != 9u) cc = cc1;
    else if (cc == 0u) cc = 0xfu;
  }
  if (ccOut) *ccOut = cc;

  uint16_t actual = 0u;
  if (ok) {
    if (len > 0u) {
      actual = (td1->cbp == 0u) ? len : static_cast<uint16_t>(td1->cbp - (kDmaPhysBase + kOffDataBuf));
      if (actual > len) actual = len;
      if (dirIn && data && actual > 0u) {
        dmaCleanInv(gDmaVirt + kOffDataBuf, actual);
        for (uint16_t i = 0; i < actual; ++i) data[i] = gDmaVirt[kOffDataBuf + i];
      }
    }
    // Reset endpoint data toggles on SET_CONFIGURATION or CLEAR_FEATURE(ENDPOINT_HALT)
    if (setup[0] == 0x00u && setup[1] == 0x09u) {
      resetAllTogglesLocked();
      gInfo.cfg_value = setup[2];
    } else if (setup[0] == 0x02u && setup[1] == 0x01u && setup[2] == 0x00u) {
      const uint8_t ep = setup[4];
      if ((ep & 0x80u) != 0u) gToggleIn[ep & 0x0fu] = 0u;
      else                    gToggleOut[ep & 0x0fu] = 0u;
    }
    __atomic_fetch_add(&gInfo.ctrl_xfers, 1u, __ATOMIC_RELAXED);
  } else {
    __atomic_fetch_add(&gInfo.xfer_errors, 1u, __ATOMIC_RELAXED);
  }
  if (actualOut) *actualOut = actual;
  return ok ? 0 : 5; // EIO on USB error
}

int doPipeXferLocked(uint8_t addr, uint8_t epAddr, uint16_t mps,
                     uint8_t *data, uint16_t len, uint32_t timeoutMs,
                     uint16_t *actualOut, uint32_t *ccOut) {
  if (len > FIREFLY_WL_MAX_PIPE_BYTES) return 22;
  const uint8_t epNum = epAddr & 0x0fu;
  if (epNum == 0u) return 22;
  if (!ensureMappedLocked()) return 6;

  if (addr == 0u) addr = gInfo.usb_addr ? gInfo.usb_addr : kDefaultDevAddr;
  const bool dirIn = (epAddr & 0x80u) != 0u;
  if (mps == 0u) mps = (epAddr == gInfo.bt_evt_ep && gInfo.bt_evt_mps) ? gInfo.bt_evt_mps : 64u;
  if (timeoutMs == 0u) timeoutMs = 200u;

  auto *ed    = reinterpret_cast<OhciEd *>(gDmaVirt + kOffEd);
  auto *td0   = reinterpret_cast<OhciTd *>(gDmaVirt + kOffTd0);
  auto *tdDum = reinterpret_cast<OhciTd *>(gDmaVirt + kOffTdDummy);

  if (len > 0u) {
    if (!dirIn && data) {
      for (uint16_t i = 0; i < len; ++i) gDmaVirt[kOffDataBuf + i] = data[i];
    } else {
      for (uint16_t i = 0; i < len; ++i) gDmaVirt[kOffDataBuf + i] = 0u;
    }
    dmaCleanInv(gDmaVirt + kOffDataBuf, len);
  }

  uint8_t &tog = dirIn ? gToggleIn[epNum] : gToggleOut[epNum];
  const uint32_t pid = dirIn ? (2u << 19) : (1u << 19);

  uint32_t cc = 0xfu;
  uint16_t actual = 0u;
  for (int attempt = 0; attempt < 2; ++attempt) {
    tdDum->info = 0u; tdDum->cbp = 0u; tdDum->nextTD = 0u; tdDum->be = 0u;
    td0->info   = (0xfu << 28) | (0u << 24) | pid | (dirIn ? (1u << 18) : 0u);
    td0->cbp    = (len > 0u) ? (kDmaPhysBase + kOffDataBuf) : 0u;
    td0->be     = (len > 0u) ? (kDmaPhysBase + kOffDataBuf + len - 1u) : 0u;
    td0->nextTD = kDmaPhysBase + kOffTdDummy;

    ed->info   = (static_cast<uint32_t>(mps) << 16) |
                 (static_cast<uint32_t>(epNum) << 7) |
                 (static_cast<uint32_t>(addr) & 0x7fu);
    ed->tailP  = kDmaPhysBase + kOffTdDummy;
    ed->headP  = (kDmaPhysBase + kOffTd0) | (tog ? 2u : 0u);
    ed->nextED = 0u;

    dmaCleanInv(gDmaVirt + kOffEd, 0x200u);
    const bool done = runBulkHeadEdLocked(ed, kDmaPhysBase + kOffEd, timeoutMs);
    dmaCleanInv(td0, sizeof(OhciTd));

    cc = (td0->info >> 28) & 0xfu;
    if (done && (cc == 0u || cc == 9u)) {
      tog = static_cast<uint8_t>((ed->headP >> 1) & 1u);
      if (len > 0u) {
        actual = (td0->cbp == 0u) ? len : static_cast<uint16_t>(td0->cbp - (kDmaPhysBase + kOffDataBuf));
        if (actual > len) actual = len;
        if (dirIn && data && actual > 0u) {
          dmaCleanInv(gDmaVirt + kOffDataBuf, actual);
          for (uint16_t i = 0; i < actual; ++i) data[i] = gDmaVirt[kOffDataBuf + i];
        }
      }
      if (ccOut) *ccOut = cc;
      if (actualOut) *actualOut = actual;
      __atomic_fetch_add(&gInfo.pipe_xfers, 1u, __ATOMIC_RELAXED);
      return 0;
    }

    if ((ed->headP & 1u) != 0u && cc == 3u) {
      tog ^= 1u; // DataToggleMismatch: resync and immediately retry once seamlessly
      if (attempt == 0) continue;
    } else if (td0->cbp > (kDmaPhysBase + kOffDataBuf) && td0->cbp <= (kDmaPhysBase + kOffDataBuf + len)) {
      // Partial packets transferred before NAK timeout: preserve OHCI toggleCarry & partial IN bytes
      tog = static_cast<uint8_t>((ed->headP >> 1) & 1u);
      actual = static_cast<uint16_t>(td0->cbp - (kDmaPhysBase + kOffDataBuf));
      if (dirIn && data && actual > 0u) {
        dmaCleanInv(gDmaVirt + kOffDataBuf, actual);
        for (uint16_t i = 0; i < actual; ++i) data[i] = gDmaVirt[kOffDataBuf + i];
      }
    }
    break;
  }

  if (ccOut) *ccOut = cc;
  if (actualOut) *actualOut = actual;
  if (cc != 0xfu) {
    __atomic_fetch_add(&gInfo.xfer_errors, 1u, __ATOMIC_RELAXED);
  }
  return (cc == 0xfu) ? 35 : 5; // EAGAIN (35) on pure NAK timeout, EIO (5) on bus error
}

void readUsbStringAsciiLocked(uint8_t idx, char *out, size_t cap) {
  if (!out || cap == 0u) return;
  out[0] = '\0';
  if (idx == 0u) return;
  uint8_t buf[128] = {};
  const uint8_t setup[8] = { 0x80u, 0x06u, idx, 0x03u, 0x09u, 0x04u, sizeof(buf), 0x00u };
  uint16_t act = 0u;
  uint32_t cc  = 0u;
  if (doControlXferLocked(gInfo.usb_addr, gInfo.ep0_mps, setup, buf, sizeof(buf), 300u, &act, &cc) != 0) return;
  if (act < 2u || buf[1] != 0x03u) return;
  const uint8_t dlen = (buf[0] < act) ? buf[0] : static_cast<uint8_t>(act);
  size_t pos = 0u;
  for (uint8_t o = 2u; o + 1u < dlen && pos + 1u < cap; o += 2u) {
    const uint8_t ch = buf[o];
    if (buf[o + 1u] == 0u && ch >= 0x20u && ch <= 0x7eu) {
      out[pos++] = static_cast<char>(ch);
    }
  }
  out[pos] = '\0';
}

bool probeDeviceDescriptorsLocked() {
  if (!ensureMappedLocked()) return false;
  gInfo.ohci_rev        = rd32(gOhci1, kHcRevision) & 0xffu;
  gInfo.ohci_hc_control = rd32(gOhci1, kHcControl);
  if (gEnumerated && gInfo.ready) return true;

  // Wait up to 3.5s on early boot if FireflyHid is still enumerating Hub 1a40:0101 -> addr=4
  uint8_t devDesc[18] = {};
  const uint8_t sDev[8] = { 0x80u, 0x06u, 0x00u, 0x01u, 0x00u, 0x00u, 18u, 0x00u };
  uint16_t act = 0u;
  uint32_t cc  = 0u;
  bool found = false;
  for (int attempt = 0; attempt < 15; ++attempt) {
    if (doControlXferLocked(kDefaultDevAddr, 64u, sDev, devDesc, 18u, 250u, &act, &cc) == 0 && act >= 18u) {
      found = true;
      break;
    }
    IOSleep(200);
  }
  if (!found) return false;

  gInfo.usb_addr   = kDefaultDevAddr;
  gInfo.ep0_mps    = devDesc[7] ? devDesc[7] : 64u;
  gInfo.usb_vid    = static_cast<uint16_t>(devDesc[8]  | (devDesc[9]  << 8));
  gInfo.usb_pid    = static_cast<uint16_t>(devDesc[10] | (devDesc[11] << 8));
  gInfo.bcd_device = static_cast<uint16_t>(devDesc[12] | (devDesc[13] << 8));

  readUsbStringAsciiLocked(devDesc[14], gInfo.usb_manufacturer, sizeof(gInfo.usb_manufacturer));
  readUsbStringAsciiLocked(devDesc[15], gInfo.usb_product,      sizeof(gInfo.usb_product));
  readUsbStringAsciiLocked(devDesc[16], gInfo.usb_serial,       sizeof(gInfo.usb_serial));

  uint8_t cfgHdr[9] = {};
  const uint8_t sCfg9[8] = { 0x80u, 0x06u, 0x00u, 0x02u, 0x00u, 0x00u, 9u, 0x00u };
  if (doControlXferLocked(gInfo.usb_addr, gInfo.ep0_mps, sCfg9, cfgHdr, 9u, 300u, &act, &cc) != 0 || act < 9u) {
    return false;
  }
  uint16_t totLen = static_cast<uint16_t>(cfgHdr[2] | (cfgHdr[3] << 8));
  if (totLen > 512u) totLen = 512u;
  uint8_t cfg[512] = {};
  const uint8_t sCfg[8] = {
    0x80u, 0x06u, 0x00u, 0x02u, 0x00u, 0x00u,
    static_cast<uint8_t>(totLen & 0xffu), static_cast<uint8_t>(totLen >> 8)
  };
  if (doControlXferLocked(gInfo.usb_addr, gInfo.ep0_mps, sCfg, cfg, totLen, 500u, &act, &cc) != 0 || act < 9u) {
    return false;
  }

  const uint8_t cfgVal  = cfg[5] ? cfg[5] : 1u;
  gInfo.num_interfaces  = cfg[4];
  gInfo.wl_bulk_out_cnt = 0u;

  uint8_t curIf = 0xffu, curAlt = 0u, curClass = 0u;
  for (uint16_t o = 0u; o + 2u <= act; ) {
    const uint8_t dlen  = cfg[o];
    const uint8_t dtype = cfg[o + 1u];
    if (dlen < 2u || o + dlen > act) break;
    if (dtype == 0x04u && dlen >= 9u) {
      curIf    = cfg[o + 2u];
      curAlt   = cfg[o + 3u];
      curClass = cfg[o + 5u];
    } else if (dtype == 0x05u && dlen >= 7u && curAlt == 0u) {
      const uint8_t  ep   = cfg[o + 2u];
      const uint8_t  attr = cfg[o + 3u] & 0x03u;
      const uint16_t emps = static_cast<uint16_t>(cfg[o + 4u] | (cfg[o + 5u] << 8));
      if (curClass == 0xe0u || curIf == 0u) {
        if (attr == 0x03u && (ep & 0x80u) != 0u) {
          gInfo.bt_evt_ep  = ep;
          gInfo.bt_evt_mps = static_cast<uint8_t>(emps ? emps : 16u);
        } else if (attr == 0x02u) {
          if ((ep & 0x80u) != 0u) gInfo.bt_acl_in_ep  = ep;
          else                    gInfo.bt_acl_out_ep = ep;
        }
      } else if (curClass == 0xffu || curIf == 2u) {
        if (attr == 0x02u) {
          if ((ep & 0x80u) != 0u) {
            if (!gInfo.wl_bulk_in_ep) gInfo.wl_bulk_in_ep = ep;
          } else if (gInfo.wl_bulk_out_cnt < 4u) {
            gInfo.wl_bulk_out_ep[gInfo.wl_bulk_out_cnt++] = ep;
          }
        }
      }
    }
    o += dlen;
  }

  // Activate USB Configuration 1 once (FireflyHid intentionally skipped SET_CONFIGURATION on non-HID devices)
  uint8_t curCfg = 0u;
  const uint8_t sGetCfg[8] = { 0x80u, 0x08u, 0x00u, 0x00u, 0x00u, 0x00u, 1u, 0x00u };
  (void)doControlXferLocked(gInfo.usb_addr, gInfo.ep0_mps, sGetCfg, &curCfg, 1u, 250u, &act, &cc);
  if (curCfg != cfgVal) {
    const uint8_t sSetCfg[8] = { 0x00u, 0x09u, cfgVal, 0x00u, 0x00u, 0x00u, 0u, 0x00u };
    (void)doControlXferLocked(gInfo.usb_addr, gInfo.ep0_mps, sSetCfg, nullptr, 0u, 500u, &act, &cc);
    IOSleep(20);
  }
  gInfo.cfg_value = cfgVal;
  gInfo.ready     = 1u;
  gEnumerated     = true;
  printf(kWlStrProbe, gInfo.usb_vid, gInfo.usb_pid, gInfo.usb_addr, gInfo.num_interfaces,
         gInfo.bt_evt_ep, gInfo.bt_acl_in_ep, gInfo.bt_acl_out_ep,
         gInfo.wl_bulk_in_ep, gInfo.wl_bulk_out_cnt,
         gInfo.wl_bulk_out_ep[0], gInfo.wl_bulk_out_ep[1]);
  return true;
}

int rkwlOpenClose(dev_t, int, int, struct proc *) { return 0; }
int rkwlRead(dev_t, struct uio *uio, int) {
  if (!uio) return 22;
  char kbuf[768];
  unsigned long len = firefly_wireless_format(kbuf, sizeof(kbuf) - 2u);
  kbuf[len++] = 0x0a; kbuf[len] = 0;
  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<unsigned long>(off) >= len) return 0;
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  const unsigned long avail = len - static_cast<unsigned long>(off);
  const int chunk = (static_cast<unsigned long>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail);
  return uiomove(kbuf + off, chunk, uio);
}
int rkwlWrite(dev_t, struct uio *uio, int) {
  if (!uio) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 4096) return 22;
  char sink[256];
  while (resid > 0) {
    const int step = (resid > static_cast<user_ssize_t>(sizeof(sink))) ? static_cast<int>(sizeof(sink)) : static_cast<int>(resid);
    int err = uiomove(sink, step, uio);
    if (err) return err;
    resid -= step;
  }
  firefly_cdev_sync_slot(10u);
  return 0;
}
int rkwlStubStop(void *, int) { return 0; }
int rkwlStubReset(int) { return 0; }
int rkwlStubSelect(dev_t, int, void *, struct proc *) { return 1; }
int rkwlStubMmap(dev_t, int64_t off, int prot) { return firefly_cdev_mmap_slot(10u, off, prot); }
void rkwlStubStrategy(void *) {}

int rkwlIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gMutex) return 6;
  if (cmd == FIREFLY_WL_IOC_INFO) {
    auto *out = reinterpret_cast<FireflyWlInfo *>(data);
    if (!out) return 22;
    IOLockLock(gMutex);
    (void)probeDeviceDescriptorsLocked();
    if (gOhci1) gInfo.ohci_hc_control = rd32(gOhci1, kHcControl);
    *out = gInfo;
    IOLockUnlock(gMutex);
    return 0;
  }
  if (cmd == FIREFLY_WL_IOC_CTRL) {
    auto *req = reinterpret_cast<FireflyWlCtrlReq *>(data);
    if (!req || req->len > FIREFLY_WL_MAX_CTRL_BYTES) return 22;
    IOLockLock(gMutex);
    if (!gEnumerated) (void)probeDeviceDescriptorsLocked();
    uint16_t act = 0u;
    uint32_t cc  = 0xfu;
    int rc = doControlXferLocked(req->addr, req->mps, req->setup, req->data, req->len, req->timeout_ms, &act, &cc);
    req->actual_len = act;
    req->ohci_cc    = cc;
    IOLockUnlock(gMutex);
    return rc;
  }
  if (cmd == FIREFLY_WL_IOC_PIPE) {
    auto *req = reinterpret_cast<FireflyWlPipeReq *>(data);
    if (!req || req->len > FIREFLY_WL_MAX_PIPE_BYTES) return 22;
    IOLockLock(gMutex);
    if (!gEnumerated) (void)probeDeviceDescriptorsLocked();
    uint16_t act = 0u;
    uint32_t cc  = 0xfu;
    int rc = doPipeXferLocked(req->addr, req->ep, req->mps, req->data, req->len, req->timeout_ms, &act, &cc);
    req->actual_len = act;
    req->ohci_cc    = cc;
    IOLockUnlock(gMutex);
    return rc;
  }
  if (cmd == FIREFLY_WL_IOC_SET_STATE) {
    auto *st = reinterpret_cast<const FireflyWlStateUpdate *>(data);
    if (!st) return 22;
    IOLockLock(gMutex);
    gInfo.bt_ready         = st->bt_ready;
    gInfo.bt_rom_ver       = st->bt_rom_ver;
    gInfo.bt_hci_rev       = st->bt_hci_rev;
    gInfo.bt_lmp_subver    = st->bt_lmp_subver;
    for (int i = 0; i < 6; ++i) gInfo.bt_bdaddr[i] = st->bt_bdaddr[i];
    gInfo.bt_ble_adv_cnt   = st->bt_ble_adv_cnt;
    gInfo.bt_best_rssi_dbm = st->bt_best_rssi_dbm;
    gInfo.wl_ready         = st->wl_ready;
    gInfo.wl_xtal_cap      = st->wl_xtal_cap;
    gInfo.wl_thermal_meter = st->wl_thermal_meter;
    gInfo.wl_rfe_option    = st->wl_rfe_option;
    for (int i = 0; i < 6; ++i) gInfo.wl_mac_addr[i] = st->wl_mac_addr[i];
    gInfo.wl_mcufw_ctrl    = st->wl_mcufw_ctrl;
    gInfo.wl_sys_cfg1      = st->wl_sys_cfg1;
    gInfo.wl_fw_ver        = st->wl_fw_ver;
    gInfo.wl_fw_subver     = st->wl_fw_subver;
    IOLockUnlock(gMutex);
    return 0;
  }
  if (cmd == FIREFLY_WL_IOC_RESET_TOG) {
    IOLockLock(gMutex);
    resetAllTogglesLocked();
    IOLockUnlock(gMutex);
    return 0;
  }
  return 25; // ENOTTY
}

const struct cdevsw __attribute__((section("__DATA_CONST,__const"))) gRkwlCdevsw = {
  rkwlOpenClose, rkwlOpenClose, rkwlRead, rkwlWrite,
  rkwlIoctl, rkwlStubStop, rkwlStubReset, nullptr,
  rkwlStubSelect, rkwlStubMmap, rkwlStubStrategy, nullptr, nullptr, 0
};

void wlInitMain(void *, wait_result_t) {
  IOSleep(5000);
  if (!gMutex) gMutex = IOLockAlloc();
  firefly_wireless_register_dev();
  printf(kWlStrReg, gDevMajor);
  thread_terminate(current_thread());
}

} // namespace

extern "C" void firefly_wireless_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gMutex) gMutex = IOLockAlloc();
  int major = cdevsw_add(-34, &gRkwlCdevsw);
  if (major < 0) major = cdevsw_add(-1, &gRkwlCdevsw);
  if (major >= 0) {
    gDevMajor = major;
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kWlStrDev);
  }
}

extern "C" void firefly_wireless_start(void) {
  static bool started = false;
  if (started) return;
  unsigned disable = 0;
  if (PE_parse_boot_argn(kWlStrBoot, &disable, sizeof(disable)) && disable == 1u) return;
  started = true;
  thread_t t = nullptr;
  if (kernel_thread_start(wlInitMain, nullptr, &t) == KERN_SUCCESS && t) {
    thread_set_thread_name(t, kWlStrThrd);
    thread_deallocate(t);
  }
}

extern "C" unsigned long firefly_wireless_format(char *buf, unsigned long cap) {
  if (!buf || cap < 64u) return 0u;
  int n = snprintf(
      buf, cap, kWlStrFmt,
      gInfo.ready, gInfo.usb_vid, gInfo.usb_pid, gInfo.usb_addr, gInfo.num_interfaces,
      __atomic_load_n(&gInfo.ctrl_xfers, __ATOMIC_RELAXED),
      __atomic_load_n(&gInfo.pipe_xfers, __ATOMIC_RELAXED),
      __atomic_load_n(&gInfo.xfer_errors, __ATOMIC_RELAXED),
      gInfo.bt_ready, gInfo.bt_rom_ver, gInfo.bt_hci_rev, gInfo.bt_lmp_subver,
      gInfo.bt_bdaddr[5], gInfo.bt_bdaddr[4], gInfo.bt_bdaddr[3],
      gInfo.bt_bdaddr[2], gInfo.bt_bdaddr[1], gInfo.bt_bdaddr[0],
      gInfo.bt_ble_adv_cnt, gInfo.bt_best_rssi_dbm,
      gInfo.wl_ready, (gInfo.wl_sys_cfg1 != 0u) ? 0x8821cu : 0u,
      gInfo.wl_mcufw_ctrl, gInfo.wl_fw_ver, gInfo.wl_fw_subver,
      gInfo.wl_mac_addr[0], gInfo.wl_mac_addr[1], gInfo.wl_mac_addr[2],
      gInfo.wl_mac_addr[3], gInfo.wl_mac_addr[4], gInfo.wl_mac_addr[5],
      gInfo.wl_xtal_cap, gInfo.wl_thermal_meter);
  if (n < 0) return 0u;
  return static_cast<unsigned long>(n) < cap ? static_cast<unsigned long>(n) : (cap - 1u);
}

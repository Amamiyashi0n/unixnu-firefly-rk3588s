// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// FireflyHid: Native macOS Sequoia 15.8.3 IOHIDDevice subclass for Firefly ROC-RK3588S-PC
//   1. Exposes 3-in-1 HID descriptor (Boot Keyboard + Relative Mouse + Absolute Pointer)
//   2. Registers /dev/firefly_hid BSD char device for direct userspace/ADB HID injection
//   3. Polls RK3588S OHCI0 (0xfc840000) & OHCI1 (0xfc8c0000) USB Host ports for physical
//      USB Boot Keyboard / Mouse devices and forwards reports into IOHIDFamily.

#include "OriginalHidDeviceABI.h"
#include <IOKit/IOBufferMemoryDescriptor.h>
#include <IOKit/IOPlatformExpert.h>
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <kern/thread.h>
#include <pexpert/pexpert.h>
#include <stdint.h>
#include <string.h>

extern "C" {
vm_offset_t ml_io_map(vm_offset_t phys_addr, vm_size_t size);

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

// 3-in-1 HID Report Descriptor:
//   Report ID 1 (9 bytes total): Boot Keyboard [id=1, mod, rsv, k0..k5]
//   Report ID 2 (5 bytes total): Relative Mouse [id=2, buttons, dx, dy, wheel]
//   Report ID 3 (6 bytes total): Absolute Pointer [id=3, buttons, x_lo, x_hi, y_lo, y_hi] (0..32767)
static const uint8_t kHidReportDescriptor[] = {
  // ---- Report ID 1: Keyboard ----
  0x05, 0x01,       // Usage Page (Generic Desktop)
  0x09, 0x06,       // Usage (Keyboard)
  0xa1, 0x01,       // Collection (Application)
  0x85, 0x01,       //   Report ID (1)
  0x05, 0x07,       //   Usage Page (Keyboard/Keypad)
  0x19, 0xe0,       //   Usage Minimum (224)
  0x29, 0xe7,       //   Usage Maximum (231)
  0x15, 0x00,       //   Logical Minimum (0)
  0x25, 0x01,       //   Logical Maximum (1)
  0x75, 0x01,       //   Report Size (1)
  0x95, 0x08,       //   Report Count (8)
  0x81, 0x02,       //   Input (Data, Var, Abs) - Modifiers
  0x95, 0x01,       //   Report Count (1)
  0x75, 0x08,       //   Report Size (8)
  0x81, 0x01,       //   Input (Const) - Reserved
  0x95, 0x06,       //   Report Count (6)
  0x75, 0x08,       //   Report Size (8)
  0x15, 0x00,       //   Logical Minimum (0)
  0x26, 0xff, 0x00, //   Logical Maximum (255)
  0x05, 0x07,       //   Usage Page (Keyboard/Keypad)
  0x19, 0x00,       //   Usage Minimum (0)
  0x29, 0xff,       //   Usage Maximum (255)
  0x81, 0x00,       //   Input (Data, Array) - Keycodes
  0xc0,             // End Collection

  // ---- Report ID 2: Relative Mouse ----
  0x05, 0x01,       // Usage Page (Generic Desktop)
  0x09, 0x02,       // Usage (Mouse)
  0xa1, 0x01,       // Collection (Application)
  0x85, 0x02,       //   Report ID (2)
  0x09, 0x01,       //   Usage (Pointer)
  0xa1, 0x00,       //   Collection (Physical)
  0x05, 0x09,       //     Usage Page (Button)
  0x19, 0x01,       //     Usage Minimum (1)
  0x29, 0x03,       //     Usage Maximum (3)
  0x15, 0x00,       //     Logical Minimum (0)
  0x25, 0x01,       //     Logical Maximum (1)
  0x95, 0x03,       //     Report Count (3)
  0x75, 0x01,       //     Report Size (1)
  0x81, 0x02,       //     Input (Data, Var, Abs)
  0x95, 0x01,       //     Report Count (1)
  0x75, 0x05,       //     Report Size (5)
  0x81, 0x01,       //     Input (Const)
  0x05, 0x01,       //     Usage Page (Generic Desktop)
  0x09, 0x30,       //     Usage (X)
  0x09, 0x31,       //     Usage (Y)
  0x09, 0x38,       //     Usage (Wheel)
  0x15, 0x81,       //     Logical Minimum (-127)
  0x25, 0x7f,       //     Logical Maximum (127)
  0x75, 0x08,       //     Report Size (8)
  0x95, 0x03,       //     Report Count (3)
  0x81, 0x06,       //     Input (Data, Var, Rel)
  0xc0,             //   End Collection
  0xc0,             // End Collection

  // ---- Report ID 3: Absolute Pointer ----
  0x05, 0x01,       // Usage Page (Generic Desktop)
  0x09, 0x02,       // Usage (Mouse)
  0xa1, 0x01,       // Collection (Application)
  0x85, 0x03,       //   Report ID (3)
  0x09, 0x01,       //   Usage (Pointer)
  0xa1, 0x00,       //   Collection (Physical)
  0x05, 0x09,       //     Usage Page (Button)
  0x19, 0x01,       //     Usage Minimum (1)
  0x29, 0x03,       //     Usage Maximum (3)
  0x15, 0x00,       //     Logical Minimum (0)
  0x25, 0x01,       //     Logical Maximum (1)
  0x95, 0x03,       //     Report Count (3)
  0x75, 0x01,       //     Report Size (1)
  0x81, 0x02,       //     Input (Data, Var, Abs)
  0x95, 0x01,       //     Report Count (1)
  0x75, 0x05,       //     Report Size (5)
  0x81, 0x01,       //     Input (Const)
  0x05, 0x01,       //     Usage Page (Generic Desktop)
  0x09, 0x30,       //     Usage (X)
  0x09, 0x31,       //     Usage (Y)
  0x15, 0x00,       //     Logical Minimum (0)
  0x26, 0xff, 0x7f, //     Logical Maximum (32767)
  0x75, 0x10,       //     Report Size (16)
  0x95, 0x02,       //     Report Count (2)
  0x81, 0x02,       //     Input (Data, Var, Abs)
  0xc0,             //   End Collection
  0xc0              // End Collection
};

} // namespace

class FireflyHid : public IOHIDDevice {
  OSDeclareDefaultStructors(FireflyHid)
public:
  bool handleStart(IOService *provider) override;
  OSString *newTransportString() const override;
  OSString *newManufacturerString() const override;
  OSString *newProductString() const override;
  OSNumber *newVendorIDNumber() const override;
  OSNumber *newProductIDNumber() const override;
  OSNumber *newVersionNumber() const override;
  OSNumber *newPrimaryUsageNumber() const override;
  OSNumber *newPrimaryUsagePageNumber() const override;
  IOReturn newReportDescriptor(IOMemoryDescriptor **descriptor) const override;

  void dispatchReport(const uint8_t *data, size_t len);
};

OSDefineMetaClassAndStructors(FireflyHid, IOHIDDevice)

static FireflyHid *gHidDevice = nullptr;
static IOLock *gHidLock = nullptr;
static bool gHidDevRegistered = false;
static uint64_t gHidReportsSent = 0;

bool FireflyHid::handleStart(IOService *provider) {
  (void)provider;
  return true;
}

OSString *FireflyHid::newTransportString() const {
  return OSString::withCString("USB");
}

OSString *FireflyHid::newManufacturerString() const {
  return OSString::withCString("Firefly");
}

OSString *FireflyHid::newProductString() const {
  return OSString::withCString("Firefly RK3588S HID");
}

OSNumber *FireflyHid::newVendorIDNumber() const {
  return OSNumber::withNumber(0x2207ULL, 32);
}

OSNumber *FireflyHid::newProductIDNumber() const {
  return OSNumber::withNumber(0x0007ULL, 32);
}

OSNumber *FireflyHid::newVersionNumber() const {
  return OSNumber::withNumber(0x0100ULL, 32);
}

OSNumber *FireflyHid::newPrimaryUsageNumber() const {
  return OSNumber::withNumber(0x06ULL, 32); // Keyboard
}

OSNumber *FireflyHid::newPrimaryUsagePageNumber() const {
  return OSNumber::withNumber(0x01ULL, 32); // Generic Desktop
}

IOReturn FireflyHid::newReportDescriptor(IOMemoryDescriptor **descriptor) const {
  if (!descriptor) return kIOReturnBadArgument;
  IOBufferMemoryDescriptor *buf = IOBufferMemoryDescriptor::withBytes(
      kHidReportDescriptor, sizeof(kHidReportDescriptor), kIODirectionNone);
  if (!buf) return kIOReturnNoMemory;
  *descriptor = buf;
  return kIOReturnSuccess;
}

void FireflyHid::dispatchReport(const uint8_t *data, size_t len) {
  if (!data || len == 0 || len > 64) return;
  IOBufferMemoryDescriptor *desc = IOBufferMemoryDescriptor::withBytes(data, len, kIODirectionIn);
  if (!desc) return;
  IOHIDDevice::handleReport(desc, kIOHIDReportTypeInput, 0);
  desc->release();
  ++gHidReportsSent;
}

namespace {

// ---- /dev/firefly_hid BSD char device ----
int hidDevOpen(dev_t, int, int, struct proc *) { return 0; }
int hidDevClose(dev_t, int, int, struct proc *) { return 0; }

int hidDevRead(dev_t, struct uio *, int) { return 0; }

int hidDevWrite(dev_t, struct uio *uio, int) {
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 64) return 22; // EINVAL
  uint8_t buf[64];
  int err = uiomove(reinterpret_cast<const char *>(buf), static_cast<int>(resid), uio);
  if (err) return err;
  if (gHidDevice && gHidLock) {
    IOLockLock(gHidLock);
    gHidDevice->dispatchReport(buf, static_cast<size_t>(resid));
    IOLockUnlock(gHidLock);
  }
  return 0;
}

static const struct cdevsw gHidCdevsw = {
  hidDevOpen,
  hidDevClose,
  hidDevRead,
  hidDevWrite,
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

// ---- Minimal RK3588S OHCI0/1 USB 1.1 Host Poller for Physical Boot Keyboard/Mouse ----
constexpr uint64_t kOhciBases[2] = { 0xfc840000ULL, 0xfc8c0000ULL };
constexpr uint64_t kEhciBases[2] = { 0xfc800000ULL, 0xfc880000ULL };

constexpr uint32_t kHcRevision       = 0x00;
constexpr uint32_t kHcControl        = 0x04;
constexpr uint32_t kHcCommandStatus  = 0x08;
constexpr uint32_t kHcInterruptSts   = 0x0c;
constexpr uint32_t kHcInterruptDis   = 0x14;
constexpr uint32_t kHcHCCA           = 0x18;
constexpr uint32_t kHcControlHeadED  = 0x20;
constexpr uint32_t kHcControlCurrED  = 0x24;
constexpr uint32_t kHcFmInterval     = 0x34;
constexpr uint32_t kHcPeriodicStart  = 0x40;
constexpr uint32_t kHcRhDescriptorA  = 0x48;
constexpr uint32_t kHcRhStatus       = 0x50;
constexpr uint32_t kHcRhPortStatus0  = 0x54;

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

struct OhciCtrl {
  int id;
  volatile uint32_t *ohci;
  volatile uint32_t *ehci;
  IOBufferMemoryDescriptor *dmaMem;
  uint8_t *dmaVirt;
  uint32_t dmaBus;
  bool ready;
  bool devPresent;
  bool lowSpeed;
  uint8_t devAddr;
  uint8_t intEp;
  uint8_t intMps;
  uint8_t hidProto; // 1 = Keyboard, 2 = Mouse
  uint8_t toggle;
  uint8_t lastReport[8];
};

static OhciCtrl gOhci[2] = {};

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

// DMA offsets per OHCI controller (16 KiB each)
constexpr uint32_t kOhciDmaSize   = 16384;
constexpr uint32_t kOffHcca       = 0x0000; // 256B aligned
constexpr uint32_t kOffEd         = 0x0200; // 64B
constexpr uint32_t kOffTd0        = 0x0300; // Setup / Int
constexpr uint32_t kOffTd1        = 0x0340; // Data
constexpr uint32_t kOffTd2        = 0x0380; // Status
constexpr uint32_t kOffTdDummy    = 0x03c0; // Dummy tail
constexpr uint32_t kOffSetupBuf   = 0x0400; // 64B
constexpr uint32_t kOffDataBuf    = 0x0500; // 512B

bool ohciInitController(OhciCtrl &c, int id) {
  c.id = id;
  c.ohci = reinterpret_cast<volatile uint32_t *>(ml_io_map(kOhciBases[id], 0x1000));
  c.ehci = reinterpret_cast<volatile uint32_t *>(ml_io_map(kEhciBases[id], 0x1000));
  if (!c.ohci || !c.ehci) return false;

  // Clear EHCI CONFIGFLAG so LS/FS ports route to companion OHCI
  uint32_t caplen = rd32(c.ehci, 0x00) & 0xffu;
  if (caplen >= 0x10 && caplen <= 0x40) {
    wr32(c.ehci, caplen + 0x40, 0); // CONFIGFLAG = 0
  }

  uint32_t rev = rd32(c.ohci, kHcRevision);
  uint32_t rha = rd32(c.ohci, kHcRhDescriptorA);
  uint32_t ps0 = rd32(c.ohci, kHcRhPortStatus0);
  IOLog("FireflyHid: OHCI%d rev=0x%08x rha=0x%08x port0=0x%08x\n", id, rev, rha, ps0);
  if ((rev & 0xffu) != 0x10u) return false;

  c.dmaMem = IOBufferMemoryDescriptor::inTaskWithPhysicalMask(
      kernel_task,
      static_cast<IOOptionBits>(kIODirectionInOut) | static_cast<IOOptionBits>(kIOMemoryMapperNone) | kIOMemoryPhysicallyContiguous,
      kOhciDmaSize, 0x00000000ffff0000ULL);
  if (!c.dmaMem || c.dmaMem->prepare() != kIOReturnSuccess) return false;
  IOByteCount len = 0;
  uint64_t bus = c.dmaMem->getPhysicalSegment(0, &len, kIOMemoryMapperNone);
  c.dmaVirt = static_cast<uint8_t *>(c.dmaMem->getBytesNoCopy());
  if (!c.dmaVirt || !bus || len < kOhciDmaSize || bus + kOhciDmaSize > 0x100000000ULL) return false;
  c.dmaBus = static_cast<uint32_t>(bus);
  bzero(c.dmaVirt, kOhciDmaSize);
  dmaCleanInv(c.dmaVirt, kOhciDmaSize);

  // Host Controller Reset
  wr32(c.ohci, kHcCommandStatus, 1u);
  for (int i = 0; i < 100; ++i) {
    if ((rd32(c.ohci, kHcCommandStatus) & 1u) == 0) break;
    IODelay(50);
  }

  wr32(c.ohci, kHcInterruptDis, 0xc000007fu);
  wr32(c.ohci, kHcHCCA, c.dmaBus + kOffHcca);
  wr32(c.ohci, kHcControlHeadED, 0);
  wr32(c.ohci, kHcControlCurrED, 0);
  wr32(c.ohci, kHcFmInterval, (0x2778u << 16) | 0x2edfu);
  wr32(c.ohci, kHcPeriodicStart, 0x2a2fu);

  // Operational state + Control List Enable
  wr32(c.ohci, kHcControl, (2u << 6) | (1u << 4));
  // Power on all root hub ports
  wr32(c.ohci, kHcRhStatus, (1u << 16)); // SetGlobalPower
  wr32(c.ohci, kHcRhPortStatus0, (1u << 8)); // SetPortPower
  c.ready = true;
  return true;
}

bool ohciControlXfer(OhciCtrl &c, uint8_t addr, uint8_t mps, bool lowSpeed,
                     const uint8_t setup[8], uint8_t *data, uint16_t len, bool dirIn) {
  auto *ed    = reinterpret_cast<OhciEd *>(c.dmaVirt + kOffEd);
  auto *td0   = reinterpret_cast<OhciTd *>(c.dmaVirt + kOffTd0);
  auto *td1   = reinterpret_cast<OhciTd *>(c.dmaVirt + kOffTd1);
  auto *td2   = reinterpret_cast<OhciTd *>(c.dmaVirt + kOffTd2);
  auto *tdDum = reinterpret_cast<OhciTd *>(c.dmaVirt + kOffTdDummy);

  memcpy(c.dmaVirt + kOffSetupBuf, setup, 8);
  dmaCleanInv(c.dmaVirt + kOffSetupBuf, 64);
  if (len > 0) {
    if (!dirIn && data) memcpy(c.dmaVirt + kOffDataBuf, data, len);
    else bzero(c.dmaVirt + kOffDataBuf, len);
    dmaCleanInv(c.dmaVirt + kOffDataBuf, len);
  }

  bzero(tdDum, sizeof(OhciTd));

  // Setup TD (DATA0, PID=SETUP=0)
  td0->info   = (0xfu << 28) | (2u << 24) | (0u << 19) | (1u << 18);
  td0->cbp    = c.dmaBus + kOffSetupBuf;
  td0->be     = c.dmaBus + kOffSetupBuf + 7;
  td0->nextTD = (len > 0) ? (c.dmaBus + kOffTd1) : (c.dmaBus + kOffTd2);

  if (len > 0) {
    uint32_t pid = dirIn ? (2u << 19) : (1u << 19);
    td1->info   = (0xfu << 28) | (3u << 24) | pid | (1u << 18); // DATA1, bufferRounding
    td1->cbp    = c.dmaBus + kOffDataBuf;
    td1->be     = c.dmaBus + kOffDataBuf + len - 1;
    td1->nextTD = c.dmaBus + kOffTd2;
  }

  // Status TD (DATA1, opposite direction)
  uint32_t stPid = (len > 0 && dirIn) ? (1u << 19) : (2u << 19);
  td2->info   = (0xfu << 28) | (3u << 24) | stPid;
  td2->cbp    = 0;
  td2->be     = 0;
  td2->nextTD = c.dmaBus + kOffTdDummy;

  ed->info   = (static_cast<uint32_t>(mps) << 16) | (lowSpeed ? (1u << 13) : 0u) | (addr & 0x7fu);
  ed->tailP  = c.dmaBus + kOffTdDummy;
  ed->headP  = c.dmaBus + kOffTd0;
  ed->nextED = 0;

  dmaCleanInv(ed, 0x200);
  wr32(c.ohci, kHcControlHeadED, c.dmaBus + kOffEd);
  wr32(c.ohci, kHcControlCurrED, 0);
  wr32(c.ohci, kHcCommandStatus, (1u << 1)); // ControlListFilled

  bool ok = false;
  for (int i = 0; i < 200; ++i) {
    IOSleep(1);
    dmaCleanInv(ed, sizeof(OhciEd));
    if ((ed->headP & ~0xfu) == ed->tailP) {
      ok = true;
      break;
    }
    if (ed->headP & 1u) break; // Halted
  }
  wr32(c.ohci, kHcControlHeadED, 0);
  wr32(c.ohci, kHcControlCurrED, 0);

  if (ok && len > 0 && dirIn && data) {
    dmaCleanInv(c.dmaVirt + kOffDataBuf, len);
    memcpy(data, c.dmaVirt + kOffDataBuf, len);
  }
  return ok;
}

bool ohciIntIn(OhciCtrl &c, uint8_t *out, uint8_t len) {
  auto *ed    = reinterpret_cast<OhciEd *>(c.dmaVirt + kOffEd);
  auto *td0   = reinterpret_cast<OhciTd *>(c.dmaVirt + kOffTd0);
  auto *tdDum = reinterpret_cast<OhciTd *>(c.dmaVirt + kOffTdDummy);

  bzero(c.dmaVirt + kOffDataBuf, len);
  dmaCleanInv(c.dmaVirt + kOffDataBuf, len);
  bzero(tdDum, sizeof(OhciTd));

  uint32_t tgl = c.toggle ? (3u << 24) : (2u << 24);
  td0->info   = (0xfu << 28) | tgl | (2u << 19) | (1u << 18); // IN + bufferRounding
  td0->cbp    = c.dmaBus + kOffDataBuf;
  td0->be     = c.dmaBus + kOffDataBuf + len - 1;
  td0->nextTD = c.dmaBus + kOffTdDummy;

  ed->info   = (static_cast<uint32_t>(c.intMps) << 16) | (c.lowSpeed ? (1u << 13) : 0u) |
               (static_cast<uint32_t>(c.intEp & 0xfu) << 7) | (c.devAddr & 0x7fu);
  ed->tailP  = c.dmaBus + kOffTdDummy;
  ed->headP  = c.dmaBus + kOffTd0;
  ed->nextED = 0;

  dmaCleanInv(ed, 0x200);
  wr32(c.ohci, kHcControlHeadED, c.dmaBus + kOffEd);
  wr32(c.ohci, kHcControlCurrED, 0);
  wr32(c.ohci, kHcCommandStatus, (1u << 1));

  bool ok = false;
  for (int i = 0; i < 6; ++i) {
    IOSleep(1);
    dmaCleanInv(ed, sizeof(OhciEd));
    if ((ed->headP & ~0xfu) == ed->tailP) {
      ok = true;
      break;
    }
    if (ed->headP & 1u) break;
  }
  wr32(c.ohci, kHcControlHeadED, 0);
  wr32(c.ohci, kHcControlCurrED, 0);

  if (ok) {
    c.toggle ^= 1;
    dmaCleanInv(c.dmaVirt + kOffDataBuf, len);
    memcpy(out, c.dmaVirt + kOffDataBuf, len);
  }
  return ok;
}

void ohciEnumeratePort(OhciCtrl &c) {
  // Port reset
  wr32(c.ohci, kHcRhPortStatus0, (1u << 4)); // SetPortReset
  IOSleep(50);
  wr32(c.ohci, kHcRhPortStatus0, (1u << 20)); // ClearPortResetStatusChange
  IOSleep(20);

  uint32_t ps = rd32(c.ohci, kHcRhPortStatus0);
  if ((ps & 1u) == 0) return;
  c.lowSpeed = (ps & (1u << 9)) != 0;

  // GET_DESCRIPTOR (Device, 8 bytes)
  uint8_t devDesc[18] = {};
  uint8_t setupGetDev[8] = { 0x80, 0x06, 0x00, 0x01, 0x00, 0x00, 8, 0 };
  if (!ohciControlXfer(c, 0, 8, c.lowSpeed, setupGetDev, devDesc, 8, true)) return;
  uint8_t mps0 = devDesc[7] ? devDesc[7] : 8;

  // SET_ADDRESS = 2
  uint8_t setupSetAddr[8] = { 0x00, 0x05, 2, 0, 0, 0, 0, 0 };
  if (!ohciControlXfer(c, 0, mps0, c.lowSpeed, setupSetAddr, nullptr, 0, false)) return;
  IOSleep(10);
  c.devAddr = 2;

  // GET_DESCRIPTOR (Config, 128 bytes)
  uint8_t cfg[128] = {};
  uint8_t setupGetCfg[8] = { 0x80, 0x06, 0x00, 0x02, 0x00, 0x00, 128, 0 };
  if (!ohciControlXfer(c, c.devAddr, mps0, c.lowSpeed, setupGetCfg, cfg, 128, true)) return;

  uint16_t totLen = static_cast<uint16_t>(cfg[2] | (cfg[3] << 8));
  if (totLen > sizeof(cfg)) totLen = sizeof(cfg);
  uint8_t cfgVal = cfg[5];

  // Parse HID Boot Keyboard (proto=1) or Mouse (proto=2) interface + Interrupt IN EP
  uint8_t curProto = 0;
  uint8_t curIf = 0;
  c.intEp = 0;
  c.hidProto = 0;
  for (uint16_t o = 0; o + 2 <= totLen; ) {
    uint8_t dlen = cfg[o];
    uint8_t dtype = cfg[o + 1];
    if (dlen < 2 || o + dlen > totLen) break;
    if (dtype == 0x04 && dlen >= 9) { // Interface
      if (cfg[o + 5] == 0x03 && cfg[o + 6] == 0x01 && (cfg[o + 7] == 0x01 || cfg[o + 7] == 0x02)) {
        curIf = cfg[o + 2];
        curProto = cfg[o + 7];
      } else {
        curProto = 0;
      }
    } else if (dtype == 0x05 && dlen >= 7 && curProto != 0) { // Endpoint
      if ((cfg[o + 2] & 0x80) && (cfg[o + 3] & 0x03) == 0x03) {
        c.intEp = cfg[o + 2] & 0x0fu;
        c.intMps = cfg[o + 4] ? cfg[o + 4] : 8;
        c.hidProto = curProto;
        break;
      }
    }
    o += dlen;
  }

  if (!c.intEp || !c.hidProto) {
    IOLog("FireflyHid: OHCI%d device connected (ls=%d) but no Boot HID interface\n", c.id, c.lowSpeed ? 1 : 0);
    c.devPresent = true;
    return;
  }

  // SET_CONFIGURATION
  uint8_t setupSetCfg[8] = { 0x00, 0x09, cfgVal, 0, 0, 0, 0, 0 };
  ohciControlXfer(c, c.devAddr, mps0, c.lowSpeed, setupSetCfg, nullptr, 0, false);
  // SET_PROTOCOL (0 = Boot Protocol)
  uint8_t setupBootProto[8] = { 0x21, 0x0b, 0, 0, curIf, 0, 0, 0 };
  ohciControlXfer(c, c.devAddr, mps0, c.lowSpeed, setupBootProto, nullptr, 0, false);
  // SET_IDLE (0)
  uint8_t setupIdle[8] = { 0x21, 0x0a, 0, 0, curIf, 0, 0, 0 };
  ohciControlXfer(c, c.devAddr, mps0, c.lowSpeed, setupIdle, nullptr, 0, false);

  c.devPresent = true;
  c.toggle = 0;
  bzero(c.lastReport, sizeof(c.lastReport));
  IOLog("FireflyHid: OHCI%d enumerated USB HID %s (addr=%u ep=%u mps=%u ls=%d)\n",
        c.id, c.hidProto == 1 ? "Keyboard" : "Mouse", c.devAddr, c.intEp, c.intMps, c.lowSpeed ? 1 : 0);
}

void ohciPollThread(void *, wait_result_t) {
  IOSleep(2000);
  ohciInitController(gOhci[0], 0);
  ohciInitController(gOhci[1], 1);

  while (true) {
    bool active = false;
    for (int i = 0; i < 2; ++i) {
      OhciCtrl &c = gOhci[i];
      if (!c.ready) continue;
      uint32_t ps = rd32(c.ohci, kHcRhPortStatus0);
      bool conn = (ps & 1u) != 0;
      if (conn && !c.devPresent) {
        ohciEnumeratePort(c);
      } else if (!conn && c.devPresent) {
        IOLog("FireflyHid: OHCI%d device disconnected\n", i);
        c.devPresent = false;
        c.hidProto = 0;
      }

      if (c.devPresent && c.hidProto && gHidDevice) {
        active = true;
        uint8_t raw[8] = {};
        uint8_t rlen = (c.hidProto == 1) ? 8 : 4;
        if (rlen > c.intMps) rlen = c.intMps;
        if (ohciIntIn(c, raw, rlen)) {
          if (c.hidProto == 1 && memcmp(raw, c.lastReport, 8) != 0) {
            memcpy(c.lastReport, raw, 8);
            uint8_t rep[9];
            rep[0] = 1;
            memcpy(rep + 1, raw, 8);
            IOLockLock(gHidLock);
            gHidDevice->dispatchReport(rep, sizeof(rep));
            IOLockUnlock(gHidLock);
          } else if (c.hidProto == 2) {
            uint8_t rep[5] = { 2, static_cast<uint8_t>(raw[0] & 0x07), raw[1], raw[2], static_cast<uint8_t>((rlen >= 4) ? raw[3] : 0) };
            IOLockLock(gHidLock);
            gHidDevice->dispatchReport(rep, sizeof(rep));
            IOLockUnlock(gHidLock);
          }
        }
      }
    }
    IOSleep(active ? 8 : 250);
  }
}

} // namespace

extern "C" IOService *firefly_hid_create_and_start(void) {
  if (gHidDevice) return gHidDevice;
  if (!gHidLock) gHidLock = IOLockAlloc();
  FireflyHid *dev = OSTypeAlloc(FireflyHid);
  if (!dev) {
    IOLog("FireflyHid: OSTypeAlloc failed\n");
    return nullptr;
  }
  if (!dev->init()) {
    IOLog("FireflyHid: init failed\n");
    dev->release();
    return nullptr;
  }
  IOService *platform = IOService::getPlatform();
  if (!platform || !dev->attach(platform)) {
    IOLog("FireflyHid: attach to platform failed\n");
    dev->release();
    return nullptr;
  }
  dev->setName("FireflyHid");
  if (!dev->start(platform)) {
    IOLog("FireflyHid: start failed\n");
    dev->detach(platform);
    dev->release();
    return nullptr;
  }
  gHidDevice = dev;
  IOLog("FireflyHid: started IOHIDDevice %p (size=0x%x)\n", dev, dev->getMetaClass()->getClassSize());

  thread_t th = nullptr;
  if (kernel_thread_start(ohciPollThread, nullptr, &th) == KERN_SUCCESS && th) {
    thread_deallocate(th);
  }
  return dev;
}

extern "C" void firefly_hid_register_dev(void) {
  if (gHidDevRegistered) return;
  int major = cdevsw_add(-1, &gHidCdevsw);
  if (major < 0) {
    IOLog("FireflyHid: cdevsw_add failed (%d)\n", major);
    return;
  }
  dev_t dev = (major << 24) | 0;
  void *node = devfs_make_node(dev, 0, 0, 0, 0660, "firefly_hid");
  gHidDevRegistered = (node != nullptr);
  IOLog("FireflyHid: registered /dev/firefly_hid (major=%d node=%p)\n", major, node);
}

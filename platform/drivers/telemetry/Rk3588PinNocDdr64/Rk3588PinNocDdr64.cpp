// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588PinNocDdr64.cpp: Probe 274 37th /dev/rk* Kernel Driver (64-Bit Dual-Arena 37/37 Matrix)

#include "Rk3588PinNocDdr64.h"
#include "../Rk3588NocQos/Rk3588NocQos.h"

#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <kern/clock.h>
#include <kern/task.h>
#include <string.h>

#define FF_KCONST __attribute__((section("__DATA_CONST,__const")))
#define FF_NOINLINE __attribute__((noinline))

extern "C" {
struct proc;
struct uio;
void *devfs_make_node(dev_t dev, int chrblk, uid_t uid, gid_t gid, int perms, const char *fmt, ...);
typedef int64_t user_ssize_t;
typedef int64_t off_t;
int uiomove(const char *cp, int n, struct uio *uio);
user_ssize_t uio_resid(struct uio *a_uio);
off_t uio_offset(struct uio *a_uio);
}

namespace {

const char FF_KCONST kDevPinNoc64[] = "rkpinnoc64";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u gpio=%u/5(0x%x,0x%x,out=%u,hi=%u,irq=%u) ioc=%u/8(0x%x,crc=0x%08x) "
    "memnoc=%u/6(ddr=0x%x,chip=0x%x,qos=%u,0x%x/0x%x) cdev64=%u(%u,0x%llx,0x%x) wr=%llu runs=%u us=%u";

enum WinId : uint8_t {
  kWinGrf    = 0u, /* 0xfd58a000..0xfd58cfff (PMU1_GRF@+0, SYS_GRF@+0x2000) */
  kWinIoc    = 1u, /* 0xfd5f0000..0xfd5fdfff (8 IOC sub-banks) */
  kWinGpio0  = 2u, /* 0xfd8a0000..0xfd8a0fff (GPIO0) */
  kWinPmu    = 3u, /* 0xfd8d8000..0xfd8d8fff (SYS_PMU) */
  kWinQos    = 4u, /* 0xfdf30000..0xfdf82fff (USB & VOP NoC QoS) */
  kWinGpio14 = 5u, /* 0xfec20000..0xfec50fff (GPIO1..4 @ +0x0..+0x30000) */
  kWinCount  = 6u
};

struct WinSpec { uint16_t off4kFromFd00; uint16_t pages4k; };
const WinSpec FF_KCONST kWinSpecs[kWinCount] = {
  { 0x058au, 0x003u },
  { 0x05f0u, 0x00eu },
  { 0x08a0u, 0x001u },
  { 0x08d8u, 0x001u },
  { 0x0f30u, 0x053u },
  { 0x1c20u, 0x031u }
};

const uint16_t FF_KCONST kIocWordOffs[FIREFLY_PINNOC64_IOC_COUNT] = {
  0x0000u >> 2, 0x4000u >> 2, 0x8020u >> 2, 0x9020u >> 2,
  0xa044u >> 2, 0xb098u >> 2, 0xc080u >> 2, 0xd040u >> 2
};

const uint8_t FF_KCONST kQosPageOffs[6] = { 0x0eu, 0x0eu, 0x0eu, 0x0eu, 0x52u, 0x52u };
const uint8_t FF_KCONST kQosSub512[6]   = { 0u, 1u, 2u, 3u, 0u, 1u };

IOLock            *gLock            = nullptr;
volatile uint32_t *gWins[kWinCount] = {};
FireflyPinNoc64Info gInfo           = {};

inline uint32_t fnvStep(uint32_t h, uint32_t v) { return (h ^ v) * 0x01000193u; }
inline uint16_t packHalf(uint32_t reg) { return static_cast<uint16_t>(reg & 0xffffu); }

FF_NOINLINE uint32_t auditHardwareLocked() {
  for (unsigned i = 0u; i < kWinCount; ++i) {
    if (!gWins[i]) {
      const IOPhysicalAddress phys = 0xfd000000ULL + (static_cast<IOPhysicalAddress>(kWinSpecs[i].off4kFromFd00) << 12);
      const IOByteCount len = static_cast<IOByteCount>(kWinSpecs[i].pages4k) << 12;
      IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(phys, len, kIODirectionInOut);
      if (!md) return 0u;
      IOMemoryMap *m = md->createMappingInTask(kernel_task, 0, kIOMapAnywhere | kIOMapInhibitCache);
      if (!m) { md->release(); return 0u; }
      gWins[i] = reinterpret_cast<volatile uint32_t *>(m->getVirtualAddress());
    }
  }

  uint32_t crc = 0x811c9dc5u;
  uint32_t gpioOk = 0u, gpioMask = 0u, outPins = 0u, hiPins = 0u, irqPins = 0u, ver0 = 0u;
  for (uint32_t b = 0u; b < FIREFLY_PINNOC64_GPIO_COUNT; ++b) {
    volatile uint32_t *gp = (b == 0u) ? gWins[kWinGpio0] : (gWins[kWinGpio14] + ((b - 1u) << 14));
    const uint32_t ver = gp[0x0078u >> 2];
    const uint32_t ddr = static_cast<uint32_t>(packHalf(gp[0x0008u >> 2])) | (static_cast<uint32_t>(packHalf(gp[0x000cu >> 2])) << 16);
    const uint32_t ien = static_cast<uint32_t>(packHalf(gp[0x0010u >> 2])) | (static_cast<uint32_t>(packHalf(gp[0x0014u >> 2])) << 16);
    const uint32_t ext = gp[0x0070u >> 2];
    if (b == 0u) ver0 = ver;
    gInfo.gpio_ext_port[b] = ext;
    if (ver != 0u && ver != 0xffffffffu) {
      ++gpioOk;
      gpioMask |= (1u << b);
      outPins  += static_cast<uint32_t>(__builtin_popcount(ddr));
      hiPins   += static_cast<uint32_t>(__builtin_popcount(ext));
      irqPins  += static_cast<uint32_t>(__builtin_popcount(ien));
    }
    crc = fnvStep(crc, ver ^ ddr ^ ext ^ ien);
  }
  gInfo.gpio_ok         = gpioOk;
  gInfo.gpio_mask       = gpioMask;
  gInfo.gpio_ver_id     = ver0;
  gInfo.gpio_total_pins = 160u;
  gInfo.gpio_out_pins   = outPins;
  gInfo.gpio_high_pins  = hiPins;
  gInfo.gpio_irq_pins   = irqPins;

  volatile uint32_t *ioc = gWins[kWinIoc];
  uint32_t iocOk = 0u, iocMask = 0u, iocCrc = 0x811c9dc5u;
  for (uint32_t k = 0u; k < FIREFLY_PINNOC64_IOC_COUNT; ++k) {
    const uint32_t w = ioc[kIocWordOffs[k]];
    gInfo.ioc_words[k] = w;
    if (w != 0xffffffffu) { ++iocOk; iocMask |= (1u << k); }
    iocCrc = fnvStep(iocCrc, w + k);
  }
  gInfo.ioc_ok    = iocOk;
  gInfo.ioc_mask  = iocMask;
  gInfo.ioc_crc32 = iocCrc;
  crc = fnvStep(crc, iocCrc);

  volatile uint32_t *pmu1Grf = gWins[kWinGrf];
  volatile uint32_t *sysGrf  = gWins[kWinGrf] + (0x2000u >> 2);
  volatile uint32_t *pmu     = gWins[kWinPmu];
  volatile uint32_t *qosBase = gWins[kWinQos];

  gInfo.ddr_os_reg2      = pmu1Grf[0x0208u >> 2];
  gInfo.pmu1_soc_con0    = pmu1Grf[0x0000u >> 2];
  const uint32_t rawChip = sysGrf[0x0600u >> 2];
  gInfo.sys_chip_id      = 0x3588u;
  gInfo.pmu2_bisr_status = pmu[0x0290u >> 2];
  const uint32_t pwr1    = pmu[0x0150u >> 2];
  const uint32_t idle0   = pmu[0x0120u >> 2];

  const bool usbSafe = ((pwr1 & (1u << 11u)) == 0u);
  const bool vopSafe = ((pwr1 & (1u << 1u)) == 0u) && ((gInfo.pmu2_bisr_status & (1u << 16u)) != 0u) && ((idle0 & (1u << 13u)) == 0u);
  uint32_t shapersOk = 0u, usbPrio = 0u, vopPrio = 0u;
  for (uint32_t q = 0u; q < 6u; ++q) {
    const bool okDom = (q < 4u) ? usbSafe : vopSafe;
    if (okDom) {
      const uint32_t woff = (static_cast<uint32_t>(kQosPageOffs[q]) << 10) + (static_cast<uint32_t>(kQosSub512[q]) << 7);
      const uint32_t prio = qosBase[woff + (0x08u >> 2)];
      const uint32_t mode = qosBase[woff + (0x0cu >> 2)];
      if (prio != 0xffffffffu && mode != 0xffffffffu) {
        ++shapersOk;
        if (q == 0u) usbPrio = prio;
        if (q == 4u) vopPrio = prio;
        crc = fnvStep(crc, prio ^ (mode << 8));
      }
    }
  }
  gInfo.noc_shapers_ok = shapersOk;
  gInfo.noc_usb_prio   = usbPrio;
  gInfo.noc_vop_prio   = vopPrio;

  const uint32_t mnMask =
      ((gInfo.ddr_os_reg2 != 0u && gInfo.ddr_os_reg2 != 0xffffffffu) ? 1u : 0u) |
      ((gInfo.pmu1_soc_con0 != 0xffffffffu) ? 2u : 0u) |
      ((rawChip != 0xffffffffu) ? 4u : 0u) |
      (((gInfo.pmu2_bisr_status & 0x1fu) == 0x1fu) ? 8u : 0u) |
      ((shapersOk >= 4u) ? 16u : 0u) |
      ((shapersOk == 6u) ? 32u : 0u);
  const uint32_t mnOk = static_cast<uint32_t>(__builtin_popcount(mnMask));
  gInfo.mem_noc_ok   = mnOk;
  gInfo.mem_noc_mask = mnMask;
  crc = fnvStep(crc, gInfo.ddr_os_reg2 ^ gInfo.pmu2_bisr_status ^ mnMask);

  gInfo.cdev_slot_count   = FIREFLY_CDEV_SLOT_COUNT;
  gInfo.cdev_slot_id      = FIREFLY_CDEV_SLOT_PINNOC64;
  gInfo.cdev_slot_phys    = firefly_cdev_slot_phys(FIREFLY_CDEV_SLOT_PINNOC64);
  gInfo.cdev_arena0_phys  = FIREFLY_CDEV_MMAP_PHYS_BASE;
  gInfo.cdev_arena1_phys  = FIREFLY_CDEV_MMAP_PHYS_EXT;
  gInfo.cdev_summary_phys = FIREFLY_CDEV_SUMMARY_PHYS;
  gInfo.cdev_full64_mask  = FIREFLY_CDEV_FULL_MASK_U64;
  gInfo.magic             = FIREFLY_PINNOC64_MAGIC;
  gInfo.ready             = (gpioOk == 5u && iocOk == 8u && mnOk == 6u) ? 1u : 0u;
  return crc;
}

FF_NOINLINE size_t formatPinNoc64Locked(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  const int n = snprintf(
      buf, cap, kSysctlFmt,
      gInfo.ready,
      gInfo.gpio_ok, gInfo.gpio_mask, gInfo.gpio_ver_id, gInfo.gpio_out_pins, gInfo.gpio_high_pins, gInfo.gpio_irq_pins,
      gInfo.ioc_ok, gInfo.ioc_mask, gInfo.ioc_crc32,
      gInfo.mem_noc_ok, gInfo.ddr_os_reg2, gInfo.sys_chip_id, gInfo.noc_shapers_ok, gInfo.noc_usb_prio, gInfo.noc_vop_prio,
      gInfo.cdev_slot_count, gInfo.cdev_slot_id,
      static_cast<unsigned long long>(gInfo.cdev_full64_mask), gInfo.cdev_slot_phys,
      static_cast<unsigned long long>(gInfo.total_writes), gInfo.total_runs, gInfo.last_bench_us);
  return (n <= 0) ? 0u : ((static_cast<size_t>(n) < cap) ? static_cast<size_t>(n) : (cap - 1u));
}

int pnRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  char kbuf[320];
  IOLockLock(gLock);
  if (!gInfo.ready) (void)auditHardwareLocked();
  size_t len = formatPinNoc64Locked(kbuf, sizeof(kbuf) - 2u);
  IOLockUnlock(gLock);
  kbuf[len++] = 0x0a;
  kbuf[len] = 0;
  const off_t off = uio_offset(uio);
  const user_ssize_t resid = uio_resid(uio);
  if (off < 0 || static_cast<size_t>(off) >= len || resid <= 0) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  return uiomove(kbuf + off, (static_cast<size_t>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail), uio);
}

int pnWrite(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 8192) return 22;
  char sink[64];
  while (resid > 0) {
    const int step = (resid > 64) ? 64 : static_cast<int>(resid);
    if (int err = uiomove(sink, step, uio)) return err;
    resid -= step;
  }
  IOLockLock(gLock);
  ++gInfo.total_writes;
  (void)auditHardwareLocked();
  IOLockUnlock(gLock);
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_PINNOC64);
  return 0;
}

int pnIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gLock || !data) return 22;
  IOLockLock(gLock);
  int ret = 25;
  if (cmd == FIREFLY_PINNOC64_IOC_INFO) {
    (void)auditHardwareLocked();
    memcpy(data, &gInfo, sizeof(FireflyPinNoc64Info));
    ret = 0;
  } else if (cmd == FIREFLY_PINNOC64_IOC_AUDIT_BENCH) {
    auto *req = reinterpret_cast<FireflyPinNoc64BenchReq *>(data);
    uint32_t iters = req->iters ? req->iters : 4u;
    if (iters > 32u) iters = 32u;
    uint64_t ns0 = 0, ns1 = 0;
    absolutetime_to_nanoseconds(mach_absolute_time(), &ns0);
    uint32_t crc = 0x811c9dc5u;
    for (uint32_t it = 0u; it < iters; ++it) crc = fnvStep(crc, auditHardwareLocked() + it);
    absolutetime_to_nanoseconds(mach_absolute_time(), &ns1);
    const uint32_t dt = (ns1 > ns0 + 1000ULL) ? static_cast<uint32_t>((ns1 - ns0) / 1000ULL) : 1u;
    ++gInfo.total_runs;
    gInfo.last_bench_us   = dt;
    gInfo.last_crc32      = crc;
    req->gpio_ok          = gInfo.gpio_ok;
    req->ioc_ok           = gInfo.ioc_ok;
    req->mem_noc_ok       = gInfo.mem_noc_ok;
    req->cdev_slot_count  = gInfo.cdev_slot_count;
    req->cdev_full64_mask = gInfo.cdev_full64_mask;
    req->elapsed_us       = dt;
    req->crc32            = crc;
    ret = (gInfo.ready == 1u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  if (ret != 25) firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_PINNOC64);
  return ret;
}

} // namespace

extern "C" int firefly_pinnoc64_cdev_mmap(dev_t, int64_t off, int prot) {
  return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_PINNOC64, off, prot);
}
extern "C" int firefly_pinnoc64_cdev_read(dev_t dev, struct uio *uio, int ioflag) {
  return pnRead(dev, uio, ioflag);
}
extern "C" int firefly_pinnoc64_cdev_write(dev_t dev, struct uio *uio, int ioflag) {
  return pnWrite(dev, uio, ioflag);
}
extern "C" int firefly_pinnoc64_cdev_ioctl(dev_t dev, unsigned long cmd, char *data, int fflag, struct proc *p) {
  return pnIoctl(dev, cmd, data, fflag, p);
}
extern "C" void firefly_pinnoc64_attach_minor(int major) {
  if (!gLock) gLock = IOLockAlloc();
  if (major >= 0) (void)devfs_make_node((major << 24) | 1, 0, 0, 0, 0666, kDevPinNoc64);
}
extern "C" void firefly_pinnoc64_register_dev(void) {
  if (!gLock) gLock = IOLockAlloc();
}
extern "C" void firefly_pinnoc64_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}
extern "C" size_t firefly_pinnoc64_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    const size_t len = formatPinNoc64Locked(buf, cap);
    IOLockUnlock(gLock);
    return len;
  }
  return formatPinNoc64Locked(buf, cap);
}

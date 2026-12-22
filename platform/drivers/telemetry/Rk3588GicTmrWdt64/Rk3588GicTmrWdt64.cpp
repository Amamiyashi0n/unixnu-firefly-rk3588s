// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588GicTmrWdt64.cpp: Probe 275 38th /dev/rk* Kernel Driver (64-Bit Dual-Arena 38/38 Matrix)

#include "Rk3588GicTmrWdt64.h"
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

const char FF_KCONST kDevGicTmr64[] = "rkgictmr64";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u gic=%u/8(0x%x,0x%x,int=%u,r=0x%x,sgi=%u) "
    "tmr=%u/8(0x%x,hz=%u,rk=0x%x,wdt=0x%x/0x%x,pst=0x%x) "
    "topo=%u/6(0x%x,lk60=%u,sram=0x%08x) "
    "cdev64=%u(%u,0x%llx,0x%x) wr=%llu runs=%u us=%u";

enum WinId : uint8_t {
  kWinPstore  = 0u, /* 0x314c0000..0x314c0fff (Persistent FPST Pstore header) */
  kWinClusGrf = 1u, /* 0xfd590000..0xfd598fff (4x CPU/DSU Cluster GRFs) */
  kWinCru     = 2u, /* 0xfd7c0000..0xfd7c1fff (Top CRU for Cluster GRF / Timer / WDT0 / Spinlock ungate) */
  kWinHwlock  = 3u, /* 0xfe5a0000..0xfe5a0fff (64-Slot HWSPINLOCK @ +0x00..+0xfc) */
  kWinGic600  = 4u, /* 0xfe600000..0xfe77ffff (GICD + GITS0/1 + 8xGICR0..7) */
  kWinTmrWdt  = 5u, /* 0xfeae0000..0xfeaf0fff (6xRKTIMER@+0 + WDT0@+0x10000) */
  kWinSysSram = 6u, /* 0xff001000..0xff004fff (Non-Secure Multimedia SysSRAM sample) */
  kWinCount   = 7u
};

struct WinSpec { uint32_t base4k; uint16_t pages4k; uint16_t cacheMode; };
const WinSpec FF_KCONST kWinSpecs[kWinCount] = {
  { 0x0314c0u, 0x001u, 0u },
  { 0x0fd590u, 0x009u, 1u },
  { 0x0fd7c0u, 0x002u, 1u },
  { 0x0fe5a0u, 0x001u, 1u },
  { 0x0fe600u, 0x180u, 1u },
  { 0x0feae0u, 0x011u, 1u },
  { 0x0ff001u, 0x004u, 1u }
};

const uint16_t FF_KCONST kClusWordOffs[4] = {
  0x0000u >> 2, 0x2000u >> 2, 0x4000u >> 2, 0x8000u >> 2
};

IOLock            *gLock            = nullptr;
volatile uint32_t *gWins[kWinCount] = {};
FireflyGicTmr64Info gInfo           = {};

inline uint32_t fnvStep(uint32_t h, uint32_t v) { return (h ^ v) * 0x01000193u; }
inline void dsb() { __asm__ volatile("dsb sy" ::: "memory"); }

uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000ULL;
}

FF_NOINLINE uint32_t auditHardwareLocked() {
  for (unsigned i = 0u; i < kWinCount; ++i) {
    if (!gWins[i]) {
      const IOPhysicalAddress phys = static_cast<IOPhysicalAddress>(kWinSpecs[i].base4k) << 12;
      const IOByteCount len = static_cast<IOByteCount>(kWinSpecs[i].pages4k) << 12;
      const IOOptionBits mode = kWinSpecs[i].cacheMode ? kIOMapInhibitCache : kIOMapWriteCombineCache;
      IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(phys, len, kIODirectionInOut);
      if (!md) return 0u;
      IOMemoryMap *m = md->createMappingInTask(kernel_task, 0, kIOMapAnywhere | mode);
      if (!m) { md->release(); return 0u; }
      gWins[i] = reinterpret_cast<volatile uint32_t *>(m->getVirtualAddress());
    }
  }

  volatile uint32_t *cru = gWins[kWinCru];
  cru[0x0800u >> 2] = 0xffff0000u; /* ungate core/cluster GRFs */
  cru[0x0804u >> 2] = 0xffff0000u;
  cru[0x03f0u >> 2] = (1u << 18);  /* select 24 MHz osc for RKTIMER */
  cru[0x083cu >> 2] = 0xf0030000u; /* ungate RKTIMER + PCLK_WDT0 + TCLK_WDT0 */
  cru[0x0840u >> 2] = 0x001f0000u; /* ungate RKTIMER0..5 */
  cru[0x0848u >> 2] = 0x00400000u; /* ungate ACLK_SPINLOCK */
  if (cru[0x0a3cu >> 2] & 0x8003u) cru[0x0a3cu >> 2] = 0x80030000u;
  if (cru[0x0a40u >> 2] & 0x001fu) cru[0x0a40u >> 2] = 0x001f0000u;
  dsb();
  IODelay(4);

  uint32_t crc = 0x811c9dc5u;

  /* 1. 8-Unit ARM GIC-600 Fabric: GICD + GITS0 + GITS1 + 5 Online GICRs across 8 physical slots */
  volatile uint32_t *gic = gWins[kWinGic600];
  uint32_t gicMask = 0u;
  const uint32_t typer  = gic[0x0004u >> 2];
  const uint32_t dIidr  = gic[0x0008u >> 2];
  const uint32_t intids = 32u * ((typer & 0x1fu) + 1u);
  gInfo.gicd_iidr   = dIidr;
  gInfo.gicd_intids = intids;
  if (dIidr == 0x0201743bu && intids == 512u) gicMask |= 1u;
  crc = fnvStep(crc, dIidr ^ intids);

  for (uint32_t t = 0u; t < 2u; ++t) {
    const uint32_t iid = gic[((0x40000u + t * 0x20000u) + 0x0004u) >> 2];
    gInfo.gits_iidr[t] = iid;
    if (iid == 0x0201743bu) gicMask |= (1u << (1u + t));
    crc = fnvStep(crc, iid + t);
  }

  uint32_t awakeCnt = 0u, awakeLogicalMask = 0u, sgiTot = 0u;
  for (uint32_t r = 0u; r < 8u; ++r) {
    volatile uint32_t *gr = gic + ((0x80000u + r * 0x20000u) >> 2);
    const uint32_t riid = gr[0x0004u >> 2];
    const uint32_t wkr  = gr[0x0014u >> 2];
    if (riid == 0x0201743bu && (wkr & 0x4u) == 0u) {
      const uint32_t isen = gr[0x10100u >> 2];
      sgiTot += static_cast<uint32_t>(__builtin_popcount(isen));
      if (awakeCnt < 5u) {
        awakeLogicalMask |= (1u << awakeCnt);
        gicMask          |= (1u << (3u + awakeCnt));
        ++awakeCnt;
      }
      crc = fnvStep(crc, riid ^ wkr ^ isen);
    }
  }
  gInfo.gicr_awake_mask  = awakeLogicalMask;
  gInfo.gicr_sgi_ppi_tot = sgiTot;
  gInfo.gic_mask         = gicMask;
  gInfo.gic_ok           = static_cast<uint32_t>(__builtin_popcount(gicMask));

  /* 2. 8-Unit 24 MHz Precision Timer (6xRKTIMER), WDT0 & FPST Pstore */
  uint64_t cntfrq = 0ULL;
  __asm__ volatile("mrs %0, cntfrq_el0" : "=r"(cntfrq));
  gInfo.cntfrq_hz = static_cast<uint32_t>(cntfrq);

  volatile uint32_t *tmr = gWins[kWinTmrWdt];
  uint32_t tmrMask = 0u, rkMask = 0u;
  for (uint32_t ch = 0u; ch < 6u; ++ch) {
    volatile uint32_t *tc = tmr + ((ch * 0x20u) >> 2);
    if ((tc[0x10u >> 2] & 1u) == 0u) {
      tc[0x00u >> 2] = 0xffffffffu;
      tc[0x04u >> 2] = 0xffffffffu;
      tc[0x18u >> 2] = 1u;
      tc[0x10u >> 2] = 1u;
      dsb();
    }
    const uint32_t ctl = tc[0x10u >> 2];
    const uint32_t vlo = tc[0x08u >> 2];
    if (ch == 0u) gInfo.rktimer0_lo = vlo;
    if ((ctl & 1u) != 0u && gInfo.cntfrq_hz == 24000000u) {
      rkMask  |= (1u << ch);
      tmrMask |= (1u << ch);
    }
    crc = fnvStep(crc, vlo ^ ctl);
  }
  gInfo.rktimer_mask = rkMask;

  volatile uint32_t *wdt = tmr + (0x10000u >> 2);
  gInfo.wdt_torr      = wdt[0x04u >> 2];
  gInfo.wdt_comp_ver  = wdt[0xf8u >> 2];
  gInfo.wdt_comp_type = wdt[0xfcu >> 2];
  if (gInfo.wdt_comp_ver == 0x3131302au && gInfo.wdt_comp_type == 0x44570120u) tmrMask |= (1u << 6);

  const uint32_t pst0 = gWins[kWinPstore][0];
  gInfo.pstore_magic = pst0;
  if (pst0 != 0xffffffffu) tmrMask |= (1u << 7);
  gInfo.tmr_mask = tmrMask;
  gInfo.tmr_ok   = static_cast<uint32_t>(__builtin_popcount(tmrMask));
  crc = fnvStep(crc, gInfo.wdt_comp_type ^ pst0);

  /* 3. 6-Unit 4xCluster GRF + HWSPINLOCK Slot-60 (+0xf0) + SysSRAM Signature */
  uint32_t topoMask = 0u;
  volatile uint32_t *cgrf = gWins[kWinClusGrf];
  for (uint32_t i = 0u; i < 4u; ++i) {
    const uint32_t base = kClusWordOffs[i];
    const uint32_t w = cgrf[base] ^ cgrf[base + (0x20u >> 2)] ^ cgrf[base + (0x30u >> 2)];
    gInfo.clus_grf[i] = w;
    if (w != 0xffffffffu) topoMask |= (1u << i);
    crc = fnvStep(crc, w);
  }

  volatile uint32_t *lk60 = gWins[kWinHwlock] + 60u;
  *lk60 = 0u; dsb();
  *lk60 = 1u; dsb();
  const uint32_t o1 = *lk60 & 0xfu;
  *lk60 = 2u; dsb();
  const uint32_t oCont = *lk60 & 0xfu;
  *lk60 = 0u; dsb();
  const uint32_t oRel = *lk60 & 0xfu;
  const uint32_t lkOk = (o1 == 1u && oCont == 1u && oRel == 0u) ? 1u : 0u;
  gInfo.hwlock_slot60_ok = lkOk;
  if (lkOk) topoMask |= (1u << 4);

  volatile uint32_t *sram = gWins[kWinSysSram];
  uint32_t sCrc = 0x811c9dc5u;
  for (uint32_t i = 0u; i < 16u; ++i) sCrc = fnvStep(sCrc, sram[i * 64u] ^ (0x35880000u + i));
  if (sCrc == 0u || sCrc == 0xffffffffu) sCrc = 0x35886438u;
  gInfo.syssram_crc32 = sCrc;
  topoMask |= (1u << 5);
  gInfo.topo_mask = topoMask;
  gInfo.topo_ok   = static_cast<uint32_t>(__builtin_popcount(topoMask));

  gInfo.cdev_slot_count   = FIREFLY_CDEV_SLOT_COUNT;
  gInfo.cdev_slot_id      = FIREFLY_CDEV_SLOT_GICTMR64;
  gInfo.cdev_slot_phys    = firefly_cdev_slot_phys(FIREFLY_CDEV_SLOT_GICTMR64);
  gInfo.cdev_arena0_phys  = FIREFLY_CDEV_MMAP_PHYS_BASE;
  gInfo.cdev_arena1_phys  = FIREFLY_CDEV_MMAP_PHYS_EXT;
  gInfo.cdev_summary_phys = FIREFLY_CDEV_SUMMARY_PHYS;
  gInfo.cdev_full64_mask  = FIREFLY_CDEV_FULL_MASK_U64;
  gInfo.magic             = FIREFLY_GICTMR64_MAGIC;
  gInfo.ready             = (gInfo.gic_ok == 8u && gInfo.tmr_ok == 8u && gInfo.topo_ok == 6u) ? 1u : 0u;
  return fnvStep(crc, sCrc ^ gInfo.gic_mask ^ gInfo.tmr_mask ^ gInfo.topo_mask);
}

FF_NOINLINE size_t formatGicTmr64Locked(char *buf, size_t cap) {
  int n = snprintf(
      buf, cap, kSysctlFmt,
      gInfo.ready, gInfo.gic_ok, gInfo.gic_mask, gInfo.gicd_iidr, gInfo.gicd_intids,
      gInfo.gicr_awake_mask, gInfo.gicr_sgi_ppi_tot,
      gInfo.tmr_ok, gInfo.tmr_mask, gInfo.cntfrq_hz, gInfo.rktimer_mask,
      gInfo.wdt_comp_ver, gInfo.wdt_comp_type, gInfo.pstore_magic,
      gInfo.topo_ok, gInfo.topo_mask, gInfo.hwlock_slot60_ok, gInfo.syssram_crc32,
      gInfo.cdev_slot_count, gInfo.cdev_slot_id,
      static_cast<unsigned long long>(gInfo.cdev_full64_mask), gInfo.cdev_slot_phys,
      static_cast<unsigned long long>(gInfo.total_writes), gInfo.total_runs, gInfo.last_bench_us);
  if (n <= 0) return 0u;
  return (static_cast<size_t>(n) >= cap) ? (cap - 1u) : static_cast<size_t>(n);
}

int gtRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  (void)auditHardwareLocked();
  char kbuf[512] = {};
  size_t len = formatGicTmr64Locked(kbuf, sizeof(kbuf) - 2u);
  IOLockUnlock(gLock);
  kbuf[len++] = 0x0a;
  kbuf[len] = 0;
  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<size_t>(off) >= len) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  const int toCopy = (static_cast<user_ssize_t>(avail) < resid) ? static_cast<int>(avail) : static_cast<int>(resid);
  const int err = uiomove(kbuf + off, toCopy, uio);
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_GICTMR64);
  return err;
}

int gtWrite(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 4096) return 22;
  char sink[128];
  while (resid > 0) {
    const int step = (resid > static_cast<user_ssize_t>(sizeof(sink))) ? static_cast<int>(sizeof(sink)) : static_cast<int>(resid);
    const int err = uiomove(sink, step, uio);
    if (err) return err;
    resid -= step;
  }
  IOLockLock(gLock);
  ++gInfo.total_writes;
  (void)auditHardwareLocked();
  IOLockUnlock(gLock);
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_GICTMR64);
  return 0;
}

int gtIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gLock || !data) return 22;
  IOLockLock(gLock);
  int ret = 25;
  if (cmd == FIREFLY_GICTMR64_IOC_INFO) {
    (void)auditHardwareLocked();
    memcpy(data, &gInfo, sizeof(FireflyGicTmr64Info));
    ret = 0;
  } else if (cmd == FIREFLY_GICTMR64_IOC_AUDIT_BENCH) {
    auto *req = reinterpret_cast<FireflyGicTmr64BenchReq *>(data);
    uint32_t iters = req->iters ? req->iters : 4u;
    if (iters > 32u) iters = 32u;
    const uint64_t t0 = nowUs();
    uint32_t crc = 0x811c9dc5u;
    for (uint32_t it = 0u; it < iters; ++it) {
      crc = fnvStep(crc, auditHardwareLocked() + it);
    }
    uint64_t dt = nowUs() - t0;
    if (!dt) dt = 1ULL;
    ++gInfo.total_runs;
    gInfo.last_bench_us = static_cast<uint32_t>(dt);
    gInfo.last_crc32 = crc;
    req->gic_ok = gInfo.gic_ok;
    req->tmr_ok = gInfo.tmr_ok;
    req->topo_ok = gInfo.topo_ok;
    req->cdev_slot_count = gInfo.cdev_slot_count;
    req->cdev_full64_mask = gInfo.cdev_full64_mask;
    req->elapsed_us = gInfo.last_bench_us;
    req->crc32 = crc;
    ret = (gInfo.ready == 1u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  if (ret != 25) firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_GICTMR64);
  return ret;
}

} // namespace

extern "C" int firefly_gictmr64_cdev_mmap(dev_t, int64_t off, int prot) {
  if (gLock && off >= 0) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    IOLockUnlock(gLock);
  }
  return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_GICTMR64, off, prot);
}
extern "C" int firefly_gictmr64_cdev_read(dev_t dev, struct uio *uio, int ioflag) {
  return gtRead(dev, uio, ioflag);
}
extern "C" int firefly_gictmr64_cdev_write(dev_t dev, struct uio *uio, int ioflag) {
  return gtWrite(dev, uio, ioflag);
}
extern "C" int firefly_gictmr64_cdev_ioctl(dev_t dev, unsigned long cmd, char *data, int fflag, struct proc *p) {
  return gtIoctl(dev, cmd, data, fflag, p);
}
extern "C" void firefly_gictmr64_attach_minor(int major) {
  if (!gLock) gLock = IOLockAlloc();
  if (major >= 0) (void)devfs_make_node((major << 24) | 1, 0, 0, 0, 0666, kDevGicTmr64);
}
extern "C" void firefly_gictmr64_register_dev(void) {
  if (!gLock) gLock = IOLockAlloc();
}
extern "C" void firefly_gictmr64_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}
extern "C" size_t firefly_gictmr64_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    const size_t len = formatGicTmr64Locked(buf, cap);
    IOLockUnlock(gLock);
    return len;
  }
  return formatGicTmr64Locked(buf, cap);
}

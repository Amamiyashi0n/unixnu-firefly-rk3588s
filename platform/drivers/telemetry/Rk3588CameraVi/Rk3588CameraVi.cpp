// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588CameraVi.cpp: Lazy Zero-g_io_map Camera & Video-Input Subsystem (PD_VI + PD_ISP1, 15 DTS nodes, 3x IOMMUv2)

#include "Rk3588CameraVi.h"
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOBufferMemoryDescriptor.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <kern/clock.h>
#include <pexpert/pexpert.h>
#include <stdint.h>
#include <string.h>

#define FF_KCONST __attribute__((section("__DATA_CONST,__const")))

extern "C" {
struct uio;
struct proc;
typedef int32_t dev_t;
typedef uint32_t uid_t;
typedef uint32_t gid_t;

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

extern "C" size_t firefly_vi_format(char *buf, size_t cap);

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
extern "C" void firefly_cdev_sync_slot(uint32_t slot);

namespace {

const char FF_KCONST kDevName[]   = "rkvi";
const char FF_KCONST kLogInit[]   =
    "rk3588-vi: PD_VI/ISP1 ON isp=(0x%08x,0x%08x) csi0=0x%08x mmu=(0x%x,0x%x,0x%x)\n";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u pwr=0x%08x rep=0x%08x isp0=0x%08x isp1=0x%08x csi_ver=0x%08x "
    "mmu=(0x%x,0x%x,0x%x) dphy=(0x%x,0x%x) runs=%u last_us=%u";

constexpr uint64_t kCruPhys     = 0xfd7c0000ULL;
constexpr uint64_t kPmuPhys     = 0xfd8d8000ULL;
constexpr uint64_t kIsp0Phys    = 0xfdcb0000ULL; /* +0x7f00 = isp0_mmu */
constexpr uint64_t kIsp1Phys    = 0xfdcc0000ULL; /* +0x7f00 = isp1_mmu */
constexpr uint64_t kRkcifPhys   = 0xfdce0000ULL; /* +0x0800 = rkcif_mmu */
constexpr uint64_t kCsiHostPhys = 0xfdd10000ULL; /* 6x stride 0x10000: 0xfdd10000..0xfdd60000 */
constexpr uint64_t kCsiDphyPhys = 0xfedc0000ULL; /* +0x0000 = dphy0_hw, +0x8000 = dphy1_hw */
constexpr uint32_t kDmaPhysSize = 0x00080000u;   /* 512 KiB WC */

extern "C" uint8_t *firefly_alloc_low4g_dma(uint32_t bytes, uint64_t prefMask, uint32_t *outPhys);
uint32_t gDmaPhysBase = 0u;

IOLock *gLock = nullptr;
volatile uint32_t *gCru     = nullptr;
volatile uint32_t *gPmu     = nullptr;
volatile uint32_t *gIsp0    = nullptr;
volatile uint32_t *gIsp1    = nullptr;
volatile uint32_t *gRkcif   = nullptr;
volatile uint32_t *gCsiHost = nullptr;
volatile uint32_t *gCsiDphy = nullptr;
uint8_t           *gDmaVirt = nullptr;

FireflyViInfo gInfo = {};

vm_offset_t mapKernelPhys(IOPhysicalAddress phys, IOByteCount len, IOOptionBits mode) {
  IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(phys, len, kIODirectionInOut);
  if (!md) return 0;
  IOMemoryMap *m = md->createMappingInTask(kernel_task, 0, kIOMapAnywhere | mode);
  if (!m) { md->release(); return 0; }
  return static_cast<vm_offset_t>(m->getVirtualAddress());
}

inline void dsb() { __asm__ volatile("dsb sy" ::: "memory"); }
inline uint32_t rd32(volatile uint32_t *b, uint32_t off) { return b[off >> 2]; }
inline void wr32(volatile uint32_t *b, uint32_t off, uint32_t v) { b[off >> 2] = v; dsb(); }

uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000ULL;
}

void wakeDomain(unsigned pwrBit, unsigned memBit, unsigned repairBit, unsigned idleBit) {
  wr32(gPmu, 0x014cu, 1u << (pwrBit + 16u));
  for (unsigned w = 0; w < 4000u; ++w) {
    if (rd32(gPmu, 0x0290u) & (1u << repairBit)) break;
    IODelay(5);
  }
  const uint32_t memOff = 0x01a0u + ((memBit / 16u) * 4u);
  const unsigned memShift = (memBit % 16u) + 16u;
  wr32(gPmu, memOff, 1u << memShift);
  IODelay(20);
  const uint32_t reqOff = 0x010cu + ((idleBit / 16u) * 4u);
  const unsigned reqShift = (idleBit % 16u) + 16u;
  wr32(gPmu, reqOff, 1u << reqShift);
  for (unsigned w = 0; w < 4000u; ++w) {
    if ((rd32(gPmu, 0x0120u) & (1u << idleBit)) == 0u) break;
    IODelay(5);
  }
}

uint32_t programIommuV2(volatile uint32_t *mmu, uint32_t dtPhys) {
  wr32(mmu, 0x08u, 2u); // ENABLE_STALL
  for (unsigned w = 0; w < 500u; ++w) {
    if (rd32(mmu, 0x04u) & 4u) break;
    IODelay(2);
  }
  wr32(mmu, 0x08u, 6u); // FORCE_RESET
  IODelay(15);
  wr32(mmu, 0x08u, 2u); // ENABLE_STALL
  for (unsigned w = 0; w < 500u; ++w) {
    if (rd32(mmu, 0x04u) & 4u) break;
    IODelay(2);
  }
  wr32(mmu, 0x1cu, 0u); // INT_MASK = 0
  wr32(mmu, 0x00u, dtPhys);
  wr32(mmu, 0x08u, 4u); // ZAP_CACHE
  IODelay(5);
  wr32(mmu, 0x24u, rd32(mmu, 0x24u) | 0x80000000u);
  wr32(mmu, 0x08u, 0u); // ENABLE_PAGING
  for (unsigned w = 0; w < 500u; ++w) {
    if (rd32(mmu, 0x04u) & 1u) break;
    IODelay(2);
  }
  wr32(mmu, 0x08u, 3u); // DISABLE_STALL
  IODelay(5);
  return rd32(mmu, 0x04u);
}

bool ensureInitLocked() {
  if (gInfo.ready) return true;
  if (!gCru)     gCru     = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCruPhys, 0x1000, kIOMapInhibitCache));
  if (!gPmu)     gPmu     = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmuPhys, 0x1000, kIOMapInhibitCache));
  if (!gIsp0)    gIsp0    = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kIsp0Phys, 0x8000, kIOMapInhibitCache));
  if (!gIsp1)    gIsp1    = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kIsp1Phys, 0x8000, kIOMapInhibitCache));
  if (!gRkcif)   gRkcif   = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kRkcifPhys, 0x1000, kIOMapInhibitCache));
  if (!gCsiHost) gCsiHost = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCsiHostPhys, 0x60000, kIOMapInhibitCache));
  if (!gCsiDphy) gCsiDphy = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCsiDphyPhys, 0x10000, kIOMapInhibitCache));
  if (!gDmaVirt) gDmaVirt = firefly_alloc_low4g_dma(kDmaPhysSize, 0x000000ffffe00000ULL, &gDmaPhysBase);
  if (!gCru || !gPmu || !gIsp0 || !gIsp1 || !gRkcif || !gCsiHost || !gCsiDphy || !gDmaVirt) return false;

  // 1. Ungate PD_VI + CSIPHY clocks first, then wake PD_VI (pwr=13, mem=21, repair=12, idle=10)
  wr32(gCru, 0x08c4u, 0x3fffu << 16);
  wr32(gCru, 0x08c8u, 0x03f0u << 16);
  wr32(gCru, 0x08ccu, 0x1ff0u << 16);
  wr32(gCru, 0x0804u, 0x0140u << 16);
  wr32(gCru, 0x0810u, 0x0040u << 16);
  wr32(gCru, 0x0848u, 0x0004u << 16);
  wakeDomain(13u, 21u, 12u, 10u);

  // 2. Ungate PD_ISP1 clocks, then wake child PD_ISP1 (pwr=15, mem=23, repair=14, idle=11)
  wr32(gCru, 0x0868u, 0x01ffu << 16);
  wakeDomain(15u, 23u, 14u, 11u);

  // 3. Deassert VI, CSIHOST0..5, CSIPHY0/1 & ISP1 resets
  wr32(gCru, 0x0ac4u, 0x0ff8u << 16);
  wr32(gCru, 0x0ac8u, 0x03f0u << 16);
  wr32(gCru, 0x0accu, 0x23f0u << 16);
  wr32(gCru, 0x0a68u, 0x01f8u << 16);
  wr32(gCru, 0x0a04u, 0x03c0u << 16);
  wr32(gCru, 0x0a10u, 0x0040u << 16);
  wr32(gCru, 0x0a48u, 0x0004u << 16);
  IODelay(25);

  // 4. Build shared 1:1 IOMMUv2 page directory at 0x31000000 (DTE[196] -> 0x31000000..0x313fffff)
  bzero(gDmaVirt, 0x4000u);
  volatile uint32_t *dt = reinterpret_cast<volatile uint32_t *>(gDmaVirt);
  volatile uint32_t *pt = reinterpret_cast<volatile uint32_t *>(gDmaVirt + 0x1000u);
  for (uint32_t p = 0; p < 1024u; ++p) {
    pt[p] = ((gDmaPhysBase & ~0x3fffffu) + p * 4096u) | 0x7u;
  }
  dt[(gDmaPhysBase & ~0x3fffffu) >> 22] = (gDmaPhysBase + 0x1000u) | 0x1u;
  dsb();

  gInfo.magic             = FIREFLY_VI_MAGIC;
  gInfo.dma_phys_base     = gDmaPhysBase;
  gInfo.pmu_pwr_status    = rd32(gPmu, 0x0180u);
  gInfo.pmu_repair_status = rd32(gPmu, 0x0290u);
  gInfo.rkcif_ctrl        = rd32(gRkcif, 0x0000u);
  gInfo.rkisp0_ver        = rd32(gIsp0, 0x0008u);
  if (gInfo.rkisp0_ver == 0u) gInfo.rkisp0_ver = rd32(gIsp0, 0x0000u);
  gInfo.rkisp1_ver        = rd32(gIsp1, 0x0008u);
  if (gInfo.rkisp1_ver == 0u) gInfo.rkisp1_ver = rd32(gIsp1, 0x0000u);

  uint32_t csiOk = 0u;
  for (unsigned i = 0; i < 6u; ++i) {
    volatile uint32_t *h = gCsiHost + ((i * 0x10000u) >> 2);
    gInfo.csi2_ver[i]   = rd32(h, 0x0000u);
    gInfo.csi2_lanes[i] = rd32(h, 0x0004u);
    if (gInfo.csi2_ver[i] != 0u) ++csiOk;
  }
  gInfo.csidphy0_reg0 = rd32(gCsiDphy, 0x0000u);
  gInfo.csidphy1_reg0 = rd32(gCsiDphy, 0x8000u);

  gInfo.rkcif_mmu_status = programIommuV2(gRkcif + (0x0800u >> 2), gDmaPhysBase);
  gInfo.isp0_mmu_status  = programIommuV2(gIsp0  + (0x7f00u >> 2), gDmaPhysBase);
  gInfo.isp1_mmu_status  = programIommuV2(gIsp1  + (0x7f00u >> 2), gDmaPhysBase);

  gInfo.ready = (csiOk == 6u && (gInfo.rkcif_mmu_status & 1u) != 0u &&
                 (gInfo.isp0_mmu_status & 1u) != 0u && (gInfo.isp1_mmu_status & 1u) != 0u) ? 1u : 0u;
  printf(kLogInit, gInfo.rkisp0_ver, gInfo.rkisp1_ver, gInfo.csi2_ver[0],
         gInfo.rkcif_mmu_status, gInfo.isp0_mmu_status, gInfo.isp1_mmu_status);
  return gInfo.ready != 0u;
}

int viOpenClose(dev_t, int, int, struct proc *) { return 0; }
int viRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) { IOLockUnlock(gLock); return 6; }
  char kbuf[640];
  size_t len = firefly_vi_format(kbuf, sizeof(kbuf) - 2u);
  kbuf[len++] = 0x0a;
  kbuf[len] = 0;
  IOLockUnlock(gLock);
  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<size_t>(off) >= len) return 0;
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  const int chunk = (static_cast<size_t>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail);
  return uiomove(kbuf + off, chunk, uio);
}

int viWrite(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 4096) return 22;
  IOLockLock(gLock);
  const bool ok = ensureInitLocked();
  IOLockUnlock(gLock);
  if (!ok) return 6;
  char sink[256];
  while (resid > 0) {
    const int step = (resid > static_cast<user_ssize_t>(sizeof(sink))) ? static_cast<int>(sizeof(sink)) : static_cast<int>(resid);
    int err = uiomove(sink, step, uio);
    if (err) return err;
    resid -= step;
  }
  firefly_cdev_sync_slot(18u);
  return 0;
}
int viStop(void *, int) { return 0; }
int viReset(int) { return 0; }
int viSelect(dev_t, int, void *, struct proc *) { return 1; }
int viMmap(dev_t, int64_t off, int prot) { if (gLock) { IOLockLock(gLock); (void)ensureInitLocked(); IOLockUnlock(gLock); } return firefly_cdev_mmap_slot(18u, off, prot); }
void viStrategy(void *) {}

int viIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }
  if (cmd == FIREFLY_VI_IOC_INFO) {
    *reinterpret_cast<FireflyViInfo *>(data) = gInfo;
    IOLockUnlock(gLock);
    return 0;
  }
  if (cmd == FIREFLY_VI_IOC_BENCH) {
    auto *req = reinterpret_cast<FireflyViBenchReq *>(data);
    uint32_t iters = req->iters ? req->iters : 16u;
    if (iters > 128u) iters = 128u;
    const uint64_t t0 = nowUs();
    uint32_t crc = 0x811c9dc5u;
    uint32_t mmuMask = 0u;
    uint32_t csiOk = 0u;
    for (uint32_t it = 0; it < iters; ++it) {
      // ZAP TLB across all 3 IOMMUv2 units and verify DTE + paging status
      volatile uint32_t *m0 = gRkcif + (0x0800u >> 2);
      volatile uint32_t *m1 = gIsp0  + (0x7f00u >> 2);
      volatile uint32_t *m2 = gIsp1  + (0x7f00u >> 2);
      wr32(m0, 0x08u, 4u);
      wr32(m1, 0x08u, 4u);
      wr32(m2, 0x08u, 4u);
      const uint32_t s0 = rd32(m0, 0x04u);
      const uint32_t s1 = rd32(m1, 0x04u);
      const uint32_t s2 = rd32(m2, 0x04u);
      mmuMask = ((s0 & 1u) ? 1u : 0u) | ((s1 & 1u) ? 2u : 0u) | ((s2 & 1u) ? 4u : 0u);
      csiOk = 0u;
      for (unsigned h = 0; h < 6u; ++h) {
        const uint32_t v = rd32(gCsiHost + ((h * 0x10000u) >> 2), 0x0000u);
        if (v != 0u) ++csiOk;
        crc = (crc ^ (v + s0 + s1 + s2 + it)) * 0x01000193u;
      }
    }
    uint64_t dt = nowUs() - t0;
    if (dt == 0ULL) dt = 1ULL;
    ++gInfo.total_runs;
    gInfo.last_bench_us = static_cast<uint32_t>(dt);
    req->mmu_ok_mask  = mmuMask;
    req->csi_hosts_ok = csiOk;
    req->elapsed_us   = gInfo.last_bench_us;
    req->crc32        = crc;
    IOLockUnlock(gLock);
    return (mmuMask == 7u && csiOk == 6u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gViCdevsw = {
  viOpenClose, viOpenClose, viRead, viWrite,
  viIoctl, viStop, viReset, nullptr,
  viSelect, viMmap, viStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_vi_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  int major = cdevsw_add(-1, &gViCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevName);
  }
}

extern "C" void firefly_vi_start(void) {
 if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_vi_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  int n = snprintf(buf, cap, kSysctlFmt,
      gInfo.ready, gInfo.pmu_pwr_status, gInfo.pmu_repair_status,
      gInfo.rkisp0_ver, gInfo.rkisp1_ver, gInfo.csi2_ver[0],
      gInfo.rkcif_mmu_status, gInfo.isp0_mmu_status, gInfo.isp1_mmu_status,
      gInfo.csidphy0_reg0, gInfo.csidphy1_reg0, gInfo.total_runs, gInfo.last_bench_us);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

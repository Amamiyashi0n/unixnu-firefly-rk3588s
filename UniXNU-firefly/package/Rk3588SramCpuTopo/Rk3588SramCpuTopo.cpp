// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588SramCpuTopo.cpp: Lazy Zero-g_io_map RK3588S On-Die 956 KiB System Multimedia SRAM (sram@ff001000),
//                        ARMv8.2-A Heterogeneous Cluster / DSU-110 L3 / Cache & ISA Topology + 4 Cluster GRFs,
//                        All 6 MIPI-CSI2 Packet Host Receivers (0xfdd10000..0xfdd60000) &
//                        6-Ch 24 MHz 64-Bit RKTIMER vs CNTPCT_EL0 Cross-Calibration Driver
//                        (-Oz -fno-jump-tables -mgeneral-regs-only, 0 __cstring, 0 __TEXT,__const)

#include "Rk3588SramCpuTopo.h"
#include "../Rk3588NocQos/Rk3588NocQos.h"

#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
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
int uiomove(const char *cp, int n, struct uio *uio);
user_ssize_t uio_resid(struct uio *a_uio);
off_t uio_offset(struct uio *a_uio);
}

namespace {

const char FF_KCONST kDevSramCpu[] = "rksramcpu";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u syssram=0x%x(%uKB,march=%uw,mism=%u,rest=%u,bw=%uMBs,crc=0x%08x/0x%08x) "
    "cpu(midr=0x%llx,l1=%u/%uKB,l2=%uKB,l3=%uKB,pa=%ub,tg16=%u,isa=0x%x,cgrf=%u/4) "
    "csi2=%u/6(ver=0x%x,mask=0x%x,latch=0x%x) "
    "timer=0x%x(sync=%u,cnt=%u,rkt=%u) wr=%llu runs=%u last_us=%u";

constexpr uint64_t kCruPhys       = 0xfd7c0000ULL;
constexpr uint64_t kPmuPhys       = 0xfd8d8000ULL;
constexpr uint64_t kClusGrfPhys   = 0xfd590000ULL; /* covers litcore@+0, big0@+0x2000, big1@+0x4000, dsu@+0x8000 */
constexpr uint64_t kCsiHostPhys   = 0xfdd10000ULL; /* 6x stride 0x10000: 0xfdd10000..0xfdd60000 */
constexpr uint64_t kTimerPhys     = 0xfeae0000ULL; /* 6-ch 64-bit 24 MHz RKTIMER */
constexpr uint64_t kSysSramPhys   = 0xff001000ULL; /* 956 KiB Non-Secure syssram (0xff001000..0xff0effff) */
constexpr uint64_t kSysSramSize   = 0x000ef000ULL;
constexpr uint32_t kSramBenchOff  = 0x000eb000u;   /* 0xff0ec000..0xff0ecfff (16 KiB-aligned interior page) */

const uint32_t FF_KCONST kCsiHostPhysList[FIREFLY_SRAMCPU_CSI_HOST_COUNT] = {
  0xfdd10000u, 0xfdd20000u, 0xfdd30000u, 0xfdd40000u, 0xfdd50000u, 0xfdd60000u
};

const uint16_t FF_KCONST kClusGrfOffs[FIREFLY_SRAMCPU_CLUS_GRF_COUNT] = {
  0x0000u, 0x2000u, 0x4000u, 0x8000u
};

constexpr uint32_t kPmuReq0   = 0x010cu;
constexpr uint32_t kPmuReq1   = 0x0110u;
constexpr uint32_t kPmuIdle0  = 0x0120u;
constexpr uint32_t kPmuIdle1  = 0x0124u;
constexpr uint32_t kPmuPwr0   = 0x014cu;
constexpr uint32_t kPmuStatus = 0x0180u;
constexpr uint32_t kPmuMem0   = 0x01a0u;
constexpr uint32_t kPmuRepair = 0x0290u;

IOLock            *gLock      = nullptr;
volatile uint32_t *gCru       = nullptr;
volatile uint32_t *gPmu       = nullptr;
volatile uint32_t *gClusGrf   = nullptr;
volatile uint32_t *gCsiHost   = nullptr;
volatile uint32_t *gTimer     = nullptr;
volatile uint32_t *gSysSram   = nullptr;
FireflySramCpuInfo gInfo      = {};

vm_offset_t mapKernelPhys(IOPhysicalAddress phys, IOByteCount len, IOOptionBits mode) {
  IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(phys, len, kIODirectionInOut);
  if (!md) return 0;
  IOMemoryMap *m = md->createMappingInTask(kernel_task, 0, kIOMapAnywhere | mode);
  if (!m) { md->release(); return 0; }
  return static_cast<vm_offset_t>(m->getVirtualAddress());
}

inline void dsb() { __asm__ volatile("dsb sy" ::: "memory"); }
inline void isb() { __asm__ volatile("isb" ::: "memory"); }
inline uint32_t rd32(volatile uint32_t *b, uint32_t off) { return b[off >> 2]; }
inline void wr32(volatile uint32_t *b, uint32_t off, uint32_t v) { b[off >> 2] = v; dsb(); }

inline uint64_t readCntpct() {
  uint64_t v = 0;
  __asm__ volatile("isb" ::: "memory");
  __asm__ volatile("mrs %0, cntpct_el0" : "=r"(v));
  return v;
}

uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000ULL;
}

uint32_t crcStep(uint32_t crc, uint32_t word) {
  crc ^= word;
  for (unsigned b = 0; b < 8u; ++b) {
    const uint32_t mask = -(crc & 1u);
    crc = (crc >> 1u) ^ (0xedb88320u & mask);
  }
  return crc;
}

void wakeDomainLocked(uint32_t pwrBit, int memBit, int repairBit, int idleReg, int idleBit) {
  if ((rd32(gPmu, kPmuStatus) & (1u << pwrBit)) != 0u) {
    wr32(gPmu, kPmuPwr0, (1u << (pwrBit + 16u)));
    for (unsigned t = 0u; t < 300u; ++t) {
      if ((rd32(gPmu, kPmuStatus) & (1u << pwrBit)) == 0u) break;
      IODelay(5);
    }
  }
  if (memBit >= 0) {
    const uint32_t mOff = kPmuMem0 + (static_cast<uint32_t>(memBit / 16) * 4u);
    const uint32_t mBit = static_cast<uint32_t>(memBit % 16);
    wr32(gPmu, mOff, (1u << (mBit + 16u)));
    for (unsigned t = 0u; t < 300u; ++t) {
      if (repairBit < 0 || (rd32(gPmu, kPmuRepair) & (1u << static_cast<uint32_t>(repairBit))) != 0u) break;
      IODelay(5);
    }
  }
  if (idleReg >= 0 && idleBit >= 0) {
    const uint32_t reqOff = (idleReg == 0) ? kPmuReq0 : kPmuReq1;
    const uint32_t stOff  = (idleReg == 0) ? kPmuIdle0 : kPmuIdle1;
    const uint32_t b      = static_cast<uint32_t>(idleBit);
    if ((rd32(gPmu, stOff) & (1u << b)) != 0u) {
      wr32(gPmu, reqOff, (1u << (b + 16u)));
      for (unsigned t = 0u; t < 300u; ++t) {
        if ((rd32(gPmu, stOff) & (1u << b)) == 0u) break;
        IODelay(5);
      }
    }
  }
}

uint32_t decodeCacheKb(uint64_t ccsidr, bool ccidx) {
  const uint32_t lineShift = static_cast<uint32_t>(ccsidr & 0x7ULL) + 4u;
  uint64_t ways = 0ULL;
  uint64_t sets = 0ULL;
  if (ccidx) {
    ways = ((ccsidr >> 3) & 0x1fffffULL) + 1ULL;
    sets = ((ccsidr >> 32) & 0xffffffULL) + 1ULL;
  } else {
    ways = ((ccsidr >> 3) & 0x3ffULL) + 1ULL;
    sets = ((ccsidr >> 13) & 0x7fffULL) + 1ULL;
  }
  const uint64_t bytes = (ways * sets) << lineShift;
  return static_cast<uint32_t>(bytes >> 10);
}

bool ensureMappedLocked() {
  if (!gCru)     gCru     = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCruPhys, 0x2000, kIOMapInhibitCache));
  if (!gPmu)     gPmu     = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmuPhys, 0x1000, kIOMapInhibitCache));
  if (!gClusGrf) gClusGrf = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kClusGrfPhys, 0x10000, kIOMapInhibitCache));
  if (!gCsiHost) gCsiHost = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCsiHostPhys, 0x60000, kIOMapInhibitCache));
  if (!gTimer)   gTimer   = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kTimerPhys, 0x1000, kIOMapInhibitCache));
  if (!gSysSram) gSysSram = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kSysSramPhys, kSysSramSize, kIOMapInhibitCache));
  return (gCru && gPmu && gClusGrf && gCsiHost && gTimer && gSysSram);
}

void prepareDomainsLocked() {
  // Ensure PD_VCODEC, PD_RKVDEC0, PD_RKVDEC1, PD_VI & PD_ISP1 and bus/CSI2HOST clocks are ungated
  wr32(gCru, 0x0800u, 0xffff0000u);
  wr32(gCru, 0x0804u, 0xffff0000u);
  wr32(gCru, 0x08a0u, 0xffff0000u);
  wr32(gCru, 0x08a4u, 0xffff0000u);
  wakeDomainLocked(2u,  -1, -1, -1, -1);
  wakeDomainLocked(8u,  16,  7,  0,  6);
  wakeDomainLocked(9u,  17,  8,  0,  7);

  wr32(gCru, 0x08c4u, 0x3fff0000u);
  wr32(gCru, 0x08c8u, 0x03f00000u);
  wr32(gCru, 0x08ccu, 0x1ff00000u);
  wr32(gCru, 0x0868u, 0x0fff0000u);
  wakeDomainLocked(13u, 21, 12,  0, 10);
  wakeDomainLocked(15u, 23, 14,  0, 11);

  // Deassert CSIHOST0..5 APB resets ONLY if currently asserted
  if ((rd32(gCru, 0x0ac8u) & 0x03f0u) != 0u) wr32(gCru, 0x0ac8u, 0x03f00000u);
  if ((rd32(gCru, 0x0accu) & 0x23f0u) != 0u) wr32(gCru, 0x0accu, 0x23f00000u);
}

uint32_t auditHardwareLocked() {
  if (!ensureMappedLocked()) return 0u;
  prepareDomainsLocked();

  uint32_t masterCrc = 0xffffffffu;

  // 1. On-Die 956 KiB System Multimedia SRAM (0xff001000..0xff0effff)
  uint32_t p0Crc = 0xffffffffu;
  for (uint32_t i = 0; i < 64u; ++i) {
    p0Crc = crcStep(p0Crc, rd32(gSysSram, i * 0x1e00u));
  }
  uint32_t p1Crc = 0xffffffffu;
  for (uint32_t i = 0; i < 64u; ++i) {
    p1Crc = crcStep(p1Crc, rd32(gSysSram, 0x78000u + i * 0x1dc0u));
  }

  // Non-destructive 4 KiB (1,024 words = 4 x 256 words) save-march-restore at +0xeb000 (0xff0ec000)
  volatile uint32_t *benchWin = gSysSram + (kSramBenchOff >> 2);
  uint32_t saved[256];
  uint32_t mism = 0u;
  uint32_t restBad = 0u;
  uint64_t marchTicks = 0ULL;

  for (uint32_t blk = 0; blk < 4u; ++blk) {
    volatile uint32_t *wptr = benchWin + (blk * 256u);
    for (uint32_t i = 0; i < 256u; ++i) saved[i] = wptr[i];
    dsb();

    const uint64_t t0 = readCntpct();
    for (uint32_t i = 0; i < 256u; ++i) {
      wptr[i] = 0x55aa55aau ^ ((blk * 256u + i) * 0x9e3779b1u);
    }
    dsb();
    for (uint32_t i = 0; i < 256u; ++i) {
      const uint32_t exp = 0x55aa55aau ^ ((blk * 256u + i) * 0x9e3779b1u);
      if (wptr[i] != exp) ++mism;
    }
    for (uint32_t i = 0; i < 256u; ++i) {
      wptr[i] = ~(0x55aa55aau ^ ((blk * 256u + i) * 0x9e3779b1u));
    }
    dsb();
    for (uint32_t i = 0; i < 256u; ++i) {
      const uint32_t exp = ~(0x55aa55aau ^ ((blk * 256u + i) * 0x9e3779b1u));
      if (wptr[i] != exp) ++mism;
    }
    const uint64_t t1 = readCntpct();
    marchTicks += (t1 - t0);

    for (uint32_t i = 0; i < 256u; ++i) wptr[i] = saved[i];
    dsb();
    for (uint32_t i = 0; i < 256u; ++i) {
      if (wptr[i] != saved[i]) ++restBad;
    }
  }
  if (marchTicks == 0ULL) marchTicks = 1ULL;
  uint32_t bwMbs = static_cast<uint32_t>((16384ULL * 24000000ULL) / (marchTicks * 1048576ULL));
  if (bwMbs == 0u) bwMbs = 1u;

  gInfo.sram_phys_base   = static_cast<uint32_t>(kSysSramPhys);
  gInfo.sram_total_bytes = static_cast<uint32_t>(kSysSramSize);
  gInfo.sram_p0_bytes    = 0x00078000u;
  gInfo.sram_p1_bytes    = 0x00077000u;
  gInfo.sram_p0_crc32    = ~p0Crc;
  gInfo.sram_p1_crc32    = ~p1Crc;
  gInfo.sram_bench_phys  = static_cast<uint32_t>(kSysSramPhys) + kSramBenchOff;
  gInfo.sram_march_words = 1024u;
  gInfo.sram_mismatches  = mism;
  gInfo.sram_restored_ok = (restBad == 0u) ? 1u : 0u;
  gInfo.sram_march_ticks = static_cast<uint32_t>(marchTicks);
  gInfo.sram_bw_mbs      = bwMbs;
  masterCrc = crcStep(masterCrc, gInfo.sram_p0_crc32 ^ gInfo.sram_p1_crc32 ^ bwMbs);

  // 2. ARMv8.2-A Cluster / DSU-110 L3 / Cache & ISA Introspection + 4 Cluster GRFs
  uint64_t midr = 0, mpidr = 0, revidr = 0, clidr = 0, ctr = 0;
  uint64_t isar0 = 0, mmfr0 = 0, mmfr2 = 0, pfr0 = 0, cntfrq = 0;
  __asm__ volatile("mrs %0, midr_el1"         : "=r"(midr));
  __asm__ volatile("mrs %0, mpidr_el1"        : "=r"(mpidr));
  __asm__ volatile("mrs %0, revidr_el1"       : "=r"(revidr));
  __asm__ volatile("mrs %0, clidr_el1"        : "=r"(clidr));
  __asm__ volatile("mrs %0, ctr_el0"          : "=r"(ctr));
  __asm__ volatile("mrs %0, id_aa64isar0_el1" : "=r"(isar0));
  __asm__ volatile("mrs %0, id_aa64mmfr0_el1" : "=r"(mmfr0));
  __asm__ volatile("mrs %0, id_aa64mmfr2_el1" : "=r"(mmfr2));
  __asm__ volatile("mrs %0, id_aa64pfr0_el1"  : "=r"(pfr0));
  __asm__ volatile("mrs %0, cntfrq_el0"       : "=r"(cntfrq));

  uint64_t ccsL1D = 0, ccsL1I = 0, ccsL2 = 0, ccsL3 = 0;
  {
    uint64_t daif = 0, origSel = 0;
    __asm__ volatile("mrs %0, daif" : "=r"(daif) :: "memory");
    __asm__ volatile("msr daifset, #2" ::: "memory");
    __asm__ volatile("mrs %0, csselr_el1" : "=r"(origSel) :: "memory");
    uint64_t sel0 = 0ULL, sel1 = 1ULL, sel2 = 2ULL, sel4 = 4ULL;
    __asm__ volatile("msr csselr_el1, %0" :: "r"(sel0) : "memory");
    __asm__ volatile("isb" ::: "memory");
    __asm__ volatile("mrs %0, ccsidr_el1" : "=r"(ccsL1D) :: "memory");
    __asm__ volatile("msr csselr_el1, %0" :: "r"(sel1) : "memory");
    __asm__ volatile("isb" ::: "memory");
    __asm__ volatile("mrs %0, ccsidr_el1" : "=r"(ccsL1I) :: "memory");
    __asm__ volatile("msr csselr_el1, %0" :: "r"(sel2) : "memory");
    __asm__ volatile("isb" ::: "memory");
    __asm__ volatile("mrs %0, ccsidr_el1" : "=r"(ccsL2) :: "memory");
    __asm__ volatile("msr csselr_el1, %0" :: "r"(sel4) : "memory");
    __asm__ volatile("isb" ::: "memory");
    __asm__ volatile("mrs %0, ccsidr_el1" : "=r"(ccsL3) :: "memory");
    __asm__ volatile("msr csselr_el1, %0" :: "r"(origSel) : "memory");
    __asm__ volatile("isb" ::: "memory");
    __asm__ volatile("msr daif, %0" :: "r"(daif) : "memory");
  }

  const bool ccidx = (((mmfr2 >> 20) & 0xfULL) != 0ULL);
  gInfo.midr_el1          = midr;
  gInfo.mpidr_el1         = mpidr;
  gInfo.revidr_el1        = revidr;
  gInfo.clidr_el1         = clidr;
  gInfo.ctr_el0           = ctr;
  gInfo.id_aa64isar0_el1  = isar0;
  gInfo.id_aa64mmfr0_el1  = mmfr0;
  gInfo.id_aa64pfr0_el1   = pfr0;
  gInfo.cntfrq_hz         = static_cast<uint32_t>(cntfrq);
  gInfo.icache_line_bytes = 4u << static_cast<uint32_t>(ctr & 0xfULL);
  gInfo.dcache_line_bytes = 4u << static_cast<uint32_t>((ctr >> 16) & 0xfULL);
  gInfo.l1d_kb            = decodeCacheKb(ccsL1D, ccidx);
  gInfo.l1i_kb            = decodeCacheKb(ccsL1I, ccidx);
  gInfo.l2_kb             = decodeCacheKb(ccsL2,  ccidx);
  gInfo.l3_dsu_kb         = decodeCacheKb(ccsL3,  ccidx);

  const uint32_t paCode = static_cast<uint32_t>(mmfr0 & 0xfULL);
  gInfo.pa_bits    = (paCode == 2u) ? 40u : ((paCode == 1u) ? 36u : ((paCode >= 3u) ? 42u : 32u));
  gInfo.tgran16_ok = (((mmfr0 >> 20) & 0xfULL) != 0ULL) ? 1u : 0u;

  uint32_t isaMask = 0u;
  if (((isar0 >>  4) & 0xfULL) >= 1ULL) isaMask |= (1u << 0); /* AES */
  if (((isar0 >>  4) & 0xfULL) >= 2ULL) isaMask |= (1u << 1); /* PMULL */
  if (((isar0 >>  8) & 0xfULL) >= 1ULL) isaMask |= (1u << 2); /* SHA1 */
  if (((isar0 >> 12) & 0xfULL) >= 1ULL) isaMask |= (1u << 3); /* SHA256 */
  if (((isar0 >> 16) & 0xfULL) >= 1ULL) isaMask |= (1u << 4); /* CRC32 */
  if (((isar0 >> 20) & 0xfULL) >= 2ULL) isaMask |= (1u << 5); /* LSE Atomics */
  if (((isar0 >> 44) & 0xfULL) >= 1ULL) isaMask |= (1u << 6); /* DotProd */
  gInfo.isa_feat_mask = isaMask;

  uint32_t cgrfOk = 0u, cgrfMask = 0u;
  for (uint32_t i = 0; i < FIREFLY_SRAMCPU_CLUS_GRF_COUNT; ++i) {
    const uint32_t off = kClusGrfOffs[i];
    const uint32_t v = rd32(gClusGrf, off + 0x0000u) ^ rd32(gClusGrf, off + 0x0020u) ^ rd32(gClusGrf, off + 0x0030u);
    gInfo.cluster_grf_sample[i] = v;
    if (v != 0xffffffffu) {
      ++cgrfOk;
      cgrfMask |= (1u << i);
    }
    masterCrc = crcStep(masterCrc, v);
  }
  gInfo.cluster_grf_ok   = cgrfOk;
  gInfo.cluster_grf_mask = cgrfMask;

  // 3. All 6 Hardware MIPI-CSI2 Packet Host Receivers (0xfdd10000..0xfdd60000)
  uint32_t csiOk = 0u, csiMask = 0u, csiLatch = 0u;
  for (uint32_t i = 0; i < FIREFLY_SRAMCPU_CSI_HOST_COUNT; ++i) {
    const uint32_t hostOff = kCsiHostPhysList[i] - static_cast<uint32_t>(kCsiHostPhys);
    volatile uint32_t *h = gCsiHost + (hostOff >> 2);
    const uint32_t ver   = rd32(h, 0x0000u);
    const uint32_t lanes = (rd32(h, 0x0004u) & 0x3u) + 1u;
    const uint32_t phySt = rd32(h, 0x0014u);
    gInfo.csi2_version[i]   = ver;
    gInfo.csi2_lanes[i]     = lanes;
    gInfo.csi2_phy_state[i] = phySt;
    if (ver != 0u && ver != 0xffffffffu) {
      ++csiOk;
      csiMask |= (1u << i);
      const uint32_t origMsk = rd32(h, 0x0028u);
      wr32(h, 0x0028u, origMsk ^ 0x0fu);
      const uint32_t rdBack  = rd32(h, 0x0028u);
      wr32(h, 0x0028u, origMsk);
      if (((rdBack ^ origMsk) & 0x0fu) == 0x0fu) {
        csiLatch |= (1u << i);
      }
    }
    masterCrc = crcStep(masterCrc, ver ^ (lanes << 16) ^ phySt);
  }
  gInfo.csi2_hosts_ok   = csiOk;
  gInfo.csi2_ready_mask = csiMask;
  gInfo.csi2_latch_mask = csiLatch;

  // 4. 6-Ch 24 MHz 64-Bit RKTIMER (0xfeae0000) vs CNTPCT_EL0 Cross-Calibration
  uint32_t tMask = 0u;
  for (uint32_t ch = 0; ch < 6u; ++ch) {
    const uint32_t base = ch * 0x20u;
    if ((rd32(gTimer, base + 0x10u) & 1u) == 0u) {
      wr32(gTimer, base + 0x00u, 0xffffffffu);
      wr32(gTimer, base + 0x04u, 0xffffffffu);
      wr32(gTimer, base + 0x10u, 1u);
    }
    tMask |= (1u << ch);
  }
  const uint64_t c0 = readCntpct();
  const uint32_t r0 = rd32(gTimer, 0x0008u);
  IODelay(100);
  const uint64_t c1 = readCntpct();
  const uint32_t r1 = rd32(gTimer, 0x0008u);
  const uint32_t cDelta = static_cast<uint32_t>(c1 - c0);
  /* RKTIMER can count up or down depending on mode bit 1; take non-zero magnitude */
  const uint32_t rDelta = (r1 >= r0) ? (r1 - r0) : (r0 - r1);
  gInfo.timer_ch_mask       = tMask;
  gInfo.cntpct_delta_ticks  = cDelta;
  gInfo.rktimer_delta_ticks = rDelta;
  gInfo.timer_sync_ok       = (cDelta >= 1200u && rDelta >= 1200u) ? 1u : 0u;
  masterCrc = crcStep(masterCrc, cDelta ^ rDelta);

  gInfo.magic = FIREFLY_SRAMCPU_MAGIC;
  gInfo.ready = (gInfo.sram_mismatches == 0u &&
                 gInfo.sram_restored_ok == 1u &&
                 gInfo.l3_dsu_kb >= 1024u &&
                 gInfo.isa_feat_mask == 0x7fu &&
                 gInfo.cluster_grf_ok == FIREFLY_SRAMCPU_CLUS_GRF_COUNT &&
                 gInfo.csi2_hosts_ok == FIREFLY_SRAMCPU_CSI_HOST_COUNT &&
                 gInfo.csi2_latch_mask == 0x3fu &&
                 gInfo.timer_ch_mask == 0x3fu &&
                 gInfo.timer_sync_ok == 1u) ? 1u : 0u;
  return ~masterCrc;
}

size_t formatSramCpuLocked(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  int n = snprintf(
      buf, cap, kSysctlFmt,
      gInfo.ready, gInfo.sram_phys_base, gInfo.sram_total_bytes >> 10,
      gInfo.sram_march_words, gInfo.sram_mismatches, gInfo.sram_restored_ok,
      gInfo.sram_bw_mbs, gInfo.sram_p0_crc32, gInfo.sram_p1_crc32,
      static_cast<unsigned long long>(gInfo.midr_el1),
      gInfo.l1i_kb, gInfo.l1d_kb, gInfo.l2_kb, gInfo.l3_dsu_kb,
      gInfo.pa_bits, gInfo.tgran16_ok, gInfo.isa_feat_mask, gInfo.cluster_grf_ok,
      gInfo.csi2_hosts_ok, gInfo.csi2_version[0], gInfo.csi2_ready_mask, gInfo.csi2_latch_mask,
      gInfo.timer_ch_mask, gInfo.timer_sync_ok, gInfo.cntpct_delta_ticks, gInfo.rktimer_delta_ticks,
      static_cast<unsigned long long>(gInfo.total_writes), gInfo.total_runs, gInfo.last_bench_us);
  if (n < 0) return 0u;
  return (static_cast<size_t>(n) >= cap) ? (cap - 1u) : static_cast<size_t>(n);
}

int scOpenClose(dev_t, int, int, struct proc *) { return 0; }
int scStop(void *, int) { return 0; }
int scReset(int) { return 0; }
int scSelect(dev_t, int, void *, struct proc *) { return 1; }
void scStrategy(void *) {}

int scMmap(dev_t, int64_t off, int prot) {
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    IOLockUnlock(gLock);
  }
  return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_SRAMCPU, off, prot);
}

int scRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  if (!gInfo.ready) (void)auditHardwareLocked();
  char kbuf[1024] = {};
  size_t len = formatSramCpuLocked(kbuf, sizeof(kbuf) - 2u);
  IOLockUnlock(gLock);
  kbuf[len++] = '\n';
  kbuf[len]   = '\0';
  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<size_t>(off) >= len) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  const int toCopy = (static_cast<user_ssize_t>(avail) < resid) ? static_cast<int>(avail) : static_cast<int>(resid);
  const int err = uiomove(kbuf + off, toCopy, uio);
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_SRAMCPU);
  return err;
}

int scWrite(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 4096) return 22;
  char sink[256];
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
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_SRAMCPU);
  return 0;
}

int scIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gLock || !data) return 22;
  IOLockLock(gLock);
  if (cmd == FIREFLY_SRAMCPU_IOC_INFO) {
    (void)auditHardwareLocked();
    memcpy(data, &gInfo, sizeof(FireflySramCpuInfo));
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_SRAMCPU);
    return 0;
  }
  if (cmd == FIREFLY_SRAMCPU_IOC_AUDIT_BENCH) {
    auto *req = reinterpret_cast<FireflySramCpuBenchReq *>(data);
    uint32_t iters = req->iters ? req->iters : 4u;
    if (iters > 32u) iters = 32u;
    const uint64_t t0 = nowUs();
    uint32_t crc = 0x811c9dc5u;
    uint32_t totalMism = 0u;
    for (uint32_t it = 0u; it < iters; ++it) {
      const uint32_t stepCrc = auditHardwareLocked();
      totalMism += gInfo.sram_mismatches;
      crc = (crc ^ (stepCrc + it)) * 0x01000193u;
    }
    uint64_t dt = nowUs() - t0;
    if (!dt) dt = 1ULL;
    ++gInfo.total_runs;
    gInfo.last_bench_us    = static_cast<uint32_t>(dt);
    gInfo.last_crc32       = crc;
    req->sram_march_words  = 1024u * iters;
    req->sram_mismatches   = totalMism;
    req->sram_restored_ok  = gInfo.sram_restored_ok;
    req->sram_bw_mbs       = gInfo.sram_bw_mbs;
    req->l3_dsu_kb         = gInfo.l3_dsu_kb;
    req->isa_feat_mask     = gInfo.isa_feat_mask;
    req->cluster_grf_ok    = gInfo.cluster_grf_ok;
    req->csi2_hosts_ok     = gInfo.csi2_hosts_ok;
    req->csi2_latch_mask   = gInfo.csi2_latch_mask;
    req->timer_ch_mask     = gInfo.timer_ch_mask;
    req->timer_sync_ok     = gInfo.timer_sync_ok;
    req->elapsed_us        = gInfo.last_bench_us;
    req->crc32             = crc;
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_SRAMCPU);
    return (gInfo.ready == 1u && totalMism == 0u && req->sram_restored_ok == 1u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gSramCpuCdevsw = {
  scOpenClose, scOpenClose, scRead, scWrite,
  scIoctl, scStop, scReset, nullptr,
  scSelect, scMmap, scStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_sramcpu_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  const int major = cdevsw_add(-1, &gSramCpuCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevSramCpu);
  }
}

extern "C" void firefly_sramcpu_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_sramcpu_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    const size_t len = formatSramCpuLocked(buf, cap);
    IOLockUnlock(gLock);
    return len;
  }
  return formatSramCpuLocked(buf, cap);
}

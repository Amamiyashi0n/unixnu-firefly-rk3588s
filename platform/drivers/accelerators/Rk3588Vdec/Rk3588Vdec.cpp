// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Vdec.cpp: Bare-Metal macOS Sequoia XNU Driver for RK3588S Dual-Core RKVDEC2
//                 (rkvdec0@fdc38000 + rkvdec1@fdc48000 + rkvdec_ccu@fdc30000,
//                  VDPU381 H.264 High@L5.1 & HEVC Main@L5.1 @ 594 MHz,
//                  256x256, 640x360, 1920x1080, 4K Ultra-HD 3840x2160 DPB & Zero-IOMalloc Staging)
#include "Rk3588Vdec.h"
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOBufferMemoryDescriptor.h>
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
int uiomove(const char *cp, int n, struct uio *uio);
user_ssize_t uio_resid(struct uio *a_uio);
off_t uio_offset(struct uio *a_uio);
kern_return_t kernel_thread_start(thread_continue_t continuation, void *parameter, thread_t *new_thread);
void thread_set_thread_name(thread_t thread, const char *name);
void thread_deallocate(thread_t thread);
kern_return_t thread_terminate(thread_t thread);
thread_t current_thread(void);
}

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
extern "C" void firefly_cdev_sync_slot(uint32_t slot);
extern "C" unsigned long firefly_vdec_format(char *buf, unsigned long cap);

namespace {
#include "Rk3588VdecH264Template.inc"
#include "Rk3588VdecHevcTemplate.inc"
#include "Rk3588Vdec1080pTemplate.inc"
#include "Rk3588Vdec4kTemplate.inc"
#include "Rk3588VdecHdr10Template.inc"

const char __attribute__((section("__DATA_CONST,__const"))) kVdecStr0[] = "rk3588-vdec: RKVDEC2 @ 0xfdc38000+0xfdc48000 id=[0x%x,0x%x] clk=%uMHz mmu=[0x%x,0x%x,0x%x,0x%x] pass=0x%x major=%d\n";
const char __attribute__((section("__DATA_CONST,__const"))) kVdecStr1[] = "rk3588-vdec: failed to map 0x20000000 WC or 0x2d400000 WB carveout\n";
const char __attribute__((section("__DATA_CONST,__const"))) kVdecStr2[] = "rk3588-vdec: /dev/rkvdec registered (major=%d, lazy dual-core VDPU381 4K UHD IDR+P armed)\n";
const char __attribute__((section("__DATA_CONST,__const"))) kVdecStr3[] = "rkvdec";
const char __attribute__((section("__DATA_CONST,__const"))) kVdecStr4[] = "firefly-no-vdec";
const char __attribute__((section("__DATA_CONST,__const"))) kVdecStr5[] = "rk3588-vdec-init";
const char __attribute__((section("__DATA_CONST,__const"))) kVdecStr6[] = "rk3588-vdec-c1";
const char __attribute__((section("__DATA_CONST,__const"))) kVdecStr7[] = "ready=%u cores=0x%x clk_mhz=%u id=[0x%x,0x%x] mmu=[0x%x,0x%x,0x%x,0x%x] pass=0x%x frames=%u fps_1c=%u.%u fps_2c=%u.%u mpix_2c=%u";
const char __attribute__((section("__DATA_CONST,__const"))) kVdecStrErr[] = "rk3588-vdec: err c=%u rm=%u g=%u sta=0x%x r225=0x%x r226=0x%x xy=0x%x/0x%x get=0x%x(st=0x%x) axi=%u/%u cyc=%u dbg=0x%x/0x%x mmu=[0x%x@0x%x,0x%x@0x%x]\n";

constexpr uint64_t kCruPhys         = 0xfd7c0000ULL;
constexpr uint64_t kPmuPhys         = 0xfd8d8000ULL;
constexpr uint64_t kCcuPhys         = 0xfdc30000ULL;
constexpr uint64_t kVdecPhys[2]     = { 0xfdc38000ULL, 0xfdc48000ULL };
constexpr uint32_t kMmioPageSize    = 0x00004000u;

constexpr uint32_t kIommuPhysSize   = 0x00024000u; /* 144 KiB (16K-aligned) dynamic <4 GiB DT+PT */
constexpr uint32_t kDmaPhysBase     = 0x20000000u; /* IOVA base (physical pages dynamic 40-bit via IOMMUv2) */
constexpr uint32_t kDmaPhysSize     = 0x08000000u; /* 128 MiB dynamic (64 MiB/core, 0 B at boot) */
constexpr uint32_t kCoreStride      = 0x04000000u;

constexpr uint32_t kOffIommuDt      = 0x0000000u;
constexpr uint32_t kOffIommuPt      = 0x0001000u; /* 32 x 4 KiB = 128 KiB L2 PTs */
constexpr uint32_t kOffCabac        = 0x0030000u;
constexpr uint32_t kOffSps256       = 0x0034000u;
constexpr uint32_t kOffSps360       = 0x0038000u;
constexpr uint32_t kOffSps1080      = 0x003c000u;
constexpr uint32_t kOffSps2160      = 0x0040000u;
constexpr uint32_t kOffRps          = 0x0044000u;
constexpr uint32_t kOffHevcCabac    = 0x0048000u;
constexpr uint32_t kOffHevcPps256   = 0x0050000u;
constexpr uint32_t kOffHevcPps360   = 0x0054000u;
constexpr uint32_t kOffHevcPps1080  = 0x0058000u;
constexpr uint32_t kOffHevcPps2160  = 0x005c000u;
constexpr uint32_t kOffHevcRps      = 0x0060000u;
constexpr uint32_t kOffHevc10Pps1080 = 0x0064000u;
constexpr uint32_t kOffHevc10Pps2160 = 0x0068000u;
constexpr uint32_t kOffRcb          = 0x0080000u; /* 1 MiB RCB */
constexpr uint32_t kOffColmv0       = 0x0180000u; /* 9 MiB 4K ColMV 0 */
constexpr uint32_t kOffColmv1       = 0x0a80000u; /* 9 MiB 4K ColMV 1 */
constexpr uint32_t kOffStrm         = 0x1380000u; /* 4.5 MiB slice stream */
constexpr uint32_t kStrmCap         = 0x0480000u;
constexpr uint32_t kOffDecout0      = 0x1800000u; /* 18 MiB 4K DPB 0 */
constexpr uint32_t kOffDecout1      = 0x2a00000u; /* 18 MiB 4K DPB 1 */

constexpr uint32_t kStagePhysSize   = 0x01400000u; /* 20 MiB dynamic WB staging (0 B at boot) */
constexpr uint32_t kStageOutOff     = 0x00400000u;
constexpr uint32_t kMaxInBytes      = 0x00400000u;

constexpr uint32_t kPmuReq          = 0x010cu;
constexpr uint32_t kPmuAck          = 0x0118u;
constexpr uint32_t kPmuIdle         = 0x0120u;
constexpr uint32_t kPmuPwr          = 0x014cu;
constexpr uint32_t kPmuStatus       = 0x0180u;
constexpr uint32_t kPmuMemPwr       = 0x01a0u;
constexpr uint32_t kPmuMemSt        = 0x01f8u;
constexpr uint32_t kPmuRepair       = 0x0290u;

IOLock *gMutex                      = nullptr;
IOMemoryDescriptor *gCruDesc        = nullptr;
IOMemoryMap        *gCruMap         = nullptr;
IOMemoryDescriptor *gPmuDesc        = nullptr;
IOMemoryMap        *gPmuMap         = nullptr;
IOMemoryDescriptor *gCcuDesc        = nullptr;
IOMemoryMap        *gCcuMap         = nullptr;
IOMemoryDescriptor *gVdecDesc[2]    = { nullptr, nullptr };
IOMemoryMap        *gVdecMap[2]     = { nullptr, nullptr };
IOMemoryDescriptor *gIommuDesc      = nullptr;
IOMemoryMap        *gIommuMap       = nullptr;
uint32_t            gIommuPhys      = 0u;
IOMemoryDescriptor *gDmaDesc        = nullptr;
IOMemoryMap        *gDmaMap         = nullptr;
IOMemoryDescriptor *gStageDesc      = nullptr;
IOMemoryMap        *gStageMap       = nullptr;

volatile uint8_t *gIommuVirt        = nullptr;
volatile uint8_t *gCru              = nullptr;
volatile uint8_t *gPmu              = nullptr;
volatile uint8_t *gCcu              = nullptr;
volatile uint8_t *gLink[2]          = { nullptr, nullptr };
volatile uint8_t *gRegs[2]          = { nullptr, nullptr };
volatile uint8_t *gMmu[4]           = { nullptr, nullptr, nullptr, nullptr };
uint8_t          *gDmaVirt          = nullptr;
uint8_t          *gHeapIn           = nullptr;
uint8_t          *gBounce         = nullptr;
uint8_t          *gHeapOut          = nullptr;

int      gDevMajor                  = -1;
bool     gHwInited                  = false;
uint32_t gReady                     = 0;
uint32_t gCoreMask                  = 0;
uint32_t gClkMhz                    = 0;
uint32_t gHwId[2]                   = { 0, 0 };
uint32_t gMmuStatus[4]              = { 0, 0, 0, 0 };
uint32_t gBootPassMask              = 0;
volatile uint32_t gTotalFrames      = 0;
uint32_t gLast1cFpsX10              = 0;
uint32_t gLast2cFpsX10              = 0;
uint32_t gLast2cMpix                = 0;
uint32_t gStagedOutBytes            = 0;

IOLock           *gC1Lock           = nullptr;
volatile bool     gC1Run            = false;
volatile uint32_t gC1ResMode        = 0;
volatile uint32_t gC1SliceBytes     = 0;
volatile uint32_t gC1Iters          = 0;
volatile uint32_t gC1Errors         = 0;
volatile uint64_t gC1Cycles         = 0;

inline uint32_t rd32(volatile uint8_t *base, uint32_t off) {
  uint32_t v;
  __asm__ volatile("ldr %w0, [%1]" : "=r"(v) : "r"(base + off) : "memory");
  return v;
}

inline void wr32(volatile uint8_t *base, uint32_t off, uint32_t v) {
  __asm__ volatile("str %w0, [%1]" :: "r"(v), "r"(base + off) : "memory");
}

inline void dsbSy() {
  __asm__ volatile("dsb sy" ::: "memory");
}

uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000ULL;
}

inline void dcacheCleanInv(const void *p, size_t bytes) {
  if (!p || bytes == 0u) return;
  uintptr_t a = reinterpret_cast<uintptr_t>(p) & ~63ULL;
  const uintptr_t end = (reinterpret_cast<uintptr_t>(p) + bytes + 63ULL) & ~63ULL;
  for (; a < end; a += 64ULL) {
    __asm__ volatile("dc civac, %0" :: "r"(a) : "memory");
  }
  dsbSy();
}

void wcZero64(void *p, size_t bytes) {
  uint64_t *q = static_cast<uint64_t *>(p);
  const size_t n = bytes / 8u;
  for (size_t i = 0; i < n; ++i) q[i] = 0ULL;
  dcacheCleanInv(p, bytes);
}

void wcCopyAlignedSafe(uint8_t *dst, const uint8_t *src, size_t bytes) {
  if (bytes == 0u) return;
  if ((((uintptr_t)dst | (uintptr_t)src) & 7u) == 0u) {
    uint64_t *d64 = reinterpret_cast<uint64_t *>(dst);
    const uint64_t *s64 = reinterpret_cast<const uint64_t *>(src);
    const size_t n64 = bytes >> 3;
    for (size_t i = 0; i < n64; ++i) d64[i] = s64[i];
    for (size_t i = n64 << 3; i < bytes; ++i) dst[i] = src[i];
    return;
  }
  size_t pos = 0u;
  while (pos < bytes && (((uintptr_t)(dst + pos)) & 7u) != 0u) {
    dst[pos] = src[pos];
    ++pos;
  }
  const uint32_t sOff = static_cast<uint32_t>(((uintptr_t)(src + pos)) & 7u);
  if (sOff == 0u) {
    while (pos + 8u <= bytes) {
      *reinterpret_cast<uint64_t *>(dst + pos) = *reinterpret_cast<const uint64_t *>(src + pos);
      pos += 8u;
    }
  } else {
    const uint32_t sh = sOff * 8u;
    while (pos + 8u <= bytes) {
      const uint64_t *al = reinterpret_cast<const uint64_t *>(((uintptr_t)(src + pos)) & ~7ULL);
      *reinterpret_cast<uint64_t *>(dst + pos) = (al[0] >> sh) | (al[1] << (64u - sh));
      pos += 8u;
    }
  }
  while (pos < bytes) {
    dst[pos] = src[pos];
    ++pos;
  }
}

void wcCopyToDma(uint8_t *dst, const uint8_t *src, size_t bytes) {
  wcCopyAlignedSafe(dst, src, bytes);
  dcacheCleanInv(dst, bytes);
}

void wcCopyFromDma(uint8_t *dst, const uint8_t *src, size_t bytes) {
  dcacheCleanInv(src, bytes);
  wcCopyAlignedSafe(dst, src, bytes);
}

volatile uint8_t *mapPhysWindow(uint64_t pa, uint32_t sz, IOOptionBits cacheMode,
                                IOMemoryDescriptor **outDesc, IOMemoryMap **outMap) {
  IOMemoryDescriptor *d = IOMemoryDescriptor::withPhysicalAddress(
      static_cast<IOPhysicalAddress>(pa), sz, kIODirectionInOut);
  if (!d) return nullptr;
  if (d->prepare(kIODirectionInOut) != kIOReturnSuccess) {
    d->release();
    return nullptr;
  }
  IOMemoryMap *m = d->createMappingInTask(kernel_task, 0, kIOMapAnywhere | cacheMode);
  if (!m) {
    d->complete(kIODirectionInOut);
    d->release();
    return nullptr;
  }
  *outDesc = d;
  *outMap  = m;
  return reinterpret_cast<volatile uint8_t *>(m->getVirtualAddress());
}

bool ensureBuffersLocked() {
  if (gDmaVirt && gHeapIn && gHeapOut) return true;
  if (!gIommuVirt) {
    IOBufferMemoryDescriptor *id = IOBufferMemoryDescriptor::inTaskWithPhysicalMask(
        kernel_task,
        static_cast<IOOptionBits>(kIODirectionInOut) | static_cast<IOOptionBits>(kIOMemoryMapperNone) |
            kIOMemoryPhysicallyContiguous,
        kIommuPhysSize, 0x000000fffffff000ULL);
    if (!id) return false;
    if (id->prepare(kIODirectionInOut) != kIOReturnSuccess) { id->release(); return false; }
    IOByteCount ilen = 0u;
    const uint64_t ipa = id->getPhysicalSegment(0u, &ilen, kIOMemoryMapperNone);
    if (!ipa || ilen < kIommuPhysSize || (ipa & 0xfffULL) || (ipa + kIommuPhysSize) > 0x100000000ULL) {
      id->complete(kIODirectionInOut); id->release(); return false;
    }
    IOMemoryMap *im = id->createMappingInTask(kernel_task, 0, kIOMapAnywhere);
    if (!im) { id->complete(kIODirectionInOut); id->release(); return false; }
    gIommuDesc = id;
    gIommuMap  = im;
    gIommuPhys = static_cast<uint32_t>(ipa);
    gIommuVirt = reinterpret_cast<volatile uint8_t *>(im->getVirtualAddress());
  }
  if (!gDmaVirt) {
    IOBufferMemoryDescriptor *bd = IOBufferMemoryDescriptor::inTaskWithOptions(
        kernel_task, kIODirectionInOut, kDmaPhysSize, 4096u);
    if (!bd) return false;
    if (bd->prepare(kIODirectionInOut) != kIOReturnSuccess) { bd->release(); return false; }
    IOMemoryMap *bm = bd->createMappingInTask(kernel_task, 0, kIOMapAnywhere);
    if (!bm) { bd->complete(kIODirectionInOut); bd->release(); return false; }
    gDmaDesc = bd;
    gDmaMap  = bm;
    gDmaVirt = reinterpret_cast<uint8_t *>(bm->getVirtualAddress());
  }
  if (!gHeapIn) {
    IOBufferMemoryDescriptor *sd = IOBufferMemoryDescriptor::inTaskWithOptions(
        kernel_task, kIODirectionInOut, kStagePhysSize, 4096u);
    if (!sd) return false;
    if (sd->prepare(kIODirectionInOut) != kIOReturnSuccess) { sd->release(); return false; }
    IOMemoryMap *sm = sd->createMappingInTask(kernel_task, 0, kIOMapAnywhere);
    if (!sm) { sd->complete(kIODirectionInOut); sd->release(); return false; }
    gStageDesc = sd;
    gStageMap  = sm;
    uint8_t *sv = reinterpret_cast<uint8_t *>(sm->getVirtualAddress());
    gHeapIn  = sv;
    gHeapOut = sv + kStageOutOff;
    wcZero64(gHeapIn, kMaxInBytes);
  }
  return (gDmaVirt && gHeapIn && gHeapOut);
}

bool powerOnDomain(uint32_t pwrBit, int statusBit, int memBit, int repairBit, int idleBit) {
  if (memBit >= 0 && (rd32(gPmu, kPmuPwr) & (1u << pwrBit))) {
    if ((rd32(gPmu, kPmuMemSt) & (1u << memBit)) == 0u) {
      wr32(gPmu, kPmuMemPwr, (1u << (pwrBit + 16u)) | (1u << pwrBit));
      IODelay(20);
    }
    wr32(gPmu, kPmuMemPwr, (1u << (pwrBit + 16u)));
    IODelay(20);
  }
  wr32(gPmu, kPmuPwr, (1u << (pwrBit + 16u)));
  {
    const uint64_t dl = nowUs() + 30000ULL;
    while (nowUs() < dl) {
      const bool stOk = (statusBit < 0) || ((rd32(gPmu, kPmuStatus) & (1u << statusBit)) == 0u);
      const bool rpOk = (repairBit < 0) || ((rd32(gPmu, kPmuRepair) & (1u << repairBit)) != 0u);
      if (stOk && rpOk) break;
      IODelay(5);
    }
  }
  if (memBit >= 0) {
    wr32(gPmu, kPmuMemPwr, (1u << (pwrBit + 16u)));
    const uint64_t dl = nowUs() + 20000ULL;
    while (nowUs() < dl) {
      if ((rd32(gPmu, kPmuMemSt) & (1u << memBit)) == 0u) break;
      IODelay(5);
    }
  }
  if (repairBit >= 0 && ((rd32(gPmu, kPmuRepair) & (1u << repairBit)) == 0u)) {
    return false;
  }
  if (idleBit >= 0) {
    wr32(gPmu, kPmuReq, (1u << (idleBit + 16u)));
    const uint64_t dl = nowUs() + 30000ULL;
    while (nowUs() < dl) {
      if (((rd32(gPmu, kPmuAck) & (1u << idleBit)) == 0u) &&
          ((rd32(gPmu, kPmuIdle) & (1u << idleBit)) == 0u)) {
        return true;
      }
      IODelay(5);
    }
    return false;
  }
  return true;
}

void initCoreIommu(unsigned core) {
  const uint32_t dteAddrReg = (gIommuPhys & 0xfffff000u) | 1u;
  for (unsigned s = 0; s < 2u; ++s) {
    const unsigned m = core * 2u + s;
    if (!gMmu[m]) continue;
    wr32(gMmu[m], 0x08u, 2u);
    for (unsigned w = 0; w < 200u; ++w) {
      if (rd32(gMmu[m], 0x04u) & 4u) break;
      IODelay(2);
    }
    wr32(gMmu[m], 0x08u, 6u);
    IODelay(20);
    wr32(gMmu[m], 0x1cu, 0u);
    wr32(gMmu[m], 0x20u, 0x1fu);
    wr32(gMmu[m], 0x00u, dteAddrReg);
    wr32(gMmu[m], 0x08u, 4u);
    wr32(gMmu[m], 0x24u, rd32(gMmu[m], 0x24u) | 0x80000000u);
    dsbSy();
    wr32(gMmu[m], 0x08u, 0u);
    for (unsigned w = 0; w < 200u; ++w) {
      if (rd32(gMmu[m], 0x04u) & 1u) break;
      IODelay(2);
    }
    if (rd32(gMmu[m], 0x04u) & 4u) wr32(gMmu[m], 0x08u, 3u);
    IODelay(2);
    gMmuStatus[m] = rd32(gMmu[m], 0x04u);
  }
}

void initVdecIommu() {
  volatile uint32_t *dt = reinterpret_cast<volatile uint32_t *>(const_cast<uint8_t *>(gIommuVirt + kOffIommuDt));
  volatile uint32_t *pt = reinterpret_cast<volatile uint32_t *>(const_cast<uint8_t *>(gIommuVirt + kOffIommuPt));
  for (uint32_t i = 0; i < 1024u; ++i) dt[i] = 0u;
  for (uint32_t i = 0; i < 32u * 1024u; ++i) pt[i] = 0u;

  const uint32_t ptBasePhys = gIommuPhys + kOffIommuPt;
  const uint32_t baseDte    = kDmaPhysBase >> 22;
  for (uint32_t d = 0; d < 32u; ++d) {
    dt[baseDte + d] = ((ptBasePhys + d * 4096u) & 0xfffff000u) | 1u;
  }
  uint32_t pg = 0u;
  while (pg < 32u * 1024u) {
    IOByteCount segLen = 0u;
    const uint64_t segPa = gDmaDesc->getPhysicalSegment(static_cast<IOByteCount>(pg) << 12, &segLen, kIOMemoryMapperNone);
    if (segLen == 0u) break;
    const uint32_t nPages = static_cast<uint32_t>(segLen >> 12);
    for (uint32_t k = 0u; k < nPages && pg < 32u * 1024u; ++k, ++pg) {
      const uint64_t pa = segPa + (static_cast<uint64_t>(k) << 12);
      pt[pg] = static_cast<uint32_t>((pa & 0xfffff000ULL) |
                                     ((pa & 0xf00000000ULL) >> 24) |
                                     ((pa & 0xf000000000ULL) >> 32) | 7u);
    }
  }
  dcacheCleanInv(const_cast<const uint8_t *>(gIommuVirt), kIommuPhysSize);
  dsbSy();
  initCoreIommu(0u);
  initCoreIommu(1u);
}

void cruResetCore(unsigned core) {
  if (!gCru || !gCcu || core >= 2u || !gRegs[core]) return;
  const uint32_t coreMask = (core == 0u) ? 0x00010001u : 0x00020002u;
  wr32(gCcu, 0x004cu, coreMask);
  wr32(gRegs[core], 0x002cu, 0x00100000u);
  IODelay(10);
  wr32(gRegs[core], 0x0380u, 0u);
  if (core == 0u) {
    wr32(gCru, 0x0aa0u, 0x03980398u);
    IODelay(10);
    wr32(gCru, 0x0aa0u, 0x03980000u);
  } else {
    wr32(gCru, 0x0aa4u, 0x01cc01ccu);
    IODelay(10);
    wr32(gCru, 0x0aa4u, 0x01cc0000u);
  }
  IODelay(10);
  wr32(gCcu, 0x0054u, coreMask & 0x00030000u);
  wr32(gCcu, 0x004cu, coreMask & 0x00030000u);
  initCoreIommu(core);
}

uint32_t clampDecResMode(uint32_t rm) {
  return (rm <= FIREFLY_VDEC_RES_HEVC10_3840x2160) ? rm : FIREFLY_VDEC_RES_256x256;
}

bool isDecHevc10Mode(uint32_t rm) {
  return (rm == FIREFLY_VDEC_RES_HEVC10_1920x1080) || (rm == FIREFLY_VDEC_RES_HEVC10_3840x2160);
}

bool isDecHevcMode(uint32_t rm) {
  return isDecHevc10Mode(rm) ||
         (rm == FIREFLY_VDEC_RES_HEVC_256x256) ||
         (rm == FIREFLY_VDEC_RES_HEVC_640x360) ||
         (rm == FIREFLY_VDEC_RES_HEVC_1920x1080) ||
         (rm == FIREFLY_VDEC_RES_HEVC_3840x2160);
}

bool isDec2160Mode(uint32_t rm) {
  return (rm == FIREFLY_VDEC_RES_3840x2160) ||
         (rm == FIREFLY_VDEC_RES_HEVC_3840x2160) ||
         (rm == FIREFLY_VDEC_RES_HEVC10_3840x2160);
}

bool isDec1080Mode(uint32_t rm) {
  return (rm == FIREFLY_VDEC_RES_1920x1080) ||
         (rm == FIREFLY_VDEC_RES_HEVC_1920x1080) ||
         (rm == FIREFLY_VDEC_RES_HEVC10_1920x1080);
}

void decModeDims(uint32_t rm, uint32_t *outW, uint32_t *outH) {
  if (isDec2160Mode(rm)) {
    *outW = 3840u; *outH = 2160u;
  } else if (isDec1080Mode(rm)) {
    *outW = 1920u; *outH = 1080u;
  } else if (rm == FIREFLY_VDEC_RES_640x360 || rm == FIREFLY_VDEC_RES_HEVC_640x360) {
    *outW = 640u;  *outH = 360u;
  } else {
    *outW = 256u;  *outH = 256u;
  }
}

uint32_t stageAnnexBToCoreStrm(unsigned core, uint32_t resMode, const uint8_t *inBuf, uint32_t inLen, uint32_t dbgFlags = 0u) {
  if (inLen < 4u || inLen > kMaxInBytes) return 0u;
  const bool isHevc = isDecHevcMode(resMode);
  uint32_t slicePos = 0xffffffffu;
  for (uint32_t i = 0; i + 4u <= inLen; ++i) {
    if (inBuf[i] == 0u && inBuf[i + 1u] == 0u && inBuf[i + 2u] == 1u) {
      if (!isHevc) {
        const uint32_t nt = inBuf[i + 3u] & 0x1fu;
        if (nt == 1u || nt == 5u) { slicePos = i; break; }
      } else {
        const uint32_t nt = (inBuf[i + 3u] >> 1u) & 0x3fu;
        if (nt <= 21u) { slicePos = i; break; }
      }
    }
  }
  if (slicePos == 0xffffffffu) return 0u;
  if ((dbgFlags & 0x08u) != 0u && slicePos > 0u && inBuf[slicePos - 1u] == 0u) --slicePos;
  const uint32_t sliceLen = inLen - slicePos;
  if (sliceLen + 256u > kStrmCap) return 0u;
  uint8_t *strmDst = gDmaVirt + static_cast<size_t>(core) * kCoreStride + kOffStrm;
  wcCopyToDma(strmDst, inBuf + slicePos, sliceLen);
  const uint32_t padEnd = (sliceLen + 255u) & ~63u;
  for (uint32_t z = sliceLen; z < padEnd; ++z) strmDst[z] = 0u;
  dsbSy();
  return sliceLen;
}

bool runCoreDecodeHw(unsigned core, uint32_t resMode, uint32_t gopIdx, uint32_t sliceBytes,
                     uint32_t *outIrq, uint32_t *outUs, uint32_t *outCycles, uint32_t dbgFlags = 0u) {
  if (core >= 2u || !gRegs[core] || !gLink[core] || !gCcu || sliceBytes == 0u) return false;
  volatile uint8_t *regs  = gRegs[core];
  const bool isHevc10     = isDecHevc10Mode(resMode);
  const bool isHevc       = isDecHevcMode(resMode);
  const bool is2160       = isDec2160Mode(resMode);
  const bool is1080       = isDec1080Mode(resMode);
  const bool is360        = (resMode == FIREFLY_VDEC_RES_640x360 || resMode == FIREFLY_VDEC_RES_HEVC_640x360);
  const bool isP          = (gopIdx > 0u);
  const uint32_t curS     = isP ? (gopIdx & 1u) : 0u;
  const uint32_t refS     = isP ? ((gopIdx - 1u) & 1u) : 0u;

  const uint32_t coreMask   = (core == 0u) ? 0x00010001u : 0x00020002u;
  const uint32_t corePa     = kDmaPhysBase + core * kCoreStride;
  const uint32_t cabacPa    = corePa + (isHevc ? kOffHevcCabac : kOffCabac);
  const uint32_t spsPa      = corePa + (isHevc10
      ? (is2160 ? kOffHevc10Pps2160 : kOffHevc10Pps1080)
      : (isHevc ? (is2160 ? kOffHevcPps2160 : (is1080 ? kOffHevcPps1080 : (is360 ? kOffHevcPps360 : kOffHevcPps256)))
                : (is2160 ? kOffSps2160     : (is1080 ? kOffSps1080     : (is360 ? kOffSps360     : kOffSps256)))));
  const uint32_t rpsPa      = corePa + (isHevc ? kOffHevcRps : kOffRps);
  const uint32_t rcbPa      = corePa + kOffRcb;
  const uint32_t colmvCurPa = corePa + (curS ? kOffColmv1  : kOffColmv0);
  const uint32_t colmvRefPa = corePa + (refS ? kOffColmv1  : kOffColmv0);
  const uint32_t strmPa     = corePa + kOffStrm;
  const uint32_t decoutPa   = corePa + (curS ? kOffDecout1 : kOffDecout0);
  const uint32_t refPa      = corePa + (refS ? kOffDecout1 : kOffDecout0);
  const uint32_t *rcbOff    = isHevc10
      ? (is2160 ? kRkvdecHevc10RcbOff_3840x2160 : kRkvdecHevc10RcbOff_1920x1080)
      : (isHevc ? (is2160 ? kRkvdecHevcRcbOff_3840x2160 : (is1080 ? kRkvdecHevcRcbOff_1920x1080 : (is360 ? kRkvdecHevcRcbOff_640x360 : kRkvdecHevcRcbOff_256x256)))
                : (is2160 ? kRkvdecRcbOff_3840x2160     : (is1080 ? kRkvdecRcbOff_1920x1080     : (is360 ? kRkvdecRcbOff_640x360     : kRkvdecRcbOff_256x256))));

  if (!isHevc) {
    uint8_t *rpsVirt = gDmaVirt + static_cast<size_t>(core) * kCoreStride + kOffRps;
    for (uint32_t z = 0; z < 8u; ++z) reinterpret_cast<uint64_t *>(rpsVirt)[z] = 0ULL;
    if (isP) {
      const uint16_t fnWrap = static_cast<uint16_t>((gopIdx - 1u) & 0xffffu);
      rpsVirt[0]  = static_cast<uint8_t>(fnWrap & 0xffu);
      rpsVirt[1]  = static_cast<uint8_t>((fnWrap >> 8) & 0xffu);
      rpsVirt[36] = 0x10u;
    }
    dsbSy();
  }

  if (dbgFlags & 0x40u) cruResetCore(core);
  if (dbgFlags & 0x10u) {
    wr32(gLink[core], 0x0000u, 0x00010000u);
    wr32(gCcu, 0x0018u, 0x0u);
    wr32(gCcu, 0x0040u, 0x0u);
  } else {
    wr32(gLink[core], 0x0000u, 0x00030000u);
    wr32(gCcu, 0x0018u, 0x1u);
    wr32(gCcu, 0x0040u, 0x1u);
    wr32(gCcu, 0x0044u, coreMask);
  }

  wr32(regs, 0x051cu, 0x13u);
  wr32(regs, 0x055cu, 0x13u);
  wr32(regs, 0x059cu, 0x13u);
  wr32(regs, 0x0510u, 0x1u);
  wr32(regs, 0x0550u, 0x1u);
  wr32(regs, 0x0590u, 0x1u);

  wr32(regs, 8u  * 4u, 0u);
  wr32(regs, 9u  * 4u, isHevc ? 0x00000000u : 0x00000001u);
  wr32(regs, 10u * 4u, 0u);
  wr32(regs, 11u * 4u, 0x01000062u);
  uint32_t r12 = isHevc ? 0x00000083u : 0x00000182u;
  if (dbgFlags & 0x01u) r12 &= ~0x80u;
  if (dbgFlags & 0x02u) r12 &= ~0x01u;
  if (dbgFlags & 0x20u) r12 |= 0x100u;
  uint32_t r13 = isHevc10 ? (isP ? 0x00048201u : 0x01048201u) : (isP ? 0x00048203u : 0x01048203u);
  if (dbgFlags & 0x04u) r13 &= ~0x02u;
  wr32(regs, 12u * 4u, r12);
  wr32(regs, 13u * 4u, r13);
  wr32(regs, 14u * 4u, 0u);
  wr32(regs, 15u * 4u, 0u);
  wr32(regs, 16u * 4u, ((sliceBytes + 15u) & ~15u) + (isHevc ? 64u : 0u));
  wr32(regs, 17u * 4u, (isHevc && !(dbgFlags & 0x80u)) ? 0x00000001u : 0x00003fffu);
  const uint32_t r18 = isHevc10 ? (is2160 ? 0x130u : 0xb0u)
                                : (is2160 ? 0xf0u  : (is1080 ? 0x78u : (is360 ? 0x28u : 0x10u)));
  const uint32_t r20 = isHevc10 ? (is2160 ? 0x000a0500u : 0x0002e680u)
                                : (is2160 ? 0x0007e900u
                                          : (is1080 ? (isHevc ? 0x0001fa40u : 0x0001fe00u)
                                                    : (is360  ? (isHevc ? 0x00003840u : 0x00003980u) : 0x00001000u)));
  wr32(regs, 18u * 4u, r18);
  wr32(regs, 19u * 4u, r18);
  wr32(regs, 20u * 4u, r20);
  wr32(regs, 21u * 4u, (isHevc && isP) ? 0x00000004u : 0x00000006u);
  for (uint32_t r = 22u; r <= 25u; ++r) wr32(regs, r * 4u, 0u);
  wr32(regs, 26u * 4u, 0x800fffefu);
  wr32(regs, 27u * 4u, 0u);
  wr32(regs, 28u * 4u, (core << 16));
  for (uint32_t r = 29u; r <= 31u; ++r) wr32(regs, r * 4u, 0u);
  wr32(regs, 32u * 4u, isHevc10 ? 0x0003ffffu : 0x00ffffffu);

  for (uint32_t r = 64u; r <= 112u; ++r) {
    wr32(regs, r * 4u, (isHevc && r == 103u) ? 0x0000ffffu : 0u);
  }
  if (isP) {
    if (!isHevc) {
      wr32(regs, 65u * 4u, gopIdx * 2u);
      wr32(regs, 66u * 4u, gopIdx * 2u);
      wr32(regs, 67u * 4u, (gopIdx - 1u) * 2u);
      wr32(regs, 68u * 4u, (gopIdx - 1u) * 2u);
      wr32(regs, 99u * 4u, 0x0000000eu);
    } else {
      wr32(regs, 65u * 4u, gopIdx);
      wr32(regs, 67u * 4u, gopIdx - 1u);
      wr32(regs, 99u * 4u, 0x00000001u);
    }
  }

  wr32(regs, 128u * 4u, strmPa);
  wr32(regs, 129u * 4u, strmPa);
  wr32(regs, 130u * 4u, decoutPa);
  wr32(regs, 131u * 4u, colmvCurPa);
  wr32(regs, 132u * 4u, isP ? refPa : decoutPa);
  for (uint32_t i = 0u; i < 10u; ++i) wr32(regs, (133u + i) * 4u, rcbPa + rcbOff[i]);
  for (uint32_t r = 143u; r <= 160u; ++r) wr32(regs, r * 4u, 0u);
  wr32(regs, 161u * 4u, spsPa);
  wr32(regs, 162u * 4u, 0u);
  wr32(regs, 163u * 4u, rpsPa);
  for (uint32_t r = 164u; r <= 179u; ++r) wr32(regs, r * 4u, isP ? refPa : decoutPa);
  wr32(regs, 180u * 4u, (dbgFlags & 0x20u) ? rpsPa : 0u);
  for (uint32_t r = 181u; r <= 196u; ++r) wr32(regs, r * 4u, isP ? colmvRefPa : colmvCurPa);
  wr32(regs, 197u * 4u, cabacPa);

  wr32(regs, 200u * 4u, isP ? 0u : 0x33333333u);
  wr32(regs, 201u * 4u, isP ? 0u : 0x33333333u);
  wr32(regs, 202u * 4u, (isP || isHevc) ? 0u : 0x33333333u);
  wr32(regs, 203u * 4u, (isP || isHevc) ? 0u : 0x33333333u);
  wr32(regs, 204u * 4u, 0u);

  wr32(regs, 256u * 4u, 0x0000000bu);
  wr32(regs, 257u * 4u, 0x00000001u);
  for (uint32_t r = 258u; r <= 269u; ++r) wr32(regs, r * 4u, 0u);
  wr32(regs, 270u * 4u, 0x311300ffu);
  for (uint32_t r = 271u; r <= 277u; ++r) wr32(regs, r * 4u, 0u);

  wr32(regs, 0x0380u, 0u);
  if (gMmu[core * 2u + 0u]) wr32(gMmu[core * 2u + 0u], 0x08u, 4u);
  if (gMmu[core * 2u + 1u]) wr32(gMmu[core * 2u + 1u], 0x08u, 4u);
  wr32(gCcu, 0x0048u, coreMask);
  dsbSy();

  const uint64_t t0 = nowUs();
  wr32(regs, 0x0028u, 0x00000001u);

  uint32_t sta = 0;
  const uint64_t dl = t0 + 500000ULL;
  do {
    sta = rd32(regs, 0x0380u);
    if (sta & 0x000000f6u) break;
    IODelay(2);
  } while (nowUs() < dl);
  const uint64_t dtUs = nowUs() - t0;
  const uint32_t cyc  = rd32(regs, 0x041cu);
  wr32(regs, 0x0380u, 0u);

  if (outIrq)    *outIrq    = sta;
  if (outUs)     *outUs     = static_cast<uint32_t>(dtUs > 0 ? dtUs : 1ULL);
  if (outCycles) *outCycles = cyc;

  const bool ok = ((sta & 0x04u) != 0u) && ((sta & 0xf0u) == 0u);
  if (!ok) {
    const uint32_t r225 = rd32(regs, 225u * 4u);
    const uint32_t r226 = rd32(regs, 226u * 4u);
    const uint32_t r228 = rd32(regs, 228u * 4u);
    const uint32_t r229 = rd32(regs, 229u * 4u);
    const uint32_t dget = rd32(regs, 128u * 4u);
    const uint32_t ard  = rd32(regs, 261u * 4u);
    const uint32_t awr  = rd32(regs, 262u * 4u);
    const uint32_t r272 = rd32(regs, 272u * 4u);
    const uint32_t r273 = rd32(regs, 273u * 4u);
    const uint32_t m0s  = gMmu[core * 2u + 0u] ? rd32(gMmu[core * 2u + 0u], 0x04u) : 0u;
    const uint32_t m0p  = gMmu[core * 2u + 0u] ? rd32(gMmu[core * 2u + 0u], 0x0cu) : 0u;
    const uint32_t m1s  = gMmu[core * 2u + 1u] ? rd32(gMmu[core * 2u + 1u], 0x04u) : 0u;
    const uint32_t m1p  = gMmu[core * 2u + 1u] ? rd32(gMmu[core * 2u + 1u], 0x0cu) : 0u;
    printf(kVdecStrErr, core, resMode, gopIdx, sta, r225, r226, r228, r229,
           dget, strmPa, ard, awr, cyc, r272, r273, m0s, m0p, m1s, m1p);
    cruResetCore(core);
  }
  return ok;
}

void core1WorkerMain(void *, wait_result_t) {
  for (;;) {
    IOLockLock(gC1Lock);
    while (!gC1Run) {
      IOLockSleep(gC1Lock, const_cast<bool *>(&gC1Run), THREAD_UNINT);
    }
    const uint32_t resMode = gC1ResMode;
    const uint32_t slBytes = gC1SliceBytes;
    const uint32_t iters   = gC1Iters;
    IOLockUnlock(gC1Lock);

    uint32_t errs = 0;
    uint64_t cycSum = 0;
    for (uint32_t i = 0; i < iters; ++i) {
      uint32_t cyc = 0;
      if (!runCoreDecodeHw(1u, resMode, 0u, slBytes, nullptr, nullptr, &cyc)) {
        ++errs;
        break;
      }
      cycSum += cyc;
    }

    IOLockLock(gC1Lock);
    gC1Errors = errs;
    gC1Cycles = cycSum;
    gC1Run    = false;
    IOLockWakeup(gC1Lock, const_cast<uint32_t *>(&gC1Iters), true);
    IOLockUnlock(gC1Lock);
  }
}

bool ensureHwLocked() {
  if (gHwInited) return (gReady == 1u);
  if (!ensureBuffersLocked()) return false;
  gHwInited = true;

  gCru = mapPhysWindow(kCruPhys, kMmioPageSize, kIOMapInhibitCache, &gCruDesc, &gCruMap);
  gPmu = mapPhysWindow(kPmuPhys, kMmioPageSize, kIOMapInhibitCache, &gPmuDesc, &gPmuMap);
  gCcu = mapPhysWindow(kCcuPhys, kMmioPageSize, kIOMapInhibitCache, &gCcuDesc, &gCcuMap);
  for (unsigned c = 0; c < 2u; ++c) {
    gLink[c] = mapPhysWindow(kVdecPhys[c], kMmioPageSize, kIOMapInhibitCache, &gVdecDesc[c], &gVdecMap[c]);
    if (gLink[c]) {
      gRegs[c]           = gLink[c] + 0x0100u;
      gMmu[c * 2u + 0u]  = gLink[c] + 0x0700u;
      gMmu[c * 2u + 1u]  = gLink[c] + 0x0740u;
    }
  }
  if (!gCru || !gPmu || !gCcu || !gRegs[0] || !gRegs[1] || !gDmaVirt) return false;

  (void)powerOnDomain(2u,  -1, -1, 1, -1);
  (void)powerOnDomain(10u, -1, 18, 9, 8);
  const bool pd0 = powerOnDomain(8u, -1, 16, 7, 6);
  const bool pd1 = powerOnDomain(9u, -1, 17, 8, 7);

  wr32(gCru, 0x08b0u, 0xffff0000u);
  wr32(gCru, 0x0464u, 0xffff0204u);
  wr32(gCru, 0x0468u, 0x1fff0041u);
  wr32(gCru, 0x046cu, 0x003f0001u);
  wr32(gCru, 0x08a0u, 0x03ff0000u);
  IODelay(10);
  wr32(gCru, 0x0aa0u, 0x03fc0000u);
  IODelay(20);

  wr32(gCru, 0x0474u, 0x7fff0204u);
  wr32(gCru, 0x0478u, 0x1fff0081u);
  wr32(gCru, 0x08a4u, 0x01ff0000u);
  IODelay(10);
  wr32(gCru, 0x0aa4u, 0x01fc0000u);
  IODelay(20);

  gClkMhz   = 594u;
  gHwId[0]  = rd32(gRegs[0], 0x0000u);
  gHwId[1]  = rd32(gRegs[1], 0x0000u);
  gCoreMask = (pd0 && gHwId[0] != 0u ? 1u : 0u) | (pd1 && gHwId[1] != 0u ? 2u : 0u);

  for (unsigned c = 0; c < 2u; ++c) {
    uint8_t *slot = gDmaVirt + static_cast<size_t>(c) * kCoreStride;
    wcZero64(slot + kOffCabac,       0x001000u);
    wcZero64(slot + kOffSps256,      0x004000u);
    wcZero64(slot + kOffSps360,      0x004000u);
    wcZero64(slot + kOffSps1080,     0x004000u);
    wcZero64(slot + kOffSps2160,     0x004000u);
    wcZero64(slot + kOffRps,         0x001000u);
    wcZero64(slot + kOffHevcCabac,   0x008000u);
    wcZero64(slot + kOffHevcPps256,  0x004000u);
    wcZero64(slot + kOffHevcPps360,  0x004000u);
    wcZero64(slot + kOffHevcPps1080, 0x004000u);
    wcZero64(slot + kOffHevcPps2160,   0x004000u);
    wcZero64(slot + kOffHevcRps,       0x001000u);
    wcZero64(slot + kOffHevc10Pps1080, 0x004000u);
    wcZero64(slot + kOffHevc10Pps2160, 0x004000u);
    wcZero64(slot + kOffRcb,         0x100000u);
    wcZero64(slot + kOffColmv0,      0x900000u);
    wcZero64(slot + kOffColmv1,      0x900000u);
    wcZero64(slot + kOffStrm,        0x080000u);
    wcCopyToDma(slot + kOffCabac, kRkvdecCabacTbl, sizeof(kRkvdecCabacTbl));
    for (uint32_t i = 0; i < 256u; ++i) {
      wcCopyToDma(slot + kOffSps256  + i * 48u, kRkvdecSpsPps48_256x256,   48u);
      wcCopyToDma(slot + kOffSps360  + i * 48u, kRkvdecSpsPps48_640x360,   48u);
      wcCopyToDma(slot + kOffSps1080 + i * 48u, kRkvdecSpsPps48_1920x1080, 48u);
      wcCopyToDma(slot + kOffSps2160 + i * 48u, kRkvdecSpsPps48_3840x2160, 48u);
    }
    wcCopyToDma(slot + kOffHevcCabac, kRkvdecHevcCabacTbl, sizeof(kRkvdecHevcCabacTbl));
    for (uint32_t i = 0; i < 64u; ++i) {
      wcCopyToDma(slot + kOffHevcPps256  + i * 112u, kRkvdecHevcSpsPps112_256x256,   112u);
      wcCopyToDma(slot + kOffHevcPps360  + i * 112u, kRkvdecHevcSpsPps112_640x360,   112u);
      wcCopyToDma(slot + kOffHevcPps1080 + i * 112u, kRkvdecHevcSpsPps112_1920x1080, 112u);
      wcCopyToDma(slot + kOffHevcPps2160   + i * 112u, kRkvdecHevcSpsPps112_3840x2160,   112u);
      wcCopyToDma(slot + kOffHevc10Pps1080 + i * 112u, kRkvdecHevc10SpsPps112_1920x1080, 112u);
      wcCopyToDma(slot + kOffHevc10Pps2160 + i * 112u, kRkvdecHevc10SpsPps112_3840x2160, 112u);
    }
  }
  initVdecIommu();

  gBootPassMask = gCoreMask;
  gReady = (gCoreMask == 3u) ? 1u : 0u;
  printf(kVdecStr0, gHwId[0], gHwId[1], gClkMhz,
         gMmuStatus[0], gMmuStatus[1], gMmuStatus[2], gMmuStatus[3],
         gBootPassMask, gDevMajor);
  return (gReady == 1u);
}

int rkvdecOpenClose(dev_t, int, int, struct proc *) { return 0; }
int rkvdecStubStop(void *, int) { return 0; }
int rkvdecStubReset(int) { return 0; }
int rkvdecStubSelect(dev_t, int, void *, struct proc *) { return 1; }
int rkvdecStubMmap(dev_t, int64_t off, int prot) { if (gMutex) { IOLockLock(gMutex); (void)ensureHwLocked(); IOLockUnlock(gMutex); } return firefly_cdev_mmap_slot(8u, off, prot); }
void rkvdecStubStrategy(void *) {}

int rkvdecRead(dev_t, struct uio *uio, int) {
  if (!gMutex || !gBounce) return 6;
  IOLockLock(gMutex);
  if (!ensureBuffersLocked()) { IOLockUnlock(gMutex); return 12; }
  if (gStagedOutBytes == 0u) {
    (void)ensureHwLocked();
    IOLockUnlock(gMutex);
    char kbuf[640];
    unsigned long len = firefly_vdec_format(kbuf, sizeof(kbuf) - 2u);
    kbuf[len++] = 0x0a; kbuf[len] = 0;
    const off_t off0 = uio_offset(uio);
    if (off0 < 0 || static_cast<unsigned long>(off0) >= len) return 0;
    const user_ssize_t r0 = uio_resid(uio);
    if (r0 <= 0) return 0;
    const unsigned long av0 = len - static_cast<unsigned long>(off0);
    const int ch0 = (static_cast<unsigned long>(r0) < av0) ? static_cast<int>(r0) : static_cast<int>(av0);
    return uiomove(kbuf + off0, ch0, uio);
  }
  off_t off = uio_offset(uio);
  if (off < 0 || static_cast<uint64_t>(off) >= gStagedOutBytes) { IOLockUnlock(gMutex); return 0; }
  size_t rem = static_cast<size_t>(uio_resid(uio));
  const size_t avail = gStagedOutBytes - static_cast<size_t>(off);
  if (rem > avail) rem = avail;
  int rc = 0;
  while (rem > 0u && rc == 0) {
    const size_t step = (rem > 65536u) ? 65536u : rem;
    wcCopyFromDma(gBounce, gHeapOut + off, step);
    rc = uiomove(reinterpret_cast<const char *>(gBounce), static_cast<int>(step), uio);
    off += static_cast<off_t>(step);
    rem -= step;
  }
  IOLockUnlock(gMutex);
  return rc;
}

int rkvdecWrite(dev_t, struct uio *uio, int) {
  if (!gMutex || !gBounce) return 6;
  IOLockLock(gMutex);
  if (!ensureBuffersLocked()) { IOLockUnlock(gMutex); return 12; }
  off_t off = uio_offset(uio);
  if (off < 0 || static_cast<uint64_t>(off) >= kMaxInBytes) { IOLockUnlock(gMutex); return 28; }
  size_t rem = static_cast<size_t>(uio_resid(uio));
  const size_t avail = kMaxInBytes - static_cast<size_t>(off);
  if (rem > avail) rem = avail;
  int rc = 0;
  while (rem > 0u && rc == 0) {
    const size_t step = (rem > 65536u) ? 65536u : rem;
    rc = uiomove(reinterpret_cast<char *>(gBounce), static_cast<int>(step), uio);
    if (rc == 0) wcCopyToDma(gHeapIn + off, gBounce, step);
    off += static_cast<off_t>(step);
    rem -= step;
  }
  IOLockUnlock(gMutex);
  if (rc == 0) firefly_cdev_sync_slot(8u);
  return rc;
}

int rkvdecIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gMutex || !data) return 22;

  if (cmd == FIREFLY_VDEC_IOC_INFO) {
    IOLockLock(gMutex);
    (void)ensureHwLocked();
    FireflyVdecInfo *inf = reinterpret_cast<FireflyVdecInfo *>(data);
    inf->magic           = FIREFLY_VDEC_MAGIC;
    inf->ready           = gReady;
    inf->core_mask       = gCoreMask;
    inf->clk_mhz         = gClkMhz;
    inf->hw_id[0]        = gHwId[0];
    inf->hw_id[1]        = gHwId[1];
    for (unsigned i = 0; i < 4u; ++i) inf->mmu_status[i] = gMmuStatus[i];
    inf->boot_pass_mask  = gBootPassMask;
    inf->dma_phys_base   = kDmaPhysBase;
    inf->dma_phys_size   = kDmaPhysSize;
    inf->total_frames    = __atomic_load_n(&gTotalFrames, __ATOMIC_RELAXED);
    inf->last_1c_fps_x10 = gLast1cFpsX10;
    inf->last_2c_fps_x10 = gLast2cFpsX10;
    inf->last_2c_mpix    = gLast2cMpix;
    IOLockUnlock(gMutex);
    return 0;
  }

  if (cmd == FIREFLY_VDEC_IOC_DECODE) {
    FireflyVdecDecodeReq *req = reinterpret_cast<FireflyVdecDecodeReq *>(data);
    const uint32_t core     = (req->core_sel & 1u);
    const uint32_t dbgFlags = ((req->core_sel >> 8u) & 0xffu);
    const uint32_t gopIdx   = (req->core_sel >> 16u);
    const uint32_t resMode  = clampDecResMode(req->res_mode);
    const bool     isHevc10 = isDecHevc10Mode(resMode);
    const bool     isHevc   = isDecHevcMode(resMode);
    const bool     is2160   = isDec2160Mode(resMode);
    const bool     is1080   = isDec1080Mode(resMode);
    const bool     is360    = (resMode == FIREFLY_VDEC_RES_640x360 || resMode == FIREFLY_VDEC_RES_HEVC_640x360);
    const uint32_t inBytes  = req->in_bytes;
    IOLockLock(gMutex);
    if (!ensureHwLocked()) { IOLockUnlock(gMutex); return 6; }
    const uint32_t sliceLen = stageAnnexBToCoreStrm(core, resMode, gHeapIn, inBytes, dbgFlags);
    if (sliceLen == 0u) { IOLockUnlock(gMutex); return 22; }
    const uint32_t curS = (gopIdx > 0u) ? (gopIdx & 1u) : 0u;
    uint8_t *decoutVirt = gDmaVirt + static_cast<size_t>(core) * kCoreStride + (curS ? kOffDecout1 : kOffDecout0);
    wcZero64(decoutVirt, isHevc10 ? (is2160 ? 0x1000000u : 0x0480000u)
                                  : (is2160 ? 0x0d00000u : (is1080 ? 0x380000u : (is360 ? 0x60000u : 0x20000u))));
    uint32_t irq = 0, us = 0, cyc = 0;
    const bool ok = runCoreDecodeHw(core, resMode, gopIdx, sliceLen, &irq, &us, &cyc, dbgFlags);
    if (!ok) {
      req->irq_status = irq;
      req->out_nv12_bytes = 0u;
      IOLockUnlock(gMutex);
      return 5;
    }
    if (isHevc10) {
      const uint32_t hRows    = is2160 ? 2160u : 1080u;
      const uint32_t hwStride = is2160 ? 4864u : 2816u;
      const uint32_t rowBytes = is2160 ? 4800u : 2400u;
      for (uint32_t r = 0u; r < hRows; ++r) {
        wcCopyFromDma(gHeapOut + r * rowBytes, decoutVirt + r * hwStride, rowBytes);
      }
      const uint8_t *uvSrc = decoutVirt + hwStride * hRows;
      uint8_t       *uvDst = gHeapOut   + rowBytes * hRows;
      for (uint32_t r = 0u; r < (hRows >> 1); ++r) {
        wcCopyFromDma(uvDst + r * rowBytes, uvSrc + r * hwStride, rowBytes);
      }
      gStagedOutBytes = rowBytes * hRows * 3u / 2u;
    } else if (is2160) {
      const uint32_t outSz = 3840u * 2160u * 3u / 2u;
      wcCopyFromDma(gHeapOut, decoutVirt, outSz);
      gStagedOutBytes = outSz;
    } else if (is1080) {
      if (isHevc) {
        const uint32_t outSz = 1920u * 1080u * 3u / 2u;
        wcCopyFromDma(gHeapOut, decoutVirt, outSz);
        gStagedOutBytes = outSz;
      } else {
        const uint32_t ySz  = 1920u * 1080u;
        const uint32_t uvSz = 1920u * 540u;
        wcCopyFromDma(gHeapOut, decoutVirt, ySz);
        wcCopyFromDma(gHeapOut + ySz, decoutVirt + 1920u * 1088u, uvSz);
        gStagedOutBytes = ySz + uvSz;
      }
    } else if (!is360) {
      const uint32_t outSz = 256u * 256u * 3u / 2u;
      wcCopyFromDma(gHeapOut, decoutVirt, outSz);
      gStagedOutBytes = outSz;
    } else if (isHevc) {
      const uint32_t outSz = 640u * 360u * 3u / 2u;
      wcCopyFromDma(gHeapOut, decoutVirt, outSz);
      gStagedOutBytes = outSz;
    } else {
      const uint32_t ySz  = 640u * 360u;
      const uint32_t uvSz = 640u * 180u;
      wcCopyFromDma(gHeapOut, decoutVirt, ySz);
      wcCopyFromDma(gHeapOut + ySz, decoutVirt + 640u * 368u, uvSz);
      gStagedOutBytes = ySz + uvSz;
    }
    __atomic_fetch_add(&gTotalFrames, 1u, __ATOMIC_RELAXED);

    uint32_t w = 0, h = 0;
    decModeDims(resMode, &w, &h);
    req->width          = w;
    req->height         = h;
    req->irq_status     = irq;
    req->elapsed_us     = us;
    req->hw_cycles      = cyc;
    req->slice_bytes    = sliceLen;
    req->out_nv12_bytes = gStagedOutBytes;
    IOLockUnlock(gMutex);
    return 0;
  }

  if (cmd == FIREFLY_VDEC_IOC_BENCH) {
    FireflyVdecBenchReq *req = reinterpret_cast<FireflyVdecBenchReq *>(data);
    const uint32_t ncores  = (req->num_cores >= 2u) ? 2u : 1u;
    const uint32_t resMode = clampDecResMode(req->res_mode);
    const uint32_t inBytes = req->in_bytes;
    uint32_t iters = req->frames_per_core;
    if (iters == 0u) iters = 256u;
    if (iters > 2048u) iters = 2048u;

    IOLockLock(gMutex);
    if (!ensureHwLocked()) { IOLockUnlock(gMutex); return 6; }
    const uint32_t sl0 = stageAnnexBToCoreStrm(0u, resMode, gHeapIn, inBytes);
    const uint32_t sl1 = (ncores == 2u) ? stageAnnexBToCoreStrm(1u, resMode, gHeapIn, inBytes) : sl0;
    if (sl0 == 0u || sl1 == 0u) { IOLockUnlock(gMutex); return 22; }

    const uint64_t t0 = nowUs();
    if (ncores == 2u) {
      IOLockLock(gC1Lock);
      gC1ResMode    = resMode;
      gC1SliceBytes = sl1;
      gC1Iters      = iters;
      gC1Errors     = 0u;
      gC1Cycles     = 0ULL;
      gC1Run        = true;
      IOLockWakeup(gC1Lock, const_cast<bool *>(&gC1Run), true);
      IOLockUnlock(gC1Lock);
    }

    uint32_t errs0 = 0;
    uint64_t cyc0  = 0;
    for (uint32_t i = 0; i < iters; ++i) {
      uint32_t c = 0;
      if (!runCoreDecodeHw(0u, resMode, 0u, sl0, nullptr, nullptr, &c)) {
        ++errs0;
        break;
      }
      cyc0 += c;
    }

    uint32_t errs1 = 0;
    uint64_t cyc1  = 0;
    if (ncores == 2u) {
      IOLockLock(gC1Lock);
      while (gC1Run) {
        IOLockSleep(gC1Lock, const_cast<uint32_t *>(&gC1Iters), THREAD_UNINT);
      }
      errs1 = gC1Errors;
      cyc1  = gC1Cycles;
      IOLockUnlock(gC1Lock);
    }
    uint64_t dt = nowUs() - t0;
    if (dt == 0ULL) dt = 1ULL;

    uint32_t w = 0, h = 0;
    decModeDims(resMode, &w, &h);
    const uint32_t totFrames = (errs0 == 0u && errs1 == 0u) ? (iters * ncores) : 0u;
    const uint64_t totPix    = static_cast<uint64_t>(totFrames) * w * h;
    const uint32_t fpsX10    = static_cast<uint32_t>((static_cast<uint64_t>(totFrames) * 10000000ULL) / dt);
    const uint32_t mpixS     = static_cast<uint32_t>(totPix / dt);
    if (totFrames > 0u) {
      __atomic_fetch_add(&gTotalFrames, totFrames, __ATOMIC_RELAXED);
      if (ncores == 1u) gLast1cFpsX10 = fpsX10;
      else { gLast2cFpsX10 = fpsX10; gLast2cMpix = mpixS; }
    }
    req->total_frames = totFrames;
    req->elapsed_us   = static_cast<uint32_t>(dt);
    req->errors       = errs0 + errs1;
    req->fps_x10      = fpsX10;
    req->mpix_s       = mpixS;
    req->total_pixels = totPix;
    req->total_cycles = cyc0 + cyc1;
    IOLockUnlock(gMutex);
    return (req->errors == 0u) ? 0 : 5;
  }
  return 25;
}

const struct cdevsw __attribute__((section("__DATA_CONST,__const"))) gRkvdecCdevsw = {
  rkvdecOpenClose, rkvdecOpenClose, rkvdecRead, rkvdecWrite,
  rkvdecIoctl, rkvdecStubStop, rkvdecStubReset, nullptr,
  rkvdecStubSelect, rkvdecStubMmap, rkvdecStubStrategy, nullptr, nullptr, 0
};

void vdecInitMain(void *, wait_result_t) {
  IOSleep(5000);
  gMutex   = IOLockAlloc();
  gC1Lock  = IOLockAlloc();
  if (!gMutex || !gC1Lock) {
    printf(kVdecStr1);
    thread_terminate(current_thread());
    return;
  }
  gBounce  = static_cast<uint8_t *>(IOMallocAligned(65536u, 64u));
  if (!gBounce) { thread_terminate(current_thread()); return; }
  thread_t w = nullptr;
  if (kernel_thread_start(core1WorkerMain, nullptr, &w) == KERN_SUCCESS && w) {
    thread_set_thread_name(w, kVdecStr6);
    thread_deallocate(w);
  }
  firefly_vdec_register_dev();
  printf(kVdecStr2, gDevMajor);
  thread_terminate(current_thread());
}

} // namespace

extern "C" void firefly_vdec_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  int major = cdevsw_add(-32, &gRkvdecCdevsw);
  if (major < 0) major = cdevsw_add(-1, &gRkvdecCdevsw);
  if (major >= 0) {
    gDevMajor = major;
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kVdecStr3);
  }
}

extern "C" void firefly_vdec_start(void) {
  static bool started = false;
  if (started) return;
  unsigned disable = 0;
  if (PE_parse_boot_argn(kVdecStr4, &disable, sizeof(disable)) && disable == 1) return;
  started = true;
  thread_t t = nullptr;
  if (kernel_thread_start(vdecInitMain, nullptr, &t) == KERN_SUCCESS && t) {
    thread_set_thread_name(t, kVdecStr5);
    thread_deallocate(t);
  }
}

extern "C" unsigned long firefly_vdec_format(char *buf, unsigned long cap) {
  if (!buf || cap < 64u) return 0u;
  int n = snprintf(
      buf, cap, kVdecStr7,
      gReady, gCoreMask, gClkMhz, gHwId[0], gHwId[1],
      gMmuStatus[0], gMmuStatus[1], gMmuStatus[2], gMmuStatus[3],
      gBootPassMask, __atomic_load_n(&gTotalFrames, __ATOMIC_RELAXED),
      gLast1cFpsX10 / 10u, gLast1cFpsX10 % 10u,
      gLast2cFpsX10 / 10u, gLast2cFpsX10 % 10u, gLast2cMpix);
  if (n < 0) return 0u;
  return static_cast<unsigned long>(n) < cap ? static_cast<unsigned long>(n) : (cap - 1u);
}

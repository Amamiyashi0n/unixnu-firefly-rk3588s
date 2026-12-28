// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Venc.cpp: Bare-Metal macOS Sequoia XNU Driver for RK3588S Dual-Core RKVENC v2
//                 (rkvenc0@fdbd0000 + rkvenc1@fdbe0000, VEPU580 H.264 High@L5.1 & HEVC Main@L5.1 @ 594 MHz,
//                  256x256, 640x360, 1920x1080, 4K Ultra-HD 3840x2160 IDR+P GOP & Zero-IOMalloc Staging)
#include "Rk3588Venc.h"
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
extern "C" unsigned long firefly_venc_format(char *buf, unsigned long cap);

namespace {
#include "Rk3588VencH264Template.inc"
#include "Rk3588VencHevcTemplate.inc"
#include "Rk3588Venc1080pTemplate.inc"
#include "Rk3588Venc4kTemplate.inc"

const char __attribute__((section("__DATA_CONST,__const"))) kVencStr0[] = "rk3588-venc: RKVENC v2 @ 0xfdbd0000+0xfdbe0000 ver=[0x%x,0x%x] clk=%uMHz mmu=[0x%x,0x%x,0x%x,0x%x] pass=0x%x uhd=[%u,%u] major=%d\n";
const char __attribute__((section("__DATA_CONST,__const"))) kVencStr1[] = "rk3588-venc: failed to map 0x18000000 WC or 0x2c000000 WB carveout\n";
const char __attribute__((section("__DATA_CONST,__const"))) kVencStr2[] = "rk3588-venc: /dev/rkvenc registered (major=%d, lazy dual-core VEPU580 4K UHD IDR+P armed)\n";
const char __attribute__((section("__DATA_CONST,__const"))) kVencStr3[] = "rkvenc";
const char __attribute__((section("__DATA_CONST,__const"))) kVencStr4[] = "firefly-no-venc";
const char __attribute__((section("__DATA_CONST,__const"))) kVencStr5[] = "rk3588-venc-init";
const char __attribute__((section("__DATA_CONST,__const"))) kVencStr6[] = "rk3588-venc-c1";
const char __attribute__((section("__DATA_CONST,__const"))) kVencStr7[] = "ready=%u cores=0x%x clk_mhz=%u ver=[0x%x,0x%x] mmu=[0x%x,0x%x,0x%x,0x%x] pass=0x%x frames=%u fps_1c=%u.%u fps_2c=%u.%u mpix_2c=%u";
const char __attribute__((section("__DATA_CONST,__const"))) kVencStrMmu[] = "rk3588-venc-mmu: dte=0x%x pg=%u pt0=0x%x ptBs=0x%x min=0x%llx max=0x%llx bs0=[%u:%02x%02x%02x%02x]\n";
const char __attribute__((section("__DATA_CONST,__const"))) kVencStrErr[] = "rk3588-venc-err: c=%u rm=%u g=%u sta=0x%x bs=%u ver=0x%x m0=[0x%x f=0x%x r=0x%x] m1=[0x%x f=0x%x r=0x%x] dt96=0x%x pt0=0x%x dte=0x%x\n";

constexpr uint64_t kCruPhys        = 0xfd7c0000ULL;
constexpr uint64_t kPmuPhys        = 0xfd8d8000ULL;
constexpr uint64_t kVencPhys[2]    = { 0xfdbd0000ULL, 0xfdbe0000ULL };
constexpr uint32_t kMmioPageSize   = 0x00004000u;
constexpr uint32_t kVencSpanSize   = 0x00010000u;

constexpr uint32_t kIommuPhysSize  = 0x00024000u; /* 144 KiB (16K-aligned) dynamic <4 GiB DT+PT */
constexpr uint32_t kDmaPhysBase    = 0x18000000u; /* IOVA base (physical pages dynamic 40-bit via IOMMUv2) */
constexpr uint32_t kDmaPhysSize    = 0x08000000u; /* 128 MiB dynamic (64 MiB/core, 0 B at boot) */
constexpr uint32_t kCoreStride     = 0x04000000u;

constexpr uint32_t kOffIommuDt     = 0x0000000u;
constexpr uint32_t kOffIommuPt     = 0x0001000u; /* 32 x 4 KiB = 128 KiB L2 PTs */
constexpr uint32_t kOffDsp0        = 0x0040000u; /* 1 MiB ME pyramid 0 */
constexpr uint32_t kOffDsp1        = 0x0140000u; /* 1 MiB ME pyramid 1 */
constexpr uint32_t kOffCmv0        = 0x0240000u; /* 512 KiB ColMV 0 */
constexpr uint32_t kOffCmv1        = 0x02c0000u; /* 512 KiB ColMV 1 */
constexpr uint32_t kOffRecn0       = 0x0400000u; /* 16 MiB 4K FBC recon/ref 0 */
constexpr uint32_t kOffRecn1       = 0x1400000u; /* 16 MiB 4K FBC recon/ref 1 */
constexpr uint32_t kOffSrc         = 0x2400000u; /* 16 MiB 4K NV12 input */
constexpr uint32_t kOffBs          = 0x3400000u; /* 8 MiB Annex-B slice output */
constexpr uint32_t kBsCap          = 0x0800000u;

constexpr uint32_t kStagePhysSize  = 0x01400000u; /* 20 MiB dynamic WB staging (0 B at boot) */
constexpr uint32_t kStageOutOff    = 0x01000000u;
constexpr uint32_t kMaxInBytes     = 3840u * 2160u * 3u / 2u;
constexpr uint32_t kMaxOutBytes    = 0x00400000u;

constexpr uint32_t kPmuReq         = 0x010cu;
constexpr uint32_t kPmuAck         = 0x0118u;
constexpr uint32_t kPmuIdle        = 0x0120u;
constexpr uint32_t kPmuPwr         = 0x014cu;
constexpr uint32_t kPmuStatus      = 0x0180u;
constexpr uint32_t kPmuMemPwr      = 0x01a0u;
constexpr uint32_t kPmuMemSt       = 0x01f8u;
constexpr uint32_t kPmuRepair      = 0x0290u;

constexpr uint32_t kRegVersion     = 0x0000u;
constexpr uint32_t kRegEncStart    = 0x0010u;
constexpr uint32_t kRegEncClr      = 0x0014u;
constexpr uint32_t kRegIntClr      = 0x0028u;
constexpr uint32_t kRegIntSta      = 0x002cu;
constexpr uint32_t kRegEncWdg      = 0x0038u;
constexpr uint32_t kRegStBsLgth    = 0x4000u;
constexpr uint32_t kRegStSseBsl    = 0x4004u;
constexpr uint32_t kRegStSseH32    = 0x4008u;
constexpr uint32_t kRegStQpSum     = 0x400cu;
constexpr uint32_t kRegDbgClr      = 0x5300u;

constexpr uint32_t kIntEncDone     = (1u << 0);
constexpr uint32_t kIntErrMask     = 0x03f0u;

IOLock *gMutex                     = nullptr;
IOMemoryDescriptor *gCruDesc       = nullptr;
IOMemoryMap        *gCruMap        = nullptr;
IOMemoryDescriptor *gPmuDesc       = nullptr;
IOMemoryMap        *gPmuMap        = nullptr;
IOMemoryDescriptor *gVencDesc[2]   = { nullptr, nullptr };
IOMemoryMap        *gVencMap[2]    = { nullptr, nullptr };
IOMemoryDescriptor *gIommuDesc     = nullptr;
IOMemoryMap        *gIommuMap      = nullptr;
uint32_t            gIommuPhys     = 0u;
IOMemoryDescriptor *gDmaDesc       = nullptr;
IOMemoryMap        *gDmaMap        = nullptr;
IOMemoryDescriptor *gStageDesc     = nullptr;
IOMemoryMap        *gStageMap      = nullptr;

volatile uint8_t *gIommuVirt       = nullptr;
volatile uint8_t *gCru             = nullptr;
volatile uint8_t *gPmu             = nullptr;
volatile uint8_t *gCore[2]         = { nullptr, nullptr };
volatile uint8_t *gMmu[4]          = { nullptr, nullptr, nullptr, nullptr };
uint8_t          *gDmaVirt         = nullptr;
uint8_t          *gHeapIn          = nullptr;
uint8_t          *gBounce         = nullptr;
uint8_t          *gHeapOut         = nullptr;

int      gDevMajor                 = -1;
bool     gHwInited                 = false;
uint32_t gReady                    = 0;
uint32_t gCoreMask                 = 0;
uint32_t gClkMhz                   = 0;
uint32_t gHwVer[2]                 = { 0, 0 };
uint32_t gMmuStatus[4]             = { 0, 0, 0, 0 };
uint32_t gBootPassMask             = 0;
volatile uint32_t gTotalFrames     = 0;
uint32_t gLast1cFpsX10             = 0;
uint32_t gLast2cFpsX10             = 0;
uint32_t gLast2cMpix               = 0;
uint32_t gStagedOutBytes           = 0;

IOLock          *gC1Lock           = nullptr;
volatile bool    gC1Run            = false;
volatile bool    gC1GopMode        = false;
volatile uint32_t gC1ResMode       = 0;
volatile uint32_t gC1Iters         = 0;
volatile uint32_t gC1Errors        = 0;
volatile uint64_t gC1BsBytes       = 0;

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
    wcZero64(gHeapOut, kMaxOutBytes);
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

uint32_t gVencPtPg = 0, gVencPt0 = 0, gVencPtBs = 0;
uint64_t gVencMinPa = ~0ULL, gVencMaxPa = 0ULL;

void initVencIommu() {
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
  gVencMinPa = ~0ULL; gVencMaxPa = 0ULL;
  while (pg < 32u * 1024u) {
    IOByteCount segLen = 0u;
    const uint64_t segPa = gDmaDesc->getPhysicalSegment(static_cast<IOByteCount>(pg) << 12, &segLen, kIOMemoryMapperNone);
    if (segLen == 0u) break;
    const uint32_t nPages = static_cast<uint32_t>(segLen >> 12);
    for (uint32_t k = 0u; k < nPages && pg < 32u * 1024u; ++k, ++pg) {
      const uint64_t pa = segPa + (static_cast<uint64_t>(k) << 12);
      if (pa < gVencMinPa) gVencMinPa = pa;
      if (pa > gVencMaxPa) gVencMaxPa = pa;
      pt[pg] = static_cast<uint32_t>((pa & 0xfffff000ULL) |
                                     ((pa & 0xf00000000ULL) >> 24) |
                                     ((pa & 0xf000000000ULL) >> 32) | 7u);
    }
  }
  gVencPtPg = pg;
  gVencPt0  = pt[0];
  gVencPtBs = pt[kOffBs >> 12];
  dcacheCleanInv(const_cast<const uint8_t *>(gIommuVirt), kIommuPhysSize);
  dsbSy();
  initCoreIommu(0u);
  initCoreIommu(1u);
}

void cruResetCore(unsigned core) {
  if (!gCru || core >= 2u) return;
  const uint32_t rstOff = (core == 0u) ? 0x0abcu : 0x0ac0u;
  wr32(gCru, rstOff, 0x00700070u);
  IODelay(10);
  wr32(gCru, rstOff, 0x00700000u);
  IODelay(10);
  initCoreIommu(core);
}

uint32_t clampResMode(uint32_t rm) {
  return (rm <= FIREFLY_VENC_RES_HEVC_3840x2160) ? rm : FIREFLY_VENC_RES_256x256;
}

bool isHevcMode(uint32_t rm) {
  return (rm == FIREFLY_VENC_RES_HEVC_256x256) ||
         (rm == FIREFLY_VENC_RES_HEVC_640x360) ||
         (rm == FIREFLY_VENC_RES_HEVC_1920x1080) ||
         (rm == FIREFLY_VENC_RES_HEVC_3840x2160);
}

void modeDims(uint32_t rm, uint32_t *outW, uint32_t *outH) {
  if (rm >= FIREFLY_VENC_RES_3840x2160) {
    *outW = 3840u; *outH = 2160u;
  } else if (rm >= FIREFLY_VENC_RES_1920x1080) {
    *outW = 1920u; *outH = 1080u;
  } else if (rm == FIREFLY_VENC_RES_640x360 || rm == FIREFLY_VENC_RES_HEVC_640x360) {
    *outW = 640u;  *outH = 360u;
  } else {
    *outW = 256u;  *outH = 256u;
  }
}

void stageFrameToCoreDma(unsigned core, uint32_t resMode, const uint8_t *inNv12) {
  uint8_t *slotVirt = gDmaVirt + static_cast<size_t>(core) * kCoreStride;
  uint8_t *srcDst   = slotVirt + kOffSrc;
  if (resMode == FIREFLY_VENC_RES_3840x2160) {
    wcCopyToDma(srcDst, inNv12, 3840u * 2160u * 3u / 2u);
  } else if (resMode == FIREFLY_VENC_RES_HEVC_3840x2160) {
    const size_t yActive  = 3840u * 2160u;
    const size_t uvActive = 3840u * 1080u;
    wcCopyToDma(srcDst, inNv12, yActive);
    for (uint32_t r = 2160u; r < 2176u; ++r) {
      wcCopyToDma(srcDst + r * 3840u, inNv12 + 2159u * 3840u, 3840u);
    }
    uint8_t *uvDst = srcDst + 0x7f8000u;
    const uint8_t *uvSrc = inNv12 + yActive;
    wcCopyToDma(uvDst, uvSrc, uvActive);
    for (uint32_t r = 1080u; r < 1088u; ++r) {
      wcCopyToDma(uvDst + r * 3840u, uvSrc + 1079u * 3840u, 3840u);
    }
  } else if (resMode == FIREFLY_VENC_RES_256x256 || resMode == FIREFLY_VENC_RES_HEVC_256x256) {
    wcCopyToDma(srcDst, inNv12, 256u * 256u * 3u / 2u);
  } else if (resMode >= FIREFLY_VENC_RES_1920x1080) {
    const size_t yActive  = 1920u * 1080u;
    const size_t uvActive = 1920u * 540u;
    wcCopyToDma(srcDst, inNv12, yActive);
    for (uint32_t r = 1080u; r < 1088u; ++r) {
      wcCopyToDma(srcDst + r * 1920u, inNv12 + 1079u * 1920u, 1920u);
    }
    uint8_t *uvDst = srcDst + 0x1fe000u;
    const uint8_t *uvSrc = inNv12 + yActive;
    wcCopyToDma(uvDst, uvSrc, uvActive);
    for (uint32_t r = 540u; r < 544u; ++r) {
      wcCopyToDma(uvDst + r * 1920u, uvSrc + 539u * 1920u, 1920u);
    }
  } else if (resMode == FIREFLY_VENC_RES_HEVC_640x360) {
    const size_t yActive  = 640u * 360u;
    const size_t uvActive = 640u * 180u;
    wcCopyToDma(srcDst, inNv12, yActive);
    for (uint32_t r = 360u; r < 384u; ++r) {
      wcCopyToDma(srcDst + r * 640u, inNv12 + 359u * 640u, 640u);
    }
    uint8_t *uvDst = srcDst + 0x3c000u;
    const uint8_t *uvSrc = inNv12 + yActive;
    wcCopyToDma(uvDst, uvSrc, uvActive);
    for (uint32_t r = 180u; r < 192u; ++r) {
      wcCopyToDma(uvDst + r * 640u, uvSrc + 179u * 640u, 640u);
    }
  } else {
    const size_t yActive  = 640u * 360u;
    const size_t uvActive = 640u * 180u;
    wcCopyToDma(srcDst, inNv12, yActive);
    for (uint32_t r = 360u; r < 368u; ++r) {
      wcCopyToDma(srcDst + r * 640u, inNv12 + 359u * 640u, 640u);
    }
    uint8_t *uvDst = srcDst + 0x39800u;
    const uint8_t *uvSrc = inNv12 + yActive;
    wcCopyToDma(uvDst, uvSrc, uvActive);
    for (uint32_t r = 180u; r < 184u; ++r) {
      wcCopyToDma(uvDst + r * 640u, uvSrc + 179u * 640u, 640u);
    }
  }
}

bool runCoreEncodeHw(unsigned core, uint32_t resMode, uint32_t gopIdx,
                     uint32_t *outIrq, uint32_t *outUs,
                     uint32_t *outBsBytes, uint32_t *outQpSum, uint64_t *outSse) {
  if (core >= 2u || !gCore[core]) return false;
  volatile uint8_t *c = gCore[core];
  const bool isHevc   = isHevcMode(resMode);
  const bool is2160   = (resMode >= FIREFLY_VENC_RES_3840x2160);
  const bool is1080   = (!is2160 && resMode >= FIREFLY_VENC_RES_1920x1080);
  const bool is360    = (resMode == FIREFLY_VENC_RES_640x360 || resMode == FIREFLY_VENC_RES_HEVC_640x360);
  const bool isP      = (is2160 || is1080) && (gopIdx > 0u);
  const uint32_t curS = isP ? (gopIdx & 1u) : 0u;
  const uint32_t refS = isP ? ((gopIdx - 1u) & 1u) : 0u;

  const uint32_t corePa = kDmaPhysBase + core * kCoreStride;
  const uint32_t srcPa  = corePa + kOffSrc;
  const uint32_t recnPa = corePa + (curS ? kOffRecn1 : kOffRecn0);
  const uint32_t refrPa = corePa + (refS ? kOffRecn1 : kOffRecn0);
  const uint32_t dspwPa = corePa + (curS ? kOffDsp1  : kOffDsp0);
  const uint32_t dsprPa = corePa + (refS ? kOffDsp1  : kOffDsp0);
  const uint32_t cmvwPa = corePa + (curS ? kOffCmv1  : kOffCmv0);
  const uint32_t cmvrPa = corePa + (refS ? kOffCmv1  : kOffCmv0);
  const uint32_t bsPa   = corePa + kOffBs;
  const uint32_t fbcOff = is2160 ? (isHevc ? 0x022000u : 0x020000u) : (is1080 ? 0x00a000u : 0x002000u);

  wr32(c, kRegEncClr, 0x2u);
  IODelay(5);
  wr32(c, kRegEncClr, 0x0u);
  wr32(c, kRegDbgClr, 0x2u);
  wr32(c, kRegIntClr, 0xffffffffu);
  wr32(c, kRegIntSta, 0u);
  wr32(c, 0x0024u, 0u);

  uint32_t startVal = 0;
  if (!isHevc) {
    const uint32_t uvOff = is2160 ? 0x7e9000u : (is1080 ? 0x1fe000u : (is360 ? 0x039800u : 0x010000u));
    const uint32_t *blk0 = is2160 ? kVepu580_3840x2160_blk0 : (is1080 ? kVepu580_1920x1080_blk0 : (is360 ? kVepu580_640x360_blk0 : kVepu580_256x256_blk0));
    const uint32_t *blk1 = isP ? (is2160 ? kVepu580_3840x2160_P_blk1 : kVepu580_1920x1080_P_blk1)
                               : (is2160 ? kVepu580_3840x2160_blk1   : (is1080 ? kVepu580_1920x1080_blk1 : (is360 ? kVepu580_640x360_blk1 : kVepu580_256x256_blk1)));
    const uint32_t *blk2 = isP ? (is2160 ? kVepu580_3840x2160_P_blk2 : kVepu580_1920x1080_P_blk2)
                               : (is2160 ? kVepu580_3840x2160_blk2   : (is1080 ? kVepu580_1920x1080_blk2 : (is360 ? kVepu580_640x360_blk2 : kVepu580_256x256_blk2)));
    const uint32_t *blk3 = isP ? (is2160 ? kVepu580_3840x2160_P_blk3 : kVepu580_1920x1080_P_blk3)
                               : (is2160 ? kVepu580_3840x2160_blk3   : (is1080 ? kVepu580_1920x1080_blk3 : (is360 ? kVepu580_640x360_blk3 : kVepu580_256x256_blk3)));
    const uint32_t *blk4 = is2160 ? kVepu580_3840x2160_blk4 : (is1080 ? kVepu580_1920x1080_blk4 : (is360 ? kVepu580_640x360_blk4 : kVepu580_256x256_blk4));
    const uint32_t *blk5 = is2160 ? kVepu580_3840x2160_blk5 : (is1080 ? kVepu580_1920x1080_blk5 : (is360 ? kVepu580_640x360_blk5 : kVepu580_256x256_blk5));
    const uint32_t *blk6 = is2160 ? kVepu580_3840x2160_blk6 : (is1080 ? kVepu580_1920x1080_blk6 : (is360 ? kVepu580_640x360_blk6 : kVepu580_256x256_blk6));

    startVal = blk0[4];
    for (uint32_t i = 0; i < 24u; ++i) {
      if (i == 4u) continue;
      wr32(c, i * 4u, blk0[i]);
    }
    for (uint32_t i = 0; i < 94u; ++i) {
      uint32_t v = blk1[i];
      switch (i) {
        case 0u:  v = srcPa; break;
        case 1u:  v = srcPa + uvOff; break;
        case 2u:  v = srcPa + uvOff; break;
        case 3u:  v = recnPa; break;
        case 4u:  v = recnPa + fbcOff; break;
        case 5u:  v = refrPa; break;
        case 6u:  v = refrPa + fbcOff; break;
        case 9u:  v = dspwPa; break;
        case 10u: v = dsprPa; break;
        case 12u: v = bsPa + (kBsCap - 1u); break;
        case 13u: v = bsPa; break;
        case 14u: v = bsPa; break;
        case 15u: v = bsPa; break;
        case 33u: v = 0x00000000u; break;
        case 79u: if (isP) v = (gopIdx & 0xffffu) << 16; break;
        case 80u: if (isP) v = (((gopIdx * 2u) & 0xffffu) << 16) | 0xffffu; break;
        default: break;
      }
      wr32(c, 0x0280u + i * 4u, v);
    }
    for (uint32_t i = 0; i < 57u;  ++i) wr32(c, 0x1000u + i * 4u, blk2[i]);
    for (uint32_t i = 0; i < 180u; ++i) wr32(c, 0x1700u + i * 4u, blk3[i]);
    for (uint32_t i = 0; i < 122u; ++i) wr32(c, 0x2000u + i * 4u, blk4[i]);
    for (uint32_t i = 0; i < 679u; ++i) wr32(c, 0x2200u + i * 4u, blk5[i]);
    for (uint32_t i = 0; i < 288u; ++i) wr32(c, 0x3000u + i * 4u, blk6[i]);
  } else {
    const uint32_t uvOff = is2160 ? 0x7f8000u : (is1080 ? 0x1fe000u : (is360 ? 0x03c000u : 0x010000u));
    const uint32_t *blk0 = isP ? (is2160 ? kVepu580Hevc_3840x2160_P_blk0 : kVepu580Hevc_1920x1080_P_blk0)
                               : (is2160 ? kVepu580Hevc_3840x2160_blk0   : (is1080 ? kVepu580Hevc_1920x1080_blk0 : (is360 ? kVepu580Hevc_640x360_blk0 : kVepu580Hevc_256x256_blk0)));
    const uint32_t *blk1 = isP ? (is2160 ? kVepu580Hevc_3840x2160_P_blk1 : kVepu580Hevc_1920x1080_P_blk1)
                               : (is2160 ? kVepu580Hevc_3840x2160_blk1   : (is1080 ? kVepu580Hevc_1920x1080_blk1 : (is360 ? kVepu580Hevc_640x360_blk1 : kVepu580Hevc_256x256_blk1)));
    const uint32_t *blk2 = is2160 ? kVepu580Hevc_3840x2160_blk2 : (is1080 ? kVepu580Hevc_1920x1080_blk2 : (is360 ? kVepu580Hevc_640x360_blk2 : kVepu580Hevc_256x256_blk2));
    const uint32_t *blk3 = isP ? (is2160 ? kVepu580Hevc_3840x2160_P_blk3 : kVepu580Hevc_1920x1080_P_blk3)
                               : (is2160 ? kVepu580Hevc_3840x2160_blk3   : (is1080 ? kVepu580Hevc_1920x1080_blk3 : (is360 ? kVepu580Hevc_640x360_blk3 : kVepu580Hevc_256x256_blk3)));
    const uint32_t *blk4 = is2160 ? kVepu580Hevc_3840x2160_blk4 : (is1080 ? kVepu580Hevc_1920x1080_blk4 : (is360 ? kVepu580Hevc_640x360_blk4 : kVepu580Hevc_256x256_blk4));
    const uint32_t *blk5 = is2160 ? kVepu580Hevc_3840x2160_blk5 : (is1080 ? kVepu580Hevc_1920x1080_blk5 : (is360 ? kVepu580Hevc_640x360_blk5 : kVepu580Hevc_256x256_blk5));

    startVal = blk0[4];
    for (uint32_t i = 0; i < 24u; ++i) {
      if (i == 4u) continue;
      wr32(c, i * 4u, blk0[i]);
    }
    for (uint32_t i = 0; i < 94u; ++i) {
      uint32_t v = blk1[i];
      switch (i) {
        case 0u:  v = srcPa; break;
        case 1u:  v = srcPa + uvOff; break;
        case 2u:  v = srcPa + uvOff; break;
        case 3u:  v = (v != 0u) ? recnPa : 0u; break;
        case 4u:  v = (v != 0u) ? (recnPa + fbcOff) : 0u; break;
        case 5u:  v = refrPa; break;
        case 6u:  v = refrPa + fbcOff; break;
        case 7u:  v = cmvwPa; break;
        case 8u:  v = cmvrPa; break;
        case 9u:  v = dspwPa; break;
        case 10u: v = dsprPa; break;
        case 12u: v = bsPa + (kBsCap - 1u); break;
        case 13u: v = bsPa; break;
        case 14u: v = bsPa; break;
        case 15u: v = bsPa; break;
        case 33u: v = 0x00000000u; break;
        case 81u: if (isP) v = gopIdx; break;
        default: break;
      }
      wr32(c, 0x0280u + i * 4u, v);
    }
    for (uint32_t i = 0; i < 57u;  ++i) wr32(c, 0x1000u + i * 4u, blk2[i]);
    for (uint32_t i = 0; i < 374u; ++i) wr32(c, 0x1700u + i * 4u, blk3[i]);
    for (uint32_t i = 0; i < 807u; ++i) { if (i >= 122u && i < 128u) continue; wr32(c, 0x2000u + i * 4u, blk4[i]); }
    for (uint32_t i = 0; i < 288u; ++i) wr32(c, 0x3000u + i * 4u, blk5[i]);
  }

  if (gMmu[core * 2u + 0u]) wr32(gMmu[core * 2u + 0u], 0x08u, 4u);
  if (gMmu[core * 2u + 1u]) wr32(gMmu[core * 2u + 1u], 0x08u, 4u);
  wr32(c, kRegEncWdg, (rd32(c, kRegEncWdg) & 0xff000000u) | 0x00ffffffu);
  dsbSy();

  const uint64_t t0 = nowUs();
  wr32(c, kRegEncStart, startVal);

  uint32_t sta = 0;
  const uint64_t dl = t0 + 500000ULL;
  do {
    sta = rd32(c, kRegIntSta);
    if (sta & (kIntEncDone | kIntErrMask)) break;
    IODelay(2);
  } while (nowUs() < dl);
  const uint64_t dtUs = nowUs() - t0;
  if (sta) { wr32(c, kRegIntClr, sta); wr32(c, kRegIntSta, 0u); }

  const uint32_t bsLen  = rd32(c, kRegStBsLgth);
  const uint32_t sseBsl = rd32(c, kRegStSseBsl);
  const uint32_t sseH32 = rd32(c, kRegStSseH32);
  const uint32_t qpSum  = rd32(c, kRegStQpSum);

  if (outIrq)     *outIrq     = sta;
  if (outUs)      *outUs      = static_cast<uint32_t>(dtUs > 0 ? dtUs : 1ULL);
  if (outBsBytes) *outBsBytes = bsLen;
  if (outQpSum)   *outQpSum   = qpSum;
  if (outSse)     *outSse     = (static_cast<uint64_t>(sseH32) << 16) | ((sseBsl >> 16) & 0xffffULL);

  const bool ok = ((sta & kIntEncDone) != 0u) && ((sta & kIntErrMask) == 0u) && (bsLen > 8u) && (bsLen < kBsCap);
  if (!ok) {
    volatile uint32_t *dt = reinterpret_cast<volatile uint32_t *>(const_cast<uint8_t *>(gIommuVirt + kOffIommuDt));
    volatile uint32_t *pt = reinterpret_cast<volatile uint32_t *>(const_cast<uint8_t *>(gIommuVirt + kOffIommuPt));
    volatile uint8_t *m0 = gMmu[core * 2u + 0u];
    volatile uint8_t *m1 = gMmu[core * 2u + 1u];
    printf(kVencStrErr, core, resMode, gopIdx, sta, bsLen, rd32(c, kRegVersion),
           m0 ? rd32(m0, 0x04u) : 0u, m0 ? rd32(m0, 0x10u) : 0u, m0 ? rd32(m0, 0x20u) : 0u,
           m1 ? rd32(m1, 0x04u) : 0u, m1 ? rd32(m1, 0x10u) : 0u, m1 ? rd32(m1, 0x20u) : 0u,
           dt[kDmaPhysBase >> 22], pt[0], m0 ? rd32(m0, 0x00u) : 0u);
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
    const uint32_t iters   = gC1Iters;
    const bool     gopMode = gC1GopMode;
    IOLockUnlock(gC1Lock);

    uint32_t errs = 0;
    uint64_t bsSum = 0;
    for (uint32_t i = 0; i < iters; ++i) {
      uint32_t bs = 0;
      const uint32_t gIdx = gopMode ? (i & 3u) : 0u;
      if (!runCoreEncodeHw(1u, resMode, gIdx, nullptr, nullptr, &bs, nullptr, nullptr)) {
        ++errs;
        break;
      }
      bsSum += bs;
    }

    IOLockLock(gC1Lock);
    gC1Errors  = errs;
    gC1BsBytes = bsSum;
    gC1Run     = false;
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
  for (unsigned c = 0; c < 2u; ++c) {
    gCore[c] = mapPhysWindow(kVencPhys[c], kVencSpanSize, kIOMapInhibitCache, &gVencDesc[c], &gVencMap[c]);
    if (gCore[c]) {
      gMmu[c * 2u + 0u] = gCore[c] + 0xf000u;
      gMmu[c * 2u + 1u] = gCore[c] + 0xf040u;
    }
  }
  if (!gCru || !gPmu || !gCore[0] || !gCore[1] || !gDmaVirt) return false;

  (void)powerOnDomain(2u, -1, -1, 1, -1);
  const bool pd0 = powerOnDomain(6u, -1, 14, 5, 4);
  const bool pd1 = powerOnDomain(7u, -1, 15, 6, 5);

  wr32(gCru, 0x0498u, 0xffff0204u);
  wr32(gCru, 0x08bcu, 0x007f0000u);
  IODelay(10);
  wr32(gCru, 0x0abcu, 0x007c0000u);
  IODelay(20);

  wr32(gCru, 0x04a0u, 0xffff0204u);
  wr32(gCru, 0x08c0u, 0x007f0000u);
  IODelay(10);
  wr32(gCru, 0x0ac0u, 0x007c0000u);
  IODelay(20);

  gClkMhz   = 594u;
  gHwVer[0] = rd32(gCore[0], kRegVersion);
  gHwVer[1] = rd32(gCore[1], kRegVersion);
  gCoreMask = (pd0 && gHwVer[0] != 0u ? 1u : 0u) | (pd1 && gHwVer[1] != 0u ? 2u : 0u);

  for (unsigned c = 0; c < 2u; ++c) {
    uint8_t *slot = gDmaVirt + static_cast<size_t>(c) * kCoreStride;
    wcZero64(slot + kOffDsp0,  0x200000u);
    wcZero64(slot + kOffCmv0,  0x100000u);
    wcZero64(slot + kOffRecn0, 0x1000000u);
    wcZero64(slot + kOffRecn1, 0x1000000u);
    wcZero64(slot + kOffBs,    0x080000u);
  }
  initVencIommu();

  for (uint32_t y = 0; y < 2160u; ++y) {
    for (uint32_t x = 0; x < 3840u; ++x) {
      gHeapIn[y * 3840u + x] = static_cast<uint8_t>((x + y * 2u) & 0xffu);
    }
  }
  for (uint32_t i = 0; i < 3840u * 1080u; i += 2u) {
    gHeapIn[3840u * 2160u + i]      = 112u;
    gHeapIn[3840u * 2160u + i + 1u] = 144u;
  }

  stageFrameToCoreDma(0u, FIREFLY_VENC_RES_256x256, gHeapIn);
  stageFrameToCoreDma(1u, FIREFLY_VENC_RES_256x256, gHeapIn);
  uint32_t bs0 = 0, bs1 = 0, bs360 = 0;
  const bool ok0 = runCoreEncodeHw(0u, FIREFLY_VENC_RES_256x256, 0u, nullptr, nullptr, &bs0, nullptr, nullptr);
  const bool ok1 = runCoreEncodeHw(1u, FIREFLY_VENC_RES_256x256, 0u, nullptr, nullptr, &bs1, nullptr, nullptr);
  bool bitExact = (ok0 && ok1 && bs0 == bs1);
  if (bitExact) {
    const uint8_t *p0 = gDmaVirt + kOffBs;
    const uint8_t *p1 = gDmaVirt + kCoreStride + kOffBs;
    dcacheCleanInv(p0, bs0);
    dcacheCleanInv(p1, bs1);
    for (uint32_t i = 0; i < bs0; ++i) { if (p0[i] != p1[i]) { bitExact = false; break; } }
  }
  stageFrameToCoreDma(0u, FIREFLY_VENC_RES_640x360, gHeapIn);
  const bool ok360 = runCoreEncodeHw(0u, FIREFLY_VENC_RES_640x360, 0u, nullptr, nullptr, &bs360, nullptr, nullptr);

  stageFrameToCoreDma(0u, FIREFLY_VENC_RES_HEVC_256x256, gHeapIn);
  stageFrameToCoreDma(1u, FIREFLY_VENC_RES_HEVC_256x256, gHeapIn);
  uint32_t hbs0 = 0, hbs1 = 0, hbs360 = 0;
  const bool hok0 = runCoreEncodeHw(0u, FIREFLY_VENC_RES_HEVC_256x256, 0u, nullptr, nullptr, &hbs0, nullptr, nullptr);
  const bool hok1 = runCoreEncodeHw(1u, FIREFLY_VENC_RES_HEVC_256x256, 0u, nullptr, nullptr, &hbs1, nullptr, nullptr);
  bool hBitExact = (hok0 && hok1 && hbs0 == hbs1);
  if (hBitExact) {
    const uint8_t *p0 = gDmaVirt + kOffBs;
    const uint8_t *p1 = gDmaVirt + kCoreStride + kOffBs;
    dcacheCleanInv(p0, hbs0);
    dcacheCleanInv(p1, hbs1);
    for (uint32_t i = 0; i < hbs0; ++i) { if (p0[i] != p1[i]) { hBitExact = false; break; } }
  }
  stageFrameToCoreDma(0u, FIREFLY_VENC_RES_HEVC_640x360, gHeapIn);
  const bool hok360 = runCoreEncodeHw(0u, FIREFLY_VENC_RES_HEVC_640x360, 0u, nullptr, nullptr, &hbs360, nullptr, nullptr);

  uint32_t bs1080I = 0, bs1080P = 0, hbs1080I = 0, hbs1080P = 0;
  stageFrameToCoreDma(0u, FIREFLY_VENC_RES_1920x1080, gHeapIn);
  const bool ok1080 = runCoreEncodeHw(0u, FIREFLY_VENC_RES_1920x1080, 0u, nullptr, nullptr, &bs1080I, nullptr, nullptr) &&
                      runCoreEncodeHw(0u, FIREFLY_VENC_RES_1920x1080, 1u, nullptr, nullptr, &bs1080P, nullptr, nullptr);
  stageFrameToCoreDma(0u, FIREFLY_VENC_RES_HEVC_1920x1080, gHeapIn);
  const bool hok1080 = runCoreEncodeHw(0u, FIREFLY_VENC_RES_HEVC_1920x1080, 0u, nullptr, nullptr, &hbs1080I, nullptr, nullptr) &&
                       runCoreEncodeHw(0u, FIREFLY_VENC_RES_HEVC_1920x1080, 1u, nullptr, nullptr, &hbs1080P, nullptr, nullptr);

  uint32_t bs2160I = 0, bs2160P = 0, hbs2160I = 0, hbs2160P = 0;
  stageFrameToCoreDma(0u, FIREFLY_VENC_RES_3840x2160, gHeapIn);
  const bool ok2160 = runCoreEncodeHw(0u, FIREFLY_VENC_RES_3840x2160, 0u, nullptr, nullptr, &bs2160I, nullptr, nullptr) &&
                      runCoreEncodeHw(0u, FIREFLY_VENC_RES_3840x2160, 1u, nullptr, nullptr, &bs2160P, nullptr, nullptr);
  stageFrameToCoreDma(0u, FIREFLY_VENC_RES_HEVC_3840x2160, gHeapIn);
  const bool hok2160 = runCoreEncodeHw(0u, FIREFLY_VENC_RES_HEVC_3840x2160, 0u, nullptr, nullptr, &hbs2160I, nullptr, nullptr) &&
                       runCoreEncodeHw(0u, FIREFLY_VENC_RES_HEVC_3840x2160, 1u, nullptr, nullptr, &hbs2160P, nullptr, nullptr);

  gBootPassMask = (ok0 ? 1u : 0u) | (ok1 ? 2u : 0u) | (bitExact ? 4u : 0u) | (ok360 ? 8u : 0u) |
                  (hok0 ? 16u : 0u) | (hok1 ? 32u : 0u) | (hBitExact ? 64u : 0u) | (hok360 ? 128u : 0u) |
                  (ok1080 ? 256u : 0u) | (hok1080 ? 512u : 0u) | (ok2160 ? 1024u : 0u) | (hok2160 ? 2048u : 0u);
  gReady = (gCoreMask == 3u) ? 1u : 0u;
  printf(kVencStr0, gHwVer[0], gHwVer[1], gClkMhz,
         gMmuStatus[0], gMmuStatus[1], gMmuStatus[2], gMmuStatus[3],
         gBootPassMask, hbs2160I, hbs2160P, gDevMajor);
  {
    const uint8_t *bp = gDmaVirt + kOffBs;
    dcacheCleanInv(bp, 64u);
    printf(kVencStrMmu, (gIommuPhys & 0xfffff000u) | 1u, gVencPtPg, gVencPt0, gVencPtBs,
           (unsigned long long)gVencMinPa, (unsigned long long)gVencMaxPa,
           bs0, bp[0], bp[1], bp[2], bp[3]);
  }
  return (gReady == 1u);
}

int rkvencOpenClose(dev_t, int, int, struct proc *) { return 0; }
int rkvencStubStop(void *, int) { return 0; }
int rkvencStubReset(int) { return 0; }
int rkvencStubSelect(dev_t, int, void *, struct proc *) { return 1; }
int rkvencStubMmap(dev_t, int64_t off, int prot) { if (gMutex) { IOLockLock(gMutex); (void)ensureHwLocked(); IOLockUnlock(gMutex); } return firefly_cdev_mmap_slot(7u, off, prot); }
void rkvencStubStrategy(void *) {}

int rkvencRead(dev_t, struct uio *uio, int) {
  if (!gMutex || !gBounce) return 6;
  IOLockLock(gMutex);
  if (!ensureBuffersLocked()) { IOLockUnlock(gMutex); return 12; }
  if (gStagedOutBytes == 0u) {
    (void)ensureHwLocked();
    IOLockUnlock(gMutex);
    char kbuf[640];
    unsigned long len = firefly_venc_format(kbuf, sizeof(kbuf) - 2u);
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

int rkvencWrite(dev_t, struct uio *uio, int) {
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
  if (rc == 0) firefly_cdev_sync_slot(7u);
  return rc;
}

int rkvencIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gMutex || !data) return 22;

  if (cmd == FIREFLY_VENC_IOC_INFO) {
    IOLockLock(gMutex);
    (void)ensureHwLocked();
    FireflyVencInfo *inf = reinterpret_cast<FireflyVencInfo *>(data);
    inf->magic           = FIREFLY_VENC_MAGIC;
    inf->ready           = gReady;
    inf->core_mask       = gCoreMask;
    inf->clk_mhz         = gClkMhz;
    inf->hw_version[0]   = gHwVer[0];
    inf->hw_version[1]   = gHwVer[1];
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

  if (cmd == FIREFLY_VENC_IOC_ENCODE) {
    FireflyVencEncodeReq *req = reinterpret_cast<FireflyVencEncodeReq *>(data);
    const uint32_t core    = (req->core_sel & 1u);
    const uint32_t gopIdx  = (req->core_sel >> 16u);
    const uint32_t resMode = clampResMode(req->res_mode);
    const bool     isHevc  = isHevcMode(resMode);
    const bool     is2160  = (resMode >= FIREFLY_VENC_RES_3840x2160);
    const bool     is1080  = (!is2160 && resMode >= FIREFLY_VENC_RES_1920x1080);
    const bool     is360   = (resMode == FIREFLY_VENC_RES_640x360 || resMode == FIREFLY_VENC_RES_HEVC_640x360);
    const bool     isP     = (is2160 || is1080) && (gopIdx > 0u);
    IOLockLock(gMutex);
    if (!ensureHwLocked()) { IOLockUnlock(gMutex); return 6; }
    stageFrameToCoreDma(core, resMode, gHeapIn);
    uint32_t irq = 0, us = 0, bsLen = 0, qpSum = 0;
    uint64_t sse = 0;
    const bool ok = runCoreEncodeHw(core, resMode, gopIdx, &irq, &us, &bsLen, &qpSum, &sse);
    if (!ok) {
      req->irq_status = irq;
      req->total_bytes = 0u;
      IOLockUnlock(gMutex);
      return 5;
    }
    const uint8_t *hdr = nullptr;
    uint32_t hdrLen = 0;
    if (!isP) {
      if (!isHevc) {
        hdr    = is2160 ? kH264Hdr_3840x2160 : (is1080 ? kH264Hdr_1920x1080 : (is360 ? kH264Hdr_640x360 : kH264Hdr_256x256));
        hdrLen = is2160 ? sizeof(kH264Hdr_3840x2160) : (is1080 ? sizeof(kH264Hdr_1920x1080) : (is360 ? sizeof(kH264Hdr_640x360) : sizeof(kH264Hdr_256x256)));
      } else {
        hdr    = is2160 ? kHevcHdr_3840x2160 : (is1080 ? kHevcHdr_1920x1080 : (is360 ? kHevcHdr_640x360 : kHevcHdr_256x256));
        hdrLen = is2160 ? sizeof(kHevcHdr_3840x2160) : (is1080 ? sizeof(kHevcHdr_1920x1080) : (is360 ? sizeof(kHevcHdr_640x360) : sizeof(kHevcHdr_256x256)));
      }
    }
    if (hdrLen + bsLen > kMaxOutBytes) { IOLockUnlock(gMutex); return 28; }
    for (uint32_t i = 0; i < hdrLen; ++i) gHeapOut[i] = hdr[i];
    wcCopyFromDma(gHeapOut + hdrLen, gDmaVirt + static_cast<size_t>(core) * kCoreStride + kOffBs, bsLen);
    gStagedOutBytes = hdrLen + bsLen;
    __atomic_fetch_add(&gTotalFrames, 1u, __ATOMIC_RELAXED);

    uint32_t w = 0, h = 0;
    modeDims(resMode, &w, &h);
    req->width       = w;
    req->height      = h;
    req->irq_status  = irq;
    req->elapsed_us  = us;
    req->hdr_bytes   = hdrLen;
    req->slice_bytes = bsLen;
    req->total_bytes = gStagedOutBytes;
    req->qp_sum      = qpSum;
    req->hw_sse      = sse;
    IOLockUnlock(gMutex);
    return 0;
  }

  if (cmd == FIREFLY_VENC_IOC_BENCH) {
    FireflyVencBenchReq *req = reinterpret_cast<FireflyVencBenchReq *>(data);
    const uint32_t ncores  = ((req->num_cores & 0xffu) >= 2u) ? 2u : 1u;
    const uint32_t resMode = clampResMode(req->res_mode);
    const bool     gopMode = ((req->num_cores & FIREFLY_VENC_BENCH_GOP_FLAG) != 0u) &&
                             (resMode >= FIREFLY_VENC_RES_1920x1080);
    uint32_t iters = req->frames_per_core;
    if (iters == 0u) iters = 256u;
    if (iters > 2048u) iters = 2048u;

    IOLockLock(gMutex);
    if (!ensureHwLocked()) { IOLockUnlock(gMutex); return 6; }
    stageFrameToCoreDma(0u, resMode, gHeapIn);
    if (ncores == 2u) stageFrameToCoreDma(1u, resMode, gHeapIn);

    const uint64_t t0 = nowUs();
    if (ncores == 2u) {
      IOLockLock(gC1Lock);
      gC1ResMode = resMode;
      gC1Iters   = iters;
      gC1GopMode = gopMode;
      gC1Errors  = 0u;
      gC1BsBytes = 0ULL;
      gC1Run     = true;
      IOLockWakeup(gC1Lock, const_cast<bool *>(&gC1Run), true);
      IOLockUnlock(gC1Lock);
    }

    uint32_t errs0 = 0;
    uint64_t bs0 = 0;
    for (uint32_t i = 0; i < iters; ++i) {
      uint32_t b = 0;
      const uint32_t gIdx = gopMode ? (i & 3u) : 0u;
      if (!runCoreEncodeHw(0u, resMode, gIdx, nullptr, nullptr, &b, nullptr, nullptr)) {
        ++errs0;
        break;
      }
      bs0 += b;
    }

    uint32_t errs1 = 0;
    uint64_t bs1 = 0;
    if (ncores == 2u) {
      IOLockLock(gC1Lock);
      while (gC1Run) {
        IOLockSleep(gC1Lock, const_cast<uint32_t *>(&gC1Iters), THREAD_UNINT);
      }
      errs1 = gC1Errors;
      bs1   = gC1BsBytes;
      IOLockUnlock(gC1Lock);
    }
    uint64_t dt = nowUs() - t0;
    if (dt == 0ULL) dt = 1ULL;

    uint32_t w = 0, h = 0;
    modeDims(resMode, &w, &h);
    const uint32_t totFrames = (errs0 == 0u && errs1 == 0u) ? (iters * ncores) : 0u;
    const uint64_t totPix    = static_cast<uint64_t>(totFrames) * w * h;
    const uint32_t fpsX10    = static_cast<uint32_t>((static_cast<uint64_t>(totFrames) * 10000000ULL) / dt);
    const uint32_t mpixS     = static_cast<uint32_t>(totPix / dt);
    if (totFrames > 0u) {
      __atomic_fetch_add(&gTotalFrames, totFrames, __ATOMIC_RELAXED);
      if (ncores == 1u) gLast1cFpsX10 = fpsX10;
      else { gLast2cFpsX10 = fpsX10; gLast2cMpix = mpixS; }
    }
    req->total_frames   = totFrames;
    req->elapsed_us     = static_cast<uint32_t>(dt);
    req->errors         = errs0 + errs1;
    req->fps_x10        = fpsX10;
    req->mpix_s         = mpixS;
    req->total_pixels   = totPix;
    req->total_bs_bytes = bs0 + bs1;
    IOLockUnlock(gMutex);
    return (req->errors == 0u) ? 0 : 5;
  }
  return 25;
}

const struct cdevsw __attribute__((section("__DATA_CONST,__const"))) gRkvencCdevsw = {
  rkvencOpenClose, rkvencOpenClose, rkvencRead, rkvencWrite,
  rkvencIoctl, rkvencStubStop, rkvencStubReset, nullptr,
  rkvencStubSelect, rkvencStubMmap, rkvencStubStrategy, nullptr, nullptr, 0
};

void vencInitMain(void *, wait_result_t) {
  IOSleep(4800);
  gMutex   = IOLockAlloc();
  gC1Lock  = IOLockAlloc();
  if (!gMutex || !gC1Lock) {
    printf(kVencStr1);
    thread_terminate(current_thread());
    return;
  }
  gBounce  = static_cast<uint8_t *>(IOMallocAligned(65536u, 64u));
  if (!gBounce) { thread_terminate(current_thread()); return; }
  thread_t w = nullptr;
  if (kernel_thread_start(core1WorkerMain, nullptr, &w) == KERN_SUCCESS && w) {
    thread_set_thread_name(w, kVencStr6);
    thread_deallocate(w);
  }
  firefly_venc_register_dev();
  printf(kVencStr2, gDevMajor);
  thread_terminate(current_thread());
}

} // namespace

extern "C" void firefly_venc_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  int major = cdevsw_add(-31, &gRkvencCdevsw);
  if (major < 0) major = cdevsw_add(-1, &gRkvencCdevsw);
  if (major >= 0) {
    gDevMajor = major;
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kVencStr3);
  }
}

extern "C" void firefly_venc_start(void) {
  static bool started = false;
  if (started) return;
  unsigned disable = 0;
  if (PE_parse_boot_argn(kVencStr4, &disable, sizeof(disable)) && disable == 1) return;
  started = true;
  thread_t t = nullptr;
  if (kernel_thread_start(vencInitMain, nullptr, &t) == KERN_SUCCESS && t) {
    thread_set_thread_name(t, kVencStr5);
    thread_deallocate(t);
  }
}

extern "C" unsigned long firefly_venc_format(char *buf, unsigned long cap) {
  if (!buf || cap < 64u) return 0u;
  int n = snprintf(
      buf, cap, kVencStr7,
      gReady, gCoreMask, gClkMhz, gHwVer[0], gHwVer[1],
      gMmuStatus[0], gMmuStatus[1], gMmuStatus[2], gMmuStatus[3],
      gBootPassMask, __atomic_load_n(&gTotalFrames, __ATOMIC_RELAXED),
      gLast1cFpsX10 / 10u, gLast1cFpsX10 % 10u,
      gLast2cFpsX10 / 10u, gLast2cFpsX10 % 10u, gLast2cMpix);
  if (n < 0) return 0u;
  return static_cast<unsigned long>(n) < cap ? static_cast<unsigned long>(n) : (cap - 1u);
}

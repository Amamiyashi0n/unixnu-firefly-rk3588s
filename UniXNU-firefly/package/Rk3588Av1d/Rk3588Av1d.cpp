// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Av1d.cpp: Bare-Metal macOS Sequoia XNU Driver for RK3588S Dedicated AV1 Hardware Decoder
//                 (av1d@fdc70000 VeriSilicon VPU981 + cache@fdc80000 + av1d_mmu@fdca0000 on PD_AV1,
//                  396 MHz, 32 MiB <4 GiB WC carveout 0x36000000..0x37ffffff on kernel_map)
#include "Rk3588Av1d.h"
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
int uiomove(const char *cp, int n, struct uio *uio);
user_ssize_t uio_resid(struct uio *a_uio);
off_t uio_offset(struct uio *a_uio);
kern_return_t kernel_thread_start(thread_continue_t continuation, void *parameter, thread_t *new_thread);
void thread_set_thread_name(thread_t thread, const char *name);
void thread_deallocate(thread_t thread);
kern_return_t thread_terminate(thread_t thread);
thread_t current_thread(void);
}

namespace {
#include "Rk3588Av1dTemplate.inc"

const char __attribute__((section("__DATA_CONST,__const"))) kAv1dStr0[] =
    "rk3588-av1d: VPU981 @ 0xfdc70000 id=0x%x build=0x%x syn=0x%x clk=%uMHz mmu_cfg=0x%x pass=0x%x major=%d\n";
const char __attribute__((section("__DATA_CONST,__const"))) kAv1dStr1[] =
    "rk3588-av1d: failed to allocate staging buffers or map 0x36000000 carveout\n";
const char __attribute__((section("__DATA_CONST,__const"))) kAv1dStr2[] =
    "rk3588-av1d: /dev/rkav1d registered (major=%d, lazy VPU981 1080p KEY+GOP4 AV1 decoder armed)\n";
const char __attribute__((section("__DATA_CONST,__const"))) kAv1dStr3[] = "rkav1d";
const char __attribute__((section("__DATA_CONST,__const"))) kAv1dStr4[] = "firefly-no-av1d";
const char __attribute__((section("__DATA_CONST,__const"))) kAv1dStr5[] = "rk3588-av1d-init";
const char __attribute__((section("__DATA_CONST,__const"))) kAv1dStr6[] =
    "ready=%u clk_mhz=%u id=0x%x build=0x%x syn=0x%x mmu_cfg=0x%x pass=0x%x frames=%u fps=%u.%u mpix_s=%u";
const char __attribute__((section("__DATA_CONST,__const"))) kAv1dStrErr[] =
    "rk3588-av1d: err d=%u sta=0x%x axi=%u/%u pkt=%u\n";

const uint32_t * const __attribute__((section("__DATA_CONST,__const"))) kDescRegs[6] = {
  kAv1dRegs_0, kAv1dRegs_1, kAv1dRegs_2, kAv1dRegs_3, kAv1dRegs_4, kAv1dRegs_5
};
const uint8_t * const __attribute__((section("__DATA_CONST,__const"))) kDescTile[6] = {
  kAv1dTile_0, kAv1dTile_1, kAv1dTile_2, kAv1dTile_3, kAv1dTile_4, kAv1dTile_5
};
const uint8_t * const __attribute__((section("__DATA_CONST,__const"))) kDescGm[6] = {
  kAv1dGm_0, kAv1dGm_1, kAv1dGm_2, kAv1dGm_3, kAv1dGm_4, kAv1dGm_5
};

constexpr uint64_t kCruPhys      = 0xfd7c0000ULL;
constexpr uint64_t kPmuPhys      = 0xfd8d8000ULL;
constexpr uint64_t kVcdPhys      = 0xfdc70000ULL;
constexpr uint64_t kCachePhys    = 0xfdc80000ULL;
constexpr uint64_t kMmuPhys      = 0xfdca0000ULL;
constexpr uint32_t kMmioPageSize = 0x00004000u;

constexpr uint32_t kDmaPhysBase  = 0x36000000u;
constexpr uint32_t kDmaPhysSize  = 0x02000000u;

constexpr uint32_t kOffCdfKey    = 0x00004000u;
constexpr uint32_t kOffCdfInter  = 0x00008000u;
constexpr uint32_t kOffCdfOut    = 0x0000c000u;
constexpr uint32_t kOffTileBase  = 0x00010000u;
constexpr uint32_t kOffGmBase    = 0x00018000u;
constexpr uint32_t kOffMcSync    = 0x0001e000u;
constexpr uint32_t kOffFiltMem   = 0x00020000u;
constexpr uint32_t kOffStrm      = 0x00080000u;
constexpr uint32_t kOffPpOut     = 0x01300000u;

constexpr uint32_t kMaxInBytes   = 0x00100000u;
constexpr uint32_t kMaxOutBytes  = 1920u * 1080u * 3u / 2u;

constexpr uint32_t kPmuReq       = 0x010cu;
constexpr uint32_t kPmuAck       = 0x0118u;
constexpr uint32_t kPmuIdle      = 0x0120u;
constexpr uint32_t kPmuPwr       = 0x014cu;
constexpr uint32_t kPmuStatus    = 0x0180u;
constexpr uint32_t kPmuMemPwr    = 0x01a0u;
constexpr uint32_t kPmuMemSt     = 0x01f8u;
constexpr uint32_t kPmuRepair    = 0x0290u;

IOLock             *gMutex       = nullptr;
IOMemoryDescriptor *gCruDesc     = nullptr;
IOMemoryMap        *gCruMap      = nullptr;
IOMemoryDescriptor *gPmuDesc     = nullptr;
IOMemoryMap        *gPmuMap      = nullptr;
IOMemoryDescriptor *gVcdDesc     = nullptr;
IOMemoryMap        *gVcdMap      = nullptr;
IOMemoryDescriptor *gCacheDesc   = nullptr;
IOMemoryMap        *gCacheMap    = nullptr;
IOMemoryDescriptor *gMmuDesc     = nullptr;
IOMemoryMap        *gMmuMap      = nullptr;
IOMemoryDescriptor *gDmaDesc     = nullptr;
IOMemoryMap        *gDmaMap      = nullptr;

volatile uint8_t *gCru           = nullptr;
volatile uint8_t *gPmu           = nullptr;
volatile uint8_t *gVcd           = nullptr;
volatile uint8_t *gCache         = nullptr;
volatile uint8_t *gMmu           = nullptr;
uint8_t          *gDmaVirt       = nullptr;
uint8_t          *gHeapIn        = nullptr;
uint8_t          *gHeapOut       = nullptr;

int      gDevMajor               = -1;
bool     gHwInited               = false;
uint32_t gReady                  = 0;
uint32_t gClkMhz                 = 0;
uint32_t gHwId                   = 0;
uint32_t gHwBuildId              = 0;
uint32_t gHwSynId                = 0;
uint32_t gMmuCfg                 = 0;
uint32_t gBootPassMask           = 0;
volatile uint32_t gTotalFrames   = 0;
uint32_t gLastFpsX10             = 0;
uint32_t gLastMpixS              = 0;
uint32_t gStagedInBytes          = 0;
uint32_t gStagedOutBytes         = 0;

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

void wcZero64(void *p, size_t bytes) {
  uint64_t *q = static_cast<uint64_t *>(p);
  const size_t n = bytes / 8u;
  for (size_t i = 0; i < n; ++i) q[i] = 0ULL;
  dsbSy();
}

void wcCopyToDma(uint8_t *dst, const uint8_t *src, size_t bytes) {
  uint64_t *d64 = reinterpret_cast<uint64_t *>(dst);
  const uint64_t *s64 = reinterpret_cast<const uint64_t *>(src);
  const size_t n64 = bytes / 8u;
  for (size_t i = 0; i < n64; ++i) d64[i] = s64[i];
  for (size_t i = n64 * 8u; i < bytes; ++i) dst[i] = src[i];
  dsbSy();
}

void wcCopyFromDma(uint8_t *dst, const uint8_t *src, size_t bytes) {
  dsbSy();
  uint64_t *d64 = reinterpret_cast<uint64_t *>(dst);
  const uint64_t *s64 = reinterpret_cast<const uint64_t *>(src);
  const size_t n64 = bytes / 8u;
  for (size_t i = 0; i < n64; ++i) d64[i] = s64[i];
  for (size_t i = n64 * 8u; i < bytes; ++i) dst[i] = src[i];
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

void resetAv1Core() {
  if (!gCru || !gPmu) return;
  wr32(gPmu, kPmuReq, (1u << (9u + 16u)) | (1u << 9u));
  for (unsigned w = 0; w < 200u; ++w) {
    if (rd32(gPmu, kPmuIdle) & (1u << 9u)) break;
    IODelay(2);
  }
  wr32(gCru, 0x0b10u, 0x00240024u);
  IODelay(10);
  wr32(gCru, 0x0b10u, 0x00240000u);
  IODelay(10);
  wr32(gPmu, kPmuReq, (1u << (9u + 16u)));
  for (unsigned w = 0; w < 200u; ++w) {
    if ((rd32(gPmu, kPmuIdle) & (1u << 9u)) == 0u) break;
    IODelay(2);
  }
  if (gMmu && (rd32(gMmu, 0x01acu) & 1u)) {
    wr32(gMmu, 0x01acu, rd32(gMmu, 0x01acu) & ~1u);
    dsbSy();
  }
}

bool ensureHwLocked() {
  if (gHwInited) return (gReady == 1u);
  gHwInited = true;

  gCru   = mapPhysWindow(kCruPhys,   kMmioPageSize, kIOMapInhibitCache, &gCruDesc,   &gCruMap);
  gPmu   = mapPhysWindow(kPmuPhys,   kMmioPageSize, kIOMapInhibitCache, &gPmuDesc,   &gPmuMap);
  gVcd   = mapPhysWindow(kVcdPhys,   kMmioPageSize, kIOMapInhibitCache, &gVcdDesc,   &gVcdMap);
  gCache = mapPhysWindow(kCachePhys, kMmioPageSize, kIOMapInhibitCache, &gCacheDesc, &gCacheMap);
  gMmu   = mapPhysWindow(kMmuPhys,   kMmioPageSize, kIOMapInhibitCache, &gMmuDesc,   &gMmuMap);
  if (!gCru || !gPmu || !gVcd || !gCache || !gMmu || !gDmaVirt) return false;

  (void)powerOnDomain(2u,  -1, -1,  1, -1);
  (void)powerOnDomain(10u, -1, 18,  9,  8);
  const bool pdAv1 = powerOnDomain(12u, -1, 20, 11,  9);

  wr32(gCru, 0x08b0u, 0xffff0000u);
  wr32(gCru, 0x058cu, (0x01ffu << 16) | 0x0082u);
  wr32(gCru, 0x0910u, 0x003f0000u);
  IODelay(10);
  wr32(gCru, 0x0b10u, 0x00360000u);
  IODelay(20);
  resetAv1Core();

  gClkMhz    = 396u;
  gHwId      = rd32(gVcd, 0x0000u);
  gHwBuildId = rd32(gVcd, 309u * 4u);
  gHwSynId   = rd32(gVcd, 310u * 4u);
  gMmuCfg    = rd32(gMmu, 0x01acu);

  wcZero64(gDmaVirt + kOffCdfKey,   0x004000u);
  wcZero64(gDmaVirt + kOffCdfInter, 0x004000u);
  wcZero64(gDmaVirt + kOffCdfOut,   0x004000u);
  wcZero64(gDmaVirt + kOffMcSync,   0x002000u);
  wcZero64(gDmaVirt + kOffFiltMem,  0x040000u);
  wcCopyToDma(gDmaVirt + kOffCdfKey,   kAv1dCdfKey,   sizeof(kAv1dCdfKey));
  wcCopyToDma(gDmaVirt + kOffCdfInter, kAv1dCdfInter, sizeof(kAv1dCdfInter));
  for (uint32_t d = 0; d < 6u; ++d) {
    wcZero64(gDmaVirt + kOffTileBase + d * 0x1000u, 0x1000u);
    wcZero64(gDmaVirt + kOffGmBase   + d * 0x1000u, 0x1000u);
    wcCopyToDma(gDmaVirt + kOffTileBase + d * 0x1000u, kDescTile[d], 32u);
    wcCopyToDma(gDmaVirt + kOffGmBase   + d * 0x1000u, kDescGm[d],   256u);
  }

  gBootPassMask = (pdAv1 && gHwId != 0u) ? 0x7u : 0u;
  gReady        = (gBootPassMask == 0x7u) ? 1u : 0u;
  printf(kAv1dStr0, gHwId, gHwBuildId, gHwSynId, gClkMhz, gMmuCfg, gBootPassMask, gDevMajor);
  return (gReady == 1u);
}

void modeDims(uint32_t rm, uint32_t *outW, uint32_t *outH) {
  if (rm == FIREFLY_AV1D_RES_1920x1080) {
    *outW = 1920u; *outH = 1080u;
  } else if (rm == FIREFLY_AV1D_RES_640x360) {
    *outW = 640u;  *outH = 360u;
  } else {
    *outW = 256u;  *outH = 256u;
  }
}

uint32_t selectDescIdx(uint32_t rm, uint32_t gopIdx) {
  if (rm == FIREFLY_AV1D_RES_1920x1080) {
    return 2u + (gopIdx & 3u);
  }
  if (rm == FIREFLY_AV1D_RES_640x360) {
    return 1u;
  }
  return 0u;
}

bool extractFrameObu(const uint8_t *buf, uint32_t len, uint32_t gopIdx,
                     const uint8_t **outPtr, uint32_t *outLen) {
  if (!buf || len < 4u || len > kMaxInBytes) return false;
  if (len >= 44u && buf[0] == 'D' && buf[1] == 'K' && buf[2] == 'I' && buf[3] == 'F') {
    uint32_t pos = 32u;
    uint32_t idx = 0u;
    while (pos + 12u <= len) {
      const uint32_t psz = static_cast<uint32_t>(buf[pos]) |
                           (static_cast<uint32_t>(buf[pos + 1u]) << 8) |
                           (static_cast<uint32_t>(buf[pos + 2u]) << 16) |
                           (static_cast<uint32_t>(buf[pos + 3u]) << 24);
      pos += 12u;
      if (pos + psz > len) return false;
      if (idx == gopIdx) {
        *outPtr = buf + pos;
        *outLen = psz;
        return (psz > 0u);
      }
      pos += psz;
      ++idx;
    }
    return false;
  }
  *outPtr = buf;
  *outLen = len;
  return true;
}

bool runAv1DecodeHw(uint32_t descIdx, const uint8_t *pktPtr, uint32_t pktBytes,
                    bool stageStream, uint32_t *outIrq, uint32_t *outUs,
                    uint32_t *outAxiRd, uint32_t *outAxiWr) {
  if (descIdx >= 6u || pktBytes == 0u || pktBytes > 0x1fc000u) return false;

  if (stageStream) {
    const uint32_t padEnd = (pktBytes + 255u) & ~255u;
    wcCopyToDma(gDmaVirt + kOffStrm, pktPtr, pktBytes);
    for (uint32_t z = pktBytes; z < padEnd; ++z) gDmaVirt[kOffStrm + z] = 0u;
    wcZero64(gDmaVirt + kOffCdfOut, 0x3000u);
    wcZero64(gDmaVirt + kOffMcSync, 0x1000u);
    if (descIdx <= 2u) {
      wcZero64(gDmaVirt + kOffFiltMem, 0x30000u);
    }
  }
  dsbSy();

  const uint32_t *r = kDescRegs[descIdx];
  const uint32_t strmAligned = (pktBytes + 127u) & ~127u;
  for (uint32_t j = 2u; j < 512u; ++j) {
    const uint32_t val = (j == 6u) ? strmAligned : r[j];
    wr32(gVcd, j * 4u, val);
  }
  dsbSy();

  const uint64_t t0 = nowUs();
  wr32(gVcd, 0x0004u, r[1]);

  uint32_t sta = 0u;
  const uint64_t dl = t0 + 100000ULL;
  while (nowUs() < dl) {
    sta = rd32(gVcd, 0x0004u);
    if (sta & 0x7f000u) break;
    IODelay(2);
  }
  if ((sta & 0x7f000u) == 0u) {
    sta = rd32(gVcd, 0x0004u);
  }
  const uint64_t dt = nowUs() - t0;
  const uint32_t axiRd = rd32(gVcd, 301u * 4u);
  const uint32_t axiWr = rd32(gVcd, 305u * 4u);

  wr32(gVcd,   0x0004u, 0u);
  wr32(gCache, 0x0020u, 0u);
  wr32(gCache, 0x0204u, 0u);
  wr32(gCache, 0x0208u, 0u);
  dsbSy();

  if (outIrq)   *outIrq   = sta;
  if (outUs)    *outUs    = static_cast<uint32_t>(dt);
  if (outAxiRd) *outAxiRd = axiRd;
  if (outAxiWr) *outAxiWr = axiWr;

  const bool ok = ((sta & 0x1000u) != 0u) && ((sta & 0x7e000u) == 0u);
  if (!ok) {
    printf(kAv1dStrErr, descIdx, sta, axiRd, axiWr, pktBytes);
    resetAv1Core();
  } else {
    __atomic_fetch_add(&gTotalFrames, 1u, __ATOMIC_RELAXED);
  }
  return ok;
}

int rkav1dOpenClose(dev_t, int, int, struct proc *) { return 0; }
int rkav1dStubStop(void *, int) { return 0; }
int rkav1dStubReset(int) { return 0; }
int rkav1dStubSelect(dev_t, int, void *, struct proc *) { return 1; }
int rkav1dStubMmap(dev_t, int64_t, int) { return -1; }
void rkav1dStubStrategy(void *) {}

int rkav1dRead(dev_t, struct uio *uio, int) {
  if (!gMutex || !gHeapOut) return 6;
  IOLockLock(gMutex);
  const off_t off = uio_offset(uio);
  user_ssize_t resid = uio_resid(uio);
  int err = 0;
  if (off >= 0 && static_cast<uint64_t>(off) < gStagedOutBytes && resid > 0) {
    const uint32_t avail = gStagedOutBytes - static_cast<uint32_t>(off);
    const int chunk = (resid < static_cast<user_ssize_t>(avail)) ? static_cast<int>(resid) : static_cast<int>(avail);
    err = uiomove(reinterpret_cast<const char *>(gHeapOut + off), chunk, uio);
  }
  IOLockUnlock(gMutex);
  return err;
}

int rkav1dWrite(dev_t, struct uio *uio, int) {
  if (!gMutex || !gHeapIn) return 6;
  IOLockLock(gMutex);
  const off_t off = uio_offset(uio);
  user_ssize_t resid = uio_resid(uio);
  int err = 0;
  if (off >= 0 && static_cast<uint64_t>(off) < kMaxInBytes && resid > 0) {
    const uint32_t avail = kMaxInBytes - static_cast<uint32_t>(off);
    const int chunk = (resid < static_cast<user_ssize_t>(avail)) ? static_cast<int>(resid) : static_cast<int>(avail);
    err = uiomove(reinterpret_cast<char *>(gHeapIn + off), chunk, uio);
    if (err == 0) {
      const uint32_t endPos = static_cast<uint32_t>(off) + static_cast<uint32_t>(chunk);
      if (off == 0 || endPos > gStagedInBytes) gStagedInBytes = endPos;
    }
  } else {
    err = 22;
  }
  IOLockUnlock(gMutex);
  return err;
}

int rkav1dIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gMutex || !data) return 22;

  if (cmd == FIREFLY_AV1D_IOC_INFO) {
    IOLockLock(gMutex);
    (void)ensureHwLocked();
    FireflyAv1dInfo *inf = reinterpret_cast<FireflyAv1dInfo *>(data);
    inf->magic          = FIREFLY_AV1D_MAGIC;
    inf->ready          = gReady;
    inf->clk_mhz        = gClkMhz;
    inf->hw_id          = gHwId;
    inf->hw_build_id    = gHwBuildId;
    inf->hw_syn_id      = gHwSynId;
    inf->mmu_cfg        = gMmuCfg;
    inf->boot_pass_mask = gBootPassMask;
    inf->dma_phys_base  = kDmaPhysBase;
    inf->dma_phys_size  = kDmaPhysSize;
    inf->total_frames   = __atomic_load_n(&gTotalFrames, __ATOMIC_RELAXED);
    inf->last_fps_x10   = gLastFpsX10;
    inf->last_mpix_s    = gLastMpixS;
    IOLockUnlock(gMutex);
    return 0;
  }

  if (cmd == FIREFLY_AV1D_IOC_DECODE) {
    IOLockLock(gMutex);
    if (!ensureHwLocked()) { IOLockUnlock(gMutex); return 6; }
    FireflyAv1dDecodeReq *req = reinterpret_cast<FireflyAv1dDecodeReq *>(data);
    const uint32_t rm     = (req->res_mode <= FIREFLY_AV1D_RES_1920x1080) ? req->res_mode : 0u;
    const uint32_t gopIdx = req->flags & 0xffffu;
    const uint32_t inLen  = (req->in_bytes != 0u && req->in_bytes <= kMaxInBytes) ? req->in_bytes : gStagedInBytes;
    const uint8_t *pktPtr = nullptr;
    uint32_t pktLen = 0u;
    if (!extractFrameObu(gHeapIn, inLen, gopIdx, &pktPtr, &pktLen)) {
      IOLockUnlock(gMutex);
      return 22;
    }
    uint32_t w = 0u, h = 0u;
    modeDims(rm, &w, &h);
    const uint32_t descIdx = selectDescIdx(rm, gopIdx);
    uint32_t irq = 0u, us = 0u, ar = 0u, aw = 0u;
    const bool ok = runAv1DecodeHw(descIdx, pktPtr, pktLen, true, &irq, &us, &ar, &aw);
    const uint32_t nv12Bytes = w * h * 3u / 2u;
    if (ok) {
      wcCopyFromDma(gHeapOut, gDmaVirt + kOffPpOut, nv12Bytes);
      gStagedOutBytes = nv12Bytes;
    }
    req->width          = w;
    req->height         = h;
    req->irq_status     = irq;
    req->elapsed_us     = us;
    req->axi_rd_words   = ar;
    req->axi_wr_words   = aw;
    req->pkt_bytes      = pktLen;
    req->out_nv12_bytes = ok ? nv12Bytes : 0u;
    IOLockUnlock(gMutex);
    return ok ? 0 : 5;
  }

  if (cmd == FIREFLY_AV1D_IOC_BENCH) {
    IOLockLock(gMutex);
    if (!ensureHwLocked()) { IOLockUnlock(gMutex); return 6; }
    FireflyAv1dBenchReq *req = reinterpret_cast<FireflyAv1dBenchReq *>(data);
    const uint32_t rm     = (req->res_mode <= FIREFLY_AV1D_RES_1920x1080) ? req->res_mode : 0u;
    const uint32_t gopLen = (rm == FIREFLY_AV1D_RES_1920x1080 && req->gop_len == 4u) ? 4u : 1u;
    const uint32_t iters  = (req->frames == 0u) ? 1u : ((req->frames > 4096u) ? 4096u : req->frames);
    const uint32_t inLen  = (req->in_bytes != 0u && req->in_bytes <= kMaxInBytes) ? req->in_bytes : gStagedInBytes;

    const uint8_t *pkts[4] = { nullptr, nullptr, nullptr, nullptr };
    uint32_t       plens[4] = { 0u, 0u, 0u, 0u };
    for (uint32_t g = 0; g < gopLen; ++g) {
      if (!extractFrameObu(gHeapIn, inLen, g, &pkts[g], &plens[g])) {
        IOLockUnlock(gMutex);
        return 22;
      }
    }
    if (gopLen == 1u) {
      const uint32_t padEnd = (plens[0] + 255u) & ~255u;
      wcCopyToDma(gDmaVirt + kOffStrm, pkts[0], plens[0]);
      for (uint32_t z = plens[0]; z < padEnd; ++z) gDmaVirt[kOffStrm + z] = 0u;
      wcZero64(gDmaVirt + kOffCdfOut,  0x3000u);
      wcZero64(gDmaVirt + kOffMcSync,  0x1000u);
      wcZero64(gDmaVirt + kOffFiltMem, 0x30000u);
    }

    uint32_t w = 0u, h = 0u;
    modeDims(rm, &w, &h);
    uint32_t errs = 0u;
    uint64_t axiSum = 0ULL;
    const uint64_t t0 = nowUs();
    for (uint32_t i = 0; i < iters; ++i) {
      const uint32_t g = (gopLen == 4u) ? (i & 3u) : 0u;
      const uint32_t d = selectDescIdx(rm, g);
      uint32_t ar = 0u, aw = 0u;
      if (!runAv1DecodeHw(d, pkts[g], plens[g], (gopLen > 1u), nullptr, nullptr, &ar, &aw)) {
        ++errs;
        break;
      }
      axiSum += static_cast<uint64_t>(ar) + static_cast<uint64_t>(aw);
    }
    uint64_t dt = nowUs() - t0;
    if (dt == 0ULL) dt = 1ULL;

    const uint64_t totPix = static_cast<uint64_t>(iters) * static_cast<uint64_t>(w) * static_cast<uint64_t>(h);
    const uint32_t fpsX10 = static_cast<uint32_t>((static_cast<uint64_t>(iters) * 10000000ULL) / dt);
    const uint32_t mpixS  = static_cast<uint32_t>(totPix / dt);
    if (errs == 0u) {
      gLastFpsX10 = fpsX10;
      gLastMpixS  = mpixS;
    }

    req->total_frames    = (errs == 0u) ? iters : 0u;
    req->elapsed_us      = static_cast<uint32_t>(dt);
    req->errors          = errs;
    req->fps_x10         = (errs == 0u) ? fpsX10 : 0u;
    req->mpix_s          = (errs == 0u) ? mpixS  : 0u;
    req->total_pixels    = (errs == 0u) ? totPix : 0ULL;
    req->total_axi_words = (errs == 0u) ? axiSum : 0ULL;
    IOLockUnlock(gMutex);
    return (errs == 0u) ? 0 : 5;
  }

  return 25;
}

const struct cdevsw __attribute__((section("__DATA_CONST,__const"))) gRkav1dCdevsw = {
  rkav1dOpenClose, rkav1dOpenClose, rkav1dRead, rkav1dWrite,
  rkav1dIoctl, rkav1dStubStop, rkav1dStubReset, nullptr,
  rkav1dStubSelect, rkav1dStubMmap, rkav1dStubStrategy, nullptr, nullptr, 0
};

void av1dInitMain(void *, wait_result_t) {
  IOSleep(5200);
  gMutex   = IOLockAlloc();
  gHeapIn  = static_cast<uint8_t *>(IOMalloc(kMaxInBytes));
  gHeapOut = static_cast<uint8_t *>(IOMalloc(kMaxOutBytes));
  gDmaVirt = const_cast<uint8_t *>(mapPhysWindow(kDmaPhysBase, kDmaPhysSize, kIOMapWriteCombineCache, &gDmaDesc, &gDmaMap));
  if (!gMutex || !gHeapIn || !gHeapOut || !gDmaVirt) {
    printf(kAv1dStr1);
    thread_terminate(current_thread());
    return;
  }
  for (size_t z = 0; z < kMaxInBytes / 8u; ++z)  reinterpret_cast<uint64_t *>(gHeapIn)[z]  = 0ULL;
  for (size_t z = 0; z < kMaxOutBytes / 8u; ++z) reinterpret_cast<uint64_t *>(gHeapOut)[z] = 0ULL;
  firefly_av1d_register_dev();
  printf(kAv1dStr2, gDevMajor);
  thread_terminate(current_thread());
}

} // namespace

extern "C" void firefly_av1d_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  int major = cdevsw_add(-33, &gRkav1dCdevsw);
  if (major < 0) major = cdevsw_add(-1, &gRkav1dCdevsw);
  if (major >= 0) {
    gDevMajor = major;
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kAv1dStr3);
  }
}

extern "C" void firefly_av1d_start(void) {
  static bool started = false;
  if (started) return;
  unsigned disable = 0;
  if (PE_parse_boot_argn(kAv1dStr4, &disable, sizeof(disable)) && disable == 1) return;
  started = true;
  thread_t t = nullptr;
  if (kernel_thread_start(av1dInitMain, nullptr, &t) == KERN_SUCCESS && t) {
    thread_set_thread_name(t, kAv1dStr5);
    thread_deallocate(t);
  }
}

extern "C" unsigned long firefly_av1d_format(char *buf, unsigned long cap) {
  if (!buf || cap < 64u) return 0u;
  int n = snprintf(
      buf, cap, kAv1dStr6,
      gReady, gClkMhz, gHwId, gHwBuildId, gHwSynId, gMmuCfg, gBootPassMask,
      __atomic_load_n(&gTotalFrames, __ATOMIC_RELAXED),
      gLastFpsX10 / 10u, gLastFpsX10 % 10u, gLastMpixS);
  if (n < 0) return 0u;
  return static_cast<unsigned long>(n) < cap ? static_cast<unsigned long>(n) : (cap - 1u);
}

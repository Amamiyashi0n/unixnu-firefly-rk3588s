// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// Rk3588Dma: Native macOS Sequoia 15.8.3 RK3588S Dual ARM PL330 System DMA,
//            64-Slot Hardware Spinlock & 5-Island 25-Ring PVTM Silicon Telemetry
//   1. Lazy on-demand ioctl bring-up (0 MMIO touches before firefly-adbd online)
//   2. Maps <4 GiB 2 MiB DMA carveout (0x30900000..0x30afffff) & MMIO on kernel_map
//      via IOMemoryDescriptor::withPhysicalAddress (0 bytes consumed from g_io_map)
//   3. Drives dmac0 @ 0xfea10000 + dmac1 @ 0xfea30000 (16 parallel microcoded channels:
//      burst MEMCPY, zero-read DMASTZ clear, and chained multi-segment Scatter-Gather)
//   4. Drives hwspinlock @ 0xfe5a0000 (64 hardware atomic mutexes) & 5-island PVTM
//      silicon ring oscillators (bigcore0/bigcore1/litcore/npu/gpu = 25 rings)

#include "Rk3588Dma.h"
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOBufferMemoryDescriptor.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <kern/clock.h>
#include <kern/thread.h>
#include <machine/machine_routines.h>
#include <pexpert/pexpert.h>
#include <stdint.h>

extern "C" {
kern_return_t kernel_thread_start(thread_continue_t continuation, void *parameter, thread_t *new_thread);
void thread_set_thread_name(thread_t thread, const char *name);
void thread_deallocate(thread_t thread);
kern_return_t thread_terminate(thread_t thread);
thread_t current_thread(void);

struct uio;
struct proc;
typedef int32_t dev_t;
typedef uint32_t uid_t;
typedef uint32_t gid_t;
typedef int64_t user_ssize_t;
typedef int64_t off_t;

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

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
extern "C" void firefly_cdev_sync_slot(uint32_t slot);
extern "C" unsigned long firefly_dma_format(char *buf, unsigned long cap);

namespace {
const char __attribute__((section("__DATA_CONST,__const"))) kDmaStr0[] = "rk3588-dma: PL330 dmac0(id=0x%x,%ubit,ns=%u,pass=%u) dmac1(id=0x%x,%ubit,ns=%u,pass=%u) hwlock=%u pvtm_mask=0x%x\n";
const char __attribute__((section("__DATA_CONST,__const"))) kDmaStr1[] = "rk3588-dma: failed to allocate staging buffers or map 0x30900000 carveout\n";
const char __attribute__((section("__DATA_CONST,__const"))) kDmaStr2[] = "rk3588-dma: /dev/rkdma registered (major=%d, lazy Dual-PL330 + HWSpinlock + PVTM armed)\n";
const char __attribute__((section("__DATA_CONST,__const"))) kDmaStr3[] = "rkdma";
const char __attribute__((section("__DATA_CONST,__const"))) kDmaStr4[] = "firefly-no-dma";
const char __attribute__((section("__DATA_CONST,__const"))) kDmaStr5[] = "rk3588-dma-init";
const char __attribute__((section("__DATA_CONST,__const"))) kDmaStr6[] = "ready_mask=0x%x periph_id=[0x%x,0x%x] bus_bits=[%u,%u] chans=%u boot_pass=0x%x hwlock=%u pvtm_mask=0x%x pvtm_khz=[%u,%u,%u,%u,%u] xfers=%u bytes=%llu bw_mbs=[1ch:%u,8ch:%u,16ch:%u,zero:%u]";

constexpr uint64_t kCruPhys      = 0xfd7c0000ULL; // spans top + bigcore0/1 + dsu CRU (0x60000)
constexpr uint64_t kCruMapSize   = 0x00060000ULL;
constexpr uint64_t kPmuPhys      = 0xfd8d8000ULL;
constexpr uint64_t kDmacPhys[2]  = { 0xfea10000ULL, 0xfea30000ULL };
constexpr uint64_t kHwlockPhys   = 0xfe5a0000ULL;
constexpr uint32_t kMmioPageSize = 0x00004000u;

// Dedicated <4 GiB 2 MiB DMA carveout: 0x30900000..0x30afffff
constexpr uint32_t kDmaPhysSize  = 0x00200000u;

extern "C" uint8_t *firefly_alloc_low4g_dma(uint32_t bytes, uint64_t prefMask, uint32_t *outPhys);
uint32_t gDmaPhysBase = 0u;
//   0x000000..0x01ffff (128 KiB): 16 chans x 16 rotating 512 B microcode slots
constexpr uint32_t kOffMcode     = 0x000000u;
constexpr uint32_t kMcSlots      = 16u;
constexpr uint32_t kMcSlotBytes  = 512u;
//   0x020000..0x09ffff (512 KiB): 16 chans x 32 KiB parallel source buffers
constexpr uint32_t kOffParSrc    = 0x020000u;
constexpr uint32_t kParChanCap   = 0x008000u;
//   0x0a0000..0x11ffff (512 KiB): 16 chans x 32 KiB parallel destination buffers
constexpr uint32_t kOffParDst    = 0x0a0000u;
//   0x120000..0x15ffff (256 KiB): Userland / SG staging source
constexpr uint32_t kOffUserSrc   = 0x120000u;
constexpr uint32_t kUserCap      = 0x040000u;
//   0x160000..0x19ffff (256 KiB): Userland / SG staging destination
constexpr uint32_t kOffUserDst   = 0x160000u;

// ARM PrimeCell PL330 register offsets (drivers/dma/pl330.c)
constexpr uint32_t kRegDs        = 0x000u;
constexpr uint32_t kRegInten     = 0x020u;
constexpr uint32_t kRegIntclr    = 0x02cu;
constexpr uint32_t kRegFsm       = 0x030u;
constexpr uint32_t kRegFsc       = 0x034u;
constexpr uint32_t kRegFtc       = 0x040u;
constexpr uint32_t kRegCs        = 0x100u;
constexpr uint32_t kRegCpc       = 0x104u;
constexpr uint32_t kRegDbgStatus = 0xd00u;
constexpr uint32_t kRegDbgCmd    = 0xd04u;
constexpr uint32_t kRegDbgInst0  = 0xd08u;
constexpr uint32_t kRegDbgInst1  = 0xd0cu;
constexpr uint32_t kRegCr0       = 0xe00u;
constexpr uint32_t kRegCrd       = 0xe14u;
constexpr uint32_t kRegPeriphId0 = 0xfe0u;
constexpr uint32_t kRegPcellId0  = 0xff0u;

// PL330 opcodes
constexpr uint8_t kCmdEnd    = 0x00u;
constexpr uint8_t kCmdKill   = 0x01u;
constexpr uint8_t kCmdLd     = 0x04u;
constexpr uint8_t kCmdSt     = 0x08u;
constexpr uint8_t kCmdStz    = 0x0cu;
constexpr uint8_t kCmdRmb    = 0x12u;
constexpr uint8_t kCmdWmb    = 0x13u;
constexpr uint8_t kCmdLp0    = 0x20u;
constexpr uint8_t kCmdLp1    = 0x22u;
constexpr uint8_t kCmdLpend0 = 0x38u;
constexpr uint8_t kCmdLpend1 = 0x3cu;
constexpr uint8_t kCmdGo     = 0xa0u;
constexpr uint8_t kCmdMov    = 0xbcu;

struct PvtmIslandSpec {
  uint64_t phys;
  uint32_t numRings;
  int32_t  pmuRepairBit; // -1 = always powered, 1 = PD_GPU, 2 = PD_NPUTOP
};

const PvtmIslandSpec __attribute__((section("__DATA_CONST,__const"))) kPvtmSpecs[5] = {
  { 0xfda40000ULL, 7u, -1 }, // bigcore0_pvtm
  { 0xfda50000ULL, 7u, -1 }, // bigcore1_pvtm
  { 0xfda60000ULL, 7u, -1 }, // litcore_pvtm
  { 0xfdaf0000ULL, 2u,  2 }, // npu_pvtm (requires PD_NPUTOP repair bit 2)
  { 0xfdb30000ULL, 2u,  1 }, // gpu_pvtm (requires PD_GPU repair bit 1)
};

struct DmacState {
  volatile uint32_t *regs;
  uint32_t periphId;
  uint32_t pcellId;
  uint32_t cr0;
  uint32_t crd;
  uint32_t busShift;
  uint32_t busBits;
  uint32_t fifoDepth;
  uint32_t numChan;
  uint32_t numPeri;
  uint32_t manNs;
  uint32_t ready;
  uint32_t bootPass;
};

DmacState gDmac[2] = {};
volatile uint32_t *gCru    = nullptr;
volatile uint32_t *gPmu    = nullptr;
volatile uint32_t *gHwlock = nullptr;
volatile uint32_t *gPvtm[5] = {};
uint8_t *gDmaVirt = nullptr;
uint8_t *gUserHeapIn  = nullptr;
uint8_t *gUserHeapOut = nullptr;
IOLock  *gMutex = nullptr;

uint32_t gSlotSeq[16] = {};
volatile uint32_t gHwInitDone = 0;
volatile uint32_t gStagedInLen = 0;
volatile uint32_t gStagedOutLen = 0;
volatile uint32_t gHwlockReady = 0;
volatile uint32_t gHwlockPass  = 0;
volatile uint32_t gPvtmReadyMask = 0;
volatile uint32_t gPvtmRing0Khz[5] = {};
volatile uint32_t gTotalXfers = 0;
volatile uint64_t gTotalBytes = 0;
volatile uint32_t gLast1ChMbs  = 0;
volatile uint32_t gLast8ChMbs  = 0;
volatile uint32_t gLast16ChMbs = 0;
volatile uint32_t gLastZeroMbs = 0;
volatile uint32_t gLastFaultFsc = 0;
volatile uint32_t gLastFaultFtc = 0;
volatile int gDevMajor = -1;

vm_offset_t mapPhysKernelVa(IOPhysicalAddress phys, IOByteCount len, IOOptionBits cacheMode) {
  IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(phys, len, kIODirectionInOut);
  if (!md) return 0;
  IOMemoryMap *m = md->createMappingInTask(kernel_task, 0, kIOMapAnywhere | cacheMode);
  if (!m) {
    md->release();
    return 0;
  }
  return static_cast<vm_offset_t>(m->getVirtualAddress());
}

inline void dsb() { __asm__ volatile("dsb sy" ::: "memory"); }
inline uint32_t rd32(volatile uint32_t *b, uint32_t off) { return b[off / 4u]; }
inline void wr32(volatile uint32_t *b, uint32_t off, uint32_t v) {
  b[off / 4u] = v;
  dsb();
}

uint64_t nowUs() {
  uint64_t abs = 0, ns = 0;
  clock_get_uptime(&abs);
  absolutetime_to_nanoseconds(abs, &ns);
  return ns / 1000ULL;
}

void wcFill32(void *ptr, uint32_t val, size_t bytes) {
  volatile uint32_t *w = reinterpret_cast<volatile uint32_t *>(ptr);
  const size_t n = bytes / 4u;
  for (size_t i = 0; i < n; ++i) w[i] = val;
  volatile uint8_t *b = reinterpret_cast<volatile uint8_t *>(ptr);
  for (size_t i = n * 4u; i < bytes; ++i) b[i] = static_cast<uint8_t>(val);
  dsb();
}

void wcCopyBytes(void *dst, const void *src, size_t bytes) {
  volatile uint32_t *dw = reinterpret_cast<volatile uint32_t *>(dst);
  const volatile uint32_t *sw = reinterpret_cast<const volatile uint32_t *>(src);
  const size_t n = bytes / 4u;
  for (size_t i = 0; i < n; ++i) dw[i] = sw[i];
  volatile uint8_t *db = reinterpret_cast<volatile uint8_t *>(dst);
  const volatile uint8_t *sb = reinterpret_cast<const volatile uint8_t *>(src);
  for (size_t i = n * 4u; i < bytes; ++i) db[i] = sb[i];
  dsb();
}

uint32_t calcCrc32(const uint8_t *p, size_t len) {
  uint32_t crc = 0xffffffffu;
  for (size_t i = 0; i < len; ++i) {
    crc ^= p[i];
    for (unsigned b = 0; b < 8u; ++b) {
      const uint32_t mask = -(crc & 1u);
      crc = (crc >> 1u) ^ (0xedb88320u & mask);
    }
  }
  return ~crc;
}

bool waitDbgIdle(volatile uint32_t *regs, uint32_t timeoutUs) {
  const uint64_t dl = nowUs() + timeoutUs;
  while (nowUs() <= dl) {
    if ((rd32(regs, kRegDbgStatus) & 1u) == 0u) return true;
  }
  return ((rd32(regs, kRegDbgStatus) & 1u) == 0u);
}

void killThread(volatile uint32_t *regs, uint32_t chanIdx, bool asManager) {
  if (!waitDbgIdle(regs, 500u)) return;
  uint32_t inst0 = static_cast<uint32_t>(kCmdKill) << 16;
  if (!asManager) inst0 |= 1u | ((chanIdx & 0x7u) << 8);
  wr32(regs, kRegDbgInst0, inst0);
  wr32(regs, kRegDbgInst1, 0u);
  wr32(regs, kRegDbgCmd, 0u);
  (void)waitDbgIdle(regs, 500u);
}

bool ensureChanStopped(volatile uint32_t *regs, uint32_t chanIdx) {
  if ((rd32(regs, kRegCs + chanIdx * 8u) & 0xfu) == 0u) return true;
  killThread(regs, chanIdx, false);
  const uint64_t dl = nowUs() + 1000u;
  while (nowUs() <= dl) {
    if ((rd32(regs, kRegCs + chanIdx * 8u) & 0xfu) == 0u) return true;
    IODelay(2);
  }
  return ((rd32(regs, kRegCs + chanIdx * 8u) & 0xfu) == 0u);
}

uint32_t makeCcr(bool srcInc, bool dstInc, uint32_t bszShift, uint32_t burstBeats, bool isNs) {
  uint32_t ccr = 0u;
  if (srcInc) ccr |= (1u << 0);
  if (dstInc) ccr |= (1u << 14);
  if (isNs)   ccr |= (1u << 9) | (1u << 23);
  ccr |= ((bszShift & 0x7u) << 1) | ((bszShift & 0x7u) << 15);
  ccr |= (((burstBeats - 1u) & 0xfu) << 4) | (((burstBeats - 1u) & 0xfu) << 18);
  return ccr;
}

uint32_t emitMov(volatile uint8_t *mc, uint32_t off, uint8_t regIdx, uint32_t val) {
  mc[off + 0u] = kCmdMov;
  mc[off + 1u] = regIdx;
  mc[off + 2u] = static_cast<uint8_t>(val);
  mc[off + 3u] = static_cast<uint8_t>(val >> 8);
  mc[off + 4u] = static_cast<uint8_t>(val >> 16);
  mc[off + 5u] = static_cast<uint8_t>(val >> 24);
  return off + 6u;
}

uint32_t emitLoopBody(volatile uint8_t *mc, uint32_t off, uint32_t count, const uint8_t *body, uint32_t bodyLen) {
  while (count >= 256u) {
    const uint32_t q = (count / 256u > 256u) ? 256u : (count / 256u);
    mc[off + 0u] = kCmdLp0;
    mc[off + 1u] = static_cast<uint8_t>(q - 1u);
    off += 2u;
    const uint32_t ljmp0 = off;
    mc[off + 0u] = kCmdLp1;
    mc[off + 1u] = 255u;
    off += 2u;
    const uint32_t ljmp1 = off;
    for (uint32_t i = 0; i < bodyLen; ++i) mc[off++] = body[i];
    mc[off + 0u] = kCmdLpend1;
    mc[off + 1u] = static_cast<uint8_t>(off - ljmp1);
    off += 2u;
    mc[off + 0u] = kCmdLpend0;
    mc[off + 1u] = static_cast<uint8_t>(off - ljmp0);
    off += 2u;
    count -= q * 256u;
  }
  if (count > 1u) {
    mc[off + 0u] = kCmdLp1;
    mc[off + 1u] = static_cast<uint8_t>(count - 1u);
    off += 2u;
    const uint32_t ljmp1 = off;
    for (uint32_t i = 0; i < bodyLen; ++i) mc[off++] = body[i];
    mc[off + 0u] = kCmdLpend1;
    mc[off + 1u] = static_cast<uint8_t>(off - ljmp1);
    off += 2u;
  } else if (count == 1u) {
    for (uint32_t i = 0; i < bodyLen; ++i) mc[off++] = body[i];
  }
  return off;
}

uint32_t emitSegmentMcode(const DmacState &dm, volatile uint8_t *mc, uint32_t off, uint32_t *ioCcr, bool *hasCcr,
                          uint32_t op, uint32_t srcPa, uint32_t dstPa, uint32_t bytes) {
  if (bytes == 0u) return off;
  const bool isNs = (dm.manNs != 0u);
  const bool r1p0 = (((dm.periphId >> 20) & 0xfu) >= 1u);
  const uint8_t copyBodyFast[2] = { kCmdLd, kCmdSt };
  const uint8_t copyBodySafe[4] = { kCmdLd, kCmdRmb, kCmdSt, kCmdWmb };
  const uint8_t zeroBody[1]     = { kCmdStz };
  const uint8_t *body = (op == FIREFLY_DMA_OP_ZERO) ? zeroBody : (r1p0 ? copyBodyFast : copyBodySafe);
  const uint32_t bodyLen = (op == FIREFLY_DMA_OP_ZERO) ? 1u : (r1p0 ? 2u : 4u);
  const bool srcInc = (op != FIREFLY_DMA_OP_ZERO);

  if (srcInc) off = emitMov(mc, off, 0u, srcPa); // SAR = 0
  off = emitMov(mc, off, 2u, dstPa);             // DAR = 2

  const uint32_t busBytes = 1u << dm.busShift;
  const uint32_t alignCheck = srcInc ? (srcPa | dstPa) : dstPa;
  uint32_t rem = bytes;

  if ((alignCheck & (busBytes - 1u)) == 0u) {
    const uint32_t bigUnit = busBytes * 16u;
    const uint32_t bigCnt  = rem / bigUnit;
    if (bigCnt > 0u) {
      const uint32_t ccr = makeCcr(srcInc, true, dm.busShift, 16u, isNs);
      if (!(*hasCcr) || *ioCcr != ccr) { off = emitMov(mc, off, 1u, ccr); *ioCcr = ccr; *hasCcr = true; }
      off = emitLoopBody(mc, off, bigCnt, body, bodyLen);
      rem -= bigCnt * bigUnit;
    }
    const uint32_t beatCnt = rem / busBytes;
    if (beatCnt > 0u) {
      const uint32_t ccr = makeCcr(srcInc, true, dm.busShift, 1u, isNs);
      if (!(*hasCcr) || *ioCcr != ccr) { off = emitMov(mc, off, 1u, ccr); *ioCcr = ccr; *hasCcr = true; }
      off = emitLoopBody(mc, off, beatCnt, body, bodyLen);
      rem -= beatCnt * busBytes;
    }
  }
  if (rem > 0u) {
    // Single-byte beats never straddle an MFIFO line (pl330.c:2811)
    const uint32_t ccr = makeCcr(srcInc, true, 0u, 1u, isNs);
    if (!(*hasCcr) || *ioCcr != ccr) { off = emitMov(mc, off, 1u, ccr); *ioCcr = ccr; *hasCcr = true; }
    off = emitLoopBody(mc, off, rem, body, bodyLen);
  }
  return off;
}

uint32_t allocMcSlotOffset(uint32_t globalCh) {
  const uint32_t slot = (gSlotSeq[globalCh & 15u]++) & (kMcSlots - 1u);
  return kOffMcode + (globalCh & 15u) * (kMcSlots * kMcSlotBytes) + slot * kMcSlotBytes;
}

uint32_t finishMcode(volatile uint8_t *mc, uint32_t off) {
  mc[off++] = kCmdWmb;
  mc[off++] = kCmdEnd;
  while ((off & 7u) != 0u) mc[off++] = kCmdEnd;
  dsb();
  return off;
}

bool launchChannelGo(uint32_t dmacIdx, uint32_t chanIdx, uint32_t mcPhys) {
  DmacState &dm = gDmac[dmacIdx];
  if (!dm.ready || !dm.regs) return false;
  if (!ensureChanStopped(dm.regs, chanIdx)) return false;
  if (!waitDbgIdle(dm.regs, 500u)) return false;
  const uint32_t go0 = static_cast<uint32_t>(kCmdGo) | (dm.manNs ? 0x02u : 0x00u);
  const uint32_t inst0 = (go0 << 16) | ((chanIdx & 0x7u) << 24);
  wr32(dm.regs, kRegDbgInst0, inst0);
  wr32(dm.regs, kRegDbgInst1, mcPhys);
  wr32(dm.regs, kRegDbgCmd, 0u);
  return waitDbgIdle(dm.regs, 500u);
}

bool waitMaskComplete(uint32_t mask16, uint32_t timeoutUs, uint32_t *outFaultMask) {
  *outFaultMask = 0u;
  const uint64_t dl = nowUs() + timeoutUs;
  uint32_t pending = mask16;
  while (pending != 0u) {
    for (uint32_t g = 0; g < 16u; ++g) {
      if ((pending & (1u << g)) == 0u) continue;
      const uint32_t d = g / 8u;
      const uint32_t c = g % 8u;
      volatile uint32_t *regs = gDmac[d].regs;
      const uint32_t fsc = rd32(regs, kRegFsc);
      const uint32_t fsm = rd32(regs, kRegFsm) & 1u;
      const uint32_t cs  = rd32(regs, kRegCs + c * 8u) & 0xfu;
      if (fsm != 0u || (fsc & (1u << c)) != 0u || cs == 0xeu || cs == 0xfu) {
        *outFaultMask |= (1u << g);
        gLastFaultFsc = fsc;
        gLastFaultFtc = rd32(regs, kRegFtc + c * 4u);
        if (fsm != 0u) killThread(regs, 0u, true);
        killThread(regs, c, false);
        pending &= ~(1u << g);
        continue;
      }
      if (cs == 0u) pending &= ~(1u << g);
    }
    if (pending == 0u) break;
    if (nowUs() > dl) {
      for (uint32_t g = 0; g < 16u; ++g) {
        if ((pending & (1u << g)) != 0u) {
          *outFaultMask |= (1u << g);
          killThread(gDmac[g / 8u].regs, g % 8u, false);
        }
      }
      return false;
    }
  }
  dsb();
  return (*outFaultMask == 0u);
}

bool runHwlockCheckLocked(uint32_t iters, FireflyDmaHwlockReq *out) {
  if (!gHwlock) return false;
  // Test slot 63 atomic owner contention & release
  constexpr uint32_t kTestOff = 63u * 4u;
  wr32(gHwlock, kTestOff, 0u);
  wr32(gHwlock, kTestOff, 1u); // owner 1 acquire
  const uint32_t o1 = rd32(gHwlock, kTestOff) & 0xfu;
  wr32(gHwlock, kTestOff, 2u); // owner 2 attempt while owner 1 holds
  const uint32_t oContend = rd32(gHwlock, kTestOff) & 0xfu;
  wr32(gHwlock, kTestOff, 0u); // release
  const uint32_t oRel = rd32(gHwlock, kTestOff) & 0xfu;
  wr32(gHwlock, kTestOff, 2u); // owner 2 acquire after release
  const uint32_t o2 = rd32(gHwlock, kTestOff) & 0xfu;
  wr32(gHwlock, kTestOff, 0u);

  const bool contendOk = (o1 == 1u && oContend == 1u);
  const bool handoffOk = (oRel == 0u && o2 == 2u);
  uint32_t elapsed = 1u;
  if (iters > 0u && contendOk && handoffOk) {
    if (iters > 65536u) iters = 65536u;
    const uint64_t t0 = nowUs();
    for (uint32_t i = 0; i < iters; ++i) {
      const uint32_t slotOff = (56u + (i & 7u)) * 4u;
      wr32(gHwlock, slotOff, 1u);
      if ((rd32(gHwlock, slotOff) & 0xfu) != 1u) return false;
      wr32(gHwlock, slotOff, 0u);
    }
    const uint64_t dt = nowUs() - t0;
    elapsed = (dt > 0ULL) ? static_cast<uint32_t>(dt) : 1u;
  }
  if (out) {
    out->num_locks     = 64u;
    out->contention_ok = contendOk ? 1u : 0u;
    out->handoff_ok    = handoffOk ? 1u : 0u;
    out->elapsed_us    = elapsed;
    out->ops_per_sec   = (iters > 0u) ? static_cast<uint32_t>((static_cast<uint64_t>(iters) * 1000000ULL) / elapsed) : 0u;
  }
  return contendOk && handoffOk;
}

void enablePvtmIslandClocks(uint32_t idx) {
  if (!gCru) return;
  switch (idx) {
    case 0: // bigcore0_pvtm: BIGCORE0_CRU (0x50000)
      wr32(gCru, 0x50800u, (0x3u << (12u + 16u))); // CLK_BIGCORE0_PVTM + CLK_CORE_BIGCORE0_PVTM
      wr32(gCru, 0x50804u, (0x1u << (0u + 16u)));  // PCLK_BIGCORE0_PVTM
      break;
    case 1: // bigcore1_pvtm: BIGCORE1_CRU (0x52000)
      wr32(gCru, 0x52800u, (0x3u << (12u + 16u))); // CLK_BIGCORE1_PVTM + CLK_CORE_BIGCORE1_PVTM
      wr32(gCru, 0x52804u, (0x1u << (0u + 16u)));  // PCLK_BIGCORE1_PVTM
      break;
    case 2: // litcore_pvtm: DSU_CRU (0x58000)
      wr32(gCru, 0x58808u, (0x43u << 16u));        // CLK_LITCORE_PVTM(0), CORE(1), PCLK(6)
      break;
    case 3: // npu_pvtm: CLKGATE_CON29 (0x874), SOFTRST_CON29 (0xa74)
      wr32(gCru, 0x0874u, (0xd000u << 16u));       // bits 12,14,15
      wr32(gCru, 0x0a74u, (0x5000u << 16u));       // deassert bits 12,14
      break;
    case 4: // gpu_pvtm: CLKGATE_CON67 (0x90c), SOFTRST_CON66 (0xb08), SOFTRST_CON67 (0xb0c)
      wr32(gCru, 0x090cu, (0x3u << 16u));          // bits 0,1
      wr32(gCru, 0x0b08u, (0x8000u << 16u));       // deassert SRST_P_GPU_PVTM (66,15)
      wr32(gCru, 0x0b0cu, (0x1u << 16u));          // deassert SRST_GPU_PVTM (67,0)
      break;
  }
  IODelay(5);
}

uint32_t samplePvtmRingKhz(uint32_t idx, uint32_t ringSel, uint32_t timeUs) {
  if (idx >= 5u || !gPvtm[idx]) return 0u;
  const int32_t rpBit = kPvtmSpecs[idx].pmuRepairBit;
  if (rpBit >= 0) {
    if (!gPmu || ((rd32(gPmu, 0x290u) & (1u << static_cast<uint32_t>(rpBit))) == 0u)) return 0u;
  }
  enablePvtmIslandClocks(idx);
  volatile uint32_t *base = gPvtm[idx];
  if ((rd32(base, 0x04u) & (1u << 1u)) != 0u) {
    wr32(base, 0x04u, (1u << 16u)); // bit_start = 0
  }
  wr32(base, 0x04u, (1u << 17u) | (1u << 1u)); // bit_en = 1
  wr32(base, 0x04u, (0x7u << 18u) | ((ringSel & 0x7u) << 2u));
  wr32(base, 0x08u, timeUs * 24u); // 24 MHz reference counter
  wr32(base, 0x04u, (1u << 16u) | 1u); // bit_start = 1
  IODelay(timeUs);
  uint32_t done = 0u;
  for (uint32_t chk = 0; chk < 250u; ++chk) {
    if ((rd32(base, 0x80u) & 1u) != 0u) { done = 1u; break; }
    IODelay(4);
  }
  const uint32_t rawCnt = done ? rd32(base, 0x84u) : 0u;
  wr32(base, 0x04u, (1u << 16u)); // bit_start = 0
  wr32(base, 0x04u, (1u << 17u)); // bit_en = 0
  if (!done || timeUs == 0u) return 0u;
  return static_cast<uint32_t>((static_cast<uint64_t>(rawCnt) * 1000ULL) / timeUs);
}

void refreshPvtmSummaryLocked(uint32_t timeUs) {
  uint32_t mask = 0u;
  for (uint32_t i = 0; i < 5u; ++i) {
    const uint32_t khz = samplePvtmRingKhz(i, 0u, timeUs);
    if (khz > 0u) {
      gPvtmRing0Khz[i] = khz;
      mask |= (1u << i);
    }
  }
  gPvtmReadyMask = mask;
}

bool ensureHardwareInitializedLocked() {
  if (gHwInitDone) return (gDmac[0].ready != 0u && gDmac[1].ready != 0u);
  gHwInitDone = 1u;

  if (!gCru)    gCru    = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kCruPhys, kCruMapSize, kIOMapInhibitCache));
  if (!gPmu)    gPmu    = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kPmuPhys, kMmioPageSize, kIOMapInhibitCache));
  if (!gHwlock) gHwlock = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kHwlockPhys, kMmioPageSize, kIOMapInhibitCache));
  for (uint32_t i = 0; i < 5u; ++i) {
    if (!gPvtm[i]) gPvtm[i] = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kPvtmSpecs[i].phys, kMmioPageSize, kIOMapInhibitCache));
  }
  if (!gCru || !gPmu || !gDmaVirt) return false;

  // Ungate ACLK_DMAC0 (CLKGATE_CON10 bit 5), ACLK_DMAC1 (bit 6), and ACLK_SPINLOCK (CLKGATE_CON18 bit 6)
  wr32(gCru, 0x0828u, (0x60u << 16u));
  wr32(gCru, 0x0848u, (0x40u << 16u));
  IODelay(10);

  for (uint32_t d = 0; d < 2u; ++d) {
    DmacState &dm = gDmac[d];
    dm.regs = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kDmacPhys[d], kMmioPageSize, kIOMapInhibitCache));
    if (!dm.regs) continue;
    dm.periphId = (rd32(dm.regs, kRegPeriphId0 + 0u) & 0xffu)
                | ((rd32(dm.regs, kRegPeriphId0 + 4u) & 0xffu) << 8)
                | ((rd32(dm.regs, kRegPeriphId0 + 8u) & 0xffu) << 16)
                | ((rd32(dm.regs, kRegPeriphId0 + 12u) & 0xffu) << 24);
    dm.pcellId  = (rd32(dm.regs, kRegPcellId0 + 0u) & 0xffu)
                | ((rd32(dm.regs, kRegPcellId0 + 4u) & 0xffu) << 8)
                | ((rd32(dm.regs, kRegPcellId0 + 8u) & 0xffu) << 16)
                | ((rd32(dm.regs, kRegPcellId0 + 12u) & 0xffu) << 24);
    if ((dm.periphId & 0x000fffffu) != 0x00041330u || dm.pcellId != 0xb105f00du) continue;

    dm.cr0       = rd32(dm.regs, kRegCr0);
    dm.crd       = rd32(dm.regs, kRegCrd);
    const uint32_t ds = rd32(dm.regs, kRegDs);
    dm.busShift  = dm.crd & 0x7u;
    if (dm.busShift > 4u) dm.busShift = 4u;
    dm.busBits   = 8u << dm.busShift;
    dm.fifoDepth = ((dm.crd >> 20) & 0x3ffu) + 1u;
    dm.numChan   = ((dm.cr0 >> 4) & 0x7u) + 1u;
    dm.numPeri   = (dm.cr0 & 1u) ? (((dm.cr0 >> 12) & 0x1fu) + 1u) : 0u;
    dm.manNs     = (((dm.cr0 & (1u << 2)) != 0u) || ((ds & (1u << 9)) != 0u)) ? 1u : 0u;

    wr32(dm.regs, kRegInten, 0u);
    wr32(dm.regs, kRegIntclr, 0xffffffffu);
    for (uint32_t c = 0; c < dm.numChan; ++c) (void)ensureChanStopped(dm.regs, c);
    dm.ready = 1u;

    // Run 4 KiB hardware microcode self-test on channel 0
    const uint32_t gch = d * 8u;
    const uint32_t srcOff = kOffParSrc + gch * kParChanCap;
    const uint32_t dstOff = kOffParDst + gch * kParChanCap;
    volatile uint32_t *sp = reinterpret_cast<volatile uint32_t *>(gDmaVirt + srcOff);
    volatile uint32_t *dp = reinterpret_cast<volatile uint32_t *>(gDmaVirt + dstOff);
    for (uint32_t w = 0; w < 1024u; ++w) {
      sp[w] = 0x504c3330u ^ (d << 24) ^ (w * 0x9e3779b1u);
      dp[w] = 0u;
    }
    dsb();
    const uint32_t mcOff = allocMcSlotOffset(gch);
    volatile uint8_t *mc = gDmaVirt + mcOff;
    uint32_t ccr = 0u; bool hasCcr = false;
    uint32_t mlen = emitSegmentMcode(dm, mc, 0u, &ccr, &hasCcr, FIREFLY_DMA_OP_MEMCPY,
                                     gDmaPhysBase + srcOff, gDmaPhysBase + dstOff, 4096u);
    (void)finishMcode(mc, mlen);
    uint32_t fmask = 0u;
    if (launchChannelGo(d, 0u, gDmaPhysBase + mcOff) && waitMaskComplete(1u << gch, 20000u, &fmask)) {
      bool match = true;
      for (uint32_t w = 0; w < 1024u; ++w) {
        if (dp[w] != (0x504c3330u ^ (d << 24) ^ (w * 0x9e3779b1u))) { match = false; break; }
      }
      if (match) dm.bootPass = 1u;
    }
  }

  if (gHwlock) {
    gHwlockReady = 1u;
    gHwlockPass  = runHwlockCheckLocked(0u, nullptr) ? 1u : 0u;
  }
  refreshPvtmSummaryLocked(400u);

  printf(kDmaStr0,
         gDmac[0].periphId, gDmac[0].busBits, gDmac[0].manNs, gDmac[0].bootPass,
         gDmac[1].periphId, gDmac[1].busBits, gDmac[1].manNs, gDmac[1].bootPass,
         gHwlockPass, gPvtmReadyMask);
  return (gDmac[0].ready != 0u && gDmac[1].ready != 0u);
}

int rkdmaOpenClose(dev_t, int, int, struct proc *) { return 0; }
int rkdmaStubStop(void *, int) { return 0; }
int rkdmaStubReset(int) { return 0; }
int rkdmaStubSelect(dev_t, int, void *, struct proc *) { return 1; }
int rkdmaStubMmap(dev_t, int64_t off, int prot) { if (gMutex) { IOLockLock(gMutex); (void)ensureHardwareInitializedLocked(); IOLockUnlock(gMutex); } return firefly_cdev_mmap_slot(4u, off, prot); }
void rkdmaStubStrategy(void *) {}

int rkdmaWrite(dev_t, struct uio *uio, int) {
  if (!gMutex || !gUserHeapIn) return 6;
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0 || static_cast<uint64_t>(resid) > kUserCap) return 22;
  IOLockLock(gMutex);
  const int err = uiomove(reinterpret_cast<char *>(gUserHeapIn), static_cast<int>(resid), uio);
  if (err == 0) gStagedInLen = static_cast<uint32_t>(resid);
  IOLockUnlock(gMutex);
  if (err == 0) firefly_cdev_sync_slot(4u);
  return err;
}

int rkdmaRead(dev_t, struct uio *uio, int) {
  if (!gMutex || !gUserHeapOut) return 6;
  IOLockLock(gMutex);
  if (gStagedOutLen == 0u) {
    (void)ensureHardwareInitializedLocked();
    IOLockUnlock(gMutex);
    char kbuf[640];
    unsigned long len = firefly_dma_format(kbuf, sizeof(kbuf) - 2u);
    kbuf[len++] = 0x0a; kbuf[len] = 0;
    const off_t off0 = uio_offset(uio);
    if (off0 < 0 || static_cast<unsigned long>(off0) >= len) return 0;
    const user_ssize_t r0 = uio_resid(uio);
    if (r0 <= 0) return 0;
    const unsigned long av0 = len - static_cast<unsigned long>(off0);
    const int ch0 = (static_cast<unsigned long>(r0) < av0) ? static_cast<int>(r0) : static_cast<int>(av0);
    return uiomove(kbuf + off0, ch0, uio);
  }
  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<uint64_t>(off) >= gStagedOutLen) {
    IOLockUnlock(gMutex);
    return 0;
  }
  user_ssize_t want = uio_resid(uio);
  const uint32_t avail = gStagedOutLen - static_cast<uint32_t>(off);
  if (want > static_cast<user_ssize_t>(avail)) want = avail;
  const int err = uiomove(reinterpret_cast<char *>(gUserHeapOut + off), static_cast<int>(want), uio);
  IOLockUnlock(gMutex);
  return err;
}

int rkdmaIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gMutex || !data) return 22;

  if (cmd == FIREFLY_DMA_IOC_INFO) {
    IOLockLock(gMutex);
    (void)ensureHardwareInitializedLocked();
    refreshPvtmSummaryLocked(400u);
    auto *info = reinterpret_cast<FireflyDmaInfo *>(data);
    info->ready_mask     = (gDmac[0].ready ? 1u : 0u) | (gDmac[1].ready ? 2u : 0u);
    info->boot_pass_mask = (gDmac[0].bootPass ? 1u : 0u) | (gDmac[1].bootPass ? 2u : 0u);
    for (unsigned d = 0; d < 2u; ++d) {
      info->periph_id[d]  = gDmac[d].periphId;
      info->pcell_id[d]   = gDmac[d].pcellId;
      info->cr0[d]        = gDmac[d].cr0;
      info->crd[d]        = gDmac[d].crd;
      info->bus_bits[d]   = gDmac[d].busBits;
      info->fifo_depth[d] = gDmac[d].fifoDepth;
      info->num_chan[d]   = gDmac[d].numChan;
      info->num_peri[d]   = gDmac[d].numPeri;
      info->man_ns[d]     = gDmac[d].manNs;
    }
    info->hwlock_ready    = gHwlockReady;
    info->hwlock_pass     = gHwlockPass;
    info->pvtm_ready_mask = gPvtmReadyMask;
    for (unsigned i = 0; i < 5u; ++i) info->pvtm_khz[i] = gPvtmRing0Khz[i];
    info->dma_phys_base   = gDmaPhysBase;
    info->dma_phys_size   = kDmaPhysSize;
    info->total_xfers     = __atomic_load_n(&gTotalXfers, __ATOMIC_RELAXED);
    info->total_bytes     = __atomic_load_n(&gTotalBytes, __ATOMIC_RELAXED);
    info->last_1ch_mbs    = gLast1ChMbs;
    info->last_8ch_mbs    = gLast8ChMbs;
    info->last_16ch_mbs   = gLast16ChMbs;
    info->last_zero_mbs   = gLastZeroMbs;
    IOLockUnlock(gMutex);
    return 0;
  }

  if (cmd == FIREFLY_DMA_IOC_XFER) {
    IOLockLock(gMutex);
    if (!ensureHardwareInitializedLocked()) { IOLockUnlock(gMutex); return 6; }
    auto *req = reinterpret_cast<FireflyDmaXferReq *>(data);
    const uint32_t d = req->dmac_idx & 1u;
    const uint32_t c = req->chan_idx & 7u;
    const uint32_t gch = d * 8u + c;
    const DmacState &dm = gDmac[d];

    const uint32_t mcOff = allocMcSlotOffset(gch);
    volatile uint8_t *mc = gDmaVirt + mcOff;
    uint32_t ccr = 0u; bool hasCcr = false;
    uint32_t off = 0u;
    uint32_t outSpan = 0u;

    if (req->op == FIREFLY_DMA_OP_SG) {
      const uint32_t nseg = (req->num_segs > 8u) ? 8u : req->num_segs;
      if (nseg == 0u) { IOLockUnlock(gMutex); return 22; }
      if (gStagedInLen > 0u) wcCopyBytes(gDmaVirt + kOffUserSrc, gUserHeapIn, gStagedInLen);
      wcFill32(gDmaVirt + kOffUserDst, 0xdeadbeefu, kUserCap);
      uint32_t totalB = 0u;
      for (uint32_t s = 0; s < nseg; ++s) {
        const FireflyDmaSeg &sg = req->segs[s];
        if (sg.bytes == 0u || sg.src_off + sg.bytes > kUserCap || sg.dst_off + sg.bytes > kUserCap) {
          IOLockUnlock(gMutex); return 22;
        }
        off = emitSegmentMcode(dm, mc, off, &ccr, &hasCcr, FIREFLY_DMA_OP_MEMCPY,
                               gDmaPhysBase + kOffUserSrc + sg.src_off,
                               gDmaPhysBase + kOffUserDst + sg.dst_off, sg.bytes);
        if (sg.dst_off + sg.bytes > outSpan) outSpan = sg.dst_off + sg.bytes;
        totalB += sg.bytes;
      }
      req->bytes = totalB;
    } else {
      const uint32_t len = (req->bytes > 0u && req->bytes <= kUserCap) ? req->bytes : gStagedInLen;
      if (len == 0u || len > kUserCap) { IOLockUnlock(gMutex); return 22; }
      if (req->op == FIREFLY_DMA_OP_MEMCPY) {
        wcCopyBytes(gDmaVirt + kOffUserSrc, gUserHeapIn, len);
        wcFill32(gDmaVirt + kOffUserDst, 0u, (len + 15u) & ~15u);
      } else {
        wcFill32(gDmaVirt + kOffUserDst, 0xa5a55a5au, (len + 15u) & ~15u);
      }
      off = emitSegmentMcode(dm, mc, 0u, &ccr, &hasCcr, req->op,
                             gDmaPhysBase + kOffUserSrc, gDmaPhysBase + kOffUserDst, len);
      outSpan = len;
      req->bytes = len;
    }
    const uint32_t mcodeLen = finishMcode(mc, off);
    uint32_t fmask = 0u;
    const uint64_t t0 = nowUs();
    const bool ok = launchChannelGo(d, c, gDmaPhysBase + mcOff) && waitMaskComplete(1u << gch, 100000u, &fmask);
    const uint64_t dt = nowUs() - t0;
    req->elapsed_us  = (dt > 0ULL) ? static_cast<uint32_t>(dt) : 1u;
    req->mcode_bytes = mcodeLen;
    req->end_cpc     = rd32(dm.regs, kRegCpc + c * 8u);
    req->fault_fsc   = fmask ? gLastFaultFsc : 0u;
    req->fault_ftc   = fmask ? gLastFaultFtc : 0u;
    if (ok && outSpan > 0u) {
      wcCopyBytes(gUserHeapOut, gDmaVirt + kOffUserDst, outSpan);
      gStagedOutLen  = outSpan;
      req->crc32_out = calcCrc32(gUserHeapOut, outSpan);
      __atomic_fetch_add(&gTotalXfers, 1u, __ATOMIC_RELAXED);
      __atomic_fetch_add(&gTotalBytes, req->bytes, __ATOMIC_RELAXED);
    }
    IOLockUnlock(gMutex);
    return ok ? 0 : 5;
  }

  if (cmd == FIREFLY_DMA_IOC_BENCH) {
    IOLockLock(gMutex);
    if (!ensureHardwareInitializedLocked()) { IOLockUnlock(gMutex); return 6; }
    auto *req = reinterpret_cast<FireflyDmaBenchReq *>(data);
    uint32_t nch = req->num_channels;
    if (nch == 0u) nch = 1u;
    if (nch > 16u) nch = 16u;
    uint32_t bpc = req->bytes_per_chan;
    if (bpc < 256u) bpc = 32768u;
    if (bpc > kParChanCap) bpc = kParChanCap;
    bpc &= ~63u;
    uint32_t iters = req->iterations;
    if (iters == 0u) iters = 1u;
    if (iters > 2048u) iters = 2048u;
    const uint32_t op = (req->op == FIREFLY_DMA_OP_ZERO) ? FIREFLY_DMA_OP_ZERO : FIREFLY_DMA_OP_MEMCPY;

    uint32_t activeMask = 0u;
    uint32_t mcPhys[16] = {};
    for (uint32_t g = 0; g < nch; ++g) {
      activeMask |= (1u << g);
      const uint32_t srcOff = kOffParSrc + g * kParChanCap;
      const uint32_t dstOff = kOffParDst + g * kParChanCap;
      volatile uint32_t *sp = reinterpret_cast<volatile uint32_t *>(gDmaVirt + srcOff);
      volatile uint32_t *dp = reinterpret_cast<volatile uint32_t *>(gDmaVirt + dstOff);
      const uint32_t words = bpc / 4u;
      for (uint32_t w = 0; w < words; ++w) {
        sp[w] = 0xa55a0000u ^ (g << 20) ^ (w * 0x85ebca6bu);
        dp[w] = (op == FIREFLY_DMA_OP_ZERO) ? 0x5aa5f00du : 0u;
      }
      const uint32_t mcOff = allocMcSlotOffset(g);
      volatile uint8_t *mc = gDmaVirt + mcOff;
      uint32_t ccr = 0u; bool hasCcr = false;
      const uint32_t off = emitSegmentMcode(gDmac[g / 8u], mc, 0u, &ccr, &hasCcr, op,
                                            gDmaPhysBase + srcOff, gDmaPhysBase + dstOff, bpc);
      (void)finishMcode(mc, off);
      mcPhys[g] = gDmaPhysBase + mcOff;
    }
    dsb();

    uint32_t faultMask = 0u;
    const uint64_t t0 = nowUs();
    for (uint32_t it = 0; it < iters; ++it) {
      // Interleave dmac0 and dmac1 launches so both AXI masters fire in lockstep
      for (uint32_t c = 0; c < 8u; ++c) {
        if (c < nch && !launchChannelGo(0u, c, mcPhys[c])) { faultMask |= (1u << c); break; }
        if ((c + 8u) < nch && !launchChannelGo(1u, c, mcPhys[c + 8u])) { faultMask |= (1u << (c + 8u)); break; }
      }
      if (faultMask != 0u) break;
      if (!waitMaskComplete(activeMask, 200000u, &faultMask)) break;
    }
    const uint64_t dt = nowUs() - t0;
    const uint32_t wallUs = (dt > 0ULL) ? static_cast<uint32_t>(dt) : 1u;

    uint32_t mism = 0u;
    if (faultMask == 0u && req->verify != 0u) {
      const uint32_t words = bpc / 4u;
      for (uint32_t g = 0; g < nch; ++g) {
        volatile uint32_t *dp = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffParDst + g * kParChanCap);
        for (uint32_t w = 0; w < words; ++w) {
          const uint32_t exp = (op == FIREFLY_DMA_OP_ZERO) ? 0u : (0xa55a0000u ^ (g << 20) ^ (w * 0x85ebca6bu));
          if (dp[w] != exp) ++mism;
        }
      }
    }

    const uint64_t totB = static_cast<uint64_t>(nch) * static_cast<uint64_t>(bpc) * static_cast<uint64_t>(iters);
    const uint32_t mbs  = static_cast<uint32_t>((totB * 1000000ULL) / (static_cast<uint64_t>(wallUs) * 1048576ULL));
    req->num_channels   = nch;
    req->bytes_per_chan = bpc;
    req->elapsed_us     = wallUs;
    req->total_bytes    = totB;
    req->bandwidth_mbs  = mbs;
    req->mismatches     = mism;
    req->fault_mask     = faultMask;
    if (faultMask == 0u && mism == 0u) {
      __atomic_fetch_add(&gTotalXfers, nch * iters, __ATOMIC_RELAXED);
      __atomic_fetch_add(&gTotalBytes, totB, __ATOMIC_RELAXED);
      if (op == FIREFLY_DMA_OP_ZERO) gLastZeroMbs = mbs;
      else if (nch == 1u)  gLast1ChMbs  = mbs;
      else if (nch == 8u)  gLast8ChMbs  = mbs;
      else if (nch == 16u) gLast16ChMbs = mbs;
    }
    IOLockUnlock(gMutex);
    return 0;
  }

  if (cmd == FIREFLY_DMA_IOC_HWLOCK) {
    IOLockLock(gMutex);
    if (!ensureHardwareInitializedLocked()) { IOLockUnlock(gMutex); return 6; }
    auto *req = reinterpret_cast<FireflyDmaHwlockReq *>(data);
    const bool ok = runHwlockCheckLocked(req->iterations ? req->iterations : 4096u, req);
    IOLockUnlock(gMutex);
    return ok ? 0 : 5;
  }

  if (cmd == FIREFLY_DMA_IOC_PVTM) {
    IOLockLock(gMutex);
    (void)ensureHardwareInitializedLocked();
    auto *req = reinterpret_cast<FireflyDmaPvtmReq *>(data);
    uint32_t tus = req->time_us;
    if (tus < 100u || tus > 2000u) tus = 500u;
    req->time_us = tus;
    uint32_t mask = 0u;
    for (uint32_t i = 0; i < 5u; ++i) {
      const uint32_t nr = kPvtmSpecs[i].numRings;
      req->num_rings[i] = nr;
      for (uint32_t r = 0; r < 8u; ++r) req->ring_khz[i][r] = 0u;
      for (uint32_t r = 0; r < nr; ++r) {
        const uint32_t khz = samplePvtmRingKhz(i, r, tus);
        req->ring_khz[i][r] = khz;
        if (r == 0u && khz > 0u) {
          gPvtmRing0Khz[i] = khz;
          mask |= (1u << i);
        }
      }
    }
    gPvtmReadyMask = mask;
    req->ready_mask = mask;
    IOLockUnlock(gMutex);
    return 0;
  }

  return 25;
}

const struct cdevsw __attribute__((section("__DATA_CONST,__const"))) gRkdmaCdevsw = {
  rkdmaOpenClose, rkdmaOpenClose, rkdmaRead, rkdmaWrite,
  rkdmaIoctl, rkdmaStubStop, rkdmaStubReset, nullptr,
  rkdmaStubSelect, rkdmaStubMmap, rkdmaStubStrategy, nullptr, nullptr, 0
};

void dmaInitMain(void *, wait_result_t) {
  IOSleep(5000);
  gMutex       = IOLockAlloc();
  gUserHeapIn  = static_cast<uint8_t *>(IOMalloc(kUserCap));
  gUserHeapOut = static_cast<uint8_t *>(IOMalloc(kUserCap));
  gDmaVirt     = firefly_alloc_low4g_dma(kDmaPhysSize, 0x000000fffffff000ULL, &gDmaPhysBase);
  if (!gMutex || !gUserHeapIn || !gUserHeapOut || !gDmaVirt) {
    printf(kDmaStr1);
    thread_terminate(current_thread());
    return;
  }
  for (size_t z = 0; z < kUserCap / 8u; ++z) {
    reinterpret_cast<uint64_t *>(gUserHeapIn)[z]  = 0ULL;
    reinterpret_cast<uint64_t *>(gUserHeapOut)[z] = 0ULL;
  }
  firefly_dma_register_dev();
  printf(kDmaStr2, gDevMajor);
  thread_terminate(current_thread());
}

} // namespace

extern "C" void firefly_dma_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  int major = cdevsw_add(-28, &gRkdmaCdevsw);
  if (major < 0) major = cdevsw_add(-1, &gRkdmaCdevsw);
  if (major >= 0) {
    gDevMajor = major;
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDmaStr3);
  }
}

extern "C" void firefly_dma_start(void) {
  static bool started = false;
  if (started) return;
  unsigned disable = 0;
  if (PE_parse_boot_argn(kDmaStr4, &disable, sizeof(disable)) && disable == 1) return;
  started = true;
  thread_t t = nullptr;
  if (kernel_thread_start(dmaInitMain, nullptr, &t) == KERN_SUCCESS && t) {
    thread_set_thread_name(t, kDmaStr5);
    thread_deallocate(t);
  }
}

extern "C" unsigned long firefly_dma_format(char *buf, unsigned long cap) {
  if (!buf || cap < 64u) return 0u;
  const uint32_t rmask = (gDmac[0].ready ? 1u : 0u) | (gDmac[1].ready ? 2u : 0u);
  const uint32_t bmask = (gDmac[0].bootPass ? 1u : 0u) | (gDmac[1].bootPass ? 2u : 0u);
  int n = snprintf(
      buf, cap,
      kDmaStr6,
      rmask, gDmac[0].periphId, gDmac[1].periphId,
      gDmac[0].busBits, gDmac[1].busBits, gDmac[0].numChan + gDmac[1].numChan,
      bmask, gHwlockPass, gPvtmReadyMask,
      gPvtmRing0Khz[0], gPvtmRing0Khz[1], gPvtmRing0Khz[2], gPvtmRing0Khz[3], gPvtmRing0Khz[4],
      __atomic_load_n(&gTotalXfers, __ATOMIC_RELAXED),
      static_cast<unsigned long long>(__atomic_load_n(&gTotalBytes, __ATOMIC_RELAXED)),
      gLast1ChMbs, gLast8ChMbs, gLast16ChMbs, gLastZeroMbs);
  if (n < 0) return 0u;
  return static_cast<unsigned long>(n) < cap ? static_cast<unsigned long>(n) : (cap - 1u);
}

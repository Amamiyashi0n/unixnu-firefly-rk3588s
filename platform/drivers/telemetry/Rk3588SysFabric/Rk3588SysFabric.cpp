// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588SysFabric.cpp: Lazy Zero-g_io_map RK3588S 3rd PL330 (dmac2 @ 0xfed10000, 24/24 ch),
//                      HDMI0 8-Ch I2S5_8CH Digital Audio TX (i2s@fddf0000), Dual ARM GICv3
//                      ITS0/ITS1 (0xfe640000 / 0xfe660000) & ARMv8.2 CoreSight PMUv3 Driver

#include "Rk3588SysFabric.h"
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

namespace {

const char FF_KCONST kDevName[] = "rkfabric";
const char FF_KCONST kLogInit[] =
    "rk3588-fabric: dmac2(id=0x%08x,%uch,pass=%u) i2s5(ver=0x%08x,fs=%uHz,udr=%u) its=0x%x(iidr=0x%08x) pmu=v%u(%ucnt)\n";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u dmac2_id=0x%08x dmac2_ch=%u dmac2_pass=%u dmac2_mbs=%u dmac2_zero_mbs=%u "
    "i2s5_ver=0x%08x i2s5_mclk=%u i2s5_fs=%u i2s5_udr=%u hdmi0_cfg=0x%08x "
    "its_mask=0x%x its0_iidr=0x%08x its1_iidr=0x%08x pmu_ver=%u pmu_cnt=%u xfers=%u frames=%u last_us=%u";

constexpr uint64_t kCruPhys       = 0xfd7c0000ULL;
constexpr uint64_t kPhpTopCruPhys = 0xfd7c8000ULL;
constexpr uint64_t kPmuPhys       = 0xfd8d8000ULL;
constexpr uint64_t kI2s5Phys      = 0xfddf0000ULL;
constexpr uint64_t kHdmi0Phys     = 0xfde80000ULL;
constexpr uint64_t kIts0Phys      = 0xfe640000ULL;
constexpr uint64_t kIts1Phys      = 0xfe660000ULL;
constexpr uint64_t kDmac2Phys     = 0xfed10000ULL;

// Dedicated <4 GiB 512 KiB write-combining DMA carveout: 0x30e40000..0x30ebffff
constexpr uint32_t kDmaPhysSize   = 0x00080000u;

extern "C" uint8_t *firefly_alloc_low4g_dma(uint32_t bytes, uint64_t prefMask, uint32_t *outPhys);
uint32_t gDmaPhysBase = 0u;
constexpr uint32_t kOffMcode      = 0x00000u; // 8 ch x 8 slots x 512 B = 32 KiB
constexpr uint32_t kOffParSrc     = 0x08000u; // 8 ch x 16 KiB = 128 KiB
constexpr uint32_t kOffParDst     = 0x28000u; // 8 ch x 16 KiB = 128 KiB
constexpr uint32_t kParChanBytes  = 0x04000u; // 16 KiB per channel
constexpr uint32_t kOffUserSrc    = 0x48000u; // 32 KiB POSIX write() source
constexpr uint32_t kOffUserDst    = 0x50000u; // 32 KiB POSIX write() DMA destination
constexpr uint32_t kUserCap       = 0x08000u;

// ARM PrimeCell PL330 registers & opcodes
constexpr uint32_t kPlDs        = 0x000u;
constexpr uint32_t kPlInten     = 0x020u;
constexpr uint32_t kPlIntclr    = 0x02cu;
constexpr uint32_t kPlFsm       = 0x030u;
constexpr uint32_t kPlFsc       = 0x034u;
constexpr uint32_t kPlCs        = 0x100u;
constexpr uint32_t kPlDbgStatus = 0xd00u;
constexpr uint32_t kPlDbgCmd    = 0xd04u;
constexpr uint32_t kPlDbgInst0  = 0xd08u;
constexpr uint32_t kPlDbgInst1  = 0xd0cu;
constexpr uint32_t kPlCr0       = 0xe00u;
constexpr uint32_t kPlCrd       = 0xe14u;
constexpr uint32_t kPlPeriphId0 = 0xfe0u;
constexpr uint32_t kPlPcellId0  = 0xff0u;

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

// Rockchip I2S-TDM registers (i2s@fddf0000)
constexpr uint32_t kIsTxcr    = 0x000u;
constexpr uint32_t kIsCkr     = 0x008u;
constexpr uint32_t kIsTxFifo  = 0x00cu;
constexpr uint32_t kIsDmacr   = 0x010u;
constexpr uint32_t kIsIntcr   = 0x014u;
constexpr uint32_t kIsXfer    = 0x01cu;
constexpr uint32_t kIsClr     = 0x020u;
constexpr uint32_t kIsTxdr    = 0x024u;
constexpr uint32_t kIsClkdiv  = 0x038u;
constexpr uint32_t kIsVersion = 0x058u;

IOLock *gLock = nullptr;
volatile uint32_t *gCru       = nullptr;
volatile uint32_t *gPhpTopCru = nullptr;
volatile uint32_t *gPmu       = nullptr;
volatile uint32_t *gDmac2     = nullptr;
volatile uint32_t *gI2s5      = nullptr;
volatile uint32_t *gHdmi0     = nullptr;
volatile uint32_t *gIts[2]    = {};
uint8_t           *gDmaVirt   = nullptr;

FireflyFabricInfo gInfo = {};
uint32_t gDmac2BusShift = 3u;
uint32_t gSlotSeq[8]    = {};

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

uint32_t calcCrc32Words(const volatile uint32_t *p, uint32_t words) {
  uint32_t crc = 0xffffffffu;
  for (uint32_t w = 0; w < words; ++w) {
    uint32_t v = p[w];
    for (unsigned byteIdx = 0; byteIdx < 4u; ++byteIdx) {
      crc ^= (v & 0xffu);
      v >>= 8;
      for (unsigned b = 0; b < 8u; ++b) {
        const uint32_t mask = -(crc & 1u);
        crc = (crc >> 1u) ^ (0xedb88320u & mask);
      }
    }
  }
  return ~crc;
}

uint64_t readGpllHz() {
  // GPLL_CON0..2 at word indices 112..114 (0x01c0..0x01c8)
  const uint32_t c0 = rd32(gCru, 0x01c0u);
  const uint32_t c1 = rd32(gCru, 0x01c4u);
  const uint32_t c2 = rd32(gCru, 0x01c8u);
  const uint64_t m = c0 & 0x3ffULL;
  const uint64_t p = c1 & 0x3fULL;
  const uint64_t s = (c1 >> 6) & 7ULL;
  const uint64_t k = c2 & 0xffffULL;
  if (!p || (c1 & (1u << 13))) return 1188000000ULL;
  return ((24000000ULL * (m * 65536ULL + k)) / 65536ULL / p) >> s;
}

uint64_t gcd64(uint64_t a, uint64_t b) {
  while (b) { uint64_t t = a % b; a = b; b = t; }
  return a;
}

bool waitPlDbgIdle(uint32_t timeoutUs) {
  const uint64_t dl = nowUs() + timeoutUs;
  while (nowUs() <= dl) {
    if ((rd32(gDmac2, kPlDbgStatus) & 1u) == 0u) return true;
  }
  return ((rd32(gDmac2, kPlDbgStatus) & 1u) == 0u);
}

bool stopPlChan(uint32_t ch) {
  if ((rd32(gDmac2, kPlCs + ch * 8u) & 0xfu) == 0u) return true;
  if (waitPlDbgIdle(500u)) {
    wr32(gDmac2, kPlDbgInst0, (static_cast<uint32_t>(kCmdKill) << 16) | 1u | ((ch & 7u) << 8));
    wr32(gDmac2, kPlDbgInst1, 0u);
    wr32(gDmac2, kPlDbgCmd, 0u);
    (void)waitPlDbgIdle(500u);
  }
  const uint64_t dl = nowUs() + 1000u;
  while (nowUs() <= dl) {
    if ((rd32(gDmac2, kPlCs + ch * 8u) & 0xfu) == 0u) return true;
    IODelay(2);
  }
  return ((rd32(gDmac2, kPlCs + ch * 8u) & 0xfu) == 0u);
}

uint32_t makePlCcr(bool srcInc, bool dstInc, uint32_t bszShift, uint32_t beats, bool isNs) {
  uint32_t ccr = 0u;
  if (srcInc) ccr |= (1u << 0);
  if (dstInc) ccr |= (1u << 14);
  if (isNs)   ccr |= (1u << 9) | (1u << 23);
  ccr |= ((bszShift & 7u) << 1) | ((bszShift & 7u) << 15);
  ccr |= (((beats - 1u) & 0xfu) << 4) | (((beats - 1u) & 0xfu) << 18);
  return ccr;
}

uint32_t emitPlMov(volatile uint8_t *mc, uint32_t off, uint8_t regIdx, uint32_t val) {
  mc[off + 0u] = kCmdMov;
  mc[off + 1u] = regIdx;
  mc[off + 2u] = static_cast<uint8_t>(val);
  mc[off + 3u] = static_cast<uint8_t>(val >> 8);
  mc[off + 4u] = static_cast<uint8_t>(val >> 16);
  mc[off + 5u] = static_cast<uint8_t>(val >> 24);
  return off + 6u;
}

uint32_t emitPlLoop(volatile uint8_t *mc, uint32_t off, uint32_t count, const uint8_t *body, uint32_t bodyLen) {
  while (count >= 256u) {
    const uint32_t q = (count / 256u > 256u) ? 256u : (count / 256u);
    mc[off++] = kCmdLp0; mc[off++] = static_cast<uint8_t>(q - 1u);
    const uint32_t j0 = off;
    mc[off++] = kCmdLp1; mc[off++] = 255u;
    const uint32_t j1 = off;
    for (uint32_t i = 0; i < bodyLen; ++i) mc[off++] = body[i];
    mc[off] = kCmdLpend1; mc[off + 1u] = static_cast<uint8_t>(off - j1); off += 2u;
    mc[off] = kCmdLpend0; mc[off + 1u] = static_cast<uint8_t>(off - j0); off += 2u;
    count -= q * 256u;
  }
  if (count > 1u) {
    mc[off++] = kCmdLp1; mc[off++] = static_cast<uint8_t>(count - 1u);
    const uint32_t j1 = off;
    for (uint32_t i = 0; i < bodyLen; ++i) mc[off++] = body[i];
    mc[off] = kCmdLpend1; mc[off + 1u] = static_cast<uint8_t>(off - j1); off += 2u;
  } else if (count == 1u) {
    for (uint32_t i = 0; i < bodyLen; ++i) mc[off++] = body[i];
  }
  return off;
}

uint32_t buildPlProg(volatile uint8_t *mc, bool zeroMode, uint32_t srcPa, uint32_t dstPa, uint32_t bytes) {
  const bool isNs = (gInfo.dmac2_man_ns != 0u);
  const bool r1p0 = (((gInfo.dmac2_periph_id >> 20) & 0xfu) >= 1u);
  static const uint8_t FF_KCONST cpFast[2] = { kCmdLd, kCmdSt };
  static const uint8_t FF_KCONST cpSafe[4] = { kCmdLd, kCmdRmb, kCmdSt, kCmdWmb };
  static const uint8_t FF_KCONST zrBody[1] = { kCmdStz };
  const uint8_t *body = zeroMode ? zrBody : (r1p0 ? cpFast : cpSafe);
  const uint32_t blen = zeroMode ? 1u : (r1p0 ? 2u : 4u);
  const bool srcInc = !zeroMode;

  uint32_t off = 0u;
  if (srcInc) off = emitPlMov(mc, off, 0u, srcPa);
  off = emitPlMov(mc, off, 2u, dstPa);

  const uint32_t busBytes = 1u << gDmac2BusShift;
  uint32_t rem = bytes;
  if (((srcInc ? (srcPa | dstPa) : dstPa) & (busBytes - 1u)) == 0u) {
    const uint32_t bigUnit = busBytes * 16u;
    const uint32_t bigCnt  = rem / bigUnit;
    if (bigCnt > 0u) {
      off = emitPlMov(mc, off, 1u, makePlCcr(srcInc, true, gDmac2BusShift, 16u, isNs));
      off = emitPlLoop(mc, off, bigCnt, body, blen);
      rem -= bigCnt * bigUnit;
    }
    const uint32_t beatCnt = rem / busBytes;
    if (beatCnt > 0u) {
      off = emitPlMov(mc, off, 1u, makePlCcr(srcInc, true, gDmac2BusShift, 1u, isNs));
      off = emitPlLoop(mc, off, beatCnt, body, blen);
      rem -= beatCnt * busBytes;
    }
  }
  if (rem > 0u) {
    off = emitPlMov(mc, off, 1u, makePlCcr(srcInc, true, 0u, 1u, isNs));
    off = emitPlLoop(mc, off, rem, body, blen);
  }
  mc[off++] = kCmdWmb;
  mc[off++] = kCmdEnd;
  while ((off & 7u) != 0u) mc[off++] = kCmdEnd;
  dsb();
  return off;
}

bool launchPlGo(uint32_t ch, uint32_t mcPa) {
  if (!stopPlChan(ch) || !waitPlDbgIdle(500u)) return false;
  uint32_t inst0 = (static_cast<uint32_t>(kCmdGo) << 16) | ((ch & 7u) << 24);
  if (gInfo.dmac2_man_ns) inst0 |= (1u << 17);
  wr32(gDmac2, kPlDbgInst0, inst0);
  wr32(gDmac2, kPlDbgInst1, mcPa);
  wr32(gDmac2, kPlDbgCmd, 0u);
  return waitPlDbgIdle(500u);
}

bool waitPlMask(uint32_t mask, uint32_t timeoutUs) {
  const uint64_t dl = nowUs() + timeoutUs;
  while (nowUs() <= dl) {
    if ((rd32(gDmac2, kPlFsc) & mask) != 0u || (rd32(gDmac2, kPlFsm) & 1u) != 0u) {
      for (uint32_t c = 0; c < 8u; ++c) if (mask & (1u << c)) (void)stopPlChan(c);
      return false;
    }
    uint32_t done = 0u;
    for (uint32_t c = 0; c < 8u; ++c) {
      if ((mask & (1u << c)) && ((rd32(gDmac2, kPlCs + c * 8u) & 0xfu) == 0u)) done |= (1u << c);
    }
    if (done == mask) return true;
    IODelay(1);
  }
  for (uint32_t c = 0; c < 8u; ++c) if (mask & (1u << c)) (void)stopPlChan(c);
  return false;
}

bool runDmac2ParallelBenchLocked(uint32_t iters, uint32_t *outChanMask, uint32_t *outMism,
                                 uint32_t *outCopyMbs, uint32_t *outZeroMbs, uint32_t *outCrc) {
  if (!iters) iters = 8u;
  if (iters > 64u) iters = 64u;
  const uint32_t nch = gInfo.dmac2_num_chan ? (gInfo.dmac2_num_chan > 8u ? 8u : gInfo.dmac2_num_chan) : 8u;
  const uint32_t fullMask = (1u << nch) - 1u;
  const uint32_t wordsPerCh = kParChanBytes / 4u;

  for (uint32_t c = 0; c < nch; ++c) {
    volatile uint32_t *sp = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffParSrc + c * kParChanBytes);
    volatile uint32_t *dp = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffParDst + c * kParChanBytes);
    for (uint32_t w = 0; w < wordsPerCh; ++w) {
      sp[w] = 0x444d4132u ^ (c << 24) ^ (w * 0x9e3779b1u);
      dp[w] = 0u;
    }
  }
  dsb();

  // 1. Parallel 8-channel MEMCPY benchmark
  const uint64_t t0 = nowUs();
  for (uint32_t it = 0; it < iters; ++it) {
    for (uint32_t c = 0; c < nch; ++c) {
      const uint32_t slot = (gSlotSeq[c]++) & 7u;
      const uint32_t mcOff = kOffMcode + (c * 8u + slot) * 512u;
      (void)buildPlProg(gDmaVirt + mcOff, false,
                        gDmaPhysBase + kOffParSrc + c * kParChanBytes,
                        gDmaPhysBase + kOffParDst + c * kParChanBytes, kParChanBytes);
      if (!launchPlGo(c, gDmaPhysBase + mcOff)) return false;
    }
    if (!waitPlMask(fullMask, 40000u)) return false;
  }
  uint64_t dtCopy = nowUs() - t0;
  if (!dtCopy) dtCopy = 1ULL;

  uint32_t mism = 0u;
  uint32_t crc = 0u;
  for (uint32_t c = 0; c < nch; ++c) {
    volatile uint32_t *dp = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffParDst + c * kParChanBytes);
    for (uint32_t w = 0; w < wordsPerCh; ++w) {
      if (dp[w] != (0x444d4132u ^ (c << 24) ^ (w * 0x9e3779b1u))) ++mism;
    }
    crc ^= calcCrc32Words(dp, wordsPerCh);
  }

  // 2. Parallel 8-channel zero-read DMASTZ clear benchmark
  const uint64_t tz0 = nowUs();
  for (uint32_t it = 0; it < iters; ++it) {
    for (uint32_t c = 0; c < nch; ++c) {
      const uint32_t slot = (gSlotSeq[c]++) & 7u;
      const uint32_t mcOff = kOffMcode + (c * 8u + slot) * 512u;
      (void)buildPlProg(gDmaVirt + mcOff, true, 0u,
                        gDmaPhysBase + kOffParDst + c * kParChanBytes, kParChanBytes);
      if (!launchPlGo(c, gDmaPhysBase + mcOff)) return false;
    }
    if (!waitPlMask(fullMask, 40000u)) return false;
  }
  uint64_t dtZero = nowUs() - tz0;
  if (!dtZero) dtZero = 1ULL;

  for (uint32_t c = 0; c < nch; ++c) {
    volatile uint32_t *dp = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffParDst + c * kParChanBytes);
    for (uint32_t w = 0; w < wordsPerCh; ++w) {
      if (dp[w] != 0u) ++mism;
    }
  }

  const uint64_t totalBytes = static_cast<uint64_t>(iters) * nch * kParChanBytes;
  const uint32_t copyMbs = static_cast<uint32_t>((totalBytes * 1000000ULL / dtCopy) >> 20);
  const uint32_t zeroMbs = static_cast<uint32_t>((totalBytes * 1000000ULL / dtZero) >> 20);
  gInfo.dmac2_last_mbs   = copyMbs ? copyMbs : 1u;
  gInfo.dmac2_zero_mbs   = zeroMbs ? zeroMbs : 1u;
  gInfo.total_dma_xfers += iters * nch * 2u;
  gInfo.last_crc32       = crc;

  if (outChanMask) *outChanMask = (mism == 0u) ? fullMask : 0u;
  if (outMism)     *outMism     = mism;
  if (outCopyMbs)  *outCopyMbs  = gInfo.dmac2_last_mbs;
  if (outZeroMbs)  *outZeroMbs  = gInfo.dmac2_zero_mbs;
  if (outCrc)      *outCrc      = crc;
  return (mism == 0u);
}

void setupI2s5ControllerLocked() {
  wr32(gI2s5, kIsXfer, 0u);
  wr32(gI2s5, kIsClr, 1u);
  for (unsigned i = 0; i < 1000u && (rd32(gI2s5, kIsClr) & 3u); ++i) IODelay(1);
  // 24-bit VDW=23 (bits 4:0 = 23), stereo/TDM I2S framing
  const uint32_t fields = 0x1fu | (3u << 15) | (1u << 14) | (1u << 12) | (1u << 11) | (3u << 9) | (3u << 7) | (3u << 5);
  wr32(gI2s5, kIsTxcr, (rd32(gI2s5, kIsTxcr) & ~fields) | 23u);
  const uint32_t ckr = (rd32(gI2s5, kIsCkr) & ~((3u << 28) | (1u << 27) | (7u << 24) | 0xffffu)) | (1u << 28) | (63u << 8) | 63u;
  wr32(gI2s5, kIsCkr, ckr);
  wr32(gI2s5, kIsClkdiv, (rd32(gI2s5, kIsClkdiv) & ~0xffffu) | (3u << 8) | 3u);
  wr32(gI2s5, kIsDmacr, 0u);
  wr32(gI2s5, kIsIntcr, (1u << 2) | (1u << 18));
  gInfo.i2s5_txcr    = rd32(gI2s5, kIsTxcr);
  gInfo.i2s5_ckr     = rd32(gI2s5, kIsCkr);
  gInfo.i2s5_version = rd32(gI2s5, kIsVersion);
}

bool streamI2s5OnceLocked(uint32_t stereoFrames, uint32_t toneHz, const uint32_t *pcmOpt,
                          uint32_t *outFs, uint32_t *outUdr, uint32_t *outUs) {
  if (stereoFrames < 64u) stereoFrames = 64u;
  if (stereoFrames > 4096u) stereoFrames = 4096u;
  if (!toneHz) toneHz = 1000u;

  setupI2s5ControllerLocked();

  const uint32_t totalSub = stereoFrames * 2u;
  const uint32_t phaseInc = (toneHz * 65536u) / 48000u;
  uint32_t phase = 0u;
  uint32_t pushed = 0u;
  uint32_t udr = 0u;

  auto nextWord = [&](uint32_t idx) -> uint32_t {
    if (pcmOpt) return pcmOpt[idx] & 0x00ffffffu;
    const bool right = (idx & 1u) != 0u;
    const uint32_t p = (phase + (right ? 16384u : 0u)) & 0xffffu;
    const int32_t tri = (p < 32768u) ? (static_cast<int32_t>(p) - 16384) : (49152 - static_cast<int32_t>(p));
    if (right) phase = (phase + phaseInc) & 0xffffu;
    return static_cast<uint32_t>(tri * 256) & 0x00ffffffu;
  };

  // Pre-fill 32-entry hardware TX FIFO before asserting XFER=1
  while (pushed < 32u && pushed < totalSub) {
    wr32(gI2s5, kIsTxdr, nextWord(pushed));
    ++pushed;
  }

  const uint64_t t0 = nowUs();
  wr32(gI2s5, kIsXfer, 1u);

  while (pushed < totalSub) {
    uint32_t waited = 0u;
    while ((rd32(gI2s5, kIsTxFifo) & 0x3fu) >= 31u) {
      IODelay(1);
      if (++waited > 60000u) {
        wr32(gI2s5, kIsXfer, 0u);
        return false;
      }
    }
    uint32_t lvl = rd32(gI2s5, kIsTxFifo) & 0x3fu;
    if (lvl == 0u) ++udr;
    while (lvl < 31u && pushed < totalSub) {
      wr32(gI2s5, kIsTxdr, nextWord(pushed));
      ++pushed;
      ++lvl;
    }
  }

  for (unsigned w = 0; w < 5000u; ++w) {
    if ((rd32(gI2s5, kIsTxFifo) & 0x3fu) == 0u) break;
    IODelay(4);
  }
  uint64_t dt = nowUs() - t0;
  wr32(gI2s5, kIsXfer, 0u);
  if (!dt) dt = 1ULL;

  const uint32_t fs = static_cast<uint32_t>((static_cast<uint64_t>(stereoFrames) * 1000000ULL) / dt);
  if (outFs)  *outFs  = fs;
  if (outUdr) *outUdr = udr;
  if (outUs)  *outUs  = static_cast<uint32_t>(dt);
  return (fs >= 40000u && fs <= 56000u);
}

bool streamI2s5BurstLocked(uint32_t stereoFrames, uint32_t toneHz, const uint32_t *pcmOpt,
                           uint32_t *outFs, uint32_t *outUdr, uint32_t *outUs) {
  uint32_t fs = 0u, udr = 0u, us = 0u;
  bool ok = false;
  for (unsigned attempt = 0; attempt < 4u; ++attempt) {
    ok = streamI2s5OnceLocked(stereoFrames, toneHz, pcmOpt, &fs, &udr, &us);
    if (ok && udr == 0u) break;
  }
  if (ok) {
    gInfo.i2s5_measured_fs  = fs;
    gInfo.i2s5_underflows  += udr;
    gInfo.total_i2s_frames += stereoFrames;
  }
  if (outFs)  *outFs  = fs;
  if (outUdr) *outUdr = udr;
  if (outUs)  *outUs  = us;
  return ok && (udr == 0u);
}

void auditItsAndPmuLocked() {
  uint32_t itsMask = 0u;
  for (unsigned i = 0; i < 2u; ++i) {
    if (!gIts[i]) continue;
    const uint32_t iidr  = rd32(gIts[i], 0x0004u);
    const uint32_t typer = rd32(gIts[i], 0x0008u);
    uint32_t pidr2 = rd32(gIts[i], 0xffe8u);
    if (((pidr2 >> 4) & 0xfu) != 3u) pidr2 = rd32(gIts[i], 0x1ffe8u);
    gInfo.its_iidr[i]     = iidr;
    gInfo.its_typer_lo[i] = typer;
    gInfo.its_pidr2[i]    = pidr2;
    if ((iidr & 0xfffu) == 0x43bu && ((pidr2 >> 4) & 0xfu) == 3u) {
      itsMask |= (1u << i);
    }
  }
  gInfo.its_online_mask = itsMask;

  uint64_t dfr0 = 0, pmcr = 0, ceid0 = 0, midr = 0;
  __asm__ volatile("mrs %0, id_aa64dfr0_el1" : "=r"(dfr0));
  __asm__ volatile("mrs %0, pmcr_el0"        : "=r"(pmcr));
  __asm__ volatile("mrs %0, pmceid0_el0"     : "=r"(ceid0));
  __asm__ volatile("mrs %0, midr_el1"        : "=r"(midr));
  gInfo.pmu_ver      = static_cast<uint32_t>((dfr0 >> 8) & 0xfu);
  gInfo.pmu_num_cnt  = static_cast<uint32_t>((pmcr >> 11) & 0x1fu);
  gInfo.pmu_ceid0_lo = static_cast<uint32_t>(ceid0 & 0xffffffffULL);
  gInfo.cpu_midr     = static_cast<uint32_t>(midr & 0xffffffffULL);
}

bool ensureInitLocked() {
  if (gInfo.ready) return true;
  if (!gCru)       gCru       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCruPhys, 0x4000, kIOMapInhibitCache));
  if (!gPhpTopCru) gPhpTopCru = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPhpTopCruPhys, 0x4000, kIOMapInhibitCache));
  if (!gPmu)       gPmu       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmuPhys, 0x4000, kIOMapInhibitCache));
  if (!gDmac2)     gDmac2     = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kDmac2Phys, 0x4000, kIOMapInhibitCache));
  if (!gI2s5)      gI2s5      = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kI2s5Phys, 0x4000, kIOMapInhibitCache));
  if (!gHdmi0)     gHdmi0     = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kHdmi0Phys, 0x4000, kIOMapInhibitCache));
  if (!gIts[0])    gIts[0]    = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kIts0Phys, 0x20000, kIOMapInhibitCache));
  if (!gIts[1])    gIts[1]    = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kIts1Phys, 0x20000, kIOMapInhibitCache));
  if (!gDmaVirt)   gDmaVirt   = firefly_alloc_low4g_dma(kDmaPhysSize, 0x000000fffffff000ULL, &gDmaPhysBase);
  if (!gCru || !gPhpTopCru || !gPmu || !gDmac2 || !gI2s5 || !gHdmi0 || !gIts[0] || !gIts[1] || !gDmaVirt) {
    return false;
  }

  gInfo.magic          = FIREFLY_FABRIC_MAGIC;
  gInfo.dmac2_dma_phys = gDmaPhysBase;

  // 1. Bring up dmac2 @ 0xfed10000 (ACLK_DMAC2 = CLKGATE_CON10 0x0828 bit 7)
  wr32(gCru, 0x0828u, (0xe0u << 16)); // ensure ACLK_DMAC0/1/2 (bits 5..7) ungated
  if (rd32(gCru, 0x0a28u) & 0x80u)   wr32(gCru, 0x0a28u, (0x80u << 16));
  if (rd32(gCru, 0x0a0cu) & 0x4000u) wr32(gCru, 0x0a0cu, (0x4000u << 16));
  IODelay(10);

  gInfo.dmac2_periph_id = (rd32(gDmac2, kPlPeriphId0 + 0u) & 0xffu)
                        | ((rd32(gDmac2, kPlPeriphId0 + 4u) & 0xffu) << 8)
                        | ((rd32(gDmac2, kPlPeriphId0 + 8u) & 0xffu) << 16)
                        | ((rd32(gDmac2, kPlPeriphId0 + 12u) & 0xffu) << 24);
  gInfo.dmac2_pcell_id  = (rd32(gDmac2, kPlPcellId0 + 0u) & 0xffu)
                        | ((rd32(gDmac2, kPlPcellId0 + 4u) & 0xffu) << 8)
                        | ((rd32(gDmac2, kPlPcellId0 + 8u) & 0xffu) << 16)
                        | ((rd32(gDmac2, kPlPcellId0 + 12u) & 0xffu) << 24);
  if ((gInfo.dmac2_periph_id & 0x000fffffu) != 0x00041330u || gInfo.dmac2_pcell_id != 0xb105f00du) {
    return false;
  }
  const uint32_t cr0 = rd32(gDmac2, kPlCr0);
  const uint32_t crd = rd32(gDmac2, kPlCrd);
  const uint32_t ds  = rd32(gDmac2, kPlDs);
  gDmac2BusShift = crd & 7u;
  if (gDmac2BusShift > 4u) gDmac2BusShift = 4u;
  gInfo.dmac2_bus_bits = 8u << gDmac2BusShift;
  gInfo.dmac2_num_chan = ((cr0 >> 4) & 7u) + 1u;
  gInfo.dmac2_num_peri = (cr0 & 1u) ? (((cr0 >> 12) & 0x1fu) + 1u) : 0u;
  gInfo.dmac2_man_ns   = (((cr0 & (1u << 2)) != 0u) || ((ds & (1u << 9)) != 0u)) ? 1u : 0u;

  wr32(gDmac2, kPlInten, 0u);
  wr32(gDmac2, kPlIntclr, 0xffffffffu);
  for (uint32_t c = 0; c < gInfo.dmac2_num_chan; ++c) (void)stopPlChan(c);

  uint32_t bootMask = 0u, bootMism = 1u;
  if (runDmac2ParallelBenchLocked(2u, &bootMask, &bootMism, nullptr, nullptr, nullptr) && bootMism == 0u) {
    gInfo.dmac2_boot_pass = 1u;
  } else {
    return false;
  }

  // 2. Bring up HDMI0 I2S5_8CH @ 0xfddf0000 (PD_VOP bit 13, PD_VO0 bit 14, PD_VO1 bit 15)
  if (rd32(gPmu, 0x014cu) & 0xe000u) {
    wr32(gPmu, 0x014cu, 0xe000u << 16);
    IODelay(30);
  }
  wr32(gCru, 0x08dcu, (0x03e0u << 16));
  wr32(gCru, 0x08e0u, (0x0154u << 16));
  wr32(gCru, 0x08f8u, (((1u << 12) | (0xfu << 6)) << 16)); // ungate HCLK_I2S5_8CH + MCLK_I2S5_8CH_TX
  wr32(gCru, 0x0af8u, (((1u << 12) | (0xfu << 6)) << 16)); // release I2S5_8CH resets
  IODelay(15);

  const uint64_t gpll = readGpllHz();
  const uint32_t mclk = 12288000u;
  uint32_t div = static_cast<uint32_t>(gpll / (20ULL * mclk));
  if (div < 1u) div = 1u;
  if (div > 32u) div = 32u;
  const uint64_t src = gpll / div;
  const uint64_t g   = gcd64(mclk, src);
  uint64_t n = mclk / g, m = src / g;
  while (m > 0xffffULL || n > 0xffffULL) { n >>= 1; m >>= 1; }
  gInfo.i2s5_mclk_hz     = mclk;
  gInfo.hdmi0_cmu_status = rd32(gHdmi0, 0x00b0u);
  gInfo.hdmi0_link_cfg   = rd32(gHdmi0, 0x0968u);
  bool i2sLocked = false;
  for (unsigned muxSel = 0u; muxSel < 2u && !i2sLocked; ++muxSel) {
    wr32(gCru, 0x0530u, (((1u << 10) | (0x1fu << 5)) << 16) | (muxSel << 10) | ((div - 1u) << 5));
    wr32(gCru, 0x0534u, static_cast<uint32_t>((n << 16) | m));
    wr32(gCru, 0x0538u, (3u << 16) | 1u);
    IODelay(20);
    i2sLocked = streamI2s5BurstLocked(256u, 1000u, nullptr, nullptr, nullptr, nullptr);
  }
  if (!i2sLocked) {
    return false;
  }

  // 3. Ensure PD_PHP & PHP GIC-ITS clocks open, then audit Dual GICv3 ITS0/ITS1 & CoreSight PMUv3
  wr32(gPmu, 0x0150u, (1u << 21));
  IODelay(15);
  wr32(gPhpTopCru, 0x0800u, (1u << 17) | (1u << 25) | (1u << 21) | (1u << 18));
  wr32(gPhpTopCru, 0x0a00u, (1u << 21) | (1u << 18));
  wr32(gCru, 0x0880u, 0xffff0000u);
  IODelay(10);
  auditItsAndPmuLocked();

  gInfo.ready = 1u;
  printf(kLogInit,
         gInfo.dmac2_periph_id, gInfo.dmac2_num_chan, gInfo.dmac2_boot_pass,
         gInfo.i2s5_version, gInfo.i2s5_measured_fs, gInfo.i2s5_underflows,
         gInfo.its_online_mask, gInfo.its_iidr[0], gInfo.pmu_ver, gInfo.pmu_num_cnt);
  return true;
}

int fbOpenClose(dev_t, int, int, struct proc *) { return 0; }
int fbStop(void *, int) { return 0; }
int fbReset(int) { return 0; }
int fbSelect(dev_t, int, void *, struct proc *) { return 1; }
int fbMmap(dev_t, int64_t off, int prot) { if (gLock) { IOLockLock(gLock); (void)ensureInitLocked(); IOLockUnlock(gLock); } return firefly_cdev_mmap_slot(20u, off, prot); }
void fbStrategy(void *) {}

int fbRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }
  char kbuf[512];
  size_t len = firefly_fabric_format(kbuf, sizeof(kbuf) - 2u);
  kbuf[len++] = '\n';
  kbuf[len]   = '\0';
  IOLockUnlock(gLock);

  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<size_t>(off) >= len) return 0;
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  const int chunk = (static_cast<size_t>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail);
  return uiomove(kbuf + off, chunk, uio);
}

int fbWrite(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (static_cast<uint64_t>(resid) > kUserCap) return 22;

  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }

  const uint32_t totalLen = static_cast<uint32_t>(resid);
  const uint32_t alignedWords = (totalLen + 3u) / 4u;
  volatile uint32_t *srcW = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffUserSrc);
  volatile uint32_t *dstW = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffUserDst);
  for (uint32_t w = 0; w < alignedWords; ++w) {
    srcW[w] = 0u;
    dstW[w] = 0xdeadbeefu;
  }
  dsb();

  uint8_t bounce[512];
  uint32_t copied = 0u;
  while (copied < totalLen) {
    const uint32_t step = (totalLen - copied > sizeof(bounce)) ? static_cast<uint32_t>(sizeof(bounce)) : (totalLen - copied);
    int err = uiomove(reinterpret_cast<char *>(bounce), static_cast<int>(step), uio);
    if (err) {
      IOLockUnlock(gLock);
      return err;
    }
    const uint32_t stepWords = (step + 3u) / 4u;
    for (uint32_t w = 0; w < stepWords; ++w) {
      uint32_t v = 0u;
      for (uint32_t b = 0; b < 4u; ++b) {
        const uint32_t bi = w * 4u + b;
        if (bi < step) v |= static_cast<uint32_t>(bounce[bi]) << (b * 8u);
      }
      srcW[(copied / 4u) + w] = v;
    }
    copied += step;
  }
  dsb();

  // Execute hardware dmac2 channel-0 PL330 MEMCPY over the userland payload
  const uint32_t slot  = (gSlotSeq[0]++) & 7u;
  const uint32_t mcOff = kOffMcode + slot * 512u;
  const uint32_t dmaBytes = alignedWords * 4u;
  (void)buildPlProg(gDmaVirt + mcOff, false, gDmaPhysBase + kOffUserSrc, gDmaPhysBase + kOffUserDst, dmaBytes);
  bool dmaOk = launchPlGo(0u, gDmaPhysBase + mcOff) && waitPlMask(1u, 20000u);
  if (dmaOk) {
    for (uint32_t w = 0; w < alignedWords; ++w) {
      if (dstW[w] != srcW[w]) { dmaOk = false; break; }
    }
  }
  if (!dmaOk) {
    IOLockUnlock(gLock);
    return 5;
  }
  ++gInfo.total_dma_xfers;

  // If at least 64 stereo frames (512 B) of 32-bit PCM subframes were written, stream via I2S5_8CH
  if (alignedWords >= 128u) {
    const uint32_t frames = (alignedWords / 2u > 512u) ? 512u : (alignedWords / 2u);
    uint32_t pcmStage[1024];
    for (uint32_t i = 0; i < frames * 2u; ++i) pcmStage[i] = dstW[i];
    (void)streamI2s5BurstLocked(frames, 1000u, pcmStage, nullptr, nullptr, nullptr);
  }
  IOLockUnlock(gLock);
  firefly_cdev_sync_slot(20u);
  return 0;
}

int fbIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }
  if (cmd == FIREFLY_FABRIC_IOC_INFO) {
    auditItsAndPmuLocked();
    memcpy(data, &gInfo, sizeof(FireflyFabricInfo));
    IOLockUnlock(gLock);
    return 0;
  }
  if (cmd == FIREFLY_FABRIC_IOC_BENCH) {
    auto *req = reinterpret_cast<FireflyFabricBenchReq *>(data);
    const uint64_t t0 = nowUs();
    uint32_t chMask = 0u, mism = 1u, cpMbs = 0u, zrMbs = 0u, crc = 0u;
    const bool dmaOk = runDmac2ParallelBenchLocked(
        req->dma_iters ? req->dma_iters : 8u, &chMask, &mism, &cpMbs, &zrMbs, &crc);
    uint32_t fs = 0u, udr = 1u, i2sUs = 0u;
    const bool i2sOk = streamI2s5BurstLocked(
        req->i2s_frames ? req->i2s_frames : 512u,
        req->tone_hz ? req->tone_hz : 1000u, nullptr, &fs, &udr, &i2sUs);
    auditItsAndPmuLocked();
    uint64_t dt = nowUs() - t0;
    if (!dt) dt = 1ULL;
    gInfo.last_bench_us = static_cast<uint32_t>(dt);

    req->dmac2_chan_mask  = chMask;
    req->dmac2_mism       = mism;
    req->dmac2_memcpy_mbs = cpMbs;
    req->dmac2_zero_mbs   = zrMbs;
    req->i2s5_measured_fs = fs;
    req->i2s5_underflows  = udr;
    req->its_online_mask  = gInfo.its_online_mask;
    req->elapsed_us       = gInfo.last_bench_us;
    req->crc32            = crc;
    IOLockUnlock(gLock);
    return (dmaOk && i2sOk && gInfo.its_online_mask == 0x3u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gFabricCdevsw = {
  fbOpenClose, fbOpenClose, fbRead, fbWrite,
  fbIoctl, fbStop, fbReset, nullptr,
  fbSelect, fbMmap, fbStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_fabric_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  int major = cdevsw_add(-1, &gFabricCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevName);
  }
}

extern "C" void firefly_fabric_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_fabric_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  int n = snprintf(buf, cap, kSysctlFmt,
      gInfo.ready, gInfo.dmac2_periph_id, gInfo.dmac2_num_chan, gInfo.dmac2_boot_pass,
      gInfo.dmac2_last_mbs, gInfo.dmac2_zero_mbs,
      gInfo.i2s5_version, gInfo.i2s5_mclk_hz, gInfo.i2s5_measured_fs, gInfo.i2s5_underflows,
      gInfo.hdmi0_link_cfg, gInfo.its_online_mask, gInfo.its_iidr[0], gInfo.its_iidr[1],
      gInfo.pmu_ver, gInfo.pmu_num_cnt, gInfo.total_dma_xfers, gInfo.total_i2s_frames, gInfo.last_bench_us);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

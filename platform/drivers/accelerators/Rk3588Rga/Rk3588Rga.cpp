// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// Rk3588Rga: Native macOS Sequoia 15.8.3 Dual-Core RK3588S RGA3 2D Raster/Blit/CSC Accelerator Driver
//   1. Sequentially powers SYS_PMU PD_VCODEC -> PD_VDPU -> PD_RGA30 (0xfdb60000) and PD_RGA31 (0xfdb70000)
//   2. Configures CLK_RGA3_0_CORE & CLK_RGA3_1_CORE at 594 MHz (GPLL / 2) and ungates/deasserts CRU clocks/resets
//   3. Programs dual rockchip,iommu-v2 (0xfdb60f00, 0xfdb70f00) over <4 GiB DMA carveout (0x30500000..0x306fffff)
//   4. Executes bit-exact 256x256 32-bpp BGRA8888 -> RGBA8888 hardware channel-swap blits in RGA3 slave mode
//   5. Exposes /dev/rkrga (1-core & 2-core parallel ioctl benchmark) and sysctl debug.firefly_rga

#include "Rk3588Rga.h"
#include <IOKit/IOBufferMemoryDescriptor.h>
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <kern/clock.h>
#include <kern/thread.h>
#include <pexpert/pexpert.h>
#include <stdint.h>
#include <string.h>

extern "C" {
vm_offset_t ml_io_map(vm_offset_t phys_addr, vm_size_t size);
vm_offset_t ml_io_map_wcomb(vm_offset_t phys_addr, vm_size_t size);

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

kern_return_t kernel_thread_start(thread_continue_t continuation, void *parameter, thread_t *new_thread);
void thread_set_thread_name(thread_t thread, const char *name);
void thread_deallocate(thread_t thread);
kern_return_t thread_terminate(thread_t thread);
thread_t current_thread(void);
}

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
extern "C" void firefly_cdev_sync_slot(uint32_t slot);
extern "C" size_t firefly_rga_format(char *buf, size_t cap);

namespace {

constexpr uint64_t kPmuPhys     = 0xfd8d8000ULL;
constexpr uint64_t kCruPhys     = 0xfd7c0000ULL;
constexpr uint64_t kRgaPhys[2]  = { 0xfdb60000ULL, 0xfdb70000ULL };

// Dedicated <4 GiB DMA carveout: 0x30500000..0x306fffff (2 MiB)
constexpr uint32_t kRgaDmaSize  = 0x00200000u;

extern "C" uint8_t *firefly_alloc_low4g_dma(uint32_t bytes, uint64_t prefMask, uint32_t *outPhys);
uint32_t gDmaPhysBase = 0u;
constexpr uint32_t kOffIommuDt  = 0x000000u; // 4 KiB Directory Table (0x30500000)
constexpr uint32_t kOffIommuPt  = 0x001000u; // 4 KiB Page Table for 0x30400000..0x307fffff (0x30501000)
constexpr uint32_t kOffCoreBase = 0x010000u; // Core 0 @ +0x010000, Core 1 @ +0x0d0000 (768 KiB per core)
constexpr uint32_t kCoreStride  = 0x0c0000u;

constexpr uint32_t kSurfW       = 256u;
constexpr uint32_t kSurfH       = 256u;
constexpr uint32_t kSurfPixels  = kSurfW * kSurfH;      // 65,536 pixels
constexpr uint32_t kSurfBytes   = kSurfPixels * 4u;     // 262,144 bytes (256 KiB)
constexpr uint32_t kSlotSrc     = 0x000000u;            // 256 KiB source BGRA8888
constexpr uint32_t kSlotDst     = 0x040000u;            // 256 KiB destination RGBA8888

// SYS_PMU offsets (0xfd8d8000)
constexpr uint32_t kPmuReq       = 0x10c;
constexpr uint32_t kPmuAck       = 0x118;
constexpr uint32_t kPmuIdle      = 0x120;
constexpr uint32_t kPmuPwr       = 0x14c;
constexpr uint32_t kPmuStatus    = 0x180;
constexpr uint32_t kPmuMemPwr    = 0x1a0;
constexpr uint32_t kPmuMemStatus = 0x1f8;
constexpr uint32_t kPmuRepair    = 0x290;

// RGA3 sys register offsets
constexpr uint32_t kRgaSysCtrl   = 0x000;
constexpr uint32_t kRgaVerNum    = 0x018;
constexpr uint32_t kRgaIntEn     = 0x020;
constexpr uint32_t kRgaIntRaw    = 0x024;
constexpr uint32_t kRgaIntClr    = 0x02c;
constexpr uint32_t kRgaRoSrst    = 0x030;
constexpr uint32_t kRgaCmdBase   = 0x100;

constexpr uint32_t kRga3ErrMask  = 0x3f3fcfeeu; // MMU | RD_BUS | FBCD | H/V | WR_BUS | FIFO errors

volatile uint32_t *gPmu = nullptr;
volatile uint32_t *gCru = nullptr;
volatile uint32_t *gRga[2] = {};
volatile uint32_t *gMmu[2] = {};
uint8_t *gDmaVirt = nullptr;

IOLock *gBenchMutex = nullptr;
IOLock *gWorkerLock = nullptr;

volatile uint32_t gDomainOkMask = 0;
volatile uint32_t gReadyMask = 0;
volatile uint32_t gBootPassMask = 0;
volatile uint32_t gHwVersion[2] = {};
volatile uint32_t gMmuStatus[2] = {};
volatile uint32_t gFreqMhz = 594;
volatile uint32_t gTopCtrlCfg = 0;
volatile uint32_t gTopAlphaCfg = 0;
volatile uint32_t gTotalBlits = 0;
volatile uint32_t gLast1CoreMpix = 0;
volatile uint32_t gLast2CoreMpix = 0;
volatile uint32_t gLast2CoreBwMBs = 0;
volatile int gDevMajor = -1;

struct RgaWork {
  volatile uint32_t gen;
  volatile uint32_t doneGen;
  volatile uint32_t iters;
  volatile uint32_t elapsedUs;
  volatile uint32_t mismatches;
} gWork[2] = {};

inline void dsb() { __asm__ volatile("dsb sy" ::: "memory"); }
inline uint32_t rd32(volatile uint32_t *b, uint32_t off) { return b[off / 4]; }
inline void wr32(volatile uint32_t *b, uint32_t off, uint32_t v) {
  b[off / 4] = v;
  dsb();
}

void dmaZero(void *ptr, size_t bytes) {
  volatile uint32_t *p = reinterpret_cast<volatile uint32_t *>(ptr);
  const size_t words = bytes / 4;
  for (size_t i = 0; i < words; ++i) p[i] = 0u;
  dsb();
}

void dmaFill32(void *ptr, uint32_t v32, size_t bytes) {
  volatile uint32_t *p = reinterpret_cast<volatile uint32_t *>(ptr);
  const size_t words = bytes / 4;
  for (size_t i = 0; i < words; ++i) p[i] = v32;
  dsb();
}

uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000;
}

bool powerOnDomainEx(uint32_t pwrOff, uint32_t pwrBit, int statusBit, int memBit, int repairBit, int idleBit) {
  const uint32_t pwrReg = kPmuPwr + pwrOff;
  const uint32_t memPwrReg = kPmuMemPwr + pwrOff;
  if (memBit >= 0 && (rd32(gPmu, pwrReg) & (1u << pwrBit))) {
    if ((rd32(gPmu, kPmuMemStatus) & (1u << memBit)) == 0) {
      wr32(gPmu, memPwrReg, (1u << (pwrBit + 16u)) | (1u << pwrBit));
      IODelay(20);
    }
    wr32(gPmu, memPwrReg, (1u << (pwrBit + 16u)));
    IODelay(20);
  }
  // Clear power-off bit using single-bit HIWORD_UPDATE (never disturbs neighboring domains like PD_VOP!)
  wr32(gPmu, pwrReg, (1u << (pwrBit + 16u)));
  {
    const uint64_t dl = nowUs() + 30000;
    while (nowUs() < dl) {
      const bool stOk = (statusBit < 0) || ((rd32(gPmu, kPmuStatus) & (1u << statusBit)) == 0);
      const bool rpOk = (repairBit < 0) || ((rd32(gPmu, kPmuRepair) & (1u << repairBit)) != 0);
      if (stOk && rpOk) break;
      IODelay(5);
    }
  }
  if (memBit >= 0) {
    wr32(gPmu, memPwrReg, (1u << (pwrBit + 16u)));
    const uint64_t dl = nowUs() + 20000;
    while (nowUs() < dl) {
      if ((rd32(gPmu, kPmuMemStatus) & (1u << memBit)) == 0) break;
      IODelay(5);
    }
  }
  if (repairBit >= 0 && ((rd32(gPmu, kPmuRepair) & (1u << repairBit)) == 0)) {
    return false;
  }
  if (idleBit >= 0) {
    wr32(gPmu, kPmuReq, (1u << (idleBit + 16u)));
    const uint64_t dl = nowUs() + 30000;
    while (nowUs() < dl) {
      if (((rd32(gPmu, kPmuAck) & (1u << idleBit)) == 0) &&
          ((rd32(gPmu, kPmuIdle) & (1u << idleBit)) == 0)) {
        return true;
      }
      IODelay(5);
    }
    return false;
  }
  return true;
}

void initRgaClocksAndPower() {
  // Core 0 (RGA3_0 @ 0xfdb60000): PD_VCODEC -> PD_VDPU -> PD_RGA30
  // 1. Ungate VDPU root & BIU clocks in CLKGATE_CON(44) (0x08b0): bits 0,1,2,4,5,6
  wr32(gCru, 0x0800u + 44u * 4u, 0x00770000u);
  IODelay(20);
  const bool pdVcodec = powerOnDomainEx(0x0, 2, 2, -1, -1, -1);
  const bool pdVdpu   = pdVcodec && powerOnDomainEx(0x0, 10, -1, 18, 9, 8);
  bool pdRga30 = false;
  if (pdVdpu) {
    // Deassert VDPU BIU resets in SOFTRST_CON(44) (0x0ab0): bits 4,5,6
    wr32(gCru, 0x0a00u + 44u * 4u, 0x00700000u);
    IODelay(15);
    pdRga30 = powerOnDomainEx(0x0, 11, -1, 19, 10, -1);
    if (pdRga30) {
      // CLKSEL_CON(100) (0x0490): CLK_RGA3_0_CORE mux[15:13]=0 (GPLL 1188MHz), div[12:8]=1 (/2 = 594MHz)
      wr32(gCru, 0x0300u + 100u * 4u, (0xff00u << 16) | (0u << 13) | (1u << 8));
      // Ungate CLKGATE_CON(45) (0x08b4) bits 10,11,12 & deassert SOFTRST_CON(45) (0x0ab4) bits 10,11,12
      wr32(gCru, 0x0800u + 45u * 4u, 0x1c000000u);
      IODelay(15);
      wr32(gCru, 0x0a00u + 45u * 4u, 0x1c000000u);
      IODelay(20);
    }
  }

  // Core 1 (RGA3_1 @ 0xfdb70000): top-level PD_RGA31 (pwrOff=0x4, bit 0)
  // Configure CLKSEL_CON(174) (0x05b8): ACLK_RGA3_ROOT=594MHz, HCLK_RGA3_ROOT=200MHz, CLK_RGA3_1_CORE=594MHz
  wr32(gCru, 0x0300u + 174u * 4u, 0xffff0000u | (1u << 9) | 1u);
  // Ungate root + BIU clocks in CLKGATE_CON(76) (0x0930): bits 0,1,2,3
  wr32(gCru, 0x0800u + 76u * 4u, 0x000f0000u);
  IODelay(20);
  const bool pdRga31 = powerOnDomainEx(0x4, 0, -1, 24, 15, 12);
  if (pdRga31) {
    // Ungate CLKGATE_CON(76) bits 4,5,6 & deassert SOFTRST_CON(76) (0x0b30) bits 2,3,4,5,6
    wr32(gCru, 0x0800u + 76u * 4u, 0x00700000u);
    IODelay(15);
    wr32(gCru, 0x0a00u + 76u * 4u, 0x007c0000u);
    IODelay(20);
  }

  gDomainOkMask = (pdRga30 ? 1u : 0u) | (pdRga31 ? 2u : 0u);
}

void initRgaIommu() {
  uint32_t *dt = reinterpret_cast<uint32_t *>(gDmaVirt + kOffIommuDt);
  uint32_t *pt = reinterpret_cast<uint32_t *>(gDmaVirt + kOffIommuPt);
  dmaZero(dt, 4096);
  dmaZero(pt, 4096);

  // DTE[193] maps 0x30400000..0x307fffff (covers our 0x30500000..0x306fffff 2 MiB carveout)
  const uint32_t ptPhys = gDmaPhysBase + kOffIommuPt;
  const uint32_t winBase = gDmaPhysBase & ~0x3fffffu;
  dt[winBase >> 22] = (ptPhys & 0xfffff000u) | 1u;
  for (uint32_t i = 0; i < 1024; ++i) {
    const uint32_t pagePa = winBase + (i << 12);
    pt[i] = (pagePa & 0xfffff000u) | 7u; // VALID | READABLE | WRITABLE
  }
  dsb();

  const uint32_t dteAddrReg = ((gDmaPhysBase + kOffIommuDt) & 0xfffff000u) | 1u;
  for (unsigned m = 0; m < 2; ++m) {
    if (!gMmu[m]) continue;
    if (rd32(gMmu[m], 0x04) & 1u) {
      wr32(gMmu[m], 0x08, 2u); // ENABLE_STALL
      for (unsigned w = 0; w < 200; ++w) {
        if (rd32(gMmu[m], 0x04) & 4u) break;
        IODelay(2);
      }
    }
    wr32(gMmu[m], 0x08, 6u); // FORCE_RESET
    IODelay(20);
    wr32(gMmu[m], 0x00, dteAddrReg);
    wr32(gMmu[m], 0x08, 4u); // ZAP_CACHE
    wr32(gMmu[m], 0x1c, 0u); // INT_MASK = 0 (polled mode)
    wr32(gMmu[m], 0x24, rd32(gMmu[m], 0x24) | 0x80000000u);
    wr32(gMmu[m], 0x08, 0u); // ENABLE_PAGING
    for (unsigned w = 0; w < 200; ++w) {
      if (rd32(gMmu[m], 0x04) & 1u) break;
      IODelay(2);
    }
    if (rd32(gMmu[m], 0x04) & 4u) {
      wr32(gMmu[m], 0x08, 3u); // DISABLE_STALL
    }
    gMmuStatus[m] = rd32(gMmu[m], 0x04);
  }
}

void rgaSoftReset(unsigned core) {
  volatile uint32_t *r = gRga[core];
  volatile uint32_t *m = gMmu[core];
  if (!r) return;
  const uint32_t savedDte = m ? rd32(m, 0x00) : 0u;
  wr32(r, kRgaSysCtrl, (1u << 4) | (1u << 3)); // CCLK_SRESET | ACLK_SRESET
  for (unsigned i = 0; i < 1000; ++i) {
    if (rd32(r, kRgaRoSrst) & 0x3fu) break;
    IODelay(1);
  }
  wr32(r, kRgaSysCtrl, 0u);
  if (m && savedDte) {
    wr32(m, 0x00, savedDte);
    wr32(m, 0x08, 4u); // ZAP_CACHE
    wr32(m, 0x08, 0u); // ENABLE_PAGING
  }
}

inline uint32_t makeBgraPixel(unsigned core, uint32_t i) {
  const uint32_t x = i & 0xffu;
  const uint32_t y = (i >> 8) & 0xffu;
  const uint32_t b = (x * 13u + y * 7u + core * 31u + 0x11u) & 0xffu;
  const uint32_t g = (x * 29u + y * 19u + core * 17u + 0x53u) & 0xffu;
  uint32_t r = (x * 43u + y * 11u + core * 59u + 0x97u) & 0xffu;
  if (r == b) r = (r + 0x37u) & 0xffu;
  const uint32_t a = (x * 3u + y * 5u + core * 23u + 0x41u) & 0xffu;
  return b | (g << 8) | (r << 16) | (a << 24);
}

inline uint32_t expectedRgbaPixel(unsigned core, uint32_t i) {
  const uint32_t bgra = makeBgraPixel(core, i);
  return (bgra & 0xff00ff00u) | ((bgra & 0x00ff0000u) >> 16) | ((bgra & 0x000000ffu) << 16);
}

void prepareCoreSurface(unsigned core) {
  uint8_t *slotVirt = gDmaVirt + kOffCoreBase + core * kCoreStride;
  volatile uint32_t *src = reinterpret_cast<volatile uint32_t *>(slotVirt + kSlotSrc);
  volatile uint32_t *dst = reinterpret_cast<volatile uint32_t *>(slotVirt + kSlotDst);
  for (uint32_t i = 0; i < kSurfPixels; ++i) {
    src[i] = makeBgraPixel(core, i);
    dst[i] = 0xdeadbeefu;
  }
  dsb();
}

bool runSingleBlit(unsigned core, uint32_t topCtrl, uint32_t topAlpha) {
  volatile uint32_t *r = gRga[core];
  if (!r) return false;
  const uint32_t slotIova = gDmaPhysBase + kOffCoreBase + core * kCoreStride;
  const uint32_t srcIova  = slotIova + kSlotSrc;
  const uint32_t dstIova  = slotIova + kSlotDst;
  const uint32_t strideDwords = ((kSurfW * 4u + 15u) & ~15u) >> 2; // 256
  const uint32_t plStride     = ((kSurfW + 15u) & ~15u) >> 2;      // 64
  const uint32_t dimPacked    = kSurfW | (kSurfH << 16);

  uint32_t cmd[51] = {};
  // WIN0 (0x000..0x038): ENABLE(1) | PIC_FORMAT(0x6=BGRA8888) | RD_FORMAT(2=interleaved) | YUV10B_COMPACT(1) | HOR_BY(1) | VER_BY(1)
  cmd[0x000 / 4] = 0x00500661u;
  cmd[0x010 / 4] = srcIova;
  cmd[0x014 / 4] = srcIova;
  cmd[0x01c / 4] = strideDwords;
  cmd[0x024 / 4] = dimPacked;
  cmd[0x02c / 4] = dimPacked;
  cmd[0x030 / 4] = dimPacked;
  cmd[0x038 / 4] = strideDwords;

  // WIN1 disabled (0x040..0x078 = 0, default hor/ver bypass safe value in 0x040 with ENABLE=0)
  cmd[0x040 / 4] = 0x00500500u;

  // OVERLAP (0x080..0x09c): ABB pass-through alpha settings
  cmd[0x080 / 4] = 0u;
  cmd[0x090 / 4] = topCtrl;
  cmd[0x094 / 4] = topCtrl;
  cmd[0x098 / 4] = topAlpha;
  cmd[0x09c / 4] = topAlpha;

  // WR (0x0a0..0x0b8): RGBA8888 = WR_PIC_FORMAT(0x6) | WR_PIX_SWAP(1) | WR_FORMAT(2) | YUV10B_COMPACT(1) | FBCE_SPARSE(1) | OUTSTANDING(0xf)
  cmd[0x0a0 / 4] = 0x0001f664u;
  cmd[0x0a4 / 4] = 0u;
  cmd[0x0a8 / 4] = strideDwords;
  cmd[0x0ac / 4] = plStride;
  cmd[0x0b0 / 4] = dstIova;
  cmd[0x0b4 / 4] = dstIova;
  cmd[0x0b8 / 4] = 0u;

  wr32(r, kRgaIntClr, 0x3fffffffu);
  wr32(r, kRgaIntEn, 0x1u | 0x8u | kRga3ErrMask);
  for (unsigned i = 0; i <= 50; ++i) {
    r[(kRgaCmdBase / 4u) + i] = cmd[i];
  }
  dsb();
  // Slave mode kick: CMD_MODE(0) | RGA_START(1)
  wr32(r, kRgaSysCtrl, 0x1u);

  const uint64_t dl = nowUs() + 50000;
  bool done = false;
  while (nowUs() < dl) {
    const uint32_t raw = rd32(r, kRgaIntRaw);
    if (raw & 0x1u) { // m_RGA3_INT_FRM_DONE
      done = true;
      break;
    }
    if (raw & kRga3ErrMask) {
      rgaSoftReset(core);
      break;
    }
    IODelay(2);
  }
  wr32(r, kRgaIntClr, 0x3fffffffu);
  return done;
}

uint32_t countPixelMismatches(unsigned core) {
  uint8_t *slotVirt = gDmaVirt + kOffCoreBase + core * kCoreStride;
  const volatile uint32_t *dst = reinterpret_cast<const volatile uint32_t *>(slotVirt + kSlotDst);
  dsb();
  uint32_t bad = 0;
  for (uint32_t i = 0; i < kSurfPixels; ++i) {
    if (dst[i] != expectedRgbaPixel(core, i)) ++bad;
  }
  return bad;
}

bool calibrateAndSelfTest() {
  struct AlphaCand { uint32_t topCtrl; uint32_t topAlpha; };
  const AlphaCand cands[] = {
    { 0x00000005u, 0x00000004u }, // color_mode=1(premul), blend_mode=1(per-pixel), cal=0(no_sat)
    { 0x00000001u, 0x00000000u },
    { 0x00000000u, 0x00000000u },
    { 0x00000009u, 0x00000008u },
    { 0x00000015u, 0x00000014u },
  };

  unsigned calCore = (gReadyMask & 1u) ? 0u : 1u;
  bool found = false;
  uint32_t bestBad = kSurfPixels;
  for (const auto &ac : cands) {
    prepareCoreSurface(calCore);
    if (runSingleBlit(calCore, ac.topCtrl, ac.topAlpha)) {
      const uint32_t bad = countPixelMismatches(calCore);
      if (bad < bestBad) bestBad = bad;
      if (bad == 0) {
        gTopCtrlCfg = ac.topCtrl;
        gTopAlphaCfg = ac.topAlpha;
        found = true;
        break;
      }
    }
  }
  if (!found) {
    printf("rk3588-rga: calibrate bestBad=%u\n", bestBad);
    return false;
  }

  uint32_t passMask = 0;
  for (unsigned c = 0; c < 2; ++c) {
    if (!(gReadyMask & (1u << c))) continue;
    prepareCoreSurface(c);
    if (runSingleBlit(c, gTopCtrlCfg, gTopAlphaCfg) && countPixelMismatches(c) == 0) {
      passMask |= (1u << c);
      __atomic_fetch_add(&gTotalBlits, 1u, __ATOMIC_RELAXED);
    }
  }
  gBootPassMask = passMask;
  return passMask == 0x3u;
}

void rgaCoreWorkerMain(void *arg, wait_result_t) {
  const unsigned core = static_cast<unsigned>(reinterpret_cast<uintptr_t>(arg));
  uint32_t seenGen = 0;
  for (;;) {
    IOLockLock(gWorkerLock);
    while (gWork[core].gen == seenGen) {
      IOLockSleep(gWorkerLock, const_cast<RgaWork *>(&gWork[core]), THREAD_UNINT);
    }
    seenGen = gWork[core].gen;
    const uint32_t iters = gWork[core].iters;
    IOLockUnlock(gWorkerLock);

    uint8_t *dstPtr = gDmaVirt + kOffCoreBase + core * kCoreStride + kSlotDst;
    dmaFill32(dstPtr, 0xa5a5a5a5u, kSurfBytes);

    const uint64_t t0 = nowUs();
    bool allOk = true;
    for (uint32_t i = 0; i < iters; ++i) {
      if (!runSingleBlit(core, gTopCtrlCfg, gTopAlphaCfg)) {
        allOk = false;
        break;
      }
    }
    const uint32_t us = static_cast<uint32_t>(nowUs() - t0);
    const uint32_t bad = allOk ? countPixelMismatches(core) : kSurfPixels;
    if (allOk) {
      __atomic_fetch_add(&gTotalBlits, iters, __ATOMIC_RELAXED);
    }

    IOLockLock(gWorkerLock);
    gWork[core].elapsedUs = us > 0 ? us : 1u;
    gWork[core].mismatches = bad;
    gWork[core].doneGen = seenGen;
    IOLockWakeup(gWorkerLock, &gWork[0], false);
    IOLockUnlock(gWorkerLock);
  }
}

int rkrgaOpenClose(dev_t, int, int, struct proc *) { return 0; }
int rkrgaRead(dev_t, struct uio *uio, int) {
  if (!uio) return 22;
  char kbuf[640];
  size_t len = firefly_rga_format(kbuf, sizeof(kbuf) - 2u);
  kbuf[len++] = 0x0a; kbuf[len] = 0;
  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<size_t>(off) >= len) return 0;
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  const int chunk = (static_cast<size_t>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail);
  return uiomove(kbuf + off, chunk, uio);
}
int rkrgaWrite(dev_t, struct uio *uio, int) {
  if (!uio) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 4096) return 22;
  char sink[256];
  while (resid > 0) {
    const int step = (resid > static_cast<user_ssize_t>(sizeof(sink))) ? static_cast<int>(sizeof(sink)) : static_cast<int>(resid);
    int err = uiomove(sink, step, uio);
    if (err) return err;
    resid -= step;
  }
  firefly_cdev_sync_slot(1u);
  return 0;
}
int rkrgaStubStop(void *, int) { return 0; }
int rkrgaStubReset(int) { return 0; }
int rkrgaStubSelect(dev_t, int, void *, struct proc *) { return 1; }
int rkrgaStubMmap(dev_t, int64_t off, int prot) { return firefly_cdev_mmap_slot(1u, off, prot); }
void rkrgaStubStrategy(void *) {}

int rkrgaIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data) return 22;
  if (cmd == FIREFLY_RGA_IOC_INFO) {
    auto *info = reinterpret_cast<FireflyRgaInfo *>(data);
    memset(info, 0, sizeof(*info));
    info->magic = FIREFLY_RGA_MAGIC;
    info->ready_mask = gReadyMask;
    info->hw_version[0] = gHwVersion[0];
    info->hw_version[1] = gHwVersion[1];
    info->mmu_status[0] = gMmuStatus[0];
    info->mmu_status[1] = gMmuStatus[1];
    info->freq_mhz = gFreqMhz;
    info->boot_pass_mask = gBootPassMask;
    info->surface_w = kSurfW;
    info->surface_h = kSurfH;
    info->total_blits = __atomic_load_n(&gTotalBlits, __ATOMIC_RELAXED);
    return 0;
  }

  if (cmd == FIREFLY_RGA_IOC_BENCH) {
    if (gReadyMask != 0x3u || !gBenchMutex || !gWorkerLock) return 6;
    auto *req = reinterpret_cast<FireflyRgaBenchReq *>(data);
    const uint32_t mask = req->core_mask & 0x3u;
    uint32_t iters = req->iterations;
    if (mask == 0) return 22;
    if (iters == 0) iters = 1;
    if (iters > 4096) iters = 4096;

    IOLockLock(gBenchMutex);
    uint32_t targetGen[2] = {};
    unsigned activeCores = 0;
    const uint64_t wallT0 = nowUs();

    IOLockLock(gWorkerLock);
    for (unsigned c = 0; c < 2; ++c) {
      if (mask & (1u << c)) {
        ++activeCores;
        gWork[c].iters = iters;
        targetGen[c] = gWork[c].gen + 1u;
        gWork[c].gen = targetGen[c];
        IOLockWakeup(gWorkerLock, const_cast<RgaWork *>(&gWork[c]), true);
      }
    }
    for (;;) {
      bool allDone = true;
      for (unsigned c = 0; c < 2; ++c) {
        if ((mask & (1u << c)) && gWork[c].doneGen != targetGen[c]) {
          allDone = false;
          break;
        }
      }
      if (allDone) break;
      IOLockSleep(gWorkerLock, &gWork[0], THREAD_UNINT);
    }
    const uint32_t wallUs = static_cast<uint32_t>(nowUs() - wallT0);

    uint32_t totalBad = 0;
    for (unsigned c = 0; c < 2; ++c) {
      if (mask & (1u << c)) {
        req->core_us[c] = gWork[c].elapsedUs;
        totalBad += gWork[c].mismatches;
      } else {
        req->core_us[c] = 0;
      }
    }
    IOLockUnlock(gWorkerLock);

    req->elapsed_us = wallUs > 0 ? wallUs : 1u;
    req->mismatches = totalBad;
    req->total_pixels = static_cast<uint64_t>(activeCores) * static_cast<uint64_t>(iters) * static_cast<uint64_t>(kSurfPixels);
    req->total_bytes  = req->total_pixels * 8ULL; // 4 B read + 4 B write per pixel

    const uint32_t mpix = static_cast<uint32_t>(req->total_pixels / static_cast<uint64_t>(req->elapsed_us));
    const uint32_t bwMBs = static_cast<uint32_t>(req->total_bytes / static_cast<uint64_t>(req->elapsed_us));
    if (mask == 0x1u) gLast1CoreMpix = mpix;
    if (mask == 0x3u) {
      gLast2CoreMpix = mpix;
      gLast2CoreBwMBs = bwMBs;
    }

    IOLockUnlock(gBenchMutex);
    return 0;
  }

  return 25;
}

const struct cdevsw __attribute__((section("__DATA_CONST,__const"))) gRkrgaCdevsw = {
  rkrgaOpenClose, rkrgaOpenClose, rkrgaRead, rkrgaWrite,
  rkrgaIoctl, rkrgaStubStop, rkrgaStubReset, nullptr,
  rkrgaStubSelect, rkrgaStubMmap, rkrgaStubStrategy, nullptr, nullptr, 0
};

void rgaInitMain(void *, wait_result_t) {
  IOSleep(4500);
  gBenchMutex = IOLockAlloc();
  gWorkerLock = IOLockAlloc();
  gPmu = reinterpret_cast<volatile uint32_t *>(ml_io_map(kPmuPhys, 0x4000));
  gCru = reinterpret_cast<volatile uint32_t *>(ml_io_map(kCruPhys, 0x4000));
  gDmaVirt = firefly_alloc_low4g_dma(kRgaDmaSize, 0x000000ffffe00000ULL, &gDmaPhysBase);
  if (!gBenchMutex || !gWorkerLock || !gPmu || !gCru || !gDmaVirt) {
    printf("rk3588-rga: failed to map PMU/CRU/DMA carveout\n");
    thread_terminate(current_thread());
    return;
  }

  initRgaClocksAndPower();

  for (unsigned c = 0; c < 2; ++c) {
    if (!(gDomainOkMask & (1u << c))) continue;
    gRga[c] = reinterpret_cast<volatile uint32_t *>(ml_io_map(kRgaPhys[c], 0x4000));
    if (gRga[c]) {
      gMmu[c] = gRga[c] + (0x0f00u / 4u);
      gHwVersion[c] = rd32(gRga[c], kRgaVerNum);
      if (((gHwVersion[c] >> 28) & 0xfu) == 3u) {
        gReadyMask |= (1u << c);
      }
    }
  }

  initRgaIommu();
  const bool bootOk = (gReadyMask == 0x3u) && calibrateAndSelfTest();

  for (unsigned c = 0; c < 2; ++c) {
    thread_t wt = nullptr;
    if (kernel_thread_start(rgaCoreWorkerMain, reinterpret_cast<void *>(static_cast<uintptr_t>(c)), &wt) == KERN_SUCCESS && wt) {
      char tname[24] = {};
      snprintf(tname, sizeof(tname), "rk3588-rga-c%u", c);
      thread_set_thread_name(wt, tname);
      thread_deallocate(wt);
    }
  }

  firefly_rga_register_dev();

  printf("rk3588-rga: dual-core RGA3 @ 0xfdb60000/0xfdb70000 ready=0x%x ver=[0x%08x,0x%08x] clk=%uMHz mmu=[0x%x,0x%x] boot_selftest=%s (0x%x) /dev/rkrga major=%d\n",
         gReadyMask, gHwVersion[0], gHwVersion[1], gFreqMhz,
         gMmuStatus[0], gMmuStatus[1],
         bootOk ? "PASS" : "WARN", gBootPassMask, gDevMajor);

  thread_terminate(current_thread());
}

} // namespace

extern "C" void firefly_rga_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  const int major = cdevsw_add(-25, &gRkrgaCdevsw);
  if (major >= 0) {
    gDevMajor = major;
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, "rkrga");
  }
}

extern "C" void firefly_rga_start(void) {
  static bool started = false;
  if (started) return;
  unsigned disable = 0;
  if (PE_parse_boot_argn("firefly-no-rga", &disable, sizeof(disable)) && disable == 1) return;
  started = true;
  thread_t t = nullptr;
  if (kernel_thread_start(rgaInitMain, nullptr, &t) == KERN_SUCCESS && t) {
    thread_set_thread_name(t, "rk3588-rga-init");
    thread_deallocate(t);
  }
}

extern "C" size_t firefly_rga_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  int n = snprintf(
      buf, cap,
      "ready_mask=0x%x version=[0x%08x,0x%08x] freq_mhz=%u mmu_status=[0x%x,0x%x] "
      "surface=%ux%u boot_pass=0x%x total_blits=%u last_1core_mpix_s=%u last_2core_mpix_s=%u last_2core_bw_mbs=%u",
      gReadyMask, gHwVersion[0], gHwVersion[1], gFreqMhz,
      gMmuStatus[0], gMmuStatus[1], kSurfW, kSurfH,
      gBootPassMask, __atomic_load_n(&gTotalBlits, __ATOMIC_RELAXED),
      gLast1CoreMpix, gLast2CoreMpix, gLast2CoreBwMBs);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

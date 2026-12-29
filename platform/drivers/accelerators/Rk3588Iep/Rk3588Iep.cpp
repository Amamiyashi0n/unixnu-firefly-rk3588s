// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Iep.cpp: Bare-Metal macOS Sequoia XNU Driver for RK3588S IEPv2
//                (iep@fdbb0000 + iep_mmu@fdbb0800 on PD_VDPU, 594 MHz)
#include "Rk3588Iep.h"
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
}

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
extern "C" void firefly_cdev_sync_slot(uint32_t slot);
extern "C" unsigned long firefly_iep_format(char *buf, unsigned long cap);

namespace {
const char __attribute__((section("__DATA_CONST,__const"))) kIepStr0[] = "rk3588-iep: IEPv2 @ 0xfdbb0000 clk=%uMHz mmu=0x%x pass=0x%x frm_cnt=%u /dev/rkiep major=%d\n";
const char __attribute__((section("__DATA_CONST,__const"))) kIepStr1[] = "rk3588-iep: failed to allocate staging buffers or map 0x30c00000 carveout\n";
const char __attribute__((section("__DATA_CONST,__const"))) kIepStr2[] = "rk3588-iep: /dev/rkiep registered (major=%d, lazy IEPv2 + iep_mmu armed)\n";
const char __attribute__((section("__DATA_CONST,__const"))) kIepStr3[] = "rkiep";
const char __attribute__((section("__DATA_CONST,__const"))) kIepStr4[] = "firefly-no-iep";
const char __attribute__((section("__DATA_CONST,__const"))) kIepStr5[] = "rk3588-iep-init";
const char __attribute__((section("__DATA_CONST,__const"))) kIepStr6[] = "ready=%u clk_mhz=%u mmu_status=0x%x boot_pass=0x%x hw_frm_cnt=%u total_jobs=%u mpix_s=[bypass:%u,eedi:%u,memc:%u]";

constexpr uint64_t kCruPhys      = 0xfd7c0000ULL;
constexpr uint64_t kPmuPhys      = 0xfd8d8000ULL;
constexpr uint64_t kIepPhys      = 0xfdbb0000ULL;
constexpr uint32_t kMmioPageSize = 0x00004000u;

// Dedicated <4 GiB 1 MiB WC carveout on kernel_map: 0x30c00000..0x30cfffff (0 B in g_io_map)
constexpr uint32_t kDmaPhysSize  = 0x00100000u;

extern "C" uint8_t *firefly_alloc_low4g_dma(uint32_t bytes, uint64_t prefMask, uint32_t *outPhys);
uint32_t gDmaPhysBase = 0u;
constexpr uint32_t kOffIommuDt   = 0x000000u; // 4 KiB L1 DTE
constexpr uint32_t kOffIommuPt   = 0x001000u; // 4 KiB L2 PTE (maps full 4 MiB 0x30c00000..0x30ffffff)
constexpr uint32_t kOffRoi       = 0x002000u; // 64 KiB ROI table
constexpr uint32_t kOffMv        = 0x012000u; // 64 KiB MV buffer
constexpr uint32_t kOffMd        = 0x022000u; // 128 KiB MD buffer
constexpr uint32_t kOffSrcCur    = 0x042000u; // 128 KiB SRC_CUR (NV12 + 32 KiB I1O1T prefetch guard)
constexpr uint32_t kOffSrcNxt    = 0x062000u; // 128 KiB SRC_NXT
constexpr uint32_t kOffSrcPre    = 0x082000u; // 128 KiB SRC_PRE
constexpr uint32_t kOffDstTop    = 0x0a2000u; // 128 KiB DST_TOP
constexpr uint32_t kOffDstBot    = 0x0c2000u; // 128 KiB DST_BOT
constexpr uint32_t kFrameCap     = 0x018000u; // 98,304 B (256x256 NV12)
constexpr uint32_t kInHeapCap    = kFrameCap * 3u; // up to 3 frames (CUR + NXT + PRE)
constexpr uint32_t kOutHeapCap   = kFrameCap * 2u; // up to 2 frames (DST_TOP + DST_BOT)

// IEPv2 registers (rockchip_iep2_regs.h)
constexpr uint32_t kRegFrmStart   = 0x0000u;
constexpr uint32_t kRegConfig0    = 0x0004u;
constexpr uint32_t kRegWorkMode   = 0x0008u;
constexpr uint32_t kRegGatingCtrl = 0x0010u;
constexpr uint32_t kRegStatus     = 0x0014u;
constexpr uint32_t kRegIntEn      = 0x0020u;
constexpr uint32_t kRegIntClr     = 0x0024u;
constexpr uint32_t kRegIntSts     = 0x0028u;
constexpr uint32_t kRegVirSrcW    = 0x0030u;
constexpr uint32_t kRegVirDstW    = 0x0034u;
constexpr uint32_t kRegSrcImgSize = 0x0038u;
constexpr uint32_t kRegDilConfig0 = 0x0040u;
constexpr uint32_t kRegTimeoutCfg = 0x0050u;
constexpr uint32_t kRegDbgFrmCnt  = 0x0058u;
constexpr uint32_t kRegSrcCurY    = 0x0060u;
constexpr uint32_t kRegSrcNxtY    = 0x0064u;
constexpr uint32_t kRegSrcPreY    = 0x0068u;
constexpr uint32_t kRegSrcCurUv   = 0x006cu;
constexpr uint32_t kRegSrcCurV    = 0x0070u;
constexpr uint32_t kRegSrcNxtUv   = 0x0074u;
constexpr uint32_t kRegSrcNxtV    = 0x0078u;
constexpr uint32_t kRegSrcPreUv   = 0x007cu;
constexpr uint32_t kRegSrcPreV    = 0x0080u;
constexpr uint32_t kRegSrcMd      = 0x0084u;
constexpr uint32_t kRegSrcMv      = 0x0088u;
constexpr uint32_t kRegRoiAddr    = 0x008cu;
constexpr uint32_t kRegDstTopY    = 0x00b0u;
constexpr uint32_t kRegDstBotY    = 0x00b4u;
constexpr uint32_t kRegDstTopC    = 0x00b8u;
constexpr uint32_t kRegDstBotC    = 0x00bcu;
constexpr uint32_t kRegDstMd      = 0x00c0u;
constexpr uint32_t kRegDstMv      = 0x00c4u;
constexpr uint32_t kRegMdConfig0  = 0x00e0u;
constexpr uint32_t kRegDectCfg0   = 0x00e4u;
constexpr uint32_t kRegOsdLimCfg  = 0x00f0u;
constexpr uint32_t kRegOsdLimArea = 0x00f4u;
constexpr uint32_t kRegOsdCfg0    = 0x00fcu;
constexpr uint32_t kRegOsdArea0   = 0x0100u;
constexpr uint32_t kRegMeConfig0  = 0x0120u;
constexpr uint32_t kRegMeLimCfg   = 0x0124u;
constexpr uint32_t kRegMvTru0     = 0x0128u;
constexpr uint32_t kRegEediCfg0   = 0x0130u;
constexpr uint32_t kRegBleCfg0    = 0x0134u;
constexpr uint32_t kRegCombCfg0   = 0x0138u;
constexpr uint32_t kRegMtnTab0    = 0x0140u;
constexpr uint32_t kRegRoPdTcnt   = 0x0400u;
constexpr uint32_t kRegRoPdBcnt   = 0x0404u;
constexpr uint32_t kRegRoCombCnt  = 0x042cu;
constexpr uint32_t kRegRoGradTcnt = 0x0430u;
constexpr uint32_t kRegRoGradBcnt = 0x0434u;
constexpr uint32_t kRegRoMvHist0  = 0x0480u;

const uint32_t __attribute__((section("__DATA_CONST,__const"))) kDefaultMtnTab[16] = {
  0x00000000u, 0x00000000u, 0x00000000u, 0x00000000u,
  0x01010000u, 0x06050302u, 0x0f0d0a08u, 0x1c191512u,
  0x2b282420u, 0x3634312eu, 0x3d3c3a38u, 0x40403f3eu,
  0x40404040u, 0x40404040u, 0x40404040u, 0x40404040u
};

volatile uint32_t *gCru    = nullptr;
volatile uint32_t *gPmu    = nullptr;
volatile uint32_t *gIep    = nullptr;
volatile uint32_t *gIepMmu = nullptr;
uint8_t *gDmaVirt = nullptr;
uint8_t *gHeapIn  = nullptr;
uint8_t *gHeapOut = nullptr;
IOLock  *gMutex   = nullptr;

volatile uint32_t gHwInitDone     = 0;
volatile uint32_t gReady          = 0;
volatile uint32_t gMmuStatus      = 0;
volatile uint32_t gClkMhz         = 594;
volatile uint32_t gBootPassMask   = 0;
volatile uint32_t gStagedInLen    = 0;
volatile uint32_t gStagedOutLen   = 0;
volatile uint32_t gTotalJobs      = 0;
volatile uint32_t gLastBypassMpix = 0;
volatile uint32_t gLastEediMpix   = 0;
volatile uint32_t gLastMemcMpix   = 0;
volatile int      gDevMajor       = -1;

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
  dsb();
}

void wcCopy32(void *dst, const void *src, size_t bytes) {
  volatile uint32_t *dw = reinterpret_cast<volatile uint32_t *>(dst);
  const volatile uint32_t *sw = reinterpret_cast<const volatile uint32_t *>(src);
  const size_t n = bytes / 4u;
  for (size_t i = 0; i < n; ++i) dw[i] = sw[i];
  dsb();
}

void iepSoftResetLocked() {
  wr32(gIep, kRegConfig0, (1u << 21)); // IEP2_REG_ACLK_SRESET_P
  for (unsigned w = 0; w < 500u; ++w) {
    if ((rd32(gIep, kRegStatus) & 1u) != 0u) return;
    IODelay(2);
  }
  // Fallback CRU reset on SRST_H/A/CORE_IEP2P0 (SOFTRST_CON45 bits 4..6)
  wr32(gCru, 0x0ab4u, (0x70u << 16) | 0x70u);
  IODelay(10);
  wr32(gCru, 0x0ab4u, (0x70u << 16));
  IODelay(10);
}

uint32_t initIepIommuLocked() {
  volatile uint32_t *dt = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffIommuDt);
  volatile uint32_t *pt = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffIommuPt);
  wcFill32(gDmaVirt + kOffIommuDt, 0u, 8192u);
  const uint32_t ptPhys = gDmaPhysBase + kOffIommuPt;
  dt[gDmaPhysBase >> 22] = (ptPhys & 0xfffff000u) | 1u;
  // Map 256 x 4 KiB pages covering 0x30c00000..0x30cfffff (+ mirror guard across rest of 4 MiB PDE)
  for (uint32_t i = 0; i < 1024u; ++i) {
    const uint32_t pa = (gDmaPhysBase & ~0x3fffffu) + (i << 12);
    pt[i] = (pa & 0xfffff000u) | 7u;
  }
  dsb();

  const uint32_t dteReg = ((gDmaPhysBase + kOffIommuDt) & 0xfffff000u) | 1u;
  wr32(gIepMmu, 0x08u, 2u); // ENABLE_STALL
  for (unsigned w = 0; w < 500u; ++w) {
    if ((rd32(gIepMmu, 0x04u) & 4u) != 0u) break;
    IODelay(2);
  }
  wr32(gIepMmu, 0x08u, 6u); // FORCE_RESET
  IODelay(20);
  wr32(gIepMmu, 0x08u, 2u); // ENABLE_STALL
  for (unsigned w = 0; w < 500u; ++w) {
    if ((rd32(gIepMmu, 0x04u) & 4u) != 0u) break;
    IODelay(2);
  }
  wr32(gIepMmu, 0x1cu, 0u); // INT_MASK = 0 (polled)
  wr32(gIepMmu, 0x00u, dteReg);
  wr32(gIepMmu, 0x08u, 4u); // ZAP_CACHE
  IODelay(5);
  wr32(gIepMmu, 0x24u, rd32(gIepMmu, 0x24u) | 0x80000000u);
  wr32(gIepMmu, 0x08u, 0u); // ENABLE_PAGING
  for (unsigned w = 0; w < 500u; ++w) {
    if ((rd32(gIepMmu, 0x04u) & 1u) != 0u) break;
    IODelay(2);
  }
  wr32(gIepMmu, 0x08u, 3u); // DISABLE_STALL
  IODelay(5);
  return rd32(gIepMmu, 0x04u);
}

bool runIepPassLocked(uint32_t dilMode, uint32_t fieldOrder, uint32_t w, uint32_t h,
                      uint32_t eediThr0, uint32_t timeoutUs, uint32_t *outIrq) {
  const uint32_t yBytes   = w * h;
  const uint32_t wStride4 = w / 4u;
  const uint32_t curY  = gDmaPhysBase + kOffSrcCur;
  const uint32_t nxtY  = gDmaPhysBase + kOffSrcNxt;
  const uint32_t preY  = gDmaPhysBase + kOffSrcPre;
  const uint32_t topY  = gDmaPhysBase + kOffDstTop;
  const uint32_t botY  = gDmaPhysBase + kOffDstBot;
  const uint32_t mdPa  = gDmaPhysBase + kOffMd;
  const uint32_t mvPa  = gDmaPhysBase + kOffMv;
  const uint32_t roiPa = gDmaPhysBase + kOffRoi;

  wr32(gIep, kRegGatingCtrl, 0x0fffu);
  wr32(gIep, kRegWorkMode, 1u); // IEP2_MODE
  // SRC_FMT=YUV420(3), DST_FMT=YUV420(3), SP_UV(0=NV12), DEBUG_DATA_EN(bit 16)
  wr32(gIep, kRegConfig0, (1u << 16) | (3u << 8) | 3u);
  wr32(gIep, kRegSrcImgSize, (w - 1u) | ((h - 1u) << 16));
  wr32(gIep, kRegVirSrcW, (wStride4 & 0xffffu) | ((wStride4 & 0xffffu) << 16));
  wr32(gIep, kRegVirDstW, wStride4 & 0xffffu);

  const uint32_t dilCfg =
      (1u << 17) | (1u << 15) | (1u << 14) | (1u << 13) | (1u << 12) |
      (1u << 11) | (1u << 10) | (1u << 9)  | (1u << 8)  |
      ((fieldOrder & 1u) << 5) | (dilMode & 0x0fu);
  wr32(gIep, kRegDilConfig0, dilCfg);
  wr32(gIep, kRegTimeoutCfg, 0x83ffffffu);

  wr32(gIep, kRegSrcCurY,  curY);
  wr32(gIep, kRegSrcCurUv, curY + yBytes);
  wr32(gIep, kRegSrcCurV,  curY + yBytes);
  wr32(gIep, kRegSrcNxtY,  nxtY);
  wr32(gIep, kRegSrcNxtUv, nxtY + yBytes);
  wr32(gIep, kRegSrcNxtV,  nxtY + yBytes);
  wr32(gIep, kRegSrcPreY,  preY);
  wr32(gIep, kRegSrcPreUv, preY + yBytes);
  wr32(gIep, kRegSrcPreV,  preY + yBytes);

  wr32(gIep, kRegSrcMd,   mdPa);
  wr32(gIep, kRegSrcMv,   mvPa);
  wr32(gIep, kRegDstMd,   mdPa);
  wr32(gIep, kRegDstMv,   mvPa);
  wr32(gIep, kRegRoiAddr, roiPa);

  wr32(gIep, kRegDstTopY, topY);
  wr32(gIep, kRegDstTopC, topY + yBytes);
  wr32(gIep, kRegDstBotY, botY);
  wr32(gIep, kRegDstBotC, botY + yBytes);

  wr32(gIep, kRegMdConfig0, (1u << 8) | (6u << 4) | 4u); // theta=1, r=6, lambda=4
  wr32(gIep, kRegDectCfg0,  (60u << 24) | (60u << 16) | 30u);
  wr32(gIep, kRegOsdLimCfg, 0u);
  wr32(gIep, kRegOsdLimArea + 0u, 0u);
  wr32(gIep, kRegOsdLimArea + 4u, 0u);
  wr32(gIep, kRegOsdCfg0, (2u << 16) | 20u);
  for (uint32_t i = 0; i < 8u; ++i) wr32(gIep, kRegOsdArea0 + i * 4u, 0u);

  wr32(gIep, kRegMeConfig0, (20u << 16) | (4u << 12) | (4u << 8) | (10u << 4) | 5u);
  wr32(gIep, kRegMeLimCfg,  (27u << 8) | ((~28u + 1u) & 0x3fu));
  wr32(gIep, kRegMvTru0 + 0u, 0u);
  wr32(gIep, kRegMvTru0 + 4u, 0u);
  wr32(gIep, kRegEediCfg0, (eediThr0 ? eediThr0 : 12u) & 0x1fu);
  wr32(gIep, kRegBleCfg0,  1u);
  wr32(gIep, kRegCombCfg0, (16u << 16) | (4u << 8) | 0xffu);
  for (uint32_t i = 0; i < 16u; ++i) wr32(gIep, kRegMtnTab0 + i * 4u, kDefaultMtnTab[i]);

  wr32(gIep, kRegIntClr, 0xffffffffu);
  wr32(gIep, kRegIntEn,  0x33u); // FRM_DONE | OSD_MAX | BUS_ERROR | TIMEOUT
  wr32(gIepMmu, 0x08u, 4u);      // ZAP_CACHE TLB flush
  dsb();
  wr32(gIep, kRegFrmStart, 1u);

  const uint64_t dl = nowUs() + timeoutUs;
  uint32_t sts = 0u;
  while (nowUs() <= dl) {
    sts = rd32(gIep, kRegIntSts);
    if ((sts & 0x31u) != 0u) break;
  }
  wr32(gIep, kRegIntClr, 0xffffffffu);
  if (outIrq) *outIrq = sts;
  if ((sts & 0x30u) != 0u || (sts & 1u) == 0u) {
    iepSoftResetLocked();
    (void)initIepIommuLocked();
    return false;
  }
  return true;
}

bool ensureHardwareInitializedLocked() {
  if (gHwInitDone) return (gReady != 0u);
  gHwInitDone = 1u;

  if (!gCru) gCru = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kCruPhys, kMmioPageSize, kIOMapInhibitCache));
  if (!gPmu) gPmu = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kPmuPhys, kMmioPageSize, kIOMapInhibitCache));
  if (!gIep) {
    gIep = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kIepPhys, kMmioPageSize, kIOMapInhibitCache));
    if (gIep) gIepMmu = gIep + (0x0800u / 4u);
  }
  if (!gCru || !gPmu || !gIep || !gIepMmu || !gDmaVirt) return false;

  // Ensure PD_VDPU is powered (status bit 11 == 0 in PMU 0x180; honor rockchip,skip-pmu-idle-request)
  if ((rd32(gPmu, 0x180u) & (1u << 11u)) != 0u) {
    wr32(gPmu, 0x14cu, (1u << (11u + 16u)));
    IODelay(50);
  }
  // Ungate HCLK_VDPU_ROOT + ACLK_VDPU_LOW_ROOT + VDPU BIU in CLKGATE_CON44 (0x08b0)
  wr32(gCru, 0x08b0u, 0x00740000u);
  wr32(gCru, 0x0ab0u, 0x00700000u);
  // CLK_IEP2P0_CORE = GPLL(mux=0) / 2(div=1) = 594 MHz in CLKSEL_CON99 (0x048c bits 12 & 11:7)
  wr32(gCru, 0x048cu, ((0x3fu << 7u) << 16u) | (1u << 7u));
  // Ungate HCLK_IEP2P0(4), ACLK_IEP2P0(5), CLK_IEP2P0_CORE(6) in CLKGATE_CON45 (0x08b4)
  wr32(gCru, 0x08b4u, (0x70u << 16u));
  // Deassert SRST_H_IEP2P0(4), SRST_A_IEP2P0(5), SRST_IEP2P0_CORE(6) in SOFTRST_CON45 (0x0ab4)
  wr32(gCru, 0x0ab4u, (0x70u << 16u));
  IODelay(20);

  wcFill32(gDmaVirt + kOffRoi, 0u, kDmaPhysSize - kOffRoi);
  iepSoftResetLocked();
  gMmuStatus = initIepIommuLocked();
  if ((gMmuStatus & 1u) == 0u) return false;
  gReady = 1u;

  // 3-mode 64x64 hardware self-test: BYPASS (bit 0), I1O1T EEDI (bit 1), I5O2 MEMC (bit 2)
  uint32_t pass = 0u;
  volatile uint32_t *cur = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffSrcCur);
  volatile uint32_t *top = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffDstTop);
  volatile uint32_t *bot = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffDstBot);

  wcFill32(gDmaVirt + kOffSrcCur, 0x5a5a5a5au, 64u * 64u * 3u / 2u);
  wcFill32(gDmaVirt + kOffDstTop, 0u,          64u * 64u * 3u / 2u);
  if (runIepPassLocked(FIREFLY_IEP_DIL_BYPASS, 0u, 64u, 64u, 12u, 25000u, nullptr) &&
      top[0] == 0x5a5a5a5au && top[1535] == 0x5a5a5a5au) {
    pass |= 1u;
  }

  for (uint32_t y = 0; y < 64u; ++y) {
    const uint32_t v = ((y & 1u) == 0u) ? 0xc0c0c0c0u : 0x20202020u;
    for (uint32_t w4 = 0; w4 < 16u; ++w4) cur[y * 16u + w4] = v;
  }
  wcFill32(gDmaVirt + kOffSrcCur + 4096u, 0x80808080u, 2048u);
  wcFill32(gDmaVirt + kOffDstTop, 0u, 6144u);
  if (runIepPassLocked(FIREFLY_IEP_DIL_I1O1T, 0u, 64u, 64u, 12u, 25000u, nullptr) &&
      top[0] == 0xc0c0c0c0u && (top[16] & 0xffu) >= 0xb8u) {
    pass |= 2u;
  }

  wcFill32(gDmaVirt + kOffSrcNxt, 0xc0c0c0c0u, 4096u);
  wcFill32(gDmaVirt + kOffSrcNxt + 4096u, 0x80808080u, 2048u);
  wcFill32(gDmaVirt + kOffSrcPre, 0xc0c0c0c0u, 4096u);
  wcFill32(gDmaVirt + kOffSrcPre + 4096u, 0x80808080u, 2048u);
  wcFill32(gDmaVirt + kOffDstTop, 0u, 6144u);
  wcFill32(gDmaVirt + kOffDstBot, 0u, 6144u);
  if (runIepPassLocked(FIREFLY_IEP_DIL_I5O2, 0u, 64u, 64u, 12u, 25000u, nullptr) &&
      top[0] != 0u && bot[0] != 0u) {
    pass |= 4u;
  }

  gBootPassMask = pass;
  printf(kIepStr0,
         gClkMhz, gMmuStatus, gBootPassMask, rd32(gIep, kRegDbgFrmCnt), gDevMajor);
  return true;
}

int rkiepOpenClose(dev_t, int, int, struct proc *) { return 0; }
int rkiepStubStop(void *, int) { return 0; }
int rkiepStubReset(int) { return 0; }
int rkiepStubSelect(dev_t, int, void *, struct proc *) { return 1; }
int rkiepStubMmap(dev_t, int64_t off, int prot) { if (gMutex) { IOLockLock(gMutex); (void)ensureHardwareInitializedLocked(); IOLockUnlock(gMutex); } return firefly_cdev_mmap_slot(6u, off, prot); }
void rkiepStubStrategy(void *) {}

int rkiepWrite(dev_t, struct uio *uio, int) {
  if (!gMutex || !gHeapIn || !uio) return 6;
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0 || static_cast<uint64_t>(resid) > kInHeapCap) return 22;
  IOLockLock(gMutex);
  const int err = uiomove(reinterpret_cast<char *>(gHeapIn), static_cast<int>(resid), uio);
  if (err == 0) gStagedInLen = static_cast<uint32_t>(resid);
  IOLockUnlock(gMutex);
  if (err == 0) firefly_cdev_sync_slot(6u);
  return err;
}

int rkiepRead(dev_t, struct uio *uio, int) {
  if (!gMutex || !gHeapOut || !uio) return 6;
  IOLockLock(gMutex);
  if (gStagedOutLen == 0u) {
    (void)ensureHardwareInitializedLocked();
    IOLockUnlock(gMutex);
    char kbuf[640];
    unsigned long len = firefly_iep_format(kbuf, sizeof(kbuf) - 2u);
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
  const int err = uiomove(reinterpret_cast<char *>(gHeapOut + off), static_cast<int>(want), uio);
  IOLockUnlock(gMutex);
  return err;
}

int rkiepIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gMutex || !data) return 22;

  if (cmd == FIREFLY_IEP_IOC_INFO) {
    IOLockLock(gMutex);
    (void)ensureHardwareInitializedLocked();
    auto *info = reinterpret_cast<FireflyIepInfo *>(data);
    info->magic            = FIREFLY_IEP_MAGIC;
    info->ready            = gReady;
    info->mmu_status       = gMmuStatus;
    info->clk_mhz          = gClkMhz;
    info->boot_pass_mask   = gBootPassMask;
    info->hw_frm_cnt       = gIep ? rd32(gIep, kRegDbgFrmCnt) : 0u;
    info->dma_phys_base    = gDmaPhysBase;
    info->dma_phys_size    = kDmaPhysSize;
    info->total_jobs       = __atomic_load_n(&gTotalJobs, __ATOMIC_RELAXED);
    info->last_bypass_mpix = gLastBypassMpix;
    info->last_eedi_mpix   = gLastEediMpix;
    info->last_memc_mpix   = gLastMemcMpix;
    IOLockUnlock(gMutex);
    return 0;
  }

  if (cmd == FIREFLY_IEP_IOC_PROCESS) {
    IOLockLock(gMutex);
    if (!ensureHardwareInitializedLocked()) { IOLockUnlock(gMutex); return 6; }
    auto *req = reinterpret_cast<FireflyIepProcReq *>(data);
    uint32_t w = req->width ? req->width : 256u;
    uint32_t h = req->height ? req->height : 256u;
    w &= ~15u; h &= ~3u;
    if (w < 64u || h < 64u || (w * h * 3u) / 2u > kFrameCap) { IOLockUnlock(gMutex); return 22; }
    const uint32_t nv12Bytes = (w * h * 3u) / 2u;

    if (gStagedInLen >= nv12Bytes) {
      wcCopy32(gDmaVirt + kOffSrcCur, gHeapIn, nv12Bytes);
      if (gStagedInLen >= nv12Bytes * 3u) {
        wcCopy32(gDmaVirt + kOffSrcNxt, gHeapIn + nv12Bytes,      nv12Bytes);
        wcCopy32(gDmaVirt + kOffSrcPre, gHeapIn + nv12Bytes * 2u, nv12Bytes);
      } else {
        wcCopy32(gDmaVirt + kOffSrcNxt, gHeapIn, nv12Bytes);
        wcCopy32(gDmaVirt + kOffSrcPre, gHeapIn, nv12Bytes);
      }
    }
    wcFill32(gDmaVirt + kOffDstTop, 0u, nv12Bytes);
    wcFill32(gDmaVirt + kOffDstBot, 0u, nv12Bytes);

    uint32_t irq = 0u;
    const uint64_t t0 = nowUs();
    const bool ok = runIepPassLocked(req->dil_mode, req->field_order, w, h, req->eedi_thr0, 50000u, &irq);
    const uint64_t dt = nowUs() - t0;

    req->width      = w;
    req->height     = h;
    req->irq_status = irq;
    req->elapsed_us = (dt > 0ULL) ? static_cast<uint32_t>(dt) : 1u;
    if (ok) {
      req->out_comb_cnt  = rd32(gIep, kRegRoCombCnt) & 0xffffu;
      req->ff_gradt_tcnt = rd32(gIep, kRegRoGradTcnt);
      req->ff_gradt_bcnt = rd32(gIep, kRegRoGradBcnt);
      req->pd_tcnt       = rd32(gIep, kRegRoPdTcnt);
      req->pd_bcnt       = rd32(gIep, kRegRoPdBcnt);
      uint32_t mvSum = 0u, mvZero = 0u, mvPeakIdx = 0u, mvPeakVal = 0u;
      for (uint32_t b = 0; b < 28u; ++b) {
        const uint32_t r = rd32(gIep, kRegRoMvHist0 + b * 4u);
        const uint32_t ev = r & 0xffffu;
        const uint32_t od = r >> 16;
        const uint32_t idx0 = b * 2u;
        const uint32_t idx1 = b * 2u + 1u;
        mvSum += ev + od;
        if (idx0 == 28u) mvZero = ev;
        if (ev > mvPeakVal) { mvPeakVal = ev; mvPeakIdx = idx0; }
        if (od > mvPeakVal) { mvPeakVal = od; mvPeakIdx = idx1; }
      }
      req->mv_hist_sum = mvSum;
      req->mv_zero_bin = mvZero;
      req->mv_peak_bin = mvPeakIdx;

      if (req->dil_mode == FIREFLY_IEP_DIL_I5O2 || req->dil_mode == FIREFLY_IEP_DIL_I2O2) {
        wcCopy32(gHeapOut,             gDmaVirt + kOffDstTop, nv12Bytes);
        wcCopy32(gHeapOut + nv12Bytes, gDmaVirt + kOffDstBot, nv12Bytes);
        gStagedOutLen  = nv12Bytes * 2u;
        req->out_bytes = nv12Bytes * 2u;
      } else if (req->dil_mode == FIREFLY_IEP_DIL_I1O1B || req->dil_mode == FIREFLY_IEP_DIL_I5O1B) {
        wcCopy32(gHeapOut, gDmaVirt + kOffDstBot, nv12Bytes);
        gStagedOutLen  = nv12Bytes;
        req->out_bytes = nv12Bytes;
      } else {
        wcCopy32(gHeapOut, gDmaVirt + kOffDstTop, nv12Bytes);
        gStagedOutLen  = nv12Bytes;
        req->out_bytes = nv12Bytes;
      }
      __atomic_fetch_add(&gTotalJobs, 1u, __ATOMIC_RELAXED);
    }
    IOLockUnlock(gMutex);
    return ok ? 0 : 5;
  }

  if (cmd == FIREFLY_IEP_IOC_BENCH) {
    IOLockLock(gMutex);
    if (!ensureHardwareInitializedLocked()) { IOLockUnlock(gMutex); return 6; }
    auto *req = reinterpret_cast<FireflyIepBenchReq *>(data);
    uint32_t w = req->width ? req->width : 256u;
    uint32_t h = req->height ? req->height : 256u;
    w &= ~15u; h &= ~3u;
    if (w < 64u || h < 64u || (w * h * 3u) / 2u > kFrameCap) { w = 256u; h = 256u; }
    uint32_t iters = req->iterations ? req->iterations : 512u;
    if (iters > 2048u) iters = 2048u;
    const uint32_t mode = req->dil_mode ? req->dil_mode : FIREFLY_IEP_DIL_I1O1T;

    uint32_t errs = 0u;
    const uint64_t t0 = nowUs();
    for (uint32_t i = 0; i < iters; ++i) {
      if (!runIepPassLocked(mode, 0u, w, h, 12u, 30000u, nullptr)) ++errs;
    }
    const uint64_t dt = nowUs() - t0;
    const uint32_t wallUs = (dt > 0ULL) ? static_cast<uint32_t>(dt) : 1u;

    const bool dualOut = (mode == FIREFLY_IEP_DIL_I5O2 || mode == FIREFLY_IEP_DIL_I2O2);
    const uint64_t outFrames = static_cast<uint64_t>(iters) * (dualOut ? 2ULL : 1ULL);
    const uint64_t totPix    = outFrames * static_cast<uint64_t>(w) * static_cast<uint64_t>(h);
    const uint64_t nv12B     = (static_cast<uint64_t>(w) * static_cast<uint64_t>(h) * 3ULL) / 2ULL;
    const uint64_t bpf       = (mode == FIREFLY_IEP_DIL_I5O2) ? (nv12B * 5ULL) : (nv12B * 2ULL);
    const uint64_t totBytes  = bpf * static_cast<uint64_t>(iters);
    const uint32_t mpix      = static_cast<uint32_t>(totPix / wallUs);
    const uint32_t mbs       = static_cast<uint32_t>((totBytes * 1000000ULL) / (static_cast<uint64_t>(wallUs) * 1048576ULL));

    if (errs == 0u) {
      if (mode == FIREFLY_IEP_DIL_BYPASS)     gLastBypassMpix = mpix;
      else if (mode == FIREFLY_IEP_DIL_I1O1T) gLastEediMpix   = mpix;
      else if (mode == FIREFLY_IEP_DIL_I5O2)  gLastMemcMpix   = mpix;
      __atomic_fetch_add(&gTotalJobs, iters, __ATOMIC_RELAXED);
    }
    req->width        = w;
    req->height       = h;
    req->iterations   = iters;
    req->elapsed_us   = wallUs;
    req->errors       = errs;
    req->mpix_s       = (errs == 0u) ? mpix : 0u;
    req->bw_mbs       = (errs == 0u) ? mbs  : 0u;
    req->out_frames   = (errs == 0u) ? outFrames : 0ULL;
    req->total_pixels = (errs == 0u) ? totPix    : 0ULL;
    req->total_bytes  = (errs == 0u) ? totBytes  : 0ULL;
    IOLockUnlock(gMutex);
    return (errs == 0u) ? 0 : 5;
  }

  return 25;
}

const struct cdevsw __attribute__((section("__DATA_CONST,__const"))) gRkiepCdevsw = {
  rkiepOpenClose, rkiepOpenClose, rkiepRead, rkiepWrite,
  rkiepIoctl, rkiepStubStop, rkiepStubReset, nullptr,
  rkiepStubSelect, rkiepStubMmap, rkiepStubStrategy, nullptr, nullptr, 0
};

void iepInitMain(void *, wait_result_t) {
  IOSleep(5000);
  gMutex   = IOLockAlloc();
  gHeapIn  = static_cast<uint8_t *>(IOMalloc(kInHeapCap));
  gHeapOut = static_cast<uint8_t *>(IOMalloc(kOutHeapCap));
  gDmaVirt = firefly_alloc_low4g_dma(kDmaPhysSize, 0x000000ffffe00000ULL, &gDmaPhysBase);
  if (!gMutex || !gHeapIn || !gHeapOut || !gDmaVirt) {
    printf(kIepStr1);
    thread_terminate(current_thread());
    return;
  }
  for (size_t z = 0; z < kInHeapCap / 8u; ++z)  reinterpret_cast<uint64_t *>(gHeapIn)[z]  = 0ULL;
  for (size_t z = 0; z < kOutHeapCap / 8u; ++z) reinterpret_cast<uint64_t *>(gHeapOut)[z] = 0ULL;
  firefly_iep_register_dev();
  printf(kIepStr2, gDevMajor);
  thread_terminate(current_thread());
}

} // namespace

extern "C" void firefly_iep_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  int major = cdevsw_add(-30, &gRkiepCdevsw);
  if (major < 0) major = cdevsw_add(-1, &gRkiepCdevsw);
  if (major >= 0) {
    gDevMajor = major;
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kIepStr3);
  }
}

extern "C" void firefly_iep_start(void) {
  static bool started = false;
  if (started) return;
  unsigned disable = 0;
  if (PE_parse_boot_argn(kIepStr4, &disable, sizeof(disable)) && disable == 1) return;
  started = true;
  thread_t t = nullptr;
  if (kernel_thread_start(iepInitMain, nullptr, &t) == KERN_SUCCESS && t) {
    thread_set_thread_name(t, kIepStr5);
    thread_deallocate(t);
  }
}

extern "C" unsigned long firefly_iep_format(char *buf, unsigned long cap) {
  if (!buf || cap < 64u) return 0u;
  const uint32_t fcnt = (gReady && gIep) ? rd32(gIep, kRegDbgFrmCnt) : 0u;
  int n = snprintf(
      buf, cap,
      kIepStr6,
      gReady, gClkMhz, gMmuStatus, gBootPassMask, fcnt,
      __atomic_load_n(&gTotalJobs, __ATOMIC_RELAXED),
      gLastBypassMpix, gLastEediMpix, gLastMemcMpix);
  if (n < 0) return 0u;
  return static_cast<unsigned long>(n) < cap ? static_cast<unsigned long>(n) : (cap - 1u);
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// Rk3588Rga2: Native macOS Sequoia 15.8.3 RK3588S RGA2 2D Hardware Compositor/Rotator/CSC
//             (rga@fdb80000) & 24 MHz 64-Bit Crystal Bus Timer (timer@feae0000)
//   1. Lazy on-demand ioctl bring-up (0 MMIO touches before firefly-adbd online)
//   2. Maps <4 GiB 1 MiB DMA carveout (0x30b00000..0x30bfffff) & MMIO on kernel_map
//      via IOMemoryDescriptor::withPhysicalAddress (0 bytes consumed from g_io_map)
//   3. Drives RGA2 in direct <4 GiB physical Master Command-Queue mode (up to 1,024
//      chained 128-byte hardware tasks per doorbell): solid RECTANGLE_FILL, 0/90/180/270
//      orthogonal rotation, 2-surface Porter-Duff SRC_OVER premultiplied alpha blend,
//      and full-range BT.601 / BT.709 NV12 -> BGRA8888 CSC
//   4. Drives rktimer@feae0000 (24 MHz crystal-locked 64-bit free-running counter, IRQ masked)

#include "Rk3588Rga2.h"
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
extern "C" unsigned long firefly_rga2_format(char *buf, unsigned long cap);

namespace {
const char __attribute__((section("__DATA_CONST,__const"))) kRga2Str0[] = "rk3588-rga2: RGA2 @ 0xfdb80000 ver=0x%x(%u.%u) clk=%uMHz pass=0x%x rktimer=%uHz\n";
const char __attribute__((section("__DATA_CONST,__const"))) kRga2Str1[] = "rk3588-rga2: failed to allocate staging buffers or map 0x30b00000 carveout\n";
const char __attribute__((section("__DATA_CONST,__const"))) kRga2Str2[] = "rk3588-rga2: /dev/rkrga2 registered (major=%d, lazy RGA2 + 24MHz RKTIMER armed)\n";
const char __attribute__((section("__DATA_CONST,__const"))) kRga2Str3[] = "rkrga2";
const char __attribute__((section("__DATA_CONST,__const"))) kRga2Str4[] = "firefly-no-rga2";
const char __attribute__((section("__DATA_CONST,__const"))) kRga2Str5[] = "rk3588-rga2-init";
const char __attribute__((section("__DATA_CONST,__const"))) kRga2Str6[] = "ready=%u version=0x%x(%u.%u) freq_mhz=%u boot_pass=0x%x timer_ready=%u timer_hz=%u timer_ticks=%llu total_ops=%u mpix_s=[fill:%u,blit:%u,blend:%u,csc:%u]";

constexpr uint64_t kCruPhys      = 0xfd7c0000ULL;
constexpr uint64_t kPmuPhys      = 0xfd8d8000ULL;
constexpr uint64_t kRga2Phys     = 0xfdb80000ULL;
constexpr uint64_t kTimerPhys    = 0xfeae0000ULL;
constexpr uint32_t kMmioPageSize = 0x00004000u;

// Dedicated <4 GiB 1 MiB DMA carveout: 0x30b00000..0x30bfffff
constexpr uint32_t kDmaPhysSize  = 0x00100000u;

extern "C" uint8_t *firefly_alloc_low4g_dma(uint32_t bytes, uint64_t prefMask, uint32_t *outPhys);
uint32_t gDmaPhysBase = 0u;
//   0x000000..0x01ffff (128 KiB): 1,024 x 128 B Master-Mode RGA2 command slots
constexpr uint32_t kOffCmdRing   = 0x000000u;
constexpr uint32_t kMaxChainCmds = 1024u;
constexpr uint32_t kCmdSlotBytes = 128u;
//   0x020000..0x05ffff (256 KiB): SRC0 buffer (RGBA or NV12 Y+UV)
constexpr uint32_t kOffSrc0      = 0x020000u;
constexpr uint32_t kSurfCap      = 0x040000u;
//   0x060000..0x09ffff (256 KiB): SRC1 background buffer (for 2-surface SRC_OVER)
constexpr uint32_t kOffSrc1      = 0x060000u;
//   0x0a0000..0x0dffff (256 KiB): DST output buffer
constexpr uint32_t kOffDst       = 0x0a0000u;

// RGA2 system registers (0xfdb80000)
constexpr uint32_t kRegSysCtrl   = 0x000u;
constexpr uint32_t kRegCmdCtrl   = 0x004u;
constexpr uint32_t kRegCmdBase   = 0x008u;
constexpr uint32_t kRegInt       = 0x010u;
constexpr uint32_t kRegMmuCtrl0  = 0x014u;
constexpr uint32_t kRegVersion   = 0x028u;

// RGA2 command word indices ((0x100..0x17c - 0x100) >> 2)
constexpr uint32_t kWModeCtrl    = (0x00u >> 2);
constexpr uint32_t kWSrcInfo     = (0x04u >> 2);
constexpr uint32_t kWSrcBase0    = (0x08u >> 2);
constexpr uint32_t kWSrcBase1    = (0x0cu >> 2);
constexpr uint32_t kWSrcBase2    = (0x10u >> 2);
constexpr uint32_t kWSrc1Base    = (0x14u >> 2);
constexpr uint32_t kWSrcVirInfo  = (0x18u >> 2);
constexpr uint32_t kWSrcActInfo  = (0x1cu >> 2);
constexpr uint32_t kWSrcFgColor  = (0x2cu >> 2);
constexpr uint32_t kWDstInfo     = (0x38u >> 2);
constexpr uint32_t kWDstBase0    = (0x3cu >> 2);
constexpr uint32_t kWDstVirInfo  = (0x48u >> 2);
constexpr uint32_t kWDstActInfo  = (0x4cu >> 2);
constexpr uint32_t kWAlphaCtrl0  = (0x50u >> 2);
constexpr uint32_t kWAlphaCtrl1  = (0x54u >> 2);
constexpr uint32_t kWMmuCtrl1    = (0x6cu >> 2);
constexpr uint32_t kWSrc1ActSize = (0x7cu >> 2);

// RKTIMER registers (0xfeae0000, rockchip,rk3288-timer compatible)
constexpr uint32_t kTmrLoad0     = 0x00u;
constexpr uint32_t kTmrLoad1     = 0x04u;
constexpr uint32_t kTmrVal0      = 0x08u;
constexpr uint32_t kTmrVal1      = 0x0cu;
constexpr uint32_t kTmrCtrl      = 0x10u;
constexpr uint32_t kTmrIntSt     = 0x18u;

volatile uint32_t *gCru   = nullptr;
volatile uint32_t *gPmu   = nullptr;
volatile uint32_t *gRga2  = nullptr;
volatile uint32_t *gTimer = nullptr;
uint8_t *gDmaVirt  = nullptr;
uint8_t *gHeapIn   = nullptr; // 512 KiB (holds SRC0 + optional SRC1)
uint8_t *gHeapOut  = nullptr; // 256 KiB
IOLock  *gMutex    = nullptr;

volatile uint32_t gHwInitDone    = 0;
volatile uint32_t gReady         = 0;
volatile uint32_t gHwVersion     = 0;
volatile uint32_t gVerMajor      = 0;
volatile uint32_t gVerMinor      = 0;
volatile uint32_t gFreqMhz       = 594;
volatile uint32_t gBootPassMask  = 0;
volatile uint32_t gTimerReady    = 0;
volatile uint32_t gTimerCountsUp = 1;
volatile uint32_t gTimerHz       = 0;
volatile uint32_t gStagedInLen   = 0;
volatile uint32_t gStagedOutLen  = 0;
volatile uint32_t gTotalOps      = 0;
volatile uint32_t gLastFillMpix  = 0;
volatile uint32_t gLastBlitMpix  = 0;
volatile uint32_t gLastBlendMpix = 0;
volatile uint32_t gLastCscMpix   = 0;
volatile int      gDevMajor      = -1;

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

uint64_t readRawTimer64() {
  if (!gTimer) return 0ULL;
  uint32_t hi1 = rd32(gTimer, kTmrVal1);
  uint32_t lo  = rd32(gTimer, kTmrVal0);
  uint32_t hi2 = rd32(gTimer, kTmrVal1);
  if (hi1 != hi2) lo = rd32(gTimer, kTmrVal0);
  return (static_cast<uint64_t>(hi2) << 32) | lo;
}

uint64_t readMonotonicTimerTicks() {
  if (!gTimerReady) return 0ULL;
  const uint64_t raw = readRawTimer64();
  return gTimerCountsUp ? raw : (~raw);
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

void buildRga2Cmd(volatile uint32_t *cmd, uint32_t op, uint32_t w, uint32_t h,
                  uint32_t src0Pa, uint32_t src1Pa, uint32_t dstPa,
                  uint32_t rotDeg, uint32_t fillColor, uint32_t cscFull) {
  for (uint32_t i = 0; i < 32u; ++i) cmd[i] = 0u;
  cmd[kWMmuCtrl1] = 0u; // Direct <4 GiB physical AXI mode

  if (op == FIREFLY_RGA2_OP_FILL) {
    cmd[kWModeCtrl]   = (1u << 6) | 2u; // RGA_MODE_RENDER_RECTANGLE_FILL, solid
    cmd[kWSrcFgColor] = fillColor;
    cmd[kWDstInfo]    = 0u;             // ABGR8888 raw 32-bit word
    cmd[kWDstBase0]   = dstPa;
    cmd[kWDstVirInfo] = w;              // stride in 32-bit words
    cmd[kWDstActInfo] = (w - 1u) | ((h - 1u) << 16);
    return;
  }

  if (op == FIREFLY_RGA2_OP_NV12_CSC) {
    const uint32_t csc = cscFull ? 2u : 3u; // 2=BT601_R1 (full-range JFIF), 3=BT709_R0
    cmd[kWModeCtrl]   = (1u << 6) | 0u;     // BITBLT SRC_TO_DST
    cmd[kWSrcInfo]    = 10u | (csc << 8);   // RGA_COLOR_FMT_YUV420SP (10) + CSC
    cmd[kWSrcBase0]   = src0Pa;             // Y plane
    cmd[kWSrcBase1]   = src0Pa + w * h;     // UV interleaved plane
    cmd[kWSrcBase2]   = src0Pa + w * h;
    cmd[kWSrcVirInfo] = (w >> 2);           // Y stride in 32-bit words
    cmd[kWSrcActInfo] = (w - 1u) | ((h - 1u) << 16);
    cmd[kWDstInfo]    = 0u | (1u << 4);     // ABGR8888 + RB_SWAP(1) -> macOS BGRA8888
    cmd[kWDstBase0]   = dstPa;
    cmd[kWDstVirInfo] = w;
    cmd[kWDstActInfo] = (w - 1u) | ((h - 1u) << 16);
    return;
  }

  if (op == FIREFLY_RGA2_OP_BLEND) {
    // Two-surface premultiplied Porter-Duff SRC_OVER: SRC0 over SRC1 -> DST
    cmd[kWModeCtrl]    = (1u << 6) | (1u << 3) | 0u; // BITBLT SRC_SRC1_TO_DST
    cmd[kWSrcInfo]     = 0u;                         // ABGR8888
    cmd[kWSrcBase0]    = src0Pa;
    cmd[kWSrc1Base]    = src1Pa;
    cmd[kWSrcVirInfo]  = w;
    cmd[kWSrcActInfo]  = (w - 1u) | ((h - 1u) << 16);
    cmd[kWDstInfo]     = 0u;                         // dst=ABGR8888, src1=ABGR8888
    cmd[kWDstBase0]    = dstPa;
    cmd[kWDstVirInfo]  = w | (w << 16);              // dst_stride | (src1_stride << 16)
    cmd[kWDstActInfo]  = (w - 1u) | ((h - 1u) << 16);
    cmd[kWSrc1ActSize] = (w - 1u) | ((h - 1u) << 16);
    cmd[kWAlphaCtrl0]  = 0x000ffff1u;                // alpha_en=1, global_fading=0xff/0xff
    cmd[kWAlphaCtrl1]  = 0x050b142cu;                // premultiplied per-pixel SRC_OVER
    return;
  }

  // FIREFLY_RGA2_OP_BLIT_ROT (0 / 90 / 180 / 270 orthogonal rotation)
  uint32_t rotMode = 0u;
  if (rotDeg == 90u)       rotMode = 1u;
  else if (rotDeg == 180u) rotMode = 2u;
  else if (rotDeg == 270u) rotMode = 3u;
  const uint32_t dstW = (rotMode == 1u || rotMode == 3u) ? h : w;
  const uint32_t dstH = (rotMode == 1u || rotMode == 3u) ? w : h;
  const uint32_t dstStrideB = dstW * 4u;
  uint32_t dstCorner = dstPa;
  if (rotMode == 1u)      dstCorner = dstPa + (dstW - 1u) * 4u;                            // RT
  else if (rotMode == 2u) dstCorner = dstPa + (dstH - 1u) * dstStrideB + (dstW - 1u) * 4u; // RB
  else if (rotMode == 3u) dstCorner = dstPa + (dstH - 1u) * dstStrideB;                    // LB

  cmd[kWModeCtrl]   = (1u << 6) | 0u;
  cmd[kWSrcInfo]    = (rotMode << 10);
  cmd[kWSrcBase0]   = src0Pa;
  cmd[kWSrcVirInfo] = w;
  cmd[kWSrcActInfo] = (w - 1u) | ((h - 1u) << 16);
  cmd[kWDstInfo]    = 0u;
  cmd[kWDstBase0]   = dstCorner;
  cmd[kWDstVirInfo] = dstW;
  cmd[kWDstActInfo] = (dstW - 1u) | ((dstH - 1u) << 16);
}

bool executeRga2ChainLocked(uint32_t cmdBasePa, uint32_t taskCount, uint32_t timeoutUs, uint32_t *outIrq) {
  if (!gRga2 || taskCount == 0u || taskCount > kMaxChainCmds) return false;
  dsb();
  wr32(gRga2, kRegMmuCtrl0, 0u);
  wr32(gRga2, kRegInt, 0x0ff180f0u); // clear all pending/error flags
  wr32(gRga2, kRegCmdBase, cmdBasePa);
  // Master Mode (CMD_MODE=1, AUTO_CKG=1<<2, AUTO_RST=1<<5 -> 0x26)
  wr32(gRga2, kRegSysCtrl, 0x26u);
  wr32(gRga2, kRegInt, (1u << 10) | (1u << 8)); // ALL_CMD_DONE_INT_EN | ERROR_INT_EN
  const uint32_t cmdCtrl = (32u << 14) | (((taskCount - 1u) & 0x3ffu) << 3) | 1u;
  wr32(gRga2, kRegCmdCtrl, cmdCtrl);

  const uint64_t dl = nowUs() + timeoutUs;
  uint32_t intr = 0u;
  while (nowUs() <= dl) {
    intr = rd32(gRga2, kRegInt);
    if ((intr & 0x5u) != 0u) break;
  }
  wr32(gRga2, kRegInt, 0x0ff180f0u); // clear flags & mask
  dsb();
  if (outIrq) *outIrq = intr;
  return ((intr & 0x4u) != 0u) && ((intr & 0x1u) == 0u);
}

void initRkTimerLocked() {
  if (!gCru) return;
  if (!gTimer) gTimer = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kTimerPhys, kMmioPageSize, kIOMapInhibitCache));
  if (!gTimer) return;
  // Select 24 MHz xin24m root (CLKSEL_CON60 bit 2 = 0) & ungate PCLK_BUSTIMER0(12), ROOT(14), CLK_BUSTIMER0(15)
  wr32(gCru, 0x03f0u, (1u << (2u + 16u)));
  wr32(gCru, 0x083cu, (0xd000u << 16u));
  wr32(gCru, 0x0a3cu, (0x8000u << 16u));
  IODelay(5);
  wr32(gTimer, kTmrCtrl, 0u);
  wr32(gTimer, kTmrLoad0, 0xffffffffu);
  wr32(gTimer, kTmrLoad1, 0xffffffffu);
  wr32(gTimer, kTmrIntSt, 1u);
  wr32(gTimer, kTmrCtrl, 1u); // TIMER_ENABLE | FREE_RUNNING, IRQ masked!
  IODelay(10);
  const uint64_t t0 = nowUs();
  const uint64_t c0 = readRawTimer64();
  IODelay(500);
  const uint64_t c1 = readRawTimer64();
  const uint64_t dtUs = nowUs() - t0;
  if (c1 != c0 && dtUs > 0ULL) {
    gTimerCountsUp = (c1 > c0) ? 1u : 0u;
    const uint64_t dc = (c1 > c0) ? (c1 - c0) : (c0 - c1);
    gTimerHz = static_cast<uint32_t>((dc * 1000000ULL) / dtUs);
    gTimerReady = 1u;
  }
}

bool ensureHardwareInitializedLocked() {
  if (gHwInitDone) return (gReady != 0u);
  gHwInitDone = 1u;

  if (!gCru)  gCru  = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kCruPhys, kMmioPageSize, kIOMapInhibitCache));
  if (!gPmu)  gPmu  = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kPmuPhys, kMmioPageSize, kIOMapInhibitCache));
  if (!gRga2) gRga2 = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kRga2Phys, kMmioPageSize, kIOMapInhibitCache));
  if (!gCru || !gPmu || !gRga2 || !gDmaVirt) return false;

  initRkTimerLocked();

  // Verify PD_VDPU is powered on (status bit 11 in PMU 0x180 == 0)
  if ((rd32(gPmu, 0x180u) & (1u << 11u)) != 0u) {
    wr32(gPmu, 0x14cu, (1u << (11u + 16u)));
    IODelay(50);
  }
  // Configure CLK_RGA2_CORE = GPLL (mux=0) / 2 (div=1) = 594 MHz in CLKSEL_CON(100) = 0x0490
  wr32(gCru, 0x0490u, (0x00ffu << 16u) | 0x01u);
  // Ungate HCLK_RGA2(7), ACLK_RGA2(8), CLK_RGA2_CORE(9) in CLKGATE_CON(45) = 0x08b4
  wr32(gCru, 0x08b4u, (0x0380u << 16u));
  // Deassert SRST_H_RGA2(7), SRST_A_RGA2(8), SRST_RGA2_CORE(9) in SOFTRST_CON(45) = 0x0ab4
  wr32(gCru, 0x0ab4u, (0x0380u << 16u));
  IODelay(20);

  gHwVersion = rd32(gRga2, kRegVersion);
  gVerMajor  = (gHwVersion >> 24) & 0xffu;
  gVerMinor  = (gHwVersion >> 20) & 0x0fu;
  if (gHwVersion == 0u || gHwVersion == 0xffffffffu) return false;
  gReady = 1u;

  // Run 4-part hardware self-test (64x64 FILL, 90-deg ROT, SRC_OVER BLEND, NV12 CSC)
  uint32_t pass = 0u;
  volatile uint32_t *cmd  = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffCmdRing);
  volatile uint32_t *src0 = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffSrc0);
  volatile uint32_t *dst  = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffDst);

  // Test 0: Solid Fill
  wcFill32(gDmaVirt + kOffDst, 0u, 64u * 64u * 4u);
  buildRga2Cmd(cmd, FIREFLY_RGA2_OP_FILL, 64u, 64u, 0u, 0u, gDmaPhysBase + kOffDst, 0u, 0xff112233u, 0u);
  if (executeRga2ChainLocked(gDmaPhysBase + kOffCmdRing, 1u, 20000u, nullptr) && dst[0] == 0xff112233u && dst[4095] == 0xff112233u) {
    pass |= 1u;
  }
  // Test 1: 90-deg Rotation
  for (uint32_t i = 0; i < 4096u; ++i) { src0[i] = 0xff000000u | i; dst[i] = 0u; }
  buildRga2Cmd(cmd, FIREFLY_RGA2_OP_BLIT_ROT, 64u, 64u, gDmaPhysBase + kOffSrc0, 0u, gDmaPhysBase + kOffDst, 90u, 0u, 0u);
  if (executeRga2ChainLocked(gDmaPhysBase + kOffCmdRing, 1u, 20000u, nullptr) && dst[63] == 0xff000000u) {
    pass |= 2u;
  }
  // Test 2: SRC_OVER Alpha Blend
  wcFill32(gDmaVirt + kOffSrc0, 0x80000080u, 64u * 64u * 4u); // 50% red premul
  wcFill32(gDmaVirt + kOffSrc1, 0xff00c800u, 64u * 64u * 4u); // opaque green
  wcFill32(gDmaVirt + kOffDst,  0u,          64u * 64u * 4u);
  buildRga2Cmd(cmd, FIREFLY_RGA2_OP_BLEND, 64u, 64u, gDmaPhysBase + kOffSrc0, gDmaPhysBase + kOffSrc1, gDmaPhysBase + kOffDst, 0u, 0u, 0u);
  if (executeRga2ChainLocked(gDmaPhysBase + kOffCmdRing, 1u, 20000u, nullptr) && (dst[0] >> 24) >= 0xfeu) {
    pass |= 4u;
  }
  // Test 3: NV12 -> BGRA8888 CSC
  wcFill32(gDmaVirt + kOffSrc0, 0x80808080u, 64u * 64u * 2u);
  wcFill32(gDmaVirt + kOffDst,  0u,          64u * 64u * 4u);
  buildRga2Cmd(cmd, FIREFLY_RGA2_OP_NV12_CSC, 64u, 64u, gDmaPhysBase + kOffSrc0, 0u, gDmaPhysBase + kOffDst, 0u, 0u, 1u);
  if (executeRga2ChainLocked(gDmaPhysBase + kOffCmdRing, 1u, 20000u, nullptr) && (dst[0] >> 24) == 0xffu) {
    pass |= 8u;
  }
  gBootPassMask = pass;
  printf(kRga2Str0,
         gHwVersion, gVerMajor, gVerMinor, gFreqMhz, gBootPassMask, gTimerHz);
  return true;
}

int rkrga2OpenClose(dev_t, int, int, struct proc *) { return 0; }
int rkrga2StubStop(void *, int) { return 0; }
int rkrga2StubReset(int) { return 0; }
int rkrga2StubSelect(dev_t, int, void *, struct proc *) { return 1; }
int rkrga2StubMmap(dev_t, int64_t off, int prot) { if (gMutex) { IOLockLock(gMutex); (void)ensureHardwareInitializedLocked(); IOLockUnlock(gMutex); } return firefly_cdev_mmap_slot(5u, off, prot); }
void rkrga2StubStrategy(void *) {}

int rkrga2Write(dev_t, struct uio *uio, int) {
  if (!gMutex || !gHeapIn) return 6;
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0 || static_cast<uint64_t>(resid) > (kSurfCap * 2u)) return 22;
  IOLockLock(gMutex);
  const int err = uiomove(reinterpret_cast<char *>(gHeapIn), static_cast<int>(resid), uio);
  if (err == 0) gStagedInLen = static_cast<uint32_t>(resid);
  IOLockUnlock(gMutex);
  if (err == 0) firefly_cdev_sync_slot(5u);
  return err;
}

int rkrga2Read(dev_t, struct uio *uio, int) {
  if (!gMutex || !gHeapOut) return 6;
  IOLockLock(gMutex);
  if (gStagedOutLen == 0u) {
    (void)ensureHardwareInitializedLocked();
    IOLockUnlock(gMutex);
    char kbuf[640];
    unsigned long len = firefly_rga2_format(kbuf, sizeof(kbuf) - 2u);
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

int rkrga2Ioctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gMutex || !data) return 22;

  if (cmd == FIREFLY_RGA2_IOC_INFO) {
    IOLockLock(gMutex);
    (void)ensureHardwareInitializedLocked();
    auto *info = reinterpret_cast<FireflyRga2Info *>(data);
    info->ready           = gReady;
    info->hw_version      = gHwVersion;
    info->ver_major       = gVerMajor;
    info->ver_minor       = gVerMinor;
    info->freq_mhz        = gFreqMhz;
    info->boot_pass_mask  = gBootPassMask;
    info->timer_ready     = gTimerReady;
    info->timer_hz        = gTimerHz;
    info->timer_ticks     = readMonotonicTimerTicks();
    info->dma_phys_base   = gDmaPhysBase;
    info->dma_phys_size   = kDmaPhysSize;
    info->total_ops       = __atomic_load_n(&gTotalOps, __ATOMIC_RELAXED);
    info->last_fill_mpix  = gLastFillMpix;
    info->last_blit_mpix  = gLastBlitMpix;
    info->last_blend_mpix = gLastBlendMpix;
    info->last_csc_mpix   = gLastCscMpix;
    IOLockUnlock(gMutex);
    return 0;
  }

  if (cmd == FIREFLY_RGA2_IOC_OP) {
    IOLockLock(gMutex);
    if (!ensureHardwareInitializedLocked()) { IOLockUnlock(gMutex); return 6; }
    auto *req = reinterpret_cast<FireflyRga2OpReq *>(data);
    uint32_t w = req->width ? req->width : 256u;
    uint32_t h = req->height ? req->height : 256u;
    if (w < 64u || h < 64u || w * h * 4u > kSurfCap) { IOLockUnlock(gMutex); return 22; }
    w &= ~15u; h &= ~15u;
    const uint32_t outBytes = w * h * 4u;

    if (req->op == FIREFLY_RGA2_OP_NV12_CSC) {
      const uint32_t nv12Bytes = (w * h * 3u) / 2u;
      if (gStagedInLen >= nv12Bytes) wcCopy32(gDmaVirt + kOffSrc0, gHeapIn, nv12Bytes);
    } else if (req->op == FIREFLY_RGA2_OP_BLEND) {
      if (gStagedInLen >= outBytes * 2u) {
        wcCopy32(gDmaVirt + kOffSrc0, gHeapIn, outBytes);
        wcCopy32(gDmaVirt + kOffSrc1, gHeapIn + outBytes, outBytes);
      }
    } else if (req->op == FIREFLY_RGA2_OP_BLIT_ROT) {
      if (gStagedInLen >= outBytes) wcCopy32(gDmaVirt + kOffSrc0, gHeapIn, outBytes);
    }
    wcFill32(gDmaVirt + kOffDst, 0u, outBytes);

    volatile uint32_t *cslot = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffCmdRing);
    buildRga2Cmd(cslot, req->op, w, h, gDmaPhysBase + kOffSrc0, gDmaPhysBase + kOffSrc1,
                 gDmaPhysBase + kOffDst, req->rotate_deg, req->fill_color, req->csc_full_range);
    uint32_t irq = 0u;
    const uint64_t tk0 = readMonotonicTimerTicks();
    const uint64_t t0  = nowUs();
    const bool ok = executeRga2ChainLocked(gDmaPhysBase + kOffCmdRing, 1u, 50000u, &irq);
    const uint64_t dt  = nowUs() - t0;
    const uint64_t dtk = readMonotonicTimerTicks() - tk0;

    req->width           = w;
    req->height          = h;
    req->elapsed_us      = (dt > 0ULL) ? static_cast<uint32_t>(dt) : 1u;
    req->timer_ticks_24m = static_cast<uint32_t>(dtk);
    req->irq_status      = irq;
    if (ok) {
      wcCopy32(gHeapOut, gDmaVirt + kOffDst, outBytes);
      gStagedOutLen  = outBytes;
      req->out_bytes = outBytes;
      __atomic_fetch_add(&gTotalOps, 1u, __ATOMIC_RELAXED);
    }
    IOLockUnlock(gMutex);
    return ok ? 0 : 5;
  }

  if (cmd == FIREFLY_RGA2_IOC_BENCH) {
    IOLockLock(gMutex);
    if (!ensureHardwareInitializedLocked()) { IOLockUnlock(gMutex); return 6; }
    auto *req = reinterpret_cast<FireflyRga2BenchReq *>(data);
    uint32_t w = req->width ? req->width : 256u;
    uint32_t h = req->height ? req->height : 256u;
    if (w < 64u || h < 64u || w * h * 4u > kSurfCap) { w = 256u; h = 256u; }
    w &= ~15u; h &= ~15u;
    uint32_t iters = req->iterations ? req->iterations : 512u;
    if (iters > kMaxChainCmds) iters = kMaxChainCmds;

    // Build 'iters' chained 128-byte Master-Mode commands in 0x30b00000..0x30b1ffff
    for (uint32_t i = 0; i < iters; ++i) {
      volatile uint32_t *cslot = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffCmdRing + i * kCmdSlotBytes);
      buildRga2Cmd(cslot, req->op, w, h, gDmaPhysBase + kOffSrc0, gDmaPhysBase + kOffSrc1,
                   gDmaPhysBase + kOffDst, 0u, 0xff336699u, 1u);
    }
    uint32_t irq = 0u;
    const uint64_t tk0 = readMonotonicTimerTicks();
    const uint64_t t0  = nowUs();
    const bool ok = executeRga2ChainLocked(gDmaPhysBase + kOffCmdRing, iters, 500000u, &irq);
    const uint64_t dt  = nowUs() - t0;
    const uint64_t dtk = readMonotonicTimerTicks() - tk0;
    const uint32_t wallUs = (dt > 0ULL) ? static_cast<uint32_t>(dt) : 1u;

    const uint64_t pix = static_cast<uint64_t>(w) * static_cast<uint64_t>(h) * static_cast<uint64_t>(iters);
    uint64_t bpf = static_cast<uint64_t>(w) * static_cast<uint64_t>(h) * 4ULL;
    if (req->op == FIREFLY_RGA2_OP_BLIT_ROT) bpf *= 2ULL;
    else if (req->op == FIREFLY_RGA2_OP_BLEND) bpf *= 3ULL;
    else if (req->op == FIREFLY_RGA2_OP_NV12_CSC) bpf = (static_cast<uint64_t>(w) * static_cast<uint64_t>(h) * 11ULL) / 2ULL;
    const uint64_t totB = bpf * static_cast<uint64_t>(iters);
    const uint32_t mpix = static_cast<uint32_t>(pix / wallUs);
    const uint32_t mbs  = static_cast<uint32_t>((totB * 1000000ULL) / (static_cast<uint64_t>(wallUs) * 1048576ULL));

    req->width           = w;
    req->height          = h;
    req->iterations      = iters;
    req->elapsed_us      = wallUs;
    req->timer_ticks_24m = static_cast<uint32_t>(dtk);
    req->total_pixels    = ok ? pix : 0ULL;
    req->total_bytes     = ok ? totB : 0ULL;
    req->mpix_s          = ok ? mpix : 0u;
    req->bw_mbs          = ok ? mbs : 0u;
    req->errors          = ok ? 0u : 1u;
    if (ok) {
      __atomic_fetch_add(&gTotalOps, iters, __ATOMIC_RELAXED);
      if (req->op == FIREFLY_RGA2_OP_FILL)          gLastFillMpix  = mpix;
      else if (req->op == FIREFLY_RGA2_OP_BLIT_ROT) gLastBlitMpix  = mpix;
      else if (req->op == FIREFLY_RGA2_OP_BLEND)    gLastBlendMpix = mpix;
      else if (req->op == FIREFLY_RGA2_OP_NV12_CSC) gLastCscMpix   = mpix;
    }
    IOLockUnlock(gMutex);
    return ok ? 0 : 5;
  }

  return 25;
}

const struct cdevsw __attribute__((section("__DATA_CONST,__const"))) gRkrga2Cdevsw = {
  rkrga2OpenClose, rkrga2OpenClose, rkrga2Read, rkrga2Write,
  rkrga2Ioctl, rkrga2StubStop, rkrga2StubReset, nullptr,
  rkrga2StubSelect, rkrga2StubMmap, rkrga2StubStrategy, nullptr, nullptr, 0
};

void rga2InitMain(void *, wait_result_t) {
  IOSleep(5000);
  gMutex   = IOLockAlloc();
  gHeapIn  = static_cast<uint8_t *>(IOMalloc(kSurfCap * 2u));
  gHeapOut = static_cast<uint8_t *>(IOMalloc(kSurfCap));
  gDmaVirt = firefly_alloc_low4g_dma(kDmaPhysSize, 0x000000fffffff000ULL, &gDmaPhysBase);
  if (!gMutex || !gHeapIn || !gHeapOut || !gDmaVirt) {
    printf(kRga2Str1);
    thread_terminate(current_thread());
    return;
  }
  for (size_t z = 0; z < (kSurfCap * 2u) / 8u; ++z) reinterpret_cast<uint64_t *>(gHeapIn)[z] = 0ULL;
  for (size_t z = 0; z < kSurfCap / 8u; ++z) reinterpret_cast<uint64_t *>(gHeapOut)[z] = 0ULL;
  firefly_rga2_register_dev();
  printf(kRga2Str2, gDevMajor);
  thread_terminate(current_thread());
}

} // namespace

extern "C" void firefly_rga2_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  int major = cdevsw_add(-29, &gRkrga2Cdevsw);
  if (major < 0) major = cdevsw_add(-1, &gRkrga2Cdevsw);
  if (major >= 0) {
    gDevMajor = major;
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kRga2Str3);
  }
}

extern "C" void firefly_rga2_start(void) {
  static bool started = false;
  if (started) return;
  unsigned disable = 0;
  if (PE_parse_boot_argn(kRga2Str4, &disable, sizeof(disable)) && disable == 1) return;
  started = true;
  thread_t t = nullptr;
  if (kernel_thread_start(rga2InitMain, nullptr, &t) == KERN_SUCCESS && t) {
    thread_set_thread_name(t, kRga2Str5);
    thread_deallocate(t);
  }
}

extern "C" unsigned long firefly_rga2_format(char *buf, unsigned long cap) {
  if (!buf || cap < 64u) return 0u;
  int n = snprintf(
      buf, cap,
      kRga2Str6,
      gReady, gHwVersion, gVerMajor, gVerMinor, gFreqMhz, gBootPassMask,
      gTimerReady, gTimerHz,
      static_cast<unsigned long long>(readMonotonicTimerTicks()),
      __atomic_load_n(&gTotalOps, __ATOMIC_RELAXED),
      gLastFillMpix, gLastBlitMpix, gLastBlendMpix, gLastCscMpix);
  if (n < 0) return 0u;
  return static_cast<unsigned long>(n) < cap ? static_cast<unsigned long>(n) : (cap - 1u);
}

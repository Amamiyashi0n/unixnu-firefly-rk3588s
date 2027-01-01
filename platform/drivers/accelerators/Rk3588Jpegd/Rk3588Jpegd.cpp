// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// Rk3588Jpegd: Native macOS Sequoia 15.8.3 RK3588S VDPU720 Hardware JPEG Decoder (jpegd@fdb90000)
//   1. Honors DT rockchip,skip-pmu-idle-request on active PD_VDPU & ungates/deasserts JPEG_DECODER CRU lines
//   2. Maps <4 GiB DMA carveout (0x30800000..0x308fffff) & MMIO on kernel_map via IOMemoryDescriptor (0 g_io_map bytes)
//   3. Programs jpegd_mmu @ 0xfdb90480 (rockchip,iommu-v2) with unconditional stall handshake
//   4. Parses baseline JFIF headers (SOF0/DQT/DHT/DRI/SOS), builds VDPU720 Q/Hmincode/Hvalue side-tables, and decodes to NV12
//   5. Exposes /dev/rkjpegd (write JFIF, ioctl INFO/DECODE/BENCH, read NV12) and sysctl debug.firefly_jpegd

#include "Rk3588Jpegd.h"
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
extern "C" size_t firefly_jpegd_format(char *buf, size_t cap);

namespace {

constexpr uint64_t kPmuPhys   = 0xfd8d8000ULL;
constexpr uint64_t kCruPhys   = 0xfd7c0000ULL;
constexpr uint64_t kJpegdPhys = 0xfdb90000ULL; // +0x000 = VDPU720 regs, +0x480 = jpegd_mmu

constexpr uint32_t kPmuRepair = 0x290u;

// Dedicated <4 GiB DMA carveout: 0x30800000..0x308fffff (1 MiB, DTE[194] maps 0x30800000..0x30bfffff)
constexpr uint32_t kJpegdDmaSize = 0x00100000u;

extern "C" uint8_t *firefly_alloc_low4g_dma(uint32_t bytes, uint64_t prefMask, uint32_t *outPhys);
uint32_t gDmaPhysBase = 0u;
constexpr uint32_t kOffIommuDt   = 0x000000u; // 4 KiB Directory Table (0x30800000)
constexpr uint32_t kOffIommuPt   = 0x001000u; // 4 KiB Page Table (0x30801000)
constexpr uint32_t kOffTableBuf  = 0x010000u; // 4 KiB 64B-aligned Q/H side-buffer (0x30810000)
constexpr uint32_t kOffStreamBuf = 0x020000u; // 256 KiB 16B-aligned input entropy stream (0x30820000)
constexpr uint32_t kStreamCap    = 0x040000u;
constexpr uint32_t kOffOutNv12   = 0x060000u; // 512 KiB 64B-aligned output NV12 frame (0x30860000)
constexpr uint32_t kOutNv12Cap   = 0x080000u;

// VDPU720 register offsets & masks (rkjpegd-vdpu720-regs.h)
constexpr uint32_t kRegVersion   = 0x000u;
constexpr uint32_t kRegInt       = 0x004u;
constexpr uint32_t kRegSys       = 0x008u;
constexpr uint32_t kRegPicSize   = 0x00cu;
constexpr uint32_t kRegPicFmt    = 0x010u;
constexpr uint32_t kRegHorStride = 0x014u;
constexpr uint32_t kRegYVstride  = 0x018u;
constexpr uint32_t kRegTblLen    = 0x01cu;
constexpr uint32_t kRegStrmLen   = 0x020u;
constexpr uint32_t kRegQtblBase  = 0x024u;
constexpr uint32_t kRegHminBase  = 0x028u;
constexpr uint32_t kRegHvalBase  = 0x02cu;
constexpr uint32_t kRegStrmBase  = 0x030u;
constexpr uint32_t kRegOutBase   = 0x034u;
constexpr uint32_t kRegStrmErr   = 0x038u;
constexpr uint32_t kRegClkGate   = 0x040u;
constexpr uint32_t kRegPerfCtrl  = 0x078u;
constexpr uint32_t kRegDbgErr    = 0x084u;
constexpr uint32_t kRegPerfRd    = 0x094u;
constexpr uint32_t kRegPerfWr    = 0x098u;
constexpr uint32_t kRegPerfCyc   = 0x09cu;

constexpr uint32_t kQtblOff      = 0u;
constexpr uint32_t kHminOff      = 384u; // 3 * 64 * 2
constexpr uint32_t kHvalOff      = 576u; // 384 + 2 * 96
constexpr uint32_t kTableBufBytes = 960u; // 576 + 2 * 192

const char __attribute__((section("__DATA_CONST,__const"))) kJpegdStrInit[] = "rk3588-jpegd: VDPU720 @ 0xfdb90000 ver=0x%x clk=%uMHz mmu=0x%x selftest=%s /dev/rkjpegd major=%d\n";
const char __attribute__((section("__DATA_CONST,__const"))) kJpegdStrPass[] = "PASS";
const char __attribute__((section("__DATA_CONST,__const"))) kJpegdStrWarn[] = "WARN";
const char __attribute__((section("__DATA_CONST,__const"))) kJpegdStrFail[] = "rk3588-jpegd: failed to allocate buffers or map DMA carveout\n";
const char __attribute__((section("__DATA_CONST,__const"))) kJpegdStrReg[]  = "rk3588-jpegd: /dev/rkjpegd registered (major=%d, lazy VDPU720 bring-up armed)\n";
const char __attribute__((section("__DATA_CONST,__const"))) kJpegdStrDev[]  = "rkjpegd";
const char __attribute__((section("__DATA_CONST,__const"))) kJpegdStrBoot[] = "firefly-no-jpegd";
const char __attribute__((section("__DATA_CONST,__const"))) kJpegdStrThr[]  = "rk3588-jpegd-init";
const char __attribute__((section("__DATA_CONST,__const"))) kJpegdStrFmt[]  = "ready=%u version=0x%x aclk_mhz=%u mmu_status=0x%x boot_pass=%u last_frame=%ux%u(mode=%u) axi_rd_b=%u axi_wr_b=%u hw_cycles=%u total_frames=%u last_fps=%u last_mpix_s=%u";

const uint8_t __attribute__((section("__DATA_CONST,__const"))) kZigzag[64] = {
   0,  1,  8, 16,  9,  2,  3, 10,
  17, 24, 32, 25, 18, 11,  4,  5,
  12, 19, 26, 33, 40, 48, 41, 34,
  27, 20, 13,  6,  7, 14, 21, 28,
  35, 42, 49, 56, 57, 50, 43, 36,
  29, 22, 15, 23, 30, 37, 44, 51,
  58, 59, 52, 45, 38, 31, 39, 46,
  53, 60, 61, 54, 47, 55, 62, 63
};

const uint8_t __attribute__((section("__DATA_CONST,__const"))) kStdLumaDcHt[28] = {
  0x00, 0x01, 0x05, 0x01, 0x01, 0x01, 0x01, 0x01,
  0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B
};

const uint8_t __attribute__((section("__DATA_CONST,__const"))) kStdChromaDcHt[28] = {
  0x00, 0x03, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01,
  0x01, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B
};

const uint8_t __attribute__((section("__DATA_CONST,__const"))) kStdLumaAcHt[178] = {
  0x00, 0x02, 0x01, 0x03, 0x03, 0x02, 0x04, 0x03, 0x05, 0x05, 0x04, 0x04,
  0x00, 0x00, 0x01, 0x7D, 0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12,
  0x21, 0x31, 0x41, 0x06, 0x13, 0x51, 0x61, 0x07, 0x22, 0x71, 0x14, 0x32,
  0x81, 0x91, 0xA1, 0x08, 0x23, 0x42, 0xB1, 0xC1, 0x15, 0x52, 0xD1, 0xF0,
  0x24, 0x33, 0x62, 0x72, 0x82, 0x09, 0x0A, 0x16, 0x17, 0x18, 0x19, 0x1A,
  0x25, 0x26, 0x27, 0x28, 0x29, 0x2A, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39,
  0x3A, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4A, 0x53, 0x54, 0x55,
  0x56, 0x57, 0x58, 0x59, 0x5A, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69,
  0x6A, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7A, 0x83, 0x84, 0x85,
  0x86, 0x87, 0x88, 0x89, 0x8A, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98,
  0x99, 0x9A, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7, 0xA8, 0xA9, 0xAA, 0xB2,
  0xB3, 0xB4, 0xB5, 0xB6, 0xB7, 0xB8, 0xB9, 0xBA, 0xC2, 0xC3, 0xC4, 0xC5,
  0xC6, 0xC7, 0xC8, 0xC9, 0xCA, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6, 0xD7, 0xD8,
  0xD9, 0xDA, 0xE1, 0xE2, 0xE3, 0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9, 0xEA,
  0xF1, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF8, 0xF9, 0xFA
};

const uint8_t __attribute__((section("__DATA_CONST,__const"))) kStdChromaAcHt[178] = {
  0x00, 0x02, 0x01, 0x02, 0x04, 0x04, 0x03, 0x04, 0x07, 0x05, 0x04, 0x04,
  0x00, 0x01, 0x02, 0x77, 0x00, 0x01, 0x02, 0x03, 0x11, 0x04, 0x05, 0x21,
  0x31, 0x06, 0x12, 0x41, 0x51, 0x07, 0x61, 0x71, 0x13, 0x22, 0x32, 0x81,
  0x08, 0x14, 0x42, 0x91, 0xA1, 0xB1, 0xC1, 0x09, 0x23, 0x33, 0x52, 0xF0,
  0x15, 0x62, 0x72, 0xD1, 0x0A, 0x16, 0x24, 0x34, 0xE1, 0x25, 0xF1, 0x17,
  0x18, 0x19, 0x1A, 0x26, 0x27, 0x28, 0x29, 0x2A, 0x35, 0x36, 0x37, 0x38,
  0x39, 0x3A, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4A, 0x53, 0x54,
  0x55, 0x56, 0x57, 0x58, 0x59, 0x5A, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68,
  0x69, 0x6A, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7A, 0x82, 0x83,
  0x84, 0x85, 0x86, 0x87, 0x88, 0x89, 0x8A, 0x92, 0x93, 0x94, 0x95, 0x96,
  0x97, 0x98, 0x99, 0x9A, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7, 0xA8, 0xA9,
  0xAA, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6, 0xB7, 0xB8, 0xB9, 0xBA, 0xC2, 0xC3,
  0xC4, 0xC5, 0xC6, 0xC7, 0xC8, 0xC9, 0xCA, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6,
  0xD7, 0xD8, 0xD9, 0xDA, 0xE2, 0xE3, 0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9,
  0xEA, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF8, 0xF9, 0xFA
};

volatile uint32_t *gPmu      = nullptr;
volatile uint32_t *gCru      = nullptr;
volatile uint32_t *gJpegd    = nullptr;
volatile uint32_t *gJpegdMmu = nullptr;
uint8_t *gDmaVirt   = nullptr;
uint8_t *gInHeap    = nullptr; // 256 KiB staged JFIF input + 4 KiB table scratch
uint8_t *gOutHeap   = nullptr; // 512 KiB staged NV12 output for read(/dev/rkjpegd)
IOLock  *gMutex     = nullptr;

volatile uint32_t gHwInitDone = 0;
volatile uint32_t gReady      = 0;
volatile uint32_t gHwVersion  = 0;
volatile uint32_t gMmuStatus  = 0;
volatile uint32_t gAclkMhz    = 594;
volatile uint32_t gBootPass   = 0;
volatile uint32_t gStagedInLen  = 0;
volatile uint32_t gStagedOutLen = 0;
volatile uint32_t gLastW      = 0;
volatile uint32_t gLastH      = 0;
volatile uint32_t gLastMode   = 0;
volatile uint32_t gLastAxiRd  = 0;
volatile uint32_t gLastAxiWr  = 0;
volatile uint32_t gLastCycles = 0;
volatile uint32_t gTotalFrames = 0;
volatile uint32_t gLastFps    = 0;
volatile uint32_t gLastMpix   = 0;
volatile int      gDevMajor   = -1;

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
inline uint32_t rd32(volatile uint32_t *b, uint32_t off) { return b[off / 4]; }
inline void wr32(volatile uint32_t *b, uint32_t off, uint32_t v) {
  b[off / 4] = v;
  dsb();
}

void dmaZero(void *ptr, size_t bytes) {
  volatile uint32_t *p = reinterpret_cast<volatile uint32_t *>(ptr);
  const size_t words = bytes / 4u;
  for (size_t i = 0; i < words; ++i) p[i] = 0u;
  dsb();
}

uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000ULL;
}

bool initClocksAndResets() {
  // Ungate ACLK_JPEG_DECODER_ROOT (bit 3) & ACLK_JPEG_DECODER_PRE (bit 7) in CLKGATE_CON(44)
  wr32(gCru, 0x0800u + 44u * 4u, ((1u << 3) | (1u << 7)) << 16);
  // Ungate ACLK_JPEG_DECODER (bit 2) & HCLK_JPEG_DECODER (bit 3) in CLKGATE_CON(45)
  wr32(gCru, 0x0800u + 45u * 4u, (3u << 2) << 16);
  IODelay(20);

  // Verify PD_VDPU repair bit 9 is active (honoring rockchip,skip-pmu-idle-request)
  if ((rd32(gPmu, kPmuRepair) & (1u << 9)) == 0u) return false;

  // Deassert SRST_A_JPEG_DECODER_BIU (bit 7) in SOFTRST_CON(44)
  wr32(gCru, 0x0a00u + 44u * 4u, (1u << 7) << 16);
  // Deassert SRST_A_JPEG_DECODER (bit 2) & SRST_H_JPEG_DECODER (bit 3) in SOFTRST_CON(45)
  wr32(gCru, 0x0a00u + 45u * 4u, (3u << 2) << 16);
  IODelay(20);

  const uint32_t clksel99 = rd32(gCru, 0x0300u + 99u * 4u);
  const uint32_t div = (clksel99 & 0x1fu) + 1u;
  const uint32_t mux = (clksel99 >> 5) & 0x3u;
  const uint32_t srcMhz = (mux == 0u) ? 1188u : (mux == 1u ? 1500u : 786u);
  gAclkMhz = srcMhz / div;
  return true;
}

uint32_t initJpegdIommu() {
  volatile uint32_t *dt = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffIommuDt);
  volatile uint32_t *pt = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffIommuPt);
  dmaZero(const_cast<uint32_t *>(dt), 4096u);
  dmaZero(const_cast<uint32_t *>(pt), 4096u);

  const uint32_t ptPhys = gDmaPhysBase + kOffIommuPt;
  const uint32_t winBase = gDmaPhysBase & ~0x3fffffu;
  dt[winBase >> 22] = (ptPhys & 0xfffff000u) | 1u;
  for (uint32_t i = 0; i < 1024u; ++i) {
    const uint32_t pagePa = winBase + (i << 12);
    pt[i] = (pagePa & 0xfffff000u) | 7u;
  }
  dsb();

  const uint32_t dteReg = ((gDmaPhysBase + kOffIommuDt) & 0xfffff000u) | 1u;
  wr32(gJpegdMmu, 0x08u, 2u); // ENABLE_STALL
  for (unsigned w = 0; w < 500u; ++w) {
    if (rd32(gJpegdMmu, 0x04u) & 4u) break;
    IODelay(2);
  }
  wr32(gJpegdMmu, 0x08u, 6u); // FORCE_RESET
  IODelay(20);
  wr32(gJpegdMmu, 0x08u, 2u); // ENABLE_STALL
  for (unsigned w = 0; w < 500u; ++w) {
    if (rd32(gJpegdMmu, 0x04u) & 4u) break;
    IODelay(2);
  }
  wr32(gJpegdMmu, 0x1cu, 0u); // INT_MASK = 0 (polled mode)
  wr32(gJpegdMmu, 0x00u, dteReg);
  wr32(gJpegdMmu, 0x08u, 4u); // ZAP_CACHE
  IODelay(5);
  wr32(gJpegdMmu, 0x24u, rd32(gJpegdMmu, 0x24u) | 0x80000000u);
  wr32(gJpegdMmu, 0x08u, 0u); // ENABLE_PAGING
  for (unsigned w = 0; w < 500u; ++w) {
    if (rd32(gJpegdMmu, 0x04u) & 1u) break;
    IODelay(2);
  }
  wr32(gJpegdMmu, 0x08u, 3u); // DISABLE_STALL
  IODelay(5);
  return rd32(gJpegdMmu, 0x04u);
}

void vdpu720Reset() {
  uint32_t st = rd32(gJpegd, kRegInt);
  if ((st & 1u) == 0u) {
    wr32(gJpegd, kRegSys, (1u << 17)); // FORCE_SOFTRST
  }
  wr32(gJpegd, kRegInt, st | (1u << 5)); // SOFT_RST_EN
  bool ok = false;
  for (unsigned w = 0; w < 2000u; ++w) {
    if (rd32(gJpegd, kRegInt) & (1u << 14)) {
      ok = true;
      break;
    }
    IODelay(5);
  }
  if (!ok) {
    // Pulse CRU SRST_A_JPEG_DECODER & SRST_H_JPEG_DECODER (SOFTRST_CON45 bits 2..3)
    wr32(gCru, 0x0a00u + 45u * 4u, ((3u << 2) << 16) | (3u << 2));
    IODelay(20);
    wr32(gCru, 0x0a00u + 45u * 4u, (3u << 2) << 16);
    IODelay(20);
  }
  wr32(gJpegd, kRegInt, 0u);
}

struct ParsedJpeg {
  uint32_t width;
  uint32_t height;
  uint32_t numComp;
  uint8_t  compId[4];
  uint8_t  hSamp[4];
  uint8_t  vSamp[4];
  uint8_t  tqSel[4];
  uint8_t  dcSel[4];
  uint8_t  acSel[4];
  const uint8_t *qTables[4];
  const uint8_t *hTables[4]; // [0]=DC0, [1]=DC1, [2]=AC0, [3]=AC1
  uint32_t hLens[4];
  uint32_t restartInterval;
  uint32_t ecsOffset;
};

bool parseBaselineJpeg(const uint8_t *buf, uint32_t len, ParsedJpeg &out) {
  for (size_t z = 0; z < sizeof(out); ++z) reinterpret_cast<uint8_t *>(&out)[z] = 0u;
  if (!buf || len < 64u || buf[0] != 0xffu || buf[1] != 0xd8u) return false;

  uint32_t pos = 2u;
  bool gotSof = false;
  while (pos + 4u <= len) {
    if (buf[pos] != 0xffu) {
      ++pos;
      continue;
    }
    while (pos < len && buf[pos] == 0xffu) ++pos;
    if (pos >= len) return false;
    const uint8_t marker = buf[pos++];
    if (marker == 0xd8u || marker == 0x00u || (marker >= 0xd0u && marker <= 0xd7u)) continue;
    if (marker == 0xd9u) break;
    if (pos + 2u > len) return false;
    const uint32_t segLen = (static_cast<uint32_t>(buf[pos]) << 8) | buf[pos + 1u];
    if (segLen < 2u || pos + segLen > len) return false;
    const uint8_t *seg = buf + pos + 2u;
    const uint32_t bodyLen = segLen - 2u;

    if (marker == 0xdbu) { // DQT
      uint32_t off = 0u;
      while (off + 65u <= bodyLen) {
        const uint8_t pqTq = seg[off++];
        if ((pqTq >> 4) != 0u) return false; // 8-bit baseline precision only
        const uint8_t tq = pqTq & 0x0fu;
        if (tq > 3u) return false;
        out.qTables[tq] = seg + off;
        off += 64u;
      }
    } else if (marker == 0xc0u) { // SOF0
      if (bodyLen < 6u || seg[0] != 8u) return false;
      out.height  = (static_cast<uint32_t>(seg[1]) << 8) | seg[2];
      out.width   = (static_cast<uint32_t>(seg[3]) << 8) | seg[4];
      out.numComp = seg[5];
      if (out.width < 48u || out.height < 48u || out.numComp == 0u || out.numComp > 3u) return false;
      if (bodyLen < 6u + out.numComp * 3u) return false;
      for (uint32_t c = 0; c < out.numComp; ++c) {
        out.compId[c] = seg[6u + c * 3u + 0u];
        out.hSamp[c]  = seg[6u + c * 3u + 1u] >> 4;
        out.vSamp[c]  = seg[6u + c * 3u + 1u] & 0x0fu;
        out.tqSel[c]  = seg[6u + c * 3u + 2u];
      }
      gotSof = true;
    } else if (marker == 0xddu) { // DRI
      if (bodyLen >= 2u) {
        out.restartInterval = (static_cast<uint32_t>(seg[0]) << 8) | seg[1];
      }
    } else if (marker == 0xc4u) { // DHT
      uint32_t off = 0u;
      while (off + 17u <= bodyLen) {
        const uint8_t tcTh = seg[off++];
        const uint8_t tc = (tcTh >> 4) & 0x0fu;
        const uint8_t th = tcTh & 0x0fu;
        if (tc > 1u || th > 1u) return false;
        uint32_t valCnt = 0u;
        for (uint32_t i = 0; i < 16u; ++i) valCnt += seg[off + i];
        if (off + 16u + valCnt > bodyLen) return false;
        const uint32_t idx = (tc << 1) | th;
        out.hTables[idx] = seg + off;
        out.hLens[idx]   = 16u + valCnt;
        off += 16u + valCnt;
      }
    } else if (marker == 0xdau) { // SOS
      if (!gotSof || bodyLen < 1u) return false;
      const uint32_t ns = seg[0];
      if (ns != out.numComp || bodyLen < 1u + ns * 2u + 3u) return false;
      for (uint32_t s = 0; s < ns; ++s) {
        const uint8_t cid = seg[1u + s * 2u];
        const uint8_t tdTa = seg[1u + s * 2u + 1u];
        uint32_t matchIdx = s;
        for (uint32_t c = 0; c < out.numComp; ++c) {
          if (out.compId[c] == cid) { matchIdx = c; break; }
        }
        out.dcSel[matchIdx] = (tdTa >> 4) & 0x0fu;
        out.acSel[matchIdx] = tdTa & 0x0fu;
      }
      out.ecsOffset = pos + segLen;
      return out.ecsOffset < len;
    }
    pos += segLen;
  }
  return false;
}

int jpegModeFromSof(const ParsedJpeg &p) {
  if (p.numComp == 1u) return 0; // YUV400
  const uint8_t h0 = p.hSamp[0], v0 = p.vSamp[0];
  if (h0 == 1u && v0 == 1u) return 5; // YUV444
  if (h0 == 2u && v0 == 1u) return 3; // YUV422
  if (h0 == 2u && v0 == 2u) return 2; // YUV420
  if (h0 == 4u && v0 == 1u) return 1; // YUV411
  return -1;
}

void computeMincode(const uint8_t *bits, uint16_t *minCode, uint16_t *accAddr) {
  uint16_t code = 0u, addr = 0u;
  for (unsigned j = 0; j < 16u; ++j) {
    const uint16_t len = bits[j];
    if (len == 0u && j > 0u) {
      const uint16_t shifted = static_cast<uint16_t>(minCode[j - 1u] << 1);
      minCode[j] = (code > shifted) ? code : shifted;
    } else {
      minCode[j] = code;
    }
    code = static_cast<uint16_t>(code + len);
    addr = static_cast<uint16_t>(addr + len);
    accAddr[j] = addr;
    code = static_cast<uint16_t>(code << 1);
  }
  minCode[0] = bits[15] ? static_cast<uint16_t>(minCode[15] + bits[15] - 1u) : minCode[15];
}

const uint8_t *lookupHtable(const ParsedJpeg &p, unsigned idx, uint32_t &outLen) {
  if (p.hTables[idx]) {
    outLen = p.hLens[idx];
    return p.hTables[idx];
  }
  if (idx == 0u) { outLen = 28u;  return kStdLumaDcHt; }
  if (idx == 1u) { outLen = 28u;  return kStdChromaDcHt; }
  if (idx == 2u) { outLen = 178u; return kStdLumaAcHt; }
  outLen = 178u;
  return kStdChromaAcHt;
}

bool buildSideTables(const ParsedJpeg &p, uint8_t *tblScratch) {
  for (uint32_t i = 0; i < 1024u; ++i) tblScratch[i] = 0u;

  // 1. Q-tables (u16 LE in natural raster-scan order per component)
  uint16_t *qDst = reinterpret_cast<uint16_t *>(tblScratch + kQtblOff);
  for (uint32_t c = 0; c < p.numComp; ++c) {
    const uint8_t tq = p.tqSel[c];
    if (tq > 3u || !p.qTables[tq]) return false;
    const uint8_t *qt = p.qTables[tq];
    uint16_t *compDst = qDst + c * 64u;
    for (uint32_t z = 0; z < 64u; ++z) {
      compDst[kZigzag[z]] = static_cast<uint16_t>(qt[z]);
    }
  }

  // 2. Huffman mincode + value tables (1 set for YUV400, 2 sets for YCbCr)
  const uint32_t nbSets = (p.numComp == 1u) ? 1u : 2u;
  uint16_t *minDst = reinterpret_cast<uint16_t *>(tblScratch + kHminOff);
  uint8_t  *valDst = tblScratch + kHvalOff;

  for (uint32_t k = 0; k < nbSets; ++k) {
    const uint8_t dcSel = p.dcSel[k];
    const uint8_t acSel = p.acSel[k];
    if (dcSel > 1u || acSel > 1u) return false;
    uint32_t dcLen = 0u, acLen = 0u;
    const uint8_t *dcSrc = lookupHtable(p, dcSel, dcLen);
    const uint8_t *acSrc = lookupHtable(p, 2u | acSel, acLen);

    uint32_t dcValsLen = 0u, acValsLen = 0u;
    for (uint32_t i = 0; i < 16u; ++i) {
      dcValsLen += dcSrc[i];
      acValsLen += acSrc[i];
    }
    if (dcValsLen > 16u || acValsLen > 176u || 16u + dcValsLen > dcLen || 16u + acValsLen > acLen) {
      return false;
    }

    uint16_t minDc[16], accDc[16], minAc[16], accAc[16];
    computeMincode(dcSrc, minDc, accDc);
    computeMincode(acSrc, minAc, accAc);

    for (uint32_t i = 0; i < 16u; ++i) *minDst++ = minDc[i];
    for (uint32_t i = 0; i < 8u; ++i)  *minDst++ = static_cast<uint16_t>(accDc[2u * i] | (accDc[2u * i + 1u] << 8));
    for (uint32_t i = 0; i < 16u; ++i) *minDst++ = minAc[i];
    for (uint32_t i = 0; i < 8u; ++i)  *minDst++ = static_cast<uint16_t>(accAc[2u * i] | (accAc[2u * i + 1u] << 8));

    for (uint32_t i = 0; i < dcValsLen; ++i) valDst[i] = dcSrc[16u + i];
    for (uint32_t i = 0; i < acValsLen; ++i) valDst[16u + i] = acSrc[16u + i];
    valDst += 192u;
  }
  return true;
}

bool decodeStagedJpegLocked(const uint8_t *srcBuf, uint32_t jpgLen, FireflyJpegdDecodeReq &res, bool copyOutToHeap) {
  ParsedJpeg pj;
  if (!parseBaselineJpeg(srcBuf, jpgLen, pj)) return false;
  const int mode = jpegModeFromSof(pj);
  if (mode < 0) return false;

  const uint32_t mcuW = (mode == 1) ? 32u : ((mode == 2 || mode == 3) ? 16u : 8u);
  const uint32_t mcuH = (mode == 2) ? 16u : 8u;
  const uint32_t wAlign = (pj.width + 15u) & ~15u;
  const uint32_t hAlign = (pj.height + mcuH - 1u) & ~(mcuH - 1u);
  const uint32_t nv12Bytes = wAlign * hAlign * 3u / 2u;
  if (nv12Bytes > kOutNv12Cap) return false;

  uint8_t *tblScratch = gInHeap + kStreamCap;
  if (!buildSideTables(pj, tblScratch)) return false;

  // Copy 960 B side-tables into WC DMA using 32-bit word stores (no DC ZVA)
  volatile uint32_t *dmaTbl = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffTableBuf);
  const uint32_t *srcTbl32  = reinterpret_cast<const uint32_t *>(tblScratch);
  for (uint32_t w = 0; w < (kTableBufBytes + 3u) / 4u; ++w) {
    dmaTbl[w] = srcTbl32[w];
  }

  // Copy entropy coded segment to 16B-aligned WC stream DMA buffer
  const uint32_t ecsLen = jpgLen - pj.ecsOffset;
  if (ecsLen == 0u || ecsLen + 16u > kStreamCap) return false;
  const uint32_t ecsAligned = (ecsLen + 15u) & ~15u;
  volatile uint32_t *dmaStrm = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffStreamBuf);
  const uint8_t *ecsPtr = srcBuf + pj.ecsOffset;
  for (uint32_t b = 0; b < ecsAligned; b += 4u) {
    uint32_t word = 0u;
    for (uint32_t k = 0; k < 4u; ++k) {
      const uint8_t v = (b + k < ecsLen) ? ecsPtr[b + k] : 0u;
      word |= (static_cast<uint32_t>(v) << (k * 8u));
    }
    dmaStrm[b >> 2] = word;
  }
  dsb();

  const uint32_t yStride  = wAlign >> 4;
  const uint32_t yVstride = yStride * hAlign;
  const uint32_t qtblSel  = pj.numComp;
  const uint32_t htblSel  = (pj.numComp == 1u) ? 1u : 2u;
  const uint32_t qtblLen  = (qtblSel * 128u) / 16u - 1u;
  const uint32_t hminLen  = (htblSel * 96u)  / 16u - 1u;
  const uint32_t hvalLen  = (htblSel * 192u) / 16u - 1u;
  const uint32_t strmBlks = (ecsAligned >> 4) - 1u;

  uint32_t sysReg = (3u << 27) | (1u << 24); // YUV_OUT_FMT_NV12 | FILL_DOWN_E
  if (((pj.width + mcuW - 1u) & ~(mcuW - 1u)) < wAlign) {
    sysReg |= (1u << 25); // FILL_RIGHT_E
  }
  wr32(gJpegd, kRegSys, sysReg);
  wr32(gJpegd, kRegPicSize, (pj.width - 1u) | ((hAlign - 1u) << 16));

  uint32_t fmtReg = static_cast<uint32_t>(mode) | (qtblSel << 8) | (htblSel << 12);
  if (pj.restartInterval > 0u) {
    fmtReg |= (1u << 15) | ((pj.restartInterval - 1u) << 16);
  }
  wr32(gJpegd, kRegPicFmt, fmtReg);
  wr32(gJpegd, kRegHorStride, (yStride & 0xffffu) | ((yStride & 0xffffu) << 16));
  wr32(gJpegd, kRegYVstride, yVstride << 4);
  wr32(gJpegd, kRegTblLen, qtblLen | (hminLen << 8) | (hvalLen << 16) | (((yStride >> 16) & 1u) << 24));
  wr32(gJpegd, kRegStrmLen, strmBlks << 4);

  const uint32_t tblDma  = gDmaPhysBase + kOffTableBuf;
  const uint32_t strmDma = gDmaPhysBase + kOffStreamBuf;
  const uint32_t outDma  = gDmaPhysBase + kOffOutNv12;
  wr32(gJpegd, kRegQtblBase, tblDma + kQtblOff);
  wr32(gJpegd, kRegHminBase, tblDma + kHminOff);
  wr32(gJpegd, kRegHvalBase, tblDma + kHvalOff);
  wr32(gJpegd, kRegStrmBase, strmDma);
  wr32(gJpegd, kRegOutBase,  outDma);
  wr32(gJpegd, kRegStrmErr,  1u | (2u << 5) | (2u << 7));
  wr32(gJpegd, kRegClkGate,  0xffu);
  wr32(gJpegd, kRegPerfCtrl, 0xabu); // PERF_WORK_E | PERF_CLR_E | PERF_CNT_TYPE | (0xa << 4)

  const uint64_t t0 = nowUs();
  wr32(gJpegd, kRegInt, 0x0du); // DEC_E | TIMEOUT_E | BUF_EMPTY_E

  uint32_t st = 0u;
  for (uint32_t spin = 0; spin < 200000u; ++spin) {
    st = rd32(gJpegd, kRegInt);
    if (st & ((1u << 6) | 0x3c00u)) break;
    if (spin > 64u) IODelay(1);
  }
  const uint32_t dtUs = static_cast<uint32_t>(nowUs() - t0);

  const uint32_t axiRd  = rd32(gJpegd, kRegPerfRd);
  const uint32_t axiWr  = rd32(gJpegd, kRegPerfWr);
  const uint32_t cycles = rd32(gJpegd, kRegPerfCyc);

  // Two-step IRQ clear (rkjpegd-vdpu720-regs.h)
  wr32(gJpegd, kRegInt, st & 0xff0180bfu);
  wr32(gJpegd, kRegInt, 0u);

  const bool ok = ((st & (1u << 6)) != 0u) && ((st & 0x3c00u) == 0u);
  if (!ok) {
    const uint32_t derr = rd32(gJpegd, kRegDbgErr);
    wr32(gJpegd, kRegDbgErr, derr);
  }
  if (!ok || (st & (1u << 14)) == 0u) {
    vdpu720Reset();
  }
  if (!ok) return false;

  dsb();
  if (copyOutToHeap) {
    const volatile uint32_t *dmaOut32 = reinterpret_cast<const volatile uint32_t *>(gDmaVirt + kOffOutNv12);
    uint32_t *dst32 = reinterpret_cast<uint32_t *>(gOutHeap);
    const uint32_t words = (nv12Bytes + 3u) / 4u;
    for (uint32_t w = 0; w < words; ++w) dst32[w] = dmaOut32[w];
    gStagedOutLen = nv12Bytes;
  }

  res.out_width      = pj.width;
  res.out_height     = pj.height;
  res.out_stride     = wAlign;
  res.out_nv12_bytes = nv12Bytes;
  res.jpeg_mode      = static_cast<uint32_t>(mode);
  res.irq_status     = st;
  res.elapsed_us     = dtUs > 0u ? dtUs : 1u;
  res.axi_rd_bytes   = axiRd;
  res.axi_wr_bytes   = axiWr;
  res.hw_cycles      = cycles;

  gLastW      = pj.width;
  gLastH      = pj.height;
  gLastMode   = static_cast<uint32_t>(mode);
  gLastAxiRd  = axiRd;
  gLastAxiWr  = axiWr;
  gLastCycles = cycles;
  __atomic_fetch_add(&gTotalFrames, 1u, __ATOMIC_RELAXED);
  return true;
}

uint32_t buildNeutral64x64Jfif(uint8_t *dst) {
  for (uint32_t i = 0; i < 704u; ++i) dst[i] = 0u;
  // SOI + APP0 (20B)
  const uint8_t app0[20] = {
    0xff,0xd8, 0xff,0xe0, 0x00,0x10, 0x4a,0x46,0x49,0x46, 0x00,0x01,0x01,0x00, 0x00,0x01,0x00,0x01, 0x00,0x00
  };
  for (uint32_t i = 0; i < 20u; ++i) dst[i] = app0[i];
  // DQT (134B: Tq=0 & Tq=1 all-16)
  dst[20] = 0xff; dst[21] = 0xdb; dst[22] = 0x00; dst[23] = 0x84; dst[24] = 0x00; dst[89] = 0x01;
  for (uint32_t i = 0; i < 64u; ++i) { dst[25u + i] = 16u; dst[90u + i] = 16u; }
  // SOF0 (19B: 64x64 YUV420)
  const uint8_t sof[19] = {
    0xff,0xc0, 0x00,0x11, 0x08, 0x00,0x40, 0x00,0x40, 0x03, 0x01,0x22,0x00, 0x02,0x11,0x01, 0x03,0x11,0x01
  };
  for (uint32_t i = 0; i < 19u; ++i) dst[154u + i] = sof[i];
  // DHT (432B)
  dst[173]=0xff; dst[174]=0xc4; dst[175]=0x00; dst[176]=0x1f; dst[177]=0x00;
  for (uint32_t i = 0; i < 28u; ++i) dst[178u + i] = kStdLumaDcHt[i];
  dst[206]=0xff; dst[207]=0xc4; dst[208]=0x00; dst[209]=0xb5; dst[210]=0x10;
  for (uint32_t i = 0; i < 178u; ++i) dst[211u + i] = kStdLumaAcHt[i];
  dst[389]=0xff; dst[390]=0xc4; dst[391]=0x00; dst[392]=0x1f; dst[393]=0x01;
  for (uint32_t i = 0; i < 28u; ++i) dst[394u + i] = kStdChromaDcHt[i];
  dst[422]=0xff; dst[423]=0xc4; dst[424]=0x00; dst[425]=0xb5; dst[426]=0x11;
  for (uint32_t i = 0; i < 178u; ++i) dst[427u + i] = kStdChromaAcHt[i];
  // COM + SOS (19B -> header = 624B)
  const uint8_t sos[19] = {
    0xff,0xfe,0x00,0x03,0x00, 0xff,0xda,0x00,0x0c,0x03, 0x01,0x00, 0x02,0x11, 0x03,0x11, 0x00,0x3f,0x00
  };
  for (uint32_t i = 0; i < 19u; ++i) dst[605u + i] = sos[i];
  // 16 YUV420 MCUs of neutral Y=128, Cb=128, Cr=128 (4B each = 64B) + EOI
  uint32_t p = 624u;
  for (uint32_t m = 0; m < 16u; ++m) {
    dst[p++] = 0x28u; dst[p++] = 0xa2u; dst[p++] = 0x8au; dst[p++] = 0x00u;
  }
  dst[p++] = 0xffu; dst[p++] = 0xd9u;
  return p;
}

bool ensureHardwareInitializedLocked() {
  if (gHwInitDone) return gReady == 1u;
  if (!gPmu) gPmu = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kPmuPhys, 0x4000, kIOMapInhibitCache));
  if (!gCru) gCru = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kCruPhys, 0x4000, kIOMapInhibitCache));
  if (!gJpegd) {
    gJpegd = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kJpegdPhys, 0x4000, kIOMapInhibitCache));
    if (gJpegd) gJpegdMmu = gJpegd + (0x0480u / 4u);
  }
  if (!gPmu || !gCru || !gJpegd || !gJpegdMmu || !gDmaVirt || !gInHeap || !gOutHeap) return false;

  if (!initClocksAndResets()) return false;
  gHwVersion = rd32(gJpegd, kRegVersion);
  gMmuStatus = initJpegdIommu();
  vdpu720Reset();

  if ((gMmuStatus & 1u) != 0u && gHwVersion != 0u) {
    gReady = 1u;
    uint8_t selfBuf[704];
    const uint32_t selfLen = buildNeutral64x64Jfif(selfBuf);
    FireflyJpegdDecodeReq req = {};
    if (decodeStagedJpegLocked(selfBuf, selfLen, req, false) && req.out_nv12_bytes == 6144u) {
      bool pixelsOk = true;
      const volatile uint8_t *dmaOut = gDmaVirt + kOffOutNv12;
      for (uint32_t i = 0; i < 6144u; ++i) {
        if (dmaOut[i] < 126u || dmaOut[i] > 130u) { pixelsOk = false; break; }
      }
      if (pixelsOk) gBootPass = 1u;
    }
  }
  gHwInitDone = 1u;
  printf(kJpegdStrInit,
         gHwVersion, gAclkMhz, gMmuStatus, gBootPass ? kJpegdStrPass : kJpegdStrWarn, gDevMajor);
  return gReady == 1u;
}

int rkjpegdOpenClose(dev_t, int, int, struct proc *) { return 0; }
int rkjpegdStubStop(void *, int) { return 0; }
int rkjpegdStubReset(int) { return 0; }
int rkjpegdStubSelect(dev_t, int, void *, struct proc *) { return 1; }
int rkjpegdStubMmap(dev_t, int64_t off, int prot) { if (gMutex) { IOLockLock(gMutex); (void)ensureHardwareInitializedLocked(); IOLockUnlock(gMutex); } return firefly_cdev_mmap_slot(3u, off, prot); }
void rkjpegdStubStrategy(void *) {}

int rkjpegdWrite(dev_t, struct uio *uio, int) {
  if (!uio || !gMutex || !gInHeap) return 6;
  IOLockLock(gMutex);
  (void)ensureHardwareInitializedLocked();
  const off_t off = uio_offset(uio);
  const user_ssize_t resid = uio_resid(uio);
  if (off < 0 || resid <= 0 || static_cast<uint64_t>(off) + static_cast<uint64_t>(resid) > kStreamCap - 32u) {
    IOLockUnlock(gMutex);
    return 22;
  }
  if (off == 0) gStagedInLen = 0u;
  const int err = uiomove(reinterpret_cast<char *>(gInHeap + off), static_cast<int>(resid), uio);
  if (err == 0) {
    const uint32_t endPos = static_cast<uint32_t>(off) + static_cast<uint32_t>(resid);
    if (endPos > gStagedInLen) gStagedInLen = endPos;
  }
  IOLockUnlock(gMutex);
  if (err == 0) firefly_cdev_sync_slot(3u);
  return err;
}

int rkjpegdRead(dev_t, struct uio *uio, int) {
  if (!uio || !gMutex || !gOutHeap) return 6;
  IOLockLock(gMutex);
  if (gStagedOutLen == 0u) {
    (void)ensureHardwareInitializedLocked();
    IOLockUnlock(gMutex);
    char kbuf[640];
    size_t len = firefly_jpegd_format(kbuf, sizeof(kbuf) - 2u);
    kbuf[len++] = 0x0a; kbuf[len] = 0;
    const off_t off0 = uio_offset(uio);
    if (off0 < 0 || static_cast<size_t>(off0) >= len) return 0;
    const user_ssize_t r0 = uio_resid(uio);
    if (r0 <= 0) return 0;
    const size_t av0 = len - static_cast<size_t>(off0);
    const int ch0 = (static_cast<size_t>(r0) < av0) ? static_cast<int>(r0) : static_cast<int>(av0);
    return uiomove(kbuf + off0, ch0, uio);
  }
  const uint32_t avail = gStagedOutLen;
  const off_t off = uio_offset(uio);
  int err = 0;
  if (off >= 0 && static_cast<uint64_t>(off) < static_cast<uint64_t>(avail)) {
    const uint32_t rem = avail - static_cast<uint32_t>(off);
    const user_ssize_t resid = uio_resid(uio);
    if (resid > 0) {
      const int toCopy = (resid < static_cast<user_ssize_t>(rem)) ? static_cast<int>(resid) : static_cast<int>(rem);
      err = uiomove(reinterpret_cast<const char *>(gOutHeap + off), toCopy, uio);
    }
  }
  IOLockUnlock(gMutex);
  return err;
}

int rkjpegdIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data || !gMutex) return 22;

  if (cmd == FIREFLY_JPEGD_IOC_INFO) {
    IOLockLock(gMutex);
    (void)ensureHardwareInitializedLocked();
    auto *info = reinterpret_cast<FireflyJpegdInfo *>(data);
    info->magic        = FIREFLY_JPEGD_MAGIC;
    info->ready        = gReady;
    info->hw_version   = gHwVersion;
    info->mmu_status   = gMmuStatus;
    info->aclk_mhz     = gAclkMhz;
    info->boot_pass    = gBootPass;
    info->last_width   = gLastW;
    info->last_height  = gLastH;
    info->last_mode    = gLastMode;
    info->last_axi_rd  = gLastAxiRd;
    info->last_axi_wr  = gLastAxiWr;
    info->last_cycles  = gLastCycles;
    info->total_frames = __atomic_load_n(&gTotalFrames, __ATOMIC_RELAXED);
    info->last_fps     = gLastFps;
    info->last_mpix_s  = gLastMpix;
    IOLockUnlock(gMutex);
    return 0;
  }

  if (cmd == FIREFLY_JPEGD_IOC_DECODE) {
    IOLockLock(gMutex);
    if (!ensureHardwareInitializedLocked()) {
      IOLockUnlock(gMutex);
      return 6;
    }
    auto *req = reinterpret_cast<FireflyJpegdDecodeReq *>(data);
    const uint32_t inLen = (req->in_jpeg_bytes > 0u && req->in_jpeg_bytes <= gStagedInLen)
                           ? req->in_jpeg_bytes : gStagedInLen;
    const bool ok = decodeStagedJpegLocked(gInHeap, inLen, *req, true);
    IOLockUnlock(gMutex);
    return ok ? 0 : 5;
  }

  if (cmd == FIREFLY_JPEGD_IOC_BENCH) {
    IOLockLock(gMutex);
    if (!ensureHardwareInitializedLocked() || gStagedInLen == 0u) {
      IOLockUnlock(gMutex);
      return 6;
    }
    auto *req = reinterpret_cast<FireflyJpegdBenchReq *>(data);
    uint32_t iters = req->iterations;
    if (iters == 0u) iters = 1u;
    if (iters > 4096u) iters = 4096u;

    const uint32_t inLen = gStagedInLen;
    uint32_t errs = 0u;
    uint64_t rdSum = 0ULL, wrSum = 0ULL;
    FireflyJpegdDecodeReq one = {};
    const uint64_t t0 = nowUs();
    for (uint32_t i = 0; i < iters; ++i) {
      if (!decodeStagedJpegLocked(gInHeap, inLen, one, false)) {
        ++errs;
        break;
      }
      rdSum += one.axi_rd_bytes;
      wrSum += one.axi_wr_bytes;
    }
    const uint32_t wallUs = static_cast<uint32_t>(nowUs() - t0);
    req->width        = one.out_width;
    req->height       = one.out_height;
    req->elapsed_us   = wallUs > 0u ? wallUs : 1u;
    req->errors       = errs;
    req->total_frames = (errs == 0u) ? iters : 0u;
    req->total_pixels = req->total_frames * static_cast<uint64_t>(one.out_width) * static_cast<uint64_t>(one.out_height);
    req->total_axi_rd = rdSum;
    req->total_axi_wr = wrSum;
    if (errs == 0u) {
      gLastFps  = static_cast<uint32_t>((req->total_frames * 1000000ULL) / req->elapsed_us);
      gLastMpix = static_cast<uint32_t>(req->total_pixels / req->elapsed_us);
    }
    IOLockUnlock(gMutex);
    return 0;
  }

  return 25;
}

const struct cdevsw __attribute__((section("__DATA_CONST,__const"))) gRkjpegdCdevsw = {
  rkjpegdOpenClose, rkjpegdOpenClose, rkjpegdRead, rkjpegdWrite,
  rkjpegdIoctl, rkjpegdStubStop, rkjpegdStubReset, nullptr,
  rkjpegdStubSelect, rkjpegdStubMmap, rkjpegdStubStrategy, nullptr, nullptr, 0
};

void jpegdInitMain(void *, wait_result_t) {
  IOSleep(5000);
  gMutex   = IOLockAlloc();
  gInHeap  = static_cast<uint8_t *>(IOMalloc(kStreamCap + 4096u));
  gOutHeap = static_cast<uint8_t *>(IOMalloc(kOutNv12Cap));
  gDmaVirt = firefly_alloc_low4g_dma(kJpegdDmaSize, 0x000000ffffe00000ULL, &gDmaPhysBase);
  if (!gMutex || !gInHeap || !gOutHeap || !gDmaVirt) {
    printf(kJpegdStrFail);
    thread_terminate(current_thread());
    return;
  }
  for (size_t z = 0; z < (kStreamCap + 4096u) / 8u; ++z) reinterpret_cast<uint64_t *>(gInHeap)[z] = 0ULL;
  for (size_t z = 0; z < kOutNv12Cap / 8u; ++z) reinterpret_cast<uint64_t *>(gOutHeap)[z] = 0ULL;

  firefly_jpegd_register_dev();
  printf(kJpegdStrReg, gDevMajor);
  thread_terminate(current_thread());
}

} // namespace

extern "C" void firefly_jpegd_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  const int major = cdevsw_add(-27, &gRkjpegdCdevsw);
  if (major >= 0) {
    gDevMajor = major;
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kJpegdStrDev);
  }
}

extern "C" void firefly_jpegd_start(void) {
  static bool started = false;
  if (started) return;
  unsigned disable = 0;
  if (PE_parse_boot_argn(kJpegdStrBoot, &disable, sizeof(disable)) && disable == 1) return;
  started = true;
  thread_t t = nullptr;
  if (kernel_thread_start(jpegdInitMain, nullptr, &t) == KERN_SUCCESS && t) {
    thread_set_thread_name(t, kJpegdStrThr);
    thread_deallocate(t);
  }
}

extern "C" size_t firefly_jpegd_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  int n = snprintf(
      buf, cap,
      kJpegdStrFmt,
      gReady, gHwVersion, gAclkMhz, gMmuStatus, gBootPass,
      gLastW, gLastH, gLastMode, gLastAxiRd, gLastAxiWr, gLastCycles,
      __atomic_load_n(&gTotalFrames, __ATOMIC_RELAXED),
      gLastFps, gLastMpix);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

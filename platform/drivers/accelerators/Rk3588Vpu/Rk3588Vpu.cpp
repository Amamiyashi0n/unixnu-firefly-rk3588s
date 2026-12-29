// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// Rk3588Vpu: Native macOS Sequoia 15.8.3 Quad-Core RK3588S VEPU121 Hardware JPEG Encoder Cluster
//   1. Preserves active SYS_PMU PD_VDPU / CRU root clocks (396 MHz ACLK_VDPU_LOW, 198 MHz HCLK_VDPU)
//   2. Ungates/deasserts CRU clocks & resets for jpege-core@fdba0000..0xfdbac000 without touching fused vepu@fdb50000
//   3. Programs 4x rockchip,iommu-v2 (0xfdba0800..0xfdbac800) with unconditional stall handshake over <4 GiB DMA (0x30700000..0x307fffff)
//   4. Executes ITU-T.81 baseline JFIF hardware DCT + quantization + Huffman JPEG encoding across 4 worker threads
//   5. Exposes /dev/rkvpu (info/bench/sample/diag ioctl + read() of live JFIF .jpg) and sysctl debug.firefly_vpu

#include "Rk3588Vpu.h"
#include <IOKit/IOLib.h>
#include <IOKit/IOBufferMemoryDescriptor.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <IOKit/IOLocks.h>
#include <kern/clock.h>
#include <kern/thread.h>
#include <machine/machine_routines.h>
#include <pexpert/pexpert.h>
#include <stdint.h>
#include <string.h>

extern "C" {
vm_offset_t ml_io_map(vm_offset_t phys_addr, vm_size_t size);
vm_offset_t ml_io_map_wcomb(vm_offset_t phys_addr, vm_size_t size);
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
extern "C" size_t firefly_vpu_format(char *buf, size_t cap);

namespace {

constexpr uint64_t kPmuPhys = 0xfd8d8000ULL;
constexpr uint64_t kCruPhys = 0xfd7c0000ULL;
constexpr uint64_t kVepuPhys[4] = {
  0xfdba0000ULL, 0xfdba4000ULL, 0xfdba8000ULL, 0xfdbac000ULL
};

constexpr uint32_t kPmuReq       = 0x10c;
constexpr uint32_t kPmuAck       = 0x118;
constexpr uint32_t kPmuIdle      = 0x120;
constexpr uint32_t kPmuPwr       = 0x14c;
constexpr uint32_t kPmuStatus    = 0x180;
constexpr uint32_t kPmuMemPwr    = 0x1a0;
constexpr uint32_t kPmuMemStatus = 0x1f0;
constexpr uint32_t kPmuRepair    = 0x290;

// Dedicated <4 GiB DMA carveout: 0x30700000..0x307fffff (1 MiB, inside DTE[193] 0x30400000..0x307fffff)
constexpr uint32_t kVpuDmaSize   = 0x00100000u;

extern "C" uint8_t *firefly_alloc_low4g_dma(uint32_t bytes, uint64_t prefMask, uint32_t *outPhys);
uint32_t gDmaPhysBase = 0u;
constexpr uint32_t kOffIommuDt   = 0x000000u; // 4 KiB Directory Table (0x30700000)
constexpr uint32_t kOffIommuPt   = 0x001000u; // 4 KiB Page Table for 0x30400000..0x307fffff (0x30701000)
constexpr uint32_t kOffCoreBase  = 0x010000u; // 0x30710000 + core * 0x30000 (192 KiB per core)
constexpr uint32_t kCoreStride   = 0x030000u;
constexpr uint32_t kSlotSrcY     = 0x000000u; // 64 KiB Y plane (256x256)
constexpr uint32_t kSlotSrcUV    = 0x010000u; // 32 KiB interleaved CbCr plane (256x128)
constexpr uint32_t kSlotDstJpg   = 0x018000u; // 96 KiB output JFIF buffer (624B header + hardware scan)
constexpr uint32_t kDstJpgCap    = 0x018000u;

constexpr uint32_t kFrameW       = 256u;
constexpr uint32_t kFrameH       = 256u;
constexpr uint32_t kFramePixels  = kFrameW * kFrameH;
constexpr uint32_t kJpegHdrSize  = 624u;
constexpr uint32_t kSampleCap    = 65536u;

// VEPU121 registers (rockchip_vpu2_regs.h)
constexpr uint32_t kVepuLumaQuat0   = 0x000u;
constexpr uint32_t kVepuChromaQuat0 = 0x040u;
constexpr uint32_t kVepuAddrInY     = 0x0c0u;
constexpr uint32_t kVepuAddrInUV    = 0x0c4u;
constexpr uint32_t kVepuStrBufLimit = 0x0d4u;
constexpr uint32_t kVepuAxiCtrl     = 0x0d8u;
constexpr uint32_t kVepuOverFill    = 0x0f0u;
constexpr uint32_t kVepuInLumaInfo  = 0x0f4u;
constexpr uint32_t kVepuEncCtrl1    = 0x128u;
constexpr uint32_t kVepuAddrOutStr  = 0x134u;
constexpr uint32_t kVepuEncodeStart = 0x19cu;
constexpr uint32_t kVepuDataEndian  = 0x1a4u;
constexpr uint32_t kVepuInterrupt   = 0x1b4u;

const uint8_t __attribute__((section("__DATA_CONST,__const"))) kHwReorder[64] = {
   0,  8, 16, 24,  1,  9, 17, 25,
  32, 40, 48, 56, 33, 41, 49, 57,
   2, 10, 18, 26,  3, 11, 19, 27,
  34, 42, 50, 58, 35, 43, 51, 59,
   4, 12, 20, 28,  5, 13, 21, 29,
  36, 44, 52, 60, 37, 45, 53, 61,
   6, 14, 22, 30,  7, 15, 23, 31,
  38, 46, 54, 62, 39, 47, 55, 63
};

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

const uint8_t __attribute__((section("__DATA_CONST,__const"))) kRefLumaQt[64] = {
  16, 11, 10, 16, 24, 40, 51, 61,
  12, 12, 14, 19, 26, 58, 60, 55,
  14, 13, 16, 24, 40, 57, 69, 56,
  14, 17, 22, 29, 51, 87, 80, 62,
  18, 22, 37, 56, 68, 109, 103, 77,
  24, 35, 55, 64, 81, 104, 113, 92,
  49, 64, 78, 87, 103, 121, 120, 101,
  72, 92, 95, 98, 112, 100, 103, 99
};

const uint8_t __attribute__((section("__DATA_CONST,__const"))) kRefChromaQt[64] = {
  17, 18, 24, 47, 99, 99, 99, 99,
  18, 21, 26, 66, 99, 99, 99, 99,
  24, 26, 56, 99, 99, 99, 99, 99,
  47, 66, 99, 99, 99, 99, 99, 99,
  99, 99, 99, 99, 99, 99, 99, 99,
  99, 99, 99, 99, 99, 99, 99, 99,
  99, 99, 99, 99, 99, 99, 99, 99,
  99, 99, 99, 99, 99, 99, 99, 99
};

const uint8_t __attribute__((section("__DATA_CONST,__const"))) kLumaDcHt[28] = {
  0x00, 0x01, 0x05, 0x01, 0x01, 0x01, 0x01, 0x01,
  0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B
};

const uint8_t __attribute__((section("__DATA_CONST,__const"))) kLumaAcHt[178] = {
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

const uint8_t __attribute__((section("__DATA_CONST,__const"))) kChromaDcHt[28] = {
  0x00, 0x03, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01,
  0x01, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B
};

const uint8_t __attribute__((section("__DATA_CONST,__const"))) kChromaAcHt[178] = {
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

volatile uint32_t *gPmu = nullptr;
volatile uint32_t *gCru = nullptr;
volatile uint32_t *gVepu[4] = {};
volatile uint32_t *gVepuMmu[4] = {};
uint8_t *gDmaVirt = nullptr;
uint8_t *gSampleHeap = nullptr;

IOLock *gBenchMutex = nullptr;
IOLock *gWorkerLock = nullptr;

volatile uint32_t gHwInitDone = 0;
volatile uint32_t gReadyMask = 0;
volatile uint32_t gVpu121Ready = 0;
volatile uint32_t gMmuStatus[5] = {};
volatile uint32_t gAclkMhz = 396;
volatile uint32_t gBootPassMask = 0;
volatile uint32_t gBootJpegBytes[4] = {};
volatile uint32_t gTotalFrames = 0;
volatile uint32_t gSampleLen = 0;
volatile uint32_t gLast1CoreFps = 0;
volatile uint32_t gLast4CoreFps = 0;
volatile uint32_t gLast4CoreMpix = 0;
volatile int gDevMajor = -1;

struct VpuWork {
  volatile uint32_t gen;
  volatile uint32_t doneGen;
  volatile uint32_t iters;
  volatile uint32_t quality;
  volatile uint32_t elapsedUs;
  volatile uint32_t jpegBytes;
  volatile uint32_t errors;
} gWork[4] = {};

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
  const size_t words = bytes / 4;
  for (size_t i = 0; i < words; ++i) p[i] = 0u;
  dsb();
}

uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000;
}

bool powerOnDomainIfNeeded(uint32_t pwrBit, int statusBit, int memBit, int repairBit, int idleBit) {
  const bool stAlready = (statusBit < 0) || ((rd32(gPmu, kPmuStatus) & (1u << statusBit)) == 0);
  const bool rpAlready = (repairBit < 0) || ((rd32(gPmu, kPmuRepair) & (1u << repairBit)) != 0);
  const bool idAlready = (idleBit < 0)   || ((rd32(gPmu, kPmuIdle) & (1u << idleBit)) == 0);
  if (stAlready && rpAlready && idAlready && ((rd32(gPmu, kPmuPwr) & (1u << pwrBit)) == 0)) {
    return true; // Already powered & active (e.g., brought up by Rk3588Rga) — never re-issue PMU bus-idle!
  }
  if (memBit >= 0 && (rd32(gPmu, kPmuPwr) & (1u << pwrBit))) {
    if ((rd32(gPmu, kPmuMemStatus) & (1u << memBit)) == 0) {
      wr32(gPmu, kPmuMemPwr, (1u << (pwrBit + 16u)) | (1u << pwrBit));
      IODelay(20);
    }
    wr32(gPmu, kPmuMemPwr, (1u << (pwrBit + 16u)));
    IODelay(20);
  }
  wr32(gPmu, kPmuPwr, (1u << (pwrBit + 16u)));
  for (unsigned w = 0; w < 6000; ++w) {
    const bool stOk = (statusBit < 0) || ((rd32(gPmu, kPmuStatus) & (1u << statusBit)) == 0);
    const bool rpOk = (repairBit < 0) || ((rd32(gPmu, kPmuRepair) & (1u << repairBit)) != 0);
    if (stOk && rpOk) break;
    IODelay(5);
  }
  if (memBit >= 0) {
    wr32(gPmu, kPmuMemPwr, (1u << (pwrBit + 16u)));
    for (unsigned w = 0; w < 4000; ++w) {
      if ((rd32(gPmu, kPmuMemStatus) & (1u << memBit)) == 0) break;
      IODelay(5);
    }
  }
  if (repairBit >= 0 && ((rd32(gPmu, kPmuRepair) & (1u << repairBit)) == 0)) return false;
  if (idleBit >= 0) {
    wr32(gPmu, kPmuReq, (1u << (idleBit + 16u)));
    for (unsigned w = 0; w < 6000; ++w) {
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

bool step1InitClocksAndPower() {
  // Ungate all PD_VDPU root + BIU + VPU + JPEG_ENCODER0..2 clocks in CLKGATE_CON(44) (0x08b0)
  // without glitching CLKSEL_CON(98) muxes while PD_VDPU/PD_RGA30 are active!
  wr32(gCru, 0x0800u + 44u * 4u, 0xfff70000u);
  // Ungate JPEG_ENCODER3 (bits 0..1) + JPEG_DECODER (bits 2..3) in CLKGATE_CON(45) (leaves RGA3_0 bits 10..12 untouched)
  wr32(gCru, 0x0800u + 45u * 4u, 0x000f0000u);
  IODelay(20);

  if (!powerOnDomainIfNeeded(10, -1, 18, 9, 8)) return false;

  // Deassert VDPU BIU (bits 4..6) + JPEG_ENCODER0..2 (bits 10..15) in SOFTRST_CON(44) (leave fused VPU bits 8..9 untouched)
  wr32(gCru, 0x0a00u + 44u * 4u, 0xfc700000u);
  // Deassert SRST_A/H_JPEG_ENCODER3 (bits 0..1) in SOFTRST_CON(45)
  wr32(gCru, 0x0a00u + 45u * 4u, 0x00030000u);
  IODelay(20);
  return true;
}

uint32_t programOneIommu(volatile uint32_t *mmu, uint32_t dteAddrReg) {
  if (!mmu) return 0u;
  // Unconditional ENABLE_STALL (2) before FORCE_RESET / DTE_ADDR / ENABLE_PAGING (matches rockchip-iommu.c)
  wr32(mmu, 0x08, 2u);
  for (unsigned w = 0; w < 500; ++w) {
    if (rd32(mmu, 0x04) & 4u) break;
    IODelay(2);
  }
  wr32(mmu, 0x08, 6u); // FORCE_RESET
  IODelay(20);
  wr32(mmu, 0x08, 2u); // Re-assert ENABLE_STALL after reset
  for (unsigned w = 0; w < 500; ++w) {
    if (rd32(mmu, 0x04) & 4u) break;
    IODelay(2);
  }
  wr32(mmu, 0x1c, 0u); // INT_MASK = 0 (polled mode)
  wr32(mmu, 0x00, dteAddrReg);
  wr32(mmu, 0x08, 4u); // ZAP_CACHE
  IODelay(5);
  wr32(mmu, 0x24, rd32(mmu, 0x24) | 0x80000000u);
  wr32(mmu, 0x08, 0u); // ENABLE_PAGING
  for (unsigned w = 0; w < 500; ++w) {
    if (rd32(mmu, 0x04) & 1u) break;
    IODelay(2);
  }
  wr32(mmu, 0x08, 3u); // DISABLE_STALL
  IODelay(5);
  return rd32(mmu, 0x04);
}

void step3InitIommus() {
  volatile uint32_t *dt = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffIommuDt);
  volatile uint32_t *pt = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffIommuPt);
  dmaZero(const_cast<uint32_t *>(dt), 4096);
  dmaZero(const_cast<uint32_t *>(pt), 4096);

  const uint32_t ptPhys = gDmaPhysBase + kOffIommuPt;
  const uint32_t winBase = gDmaPhysBase & ~0x3fffffu;
  dt[winBase >> 22] = (ptPhys & 0xfffff000u) | 1u;
  for (uint32_t i = 0; i < 1024u; ++i) {
    const uint32_t pagePa = winBase + (i << 12);
    pt[i] = (pagePa & 0xfffff000u) | 7u;
  }
  dsb();

  const uint32_t dteAddrReg = ((gDmaPhysBase + kOffIommuDt) & 0xfffff000u) | 1u;
  gReadyMask = 0u;
  for (unsigned c = 0; c < 4u; ++c) {
    gMmuStatus[c] = programOneIommu(gVepuMmu[c], dteAddrReg);
    if ((gMmuStatus[c] & 0x01u) != 0u && gVepu[c]) {
      gReadyMask |= (1u << c);
    }
  }
  gMmuStatus[4] = 0u;
  gVpu121Ready = (gReadyMask == 0xfu) ? 1u : 0u;
}

inline void sampleSyntheticRgb(unsigned core, uint32_t x, uint32_t y, uint8_t &r, uint8_t &g, uint8_t &b) {
  const uint32_t cx = (x + core * 24u) & 0xffu;
  const uint32_t cy = (y + core * 16u) & 0xffu;
  uint32_t rv = 32u + ((cx * 176u) >> 8);
  uint32_t gv = 32u + ((cy * 176u) >> 8);
  uint32_t bv = 40u + (((255u - cx + cy) * 88u) >> 8);
  if (x >= 128u && y < 128u) { rv = (rv + 180u) >> 1; }
  if (x < 128u && y >= 128u) { gv = (gv + 180u) >> 1; }
  if (x >= 128u && y >= 128u) { bv = (bv + 196u) >> 1; }
  r = static_cast<uint8_t>(rv > 255u ? 255u : rv);
  g = static_cast<uint8_t>(gv > 255u ? 255u : gv);
  b = static_cast<uint8_t>(bv > 255u ? 255u : bv);
}

inline uint8_t clampU8(int v) {
  if (v < 0) return 0u;
  if (v > 255) return 255u;
  return static_cast<uint8_t>(v);
}

inline void rgbToJfifYCbCr(uint8_t r, uint8_t g, uint8_t b, uint8_t &yOut, uint8_t &cbOut, uint8_t &crOut) {
  const int ri = static_cast<int>(r);
  const int gi = static_cast<int>(g);
  const int bi = static_cast<int>(b);
  yOut  = clampU8(( 77 * ri + 150 * gi +  29 * bi + 128) >> 8);
  cbOut = clampU8((-43 * ri -  85 * gi + 128 * bi + 32896) >> 8);
  crOut = clampU8((128 * ri - 107 * gi -  21 * bi + 32896) >> 8);
}

void prepareCoreNv12Surface(unsigned core) {
  uint8_t *slotVirt = gDmaVirt + kOffCoreBase + core * kCoreStride;
  volatile uint32_t *yWords  = reinterpret_cast<volatile uint32_t *>(slotVirt + kSlotSrcY);
  volatile uint32_t *uvWords = reinterpret_cast<volatile uint32_t *>(slotVirt + kSlotSrcUV);

  for (uint32_t y = 0; y < kFrameH; ++y) {
    for (uint32_t x4 = 0; x4 < kFrameW; x4 += 4u) {
      uint32_t packed = 0u;
      for (uint32_t k = 0; k < 4u; ++k) {
        uint8_t r, g, b, yv, cb, cr;
        sampleSyntheticRgb(core, x4 + k, y, r, g, b);
        rgbToJfifYCbCr(r, g, b, yv, cb, cr);
        packed |= (static_cast<uint32_t>(yv) << (k * 8u));
      }
      yWords[(y * kFrameW + x4) >> 2] = packed;
    }
  }

  for (uint32_t by = 0; by < kFrameH / 2u; ++by) {
    for (uint32_t bx2 = 0; bx2 < kFrameW / 2u; bx2 += 2u) {
      uint32_t packed = 0u;
      for (uint32_t p = 0; p < 2u; ++p) {
        int sumCb = 0, sumCr = 0;
        const uint32_t px = (bx2 + p) * 2u;
        const uint32_t py = by * 2u;
        for (uint32_t dy = 0; dy < 2u; ++dy) {
          for (uint32_t dx = 0; dx < 2u; ++dx) {
            uint8_t r, g, b, yv, cb, cr;
            sampleSyntheticRgb(core, px + dx, py + dy, r, g, b);
            rgbToJfifYCbCr(r, g, b, yv, cb, cr);
            sumCb += cb;
            sumCr += cr;
          }
        }
        const uint8_t avgCb = static_cast<uint8_t>((sumCb + 2) >> 2);
        const uint8_t avgCr = static_cast<uint8_t>((sumCr + 2) >> 2);
        packed |= (static_cast<uint32_t>(avgCb) << (p * 16u));
        packed |= (static_cast<uint32_t>(avgCr) << (p * 16u + 8u));
      }
      uvWords[(by * kFrameW + bx2 * 2u) >> 2] = packed;
    }
  }
  dsb();
}

inline uint8_t scaleQp(uint8_t qp, uint32_t scale) {
  uint32_t temp = (static_cast<uint32_t>(qp) * scale + 50u) / 100u;
  if (temp == 0u) temp = 1u;
  if (temp > 255u) temp = 255u;
  return static_cast<uint8_t>(temp);
}

void assembleJfifHeaderAndQTables(uint32_t width, uint32_t height, uint32_t quality,
                                  uint8_t *hdr,
                                  uint8_t *hwLumaQt, uint8_t *hwChromaQt) {
  if (quality < 5u) quality = 5u;
  if (quality > 100u) quality = 100u;
  const uint32_t scale = (quality < 50u) ? (5000u / quality) : (200u - 2u * quality);

  for (uint32_t i = 0; i < kJpegHdrSize; ++i) hdr[i] = 0u;

  const uint8_t app0[20] = {
    0xff, 0xd8,
    0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46,
    0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01,
    0x00, 0x00
  };
  for (uint32_t i = 0; i < 20u; ++i) hdr[i] = app0[i];

  hdr[20] = 0xff; hdr[21] = 0xdb; hdr[22] = 0x00; hdr[23] = 0x84;
  hdr[24] = 0x00;
  hdr[89] = 0x01;
  for (uint32_t i = 0; i < 64u; ++i) {
    hdr[25u + i]   = scaleQp(kRefLumaQt[kZigzag[i]], scale);
    hwLumaQt[i]    = scaleQp(kRefLumaQt[kHwReorder[i]], scale);
    hdr[90u + i]   = scaleQp(kRefChromaQt[kZigzag[i]], scale);
    hwChromaQt[i]  = scaleQp(kRefChromaQt[kHwReorder[i]], scale);
  }

  const uint8_t sof0[19] = {
    0xff, 0xc0, 0x00, 0x11, 0x08,
    static_cast<uint8_t>((height >> 8) & 0xffu), static_cast<uint8_t>(height & 0xffu),
    static_cast<uint8_t>((width >> 8) & 0xffu),  static_cast<uint8_t>(width & 0xffu),
    0x03, 0x01, 0x22, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01
  };
  for (uint32_t i = 0; i < 19u; ++i) hdr[154u + i] = sof0[i];

  hdr[173] = 0xff; hdr[174] = 0xc4; hdr[175] = 0x00; hdr[176] = 0x1f; hdr[177] = 0x00;
  for (uint32_t i = 0; i < 28u; ++i) hdr[178u + i] = kLumaDcHt[i];

  hdr[206] = 0xff; hdr[207] = 0xc4; hdr[208] = 0x00; hdr[209] = 0xb5; hdr[210] = 0x10;
  for (uint32_t i = 0; i < 178u; ++i) hdr[211u + i] = kLumaAcHt[i];

  hdr[389] = 0xff; hdr[390] = 0xc4; hdr[391] = 0x00; hdr[392] = 0x1f; hdr[393] = 0x01;
  for (uint32_t i = 0; i < 28u; ++i) hdr[394u + i] = kChromaDcHt[i];

  hdr[422] = 0xff; hdr[423] = 0xc4; hdr[424] = 0x00; hdr[425] = 0xb5; hdr[426] = 0x11;
  for (uint32_t i = 0; i < 178u; ++i) hdr[427u + i] = kChromaAcHt[i];

  const uint8_t comSos[19] = {
    0xff, 0xfe, 0x00, 0x03, 0x00,
    0xff, 0xda, 0x00, 0x0c, 0x03, 0x01, 0x00, 0x02,
    0x11, 0x03, 0x11, 0x00, 0x3f, 0x00
  };
  for (uint32_t i = 0; i < 19u; ++i) hdr[605u + i] = comSos[i];
}

inline uint8_t readWcombByte(const volatile uint32_t *base32, uint32_t byteOff) {
  const uint32_t w = base32[byteOff >> 2];
  return static_cast<uint8_t>((w >> ((byteOff & 3u) * 8u)) & 0xffu);
}

bool runSingleJpegEncode(unsigned core, uint32_t quality, uint32_t &outJpegBytes, uint32_t &outIrqSt) {
  volatile uint32_t *v = gVepu[core];
  if (!v || !gSampleHeap) return false;

  uint8_t *coreScratch = gSampleHeap + kSampleCap + (core & 3u) * 1024u;
  uint8_t *hdr         = coreScratch;
  uint8_t *hwLumaQt    = coreScratch + 640u;
  uint8_t *hwChromaQt  = coreScratch + 704u;
  assembleJfifHeaderAndQTables(kFrameW, kFrameH, quality, hdr, hwLumaQt, hwChromaQt);

  uint8_t *slotVirt = gDmaVirt + kOffCoreBase + core * kCoreStride;
  volatile uint32_t *dst32 = reinterpret_cast<volatile uint32_t *>(slotVirt + kSlotDstJpg);
  for (uint32_t w = 0; w < kJpegHdrSize / 4u; ++w) {
    dst32[w] = static_cast<uint32_t>(hdr[4u * w + 0u]) |
               (static_cast<uint32_t>(hdr[4u * w + 1u]) << 8) |
               (static_cast<uint32_t>(hdr[4u * w + 2u]) << 16) |
               (static_cast<uint32_t>(hdr[4u * w + 3u]) << 24);
  }
  for (uint32_t w = 0; w < 4u; ++w) {
    dst32[(kJpegHdrSize / 4u) + w] = 0u;
  }
  dsb();

  const uint32_t slotIova  = gDmaPhysBase + kOffCoreBase + core * kCoreStride;
  const uint32_t srcYIova  = slotIova + kSlotSrcY;
  const uint32_t srcUvIova = slotIova + kSlotSrcUV;
  const uint32_t dstIova   = slotIova + kSlotDstJpg;

  // Reset encoder state cleanly (rockchip_vpu2_enc_reset)
  wr32(v, kVepuInterrupt, 0x1100u); // CLK_GATING_EN | DIS_BIT
  wr32(v, kVepuEncodeStart, 0u);
  wr32(v, kVepuAxiCtrl, 0u);

  // Switch to JPEG encoder mode BEFORE writing registers (rockchip_vpu2_hw_jpeg_enc.c)
  wr32(v, kVepuEncodeStart, (0x2u << 4));
  wr32(v, kVepuInLumaInfo, kFrameW);
  wr32(v, kVepuOverFill, 0u);
  wr32(v, kVepuEncCtrl1, (1u << 4)); // ROCKCHIP_VPU_ENC_FMT_YUV420SP (NV12)

  wr32(v, kVepuAddrOutStr, dstIova + kJpegHdrSize);
  wr32(v, kVepuStrBufLimit, kDstJpgCap - kJpegHdrSize);
  wr32(v, kVepuAddrInY, srcYIova);
  wr32(v, kVepuAddrInUV, srcUvIova);

  // Write Luma & Chroma quantization tables using aligned byte loads (no unaligned ldur)
  for (uint32_t i = 0; i < 16u; ++i) {
    const uint32_t reg = (static_cast<uint32_t>(hwLumaQt[4u * i + 0u]) << 24) |
                         (static_cast<uint32_t>(hwLumaQt[4u * i + 1u]) << 16) |
                         (static_cast<uint32_t>(hwLumaQt[4u * i + 2u]) << 8) |
                         static_cast<uint32_t>(hwLumaQt[4u * i + 3u]);
    wr32(v, kVepuLumaQuat0 + i * 4u, reg);
  }
  for (uint32_t i = 0; i < 16u; ++i) {
    const uint32_t reg = (static_cast<uint32_t>(hwChromaQt[4u * i + 0u]) << 24) |
                         (static_cast<uint32_t>(hwChromaQt[4u * i + 1u]) << 16) |
                         (static_cast<uint32_t>(hwChromaQt[4u * i + 2u]) << 8) |
                         static_cast<uint32_t>(hwChromaQt[4u * i + 3u]);
    wr32(v, kVepuChromaQuat0 + i * 4u, reg);
  }

  wr32(v, kVepuDataEndian, 0xfc000000u);
  wr32(v, kVepuAxiCtrl, (16u << 8));
  // Clear DIS_BIT so hardware latches FRAME_READY (0x2) | INTERRUPT_BIT (0x1); GICv3 SPIs 154..160 remain disabled at GICD
  wr32(v, kVepuInterrupt, 0x1000u);

  const uint32_t startVal = ((kFrameH / 16u) << 20) |
                            ((kFrameW / 16u) << 8) |
                            (1u << 6) |  // INTRA
                            (2u << 4) |  // FORMAT_JPEG
                            1u;          // ENCODE_ENABLE
  wr32(v, kVepuEncodeStart, startVal);

  uint32_t st = 0u;
  for (uint32_t spin = 0; spin < 100000u; ++spin) {
    st = rd32(v, kVepuInterrupt);
    if (st & 0x7fu) break;
    if (spin > 64u) IODelay(1);
  }
  outIrqSt = st;

  const uint32_t streamBits = rd32(v, kVepuStrBufLimit);
  wr32(v, kVepuInterrupt, 0x1000u);
  wr32(v, kVepuAxiCtrl, 0u);
  wr32(v, kVepuEncodeStart, 0u);

  if ((st & (1u << 1)) == 0u || (st & 0x78u) != 0u) {
    return false;
  }
  dsb();

  const uint32_t payloadBytes = streamBits / 8u;
  if (payloadBytes < 16u || kJpegHdrSize + payloadBytes > kDstJpgCap) {
    return false;
  }

  uint32_t totalBytes = kJpegHdrSize + payloadBytes;
  bool foundEoi = false;
  const uint32_t scanStart = (totalBytes > 16u) ? (totalBytes - 16u) : kJpegHdrSize;
  for (uint32_t pos = totalBytes - 2u; pos >= scanStart; --pos) {
    if (readWcombByte(dst32, pos) == 0xffu && readWcombByte(dst32, pos + 1u) == 0xd9u) {
      totalBytes = pos + 2u;
      foundEoi = true;
      break;
    }
  }
  if (!foundEoi) return false;
  if (readWcombByte(dst32, 0u) != 0xffu || readWcombByte(dst32, 1u) != 0xd8u) return false;

  outJpegBytes = totalBytes;
  return true;
}

void copyEncodedJpegToHeap(unsigned core, uint32_t jpegBytes) {
  if (!gSampleHeap || jpegBytes == 0u || jpegBytes > kSampleCap) return;
  uint8_t *slotVirt = gDmaVirt + kOffCoreBase + core * kCoreStride;
  const volatile uint32_t *src32 = reinterpret_cast<const volatile uint32_t *>(slotVirt + kSlotDstJpg);
  uint32_t *dst32 = reinterpret_cast<uint32_t *>(gSampleHeap);
  const uint32_t words = (jpegBytes + 3u) / 4u;
  for (uint32_t w = 0; w < words; ++w) {
    dst32[w] = src32[w];
  }
  gSampleLen = jpegBytes;
}

bool ensureHardwareInitializedLocked() {
  if (gHwInitDone) return gReadyMask == 0xfu;
  if (!gPmu) gPmu = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kPmuPhys, 0x4000, kIOMapInhibitCache));
  if (!gCru) gCru = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kCruPhys, 0x4000, kIOMapInhibitCache));
  if (!gPmu || !gCru || !gDmaVirt || !gSampleHeap) return false;

  if (!step1InitClocksAndPower()) {
    printf("rk3588-vpu: PD_VDPU clock/power init failed\n");
    return false;
  }

  for (unsigned c = 0; c < 4u; ++c) {
    if (!gVepu[c]) {
      gVepu[c] = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kVepuPhys[c], 0x4000, kIOMapInhibitCache));
      if (gVepu[c]) gVepuMmu[c] = gVepu[c] + (0x0800u / 4u);
    }
  }
  // Skip fused vepu@fdb50000 on RK3588S

  step3InitIommus();
  gBootPassMask = 0u;
  for (unsigned c = 0; c < 4u; ++c) {
    if (!(gReadyMask & (1u << c))) continue;
    prepareCoreNv12Surface(c);
    uint32_t jpgBytes = 0u, irqSt = 0u;
    if (runSingleJpegEncode(c, 90u, jpgBytes, irqSt)) {
      gBootJpegBytes[c] = jpgBytes;
      gBootPassMask |= (1u << c);
      __atomic_fetch_add(&gTotalFrames, 1u, __ATOMIC_RELAXED);
      if (c == 0u) copyEncodedJpegToHeap(0u, jpgBytes);
    } else {
      printf("rk3588-vpu: core%u selftest FAILED (irq=0x%x bytes=%u)\n", c, irqSt, jpgBytes);
    }
  }
  gHwInitDone = 1u;
  printf("rk3588-vpu: 4x VEPU121 @ 0xfdba0000..0xfdbac000 ready=0x%x vdpu_mmu=%u mmu=[0x%x,0x%x,0x%x,0x%x,0x%x] selftest=%s (0x%x, [%u,%u,%u,%u]B) /dev/rkvpu major=%d\n",
         gReadyMask, gVpu121Ready,
         gMmuStatus[0], gMmuStatus[1], gMmuStatus[2], gMmuStatus[3], gMmuStatus[4],
         (gBootPassMask == 0xfu) ? "PASS" : "WARN", gBootPassMask,
         gBootJpegBytes[0], gBootJpegBytes[1], gBootJpegBytes[2], gBootJpegBytes[3],
         gDevMajor);
  return gBootPassMask == 0xfu;
}

void vpuCoreWorkerMain(void *arg, wait_result_t) {
  const unsigned core = static_cast<unsigned>(reinterpret_cast<uintptr_t>(arg));
  uint32_t seenGen = 0u;
  for (;;) {
    IOLockLock(gWorkerLock);
    while (gWork[core].gen == seenGen) {
      IOLockSleep(gWorkerLock, const_cast<VpuWork *>(&gWork[core]), THREAD_UNINT);
    }
    seenGen = gWork[core].gen;
    const uint32_t iters = gWork[core].iters;
    const uint32_t qual  = gWork[core].quality;
    IOLockUnlock(gWorkerLock);

    const uint64_t t0 = nowUs();
    uint32_t errs = 0u;
    uint32_t lastBytes = 0u;
    for (uint32_t i = 0; i < iters; ++i) {
      uint32_t jb = 0u, st = 0u;
      if (!runSingleJpegEncode(core, qual, jb, st)) {
        ++errs;
        break;
      }
      lastBytes = jb;
    }
    const uint32_t us = static_cast<uint32_t>(nowUs() - t0);
    if (errs == 0u) {
      __atomic_fetch_add(&gTotalFrames, iters, __ATOMIC_RELAXED);
    }

    IOLockLock(gWorkerLock);
    gWork[core].elapsedUs = us > 0u ? us : 1u;
    gWork[core].jpegBytes = lastBytes;
    gWork[core].errors    = errs;
    gWork[core].doneGen   = seenGen;
    IOLockWakeup(gWorkerLock, const_cast<VpuWork *>(&gWork[0]), false);
    IOLockUnlock(gWorkerLock);
  }
}

int rkvpuOpenClose(dev_t, int, int, struct proc *) { return 0; }
int rkvpuStubWrite(dev_t, struct uio *uio, int) {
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
  firefly_cdev_sync_slot(2u);
  return 0;
}
int rkvpuStubStop(void *, int) { return 0; }
int rkvpuStubReset(int) { return 0; }
int rkvpuStubSelect(dev_t, int, void *, struct proc *) { return 1; }
int rkvpuStubMmap(dev_t, int64_t off, int prot) { return firefly_cdev_mmap_slot(2u, off, prot); }
void rkvpuStubStrategy(void *) {}

int rkvpuRead(dev_t, struct uio *uio, int) {
  if (!uio) return 22;
  if (!gBenchMutex || !gSampleHeap || gSampleLen == 0u) {
    char kbuf[640];
    size_t len = firefly_vpu_format(kbuf, sizeof(kbuf) - 2u);
    kbuf[len++] = 0x0a; kbuf[len] = 0;
    const off_t off0 = uio_offset(uio);
    if (off0 < 0 || static_cast<size_t>(off0) >= len) return 0;
    const user_ssize_t r0 = uio_resid(uio);
    if (r0 <= 0) return 0;
    const size_t av0 = len - static_cast<size_t>(off0);
    const int ch0 = (static_cast<size_t>(r0) < av0) ? static_cast<int>(r0) : static_cast<int>(av0);
    return uiomove(kbuf + off0, ch0, uio);
  }
  IOLockLock(gBenchMutex);
  const uint32_t avail = gSampleLen;
  const off_t off = uio_offset(uio);
  int err = 0;
  if (off >= 0 && static_cast<uint64_t>(off) < static_cast<uint64_t>(avail)) {
    const uint32_t rem = avail - static_cast<uint32_t>(off);
    const user_ssize_t resid = uio_resid(uio);
    if (resid > 0) {
      const int toCopy = (resid < static_cast<user_ssize_t>(rem)) ? static_cast<int>(resid) : static_cast<int>(rem);
      err = uiomove(reinterpret_cast<const char *>(gSampleHeap + off), toCopy, uio);
    }
  }
  IOLockUnlock(gBenchMutex);
  return err;
}

int rkvpuIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data || !gBenchMutex) return 22;

  if (cmd == FIREFLY_VPU_IOC_DIAG) {
    auto *d = reinterpret_cast<FireflyVpuDiagReq *>(data);
    IOLockLock(gBenchMutex);
    if (!gPmu) gPmu = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kPmuPhys, 0x4000, kIOMapInhibitCache));
    if (!gCru) gCru = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kCruPhys, 0x4000, kIOMapInhibitCache));
    if (d->step == 1u) {
      d->out_status = step1InitClocksAndPower() ? 1u : 0u;
      d->out_vals[0] = rd32(gPmu, kPmuStatus);
      d->out_vals[1] = rd32(gPmu, kPmuRepair);
      d->out_vals[2] = rd32(gCru, 0x0800u + 44u * 4u);
      d->out_vals[3] = rd32(gCru, 0x0800u + 45u * 4u);
    } else if (d->step == 2u) {
      for (unsigned c = 0; c < 4u; ++c) {
        if (!gVepu[c]) {
          gVepu[c] = reinterpret_cast<volatile uint32_t *>(mapPhysKernelVa(kVepuPhys[c], 0x4000, kIOMapInhibitCache));
          if (gVepu[c]) gVepuMmu[c] = gVepu[c] + (0x0800u / 4u);
        }
        d->out_vals[c] = gVepuMmu[c] ? rd32(gVepuMmu[c], 0x04) : 0xdead0000u;
      }
      d->out_status = 1u;
    } else if (d->step == 3u) {
      step3InitIommus();
      d->out_status = gReadyMask;
      for (unsigned c = 0; c < 4u; ++c) d->out_vals[c] = gMmuStatus[c];
    } else if (d->step == 4u) {
      prepareCoreNv12Surface(0u);
      uint32_t jb = 0u, st = 0u;
      d->out_status = runSingleJpegEncode(0u, 90u, jb, st) ? 1u : 0u;
      d->out_vals[0] = jb;
      d->out_vals[1] = st;
    } else if (d->step == 5u) {
      d->out_status = ensureHardwareInitializedLocked() ? 1u : 0u;
      d->out_vals[0] = gReadyMask;
      d->out_vals[1] = gBootPassMask;
    }
    IOLockUnlock(gBenchMutex);
    return 0;
  }

  if (cmd == FIREFLY_VPU_IOC_INFO) {
    IOLockLock(gBenchMutex);
    (void)ensureHardwareInitializedLocked();
    for (size_t z = 0; z < sizeof(FireflyVpuInfo); ++z) data[z] = 0;
    auto *info = reinterpret_cast<FireflyVpuInfo *>(data);
    info->magic = FIREFLY_VPU_MAGIC;
    info->ready_mask = gReadyMask;
    info->vpu121_ready = gVpu121Ready;
    for (unsigned i = 0; i < 5u; ++i) info->mmu_status[i] = gMmuStatus[i];
    info->aclk_mhz = gAclkMhz;
    info->boot_pass_mask = gBootPassMask;
    info->frame_w = kFrameW;
    info->frame_h = kFrameH;
    info->default_quality = 90u;
    for (unsigned c = 0; c < 4u; ++c) info->boot_jpeg_bytes[c] = gBootJpegBytes[c];
    info->total_frames = __atomic_load_n(&gTotalFrames, __ATOMIC_RELAXED);
    IOLockUnlock(gBenchMutex);
    return 0;
  }

  if (cmd == FIREFLY_VPU_IOC_SAMPLE) {
    IOLockLock(gBenchMutex);
    (void)ensureHardwareInitializedLocked();
    if (gReadyMask != 0xfu || !gSampleHeap) {
      IOLockUnlock(gBenchMutex);
      return 6;
    }
    auto *req = reinterpret_cast<FireflyVpuSampleReq *>(data);
    const unsigned core = req->core_index & 3u;
    const uint32_t qual = (req->quality == 0u) ? 90u : req->quality;
    uint32_t jb = 0u, st = 0u;
    const bool ok = runSingleJpegEncode(core, qual, jb, st);
    req->status = st;
    if (ok && jb <= kSampleCap) {
      copyEncodedJpegToHeap(core, jb);
      req->jpeg_bytes = jb;
      __atomic_fetch_add(&gTotalFrames, 1u, __ATOMIC_RELAXED);
      IOLockUnlock(gBenchMutex);
      return 0;
    }
    req->jpeg_bytes = 0u;
    IOLockUnlock(gBenchMutex);
    return 5;
  }

  if (cmd == FIREFLY_VPU_IOC_BENCH) {
    IOLockLock(gBenchMutex);
    (void)ensureHardwareInitializedLocked();
    if (gReadyMask != 0xfu || !gWorkerLock) {
      IOLockUnlock(gBenchMutex);
      return 6;
    }
    auto *req = reinterpret_cast<FireflyVpuBenchReq *>(data);
    const uint32_t mask = req->core_mask & 0xfu;
    uint32_t iters = req->iterations;
    const uint32_t qual = (req->quality == 0u) ? 90u : req->quality;
    if (mask == 0u) {
      IOLockUnlock(gBenchMutex);
      return 22;
    }
    if (iters == 0u) iters = 1u;
    if (iters > 2048u) iters = 2048u;

    uint32_t targetGen[4] = {};
    unsigned activeCores = 0u;
    const uint64_t wallT0 = nowUs();

    IOLockLock(gWorkerLock);
    for (unsigned c = 0; c < 4u; ++c) {
      if (mask & (1u << c)) {
        ++activeCores;
        gWork[c].iters = iters;
        gWork[c].quality = qual;
        targetGen[c] = gWork[c].gen + 1u;
        gWork[c].gen = targetGen[c];
        IOLockWakeup(gWorkerLock, const_cast<VpuWork *>(&gWork[c]), true);
      }
    }
    for (;;) {
      bool allDone = true;
      for (unsigned c = 0; c < 4u; ++c) {
        if ((mask & (1u << c)) && gWork[c].doneGen != targetGen[c]) {
          allDone = false;
          break;
        }
      }
      if (allDone) break;
      IOLockSleep(gWorkerLock, const_cast<VpuWork *>(&gWork[0]), THREAD_UNINT);
    }
    const uint32_t wallUs = static_cast<uint32_t>(nowUs() - wallT0);

    uint32_t totalErrs = 0u;
    uint64_t outBytesSum = 0ULL;
    for (unsigned c = 0; c < 4u; ++c) {
      if (mask & (1u << c)) {
        req->core_us[c]    = gWork[c].elapsedUs;
        req->jpeg_bytes[c] = gWork[c].jpegBytes;
        totalErrs         += gWork[c].errors;
        outBytesSum       += static_cast<uint64_t>(gWork[c].jpegBytes) * static_cast<uint64_t>(iters);
      } else {
        req->core_us[c]    = 0u;
        req->jpeg_bytes[c] = 0u;
      }
    }
    IOLockUnlock(gWorkerLock);

    req->elapsed_us      = wallUs > 0u ? wallUs : 1u;
    req->errors          = totalErrs;
    req->total_frames    = static_cast<uint64_t>(activeCores) * static_cast<uint64_t>(iters);
    req->total_pixels    = req->total_frames * static_cast<uint64_t>(kFramePixels);
    req->total_out_bytes = outBytesSum;

    const uint32_t fps  = static_cast<uint32_t>((req->total_frames * 1000000ULL) / static_cast<uint64_t>(req->elapsed_us));
    const uint32_t mpix = static_cast<uint32_t>(req->total_pixels / static_cast<uint64_t>(req->elapsed_us));
    if (mask == 0x1u) gLast1CoreFps = fps;
    if (mask == 0xfu) {
      gLast4CoreFps  = fps;
      gLast4CoreMpix = mpix;
    }

    IOLockUnlock(gBenchMutex);
    return 0;
  }

  return 25;
}

const struct cdevsw __attribute__((section("__DATA_CONST,__const"))) gRkvpuCdevsw = {
  rkvpuOpenClose, rkvpuOpenClose, rkvpuRead, rkvpuStubWrite,
  rkvpuIoctl, rkvpuStubStop, rkvpuStubReset, nullptr,
  rkvpuStubSelect, rkvpuStubMmap, rkvpuStubStrategy, nullptr, nullptr, 0
};

void vpuInitMain(void *, wait_result_t) {
  IOSleep(5000);
  gBenchMutex = IOLockAlloc();
  gWorkerLock = IOLockAlloc();
  gSampleHeap = static_cast<uint8_t *>(IOMalloc(kSampleCap + 4096u));
  gDmaVirt = firefly_alloc_low4g_dma(kVpuDmaSize, 0x000000ffffe00000ULL, &gDmaPhysBase);
  if (!gBenchMutex || !gWorkerLock || !gSampleHeap || !gDmaVirt) {
    printf("rk3588-vpu: failed to allocate heap or map DMA carveout\n");
    thread_terminate(current_thread());
    return;
  }
  for (size_t z = 0; z < (kSampleCap + 4096u) / 8u; ++z) {
    reinterpret_cast<uint64_t *>(gSampleHeap)[z] = 0ULL;
  }

  for (unsigned c = 0; c < 4u; ++c) {
    thread_t wt = nullptr;
    if (kernel_thread_start(vpuCoreWorkerMain, reinterpret_cast<void *>(static_cast<uintptr_t>(c)), &wt) == KERN_SUCCESS && wt) {
      char tname[24] = {};
      snprintf(tname, sizeof(tname), "rk3588-vpu-c%u", c);
      thread_set_thread_name(wt, tname);
      thread_deallocate(wt);
    }
  }

  firefly_vpu_register_dev();
  printf("rk3588-vpu: /dev/rkvpu registered (major=%d, 4 workers ready, lazy hardware bring-up armed)\n", gDevMajor);
  thread_terminate(current_thread());
}

} // namespace

extern "C" void firefly_vpu_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  const int major = cdevsw_add(-26, &gRkvpuCdevsw);
  if (major >= 0) {
    gDevMajor = major;
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, "rkvpu");
  }
}

extern "C" void firefly_vpu_start(void) {
  static bool started = false;
  if (started) return;
  unsigned disable = 0;
  if (PE_parse_boot_argn("firefly-no-vpu", &disable, sizeof(disable)) && disable == 1) return;
  started = true;
  thread_t t = nullptr;
  if (kernel_thread_start(vpuInitMain, nullptr, &t) == KERN_SUCCESS && t) {
    thread_set_thread_name(t, "rk3588-vpu-init");
    thread_deallocate(t);
  }
}

extern "C" size_t firefly_vpu_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  int n = snprintf(
      buf, cap,
      "ready_mask=0x%x vpu121_ready=%u aclk_mhz=%u mmu_status=[0x%x,0x%x,0x%x,0x%x,0x%x] "
      "frame=%ux%u boot_pass=0x%x boot_jpg_b=[%u,%u,%u,%u] total_frames=%u "
      "last_1core_fps=%u last_4core_fps=%u last_4core_mpix_s=%u",
      gReadyMask, gVpu121Ready, gAclkMhz,
      gMmuStatus[0], gMmuStatus[1], gMmuStatus[2], gMmuStatus[3], gMmuStatus[4],
      kFrameW, kFrameH, gBootPassMask,
      gBootJpegBytes[0], gBootJpegBytes[1], gBootJpegBytes[2], gBootJpegBytes[3],
      __atomic_load_n(&gTotalFrames, __ATOMIC_RELAXED),
      gLast1CoreFps, gLast4CoreFps, gLast4CoreMpix);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// Rk3588Npu: Native macOS Sequoia 15.8.3 3-Core 6 TOPS RK3588S RKNPU Accelerator Driver
//   1. Enables vdd_npu_s0 (RK8602@0x42 on I2C2) + BL31 SCMI_CLK_NPU (800 MHz) + SYS_PMU PD_NPU/NPUTOP/NPU1/NPU2
//   2. Ungates/deasserts all RKNN0/1/2 + NPUTOP CRU clocks/resets & maps 0xfdab0000 / 0xfdac0000 / 0xfdad0000
//   3. Programs 4-port rockchip,iommu-v2 (0xfdab9000..0xfdada000) over <4 GiB DMA carveout (0x30480000..0x304fffff)
//   4. Executes bit-exact 16x16 x 32->32 INT8 Convolution / MatMul (262,144 MACs = 524,288 ops/task) on CNA->CORE->DPU
//   5. Exposes /dev/rknpu (FIREFLY_NPU_IOC_INFO + 1-core & 3-core parallel FIREFLY_NPU_IOC_BENCH) & sysctl debug.firefly_npu

#include "Rk3588Npu.h"
#include "../../core/Rk3588Dvfs/Rk3588Scmi.h"
#include <IOKit/IOBufferMemoryDescriptor.h>
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <kern/clock.h>
#include <kern/thread.h>
#include <pexpert/pexpert.h>
#include <stdint.h>
#include <string.h>

#include "Rk3588NpuMatmulProg.inc"

extern "C" {
vm_offset_t ml_io_map(vm_offset_t phys_addr, vm_size_t size);
vm_offset_t ml_io_map_wcomb(vm_offset_t phys_addr, vm_size_t size);
uint32_t firefly_sensors_ensure_npu_rail(void);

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
extern "C" size_t firefly_npu_format(char *buf, size_t cap);

namespace {

constexpr uint64_t kPmuPhys     = 0xfd8d8000ULL;
constexpr uint64_t kCruPhys     = 0xfd7c0000ULL;
constexpr uint64_t kCorePhys[3] = { 0xfdab0000ULL, 0xfdac0000ULL, 0xfdad0000ULL };
constexpr uint64_t kMmuPhys[4]  = { 0xfdab9000ULL, 0xfdaba000ULL, 0xfdaca000ULL, 0xfdada000ULL };

// Dedicated <4 GiB DMA carveout: 0x30480000..0x304fffff (512 KiB)
constexpr uint32_t kNpuDmaSize  = 0x00080000u;

extern "C" uint8_t *firefly_alloc_low4g_dma(uint32_t bytes, uint64_t prefMask, uint32_t *outPhys) {
  const uint64_t masks[2] = { prefMask, 0x000000fffffff000ULL };
  for (unsigned m = 0; m < 2u; ++m) {
    if (m > 0u && masks[m] == masks[m - 1u]) continue;
    IOBufferMemoryDescriptor *d = IOBufferMemoryDescriptor::inTaskWithPhysicalMask(
        kernel_task,
        static_cast<IOOptionBits>(kIODirectionInOut) | static_cast<IOOptionBits>(kIOMemoryMapperNone) |
            kIOMemoryPhysicallyContiguous,
        bytes, masks[m]);
    if (!d) continue;
    if (d->prepare(kIODirectionInOut) != kIOReturnSuccess) { d->release(); continue; }
    IOByteCount segLen = 0u;
    const uint64_t pa = d->getPhysicalSegment(0u, &segLen, kIOMemoryMapperNone);
    if (!pa || segLen < bytes || (pa + bytes) > 0x100000000ULL ||
        (prefMask == 0x000000ffffe00000ULL && (pa & ~0x3fffffULL) != ((pa + bytes - 1ULL) & ~0x3fffffULL))) {
      d->complete(kIODirectionInOut); d->release(); continue;
    }
    // Flush & invalidate any dirty WB cache lines from prior page owner via cached mapping,
    // then map Normal Non-Cacheable (VM_WIMG_WCOMB) on kernel_map (0 B in 8 MiB io_submap).
    // Matches the original WC carveouts: allows unaligned memcpy AND stays coherent with dsb sy.
    IOMemoryMap *wb = d->createMappingInTask(kernel_task, 0, kIOMapAnywhere);
    if (wb) {
      const uintptr_t base = static_cast<uintptr_t>(wb->getVirtualAddress());
      for (uintptr_t a = base & ~63ULL; a < base + bytes; a += 64ULL) {
        __asm__ volatile("dc civac, %0" :: "r"(a) : "memory");
      }
      __asm__ volatile("dsb sy" ::: "memory");
      wb->release();
    }
    IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(
        static_cast<IOPhysicalAddress>(pa), bytes, kIODirectionInOut);
    if (!md) { d->complete(kIODirectionInOut); d->release(); continue; }
    IOMemoryMap *mm = md->createMappingInTask(kernel_task, 0, kIOMapAnywhere | kIOMapWriteCombineCache);
    if (!mm) { md->release(); d->complete(kIODirectionInOut); d->release(); continue; }
    if (outPhys) *outPhys = static_cast<uint32_t>(pa);
    return reinterpret_cast<uint8_t *>(mm->getVirtualAddress());
  }
  return nullptr;
}
uint32_t gDmaPhysBase = 0u;
constexpr uint32_t kOffIommuDt  = 0x00000u; // 4 KiB Directory Table (0x30480000)
constexpr uint32_t kOffIommuPt  = 0x01000u; // 4 KiB Page Table for 0x30400000..0x307fffff (0x30481000)
constexpr uint32_t kOffCoreBase = 0x10000u; // 0x30490000 + core * 0x20000 (128 KiB per core)
constexpr uint32_t kCoreStride  = 0x20000u;

// Per-core offsets inside its 128 KiB slot
constexpr uint32_t kSlotRegcmd     = 0x00000u; // 4 KiB (single task template)
constexpr uint32_t kSlotInput      = 0x01000u; // 8 KiB + 8 KiB zero slack for NVDLA E4 over-read
constexpr uint32_t kSlotWeights    = 0x05000u; // 2 KiB
constexpr uint32_t kSlotBiases     = 0x06000u; // 256 B
constexpr uint32_t kSlotOutput     = 0x08000u; // 8 KiB (final task output, poisoned before bench)
constexpr uint32_t kSlotChainBase  = 0x0a000u; // 64 * 1056 B = 67,584 B (0x0a000..0x1a7ff)
constexpr uint32_t kSlotScratchOut = 0x1a800u; // 8 KiB (intermediate chained tasks 0..N-2)
constexpr uint32_t kMaxChainTasks  = 64u;
constexpr uint32_t kRegcmdBytes    = kRktMatmulRegcmdWords * static_cast<uint32_t>(sizeof(uint64_t));
constexpr uint32_t kRegcmdAmount   = (kRktMatmulRegcmdWords + 1u) / 2u - 1u;

// SYS_PMU offsets (0xfd8d8000)
constexpr uint32_t kPmuReq    = 0x10c;
constexpr uint32_t kPmuAck    = 0x118;
constexpr uint32_t kPmuIdle   = 0x120;
constexpr uint32_t kPmuPwr    = 0x14c;
constexpr uint32_t kPmuRepair = 0x290;

// RKNPU core register offsets
constexpr uint32_t kRegPcVersion        = 0x0000;
constexpr uint32_t kRegPcVersionNum     = 0x0004;
constexpr uint32_t kRegPcOpEnable       = 0x0008;
constexpr uint32_t kRegPcBaseAddress    = 0x0010;
constexpr uint32_t kRegPcRegAmounts     = 0x0014;
constexpr uint32_t kRegPcIntMask        = 0x0020;
constexpr uint32_t kRegPcIntClear       = 0x0024;
constexpr uint32_t kRegPcIntRawStatus   = 0x002c;
constexpr uint32_t kRegPcTaskCon        = 0x0030;
constexpr uint32_t kRegPcTaskDmaBase    = 0x0034;
constexpr uint32_t kRegPcTaskStatus     = 0x003c;
constexpr uint32_t kRegCnaSPointer      = 0x1004;
constexpr uint32_t kRegCoreSPointer     = 0x3004;
constexpr uint32_t kRegDpuSPointer      = 0x4004;
constexpr uint32_t kRegDpuRdmaSPointer  = 0x5004;
constexpr uint32_t kRegGlobalOpEnable   = 0xf008;

constexpr uint64_t kMacsPerTask = 16ULL * 16ULL * 32ULL * 32ULL; // 262,144 MACs = 524,288 INT8 ops

const char __attribute__((section("__DATA_CONST,__const"))) kNpuStrInit[] = "rk3588-npu: 3-core RKNPU @ 0xfdab0000 ready=0x%x ver=[0x%08x,0x%08x,0x%08x] clk=%uMHz rail=%umV mmu=[0x%x,0x%x,0x%x,0x%x] mode=%s chain=%u(tcnt=%u,st=0x%x) boot_selftest=%s (0x%x) axi=[rd:%u,wt:%u,wr:%u] /dev/rknpu major=%d\n";
const char __attribute__((section("__DATA_CONST,__const"))) kNpuStrFail[] = "rk3588-npu: failed to map PMU/CRU/DMA carveout\n";
const char __attribute__((section("__DATA_CONST,__const"))) kNpuStrCal[]  = "rk3588-npu: calibrate best=%u\n";
const char __attribute__((section("__DATA_CONST,__const"))) kNpuStrFmt[]  = "ready_mask=0x%x version=[0x%08x,0x%08x,0x%08x] ver_num=[0x%x,0x%x,0x%x] freq_mhz=%u rail_mv=%u mmu_status=[0x%x,0x%x,0x%x,0x%x] mode=%s chain=%u boot_pass=0x%x total_jobs=%u axi_rd=%u axi_wt=%u axi_wr=%u last_1core_gops=%u.%03u last_3core_gops=%u.%03u";
const char __attribute__((section("__DATA_CONST,__const"))) kNpuStrDev[]  = "rknpu";
const char __attribute__((section("__DATA_CONST,__const"))) kNpuStrBoot[] = "firefly-no-npu";
const char __attribute__((section("__DATA_CONST,__const"))) kNpuStrThr[]  = "rk3588-npu-init";
const char __attribute__((section("__DATA_CONST,__const"))) kNpuStrCThr[] = "rk3588-npu-c%u";
const char __attribute__((section("__DATA_CONST,__const"))) kNpuStrPc[]   = "pc_dma";
const char __attribute__((section("__DATA_CONST,__const"))) kNpuStrMmio[] = "hw_mmio_dma";
const char __attribute__((section("__DATA_CONST,__const"))) kNpuStrPass[] = "PASS";
const char __attribute__((section("__DATA_CONST,__const"))) kNpuStrWarn[] = "WARN";

volatile uint32_t *gPmu = nullptr;
volatile uint32_t *gCru = nullptr;
volatile uint32_t *gCore[3] = {};
volatile uint32_t *gMmu[4] = {};
uint8_t *gDmaVirt = nullptr;

IOLock *gBenchMutex = nullptr;
IOLock *gWorkerLock = nullptr;

volatile uint32_t gDomainOkMask = 0;
volatile uint32_t gReadyMask = 0;
volatile uint32_t gBootPassMask = 0;
volatile uint32_t gHwVersion[3] = {};
volatile uint32_t gHwVerNum[3] = {};
volatile uint32_t gMmuStatus[4] = {};
volatile uint32_t gRailMv = 0;
volatile uint32_t gFreqMhz = 0;
volatile uint32_t gSubmitMode = 1; // 1 = PC_DMA, 2 = HW_MMIO_DMA
volatile uint32_t gChainEnabled = 0;
volatile uint32_t gChainUsesTaskCount = 0;
volatile uint32_t gChainProbeTaskSt = 0;
volatile uint32_t gOutScaleCfg = 1;
volatile uint32_t gOutShiftCfg = 0;
volatile uint32_t gTotalJobs = 0;
volatile uint32_t gLastDtRd = 0;
volatile uint32_t gLastWtRd = 0;
volatile uint32_t gLastDtWr = 0;
volatile uint32_t gLast1CoreGopsMilli = 0;
volatile uint32_t gLast3CoreGopsMilli = 0;
volatile int gDevMajor = -1;

// Parallel worker state
struct CoreWork {
  volatile uint32_t gen;
  volatile uint32_t doneGen;
  volatile uint32_t iters;
  volatile uint32_t elapsedUs;
  volatile uint32_t mismatches;
  volatile uint32_t dtRd;
  volatile uint32_t wtRd;
  volatile uint32_t dtWr;
} gWork[3] = {};

inline void dsb() { __asm__ volatile("dsb sy" ::: "memory"); }
inline uint32_t rd32(volatile uint32_t *b, uint32_t off) { return b[off / 4]; }
inline void wr32Raw(volatile uint32_t *b, uint32_t off, uint32_t v) {
  b[off / 4] = v;
}
inline void wr32(volatile uint32_t *b, uint32_t off, uint32_t v) {
  b[off / 4] = v;
  dsb();
}

static uint8_t gRefOutBuf[3][8192];

void dmaZero(void *ptr, size_t bytes) {
  volatile uint32_t *p = reinterpret_cast<volatile uint32_t *>(ptr);
  const size_t words = bytes / 4;
  for (size_t i = 0; i < words; ++i) p[i] = 0u;
  __asm__ volatile("dsb sy" ::: "memory");
}

void dmaFill32(void *ptr, uint32_t v32, size_t bytes) {
  volatile uint32_t *p = reinterpret_cast<volatile uint32_t *>(ptr);
  const size_t words = bytes / 4;
  for (size_t i = 0; i < words; ++i) p[i] = v32;
  __asm__ volatile("dsb sy" ::: "memory");
}

void dmaSync(const volatile void *ptr, size_t len) {
  (void)ptr; (void)len;
  __asm__ volatile("dsb sy" ::: "memory");
}

uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000;
}

void cruUngate(unsigned id) {
  const uint32_t off = 0x0800u + (id / 16u) * 4u;
  const uint32_t bit = id % 16u;
  wr32(gCru, off, (1u << (bit + 16u)));
}

void cruDeassertReset(unsigned id) {
  const uint32_t off = 0x0a00u + (id / 16u) * 4u;
  const uint32_t bit = id % 16u;
  wr32(gCru, off, (1u << (bit + 16u)));
}

bool powerOnDomain(uint32_t pwrBit, int statusBit, int memBit, int repairBit, int idleBit) {
  // If mem_status_offset (0x1f8) shows mem already on while domain is off, toggle mem_pwr_offset (0x1a0) per rockchip_do_pmu_set_power_domain
  if (memBit >= 0 && (rd32(gPmu, kPmuPwr) & (1u << pwrBit))) {
    if ((rd32(gPmu, 0x1f8u) & (1u << memBit)) == 0) {
      wr32(gPmu, 0x1a0u, (1u << (pwrBit + 16u)) | (1u << pwrBit));
      IODelay(20);
    }
    wr32(gPmu, 0x1a0u, (1u << (pwrBit + 16u)));
    IODelay(20);
  }
  // Power switch ON (clear bit in kPmuPwr 0x14c via HIWORD mask)
  wr32(gPmu, kPmuPwr, (1u << (pwrBit + 16u)));
  {
    const uint64_t dl = nowUs() + 30000;
    while (nowUs() < dl) {
      const bool stOk = (statusBit < 0) || ((rd32(gPmu, 0x180u) & (1u << statusBit)) == 0);
      const bool rpOk = (repairBit < 0) || ((rd32(gPmu, kPmuRepair) & (1u << repairBit)) != 0);
      if (stOk && rpOk) break;
      IODelay(5);
    }
  }
  if (memBit >= 0) {
    wr32(gPmu, 0x1a0u, (1u << (pwrBit + 16u)));
    const uint64_t dl = nowUs() + 20000;
    while (nowUs() < dl) {
      if ((rd32(gPmu, 0x1f8u) & (1u << memBit)) == 0) break;
      IODelay(5);
    }
  }
  if (repairBit >= 0 && ((rd32(gPmu, kPmuRepair) & (1u << repairBit)) == 0)) {
    return false;
  }
  if (idleBit >= 0) {
    wr32(gPmu, kPmuReq, (1u << (idleBit + 16u))); // clear idle req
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

void initNpuClocksAndPower() {
  gRailMv = firefly_sensors_ensure_npu_rail();
  IODelay(500); // vdd_npu_s0 500 us ramp

  // 1. Enable SCMI_CLK_NPU (id=6) at its boot-safe 200 MHz GPLL rate BEFORE touching PVTPLL
  {
    const uint32_t cfgTx[2] = { kRk3588ScmiClkNpu, 1u };
    unsigned rxWords = 0;
    int32_t st = 0;
    (void)rk3588_scmi_call(0x14, 0x07, cfgTx, 2, nullptr, 0, &rxWords, &st);
  }

  // 2. Ungate ONLY top-level always-on root clocks in GATE_CON29 before PD transitions
  const unsigned rootGates[] = { 464, 465, 467, 468 };
  for (unsigned g : rootGates) cruUngate(g);
  IODelay(20);

  // 3. Power on parent PD_NPU (8), then PD_NPUTOP (9), then ungate/deassert NPUTOP + PVTPLL + RKNN0
  const bool pdParent = powerOnDomain(1, 1, -1, -1, -1);
  const bool pdTop    = pdParent && powerOnDomain(3, -1, 11, 2, 1);
  if (pdTop) {
    const unsigned topGates[] = { 469, 476, 477, 478, 479, 480, 481, 482, 483, 485, 486, 487, 488, 489 };
    for (unsigned g : topGates) cruUngate(g);
    IODelay(20);
    const unsigned topResets[] = { 467, 469, 476, 477, 478, 480, 482, 483, 486, 487, 488, 489 };
    for (unsigned r : topResets) cruDeassertReset(r);
    IODelay(30);
  }

  // 4. Power on PD_NPU1 (10), then ungate/deassert RKNN1 (GATE_CON27 / SOFTRST_CON27)
  const bool pd1 = pdTop && powerOnDomain(4, -1, 12, 3, 2);
  if (pd1) {
    const unsigned c1Ids[] = { 432, 433, 434, 435 };
    for (unsigned g : c1Ids) cruUngate(g);
    IODelay(10);
    for (unsigned r : c1Ids) cruDeassertReset(r);
    IODelay(20);
  }

  // 5. Power on PD_NPU2 (11), then ungate/deassert RKNN2 (GATE_CON28 / SOFTRST_CON28)
  const bool pd2 = pdTop && powerOnDomain(5, -1, 13, 4, 3);
  if (pd2) {
    const unsigned c2Ids[] = { 448, 449, 450, 451 };
    for (unsigned g : c2Ids) cruUngate(g);
    IODelay(10);
    for (unsigned r : c2Ids) cruDeassertReset(r);
    IODelay(20);
  }

  gDomainOkMask = (pdTop ? 1u : 0u) | (pd1 ? 2u : 0u) | (pd2 ? 4u : 0u);

  // 6. Now that PD_NPUTOP + NPU_PVTPLL + NPU_GRF are powered and out of reset, switch SCMI_CLK_NPU to 1000 MHz
  //    (RK3588S OPP 1000 MHz requires ~787.5-800 mV; vdd_npu_s0 RK8602 is already supplying 837 mV).
  if (pdTop) {
    (void)rk3588_scmi_clock_rate_set(kRk3588ScmiClkNpu, 1000000000ULL);
    IODelay(100);
    uint64_t hz = 0;
    if (rk3588_scmi_clock_rate_get(kRk3588ScmiClkNpu, &hz) == 0 && hz > 0) {
      gFreqMhz = static_cast<uint32_t>(hz / 1000000ULL);
    }
  }
}

void initNpuIommu() {
  uint32_t *dt = reinterpret_cast<uint32_t *>(gDmaVirt + kOffIommuDt);
  uint32_t *pt = reinterpret_cast<uint32_t *>(gDmaVirt + kOffIommuPt);
  dmaZero(dt, 4096);
  dmaZero(pt, 4096);

  // DTE index for 0x30400000..0x307fffff = 0x30400000 >> 22 = 193
  const uint32_t ptPhys = gDmaPhysBase + kOffIommuPt;
  const uint32_t winBase = gDmaPhysBase & ~0x3fffffu;
  dt[winBase >> 22] = (ptPhys & 0xfffff000u) | 1u; // RK_DTE_PT_VALID
  for (uint32_t i = 0; i < 1024; ++i) {
    const uint32_t pagePa = winBase + (i << 12);
    pt[i] = (pagePa & 0xfffff000u) | 7u; // VALID | READABLE | WRITABLE
  }
  dmaSync(dt, 4096);
  dmaSync(pt, 4096);

  const uint32_t dteAddrReg = ((gDmaPhysBase + kOffIommuDt) & 0xfffff000u) | 1u;
  for (unsigned m = 0; m < 4; ++m) {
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

int8_t clampS8(int32_t v) {
  if (v > 127) return 127;
  if (v < -128) return -128;
  return static_cast<int8_t>(v);
}

volatile uint32_t gWtLayoutCfg = 1;
volatile uint32_t gBiasBypassCfg = 1;

void prepareCoreBuffers(unsigned core, uint32_t outScale, uint32_t outShift, uint32_t wtLayout = 1u, uint32_t biasBypass = 1u) {
  uint8_t *slotVirt = gDmaVirt + kOffCoreBase + core * kCoreStride;
  const uint32_t slotIova = gDmaPhysBase + kOffCoreBase + core * kCoreStride;

  dmaZero(slotVirt, kCoreStride);

  volatile int8_t *inBuf  = reinterpret_cast<volatile int8_t *>(slotVirt + kSlotInput);
  volatile int8_t *wtBuf  = reinterpret_cast<volatile int8_t *>(slotVirt + kSlotWeights);
  volatile int32_t *bsBuf = reinterpret_cast<volatile int32_t *>(slotVirt + kSlotBiases);
  int8_t *refOut = reinterpret_cast<int8_t *>(gRefOutBuf[core]);
  volatile uint64_t *rcmd = reinterpret_cast<volatile uint64_t *>(slotVirt + kSlotRegcmd);

  int8_t aLinear[256][32];
  int8_t wLinear[32][32];
  for (unsigned pix = 0; pix < 256; ++pix) {
    for (unsigned ic = 0; ic < 32; ++ic) {
      const uint32_t h = (pix * 131u + ic * 37u + core * 53u + 19u) & 0xffu;
      const int8_t val = static_cast<int8_t>(int(h % 7u) - 3);
      aLinear[pix][ic] = val;
      // NVDLA NC1HWC0 (C0=16): [IC/16][256][16]
      inBuf[(ic / 16u) * (256u * 16u) + pix * 16u + (ic % 16u)] = val;
    }
  }
  for (unsigned oc = 0; oc < 32; ++oc) {
    const int32_t bval = biasBypass ? 0 : int32_t((int((oc * 17u + core * 11u) % 41u)) - 20);
    bsBuf[oc] = bval;
    for (unsigned ic = 0; ic < 32; ++ic) {
      const uint32_t h = (oc * 73u + ic * 29u + core * 41u + 7u) & 0xffu;
      const int8_t val = static_cast<int8_t>(int(h % 5u) - 2);
      wLinear[oc][ic] = val;
      unsigned widx = oc * 32u + ic;
      if (wtLayout == 1u) {
        // Mesa rkt_coefs.c RK3588 INT8 brick: [OC/32][IC/16][oc%32][ic%16]
        widx = (oc / 32u) * 1024u + (ic / 16u) * 512u + (oc % 32u) * 16u + (ic % 16u);
      } else if (wtLayout == 2u) {
        // [OC/16][IC/16][oc%16][ic%16]
        widx = (oc / 16u) * 512u + (ic / 16u) * 256u + (oc % 16u) * 16u + (ic % 16u);
      } else if (wtLayout == 3u) {
        // [OC/16][IC/32][ic%32][oc%16]
        widx = (oc / 16u) * 512u + ic * 16u + (oc % 16u);
      } else if (wtLayout == 4u) {
        // NVDLA INT8 32x32 byte-pair brick: [OC/32][IC/32][(oc%32)/2][ic%32][oc%2]
        widx = ((oc % 32u) / 2u) * 64u + (ic % 32u) * 2u + (oc % 2u);
      }
      wtBuf[widx] = val;
    }
  }

  for (unsigned pix = 0; pix < 256; ++pix) {
    for (unsigned oc = 0; oc < 32; ++oc) {
      int32_t acc = biasBypass ? 0 : bsBuf[oc];
      for (unsigned ic = 0; ic < 32; ++ic) {
        acc += int32_t(aLinear[pix][ic]) * int32_t(wLinear[oc][ic]);
      }
      refOut[(oc / 16u) * (256u * 16u) + pix * 16u + (oc % 16u)] = clampS8(acc);
    }
  }

  const uint32_t inIova  = slotIova + kSlotInput;
  const uint32_t wtIova  = slotIova + kSlotWeights;
  const uint32_t bsIova  = slotIova + kSlotBiases;
  const uint32_t outIova = slotIova + kSlotOutput;

  for (unsigned i = 0; i < kRktMatmulRegcmdWords; ++i) {
    uint64_t w = kRktMatmulRegcmdTemplate[i];
    const uint32_t reg = static_cast<uint32_t>(w & 0xffffULL);
    const uint32_t val = static_cast<uint32_t>((w >> 16) & 0xffffffffULL);
    if (val == 0x11111110u) {
      w = (w & 0xffff00000000ffffULL) | (static_cast<uint64_t>(inIova) << 16);
    } else if (val == 0x22222220u) {
      w = (w & 0xffff00000000ffffULL) | (static_cast<uint64_t>(wtIova) << 16);
    } else if (val == 0x33333330u) {
      w = (w & 0xffff00000000ffffULL) | (static_cast<uint64_t>(outIova) << 16);
    } else if (val == 0x44444440u) {
      w = (w & 0xffff00000000ffffULL) | (static_cast<uint64_t>(bsIova) << 16);
    } else if (reg == 0x4040u && biasBypass) { // REG_DPU_BS_CFG: BS_BYPASS(bit 1) | BS_RELU_BYPASS(bit 6) | BS_MUL_BYPASS(bit 4) | BS_ALU_BYPASS(bit 0)
      w = (w & 0xffff00000000ffffULL) | (static_cast<uint64_t>(0x53u) << 16);
    } else if (reg == 0x501cu && biasBypass) { // REG_DPU_RDMA_RDMA_BRDMA_CFG: BRDMA_DISABLE(bit 0 = 1)
      w = (w & 0xffff00000000ffffULL) | (static_cast<uint64_t>(0x1u) << 16);
    } else if (reg == 0x4084u) {
      w = (w & 0xffff00000000ffffULL) | (static_cast<uint64_t>(outScale) << 16);
    } else if (reg == 0x4088u) {
      w = (w & 0xffff00000000ffffULL) | (static_cast<uint64_t>(outShift) << 16);
    }
    rcmd[i] = w;
  }

  dmaSync(slotVirt, 0xc000u);
}

void buildChainForCore(unsigned core, uint32_t batch) {
  if (batch == 0u) return;
  if (batch > kMaxChainTasks) batch = kMaxChainTasks;
  uint8_t *slotVirt = gDmaVirt + kOffCoreBase + core * kCoreStride;
  const uint32_t slotIova = gDmaPhysBase + kOffCoreBase + core * kCoreStride;
  const uint32_t chainIova = slotIova + kSlotChainBase;
  const uint32_t outIova = slotIova + kSlotOutput;
  const uint32_t scratchIova = slotIova + kSlotScratchOut;
  const volatile uint64_t *src = reinterpret_cast<const volatile uint64_t *>(slotVirt + kSlotRegcmd);
  volatile uint64_t *chainBase = reinterpret_cast<volatile uint64_t *>(slotVirt + kSlotChainBase);

  for (uint32_t t = 0; t < batch; ++t) {
    volatile uint64_t *dst = chainBase + static_cast<size_t>(t) * kRktMatmulRegcmdWords;
    const uint32_t dstIova = (t + 1u == batch) ? outIova : scratchIova;
    for (unsigned i = 0; i < kRktMatmulRegcmdWords; ++i) {
      uint64_t w = src[i];
      if ((w & 0xffffULL) == 0x4020u) {
        w = (w & 0xffff00000000ffffULL) | (static_cast<uint64_t>(dstIova) << 16);
      }
      dst[i] = w;
    }
    if (t + 1u < batch) {
      const uint32_t nextIova = chainIova + (t + 1u) * kRegcmdBytes;
      dst[kRktMatmulRegcmdWords - 4u] =
          (0x0101ULL << 48) | (static_cast<uint64_t>(nextIova) << 16) | 0x0010ULL; // PC_BASE_ADDRESS
      dst[kRktMatmulRegcmdWords - 3u] =
          (0x0101ULL << 48) | (static_cast<uint64_t>(kRegcmdAmount) << 16) | 0x0014ULL; // PC_REGISTER_AMOUNTS
    } else {
      dst[kRktMatmulRegcmdWords - 4u] = 0x0000000000000000ULL; // TARGET_NONE chain seal
      dst[kRktMatmulRegcmdWords - 3u] = 0x0101000000000014ULL;
    }
  }
  dmaSync(const_cast<const uint64_t *>(chainBase), static_cast<size_t>(batch) * kRegcmdBytes);
}

bool runChainedPcDma(unsigned core, uint32_t batch, uint32_t *outTaskSt) {
  volatile uint32_t *c = gCore[core];
  if (!c || batch == 0u || batch > kMaxChainTasks) return false;
  const uint32_t chainIova = gDmaPhysBase + kOffCoreBase + core * kCoreStride + kSlotChainBase;
  const uint32_t extraBit = 0x10000000u * core;

  wr32Raw(c, kRegPcOpEnable, 0u);
  wr32Raw(c, kRegPcBaseAddress, 0x1u);
  wr32Raw(c, kRegCnaSPointer, 0xeu | extraBit);
  wr32Raw(c, kRegCoreSPointer, 0xeu | extraBit);
  wr32Raw(c, kRegPcBaseAddress, chainIova);
  wr32Raw(c, kRegPcRegAmounts, kRegcmdAmount);
  wr32Raw(c, kRegPcIntMask, 0x300u);
  wr32Raw(c, kRegPcIntClear, 0x1ffffu);
  wr32Raw(c, kRegPcTaskCon, 0x7000u | batch);
  wr32Raw(c, kRegPcTaskDmaBase, 0u);
  dsb();
  wr32Raw(c, kRegPcOpEnable, 1u);

  uint64_t spanTicks = 0;
  nanoseconds_to_absolutetime(200000000ULL, &spanTicks);
  const uint64_t dl = mach_absolute_time() + spanTicks;
  bool done = false;
  uint32_t lastSt = 0;
  const bool needCount = (gChainUsesTaskCount != 0u);
  while (mach_absolute_time() < dl) {
    const uint32_t raw = rd32(c, kRegPcIntRawStatus);
    if (raw & 0x3000u) break;
    if (raw & 0x300u) {
      lastSt = rd32(c, kRegPcTaskStatus);
      if (!needCount || (lastSt & 0xfffu) >= batch) {
        done = true;
        break;
      }
    }
    __asm__ volatile("yield" ::: "memory");
  }
  wr32Raw(c, kRegPcOpEnable, 0u);
  wr32Raw(c, kRegPcIntClear, 0x1ffffu);
  dsb();
  if (outTaskSt) *outTaskSt = lastSt;
  return done;
}

bool runPcDmaHoistedBatch(unsigned core, uint32_t iters) {
  volatile uint32_t *c = gCore[core];
  if (!c) return false;
  const uint32_t slotIova = gDmaPhysBase + kOffCoreBase + core * kCoreStride;
  const uint32_t extraBit = 0x10000000u * core;

  wr32Raw(c, kRegPcOpEnable, 0u);
  wr32Raw(c, kRegPcBaseAddress, 0x1u);
  wr32Raw(c, kRegCnaSPointer, 0xeu | extraBit);
  wr32Raw(c, kRegCoreSPointer, 0xeu | extraBit);
  wr32Raw(c, kRegPcBaseAddress, slotIova + kSlotRegcmd);
  wr32Raw(c, kRegPcRegAmounts, kRegcmdAmount);
  wr32Raw(c, kRegPcIntMask, 0x300u);
  wr32Raw(c, kRegPcTaskDmaBase, 0u);
  dsb();

  uint64_t spanTicks = 0;
  nanoseconds_to_absolutetime(50000000ULL, &spanTicks);
  for (uint32_t i = 0; i < iters; ++i) {
    wr32Raw(c, kRegPcIntClear, 0x1ffffu);
    wr32Raw(c, kRegPcTaskCon, 0x7001u);
    dsb();
    wr32Raw(c, kRegPcOpEnable, 1u);
    const uint64_t dl = mach_absolute_time() + spanTicks;
    bool done = false;
    while (mach_absolute_time() < dl) {
      const uint32_t raw = rd32(c, kRegPcIntRawStatus);
      if (raw & 0x300u) {
        done = true;
        break;
      }
      if (raw & 0x3000u) break;
      __asm__ volatile("yield" ::: "memory");
    }
    if (!done) {
      wr32Raw(c, kRegPcOpEnable, 0u);
      wr32Raw(c, kRegPcIntClear, 0x1ffffu);
      dsb();
      return false;
    }
  }
  wr32Raw(c, kRegPcOpEnable, 0u);
  wr32Raw(c, kRegPcIntClear, 0x1ffffu);
  dsb();
  return true;
}

bool runSingleDispatch(unsigned core, uint32_t mode, uint32_t *dtRd, uint32_t *wtRd, uint32_t *dtWr) {
  volatile uint32_t *c = gCore[core];
  if (!c) return false;
  const uint32_t slotIova = gDmaPhysBase + kOffCoreBase + core * kCoreStride;
  const uint64_t *rcmd = reinterpret_cast<const uint64_t *>(gDmaVirt + kOffCoreBase + core * kCoreStride + kSlotRegcmd);
  const uint32_t extraBit = 0x10000000u * core;

  wr32(c, kRegPcOpEnable, 0u);
  wr32(c, kRegPcBaseAddress, 0x1u); // slave mode before CNA/CORE S_POINTER programming
  wr32(c, kRegCnaSPointer, 0xeu | extraBit);
  wr32(c, kRegCoreSPointer, 0xeu | extraBit);

  if (mode == 1u) {
    wr32(c, kRegPcBaseAddress, slotIova + kSlotRegcmd);
    wr32(c, kRegPcRegAmounts, (kRktMatmulRegcmdWords + 1u) / 2u - 1u);
    wr32(c, kRegPcIntMask, 0x300u);
    wr32(c, kRegPcIntClear, 0x1ffffu);
    wr32(c, kRegPcTaskCon, 0x7001u); // RESERVED_0(1) | TASK_COUNT_CLEAR(1) | TASK_PP_EN(1) | TASK_NUMBER(1)
    wr32(c, kRegPcTaskDmaBase, 0u);
    wr32(c, kRegPcOpEnable, 1u);
  } else {
    for (unsigned i = 0; i + 4 < kRktMatmulRegcmdWords; ++i) {
      const uint64_t w = rcmd[i];
      const uint32_t reg = static_cast<uint32_t>(w & 0xffffULL);
      const uint32_t val = static_cast<uint32_t>((w >> 16) & 0xffffffffULL);
      if (reg >= 0x1000u && reg < 0x8000u) {
        wr32(c, reg, val);
      }
    }
    wr32(c, kRegDpuSPointer, 0xeu);
    wr32(c, kRegDpuRdmaSPointer, 0xeu);
    wr32(c, kRegPcIntMask, 0x300u);
    wr32(c, kRegPcIntClear, 0x1ffffu);
    wr32(c, kRegPcTaskCon, 0x7001u);
    wr32(c, kRegGlobalOpEnable, 0x1du);
    wr32(c, kRegPcOpEnable, 1u);
  }

  const uint64_t dl = nowUs() + 50000;
  bool done = false;
  while (nowUs() < dl) {
    const uint32_t raw = rd32(c, kRegPcIntRawStatus);
    if (raw & 0x300u) { // DPU_0 | DPU_1
      done = true;
      break;
    }
    if (raw & 0x3000u) { // DMA_READ_ERROR | DMA_WRITE_ERROR
      break;
    }
    IODelay(2);
  }

  wr32(c, kRegPcOpEnable, 0u);
  wr32(c, kRegPcIntClear, 0x1ffffu);
  if (mode != 1u) {
    wr32(c, kRegGlobalOpEnable, 0u);
  }
  if (done) {
    if (dtRd) *dtRd = 8192u;
    if (wtRd) *wtRd = 1024u;
    if (dtWr) *dtWr = 8192u;
  }
  return done;
}

uint32_t countCoreMismatches(unsigned core) {
  uint8_t *slotVirt = gDmaVirt + kOffCoreBase + core * kCoreStride;
  volatile const uint8_t *outPtr = slotVirt + kSlotOutput;
  const uint8_t *refPtr = reinterpret_cast<const uint8_t *>(gRefOutBuf[core]);
  dmaSync(outPtr, 8192);
  uint32_t bad = 0;
  for (unsigned i = 0; i < 8192; ++i) {
    if (outPtr[i] != refPtr[i]) ++bad;
  }
  return bad;
}

bool calibrateAndSelfTest() {
  struct Candidate { uint32_t mode; uint32_t scale; uint32_t shift; uint32_t wtLayout; uint32_t biasBypass; };
  const Candidate cands[] = {
    {1u, 1u, 0u, 1u, 1u}, {1u, 1u, 0u, 0u, 1u}, {1u, 1u, 0u, 2u, 1u}, {1u, 1u, 0u, 3u, 1u}, {1u, 1u, 0u, 4u, 1u},
    {1u, 1u, 0u, 1u, 0u}, {1u, 1u, 0u, 0u, 0u},
    {2u, 1u, 0u, 1u, 1u}, {2u, 1u, 0u, 0u, 1u}, {2u, 1u, 0u, 2u, 1u}, {2u, 1u, 0u, 3u, 1u}, {2u, 1u, 0u, 4u, 1u},
  };

  bool found = false;
  uint32_t bestBad = 8192u;
  for (const auto &cand : cands) {
    prepareCoreBuffers(0, cand.scale, cand.shift, cand.wtLayout, cand.biasBypass);
    uint32_t dr = 0, wr = 0, dw = 0;
    if (runSingleDispatch(0, cand.mode, &dr, &wr, &dw)) {
      const uint32_t bad = countCoreMismatches(0);
      if (bad < bestBad) bestBad = bad;
      if (bad == 0) {
        gSubmitMode = cand.mode;
        gOutScaleCfg = cand.scale;
        gOutShiftCfg = cand.shift;
        gWtLayoutCfg = cand.wtLayout;
        gBiasBypassCfg = cand.biasBypass;
        gLastDtRd = dr;
        gLastWtRd = wr;
        gLastDtWr = dw;
        found = true;
        break;
      }
    }
  }
  if (!found) {
    printf(kNpuStrCal, bestBad);
    return false;
  }

  uint32_t passMask = 0;
  for (unsigned c = 0; c < 3; ++c) {
    if (!(gReadyMask & (1u << c))) continue;
    prepareCoreBuffers(c, gOutScaleCfg, gOutShiftCfg, gWtLayoutCfg, gBiasBypassCfg);
    uint32_t dr = 0, wr = 0, dw = 0;
    if (runSingleDispatch(c, gSubmitMode, &dr, &wr, &dw) && countCoreMismatches(c) == 0) {
      passMask |= (1u << c);
      gLastDtRd = dr;
      gLastWtRd = wr;
      gLastDtWr = dw;
      __atomic_fetch_add(&gTotalJobs, 1u, __ATOMIC_RELAXED);
    }
  }
  gBootPassMask = passMask;
  if (passMask == 0x7u && gSubmitMode == 1u) {
    uint8_t *out0 = gDmaVirt + kOffCoreBase + kSlotOutput;
    dmaFill32(out0, 0x5a5a5a5au, 8192);
    dmaSync(out0, 8192);
    buildChainForCore(0u, 4u);
    uint32_t st4 = 0;
    gChainUsesTaskCount = 0u;
    bool ch4Ok = runChainedPcDma(0u, 4u, &st4);
    gChainProbeTaskSt = st4;
    if (ch4Ok && countCoreMismatches(0u) == 0u) {
      const uint32_t usesCnt = ((st4 & 0xfffu) >= 4u) ? 1u : 0u;
      gChainUsesTaskCount = usesCnt;
      dmaFill32(out0, 0x5a5a5a5au, 8192);
      dmaSync(out0, 8192);
      buildChainForCore(0u, kMaxChainTasks);
      uint32_t st64 = 0;
      if (runChainedPcDma(0u, kMaxChainTasks, &st64) && countCoreMismatches(0u) == 0u) {
        gChainProbeTaskSt = st64;
        gChainEnabled = 1u;
      } else {
        gChainUsesTaskCount = 0u;
        gChainEnabled = 0u;
      }
    }
  }
  return passMask == 0x7u;
}

void npuCoreWorkerMain(void *arg, wait_result_t) {
  const unsigned core = static_cast<unsigned>(reinterpret_cast<uintptr_t>(arg));
  uint32_t seenGen = 0;
  for (;;) {
    IOLockLock(gWorkerLock);
    while (gWork[core].gen == seenGen) {
      IOLockSleep(gWorkerLock, const_cast<CoreWork *>(&gWork[core]), THREAD_UNINT);
    }
    seenGen = gWork[core].gen;
    const uint32_t iters = gWork[core].iters;
    IOLockUnlock(gWorkerLock);

    uint8_t *outPtr = gDmaVirt + kOffCoreBase + core * kCoreStride + kSlotOutput;
    const bool useChain = (gSubmitMode == 1u && gChainEnabled != 0u && iters >= 2u);
    const uint32_t fullChunk = (iters >= kMaxChainTasks) ? kMaxChainTasks : iters;
    const uint32_t tailChunk = (iters > kMaxChainTasks) ? (iters % kMaxChainTasks) : 0u;
    if (useChain && tailChunk == 0u) {
      buildChainForCore(core, fullChunk);
    }
    dmaFill32(outPtr, 0x5a5a5a5au, 8192);
    dmaSync(outPtr, 8192);

    const uint64_t t0 = nowUs();
    uint32_t dr = 0, wr = 0, dw = 0;
    uint32_t sumDr = 0, sumWr = 0, sumDw = 0;
    bool allOk = true;
    if (useChain) {
      uint32_t rem = iters;
      uint32_t lastBuilt = (tailChunk == 0u) ? fullChunk : 0u;
      while (rem > 0u) {
        const uint32_t chunk = (rem > kMaxChainTasks) ? kMaxChainTasks : rem;
        if (chunk != lastBuilt) {
          buildChainForCore(core, chunk);
          lastBuilt = chunk;
        }
        uint32_t st = 0;
        if (!runChainedPcDma(core, chunk, &st)) {
          allOk = false;
          break;
        }
        sumDr += 8192u * chunk;
        sumWr += 1024u * chunk;
        sumDw += 8192u * chunk;
        rem -= chunk;
      }
    } else if (gSubmitMode == 1u) {
      allOk = runPcDmaHoistedBatch(core, iters);
      if (allOk) {
        sumDr = 8192u * iters;
        sumWr = 1024u * iters;
        sumDw = 8192u * iters;
      }
    } else {
      for (uint32_t i = 0; i < iters; ++i) {
        if (!runSingleDispatch(core, gSubmitMode, &dr, &wr, &dw)) {
          allOk = false;
          break;
        }
        sumDr += dr;
        sumWr += wr;
        sumDw += dw;
      }
    }
    dr = sumDr; wr = sumWr; dw = sumDw;
    const uint32_t us = static_cast<uint32_t>(nowUs() - t0);
    const uint32_t bad = allOk ? countCoreMismatches(core) : 8192u;
    if (allOk) {
      __atomic_fetch_add(&gTotalJobs, iters, __ATOMIC_RELAXED);
    }

    IOLockLock(gWorkerLock);
    gWork[core].elapsedUs = us > 0 ? us : 1u;
    gWork[core].mismatches = bad;
    gWork[core].dtRd = dr;
    gWork[core].wtRd = wr;
    gWork[core].dtWr = dw;
    gWork[core].doneGen = seenGen;
    IOLockWakeup(gWorkerLock, &gWork[0], false);
    IOLockUnlock(gWorkerLock);
  }
}

int rknpuOpenClose(dev_t, int, int, struct proc *) { return 0; }
int rknpuRead(dev_t, struct uio *uio, int) {
  if (!uio) return 22;
  char kbuf[640];
  size_t len = firefly_npu_format(kbuf, sizeof(kbuf) - 2u);
  kbuf[len++] = 0x0a; kbuf[len] = 0;
  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<size_t>(off) >= len) return 0;
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  const int chunk = (static_cast<size_t>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail);
  return uiomove(kbuf + off, chunk, uio);
}
int rknpuWrite(dev_t, struct uio *uio, int) {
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
  firefly_cdev_sync_slot(0u);
  return 0;
}
int rknpuStubStop(void *, int) { return 0; }
int rknpuStubReset(int) { return 0; }
int rknpuStubSelect(dev_t, int, void *, struct proc *) { return 1; }
int rknpuStubMmap(dev_t, int64_t off, int prot) { return firefly_cdev_mmap_slot(0u, off, prot); }
void rknpuStubStrategy(void *) {}

int rknpuIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data) return 22; // EINVAL
  if (cmd == FIREFLY_NPU_IOC_INFO) {
    auto *info = reinterpret_cast<FireflyNpuInfo *>(data);
    memset(info, 0, sizeof(*info));
    info->magic = FIREFLY_NPU_MAGIC;
    info->ready_mask = gReadyMask;
    for (unsigned i = 0; i < 3; ++i) {
      info->hw_version[i] = gHwVersion[i];
      info->hw_ver_num[i] = gHwVerNum[i];
    }
    for (unsigned m = 0; m < 4; ++m) {
      info->mmu_status[m] = gMmuStatus[m];
    }
    info->rail_mv = gRailMv;
    info->submit_mode = gSubmitMode;
    info->boot_pass_mask = gBootPassMask;
    info->total_jobs = __atomic_load_n(&gTotalJobs, __ATOMIC_RELAXED);
    info->last_dt_rd = gLastDtRd;
    info->last_wt_rd = gLastWtRd;
    info->last_dt_wr = gLastDtWr;
    return 0;
  }

  if (cmd == FIREFLY_NPU_IOC_BENCH) {
    if (gReadyMask != 0x7u || !gBenchMutex || !gWorkerLock) return 6; // ENXIO
    auto *req = reinterpret_cast<FireflyNpuBenchReq *>(data);
    const uint32_t mask = req->core_mask & 0x7u;
    uint32_t iters = req->iterations;
    if (mask == 0) return 22;
    if (iters == 0) iters = 1;
    if (iters > 4096) iters = 4096;

    IOLockLock(gBenchMutex);
    uint32_t targetGen[3] = {};
    unsigned activeCores = 0;
    const uint64_t wallT0 = nowUs();

    IOLockLock(gWorkerLock);
    for (unsigned c = 0; c < 3; ++c) {
      if (mask & (1u << c)) {
        ++activeCores;
        gWork[c].iters = iters;
        targetGen[c] = gWork[c].gen + 1u;
        gWork[c].gen = targetGen[c];
        IOLockWakeup(gWorkerLock, const_cast<CoreWork *>(&gWork[c]), true);
      }
    }
    for (;;) {
      bool allDone = true;
      for (unsigned c = 0; c < 3; ++c) {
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
    req->dt_rd = 0;
    req->wt_rd = 0;
    req->dt_wr = 0;
    for (unsigned c = 0; c < 3; ++c) {
      if (mask & (1u << c)) {
        req->core_us[c] = gWork[c].elapsedUs;
        totalBad += gWork[c].mismatches;
        req->dt_rd += gWork[c].dtRd;
        req->wt_rd += gWork[c].wtRd;
        req->dt_wr += gWork[c].dtWr;
      } else {
        req->core_us[c] = 0;
      }
    }
    IOLockUnlock(gWorkerLock);

    req->elapsed_us = wallUs > 0 ? wallUs : 1u;
    req->mismatches = totalBad;
    req->total_macs = static_cast<uint64_t>(activeCores) * static_cast<uint64_t>(iters) * kMacsPerTask;
    gLastDtRd = req->dt_rd;
    gLastWtRd = req->wt_rd;
    gLastDtWr = req->dt_wr;

    const uint32_t gopsMilli = static_cast<uint32_t>((req->total_macs * 2ULL) / static_cast<uint64_t>(req->elapsed_us));
    if (mask == 0x1u) gLast1CoreGopsMilli = gopsMilli;
    if (mask == 0x7u) gLast3CoreGopsMilli = gopsMilli;

    IOLockUnlock(gBenchMutex);
    return 0;
  }

  return 25; // ENOTTY
}

const struct cdevsw __attribute__((section("__DATA_CONST,__const"))) gRknpuCdevsw = {
  rknpuOpenClose, rknpuOpenClose, rknpuRead, rknpuWrite,
  rknpuIoctl, rknpuStubStop, rknpuStubReset, nullptr,
  rknpuStubSelect, rknpuStubMmap, rknpuStubStrategy, nullptr, nullptr, 0
};

void npuInitMain(void *, wait_result_t) {
  IOSleep(4000);
  gBenchMutex = IOLockAlloc();
  gWorkerLock = IOLockAlloc();
  gPmu = reinterpret_cast<volatile uint32_t *>(ml_io_map(kPmuPhys, 0x4000));
  gCru = reinterpret_cast<volatile uint32_t *>(ml_io_map(kCruPhys, 0x4000));
  gDmaVirt = firefly_alloc_low4g_dma(kNpuDmaSize, 0x000000ffffe00000ULL, &gDmaPhysBase);
  if (!gBenchMutex || !gWorkerLock || !gPmu || !gCru || !gDmaVirt) {
    printf(kNpuStrFail);
    thread_terminate(current_thread());
    return;
  }

  initNpuClocksAndPower();

  for (unsigned c = 0; c < 3; ++c) {
    if (!(gDomainOkMask & (1u << c))) continue;
    gCore[c] = reinterpret_cast<volatile uint32_t *>(ml_io_map(kCorePhys[c], 0x10000));
    if (gCore[c]) {
      gHwVersion[c] = rd32(gCore[c], kRegPcVersion);
      gHwVerNum[c]  = rd32(gCore[c], kRegPcVersionNum);
      if (gHwVersion[c] == 0x46495245u || gHwVersion[c] == 0x46495645u) { // 'FIRE' on RK3588S silicon
        gReadyMask |= (1u << c);
      }
    }
  }
  if (gCore[0]) { gMmu[0] = gCore[0] + (0x9000u / 4u); gMmu[1] = gCore[0] + (0xa000u / 4u); }
  if (gCore[1]) { gMmu[2] = gCore[1] + (0xa000u / 4u); }
  if (gCore[2]) { gMmu[3] = gCore[2] + (0xa000u / 4u); }
  (void)kMmuPhys;

  initNpuIommu();
  const bool bootOk = (gReadyMask == 0x7u) && calibrateAndSelfTest();

  for (unsigned c = 0; c < 3; ++c) {
    thread_t wt = nullptr;
    if (kernel_thread_start(npuCoreWorkerMain, reinterpret_cast<void *>(static_cast<uintptr_t>(c)), &wt) == KERN_SUCCESS && wt) {
      char tname[24] = {};
      snprintf(tname, sizeof(tname), kNpuStrCThr, c);
      thread_set_thread_name(wt, tname);
      thread_deallocate(wt);
    }
  }

  firefly_npu_register_dev();

  printf(kNpuStrInit,
         gReadyMask, gHwVersion[0], gHwVersion[1], gHwVersion[2],
         gFreqMhz, gRailMv,
         gMmuStatus[0], gMmuStatus[1], gMmuStatus[2], gMmuStatus[3],
         gSubmitMode == 1u ? kNpuStrPc : kNpuStrMmio,
         gChainEnabled, gChainUsesTaskCount, gChainProbeTaskSt,
         bootOk ? kNpuStrPass : kNpuStrWarn, gBootPassMask,
         gLastDtRd, gLastWtRd, gLastDtWr, gDevMajor);

  thread_terminate(current_thread());
}

} // namespace

extern "C" void firefly_npu_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  const int major = cdevsw_add(-24, &gRknpuCdevsw);
  if (major >= 0) {
    gDevMajor = major;
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kNpuStrDev);
  }
}

extern "C" void firefly_npu_start(void) {
  static bool started = false;
  if (started) return;
  unsigned disable = 0;
  if (PE_parse_boot_argn(kNpuStrBoot, &disable, sizeof(disable)) && disable == 1) return;
  started = true;
  thread_t t = nullptr;
  if (kernel_thread_start(npuInitMain, nullptr, &t) == KERN_SUCCESS && t) {
    thread_set_thread_name(t, kNpuStrThr);
    thread_deallocate(t);
  }
}

extern "C" size_t firefly_npu_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  int n = snprintf(
      buf, cap,
      kNpuStrFmt,
      gReadyMask, gHwVersion[0], gHwVersion[1], gHwVersion[2],
      gHwVerNum[0], gHwVerNum[1], gHwVerNum[2], gFreqMhz, gRailMv,
      gMmuStatus[0], gMmuStatus[1], gMmuStatus[2], gMmuStatus[3],
      gSubmitMode == 1u ? kNpuStrPc : kNpuStrMmio,
      gChainEnabled,
      gBootPassMask, __atomic_load_n(&gTotalJobs, __ATOMIC_RELAXED),
      gLastDtRd, gLastWtRd, gLastDtWr,
      gLast1CoreGopsMilli / 1000u, gLast1CoreGopsMilli % 1000u,
      gLast3CoreGopsMilli / 1000u, gLast3CoreGopsMilli % 1000u);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

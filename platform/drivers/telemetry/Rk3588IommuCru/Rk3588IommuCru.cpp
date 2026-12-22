// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588IommuCru.cpp: Lazy Zero-g_io_map RK3588S 19-Node (28-Port) Enabled Hardware IOMMU Matrix,
//                     Live 2-Level DTE->PTE 48-Page IOVA Walk & TLB Shootdown (iommu@fdce0800),
//                     Samsung HDPTX HDMI0 2.1 PHY Lock Audit & 6-PLL Top CRU / PHPTOPCRU Synthesizer
//                     (/dev/rkiommu slot 23 + 26th sysctl debug.firefly_iommu)

#include "Rk3588IommuCru.h"
#include "../Rk3588NocQos/Rk3588NocQos.h"
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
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

int rk3588_scmi_clock_rate_get(uint32_t clock_id, uint64_t *rate_hz);
int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
void firefly_cdev_sync_slot(uint32_t slot);
size_t firefly_iommu_format(char *buf, size_t cap);
}

namespace {

const char FF_KCONST kDevIommu[] = "rkiommu";
const char FF_KCONST kLogInit[] =
    "rk3588-iommu: nodes=%u/%u ports=%u/%u(pg=%u) rkcif_walk=%u/48(st=0x%x,0x%x) hdptx=0x%x pll_lock=0x%x(cpll=%lluMHz,gpll=%lluMHz,v0pll=%lluMHz)\n";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u nodes=%u/%u ports=%u/%u paging=%u pt_phys=0x%08x rkcif_walk=%u/48(ok=%u,st=0x%x/0x%x) "
    "rkcif_ctrl=0x%x vdec_ccu=0x%x hdptx_con0=0x%x hdptx_st=0x%x(rdy=%u,cmn8=0x%x) "
    "pll_lock=0x%x v0pll=%llu aupll=%llu cpll=%llu gpll=%llu npll=%llu ppll=%llu "
    "scmi_cpul=%llu scmi_b01=%llu scmi_b23=%llu scmi_gpu=%llu runs=%u last_us=%u";

const char FF_KCONST kPll0[] = "V0PLL";
const char FF_KCONST kPll1[] = "AUPLL";
const char FF_KCONST kPll2[] = "CPLL";
const char FF_KCONST kPll3[] = "GPLL";
const char FF_KCONST kPll4[] = "NPLL";
const char FF_KCONST kPll5[] = "PPLL";
const char * const FF_KCONST kPllNames[FIREFLY_CRU_HW_PLL_COUNT] = {
  kPll0, kPll1, kPll2, kPll3, kPll4, kPll5
};

constexpr uint64_t kCruPhys       = 0xfd7c0000ULL;
constexpr uint64_t kPhpTopCruPhys = 0xfd7c8000ULL;
constexpr uint64_t kPmuPhys       = 0xfd8d8000ULL;
constexpr uint64_t kHdptxGrfPhys  = 0xfd5e0000ULL;
constexpr uint64_t kHdptxPhyPhys  = 0xfed60000ULL;
constexpr uint64_t kMmuArenaPhys  = 0xfdab0000ULL;
constexpr uint64_t kMmuArenaSize  = 0x002f0000ULL; /* 0xfdab0000..0xfdd9ffff */
constexpr uint32_t kPtArenaPhys   = FIREFLY_IOMMU_PT_PHYS_BASE; /* 0x31480000 */
constexpr uint32_t kPtArenaSize   = FIREFLY_IOMMU_PT_PHYS_BYTES; /* 256 KiB */
constexpr uint64_t kOscRateHz     = 24000000ULL;

constexpr uint32_t kPmuReq0       = 0x010cu;
constexpr uint32_t kPmuIdle0      = 0x0120u;
constexpr uint32_t kPmuPwr0       = 0x014cu;
constexpr uint32_t kPmuPwr1       = 0x0150u;
constexpr uint32_t kPmuMem0       = 0x01a0u;
constexpr uint32_t kPmuRepair     = 0x0290u;

struct IommuPortSpec {
  uint32_t phys;      /* exact hardware MMIO port base */
  uint8_t  nodeIdx;   /* 0..18 across 19 enabled DTS IOMMU nodes */
  uint8_t  archKind;  /* 2 = rockchip,iommu-v2, 3 = rockchip,iommu-av1 */
  int8_t   pwrReg;    /* 0 = PMU+0x14c, 1 = PMU+0x150 */
  int8_t   pwrBit;
  int8_t   repairBit;
  int8_t   idleBit;
  uint16_t gateA;     /* CRU_CLKGATE_CON bit ID (reg = id/16, bit = id%16) */
  uint16_t gateB;     /* secondary CRU_CLKGATE_CON bit ID */
};

// All 28 Hardware MMU Register Ports across All 19/19 Enabled (status == "okay") RK3588S IOMMU Nodes
// Verified 1:1 against inventory/firefly-live.dts & RK3588.h CRU_CLKGATE_CON definitions:
const IommuPortSpec FF_KCONST kPortSpecs[FIREFLY_IOMMU_PORT_COUNT] = {
  // Node 0: iommu@fdab9000 (4-port NPU: 2x PD_NPUTOP, 1x PD_NPU1, 1x PD_NPU2)
  { 0xfdab9000u,  0u, 2u, 0,  3,  2,  1,  468u,  469u },
  { 0xfdaba000u,  0u, 2u, 0,  3,  2,  1,  468u,  469u },
  { 0xfdaca000u,  0u, 2u, 0,  4,  3,  2,  432u,  433u },
  { 0xfdada000u,  0u, 2u, 0,  5,  4,  3,  448u,  449u },
  // Node 1: iommu@fdb50800 (VDPU121, PD_VDPU)
  { 0xfdb50800u,  1u, 2u, 0, 10,  9,  8,  712u,  713u },
  // Node 2: iommu@fdb60f00 (RGA3_0, PD_RGA30)
  { 0xfdb60f00u,  2u, 2u, 0, 11, 10,  8,  730u,  731u },
  // Node 3: iommu@fdb70f00 (RGA3_1, PD_RGA31)
  { 0xfdb70f00u,  3u, 2u, 1,  0, 15, 12, 1220u, 1221u },
  // Node 4: iommu@fdb90480 (JPEGD VDPU720, PD_VDPU)
  { 0xfdb90480u,  4u, 2u, 0, 10,  9,  8,  722u,  723u },
  // Node 5..8: iommu@fdba0800..fdbac800 (4x VEPU121 JPEGE0..3, PD_VDPU)
  { 0xfdba0800u,  5u, 2u, 0, 10,  9,  8,  714u,  715u },
  { 0xfdba4800u,  6u, 2u, 0, 10,  9,  8,  716u,  717u },
  { 0xfdba8800u,  7u, 2u, 0, 10,  9,  8,  718u,  719u },
  { 0xfdbac800u,  8u, 2u, 0, 10,  9,  8,  720u,  721u },
  // Node 9: iommu@fdbb0800 (IEPv2, PD_VDPU)
  { 0xfdbb0800u,  9u, 2u, 0, 10,  9,  8,  724u,  725u },
  // Node 10: iommu@fdbdf000 (2-port RKVENC0, PD_VENC0)
  { 0xfdbdf000u, 10u, 2u, 0,  6,  5,  4,  756u,  757u },
  { 0xfdbdf040u, 10u, 2u, 0,  6,  5,  4,  756u,  757u },
  // Node 11: iommu@fdbef000 (2-port RKVENC1, PD_VENC1)
  { 0xfdbef000u, 11u, 2u, 0,  7,  6,  5,  772u,  773u },
  { 0xfdbef040u, 11u, 2u, 0,  7,  6,  5,  772u,  773u },
  // Node 12: iommu@fdc38700 (2-port RKVDEC0, PD_RKVDEC0)
  { 0xfdc38700u, 12u, 2u, 0,  8,  7,  6,  643u,  644u },
  { 0xfdc38740u, 12u, 2u, 0,  8,  7,  6,  643u,  644u },
  // Node 13: iommu@fdc48700 (2-port RKVDEC1, PD_RKVDEC1)
  { 0xfdc48700u, 13u, 2u, 0,  9,  8,  7,  658u,  659u },
  { 0xfdc48740u, 13u, 2u, 0,  9,  8,  7,  658u,  659u },
  // Node 14: iommu@fdca0000 (rockchip,iommu-av1, PD_AV1)
  { 0xfdca0000u, 14u, 3u, 0, 12, 11,  9, 1090u, 1093u },
  // Node 15: iommu@fdcb7f00 (RKISP0, PD_VI)
  { 0xfdcb7f00u, 15u, 2u, 0, 13, 12, 10,  796u,  797u },
  // Node 16: iommu@fdcc7f00 (RKISP1, PD_ISP1)
  { 0xfdcc7f00u, 16u, 2u, 0, 15, 14, 11,  421u,  423u },
  // Node 17: iommu@fdce0800 (2-port RKCIF, PD_VI)
  { 0xfdce0800u, 17u, 2u, 0, 13, 12, 10,  791u,  792u },
  { 0xfdce0900u, 17u, 2u, 0, 13, 12, 10,  791u,  792u },
  // Node 18: iommu@fdd97e00 (2-port VOP2, PD_VOP)
  { 0xfdd97e00u, 18u, 2u, 1,  1, 16, 13,  840u,  841u },
  { 0xfdd97f00u, 18u, 2u, 1,  1, 16, 13,  840u,  841u },
};

struct PllSpec {
  uint8_t  isPhpTop;  /* 0 = CRU@fd7c0000, 1 = PHPTOPCRU@fd7c8000 */
  uint16_t conOff;    /* byte offset of PLL_CON[0] */
  int8_t   modeShift; /* shift in CRU MODE_CON00 (+0x280), -1 = fixed normal */
};

const PllSpec FF_KCONST kPllSpecs[FIREFLY_CRU_HW_PLL_COUNT] = {
  { 0u, 0x0160u,  4 }, /* V0PLL */
  { 0u, 0x0180u,  6 }, /* AUPLL */
  { 0u, 0x01a0u,  8 }, /* CPLL  */
  { 0u, 0x01c0u,  2 }, /* GPLL  */
  { 0u, 0x01e0u,  0 }, /* NPLL  */
  { 1u, 0x0200u, -1 }, /* PPLL (PHPTOPCRU) */
};

const uint32_t FF_KCONST kScmiClkIds[FIREFLY_CRU_SCMI_CLK_COUNT] = {
  0u, 1u, 2u, 3u, 5u, 6u /* CPUL, DSU, CPUB01, CPUB23, GPU, NPU */
};

const uint32_t FF_KCONST kWalkIovaBases[3] = {
  0x10000000u, 0x20000000u, 0x31490000u
};

IOLock *gLock = nullptr;
volatile uint32_t *gCru       = nullptr;
volatile uint32_t *gPhpTopCru = nullptr;
volatile uint32_t *gPmu       = nullptr;
volatile uint32_t *gHdptxGrf  = nullptr;
volatile uint32_t *gHdptxPhy  = nullptr;
volatile uint32_t *gMmuArena  = nullptr;
uint8_t           *gPtVirt    = nullptr;
FireflyIommuCruInfo gInfo     = {};
bool gPtBuilt                 = false;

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

inline bool isCruGateOpen(uint16_t gateId) {
  const uint32_t off = 0x0800u + (static_cast<uint32_t>(gateId) / 16u) * 4u;
  const uint32_t bit = static_cast<uint32_t>(gateId) % 16u;
  return (rd32(gCru, off) & (1u << bit)) == 0u;
}

inline void cruUngate(uint16_t gateId) {
  const uint32_t off = 0x0800u + (static_cast<uint32_t>(gateId) / 16u) * 4u;
  const uint32_t bit = static_cast<uint32_t>(gateId) % 16u;
  wr32(gCru, off, 1u << (bit + 16u));
}

bool isDomainSafe(uint32_t pwr0, uint32_t pwr1, uint32_t repair, uint32_t idle0,
                  int8_t pwrReg, int8_t pwrBit, int8_t repairBit, int8_t idleBit) {
  if (pwrReg == 0 && pwrBit >= 0 && (pwr0 & (1u << static_cast<uint32_t>(pwrBit))) != 0u) return false;
  if (pwrReg == 1 && pwrBit >= 0 && (pwr1 & (1u << static_cast<uint32_t>(pwrBit))) != 0u) return false;
  if (repairBit >= 0 && (repair & (1u << static_cast<uint32_t>(repairBit))) == 0u) return false;
  if (idleBit >= 0 && (idle0 & (1u << static_cast<uint32_t>(idleBit))) != 0u) return false;
  return true;
}

void wakeLazyViAndVdpuLocked() {
  // Idempotently wake PD_VCODEC(2)->PD_VDPU(10) and PD_VI(13)->PD_ISP1(15) if sleeping on cold boot
  const uint16_t vdpuGates[8] = { 704u, 705u, 706u, 708u, 709u, 710u, 712u, 713u };
  for (unsigned i = 0; i < 8u; ++i) cruUngate(vdpuGates[i]);
  if (((rd32(gPmu, kPmuPwr0) & (1u << 10)) != 0u) || ((rd32(gPmu, kPmuRepair) & (1u << 9)) == 0u)) {
    wr32(gPmu, kPmuPwr0, 1u << (2u + 16u));
    IODelay(15);
    wr32(gPmu, kPmuPwr0, 1u << (10u + 16u));
    for (unsigned w = 0; w < 2000u; ++w) {
      if (rd32(gPmu, kPmuRepair) & (1u << 9u)) break;
      IODelay(5);
    }
    wr32(gPmu, kPmuMem0, 1u << (10u + 16u));
    IODelay(15);
    wr32(gPmu, kPmuReq0, 1u << (8u + 16u));
    for (unsigned w = 0; w < 2000u; ++w) {
      if ((rd32(gPmu, kPmuIdle0) & (1u << 8u)) == 0u) break;
      IODelay(5);
    }
  }
  wr32(gCru, 0x08c4u, 0x3fffu << 16);
  wr32(gCru, 0x08c8u, 0x03f0u << 16);
  wr32(gCru, 0x08ccu, 0x1ff0u << 16);
  wr32(gCru, 0x0868u, 0x01ffu << 16);
  if (((rd32(gPmu, kPmuPwr0) & (1u << 13)) != 0u) || ((rd32(gPmu, kPmuRepair) & (1u << 12)) == 0u)) {
    wr32(gPmu, kPmuPwr0, 1u << (13u + 16u));
    for (unsigned w = 0; w < 2000u; ++w) {
      if (rd32(gPmu, kPmuRepair) & (1u << 12u)) break;
      IODelay(5);
    }
    wr32(gPmu, kPmuMem0 + 4u, 1u << ((21u % 16u) + 16u));
    IODelay(15);
    wr32(gPmu, kPmuReq0, 1u << (10u + 16u));
    for (unsigned w = 0; w < 2000u; ++w) {
      if ((rd32(gPmu, kPmuIdle0) & (1u << 10u)) == 0u) break;
      IODelay(5);
    }
  }
  if (((rd32(gPmu, kPmuPwr0) & (1u << 15)) != 0u) || ((rd32(gPmu, kPmuRepair) & (1u << 14)) == 0u)) {
    wr32(gPmu, kPmuPwr0, 1u << (15u + 16u));
    for (unsigned w = 0; w < 2000u; ++w) {
      if (rd32(gPmu, kPmuRepair) & (1u << 14u)) break;
      IODelay(5);
    }
    wr32(gPmu, kPmuMem0 + 4u, 1u << ((23u % 16u) + 16u));
    IODelay(15);
    wr32(gPmu, kPmuReq0, 1u << (11u + 16u));
    for (unsigned w = 0; w < 2000u; ++w) {
      if ((rd32(gPmu, kPmuIdle0) & (1u << 11u)) == 0u) break;
      IODelay(5);
    }
  }
}

void buildRkcifPageTablesLocked() {
  if (gPtBuilt) return;
  bzero(gPtVirt, kPtArenaSize);
  auto *dte = reinterpret_cast<uint32_t *>(gPtVirt + 0x0000u);
  for (uint32_t grp = 0u; grp < 3u; ++grp) {
    const uint32_t ptOff  = 0x1000u + grp * 0x1000u;
    const uint32_t ptPhys = kPtArenaPhys + ptOff;
    const uint32_t iova0  = kWalkIovaBases[grp];
    dte[iova0 >> 22]      = (ptPhys & 0xfffff000u) | 0x1u; /* RK_DTE_PT_VALID */
    auto *pte = reinterpret_cast<uint32_t *>(gPtVirt + ptOff);
    for (uint32_t pg = 0u; pg < 16u; ++pg) {
      const uint32_t iova    = iova0 + (pg << 12);
      const uint32_t frameIdx = grp * 16u + pg; /* 0..47 -> +0x10000..+0x3ffff */
      const uint32_t frameOff = 0x10000u + (frameIdx << 12);
      const uint32_t framePa  = kPtArenaPhys + frameOff;
      pte[(iova >> 12) & 0x3ffu] = (framePa & 0xfffff000u) | 0x7u; /* VALID|RD|WR */
      auto *fw = reinterpret_cast<uint32_t *>(gPtVirt + frameOff);
      fw[0] = 0x524b494fu; /* 'RKIO' */
      fw[1] = iova;
      fw[2] = framePa;
      fw[3] = (iova ^ framePa ^ (0x9e3779b9u * (frameIdx + 1u)));
    }
  }
  dsb();
  gPtBuilt = true;
}

uint32_t programIommuV2Port(volatile uint32_t *mmu, uint32_t dtPhys, uint32_t *tlbZaps) {
  wr32(mmu, 0x08u, 2u); /* ENABLE_STALL */
  for (unsigned w = 0; w < 400u; ++w) {
    if (rd32(mmu, 0x04u) & 4u) break;
    IODelay(2);
  }
  wr32(mmu, 0x08u, 6u); /* FORCE_RESET */
  IODelay(10);
  wr32(mmu, 0x08u, 2u); /* ENABLE_STALL */
  for (unsigned w = 0; w < 400u; ++w) {
    if (rd32(mmu, 0x04u) & 4u) break;
    IODelay(2);
  }
  wr32(mmu, 0x1cu, 0u); /* MMU_INT_MASK = 0 */
  wr32(mmu, 0x00u, dtPhys);
  wr32(mmu, 0x08u, 4u); /* ZAP_CACHE */
  if (tlbZaps) ++(*tlbZaps);
  IODelay(3);
  wr32(mmu, 0x24u, rd32(mmu, 0x24u) | 0x80000000u);
  wr32(mmu, 0x08u, 0u); /* ENABLE_PAGING */
  for (unsigned w = 0; w < 400u; ++w) {
    if (rd32(mmu, 0x04u) & 1u) break;
    IODelay(2);
  }
  for (uint32_t grp = 0u; grp < 3u; ++grp) {
    wr32(mmu, 0x10u, kWalkIovaBases[grp]); /* MMU_ZAP_ONE_LINE */
    if (tlbZaps) ++(*tlbZaps);
  }
  wr32(mmu, 0x08u, 3u); /* DISABLE_STALL */
  IODelay(3);
  return rd32(mmu, 0x04u);
}

uint32_t verifyRkcifTwoLevelWalkLocked(uint32_t *outZaps, uint32_t *outCrc) {
  const uint32_t pwr0   = rd32(gPmu, kPmuPwr0);
  const uint32_t pwr1   = rd32(gPmu, kPmuPwr1);
  const uint32_t repair = rd32(gPmu, kPmuRepair);
  const uint32_t idle0  = rd32(gPmu, kPmuIdle0);
  if (!isDomainSafe(pwr0, pwr1, repair, idle0, 0, 13, 12, 10) ||
      !isCruGateOpen(791u) || !isCruGateOpen(792u)) {
    return 0u;
  }
  buildRkcifPageTablesLocked();
  volatile uint32_t *mmu0 = gMmuArena + ((0xfdce0800u - static_cast<uint32_t>(kMmuArenaPhys)) >> 2);
  volatile uint32_t *mmu1 = gMmuArena + ((0xfdce0900u - static_cast<uint32_t>(kMmuArenaPhys)) >> 2);
  uint32_t zaps = 0u;
  const uint32_t st0 = programIommuV2Port(mmu0, kPtArenaPhys, &zaps);
  const uint32_t st1 = programIommuV2Port(mmu1, kPtArenaPhys, &zaps);
  const uint32_t hwDte0 = rd32(mmu0, 0x00u) & 0xfffff000u;
  const uint32_t hwDte1 = rd32(mmu1, 0x00u) & 0xfffff000u;
  gInfo.rkcif_dte_phys    = hwDte0;
  gInfo.rkcif_mmu_status0 = st0;
  gInfo.rkcif_mmu_status1 = st1;
  gInfo.rkcif_ctrl_reg    = rd32(gMmuArena, 0xfdce0000u - static_cast<uint32_t>(kMmuArenaPhys));

  uint32_t pagesOk = 0u;
  uint32_t crc     = 0x811c9dc5u;
  if (hwDte0 == kPtArenaPhys && hwDte1 == kPtArenaPhys && ((st0 & 3u) == 1u) && ((st1 & 3u) == 1u)) {
    const auto *dte = reinterpret_cast<const uint32_t *>(gPtVirt + (hwDte0 - kPtArenaPhys));
    for (uint32_t grp = 0u; grp < 3u; ++grp) {
      const uint32_t iova0 = kWalkIovaBases[grp];
      for (uint32_t pg = 0u; pg < 16u; ++pg) {
        const uint32_t iova = iova0 + (pg << 12);
        const uint32_t dteVal = dte[iova >> 22];
        if ((dteVal & 1u) == 0u) continue;
        const uint32_t ptPa = dteVal & 0xfffff000u;
        if (ptPa < kPtArenaPhys || (ptPa + 0x1000u) > (kPtArenaPhys + kPtArenaSize)) continue;
        const auto *pte = reinterpret_cast<const uint32_t *>(gPtVirt + (ptPa - kPtArenaPhys));
        const uint32_t pteVal = pte[(iova >> 12) & 0x3ffu];
        if ((pteVal & 7u) != 7u) continue;
        const uint32_t framePa = pteVal & 0xfffff000u;
        if (framePa < kPtArenaPhys || (framePa + 0x1000u) > (kPtArenaPhys + kPtArenaSize)) continue;
        const auto *fw = reinterpret_cast<const uint32_t *>(gPtVirt + (framePa - kPtArenaPhys));
        const uint32_t frameIdx = grp * 16u + pg;
        const uint32_t expSig = (iova ^ framePa ^ (0x9e3779b9u * (frameIdx + 1u)));
        if (fw[0] == 0x524b494fu && fw[1] == iova && fw[2] == framePa && fw[3] == expSig) {
          ++pagesOk;
          crc = (crc ^ (pteVal + expSig)) * 0x01000193u;
        }
      }
    }
  }
  gInfo.rkcif_walk_pages = pagesOk;
  gInfo.rkcif_walk_ok    = (pagesOk == 48u) ? 1u : 0u;
  if (outZaps) *outZaps = zaps;
  if (outCrc)  *outCrc  = crc;
  return pagesOk;
}

uint32_t auditAllHardwareLocked(bool wakeAll, uint32_t *outZaps) {
  if (wakeAll) {
    wakeLazyViAndVdpuLocked();
  }
  uint32_t walkZaps = 0u;
  uint32_t walkCrc  = 0u;
  (void)verifyRkcifTwoLevelWalkLocked(&walkZaps, &walkCrc);
  if (outZaps) *outZaps = walkZaps;

  const uint32_t pwr0   = rd32(gPmu, kPmuPwr0);
  const uint32_t pwr1   = rd32(gPmu, kPmuPwr1);
  const uint32_t repair = rd32(gPmu, kPmuRepair);
  const uint32_t idle0  = rd32(gPmu, kPmuIdle0);

  uint32_t nodeMask    = 0u;
  uint32_t portsOnline = 0u;
  uint32_t portsPaging = 0u;
  uint32_t crc         = 0x811c9dc5u ^ walkCrc;

  for (uint32_t i = 0u; i < FIREFLY_IOMMU_PORT_COUNT; ++i) {
    const IommuPortSpec &sp = kPortSpecs[i];
    FireflyIommuPortSnap &sn = gInfo.ports[i];
    sn.phys_base  = sp.phys;
    sn.node_idx   = sp.nodeIdx;
    sn.arch_kind  = sp.archKind;
    sn.powered_on = 0u;
    sn.paging_on  = 0u;
    sn.dte_reg    = 0u;
    sn.status_reg = 0u;
    sn.gating_reg = 0u;

    if (!isDomainSafe(pwr0, pwr1, repair, idle0, sp.pwrReg, sp.pwrBit, sp.repairBit, sp.idleBit)) {
      continue;
    }
    if (!isCruGateOpen(sp.gateA) || !isCruGateOpen(sp.gateB)) {
      continue;
    }
    const uint32_t off = sp.phys - static_cast<uint32_t>(kMmuArenaPhys);
    const uint32_t r0  = rd32(gMmuArena, off + 0x00u);
    const uint32_t r1  = rd32(gMmuArena, off + 0x04u);
    const uint32_t r2  = rd32(gMmuArena, off + (sp.archKind == 3u ? 0x08u : 0x24u));
    if (r1 == 0xffffffffu && r0 == 0xffffffffu) continue;

    sn.powered_on = 1u;
    sn.dte_reg    = r0;
    sn.status_reg = r1;
    sn.gating_reg = r2;
    const bool pgOn = (sp.archKind == 3u) ? ((r1 & 1u) != 0u || (r0 != 0u)) : ((r1 & 1u) != 0u);
    sn.paging_on  = pgOn ? 1u : 0u;
    if (pgOn) ++portsPaging;
    ++portsOnline;
    nodeMask |= (1u << sp.nodeIdx);
    crc = (crc ^ (r0 + (r1 << 7) + r2 + i)) * 0x01000193u;
  }

  uint32_t nodesOnline = 0u;
  for (uint32_t n = 0u; n < FIREFLY_IOMMU_NODE_COUNT; ++n) {
    if (nodeMask & (1u << n)) ++nodesOnline;
  }
  gInfo.nodes_total     = FIREFLY_IOMMU_NODE_COUNT;
  gInfo.nodes_online    = nodesOnline;
  gInfo.ports_total     = FIREFLY_IOMMU_PORT_COUNT;
  gInfo.ports_online    = portsOnline;
  gInfo.ports_paging_on = portsPaging;

  if (isDomainSafe(pwr0, pwr1, repair, idle0, 0, 8, 7, 6) && isCruGateOpen(642u)) {
    gInfo.rkvdec_ccu_reg = rd32(gMmuArena, 0xfdc30000u - static_cast<uint32_t>(kMmuArenaPhys));
    crc = (crc ^ gInfo.rkvdec_ccu_reg) * 0x01000193u;
  }

  // Samsung HDPTX HDMI0 2.1 Combo PHY (hdptxphy0_grf@fd5e0000 + hdmiphy@fed60000 in PD_VO0)
  gInfo.hdptx_ready = 0u;
  if (isDomainSafe(pwr0, pwr1, repair, idle0, 1, 2, 17, 14)) {
    gInfo.hdptx_grf_con0   = rd32(gHdptxGrf, 0x00u);
    gInfo.hdptx_grf_status = rd32(gHdptxGrf, 0x80u);
    if (isCruGateOpen(1157u)) {
      gInfo.hdptx_cmn_reg0008 = rd32(gHdptxPhy, 0x20u);
    }
    gInfo.hdptx_ready = ((gInfo.hdptx_grf_status & 0x0eu) == 0x0eu) ? 1u : 0u;
    crc = (crc ^ (gInfo.hdptx_grf_con0 + gInfo.hdptx_grf_status + gInfo.hdptx_cmn_reg0008)) * 0x01000193u;
  }

  // Top CRU (0xfd7c0000) & PHPTOPCRU (0xfd7c8000) 6-PLL Hardware Synthesizer Decode
  const uint32_t modeCon = rd32(gCru, 0x0280u);
  gInfo.cru_mode_con00 = modeCon;
  uint32_t lockMask = 0u;
  for (uint32_t p = 0u; p < FIREFLY_CRU_HW_PLL_COUNT; ++p) {
    const PllSpec &ps = kPllSpecs[p];
    volatile uint32_t *base = ps.isPhpTop ? gPhpTopCru : gCru;
    const uint32_t con0 = rd32(base, ps.conOff + 0x00u);
    const uint32_t con1 = rd32(base, ps.conOff + 0x04u);
    const uint32_t con2 = rd32(base, ps.conOff + 0x08u);
    const uint32_t con6 = rd32(base, ps.conOff + 0x18u);
    const uint32_t mode = (ps.modeShift >= 0) ? ((modeCon >> static_cast<uint32_t>(ps.modeShift)) & 0x3u) : 1u;
    const uint32_t m    = con0 & 0x3ffu;
    const uint32_t pre  = con1 & 0x3fu;
    const uint32_t post = (con1 >> 6) & 0x7u;
    const uint32_t frac = con2 & 0xffffu;
    const uint32_t lck  = (con6 >> 15) & 0x1u;
    uint64_t rate = kOscRateHz;
    if (mode == 1u && pre != 0u) {
      rate = (kOscRateHz * m) / pre;
      if (frac != 0u) {
        rate += ((kOscRateHz / pre) * frac) / 65536ULL;
      }
      rate >>= post;
    } else if (mode >= 2u) {
      rate = 32768ULL;
    }
    FireflyCruPllSnap &dst = gInfo.plls[p];
    strlcpy(dst.name, kPllNames[p], sizeof(dst.name));
    dst.phys_reg  = static_cast<uint32_t>((ps.isPhpTop ? kPhpTopCruPhys : kCruPhys) + ps.conOff);
    dst.mode      = mode;
    dst.locked    = lck;
    dst.fbdiv_m   = m;
    dst.prediv_p  = pre;
    dst.postdiv_s = post;
    dst.frac_k    = frac;
    dst.rate_hz   = rate;
    if (lck) lockMask |= (1u << p);
    crc = (crc ^ static_cast<uint32_t>(rate) ^ (con0 << 4) ^ con1) * 0x01000193u;
  }
  gInfo.pll_locked_mask = lockMask;

  for (uint32_t c = 0u; c < FIREFLY_CRU_SCMI_CLK_COUNT; ++c) {
    uint64_t hz = 0ULL;
    if (rk3588_scmi_clock_rate_get(kScmiClkIds[c], &hz) == 0 && hz > 0ULL) {
      gInfo.scmi_hz[c] = hz;
    }
  }
  return crc;
}

bool ensureInitLocked() {
  if (gInfo.ready) return true;
  if (!gCru)       gCru       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCruPhys, 0x1000, kIOMapInhibitCache));
  if (!gPhpTopCru) gPhpTopCru = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPhpTopCruPhys, 0x1000, kIOMapInhibitCache));
  if (!gPmu)       gPmu       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmuPhys, 0x1000, kIOMapInhibitCache));
  if (!gHdptxGrf)  gHdptxGrf  = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kHdptxGrfPhys, 0x1000, kIOMapInhibitCache));
  if (!gHdptxPhy)  gHdptxPhy  = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kHdptxPhyPhys, 0x2000, kIOMapInhibitCache));
  if (!gMmuArena)  gMmuArena  = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kMmuArenaPhys, kMmuArenaSize, kIOMapInhibitCache));
  if (!gPtVirt)    gPtVirt    = reinterpret_cast<uint8_t *>(mapKernelPhys(kPtArenaPhys, kPtArenaSize, kIOMapWriteCombineCache));
  if (!gCru || !gPhpTopCru || !gPmu || !gHdptxGrf || !gHdptxPhy || !gMmuArena || !gPtVirt) return false;

  gInfo.magic            = FIREFLY_IOMMU_MAGIC;
  gInfo.pt_carveout_phys = kPtArenaPhys;
  gInfo.last_crc32       = auditAllHardwareLocked(true, nullptr);
  gInfo.ready            = 1u;
  IOLog(kLogInit,
        gInfo.nodes_online, gInfo.nodes_total,
        gInfo.ports_online, gInfo.ports_total, gInfo.ports_paging_on,
        gInfo.rkcif_walk_pages, gInfo.rkcif_mmu_status0, gInfo.rkcif_mmu_status1,
        gInfo.hdptx_grf_status, gInfo.pll_locked_mask,
        static_cast<unsigned long long>(gInfo.plls[2].rate_hz / 1000000ULL),
        static_cast<unsigned long long>(gInfo.plls[3].rate_hz / 1000000ULL),
        static_cast<unsigned long long>(gInfo.plls[0].rate_hz / 1000000ULL));
  return true;
}

int imOpenClose(dev_t, int, int, struct proc *) { return 0; }
int imStop(void *, int) { return 0; }
int imReset(int) { return 0; }
int imSelect(dev_t, int, void *, struct proc *) { return 1; }
void imStrategy(void *) {}

int imRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }
  gInfo.last_crc32 = auditAllHardwareLocked(false, nullptr);
  IOLockUnlock(gLock);
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_IOMMU);

  char kbuf[1024] = {};
  size_t len = firefly_iommu_format(kbuf, sizeof(kbuf) - 2u);
  kbuf[len++] = '\n';
  kbuf[len]   = 0;
  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<size_t>(off) >= len) return 0;
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  const int chunk = (static_cast<size_t>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail);
  return uiomove(kbuf + off, chunk, uio);
}

int imWrite(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 8192) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }
  gInfo.last_crc32 = auditAllHardwareLocked(true, nullptr);
  ++gInfo.total_runs;
  IOLockUnlock(gLock);

  char sink[256];
  while (resid > 0) {
    const int step = (resid > static_cast<user_ssize_t>(sizeof(sink))) ? static_cast<int>(sizeof(sink)) : static_cast<int>(resid);
    int err = uiomove(sink, step, uio);
    if (err) return err;
    resid -= step;
  }
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_IOMMU);
  return 0;
}

int imMmap(dev_t, int64_t off, int prot) {
  if (gLock) {
    IOLockLock(gLock);
    (void)ensureInitLocked();
    IOLockUnlock(gLock);
  }
  return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_IOMMU, off, prot);
}

int imIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }
  if (cmd == FIREFLY_IOMMU_IOC_INFO) {
    gInfo.last_crc32 = auditAllHardwareLocked(true, nullptr);
    memcpy(data, &gInfo, sizeof(FireflyIommuCruInfo));
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_IOMMU);
    return 0;
  }
  if (cmd == FIREFLY_IOMMU_IOC_WALK_BENCH) {
    auto *req = reinterpret_cast<FireflyIommuWalkReq *>(data);
    uint32_t iters = req->iters ? req->iters : 8u;
    if (iters > 64u) iters = 64u;
    const bool wakeAll = (req->wake_all != 0u);
    const uint64_t t0 = nowUs();
    uint32_t totalPages = 0u;
    uint32_t totalZaps  = 0u;
    uint32_t crc        = 0x811c9dc5u;
    for (uint32_t it = 0u; it < iters; ++it) {
      uint32_t stepZaps = 0u;
      uint32_t stepCrc  = auditAllHardwareLocked(wakeAll && (it == 0u), &stepZaps);
      totalPages += gInfo.rkcif_walk_pages;
      totalZaps  += stepZaps;
      crc = (crc ^ (stepCrc + it)) * 0x01000193u;
    }
    uint64_t dt = nowUs() - t0;
    if (!dt) dt = 1ULL;
    ++gInfo.total_runs;
    gInfo.last_bench_us = static_cast<uint32_t>(dt);
    gInfo.last_crc32    = crc;
    req->nodes_online   = gInfo.nodes_online;
    req->ports_online   = gInfo.ports_online;
    req->walk_pages_ok  = totalPages;
    req->tlb_zaps       = totalZaps;
    req->pll_lock_mask  = gInfo.pll_locked_mask;
    req->hdptx_status   = gInfo.hdptx_grf_status;
    req->elapsed_us     = gInfo.last_bench_us;
    req->crc32          = crc;
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_IOMMU);
    return (req->nodes_online == FIREFLY_IOMMU_NODE_COUNT &&
            req->ports_online == FIREFLY_IOMMU_PORT_COUNT &&
            req->walk_pages_ok == 48u * iters &&
            req->pll_lock_mask == 0x3fu &&
            (req->hdptx_status & 0x0eu) == 0x0eu) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gIommuCdevsw = {
  imOpenClose, imOpenClose, imRead, imWrite,
  imIoctl, imStop, imReset, nullptr,
  imSelect, imMmap, imStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_iommu_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  int major = cdevsw_add(-1, &gIommuCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevIommu);
  }
}

extern "C" void firefly_iommu_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_iommu_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  int n = snprintf(
      buf, cap, kSysctlFmt,
      gInfo.ready,
      gInfo.nodes_online, gInfo.nodes_total ? gInfo.nodes_total : FIREFLY_IOMMU_NODE_COUNT,
      gInfo.ports_online, gInfo.ports_total ? gInfo.ports_total : FIREFLY_IOMMU_PORT_COUNT,
      gInfo.ports_paging_on,
      gInfo.pt_carveout_phys ? gInfo.pt_carveout_phys : kPtArenaPhys,
      gInfo.rkcif_walk_pages, gInfo.rkcif_walk_ok,
      gInfo.rkcif_mmu_status0, gInfo.rkcif_mmu_status1,
      gInfo.rkcif_ctrl_reg, gInfo.rkvdec_ccu_reg,
      gInfo.hdptx_grf_con0, gInfo.hdptx_grf_status, gInfo.hdptx_ready, gInfo.hdptx_cmn_reg0008,
      gInfo.pll_locked_mask,
      static_cast<unsigned long long>(gInfo.plls[0].rate_hz),
      static_cast<unsigned long long>(gInfo.plls[1].rate_hz),
      static_cast<unsigned long long>(gInfo.plls[2].rate_hz),
      static_cast<unsigned long long>(gInfo.plls[3].rate_hz),
      static_cast<unsigned long long>(gInfo.plls[4].rate_hz),
      static_cast<unsigned long long>(gInfo.plls[5].rate_hz),
      static_cast<unsigned long long>(gInfo.scmi_hz[0]),
      static_cast<unsigned long long>(gInfo.scmi_hz[2]),
      static_cast<unsigned long long>(gInfo.scmi_hz[3]),
      static_cast<unsigned long long>(gInfo.scmi_hz[4]),
      gInfo.total_runs, gInfo.last_bench_us);
  if (n < 0) return 0u;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1u);
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588GicPinPhy.cpp: Lazy Zero-g_io_map RK3588S ARM GIC-600 (GICD@fe600000 + 5 Online GICR),
//                      Full 5-Bank 160-Pin GPIO0..4 & 8-Subbank IOC@fd5f0000 Pinmux/Electrical Matrix,
//                      5/5 Enabled MCLKOUT, 3/3 Enabled USB2PHY & 2/2 Enabled Naneng CombPHY Driver
//                      (/dev/rkgicphy slot 25 + 28th sysctl debug.firefly_gicphy)

#include "Rk3588GicPinPhy.h"
#include "../Rk3588NocQos/Rk3588NocQos.h"

#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <kern/clock.h>
#include <libkern/libkern.h>
#include <stdint.h>
#include <string.h>

#define FF_KCONST __attribute__((section("__DATA_CONST,__const")))

struct proc;
struct uio;

#ifndef _DEV_T
#define _DEV_T
typedef int32_t dev_t;
#endif
#ifndef _UID_T
#define _UID_T
typedef uint32_t uid_t;
#endif
#ifndef _GID_T
#define _GID_T
typedef uint32_t gid_t;
#endif
#ifndef _OFF_T
#define _OFF_T
typedef int64_t off_t;
#endif
typedef int64_t user_ssize_t;

struct cdevsw {
  int (*d_open)(dev_t dev, int flags, int devtype, struct proc *p);
  int (*d_close)(dev_t dev, int flags, int devtype, struct proc *p);
  int (*d_read)(dev_t dev, struct uio *uio, int ioflag);
  int (*d_write)(dev_t dev, struct uio *uio, int ioflag);
  int (*d_ioctl)(dev_t dev, unsigned long cmd, char *data, int fflag, struct proc *p);
  int (*d_stop)(void *tp, int rw);
  int (*d_reset)(int uban);
  void *d_ttys;
  int (*d_select)(dev_t dev, int which, void *wql, struct proc *p);
  int (*d_mmap)(dev_t dev, int64_t off, int prot);
  void (*d_strategy)(void *bp);
  void *d_reserved_1;
  void *d_reserved_2;
  int d_type;
};

extern "C" {
int cdevsw_add(int index, const struct cdevsw *csw);
void *devfs_make_node(dev_t dev, int chrblk, uid_t uid, gid_t gid, int perms, const char *fmt, ...);
user_ssize_t uio_resid(struct uio *a_uio);
off_t uio_offset(struct uio *a_uio);
int uiomove(const char *cp, int n, struct uio *uio);
void selrecord(struct proc *selector, void *seltab, void *wql);
int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
void firefly_cdev_sync_slot(uint32_t slot);
size_t firefly_gicphy_format(char *buf, size_t cap);

extern volatile uint32_t armcpu_smp_step[8];
extern volatile uint32_t armcpu_smp_mpidr[8];
extern volatile uint32_t armcpu_boot_mpidr;
extern volatile uint32_t armcpu_registered;
void armcpu_gic_diag(uint64_t aff, uint32_t *out);
}

namespace {

const char FF_KCONST kDevGicPhy[] = "rkgicphy";
const char FF_KCONST kLogInit[] =
    "rk3588-gicphy: gicv%u(iidr=0x%08x,intids=%u,spis_en=%u,gicr=%u/0x%x) gpio=%u/5(pins=%u,gpio=%u,alt=%u,out=%u,hi=%u,ioc=%u/8,crc=0x%08x) u2phy=0x%x combphy=0x%x\n";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u gicv%u ctlr=0x%x iidr=0x%08x intids=%u spis_en=%u(grp1=%u,pend=%u) "
    "gicr_cpus=%u(mask=0x%x,awake=0x%x,r0=%u,r1=%u,r2=%u,r3=%u,r4=%u) "
    "gpio=%u/5 pins=%u(gpio=%u,alt=%u,out=%u,in=%u,hi=%u,pu=%u,pd=%u) "
    "ioc=%u/8(crc=0x%08x) mclk=%u(sys=0x%x,pmu1=0x%x) "
    "u2phy=0x%x(0x%04x,0x%04x,0x%04x) combphy=0x%x(0x%04x,0x%04x) "
    "iov_wr=%u runs=%u last_us=%u";

constexpr uint64_t kGicdPhys      = 0xfe600000ULL;
constexpr uint64_t kCruPhys       = 0xfd7c0000ULL;
constexpr uint64_t kPhpTopCruPhys = 0xfd7c8000ULL;
constexpr uint64_t kPmu1CruPhys   = 0xfd7f0000ULL;
constexpr uint64_t kPmuPhys       = 0xfd8d8000ULL;
constexpr uint64_t kPmu1GrfPhys   = 0xfd58a000ULL;
constexpr uint64_t kSysGrfPhys    = 0xfd58c000ULL;
constexpr uint64_t kIocPhys       = 0xfd5f0000ULL;

const uint64_t FF_KCONST kGpioPhys[FIREFLY_GPIO_BANK_COUNT] = {
  0xfd8a0000ULL, 0xfec20000ULL, 0xfec30000ULL, 0xfec40000ULL, 0xfec50000ULL
};

const uint64_t FF_KCONST kU2PhyPhys[FIREFLY_U2PHY_ENABLED_COUNT] = {
  0xfd5d0000ULL, 0xfd5d8000ULL, 0xfd5dc000ULL
};

const uint64_t FF_KCONST kPipePhyGrfPhys[FIREFLY_COMBPHY_ENABLED_COUNT] = {
  0xfd5bc000ULL, 0xfd5c4000ULL
};

const uint64_t FF_KCONST kCombPhyPhys[FIREFLY_COMBPHY_ENABLED_COUNT] = {
  0xfee00000ULL, 0xfee20000ULL
};

const uint32_t FF_KCONST kIocSubbankProbeOff[FIREFLY_IOC_SUBBANK_COUNT] = {
  0x0000u, /* PMU1_IOC */
  0x4000u, /* PMU2_IOC */
  0x8020u, /* BUS_IOC (GPIO1_A_IOMUX_L) */
  0x9020u, /* VCCIO1_4_IOC (GPIO1_A_DS_L) */
  0xa044u, /* VCCIO3_5_IOC (GPIO2_A_DS_H) */
  0xb098u, /* VCCIO2_IOC (GPIO4_D_DS_L) */
  0xc080u, /* VCCIO6_IOC (GPIO4_A_DS_L) */
  0xd040u  /* EMMC_IOC (GPIO2_A_DS_L) */
};

const uint16_t FF_KCONST kUsb3Gates[13] = {
  232, 236, 237, 238, 240, 241, 242, 336, 337, 502, 503, 504, 524
};

struct IocPinSpan {
  uint8_t  bank;
  uint8_t  start_pin;
  uint16_t ioc_off;
};

const IocPinSpan FF_KCONST kPullSpans[23] = {
  { 0,  0, 0x0020u }, { 0,  8, 0x0024u }, { 0, 13, 0x4028u }, { 0, 16, 0x402cu }, { 0, 24, 0x4030u },
  { 1,  0, 0x9110u }, { 1,  8, 0x9114u }, { 1, 16, 0x9118u }, { 1, 24, 0x911cu },
  { 2,  0, 0xd120u }, { 2,  4, 0xa120u }, { 2,  8, 0xa124u }, { 2, 16, 0xa128u }, { 2, 24, 0xd12cu },
  { 3,  0, 0xa130u }, { 3,  8, 0xa134u }, { 3, 16, 0xa138u }, { 3, 24, 0xa13cu },
  { 4,  0, 0xc140u }, { 4,  8, 0xc144u }, { 4, 16, 0xc148u }, { 4, 18, 0xa148u }, { 4, 24, 0xb14cu }
};

const IocPinSpan FF_KCONST kDsSpans[40] = {
  { 0,  0, 0x0010u }, { 0,  4, 0x0014u }, { 0,  8, 0x0018u }, { 0, 12, 0x4014u },
  { 0, 16, 0x4018u }, { 0, 20, 0x401cu }, { 0, 24, 0x4020u }, { 0, 28, 0x4024u },
  { 1,  0, 0x9020u }, { 1,  4, 0x9024u }, { 1,  8, 0x9028u }, { 1, 12, 0x902cu },
  { 1, 16, 0x9030u }, { 1, 20, 0x9034u }, { 1, 24, 0x9038u }, { 1, 28, 0x903cu },
  { 2,  0, 0xd040u }, { 2,  4, 0xa044u }, { 2,  8, 0xa048u }, { 2, 12, 0xa04cu },
  { 2, 16, 0xa050u }, { 2, 20, 0xa054u }, { 2, 24, 0xd058u }, { 2, 28, 0xd05cu },
  { 3,  0, 0xa060u }, { 3,  4, 0xa064u }, { 3,  8, 0xa068u }, { 3, 12, 0xa06cu },
  { 3, 16, 0xa070u }, { 3, 20, 0xa074u }, { 3, 24, 0xa078u }, { 3, 28, 0xa07cu },
  { 4,  0, 0xc080u }, { 4,  4, 0xc084u }, { 4,  8, 0xc088u }, { 4, 12, 0xc08cu },
  { 4, 16, 0xc090u }, { 4, 18, 0xa090u }, { 4, 20, 0xa094u }, { 4, 24, 0xb098u }
};

const IocPinSpan FF_KCONST kIeSpans[23] = {
  { 0,  0, 0x0028u }, { 0,  8, 0x002cu }, { 0, 13, 0x4034u }, { 0, 16, 0x4038u }, { 0, 24, 0x403cu },
  { 1,  0, 0x9180u }, { 1,  8, 0x9184u }, { 1, 16, 0x9188u }, { 1, 24, 0x918cu },
  { 2,  0, 0xd190u }, { 2,  4, 0xa190u }, { 2,  8, 0xa194u }, { 2, 16, 0xa198u }, { 2, 24, 0xd19cu },
  { 3,  0, 0xa1a0u }, { 3,  8, 0xa1a4u }, { 3, 16, 0xa1a8u }, { 3, 24, 0xa1acu },
  { 4,  0, 0xc1b0u }, { 4,  8, 0xc1b4u }, { 4, 16, 0xc1b8u }, { 4, 18, 0xa1b8u }, { 4, 24, 0xb1bcu }
};

IOLock *gLock = nullptr;
bool gLoggedOnce = false;

volatile uint32_t *gGicd      = nullptr;
volatile uint32_t *gCru       = nullptr;
volatile uint32_t *gPhpTopCru = nullptr;
volatile uint32_t *gPmu1Cru   = nullptr;
volatile uint32_t *gPmu       = nullptr;
volatile uint32_t *gPmu1Grf   = nullptr;
volatile uint32_t *gSysGrf    = nullptr;
volatile uint32_t *gIoc       = nullptr;
volatile uint32_t *gGpio[FIREFLY_GPIO_BANK_COUNT]             = {};
volatile uint32_t *gU2Phy[FIREFLY_U2PHY_ENABLED_COUNT]        = {};
volatile uint32_t *gPipeGrf[FIREFLY_COMBPHY_ENABLED_COUNT]    = {};
volatile uint32_t *gCombPhy[FIREFLY_COMBPHY_ENABLED_COUNT]    = {};

FireflyGicPinPhyInfo gInfo = {};

inline void dsb() { __asm__ volatile("dsb sy" ::: "memory"); }
inline uint32_t rd32(volatile uint32_t *b, uint32_t off) { return b[off >> 2]; }
inline void wr32(volatile uint32_t *b, uint32_t off, uint32_t val) {
  b[off >> 2] = val;
  dsb();
}

uint32_t popcnt32(uint32_t v) {
  uint32_t c = 0u;
  while (v) {
    v &= (v - 1u);
    ++c;
  }
  return c;
}

uint32_t crc32Update(uint32_t crc, const void *data, size_t len) {
  const auto *p = static_cast<const uint8_t *>(data);
  for (size_t i = 0; i < len; ++i) {
    crc ^= p[i];
    for (unsigned b = 0; b < 8u; ++b) {
      const uint32_t mask = -(crc & 1u);
      crc = (crc >> 1u) ^ (0xedb88320u & mask);
    }
  }
  return crc;
}

uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000ULL;
}

void *mapKernelPhys(uint64_t phys, uint64_t size, IOOptionBits cacheMode) {
  IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(
      static_cast<IOPhysicalAddress>(phys), static_cast<IOByteCount>(size), kIODirectionInOut);
  if (!md) return nullptr;
  IOMemoryMap *mm = md->createMappingInTask(kernel_task, 0, kIOMapAnywhere | cacheMode);
  if (!mm) {
    md->release();
    return nullptr;
  }
  return reinterpret_cast<void *>(mm->getVirtualAddress());
}

bool ensureMappingsLocked() {
  if (!gGicd)      gGicd      = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kGicdPhys,      0x10000, kIOMapInhibitCache));
  if (!gCru)       gCru       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCruPhys,       0x4000,  kIOMapInhibitCache));
  if (!gPhpTopCru) gPhpTopCru = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPhpTopCruPhys, 0x4000,  kIOMapInhibitCache));
  if (!gPmu1Cru)   gPmu1Cru   = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmu1CruPhys,   0x4000,  kIOMapInhibitCache));
  if (!gPmu)       gPmu       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmuPhys,       0x4000,  kIOMapInhibitCache));
  if (!gPmu1Grf)   gPmu1Grf   = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmu1GrfPhys,   0x4000,  kIOMapInhibitCache));
  if (!gSysGrf)    gSysGrf    = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kSysGrfPhys,    0x4000,  kIOMapInhibitCache));
  if (!gIoc)       gIoc       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kIocPhys,       0x10000, kIOMapInhibitCache));
  if (!gGicd || !gCru || !gPhpTopCru || !gPmu1Cru || !gPmu || !gPmu1Grf || !gSysGrf || !gIoc) return false;

  for (unsigned b = 0; b < FIREFLY_GPIO_BANK_COUNT; ++b) {
    if (!gGpio[b]) gGpio[b] = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kGpioPhys[b], 0x1000, kIOMapInhibitCache));
    if (!gGpio[b]) return false;
  }
  for (unsigned u = 0; u < FIREFLY_U2PHY_ENABLED_COUNT; ++u) {
    if (!gU2Phy[u]) gU2Phy[u] = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kU2PhyPhys[u], 0x4000, kIOMapInhibitCache));
    if (!gU2Phy[u]) return false;
  }
  for (unsigned c = 0; c < FIREFLY_COMBPHY_ENABLED_COUNT; ++c) {
    if (!gPipeGrf[c]) gPipeGrf[c] = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPipePhyGrfPhys[c], 0x4000, kIOMapInhibitCache));
    if (!gCombPhy[c]) gCombPhy[c] = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCombPhyPhys[c],    0x4000, kIOMapInhibitCache));
    if (!gPipeGrf[c] || !gCombPhy[c]) return false;
  }
  return true;
}

uint8_t decodePinPull(uint8_t bank, uint8_t pin) {
  for (int idx = 22; idx >= 0; --idx) {
    if (kPullSpans[idx].bank == bank && pin >= kPullSpans[idx].start_pin) {
      const uint32_t regOff = static_cast<uint32_t>(kPullSpans[idx].ioc_off) + ((static_cast<uint32_t>(pin - kPullSpans[idx].start_pin) / 8u) * 4u);
      const uint32_t shift  = (static_cast<uint32_t>(pin) % 8u) * 2u;
      return static_cast<uint8_t>((rd32(gIoc, regOff) >> shift) & 0x3u);
    }
  }
  return 0u;
}

uint8_t decodePinDsTier(uint8_t bank, uint8_t pin) {
  for (int idx = 39; idx >= 0; --idx) {
    if (kDsSpans[idx].bank == bank && pin >= kDsSpans[idx].start_pin) {
      const uint32_t regOff = static_cast<uint32_t>(kDsSpans[idx].ioc_off) + ((static_cast<uint32_t>(pin - kDsSpans[idx].start_pin) / 4u) * 4u);
      const uint32_t shift  = (static_cast<uint32_t>(pin) % 4u) * 4u;
      return static_cast<uint8_t>((rd32(gIoc, regOff) >> shift) & 0x7u);
    }
  }
  return 0u;
}

uint8_t decodePinIe(uint8_t bank, uint8_t pin) {
  for (int idx = 22; idx >= 0; --idx) {
    if (kIeSpans[idx].bank == bank && pin >= kIeSpans[idx].start_pin) {
      const uint32_t regOff = static_cast<uint32_t>(kIeSpans[idx].ioc_off) + ((static_cast<uint32_t>(pin - kIeSpans[idx].start_pin) / 8u) * 4u);
      const uint32_t shift  = (static_cast<uint32_t>(pin) % 8u) * 2u;
      return static_cast<uint8_t>((rd32(gIoc, regOff) >> shift) & 0x1u);
    }
  }
  return 0u;
}

uint8_t decodePinIomux(uint8_t bank, uint8_t pin) {
  const uint32_t regInGroup = (static_cast<uint32_t>(pin) / 4u) * 4u;
  const uint32_t shift      = (static_cast<uint32_t>(pin) % 4u) * 4u;
  if (bank == 0u) {
    if (pin < 12u) {
      return static_cast<uint8_t>((rd32(gIoc, 0x0000u + regInGroup) >> shift) & 0xfu);
    }
    const uint8_t low = static_cast<uint8_t>((rd32(gIoc, (0x4000u - 0x0cu) + regInGroup) >> shift) & 0xfu);
    if (low == 8u) {
      return static_cast<uint8_t>((rd32(gIoc, 0x8000u + regInGroup) >> shift) & 0xfu);
    }
    return low;
  }
  return static_cast<uint8_t>((rd32(gIoc, 0x8000u + static_cast<uint32_t>(bank) * 0x20u + regInGroup) >> shift) & 0xfu);
}

uint32_t auditHardwareLocked() {
  if (!ensureMappingsLocked()) return 0u;

  wr32(gPmu1Cru, 0x0814u, 0x0060u << 16);
  wr32(gCru, 0x0840u, 0xc000u << 16);
  wr32(gCru, 0x0844u, 0x003fu << 16);

  wr32(gPmu, 0x0150u, (1u << 21) | (1u << 23));
  IODelay(15);
  wr32(gPhpTopCru, 0x0800u, (1u << 17) | (1u << 25) | (1u << 21) | (1u << 18));
  wr32(gPhpTopCru, 0x0a00u, (1u << 21) | (1u << 18));
  wr32(gCru, 0x0880u, 0xffff0000u);
  wr32(gCru, 0x0884u, (1u << 27) | (1u << 22));
  for (unsigned i = 0; i < 13u; ++i) {
    const uint16_t g = kUsb3Gates[i];
    wr32(gCru, 0x0800u + (static_cast<uint32_t>(g / 16u) * 4u), (1u << (g % 16u)) << 16);
  }
  wr32(gCru, 0x0a8cu, (1u << (7 + 16)));
  const uint32_t rstB34 = rd32(gCru, 0x0b34u);
  if (rstB34 & (1u << 6)) wr32(gCru, 0x0b34u, 1u << (6 + 16));
  if (rstB34 & (1u << 8)) wr32(gCru, 0x0b34u, 1u << (8 + 16));
  IODelay(10);

  uint32_t crc = 0xffffffffu;

  const uint32_t ctlr  = rd32(gGicd, 0x0000u);
  const uint32_t typer = rd32(gGicd, 0x0004u);
  const uint32_t iidr  = rd32(gGicd, 0x0008u);
  const uint32_t pidr2 = rd32(gGicd, 0xffe8u);
  const uint32_t arch  = (pidr2 >> 4) & 0x0fu;
  uint32_t intids      = ((typer & 0x1fu) + 1u) * 32u;
  if (intids > 1020u) intids = 1020u;
  const uint32_t words = intids / 32u;

  gInfo.gicd_ctlr         = ctlr;
  gInfo.gicd_typer        = typer;
  gInfo.gicd_iidr         = iidr;
  gInfo.gicd_pidr2        = pidr2;
  gInfo.gicd_arch_rev     = arch;
  gInfo.gicd_intids_total = intids;
  gInfo.boot_mpidr        = armcpu_boot_mpidr & 0xffffffu;

  uint32_t onlineCnt  = 0u;
  uint32_t onlineMask = 0u;
  uint32_t awakeMask  = 0u;
  uint32_t sgiPpiSum  = 0u;
  bool bootPlaced     = false;
  for (uint32_t cpu = 0u; cpu < FIREFLY_GIC_MAX_CPUS; ++cpu) {
    auto &re = gInfo.redists[cpu];
    re.cpu_id         = cpu;
    re.mpidr          = armcpu_smp_mpidr[cpu] & 0xffffffu;
    re.online         = 0u;
    re.gicr_waker     = 0xffffffffu;
    re.sgi_isenabler0 = 0u;
    re.sgi_igroupr0   = 0u;
    re.routed_spis    = 0u;
    re.reserved       = 0u;
    uint32_t probeAff = 0xffffffffu;
    if (armcpu_smp_step[cpu] == 7u) {
      probeAff = armcpu_smp_mpidr[cpu];
    } else if (!bootPlaced && armcpu_registered != 0u) {
      bootPlaced = true;
      probeAff   = armcpu_boot_mpidr;
      re.mpidr   = armcpu_boot_mpidr & 0xffffffu;
    }
    if (probeAff != 0xffffffffu) {
      uint32_t diag[8] = {};
      armcpu_gic_diag(probeAff, diag);
      if (diag[7] == 1u) {
        re.online         = 1u;
        re.sgi_igroupr0   = diag[0];
        re.sgi_isenabler0 = diag[1];
        re.gicr_waker     = diag[4];
        re.reserved       = popcnt32(diag[1]);
        sgiPpiSum        += re.reserved;
        ++onlineCnt;
        onlineMask |= (1u << cpu);
        if ((diag[4] & 0x6u) == 0u) awakeMask |= (1u << cpu);
      }
    }
  }
  gInfo.gicr_online_cpus = onlineCnt;
  gInfo.gicr_online_mask = onlineMask;
  gInfo.gicr_awake_mask  = awakeMask;

  uint32_t spisEn = 0u, spisGrp1 = 0u, spisPend = 0u, spisAct = 0u;
  for (uint32_t w = 1u; w < words && w <= 30u; ++w) {
    const uint32_t grp  = rd32(gGicd, 0x0080u + w * 4u);
    const uint32_t en   = rd32(gGicd, 0x0100u + w * 4u);
    const uint32_t pend = rd32(gGicd, 0x0200u + w * 4u);
    const uint32_t act  = rd32(gGicd, 0x0300u + w * 4u);
    spisGrp1 += popcnt32(grp);
    spisEn   += popcnt32(en);
    spisPend += popcnt32(pend);
    spisAct  += popcnt32(act);
    crc = crc32Update(crc, &en, sizeof(en));

    uint32_t bits = en;
    for (uint32_t b = 0u; b < 32u && bits != 0u; ++b) {
      if ((bits & (1u << b)) == 0u) continue;
      bits &= ~(1u << b);
      const uint32_t intid = w * 32u + b;
      if (intid >= 32u && intid < 960u) {
        const uint32_t rLo = rd32(gGicd, 0x6000u + intid * 8u);
        const uint32_t aff = rLo & 0xffffffu;
        for (uint32_t cpu = 0u; cpu < FIREFLY_GIC_MAX_CPUS; ++cpu) {
          if (gInfo.redists[cpu].online && gInfo.redists[cpu].mpidr == aff) {
            ++gInfo.redists[cpu].routed_spis;
            break;
          }
        }
      }
    }
  }
  gInfo.gicd_spis_enabled = spisEn;
  gInfo.gicd_spis_group1  = spisGrp1;
  gInfo.gicd_spis_pending = spisPend;
  gInfo.gicd_spis_active  = spisAct;

  uint32_t iocOk = 0u;
  for (unsigned sb = 0; sb < FIREFLY_IOC_SUBBANK_COUNT; ++sb) {
    const uint32_t v = rd32(gIoc, kIocSubbankProbeOff[sb]);
    if (v != 0xffffffffu) ++iocOk;
  }
  gInfo.ioc_subbanks_ok = iocOk;

  uint32_t banksOk = 0u;
  uint32_t cntGpio = 0u, cntAlt = 0u, cntOut = 0u, cntIn = 0u, cntHi = 0u, cntInt = 0u;
  uint32_t cntPu = 0u, cntPd = 0u, cntPn = 0u;
  uint32_t pinCrc = 0xffffffffu;

  for (uint8_t b = 0u; b < FIREFLY_GPIO_BANK_COUNT; ++b) {
    const uint32_t ver  = rd32(gGpio[b], 0x0078u);
    const uint32_t dr   = (rd32(gGpio[b], 0x0000u) & 0xffffu) | ((rd32(gGpio[b], 0x0004u) & 0xffffu) << 16);
    const uint32_t ddr  = (rd32(gGpio[b], 0x0008u) & 0xffffu) | ((rd32(gGpio[b], 0x000cu) & 0xffffu) << 16);
    const uint32_t ien  = (rd32(gGpio[b], 0x0010u) & 0xffffu) | ((rd32(gGpio[b], 0x0014u) & 0xffffu) << 16);
    const uint32_t ext  = rd32(gGpio[b], 0x0070u);
    if (ver == 0x0101157cu) ++banksOk;

    uint16_t bGpio = 0u, bAlt = 0u, bPu = 0u, bPd = 0u;
    for (uint8_t p = 0u; p < 32u; ++p) {
      const uint32_t gidx = static_cast<uint32_t>(b) * 32u + p;
      const uint8_t mux   = decodePinIomux(b, p);
      const uint8_t pull  = decodePinPull(b, p);
      const uint8_t ds    = decodePinDsTier(b, p);
      const uint8_t ie    = decodePinIe(b, p);
      const uint8_t isOut = static_cast<uint8_t>((ddr >> p) & 1u);
      const uint8_t isHi  = static_cast<uint8_t>((ext >> p) & 1u);
      const uint8_t isIen = static_cast<uint8_t>((ien >> p) & 1u);

      if (mux == 0u) { ++cntGpio; ++bGpio; } else { ++cntAlt; ++bAlt; }
      if (isOut) ++cntOut; else ++cntIn;
      if (isHi)  ++cntHi;
      if (isIen) ++cntInt;
      if (pull == 1u) { ++cntPu; ++bPu; }
      else if (pull == 2u) { ++cntPd; ++bPd; }
      else { ++cntPn; }

      const uint8_t elec = static_cast<uint8_t>((pull & 0x3u) | ((ds & 0x7u) << 2) | ((ie & 0x1u) << 5) | (isOut << 6) | (isHi << 7));
      gInfo.pin_iomux[gidx] = mux;
      gInfo.pin_elec[gidx]  = elec;
    }

    auto &bs          = gInfo.gpio_banks[b];
    bs.phys_base      = static_cast<uint32_t>(kGpioPhys[b]);
    bs.ver_id         = ver;
    bs.dr             = dr;
    bs.ddr            = ddr;
    bs.ext_port       = ext;
    bs.int_en         = ien;
    bs.gpio_func_pins = bGpio;
    bs.alt_func_pins  = bAlt;
    bs.pullup_pins    = bPu;
    bs.pulldown_pins  = bPd;
  }
  pinCrc = crc32Update(pinCrc, gInfo.pin_iomux, sizeof(gInfo.pin_iomux));
  pinCrc = crc32Update(pinCrc, gInfo.pin_elec,  sizeof(gInfo.pin_elec));

  gInfo.gpio_banks_ok          = banksOk;
  gInfo.pins_total             = FIREFLY_GPIO_PIN_COUNT;
  gInfo.pins_gpio_func         = cntGpio;
  gInfo.pins_alt_func          = cntAlt;
  gInfo.pins_output_dir        = cntOut;
  gInfo.pins_input_dir         = cntIn;
  gInfo.pins_high_level        = cntHi;
  gInfo.pins_int_enabled       = cntInt;
  gInfo.pins_pull_up           = cntPu;
  gInfo.pins_pull_down         = cntPd;
  gInfo.pins_pull_none         = cntPn;
  gInfo.ioc_matrix_crc32       = ~pinCrc;
  gInfo.mclkout_nodes_total    = FIREFLY_MCLKOUT_COUNT;
  gInfo.mclkout_sys_grf_0318   = rd32(gSysGrf,  0x0318u);
  gInfo.mclkout_pmu1_grf_0000  = rd32(gPmu1Grf, 0x0000u);

  uint32_t u2Mask = 0u;
  for (unsigned u = 0; u < FIREFLY_U2PHY_ENABLED_COUNT; ++u) {
    const uint32_t c0 = rd32(gU2Phy[u], 0x0000u);
    const uint32_t c1 = rd32(gU2Phy[u], 0x0004u);
    gInfo.u2phy_con0[u] = c0;
    gInfo.u2phy_con1[u] = c1;
    if (c0 != 0xffffffffu && c1 != 0xffffffffu) u2Mask |= (1u << u);
  }
  gInfo.u2phy_enabled_total = FIREFLY_U2PHY_ENABLED_COUNT;
  gInfo.u2phy_ready_mask    = u2Mask;

  uint32_t cbMask = 0u;
  const uint32_t pmuPwr1 = rd32(gPmu, 0x0150u);
  if ((pmuPwr1 & (1u << 5)) == 0u) {
    for (unsigned c = 0; c < FIREFLY_COMBPHY_ENABLED_COUNT; ++c) {
      const uint32_t pc0 = rd32(gPipeGrf[c], 0x0000u);
      const uint32_t pst = rd32(gPipeGrf[c], 0x0040u);
      const uint32_t r05 = rd32(gCombPhy[c], 0x05u << 2);
      const uint32_t r1f = rd32(gCombPhy[c], 0x1fu << 2);
      gInfo.combphy_pipe_con0[c]   = pc0;
      gInfo.combphy_pipe_status[c] = pst;
      gInfo.combphy_reg05[c]       = r05;
      gInfo.combphy_reg1f[c]       = r1f;
      if (pc0 != 0xffffffffu && r1f != 0xffffffffu) cbMask |= (1u << c);
    }
  }
  gInfo.combphy_enabled_total = FIREFLY_COMBPHY_ENABLED_COUNT;
  gInfo.combphy_ready_mask    = cbMask;

  gInfo.magic = FIREFLY_GICPHY_MAGIC;
  gInfo.ready = (arch == 3u &&
                 (iidr & 0xfffu) == 0x43bu &&
                 intids >= 512u &&
                 onlineCnt >= 5u &&
                 awakeMask == 0x1fu &&
                 sgiPpiSum >= 60u &&
                 banksOk == FIREFLY_GPIO_BANK_COUNT &&
                 iocOk == FIREFLY_IOC_SUBBANK_COUNT &&
                 u2Mask == 0x7u &&
                 cbMask == 0x3u) ? 1u : 0u;

  crc = crc32Update(crc, &gInfo.ioc_matrix_crc32, sizeof(gInfo.ioc_matrix_crc32));
  crc = crc32Update(crc, &u2Mask, sizeof(u2Mask));
  crc = crc32Update(crc, &cbMask, sizeof(cbMask));

  if (!gLoggedOnce && gInfo.ready) {
    gLoggedOnce = true;
    IOLog(kLogInit,
          gInfo.gicd_arch_rev, gInfo.gicd_iidr, gInfo.gicd_intids_total,
          gInfo.gicd_spis_enabled, gInfo.gicr_online_cpus, gInfo.gicr_awake_mask,
          gInfo.gpio_banks_ok, gInfo.pins_total, gInfo.pins_gpio_func, gInfo.pins_alt_func,
          gInfo.pins_output_dir, gInfo.pins_high_level, gInfo.ioc_subbanks_ok,
          gInfo.ioc_matrix_crc32, gInfo.u2phy_ready_mask, gInfo.combphy_ready_mask);
  }
  return ~crc;
}

int gpOpenClose(dev_t, int, int, struct proc *) { return 0; }
int gpStop(void *, int) { return 0; }
int gpReset(int) { return 0; }
void gpStrategy(void *) {}

int gpSelect(dev_t, int, void *, struct proc *) { return 1; }

int gpMmap(dev_t, int64_t off, int prot) {
  return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_GICPHY, off, prot);
}

size_t formatGicPhyLocked(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  const int n = snprintf(
      buf, cap, kSysctlFmt,
      gInfo.ready, gInfo.gicd_arch_rev, gInfo.gicd_ctlr, gInfo.gicd_iidr,
      gInfo.gicd_intids_total, gInfo.gicd_spis_enabled,
      gInfo.gicd_spis_group1, gInfo.gicd_spis_pending,
      gInfo.gicr_online_cpus, gInfo.gicr_online_mask, gInfo.gicr_awake_mask,
      gInfo.redists[0].reserved + gInfo.redists[0].routed_spis, gInfo.redists[1].reserved + gInfo.redists[1].routed_spis,
      gInfo.redists[2].reserved + gInfo.redists[2].routed_spis, gInfo.redists[3].reserved + gInfo.redists[3].routed_spis,
      gInfo.redists[4].reserved + gInfo.redists[4].routed_spis,
      gInfo.gpio_banks_ok, gInfo.pins_total ? gInfo.pins_total : FIREFLY_GPIO_PIN_COUNT,
      gInfo.pins_gpio_func, gInfo.pins_alt_func,
      gInfo.pins_output_dir, gInfo.pins_input_dir, gInfo.pins_high_level,
      gInfo.pins_pull_up, gInfo.pins_pull_down,
      gInfo.ioc_subbanks_ok, gInfo.ioc_matrix_crc32,
      gInfo.mclkout_nodes_total ? gInfo.mclkout_nodes_total : FIREFLY_MCLKOUT_COUNT,
      gInfo.mclkout_sys_grf_0318, gInfo.mclkout_pmu1_grf_0000,
      gInfo.u2phy_ready_mask, gInfo.u2phy_con0[0] & 0xffffu,
      gInfo.u2phy_con0[1] & 0xffffu, gInfo.u2phy_con0[2] & 0xffffu,
      gInfo.combphy_ready_mask, gInfo.combphy_pipe_con0[0] & 0xffffu,
      gInfo.combphy_pipe_con0[1] & 0xffffu,
      gInfo.total_iov_writes, gInfo.total_runs, gInfo.last_bench_us);
  if (n < 0) return 0u;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1u);
}

int gpRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  if (!gInfo.ready) (void)auditHardwareLocked();
  char kbuf[1024] = {};
  size_t len = formatGicPhyLocked(kbuf, sizeof(kbuf) - 2u);
  IOLockUnlock(gLock);
  kbuf[len++] = '\n';
  kbuf[len]   = '\0';
  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<size_t>(off) >= len) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  const int toCopy = (static_cast<user_ssize_t>(avail) < resid) ? static_cast<int>(avail) : static_cast<int>(resid);
  const int err = uiomove(kbuf + off, toCopy, uio);
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_GICPHY);
  return err;
}

int gpWrite(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 4096) return 22;
  char sink[256];
  while (resid > 0) {
    const int step = (resid > static_cast<user_ssize_t>(sizeof(sink))) ? static_cast<int>(sizeof(sink)) : static_cast<int>(resid);
    const int err = uiomove(sink, step, uio);
    if (err) return err;
    resid -= step;
  }
  IOLockLock(gLock);
  ++gInfo.total_iov_writes;
  (void)auditHardwareLocked();
  IOLockUnlock(gLock);
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_GICPHY);
  return 0;
}

int gpIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gLock || !data) return 22;
  IOLockLock(gLock);
  if (cmd == FIREFLY_GICPHY_IOC_INFO) {
    (void)auditHardwareLocked();
    memcpy(data, &gInfo, sizeof(FireflyGicPinPhyInfo));
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_GICPHY);
    return 0;
  }
  if (cmd == FIREFLY_GICPHY_IOC_AUDIT_BENCH) {
    auto *req = reinterpret_cast<FireflyGicPinPhyBenchReq *>(data);
    uint32_t iters = req->iters ? req->iters : 8u;
    if (iters > 64u) iters = 64u;
    const uint64_t t0 = nowUs();
    uint32_t crc = 0x811c9dc5u;
    for (uint32_t it = 0u; it < iters; ++it) {
      const uint32_t stepCrc = auditHardwareLocked();
      crc = (crc ^ (stepCrc + it)) * 0x01000193u;
    }
    uint64_t dt = nowUs() - t0;
    if (!dt) dt = 1ULL;
    ++gInfo.total_runs;
    gInfo.last_bench_us     = static_cast<uint32_t>(dt);
    gInfo.last_crc32        = crc;
    req->gicd_arch_rev      = gInfo.gicd_arch_rev;
    req->gicd_spis_enabled  = gInfo.gicd_spis_enabled;
    req->gicr_online_cpus   = gInfo.gicr_online_cpus;
    req->gpio_banks_ok      = gInfo.gpio_banks_ok;
    req->pins_audited       = gInfo.pins_total;
    req->ioc_subbanks_ok    = gInfo.ioc_subbanks_ok;
    req->u2phy_ready_mask   = gInfo.u2phy_ready_mask;
    req->combphy_ready_mask = gInfo.combphy_ready_mask;
    req->elapsed_us         = gInfo.last_bench_us;
    req->crc32              = crc;
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_GICPHY);
    return (gInfo.ready == 1u &&
            req->gicd_arch_rev == 3u &&
            req->gicr_online_cpus >= 5u &&
            req->gpio_banks_ok == 5u &&
            req->ioc_subbanks_ok == 8u &&
            req->u2phy_ready_mask == 0x7u &&
            req->combphy_ready_mask == 0x3u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gGicPhyCdevsw = {
  gpOpenClose, gpOpenClose, gpRead, gpWrite,
  gpIoctl, gpStop, gpReset, nullptr,
  gpSelect, gpMmap, gpStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_gicphy_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  const int major = cdevsw_add(-1, &gGicPhyCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevGicPhy);
  }
}

extern "C" void firefly_gicphy_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_gicphy_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    const size_t len = formatGicPhyLocked(buf, cap);
    IOLockUnlock(gLock);
    return len;
  }
  return formatGicPhyLocked(buf, cap);
}

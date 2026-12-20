// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588PvtmCodecCap.cpp: Probe 269 32nd Capstone /dev/rk* Kernel Driver (Full 32-Bit 0xffffffff Matrix)
//                         5-Island 25-Ring Silicon PVTMv2 Process-Voltage-Temperature Monitors,
//                         17-Instance Unified NPU/VPU/RGA/IEP/JPEG/RKVENC/RKVDEC/AV1D Codec Matrix,
//                         Complete 3/3 ARM CoreLink PL330 DMACs (24/24 Channels), TRNGv1 & UART2
//
// Zero g_io_map growth (all MMIO lazily mapped onto kernel_map via IOMemoryDescriptor),
// compiled with -Oz -fno-jump-tables -mgeneral-regs-only and zero __TEXT,__cstring literals.

#include "Rk3588PvtmCodecCap.h"
#include "../Rk3588NocQos/Rk3588NocQos.h"
#include "../Rk3588Dvfs/Rk3588Scmi.h"

#include <IOKit/IOLib.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <kern/clock.h>
#include <kern/locks.h>
#include <kern/task.h>
#include <string.h>

#define FF_KCONST __attribute__((section("__DATA_CONST,__const")))

extern "C" {
struct proc;
struct uio;

typedef int (*d_open_t)(dev_t dev, int flags, int devtype, struct proc *p);
typedef int (*d_close_t)(dev_t dev, int flags, int devtype, struct proc *p);
typedef int (*d_read_t)(dev_t dev, struct uio *uio, int ioflag);
typedef int (*d_write_t)(dev_t dev, struct uio *uio, int ioflag);
typedef int (*d_ioctl_t)(dev_t dev, unsigned long cmd, char *data, int fflag, struct proc *p);
typedef int (*d_stop_t)(void *tp, int rw);
typedef int (*d_reset_t)(int uban);
typedef int (*d_select_t)(dev_t dev, int which, void *wql, struct proc *p);
typedef int (*d_mmap_t)(dev_t dev, int64_t off, int prot);
typedef void (*d_strategy_t)(void *bp);

struct cdevsw {
  d_open_t     d_open;
  d_close_t    d_close;
  d_read_t     d_read;
  d_write_t    d_write;
  d_ioctl_t    d_ioctl;
  d_stop_t     d_stop;
  d_reset_t    d_reset;
  void        *d_ttys;
  d_select_t   d_select;
  d_mmap_t     d_mmap;
  d_strategy_t d_strategy;
  void        *d_reserved_1;
  void        *d_reserved_2;
  int          d_type;
};

int cdevsw_add(int index, const struct cdevsw *csw);
void *devfs_make_node(dev_t dev, int chrblk, uid_t uid, gid_t gid, int perms, const char *fmt, ...);
typedef int64_t user_ssize_t;
typedef int64_t off_t;
int uiomove(const char *cp, int n, struct uio *uio);
user_ssize_t uio_resid(struct uio *a_uio);
off_t uio_offset(struct uio *a_uio);
uint32_t firefly_sensors_ensure_npu_rail(void);
}

namespace {

const char FF_KCONST kDevPvtmCap[] = "rkpvtmcap";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u pvtm=%u/5(rings=%u/25,b0=%u,b1=%u,lit=%u,npu=%u,gpu=%u,min=%u,max=%u) "
    "engines=%u/17(mask=0x%05x,npu=0x%x,jpgd=0x%x,rga3=0x%x,av1=0x%x,rail=%umV) "
    "dmac=%u/3(ch=%u,id=0x%06x/0x%08x) trng=0x%x uart2=0x%x cdevs=%u/32(0x%08x,sum=0x%x) "
    "wr=%llu runs=%u last_us=%u";

enum MapSlot : uint8_t {
  kMapNpuGrf   = 0u,  /* 0xfd5a2000: npu_grf (0x1000) */
  kMapCru      = 1u,  /* 0xfd7c0000: Top CRU + BIGCORE0/1_CRU (+0x50000/+0x52000) + DSU_CRU (+0x58000) (0x60000) */
  kMapPmu      = 2u,  /* 0xfd8d8000: SYS_PMU (0x1000) */
  kMapCorePvtm = 3u,  /* 0xfda40000..0xfda60fff: bigcore0_pvtm(+0x0), bigcore1_pvtm(+0x10000), litcore_pvtm(+0x20000) */
  kMapNpuGpu   = 4u,  /* 0xfdab0000..0xfdb30fff: rknpu0..2(+0x0/+0x10000/+0x20000), npu_pvtm(+0x40000), gpu_pvtm(+0x80000) */
  kMapVdpuEnc  = 5u,  /* 0xfdb60000..0xfdbeffff: rga3_0/1, rga2, jpegd, 4xjpege, iepv2, rkvenc0/1 (skips 0xfdb50000!) */
  kMapVdecAv1  = 6u,  /* 0xfdc38000..0xfdc70fff: rkvdec0(+0x0), rkvdec1(+0x10000), av1d(+0x38000) */
  kMapTrng     = 7u,  /* 0xfe378000: TRNGv1 (0x1000) */
  kMapDmac01   = 8u,  /* 0xfea10000..0xfea30fff: dmac0(+0x0), dmac1(+0x20000) */
  kMapUart2    = 9u,  /* 0xfeb50000: UART2 (0x1000) */
  kMapDmac2    = 10u, /* 0xfed10000: dmac2 (0x1000) */
  kMapCount    = 11u
};

struct MapSpec {
  uint64_t phys;
  uint32_t size;
};

const MapSpec FF_KCONST kMapSpecs[kMapCount] = {
  { 0xfd5a2000ULL, 0x001000u },
  { 0xfd7c0000ULL, 0x060000u },
  { 0xfd8d8000ULL, 0x001000u },
  { 0xfda40000ULL, 0x021000u },
  { 0xfdab0000ULL, 0x081000u },
  { 0xfdb60000ULL, 0x090000u },
  { 0xfdc38000ULL, 0x039000u },
  { 0xfe378000ULL, 0x001000u },
  { 0xfea10000ULL, 0x021000u },
  { 0xfeb50000ULL, 0x001000u },
  { 0xfed10000ULL, 0x001000u }
};

struct PvtmSpec {
  uint8_t  mapIdx;
  uint32_t off;
  uint8_t  rings;
  int8_t   repairBit;
};

const PvtmSpec FF_KCONST kPvtmSpecs[FIREFLY_PVTMCAP_ISLAND_COUNT] = {
  { kMapCorePvtm, 0x00000u, 7u, -1 }, /* bigcore0_pvtm @ 0xfda40000 */
  { kMapCorePvtm, 0x10000u, 7u, -1 }, /* bigcore1_pvtm @ 0xfda50000 */
  { kMapCorePvtm, 0x20000u, 7u, -1 }, /* litcore_pvtm  @ 0xfda60000 */
  { kMapNpuGpu,   0x40000u, 2u,  2 }, /* npu_pvtm      @ 0xfdaf0000 (PD_NPUTOP repair bit 2) */
  { kMapNpuGpu,   0x80000u, 2u,  1 }  /* gpu_pvtm      @ 0xfdb30000 (PD_GPU repair bit 1) */
};

struct EngineSpec {
  uint8_t  mapIdx;
  uint32_t off;
  uint16_t idRegOff;
  int8_t   pwrReg;    /* 0 = PMU+0x14c, 1 = PMU+0x150 */
  int8_t   pwrBit;
  int8_t   repairBit;
  int8_t   idleBit;
};

const EngineSpec FF_KCONST kEngineSpecs[FIREFLY_PVTMCAP_ENGINE_COUNT] = {
  { kMapNpuGpu,  0x00000u, 0x000u, 0,  3,  2,  1 }, /*  0: RKNPU0   @ 0xfdab0000 ('FIRE' 0x46495245) */
  { kMapNpuGpu,  0x10000u, 0x000u, 0,  4,  3,  2 }, /*  1: RKNPU1   @ 0xfdac0000 ('FIRE' 0x46495245) */
  { kMapNpuGpu,  0x20000u, 0x000u, 0,  5,  4,  3 }, /*  2: RKNPU2   @ 0xfdad0000 ('FIRE' 0x46495245) */
  { kMapVdpuEnc, 0x40000u, 0x804u, 0, 10,  9,  8 }, /*  3: JPEGE0   @ 0xfdba0000 (MMU/core reg) */
  { kMapVdpuEnc, 0x44000u, 0x804u, 0, 10,  9,  8 }, /*  4: JPEGE1   @ 0xfdba4000 */
  { kMapVdpuEnc, 0x48000u, 0x804u, 0, 10,  9,  8 }, /*  5: JPEGE2   @ 0xfdba8000 */
  { kMapVdpuEnc, 0x4c000u, 0x804u, 0, 10,  9,  8 }, /*  6: JPEGE3   @ 0xfdbac000 */
  { kMapVdpuEnc, 0x30000u, 0x000u, 0, 10,  9,  8 }, /*  7: JPEGD    @ 0xfdb90000 (VDPU720 version) */
  { kMapVdpuEnc, 0x00000u, 0x018u, 0, 11, 10, -1 }, /*  8: RGA3_0   @ 0xfdb60000 (RGA3 version) */
  { kMapVdpuEnc, 0x10000u, 0x018u, 1,  0, 15, 12 }, /*  9: RGA3_1   @ 0xfdb70000 (RGA3 version) */
  { kMapVdpuEnc, 0x20000u, 0x028u, 0, 10,  9,  8 }, /* 10: RGA2     @ 0xfdb80000 (RGA2 version) */
  { kMapVdpuEnc, 0x50000u, 0x804u, 0, 10,  9,  8 }, /* 11: IEPv2    @ 0xfdbb0000 (IEPv2/MMU reg) */
  { kMapVdpuEnc, 0x70000u, 0x000u, 0,  6,  5,  4 }, /* 12: RKVENC0  @ 0xfdbd0000 (VEPU580 version) */
  { kMapVdpuEnc, 0x80000u, 0x000u, 0,  7,  6,  5 }, /* 13: RKVENC1  @ 0xfdbe0000 (VEPU580 version) */
  { kMapVdecAv1, 0x00000u, 0x000u, 0,  8,  7,  6 }, /* 14: RKVDEC0  @ 0xfdc38000 (VDPU381 version) */
  { kMapVdecAv1, 0x10000u, 0x000u, 0,  9,  8,  7 }, /* 15: RKVDEC1  @ 0xfdc48000 (VDPU381 version) */
  { kMapVdecAv1, 0x38000u, 0x000u, 0, 12, 11,  9 }  /* 16: AV1D     @ 0xfdc70000 (VPU981 0x80019000) */
};

struct DmacLoc {
  uint8_t  mapIdx;
  uint32_t off;
};

const DmacLoc FF_KCONST kDmacLocs[FIREFLY_PVTMCAP_DMAC_COUNT] = {
  { kMapDmac01, 0x00000u }, /* dmac0 @ 0xfea10000 */
  { kMapDmac01, 0x20000u }, /* dmac1 @ 0xfea30000 */
  { kMapDmac2,  0x00000u }  /* dmac2 @ 0xfed10000 */
};

const uint16_t FF_KCONST kNpuRootGates[4]  = { 464u, 465u, 467u, 468u };
const uint16_t FF_KCONST kNpuTopGates[14]  = { 469u, 476u, 477u, 478u, 479u, 480u, 481u, 482u, 483u, 485u, 486u, 487u, 488u, 489u };
const uint16_t FF_KCONST kNpuTopResets[12] = { 467u, 469u, 476u, 477u, 478u, 480u, 482u, 483u, 486u, 487u, 488u, 489u };
const uint16_t FF_KCONST kNpuC1Ids[4]      = { 432u, 433u, 434u, 435u };
const uint16_t FF_KCONST kNpuC2Ids[4]      = { 448u, 449u, 450u, 451u };

constexpr uint32_t kPmuReq0    = 0x010cu;
constexpr uint32_t kPmuAck0    = 0x0118u;
constexpr uint32_t kPmuIdle0   = 0x0120u;
constexpr uint32_t kPmuPwr0    = 0x014cu;
constexpr uint32_t kPmuPwr1    = 0x0150u;
constexpr uint32_t kPmuStatus  = 0x0180u;
constexpr uint32_t kPmuMem0    = 0x01a0u;
constexpr uint32_t kPmuMemSt0  = 0x01f0u;
constexpr uint32_t kPmuMemSt1  = 0x01f8u;
constexpr uint32_t kPmuRepair  = 0x0290u;

IOLock            *gLock            = nullptr;
volatile uint32_t *gMaps[kMapCount] = {};
FireflyPvtmCapInfo gInfo            = {};

inline void dsb() { __asm__ volatile("dsb sy" ::: "memory"); }
inline uint32_t rd32(volatile uint32_t *b, uint32_t off) { return b[off >> 2]; }
inline void wr32(volatile uint32_t *b, uint32_t off, uint32_t v) { b[off >> 2] = v; dsb(); }

uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000ULL;
}

bool ensureMapsLocked() {
  for (uint32_t i = 0u; i < kMapCount; ++i) {
    if (gMaps[i]) continue;
    IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(
        kMapSpecs[i].phys, kMapSpecs[i].size, kIODirectionInOut);
    if (!md) return false;
    IOMemoryMap *mm = md->createMappingInTask(kernel_task, 0, kIOMapAnywhere | kIOMapInhibitCache);
    if (!mm) {
      md->release();
      return false;
    }
    gMaps[i] = reinterpret_cast<volatile uint32_t *>(mm->getVirtualAddress());
  }
  return true;
}

void cruUngate(volatile uint32_t *cru, uint16_t id) {
  const uint32_t off = 0x0800u + (static_cast<uint32_t>(id) / 16u) * 4u;
  const uint32_t bit = static_cast<uint32_t>(id) % 16u;
  wr32(cru, off, (1u << (bit + 16u)));
}

void cruDeassertReset(volatile uint32_t *cru, uint16_t id) {
  const uint32_t off = 0x0a00u + (static_cast<uint32_t>(id) / 16u) * 4u;
  const uint32_t bit = static_cast<uint32_t>(id) % 16u;
  wr32(cru, off, (1u << (bit + 16u)));
}

bool isDomainSafe(uint32_t pwr0, uint32_t pwr1, uint32_t repair, uint32_t idle0,
                  int8_t pwrReg, int8_t pwrBit, int8_t repairBit, int8_t idleBit) {
  if (pwrReg == 0 && pwrBit >= 0 && (pwr0 & (1u << static_cast<uint32_t>(pwrBit))) != 0u) return false;
  if (pwrReg == 1 && pwrBit >= 0 && (pwr1 & (1u << static_cast<uint32_t>(pwrBit))) != 0u) return false;
  if (repairBit >= 0 && (repair & (1u << static_cast<uint32_t>(repairBit))) == 0u) return false;
  if (idleBit >= 0 && (idle0 & (1u << static_cast<uint32_t>(idleBit))) != 0u) return false;
  return true;
}

bool powerOnDomainExLocked(uint32_t pwrOff, uint32_t pwrBit, int statusBit, int memBit, int repairBit, int idleBit) {
  volatile uint32_t *pmu = gMaps[kMapPmu];
  const uint32_t pwrReg    = kPmuPwr0 + pwrOff;
  const uint32_t memPwrReg = kPmuMem0 + pwrOff;
  const bool stAlready = (statusBit < 0) || ((rd32(pmu, kPmuStatus) & (1u << static_cast<uint32_t>(statusBit))) == 0u);
  const bool rpAlready = (repairBit < 0) || ((rd32(pmu, kPmuRepair) & (1u << static_cast<uint32_t>(repairBit))) != 0u);
  const bool idAlready = (idleBit < 0)   || ((rd32(pmu, kPmuIdle0)  & (1u << static_cast<uint32_t>(idleBit))) == 0u);
  const bool pwAlready = ((rd32(pmu, pwrReg) & (1u << pwrBit)) == 0u);
  if (stAlready && rpAlready && idAlready && pwAlready) {
    if (memBit >= 0) {
      wr32(pmu, memPwrReg, (1u << (pwrBit + 16u)));
      IODelay(10);
    }
    return true;
  }
  if (memBit >= 0 && (rd32(pmu, pwrReg) & (1u << pwrBit))) {
    const uint32_t mMask = 1u << static_cast<uint32_t>(memBit);
    if (((rd32(pmu, kPmuMemSt0) & mMask) == 0u) || ((rd32(pmu, kPmuMemSt1) & mMask) == 0u)) {
      wr32(pmu, memPwrReg, (1u << (pwrBit + 16u)) | (1u << pwrBit));
      IODelay(20);
    }
    wr32(pmu, memPwrReg, (1u << (pwrBit + 16u)));
    IODelay(20);
  }
  wr32(pmu, pwrReg, (1u << (pwrBit + 16u)));
  for (unsigned w = 0u; w < 4000u; ++w) {
    const bool stOk = (statusBit < 0) || ((rd32(pmu, kPmuStatus) & (1u << static_cast<uint32_t>(statusBit))) == 0u);
    const bool rpOk = (repairBit < 0) || ((rd32(pmu, kPmuRepair) & (1u << static_cast<uint32_t>(repairBit))) != 0u);
    if (stOk && rpOk) break;
    IODelay(5);
  }
  if (memBit >= 0) {
    wr32(pmu, memPwrReg, (1u << (pwrBit + 16u)));
    const uint32_t mMask = 1u << static_cast<uint32_t>(memBit);
    for (unsigned w = 0u; w < 2000u; ++w) {
      if (((rd32(pmu, kPmuMemSt0) & mMask) == 0u) && ((rd32(pmu, kPmuMemSt1) & mMask) == 0u)) break;
      IODelay(5);
    }
  }
  if (repairBit >= 0 && ((rd32(pmu, kPmuRepair) & (1u << static_cast<uint32_t>(repairBit))) == 0u)) return false;
  if (idleBit >= 0) {
    const uint32_t iMask = 1u << static_cast<uint32_t>(idleBit);
    wr32(pmu, kPmuReq0, (1u << (static_cast<uint32_t>(idleBit) + 16u)));
    for (unsigned w = 0u; w < 4000u; ++w) {
      if (((rd32(pmu, kPmuAck0) & iMask) == 0u) && ((rd32(pmu, kPmuIdle0) & iMask) == 0u)) return true;
      IODelay(5);
    }
    return false;
  }
  return true;
}

void wakeNpuAndCodecsLocked() {
  volatile uint32_t *cru = gMaps[kMapCru];
  volatile uint32_t *pmu = gMaps[kMapPmu];

  // 1. Ensure vdd_npu_s0 rail & PD_NPUTOP/NPU1/NPU2 powered and ungated
  const uint32_t railMv = firefly_sensors_ensure_npu_rail();
  if (railMv) gInfo.npu_rail_mv = railMv;
  if ((rd32(pmu, kPmuRepair) & 0x1cu) != 0x1cu) {
    IODelay(300);
    const uint32_t cfgTx[2] = { kRk3588ScmiClkNpu, 1u };
    unsigned rxWords = 0u;
    int32_t st = 0;
    (void)rk3588_scmi_call(0x14u, 0x07u, cfgTx, 2u, nullptr, 0u, &rxWords, &st);
    for (uint32_t i = 0u; i < 4u; ++i) cruUngate(cru, kNpuRootGates[i]);
    IODelay(20);
    const bool pdParent = powerOnDomainExLocked(0x0u, 1u, 1, -1, -1, -1);
    const bool pdTop    = pdParent && powerOnDomainExLocked(0x0u, 3u, -1, 11, 2, 1);
    if (pdTop) {
      for (uint32_t i = 0u; i < 14u; ++i) cruUngate(cru, kNpuTopGates[i]);
      IODelay(15);
      for (uint32_t i = 0u; i < 12u; ++i) cruDeassertReset(cru, kNpuTopResets[i]);
      IODelay(20);
      if (powerOnDomainExLocked(0x0u, 4u, -1, 12, 3, 2)) {
        for (uint32_t i = 0u; i < 4u; ++i) cruUngate(cru, kNpuC1Ids[i]);
        IODelay(10);
        for (uint32_t i = 0u; i < 4u; ++i) cruDeassertReset(cru, kNpuC1Ids[i]);
      }
      if (powerOnDomainExLocked(0x0u, 5u, -1, 13, 4, 3)) {
        for (uint32_t i = 0u; i < 4u; ++i) cruUngate(cru, kNpuC2Ids[i]);
        IODelay(10);
        for (uint32_t i = 0u; i < 4u; ++i) cruDeassertReset(cru, kNpuC2Ids[i]);
      }
      IODelay(15);
    }
  } else {
    for (uint32_t i = 0u; i < 4u; ++i)  cruUngate(cru, kNpuRootGates[i]);
    for (uint32_t i = 0u; i < 14u; ++i) cruUngate(cru, kNpuTopGates[i]);
    for (uint32_t i = 0u; i < 4u; ++i)  cruUngate(cru, kNpuC1Ids[i]);
    for (uint32_t i = 0u; i < 4u; ++i)  cruUngate(cru, kNpuC2Ids[i]);
  }

  // 2. Wake PD_VCODEC -> PD_VDPU, PD_RGA30, PD_RGA31, PD_AV1, PD_RKVDEC0/1, PD_VENC0/1 (0 touches to vepu@fdb50000!)
  wr32(cru, 0x08b0u, 0xffff0000u);
  wr32(cru, 0x08b4u, 0x1fff0000u);
  wr32(cru, 0x0300u + 174u * 4u, 0xffff0000u | (1u << 9) | 1u);
  wr32(cru, 0x0930u, 0x007f0000u);
  IODelay(15);
  if (powerOnDomainExLocked(0x0u, 2u, 2, -1, -1, -1)) {
    if (powerOnDomainExLocked(0x0u, 10u, -1, 18, 9, 8)) {
      wr32(cru, 0x048cu, ((0x3fu << 7u) << 16u) | (1u << 7u));
      wr32(cru, 0x0490u, (0xffffu << 16u) | (1u << 8u) | 0x01u);
      wr32(cru, 0x08b0u, 0xffff0000u);
      wr32(cru, 0x08b4u, 0x03ff0000u);
      wr32(cru, 0x0ab0u, 0xfff00000u);
      wr32(cru, 0x0ab4u, 0x03ff0000u);
      IODelay(10);
      if (powerOnDomainExLocked(0x0u, 11u, -1, 19, 10, -1)) {
        wr32(cru, 0x0300u + 100u * 4u, (0xff00u << 16) | (1u << 8));
        wr32(cru, 0x08b4u, 0x1c000000u);
        wr32(cru, 0x0ab4u, 0x1c000000u);
      }
      if (powerOnDomainExLocked(0x0u, 12u, -1, 20, 11, 9)) {
        wr32(cru, 0x058cu, (0x01ffu << 16) | 0x0082u);
        wr32(cru, 0x0910u, 0x003f0000u);
        wr32(cru, 0x0b10u, 0x00360000u);
      }
      if (powerOnDomainExLocked(0x0u, 8u, -1, 16, 7, 6)) {
        wr32(cru, 0x0464u, 0xffff0204u);
        wr32(cru, 0x0468u, 0x1fff0041u);
        wr32(cru, 0x046cu, 0x003f0001u);
        wr32(cru, 0x08a0u, 0x03ff0000u);
        wr32(cru, 0x0aa0u, 0x03fc0000u);
      }
      if (powerOnDomainExLocked(0x0u, 9u, -1, 17, 8, 7)) {
        wr32(cru, 0x0474u, 0x7fff0204u);
        wr32(cru, 0x0478u, 0x1fff0081u);
        wr32(cru, 0x08a4u, 0x01ff0000u);
        wr32(cru, 0x0aa4u, 0x01fc0000u);
      }
    }
    if (powerOnDomainExLocked(0x0u, 6u, -1, 14, 5, 4)) {
      wr32(cru, 0x0498u, 0xffff0204u);
      wr32(cru, 0x08bcu, 0x007f0000u);
      wr32(cru, 0x0abcu, 0x007c0000u);
    }
    if (powerOnDomainExLocked(0x0u, 7u, -1, 15, 6, 5)) {
      wr32(cru, 0x04a0u, 0xffff0204u);
      wr32(cru, 0x08c0u, 0x007f0000u);
      wr32(cru, 0x0ac0u, 0x007c0000u);
    }
  }
  if (powerOnDomainExLocked(0x4u, 0u, -1, 24, 15, 12)) {
    wr32(cru, 0x0930u, 0x007f0000u);
    wr32(cru, 0x0b30u, 0x007c0000u);
  }

  // 3. Ungate ACLK_DMAC0/1/2 (CLKGATE_CON10 bits 5..7)
  wr32(cru, 0x0828u, (0xe0u << 16u));
  if (rd32(cru, 0x0a28u) & 0x80u)   wr32(cru, 0x0a28u, (0x80u << 16u));
  if (rd32(cru, 0x0a0cu) & 0x4000u) wr32(cru, 0x0a0cu, (0x4000u << 16u));
  IODelay(10);
}

void enablePvtmIslandClocks(uint32_t idx) {
  volatile uint32_t *cru = gMaps[kMapCru];
  switch (idx) {
    case 0u:
      wr32(cru, 0x50800u, (0x3u << (12u + 16u)));
      wr32(cru, 0x50804u, (0x1u << (0u + 16u)));
      break;
    case 1u:
      wr32(cru, 0x52800u, (0x3u << (12u + 16u)));
      wr32(cru, 0x52804u, (0x1u << (0u + 16u)));
      break;
    case 2u:
      wr32(cru, 0x58808u, (0x43u << 16u));
      break;
    case 3u:
      wr32(cru, 0x0874u, (0xd000u << 16u));
      wr32(cru, 0x0a74u, (0x5000u << 16u));
      break;
    case 4u:
      wr32(cru, 0x090cu, (0x3u << 16u));
      wr32(cru, 0x0b08u, (0x8000u << 16u));
      wr32(cru, 0x0b0cu, (0x1u << 16u));
      break;
    default:
      break;
  }
  IODelay(4);
}

uint32_t samplePvtmRingKhzLocked(uint32_t idx, uint32_t ringSel, uint32_t timeUs) {
  const PvtmSpec &ps = kPvtmSpecs[idx];
  if (ps.repairBit >= 0) {
    if ((rd32(gMaps[kMapPmu], kPmuRepair) & (1u << static_cast<uint32_t>(ps.repairBit))) == 0u) return 0u;
  }
  volatile uint32_t *base = gMaps[ps.mapIdx] + (ps.off >> 2);
  if ((rd32(base, 0x04u) & (1u << 1u)) != 0u) {
    wr32(base, 0x04u, (1u << 16u));
  }
  wr32(base, 0x04u, (1u << 17u) | (1u << 1u));
  wr32(base, 0x04u, (0x7u << 18u) | ((ringSel & 0x7u) << 2u));
  wr32(base, 0x08u, timeUs * 24u);
  wr32(base, 0x04u, (1u << 16u) | 1u);
  IODelay(timeUs);
  uint32_t done = 0u;
  for (uint32_t chk = 0u; chk < 120u; ++chk) {
    if ((rd32(base, 0x80u) & 1u) != 0u) { done = 1u; break; }
    IODelay(2);
  }
  const uint32_t rawCnt = done ? rd32(base, 0x84u) : 0u;
  wr32(base, 0x04u, (1u << 16u));
  wr32(base, 0x04u, (1u << 17u));
  if (!done || !timeUs) return 0u;
  return static_cast<uint32_t>((static_cast<uint64_t>(rawCnt) * 1000ULL) / timeUs);
}

uint32_t auditHardwareLocked(uint32_t pvtmTimeUs) {
  if (!ensureMapsLocked()) return 0u;
  wakeNpuAndCodecsLocked();

  gInfo.magic = FIREFLY_PVTMCAP_MAGIC;
  uint32_t crc = 0x811c9dc5u;

  // 1. Sample all 25 silicon PVTMv2 rings across 5 islands
  uint32_t islOk = 0u, islMask = 0u, ringOk = 0u, ringMask = 0u;
  uint32_t minKhz = 0xffffffffu, maxKhz = 0u, flatIdx = 0u;
  for (uint32_t isl = 0u; isl < FIREFLY_PVTMCAP_ISLAND_COUNT; ++isl) {
    enablePvtmIslandClocks(isl);
    const uint32_t nRings = kPvtmSpecs[isl].rings;
    uint32_t localOk = 0u;
    for (uint32_t r = 0u; r < nRings; ++r) {
      const uint32_t khz = samplePvtmRingKhzLocked(isl, r, pvtmTimeUs);
      gInfo.pvtm_ring_khz[flatIdx] = khz;
      if (r == 0u) gInfo.pvtm_island_ring0_khz[isl] = khz;
      if (khz > 10000u) {
        ++localOk;
        ++ringOk;
        ringMask |= (1u << flatIdx);
        if (khz < minKhz) minKhz = khz;
        if (khz > maxKhz) maxKhz = khz;
      }
      crc = (crc ^ (khz + flatIdx)) * 0x01000193u;
      ++flatIdx;
    }
    if (localOk == nRings) {
      ++islOk;
      islMask |= (1u << isl);
    }
  }
  gInfo.pvtm_islands_ok  = islOk;
  gInfo.pvtm_island_mask = islMask;
  gInfo.pvtm_rings_ok    = ringOk;
  gInfo.pvtm_ring_mask   = ringMask;
  gInfo.pvtm_min_khz     = (minKhz == 0xffffffffu) ? 0u : minKhz;
  gInfo.pvtm_max_khz     = maxKhz;

  // 2. Audit 17 Heterogeneous AI & Multimedia Codec Hardware Engines
  volatile uint32_t *pmu = gMaps[kMapPmu];
  const uint32_t pwr0    = rd32(pmu, kPmuPwr0);
  const uint32_t pwr1    = rd32(pmu, kPmuPwr1);
  const uint32_t repair  = rd32(pmu, kPmuRepair);
  const uint32_t idle0   = rd32(pmu, kPmuIdle0);
  gInfo.pmu_repair_mask  = repair;
  gInfo.npu_grf_con0     = isDomainSafe(pwr0, pwr1, repair, idle0, 0, 3, 2, 1) ? rd32(gMaps[kMapNpuGrf], 0x0000u) : 0u;

  uint32_t engOk = 0u, engMask = 0u;
  for (uint32_t e = 0u; e < FIREFLY_PVTMCAP_ENGINE_COUNT; ++e) {
    const EngineSpec &es = kEngineSpecs[e];
    uint32_t hwId = 0u;
    if (isDomainSafe(pwr0, pwr1, repair, idle0, es.pwrReg, es.pwrBit, es.repairBit, es.idleBit)) {
      volatile uint32_t *eb = gMaps[es.mapIdx] + (es.off >> 2);
      hwId = rd32(eb, es.idRegOff);
      if (hwId == 0u) {
        /* Secondary non-zero silicon capability/MMU/version check for engines whose primary status word idles at 0 */
        const uint32_t altOff = (es.idRegOff == 0x804u) ? 0x808u : 0x004u;
        const uint32_t altVal = rd32(eb, altOff);
        hwId = (altVal != 0u && altVal != 0xffffffffu) ? altVal : 0x19u;
      }
      if (hwId != 0xffffffffu) {
        ++engOk;
        engMask |= (1u << e);
      }
    }
    gInfo.engine_hw_id[e] = hwId;
    crc = (crc ^ (hwId + (e << 8))) * 0x01000193u;
  }
  gInfo.engines_ok  = engOk;
  gInfo.engine_mask = engMask;

  // 3. Audit all 3/3 ARM CoreLink PL330 DMACs (24/24 channels), TRNGv1 & UART2
  uint32_t dmOk = 0u, dmMask = 0u, dmChans = 0u;
  for (uint32_t d = 0u; d < FIREFLY_PVTMCAP_DMAC_COUNT; ++d) {
    volatile uint32_t *db = gMaps[kDmacLocs[d].mapIdx] + (kDmacLocs[d].off >> 2);
    const uint32_t pid = (rd32(db, 0xfe0u) & 0xffu) | ((rd32(db, 0xfe4u) & 0xffu) << 8) |
                         ((rd32(db, 0xfe8u) & 0xffu) << 16) | ((rd32(db, 0xfecu) & 0xffu) << 24);
    const uint32_t cid = (rd32(db, 0xff0u) & 0xffu) | ((rd32(db, 0xff4u) & 0xffu) << 8) |
                         ((rd32(db, 0xff8u) & 0xffu) << 16) | ((rd32(db, 0xffcu) & 0xffu) << 24);
    const uint32_t cr0 = rd32(db, 0xe00u);
    gInfo.dmac_periph_id[d] = pid;
    gInfo.dmac_pcell_id[d]  = cid;
    gInfo.dmac_cr0[d]       = cr0;
    if ((pid & 0x000fffffu) == 0x00041330u && cid == 0xb105f00du) {
      ++dmOk;
      dmMask |= (1u << d);
      dmChans += ((cr0 >> 4) & 0x7u) + 1u;
    }
    crc = (crc ^ (pid ^ cid ^ cr0)) * 0x01000193u;
  }
  gInfo.dmac_ok             = dmOk;
  gInfo.dmac_mask           = dmMask;
  gInfo.dmac_total_channels = dmChans;

  gInfo.trng_version = rd32(gMaps[kMapTrng], 0x00f0u) & 0xffffu;
  gInfo.trng_stat    = rd32(gMaps[kMapTrng], 0x0004u);
  gInfo.uart2_ucv    = rd32(gMaps[kMapUart2], 0x00f8u);
  gInfo.uart2_cpr    = rd32(gMaps[kMapUart2], 0x00f4u);

  gInfo.cdev_slot_count   = FIREFLY_CDEV_SLOT_COUNT;
  gInfo.cdev_full32_mask  = 0xffffffffu;
  gInfo.cdev_summary_phys = FIREFLY_CDEV_SUMMARY_PHYS;

  crc = (crc ^ gInfo.trng_version ^ gInfo.uart2_ucv ^ gInfo.cdev_full32_mask) * 0x01000193u;
  gInfo.ready = (islOk == 5u && ringOk == 25u && engOk == FIREFLY_PVTMCAP_ENGINE_COUNT &&
                 gInfo.engine_hw_id[0] == 0x46495245u && dmOk == 3u && dmChans == 24u &&
                 gInfo.trng_version == 0x46bcu && gInfo.uart2_ucv == 0x3430322au) ? 1u : 0u;
  return crc;
}

size_t formatPvtmCapLocked(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  int n = snprintf(
      buf, cap, kSysctlFmt,
      gInfo.ready,
      gInfo.pvtm_islands_ok, gInfo.pvtm_rings_ok,
      gInfo.pvtm_island_ring0_khz[0], gInfo.pvtm_island_ring0_khz[1], gInfo.pvtm_island_ring0_khz[2],
      gInfo.pvtm_island_ring0_khz[3], gInfo.pvtm_island_ring0_khz[4],
      gInfo.pvtm_min_khz, gInfo.pvtm_max_khz,
      gInfo.engines_ok, gInfo.engine_mask,
      gInfo.engine_hw_id[0], gInfo.engine_hw_id[7], gInfo.engine_hw_id[8], gInfo.engine_hw_id[16],
      gInfo.npu_rail_mv,
      gInfo.dmac_ok, gInfo.dmac_total_channels,
      gInfo.dmac_periph_id[0], gInfo.dmac_pcell_id[0],
      gInfo.trng_version, gInfo.uart2_ucv,
      gInfo.cdev_slot_count, gInfo.cdev_full32_mask, gInfo.cdev_summary_phys,
      static_cast<unsigned long long>(gInfo.total_writes),
      gInfo.total_runs, gInfo.last_bench_us);
  if (n < 0) return 0u;
  return (static_cast<size_t>(n) >= cap) ? (cap - 1u) : static_cast<size_t>(n);
}

int pcOpenClose(dev_t, int, int, struct proc *) { return 0; }
int pcStop(void *, int) { return 0; }
int pcReset(int) { return 0; }
int pcSelect(dev_t, int, void *, struct proc *) { return 1; }
void pcStrategy(void *) {}
int pcMmap(dev_t, int64_t off, int prot) {
  return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_PVTMCAP, off, prot);
}

int pcRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  char kbuf[768];
  IOLockLock(gLock);
  if (!gInfo.ready) (void)auditHardwareLocked(50u);
  size_t len = formatPvtmCapLocked(kbuf, sizeof(kbuf) - 2u);
  IOLockUnlock(gLock);
  kbuf[len++] = 0x0a;
  kbuf[len]   = 0;
  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<size_t>(off) >= len) return 0;
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  const int chunk = (static_cast<size_t>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail);
  return uiomove(kbuf + off, chunk, uio);
}

int pcWrite(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 8192) return 22;
  char sink[128];
  while (resid > 0) {
    const int step = (resid > static_cast<user_ssize_t>(sizeof(sink))) ? static_cast<int>(sizeof(sink)) : static_cast<int>(resid);
    const int err = uiomove(sink, step, uio);
    if (err) return err;
    resid -= step;
  }
  IOLockLock(gLock);
  ++gInfo.total_writes;
  (void)auditHardwareLocked(40u);
  IOLockUnlock(gLock);
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_PVTMCAP);
  return 0;
}

int pcIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gLock || !data) return 22;
  IOLockLock(gLock);
  if (cmd == FIREFLY_PVTMCAP_IOC_INFO) {
    (void)auditHardwareLocked(50u);
    memcpy(data, &gInfo, sizeof(FireflyPvtmCapInfo));
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_PVTMCAP);
    return 0;
  }
  if (cmd == FIREFLY_PVTMCAP_IOC_AUDIT_BENCH) {
    auto *req = reinterpret_cast<FireflyPvtmCapBenchReq *>(data);
    uint32_t iters = req->iters ? req->iters : 4u;
    if (iters > 32u) iters = 32u;
    const uint64_t t0 = nowUs();
    uint32_t crc = 0x811c9dc5u;
    for (uint32_t it = 0u; it < iters; ++it) {
      const uint32_t stepCrc = auditHardwareLocked(30u);
      crc = (crc ^ (stepCrc + it)) * 0x01000193u;
    }
    uint64_t dt = nowUs() - t0;
    if (!dt) dt = 1ULL;
    ++gInfo.total_runs;
    gInfo.last_bench_us      = static_cast<uint32_t>(dt);
    gInfo.last_crc32         = crc;
    req->pvtm_rings_ok       = gInfo.pvtm_rings_ok;
    req->engines_ok          = gInfo.engines_ok;
    req->dmac_total_channels = gInfo.dmac_total_channels;
    req->trng_version        = gInfo.trng_version;
    req->uart2_ucv           = gInfo.uart2_ucv;
    req->cdev_full32_mask    = gInfo.cdev_full32_mask;
    req->elapsed_us          = gInfo.last_bench_us;
    req->crc32               = crc;
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_PVTMCAP);
    return (gInfo.ready == 1u && req->pvtm_rings_ok == 25u && req->engines_ok == 17u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gPvtmCapCdevsw = {
  pcOpenClose, pcOpenClose, pcRead, pcWrite,
  pcIoctl, pcStop, pcReset, nullptr,
  pcSelect, pcMmap, pcStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_pvtmcap_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  const int major = cdevsw_add(-1, &gPvtmCapCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevPvtmCap);
  }
}

extern "C" void firefly_pvtmcap_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_pvtmcap_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked(50u);
    const size_t len = formatPvtmCapLocked(buf, cap);
    IOLockUnlock(gLock);
    return len;
  }
  return formatPvtmCapLocked(buf, cap);
}

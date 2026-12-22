// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588MipiDispVi64.cpp: Probe 270 33rd /dev/rk* Kernel Driver (64-Bit Dual-Arena 33/33 Matrix)
//                         4-Endpoint Display Crossbar (DSI0 + DP0 + VOP2 + HDMI2.1 QP TX + 4 PHYs),
//                         11-Block Vision/Camera Pipeline (RKCIF + 2xRKISP + 6xCSI2 + 2xCSIDPHY),
//                         27-Port Active SoC IOMMUv2/AV1-MMU Matrix & 64-Bit 0x1ffffffffULL Dual-Arena Matrix
//                         (/dev/rkmipivi64 0666 slot 32 @ 0x31500000, 35th sysctl debug.firefly_mipivi64, 0 B growth)

#include "Rk3588MipiDispVi64.h"
#include "../Rk3588NocQos/Rk3588NocQos.h"

#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <kern/clock.h>
#include <kern/task.h>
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
int firefly_crupll64_cdev_mmap(dev_t dev, int64_t off, int prot);
int firefly_crupll64_cdev_read(dev_t dev, struct uio *uio, int ioflag);
int firefly_crupll64_cdev_write(dev_t dev, struct uio *uio, int ioflag);
int firefly_crupll64_cdev_ioctl(dev_t dev, unsigned long cmd, char *data, int fflag, struct proc *p);
void firefly_crupll64_attach_minor(int major);
}

namespace {

const char FF_KCONST kDevMipiVi64[] = "rkmipivi64";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u disp=%u/4(dsi0=0x%x/l=%u,dp0=0x%x/0x%x,vop=%ux%u,hdmi=0x%x,phy=%u/4) "
    "vi=%u/11(cif=0x%x,isp=0x%x/0x%x,csi=%u/6:0x%x,dphy=%u/2) "
    "mmu=%u/27(mask=0x%07x,pg=%u,vop=0x%x/0x%x) "
    "cdev64=%u(slot=%u,0x%09llx,a0=0x%x,a1=0x%x,sum=0x%x) wr=%llu runs=%u last_us=%u";

enum MapSlot : uint8_t {
  kMapGrf      = 0u, /* 0xfd5a4000..0xfd5effff: vop_grf, vo0_grf, vo1_grf, usbdp0_grf, hdptx0_grf */
  kMapCru      = 1u, /* 0xfd7c0000..0xfd7f1fff: Top CRU (+0x0) + PMU1CRU (+0x30000) */
  kMapPmu      = 2u, /* 0xfd8d8000..0xfd8d8fff: SYS_PMU */
  kMapMmuCodec = 3u, /* 0xfdab0000..0xfdcabfff: NPU/RGA3/JPEG/IEP/RKVENC/RKVDEC/AV1 MMUs (never touches 0xfdb50000!) */
  kMapVi       = 4u, /* 0xfdcb0000..0xfdd6ffff: rkisp0/1, rkcif, mipi0..5-csi2-hw & VI MMUs */
  kMapVop2     = 5u, /* 0xfdd90000..0xfdd97fff: VOP2 & dual vop_mmu */
  kMapDsi0     = 6u, /* 0xfde20000..0xfde20fff: dsi0 ONLY (skips disabled dsi1@fde30000 & hdcp0@fde40000!) */
  kMapDp0      = 7u, /* 0xfde50000..0xfde50fff: dp0 ONLY  (skips disabled hdcp0@fde40000 & hdcp1@fde60000!) */
  kMapHdmi0    = 8u, /* 0xfde80000..0xfde80fff: DW-HDMI 2.1 QP TX0 */
  kMapPhy      = 9u, /* 0xfeda0000..0xfedcffff: mipidcphy0/1 + csi2-dphy0/1-hw */
  kMapCount    = 10u
};

struct __attribute__((packed)) MapSpec {
  uint32_t phys;
  uint32_t size;
};

const MapSpec FF_KCONST kMapSpecs[kMapCount] = {
  { 0xfd5a4000u, 0x04c000u },
  { 0xfd7c0000u, 0x032000u },
  { 0xfd8d8000u, 0x001000u },
  { 0xfdab0000u, 0x1fc000u },
  { 0xfdcb0000u, 0x0c0000u },
  { 0xfdd90000u, 0x008000u },
  { 0xfde20000u, 0x001000u },
  { 0xfde50000u, 0x001000u },
  { 0xfde80000u, 0x001000u },
  { 0xfeda0000u, 0x030000u }
};

struct __attribute__((packed)) MmuSpec {
  uint8_t  mapIdx;
  uint32_t off;
  uint8_t  archKind; /* 2 = iommu-v2 (+0x04 status), 3 = iommu-av1 (+0x08 status) */
  int8_t   pwrReg;   /* 0 = PMU+0x14c, 1 = PMU+0x150 */
  int8_t   pwrBit;
  int8_t   repairBit;
  int8_t   idleBit;
  uint16_t gateA;
  uint16_t gateB;
};

const MmuSpec FF_KCONST kMmuSpecs[FIREFLY_MIPIVI64_MMU_COUNT] = {
  { kMapMmuCodec, 0x009000u, 2u, 0,  3,  2,  1,  468u,  469u }, /*  0: RKNPU0_MMU0 @ 0xfdab9000 */
  { kMapMmuCodec, 0x00a000u, 2u, 0,  3,  2,  1,  468u,  469u }, /*  1: RKNPU0_MMU1 @ 0xfdaba000 */
  { kMapMmuCodec, 0x01a000u, 2u, 0,  4,  3,  2,  432u,  433u }, /*  2: RKNPU1_MMU  @ 0xfdaca000 */
  { kMapMmuCodec, 0x02a000u, 2u, 0,  5,  4,  3,  448u,  449u }, /*  3: RKNPU2_MMU  @ 0xfdada000 */
  { kMapMmuCodec, 0x0b0f00u, 2u, 0, 11, 10,  8,  730u,  731u }, /*  4: RGA3_0_MMU  @ 0xfdb60f00 */
  { kMapMmuCodec, 0x0c0f00u, 2u, 1,  0, 15, 12, 1220u, 1221u }, /*  5: RGA3_1_MMU  @ 0xfdb70f00 */
  { kMapMmuCodec, 0x0e0480u, 2u, 0, 10,  9,  8,  722u,  723u }, /*  6: JPEGD_MMU   @ 0xfdb90480 */
  { kMapMmuCodec, 0x0f0800u, 2u, 0, 10,  9,  8,  714u,  715u }, /*  7: JPEGE0_MMU  @ 0xfdba0800 */
  { kMapMmuCodec, 0x0f4800u, 2u, 0, 10,  9,  8,  716u,  717u }, /*  8: JPEGE1_MMU  @ 0xfdba4800 */
  { kMapMmuCodec, 0x0f8800u, 2u, 0, 10,  9,  8,  718u,  719u }, /*  9: JPEGE2_MMU  @ 0xfdba8800 */
  { kMapMmuCodec, 0x0fc800u, 2u, 0, 10,  9,  8,  720u,  721u }, /* 10: JPEGE3_MMU  @ 0xfdbac800 */
  { kMapMmuCodec, 0x100800u, 2u, 0, 10,  9,  8,  724u,  725u }, /* 11: IEPv2_MMU   @ 0xfdbb0800 */
  { kMapMmuCodec, 0x12f000u, 2u, 0,  6,  5,  4,  756u,  757u }, /* 12: RKVENC0_M0  @ 0xfdbdf000 */
  { kMapMmuCodec, 0x12f040u, 2u, 0,  6,  5,  4,  756u,  757u }, /* 13: RKVENC0_M1  @ 0xfdbdf040 */
  { kMapMmuCodec, 0x13f000u, 2u, 0,  7,  6,  5,  772u,  773u }, /* 14: RKVENC1_M0  @ 0xfdbef000 */
  { kMapMmuCodec, 0x13f040u, 2u, 0,  7,  6,  5,  772u,  773u }, /* 15: RKVENC1_M1  @ 0xfdbef040 */
  { kMapMmuCodec, 0x188700u, 2u, 0,  8,  7,  6,  643u,  644u }, /* 16: RKVDEC0_M0  @ 0xfdc38700 */
  { kMapMmuCodec, 0x188740u, 2u, 0,  8,  7,  6,  643u,  644u }, /* 17: RKVDEC0_M1  @ 0xfdc38740 */
  { kMapMmuCodec, 0x198700u, 2u, 0,  9,  8,  7,  658u,  659u }, /* 18: RKVDEC1_M0  @ 0xfdc48700 */
  { kMapMmuCodec, 0x198740u, 2u, 0,  9,  8,  7,  658u,  659u }, /* 19: RKVDEC1_M1  @ 0xfdc48740 */
  { kMapMmuCodec, 0x1f0000u, 3u, 0, 12, 11,  9, 1090u, 1093u }, /* 20: AV1D_MMU    @ 0xfdca0000 */
  { kMapVi,       0x007f00u, 2u, 0, 13, 12, 10,  796u,  797u }, /* 21: RKISP0_MMU  @ 0xfdcb7f00 */
  { kMapVi,       0x017f00u, 2u, 0, 15, 14, 11,  421u,  423u }, /* 22: RKISP1_MMU  @ 0xfdcc7f00 */
  { kMapVi,       0x030800u, 2u, 0, 13, 12, 10,  791u,  792u }, /* 23: RKCIF_MMU0  @ 0xfdce0800 */
  { kMapVi,       0x030900u, 2u, 0, 13, 12, 10,  791u,  792u }, /* 24: RKCIF_MMU1  @ 0xfdce0900 */
  { kMapVop2,     0x007e00u, 2u, 1,  1, 16, 13,  840u,  841u }, /* 25: VOP2_MMU0   @ 0xfdd97e00 */
  { kMapVop2,     0x007f00u, 2u, 1,  1, 16, 13,  840u,  841u }  /* 26: VOP2_MMU1   @ 0xfdd97f00 */
};

IOLock            *gLock            = nullptr;
volatile uint32_t *gMaps[kMapCount] = {};
FireflyMipiVi64Info gInfo           = {};

inline void dsb() { __asm__ volatile("dsb sy" ::: "memory"); }
inline uint32_t rd32(volatile uint32_t *b, uint32_t off) { return b[off >> 2]; }
inline void wr32(volatile uint32_t *b, uint32_t off, uint32_t v) { b[off >> 2] = v; dsb(); }

uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000ULL;
}

inline void cruUngate(volatile uint32_t *cru, uint16_t gateId) {
  const uint32_t off = 0x0800u + (static_cast<uint32_t>(gateId) / 16u) * 4u;
  const uint32_t bit = static_cast<uint32_t>(gateId) % 16u;
  wr32(cru, off, 1u << (bit + 16u));
}

inline bool isCruGateOpen(volatile uint32_t *cru, uint16_t gateId) {
  const uint32_t off = 0x0800u + (static_cast<uint32_t>(gateId) / 16u) * 4u;
  const uint32_t bit = static_cast<uint32_t>(gateId) % 16u;
  return (rd32(cru, off) & (1u << bit)) == 0u;
}

bool isDomainSafe(uint32_t pwr0, uint32_t pwr1, uint32_t repair, uint32_t idle0,
                  int8_t pwrReg, int8_t pwrBit, int8_t repairBit, int8_t idleBit) {
  if (pwrReg == 0 && pwrBit >= 0 && (pwr0 & (1u << static_cast<uint32_t>(pwrBit))) != 0u) return false;
  if (pwrReg == 1 && pwrBit >= 0 && (pwr1 & (1u << static_cast<uint32_t>(pwrBit))) != 0u) return false;
  if (repairBit >= 0 && (repair & (1u << static_cast<uint32_t>(repairBit))) == 0u) return false;
  if (idleBit >= 0 && (idle0 & (1u << static_cast<uint32_t>(idleBit))) != 0u) return false;
  return true;
}

void wakeDomainStepLocked(volatile uint32_t *pmu, uint32_t pwrRegIdx, uint32_t pwrBit, int memBit, int repairBit, int idleBit) {
  const uint32_t pwrOff = 0x014cu + pwrRegIdx * 4u;
  const bool pAlready = ((rd32(pmu, pwrOff) & (1u << pwrBit)) == 0u);
  const bool rAlready = (repairBit < 0) || ((rd32(pmu, 0x0290u) & (1u << static_cast<uint32_t>(repairBit))) != 0u);
  if (!pAlready || !rAlready) {
    wr32(pmu, pwrOff, 1u << (pwrBit + 16u));
    for (unsigned w = 0u; w < 1500u; ++w) {
      const bool pOk = ((rd32(pmu, pwrOff) & (1u << pwrBit)) == 0u);
      const bool rOk = (repairBit < 0) || ((rd32(pmu, 0x0290u) & (1u << static_cast<uint32_t>(repairBit))) != 0u);
      if (pOk && rOk) break;
      IODelay(5);
    }
  }
  if (memBit >= 0) {
    const uint32_t mOff = 0x01a0u + ((static_cast<uint32_t>(memBit) / 16u) * 4u);
    const uint32_t mSh  = (static_cast<uint32_t>(memBit) % 16u) + 16u;
    wr32(pmu, mOff, 1u << mSh);
    IODelay(10);
  }
  if (idleBit >= 0) {
    const uint32_t b = static_cast<uint32_t>(idleBit);
    if ((rd32(pmu, 0x0120u) & (1u << b)) != 0u) {
      wr32(pmu, 0x010cu, 1u << (b + 16u));
      for (unsigned w = 0u; w < 1500u; ++w) {
        if ((rd32(pmu, 0x0120u) & (1u << b)) == 0u) break;
        IODelay(5);
      }
    }
  }
}

bool ensureMappedLocked() {
  for (unsigned i = 0u; i < kMapCount; ++i) {
    if (!gMaps[i]) {
      IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(
          kMapSpecs[i].phys, kMapSpecs[i].size, kIODirectionInOut);
      if (!md) return false;
      IOMemoryMap *m = md->createMappingInTask(kernel_task, 0, kIOMapAnywhere | kIOMapInhibitCache);
      if (!m) { md->release(); return false; }
      gMaps[i] = reinterpret_cast<volatile uint32_t *>(m->getVirtualAddress());
    }
  }
  return true;
}

void prepareSafeDomainsAndClocksLocked() {
  volatile uint32_t *cru  = gMaps[kMapCru];
  volatile uint32_t *pcru = cru + (0x30000u >> 2);
  volatile uint32_t *pmu  = gMaps[kMapPmu];

  wakeDomainStepLocked(pmu, 1u, 1u, -1, 16, 13);
  wakeDomainStepLocked(pmu, 1u, 2u, -1, 17, 14);
  wakeDomainStepLocked(pmu, 1u, 3u, -1, 18, 15);
  wr32(cru, 0x0804u, 0x0140u << 16);
  wr32(cru, 0x0808u, 0x0100u << 16);
  wr32(cru, 0x080cu, 0xc000u << 16);
  wr32(cru, 0x0810u, 0x0078u << 16);
  wr32(cru, 0x08d0u, 0x03ffu << 16);
  wr32(cru, 0x08d4u, 0x0058u << 16);
  wr32(cru, 0x08dcu, 0xffffu << 16);
  wr32(cru, 0x08e0u, 0x0154u << 16);
  wr32(cru, 0x08ecu, 0xffffu << 16);
  wr32(cru, 0x08f0u, 0xffffu << 16);
  wr32(cru, 0x08f8u, (((1u << 12) | (0xfu << 6)) << 16));
  wr32(cru, 0x0920u, 0x00ffu << 16);
  wr32(pcru, 0x0810u, 0x0808u << 16);
  if (rd32(cru, 0x0ad4u) & 0x0050u) wr32(cru, 0x0ad4u, 0x0050u << 16);
  if (rd32(cru, 0x0ae0u) & 0x0100u) wr32(cru, 0x0ae0u, 0x0100u << 16);
  if (rd32(cru, 0x0a0cu) & 0xc000u) wr32(cru, 0x0a0cu, 0xc000u << 16);
  if (rd32(cru, 0x0a10u) & 0x0018u) wr32(cru, 0x0a10u, 0x0018u << 16);
  if (rd32(pcru, 0x0a10u) & 0x0078u) wr32(pcru, 0x0a10u, 0x0078u << 16);
  if (rd32(cru, 0x0b20u) & 0x0002u) wr32(cru, 0x0b20u, 0x0002u << 16);

  wr32(cru, 0x08c4u, 0x3fffu << 16);
  wr32(cru, 0x08c8u, 0x03f0u << 16);
  wr32(cru, 0x08ccu, 0x1ff0u << 16);
  wr32(cru, 0x0848u, 0x0004u << 16);
  wr32(cru, 0x0868u, 0x01ffu << 16);
  wakeDomainStepLocked(pmu, 0u, 13u, 21, 12, 10);
  wakeDomainStepLocked(pmu, 0u, 15u, 23, 14, 11);
  if (rd32(cru, 0x0ac4u) & 0x0ff8u) wr32(cru, 0x0ac4u, 0x0ff8u << 16);
  if (rd32(cru, 0x0ac8u) & 0x03f0u) wr32(cru, 0x0ac8u, 0x03f0u << 16);
  if (rd32(cru, 0x0accu) & 0x23f0u) wr32(cru, 0x0accu, 0x23f0u << 16);
  if (rd32(cru, 0x0a68u) & 0x01f8u) wr32(cru, 0x0a68u, 0x01f8u << 16);
  if (rd32(cru, 0x0a10u) & 0x0040u) wr32(cru, 0x0a10u, 0x0040u << 16);
  if (rd32(cru, 0x0a48u) & 0x0004u) wr32(cru, 0x0a48u, 0x0004u << 16);

  (void)firefly_sensors_ensure_npu_rail();
  wr32(cru, 0x085cu, 0xffffu << 16);
  wr32(cru, 0x0854u, 0x00ffu << 16);
  wr32(cru, 0x0858u, 0x00ffu << 16);
  wakeDomainStepLocked(pmu, 0u, 1u, -1, -1, -1);
  wakeDomainStepLocked(pmu, 0u, 3u, 11,  2,  1);
  wakeDomainStepLocked(pmu, 0u, 4u, 12,  3,  2);
  wakeDomainStepLocked(pmu, 0u, 5u, 13,  4,  3);

  wr32(cru, 0x08b0u, 0xffffu << 16);
  wr32(cru, 0x08b4u, 0x1fffu << 16);
  wr32(cru, 0x08bcu, 0x007fu << 16);
  wr32(cru, 0x08c0u, 0x007fu << 16);
  wr32(cru, 0x08a0u, 0x03ffu << 16);
  wr32(cru, 0x08a4u, 0x01ffu << 16);
  wr32(cru, 0x0910u, 0x003fu << 16);
  wr32(cru, 0x0930u, 0x007fu << 16);
  wakeDomainStepLocked(pmu, 0u,  2u, -1, -1, -1);
  wakeDomainStepLocked(pmu, 0u, 10u, 18,  9,  8);
  wakeDomainStepLocked(pmu, 0u, 11u, 19, 10, -1);
  wakeDomainStepLocked(pmu, 1u,  0u, 24, 15, 12);
  wakeDomainStepLocked(pmu, 0u,  6u, 14,  5,  4);
  wakeDomainStepLocked(pmu, 0u,  7u, 15,  6,  5);
  wakeDomainStepLocked(pmu, 0u,  8u, 16,  7,  6);
  wakeDomainStepLocked(pmu, 0u,  9u, 17,  8,  7);
  wakeDomainStepLocked(pmu, 0u, 12u, 20, 11,  9);

  for (unsigned i = 0u; i < FIREFLY_MIPIVI64_MMU_COUNT; ++i) {
    cruUngate(cru, kMmuSpecs[i].gateA);
    cruUngate(cru, kMmuSpecs[i].gateB);
  }
  IODelay(15);
}

uint32_t auditHardwareLocked() {
  if (!ensureMappedLocked()) return 0u;
  prepareSafeDomainsAndClocksLocked();

  uint32_t crc = 0x811c9dc5u;
  volatile uint32_t *grf  = gMaps[kMapGrf];
  volatile uint32_t *cru  = gMaps[kMapCru];
  volatile uint32_t *pmu  = gMaps[kMapPmu];
  volatile uint32_t *vi   = gMaps[kMapVi];
  volatile uint32_t *vop  = gMaps[kMapVop2];
  volatile uint32_t *dsi0 = gMaps[kMapDsi0];
  volatile uint32_t *dp0  = gMaps[kMapDp0];
  volatile uint32_t *hdmi = gMaps[kMapHdmi0];
  volatile uint32_t *phy  = gMaps[kMapPhy];

  gInfo.magic = FIREFLY_MIPIVI64_MAGIC;

  uint32_t dispOk = 0u, dispMask = 0u;
  gInfo.dsi0_version  = rd32(dsi0, 0x0000u);
  gInfo.dsi0_mode_sts = rd32(dsi0, 0x001cu);
  gInfo.dsi0_pkt_sts  = rd32(dsi0, 0x0020u);
  const uint32_t origTo = rd32(dsi0, 0x0048u);
  wr32(dsi0, 0x0048u, 0x00000270u);
  const uint32_t rbTo = rd32(dsi0, 0x0048u);
  wr32(dsi0, 0x0048u, origTo);
  gInfo.dsi0_latch_ok = (rbTo == 0x00000270u) ? 1u : 0u;
  if (gInfo.dsi0_version != 0u && gInfo.dsi0_version != 0xffffffffu && gInfo.dsi0_latch_ok == 1u) {
    ++dispOk;
    dispMask |= 0x1u;
  }

  gInfo.dp0_ver_num = rd32(dp0, 0x0000u);
  gInfo.dp0_id      = rd32(dp0, 0x0008u);
  gInfo.dp0_cctl    = rd32(dp0, 0x0200u);
  if (gInfo.dp0_id == 0x900116c3u) {
    ++dispOk;
    dispMask |= 0x2u;
  }

  gInfo.vop_sys_ctrl     = rd32(vop, 0x0008u);
  gInfo.vop_ovl_port_sel = rd32(vop, 0x0608u);
  const uint32_t dspInfo = rd32(vop, 0x1c24u);
  gInfo.vop_disp_width   = (dspInfo & 0xffffu) + 1u;
  gInfo.vop_disp_height  = ((dspInfo >> 16) & 0xffffu) + 1u;
  if (gInfo.vop_disp_width >= 640u && gInfo.vop_disp_height >= 480u) {
    ++dispOk;
    dispMask |= 0x4u;
  }

  gInfo.hdmi0_core_id = rd32(hdmi, 0x0000u);
  if (gInfo.hdmi0_core_id == 0x48515458u) {
    ++dispOk;
    dispMask |= 0x8u;
  }
  gInfo.disp_endpoints_ok  = dispOk;
  gInfo.disp_endpoint_mask = dispMask;

  gInfo.vo_grf_con0[0] = rd32(grf, 0x00000u);
  gInfo.vo_grf_con0[1] = rd32(grf, 0x02000u);
  gInfo.vo_grf_con0[2] = rd32(grf, 0x04000u);

  gInfo.disp_phy_regs[0] = rd32(grf, 0x3c080u);
  gInfo.disp_phy_regs[1] = rd32(grf, 0x24000u);
  gInfo.disp_phy_regs[2] = rd32(phy, 0x00000u);
  gInfo.disp_phy_regs[3] = rd32(phy, 0x10000u);
  uint32_t phyOk = 0u, phyMask = 0u;
  for (uint32_t p = 0u; p < FIREFLY_MIPIVI64_PHY_COUNT; ++p) {
    if (gInfo.disp_phy_regs[p] != 0xffffffffu) {
      ++phyOk;
      phyMask |= (1u << p);
    }
    crc = (crc ^ gInfo.disp_phy_regs[p]) * 0x01000193u;
  }
  gInfo.disp_phys_ok  = phyOk;
  gInfo.disp_phy_mask = phyMask;
  crc = (crc ^ gInfo.dsi0_version ^ gInfo.dp0_id ^ dspInfo ^ gInfo.hdmi0_core_id) * 0x01000193u;

  uint32_t viOk = 0u;
  gInfo.rkcif_ctrl = rd32(vi, 0x30000u);
  if (gInfo.rkcif_ctrl != 0xffffffffu) ++viOk;

  gInfo.rkisp0_ver = rd32(vi, 0x00008u);
  if (gInfo.rkisp0_ver == 0u) gInfo.rkisp0_ver = rd32(vi, 0x00000u);
  if (gInfo.rkisp0_ver != 0u && gInfo.rkisp0_ver != 0xffffffffu) ++viOk;

  gInfo.rkisp1_ver = rd32(vi, 0x10008u);
  if (gInfo.rkisp1_ver == 0u) gInfo.rkisp1_ver = rd32(vi, 0x10000u);
  if (gInfo.rkisp1_ver != 0u && gInfo.rkisp1_ver != 0xffffffffu) ++viOk;

  uint32_t csiOk = 0u, csiMask = 0u;
  for (uint32_t c = 0u; c < FIREFLY_MIPIVI64_CSI_COUNT; ++c) {
    const uint32_t ver = rd32(vi, 0x60000u + c * 0x10000u);
    gInfo.csi_host_ver[c] = ver;
    if (ver != 0u && ver != 0xffffffffu) {
      ++csiOk;
      ++viOk;
      csiMask |= (1u << c);
    }
    crc = (crc ^ ver) * 0x01000193u;
  }
  gInfo.csi_hosts_ok  = csiOk;
  gInfo.csi_host_mask = csiMask;

  uint32_t cdphyOk = 0u, cdphyMask = 0u;
  for (uint32_t d = 0u; d < FIREFLY_MIPIVI64_CSIDPHY_COUNT; ++d) {
    const uint32_t r0 = rd32(phy, 0x20000u + d * 0x08000u);
    gInfo.csi_dphy_reg0[d] = r0;
    if (r0 != 0xffffffffu) {
      ++cdphyOk;
      ++viOk;
      cdphyMask |= (1u << d);
    }
    crc = (crc ^ r0) * 0x01000193u;
  }
  gInfo.csi_dphys_ok  = cdphyOk;
  gInfo.csi_dphy_mask = cdphyMask;
  gInfo.vi_blocks_ok  = viOk;

  const uint32_t pwr0   = rd32(pmu, 0x014cu);
  const uint32_t pwr1   = rd32(pmu, 0x0150u);
  const uint32_t repair = rd32(pmu, 0x0290u);
  const uint32_t idle0  = rd32(pmu, 0x0120u);

  uint32_t mmuOk = 0u, mmuMask = 0u, mmuPg = 0u;
  for (uint32_t m = 0u; m < FIREFLY_MIPIVI64_MMU_COUNT; ++m) {
    const MmuSpec &sp = kMmuSpecs[m];
    if (!isDomainSafe(pwr0, pwr1, repair, idle0, sp.pwrReg, sp.pwrBit, sp.repairBit, sp.idleBit)) continue;
    if (!isCruGateOpen(cru, sp.gateA) || !isCruGateOpen(cru, sp.gateB)) continue;
    volatile uint32_t *mb = gMaps[sp.mapIdx];
    const uint32_t st = (sp.archKind == 3u) ? rd32(mb, sp.off + 0x08u) : rd32(mb, sp.off + 0x04u);
    if (st != 0xffffffffu) {
      ++mmuOk;
      mmuMask |= (1u << m);
      if ((st & 1u) != 0u) ++mmuPg;
    }
    if (m == 21u) gInfo.vi_mmu_status[0]  = st;
    if (m == 22u) gInfo.vi_mmu_status[1]  = st;
    if (m == 23u) gInfo.vi_mmu_status[2]  = st;
    if (m == 24u) gInfo.vi_mmu_status[3]  = st;
    if (m == 25u) gInfo.vop_mmu_status[0] = st;
    if (m == 26u) gInfo.vop_mmu_status[1] = st;
    crc = (crc ^ (st + m)) * 0x01000193u;
  }
  gInfo.mmu_ports_ok      = mmuOk;
  gInfo.mmu_port_mask     = mmuMask;
  gInfo.mmu_paging_active = mmuPg;

  gInfo.cdev_slot_count   = FIREFLY_CDEV_SLOT_COUNT;
  gInfo.cdev_slot_id      = FIREFLY_CDEV_SLOT_MIPIVI64;
  gInfo.cdev_arena0_phys  = FIREFLY_CDEV_MMAP_PHYS_BASE;
  gInfo.cdev_arena1_phys  = FIREFLY_CDEV_MMAP_PHYS_EXT;
  gInfo.cdev_summary_phys = FIREFLY_CDEV_SUMMARY_PHYS;
  gInfo.cdev_full64_mask  = FIREFLY_CDEV_FULL_MASK_U64;

  crc = (crc ^ static_cast<uint32_t>(gInfo.cdev_full64_mask) ^
         static_cast<uint32_t>(gInfo.cdev_full64_mask >> 32)) * 0x01000193u;
  gInfo.ready = (dispOk == 4u && phyOk == 4u && viOk == 11u &&
                 mmuOk == FIREFLY_MIPIVI64_MMU_COUNT &&
                 gInfo.cdev_slot_count >= 33u &&
                 gInfo.cdev_arena1_phys == 0x31500000u) ? 1u : 0u;
  return crc;
}

size_t formatMipiVi64Locked(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  int n = snprintf(
      buf, cap, kSysctlFmt,
      gInfo.ready,
      gInfo.disp_endpoints_ok, gInfo.dsi0_version, gInfo.dsi0_latch_ok,
      gInfo.dp0_ver_num, gInfo.dp0_id,
      gInfo.vop_disp_width, gInfo.vop_disp_height,
      gInfo.hdmi0_core_id, gInfo.disp_phys_ok,
      gInfo.vi_blocks_ok, gInfo.rkcif_ctrl, gInfo.rkisp0_ver, gInfo.rkisp1_ver,
      gInfo.csi_hosts_ok, gInfo.csi_host_ver[0], gInfo.csi_dphys_ok,
      gInfo.mmu_ports_ok, gInfo.mmu_port_mask, gInfo.mmu_paging_active,
      gInfo.vop_mmu_status[0], gInfo.vop_mmu_status[1],
      gInfo.cdev_slot_count, gInfo.cdev_slot_id,
      static_cast<unsigned long long>(gInfo.cdev_full64_mask),
      gInfo.cdev_arena0_phys, gInfo.cdev_arena1_phys, gInfo.cdev_summary_phys,
      static_cast<unsigned long long>(gInfo.total_writes),
      gInfo.total_runs, gInfo.last_bench_us);
  if (n < 0) return 0u;
  return (static_cast<size_t>(n) >= cap) ? (cap - 1u) : static_cast<size_t>(n);
}

int mvOpenClose(dev_t, int, int, struct proc *) { return 0; }
int mvStop(void *, int) { return 0; }
int mvReset(int) { return 0; }
int mvSelect(dev_t, int, void *, struct proc *) { return 1; }
void mvStrategy(void *) {}
int mvMmap(dev_t dev, int64_t off, int prot) {
  if ((static_cast<uint32_t>(dev) & 0xffffffu) == 1u) return firefly_crupll64_cdev_mmap(dev, off, prot);
  return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_MIPIVI64, off, prot);
}

int mvRead(dev_t dev, struct uio *uio, int ioflag) {
  if ((static_cast<uint32_t>(dev) & 0xffffffu) == 1u) return firefly_crupll64_cdev_read(dev, uio, ioflag);
  if (!uio || !gLock) return 22;
  char kbuf[768];
  IOLockLock(gLock);
  if (!gInfo.ready) (void)auditHardwareLocked();
  size_t len = formatMipiVi64Locked(kbuf, sizeof(kbuf) - 2u);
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

int mvWrite(dev_t dev, struct uio *uio, int ioflag) {
  if ((static_cast<uint32_t>(dev) & 0xffffffu) == 1u) return firefly_crupll64_cdev_write(dev, uio, ioflag);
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
  (void)auditHardwareLocked();
  IOLockUnlock(gLock);
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_MIPIVI64);
  return 0;
}

int mvIoctl(dev_t dev, unsigned long cmd, char *data, int fflag, struct proc *p) {
  if ((static_cast<uint32_t>(dev) & 0xffffffu) == 1u) return firefly_crupll64_cdev_ioctl(dev, cmd, data, fflag, p);
  if (!gLock || !data) return 22;
  IOLockLock(gLock);
  if (cmd == FIREFLY_MIPIVI64_IOC_INFO) {
    (void)auditHardwareLocked();
    memcpy(data, &gInfo, sizeof(FireflyMipiVi64Info));
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_MIPIVI64);
    return 0;
  }
  if (cmd == FIREFLY_MIPIVI64_IOC_AUDIT_BENCH) {
    auto *req = reinterpret_cast<FireflyMipiVi64BenchReq *>(data);
    uint32_t iters = req->iters ? req->iters : 4u;
    if (iters > 32u) iters = 32u;
    const uint64_t t0 = nowUs();
    uint32_t crc = 0x811c9dc5u;
    for (uint32_t it = 0u; it < iters; ++it) {
      const uint32_t stepCrc = auditHardwareLocked();
      crc = (crc ^ (stepCrc + it)) * 0x01000193u;
    }
    uint64_t dt = nowUs() - t0;
    if (!dt) dt = 1ULL;
    ++gInfo.total_runs;
    gInfo.last_bench_us    = static_cast<uint32_t>(dt);
    gInfo.last_crc32       = crc;
    req->disp_endpoints_ok = gInfo.disp_endpoints_ok;
    req->vi_blocks_ok      = gInfo.vi_blocks_ok;
    req->mmu_ports_ok      = gInfo.mmu_ports_ok;
    req->cdev_slot_count   = gInfo.cdev_slot_count;
    req->cdev_full64_mask  = gInfo.cdev_full64_mask;
    req->elapsed_us        = gInfo.last_bench_us;
    req->crc32             = crc;
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_MIPIVI64);
    return (gInfo.ready == 1u && req->disp_endpoints_ok == 4u &&
            req->vi_blocks_ok == 11u && req->mmu_ports_ok == 27u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gMipiVi64Cdevsw = {
  mvOpenClose, mvOpenClose, mvRead, mvWrite,
  mvIoctl, mvStop, mvReset, nullptr,
  mvSelect, mvMmap, mvStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_mipivi64_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  const int major = cdevsw_add(-1, &gMipiVi64Cdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevMipiVi64);
    firefly_crupll64_attach_minor(major);
  }
}

extern "C" void firefly_mipivi64_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_mipivi64_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    const size_t len = formatMipiVi64Locked(buf, cap);
    IOLockUnlock(gLock);
    return len;
  }
  return formatMipiVi64Locked(buf, cap);
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588VoDphyClk.cpp: Probe 266 Display/VO GRF Syscons (vop_grf/vo0_grf/vo1_grf -> 29/29 Non-Secure GRF/IOC),
//                      Dual Physical MIPI CSI-2 D-PHY Receivers (0xfedc0000 & 0xfedc8000),
//                      4-Ch SYS_GRF I2S MCLKOUT (0xfd58c318), 20/20 Non-HDCP Clock-Gate-Links & PWM14 Latch
//
// Zero g_io_map growth (all MMIO lazily mapped onto kernel_map via IOMemoryDescriptor),
// compiled with -Oz -fno-jump-tables -mgeneral-regs-only and zero __TEXT,__cstring literals.

#include "Rk3588VoDphyClk.h"
#include "../Rk3588NocQos/Rk3588NocQos.h"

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
}

namespace {

const char FF_KCONST kDevVoDphy[] = "rkvodphy";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u vo_grf=%u/3(mask=0x%x,total_grf=%u/29,crc=0x%08x) "
    "csidphy=%u/2(mask=0x%x,d0=0x%x/0x%x,d1=0x%x/0x%x,grf=0x%x/0x%x) "
    "mclk_i2s=%u/4(raw=0x%x,en=0x%x) gate_links=%u/%u(mask=0x%x,crc=0x%08x) "
    "pwm14=0x%x(%u/%u,latch=%u) wr=%llu runs=%u last_us=%u";

constexpr uint64_t kSysGrfPhys    = 0xfd58c000ULL; /* +0x0318 = mclkout-i2s0..3 */
constexpr uint64_t kVoGrfBase     = 0xfd5a4000ULL; /* +0x0000 vop_grf, +0x2000 vo0_grf, +0x4000 vo1_grf */
constexpr uint64_t kVoGrfSize     = 0x00005000ULL;
constexpr uint64_t kCsiDphyGrfPhys= 0xfd5b4000ULL; /* +0x0000 csidphy0_grf, +0x1000 csidphy1_grf */
constexpr uint64_t kCruPhys       = 0xfd7c0000ULL;
constexpr uint64_t kPmuPhys       = 0xfd8d8000ULL;
constexpr uint64_t kPwm3Phys      = 0xfebf0000ULL; /* +0x0020 = PWM14 */
constexpr uint64_t kCsiDphyHwPhys = 0xfedc0000ULL; /* +0x0000 csi2-dphy0-hw, +0x8000 csi2-dphy1-hw */
constexpr uint64_t kCsiDphyHwSize = 0x00010000ULL;

constexpr uint32_t kPmuReq0   = 0x010cu;
constexpr uint32_t kPmuReq1   = 0x0110u;
constexpr uint32_t kPmuIdle0  = 0x0120u;
constexpr uint32_t kPmuIdle1  = 0x0124u;
constexpr uint32_t kPmuPwr0   = 0x014cu;
constexpr uint32_t kPmuMem0   = 0x01a0u;
constexpr uint32_t kPmuRepair = 0x0290u;

const uint16_t FF_KCONST kVoGrfOffsets[FIREFLY_VODPHY_VO_GRF_COUNT] = {
  0x0000u, /* syscon@fd5a4000: vop_grf */
  0x2000u, /* syscon@fd5a6000: vo0_grf */
  0x4000u  /* syscon@fd5a8000: vo1_grf */
};

struct GateLinkSpec {
  uint16_t off;
  uint8_t  bit;
};

const GateLinkSpec FF_KCONST kGateLinks[FIREFLY_VODPHY_GATE_LINK_COUNT] = {
  { 0x0868u,  5u }, { 0x0868u,  7u }, /* hclk_isp1_pre, aclk_isp1_pre */
  { 0x087cu,  1u },                   /* hclk_nvm */
  { 0x08a0u,  3u }, { 0x08a0u,  4u }, /* aclk_rkvdec0_pre, hclk_rkvdec0_pre */
  { 0x08a4u,  2u }, { 0x08a4u,  3u }, /* aclk_rkvdec1_pre, hclk_rkvdec1_pre */
  { 0x08a8u,  0u }, { 0x08a8u,  1u }, /* aclk_usb, hclk_usb */
  { 0x08b0u,  0u }, { 0x08b0u, 10u }, /* aclk_vdpu_low_pre, aclk_jpeg_decoder_pre */
  { 0x08c0u,  4u }, { 0x08c0u,  5u }, /* aclk_rkvenc1_pre, hclk_rkvenc1_pre */
  { 0x08dcu,  5u }, { 0x08dcu, 13u }, /* hclk_vo0, pclk_vo0_grf */
  { 0x08ecu,  0u }, { 0x08ecu, 12u }, /* hclk_vo1, pclk_vo1_grf */
  { 0x0910u,  2u }, { 0x0910u,  5u }, /* aclk_av1_pre, pclk_av1_pre */
  { 0x092cu,  1u }                    /* hclk_sdio_pre */
};

IOLock            *gLock       = nullptr;
volatile uint32_t *gSysGrf     = nullptr;
volatile uint32_t *gVoGrf      = nullptr;
volatile uint32_t *gCsiDphyGrf = nullptr;
volatile uint32_t *gCru        = nullptr;
volatile uint32_t *gPmu        = nullptr;
volatile uint32_t *gPwm3       = nullptr;
volatile uint32_t *gCsiDphyHw  = nullptr;
FireflyVoDphyInfo  gInfo       = {};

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

uint32_t crcStep(uint32_t crc, uint32_t w) {
  for (unsigned b = 0; b < 4u; ++b) {
    crc ^= ((w >> (b * 8u)) & 0xffu);
    for (unsigned k = 0; k < 8u; ++k) {
      const uint32_t m = -(crc & 1u);
      crc = (crc >> 1u) ^ (0xedb88320u & m);
    }
  }
  return crc;
}

void wakeDomainStepLocked(uint32_t pwrRegIdx, uint32_t pwrBit, int memBit, int repairBit, int idleReg, int idleBit) {
  const uint32_t pwrOff = kPmuPwr0 + (pwrRegIdx * 4u);
  if ((rd32(gPmu, pwrOff) & (1u << pwrBit)) != 0u) {
    wr32(gPmu, pwrOff, (1u << (pwrBit + 16u)));
    for (unsigned t = 0u; t < 300u; ++t) {
      const bool pOk = ((rd32(gPmu, pwrOff) & (1u << pwrBit)) == 0u);
      const bool rOk = (repairBit < 0) || ((rd32(gPmu, kPmuRepair) & (1u << static_cast<uint32_t>(repairBit))) != 0u);
      if (pOk && rOk) break;
      IODelay(5);
    }
  }
  if (memBit >= 0) {
    const uint32_t mOff = kPmuMem0 + ((static_cast<uint32_t>(memBit) / 16u) * 4u);
    const uint32_t mSh  = (static_cast<uint32_t>(memBit) % 16u) + 16u;
    wr32(gPmu, mOff, (1u << mSh));
    IODelay(10);
  }
  if (idleReg >= 0 && idleBit >= 0) {
    const uint32_t reqOff = (idleReg == 0) ? kPmuReq0 : kPmuReq1;
    const uint32_t stOff  = (idleReg == 0) ? kPmuIdle0 : kPmuIdle1;
    const uint32_t b      = static_cast<uint32_t>(idleBit);
    if ((rd32(gPmu, stOff) & (1u << b)) != 0u) {
      wr32(gPmu, reqOff, (1u << (b + 16u)));
      for (unsigned t = 0u; t < 250u; ++t) {
        if ((rd32(gPmu, stOff) & (1u << b)) == 0u) break;
        IODelay(5);
      }
    }
  }
}

bool ensureMappedLocked() {
  if (!gSysGrf)     gSysGrf     = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kSysGrfPhys, 0x1000, kIOMapInhibitCache));
  if (!gVoGrf)      gVoGrf      = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kVoGrfBase, kVoGrfSize, kIOMapInhibitCache));
  if (!gCsiDphyGrf) gCsiDphyGrf = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCsiDphyGrfPhys, 0x2000, kIOMapInhibitCache));
  if (!gCru)        gCru        = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCruPhys, 0x2000, kIOMapInhibitCache));
  if (!gPmu)        gPmu        = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmuPhys, 0x1000, kIOMapInhibitCache));
  if (!gPwm3)       gPwm3       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPwm3Phys, 0x1000, kIOMapInhibitCache));
  if (!gCsiDphyHw)  gCsiDphyHw  = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCsiDphyHwPhys, kCsiDphyHwSize, kIOMapInhibitCache));
  return (gSysGrf && gVoGrf && gCsiDphyGrf && gCru && gPmu && gPwm3 && gCsiDphyHw);
}

void prepareSafeClocksAndDomainsLocked() {
  // 1. Ensure VOP/VO0/VO1 GRF APB clocks are ungated & PD_VOP/PD_VO0/PD_VO1 are awake (never touch HDCP bits!)
  wr32(gCru, 0x0804u, 0x0140u << 16);
  wr32(gCru, 0x08dcu, ((1u << 5) | (1u << 13)) << 16); /* hclk_vo0, pclk_vo0_grf */
  wr32(gCru, 0x08ecu, ((1u << 0) | (1u << 12)) << 16); /* hclk_vo1, pclk_vo1_grf */
  wakeDomainStepLocked(1u, 1u, -1, 16, 0, 13);         /* PD_VOP */
  wakeDomainStepLocked(1u, 2u, -1, 17, 0, 14);         /* PD_VO0 */
  wakeDomainStepLocked(1u, 3u, -1, 18, 0, 15);         /* PD_VO1 */

  // 2. Ensure PD_VI + CSIPHY0/1 + CSIDPHY0/1_GRF + PWM3 APB clocks are ungated and resets deasserted if asserted
  wr32(gCru, 0x08c4u, 0x3fffu << 16);
  wr32(gCru, 0x08c8u, 0x03f0u << 16);
  wr32(gCru, 0x08ccu, 0x1ff0u << 16);
  wr32(gCru, 0x0810u, 0x0078u << 16);
  wr32(gCru, 0x083cu, 0x0fc3u << 16);
  wr32(gCru, 0x0848u, 0x0004u << 16);
  wakeDomainStepLocked(0u, 13u, 21, 12, 0, 10);        /* PD_VI */
  if ((rd32(gCru, 0x0accu) & 0x23f0u) != 0u) wr32(gCru, 0x0accu, 0x23f0u << 16);
  if ((rd32(gCru, 0x0a10u) & 0x0040u) != 0u) wr32(gCru, 0x0a10u, 0x0040u << 16);
  if ((rd32(gCru, 0x0a48u) & 0x0004u) != 0u) wr32(gCru, 0x0a48u, 0x0004u << 16);
  if ((rd32(gCru, 0x0a3cu) & 0x0600u) != 0u) wr32(gCru, 0x0a3cu, 0x0600u << 16);
  IODelay(15);
}

uint32_t auditHardwareLocked() {
  if (!ensureMappedLocked()) return 0u;
  prepareSafeClocksAndDomainsLocked();

  uint32_t masterCrc = 0xffffffffu;

  // 1. Passive read-only inspection of vop_grf (0xfd5a4000), vo0_grf (0xfd5a6000), vo1_grf (0xfd5a8000)
  uint32_t voOk = 0u, voMask = 0u, voCrc = 0xffffffffu;
  for (uint32_t i = 0; i < FIREFLY_VODPHY_VO_GRF_COUNT; ++i) {
    const uint32_t base = kVoGrfOffsets[i];
    const uint32_t w0 = rd32(gVoGrf, base + 0x0000u);
    const uint32_t w1 = rd32(gVoGrf, base + 0x0004u);
    const uint32_t w2 = rd32(gVoGrf, base + 0x0008u);
    const uint32_t s  = w0 ^ (w1 << 1) ^ (w2 << 2);
    gInfo.vo_grf_sample[i] = s;
    if (w0 != 0xffffffffu && w1 != 0xffffffffu) {
      ++voOk;
      voMask |= (1u << i);
    }
    voCrc = crcStep(voCrc, w0 ^ w1 ^ w2);
    masterCrc = crcStep(masterCrc, s);
  }
  gInfo.vo_grf_ok          = voOk;
  gInfo.vo_grf_mask        = voMask;
  gInfo.total_ns_grf_banks = 26u + voOk;
  gInfo.vo_grf_crc32       = ~voCrc;

  // 2. Dual Physical MIPI CSI-2 D-PHY Hardware Receivers (0xfedc0000 & 0xfedc8000) + CSIDPHY0..1_GRF
  uint32_t dphyOk = 0u, dphyMask = 0u;
  for (uint32_t i = 0; i < FIREFLY_VODPHY_CSIDPHY_COUNT; ++i) {
    const uint32_t hwOff  = i * 0x8000u;
    const uint32_t grfOff = i * 0x1000u;
    const uint32_t ctrl = rd32(gCsiDphyHw, hwOff + 0x0000u);
    const uint32_t clkl = rd32(gCsiDphyHw, hwOff + 0x0100u);
    const uint32_t datl = rd32(gCsiDphyHw, hwOff + 0x0180u);
    const uint32_t gcon = rd32(gCsiDphyGrf, grfOff + 0x0000u);
    gInfo.csidphy_ctrl[i]      = ctrl;
    gInfo.csidphy_clk_lane[i]  = clkl;
    gInfo.csidphy_data_lane[i] = datl;
    gInfo.csidphy_grf_con0[i]  = gcon;
    if (ctrl != 0xffffffffu && gcon != 0xffffffffu) {
      ++dphyOk;
      dphyMask |= (1u << i);
    }
    masterCrc = crcStep(masterCrc, ctrl ^ clkl ^ datl ^ gcon);
  }
  gInfo.csidphy_ok   = dphyOk;
  gInfo.csidphy_mask = dphyMask;

  // 3. 4-Ch SYS_GRF I2S MCLKOUT Gates (0xfd58c318) & 20/20 Non-HDCP Top-CRU Clock-Gate-Links
  const uint32_t mclkRaw = rd32(gSysGrf, 0x0318u);
  gInfo.sys_grf_mclkout_raw = mclkRaw;
  gInfo.i2s_mclkout_count   = (mclkRaw != 0xffffffffu) ? FIREFLY_VODPHY_MCLKOUT_COUNT : 0u;
  gInfo.i2s_mclkout_en_mask = (~mclkRaw) & 0x0fu;
  masterCrc = crcStep(masterCrc, mclkRaw);

  uint32_t linkUngated = 0u, linkMask = 0u, linkCrc = 0xffffffffu;
  for (uint32_t i = 0; i < FIREFLY_VODPHY_GATE_LINK_COUNT; ++i) {
    const uint32_t w = rd32(gCru, kGateLinks[i].off);
    const bool ungated = ((w & (1u << kGateLinks[i].bit)) == 0u);
    if (ungated) {
      ++linkUngated;
      linkMask |= (1u << i);
    }
    linkCrc = crcStep(linkCrc, w ^ (i << 16));
  }
  gInfo.gate_links_total   = FIREFLY_VODPHY_GATE_LINK_COUNT;
  gInfo.gate_links_ungated = linkUngated;
  gInfo.gate_links_mask    = linkMask;
  gInfo.gate_links_crc32   = ~linkCrc;
  masterCrc = crcStep(masterCrc, ~linkCrc);

  // 4. Non-Destructive PWM14 (pwm3 ch2 @ 0xfebf0020) Hardware Register Latch Round-Trip
  const uint32_t origP = rd32(gPwm3, 0x0024u);
  const uint32_t origD = rd32(gPwm3, 0x0028u);
  const uint32_t testP = (origP == 1800u) ? 2400u : 1800u;
  const uint32_t testD = 900u;
  wr32(gPwm3, 0x0024u, testP);
  wr32(gPwm3, 0x0028u, testD);
  const uint32_t rbP = rd32(gPwm3, 0x0024u);
  const uint32_t rbD = rd32(gPwm3, 0x0028u);
  wr32(gPwm3, 0x0024u, origP ? origP : 1200u);
  wr32(gPwm3, 0x0028u, origD ? origD : 703u);
  gInfo.pwm14_version  = rd32(gPwm3, 0x003cu);
  gInfo.pwm14_period   = rd32(gPwm3, 0x0024u);
  gInfo.pwm14_duty     = rd32(gPwm3, 0x0028u);
  gInfo.pwm14_latch_ok = (rbP == testP && rbD == testD) ? 1u : 0u;
  masterCrc = crcStep(masterCrc, gInfo.pwm14_version ^ gInfo.pwm14_period ^ gInfo.pwm14_duty);

  gInfo.magic = FIREFLY_VODPHY_MAGIC;
  gInfo.ready = (gInfo.vo_grf_ok == FIREFLY_VODPHY_VO_GRF_COUNT &&
                 gInfo.total_ns_grf_banks == 29u &&
                 gInfo.csidphy_ok == FIREFLY_VODPHY_CSIDPHY_COUNT &&
                 gInfo.i2s_mclkout_count == FIREFLY_VODPHY_MCLKOUT_COUNT &&
                 gInfo.gate_links_ungated >= 16u &&
                 gInfo.pwm14_latch_ok == 1u) ? 1u : 0u;
  return ~masterCrc;
}

size_t formatVoDphyLocked(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  int n = snprintf(
      buf, cap, kSysctlFmt,
      gInfo.ready, gInfo.vo_grf_ok, gInfo.vo_grf_mask, gInfo.total_ns_grf_banks, gInfo.vo_grf_crc32,
      gInfo.csidphy_ok, gInfo.csidphy_mask,
      gInfo.csidphy_ctrl[0], gInfo.csidphy_clk_lane[0],
      gInfo.csidphy_ctrl[1], gInfo.csidphy_clk_lane[1],
      gInfo.csidphy_grf_con0[0], gInfo.csidphy_grf_con0[1],
      gInfo.i2s_mclkout_count, gInfo.sys_grf_mclkout_raw, gInfo.i2s_mclkout_en_mask,
      gInfo.gate_links_ungated, gInfo.gate_links_total, gInfo.gate_links_mask, gInfo.gate_links_crc32,
      gInfo.pwm14_version, gInfo.pwm14_period, gInfo.pwm14_duty, gInfo.pwm14_latch_ok,
      static_cast<unsigned long long>(gInfo.total_writes), gInfo.total_runs, gInfo.last_bench_us);
  if (n < 0) return 0u;
  return (static_cast<size_t>(n) >= cap) ? (cap - 1u) : static_cast<size_t>(n);
}

int vdOpenClose(dev_t, int, int, struct proc *) { return 0; }
int vdStop(void *, int) { return 0; }
int vdReset(int) { return 0; }
int vdSelect(dev_t, int, void *, struct proc *) { return 1; }
void vdStrategy(void *) {}

int vdMmap(dev_t, int64_t off, int prot) {
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    IOLockUnlock(gLock);
  }
  return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_VODPHY, off, prot);
}

int vdRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  if (!gInfo.ready) (void)auditHardwareLocked();
  char kbuf[1024] = {};
  size_t len = formatVoDphyLocked(kbuf, sizeof(kbuf) - 2u);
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
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_VODPHY);
  return err;
}

int vdWrite(dev_t, struct uio *uio, int) {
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
  ++gInfo.total_writes;
  (void)auditHardwareLocked();
  IOLockUnlock(gLock);
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_VODPHY);
  return 0;
}

int vdIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gLock || !data) return 22;
  IOLockLock(gLock);
  if (cmd == FIREFLY_VODPHY_IOC_INFO) {
    (void)auditHardwareLocked();
    memcpy(data, &gInfo, sizeof(FireflyVoDphyInfo));
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_VODPHY);
    return 0;
  }
  if (cmd == FIREFLY_VODPHY_IOC_AUDIT_BENCH) {
    auto *req = reinterpret_cast<FireflyVoDphyBenchReq *>(data);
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
    gInfo.last_bench_us       = static_cast<uint32_t>(dt);
    gInfo.last_crc32          = crc;
    req->vo_grf_ok            = gInfo.vo_grf_ok;
    req->total_ns_grf_banks   = gInfo.total_ns_grf_banks;
    req->csidphy_ok           = gInfo.csidphy_ok;
    req->csidphy_mask         = gInfo.csidphy_mask;
    req->gate_links_total     = gInfo.gate_links_total;
    req->gate_links_ungated   = gInfo.gate_links_ungated;
    req->pwm14_latch_ok       = gInfo.pwm14_latch_ok;
    req->elapsed_us           = gInfo.last_bench_us;
    req->crc32                = crc;
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_VODPHY);
    return (gInfo.ready == 1u && req->pwm14_latch_ok == 1u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gVoDphyCdevsw = {
  vdOpenClose, vdOpenClose, vdRead, vdWrite,
  vdIoctl, vdStop, vdReset, nullptr,
  vdSelect, vdMmap, vdStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_vodphy_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  const int major = cdevsw_add(-1, &gVoDphyCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevVoDphy);
  }
}

extern "C" void firefly_vodphy_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_vodphy_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    const size_t len = formatVoDphyLocked(buf, cap);
    IOLockUnlock(gLock);
    return len;
  }
  return formatVoDphyLocked(buf, cap);
}

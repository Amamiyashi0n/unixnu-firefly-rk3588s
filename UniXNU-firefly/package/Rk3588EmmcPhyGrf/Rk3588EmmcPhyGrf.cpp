// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588EmmcPhyGrf.cpp: Lazy Zero-g_io_map RK3588S DWCMSHC eMMC 5.1 HS400ES & 6-Tap Strobe DLL,
//                       Type-C0 SuperSpeed+ USB3.1/DP1.4 4-Lane Combo PMA/PCS PHY,
//                       10-Bank Cluster/Accelerator/Display-CSI GRF Matrix (26/26 SoC GRF/IOC),
//                       12-Block VI/ISP/NPU/SDMMC NoC QoS Extension (42/42 SoC QoS) & PWM14 Driver
//                       (-mgeneral-regs-only, 0 __cstring, non-recursive formatEmmcPhyLocked)

#include "Rk3588EmmcPhyGrf.h"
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

namespace {

const char FF_KCONST kDevEmmcPhy[] = "rkemmcphy";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u dwcmshc ver=0x%x(sdhci=0x%x) bus=%ubit adma2=%u hs400es=%u "
    "dll_lock=%u(taps=%u,strb=0x%x,rx=0x%x,tx=0x%x) "
    "usbdp=%u(lanes=%u/4,grf=0x%x,cmn=0x%x,pcs=0x%x) "
    "grf_ext=%u/10(mask=0x%x,crc=0x%08x) "
    "qos_ext=%u/12(latch=%u,crc=0x%08x) pwm14=%u/%u "
    "wr=%llu runs=%u last_us=%u";

constexpr uint64_t kCruPhys       = 0xfd7c0000ULL;
constexpr uint64_t kPmu1CruPhys   = 0xfd7f0000ULL;
constexpr uint64_t kPmuPhys       = 0xfd8d8000ULL;
constexpr uint64_t kEmmcPhys      = 0xfe2e0000ULL;
constexpr uint64_t kUsbdpPhy0Phys = 0xfed80000ULL;
constexpr uint64_t kUsbdpGrf0Phys = 0xfd5c8000ULL;
constexpr uint64_t kGrfExtBase    = 0xfd590000ULL;
constexpr uint64_t kGrfExtSize    = 0x00060000ULL; /* covers 0xfd590000..0xfd5effff */
constexpr uint64_t kQosBase       = 0xfdf30000ULL;
constexpr uint64_t kQosSize       = 0x00050000ULL; /* covers 0xfdf30000..0xfdf7ffff */
constexpr uint64_t kPwm3Phys      = 0xfebf0000ULL; /* +0x20 = PWM14 */

constexpr uint32_t kPmuReq0       = 0x010cu;
constexpr uint32_t kPmuReq1       = 0x0110u;
constexpr uint32_t kPmuIdle0      = 0x0120u;
constexpr uint32_t kPmuIdle1      = 0x0124u;
constexpr uint32_t kPmuPwr0       = 0x014cu;
constexpr uint32_t kPmuMem0       = 0x01a0u;
constexpr uint32_t kPmuMemSt1     = 0x01f8u;
constexpr uint32_t kPmuRepair     = 0x0290u;

// 10 Previously-Uncovered Enabled GRF Syscon Banks (offsets from 0xfd590000):
//   0: bigcore0_grf (0xfd590000), 1: bigcore1_grf (0xfd592000), 2: litcore_grf (0xfd594000),
//   3: dsu_grf      (0xfd598000), 4: gpu_grf      (0xfd5a0000), 5: npu_grf     (0xfd5a2000),
//   6: csidphy0_grf (0xfd5b4000), 7: csidphy1_grf (0xfd5b5000), 8: mipidcphy0_grf (0xfd5e8000),
//   9: mipidcphy1_grf (0xfd5ec000)
const uint32_t FF_KCONST kGrfExtOffsets[FIREFLY_EMMCPHY_GRF_BANK_COUNT] = {
  0x00000u, 0x02000u, 0x04000u, 0x08000u, 0x10000u,
  0x12000u, 0x24000u, 0x25000u, 0x58000u, 0x5c000u
};

// 12 Remaining Enabled (status == "okay") VI/ISP/NPU/SDMMC NoC QoS Shapers (offsets from 0xfdf30000):
//   0: qos_sdmmc    (0xfdf3d800), 1: qos_isp0_mro (0xfdf40400), 2: qos_isp0_mwo (0xfdf40500),
//   3: qos_vicap_m0 (0xfdf40600), 4: qos_vicap_m1 (0xfdf40800), 5: qos_isp1_mwo (0xfdf41000),
//   6: qos_isp1_mro (0xfdf41100), 7: qos_npu1     (0xfdf70000), 8: qos_npu2     (0xfdf71000),
//   9: qos_npu0_mwr (0xfdf72000), 10: qos_npu0_mro(0xfdf72200), 11: qos_mcu_npu (0xfdf72400)
const uint32_t FF_KCONST kQosExtOffsets[FIREFLY_EMMCPHY_QOS_EXT_COUNT] = {
  0x0d800u, 0x10400u, 0x10500u, 0x10600u, 0x10800u, 0x11000u,
  0x11100u, 0x40000u, 0x41000u, 0x42000u, 0x42200u, 0x42400u
};

IOLock *gLock                  = nullptr;
volatile uint32_t *gCru        = nullptr;
volatile uint32_t *gPmu1Cru    = nullptr;
volatile uint32_t *gPmu        = nullptr;
volatile uint32_t *gEmmc       = nullptr;
volatile uint32_t *gUsbdpPhy0  = nullptr;
volatile uint32_t *gUsbdpGrf0  = nullptr;
volatile uint32_t *gGrfExt     = nullptr;
volatile uint32_t *gQosArena   = nullptr;
volatile uint32_t *gPwm3       = nullptr;

FireflyEmmcPhyInfo gInfo = {};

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

uint32_t crcStep32(uint32_t crc, uint32_t word) {
  for (unsigned byteIdx = 0u; byteIdx < 4u; ++byteIdx) {
    crc ^= (word >> (byteIdx * 8u)) & 0xffu;
    for (unsigned b = 0u; b < 8u; ++b) {
      crc = (crc >> 1) ^ (0xedb88320u & (0u - (crc & 1u)));
    }
  }
  return crc;
}

void wakeDomainStepLocked(uint32_t pwrOff, uint32_t pwrBit, int memBit, int repairBit, int idleReg, int idleBit) {
  const uint32_t pwrReg = kPmuPwr0 + pwrOff;
  if ((rd32(gPmu, pwrReg) & (1u << pwrBit)) != 0u) {
    if (memBit >= 0 && (rd32(gPmu, kPmuMemSt1) & (1u << static_cast<uint32_t>(memBit))) == 0u) {
      const uint32_t mOff = kPmuMem0 + (static_cast<uint32_t>(memBit / 16) * 4u);
      const uint32_t mBit = static_cast<uint32_t>(memBit % 16);
      wr32(gPmu, mOff, (1u << (mBit + 16u)) | (1u << mBit));
      IODelay(15);
      wr32(gPmu, mOff, (1u << (mBit + 16u)));
      IODelay(15);
    }
    wr32(gPmu, pwrReg, (1u << (pwrBit + 16u)));
    for (unsigned t = 0u; t < 250u; ++t) {
      const bool pOk = ((rd32(gPmu, pwrReg) & (1u << pwrBit)) == 0u);
      const bool rOk = (repairBit < 0) || ((rd32(gPmu, kPmuRepair) & (1u << static_cast<uint32_t>(repairBit))) != 0u);
      if (pOk && rOk) break;
      IODelay(5);
    }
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
  if (!gCru)       gCru       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCruPhys, 0x2000, kIOMapInhibitCache));
  if (!gPmu1Cru)   gPmu1Cru   = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmu1CruPhys, 0x2000, kIOMapInhibitCache));
  if (!gPmu)       gPmu       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmuPhys, 0x1000, kIOMapInhibitCache));
  if (!gEmmc)      gEmmc      = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kEmmcPhys, 0x1000, kIOMapInhibitCache));
  if (!gUsbdpPhy0) gUsbdpPhy0 = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kUsbdpPhy0Phys, 0x10000, kIOMapInhibitCache));
  if (!gUsbdpGrf0) gUsbdpGrf0 = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kUsbdpGrf0Phys, 0x1000, kIOMapInhibitCache));
  if (!gGrfExt)    gGrfExt    = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kGrfExtBase, kGrfExtSize, kIOMapInhibitCache));
  if (!gQosArena)  gQosArena  = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kQosBase, kQosSize, kIOMapInhibitCache));
  if (!gPwm3)      gPwm3      = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPwm3Phys, 0x1000, kIOMapInhibitCache));
  return (gCru && gPmu1Cru && gPmu && gEmmc && gUsbdpPhy0 && gUsbdpGrf0 && gGrfExt && gQosArena && gPwm3);
}

void prepareClocksAndSafeDomainsLocked() {
  // 1. Ensure NPU (PD_NPU -> PD_NPUTOP -> PD_NPU1/2), GPU (PD_GPU), VI/ISP1, and SECURE/SDMMC power & clocks are awake
  wr32(gCru, 0x0874u, 0xffff0000u);
  wr32(gCru, 0x086cu, 0x00ff0000u);
  wr32(gCru, 0x0870u, 0x00ff0000u);
  wakeDomainStepLocked(0x0u, 1u, -1, -1, -1, -1);
  wakeDomainStepLocked(0x0u, 3u, 11,  2,  0,  1);
  wakeDomainStepLocked(0x0u, 4u, 12,  3,  0,  2);
  wakeDomainStepLocked(0x0u, 5u, 13,  4,  0,  3);

  wr32(gCru, 0x0908u, 0x00ff0000u);
  wakeDomainStepLocked(0x0u, 0u, -1,  1,  0,  0);

  wr32(gCru, 0x08c4u, 0xffff0000u);
  wr32(gCru, 0x08c8u, 0xffff0000u);
  wr32(gCru, 0x08ccu, 0x1ff00000u);
  wr32(gCru, 0x0868u, 0x0fff0000u);
  wakeDomainStepLocked(0x0u, 13u, 21, 12,  0, 10);
  wakeDomainStepLocked(0x0u, 15u, 23, 14,  0, 11);

  wr32(gCru, 0x08acu, 0xffff0000u);
  wr32(gCru, 0x08b0u, 0xffff0000u);
  wakeDomainStepLocked(0x4u, 12u, -1, -1, -1, -1);
  wakeDomainStepLocked(0x4u, 13u, -1, -1, -1, -1);

  // 2. Ungate MIPI-DCPHY0/1 & CSIPHY0/1 GRF APB clocks + PWM3 APB/func clocks
  wr32(gCru, 0x0804u, 0x0140u << 16);
  wr32(gCru, 0x080cu, 0xc000u << 16);
  wr32(gCru, 0x0810u, 0x0078u << 16);
  wr32(gCru, 0x083cu, 0x0fc3u << 16);
  wr32(gCru, 0x0848u, 0x0004u << 16);

  // 3. Ungate USBDPPHY0_GRF & USBDP_PHY0 APB/immortal/ref clocks; ONLY deassert APB resets if currently asserted (never assert!)
  wr32(gCru, 0x0920u, 0x0006u << 16);
  wr32(gCru, 0x0808u, 0x0100u << 16);
  wr32(gPmu1Cru, 0x0810u, 0x0808u << 16);
  if ((rd32(gCru, 0x0b20u) & 0x0006u) != 0u) {
    wr32(gCru, 0x0b20u, 0x0006u << 16);
  }
  if ((rd32(gCru, 0x0a08u) & 0x0f00u) != 0u) {
    wr32(gCru, 0x0a08u, 0x0f00u << 16);
  }
  IODelay(15);
}

uint32_t auditHardwareLocked() {
  if (!ensureMappedLocked()) return 0u;
  prepareClocksAndSafeDomainsLocked();

  uint32_t masterCrc = 0xffffffffu;

  // 1. Synopsys DWCMSHC eMMC 5.1 HS400ES & 6-Tap Strobe DLL (0xfe2e0000 — 100% passive read-only, 0 writes)
  const uint32_t ps     = rd32(gEmmc, 0x0024u);
  const uint32_t hc1Pwr = rd32(gEmmc, 0x0028u);
  const uint32_t clkTo  = rd32(gEmmc, 0x002cu);
  const uint32_t acHc2  = rd32(gEmmc, 0x003cu);
  const uint32_t cap0   = rd32(gEmmc, 0x0040u);
  const uint32_t cap1   = rd32(gEmmc, 0x0044u);
  const uint32_t admaLo = rd32(gEmmc, 0x0058u);
  const uint32_t vPtr   = rd32(gEmmc, 0x00e8u) & 0xfffu;
  const uint32_t slotV  = rd32(gEmmc, 0x00fcu);

  const uint32_t hc1 = hc1Pwr & 0xffu;
  const uint32_t pwr = (hc1Pwr >> 8) & 0xffu;
  const uint32_t clk = clkTo & 0xffffu;
  const uint32_t hc2 = (acHc2 >> 16) & 0xffffu;

  uint32_t verId = 0u, verType = 0u, vCtrl = 0u;
  if (vPtr >= 0x100u && vPtr <= 0x700u) {
    verId   = rd32(gEmmc, vPtr + 0x00u);
    verType = rd32(gEmmc, vPtr + 0x04u);
    vCtrl   = rd32(gEmmc, vPtr + 0x2cu);
  }

  const uint32_t dllCtrl   = rd32(gEmmc, 0x0800u);
  const uint32_t dllRx     = rd32(gEmmc, 0x0804u);
  const uint32_t dllTx     = rd32(gEmmc, 0x0808u);
  const uint32_t dllStrb   = rd32(gEmmc, 0x080cu);
  const uint32_t dllCmd    = rd32(gEmmc, 0x0810u);
  const uint32_t dllSt0    = rd32(gEmmc, 0x0840u);
  const uint32_t dllSt1    = rd32(gEmmc, 0x0844u);

  gInfo.emmc_sdhci_ver      = (slotV >> 16) & 0xffffu;
  gInfo.emmc_ver_id         = verId;
  gInfo.emmc_ver_type       = verType;
  gInfo.emmc_vendor_ctrl    = vCtrl;
  gInfo.emmc_present_state  = ps;
  gInfo.emmc_host_ctrl1     = hc1;
  gInfo.emmc_pwr_ctrl       = pwr;
  gInfo.emmc_clk_ctrl       = clk;
  gInfo.emmc_host_ctrl2     = hc2;
  gInfo.emmc_cap0           = cap0;
  gInfo.emmc_cap1           = cap1;
  gInfo.emmc_adma_addr_lo   = admaLo;
  gInfo.emmc_bus_width_bits = (hc1 & (1u << 5)) ? 8u : ((hc1 & (1u << 1)) ? 4u : 1u);
  gInfo.emmc_adma2_enabled  = (((hc1 >> 3) & 3u) == 2u) ? 1u : 0u;
  gInfo.emmc_hs400_es       = (((hc2 & 7u) >= 4u) || ((vCtrl & 0x101u) != 0u)) ? 1u : 0u;
  gInfo.dll_ctrl            = dllCtrl;
  gInfo.dll_rxclk           = dllRx;
  gInfo.dll_txclk           = dllTx;
  gInfo.dll_strbin          = dllStrb;
  gInfo.dll_cmdout          = dllCmd;
  gInfo.dll_status0         = dllSt0;
  gInfo.dll_status1         = dllSt1;
  gInfo.dll_locked          = ((dllSt0 & 0x300u) == 0x100u) ? 1u : 0u;
  gInfo.dll_lock_taps       = dllSt0 & 0xffu;

  masterCrc = crcStep32(masterCrc, verId);
  masterCrc = crcStep32(masterCrc, cap0);
  masterCrc = crcStep32(masterCrc, dllSt0);
  masterCrc = crcStep32(masterCrc, dllStrb);

  // 2. Type-C0 SuperSpeed+ USB3.1/DP1.4 4-Lane Combo PMA/CMN/TRSV/PCS PHY (0xfed80000 + 0xfd5c8000)
  const uint32_t uGrf0 = rd32(gUsbdpGrf0, 0x0000u);
  const uint32_t uGrf1 = rd32(gUsbdpGrf0, 0x0004u);
  const uint32_t cmn0  = rd32(gUsbdpPhy0, 0x0000u);
  const uint32_t cmn1  = rd32(gUsbdpPhy0, 0x00c0u);
  const uint32_t pcs0  = rd32(gUsbdpPhy0, 0x4000u);
  uint32_t uCrc = 0xffffffffu;
  uCrc = crcStep32(uCrc, uGrf0);
  uCrc = crcStep32(uCrc, cmn0);
  uCrc = crcStep32(uCrc, cmn1);
  uCrc = crcStep32(uCrc, pcs0);
  uint32_t lanesOk = 0u;
  for (uint32_t ln = 0u; ln < FIREFLY_EMMCPHY_LANE_COUNT; ++ln) {
    const uint32_t lv = rd32(gUsbdpPhy0, 0x0800u + ln * 0x0400u);
    gInfo.usbdp_trsv_lane[ln] = lv;
    uCrc = crcStep32(uCrc, lv);
    if (lv != 0xffffffffu) ++lanesOk;
  }
  gInfo.usbdp_grf_con0 = uGrf0;
  gInfo.usbdp_grf_sts0 = uGrf1;
  gInfo.usbdp_cmn_reg0 = cmn0;
  gInfo.usbdp_cmn_reg1 = cmn1;
  gInfo.usbdp_pcs_reg0 = pcs0;
  gInfo.usbdp_lanes_ok = lanesOk;
  gInfo.usbdp_crc32    = ~uCrc;
  gInfo.usbdp_ready    = (uGrf0 != 0xffffffffu && cmn0 != 0xffffffffu && pcs0 != 0xffffffffu && lanesOk == 4u) ? 1u : 0u;
  masterCrc = crcStep32(masterCrc, gInfo.usbdp_crc32);

  // 3. 10-Bank Cluster / Accelerator / Camera-Display GRF Matrix (0xfd590000..0xfd5ec000)
  uint32_t grfOk = 0u, grfMask = 0u, grfCrc = 0xffffffffu;
  for (uint32_t b = 0u; b < FIREFLY_EMMCPHY_GRF_BANK_COUNT; ++b) {
    const uint32_t off = kGrfExtOffsets[b];
    const uint32_t v0  = rd32(gGrfExt, off + 0x00u);
    const uint32_t v1  = rd32(gGrfExt, off + 0x04u);
    gInfo.grf_sample[b] = v0;
    grfCrc = crcStep32(grfCrc, v0 ^ (v1 << 1));
    if (v0 != 0xffffffffu && v1 != 0xffffffffu) {
      ++grfOk;
      grfMask |= (1u << b);
    }
  }
  gInfo.grf_banks_total = FIREFLY_EMMCPHY_GRF_BANK_COUNT;
  gInfo.grf_banks_ok    = grfOk;
  gInfo.grf_ready_mask  = grfMask;
  gInfo.grf_crc32       = ~grfCrc;
  masterCrc = crcStep32(masterCrc, gInfo.grf_crc32);

  // 4. 12-Block VI/ISP/NPU/SDMMC NoC QoS Extension (0xfdf3d800..0xfdf72400) & PWM14
  uint32_t qosOk = 0u, qosCrc = 0xffffffffu;
  for (uint32_t q = 0u; q < FIREFLY_EMMCPHY_QOS_EXT_COUNT; ++q) {
    const uint32_t qOff = kQosExtOffsets[q];
    const uint32_t qId  = rd32(gQosArena, qOff + 0x00u);
    const uint32_t prio = rd32(gQosArena, qOff + 0x08u);
    const uint32_t mode = rd32(gQosArena, qOff + 0x0cu);
    gInfo.qos_ext_prio[q] = prio;
    gInfo.qos_ext_mode[q] = mode;
    qosCrc = crcStep32(qosCrc, qId ^ (prio << 8) ^ (mode << 16));
    if (qId != 0xffffffffu && prio != 0xffffffffu) ++qosOk;
  }
  // Safe non-destructive QOS_BANDWIDTH (+0x10) latch verify on idle qos_npu0_mro (slot 10, 0xfdf72200)
  const uint32_t latchOff = kQosExtOffsets[10] + 0x10u;
  const uint32_t origBw   = rd32(gQosArena, latchOff);
  wr32(gQosArena, latchOff, 0x0000015au);
  const uint32_t rbBw     = rd32(gQosArena, latchOff) & 0x7fffu;
  wr32(gQosArena, latchOff, origBw);
  gInfo.qos_ext_total    = FIREFLY_EMMCPHY_QOS_EXT_COUNT;
  gInfo.qos_ext_ok       = qosOk;
  gInfo.qos_ext_latch_ok = (rbBw == 0x015au) ? 1u : 0u;
  gInfo.qos_ext_crc32    = ~qosCrc;
  masterCrc = crcStep32(masterCrc, gInfo.qos_ext_crc32);

  gInfo.pwm14_period = rd32(gPwm3, 0x0024u);
  gInfo.pwm14_duty   = rd32(gPwm3, 0x0028u);
  gInfo.pwm14_ctrl   = rd32(gPwm3, 0x002cu);
  masterCrc = crcStep32(masterCrc, gInfo.pwm14_period ^ gInfo.pwm14_ctrl);

  gInfo.magic = FIREFLY_EMMCPHY_MAGIC;
  gInfo.ready = (gInfo.emmc_ver_id != 0u &&
                 gInfo.emmc_ver_id != 0xffffffffu &&
                 gInfo.emmc_bus_width_bits == 8u &&
                 gInfo.dll_locked == 1u &&
                 gInfo.usbdp_ready == 1u &&
                 gInfo.grf_banks_ok == FIREFLY_EMMCPHY_GRF_BANK_COUNT &&
                 gInfo.qos_ext_ok == FIREFLY_EMMCPHY_QOS_EXT_COUNT &&
                 gInfo.qos_ext_latch_ok == 1u) ? 1u : 0u;

  return ~masterCrc;
}

// Lock-free internal formatter: caller holds gLock (prevents non-recursive IOLock self-deadlock!)
size_t formatEmmcPhyLocked(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  const int n = snprintf(
      buf, cap, kSysctlFmt,
      gInfo.ready,
      gInfo.emmc_ver_id, gInfo.emmc_sdhci_ver,
      gInfo.emmc_bus_width_bits, gInfo.emmc_adma2_enabled, gInfo.emmc_hs400_es,
      gInfo.dll_locked, gInfo.dll_lock_taps,
      gInfo.dll_strbin & 0xffffu, gInfo.dll_rxclk & 0xffffu, gInfo.dll_txclk & 0xffffu,
      gInfo.usbdp_ready, gInfo.usbdp_lanes_ok,
      gInfo.usbdp_grf_con0 & 0xffffu, gInfo.usbdp_cmn_reg0 & 0xffffu, gInfo.usbdp_pcs_reg0 & 0xffffu,
      gInfo.grf_banks_ok, gInfo.grf_ready_mask, gInfo.grf_crc32,
      gInfo.qos_ext_ok, gInfo.qos_ext_latch_ok, gInfo.qos_ext_crc32,
      gInfo.pwm14_period, gInfo.pwm14_duty,
      static_cast<unsigned long long>(gInfo.total_writes),
      gInfo.total_runs, gInfo.last_bench_us);
  if (n < 0) return 0u;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1u);
}

int epOpenClose(dev_t, int, int, struct proc *) { return 0; }
int epStop(void *, int) { return 0; }
int epReset(int) { return 0; }
int epSelect(dev_t, int, void *, struct proc *) { return 1; }
void epStrategy(void *) {}

int epMmap(dev_t, int64_t off, int prot) {
  if (gLock && off >= 0) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    IOLockUnlock(gLock);
  }
  return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_EMMCPHY, off, prot);
}

int epRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  if (!gInfo.ready) (void)auditHardwareLocked();
  char kbuf[1024] = {};
  size_t len = formatEmmcPhyLocked(kbuf, sizeof(kbuf) - 2u);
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
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_EMMCPHY);
  return err;
}

int epWrite(dev_t, struct uio *uio, int) {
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
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_EMMCPHY);
  return 0;
}

int epIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gLock || !data) return 22;
  IOLockLock(gLock);
  if (cmd == FIREFLY_EMMCPHY_IOC_INFO) {
    (void)auditHardwareLocked();
    memcpy(data, &gInfo, sizeof(FireflyEmmcPhyInfo));
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_EMMCPHY);
    return 0;
  }
  if (cmd == FIREFLY_EMMCPHY_IOC_AUDIT_BENCH) {
    auto *req = reinterpret_cast<FireflyEmmcPhyBenchReq *>(data);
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
    req->emmc_dll_locked      = gInfo.dll_locked;
    req->emmc_lock_taps       = gInfo.dll_lock_taps;
    req->emmc_bus_width_bits  = gInfo.emmc_bus_width_bits;
    req->usbdp_lanes_ok       = gInfo.usbdp_lanes_ok;
    req->grf_banks_ok         = gInfo.grf_banks_ok;
    req->qos_ext_ok           = gInfo.qos_ext_ok;
    req->qos_ext_latch_ok     = gInfo.qos_ext_latch_ok;
    req->elapsed_us           = gInfo.last_bench_us;
    req->crc32                = crc;
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_EMMCPHY);
    return (gInfo.ready == 1u &&
            req->emmc_dll_locked == 1u &&
            req->emmc_bus_width_bits == 8u &&
            req->usbdp_lanes_ok == 4u &&
            req->grf_banks_ok == FIREFLY_EMMCPHY_GRF_BANK_COUNT &&
            req->qos_ext_ok == FIREFLY_EMMCPHY_QOS_EXT_COUNT &&
            req->qos_ext_latch_ok == 1u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gEmmcPhyCdevsw = {
  epOpenClose, epOpenClose, epRead, epWrite,
  epIoctl, epStop, epReset, nullptr,
  epSelect, epMmap, epStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_emmcphy_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  const int major = cdevsw_add(-1, &gEmmcPhyCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevEmmcPhy);
  }
}

extern "C" void firefly_emmcphy_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_emmcphy_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    const size_t len = formatEmmcPhyLocked(buf, cap);
    IOLockUnlock(gLock);
    return len;
  }
  return formatEmmcPhyLocked(buf, cap);
}

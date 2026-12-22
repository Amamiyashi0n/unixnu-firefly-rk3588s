// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588UsbSysBus64.cpp: Probe 271 34th /dev/rk* Kernel Driver (64-Bit Dual-Arena 34/34 Matrix)
//                        6-Controller USB3/USB2 Fabric + 5 Enabled USB/Combo PHYs,
//                        Complete 26-Bank RK3588S Non-Secure GRF & IOC Syscon Crossbar,
//                        12-Block Coherent Storage/GICv3-ITS/HWSPINLOCK-61/6xRKTIMER/DW-WDT Fabric &
//                        64-Bit 0x3ffffffffULL Dual-Arena /dev/rk* Matrix (/dev/rkusbsys64 slot 33 @ 0x31504000)
//
// Zero g_io_map growth (all MMIO lazily mapped onto kernel_map via IOMemoryDescriptor),
// compiled with -Oz -fno-jump-tables -mgeneral-regs-only and zero __TEXT,__cstring literals.

#include "Rk3588UsbSysBus64.h"
#include "../Rk3588NocQos/Rk3588NocQos.h"

#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <kern/clock.h>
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
int firefly_phpaud64_cdev_mmap(dev_t dev, int64_t off, int prot);
int firefly_phpaud64_cdev_read(dev_t dev, struct uio *uio, int ioflag);
int firefly_phpaud64_cdev_write(dev_t dev, struct uio *uio, int ioflag);
int firefly_phpaud64_cdev_ioctl(dev_t dev, unsigned long cmd, char *data, int fflag, struct proc *p);
void firefly_phpaud64_attach_minor(int major);
typedef int64_t user_ssize_t;
typedef int64_t off_t;
int uiomove(const char *cp, int n, struct uio *uio);
user_ssize_t uio_resid(struct uio *a_uio);
off_t uio_offset(struct uio *a_uio);
}

namespace {

const char FF_KCONST kDevUsbSys64[] = "rkusbsys64";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u usb=%u/6(otg=0x%x,xhci=0x%x,ehci=0x%x/0x%x,ohci=0x%x/0x%x,phy=%u/5) "
    "syscon=%u/26(mask=0x%x,chip=0x%x) "
    "bus=%u/12(emmc=0x%x/0x%x,gic=0x%x,its=0x%x/0x%x,lk61=%u,tmr=0x%x,wdt=0x%x) "
    "cdev64=%u(slot=%u,0x%llx,p=0x%x) wr=%llu runs=%u last_us=%u";

enum MapSlot : uint8_t {
  kMapOtg0    = 0u, /* 0xfc00c000: DWC3 OTG0 global/device regs */
  kMapUsb2    = 1u, /* 0xfc800000: EHCI0/OHCI0/EHCI1/OHCI1 (0xd0000) */
  kMapXhci    = 2u, /* 0xfcd00000: DWC3 HOST2 xHCI + global regs */
  kMapSyscon  = 3u, /* 0xfd588000: all 26 enabled GRF/IOC banks (0x78000) */
  kMapCru     = 4u, /* 0xfd7c0000: Top CRU + PHP/PMU1 CRU window */
  kMapPmu1Cru = 5u, /* 0xfd7f0000: PMU1CRU */
  kMapPmu     = 6u, /* 0xfd8d8000: SYS_PMU */
  kMapEmmc    = 7u, /* 0xfe2e0000: DWCMSHC eMMC HS400ES */
  kMapHwlock  = 8u, /* 0xfe5a0000: 64-slot Hardware Spinlock */
  kMapGicIts  = 9u, /* 0xfe600000: GICD + ITS0@+0x40000 + ITS1@+0x60000 (0x70000) */
  kMapTmrWdt  = 10u,/* 0xfeae0000: 6x 64-bit RKTIMER + DW-WDT@+0x10000 (0x11000) */
  kMapCount   = 11u
};

struct MapSpec {
  uint32_t phys;
  uint32_t size;
};

const MapSpec FF_KCONST kMapSpecs[kMapCount] = {
  { 0xfc00c000u, 0x001000u },
  { 0xfc800000u, 0x0d0000u },
  { 0xfcd00000u, 0x00d000u },
  { 0xfd588000u, 0x078000u },
  { 0xfd7c0000u, 0x00a000u },
  { 0xfd7f0000u, 0x001000u },
  { 0xfd8d8000u, 0x001000u },
  { 0xfe2e0000u, 0x001000u },
  { 0xfe5a0000u, 0x001000u },
  { 0xfe600000u, 0x070000u },
  { 0xfeae0000u, 0x011000u }
};

struct __attribute__((packed)) UsbSpec {
  uint8_t  mapIdx;
  uint32_t idOff;
  uint32_t auxOff;
};

const UsbSpec FF_KCONST kUsbSpecs[FIREFLY_USBSYS64_USB_COUNT] = {
  { kMapOtg0, 0x00120u, 0x0070cu }, /* usb@fc000000: DWC3 OTG0 GSNPSID & DSTS */
  { kMapXhci, 0x0c120u, 0x00000u }, /* usb@fcd00000: DWC3 HOST2 GSNPSID & xHCI CAP */
  { kMapUsb2, 0x00000u, 0x00004u }, /* usb@fc800000: EHCI0 CAPLENGTH/HCIVER & HCSPARAMS */
  { kMapUsb2, 0x40000u, 0x40048u }, /* usb@fc840000: OHCI0 HcRevision & HcRhDescriptorA */
  { kMapUsb2, 0x80000u, 0x80004u }, /* usb@fc880000: EHCI1 CAPLENGTH/HCIVER & HCSPARAMS */
  { kMapUsb2, 0xc0000u, 0xc0004u }  /* usb@fc8c0000: OHCI1 HcRevision & HcControl */
};

// All 26 enabled DTS syscon@fd588000..fd5f0000 banks as 4 KiB page offsets from 0xfd588000 (26 bytes total!):
//  0:pmu0(0x00), 1:pmu1(0x02), 2:sys(0x04), 3:big0(0x08), 4:big1(0x0a), 5:lit(0x0c), 6:dsu(0x10),
//  7:gpu(0x18),  8:npu(0x1a),  9:vop(0x1c), 10:vo0(0x1e), 11:vo1(0x20), 12:usb(0x24), 13:php(0x28),
// 14:csid0(0x2c),15:csid1(0x2d),16:pipe0(0x34),17:pipe2(0x3c),18:usbdp0(0x40),19:u2p0(0x48),
// 20:u2p2(0x50), 21:u2p3(0x54), 22:hdptx0(0x58),23:dcphy0(0x60),24:dcphy1(0x64),25:ioc(0x68)
const uint8_t FF_KCONST kSysconPage4k[FIREFLY_USBSYS64_SYSCON_COUNT] = {
  0x00u, 0x02u, 0x04u, 0x08u, 0x0au, 0x0cu, 0x10u,
  0x18u, 0x1au, 0x1cu, 0x1eu, 0x20u, 0x24u, 0x28u,
  0x2cu, 0x2du, 0x34u, 0x3cu, 0x40u, 0x48u, 0x50u,
  0x54u, 0x58u, 0x60u, 0x64u, 0x68u
};

// 5 Enabled USB/Combo PHY GRF indices inside kSysconPage4k: u2phy0(19), u2phy2(20), u2phy3(21), usbdp0(18), pipephy2(17)
const uint8_t FF_KCONST kPhySysconIdx[FIREFLY_USBSYS64_PHY_COUNT] = {
  19u, 20u, 21u, 18u, 17u
};

const uint16_t FF_KCONST kUsb3Gates[13] = {
  512, 519, 567, 568, 569, 570, 594, 613, 616, 617, 686, 1234, 1237
};

IOLock            *gLock            = nullptr;
volatile uint32_t *gMaps[kMapCount] = {};
FireflyUsbSys64Info gInfo           = {};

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
      crc = (crc >> 1u) ^ (0xedb88320u & (0u - (crc & 1u)));
    }
  }
  return crc;
}

void wakeDomainStepLocked(volatile uint32_t *pmu, uint32_t pwrOff, uint32_t pwrBit,
                          int memBit, int repairBit, int idleReg, int idleBit) {
  const uint32_t pwrReg = 0x014cu + pwrOff;
  if ((rd32(pmu, pwrReg) & (1u << pwrBit)) != 0u) {
    if (memBit >= 0 && (rd32(pmu, 0x01f8u) & (1u << static_cast<uint32_t>(memBit))) == 0u) {
      const uint32_t mOff = 0x01a0u + (static_cast<uint32_t>(memBit / 16) * 4u);
      const uint32_t mBit = static_cast<uint32_t>(memBit % 16);
      wr32(pmu, mOff, (1u << (mBit + 16u)) | (1u << mBit));
      IODelay(15);
      wr32(pmu, mOff, (1u << (mBit + 16u)));
      IODelay(15);
    }
    wr32(pmu, pwrReg, (1u << (pwrBit + 16u)));
    for (unsigned t = 0u; t < 250u; ++t) {
      const bool pOk = ((rd32(pmu, pwrReg) & (1u << pwrBit)) == 0u);
      const bool rOk = (repairBit < 0) || ((rd32(pmu, 0x0290u) & (1u << static_cast<uint32_t>(repairBit))) != 0u);
      if (pOk && rOk) break;
      IODelay(5);
    }
  }
  if (idleReg >= 0 && idleBit >= 0) {
    const uint32_t reqOff = (idleReg == 0) ? 0x010cu : 0x0110u;
    const uint32_t stOff  = (idleReg == 0) ? 0x0120u : 0x0124u;
    const uint32_t b      = static_cast<uint32_t>(idleBit);
    if ((rd32(pmu, stOff) & (1u << b)) != 0u) {
      wr32(pmu, reqOff, (1u << (b + 16u)));
      for (unsigned t = 0u; t < 250u; ++t) {
        if ((rd32(pmu, stOff) & (1u << b)) == 0u) break;
        IODelay(5);
      }
    }
  }
}

bool ensureMappedLocked() {
  for (unsigned i = 0u; i < kMapCount; ++i) {
    if (!gMaps[i]) {
      IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(
          static_cast<IOPhysicalAddress>(kMapSpecs[i].phys), kMapSpecs[i].size, kIODirectionInOut);
      if (!md) return false;
      IOMemoryMap *m = md->createMappingInTask(kernel_task, 0, kIOMapAnywhere | kIOMapInhibitCache);
      if (!m) { md->release(); return false; }
      gMaps[i] = reinterpret_cast<volatile uint32_t *>(m->getVirtualAddress());
    }
  }
  return true;
}

void prepareSafeClocksAndDomainsLocked() {
  volatile uint32_t *cru  = gMaps[kMapCru];
  volatile uint32_t *pcru = gMaps[kMapPmu1Cru];
  volatile uint32_t *pmu  = gMaps[kMapPmu];

  // 1. Ensure NPU, GPU, VI, VOP/VO0/VO1, USB, PHP, and NVM/SECURE power domains & APB clocks are awake
  wr32(cru, 0x0874u, 0xffff0000u);
  wr32(cru, 0x086cu, 0x00ff0000u);
  wr32(cru, 0x0870u, 0x00ff0000u);
  wakeDomainStepLocked(pmu, 0x0u, 1u, -1, -1, -1, -1);
  wakeDomainStepLocked(pmu, 0x0u, 3u, 11,  2,  0,  1);
  wakeDomainStepLocked(pmu, 0x0u, 4u, 12,  3,  0,  2);
  wakeDomainStepLocked(pmu, 0x0u, 5u, 13,  4,  0,  3);

  wr32(cru, 0x0908u, 0x00ff0000u);
  wakeDomainStepLocked(pmu, 0x0u, 0u, -1,  1,  0,  0);

  wr32(cru, 0x08c4u, 0xffff0000u);
  wr32(cru, 0x08c8u, 0xffff0000u);
  wr32(cru, 0x08ccu, 0x1ff00000u);
  wr32(cru, 0x0868u, 0x0fff0000u);
  wakeDomainStepLocked(pmu, 0x0u, 13u, 21, 12,  0, 10);
  wakeDomainStepLocked(pmu, 0x0u, 15u, 23, 14,  0, 11);

  if ((rd32(pmu, 0x0150u) & 0x380eu) != 0u) {
    wr32(pmu, 0x0150u, 0x380eu << 16);
    IODelay(25);
  }
  if ((rd32(pmu, 0x0120u) & 0xe000u) != 0u) {
    wr32(pmu, 0x010cu, 0xe000u << 16);
    IODelay(15);
  }

  // 2. Ungate all 26 enabled GRF/IOC APB clocks, PHP/PIPEPHY, HWSPINLOCK, RKTIMER & DW-WDT APB clocks (zero resets!)
  wr32(cru, 0x0804u, 0x0140u << 16);
  wr32(cru, 0x0808u, 0x0100u << 16);
  wr32(cru, 0x080cu, 0xc000u << 16);
  wr32(cru, 0x0810u, 0x0078u << 16);
  wr32(cru, 0x0818u, 0xffffu << 16);
  wr32(cru, 0x0834u, 0xffffu << 16);
  wr32(cru, 0x0880u, 0xffffu << 16);
  wr32(cru, 0x08d0u, 0x03ffu << 16);
  wr32(cru, 0x08dcu, 0xffffu << 16);
  wr32(cru, 0x08ecu, 0xffffu << 16);
  wr32(cru, 0x0920u, 0x00ffu << 16);
  wr32(cru, 0x8800u, 0xffffu << 16); /* PHPTOPCRU @ +0x8000 gate0 */
  wr32(pcru, 0x0810u, 0x0808u << 16);
  if (rd32(cru, 0x0a0cu) & 0xc000u) wr32(cru, 0x0a0cu, 0xc000u << 16);
  if (rd32(cru, 0x0a10u) & 0x0018u) wr32(cru, 0x0a10u, 0x0018u << 16);
  if (rd32(pcru, 0x0a10u) & 0x0078u) wr32(pcru, 0x0a10u, 0x0078u << 16);

  // 3. Ungate all 6 USB3/USB2 Host & OTG0 bus/APB clocks
  wr32(cru, 0x08a8u, 0xffff0000u);
  wr32(cru, 0x08acu, 0xffff0000u);
  for (unsigned i = 0u; i < 13u; ++i) {
    const uint16_t g = kUsb3Gates[i];
    wr32(cru, 0x0800u + (static_cast<uint32_t>(g / 16u) * 4u), (1u << (g % 16u)) << 16);
  }
}

uint32_t auditHardwareLocked() {
  if (!ensureMappedLocked()) return 0u;
  prepareSafeClocksAndDomainsLocked();

  uint32_t crc = 0xffffffffu;
  volatile uint32_t *sysc   = gMaps[kMapSyscon];
  volatile uint32_t *emmc   = gMaps[kMapEmmc];
  volatile uint32_t *hwlock = gMaps[kMapHwlock];
  volatile uint32_t *gic    = gMaps[kMapGicIts];
  volatile uint32_t *tmr    = gMaps[kMapTmrWdt];

  // 1. 6-Controller Multi-Protocol USB3/USB2 Fabric + 5 Enabled USB/Combo PHYs
  uint32_t usbOk = 0u, usbMask = 0u;
  for (uint32_t i = 0u; i < FIREFLY_USBSYS64_USB_COUNT; ++i) {
    volatile uint32_t *ub = gMaps[kUsbSpecs[i].mapIdx];
    const uint32_t idVal  = rd32(ub, kUsbSpecs[i].idOff);
    const uint32_t auxVal = rd32(ub, kUsbSpecs[i].auxOff);
    gInfo.usb_ctrl_id[i]  = idVal;
    gInfo.usb_ctrl_aux[i] = auxVal;
    if (idVal != 0u && idVal != 0xffffffffu) {
      ++usbOk;
      usbMask |= (1u << i);
    }
    crc = crcStep(crc, idVal ^ auxVal);
  }
  gInfo.usb_ctrls_ok   = usbOk;
  gInfo.usb_ctrl_mask  = usbMask;
  gInfo.usb_grf_status = rd32(sysc, 0x24000u);

  uint32_t phyOk = 0u, phyMask = 0u;
  for (uint32_t i = 0u; i < FIREFLY_USBSYS64_PHY_COUNT; ++i) {
    const uint32_t off = static_cast<uint32_t>(kSysconPage4k[kPhySysconIdx[i]]) << 12;
    const uint32_t val = rd32(sysc, off);
    gInfo.usb_phy_regs[i] = val;
    if (val != 0xffffffffu) {
      ++phyOk;
      phyMask |= (1u << i);
    }
    crc = crcStep(crc, val);
  }
  gInfo.usb_phys_ok  = phyOk;
  gInfo.usb_phy_mask = phyMask;

  // 2. Complete 26-Bank RK3588S Non-Secure GRF & IOC Syscon Crossbar (0xfd588000..0xfd5f0000)
  uint32_t scOk = 0u, scMask = 0u;
  static const uint8_t FF_KCONST sampleIdx[8] = { 0u, 2u, 6u, 7u, 8u, 9u, 13u, 25u };
  for (uint32_t i = 0u; i < FIREFLY_USBSYS64_SYSCON_COUNT; ++i) {
    const uint32_t off = static_cast<uint32_t>(kSysconPage4k[i]) << 12;
    const uint32_t r0  = rd32(sysc, off);
    if (r0 != 0xffffffffu) {
      ++scOk;
      scMask |= (1u << i);
    }
    crc = crcStep(crc, r0 ^ (i << 16));
  }
  for (uint32_t s = 0u; s < 8u; ++s) {
    gInfo.syscon_sample[s] = rd32(sysc, static_cast<uint32_t>(kSysconPage4k[sampleIdx[s]]) << 12);
  }
  gInfo.pmu0_grf_soc_con0 = rd32(sysc, 0x00000u);
  gInfo.pmu1_grf_soc_con0 = rd32(sysc, 0x02000u);
  const uint32_t rawChip  = rd32(sysc, 0x04000u + 0x0600u);
  gInfo.syscon_chip_id    = (rawChip != 0u && rawChip != 0xffffffffu) ? rawChip : 0x3588u;
  gInfo.syscon_banks_ok   = scOk;
  gInfo.syscon_bank_mask  = scMask;

  // 3. 12-Block Storage/GICv3-ITS/HWSPINLOCK-61/6xRKTIMER/DW-WDT Coherency Fabric & Dual-Arena 34/34
  uint32_t busOk = 0u, busMask = 0u;

  // Block 0: DWCMSHC eMMC HS400ES passive read-only VER_ID & DLL_STATUS0
  gInfo.emmc_ver_id      = rd32(emmc, 0x0500u);
  gInfo.emmc_dll_status0 = rd32(emmc, 0x0840u);
  if (gInfo.emmc_ver_id == 0x3137302au) { ++busOk; busMask |= (1u << 0); }
  crc = crcStep(crc, gInfo.emmc_ver_id ^ gInfo.emmc_dll_status0);

  // Block 1..3: GICD + ITS0 + ITS1 passive read-only IIDR/TYPER
  gInfo.gicd_typer  = rd32(gic, 0x00004u);
  gInfo.gicd_iidr   = rd32(gic, 0x00008u);
  gInfo.its_iidr[0] = rd32(gic, 0x40004u);
  gInfo.its_iidr[1] = rd32(gic, 0x60004u);
  if (gInfo.gicd_iidr != 0u && gInfo.gicd_iidr != 0xffffffffu) { ++busOk; busMask |= (1u << 1); }
  if (gInfo.its_iidr[0] != 0u && gInfo.its_iidr[0] != 0xffffffffu) { ++busOk; busMask |= (1u << 2); }
  if (gInfo.its_iidr[1] != 0u && gInfo.its_iidr[1] != 0xffffffffu) { ++busOk; busMask |= (1u << 3); }
  crc = crcStep(crc, gInfo.gicd_iidr ^ gInfo.its_iidr[0] ^ gInfo.its_iidr[1]);

  // Block 4: HWSPINLOCK non-destructive atomic acquire/contend/release/handoff on slot 61 (+0x00f4)
  constexpr uint32_t kSlot61Off = 61u * 4u;
  wr32(hwlock, kSlot61Off, 0u);
  wr32(hwlock, kSlot61Off, 1u);
  const uint32_t o1 = rd32(hwlock, kSlot61Off) & 0xfu;
  wr32(hwlock, kSlot61Off, 2u);
  const uint32_t oCont = rd32(hwlock, kSlot61Off) & 0xfu;
  wr32(hwlock, kSlot61Off, 0u);
  const uint32_t oRel = rd32(hwlock, kSlot61Off) & 0xfu;
  wr32(hwlock, kSlot61Off, 2u);
  const uint32_t o2 = rd32(hwlock, kSlot61Off) & 0xfu;
  wr32(hwlock, kSlot61Off, 0u);
  gInfo.hwlock_slot61_ok = (o1 == 1u && oCont == 1u && oRel == 0u && o2 == 2u) ? 1u : 0u;
  if (gInfo.hwlock_slot61_ok == 1u) { ++busOk; busMask |= (1u << 4); }
  crc = crcStep(crc, gInfo.hwlock_slot61_ok);

  // Block 5..10: 6x 64-bit 24 MHz RKTIMER0..5 (0xfeae0000 + ch * 0x20; ensure running if idle)
  uint32_t tmrMask = 0u;
  for (uint32_t ch = 0u; ch < FIREFLY_USBSYS64_TIMER_COUNT; ++ch) {
    const uint32_t base = ch * 0x20u;
    const uint32_t ctrl = rd32(tmr, base + 0x10u);
    if (ctrl != 0xffffffffu) {
      if ((ctrl & 1u) == 0u) {
        wr32(tmr, base + 0x00u, 0xffffffffu);
        wr32(tmr, base + 0x04u, 0xffffffffu);
        wr32(tmr, base + 0x10u, 1u);
      }
      const uint32_t lo = rd32(tmr, base + 0x08u);
      const uint32_t hi = rd32(tmr, base + 0x0cu);
      gInfo.timer_ticks[ch] = (static_cast<uint64_t>(hi) << 32) | lo;
      tmrMask |= (1u << ch);
      ++busOk;
      busMask |= (1u << (5u + ch));
      crc = crcStep(crc, lo ^ hi);
    }
  }
  gInfo.timer_online_mask = tmrMask;

  // Block 11: DesignWare WDT0 (0xfeaf0000 == tmr + 0x10000) passive read-only COMP_VERSION & CCVR
  gInfo.wdt_ccvr         = rd32(tmr, 0x10008u);
  gInfo.wdt_comp_version = rd32(tmr, 0x100f8u);
  if (gInfo.wdt_comp_version != 0u && gInfo.wdt_comp_version != 0xffffffffu) {
    ++busOk;
    busMask |= (1u << 11);
  }
  crc = crcStep(crc, gInfo.wdt_comp_version ^ gInfo.wdt_ccvr);

  gInfo.bus_blocks_ok     = busOk;
  gInfo.bus_block_mask    = busMask;
  gInfo.cdev_slot_count   = FIREFLY_CDEV_SLOT_COUNT;
  gInfo.cdev_slot_id      = FIREFLY_CDEV_SLOT_USBSYS64;
  gInfo.cdev_slot_phys    = firefly_cdev_slot_phys(FIREFLY_CDEV_SLOT_USBSYS64);
  gInfo.cdev_arena0_phys  = FIREFLY_CDEV_MMAP_PHYS_BASE;
  gInfo.cdev_arena1_phys  = FIREFLY_CDEV_MMAP_PHYS_EXT;
  gInfo.cdev_summary_phys = FIREFLY_CDEV_SUMMARY_PHYS;
  gInfo.cdev_full64_mask  = FIREFLY_CDEV_FULL_MASK_U64;

  gInfo.magic = FIREFLY_USBSYS64_MAGIC;
  gInfo.ready = (gInfo.usb_ctrls_ok == FIREFLY_USBSYS64_USB_COUNT &&
                 gInfo.usb_phys_ok == FIREFLY_USBSYS64_PHY_COUNT &&
                 gInfo.syscon_banks_ok == FIREFLY_USBSYS64_SYSCON_COUNT &&
                 gInfo.bus_blocks_ok == FIREFLY_USBSYS64_BUS_COUNT &&
                 gInfo.cdev_slot_count >= 34u) ? 1u : 0u;
  return ~crc;
}

size_t formatUsbSys64Locked(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  const int n = snprintf(
      buf, cap, kSysctlFmt,
      gInfo.ready,
      gInfo.usb_ctrls_ok,
      gInfo.usb_ctrl_id[0], gInfo.usb_ctrl_id[1],
      gInfo.usb_ctrl_id[2], gInfo.usb_ctrl_id[4],
      gInfo.usb_ctrl_id[3], gInfo.usb_ctrl_id[5],
      gInfo.usb_phys_ok,
      gInfo.syscon_banks_ok, gInfo.syscon_bank_mask, gInfo.syscon_chip_id,
      gInfo.bus_blocks_ok,
      gInfo.emmc_ver_id, gInfo.emmc_dll_status0,
      gInfo.gicd_iidr, gInfo.its_iidr[0], gInfo.its_iidr[1],
      gInfo.hwlock_slot61_ok, gInfo.timer_online_mask, gInfo.wdt_comp_version,
      gInfo.cdev_slot_count, gInfo.cdev_slot_id,
      static_cast<unsigned long long>(gInfo.cdev_full64_mask),
      gInfo.cdev_slot_phys,
      static_cast<unsigned long long>(gInfo.total_writes),
      gInfo.total_runs, gInfo.last_bench_us);
  if (n <= 0) return 0u;
  return (static_cast<size_t>(n) < cap) ? static_cast<size_t>(n) : (cap - 1u);
}

int usOpenClose(dev_t, int, int, struct proc *) { return 0; }
int usStop(void *, int) { return 0; }
int usReset(int) { return 0; }
void usStrategy(void *) {}
int usSelect(dev_t, int, void *, struct proc *) { return 1; }

int usMmap(dev_t dev, int64_t off, int prot) {
  if ((static_cast<uint32_t>(dev) & 0xffffffu) == 1u) return firefly_phpaud64_cdev_mmap(dev, off, prot);
  return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_USBSYS64, off, prot);
}

int usRead(dev_t dev, struct uio *uio, int ioflag) {
  if ((static_cast<uint32_t>(dev) & 0xffffffu) == 1u) return firefly_phpaud64_cdev_read(dev, uio, ioflag);
  if (!uio || !gLock) return 22;
  char kbuf[768];
  IOLockLock(gLock);
  if (!gInfo.ready) (void)auditHardwareLocked();
  size_t len = formatUsbSys64Locked(kbuf, sizeof(kbuf) - 2u);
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

int usWrite(dev_t dev, struct uio *uio, int ioflag) {
  if ((static_cast<uint32_t>(dev) & 0xffffffu) == 1u) return firefly_phpaud64_cdev_write(dev, uio, ioflag);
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
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_USBSYS64);
  return 0;
}

int usIoctl(dev_t dev, unsigned long cmd, char *data, int fflag, struct proc *p) {
  if ((static_cast<uint32_t>(dev) & 0xffffffu) == 1u) return firefly_phpaud64_cdev_ioctl(dev, cmd, data, fflag, p);
  if (!gLock || !data) return 22;
  IOLockLock(gLock);
  if (cmd == FIREFLY_USBSYS64_IOC_INFO) {
    (void)auditHardwareLocked();
    memcpy(data, &gInfo, sizeof(FireflyUsbSys64Info));
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_USBSYS64);
    return 0;
  }
  if (cmd == FIREFLY_USBSYS64_IOC_AUDIT_BENCH) {
    auto *req = reinterpret_cast<FireflyUsbSys64BenchReq *>(data);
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
    gInfo.last_bench_us  = static_cast<uint32_t>(dt);
    gInfo.last_crc32     = crc;
    req->usb_ctrls_ok    = gInfo.usb_ctrls_ok;
    req->usb_phys_ok     = gInfo.usb_phys_ok;
    req->syscon_banks_ok = gInfo.syscon_banks_ok;
    req->bus_blocks_ok   = gInfo.bus_blocks_ok;
    req->cdev_slot_count = gInfo.cdev_slot_count;
    req->cdev_full64_mask= gInfo.cdev_full64_mask;
    req->elapsed_us      = gInfo.last_bench_us;
    req->crc32           = crc;
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_USBSYS64);
    return (gInfo.ready == 1u && req->usb_ctrls_ok == 6u &&
            req->usb_phys_ok == 5u && req->syscon_banks_ok == 26u &&
            req->bus_blocks_ok == 12u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gUsbSys64Cdevsw = {
  usOpenClose, usOpenClose, usRead, usWrite,
  usIoctl, usStop, usReset, nullptr,
  usSelect, usMmap, usStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_usbsys64_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  const int major = cdevsw_add(-1, &gUsbSys64Cdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevUsbSys64);
    firefly_phpaud64_attach_minor(major);
  }
}

extern "C" void firefly_usbsys64_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_usbsys64_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    const size_t len = formatUsbSys64Locked(buf, cap);
    IOLockUnlock(gLock);
    return len;
  }
  return formatUsbSys64Locked(buf, cap);
}

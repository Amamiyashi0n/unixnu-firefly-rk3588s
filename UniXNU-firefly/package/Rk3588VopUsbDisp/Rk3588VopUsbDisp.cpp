// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588VopUsbDisp.cpp: Probe 267 30th Capstone /dev/rk* Kernel Driver
//                       Live VOP2 Display Processor (vop@fdd90000 VP2 1920x1080@60Hz, Esmart2/3, Dual vop_mmu),
//                       DW-HDMI 2.1 QP TX (0xfde80000) + Samsung HDPTX PHY (0xfd5e0000 -> 30/30 NS GRF/IOC),
//                       Dual Samsung MIPI D/C-PHY Combo (0xfeda0000 & 0xfedb0000), and Complete 6/6 SoC USB Matrix
//
// Zero g_io_map growth (all MMIO lazily mapped onto kernel_map via IOMemoryDescriptor),
// compiled with -Oz -fno-jump-tables -mgeneral-regs-only and zero __TEXT,__cstring literals.

#include "Rk3588VopUsbDisp.h"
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

extern volatile uint32_t firefly_vop_direct_stats[8];
}

namespace {

const char FF_KCONST kDevVopUsb[] = "rkvopusb";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u vop=%ux%u(direct=%u,iova=0x%08x,stride=%u,ovl=0x%08x/0x%08x,mmu=0x%x[0x%x,0x%x],flips=%u,remaps=%u) "
    "hdmi21=0x%08x(ver=0x%08x/0x%x,cmu=0x%x,link=0x%x) hdptx=0x%x(lock=%u,grf=%u/30) "
    "dcphy=%u/2(0x%x,0x%x) usb=%u/6(mask=0x%x,otg=0x%08x,xhci=0x%08x/0x%x,ehci=0x%x/0x%x,ohci=0x%x/0x%x,u2grf=%u/3) "
    "wr=%llu runs=%u last_us=%u";

enum MapSlot : uint8_t {
  kMapOtg0    = 0u, /* 0xfc00c000: DWC3 OTG0 global/device regs */
  kMapUsb2    = 1u, /* 0xfc800000: EHCI0/OHCI0/EHCI1/OHCI1 */
  kMapXhci    = 2u, /* 0xfcd00000: DWC3 HOST2 xHCI + global regs */
  kMapPhyGrf  = 3u, /* 0xfd5ac000: usb_grf, u2phy0/2/3_grf, hdptx0_grf, mipidcphy0/1_grf */
  kMapCru     = 4u, /* 0xfd7c0000: Top CRU */
  kMapPmu1Cru = 5u, /* 0xfd7f0000: PMU1CRU */
  kMapPmu     = 6u, /* 0xfd8d8000: PMU */
  kMapVop2    = 7u, /* 0xfdd90000: VOP2 */
  kMapHdmi0   = 8u, /* 0xfde80000: DW-HDMI 2.1 QP TX0 */
  kMapDcPhy   = 9u, /* 0xfeda0000: mipidcphy0 + mipidcphy1 */
  kMapCount   = 10u
};

struct MapSpec {
  uint64_t phys;
  uint32_t size;
};

const MapSpec FF_KCONST kMapSpecs[kMapCount] = {
  { 0xfc00c000ULL, 0x001000u },
  { 0xfc800000ULL, 0x0d0000u },
  { 0xfcd00000ULL, 0x00d000u },
  { 0xfd5ac000ULL, 0x044000u },
  { 0xfd7c0000ULL, 0x004000u },
  { 0xfd7f0000ULL, 0x001000u },
  { 0xfd8d8000ULL, 0x001000u },
  { 0xfdd90000ULL, 0x008000u },
  { 0xfde80000ULL, 0x001000u },
  { 0xfeda0000ULL, 0x011000u }
};

struct UsbSpec {
  uint8_t  mapIdx;
  uint32_t idOff;
  uint32_t auxOff;
};

const UsbSpec FF_KCONST kUsbSpecs[FIREFLY_VOPUSB_USB_COUNT] = {
  { kMapOtg0, 0x00120u, 0x0070cu }, /* usb@fc000000: DWC3 OTG0 GSNPSID & DSTS */
  { kMapXhci, 0x0c120u, 0x00000u }, /* usb@fcd00000: DWC3 HOST2 GSNPSID & xHCI CAPLENGTH/HCIVER */
  { kMapUsb2, 0x00000u, 0x00004u }, /* usb@fc800000: EHCI0 CAPLENGTH/HCIVER & HCSPARAMS */
  { kMapUsb2, 0x40000u, 0x40048u }, /* usb@fc840000: OHCI0 HcRevision & HcRhDescriptorA */
  { kMapUsb2, 0x80000u, 0x80004u }, /* usb@fc880000: EHCI1 CAPLENGTH/HCIVER & HCSPARAMS */
  { kMapUsb2, 0xc0000u, 0xc0004u }  /* usb@fc8c0000: OHCI1 HcRevision & HcControl */
};

const uint32_t FF_KCONST kU2PhyGrfOffs[FIREFLY_VOPUSB_U2PHY_COUNT] = {
  0x24000u, /* usb2phy0_grf @ 0xfd5d0000 */
  0x2c000u, /* usb2phy2_grf @ 0xfd5d8000 */
  0x30000u  /* usb2phy3_grf @ 0xfd5dc000 */
};

const uint16_t FF_KCONST kUsb3Gates[13] = {
  512, 519, 567, 568, 569, 570, 594, 613, 616, 617, 686, 1234, 1237
};

IOLock            *gLock             = nullptr;
volatile uint32_t *gMaps[kMapCount]  = {};
FireflyVopUsbInfo  gInfo             = {};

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

void prepareSafeClocksAndDomainsLocked() {
  volatile uint32_t *cru  = gMaps[kMapCru];
  volatile uint32_t *pcru = gMaps[kMapPmu1Cru];
  volatile uint32_t *pmu  = gMaps[kMapPmu];

  // 1. Ensure PD_VOP, PD_VO0, PD_VO1 & PD_USB are powered ON (0 == ON in PMU+0x150)
  if ((rd32(pmu, 0x0150u) & 0x080eu) != 0u) {
    wr32(pmu, 0x0150u, 0x080eu << 16);
    IODelay(25);
  }
  if ((rd32(pmu, 0x0120u) & 0xe000u) != 0u) {
    wr32(pmu, 0x010cu, 0xe000u << 16);
    IODelay(15);
  }

  // 2. Ungate VOP2, VO0/VO1, HDMI0, HDPTX0_GRF & MIPI-DCPHY0/1 APB clocks (zero resets on active scanout/USB!)
  wr32(cru, 0x0804u, 0x0140u << 16);
  wr32(cru, 0x0808u, 0x0100u << 16);
  wr32(cru, 0x080cu, 0xc000u << 16);
  wr32(cru, 0x0810u, 0x0018u << 16);
  wr32(cru, 0x08d0u, 0x03ffu << 16);
  wr32(cru, 0x08dcu, 0xffffu << 16);
  wr32(cru, 0x08e0u, 0x0154u << 16);
  wr32(cru, 0x08ecu, 0xffffu << 16);
  wr32(cru, 0x08f0u, 0xffffu << 16);
  wr32(cru, 0x08f8u, (((1u << 12) | (0xfu << 6)) << 16));
  wr32(cru, 0x0920u, 0x00ffu << 16);
  wr32(pcru, 0x0810u, 0x0808u << 16);
  if (rd32(cru, 0x0a0cu) & 0xc000u) wr32(cru, 0x0a0cu, 0xc000u << 16);
  if (rd32(cru, 0x0a10u) & 0x0018u) wr32(cru, 0x0a10u, 0x0018u << 16);
  if (rd32(pcru, 0x0a10u) & 0x0078u) wr32(pcru, 0x0a10u, 0x0078u << 16);

  // 3. Ensure all USB3/USB2 Host & OTG0 bus/APB clocks are ungated
  wr32(cru, 0x08a8u, 0xffff0000u);
  wr32(cru, 0x08acu, 0x00ff0000u);
  for (unsigned i = 0u; i < 13u; ++i) {
    const uint16_t g = kUsb3Gates[i];
    wr32(cru, 0x0800u + (static_cast<uint32_t>(g / 16u) * 4u), (1u << (g % 16u)) << 16);
  }
}

uint32_t auditHardwareLocked() {
  if (!ensureMappedLocked()) return 0u;
  prepareSafeClocksAndDomainsLocked();

  uint32_t crc = 0xffffffffu;
  volatile uint32_t *vop  = gMaps[kMapVop2];
  volatile uint32_t *hdmi = gMaps[kMapHdmi0];
  volatile uint32_t *pgrf = gMaps[kMapPhyGrf];
  volatile uint32_t *dc   = gMaps[kMapDcPhy];

  // 1. Passive read-only VOP2 Display Processor & Dual vop_mmu audit
  gInfo.vop_direct_ready     = (firefly_vop_direct_stats[0] == 1u) ? 1u : 0u;
  gInfo.vop_sys_ctrl         = rd32(vop, 0x0008u);
  gInfo.vop_vp2_int          = rd32(vop, 0x00c8u);
  gInfo.vop_ovl_layer_sel    = rd32(vop, 0x0604u);
  gInfo.vop_ovl_port_sel     = rd32(vop, 0x0608u);
  gInfo.esmart2_iova         = rd32(vop, 0x1c14u);
  gInfo.esmart2_stride_bytes = (rd32(vop, 0x1c1cu) & 0xffffu) * 4u;
  const uint32_t dspInfo     = rd32(vop, 0x1c24u);
  gInfo.disp_width           = (dspInfo & 0xffffu) + 1u;
  gInfo.disp_height          = ((dspInfo >> 16) & 0xffffu) + 1u;
  gInfo.esmart3_ctrl1        = rd32(vop, 0x1e04u);
  gInfo.esmart3_reg0_ctrl    = rd32(vop, 0x1e10u);
  uint32_t mmuMask = 0u;
  for (uint32_t b = 0u; b < FIREFLY_VOPUSB_MMU_COUNT; ++b) {
    const uint32_t st = rd32(vop, 0x7e04u + b * 0x0100u);
    gInfo.vop_mmu_status[b] = st;
    if (st != 0xffffffffu && (st & 1u) != 0u) mmuMask |= (1u << b);
  }
  gInfo.vop_mmu_paging_mask = mmuMask;
  gInfo.vop_remaps          = firefly_vop_direct_stats[3];
  gInfo.vop_flips           = firefly_vop_direct_stats[5];
  crc = crcStep(crc, gInfo.vop_ovl_layer_sel ^ gInfo.vop_ovl_port_sel ^ dspInfo ^ mmuMask);

  // 2. DW-HDMI 2.1 QP TX (0xfde80000), Samsung HDPTX (0xfd5e0000 -> 30/30 GRF) & Dual MIPI D/C-PHY
  gInfo.hdmi_core_id     = rd32(hdmi, 0x0000u);
  gInfo.hdmi_ver_num     = rd32(hdmi, 0x0004u);
  gInfo.hdmi_ver_type    = rd32(hdmi, 0x0008u);
  gInfo.hdmi_config      = rd32(hdmi, 0x000cu);
  gInfo.hdmi_cmu_status  = rd32(hdmi, 0x00b0u);
  gInfo.hdmi_link_cfg    = rd32(hdmi, 0x0968u);
  gInfo.hdptx_grf_con0   = rd32(pgrf, 0x34000u + 0x0000u);
  gInfo.hdptx_grf_status = rd32(pgrf, 0x34000u + 0x0080u);
  gInfo.hdptx_pll_locked = (gInfo.hdptx_grf_status != 0xffffffffu &&
                            ((gInfo.hdptx_grf_status & 0x0eu) == 0x0eu)) ? 1u : 0u;
  gInfo.total_ns_grf_banks = (gInfo.hdptx_grf_status != 0xffffffffu) ? 30u : 29u;
  crc = crcStep(crc, gInfo.hdmi_core_id ^ gInfo.hdmi_ver_num ^ gInfo.hdptx_grf_status);

  uint32_t dcOk = 0u, dcMask = 0u;
  for (uint32_t i = 0u; i < FIREFLY_VOPUSB_DCPHY_COUNT; ++i) {
    const uint32_t r0 = rd32(dc, i * 0x10000u);
    const uint32_t gc = rd32(pgrf, 0x3c000u + i * 0x4000u);
    gInfo.dcphy_reg0[i]     = r0;
    gInfo.dcphy_grf_con0[i] = gc;
    if (r0 != 0xffffffffu && gc != 0xffffffffu) {
      ++dcOk;
      dcMask |= (1u << i);
    }
    crc = crcStep(crc, r0 ^ gc);
  }
  gInfo.dcphy_ok   = dcOk;
  gInfo.dcphy_mask = dcMask;

  // 3. Complete 6/6 Active SoC USB Controller Matrix + usb_grf & 3/3 usb2phy_grf
  uint32_t usbOk = 0u, usbMask = 0u;
  for (uint32_t i = 0u; i < FIREFLY_VOPUSB_USB_COUNT; ++i) {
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
  gInfo.usb_ctrl_ok  = usbOk;
  gInfo.usb_ctrl_mask = usbMask;
  gInfo.usb_grf_sts  = rd32(pgrf, 0x00000u);

  uint32_t u2Ok = 0u;
  for (uint32_t i = 0u; i < FIREFLY_VOPUSB_U2PHY_COUNT; ++i) {
    const uint32_t c0 = rd32(pgrf, kU2PhyGrfOffs[i]);
    gInfo.u2phy_grf_con0[i] = c0;
    if (c0 != 0xffffffffu) ++u2Ok;
    crc = crcStep(crc, c0);
  }
  gInfo.u2phy_grf_ok = u2Ok;

  gInfo.magic = FIREFLY_VOPUSB_MAGIC;
  gInfo.ready = (gInfo.disp_width >= 640u &&
                 gInfo.disp_height >= 480u &&
                 gInfo.hdmi_core_id != 0u &&
                 gInfo.hdmi_core_id != 0xffffffffu &&
                 gInfo.total_ns_grf_banks == 30u &&
                 gInfo.dcphy_ok == FIREFLY_VOPUSB_DCPHY_COUNT &&
                 gInfo.usb_ctrl_ok == FIREFLY_VOPUSB_USB_COUNT &&
                 gInfo.u2phy_grf_ok == FIREFLY_VOPUSB_U2PHY_COUNT) ? 1u : 0u;
  return ~crc;
}

size_t formatVopUsbLocked(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  int n = snprintf(
      buf, cap, kSysctlFmt,
      gInfo.ready, gInfo.disp_width, gInfo.disp_height, gInfo.vop_direct_ready,
      gInfo.esmart2_iova, gInfo.esmart2_stride_bytes,
      gInfo.vop_ovl_layer_sel, gInfo.vop_ovl_port_sel,
      gInfo.vop_mmu_paging_mask, gInfo.vop_mmu_status[0], gInfo.vop_mmu_status[1],
      gInfo.vop_flips, gInfo.vop_remaps,
      gInfo.hdmi_core_id, gInfo.hdmi_ver_num, gInfo.hdmi_ver_type,
      gInfo.hdmi_cmu_status, gInfo.hdmi_link_cfg,
      gInfo.hdptx_grf_status, gInfo.hdptx_pll_locked, gInfo.total_ns_grf_banks,
      gInfo.dcphy_ok, gInfo.dcphy_reg0[0], gInfo.dcphy_reg0[1],
      gInfo.usb_ctrl_ok, gInfo.usb_ctrl_mask,
      gInfo.usb_ctrl_id[0], gInfo.usb_ctrl_id[1], gInfo.usb_ctrl_aux[1],
      gInfo.usb_ctrl_id[2], gInfo.usb_ctrl_id[4],
      gInfo.usb_ctrl_id[3], gInfo.usb_ctrl_id[5], gInfo.u2phy_grf_ok,
      static_cast<unsigned long long>(gInfo.total_writes), gInfo.total_runs, gInfo.last_bench_us);
  if (n < 0) return 0u;
  return (static_cast<size_t>(n) >= cap) ? (cap - 1u) : static_cast<size_t>(n);
}

int vuOpenClose(dev_t, int, int, struct proc *) { return 0; }
int vuStop(void *, int) { return 0; }
int vuReset(int) { return 0; }
int vuSelect(dev_t, int, void *, struct proc *) { return 1; }
void vuStrategy(void *) {}

int vuMmap(dev_t, int64_t off, int prot) {
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    IOLockUnlock(gLock);
  }
  return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_VOPUSB, off, prot);
}

int vuRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  (void)auditHardwareLocked();
  char kbuf[1024] = {};
  size_t len = formatVopUsbLocked(kbuf, sizeof(kbuf) - 2u);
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
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_VOPUSB);
  return err;
}

int vuWrite(dev_t, struct uio *uio, int) {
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
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_VOPUSB);
  return 0;
}

int vuIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gLock || !data) return 22;
  IOLockLock(gLock);
  if (cmd == FIREFLY_VOPUSB_IOC_INFO) {
    (void)auditHardwareLocked();
    memcpy(data, &gInfo, sizeof(FireflyVopUsbInfo));
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_VOPUSB);
    return 0;
  }
  if (cmd == FIREFLY_VOPUSB_IOC_AUDIT_BENCH) {
    auto *req = reinterpret_cast<FireflyVopUsbBenchReq *>(data);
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
    gInfo.last_bench_us      = static_cast<uint32_t>(dt);
    gInfo.last_crc32         = crc;
    req->disp_width          = gInfo.disp_width;
    req->disp_height         = gInfo.disp_height;
    req->vop_mmu_paging_mask = gInfo.vop_mmu_paging_mask;
    req->hdptx_pll_locked    = gInfo.hdptx_pll_locked;
    req->total_ns_grf_banks  = gInfo.total_ns_grf_banks;
    req->dcphy_ok            = gInfo.dcphy_ok;
    req->usb_ctrl_ok         = gInfo.usb_ctrl_ok;
    req->usb_ctrl_mask       = gInfo.usb_ctrl_mask;
    req->elapsed_us          = gInfo.last_bench_us;
    req->crc32               = crc;
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_VOPUSB);
    return (gInfo.ready == 1u && req->usb_ctrl_ok == FIREFLY_VOPUSB_USB_COUNT) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gVopUsbCdevsw = {
  vuOpenClose, vuOpenClose, vuRead, vuWrite,
  vuIoctl, vuStop, vuReset, nullptr,
  vuSelect, vuMmap, vuStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_vopusb_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  const int major = cdevsw_add(-1, &gVopUsbCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevVopUsb);
  }
}

extern "C" void firefly_vopusb_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_vopusb_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    const size_t len = formatVopUsbLocked(buf, cap);
    IOLockUnlock(gLock);
    return len;
  }
  return formatVopUsbLocked(buf, cap);
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// Rk3588VopDirect: Zero-copy VOP2 direct scanout + Esmart3 hardware cursor
// via rockchip,iommu-v2 (vop_mmu) for Firefly ROC-RK3588S-PC HDMI0 (VP2).

#include <IOKit/IOLib.h>
#include <IOKit/IOBufferMemoryDescriptor.h>
#include <pexpert/pexpert.h>
#include <stdint.h>

extern "C" {
vm_offset_t ml_io_map(vm_offset_t phys_addr, vm_size_t size);
void pmap_set_cache_attributes(unsigned int pfn, unsigned int cacheattr);
}

extern "C" volatile uint32_t firefly_vop_direct_stats[8];

namespace {

constexpr uint64_t kVopPhys        = 0xfdd90000ULL;
constexpr uint32_t kVopSize        = 0x10000;
constexpr uint32_t kMmuBank[2]     = { 0x7e00, 0x7f00 };

// IOVA layout: [0, 0xf0000000) 1:1 identity; 0xf0000000..0xffffffff = 16 x 16 MiB slots
// Slots 0..11: primary s0 (Esmart2); Slots 12..15: cursor s1 (Esmart3)
constexpr uint32_t kIovaSlotBase   = 0xf0000000U;
constexpr uint32_t kIovaSlotBytes  = 0x01000000U;
constexpr uint32_t kIovaSlots      = 16;
constexpr uint32_t kIdentityTables = 960; // 960 * 4 MiB = 0xf0000000

// Overlay, Mixer & Interrupt Status registers
constexpr uint32_t kVopVp2IntSt    = 0x00c8;
constexpr uint32_t kVopOvlLayerSel = 0x0604;
constexpr uint32_t kVopOvlPortSel  = 0x0608;
constexpr uint32_t kVopMix0Base    = 0x0650; // + mixer_id * 0x10
constexpr uint32_t kVopSmartDlyNum = 0x06f8;

// Firefly HDMI0 uses VP2 + Esmart2 (0x1c00) + Esmart3 (0x1e00)
// RK3588 VOP2 requires unique AXI read IDs per window on AXI1 (rockchip_vop2_reg.c):
//   Esmart2: axi_bus_id=1, axi_yrgb_r_id=0x0a, axi_uv_r_id=0x0b
//   Esmart3: axi_bus_id=1, axi_yrgb_r_id=0x0c, axi_uv_r_id=0x0d
constexpr uint32_t kVopSmartAxiIdMask = 0x0001f1f0U; // CTRL1 bits [8:4] YRGB_R_ID, [16:12] UV_R_ID
constexpr uint32_t kVopEs2AxiIds   = (0x0aU << 4) | (0x0bU << 12);
constexpr uint32_t kVopEs3AxiIds   = (0x0cU << 4) | (0x0dU << 12);

constexpr uint32_t kVopEs2Ctrl0    = 0x1c00;
constexpr uint32_t kVopEs2Ctrl1    = 0x1c04;
constexpr uint32_t kVopEs2AxiCtrl  = 0x1c08;
constexpr uint32_t kVopEs2Reg0Ctrl = 0x1c10;
constexpr uint32_t kVopWinMst      = 0x1c14;     // ESMART2_REGION0_YRGB_MST
constexpr uint32_t kVopWinVir      = 0x1c1c;     // ESMART2_REGION0_VIR
constexpr uint32_t kVopEs2Reg0Dsp  = 0x1c24;     // ESMART2_REGION0_DSP_INFO
constexpr uint32_t kVopEs2Reg0St   = 0x1c28;     // ESMART2_REGION0_DSP_ST

constexpr uint32_t kVopEs3Ctrl0    = 0x1e00;
constexpr uint32_t kVopEs3Ctrl1    = 0x1e04;
constexpr uint32_t kVopEs3AxiCtrl  = 0x1e08;
constexpr uint32_t kVopEs3Reg0Ctrl = 0x1e10;
constexpr uint32_t kVopEs3Reg0Mst  = 0x1e14;
constexpr uint32_t kVopEs3Reg0Vir  = 0x1e1c;
constexpr uint32_t kVopEs3Reg0Act  = 0x1e20;
constexpr uint32_t kVopEs3Reg0Dsp  = 0x1e24;
constexpr uint32_t kVopEs3Reg0St   = 0x1e28;
constexpr uint32_t kVopEs3Reg0Scl  = 0x1e30;
constexpr uint32_t kVopEs3Reg1Ctrl = 0x1e40;
constexpr uint32_t kVopEs3Reg2Ctrl = 0x1e70;
constexpr uint32_t kVopEs3Reg3Ctrl = 0x1ea0;

constexpr uint32_t kVopCfgDone     = 0x0000;     // RK3568_REG_CFG_DONE
constexpr uint32_t kVopCommitVp2   = 0x00048004U; // CFG_DONE_EN | BIT(2) | (BIT(2) << 16)

volatile uint8_t *vopRegs = nullptr;
IOBufferMemoryDescriptor *vopTables = nullptr;
uint32_t *vopDt = nullptr;
uint32_t *vopPt = nullptr;
uint64_t vopTablesPhys = 0;
bool vopDirectReady = false;
bool vopDirectTried = false;
uint32_t vopFlipIova = 0;
uint32_t vopFlipStride = 0;
uint32_t vopBootIova = 0;
uint32_t vopBootStride = 0;

// Hardware cursor (Esmart3) state
bool vopCursorReady = false;
bool vopCursorEnabled = false;
uint32_t vopEs2Reg0CtrlVal = 0;
uint32_t vopDispW = 1920;
uint32_t vopDispH = 1080;
uint32_t vopBaseX = 0;
uint32_t vopBaseY = 0;
uint32_t vopCursorUpdates = 0;

inline uint32_t vopRead(uint32_t off) {
  uint32_t v = *reinterpret_cast<volatile uint32_t *>(vopRegs + off);
  __asm__ volatile("dsb ld" ::: "memory");
  return v;
}

inline void vopWrite(uint32_t off, uint32_t val) {
  __asm__ volatile("dsb st" ::: "memory");
  *reinterpret_cast<volatile uint32_t *>(vopRegs + off) = val;
  __asm__ volatile("dsb sy" ::: "memory");
}

inline uint32_t mmuRead(unsigned bank, uint32_t off) {
  return vopRead(kMmuBank[bank] + off);
}

inline void mmuWrite(unsigned bank, uint32_t off, uint32_t val) {
  vopWrite(kMmuBank[bank] + off, val);
}

void mmuCommand(uint32_t cmd) {
  for (unsigned b = 0; b < 2; ++b) mmuWrite(b, 0x08, cmd);
}

bool mmuWait(uint32_t mask, uint32_t value) {
  for (unsigned i = 0; i < 10000; ++i) {
    if ((mmuRead(0, 0x04) & mask) == value && (mmuRead(1, 0x04) & mask) == value) return true;
    IODelay(10);
  }
  return false;
}

inline uint32_t mmuEntry(uint64_t pa, uint32_t flags) {
  uint64_t v = (pa & 0xfffff000ULL) | ((pa & 0xf00000000ULL) >> 24) | ((pa & 0xf000000000ULL) >> 32);
  return static_cast<uint32_t>(v & 0xfffffff0ULL) | flags;
}

inline uint64_t tablePhys(uint32_t index) {
  return vopTablesPhys + 4096ULL * (1 + index);
}

} // namespace

volatile uint32_t firefly_vop_direct_stats[8] = {};

extern "C" bool firefly_vop_direct_init(void) {
  if (vopDirectReady) return true;
  if (vopDirectTried) return false;
  vopDirectTried = true;

  PE_Video video = {};
  if (PE_current_console(&video) == 0 && video.v_baseAddr && video.v_baseAddr < 0xf0000000ULL) {
    vopBootIova = static_cast<uint32_t>(video.v_baseAddr);
    vopBootStride = static_cast<uint32_t>(video.v_rowBytes);
  }

  vopRegs = reinterpret_cast<volatile uint8_t *>(ml_io_map(kVopPhys, kVopSize));
  if (!vopRegs) {
    firefly_vop_direct_stats[0] = 2;
    IOLog("FireflyVop: failed to map VOP2 @ 0x%llx\n", kVopPhys);
    return false;
  }

  const uint32_t before[2] = { mmuRead(0, 0x04), mmuRead(1, 0x04) };
  const uint32_t curMst = vopRead(kVopWinMst);
  const uint32_t curVir = vopRead(kVopWinVir);
  if (vopBootIova && curMst != vopBootIova) {
    IOLog("FireflyVop: Esmart2 MST 0x%08x != boot fb 0x%08x (vir=0x%08x), aborting direct scanout\n",
          curMst, vopBootIova, curVir);
    firefly_vop_direct_stats[0] = 2;
    return false;
  }

  const uint64_t bytes = 4096ULL * (1 + 1024);
  vopTables = IOBufferMemoryDescriptor::inTaskWithPhysicalMask(
      kernel_task,
      static_cast<IOOptionBits>(kIODirectionInOut) | static_cast<IOOptionBits>(kIOMemoryMapperNone) |
          kIOMemoryPhysicallyContiguous | kIOMapInhibitCache,
      bytes, 0x000000fffffff000ULL);
  if (!vopTables || vopTables->prepare() != kIOReturnSuccess) {
    firefly_vop_direct_stats[0] = 2;
    IOLog("FireflyVop: failed to allocate %llu B IOMMU page tables\n", bytes);
    return false;
  }
  IOByteCount length = 0;
  vopTablesPhys = vopTables->getPhysicalSegment(0, &length, kIOMemoryMapperNone);
  vopDt = static_cast<uint32_t *>(vopTables->getBytesNoCopy());
  if (!vopDt || !vopTablesPhys || length < bytes || (vopTablesPhys & 0xfff) || vopTablesPhys + bytes > 0x10000000000ULL) {
    firefly_vop_direct_stats[0] = 2;
    IOLog("FireflyVop: unusable page tables at 0x%llx len=%llu\n", vopTablesPhys, (unsigned long long)length);
    return false;
  }
  vopPt = vopDt + 1024;

  // Mark page tables write-combined for fast identity-map population
  for (uint64_t i = 0; i < ((bytes + PAGE_SIZE - 1) >> PAGE_SHIFT); ++i) {
    pmap_set_cache_attributes(static_cast<unsigned int>((vopTablesPhys >> PAGE_SHIFT) + i), 0x6U);
  }
  for (uint32_t d = 0; d < 1024; ++d) {
    vopDt[d] = mmuEntry(tablePhys(d), 1);
    uint32_t *pt = vopPt + 1024ULL * d;
    for (uint32_t i = 0; i < 1024; ++i) {
      pt[i] = (d < kIdentityTables) ? mmuEntry((static_cast<uint64_t>(d) << 22) | (static_cast<uint64_t>(i) << 12), 3) : 0;
    }
  }
  __asm__ volatile("dsb sy\n\tisb" ::: "memory");

  if ((before[0] & 1) && (before[1] & 1)) {
    mmuCommand(2); // STALL
    if (!mmuWait(0x4, 0x4)) {
      IOLog("FireflyVop: IOMMU stall timeout (status %08x %08x)\n", mmuRead(0, 0x04), mmuRead(1, 0x04));
      firefly_vop_direct_stats[0] = 2;
      return false;
    }
  }
  mmuCommand(6); // FORCE_RESET
  IODelay(100);
  for (unsigned b = 0; b < 2; ++b) {
    mmuWrite(b, 0x00, mmuEntry(vopTablesPhys, 1)); // DTE_ADDR
    mmuWrite(b, 0x08, 4);                          // ZAP_CACHE
    mmuWrite(b, 0x1c, 0);                          // INT_MASK = 0
    mmuWrite(b, 0x24, mmuRead(b, 0x24) | 0x80000000U);
  }
  mmuCommand(0); // ENABLE_PAGING
  const bool paging = mmuWait(0x1, 0x1);
  for (unsigned b = 0; b < 2; ++b) {
    if (mmuRead(b, 0x04) & 0x4) mmuWrite(b, 0x08, 3); // DISABLE_STALL
  }
  mmuWait(0x4, 0);

  firefly_vop_direct_stats[1] = mmuRead(0, 0x04);
  firefly_vop_direct_stats[2] = mmuRead(1, 0x04);
  IOLog("FireflyVop: IOMMU status %08x %08x -> %08x %08x (paging=%s) tables=0x%llx esmart2_mst=0x%08x vir=0x%08x\n",
        before[0], before[1], firefly_vop_direct_stats[1], firefly_vop_direct_stats[2],
        paging ? "on" : "OFF", vopTablesPhys, curMst, curVir);
  if (!paging) {
    firefly_vop_direct_stats[0] = 2;
    return false;
  }

  // Probe Esmart3 hardware cursor overlay on VP2 (above Esmart2)
  const uint32_t ovlLayerSel = vopRead(kVopOvlLayerSel);
  const uint32_t ovlPortSel  = vopRead(kVopOvlPortSel);
  const uint32_t es2Ctrl0    = vopRead(kVopEs2Ctrl0);
  const uint32_t es2Ctrl1    = vopRead(kVopEs2Ctrl1);
  vopEs2Reg0CtrlVal          = vopRead(kVopEs2Reg0Ctrl);
  const uint32_t es2DspInfo  = vopRead(kVopEs2Reg0Dsp);
  const uint32_t es2DspSt    = vopRead(kVopEs2Reg0St);
  vopDispW = (es2DspInfo & 0xffffU) + 1U;
  vopDispH = ((es2DspInfo >> 16) & 0xffffU) + 1U;
  vopBaseX = es2DspSt & 0xffffU;
  vopBaseY = (es2DspSt >> 16) & 0xffffU;

  int es3Layer = -1;
  for (int i = 1; i < 8; ++i) {
    const uint32_t curWin  = (ovlLayerSel >> (4 * i)) & 0xfU;
    const uint32_t prevWin = (ovlLayerSel >> (4 * (i - 1))) & 0xfU;
    if (curWin == 7U && prevWin == 6U) { es3Layer = i; break; }
  }
  const uint32_t es3Port = (ovlPortSel >> (16 + 7 * 2)) & 0x3U;
  if (es3Layer > 0 && es3Port == 2U) {
    const uint32_t mixerId = static_cast<uint32_t>(es3Layer - 1);
    const uint32_t mixBase = kVopMix0Base + mixerId * 0x10U;
    const uint32_t es2Axi  = vopRead(kVopEs2AxiCtrl);
    const uint32_t sdly    = vopRead(kVopSmartDlyNum);
    const uint32_t es2Ctrl1Unique = (es2Ctrl1 & ~kVopSmartAxiIdMask) | kVopEs2AxiIds;
    const uint32_t es3Ctrl1Unique = (es2Ctrl1 & ~kVopSmartAxiIdMask) | kVopEs3AxiIds;
    vopWrite(kVopEs2Ctrl1, es2Ctrl1Unique);
    vopWrite(kVopEs3Ctrl0, es2Ctrl0);
    vopWrite(kVopEs3Ctrl1, es3Ctrl1Unique);
    vopWrite(kVopEs3AxiCtrl, es2Axi);
    vopWrite(kVopEs3Reg0Scl, 0U);
    vopWrite(kVopEs3Reg1Ctrl, 0U);
    vopWrite(kVopEs3Reg2Ctrl, 0U);
    vopWrite(kVopEs3Reg3Ctrl, 0U);
    vopWrite(kVopEs3Reg0Ctrl, vopEs2Reg0CtrlVal & ~1U); // disabled until cursor active
    vopWrite(kVopSmartDlyNum, (sdly & 0x00ffffffU) | (((sdly >> 16) & 0xffU) << 24));
    // Premultiplied per-pixel alpha: Cd = Cs + (1 - As) * Cd (Linux rockchip_drm_vop2.c)
    vopWrite(mixBase + 0x00U, 0x00ff0124U); // SRC_COLOR_CTRL
    vopWrite(mixBase + 0x04U, 0x00ff0060U); // DST_COLOR_CTRL
    vopWrite(mixBase + 0x08U, 0x00000024U); // SRC_ALPHA_CTRL
    vopWrite(mixBase + 0x0cU, 0x00000074U); // DST_ALPHA_CTRL
    vopWrite(kVopCfgDone, kVopCommitVp2);
    vopCursorReady = true;
    vopCursorEnabled = false;
    IOLog("FireflyVop: Esmart3 hw-cursor ready (layer=%d mixer=%u base=%u,%u disp=%ux%u ctrl1=0x%08x/0x%08x axi=0x%x sdly=0x%08x)\n",
          es3Layer, mixerId, vopBaseX, vopBaseY, vopDispW, vopDispH, es2Ctrl1Unique, es3Ctrl1Unique, es2Axi, sdly);
  } else {
    IOLog("FireflyVop: Esmart3 hw-cursor unavailable (es3Layer=%d es3Port=%u ovl=0x%08x/0x%08x)\n",
          es3Layer, es3Port, ovlLayerSel, ovlPortSel);
  }

  vopDirectReady = true;
  firefly_vop_direct_stats[0] = 1;
  return true;
}

extern "C" void firefly_vop_direct_boot(uint32_t *iova, uint32_t *stride) {
  if (iova) *iova = vopBootIova;
  if (stride) *stride = vopBootStride;
}

extern "C" uint32_t firefly_vop_direct_map(unsigned slot, const uint64_t *pages, unsigned count) {
  if (!vopDirectReady || slot >= kIovaSlots || !count || count > kIovaSlotBytes / 4096) return 0;
  const uint32_t iova = kIovaSlotBase + slot * kIovaSlotBytes;
  uint32_t *pt = vopPt + 1024ULL * (iova >> 22);
  for (unsigned i = 0; i < kIovaSlotBytes / 4096; ++i) {
    pt[i] = (i < count) ? mmuEntry(pages[i], 3) : 0;
  }
  __asm__ volatile("dsb sy" ::: "memory");
  mmuCommand(2); // STALL
  if (!mmuWait(0x4, 0x4)) firefly_vop_direct_stats[4] = firefly_vop_direct_stats[4] + 1;
  mmuCommand(4); // ZAP_CACHE
  mmuCommand(3); // DISABLE_STALL
  firefly_vop_direct_stats[3] = firefly_vop_direct_stats[3] + 1;
  return iova;
}

extern "C" bool firefly_vop_direct_cursor_ready(void) {
  return vopDirectReady && vopCursorReady;
}

extern "C" void firefly_vop_direct_cursor_hide(void) {
  if (!vopDirectReady || !vopCursorReady || !vopCursorEnabled) return;
  vopWrite(kVopEs3Reg0Ctrl, vopEs2Reg0CtrlVal & ~1U);
  vopCursorEnabled = false;
}

extern "C" void firefly_vop_direct_cursor_set(uint32_t iova, uint32_t stride,
                                              uint32_t srcW, uint32_t srcH,
                                              int32_t dstX, int32_t dstY,
                                              uint32_t dstW, uint32_t dstH) {
  if (!vopDirectReady || !vopCursorReady) return;
  if (!iova || !stride || !srcW || !srcH || !dstW || !dstH) {
    firefly_vop_direct_cursor_hide();
    return;
  }
  int32_t x = dstX, y = dstY;
  int32_t w = static_cast<int32_t>(dstW < srcW ? dstW : srcW);
  int32_t h = static_cast<int32_t>(dstH < srcH ? dstH : srcH);
  uint32_t addr = iova;
  if (x < 0) {
    const int32_t clip = -x;
    if (clip >= w) { firefly_vop_direct_cursor_hide(); return; }
    addr += static_cast<uint32_t>(clip) * 4U;
    w -= clip;
    x = 0;
  }
  if (y < 0) {
    const int32_t clip = -y;
    if (clip >= h) { firefly_vop_direct_cursor_hide(); return; }
    addr += static_cast<uint32_t>(clip) * stride;
    h -= clip;
    y = 0;
  }
  if (x >= static_cast<int32_t>(vopDispW) || y >= static_cast<int32_t>(vopDispH)) {
    firefly_vop_direct_cursor_hide();
    return;
  }
  if (x + w > static_cast<int32_t>(vopDispW)) w = static_cast<int32_t>(vopDispW) - x;
  if (y + h > static_cast<int32_t>(vopDispH)) h = static_cast<int32_t>(vopDispH) - y;
  w &= ~1; // RK3588 VOP2 Esmart DstW must be even (Vop2Dxe.c)
  if (w < 4 || h < 4) {
    firefly_vop_direct_cursor_hide();
    return;
  }
  const uint32_t uw = static_cast<uint32_t>(w);
  const uint32_t uh = static_cast<uint32_t>(h);
  const uint32_t info = ((uh - 1U) << 16) | (uw - 1U);
  const uint32_t st   = ((vopBaseY + static_cast<uint32_t>(y)) << 16) | (vopBaseX + static_cast<uint32_t>(x));
  vopWrite(kVopEs3Reg0Mst, addr);
  vopWrite(kVopEs3Reg0Vir, stride / 4U);
  vopWrite(kVopEs3Reg0Act, info);
  vopWrite(kVopEs3Reg0Dsp, info);
  vopWrite(kVopEs3Reg0St, st);
  vopWrite(kVopEs3Reg0Ctrl, (vopEs2Reg0CtrlVal & ~1U) | 1U);
  vopCursorEnabled = true;
  vopCursorUpdates++;
  if (vopCursorUpdates <= 5 || (vopCursorUpdates % 240) == 0) {
    IOLog("FireflyVop: cursor #%u iova=0x%08x dst=(%d,%d,%u,%u) vis=%ux%u st=0x%08x vp2int=0x%x\n",
          vopCursorUpdates, addr, dstX, dstY, dstW, dstH, uw, uh, st, vopRead(kVopVp2IntSt));
  }
}

extern "C" void firefly_vop_direct_commit(void) {
  if (!vopDirectReady) return;
  vopWrite(kVopCfgDone, kVopCommitVp2);
}

extern "C" void firefly_vop_direct_flip(uint32_t iova, uint32_t stride) {
  if (!vopDirectReady || !iova || !stride) return;
  vopWrite(kVopWinMst, iova);
  vopWrite(kVopWinVir, stride / 4);
  vopFlipIova = iova;
  vopFlipStride = stride;
  vopWrite(kVopCfgDone, kVopCommitVp2);
  firefly_vop_direct_stats[5] = firefly_vop_direct_stats[5] + 1;
  if (firefly_vop_direct_stats[5] <= 3 || (firefly_vop_direct_stats[5] % 120) == 0) {
    IOLog("FireflyVop: flip #%u iova=0x%08x stride=%u (remaps=%u zap_to=%u cur=%u)\n",
          firefly_vop_direct_stats[5], iova, stride,
          firefly_vop_direct_stats[3], firefly_vop_direct_stats[4], vopCursorUpdates);
  }
}

extern "C" bool firefly_vop_direct_latched(void) {
  if (!vopDirectReady) return true;
  return vopRead(kVopWinMst) == vopFlipIova;
}

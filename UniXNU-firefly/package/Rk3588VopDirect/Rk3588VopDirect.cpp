// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// Rk3588VopDirect: Zero-copy VOP2 direct scanout via rockchip,iommu-v2 (vop_mmu)
// for Firefly ROC-RK3588S-PC HDMI0 (VP2 / Esmart2).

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

constexpr uint64_t kVopPhys       = 0xfdd90000ULL;
constexpr uint32_t kVopSize       = 0x10000;
constexpr uint32_t kMmuBank[2]    = { 0x7e00, 0x7f00 };

// IOVA layout: [0, 0xf0000000) 1:1 identity; 0xf0000000..0xffffffff = 16 x 16 MiB slots
constexpr uint32_t kIovaSlotBase  = 0xf0000000U;
constexpr uint32_t kIovaSlotBytes = 0x01000000U;
constexpr uint32_t kIovaSlots     = 16;
constexpr uint32_t kIdentityTables = 960; // 960 * 4 MiB = 0xf0000000

// Firefly HDMI0 uses VP2 + Esmart2 (RegOffset 0x400 vs Esmart3 0x600)
constexpr uint32_t kVopWinMst     = 0x1c14;     // ESMART2_REGION0_YRGB_MST
constexpr uint32_t kVopWinVir     = 0x1c1c;     // ESMART2_REGION0_VIR
constexpr uint32_t kVopCfgDone    = 0x0000;     // RK3568_REG_CFG_DONE
constexpr uint32_t kVopCommitVp2  = 0x00048004U; // CFG_DONE_EN | BIT(2) | (BIT(2) << 16)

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
      bytes, 0x00000000fffff000ULL);
  if (!vopTables || vopTables->prepare() != kIOReturnSuccess) {
    firefly_vop_direct_stats[0] = 2;
    IOLog("FireflyVop: failed to allocate %llu B IOMMU page tables\n", bytes);
    return false;
  }
  IOByteCount length = 0;
  vopTablesPhys = vopTables->getPhysicalSegment(0, &length, kIOMemoryMapperNone);
  vopDt = static_cast<uint32_t *>(vopTables->getBytesNoCopy());
  if (!vopDt || !vopTablesPhys || length < bytes || (vopTablesPhys & 0xfff) || vopTablesPhys + bytes > 0x100000000ULL) {
    firefly_vop_direct_stats[0] = 2;
    IOLog("FireflyVop: unusable page tables at 0x%llx len=%llu\n", vopTablesPhys, (unsigned long long)length);
    return false;
  }
  vopPt = vopDt + 1024;

  // Mark page tables write-combined for fast identity-map population
  for (uint64_t i = 0; i < (bytes >> PAGE_SHIFT); ++i) {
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

extern "C" void firefly_vop_direct_flip(uint32_t iova, uint32_t stride) {
  if (!vopDirectReady || !iova || !stride) return;
  vopWrite(kVopWinMst, iova);
  vopWrite(kVopWinVir, stride / 4);
  vopFlipIova = iova;
  vopFlipStride = stride;
  vopWrite(kVopCfgDone, kVopCommitVp2);
  firefly_vop_direct_stats[5] = firefly_vop_direct_stats[5] + 1;
  if (firefly_vop_direct_stats[5] <= 3 || (firefly_vop_direct_stats[5] % 120) == 0) {
    IOLog("FireflyVop: flip #%u iova=0x%08x stride=%u (remaps=%u zap_to=%u)\n",
          firefly_vop_direct_stats[5], iova, stride,
          firefly_vop_direct_stats[3], firefly_vop_direct_stats[4]);
  }
}

extern "C" bool firefly_vop_direct_latched(void) {
  if (!vopDirectReady) return true;
  return vopRead(kVopWinMst) == vopFlipIova;
}

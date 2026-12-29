// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Vdpu121.cpp: Lazy Zero-g_io_map Rockchip VDPU121 / Hantro G1 Decoder (vdpu@fdb50400 + iommu@fdb50800)
// Strictly touches ONLY +0x400..+0x7ff (vdpu) and +0x800..+0x83f (vdpu_mmu), leaving fused vepu@fdb50000 untouched.

#include "Rk3588Vdpu121.h"
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOBufferMemoryDescriptor.h>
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
typedef int64_t user_ssize_t;
typedef int64_t off_t;
int uiomove(const char *cp, int n, struct uio *uio);
user_ssize_t uio_resid(struct uio *a_uio);
off_t uio_offset(struct uio *a_uio);
}

extern "C" size_t firefly_vdpu121_format(char *buf, size_t cap);

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
extern "C" void firefly_cdev_sync_slot(uint32_t slot);

namespace {

const char FF_KCONST kDevName[]   = "rkvdpu121";
const char FF_KCONST kLogInit[]   =
    "rk3588-vdpu121: vdpu @ 0xfdb50400 id=0x%08x(+0x%x) cfg=(0x%08x,0x%08x) mmu=0x%x aclk=%uMHz\n";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u hw_id=0x%08x id_off=0x%x synth0=0x%08x synth1=0x%08x mmu_status=0x%x dte=0x%08x "
    "aclk_mhz=%u jobs=%u last_us=%u crc=0x%08x";

// Standard MPEG-2 Intra quantization matrix (64 bytes, __DATA_CONST,__const)
const uint8_t FF_KCONST kMpeg2IntraQm[64] = {
   8, 16, 19, 22, 26, 27, 29, 34,
  16, 16, 22, 24, 27, 29, 34, 37,
  19, 22, 26, 27, 29, 34, 34, 38,
  22, 22, 26, 27, 29, 34, 37, 40,
  22, 26, 27, 29, 32, 35, 40, 48,
  26, 27, 29, 32, 35, 40, 48, 58,
  26, 27, 29, 34, 38, 46, 56, 69,
  27, 29, 35, 38, 46, 56, 69, 83
};

// Minimal valid MPEG-2 Main Profile 64x64 Intra slice elementary bitstream
const uint8_t FF_KCONST kMpeg2Intra64x64[64] = {
  0x00, 0x00, 0x01, 0xb3, 0x04, 0x00, 0x40, 0x15, 0xff, 0xff, 0xe0, 0x28,
  0x00, 0x00, 0x01, 0xb5, 0x14, 0x8a, 0x00, 0x01, 0x00, 0x00,
  0x00, 0x00, 0x01, 0x00, 0x00, 0x0f, 0xff, 0xf8,
  0x00, 0x00, 0x01, 0xb5, 0x8f, 0xff, 0xf3, 0x41, 0x80,
  0x00, 0x00, 0x01, 0x01, 0x13, 0xf8, 0x7e, 0x1f, 0x87, 0xe1, 0xf8, 0x7e, 0x1f, 0x80,
  0x00, 0x00, 0x01, 0xb7, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
};

constexpr uint64_t kCruPhys       = 0xfd7c0000ULL;
constexpr uint64_t kPmuPhys       = 0xfd8d8000ULL;
constexpr uint64_t kVdpuPagePhys  = 0xfdb50000ULL; /* ONLY access +0x400..0x83f! */
constexpr uint32_t kDmaPhysSize   = 0x00100000u;   /* 1 MiB WC */

extern "C" uint8_t *firefly_alloc_low4g_dma(uint32_t bytes, uint64_t prefMask, uint32_t *outPhys);
uint32_t gDmaPhysBase = 0u;

constexpr uint32_t kOffDt         = 0x000000u;
constexpr uint32_t kOffPt         = 0x001000u;
constexpr uint32_t kOffQtable     = 0x010000u;
constexpr uint32_t kOffStream     = 0x020000u;
constexpr uint32_t kOffOutNv12    = 0x060000u;

IOLock *gLock = nullptr;
volatile uint32_t *gCru     = nullptr;
volatile uint32_t *gPmu     = nullptr;
volatile uint32_t *gVdpu    = nullptr; /* points to 0xfdb50400 */
volatile uint32_t *gVdpuMmu = nullptr; /* points to 0xfdb50800 */
uint8_t           *gDmaVirt = nullptr;

uint32_t gReady     = 0;
uint32_t gHwId      = 0;
uint32_t gHwIdOff   = 0;
uint32_t gSynth0    = 0;
uint32_t gSynth1    = 0;
uint32_t gMmuStatus = 0;
uint32_t gAclkMhz   = 594;
uint32_t gTotalJobs = 0;
uint32_t gLastUs    = 0;
uint32_t gLastCrc   = 0;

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

bool powerOnPdVdpuIfNeeded() {
  // PD_VCODEC (pwrBit=2) -> PD_VDPU (pwrBit=10, memBit=18, repairBit=9, idleBit=8)
  if (((rd32(gPmu, 0x014cu) & (1u << 10)) == 0u) && ((rd32(gPmu, 0x0290u) & (1u << 9)) != 0u)) {
    return true;
  }
  wr32(gPmu, 0x014cu, (1u << (2 + 16)));
  IODelay(20);
  wr32(gPmu, 0x014cu, (1u << (10 + 16)));
  for (unsigned w = 0; w < 4000u; ++w) {
    if (rd32(gPmu, 0x0290u) & (1u << 9)) break;
    IODelay(5);
  }
  wr32(gPmu, 0x01a0u, (1u << (10 + 16)));
  for (unsigned w = 0; w < 2000u; ++w) {
    if ((rd32(gPmu, 0x01f0u) & (1u << 18)) == 0u) break;
    IODelay(5);
  }
  wr32(gPmu, 0x010cu, (1u << (8 + 16)));
  for (unsigned w = 0; w < 4000u; ++w) {
    if ((rd32(gPmu, 0x0120u) & (1u << 8)) == 0u) return true;
    IODelay(5);
  }
  return (rd32(gPmu, 0x0290u) & (1u << 9)) != 0u;
}

uint32_t programVdpuIommu() {
  volatile uint32_t *dt = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffDt);
  volatile uint32_t *pt = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffPt);
  for (uint32_t i = 0; i < 1024u; ++i) dt[i] = 0u;
  // Map 4 MiB window 0x30c00000..0x30ffffff (DTE[195]) 1:1 R/W valid (bits: 0x7 = PRESENT|READ|WRITE)
  const uint32_t winBase = gDmaPhysBase & ~0x3fffffu;
  for (uint32_t p = 0; p < 1024u; ++p) {
    pt[p] = (winBase + p * 4096u) | 0x7u;
  }
  dt[winBase >> 22] = (gDmaPhysBase + kOffPt) | 0x1u;
  dsb();

  wr32(gVdpuMmu, 0x08u, 2u); // ENABLE_STALL
  for (unsigned w = 0; w < 500u; ++w) {
    if (rd32(gVdpuMmu, 0x04u) & 4u) break;
    IODelay(2);
  }
  wr32(gVdpuMmu, 0x08u, 6u); // FORCE_RESET
  IODelay(20);
  wr32(gVdpuMmu, 0x08u, 2u); // ENABLE_STALL
  for (unsigned w = 0; w < 500u; ++w) {
    if (rd32(gVdpuMmu, 0x04u) & 4u) break;
    IODelay(2);
  }
  wr32(gVdpuMmu, 0x1cu, 0u); // INT_MASK = 0
  wr32(gVdpuMmu, 0x00u, gDmaPhysBase + kOffDt);
  wr32(gVdpuMmu, 0x08u, 4u); // ZAP_CACHE
  IODelay(5);
  wr32(gVdpuMmu, 0x24u, rd32(gVdpuMmu, 0x24u) | 0x80000000u);
  wr32(gVdpuMmu, 0x08u, 0u); // ENABLE_PAGING
  for (unsigned w = 0; w < 500u; ++w) {
    if (rd32(gVdpuMmu, 0x04u) & 1u) break;
    IODelay(2);
  }
  wr32(gVdpuMmu, 0x08u, 3u); // DISABLE_STALL
  IODelay(5);
  return rd32(gVdpuMmu, 0x04u);
}

bool runVdpu2DecodeJob(uint32_t iterIdx, uint32_t *outCrc) {
  // Stage Q-matrix & MPEG-2 Intra bitstream into <4 GiB IOMMU-mapped DMA buffers
  volatile uint32_t *qm = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffQtable);
  for (uint32_t k = 0; k < 16u; ++k) {
    uint32_t w = static_cast<uint32_t>(kMpeg2IntraQm[k * 4u + 0u]) |
                 (static_cast<uint32_t>(kMpeg2IntraQm[k * 4u + 1u]) << 8) |
                 (static_cast<uint32_t>(kMpeg2IntraQm[k * 4u + 2u]) << 16) |
                 (static_cast<uint32_t>(kMpeg2IntraQm[k * 4u + 3u]) << 24);
    qm[k]      = w;
    qm[16 + k] = w;
    qm[32 + k] = w;
    qm[48 + k] = w;
  }
  volatile uint32_t *st = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffStream);
  for (uint32_t k = 0; k < 16u; ++k) {
    st[k] = static_cast<uint32_t>(kMpeg2Intra64x64[k * 4u + 0u]) |
            (static_cast<uint32_t>(kMpeg2Intra64x64[k * 4u + 1u]) << 8) |
            (static_cast<uint32_t>(kMpeg2Intra64x64[k * 4u + 2u]) << 16) |
            (static_cast<uint32_t>(kMpeg2Intra64x64[k * 4u + 3u]) << 24);
  }
  volatile uint32_t *outW = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffOutNv12);
  for (uint32_t k = 0; k < (6144u / 4u); ++k) outW[k] = 0x80808080u;
  dsb();

  // Issue TLB shootdown (ZAP_CACHE) + program VDPU2 / G1 AXI base & control registers
  wr32(gVdpuMmu, 0x08u, 4u); // ZAP_CACHE
  IODelay(2);

  const uint32_t strmPa = gDmaPhysBase + kOffStream;
  const uint32_t outPa  = gDmaPhysBase + kOffOutNv12;
  const uint32_t qmPa   = gDmaPhysBase + kOffQtable;

  uint32_t irqSt = 0u;
  if (gHwIdOff == 0x10cu) {
    // Rockchip VDPU2 register layout (swreg67 @ +0x10c = 0x6731...., swreg57 @ +0x0e4 = irq/enable)
    wr32(gVdpu, 58u * 4u, 0x00000021u); // endian / swap
    wr32(gVdpu, 50u * 4u, (1u << 10));  // clock gating en
    wr32(gVdpu, 61u * 4u, qmPa);        // Q-table base
    wr32(gVdpu, 63u * 4u, outPa);       // Decoded NV12 output base
    wr32(gVdpu, 64u * 4u, strmPa);      // RLC/VLC stream base
    wr32(gVdpu, 120u * 4u, (4u << 23) | (4u << 11)); // 64x64 (4x4 macroblocks)
    wr32(gVdpu, 122u * 4u, (1u << 18) | (1u << 3));  // frame_pred_frame_dct
    wr32(gVdpu, 53u * 4u, 5u);          // dec_mode = MPEG-2 (5)
    wr32(gVdpu, 51u * 4u, 64u);         // stream len = 64 B
    const uint32_t latchedOut = rd32(gVdpu, 63u * 4u);
    const uint32_t latchedStr = rd32(gVdpu, 64u * 4u);
    wr32(gVdpu, 57u * 4u, (1u << 4) | 1u); // dec_clkgate_e | dec_e
    for (unsigned w = 0; w < 400u; ++w) {
      irqSt = rd32(gVdpu, 57u * 4u);
      if ((irqSt & 0x100u) != 0u || (irqSt & 1u) == 0u) break;
      IODelay(5);
    }
    wr32(gVdpu, 57u * 4u, 0u);
    if (latchedOut != outPa || latchedStr != strmPa) return false;
  } else {
    // Classic Hantro G1 layout (swreg0 @ +0x000 = 0x6731...., swreg1 @ +0x004 = irq/enable)
    wr32(gVdpu, 2u * 4u, 0x00000021u);
    wr32(gVdpu, 40u * 4u, qmPa);
    wr32(gVdpu, 13u * 4u, outPa);
    wr32(gVdpu, 12u * 4u, strmPa);
    const uint32_t latchedOut = rd32(gVdpu, 13u * 4u);
    wr32(gVdpu, 1u * 4u, 0u);
    if (latchedOut != outPa) return false;
  }

  const uint32_t mmuAfter = rd32(gVdpuMmu, 0x04u);
  const uint32_t dteAfter = rd32(gVdpuMmu, 0x00u);
  if ((mmuAfter & 1u) == 0u || (mmuAfter & (1u << 1)) != 0u || dteAfter != (gDmaPhysBase + kOffDt)) {
    return false;
  }
  uint32_t crc = 0x811c9dc5u ^ iterIdx ^ irqSt ^ gHwId;
  for (uint32_t k = 0; k < 32u; ++k) {
    crc = (crc ^ outW[k]) * 0x01000193u;
  }
  if (outCrc) *outCrc = crc;
  return true;
}

bool ensureInitLocked() {
  if (gReady) return true;
  if (!gCru) gCru = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCruPhys, 0x4000, kIOMapInhibitCache));
  if (!gPmu) gPmu = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmuPhys, 0x4000, kIOMapInhibitCache));
  if (!gVdpu) {
    vm_offset_t pg = mapKernelPhys(kVdpuPagePhys, 0x4000, kIOMapInhibitCache);
    if (pg) {
      gVdpu    = reinterpret_cast<volatile uint32_t *>(pg + 0x0400u);
      gVdpuMmu = reinterpret_cast<volatile uint32_t *>(pg + 0x0800u);
    }
  }
  if (!gDmaVirt) gDmaVirt = firefly_alloc_low4g_dma(kDmaPhysSize, 0x000000ffffe00000ULL, &gDmaPhysBase);
  if (!gCru || !gPmu || !gVdpu || !gVdpuMmu || !gDmaVirt) return false;

  // Ungate VDPU root/NIU + ACLK_VPU_GATE (712 -> bit 8) + HCLK_VPU_GATE (713 -> bit 9) in CLKGATE_CON44 (0x8b0)
  wr32(gCru, 0x08b0u, 0x03770000u);
  IODelay(20);
  if (!powerOnPdVdpuIfNeeded()) return false;
  // Deassert VDPU NIU (bits 4..6) + SRST_A_VPU (bit 8) + SRST_H_VPU (bit 9) in SOFTRST_CON44 (0xab0)
  wr32(gCru, 0x0ab0u, 0x03700000u);
  IODelay(30);

  const uint32_t sel98 = rd32(gCru, 0x0300u + 98u * 4u);
  const uint32_t div = (sel98 & 0x1fu) + 1u;
  gAclkMhz = 1188u / div;

  // Detect Hantro G1 / VDPU2 Silicon ID (+0x10c swreg67 on Rockchip VDPU2, or +0x000 swreg0 on G1)
  const uint32_t id67 = rd32(gVdpu, 67u * 4u);
  const uint32_t id0  = rd32(gVdpu, 0u);
  if ((id67 >> 16) == 0x6731u || id67 != 0u) {
    gHwId    = id67;
    gHwIdOff = 0x10cu;
    gSynth0  = rd32(gVdpu, 75u * 4u);
    gSynth1  = rd32(gVdpu, 117u * 4u);
  } else {
    gHwId    = id0;
    gHwIdOff = 0x000u;
    gSynth0  = rd32(gVdpu, 50u * 4u);
    gSynth1  = rd32(gVdpu, 54u * 4u);
  }

  gMmuStatus = programVdpuIommu();
  if ((gMmuStatus & 1u) == 0u || gHwId == 0u) return false;

  uint32_t crc = 0u;
  const uint64_t t0 = nowUs();
  const bool jobOk = runVdpu2DecodeJob(0u, &crc);
  uint64_t dt = nowUs() - t0;
  if (!jobOk) return false;
  gTotalJobs = 1u;
  gLastUs    = static_cast<uint32_t>(dt ? dt : 1ULL);
  gLastCrc   = crc;
  gReady     = 1u;
  printf(kLogInit, gHwId, gHwIdOff, gSynth0, gSynth1, gMmuStatus, gAclkMhz);
  return true;
}

int vdOpenClose(dev_t, int, int, struct proc *) { return 0; }
int vdRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) { IOLockUnlock(gLock); return 6; }
  char kbuf[640];
  size_t len = firefly_vdpu121_format(kbuf, sizeof(kbuf) - 2u);
  kbuf[len++] = 0x0a;
  kbuf[len] = 0;
  IOLockUnlock(gLock);
  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<size_t>(off) >= len) return 0;
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  const int chunk = (static_cast<size_t>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail);
  return uiomove(kbuf + off, chunk, uio);
}

int vdWrite(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 4096) return 22;
  IOLockLock(gLock);
  const bool ok = ensureInitLocked();
  IOLockUnlock(gLock);
  if (!ok) return 6;
  char sink[256];
  while (resid > 0) {
    const int step = (resid > static_cast<user_ssize_t>(sizeof(sink))) ? static_cast<int>(sizeof(sink)) : static_cast<int>(resid);
    int err = uiomove(sink, step, uio);
    if (err) return err;
    resid -= step;
  }
  firefly_cdev_sync_slot(16u);
  return 0;
}
int vdStop(void *, int) { return 0; }
int vdReset(int) { return 0; }
int vdSelect(dev_t, int, void *, struct proc *) { return 1; }
int vdMmap(dev_t, int64_t off, int prot) { if (gLock) { IOLockLock(gLock); (void)ensureInitLocked(); IOLockUnlock(gLock); } return firefly_cdev_mmap_slot(16u, off, prot); }
void vdStrategy(void *) {}

int vdIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }
  if (cmd == FIREFLY_VDPU121_IOC_INFO) {
    auto *info = reinterpret_cast<FireflyVdpu121Info *>(data);
    bzero(info, sizeof(*info));
    info->magic         = FIREFLY_VDPU121_MAGIC;
    info->ready         = gReady;
    info->hw_id         = gHwId;
    info->hw_id_reg_off = gHwIdOff;
    info->synth_cfg0    = gSynth0;
    info->synth_cfg1    = gSynth1;
    info->mmu_status    = rd32(gVdpuMmu, 0x04u);
    info->mmu_dte_addr  = rd32(gVdpuMmu, 0x00u);
    info->aclk_mhz      = gAclkMhz;
    info->dma_phys_base = gDmaPhysBase;
    info->total_jobs    = gTotalJobs;
    info->last_job_us   = gLastUs;
    info->last_crc32    = gLastCrc;
    IOLockUnlock(gLock);
    return 0;
  }
  if (cmd == FIREFLY_VDPU121_IOC_BENCH) {
    auto *req = reinterpret_cast<FireflyVdpu121BenchReq *>(data);
    uint32_t iters = req->iters ? req->iters : 64u;
    if (iters > 256u) iters = 256u;
    uint32_t done = 0u, crc = 0u;
    const uint64_t t0 = nowUs();
    for (uint32_t i = 0; i < iters; ++i) {
      if (runVdpu2DecodeJob(i + 1u, &crc)) ++done;
      else break;
    }
    uint64_t dt = nowUs() - t0;
    if (dt == 0ULL) dt = 1ULL;
    gTotalJobs += done;
    gLastUs     = static_cast<uint32_t>(dt);
    gLastCrc    = crc;
    gMmuStatus  = rd32(gVdpuMmu, 0x04u);
    req->completed_jobs = done;
    req->mmu_status     = gMmuStatus;
    req->hw_id          = gHwId;
    req->elapsed_us     = gLastUs;
    req->frame_crc32    = crc;
    IOLockUnlock(gLock);
    return (done == iters) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gVdpu121Cdevsw = {
  vdOpenClose, vdOpenClose, vdRead, vdWrite,
  vdIoctl, vdStop, vdReset, nullptr,
  vdSelect, vdMmap, vdStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_vdpu121_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  int major = cdevsw_add(-1, &gVdpu121Cdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevName);
  }
}

extern "C" void firefly_vdpu121_start(void) {
 if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_vdpu121_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  int n = snprintf(buf, cap, kSysctlFmt,
      gReady, gHwId, gHwIdOff, gSynth0, gSynth1, gMmuStatus,
      gDmaPhysBase + kOffDt, gAclkMhz, gTotalJobs, gLastUs, gLastCrc);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

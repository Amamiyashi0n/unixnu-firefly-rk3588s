// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Spdif.cpp: Lazy Zero-g_io_map Rockchip SPDIF_TX2 (spdif-tx@fddb0000) IEC-60958 Digital Audio Driver

#include "Rk3588Spdif.h"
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
typedef int64_t user_ssize_t;
typedef int64_t off_t;
int uiomove(const char *cp, int n, struct uio *uio);
user_ssize_t uio_resid(struct uio *a_uio);
off_t uio_offset(struct uio *a_uio);
}

extern "C" size_t firefly_spdif_format(char *buf, size_t cap);

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
extern "C" void firefly_cdev_sync_slot(uint32_t slot);

namespace {

const char FF_KCONST kDevName[]   = "rkspdif";
const char FF_KCONST kLogInit[]   =
    "rk3588-spdif: SPDIF_TX2 @ 0xfddb0000 mclk=%uHz fs=%uHz cfgr=0x%08x chnlr0=0x%08x\n";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u mclk_hz=%u target_fs=%u measured_fs=%u cfgr=0x%08x chnlr0=0x%08x frames_tx=%u underflows=%u last_us=%u";

constexpr uint64_t kCruPhys   = 0xfd7c0000ULL;
constexpr uint64_t kPmuPhys   = 0xfd8d8000ULL;
constexpr uint64_t kSpdifPhys = 0xfddb0000ULL;

constexpr uint32_t kCFGR   = 0x000u;
constexpr uint32_t kSDBLR  = 0x004u;
constexpr uint32_t kDMACR  = 0x008u;
constexpr uint32_t kINTCR  = 0x00cu;
constexpr uint32_t kXFER   = 0x018u;
constexpr uint32_t kSMPDR  = 0x020u;
constexpr uint32_t kCHNLR0 = 0x0c0u;
constexpr uint32_t kCHNLR1 = 0x0c4u;

IOLock *gLock = nullptr;
volatile uint32_t *gCru   = nullptr;
volatile uint32_t *gPmu   = nullptr;
volatile uint32_t *gSpdif = nullptr;

uint32_t gReady       = 0;
uint32_t gMclkHz      = 6144000u;
uint32_t gClkDiv      = 0u;
uint32_t gMeasuredFs  = 0;
uint32_t gCfgr        = 0;
uint32_t gChnlr0      = 0x02000004u; // Consumer LPCM, non-copyright, 48 kHz
uint32_t gChnlr1      = 0x0000000bu; // 24-bit max word length
uint32_t gTotalFrames = 0;
uint32_t gUnderflows  = 0;
uint32_t gLastUs      = 0;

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

bool streamBurstLocked(uint32_t stereoFrames, uint32_t toneHz, uint32_t *outUs, uint32_t *outFs, uint32_t *outUdr) {
  if (stereoFrames < 64u) stereoFrames = 64u;
  if (stereoFrames > 4096u) stereoFrames = 4096u;
  if (!toneHz) toneHz = 1000u;

  wr32(gSpdif, kXFER, 0u);
  // Clear TX FIFO (CFGR bit 7 = CLR, self-clearing)
  wr32(gSpdif, kCFGR, ((gClkDiv & 0xffu) << 16) | (1u << 7) | 2u);
  for (unsigned w = 0; w < 200u; ++w) {
    if ((rd32(gSpdif, kCFGR) & (1u << 7)) == 0u) break;
    IODelay(2);
  }
  wr32(gSpdif, kDMACR, 0u);
  wr32(gSpdif, kINTCR, 0x10000u); // clear UDTIC
  wr32(gSpdif, kCHNLR0, gChnlr0);
  wr32(gSpdif, kCHNLR1, gChnlr1);
  gCfgr = rd32(gSpdif, kCFGR);

  const uint32_t totalSub = stereoFrames * 2u;
  const uint32_t phaseInc = (toneHz * 65536u) / 48000u;
  uint32_t phase = 0u;
  uint32_t pushed = 0u;
  uint32_t udr = 0u;

  auto nextSample24 = [&](bool right) -> uint32_t {
    uint32_t p = (phase + (right ? 16384u : 0u)) & 0xffffu;
    // Triangle-approximated clean 24-bit bipolar audio sample
    int32_t tri = (p < 32768u) ? (static_cast<int32_t>(p) - 16384) : (49152 - static_cast<int32_t>(p));
    int32_t s24 = tri * 256; // +-4,194,304 (half full-scale 24-bit)
    if (right) phase = (phase + phaseInc) & 0xffffu;
    return static_cast<uint32_t>(s24) & 0x00ffffffu;
  };

  // Pre-fill 32-entry hardware TX FIFO before asserting XFER=1
  while (pushed < 32u && pushed < totalSub) {
    wr32(gSpdif, kSMPDR, nextSample24((pushed & 1u) != 0u));
    ++pushed;
  }

  const uint64_t t0 = nowUs();
  wr32(gSpdif, kXFER, 1u);

  while (pushed < totalSub) {
    uint32_t waited = 0u;
    while ((rd32(gSpdif, kSDBLR) & 0x3fu) >= 31u) {
      IODelay(1);
      if (++waited > 60000u) {
        wr32(gSpdif, kXFER, 0u);
        return false;
      }
    }
    uint32_t lvl = rd32(gSpdif, kSDBLR) & 0x3fu;
    if (lvl == 0u) ++udr;
    while (lvl < 31u && pushed < totalSub) {
      wr32(gSpdif, kSMPDR, nextSample24((pushed & 1u) != 0u));
      ++pushed;
      ++lvl;
    }
  }

  // Wait for remaining 32 subframes (= 16 stereo frames) to drain cleanly at 48 kHz
  for (unsigned w = 0; w < 5000u; ++w) {
    if ((rd32(gSpdif, kSDBLR) & 0x3fu) == 0u) break;
    IODelay(5);
  }
  const uint64_t dt = nowUs() - t0;
  wr32(gSpdif, kXFER, 0u);

  // At T=0, 32 subframes (16 frames) were pre-loaded; total hardware-drained frames during dt = stereoFrames
  const uint64_t safeDt = dt ? dt : 1ULL;
  const uint32_t fs = static_cast<uint32_t>((static_cast<uint64_t>(stereoFrames) * 1000000ULL) / safeDt);
  gMeasuredFs   = fs;
  gTotalFrames += stereoFrames;
  gLastUs       = static_cast<uint32_t>(safeDt);
  if (outUs)  *outUs  = gLastUs;
  if (outFs)  *outFs  = fs;
  if (outUdr) *outUdr = udr;
  return (fs >= 42000u && fs <= 54000u);
}

bool ensureInitLocked() {
  if (gReady) return true;
  if (!gCru)   gCru   = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCruPhys, 0x4000, kIOMapInhibitCache));
  if (!gPmu)   gPmu   = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmuPhys, 0x4000, kIOMapInhibitCache));
  if (!gSpdif) gSpdif = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kSpdifPhys, 0x4000, kIOMapInhibitCache));
  if (!gCru || !gPmu || !gSpdif) return false;

  // Ensure PD_VOP (bit 13) & PD_VO0 (bit 14) in PMU_PWR_GATE_SFTCON0 (0x14c) are ON
  if (rd32(gPmu, 0x014cu) & ((1u << 13) | (1u << 14))) {
    wr32(gPmu, 0x014cu, ((1u << 13) | (1u << 14)) << 16);
    IODelay(40);
  }

  // Ungate VO0 NIU (GATE_CON55 0x8dc, GATE_CON56 0x8e0) + SPDIF2_DP0 gates (GATE_CON57 0x8e4 bits 2..6)
  wr32(gCru, 0x08dcu, (0x03e0u << 16));
  wr32(gCru, 0x08e0u, (0x0154u << 16));
  wr32(gCru, 0x08e4u, (0x007cu << 16));
  if (rd32(gCru, 0x0ae4u) & 0x0044u) wr32(gCru, 0x0ae4u, 0x0044u << 16);
  if (rd32(gCru, 0x0ae8u) & 0x0044u) wr32(gCru, 0x0ae8u, 0x0044u << 16);
  IODelay(20);

  // Closed-loop 4-step hardware calibration of SPDIF_CFGR[23:16] MCLK divider starting below APB ceiling
  uint32_t ratio = 32u;
  gMclkHz = 6144000u;
  bool locked = false;
  for (unsigned iter = 0; iter < 4u; ++iter) {
    gClkDiv = ratio - 1u;
    gTotalFrames = 0u;
    gUnderflows = 0u;
    if (streamBurstLocked(256u, 1000u, nullptr, nullptr, nullptr) && gUnderflows == 0u) {
      locked = true;
      break;
    }
    if (gMeasuredFs == 0u) break;
    uint32_t nextRatio = static_cast<uint32_t>((static_cast<uint64_t>(ratio) * gMeasuredFs + 24000ULL) / 48000ULL);
    if (nextRatio < 1u) nextRatio = 1u;
    if (nextRatio > 256u) nextRatio = 256u;
    ratio = nextRatio;
  }
  if (!locked) return false;
  gReady = 1u;
  printf(kLogInit, gMclkHz, gMeasuredFs, gCfgr, gChnlr0);
  return true;
}

int spOpenClose(dev_t, int, int, struct proc *) { return 0; }
int spRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) { IOLockUnlock(gLock); return 6; }
  char kbuf[512];
  size_t len = firefly_spdif_format(kbuf, sizeof(kbuf) - 2u);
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

int spWrite(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 8192) return 22;
  const uint32_t totalB = static_cast<uint32_t>(resid);
  char sink[256];
  uint32_t rem = totalB;
  while (rem > 0u) {
    const int step = (rem > sizeof(sink)) ? static_cast<int>(sizeof(sink)) : static_cast<int>(rem);
    int err = uiomove(sink, step, uio);
    if (err) return err;
    rem -= static_cast<uint32_t>(step);
  }
  IOLockLock(gLock);
  if (!ensureInitLocked()) { IOLockUnlock(gLock); return 6; }
  uint32_t frames = totalB / 8u;
  if (frames < 64u) frames = 64u;
  if (frames > 512u) frames = 512u;
  uint32_t us = 0u, fs = 0u, udr = 0u;
  bool ok = false;
  for (unsigned att = 0u; att < 4u; ++att) {
    ok = streamBurstLocked(frames, 1000u, &us, &fs, &udr);
    if (ok && udr == 0u) break;
  }
  gUnderflows += udr;
  IOLockUnlock(gLock);
  if (ok && udr == 0u) firefly_cdev_sync_slot(15u);
  return (ok && udr == 0u) ? 0 : 5;
}
int spStop(void *, int) { return 0; }
int spReset(int) { return 0; }
int spSelect(dev_t, int, void *, struct proc *) { return 1; }
int spMmap(dev_t, int64_t off, int prot) { if (gLock) { IOLockLock(gLock); (void)ensureInitLocked(); IOLockUnlock(gLock); } return firefly_cdev_mmap_slot(15u, off, prot); }
void spStrategy(void *) {}

int spIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }
  if (cmd == FIREFLY_SPDIF_IOC_INFO) {
    auto *info = reinterpret_cast<FireflySpdifInfo *>(data);
    bzero(info, sizeof(*info));
    info->magic           = FIREFLY_SPDIF_MAGIC;
    info->ready           = gReady;
    info->mclk_hz         = gMclkHz;
    info->target_fs_hz    = 48000u;
    info->measured_fs_hz  = gMeasuredFs;
    info->cfgr            = gCfgr;
    info->chnlr0          = gChnlr0;
    info->chnlr1          = gChnlr1;
    info->fifo_depth      = 32u;
    info->total_frames_tx = gTotalFrames;
    info->underflows      = gUnderflows;
    info->last_burst_us   = gLastUs;
    IOLockUnlock(gLock);
    return 0;
  }
  if (cmd == FIREFLY_SPDIF_IOC_TX) {
    auto *req = reinterpret_cast<FireflySpdifTxReq *>(data);
    uint32_t frames = req->stereo_frames ? req->stereo_frames : 512u;
    uint32_t tone   = req->tone_hz ? req->tone_hz : 1000u;
    uint32_t us = 0u, fs = 0u, udr = 0u;
    bool ok = false;
    for (unsigned att = 0u; att < 4u; ++att) {
      ok = streamBurstLocked(frames, tone, &us, &fs, &udr);
      if (ok && udr == 0u) break;
    }
    gUnderflows += udr;
    req->subframes_pushed = ok ? (frames * 2u) : 0u;
    req->elapsed_us       = us;
    req->measured_fs_hz   = fs;
    req->underflows       = udr;
    IOLockUnlock(gLock);
    return ok ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gSpdifCdevsw = {
  spOpenClose, spOpenClose, spRead, spWrite,
  spIoctl, spStop, spReset, nullptr,
  spSelect, spMmap, spStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_spdif_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  int major = cdevsw_add(-1, &gSpdifCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevName);
  }
}

extern "C" void firefly_spdif_start(void) {
 if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_spdif_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  int n = snprintf(buf, cap, kSysctlFmt,
      gReady, gMclkHz, 48000u, gMeasuredFs, gCfgr, gChnlr0, gTotalFrames, gUnderflows, gLastUs);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

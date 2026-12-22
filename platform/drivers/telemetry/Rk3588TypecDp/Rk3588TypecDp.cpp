// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588TypecDp.cpp: Lazy Zero-g_io_map Type-C FUSB302B + USBDP ComboPHY0 + DW-DP0 + DW-MIPI-DSI2 + MIPI-DCPHY0/1 Driver

#include "Rk3588TypecDp.h"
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
bool firefly_sensors_i2c2_read(uint8_t chip, uint8_t reg, uint8_t *out, unsigned count);
}

extern "C" size_t firefly_typecdp_format(char *buf, size_t cap);

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
extern "C" void firefly_cdev_sync_slot(uint32_t slot);

namespace {

const char FF_KCONST kDevName[]   = "rktypecdp";
const char FF_KCONST kLogInit[]   =
    "rk3588-typecdp: fusb302=0x%02x(sts=0x%02x) dp0=0x%08x(id=0x%08x) dsi0=0x%08x(latch=%u) usbdp=0x%x\n";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u fusb_id=0x%02x fusb_sts0=0x%02x dp0_ver=0x%08x dp0_id=0x%08x dp0_cfg1=0x%08x "
    "dsi0_ver=0x%08x dsi0_latch=%u usbdp_grf=0x%08x dcphy=(0x%x,0x%x) runs=%u last_us=%u";

constexpr uint64_t kCruPhys       = 0xfd7c0000ULL;
constexpr uint64_t kPmu1CruPhys   = 0xfd7f0000ULL;
constexpr uint64_t kUsbdpGrf0Phys = 0xfd5c8000ULL;
constexpr uint64_t kDsi0Phys      = 0xfde20000ULL;
constexpr uint64_t kDp0Phys       = 0xfde50000ULL;
constexpr uint64_t kDcphy0Phys    = 0xfeda0000ULL;
constexpr uint64_t kDcphy1Phys    = 0xfedb0000ULL;

IOLock *gLock = nullptr;
volatile uint32_t *gCru      = nullptr;
volatile uint32_t *gPmu1Cru  = nullptr;
volatile uint32_t *gUsbdpGrf = nullptr;
volatile uint32_t *gDsi0     = nullptr;
volatile uint32_t *gDp0      = nullptr;
volatile uint32_t *gDcphy0   = nullptr;
volatile uint32_t *gDcphy1   = nullptr;

FireflyTypecDpInfo gInfo = {};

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

void refreshFusb302ReadOnly() {
  uint8_t v = 0;
  if (firefly_sensors_i2c2_read(0x22, 0x01, &v, 1)) gInfo.fusb_dev_id = v;
  if (firefly_sensors_i2c2_read(0x22, 0x02, &v, 1)) gInfo.fusb_switches0 = v;
  if (firefly_sensors_i2c2_read(0x22, 0x04, &v, 1)) gInfo.fusb_measure = v;
  if (firefly_sensors_i2c2_read(0x22, 0x40, &v, 1)) gInfo.fusb_status0 = v;
  if (firefly_sensors_i2c2_read(0x22, 0x41, &v, 1)) gInfo.fusb_status1 = v;
}

bool ensureInitLocked() {
  if (gInfo.ready) return true;
  if (!gCru)      gCru      = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCruPhys, 0x1000, kIOMapInhibitCache));
  if (!gPmu1Cru)  gPmu1Cru  = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmu1CruPhys, 0x1000, kIOMapInhibitCache));
  if (!gUsbdpGrf) gUsbdpGrf = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kUsbdpGrf0Phys, 0x1000, kIOMapInhibitCache));
  if (!gDsi0)     gDsi0     = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kDsi0Phys, 0x1000, kIOMapInhibitCache));
  if (!gDp0)      gDp0      = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kDp0Phys, 0x1000, kIOMapInhibitCache));
  if (!gDcphy0)   gDcphy0   = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kDcphy0Phys, 0x1000, kIOMapInhibitCache));
  if (!gDcphy1)   gDcphy1   = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kDcphy1Phys, 0x1000, kIOMapInhibitCache));
  if (!gCru || !gPmu1Cru || !gUsbdpGrf || !gDsi0 || !gDp0 || !gDcphy0 || !gDcphy1) return false;

  // 1. Ungate VO0 NIU & DP0 clocks + deassert SRST_DP0 (PD_VO0 is already ON for HDMI0)
  wr32(gCru, 0x08dcu, 0x03e0u << 16);
  wr32(gCru, 0x08e0u, 0x0154u << 16);
  wr32(gCru, 0x0ae0u, 0x0100u << 16);

  // 2. Ungate VOP NIU & DW-MIPI-DSI2 host0 clocks BEFORE touching 0xfde20000!
  wr32(gCru, 0x08d0u, 0x03ffu << 16);
  wr32(gCru, 0x08d4u, 0x0058u << 16);
  wr32(gCru, 0x0ad4u, 0x0050u << 16);

  // 3. Ungate MIPI-DCPHY0/1 APB & ref clocks and deassert resets only if asserted
  wr32(gCru, 0x080cu, 0xc000u << 16);
  wr32(gCru, 0x0810u, 0x0018u << 16);
  wr32(gPmu1Cru, 0x0810u, 0x0808u << 16);
  if (rd32(gCru, 0x0a0cu) & 0xc000u) wr32(gCru, 0x0a0cu, 0xc000u << 16);
  if (rd32(gCru, 0x0a10u) & 0x0018u) wr32(gCru, 0x0a10u, 0x0018u << 16);
  if (rd32(gPmu1Cru, 0x0a10u) & 0x0078u) wr32(gPmu1Cru, 0x0a10u, 0x0078u << 16);

  // 4. Ungate USBDPPHY0_GRF PCLK (NEVER assert reset on active USB3/ADB PHY!)
  wr32(gCru, 0x0920u, 0x0006u << 16);
  wr32(gCru, 0x0808u, 0x0100u << 16);
  if (rd32(gCru, 0x0b20u) & 0x0002u) wr32(gCru, 0x0b20u, 0x0002u << 16);
  IODelay(20);

  gInfo.magic = FIREFLY_TYPECDP_MAGIC;
  refreshFusb302ReadOnly();

  gInfo.usbdp_grf_sts0 = rd32(gUsbdpGrf, 0x0000u);
  gInfo.usbdp_grf_sts1 = rd32(gUsbdpGrf, 0x0004u);

  gInfo.dp0_ver_num  = rd32(gDp0, 0x0000u);
  gInfo.dp0_ver_type = rd32(gDp0, 0x0004u);
  gInfo.dp0_id       = rd32(gDp0, 0x0008u);
  gInfo.dp0_cfg1     = rd32(gDp0, 0x0100u);
  gInfo.dp0_cctl     = rd32(gDp0, 0x0200u);

  gInfo.dsi0_version  = rd32(gDsi0, 0x0000u);
  gInfo.dsi0_mode_sts = rd32(gDsi0, 0x001cu);
  gInfo.dsi0_core_sts = rd32(gDsi0, 0x0020u);

  const uint32_t origTo = rd32(gDsi0, 0x0048u);
  wr32(gDsi0, 0x0048u, 0x00000258u);
  const uint32_t rbTo = rd32(gDsi0, 0x0048u);
  wr32(gDsi0, 0x0048u, origTo);
  gInfo.dsi0_latch_ok = (rbTo == 0x00000258u) ? 1u : 0u;

  gInfo.dcphy0_reg0 = rd32(gDcphy0, 0x0000u);
  gInfo.dcphy1_reg0 = rd32(gDcphy1, 0x0000u);

  gInfo.ready = (gInfo.dp0_id == 0x900116c3u && gInfo.dsi0_version != 0u && gInfo.fusb_dev_id != 0u) ? 1u : 0u;
  printf(kLogInit, gInfo.fusb_dev_id, gInfo.fusb_status0, gInfo.dp0_ver_num, gInfo.dp0_id,
         gInfo.dsi0_version, gInfo.dsi0_latch_ok, gInfo.usbdp_grf_sts0);
  return gInfo.ready != 0u;
}

int tcOpenClose(dev_t, int, int, struct proc *) { return 0; }
int tcRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) { IOLockUnlock(gLock); return 6; }
  char kbuf[640];
  size_t len = firefly_typecdp_format(kbuf, sizeof(kbuf) - 2u);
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

int tcWrite(dev_t, struct uio *uio, int) {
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
  firefly_cdev_sync_slot(17u);
  return 0;
}
int tcStop(void *, int) { return 0; }
int tcReset(int) { return 0; }
int tcSelect(dev_t, int, void *, struct proc *) { return 1; }
int tcMmap(dev_t, int64_t off, int prot) { if (gLock) { IOLockLock(gLock); (void)ensureInitLocked(); IOLockUnlock(gLock); } return firefly_cdev_mmap_slot(17u, off, prot); }
void tcStrategy(void *) {}

int tcIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }
  if (cmd == FIREFLY_TYPECDP_IOC_INFO) {
    refreshFusb302ReadOnly();
    gInfo.usbdp_grf_sts0 = rd32(gUsbdpGrf, 0x0000u);
    gInfo.dsi0_core_sts  = rd32(gDsi0, 0x0020u);
    *reinterpret_cast<FireflyTypecDpInfo *>(data) = gInfo;
    IOLockUnlock(gLock);
    return 0;
  }
  if (cmd == FIREFLY_TYPECDP_IOC_BENCH) {
    auto *req = reinterpret_cast<FireflyTypecDpBenchReq *>(data);
    uint32_t iters = req->iters ? req->iters : 16u;
    if (iters > 128u) iters = 128u;
    const uint64_t t0 = nowUs();
    uint32_t crc = 0x811c9dc5u;
    uint32_t ok = 0u;
    refreshFusb302ReadOnly();
    const uint32_t origTo = rd32(gDsi0, 0x0048u);
    for (uint32_t i = 0; i < iters; ++i) {
      const uint32_t pat = 0x00000100u + ((i & 0xffu) << 1);
      wr32(gDsi0, 0x0048u, pat);
      const uint32_t rb = rd32(gDsi0, 0x0048u);
      const uint32_t dpid = rd32(gDp0, 0x0008u);
      const uint32_t dc0 = rd32(gDcphy0, 0x0000u);
      if (rb == pat && dpid == 0x900116c3u) {
        crc = (crc ^ (dpid + rb + dc0 + gInfo.fusb_dev_id)) * 0x01000193u;
        ++ok;
      }
    }
    wr32(gDsi0, 0x0048u, origTo);
    uint64_t dt = nowUs() - t0;
    if (dt == 0ULL) dt = 1ULL;
    ++gInfo.total_runs;
    gInfo.last_bench_us = static_cast<uint32_t>(dt);
    req->completed    = ok;
    req->dp0_id       = gInfo.dp0_id;
    req->dsi0_version = gInfo.dsi0_version;
    req->fusb_dev_id  = gInfo.fusb_dev_id;
    req->elapsed_us   = gInfo.last_bench_us;
    req->crc32        = crc;
    IOLockUnlock(gLock);
    return (ok == iters) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gTypecDpCdevsw = {
  tcOpenClose, tcOpenClose, tcRead, tcWrite,
  tcIoctl, tcStop, tcReset, nullptr,
  tcSelect, tcMmap, tcStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_typecdp_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  int major = cdevsw_add(-1, &gTypecDpCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevName);
  }
}

extern "C" void firefly_typecdp_start(void) {
 if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_typecdp_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  int n = snprintf(buf, cap, kSysctlFmt,
      gInfo.ready, gInfo.fusb_dev_id, gInfo.fusb_status0, gInfo.dp0_ver_num, gInfo.dp0_id, gInfo.dp0_cfg1,
      gInfo.dsi0_version, gInfo.dsi0_latch_ok, gInfo.usbdp_grf_sts0,
      gInfo.dcphy0_reg0, gInfo.dcphy1_reg0, gInfo.total_runs, gInfo.last_bench_us);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

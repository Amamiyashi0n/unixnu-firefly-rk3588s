// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588BoardIo.cpp: Lazy Zero-g_io_map Board I/O Controller Hub (GPIO0..4, PWM11/14, I2C0/2/3/4/6/7, SPI2 RK806-1, WDT0, UART2)

#include "Rk3588BoardIo.h"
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

int rk3588_rk806_read(uint8_t reg, uint8_t *value);
int rk3588_rk806_buck_get_uv(unsigned n, uint32_t *microvolts);
int rk3588_rk860x_get_uv(unsigned bus, uint8_t address, uint32_t *microvolts, unsigned *id);
}

extern "C" size_t firefly_boardio_format(char *buf, size_t cap);

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
extern "C" void firefly_cdev_sync_slot(uint32_t slot);
extern "C" void firefly_sensors_set_fan_override(int32_t duty);
extern "C" int32_t firefly_sensors_get_fan_override(void);
extern "C" void firefly_dvfs_set_profile(int32_t profile);
extern "C" int32_t firefly_dvfs_get_profile(void);

namespace {

const char FF_KCONST kDevName[]   = "rkboardio";
const char FF_KCONST kLogInit[]   =
    "rk3588-boardio: gpio_ver=0x%08x i2c_mask=0x%x rk806=0x%04x pwm14_latch=%u wdt_ccvr=0x%08x uart2=0x%08x\n";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u gpio0_ver=0x%08x gpio_ext=[0x%08x,0x%08x,0x%08x,0x%08x,0x%08x] i2c_mask=0x%x "
    "rk806=0x%04x b1_mv=%u b0_uv=%u pwm14_latch=%u wdt_ccvr=0x%08x uart2_ucv=0x%08x runs=%u last_us=%u";

const uint64_t FF_KCONST kGpioPhys[5] = {
  0xfd8a0000ULL, 0xfec20000ULL, 0xfec30000ULL, 0xfec40000ULL, 0xfec50000ULL
};
const uint64_t FF_KCONST kI2cPhys[6] = {
  0xfd880000ULL, 0xfeaa0000ULL, 0xfeab0000ULL, 0xfeac0000ULL, 0xfec80000ULL, 0xfec90000ULL
};

constexpr uint64_t kCruPhys     = 0xfd7c0000ULL;
constexpr uint64_t kPmu1CruPhys = 0xfd7f0000ULL;
constexpr uint64_t kPwm2Phys    = 0xfebe0000ULL; /* Ch3 = PWM11 (+0x30) */
constexpr uint64_t kPwm3Phys    = 0xfebf0000ULL; /* Ch2 = PWM14 (+0x20) */
constexpr uint64_t kWdt0Phys    = 0xfeaf0000ULL;
constexpr uint64_t kUart2Phys   = 0xfeb50000ULL;

IOLock *gLock = nullptr;
volatile uint32_t *gCru     = nullptr;
volatile uint32_t *gPmu1Cru = nullptr;
volatile uint32_t *gGpio[5] = {};
volatile uint32_t *gI2c[6]  = {};
volatile uint32_t *gPwm2    = nullptr;
volatile uint32_t *gPwm3    = nullptr;
volatile uint32_t *gWdt0    = nullptr;
volatile uint32_t *gUart2   = nullptr;

FireflyBoardIoInfo gInfo = {};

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

void sampleLiveBoardTelemetry() {
  for (unsigned b = 0; b < 5u; ++b) {
    gInfo.gpio_ver_id[b]   = rd32(gGpio[b], 0x0078u);
    gInfo.gpio_ext_port[b] = rd32(gGpio[b], 0x0070u);
    gInfo.gpio_ddr[b]      = (rd32(gGpio[b], 0x0008u) & 0xffffu) | ((rd32(gGpio[b], 0x000cu) & 0xffffu) << 16);
  }
  gInfo.pwm11_period = rd32(gPwm2, 0x0034u);
  gInfo.pwm11_duty   = rd32(gPwm2, 0x0038u);
  gInfo.pwm14_period = rd32(gPwm3, 0x0024u);
  gInfo.pwm14_duty   = rd32(gPwm3, 0x0028u);

  uint32_t i2cMask = 0u;
  for (unsigned i = 0; i < 6u; ++i) {
    const uint32_t clkdiv = rd32(gI2c[i], 0x0004u);
    if (clkdiv != 0xffffffffu) i2cMask |= (1u << i);
  }
  gInfo.i2c_online_mask = i2cMask;

  uint8_t n5a = 0, v5b = 0;
  if (rk3588_rk806_read(0x5a, &n5a) == 0 && rk3588_rk806_read(0x5b, &v5b) == 0) {
    gInfo.rk806_chip_ver = (static_cast<uint32_t>(n5a) << 8) | v5b;
  }
  for (unsigned n = 1; n <= 10u; ++n) {
    uint32_t uv = 0;
    if (rk3588_rk806_buck_get_uv(n, &uv) == 0) gInfo.rk806_buck_mv[n - 1] = uv / 1000u;
  }
  unsigned dieId = 0;
  uint32_t uv0 = 0, uv1 = 0;
  if (rk3588_rk860x_get_uv(0, 0x42, &uv0, &dieId) == 0) gInfo.rk8602_b0_uv = uv0;
  if (rk3588_rk860x_get_uv(0, 0x43, &uv1, &dieId) == 0) gInfo.rk8603_b1_uv = uv1;

  gInfo.wdt0_cr   = rd32(gWdt0, 0x0000u);
  gInfo.wdt0_torr = rd32(gWdt0, 0x0004u);
  gInfo.wdt0_ccvr = rd32(gWdt0, 0x0008u);
  gInfo.uart2_ucv = rd32(gUart2, 0x00f8u);
  gInfo.uart2_cpr = rd32(gUart2, 0x00f4u);
}

bool ensureInitLocked() {
  if (gInfo.ready) return true;
  if (!gCru)     gCru     = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCruPhys, 0x1000, kIOMapInhibitCache));
  if (!gPmu1Cru) gPmu1Cru = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmu1CruPhys, 0x1000, kIOMapInhibitCache));
  for (unsigned b = 0; b < 5u; ++b) {
    if (!gGpio[b]) gGpio[b] = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kGpioPhys[b], 0x1000, kIOMapInhibitCache));
  }
  for (unsigned i = 0; i < 6u; ++i) {
    if (!gI2c[i]) gI2c[i] = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kI2cPhys[i], 0x1000, kIOMapInhibitCache));
  }
  if (!gPwm2)  gPwm2  = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPwm2Phys, 0x1000, kIOMapInhibitCache));
  if (!gPwm3)  gPwm3  = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPwm3Phys, 0x1000, kIOMapInhibitCache));
  if (!gWdt0)  gWdt0  = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kWdt0Phys, 0x1000, kIOMapInhibitCache));
  if (!gUart2) gUart2 = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kUart2Phys, 0x1000, kIOMapInhibitCache));
  if (!gCru || !gPmu1Cru || !gPwm2 || !gPwm3 || !gWdt0 || !gUart2) return false;
  for (unsigned b = 0; b < 5u; ++b) if (!gGpio[b]) return false;
  for (unsigned i = 0; i < 6u; ++i) if (!gI2c[i]) return false;

  // Ungate GPIO0 (PMU1CRU 0x814 bits 5..6) & I2C0 (PMU1CRU 0x808 bits 7..8)
  wr32(gPmu1Cru, 0x0814u, 0x0060u << 16);
  wr32(gPmu1Cru, 0x0808u, 0x0180u << 16);
  // Ungate GPIO1..4 (CRU 0x840 bits 14..15, 0x844 bits 0..5)
  wr32(gCru, 0x0840u, 0xc000u << 16);
  wr32(gCru, 0x0844u, 0x003fu << 16);
  // Ungate I2C1..8 (0x828 bits 8..15, 0x82c bits 0..7), SPI2 (0x838 bits 8,13), WDT0 & PWM2/3 (0x83c bits 0..1, 6..11)
  wr32(gCru, 0x0828u, 0xff00u << 16);
  wr32(gCru, 0x082cu, 0x00ffu << 16);
  wr32(gCru, 0x0838u, 0x2100u << 16);
  wr32(gCru, 0x083cu, 0x0fc3u << 16);
  // Deassert PWM3 & spare I2C3/4/6/7 resets ONLY if asserted (never reset live I2C0/2, SPI2, WDT0, or PWM2 fan!)
  if (rd32(gCru, 0x0a3cu) & 0x0600u) wr32(gCru, 0x0a3cu, 0x0600u << 16);
  if (rd32(gCru, 0x0a28u) & 0xf000u) wr32(gCru, 0x0a28u, 0xf000u << 16);
  if (rd32(gCru, 0x0a2cu) & 0x003cu) wr32(gCru, 0x0a2cu, 0x003cu << 16);
  IODelay(20);

  // Non-destructive PWM14 (pwm3 ch2 @ +0x20) period/duty register latch test (PWM_ENABLE kept off)
  const uint32_t origP = rd32(gPwm3, 0x0024u);
  const uint32_t origD = rd32(gPwm3, 0x0028u);
  wr32(gPwm3, 0x0024u, 2400u);
  wr32(gPwm3, 0x0028u, 1200u);
  gInfo.pwm14_latch_ok = (rd32(gPwm3, 0x0024u) == 2400u && rd32(gPwm3, 0x0028u) == 1200u) ? 1u : 0u;
  wr32(gPwm3, 0x0024u, origP ? origP : 2400u);
  wr32(gPwm3, 0x0028u, origD ? origD : 1200u);

  gInfo.magic = FIREFLY_BOARDIO_MAGIC;
  sampleLiveBoardTelemetry();

  gInfo.ready = (gInfo.gpio_ver_id[0] == 0x0101157cu && gInfo.gpio_ver_id[4] == 0x0101157cu &&
                 gInfo.i2c_online_mask == 0x3fu && gInfo.rk806_chip_ver != 0u && gInfo.pwm14_latch_ok != 0u) ? 1u : 0u;
  printf(kLogInit, gInfo.gpio_ver_id[0], gInfo.i2c_online_mask, gInfo.rk806_chip_ver,
         gInfo.pwm14_latch_ok, gInfo.wdt0_ccvr, gInfo.uart2_ucv);
  return gInfo.ready != 0u;
}

int biOpenClose(dev_t, int, int, struct proc *) { return 0; }
int biRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) { IOLockUnlock(gLock); return 6; }
  char kbuf[640];
  size_t len = firefly_boardio_format(kbuf, sizeof(kbuf) - 2u);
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

int biWrite(dev_t, struct uio *uio, int) {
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
  firefly_cdev_sync_slot(19u);
  return 0;
}
int biStop(void *, int) { return 0; }
int biReset(int) { return 0; }
int biSelect(dev_t, int, void *, struct proc *) { return 1; }
int biMmap(dev_t, int64_t off, int prot) { if (gLock) { IOLockLock(gLock); (void)ensureInitLocked(); IOLockUnlock(gLock); } return firefly_cdev_mmap_slot(19u, off, prot); }
void biStrategy(void *) {}

int biIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }
  if (cmd == FIREFLY_BOARDIO_IOC_INFO) {
    sampleLiveBoardTelemetry();
    *reinterpret_cast<FireflyBoardIoInfo *>(data) = gInfo;
    IOLockUnlock(gLock);
    return 0;
  }
  if (cmd == FIREFLY_BOARDIO_IOC_SET_FAN) {
    const int32_t duty = *reinterpret_cast<const int32_t *>(data);
    firefly_sensors_set_fan_override(duty);
    IOLockUnlock(gLock);
    return 0;
  }
  if (cmd == FIREFLY_BOARDIO_IOC_GET_FAN) {
    *reinterpret_cast<int32_t *>(data) = firefly_sensors_get_fan_override();
    IOLockUnlock(gLock);
    return 0;
  }
  if (cmd == FIREFLY_BOARDIO_IOC_SET_POWER_PROFILE) {
    const int32_t prof = *reinterpret_cast<const int32_t *>(data);
    firefly_dvfs_set_profile(prof);
    IOLockUnlock(gLock);
    return 0;
  }
  if (cmd == FIREFLY_BOARDIO_IOC_GET_POWER_PROFILE) {
    *reinterpret_cast<int32_t *>(data) = firefly_dvfs_get_profile();
    IOLockUnlock(gLock);
    return 0;
  }
  if (cmd == FIREFLY_BOARDIO_IOC_BENCH) {
    auto *req = reinterpret_cast<FireflyBoardIoBenchReq *>(data);
    uint32_t iters = req->iters ? req->iters : 16u;
    if (iters > 128u) iters = 128u;
    const uint64_t t0 = nowUs();
    uint32_t crc = 0x811c9dc5u;
    uint32_t gpioOk = 0u, i2cOk = 0u, pmicOk = 0u, pwmOk = 0u;
    sampleLiveBoardTelemetry();
    for (unsigned n = 0; n < 10u; ++n) {
      if (gInfo.rk806_buck_mv[n] > 0u) ++pmicOk;
    }
    const uint32_t origP = rd32(gPwm3, 0x0024u);
    for (uint32_t it = 0; it < iters; ++it) {
      gpioOk = 0u;
      for (unsigned b = 0; b < 5u; ++b) {
        const uint32_t v = rd32(gGpio[b], 0x0078u);
        const uint32_t ext = rd32(gGpio[b], 0x0070u);
        if (v == 0x0101157cu) ++gpioOk;
        crc = (crc ^ (v + ext + b)) * 0x01000193u;
      }
      i2cOk = 0u;
      for (unsigned i = 0; i < 6u; ++i) {
        const uint32_t div = rd32(gI2c[i], 0x0004u);
        if (div != 0xffffffffu) ++i2cOk;
        crc = (crc ^ (div + i)) * 0x01000193u;
      }
      const uint32_t pat = 1000u + it * 24u;
      wr32(gPwm3, 0x0024u, pat);
      if (rd32(gPwm3, 0x0024u) == pat) pwmOk = 1u;
    }
    wr32(gPwm3, 0x0024u, origP ? origP : 2400u);
    uint64_t dt = nowUs() - t0;
    if (dt == 0ULL) dt = 1ULL;
    ++gInfo.total_runs;
    gInfo.last_bench_us = static_cast<uint32_t>(dt);
    req->gpio_banks_ok = gpioOk;
    req->i2c_buses_ok  = i2cOk;
    req->pmic_rails_ok = pmicOk;
    req->pwm_latch_ok  = pwmOk;
    req->elapsed_us    = gInfo.last_bench_us;
    req->crc32         = crc;
    IOLockUnlock(gLock);
    return (gpioOk == 5u && i2cOk == 6u && pmicOk == 10u && pwmOk == 1u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gBoardIoCdevsw = {
  biOpenClose, biOpenClose, biRead, biWrite,
  biIoctl, biStop, biReset, nullptr,
  biSelect, biMmap, biStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_boardio_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  int major = cdevsw_add(-1, &gBoardIoCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevName);
  }
}

extern "C" void firefly_boardio_start(void) {
 if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_boardio_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  int n = snprintf(buf, cap, kSysctlFmt,
      gInfo.ready, gInfo.gpio_ver_id[0],
      gInfo.gpio_ext_port[0], gInfo.gpio_ext_port[1], gInfo.gpio_ext_port[2],
      gInfo.gpio_ext_port[3], gInfo.gpio_ext_port[4],
      gInfo.i2c_online_mask, gInfo.rk806_chip_ver, gInfo.rk806_buck_mv[0], gInfo.rk8602_b0_uv,
      gInfo.pwm14_latch_ok, gInfo.wdt0_ccvr, gInfo.uart2_ucv, gInfo.total_runs, gInfo.last_bench_us);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

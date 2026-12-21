// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588PhpAudPwr64.cpp: Probe 272 35th /dev/rk* Kernel Driver (64-Bit Dual-Arena 35/35 Matrix)

#include "Rk3588PhpAudPwr64.h"
#include "../Rk3588NocQos/Rk3588NocQos.h"

#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <kern/clock.h>
#include <kern/task.h>
#include <string.h>

#define FF_KCONST __attribute__((section("__DATA_CONST,__const")))
#define FF_NOINLINE __attribute__((noinline))
#define LOC(m, off) ((static_cast<uint32_t>(m) << 28) | static_cast<uint32_t>(off))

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
int rk3588_scmi_call(uint8_t protocol, uint8_t message, const uint32_t *tx, unsigned tx_words,
                     uint32_t *rx, unsigned rx_capacity, unsigned *rx_words, int32_t *status);
}

namespace {

const char FF_KCONST kDevPhpAud64[] = "rkphpaud64";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u php=%u/6(0x%x,0x%x,0x%x,0x%x) aud=%u/12(0x%x,0x%x,0x%x,0x%x) "
    "mix=%u/6(%u,%u,0x%x,0x%x) cdev64=%u(%u,0x%llx,0x%x) wr=%llu runs=%u us=%u";

enum MapWin : uint8_t {
  kWinPhpGrf = 0u,
  kWinCruPmu = 1u,
  kWinVoAud  = 2u,
  kWinPhpHi  = 3u,
  kWinPerip  = 4u,
  kWinCount  = 5u
};

struct WinSpec {
  uint16_t base64k;
  uint16_t pages4k;
};

const WinSpec FF_KCONST kWinSpecs[kWinCount] = {
  { 0xfd5bu, 0x015u },
  { 0xfd7cu, 0x119u },
  { 0xfddbu, 0x041u },
  { 0xfe1cu, 0x2b1u },
  { 0xfeaau, 0x221u }
};

const uint32_t FF_KCONST kAudLocs[FIREFLY_PHPAUD64_AUDIO_COUNT] = {
  LOC(kWinVoAud,  0x000000u),
  LOC(kWinPhpHi,  0x2b0008u),
  LOC(kWinVoAud,  0x040008u),
  LOC(kWinPerip,  0x140034u),
  LOC(kWinPerip,  0x150024u),
  LOC(kWinPerip,  0x08002cu),
  LOC(kWinCruPmu, 0x0c0004u),
  LOC(kWinPerip,  0x000004u),
  LOC(kWinPerip,  0x010004u),
  LOC(kWinPerip,  0x020004u),
  LOC(kWinPerip,  0x1e0004u),
  LOC(kWinPerip,  0x1f0004u)
};

struct GateWord {
  uint16_t woff;
  uint16_t mask;
};

const GateWord FF_KCONST kCruUngate[] = {
  { 0xc202u, 0x0180u }, { 0x2200u, 0xffffu }, { 0x2280u, 0x0024u },
  { 0x0207u, 0x07f3u }, { 0x020au, 0xff00u }, { 0x020bu, 0xffffu },
  { 0x020cu, 0x0003u }, { 0x020eu, 0x2100u }, { 0x020fu, 0x0fc3u },
  { 0x0212u, 0x3e44u }, { 0x0220u, 0xffffu }, { 0x0221u, 0x0840u },
  { 0x0222u, 0x0021u }, { 0x0225u, 0x0491u }, { 0x022bu, 0xffffu },
  { 0x022cu, 0xffffu }, { 0x0237u, 0xffffu }, { 0x0238u, 0x0154u },
  { 0x0239u, 0x007cu }, { 0x023bu, 0xffffu }, { 0x023eu, 0x13c0u }
};

const GateWord FF_KCONST kCruDeassert[] = {
  { 0x0287u, 0x07f3u }, { 0x028au, 0xf000u }, { 0x028bu, 0x403cu },
  { 0x028cu, 0x0003u }, { 0x028fu, 0x0600u }, { 0x0292u, 0x0e00u },
  { 0x02a5u, 0x0080u }, { 0x02b9u, 0x0044u }, { 0x02bau, 0x0044u },
  { 0x02beu, 0x13c0u }
};

IOLock            *gLock            = nullptr;
volatile uint32_t *gWins[kWinCount] = {};
FireflyPhpAud64Info gInfo           = {};

inline void dsb() { __asm__ volatile("dsb sy" ::: "memory"); }
FF_NOINLINE uint32_t rdLoc(uint32_t loc) {
  return gWins[loc >> 28][(loc & 0x0fffffffu) >> 2];
}
FF_NOINLINE void wrCruW(uint32_t woff, uint32_t v) {
  gWins[kWinCruPmu][woff] = v;
  dsb();
}

inline uint32_t fnvStep(uint32_t h, uint32_t v) {
  return (h ^ v) * 0x01000193u;
}

FF_NOINLINE uint32_t auditHardwareLocked() {
  for (unsigned i = 0u; i < kWinCount; ++i) {
    if (!gWins[i]) {
      IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(
          static_cast<IOPhysicalAddress>(kWinSpecs[i].base64k) << 16,
          static_cast<IOByteCount>(kWinSpecs[i].pages4k) << 12, kIODirectionInOut);
      if (!md) return 0u;
      IOMemoryMap *m = md->createMappingInTask(kernel_task, 0, kIOMapAnywhere | kIOMapInhibitCache);
      if (!m) { md->release(); return 0u; }
      gWins[i] = reinterpret_cast<volatile uint32_t *>(m->getVirtualAddress());
    }
  }

  volatile uint32_t *cp = gWins[kWinCruPmu];
  if (cp[0x11814cu >> 2] & 0x6000u) { wrCruW(0x11814cu >> 2, 0x6000u << 16); IODelay(25); }
  if (cp[0x118150u >> 2] & 0x38beu) { wrCruW(0x118150u >> 2, 0x38beu << 16); IODelay(35); }
  const uint32_t idle0 = cp[0x118120u >> 2];
  if (idle0 & 0xe000u)    { wrCruW(0x11810cu >> 2, 0xe000u << 16); IODelay(20); }
  if (idle0 & (1u << 17)) { wrCruW(0x118110u >> 2, 2u << 16);      IODelay(20); }

  const uint32_t scmiMask = (1u << 9) | (1u << 10) | (1u << 11) | (1u << 12) | (1u << 23);
  for (uint32_t cid = 9u; cid <= 23u; ++cid) {
    if ((scmiMask >> cid) & 1u) {
      uint32_t tx[2] = { cid, 1u };
      unsigned rxw = 0u;
      int32_t st = 0;
      (void)rk3588_scmi_call(0x14u, 0x07u, tx, 2u, nullptr, 0u, &rxw, &st);
    }
  }
  for (unsigned i = 0u; i < sizeof(kCruUngate) / sizeof(kCruUngate[0]); ++i) {
    wrCruW(kCruUngate[i].woff, static_cast<uint32_t>(kCruUngate[i].mask) << 16);
  }
  for (unsigned i = 0u; i < sizeof(kCruDeassert) / sizeof(kCruDeassert[0]); ++i) {
    const uint32_t w = kCruDeassert[i].woff, m = kCruDeassert[i].mask;
    if (cp[w] & m) wrCruW(w, m << 16);
  }
  IODelay(15);

  uint32_t crc = 0x811c9dc5u, phpOk = 0u, phpMask = 0u;
  gInfo.php_id[0]  = rdLoc(LOC(kWinPhpHi,  0x000110u));
  gInfo.php_aux[0] = rdLoc(LOC(kWinPhpHi,  0x000120u));
  gInfo.php_id[1]  = rdLoc(LOC(kWinPhpHi,  0x050010u));
  gInfo.php_aux[1] = rdLoc(LOC(kWinPhpHi,  0x050000u));
  gInfo.php_id[2]  = rdLoc(LOC(kWinPhpHi,  0x10006cu));
  gInfo.php_aux[2] = rdLoc(LOC(kWinPhpHi,  0x100070u));
  gInfo.php_id[3]  = rdLoc(LOC(kWinPhpHi,  0x120500u));
  gInfo.php_aux[3] = rdLoc(LOC(kWinPhpHi,  0x120840u));
  gInfo.php_id[4]  = rdLoc(LOC(kWinPhpGrf, 0x00c000u));
  gInfo.php_aux[4] = rdLoc(LOC(kWinPhpGrf, 0x000000u));
  gInfo.php_id[5]  = rdLoc(LOC(kWinPhpGrf, 0x014000u));
  gInfo.php_aux[5] = rdLoc(LOC(kWinPhpGrf, 0x00001cu));
  for (uint32_t i = 0u; i < 6u; ++i) {
    const uint32_t idv = gInfo.php_id[i];
    if (idv != 0xffffffffu && (i >= 4u || idv != 0u)) { ++phpOk; phpMask |= (1u << i); }
    crc = fnvStep(crc, idv ^ gInfo.php_aux[i]);
  }
  gInfo.php_ok = phpOk;
  gInfo.php_mask = phpMask;

  uint32_t audOk = 0u, audMask = 0u;
  for (uint32_t i = 0u; i < FIREFLY_PHPAUD64_AUDIO_COUNT; ++i) {
    const uint32_t rv = rdLoc(kAudLocs[i]);
    gInfo.audio_io_reg[i] = rv;
    if (rv != 0xffffffffu) { ++audOk; audMask |= (1u << i); }
    crc = fnvStep(crc, rv + i);
  }
  gInfo.audio_io_ok   = audOk;
  gInfo.audio_io_mask = audMask;
  gInfo.spdif_chnlr0  = rdLoc(LOC(kWinVoAud, 0x0000c0u));
  gInfo.i2s0_txcr     = rdLoc(LOC(kWinPhpHi, 0x2b0000u));
  gInfo.i2s5_txcr     = rdLoc(LOC(kWinVoAud, 0x040000u));

  gInfo.tsadc_auto_con  = rdLoc(LOC(kWinPerip,  0x160004u));
  gInfo.tsadc_code0     = rdLoc(LOC(kWinPerip,  0x16002cu)) & 0x1ffu;
  gInfo.saradc_data0    = rdLoc(LOC(kWinPerip,  0x170120u)) & 0xfffu;
  gInfo.otpc_sbpi_ctrl  = rdLoc(LOC(kWinPerip,  0x220004u));
  gInfo.trng_version    = rdLoc(LOC(kWinPhpHi,  0x1b80f0u));
  gInfo.cru_mode_con0   = rdLoc(LOC(kWinCruPmu, 0x000280u));
  gInfo.pmu_bisr_status = rdLoc(LOC(kWinCruPmu, 0x118290u));
  gInfo.pmu_pwr_status  = rdLoc(LOC(kWinCruPmu, 0x118180u));

  const uint32_t mixMask =
      (gInfo.tsadc_auto_con != 0xffffffffu ? 1u : 0u) |
      (rdLoc(LOC(kWinPerip, 0x170004u)) != 0xffffffffu ? 2u : 0u) |
      (gInfo.otpc_sbpi_ctrl != 0xffffffffu ? 4u : 0u) |
      (gInfo.trng_version == 0x46bcu ? 8u : 0u) |
      (gInfo.cru_mode_con0 != 0xffffffffu ? 16u : 0u) |
      ((gInfo.pmu_pwr_status != 0xffffffffu && (gInfo.pmu_bisr_status & 0x1fu) == 0x1fu) ? 32u : 0u);
  uint32_t mixOk = 0u;
  for (uint32_t b = 0u; b < 6u; ++b) mixOk += (mixMask >> b) & 1u;
  gInfo.analog_sec_ok   = mixOk;
  gInfo.analog_sec_mask = mixMask;
  crc = fnvStep(crc, gInfo.tsadc_code0 ^ gInfo.trng_version ^ gInfo.pmu_bisr_status);

  gInfo.cdev_slot_count   = FIREFLY_CDEV_SLOT_COUNT;
  gInfo.cdev_slot_id      = FIREFLY_CDEV_SLOT_PHPAUD64;
  gInfo.cdev_slot_phys    = firefly_cdev_slot_phys(FIREFLY_CDEV_SLOT_PHPAUD64);
  gInfo.cdev_arena0_phys  = FIREFLY_CDEV_MMAP_PHYS_BASE;
  gInfo.cdev_arena1_phys  = FIREFLY_CDEV_MMAP_PHYS_EXT;
  gInfo.cdev_summary_phys = FIREFLY_CDEV_SUMMARY_PHYS;
  gInfo.cdev_full64_mask  = FIREFLY_CDEV_FULL_MASK_U64;
  gInfo.magic             = FIREFLY_PHPAUD64_MAGIC;
  gInfo.ready             = (phpOk == 6u && audOk == 12u && mixOk == 6u) ? 1u : 0u;
  return crc;
}

FF_NOINLINE size_t formatPhpAud64Locked(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  const int n = snprintf(
      buf, cap, kSysctlFmt,
      gInfo.ready,
      gInfo.php_ok, gInfo.php_id[0], gInfo.php_id[1], gInfo.php_id[2], gInfo.php_id[3],
      gInfo.audio_io_ok, gInfo.audio_io_reg[0], gInfo.audio_io_reg[1], gInfo.audio_io_reg[2], gInfo.audio_io_reg[5],
      gInfo.analog_sec_ok, gInfo.tsadc_code0, gInfo.saradc_data0, gInfo.trng_version, gInfo.pmu_bisr_status,
      gInfo.cdev_slot_count, gInfo.cdev_slot_id,
      static_cast<unsigned long long>(gInfo.cdev_full64_mask),
      gInfo.cdev_slot_phys,
      static_cast<unsigned long long>(gInfo.total_writes),
      gInfo.total_runs, gInfo.last_bench_us);
  return (n <= 0) ? 0u : ((static_cast<size_t>(n) < cap) ? static_cast<size_t>(n) : (cap - 1u));
}


int paRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  char kbuf[320];
  IOLockLock(gLock);
  if (!gInfo.ready) (void)auditHardwareLocked();
  size_t len = formatPhpAud64Locked(kbuf, sizeof(kbuf) - 2u);
  IOLockUnlock(gLock);
  kbuf[len++] = 0x0a;
  kbuf[len] = 0;
  const off_t off = uio_offset(uio);
  const user_ssize_t resid = uio_resid(uio);
  if (off < 0 || static_cast<size_t>(off) >= len || resid <= 0) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  return uiomove(kbuf + off, (static_cast<size_t>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail), uio);
}

int paWrite(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 8192) return 22;
  char sink[64];
  while (resid > 0) {
    const int step = (resid > 64) ? 64 : static_cast<int>(resid);
    if (int err = uiomove(sink, step, uio)) return err;
    resid -= step;
  }
  IOLockLock(gLock);
  ++gInfo.total_writes;
  (void)auditHardwareLocked();
  IOLockUnlock(gLock);
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_PHPAUD64);
  return 0;
}

int paIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gLock || !data) return 22;
  IOLockLock(gLock);
  int ret = 25;
  if (cmd == FIREFLY_PHPAUD64_IOC_INFO) {
    (void)auditHardwareLocked();
    memcpy(data, &gInfo, sizeof(FireflyPhpAud64Info));
    ret = 0;
  } else if (cmd == FIREFLY_PHPAUD64_IOC_AUDIT_BENCH) {
    auto *req = reinterpret_cast<FireflyPhpAud64BenchReq *>(data);
    uint32_t iters = req->iters ? req->iters : 4u;
    if (iters > 32u) iters = 32u;
    uint64_t ns0 = 0, ns1 = 0;
    absolutetime_to_nanoseconds(mach_absolute_time(), &ns0);
    uint32_t crc = 0x811c9dc5u;
    for (uint32_t it = 0u; it < iters; ++it) crc = fnvStep(crc, auditHardwareLocked() + it);
    absolutetime_to_nanoseconds(mach_absolute_time(), &ns1);
    const uint32_t dt = (ns1 > ns0 + 1000ULL) ? static_cast<uint32_t>((ns1 - ns0) / 1000ULL) : 1u;
    ++gInfo.total_runs;
    gInfo.last_bench_us   = dt;
    gInfo.last_crc32      = crc;
    req->php_ok           = gInfo.php_ok;
    req->audio_io_ok      = gInfo.audio_io_ok;
    req->analog_sec_ok    = gInfo.analog_sec_ok;
    req->cdev_slot_count  = gInfo.cdev_slot_count;
    req->cdev_full64_mask = gInfo.cdev_full64_mask;
    req->elapsed_us       = dt;
    req->crc32            = crc;
    ret = (gInfo.ready == 1u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  if (ret != 25) firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_PHPAUD64);
  return ret;
}

} // namespace

extern "C" int firefly_phpaud64_cdev_mmap(dev_t, int64_t off, int prot) {
  return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_PHPAUD64, off, prot);
}

extern "C" int firefly_phpaud64_cdev_read(dev_t dev, struct uio *uio, int ioflag) {
  return paRead(dev, uio, ioflag);
}

extern "C" int firefly_phpaud64_cdev_write(dev_t dev, struct uio *uio, int ioflag) {
  return paWrite(dev, uio, ioflag);
}

extern "C" int firefly_phpaud64_cdev_ioctl(dev_t dev, unsigned long cmd, char *data, int fflag, struct proc *p) {
  return paIoctl(dev, cmd, data, fflag, p);
}

extern "C" void firefly_phpaud64_attach_minor(int major) {
  if (!gLock) gLock = IOLockAlloc();
  if (major >= 0) (void)devfs_make_node((major << 24) | 1, 0, 0, 0, 0666, kDevPhpAud64);
}

extern "C" void firefly_phpaud64_register_dev(void) {
  if (!gLock) gLock = IOLockAlloc();
}

extern "C" void firefly_phpaud64_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_phpaud64_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    const size_t len = formatPhpAud64Locked(buf, cap);
    IOLockUnlock(gLock);
    return len;
  }
  return formatPhpAud64Locked(buf, cap);
}

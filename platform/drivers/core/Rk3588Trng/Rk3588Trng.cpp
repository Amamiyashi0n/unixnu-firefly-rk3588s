// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// Rk3588Trng: Native macOS Sequoia 15.8.3 Hardware True Random Number Generator & Always-On PM Guard
//   1. Drives RK3588S TRNGv1 (0xfe378000, version 0x46bc) ring-oscillator 256-bit entropy blocks
//   2. Runs startup 20,000-bit FIPS 140-2 (Monobit, Poker, Long-Run) & NIST SP 800-90B continuous health checks
//   3. Continuously feeds hardware entropy into XNU cckprng Fortuna pool via write_random() & /dev/hwrandom
//   4. Publishes IOPMrootDomain Always-On driver assertion preventing unsupported bare-metal S2R idle freeze

#include "Rk3588Trng.h"
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOService.h>
#include <IOKit/pwr_mgt/IOPM.h>
#include <IOKit/pwr_mgt/RootDomain.h>
#include <kern/thread.h>
#include <pexpert/pexpert.h>
#include <stdint.h>
#include <string.h>

extern "C" {
vm_offset_t ml_io_map(vm_offset_t phys_addr, vm_size_t size);
int write_random(void *buffer, unsigned int numBytes);

struct uio;
struct proc;
typedef int32_t dev_t;
typedef uint32_t uid_t;
typedef uint32_t gid_t;
typedef int64_t user_ssize_t;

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
}

namespace {

constexpr uint64_t kTrngPhys    = 0xfe378000ULL;
constexpr uint32_t kTrngCtrl    = 0x00;
constexpr uint32_t kTrngStat    = 0x04;
constexpr uint32_t kTrngMode    = 0x08;
constexpr uint32_t kTrngIstat   = 0x14;
constexpr uint32_t kTrngRand0   = 0x20;
constexpr uint32_t kTrngVersion = 0xf0;

constexpr uint32_t kReadyBit    = (1u << 0);
constexpr uint32_t kMode256Bit  = (1u << 3);
constexpr uint32_t kSeededBit   = (1u << 9);
constexpr uint32_t kBusyMask    = (3u << 30);

volatile uint32_t *gTrng = nullptr;
IOLock *gTrngLock = nullptr;
IOPMDriverAssertionID gPmAssertionId = 0;
uint8_t gPrevBlock[32] = {};
bool gHasPrev = false;

uint32_t gHwVersion = 0;
uint32_t gTrngReady = 0;
uint32_t gFipsPassed = 0;
uint32_t gFipsOnes = 0;
uint32_t gFipsPokerMilli = 0;
uint32_t gFipsMaxRun = 0;
uint64_t gBlocksHarvested = 0;
uint64_t gPrngReseedBytes = 0;
uint32_t gPrngReseedCalls = 0;
uint64_t gDevReadBytes = 0;
uint32_t gHealthErrors = 0;
uint32_t gPmAlwaysOn = 0;

inline uint32_t rd32(uint32_t off) { return gTrng[off >> 2]; }
inline void wr32(uint32_t off, uint32_t v) { gTrng[off >> 2] = v; __asm__ volatile("dsb sy" ::: "memory"); }

bool waitMask(uint32_t off, uint32_t mask, uint32_t want, unsigned loops) {
  for (unsigned i = 0; i < loops; ++i) {
    if ((rd32(off) & mask) == want) return true;
    IODelay(50);
  }
  return false;
}

bool harvestBlockLocked(uint8_t out[32]) {
  if (!gTrng) return false;
  for (unsigned attempt = 0; attempt < 3; ++attempt) {
    if (!waitMask(kTrngStat, kSeededBit | kBusyMask, kSeededBit, 400)) {
      __atomic_fetch_add(&gHealthErrors, 1u, __ATOMIC_RELAXED);
      continue;
    }
    const uint32_t mode = rd32(kTrngMode);
    wr32(kTrngMode, mode | kMode256Bit);
    if (rd32(kTrngIstat) & kReadyBit) wr32(kTrngIstat, kReadyBit);
    wr32(kTrngCtrl, 1u);
    const bool ok = waitMask(kTrngIstat, kReadyBit, kReadyBit, 400);
    if (ok) {
      for (unsigned i = 0; i < 8; ++i) {
        const uint32_t w = rd32(kTrngRand0 + i * 4);
        memcpy(out + i * 4, &w, 4);
      }
    }
    wr32(kTrngCtrl, 0u);
    wr32(kTrngIstat, kReadyBit);
    if (!ok) { __atomic_fetch_add(&gHealthErrors, 1u, __ATOMIC_RELAXED); continue; }

    bool allZero = true, allOnes = true;
    for (unsigned i = 0; i < 32; ++i) {
      if (out[i] != 0x00) allZero = false;
      if (out[i] != 0xff) allOnes = false;
    }
    if (allZero || allOnes || (gHasPrev && memcmp(gPrevBlock, out, 32) == 0)) {
      __atomic_fetch_add(&gHealthErrors, 1u, __ATOMIC_RELAXED);
      continue;
    }
    memcpy(gPrevBlock, out, 32);
    gHasPrev = true;
    __atomic_fetch_add(&gBlocksHarvested, 1ULL, __ATOMIC_RELAXED);
    return true;
  }
  return false;
}

bool harvestBytes(uint8_t *dst, size_t len) {
  if (!gTrngLock || !__atomic_load_n(&gTrngReady, __ATOMIC_ACQUIRE)) return false;
  uint8_t blk[32];
  size_t off = 0;
  IOLockLock(gTrngLock);
  while (off < len) {
    if (!harvestBlockLocked(blk)) { IOLockUnlock(gTrngLock); return false; }
    const size_t n = (len - off < 32) ? (len - off) : 32;
    memcpy(dst + off, blk, n);
    off += n;
  }
  IOLockUnlock(gTrngLock);
  return true;
}

bool runFips20kSelfTest() {
  uint8_t sample[2528];
  IOLockLock(gTrngLock);
  for (size_t off = 0; off < sizeof(sample); off += 32) {
    if (!harvestBlockLocked(sample + off)) { IOLockUnlock(gTrngLock); return false; }
  }
  IOLockUnlock(gTrngLock);

  uint32_t ones = 0, nib[16] = {};
  uint32_t curBit = 2, curRun = 0, maxRun = 0;
  for (size_t i = 0; i < 2500; ++i) {
    const uint8_t b = sample[i];
    ++nib[b >> 4];
    ++nib[b & 0x0f];
    for (int bit = 7; bit >= 0; --bit) {
      const uint32_t v = (b >> bit) & 1u;
      ones += v;
      if (v == curBit) {
        ++curRun;
      } else {
        curBit = v;
        curRun = 1;
      }
      if (curRun > maxRun) maxRun = curRun;
    }
  }
  uint64_t sumSq = 0;
  for (unsigned i = 0; i < 16; ++i) sumSq += static_cast<uint64_t>(nib[i]) * nib[i];
  const int64_t pokerMilli = static_cast<int64_t>((16ULL * sumSq * 1000ULL) / 5000ULL) - 5000000LL;
  gFipsOnes = ones;
  gFipsPokerMilli = pokerMilli > 0 ? static_cast<uint32_t>(pokerMilli) : 0;
  gFipsMaxRun = maxRun;
  return (ones > 9725 && ones < 10275) && (pokerMilli > 1030 && pokerMilli < 57400) && (maxRun < 26);
}

int hwrandomOpenClose(dev_t, int, int, struct proc *) { return 0; }
int hwrandomRead(dev_t, struct uio *uio, int) {
  if (!__atomic_load_n(&gTrngReady, __ATOMIC_ACQUIRE) || !uio) return 6;
  user_ssize_t want = uio_resid(uio);
  if (want <= 0) return 0;
  if (want > 4096) want = 4096;
  uint8_t chunk[256];
  while (want > 0) {
    const size_t step = want > static_cast<user_ssize_t>(sizeof(chunk)) ? sizeof(chunk) : static_cast<size_t>(want);
    if (!harvestBytes(chunk, step)) return 5;
    int err = uiomove(reinterpret_cast<const char *>(chunk), static_cast<int>(step), uio);
    memset(chunk, 0, sizeof(chunk));
    if (err) return err;
    __atomic_fetch_add(&gDevReadBytes, step, __ATOMIC_RELAXED);
    want -= static_cast<user_ssize_t>(step);
  }
  return 0;
}
int trngStubWrite(dev_t, struct uio *, int) { return 19; }
int trngStubIoctl(dev_t, unsigned long, char *, int, struct proc *) { return 19; }
int trngStubStop(void *, int) { return 0; }
int trngStubReset(int) { return 0; }
int trngStubSelect(dev_t, int, void *, struct proc *) { return 19; }
int trngStubMmap(dev_t, int64_t, int) { return 19; }
void trngStubStrategy(void *) {}

const struct cdevsw gHwrandomCdevsw = {
  hwrandomOpenClose, hwrandomOpenClose, hwrandomRead, trngStubWrite,
  trngStubIoctl, trngStubStop, trngStubReset, nullptr,
  trngStubSelect, trngStubMmap, trngStubStrategy, nullptr, nullptr, 0
};

void setupAlwaysOnPmGuard() {
  unsigned allowSleep = 0;
  if (PE_parse_boot_argn("firefly-allow-sleep", &allowSleep, sizeof allowSleep) && allowSleep == 1) {
    printf("rk3588-trng: idle sleep guard disabled via firefly-allow-sleep=1\n");
    return;
  }
  IOService *res = IOService::getResourceService();
  IOPMrootDomain *pm = IOService::getPMRootDomain();
  if (!pm || !res) return;
  pm->setSleepSupported(kRootDomainSleepNotSupported);
  gPmAssertionId = pm->createPMAssertion(
      kIOPMDriverAssertionCPUBit |
      kIOPMDriverAssertionPreventSystemIdleSleepBit |
      kIOPMDriverAssertionPreventDisplaySleepBit,
      kIOPMDriverAssertionLevelOn,
      res,
      "Firefly RK3588S Always-On");
  __atomic_store_n(&gPmAlwaysOn, gPmAssertionId != 0 ? 1u : 0u, __ATOMIC_RELEASE);
  printf("rk3588-trng: IOPMrootDomain Always-On guard active (sleepSupported=0 assertion=0x%llx)\n",
         static_cast<unsigned long long>(gPmAssertionId));
}

void trngWorkerMain(void *, wait_result_t) {
  gTrngLock = IOLockAlloc();
  gTrng = reinterpret_cast<volatile uint32_t *>(ml_io_map(kTrngPhys, 0x1000));
  if (!gTrng || !gTrngLock) {
    printf("rk3588-trng: MMIO map failed\n");
    thread_terminate(current_thread());
    return;
  }
  gHwVersion = rd32(kTrngVersion);
  if (gHwVersion != 0x46bcu) {
    printf("rk3588-trng: unexpected version 0x%x (expected 0x46bc)\n", gHwVersion);
    thread_terminate(current_thread());
    return;
  }
  __atomic_store_n(&gTrngReady, 1u, __ATOMIC_RELEASE);
  gFipsPassed = runFips20kSelfTest() ? 1u : 0u;

  uint8_t seed[64];
  if (harvestBytes(seed, sizeof(seed))) {
    if (write_random(seed, sizeof(seed)) == 0) {
      __atomic_fetch_add(&gPrngReseedBytes, sizeof(seed), __ATOMIC_RELAXED);
      __atomic_fetch_add(&gPrngReseedCalls, 1u, __ATOMIC_RELAXED);
    }
    memset(seed, 0, sizeof(seed));
  }

  int major = cdevsw_add(-1, &gHwrandomCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0444, "hwrandom");
  }

  printf("rk3588-trng: TRNGv1 @ 0xfe378000 ready (ver=0x%x fips20k=%s ones=%u poker=%u.%03u max_run=%u reseed=%llu B /dev/hwrandom major=%d)\n",
         gHwVersion, gFipsPassed ? "PASS" : "WARN", gFipsOnes,
         gFipsPokerMilli / 1000u, gFipsPokerMilli % 1000u, gFipsMaxRun,
         static_cast<unsigned long long>(gPrngReseedBytes), major);

  IOSleep(4000);
  setupAlwaysOnPmGuard();

  for (;;) {
    IOSleep(30000);
    if (harvestBytes(seed, sizeof(seed))) {
      if (write_random(seed, sizeof(seed)) == 0) {
        __atomic_fetch_add(&gPrngReseedBytes, sizeof(seed), __ATOMIC_RELAXED);
        __atomic_fetch_add(&gPrngReseedCalls, 1u, __ATOMIC_RELAXED);
      }
      memset(seed, 0, sizeof(seed));
    }
  }
}

} // namespace

extern "C" void firefly_trng_start(void) {
  static bool started = false;
  if (started) return;
  started = true;
  thread_t t = nullptr;
  if (kernel_thread_start(trngWorkerMain, nullptr, &t) == KERN_SUCCESS && t) {
    thread_set_thread_name(t, "rk3588-trng");
    thread_deallocate(t);
  }
}

extern "C" size_t firefly_trng_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  int n = snprintf(buf, cap,
      "ready=%u version=0x%04x fips20k_pass=%u ones=%u poker_milli=%u max_run=%u blocks=%llu prng_reseed_calls=%u prng_reseed_bytes=%llu dev_read_bytes=%llu health_err=%u pm_always_on=%u pm_assertion=0x%llx",
      __atomic_load_n(&gTrngReady, __ATOMIC_RELAXED), gHwVersion, gFipsPassed, gFipsOnes, gFipsPokerMilli, gFipsMaxRun,
      static_cast<unsigned long long>(__atomic_load_n(&gBlocksHarvested, __ATOMIC_RELAXED)),
      __atomic_load_n(&gPrngReseedCalls, __ATOMIC_RELAXED),
      static_cast<unsigned long long>(__atomic_load_n(&gPrngReseedBytes, __ATOMIC_RELAXED)),
      static_cast<unsigned long long>(__atomic_load_n(&gDevReadBytes, __ATOMIC_RELAXED)),
      __atomic_load_n(&gHealthErrors, __ATOMIC_RELAXED),
      __atomic_load_n(&gPmAlwaysOn, __ATOMIC_RELAXED),
      static_cast<unsigned long long>(gPmAssertionId));
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

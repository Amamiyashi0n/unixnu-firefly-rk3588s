// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588CruPllClk64.cpp: Probe 273 36th /dev/rk* Kernel Driver (64-Bit Dual-Arena 36/36 Matrix)

#include "Rk3588CruPllClk64.h"
#include "../Rk3588NocQos/Rk3588NocQos.h"

#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <kern/clock.h>
#include <kern/task.h>
#include <string.h>

#define FF_KCONST __attribute__((section("__DATA_CONST,__const")))
#define FF_NOINLINE __attribute__((noinline))

extern "C" {
struct proc;
struct uio;
void *devfs_make_node(dev_t dev, int chrblk, uid_t uid, gid_t gid, int perms, const char *fmt, ...);
typedef int64_t user_ssize_t;
typedef int64_t off_t;
int uiomove(const char *cp, int n, struct uio *uio);
user_ssize_t uio_resid(struct uio *a_uio);
off_t uio_offset(struct uio *a_uio);
int rk3588_scmi_clock_rate_get(uint32_t clock_id, uint64_t *rate_hz);
}

namespace {

const char FF_KCONST kDevCruPll64[] = "rkcrupll64";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u pll=%u/6(0x%x,%u,%u,%u,%u) scmi=%u/6(%u,%u,%u,%u) "
    "topo=%u/8(%u,%u,0x%x,0x%x) cdev64=%u(%u,0x%llx,0x%x) wr=%llu runs=%u us=%u";

enum WinId : uint8_t {
  kWinClusGrf = 0u, /* 0xfd590000..0xfd598fff (lit/b0/b1/dsu grf) */
  kWinHdptx   = 1u, /* 0xfd5e0000..0xfd5e0fff (hdptxphy0_grf) */
  kWinCruAll  = 2u, /* 0xfd7c0000..0xfd7f0fff (TopCRU@+0, PhpCru@+0x8000, Pmu1Cru@+0x30000) */
  kWinPmu2    = 3u, /* 0xfd8d8000..0xfd8d8fff (PMU2) */
  kWinCount   = 4u
};

struct WinSpec { uint16_t base64k; uint16_t pages4k; };
const WinSpec FF_KCONST kWinSpecs[kWinCount] = {
  { 0xfd59u, 0x009u },
  { 0xfd5eu, 0x001u },
  { 0xfd7cu, 0x031u },
  { 0xfd8du, 0x009u }
};

struct PllDesc { uint16_t woff; int8_t modeSh; uint8_t pad; };
const PllDesc FF_KCONST kPllDescs[FIREFLY_CRUPLL64_PLL_COUNT] = {
  { 0x0058u,  4, 0u }, /* V0PLL @ +0x0160 */
  { 0x0060u,  6, 0u }, /* AUPLL @ +0x0180 */
  { 0x0068u,  8, 0u }, /* CPLL  @ +0x01a0 */
  { 0x0070u,  2, 0u }, /* GPLL  @ +0x01c0 */
  { 0x0078u,  0, 0u }, /* NPLL  @ +0x01e0 */
  { 0x2080u, -1, 0u }  /* PPLL  @ PHPTOPCRU(+0x8000)+0x0200 */
};

const uint8_t FF_KCONST kScmiIds[FIREFLY_CRUPLL64_SCMI_COUNT] = { 0u, 1u, 2u, 3u, 5u, 6u };
const uint8_t FF_KCONST kLinkWords[20] = {
  26u, 27u, 32u, 33u, 34u, 35u, 37u, 38u, 42u, 45u,
  49u, 52u, 55u, 56u, 59u, 60u, 61u, 67u, 72u, 75u
};

IOLock            *gLock            = nullptr;
volatile uint32_t *gWins[kWinCount] = {};
FireflyCruPll64Info gInfo           = {};

inline uint32_t fnvStep(uint32_t h, uint32_t v) { return (h ^ v) * 0x01000193u; }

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

  volatile uint32_t *cru  = gWins[kWinCruAll];
  volatile uint32_t *cgrf = gWins[kWinClusGrf];
  volatile uint32_t *hgrf = gWins[kWinHdptx];
  volatile uint32_t *pmu2 = gWins[kWinPmu2] + (0x8000u >> 2);

  uint32_t crc = 0x811c9dc5u, pllOk = 0u, pllMask = 0u;
  const uint32_t modeCon = cru[0x0280u >> 2];
  gInfo.cru_mode_con00 = modeCon;
  for (uint32_t p = 0u; p < FIREFLY_CRUPLL64_PLL_COUNT; ++p) {
    const uint32_t w = kPllDescs[p].woff;
    const uint32_t c0 = cru[w + 0u], c1 = cru[w + 1u], c2 = cru[w + 2u], c6 = cru[w + 6u];
    const int8_t sh = kPllDescs[p].modeSh;
    const uint32_t mode = (sh >= 0) ? ((modeCon >> static_cast<uint32_t>(sh)) & 0x3u) : 1u;
    const uint32_t m = c0 & 0x3ffu, pre = c1 & 0x3fu, post = (c1 >> 6) & 0x7u, frac = c2 & 0xffffu;
    const uint32_t lck = (c6 >> 15) & 1u;
    uint64_t hz = 24000000ULL;
    if (mode == 1u && pre != 0u) {
      hz = (24000000ULL * m) / pre;
      if (frac != 0u) hz += ((24000000ULL / pre) * frac) >> 16;
      hz >>= post;
    }
    const uint32_t mhz = static_cast<uint32_t>((hz + 500000ULL) / 1000000ULL);
    gInfo.pll_con0[p] = c0;
    gInfo.pll_mhz[p]  = mhz;
    if (lck && mhz >= 24u) { ++pllOk; pllMask |= (1u << p); }
    crc = fnvStep(crc, c0 ^ c1 ^ mhz);
  }
  gInfo.pll_ok        = pllOk;
  gInfo.pll_lock_mask = pllMask;

  uint32_t scmiOk = 0u, scmiMask = 0u;
  for (uint32_t s = 0u; s < FIREFLY_CRUPLL64_SCMI_COUNT; ++s) {
    uint64_t hz = 0ULL;
    if (rk3588_scmi_clock_rate_get(kScmiIds[s], &hz) == 0 && hz > 0ULL) {
      gInfo.scmi_mhz[s] = static_cast<uint32_t>(hz / 1000000ULL);
      ++scmiOk;
      scmiMask |= (1u << s);
    }
    crc = fnvStep(crc, gInfo.scmi_mhz[s] + s);
  }
  gInfo.scmi_ok   = scmiOk;
  gInfo.scmi_mask = scmiMask;

  uint32_t ungated = 0u, deassert = 0u;
  for (uint32_t b = 0u; b < 78u; ++b) {
    const uint32_t gw = cru[(0x0800u >> 2) + b] & 0xffffu;
    const uint32_t rw = cru[(0x0a00u >> 2) + b] & 0xffffu;
    ungated  += 16u - static_cast<uint32_t>(__builtin_popcount(gw));
    deassert += 16u - static_cast<uint32_t>(__builtin_popcount(rw));
  }
  uint32_t linkMask = 0u;
  for (uint32_t l = 0u; l < 20u; ++l) {
    if (cru[(0x0800u >> 2) + kLinkWords[l]] != 0xffffffffu) linkMask |= (1u << l);
  }
  gInfo.cru_gate_banks    = 78u;
  gInfo.cru_ungated_clks  = ungated;
  gInfo.cru_deassert_rsts = deassert;
  gInfo.cru_link_mask     = linkMask;
  gInfo.pmu1cru_clksel0   = cru[(0x30300u >> 2)];
  gInfo.clus_grf_reg[0]   = cgrf[0x0000u >> 2];
  gInfo.clus_grf_reg[1]   = cgrf[0x2000u >> 2];
  gInfo.clus_grf_reg[2]   = cgrf[0x4000u >> 2];
  gInfo.clus_grf_reg[3]   = cgrf[0x8000u >> 2];
  gInfo.pmu2_bisr_status  = pmu2[0x0290u >> 2];
  gInfo.hdptx_grf_status  = hgrf[0x0080u >> 2];

  const uint32_t topoMask =
      ((ungated >= 900u && deassert >= 1100u && linkMask == 0xfffffu) ? 1u : 0u) |
      ((cru[0x2080u] != 0xffffffffu) ? 2u : 0u) |
      ((gInfo.pmu1cru_clksel0 != 0xffffffffu) ? 4u : 0u) |
      ((gInfo.clus_grf_reg[0] != 0xffffffffu) ? 8u : 0u) |
      ((gInfo.clus_grf_reg[1] != 0xffffffffu) ? 16u : 0u) |
      ((gInfo.clus_grf_reg[2] != 0xffffffffu) ? 32u : 0u) |
      ((gInfo.clus_grf_reg[3] != 0xffffffffu) ? 64u : 0u) |
      (((gInfo.pmu2_bisr_status & 0x1fu) == 0x1fu && gInfo.hdptx_grf_status != 0xffffffffu) ? 128u : 0u);
  const uint32_t topoOk = static_cast<uint32_t>(__builtin_popcount(topoMask));
  gInfo.topo_ok   = topoOk;
  gInfo.topo_mask = topoMask;
  crc = fnvStep(crc, ungated ^ (deassert << 8) ^ gInfo.pmu2_bisr_status ^ gInfo.hdptx_grf_status);

  gInfo.cdev_slot_count   = FIREFLY_CDEV_SLOT_COUNT;
  gInfo.cdev_slot_id      = FIREFLY_CDEV_SLOT_CRUPLL64;
  gInfo.cdev_slot_phys    = firefly_cdev_slot_phys(FIREFLY_CDEV_SLOT_CRUPLL64);
  gInfo.cdev_arena0_phys  = FIREFLY_CDEV_MMAP_PHYS_BASE;
  gInfo.cdev_arena1_phys  = FIREFLY_CDEV_MMAP_PHYS_EXT;
  gInfo.cdev_summary_phys = FIREFLY_CDEV_SUMMARY_PHYS;
  gInfo.cdev_full64_mask  = FIREFLY_CDEV_FULL_MASK_U64;
  gInfo.magic             = FIREFLY_CRUPLL64_MAGIC;
  gInfo.ready             = (pllOk == 6u && scmiOk == 6u && topoOk == 8u) ? 1u : 0u;
  return crc;
}

FF_NOINLINE size_t formatCruPll64Locked(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  const int n = snprintf(
      buf, cap, kSysctlFmt,
      gInfo.ready,
      gInfo.pll_ok, gInfo.pll_lock_mask, gInfo.pll_mhz[2], gInfo.pll_mhz[3], gInfo.pll_mhz[4], gInfo.pll_mhz[5],
      gInfo.scmi_ok, gInfo.scmi_mhz[2], gInfo.scmi_mhz[3], gInfo.scmi_mhz[4], gInfo.scmi_mhz[5],
      gInfo.topo_ok, gInfo.cru_ungated_clks, gInfo.cru_deassert_rsts, gInfo.cru_link_mask, gInfo.pmu2_bisr_status,
      gInfo.cdev_slot_count, gInfo.cdev_slot_id,
      static_cast<unsigned long long>(gInfo.cdev_full64_mask), gInfo.cdev_slot_phys,
      static_cast<unsigned long long>(gInfo.total_writes), gInfo.total_runs, gInfo.last_bench_us);
  return (n <= 0) ? 0u : ((static_cast<size_t>(n) < cap) ? static_cast<size_t>(n) : (cap - 1u));
}

int cpRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  char kbuf[320];
  IOLockLock(gLock);
  if (!gInfo.ready) (void)auditHardwareLocked();
  size_t len = formatCruPll64Locked(kbuf, sizeof(kbuf) - 2u);
  IOLockUnlock(gLock);
  kbuf[len++] = 0x0a;
  kbuf[len] = 0;
  const off_t off = uio_offset(uio);
  const user_ssize_t resid = uio_resid(uio);
  if (off < 0 || static_cast<size_t>(off) >= len || resid <= 0) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  return uiomove(kbuf + off, (static_cast<size_t>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail), uio);
}

int cpWrite(dev_t, struct uio *uio, int) {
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
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_CRUPLL64);
  return 0;
}

int cpIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gLock || !data) return 22;
  IOLockLock(gLock);
  int ret = 25;
  if (cmd == FIREFLY_CRUPLL64_IOC_INFO) {
    (void)auditHardwareLocked();
    memcpy(data, &gInfo, sizeof(FireflyCruPll64Info));
    ret = 0;
  } else if (cmd == FIREFLY_CRUPLL64_IOC_AUDIT_BENCH) {
    auto *req = reinterpret_cast<FireflyCruPll64BenchReq *>(data);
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
    req->pll_ok           = gInfo.pll_ok;
    req->scmi_ok          = gInfo.scmi_ok;
    req->topo_ok          = gInfo.topo_ok;
    req->cdev_slot_count  = gInfo.cdev_slot_count;
    req->cdev_full64_mask = gInfo.cdev_full64_mask;
    req->elapsed_us       = dt;
    req->crc32            = crc;
    ret = (gInfo.ready == 1u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  if (ret != 25) firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_CRUPLL64);
  return ret;
}

} // namespace

extern "C" int firefly_crupll64_cdev_mmap(dev_t, int64_t off, int prot) {
  return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_CRUPLL64, off, prot);
}
extern "C" int firefly_crupll64_cdev_read(dev_t dev, struct uio *uio, int ioflag) {
  return cpRead(dev, uio, ioflag);
}
extern "C" int firefly_crupll64_cdev_write(dev_t dev, struct uio *uio, int ioflag) {
  return cpWrite(dev, uio, ioflag);
}
extern "C" int firefly_crupll64_cdev_ioctl(dev_t dev, unsigned long cmd, char *data, int fflag, struct proc *p) {
  return cpIoctl(dev, cmd, data, fflag, p);
}
extern "C" void firefly_crupll64_attach_minor(int major) {
  if (!gLock) gLock = IOLockAlloc();
  if (major >= 0) (void)devfs_make_node((major << 24) | 1, 0, 0, 0, 0666, kDevCruPll64);
}
extern "C" void firefly_crupll64_register_dev(void) {
  if (!gLock) gLock = IOLockAlloc();
}
extern "C" void firefly_crupll64_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}
extern "C" size_t firefly_crupll64_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    const size_t len = formatCruPll64Locked(buf, cap);
    IOLockUnlock(gLock);
    return len;
  }
  return formatCruPll64Locked(buf, cap);
}

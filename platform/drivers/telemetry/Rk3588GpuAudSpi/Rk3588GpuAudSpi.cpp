// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588GpuAudSpi.cpp: Probe 268 31st Capstone /dev/rk* Kernel Driver
//                      ARM Mali-G610 MC4 Valhall CSF Architecture & MMU/MCU Matrix (gpu@fb000000, gpu_grf@fd5a0000),
//                      Dual 8-Ch I2S-TDM Audio Controllers (i2s0_8ch@fe470000 ES8388 & i2s5_8ch@fddf0000 HDMI0),
//                      Rockchip SPI2 PMIC Master (spi@feb20000 + RK806), 6/6 Active I2C Masters,
//                      Dual Active PWMv4 (pwm11@febe0030 Fan & pwm14@febf0020), and 64-Slot HWSPINLOCK (hwspinlock@fe5a0000)
//
// Zero g_io_map growth (all MMIO lazily mapped onto kernel_map via IOMemoryDescriptor),
// compiled with -Oz -fno-jump-tables -mgeneral-regs-only and zero __TEXT,__cstring literals.

#include "Rk3588GpuAudSpi.h"
#include "../Rk3588NocQos/Rk3588NocQos.h"
#include "../../core/Rk3588Dvfs/Rk3588Pmic.h"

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
int firefly_gictmr64_cdev_mmap(dev_t dev, int64_t off, int prot);
int firefly_gictmr64_cdev_read(dev_t dev, struct uio *uio, int ioflag);
int firefly_gictmr64_cdev_write(dev_t dev, struct uio *uio, int ioflag);
int firefly_gictmr64_cdev_ioctl(dev_t dev, unsigned long cmd, char *data, int fflag, struct proc *p);
void firefly_gictmr64_attach_minor(int major);
}

namespace {

const char FF_KCONST kDevGpuAud[] = "rkgpuaud";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u gpu=0x%08x(mc=%u,sh=0x%x,l2=0x%x/0x%x,mmu=0x%x,as=0x%x,csf=0x%x,mcu=0x%x,stk=0x%x,grf=0x%x) "
    "i2s=%u/2(mask=0x%x,tx=0x%x/0x%x,ckr=0x%x/0x%x,xfer=0x%x/0x%x) "
    "spi2=0x%x(baud=%u,ver=0x%x,rk806=0x%04x,gpu_mv=%u) i2c=%u/6(mask=0x%x) "
    "pwm=[%u/%u,%u/%u] hwlock=%u(s62=%u) wr=%llu runs=%u last_us=%u";

enum MapSlot : uint8_t {
  kMapGpu     = 0u, /* 0xfb000000: ARM Mali-G610 MC4 Valhall CSF control block */
  kMapGpuGrf  = 1u, /* 0xfd5a0000: gpu_grf */
  kMapCru     = 2u, /* 0xfd7c0000: Top CRU */
  kMapPmu1Cru = 3u, /* 0xfd7f0000: PMU1CRU */
  kMapI2c0    = 4u, /* 0xfd880000: I2C0 */
  kMapPmu     = 5u, /* 0xfd8d8000: PMU */
  kMapI2s5    = 6u, /* 0xfddf0000: I2S5_8CH (HDMI0 digital audio) */
  kMapI2s0    = 7u, /* 0xfe470000: I2S0_8CH (ES8388 codec audio) */
  kMapHwlock  = 8u, /* 0xfe5a0000: 64-slot HWSPINLOCK */
  kMapI2c234  = 9u, /* 0xfeaa0000: I2C2 (+0x0), I2C3 (+0x10000), I2C4 (+0x20000) */
  kMapSpiPwm  = 10u,/* 0xfeb20000..0xfebf1000: SPI2 (+0x0), PWM2/11 (+0xc0000), PWM3/14 (+0xd0000) */
  kMapI2c67   = 11u,/* 0xfec80000: I2C6 (+0x0), I2C7 (+0x10000) */
  kMapCount   = 12u
};

struct MapSpec {
  uint16_t off4kFromFb00;
  uint16_t pages4k;
};

const MapSpec FF_KCONST kMapSpecs[kMapCount] = {
  { 0x0000u, 0x002u },
  { 0x25a0u, 0x001u },
  { 0x27c0u, 0x004u },
  { 0x27f0u, 0x001u },
  { 0x2880u, 0x001u },
  { 0x28d8u, 0x001u },
  { 0x2df0u, 0x001u },
  { 0x3470u, 0x001u },
  { 0x35a0u, 0x001u },
  { 0x3aa0u, 0x021u },
  { 0x3b20u, 0x0d1u },
  { 0x3c80u, 0x011u }
};

struct I2cLoc {
  uint8_t mapIdx;
  uint8_t off64k;
};

const I2cLoc FF_KCONST kI2cLocs[FIREFLY_GPUAUD_I2C_COUNT] = {
  { kMapI2c0,   0u },
  { kMapI2c234, 0u },
  { kMapI2c234, 1u },
  { kMapI2c234, 2u },
  { kMapI2c67,  0u },
  { kMapI2c67,  1u }
};

IOLock            *gLock            = nullptr;
volatile uint32_t *gMaps[kMapCount] = {};
FireflyGpuAudInfo  gInfo            = {};

inline void dsb() { __asm__ volatile("dsb sy" ::: "memory"); }
inline uint32_t rd32(volatile uint32_t *b, uint32_t off) { return b[off >> 2]; }
inline void wr32(volatile uint32_t *b, uint32_t off, uint32_t v) { b[off >> 2] = v; dsb(); }

uint32_t popcount32(uint32_t v) {
  uint32_t c = 0u;
  while (v) {
    v &= (v - 1u);
    ++c;
  }
  return c;
}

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
          0xfb000000ULL + (static_cast<uint64_t>(kMapSpecs[i].off4kFromFb00) << 12), static_cast<IOByteCount>(kMapSpecs[i].pages4k) << 12, kIODirectionInOut);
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

  // 1. Ensure PD_GPU (domain 12) is powered ON & BIU idle withdrawn before reading gpu@fb000000 / gpu_grf@fd5a0000
  wr32(cru, 0x0908u, 0x00ff0000u);
  wr32(cru, 0x0848u, 0x0044u << 16); // PCLK_GPU_GRF (bit 2) & ACLK_SPINLOCK (bit 6)
  if ((rd32(pmu, 0x0290u) & (1u << 1)) == 0u) {
    wr32(pmu, 0x014cu, 1u << 16);
    for (unsigned t = 0u; t < 250u && ((rd32(pmu, 0x0290u) & (1u << 1)) == 0u); ++t) IODelay(5);
  }
  if ((rd32(pmu, 0x0120u) & 1u) != 0u) {
    wr32(pmu, 0x010cu, 1u << 16);
    for (unsigned t = 0u; t < 250u && ((rd32(pmu, 0x0120u) & 1u) != 0u); ++t) IODelay(5);
  }

  // 2. Ensure PD_AUDIO (domain 38) & PD_VO1 are ON and I2S0_8CH + I2S5_8CH APB/MCLK gates are open (zero resets on active audio!)
  if ((rd32(pmu, 0x0290u) & (1u << 19)) == 0u) {
    wr32(pmu, 0x0150u, (1u << 4) << 16);
    for (unsigned t = 0u; t < 250u && ((rd32(pmu, 0x0290u) & (1u << 19)) == 0u); ++t) IODelay(5);
  }
  if ((rd32(pmu, 0x0120u) & (1u << 17)) != 0u) {
    wr32(pmu, 0x0110u, (1u << 1) << 16);
    for (unsigned t = 0u; t < 250u && ((rd32(pmu, 0x0120u) & (1u << 17)) != 0u); ++t) IODelay(5);
  }
  if ((rd32(pmu, 0x0150u) & (1u << 3)) != 0u) {
    wr32(pmu, 0x0150u, (1u << 3) << 16);
    for (unsigned t = 0u; t < 250u && ((rd32(pmu, 0x0290u) & (1u << 18)) == 0u); ++t) IODelay(5);
  }
  if ((rd32(pmu, 0x0120u) & (1u << 15)) != 0u) {
    wr32(pmu, 0x010cu, (1u << 15) << 16);
    for (unsigned t = 0u; t < 250u && ((rd32(pmu, 0x0120u) & (1u << 15)) != 0u); ++t) IODelay(5);
  }
  wr32(cru, 0x081cu, 0x07f3u << 16);
  if (rd32(cru, 0x0a1cu) & 0x07f3u) wr32(cru, 0x0a1cu, 0x07f3u << 16);
  wr32(cru, 0x08f8u, (((1u << 12) | (0xfu << 6)) << 16));
  if (rd32(cru, 0x0af8u) & ((1u << 12) | (0xfu << 6))) {
    wr32(cru, 0x0af8u, (((1u << 12) | (0xfu << 6)) << 16));
  }

  // 3. Ungate I2C0 (PMU1CRU 0x808), I2C1..8 (CRU 0x828/0x82c), SPI2 (0x838) & PWM2/3 (0x83c)
  wr32(pcru, 0x0808u, 0x0180u << 16);
  wr32(cru,  0x0828u, 0xff00u << 16);
  wr32(cru,  0x082cu, 0x00ffu << 16);
  wr32(cru,  0x0838u, 0x2100u << 16);
  wr32(cru,  0x083cu, 0x0fc3u << 16);
  if (rd32(cru, 0x0a3cu) & 0x0600u) wr32(cru, 0x0a3cu, 0x0600u << 16);
  if (rd32(cru, 0x0a28u) & 0xf000u) wr32(cru, 0x0a28u, 0xf000u << 16);
  if (rd32(cru, 0x0a2cu) & 0x003cu) wr32(cru, 0x0a2cu, 0x003cu << 16);
}

uint32_t auditHardwareLocked() {
  if (!ensureMappedLocked()) return 0u;
  prepareSafeClocksAndDomainsLocked();

  uint32_t crc = 0xffffffffu;
  volatile uint32_t *gpu    = gMaps[kMapGpu];
  volatile uint32_t *gpuGrf = gMaps[kMapGpuGrf];
  volatile uint32_t *cru    = gMaps[kMapCru];
  volatile uint32_t *pmu    = gMaps[kMapPmu];
  volatile uint32_t *hwlock = gMaps[kMapHwlock];
  volatile uint32_t *spiPwm = gMaps[kMapSpiPwm];

  // 1. Passive read-only ARM Mali-G610 MC4 Valhall CSF architecture & MMU/MCU readout
  gInfo.gpu_pd_on = ((rd32(pmu, 0x0290u) & (1u << 1)) != 0u && (rd32(pmu, 0x0120u) & 1u) == 0u) ? 1u : 0u;
  if (gInfo.gpu_pd_on) {
    gInfo.gpu_id             = rd32(gpu, 0x0000u);
    gInfo.gpu_l2_features    = rd32(gpu, 0x0004u);
    gInfo.gpu_core_features  = rd32(gpu, 0x0008u);
    gInfo.gpu_tiler_features = rd32(gpu, 0x000cu);
    gInfo.gpu_mem_features   = rd32(gpu, 0x0010u);
    gInfo.gpu_mmu_features   = rd32(gpu, 0x0014u);
    gInfo.gpu_as_present     = rd32(gpu, 0x0018u);
    gInfo.gpu_csf_id         = rd32(gpu, 0x001cu);
    gInfo.gpu_status         = rd32(gpu, 0x0034u);
    gInfo.gpu_thread_max     = rd32(gpu, 0x00a0u);
    gInfo.gpu_shader_present = rd32(gpu, 0x0100u);
    gInfo.gpu_shader_cores   = popcount32(gInfo.gpu_shader_present);
    gInfo.gpu_l2_present     = rd32(gpu, 0x0120u);
    gInfo.gpu_mcu_status     = rd32(gpu, 0x0704u);
    gInfo.gpu_stack_present  = rd32(gpu, 0x0e00u);
    gInfo.gpu_grf_con0       = rd32(gpuGrf, 0x0000u);
  }
  gInfo.gpu_clksel158 = rd32(cru, 0x0578u);
  crc = crcStep(crc, gInfo.gpu_id ^ gInfo.gpu_shader_present ^ gInfo.gpu_mmu_features ^ gInfo.gpu_csf_id);

  // 2. Passive read-only Dual 8-Ch I2S-TDM Audio Controllers (I2S0_8CH & I2S5_8CH)
  gInfo.pd_audio_on = ((rd32(pmu, 0x0290u) & (1u << 19)) != 0u) ? 1u : 0u;
  volatile uint32_t * const i2sBases[FIREFLY_GPUAUD_I2S_COUNT] = {
    gMaps[kMapI2s0], gMaps[kMapI2s5]
  };
  uint32_t i2sOk = 0u, i2sMask = 0u;
  for (uint32_t i = 0u; i < FIREFLY_GPUAUD_I2S_COUNT; ++i) {
    volatile uint32_t *b = i2sBases[i];
    const uint32_t txcr   = rd32(b, 0x0000u);
    const uint32_t rxcr   = rd32(b, 0x0004u);
    const uint32_t ckr    = rd32(b, 0x0008u);
    const uint32_t xfer   = rd32(b, 0x001cu);
    const uint32_t clkdiv = rd32(b, 0x0038u);
    gInfo.i2s_txcr[i]   = txcr;
    gInfo.i2s_rxcr[i]   = rxcr;
    gInfo.i2s_ckr[i]    = ckr;
    gInfo.i2s_xfer[i]   = xfer;
    gInfo.i2s_clkdiv[i] = clkdiv;
    if (ckr != 0xffffffffu && txcr != 0xffffffffu) {
      ++i2sOk;
      i2sMask |= (1u << i);
    }
    crc = crcStep(crc, txcr ^ ckr ^ clkdiv);
  }
  gInfo.i2s_ok   = i2sOk;
  gInfo.i2s_mask = i2sMask;

  // 3. Serialized RK806 PMIC readout (via Rk3588Pmic lock) + SPI2 MMIO, 6/6 I2C, Dual PWMv4 & HWSPINLOCK slot 62
  uint8_t n5a = 0u, v5b = 0u;
  if (rk3588_rk806_read(0x5au, &n5a) == 0 && rk3588_rk806_read(0x5bu, &v5b) == 0) {
    gInfo.rk806_chip_ver = (static_cast<uint32_t>(n5a) << 8) | v5b;
  }
  uint32_t gpuUv = 0u;
  if (rk3588_rk806_buck_get_uv(1u, &gpuUv) == 0) {
    gInfo.rk806_gpu_buck1_mv = gpuUv / 1000u;
  }
  gInfo.spi2_ctrlr0  = rd32(spiPwm, 0x0000u);
  gInfo.spi2_baudr   = rd32(spiPwm, 0x0010u);
  gInfo.spi2_sr      = rd32(spiPwm, 0x0024u);
  gInfo.spi2_version = rd32(spiPwm, 0x002cu);
  crc = crcStep(crc, gInfo.spi2_ctrlr0 ^ gInfo.rk806_chip_ver ^ gInfo.rk806_gpu_buck1_mv);

  uint32_t i2cOk = 0u, i2cMask = 0u;
  for (uint32_t i = 0u; i < FIREFLY_GPUAUD_I2C_COUNT; ++i) {
    const uint32_t div = rd32(gMaps[kI2cLocs[i].mapIdx], (static_cast<uint32_t>(kI2cLocs[i].off64k) << 16) + 0x0004u);
    gInfo.i2c_clkdiv[i] = div;
    if (div != 0xffffffffu) {
      ++i2cOk;
      i2cMask |= (1u << i);
    }
    crc = crcStep(crc, div);
  }
  gInfo.i2c_ok   = i2cOk;
  gInfo.i2c_mask = i2cMask;

  // PWM11 (pwm2 ch3 @ 0xfebe0030 -> spiPwm + 0xc0030) & PWM14 (pwm3 ch2 @ 0xfebf0020 -> spiPwm + 0xd0020)
  gInfo.pwm_period[0] = rd32(spiPwm, 0xc0034u);
  gInfo.pwm_duty[0]   = rd32(spiPwm, 0xc0038u);
  gInfo.pwm_ctrl[0]   = rd32(spiPwm, 0xc003cu);
  gInfo.pwm_period[1] = rd32(spiPwm, 0xd0024u);
  gInfo.pwm_duty[1]   = rd32(spiPwm, 0xd0028u);
  gInfo.pwm_ctrl[1]   = rd32(spiPwm, 0xd002cu);
  crc = crcStep(crc, gInfo.pwm_period[0] ^ gInfo.pwm_duty[0] ^ gInfo.pwm_period[1]);

  // Non-destructive atomic lock/contend/release/handoff verification on HWSPINLOCK slot 62 (+0x00f8)
  constexpr uint32_t kSlot62Off = 62u * 4u;
  wr32(hwlock, kSlot62Off, 0u);
  wr32(hwlock, kSlot62Off, 1u);
  const uint32_t o1 = rd32(hwlock, kSlot62Off) & 0xfu;
  wr32(hwlock, kSlot62Off, 2u);
  const uint32_t oCont = rd32(hwlock, kSlot62Off) & 0xfu;
  wr32(hwlock, kSlot62Off, 0u);
  const uint32_t oRel = rd32(hwlock, kSlot62Off) & 0xfu;
  wr32(hwlock, kSlot62Off, 2u);
  const uint32_t o2 = rd32(hwlock, kSlot62Off) & 0xfu;
  wr32(hwlock, kSlot62Off, 0u);
  gInfo.hwlock_slots     = 64u;
  gInfo.hwlock_slot62_ok = (o1 == 1u && oCont == 1u && oRel == 0u && o2 == 2u) ? 1u : 0u;
  crc = crcStep(crc, (gInfo.hwlock_slots << 4) | gInfo.hwlock_slot62_ok);

  gInfo.magic = FIREFLY_GPUAUD_MAGIC;
  gInfo.ready = ((gInfo.gpu_id >> 16) == 0xa867u &&
                 gInfo.gpu_shader_cores == 4u &&
                 gInfo.i2s_ok == FIREFLY_GPUAUD_I2S_COUNT &&
                 gInfo.rk806_chip_ver != 0u &&
                 gInfo.i2c_ok == FIREFLY_GPUAUD_I2C_COUNT &&
                 gInfo.hwlock_slot62_ok == 1u) ? 1u : 0u;
  return ~crc;
}

size_t formatGpuAudLocked(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  const int n = snprintf(
      buf, cap, kSysctlFmt,
      gInfo.ready,
      gInfo.gpu_id, gInfo.gpu_shader_cores, gInfo.gpu_shader_present,
      gInfo.gpu_l2_present, gInfo.gpu_l2_features, gInfo.gpu_mmu_features,
      gInfo.gpu_as_present, gInfo.gpu_csf_id, gInfo.gpu_mcu_status,
      gInfo.gpu_stack_present, gInfo.gpu_grf_con0,
      gInfo.i2s_ok, gInfo.i2s_mask,
      gInfo.i2s_txcr[0], gInfo.i2s_txcr[1],
      gInfo.i2s_ckr[0], gInfo.i2s_ckr[1],
      gInfo.i2s_xfer[0], gInfo.i2s_xfer[1],
      gInfo.spi2_ctrlr0, gInfo.spi2_baudr, gInfo.spi2_version,
      gInfo.rk806_chip_ver, gInfo.rk806_gpu_buck1_mv,
      gInfo.i2c_ok, gInfo.i2c_mask,
      gInfo.pwm_period[0], gInfo.pwm_duty[0],
      gInfo.pwm_period[1], gInfo.pwm_duty[1],
      gInfo.hwlock_slots, gInfo.hwlock_slot62_ok,
      static_cast<unsigned long long>(gInfo.total_writes),
      gInfo.total_runs, gInfo.last_bench_us);
  if (n <= 0) return 0u;
  return (static_cast<size_t>(n) >= cap) ? (cap - 1u) : static_cast<size_t>(n);
}

int gaOpenClose(dev_t, int, int, struct proc *) { return 0; }
int gaStop(void *, int) { return 0; }
int gaReset(int) { return 0; }
int gaSelect(dev_t, int, void *, struct proc *) { return 1; }
void gaStrategy(void *) {}

int gaMmap(dev_t dev, int64_t off, int prot) {
  if ((static_cast<uint32_t>(dev) & 0xffffffu) == 1u) return firefly_gictmr64_cdev_mmap(dev, off, prot);
  if (off < 0) return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_GPUAUD, off, prot);
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    IOLockUnlock(gLock);
  }
  return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_GPUAUD, off, prot);
}

int gaRead(dev_t dev, struct uio *uio, int ioflag) {
  if ((static_cast<uint32_t>(dev) & 0xffffffu) == 1u) return firefly_gictmr64_cdev_read(dev, uio, ioflag);
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  (void)auditHardwareLocked();
  char kbuf[1024] = {};
  size_t len = formatGpuAudLocked(kbuf, sizeof(kbuf) - 2u);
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
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_GPUAUD);
  return err;
}

int gaWrite(dev_t dev, struct uio *uio, int ioflag) {
  if ((static_cast<uint32_t>(dev) & 0xffffffu) == 1u) return firefly_gictmr64_cdev_write(dev, uio, ioflag);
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
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_GPUAUD);
  return 0;
}

int gaIoctl(dev_t dev, unsigned long cmd, char *data, int fflag, struct proc *p) {
  if ((static_cast<uint32_t>(dev) & 0xffffffu) == 1u) return firefly_gictmr64_cdev_ioctl(dev, cmd, data, fflag, p);
  if (!gLock || !data) return 22;
  IOLockLock(gLock);
  if (cmd == FIREFLY_GPUAUD_IOC_INFO) {
    (void)auditHardwareLocked();
    memcpy(data, &gInfo, sizeof(FireflyGpuAudInfo));
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_GPUAUD);
    return 0;
  }
  if (cmd == FIREFLY_GPUAUD_IOC_AUDIT_BENCH) {
    auto *req = reinterpret_cast<FireflyGpuAudBenchReq *>(data);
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
    gInfo.last_bench_us   = static_cast<uint32_t>(dt);
    gInfo.last_crc32      = crc;
    req->gpu_id           = gInfo.gpu_id;
    req->gpu_shader_cores = gInfo.gpu_shader_cores;
    req->i2s_ok           = gInfo.i2s_ok;
    req->rk806_chip_ver   = gInfo.rk806_chip_ver;
    req->i2c_ok           = gInfo.i2c_ok;
    req->hwlock_slot62_ok = gInfo.hwlock_slot62_ok;
    req->elapsed_us       = gInfo.last_bench_us;
    req->crc32            = crc;
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_GPUAUD);
    return (gInfo.ready == 1u && req->gpu_shader_cores == 4u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gGpuAudCdevsw = {
  gaOpenClose, gaOpenClose, gaRead, gaWrite,
  gaIoctl, gaStop, gaReset, nullptr,
  gaSelect, gaMmap, gaStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_gpuaud_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  const int major = cdevsw_add(-1, &gGpuAudCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevGpuAud);
    firefly_gictmr64_attach_minor(major);
  }
}

extern "C" void firefly_gpuaud_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_gpuaud_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  if (gLock) {
    IOLockLock(gLock);
    if (!gInfo.ready) (void)auditHardwareLocked();
    const size_t len = formatGpuAudLocked(buf, cap);
    IOLockUnlock(gLock);
    return len;
  }
  return formatGpuAudLocked(buf, cap);
}

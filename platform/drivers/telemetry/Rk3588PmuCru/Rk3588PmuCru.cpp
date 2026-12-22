// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588PmuCru.cpp: Lazy Zero-g_io_map RK3588S 28-Node (26-Domain) SYS_PMU Power Matrix,
//                   78-Bank Top CRU Clock-Gate/Soft-Reset + 20 Clock-Gate-Link Topology,
//                   Non-Secure OTPC 7-Domain Leakage + 8-Domain Silicon OPP/PVT Binning,
//                   DesignWare WDT0 Read-Only Audit & 64 KiB < 4 GiB Persistent Pstore Ring
//                   (/dev/rkpmucru slot 24 + 27th sysctl debug.firefly_pmucru)

#include "Rk3588PmuCru.h"
#include "../Rk3588NocQos/Rk3588NocQos.h"

#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <kern/clock.h>
#include <libkern/libkern.h>
#include <stdint.h>
#include <string.h>

#define FF_KCONST __attribute__((section("__DATA_CONST,__const")))

struct proc;
struct uio;

#ifndef _DEV_T
#define _DEV_T
typedef int32_t dev_t;
#endif
#ifndef _UID_T
#define _UID_T
typedef uint32_t uid_t;
#endif
#ifndef _GID_T
#define _GID_T
typedef uint32_t gid_t;
#endif
#ifndef _OFF_T
#define _OFF_T
typedef int64_t off_t;
#endif
typedef int64_t user_ssize_t;

struct cdevsw {
  int (*d_open)(dev_t dev, int flags, int devtype, struct proc *p);
  int (*d_close)(dev_t dev, int flags, int devtype, struct proc *p);
  int (*d_read)(dev_t dev, struct uio *uio, int ioflag);
  int (*d_write)(dev_t dev, struct uio *uio, int ioflag);
  int (*d_ioctl)(dev_t dev, unsigned long cmd, char *data, int fflag, struct proc *p);
  int (*d_stop)(void *tp, int rw);
  int (*d_reset)(int uban);
  void *d_ttys;
  int (*d_select)(dev_t dev, int which, void *wql, struct proc *p);
  int (*d_mmap)(dev_t dev, int64_t off, int prot);
  void (*d_strategy)(void *bp);
  void *d_reserved_1;
  void *d_reserved_2;
  int d_type;
};

extern "C" {
int cdevsw_add(int index, const struct cdevsw *csw);
void *devfs_make_node(dev_t dev, int chrblk, uid_t uid, gid_t gid, int perms, const char *fmt, ...);
user_ssize_t uio_resid(struct uio *a_uio);
off_t uio_offset(struct uio *a_uio);
int uiomove(const char *cp, int n, struct uio *uio);
int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
void firefly_cdev_sync_slot(uint32_t slot);
size_t firefly_pmucru_format(char *buf, size_t cap);
}

namespace {

const char FF_KCONST kDevPmuCru[] = "rkpmucru";
const char FF_KCONST kLogInit[] =
    "rk3588-pmucru: pmu=%u/%u(dts=%u/%u,rep=%u) cru_ungated=%u/%u links=%u/%u otp=0x%04x(ver=%u,leak_b0=%umA,gpu=%umA) wdt=0x%08x pstore=0x%08x(seq=%u)\n";
const char FF_KCONST kPstoreFmt[] =
    "probe262 seq=%u pmu=%u/%u(0x%04x,0x%04x,rep=0x%05x) cru=%u/%u otp=0x%04x/v%u wdt=0x%08x";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u dts_pd=%u/%u uniq_pd=%u/%u repaired=%u active=%u "
    "pwr=(0x%04x,0x%04x) st=0x%04x bisr=0x%05x idle=0x%04x "
    "cru_banks=%u ungated=%u/%u deassert=%u/1248 links=%u/%u "
    "otp=%u chip=0x%04x ver=%u leak_ma=(%u,%u,%u,%u,%u,%u,%u) opp_crc=0x%08x "
    "wdt=0x%08x(ver=0x%08x,torr=0x%x,ccvr=0x%x) pstore=0x%08x(recs=%u,crc=0x%08x) "
    "runs=%u last_us=%u";

constexpr uint64_t kCruPhys       = 0xfd7c0000ULL;
constexpr uint64_t kPmuPhys       = 0xfd8d8000ULL;
constexpr uint64_t kWdt0Phys      = 0xfeaf0000ULL;
constexpr uint64_t kOtpPhys       = 0xfecc0000ULL;
constexpr uint32_t kPstorePhys    = FIREFLY_PSTORE_PHYS_BASE;
constexpr uint32_t kPstoreBytes   = FIREFLY_PSTORE_PHYS_BYTES;

constexpr uint32_t kPmuReq0       = 0x010cu;
constexpr uint32_t kPmuReq1       = 0x0110u;
constexpr uint32_t kPmuAck0       = 0x0118u;
constexpr uint32_t kPmuIdle0      = 0x0120u;
constexpr uint32_t kPmuIdle1      = 0x0124u;
constexpr uint32_t kPmuPwr0       = 0x014cu;
constexpr uint32_t kPmuPwr1       = 0x0150u;
constexpr uint32_t kPmuStatus     = 0x0180u;
constexpr uint32_t kPmuMem0       = 0x01a0u;
constexpr uint32_t kPmuMemSt0     = 0x01f0u;
constexpr uint32_t kPmuMemSt1     = 0x01f8u;
constexpr uint32_t kPmuRepair     = 0x0290u;

struct PmuDomSpec {
  uint8_t dtId;      /* RK3588_PD_* ID */
  uint8_t dtsNodes;  /* occurrences in inventory/firefly-live.dts (sum == 28) */
  uint8_t pwrReg;    /* 0 = PMU+0x14c, 1 = PMU+0x150 */
  uint8_t pwrBit;    /* 0..15 */
  int8_t  memBit;    /* bit in PMU+0x1f8 (-1 = none) */
  int8_t  repairBit; /* bit in PMU+0x290 (-1 = none) */
  int8_t  idleReg;   /* -1 = none, 0 = PMU+0x120, 1 = PMU+0x124 */
  int8_t  idleBit;   /* bit in idleReg */
};

// All 26 Distinct Enabled Hardware RK3588_PD_* Power Domains (28 DTS power-domain@* Nodes)
const PmuDomSpec FF_KCONST kPmuDomSpecs[FIREFLY_PMU_UNIQUE_DOM_COUNT] = {
  {  8u, 1u, 0u,  1u, -1, -1, -1, -1 }, /* PD_NPU      */
  {  9u, 1u, 0u,  3u, 11,  2,  0,  1 }, /* PD_NPUTOP   */
  { 10u, 1u, 0u,  4u, 12,  3,  0,  2 }, /* PD_NPU1     */
  { 11u, 1u, 0u,  5u, 13,  4,  0,  3 }, /* PD_NPU2     */
  { 12u, 1u, 0u,  0u, -1,  1,  0,  0 }, /* PD_GPU      */
  { 13u, 1u, 0u,  2u, -1, -1, -1, -1 }, /* PD_VCODEC   */
  { 14u, 2u, 0u,  8u, 16,  7,  0,  6 }, /* PD_RKVDEC0  */
  { 15u, 2u, 0u,  9u, 17,  8,  0,  7 }, /* PD_RKVDEC1  */
  { 16u, 1u, 0u,  6u, 14,  5,  0,  4 }, /* PD_VENC0    */
  { 17u, 1u, 0u,  7u, 15,  6,  0,  5 }, /* PD_VENC1    */
  { 21u, 1u, 0u, 10u, 18,  9,  0,  8 }, /* PD_VDPU     */
  { 22u, 1u, 0u, 11u, 19, 10,  0,  8 }, /* PD_RGA30    */
  { 23u, 1u, 0u, 12u, 20, 11,  0,  9 }, /* PD_AV1      */
  { 24u, 1u, 1u,  1u, -1, 16,  0, 13 }, /* PD_VOP      */
  { 25u, 1u, 1u,  2u, -1, 17,  0, 14 }, /* PD_VO0      */
  { 26u, 1u, 1u,  3u, -1, 18,  0, 15 }, /* PD_VO1      */
  { 27u, 1u, 0u, 13u, 21, 12,  0, 10 }, /* PD_VI       */
  { 28u, 1u, 0u, 15u, 23, 14,  0, 11 }, /* PD_ISP1     */
  { 29u, 1u, 0u, 14u, -1, 13,  0, 11 }, /* PD_FEC (RO) */
  { 30u, 1u, 1u,  0u, 24, 15,  0, 12 }, /* PD_RGA31    */
  { 31u, 1u, 1u, 11u, -1, -1, -1, -1 }, /* PD_USB      */
  { 33u, 1u, 1u,  6u, -1, -1, -1, -1 }, /* PD_GMAC     */
  { 34u, 1u, 1u,  7u, -1, -1, -1, -1 }, /* PD_PCIE     */
  { 37u, 1u, 1u, 10u, -1, -1, -1, -1 }, /* PD_SDIO(RO) */
  { 38u, 1u, 1u,  4u, -1, -1,  1,  1 }, /* PD_AUDIO    */
  { 40u, 1u, 1u, 13u, -1, -1, -1, -1 }, /* PD_SDMMC    */
};

// 20 Non-HDCP Enabled rockchip,rk3588-clock-gate-link Nodes in Top CRU (0xfd7c0868..0xfd7c092c)
struct CruGateLinkSpec {
  uint16_t off;
  uint8_t  bit;
};
const CruGateLinkSpec FF_KCONST kCruLinkSpecs[FIREFLY_CRU_GATE_LINK_COUNT] = {
  { 0x0868u,  5u }, { 0x0868u,  7u }, /* hclk_isp1_pre, aclk_isp1_pre */
  { 0x087cu,  1u },                   /* hclk_nvm */
  { 0x08a0u,  3u }, { 0x08a0u,  4u }, /* aclk_rkvdec0_pre, hclk_rkvdec0_pre */
  { 0x08a4u,  2u }, { 0x08a4u,  3u }, /* aclk_rkvdec1_pre, hclk_rkvdec1_pre */
  { 0x08a8u,  0u }, { 0x08a8u,  1u }, /* aclk_usb, hclk_usb */
  { 0x08b0u,  0u }, { 0x08b0u, 10u }, /* aclk_vdpu_low_pre, aclk_jpeg_decoder_pre */
  { 0x08c0u,  4u }, { 0x08c0u,  5u }, /* aclk_rkvenc1_pre, hclk_rkvenc1_pre */
  { 0x08dcu,  5u }, { 0x08dcu, 13u }, /* hclk_vo0, pclk_vo0_grf */
  { 0x08ecu,  0u }, { 0x08ecu, 12u }, /* hclk_vo1, pclk_vo1_grf */
  { 0x0910u,  2u }, { 0x0910u,  5u }, /* aclk_av1_pre, pclk_av1_pre */
  { 0x092cu,  1u },                   /* hclk_sdio_pre */
};

const uint8_t FF_KCONST kOtpLeakOffsets[FIREFLY_OTP_LEAKAGE_COUNT] = {
  0x17u, 0x18u, 0x19u, 0x1au, 0x1bu, 0x28u, 0x29u
};
const uint8_t FF_KCONST kOtpOppOffsets[FIREFLY_OTP_OPP_DOMAIN_COUNT] = {
  0x3du, 0x43u, 0x49u, 0x4fu, 0x55u, 0x5bu, 0x61u, 0x67u
};

struct FireflyPstoreRingHeader {
  uint32_t magic;
  uint32_t version;
  uint32_t slot_capacity;
  uint32_t write_seq;
  uint32_t head_slot;
  uint32_t header_crc32;
  uint8_t  pad[256 - 24];
  FireflyPstoreRecord records[FIREFLY_PSTORE_RING_SLOTS];
};

IOLock            *gLock       = nullptr;
volatile uint32_t *gCru        = nullptr;
volatile uint32_t *gPmu        = nullptr;
volatile uint32_t *gWdt0       = nullptr;
volatile uint32_t *gOtp        = nullptr;
uint8_t           *gPstoreVirt = nullptr;
FireflyPmuCruInfo  gInfo       = {};
bool               gOtpCached  = false;
uint8_t            gOtpBuf[112] = {};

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

void wcZeroWords(void *ptr, size_t bytes) {
  volatile uint32_t *w = reinterpret_cast<volatile uint32_t *>(ptr);
  const size_t n = bytes >> 2;
  for (size_t i = 0; i < n; ++i) w[i] = 0u;
  dsb();
}

uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000ULL;
}

uint32_t calcCrc32(const void *data, size_t len) {
  const uint8_t *p = reinterpret_cast<const uint8_t *>(data);
  uint32_t crc = 0xffffffffu;
  for (size_t i = 0; i < len; ++i) {
    crc ^= p[i];
    for (unsigned b = 0; b < 8u; ++b) {
      crc = (crc >> 1) ^ (0xedb88320u & (0u - (crc & 1u)));
    }
  }
  return ~crc;
}

void wakeDomainStepLocked(uint32_t pwrOff, uint32_t pwrBit, int memBit, int repairBit, int idleReg, int idleBit) {
  const uint32_t pwrReg = kPmuPwr0 + pwrOff;
  if ((rd32(gPmu, pwrReg) & (1u << pwrBit)) != 0u) {
    if (memBit >= 0 && (rd32(gPmu, kPmuMemSt1) & (1u << static_cast<uint32_t>(memBit))) == 0u) {
      const uint32_t mOff = kPmuMem0 + (static_cast<uint32_t>(memBit / 16) * 4u);
      const uint32_t mBit = static_cast<uint32_t>(memBit % 16);
      wr32(gPmu, mOff, (1u << (mBit + 16u)) | (1u << mBit));
      IODelay(15);
      wr32(gPmu, mOff, (1u << (mBit + 16u)));
      IODelay(15);
    }
    wr32(gPmu, pwrReg, (1u << (pwrBit + 16u)));
    for (unsigned t = 0; t < 250u; ++t) {
      const bool pOk = ((rd32(gPmu, pwrReg) & (1u << pwrBit)) == 0u);
      const bool rOk = (repairBit < 0) || ((rd32(gPmu, kPmuRepair) & (1u << static_cast<uint32_t>(repairBit))) != 0u);
      if (pOk && rOk) break;
      IODelay(5);
    }
  }
  if (idleReg >= 0 && idleBit >= 0) {
    const uint32_t reqOff = (idleReg == 0) ? kPmuReq0 : kPmuReq1;
    const uint32_t stOff  = (idleReg == 0) ? kPmuIdle0 : kPmuIdle1;
    const uint32_t b      = static_cast<uint32_t>(idleBit);
    if ((rd32(gPmu, stOff) & (1u << b)) != 0u) {
      wr32(gPmu, reqOff, (1u << (b + 16u)));
      for (unsigned t = 0; t < 250u; ++t) {
        if ((rd32(gPmu, stOff) & (1u << b)) == 0u) break;
        IODelay(5);
      }
    }
  }
}

void wakeSafeEnabledDomainsLocked() {
  // 1. NPU hierarchy: PD_NPU -> PD_NPUTOP -> PD_NPU1 + PD_NPU2
  wr32(gCru, 0x0874u, 0xffff0000u);
  wr32(gCru, 0x086cu, 0x00ff0000u);
  wr32(gCru, 0x0870u, 0x00ff0000u);
  wakeDomainStepLocked(0x0u, 1u, -1, -1, -1, -1);
  wakeDomainStepLocked(0x0u, 3u, 11,  2,  0,  1);
  wakeDomainStepLocked(0x0u, 4u, 12,  3,  0,  2);
  wakeDomainStepLocked(0x0u, 5u, 13,  4,  0,  3);

  // 2. GPU domain: PD_GPU
  wr32(gCru, 0x0908u, 0x00ff0000u);
  wakeDomainStepLocked(0x0u, 0u, -1,  1,  0,  0);

  // 3. VCODEC + VDPU + RGA30 + AV1 + RKVDEC0/1 + VENC0/1
  wr32(gCru, 0x08b0u, 0xffff0000u);
  wr32(gCru, 0x08b4u, 0xffff0000u);
  wr32(gCru, 0x08a0u, 0x03ff0000u);
  wr32(gCru, 0x08a4u, 0x01ff0000u);
  wr32(gCru, 0x08bcu, 0x007f0000u);
  wr32(gCru, 0x08c0u, 0x007f0000u);
  wr32(gCru, 0x0910u, 0x007f0000u);
  wakeDomainStepLocked(0x0u,  2u, -1, -1, -1, -1);
  wakeDomainStepLocked(0x0u, 10u, 18,  9,  0,  8);
  wakeDomainStepLocked(0x0u, 11u, 19, 10, -1, -1);
  wakeDomainStepLocked(0x0u, 12u, 20, 11,  0,  9);
  wakeDomainStepLocked(0x0u,  8u, 16,  7,  0,  6);
  wakeDomainStepLocked(0x0u,  9u, 17,  8,  0,  7);
  wakeDomainStepLocked(0x0u,  6u, 14,  5,  0,  4);
  wakeDomainStepLocked(0x0u,  7u, 15,  6,  0,  5);

  // 4. VI + ISP1
  wr32(gCru, 0x08c4u, 0xffff0000u);
  wr32(gCru, 0x08c8u, 0xffff0000u);
  wr32(gCru, 0x0868u, 0x0fff0000u);
  wakeDomainStepLocked(0x0u, 13u, 21, 12,  0, 10);
  wakeDomainStepLocked(0x0u, 15u, 23, 14,  0, 11);

  // 5. RGA31, VO1, AUDIO, PHP -> GMAC + PCIE, SECURE -> SDMMC
  wr32(gCru, 0x0930u, 0x007f0000u);
  wr32(gCru, 0x08ecu, 0xffff0000u);
  wr32(gCru, 0x08f0u, 0xffff0000u);
  wr32(gCru, 0x081cu, 0xffff0000u);
  wr32(gCru, 0x0880u, 0xffff0000u);
  wr32(gCru, 0x092cu, 0x00ff0000u);
  wakeDomainStepLocked(0x4u,  0u, 24, 15,  0, 12);
  wakeDomainStepLocked(0x4u,  3u, -1, 18,  0, 15);
  wakeDomainStepLocked(0x4u,  4u, -1, -1,  1,  1);
  wakeDomainStepLocked(0x4u,  5u, -1, -1, -1, -1);
  wakeDomainStepLocked(0x4u,  6u, -1, -1, -1, -1);
  wakeDomainStepLocked(0x4u,  7u, -1, -1, -1, -1);
  wakeDomainStepLocked(0x4u, 12u, -1, -1, -1, -1);
  wakeDomainStepLocked(0x4u, 13u, -1, -1, -1, -1);
}

bool readOtp112Locked() {
  if (!gOtpCached) {
    for (uint32_t w = 0u; w < 28u; ++w) {
      const uint32_t addr = 0x300u + w;
      wr32(gOtp, 0x84u, 0x2u);
      wr32(gOtp, 0x04u, (addr << 16) | (1u << 8));
      wr32(gOtp, 0x08u, 1u);
      bool ok = false;
      for (unsigned t = 0; t < 2000u; ++t) {
        if ((rd32(gOtp, 0x84u) & 0x2u) != 0u) {
          wr32(gOtp, 0x84u, 0x2u);
          ok = true;
          break;
        }
        IODelay(2);
      }
      if (!ok) return false;
      const uint32_t val = rd32(gOtp, 0x20u);
      gOtpBuf[w * 4u + 0u] = static_cast<uint8_t>(val & 0xffu);
      gOtpBuf[w * 4u + 1u] = static_cast<uint8_t>((val >> 8) & 0xffu);
      gOtpBuf[w * 4u + 2u] = static_cast<uint8_t>((val >> 16) & 0xffu);
      gOtpBuf[w * 4u + 3u] = static_cast<uint8_t>((val >> 24) & 0xffu);
    }
    gOtpCached = true;
  }

  gInfo.otp_chip_code   = (static_cast<uint32_t>(gOtpBuf[2]) << 8) | static_cast<uint32_t>(gOtpBuf[3]);
  gInfo.otp_cpu_version = gOtpBuf[0x1cu];
  for (uint32_t i = 0u; i < FIREFLY_OTP_LEAKAGE_COUNT; ++i) {
    gInfo.otp_leakage_ma[i] = gOtpBuf[kOtpLeakOffsets[i]];
  }
  gInfo.otp_leakage_ma[7] = 0u;
  for (uint32_t d = 0u; d < FIREFLY_OTP_OPP_DOMAIN_COUNT; ++d) {
    const uint8_t base = kOtpOppOffsets[d];
    for (uint32_t b = 0u; b < 6u; ++b) {
      gInfo.otp_opp_info[d][b] = gOtpBuf[base + b];
    }
  }
  uint8_t digestIn[55];
  memcpy(digestIn, gInfo.otp_leakage_ma, 7u);
  memcpy(digestIn + 7u, gInfo.otp_opp_info, 48u);
  gInfo.otp_opp_crc32 = calcCrc32(digestIn, sizeof(digestIn));
  gInfo.otp_ready     = (gInfo.otp_chip_code == 0x3588u) ? 1u : 0u;
  return gInfo.otp_ready != 0u;
}

void commitPstoreRecordLocked() {
  if (!gPstoreVirt) return;
  auto *hdr = reinterpret_cast<FireflyPstoreRingHeader *>(gPstoreVirt);
  if (hdr->magic != FIREFLY_PSTORE_MAGIC || hdr->slot_capacity != FIREFLY_PSTORE_RING_SLOTS) {
    wcZeroWords(gPstoreVirt, sizeof(FireflyPstoreRingHeader));
    hdr->magic         = FIREFLY_PSTORE_MAGIC;
    hdr->version       = 262u;
    hdr->slot_capacity = FIREFLY_PSTORE_RING_SLOTS;
    hdr->write_seq     = 0u;
    hdr->head_slot     = 0u;
  }
  const uint32_t seq  = hdr->write_seq + 1u;
  const uint32_t slot = (seq - 1u) % FIREFLY_PSTORE_RING_SLOTS;
  FireflyPstoreRecord rec = {};
  rec.rec_magic     = FIREFLY_PSTORE_MAGIC;
  rec.seq           = seq;
  rec.timestamp_us  = nowUs();
  rec.pmu_pwr0      = gInfo.pmu_pwr_con0;
  rec.pmu_pwr1      = gInfo.pmu_pwr_con1;
  rec.pmu_repair    = gInfo.pmu_bisr_repair;
  rec.cru_ungated   = gInfo.cru_clocks_ungated;
  rec.wdt_comp_type = gInfo.wdt_comp_type;
  snprintf(rec.tag, sizeof(rec.tag), kPstoreFmt,
           seq, gInfo.unique_domains_powered, gInfo.unique_domains_total,
           gInfo.pmu_pwr_con0, gInfo.pmu_pwr_con1, gInfo.pmu_bisr_repair,
           gInfo.cru_clocks_ungated, gInfo.cru_clocks_total,
           gInfo.otp_chip_code, gInfo.otp_cpu_version, gInfo.wdt_comp_type);
  rec.rec_crc32 = calcCrc32(&rec, sizeof(rec));
  memcpy(&hdr->records[slot], &rec, sizeof(rec));
  hdr->write_seq    = seq;
  hdr->head_slot    = slot;
  hdr->header_crc32 = calcCrc32(hdr, 20u);
  dsb();
  gInfo.pstore_records_written = seq;
  gInfo.pstore_last_crc32      = rec.rec_crc32;
}

uint32_t auditHardwareLocked(bool wakeSafe, bool commitPstore) {
  if (wakeSafe) {
    wakeSafeEnabledDomainsLocked();
  }

  const uint32_t pwr0   = rd32(gPmu, kPmuPwr0);
  const uint32_t pwr1   = rd32(gPmu, kPmuPwr1);
  const uint32_t st     = rd32(gPmu, kPmuStatus);
  const uint32_t mem0   = rd32(gPmu, kPmuMemSt0);
  const uint32_t mem1   = rd32(gPmu, kPmuMemSt1);
  const uint32_t repair = rd32(gPmu, kPmuRepair);
  const uint32_t req0   = rd32(gPmu, kPmuReq0);
  const uint32_t ack0   = rd32(gPmu, kPmuAck0);
  const uint32_t idle0  = rd32(gPmu, kPmuIdle0);
  const uint32_t idle1  = rd32(gPmu, kPmuIdle1);

  gInfo.pmu_pwr_con0      = pwr0 & 0xffffu;
  gInfo.pmu_pwr_con1      = pwr1 & 0xffffu;
  gInfo.pmu_pwr_status    = st;
  gInfo.pmu_mem_status0   = mem0;
  gInfo.pmu_mem_status1   = mem1;
  gInfo.pmu_bisr_repair   = repair;
  gInfo.pmu_bus_idle_req0 = req0 & 0xffffu;
  gInfo.pmu_bus_idle_ack0 = ack0 & 0xffffu;
  gInfo.pmu_bus_idle_st0  = idle0 & 0xffffu;

  uint32_t dtsTot = 0u, dtsOn = 0u, uniqOn = 0u, uniqRep = 0u, uniqAct = 0u;
  for (uint32_t i = 0u; i < FIREFLY_PMU_UNIQUE_DOM_COUNT; ++i) {
    const PmuDomSpec &sp = kPmuDomSpecs[i];
    const uint32_t pReg = (sp.pwrReg == 0u) ? pwr0 : pwr1;
    const bool pOn  = ((pReg & (1u << sp.pwrBit)) == 0u);
    const bool rOn  = (sp.repairBit < 0) ? pOn : ((repair & (1u << static_cast<uint32_t>(sp.repairBit))) != 0u);
    bool bAct = pOn;
    if (sp.idleReg >= 0 && sp.idleBit >= 0) {
      const uint32_t iVal = (sp.idleReg == 0) ? idle0 : idle1;
      bAct = pOn && ((iVal & (1u << static_cast<uint32_t>(sp.idleBit))) == 0u);
    }
    dtsTot += sp.dtsNodes;
    if (pOn)  { ++uniqOn;  dtsOn += sp.dtsNodes; }
    if (rOn)  { ++uniqRep; }
    if (bAct) { ++uniqAct; }

    FireflyPmuDomainEntry &de = gInfo.domains[i];
    de.dt_domain_id   = sp.dtId;
    de.dts_node_count = sp.dtsNodes;
    de.powered_on     = pOn  ? 1u : 0u;
    de.repaired_on    = rOn  ? 1u : 0u;
    de.biu_active     = bAct ? 1u : 0u;
    de.pwr_reg_idx    = sp.pwrReg;
    de.pwr_bit        = sp.pwrBit;
    de.reserved0      = 0u;
  }
  gInfo.dts_nodes_total         = dtsTot;
  gInfo.dts_nodes_powered       = dtsOn;
  gInfo.unique_domains_total    = FIREFLY_PMU_UNIQUE_DOM_COUNT;
  gInfo.unique_domains_powered  = uniqOn;
  gInfo.unique_domains_repaired = uniqRep;
  gInfo.unique_domains_active   = uniqAct;

  // Top CRU 78 CLKGATE_CON + 78 SOFTRST_CON + 20 non-HDCP clock-gate-link nodes
  uint32_t ungated = 0u, deasserted = 0u, cruCrc = 0x811c9dc5u;
  for (uint32_t b = 0u; b < FIREFLY_CRU_GATE_BANK_COUNT; ++b) {
    const uint32_t gw = rd32(gCru, 0x0800u + b * 4u) & 0xffffu;
    const uint32_t rw = rd32(gCru, 0x0a00u + b * 4u) & 0xffffu;
    for (uint32_t bit = 0u; bit < 16u; ++bit) {
      if ((gw & (1u << bit)) == 0u) ++ungated;
      if ((rw & (1u << bit)) == 0u) ++deasserted;
    }
    cruCrc = (cruCrc ^ ((gw << 16) | rw)) * 0x01000193u;
  }
  uint32_t linksAct = 0u;
  for (uint32_t l = 0u; l < FIREFLY_CRU_GATE_LINK_COUNT; ++l) {
    const uint32_t gw = rd32(gCru, kCruLinkSpecs[l].off) & 0xffffu;
    if ((gw & (1u << kCruLinkSpecs[l].bit)) == 0u) ++linksAct;
  }
  gInfo.cru_gate_banks        = FIREFLY_CRU_GATE_BANK_COUNT;
  gInfo.cru_clocks_total      = FIREFLY_CRU_GATE_BANK_COUNT * 16u;
  gInfo.cru_clocks_ungated    = ungated;
  gInfo.cru_resets_deasserted = deasserted;
  gInfo.cru_gate_links_total  = FIREFLY_CRU_GATE_LINK_COUNT;
  gInfo.cru_gate_links_active = linksAct;
  gInfo.cru_gate_crc32        = cruCrc;

  // Non-secure OTPC 28-word (112 B) leakage + 8-domain OPP binning
  (void)readOtp112Locked();

  // DesignWare WDT0 (0xfeaf0000): ungate PCLK_WDT0 & TCLK_WDT0 (CLKGATE_CON15 bits 0..1) + deassert SRST (SOFTRST_CON15 bits 0..1), read-only!
  wr32(gCru, 0x083cu, 0x00030000u);
  wr32(gCru, 0x0a3cu, 0x00030000u);
  IODelay(5);
  gInfo.wdt_cr           = rd32(gWdt0, 0x00u);
  gInfo.wdt_torr         = rd32(gWdt0, 0x04u);
  gInfo.wdt_ccvr         = rd32(gWdt0, 0x08u);
  gInfo.wdt_comp_version = rd32(gWdt0, 0xf8u);
  gInfo.wdt_comp_type    = rd32(gWdt0, 0xfcu);

  if (commitPstore) {
    commitPstoreRecordLocked();
  }

  uint32_t crc = cruCrc ^ gInfo.otp_opp_crc32 ^ gInfo.wdt_comp_type ^
                 (uniqOn << 24) ^ (dtsOn << 16) ^ gInfo.pstore_last_crc32;
  return crc;
}

bool ensureInitLocked() {
  if (gInfo.ready) return true;
  if (!gCru)        gCru        = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCruPhys, 0x2000, kIOMapInhibitCache));
  if (!gPmu)        gPmu        = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmuPhys, 0x1000, kIOMapInhibitCache));
  if (!gWdt0)       gWdt0       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kWdt0Phys, 0x1000, kIOMapInhibitCache));
  if (!gOtp)        gOtp        = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kOtpPhys, 0x1000, kIOMapInhibitCache));
  if (!gPstoreVirt) gPstoreVirt = reinterpret_cast<uint8_t *>(mapKernelPhys(kPstorePhys, kPstoreBytes, kIOMapWriteCombineCache));
  if (!gCru || !gPmu || !gWdt0 || !gOtp || !gPstoreVirt) return false;

  gInfo.magic            = FIREFLY_PMUCRU_MAGIC;
  gInfo.pstore_phys_base = kPstorePhys;
  gInfo.last_crc32       = auditHardwareLocked(true, true);
  gInfo.ready            = (gInfo.dts_nodes_total == FIREFLY_PMU_DTS_NODE_COUNT &&
                            gInfo.unique_domains_powered >= 24u &&
                            gInfo.otp_ready == 1u &&
                            gInfo.wdt_comp_type == 0x44570120u &&
                            gInfo.pstore_records_written >= 1u) ? 1u : 0u;
  IOLog(kLogInit,
        gInfo.unique_domains_powered, gInfo.unique_domains_total,
        gInfo.dts_nodes_powered, gInfo.dts_nodes_total, gInfo.unique_domains_repaired,
        gInfo.cru_clocks_ungated, gInfo.cru_clocks_total,
        gInfo.cru_gate_links_active, gInfo.cru_gate_links_total,
        gInfo.otp_chip_code, gInfo.otp_cpu_version,
        gInfo.otp_leakage_ma[0], gInfo.otp_leakage_ma[4],
        gInfo.wdt_comp_type, gInfo.pstore_phys_base, gInfo.pstore_records_written);
  return gInfo.ready != 0u;
}

int pmOpenClose(dev_t, int, int, struct proc *) { return 0; }
int pmStop(void *, int) { return 0; }
int pmReset(int) { return 0; }
int pmSelect(dev_t, int, void *, struct proc *) { return 1; }
void pmStrategy(void *) {}

int pmRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }
  gInfo.last_crc32 = auditHardwareLocked(false, false);
  IOLockUnlock(gLock);
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_PMUCRU);

  char kbuf[1024] = {};
  size_t len = firefly_pmucru_format(kbuf, sizeof(kbuf) - 2u);
  kbuf[len++] = '\n';
  kbuf[len]   = 0;
  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<size_t>(off) >= len) return 0;
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  const int chunk = (static_cast<size_t>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail);
  return uiomove(kbuf + off, chunk, uio);
}

int pmWrite(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 8192) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }
  gInfo.last_crc32 = auditHardwareLocked(true, true);
  ++gInfo.total_runs;
  IOLockUnlock(gLock);

  char sink[256];
  while (resid > 0) {
    const int step = (resid > static_cast<user_ssize_t>(sizeof(sink))) ? static_cast<int>(sizeof(sink)) : static_cast<int>(resid);
    int err = uiomove(sink, step, uio);
    if (err) return err;
    resid -= step;
  }
  firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_PMUCRU);
  return 0;
}

int pmMmap(dev_t, int64_t off, int prot) {
  if (off == 0 && gLock) {
    IOLockLock(gLock);
    (void)ensureInitLocked();
    IOLockUnlock(gLock);
  }
  return firefly_cdev_mmap_slot(FIREFLY_CDEV_SLOT_PMUCRU, off, prot);
}

int pmIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }
  if (cmd == FIREFLY_PMUCRU_IOC_INFO) {
    gInfo.last_crc32 = auditHardwareLocked(true, false);
    memcpy(data, &gInfo, sizeof(FireflyPmuCruInfo));
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_PMUCRU);
    return 0;
  }
  if (cmd == FIREFLY_PMUCRU_IOC_AUDIT_BENCH) {
    auto *req = reinterpret_cast<FireflyPmuCruBenchReq *>(data);
    uint32_t iters = req->iters ? req->iters : 8u;
    if (iters > 64u) iters = 64u;
    const bool wakeSafe = (req->wake_safe_domains != 0u);
    const bool commitPs = (req->commit_pstore != 0u);
    const uint64_t t0 = nowUs();
    uint32_t crc = 0x811c9dc5u;
    for (uint32_t it = 0u; it < iters; ++it) {
      uint32_t stepCrc = auditHardwareLocked(wakeSafe && (it == 0u), commitPs && (it + 1u == iters));
      crc = (crc ^ (stepCrc + it)) * 0x01000193u;
    }
    uint64_t dt = nowUs() - t0;
    if (!dt) dt = 1ULL;
    ++gInfo.total_runs;
    gInfo.last_bench_us          = static_cast<uint32_t>(dt);
    gInfo.last_crc32             = crc;
    req->dts_nodes_powered       = gInfo.dts_nodes_powered;
    req->unique_domains_powered  = gInfo.unique_domains_powered;
    req->cru_clocks_ungated      = gInfo.cru_clocks_ungated;
    req->otp_chip_code           = gInfo.otp_chip_code;
    req->wdt_comp_type           = gInfo.wdt_comp_type;
    req->pstore_seq              = gInfo.pstore_records_written;
    req->elapsed_us              = gInfo.last_bench_us;
    req->crc32                   = crc;
    IOLockUnlock(gLock);
    firefly_cdev_sync_slot(FIREFLY_CDEV_SLOT_PMUCRU);
    return (req->unique_domains_powered >= 24u &&
            req->dts_nodes_powered >= 26u &&
            req->otp_chip_code == 0x3588u &&
            req->wdt_comp_type == 0x44570120u &&
            req->pstore_seq >= 1u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gPmuCruCdevsw = {
  pmOpenClose, pmOpenClose, pmRead, pmWrite,
  pmIoctl, pmStop, pmReset, nullptr,
  pmSelect, pmMmap, pmStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_pmucru_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  int major = cdevsw_add(-1, &gPmuCruCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevPmuCru);
  }
}

extern "C" void firefly_pmucru_start(void) {
  if (!gLock) gLock = IOLockAlloc();
}

extern "C" size_t firefly_pmucru_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  int n = snprintf(
      buf, cap, kSysctlFmt,
      gInfo.ready,
      gInfo.dts_nodes_powered, gInfo.dts_nodes_total ? gInfo.dts_nodes_total : FIREFLY_PMU_DTS_NODE_COUNT,
      gInfo.unique_domains_powered, gInfo.unique_domains_total ? gInfo.unique_domains_total : FIREFLY_PMU_UNIQUE_DOM_COUNT,
      gInfo.unique_domains_repaired, gInfo.unique_domains_active,
      gInfo.pmu_pwr_con0, gInfo.pmu_pwr_con1, gInfo.pmu_pwr_status,
      gInfo.pmu_bisr_repair, gInfo.pmu_bus_idle_st0,
      gInfo.cru_gate_banks ? gInfo.cru_gate_banks : FIREFLY_CRU_GATE_BANK_COUNT,
      gInfo.cru_clocks_ungated, gInfo.cru_clocks_total ? gInfo.cru_clocks_total : 1248u,
      gInfo.cru_resets_deasserted,
      gInfo.cru_gate_links_active, gInfo.cru_gate_links_total ? gInfo.cru_gate_links_total : FIREFLY_CRU_GATE_LINK_COUNT,
      gInfo.otp_ready, gInfo.otp_chip_code, gInfo.otp_cpu_version,
      gInfo.otp_leakage_ma[0], gInfo.otp_leakage_ma[1], gInfo.otp_leakage_ma[2],
      gInfo.otp_leakage_ma[3], gInfo.otp_leakage_ma[4], gInfo.otp_leakage_ma[5],
      gInfo.otp_leakage_ma[6], gInfo.otp_opp_crc32,
      gInfo.wdt_comp_type, gInfo.wdt_comp_version, gInfo.wdt_torr, gInfo.wdt_ccvr,
      gInfo.pstore_phys_base ? gInfo.pstore_phys_base : kPstorePhys,
      gInfo.pstore_records_written, gInfo.pstore_last_crc32,
      gInfo.total_runs, gInfo.last_bench_us);
  if (n < 0) return 0u;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1u);
}

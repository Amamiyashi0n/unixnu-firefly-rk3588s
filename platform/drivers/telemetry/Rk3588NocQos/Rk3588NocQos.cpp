#include <ptrauth.h>
// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588NocQos.cpp: Lazy Zero-g_io_map RK3588S 30-Block Enabled NoC/NIC-400 QoS Shapers,
//                   SCMI sram@10f000 Mailbox, 6/6-Ch 24 MHz 64-Bit RKTIMER,
//                   16-Bank Hardware-Verified GRF/IOC Syscon, /dev/rksensors + /dev/rknocqos &
//                   Unified 23/23 /dev/rk* Zero-Copy 16 KiB d_mmap Matrix

#include "Rk3588NocQos.h"
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <kern/clock.h>
#include <pexpert/pexpert.h>
#include <stdint.h>
#include <string.h>

#define FF_KCONST __attribute__((section("__DATA_CONST,__const")))

static_assert(sizeof(FireflyCdevMmapPage) == 16384u, "FireflyCdevMmapPage must equal 16 KiB");
static_assert(sizeof(FireflyCdevSummaryPage) == 16384u, "FireflyCdevSummaryPage must equal 16 KiB");

extern "C" {
struct uio;
struct proc;
typedef int32_t dev_t;
typedef uint32_t uid_t;
typedef uint32_t gid_t;
typedef int64_t user_ssize_t;
typedef int64_t off_t;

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
off_t uio_offset(struct uio *a_uio);

int rk3588_scmi_base(char vendor[17], char sub_vendor[17], uint32_t *implementation);
int rk3588_scmi_clock_version(uint32_t *version);
int rk3588_scmi_clock_count(unsigned *clocks);

size_t firefly_npu_format(char *buf, size_t cap);
size_t firefly_rga_format(char *buf, size_t cap);
size_t firefly_vpu_format(char *buf, size_t cap);
size_t firefly_jpegd_format(char *buf, size_t cap);
size_t firefly_dma_format(char *buf, size_t cap);
size_t firefly_rga2_format(char *buf, size_t cap);
size_t firefly_iep_format(char *buf, size_t cap);
size_t firefly_venc_format(char *buf, size_t cap);
size_t firefly_vdec_format(char *buf, size_t cap);
size_t firefly_av1d_format(char *buf, size_t cap);
size_t firefly_wireless_format(char *buf, size_t cap);
size_t firefly_gmac_format(char *buf, size_t cap);
size_t firefly_usb_format(char *buf, size_t cap);
size_t firefly_pciesata_format(char *buf, size_t cap);
size_t firefly_sdmmc_format(char *buf, size_t cap);
size_t firefly_spdif_format(char *buf, size_t cap);
size_t firefly_vdpu121_format(char *buf, size_t cap);
size_t firefly_typecdp_format(char *buf, size_t cap);
size_t firefly_vi_format(char *buf, size_t cap);
size_t firefly_boardio_format(char *buf, size_t cap);
size_t firefly_fabric_format(char *buf, size_t cap);
size_t firefly_sensors_format(char *buf, size_t cap);
size_t firefly_dvfs_format(char *buf, size_t cap);
size_t firefly_nocqos_format(char *buf, size_t cap);
size_t firefly_iommu_format(char *buf, size_t cap);
size_t firefly_pmucru_format(char *buf, size_t cap);
size_t firefly_gicphy_format(char *buf, size_t cap);
size_t firefly_emmcphy_format(char *buf, size_t cap);
size_t firefly_sramcpu_format(char *buf, size_t cap);
size_t firefly_vodphy_format(char *buf, size_t cap);
size_t firefly_vopusb_format(char *buf, size_t cap);
size_t firefly_gpuaud_format(char *buf, size_t cap);
size_t firefly_pvtmcap_format(char *buf, size_t cap);
size_t firefly_mipivi64_format(char *buf, size_t cap);
size_t firefly_usbsys64_format(char *buf, size_t cap);
size_t firefly_phpaud64_format(char *buf, size_t cap);
size_t firefly_crupll64_format(char *buf, size_t cap);
size_t firefly_pinnoc64_format(char *buf, size_t cap);
size_t firefly_gictmr64_format(char *buf, size_t cap);
extern struct cdevsw cdevsw[];
extern int nchrdev;
}

namespace {

const char FF_KCONST kDevNocQos[]  = "rknocqos";
const char FF_KCONST kDevSensors[] = "rksensors";
const char FF_KCONST kLogInit[] =
    "rk3588-nocqos: qos=%u/%u(on=%u,latch=%u) scmi=%s(impl=0x%x,clk=%u) timer=0x%x(%uHz) grf=%u/16 mmap=0x%08x\n";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u qos_audited=%u/%u qos_always_on=%u qos_latch=%u qos_p0=0x%x qos_m0=0x%x "
    "scmi_ready=%u scmi_vendor=%s scmi_impl=0x%x scmi_clks=%u "
    "timer_mask=0x%x timer_hz=%u t0=%llu t5=%llu grf_banks=%u/16 "
    "mmap_phys=0x%08x mmap_slots=%u mmap_calls=%llu sync_calls=%llu runs=%u last_us=%u";
const char FF_KCONST kSensorsJoinFmt[] = "%s | %s";
const char FF_KCONST kVendorFallback[] = "ROCKCHIP";

const char FF_KCONST kName0[]  = "rknpu";
const char FF_KCONST kName1[]  = "rkrga";
const char FF_KCONST kName2[]  = "rkvpu";
const char FF_KCONST kName3[]  = "rkjpegd";
const char FF_KCONST kName4[]  = "rkdma";
const char FF_KCONST kName5[]  = "rkrga2";
const char FF_KCONST kName6[]  = "rkiep";
const char FF_KCONST kName7[]  = "rkvenc";
const char FF_KCONST kName8[]  = "rkvdec";
const char FF_KCONST kName9[]  = "rkav1d";
const char FF_KCONST kName10[] = "rkwireless";
const char FF_KCONST kName11[] = "rkgmac";
const char FF_KCONST kName12[] = "rkusb";
const char FF_KCONST kName13[] = "rkpciesata";
const char FF_KCONST kName14[] = "rksdmmc";
const char FF_KCONST kName15[] = "rkspdif";
const char FF_KCONST kName16[] = "rkvdpu121";
const char FF_KCONST kName17[] = "rktypecdp";
const char FF_KCONST kName18[] = "rkvi";
const char FF_KCONST kName19[] = "rkboardio";
const char FF_KCONST kName20[] = "rkfabric";
const char FF_KCONST kName21[] = "rksensors";
const char FF_KCONST kName22[] = "rknocqos";
const char FF_KCONST kName23[] = "rkiommu";
const char FF_KCONST kName24[] = "rkpmucru";
const char FF_KCONST kName25[] = "rkgicphy";
const char FF_KCONST kName26[] = "rkemmcphy";
const char FF_KCONST kName27[] = "rksramcpu";
const char FF_KCONST kName28[] = "rkvodphy";
const char FF_KCONST kName29[] = "rkvopusb";
const char FF_KCONST kName30[] = "rkgpuaud";
const char FF_KCONST kName31[] = "rkpvtmcap";
const char FF_KCONST kName32[] = "rkmipivi64";
const char FF_KCONST kName33[] = "rkusbsys64";
const char FF_KCONST kName34[] = "rkphpaud64";
const char FF_KCONST kName35[] = "rkcrupll64";
const char FF_KCONST kName36[] = "rkpinnoc64";
const char FF_KCONST kName37[] = "rkgictmr64";

const char * const FF_KCONST kSlotNames[FIREFLY_CDEV_SLOT_COUNT] = {
  kName0,  kName1,  kName2,  kName3,  kName4,  kName5,
  kName6,  kName7,  kName8,  kName9,  kName10, kName11,
  kName12, kName13, kName14, kName15, kName16, kName17,
  kName18, kName19, kName20, kName21, kName22, kName23,
  kName24, kName25, kName26, kName27, kName28, kName29,
  kName30, kName31, kName32, kName33, kName34, kName35,
  kName36, kName37
};

const uint16_t FF_KCONST kUsb3Gates[13] = {
  512, 519, 567, 568, 569, 570, 594, 613, 616, 617, 686, 1234, 1237
};

constexpr uint64_t kCruPhys       = 0xfd7c0000ULL;
constexpr uint64_t kPhpTopCruPhys = 0xfd7c8000ULL;
constexpr uint64_t kPmu1CruPhys   = 0xfd7f0000ULL;
constexpr uint64_t kPmuPhys       = 0xfd8d8000ULL;
constexpr uint64_t kGrfArenaPhys  = 0xfd588000ULL;
constexpr uint64_t kGrfArenaSize  = 0x00078000ULL;
constexpr uint64_t kQosArenaPhys  = 0xfdf30000ULL;
constexpr uint64_t kQosArenaSize  = 0x00060000ULL;
constexpr uint64_t kTimerPhys     = 0xfeae0000ULL;
constexpr uint32_t kMmapArenaPhys    = FIREFLY_CDEV_MMAP_PHYS_BASE;
constexpr uint32_t kMmapArenaExtPhys = FIREFLY_CDEV_MMAP_PHYS_EXT;
constexpr uint32_t kMmapArenaSize    = 0x00080000u;
constexpr uint32_t kSummaryPagePhys = FIREFLY_CDEV_SUMMARY_PHYS;

constexpr uint32_t kPmuReq0       = 0x010cu;
constexpr uint32_t kPmuAck0       = 0x0118u;
constexpr uint32_t kPmuIdle0      = 0x0120u;
constexpr uint32_t kPmuPwr0       = 0x014cu;
constexpr uint32_t kPmuPwr1       = 0x0150u;
constexpr uint32_t kPmuStatus     = 0x0180u;
constexpr uint32_t kPmuMem0       = 0x01a0u;
constexpr uint32_t kPmuMemSt0     = 0x01f0u;
constexpr uint32_t kPmuMemSt1     = 0x01f8u;
constexpr uint32_t kPmuRepair     = 0x0290u;

struct QosSpec {
  uint32_t off;
  int8_t   pwrReg;    // -1 = none, 0 = PMU+0x14c, 1 = PMU+0x150
  int8_t   pwrBit;    // bit in pwrReg (0 == powered ON)
  int8_t   repairBit; // bit in PMU+0x290 (1 == repaired & ON)
  int8_t   idleBit;   // bit in PMU+0x120 (0 == BIU NOC active)
  uint8_t  alwaysOn;
  uint8_t  needGpuClk;
};

// 30 Enabled (status == "okay") RK3588S NIC-400 / NoC QoS Shapers
// (0 touches to disabled/fused blocks hdcp0, hdcp1, hdmirx, sdio, fec, vepu):
//   - 9 Core/Fabric Always-Active Shapers: USB3_1/USB3_0/HOST0/HOST1 (4), VOP M0/M1 (2), RKVENC0 M0..M2 (3)
//   - 21 Active Subsystem Shapers: RKVENC1 M0..M2 (3), GPU M0..M3 (4),
//                                  VDPU IEP/JPEGD/JPEGE0..3/RGA2_RO/WO/VDPU (9),
//                                  RGA3_0 (1), RGA3_1 (1), AV1 (1), RKVDEC0 (1), RKVDEC1 (1)
const QosSpec FF_KCONST kQosSpecs[30] = {
  // 9 Core/Fabric Always-Active Shapers
  { 0x0e000u,  1, 11, -1, -1, 1u, 0u },
  { 0x0e200u,  1, 11, -1, -1, 1u, 0u },
  { 0x0e400u,  1, 11, -1, -1, 1u, 0u },
  { 0x0e600u,  1, 11, -1, -1, 1u, 0u },
  { 0x52000u,  1,  1, 16, 13, 1u, 0u },
  { 0x52200u,  1,  1, 16, 13, 1u, 0u },
  { 0x30000u,  0,  6,  5,  4, 1u, 0u },
  { 0x30200u,  0,  6,  5,  4, 1u, 0u },
  { 0x30400u,  0,  6,  5,  4, 1u, 0u },
  // 3 RKVENC1 Shapers (PD_VENC1, status == "okay")
  { 0x31000u,  0,  7,  6,  5, 0u, 0u },
  { 0x31200u,  0,  7,  6,  5, 0u, 0u },
  { 0x31400u,  0,  7,  6,  5, 0u, 0u },
  // 4 Mali-G610 GPU Shapers (PD_GPU, status == "okay")
  { 0x05000u,  0,  0,  1,  0, 0u, 1u },
  { 0x05200u,  0,  0,  1,  0, 0u, 1u },
  { 0x05400u,  0,  0,  1,  0, 0u, 1u },
  { 0x05600u,  0,  0,  1,  0, 0u, 1u },
  // 9 VDPU Cluster Shapers (PD_VDPU, status == "okay")
  { 0x36000u,  0, 10,  9,  8, 0u, 0u },
  { 0x36200u,  0, 10,  9,  8, 0u, 0u },
  { 0x36400u,  0, 10,  9,  8, 0u, 0u },
  { 0x36600u,  0, 10,  9,  8, 0u, 0u },
  { 0x36800u,  0, 10,  9,  8, 0u, 0u },
  { 0x36a00u,  0, 10,  9,  8, 0u, 0u },
  { 0x36c00u,  0, 10,  9,  8, 0u, 0u },
  { 0x36e00u,  0, 10,  9,  8, 0u, 0u },
  { 0x37200u,  0, 10,  9,  8, 0u, 0u },
  // 2 RGA3 Shapers (PD_RGA30 & PD_RGA31, status == "okay")
  { 0x37000u,  0, 11, 10,  8, 0u, 0u },
  { 0x06000u,  1,  0, 15, 12, 0u, 0u },
  // 1 AV1 Shaper (PD_AV1, status == "okay")
  { 0x34000u,  0, 12, 11,  9, 0u, 0u },
  // 2 RKVDEC0/1 Shapers (PD_RKVDEC0 & PD_RKVDEC1, status == "okay")
  { 0x32000u,  0,  8,  7,  6, 0u, 0u },
  { 0x33000u,  0,  9,  8,  7, 0u, 0u },
};

struct GrfSpec {
  uint32_t off;
  int8_t   pwrReg;
  int8_t   pwrBit;
  int8_t   repairBit;
  int8_t   idleBit;
};

// 16 Hardware-Verified RK3588S GRF & IOC Syscon Banks (0xfd588000..0xfd5f8000):
//   pmu0_grf, pmu1_grf, sys_grf, vop_grf, vo0_grf, vo1_grf, usb_grf, php_grf,
//   pipe_phy0_grf, pipe_phy2_grf, usbdpphy0_grf, usb2phy0_grf, usb2phy2_grf,
//   usb2phy3_grf, pmu_ioc, bus_ioc
const GrfSpec FF_KCONST kGrfSpecs[16] = {
  { 0x00000u, -1, -1, -1, -1 },
  { 0x02000u, -1, -1, -1, -1 },
  { 0x04000u, -1, -1, -1, -1 },
  { 0x1c000u,  1,  1, 16, 13 },
  { 0x1e000u,  1,  2, 17, 14 },
  { 0x20000u,  1,  3, 18, 15 },
  { 0x24000u,  1, 11, -1, -1 },
  { 0x28000u,  1,  5, -1, -1 },
  { 0x34000u,  1,  5, -1, -1 },
  { 0x3c000u,  1,  5, -1, -1 },
  { 0x40000u, -1, -1, -1, -1 },
  { 0x48000u, -1, -1, -1, -1 },
  { 0x50000u, -1, -1, -1, -1 },
  { 0x54000u, -1, -1, -1, -1 },
  { 0x68000u, -1, -1, -1, -1 },
  { 0x70000u, -1, -1, -1, -1 },
};

IOLock *gLock     = nullptr;
IOLock *gMmapLock = nullptr;
volatile uint32_t *gCru       = nullptr;
volatile uint32_t *gPhpTopCru = nullptr;
volatile uint32_t *gPmu1Cru   = nullptr;
volatile uint32_t *gPmu       = nullptr;
volatile uint32_t *gGrf       = nullptr;
volatile uint32_t *gQos       = nullptr;
volatile uint32_t *gTimer     = nullptr;
uint8_t *gMmapVirt                   = nullptr;
uint8_t *gMmapVirtExt                = nullptr;
FireflyCdevSummaryPage *gSummaryVirt = nullptr;

inline FireflyCdevMmapPage *slotPagePtr(uint32_t slot) {
  if (slot < 32u) {
    return gMmapVirt ? reinterpret_cast<FireflyCdevMmapPage *>(gMmapVirt + slot * FIREFLY_CDEV_MMAP_PAGE_BYTES) : nullptr;
  }
  if (slot < 64u) {
    return gMmapVirtExt ? reinterpret_cast<FireflyCdevMmapPage *>(gMmapVirtExt + (slot - 32u) * FIREFLY_CDEV_MMAP_PAGE_BYTES) : nullptr;
  }
  return nullptr;
}

FireflyNocQosInfo gInfo = {};
uint64_t gTotalMmapCalls = 0ULL;
uint64_t gTotalSyncCalls = 0ULL;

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

uint32_t calcCrc32Bytes(const char *p, size_t len) {
  uint32_t crc = 0xffffffffu;
  for (size_t i = 0; i < len; ++i) {
    crc ^= static_cast<uint8_t>(p[i]);
    for (unsigned b = 0; b < 8u; ++b) {
      const uint32_t mask = -(crc & 1u);
      crc = (crc >> 1u) ^ (0xedb88320u & mask);
    }
  }
  return ~crc;
}

bool isDomainSafe(uint32_t pwr0, uint32_t pwr1, uint32_t repair, uint32_t idle0,
                  int8_t pwrReg, int8_t pwrBit, int8_t repairBit, int8_t idleBit) {
  if (pwrReg == 0 && pwrBit >= 0 && (pwr0 & (1u << static_cast<uint32_t>(pwrBit))) != 0u) return false;
  if (pwrReg == 1 && pwrBit >= 0 && (pwr1 & (1u << static_cast<uint32_t>(pwrBit))) != 0u) return false;
  if (repairBit >= 0 && (repair & (1u << static_cast<uint32_t>(repairBit))) == 0u) return false;
  if (idleBit >= 0 && (idle0 & (1u << static_cast<uint32_t>(idleBit))) != 0u) return false;
  return true;
}

bool powerOnDomainExLocked(uint32_t pwrOff, uint32_t pwrBit, int statusBit, int memBit, int repairBit, int idleBit) {
  const uint32_t pwrReg = kPmuPwr0 + pwrOff;
  const uint32_t memPwrReg = kPmuMem0 + pwrOff;
  const bool stAlready = (statusBit < 0) || ((rd32(gPmu, kPmuStatus) & (1u << static_cast<uint32_t>(statusBit))) == 0u);
  const bool rpAlready = (repairBit < 0) || ((rd32(gPmu, kPmuRepair) & (1u << static_cast<uint32_t>(repairBit))) != 0u);
  const bool idAlready = (idleBit < 0)   || ((rd32(gPmu, kPmuIdle0) & (1u << static_cast<uint32_t>(idleBit))) == 0u);
  const bool pwAlready = ((rd32(gPmu, pwrReg) & (1u << pwrBit)) == 0u);
  if (stAlready && rpAlready && idAlready && pwAlready) {
    if (memBit >= 0) {
      wr32(gPmu, memPwrReg, (1u << (pwrBit + 16u)));
      IODelay(10);
    }
    return true;
  }

  if (memBit >= 0 && (rd32(gPmu, pwrReg) & (1u << pwrBit))) {
    const uint32_t mMask = 1u << static_cast<uint32_t>(memBit);
    if (((rd32(gPmu, kPmuMemSt0) & mMask) == 0u) || ((rd32(gPmu, kPmuMemSt1) & mMask) == 0u)) {
      wr32(gPmu, memPwrReg, (1u << (pwrBit + 16u)) | (1u << pwrBit));
      IODelay(20);
    }
    wr32(gPmu, memPwrReg, (1u << (pwrBit + 16u)));
    IODelay(20);
  }

  wr32(gPmu, pwrReg, (1u << (pwrBit + 16u)));
  for (unsigned w = 0; w < 4000u; ++w) {
    const bool stOk = (statusBit < 0) || ((rd32(gPmu, kPmuStatus) & (1u << static_cast<uint32_t>(statusBit))) == 0u);
    const bool rpOk = (repairBit < 0) || ((rd32(gPmu, kPmuRepair) & (1u << static_cast<uint32_t>(repairBit))) != 0u);
    if (stOk && rpOk) break;
    IODelay(5);
  }

  if (memBit >= 0) {
    wr32(gPmu, memPwrReg, (1u << (pwrBit + 16u)));
    const uint32_t mMask = 1u << static_cast<uint32_t>(memBit);
    for (unsigned w = 0; w < 800u; ++w) {
      if (((rd32(gPmu, kPmuMemSt0) & mMask) == 0u) && ((rd32(gPmu, kPmuMemSt1) & mMask) == 0u)) break;
      IODelay(5);
    }
  }

  if (repairBit >= 0 && ((rd32(gPmu, kPmuRepair) & (1u << static_cast<uint32_t>(repairBit))) == 0u)) {
    return false;
  }

  if (idleBit >= 0) {
    const uint32_t reqOff = kPmuReq0 + (static_cast<uint32_t>(idleBit) / 16u) * 4u;
    const uint32_t reqShift = (static_cast<uint32_t>(idleBit) % 16u) + 16u;
    wr32(gPmu, reqOff, 1u << reqShift);
    for (unsigned w = 0; w < 4000u; ++w) {
      if (((rd32(gPmu, kPmuAck0) & (1u << static_cast<uint32_t>(idleBit))) == 0u) &&
          ((rd32(gPmu, kPmuIdle0) & (1u << static_cast<uint32_t>(idleBit))) == 0u)) {
        return true;
      }
      IODelay(5);
    }
    return false;
  }
  return true;
}

size_t formatRksensorsCombined(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  char sbuf[640] = {};
  char dbuf[384] = {};
  (void)firefly_sensors_format(sbuf, sizeof(sbuf));
  (void)firefly_dvfs_format(dbuf, sizeof(dbuf));
  int n = snprintf(buf, cap, kSensorsJoinFmt, sbuf, dbuf);
  if (n < 0) return 0u;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1u);
}

size_t formatBySlot(uint32_t slot, char *buf, size_t cap) {
  switch (slot) {
    case FIREFLY_CDEV_SLOT_NPU:      return firefly_npu_format(buf, cap);
    case FIREFLY_CDEV_SLOT_RGA:      return firefly_rga_format(buf, cap);
    case FIREFLY_CDEV_SLOT_VPU:      return firefly_vpu_format(buf, cap);
    case FIREFLY_CDEV_SLOT_JPEGD:    return firefly_jpegd_format(buf, cap);
    case FIREFLY_CDEV_SLOT_DMA:      return firefly_dma_format(buf, cap);
    case FIREFLY_CDEV_SLOT_RGA2:     return firefly_rga2_format(buf, cap);
    case FIREFLY_CDEV_SLOT_IEP:      return firefly_iep_format(buf, cap);
    case FIREFLY_CDEV_SLOT_VENC:     return firefly_venc_format(buf, cap);
    case FIREFLY_CDEV_SLOT_VDEC:     return firefly_vdec_format(buf, cap);
    case FIREFLY_CDEV_SLOT_AV1D:     return firefly_av1d_format(buf, cap);
    case FIREFLY_CDEV_SLOT_WIRELESS: return firefly_wireless_format(buf, cap);
    case FIREFLY_CDEV_SLOT_GMAC:     return firefly_gmac_format(buf, cap);
    case FIREFLY_CDEV_SLOT_USB:      return firefly_usb_format(buf, cap);
    case FIREFLY_CDEV_SLOT_PCIESATA: return firefly_pciesata_format(buf, cap);
    case FIREFLY_CDEV_SLOT_SDMMC:    return firefly_sdmmc_format(buf, cap);
    case FIREFLY_CDEV_SLOT_SPDIF:    return firefly_spdif_format(buf, cap);
    case FIREFLY_CDEV_SLOT_VDPU121:  return firefly_vdpu121_format(buf, cap);
    case FIREFLY_CDEV_SLOT_TYPECDP:  return firefly_typecdp_format(buf, cap);
    case FIREFLY_CDEV_SLOT_VI:       return firefly_vi_format(buf, cap);
    case FIREFLY_CDEV_SLOT_BOARDIO:  return firefly_boardio_format(buf, cap);
    case FIREFLY_CDEV_SLOT_FABRIC:   return firefly_fabric_format(buf, cap);
    case FIREFLY_CDEV_SLOT_SENSORS:  return formatRksensorsCombined(buf, cap);
    case FIREFLY_CDEV_SLOT_NOCQOS:   return firefly_nocqos_format(buf, cap);
    case FIREFLY_CDEV_SLOT_IOMMU:    return firefly_iommu_format(buf, cap);
    case FIREFLY_CDEV_SLOT_PMUCRU:   return firefly_pmucru_format(buf, cap);
    case FIREFLY_CDEV_SLOT_GICPHY:   return firefly_gicphy_format(buf, cap);
    case FIREFLY_CDEV_SLOT_EMMCPHY:  return firefly_emmcphy_format(buf, cap);
    case FIREFLY_CDEV_SLOT_SRAMCPU:  return firefly_sramcpu_format(buf, cap);
    case FIREFLY_CDEV_SLOT_VODPHY:   return firefly_vodphy_format(buf, cap);
    case FIREFLY_CDEV_SLOT_VOPUSB:   return firefly_vopusb_format(buf, cap);
    case FIREFLY_CDEV_SLOT_GPUAUD:   return firefly_gpuaud_format(buf, cap);
    case FIREFLY_CDEV_SLOT_PVTMCAP:  return firefly_pvtmcap_format(buf, cap);
    case FIREFLY_CDEV_SLOT_MIPIVI64: return firefly_mipivi64_format(buf, cap);
    case FIREFLY_CDEV_SLOT_USBSYS64: return firefly_usbsys64_format(buf, cap);
    case FIREFLY_CDEV_SLOT_PHPAUD64: return firefly_phpaud64_format(buf, cap);
    case FIREFLY_CDEV_SLOT_CRUPLL64: return firefly_crupll64_format(buf, cap);
    case FIREFLY_CDEV_SLOT_PINNOC64: return firefly_pinnoc64_format(buf, cap);
    case FIREFLY_CDEV_SLOT_GICTMR64: return firefly_gictmr64_format(buf, cap);
    default: return 0u;
  }
}

bool ensureMmapArenaLocked() {
  if (gMmapVirt && gMmapVirtExt && gSummaryVirt) return true;
  if (!gMmapVirt) {
    gMmapVirt = reinterpret_cast<uint8_t *>(
        mapKernelPhys(kMmapArenaPhys, kMmapArenaSize, kIOMapWriteCombineCache));
    if (!gMmapVirt) return false;
    bzero(gMmapVirt, kMmapArenaSize);
  }
  if (!gMmapVirtExt) {
    gMmapVirtExt = reinterpret_cast<uint8_t *>(
        mapKernelPhys(kMmapArenaExtPhys, kMmapArenaSize, kIOMapWriteCombineCache));
    if (!gMmapVirtExt) return false;
    bzero(gMmapVirtExt, kMmapArenaSize);
  }
  if (!gSummaryVirt) {
    gSummaryVirt = reinterpret_cast<FireflyCdevSummaryPage *>(
        mapKernelPhys(kSummaryPagePhys, FIREFLY_CDEV_MMAP_PAGE_BYTES, kIOMapWriteCombineCache));
    if (!gSummaryVirt) return false;
    bzero(gSummaryVirt, FIREFLY_CDEV_MMAP_PAGE_BYTES);
  }
  auto *sum = gSummaryVirt;
  sum->magic      = FIREFLY_CDEV_SUMMARY_MAGIC;
  sum->version    = FIREFLY_CDEV_MMAP_VERSION;
  sum->slot_count = FIREFLY_CDEV_SLOT_COUNT;
  for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
    auto *pg = slotPagePtr(s);
    if (!pg) return false;
    pg->magic     = FIREFLY_CDEV_MMAP_MAGIC;
    pg->version   = FIREFLY_CDEV_MMAP_VERSION;
    pg->slot_id   = s;
    pg->page_phys = firefly_cdev_slot_phys(s);
    strlcpy(pg->dev_name, kSlotNames[s], sizeof(pg->dev_name));
    sum->slots[s].slot_id   = s;
    sum->slots[s].page_phys = pg->page_phys;
    strlcpy(sum->slots[s].dev_name, kSlotNames[s], sizeof(sum->slots[s].dev_name));
  }
  dsb();
  return true;
}

void syncSlotUnlocked(uint32_t slot) {
  if (slot >= FIREFLY_CDEV_SLOT_COUNT) return;
  char tmp[1960];
  bzero(tmp, sizeof(tmp));
  const size_t tlen = formatBySlot(slot, tmp, sizeof(tmp) - 1u);
  const uint32_t crc = calcCrc32Bytes(tmp, tlen);
  const uint64_t ts  = nowUs();

  if (!gMmapLock) return;
  IOLockLock(gMmapLock);
  if (ensureMmapArenaLocked()) {
    auto *pg  = slotPagePtr(slot);
    if (!pg) { IOLockUnlock(gMmapLock); return; }
    auto *sum = gSummaryVirt;
    memcpy(pg->telemetry, tmp, tlen + 1u);
    pg->telemetry_len   = static_cast<uint32_t>(tlen);
    pg->telemetry_crc32 = crc;
    pg->timestamp_us    = ts;
    pg->ready           = (tlen > 0u) ? 1u : 0u;
    if (pg->mbox.user_magic == FIREFLY_CDEV_MBOX_MAGIC) {
      const uint32_t ulen = pg->mbox.user_len;
      if (ulen <= sizeof(pg->mbox.user_payload)) {
        const uint32_t mcrc = calcCrc32Bytes(pg->mbox.user_payload, ulen);
        pg->mbox.kern_ack_crc32  = mcrc;
        pg->mbox.kern_ack_status = (mcrc == pg->mbox.user_crc32) ? 1u : 2u;
      } else {
        pg->mbox.kern_ack_crc32  = 0u;
        pg->mbox.kern_ack_status = 2u;
      }
      pg->mbox.kern_ack_seq = pg->mbox.user_seq;
    }
    dsb();
    const uint32_t seq = pg->update_seq + 1u;
    pg->update_seq = seq;

    sum->slots[slot].ready           = pg->ready;
    sum->slots[slot].update_seq      = seq;
    sum->slots[slot].telemetry_len   = pg->telemetry_len;
    sum->slots[slot].telemetry_crc32 = crc;
    uint32_t act = 0u;
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      if (sum->slots[s].update_seq > 0u) ++act;
    }
    sum->active_slots     = act;
    sum->total_sync_calls = ++gTotalSyncCalls;
    dsb();
  }
  IOLockUnlock(gMmapLock);
}

uint64_t readTimer64Chan(uint32_t ch) {
  const uint32_t base = ch * 0x20u;
  uint32_t hi1 = rd32(gTimer, base + 0x0cu);
  uint32_t lo  = rd32(gTimer, base + 0x08u);
  uint32_t hi2 = rd32(gTimer, base + 0x0cu);
  if (hi1 != hi2) lo = rd32(gTimer, base + 0x08u);
  return (static_cast<uint64_t>(hi2) << 32) | lo;
}

uint32_t auditQosAndGrfLocked(uint32_t *outCrc) {
  const uint32_t pwr0    = rd32(gPmu, kPmuPwr0);
  const uint32_t pwr1    = rd32(gPmu, kPmuPwr1);
  const uint32_t repair  = rd32(gPmu, kPmuRepair);
  const uint32_t idle0   = rd32(gPmu, kPmuIdle0);
  const uint32_t gpuGate = rd32(gCru, 0x0908u);

  uint32_t audited  = 0u;
  uint32_t alwaysOk = 0u;
  uint32_t crc      = 0x811c9dc5u;

  for (unsigned i = 0; i < 30u; ++i) {
    const QosSpec &qs = kQosSpecs[i];
    if (!isDomainSafe(pwr0, pwr1, repair, idle0, qs.pwrReg, qs.pwrBit, qs.repairBit, qs.idleBit)) {
      continue;
    }
    if (qs.needGpuClk && ((gpuGate & ((1u << 1) | (1u << 4))) != 0u)) {
      continue;
    }
    const uint32_t base = qs.off;
    const uint32_t prio = rd32(gQos, base + 0x08u);
    const uint32_t mode = rd32(gQos, base + 0x0cu);
    const uint32_t bw   = rd32(gQos, base + 0x10u);
    const uint32_t sat  = rd32(gQos, base + 0x14u);
    if (prio != 0xffffffffu) {
      ++audited;
      if (qs.alwaysOn) ++alwaysOk;
      if (i < 8u) {
        gInfo.qos_sample_prio[i] = prio;
        gInfo.qos_sample_mode[i] = mode;
      }
      crc = (crc ^ (prio + (mode << 8) + bw + sat + i)) * 0x01000193u;
    }
  }

  gInfo.qos_latch_ok = 0u;
  if (isDomainSafe(pwr0, pwr1, repair, idle0, 1, 11, -1, -1)) {
    const uint32_t usbQosPrioOff = 0x0e200u + 0x08u; // qos_usb3_0 PRIORITY
    const uint32_t savedPrio = rd32(gQos, usbQosPrioOff);
    const uint32_t testPrio  = (savedPrio & ~0x0303u) | (((savedPrio & 0x3u) == 0x2u) ? 0x0101u : 0x0202u);
    wr32(gQos, usbQosPrioOff, testPrio);
    const uint32_t latchedPrio = rd32(gQos, usbQosPrioOff);
    wr32(gQos, usbQosPrioOff, savedPrio);
    gInfo.qos_latch_ok = ((latchedPrio & 0x0303u) == (testPrio & 0x0303u)) ? 1u : 0u;
  }
  gInfo.qos_active_audited = audited;
  gInfo.qos_always_on_ok   = alwaysOk;

  uint32_t grfOk = 0u;
  for (unsigned b = 0; b < 16u; ++b) {
    const GrfSpec &gs = kGrfSpecs[b];
    if (!isDomainSafe(pwr0, pwr1, repair, idle0, gs.pwrReg, gs.pwrBit, gs.repairBit, gs.idleBit)) {
      continue;
    }
    const uint32_t v = rd32(gGrf, gs.off);
    if (v != 0xffffffffu) ++grfOk;
    crc = (crc ^ (v + b)) * 0x01000193u;
  }
  gInfo.grf_ioc_banks_ok = grfOk;
  gInfo.pmu1_soc_con0    = rd32(gGrf, 0x02000u);
  gInfo.sys_grf_chip_id  = rd32(gGrf, 0x04000u);

  uint64_t tA[6] = {};
  for (uint32_t c = 0; c < 6u; ++c) tA[c] = readTimer64Chan(c);
  IODelay(15);
  uint32_t tMask = 0u;
  for (uint32_t c = 0; c < 6u; ++c) {
    const uint64_t tB = readTimer64Chan(c);
    gInfo.timer_ticks[c] = tB;
    if (tB != tA[c]) tMask |= (1u << c);
    crc = (crc ^ static_cast<uint32_t>(tB)) * 0x01000193u;
  }
  gInfo.timer_online_mask = tMask;
  if (outCrc) *outCrc = crc;
  return audited;
}

void wakeActiveQosFabricsLocked() {
  // 1. PMU1CRU & Top CRU IOC / USBDPPHY0_GRF / USB2PHY0..3_GRF / BUS_IOC / PMU_IOC gates
  wr32(gPmu1Cru, 0x0808u, 0x0180u << 16);
  wr32(gPmu1Cru, 0x0810u, 0x0808u << 16);
  wr32(gPmu1Cru, 0x0814u, 0x0060u << 16);
  if (rd32(gPmu1Cru, 0x0a10u) & 0x0078u) wr32(gPmu1Cru, 0x0a10u, 0x0078u << 16);

  wr32(gCru, 0x080cu, 0xc000u << 16);
  wr32(gCru, 0x0810u, 0x0018u << 16);
  wr32(gCru, 0x0840u, 0xc01fu << 16);
  wr32(gCru, 0x0844u, 0x003fu << 16);
  if (rd32(gCru, 0x0a0cu) & 0xc000u) wr32(gCru, 0x0a0cu, 0xc000u << 16);
  if (rd32(gCru, 0x0a10u) & 0x0018u) wr32(gCru, 0x0a10u, 0x0018u << 16);

  // 2. PD_USB & USB3/USB2 Host NIU + usb_grf + pipe_phy2_grf gates
  wr32(gCru, 0x08a8u, 0xffff0000u);
  wr32(gCru, 0x08acu, 0x00ff0000u);
  for (unsigned i = 0; i < 13u; ++i) {
    const uint16_t g = kUsb3Gates[i];
    const uint32_t off = 0x0800u + (static_cast<uint32_t>(g / 16u) * 4u);
    const uint32_t bit = 1u << (g % 16u);
    wr32(gCru, off, bit << 16);
  }
  if (rd32(gCru, 0x0a8cu) & (1u << 7)) wr32(gCru, 0x0a8cu, 1u << (7 + 16));

  // 3. PD_PHP & PD_PCIE + php_grf + pipe_phy0_grf gates
  wr32(gPmu, 0x0150u, (1u << 21) | (1u << 23));
  IODelay(20);
  wr32(gPhpTopCru, 0x0800u, (1u << 17) | (1u << 25) | (1u << 21) | (1u << 18));
  wr32(gPhpTopCru, 0x0a00u, (1u << 21) | (1u << 18));
  wr32(gCru, 0x0880u, 0xffff0000u);
  wr32(gCru, 0x0884u, (1u << 27) | (1u << 22));
  wr32(gCru, 0x0888u, (1u << 21) | (1u << 16));
  wr32(gCru, 0x0894u, ((1u << 0) | (1u << 4) | (1u << 7) | (1u << 10)) << 16);
  wr32(gCru, 0x0898u, (1u << 29) | (1u << (3 + 16)) | (1u << (6 + 16)));
  wr32(gCru, 0x0934u, ((1u << 0) | (1u << 3)) << 16);

  // 4. PD_VOP, PD_VO0 (vo0_grf @ 0x08dc) & PD_VO1 (vo1_grf @ 0x08ec) NIU/GRF gates
  if (rd32(gPmu, 0x0150u) & 0x000eu) {
    wr32(gPmu, 0x0150u, 0x000eu << 16);
    IODelay(25);
  }
  wr32(gCru, 0x08d0u, 0x03ff0000u);
  wr32(gCru, 0x08dcu, 0xffff0000u);
  wr32(gCru, 0x08e0u, 0x01540000u);
  wr32(gCru, 0x08ecu, 0xffff0000u);
  wr32(gCru, 0x08f0u, 0xffff0000u);
  wr32(gCru, 0x08f8u, (((1u << 12) | (0xfu << 6)) << 16));

  // 5. PD_GPU NIU gates if PD_GPU is already powered ON
  if ((rd32(gPmu, kPmuRepair) & (1u << 1)) != 0u) {
    wr32(gCru, 0x0908u, ((1u << 1) | (1u << 4) | (1u << 6) | (1u << 7)) << 16);
  }

  // 6. PD_VCODEC -> PD_VDPU (9 QoS), PD_RGA30 (1), PD_AV1 (1), PD_VENC0 (3), PD_VENC1 (3), PD_RKVDEC0/1 (2) & PD_RGA31 (1)
  wr32(gCru, 0x08b0u, 0xffff0000u);
  wr32(gCru, 0x08b4u, 0x1fff0000u);
  wr32(gCru, 0x0300u + 174u * 4u, 0xffff0000u | (1u << 9) | 1u);
  wr32(gCru, 0x0930u, 0x007f0000u);
  IODelay(20);

  const bool pdVcodec = powerOnDomainExLocked(0x0u, 2u, 2, -1, -1, -1);
  if (pdVcodec) {
    if (powerOnDomainExLocked(0x0u, 10u, -1, 18, 9, 8)) {
      wr32(gCru, 0x048cu, ((0x3fu << 7u) << 16u) | (1u << 7u));
      wr32(gCru, 0x0490u, (0xffffu << 16u) | (1u << 8u) | 0x01u);
      wr32(gCru, 0x08b0u, 0xffff0000u);
      wr32(gCru, 0x08b4u, 0x03ff0000u);
      wr32(gCru, 0x0ab0u, 0xfff00000u);
      wr32(gCru, 0x0ab4u, 0x03ff0000u);
      IODelay(15);

      if (powerOnDomainExLocked(0x0u, 11u, -1, 19, 10, -1)) {
        wr32(gCru, 0x0300u + 100u * 4u, (0xff00u << 16) | (0u << 13) | (1u << 8));
        wr32(gCru, 0x08b4u, 0x1c000000u);
        IODelay(10);
        wr32(gCru, 0x0ab4u, 0x1c000000u);
      }
      if (powerOnDomainExLocked(0x0u, 12u, -1, 20, 11, 9)) {
        wr32(gCru, 0x058cu, (0x01ffu << 16) | 0x0082u);
        wr32(gCru, 0x0910u, 0x003f0000u);
        IODelay(10);
        wr32(gCru, 0x0b10u, 0x00360000u);
      }
      if (powerOnDomainExLocked(0x0u, 8u, -1, 16, 7, 6)) {
        wr32(gCru, 0x0464u, 0xffff0204u);
        wr32(gCru, 0x0468u, 0x1fff0041u);
        wr32(gCru, 0x046cu, 0x003f0001u);
        wr32(gCru, 0x08a0u, 0x03ff0000u);
        IODelay(10);
        wr32(gCru, 0x0aa0u, 0x03fc0000u);
      }
      if (powerOnDomainExLocked(0x0u, 9u, -1, 17, 8, 7)) {
        wr32(gCru, 0x0474u, 0x7fff0204u);
        wr32(gCru, 0x0478u, 0x1fff0081u);
        wr32(gCru, 0x08a4u, 0x01ff0000u);
        IODelay(10);
        wr32(gCru, 0x0aa4u, 0x01fc0000u);
      }
    }
    if (powerOnDomainExLocked(0x0u, 6u, -1, 14, 5, 4)) {
      wr32(gCru, 0x0498u, 0xffff0204u);
      wr32(gCru, 0x08bcu, 0x007f0000u);
      IODelay(10);
      wr32(gCru, 0x0abcu, 0x007c0000u);
    }
    if (powerOnDomainExLocked(0x0u, 7u, -1, 15, 6, 5)) {
      wr32(gCru, 0x04a0u, 0xffff0204u);
      wr32(gCru, 0x08c0u, 0x007f0000u);
      IODelay(10);
      wr32(gCru, 0x0ac0u, 0x007c0000u);
    }
  }

  if (powerOnDomainExLocked(0x4u, 0u, -1, 24, 15, 12)) {
    wr32(gCru, 0x0930u, 0x007f0000u);
    IODelay(10);
    wr32(gCru, 0x0b30u, 0x007c0000u);
  }
  IODelay(20);
}

bool ensureInitLocked() {
  if (gInfo.ready) return true;
  if (!gCru)       gCru       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCruPhys, 0x4000, kIOMapInhibitCache));
  if (!gPhpTopCru) gPhpTopCru = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPhpTopCruPhys, 0x4000, kIOMapInhibitCache));
  if (!gPmu1Cru)   gPmu1Cru   = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmu1CruPhys, 0x4000, kIOMapInhibitCache));
  if (!gPmu)       gPmu       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmuPhys, 0x4000, kIOMapInhibitCache));
  if (!gGrf)       gGrf       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kGrfArenaPhys, kGrfArenaSize, kIOMapInhibitCache));
  if (!gQos)       gQos       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kQosArenaPhys, kQosArenaSize, kIOMapInhibitCache));
  if (!gTimer)     gTimer     = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kTimerPhys, 0x4000, kIOMapInhibitCache));
  if (!gCru || !gPhpTopCru || !gPmu1Cru || !gPmu || !gGrf || !gQos || !gTimer) return false;

  gInfo.magic           = FIREFLY_NOCQOS_MAGIC;
  gInfo.mmap_arena_phys = kMmapArenaPhys;
  gInfo.mmap_slot_count = FIREFLY_CDEV_SLOT_COUNT;
  gInfo.qos_total_dts   = 48u;
  gInfo.timer_hz        = 24000000u;

  wr32(gCru, 0x03f0u, (1u << (2u + 16u)));
  wr32(gCru, 0x083cu, (0xf000u << 16u));
  wr32(gCru, 0x0840u, (0x001fu << 16u));
  wr32(gCru, 0x0a3cu, (0x8000u << 16u));
  wr32(gCru, 0x0a40u, (0x001fu << 16u));
  IODelay(10);

  for (uint32_t c = 0; c < 6u; ++c) {
    const uint32_t base = c * 0x20u;
    if ((rd32(gTimer, base + 0x10u) & 1u) == 0u) {
      wr32(gTimer, base + 0x10u, 0u);
      wr32(gTimer, base + 0x00u, 0xffffffffu);
      wr32(gTimer, base + 0x04u, 0xffffffffu);
      wr32(gTimer, base + 0x18u, 1u);
      wr32(gTimer, base + 0x10u, 1u);
    }
  }
  IODelay(15);

  char vendor[17] = {};
  char subVendor[17] = {};
  uint32_t impl = 0u, clkVer = 0u;
  unsigned clkCnt = 0u;
  if (rk3588_scmi_base(vendor, subVendor, &impl) == 0) {
    (void)rk3588_scmi_clock_version(&clkVer);
    (void)rk3588_scmi_clock_count(&clkCnt);
    gInfo.scmi_ready     = 1u;
    gInfo.scmi_impl_ver  = impl;
    gInfo.scmi_clk_ver   = clkVer;
    gInfo.scmi_clk_count = static_cast<uint32_t>(clkCnt);
    strlcpy(gInfo.scmi_vendor, vendor[0] ? vendor : kVendorFallback, sizeof(gInfo.scmi_vendor));
  }

  wakeActiveQosFabricsLocked();

  uint32_t crc = 0u;
  const uint32_t qosOk = auditQosAndGrfLocked(&crc);
  gInfo.last_crc32 = crc;
  gInfo.ready = (qosOk >= 24u && gInfo.qos_always_on_ok == 9u && gInfo.qos_latch_ok == 1u &&
                 gInfo.timer_online_mask == 0x3fu && gInfo.grf_ioc_banks_ok == 16u) ? 1u : 0u;

  printf(kLogInit,
         gInfo.qos_active_audited, gInfo.qos_total_dts, gInfo.qos_always_on_ok, gInfo.qos_latch_ok,
         gInfo.scmi_vendor[0] ? gInfo.scmi_vendor : kVendorFallback, gInfo.scmi_impl_ver, gInfo.scmi_clk_count,
         gInfo.timer_online_mask, gInfo.timer_hz, gInfo.grf_ioc_banks_ok, gInfo.mmap_arena_phys);
  return gInfo.ready != 0u;
}

int nqOpenClose(dev_t, int, int, struct proc *) { return 0; }
int nqStop(void *, int) { return 0; }
int nqReset(int) { return 0; }
int nqSelect(dev_t, int, void *, struct proc *) { return 1; }
void nqStrategy(void *) {}

int nqRead(dev_t dev, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  const uint32_t minorId = static_cast<uint32_t>(dev & 0xffffff);
  char kbuf[1088];
  size_t len = 0u;
  if (minorId == 1u) {
    len = formatRksensorsCombined(kbuf, sizeof(kbuf) - 2u);
  } else {
    IOLockLock(gLock);
    if (!ensureInitLocked()) {
      IOLockUnlock(gLock);
      return 6;
    }
    len = firefly_nocqos_format(kbuf, sizeof(kbuf) - 2u);
    IOLockUnlock(gLock);
  }
  kbuf[len++] = 0x0a;
  kbuf[len]   = 0;
  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<size_t>(off) >= len) return 0;
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  const int chunk = (static_cast<size_t>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail);
  return uiomove(kbuf + off, chunk, uio);
}

int nqWrite(dev_t dev, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 8192) return 22;
  const uint32_t minorId = static_cast<uint32_t>(dev & 0xffffff);
  if (minorId == 0u) {
    IOLockLock(gLock);
    if (!ensureInitLocked()) {
      IOLockUnlock(gLock);
      return 6;
    }
    uint32_t crc = 0u;
    (void)auditQosAndGrfLocked(&crc);
    gInfo.last_crc32 = crc;
    ++gInfo.total_runs;
    IOLockUnlock(gLock);
  }
  char sink[256];
  while (resid > 0) {
    const int step = (resid > static_cast<user_ssize_t>(sizeof(sink))) ? static_cast<int>(sizeof(sink)) : static_cast<int>(resid);
    int err = uiomove(sink, step, uio);
    if (err) return err;
    resid -= step;
  }
  syncSlotUnlocked(minorId == 1u ? FIREFLY_CDEV_SLOT_SENSORS : FIREFLY_CDEV_SLOT_NOCQOS);
  return 0;
}

int nqMmap(dev_t dev, int64_t off, int prot) {
  const uint32_t minorId = static_cast<uint32_t>(dev & 0xffffff);
  if (minorId == 0u && gLock) {
    IOLockLock(gLock);
    (void)ensureInitLocked();
    IOLockUnlock(gLock);
  }
  return firefly_cdev_mmap_slot(
      minorId == 1u ? FIREFLY_CDEV_SLOT_SENSORS : FIREFLY_CDEV_SLOT_NOCQOS, off, prot);
}

int nqIoctl(dev_t dev, unsigned long cmd, char *data, int, struct proc *) {
  if (!data || !gLock) return 22;
  if (cmd == FIREFLY_SENSORS_IOC_SNAPSHOT) {
    auto *snap = reinterpret_cast<FireflySensorsSnapshot *>(data);
    bzero(snap, sizeof(*snap));
    snap->magic       = FIREFLY_SENSORS_MAGIC;
    snap->sensors_len = static_cast<uint32_t>(firefly_sensors_format(snap->sensors_str, sizeof(snap->sensors_str)));
    snap->dvfs_len    = static_cast<uint32_t>(firefly_dvfs_format(snap->dvfs_str, sizeof(snap->dvfs_str)));
    snap->ready       = (snap->sensors_len > 16u && snap->dvfs_len > 16u) ? 1u : 0u;
    syncSlotUnlocked(FIREFLY_CDEV_SLOT_SENSORS);
    return 0;
  }
  (void)dev;
  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }
  if (cmd == FIREFLY_NOCQOS_IOC_INFO) {
    uint32_t crc = 0u;
    (void)auditQosAndGrfLocked(&crc);
    gInfo.last_crc32 = crc;
    memcpy(data, &gInfo, sizeof(FireflyNocQosInfo));
    IOLockUnlock(gLock);
    syncSlotUnlocked(FIREFLY_CDEV_SLOT_NOCQOS);
    return 0;
  }
  if (cmd == FIREFLY_NOCQOS_IOC_BENCH) {
    auto *req = reinterpret_cast<FireflyNocQosBenchReq *>(data);
    uint32_t iters = req->iters ? req->iters : 8u;
    if (iters > 64u) iters = 64u;
    const uint64_t t0 = nowUs();
    uint32_t crc = 0x811c9dc5u;
    for (uint32_t it = 0; it < iters; ++it) {
      uint32_t stepCrc = 0u;
      (void)auditQosAndGrfLocked(&stepCrc);
      crc = (crc ^ (stepCrc + it)) * 0x01000193u;
    }
    uint64_t dt = nowUs() - t0;
    if (!dt) dt = 1ULL;
    ++gInfo.total_runs;
    gInfo.last_bench_us = static_cast<uint32_t>(dt);
    gInfo.last_crc32    = crc;
    req->qos_audited    = gInfo.qos_active_audited;
    req->qos_latch_ok   = gInfo.qos_latch_ok;
    req->scmi_ok        = gInfo.scmi_ready;
    req->timer_mask     = gInfo.timer_online_mask;
    req->grf_banks_ok   = gInfo.grf_ioc_banks_ok;
    req->elapsed_us     = gInfo.last_bench_us;
    req->crc32          = crc;
    IOLockUnlock(gLock);

    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      syncSlotUnlocked(s);
    }
    req->mmap_slots_synced = FIREFLY_CDEV_SLOT_COUNT;
    return (req->qos_audited >= 24u && req->qos_latch_ok == 1u &&
            req->timer_mask == 0x3fu && req->grf_banks_ok == 16u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gNocQosCdevsw = {
  nqOpenClose, nqOpenClose, nqRead, nqWrite,
  nqIoctl, nqStop, nqReset, nullptr,
  nqSelect, nqMmap, nqStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_cdev_sync_slot(uint32_t slot) {
  if (!gMmapLock) gMmapLock = IOLockAlloc();
  syncSlotUnlocked(slot);
}

namespace {
constexpr int64_t  kSlotProbeSentinelOff = -0x464d534cLL;
constexpr unsigned long kFfFionread  = 0x4004667fUL;
constexpr unsigned long kFfFionbio   = 0x8004667eUL;
constexpr unsigned long kFfFioasync  = 0x8004667dUL;
constexpr unsigned long kFfFiosetown = 0x8004667cUL;
constexpr unsigned long kFfFiogetown = 0x4004667bUL;
constexpr unsigned long kFfFiodtype  = 0x4004667aUL;
constexpr unsigned long kFfTiocspgrp = 0x80047476UL;
constexpr unsigned long kFfTiocgpgrp = 0x40047477UL;

volatile int8_t   gDevSlotCache[256][2] = {}; // 0 = unknown, -1 = non-rk, 1..25 = slot + 1
volatile uint32_t gSlotNonblock[FIREFLY_CDEV_SLOT_COUNT] = {};
volatile uint32_t gSlotAsync[FIREFLY_CDEV_SLOT_COUNT]    = {};
volatile int32_t  gSlotPgrp[FIREFLY_CDEV_SLOT_COUNT]     = {};
volatile uint32_t gSlotFctlCnt[FIREFLY_CDEV_SLOT_COUNT]  = {};

int resolveFireflySlotByDev(dev_t dev, bool allowProbe) {
  const int maj = (static_cast<uint32_t>(dev) >> 24) & 0xff;
  const uint32_t minRaw = static_cast<uint32_t>(dev) & 0xffffffu;
  if (maj < 0 || maj >= nchrdev || maj >= 256 || minRaw > 1u) return -1;
  const int8_t cached = gDevSlotCache[maj][minRaw];
  if (cached < 0) return -1;
  if (cached > 0) return static_cast<int>(cached - 1);
  if (!allowProbe) return -1;
  uintptr_t rawDm = 0;
  memcpy(&rawDm, &cdevsw[maj].d_mmap, sizeof(rawDm));
  uintptr_t fnDm = reinterpret_cast<uintptr_t>(ptrauth_strip(reinterpret_cast<void *>(rawDm), ptrauth_key_function_pointer));
  extern const char firefly_enodev_fctl_sym[] __asm("_enodev");
  const uintptr_t enoFn = reinterpret_cast<uintptr_t>(firefly_enodev_fctl_sym);
  if (rawDm == 0 || fnDm == 0 || fnDm == enoFn) {
    gDevSlotCache[maj][minRaw] = -1;
    return -1;
  }
  mmap_fcn_t *dmFn = nullptr;
  memcpy(&dmFn, &rawDm, sizeof(dmFn));
  const int pr = dmFn(dev, kSlotProbeSentinelOff, 0);
  if ((pr & 0x7fffff00) == 0x40000000) {
    const uint32_t sl = static_cast<uint32_t>(pr & 0xff);
    if (sl < FIREFLY_CDEV_SLOT_COUNT) {
      gDevSlotCache[maj][minRaw] = static_cast<int8_t>(sl + 1u);
      return static_cast<int>(sl);
    }
  }
  gDevSlotCache[maj][minRaw] = -1;
  return -1;
}

void reflectFctlToMmapLocked(uint32_t slot) {
  if (slot >= FIREFLY_CDEV_SLOT_COUNT) return;
  auto *pg = slotPagePtr(slot);
  if (!pg) return;
  pg->fctl_nonblock    = gSlotNonblock[slot];
  pg->fctl_async       = gSlotAsync[slot];
  pg->fctl_owner_pgrp  = gSlotPgrp[slot];
  pg->fctl_ioctl_calls = gSlotFctlCnt[slot];
  dsb();
}
} // namespace

extern "C" int firefly_cdev_kqueue_avail_bytes(dev_t dev) {
  const int sl = resolveFireflySlotByDev(dev, false);
  if (sl < 0) return 1;
  const auto *pg = slotPagePtr(static_cast<uint32_t>(sl));
  if (!pg) return 1;
  const uint32_t tlen = pg->telemetry_len;
  return (pg->magic == FIREFLY_CDEV_MMAP_MAGIC && tlen > 0u) ? static_cast<int>(tlen + 1u) : 1;
}

extern "C" int firefly_cdev_spec_ioctl_fallback(dev_t dev, unsigned long cmd, char *data, int, struct proc *) {
  if (cmd != kFfFionread && cmd != kFfFionbio && cmd != kFfFioasync &&
      cmd != kFfFiosetown && cmd != kFfFiogetown && cmd != kFfFiodtype &&
      cmd != kFfTiocspgrp && cmd != kFfTiocgpgrp) {
    return 25;
  }
  if (!data) return 22;
  const int sl = resolveFireflySlotByDev(dev, true);
  if (sl < 0) return 25;
  const uint32_t slot = static_cast<uint32_t>(sl);
  if (!gMmapLock) gMmapLock = IOLockAlloc();
  __atomic_add_fetch(&gSlotFctlCnt[slot], 1u, __ATOMIC_RELAXED);
  switch (cmd) {
    case kFfFionread: {
      syncSlotUnlocked(slot);
      int avail = 1;
      IOLockLock(gMmapLock);
      if (ensureMmapArenaLocked()) {
        reflectFctlToMmapLocked(slot);
        auto *pg = slotPagePtr(slot);
        if (pg) avail = static_cast<int>(pg->telemetry_len + 1u);
      }
      IOLockUnlock(gMmapLock);
      *reinterpret_cast<int *>(data) = avail;
      return 0;
    }
    case kFfFionbio: {
      const int v = *reinterpret_cast<const int *>(data);
      gSlotNonblock[slot] = (v != 0) ? 1u : 0u;
      IOLockLock(gMmapLock);
      if (ensureMmapArenaLocked()) reflectFctlToMmapLocked(slot);
      IOLockUnlock(gMmapLock);
      return 0;
    }
    case kFfFioasync: {
      const int v = *reinterpret_cast<const int *>(data);
      gSlotAsync[slot] = (v != 0) ? 1u : 0u;
      IOLockLock(gMmapLock);
      if (ensureMmapArenaLocked()) reflectFctlToMmapLocked(slot);
      IOLockUnlock(gMmapLock);
      return 0;
    }
    case kFfTiocspgrp:
    case kFfFiosetown: {
      const int pgrp = *reinterpret_cast<const int *>(data);
      gSlotPgrp[slot] = (pgrp < 0) ? -pgrp : pgrp;
      IOLockLock(gMmapLock);
      if (ensureMmapArenaLocked()) reflectFctlToMmapLocked(slot);
      IOLockUnlock(gMmapLock);
      return 0;
    }
    case kFfTiocgpgrp: {
      *reinterpret_cast<int *>(data) = gSlotPgrp[slot];
      return 0;
    }
    case kFfFiogetown: {
      *reinterpret_cast<int *>(data) = -gSlotPgrp[slot];
      return 0;
    }
    case kFfFiodtype: {
      *reinterpret_cast<int *>(data) = 0;
      return 0;
    }
    default:
      return 25;
  }
}

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot) {
  if (off == kSlotProbeSentinelOff) {
    return (slot < FIREFLY_CDEV_SLOT_COUNT) ? static_cast<int>(0x40000000u | slot) : -1;
  }
  if ((prot & ~3) != 0) return -1;
  if (slot >= FIREFLY_CDEV_SLOT_COUNT) return -1;
  uint32_t targetPhys = 0u;
  if (off == 0) {
    targetPhys = firefly_cdev_slot_phys(slot);
  } else if (off == static_cast<int64_t>(FIREFLY_CDEV_MMAP_PAGE_BYTES) && slot == FIREFLY_CDEV_SLOT_NOCQOS) {
    if ((prot & 2) != 0) return -1;
    targetPhys = kSummaryPagePhys;
  } else {
    return -1;
  }
  if (!gMmapLock) gMmapLock = IOLockAlloc();
  syncSlotUnlocked(slot);
  IOLockLock(gMmapLock);
  if (!ensureMmapArenaLocked()) {
    IOLockUnlock(gMmapLock);
    return -1;
  }
  auto *sum = gSummaryVirt;
  sum->total_mmap_calls = ++gTotalMmapCalls;
  dsb();
  IOLockUnlock(gMmapLock);
  return static_cast<int>(targetPhys >> 14);
}

extern "C" void firefly_nocqos_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock)     gLock     = IOLockAlloc();
  if (!gMmapLock) gMmapLock = IOLockAlloc();
  int major = cdevsw_add(-1, &gNocQosCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevNocQos);
    (void)devfs_make_node((major << 24) | 1, 0, 0, 0, 0666, kDevSensors);
  }
}

extern "C" void firefly_nocqos_start(void) {
  if (!gLock)     gLock     = IOLockAlloc();
  if (!gMmapLock) gMmapLock = IOLockAlloc();
}

extern "C" size_t firefly_nocqos_format(char *buf, size_t cap) {
  if (!buf || cap < 64u) return 0u;
  int n = snprintf(buf, cap, kSysctlFmt,
      gInfo.ready, gInfo.qos_active_audited, gInfo.qos_total_dts ? gInfo.qos_total_dts : 48u,
      gInfo.qos_always_on_ok, gInfo.qos_latch_ok,
      gInfo.qos_sample_prio[0], gInfo.qos_sample_mode[0],
      gInfo.scmi_ready, gInfo.scmi_vendor[0] ? gInfo.scmi_vendor : kVendorFallback,
      gInfo.scmi_impl_ver, gInfo.scmi_clk_count,
      gInfo.timer_online_mask, gInfo.timer_hz ? gInfo.timer_hz : 24000000u,
      static_cast<unsigned long long>(gInfo.timer_ticks[0]),
      static_cast<unsigned long long>(gInfo.timer_ticks[5]),
      gInfo.grf_ioc_banks_ok, gInfo.mmap_arena_phys ? gInfo.mmap_arena_phys : kMmapArenaPhys,
      static_cast<uint32_t>(FIREFLY_CDEV_SLOT_COUNT),
      static_cast<unsigned long long>(gTotalMmapCalls),
      static_cast<unsigned long long>(gTotalSyncCalls),
      gInfo.total_runs, gInfo.last_bench_us);
  if (n < 0) return 0u;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1u);
}

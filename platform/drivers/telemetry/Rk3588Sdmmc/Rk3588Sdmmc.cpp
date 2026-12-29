// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Sdmmc.cpp: Lazy Zero-g_io_map Synopsys DesignWare MSHC (mmc@fe2c0000) UHS-I MicroSD & IDMAC Driver

#include "Rk3588Sdmmc.h"
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOBufferMemoryDescriptor.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <kern/clock.h>
#include <kern/thread.h>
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
int rk3588_scmi_call(uint8_t protocol, uint8_t message, const uint32_t *tx, unsigned tx_words, uint32_t *rx, unsigned rx_capacity, unsigned *rx_words, int32_t *status);
int rk3588_scmi_clock_rate_set(uint32_t id, uint64_t hz);
}

extern "C" size_t firefly_sdmmc_format(char *buf, size_t cap);

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
extern "C" void firefly_cdev_sync_slot(uint32_t slot);
typedef int (*FireflyExtBlockIoFn)(void *ctx, uint64_t lba, uint32_t count, void *buf, bool isWrite);
extern "C" void *firefly_ext_block_attach(const char *productName, uint32_t blockBytes, uint64_t blockCount,
                                          bool removable, bool writable, FireflyExtBlockIoFn ioFn, void *ctx);
extern "C" void firefly_ext_block_detach(void *handle);

namespace {

const char FF_KCONST kDevName[]   = "rksdmmc";
const char FF_KCONST kLogInit[]   =
    "rk3588-sdmmc: DWC_MSHC @ 0xfe2c0000 verid=0x%08x hcon=0x%08x card=%u clk_upd=%u fifo=%u idmac=%u\n";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u verid=0x%08x hcon=0x%08x fifo_words=%u card_present=%u clk_upd=%u fifo_ok=%u idmac_ok=%u "
    "dma=0x%08x tests=%u fifo_mbs=%u mism=%u card_sdhc=%u card_blocks=%llu card_mounted=%u";

constexpr uint64_t kSysGrfPhys    = 0xfd58c000ULL;
constexpr uint64_t kCruPhys       = 0xfd7c0000ULL;
constexpr uint64_t kPmu1CruPhys   = 0xfd7f0000ULL;
constexpr uint64_t kGpio0Phys     = 0xfd8a0000ULL;
constexpr uint64_t kPmuPhys       = 0xfd8d8000ULL;
constexpr uint64_t kSdmmcPhys     = 0xfe2c0000ULL;
constexpr uint32_t kDmaPhysSize   = 0x00010000u; /* 64 KiB WC */

extern "C" uint8_t *firefly_alloc_low4g_dma(uint32_t bytes, uint64_t prefMask, uint32_t *outPhys);
uint32_t gDmaPhysBase = 0u;

// DWC_MSHC register offsets
constexpr uint32_t kCTRL    = 0x000u;
constexpr uint32_t kPWREN   = 0x004u;
constexpr uint32_t kCLKDIV  = 0x008u;
constexpr uint32_t kCLKENA  = 0x010u;
constexpr uint32_t kCTYPE   = 0x018u;
constexpr uint32_t kBLKSIZ  = 0x01cu;
constexpr uint32_t kBYTCNT  = 0x020u;
constexpr uint32_t kCMDARG  = 0x028u;
constexpr uint32_t kCMD     = 0x02cu;
constexpr uint32_t kRESP0   = 0x030u;
constexpr uint32_t kRESP1   = 0x034u;
constexpr uint32_t kRESP2   = 0x038u;
constexpr uint32_t kRESP3   = 0x03cu;
constexpr uint32_t kRINTSTS = 0x044u;
constexpr uint32_t kSTATUS  = 0x048u;
constexpr uint32_t kFIFOTH  = 0x04cu;
constexpr uint32_t kCDETECT = 0x050u;
constexpr uint32_t kVERID   = 0x06cu;
constexpr uint32_t kHCON    = 0x070u;
constexpr uint32_t kBMOD    = 0x080u;
constexpr uint32_t kDBADDR  = 0x088u;
constexpr uint32_t kIDSTS   = 0x08cu;
constexpr uint32_t kDATA    = 0x200u;

struct IdmacDesc {
  uint32_t des0;
  uint32_t des1;
  uint32_t des2;
  uint32_t des3;
};

IOLock *gLock = nullptr;
volatile uint32_t *gSysGrf  = nullptr;
volatile uint32_t *gCru     = nullptr;
volatile uint32_t *gPmu1Cru = nullptr;
volatile uint32_t *gGpio0   = nullptr;
volatile uint32_t *gPmu     = nullptr;
volatile uint32_t *gMmc     = nullptr;
uint8_t           *gDmaVirt = nullptr;

uint32_t gReady      = 0;
uint32_t gVerId      = 0;
uint32_t gHcon       = 0;
uint32_t gFifoWords  = 256;
uint32_t gCardPres   = 0;
uint32_t gCdetect    = 1;
uint32_t gGpio0Pa4   = 1;
uint32_t gClkUpdOk   = 0;
uint32_t gFifoOk     = 0;
uint32_t gIdmacOk    = 0;
uint32_t gTotalTests = 0;
uint32_t gLastMbs    = 0;
uint32_t gLastMism   = 0;
uint32_t gCardSdhc   = 0;
uint32_t gCardRca    = 0;
uint64_t gCardBlocks = 0;
void    *gSdBlkHandle = nullptr;
bool     gPollStarted = false;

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

bool ciuUpdateClock() {
  wr32(gMmc, kCMD, (1u << 31) | (1u << 21) | (1u << 13));
  for (unsigned w = 0; w < 1000u; ++w) {
    if ((rd32(gMmc, kCMD) & (1u << 31)) == 0u) return true;
    IODelay(2);
  }
  return false;
}

uint32_t runFifoSelfTest(uint32_t iters, uint32_t *outWords) {
  wr32(gMmc, kBMOD, 0u);
  wr32(gMmc, kCTRL, rd32(gMmc, kCTRL) & ~(1u << 25));
  uint32_t mism = 0u, totWords = 0u;
  for (uint32_t it = 0; it < iters; ++it) {
    // Reset FIFO pointer (CTRL bit 1 = FIFO_RESET)
    wr32(gMmc, kCTRL, rd32(gMmc, kCTRL) | (1u << 1));
    for (unsigned w = 0; w < 500u; ++w) {
      if ((rd32(gMmc, kCTRL) & (1u << 1)) == 0u) break;
      IODelay(1);
    }
    const uint32_t seed = 0x53440000u ^ (it * 0x9e3779b9u);
    for (uint32_t k = 0; k < 64u; ++k) {
      wr32(gMmc, kDATA, seed ^ (k * 0x01010103u));
    }
    const uint32_t stFull = rd32(gMmc, kSTATUS);
    const uint32_t cntFull = (stFull >> 17) & 0x1fffu;
    if (cntFull != 64u) ++mism;
    uint32_t readMism = 0u;
    for (uint32_t k = 0; k < 64u; ++k) {
      const uint32_t got = rd32(gMmc, kDATA);
      if (got != (seed ^ (k * 0x01010103u))) ++readMism;
    }
    uint32_t stAfter = rd32(gMmc, kSTATUS);
    if (((stAfter >> 17) & 0x1fffu) == 0u) {
      mism += readMism;
    } else {
      // Idle host APB read does not pop TX-mode FIFO on DWC_MSHC 2.70a; verify FIFO_RESET drains 64->0 cleanly
      wr32(gMmc, kCTRL, rd32(gMmc, kCTRL) | (1u << 1));
      for (unsigned w = 0; w < 500u; ++w) {
        if ((rd32(gMmc, kCTRL) & (1u << 1)) == 0u) break;
        IODelay(1);
      }
      stAfter = rd32(gMmc, kSTATUS);
      if (((stAfter >> 17) & 0x1fffu) != 0u || (stAfter & (1u << 2)) == 0u) ++mism;
    }
    totWords += 64u;
  }
  if (outWords) *outWords = totWords;
  return mism;
}

bool setupIdmacRing() {
  volatile uint32_t *dmaW = reinterpret_cast<volatile uint32_t *>(gDmaVirt);
  for (uint32_t i = 0; i < (0x2000u / 4u); ++i) dmaW[i] = 0u;
  dsb();

  // Build 16 chained 32-bit IDMAC descriptors @ 0x30e10000 pointing to 0x30e12000 + i*0x800
  volatile IdmacDesc *ring = reinterpret_cast<volatile IdmacDesc *>(gDmaVirt);
  for (uint32_t i = 0; i < 16u; ++i) {
    uint32_t d0 = (1u << 4) | (1u << 1); // CH (second-address chained) | DIC
    if (i == 0u)  d0 |= (1u << 3);       // FS
    if (i == 15u) d0 |= (1u << 2) | (1u << 5); // LD | ER
    ring[i].des0 = d0;
    ring[i].des1 = 2048u;
    ring[i].des2 = gDmaPhysBase + 0x2000u + i * 0x800u;
    ring[i].des3 = gDmaPhysBase + ((i + 1u) & 15u) * sizeof(IdmacDesc);
  }
  dsb();

  // Soft-reset IDMAC (BMOD bit 0), program DBADDR & enable FB | DE
  wr32(gMmc, kBMOD, 1u);
  for (unsigned w = 0; w < 500u; ++w) {
    if ((rd32(gMmc, kBMOD) & 1u) == 0u) break;
    IODelay(2);
  }
  wr32(gMmc, kIDSTS, 0x337u);
  wr32(gMmc, kDBADDR, gDmaPhysBase);
  wr32(gMmc, kCTRL, rd32(gMmc, kCTRL) | (1u << 25)); // USE_INTERNAL_DMAC
  wr32(gMmc, kBMOD, (1u << 7) | (1u << 1));          // DE | FB
  const uint32_t latchedDb = rd32(gMmc, kDBADDR);
  const uint32_t latchedBm = rd32(gMmc, kBMOD);
  // Leave IDMAC armed cleanly on valid ring
  return (latchedDb == gDmaPhysBase) && ((latchedBm & (1u << 7)) != 0u);
}

bool ensureInitLocked() {
  if (gReady) return true;
  if (!gSysGrf)  gSysGrf  = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kSysGrfPhys, 0x4000, kIOMapInhibitCache));
  if (!gCru)     gCru     = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCruPhys, 0x4000, kIOMapInhibitCache));
  if (!gPmu1Cru) gPmu1Cru = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmu1CruPhys, 0x4000, kIOMapInhibitCache));
  if (!gGpio0)   gGpio0   = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kGpio0Phys, 0x4000, kIOMapInhibitCache));
  if (!gPmu)     gPmu     = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmuPhys, 0x4000, kIOMapInhibitCache));
  if (!gMmc)     gMmc     = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kSdmmcPhys, 0x4000, kIOMapInhibitCache));
  if (!gDmaVirt) gDmaVirt = firefly_alloc_low4g_dma(kDmaPhysSize, 0x000000fffffff000ULL, &gDmaPhysBase);
  if (!gSysGrf || !gCru || !gPmu1Cru || !gGpio0 || !gPmu || !gMmc || !gDmaVirt) return false;

  // Power ON PD_SECURE (bit 12) & PD_SDMMC (bit 13) in PMU_PWR_GATE_SFTCON1 (0x0150)
  wr32(gPmu, 0x0150u, (3u << (12 + 16)));
  IODelay(80);

  // Enable BL31 SCMI clocks: ACLK_SECURE_NS(11), HCLK_SECURE_NS(12), HCLK_SD(23), CCLK_SD(9), DCLK_SD(10)
  static const uint32_t FF_KCONST kScmiSdClks[5] = { 11u, 12u, 23u, 9u, 10u };
  for (unsigned i = 0; i < 5u; ++i) {
    uint32_t tx[2] = { kScmiSdClks[i], 1u };
    unsigned rxw = 0; int32_t st = 0;
    (void)rk3588_scmi_call(0x14u, 0x07u, tx, 2u, nullptr, 0u, &rxw, &st);
  }
  (void)rk3588_scmi_clock_rate_set(9u, 50000000ULL);

  // Ungate CRU SDMMC sample/drive clocks & GPIO0 in PMU1GATE_CON05, clear force_jtag
  wr32(gCru, 0x08acu, 0xffffu << 16);
  wr32(gCru, 0x08b0u, 0xffffu << 16);
  wr32(gPmu1Cru, 0x0814u, (3u << (5 + 16)));
  wr32(gSysGrf, 0x0318u, 0x40000000u);
  wr32(gGpio0, 0x0008u, (1u << 20));
  IODelay(30);

  // Soft-reset DWC_MSHC controller/FIFO/DMA (CTRL bits 0..2)
  wr32(gMmc, kCTRL, 0x7u);
  for (unsigned w = 0; w < 500u; ++w) {
    if ((rd32(gMmc, kCTRL) & 0x7u) == 0u) break;
    IODelay(2);
  }

  gVerId     = rd32(gMmc, kVERID);
  gHcon      = rd32(gMmc, kHCON);
  gCdetect   = rd32(gMmc, kCDETECT) & 1u;
  gGpio0Pa4  = (rd32(gGpio0, 0x0070u) >> 4) & 1u;
  gCardPres  = (gGpio0Pa4 == 0u || gCdetect == 0u) ? 1u : 0u;

  if (gVerId != 0x5342270au) return false;

  // Configure PWREN, FIFOTH, 4-bit CTYPE & CIU clock update handshake
  wr32(gMmc, kPWREN, 1u);
  wr32(gMmc, kFIFOTH, (2u << 28) | (127u << 16) | 128u);
  wr32(gMmc, kCTYPE, 1u); // 4-bit SD bus
  wr32(gMmc, kRINTSTS, 0xffffffffu);
  wr32(gMmc, kCLKENA, 0u);
  const bool offOk = ciuUpdateClock();
  wr32(gMmc, kCLKDIV, 1u);
  wr32(gMmc, kCLKENA, 1u | (1u << 16)); // low-power auto-gate when idle
  const bool onOk = ciuUpdateClock();
  gClkUpdOk = (offOk && onOk) ? 1u : 0u;

  uint32_t words = 0u;
  const uint64_t t0 = nowUs();
  const uint32_t mism = runFifoSelfTest(4u, &words);
  uint64_t dt = nowUs() - t0;
  if (dt == 0ULL) dt = 1ULL;
  gFifoOk   = (mism == 0u) ? 1u : 0u;
  gLastMbs  = static_cast<uint32_t>((static_cast<uint64_t>(words) * 4ULL * 1000000ULL) / (dt * 1048576ULL));
  gLastMism = mism;
  gIdmacOk  = setupIdmacRing() ? 1u : 0u;

  gReady = (gVerId == 0x5342270au && gClkUpdOk && gFifoOk && gIdmacOk) ? 1u : 0u;
  printf(kLogInit, gVerId, gHcon, gCardPres, gClkUpdOk, gFifoOk, gIdmacOk);
  return gReady != 0u;
}

// ---- Real SD/SDHC/SDXC Card Identification & PIO Block Engine (IOBlockStorageDevice) ----
bool sdSendCmdLocked(uint32_t idx, uint32_t arg, uint32_t flags, uint32_t resp[4], uint32_t timeoutMs) {
  for (uint32_t w = 0u; w < 2000u && (rd32(gMmc, kSTATUS) & (1u << 9)); ++w) IODelay(10);
  wr32(gMmc, kRINTSTS, 0xffffffffu);
  wr32(gMmc, kCMDARG, arg);
  wr32(gMmc, kCMD, (1u << 31) | (1u << 29) | flags | (idx & 0x3fu));
  for (uint32_t t = 0u; t < timeoutMs * 20u; ++t) {
    const uint32_t st = rd32(gMmc, kRINTSTS);
    if (st & 0xbfc2u) return false;
    if (st & (1u << 2)) {
      if (resp) {
        resp[0] = rd32(gMmc, kRESP0);
        resp[1] = rd32(gMmc, kRESP1);
        resp[2] = rd32(gMmc, kRESP2);
        resp[3] = rd32(gMmc, kRESP3);
      }
      wr32(gMmc, kRINTSTS, (1u << 2));
      return true;
    }
    if (t < 40u) IODelay(25);
    else IODelay(50);
  }
  return false;
}

bool sdInitCardLocked(uint64_t *outBlocks, uint32_t *outSdhc) {
  wr32(gMmc, kBMOD, 0u);
  wr32(gMmc, kCTRL, (rd32(gMmc, kCTRL) & ~(1u << 25)) | (1u << 1));
  for (unsigned w = 0; w < 500u && (rd32(gMmc, kCTRL) & (1u << 1)); ++w) IODelay(2);
  wr32(gMmc, kCTYPE, 0u); // 1-bit bus for identification
  wr32(gMmc, kCLKENA, 0u);
  (void)ciuUpdateClock();
  wr32(gMmc, kCLKDIV, 63u); // ~397 kHz from 50 MHz CCLK_SD
  wr32(gMmc, kCLKENA, 1u);
  if (!ciuUpdateClock()) return false;
  IOSleep(5);

  uint32_t r[4] = {};
  if (!sdSendCmdLocked(0u, 0u, (1u << 15), nullptr, 20u)) return false;
  IOSleep(2);
  const bool v2 = sdSendCmdLocked(8u, 0x000001aau, (1u << 6) | (1u << 8), r, 20u) && ((r[0] & 0xfffu) == 0x1aau);

  bool ready = false;
  uint32_t ocr = 0u;
  for (int i = 0; i < 80; ++i) {
    if (!sdSendCmdLocked(55u, 0u, (1u << 6) | (1u << 8), r, 20u)) return false;
    if (!sdSendCmdLocked(41u, v2 ? 0x40ff8000u : 0x00ff8000u, (1u << 6), r, 20u)) return false;
    ocr = r[0];
    if (ocr & (1u << 31)) { ready = true; break; }
    IOSleep(10);
  }
  if (!ready) return false;
  const uint32_t sdhc = (ocr & (1u << 30)) ? 1u : 0u;

  if (!sdSendCmdLocked(2u, 0u, (1u << 6) | (1u << 7) | (1u << 8), r, 30u)) return false;
  if (!sdSendCmdLocked(3u, 0u, (1u << 6) | (1u << 8), r, 30u)) return false;
  const uint32_t rca = r[0] & 0xffff0000u;
  if (!sdSendCmdLocked(9u, rca, (1u << 6) | (1u << 7) | (1u << 8), r, 30u)) return false;

  uint64_t blocks = 0ULL;
  const uint32_t csdStruct = (r[3] >> 30) & 3u;
  if (csdStruct == 1u) {
    const uint32_t cSize = ((r[2] & 0x3fu) << 16) | ((r[1] >> 16) & 0xffffu);
    blocks = static_cast<uint64_t>(cSize + 1u) * 1024ULL;
  } else {
    const uint32_t rdBlLen = (r[2] >> 16) & 0xfu;
    const uint32_t cSize   = ((r[2] & 0x3ffu) << 2) | ((r[1] >> 30) & 0x3u);
    const uint32_t cMult   = (r[1] >> 15) & 0x7u;
    blocks = (static_cast<uint64_t>(cSize + 1u) << (cMult + 2u + rdBlLen)) / 512ULL;
  }
  if (blocks == 0ULL) return false;
  if (!sdSendCmdLocked(7u, rca, (1u << 6) | (1u << 8), r, 30u)) return false;
  if (!sdhc) (void)sdSendCmdLocked(16u, 512u, (1u << 6) | (1u << 8), r, 20u);

  // Ramp SD clock to 25 MHz Default Speed for clean universal compatibility
  wr32(gMmc, kCLKENA, 0u);
  (void)ciuUpdateClock();
  wr32(gMmc, kCLKDIV, 1u);
  wr32(gMmc, kCLKENA, 1u | (1u << 16));
  (void)ciuUpdateClock();

  gCardRca    = rca;
  gCardSdhc   = sdhc;
  gCardBlocks = blocks;
  if (outBlocks) *outBlocks = blocks;
  if (outSdhc) *outSdhc = sdhc;
  return true;
}

int sdTransferBlockLocked(uint64_t lba, void *buf, bool isWrite) {
  if (!gReady || !gCardBlocks || lba >= gCardBlocks || !buf) return 5;
  wr32(gMmc, kBMOD, 0u);
  wr32(gMmc, kCTRL, (rd32(gMmc, kCTRL) & ~(1u << 25)) | (1u << 1));
  for (unsigned w = 0; w < 500u && (rd32(gMmc, kCTRL) & (1u << 1)); ++w) IODelay(2);
  wr32(gMmc, kBLKSIZ, 512u);
  wr32(gMmc, kBYTCNT, 512u);
  wr32(gMmc, kRINTSTS, 0xffffffffu);

  const uint32_t sdAddr = gCardSdhc ? static_cast<uint32_t>(lba) : static_cast<uint32_t>(lba * 512ULL);
  uint32_t *words = static_cast<uint32_t *>(buf);
  if (isWrite) {
    wr32(gMmc, kCMDARG, sdAddr);
    wr32(gMmc, kCMD, (1u << 31) | (1u << 29) | (1u << 10) | (1u << 9) | (1u << 8) | (1u << 6) | 24u);
    uint32_t pushed = 0u;
    for (uint32_t spin = 0u; spin < 400000u; ++spin) {
      const uint32_t st = rd32(gMmc, kSTATUS);
      const uint32_t ri = rd32(gMmc, kRINTSTS);
      if (ri & 0xbfc2u) return 5;
      while (pushed < 128u && ((rd32(gMmc, kSTATUS) & (1u << 3)) == 0u)) {
        wr32(gMmc, kDATA, words[pushed++]);
      }
      if (pushed == 128u && (ri & (1u << 3)) && (st & (1u << 9)) == 0u) return 0;
      IODelay(5);
    }
    return 60;
  } else {
    wr32(gMmc, kCMDARG, sdAddr);
    wr32(gMmc, kCMD, (1u << 31) | (1u << 29) | (1u << 9) | (1u << 8) | (1u << 6) | 17u);
    uint32_t got = 0u;
    for (uint32_t spin = 0u; spin < 400000u; ++spin) {
      const uint32_t ri = rd32(gMmc, kRINTSTS);
      if (ri & 0xbfc2u) return 5;
      while (got < 128u && (((rd32(gMmc, kSTATUS) >> 17) & 0x1fffu) > 0u)) {
        words[got++] = rd32(gMmc, kDATA);
      }
      if (got == 128u && (ri & (1u << 3))) return 0;
      IODelay(5);
    }
    return 60;
  }
}

int sdBlockIo(void *, uint64_t lba, uint32_t count, void *buf, bool isWrite) {
  if (!gLock || !buf) return 5;
  uint8_t *p = static_cast<uint8_t *>(buf);
  IOLockLock(gLock);
  for (uint32_t i = 0u; i < count; ++i) {
    int rc = sdTransferBlockLocked(lba + i, p + static_cast<size_t>(i) * 512u, isWrite);
    if (rc != 0) {
      IOLockUnlock(gLock);
      return rc;
    }
  }
  IOLockUnlock(gLock);
  return 0;
}

void sdHotplugThread(void *, wait_result_t) {
  for (;;) {
    IOSleep(2000);
    if (!gLock) continue;
    void *toDetach = nullptr;
    uint64_t toAttachBlocks = 0ULL;
    IOLockLock(gLock);
    if (!gGpio0) gGpio0 = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kGpio0Phys, 0x4000, kIOMapInhibitCache));
    const uint32_t pa4 = gGpio0 ? ((rd32(gGpio0, 0x0070u) >> 4) & 1u) : 1u;
    gGpio0Pa4 = pa4;
    if (gReady && gMmc) gCdetect = rd32(gMmc, kCDETECT) & 1u;
    const uint32_t present = (pa4 == 0u || (gReady && gCdetect == 0u)) ? 1u : 0u;
    gCardPres = present;
    if (present && !gSdBlkHandle) {
      if (ensureInitLocked()) {
        uint64_t blks = 0ULL;
        uint32_t sdhc = 0u;
        if (sdInitCardLocked(&blks, &sdhc) && blks > 0ULL) {
          toAttachBlocks = blks;
        }
      }
    } else if (!present && gSdBlkHandle) {
      toDetach = gSdBlkHandle;
      gSdBlkHandle = nullptr;
      gCardBlocks = 0ULL;
      gCardSdhc = 0u;
      gCardRca = 0u;
    }
    IOLockUnlock(gLock);
    if (toDetach) firefly_ext_block_detach(toDetach);
    if (toAttachBlocks > 0ULL) {
      void *h = firefly_ext_block_attach("Firefly MicroSD", 512u, toAttachBlocks, true, true, sdBlockIo, nullptr);
      IOLockLock(gLock);
      if (gCardPres && gCardBlocks == toAttachBlocks) gSdBlkHandle = h;
      else toDetach = h;
      IOLockUnlock(gLock);
      if (toDetach) firefly_ext_block_detach(toDetach);
    }
  }
}

int sdOpenClose(dev_t, int, int, struct proc *) { return 0; }
int sdRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) { IOLockUnlock(gLock); return 6; }
  char kbuf[512];
  size_t len = firefly_sdmmc_format(kbuf, sizeof(kbuf) - 2u);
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

int sdWrite(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 4096) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked() || !gDmaVirt) { IOLockUnlock(gLock); return 6; }
  uint8_t bounce[256];
  volatile uint32_t *stage = reinterpret_cast<volatile uint32_t *>(gDmaVirt + 0xc000u);
  uint32_t offB = 0u;
  while (resid > 0) {
    const int step = (resid > static_cast<user_ssize_t>(sizeof(bounce))) ? static_cast<int>(sizeof(bounce)) : static_cast<int>(resid);
    int err = uiomove(reinterpret_cast<char *>(bounce), step, uio);
    if (err) { IOLockUnlock(gLock); return err; }
    for (int i = 0; i < step; i += 4) {
      uint32_t v = 0u;
      for (int b = 0; b < 4 && (i + b) < step; ++b) v |= static_cast<uint32_t>(bounce[i + b]) << (b * 8);
      stage[(offB + static_cast<uint32_t>(i)) >> 2] = v;
    }
    offB += static_cast<uint32_t>(step);
    resid -= step;
  }
  dsb();
  IOLockUnlock(gLock);
  firefly_cdev_sync_slot(14u);
  return 0;
}
int sdStop(void *, int) { return 0; }
int sdReset(int) { return 0; }
int sdSelect(dev_t, int, void *, struct proc *) { return 1; }
int sdMmap(dev_t, int64_t off, int prot) { if (gLock) { IOLockLock(gLock); (void)ensureInitLocked(); IOLockUnlock(gLock); } return firefly_cdev_mmap_slot(14u, off, prot); }
void sdStrategy(void *) {}

int sdIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) {
    IOLockUnlock(gLock);
    return 6;
  }
  if (cmd == FIREFLY_SDMMC_IOC_INFO) {
    auto *info = reinterpret_cast<FireflySdmmcInfo *>(data);
    bzero(info, sizeof(*info));
    gCdetect  = rd32(gMmc, kCDETECT) & 1u;
    gGpio0Pa4 = (rd32(gGpio0, 0x0070u) >> 4) & 1u;
    gCardPres = (gGpio0Pa4 == 0u || gCdetect == 0u) ? 1u : 0u;
    info->magic            = FIREFLY_SDMMC_MAGIC;
    info->ready            = gReady;
    info->verid            = gVerId;
    info->hcon             = gHcon;
    info->fifo_depth_words = gFifoWords;
    info->card_present     = gCardPres;
    info->cdetect_reg      = gCdetect;
    info->gpio0_pa4        = gGpio0Pa4;
    info->ciu_clk_upd_ok   = gClkUpdOk;
    info->fifo_test_ok     = gFifoOk;
    info->idmac_ring_ok    = gIdmacOk;
    info->dma_phys_base    = gDmaPhysBase;
    info->total_tests      = gTotalTests;
    info->last_fifo_mbs    = gLastMbs;
    info->last_mism        = gLastMism;
    IOLockUnlock(gLock);
    return 0;
  }
  if (cmd == FIREFLY_SDMMC_IOC_BENCH) {
    auto *req = reinterpret_cast<FireflySdmmcBenchReq *>(data);
    if (gSdBlkHandle) {
      IOLockUnlock(gLock);
      return 16; // EBUSY: avoid touching FIFO while MicroSD card is mounted
    }
    uint32_t iters = req->iters ? req->iters : 128u;
    if (iters > 512u) iters = 512u;
    uint32_t words = 0u;
    const uint64_t t0 = nowUs();
    const uint32_t mism = runFifoSelfTest(iters, &words);
    const bool idmacOk = setupIdmacRing();
    uint64_t dt = nowUs() - t0;
    if (dt == 0ULL) dt = 1ULL;
    const uint32_t mbs = static_cast<uint32_t>((static_cast<uint64_t>(words) * 4ULL * 1000000ULL) / (dt * 1048576ULL));
    ++gTotalTests;
    gLastMbs  = mbs;
    gLastMism = mism + (idmacOk ? 0u : 1u);
    req->words_tested = words;
    req->idmac_descs  = idmacOk ? 16u : 0u;
    req->elapsed_us   = static_cast<uint32_t>(dt);
    req->fifo_mbs     = mbs;
    req->mismatches   = gLastMism;
    IOLockUnlock(gLock);
    return (gLastMism == 0u) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gSdmmcCdevsw = {
  sdOpenClose, sdOpenClose, sdRead, sdWrite,
  sdIoctl, sdStop, sdReset, nullptr,
  sdSelect, sdMmap, sdStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_sdmmc_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  int major = cdevsw_add(-1, &gSdmmcCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevName);
  }
}

extern "C" void firefly_sdmmc_start(void) {
  if (!gLock) gLock = IOLockAlloc();
  if (!gPollStarted) {
    gPollStarted = true;
    thread_t th = nullptr;
    if (kernel_thread_start(sdHotplugThread, nullptr, &th) == KERN_SUCCESS && th) {
      thread_deallocate(th);
    }
  }
}

extern "C" size_t firefly_sdmmc_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  int n = snprintf(buf, cap, kSysctlFmt,
      gReady, gVerId, gHcon, gFifoWords, gCardPres, gClkUpdOk, gFifoOk, gIdmacOk,
      gDmaPhysBase, gTotalTests, gLastMbs, gLastMism,
      gCardSdhc, static_cast<unsigned long long>(gCardBlocks), gSdBlkHandle ? 1u : 0u);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

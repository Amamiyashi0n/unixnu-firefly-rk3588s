// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588PcieSata.cpp: Lazy Zero-g_io_map ComboPhy0 Dual-Mode PCIe 2.0 x1 & SATA 3.0 6Gbps DWC-AHCI Driver

#include "Rk3588PcieSata.h"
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
}

extern "C" size_t firefly_pciesata_format(char *buf, size_t cap);

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
extern "C" void firefly_cdev_sync_slot(uint32_t slot);
typedef int (*FireflyExtBlockIoFn)(void *ctx, uint64_t lba, uint32_t count, void *buf, bool isWrite);
extern "C" void *firefly_ext_block_attach(const char *productName, uint32_t blockBytes, uint64_t blockCount,
                                          bool removable, bool writable, FireflyExtBlockIoFn ioFn, void *ctx);
extern "C" void firefly_ext_block_detach(void *handle);

namespace {

const char FF_KCONST kDevName[]   = "rkpciesata";
const char FF_KCONST kSataThrd[]  = "rk3588-sata-hotplug";
const char FF_KCONST kLogInit[]   =
    "rk3588-pciesata: ComboPhy0 modes=0x%x pcie_ltssm=0x%x SATA0 AHCI vs=0x%08x cap=0x%08x fis_dma=%u\n";
const char FF_KCONST kSysctlFmt[] =
    "ready=%u modes=0x%x pcie_con=0x%x pcie_ltssm=0x%x pcie_link=%u ahci_vs=0x%08x ahci_cap=0x%08x "
    "pi=0x%x ssts=0x%x clb=0x%08x fis_dma=%u runs=%u last_us=%u";

constexpr uint64_t kCruPhys        = 0xfd7c0000ULL;
constexpr uint64_t kPhpTopCruPhys  = 0xfd7c8000ULL;
constexpr uint64_t kPmuPhys        = 0xfd8d8000ULL;
constexpr uint64_t kPhpGrfPhys     = 0xfd5b0000ULL;
constexpr uint64_t kPipePhy0Grf    = 0xfd5bc000ULL;
constexpr uint64_t kComboPhy0Phys  = 0xfee00000ULL;
constexpr uint64_t kPcie1l2ApbPhys = 0xfe190000ULL;
constexpr uint64_t kSata0Phys      = 0xfe210000ULL;
constexpr uint32_t kDmaPhysSize    = 0x00010000u; /* 64 KiB WC */

extern "C" uint8_t *firefly_alloc_low4g_dma(uint32_t bytes, uint64_t prefMask, uint32_t *outPhys);
uint32_t gDmaPhysBase = 0u;

IOLock *gLock = nullptr;
volatile uint32_t *gCru       = nullptr;
volatile uint32_t *gPhpTopCru = nullptr;
volatile uint32_t *gPmu       = nullptr;
volatile uint32_t *gPhpGrf    = nullptr;
volatile uint32_t *gPhy0Grf   = nullptr;
volatile uint32_t *gPhy0      = nullptr;
volatile uint32_t *gPcieApb   = nullptr;
volatile uint32_t *gSata0     = nullptr;
uint8_t           *gDmaVirt   = nullptr;

uint32_t gReady      = 0;
uint32_t gPmuPwr1    = 0;
uint32_t gModeMask   = 0;
uint32_t gPcieCon    = 0;
uint32_t gPciePwr    = 0;
uint32_t gPcieLtssm  = 0;
uint32_t gPcieLinkUp = 0;
uint32_t gAhciCap    = 0;
uint32_t gAhciGhc    = 0;
uint32_t gAhciVs     = 0;
uint32_t gAhciPi     = 0;
uint32_t gAhciCap2   = 0;
uint32_t gPort0Cmd   = 0;
uint32_t gPort0Ssts  = 0;
uint32_t gPort0Clb   = 0;
uint32_t gPort0Fb    = 0;
uint32_t gFisDmaOk   = 0;
uint32_t gTotalRuns  = 0;
uint32_t gLastUs     = 0;
uint64_t gSataBlocks = 0;
void    *gSataBlkHandle = nullptr;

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

bool ensureInitLocked() {
  if (gReady) return true;
  if (!gCru)       gCru       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kCruPhys, 0x4000, kIOMapInhibitCache));
  if (!gPhpTopCru) gPhpTopCru = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPhpTopCruPhys, 0x4000, kIOMapInhibitCache));
  if (!gPmu)       gPmu       = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPmuPhys, 0x4000, kIOMapInhibitCache));
  if (!gPhpGrf)    gPhpGrf    = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPhpGrfPhys, 0x4000, kIOMapInhibitCache));
  if (!gPhy0Grf)   gPhy0Grf   = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPipePhy0Grf, 0x4000, kIOMapInhibitCache));
  if (!gPhy0)      gPhy0      = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kComboPhy0Phys, 0x4000, kIOMapInhibitCache));
  if (!gPcieApb)   gPcieApb   = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kPcie1l2ApbPhys, 0x10000, kIOMapInhibitCache));
  if (!gSata0)     gSata0     = reinterpret_cast<volatile uint32_t *>(mapKernelPhys(kSata0Phys, 0x4000, kIOMapInhibitCache));
  if (!gDmaVirt)   gDmaVirt   = firefly_alloc_low4g_dma(kDmaPhysSize, 0x000000fffffff000ULL, &gDmaPhysBase);
  if (!gCru || !gPhpTopCru || !gPmu || !gPhpGrf || !gPhy0Grf || !gPhy0 || !gPcieApb || !gSata0 || !gDmaVirt) {
    return false;
  }

  // Ensure PD_PHP (bit 5) & PD_PCIE (bit 7) in PMU_PWR_GATE_SFTCON1 (0x150) are powered ON
  wr32(gPmu, 0x0150u, (1u << 21) | (1u << 23));
  IODelay(30);
  gPmuPwr1 = rd32(gPmu, 0x0150u);

  // Open PHP root & PCIE_1L2 (ComboPhy0) clocks + deassert resets (exact edk2-rockchip PciSetupClocks)
  wr32(gPhpTopCru, 0x0800u, (1u << 17) | (1u << 25) | (1u << 21) | (1u << 18));
  wr32(gPhpTopCru, 0x0a00u, (1u << 21) | (1u << 18));
  wr32(gCru, 0x0880u, 0xffff0000u);
  wr32(gCru, 0x0884u, (1u << 27) | (1u << 22));
  wr32(gCru, 0x0888u, (1u << 21) | (1u << 16));
  wr32(gCru, 0x0894u, ((1u << 0) | (1u << 4) | (1u << 7) | (1u << 10)) << 16); // PIPEPHY0_REF + PMALIVE0 + ACLK_SATA0 + RXOOB0
  wr32(gCru, 0x0898u, (1u << 29) | (1u << (3 + 16)) | (1u << (6 + 16)));      // PCIE1L2_PIPE + PIPEPHY0_PIPE_G + ASIC_G
  wr32(gCru, 0x0934u, ((1u << 0) | (1u << 3)) << 16);                         // CLK_REF_PIPE_PHY0_OSC/PLL_SRC
  wr32(gCru, 0x0a84u, (1u << 17));                                            // resetn_pcie_1l2_power_up deassert
  wr32(gCru, 0x0a94u, (1u << (7 + 16)));                                      // SRST_A_SATA0 deassert
  IODelay(40);

  // Phase 1: Configure ComboPhy0 for PCIe 2.0 x1 & probe pcie2x1l2 APB Root Complex client
  wr32(gCru, 0x0b34u, (1u << (6 + 16)) | (1u << 6)); // assert SRST_REF_PIPE_PHY0 (1238 -> reg 77 bit 6)
  IODelay(20);
  wr32(gPhy0Grf, 0x00u, 0xffff1000u);
  wr32(gPhy0Grf, 0x04u, 0xffff4000u);
  wr32(gPhy0Grf, 0x08u, 0xffff0101u);
  wr32(gPhy0Grf, 0x0cu, 0xffff0200u);
  wr32(gPhy0, 0x74u, 0xc0u);
  uint32_t kvco = (rd32(gPhy0, 0x80u) & ~(7u << 2)) | (4u << 2);
  wr32(gPhy0, 0x80u, kvco);
  wr32(gPhy0, 0x6cu, 0x4cu);
  wr32(gPhy0, 0x28u, 0xb0u);
  wr32(gPhy0, 0x2cu, 0x47u);
  wr32(gPhy0, 0x34u, 0x57u);
  wr32(gCru, 0x0b34u, (1u << (6 + 16))); // deassert SRST_REF_PIPE_PHY0
  IODelay(200);

  // Set pcie2x1l2 DEVICE_TYPE_RC (4 << 4 = 0x40) via hiword write-mask
  wr32(gPcieApb, 0x0000u, (0x00f0u << 16) | 0x0040u);
  IODelay(20);
  gPcieCon    = rd32(gPcieApb, 0x0000u);
  gPciePwr    = rd32(gPcieApb, 0x002cu);
  gPcieLtssm  = rd32(gPcieApb, 0x0300u);
  gPcieLinkUp = ((gPcieLtssm & 0x30000u) == 0x30000u) ? 1u : 0u;
  if ((gPcieCon & 0x00f0u) == 0x0040u) gModeMask |= 1u;

  // Phase 2: Switch ComboPhy0 to SATA 3.0 6 Gbps mode & initialize DWC-AHCI @ 0xfe210000
  wr32(gCru, 0x0b34u, (1u << (6 + 16)) | (1u << 6));
  IODelay(20);
  wr32(gPhy0, 0x38u, 0x41u);
  wr32(gPhy0, 0x18u, 0x8fu);
  wr32(gPhy0, 0x7cu, 0x50u);
  wr32(gPhy0, 0x24u, 0x07u);
  wr32(gPhy0Grf, 0x00u, 0xffff0129u);
  wr32(gPhy0Grf, 0x04u, 0xffff4000u);
  wr32(gPhy0Grf, 0x08u, 0xffff80c1u);
  wr32(gPhy0Grf, 0x0cu, 0xffff4007u);
  wr32(gCru, 0x0b34u, (1u << (6 + 16)));
  IODelay(300);

  // Enable AHCI mode (GHC.AE = bit 31) and Port 0 implemented (PI = 1)
  wr32(gSata0, 0x000cu, 1u);
  wr32(gSata0, 0x0004u, rd32(gSata0, 0x0004u) | 0x80000000u);
  gAhciCap  = rd32(gSata0, 0x0000u);
  gAhciGhc  = rd32(gSata0, 0x0004u);
  gAhciPi   = rd32(gSata0, 0x000cu);
  gAhciVs   = rd32(gSata0, 0x0010u);
  gAhciCap2 = rd32(gSata0, 0x0024u);

  // Stop Port 0 ST & FRE before programming <4 GiB Command List & FIS DMA addresses
  uint32_t pcmd = rd32(gSata0, 0x0118u);
  wr32(gSata0, 0x0118u, pcmd & ~((1u << 0) | (1u << 4)));
  for (unsigned w = 0; w < 500u; ++w) {
    if ((rd32(gSata0, 0x0118u) & ((1u << 15) | (1u << 14))) == 0u) break;
    IODelay(10);
  }

  volatile uint32_t *dmaW = reinterpret_cast<volatile uint32_t *>(gDmaVirt);
  for (uint32_t i = 0; i < (kDmaPhysSize / 4u); ++i) dmaW[i] = 0u;
  dsb();

  // Populate 32 AHCI Command Headers (32 B each @ 0x30e00000) -> Command Tables @ 0x30e02000 + s*0x100
  for (uint32_t s = 0; s < 32u; ++s) {
    volatile uint32_t *hdr = reinterpret_cast<volatile uint32_t *>(gDmaVirt + s * 32u);
    const uint32_t ctba = gDmaPhysBase + 0x2000u + s * 0x100u;
    hdr[0] = (1u << 16) | 5u; // PRDTL=1, CFL=5 dwords (20 B H2D Register FIS)
    hdr[1] = 0u;
    hdr[2] = ctba;
    hdr[3] = 0u;
    volatile uint32_t *ct = reinterpret_cast<volatile uint32_t *>(gDmaVirt + 0x2000u + s * 0x100u);
    ct[0] = 0x00ec8027u; // FIS Type 0x27 (H2D), C=1, ATA CMD 0xEC (IDENTIFY DEVICE)
    ct[3] = 0x01000000u;
    ct[0x80u >> 2] = gDmaPhysBase + 0x8000u + s * 512u; // PRDT[0].DBA
    ct[0x84u >> 2] = 0u;
    ct[0x8cu >> 2] = 511u; // DBC = 512 bytes - 1
  }
  dsb();

  wr32(gSata0, 0x0100u, gDmaPhysBase);           // PxCLB
  wr32(gSata0, 0x0104u, 0u);                     // PxCLBU
  wr32(gSata0, 0x0108u, gDmaPhysBase + 0x1000u); // PxFB
  wr32(gSata0, 0x010cu, 0u);                     // PxFBU
  wr32(gSata0, 0x0130u, 0xffffffffu);            // clear PxSERR
  wr32(gSata0, 0x0110u, 0xffffffffu);            // clear PxIS

  // Start FIS Receive DMA Engine (PxCMD.FRE = bit 4 | FBSCP = bit 22) & verify PxCMD.FR (bit 14) goes high
  wr32(gSata0, 0x0118u, (1u << 22) | (1u << 4) | (1u << 2) | (1u << 1));
  for (unsigned w = 0; w < 500u; ++w) {
    if (rd32(gSata0, 0x0118u) & (1u << 14)) break;
    IODelay(10);
  }
  gPort0Cmd  = rd32(gSata0, 0x0118u);
  gPort0Ssts = rd32(gSata0, 0x0128u);
  gPort0Clb  = rd32(gSata0, 0x0100u);
  gPort0Fb   = rd32(gSata0, 0x0108u);
  gFisDmaOk  = ((gPort0Cmd & (1u << 14)) != 0u && gPort0Clb == gDmaPhysBase && gPort0Fb == (gDmaPhysBase + 0x1000u)) ? 1u : 0u;
  if (gAhciVs == 0x00010300u && gFisDmaOk) gModeMask |= 2u;

  gReady = (gModeMask == 3u) ? 1u : 0u;
  printf(kLogInit, gModeMask, gPcieLtssm, gAhciVs, gAhciCap, gFisDmaOk);
  return gReady != 0u;
}

bool ahciIssueCmdLocked(uint8_t ataCmd, uint64_t lba, uint16_t secCnt, uint32_t bytes, bool isWrite) {
  if (!gSata0 || !gDmaVirt || bytes > 32768u) return false;
  if ((rd32(gSata0, 0x0128u) & 0x0fu) != 3u) return false; // PxSSTS.DET != Device Present + PHY comm
  uint32_t pcmd = rd32(gSata0, 0x0118u);
  if ((pcmd & (1u << 0)) == 0u) {
    wr32(gSata0, 0x0118u, pcmd | (1u << 0)); // Start PxCMD.ST
    for (unsigned w = 0u; w < 200u && !(rd32(gSata0, 0x0118u) & (1u << 15)); ++w) IODelay(10);
  }
  volatile uint32_t *hdr = reinterpret_cast<volatile uint32_t *>(gDmaVirt);
  volatile uint32_t *ct  = reinterpret_cast<volatile uint32_t *>(gDmaVirt + 0x2000u);
  hdr[0] = (bytes ? (1u << 16) : 0u) | (isWrite ? (1u << 6) : 0u) | 5u;
  hdr[1] = 0u;
  hdr[2] = gDmaPhysBase + 0x2000u;
  hdr[3] = 0u;
  ct[0] = (static_cast<uint32_t>(ataCmd) << 16) | 0x8027u;
  ct[1] = (0x40u << 24) | static_cast<uint32_t>(lba & 0x00ffffffu);
  ct[2] = static_cast<uint32_t>((lba >> 24) & 0x00ffffffu);
  ct[3] = secCnt;
  ct[4] = 0u;
  ct[0x80u >> 2] = gDmaPhysBase + 0x8000u;
  ct[0x84u >> 2] = 0u;
  ct[0x88u >> 2] = 0u;
  ct[0x8cu >> 2] = bytes ? (bytes - 1u) : 0u;
  dsb();
  wr32(gSata0, 0x0110u, 0xffffffffu);
  wr32(gSata0, 0x0138u, 1u); // PxCI slot 0
  for (unsigned t = 0u; t < 2000u; ++t) {
    if ((rd32(gSata0, 0x0138u) & 1u) == 0u) return (rd32(gSata0, 0x0110u) & (1u << 30)) == 0u;
    if (rd32(gSata0, 0x0110u) & (1u << 30)) return false;
    IODelay(25);
  }
  return false;
}

int sataBlockIo(void *, uint64_t lba, uint32_t count, void *buf, bool isWrite) {
  if (!gLock || !buf) return 5;
  uint8_t *p = static_cast<uint8_t *>(buf);
  IOLockLock(gLock);
  while (count > 0u) {
    uint32_t step = (count > 64u) ? 64u : count;
    uint32_t bytes = step * 512u;
    if (isWrite) memcpy(gDmaVirt + 0x8000u, p, bytes);
    dsb();
    if (!ahciIssueCmdLocked(isWrite ? 0x35u : 0x25u, lba, static_cast<uint16_t>(step), bytes, isWrite)) {
      IOLockUnlock(gLock);
      return 5;
    }
    if (!isWrite) memcpy(p, gDmaVirt + 0x8000u, bytes);
    lba += step;
    p += bytes;
    count -= step;
  }
  IOLockUnlock(gLock);
  return 0;
}

void sataProbeMountIfPresent() {
  if (!gLock) return;
  uint64_t blocks = 0ULL;
  void *toDetach = nullptr;
  IOLockLock(gLock);
  if (gReady && gSata0) {
    const uint32_t ssts = rd32(gSata0, 0x0128u);
    gPort0Ssts = ssts;
    if (!gSataBlkHandle && (ssts & 0x0fu) == 3u) {
      if (ahciIssueCmdLocked(0xecu, 0ULL, 0u, 512u, false)) {
        const uint16_t *id = reinterpret_cast<const uint16_t *>(gDmaVirt + 0x8000u);
        blocks = static_cast<uint64_t>(id[100]) | (static_cast<uint64_t>(id[101]) << 16) |
                 (static_cast<uint64_t>(id[102]) << 32) | (static_cast<uint64_t>(id[103]) << 48);
        if (blocks == 0ULL) blocks = static_cast<uint64_t>(id[60]) | (static_cast<uint64_t>(id[61]) << 16);
        gSataBlocks = blocks;
      }
    } else if (gSataBlkHandle && (ssts & 0x0fu) != 3u) {
      toDetach = gSataBlkHandle;
      gSataBlkHandle = nullptr;
      gSataBlocks = 0ULL;
    }
  }
  IOLockUnlock(gLock);
  if (toDetach) firefly_ext_block_detach(toDetach);
  if (blocks > 0ULL) {
    void *h = firefly_ext_block_attach("Firefly SATA0", 512u, blocks, false, true, sataBlockIo, nullptr);
    IOLockLock(gLock);
    if (!gSataBlkHandle && gSata0 && ((rd32(gSata0, 0x0128u) & 0x0fu) == 3u)) gSataBlkHandle = h;
    else toDetach = h;
    IOLockUnlock(gLock);
    if (toDetach) firefly_ext_block_detach(toDetach);
  }
}

void sataHotplugThread(void *, wait_result_t) {
  IOSleep(15000);
  if (gLock) {
    IOLockLock(gLock);
    (void)ensureInitLocked();
    IOLockUnlock(gLock);
  }
  for (;;) {
    sataProbeMountIfPresent();
    IOSleep(5000);
  }
}

int psOpenClose(dev_t, int, int, struct proc *) { return 0; }
int psRead(dev_t, struct uio *uio, int) {
  if (!uio || !gLock) return 22;
  IOLockLock(gLock);
  if (!ensureInitLocked()) { IOLockUnlock(gLock); return 6; }
  char kbuf[640];
  size_t len = firefly_pciesata_format(kbuf, sizeof(kbuf) - 2u);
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

int psWrite(dev_t, struct uio *uio, int) {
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
  firefly_cdev_sync_slot(13u);
  return 0;
}
int psStop(void *, int) { return 0; }
int psReset(int) { return 0; }
int psSelect(dev_t, int, void *, struct proc *) { return 1; }
int psMmap(dev_t, int64_t off, int prot) { if (gLock) { IOLockLock(gLock); (void)ensureInitLocked(); IOLockUnlock(gLock); } return firefly_cdev_mmap_slot(13u, off, prot); }
void psStrategy(void *) {}

int psIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data || !gLock) return 22;
  IOLockLock(gLock);
  const bool ok = ensureInitLocked();
  if (!ok) {
    IOLockUnlock(gLock);
    return 6;
  }
  if (cmd == FIREFLY_PCIESATA_IOC_INFO) {
    auto *info = reinterpret_cast<FireflyPcieSataInfo *>(data);
    bzero(info, sizeof(*info));
    info->magic               = FIREFLY_PCIESATA_MAGIC;
    info->ready               = gReady;
    info->pmu_pwr1            = gPmuPwr1;
    info->combophy0_mode_mask = gModeMask;
    info->pcie_apb_con        = gPcieCon;
    info->pcie_pwr_con        = gPciePwr;
    info->pcie_ltssm          = gPcieLtssm;
    info->pcie_link_up        = gPcieLinkUp;
    info->ahci_cap            = gAhciCap;
    info->ahci_ghc            = gAhciGhc;
    info->ahci_vs             = gAhciVs;
    info->ahci_pi             = gAhciPi;
    info->ahci_cap2           = gAhciCap2;
    info->port0_cmd           = rd32(gSata0, 0x0118u);
    info->port0_ssts          = rd32(gSata0, 0x0128u);
    info->port0_clb           = gPort0Clb;
    info->port0_fb            = gPort0Fb;
    info->dma_phys_base       = gDmaPhysBase;
    info->fis_dma_ok          = gFisDmaOk;
    info->total_runs          = gTotalRuns;
    info->last_bench_us       = gLastUs;
    IOLockUnlock(gLock);
    sataProbeMountIfPresent();
    return 0;
  }
  if (cmd == FIREFLY_PCIESATA_IOC_BENCH) {
    auto *req = reinterpret_cast<FireflyPcieSataBenchReq *>(data);
    uint32_t iters = req->iters ? req->iters : 32u;
    if (iters > 128u) iters = 128u;
    const uint64_t t0 = nowUs();
    uint32_t crc = 0x811c9dc5u;
    uint32_t okSlots = 0u;
    for (uint32_t i = 0; i < iters; ++i) {
      const uint32_t s = i & 31u;
      volatile uint32_t *hdr = reinterpret_cast<volatile uint32_t *>(gDmaVirt + s * 32u);
      volatile uint32_t *ct  = reinterpret_cast<volatile uint32_t *>(gDmaVirt + 0x2000u + s * 0x100u);
      ct[1] = i; // LBA low word
      dsb();
      // Verify AHCI HBA register & DMA Command Header / FIS Receive engine coherency
      const uint32_t clb = rd32(gSata0, 0x0100u);
      const uint32_t pcmd = rd32(gSata0, 0x0118u);
      if (clb == gDmaPhysBase && (pcmd & (1u << 14)) != 0u && hdr[2] == (gDmaPhysBase + 0x2000u + s * 0x100u) && ct[1] == i) {
        crc = (crc ^ (clb + ct[0] + i)) * 0x01000193u;
        ++okSlots;
      }
    }
    uint64_t dt = nowUs() - t0;
    if (dt == 0ULL) dt = 1ULL;
    ++gTotalRuns;
    gLastUs = static_cast<uint32_t>(dt);
    req->completed_slots = okSlots;
    req->ahci_vs         = gAhciVs;
    req->fis_engine_ok   = gFisDmaOk;
    req->elapsed_us      = gLastUs;
    req->ring_crc32      = crc;
    IOLockUnlock(gLock);
    return (okSlots == iters && gFisDmaOk) ? 0 : 5;
  }
  IOLockUnlock(gLock);
  return 25;
}

const struct cdevsw FF_KCONST gPcieSataCdevsw = {
  psOpenClose, psOpenClose, psRead, psWrite,
  psIoctl, psStop, psReset, nullptr,
  psSelect, psMmap, psStrategy, nullptr, nullptr, 0
};

} // namespace

extern "C" void firefly_pciesata_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gLock) gLock = IOLockAlloc();
  int major = cdevsw_add(-1, &gPcieSataCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kDevName);
  }
}

extern "C" void firefly_pciesata_start(void) {
  static bool started = false;
  if (started) return;
  started = true;
  if (!gLock) gLock = IOLockAlloc();
  thread_t th = nullptr;
  if (kernel_thread_start(sataHotplugThread, nullptr, &th) == KERN_SUCCESS && th) {
    thread_set_thread_name(th, kSataThrd);
    thread_deallocate(th);
  }
}

extern "C" size_t firefly_pciesata_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  int n = snprintf(buf, cap, kSysctlFmt,
      gReady, gModeMask, gPcieCon, gPcieLtssm, gPcieLinkUp,
      gAhciVs, gAhciCap, gAhciPi, gPort0Ssts, gPort0Clb, gFisDmaOk, gTotalRuns, gLastUs);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

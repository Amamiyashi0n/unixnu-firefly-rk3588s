// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// Rk3588Gmac1: Native Synopsys DWC EQoS 4.20a Gigabit Ethernet driver (en0)
// + /dev/rkgmac & sysctl debug.firefly_gmac E2E MAC/DMA Loopback & RTL8211F-VD MDIO Audit.

#include "Rk3588Gmac1.h"
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOBufferMemoryDescriptor.h>
#include <IOKit/IODeviceTreeSupport.h>
#include <kern/clock.h>
#include <libkern/c++/OSData.h>
#include <kern/thread.h>
#include <pexpert/pexpert.h>
#include <sys/systm.h>
#undef BSD_KERNEL_PRIVATE
#undef XNU_KERNEL_PRIVATE
#include <net/ethernet.h>
#include <net/if.h>
#include <net/if_media.h>
#include <net/if_ether.h>
#include <net/kpi_interface.h>
#include <net/if_types.h>
#include <sys/mbuf.h>
#include <sys/sockio.h>
#include <sys/kern_event.h>
#include <stdint.h>
#include <string.h>

#define FF_KCONST __attribute__((section("__DATA_CONST,__const")))

extern "C" {
#ifndef DLT_EN10MB
#define DLT_EN10MB 1
#endif
errno_t bpf_attach(ifnet_t interface, u_int32_t data_link_type, u_int32_t header_length,
                   void *send_func, void *tap_func);
int dlil_post_complete_msg(ifnet_t ifp, struct kev_msg *event);
vm_offset_t ml_io_map(vm_offset_t phys_addr, vm_size_t size);
vm_offset_t ml_io_map_wcomb(vm_offset_t phys_addr, vm_size_t size);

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

extern "C" size_t firefly_gmac_format(char *buf, size_t cap);

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
extern "C" void firefly_cdev_sync_slot(uint32_t slot);

namespace {

const char FF_KCONST kStrChosen[]     = "/chosen";
const char FF_KCONST kStrChipId[]     = "unique-chip-id";
const char FF_KCONST kStrVerLog[]     = "FireflyGmac1: version=0x%08x hwfeat1=0x%08x mac=%02x:%02x:%02x:%02x:%02x:%02x\n";
const char FF_KCONST kStrSwrTimeout[] = "FireflyGmac1: DMA SWR timeout!\n";
const char FF_KCONST kStrPhyFound[]   = "FireflyGmac1: PHY found at addr=%d id=0x%04x:0x%04x\n";
const char FF_KCONST kStrNoPhy[]      = "FireflyGmac1: no PHY found on MDIO\n";
const char FF_KCONST kStrLinkUp[]     = "FireflyGmac1: LINK UP %u Mbps %s-duplex\n";
const char FF_KCONST kStrFull[]       = "full";
const char FF_KCONST kStrHalf[]       = "half";
const char FF_KCONST kStrLinkDown[]   = "FireflyGmac1: LINK DOWN\n";
const char FF_KCONST kStrStarting[]   = "FireflyGmac1: starting RK3588S GMAC1 @ 0xfe1c0000\n";
const char FF_KCONST kStrMapFail[]    = "FireflyGmac1: map/lock failed\n";
const char FF_KCONST kStrDmaInv[]     = "FireflyGmac1: DMA invalid bus=0x%llx len=%llu\n";
const char FF_KCONST kStrDmaFail[]    = "FireflyGmac1: DMA alloc failed (and static low-4G map failed)\n";
const char FF_KCONST kStrIfName[]     = "en";
const char FF_KCONST kStrIfAllocErr[] = "FireflyGmac1: ifnet_allocate_extended failed (%d)\n";
const char FF_KCONST kStrIfAttErr[]   = "FireflyGmac1: ifnet_attach failed (%d)\n";
const char FF_KCONST kStrAttached[]   = "FireflyGmac1: attached en0 (mac=%02x:%02x:%02x:%02x:%02x:%02x dma=0x%08x)\n";
const char FF_KCONST kStrBootArg[]    = "ethernet";
const char FF_KCONST kStrDevName[]    = "rkgmac";
const char FF_KCONST kStrSysctlFmt[]  =
    "ready=%u ver=0x%08x hwf1=0x%08x phy_addr=%d phy_id=0x%08x link=%u speed=%u duplex=%u "
    "dma=0x%08x tx_pkts=%llu rx_pkts=%llu loop_frames=%u loop_mbps=%u loop_mism=%u";
const uint8_t FF_KCONST kBcast[6]     = { 0xff, 0xff, 0xff, 0xff, 0xff, 0xff };

constexpr uint64_t kGmac1Phys     = 0xfe1c0000ULL;
constexpr uint64_t kPhpGrfPhys    = 0xfd5b0000ULL;
constexpr uint32_t kPhpGrfClkCon1 = 0x0070;

constexpr uint32_t kMAC_CONFIG        = 0x0000;
constexpr uint32_t kMAC_PACKET_FILTER = 0x0008;
constexpr uint32_t kMAC_Q0_TX_FCTRL   = 0x0070;
constexpr uint32_t kMAC_RX_FCTRL      = 0x0090;
constexpr uint32_t kMAC_RXQ_CTRL0     = 0x00a0;
constexpr uint32_t kMAC_1US_TIC       = 0x00dc;
constexpr uint32_t kMAC_VERSION       = 0x0110;
constexpr uint32_t kMAC_HW_FEATURE1   = 0x0120;
constexpr uint32_t kMAC_MDIO_ADDR     = 0x0200;
constexpr uint32_t kMAC_MDIO_DATA     = 0x0204;
constexpr uint32_t kMAC_ADDR0_HIGH    = 0x0300;
constexpr uint32_t kMAC_ADDR0_LOW     = 0x0304;
constexpr uint32_t kMMC_CONTROL       = 0x0700;

constexpr uint32_t kMTL_TXQ0_OPMODE   = 0x0d00;
constexpr uint32_t kMTL_RXQ0_OPMODE   = 0x0d30;

constexpr uint32_t kDMA_MODE          = 0x1000;
constexpr uint32_t kDMA_SYSBUS_MODE   = 0x1004;
constexpr uint32_t kDMA_CH0_CTRL      = 0x1100;
constexpr uint32_t kDMA_CH0_TX_CTRL   = 0x1104;
constexpr uint32_t kDMA_CH0_RX_CTRL   = 0x1108;
constexpr uint32_t kDMA_CH0_TX_BASE_HI = 0x1110;
constexpr uint32_t kDMA_CH0_TX_BASE   = 0x1114;
constexpr uint32_t kDMA_CH0_RX_BASE_HI = 0x1118;
constexpr uint32_t kDMA_CH0_RX_BASE   = 0x111c;
constexpr uint32_t kDMA_CH0_TX_TAIL   = 0x1120;
constexpr uint32_t kDMA_CH0_RX_TAIL   = 0x1128;
constexpr uint32_t kDMA_CH0_TX_RLEN   = 0x112c;
constexpr uint32_t kDMA_CH0_RX_RLEN   = 0x1130;
constexpr uint32_t kDMA_CH0_INTR_EN   = 0x1134;
constexpr uint32_t kDMA_CH0_STATUS    = 0x1160;

constexpr uint32_t kTxCount      = 32;
constexpr uint32_t kRxCount      = 32;
constexpr uint32_t kDescStride   = 64;
constexpr uint32_t kBufSize      = 2048;
constexpr uint32_t kOffTxDesc    = 0x0000;
constexpr uint32_t kOffRxDesc    = 0x0800;
constexpr uint32_t kOffTxBufs    = 0x1000;
constexpr uint32_t kOffRxBufs    = kOffTxBufs + kTxCount * kBufSize;
constexpr uint32_t kDmaTotalSize = 256 * 1024;

constexpr uint32_t kTDES2_IOC      = (1u << 31);
constexpr uint32_t kTDES3_OWN      = (1u << 31);
constexpr uint32_t kTDES3_FD       = (1u << 29);
constexpr uint32_t kTDES3_LD       = (1u << 28);

constexpr uint32_t kRDES3_OWN      = (1u << 31);
constexpr uint32_t kRDES3_IOC      = (1u << 30);
constexpr uint32_t kRDES3_BUF1V    = (1u << 24);
constexpr uint32_t kRDES3_CTXT     = (1u << 30);
constexpr uint32_t kRDES3_FD       = (1u << 29);
constexpr uint32_t kRDES3_LD       = (1u << 28);
constexpr uint32_t kRDES3_ES       = (1u << 15);
constexpr uint32_t kRDES3_LEN_MASK = 0x7fffu;

struct EqosDesc {
  uint32_t d0;
  uint32_t d1;
  uint32_t d2;
  uint32_t d3;
};

struct GmacState {
  volatile uint32_t *gmac;
  volatile uint32_t *phpGrf;

  IOBufferMemoryDescriptor *dmaMem;
  uint8_t  *dmaVirt;
  uint32_t  dmaBus;

  IOLock   *txLock;
  IOLock   *ioctlLock;
  uint32_t  txHead;
  uint32_t  rxCur;

  int       phyAddr;
  uint32_t  phyId;
  uint32_t  phyBmcr;
  uint32_t  phyBmsr;
  uint32_t  macVersion;
  uint32_t  hwFeature1;
  bool      linkUp;
  uint32_t  speed;
  bool      fullDuplex;
  uint8_t   mac[6];

  ifnet_t   ifp;
  bpf_packet_func bpfTap;
  bpf_tap_mode    bpfMode;

  uint64_t  rxPkts;
  uint64_t  txPkts;
  uint64_t  rxDrops;
  uint64_t  txDrops;

  volatile uint32_t ready;
  volatile uint32_t loopbackMode;
  uint32_t  lastLoopFrames;
  uint32_t  lastLoopBytes;
  uint32_t  lastLoopUs;
  uint32_t  lastLoopMbps;
  uint32_t  lastLoopMism;
};

static GmacState gNet = {};
static bool gNetStarted = false;

uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000ULL;
}

uint32_t crc32Update(uint32_t crc, const uint8_t *p, uint32_t n) {
  crc = ~crc;
  for (uint32_t i = 0; i < n; ++i) {
    crc ^= p[i];
    for (unsigned b = 0; b < 8; ++b) {
      crc = (crc >> 1) ^ (0xedb88320u & (0u - (crc & 1u)));
    }
  }
  return ~crc;
}

inline uint32_t rd32(volatile uint32_t *base, uint32_t off) {
  uint32_t v = base[off / 4];
  __asm__ volatile("dsb ld" ::: "memory");
  return v;
}

inline void wr32(volatile uint32_t *base, uint32_t off, uint32_t val) {
  __asm__ volatile("dsb st" ::: "memory");
  base[off / 4] = val;
  __asm__ volatile("dsb sy" ::: "memory");
}

void dmaCleanInv(void *virt, size_t bytes) {
  uint64_t ctr;
  __asm__ volatile("mrs %0, ctr_el0" : "=r"(ctr));
  const uintptr_t line = static_cast<uintptr_t>(4) << ((ctr >> 16) & 15);
  const uintptr_t end = reinterpret_cast<uintptr_t>(virt) + bytes;
  __asm__ volatile("dsb sy" ::: "memory");
  for (uintptr_t a = reinterpret_cast<uintptr_t>(virt) & ~(line - 1); a < end; a += line)
    __asm__ volatile("dc civac, %0" ::"r"(a) : "memory");
  __asm__ volatile("dsb sy" ::: "memory");
}

inline EqosDesc *txDesc(uint32_t idx) {
  return reinterpret_cast<EqosDesc *>(gNet.dmaVirt + kOffTxDesc + idx * kDescStride);
}
inline uint32_t txDescBus(uint32_t idx) {
  return gNet.dmaBus + kOffTxDesc + idx * kDescStride;
}
inline uint8_t *txBufVirt(uint32_t idx) {
  return gNet.dmaVirt + kOffTxBufs + idx * kBufSize;
}
inline uint32_t txBufBus(uint32_t idx) {
  return gNet.dmaBus + kOffTxBufs + idx * kBufSize;
}

inline EqosDesc *rxDesc(uint32_t idx) {
  return reinterpret_cast<EqosDesc *>(gNet.dmaVirt + kOffRxDesc + idx * kDescStride);
}
inline uint32_t rxDescBus(uint32_t idx) {
  return gNet.dmaBus + kOffRxDesc + idx * kDescStride;
}
inline uint8_t *rxBufVirt(uint32_t idx) {
  return gNet.dmaVirt + kOffRxBufs + idx * kBufSize;
}
inline uint32_t rxBufBus(uint32_t idx) {
  return gNet.dmaBus + kOffRxBufs + idx * kBufSize;
}

int mdioRead(int phy, uint32_t reg) {
  for (int i = 0; i < 2000; ++i) {
    if ((rd32(gNet.gmac, kMAC_MDIO_ADDR) & 1u) == 0) break;
    IODelay(10);
  }
  uint32_t val = (static_cast<uint32_t>(phy) << 21) | (reg << 16) | (1u << 8) | (3u << 2) | 1u;
  wr32(gNet.gmac, kMAC_MDIO_ADDR, val);
  for (int i = 0; i < 2000; ++i) {
    if ((rd32(gNet.gmac, kMAC_MDIO_ADDR) & 1u) == 0) {
      return static_cast<int>(rd32(gNet.gmac, kMAC_MDIO_DATA) & 0xffffu);
    }
    IODelay(10);
  }
  return -1;
}

bool mdioWrite(int phy, uint32_t reg, uint16_t data) {
  for (int i = 0; i < 2000; ++i) {
    if ((rd32(gNet.gmac, kMAC_MDIO_ADDR) & 1u) == 0) break;
    IODelay(10);
  }
  wr32(gNet.gmac, kMAC_MDIO_DATA, data);
  uint32_t val = (static_cast<uint32_t>(phy) << 21) | (reg << 16) | (1u << 8) | (1u << 2) | 1u;
  wr32(gNet.gmac, kMAC_MDIO_ADDR, val);
  for (int i = 0; i < 2000; ++i) {
    if ((rd32(gNet.gmac, kMAC_MDIO_ADDR) & 1u) == 0) return true;
    IODelay(10);
  }
  return false;
}

void setGmac1RgmiiClock(uint32_t speed) {
  uint32_t v = 0;
  if (speed == 1000) {
    v = (1u << 23) | (1u << 24);
  } else if (speed == 100) {
    v = (1u << 23) | (1u << 24) | (1u << 7) | (1u << 8);
  } else {
    v = (1u << 23) | (1u << 24) | (1u << 8);
  }
  wr32(gNet.phpGrf, kPhpGrfClkCon1, v);
}

void applyLinkConfig(uint32_t speed, bool fullDuplex) {
  uint32_t cfg = rd32(gNet.gmac, kMAC_CONFIG);
  if (speed == 1000) {
    cfg &= ~((1u << 15) | (1u << 14));
  } else if (speed == 100) {
    cfg |= (1u << 15) | (1u << 14);
  } else {
    cfg |= (1u << 15);
    cfg &= ~(1u << 14);
  }
  if (fullDuplex) cfg |= (1u << 13);
  else cfg &= ~(1u << 13);
  wr32(gNet.gmac, kMAC_CONFIG, cfg);
  setGmac1RgmiiClock(speed);
}

void armRxDesc(uint32_t idx) {
  dmaCleanInv(rxBufVirt(idx), kBufSize);
  EqosDesc *d = rxDesc(idx);
  d->d0 = rxBufBus(idx);
  d->d1 = 0;
  d->d2 = 0;
  __asm__ volatile("dsb st" ::: "memory");
  d->d3 = kRDES3_OWN | kRDES3_IOC | kRDES3_BUF1V;
  dmaCleanInv(d, kDescStride);
}

void readMacAddress() {
  uint32_t hi = rd32(gNet.gmac, kMAC_ADDR0_HIGH);
  uint32_t lo = rd32(gNet.gmac, kMAC_ADDR0_LOW);
  uint8_t cand[6] = {
    static_cast<uint8_t>(lo & 0xff),
    static_cast<uint8_t>((lo >> 8) & 0xff),
    static_cast<uint8_t>((lo >> 16) & 0xff),
    static_cast<uint8_t>((lo >> 24) & 0xff),
    static_cast<uint8_t>(hi & 0xff),
    static_cast<uint8_t>((hi >> 8) & 0xff),
  };
  bool nonzero = false, nonff = false;
  for (int i = 0; i < 6; ++i) {
    if (cand[i] != 0) nonzero = true;
    if (cand[i] != 0xff) nonff = true;
  }
  if (nonzero && nonff && (cand[0] & 1) == 0) {
    memcpy(gNet.mac, cand, 6);
    return;
  }
  gNet.mac[0] = 0x02; gNet.mac[1] = 0x52; gNet.mac[2] = 0x4b;
  gNet.mac[3] = 0x35; gNet.mac[4] = 0x88; gNet.mac[5] = 0x01;
  if (IORegistryEntry *chosen = IORegistryEntry::fromPath(kStrChosen, gIODTPlane)) {
    if (OSData *cid = OSDynamicCast(OSData, chosen->getProperty(kStrChipId))) {
      if (cid->getLength() >= 4) {
        const uint8_t *p = static_cast<const uint8_t *>(cid->getBytesNoCopy());
        gNet.mac[2] = p[0]; gNet.mac[3] = p[1]; gNet.mac[4] = p[2]; gNet.mac[5] = p[3];
      }
    }
    chosen->release();
  }
}

void writeMacAddress() {
  uint32_t hi = (1u << 31) | (static_cast<uint32_t>(gNet.mac[5]) << 8) | gNet.mac[4];
  uint32_t lo = (static_cast<uint32_t>(gNet.mac[3]) << 24) | (static_cast<uint32_t>(gNet.mac[2]) << 16) |
                (static_cast<uint32_t>(gNet.mac[1]) << 8) | gNet.mac[0];
  wr32(gNet.gmac, kMAC_ADDR0_HIGH, hi);
  wr32(gNet.gmac, kMAC_ADDR0_LOW, lo);
}

bool hwInit() {
  readMacAddress();
  uint32_t ver = rd32(gNet.gmac, kMAC_VERSION);
  uint32_t hwf1 = rd32(gNet.gmac, kMAC_HW_FEATURE1);
  gNet.macVersion = ver;
  gNet.hwFeature1 = hwf1;
  IOLog(kStrVerLog, ver, hwf1, gNet.mac[0], gNet.mac[1], gNet.mac[2], gNet.mac[3], gNet.mac[4], gNet.mac[5]);

  wr32(gNet.gmac, kDMA_MODE, 1u);
  for (int i = 0; i < 500; ++i) {
    if ((rd32(gNet.gmac, kDMA_MODE) & 1u) == 0) break;
    IOSleep(1);
  }
  if (rd32(gNet.gmac, kDMA_MODE) & 1u) {
    IOLog(kStrSwrTimeout);
    return false;
  }

  wr32(gNet.gmac, kMAC_1US_TIC, 124u);

  uint32_t sbm = rd32(gNet.gmac, kDMA_SYSBUS_MODE);
  sbm &= ~((0xfu << 24) | (0xfu << 16));
  sbm |= (1u << 14) | (4u << 24) | (8u << 16) | (1u << 3) | (1u << 2) | (1u << 1);
  wr32(gNet.gmac, kDMA_SYSBUS_MODE, sbm);

  uint32_t ch0 = rd32(gNet.gmac, kDMA_CH0_CTRL);
  ch0 &= ~(0x7u << 18);
  ch0 |= (6u << 18) | (1u << 16);
  wr32(gNet.gmac, kDMA_CH0_CTRL, ch0);

  uint32_t txctl = rd32(gNet.gmac, kDMA_CH0_TX_CTRL);
  txctl |= (1u << 4);
  wr32(gNet.gmac, kDMA_CH0_TX_CTRL, txctl);

  uint32_t rxctl = rd32(gNet.gmac, kDMA_CH0_RX_CTRL);
  rxctl &= ~(0x3fffu << 1);
  rxctl |= (kBufSize << 1);
  wr32(gNet.gmac, kDMA_CH0_RX_CTRL, rxctl);

  wr32(gNet.gmac, kMMC_CONTROL, (1u << 3) | (1u << 4) | (1u << 5));

  uint32_t txfifo_code = (hwf1 >> 6) & 0x1fu;
  uint32_t rxfifo_code = hwf1 & 0x1fu;
  uint32_t tqs = ((128u << txfifo_code) / 256u) - 1u;
  uint32_t rqs = ((128u << rxfifo_code) / 256u) - 1u;
  wr32(gNet.gmac, kMTL_TXQ0_OPMODE, (tqs << 16) | (2u << 2) | (1u << 1));
  wr32(gNet.gmac, kMTL_RXQ0_OPMODE, (rqs << 20) | (1u << 5) | (1u << 4) | (1u << 3));

  wr32(gNet.gmac, kMAC_Q0_TX_FCTRL, (0xffffu << 16) | (1u << 1));
  wr32(gNet.gmac, kMAC_RX_FCTRL, 1u);
  wr32(gNet.gmac, kMAC_RXQ_CTRL0, 2u);

  writeMacAddress();
  wr32(gNet.gmac, kMAC_PACKET_FILTER, (1u << 4));

  wr32(gNet.gmac, kMAC_CONFIG, (1u << 21) | (1u << 20) | (1u << 18) | (1u << 13) | (1u << 9));
  setGmac1RgmiiClock(1000);

  bzero(gNet.dmaVirt, kDmaTotalSize);
  dmaCleanInv(gNet.dmaVirt, kDmaTotalSize);
  for (uint32_t i = 0; i < kRxCount; ++i) armRxDesc(i);
  gNet.txHead = 0;
  gNet.rxCur = 0;

  wr32(gNet.gmac, kDMA_CH0_TX_BASE_HI, 0);
  wr32(gNet.gmac, kDMA_CH0_TX_BASE, txDescBus(0));
  wr32(gNet.gmac, kDMA_CH0_TX_RLEN, kTxCount - 1);
  wr32(gNet.gmac, kDMA_CH0_TX_TAIL, txDescBus(0));

  wr32(gNet.gmac, kDMA_CH0_RX_BASE_HI, 0);
  wr32(gNet.gmac, kDMA_CH0_RX_BASE, rxDescBus(0));
  wr32(gNet.gmac, kDMA_CH0_RX_RLEN, kRxCount - 1);
  wr32(gNet.gmac, kDMA_CH0_RX_TAIL, rxDescBus(kRxCount));

  wr32(gNet.gmac, kDMA_CH0_INTR_EN, 0);

  wr32(gNet.gmac, kDMA_CH0_TX_CTRL, rd32(gNet.gmac, kDMA_CH0_TX_CTRL) | 1u);
  wr32(gNet.gmac, kDMA_CH0_RX_CTRL, rd32(gNet.gmac, kDMA_CH0_RX_CTRL) | 1u);
  wr32(gNet.gmac, kMAC_CONFIG, rd32(gNet.gmac, kMAC_CONFIG) | 3u);

  gNet.phyAddr = -1;
  for (int p = 1; p < 32; ++p) {
    int id1 = mdioRead(p, 2);
    int id2 = mdioRead(p, 3);
    if (id1 > 0 && id1 != 0xffff) {
      gNet.phyAddr = p;
      gNet.phyId = (static_cast<uint32_t>(id1) << 16) | static_cast<uint32_t>(id2 & 0xffff);
      IOLog(kStrPhyFound, p, id1, id2);
      break;
    }
  }
  if (gNet.phyAddr < 0) {
    int id1 = mdioRead(0, 2);
    int id2 = mdioRead(0, 3);
    if (id1 > 0 && id1 != 0xffff) {
      gNet.phyAddr = 0;
      gNet.phyId = (static_cast<uint32_t>(id1) << 16) | static_cast<uint32_t>(id2 & 0xffff);
      IOLog(kStrPhyFound, 0, id1, id2);
    } else {
      IOLog(kStrNoPhy);
    }
  }
  return true;
}

void pollPhyLink() {
  if (gNet.phyAddr < 0) return;
  int bmcr = mdioRead(gNet.phyAddr, 0);
  if (bmcr >= 0) gNet.phyBmcr = static_cast<uint32_t>(bmcr);
  (void)mdioRead(gNet.phyAddr, 1);
  int bmsr = mdioRead(gNet.phyAddr, 1);
  if (bmsr < 0) return;
  gNet.phyBmsr = static_cast<uint32_t>(bmsr);
  bool up = (bmsr & 0x0004) != 0;

  uint32_t spd = 1000;
  bool fd = true;
  if (up) {
    int gctl = mdioRead(gNet.phyAddr, 9);
    int gsts = mdioRead(gNet.phyAddr, 10);
    int anar = mdioRead(gNet.phyAddr, 4);
    int anlpar = mdioRead(gNet.phyAddr, 5);
    if (gctl >= 0 && gsts >= 0 && ((gctl & 0x0200) && (gsts & 0x0800))) {
      spd = 1000; fd = true;
    } else if (gctl >= 0 && gsts >= 0 && ((gctl & 0x0100) && (gsts & 0x0400))) {
      spd = 1000; fd = false;
    } else if (anar >= 0 && anlpar >= 0) {
      int common = anar & anlpar;
      if (common & 0x0100) { spd = 100; fd = true; }
      else if (common & 0x0080) { spd = 100; fd = false; }
      else if (common & 0x0040) { spd = 10; fd = true; }
      else { spd = 10; fd = false; }
    }
  }

  if (up != gNet.linkUp || (up && (spd != gNet.speed || fd != gNet.fullDuplex))) {
    const bool prevUp = gNet.linkUp;
    gNet.linkUp = up;
    gNet.speed = spd;
    gNet.fullDuplex = fd;
    if (up) {
      applyLinkConfig(spd, fd);
      if (gNet.ifp) {
        ifnet_set_baudrate(gNet.ifp, static_cast<uint64_t>(spd) * 1000000ULL);
        ifnet_set_flags(gNet.ifp, IFF_RUNNING, IFF_RUNNING);
        ifnet_touch_lastchange(gNet.ifp);
        if (!prevUp) {
          struct kev_msg ev;
          struct net_event_data nd;
          bzero(&ev, sizeof(ev));
          bzero(&nd, sizeof(nd));
          nd.if_family = ifnet_family(gNet.ifp);
          nd.if_unit   = ifnet_unit(gNet.ifp);
          snprintf(nd.if_name, sizeof(nd.if_name), "%s", ifnet_name(gNet.ifp));
          ev.vendor_code       = KEV_VENDOR_APPLE;
          ev.kev_class         = KEV_NETWORK_CLASS;
          ev.kev_subclass      = KEV_DL_SUBCLASS;
          ev.event_code        = KEV_DL_LINK_ON;
          ev.dv[0].data_ptr    = &nd;
          ev.dv[0].data_length = sizeof(nd);
          (void)dlil_post_complete_msg(gNet.ifp, &ev);
        }
      }
      IOLog(kStrLinkUp, spd, fd ? kStrFull : kStrHalf);
    } else {
      if (gNet.ifp) {
        ifnet_set_flags(gNet.ifp, 0, IFF_RUNNING);
        ifnet_touch_lastchange(gNet.ifp);
        if (prevUp) {
          struct kev_msg ev;
          struct net_event_data nd;
          bzero(&ev, sizeof(ev));
          bzero(&nd, sizeof(nd));
          nd.if_family = ifnet_family(gNet.ifp);
          nd.if_unit   = ifnet_unit(gNet.ifp);
          snprintf(nd.if_name, sizeof(nd.if_name), "%s", ifnet_name(gNet.ifp));
          ev.vendor_code       = KEV_VENDOR_APPLE;
          ev.kev_class         = KEV_NETWORK_CLASS;
          ev.kev_subclass      = KEV_DL_SUBCLASS;
          ev.event_code        = KEV_DL_LINK_OFF;
          ev.dv[0].data_ptr    = &nd;
          ev.dv[0].data_length = sizeof(nd);
          (void)dlil_post_complete_msg(gNet.ifp, &ev);
        }
      }
      IOLog(kStrLinkDown);
    }
  }
}

void deliverRxFrame(const uint8_t *frame, uint32_t len) {
  if (!gNet.ifp || len < 14 || len > 1522) return;
  constexpr size_t kAlign = 2;
  mbuf_t m = nullptr;
  if (mbuf_allocpacket(MBUF_DONTWAIT, len + kAlign, nullptr, &m) || !m) {
    ++gNet.rxDrops;
    return;
  }
  uint32_t done = 0;
  bool first = true;
  for (mbuf_t n = m; n && done < len; n = mbuf_next(n)) {
    size_t room = mbuf_maxlen(n) - mbuf_leadingspace(n);
    if (first) {
      if (room < kAlign + 14) break;
      mbuf_setdata(n, static_cast<uint8_t *>(mbuf_datastart(n)) + mbuf_leadingspace(n) + kAlign, 0);
      room -= kAlign;
      first = false;
    }
    uint32_t take = len - done;
    if (take > room) take = static_cast<uint32_t>(room);
    memcpy(mbuf_data(n), frame + done, take);
    mbuf_setlen(n, take);
    done += take;
  }
  if (done != len) {
    ++gNet.rxDrops;
    mbuf_freem(m);
    return;
  }
  mbuf_pkthdr_setlen(m, len);
  mbuf_pkthdr_setrcvif(m, gNet.ifp);
  if (gNet.bpfTap && (gNet.bpfMode & BPF_MODE_INPUT)) {
    gNet.bpfTap(gNet.ifp, m);
  }
  mbuf_pkthdr_setheader(m, mbuf_data(m));
  mbuf_adj(m, 14);
  if (ifnet_input(gNet.ifp, m, nullptr) == 0) {
    ++gNet.rxPkts;
    ifnet_stat_increment_in(gNet.ifp, 1, len, 0);
  } else {
    ++gNet.rxDrops;
  }
}

errno_t gmacIfOutput(ifnet_t ifp, mbuf_t m) {
  if (!m) return 0;
  size_t len = mbuf_pkthdr_len(m);
  if (len >= 14 && len <= 1522 && gNet.txLock && !__atomic_load_n(&gNet.loopbackMode, __ATOMIC_ACQUIRE)) {
    if (gNet.bpfTap && (gNet.bpfMode & BPF_MODE_OUTPUT)) {
      gNet.bpfTap(ifp, m);
    }
    IOLockLock(gNet.txLock);
    uint32_t idx = gNet.txHead;
    EqosDesc *d = txDesc(idx);
    dmaCleanInv(d, kDescStride);
    for (int w = 0; (d->d3 & kTDES3_OWN) && w < 200; ++w) {
      IODelay(10);
      dmaCleanInv(d, kDescStride);
    }
    if ((d->d3 & kTDES3_OWN) == 0) {
      uint8_t *buf = txBufVirt(idx);
      mbuf_copydata(m, 0, len, buf);
      size_t txLen = len;
      if (txLen < 60) {
        bzero(buf + txLen, 60 - txLen);
        txLen = 60;
      }
      dmaCleanInv(buf, txLen);
      d->d0 = txBufBus(idx);
      d->d1 = 0;
      d->d2 = kTDES2_IOC | static_cast<uint32_t>(txLen);
      __asm__ volatile("dsb st" ::: "memory");
      d->d3 = kTDES3_OWN | kTDES3_FD | kTDES3_LD | static_cast<uint32_t>(txLen);
      dmaCleanInv(d, kDescStride);

      gNet.txHead = (idx + 1) % kTxCount;
      wr32(gNet.gmac, kDMA_CH0_TX_TAIL, gNet.txHead ? txDescBus(gNet.txHead) : txDescBus(kTxCount));
      ++gNet.txPkts;
      ifnet_stat_increment_out(ifp, 1, static_cast<uint32_t>(len), 0);
    } else {
      ++gNet.txDrops;
    }
    IOLockUnlock(gNet.txLock);
  }
  mbuf_freem(m);
  return 0;
}

errno_t gmacIfIoctl(ifnet_t ifp, unsigned long cmd, void *data) {
  if (cmd == SIOCGIFMEDIA) {
    auto *m = static_cast<struct ifmediareq *>(data);
    uint32_t active = IFM_ETHER | IFM_FDX;
    if (gNet.speed == 1000) active |= IFM_1000_T;
    else if (gNet.speed == 100) active |= IFM_100_TX;
    else active |= IFM_10_T;
    m->ifm_current = IFM_ETHER | IFM_AUTO;
    m->ifm_mask = 0;
    m->ifm_status = IFM_AVALID | (gNet.linkUp ? IFM_ACTIVE : 0);
    m->ifm_active = gNet.linkUp ? active : (IFM_ETHER | IFM_NONE);
    m->ifm_count = 1;
    return 0;
  }
  if (cmd == SIOCSIFFLAGS) {
    uint16_t flags = ifnet_flags(ifp);
    uint32_t pf = rd32(gNet.gmac, kMAC_PACKET_FILTER);
    if (flags & IFF_PROMISC) pf |= 1u;
    else pf &= ~1u;
    wr32(gNet.gmac, kMAC_PACKET_FILTER, pf);
    return 0;
  }
  if (cmd == SIOCSIFMTU || cmd == SIOCADDMULTI || cmd == SIOCDELMULTI ||
      cmd == SIOCSIFADDR || cmd == SIOCSIFMEDIA) {
    return 0;
  }
  return ether_ioctl(ifp, static_cast<uint32_t>(cmd), data);
}

errno_t gmacSetBpfTap(ifnet_t, bpf_tap_mode mode, bpf_packet_func cb) {
  gNet.bpfTap = mode ? cb : nullptr;
  gNet.bpfMode = mode;
  return 0;
}

void gmacEventStub(ifnet_t, const struct kev_msg *) {}

int runMacDmaLoopback(FireflyGmacLoopReq *req) {
  if (!__atomic_load_n(&gNet.ready, __ATOMIC_ACQUIRE) || !gNet.gmac || !gNet.txLock || !gNet.ioctlLock) {
    return 6;
  }
  uint32_t count = req->frame_count ? req->frame_count : 64u;
  if (count > 256u) count = 256u;
  uint32_t minB = req->min_frame_bytes ? req->min_frame_bytes : 64u;
  uint32_t maxB = req->max_frame_bytes ? req->max_frame_bytes : 1514u;
  if (minB < 64u) minB = 64u;
  if (maxB > 1514u) maxB = 1514u;
  if (minB > maxB) minB = maxB;
  uint32_t seed = req->seed ? req->seed : 0x3588e2e1u;

  IOLockLock(gNet.ioctlLock);
  __atomic_store_n(&gNet.loopbackMode, 1u, __ATOMIC_RELEASE);
  IOSleep(4);
  IOLockLock(gNet.txLock);

  if (gNet.phyAddr >= 0) {
    int bmcr = mdioRead(gNet.phyAddr, 0);
    int bmsr = mdioRead(gNet.phyAddr, 1);
    if (bmcr >= 0) gNet.phyBmcr = static_cast<uint32_t>(bmcr);
    if (bmsr >= 0) gNet.phyBmsr = static_cast<uint32_t>(bmsr);
  }

  const uint32_t savedCfg = rd32(gNet.gmac, kMAC_CONFIG);
  const uint32_t savedPf  = rd32(gNet.gmac, kMAC_PACKET_FILTER);

  int savedBmcr = -1;
  if (!gNet.linkUp && gNet.phyAddr >= 0) {
    savedBmcr = mdioRead(gNet.phyAddr, 0);
    // Enable RTL8211F-VD IEEE 802.3 1000M Full-Duplex Digital PCS Loopback so PHY drives 125 MHz RGMII_RXC!
    (void)mdioWrite(gNet.phyAddr, 0, 0x4140u);
    IOSleep(25);
  }
  // Select 125 MHz RGMII clock (CRU internal + 125M div) & enable EQoS MAC Internal Loopback (LM = bit 12)
  wr32(gNet.phpGrf, kPhpGrfClkCon1, (1u << 25) | (1u << 9) | (1u << 23) | (1u << 24));
  wr32(gNet.gmac, kMAC_PACKET_FILTER, (1u << 31) | 1u); // RA | PR
  uint32_t lcfg = (savedCfg & ~((7u << 28) | (1u << 15) | (1u << 14))) |
                  (1u << 21) | (1u << 20) | (1u << 18) | (1u << 13) | (1u << 12) | 3u;
  wr32(gNet.gmac, kMAC_CONFIG, lcfg);
  wr32(gNet.gmac, kDMA_CH0_TX_CTRL, rd32(gNet.gmac, kDMA_CH0_TX_CTRL) | 1u);
  wr32(gNet.gmac, kDMA_CH0_RX_CTRL, rd32(gNet.gmac, kDMA_CH0_RX_CTRL) | 1u);
  wr32(gNet.gmac, kDMA_CH0_RX_TAIL, rxDescBus(kRxCount));
  IODelay(100);

  // Drain any pre-existing RX ring entries
  for (uint32_t b = 0; b < kRxCount; ++b) {
    EqosDesc *rd = rxDesc(gNet.rxCur);
    dmaCleanInv(rd, kDescStride);
    if (rd->d3 & kRDES3_OWN) break;
    armRxDesc(gNet.rxCur);
    wr32(gNet.gmac, kDMA_CH0_RX_TAIL, rxDescBus(kRxCount));
    gNet.rxCur = (gNet.rxCur + 1u) % kRxCount;
  }

  uint32_t okFrames = 0u, totBytes = 0u, mism = 0u, crcAcc = 0u;
  const uint32_t span = (maxB - minB) + 1u;
  constexpr uint32_t kBatchMax = 16u;
  uint32_t batchLen[kBatchMax];
  uint32_t batchIdx[kBatchMax];
  const uint64_t t0 = nowUs();

  for (uint32_t base = 0; base < count; ) {
    const uint32_t rem = count - base;
    const uint32_t batch = (rem > kBatchMax) ? kBatchMax : rem;
    uint32_t submitted = 0u;

    for (uint32_t k = 0; k < batch; ++k) {
      const uint32_t f = base + k;
      const uint32_t flen = minB + ((f * 37u) % span);
      const uint32_t tidx = gNet.txHead;
      EqosDesc *td = txDesc(tidx);
      dmaCleanInv(td, kDescStride);
      for (unsigned w = 0; (td->d3 & kTDES3_OWN) && w < 500u; ++w) {
        IODelay(2);
        dmaCleanInv(td, kDescStride);
      }
      if (td->d3 & kTDES3_OWN) { ++mism; break; }

      uint8_t *tbuf = txBufVirt(tidx);
      for (int m = 0; m < 6; ++m) {
        tbuf[m] = gNet.mac[m];
        tbuf[6 + m] = gNet.mac[m];
      }
      tbuf[12] = 0x08; tbuf[13] = 0x00;
      uint32_t s = seed ^ (f * 0x9e3779b9u);
      for (uint32_t i = 14; i < flen; ++i) {
        s ^= s << 13; s ^= s >> 17; s ^= s << 5;
        tbuf[i] = static_cast<uint8_t>(s & 0xffu);
      }
      crcAcc = crc32Update(crcAcc, tbuf, flen);
      dmaCleanInv(tbuf, flen);

      td->d0 = txBufBus(tidx);
      td->d1 = 0;
      td->d2 = kTDES2_IOC | flen;
      __asm__ volatile("dsb st" ::: "memory");
      td->d3 = kTDES3_OWN | kTDES3_FD | kTDES3_LD | flen;
      dmaCleanInv(td, kDescStride);

      batchLen[submitted] = flen;
      batchIdx[submitted] = tidx;
      ++submitted;
      gNet.txHead = (tidx + 1u) % kTxCount;
    }

    if (submitted == 0u) break;
    wr32(gNet.gmac, kDMA_CH0_TX_TAIL, gNet.txHead ? txDescBus(gNet.txHead) : txDescBus(kTxCount));

    for (uint32_t k = 0; k < submitted; ++k) {
      const uint32_t flen = batchLen[k];
      const uint8_t *tbuf = txBufVirt(batchIdx[k]);
      bool got = false;
      for (unsigned w = 0; w < 2000u; ++w) {
        EqosDesc *rd = rxDesc(gNet.rxCur);
        dmaCleanInv(rd, kDescStride);
        const uint32_t r3 = rd->d3;
        if ((r3 & kRDES3_OWN) == 0u) {
          uint32_t rxLen = r3 & kRDES3_LEN_MASK;
          if (rxLen >= flen + 4u) rxLen -= 4u; // strip hardware FCS if present
          uint8_t *rbuf = rxBufVirt(gNet.rxCur);
          dmaCleanInv(rbuf, flen);
          bool match = ((r3 & kRDES3_ES) == 0u) && (rxLen == flen) && (memcmp(rbuf, tbuf, flen) == 0);
          armRxDesc(gNet.rxCur);
          wr32(gNet.gmac, kDMA_CH0_RX_TAIL, rxDescBus(kRxCount));
          gNet.rxCur = (gNet.rxCur + 1u) % kRxCount;
          if (match) {
            ++okFrames;
            totBytes += flen;
          } else {
            ++mism;
          }
          got = true;
          break;
        }
        IODelay(1);
      }
      if (!got) ++mism;
    }
    uint32_t sts = rd32(gNet.gmac, kDMA_CH0_STATUS);
    if (sts & 0xffffu) wr32(gNet.gmac, kDMA_CH0_STATUS, sts & 0xffffu);
    base += batch;
  }

  uint64_t dt = nowUs() - t0;
  if (dt == 0ULL) dt = 1ULL;
  const uint32_t mbps = static_cast<uint32_t>((static_cast<uint64_t>(totBytes) * 8ULL) / dt);

  // Restore live en0 MAC, PHY auto-neg & RGMII IO clock cleanly
  wr32(gNet.gmac, kMAC_CONFIG, savedCfg);
  wr32(gNet.gmac, kMAC_PACKET_FILTER, savedPf);
  wr32(gNet.phpGrf, kPhpGrfClkCon1, (1u << 25));
  if (savedBmcr >= 0 && gNet.phyAddr >= 0) {
    (void)mdioWrite(gNet.phyAddr, 0, static_cast<uint16_t>((savedBmcr & ~0x4000) | 0x1000));
  }
  if (gNet.linkUp) applyLinkConfig(gNet.speed, gNet.fullDuplex);
  else setGmac1RgmiiClock(1000);

  gNet.lastLoopFrames = okFrames;
  gNet.lastLoopBytes  = totBytes;
  gNet.lastLoopUs     = static_cast<uint32_t>(dt);
  gNet.lastLoopMbps   = mbps;
  gNet.lastLoopMism   = mism;

  IOLockUnlock(gNet.txLock);
  __atomic_store_n(&gNet.loopbackMode, 0u, __ATOMIC_RELEASE);
  IOLockUnlock(gNet.ioctlLock);

  req->rx_ok_frames    = okFrames;
  req->total_bytes     = totBytes;
  req->elapsed_us      = static_cast<uint32_t>(dt);
  req->throughput_mbps = mbps;
  req->mismatches      = mism;
  req->payload_crc32   = crcAcc;
  return (mism == 0u && okFrames == count) ? 0 : 5;
}

int gmacDevOpenClose(dev_t, int, int, struct proc *) { return 0; }
int gmacDevRead(dev_t, struct uio *uio, int) {
  if (!uio) return 22;
  char kbuf[512];
  size_t len = firefly_gmac_format(kbuf, sizeof(kbuf) - 2u);
  kbuf[len++] = 0x0a;
  kbuf[len] = 0;
  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<size_t>(off) >= len) return 0;
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  const size_t avail = len - static_cast<size_t>(off);
  const int chunk = (static_cast<size_t>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail);
  return uiomove(kbuf + off, chunk, uio);
}

int gmacDevWrite(dev_t, struct uio *uio, int) {
  if (!uio) return 22;
  if (!__atomic_load_n(&gNet.ready, __ATOMIC_ACQUIRE)) return 6;
  user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  if (resid > 4096) return 22;
  char sink[256];
  while (resid > 0) {
    const int step = (resid > static_cast<user_ssize_t>(sizeof(sink))) ? static_cast<int>(sizeof(sink)) : static_cast<int>(resid);
    int err = uiomove(sink, step, uio);
    if (err) return err;
    resid -= step;
  }
  firefly_cdev_sync_slot(11u);
  return 0;
}
int gmacDevStop(void *, int) { return 0; }
int gmacDevReset(int) { return 0; }
int gmacDevSelect(dev_t, int, void *, struct proc *) { return 1; }
int gmacDevMmap(dev_t, int64_t off, int prot) { return firefly_cdev_mmap_slot(11u, off, prot); }
void gmacDevStrategy(void *) {}

int gmacDevIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!data) return 22;
  if (cmd == FIREFLY_GMAC_IOC_INFO) {
    auto *info = reinterpret_cast<FireflyGmacInfo *>(data);
    bzero(info, sizeof(*info));
    info->magic            = FIREFLY_GMAC_MAGIC;
    info->ready            = __atomic_load_n(&gNet.ready, __ATOMIC_ACQUIRE);
    info->mac_version      = gNet.macVersion;
    info->hw_feature1      = gNet.hwFeature1;
    info->phy_addr         = gNet.phyAddr;
    info->phy_id           = gNet.phyId;
    info->phy_bmcr         = gNet.phyBmcr;
    info->phy_bmsr         = gNet.phyBmsr;
    info->link_up          = gNet.linkUp ? 1u : 0u;
    info->speed_mbps       = gNet.speed ? gNet.speed : 1000u;
    info->full_duplex      = gNet.fullDuplex ? 1u : 0u;
    info->dma_phys_base    = gNet.dmaBus;
    memcpy(info->mac_addr, gNet.mac, 6);
    info->tx_pkts          = gNet.txPkts;
    info->rx_pkts          = gNet.rxPkts;
    info->last_loop_frames = gNet.lastLoopFrames;
    info->last_loop_bytes  = gNet.lastLoopBytes;
    info->last_loop_us     = gNet.lastLoopUs;
    info->last_loop_mbps   = gNet.lastLoopMbps;
    info->last_loop_mism   = gNet.lastLoopMism;
    return 0;
  }
  if (cmd == FIREFLY_GMAC_IOC_LOOPBACK) {
    return runMacDmaLoopback(reinterpret_cast<FireflyGmacLoopReq *>(data));
  }
  return 25;
}

const struct cdevsw FF_KCONST gRkgmacCdevsw = {
  gmacDevOpenClose, gmacDevOpenClose, gmacDevRead, gmacDevWrite,
  gmacDevIoctl, gmacDevStop, gmacDevReset, nullptr,
  gmacDevSelect, gmacDevMmap, gmacDevStrategy, nullptr, nullptr, 0
};

void gmacPollThread(void *, wait_result_t) {
  IOLog(kStrStarting);
  gNet.txLock    = IOLockAlloc();
  gNet.ioctlLock = IOLockAlloc();
  gNet.gmac      = reinterpret_cast<volatile uint32_t *>(ml_io_map(kGmac1Phys, 0x4000));
  gNet.phpGrf    = reinterpret_cast<volatile uint32_t *>(ml_io_map(kPhpGrfPhys, 0x1000));
  if (!gNet.txLock || !gNet.ioctlLock || !gNet.gmac || !gNet.phpGrf) {
    IOLog(kStrMapFail);
    return;
  }

  gNet.dmaMem = IOBufferMemoryDescriptor::inTaskWithPhysicalMask(
      kernel_task,
      static_cast<IOOptionBits>(kIODirectionInOut) | static_cast<IOOptionBits>(kIOMemoryMapperNone) | kIOMemoryPhysicallyContiguous,
      kDmaTotalSize, 0x00000000ffff0000ULL);
  if (gNet.dmaMem && gNet.dmaMem->prepare() == kIOReturnSuccess) {
    IOByteCount len = 0;
    uint64_t bus = gNet.dmaMem->getPhysicalSegment(0, &len, kIOMemoryMapperNone);
    gNet.dmaVirt = static_cast<uint8_t *>(gNet.dmaMem->getBytesNoCopy());
    if (!gNet.dmaVirt || !bus || len < kDmaTotalSize || bus + kDmaTotalSize > 0x100000000ULL) {
      IOLog(kStrDmaInv, (unsigned long long)bus, (unsigned long long)len);
      return;
    }
    gNet.dmaBus = static_cast<uint32_t>(bus);
  } else {
    IOLog(kStrDmaFail);
    return;
  }

  if (!hwInit()) return;

  struct ifnet_init_eparams ep;
  bzero(&ep, sizeof(ep));
  ep.ver = IFNET_INIT_CURRENT_VERSION;
  ep.len = sizeof(ep);
  ep.flags = IFNET_INIT_LEGACY | IFNET_INIT_NX_NOAUTO;
  ep.name = kStrIfName;
  ep.unit = 0;
  ep.family = IFNET_FAMILY_ETHERNET;
  ep.subfamily = IFNET_SUBFAMILY_ANY;
  ep.type = IFT_ETHER;
  ep.output = gmacIfOutput;
  ep.demux = ether_demux;
  ep.add_proto = ether_add_proto;
  ep.del_proto = ether_del_proto;
  ep.check_multi = ether_check_multi;
  ep.framer = ether_frameout;
  ep.ioctl = gmacIfIoctl;
  ep.event = gmacEventStub;
  ep.set_bpf_tap = gmacSetBpfTap;
  ep.broadcast_addr = kBcast;
  ep.broadcast_len = 6;

  ifnet_t ifp = nullptr;
  errno_t e = ifnet_allocate_extended(&ep, &ifp);
  if (e || !ifp) {
    IOLog(kStrIfAllocErr, e);
    return;
  }
  ifnet_set_mtu(ifp, 1500);
  ifnet_set_flags(ifp, IFF_BROADCAST | IFF_SIMPLEX | IFF_MULTICAST | IFF_UP, 0xffff);
  ifnet_set_baudrate(ifp, 1000000000ULL);
  ifnet_set_hdrlen(ifp, 14);
  ifnet_set_addrlen(ifp, 6);
  ifnet_set_eflags(ifp, IFEF_ENQUEUE_MULTI, IFEF_ENQUEUE_MULTI);
  e = ifnet_attach(ifp, nullptr);
  if (e) {
    IOLog(kStrIfAttErr, e);
    ifnet_release(ifp);
    return;
  }
  ifnet_set_lladdr(ifp, gNet.mac, 6);
  bpf_attach(ifp, DLT_EN10MB, 14, nullptr, nullptr);
  gNet.ifp = ifp;
  __atomic_store_n(&gNet.ready, 1u, __ATOMIC_RELEASE);
  IOLog(kStrAttached, gNet.mac[0], gNet.mac[1], gNet.mac[2], gNet.mac[3], gNet.mac[4], gNet.mac[5], gNet.dmaBus);

  pollPhyLink();

  uint32_t tick = 0;
  while (true) {
    if (__atomic_load_n(&gNet.loopbackMode, __ATOMIC_ACQUIRE)) {
      IOSleep(2);
      continue;
    }
    bool didWork = false;
    for (uint32_t budget = 0; budget < kRxCount; ++budget) {
      if (__atomic_load_n(&gNet.loopbackMode, __ATOMIC_ACQUIRE)) break;
      uint32_t idx = gNet.rxCur;
      EqosDesc *d = rxDesc(idx);
      dmaCleanInv(d, kDescStride);
      uint32_t rdes3 = d->d3;
      if (rdes3 & kRDES3_OWN) break;

      didWork = true;
      if ((rdes3 & kRDES3_CTXT) == 0 && (rdes3 & kRDES3_FD) && (rdes3 & kRDES3_LD) && (rdes3 & kRDES3_ES) == 0) {
        uint32_t flen = rdes3 & kRDES3_LEN_MASK;
        if (flen >= 18 && flen <= 1526) {
          flen -= 4;
          uint8_t *buf = rxBufVirt(idx);
          dmaCleanInv(buf, flen);
          deliverRxFrame(buf, flen);
        }
      }
      armRxDesc(idx);
      wr32(gNet.gmac, kDMA_CH0_RX_TAIL, rxDescBus(idx));
      gNet.rxCur = (idx + 1) % kRxCount;
    }

    uint32_t sts = rd32(gNet.gmac, kDMA_CH0_STATUS);
    if (sts & (1u << 7)) {
      wr32(gNet.gmac, kDMA_CH0_STATUS, sts & 0xffffu);
      wr32(gNet.gmac, kDMA_CH0_RX_TAIL, rxDescBus((gNet.rxCur + kRxCount - 1) % kRxCount));
    }

    if (!didWork) {
      const bool linkUp = gNet.linkUp;
      IOSleep(linkUp ? 2 : 50);
      tick += linkUp ? 1u : 25u;
      if (tick >= 250) {
        tick = 0;
        if (!__atomic_load_n(&gNet.loopbackMode, __ATOMIC_ACQUIRE)) pollPhyLink();
      }
    }
  }
}

} // namespace

extern "C" void firefly_gmac1_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  int major = cdevsw_add(-1, &gRkgmacCdevsw);
  if (major >= 0) {
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kStrDevName);
  }
}

extern "C" void firefly_gmac1_start(void) {
  if (gNetStarted) return;
  uint32_t en = 1;
  PE_parse_boot_argn(kStrBootArg, &en, sizeof(en));
  if (!en) return;
  gNetStarted = true;
  thread_t th = nullptr;
  if (kernel_thread_start(gmacPollThread, nullptr, &th) == KERN_SUCCESS && th) {
    thread_deallocate(th);
  }
}

extern "C" size_t firefly_gmac_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  int n = snprintf(
      buf, cap, kStrSysctlFmt,
      __atomic_load_n(&gNet.ready, __ATOMIC_RELAXED),
      gNet.macVersion, gNet.hwFeature1, gNet.phyAddr, gNet.phyId,
      gNet.linkUp ? 1u : 0u, gNet.speed ? gNet.speed : 1000u, gNet.fullDuplex ? 1u : 0u,
      gNet.dmaBus,
      static_cast<unsigned long long>(gNet.txPkts),
      static_cast<unsigned long long>(gNet.rxPkts),
      gNet.lastLoopFrames, gNet.lastLoopMbps, gNet.lastLoopMism);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

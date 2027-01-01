// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Wireless.cpp: Bare-Metal macOS Sequoia 15.8.3 XNU Driver for Onboard
//                     Realtek RTL8821CU (0bda:c820) 802.11ac Wi-Fi + Bluetooth 4.2
//                     Lockless OHCI1 (0xfc8c0000) HcBulkHeadED (0x28) USB Engine
#include "Rk3588Wireless.h"
#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOBufferMemoryDescriptor.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <kern/clock.h>
#include <kern/task.h>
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

extern "C" {
#ifndef DLT_EN10MB
#define DLT_EN10MB 1
#endif
errno_t bpf_attach(ifnet_t interface, u_int32_t data_link_type, u_int32_t header_length,
                   void *send_func, void *tap_func);
int dlil_post_complete_msg(ifnet_t ifp, struct kev_msg *event);
struct proc;
struct uio;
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

extern "C" int firefly_cdev_mmap_slot(uint32_t slot, int64_t off, int prot);
extern "C" void firefly_cdev_sync_slot(uint32_t slot);
extern "C" unsigned long firefly_wireless_format(char *buf, unsigned long cap);
extern "C" unsigned long firefly_ehci1_ext_format(char *buf, unsigned long cap);
extern "C" void firefly_hid_inject_report(const uint8_t *data, size_t len);
typedef int (*FireflyExtBlockIoFn)(void *ctx, uint64_t lba, uint32_t count, void *buf, bool isWrite);
extern "C" void *firefly_ext_block_attach(const char *productName, uint32_t blockBytes, uint64_t blockCount,
                                          bool removable, bool writable, FireflyExtBlockIoFn ioFn, void *ctx);
extern "C" void firefly_ext_block_detach(void *handle);

namespace {
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrDev[]   = "rkwireless";
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrBoot[]  = "firefly-no-wireless";
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrThrd[]  = "rk3588-wl-init";
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrReg[]   = "rk3588-wireless: /dev/rkwireless registered (major=%d, lazy OHCI1 dynamic low4g WC armed)\n";
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrFail[]  = "rk3588-wireless: failed to map OHCI1 @ 0xfc8c0000 or allocate dynamic low4g DMA\n";
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrProbe[] = "rk3588-wireless: RTL8821CU %04x:%04x @ OHCI1 addr=%u ifaces=%u bt_ep=[0x%02x,0x%02x,0x%02x] wl_ep=[in:0x%02x,out:%u:0x%02x/0x%02x]\n";
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrIfEn[]  = "en";
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrIfFmt[] = "en%u";
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrEthAtt[] = "rk3588-wireless: attached native L2 %s (mac=%02x:%02x:%02x:%02x:%02x:%02x mtu=%u)\n";
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrEthErr[] = "rk3588-wireless: ifnet attach failed (%d)\n";
const uint8_t __attribute__((section("__DATA_CONST,__const"))) kWlBcast[6] = { 0xff, 0xff, 0xff, 0xff, 0xff, 0xff };
const char __attribute__((section("__DATA_CONST,__const"))) kWlStrFmt[]   = "ready=%u usb=%04x:%04x@%u ifaces=%u ctrl=%u pipe=%u err=%u bt=[ready:%u,rom:%u,fw:0x%04x_%04x,bd:%02x:%02x:%02x:%02x:%02x:%02x,ble_adv:%u,rssi:%d] wifi=[ready:%u,chip:0x%x,mcufw:0x%04x,fw:v%u.%u,mac:%02x:%02x:%02x:%02x:%02x:%02x,xtal:0x%02x,therm:0x%02x]";

constexpr uint64_t kEhci1Phys       = 0xfc880000ULL;
constexpr uint64_t kOhci1Phys       = 0xfc8c0000ULL;
constexpr uint32_t kOhciMmioSize    = 0x00001000u;
constexpr uint32_t kDmaPhysSize     = 0x00040000u; // 256 KiB WC carveout on kernel_map (0 B in g_io_map)

extern "C" uint8_t *firefly_alloc_low4g_dma(uint32_t bytes, uint64_t prefMask, uint32_t *outPhys);
uint32_t gDmaPhysBase = 0u;

// DMA offsets inside 0x30d00000..0x30d3ffff
constexpr uint32_t kOffEd           = 0x00000u;
constexpr uint32_t kOffTd0          = 0x00100u;
constexpr uint32_t kOffTd1          = 0x00140u;
constexpr uint32_t kOffTd2          = 0x00180u;
constexpr uint32_t kOffTdDummy      = 0x001c0u;
constexpr uint32_t kOffSetupBuf     = 0x00200u;
constexpr uint32_t kOffEhciQhHead   = 0x01000u;
constexpr uint32_t kOffEhciQhBulk0  = 0x01040u; // Persistent HS Bulk IN  ep=0x84
constexpr uint32_t kOffEhciQhBulk1  = 0x01080u; // Persistent HS Bulk OUT ep=0x05
constexpr uint32_t kOffEhciQhBulk2  = 0x010c0u; // Persistent HS Bulk OUT ep=0x08
constexpr uint32_t kOffEhciQhWork   = 0x01100u; // Transient QH for EP0 / misc EPs
constexpr uint32_t kOffEhciQtd0     = 0x01180u;
constexpr uint32_t kOffEhciQtd1     = 0x011c0u;
constexpr uint32_t kOffEhciQtd2     = 0x01200u;
constexpr uint32_t kOffEhciRxQtd0   = 0x01300u; // 8 x 64B chained hardware Bulk IN qTDs (ep=0x84)
constexpr uint32_t kEhciRxSlots     = 8u;
constexpr uint32_t kOffDataBuf      = 0x04000u; // 16 KiB-aligned TX/CTRL buffer
constexpr uint32_t kOffEhciRxBuf0   = 0x10000u; // 8 x 16 KiB = 128 KiB continuous hardware RX ring!
constexpr uint32_t kOffEhciPeriodic = 0x30000u; // 4 KiB 1024-entry EHCI Periodic Frame List (align 4096)
constexpr uint32_t kOffEhciItd      = 0x31000u; // 64 B synchronous HS Isochronous Transfer Descriptor (align 32)
constexpr uint32_t kOffEhciScoBuf   = 0x32000u; // 4 KiB single-page SCO TX/RX bounce buffer
constexpr uint32_t kOffEhciExtBuf   = 0x33000u; // 32 KiB buffer for EHCI1 Hub p2..p4 / nested hub BOT & HID
constexpr uint32_t kOffEhciExtCbw   = 0x3b000u; // 64 B BOT CBW
constexpr uint32_t kOffEhciExtCsw   = 0x3b040u; // 64 B BOT CSW
constexpr uint32_t kOffEhciExtHid   = 0x3b080u; // 64 B HID Interrupt IN bounce
constexpr uint32_t kOffEhciExtIntQh = 0x3b100u; // 64 B Periodic Split/HS Interrupt QH
constexpr uint32_t kOffEhciExtIntTd = 0x3b180u; // 32 B Periodic Interrupt qTD

// OHCI 1.0a registers (FireflyHid uses ONLY 0x20/0x24 + CLF bit 1; Rk3588Wireless uses ONLY 0x28/0x2c + BLF bit 2)
constexpr uint32_t kHcRevision        = 0x00u;
constexpr uint32_t kHcControl         = 0x04u;
constexpr uint32_t kHcCommandStatus   = 0x08u;
constexpr uint32_t kHcInterruptStatus = 0x0cu;
constexpr uint32_t kHcControlHeadED   = 0x20u;
constexpr uint32_t kHcControlCurrED   = 0x24u;
constexpr uint32_t kHcBulkHeadED      = 0x28u;
constexpr uint32_t kHcBulkCurrED      = 0x2cu;

constexpr uint8_t  kDefaultDevAddr  = 4u;
constexpr uint8_t  kDefaultEp0Mps   = 64u;

struct alignas(16) OhciEd {
  uint32_t info;
  uint32_t tailP;
  uint32_t headP;
  uint32_t nextED;
};

struct alignas(16) OhciTd {
  uint32_t info;
  uint32_t cbp;
  uint32_t nextTD;
  uint32_t be;
};

struct alignas(64) EhciQh {
  uint32_t horizLink;
  uint32_t epChar;
  uint32_t epCap;
  uint32_t currQtd;
  uint32_t nextQtd;
  uint32_t altNextQtd;
  uint32_t token;
  uint32_t buf[5];
};

struct alignas(32) EhciQtd {
  uint32_t nextQtd;
  uint32_t altNextQtd;
  uint32_t token;
  uint32_t buf[5];
};

// EHCI 1.0 §3.3 High-Speed Isochronous Transfer Descriptor (64 B, 32 B aligned)
struct alignas(32) EhciItd {
  uint32_t nextLink;
  uint32_t tx[8];
  uint32_t bufPage[7];
};

uint32_t           gScoAlt          = 0u;
bool               gScoPeriodicInit = false;
constexpr uint16_t kScoAltMps[6]    = { 0u, 9u, 17u, 25u, 33u, 49u };

IOLock            *gMutex      = nullptr;
IOLock            *gRxMutex    = nullptr;
volatile uint32_t *gOhci1      = nullptr;
volatile uint32_t *gEhci1      = nullptr;
uint32_t           gEhciOp     = 0x10u;
uint8_t           *gDmaVirt    = nullptr;
int                gDevMajor   = -1;
bool               gMapped     = false;
bool               gEnumerated = false;
bool               gHighSpeed  = false;
bool               gEhciFastQhs = false;
volatile bool      gRxStreamActive = false;
uint32_t           gRxHead     = 0u;
uint32_t           gRxTail     = 0u;
constexpr uint8_t  kFastBulkEps[3] = { 0x84u, 0x05u, 0x08u };

uint8_t            gToggleIn[16]  = {};
uint8_t            gToggleOut[16] = {};
FireflyWlInfo      gInfo          = {};

// Native macOS L2 Ethernet ifnet (en1) bridged to userspace 802.11/CCMP STA engine
constexpr uint32_t kEthTxSlots = 256u;
struct EthTxSlot {
  uint16_t len;
  uint8_t  data[FIREFLY_WL_ETH_MAX_FRAME];
};

IOLock            *gEthLock      = nullptr;
ifnet_t            gEthIfp       = nullptr;
uint16_t           gEthUnit      = 1u;
uint8_t            gEthMac[6]    = {};
volatile uint32_t  gEthLinkUp    = 0u;
volatile uint32_t  gEthSpeedMbps = 0u;
bpf_packet_func    gEthBpfTap    = nullptr;
bpf_tap_mode       gEthBpfMode   = 0;
EthTxSlot         *gEthTxRing    = nullptr;
uint32_t           gEthTxHead    = 0u;
uint32_t           gEthTxTail    = 0u;
int                gEthTxChan    = 0;

void wlPostLinkEvent(ifnet_t ifp, bool up) {
  struct kev_msg ev;
  struct net_event_data nd;
  bzero(&ev, sizeof(ev));
  bzero(&nd, sizeof(nd));
  nd.if_family = ifnet_family(ifp);
  nd.if_unit   = ifnet_unit(ifp);
  snprintf(nd.if_name, sizeof(nd.if_name), "%s", ifnet_name(ifp));
  ev.vendor_code       = KEV_VENDOR_APPLE;
  ev.kev_class         = KEV_NETWORK_CLASS;
  ev.kev_subclass      = KEV_DL_SUBCLASS;
  ev.event_code        = up ? KEV_DL_LINK_ON : KEV_DL_LINK_OFF;
  ev.dv[0].data_ptr    = &nd;
  ev.dv[0].data_length = sizeof(nd);
  (void)dlil_post_complete_msg(ifp, &ev);
}

errno_t wlIfOutput(ifnet_t ifp, mbuf_t m) {
  if (!m) return 0;
  const size_t len = mbuf_pkthdr_len(m);
  if (len >= 14u && len <= FIREFLY_WL_ETH_MAX_FRAME && gEthLock && gEthTxRing &&
      __atomic_load_n(&gEthLinkUp, __ATOMIC_ACQUIRE)) {
    if (gEthBpfTap && (gEthBpfMode & BPF_MODE_OUTPUT)) {
      gEthBpfTap(ifp, m);
    }
    IOLockLock(gEthLock);
    const uint32_t next = (gEthTxHead + 1u) & (kEthTxSlots - 1u);
    if (next != gEthTxTail) {
      EthTxSlot *sl = &gEthTxRing[gEthTxHead];
      sl->len = static_cast<uint16_t>(len);
      mbuf_copydata(m, 0, len, sl->data);
      gEthTxHead = next;
      ifnet_stat_increment_out(ifp, 1, static_cast<uint32_t>(len), 0);
      IOLockUnlock(gEthLock);
      IOLockWakeup(gEthLock, &gEthTxChan, true);
    } else {
      ifnet_stat_increment_out(ifp, 0, 0, 1);
      IOLockUnlock(gEthLock);
    }
  }
  mbuf_freem(m);
  return 0;
}

errno_t wlIfIoctl(ifnet_t ifp, unsigned long cmd, void *data) {
  if (cmd == SIOCGIFMEDIA) {
    auto *mr = static_cast<struct ifmediareq *>(data);
    const bool up = (__atomic_load_n(&gEthLinkUp, __ATOMIC_ACQUIRE) != 0u);
    const uint32_t spd = __atomic_load_n(&gEthSpeedMbps, __ATOMIC_RELAXED);
    uint32_t active = IFM_ETHER | IFM_FDX | ((spd >= 200u) ? IFM_1000_T : IFM_100_TX);
    mr->ifm_current = IFM_ETHER | IFM_AUTO;
    mr->ifm_mask    = 0;
    mr->ifm_status  = IFM_AVALID | (up ? IFM_ACTIVE : 0);
    mr->ifm_active  = up ? active : (IFM_ETHER | IFM_NONE);
    mr->ifm_count   = 1;
    return 0;
  }
  if (cmd == SIOCSIFFLAGS || cmd == SIOCSIFMTU || cmd == SIOCADDMULTI ||
      cmd == SIOCDELMULTI || cmd == SIOCSIFADDR || cmd == SIOCSIFMEDIA) {
    return 0;
  }
  return ether_ioctl(ifp, static_cast<uint32_t>(cmd), data);
}

errno_t wlSetBpfTap(ifnet_t, bpf_tap_mode mode, bpf_packet_func cb) {
  gEthBpfTap  = mode ? cb : nullptr;
  gEthBpfMode = mode;
  return 0;
}

void wlIfEventStub(ifnet_t, const struct kev_msg *) {}

void wlDeliverRxFrame(const uint8_t *frame, uint32_t len) {
  if (!gEthIfp || len < 14u || len > FIREFLY_WL_ETH_MAX_FRAME) return;
  constexpr size_t kAlign = 2u;
  mbuf_t m = nullptr;
  if (mbuf_allocpacket(MBUF_DONTWAIT, len + kAlign, nullptr, &m) || !m) return;
  uint32_t done = 0u;
  bool first = true;
  for (mbuf_t n = m; n && done < len; n = mbuf_next(n)) {
    size_t room = mbuf_maxlen(n) - mbuf_leadingspace(n);
    if (first) {
      if (room < kAlign + 14u) break;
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
    mbuf_freem(m);
    return;
  }
  mbuf_pkthdr_setlen(m, len);
  mbuf_pkthdr_setrcvif(m, gEthIfp);
  if (gEthBpfTap && (gEthBpfMode & BPF_MODE_INPUT)) {
    gEthBpfTap(gEthIfp, m);
  }
  mbuf_pkthdr_setheader(m, mbuf_data(m));
  mbuf_adj(m, 14);
  if (ifnet_input(gEthIfp, m, nullptr) == 0) {
    ifnet_stat_increment_in(gEthIfp, 1, len, 0);
  }
}

int wlEthAttach(FireflyWlEthAttachReq *req) {
  if (!req) return 22;
  if (!gEthLock) gEthLock = IOLockAlloc();
  if (!gEthLock) return 12;
  IOLockLock(gEthLock);
  if (!gEthTxRing) {
    gEthTxRing = static_cast<EthTxSlot *>(IOMalloc(sizeof(EthTxSlot) * kEthTxSlots));
    if (!gEthTxRing) {
      IOLockUnlock(gEthLock);
      return 12;
    }
    gEthTxHead = 0u;
    gEthTxTail = 0u;
  }
  memcpy(gEthMac, req->mac, 6);
  if (gEthIfp) {
    (void)ifnet_set_lladdr(gEthIfp, gEthMac, 6);
    req->unit = gEthUnit;
    snprintf(req->ifname, sizeof(req->ifname), kWlStrIfFmt, gEthUnit);
    IOLockUnlock(gEthLock);
    return 0;
  }
  const uint16_t unit = req->unit ? req->unit : 1u;
  const uint32_t mtu  = (req->mtu >= 576u && req->mtu <= 1500u) ? req->mtu : 1500u;
  IOLockUnlock(gEthLock);

  struct ifnet_init_eparams ep;
  bzero(&ep, sizeof(ep));
  ep.ver            = IFNET_INIT_CURRENT_VERSION;
  ep.len            = sizeof(ep);
  ep.flags          = IFNET_INIT_LEGACY | IFNET_INIT_NX_NOAUTO;
  ep.name           = kWlStrIfEn;
  ep.unit           = unit;
  ep.family         = IFNET_FAMILY_ETHERNET;
  ep.subfamily      = IFNET_SUBFAMILY_ANY;
  ep.type           = IFT_ETHER;
  ep.output         = wlIfOutput;
  ep.demux          = ether_demux;
  ep.add_proto      = ether_add_proto;
  ep.del_proto      = ether_del_proto;
  ep.check_multi    = ether_check_multi;
  ep.framer         = ether_frameout;
  ep.ioctl          = wlIfIoctl;
  ep.event          = wlIfEventStub;
  ep.set_bpf_tap    = wlSetBpfTap;
  ep.broadcast_addr = kWlBcast;
  ep.broadcast_len  = 6;

  ifnet_t ifp = nullptr;
  errno_t e = ifnet_allocate_extended(&ep, &ifp);
  if (e || !ifp) {
    printf(kWlStrEthErr, e);
    return e ? e : 12;
  }
  ifnet_set_mtu(ifp, mtu);
  ifnet_set_flags(ifp, IFF_BROADCAST | IFF_SIMPLEX | IFF_MULTICAST | IFF_UP, 0xffff);
  ifnet_set_baudrate(ifp, 150000000ULL);
  ifnet_set_hdrlen(ifp, 14);
  ifnet_set_addrlen(ifp, 6);
  ifnet_set_eflags(ifp, IFEF_ENQUEUE_MULTI, IFEF_ENQUEUE_MULTI);
  e = ifnet_attach(ifp, nullptr);
  if (e) {
    printf(kWlStrEthErr, e);
    ifnet_release(ifp);
    return e;
  }
  ifnet_set_lladdr(ifp, gEthMac, 6);
  bpf_attach(ifp, DLT_EN10MB, 14, nullptr, nullptr);

  IOLockLock(gEthLock);
  gEthIfp  = ifp;
  gEthUnit = static_cast<uint16_t>(ifnet_unit(ifp));
  IOLockUnlock(gEthLock);

  req->unit = gEthUnit;
  snprintf(req->ifname, sizeof(req->ifname), kWlStrIfFmt, gEthUnit);
  printf(kWlStrEthAtt, req->ifname, gEthMac[0], gEthMac[1], gEthMac[2],
         gEthMac[3], gEthMac[4], gEthMac[5], mtu);
  return 0;
}

int wlEthSetLink(const FireflyWlEthLinkReq *req) {
  if (!req || !gEthIfp) return 6;
  const bool up = (req->up != 0u);
  const uint32_t spd = req->speed_mbps ? req->speed_mbps : 150u;
  __atomic_store_n(&gEthSpeedMbps, up ? spd : 0u, __ATOMIC_RELEASE);
  __atomic_store_n(&gEthLinkUp, up ? 1u : 0u, __ATOMIC_RELEASE);
  if (gEthLock) {
    IOLockLock(gEthLock);
    if (!up) {
      gEthTxHead = 0u;
      gEthTxTail = 0u;
    }
    IOLockUnlock(gEthLock);
    IOLockWakeup(gEthLock, &gEthTxChan, false);
  }
  if (up) {
    ifnet_set_baudrate(gEthIfp, static_cast<uint64_t>(spd) * 1000000ULL);
    ifnet_set_flags(gEthIfp, IFF_UP | IFF_RUNNING, IFF_UP | IFF_RUNNING);
  } else {
    ifnet_set_flags(gEthIfp, 0, IFF_RUNNING);
  }
  ifnet_touch_lastchange(gEthIfp);
  wlPostLinkEvent(gEthIfp, up);
  return 0;
}

int wlEthTxDeq(FireflyWlEthBatchReq *req) {
  if (!req || !req->user_buf || req->buf_len < 16u || !gEthLock || !gEthTxRing) return 22;
  uint32_t maxF = req->max_frames ? req->max_frames : 32u;
  if (maxF > FIREFLY_WL_ETH_BATCH_MAX) maxF = FIREFLY_WL_ETH_BATCH_MAX;
  uint32_t tmo = req->timeout_ms;
  if (tmo > 500u) tmo = 500u;

  IOLockLock(gEthLock);
  if (gEthTxTail == gEthTxHead && tmo > 0u) {
    uint64_t deadline = 0;
    clock_interval_to_deadline(tmo, kMillisecondScale, &deadline);
    (void)IOLockSleepDeadline(gEthLock, &gEthTxChan, deadline, THREAD_ABORTSAFE);
  }
  uint32_t outF = 0u, outB = 0u;
  uint8_t kframe[2u + FIREFLY_WL_ETH_MAX_FRAME];
  while (outF < maxF && gEthTxTail != gEthTxHead) {
    const EthTxSlot *sl = &gEthTxRing[gEthTxTail];
    const uint16_t flen = sl->len;
    if (flen < 14u || flen > FIREFLY_WL_ETH_MAX_FRAME) {
      gEthTxTail = (gEthTxTail + 1u) & (kEthTxSlots - 1u);
      continue;
    }
    const uint32_t recLen = 2u + static_cast<uint32_t>(flen);
    if (outB + recLen > req->buf_len) break;
    kframe[0] = static_cast<uint8_t>(flen & 0xffu);
    kframe[1] = static_cast<uint8_t>((flen >> 8) & 0xffu);
    memcpy(kframe + 2, sl->data, flen);
    gEthTxTail = (gEthTxTail + 1u) & (kEthTxSlots - 1u);
    IOLockUnlock(gEthLock);
    int cr = copyout(kframe, req->user_buf + outB, recLen);
    if (cr != 0) {
      req->out_frames = outF;
      req->out_bytes  = outB;
      return cr;
    }
    outB += recLen;
    outF++;
    IOLockLock(gEthLock);
  }
  IOLockUnlock(gEthLock);
  req->out_frames = outF;
  req->out_bytes  = outB;
  return 0;
}

int wlEthRxEnq(FireflyWlEthBatchReq *req) {
  if (!req || !req->user_buf || !gEthIfp) return 6;
  uint32_t maxF = req->max_frames;
  if (maxF > FIREFLY_WL_ETH_BATCH_MAX) maxF = FIREFLY_WL_ETH_BATCH_MAX;
  if (req->buf_len > FIREFLY_WL_ETH_BATCH_BUF) return 22;
  uint32_t off = 0u, doneF = 0u;
  uint8_t kframe[FIREFLY_WL_ETH_MAX_FRAME];
  while (doneF < maxF && off + 2u <= req->buf_len) {
    uint16_t flen = 0u;
    int cr = copyin(req->user_buf + off, &flen, 2u);
    if (cr != 0) return cr;
    off += 2u;
    if (flen < 14u || flen > FIREFLY_WL_ETH_MAX_FRAME || off + flen > req->buf_len) break;
    cr = copyin(req->user_buf + off, kframe, flen);
    if (cr != 0) return cr;
    off += flen;
    wlDeliverRxFrame(kframe, flen);
    doneF++;
  }
  req->out_frames = doneF;
  req->out_bytes  = off;
  return 0;
}

inline uint32_t rd32(volatile uint32_t *base, uint32_t off) {
  uint32_t v = base[off / 4u];
  __asm__ volatile("dsb ld" ::: "memory");
  return v;
}

inline void wr32(volatile uint32_t *base, uint32_t off, uint32_t val) {
  __asm__ volatile("dsb st" ::: "memory");
  base[off / 4u] = val;
  __asm__ volatile("dsb sy" ::: "memory");
}

__attribute__((noinline)) void dmaCleanInv(void *virt, size_t bytes) {
  uint64_t ctr = 0;
  __asm__ volatile("mrs %0, ctr_el0" : "=r"(ctr));
  const uintptr_t line = static_cast<uintptr_t>(4u) << ((ctr >> 16) & 15u);
  const uintptr_t end = reinterpret_cast<uintptr_t>(virt) + bytes;
  __asm__ volatile("dsb sy" ::: "memory");
  for (uintptr_t a = reinterpret_cast<uintptr_t>(virt) & ~(line - 1u); a < end; a += line) {
    __asm__ volatile("dc civac, %0" ::"r"(a) : "memory");
  }
  __asm__ volatile("dsb sy" ::: "memory");
}

vm_offset_t mapPhysKernelVa(uint64_t phys, uint32_t size, IOOptionBits cacheMode) {
  IOMemoryDescriptor *md = IOMemoryDescriptor::withPhysicalAddress(
      static_cast<IOPhysicalAddress>(phys), size, kIODirectionInOut);
  if (!md) return 0;
  IOMemoryMap *mm = md->createMappingInTask(kernel_task, 0, kIOMapAnywhere | cacheMode);
  if (!mm) {
    md->release();
    return 0;
  }
  // Retain mapping intentionally for driver lifetime (0 B in g_io_map)
  return static_cast<vm_offset_t>(mm->getVirtualAddress());
}

void resetAllTogglesLocked() {
  for (int i = 0; i < 16; ++i) {
    gToggleIn[i] = 0;
    gToggleOut[i] = 0;
  }
}

bool ensureMappedLocked() {
  if (gMapped) return true;
  vm_offset_t ohciVa = mapPhysKernelVa(kOhci1Phys, kOhciMmioSize, kIOMapInhibitCache);
  vm_offset_t ehciVa = mapPhysKernelVa(kEhci1Phys, kOhciMmioSize, kIOMapInhibitCache);
  vm_offset_t dmaVa  = reinterpret_cast<vm_offset_t>(firefly_alloc_low4g_dma(kDmaPhysSize, 0x000000fffffff000ULL, &gDmaPhysBase));
  if (!ohciVa || !dmaVa) {
    printf(kWlStrFail);
    return false;
  }
  gOhci1   = reinterpret_cast<volatile uint32_t *>(ohciVa);
  gEhci1   = reinterpret_cast<volatile uint32_t *>(ehciVa);
  if (gEhci1) {
    uint32_t cl = rd32(gEhci1, 0x00u) & 0xffu;
    if (cl >= 0x10u && cl <= 0x40u) gEhciOp = cl;
  }
  gDmaVirt = reinterpret_cast<uint8_t *>(dmaVa);
  for (uint32_t o = 0; o < 0x8000u; o += 8u) {
    *reinterpret_cast<uint64_t *>(gDmaVirt + o) = 0ULL;
  }
  dmaCleanInv(gDmaVirt, 0x8000u);

  gInfo.magic         = FIREFLY_WL_MAGIC;
  gInfo.dma_phys_base = gDmaPhysBase;
  gInfo.dma_phys_size = kDmaPhysSize;
  gInfo.usb_addr      = kDefaultDevAddr;
  gInfo.ep0_mps       = kDefaultEp0Mps;
  gInfo.bt_best_rssi_dbm = -127;
  gMapped = true;
  return true;
}

// ---- USB 2.0 High-Speed 480 Mbps EHCI1 (0xfc880000) Async QH/qTD Engine ----
__attribute__((noinline)) void ehciFillQtdBufs(EhciQtd *q, uint32_t phys, uint32_t len) {
  q->buf[0] = phys;
  uint32_t pg = (phys & ~0xfffu) + 0x1000u;
  for (int i = 1; i < 5; ++i) {
    q->buf[i] = (len > 0u) ? pg : 0u;
    pg += 0x1000u;
  }
}

__attribute__((noinline)) void ehciRingIaadLocked() {
  wr32(gEhci1, gEhciOp + 0x04u, (1u << 5));
  wr32(gEhci1, gEhciOp + 0x00u, rd32(gEhci1, gEhciOp + 0x00u) | (1u << 6));
  for (int w = 0; w < 150; ++w) {
    if ((rd32(gEhci1, gEhciOp + 0x04u) & (1u << 5)) != 0u) break;
    IODelay(10);
  }
  wr32(gEhci1, gEhciOp + 0x04u, (1u << 5));
}

__attribute__((noinline)) void ehciRunQhLocked(EhciQh *qh, EhciQtd *qtdLast, uint32_t timeoutMs) {
  if (timeoutMs == 0u) timeoutMs = 1u;
  if (timeoutMs > 5000u) timeoutMs = 5000u;
  auto *qhHead = reinterpret_cast<EhciQh *>(gDmaVirt + kOffEhciQhHead);
  const uint32_t savedLink = qhHead->horizLink;
  qh->horizLink = savedLink;
  dmaCleanInv(gDmaVirt + kOffEhciQhWork, 0x140u);
  qhHead->horizLink = (gDmaPhysBase + kOffEhciQhWork) | 2u;
  dmaCleanInv(qhHead, sizeof(EhciQh));

  bool stop = false;
  const uint32_t fastTicks = (timeoutMs < 2u ? timeoutMs : 2u) * 50u;
  for (uint32_t t = 0; t < fastTicks; ++t) {
    IODelay(20);
    dmaCleanInv(qh, sizeof(EhciQh));
    dmaCleanInv(qtdLast, sizeof(EhciQtd));
    if ((qtdLast->token & 0x80u) == 0u || (qh->token & 0x40u) != 0u) { stop = true; break; }
  }
  if (!stop && timeoutMs > 2u) {
    for (uint32_t m = 2u; m < timeoutMs; ++m) {
      IOSleep(1);
      dmaCleanInv(qh, sizeof(EhciQh));
      dmaCleanInv(qtdLast, sizeof(EhciQtd));
      if ((qtdLast->token & 0x80u) == 0u || (qh->token & 0x40u) != 0u) break;
    }
  }

  // Unlink transient working QH & ring Interrupt-on-Async-Advance Doorbell
  qhHead->horizLink = savedLink;
  dmaCleanInv(qhHead, sizeof(EhciQh));
  ehciRingIaadLocked();
  dmaCleanInv(qh, sizeof(EhciQh));
  dmaCleanInv(qtdLast, sizeof(EhciQtd));
}

__attribute__((noinline)) int ehciCtrlExLocked(uint8_t addr, uint8_t mps, uint8_t speed,
                          uint8_t hubAddr, uint8_t hubPort,
                          const uint8_t setup[8], uint8_t *data, uint16_t len, uint32_t timeoutMs,
                          uint16_t *actualOut, uint32_t *ccOut) {
  const bool dirIn = (setup[0] & 0x80u) != 0u;
  auto *qh = reinterpret_cast<EhciQh *>(gDmaVirt + kOffEhciQhWork);
  auto *q0 = reinterpret_cast<EhciQtd *>(gDmaVirt + kOffEhciQtd0);
  auto *q1 = reinterpret_cast<EhciQtd *>(gDmaVirt + kOffEhciQtd1);
  auto *q2 = reinterpret_cast<EhciQtd *>(gDmaVirt + kOffEhciQtd2);

  for (int i = 0; i < 8; ++i) gDmaVirt[kOffSetupBuf + i] = setup[i];
  dmaCleanInv(gDmaVirt + kOffSetupBuf, 64u);
  if (len > 0u) {
    for (uint16_t i = 0; i < len; ++i) gDmaVirt[kOffDataBuf + i] = (!dirIn && data) ? data[i] : 0u;
    dmaCleanInv(gDmaVirt + kOffDataBuf, len);
  }

  q0->nextQtd    = (len > 0u) ? (gDmaPhysBase + kOffEhciQtd1) : (gDmaPhysBase + kOffEhciQtd2);
  q0->altNextQtd = 1u;
  q0->token      = (8u << 16) | (3u << 10) | (2u << 8) | 0x80u; // DT=0, SETUP, Active
  ehciFillQtdBufs(q0, gDmaPhysBase + kOffSetupBuf, 8u);

  if (len > 0u) {
    q1->nextQtd    = gDmaPhysBase + kOffEhciQtd2;
    q1->altNextQtd = gDmaPhysBase + kOffEhciQtd2; // Short IN advances cleanly to Status stage
    q1->token      = (1u << 31) | (static_cast<uint32_t>(len) << 16) | (3u << 10) |
                     (dirIn ? (1u << 8) : 0u) | 0x80u;
    ehciFillQtdBufs(q1, gDmaPhysBase + kOffDataBuf, len);
  }

  q2->nextQtd    = 1u;
  q2->altNextQtd = 1u;
  q2->token      = (1u << 31) | (3u << 10) | ((len > 0u && dirIn) ? 0u : (1u << 8)) | 0x80u;
  ehciFillQtdBufs(q2, 0u, 0u);

  const uint32_t cFlag = (speed != 2u) ? (1u << 27) : 0u; // EHCI 1.0 §3.6 Control Endpoint Flag for FS/LS split
  qh->horizLink  = (gDmaPhysBase + kOffEhciQhHead) | 2u;
  qh->epChar     = cFlag | (static_cast<uint32_t>(mps) << 16) | (1u << 14) |
                   (static_cast<uint32_t>(speed & 3u) << 12) | (addr & 0x7fu);
  qh->epCap      = (1u << 30) | ((speed != 2u) ? ((static_cast<uint32_t>(hubPort) << 23) | (static_cast<uint32_t>(hubAddr) << 16)) : 0u);
  qh->currQtd    = 0u;
  qh->nextQtd    = gDmaPhysBase + kOffEhciQtd0;
  qh->altNextQtd = 1u;
  qh->token      = 0u;

  ehciRunQhLocked(qh, q2, timeoutMs);
  dmaCleanInv(q1, sizeof(EhciQtd));

  const bool ok = ((q2->token & 0xfcu) == 0u);
  if (ccOut) *ccOut = ok ? 0u : (q2->token & 0xffu);
  uint16_t actual = 0u;
  if (ok) {
    if (len > 0u) {
      uint32_t rem = (q1->token >> 16) & 0x7fffu;
      actual = (rem <= len) ? static_cast<uint16_t>(len - rem) : 0u;
      if (dirIn && data && actual > 0u) {
        dmaCleanInv(gDmaVirt + kOffDataBuf, actual);
        for (uint16_t i = 0; i < actual; ++i) data[i] = gDmaVirt[kOffDataBuf + i];
      }
    }
    if (addr == kDefaultDevAddr) {
      if (setup[0] == 0x00u && setup[1] == 0x09u) {
        resetAllTogglesLocked();
        gInfo.cfg_value = setup[2];
      } else if (setup[0] == 0x02u && setup[1] == 0x01u && setup[2] == 0x00u) {
        const uint8_t ep = setup[4];
        if ((ep & 0x80u) != 0u) gToggleIn[ep & 0x0fu] = 0u;
        else                    gToggleOut[ep & 0x0fu] = 0u;
      }
      __atomic_fetch_add(&gInfo.ctrl_xfers, 1u, __ATOMIC_RELAXED);
    }
  } else if (addr == kDefaultDevAddr) {
    __atomic_fetch_add(&gInfo.xfer_errors, 1u, __ATOMIC_RELAXED);
  }
  if (actualOut) *actualOut = actual;
  return ok ? 0 : 5;
}

__attribute__((noinline)) int ehciControlXferLocked(uint8_t addr, uint8_t mps, const uint8_t setup[8],
                          uint8_t *data, uint16_t len, uint32_t timeoutMs,
                          uint16_t *actualOut, uint32_t *ccOut) {
  return ehciCtrlExLocked(addr, mps, 2u, 0u, 0u, setup, data, len, timeoutMs, actualOut, ccOut);
}

__attribute__((noinline)) int ehciPipeXferLocked(uint8_t addr, uint8_t epAddr, uint16_t mps,
                       uint8_t *kbuf, uint64_t ubuf, uint32_t len, uint32_t timeoutMs,
                       uint32_t *actualOut, uint32_t *ccOut) {
  if (len > FIREFLY_WL_MAX_PIPE16_BYTES) return 22;
  const uint8_t epNum = epAddr & 0x0fu;
  const bool dirIn = (epAddr & 0x80u) != 0u;
  if (mps == 0u || (mps == 64u && epAddr != gInfo.bt_evt_ep)) mps = 512u;
  if (timeoutMs == 0u) timeoutMs = 200u;

  if (len > 0u) {
    if (!dirIn) {
      if (ubuf) {
        if (copyin(ubuf, gDmaVirt + kOffDataBuf, len) != 0) return 14;
      } else if (kbuf) {
        for (uint32_t i = 0; i < len; ++i) gDmaVirt[kOffDataBuf + i] = kbuf[i];
      }
      dmaCleanInv(gDmaVirt + kOffDataBuf, len);
    } else {
      dmaCleanInv(gDmaVirt + kOffDataBuf, len);
    }
  }

  auto *q0 = reinterpret_cast<EhciQtd *>(gDmaVirt + kOffEhciQtd0);
  uint8_t &tog = dirIn ? gToggleIn[epNum] : gToggleOut[epNum];

  q0->nextQtd    = 1u;
  q0->altNextQtd = 1u;
  q0->token      = (tog ? (1u << 31) : 0u) | (len << 16) | (3u << 10) |
                   (dirIn ? (1u << 8) : 0u) | 0x80u;
  ehciFillQtdBufs(q0, (len > 0u) ? (gDmaPhysBase + kOffDataBuf) : 0u, len);

  // Zero-IAAD Persistent-QH Fastpath for HS Bulk EPs (0x84, 0x05, 0x08) on addr=4
  int fastSlot = -1;
  if (gEhciFastQhs && addr == kDefaultDevAddr && mps == 512u) {
    for (int i = 0; i < 3; ++i) {
      if (kFastBulkEps[i] == epAddr) { fastSlot = i; break; }
    }
  }

  EhciQh *qh = nullptr;
  bool unlinked = false;
  if (fastSlot >= 0) {
    const uint32_t qhOff = kOffEhciQhBulk0 + static_cast<uint32_t>(fastSlot) * 0x40u;
    const uint32_t prevOff = (fastSlot == 0) ? kOffEhciQhHead : (qhOff - 0x40u);
    qh = reinterpret_cast<EhciQh *>(gDmaVirt + qhOff);
    auto *prevQh = reinterpret_cast<EhciQh *>(gDmaVirt + prevOff);

    dmaCleanInv(q0, sizeof(EhciQtd));
    qh->nextQtd = gDmaPhysBase + kOffEhciQtd0;
    dmaCleanInv(qh, sizeof(EhciQh));

    bool done = false;
    const uint32_t fastTicks = (timeoutMs < 2u ? timeoutMs : 2u) * 200u;
    for (uint32_t t = 0; t < fastTicks; ++t) {
      IODelay(5);
      dmaCleanInv(q0, sizeof(EhciQtd));
      if ((q0->token & 0x80u) == 0u) { done = true; break; }
    }
    if (!done && timeoutMs > 2u) {
      for (uint32_t m = 2u; m < timeoutMs; ++m) {
        IOSleep(1);
        dmaCleanInv(q0, sizeof(EhciQtd));
        if ((q0->token & 0x80u) == 0u) { done = true; break; }
      }
    }

    if (done && (q0->token & 0xfcu) == 0u) {
      // Clean retirement: qh->nextQtd is already 1 (T-bit) and Active=0 -> ZERO unlink / ZERO IAAD!
      dmaCleanInv(qh, sizeof(EhciQh));
    } else {
      // NAK timeout or Halted error: splice out, IAAD fence, reset overlay, re-link
      unlinked = true;
      const uint32_t nextLink = qh->horizLink;
      prevQh->horizLink = nextLink;
      dmaCleanInv(prevQh, sizeof(EhciQh));
      ehciRingIaadLocked();
      dmaCleanInv(qh, sizeof(EhciQh));
      dmaCleanInv(q0, sizeof(EhciQtd));
    }
  } else {
    qh = reinterpret_cast<EhciQh *>(gDmaVirt + kOffEhciQhWork);
    qh->epChar     = (static_cast<uint32_t>(mps) << 16) | (1u << 14) | (2u << 12) |
                     (static_cast<uint32_t>(epNum) << 8) | (addr & 0x7fu);
    qh->epCap      = (1u << 30);
    qh->currQtd    = 0u;
    qh->nextQtd    = gDmaPhysBase + kOffEhciQtd0;
    qh->altNextQtd = 1u;
    qh->token      = 0u;
    ehciRunQhLocked(qh, q0, timeoutMs);
  }

  const bool retired = ((q0->token & 0x80u) == 0u);
  const bool inOverlay = (qh->currQtd == (gDmaPhysBase + kOffEhciQtd0));
  const uint32_t tok = retired ? q0->token : (inOverlay ? qh->token : q0->token);
  const uint32_t rem = (tok >> 16) & 0x7fffu;
  const uint32_t actual = (rem <= len) ? (len - rem) : 0u;
  if (retired || (inOverlay && actual > 0u)) {
    tog = static_cast<uint8_t>((qh->token >> 31) & 1u);
  }
  if (unlinked) {
    // Re-arm clean idle overlay and re-link persistent QH back into the async ring
    const uint32_t qhOff = kOffEhciQhBulk0 + static_cast<uint32_t>(fastSlot) * 0x40u;
    const uint32_t prevOff = (fastSlot == 0) ? kOffEhciQhHead : (qhOff - 0x40u);
    auto *prevQh = reinterpret_cast<EhciQh *>(gDmaVirt + prevOff);
    qh->currQtd    = 0u;
    qh->nextQtd    = 1u;
    qh->altNextQtd = 1u;
    qh->token      = 0u;
    dmaCleanInv(qh, sizeof(EhciQh));
    prevQh->horizLink = (gDmaPhysBase + qhOff) | 2u;
    dmaCleanInv(prevQh, sizeof(EhciQh));
  }
  if (dirIn && actual > 0u) {
    dmaCleanInv(gDmaVirt + kOffDataBuf, actual);
    if (ubuf) {
      if (copyout(gDmaVirt + kOffDataBuf, ubuf, actual) != 0) return 14;
    } else if (kbuf) {
      for (uint32_t i = 0; i < actual; ++i) kbuf[i] = gDmaVirt[kOffDataBuf + i];
    }
  }
  if (actualOut) *actualOut = actual;
  if (retired && (tok & 0xfcu) == 0u) {
    if (ccOut) *ccOut = 0u;
    __atomic_fetch_add(&gInfo.pipe_xfers, 1u, __ATOMIC_RELAXED);
    return 0;
  }
  if (!retired && (tok & 0x7cu) == 0u) {
    if (ccOut) *ccOut = 0xfu;
    return 35; // EAGAIN on pure NAK timeout (partial IN bytes preserved if any)
  }
  if (ccOut) *ccOut = tok & 0xffu;
  __atomic_fetch_add(&gInfo.xfer_errors, 1u, __ATOMIC_RELAXED);
  return 5;
}

__attribute__((noinline)) bool ehciCtrl8(uint8_t addr, uint8_t bm, uint8_t req,
                                         uint16_t wval, uint16_t widx, uint8_t *buf, uint16_t len) {
  uint8_t s[8] = {
    bm, req, static_cast<uint8_t>(wval), static_cast<uint8_t>(wval >> 8),
    static_cast<uint8_t>(widx), static_cast<uint8_t>(widx >> 8),
    static_cast<uint8_t>(len), static_cast<uint8_t>(len >> 8)
  };
  uint16_t act = 0u; uint32_t cc = 0u;
  return ehciControlXferLocked(addr, 64u, s, buf, len, 350u, &act, &cc) == 0 && (len == 0u || act >= len);
}

__attribute__((noinline)) void ehciRxStreamStopLocked() {
  if (!gRxStreamActive) return;
  gRxStreamActive = false;
  if (gHighSpeed && gEhciFastQhs && gDmaVirt) {
    auto *qhHead = reinterpret_cast<EhciQh *>(gDmaVirt + kOffEhciQhHead);
    auto *qhRx   = reinterpret_cast<EhciQh *>(gDmaVirt + kOffEhciQhBulk0);
    const uint32_t nextLink = qhRx->horizLink;
    qhHead->horizLink = nextLink;
    dmaCleanInv(qhHead, sizeof(EhciQh));
    ehciRingIaadLocked();
    dmaCleanInv(qhRx, sizeof(EhciQh));
    gToggleIn[4] = static_cast<uint8_t>((qhRx->token >> 31) & 1u);
    qhRx->epChar     = (512u << 16) | (1u << 14) | (2u << 12) | (4u << 8) | kDefaultDevAddr;
    qhRx->epCap      = (1u << 30);
    qhRx->currQtd    = 0u;
    qhRx->nextQtd    = 1u;
    qhRx->altNextQtd = 1u;
    qhRx->token      = 0u;
    dmaCleanInv(qhRx, sizeof(EhciQh));
    qhHead->horizLink = (gDmaPhysBase + kOffEhciQhBulk0) | 2u;
    dmaCleanInv(qhHead, sizeof(EhciQh));
  }
}

__attribute__((noinline)) int ehciRxStreamStartLocked() {
  if (!gHighSpeed || !gEhciFastQhs || !gDmaVirt) return 6;
  if (gRxStreamActive) ehciRxStreamStopLocked();

  auto *qhHead = reinterpret_cast<EhciQh *>(gDmaVirt + kOffEhciQhHead);
  auto *qhRx   = reinterpret_cast<EhciQh *>(gDmaVirt + kOffEhciQhBulk0);
  const uint32_t nextLink = qhRx->horizLink;
  qhHead->horizLink = nextLink;
  dmaCleanInv(qhHead, sizeof(EhciQh));
  ehciRingIaadLocked();

  // Arm 7 active 16 KiB chained qTDs + 1 dummy sentinel tail (slot 7).
  // altNextQtd == nextQtd -> EHCI hardware advances across short packets in <1 us with ZERO CPU/IAAD!
  for (uint32_t i = 0; i < kEhciRxSlots; ++i) {
    auto *q = reinterpret_cast<EhciQtd *>(gDmaVirt + kOffEhciRxQtd0 + i * 64u);
    const uint32_t nextPhys = gDmaPhysBase + kOffEhciRxQtd0 + ((i + 1u) & (kEhciRxSlots - 1u)) * 64u;
    if (i < kEhciRxSlots - 1u) {
      q->nextQtd    = nextPhys;
      q->altNextQtd = nextPhys;
      ehciFillQtdBufs(q, gDmaPhysBase + kOffEhciRxBuf0 + i * FIREFLY_WL_MAX_PIPE16_BYTES,
                      FIREFLY_WL_MAX_PIPE16_BYTES);
      q->token = (FIREFLY_WL_MAX_PIPE16_BYTES << 16) | (3u << 10) | (1u << 8) | 0x80u;
    } else {
      q->nextQtd    = 1u;
      q->altNextQtd = 1u;
      q->token      = 0u;
      ehciFillQtdBufs(q, 0u, 0u);
    }
    dmaCleanInv(q, sizeof(EhciQtd));
  }

  // DTC=0 on qhBulk[0]: EHCI hardware tracks data toggle across arbitrary short-packet boundaries!
  qhRx->epChar     = (512u << 16) | (2u << 12) | (4u << 8) | kDefaultDevAddr;
  qhRx->epCap      = (1u << 30);
  qhRx->currQtd    = 0u;
  qhRx->nextQtd    = gDmaPhysBase + kOffEhciRxQtd0;
  qhRx->altNextQtd = 1u;
  qhRx->token      = gToggleIn[4] ? (1u << 31) : 0u;
  dmaCleanInv(qhRx, sizeof(EhciQh));

  gRxHead = 0u;
  gRxTail = kEhciRxSlots - 1u;
  gRxStreamActive = true;
  qhHead->horizLink = (gDmaPhysBase + kOffEhciQhBulk0) | 2u;
  dmaCleanInv(qhHead, sizeof(EhciQh));
  return 0;
}

__attribute__((noinline)) int ehciRxDeqLocked(uint64_t ubuf, uint32_t maxLen, uint32_t timeoutMs,
                                              uint32_t *actualOut, uint32_t *stOut) {
  if (!gRxStreamActive || !gDmaVirt) {
    if (actualOut) *actualOut = 0u;
    if (stOut) *stOut = 0xffu;
    return 6;
  }
  auto *qHead = reinterpret_cast<EhciQtd *>(gDmaVirt + kOffEhciRxQtd0 + gRxHead * 64u);
  bool retired = false;
  __asm__ volatile("dsb ld" ::: "memory");
  if ((qHead->token & 0x80u) == 0u) {
    retired = true;
  } else if (timeoutMs > 0u) {
    // Only spin briefly (120 us) for short burst-drain polls (timeoutMs <= 4);
    // longer idle polls sleep directly in 1 ms steps while EHCI's 7 qTDs stay live in HW.
    if (timeoutMs <= 4u) {
      for (uint32_t t = 0u; t < 24u && gRxStreamActive; ++t) {
        IODelay(5);
        __asm__ volatile("dsb ld" ::: "memory");
        if ((qHead->token & 0x80u) == 0u) { retired = true; break; }
      }
    }
    if (!retired) {
      for (uint32_t m = 0u; m < timeoutMs && gRxStreamActive; ) {
        uint32_t step = (timeoutMs <= 4u) ? 1u : (m >= 48u ? 16u : (m >= 16u ? 8u : (m >= 4u ? 4u : (m >= 2u ? 2u : 1u))));
        if (step > timeoutMs - m) step = timeoutMs - m;
        IOSleep(step);
        m += step;
        __asm__ volatile("dsb ld" ::: "memory");
        if ((qHead->token & 0x80u) == 0u) { retired = true; break; }
      }
    }
  }
  if (!retired) {
    if (actualOut) *actualOut = 0u;
    if (stOut) *stOut = 0xfu;
    return 35; // EAGAIN: all 7 qTDs stay 100% live in EHCI hardware (ZERO IAAD!)
  }

  const uint32_t tok = qHead->token;
  if ((tok & 0x7cu) != 0u) {
    if (actualOut) *actualOut = 0u;
    if (stOut) *stOut = tok & 0xffu;
    __atomic_fetch_add(&gInfo.xfer_errors, 1u, __ATOMIC_RELAXED);
    return 5;
  }

  const uint32_t rem = (tok >> 16) & 0x7fffu;
  uint32_t actual = (rem <= FIREFLY_WL_MAX_PIPE16_BYTES) ? (FIREFLY_WL_MAX_PIPE16_BYTES - rem) : 0u;
  if (actual > maxLen) actual = maxLen;
  if (actual > 0u) {
    const uint32_t bufOff = kOffEhciRxBuf0 + gRxHead * FIREFLY_WL_MAX_PIPE16_BYTES;
    __asm__ volatile("dsb ld" ::: "memory");
    if (copyout(gDmaVirt + bufOff, ubuf, actual) != 0) return 14;
  }

  // Recycle consumed slot as new dummy sentinel & activate previous dummy sentinel
  const uint32_t oldHead = gRxHead;
  const uint32_t oldTail = gRxTail;
  const uint32_t newDummyPhys = gDmaPhysBase + kOffEhciRxQtd0 + oldHead * 64u;
  const uint32_t oldTailPhys  = gDmaPhysBase + kOffEhciRxQtd0 + oldTail * 64u;
  auto *qNewDummy = qHead;
  auto *qActivate = reinterpret_cast<EhciQtd *>(gDmaVirt + kOffEhciRxQtd0 + oldTail * 64u);

  qNewDummy->nextQtd    = 1u;
  qNewDummy->altNextQtd = 1u;
  qNewDummy->token      = 0u;
  __asm__ volatile("dsb st" ::: "memory");

  qActivate->nextQtd    = newDummyPhys;
  qActivate->altNextQtd = newDummyPhys;
  ehciFillQtdBufs(qActivate, gDmaPhysBase + kOffEhciRxBuf0 + oldTail * FIREFLY_WL_MAX_PIPE16_BYTES,
                  FIREFLY_WL_MAX_PIPE16_BYTES);
  __asm__ volatile("dsb st" ::: "memory");
  qActivate->token = (FIREFLY_WL_MAX_PIPE16_BYTES << 16) | (3u << 10) | (1u << 8) | 0x80u;
  __asm__ volatile("dsb sy" ::: "memory");

  gRxTail = oldHead;
  gRxHead = (oldHead + 1u) & (kEhciRxSlots - 1u);

  // If EHCI had already caught up to the old dummy sentinel, point qhBulk[0]->nextQtd at qActivate
  auto *qhRx = reinterpret_cast<EhciQh *>(gDmaVirt + kOffEhciQhBulk0);
  __asm__ volatile("dsb ld" ::: "memory");
  if ((qhRx->token & 0x80u) == 0u && (qhRx->nextQtd & 1u) != 0u) {
    qhRx->nextQtd = oldTailPhys;
    __asm__ volatile("dsb sy" ::: "memory");
  }

  if (actualOut) *actualOut = actual;
  if (stOut) *stOut = 0u;
  __atomic_fetch_add(&gInfo.pipe_xfers, 1u, __ATOMIC_RELAXED);
  return 0;
}

__attribute__((noinline)) int ehciSwitchHighSpeedLocked(bool enable) {
  if (!ensureMappedLocked() || !gEhci1) return 6;
  if (!enable) {
    ehciRxStreamStopLocked();
    if (gHighSpeed) {
      wr32(gEhci1, gEhciOp + 0x00u, 0u);
      for (int i = 0; i < 50 && (rd32(gEhci1, gEhciOp + 0x04u) & (1u << 12)) == 0u; ++i) IOSleep(1);
      wr32(gEhci1, gEhciOp + 0x40u, 0u);
      gHighSpeed = false;
      gEhciFastQhs = false;
      gScoAlt = 0u;
      gScoPeriodicInit = false;
      gEnumerated = false;
      gInfo.ohci_rev = 0x10u;
      resetAllTogglesLocked();
    }
    return 0;
  }
  if (gHighSpeed) return 0;
  gEhciFastQhs = false;
  gScoAlt = 0u;
  gScoPeriodicInit = false;

  wr32(gEhci1, gEhciOp + 0x00u, 0u);
  for (int i = 0; i < 50 && (rd32(gEhci1, gEhciOp + 0x04u) & (1u << 12)) == 0u; ++i) IOSleep(1);
  wr32(gEhci1, gEhciOp + 0x00u, (1u << 1));
  for (int i = 0; i < 100 && (rd32(gEhci1, gEhciOp + 0x00u) & (1u << 1)) != 0u; ++i) IODelay(50);

  auto *qhHead = reinterpret_cast<EhciQh *>(gDmaVirt + kOffEhciQhHead);
  for (uint32_t o = 0; o < 0x280u; o += 4u) *reinterpret_cast<uint32_t *>(gDmaVirt + kOffEhciQhHead + o) = 0u;
  qhHead->horizLink  = (gDmaPhysBase + kOffEhciQhHead) | 2u;
  qhHead->epChar     = (1u << 15);
  qhHead->nextQtd    = 1u;
  qhHead->altNextQtd = 1u;
  qhHead->token      = 0x40u;
  dmaCleanInv(qhHead, sizeof(EhciQh));

  wr32(gEhci1, gEhciOp + 0x08u, 0u);
  wr32(gEhci1, gEhciOp + 0x10u, 0u);
  wr32(gEhci1, gEhciOp + 0x18u, gDmaPhysBase + kOffEhciQhHead);
  wr32(gEhci1, gEhciOp + 0x00u, (1u << 16) | (1u << 5) | 1u);
  for (int i = 0; i < 50 && (rd32(gEhci1, gEhciOp + 0x04u) & (1u << 15)) == 0u; ++i) IOSleep(1);

  wr32(gEhci1, gEhciOp + 0x40u, 1u);
  IOSleep(20);
  uint32_t psc = rd32(gEhci1, gEhciOp + 0x44u) & ~0x2au;
  wr32(gEhci1, gEhciOp + 0x44u, psc | (1u << 12));
  for (int i = 0; i < 50 && (rd32(gEhci1, gEhciOp + 0x44u) & 1u) == 0u; ++i) IOSleep(5);
  psc = rd32(gEhci1, gEhciOp + 0x44u);
  wr32(gEhci1, gEhciOp + 0x44u, (psc & ~0x2eu) | (1u << 8));
  IOSleep(55);
  wr32(gEhci1, gEhciOp + 0x44u, rd32(gEhci1, gEhciOp + 0x44u) & ~(1u << 8) & ~0x2au);
  for (int i = 0; i < 20 && (rd32(gEhci1, gEhciOp + 0x44u) & (1u << 8)) != 0u; ++i) IOSleep(2);
  IOSleep(15);

  uint8_t d18[18] = {};
  bool ok = (rd32(gEhci1, gEhciOp + 0x44u) & (1u << 2)) != 0u &&
            ehciCtrl8(0u, 0x80u, 0x06u, 0x0100u, 0u, d18, 8u) &&
            ehciCtrl8(0u, 0x00u, 0x05u, 2u, 0u, nullptr, 0u);
  if (ok) {
    IOSleep(10);
    ok = ehciCtrl8(2u, 0x00u, 0x09u, 1u, 0u, nullptr, 0u);
  }
  bool foundWl = false;
  if (ok) {
    IOSleep(15);
    for (uint16_t p = 1u; p <= 4u; ++p) (void)ehciCtrl8(2u, 0x23u, 0x03u, 8u, p, nullptr, 0u);
    IOSleep(120);
    for (uint16_t p = 1u; p <= 4u && !foundWl; ++p) {
      uint8_t pst[4] = {};
      if (!ehciCtrl8(2u, 0xa3u, 0x00u, 0u, p, pst, 4u)) continue;
      if ((pst[0] & 1u) == 0u) continue;
      if (!ehciCtrl8(2u, 0x23u, 0x03u, 4u, p, nullptr, 0u)) continue;
      IOSleep(60);
      (void)ehciCtrl8(2u, 0x23u, 0x01u, 20u, p, nullptr, 0u);
      IOSleep(25);
      if (ehciCtrl8(0u, 0x80u, 0x06u, 0x0100u, 0u, d18, 18u) &&
          d18[8] == 0xdau && d18[9] == 0x0bu && d18[10] == 0x20u && d18[11] == 0xc8u &&
          ehciCtrl8(0u, 0x00u, 0x05u, 4u, 0u, nullptr, 0u)) {
        IOSleep(15);
        foundWl = ehciCtrl8(4u, 0x00u, 0x09u, 1u, 0u, nullptr, 0u);
      }
    }
  }
  if (!foundWl) {
    wr32(gEhci1, gEhciOp + 0x00u, 0u);
    wr32(gEhci1, gEhciOp + 0x40u, 0u);
    return 5;
  }
  IOSleep(20);
  // Link persistent HS Bulk QHs (ep 0x84 IN, 0x05 OUT, 0x08 OUT) into the Async ring for zero-IAAD I/O
  for (int i = 0; i < 3; ++i) {
    const uint32_t qhOff = kOffEhciQhBulk0 + static_cast<uint32_t>(i) * 0x40u;
    auto *bqh = reinterpret_cast<EhciQh *>(gDmaVirt + qhOff);
    const uint32_t nextOff = (i < 2) ? (qhOff + 0x40u) : kOffEhciQhHead;
    bqh->horizLink  = (gDmaPhysBase + nextOff) | 2u;
    bqh->epChar     = (512u << 16) | (1u << 14) | (2u << 12) |
                      (static_cast<uint32_t>(kFastBulkEps[i] & 0x0fu) << 8) | kDefaultDevAddr;
    bqh->epCap      = (1u << 30);
    bqh->currQtd    = 0u;
    bqh->nextQtd    = 1u;
    bqh->altNextQtd = 1u;
    bqh->token      = 0u;
    dmaCleanInv(bqh, sizeof(EhciQh));
  }
  qhHead->horizLink = (gDmaPhysBase + kOffEhciQhBulk0) | 2u;
  dmaCleanInv(qhHead, sizeof(EhciQh));
  gEhciFastQhs = true;
  gHighSpeed = true;
  gEnumerated = false;
  gInfo.ohci_rev = 0x20u;
  gInfo.ohci_hc_control = rd32(gEhci1, gEhciOp + 0x00u);
  resetAllTogglesLocked();
  return 0;
}

// Spec-compliant OHCI 1.0a (§5.2.7.1.2) HcBulkHeadED runner coexisting with FireflyHid:
//   - Yields while FireflyHid's HcControlHeadED/CurrED is active (~1 ms every 250 ms)
//   - Stops Bulk list in strict OHCI order: set ED.sKip -> clear BLE -> wait next SOF (SF) -> zero Head/CurrED
void waitOhciSofLocked() {
  wr32(gOhci1, kHcInterruptStatus, (1u << 2)); // W1C StartOfFrame
  for (int s = 0; s < 50; ++s) {
    if ((rd32(gOhci1, kHcInterruptStatus) & (1u << 2)) != 0u) break;
    IODelay(25);
  }
}

void stopBulkListLocked(OhciEd *ed, bool wasDone) {
  // OHCI 1.0a §6.4.2.5 fastpath: if transfer retired cleanly (headP == tailP) and HC already
  // advanced HcBulkCurrentED to 0 (end of list), no active Bulk TD remains -> skip 1ms SOF wait!
  const bool hwIdle = wasDone && (rd32(gOhci1, kHcBulkCurrED) == 0u);
  if (!hwIdle && ed) {
    ed->info |= (1u << 14); // sKip bit: prevent HC from fetching any further TDs on this ED
    dmaCleanInv(ed, sizeof(OhciEd));
  }
  for (int w = 0; w < 40; ++w) {
    uint32_t ctrl = rd32(gOhci1, kHcControl);
    if (ctrl == 0x80u) {
      IODelay(50);
      continue;
    }
    if ((ctrl & (1u << 5)) != 0u) {
      wr32(gOhci1, kHcControl, ctrl & ~(1u << 5));
    }
    break;
  }
  if (!hwIdle) {
    // MUST wait for Start-of-Frame AFTER clearing BLE before modifying HcBulkHeadED/HcBulkCurrED!
    waitOhciSofLocked();
    if (!wasDone) IODelay(50);
  }
  wr32(gOhci1, kHcBulkHeadED, 0u);
  wr32(gOhci1, kHcBulkCurrED, 0u);
}

bool runBulkHeadEdLocked(OhciEd *ed, uint32_t edPhys, uint32_t timeoutMs) {
  if (timeoutMs == 0u) timeoutMs = 1u;
  if (timeoutMs > 5000u) timeoutMs = 5000u;

  // Wait up to 2.5s if OHCI1 is not yet in Operational state at early boot
  for (int w = 0; w < 250; ++w) {
    if ((rd32(gOhci1, kHcControl) & 0xc0u) == 0x80u) break;
    IOSleep(10);
  }
  if ((rd32(gOhci1, kHcControl) & 0xc0u) != 0x80u) return false;

  // Yield briefly while FireflyHid's OHCI1 Hub/HID Control list is executing (~0.5-1 ms / 250 ms)
  for (int w = 0; w < 150; ++w) {
    uint32_t ctrl = rd32(gOhci1, kHcControl);
    if ((ctrl & 0xd0u) == 0x90u &&
        rd32(gOhci1, kHcControlHeadED) == 0u &&
        rd32(gOhci1, kHcControlCurrED) == 0u) {
      break;
    }
    IODelay(100);
  }

  wr32(gOhci1, kHcBulkCurrED, 0u);
  wr32(gOhci1, kHcBulkHeadED, edPhys);
  if (rd32(gOhci1, kHcControl) == 0x90u) {
    wr32(gOhci1, kHcControl, 0xb0u); // Operational | BLE | CLE
  }
  if ((rd32(gOhci1, kHcControl) & 0xe0u) == 0xa0u) {
    wr32(gOhci1, kHcCommandStatus, (1u << 2)); // BulkListFilled (W1S)
  }

  bool done = false;
  const uint32_t fastTicks = (timeoutMs < 2u ? timeoutMs : 2u) * 20u;
  for (uint32_t t = 0; t < fastTicks; ++t) {
    IODelay(50);
    dmaCleanInv(ed, sizeof(OhciEd));
    const uint32_t hp = ed->headP;
    if ((hp & ~0xfu) == ed->tailP) { done = true; break; }
    if ((hp & 1u) != 0u) break;
    if (rd32(gOhci1, kHcControl) == 0x90u) {
      wr32(gOhci1, kHcControl, 0xb0u);
      wr32(gOhci1, kHcCommandStatus, (1u << 2));
    }
  }
  if (!done && (ed->headP & 1u) == 0u && timeoutMs > 2u) {
    const uint32_t sleepMs = timeoutMs - 2u;
    for (uint32_t m = 0; m < sleepMs; ++m) {
      IOSleep(1);
      dmaCleanInv(ed, sizeof(OhciEd));
      const uint32_t hp = ed->headP;
      if ((hp & ~0xfu) == ed->tailP) { done = true; break; }
      if ((hp & 1u) != 0u) break;
      if (rd32(gOhci1, kHcControl) == 0x90u) {
        wr32(gOhci1, kHcControl, 0xb0u);
        wr32(gOhci1, kHcCommandStatus, (1u << 2));
      }
    }
  }

  stopBulkListLocked(ed, done);
  dmaCleanInv(ed, sizeof(OhciEd));
  if ((ed->headP & ~0xfu) == ed->tailP) {
    done = true;
  }
  return done;
}

int doControlXferLocked(uint8_t addr, uint8_t mps, const uint8_t setup[8],
                        uint8_t *data, uint16_t len, uint32_t timeoutMs,
                        uint16_t *actualOut, uint32_t *ccOut) {
  if (len > FIREFLY_WL_MAX_CTRL_BYTES) return 22; // EINVAL
  if (!ensureMappedLocked()) return 6;            // ENXIO
  if (addr == 0u) addr = gInfo.usb_addr ? gInfo.usb_addr : kDefaultDevAddr;
  if (mps == 0u)  mps  = gInfo.ep0_mps  ? gInfo.ep0_mps  : kDefaultEp0Mps;
  if (timeoutMs == 0u) timeoutMs = 500u;
  if (gHighSpeed) {
    return ehciControlXferLocked(addr, mps, setup, data, len, timeoutMs, actualOut, ccOut);
  }

  const bool dirIn = (setup[0] & 0x80u) != 0u;
  auto *ed    = reinterpret_cast<OhciEd *>(gDmaVirt + kOffEd);
  auto *td0   = reinterpret_cast<OhciTd *>(gDmaVirt + kOffTd0);
  auto *td1   = reinterpret_cast<OhciTd *>(gDmaVirt + kOffTd1);
  auto *td2   = reinterpret_cast<OhciTd *>(gDmaVirt + kOffTd2);
  auto *tdDum = reinterpret_cast<OhciTd *>(gDmaVirt + kOffTdDummy);

  for (int i = 0; i < 8; ++i) gDmaVirt[kOffSetupBuf + i] = setup[i];
  dmaCleanInv(gDmaVirt + kOffSetupBuf, 64u);

  if (len > 0u) {
    if (!dirIn && data) {
      for (uint16_t i = 0; i < len; ++i) gDmaVirt[kOffDataBuf + i] = data[i];
    } else {
      for (uint16_t i = 0; i < len; ++i) gDmaVirt[kOffDataBuf + i] = 0u;
    }
    dmaCleanInv(gDmaVirt + kOffDataBuf, len);
  }

  tdDum->info = 0u; tdDum->cbp = 0u; tdDum->nextTD = 0u; tdDum->be = 0u;

  td0->info   = (0xfu << 28) | (2u << 24) | (0u << 19) | (1u << 18); // SETUP, DATA0
  td0->cbp    = gDmaPhysBase + kOffSetupBuf;
  td0->be     = gDmaPhysBase + kOffSetupBuf + 7u;
  td0->nextTD = (len > 0u) ? (gDmaPhysBase + kOffTd1) : (gDmaPhysBase + kOffTd2);

  if (len > 0u) {
    const uint32_t pid = dirIn ? (2u << 19) : (1u << 19);
    td1->info   = (0xfu << 28) | (3u << 24) | pid | (1u << 18); // DATA1 + bufferRounding
    td1->cbp    = gDmaPhysBase + kOffDataBuf;
    td1->be     = gDmaPhysBase + kOffDataBuf + len - 1u;
    td1->nextTD = gDmaPhysBase + kOffTd2;
  } else {
    td1->info = 0u; td1->cbp = 0u; td1->nextTD = 0u; td1->be = 0u;
  }

  const uint32_t stPid = (len > 0u && dirIn) ? (1u << 19) : (2u << 19);
  td2->info   = (0xfu << 28) | (3u << 24) | stPid; // Status stage, DATA1
  td2->cbp    = 0u;
  td2->be     = 0u;
  td2->nextTD = gDmaPhysBase + kOffTdDummy;

  ed->info   = (static_cast<uint32_t>(mps) << 16) | (static_cast<uint32_t>(addr) & 0x7fu);
  ed->tailP  = gDmaPhysBase + kOffTdDummy;
  ed->headP  = gDmaPhysBase + kOffTd0;
  ed->nextED = 0u;

  dmaCleanInv(gDmaVirt + kOffEd, 0x240u);
  const bool ok = runBulkHeadEdLocked(ed, gDmaPhysBase + kOffEd, timeoutMs);
  dmaCleanInv(gDmaVirt + kOffTd0, 0x100u);

  uint32_t cc = (td2->info >> 28) & 0xfu;
  if (!ok) {
    uint32_t cc0 = (td0->info >> 28) & 0xfu;
    uint32_t cc1 = (len > 0u) ? ((td1->info >> 28) & 0xfu) : 0u;
    if (cc0 != 0u) cc = cc0;
    else if (len > 0u && cc1 != 0u && cc1 != 9u) cc = cc1;
    else if (cc == 0u) cc = 0xfu;
  }
  if (ccOut) *ccOut = cc;

  uint16_t actual = 0u;
  if (ok) {
    if (len > 0u) {
      actual = (td1->cbp == 0u) ? len : static_cast<uint16_t>(td1->cbp - (gDmaPhysBase + kOffDataBuf));
      if (actual > len) actual = len;
      if (dirIn && data && actual > 0u) {
        dmaCleanInv(gDmaVirt + kOffDataBuf, actual);
        for (uint16_t i = 0; i < actual; ++i) data[i] = gDmaVirt[kOffDataBuf + i];
      }
    }
    // Reset endpoint data toggles on SET_CONFIGURATION or CLEAR_FEATURE(ENDPOINT_HALT)
    if (setup[0] == 0x00u && setup[1] == 0x09u) {
      resetAllTogglesLocked();
      gInfo.cfg_value = setup[2];
    } else if (setup[0] == 0x02u && setup[1] == 0x01u && setup[2] == 0x00u) {
      const uint8_t ep = setup[4];
      if ((ep & 0x80u) != 0u) gToggleIn[ep & 0x0fu] = 0u;
      else                    gToggleOut[ep & 0x0fu] = 0u;
    }
    __atomic_fetch_add(&gInfo.ctrl_xfers, 1u, __ATOMIC_RELAXED);
  } else {
    __atomic_fetch_add(&gInfo.xfer_errors, 1u, __ATOMIC_RELAXED);
  }
  if (actualOut) *actualOut = actual;
  return ok ? 0 : 5; // EIO on USB error
}

int doPipeXferLocked(uint8_t addr, uint8_t epAddr, uint16_t mps,
                     uint8_t *data, uint16_t len, uint32_t timeoutMs,
                     uint16_t *actualOut, uint32_t *ccOut) {
  if (len > FIREFLY_WL_MAX_PIPE_BYTES) return 22;
  const uint8_t epNum = epAddr & 0x0fu;
  if (epNum == 0u) return 22;
  if (!ensureMappedLocked()) return 6;

  if (addr == 0u) addr = gInfo.usb_addr ? gInfo.usb_addr : kDefaultDevAddr;
  if (gHighSpeed) {
    uint32_t act32 = 0u;
    int rc = ehciPipeXferLocked(addr, epAddr, mps, data, 0ULL, len, timeoutMs, &act32, ccOut);
    if (actualOut) *actualOut = static_cast<uint16_t>(act32);
    return rc;
  }
  const bool dirIn = (epAddr & 0x80u) != 0u;
  if (mps == 0u) mps = (epAddr == gInfo.bt_evt_ep && gInfo.bt_evt_mps) ? gInfo.bt_evt_mps : 64u;
  if (timeoutMs == 0u) timeoutMs = 200u;

  auto *ed    = reinterpret_cast<OhciEd *>(gDmaVirt + kOffEd);
  auto *td0   = reinterpret_cast<OhciTd *>(gDmaVirt + kOffTd0);
  auto *tdDum = reinterpret_cast<OhciTd *>(gDmaVirt + kOffTdDummy);

  if (len > 0u) {
    if (!dirIn && data) {
      for (uint16_t i = 0; i < len; ++i) gDmaVirt[kOffDataBuf + i] = data[i];
    } else {
      for (uint16_t i = 0; i < len; ++i) gDmaVirt[kOffDataBuf + i] = 0u;
    }
    dmaCleanInv(gDmaVirt + kOffDataBuf, len);
  }

  uint8_t &tog = dirIn ? gToggleIn[epNum] : gToggleOut[epNum];
  const uint32_t pid = dirIn ? (2u << 19) : (1u << 19);

  uint32_t cc = 0xfu;
  uint16_t actual = 0u;
  for (int attempt = 0; attempt < 2; ++attempt) {
    tdDum->info = 0u; tdDum->cbp = 0u; tdDum->nextTD = 0u; tdDum->be = 0u;
    td0->info   = (0xfu << 28) | (0u << 24) | pid | (dirIn ? (1u << 18) : 0u);
    td0->cbp    = (len > 0u) ? (gDmaPhysBase + kOffDataBuf) : 0u;
    td0->be     = (len > 0u) ? (gDmaPhysBase + kOffDataBuf + len - 1u) : 0u;
    td0->nextTD = gDmaPhysBase + kOffTdDummy;

    ed->info   = (static_cast<uint32_t>(mps) << 16) |
                 (static_cast<uint32_t>(epNum) << 7) |
                 (static_cast<uint32_t>(addr) & 0x7fu);
    ed->tailP  = gDmaPhysBase + kOffTdDummy;
    ed->headP  = (gDmaPhysBase + kOffTd0) | (tog ? 2u : 0u);
    ed->nextED = 0u;

    dmaCleanInv(gDmaVirt + kOffEd, 0x200u);
    const bool done = runBulkHeadEdLocked(ed, gDmaPhysBase + kOffEd, timeoutMs);
    dmaCleanInv(td0, sizeof(OhciTd));

    cc = (td0->info >> 28) & 0xfu;
    if (done && (cc == 0u || cc == 9u)) {
      tog = static_cast<uint8_t>((ed->headP >> 1) & 1u);
      if (len > 0u) {
        actual = (td0->cbp == 0u) ? len : static_cast<uint16_t>(td0->cbp - (gDmaPhysBase + kOffDataBuf));
        if (actual > len) actual = len;
        if (dirIn && data && actual > 0u) {
          dmaCleanInv(gDmaVirt + kOffDataBuf, actual);
          for (uint16_t i = 0; i < actual; ++i) data[i] = gDmaVirt[kOffDataBuf + i];
        }
      }
      if (ccOut) *ccOut = cc;
      if (actualOut) *actualOut = actual;
      __atomic_fetch_add(&gInfo.pipe_xfers, 1u, __ATOMIC_RELAXED);
      return 0;
    }

    if ((ed->headP & 1u) != 0u && cc == 3u) {
      tog ^= 1u; // DataToggleMismatch: resync and immediately retry once seamlessly
      if (attempt == 0) continue;
    } else if (td0->cbp > (gDmaPhysBase + kOffDataBuf) && td0->cbp <= (gDmaPhysBase + kOffDataBuf + len)) {
      // Partial packets transferred before NAK timeout: preserve OHCI toggleCarry & partial IN bytes
      tog = static_cast<uint8_t>((ed->headP >> 1) & 1u);
      actual = static_cast<uint16_t>(td0->cbp - (gDmaPhysBase + kOffDataBuf));
      if (dirIn && data && actual > 0u) {
        dmaCleanInv(gDmaVirt + kOffDataBuf, actual);
        for (uint16_t i = 0; i < actual; ++i) data[i] = gDmaVirt[kOffDataBuf + i];
      }
    }
    break;
  }

  if (ccOut) *ccOut = cc;
  if (actualOut) *actualOut = actual;
  if (cc != 0xfu) {
    __atomic_fetch_add(&gInfo.xfer_errors, 1u, __ATOMIC_RELAXED);
  }
  return (cc == 0xfu) ? 35 : 5; // EAGAIN (35) on pure NAK timeout, EIO (5) on bus error
}

void readUsbStringAsciiLocked(uint8_t idx, char *out, size_t cap) {
  if (!out || cap == 0u) return;
  out[0] = '\0';
  if (idx == 0u) return;
  uint8_t buf[128] = {};
  const uint8_t setup[8] = { 0x80u, 0x06u, idx, 0x03u, 0x09u, 0x04u, sizeof(buf), 0x00u };
  uint16_t act = 0u;
  uint32_t cc  = 0u;
  if (doControlXferLocked(gInfo.usb_addr, gInfo.ep0_mps, setup, buf, sizeof(buf), 300u, &act, &cc) != 0) return;
  if (act < 2u || buf[1] != 0x03u) return;
  const uint8_t dlen = (buf[0] < act) ? buf[0] : static_cast<uint8_t>(act);
  size_t pos = 0u;
  for (uint8_t o = 2u; o + 1u < dlen && pos + 1u < cap; o += 2u) {
    const uint8_t ch = buf[o];
    if (buf[o + 1u] == 0u && ch >= 0x20u && ch <= 0x7eu) {
      out[pos++] = static_cast<char>(ch);
    }
  }
  out[pos] = '\0';
}

bool probeDeviceDescriptorsLocked() {
  if (!ensureMappedLocked()) return false;
  gInfo.ohci_rev        = gHighSpeed ? 0x20u : (rd32(gOhci1, kHcRevision) & 0xffu);
  gInfo.ohci_hc_control = (gHighSpeed && gEhci1) ? rd32(gEhci1, gEhciOp + 0x00u) : rd32(gOhci1, kHcControl);
  if (gEnumerated && gInfo.ready) return true;

  // Wait up to 3.5s on early boot if FireflyHid is still enumerating Hub 1a40:0101 -> addr=4
  uint8_t devDesc[18] = {};
  const uint8_t sDev[8] = { 0x80u, 0x06u, 0x00u, 0x01u, 0x00u, 0x00u, 18u, 0x00u };
  uint16_t act = 0u;
  uint32_t cc  = 0u;
  bool found = false;
  for (int attempt = 0; attempt < 15; ++attempt) {
    if (doControlXferLocked(kDefaultDevAddr, 64u, sDev, devDesc, 18u, 250u, &act, &cc) == 0 && act >= 18u) {
      found = true;
      break;
    }
    IOSleep(200);
  }
  if (!found) return false;

  gInfo.usb_addr   = kDefaultDevAddr;
  gInfo.ep0_mps    = devDesc[7] ? devDesc[7] : 64u;
  gInfo.usb_vid    = static_cast<uint16_t>(devDesc[8]  | (devDesc[9]  << 8));
  gInfo.usb_pid    = static_cast<uint16_t>(devDesc[10] | (devDesc[11] << 8));
  gInfo.bcd_device = static_cast<uint16_t>(devDesc[12] | (devDesc[13] << 8));

  readUsbStringAsciiLocked(devDesc[14], gInfo.usb_manufacturer, sizeof(gInfo.usb_manufacturer));
  readUsbStringAsciiLocked(devDesc[15], gInfo.usb_product,      sizeof(gInfo.usb_product));
  readUsbStringAsciiLocked(devDesc[16], gInfo.usb_serial,       sizeof(gInfo.usb_serial));

  uint8_t cfgHdr[9] = {};
  const uint8_t sCfg9[8] = { 0x80u, 0x06u, 0x00u, 0x02u, 0x00u, 0x00u, 9u, 0x00u };
  if (doControlXferLocked(gInfo.usb_addr, gInfo.ep0_mps, sCfg9, cfgHdr, 9u, 300u, &act, &cc) != 0 || act < 9u) {
    return false;
  }
  uint16_t totLen = static_cast<uint16_t>(cfgHdr[2] | (cfgHdr[3] << 8));
  if (totLen > 512u) totLen = 512u;
  uint8_t cfg[512] = {};
  const uint8_t sCfg[8] = {
    0x80u, 0x06u, 0x00u, 0x02u, 0x00u, 0x00u,
    static_cast<uint8_t>(totLen & 0xffu), static_cast<uint8_t>(totLen >> 8)
  };
  if (doControlXferLocked(gInfo.usb_addr, gInfo.ep0_mps, sCfg, cfg, totLen, 500u, &act, &cc) != 0 || act < 9u) {
    return false;
  }

  const uint8_t cfgVal  = cfg[5] ? cfg[5] : 1u;
  gInfo.num_interfaces  = cfg[4];
  gInfo.wl_bulk_out_cnt = 0u;

  uint8_t curIf = 0xffu, curAlt = 0u, curClass = 0u;
  for (uint16_t o = 0u; o + 2u <= act; ) {
    const uint8_t dlen  = cfg[o];
    const uint8_t dtype = cfg[o + 1u];
    if (dlen < 2u || o + dlen > act) break;
    if (dtype == 0x04u && dlen >= 9u) {
      curIf    = cfg[o + 2u];
      curAlt   = cfg[o + 3u];
      curClass = cfg[o + 5u];
    } else if (dtype == 0x05u && dlen >= 7u && curAlt == 0u) {
      const uint8_t  ep   = cfg[o + 2u];
      const uint8_t  attr = cfg[o + 3u] & 0x03u;
      const uint16_t emps = static_cast<uint16_t>(cfg[o + 4u] | (cfg[o + 5u] << 8));
      if (curClass == 0xe0u || curIf == 0u) {
        if (attr == 0x03u && (ep & 0x80u) != 0u) {
          gInfo.bt_evt_ep  = ep;
          gInfo.bt_evt_mps = static_cast<uint8_t>(emps ? emps : 16u);
        } else if (attr == 0x02u) {
          if ((ep & 0x80u) != 0u) gInfo.bt_acl_in_ep  = ep;
          else                    gInfo.bt_acl_out_ep = ep;
        }
      } else if (curClass == 0xffu || curIf == 2u) {
        if (attr == 0x02u) {
          if ((ep & 0x80u) != 0u) {
            if (!gInfo.wl_bulk_in_ep) gInfo.wl_bulk_in_ep = ep;
          } else if (gInfo.wl_bulk_out_cnt < 4u) {
            gInfo.wl_bulk_out_ep[gInfo.wl_bulk_out_cnt++] = ep;
          }
        }
      }
    }
    o += dlen;
  }

  // Activate USB Configuration 1 once (FireflyHid intentionally skipped SET_CONFIGURATION on non-HID devices)
  uint8_t curCfg = 0u;
  const uint8_t sGetCfg[8] = { 0x80u, 0x08u, 0x00u, 0x00u, 0x00u, 0x00u, 1u, 0x00u };
  (void)doControlXferLocked(gInfo.usb_addr, gInfo.ep0_mps, sGetCfg, &curCfg, 1u, 250u, &act, &cc);
  if (curCfg != cfgVal) {
    const uint8_t sSetCfg[8] = { 0x00u, 0x09u, cfgVal, 0x00u, 0x00u, 0x00u, 0u, 0x00u };
    (void)doControlXferLocked(gInfo.usb_addr, gInfo.ep0_mps, sSetCfg, nullptr, 0u, 500u, &act, &cc);
    IOSleep(20);
  }
  gInfo.cfg_value = cfgVal;
  gInfo.ready     = 1u;
  gEnumerated     = true;
  printf(kWlStrProbe, gInfo.usb_vid, gInfo.usb_pid, gInfo.usb_addr, gInfo.num_interfaces,
         gInfo.bt_evt_ep, gInfo.bt_acl_in_ep, gInfo.bt_acl_out_ep,
         gInfo.wl_bulk_in_ep, gInfo.wl_bulk_out_cnt,
         gInfo.wl_bulk_out_ep[0], gInfo.wl_bulk_out_ep[1]);
  return true;
}

int rkwlOpenClose(dev_t, int, int, struct proc *) { return 0; }
int rkwlRead(dev_t, struct uio *uio, int) {
  if (!uio) return 22;
  char kbuf[768];
  unsigned long len = firefly_wireless_format(kbuf, sizeof(kbuf) - 2u);
  kbuf[len++] = 0x0a; kbuf[len] = 0;
  const off_t off = uio_offset(uio);
  if (off < 0 || static_cast<unsigned long>(off) >= len) return 0;
  const user_ssize_t resid = uio_resid(uio);
  if (resid <= 0) return 0;
  const unsigned long avail = len - static_cast<unsigned long>(off);
  const int chunk = (static_cast<unsigned long>(resid) < avail) ? static_cast<int>(resid) : static_cast<int>(avail);
  return uiomove(kbuf + off, chunk, uio);
}
int rkwlWrite(dev_t, struct uio *uio, int) {
  if (!uio) return 22;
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
  firefly_cdev_sync_slot(10u);
  return 0;
}
int rkwlStubStop(void *, int) { return 0; }
int rkwlStubReset(int) { return 0; }
int rkwlStubSelect(dev_t, int, void *, struct proc *) { return 1; }
int rkwlStubMmap(dev_t, int64_t off, int prot) { return firefly_cdev_mmap_slot(10u, off, prot); }
void rkwlStubStrategy(void *) {}

int rkwlIoctl(dev_t, unsigned long cmd, char *data, int, struct proc *) {
  if (!gMutex) return 6;
  if (cmd == FIREFLY_WL_IOC_INFO) {
    auto *out = reinterpret_cast<FireflyWlInfo *>(data);
    if (!out) return 22;
    IOLockLock(gMutex);
    (void)probeDeviceDescriptorsLocked();
    if (gHighSpeed && gEhci1) gInfo.ohci_hc_control = rd32(gEhci1, gEhciOp + 0x00u);
    else if (gOhci1)          gInfo.ohci_hc_control = rd32(gOhci1, kHcControl);
    *out = gInfo;
    IOLockUnlock(gMutex);
    return 0;
  }
  if (cmd == FIREFLY_WL_IOC_CTRL) {
    auto *req = reinterpret_cast<FireflyWlCtrlReq *>(data);
    if (!req || req->len > FIREFLY_WL_MAX_CTRL_BYTES) return 22;
    IOLockLock(gMutex);
    if (!gEnumerated) (void)probeDeviceDescriptorsLocked();
    uint16_t act = 0u;
    uint32_t cc  = 0xfu;
    int rc = doControlXferLocked(req->addr, req->mps, req->setup, req->data, req->len, req->timeout_ms, &act, &cc);
    req->actual_len = act;
    req->ohci_cc    = cc;
    IOLockUnlock(gMutex);
    return rc;
  }
  if (cmd == FIREFLY_WL_IOC_PIPE) {
    auto *req = reinterpret_cast<FireflyWlPipeReq *>(data);
    if (!req || req->len > FIREFLY_WL_MAX_PIPE_BYTES) return 22;
    IOLockLock(gMutex);
    if (!gEnumerated) (void)probeDeviceDescriptorsLocked();
    uint16_t act = 0u;
    uint32_t cc  = 0xfu;
    int rc = doPipeXferLocked(req->addr, req->ep, req->mps, req->data, req->len, req->timeout_ms, &act, &cc);
    req->actual_len = act;
    req->ohci_cc    = cc;
    IOLockUnlock(gMutex);
    return rc;
  }
  if (cmd == FIREFLY_WL_IOC_SET_STATE) {
    auto *st = reinterpret_cast<const FireflyWlStateUpdate *>(data);
    if (!st) return 22;
    IOLockLock(gMutex);
    gInfo.bt_ready         = st->bt_ready;
    gInfo.bt_rom_ver       = st->bt_rom_ver;
    gInfo.bt_hci_rev       = st->bt_hci_rev;
    gInfo.bt_lmp_subver    = st->bt_lmp_subver;
    for (int i = 0; i < 6; ++i) gInfo.bt_bdaddr[i] = st->bt_bdaddr[i];
    gInfo.bt_ble_adv_cnt   = st->bt_ble_adv_cnt;
    gInfo.bt_best_rssi_dbm = st->bt_best_rssi_dbm;
    gInfo.wl_ready         = st->wl_ready;
    gInfo.wl_xtal_cap      = st->wl_xtal_cap;
    gInfo.wl_thermal_meter = st->wl_thermal_meter;
    gInfo.wl_rfe_option    = st->wl_rfe_option;
    for (int i = 0; i < 6; ++i) gInfo.wl_mac_addr[i] = st->wl_mac_addr[i];
    gInfo.wl_mcufw_ctrl    = st->wl_mcufw_ctrl;
    gInfo.wl_sys_cfg1      = st->wl_sys_cfg1;
    gInfo.wl_fw_ver        = st->wl_fw_ver;
    gInfo.wl_fw_subver     = st->wl_fw_subver;
    IOLockUnlock(gMutex);
    return 0;
  }
  if (cmd == FIREFLY_WL_IOC_RESET_TOG) {
    IOLockLock(gMutex);
    resetAllTogglesLocked();
    IOLockUnlock(gMutex);
    return 0;
  }
  if (cmd == FIREFLY_WL_IOC_SET_HS) {
    auto *en = reinterpret_cast<uint32_t *>(data);
    if (!en) return 22;
    void ehciStartExtThreadIfNeeded();
    IOLockLock(gMutex);
    IOLockLock(gRxMutex);
    int rc = ehciSwitchHighSpeedLocked(*en != 0u);
    if (rc == 0 && gHighSpeed) {
      (void)probeDeviceDescriptorsLocked();
      ehciStartExtThreadIfNeeded();
    }
    *en = gHighSpeed ? 1u : 0u;
    IOLockUnlock(gRxMutex);
    IOLockUnlock(gMutex);
    return rc;
  }
  if (cmd == FIREFLY_WL_IOC_RX_STREAM) {
    auto *en = reinterpret_cast<uint32_t *>(data);
    if (!en) return 22;
    IOLockLock(gMutex);
    IOLockLock(gRxMutex);
    int rc = 0;
    if (*en != 0u) rc = ehciRxStreamStartLocked();
    else           ehciRxStreamStopLocked();
    *en = gRxStreamActive ? 1u : 0u;
    IOLockUnlock(gRxMutex);
    IOLockUnlock(gMutex);
    return rc;
  }
  if (cmd == FIREFLY_WL_IOC_RX_DEQ) {
    auto *req = reinterpret_cast<FireflyWlPipePtrReq *>(data);
    if (!req || !req->user_buf || req->len > FIREFLY_WL_MAX_PIPE16_BYTES) return 22;
    IOLockLock(gRxMutex);
    uint32_t act = 0u, st = 0xfu;
    int rc = ehciRxDeqLocked(req->user_buf, req->len, req->timeout_ms, &act, &st);
    req->actual_len = act;
    req->status     = st;
    IOLockUnlock(gRxMutex);
    return rc;
  }
  if (cmd == FIREFLY_WL_IOC_PIPE_PTR) {
    auto *req = reinterpret_cast<FireflyWlPipePtrReq *>(data);
    if (!req || !req->user_buf || req->len > FIREFLY_WL_MAX_PIPE16_BYTES) return 22;
    IOLockLock(gMutex);
    if (!gEnumerated) (void)probeDeviceDescriptorsLocked();
    uint32_t act = 0u;
    uint32_t st  = 0xfu;
    int rc = 0;
    uint8_t addr = req->addr ? req->addr : (gInfo.usb_addr ? gInfo.usb_addr : kDefaultDevAddr);
    if (gHighSpeed) {
      rc = ehciPipeXferLocked(addr, req->ep, req->mps, nullptr, req->user_buf, req->len, req->timeout_ms, &act, &st);
    } else {
      if (req->len > FIREFLY_WL_MAX_PIPE_BYTES) { IOLockUnlock(gMutex); return 22; }
      const bool dirIn = (req->ep & 0x80u) != 0u;
      uint8_t *tmp = gDmaVirt + 0x0c000u; // Scratch bounce in 256 KiB DMA carveout
      if (!dirIn && req->len > 0u && copyin(req->user_buf, tmp, req->len) != 0) {
        IOLockUnlock(gMutex);
        return 14;
      }
      uint16_t a16 = 0u;
      rc = doPipeXferLocked(addr, req->ep, req->mps, tmp, static_cast<uint16_t>(req->len), req->timeout_ms, &a16, &st);
      act = a16;
      if (dirIn && act > 0u && copyout(tmp, req->user_buf, act) != 0) rc = 14;
    }
    req->actual_len = act;
    req->status     = st;
    IOLockUnlock(gMutex);
    return rc;
  }
  if (cmd == FIREFLY_WL_IOC_ETH_ATTACH) {
    return wlEthAttach(reinterpret_cast<FireflyWlEthAttachReq *>(data));
  }
  if (cmd == FIREFLY_WL_IOC_ETH_LINK) {
    return wlEthSetLink(reinterpret_cast<const FireflyWlEthLinkReq *>(data));
  }
  if (cmd == FIREFLY_WL_IOC_ETH_TX_DEQ) {
    return wlEthTxDeq(reinterpret_cast<FireflyWlEthBatchReq *>(data));
  }
  if (cmd == FIREFLY_WL_IOC_ETH_RX_ENQ) {
    return wlEthRxEnq(reinterpret_cast<FireflyWlEthBatchReq *>(data));
  }
  if (cmd == FIREFLY_WL_IOC_SET_SCO_ALT) {
    auto *alt = reinterpret_cast<uint32_t *>(data);
    if (!alt) return 22;
    int ehciScoSetAltLocked(uint32_t alt);
    IOLockLock(gMutex);
    int rc = ehciScoSetAltLocked(*alt);
    *alt = gScoAlt;
    IOLockUnlock(gMutex);
    return rc;
  }
  if (cmd == FIREFLY_WL_IOC_SCO_XFER) {
    auto *req = reinterpret_cast<FireflyWlScoXferReq *>(data);
    if (!req) return 22;
    int ehciScoXferLocked(FireflyWlScoXferReq *req);
    IOLockLock(gMutex);
    int rc = ehciScoXferLocked(req);
    IOLockUnlock(gMutex);
    return rc;
  }
  if (cmd == FIREFLY_WL_IOC_EXT_LIST) {
    auto *out = reinterpret_cast<FireflyWlExtList *>(data);
    if (!out) return 22;
    void ehciExtFillListLocked(FireflyWlExtList *out);
    IOLockLock(gMutex);
    ehciExtFillListLocked(out);
    IOLockUnlock(gMutex);
    return 0;
  }
  return 25; // ENOTTY
}

__attribute__((noinline)) void ehciEnsurePeriodicLocked() {
  if (!gScoPeriodicInit && gHighSpeed && gEhci1 && gDmaVirt) {
    auto *fl = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffEhciPeriodic);
    for (uint32_t i = 0; i < 1024u; ++i) fl[i] = 1u;
    dmaCleanInv(gDmaVirt + kOffEhciPeriodic, 4096u);
    wr32(gEhci1, gEhciOp + 0x14u, gDmaPhysBase + kOffEhciPeriodic);
    gScoPeriodicInit = true;
  }
}

__attribute__((noinline)) int ehciScoSetAltLocked(uint32_t alt) {
  if (alt > 5u) return 22;
  if (!ensureMappedLocked()) return 6;
  if (!gEnumerated) (void)probeDeviceDescriptorsLocked();
  const uint8_t setup[8] = { 0x01u, 0x0bu, static_cast<uint8_t>(alt), 0x00u, 0x01u, 0x00u, 0x00u, 0x00u };
  uint16_t act = 0u;
  uint32_t cc = 0u;
  int rc = doControlXferLocked(gInfo.usb_addr, gInfo.ep0_mps, setup, nullptr, 0u, 400u, &act, &cc);
  if (rc != 0 || cc != 0u) return rc ? rc : 5;
  gScoAlt = alt;
  if (gHighSpeed && gEhci1) {
    ehciEnsurePeriodicLocked();
    uint32_t cmd = rd32(gEhci1, gEhciOp + 0x00u);
    if (alt > 0u) {
      wr32(gEhci1, gEhciOp + 0x00u, cmd | (1u << 4)); // USBCMD.PSE = 1
    } else {
      wr32(gEhci1, gEhciOp + 0x00u, cmd & ~(1u << 4)); // USBCMD.PSE = 0 (zero periodic overhead)
      auto *fl = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffEhciPeriodic);
      for (uint32_t i = 0; i < 1024u; ++i) fl[i] = 1u;
      dmaCleanInv(gDmaVirt + kOffEhciPeriodic, 4096u);
    }
  }
  return 0;
}

// ---- EHCI1 Onboard Terminus Hub (p2..p4) & Nested Hub (e.g. 214b:7260) Host Engine ----
// Drives USB 2.0 Hub Port 2+ Mass Storage (BOT -> native /dev/disk4) & HID (Boot Kbd/Mouse -> IOHIDFamily)
// concurrently with RTL8821CU (addr=4 @ p1) at 480 Mbps High-Speed with EHCI 1.0 §4.12 Split Transactions.
constexpr uint32_t kMaxExtHubs = 3u; // Terminus p2..p4 -> hub addrs 5,6,7
constexpr uint32_t kMaxExtDevs = 8u; // leaf addrs 8..15

const char __attribute__((section("__DATA_CONST,__const"))) kExtStrHubFmt[]  = "%sh%u:%04x:%04x(%up)";
const char __attribute__((section("__DATA_CONST,__const"))) kExtStrDevFmt[]  = "%sd%u:%04x:%04x(c%02x/s%u%s%s)";
const char __attribute__((section("__DATA_CONST,__const"))) kExtStrMsc[]     = ":msc";
const char __attribute__((section("__DATA_CONST,__const"))) kExtStrHid[]     = ":hid";
const char __attribute__((section("__DATA_CONST,__const"))) kExtStrNone[]    = "none";
const char __attribute__((section("__DATA_CONST,__const"))) kExtStrStor[]    = "USB2 Storage";
const char __attribute__((section("__DATA_CONST,__const"))) kExtStrHubLog[]  = "rk3588-ehci1: hub p%u %04x:%04x addr=%u spd=%u ports=%u\n";
const char __attribute__((section("__DATA_CONST,__const"))) kExtStrDevLog[]  = "rk3588-ehci1: dev addr=%u h=%u/p%u s=%u %04x:%04x c=%02x/%02x bot=%d blk=%llu k=%02x m=%02x\n";
const char __attribute__((section("__DATA_CONST,__const"))) kExtStrFailFmt[] = "%sp%u:%x(e%u)";
const char __attribute__((section("__DATA_CONST,__const"))) kExtStrComma[]   = ",";
const char __attribute__((section("__DATA_CONST,__const"))) kExtStrEmpty[]   = "";

struct ExtHub {
  bool     present;
  uint8_t  parentPort; // Terminus port 2..4
  uint8_t  addr;       // 5..7
  uint8_t  speed;      // 2=HS, 0=FS, 1=LS
  uint8_t  mps0;
  uint8_t  nPorts;
  uint16_t vid;
  uint16_t pid;
  uint16_t bcdDevice;
  char     mfr[32];
  char     product[48];
  char     serial[32];
};

struct ExtUsbDev {
  bool     present;
  uint8_t  hubSlot;    // 0xff = directly on Terminus p2..p4, else 0..kMaxExtHubs-1
  uint8_t  parentPort; // port on parent hub
  uint8_t  addr;       // 8..15
  uint8_t  speed;      // 2=HS, 0=FS, 1=LS
  uint8_t  ttAddr;     // immediate HS hub addr for FS/LS split transaction
  uint8_t  ttPort;     // port on ttAddr
  uint8_t  mps0;
  uint8_t  devClass;
  uint8_t  ifClass;
  uint16_t vid;
  uint16_t pid;
  uint16_t bcdDevice;
  // Mass Storage BOT
  bool     isBot;
  uint8_t  botInEp;
  uint8_t  botOutEp;
  uint16_t botInMps;
  uint16_t botOutMps;
  uint8_t  botInTog;
  uint8_t  botOutTog;
  uint32_t cbwTag;
  uint32_t mscBlkBytes;
  uint64_t mscBlocks;
  void    *blkHandle;
  char     mfr[32];
  char     product[48];
  char     serial[32];
  // HID Boot Keyboard / Mouse
  uint8_t  kbdEp;
  uint16_t kbdMps;
  uint8_t  kbdTog;
  uint8_t  kbdLast[8];
  uint8_t  mouseEp;
  uint16_t mouseMps;
  uint8_t  mouseTog;
  bool     mouseBootOk;
  uint8_t  mouseLastBtn;
  uint32_t hidReports;
};

ExtHub    gExtHubs[kMaxExtHubs] = {};
ExtUsbDev gExtDevs[kMaxExtDevs] = {};
bool      gExtThreadStarted = false;
uint32_t  gExtRawTermPs[3] = {}; // cached Terminus p2..p4 status
uint8_t   gExtTermErr[3]   = {}; // last non-zero enum failure stage on Terminus p2..p4
uint32_t  gExtGen          = 0u; // incremented on any hub/leaf topology change

bool extCtrl8(uint8_t addr, uint8_t mps, uint8_t speed,
              uint8_t ttAddr, uint8_t ttPort,
              uint8_t bm, uint8_t req, uint16_t wval, uint16_t widx,
              uint8_t *buf, uint16_t len, uint16_t *actOut = nullptr) {
  uint8_t s[8] = {
    bm, req, static_cast<uint8_t>(wval), static_cast<uint8_t>(wval >> 8),
    static_cast<uint8_t>(widx), static_cast<uint8_t>(widx >> 8),
    static_cast<uint8_t>(len), static_cast<uint8_t>(len >> 8)
  };
  uint16_t act = 0u; uint32_t cc = 0u;
  int rc = ehciCtrlExLocked(addr, mps ? mps : 8u, speed, ttAddr, ttPort, s, buf, len, 400u, &act, &cc);
  if (actOut) *actOut = act;
  return rc == 0 && cc == 0u;
}

void readExtStrLocked(uint8_t addr, uint8_t mps, uint8_t speed, uint8_t ttAddr, uint8_t ttPort,
                      uint8_t idx, char *out, size_t cap) {
  if (!out || !cap) return;
  out[0] = '\0';
  if (!idx) return;
  uint8_t buf[128] = {}; uint16_t act = 0u;
  if (!extCtrl8(addr, mps, speed, ttAddr, ttPort, 0x80u, 0x06u, static_cast<uint16_t>(0x0300u | idx), 0x0409u, buf, sizeof(buf), &act)) return;
  if (act < 2u || buf[1] != 0x03u) return;
  uint8_t dl = (buf[0] < act) ? buf[0] : static_cast<uint8_t>(act);
  size_t pos = 0u;
  for (uint8_t o = 2u; o + 1u < dl && pos + 1u < cap; o += 2u) {
    if (buf[o + 1u] == 0u && buf[o] >= 0x20u && buf[o] <= 0x7eu) out[pos++] = static_cast<char>(buf[o]);
  }
  out[pos] = '\0';
}

void ehciExtFillListLocked(FireflyWlExtList *out) {
  memset(out, 0, sizeof(*out));
  out->gen = gExtGen;
  uint32_t c = 0u;
  for (uint32_t i = 0; i < kMaxExtHubs && c < FIREFLY_WL_MAX_EXT_ENTRIES; ++i) {
    const ExtHub &h = gExtHubs[i];
    if (!h.present) continue;
    FireflyWlExtEntry &e = out->entries[c++];
    e.present = 1u; e.is_hub = 1u; e.root_port = h.parentPort; e.hub_port = 0u;
    e.speed = h.speed; e.num_ports = h.nPorts; e.dev_class = 0x09u; e.if_class = 0x09u;
    e.vid = h.vid; e.pid = h.pid; e.bcd_device = h.bcdDevice; e.mps0 = h.mps0;
    strlcpy(e.manufacturer, h.mfr, sizeof(e.manufacturer));
    strlcpy(e.product, h.product, sizeof(e.product));
    strlcpy(e.serial, h.serial, sizeof(e.serial));
  }
  for (uint32_t i = 0; i < kMaxExtDevs && c < FIREFLY_WL_MAX_EXT_ENTRIES; ++i) {
    const ExtUsbDev &d = gExtDevs[i];
    if (!d.present) continue;
    FireflyWlExtEntry &e = out->entries[c++];
    e.present = 1u; e.is_hub = 0u;
    e.root_port = (d.hubSlot == 0xffu) ? d.parentPort : gExtHubs[d.hubSlot].parentPort;
    e.hub_port  = (d.hubSlot == 0xffu) ? 0u : d.parentPort;
    e.speed = d.speed; e.dev_class = d.devClass; e.if_class = d.ifClass;
    e.vid = d.vid; e.pid = d.pid; e.bcd_device = d.bcdDevice; e.mps0 = d.mps0;
    e.flags = static_cast<uint8_t>((d.isBot ? 1u : 0u) | (d.kbdEp ? 2u : 0u) | (d.mouseEp ? 4u : 0u));
    strlcpy(e.manufacturer, d.mfr, sizeof(e.manufacturer));
    strlcpy(e.product, d.product, sizeof(e.product));
    strlcpy(e.serial, d.serial, sizeof(e.serial));
  }
  out->count = c;
}

int ehciExtBulkXferLocked(ExtUsbDev &d, uint8_t epAddr, uint16_t mps,
                          uint8_t &tog, uint32_t bufOff, uint32_t len,
                          uint32_t timeoutMs, uint32_t *actualOut) {
  if (!gHighSpeed || !gEhci1 || !gDmaVirt || len > 32768u) return 22;
  const uint8_t epNum = epAddr & 0x0fu;
  const bool dirIn = (epAddr & 0x80u) != 0u;
  if (mps == 0u) mps = (d.speed == 2u) ? 512u : 64u;
  auto *qh = reinterpret_cast<EhciQh *>(gDmaVirt + kOffEhciQhWork);
  auto *q0 = reinterpret_cast<EhciQtd *>(gDmaVirt + kOffEhciQtd0);
  auto *q1 = reinterpret_cast<EhciQtd *>(gDmaVirt + kOffEhciQtd1);

  // Split len across up to 2 qTDs (each max 16 KiB <= 4 page crossings; 16 KiB is even packet count for all MPS)
  const uint32_t l0 = (len > 16384u) ? 16384u : len;
  const uint32_t l1 = len - l0;
  const uint32_t dt = tog ? (1u << 31) : 0u;
  const uint32_t dirBit = dirIn ? (1u << 8) : 0u;
  q0->nextQtd    = (l1 > 0u) ? (gDmaPhysBase + kOffEhciQtd1) : 1u;
  q0->altNextQtd = 1u;
  q0->token      = dt | (l0 << 16) | (3u << 10) | dirBit | 0x80u;
  ehciFillQtdBufs(q0, gDmaPhysBase + bufOff, l0);
  EhciQtd *qLast = q0;
  if (l1 > 0u) {
    q1->nextQtd    = 1u;
    q1->altNextQtd = 1u;
    q1->token      = dt | (l1 << 16) | (3u << 10) | dirBit | 0x80u;
    ehciFillQtdBufs(q1, gDmaPhysBase + bufOff + l0, l1);
    qLast = q1;
  }
  if (len > 0u) dmaCleanInv(gDmaVirt + bufOff, len);
  qh->horizLink  = (gDmaPhysBase + kOffEhciQhHead) | 2u;
  qh->epChar     = (static_cast<uint32_t>(mps) << 16) | (1u << 14) |
                   (static_cast<uint32_t>(d.speed & 3u) << 12) |
                   (static_cast<uint32_t>(epNum) << 8) | (d.addr & 0x7fu);
  qh->epCap      = (1u << 30) | ((d.speed != 2u) ? ((static_cast<uint32_t>(d.ttPort) << 23) | (static_cast<uint32_t>(d.ttAddr) << 16)) : 0u);
  qh->currQtd    = 0u;
  qh->nextQtd    = gDmaPhysBase + kOffEhciQtd0;
  qh->altNextQtd = 1u;
  qh->token      = 0u;

  ehciRunQhLocked(qh, qLast, timeoutMs);
  dmaCleanInv(q0, sizeof(EhciQtd));
  if (l1 > 0u) dmaCleanInv(q1, sizeof(EhciQtd));
  const bool retired0 = ((q0->token & 0x80u) == 0u);
  const bool retiredLast = ((qLast->token & 0x80u) == 0u);
  const uint32_t rem0 = (q0->token >> 16) & 0x7fffu;
  const uint32_t rem1 = (l1 > 0u) ? ((q1->token >> 16) & 0x7fffu) : 0u;
  const uint32_t act0 = (retired0 && rem0 <= l0) ? (l0 - rem0) : 0u;
  const uint32_t act1 = (l1 > 0u && retiredLast && rem1 <= l1) ? (l1 - rem1) : 0u;
  const uint32_t actual = act0 + act1;
  const bool shortOk = (l1 > 0u && retired0 && !retiredLast && (q0->token & 0xfcu) == 0u && act0 < l0);
  if (retiredLast || shortOk || (retired0 && act0 > 0u)) {
    tog = static_cast<uint8_t>((qh->token >> 31) & 1u);
  }
  if (dirIn && actual > 0u) dmaCleanInv(gDmaVirt + bufOff, actual);
  if (actualOut) *actualOut = actual;
  if ((retiredLast && (qLast->token & 0xfcu) == 0u) || shortOk) return 0;
  if (!retiredLast && (qLast->token & 0x7cu) == 0u) return 35;
  return 5;
}

bool ehciExtBotCmdLocked(ExtUsbDev &d, const uint8_t *cdb, uint8_t cdbLen,
                         void *data, uint32_t dataLen, bool dirIn) {
  if (!d.isBot || !d.botInEp || !d.botOutEp || dataLen > 32768u) return false;
  uint8_t *cbw = gDmaVirt + kOffEhciExtCbw;
  memset(cbw, 0, 32u);
  const uint32_t sig = 0x43425355u, tag = ++d.cbwTag;
  memcpy(cbw + 0, &sig, 4);
  memcpy(cbw + 4, &tag, 4);
  memcpy(cbw + 8, &dataLen, 4);
  cbw[12] = dirIn ? 0x80u : 0x00u;
  cbw[14] = cdbLen;
  memcpy(cbw + 15, cdb, cdbLen);
  uint32_t act = 0u;
  if (ehciExtBulkXferLocked(d, d.botOutEp, d.botOutMps, d.botOutTog, kOffEhciExtCbw, 31u, 1500u, &act) != 0) {
    return false;
  }
  if (dataLen > 0u) {
    uint8_t *db = gDmaVirt + kOffEhciExtBuf;
    if (!dirIn && data) memcpy(db, data, dataLen);
    uint8_t ep = dirIn ? d.botInEp : d.botOutEp;
    uint16_t mps = dirIn ? d.botInMps : d.botOutMps;
    uint8_t &tog = dirIn ? d.botInTog : d.botOutTog;
    if (ehciExtBulkXferLocked(d, ep, mps, tog, kOffEhciExtBuf, dataLen, 2500u, &act) != 0) return false;
    if (dirIn && data) memcpy(data, db, dataLen);
  }
  memset(gDmaVirt + kOffEhciExtCsw, 0, 32u);
  if (ehciExtBulkXferLocked(d, d.botInEp, d.botInMps, d.botInTog, kOffEhciExtCsw, 13u, 1500u, &act) != 0) {
    return false;
  }
  uint32_t cswSig = 0u;
  memcpy(&cswSig, gDmaVirt + kOffEhciExtCsw, 4);
  return cswSig == 0x53425355u && gDmaVirt[kOffEhciExtCsw + 12u] == 0u;
}

int ehciExtBlockIo(void *ctx, uint64_t lba, uint32_t count, void *buf, bool isWrite) {
  uintptr_t slot = reinterpret_cast<uintptr_t>(ctx);
  if (!gMutex || !buf || !count || slot >= kMaxExtDevs) return -1;
  IOLockLock(gMutex);
  ExtUsbDev &d = gExtDevs[slot];
  if (!gHighSpeed || !d.present || !d.isBot || !d.mscBlocks || !d.mscBlkBytes ||
      lba >= d.mscBlocks || count > d.mscBlocks - lba || lba > 0xffffffffULL) {
    IOLockUnlock(gMutex);
    return -1;
  }
  uint8_t *p = static_cast<uint8_t *>(buf);
  while (count > 0u) {
    const uint32_t maxSec = 32768u / d.mscBlkBytes;
    const uint32_t step = (count > maxSec) ? maxSec : count;
    const uint32_t bytes = step * d.mscBlkBytes;
    const uint32_t lba32 = static_cast<uint32_t>(lba);
    uint8_t cdb[10] = {
      static_cast<uint8_t>(isWrite ? 0x2au : 0x28u), 0u,
      static_cast<uint8_t>(lba32 >> 24), static_cast<uint8_t>(lba32 >> 16),
      static_cast<uint8_t>(lba32 >> 8),  static_cast<uint8_t>(lba32),
      0u, static_cast<uint8_t>(step >> 8), static_cast<uint8_t>(step), 0u
    };
    if (!ehciExtBotCmdLocked(d, cdb, 10u, p, bytes, !isWrite)) {
      IOLockUnlock(gMutex);
      return -1;
    }
    lba += step; p += bytes; count -= step;
  }
  IOLockUnlock(gMutex);
  return 0;
}

// Polls FS/LS Split Interrupt IN (releasing gMutex across IOSleep(1..2) for zero Wi-Fi/BT jitter) or HS Interrupt IN.
bool ehciExtIntInLocked(ExtUsbDev &d, uint8_t epAddr, uint16_t mps,
                        uint8_t &tog, uint8_t *out, uint8_t wantLen, uint8_t *actOut) {
  if (actOut) *actOut = 0u;
  if (!gHighSpeed || !gEhci1 || !gDmaVirt || wantLen == 0u || wantLen > 64u) return false;
  if (d.speed != 2u) {
    ehciEnsurePeriodicLocked();
    auto *fl = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffEhciPeriodic);
    const uint32_t fr = (rd32(gEhci1, gEhciOp + 0x0cu) >> 3) & 1023u;
    const uint32_t slot = (fr + 1u) & 1023u;
    if (fl[slot] != 1u) return false; // yield cleanly to active SCO iTD
    auto *qh = reinterpret_cast<EhciQh *>(gDmaVirt + kOffEhciExtIntQh);
    auto *td = reinterpret_cast<EhciQtd *>(gDmaVirt + kOffEhciExtIntTd);
    memset(gDmaVirt + kOffEhciExtHid, 0, 64u);
    dmaCleanInv(gDmaVirt + kOffEhciExtHid, 64u);
    td->nextQtd = 1u; td->altNextQtd = 1u;
    td->token = (tog ? (1u << 31) : 0u) | (static_cast<uint32_t>(wantLen) << 16) | (3u << 10) | (1u << 8) | 0x80u;
    ehciFillQtdBufs(td, gDmaPhysBase + kOffEhciExtHid, wantLen);
    qh->horizLink = 1u;
    qh->epChar = (static_cast<uint32_t>(mps ? mps : 8u) << 16) | (1u << 14) |
                 (static_cast<uint32_t>(d.speed & 3u) << 12) |
                 (static_cast<uint32_t>(epAddr & 0x0fu) << 8) | (d.addr & 0x7fu);
    // EHCI 1.0 §4.12 Split Interrupt IN: S-mask=0x01 (uF0), C-mask=0x1c (uF2..4)
    qh->epCap = (1u << 30) | (static_cast<uint32_t>(d.ttPort) << 23) | (static_cast<uint32_t>(d.ttAddr) << 16) |
                (0x1cu << 8) | 0x01u;
    qh->currQtd = 0u; qh->nextQtd = gDmaPhysBase + kOffEhciExtIntTd; qh->altNextQtd = 1u; qh->token = 0u;
    dmaCleanInv(td, sizeof(EhciQtd));
    dmaCleanInv(qh, sizeof(EhciQh));
    const uint32_t cmd = rd32(gEhci1, gEhciOp + 0x00u);
    const bool turnedOnPse = ((cmd & (1u << 4)) == 0u);
    if (turnedOnPse) wr32(gEhci1, gEhciOp + 0x00u, cmd | (1u << 4));
    fl[slot] = (gDmaPhysBase + kOffEhciExtIntQh) | 2u;
    dmaCleanInv(const_cast<uint32_t *>(&fl[slot]), 4u);
    IOLockUnlock(gMutex);
    bool done = false;
    for (int i = 0; i < 4; ++i) {
      IOSleep(1);
      dmaCleanInv(td, sizeof(EhciQtd));
      if ((td->token & 0x80u) == 0u) { done = true; break; }
    }
    IOLockLock(gMutex);
    if (!gHighSpeed || !gEhci1) return false;
    if (fl[slot] == ((gDmaPhysBase + kOffEhciExtIntQh) | 2u)) {
      fl[slot] = 1u;
      dmaCleanInv(const_cast<uint32_t *>(&fl[slot]), 4u);
    }
    if (turnedOnPse && gScoAlt == 0u) wr32(gEhci1, gEhciOp + 0x00u, rd32(gEhci1, gEhciOp + 0x00u) & ~(1u << 4));
    if (!done) return false;
    dmaCleanInv(qh, sizeof(EhciQh));
    tog = static_cast<uint8_t>((qh->token >> 31) & 1u);
    if ((td->token & 0xfcu) != 0u) return false;
    uint32_t rem = (td->token >> 16) & 0x7fffu;
    uint8_t act = (rem <= wantLen) ? static_cast<uint8_t>(wantLen - rem) : 0u;
    if (act > 0u) { dmaCleanInv(gDmaVirt + kOffEhciExtHid, act); memcpy(out, gDmaVirt + kOffEhciExtHid, act); }
    if (actOut) *actOut = act;
    return act > 0u;
  }
  uint32_t act = 0u;
  int rc = ehciExtBulkXferLocked(d, epAddr, mps, tog, kOffEhciExtHid, wantLen, 4u, &act);
  if (rc == 0 && act > 0u) {
    uint8_t n = (act > wantLen) ? wantLen : static_cast<uint8_t>(act);
    memcpy(out, gDmaVirt + kOffEhciExtHid, n);
    if (actOut) *actOut = n;
    return true;
  }
  return false;
}

void ehciExtPollHidLocked(ExtUsbDev &d) {
  if (d.kbdEp) {
    uint8_t raw[64] = {}, act = 0u;
    uint8_t rlen = (d.kbdMps > 64u) ? 64u : static_cast<uint8_t>(d.kbdMps ? d.kbdMps : 8u);
    if (ehciExtIntInLocked(d, d.kbdEp, d.kbdMps, d.kbdTog, raw, rlen, &act) &&
        act >= 8u && memcmp(raw, d.kbdLast, 8) != 0) {
      memcpy(d.kbdLast, raw, 8);
      uint8_t rep[9]; rep[0] = 1u; memcpy(rep + 1, raw, 8);
      firefly_hid_inject_report(rep, sizeof(rep));
      ++d.hidReports;
    }
  }
  if (d.mouseEp) {
    uint8_t raw[64] = {}, act = 0u;
    uint8_t rlen = (d.mouseMps > 64u) ? 64u : static_cast<uint8_t>(d.mouseMps ? d.mouseMps : 8u);
    if (ehciExtIntInLocked(d, d.mouseEp, d.mouseMps, d.mouseTog, raw, rlen, &act) && act >= 3u) {
      uint8_t btns = 0u, dx = 0u, dy = 0u, wh = 0u;
      if (act == 7u && raw[0] == 0x01u) {
        btns = static_cast<uint8_t>(raw[1] & 0x07u);
        int16_t dx12 = static_cast<int16_t>(raw[2] | ((raw[3] & 0x0fu) << 8));
        if (dx12 & 0x0800) dx12 = static_cast<int16_t>(dx12 | 0xf000);
        int16_t dy12 = static_cast<int16_t>((raw[3] >> 4) | (raw[4] << 4));
        if (dy12 & 0x0800) dy12 = static_cast<int16_t>(dy12 | 0xf000);
        if (dx12 > 127) dx12 = 127; else if (dx12 < -127) dx12 = -127;
        if (dy12 > 127) dy12 = 127; else if (dy12 < -127) dy12 = -127;
        dx = static_cast<uint8_t>(static_cast<int8_t>(dx12));
        dy = static_cast<uint8_t>(static_cast<int8_t>(dy12));
        wh = raw[5];
      } else if (!d.mouseBootOk && act >= 5u && raw[0] >= 1u && raw[0] <= 4u) {
        btns = static_cast<uint8_t>(raw[1] & 0x07u); dx = raw[2]; dy = raw[3]; wh = raw[4];
      } else {
        btns = static_cast<uint8_t>(raw[0] & 0x07u); dx = raw[1]; dy = raw[2]; wh = (act >= 4u) ? raw[3] : 0u;
      }
      if (btns != d.mouseLastBtn || dx != 0u || dy != 0u || wh != 0u) {
        d.mouseLastBtn = btns;
        uint8_t rep[5] = { 2u, btns, dx, dy, wh };
        firefly_hid_inject_report(rep, sizeof(rep));
        ++d.hidReports;
      }
    }
  }
}

void ehciExtEnumLeafLocked(uint32_t slot, uint8_t hubSlot, uint8_t port,
                           uint8_t speed, uint8_t ttAddr, uint8_t ttPort,
                           uint8_t mps0, const uint8_t d18[18]) {
  ExtUsbDev &d = gExtDevs[slot];
  memset(&d, 0, sizeof(d));
  d.present    = true;
  d.hubSlot    = hubSlot;
  d.parentPort = port;
  d.addr       = static_cast<uint8_t>(8u + slot);
  d.speed      = speed;
  d.ttAddr     = ttAddr;
  d.ttPort     = ttPort;
  d.mps0       = mps0 ? mps0 : 8u;
  d.devClass   = d18[4];
  d.vid        = static_cast<uint16_t>(d18[8] | (d18[9] << 8));
  d.pid        = static_cast<uint16_t>(d18[10] | (d18[11] << 8));
  d.bcdDevice  = static_cast<uint16_t>(d18[12] | (d18[13] << 8));
  readExtStrLocked(d.addr, d.mps0, d.speed, d.ttAddr, d.ttPort, d18[14], d.mfr, sizeof(d.mfr));
  readExtStrLocked(d.addr, d.mps0, d.speed, d.ttAddr, d.ttPort, d18[15], d.product, sizeof(d.product));
  readExtStrLocked(d.addr, d.mps0, d.speed, d.ttAddr, d.ttPort, d18[16], d.serial, sizeof(d.serial));

  uint8_t cfg[512] = {};
  uint16_t act = 0u;
  if (extCtrl8(d.addr, d.mps0, d.speed, d.ttAddr, d.ttPort, 0x80u, 0x06u, 0x0200u, 0u, cfg, 9u, &act) && act >= 9u) {
    uint16_t tot = static_cast<uint16_t>(cfg[2] | (cfg[3] << 8));
    if (tot > sizeof(cfg)) tot = sizeof(cfg);
    if (extCtrl8(d.addr, d.mps0, d.speed, d.ttAddr, d.ttPort, 0x80u, 0x06u, 0x0200u, 0u, cfg, tot, &act) && act >= 9u) {
      tot = act;
      uint8_t cfgVal = cfg[5] ? cfg[5] : 1u;
      bool inBot = false, foundBot = false;
      uint8_t curHidProto = 0u, curIf = 0u, kbdIf = 0xffu, mouseIf = 0xffu;
      for (uint16_t o = 0; o + 2 <= tot; ) {
        uint8_t bl = cfg[o], bt = cfg[o + 1];
        if (bl < 2 || o + bl > tot) break;
        if (bt == 0x04u && bl >= 9) {
          if (!d.ifClass) d.ifClass = cfg[o + 5];
          curIf = cfg[o + 2];
          inBot = (!foundBot && cfg[o + 5] == 0x08u && cfg[o + 6] == 0x06u && cfg[o + 7] == 0x50u);
          curHidProto = (cfg[o + 5] == 0x03u && (cfg[o + 7] == 0x01u || cfg[o + 7] == 0x02u)) ? cfg[o + 7] : 0u;
        } else if (bt == 0x05u && bl >= 7) {
          uint8_t ea = cfg[o + 2], attr = cfg[o + 3] & 3u;
          uint16_t mps = static_cast<uint16_t>(cfg[o + 4] | (cfg[o + 5] << 8));
          if (inBot && attr == 2u) {
            if ((ea & 0x80u) != 0u) { if (!d.botInEp) { d.botInEp = ea; d.botInMps = mps ? mps : 512u; } }
            else { if (!d.botOutEp) { d.botOutEp = ea; d.botOutMps = mps ? mps : 512u; } }
            if (d.botInEp && d.botOutEp) foundBot = true;
          } else if (curHidProto != 0u && attr == 3u && (ea & 0x80u) != 0u) {
            if (curHidProto == 1u && !d.kbdEp) { d.kbdEp = ea; d.kbdMps = mps ? mps : 8u; kbdIf = curIf; }
            else if (curHidProto == 2u && !d.mouseEp) { d.mouseEp = ea; d.mouseMps = mps ? mps : 8u; mouseIf = curIf; }
            curHidProto = 0u;
          }
        }
        o += bl;
      }
      if (foundBot || d.kbdEp || d.mouseEp) {
        (void)extCtrl8(d.addr, d.mps0, d.speed, d.ttAddr, d.ttPort, 0x00u, 0x09u, cfgVal, 0u, nullptr, 0u);
        IOSleep(15);
      }
      if (foundBot) {
        d.isBot = true;
        uint8_t buf[36] = {};
        uint8_t cdb[10] = {};
        cdb[0] = 0x12u; cdb[4] = 36u;
        if (!d.product[0] && ehciExtBotCmdLocked(d, cdb, 6u, buf, 36u, true)) {
          memcpy(d.product, buf + 16, 16); d.product[16] = 0;
          for (int k = 15; k >= 0 && (d.product[k] == ' ' || d.product[k] == 0); --k) d.product[k] = 0;
        }
        cdb[0] = 0x00u; cdb[4] = 0u;
        for (int r = 0; r < 6; ++r) {
          if (ehciExtBotCmdLocked(d, cdb, 6u, nullptr, 0u, false)) break;
          uint8_t sc[6] = {}; sc[0] = 0x03u; sc[4] = 18u;
          (void)ehciExtBotCmdLocked(d, sc, 6u, buf, 18u, true);
          IOSleep(25);
        }
        cdb[0] = 0x25u; cdb[4] = 0u;
        if (ehciExtBotCmdLocked(d, cdb, 10u, buf, 8u, true)) {
          uint32_t lastLba = (static_cast<uint32_t>(buf[0]) << 24) | (static_cast<uint32_t>(buf[1]) << 16) |
                             (static_cast<uint32_t>(buf[2]) << 8) | static_cast<uint32_t>(buf[3]);
          uint32_t blkSz = (static_cast<uint32_t>(buf[4]) << 24) | (static_cast<uint32_t>(buf[5]) << 16) |
                           (static_cast<uint32_t>(buf[6]) << 8) | static_cast<uint32_t>(buf[7]);
          if (blkSz >= 512u && blkSz <= 4096u) {
            d.mscBlkBytes = blkSz;
            d.mscBlocks = static_cast<uint64_t>(lastLba) + 1ULL;
          }
        }
      }
      if (d.kbdEp && kbdIf != 0xffu) {
        (void)extCtrl8(d.addr, d.mps0, d.speed, d.ttAddr, d.ttPort, 0x21u, 0x0bu, 0u, kbdIf, nullptr, 0u);
        (void)extCtrl8(d.addr, d.mps0, d.speed, d.ttAddr, d.ttPort, 0x21u, 0x0au, 0u, kbdIf, nullptr, 0u);
      }
      if (d.mouseEp && mouseIf != 0xffu) {
        d.mouseBootOk = extCtrl8(d.addr, d.mps0, d.speed, d.ttAddr, d.ttPort, 0x21u, 0x0bu, 0u, mouseIf, nullptr, 0u);
        (void)extCtrl8(d.addr, d.mps0, d.speed, d.ttAddr, d.ttPort, 0x21u, 0x0au, 0u, mouseIf, nullptr, 0u);
      }
    }
  }
  printf(kExtStrDevLog,
         d.addr, (hubSlot == 0xffu) ? 2u : gExtHubs[hubSlot].addr, port, d.speed,
         d.vid, d.pid, d.devClass, d.ifClass, d.isBot ? 1 : 0,
         static_cast<unsigned long long>(d.mscBlocks), d.kbdEp, d.mouseEp);
}

int findFreeExtDevSlotLocked() {
  for (uint32_t i = 0; i < kMaxExtDevs; ++i) {
    if (!gExtDevs[i].present) return static_cast<int>(i);
  }
  return -1;
}

int findExtDevSlotLocked(uint8_t hubSlot, uint8_t port) {
  for (uint32_t i = 0; i < kMaxExtDevs; ++i) {
    if (gExtDevs[i].present && gExtDevs[i].hubSlot == hubSlot && gExtDevs[i].parentPort == port) {
      return static_cast<int>(i);
    }
  }
  return -1;
}

void ehciExtDetachSlotLocked(uint32_t idx, void **toDetachH, uint32_t &detachCnt) {
  if (gExtDevs[idx].present) ++gExtGen;
  if (gExtDevs[idx].blkHandle) {
    toDetachH[detachCnt++] = gExtDevs[idx].blkHandle;
    gExtDevs[idx].blkHandle = nullptr;
  }
  gExtDevs[idx].present = false;
}

struct ExtAttachQueue {
  uint32_t cnt;
  uint32_t slot[kMaxExtDevs];
  uint32_t blk[kMaxExtDevs];
  uint64_t blks[kMaxExtDevs];
  char     name[kMaxExtDevs][24];
};

// Shared reset+enumerate path for both onboard Terminus Hub (hubSlot=0xff, addr=2) and nested Hub (addr=5..7).
void ehciExtScanPortLocked(uint8_t hubSlot, uint8_t hubAddr, uint8_t hubMps, uint8_t hubSpd,
                           uint8_t hubTtA, uint8_t hubTtP, uint8_t port,
                           ExtAttachQueue &aq, void **toDetachH, uint32_t &detachCnt) {
  uint8_t pst[4] = {};
  if (!extCtrl8(hubAddr, hubMps, hubSpd, hubTtA, hubTtP, 0xa3u, 0x00u, 0u, port, pst, 4u)) {
    if (hubSlot == 0xffu) gExtTermErr[port - 2u] = 1u;
    return;
  }
  uint16_t st = static_cast<uint16_t>(pst[0] | (pst[1] << 8));
  uint16_t ch = static_cast<uint16_t>(pst[2] | (pst[3] << 8));
  if (hubSlot == 0xffu) gExtRawTermPs[port - 2u] = st;
  if (ch & 1u) (void)extCtrl8(hubAddr, hubMps, hubSpd, hubTtA, hubTtP, 0x23u, 0x01u, 16u, port, nullptr, 0u);
  const bool conn = (st & 1u) != 0u;
  const bool isTerm = (hubSlot == 0xffu);
  const uint8_t hi = isTerm ? static_cast<uint8_t>(port - 2u) : 0u;
  const int leaf = findExtDevSlotLocked(hubSlot, port);
  if (conn && (!isTerm || !gExtHubs[hi].present) && leaf < 0) {
    uint8_t err = 2u;
    if (extCtrl8(hubAddr, hubMps, hubSpd, hubTtA, hubTtP, 0x23u, 0x03u, 4u, port, nullptr, 0u)) {
      IOSleep(60);
      (void)extCtrl8(hubAddr, hubMps, hubSpd, hubTtA, hubTtP, 0x23u, 0x01u, 20u, port, nullptr, 0u);
      IOSleep(25);
      err = 3u;
      if (extCtrl8(hubAddr, hubMps, hubSpd, hubTtA, hubTtP, 0xa3u, 0x00u, 0u, port, pst, 4u) && ((pst[0] & 3u) == 3u)) {
        st = static_cast<uint16_t>(pst[0] | (pst[1] << 8));
        if (isTerm) gExtRawTermPs[hi] = st;
        const uint8_t spd = (st & 0x0400u) ? 2u : ((st & 0x0200u) ? 1u : 0u);
        const uint8_t ttA = (spd == 2u) ? 0u : ((hubSpd == 2u) ? hubAddr : 2u);
        const uint8_t ttP = (spd == 2u) ? 0u : ((hubSpd == 2u) ? port : gExtHubs[hubSlot].parentPort);
        uint8_t d18[18] = {}; uint16_t act = 0u;
        err = 4u;
        if (extCtrl8(0u, (spd == 1u) ? 8u : 64u, spd, ttA, ttP, 0x80u, 0x06u, 0x0100u, 0u, d18, 8u, &act) && act >= 8u) {
          const uint8_t mps0 = d18[7] ? d18[7] : 8u;
          err = 5u;
          if (isTerm && d18[4] == 0x09u) {
            const uint8_t hAddr = static_cast<uint8_t>(5u + hi);
            if (extCtrl8(0u, mps0, spd, ttA, ttP, 0x00u, 0x05u, hAddr, 0u, nullptr, 0u)) {
              IOSleep(15);
              err = 6u;
              if (extCtrl8(hAddr, mps0, spd, ttA, ttP, 0x80u, 0x06u, 0x0100u, 0u, d18, 18u, &act) && act >= 18u) {
                (void)extCtrl8(hAddr, mps0, spd, ttA, ttP, 0x00u, 0x09u, 1u, 0u, nullptr, 0u);
                uint8_t hd[9] = {}; uint8_t np = 4u;
                if (extCtrl8(hAddr, mps0, spd, ttA, ttP, 0xa0u, 0x06u, 0x2900u, 0u, hd, 9u, &act) && act >= 3u && hd[2] > 0u) {
                  np = (hd[2] > 7u) ? 7u : hd[2];
                }
                for (uint8_t hp = 1u; hp <= np; ++hp) {
                  (void)extCtrl8(hAddr, mps0, spd, ttA, ttP, 0x23u, 0x03u, 8u, hp, nullptr, 0u);
                }
                IOSleep(120);
                ExtHub &h = gExtHubs[hi];
                memset(&h, 0, sizeof(h));
                h.present = true; h.parentPort = port; h.addr = hAddr; h.speed = spd;
                h.mps0 = mps0; h.nPorts = np;
                h.vid = static_cast<uint16_t>(d18[8] | (d18[9] << 8));
                h.pid = static_cast<uint16_t>(d18[10] | (d18[11] << 8));
                h.bcdDevice = static_cast<uint16_t>(d18[12] | (d18[13] << 8));
                readExtStrLocked(hAddr, mps0, spd, ttA, ttP, d18[14], h.mfr, sizeof(h.mfr));
                readExtStrLocked(hAddr, mps0, spd, ttA, ttP, d18[15], h.product, sizeof(h.product));
                readExtStrLocked(hAddr, mps0, spd, ttA, ttP, d18[16], h.serial, sizeof(h.serial));
                ++gExtGen;
                err = 0u;
                printf(kExtStrHubLog, port, h.vid, h.pid, hAddr, spd, np);
              }
            }
          } else {
            const int sl = findFreeExtDevSlotLocked();
            if (sl >= 0) {
              const uint8_t lAddr = static_cast<uint8_t>(8u + sl);
              if (extCtrl8(0u, mps0, spd, ttA, ttP, 0x00u, 0x05u, lAddr, 0u, nullptr, 0u)) {
                IOSleep(15);
                err = 6u;
                if (extCtrl8(lAddr, mps0, spd, ttA, ttP, 0x80u, 0x06u, 0x0100u, 0u, d18, 18u, &act) && act >= 18u) {
                  ehciExtEnumLeafLocked(static_cast<uint32_t>(sl), hubSlot, port, spd, ttA, ttP, mps0, d18);
                  ++gExtGen;
                  err = 0u;
                  if (gExtDevs[sl].isBot && gExtDevs[sl].mscBlocks > 0u) {
                    const uint32_t idx = aq.cnt++;
                    aq.slot[idx] = static_cast<uint32_t>(sl);
                    aq.blk[idx] = gExtDevs[sl].mscBlkBytes;
                    aq.blks[idx] = gExtDevs[sl].mscBlocks;
                    strlcpy(aq.name[idx], gExtDevs[sl].product[0] ? gExtDevs[sl].product : kExtStrStor, sizeof(aq.name[0]));
                  }
                }
              }
            }
          }
        }
      }
    }
    if (isTerm) gExtTermErr[hi] = err;
  } else if (!conn) {
    if (isTerm) {
      gExtTermErr[hi] = 0u;
      if (gExtHubs[hi].present) {
        gExtHubs[hi].present = false;
        ++gExtGen;
        for (uint32_t i = 0; i < kMaxExtDevs; ++i) {
          if (gExtDevs[i].present && gExtDevs[i].hubSlot == hi) ehciExtDetachSlotLocked(i, toDetachH, detachCnt);
        }
      }
    }
    if (leaf >= 0) ehciExtDetachSlotLocked(static_cast<uint32_t>(leaf), toDetachH, detachCnt);
  }
}

void ehci1ExtThreadMain(void *, wait_result_t) {
  IOSleep(1000);
  uint32_t scanMs = 2000u;
  for (;;) {
    bool anyHid = false;
    bool scanNow = (scanMs >= 2000u);
    if (scanNow) scanMs = 0u;
    void *toDetachH[kMaxExtDevs] = {};
    uint32_t detachCnt = 0u;
    ExtAttachQueue aq = {};

    if (!gMutex) { IOSleep(250); continue; }
    IOLockLock(gMutex);
    if (!gHighSpeed || !gEhci1) {
      for (uint32_t i = 0; i < kMaxExtDevs; ++i) ehciExtDetachSlotLocked(i, toDetachH, detachCnt);
      for (uint32_t i = 0; i < kMaxExtHubs; ++i) gExtHubs[i].present = false;
      IOLockUnlock(gMutex);
      for (uint32_t i = 0; i < detachCnt; ++i) firefly_ext_block_detach(toDetachH[i]);
      IOSleep(500);
      continue;
    }

    if (scanNow) {
      for (uint8_t p = 2u; p <= 4u; ++p) {
        ehciExtScanPortLocked(0xffu, 2u, 64u, 2u, 0u, 0u, p, aq, toDetachH, detachCnt);
      }
      for (uint32_t hi = 0; hi < kMaxExtHubs; ++hi) {
        if (!gExtHubs[hi].present) continue;
        ExtHub &h = gExtHubs[hi];
        const uint8_t hTtA = (h.speed == 2u) ? 0u : 2u;
        const uint8_t hTtP = (h.speed == 2u) ? 0u : h.parentPort;
        for (uint8_t dp = 1u; dp <= h.nPorts; ++dp) {
          ehciExtScanPortLocked(static_cast<uint8_t>(hi), h.addr, h.mps0, h.speed, hTtA, hTtP, dp, aq, toDetachH, detachCnt);
        }
      }
    }

    for (uint32_t i = 0; i < kMaxExtDevs; ++i) {
      if (gExtDevs[i].present && (gExtDevs[i].kbdEp || gExtDevs[i].mouseEp)) {
        anyHid = true;
        ehciExtPollHidLocked(gExtDevs[i]);
      }
    }
    IOLockUnlock(gMutex);

    for (uint32_t i = 0; i < detachCnt; ++i) firefly_ext_block_detach(toDetachH[i]);
    for (uint32_t i = 0; i < aq.cnt; ++i) {
      void *bh = firefly_ext_block_attach(aq.name[i], aq.blk[i], aq.blks[i], true, true,
                                          ehciExtBlockIo, reinterpret_cast<void *>(static_cast<uintptr_t>(aq.slot[i])));
      IOLockLock(gMutex);
      if (gExtDevs[aq.slot[i]].present && !gExtDevs[aq.slot[i]].blkHandle) {
        gExtDevs[aq.slot[i]].blkHandle = bh;
        bh = nullptr;
      }
      IOLockUnlock(gMutex);
      if (bh) firefly_ext_block_detach(bh);
    }
    const uint32_t dt = anyHid ? 16u : 250u;
    IOSleep(dt);
    scanMs += dt;
  }
}

void ehciStartExtThreadIfNeeded() {
  if (__atomic_exchange_n(&gExtThreadStarted, true, __ATOMIC_ACQ_REL)) return;
  thread_t t = nullptr;
  if (kernel_thread_start(ehci1ExtThreadMain, nullptr, &t) == KERN_SUCCESS && t) {
    thread_deallocate(t);
  }
}

__attribute__((noinline)) int ehciScoXferLocked(FireflyWlScoXferReq *req) {
  if (!req || req->len > 64u || (req->ep != 0x03u && req->ep != 0x83u)) return 22;
  if (!gHighSpeed || !gEhci1 || !gScoPeriodicInit || gScoAlt == 0u) return 6;
  const uint8_t addr = req->addr ? req->addr : (gInfo.usb_addr ? gInfo.usb_addr : kDefaultDevAddr);
  const bool dirIn = (req->ep & 0x80u) != 0u;
  const uint16_t altMps = kScoAltMps[gScoAlt];
  const uint16_t mps = req->mps ? req->mps : altMps;
  const uint16_t len = (req->len <= mps) ? req->len : mps;
  const uint32_t timeoutMs = (req->timeout_ms > 0u && req->timeout_ms <= 50u) ? req->timeout_ms : 12u;

  uint8_t *buf = gDmaVirt + kOffEhciScoBuf;
  if (!dirIn && len > 0u) memcpy(buf, req->data, len);
  else if (len > 0u) memset(buf, 0, len);
  dmaCleanInv(buf, 64u);

  const uint32_t bufPhys = gDmaPhysBase + kOffEhciScoBuf;
  auto *itd = reinterpret_cast<EhciItd *>(gDmaVirt + kOffEhciItd);
  memset(itd, 0, sizeof(EhciItd));
  itd->nextLink   = 1u;
  itd->tx[0]      = (1u << 31) | (static_cast<uint32_t>(len) << 16); // Active, PG=0, Offset=0
  itd->bufPage[0] = (bufPhys & ~0xfffu) | (3u << 8) | (static_cast<uint32_t>(addr) & 0x7fu);
  itd->bufPage[1] = ((bufPhys + 0x1000u) & ~0xfffu) | (dirIn ? (1u << 11) : 0u) | (static_cast<uint32_t>(mps) & 0x7ffu);
  itd->bufPage[2] = ((bufPhys + 0x2000u) & ~0xfffu) | 1u; // Mult=1
  dmaCleanInv(itd, sizeof(EhciItd));

  // Ensure Periodic Schedule is enabled and insert single 1 ms iTD two frames ahead.
  uint32_t cmd = rd32(gEhci1, gEhciOp + 0x00u);
  if ((cmd & (1u << 4)) == 0u) wr32(gEhci1, gEhciOp + 0x00u, cmd | (1u << 4));
  const uint32_t fr = (rd32(gEhci1, gEhciOp + 0x0cu) >> 3) & 1023u;
  const uint32_t slot = (fr + 2u) & 1023u;
  auto *fl = reinterpret_cast<volatile uint32_t *>(gDmaVirt + kOffEhciPeriodic);
  fl[slot] = gDmaPhysBase + kOffEhciItd; // typ=00 -> iTD
  dmaCleanInv(const_cast<uint32_t *>(&fl[slot]), 4u);

  bool done = false;
  const uint32_t polls = timeoutMs * 20u;
  for (uint32_t i = 0; i < polls; ++i) {
    IODelay(50);
    dmaCleanInv(itd, sizeof(EhciItd));
    if ((itd->tx[0] & (1u << 31)) == 0u) {
      done = true;
      break;
    }
  }
  fl[slot] = 1u;
  dmaCleanInv(const_cast<uint32_t *>(&fl[slot]), 4u);
  // Wait one full microframe window if still active so HC never touches freed slot.
  if (!done) IODelay(250);
  dmaCleanInv(itd, sizeof(EhciItd));

  if (!done) {
    req->actual_len = 0u;
    req->status = 0xfu;
    return 35; // EAGAIN
  }
  const uint32_t errBits = (itd->tx[0] >> 28) & 0x7u;
  const uint16_t act = static_cast<uint16_t>((itd->tx[0] >> 16) & 0xfffu);
  req->status = errBits;
  if (dirIn) {
    const uint16_t copyN = (act <= len) ? act : len;
    if (copyN > 0u) {
      dmaCleanInv(buf, copyN);
      memcpy(req->data, buf, copyN);
    }
    req->actual_len = copyN;
  } else {
    req->actual_len = (errBits == 0u) ? len : 0u;
  }
  __atomic_fetch_add(&gInfo.pipe_xfers, 1u, __ATOMIC_RELAXED);
  return (errBits == 0u) ? 0 : 5;
}

const struct cdevsw __attribute__((section("__DATA_CONST,__const"))) gRkwlCdevsw = {
  rkwlOpenClose, rkwlOpenClose, rkwlRead, rkwlWrite,
  rkwlIoctl, rkwlStubStop, rkwlStubReset, nullptr,
  rkwlStubSelect, rkwlStubMmap, rkwlStubStrategy, nullptr, nullptr, 0
};

void wlInitMain(void *, wait_result_t) {
  IOSleep(5000);
  if (!gMutex) gMutex = IOLockAlloc();
  if (!gRxMutex) gRxMutex = IOLockAlloc();
  firefly_wireless_register_dev();
  printf(kWlStrReg, gDevMajor);
  thread_terminate(current_thread());
}

} // namespace

extern "C" void firefly_wireless_register_dev(void) {
  static volatile int registered = 0;
  if (__atomic_exchange_n(&registered, 1, __ATOMIC_ACQ_REL) != 0) return;
  if (!gMutex) gMutex = IOLockAlloc();
  if (!gRxMutex) gRxMutex = IOLockAlloc();
  int major = cdevsw_add(-34, &gRkwlCdevsw);
  if (major < 0) major = cdevsw_add(-1, &gRkwlCdevsw);
  if (major >= 0) {
    gDevMajor = major;
    (void)devfs_make_node((major << 24) | 0, 0, 0, 0, 0666, kWlStrDev);
  }
}

extern "C" void firefly_wireless_start(void) {
  static bool started = false;
  if (started) return;
  unsigned disable = 0;
  if (PE_parse_boot_argn(kWlStrBoot, &disable, sizeof(disable)) && disable == 1u) return;
  started = true;
  thread_t t = nullptr;
  if (kernel_thread_start(wlInitMain, nullptr, &t) == KERN_SUCCESS && t) {
    thread_set_thread_name(t, kWlStrThrd);
    thread_deallocate(t);
  }
}

extern "C" unsigned long firefly_wireless_format(char *buf, unsigned long cap) {
  if (!buf || cap < 64u) return 0u;
  int n = snprintf(
      buf, cap, kWlStrFmt,
      gInfo.ready, gInfo.usb_vid, gInfo.usb_pid, gInfo.usb_addr, gInfo.num_interfaces,
      __atomic_load_n(&gInfo.ctrl_xfers, __ATOMIC_RELAXED),
      __atomic_load_n(&gInfo.pipe_xfers, __ATOMIC_RELAXED),
      __atomic_load_n(&gInfo.xfer_errors, __ATOMIC_RELAXED),
      gInfo.bt_ready, gInfo.bt_rom_ver, gInfo.bt_hci_rev, gInfo.bt_lmp_subver,
      gInfo.bt_bdaddr[5], gInfo.bt_bdaddr[4], gInfo.bt_bdaddr[3],
      gInfo.bt_bdaddr[2], gInfo.bt_bdaddr[1], gInfo.bt_bdaddr[0],
      gInfo.bt_ble_adv_cnt, gInfo.bt_best_rssi_dbm,
      gInfo.wl_ready, (gInfo.wl_sys_cfg1 != 0u) ? 0x8821cu : 0u,
      gInfo.wl_mcufw_ctrl, gInfo.wl_fw_ver, gInfo.wl_fw_subver,
      gInfo.wl_mac_addr[0], gInfo.wl_mac_addr[1], gInfo.wl_mac_addr[2],
      gInfo.wl_mac_addr[3], gInfo.wl_mac_addr[4], gInfo.wl_mac_addr[5],
      gInfo.wl_xtal_cap, gInfo.wl_thermal_meter);
  if (n < 0) return 0u;
  return static_cast<unsigned long>(n) < cap ? static_cast<unsigned long>(n) : (cap - 1u);
}

extern "C" unsigned long firefly_ehci1_ext_format(char *buf, unsigned long cap) {
  if (!buf || cap < 16u) return 0u;
  unsigned long pos = 0u;
  for (uint32_t i = 0; i < kMaxExtHubs && pos + 20u < cap; ++i) {
    if (!gExtHubs[i].present) continue;
    int m = snprintf(buf + pos, cap - pos, kExtStrHubFmt,
                     pos ? kExtStrComma : kExtStrEmpty, gExtHubs[i].parentPort, gExtHubs[i].vid, gExtHubs[i].pid, gExtHubs[i].nPorts);
    if (m > 0) pos += (static_cast<unsigned long>(m) < cap - pos) ? static_cast<unsigned long>(m) : (cap - pos - 1u);
  }
  for (uint32_t i = 0; i < kMaxExtDevs && pos + 24u < cap; ++i) {
    if (!gExtDevs[i].present) continue;
    const ExtUsbDev &d = gExtDevs[i];
    int m = snprintf(buf + pos, cap - pos, kExtStrDevFmt,
                     pos ? kExtStrComma : kExtStrEmpty, d.addr, d.vid, d.pid, d.ifClass ? d.ifClass : d.devClass, d.speed,
                     d.isBot ? kExtStrMsc : kExtStrEmpty, (d.kbdEp || d.mouseEp) ? kExtStrHid : kExtStrEmpty);
    if (m > 0) pos += (static_cast<unsigned long>(m) < cap - pos) ? static_cast<unsigned long>(m) : (cap - pos - 1u);
  }
  for (uint32_t i = 0; i < 3u && pos + 16u < cap; ++i) {
    if (!gExtTermErr[i]) continue;
    int m = snprintf(buf + pos, cap - pos, kExtStrFailFmt,
                     pos ? kExtStrComma : kExtStrEmpty, i + 2u, gExtRawTermPs[i], gExtTermErr[i]);
    if (m > 0) pos += (static_cast<unsigned long>(m) < cap - pos) ? static_cast<unsigned long>(m) : (cap - pos - 1u);
  }
  if (pos == 0u) {
    int m = snprintf(buf, cap, kExtStrNone);
    return (m > 0) ? static_cast<unsigned long>(m) : 0u;
  }
  return pos;
}

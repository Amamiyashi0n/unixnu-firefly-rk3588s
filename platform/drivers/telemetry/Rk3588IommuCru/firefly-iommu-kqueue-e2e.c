// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-iommu-kqueue-e2e.c: Probe 261 Full 19-Node (28-Port) IOMMU + 2-Level DTE->PTE Walk + HDPTX + 6-PLL CRU,
//                             100% (24/24) /dev/rk* Native kqueue/kevent + GCD DispatchSource + poll + pread/pwrite,
//                             Bidirectional RW Zero-Copy 16 KiB SYS_mmap Mailbox & 26-Domain sysctl E2E Suite
#include <dispatch/dispatch.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/event.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>

#include "../Rk3588NocQos/Rk3588NocQos.h"
#include "Rk3588IommuCru.h"

_Static_assert(sizeof(FireflyCdevMmapPage) == 16384u, "FireflyCdevMmapPage must be 16 KiB");
_Static_assert(sizeof(FireflyCdevSummaryPage) == 16384u, "FireflyCdevSummaryPage must be 16 KiB");
_Static_assert(sizeof(FireflyCdevUserMailbox) == 256u, "FireflyCdevUserMailbox must be 256 B");

static uint32_t calc_crc32(const char *p, size_t len) {
  uint32_t crc = 0xffffffffu;
  for (size_t i = 0; i < len; ++i) {
    crc ^= (uint8_t)p[i];
    for (unsigned b = 0; b < 8u; ++b) {
      uint32_t mask = -(crc & 1u);
      crc = (crc >> 1u) ^ (0xedb88320u & mask);
    }
  }
  return ~crc;
}

static int check_sysctl_ok(const char *name) {
  char buf[1024];
  memset(buf, 0, sizeof(buf));
  size_t len = sizeof(buf) - 1u;
  return (sysctlbyname(name, buf, &len, NULL, 0) == 0 && len > 8u) ? 1 : 0;
}

static const char *kCdevs[FIREFLY_CDEV_SLOT_COUNT] = {
  "/dev/rknpu",      "/dev/rkrga",     "/dev/rkvpu",    "/dev/rkjpegd",
  "/dev/rkdma",      "/dev/rkrga2",    "/dev/rkiep",    "/dev/rkvenc",
  "/dev/rkvdec",     "/dev/rkav1d",    "/dev/rkwireless","/dev/rkgmac",
  "/dev/rkusb",      "/dev/rkpciesata","/dev/rksdmmc",  "/dev/rkspdif",
  "/dev/rkvdpu121",  "/dev/rktypecdp", "/dev/rkvi",     "/dev/rkboardio",
  "/dev/rkfabric",   "/dev/rksensors", "/dev/rknocqos", "/dev/rkiommu",
  "/dev/rkpmucru",   "/dev/rkgicphy",  "/dev/rkemmcphy", "/dev/rksramcpu", "/dev/rkvodphy", "/dev/rkvopusb", "/dev/rkgpuaud", "/dev/rkpvtmcap", "/dev/rkmipivi64", "/dev/rkusbsys64", "/dev/rkphpaud64", "/dev/rkcrupll64", "/dev/rkpinnoc64", "/dev/rkgictmr64"
};

static const char *kSysctls[40] = {
  "debug.firefly_npu",      "debug.firefly_rga",     "debug.firefly_vpu",      "debug.firefly_jpegd",
  "debug.firefly_dma",      "debug.firefly_rga2",    "debug.firefly_iep",      "debug.firefly_venc",
  "debug.firefly_vdec",     "debug.firefly_av1d",    "debug.firefly_wireless", "debug.firefly_iommu",
  "debug.firefly_sensors",  "debug.firefly_dvfs",    "debug.firefly_trng",     "debug.firefly_usb",
  "debug.firefly_gmac",     "debug.firefly_pciesata","debug.firefly_sdmmc",    "debug.firefly_spdif",
  "debug.firefly_vdpu121",  "debug.firefly_typecdp", "debug.firefly_vi",       "debug.firefly_boardio",
  "debug.firefly_fabric",   "debug.firefly_nocqos",  "debug.firefly_pmucru",  "debug.firefly_gicphy",  "debug.firefly_emmcphy", "debug.firefly_sramcpu", "debug.firefly_vodphy", "debug.firefly_vopusb", "debug.firefly_gpuaud", "debug.firefly_pvtmcap", "debug.firefly_mipivi64", "debug.firefly_usbsys64", "debug.firefly_phpaud64", "debug.firefly_crupll64", "debug.firefly_pinnoc64", "debug.firefly_gictmr64"
};

int main(void) {
  int fails = 0;

  // Stage 1: Rk3588IommuCru 19-Node (28-Port) IOMMU + 48-Page 2-Level Walk + HDPTX + 6-PLL CRU
  {
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      int wfd = open(kCdevs[s], O_RDWR);
      if (wfd >= 0) { char b[16]; (void)pread(wfd, b, sizeof(b), 0); close(wfd); }
    }
    int fd = open("/dev/rkiommu", O_RDWR);
    FireflyIommuCruInfo info;
    FireflyIommuWalkReq wr;
    memset(&info, 0, sizeof(info));
    memset(&wr, 0, sizeof(wr));
    wr.iters = 8u;
    wr.wake_all = 1u;
    int ok = (fd >= 0 &&
              ioctl(fd, FIREFLY_IOMMU_IOC_WALK_BENCH, &wr) == 0 &&
              ioctl(fd, FIREFLY_IOMMU_IOC_INFO, &info) == 0 &&
              info.magic == FIREFLY_IOMMU_MAGIC &&
              info.ready == 1u &&
              info.nodes_online == FIREFLY_IOMMU_NODE_COUNT &&
              info.ports_online == FIREFLY_IOMMU_PORT_COUNT &&
              info.rkcif_walk_ok == 1u &&
              wr.walk_pages_ok == 48u * 8u &&
              wr.tlb_zaps == 8u * 8u &&
              info.hdptx_ready == 1u &&
              info.pll_locked_mask == 0x3fu &&
              info.plls[2].rate_hz >= 1000000000ULL &&
              info.plls[3].rate_hz >= 1000000000ULL);
    if (fd >= 0) close(fd);
    printf("[e2e 1/4] IOMMU_CRU_HDPTX ok=%d nodes=%u/%u ports=%u/%u(pg=%u) walk=%u/384(zaps=%u) hdptx=0x%x pll=0x%x(cpll=%lluMHz,gpll=%lluMHz,v0pll=%lluMHz,aupll=%lluMHz) us=%u crc=0x%08x\n",
           ok, info.nodes_online, info.nodes_total, info.ports_online, info.ports_total, info.ports_paging_on,
           wr.walk_pages_ok, wr.tlb_zaps, info.hdptx_grf_status, info.pll_locked_mask,
           (unsigned long long)(info.plls[2].rate_hz / 1000000ULL),
           (unsigned long long)(info.plls[3].rate_hz / 1000000ULL),
           (unsigned long long)(info.plls[0].rate_hz / 1000000ULL),
           (unsigned long long)(info.plls[1].rate_hz / 1000000ULL),
           wr.elapsed_us, wr.crc32);
    if (!ok) ++fails;
  }

  // Stage 2: Native Darwin kqueue/kevent (EVFILT_READ + EVFILT_WRITE = 48 knotes) + GCD DispatchSource + poll()
  {
    int fds[FIREFLY_CDEV_SLOT_COUNT];
    int opened = 0;
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      fds[s] = open(kCdevs[s], O_RDWR);
      if (fds[s] >= 0) ++opened;
    }
    int kq = kqueue();
    struct kevent chg[FIREFLY_CDEV_SLOT_COUNT * 2u];
    struct kevent evs[FIREFLY_CDEV_SLOT_COUNT * 2u];
    memset(chg, 0, sizeof(chg));
    memset(evs, 0, sizeof(evs));
    unsigned nchg = 0u;
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      if (fds[s] < 0) continue;
      EV_SET(&chg[nchg++], (uintptr_t)fds[s], EVFILT_READ,  EV_ADD | EV_ENABLE, 0, 0, (void *)(uintptr_t)s);
      EV_SET(&chg[nchg++], (uintptr_t)fds[s], EVFILT_WRITE, EV_ADD | EV_ENABLE, 0, 0, (void *)(uintptr_t)s);
    }
    struct timespec ts = { 0, 200000000L };
    int nev = (kq >= 0 && nchg == FIREFLY_CDEV_SLOT_COUNT * 2u) ? kevent(kq, chg, (int)nchg, evs, (int)(FIREFLY_CDEV_SLOT_COUNT * 2u), &ts) : -1;
    int kqErrs = 0, rdHits = 0, wrHits = 0;
    for (int i = 0; i < nev; ++i) {
      if (evs[i].flags & EV_ERROR) ++kqErrs;
      else if (evs[i].filter == EVFILT_READ  && evs[i].data >= 1) ++rdHits;
      else if (evs[i].filter == EVFILT_WRITE && evs[i].data >= 1) ++wrHits;
    }
    if (kq >= 0) close(kq);

    // GCD DispatchSource READ + WRITE on /dev/rkiommu
    int gcdHits = 0;
    if (fds[FIREFLY_CDEV_SLOT_IOMMU] >= 0) {
      dispatch_semaphore_t semR = dispatch_semaphore_create(0);
      dispatch_semaphore_t semW = dispatch_semaphore_create(0);
      dispatch_queue_t q = dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0);
      dispatch_source_t sr = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)fds[FIREFLY_CDEV_SLOT_IOMMU], 0, q);
      dispatch_source_t sw = dispatch_source_create(DISPATCH_SOURCE_TYPE_WRITE, (uintptr_t)fds[FIREFLY_CDEV_SLOT_IOMMU], 0, q);
      if (sr && sw) {
        __block int firedR = 0, firedW = 0;
        dispatch_source_set_event_handler(sr, ^{ if (!firedR) { firedR = 1; dispatch_semaphore_signal(semR); } });
        dispatch_source_set_event_handler(sw, ^{ if (!firedW) { firedW = 1; dispatch_semaphore_signal(semW); } });
        dispatch_resume(sr);
        dispatch_resume(sw);
        if (dispatch_semaphore_wait(semR, dispatch_time(DISPATCH_TIME_NOW, 500000000LL)) == 0) ++gcdHits;
        if (dispatch_semaphore_wait(semW, dispatch_time(DISPATCH_TIME_NOW, 500000000LL)) == 0) ++gcdHits;
        dispatch_source_cancel(sr);
        dispatch_source_cancel(sw);
      }
    }

    // Simultaneous 24-fd POSIX poll(POLLIN | POLLOUT) + pread/pwrite
    struct pollfd pfds[FIREFLY_CDEV_SLOT_COUNT];
    memset(pfds, 0, sizeof(pfds));
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      pfds[s].fd = fds[s];
      pfds[s].events = POLLIN | POLLOUT;
    }
    int npoll = poll(pfds, FIREFLY_CDEV_SLOT_COUNT, 200);
    int pollOkCnt = 0, preadOkCnt = 0;
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      if ((pfds[s].revents & (POLLIN | POLLOUT)) == (POLLIN | POLLOUT) &&
          (pfds[s].revents & (POLLERR | POLLNVAL)) == 0) {
        ++pollOkCnt;
      }
      for (int tr = 0; tr < 3; ++tr) {
        char fullBuf[256] = {0}, offBuf[128] = {0};
        ssize_t n0 = (fds[s] >= 0) ? pread(fds[s], fullBuf, 64u, 0) : -1;
        ssize_t n4 = (fds[s] >= 0) ? pread(fds[s], offBuf,  32u, 4) : -1;
        if (n0 >= 12 && n4 >= 8 && memcmp(fullBuf + 4, offBuf, 8u) == 0) { ++preadOkCnt; break; }
      }
    }
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      if (fds[s] >= 0) close(fds[s]);
    }
    int ok = (opened == (int)FIREFLY_CDEV_SLOT_COUNT && nev == (int)(FIREFLY_CDEV_SLOT_COUNT * 2u) && kqErrs == 0 && rdHits == (int)FIREFLY_CDEV_SLOT_COUNT && wrHits == (int)FIREFLY_CDEV_SLOT_COUNT &&
              gcdHits == 2 && npoll == (int)FIREFLY_CDEV_SLOT_COUNT && pollOkCnt == (int)FIREFLY_CDEV_SLOT_COUNT && preadOkCnt == (int)FIREFLY_CDEV_SLOT_COUNT);
    printf("[e2e 2/4] KQUEUE_POLL_24  ok=%d open=%d/24 kevent=%d/48(rd=%d,wr=%d,err=%d) gcd=%d/2 poll=%d/24 pread=%d/24\n",
           ok, opened, nev, rdHits, wrHits, kqErrs, gcdHits, pollOkCnt, preadOkCnt);
    if (!ok) ++fails;
  }

  // Stage 3: Bidirectional RW Zero-Copy 16 KiB SYS_mmap Mailbox across all 24/24 /dev/rk* + Security Gates
  {
    int secGatesOk = 0;
    int fdRo = open("/dev/rkiommu", O_RDONLY);
    if (fdRo >= 0) {
      void *badW = mmap(NULL, 16384u, PROT_READ | PROT_WRITE, MAP_SHARED, fdRo, 0);
      if (badW == MAP_FAILED && errno == EACCES) ++secGatesOk;
      else if (badW != MAP_FAILED) munmap(badW, 16384u);
      close(fdRo);
    }
    int fdRw = open("/dev/rknocqos", O_RDWR);
    if (fdRw >= 0) {
      void *badPriv = mmap(NULL, 16384u, PROT_READ | PROT_WRITE, MAP_PRIVATE, fdRw, 0);
      if (badPriv == MAP_FAILED && errno == EACCES) ++secGatesOk;
      else if (badPriv != MAP_FAILED) munmap(badPriv, 16384u);
      void *badSum = mmap(NULL, 16384u, PROT_READ | PROT_WRITE, MAP_SHARED, fdRw, 16384);
      if (badSum == MAP_FAILED && errno == EACCES) ++secGatesOk;
      else if (badSum != MAP_FAILED) munmap(badSum, 16384u);
      void *badExec = mmap(NULL, 16384u, PROT_READ | PROT_EXEC, MAP_SHARED, fdRw, 0);
      if (badExec == MAP_FAILED && errno == EACCES) ++secGatesOk;
      else if (badExec != MAP_FAILED) munmap(badExec, 16384u);
      close(fdRw);
    }

    int mboxOkCnt = 0;
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      int fd = open(kCdevs[s], O_RDWR);
      if (fd < 0) continue;
      FireflyCdevMmapPage *pg = (FireflyCdevMmapPage *)mmap(
          NULL, FIREFLY_CDEV_MMAP_PAGE_BYTES, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
      if (pg != MAP_FAILED) {
        char msg[128];
        int mlen = snprintf(msg, sizeof(msg), "probe261-zerocopy-mbox-slot-%02u-%s", s, kCdevs[s] + 5);
        uint32_t mcrc = calc_crc32(msg, (size_t)mlen);
        uint32_t seq  = 26100u + s;
        memset(&pg->mbox, 0, sizeof(pg->mbox));
        memcpy(pg->mbox.user_payload, msg, (size_t)mlen + 1u);
        pg->mbox.user_len   = (uint32_t)mlen;
        pg->mbox.user_crc32 = mcrc;
        pg->mbox.user_cmd   = 1u;
        pg->mbox.user_seq   = seq;
        __sync_synchronize();
        pg->mbox.user_magic = FIREFLY_CDEV_MBOX_MAGIC;
        __sync_synchronize();

        const char trig = 'M';
        ssize_t wn = pwrite(fd, &trig, 1u, 0);
        __sync_synchronize();
        uint32_t tCrc = calc_crc32(pg->telemetry, pg->telemetry_len);
        if (wn == 1 &&
            pg->magic == FIREFLY_CDEV_MMAP_MAGIC &&
            pg->version >= FIREFLY_CDEV_MMAP_VERSION &&
            pg->slot_id == s &&
            pg->ready == 1u &&
            pg->telemetry_crc32 == tCrc &&
            pg->mbox.kern_ack_seq == seq &&
            pg->mbox.kern_ack_status == 1u &&
            pg->mbox.kern_ack_crc32 == mcrc) {
          ++mboxOkCnt;
        }
        munmap(pg, FIREFLY_CDEV_MMAP_PAGE_BYTES);
      }
      close(fd);
    }
    int ok = (secGatesOk == 4 && mboxOkCnt == (int)FIREFLY_CDEV_SLOT_COUNT);
    printf("[e2e 3/4] RW_MMAP_MBOX_24 ok=%d sec_gates=%d/4 mbox_roundtrip=%d/24\n", ok, secGatesOk, mboxOkCnt);
    if (!ok) ++fails;
  }

  // Stage 4: 24-Slot Summary Page (0x4000) + All 26 debug.firefly_* Sysctl Domains
  {
    int sysOk = 0;
    for (unsigned i = 0; i < (unsigned)(sizeof(kSysctls) / sizeof(kSysctls[0])); ++i) {
      if (check_sysctl_ok(kSysctls[i])) ++sysOk;
    }
    int sumOk = 0;
    uint32_t actSlots = 0u;
    int fd = open("/dev/rknocqos", O_RDONLY);
    if (fd >= 0) {
      const FireflyCdevSummaryPage *sum = (const FireflyCdevSummaryPage *)mmap(
          NULL, FIREFLY_CDEV_MMAP_PAGE_BYTES, PROT_READ, MAP_SHARED, fd, FIREFLY_CDEV_MMAP_PAGE_BYTES);
      if (sum != MAP_FAILED) {
        actSlots = sum->active_slots;
        sumOk = (sum->magic == FIREFLY_CDEV_SUMMARY_MAGIC &&
                 sum->version >= FIREFLY_CDEV_MMAP_VERSION &&
                 sum->slot_count == FIREFLY_CDEV_SLOT_COUNT &&
                 sum->active_slots == FIREFLY_CDEV_SLOT_COUNT);
        munmap((void *)sum, FIREFLY_CDEV_MMAP_PAGE_BYTES);
      }
      close(fd);
    }
    int ok = (sysOk == (int)(sizeof(kSysctls) / sizeof(kSysctls[0])) && sumOk == 1);
    printf("[e2e 4/4] SUMMARY_SYSCTL  ok=%d summary_slots=%u/24 sysctl_ok=%d/26\n",
           ok, actSlots, sysOk);
    if (!ok) ++fails;
  }

  if (fails == 0) {
    printf("FIREFLY_ALL_24_RK_CDEVS_KQUEUE_POLL_RWMMAP_E2E_PASS\n");
    return 0;
  }
  printf("FIREFLY_IOMMU_KQUEUE_E2E_FAILS=%d\n", fails);
  return 1;
}

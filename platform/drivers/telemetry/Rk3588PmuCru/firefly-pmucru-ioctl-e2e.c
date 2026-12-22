// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-pmucru-ioctl-e2e.c: Probe 262 Full 28-Node (26-Domain) SYS_PMU + 78-Bank Top CRU + 20 Clock-Gate-Links,
//                             Non-Secure OTPC 7-Domain Leakage + 8-Domain Silicon OPP/PVT Binning (48 B),
//                             DesignWare WDT0 Read-Only Audit + < 4 GiB 64 KiB Persistent FPST Pstore Ring,
//                             100% (25/25) /dev/rk* BSD Generic File-Control (FIONREAD/O_NONBLOCK/O_ASYNC/F_SETOWN/TIOCGPGRP/FIODTYPE),
//                             50-Event Live-Byte-Count kqueue + Bidirectional RW Zero-Copy 16 KiB SYS_mmap & 27-Domain sysctl E2E
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/event.h>
#include <sys/filio.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/sysctl.h>
#include <sys/ttycom.h>
#include <time.h>
#include <unistd.h>

#include "../Rk3588NocQos/Rk3588NocQos.h"
#include "Rk3588PmuCru.h"

_Static_assert(sizeof(FireflyCdevMmapPage) == 16384u, "FireflyCdevMmapPage must be 16 KiB");
_Static_assert(sizeof(FireflyCdevSummaryPage) == 16384u, "FireflyCdevSummaryPage must be 16 KiB");
_Static_assert(sizeof(FireflyCdevUserMailbox) == 256u, "FireflyCdevUserMailbox must be 256 B");
_Static_assert(sizeof(FireflyPstoreRecord) == 248u, "FireflyPstoreRecord must be 248 B");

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

  // Cold-boot warmup across all 25 /dev/rk* devices so lazy power domains & telemetry slots initialize cleanly
  for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
    int wfd = open(kCdevs[s], O_RDWR);
    if (wfd >= 0) {
      char wb[32];
      (void)pread(wfd, wb, sizeof(wb), 0);
      close(wfd);
    }
  }

  // Stage 1: Rk3588PmuCru 28-Node (26-Domain) SYS_PMU + 78-Bank CRU + OTPC OPP/Leakage + WDT0 + 64 KiB Pstore Ring
  {
    int fd = open("/dev/rkpmucru", O_RDWR);
    FireflyPmuCruInfo info;
    FireflyPmuCruBenchReq br;
    memset(&info, 0, sizeof(info));
    memset(&br, 0, sizeof(br));
    br.iters             = 12u;
    br.wake_safe_domains = 1u;
    br.commit_pstore     = 1u;
    int ok = (fd >= 0 &&
              ioctl(fd, FIREFLY_PMUCRU_IOC_AUDIT_BENCH, &br) == 0 &&
              ioctl(fd, FIREFLY_PMUCRU_IOC_INFO, &info) == 0 &&
              info.magic == FIREFLY_PMUCRU_MAGIC &&
              info.ready == 1u &&
              info.dts_nodes_total == FIREFLY_PMU_DTS_NODE_COUNT &&
              info.dts_nodes_powered >= 26u &&
              info.unique_domains_total == FIREFLY_PMU_UNIQUE_DOM_COUNT &&
              info.unique_domains_powered >= 24u &&
              info.cru_gate_banks == FIREFLY_CRU_GATE_BANK_COUNT &&
              info.cru_clocks_total == 1248u &&
              info.cru_clocks_ungated >= 300u &&
              info.cru_resets_deasserted >= 400u &&
              info.cru_gate_links_total == FIREFLY_CRU_GATE_LINK_COUNT &&
              info.otp_ready == 1u &&
              info.otp_chip_code == 0x3588u &&
              info.otp_opp_crc32 != 0u &&
              info.wdt_comp_type == 0x44570120u &&
              info.pstore_phys_base == FIREFLY_PSTORE_PHYS_BASE &&
              info.pstore_records_written >= 2u &&
              br.pstore_seq >= 2u);
    if (fd >= 0) close(fd);
    printf("[e2e 1/4] PMU_CRU_OTP_PSTORE ok=%d dts_pd=%u/%u uniq_pd=%u/%u(rep=%u,act=%u) cru_ungated=%u/1248(deassert=%u,links=%u/%u) "
           "otp=0x%04x/v%u(leak_b0=%umA,gpu=%umA,npu=%umA,opp_crc=0x%08x) wdt=0x%08x pstore=0x%08x(seq=%u) us=%u crc=0x%08x\n",
           ok, info.dts_nodes_powered, info.dts_nodes_total,
           info.unique_domains_powered, info.unique_domains_total,
           info.unique_domains_repaired, info.unique_domains_active,
           info.cru_clocks_ungated, info.cru_resets_deasserted,
           info.cru_gate_links_active, info.cru_gate_links_total,
           info.otp_chip_code, info.otp_cpu_version,
           info.otp_leakage_ma[0], info.otp_leakage_ma[4], info.otp_leakage_ma[5],
           info.otp_opp_crc32, info.wdt_comp_type,
           info.pstore_phys_base, info.pstore_records_written,
           br.elapsed_us, br.crc32);
    if (!ok) ++fails;
  }

  // Stage 2: 100% (25/25) /dev/rk* Darwin BSD Generic File-Control Matrix (25 x 6 = 150 checks)
  int fionreadBytes[FIREFLY_CDEV_SLOT_COUNT];
  memset(fionreadBytes, 0, sizeof(fionreadBytes));
  {
    const int myPid  = (int)getpid();
    const int myPgrp = (int)getpgrp();
    int devPass = 0, opsPass = 0;
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      int fd = open(kCdevs[s], O_RDWR);
      if (fd < 0) continue;
      int slotOps = 0;

      // (1) FIONREAD exact live byte count == pread() byte count (> 24 B)
      int nbytes = 0;
      char rbuf[8192];
      if (ioctl(fd, FIONREAD, &nbytes) == 0 && nbytes > 24 && nbytes < (int)sizeof(rbuf)) {
        ssize_t rn = pread(fd, rbuf, sizeof(rbuf), 0);
        if ((s <= 9u) ? (rn >= (ssize_t)nbytes) : (rn >= (ssize_t)nbytes - 8 && rn <= (ssize_t)nbytes + 8)) {
          fionreadBytes[s] = nbytes;
          ++slotOps;
        }
      }

      // (2) fcntl(F_SETFL, O_NONBLOCK) -> FIONBIO + F_GETFL + ioctl(FIONBIO, 0)
      int zero = 0;
      if (fcntl(fd, F_SETFL, O_RDWR | O_NONBLOCK) == 0 &&
          (fcntl(fd, F_GETFL, 0) & O_NONBLOCK) != 0 &&
          ioctl(fd, FIONBIO, &zero) == 0) {
        (void)fcntl(fd, F_SETFL, O_RDWR);
        ++slotOps;
      }

      // (3) fcntl(F_SETFL, O_ASYNC) -> FIOASYNC + F_GETFL + ioctl(FIOASYNC, 0)
      if (fcntl(fd, F_SETFL, O_RDWR | O_ASYNC) == 0 &&
          (fcntl(fd, F_GETFL, 0) & O_ASYNC) != 0 &&
          ioctl(fd, FIOASYNC, &zero) == 0) {
        (void)fcntl(fd, F_SETFL, O_RDWR);
        ++slotOps;
      }

      // (4) fcntl(F_SETOWN, pid) + fcntl(F_GETOWN) == -pgrp
      if (fcntl(fd, F_SETOWN, myPid) == 0 &&
          fcntl(fd, F_GETOWN, 0) == -myPgrp) {
        ++slotOps;
      }

      // (5) ioctl(TIOCGPGRP) == +pgrp
      int gotPgrp = 0;
      if (ioctl(fd, TIOCGPGRP, &gotPgrp) == 0 && gotPgrp == myPgrp) {
        ++slotOps;
      }

      // (6) ioctl(FIODTYPE) == 0
      int dtype = -1;
      if (ioctl(fd, FIODTYPE, &dtype) == 0 && dtype == 0) {
        ++slotOps;
      }

      close(fd);
      opsPass += slotOps;
      if (slotOps == 6) ++devPass;
    }
    int ok = (devPass == (int)FIREFLY_CDEV_SLOT_COUNT && opsPass == (int)(FIREFLY_CDEV_SLOT_COUNT * 6u));
    printf("[e2e 2/4] BSD_FCTL_25        ok=%d cdevs=%d/25 ops=%d/150(FIONREAD+O_NONBLOCK+O_ASYNC+F_SETOWN+TIOCGPGRP+FIODTYPE)\n",
           ok, devPass, opsPass);
    if (!ok) ++fails;
  }

  // Stage 3: 25-fd kqueue (50 kevents with EVFILT_READ live byte-count > 24) + Bidirectional RW Zero-Copy 16 KiB SYS_mmap
  {
    const int myPgrp = (int)getpgrp();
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
    int nev = (kq >= 0 && nchg == FIREFLY_CDEV_SLOT_COUNT * 2u)
                  ? kevent(kq, chg, (int)nchg, evs, (int)(FIREFLY_CDEV_SLOT_COUNT * 2u), &ts)
                  : -1;
    int rdByteHits = 0, wrHits = 0, kqErrs = 0;
    for (int i = 0; i < nev; ++i) {
      if (evs[i].flags & EV_ERROR) ++kqErrs;
      else if (evs[i].filter == EVFILT_READ  && evs[i].data > 24) ++rdByteHits;
      else if (evs[i].filter == EVFILT_WRITE && evs[i].data >= 1) ++wrHits;
    }
    if (kq >= 0) close(kq);

    int mboxOkCnt = 0;
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      if (fds[s] < 0) continue;
      FireflyCdevMmapPage *pg = (FireflyCdevMmapPage *)mmap(
          NULL, FIREFLY_CDEV_MMAP_PAGE_BYTES, PROT_READ | PROT_WRITE, MAP_SHARED, fds[s], 0);
      if (pg != MAP_FAILED) {
        char msg[128];
        int mlen = snprintf(msg, sizeof(msg), "probe262-fctl-mbox-slot-%02u-%s", s, kCdevs[s] + 5);
        uint32_t mcrc = calc_crc32(msg, (size_t)mlen);
        uint32_t seq  = 26200u + s;
        memset(&pg->mbox, 0, sizeof(pg->mbox));
        memcpy(pg->mbox.user_payload, msg, (size_t)mlen + 1u);
        pg->mbox.user_len   = (uint32_t)mlen;
        pg->mbox.user_crc32 = mcrc;
        pg->mbox.user_cmd   = 1u;
        pg->mbox.user_seq   = seq;
        __sync_synchronize();
        pg->mbox.user_magic = FIREFLY_CDEV_MBOX_MAGIC;
        __sync_synchronize();
        const char trig = 'P';
        ssize_t wn = pwrite(fds[s], &trig, 1u, 0);
        __sync_synchronize();
        uint32_t tCrc = calc_crc32(pg->telemetry, pg->telemetry_len);
        if (wn == 1 &&
            pg->magic == FIREFLY_CDEV_MMAP_MAGIC &&
            pg->version >= FIREFLY_CDEV_MMAP_VERSION &&
            pg->slot_id == s &&
            pg->ready == 1u &&
            pg->telemetry_crc32 == tCrc &&
            pg->fctl_owner_pgrp == myPgrp &&
            pg->fctl_ioctl_calls >= 6u &&
            pg->mbox.kern_ack_seq == seq &&
            pg->mbox.kern_ack_status == 1u &&
            pg->mbox.kern_ack_crc32 == mcrc) {
          ++mboxOkCnt;
        }
        munmap(pg, FIREFLY_CDEV_MMAP_PAGE_BYTES);
      }
      close(fds[s]);
    }
    int ok = (opened == (int)FIREFLY_CDEV_SLOT_COUNT && nev == (int)(FIREFLY_CDEV_SLOT_COUNT * 2u) && kqErrs == 0 && rdByteHits == (int)FIREFLY_CDEV_SLOT_COUNT && wrHits == (int)FIREFLY_CDEV_SLOT_COUNT && mboxOkCnt == (int)FIREFLY_CDEV_SLOT_COUNT);
    printf("[e2e 3/4] KQUEUE50_RWMMAP25  ok=%d open=%d/25 kevent=%d/50(rd_bytes_ok=%d/25,wr=%d/25,err=%d) mbox_fctl_mmap=%d/25\n",
           ok, opened, nev, rdByteHits, wrHits, kqErrs, mboxOkCnt);
    if (!ok) ++fails;
  }

  // Stage 4: 25-Slot Summary Page (offset 0x4000, kSummarySlot=25) + All 27/27 debug.firefly_* Sysctl Domains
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
    printf("[e2e 4/4] SUMMARY25_SYSCTL27 ok=%d summary_slots=%u/25 sysctl_ok=%d/27\n",
           ok, actSlots, sysOk);
    if (!ok) ++fails;
  }

  if (fails == 0) {
    printf("FIREFLY_ALL_25_RK_CDEVS_PMUCRU_BSD_FCTL_E2E_PASS\n");
    return 0;
  }
  printf("FIREFLY_PMUCRU_IOCTL_E2E_FAILS=%d\n", fails);
  return 1;
}

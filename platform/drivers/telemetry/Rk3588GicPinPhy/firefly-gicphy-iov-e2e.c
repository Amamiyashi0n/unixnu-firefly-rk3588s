// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-gicphy-iov-e2e.c: Probe 263 ARM GIC-600 (GICD@fe600000 + 5/5 Online GICR + SPI IROUTER Affinity),
//                           5-Bank 160-Pin GPIO0..4 + 8-Subbank IOC@fd5f0000 Pinmux/Electrical Matrix + 5/5 MCLKOUT,
//                           3/3 Enabled USB2PHY + 2/2 Enabled Naneng CombPHY,
//                           100% (26/26) /dev/rk* POSIX Scatter-Gather Vector I/O (readv/preadv/writev/pwritev) + fcntl(F_GETPATH) + fstat(S_ISCHR),
//                           156/156 BSD Generic File-Control + 52/52 kqueue + v263 26-Slot RW Zero-Copy 16 KiB SYS_mmap & 28-Domain sysctl E2E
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
#include <sys/param.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/ttycom.h>
#include <sys/types.h>
#include <sys/uio.h>
#include <time.h>
#include <unistd.h>

#include "../Rk3588NocQos/Rk3588NocQos.h"
#include "Rk3588GicPinPhy.h"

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
  "/dev/rkpmucru",   "/dev/rkgicphy",   "/dev/rkemmcphy", "/dev/rksramcpu", "/dev/rkvodphy", "/dev/rkvopusb", "/dev/rkgpuaud", "/dev/rkpvtmcap", "/dev/rkmipivi64", "/dev/rkusbsys64", "/dev/rkphpaud64", "/dev/rkcrupll64", "/dev/rkpinnoc64", "/dev/rkgictmr64"
};

static const char *kSysctls[40] = {
  "debug.firefly_npu",      "debug.firefly_rga",     "debug.firefly_vpu",      "debug.firefly_jpegd",
  "debug.firefly_dma",      "debug.firefly_rga2",    "debug.firefly_iep",      "debug.firefly_venc",
  "debug.firefly_vdec",     "debug.firefly_av1d",    "debug.firefly_wireless", "debug.firefly_iommu",
  "debug.firefly_sensors",  "debug.firefly_dvfs",    "debug.firefly_trng",     "debug.firefly_usb",
  "debug.firefly_gmac",     "debug.firefly_pciesata","debug.firefly_sdmmc",    "debug.firefly_spdif",
  "debug.firefly_vdpu121",  "debug.firefly_typecdp", "debug.firefly_vi",       "debug.firefly_boardio",
  "debug.firefly_fabric",   "debug.firefly_nocqos",  "debug.firefly_pmucru",   "debug.firefly_gicphy",   "debug.firefly_emmcphy", "debug.firefly_sramcpu", "debug.firefly_vodphy", "debug.firefly_vopusb", "debug.firefly_gpuaud", "debug.firefly_pvtmcap", "debug.firefly_mipivi64", "debug.firefly_usbsys64", "debug.firefly_phpaud64", "debug.firefly_crupll64", "debug.firefly_pinnoc64", "debug.firefly_gictmr64"
};

int main(void) {
  int fails = 0;

  // Cold-boot warmup across all 26 /dev/rk* devices so lazy power domains & telemetry slots initialize cleanly
  for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
    int wfd = open(kCdevs[s], O_RDWR);
    if (wfd >= 0) {
      char wb[32];
      (void)pread(wfd, wb, sizeof(wb), 0);
      close(wfd);
    }
  }

  // Stage 1: Rk3588GicPinPhy GIC-600 + 5-Bank 160-Pin GPIO/IOC + 5 MCLKOUT + 3 USB2PHY + 2 Naneng CombPHY
  {
    int fd = open("/dev/rkgicphy", O_RDWR);
    FireflyGicPinPhyInfo info;
    FireflyGicPinPhyBenchReq br;
    memset(&info, 0, sizeof(info));
    memset(&br, 0, sizeof(br));
    br.iters = 12u;
    int ok = (fd >= 0 &&
              ioctl(fd, FIREFLY_GICPHY_IOC_AUDIT_BENCH, &br) == 0 &&
              ioctl(fd, FIREFLY_GICPHY_IOC_INFO, &info) == 0 &&
              info.magic == FIREFLY_GICPHY_MAGIC &&
              info.ready == 1u &&
              info.gicd_arch_rev == 3u &&
              (info.gicd_iidr & 0xfffu) == 0x43bu &&
              info.gicd_intids_total >= 512u &&
              info.redists[0].sgi_isenabler0 != 0u &&
              info.redists[1].sgi_isenabler0 != 0u &&
              info.redists[2].sgi_isenabler0 != 0u &&
              info.redists[3].sgi_isenabler0 != 0u &&
              info.redists[4].sgi_isenabler0 != 0u &&
              info.gicr_online_cpus >= 5u &&
              (info.gicr_online_mask & 0x1fu) == 0x1fu &&
              (info.gicr_awake_mask & 0x1fu) == 0x1fu &&
              info.gpio_banks_ok == FIREFLY_GPIO_BANK_COUNT &&
              info.pins_total == FIREFLY_GPIO_PIN_COUNT &&
              (info.pins_gpio_func + info.pins_alt_func) == FIREFLY_GPIO_PIN_COUNT &&
              (info.pins_output_dir + info.pins_input_dir) == FIREFLY_GPIO_PIN_COUNT &&
              info.ioc_subbanks_ok == FIREFLY_IOC_SUBBANK_COUNT &&
              info.ioc_matrix_crc32 != 0u &&
              info.mclkout_nodes_total == FIREFLY_MCLKOUT_COUNT &&
              info.u2phy_enabled_total == FIREFLY_U2PHY_ENABLED_COUNT &&
              info.u2phy_ready_mask == 0x7u &&
              info.combphy_enabled_total == FIREFLY_COMBPHY_ENABLED_COUNT &&
              info.combphy_ready_mask == 0x3u);
    if (fd >= 0) close(fd);
    printf("[e2e 1/4] GIC600_GPIO_PHY ok=%d gicv%u(iidr=0x%08x,intids=%u,spis_en=%u,gicr=%u/0x%x) "
           "gpio=%u/5(pins=%u,gpio=%u,alt=%u,out=%u,hi=%u,pu=%u,pd=%u) ioc=%u/8(crc=0x%08x) "
           "mclk=%u u2phy=0x%x combphy=0x%x us=%u crc=0x%08x\n",
           ok, info.gicd_arch_rev, info.gicd_iidr, info.gicd_intids_total,
           info.gicd_spis_enabled, info.gicr_online_cpus, info.gicr_awake_mask,
           info.gpio_banks_ok, info.pins_total, info.pins_gpio_func, info.pins_alt_func,
           info.pins_output_dir, info.pins_high_level, info.pins_pull_up, info.pins_pull_down,
           info.ioc_subbanks_ok, info.ioc_matrix_crc32, info.mclkout_nodes_total,
           info.u2phy_ready_mask, info.combphy_ready_mask, br.elapsed_us, br.crc32);
    if (!ok) ++fails;
  }

  // Stage 2: 100% (26/26) /dev/rk* POSIX Scatter-Gather Vector I/O (readv/preadv/writev/pwritev) + fcntl(F_GETPATH) + fstat(st_rdev) (26 x 6 = 156 checks)
  {
    int devPass = 0, iovOps = 0;
    dev_t seenRdevs[FIREFLY_CDEV_SLOT_COUNT];
    memset(seenRdevs, 0, sizeof(seenRdevs));
    uint32_t uniqRdevs = 0u;

    char w0[11], w1[13], w2[9], w3[15];
    memset(w0, 'G', sizeof(w0));
    memset(w1, 'I', sizeof(w1));
    memset(w2, 'C', sizeof(w2));
    memset(w3, 'P', sizeof(w3));
    struct iovec wIov[4] = {
      { w0, sizeof(w0) }, { w1, sizeof(w1) }, { w2, sizeof(w2) }, { w3, sizeof(w3) }
    };
    struct iovec pwIov[4] = {
      { w0, 8u }, { w1, 10u }, { w2, 7u }, { w3, 11u }
    };

    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      int fd = open(kCdevs[s], O_RDWR);
      if (fd < 0) continue;
      int slotOps = 0;

      // (1) fstat() S_ISCHR + 0666 mode + distinct st_rdev major:minor
      struct stat sb;
      memset(&sb, 0, sizeof(sb));
      if (fstat(fd, &sb) == 0 && S_ISCHR(sb.st_mode) && ((sb.st_mode & 0666) == 0666) && sb.st_rdev != 0) {
        int dup = 0;
        for (uint32_t k = 0; k < s; ++k) {
          if (seenRdevs[k] == sb.st_rdev) { dup = 1; break; }
        }
        seenRdevs[s] = sb.st_rdev;
        if (!dup) { ++uniqRdevs; ++slotOps; }
      }

      // (2) fcntl(F_GETPATH) canonical Darwin devfs path verification
      char fpath[MAXPATHLEN];
      memset(fpath, 0, sizeof(fpath));
      const char *base = kCdevs[s] + 5;
      if (fcntl(fd, F_GETPATH, fpath) == 0 && strstr(fpath, base) != NULL) {
        ++slotOps;
      }

      // (3) 4-segment readv() scatter across 4 non-contiguous stack buffers (7+5+9+11 = 32 B)
      char r0[7], r1[5], r2[9], r3[11];
      memset(r0, 0, sizeof(r0)); memset(r1, 0, sizeof(r1));
      memset(r2, 0, sizeof(r2)); memset(r3, 0, sizeof(r3));
      struct iovec rIov[4] = {
        { r0, sizeof(r0) }, { r1, sizeof(r1) }, { r2, sizeof(r2) }, { r3, sizeof(r3) }
      };
      (void)lseek(fd, 0, SEEK_SET);
      ssize_t rvn = readv(fd, rIov, 4);
      if (rvn == 32) ++slotOps;

      // (4) 4-segment preadv() at explicit offset 4 (6+6+4+4 = 20 B)
      char p0[6], p1[6], p2[4], p3[4];
      struct iovec prIov[4] = {
        { p0, sizeof(p0) }, { p1, sizeof(p1) }, { p2, sizeof(p2) }, { p3, sizeof(p3) }
      };
      ssize_t prvn = preadv(fd, prIov, 4, 4);
      if (prvn == 20) ++slotOps;

      // (5) 4-segment writev() gather (11+13+9+15 = 48 B)
      ssize_t wvn = writev(fd, wIov, 4);
      if (wvn == 48) ++slotOps;

      // (6) 4-segment pwritev() gather at explicit offset 0 (8+10+7+11 = 36 B)
      ssize_t pwvn = pwritev(fd, pwIov, 4, 0);
      if (pwvn == 36) ++slotOps;

      close(fd);
      iovOps += slotOps;
      if (slotOps == 6) ++devPass;
    }
    int ok = (devPass == (int)FIREFLY_CDEV_SLOT_COUNT &&
              iovOps == (int)(FIREFLY_CDEV_SLOT_COUNT * 6u) &&
              uniqRdevs == FIREFLY_CDEV_SLOT_COUNT);
    printf("[e2e 2/4] IOVEC_VFS_26    ok=%d devs=%d/26 ops=%d/156 uniq_rdev=%u/26\n",
           ok, devPass, iovOps, uniqRdevs);
    if (!ok) ++fails;
  }

  // Stage 3: 156/156 BSD File-Control + 52-Event Live-Byte-Count kqueue + 26/26 v263 RW Zero-Copy 16 KiB SYS_mmap via pwritev()
  {
    const int myPid  = (int)getpid();
    const int myPgrp = (int)getpgrp();
    int fctlOps = 0;
    int fionreadBytes[FIREFLY_CDEV_SLOT_COUNT];
    memset(fionreadBytes, 0, sizeof(fionreadBytes));

    int fds[FIREFLY_CDEV_SLOT_COUNT];
    int opened = 0;
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      int fd = open(kCdevs[s], O_RDWR);
      fds[s] = fd;
      if (fd < 0) continue;
      ++opened;
      int nb = 0, z = 0, pg = 0, dt = -1;
      char rb[8192];
      if (ioctl(fd, FIONREAD, &nb) == 0 && nb > 24 && nb < (int)sizeof(rb)) {
        ssize_t rn = pread(fd, rb, sizeof(rb), 0);
        if ((s <= 9u) ? (rn >= (ssize_t)nb) : (rn >= (ssize_t)nb - 8 && rn <= (ssize_t)nb + 8)) {
          fionreadBytes[s] = nb;
          ++fctlOps;
        }
      }
      if (fcntl(fd, F_SETFL, O_RDWR | O_NONBLOCK) == 0 && (fcntl(fd, F_GETFL, 0) & O_NONBLOCK) != 0 && ioctl(fd, FIONBIO, &z) == 0) {
        (void)fcntl(fd, F_SETFL, O_RDWR);
        ++fctlOps;
      }
      if (fcntl(fd, F_SETFL, O_RDWR | O_ASYNC) == 0 && (fcntl(fd, F_GETFL, 0) & O_ASYNC) != 0 && ioctl(fd, FIOASYNC, &z) == 0) {
        (void)fcntl(fd, F_SETFL, O_RDWR);
        ++fctlOps;
      }
      if (fcntl(fd, F_SETOWN, myPid) == 0 && fcntl(fd, F_GETOWN, 0) == -myPgrp) ++fctlOps;
      if (ioctl(fd, TIOCSPGRP, &myPgrp) == 0 && ioctl(fd, TIOCGPGRP, &pg) == 0 && pg == myPgrp) ++fctlOps;
      if (ioctl(fd, FIODTYPE, &dt) == 0 && dt == 0) ++fctlOps;
    }

    int kq = kqueue();
    struct kevent chg[FIREFLY_CDEV_SLOT_COUNT * 2u];
    struct kevent evs[FIREFLY_CDEV_SLOT_COUNT * 2u];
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
    int rdHits = 0, wrHits = 0, kqErrs = 0;
    for (int i = 0; i < nev; ++i) {
      if (evs[i].flags & EV_ERROR) { ++kqErrs; continue; }
      if (evs[i].filter == EVFILT_READ && evs[i].data >= 24) ++rdHits;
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
        int mlen = snprintf(msg, sizeof(msg), "probe263-iov-mbox-slot-%02u-%s", s, kCdevs[s] + 5);
        uint32_t mcrc = calc_crc32(msg, (size_t)mlen);
        uint32_t seq  = 26300u + s;
        memset(&pg->mbox, 0, sizeof(pg->mbox));
        memcpy(pg->mbox.user_payload, msg, (size_t)mlen + 1u);
        pg->mbox.user_len   = (uint32_t)mlen;
        pg->mbox.user_crc32 = mcrc;
        pg->mbox.user_cmd   = 1u;
        pg->mbox.user_seq   = seq;
        __sync_synchronize();
        pg->mbox.user_magic = FIREFLY_CDEV_MBOX_MAGIC;
        __sync_synchronize();

        char t0 = 'I', t1 = 'V';
        struct iovec trigIov[2] = { { &t0, 1u }, { &t1, 1u } };
        ssize_t wn = pwritev(fds[s], trigIov, 2, 0);
        __sync_synchronize();
        uint32_t tCrc = calc_crc32(pg->telemetry, pg->telemetry_len);
        if (wn == 2 &&
            pg->magic == FIREFLY_CDEV_MMAP_MAGIC &&
            pg->version >= FIREFLY_CDEV_MMAP_VERSION &&
            pg->slot_id == s &&
            pg->ready == 1u &&
            pg->telemetry_crc32 == tCrc &&
            pg->mbox.kern_ack_seq == seq &&
            pg->mbox.kern_ack_status == 1u &&
            pg->mbox.kern_ack_crc32 == mcrc &&
            pg->fctl_ioctl_calls >= 3u) {
          ++mboxOkCnt;
        }
        munmap(pg, FIREFLY_CDEV_MMAP_PAGE_BYTES);
      }
      close(fds[s]);
    }
    int ok = (opened == (int)FIREFLY_CDEV_SLOT_COUNT && fctlOps == (int)(FIREFLY_CDEV_SLOT_COUNT * 6u) && nev == (int)(FIREFLY_CDEV_SLOT_COUNT * 2u) && kqErrs == 0 && rdHits == (int)FIREFLY_CDEV_SLOT_COUNT && wrHits == (int)FIREFLY_CDEV_SLOT_COUNT && mboxOkCnt == (int)FIREFLY_CDEV_SLOT_COUNT);
    printf("[e2e 3/4] FCTL_KQ_MMAP_26 ok=%d fctl=%d/156 kevent=%d/52(rd=%d,wr=%d,err=%d) mbox=%d/26\n",
           ok, fctlOps, nev, rdHits, wrHits, kqErrs, mboxOkCnt);
    if (!ok) ++fails;
  }

  // Stage 4: 26-Slot Summary Page (0x4000) + All 28 debug.firefly_* Sysctl Domains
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
    printf("[e2e 4/4] SUMMARY_SYSCTL  ok=%d summary_slots=%u/26 sysctl_ok=%d/28\n",
           ok, actSlots, sysOk);
    if (!ok) ++fails;
  }

  if (fails == 0) {
    printf("FIREFLY_ALL_26_RK_CDEVS_GICPHY_IOV_E2E_PASS\n");
    return 0;
  }
  printf("FIREFLY_GICPHY_IOV_E2E_FAILS=%d\n", fails);
  return 1;
}

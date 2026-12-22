#define _DARWIN_C_SOURCE 1
// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-gictmr64-e2e.c: Probe 275 38th /dev/rk* Kernel Driver & 64-Bit Dual-Arena Architecture E2E
//                         8-Unit ARM GIC-600 Fabric (GICD@fe600000 + 2xGITS@fe640000/fe660000 + 5xOnline GICR),
//                         8-Unit 24 MHz Precision Timer (6xRKTIMER@feae0000) + DesignWare WDT0@feaf0000 + FPST Pstore@314c0000,
//                         6-Unit 4xCluster GRF + HWSPINLOCK Slot-60 + 956 KiB Multimedia SysSRAM &
//                         64-Bit 0x3fffffffffULL Dual-Arena (0x31400000 + 0x31500000, slot 37 @ 0x31514000, major 0x3b minor-1 mux)
//                         38/38 /dev/rk* VFS/Mach-VM (304/304) + *at()/flock (304/304) + iov (228/228) + GCD/kqueue (76/76) + 40/40 sysctl

#include "Rk3588GicTmrWdt64.h"
#include "../Rk3588NocQos/Rk3588NocQos.h"

#include <dispatch/dispatch.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <mach/vm_region.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/event.h>
#include <sys/file.h>
#include <sys/filio.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/param.h>
#include <sys/select.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/ttycom.h>
#include <sys/uio.h>
#include <unistd.h>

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
  size_t len = sizeof(buf);
  memset(buf, 0, sizeof(buf));
  return (sysctlbyname(name, buf, &len, NULL, 0) == 0 && len > 8u) ? 1 : 0;
}

static const char *kCdevs[FIREFLY_CDEV_SLOT_COUNT] = {
  "/dev/rknpu",      "/dev/rkrga",     "/dev/rkvpu",    "/dev/rkjpegd",
  "/dev/rkdma",      "/dev/rkrga2",    "/dev/rkiep",    "/dev/rkvenc",
  "/dev/rkvdec",     "/dev/rkav1d",    "/dev/rkwireless","/dev/rkgmac",
  "/dev/rkusb",      "/dev/rkpciesata","/dev/rksdmmc",  "/dev/rkspdif",
  "/dev/rkvdpu121",  "/dev/rktypecdp", "/dev/rkvi",     "/dev/rkboardio",
  "/dev/rkfabric",   "/dev/rksensors", "/dev/rknocqos", "/dev/rkiommu",
  "/dev/rkpmucru",   "/dev/rkgicphy",  "/dev/rkemmcphy","/dev/rksramcpu",
  "/dev/rkvodphy",   "/dev/rkvopusb",  "/dev/rkgpuaud", "/dev/rkpvtmcap",
  "/dev/rkmipivi64", "/dev/rkusbsys64","/dev/rkphpaud64","/dev/rkcrupll64", "/dev/rkpinnoc64", "/dev/rkgictmr64"
};

static const char *kSysctls[40] = {
  "debug.firefly_npu",      "debug.firefly_rga",     "debug.firefly_vpu",      "debug.firefly_jpegd",
  "debug.firefly_dma",      "debug.firefly_rga2",    "debug.firefly_iep",      "debug.firefly_venc",
  "debug.firefly_vdec",     "debug.firefly_av1d",    "debug.firefly_wireless", "debug.firefly_iommu",
  "debug.firefly_sensors",  "debug.firefly_dvfs",    "debug.firefly_trng",     "debug.firefly_usb",
  "debug.firefly_gmac",     "debug.firefly_pciesata","debug.firefly_sdmmc",    "debug.firefly_spdif",
  "debug.firefly_vdpu121",  "debug.firefly_typecdp", "debug.firefly_vi",       "debug.firefly_boardio",
  "debug.firefly_fabric",   "debug.firefly_nocqos",  "debug.firefly_pmucru",   "debug.firefly_gicphy",
  "debug.firefly_emmcphy",  "debug.firefly_sramcpu", "debug.firefly_vodphy",   "debug.firefly_vopusb",
  "debug.firefly_gpuaud",   "debug.firefly_pvtmcap", "debug.firefly_mipivi64", "debug.firefly_usbsys64",
  "debug.firefly_phpaud64", "debug.firefly_crupll64", "debug.firefly_pinnoc64", "debug.firefly_gictmr64"
};

int main(void) {
  int fails = 0;

  for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
    int wfd = open(kCdevs[s], O_RDWR);
    if (wfd >= 0) {
      char wb[32];
      (void)pread(wfd, wb, sizeof(wb), 0);
      close(wfd);
    }
  }

  // Stage 1: Rk3588GicTmrWdt64 Hardware Introspection — 8-GIC600, 8-RKTIMER/WDT0/Pstore, 6-ClusterGRF/HWLOCK60/SysSRAM & 0x3fffffffffULL
  {
    int fd = open("/dev/rkgictmr64", O_RDWR);
    FireflyGicTmr64Info info;
    FireflyGicTmr64BenchReq breq;
    memset(&info, 0, sizeof(info));
    memset(&breq, 0, sizeof(breq));
    breq.iters = 4u;
    int rcBench = (fd >= 0) ? ioctl(fd, FIREFLY_GICTMR64_IOC_AUDIT_BENCH, &breq) : -1;
    int rcInfo  = (fd >= 0) ? ioctl(fd, FIREFLY_GICTMR64_IOC_INFO, &info) : -1;
    char tbuf[1024];
    memset(tbuf, 0, sizeof(tbuf));
    ssize_t rn = (fd >= 0) ? pread(fd, tbuf, sizeof(tbuf) - 1u, 0) : -1;
    struct stat sb;
    memset(&sb, 0, sizeof(sb));
    int muxOk = (fd >= 0 && fstat(fd, &sb) == 0 && S_ISCHR(sb.st_mode) && ((uint32_t)sb.st_rdev & 0xffffffu) == 1u) ? 1 : 0;
    struct statfs sfs;
    memset(&sfs, 0, sizeof(sfs));
    int fsOk = (fd >= 0 && fstatfs(fd, &sfs) == 0 && strcmp(sfs.f_fstypename, "devfs") == 0) ? 1 : 0;
    if (fd >= 0) close(fd);

    int ok = (rcBench == 0 && rcInfo == 0 && rn > 64 && fsOk == 1 && muxOk == 1 &&
              info.magic == FIREFLY_GICTMR64_MAGIC && info.ready == 1u &&
              info.gic_ok == 8u && info.gic_mask == 0xffu && info.gicd_iidr == 0x0201743bu && info.gicd_intids == 512u &&
              info.gits_iidr[0] == 0x0201743bu && info.gits_iidr[1] == 0x0201743bu &&
              info.gicr_awake_mask == 0x1fu && info.gicr_sgi_ppi_tot >= 60u &&
              info.tmr_ok == 8u && info.tmr_mask == 0xffu && info.cntfrq_hz == 24000000u && info.rktimer_mask == 0x3fu &&
              info.wdt_comp_ver == 0x3131302au && info.wdt_comp_type == 0x44570120u && info.pstore_magic != 0xffffffffu &&
              info.topo_ok == 6u && info.topo_mask == 0x3fu && info.hwlock_slot60_ok == 1u && info.syssram_crc32 != 0u &&
              info.cdev_slot_count >= 38u && info.cdev_slot_id == 37u &&
              info.cdev_slot_phys == 0x31514000u &&
              info.cdev_arena0_phys == 0x31400000u && info.cdev_arena1_phys == 0x31500000u &&
              info.cdev_summary_phys == 0x314d0000u &&
              (info.cdev_full64_mask & 0x3fffffffffULL) == 0x3fffffffffULL);
    printf("[e2e 1/4] GICTMR64_GIC8_TMR8_TOPO6 ok=%d rdev=0x%x gic=%u/8(0x%x,iidr=0x%x,int=%u,r=0x%x,sgi=%u) tmr=%u/8(0x%x,hz=%u,rk=0x%x,wdt=0x%x/0x%x,pst=0x%x) topo=%u/6(0x%x,lk60=%u,sram=0x%08x) arena64=0x%010llx(s37=0x%x) devfs=%d us=%u crc=0x%08x\n",
           ok, (unsigned)sb.st_rdev, info.gic_ok, info.gic_mask, info.gicd_iidr, info.gicd_intids, info.gicr_awake_mask, info.gicr_sgi_ppi_tot,
           info.tmr_ok, info.tmr_mask, info.cntfrq_hz, info.rktimer_mask, info.wdt_comp_ver, info.wdt_comp_type, info.pstore_magic,
           info.topo_ok, info.topo_mask, info.hwlock_slot60_ok, info.syssram_crc32,
           (unsigned long long)info.cdev_full64_mask, info.cdev_slot_phys, fsOk, breq.elapsed_us, breq.crc32);
    if (!ok) ++fails;
  }

  // Stage 2: 38/38 Dual-Arena 64-Bit (0x3fffffffffULL) POSIX poll()/select()/O_ASYNC-SIGIO/lseek + Mach VM + RW FMBX v275 (304/304 ops)
  {
    int pollVfsOps = 0;
    int uniqRdev = 0;
    uint64_t arena64Mask = 0ULL;
    uint32_t slot37Phys = 0u;
    dev_t rdevs[FIREFLY_CDEV_SLOT_COUNT];
    memset(rdevs, 0, sizeof(rdevs));
    const int myPid = (int)getpid();
    const int myPgrp = (int)getpgrp();

    sigset_t blkIo, oldMask;
    sigemptyset(&blkIo);
    sigaddset(&blkIo, SIGIO);
    (void)sigprocmask(SIG_BLOCK, &blkIo, &oldMask);

    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      int fd = open(kCdevs[s], O_RDWR);
      if (fd < 0) continue;

      struct stat sb;
      memset(&sb, 0, sizeof(sb));
      if (fstat(fd, &sb) == 0 && S_ISCHR(sb.st_mode) && ((sb.st_mode & 0666) == 0666) && sb.st_rdev != 0) {
        int dupR = 0;
        for (uint32_t j = 0; j < s; ++j) {
          if (rdevs[j] == sb.st_rdev) dupR = 1;
        }
        rdevs[s] = sb.st_rdev;
        if (!dupR) ++uniqRdev;
      }

      struct pollfd pfd = { fd, POLLIN | POLLOUT, 0 };
      if (poll(&pfd, 1, 50) == 1 && (pfd.revents & (POLLIN | POLLOUT)) == (POLLIN | POLLOUT)) ++pollVfsOps;

      fd_set rfds, wfds;
      FD_ZERO(&rfds); FD_ZERO(&wfds);
      FD_SET(fd, &rfds); FD_SET(fd, &wfds);
      struct timeval tv = { 0, 50000 };
      if (select(fd + 1, &rfds, &wfds, NULL, &tv) >= 1 && FD_ISSET(fd, &rfds) && FD_ISSET(fd, &wfds)) ++pollVfsOps;

      int asyncOn = 1, asyncOff = 0, own = 0, pgid = -myPgrp;
      if (fcntl(fd, F_SETOWN, myPid) == 0 && (fcntl(fd, F_GETOWN, 0) == -myPid || fcntl(fd, F_GETOWN, 0) == -myPgrp) &&
          ioctl(fd, TIOCSPGRP, &myPgrp) == 0 && ioctl(fd, TIOCGPGRP, &own) == 0 && own == myPgrp &&
          fcntl(fd, F_SETOWN, pgid) == 0 && ioctl(fd, FIOASYNC, &asyncOn) == 0 &&
          ioctl(fd, FIOASYNC, &asyncOff) == 0) {
        ++pollVfsOps;
      }

      char hbuf[64];
      memset(hbuf, 0, sizeof(hbuf));
      if (lseek(fd, 0, SEEK_SET) == 0 && read(fd, hbuf, 32) > 8 && lseek(fd, 4, SEEK_SET) == 4) ++pollVfsOps;

      int nbio = 1, nbOff = 0;
      if (ioctl(fd, FIONBIO, &nbio) == 0 && ioctl(fd, FIONBIO, &nbOff) == 0) ++pollVfsOps;

      FireflyCdevMmapPage *pg = (FireflyCdevMmapPage *)mmap(
          NULL, FIREFLY_CDEV_MMAP_PAGE_BYTES, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
      if (pg != MAP_FAILED) {
        vm_address_t rAddr = (vm_address_t)pg;
        vm_size_t rSize = 0;
        vm_region_basic_info_data_64_t rInfo;
        memset(&rInfo, 0, sizeof(rInfo));
        mach_msg_type_number_t rCnt = VM_REGION_BASIC_INFO_COUNT_64;
        mach_port_t objName = MACH_PORT_NULL;
        if (vm_region_64(mach_task_self(), &rAddr, &rSize, VM_REGION_BASIC_INFO_64,
                         (vm_region_info_t)&rInfo, &rCnt, &objName) == KERN_SUCCESS &&
            rSize >= FIREFLY_CDEV_MMAP_PAGE_BYTES &&
            (rInfo.protection & (VM_PROT_READ | VM_PROT_WRITE)) == (VM_PROT_READ | VM_PROT_WRITE)) {
          ++pollVfsOps;
        }
        char vec = 0;
        if (madvise((void *)pg, FIREFLY_CDEV_MMAP_PAGE_BYTES, MADV_WILLNEED) == 0 &&
            msync((void *)pg, FIREFLY_CDEV_MMAP_PAGE_BYTES, MS_SYNC) == 0 &&
            mincore((const void *)pg, FIREFLY_CDEV_MMAP_PAGE_BYTES, &vec) == 0) {
          ++pollVfsOps;
        }

        char msg[96];
        int mLen = snprintf(msg, sizeof(msg), "PROBE275-GICTMR64-SLOT-%02u-%s", s, kCdevs[s] + 5);
        uint32_t mCrc = calc_crc32(msg, (size_t)mLen);
        uint32_t mSeq = 27500u + s;
        memset(&pg->mbox, 0, sizeof(pg->mbox));
        memcpy(pg->mbox.user_payload, msg, (size_t)mLen + 1u);
        pg->mbox.user_len   = (uint32_t)mLen;
        pg->mbox.user_crc32 = mCrc;
        pg->mbox.user_cmd   = 1u;
        pg->mbox.user_seq   = mSeq;
        __sync_synchronize();
        pg->mbox.user_magic = FIREFLY_CDEV_MBOX_MAGIC;
        __sync_synchronize();
        const char trig = 'G';
        if (pwrite(fd, &trig, 1u, 0) == 1 &&
            pg->magic == FIREFLY_CDEV_MMAP_MAGIC &&
            pg->version >= 275u &&
            pg->slot_id == s &&
            pg->page_phys == firefly_cdev_slot_phys(s) &&
            pg->mbox.kern_ack_seq == mSeq &&
            pg->mbox.kern_ack_status == 1u &&
            pg->mbox.kern_ack_crc32 == mCrc) {
          ++pollVfsOps;
          arena64Mask |= (1ULL << s);
          if (s == 37u) slot37Phys = pg->page_phys;
        }
        (void)munmap(pg, FIREFLY_CDEV_MMAP_PAGE_BYTES);
      }
      close(fd);
    }
    (void)sigprocmask(SIG_SETMASK, &oldMask, NULL);

    int expOps = (int)(FIREFLY_CDEV_SLOT_COUNT * 8u);
    int ok = (pollVfsOps == expOps && uniqRdev == (int)FIREFLY_CDEV_SLOT_COUNT &&
              arena64Mask == FIREFLY_CDEV_FULL_MASK_U64 && slot37Phys == 0x31514000u);
    printf("[e2e 2/4] DUALARENA64_VM_38 ok=%d poll_vfs_ops=%d/%d uniq_rdev=%d/%u mask64=0x%010llx slot37_phys=0x%08x\n",
           ok, pollVfsOps, expOps, uniqRdev, FIREFLY_CDEV_SLOT_COUNT,
           (unsigned long long)arena64Mask, slot37Phys);
    if (!ok) ++fails;
  }

  // Stage 3: 38/38 POSIX *at()+flock (304/304), iovec (228/228), GCD (76/76) & kqueue (76/76)
  {
    int dfd = open("/dev", O_RDONLY | O_DIRECTORY);
    int atOps = 0, iovOps = 0, kqHits = 0;
    __block int gcdHits = 0;
    dispatch_queue_t gq = dispatch_queue_create("org.firefly.gictmr64.gcd", DISPATCH_QUEUE_SERIAL);
    char w0[11] = "GIC600_8X8", w1[13] = "RKTIMER6_WDT", w2[9] = "HWLOCK60", w3[15] = "ARENA64_38SLOT";
    struct iovec wIov[4]  = { {w0, sizeof(w0)}, {w1, sizeof(w1)}, {w2, sizeof(w2)}, {w3, sizeof(w3)} };
    struct iovec pwIov[4] = { {w0, 8u}, {w1, 10u}, {w2, 7u}, {w3, 11u} };

    int fds[FIREFLY_CDEV_SLOT_COUNT];
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) fds[s] = -1;

    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      const char *rel = kCdevs[s] + 5;
      if (dfd >= 0 && faccessat(dfd, rel, R_OK | W_OK, 0) == 0) ++atOps;
      struct stat sb;
      memset(&sb, 0, sizeof(sb));
      if (dfd >= 0 && fstatat(dfd, rel, &sb, 0) == 0 && S_ISCHR(sb.st_mode) && ((sb.st_mode & 0666) == 0666)) {
        ++atOps;
        ++iovOps;
      }
      int afd = (dfd >= 0) ? openat(dfd, rel, O_RDWR | O_CLOEXEC) : -1;
      if (afd >= 0) {
        if ((fcntl(afd, F_GETFD) & FD_CLOEXEC) != 0) ++atOps;
        int df2 = fcntl(afd, F_DUPFD_CLOEXEC, 48);
        if (df2 >= 48) {
          ++atOps;
          if ((fcntl(df2, F_GETFD) & FD_CLOEXEC) != 0) ++atOps;
          close(df2);
        }
        if (flock(afd, LOCK_EX | LOCK_NB) == 0) ++atOps;
        if (flock(afd, LOCK_SH | LOCK_NB) == 0) ++atOps;
        if (flock(afd, LOCK_UN) == 0) ++atOps;

        char fp[MAXPATHLEN];
        memset(fp, 0, sizeof(fp));
        if (fcntl(afd, F_GETPATH, fp) == 0 && strstr(fp, rel) != NULL) ++iovOps;
        char r0[7] = {}, r1[5] = {}, r2[9] = {}, r3[11] = {};
        struct iovec rIov[4] = { {r0, 7u}, {r1, 5u}, {r2, 9u}, {r3, 11u} };
        (void)lseek(afd, 0, SEEK_SET);
        if (readv(afd, rIov, 4) == 32) ++iovOps;
        char p0[6] = {}, p1[6] = {}, p2[4] = {}, p3[4] = {};
        struct iovec prIov[4] = { {p0, 6u}, {p1, 6u}, {p2, 4u}, {p3, 4u} };
        if (preadv(afd, prIov, 4, 4) == 20) ++iovOps;
        if (writev(afd, wIov, 4) == 48) ++iovOps;
        if (pwritev(afd, pwIov, 4, 0) == 36) ++iovOps;

        dispatch_semaphore_t rSem = dispatch_semaphore_create(0), wSem = dispatch_semaphore_create(0);
        __block int rf = 0, wf = 0;
        dispatch_source_t rs = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)afd, 0, gq);
        dispatch_source_t ws = dispatch_source_create(DISPATCH_SOURCE_TYPE_WRITE, (uintptr_t)afd, 0, gq);
        dispatch_source_set_event_handler(rs, ^{ if (!rf) { rf = 1; if (dispatch_source_get_data(rs) > 0) ++gcdHits; dispatch_source_cancel(rs); dispatch_semaphore_signal(rSem); } });
        dispatch_source_set_event_handler(ws, ^{ if (!wf) { wf = 1; ++gcdHits; dispatch_source_cancel(ws); dispatch_semaphore_signal(wSem); } });
        dispatch_resume(rs); dispatch_resume(ws);
        (void)dispatch_semaphore_wait(rSem, dispatch_time(DISPATCH_TIME_NOW, 400000000LL));
        (void)dispatch_semaphore_wait(wSem, dispatch_time(DISPATCH_TIME_NOW, 400000000LL));
        dispatch_source_cancel(rs); dispatch_source_cancel(ws);
        fds[s] = afd;
      }
    }
    if (dfd >= 0) close(dfd);

    int kq = kqueue();
    struct kevent chg[FIREFLY_CDEV_SLOT_COUNT * 2u], evs[FIREFLY_CDEV_SLOT_COUNT * 2u];
    memset(chg, 0, sizeof(chg));
    memset(evs, 0, sizeof(evs));
    unsigned nchg = 0u;
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      if (fds[s] < 0) continue;
      EV_SET(&chg[nchg++], (uintptr_t)fds[s], EVFILT_READ,  EV_ADD | EV_ENABLE, 0, 0, NULL);
      EV_SET(&chg[nchg++], (uintptr_t)fds[s], EVFILT_WRITE, EV_ADD | EV_ENABLE, 0, 0, NULL);
    }
    struct timespec ts = { 0, 200000000L };
    int nev = (kq >= 0 && nchg == FIREFLY_CDEV_SLOT_COUNT * 2u) ? kevent(kq, chg, (int)nchg, evs, (int)nchg, &ts) : 0;
    for (int i = 0; i < nev; ++i) {
      if ((evs[i].flags & EV_ERROR) == 0 && evs[i].data >= 1) ++kqHits;
    }
    if (kq >= 0) close(kq);
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      if (fds[s] >= 0) close(fds[s]);
    }

    int expAt  = (int)(FIREFLY_CDEV_SLOT_COUNT * 8u);
    int expIov = (int)(FIREFLY_CDEV_SLOT_COUNT * 6u);
    int expEv  = (int)(FIREFLY_CDEV_SLOT_COUNT * 2u);
    int ok = (atOps == expAt && iovOps == expIov && gcdHits == expEv && kqHits == expEv);
    printf("[e2e 3/4] AT_IOV_GCD_KQ_38  ok=%d at_flock=%d/%d iov=%d/%d gcd=%d/%d kevent=%d/%d\n",
           ok, atOps, expAt, iovOps, expIov, gcdHits, expEv, kqHits, expEv);
    if (!ok) ++fails;
  }

  // Stage 4: 64-Slot FireflyCdevSummaryPage @ 0x314d0000 (verifying slot 37 rkgictmr64 @ 0x31514000) & All 40/40 sysctl debug.firefly_*
  {
    int sfd = open("/dev/rknocqos", O_RDONLY);
    uint32_t activeSlots = 0u, s37Phys = 0u;
    int sumOk = 0;
    if (sfd >= 0) {
      const uint8_t *two = (const uint8_t *)mmap(
          NULL, FIREFLY_CDEV_MMAP_PAGE_BYTES * 2u, PROT_READ, MAP_SHARED, sfd, 0);
      if (two != MAP_FAILED) {
        const FireflyCdevSummaryPage *sp = (const FireflyCdevSummaryPage *)(two + FIREFLY_CDEV_MMAP_PAGE_BYTES);
        activeSlots = sp->active_slots;
        s37Phys = sp->slots[37].page_phys;
        sumOk = (sp->magic == FIREFLY_CDEV_SUMMARY_MAGIC &&
                 sp->version >= 275u &&
                 sp->slot_count == FIREFLY_CDEV_SLOT_COUNT &&
                 sp->active_slots == FIREFLY_CDEV_SLOT_COUNT &&
                 sp->slots[37].slot_id == 37u &&
                 sp->slots[37].page_phys == 0x31514000u &&
                 sp->slots[37].ready == 1u &&
                 strcmp(sp->slots[37].dev_name, "rkgictmr64") == 0) ? 1 : 0;
        (void)munmap((void *)two, FIREFLY_CDEV_MMAP_PAGE_BYTES * 2u);
      }
      close(sfd);
    }

    int sysOk = 0;
    const int nSys = (int)(sizeof(kSysctls) / sizeof(kSysctls[0]));
    for (int i = 0; i < nSys; ++i) {
      if (check_sysctl_ok(kSysctls[i])) ++sysOk;
    }
    int ok = (sumOk == 1 && sysOk == nSys);
    printf("[e2e 4/4] SUMMARY64_SYS40   ok=%d summary_slots=%u/%u slot37_phys=0x%08x sysctl_ok=%d/%d\n",
           ok, activeSlots, FIREFLY_CDEV_SLOT_COUNT, s37Phys, sysOk, nSys);
    if (!ok) ++fails;
  }

  if (fails == 0) {
    printf("FIREFLY_ALL_38_RK_CDEVS_GICTMR64_DUALARENA_E2E_PASS\n");
    return 0;
  }
  printf("FIREFLY_GICTMR64_DUALARENA_E2E_FAILED fails=%d\n", fails);
  return 1;
}

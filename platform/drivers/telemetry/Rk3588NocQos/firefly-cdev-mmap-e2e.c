// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-cdev-mmap-e2e.c: Full 24/25 /dev/rk* Darwin POSIX VFS (select+read+EOF+write),
//                          Zero-Copy 16 KiB SYS_mmap Shared Page Matrix & 26-Domain sysctl E2E Suite
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/select.h>
#include <sys/sysctl.h>
#include <unistd.h>

#include "Rk3588NocQos.h"

_Static_assert(sizeof(FireflyCdevMmapPage) == 16384u, "FireflyCdevMmapPage must be 16 KiB");
_Static_assert(sizeof(FireflyCdevSummaryPage) == 16384u, "FireflyCdevSummaryPage must be 16 KiB");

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

int main(void) {
  int fails = 0;

  {
    int fd = open("/dev/rknocqos", O_RDWR);
    FireflyNocQosInfo info;
    FireflyNocQosBenchReq br;
    memset(&info, 0, sizeof(info));
    memset(&br, 0, sizeof(br));
    br.iters = 8u;
    int ok = (fd >= 0 &&
              ioctl(fd, FIREFLY_NOCQOS_IOC_INFO, &info) == 0 &&
              info.magic == FIREFLY_NOCQOS_MAGIC &&
              info.ready == 1u &&
              info.qos_always_on_ok == 9u &&
              info.qos_latch_ok == 1u &&
              info.timer_online_mask == 0x3fu &&
              info.grf_ioc_banks_ok == 16u &&
              ioctl(fd, FIREFLY_NOCQOS_IOC_BENCH, &br) == 0 &&
              br.qos_audited >= 24u &&
              br.mmap_slots_synced == FIREFLY_CDEV_SLOT_COUNT);
    if (fd >= 0) close(fd);
    printf("[e2e 1/4] NOC_QOS_SCMI  ok=%d qos=%u/48(always=%u,latch=%u) scmi=%s(impl=0x%x,clks=%u) tmr=0x%x grf=%u/16 us=%u crc=0x%08x\n",
           ok, br.qos_audited, info.qos_always_on_ok, br.qos_latch_ok,
           info.scmi_vendor, info.scmi_impl_ver, info.scmi_clk_count,
           br.timer_mask, br.grf_banks_ok, br.elapsed_us, br.crc32);
    if (!ok) ++fails;
  }

  {
    int fd = open("/dev/rksensors", O_RDWR);
    FireflySensorsSnapshot snap;
    memset(&snap, 0, sizeof(snap));
    int ok = (fd >= 0 &&
              ioctl(fd, FIREFLY_SENSORS_IOC_SNAPSHOT, &snap) == 0 &&
              snap.magic == FIREFLY_SENSORS_MAGIC &&
              snap.ready == 1u &&
              strstr(snap.sensors_str, "tsadc_ready=1") != NULL &&
              strstr(snap.dvfs_str, "cpub") != NULL);
    if (fd >= 0) close(fd);
    printf("[e2e 2/4] RKSENSORS_DEV ok=%d sensors_len=%u dvfs_len=%u\n",
           ok, snap.sensors_len, snap.dvfs_len);
    if (!ok) ++fails;
  }

  static const char *kCdevs[FIREFLY_CDEV_SLOT_COUNT] = {
    "/dev/rknpu",      "/dev/rkrga",     "/dev/rkvpu",    "/dev/rkjpegd",
    "/dev/rkdma",      "/dev/rkrga2",    "/dev/rkiep",    "/dev/rkvenc",
    "/dev/rkvdec",     "/dev/rkav1d",    "/dev/rkwireless","/dev/rkgmac",
    "/dev/rkusb",      "/dev/rkpciesata","/dev/rksdmmc",  "/dev/rkspdif",
    "/dev/rkvdpu121",  "/dev/rktypecdp", "/dev/rkvi",     "/dev/rkboardio",
    "/dev/rkfabric",   "/dev/rksensors", "/dev/rknocqos",  "/dev/rkiommu",
    "/dev/rkpmucru",   "/dev/rkgicphy",   "/dev/rkemmcphy", "/dev/rksramcpu", "/dev/rkvodphy", "/dev/rkvopusb", "/dev/rkgpuaud", "/dev/rkpvtmcap", "/dev/rkmipivi64", "/dev/rkusbsys64", "/dev/rkphpaud64", "/dev/rkcrupll64", "/dev/rkpinnoc64", "/dev/rkgictmr64"
  };

  uint8_t wrPayload[512];
  for (unsigned i = 0; i < sizeof(wrPayload); ++i) {
    wrPayload[i] = (uint8_t)((i * 37u + 0x5au) & 0xffu);
  }

  int vfsMmapPass = 0;
  for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
    int slotOk = 0;
    uint32_t seq0 = 0u, seq1 = 0u, tlen = 0u, phys = 0u;
    ssize_t rFirst = -1, rEof = -1, wBytes = -1;

    for (int att = 0; att < 4 && !slotOk; ++att) {
      if (att > 0) usleep(120000);
      int fd = open(kCdevs[s], O_RDWR);
      if (fd < 0) continue;

      fd_set rfds, wfds;
      FD_ZERO(&rfds); FD_ZERO(&wfds);
      FD_SET(fd, &rfds); FD_SET(fd, &wfds);
      struct timeval tv = { 0, 50000 };
      int sel = select(fd + 1, &rfds, &wfds, NULL, &tv);
      int selOk = (sel >= 1 && FD_ISSET(fd, &rfds) && FD_ISSET(fd, &wfds)) ? 1 : 0;

      const volatile FireflyCdevMmapPage *mp = (const volatile FireflyCdevMmapPage *)mmap(
          NULL, FIREFLY_CDEV_MMAP_PAGE_BYTES, PROT_READ, MAP_SHARED, fd, 0);
      int mapOk = 0;
      if (mp != MAP_FAILED) {
        seq0 = mp->update_seq;
        phys = mp->page_phys;
        tlen = mp->telemetry_len;
        char localCopy[1976];
        if (tlen > 0u && tlen < sizeof(localCopy)) {
          for (uint32_t k = 0; k < tlen; ++k) localCopy[k] = mp->telemetry[k];
          localCopy[tlen] = 0;
          uint32_t crc = calc_crc32(localCopy, tlen);
          mapOk = (mp->magic == FIREFLY_CDEV_MMAP_MAGIC &&
                   mp->version >= FIREFLY_CDEV_MMAP_VERSION &&
                   mp->slot_id == s &&
                   mp->ready == 1u &&
                   crc == mp->telemetry_crc32) ? 1 : 0;
        }
      }

      static uint8_t drainBuf[65536];
      rFirst = read(fd, drainBuf, sizeof(drainBuf));
      rEof = -1;
      if (rFirst > 0) {
        for (int loops = 0; loops < 512; ++loops) {
          ssize_t rn = read(fd, drainBuf, sizeof(drainBuf));
          if (rn == 0) { rEof = 0; break; }
          if (rn < 0) break;
        }
      }

      (void)lseek(fd, 0, SEEK_SET);
      wBytes = write(fd, wrPayload, sizeof(wrPayload));
      int cohOk = 0;
      if (mp != MAP_FAILED) {
        seq1 = mp->update_seq;
        cohOk = (seq1 > seq0) ? 1 : 0;
        if (munmap((void *)(uintptr_t)mp, FIREFLY_CDEV_MMAP_PAGE_BYTES) != 0) cohOk = 0;
      }
      close(fd);

      slotOk = (selOk && mapOk && rFirst > 0 && rEof == 0 &&
                wBytes == (ssize_t)sizeof(wrPayload) && cohOk) ? 1 : 0;
    }

    printf("  [cdev %02u/25] %-16s ok=%d phys=0x%08x read=%zd eof=%zd write=%zd mmap_len=%u seq=%u->%u\n",
           s + 1u, kCdevs[s], slotOk, phys, rFirst, rEof, wBytes, tlen, seq0, seq1);
    if (slotOk) ++vfsMmapPass;
    else ++fails;
  }

  int sumOk = 0;
  {
    int fd = open("/dev/rknocqos", O_RDONLY);
    if (fd >= 0) {
      const uint8_t *twoPages = (const uint8_t *)mmap(
          NULL, FIREFLY_CDEV_MMAP_PAGE_BYTES * 2u, PROT_READ, MAP_SHARED, fd, 0);
      if (twoPages != MAP_FAILED) {
        const FireflyCdevSummaryPage *sp = (const FireflyCdevSummaryPage *)(twoPages + FIREFLY_CDEV_MMAP_PAGE_BYTES);
        sumOk = (sp->magic == FIREFLY_CDEV_SUMMARY_MAGIC &&
                 sp->slot_count == FIREFLY_CDEV_SLOT_COUNT &&
                 sp->active_slots == FIREFLY_CDEV_SLOT_COUNT) ? 1 : 0;
        printf("[e2e 3/4] MMAP_SUMMARY  ok=%d active_slots=%u/26 mmap_calls=%llu sync_calls=%llu\n",
               sumOk, sp->active_slots,
               (unsigned long long)sp->total_mmap_calls,
               (unsigned long long)sp->total_sync_calls);
        (void)munmap((void *)twoPages, FIREFLY_CDEV_MMAP_PAGE_BYTES * 2u);
      }
      close(fd);
    }
  }
  if (!sumOk) ++fails;

  static const char *kSysctls[40] = {
    "debug.firefly_sensors",  "debug.firefly_dvfs",     "debug.firefly_trng",
    "debug.firefly_wireless", "debug.firefly_usb",      "debug.firefly_gmac",
    "debug.firefly_npu",      "debug.firefly_rga",      "debug.firefly_rga2",
    "debug.firefly_vpu",      "debug.firefly_jpegd",    "debug.firefly_dma",
    "debug.firefly_iep",      "debug.firefly_venc",     "debug.firefly_vdec",
    "debug.firefly_av1d",     "debug.firefly_pciesata", "debug.firefly_sdmmc",
    "debug.firefly_spdif",    "debug.firefly_vdpu121",  "debug.firefly_typecdp",
    "debug.firefly_vi",       "debug.firefly_boardio",  "debug.firefly_fabric",
    "debug.firefly_nocqos", "debug.firefly_iommu", "debug.firefly_pmucru", "debug.firefly_gicphy", "debug.firefly_emmcphy", "debug.firefly_sramcpu", "debug.firefly_vodphy", "debug.firefly_vopusb", "debug.firefly_gpuaud", "debug.firefly_pvtmcap", "debug.firefly_mipivi64", "debug.firefly_usbsys64", "debug.firefly_phpaud64", "debug.firefly_crupll64", "debug.firefly_pinnoc64", "debug.firefly_gictmr64"
  };
  int scOk = 0;
  for (int i = 0; i < (int)(sizeof(kSysctls) / sizeof(kSysctls[0])); ++i) {
    if (check_sysctl_ok(kSysctls[i])) ++scOk;
    else fprintf(stderr, "Missing sysctl: %s\n", kSysctls[i]);
  }
  printf("[e2e 4/4] MATRIX_AUDIT  cdevs_vfs_mmap=%d/25 summary=%d sysctl=%d/30 fails=%d\n",
         vfsMmapPass, sumOk, scOk, fails);
  if (vfsMmapPass != (int)FIREFLY_CDEV_SLOT_COUNT || !sumOk || scOk != (int)(sizeof(kSysctls) / sizeof(kSysctls[0])) || fails != 0) return 11;
  printf("FIREFLY_ALL_23_RK_CDEVS_VFS_MMAP_E2E_PASS\n");
  return 0;
}

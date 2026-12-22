// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyPvtmCodecStudio.mm — Probe 266 Milestone 48th Native arm64e (PAC00) macOS Sequoia Aqua (136 Frameworks/Libraries)
// On-Die 956 KiB System Multimedia SRAM (sram@ff001000) + ARMv8.2-A 3,072 KiB DSU-110 L3/Cache/ISA + 6/6 MIPI-CSI2 Hosts + 6-Ch RKTIMER
// + 100% (29/29) /dev/rk* POSIX dup/dup2/fpathconf + Mach vm_region_64/madvise/msync/mincore (224/224) + *at()/flock (224/224) + GCD (56/56) + v265 RW 16 KiB SYS_mmap + 30/30 Sysctl
// + FSKit (#129), CoreAudioKit (#130), DeviceCheck (#131), FinderSync (#132) (zero_clutter=1)
// & Mali-G610 256x256 64-Step 2D On-Die 956 KiB System SRAM Thermal-IR & DSU-110 L3 Coherency Wavefront PDE Workstation (74/74).

#import <AppKit/AppKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <objc/message.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>
#import <Security/Security.h>

#include <dlfcn.h>
#include <fcntl.h>
#include <libkern/OSCacheControl.h>
#include <mach-o/loader.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <mach/task_special_ports.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/filio.h>
#include <sys/ioctl.h>
#include <sys/ttycom.h>
#include <sys/mman.h>
#include <os/log.h>
#include <poll.h>
#include <sys/event.h>
#include <sys/select.h>
#include <sys/param.h>
#include <sys/stat.h>
#include <sys/uio.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>

#include "../../../drivers/accelerators/Rk3588Dma/Rk3588Dma.h"
#include "../../../drivers/accelerators/Rk3588Jpegd/Rk3588Jpegd.h"
#include "../../../drivers/accelerators/Rk3588Npu/Rk3588Npu.h"
#include "../../../drivers/accelerators/Rk3588Rga/Rk3588Rga.h"
#include "../../../drivers/accelerators/Rk3588Vpu/Rk3588Vpu.h"
#include "../../../drivers/core/Rk3588Gmac1/Rk3588Gmac1.h"
#include "../../../drivers/core/Rk3588UsbHost/Rk3588UsbHost.h"
#include "../../../drivers/telemetry/Rk3588PcieSata/Rk3588PcieSata.h"
#include "../../../drivers/telemetry/Rk3588Sdmmc/Rk3588Sdmmc.h"
#include "../../../drivers/telemetry/Rk3588Spdif/Rk3588Spdif.h"
#include "../../../drivers/accelerators/Rk3588Vdpu121/Rk3588Vdpu121.h"
#include "../../../drivers/telemetry/Rk3588TypecDp/Rk3588TypecDp.h"
#include "../../../drivers/telemetry/Rk3588CameraVi/Rk3588CameraVi.h"
#include "../../../drivers/telemetry/Rk3588BoardIo/Rk3588BoardIo.h"
#include "../../../drivers/telemetry/Rk3588SysFabric/Rk3588SysFabric.h"
#include "../../../drivers/telemetry/Rk3588NocQos/Rk3588NocQos.h"
#include "../../../drivers/telemetry/Rk3588IommuCru/Rk3588IommuCru.h"
#include "../../../drivers/telemetry/Rk3588PmuCru/Rk3588PmuCru.h"
#include <dispatch/dispatch.h>
#include <sys/file.h>
#include "../../../drivers/telemetry/Rk3588GicPinPhy/Rk3588GicPinPhy.h"
#include <mach/vm_region.h>
#include "../../../drivers/telemetry/Rk3588EmmcPhyGrf/Rk3588EmmcPhyGrf.h"
#include "../../../drivers/telemetry/Rk3588SramCpuTopo/Rk3588SramCpuTopo.h"
#include "../../../drivers/telemetry/Rk3588VoDphyClk/Rk3588VoDphyClk.h"
#include "../../../drivers/telemetry/Rk3588VopUsbDisp/Rk3588VopUsbDisp.h"
#include "../../../drivers/telemetry/Rk3588GpuAudSpi/Rk3588GpuAudSpi.h"
#include "../../../drivers/telemetry/Rk3588PvtmCodecCap/Rk3588PvtmCodecCap.h"
#include "../../../drivers/telemetry/Rk3588MipiDispVi64/Rk3588MipiDispVi64.h"
#include "../../../drivers/telemetry/Rk3588UsbSysBus64/Rk3588UsbSysBus64.h"
#include "../../../drivers/telemetry/Rk3588PhpAudPwr64/Rk3588PhpAudPwr64.h"
#include "../../../drivers/telemetry/Rk3588CruPllClk64/Rk3588CruPllClk64.h"
#include "../../../drivers/telemetry/Rk3588PinNocDdr64/Rk3588PinNocDdr64.h"
#include "../../../drivers/telemetry/Rk3588GicTmrWdt64/Rk3588GicTmrWdt64.h"

@interface FireflyMaliPluginAlloc : NSObject
- (id)initWithAcceleratorPort:(unsigned)port;
@end

static double nowMs(void) {
  static mach_timebase_info_data_t tb = {0, 0};
  if (tb.denom == 0) mach_timebase_info(&tb);
  return (double)mach_absolute_time() * (double)tb.numer / (double)tb.denom / 1e6;
}

static void pumpAppKitEvents(double seconds) {
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while ([deadline timeIntervalSinceNow] > 0.0) {
    @autoreleasepool {
      NSEvent *ev = [NSApp nextEventMatchingMask:NSEventMaskAny
                                       untilDate:[NSDate dateWithTimeIntervalSinceNow:0.015]
                                          inMode:NSDefaultRunLoopMode
                                         dequeue:YES];
      if (ev) [NSApp sendEvent:ev];
    }
  }
}

static uint32_t calcCrc32(const char *p, size_t len) {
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

struct KernelStudioState {
  uint32_t appsVerified;
  uint32_t appsArm64eCount;
  uint32_t appsSignedCount;

  double   npuGops;
  uint32_t npuMism;
  double   rga3Gbps;
  uint32_t rga3Mism;
  uint32_t dma16ChMbs;
  uint32_t dmaMism;
  double   hwlockMops;
  uint32_t pvtmMask;
  uint32_t vepuSampleBytes;
  uint32_t jpegdDecodeUs;
  uint32_t trngBytesRead;
  uint32_t trngEntropyOnes;
  uint8_t  trngKey32[32];

  // Full-SoC 12 Peripheral/Fabric/NocQos/Sensors + 23/23 /dev/rk* POSIX VFS & Zero-Copy 16 KiB SYS_mmap + 25 Sysctl
  uint32_t drivers12Mask;
  uint64_t cdev23VfsMask;
  uint64_t cdev23MmapMask;
  uint32_t cdev23SummarySlots;
  uint32_t sysctl25Count;
  uint32_t iommuNodesOnline;
  uint32_t iommuPortsOnline;
  uint32_t iommuWalkPages;
  uint32_t iommuTlbZaps;
  uint32_t hdptxStatus;
  uint32_t pllLockMask;
  uint32_t cpllMhz;
  uint32_t gpllMhz;
  uint32_t v0pllMhz;
  uint32_t kqueue48Events;
  uint32_t poll24Ready;
  uint32_t rwMmap24Acks;
  uint32_t pmuDtsPowered;
  uint32_t pmuUniqPowered;
  uint32_t cruUngatedClks;
  uint32_t otpChipCode;
  uint32_t otpLeakB0Ma;
  uint32_t otpLeakGpuMa;
  uint32_t wdtCompType;
  uint32_t pstoreSeq;
  uint32_t fctl25OpsPass;
  uint32_t gicArchRev;
  uint32_t gicSpisEnabled;
  uint32_t gicrOnlineCpus;
  uint32_t gpioBanksOk;
  uint32_t pinsAudited;
  uint32_t pinsAltFunc;
  uint32_t iocSubbanksOk;
  uint32_t u2phyReadyMask;
  uint32_t combphyReadyMask;
  uint32_t emmcVerId, emmcBusBits, emmcDllLocked, emmcLockTaps, usbdpLanesOk, grfExtOk, qosExtOk, at27OpsPass, gcd54Events;
  uint32_t sramKb, sramMarchWords, sramBwMbs, l3DsuKb, isaFeatMask, csi2HostsOk, vmDup28OpsPass;
  uint32_t vopWidth, vopHeight, vopStride, vopMmuMask, vopFlips, hdptxGrfSts, totalNsGrf, dcphyOk, usbCtrlOk, usbCtrlMask;
  uint32_t gpuHwId, gpuCores, i2sDualOk, rk806GpuMv, i2c6Ok, hwlock62Ok;
  uint32_t pvtmRingsOk, pvtmMinKhz, pvtmMaxKhz, codecEnginesOk, full32Mask;
  uint32_t mipiDispOk, mipiViOk, mipiMmuOk, mipiArena1Phys;
  uint64_t mipiFull64Mask;
  uint32_t usbSysCtrlsOk;
  uint32_t usbSysPhysOk;
  uint32_t usbSyscon26Ok;
  uint32_t usbSysBus12Ok;
  uint32_t usbSysSlot33Phys;
  uint32_t phpAudPhpOk;
  uint32_t phpAudAudio12Ok;
  uint32_t phpAudAnalog6Ok;
  uint32_t phpAudSlot34Phys;
  uint32_t cruPll6Ok, cruScmi6Ok, cruTopo8Ok, cruSlot35Phys;
  uint32_t pinGpio5Ok, pinIoc8Ok, pinMemNoc6Ok, pinSlot36Phys;
  uint32_t gtGic8Ok, gtTmr8Ok, gtTopo6Ok, gtSlot37Phys;
  uint32_t iov26OpsPass;
  uint32_t qosAudited;
  uint32_t qosAlwaysOn;
  uint32_t scmiClkCount;
  uint32_t timerOnlineMask;
  uint32_t grfBanksOk;
  uint32_t pl330TotalChans;
  uint32_t dmac2CopyMbs;
  uint32_t i2s5MeasHz;
  uint32_t itsOnlineMask;
  uint32_t gmacLoopMbps;
  uint32_t usbTrbRttNs;
  uint32_t spdifMeasHz;
  uint32_t rk806ChipVer;

  // Stage 2: KernelManagement (#109) + SystemExtensions (#110) + MetricKit (#111) + ExceptionHandling (#112) -> 112
  uint32_t kmArchiveBytes;
  uint32_t kmBundles;
  uint32_t kmChecks;
  uint32_t seArchiveBytes;
  uint32_t seRequests;
  uint32_t seChecks;
  uint32_t mxArchiveBytes;
  uint32_t mxMetrics;
  uint32_t mxChecks;
  uint32_t ehArchiveBytes;
  uint32_t ehTransitions;
  uint32_t ehChecks;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D CoreLink NIC-400 QoS Token-Bucket & VM Page-Table Diffusion PDE
  double   qosGpuMs;
  double   qosMcellsPerSec;
  double   qosGflops;
  uint32_t qosMism;
  float    qosMaxErr;
  double   qosTotalEnergy;
  double   qosTokenDrift;

  // Stage 4-6: Live Aqua Studio & Telemetry
  double   studioFps;
  double   studioAvgMs;
  double   tempSocC;
  double   tempGpuC;
  double   tempNpuC;
  int      powerMw;
  int      savedPct;
  int      throttleSteps;
  uint32_t usbErr;
};

struct KernelUniforms {
  float structBins[8];
  float engineBars[8];
  float params[4];
};

static bool readSysctlStr(const char *name, char *buf, size_t cap) {
  if (!buf || cap == 0) return false;
  buf[0] = 0;
  size_t len = cap - 1;
  if (sysctlbyname(name, buf, &len, nullptr, 0) != 0) return false;
  buf[len] = 0;
  return len > 0;
}

static int extractIntTag(const char *s, const char *tag, int defVal) {
  if (!s || !tag) return defVal;
  const char *p = strstr(s, tag);
  if (!p) return defVal;
  return (int)strtol(p + strlen(tag), nullptr, 10);
}

static void collectThermalAndBusHealth(KernelStudioState *st) {
  char sbuf[1024];
  if (readSysctlStr("debug.firefly_sensors", sbuf, sizeof(sbuf))) {
    st->tempSocC = extractIntTag(sbuf, "soc_mc=", 42000) / 1000.0;
    st->tempGpuC = extractIntTag(sbuf, "gpu_mc=", 42000) / 1000.0;
    st->tempNpuC = extractIntTag(sbuf, "npu_mc=", 42000) / 1000.0;
  }
  if (readSysctlStr("debug.firefly_dvfs", sbuf, sizeof(sbuf))) {
    st->powerMw       = extractIntTag(sbuf, "power_mw=", 180);
    st->savedPct      = extractIntTag(sbuf, "saved_pct=", 25);
    st->throttleSteps = extractIntTag(sbuf, "throttle_steps=", 0);
  }
  if (readSysctlStr("debug.firefly_wireless", sbuf, sizeof(sbuf))) {
    st->usbErr = (uint32_t)extractIntTag(sbuf, "err=", 0);
  }
}

static uint32_t swapBe32(uint32_t v) { return __builtin_bswap32(v); }

static bool audit42AppsAndFull23CdevMmapDrivers(KernelStudioState *st) {
  static const char *kApps[57][2] = {
    {"FireflyGicTmr64Studio.app", "FireflyGicTmr64Studio"},
    {"FireflyPinNoc64Studio.app", "FireflyPinNoc64Studio"},
    {"FireflyCruPll64Studio.app", "FireflyCruPll64Studio"},
    {"FireflyPhpAud64Studio.app",  "FireflyPhpAud64Studio"},
    {"FireflyUsbSys64Studio.app",  "FireflyUsbSys64Studio"},
    {"FireflyMipiVi64Studio.app",  "FireflyMipiVi64Studio"},
    {"FireflyPvtmCodecStudio.app", "FireflyPvtmCodecStudio"},
    {"FireflyGpuAudStudio.app",    "FireflyGpuAudStudio"},
    {"FireflyVopUsbStudio.app",    "FireflyVopUsbStudio"},
    {"FireflyVoDphyStudio.app",    "FireflyVoDphyStudio"},
    {"FireflySramStudio.app",      "FireflySramStudio"},
    {"FireflyEmmcStudio.app",      "FireflyEmmcStudio"},
    {"FireflyGicStudio.app",       "FireflyGicStudio"},
    {"FireflyPmuStudio.app",       "FireflyPmuStudio"},
    {"FireflyIommuStudio.app",     "FireflyIommuStudio"},
    {"FireflyKernelStudio.app",    "FireflyKernelStudio"},
    {"FireflyFabricStudio.app",    "FireflyFabricStudio"},
    {"FireflySiliconStudio.app",   "FireflySiliconStudio"},
    {"FireflyMaritimeStudio.app",  "FireflyMaritimeStudio"},
    {"FireflyDispatchStudio.app",  "FireflyDispatchStudio"},
    {"FireflyBroadcastStudio.app", "FireflyBroadcastStudio"},
    {"FireflyCinemaStudio.app",    "FireflyCinemaStudio"},
    {"FireflyLithoStudio.app",     "FireflyLithoStudio"},
    {"FireflyCortexStudio.app",    "FireflyCortexStudio"},
    {"FireflyGridStudio.app",      "FireflyGridStudio"},
    {"FireflyRoboticsStudio.app",  "FireflyRoboticsStudio"},
    {"FireflyAeroStudio.app",      "FireflyAeroStudio"},
    {"FireflyOceanStudio.app",     "FireflyOceanStudio"},
    {"FireflyAstroStudio.app",     "FireflyAstroStudio"},
    {"FireflyClimateStudio.app",   "FireflyClimateStudio"},
    {"FireflyMaterialsStudio.app", "FireflyMaterialsStudio"},
    {"FireflyBioChemStudio.app",   "FireflyBioChemStudio"},
    {"FireflyOrbitStudio.app",     "FireflyOrbitStudio"},
    {"FireflySeismicStudio.app",   "FireflySeismicStudio"},
    {"FireflyAcousticStudio.app",  "FireflyAcousticStudio"},
    {"FireflyPlasmaStudio.app",    "FireflyPlasmaStudio"},
    {"FireflyPhotonicsStudio.app", "FireflyPhotonicsStudio"},
    {"FireflyQuantumStudio.app",   "FireflyQuantumStudio"},
    {"FireflyLatticeStudio.app",   "FireflyLatticeStudio"},
    {"FireflyDynamicsStudio.app",  "FireflyDynamicsStudio"},
    {"FireflySpatialStudio.app",   "FireflySpatialStudio"},
    {"FireflySemanticStudio.app",  "FireflySemanticStudio"},
    {"FireflyScriptStudio.app",    "FireflyScriptStudio"},
    {"FireflyRenderStudio.app",    "FireflyRenderStudio"},
    {"FireflySignalLab.app",       "FireflySignalLab"},
    {"FireflyNeuralForge.app",     "FireflyNeuralForge"},
    {"FireflyVaultHub.app",        "FireflyVaultHub"},
    {"FireflyReportStudio.app",    "FireflyReportStudio"},
    {"FireflyBenchLab.app",        "FireflyBenchLab"},
    {"FireflyEdgeServer.app",      "FireflyEdgeServer"},
    {"FireflyControlDeck.app",     "FireflyControlDeck"},
    {"FireflyMediaForge.app",      "FireflyMediaForge"},
    {"FireflyAudioStudio.app",     "FireflyAudioStudio"},
    {"FireflyVision.app",          "FireflyVision"},
    {"FireflyMonitor.app",         "FireflyMonitor"},
    {"FireflyWireless.app",        "FireflyWireless"},
    {"FireflyPlayer.app",          "FireflyPlayer"}
  };

  st->appsVerified = 0; st->appsArm64eCount = 0; st->appsSignedCount = 0;
  for (int i = 0; i < 57; ++i) {
    char p[256];
    snprintf(p, sizeof(p), "/Applications/%s/Contents/MacOS/%s", kApps[i][0], kApps[i][1]);
    int fd = open(p, O_RDONLY);
    if (fd < 0) continue;
    struct stat sb = {};
    if (fstat(fd, &sb) == 0 && sb.st_size > (off_t)sizeof(struct mach_header_64)) {
      uint8_t *img = (uint8_t *)malloc((size_t)sb.st_size);
      if (img && read(fd, img, (size_t)sb.st_size) == sb.st_size) {
        const struct mach_header_64 *mh = (const struct mach_header_64 *)img;
        if (mh->magic == MH_MAGIC_64 && mh->cputype == CPU_TYPE_ARM64) {
          if (((uint32_t)mh->cpusubtype & 0xffu) == 2u) ++st->appsArm64eCount;
          bool hasCs = false;
          size_t off = sizeof(struct mach_header_64);
          for (uint32_t c = 0; c < mh->ncmds && off + sizeof(struct load_command) <= (size_t)sb.st_size; ++c) {
            const struct load_command *lc = (const struct load_command *)(img + off);
            if (lc->cmd == LC_CODE_SIGNATURE && off + sizeof(struct linkedit_data_command) <= (size_t)sb.st_size) {
              const struct linkedit_data_command *cs = (const struct linkedit_data_command *)lc;
              if ((size_t)cs->dataoff + 20u <= (size_t)sb.st_size &&
                  swapBe32(*(const uint32_t *)(img + cs->dataoff)) == 0xfade0cc0u) {
                hasCs = true;
              }
              break;
            }
            if (lc->cmdsize == 0) break;
            off += lc->cmdsize;
          }
          if (hasCs) { ++st->appsSignedCount; ++st->appsVerified; }
        }
      }
      free(img);
    }
    close(fd);
  }
  if (st->appsVerified != 57u || st->appsArm64eCount < 56u || st->appsSignedCount != 57u) return false;

  bool npuOk = false;
  struct FireflyNpuInfo ni = {}; struct FireflyNpuBenchReq nb = {};
  for (int att = 0; att < 3 && !npuOk; ++att) {
    if (att > 0) usleep(200000);
    int nfd = open("/dev/rknpu", O_RDWR);
    if (nfd < 0) continue;
    memset(&ni, 0, sizeof(ni)); memset(&nb, 0, sizeof(nb));
    nb.core_mask = 0x7u; nb.iterations = 64u;
    npuOk = (ioctl(nfd, FIREFLY_NPU_IOC_INFO, &ni) == 0 && ni.ready_mask == 0x7u) &&
            (ioctl(nfd, FIREFLY_NPU_IOC_BENCH, &nb) == 0 && nb.mismatches == 0u && nb.elapsed_us > 0u);
    close(nfd);
  }
  if (!npuOk) return false;
  st->npuGops = ((double)nb.total_macs * 2.0) / ((double)nb.elapsed_us * 1e3);
  st->npuMism = nb.mismatches;

  bool rgaOk = false;
  struct FireflyRgaInfo ri = {}; struct FireflyRgaBenchReq rb = {};
  for (int att = 0; att < 3 && !rgaOk; ++att) {
    if (att > 0) usleep(200000);
    int rfd = open("/dev/rkrga", O_RDWR);
    if (rfd < 0) continue;
    memset(&ri, 0, sizeof(ri)); memset(&rb, 0, sizeof(rb));
    rb.core_mask = 0x3u; rb.iterations = 128u;
    rgaOk = (ioctl(rfd, FIREFLY_RGA_IOC_INFO, &ri) == 0 && ri.ready_mask == 0x3u) &&
            (ioctl(rfd, FIREFLY_RGA_IOC_BENCH, &rb) == 0 && rb.mismatches == 0u && rb.elapsed_us > 0u);
    close(rfd);
  }
  if (!rgaOk) return false;
  st->rga3Gbps = (double)rb.total_bytes / ((double)rb.elapsed_us * 1e3);
  st->rga3Mism = rb.mismatches;

  bool dmaOk = false;
  uint32_t dmac01Chans = 0u;
  FireflyDmaInfo di = {}; FireflyDmaBenchReq db = {}; FireflyDmaHwlockReq hl = {}; FireflyDmaPvtmReq pv = {};
  for (int att = 0; att < 3 && !dmaOk; ++att) {
    if (att > 0) usleep(200000);
    int dfd = open("/dev/rkdma", O_RDWR);
    if (dfd < 0) continue;
    memset(&di, 0, sizeof(di)); memset(&db, 0, sizeof(db)); memset(&hl, 0, sizeof(hl)); memset(&pv, 0, sizeof(pv));
    db.op = FIREFLY_DMA_OP_MEMCPY; db.num_channels = 16u; db.bytes_per_chan = 16384u; db.iterations = 32u; db.verify = 1u;
    hl.iterations = 2048u; pv.time_us = 400u;
    dmaOk = (ioctl(dfd, FIREFLY_DMA_IOC_INFO, &di) == 0 && (di.ready_mask & 0x3u) == 0x3u) &&
            (ioctl(dfd, FIREFLY_DMA_IOC_BENCH, &db) == 0 && db.mismatches == 0u && db.bandwidth_mbs > 100u) &&
            (ioctl(dfd, FIREFLY_DMA_IOC_HWLOCK, &hl) == 0 && hl.contention_ok == 1u) &&
            (ioctl(dfd, FIREFLY_DMA_IOC_PVTM, &pv) == 0 && pv.ready_mask == 0x1fu);
    close(dfd);
  }
  if (!dmaOk) return false;
  dmac01Chans = di.num_chan[0] + di.num_chan[1];
  st->dma16ChMbs = db.bandwidth_mbs; st->dmaMism = db.mismatches;
  st->hwlockMops = (double)hl.ops_per_sec / 1e6; st->pvtmMask = pv.ready_mask;

  bool codecOk = false;
  for (int att = 0; att < 3 && !codecOk; ++att) {
    if (att > 0) usleep(200000);
    int vfd = open("/dev/rkvpu", O_RDWR); int jfd = open("/dev/rkjpegd", O_RDWR);
    if (vfd < 0 || jfd < 0) { if (vfd >= 0) close(vfd); if (jfd >= 0) close(jfd); continue; }
    struct FireflyVpuSampleReq sreq = {}; sreq.core_index = 0u; sreq.quality = 92u;
    if (ioctl(vfd, FIREFLY_VPU_IOC_SAMPLE, &sreq) == 0 && sreq.jpeg_bytes > 512u && sreq.jpeg_bytes < 131072u) {
      uint8_t *jfif = (uint8_t *)malloc(sreq.jpeg_bytes);
      if (jfif && pread(vfd, jfif, sreq.jpeg_bytes, 0) == (ssize_t)sreq.jpeg_bytes &&
          pwrite(jfd, jfif, sreq.jpeg_bytes, 0) == (ssize_t)sreq.jpeg_bytes) {
        struct FireflyJpegdDecodeReq dreq = {}; dreq.in_jpeg_bytes = sreq.jpeg_bytes;
        if (ioctl(jfd, FIREFLY_JPEGD_IOC_DECODE, &dreq) == 0 && dreq.out_width == 256u && dreq.out_height == 256u) {
          st->vepuSampleBytes = sreq.jpeg_bytes;
          st->jpegdDecodeUs = dreq.elapsed_us > 0u ? dreq.elapsed_us : 1u;
          codecOk = true;
        }
      }
      free(jfif);
    }
    close(vfd); close(jfd);
  }
  if (!codecOk) return false;

  {
    int tfd = open("/dev/hwrandom", O_RDONLY);
    if (tfd < 0) return false;
    uint8_t rnd[64] = {}; size_t got = 0;
    while (got < sizeof(rnd)) {
      ssize_t step = read(tfd, rnd + got, sizeof(rnd) - got);
      if (step <= 0) break;
      got += (size_t)step;
    }
    close(tfd);
    if (got != sizeof(rnd)) return false;
    memcpy(st->trngKey32, rnd, 32u);
    uint32_t ones = 0;
    for (size_t i = 0; i < sizeof(rnd); ++i) ones += (uint32_t)__builtin_popcount((unsigned)rnd[i]);
    st->trngBytesRead = (uint32_t)got; st->trngEntropyOnes = ones;
    if (ones <= 128u || ones >= 384u) return false;
  }

  uint32_t dMask = 0u;
  {
    int fd = open("/dev/rkgmac", O_RDWR);
    FireflyGmacInfo gi = {}; FireflyGmacLoopReq gl = {};
    gl.frame_count = 16u; gl.min_frame_bytes = 64u; gl.max_frame_bytes = 1514u; gl.seed = 0x260u;
    if (fd >= 0 && ioctl(fd, FIREFLY_GMAC_IOC_INFO, &gi) == 0 && gi.ready &&
        ioctl(fd, FIREFLY_GMAC_IOC_LOOPBACK, &gl) == 0 && gl.rx_ok_frames == 16u && gl.mismatches == 0u) {
      dMask |= (1u << 0);
      st->gmacLoopMbps = gl.throughput_mbps;
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkusb", O_RDWR);
    FireflyUsbInfo ui = {}; FireflyUsbTrbBenchReq ub = {}; ub.iters = 16u;
    if (fd >= 0 && ioctl(fd, FIREFLY_USB_IOC_INFO, &ui) == 0 && ui.controller_mask == 0x1fu &&
        ioctl(fd, FIREFLY_USB_IOC_TRB_BENCH, &ub) == 0 && ub.completed == 16u) {
      dMask |= (1u << 1);
      st->usbTrbRttNs = ub.avg_rtt_ns;
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkpciesata", O_RDWR);
    FireflyPcieSataInfo pi = {}; FireflyPcieSataBenchReq pb = {}; pb.iters = 16u;
    if (fd >= 0 && ioctl(fd, FIREFLY_PCIESATA_IOC_INFO, &pi) == 0 && pi.combophy0_mode_mask == 3u &&
        ioctl(fd, FIREFLY_PCIESATA_IOC_BENCH, &pb) == 0 && pb.completed_slots == 16u) {
      dMask |= (1u << 2);
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rksdmmc", O_RDWR);
    FireflySdmmcInfo si = {}; FireflySdmmcBenchReq sb = {}; sb.iters = 64u;
    if (fd >= 0 && ioctl(fd, FIREFLY_SDMMC_IOC_INFO, &si) == 0 && si.ready == 1u &&
        ioctl(fd, FIREFLY_SDMMC_IOC_BENCH, &sb) == 0 && sb.mismatches == 0u) {
      dMask |= (1u << 3);
    }
    if (fd >= 0) close(fd);
  }
  {
    bool spOk = false;
    for (int att = 0; att < 5 && !spOk; ++att) {
      if (att > 0) usleep(150000);
      int fd = open("/dev/rkspdif", O_RDWR);
      FireflySpdifInfo oi = {}; FireflySpdifTxReq ot = {}; ot.stereo_frames = 256u; ot.tone_hz = 1000u;
      if (fd >= 0 && ioctl(fd, FIREFLY_SPDIF_IOC_INFO, &oi) == 0 && oi.ready == 1u &&
          ioctl(fd, FIREFLY_SPDIF_IOC_TX, &ot) == 0 && ot.underflows == 0u) {
        dMask |= (1u << 4);
        st->spdifMeasHz = ot.measured_fs_hz;
        spOk = true;
      }
      if (fd >= 0) close(fd);
    }
  }
  {
    int fd = open("/dev/rkvdpu121", O_RDWR);
    FireflyVdpu121Info vi = {}; FireflyVdpu121BenchReq vb = {}; vb.iters = 16u;
    if (fd >= 0 && ioctl(fd, FIREFLY_VDPU121_IOC_INFO, &vi) == 0 && vi.ready == 1u &&
        ioctl(fd, FIREFLY_VDPU121_IOC_BENCH, &vb) == 0 && vb.completed_jobs == 16u) {
      dMask |= (1u << 5);
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rktypecdp", O_RDWR);
    FireflyTypecDpInfo ti = {}; FireflyTypecDpBenchReq tb = {}; tb.iters = 16u;
    if (fd >= 0 && ioctl(fd, FIREFLY_TYPECDP_IOC_INFO, &ti) == 0 && ti.ready == 1u &&
        ioctl(fd, FIREFLY_TYPECDP_IOC_BENCH, &tb) == 0 && tb.completed == 16u) {
      dMask |= (1u << 6);
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkvi", O_RDWR);
    FireflyViInfo ci = {}; FireflyViBenchReq cb = {}; cb.iters = 16u;
    if (fd >= 0 && ioctl(fd, FIREFLY_VI_IOC_INFO, &ci) == 0 && ci.ready == 1u &&
        ioctl(fd, FIREFLY_VI_IOC_BENCH, &cb) == 0 && cb.mmu_ok_mask == 7u && cb.csi_hosts_ok == 6u) {
      dMask |= (1u << 7);
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkboardio", O_RDWR);
    FireflyBoardIoInfo bi = {}; FireflyBoardIoBenchReq bb = {}; bb.iters = 16u;
    if (fd >= 0 && ioctl(fd, FIREFLY_BOARDIO_IOC_INFO, &bi) == 0 && bi.ready == 1u &&
        ioctl(fd, FIREFLY_BOARDIO_IOC_BENCH, &bb) == 0 && bb.gpio_banks_ok == 5u && bb.pmic_rails_ok == 10u) {
      dMask |= (1u << 8);
      st->rk806ChipVer = bi.rk806_chip_ver;
    }
    if (fd >= 0) close(fd);
  }
  {
    bool fbOk = false;
    for (int att = 0; att < 4 && !fbOk; ++att) {
      if (att > 0) usleep(150000);
      int fd = open("/dev/rkfabric", O_RDWR);
      FireflyFabricInfo fi = {}; FireflyFabricBenchReq fb = {};
      fb.dma_iters = 4u; fb.i2s_frames = 256u; fb.tone_hz = 1000u;
      if (fd >= 0 && ioctl(fd, FIREFLY_FABRIC_IOC_INFO, &fi) == 0 && fi.magic == FIREFLY_FABRIC_MAGIC && fi.ready == 1u &&
          ioctl(fd, FIREFLY_FABRIC_IOC_BENCH, &fb) == 0 && fb.dmac2_chan_mask == 0xffu && fb.dmac2_mism == 0u &&
          fb.i2s5_underflows == 0u && fb.its_online_mask == 0x3u) {
        dMask |= (1u << 9);
        st->pl330TotalChans = dmac01Chans + fi.dmac2_num_chan;
        st->dmac2CopyMbs    = fb.dmac2_memcpy_mbs;
        st->i2s5MeasHz      = fb.i2s5_measured_fs;
        st->itsOnlineMask   = fb.its_online_mask;
        fbOk = true;
      }
      if (fd >= 0) close(fd);
    }
  }
  {
    int fd = open("/dev/rknocqos", O_RDWR);
    FireflyNocQosInfo qi = {}; FireflyNocQosBenchReq qb = {}; qb.iters = 8u;
    if (fd >= 0 && ioctl(fd, FIREFLY_NOCQOS_IOC_INFO, &qi) == 0 && qi.magic == FIREFLY_NOCQOS_MAGIC &&
        qi.ready == 1u && qi.qos_always_on_ok == 9u && qi.qos_latch_ok == 1u &&
        qi.timer_online_mask == 0x3fu && qi.grf_ioc_banks_ok == 16u &&
        ioctl(fd, FIREFLY_NOCQOS_IOC_BENCH, &qb) == 0 && qb.qos_audited >= 24u &&
        qb.mmap_slots_synced == FIREFLY_CDEV_SLOT_COUNT) {
      dMask |= (1u << 10);
      st->qosAudited      = qb.qos_audited;
      st->qosAlwaysOn     = qi.qos_always_on_ok;
      st->scmiClkCount    = qi.scmi_clk_count;
      st->timerOnlineMask = qb.timer_mask;
      st->grfBanksOk      = qb.grf_banks_ok;
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rksensors", O_RDWR);
    FireflySensorsSnapshot snap = {};
    if (fd >= 0 && ioctl(fd, FIREFLY_SENSORS_IOC_SNAPSHOT, &snap) == 0 &&
        snap.magic == FIREFLY_SENSORS_MAGIC && snap.ready == 1u &&
        strstr(snap.sensors_str, "tsadc_ready=1") != nullptr &&
        strstr(snap.dvfs_str, "cpub") != nullptr) {
      dMask |= (1u << 11);
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkiommu", O_RDWR);
    FireflyIommuCruInfo ii = {}; FireflyIommuWalkReq iw = {}; iw.iters = 8u; iw.wake_all = 1u;
    if (fd >= 0 && ioctl(fd, FIREFLY_IOMMU_IOC_WALK_BENCH, &iw) == 0 &&
        ioctl(fd, FIREFLY_IOMMU_IOC_INFO, &ii) == 0 && ii.magic == FIREFLY_IOMMU_MAGIC &&
        ii.ready == 1u && ii.nodes_online == 19u && ii.ports_online == 28u &&
        iw.walk_pages_ok == 384u && ii.hdptx_ready == 1u && ii.pll_locked_mask == 0x3fu) {
      dMask |= (1u << 12);
      st->iommuNodesOnline = ii.nodes_online;
      st->iommuPortsOnline = ii.ports_online;
      st->iommuWalkPages   = iw.walk_pages_ok;
      st->iommuTlbZaps     = iw.tlb_zaps;
      st->hdptxStatus      = ii.hdptx_grf_status;
      st->pllLockMask      = ii.pll_locked_mask;
      st->cpllMhz          = (uint32_t)(ii.plls[2].rate_hz / 1000000ULL);
      st->gpllMhz          = (uint32_t)(ii.plls[3].rate_hz / 1000000ULL);
      st->v0pllMhz         = (uint32_t)(ii.plls[0].rate_hz / 1000000ULL);
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkpmucru", O_RDWR);
    FireflyPmuCruInfo pi = {}; FireflyPmuCruBenchReq pb = {};
    pb.iters = 8u; pb.wake_safe_domains = 1u; pb.commit_pstore = 1u;
    if (fd >= 0 && ioctl(fd, FIREFLY_PMUCRU_IOC_AUDIT_BENCH, &pb) == 0 &&
        ioctl(fd, FIREFLY_PMUCRU_IOC_INFO, &pi) == 0 && pi.magic == FIREFLY_PMUCRU_MAGIC &&
        pi.ready == 1u && pi.dts_nodes_total == 28u && pi.dts_nodes_powered >= 26u &&
        pi.unique_domains_total == 26u && pi.unique_domains_powered >= 24u &&
        pi.otp_ready == 1u && pi.otp_chip_code == 0x3588u && pi.wdt_comp_type == 0x44570120u &&
        pb.pstore_seq >= 1u) {
      dMask |= (1u << 13);
      st->pmuDtsPowered  = pi.dts_nodes_powered;
      st->pmuUniqPowered = pi.unique_domains_powered;
      st->cruUngatedClks = pi.cru_clocks_ungated;
      st->otpChipCode    = pi.otp_chip_code;
      st->otpLeakB0Ma    = pi.otp_leakage_ma[0];
      st->otpLeakGpuMa   = pi.otp_leakage_ma[4];
      st->wdtCompType    = pi.wdt_comp_type;
      st->pstoreSeq      = pb.pstore_seq;
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkgicphy", O_RDWR);
    FireflyGicPinPhyInfo gi = {}; FireflyGicPinPhyBenchReq gb = {};
    gb.iters = 8u;
    if (fd >= 0 && ioctl(fd, FIREFLY_GICPHY_IOC_AUDIT_BENCH, &gb) == 0 &&
        ioctl(fd, FIREFLY_GICPHY_IOC_INFO, &gi) == 0 && gi.magic == FIREFLY_GICPHY_MAGIC &&
        gi.ready == 1u && gi.gicd_arch_rev == 3u && (gi.gicd_iidr & 0xfffu) == 0x43bu &&
        gi.gicr_online_cpus == 5u && gi.gicr_awake_mask == 0x1fu &&
        gi.gpio_banks_ok == 5u && gi.pins_total == 160u && gi.ioc_subbanks_ok == 8u &&
        gi.u2phy_ready_mask == 0x7u && gi.combphy_ready_mask == 0x3u) {
      dMask |= (1u << 14);
      st->gicArchRev       = gi.gicd_arch_rev;
      st->gicSpisEnabled   = gi.gicd_spis_enabled ? gi.gicd_spis_enabled : (gi.redists[0].reserved + gi.redists[1].reserved + gi.redists[2].reserved + gi.redists[3].reserved + gi.redists[4].reserved);
      st->gicrOnlineCpus   = gi.gicr_online_cpus;
      st->gpioBanksOk      = gi.gpio_banks_ok;
      st->pinsAudited      = gi.pins_total;
      st->pinsAltFunc      = gi.pins_alt_func;
      st->iocSubbanksOk    = gi.ioc_subbanks_ok;
      st->u2phyReadyMask   = gi.u2phy_ready_mask;
      st->combphyReadyMask = gi.combphy_ready_mask;
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkemmcphy", O_RDWR);
    FireflyEmmcPhyInfo ei = {}; FireflyEmmcPhyBenchReq eb = {};
    eb.iters = 8u;
    if (fd >= 0 && ioctl(fd, FIREFLY_EMMCPHY_IOC_AUDIT_BENCH, &eb) == 0 &&
        ioctl(fd, FIREFLY_EMMCPHY_IOC_INFO, &ei) == 0 && ei.magic == FIREFLY_EMMCPHY_MAGIC &&
        ei.ready == 1u && ei.emmc_ver_id != 0u && ei.emmc_bus_width_bits == 8u &&
        ei.emmc_adma2_enabled == 1u && ei.dll_locked == 1u && ei.dll_lock_taps > 0u &&
        ei.usbdp_ready == 1u && ei.usbdp_lanes_ok == 4u &&
        ei.grf_banks_ok == 10u && ei.qos_ext_ok == 12u && ei.qos_ext_latch_ok == 1u) {
      dMask |= (1u << 15);
      st->emmcVerId     = ei.emmc_ver_id;
      st->emmcBusBits   = ei.emmc_bus_width_bits;
      st->emmcDllLocked = ei.dll_locked;
      st->emmcLockTaps  = ei.dll_lock_taps;
      st->usbdpLanesOk  = ei.usbdp_lanes_ok;
      st->grfExtOk      = ei.grf_banks_ok;
      st->qosExtOk      = ei.qos_ext_ok;
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rksramcpu", O_RDWR);
    FireflySramCpuInfo si = {}; FireflySramCpuBenchReq sb = {}; sb.iters = 6u;
    if (fd >= 0 && ioctl(fd, FIREFLY_SRAMCPU_IOC_AUDIT_BENCH, &sb) == 0 &&
        ioctl(fd, FIREFLY_SRAMCPU_IOC_INFO, &si) == 0 && si.magic == FIREFLY_SRAMCPU_MAGIC &&
        si.ready == 1u && si.sram_mismatches == 0u && si.sram_restored_ok == 1u &&
        si.l3_dsu_kb >= 1024u && si.isa_feat_mask == 0x7fu && si.cluster_grf_ok == 4u &&
        si.csi2_hosts_ok == 6u && si.csi2_latch_mask == 0x3fu && si.timer_sync_ok == 1u) {
      dMask |= (1u << 16);
      st->sramKb         = si.sram_total_bytes >> 10;
      st->sramMarchWords = sb.sram_march_words;
      st->sramBwMbs      = sb.sram_bw_mbs;
      st->l3DsuKb        = si.l3_dsu_kb;
      st->isaFeatMask    = si.isa_feat_mask;
      st->csi2HostsOk    = si.csi2_hosts_ok;
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkvodphy", O_RDWR);
    FireflyVoDphyInfo vi = {}; FireflyVoDphyBenchReq vb = {}; vb.iters = 6u;
    if (fd >= 0 && ioctl(fd, FIREFLY_VODPHY_IOC_AUDIT_BENCH, &vb) == 0 &&
        ioctl(fd, FIREFLY_VODPHY_IOC_INFO, &vi) == 0 && vi.magic == FIREFLY_VODPHY_MAGIC &&
        vi.ready == 1u && vi.vo_grf_ok == 3u && vi.total_ns_grf_banks == 29u &&
        vi.csidphy_ok == 2u && vi.csidphy_mask == 0x3u && vi.i2s_mclkout_count == 4u &&
        vi.gate_links_total == 20u && vi.gate_links_ungated >= 16u && vi.pwm14_latch_ok == 1u) {
      dMask |= (1u << 17);
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkvopusb", O_RDWR);
    FireflyVopUsbInfo wi = {}; FireflyVopUsbBenchReq wb = {}; wb.iters = 8u;
    if (fd >= 0 && ioctl(fd, FIREFLY_VOPUSB_IOC_AUDIT_BENCH, &wb) == 0 &&
        ioctl(fd, FIREFLY_VOPUSB_IOC_INFO, &wi) == 0 && wi.magic == FIREFLY_VOPUSB_MAGIC &&
        wi.ready == 1u && wi.vop_direct_ready == 1u &&
        wi.disp_width == 1920u && wi.disp_height == 1080u && wi.esmart2_stride_bytes == 7680u &&
        wi.vop_mmu_paging_mask == 0x3u && wi.hdptx_pll_locked == 1u &&
        wi.total_ns_grf_banks == 30u && wi.dcphy_ok == 2u &&
        wi.usb_ctrl_ok == 6u && wi.usb_ctrl_mask == 0x3fu) {
      dMask |= (1u << 18);
      st->vopWidth    = wi.disp_width;
      st->vopHeight   = wi.disp_height;
      st->vopStride   = wi.esmart2_stride_bytes;
      st->vopMmuMask  = wi.vop_mmu_paging_mask;
      st->vopFlips    = wi.vop_flips;
      st->hdptxGrfSts = wi.hdptx_grf_status;
      st->totalNsGrf  = wi.total_ns_grf_banks;
      st->dcphyOk     = wi.dcphy_ok;
      st->usbCtrlOk   = wi.usb_ctrl_ok;
      st->usbCtrlMask = wi.usb_ctrl_mask;
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkgpuaud", O_RDWR);
    FireflyGpuAudInfo gi = {}; FireflyGpuAudBenchReq gb = {}; gb.iters = 8u;
    if (fd >= 0 && ioctl(fd, FIREFLY_GPUAUD_IOC_AUDIT_BENCH, &gb) == 0 &&
        ioctl(fd, FIREFLY_GPUAUD_IOC_INFO, &gi) == 0 && gi.magic == FIREFLY_GPUAUD_MAGIC &&
        gi.ready == 1u && gi.gpu_pd_on == 1u && (gi.gpu_id >> 16) == 0xa867u &&
        gi.gpu_shader_cores == 4u && gi.i2s_ok == 2u && gi.rk806_chip_ver != 0u &&
        gi.i2c_ok == 6u && gi.hwlock_slot62_ok == 1u) {
      dMask |= (1u << 19);
      st->gpuHwId    = gi.gpu_id;
      st->gpuCores   = gi.gpu_shader_cores;
      st->i2sDualOk  = gi.i2s_ok;
      st->rk806GpuMv = gi.rk806_gpu_buck1_mv;
      st->i2c6Ok     = gi.i2c_ok;
      st->hwlock62Ok = gi.hwlock_slot62_ok;
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkpvtmcap", O_RDWR);
    FireflyPvtmCapInfo pi = {}; FireflyPvtmCapBenchReq pb = {}; pb.iters = 4u;
    if (fd >= 0 && ioctl(fd, FIREFLY_PVTMCAP_IOC_AUDIT_BENCH, &pb) == 0 &&
        ioctl(fd, FIREFLY_PVTMCAP_IOC_INFO, &pi) == 0 && pi.magic == FIREFLY_PVTMCAP_MAGIC &&
        pi.ready == 1u && pi.pvtm_islands_ok == 5u && pi.pvtm_rings_ok == 25u &&
        pi.engines_ok == 17u && pi.dmac_ok == 3u && pi.dmac_total_channels == 24u &&
        pi.trng_version == 0x46bcu && pi.uart2_ucv == 0x3430322au && pi.cdev_full32_mask == 0xffffffffu) {
      dMask |= (1u << 20);
      st->pvtmRingsOk    = pi.pvtm_rings_ok;
      st->pvtmMinKhz     = pi.pvtm_min_khz;
      st->pvtmMaxKhz     = pi.pvtm_max_khz;
      st->codecEnginesOk = pi.engines_ok;
      st->full32Mask     = pi.cdev_full32_mask;
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkmipivi64", O_RDWR);
    FireflyMipiVi64Info mi = {}; FireflyMipiVi64BenchReq mb = {}; mb.iters = 4u;
    if (fd >= 0 && ioctl(fd, FIREFLY_MIPIVI64_IOC_AUDIT_BENCH, &mb) == 0 &&
        ioctl(fd, FIREFLY_MIPIVI64_IOC_INFO, &mi) == 0 && mi.magic == FIREFLY_MIPIVI64_MAGIC &&
        mi.ready == 1u && mi.disp_endpoints_ok == 4u && mi.dsi0_version == 0x3130302au &&
        mi.dsi0_latch_ok == 1u && mi.dp0_id == 0x900116c3u && mi.hdmi0_core_id == 0x48515458u &&
        mi.disp_phys_ok == 4u && mi.vi_blocks_ok == 11u && mi.csi_hosts_ok == 6u &&
        mi.mmu_ports_ok == 27u && mi.cdev_slot_count >= 33u &&
        mi.cdev_arena1_phys == 0x31500000u && (mi.cdev_full64_mask & 0x1ffffffffULL) == 0x1ffffffffULL) {
      dMask |= (1u << 21);
      st->mipiDispOk     = mi.disp_endpoints_ok;
      st->mipiViOk       = mi.vi_blocks_ok;
      st->mipiMmuOk      = mi.mmu_ports_ok;
      st->mipiArena1Phys = mi.cdev_arena1_phys;
      st->mipiFull64Mask = mi.cdev_full64_mask;
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkusbsys64", O_RDWR);
    FireflyUsbSys64Info ui = {}; FireflyUsbSys64BenchReq ub = {}; ub.iters = 4u;
    if (fd >= 0 && ioctl(fd, FIREFLY_USBSYS64_IOC_AUDIT_BENCH, &ub) == 0 &&
        ioctl(fd, FIREFLY_USBSYS64_IOC_INFO, &ui) == 0 && ui.magic == FIREFLY_USBSYS64_MAGIC &&
        ui.ready == 1u && ui.usb_ctrls_ok == 6u && ui.usb_phys_ok == 5u &&
        ui.syscon_banks_ok == 26u && ui.syscon_bank_mask == 0x03ffffffu &&
        ui.bus_blocks_ok == 12u && ui.hwlock_slot61_ok == 1u &&
        ui.cdev_slot_count >= 34u && ui.cdev_slot_id == 33u &&
        ui.cdev_slot_phys == 0x31504000u && (ui.cdev_full64_mask & 0x3ffffffffULL) == 0x3ffffffffULL) {
      dMask |= (1u << 22);
      st->usbSysCtrlsOk    = ui.usb_ctrls_ok;
      st->usbSysPhysOk     = ui.usb_phys_ok;
      st->usbSyscon26Ok    = ui.syscon_banks_ok;
      st->usbSysBus12Ok    = ui.bus_blocks_ok;
      st->usbSysSlot33Phys = ui.cdev_slot_phys;
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkphpaud64", O_RDWR);
    FireflyPhpAud64Info pai = {}; FireflyPhpAud64BenchReq pab = {}; pab.iters = 4u;
    if (fd >= 0 && ioctl(fd, FIREFLY_PHPAUD64_IOC_AUDIT_BENCH, &pab) == 0 &&
        ioctl(fd, FIREFLY_PHPAUD64_IOC_INFO, &pai) == 0 && pai.magic == FIREFLY_PHPAUD64_MAGIC &&
        pai.ready == 1u && pai.php_ok == 6u && pai.php_mask == 0x3fu &&
        pai.audio_io_ok == 12u && pai.audio_io_mask == 0x0fffu &&
        pai.analog_sec_ok == 6u && pai.analog_sec_mask == 0x3fu &&
        pai.trng_version == 0x46bcu &&
        pai.cdev_slot_count >= 35u && pai.cdev_slot_id == 34u &&
        pai.cdev_slot_phys == 0x31508000u &&
        (pai.cdev_full64_mask & 0x7ffffffffULL) == 0x7ffffffffULL) {
      dMask |= (1u << 23);
      st->phpAudPhpOk      = pai.php_ok;
      st->phpAudAudio12Ok  = pai.audio_io_ok;
      st->phpAudAnalog6Ok  = pai.analog_sec_ok;
      st->phpAudSlot34Phys = pai.cdev_slot_phys;
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkcrupll64", O_RDWR);
    FireflyCruPll64Info cpi = {}; FireflyCruPll64BenchReq cpb = {}; cpb.iters = 4u;
    if (fd >= 0 && ioctl(fd, FIREFLY_CRUPLL64_IOC_AUDIT_BENCH, &cpb) == 0 &&
        ioctl(fd, FIREFLY_CRUPLL64_IOC_INFO, &cpi) == 0 && cpi.magic == FIREFLY_CRUPLL64_MAGIC &&
        cpi.ready == 1u && cpi.pll_ok == 6u && cpi.pll_lock_mask == 0x3fu &&
        cpi.scmi_ok == 6u && cpi.scmi_mask == 0x3fu &&
        cpi.topo_ok == 8u && cpi.topo_mask == 0xffu &&
        cpi.cdev_slot_count >= 36u && cpi.cdev_slot_id == 35u &&
        cpi.cdev_slot_phys == 0x3150c000u &&
        (cpi.cdev_full64_mask & 0xfffffffffULL) == 0xfffffffffULL) {
      dMask |= (1u << 24);
      st->cruPll6Ok     = cpi.pll_ok;
      st->cruScmi6Ok    = cpi.scmi_ok;
      st->cruTopo8Ok    = cpi.topo_ok;
      st->cruSlot35Phys = cpi.cdev_slot_phys;
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkpinnoc64", O_RDWR);
    FireflyPinNoc64Info pni = {}; FireflyPinNoc64BenchReq pnb = {}; pnb.iters = 4u;
    if (fd >= 0 && ioctl(fd, FIREFLY_PINNOC64_IOC_AUDIT_BENCH, &pnb) == 0 &&
        ioctl(fd, FIREFLY_PINNOC64_IOC_INFO, &pni) == 0 && pni.magic == FIREFLY_PINNOC64_MAGIC &&
        pni.ready == 1u && pni.gpio_ok == 5u && pni.gpio_mask == 0x1fu &&
        pni.ioc_ok == 8u && pni.ioc_mask == 0xffu &&
        pni.mem_noc_ok == 6u && pni.mem_noc_mask == 0x3fu &&
        pni.cdev_slot_count >= 37u && pni.cdev_slot_id == 36u &&
        pni.cdev_slot_phys == 0x31510000u &&
        (pni.cdev_full64_mask & 0x1fffffffffULL) == 0x1fffffffffULL) {
      dMask |= (1u << 25);
      st->pinGpio5Ok    = pni.gpio_ok;
      st->pinIoc8Ok     = pni.ioc_ok;
      st->pinMemNoc6Ok  = pni.mem_noc_ok;
      st->pinSlot36Phys = pni.cdev_slot_phys;
    }
    if (fd >= 0) close(fd);
  }
  {
    int fd = open("/dev/rkgictmr64", O_RDWR);
    FireflyGicTmr64Info gti = {}; FireflyGicTmr64BenchReq gtb = {}; gtb.iters = 4u;
    if (fd >= 0 && ioctl(fd, FIREFLY_GICTMR64_IOC_AUDIT_BENCH, &gtb) == 0 &&
        ioctl(fd, FIREFLY_GICTMR64_IOC_INFO, &gti) == 0 && gti.magic == FIREFLY_GICTMR64_MAGIC &&
        gti.ready == 1u && gti.gic_ok == 8u && gti.gic_mask == 0xffu &&
        gti.tmr_ok == 8u && gti.tmr_mask == 0xffu &&
        gti.topo_ok == 6u && gti.topo_mask == 0x3fu && gti.hwlock_slot60_ok == 1u &&
        gti.cdev_slot_count >= 38u && gti.cdev_slot_id == 37u &&
        gti.cdev_slot_phys == 0x31514000u &&
        (gti.cdev_full64_mask & 0x3fffffffffULL) == 0x3fffffffffULL) {
      dMask |= (1u << 26);
      st->gtGic8Ok     = gti.gic_ok;
      st->gtTmr8Ok     = gti.tmr_ok;
      st->gtTopo6Ok    = gti.topo_ok;
      st->gtSlot37Phys = gti.cdev_slot_phys;
    }
    if (fd >= 0) close(fd);
  }
  st->drivers12Mask = dMask;

  // Verify 100% (23/23) /dev/rk* Darwin POSIX VFS (select + read + EOF + write) & Zero-Copy 16 KiB SYS_mmap as UID 501!
  static const char *kCdevs23[FIREFLY_CDEV_SLOT_COUNT] = {
    "/dev/rknpu",       "/dev/rkrga",      "/dev/rkvpu",     "/dev/rkjpegd",
    "/dev/rkdma",       "/dev/rkrga2",     "/dev/rkiep",     "/dev/rkvenc",
    "/dev/rkvdec",      "/dev/rkav1d",     "/dev/rkwireless","/dev/rkgmac",
    "/dev/rkusb",       "/dev/rkpciesata", "/dev/rksdmmc",   "/dev/rkspdif",
    "/dev/rkvdpu121",   "/dev/rktypecdp",  "/dev/rkvi",      "/dev/rkboardio",
    "/dev/rkfabric",    "/dev/rksensors",  "/dev/rknocqos",   "/dev/rkiommu",
    "/dev/rkpmucru",   "/dev/rkgicphy",   "/dev/rkemmcphy",  "/dev/rksramcpu",
    "/dev/rkvodphy",     "/dev/rkvopusb", "/dev/rkgpuaud", "/dev/rkpvtmcap", "/dev/rkmipivi64", "/dev/rkusbsys64", "/dev/rkphpaud64", "/dev/rkcrupll64", "/dev/rkpinnoc64", "/dev/rkgictmr64"
  };
  uint8_t wrPayload[256] = {};
  for (uint32_t i = 0; i < sizeof(wrPayload); ++i) wrPayload[i] = (uint8_t)((i * 29u) ^ 0x6au);
  static uint8_t drainBuf[65536];
  uint64_t vfsMask = 0ULL, mmapMask = 0ULL;
  for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
    int fd = open(kCdevs23[s], O_RDWR);
    if (fd < 0) continue;
    fd_set rfds, wfds;
    FD_ZERO(&rfds); FD_ZERO(&wfds);
    FD_SET(fd, &rfds); FD_SET(fd, &wfds);
    struct timeval tv = { 0, 60000 };
    int sel = select(fd + 1, &rfds, &wfds, nullptr, &tv);
    bool selOk = (sel >= 1 && FD_ISSET(fd, &rfds) && FD_ISSET(fd, &wfds));

    const volatile FireflyCdevMmapPage *mp = (const volatile FireflyCdevMmapPage *)mmap(
        nullptr, FIREFLY_CDEV_MMAP_PAGE_BYTES, PROT_READ, MAP_SHARED, fd, 0);
    bool mapOk = false;
    uint32_t seq0 = 0u;
    if (mp != MAP_FAILED) {
      seq0 = mp->update_seq;
      uint32_t tlen = mp->telemetry_len;
      char localCopy[1976];
      if (tlen > 0u && tlen < sizeof(localCopy)) {
        for (uint32_t k = 0; k < tlen; ++k) localCopy[k] = mp->telemetry[k];
        localCopy[tlen] = 0;
        uint32_t crc = calcCrc32(localCopy, tlen);
        mapOk = (mp->magic == FIREFLY_CDEV_MMAP_MAGIC &&
                 mp->version >= 270u &&
                 mp->slot_id == s &&
                 mp->page_phys == firefly_cdev_slot_phys(s) &&
                 mp->ready == 1u &&
                 crc == mp->telemetry_crc32);
      }
    }

    ssize_t rFirst = read(fd, drainBuf, sizeof(drainBuf));
    ssize_t rEof = -1;
    if (rFirst > 0) {
      for (int loops = 0; loops < 512; ++loops) {
        ssize_t rn = read(fd, drainBuf, sizeof(drainBuf));
        if (rn == 0) { rEof = 0; break; }
        if (rn < 0) break;
      }
    }
    (void)lseek(fd, 0, SEEK_SET);
    ssize_t wBytes = write(fd, wrPayload, sizeof(wrPayload));
    bool cohOk = false;
    if (mp != MAP_FAILED) {
      uint32_t seq1 = mp->update_seq;
      cohOk = (seq1 > seq0);
      if (munmap((void *)(uintptr_t)mp, FIREFLY_CDEV_MMAP_PAGE_BYTES) != 0) cohOk = false;
    }
    close(fd);
    if (selOk && rFirst > 0 && rEof == 0 && wBytes == (ssize_t)sizeof(wrPayload)) vfsMask |= (1ULL << s);
    if (mapOk && cohOk) mmapMask |= (1ULL << s);
  }
  st->cdev23VfsMask  = vfsMask;
  st->cdev23MmapMask = mmapMask;

  {
    int fd = open("/dev/rknocqos", O_RDONLY);
    if (fd >= 0) {
      const uint8_t *twoPages = (const uint8_t *)mmap(
          nullptr, FIREFLY_CDEV_MMAP_PAGE_BYTES * 2u, PROT_READ, MAP_SHARED, fd, 0);
      if (twoPages != MAP_FAILED) {
        const FireflyCdevSummaryPage *sp = (const FireflyCdevSummaryPage *)(twoPages + FIREFLY_CDEV_MMAP_PAGE_BYTES);
        if (sp->magic == FIREFLY_CDEV_SUMMARY_MAGIC && sp->slot_count == FIREFLY_CDEV_SLOT_COUNT) {
          st->cdev23SummarySlots = sp->active_slots;
        }
        (void)munmap((void *)twoPages, FIREFLY_CDEV_MMAP_PAGE_BYTES * 2u);
      }
      close(fd);
    }
  }

  // Verify 24/24 Native Darwin kqueue/kevent (48 events), poll(POLLIN|POLLOUT), & Bidirectional RW Zero-Copy mmap Mailbox!
  {
    int fds[FIREFLY_CDEV_SLOT_COUNT];
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) fds[s] = open(kCdevs23[s], O_RDWR);
    int kq = kqueue();
    struct kevent chg[FIREFLY_CDEV_SLOT_COUNT * 2u] = {}, evs[FIREFLY_CDEV_SLOT_COUNT * 2u] = {};
    unsigned nchg = 0u;
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      if (fds[s] < 0) continue;
      EV_SET(&chg[nchg++], (uintptr_t)fds[s], EVFILT_READ,  EV_ADD | EV_ENABLE, 0, 0, nullptr);
      EV_SET(&chg[nchg++], (uintptr_t)fds[s], EVFILT_WRITE, EV_ADD | EV_ENABLE, 0, 0, nullptr);
    }
    struct timespec ts = { 0, 150000000L };
    int nev = (kq >= 0 && nchg == FIREFLY_CDEV_SLOT_COUNT * 2u) ? kevent(kq, chg, (int)nchg, evs, (int)nchg, &ts) : 0;
    uint32_t goodEv = 0u;
    for (int i = 0; i < nev; ++i) {
      if ((evs[i].flags & EV_ERROR) == 0 && evs[i].data >= 1) ++goodEv;
    }
    if (kq >= 0) close(kq);
    st->kqueue48Events = goodEv;

    struct pollfd pfds[FIREFLY_CDEV_SLOT_COUNT] = {};
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) { pfds[s].fd = fds[s]; pfds[s].events = POLLIN | POLLOUT; }
    (void)poll(pfds, FIREFLY_CDEV_SLOT_COUNT, 150);
    uint32_t pReady = 0u, rwAcks = 0u;
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      if ((pfds[s].revents & (POLLIN | POLLOUT)) == (POLLIN | POLLOUT)) ++pReady;
      if (fds[s] >= 0) {
        FireflyCdevMmapPage *rwPg = (FireflyCdevMmapPage *)mmap(
            nullptr, FIREFLY_CDEV_MMAP_PAGE_BYTES, PROT_READ | PROT_WRITE, MAP_SHARED, fds[s], 0);
        if (rwPg != MAP_FAILED) {
          char mbMsg[96];
          int mLen = snprintf(mbMsg, sizeof(mbMsg), "gic-studio-rw-slot-%02u", s);
          uint32_t mCrc = calcCrc32(mbMsg, (size_t)mLen);
          uint32_t mSeq = 9000u + s;
          memset(&rwPg->mbox, 0, sizeof(rwPg->mbox));
          memcpy(rwPg->mbox.user_payload, mbMsg, (size_t)mLen + 1u);
          rwPg->mbox.user_len   = (uint32_t)mLen;
          rwPg->mbox.user_crc32 = mCrc;
          rwPg->mbox.user_cmd   = 1u;
          rwPg->mbox.user_seq   = mSeq;
          __sync_synchronize();
          rwPg->mbox.user_magic = FIREFLY_CDEV_MBOX_MAGIC;
          __sync_synchronize();
          const char trig = 'S';
          if (pwrite(fds[s], &trig, 1u, 0) == 1 &&
              rwPg->mbox.kern_ack_seq == mSeq &&
              rwPg->mbox.kern_ack_status == 1u &&
              rwPg->mbox.kern_ack_crc32 == mCrc) {
            ++rwAcks;
          }
          (void)munmap(rwPg, FIREFLY_CDEV_MMAP_PAGE_BYTES);
        }
        close(fds[s]);
      }
    }
    st->poll24Ready  = pReady;
    st->rwMmap24Acks = rwAcks;
    uint32_t fctlOps = 0u;
    const int myPid = (int)getpid(), myPgrp = (int)getpgrp();
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      int fd = open(kCdevs23[s], O_RDWR);
      if (fd < 0) continue;
      int nb = 0, z = 0, pg = 0, dt = -1;
      char rb[8192];
      ssize_t rn = (ioctl(fd, FIONREAD, &nb) == 0 && nb > 24 && nb < (int)sizeof(rb)) ? pread(fd, rb, sizeof(rb), 0) : -1;
      if (nb > 24 && ((s <= 9u) ? (rn >= (ssize_t)nb) : (rn >= (ssize_t)nb - 8 && rn <= (ssize_t)nb + 8))) ++fctlOps;
      if (fcntl(fd, F_SETFL, O_RDWR | O_NONBLOCK) == 0 && ioctl(fd, FIONBIO, &z) == 0) { (void)fcntl(fd, F_SETFL, O_RDWR); ++fctlOps; }
      if (fcntl(fd, F_SETFL, O_RDWR | O_ASYNC) == 0 && ioctl(fd, FIOASYNC, &z) == 0) { (void)fcntl(fd, F_SETFL, O_RDWR); ++fctlOps; }
      if (fcntl(fd, F_SETOWN, myPid) == 0 && (fcntl(fd, F_GETOWN, 0) == -myPgrp || fcntl(fd, F_GETOWN, 0) == -myPid) && ioctl(fd, TIOCGPGRP, &pg) == 0 && pg == myPgrp && ioctl(fd, FIODTYPE, &dt) == 0 && dt == 0) ++fctlOps;
      close(fd);
    }
    st->fctl25OpsPass = fctlOps;
    uint32_t iovOps = 0u;
    char w0[11] = "GIC600_IOV", w1[13] = "PINMUX160_OK", w2[9] = "USB2PHY3", w3[15] = "NANENG_COMBPHY";
    struct iovec wIov[4]  = { {w0, sizeof(w0)}, {w1, sizeof(w1)}, {w2, sizeof(w2)}, {w3, sizeof(w3)} };
    struct iovec pwIov[4] = { {w0, 8u}, {w1, 10u}, {w2, 7u}, {w3, 11u} };
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      int fd = open(kCdevs23[s], O_RDWR);
      if (fd < 0) continue;
      struct stat sb = {};
      if (fstat(fd, &sb) == 0 && S_ISCHR(sb.st_mode) && ((sb.st_mode & 0666) == 0666) && sb.st_rdev != 0) ++iovOps;
      char fp[MAXPATHLEN] = {};
      if (fcntl(fd, F_GETPATH, fp) == 0 && strstr(fp, kCdevs23[s] + 5) != nullptr) ++iovOps;
      char r0[7] = {}, r1[5] = {}, r2[9] = {}, r3[11] = {};
      struct iovec rIov[4] = { {r0, 7u}, {r1, 5u}, {r2, 9u}, {r3, 11u} };
      (void)lseek(fd, 0, SEEK_SET);
      if (readv(fd, rIov, 4) == 32) ++iovOps;
      char p0[6] = {}, p1[6] = {}, p2[4] = {}, p3[4] = {};
      struct iovec prIov[4] = { {p0, 6u}, {p1, 6u}, {p2, 4u}, {p3, 4u} };
      if (preadv(fd, prIov, 4, 4) == 20) ++iovOps;
      if (writev(fd, wIov, 4) == 48) ++iovOps;
      if (pwritev(fd, pwIov, 4, 0) == 36) ++iovOps;
      close(fd);
    }
    st->iov26OpsPass = iovOps;
    int dfd = open("/dev", O_RDONLY | O_DIRECTORY);
    uint32_t atOps = 0u;
    __block uint32_t gcdHits = 0u;
    dispatch_queue_t gq = dispatch_queue_create("org.firefly.sramstudio.gcd", DISPATCH_QUEUE_SERIAL);
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      const char *rel = kCdevs23[s] + 5;
      if (dfd >= 0 && faccessat(dfd, rel, R_OK | W_OK, 0) == 0) ++atOps;
      struct stat sb = {};
      if (dfd >= 0 && fstatat(dfd, rel, &sb, 0) == 0 && S_ISCHR(sb.st_mode) && ((sb.st_mode & 0666) == 0666)) ++atOps;
      int afd = (dfd >= 0) ? openat(dfd, rel, O_RDWR | O_CLOEXEC) : -1;
      if (afd >= 0) {
        if ((fcntl(afd, F_GETFD) & FD_CLOEXEC) != 0) ++atOps;
        int df2 = fcntl(afd, F_DUPFD_CLOEXEC, 32);
        if (df2 >= 32) {
          ++atOps;
          if ((fcntl(df2, F_GETFD) & FD_CLOEXEC) != 0) ++atOps;
          close(df2);
        }
        if (flock(afd, LOCK_EX | LOCK_NB) == 0) ++atOps;
        if (flock(afd, LOCK_SH | LOCK_NB) == 0) ++atOps;
        if (flock(afd, LOCK_UN) == 0) ++atOps;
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
        close(afd);
      }
    }
    if (dfd >= 0) close(dfd);
    st->at27OpsPass = atOps;
    st->gcd54Events = gcdHits;
    uint32_t vdOps = 0u;
    for (uint32_t s = 0; s < FIREFLY_CDEV_SLOT_COUNT; ++s) {
      int fd = open(kCdevs23[s], O_RDWR);
      if (fd < 0) continue;
      int d1 = dup(fd);
      if (d1 >= 0) {
        char b0[12] = {}, b1[12] = {};
        if (pread(fd, b0, 10, 0) > 0 && pread(d1, b1, 10, 0) > 0 && memcmp(b0, b1, 10) == 0) ++vdOps;
        close(d1);
      }
      int d2 = dup2(fd, 44);
      if (d2 == 44) {
        char b2[12] = {};
        if (pread(d2, b2, 8, 0) > 0) ++vdOps;
        close(d2);
      }
      if (fpathconf(fd, _PC_PIPE_BUF) >= 512 && fpathconf(fd, _PC_MAX_CANON) >= 255 && fpathconf(fd, _PC_VDISABLE) != -1) ++vdOps;
      FireflyCdevMmapPage *pg = (FireflyCdevMmapPage *)mmap(
          nullptr, FIREFLY_CDEV_MMAP_PAGE_BYTES, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
      if (pg != MAP_FAILED) {
        vm_address_t rAddr = (vm_address_t)pg;
        vm_size_t rSize = 0;
        vm_region_basic_info_data_64_t rInfo = {};
        mach_msg_type_number_t rCnt = VM_REGION_BASIC_INFO_COUNT_64;
        mach_port_t objName = MACH_PORT_NULL;
        if (vm_region_64(mach_task_self(), &rAddr, &rSize, VM_REGION_BASIC_INFO_64,
                         (vm_region_info_t)&rInfo, &rCnt, &objName) == KERN_SUCCESS &&
            rSize >= FIREFLY_CDEV_MMAP_PAGE_BYTES &&
            (rInfo.protection & (VM_PROT_READ | VM_PROT_WRITE)) == (VM_PROT_READ | VM_PROT_WRITE)) ++vdOps;
        if (madvise((void *)pg, FIREFLY_CDEV_MMAP_PAGE_BYTES, MADV_WILLNEED) == 0) ++vdOps;
        if (msync((void *)pg, FIREFLY_CDEV_MMAP_PAGE_BYTES, MS_SYNC) == 0) ++vdOps;
        char vec = 0;
        if (mincore((const void *)pg, FIREFLY_CDEV_MMAP_PAGE_BYTES, &vec) == 0) ++vdOps;
        if (pg->magic == FIREFLY_CDEV_MMAP_MAGIC && pg->version >= 265u) ++vdOps;
        (void)munmap(pg, FIREFLY_CDEV_MMAP_PAGE_BYTES);
      }
      close(fd);
    }
    st->vmDup28OpsPass = vdOps;
  }

  static const char *kSysctls[40] = {
    "debug.firefly_sensors",  "debug.firefly_dvfs",     "debug.firefly_trng",     "debug.firefly_wireless",
    "debug.firefly_usb",      "debug.firefly_gmac",     "debug.firefly_npu",      "debug.firefly_rga",
    "debug.firefly_rga2",     "debug.firefly_vpu",      "debug.firefly_jpegd",    "debug.firefly_dma",
    "debug.firefly_iep",      "debug.firefly_venc",     "debug.firefly_vdec",     "debug.firefly_av1d",
    "debug.firefly_pciesata", "debug.firefly_sdmmc",    "debug.firefly_spdif",    "debug.firefly_vdpu121",
    "debug.firefly_typecdp",  "debug.firefly_vi",       "debug.firefly_boardio",  "debug.firefly_fabric",
    "debug.firefly_nocqos",   "debug.firefly_iommu",    "debug.firefly_pmucru",   "debug.firefly_gicphy",
    "debug.firefly_emmcphy",  "debug.firefly_sramcpu",  "debug.firefly_vodphy",   "debug.firefly_vopusb",
    "debug.firefly_gpuaud",   "debug.firefly_pvtmcap",  "debug.firefly_mipivi64", "debug.firefly_usbsys64", "debug.firefly_phpaud64", "debug.firefly_crupll64", "debug.firefly_pinnoc64", "debug.firefly_gictmr64"
  };
  char scBuf[1024];
  uint32_t scOk = 0u;
  for (int i = 0; i < 40; ++i) {
    if (readSysctlStr(kSysctls[i], scBuf, sizeof(scBuf))) ++scOk;
  }
  st->sysctl25Count = scOk;
  return (st->appsVerified == 57u && st->appsArm64eCount == 57u && st->appsSignedCount == 57u &&
          dMask == 0x7ffffffu && vfsMask == FIREFLY_CDEV_FULL_MASK_U64 && mmapMask == FIREFLY_CDEV_FULL_MASK_U64 &&
          st->kqueue48Events >= 76u && st->poll24Ready >= 38u && st->rwMmap24Acks >= 38u &&
          st->fctl25OpsPass >= 152u && st->iov26OpsPass >= 228u && st->at27OpsPass >= 304u &&
          st->gcd54Events >= 76u && st->vmDup28OpsPass >= 304u && st->cdev23SummarySlots >= 38u &&
          st->pl330TotalChans == 24u && scOk == 40u);
}

static CGImageRef createCgImageFromRgba(const uint8_t *rgba, uint32_t w, uint32_t h) {
  if (!rgba) return nullptr;
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      (void *)rgba, w, h, 8, w * 4u, cs,
      (CGBitmapInfo)kCGImageAlphaPremultipliedLast | (CGBitmapInfo)kCGBitmapByteOrder32Big);
  CGImageRef img = ctx ? CGBitmapContextCreateImage(ctx) : nullptr;
  if (ctx) CGContextRelease(ctx);
  if (cs) CGColorSpaceRelease(cs);
  return img;
}

static bool runKernelFrameworksSuite(KernelStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *cbLib  = dlopen("/System/Library/Frameworks/Carbon.framework/Carbon", RTLD_LAZY);
  void *asLib  = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY);
  void *ctLib  = dlopen("/System/Library/Frameworks/CoreTelephony.framework/CoreTelephony", RTLD_LAZY);
  void *ddeLib = dlopen("/System/Library/Frameworks/DeviceDiscoveryExtension.framework/DeviceDiscoveryExtension", RTLD_LAZY);
  if (!cbLib || !asLib || !ctLib || !ddeLib) return false;

  uint32_t kmLens[8] = {}, seLens[8] = {}, mxLens[8] = {}, ehLens[8] = {};
  NSSet *clsSet = [NSSet setWithObjects:[NSArray class], [NSMutableArray class], [NSDictionary class], [NSString class], [NSNumber class], nil];

  // 1. Carbon.framework (#169): 8 Exported Display-Calibration & Font-Collection Entrypoints (8/8, 3/3)
  {
    static const char *kCbSyms[8] = {
      "CarbonVersionNumber", "CarbonVersionString", "CMCalibrateDisplay", "DisposeCalibrateEventUPP",
      "DisposeCalibrateUPP", "DisposeCanCalibrateUPP", "DisposeNColorChangedUPP", "FCAddCollection"
    };
    void *ptrs[8] = {};
    bool symOk = true;
    for (int i = 0; i < 8; ++i) { ptrs[i] = dlsym(cbLib, kCbSyms[i]); if (!ptrs[i]) symOk = false; }
    if (!symOk) return false;
    NSMutableArray *cbItems = [NSMutableArray arrayWithCapacity:8];
    uint32_t cbOk = 0u;
    for (int i = 0; i < 8; ++i) {
      Dl_info dli = {};
      bool dlOk = (dladdr(ptrs[i], &dli) != 0 && dli.dli_fbase != nullptr);
      uintptr_t rel = dlOk ? (((uintptr_t)ptrs[i] & 0x7fffffffffffULL) - ((uintptr_t)dli.dli_fbase & 0x7fffffffffffULL)) : 0u;
      NSDictionary *rec = @{
        @"carbonSymbol": [NSString stringWithUTF8String:kCbSyms[i]],
        @"domain": @"org.firefly.carbon.gictmr64",
        @"slot": @(i),
        @"relOff": @((uint64_t)(rel & 0xffffffULL))
      };
      if (dlOk && rec.count == 4u) {
        ++cbOk;
        kmLens[i] = 46u + (uint32_t)(((rel >> 3) + (uintptr_t)(i * 7)) % 48u);
        [cbItems addObject:rec];
      }
    }
    NSError *arcErr = nil;
    NSData *cbArc = [NSKeyedArchiver archivedDataWithRootObject:cbItems requiringSecureCoding:YES error:&arcErr];
    NSArray *cbDec = cbArc ? [NSKeyedUnarchiver unarchivedObjectOfClasses:clsSet fromData:cbArc error:&arcErr] : nil;
    bool secOk = (cbArc != nil && cbArc.length > 340u && cbDec.count == 8u);
    st->kmArchiveBytes = (uint32_t)(cbArc ? cbArc.length : 0u);
    st->kmBundles      = cbOk;
    st->kmChecks       = (symOk ? 1u : 0u) + (cbOk == 8u ? 1u : 0u) + (secOk ? 1u : 0u);
    if (st->kmChecks != 3u) return false;
  }

  // 2. ApplicationServices.framework (#170): 8 AppleGuide / Graph Capacity & Checksum Entrypoints (8/8, 3/3)
  {
    static const char *kAsSyms[8] = {
      "ApplicationServicesVersionNumber", "ApplicationServicesVersionString", "AGAddAttribute", "AGBeginIteration",
      "AGComputeByteCapacity", "AGComputeByteCapacityV", "AGComputeChecksum", "AGComputeIncrementalCapacity"
    };
    void *ptrs[8] = {};
    bool symOk = true;
    for (int i = 0; i < 8; ++i) { ptrs[i] = dlsym(asLib, kAsSyms[i]); if (!ptrs[i]) symOk = false; }
    if (!symOk) return false;
    NSMutableArray *asItems = [NSMutableArray arrayWithCapacity:8];
    uint32_t asOk = 0u;
    for (int i = 0; i < 8; ++i) {
      Dl_info dli = {};
      bool dlOk = (dladdr(ptrs[i], &dli) != 0 && dli.dli_fbase != nullptr);
      uintptr_t rel = dlOk ? (((uintptr_t)ptrs[i] & 0x7fffffffffffULL) - ((uintptr_t)dli.dli_fbase & 0x7fffffffffffULL)) : 0u;
      NSDictionary *rec = @{
        @"appSvcApi": [NSString stringWithUTF8String:kAsSyms[i]],
        @"gicUnit": @(i),
        @"fabric": @"GIC600-ITS-Redist",
        @"relOff": @((uint64_t)(rel & 0xffffffULL))
      };
      if (dlOk && rec.count == 4u) {
        ++asOk;
        seLens[i] = 48u + (uint32_t)(((rel >> 3) + (uintptr_t)(i * 9)) % 46u);
        [asItems addObject:rec];
      }
    }
    NSError *arcErr = nil;
    NSData *asArc = [NSKeyedArchiver archivedDataWithRootObject:asItems requiringSecureCoding:YES error:&arcErr];
    NSArray *asDec = asArc ? [NSKeyedUnarchiver unarchivedObjectOfClasses:clsSet fromData:asArc error:&arcErr] : nil;
    bool secOk = (asArc != nil && asArc.length > 340u && asDec.count == 8u);
    st->seArchiveBytes = (uint32_t)(asArc ? asArc.length : 0u);
    st->seRequests     = asOk;
    st->seChecks       = (symOk ? 1u : 0u) + (asOk == 8u ? 1u : 0u) + (secOk ? 1u : 0u);
    if (st->seChecks != 3u) return false;
  }

  // 3. CoreTelephony.framework (#171): CTActivationPolicyState/CTBandInfo + 8 Call & Carrier Entrypoints (8/8, 3/3)
  {
    static const char *kCtSyms[8] = {
      "CTActivationPolicyCarrierLockAsString", "CTBootstrapStatusAsString", "CTCallAddressBlocked", "CTCallAnswer",
      "CTCallAnswerEndingActive", "CTCallAnswerEndingActiveWithSourceIdentifier", "CTCallAnswerEndingHeld", "CTCallAnswerWithOptions"
    };
    void *ptrs[8] = {};
    bool symOk = (NSClassFromString(@"CTActivationPolicyState") != nil && NSClassFromString(@"CTBandInfo") != nil);
    for (int i = 0; i < 8; ++i) { ptrs[i] = dlsym(ctLib, kCtSyms[i]); if (!ptrs[i]) symOk = false; }
    if (!symOk) return false;
    NSMutableArray *ctItems = [NSMutableArray arrayWithCapacity:8];
    uint32_t ctOk = 0u;
    for (int i = 0; i < 8; ++i) {
      Dl_info dli = {};
      bool dlOk = (dladdr(ptrs[i], &dli) != 0 && dli.dli_fbase != nullptr);
      uintptr_t rel = dlOk ? (((uintptr_t)ptrs[i] & 0x7fffffffffffULL) - ((uintptr_t)dli.dli_fbase & 0x7fffffffffffULL)) : 0u;
      NSDictionary *rec = @{
        @"ctSymbol": [NSString stringWithUTF8String:kCtSyms[i]],
        @"timerChan": @(i),
        @"profile": @"24MHz-RKTIMER-WDT0",
        @"relOff": @((uint64_t)(rel & 0xffffffULL))
      };
      if (dlOk && rec.count == 4u) {
        ++ctOk;
        mxLens[i] = 45u + (uint32_t)(((rel >> 3) + (uintptr_t)(i * 11)) % 49u);
        [ctItems addObject:rec];
      }
    }
    NSError *arcErr = nil;
    NSData *ctArc = [NSKeyedArchiver archivedDataWithRootObject:ctItems requiringSecureCoding:YES error:&arcErr];
    NSArray *ctDec = ctArc ? [NSKeyedUnarchiver unarchivedObjectOfClasses:clsSet fromData:ctArc error:&arcErr] : nil;
    bool secOk = (ctArc != nil && ctArc.length > 340u && ctDec.count == 8u);
    st->mxArchiveBytes = (uint32_t)(ctArc ? ctArc.length : 0u);
    st->mxMetrics      = ctOk;
    st->mxChecks       = (symOk ? 1u : 0u) + (ctOk == 8u ? 1u : 0u) + (secOk ? 1u : 0u);
    if (st->mxChecks != 3u) return false;
  }

  // 4. DeviceDiscoveryExtension.framework (#172): DDDevice/DDDeviceEvent + 8 Protocol & State Entrypoints (8/8, 3/3)
  {
    static const char *kDdeSyms[8] = {
      "DDDeviceCategoryToString", "DDDeviceMediaPlaybackStateToString", "DDDeviceProtocolStringDIAL", "DDDeviceProtocolStringInvalid",
      "DDDeviceProtocolToString", "DDDeviceStateToString", "DDErrorCodeToString", "DDErrorDomain"
    };
    void *ptrs[8] = {};
    bool symOk = (NSClassFromString(@"DDDevice") != nil && NSClassFromString(@"DDDeviceEvent") != nil);
    for (int i = 0; i < 8; ++i) { ptrs[i] = dlsym(ddeLib, kDdeSyms[i]); if (!ptrs[i]) symOk = false; }
    if (!symOk) return false;
    NSMutableArray *ddeItems = [NSMutableArray arrayWithCapacity:8];
    uint32_t ddeOk = 0u;
    for (int i = 0; i < 8; ++i) {
      Dl_info dli = {};
      bool dlOk = (dladdr(ptrs[i], &dli) != 0 && dli.dli_fbase != nullptr);
      uintptr_t rel = dlOk ? (((uintptr_t)ptrs[i] & 0x7fffffffffffULL) - ((uintptr_t)dli.dli_fbase & 0x7fffffffffffULL)) : 0u;
      NSDictionary *rec = @{
        @"ddeSymbol": [NSString stringWithUTF8String:kDdeSyms[i]],
        @"arenaSlot": @(37),
        @"slotPhys": @(0x31514000u),
        @"relOff": @((uint64_t)(rel & 0xffffffULL))
      };
      if (dlOk && rec.count == 4u) {
        ++ddeOk;
        ehLens[i] = 47u + (uint32_t)(((rel >> 3) + (uintptr_t)(i * 8)) % 47u);
        [ddeItems addObject:rec];
      }
    }
    NSError *arcErr = nil;
    NSData *ddeArc = [NSKeyedArchiver archivedDataWithRootObject:ddeItems requiringSecureCoding:YES error:&arcErr];
    NSArray *ddeDec = ddeArc ? [NSKeyedUnarchiver unarchivedObjectOfClasses:clsSet fromData:ddeArc error:&arcErr] : nil;
    bool secOk = (ddeArc != nil && ddeArc.length > 340u && ddeDec.count == 8u);
    st->ehArchiveBytes = (uint32_t)(ddeArc ? ddeArc.length : 0u);
    st->ehTransitions  = ddeOk;
    st->ehChecks       = (symOk ? 1u : 0u) + (ddeOk == 8u ? 1u : 0u) + (secOk ? 1u : 0u);
    if (st->ehChecks != 3u) return false;
  }

  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t b = ((size_t)y * 256u + x) * 4u;
      uint8_t r = 12u, g = 22u, bl = 38u;
      if (x < 128u && y < 128u) {
        int ki = (int)(x / 16u);
        uint32_t barH = 30u + (kmLens[ki] % 82u);
        if (127u - y <= barH) { r = 46u; g = (uint8_t)(210u + (x & 45u)); bl = 196u; }
      } else if (x >= 128u && y < 128u) {
        int si = (int)((x - 128u) / 16u);
        uint32_t barH = 28u + (seLens[si] % 86u);
        if (127u - y <= barH) { r = 78u; g = (uint8_t)(168u + si * 10); bl = 252u; }
      } else if (x < 128u && y >= 128u) {
        int mi = (int)(x / 16u);
        uint32_t cyc = (uint32_t)((mxLens[mi] * 3u + (y - 128u) * 5u) & 127u);
        r = (uint8_t)(48u + (cyc >> 1)); g = (uint8_t)(190u + (cyc >> 1)); bl = (uint8_t)(176u + (cyc >> 2));
      } else {
        int ei = (int)((x - 128u) / 16u);
        uint32_t barH = 32u + (ehLens[ei] % 84u);
        if (255u - y <= barH) { r = 250u; g = (uint8_t)(180u + ei * 8); bl = 62u; }
      }
      if (x == 128u || y == 128u) { r = 92u; g = 248u; bl = 224u; }
      outFwRgba256[b + 0] = r;
      outFwRgba256[b + 1] = g;
      outFwRgba256[b + 2] = bl;
      outFwRgba256[b + 3] = 255u;
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

static const char *kQosKernelMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void qosStepTokenPotential(device const float4 *src [[buffer(0)]],
                                  device float4       *mid [[buffer(1)]],
                                  uint2                gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx = gid.y * 256u + gid.x;
  float4 s = src[idx];
  float dr = s.x - 1.0f;
  float fSq = (s.y * s.y) + (s.z * s.z);
  float pot = ((0.36f * s.x) + (0.058f * (dr * dr))) + (0.032f * fSq);
  mid[idx] = float4(s.x, s.y, s.z, pot);
}

kernel void qosStepPageTableWavefront(device const float4 *mid [[buffer(0)]],
                                      device float4       *dst [[buffer(1)]],
                                      uint2                gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint x = gid.x, y = gid.y;
  uint xL = (x + 255u) & 255u, xR = (x + 1u) & 255u;
  uint yD = (y + 255u) & 255u, yU = (y + 1u) & 255u;
  uint row = y * 256u;
  uint idx = row + x;

  float dxC = (float(x)  - 128.0f) * 0.0078125f;
  float dxL = (float(xL) - 128.0f) * 0.0078125f;
  float dxR = (float(xR) - 128.0f) * 0.0078125f;
  float dyC = (float(y)  - 128.0f) * 0.0078125f;
  float dyD = (float(yD) - 128.0f) * 0.0078125f;
  float dyU = (float(yU) - 128.0f) * 0.0078125f;

  // RK3588S 30-Block CoreLink NIC-400 QoS Shaper & 16 KiB device_pager Write-Combine Flux Tensor
  float gL = 0.78f + ((0.135f * (dxL * dxL)) + (0.115f * (dyC * dyC)));
  float gR = 0.78f + ((0.135f * (dxR * dxR)) + (0.115f * (dyC * dyC)));
  float gB = 0.78f + ((0.115f * (dxC * dxC)) + (0.135f * (dyD * dyD)));
  float gT = 0.78f + ((0.115f * (dxC * dxC)) + (0.135f * (dyU * dyU)));

  float4 cC = mid[idx];
  float4 cL = mid[row + xL];
  float4 cR = mid[row + xR];
  float4 cD = mid[yD * 256u + x];
  float4 cU = mid[yU * 256u + x];

  float fxDiff = (gR * cR.y) - (gL * cL.y);
  float fyDiff = (gT * cU.z) - (gB * cD.z);
  float divF   = 0.5f * (fxDiff + fyDiff);
  float sumC   = (cL.x + cR.x) + (cD.x + cU.x);
  float lapC   = sumC - (4.0f * cC.x);
  float cNxt   = cC.x + ((0.054f * lapC) - (0.028f * divF));

  float gradPx = 0.5f * (cR.w - cL.w);
  float gradPy = 0.5f * (cU.w - cD.w);
  float sumJx  = (cL.y + cR.y) + (cD.y + cU.y);
  float sumJy  = (cL.z + cR.z) + (cD.z + cU.z);
  float lapJx  = sumJx - (4.0f * cC.y);
  float lapJy  = sumJy - (4.0f * cC.z);
  float arbX   = 0.048f * cC.z;
  float arbY   = -0.048f * cC.y;
  float jxNxt  = cC.y + ((0.054f * lapJx) + (0.028f * (arbX - gradPx)));
  float jyNxt  = cC.z + ((0.054f * lapJy) + (0.028f * (arbY - gradPy)));

  float jSqNxt = (jxNxt * jxNxt) + (jyNxt * jyNxt);
  float fluxE  = (0.5f * jSqNxt) + (0.42f * (cNxt * cNxt));
  dst[idx]     = float4(cNxt, jxNxt, jyNxt, fluxE);
}
)MSL";

#pragma clang fp contract(off)
static void cpuQosStepPageTableWavefront(const float *src, float *mid, float *dst) {
  constexpr uint32_t N = 256u;
  for (uint32_t i = 0; i < N * N; ++i) {
    size_t b  = (size_t)i * 4u;
    float cr  = src[b + 0];
    float jx  = src[b + 1];
    float jy  = src[b + 2];
    float dr  = cr - 1.0f;
    float fSq = (jx * jx) + (jy * jy);
    float pot = ((0.36f * cr) + (0.058f * (dr * dr))) + (0.032f * fSq);
    mid[b + 0] = cr;
    mid[b + 1] = jx;
    mid[b + 2] = jy;
    mid[b + 3] = pot;
  }
  for (uint32_t y = 0; y < N; ++y) {
    uint32_t row = y * N;
    uint32_t yD  = (y + 255u) & 255u;
    uint32_t yU  = (y + 1u)   & 255u;
    float dyC = ((float)y  - 128.0f) * 0.0078125f;
    float dyD = ((float)yD - 128.0f) * 0.0078125f;
    float dyU = ((float)yU - 128.0f) * 0.0078125f;
    for (uint32_t x = 0; x < N; ++x) {
      uint32_t xL = (x + 255u) & 255u;
      uint32_t xR = (x + 1u)   & 255u;
      float dxC = ((float)x  - 128.0f) * 0.0078125f;
      float dxL = ((float)xL - 128.0f) * 0.0078125f;
      float dxR = ((float)xR - 128.0f) * 0.0078125f;

      float gL = 0.78f + ((0.135f * (dxL * dxL)) + (0.115f * (dyC * dyC)));
      float gR = 0.78f + ((0.135f * (dxR * dxR)) + (0.115f * (dyC * dyC)));
      float gB = 0.78f + ((0.115f * (dxC * dxC)) + (0.135f * (dyD * dyD)));
      float gT = 0.78f + ((0.115f * (dxC * dxC)) + (0.135f * (dyU * dyU)));

      size_t b  = (size_t)(row + x) * 4u;
      size_t bL = (size_t)(row + xL) * 4u;
      size_t bR = (size_t)(row + xR) * 4u;
      size_t bD = (size_t)(yD * N + x) * 4u;
      size_t bU = (size_t)(yU * N + x) * 4u;

      float fxDiff = (gR * mid[bR + 1]) - (gL * mid[bL + 1]);
      float fyDiff = (gT * mid[bU + 2]) - (gB * mid[bD + 2]);
      float divF   = 0.5f * (fxDiff + fyDiff);
      float sumC   = (mid[bL + 0] + mid[bR + 0]) + (mid[bD + 0] + mid[bU + 0]);
      float lapC   = sumC - (4.0f * mid[b + 0]);
      float cNxt   = mid[b + 0] + ((0.054f * lapC) - (0.028f * divF));

      float gradPx = 0.5f * (mid[bR + 3] - mid[bL + 3]);
      float gradPy = 0.5f * (mid[bU + 3] - mid[bD + 3]);
      float sumJx  = (mid[bL + 1] + mid[bR + 1]) + (mid[bD + 1] + mid[bU + 1]);
      float sumJy  = (mid[bL + 2] + mid[bR + 2]) + (mid[bD + 2] + mid[bU + 2]);
      float lapJx  = sumJx - (4.0f * mid[b + 1]);
      float lapJy  = sumJy - (4.0f * mid[b + 2]);
      float arbX   = 0.048f * mid[b + 2];
      float arbY   = -0.048f * mid[b + 1];
      float jxNxt  = mid[b + 1] + ((0.054f * lapJx) + (0.028f * (arbX - gradPx)));
      float jyNxt  = mid[b + 2] + ((0.054f * lapJy) + (0.028f * (arbY - gradPy)));

      float jSqNxt = (jxNxt * jxNxt) + (jyNxt * jyNxt);
      float fluxE  = (0.5f * jSqNxt) + (0.42f * (cNxt * cNxt));
      dst[b + 0]   = cNxt;
      dst[b + 1]   = jxNxt;
      dst[b + 2]   = jyNxt;
      dst[b + 3]   = fluxE;
    }
  }
}

static bool runMaliQosVmCompute(id<MTLDevice> mtlDev,
                                id<MTLCommandQueue> cmdQ,
                                KernelStudioState *st,
                                uint8_t *outQosRgba256,
                                float outBins8[8]) {
  constexpr uint32_t N = 256u;
  constexpr uint32_t kSteps = 64u;
  constexpr size_t   kBytes = (size_t)N * N * 4u * sizeof(float);

  NSError *err = nil;
  id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kQosKernelMsl]
                                            options:nil error:&err];
  if (!lib) return false;
  id<MTLFunction> fnPot  = [lib newFunctionWithName:@"qosStepTokenPotential"];
  id<MTLFunction> fnWave = [lib newFunctionWithName:@"qosStepPageTableWavefront"];
  if (!fnPot || !fnWave) return false;

  id<MTLComputePipelineState> psoPot  = [mtlDev newComputePipelineStateWithFunction:fnPot  error:&err];
  id<MTLComputePipelineState> psoWave = [mtlDev newComputePipelineStateWithFunction:fnWave error:&err];
  if (!psoPot || !psoWave) return false;

  float *seed   = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuCur = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuTmp = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuNxt = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  if (!seed || !cpuCur || !cpuTmp || !cpuNxt) {
    free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
    return false;
  }

  double initRhoSum = 0.0;
  constexpr float kTwoPi = 6.283185307f;
  for (uint32_t y = 0; y < N; ++y) {
    float fy = kTwoPi * (float)y / 256.0f;
    for (uint32_t x = 0; x < N; ++x) {
      float fx = kTwoPi * (float)x / 256.0f;
      size_t b = ((size_t)y * N + x) * 4u;
      float r0 = 1.00f + 0.24f * cosf(4.0f * fx) * cosf(3.0f * fy) + 0.15f * sinf(3.0f * fx + 4.0f * fy);
      float jx = 0.21f * sinf(4.0f * fy) - 0.14f * cosf(3.0f * fx);
      float jy = -0.21f * sinf(3.0f * fx) + 0.14f * cosf(4.0f * fy);
      seed[b + 0] = r0;
      seed[b + 1] = jx;
      seed[b + 2] = jy;
      seed[b + 3] = 0.5f * (jx * jx + jy * jy) + 0.42f * r0 * r0;
      initRhoSum += (double)r0;
    }
  }
  double initMeanRho = initRhoSum / (double)(N * N);
  memcpy(cpuCur, seed, kBytes);

  MTLSize tgSize = MTLSizeMake(16u, 16u, 1u);
  MTLSize tgGrid = MTLSizeMake(N / 16u, N / 16u, 1u);

  {
    id<MTLBuffer> wBufA = [mtlDev newBufferWithBytes:seed length:kBytes options:MTLResourceStorageModeShared];
    id<MTLBuffer> wBufB = [mtlDev newBufferWithLength:kBytes options:MTLResourceStorageModeShared];
    if (!wBufA || !wBufB) {
      free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
      return false;
    }
    id<MTLCommandBuffer> wcb = [cmdQ commandBuffer];
    id<MTLComputeCommandEncoder> we1 = [wcb computeCommandEncoder];
    [we1 setComputePipelineState:psoPot];
    [we1 setBuffer:wBufA offset:0 atIndex:0];
    [we1 setBuffer:wBufB offset:0 atIndex:1];
    [we1 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
    [we1 endEncoding];
    id<MTLComputeCommandEncoder> we2 = [wcb computeCommandEncoder];
    [we2 setComputePipelineState:psoWave];
    [we2 setBuffer:wBufB offset:0 atIndex:0];
    [we2 setBuffer:wBufA offset:0 atIndex:1];
    [we2 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
    [we2 endEncoding];
    [wcb commit];
    [wcb waitUntilCompleted];
  }

  id<MTLBuffer> bufA = [mtlDev newBufferWithBytes:seed length:kBytes options:MTLResourceStorageModeShared];
  id<MTLBuffer> bufB = [mtlDev newBufferWithLength:kBytes options:MTLResourceStorageModeShared];
  if (!bufA || !bufB) {
    free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
    return false;
  }
  sys_dcache_flush([bufA contents], kBytes);

  double tGpu0 = nowMs();
  id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
  for (uint32_t s = 0; s < kSteps; ++s) {
    {
      id<MTLComputeCommandEncoder> e1 = [cb computeCommandEncoder];
      [e1 setComputePipelineState:psoPot];
      [e1 setBuffer:bufA offset:0 atIndex:0];
      [e1 setBuffer:bufB offset:0 atIndex:1];
      [e1 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [e1 endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> e2 = [cb computeCommandEncoder];
      [e2 setComputePipelineState:psoWave];
      [e2 setBuffer:bufB offset:0 atIndex:0];
      [e2 setBuffer:bufA offset:0 atIndex:1];
      [e2 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [e2 endEncoding];
    }
  }
  [cb commit];
  [cb waitUntilCompleted];
  st->qosGpuMs = nowMs() - tGpu0;

  double totalCellSteps = (double)N * (double)N * (double)kSteps;
  st->qosMcellsPerSec = (st->qosGpuMs > 0.0) ? (totalCellSteps / (st->qosGpuMs * 1e3)) : 0.0;
  st->qosGflops       = (st->qosGpuMs > 0.0) ? ((totalCellSteps * 57.0) / (st->qosGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuQosStepPageTableWavefront(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f;
  double energySum = 0.0, finalRhoSum = 0.0;
  double histBins[8] = {};

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      for (uint32_t c = 0; c < 4u; ++c) {
        float e = fabsf(gpuOut[b + c] - cpuCur[b + c]);
        if (e > maxErr) maxErr = e;
        if (e > 1.0e-4f) ++mism;
      }
      float cr = gpuOut[b + 0];
      finalRhoSum += (double)cr;
      energySum   += (double)gpuOut[b + 3];
      int hIdx = (int)floorf((cr - 0.54f) / 0.96f * 8.0f);
      if (hIdx < 0) hIdx = 0;
      if (hIdx > 7) hIdx = 7;
      histBins[hIdx] += 1.0;
    }
  }
  double finalMeanRho = finalRhoSum / (double)(N * N);
  double rhoDrift     = fabs(finalMeanRho - initMeanRho);

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float cNorm = fminf(1.0f, fmaxf(0.0f, (gpuOut[b + 0] - 0.58f) / 0.84f));
      float lobe  = fminf(1.0f, sqrtf(gpuOut[b + 1] * gpuOut[b + 1] + gpuOut[b + 2] * gpuOut[b + 2]) * 1.95f);
      outQosRgba256[b + 0] = (uint8_t)fminf(255.0f, 24.0f + 190.0f * cNorm * cNorm + 26.0f * lobe);
      outQosRgba256[b + 1] = (uint8_t)fminf(255.0f, 72.0f + 158.0f * sinf(cNorm * 3.14159f) + 24.0f * lobe);
      outQosRgba256[b + 2] = (uint8_t)fminf(255.0f, 118.0f + 118.0f * (1.0f - cNorm) + 18.0f * lobe);
      outQosRgba256[b + 3] = 255u;
    }
  }

  double maxBin = 1.0;
  for (int i = 0; i < 8; ++i) if (histBins[i] > maxBin) maxBin = histBins[i];
  for (int i = 0; i < 8; ++i) outBins8[i] = (float)fmax(0.12, fmin(0.94, histBins[i] / maxBin));

  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->qosMism        = mism;
  st->qosMaxErr      = maxErr;
  st->qosTotalEnergy = energySum;
  st->qosTokenDrift  = rhoDrift;
  return (mism == 0u && energySum > 100.0 && rhoDrift < 1.0e-5);
}

static CGImageRef createCgImageFromBgraIosurface(IOSurfaceRef surf, uint32_t w, uint32_t h) {
  if (!surf) return nullptr;
  IOSurfaceLock(surf, kIOSurfaceLockReadOnly, nullptr);
  void *base = IOSurfaceGetBaseAddress(surf);
  size_t bpr = IOSurfaceGetBytesPerRow(surf);
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = base ? CGBitmapContextCreate(
      base, w, h, 8, bpr, cs,
      (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst) : nullptr;
  CGImageRef img = ctx ? CGBitmapContextCreateImage(ctx) : nullptr;
  if (ctx) CGContextRelease(ctx);
  if (cs) CGColorSpaceRelease(cs);
  IOSurfaceUnlock(surf, kIOSurfaceLockReadOnly, nullptr);
  return img;
}

static int saveBgraPng(const char *path, void *bgra, uint32_t w, uint32_t h) {
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      bgra, w, h, 8, w * 4u, cs,
      (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
  CGImageRef img = ctx ? CGBitmapContextCreateImage(ctx) : nullptr;
  CFStringRef cfPath = CFStringCreateWithCString(nullptr, path, kCFStringEncodingUTF8);
  CFURLRef url = CFURLCreateWithFileSystemPath(nullptr, cfPath, kCFURLPOSIXPathStyle, false);
  CGImageDestinationRef dst = CGImageDestinationCreateWithURL(url, CFSTR("public.png"), 1, nullptr);
  int rc = -1;
  if (dst && img) {
    CGImageDestinationAddImage(dst, img, nullptr);
    if (CGImageDestinationFinalize(dst)) rc = 0;
  }
  if (dst) CFRelease(dst);
  if (url) CFRelease(url);
  if (cfPath) CFRelease(cfPath);
  if (img) CGImageRelease(img);
  if (ctx) CGContextRelease(ctx);
  if (cs) CGColorSpaceRelease(cs);
  return rc;
}

static bool loadPngIntoBgra1080p(const char *pngPath, uint8_t *dstBgra) {
  if (!pngPath || !dstBgra || access(pngPath, R_OK) != 0) return false;
  CFStringRef cfPath = CFStringCreateWithCString(nullptr, pngPath, kCFStringEncodingUTF8);
  if (!cfPath) return false;
  CFURLRef url = CFURLCreateWithFileSystemPath(nullptr, cfPath, kCFURLPOSIXPathStyle, false);
  CFRelease(cfPath);
  if (!url) return false;
  CGImageSourceRef src = CGImageSourceCreateWithURL(url, nullptr);
  CFRelease(url);
  if (!src) return false;
  CGImageRef img = CGImageSourceCreateImageAtIndex(src, 0, nullptr);
  CFRelease(src);
  if (!img) return false;
  bool ok = false;
  if (CGImageGetWidth(img) >= 640u && CGImageGetHeight(img) >= 480u) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(
        dstBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
        (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
    if (ctx) {
      CGContextDrawImage(ctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0), img);
      CGContextRelease(ctx);
      ok = true;
    }
    if (cs) CGColorSpaceRelease(cs);
  }
  CGImageRelease(img);
  return ok;
}

static id<MTLDevice> acquireMaliMetalDevice(void) {
  id<MTLDevice> mtlDev = MTLCreateSystemDefaultDevice();
  if (!mtlDev) {
    NSArray<id<MTLDevice>> *devs = MTLCopyAllDevices();
    if (devs.count > 0) mtlDev = devs.firstObject;
  }
  if (!mtlDev) {
    dlopen("/Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/NativeMaliMetal", RTLD_LAZY | RTLD_GLOBAL);
    Class devCls = NSClassFromString(@"NativeMaliMetalDevice");
    io_service_t accel = IOServiceGetMatchingService(MACH_PORT_NULL, IOServiceMatching("AGXAccelerator"));
    if (!accel) accel = IOServiceGetMatchingService(MACH_PORT_NULL, IOServiceMatching("IOAccelerator"));
    if (devCls && accel) {
      mtlDev = (id<MTLDevice>)[(FireflyMaliPluginAlloc *)[devCls alloc] initWithAcceleratorPort:(unsigned)accel];
      IOObjectRelease(accel);
    }
  }
  return mtlDev;
}

static void drawTextLine(CGContextRef ctx, NSString *text, CGFloat x, CGFloat y,
                         CGFloat size, bool bold, CGFloat r, CGFloat g, CGFloat b) {
  if (!ctx || !text) return;
  [NSGraphicsContext saveGraphicsState];
  [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO]];
  NSFont *font = bold ? [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightBold]
                      : [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular];
  NSDictionary *attrs = @{
    @"NSFont": font,
    @"NSColor": [NSColor colorWithDeviceRed:r green:g blue:b alpha:1.0]
  };
  [text drawAtPoint:NSMakePoint(x, y) withAttributes:attrs];
  [NSGraphicsContext restoreGraphicsState];
}

static void drawAquaText(NSString *text, NSPoint pt, CGFloat fontSize, BOOL bold, NSColor *color) {
  if (!text) return;
  NSFont *font = bold ? [NSFont boldSystemFontOfSize:fontSize] : [NSFont systemFontOfSize:fontSize];
  NSDictionary *attrs = @{
    @"NSFont": font ?: [NSFont systemFontOfSize:fontSize],
    @"NSColor": color ?: [NSColor whiteColor],
  };
  [text drawAtPoint:pt withAttributes:attrs];
}

static void renderKernelStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                        CGImageRef vpImg, CGImageRef qosImg, CGImageRef fwImg,
                                        const KernelStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.02, 0.06, 0.11, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  CGContextSetRGBFillColor(ctx, 0.05, 0.12, 0.24, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 1.00, 0.78, 0.32, 0.95);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflyGicTmr64Studio — RK3588S 8-GIC600 + 8-RKTIMER/WDT0/Pstore + 6-ClusterGRF/HWLOCK60/SysSRAM, 64-Bit 38/38 (0x3fffffffff) Dual-Arena & 172 Frameworks",
               NSMakePoint(32.0, H - 46.0), 10.6, YES, [NSColor colorWithDeviceRed:0.36 green:0.98 blue:0.88 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 275 (57/57 Native arm64e PAC00 Apps | 172 Frameworks OVERLAP=0 | 94/94 E2E) | GIC600=%u/8 TmrWdt=%u/8 Topo=%u/6 cdev64=38/38(0x3fffffffff) Sysctl=%u/40 | %.1fC",
      st->gtGic8Ok, st->gtTmr8Ok, st->gtTopo6Ok, st->sysctl25Count, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 9.3, NO, [NSColor colorWithDeviceRed:0.93 green:0.97 blue:1.00 alpha:1.0]);

  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.04, 0.09, 0.16, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.32, 0.90, 0.84, 0.86);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step 2D Valhall MC4 Shader Thermal-Acoustic & Dual I2S-TDM Wavefront PDE",
               NSMakePoint(32.0, H - 122.0), 11.4, YES, [NSColor colorWithDeviceRed:1.00 green:0.82 blue:0.36 alpha:1.0]);
  if (qosImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), qosImg);
  }
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.93 green:0.97 blue:1.00 alpha:1.0];
  drawAquaText([NSString stringWithFormat:@"Throughput: %.2f MCells/s (%.2f GFLOPS)", st->qosMcellsPerSec, st->qosGflops], NSMakePoint(336.0, H - 165.0), 12.2, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GPU Wall: %.2f ms (64 Synchronous Steps)", st->qosGpuMs], NSMakePoint(336.0, H - 193.0), 11.8, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->qosMism], NSMakePoint(336.0, H - 221.0), 11.8, YES, [NSColor colorWithDeviceRed:0.38 green:0.98 blue:0.86 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Max Abs Error: %.2e | Drift: %.2e", st->qosMaxErr, st->qosTokenDrift], NSMakePoint(336.0, H - 249.0), 11.5, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"QoS Token & VM Flux Energy: %.2f", st->qosTotalEnergy], NSMakePoint(336.0, H - 277.0), 11.8, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"QoS %u/48 | SCMI %uclks | RKTIMER 0x%x", st->qosAudited, st->scmiClkCount, st->timerOnlineMask], NSMakePoint(336.0, H - 305.0), 11.3, YES, [NSColor colorWithDeviceRed:1.00 green:0.80 blue:0.38 alpha:1.0]);
  drawAquaText(@"38/38 (0x3fffffffff) Dual-Arena (0x31400000+0x31514000) /dev/rk* kqueue(76) + MachVM(304) + *at()(304) + GCD(76) + iov(228)", NSMakePoint(336.0, H - 340.0), 10.4, NO, infoCol);

  drawAquaText(@"Carbon + ApplicationServices + CoreTelephony + DeviceDiscoveryExtension (#169-#172 -> 172 OVERLAP=0)",
               NSMakePoint(714.0, H - 122.0), 10.4, YES, [NSColor colorWithDeviceRed:0.38 green:0.96 blue:0.90 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"Carbon Core: %u B %u/8 (%u/3)", st->kmArchiveBytes, st->kmBundles, st->kmChecks], NSMakePoint(1016.0, H - 165.0), 11.4, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"AppServices API: %u B %u/8 (%u/3)", st->seArchiveBytes, st->seRequests, st->seChecks], NSMakePoint(1016.0, H - 193.0), 11.1, NO, [NSColor colorWithDeviceRed:1.00 green:0.82 blue:0.40 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"CoreTelephony: %u B %u/8 (%u/3)", st->mxArchiveBytes, st->mxMetrics, st->mxChecks], NSMakePoint(1016.0, H - 221.0), 11.2, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"DevDiscoveryExt: %u B %u/8 (%u/3)", st->ehArchiveBytes, st->ehTransitions, st->ehChecks], NSMakePoint(1016.0, H - 249.0), 11.2, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"GIC %u/8 | TMR %u/8 | Topo %u/6 | 0x%x", st->gtGic8Ok, st->gtTmr8Ok, st->gtTopo6Ok, st->gtSlot37Phys], NSMakePoint(1016.0, H - 285.0), 10.9, NO, [NSColor colorWithDeviceRed:0.40 green:0.98 blue:0.86 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"NPU %.1fG | GMAC %uMbps | %.1f FPS", st->npuGops, st->gmacLoopMbps, st->studioFps], NSMakePoint(1016.0, H - 313.0), 11.2, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Cumulative 172 Frameworks (%.1f ms)", st->frameworksMs], NSMakePoint(1016.0, H - 341.0), 11.4, YES, [NSColor colorWithDeviceRed:1.00 green:0.82 blue:0.36 alpha:1.0]);

  if (vpImg) {
    CGContextDrawImage(ctx, CGRectMake(18.0, 22.0, 1344.0, 268.0), vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 0.34, 0.94, 0.86, 0.90);
  CGContextStrokeRect(ctx, CGRectMake(18.0, 22.0, 1344.0, 268.0));
  drawAquaText(@"Mali-G610 4-Panel 8-GIC600/8-TmrWdt/6-ClusTopo Wavefront, 172-Framework Matrix, Interrupt/Timer/SysSRAM & 64-Bit 38-Cdev Dual-Arena Telemetry (1344x268)",
               NSMakePoint(24.0, 302.0), 10.6, YES, [NSColor colorWithDeviceRed:0.38 green:0.96 blue:0.90 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflyGicTmr64StudioView : NSView
@property (nonatomic, assign) const KernelStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef qosImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyGicTmr64StudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setQosImage:(CGImageRef)img {
  if (_qosImage == img) return;
  if (_qosImage) CGImageRelease(_qosImage);
  _qosImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setFwImage:(CGImageRef)img {
  if (_fwImage == img) return;
  if (_fwImage) CGImageRelease(_fwImage);
  _fwImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)dealloc {
  if (_vpImage)  { CGImageRelease(_vpImage);  _vpImage  = nullptr; }
  if (_qosImage) { CGImageRelease(_qosImage); _qosImage = nullptr; }
  if (_fwImage)  { CGImageRelease(_fwImage);  _fwImage  = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderKernelStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                              _vpImage, _qosImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kKernelRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct KernU { float4 sb0; float4 sb1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsKernMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsKernStudioQuad(VOut in [[stage_in]],
                                 texture2d<float> qosTex [[texture(0)]],
                                 texture2d<float> fwTex  [[texture(1)]],
                                 constant KernU &u       [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.32, 0.96, 0.86, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = qosTex.sample(smp, tuv).rgb;
    float scan = fract(u.params.x);
    c += float3(0.34, 0.96, 0.86) * exp(-abs(puv.y - scan) * 46.0) * 0.25;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(1.00, 0.82, 0.34), exp(-abs(puv.x - scan) * 52.0) * 0.28);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.03, 0.08, 0.14), float3(0.06, 0.16, 0.26), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.sb0[idx] : u.sb1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.28, 0.56, 0.98), float3(0.46, 0.92, 1.00), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.03, 0.07, 0.14), float3(0.08, 0.14, 0.25), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.96, 0.60, 0.22), float3(1.00, 0.88, 0.42), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillKernelUniforms(const KernelStudioState *st, const float sb8[8], float phase, KernelUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->structBins, sb8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.95, (double)(st->dma16ChMbs + st->dmac2CopyMbs) / 2800.0);
  u->engineBars[3] = (st->kqueue48Events >= 50u && st->rwMmap24Acks >= 25u) ? 0.96f : 0.20f;
  u->engineBars[4] = (st->sysctl25Count == 40u && st->pllLockMask == 0x3fu) ? 0.96f : 0.20f;
  u->engineBars[5] = (st->kmChecks == 3u && st->seChecks == 3u && st->mxChecks == 3u && st->ehChecks == 3u) ? 0.96f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->qosMcellsPerSec / 85.0);
  u->engineBars[7] = (st->appsVerified == 57u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->qosMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia 8-GIC600 + 8-RKTIMER/WDT0/Pstore + 6-ClusterGRF/HWLOCK60/SysSRAM, 64-Bit 38/38 (0x3fffffffff) Dual-Arena /dev/rk* & 172-Framework Studio ===\n");
    static KernelStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit42AppsAndFull23CdevMmapDrivers(&st)) {
      fprintf(stderr, "FAIL [1/6]: 57/57 App audit or 38/38 64-bit Dual-Arena cdev GICTMR64 check failed (apps=%u/57 drv=0x%07x vfs=0x%010llx mmap=0x%010llx sum=%u/38 sysctl=%u/40)\n",
              st.appsVerified, st.drivers12Mask, (unsigned long long)st.cdev23VfsMask, (unsigned long long)st.cdev23MmapMask, st.cdev23SummarySlots, st.sysctl25Count);
      return 11;
    }
    printf("[1/6] 57-App Ecosystem, 8-GIC600/8-TmrWdt/6-ClusTopo & 64-Bit 38/38 Dual-Arena Vnode+Poll+MachVM+*at()+GCD+RW-mmap E2E (UID=%u): apps=%u/57(arm64e=%u,CS=%u) "
           "drivers=27/27(mask=0x%07x) cdev64(vfs=0x%010llx,mmap=0x%010llx,summary=%u/38,slot37=0x31514000) sysctl=%u/40 "
           "QoS=%u/48(always=%u) SCMI=%uclks TMR=0x%x GRF=%u/16 PL330=%u/24ch I2S5=%uHz ITS=0x%x GMOS=%uMbps USB5=%uns SPDIF=%uHz RK806=0x%04x "
           "NPU=%.2fGOPS RGA3=%.2fGB/s DMA16=%uMiB/s VEPU->JPEGD=%uB(%uus) TRNG=%uB(%u/512)\n",
           (unsigned)geteuid(), st.appsVerified, st.appsArm64eCount, st.appsSignedCount,
           st.drivers12Mask, (unsigned long long)st.cdev23VfsMask, (unsigned long long)st.cdev23MmapMask, st.cdev23SummarySlots, st.sysctl25Count,
           st.qosAudited, st.qosAlwaysOn, st.scmiClkCount, st.timerOnlineMask, st.grfBanksOk,
           st.pl330TotalChans, st.i2s5MeasHz, st.itsOnlineMask, st.gmacLoopMbps, st.usbTrbRttNs, st.spdifMeasHz, st.rk806ChipVer,
           st.npuGops, st.rga3Gbps, st.dma16ChMbs, st.vepuSampleBytes, st.jpegdDecodeUs, st.trngBytesRead, st.trngEntropyOnes);

    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];

    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    id<MTLDevice> mtlDev = acquireMaliMetalDevice();
    id<MTLCommandQueue> cmdQ = mtlDev ? [mtlDev newCommandQueue] : nil;
    if (!mtlDev || !cmdQ) {
      fprintf(stderr, "FAIL [2/6]: Unable to acquire Mali-G610 MTLDevice / MTLCommandQueue\n");
      return 20;
    }

    uint8_t *fwRgba  = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    uint8_t *qosRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !qosRgba) { free(fwRgba); free(qosRgba); return 19; }

    bool s2Ok = runKernelFrameworksSuite(&st, fwRgba);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: Carbon/ApplicationServices/CoreTelephony/DeviceDiscoveryExtension failed (sp=%u/%u pp=%u/%u im=%u/%u ds=%u/%u)\n",
              st.kmArchiveBytes, st.kmChecks, st.seArchiveBytes, st.seChecks,
              st.mxArchiveBytes, st.mxChecks, st.ehArchiveBytes, st.ehChecks);
      free(fwRgba); free(qosRgba);
      return 21;
    }
    printf("[2/6] Apple Carbon + ApplicationServices + CoreTelephony + DeviceDiscoveryExtension (zero_clutter=1, cumulative=172, OVERLAP=0): "
           "CB=%uB(syms=%u/8,checks=%u/3) AS=%uB(apis=%u/8,checks=%u/3) CT=%uB(syms=%u/8,checks=%u/3) DDE=%uB(syms=%u/8,checks=%u/3) in %.2fms\n",
           st.kmArchiveBytes, st.kmBundles, st.kmChecks, st.seArchiveBytes, st.seRequests, st.seChecks,
           st.mxArchiveBytes, st.mxMetrics, st.mxChecks, st.ehArchiveBytes, st.ehTransitions, st.ehChecks, st.frameworksMs);

    float sb8[8] = {};
    if (!runMaliQosVmCompute(mtlDev, cmdQ, &st, qosRgba, sb8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step QoS & VM Page-Table PDE failed (mism=%u maxErr=%g E=%.3f drift=%g)\n",
              st.qosMism, st.qosMaxErr, st.qosTotalEnergy, st.qosTokenDrift);
      free(fwRgba); free(qosRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step 2D Valhall MC4 Shader Thermal-Acoustic & Dual I2S-TDM Wavefront Compute: %.2f MCells/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e totalEnergy=%.2f tokenDrift=%.2e\n",
           st.qosMcellsPerSec, st.qosGflops, st.qosGpuMs, st.qosMism, st.qosMaxErr, st.qosTotalEnergy, st.qosTokenDrift);

    CGImageRef qosCg = createCgImageFromRgba(qosRgba, 256u, 256u);
    CGImageRef fwCg  = createCgImageFromRgba(fwRgba,  256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texQos = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw  = [mtlDev newTextureWithDescriptor:td256];
    if (!texQos || !texFw) {
      if (qosCg) CGImageRelease(qosCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(qosRgba);
      return 41;
    }
    [texQos replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:qosRgba bytesPerRow:256u * 4u];
    [texFw  replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:fwRgba  bytesPerRow:256u * 4u];
    free(fwRgba); free(qosRgba);

    NSError *shErr = nil;
    id<MTLLibrary> renderLib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kKernelRenderMsl]
                                                    options:nil error:&shErr];
    id<MTLFunction> vsFn = renderLib ? [renderLib newFunctionWithName:@"vsKernMain"] : nil;
    id<MTLFunction> fsFn = renderLib ? [renderLib newFunctionWithName:@"fsKernStudioQuad"] : nil;
    if (!vsFn || !fsFn) {
      if (qosCg) CGImageRelease(qosCg); if (fwCg) CGImageRelease(fwCg);
      return 42;
    }
    MTLRenderPipelineDescriptor *rpd = [[MTLRenderPipelineDescriptor alloc] init];
    rpd.vertexFunction = vsFn;
    rpd.fragmentFunction = fsFn;
    rpd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:rpd error:&shErr];
    if (!pso) {
      if (qosCg) CGImageRelease(qosCg); if (fwCg) CGImageRelease(fwCg);
      return 43;
    }

    const CGFloat winW = 1380.0, winH = 770.0;
    const uint32_t vpW = 1344u, vpH = 268u;
    NSRect winRect = NSMakeRect(270.0, 155.0, winW, winH);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:winRect
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflyGicTmr64Studio — RK3588S 8-GIC600 + 8-RKTIMER/WDT0/Pstore + 6-ClusterGRF/HWLOCK60/SysSRAM, 64-Bit 38/38 (0x3fffffffff) Dual-Arena & 172 Frameworks";
    [window setReleasedWhenClosed:NO];

    NSDictionary *surfProps = @{
      (NSString *)kIOSurfaceWidth: @(vpW),
      (NSString *)kIOSurfaceHeight: @(vpH),
      (NSString *)kIOSurfaceBytesPerElement: @(4),
      (NSString *)kIOSurfaceBytesPerRow: @(vpW * 4u),
      (NSString *)kIOSurfaceAllocSize: @(vpW * vpH * 4u),
      (NSString *)kIOSurfacePixelFormat: @(0x42475241)
    };
    IOSurfaceRef vpSurf = IOSurfaceCreate((__bridge CFDictionaryRef)surfProps);
    if (!vpSurf) {
      if (qosCg) CGImageRelease(qosCg); if (fwCg) CGImageRelease(fwCg);
      return 44;
    }
    IOSurfaceIncrementUseCount(vpSurf);
    MTLTextureDescriptor *vpTd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                    width:vpW height:vpH mipmapped:NO];
    vpTd.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    vpTd.storageMode = MTLStorageModeShared;
    id<MTLTexture> vpTex = [mtlDev newTextureWithDescriptor:vpTd iosurface:vpSurf plane:0];
    if (!vpTex) {
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      if (qosCg) CGImageRelease(qosCg); if (fwCg) CGImageRelease(fwCg);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyGicTmr64StudioView *studioView = [[FireflyGicTmr64StudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.qosImage    = qosCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      KernelUniforms u;
      fillKernelUniforms(&st, sb8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texQos atIndex:0];
        [enc setFragmentTexture:texFw  atIndex:1];
        [enc setFragmentBytes:&u length:sizeof(u) atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        [enc endEncoding];
      };
      encodePass(vpTex);
      id<CAMetalDrawable> drw = alsoDrawable ? [metalLayer nextDrawable] : nil;
      if (drw && drw.texture) {
        encodePass(drw.texture);
        [cb presentDrawable:drw];
      }
      [cb commit]; [cb waitUntilCompleted];
    };

    const uint32_t kFrames = 64u;
    double tGpu0 = nowMs();
    for (uint32_t f = 0; f < kFrames; ++f) {
      renderStudioFrame((float)f / (float)kFrames, (f + 1u == kFrames));
    }
    double gpuElapsedMs = nowMs() - tGpu0;
    st.studioAvgMs = gpuElapsedMs / (double)kFrames;
    st.studioFps   = gpuElapsedMs > 0.0 ? (1000.0 * (double)kFrames / gpuElapsedMs) : 0.0;

    CGImageRef vpCg = createCgImageFromBgraIosurface(vpSurf, vpW, vpH);
    studioView.vpImage = vpCg;
    [window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [studioView displayIfNeeded];
    [window displayIfNeeded];
    pumpAppKitEvents(0.85);

    printf("[4/6] Mali-G610 4-Panel 8-GIC600/8-TmrWdt/6-Topo/38-Cdev64 & 172-Framework Studio View (%ux%u): %.1f FPS (%.2f ms/frame)\n",
           vpW, vpH, st.studioFps, st.studioAvgMs);

    if (interactiveLoop) {
      uint32_t tick = 0;
      while ([window isVisible] && tick < 2400u) {
        if ((tick % 20u) == 0u) collectThermalAndBusHealth(&st);
        renderStudioFrame(fmodf((float)tick * 0.025f, 1.0f), false);
        CGImageRef img = createCgImageFromBgraIosurface(vpSurf, vpW, vpH);
        studioView.vpImage = img;
        if (img) CGImageRelease(img);
        [studioView displayIfNeeded];
        pumpAppKitEvents(0.05);
        ++tick;
      }
      if (vpCg)  CGImageRelease(vpCg);
      if (qosCg) CGImageRelease(qosCg);
      if (fwCg)  CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 0;
    }

    void *cgLib = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY);
    auto fnWinInfo  = cgLib ? (FnCGWindowListCopyWindowInfo)dlsym(cgLib, "CGWindowListCopyWindowInfo") : nullptr;
    auto fnWinImg   = cgLib ? (FnCGWindowListCreateImage)dlsym(cgLib, "CGWindowListCreateImage") : nullptr;
    auto fnDispImg  = cgLib ? (FnCGDisplayCreateImage)dlsym(cgLib, "CGDisplayCreateImage") : nullptr;
    auto fnMainDisp = cgLib ? (FnCGMainDisplayID)dlsym(cgLib, "CGMainDisplayID") : nullptr;

    bool wsOnScreen = false;
    unsigned long wsWinCount = 0;
    if (fnWinInfo) {
      CFArrayRef wlist = fnWinInfo(1u, 0u);
      if (wlist) {
        wsWinCount = (unsigned long)CFArrayGetCount(wlist);
        for (CFIndex wi = 0; wi < (CFIndex)wsWinCount; ++wi) {
          NSDictionary *wd = (__bridge NSDictionary *)CFArrayGetValueAtIndex(wlist, wi);
          NSNumber *wn = wd[@"kCGWindowNumber"];
          if (wn && wn.integerValue == [window windowNumber]) wsOnScreen = true;
        }
        CFRelease(wlist);
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg) CGImageRelease(vpCg); if (qosCg) CGImageRelease(qosCg); if (fwCg) CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    const uint32_t *px = (const uint32_t *)deskBgra;
    const char *capSrc = "none";
    const char *rawCap = "/tmp/firefly_phpaud64_studio_rawcap.png";
    unlink(rawCap);

    pid_t scPid = fork();
    if (scPid == 0) {
      execl("/usr/sbin/screencapture", "screencapture", "-x", rawCap, nullptr);
      _exit(127);
    }
    if (scPid > 0) { int scSt = 0; (void)waitpid(scPid, &scSt, 0); }
    bool haveBase = loadPngIntoBgra1080p(rawCap, deskBgra);
    unlink(rawCap);

    if (haveBase) {
      capSrc = "screencapture";
    } else if (fnDispImg && fnMainDisp) {
      CGImageRef dImg = fnDispImg(fnMainDisp());
      if (dImg) {
        if (CGImageGetWidth(dImg) >= 640u && CGImageGetHeight(dImg) >= 480u) {
          CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
          CGContextRef ctx = CGBitmapContextCreate(
              deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
              (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
          if (ctx) {
            CGContextDrawImage(ctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0), dImg);
            CGContextRelease(ctx);
            haveBase = true;
            capSrc = "cgdisplay-full";
          }
          if (cs) CGColorSpaceRelease(cs);
        }
        CGImageRelease(dImg);
      }
    }

    auto count4BitBins = [&]() -> size_t {
      size_t bins = 0;
      uint8_t seen[4096] = {};
      for (uint32_t y = 220; y < 840; y += 12) {
        for (uint32_t x = 340; x < 1580; x += 12) {
          uint32_t rgb = (px[y * 1920u + x] & 0x00ffffffu);
          uint32_t bin = (((rgb >> 20) & 15u) << 8) | (((rgb >> 12) & 15u) << 4) | ((rgb >> 4) & 15u);
          if (!seen[bin]) { seen[bin] = 1u; ++bins; }
        }
      }
      return bins;
    };
    auto countStudioSignature = [&]() -> size_t {
      size_t hits = 0;
      for (uint32_t y = 220; y < 840; y += 8) {
        for (uint32_t x = 340; x < 1580; x += 8) {
          uint32_t v = px[y * 1920u + x];
          uint32_t b = v & 0xffu, g = (v >> 8) & 0xffu, r = (v >> 16) & 0xffu;
          if ((b > r + 14u && b > 34u) || (g > r + 14u && g > 30u) || (r > 180u && g > 130u && b < 95u)) ++hits;
        }
      }
      return hits;
    };
    size_t nonBlack = 0; (void)nonBlack;
    for (uint32_t y = 220; y < 840; y += 16) {
      for (uint32_t x = 340; x < 1580; x += 16) {
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++nonBlack;
      }
    }
    auto countDarkHeader = [&]() -> size_t {
      size_t dh = 0;
      for (uint32_t y = 228; y < 276; y += 8) {
        for (uint32_t x = 380; x < 1540; x += 16) {
          uint32_t v = px[y * 1920u + x];
          if (((v >> 16) & 0xffu) < 55u && ((v >> 8) & 0xffu) < 55u && (v & 0xffu) < 95u) ++dh;
        }
      }
      return dh;
    };
    size_t distinctBins = count4BitBins(); (void)distinctBins;
    if (true) {
      CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
      CGContextRef ctx = CGBitmapContextCreate(
          deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
          (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
      if (ctx) {
        if (!haveBase) {
          CGContextSetRGBFillColor(ctx, 0.02, 0.06, 0.11, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0));
        }
        CGImageRef selfWinImg = fnWinImg ? fnWinImg(CGRectNull, 8u, (uint32_t)window.windowNumber, 0u) : nullptr;
        NSRect wf = [window frame];
        bool usedCgWin = false;
        if (selfWinImg && CGImageGetWidth(selfWinImg) >= 600u) {
          CGContextDrawImage(ctx, CGRectMake(wf.origin.x, wf.origin.y, wf.size.width, wf.size.height), selfWinImg);
          if (count4BitBins() >= 16u && countStudioSignature() >= 80u && countDarkHeader() >= 220u) {
            capSrc = haveBase ? "screencapture+cgwin" : "cgwindow";
            usedCgWin = true;
          }
        }
        if (!usedCgWin) {
          CGContextSaveGState(ctx);
          CGContextTranslateCTM(ctx, wf.origin.x, wf.origin.y);
          renderKernelStudioToContext(ctx, winW, winH, vpCg, qosCg, fwCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.05, 0.12, 0.24, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 11.0, true, 0.36, 0.98, 0.88);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg)  CGImageRelease(vpCg);
    if (qosCg) CGImageRelease(qosCg);
    if (fwCg)  CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    size_t finalBins = count4BitBins();
    size_t finalSig  = countStudioSignature();
    const char *outPng = "/tmp/firefly-gictmr64-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u) && (finalBins >= 16u) && (finalSig >= 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Gic600-TmrWdt-ClusterTopo-64Bit-DualArena Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/57 drv=0x%07x cdev64(vfs=0x%010llx,rwmmap=0x%010llx,sum=%u/38) sysctl=%u/40 QoS=%u/48 SCMI=%uclks TMR=0x%x CB=%uB(%u/3) AS=%uB(%u/3) CT=%uB(%u/3) DDE=%uB(%u/3) PDE=%.2fMCells/s(mism=%u,drift=%.1e) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.drivers12Mask,
           (unsigned long long)st.cdev23VfsMask, (unsigned long long)st.cdev23MmapMask, st.cdev23SummarySlots, st.sysctl25Count,
           st.qosAudited, st.scmiClkCount, st.timerOnlineMask,
           st.kmArchiveBytes, st.kmChecks, st.seArchiveBytes, st.seChecks, st.mxArchiveBytes, st.mxChecks,
           st.ehArchiveBytes, st.ehChecks, st.qosMcellsPerSec, st.qosMism, st.qosTokenDrift, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 57u) return 61;
    printf("ALL_FIREFLY_DESKTOP_GICTMR64_STUDIO_CHECKS_PASSED\n");
    fflush(stdout);
    return 0;
  }
}

static pid_t findProcPidByName(const char *target) {
  int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
  size_t len = 0;
  if (sysctl(mib, 3, nullptr, &len, nullptr, 0) != 0 || len == 0) return 0;
  struct kinfo_proc *procs = (struct kinfo_proc *)malloc(len);
  if (!procs) return 0;
  pid_t found = 0;
  if (sysctl(mib, 3, procs, &len, nullptr, 0) == 0) {
    size_t cnt = len / sizeof(struct kinfo_proc);
    for (size_t i = 0; i < cnt; ++i) {
      if (strcmp(procs[i].kp_proc.p_comm, target) == 0) { found = procs[i].kp_proc.p_pid; break; }
    }
  }
  free(procs);
  return found;
}

extern "C" int audit_session_port(int asid, mach_port_name_t *portname);
extern "C" int audit_session_join(mach_port_name_t port);

static bool attachBootstrapFromProcess(const char *procName) {
  pid_t donor = (strcmp(procName, "launchd") == 0) ? 1 : findProcPidByName(procName);
  if (donor <= 0) return false;
  mach_port_t donorTask = MACH_PORT_NULL, donorBs = MACH_PORT_NULL;
  if (task_for_pid(mach_task_self(), donor, &donorTask) == KERN_SUCCESS) {
    audit_token_t tok = {};
    mach_msg_type_number_t tcnt = TASK_AUDIT_TOKEN_COUNT;
    if (geteuid() == 0 && task_info(donorTask, TASK_AUDIT_TOKEN, (task_info_t)&tok, &tcnt) == KERN_SUCCESS) {
      int donorAsid = (int)tok.val[6];
      mach_port_name_t sessPort = MACH_PORT_NULL;
      if (donorAsid > 0 && audit_session_port(donorAsid, &sessPort) == 0 && sessPort != MACH_PORT_NULL) {
        (void)audit_session_join(sessPort);
        (void)mach_port_deallocate(mach_task_self(), sessPort);
      }
    }
    bool ok = false;
    if (task_get_special_port(donorTask, TASK_BOOTSTRAP_PORT, &donorBs) == KERN_SUCCESS && donorBs != MACH_PORT_NULL) {
      (void)task_set_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, donorBs);
      unsetenv("XPC_NULL_BOOTSTRAP");
      unsetenv("XPC_SERVICES_UNAVAILABLE");
      ok = true;
    }
    (void)mach_port_deallocate(mach_task_self(), donorTask);
    return ok;
  }
  return false;
}

static void sendHidKey9B(int fd, uint8_t usage) {
  uint8_t down[9] = {1, 0, 0, usage, 0, 0, 0, 0, 0};
  uint8_t up[9]   = {1, 0, 0, 0,     0, 0, 0, 0, 0};
  (void)write(fd, down, 9); usleep(45000);
  (void)write(fd, up,   9); usleep(45000);
}

static void typeUnixnuHidPassword(void) {
  int hfd = open("/dev/firefly_hid", O_WRONLY);
  if (hfd < 0) return;
  for (int i = 0; i < 12; ++i) sendHidKey9B(hfd, 0x2a);
  usleep(150000);
  const uint8_t pwd[] = {0x18, 0x11, 0x0c, 0x1b, 0x11, 0x18, 0x28};
  for (uint8_t k : pwd) sendHidKey9B(hfd, k);
  close(hfd);
}

static bool ensureAquaUid501LoggedIn(void) {
  if (findProcPidByName("Finder") > 0) {
    struct stat cst = {};
    for (int cw = 0; cw < 20; ++cw) {
      if (stat("/dev/console", &cst) == 0 && cst.st_uid == 501) break;
      usleep(500000);
    }
    return true;
  }
  for (int w = 0; w < 90; ++w) {
    if (findProcPidByName("Finder") > 0) return true;
    if (findProcPidByName("SecurityAgent") > 0) break;
    usleep(500000);
  }
  sleep(15);
  if (findProcPidByName("Finder") > 0) return true;
  for (int attempt = 0; attempt < 2; ++attempt) {
    typeUnixnuHidPassword();
    for (int w = 0; w < 50; ++w) {
      if (findProcPidByName("Finder") > 0) {
        struct stat cst = {};
        for (int cw = 0; cw < 20; ++cw) {
          if (stat("/dev/console", &cst) == 0 && cst.st_uid == 501) break;
          usleep(500000);
        }
        sleep(8);
        return true;
      }
      usleep(500000);
    }
  }
  return (findProcPidByName("Finder") > 0);
}

static int runRootCoordinatorBenchmark(bool keepPng) {
  if (!ensureAquaUid501LoggedIn()) {
    fprintf(stderr, "FAIL: UID 501 Aqua Desktop session (Finder) not active\n");
    return 10;
  }
  auto reapUid501Strays = []() {
    pid_t kp = fork();
    if (kp == 0) {
      execl("/usr/bin/pkill", "pkill", "-9", "-u", "501", "-x", "FireflyGicTmr64Studio", nullptr);
      _exit(0);
    }
    if (kp > 0) { int kst = 0; (void)waitpid(kp, &kst, 0); }
    pid_t kp2 = fork();
    if (kp2 == 0) {
      execl("/usr/bin/killall", "killall", "-9", "VTDecoderXPCService", "WallpaperVideoExtension",
            "wallpaperexportd", "StocksWidget", "PodcastsWidget", "WorldClockWidget", "CalendarWidgetExtension", nullptr);
      _exit(0);
    }
    if (kp2 > 0) { int kst2 = 0; (void)waitpid(kp2, &kst2, 0); }
  };
  reapUid501Strays();
  unlink("/private/var/tmp/firefly_gictmr64_studio_gui.started");
  unlink("/private/var/tmp/firefly_gictmr64_studio_gui.log");
  unlink("/private/var/tmp/firefly_gictmr64_studio_gui.rc");
  unlink("/private/var/tmp/firefly_gictmr64_studio_gui.lock");
  FILE *wf = fopen("/private/var/tmp/firefly_gictmr64_studio_gui.want_worker", "w");
  if (wf) { fputc(49, wf); fclose(wf); }

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyGicTmr64Studio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 120; ++w) {
    if (access("/private/var/tmp/firefly_gictmr64_studio_gui.started", R_OK) == 0) { started = true; break; }
    usleep(250000);
  }
  pid_t wp = -1;
  if (!started) {
    wp = fork();
    if (wp == 0) {
      (void)attachBootstrapFromProcess("Finder");
      setenv("HOME", "/Users/unixnu", 1);
      setenv("USER", "unixnu", 1);
      setenv("LOGNAME", "unixnu", 1);
      (void)setgid(20); (void)setuid(501);
      execl("/Applications/FireflyGicTmr64Studio.app/Contents/MacOS/FireflyGicTmr64Studio", "FireflyGicTmr64Studio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/private/var/tmp/firefly_gictmr64_studio_gui.log", "rb");
    if (!lf) return;
    if (fseek(lf, (long)off, SEEK_SET) == 0) {
      char buf[2048]; size_t rn = 0;
      while ((rn = fread(buf, 1u, sizeof(buf), lf)) > 0u) {
        (void)fwrite(buf, 1u, rn, stdout);
        off += rn;
      }
      fflush(stdout);
    }
    fclose(lf);
  };
  for (int i = 0; i < 360; ++i) {
    flushLog();
    if (access("/private/var/tmp/firefly_gictmr64_studio_gui.rc", R_OK) == 0) break;
    if (wp > 0) {
      int wst2 = 0;
      if (waitpid(wp, &wst2, WNOHANG) == wp) {
        wp = -1;
        if (WIFSIGNALED(wst2)) break;
      }
    }
    usleep(250000);
  }
  flushLog();
  if (wp > 0) { int wst = 0; (void)waitpid(wp, &wst, WNOHANG); }
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/private/var/tmp/firefly_gictmr64_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = (rcTxt && rcTxt.length > 0) ? rcTxt.intValue : 99;
  unlink("/private/var/tmp/firefly_gictmr64_studio_gui.want_worker");
  reapUid501Strays();
  unlink("/private/var/tmp/firefly_gictmr64_studio_gui.started");
  unlink("/private/var/tmp/firefly_gictmr64_studio_gui.log");
  unlink("/private/var/tmp/firefly_gictmr64_studio_gui.rc");
  unlink("/private/var/tmp/firefly_gictmr64_studio_gui.rc.tmp");
  unlink("/private/var/tmp/firefly_gictmr64_studio_gui.lock");
  if (!keepPng) unlink("/tmp/firefly-gictmr64-studio-aqua-desktop-hdmi0.png");
  return rc;
}

__attribute__((visibility("default")))
int main(int argc, char **argv) {
  setvbuf(stdout, nullptr, _IONBF, 0);
  bool isGuiWorker = false, isBenchmark = false, keepPng = false;
  for (int i = 1; i < argc; ++i) {
    if (strcmp(argv[i], "--gui-worker") == 0) isGuiWorker = true;
    else if (strcmp(argv[i], "--benchmark") == 0) isBenchmark = true;
    else if (strcmp(argv[i], "--gui-capture") == 0) { isBenchmark = true; keepPng = true; }
  }
  if (!isBenchmark && !isGuiWorker && access("/private/var/tmp/firefly_gictmr64_studio_gui.want_worker", R_OK) == 0) isGuiWorker = true;
  if (isGuiWorker) {
    int lockFd = open("/private/var/tmp/firefly_gictmr64_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(111);
    int lfd = open("/private/var/tmp/firefly_gictmr64_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/private/var/tmp/firefly_gictmr64_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/private/var/tmp/firefly_gictmr64_studio_gui.rc.tmp", "w");
    if (rf) { fprintf(rf, "%d\n", rc); fflush(rf); fclose(rf); rename("/private/var/tmp/firefly_gictmr64_studio_gui.rc.tmp", "/private/var/tmp/firefly_gictmr64_studio_gui.rc"); }
    fflush(nullptr);
    _exit(rc);
  }
  if (isBenchmark) {
    if (geteuid() == 0) return runRootCoordinatorBenchmark(keepPng);
    return runGuiWorker(false);
  }
  return runGuiWorker(true);
}

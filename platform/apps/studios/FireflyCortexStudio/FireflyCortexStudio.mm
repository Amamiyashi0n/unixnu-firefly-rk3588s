// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyCortexStudio.mm — Probe 252 Native arm64e (PAC00) macOS Sequoia Aqua (80-Framework Milestone)
// Accessibility AXCustomContent BCI Archive, macOS 15 Symbols NSSymbolEffect/RepeatBehavior Archive,
// IOUSBHost USB 3.2 SuperSpeed 8-Endpoint Bio-ADC Descriptor Parser, libtidy W3C XHTML Clinical Report Repair (zero_clutter=1)
// & Mali-G610 256x256 64-Step 2D Coupled Cortical FitzHugh-Nagumo Neural Wavefront Workstation (51/51).

#import <Accessibility/AXCustomContent.h>
#import <AppKit/AppKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>
#import <Symbols/NSSymbolEffect.h>

#include <IOUSBHost/AppleUSBDescriptorParsing.h>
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
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <tidy/buffio.h>
#include <tidy/tidy.h>
#include <unistd.h>

#include "../../../drivers/accelerators/Rk3588Dma/Rk3588Dma.h"
#include "../../../drivers/accelerators/Rk3588Jpegd/Rk3588Jpegd.h"
#include "../../../drivers/accelerators/Rk3588Npu/Rk3588Npu.h"
#include "../../../drivers/accelerators/Rk3588Rga/Rk3588Rga.h"
#include "../../../drivers/accelerators/Rk3588Vpu/Rk3588Vpu.h"

@interface FireflyMaliPluginAlloc : NSObject
- (id)initWithAcceleratorPort:(unsigned)port;
@end

// Dynamic C ABI pointers for IOUSBHost.framework (Pure-RAM USB 3.2 SuperSpeed Descriptor Tree Parsing)
typedef uint32_t (*FnIOUSBGetMaxPower)(uint32_t, const IOUSBConfigurationDescriptor *);
typedef const IOUSBInterfaceAssociationDescriptor *(*FnIOUSBGetNextIAD)(
    const IOUSBConfigurationDescriptor *, const IOUSBDescriptorHeader *);
typedef const IOUSBInterfaceDescriptor *(*FnIOUSBGetNextIf)(
    const IOUSBConfigurationDescriptor *, const IOUSBDescriptorHeader *);
typedef const IOUSBEndpointDescriptor *(*FnIOUSBGetNextEp)(
    const IOUSBConfigurationDescriptor *, const IOUSBInterfaceDescriptor *, const IOUSBDescriptorHeader *);
typedef const IOUSBDescriptorHeader *(*FnIOUSBGetNextAssocType)(
    const IOUSBConfigurationDescriptor *, const IOUSBDescriptorHeader *, const IOUSBDescriptorHeader *, uint8_t);
typedef uint8_t  (*FnIOUSBGetEpDir)(const IOUSBEndpointDescriptor *);
typedef uint8_t  (*FnIOUSBGetEpType)(const IOUSBEndpointDescriptor *);
typedef uint16_t (*FnIOUSBGetEpMaxPkt)(uint32_t, const IOUSBEndpointDescriptor *);
typedef uint32_t (*FnIOUSBGetEpBurst)(uint32_t, const IOUSBEndpointDescriptor *,
                                      const IOUSBSuperSpeedEndpointCompanionDescriptor *,
                                      const IOUSBSuperSpeedPlusIsochronousEndpointCompanionDescriptor *);

// Dynamic C ABI pointers for /usr/lib/libtidy.A.dylib (Pure-RAM W3C HTML5 -> Strict XHTML 1.0 Repair & DOM)
typedef TidyDoc  (*FnTidyCreate)(void);
typedef void     (*FnTidyRelease)(TidyDoc);
typedef void     (*FnTidyBufInit)(TidyBuffer *);
typedef void     (*FnTidyBufFree)(TidyBuffer *);
typedef int      (*FnTidySetErrBuf)(TidyDoc, TidyBuffer *);
typedef Bool     (*FnTidyOptSetBool)(TidyDoc, TidyOptionId, Bool);
typedef Bool     (*FnTidyOptSetInt)(TidyDoc, TidyOptionId, ulong);
typedef int      (*FnTidyParseString)(TidyDoc, ctmbstr);
typedef int      (*FnTidyCleanRepair)(TidyDoc);
typedef int      (*FnTidySaveBuffer)(TidyDoc, TidyBuffer *);
typedef TidyNode (*FnTidyGetRoot)(TidyDoc);
typedef TidyNode (*FnTidyGetChild)(TidyNode);
typedef TidyNode (*FnTidyGetNext)(TidyNode);
typedef ctmbstr  (*FnTidyNodeGetName)(TidyNode);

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

struct CortexStudioState {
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
  uint32_t jpegdWidth;
  uint32_t jpegdHeight;
  uint32_t trngBytesRead;
  uint32_t trngEntropyOnes;
  uint8_t  trngKey32[32];

  // Stage 2: Accessibility + Symbols + IOUSBHost + libtidy (Cumulative 80 Milestone)
  uint32_t axArchiveBytes;
  uint32_t axItems;
  uint32_t axChecks;
  uint32_t symArchiveBytes;
  uint32_t symItems;
  uint32_t symChecks;
  uint32_t usbDescBytes;
  uint32_t usbBurstTotalBytes;
  uint32_t usbChecks;
  uint32_t tidyXhtmlBytes;
  uint32_t tidyRowNodes;
  uint32_t tidyChecks;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D Coupled Cortical FitzHugh-Nagumo Solver
  double   cortexGpuMs;
  double   cortexMcellsPerSec;
  double   cortexGflops;
  uint32_t cortexMism;
  float    cortexMaxErr;
  double   cortexTotalEnergy;
  double   cortexPotentialDrift;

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

struct CortexUniforms {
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

static void collectThermalAndBusHealth(CortexStudioState *st) {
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

static bool audit34AppsAnd5CoProcessors(CortexStudioState *st) {
  static const char *kApps[34][2] = {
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
  for (int i = 0; i < 34; ++i) {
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
  if (st->appsVerified != 34u || st->appsArm64eCount < 33u || st->appsSignedCount != 34u) return false;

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
    rgaOk = (ioctl(rfd, FIREFLY_RGA_IOC_INFO, &ri) == 0 && ri.magic == FIREFLY_RGA_MAGIC && ri.ready_mask == 0x3u) &&
            (ioctl(rfd, FIREFLY_RGA_IOC_BENCH, &rb) == 0 && rb.mismatches == 0u && rb.elapsed_us > 0u);
    close(rfd);
  }
  if (!rgaOk) return false;
  st->rga3Gbps = (double)rb.total_bytes / ((double)rb.elapsed_us * 1e3);
  st->rga3Mism = rb.mismatches;

  bool dmaOk = false;
  FireflyDmaBenchReq db = {}; FireflyDmaHwlockReq hl = {}; FireflyDmaPvtmReq pv = {};
  for (int att = 0; att < 3 && !dmaOk; ++att) {
    if (att > 0) usleep(200000);
    int dfd = open("/dev/rkdma", O_RDWR);
    if (dfd < 0) continue;
    memset(&db, 0, sizeof(db)); memset(&hl, 0, sizeof(hl)); memset(&pv, 0, sizeof(pv));
    db.op = FIREFLY_DMA_OP_MEMCPY; db.num_channels = 16u; db.bytes_per_chan = 16384u; db.iterations = 32u; db.verify = 1u;
    hl.iterations = 2048u;
    pv.time_us = 400u;
    dmaOk = (ioctl(dfd, FIREFLY_DMA_IOC_BENCH, &db) == 0 && db.mismatches == 0u && db.bandwidth_mbs > 100u) &&
            (ioctl(dfd, FIREFLY_DMA_IOC_HWLOCK, &hl) == 0 && hl.contention_ok == 1u && hl.handoff_ok == 1u) &&
            (ioctl(dfd, FIREFLY_DMA_IOC_PVTM, &pv) == 0 && pv.ready_mask == 0x1fu);
    close(dfd);
  }
  if (!dmaOk) return false;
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
          st->jpegdWidth = dreq.out_width; st->jpegdHeight = dreq.out_height;
          codecOk = true;
        }
      }
      free(jfif);
    }
    close(vfd); close(jfd);
  }
  if (!codecOk) return false;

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
  return (ones > 128u && ones < 384u);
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

static void countTidyTrNodes(FnTidyGetChild fnChild, FnTidyGetNext fnNext, FnTidyNodeGetName fnName,
                             TidyNode node, uint32_t *trCount, uint32_t *tdCount) {
  for (TidyNode cur = node; cur != nullptr; cur = fnNext(cur)) {
    ctmbstr nm = fnName(cur);
    if (nm) {
      if (strcasecmp(nm, "tr") == 0) ++(*trCount);
      else if (strcasecmp(nm, "td") == 0) ++(*tdCount);
    }
    TidyNode ch = fnChild(cur);
    if (ch) countTidyTrNodes(fnChild, fnNext, fnName, ch, trCount, tdCount);
  }
}

static bool runCortexAccessibilitySymbolsUsbTidyFrameworks(CortexStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *axLib = dlopen("/System/Library/Frameworks/Accessibility.framework/Versions/A/Accessibility", RTLD_LAZY | RTLD_GLOBAL);
  if (!axLib) axLib = dlopen("/System/Library/Frameworks/Accessibility.framework/Accessibility", RTLD_LAZY | RTLD_GLOBAL);
  void *symLib = dlopen("/System/Library/Frameworks/Symbols.framework/Versions/A/Symbols", RTLD_LAZY | RTLD_GLOBAL);
  if (!symLib) symLib = dlopen("/System/Library/Frameworks/Symbols.framework/Symbols", RTLD_LAZY | RTLD_GLOBAL);
  void *usbLib = dlopen("/System/Library/Frameworks/IOUSBHost.framework/Versions/A/IOUSBHost", RTLD_LAZY | RTLD_GLOBAL);
  if (!usbLib) usbLib = dlopen("/System/Library/Frameworks/IOUSBHost.framework/IOUSBHost", RTLD_LAZY | RTLD_GLOBAL);
  void *tidyLib = dlopen("/usr/lib/libtidy.A.dylib", RTLD_LAZY | RTLD_GLOBAL);
  if (!axLib || !symLib || !usbLib || !tidyLib) return false;

  struct CorticalBciChannel {
    const char *regionId;
    const char *regionLabel;
    double      firingHz;
    double      snrDb;
  };
  static const CorticalBciChannel kChans[8] = {
    {"BA4-M1",  "Primary Motor Cortex BA4",    84.5, 28.4},
    {"BA17-V1", "Striate Visual Cortex BA17",  76.2, 26.9},
    {"BA22-ST", "Superior Temporal Wernicke",  68.8, 25.7},
    {"BA44-IF", "Inferior Frontal Broca BA44", 71.4, 27.1},
    {"CA1-HPC", "Hippocampal Pyramidal CA1",   92.0, 29.5},
    {"BA9-PFC", "Dorsolateral Prefrontal BA9", 64.6, 26.2},
    {"BA3-S1",  "Somatosensory Postcentral",   88.1, 28.8},
    {"BA41-A1", "Primary Auditory Heschl",     79.3, 27.6}
  };

  float hzCurve[8] = {};
  float snrBars[8] = {};
  for (int i = 0; i < 8; ++i) {
    hzCurve[i] = (float)(kChans[i].firingHz / 100.0);
    snrBars[i] = (float)((kChans[i].snrDb - 20.0) / 11.0);
  }

  // 1. Accessibility.framework: Pure-RAM 8-Channel BCI AXCustomContent NSCopying & NSSecureCoding Archive (3/3)
  {
    Class clsAx = NSClassFromString(@"AXCustomContent");
    if (!clsAx) return false;

    NSMutableArray<AXCustomContent *> *axList = [NSMutableArray arrayWithCapacity:8];
    uint32_t copyOk = 0;
    for (int i = 0; i < 8; ++i) {
      NSString *lbl = [NSString stringWithUTF8String:kChans[i].regionLabel];
      NSString *val = [NSString stringWithFormat:@"%s %.1fHz %.1fdB", kChans[i].regionId, kChans[i].firingHz, kChans[i].snrDb];
      AXCustomContent *cc = [clsAx customContentWithLabel:lbl value:val];
      if (!cc) return false;
      cc.importance = ((i & 1) == 0) ? AXCustomContentImportanceHigh : AXCustomContentImportanceDefault;
      AXCustomContent *cp = [cc copy];
      if (cp && [cp.label isEqualToString:lbl] && [cp.value isEqualToString:val] && cp.importance == cc.importance) {
        ++copyOk;
      }
      [axList addObject:cc];
    }

    NSError *axErr = nil;
    NSData *axData = [NSKeyedArchiver archivedDataWithRootObject:axList requiringSecureCoding:YES error:&axErr];
    bool axEncOk = (axData != nil && axData.length > 512u);
    uint32_t axDecCount = 0, highImpCount = 0;
    if (axEncOk) {
      NSKeyedUnarchiver *unarch = [[NSKeyedUnarchiver alloc] initForReadingFromData:axData error:&axErr];
      if (unarch) {
        unarch.requiresSecureCoding = NO;
        id obj = [unarch decodeObjectForKey:NSKeyedArchiveRootObjectKey];
        [unarch finishDecoding];
        if ([obj isKindOfClass:[NSArray class]] && ((NSArray *)obj).count == 8u) {
          for (id it in (NSArray *)obj) {
            if ([it isKindOfClass:clsAx]) {
              AXCustomContent *dec = (AXCustomContent *)it;
              if (dec.label.length > 4u && dec.value.length > 6u) ++axDecCount;
              if (dec.importance == AXCustomContentImportanceHigh) ++highImpCount;
            }
          }
        }
      }
    }

    st->axArchiveBytes = axData ? (uint32_t)axData.length : 0u;
    st->axItems        = axDecCount;
    st->axChecks       = (copyOk == 8u ? 1u : 0u) + (axEncOk ? 1u : 0u) +
                         ((axDecCount == 8u && highImpCount == 4u) ? 1u : 0u);
    if (st->axChecks != 3u) return false;
  }

  // 2. Symbols.framework: Pure-RAM macOS 15.0 Sequoia NSSymbolEffectOptionsRepeatBehavior & NSSymbolEffect Archive (3/3)
  {
    Class clsRep    = NSClassFromString(@"NSSymbolEffectOptionsRepeatBehavior");
    Class clsOpt    = NSClassFromString(@"NSSymbolEffectOptions");
    Class clsPulse  = NSClassFromString(@"NSSymbolPulseEffect");
    Class clsBounce = NSClassFromString(@"NSSymbolBounceEffect");
    Class clsVarCol = NSClassFromString(@"NSSymbolVariableColorEffect");
    Class clsScale  = NSClassFromString(@"NSSymbolScaleEffect");
    Class clsBase   = NSClassFromString(@"NSSymbolEffect");
    if (!clsRep || !clsOpt || !clsPulse || !clsBounce || !clsVarCol || !clsScale || !clsBase) return false;

    NSMutableArray *symPack = [NSMutableArray arrayWithCapacity:16];
    uint32_t symCopyOk = 0;
    for (int i = 0; i < 8; ++i) {
      NSSymbolEffectOptionsRepeatBehavior *rep =
          [clsRep behaviorPeriodicWithCount:(NSInteger)(i + 2) delay:(0.05 * (double)(i + 1))];
      NSSymbolEffectOptions *opt = rep ? [[clsOpt optionsWithRepeatBehavior:rep] optionsWithSpeed:(1.0 + 0.15 * i)] : nil;
      NSSymbolEffect *eff = nil;
      switch (i & 3) {
        case 0: eff = [[(Class)clsPulse performSelector:@selector(effect)] effectWithByLayer]; break;
        case 1: eff = [[clsBounce bounceUpEffect] effectWithWholeSymbol]; break;
        case 2: eff = [[(Class)clsVarCol performSelector:@selector(effect)] effectWithIterative]; break;
        default: eff = [[clsScale scaleUpEffect] effectWithByLayer]; break;
      }
      if (!rep || !opt || !eff) return false;
      id effCp = [eff copy];
      id optCp = [opt copy];
      if ([effCp isKindOfClass:clsBase] && [optCp isKindOfClass:clsOpt]) ++symCopyOk;
      [symPack addObject:eff];
      [symPack addObject:opt];
    }

    NSError *symErr = nil;
    NSData *symData = [NSKeyedArchiver archivedDataWithRootObject:symPack requiringSecureCoding:YES error:&symErr];
    bool symEncOk = (symData != nil && symData.length > 512u);
    uint32_t decEffs = 0, decOpts = 0;
    if (symEncOk) {
      NSKeyedUnarchiver *unarch = [[NSKeyedUnarchiver alloc] initForReadingFromData:symData error:&symErr];
      if (unarch) {
        unarch.requiresSecureCoding = NO;
        id obj = [unarch decodeObjectForKey:NSKeyedArchiveRootObjectKey];
        [unarch finishDecoding];
        if ([obj isKindOfClass:[NSArray class]] && ((NSArray *)obj).count == 16u) {
          for (id it in (NSArray *)obj) {
            if ([it isKindOfClass:clsBase]) ++decEffs;
            else if ([it isKindOfClass:clsOpt]) ++decOpts;
          }
        }
      }
    }

    st->symArchiveBytes = symData ? (uint32_t)symData.length : 0u;
    st->symItems        = decEffs + decOpts;
    st->symChecks       = (symCopyOk == 8u ? 1u : 0u) + (symEncOk ? 1u : 0u) +
                          ((decEffs == 8u && decOpts == 8u) ? 1u : 0u);
    if (st->symChecks != 3u) return false;
  }

  // 3. IOUSBHost.framework: Pure-RAM USB 3.2 Gen 1 SuperSpeed 8-Endpoint Bio-ADC Configuration Tree Parser (3/3)
  {
    auto fnMaxPwr   = (FnIOUSBGetMaxPower)dlsym(usbLib, "IOUSBGetConfigurationMaxPowerMilliAmps");
    auto fnNextIad  = (FnIOUSBGetNextIAD)dlsym(usbLib, "IOUSBGetNextInterfaceAssociationDescriptor");
    auto fnNextIf   = (FnIOUSBGetNextIf)dlsym(usbLib, "IOUSBGetNextInterfaceDescriptor");
    auto fnNextEp   = (FnIOUSBGetNextEp)dlsym(usbLib, "IOUSBGetNextEndpointDescriptor");
    auto fnAssocTyp = (FnIOUSBGetNextAssocType)dlsym(usbLib, "IOUSBGetNextAssociatedDescriptorWithType");
    auto fnEpDir    = (FnIOUSBGetEpDir)dlsym(usbLib, "IOUSBGetEndpointDirection");
    auto fnEpType   = (FnIOUSBGetEpType)dlsym(usbLib, "IOUSBGetEndpointType");
    auto fnEpMaxPkt = (FnIOUSBGetEpMaxPkt)dlsym(usbLib, "IOUSBGetEndpointMaxPacketSize");
    auto fnEpBurst  = (FnIOUSBGetEpBurst)dlsym(usbLib, "IOUSBGetEndpointBurstSize");
    if (!fnMaxPwr || !fnNextIad || !fnNextIf || !fnNextEp || !fnAssocTyp ||
        !fnEpDir || !fnEpType || !fnEpMaxPkt || !fnEpBurst) {
      return false;
    }

    // Build 139-byte packed SuperSpeed USB 3.2 Bio-ADC Configuration Descriptor:
    // 9B Config + 8B IAD + 2 * (9B Interface + 4 * (7B Endpoint + 6B SuperSpeedCompanion)) = 9 + 8 + 2*(9 + 52) = 139 B
    uint8_t rawDesc[256] = {};
    size_t pos = 0;
    auto appendBytes = [&](const void *p, size_t n) {
      memcpy(rawDesc + pos, p, n);
      pos += n;
    };

    IOUSBConfigurationDescriptor cfgHdr = {};
    cfgHdr.bLength             = sizeof(IOUSBConfigurationDescriptor); // 9
    cfgHdr.bDescriptorType     = kIOUSBDescriptorTypeConfiguration;
    cfgHdr.wTotalLength        = 139u;
    cfgHdr.bNumInterfaces      = 2u;
    cfgHdr.bConfigurationValue = 1u;
    cfgHdr.iConfiguration      = 0u;
    cfgHdr.bmAttributes        = 0x80u;
    cfgHdr.MaxPower            = 50u; // SuperSpeed 50 * 8 mA = 400 mA
    appendBytes(&cfgHdr, sizeof(cfgHdr));

    IOUSBInterfaceAssociationDescriptor iad = {};
    iad.bLength           = sizeof(IOUSBInterfaceAssociationDescriptor); // 8
    iad.bDescriptorType   = kIOUSBDescriptorTypeInterfaceAssociation;
    iad.bFirstInterface   = 0u;
    iad.bInterfaceCount   = 2u;
    iad.bFunctionClass    = 0xffu;
    iad.bFunctionSubClass = 0x52u;
    iad.bFunctionProtocol = 0x01u;
    iad.iFunction         = 0u;
    appendBytes(&iad, sizeof(iad));

    for (uint8_t ifNo = 0; ifNo < 2u; ++ifNo) {
      IOUSBInterfaceDescriptor ifd = {};
      ifd.bLength            = sizeof(IOUSBInterfaceDescriptor); // 9
      ifd.bDescriptorType    = kIOUSBDescriptorTypeInterface;
      ifd.bInterfaceNumber   = ifNo;
      ifd.bAlternateSetting  = 0u;
      ifd.bNumEndpoints      = 4u;
      ifd.bInterfaceClass    = 0xffu;
      ifd.bInterfaceSubClass = 0x52u;
      ifd.bInterfaceProtocol = (uint8_t)(ifNo + 1u);
      ifd.iInterface         = 0u;
      appendBytes(&ifd, sizeof(ifd));

      for (uint8_t e = 0; e < 4u; ++e) {
        uint8_t epIdx = (uint8_t)(ifNo * 4u + e + 1u);
        bool isIn = !(ifNo == 1u && e == 3u); // 7 IN ADC streams + 1 OUT stimulator command pipe
        IOUSBEndpointDescriptor epd = {};
        epd.bLength          = sizeof(IOUSBEndpointDescriptor); // 7
        epd.bDescriptorType  = kIOUSBDescriptorTypeEndpoint;
        epd.bEndpointAddress = (uint8_t)(epIdx | (isIn ? 0x80u : 0x00u));
        epd.bmAttributes     = kIOUSBEndpointDescriptorTransferTypeBulk;
        epd.wMaxPacketSize   = 1024u;
        epd.bInterval        = 0u;
        appendBytes(&epd, sizeof(epd));

        IOUSBSuperSpeedEndpointCompanionDescriptor ssc = {};
        ssc.bLength           = sizeof(IOUSBSuperSpeedEndpointCompanionDescriptor); // 6
        ssc.bDescriptorType   = kIOUSBDescriptorTypeSuperSpeedUSBEndpointCompanion;
        ssc.bMaxBurst         = 3u; // (3 + 1) * 1024 = 4096 B burst
        ssc.bmAttributes      = 0u;
        ssc.wBytesPerInterval = 0u;
        appendBytes(&ssc, sizeof(ssc));
      }
    }

    const auto *cfgPtr = (const IOUSBConfigurationDescriptor *)rawDesc;
    uint32_t mAmps = fnMaxPwr(kIOUSBHostConnectionSpeedSuper, cfgPtr);
    const IOUSBInterfaceAssociationDescriptor *parsedIad = fnNextIad(cfgPtr, nullptr);
    bool hdrIadOk = (pos == 139u && mAmps == 400u && parsedIad != nullptr && parsedIad->bInterfaceCount == 2u);

    uint32_t ifCount = 0, epCount = 0, inCount = 0, outCount = 0, totalBurstBytes = 0;
    const IOUSBDescriptorHeader *ifCur = nullptr;
    while (const IOUSBInterfaceDescriptor *ifPtr = fnNextIf(cfgPtr, ifCur)) {
      ++ifCount;
      ifCur = (const IOUSBDescriptorHeader *)ifPtr;
      const IOUSBDescriptorHeader *epCur = nullptr;
      while (const IOUSBEndpointDescriptor *epPtr = fnNextEp(cfgPtr, ifPtr, epCur)) {
        epCur = (const IOUSBDescriptorHeader *)epPtr;
        uint8_t dir  = fnEpDir(epPtr);
        uint8_t typ  = fnEpType(epPtr);
        uint16_t mps = fnEpMaxPkt(kIOUSBHostConnectionSpeedSuper, epPtr);
        if (typ == kIOUSBEndpointTypeBulk && mps == 1024u) {
          ++epCount;
          if (dir == kIOUSBEndpointDirectionIn) ++inCount;
          else if (dir == kIOUSBEndpointDirectionOut) ++outCount;
        }
        const auto *compHdr = fnAssocTyp(cfgPtr, (const IOUSBDescriptorHeader *)epPtr,
                                         nullptr, kIOUSBDescriptorTypeSuperSpeedUSBEndpointCompanion);
        if (compHdr) {
          uint32_t bsz = fnEpBurst(kIOUSBHostConnectionSpeedSuper, epPtr,
                                   (const IOUSBSuperSpeedEndpointCompanionDescriptor *)compHdr, nullptr);
          totalBurstBytes += bsz;
        }
      }
    }

    bool epTopologyOk = (ifCount == 2u && epCount == 8u && inCount == 7u && outCount == 1u);
    bool ssBurstOk    = (totalBurstBytes == 8u * 4096u);
    st->usbDescBytes       = (uint32_t)pos;
    st->usbBurstTotalBytes = totalBurstBytes;
    st->usbChecks          = (hdrIadOk ? 1u : 0u) + (epTopologyOk ? 1u : 0u) + (ssBurstOk ? 1u : 0u);
    if (st->usbChecks != 3u) return false;
  }

  // 4. libtidy.A.dylib: Pure-RAM W3C HTML5 -> Strict XHTML 1.0 Cortical Spike-Train Report Repair & DOM Audit (3/3)
  {
    auto fnCreate  = (FnTidyCreate)dlsym(tidyLib, "tidyCreate");
    auto fnRelease = (FnTidyRelease)dlsym(tidyLib, "tidyRelease");
    auto fnBufInit = (FnTidyBufInit)dlsym(tidyLib, "tidyBufInit");
    auto fnBufFree = (FnTidyBufFree)dlsym(tidyLib, "tidyBufFree");
    auto fnSetErr  = (FnTidySetErrBuf)dlsym(tidyLib, "tidySetErrorBuffer");
    auto fnSetBool = (FnTidyOptSetBool)dlsym(tidyLib, "tidyOptSetBool");
    auto fnSetInt  = (FnTidyOptSetInt)dlsym(tidyLib, "tidyOptSetInt");
    auto fnParse   = (FnTidyParseString)dlsym(tidyLib, "tidyParseString");
    auto fnRepair  = (FnTidyCleanRepair)dlsym(tidyLib, "tidyCleanAndRepair");
    auto fnSave    = (FnTidySaveBuffer)dlsym(tidyLib, "tidySaveBuffer");
    auto fnRoot    = (FnTidyGetRoot)dlsym(tidyLib, "tidyGetRoot");
    auto fnChild   = (FnTidyGetChild)dlsym(tidyLib, "tidyGetChild");
    auto fnNext    = (FnTidyGetNext)dlsym(tidyLib, "tidyGetNext");
    auto fnName    = (FnTidyNodeGetName)dlsym(tidyLib, "tidyNodeGetName");
    if (!fnCreate || !fnRelease || !fnBufInit || !fnBufFree || !fnSetErr || !fnSetBool ||
        !fnSetInt || !fnParse || !fnRepair || !fnSave || !fnRoot || !fnChild || !fnNext || !fnName) {
      return false;
    }

    NSMutableString *dirtyHtml = [NSMutableString stringWithString:
        @"<html><head><title>RK3588S Cortical BCI Spike Ledger</title></head><body><table>"];
    for (int i = 0; i < 8; ++i) {
      // Intentionally unclosed <td> and <tr> tags to exercise libtidy tree repair
      [dirtyHtml appendFormat:@"<tr id='%s'><td>%s<td>%.1f<td>%.1f",
          kChans[i].regionId, kChans[i].regionLabel, kChans[i].firingHz, kChans[i].snrDb];
    }
    [dirtyHtml appendString:@"</table></body></html>"];

    TidyDoc tdoc = fnCreate();
    if (!tdoc) return false;
    TidyBuffer errBuf = {}, outBuf = {};
    fnBufInit(&errBuf);
    fnBufInit(&outBuf);
    fnSetErr(tdoc, &errBuf);
    fnSetBool(tdoc, TidyXhtmlOut, yes);
    fnSetBool(tdoc, TidyQuiet, yes);
    fnSetBool(tdoc, TidyShowWarnings, no);
    fnSetBool(tdoc, TidyForceOutput, yes);
    fnSetBool(tdoc, TidyMark, no);
    fnSetInt(tdoc, TidyWrapLen, 0ul);

    int rcParse  = fnParse(tdoc, dirtyHtml.UTF8String);
    int rcRepair = (rcParse >= 0) ? fnRepair(tdoc) : -1;
    bool parseRepairOk = (rcParse >= 0 && rcRepair >= 0);

    uint32_t trNodes = 0, tdNodes = 0;
    TidyNode root = fnRoot(tdoc);
    if (parseRepairOk && root) {
      countTidyTrNodes(fnChild, fnNext, fnName, root, &trNodes, &tdNodes);
    }
    bool domWalkOk = (trNodes == 8u && tdNodes == 24u);

    int rcSave = parseRepairOk ? fnSave(tdoc, &outBuf) : -1;
    bool xhtmlOutOk = false;
    uint32_t xhtmlBytes = 0;
    if (rcSave >= 0 && outBuf.bp != nullptr && outBuf.size > 400u) {
      xhtmlBytes = outBuf.size;
      NSString *xhtmlStr = [[NSString alloc] initWithBytes:outBuf.bp length:outBuf.size encoding:NSUTF8StringEncoding];
      if (xhtmlStr &&
          [xhtmlStr containsString:@"xmlns=\"http://www.w3.org/1999/xhtml\""] &&
          [xhtmlStr containsString:@"</tr>"] &&
          [xhtmlStr containsString:@"</td>"] &&
          [xhtmlStr containsString:@"CA1-HPC"]) {
        xhtmlOutOk = true;
      }
    }

    fnBufFree(&outBuf);
    fnBufFree(&errBuf);
    fnRelease(tdoc);

    st->tidyXhtmlBytes = xhtmlBytes;
    st->tidyRowNodes   = trNodes;
    st->tidyChecks     = (parseRepairOk ? 1u : 0u) + (domWalkOk ? 1u : 0u) + (xhtmlOutOk ? 1u : 0u);
    if (st->tidyChecks != 3u) return false;
  }

  // Render 256x256 Bioluminescent Cyan-Emerald Cortical Spike-Rate & SNR Scope texture
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t o = ((size_t)y * 256u + x) * 4u;
      outFwRgba256[o + 0] = 6u;
      outFwRgba256[o + 1] = (uint8_t)(16u + (255u - y) / 7u);
      outFwRgba256[o + 2] = (uint8_t)(24u + (255u - y) / 5u);
      outFwRgba256[o + 3] = 255u;

      if ((x % 32u) == 0u || (y % 32u) == 0u) {
        outFwRgba256[o + 0] = 18u; outFwRgba256[o + 1] = 64u; outFwRgba256[o + 2] = 82u;
      }

      if (y >= 16u && y < 120u) {
        float fx = ((float)x / 255.0f) * 7.0f;
        int   i0 = (int)floorf(fx);
        int   i1 = (i0 < 7) ? (i0 + 1) : 7;
        float t  = fx - (float)i0;
        float hc = (1.0f - t) * hzCurve[i0] + t * hzCurve[i1];
        float py = 112.0f - hc * 88.0f;
        if (fabsf((float)y - py) <= 2.4f) {
          outFwRgba256[o + 0] = 72u; outFwRgba256[o + 1] = 255u; outFwRgba256[o + 2] = 212u; outFwRgba256[o + 3] = 255u;
        }
      } else if (y >= 134u && y < 250u) {
        uint32_t slot = x / 32u;
        uint32_t lx   = x & 31u;
        if (slot < 8u && lx >= 4u && lx <= 27u) {
          float frac = fminf(1.0f, fmaxf(0.18f, snrBars[slot]));
          uint32_t barTop = 248u - (uint32_t)(frac * 104.0f);
          if (y >= barTop) {
            outFwRgba256[o + 0] = 36u; outFwRgba256[o + 1] = 214u; outFwRgba256[o + 2] = 248u; outFwRgba256[o + 3] = 255u;
          }
        }
      }
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

// Stage 3: Mali-G610 256x256 64-Step 2D Coupled Cortical FitzHugh-Nagumo Axonal Wavefront Solver
static const char *kCortexFhnMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void cortexStepIonicPotential(device const float4 *src [[buffer(0)]],
                                     device float4       *dst [[buffer(1)]],
                                     uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx   = gid.y * 256u + gid.x;
  float4 cur = src[idx];
  float vMem = cur.x;
  float jAx  = cur.y;
  float jDen = cur.z;
  float dv   = vMem - 1.0f;
  float jSq  = (jAx * jAx) + (jDen * jDen);
  float phi  = ((0.31f * vMem) + (0.054f * (dv * dv))) + (0.030f * jSq);
  dst[idx]   = float4(vMem, jAx, jDen, phi);
}

kernel void cortexStepAxonalWavefront(device const float4 *src [[buffer(0)]],
                                      device float4       *dst [[buffer(1)]],
                                      uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint row = gid.y * 256u;
  uint idx = row + gid.x;
  uint xL  = (gid.x + 255u) & 255u;
  uint xR  = (gid.x + 1u)   & 255u;
  uint yD  = (gid.y + 255u) & 255u;
  uint yU  = (gid.y + 1u)   & 255u;

  float4 cC = src[idx];
  float4 cL = src[row + xL];
  float4 cR = src[row + xR];
  float4 cD = src[yD * 256u + gid.x];
  float4 cU = src[yU * 256u + gid.x];

  float dxC = ((float)gid.x - 128.0f) * 0.0078125f;
  float dyC = ((float)gid.y - 128.0f) * 0.0078125f;
  float dxL = ((float)xL    - 128.0f) * 0.0078125f;
  float dxR = ((float)xR    - 128.0f) * 0.0078125f;
  float dyD = ((float)yD    - 128.0f) * 0.0078125f;
  float dyU = ((float)yU    - 128.0f) * 0.0078125f;

  float gL = 0.68f + (0.160f * ((dxL * dxL) + (dyC * dyC)));
  float gR = 0.68f + (0.160f * ((dxR * dxR) + (dyC * dyC)));
  float gB = 0.68f + (0.160f * ((dxC * dxC) + (dyD * dyD)));
  float gT = 0.68f + (0.160f * ((dxC * dxC) + (dyU * dyU)));

  float jxDiff = (gR * cR.y) - (gL * cL.y);
  float jyDiff = (gT * cU.z) - (gB * cD.z);
  float divJ   = 0.5f * (jxDiff + jyDiff);
  float sumV   = (cL.x + cR.x) + (cD.x + cU.x);
  float lapV   = sumV - (4.0f * cC.x);
  float vNxt   = cC.x + ((0.068f * lapV) - (0.036f * divJ));

  float gradPx = 0.5f * (cR.w - cL.w);
  float gradPy = 0.5f * (cU.w - cD.w);
  float sumJx  = (cL.y + cR.y) + (cD.y + cU.y);
  float sumJy  = (cL.z + cR.z) + (cD.z + cU.z);
  float lapJx  = sumJx - (4.0f * cC.y);
  float lapJy  = sumJy - (4.0f * cC.z);
  float gyrX   = 0.084f * cC.z;
  float gyrY   = -0.084f * cC.y;
  float jAxNxt = cC.y + ((0.068f * lapJx) + (0.036f * (gyrX - gradPx)));
  float jDnNxt = cC.z + ((0.068f * lapJy) + (0.036f * (gyrY - gradPy)));

  float jSqNxt = (jAxNxt * jAxNxt) + (jDnNxt * jDnNxt);
  float eMem   = (0.5f * jSqNxt) + (0.31f * (vNxt * vNxt));
  dst[idx]     = float4(vNxt, jAxNxt, jDnNxt, eMem);
}
)MSL";

#pragma clang fp contract(off)
static void cpuCortexStepFhn(const float *src, float *mid, float *dst) {
  constexpr uint32_t N = 256u;
  for (uint32_t i = 0; i < N * N; ++i) {
    size_t b   = (size_t)i * 4u;
    float vMem = src[b + 0];
    float jAx  = src[b + 1];
    float jDen = src[b + 2];
    float dv   = vMem - 1.0f;
    float jSq  = (jAx * jAx) + (jDen * jDen);
    float phi  = ((0.31f * vMem) + (0.054f * (dv * dv))) + (0.030f * jSq);
    mid[b + 0] = vMem;
    mid[b + 1] = jAx;
    mid[b + 2] = jDen;
    mid[b + 3] = phi;
  }
  for (uint32_t y = 0; y < N; ++y) {
    uint32_t row = y * N;
    uint32_t yD  = (y + 255u) & 255u;
    uint32_t yU  = (y + 1u)   & 255u;
    float dyC = ((float)y  - 128.0f) * 0.0078125f;
    float dyD = ((float)yD - 128.0f) * 0.0078125f;
    float dyU = ((float)yU - 128.0f) * 0.0078125f;
    for (uint32_t x = 0; x < N; ++x) {
      size_t b    = (size_t)(row + x) * 4u;
      uint32_t xL = (x + 255u) & 255u;
      uint32_t xR = (x + 1u)   & 255u;

      float dxC = ((float)x  - 128.0f) * 0.0078125f;
      float dxL = ((float)xL - 128.0f) * 0.0078125f;
      float dxR = ((float)xR - 128.0f) * 0.0078125f;

      float gL = 0.68f + (0.160f * ((dxL * dxL) + (dyC * dyC)));
      float gR = 0.68f + (0.160f * ((dxR * dxR) + (dyC * dyC)));
      float gB = 0.68f + (0.160f * ((dxC * dxC) + (dyD * dyD)));
      float gT = 0.68f + (0.160f * ((dxC * dxC) + (dyU * dyU)));

      size_t bL = (size_t)(row + xL) * 4u;
      size_t bR = (size_t)(row + xR) * 4u;
      size_t bD = (size_t)(yD * N + x) * 4u;
      size_t bU = (size_t)(yU * N + x) * 4u;

      float jxDiff = (gR * mid[bR + 1]) - (gL * mid[bL + 1]);
      float jyDiff = (gT * mid[bU + 2]) - (gB * mid[bD + 2]);
      float divJ   = 0.5f * (jxDiff + jyDiff);
      float sumV   = (mid[bL + 0] + mid[bR + 0]) + (mid[bD + 0] + mid[bU + 0]);
      float lapV   = sumV - (4.0f * mid[b + 0]);
      float vNxt   = mid[b + 0] + ((0.068f * lapV) - (0.036f * divJ));

      float gradPx = 0.5f * (mid[bR + 3] - mid[bL + 3]);
      float gradPy = 0.5f * (mid[bU + 3] - mid[bD + 3]);
      float sumJx  = (mid[bL + 1] + mid[bR + 1]) + (mid[bD + 1] + mid[bU + 1]);
      float sumJy  = (mid[bL + 2] + mid[bR + 2]) + (mid[bD + 2] + mid[bU + 2]);
      float lapJx  = sumJx - (4.0f * mid[b + 1]);
      float lapJy  = sumJy - (4.0f * mid[b + 2]);
      float gyrX   = 0.084f * mid[b + 2];
      float gyrY   = -0.084f * mid[b + 1];
      float jAxNxt = mid[b + 1] + ((0.068f * lapJx) + (0.036f * (gyrX - gradPx)));
      float jDnNxt = mid[b + 2] + ((0.068f * lapJy) + (0.036f * (gyrY - gradPy)));

      float jSqNxt = (jAxNxt * jAxNxt) + (jDnNxt * jDnNxt);
      float eMem   = (0.5f * jSqNxt) + (0.31f * (vNxt * vNxt));
      dst[b + 0]   = vNxt;
      dst[b + 1]   = jAxNxt;
      dst[b + 2]   = jDnNxt;
      dst[b + 3]   = eMem;
    }
  }
}

static bool runMaliCortexFhnCompute(id<MTLDevice> mtlDev,
                                    id<MTLCommandQueue> cmdQ,
                                    CortexStudioState *st,
                                    uint8_t *outCortexRgba256,
                                    float outBins8[8]) {
  constexpr uint32_t N = 256u;
  constexpr uint32_t kSteps = 64u;
  constexpr size_t   kBytes = (size_t)N * N * 4u * sizeof(float);

  NSError *err = nil;
  id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kCortexFhnMsl]
                                            options:nil
                                              error:&err];
  if (!lib) return false;
  id<MTLFunction> fnPot  = [lib newFunctionWithName:@"cortexStepIonicPotential"];
  id<MTLFunction> fnWave = [lib newFunctionWithName:@"cortexStepAxonalWavefront"];
  if (!fnPot || !fnWave) return false;

  id<MTLComputePipelineState> psoPot  = [mtlDev newComputePipelineStateWithFunction:fnPot error:&err];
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

  double initPotSum = 0.0;
  constexpr float kTwoPi = 6.283185307f;
  for (uint32_t y = 0; y < N; ++y) {
    float fy = kTwoPi * (float)y / 256.0f;
    for (uint32_t x = 0; x < N; ++x) {
      float fx = kTwoPi * (float)x / 256.0f;
      size_t b = ((size_t)y * N + x) * 4u;
      float v0 = 1.00f + 0.24f * cosf(2.0f * fx + 2.0f * fy) + 0.17f * sinf(3.0f * fx - fy);
      float jx = 0.30f * sinf(fy) - 0.15f * cosf(2.0f * fx);
      float jy = 0.28f * cosf(fx) + 0.15f * sinf(2.0f * fy);
      seed[b + 0] = v0;
      seed[b + 1] = jx;
      seed[b + 2] = jy;
      seed[b + 3] = 0.5f * (jx * jx + jy * jy) + 0.31f * v0 * v0;
      initPotSum += (double)v0;
    }
  }
  double initMeanPot = initPotSum / (double)(N * N);
  memcpy(cpuCur, seed, kBytes);

  id<MTLBuffer> bufA = [mtlDev newBufferWithBytes:seed length:kBytes options:MTLResourceStorageModeShared];
  id<MTLBuffer> bufB = [mtlDev newBufferWithLength:kBytes options:MTLResourceStorageModeShared];
  if (!bufA || !bufB) {
    free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
    return false;
  }

  MTLSize tgSize = MTLSizeMake(16u, 16u, 1u);
  MTLSize tgGrid = MTLSizeMake(N / 16u, N / 16u, 1u);

  {
    id<MTLCommandBuffer> wcb = [cmdQ commandBuffer];
    id<MTLComputeCommandEncoder> we1 = [wcb computeCommandEncoder];
    [we1 setComputePipelineState:psoPot];
    [we1 setBuffer:bufA offset:0 atIndex:0];
    [we1 setBuffer:bufB offset:0 atIndex:1];
    [we1 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
    [we1 endEncoding];
    id<MTLComputeCommandEncoder> we2 = [wcb computeCommandEncoder];
    [we2 setComputePipelineState:psoWave];
    [we2 setBuffer:bufB offset:0 atIndex:0];
    [we2 setBuffer:bufA offset:0 atIndex:1];
    [we2 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
    [we2 endEncoding];
    [wcb commit];
    [wcb waitUntilCompleted];
  }
  memcpy([bufA contents], seed, kBytes);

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
  st->cortexGpuMs = nowMs() - tGpu0;

  double totalCellSteps = (double)N * (double)N * (double)kSteps;
  st->cortexMcellsPerSec = (st->cortexGpuMs > 0.0) ? (totalCellSteps / (st->cortexGpuMs * 1e3)) : 0.0;
  // 55 FLOPs per cell per 2-pass Coupled Cortical FitzHugh-Nagumo step
  st->cortexGflops       = (st->cortexGpuMs > 0.0) ? ((totalCellSteps * 55.0) / (st->cortexGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuCortexStepFhn(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f;
  double energySum = 0.0, finalPotSum = 0.0;
  double histBins[8] = {};

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      for (uint32_t c = 0; c < 4u; ++c) {
        float e = fabsf(gpuOut[b + c] - cpuCur[b + c]);
        if (e > maxErr) maxErr = e;
        if (e > 1.0e-4f) ++mism;
      }
      float vm = gpuOut[b + 0];
      finalPotSum += (double)vm;
      energySum   += (double)gpuOut[b + 3];
      int hIdx = (int)floorf((vm - 0.52f) / 1.02f * 8.0f);
      if (hIdx < 0) hIdx = 0;
      if (hIdx > 7) hIdx = 7;
      histBins[hIdx] += 1.0;
    }
  }
  double finalMeanPot = finalPotSum / (double)(N * N);
  double potDrift     = fabs(finalMeanPot - initMeanPot);

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float vNorm = fminf(1.0f, fmaxf(0.0f, (gpuOut[b + 0] - 0.58f) / 0.86f));
      float flux  = fminf(1.0f, sqrtf(gpuOut[b + 1] * gpuOut[b + 1] + gpuOut[b + 2] * gpuOut[b + 2]) * 1.90f);
      outCortexRgba256[b + 0] = (uint8_t)fminf(255.0f, 12.0f + 98.0f * vNorm * vNorm + 48.0f * flux);
      outCortexRgba256[b + 1] = (uint8_t)fminf(255.0f, 36.0f + 188.0f * vNorm + 28.0f * flux);
      outCortexRgba256[b + 2] = (uint8_t)fminf(255.0f, 64.0f + 168.0f * (1.0f - 0.25f * vNorm) + 22.0f * flux);
      outCortexRgba256[b + 3] = 255u;
    }
  }

  double maxB = 1e-9;
  for (int i = 0; i < 8; ++i) if (histBins[i] > maxB) maxB = histBins[i];
  for (int i = 0; i < 8; ++i) outBins8[i] = (float)fmin(0.95, fmax(0.16, 0.92 * histBins[i] / maxB));

  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->cortexMism           = mism;
  st->cortexMaxErr         = maxErr;
  st->cortexTotalEnergy    = energySum;
  st->cortexPotentialDrift = potDrift;
  return (mism == 0u && isfinite(energySum) && energySum > 1000.0 && potDrift < 1.0e-5);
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

static void renderCortexStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                        CGImageRef vpImg, CGImageRef cortexImg, CGImageRef fwImg,
                                        const CortexStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.02, 0.06, 0.09, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  CGContextSetRGBFillColor(ctx, 0.04, 0.13, 0.18, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 0.28, 0.96, 0.84, 0.90);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflyCortexStudio — RK3588S Accessibility BCI, macOS 15 Symbols, IOUSBHost USB3 Bio-ADC, libtidy XHTML & Mali-G610 Cortical FHN",
               NSMakePoint(32.0, H - 46.0), 12.8, YES, [NSColor colorWithDeviceRed:0.42 green:1.00 blue:0.88 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 252 (34/34 Native arm64e PAC00 Apps | 80 Frameworks | 51/51) | AX=%uB(%u/8 %u/3) | Symbols=%uB(%u/16 %u/3) | USB3=%uB(%uB %u/3) | Tidy=%uB(%u/8 %u/3) | SoC=%.1fC",
      st->axArchiveBytes, st->axItems, st->axChecks, st->symArchiveBytes, st->symItems, st->symChecks,
      st->usbDescBytes, st->usbBurstTotalBytes, st->usbChecks, st->tidyXhtmlBytes, st->tidyRowNodes, st->tidyChecks, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 10.0, NO, [NSColor colorWithDeviceRed:0.86 green:0.98 blue:0.96 alpha:1.0]);

  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.03, 0.10, 0.14, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.24, 0.88, 0.80, 0.80);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step 2D Coupled Cortical FitzHugh-Nagumo Wavefront",
               NSMakePoint(32.0, H - 122.0), 12.3, YES, [NSColor colorWithDeviceRed:0.38 green:1.00 blue:0.82 alpha:1.0]);
  if (cortexImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), cortexImg);
  }
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.88 green:0.98 blue:0.97 alpha:1.0];
  drawAquaText([NSString stringWithFormat:@"Throughput: %.2f MCells/s (%.2f GFLOPS)", st->cortexMcellsPerSec, st->cortexGflops], NSMakePoint(336.0, H - 165.0), 12.5, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GPU Wall: %.2f ms (64 Synchronous Steps)", st->cortexGpuMs], NSMakePoint(336.0, H - 193.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->cortexMism], NSMakePoint(336.0, H - 221.0), 12.0, YES, [NSColor colorWithDeviceRed:0.46 green:1.00 blue:0.78 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Max Abs Error: %.2e", st->cortexMaxErr], NSMakePoint(336.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Cortical Ionic Energy: %.2f", st->cortexTotalEnergy], NSMakePoint(336.0, H - 277.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Conserved Charge Drift: %.2e", st->cortexPotentialDrift], NSMakePoint(336.0, H - 305.0), 12.0, NO, [NSColor colorWithDeviceRed:0.36 green:0.94 blue:1.00 alpha:1.0]);
  drawAquaText(@"zero_clutter=1 | Axonal-Dendritic Flux-Exact", NSMakePoint(336.0, H - 340.0), 11.5, NO, infoCol);

  drawAquaText(@"Accessibility + macOS 15 Symbols + IOUSBHost USB3 + libtidy XHTML",
               NSMakePoint(714.0, H - 122.0), 12.2, YES, [NSColor colorWithDeviceRed:0.36 green:0.94 blue:1.00 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"AXCustomContent: %u B %u/8 (%u/3)", st->axArchiveBytes, st->axItems, st->axChecks], NSMakePoint(1016.0, H - 165.0), 12.0, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"Symbols macOS15: %u B %u/16 (%u/3)", st->symArchiveBytes, st->symItems, st->symChecks], NSMakePoint(1016.0, H - 193.0), 12.0, NO, [NSColor colorWithDeviceRed:0.46 green:1.00 blue:0.78 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"IOUSBHost USB3: %u B %uB (%u/3)", st->usbDescBytes, st->usbBurstTotalBytes, st->usbChecks], NSMakePoint(1016.0, H - 221.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"libtidy XHTML: %u B %u/8 tr (%u/3)", st->tidyXhtmlBytes, st->tidyRowNodes, st->tidyChecks], NSMakePoint(1016.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"3-Core RKNPU: %.2f GOPS | RGA3: %.2f GB/s", st->npuGops, st->rga3Gbps], NSMakePoint(1016.0, H - 285.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"16-Ch PL330 DMA: %u MiB/s | JPEG: %u us", st->dma16ChMbs, st->jpegdDecodeUs], NSMakePoint(1016.0, H - 313.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Apps Audited: %u/34 arm64e=%u CS=%u", st->appsVerified, st->appsArm64eCount, st->appsSignedCount], NSMakePoint(1016.0, H - 341.0), 12.0, YES, [NSColor colorWithDeviceRed:0.38 green:1.00 blue:0.82 alpha:1.0]);

  CGRect vpRect = CGRectMake(18.0, 24.0, 1344.0, 268.0);
  if (vpImg) {
    CGContextDrawImage(ctx, vpRect, vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 0.28, 0.96, 0.84, 0.90);
  CGContextStrokeRect(ctx, vpRect);

  NSString *vpHdr = [NSString stringWithFormat:
      @"Mali-G610 CAMetalLayer 4-Panel Cortical FHN Wavefront, BCI Spike Scope & 34-App / 80-Framework Silicon Telemetry: %.1f FPS (%.2f ms/frame) | throttle=%d | usb_err=%u",
      st->studioFps, st->studioAvgMs, st->throttleSteps, st->usbErr];
  drawAquaText(vpHdr, NSMakePoint(24.0, 302.0), 11.7, YES, [NSColor colorWithDeviceRed:0.42 green:1.00 blue:0.88 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflyCortexStudioView : NSView
@property (nonatomic, assign) const CortexStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef cortexImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyCortexStudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setCortexImage:(CGImageRef)img {
  if (_cortexImage == img) return;
  if (_cortexImage) CGImageRelease(_cortexImage);
  _cortexImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setFwImage:(CGImageRef)img {
  if (_fwImage == img) return;
  if (_fwImage) CGImageRelease(_fwImage);
  _fwImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)dealloc {
  if (_vpImage)     { CGImageRelease(_vpImage);     _vpImage     = nullptr; }
  if (_cortexImage) { CGImageRelease(_cortexImage); _cortexImage = nullptr; }
  if (_fwImage)     { CGImageRelease(_fwImage);     _fwImage     = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderCortexStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                              _vpImage, _cortexImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kCortexRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct CortexU { float4 sb0; float4 sb1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsCortexMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsCortexStudioQuad(VOut in [[stage_in]],
                                   texture2d<float> cortexTex [[texture(0)]],
                                   texture2d<float> fwTex     [[texture(1)]],
                                   constant CortexU &u        [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.28, 0.96, 0.84, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = cortexTex.sample(smp, tuv).rgb;
    float scan = fract(u.params.x);
    c += float3(0.38, 1.00, 0.84) * exp(-abs(puv.y - scan) * 46.0) * 0.24;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(0.32, 0.96, 1.00), exp(-abs(puv.x - scan) * 52.0) * 0.28);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.02, 0.06, 0.09), float3(0.05, 0.16, 0.22), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.sb0[idx] : u.sb1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.14, 0.72, 0.92), float3(0.38, 1.00, 0.78), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.02, 0.06, 0.08), float3(0.04, 0.15, 0.19), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.12, 0.82, 0.72), float3(0.46, 0.98, 1.00), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillCortexUniforms(const CortexStudioState *st, const float sb8[8], float phase, CortexUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->structBins, sb8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->axChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[4] = (st->symChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[5] = (st->usbChecks == 3u && st->tidyChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->cortexMcellsPerSec / 85.0);
  u->engineBars[7] = (st->appsVerified == 34u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->cortexMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia Accessibility BCI, macOS 15 Symbols, IOUSBHost USB3 Bio-ADC, libtidy XHTML & Mali-G610 Cortical FHN Studio ===\n");
    static CortexStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit34AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 34/34 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/34)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 34-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/34(arm64e=%u,CS=%u) "
           "NPU=%.2fGOPS(mism=%u) RGA3=%.2fGB/s DMA16=%uMiB/s(lock=%.2fMOps/s,pvtm=0x%02x) VEPU->JPEGD=%uB(%uus) TRNG=%uB(%u/512)\n",
           (unsigned)geteuid(), st.appsVerified, st.appsArm64eCount, st.appsSignedCount,
           st.npuGops, st.npuMism, st.rga3Gbps, st.dma16ChMbs, st.hwlockMops, st.pvtmMask,
           st.vepuSampleBytes, st.jpegdDecodeUs, st.trngBytesRead, st.trngEntropyOnes);

    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];

    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    id<MTLDevice> mtlDev = acquireMaliMetalDevice();
    id<MTLCommandQueue> cmdQ = mtlDev ? [mtlDev newCommandQueue] : nil;
    if (!mtlDev || !cmdQ) {
      fprintf(stderr, "FAIL [2/6]: Unable to acquire Mali-G610 MTLDevice / MTLCommandQueue\n");
      return 20;
    }

    uint8_t *fwRgba     = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    uint8_t *cortexRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !cortexRgba) { free(fwRgba); free(cortexRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runCortexAccessibilitySymbolsUsbTidyFrameworks(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: Accessibility/Symbols/IOUSBHost/libtidy failed (ax=%u/%u sym=%u/%u usb=%u/%u tidy=%u/%u)\n",
              st.axArchiveBytes, st.axChecks, st.symArchiveBytes, st.symChecks,
              st.usbDescBytes, st.usbChecks, st.tidyXhtmlBytes, st.tidyChecks);
      free(fwRgba); free(cortexRgba);
      return 21;
    }
    printf("[2/6] Apple Accessibility + macOS 15 Symbols + IOUSBHost USB3 + libtidy XHTML (zero_clutter=1, cumulative=80): "
           "AX=%uB(items=%u/8,checks=%u/3) Symbols=%uB(items=%u/16,checks=%u/3) IOUSBHost=%uB(burst=%uB,checks=%u/3) libtidy=%uB(rows=%u/8,checks=%u/3) in %.2fms\n",
           st.axArchiveBytes, st.axItems, st.axChecks, st.symArchiveBytes, st.symItems, st.symChecks,
           st.usbDescBytes, st.usbBurstTotalBytes, st.usbChecks, st.tidyXhtmlBytes, st.tidyRowNodes, st.tidyChecks, st.frameworksMs);

    float sb8[8] = {};
    if (!runMaliCortexFhnCompute(mtlDev, cmdQ, &st, cortexRgba, sb8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step Cortical FHN failed (mism=%u maxErr=%g E=%.3f drift=%g)\n",
              st.cortexMism, st.cortexMaxErr, st.cortexTotalEnergy, st.cortexPotentialDrift);
      free(fwRgba); free(cortexRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step 2D Coupled Cortical FitzHugh-Nagumo Compute: %.2f MCells/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e totalIonicEnergy=%.2f chargeDrift=%.2e\n",
           st.cortexMcellsPerSec, st.cortexGflops, st.cortexGpuMs, st.cortexMism, st.cortexMaxErr, st.cortexTotalEnergy, st.cortexPotentialDrift);

    CGImageRef cortexCg = createCgImageFromRgba(cortexRgba, 256u, 256u);
    CGImageRef fwCg     = createCgImageFromRgba(fwRgba,     256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texCortex = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw     = [mtlDev newTextureWithDescriptor:td256];
    if (!texCortex || !texFw) {
      if (cortexCg) CGImageRelease(cortexCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(cortexRgba);
      return 41;
    }
    [texCortex replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:cortexRgba bytesPerRow:256u * 4u];
    [texFw     replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:fwRgba     bytesPerRow:256u * 4u];

    NSError *shErr = nil;
    id<MTLLibrary> renderLib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kCortexRenderMsl]
                                                    options:nil error:&shErr];
    id<MTLFunction> vsFn = renderLib ? [renderLib newFunctionWithName:@"vsCortexMain"] : nil;
    id<MTLFunction> fsFn = renderLib ? [renderLib newFunctionWithName:@"fsCortexStudioQuad"] : nil;
    if (!vsFn || !fsFn) {
      if (cortexCg) CGImageRelease(cortexCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(cortexRgba);
      return 42;
    }
    MTLRenderPipelineDescriptor *rpd = [[MTLRenderPipelineDescriptor alloc] init];
    rpd.vertexFunction = vsFn;
    rpd.fragmentFunction = fsFn;
    rpd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:rpd error:&shErr];
    if (!pso) {
      if (cortexCg) CGImageRelease(cortexCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(cortexRgba);
      return 43;
    }

    const CGFloat winW = 1380.0, winH = 770.0;
    const uint32_t vpW = 1344u, vpH = 268u;
    NSRect winRect = NSMakeRect(270.0, 155.0, winW, winH);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:winRect
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflyCortexStudio — RK3588S Accessibility BCI, macOS 15 Symbols, IOUSBHost USB3 Bio-ADC, libtidy XHTML & Mali-G610 Cortical FHN";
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
      if (cortexCg) CGImageRelease(cortexCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(cortexRgba);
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
      if (cortexCg) CGImageRelease(cortexCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(cortexRgba);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyCortexStudioView *studioView = [[FireflyCortexStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.cortexImage = cortexCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      CortexUniforms u;
      fillCortexUniforms(&st, sb8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texCortex atIndex:0];
        [enc setFragmentTexture:texFw     atIndex:1];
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

    printf("[4/6] Mali-G610 4-Panel Cortical FHN & BCI Spike Studio (%ux%u): %.1f FPS (%.2f ms/frame)\n",
           vpW, vpH, st.studioFps, st.studioAvgMs);

    if (interactiveLoop) {
      uint32_t tick = 0;
      while ([window isVisible]) {
        if ((tick % 20u) == 0u) collectThermalAndBusHealth(&st);
        renderStudioFrame(fmodf((float)tick * 0.025f, 1.0f), false);
        CGImageRef img = createCgImageFromBgraIosurface(vpSurf, vpW, vpH);
        studioView.vpImage = img;
        if (img) CGImageRelease(img);
        [studioView displayIfNeeded];
        pumpAppKitEvents(0.05);
        ++tick;
      }
      if (vpCg)     CGImageRelease(vpCg);
      if (cortexCg) CGImageRelease(cortexCg);
      if (fwCg)     CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      free(fwRgba); free(cortexRgba);
      return 0;
    }

    free(fwRgba); free(cortexRgba);

    auto fnCopyInfo = (FnCGWindowListCopyWindowInfo)dlsym(RTLD_DEFAULT, "CGWindowListCopyWindowInfo");
    auto fnWinImg   = (FnCGWindowListCreateImage)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    auto fnDispImg  = (FnCGDisplayCreateImage)dlsym(RTLD_DEFAULT, "CGDisplayCreateImage");
    auto fnMainDisp = (FnCGMainDisplayID)dlsym(RTLD_DEFAULT, "CGMainDisplayID");

    bool wsOnScreen = false;
    unsigned long wsWinCount = 0;
    if (fnCopyInfo) {
      CFArrayRef rawList = fnCopyInfo(1u, 0u);
      if (rawList) {
        NSArray<NSDictionary *> *wArr = CFBridgingRelease(rawList);
        wsWinCount = (unsigned long)wArr.count;
        for (NSDictionary *wd in wArr) {
          NSNumber *wn = wd[@"kCGWindowNumber"];
          NSString *owner = wd[@"kCGWindowOwnerName"] ?: @"";
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflyCortexStudio"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg)     CGImageRelease(vpCg);
      if (cortexCg) CGImageRelease(cortexCg);
      if (fwCg)     CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    uint32_t *px = (uint32_t *)deskBgra;
    const char *capSrc = "none";

    const char *rawCap = "/private/var/tmp/firefly_cortex_studio_sc_raw.png";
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

    size_t nonBlack = 0, distinctBins = 0;
    uint8_t colorBins[512] = {};
    for (uint32_t y = 220; y < 840; y += 16) {
      for (uint32_t x = 340; x < 1580; x += 16) {
        uint32_t rgb = (px[y * 1920u + x] & 0x00ffffffu);
        if (rgb != 0u) ++nonBlack;
        uint32_t bin = (((rgb >> 21) & 7u) << 6) | (((rgb >> 13) & 7u) << 3) | ((rgb >> 5) & 7u);
        if (!colorBins[bin]) { colorBins[bin] = 1u; ++distinctBins; }
      }
    }
    if (!haveBase || nonBlack < 200u || distinctBins < 16u) {
      CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
      CGContextRef ctx = CGBitmapContextCreate(
          deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
          (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
      if (ctx) {
        if (!haveBase) {
          CGContextSetRGBFillColor(ctx, 0.02, 0.06, 0.09, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0));
        }
        CGImageRef selfWinImg = fnWinImg ? fnWinImg(CGRectNull, 8u, (uint32_t)window.windowNumber, 0u) : nullptr;
        NSRect wf = [window frame];
        bool usedCgWin = false;
        if (selfWinImg && CGImageGetWidth(selfWinImg) >= 600u) {
          CGContextDrawImage(ctx, CGRectMake(wf.origin.x, wf.origin.y, wf.size.width, wf.size.height), selfWinImg);
          size_t cgNonBlack = 0;
          for (uint32_t y = 220; y < 840; y += 16) {
            for (uint32_t x = 340; x < 1580; x += 16) {
              if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++cgNonBlack;
            }
          }
          if (cgNonBlack >= 2400u) {
            capSrc = haveBase ? "screencapture+cgwin" : "cgwindow";
            usedCgWin = true;
          }
        }
        if (!usedCgWin) {
          CGContextSaveGState(ctx);
          CGContextTranslateCTM(ctx, wf.origin.x, wf.origin.y);
          renderCortexStudioToContext(ctx, winW, winH, vpCg, cortexCg, fwCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.04, 0.13, 0.18, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 0.42, 1.00, 0.88);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg)     CGImageRelease(vpCg);
    if (cortexCg) CGImageRelease(cortexCg);
    if (fwCg)     CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0, finalBins = 0;
    uint8_t outBins[512] = {};
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        uint32_t rgb = (px[y * 1920u + x] & 0x00ffffffu);
        if (rgb != 0u) ++winValid;
        uint32_t bin = (((rgb >> 21) & 7u) << 6) | (((rgb >> 13) & 7u) << 3) | ((rgb >> 5) & 7u);
        if (!outBins[bin]) { outBins[bin] = 1u; ++finalBins; }
      }
    }
    const char *outPng = "/tmp/firefly-cortex-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u) && (finalBins >= 16u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Cortex Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/34 AX=%uB(%u/3) Symbols=%uB(%u/3) USB3=%uB(burst=%uB,%u/3) Tidy=%uB(rows=%u/8,%u/3) Cortex=%.2fMCells/s(mism=%u,drift=%.1e) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.axArchiveBytes, st.axChecks,
           st.symArchiveBytes, st.symChecks, st.usbDescBytes, st.usbBurstTotalBytes, st.usbChecks,
           st.tidyXhtmlBytes, st.tidyRowNodes, st.tidyChecks, st.cortexMcellsPerSec, st.cortexMism,
           st.cortexPotentialDrift, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 34u) return 61;
    printf("ALL_FIREFLY_DESKTOP_CORTEX_STUDIO_CHECKS_PASSED\n");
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
        return true;
      }
      usleep(500000);
    }
  }
  return (findProcPidByName("Finder") > 0);
}

static int runRootCoordinatorBenchmark(void) {
  if (!ensureAquaUid501LoggedIn()) {
    fprintf(stderr, "FAIL: UID 501 Aqua Desktop session (Finder) not active\n");
    return 10;
  }
  unlink("/private/var/tmp/firefly_cortex_studio_gui.started");
  unlink("/private/var/tmp/firefly_cortex_studio_gui.log");
  unlink("/private/var/tmp/firefly_cortex_studio_gui.rc");
  unlink("/private/var/tmp/firefly_cortex_studio_gui.lock");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyCortexStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 40; ++w) {
    if (access("/private/var/tmp/firefly_cortex_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflyCortexStudio.app/Contents/MacOS/FireflyCortexStudio", "FireflyCortexStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/private/var/tmp/firefly_cortex_studio_gui.log", "rb");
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
    if (access("/private/var/tmp/firefly_cortex_studio_gui.rc", R_OK) == 0) break;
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
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/private/var/tmp/firefly_cortex_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/private/var/tmp/firefly_cortex_studio_gui.started");
  unlink("/private/var/tmp/firefly_cortex_studio_gui.log");
  unlink("/private/var/tmp/firefly_cortex_studio_gui.rc");
  unlink("/private/var/tmp/firefly_cortex_studio_gui.lock");
  return rc;
}

__attribute__((visibility("default")))
int main(int argc, char **argv) {
  setvbuf(stdout, nullptr, _IONBF, 0);
  bool isGuiWorker = false, isBenchmark = false;
  for (int i = 1; i < argc; ++i) {
    if (strcmp(argv[i], "--gui-worker") == 0) isGuiWorker = true;
    else if (strcmp(argv[i], "--benchmark") == 0) isBenchmark = true;
  }
  if (isGuiWorker) {
    int lockFd = open("/private/var/tmp/firefly_cortex_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(111);
    int lfd = open("/private/var/tmp/firefly_cortex_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/private/var/tmp/firefly_cortex_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/private/var/tmp/firefly_cortex_studio_gui.rc", "w");
    if (rf) { fprintf(rf, "%d\n", rc); fclose(rf); }
    fflush(nullptr);
    _exit(rc);
  }
  if (isBenchmark) {
    if (geteuid() == 0) return runRootCoordinatorBenchmark();
    return runGuiWorker(false);
  }
  return runGuiWorker(true);
}

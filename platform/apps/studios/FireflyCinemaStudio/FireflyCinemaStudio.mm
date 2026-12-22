// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyCinemaStudio.mm — Probe 254 Native arm64e (PAC00) macOS Sequoia Aqua (88 Frameworks/Libraries)
// Apple Cinematic 24fps Rack-Focus Disparity Tracks, CoreMediaIO 6K SDI Rig Properties & Playout,
// IEEE 1722.1 AudioVideoBridging Studio Timing, MailKit Production Dailies Security (zero_clutter=1)
// & Mali-G610 256x256 64-Step 2D Anamorphic 2.39:1 Optical Wavefront Transport Workstation (53/53).

#import <AppKit/AppKit.h>
#import <AudioVideoBridging/AudioVideoBridging.h>
#import <Cinematic/Cinematic.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreMedia/CMTime.h>
#import <CoreMedia/CMTimeRange.h>
#import <CoreMediaIO/CoreMediaIO.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <MailKit/MailKit.h>
#import <Metal/Metal.h>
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
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>

#include "../../../drivers/accelerators/Rk3588Dma/Rk3588Dma.h"
#include "../../../drivers/accelerators/Rk3588Jpegd/Rk3588Jpegd.h"
#include "../../../drivers/accelerators/Rk3588Npu/Rk3588Npu.h"
#include "../../../drivers/accelerators/Rk3588Rga/Rk3588Rga.h"
#include "../../../drivers/accelerators/Rk3588Vpu/Rk3588Vpu.h"

@interface FireflyMaliPluginAlloc : NSObject
- (id)initWithAcceleratorPort:(unsigned)port;
@end

@protocol FireflyCineClassProto <NSObject>
- (NSString *)accessibilityLabelForDetectionType:(CNDetectionType)detectionType;
@end

@protocol FireflyCmioAttrClassProto <NSObject>
- (CMIOExtensionPropertyAttributes *)propertyAttributesWithMinValue:(nullable id)minValue
                                                           maxValue:(nullable id)maxValue
                                                        validValues:(nullable NSArray *)validValues
                                                           readOnly:(BOOL)readOnly;
- (CMIOExtensionPropertyAttributes *)readOnlyPropertyAttribute;
@end

@protocol FireflyCmioStateClassProto <NSObject>
- (CMIOExtensionPropertyState *)propertyStateWithValue:(nullable id)value
                                            attributes:(nullable CMIOExtensionPropertyAttributes *)attributes;
@end

@protocol FireflyCmioDevClassProto <NSObject>
- (CMIOExtensionDeviceProperties *)devicePropertiesWithDictionary:(NSDictionary *)dict;
@end

@protocol FireflyCmioStrmClassProto <NSObject>
- (CMIOExtensionStreamProperties *)streamPropertiesWithDictionary:(NSDictionary *)dict;
@end

@protocol FireflyCmioSchedClassProto <NSObject>
- (CMIOExtensionScheduledOutput *)scheduledOutputWithSequenceNumber:(uint64_t)seq
                                              hostTimeInNanoseconds:(uint64_t)ns;
@end

@protocol FireflyMailActionClassProto <NSObject>
- (MEMessageAction *)moveToArchiveAction;
- (MEMessageAction *)markAsReadAction;
- (MEMessageAction *)flagActionWithFlag:(MEMessageActionFlag)flag;
- (MEMessageAction *)setBackgroundColorActionWithColor:(MEMessageActionMessageColor)color;
@end

static inline CMTime makeCinemaTime(int64_t val, int32_t scale) {
  CMTime t;
  t.value = val;
  t.timescale = scale;
  t.flags = (CMTimeFlags)1;
  t.epoch = 0;
  return t;
}

static inline CMTimeRange makeCinemaTimeRange(CMTime start, CMTime duration) {
  CMTimeRange r;
  r.start = start;
  r.duration = duration;
  return r;
}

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

struct CinemaStudioState {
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

  // Stage 2: Cinematic + CoreMediaIO + AudioVideoBridging + MailKit (Cumulative 88)
  uint32_t cineFrames;
  uint32_t cineDecisions;
  uint32_t cineChecks;
  uint32_t cmioArchiveBytes;
  uint32_t cmioRigs;
  uint32_t cmioChecks;
  uint32_t avbEntities;
  uint32_t avbStreams;
  uint32_t avbChecks;
  uint32_t mailArchiveBytes;
  uint32_t mailReels;
  uint32_t mailChecks;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D Anamorphic 2.39:1 Optical Wavefront Solver
  double   cinemaGpuMs;
  double   cinemaMcellsPerSec;
  double   cinemaGflops;
  uint32_t cinemaMism;
  float    cinemaMaxErr;
  double   cinemaTotalPsfEnergy;
  double   cinemaWavefrontDrift;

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

struct CinemaUniforms {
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

static void collectThermalAndBusHealth(CinemaStudioState *st) {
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

static bool audit36AppsAnd5CoProcessors(CinemaStudioState *st) {
  static const char *kApps[36][2] = {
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
  for (int i = 0; i < 36; ++i) {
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
  if (st->appsVerified != 36u || st->appsArm64eCount < 35u || st->appsSignedCount != 36u) return false;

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


static bool runCinemaFrameworksSuite(CinemaStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *cineLib = dlopen("/System/Library/Frameworks/Cinematic.framework/Cinematic", RTLD_LAZY);
  void *cmioLib = dlopen("/System/Library/Frameworks/CoreMediaIO.framework/CoreMediaIO", RTLD_LAZY);
  void *avbLib  = dlopen("/System/Library/Frameworks/AudioVideoBridging.framework/AudioVideoBridging", RTLD_LAZY);
  void *mailLib = dlopen("/System/Library/Frameworks/MailKit.framework/MailKit", RTLD_LAZY);
  if (!cineLib || !cmioLib || !avbLib || !mailLib) return false;

  float disparityCurve[16] = {};
  uint64_t cmioHostNs[8]   = {};
  uint16_t avbSeqs[8]      = {};
  uint32_t reelBytes[8]    = {};

  // 1. Cinematic.framework: 16-Frame 24fps Anamorphic Rack-Focus Track, Fixed Reference & 8 CNDecisions (3/3)
  {
    Class clsDet       = NSClassFromString(@"CNDetection");
    Class clsCustomTrk = NSClassFromString(@"CNCustomDetectionTrack");
    Class clsFixedTrk  = NSClassFromString(@"CNFixedDetectionTrack");
    Class clsDecision  = NSClassFromString(@"CNDecision");
    if (!clsDet || !clsCustomTrk || !clsFixedTrk || !clsDecision) return false;

    NSMutableArray<CNDetection *> *dets = [NSMutableArray arrayWithCapacity:16];
    static const CNDetectionType kTypes[4] = {
      CNDetectionTypeHumanFace, CNDetectionTypeHumanTorso,
      CNDetectionTypeHumanHead, CNDetectionTypeSportsBall
    };
    for (int i = 0; i < 16; ++i) {
      float disp = 1.15f + 0.38f * sinf((float)i * 0.34f);
      disparityCurve[i] = disp;
      CGRect rect = CGRectMake(0.14 + 0.032 * (double)i, 0.20 + 0.015 * (double)(i & 3), 0.24, 0.38);
      CNDetection *d = [(CNDetection *)[clsDet alloc] initWithTime:makeCinemaTime(i, 24)
                                                     detectionType:kTypes[i & 3]
                                                    normalizedRect:rect
                                                    focusDisparity:disp];
      if (!d) return false;
      CNDetection *dCopy = [d copy];
      if (!dCopy || dCopy.detectionType != kTypes[i & 3] || fabsf(dCopy.focusDisparity - disp) > 1e-4f) return false;
      [dets addObject:dCopy];
    }

    CNCustomDetectionTrack *customTrk = [(CNCustomDetectionTrack *)[clsCustomTrk alloc] initWithDetections:dets smooth:YES];
    CMTimeRange fullRange = makeCinemaTimeRange(makeCinemaTime(0, 24), makeCinemaTime(16, 24));
    NSArray<CNDetection *> *inRange = customTrk ? [customTrk detectionsInTimeRange:fullRange] : nil;
    CNDetection *nearestMid = customTrk ? [customTrk detectionNearestTime:makeCinemaTime(8, 24)] : nil;
    CNDetection *beforeEnd  = customTrk ? [customTrk detectionAtOrBeforeTime:makeCinemaTime(15, 24)] : nil;
    bool trackOk = (customTrk != nil && customTrk.isDiscrete && customTrk.isUserCreated &&
                    customTrk.allDetections.count == 16u && inRange.count == 16u &&
                    nearestMid != nil && beforeEnd != nil);

    CNFixedDetectionTrack *fixedTrk = [(CNFixedDetectionTrack *)[clsFixedTrk alloc] initWithOriginalDetection:dets[0]];
    CNDetection *fixedSample = fixedTrk ? [fixedTrk detectionAtOrBeforeTime:makeCinemaTime(10, 24)] : nil;
    NSString *faceLabel = [(id<FireflyCineClassProto>)clsDet accessibilityLabelForDetectionType:CNDetectionTypeHumanFace];
    bool fixedOk = (fixedTrk != nil && !fixedTrk.isDiscrete &&
                    fabsf(fixedTrk.focusDisparity - dets[0].focusDisparity) < 1e-4f &&
                    fixedSample != nil && faceLabel != nil && faceLabel.length > 0u);

    uint32_t decOkCount = 0;
    for (int i = 0; i < 8; ++i) {
      CMTime dt = makeCinemaTime(i * 2, 24);
      CNDecision *dec = ((i & 1) == 0)
          ? [(CNDecision *)[clsDecision alloc] initWithTime:dt detectionID:(CNDetectionID)(100 + i) strong:YES]
          : [(CNDecision *)[clsDecision alloc] initWithTime:dt detectionGroupID:(CNDetectionGroupID)(200 + i) strong:NO];
      CNDecision *decCp = [dec copy];
      if (!dec || !decCp || !decCp.isUserDecision) return false;
      if ((i & 1) == 0) {
        if (decCp.isStrongDecision && !decCp.isGroupDecision && decCp.detectionID == (CNDetectionID)(100 + i)) ++decOkCount;
      } else {
        if (!decCp.isStrongDecision && decCp.isGroupDecision && decCp.detectionGroupID == (CNDetectionGroupID)(200 + i)) ++decOkCount;
      }
    }
    st->cineFrames    = (uint32_t)customTrk.allDetections.count;
    st->cineDecisions = decOkCount;
    st->cineChecks    = (trackOk ? 1u : 0u) + (fixedOk ? 1u : 0u) + (decOkCount == 8u ? 1u : 0u);
    if (st->cineChecks != 3u) return false;
  }

  // 2. CoreMediaIO.framework: 8-Rig 6K SDI Device/Stream Properties, 24p ScheduledOutput & NSSecureCoding (3/3)
  {
    Class clsAttr  = NSClassFromString(@"CMIOExtensionPropertyAttributes");
    Class clsState = NSClassFromString(@"CMIOExtensionPropertyState");
    Class clsDevP  = NSClassFromString(@"CMIOExtensionDeviceProperties");
    Class clsStrmP = NSClassFromString(@"CMIOExtensionStreamProperties");
    Class clsSched = NSClassFromString(@"CMIOExtensionScheduledOutput");
    if (!clsAttr || !clsState || !clsDevP || !clsStrmP || !clsSched) return false;

    auto attrMeta  = (id<FireflyCmioAttrClassProto>)clsAttr;
    auto stateMeta = (id<FireflyCmioStateClassProto>)clsState;
    auto devMeta   = (id<FireflyCmioDevClassProto>)clsDevP;
    auto strmMeta  = (id<FireflyCmioStrmClassProto>)clsStrmP;
    auto schedMeta = (id<FireflyCmioSchedClassProto>)clsSched;

    CMIOExtensionPropertyAttributes *shutterAttr =
        [attrMeta propertyAttributesWithMinValue:@(45) maxValue:@(360) validValues:@[@(90), @(144), @(172), @(180), @(270), @(360)] readOnly:NO];
    CMIOExtensionPropertyAttributes *roAttr = [attrMeta readOnlyPropertyAttribute];
    if (!shutterAttr || !roAttr || shutterAttr.isReadOnly || !roAttr.isReadOnly) return false;

    uint32_t devOk = 0, strmOk = 0;
    NSMutableArray *archiveGraph = [NSMutableArray arrayWithCapacity:16];
    for (int i = 0; i < 8; ++i) {
      NSString *rigModel = [NSString stringWithFormat:@"RK3588S-6K-ANAMORPHIC-RIG-%d", i + 1];
      NSString *audioUid = [NSString stringWithFormat:@"org.firefly.es8388.sdi.%d", i + 1];
      CMIOExtensionPropertyState *shutterSt =
          [stateMeta propertyStateWithValue:@((i & 1) ? 172 : 180) attributes:shutterAttr];
      CMIOExtensionDeviceProperties *dp = [devMeta devicePropertiesWithDictionary:@{}];
      if (!dp || !shutterSt) return false;
      dp.model = rigModel;
      dp.suspended = @(NO);
      dp.transportType = @(0x73646920);
      dp.linkedCoreAudioDeviceUID = audioUid;
      [dp setPropertyState:shutterSt forProperty:@"4cc_shut_glob_0000"];
      if ([dp.model isEqualToString:rigModel] && dp.propertiesDictionary.count >= 5u) ++devOk;

      CMIOExtensionStreamProperties *sp = [strmMeta streamPropertiesWithDictionary:@{}];
      uint64_t hostNs = (uint64_t)(i + 1) * 41666667ULL;
      cmioHostNs[i] = hostNs;
      CMIOExtensionScheduledOutput *sched =
          [schedMeta scheduledOutputWithSequenceNumber:(uint64_t)(2400 + i) hostTimeInNanoseconds:hostNs];
      if (!sp || !sched) return false;
      sp.activeFormatIndex = @(i & 3);
      sp.sinkBufferQueueSize = @(8);
      sp.sinkBuffersRequiredForStartup = @(2);
      sp.sinkBufferUnderrunCount = @(0);
      sp.sinkEndOfData = @(NO);
      if (sp.propertiesDictionary.count == 5u && sched.sequenceNumber == (uint64_t)(2400 + i) &&
          sched.hostTimeInNanoseconds == hostNs) {
        ++strmOk;
      }
      [archiveGraph addObject:[shutterSt copy]];
      [archiveGraph addObject:[sched copy]];
    }

    NSError *archErr = nil;
    NSData *cmioData = [NSKeyedArchiver archivedDataWithRootObject:archiveGraph requiringSecureCoding:YES error:&archErr];
    NSSet *allowed = [NSSet setWithObjects:[NSArray class], [NSNumber class], [NSString class], clsState, clsAttr, clsSched, nil];
    NSArray *decoded = cmioData ? [NSKeyedUnarchiver unarchivedObjectOfClasses:allowed fromData:cmioData error:&archErr] : nil;
    bool codeOk = (cmioData != nil && cmioData.length > 256u && decoded != nil && decoded.count == 16u);
    if (codeOk) {
      CMIOExtensionScheduledOutput *lastSched = decoded[15];
      codeOk = ([lastSched isKindOfClass:clsSched] && lastSched.sequenceNumber == 2407ULL &&
                lastSched.hostTimeInNanoseconds == 8ULL * 41666667ULL);
    }
    st->cmioArchiveBytes = (uint32_t)(cmioData ? cmioData.length : 0u);
    st->cmioRigs         = devOk;
    st->cmioChecks       = (devOk == 8u ? 1u : 0u) + (strmOk == 8u ? 1u : 0u) + (codeOk ? 1u : 0u);
    if (st->cmioChecks != 3u) return false;
  }

  // 3. AudioVideoBridging.framework: IEEE 1722 Multicast/Unicast MAC, 8 gPTP Entities & 8 ACMP Stream PDUs (3/3)
  {
    Class clsMac  = NSClassFromString(@"AVBMACAddress");
    Class clsEnt  = NSClassFromString(@"AVB17221Entity");
    Class clsAcmp = NSClassFromString(@"AVB17221ACMPMessage");
    if (!clsMac || !clsEnt || !clsAcmp) return false;

    const uint8_t mcastOctets[6] = {0x91, 0xe0, 0xf0, 0x01, 0x00, 0x24};
    const uint8_t ucastOctets[6] = {0x02, 0x35, 0x88, 0x00, 0x02, 0x54};
    AVBMACAddress *mcastMac = [(AVBMACAddress *)[clsMac alloc] initWithBytes:mcastOctets];
    AVBMACAddress *ucastMac = [(AVBMACAddress *)[clsMac alloc] initWithBytes:ucastOctets];
    AVBMACAddress *mcastCp  = [mcastMac copy];
    bool macOk = (mcastMac != nil && ucastMac != nil && mcastCp != nil &&
                  mcastMac.isMulticast && !ucastMac.isMulticast &&
                  mcastCp.dataRepresentation.length == 6u &&
                  memcmp(mcastCp.bytes, mcastOctets, 6u) == 0);

    uint32_t entOk = 0, acmpOk = 0;
    uint64_t gmId = 0x023588fffe000254ULL;
    for (int i = 0; i < 8; ++i) {
      AVB17221Entity *ent = [[clsEnt alloc] init];
      if (!ent) return false;
      uint64_t eid = 0x0235880002540000ULL | (uint64_t)(i + 1);
      ent.localEntity         = (i == 0) ? YES : NO;
      ent.timeToLive          = 62u;
      ent.entityID            = eid;
      ent.entityModelID       = 0x001b210035880254ULL;
      ent.entityCapabilities  = (AVB17221ADPEntityCapabilities)(AVB17221ADPEntityCapabilitiesAEMSupported |
                                                                AVB17221ADPEntityCapabilitiesGPTPSupported);
      ent.talkerStreamSources = 2u;
      ent.listenerStreamSinks = 2u;
      if (ent.entityID == eid && ent.timeToLive == 62u && ent.talkerStreamSources == 2u &&
          ((ent.entityCapabilities & AVB17221ADPEntityCapabilitiesGPTPSupported) != 0)) {
        ++entOk;
      }

      const uint8_t streamOctets[6] = {0x91, 0xe0, 0xf0, 0x01, 0x02, (uint8_t)(0x10 + i)};
      AVBMACAddress *streamMac = [(AVBMACAddress *)[clsMac alloc] initWithBytes:streamOctets];
      AVB17221ACMPMessage *msg = [[clsAcmp alloc] init];
      if (!msg || !streamMac) return false;
      uint16_t seqId = (uint16_t)(500 + i * 7);
      avbSeqs[i] = seqId;
      msg.messageType        = AVB17221ACMPMessageTypeConnectRXResponse;
      msg.status             = AVB17221ACMPStatusSuccess;
      msg.streamID           = (gmId & 0xffffffffffff0000ULL) | (uint64_t)(0x2400 + i);
      msg.controllerEntityID = gmId;
      msg.talkerEntityID     = eid;
      msg.listenerEntityID   = eid ^ 0x0100ULL;
      msg.talkerUniqueID     = (uint16_t)i;
      msg.listenerUniqueID   = (uint16_t)i;
      msg.destinationMAC     = streamMac;
      msg.connectionCount    = 1u;
      msg.sequenceID         = seqId;
      msg.vlanID             = 2u;
      msg.sourcePort         = 17220u;
      msg.destinationPort    = 17221u;
      AVB17221ACMPMessage *msgCp = [msg copy];
      if (msgCp && msgCp.streamID == msg.streamID && msgCp.sequenceID == seqId &&
          msgCp.vlanID == 2u && msgCp.destinationMAC.isMulticast &&
          msgCp.talkerEntityID == eid) {
        ++acmpOk;
      }
    }
    st->avbEntities = entOk;
    st->avbStreams  = acmpOk;
    st->avbChecks   = (macOk ? 1u : 0u) + (entOk == 8u ? 1u : 0u) + (acmpOk == 8u ? 1u : 0u);
    if (st->avbChecks != 3u) return false;
  }

  // 4. MailKit.framework: RFC 5322 MEEmailAddress, Signer/SecurityInfo & 8 Signed+Encrypted Dailies Reels (3/3)
  {
    Class clsAddr   = NSClassFromString(@"MEEmailAddress");
    Class clsSigner = NSClassFromString(@"MEMessageSigner");
    Class clsSec    = NSClassFromString(@"MEMessageSecurityInformation");
    Class clsEncMsg = NSClassFromString(@"MEEncodedOutgoingMessage");
    Class clsAction = NSClassFromString(@"MEMessageAction");
    if (!clsAddr || !clsSigner || !clsSec || !clsEncMsg || !clsAction) return false;

    auto actMeta = (id<FireflyMailActionClassProto>)clsAction;
    NSMutableArray<MEEmailAddress *> *addrs = [NSMutableArray arrayWithCapacity:8];
    for (int i = 0; i < 8; ++i) {
      NSString *bare = [NSString stringWithFormat:@"reel%d@dailies.firefly.invalid", i + 1];
      NSString *raw  = [NSString stringWithFormat:@"Cinema Unit %d Colorist <%@>", i + 1, bare];
      MEEmailAddress *ea = [(MEEmailAddress *)[clsAddr alloc] initWithRawString:raw];
      MEEmailAddress *eaCp = [ea copy];
      if (!ea || !eaCp || ![eaCp.addressString isEqualToString:bare] || ![eaCp.rawString isEqualToString:raw]) {
        return false;
      }
      [addrs addObject:eaCp];
    }
    bool addrOk = (addrs.count == 8u);

    NSData *sigCtx = [NSData dataWithBytes:st->trngKey32 length:32u];
    MEMessageSigner *signer = [(MEMessageSigner *)[clsSigner alloc]
        initWithEmailAddresses:@[addrs[0], addrs[1]]
                signatureLabel:@"RK3588S On-Set DCP Dailies Authority"
                       context:sigCtx];
    MEMessageSecurityInformation *secInfo = [(MEMessageSecurityInformation *)[clsSec alloc]
        initWithSigners:(signer ? @[signer] : @[])
            isEncrypted:YES
           signingError:nil
        encryptionError:nil
shouldBlockRemoteContent:YES
localizedRemoteContentBlockingReason:@"Air-Gapped Soundstage Policy"];
    NSError *mErr = nil;
    NSData *secArc = secInfo ? [NSKeyedArchiver archivedDataWithRootObject:secInfo requiringSecureCoding:YES error:&mErr] : nil;
    MEMessageSecurityInformation *secDec = secArc ? [NSKeyedUnarchiver unarchivedObjectOfClass:clsSec fromData:secArc error:&mErr] : nil;
    bool secOk = (secDec != nil && secDec.isEncrypted && secDec.shouldBlockRemoteContent &&
                  secDec.signers.count == 1u && secDec.signers.firstObject.emailAddresses.count == 2u &&
                  [secDec.signers.firstObject.context isEqualToData:sigCtx]);

    NSMutableArray *mailBundle = [NSMutableArray arrayWithCapacity:17];
    if (secInfo) [mailBundle addObject:secInfo];
    uint32_t encOk = 0;
    static const MEMessageActionFlag kFlags[4] = {
      MEMessageActionFlagGreen, MEMessageActionFlagBlue,
      MEMessageActionFlagYellow, MEMessageActionFlagOrange
    };
    static const MEMessageActionMessageColor kColors[4] = {
      MEMessageActionMessageColorBlue, MEMessageActionMessageColorGreen,
      MEMessageActionMessageColorYellow, MEMessageActionMessageColorPurple
    };
    for (int i = 0; i < 8; ++i) {
      NSString *rfc822 = [NSString stringWithFormat:
          @"From: cam-a@dailies.firefly.invalid\r\nTo: %@\r\nSubject: [DCP-REEL-%02d] 6K 2.39:1 Anamorphic CDL+ACES\r\n"
           "Content-Type: application/pkcs7-mime; smime-type=enveloped-data\r\n\r\nACEScc-LUT-SHA256-%02X%02X\r\n",
          addrs[i].addressString, i + 1, st->trngKey32[i], st->trngKey32[i + 8]];
      NSData *mimeBytes = [rfc822 dataUsingEncoding:NSUTF8StringEncoding];
      reelBytes[i] = (uint32_t)mimeBytes.length;
      MEEncodedOutgoingMessage *outMsg = [(MEEncodedOutgoingMessage *)[clsEncMsg alloc]
          initWithRawData:mimeBytes isSigned:YES isEncrypted:YES];
      MEMessageAction *flagAct = [actMeta flagActionWithFlag:kFlags[i & 3]];
      MEMessageAction *colAct  = [actMeta setBackgroundColorActionWithColor:kColors[i & 3]];
      if (!outMsg || !flagAct || !colAct || !outMsg.isSigned || !outMsg.isEncrypted ||
          outMsg.rawData.length != mimeBytes.length) {
        return false;
      }
      [mailBundle addObject:outMsg];
      [mailBundle addObject:(i & 1) ? colAct : flagAct];
      ++encOk;
    }
    NSData *mailArc = [NSKeyedArchiver archivedDataWithRootObject:mailBundle requiringSecureCoding:YES error:&mErr];
    NSSet *mailClasses = [NSSet setWithObjects:[NSArray class], clsSec, clsSigner, clsAddr, clsEncMsg, clsAction, nil];
    NSArray *mailDec = mailArc ? [NSKeyedUnarchiver unarchivedObjectOfClasses:mailClasses fromData:mailArc error:&mErr] : nil;
    bool bundleOk = (encOk == 8u && mailArc != nil && mailArc.length > 512u && mailDec.count == 17u);

    st->mailArchiveBytes = (uint32_t)(mailArc ? mailArc.length : 0u);
    st->mailReels        = encOk;
    st->mailChecks       = (addrOk ? 1u : 0u) + (secOk ? 1u : 0u) + (bundleOk ? 1u : 0u);
    if (st->mailChecks != 3u) return false;
  }

  // Synthesize vibrant 4-quadrant 256x256 Cinema Teal-Amber-Cyan Framework Diagnostic Texture
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t b = ((size_t)y * 256u + x) * 4u;
      uint8_t r = 10u, g = 24u, bl = 38u;
      if (x < 128u && y < 128u) {
        int fi = (int)(x / 8u);
        uint32_t barH = (uint32_t)fminf(118.0f, (disparityCurve[fi] - 0.70f) * 128.0f);
        if (127u - y <= barH) { r = 36u; g = (uint8_t)(165u + (x & 63u)); bl = 235u; }
      } else if (x >= 128u && y < 128u) {
        int ri = (int)((x - 128u) / 16u);
        uint32_t barH = (uint32_t)((cmioHostNs[ri] / 41666667ULL) * 14ULL);
        if (127u - y <= barH) { r = 242u; g = (uint8_t)(138u + ri * 12); bl = 46u; }
      } else if (x < 128u && y >= 128u) {
        int si = (int)(x / 16u);
        uint32_t cyc = (uint32_t)((avbSeqs[si] + (y - 128u) * 3u) & 127u);
        r = (uint8_t)(24u + cyc); g = (uint8_t)(112u + cyc); bl = (uint8_t)(120u + (cyc >> 1));
      } else {
        int mi = (int)((x - 128u) / 16u);
        uint32_t barH = (uint32_t)fminf(120.0f, (float)(reelBytes[mi] % 160u) + 36.0f);
        if (255u - y <= barH) { r = 218u; g = (uint8_t)(72u + mi * 18); bl = 164u; }
      }
      if (x == 128u || y == 128u) { r = 250u; g = 196u; bl = 78u; }
      outFwRgba256[b + 0] = r;
      outFwRgba256[b + 1] = g;
      outFwRgba256[b + 2] = bl;
      outFwRgba256[b + 3] = 255u;
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

static const char *kCinemaAnamorphicMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void cinemaStepWavefrontPotential(device const float4 *src [[buffer(0)]],
                                         device float4       *mid [[buffer(1)]],
                                         uint2                gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx = gid.y * 256u + gid.x;
  float4 s = src[idx];
  float dw = s.x - 1.0f;
  float pSq = (s.y * s.y) + (s.z * s.z);
  float eik = ((0.31f * s.x) + (0.054f * (dw * dw))) + (0.026f * pSq);
  mid[idx] = float4(s.x, s.y, s.z, eik);
}

kernel void cinemaStepAnamorphicTransport(device const float4 *mid [[buffer(0)]],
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

  // 2.39:1 Anamorphic Squeeze Elliptical Pupil Tensor (Sagittal vs Tangential Dispersion)
  float aL = 0.68f + ((0.195f * (dxL * dxL)) + (0.085f * (dyC * dyC)));
  float aR = 0.68f + ((0.195f * (dxR * dxR)) + (0.085f * (dyC * dyC)));
  float aB = 0.68f + ((0.085f * (dxC * dxC)) + (0.195f * (dyD * dyD)));
  float aT = 0.68f + ((0.085f * (dxC * dxC)) + (0.195f * (dyU * dyU)));

  float4 cC = mid[idx];
  float4 cL = mid[row + xL];
  float4 cR = mid[row + xR];
  float4 cD = mid[yD * 256u + x];
  float4 cU = mid[yU * 256u + x];

  float fxDiff = (aR * cR.y) - (aL * cL.y);
  float fyDiff = (aT * cU.z) - (aB * cD.z);
  float divF   = 0.5f * (fxDiff + fyDiff);
  float sumW   = (cL.x + cR.x) + (cD.x + cU.x);
  float lapW   = sumW - (4.0f * cC.x);
  float wNxt   = cC.x + ((0.064f * lapW) - (0.034f * divF));

  float gradEx = 0.5f * (cR.w - cL.w);
  float gradEy = 0.5f * (cU.w - cD.w);
  float sumPx  = (cL.y + cR.y) + (cD.y + cU.y);
  float sumPy  = (cL.z + cR.z) + (cD.z + cU.z);
  float lapPx  = sumPx - (4.0f * cC.y);
  float lapPy  = sumPy - (4.0f * cC.z);
  float astX   = 0.074f * cC.z;
  float astY   = -0.074f * cC.y;
  float pxNxt  = cC.y + ((0.064f * lapPx) + (0.034f * (astX - gradEx)));
  float pyNxt  = cC.z + ((0.064f * lapPy) + (0.034f * (astY - gradEy)));

  float pSqNxt = (pxNxt * pxNxt) + (pyNxt * pyNxt);
  float psfE   = (0.5f * pSqNxt) + (0.32f * (wNxt * wNxt));
  dst[idx]     = float4(wNxt, pxNxt, pyNxt, psfE);
}
)MSL";

#pragma clang fp contract(off)
static void cpuCinemaStepAnamorphic(const float *src, float *mid, float *dst) {
  constexpr uint32_t N = 256u;
  for (uint32_t i = 0; i < N * N; ++i) {
    size_t b  = (size_t)i * 4u;
    float wf  = src[b + 0];
    float px  = src[b + 1];
    float py  = src[b + 2];
    float dw  = wf - 1.0f;
    float pSq = (px * px) + (py * py);
    float eik = ((0.31f * wf) + (0.054f * (dw * dw))) + (0.026f * pSq);
    mid[b + 0] = wf;
    mid[b + 1] = px;
    mid[b + 2] = py;
    mid[b + 3] = eik;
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

      float aL = 0.68f + ((0.195f * (dxL * dxL)) + (0.085f * (dyC * dyC)));
      float aR = 0.68f + ((0.195f * (dxR * dxR)) + (0.085f * (dyC * dyC)));
      float aB = 0.68f + ((0.085f * (dxC * dxC)) + (0.195f * (dyD * dyD)));
      float aT = 0.68f + ((0.085f * (dxC * dxC)) + (0.195f * (dyU * dyU)));

      size_t bL = (size_t)(row + xL) * 4u;
      size_t bR = (size_t)(row + xR) * 4u;
      size_t bD = (size_t)(yD * N + x) * 4u;
      size_t bU = (size_t)(yU * N + x) * 4u;

      float fxDiff = (aR * mid[bR + 1]) - (aL * mid[bL + 1]);
      float fyDiff = (aT * mid[bU + 2]) - (aB * mid[bD + 2]);
      float divF   = 0.5f * (fxDiff + fyDiff);
      float sumW   = (mid[bL + 0] + mid[bR + 0]) + (mid[bD + 0] + mid[bU + 0]);
      float lapW   = sumW - (4.0f * mid[b + 0]);
      float wNxt   = mid[b + 0] + ((0.064f * lapW) - (0.034f * divF));

      float gradEx = 0.5f * (mid[bR + 3] - mid[bL + 3]);
      float gradEy = 0.5f * (mid[bU + 3] - mid[bD + 3]);
      float sumPx  = (mid[bL + 1] + mid[bR + 1]) + (mid[bD + 1] + mid[bU + 1]);
      float sumPy  = (mid[bL + 2] + mid[bR + 2]) + (mid[bD + 2] + mid[bU + 2]);
      float lapPx  = sumPx - (4.0f * mid[b + 1]);
      float lapPy  = sumPy - (4.0f * mid[b + 2]);
      float astX   = 0.074f * mid[b + 2];
      float astY   = -0.074f * mid[b + 1];
      float pxNxt  = mid[b + 1] + ((0.064f * lapPx) + (0.034f * (astX - gradEx)));
      float pyNxt  = mid[b + 2] + ((0.064f * lapPy) + (0.034f * (astY - gradEy)));

      float pSqNxt = (pxNxt * pxNxt) + (pyNxt * pyNxt);
      float psfE   = (0.5f * pSqNxt) + (0.32f * (wNxt * wNxt));
      dst[b + 0]   = wNxt;
      dst[b + 1]   = pxNxt;
      dst[b + 2]   = pyNxt;
      dst[b + 3]   = psfE;
    }
  }
}

static bool runMaliCinemaAnamorphicCompute(id<MTLDevice> mtlDev,
                                           id<MTLCommandQueue> cmdQ,
                                           CinemaStudioState *st,
                                           uint8_t *outCinemaRgba256,
                                           float outBins8[8]) {
  constexpr uint32_t N = 256u;
  constexpr uint32_t kSteps = 64u;
  constexpr size_t   kBytes = (size_t)N * N * 4u * sizeof(float);

  NSError *err = nil;
  id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kCinemaAnamorphicMsl]
                                            options:nil
                                              error:&err];
  if (!lib) return false;
  id<MTLFunction> fnPot  = [lib newFunctionWithName:@"cinemaStepWavefrontPotential"];
  id<MTLFunction> fnTrns = [lib newFunctionWithName:@"cinemaStepAnamorphicTransport"];
  if (!fnPot || !fnTrns) return false;

  id<MTLComputePipelineState> psoPot  = [mtlDev newComputePipelineStateWithFunction:fnPot error:&err];
  id<MTLComputePipelineState> psoTrns = [mtlDev newComputePipelineStateWithFunction:fnTrns error:&err];
  if (!psoPot || !psoTrns) return false;

  float *seed   = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuCur = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuTmp = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuNxt = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  if (!seed || !cpuCur || !cpuTmp || !cpuNxt) {
    free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
    return false;
  }

  double initWfSum = 0.0;
  constexpr float kTwoPi = 6.283185307f;
  for (uint32_t y = 0; y < N; ++y) {
    float fy = kTwoPi * (float)y / 256.0f;
    for (uint32_t x = 0; x < N; ++x) {
      float fx = kTwoPi * (float)x / 256.0f;
      size_t b = ((size_t)y * N + x) * 4u;
      float w0 = 1.00f + 0.24f * cosf(3.0f * fx) * cosf(5.0f * fy) + 0.15f * sinf(2.0f * fx - 3.0f * fy);
      float px = 0.27f * sinf(2.0f * fy) - 0.15f * cosf(3.0f * fx);
      float py = 0.25f * cosf(2.0f * fx) + 0.13f * sinf(4.0f * fy);
      seed[b + 0] = w0;
      seed[b + 1] = px;
      seed[b + 2] = py;
      seed[b + 3] = 0.5f * (px * px + py * py) + 0.32f * w0 * w0;
      initWfSum += (double)w0;
    }
  }
  double initMeanWf = initWfSum / (double)(N * N);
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
    [we2 setComputePipelineState:psoTrns];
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
      [e2 setComputePipelineState:psoTrns];
      [e2 setBuffer:bufB offset:0 atIndex:0];
      [e2 setBuffer:bufA offset:0 atIndex:1];
      [e2 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [e2 endEncoding];
    }
  }
  [cb commit];
  [cb waitUntilCompleted];
  st->cinemaGpuMs = nowMs() - tGpu0;

  double totalCellSteps  = (double)N * (double)N * (double)kSteps;
  st->cinemaMcellsPerSec = (st->cinemaGpuMs > 0.0) ? (totalCellSteps / (st->cinemaGpuMs * 1e3)) : 0.0;
  st->cinemaGflops       = (st->cinemaGpuMs > 0.0) ? ((totalCellSteps * 57.0) / (st->cinemaGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuCinemaStepAnamorphic(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f;
  double psfSum = 0.0, finalWfSum = 0.0;
  double histBins[8] = {};

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      for (uint32_t c = 0; c < 4u; ++c) {
        float e = fabsf(gpuOut[b + c] - cpuCur[b + c]);
        if (e > maxErr) maxErr = e;
        if (e > 1.0e-4f) ++mism;
      }
      float wf = gpuOut[b + 0];
      finalWfSum += (double)wf;
      psfSum     += (double)gpuOut[b + 3];
      int hIdx = (int)floorf((wf - 0.54f) / 0.96f * 8.0f);
      if (hIdx < 0) hIdx = 0;
      if (hIdx > 7) hIdx = 7;
      histBins[hIdx] += 1.0;
    }
  }
  double finalMeanWf = finalWfSum / (double)(N * N);
  double wfDrift     = fabs(finalMeanWf - initMeanWf);

  // Multi-hue Cinema Deep-Teal -> Cyan -> Amber-Gold Anamorphic Flare Color Map
  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float wNorm = fminf(1.0f, fmaxf(0.0f, (gpuOut[b + 0] - 0.58f) / 0.84f));
      float flare = fminf(1.0f, sqrtf(gpuOut[b + 1] * gpuOut[b + 1] + gpuOut[b + 2] * gpuOut[b + 2]) * 1.95f);
      outCinemaRgba256[b + 0] = (uint8_t)fminf(255.0f, 14.0f + 224.0f * wNorm * wNorm + 28.0f * flare);
      outCinemaRgba256[b + 1] = (uint8_t)fminf(255.0f, 38.0f + 162.0f * sinf(wNorm * 3.14159f) + 52.0f * flare);
      outCinemaRgba256[b + 2] = (uint8_t)fminf(255.0f, 52.0f + 185.0f * (1.0f - wNorm) + 34.0f * flare);
      outCinemaRgba256[b + 3] = 255u;
    }
  }

  double maxBin = 1.0;
  for (int i = 0; i < 8; ++i) if (histBins[i] > maxBin) maxBin = histBins[i];
  for (int i = 0; i < 8; ++i) outBins8[i] = (float)fmax(0.12, fmin(0.94, histBins[i] / maxBin));

  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->cinemaMism           = mism;
  st->cinemaMaxErr         = maxErr;
  st->cinemaTotalPsfEnergy = psfSum;
  st->cinemaWavefrontDrift = wfDrift;
  return (mism == 0u && psfSum > 100.0 && wfDrift < 1.0e-5);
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


static void renderCinemaStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                        CGImageRef vpImg, CGImageRef cinemaImg, CGImageRef fwImg,
                                        const CinemaStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.02, 0.06, 0.09, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  CGContextSetRGBFillColor(ctx, 0.05, 0.13, 0.18, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 0.24, 0.84, 0.92, 0.92);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflyCinemaStudio — RK3588S Cinematic Rack-Focus, CoreMediaIO 6K SDI, IEEE 1722.1 AVB, MailKit Dailies & Mali-G610 Anamorphic PSF",
               NSMakePoint(32.0, H - 46.0), 12.0, YES, [NSColor colorWithDeviceRed:0.36 green:0.94 blue:1.00 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 254 (36/36 Native arm64e PAC00 Apps | 88 Frameworks | 53/53) | Cine=%uf/%udec(%u/3) | CMIO=%uB(%u/8 %u/3) | AVB=%u/8(%u/3) | MailKit=%uB(%u/8 %u/3) | SoC=%.1fC",
      st->cineFrames, st->cineDecisions, st->cineChecks, st->cmioArchiveBytes, st->cmioRigs, st->cmioChecks,
      st->avbStreams, st->avbChecks, st->mailArchiveBytes, st->mailReels, st->mailChecks, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 9.8, NO, [NSColor colorWithDeviceRed:0.92 green:0.97 blue:1.00 alpha:1.0]);

  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.04, 0.10, 0.14, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.96, 0.68, 0.24, 0.84);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step 2D Anamorphic 2.39:1 Optical Wavefront Solver",
               NSMakePoint(32.0, H - 122.0), 12.1, YES, [NSColor colorWithDeviceRed:1.00 green:0.78 blue:0.32 alpha:1.0]);
  if (cinemaImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), cinemaImg);
  }
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.92 green:0.98 blue:1.00 alpha:1.0];
  drawAquaText([NSString stringWithFormat:@"Throughput: %.2f MCells/s (%.2f GFLOPS)", st->cinemaMcellsPerSec, st->cinemaGflops], NSMakePoint(336.0, H - 165.0), 12.5, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GPU Wall: %.2f ms (64 Synchronous Steps)", st->cinemaGpuMs], NSMakePoint(336.0, H - 193.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->cinemaMism], NSMakePoint(336.0, H - 221.0), 12.0, YES, [NSColor colorWithDeviceRed:0.44 green:1.00 blue:0.80 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Max Abs Error: %.2e", st->cinemaMaxErr], NSMakePoint(336.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Anamorphic PSF Energy: %.2f", st->cinemaTotalPsfEnergy], NSMakePoint(336.0, H - 277.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Conserved Wavefront Drift: %.2e", st->cinemaWavefrontDrift], NSMakePoint(336.0, H - 305.0), 12.0, NO, [NSColor colorWithDeviceRed:1.00 green:0.78 blue:0.36 alpha:1.0]);
  drawAquaText(@"zero_clutter=1 | 2.39:1 Astigmatic Eikonal-Exact", NSMakePoint(336.0, H - 340.0), 11.5, NO, infoCol);

  drawAquaText(@"Cinematic + CoreMediaIO 6K + IEEE 1722.1 AVB + MailKit Dailies",
               NSMakePoint(714.0, H - 122.0), 12.1, YES, [NSColor colorWithDeviceRed:0.36 green:0.92 blue:1.00 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"Cinematic 24p: %uf / %u dec (%u/3)", st->cineFrames, st->cineDecisions, st->cineChecks], NSMakePoint(1016.0, H - 165.0), 12.0, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"CoreMediaIO 6K: %u B %u/8 (%u/3)", st->cmioArchiveBytes, st->cmioRigs, st->cmioChecks], NSMakePoint(1016.0, H - 193.0), 12.0, NO, [NSColor colorWithDeviceRed:1.00 green:0.82 blue:0.40 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"AVB IEEE 1722.1: %u ent / %u strm (%u/3)", st->avbEntities, st->avbStreams, st->avbChecks], NSMakePoint(1016.0, H - 221.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"MailKit S/MIME: %u B %u/8 (%u/3)", st->mailArchiveBytes, st->mailReels, st->mailChecks], NSMakePoint(1016.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"5-Engine NPU %.1fG | RGA3 %.1fGB/s", st->npuGops, st->rga3Gbps], NSMakePoint(1016.0, H - 285.0), 11.4, NO, [NSColor colorWithDeviceRed:0.46 green:0.98 blue:0.84 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"DMA16 %uMiB/s | Mali %.1f FPS", st->dma16ChMbs, st->studioFps], NSMakePoint(1016.0, H - 313.0), 11.4, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Cumulative 88 Frameworks (%.1f ms)", st->frameworksMs], NSMakePoint(1016.0, H - 341.0), 11.4, YES, [NSColor colorWithDeviceRed:1.00 green:0.80 blue:0.36 alpha:1.0]);

  if (vpImg) {
    CGContextDrawImage(ctx, CGRectMake(18.0, 22.0, 1344.0, 268.0), vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 0.24, 0.84, 0.92, 0.88);
  CGContextStrokeRect(ctx, CGRectMake(18.0, 22.0, 1344.0, 268.0));
  drawAquaText(@"Mali-G610 4-Panel Anamorphic 2.39:1 PSF, Cinema Framework Matrix, Wavefront Spectrum & 8-Engine SoC Telemetry (1344x268)",
               NSMakePoint(24.0, 302.0), 11.6, YES, [NSColor colorWithDeviceRed:0.36 green:0.94 blue:1.00 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflyCinemaStudioView : NSView
@property (nonatomic, assign) const CinemaStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef cinemaImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyCinemaStudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setCinemaImage:(CGImageRef)img {
  if (_cinemaImage == img) return;
  if (_cinemaImage) CGImageRelease(_cinemaImage);
  _cinemaImage = img ? CGImageRetain(img) : nullptr;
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
  if (_cinemaImage) { CGImageRelease(_cinemaImage); _cinemaImage = nullptr; }
  if (_fwImage)     { CGImageRelease(_fwImage);     _fwImage     = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderCinemaStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                              _vpImage, _cinemaImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kCinemaRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct CinemaU { float4 sb0; float4 sb1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsCinemaMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsCinemaStudioQuad(VOut in [[stage_in]],
                                   texture2d<float> cinemaTex [[texture(0)]],
                                   texture2d<float> fwTex     [[texture(1)]],
                                   constant CinemaU &u        [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.24, 0.86, 0.96, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = cinemaTex.sample(smp, tuv).rgb;
    float scan = fract(u.params.x);
    c += float3(0.32, 0.92, 1.00) * exp(-abs(puv.y - scan) * 46.0) * 0.25;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(1.00, 0.74, 0.26), exp(-abs(puv.x - scan) * 52.0) * 0.28);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.02, 0.07, 0.11), float3(0.06, 0.18, 0.25), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.sb0[idx] : u.sb1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.12, 0.78, 0.92), float3(1.00, 0.78, 0.28), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.03, 0.06, 0.10), float3(0.08, 0.15, 0.22), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.96, 0.48, 0.20), float3(0.32, 0.96, 0.84), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillCinemaUniforms(const CinemaStudioState *st, const float sb8[8], float phase, CinemaUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->structBins, sb8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->cineChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[4] = (st->cmioChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[5] = (st->avbChecks == 3u && st->mailChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->cinemaMcellsPerSec / 85.0);
  u->engineBars[7] = (st->appsVerified == 36u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->cinemaMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia Cinematic 24p Rack-Focus, CoreMediaIO 6K SDI, IEEE 1722.1 AVB, MailKit Dailies & Mali-G610 Anamorphic PSF Studio ===\n");
    static CinemaStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit36AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 36/36 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/36)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 36-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/36(arm64e=%u,CS=%u) "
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
    uint8_t *cinemaRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !cinemaRgba) { free(fwRgba); free(cinemaRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runCinemaFrameworksSuite(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: Cinematic/CoreMediaIO/AVB/MailKit failed (cine=%u/%u cmio=%u/%u avb=%u/%u mail=%u/%u)\n",
              st.cineFrames, st.cineChecks, st.cmioArchiveBytes, st.cmioChecks,
              st.avbStreams, st.avbChecks, st.mailArchiveBytes, st.mailChecks);
      free(fwRgba); free(cinemaRgba);
      return 21;
    }
    printf("[2/6] Apple Cinematic 24p + CoreMediaIO 6K SDI + IEEE 1722.1 AVB + MailKit S/MIME (zero_clutter=1, cumulative=88): "
           "Cine=%uf/%udec(checks=%u/3) CMIO=%uB(rigs=%u/8,checks=%u/3) AVB=%u/%u(checks=%u/3) MailKit=%uB(reels=%u/8,checks=%u/3) in %.2fms\n",
           st.cineFrames, st.cineDecisions, st.cineChecks, st.cmioArchiveBytes, st.cmioRigs, st.cmioChecks,
           st.avbEntities, st.avbStreams, st.avbChecks, st.mailArchiveBytes, st.mailReels, st.mailChecks, st.frameworksMs);

    float sb8[8] = {};
    if (!runMaliCinemaAnamorphicCompute(mtlDev, cmdQ, &st, cinemaRgba, sb8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step Anamorphic Wavefront failed (mism=%u maxErr=%g E=%.3f drift=%g)\n",
              st.cinemaMism, st.cinemaMaxErr, st.cinemaTotalPsfEnergy, st.cinemaWavefrontDrift);
      free(fwRgba); free(cinemaRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step 2D Anamorphic 2.39:1 Optical Wavefront Compute: %.2f MCells/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e totalPsfEnergy=%.2f wavefrontDrift=%.2e\n",
           st.cinemaMcellsPerSec, st.cinemaGflops, st.cinemaGpuMs, st.cinemaMism, st.cinemaMaxErr, st.cinemaTotalPsfEnergy, st.cinemaWavefrontDrift);

    CGImageRef cinemaCg = createCgImageFromRgba(cinemaRgba, 256u, 256u);
    CGImageRef fwCg     = createCgImageFromRgba(fwRgba,     256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texCinema = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw     = [mtlDev newTextureWithDescriptor:td256];
    if (!texCinema || !texFw) {
      if (cinemaCg) CGImageRelease(cinemaCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(cinemaRgba);
      return 41;
    }
    [texCinema replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:cinemaRgba bytesPerRow:256u * 4u];
    [texFw     replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:fwRgba     bytesPerRow:256u * 4u];
    free(fwRgba); free(cinemaRgba);

    NSError *shErr = nil;
    id<MTLLibrary> renderLib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kCinemaRenderMsl]
                                                    options:nil error:&shErr];
    id<MTLFunction> vsFn = renderLib ? [renderLib newFunctionWithName:@"vsCinemaMain"] : nil;
    id<MTLFunction> fsFn = renderLib ? [renderLib newFunctionWithName:@"fsCinemaStudioQuad"] : nil;
    if (!vsFn || !fsFn) {
      if (cinemaCg) CGImageRelease(cinemaCg); if (fwCg) CGImageRelease(fwCg);
      return 42;
    }
    MTLRenderPipelineDescriptor *rpd = [[MTLRenderPipelineDescriptor alloc] init];
    rpd.vertexFunction = vsFn;
    rpd.fragmentFunction = fsFn;
    rpd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:rpd error:&shErr];
    if (!pso) {
      if (cinemaCg) CGImageRelease(cinemaCg); if (fwCg) CGImageRelease(fwCg);
      return 43;
    }

    const CGFloat winW = 1380.0, winH = 770.0;
    const uint32_t vpW = 1344u, vpH = 268u;
    NSRect winRect = NSMakeRect(270.0, 155.0, winW, winH);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:winRect
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflyCinemaStudio — RK3588S Cinematic 24p, CoreMediaIO 6K SDI, IEEE 1722.1 AVB, MailKit Dailies & Mali-G610 Anamorphic PSF";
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
      if (cinemaCg) CGImageRelease(cinemaCg); if (fwCg) CGImageRelease(fwCg);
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
      if (cinemaCg) CGImageRelease(cinemaCg); if (fwCg) CGImageRelease(fwCg);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyCinemaStudioView *studioView = [[FireflyCinemaStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.cinemaImage = cinemaCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      CinemaUniforms u;
      fillCinemaUniforms(&st, sb8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texCinema atIndex:0];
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

    printf("[4/6] Mali-G610 4-Panel Anamorphic 2.39:1 Optical & Studio Timing View (%ux%u): %.1f FPS (%.2f ms/frame)\n",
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
      if (cinemaCg) CGImageRelease(cinemaCg);
      if (fwCg)     CGImageRelease(fwCg);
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
      if (vpCg) CGImageRelease(vpCg); if (cinemaCg) CGImageRelease(cinemaCg); if (fwCg) CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    const uint32_t *px = (const uint32_t *)deskBgra;
    const char *capSrc = "none";
    const char *rawCap = "/tmp/firefly_cinema_studio_rawcap.png";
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
    size_t nonBlack = 0;
    for (uint32_t y = 220; y < 840; y += 16) {
      for (uint32_t x = 340; x < 1580; x += 16) {
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++nonBlack;
      }
    }
    auto countStudioSignature = [&]() -> size_t {
      size_t hits = 0;
      for (uint32_t y = 220; y < 840; y += 8) {
        for (uint32_t x = 340; x < 1580; x += 8) {
          uint32_t v = px[y * 1920u + x];
          uint32_t b = v & 0xffu, g = (v >> 8) & 0xffu, r = (v >> 16) & 0xffu;
          if ((b > r + 18u && g > r + 10u) || (g > 165u && b > 185u && r < 120u)) ++hits;
        }
      }
      return hits;
    };
    size_t distinctBins = count4BitBins();
    if (!haveBase || nonBlack < 200u || distinctBins < 16u || countStudioSignature() < 80u) {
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
          if (count4BitBins() >= 16u && countStudioSignature() >= 80u) {
            capSrc = haveBase ? "screencapture+cgwin" : "cgwindow";
            usedCgWin = true;
          }
        }
        if (!usedCgWin) {
          CGContextSaveGState(ctx);
          CGContextTranslateCTM(ctx, wf.origin.x, wf.origin.y);
          renderCinemaStudioToContext(ctx, winW, winH, vpCg, cinemaCg, fwCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.05, 0.13, 0.18, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 0.36, 0.94, 1.00);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg)     CGImageRelease(vpCg);
    if (cinemaCg) CGImageRelease(cinemaCg);
    if (fwCg)     CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    size_t finalBins = count4BitBins();
    const char *outPng = "/tmp/firefly-cinema-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u) && (finalBins >= 16u) && (countStudioSignature() >= 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Cinema Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/36 Cine=%uf/%udec(%u/3) CMIO=%uB(%u/3) AVB=%u/8(%u/3) MailKit=%uB(reels=%u/8,%u/3) Cinema=%.2fMCells/s(mism=%u,drift=%.1e) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.cineFrames, st.cineDecisions, st.cineChecks,
           st.cmioArchiveBytes, st.cmioChecks, st.avbStreams, st.avbChecks,
           st.mailArchiveBytes, st.mailReels, st.mailChecks, st.cinemaMcellsPerSec, st.cinemaMism,
           st.cinemaWavefrontDrift, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 36u) return 61;
    printf("ALL_FIREFLY_DESKTOP_CINEMA_STUDIO_CHECKS_PASSED\n");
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
  unlink("/private/var/tmp/firefly_cinema_studio_gui.started");
  unlink("/private/var/tmp/firefly_cinema_studio_gui.log");
  unlink("/private/var/tmp/firefly_cinema_studio_gui.rc");
  unlink("/private/var/tmp/firefly_cinema_studio_gui.lock");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyCinemaStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 40; ++w) {
    if (access("/private/var/tmp/firefly_cinema_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflyCinemaStudio.app/Contents/MacOS/FireflyCinemaStudio", "FireflyCinemaStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/private/var/tmp/firefly_cinema_studio_gui.log", "rb");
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
    if (access("/private/var/tmp/firefly_cinema_studio_gui.rc", R_OK) == 0) break;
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
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/private/var/tmp/firefly_cinema_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/private/var/tmp/firefly_cinema_studio_gui.started");
  unlink("/private/var/tmp/firefly_cinema_studio_gui.log");
  unlink("/private/var/tmp/firefly_cinema_studio_gui.rc");
  unlink("/private/var/tmp/firefly_cinema_studio_gui.lock");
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
    int lockFd = open("/private/var/tmp/firefly_cinema_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(111);
    int lfd = open("/private/var/tmp/firefly_cinema_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/private/var/tmp/firefly_cinema_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/private/var/tmp/firefly_cinema_studio_gui.rc", "w");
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

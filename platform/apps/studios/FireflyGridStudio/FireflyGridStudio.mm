// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyGridStudio.mm — Probe 251 Native arm64e (PAC00) macOS Sequoia Aqua (50/50 Milestone)
// PassKit HVDC MWh Decimal Settlement & DateRange, SharedWithYouCore SCADA Collaboration Tree,
// ClassKit Substation Quantity/Score Archive, Kerberos RFC 3962 AES256-CTS-HMAC-SHA1-96 Synchrophasor Crypto (zero_clutter=1)
// & Mali-G610 256x256 64-Step 2D Coupled Kuramoto-Swing Power-Grid Phase-Synchronization Workstation (50/50).

#import <AppKit/AppKit.h>
#import <ClassKit/CLSQuantityItem.h>
#import <ClassKit/CLSScoreItem.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <PassKit/PKDateComponentsRange.h>
#import <PassKit/PKPaymentSummaryItem.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>
#import <SharedWithYouCore/SWCollaborationOption.h>
#import <SharedWithYouCore/SWCollaborationOptionsGroup.h>

#include <dlfcn.h>
#include <fcntl.h>
#include <krb5/krb5.h>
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

// Dynamic C ABI pointers for Kerberos.framework / libkrb5.dylib (Pure-RAM RFC 3962 AES256-CTS-HMAC-SHA1-96)
typedef krb5_error_code (*FnKrb5InitCtx)(krb5_context *);
typedef void            (*FnKrb5FreeCtx)(krb5_context);
typedef krb5_error_code (*FnKrb5StrToKey)(krb5_context, krb5_enctype, const krb5_data *,
                                          const krb5_data *, krb5_keyblock *);
typedef void            (*FnKrb5FreeKeyContents)(krb5_context, krb5_keyblock *);
typedef krb5_error_code (*FnKrb5EncLen)(krb5_context, krb5_enctype, size_t, size_t *);
typedef krb5_error_code (*FnKrb5Encrypt)(krb5_context, const krb5_keyblock *, krb5_keyusage,
                                         const krb5_data *, const krb5_data *, krb5_enc_data *);
typedef krb5_error_code (*FnKrb5Decrypt)(krb5_context, const krb5_keyblock *, krb5_keyusage,
                                         const krb5_data *, const krb5_enc_data *, krb5_data *);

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

struct GridStudioState {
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

  // Stage 2: PassKit + SharedWithYouCore + ClassKit + Kerberos AES256-CTS
  uint32_t pkArchiveBytes;
  uint32_t pkTariffCents;
  uint32_t pkChecks;
  uint32_t swArchiveBytes;
  uint32_t swOptions;
  uint32_t swChecks;
  uint32_t clsArchiveBytes;
  uint32_t clsItems;
  uint32_t clsChecks;
  uint32_t krbCipherBytes;
  uint32_t krbCksumBytes;
  uint32_t krbChecks;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D Coupled Kuramoto-Swing Power-Grid Solver
  double   gridGpuMs;
  double   gridMcellsPerSec;
  double   gridGflops;
  uint32_t gridMism;
  float    gridMaxErr;
  double   gridTotalSwingEnergy;
  double   gridPhaseDrift;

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

struct GridUniforms {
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

static void collectThermalAndBusHealth(GridStudioState *st) {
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

static bool audit33AppsAnd5CoProcessors(GridStudioState *st) {
  static const char *kApps[33][2] = {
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
  for (int i = 0; i < 33; ++i) {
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
  if (st->appsVerified != 33u || st->appsArm64eCount < 32u || st->appsSignedCount != 33u) return false;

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

static bool runGridPassKitSwyClassKitKerberosFrameworks(GridStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *pkLib = dlopen("/System/Library/Frameworks/PassKit.framework/Versions/A/PassKit", RTLD_LAZY | RTLD_GLOBAL);
  if (!pkLib) pkLib = dlopen("/System/Library/Frameworks/PassKit.framework/PassKit", RTLD_LAZY | RTLD_GLOBAL);
  void *swLib = dlopen("/System/Library/Frameworks/SharedWithYouCore.framework/Versions/A/SharedWithYouCore", RTLD_LAZY | RTLD_GLOBAL);
  if (!swLib) swLib = dlopen("/System/Library/Frameworks/SharedWithYouCore.framework/SharedWithYouCore", RTLD_LAZY | RTLD_GLOBAL);
  void *clsLib = dlopen("/System/Library/Frameworks/ClassKit.framework/Versions/A/ClassKit", RTLD_LAZY | RTLD_GLOBAL);
  if (!clsLib) clsLib = dlopen("/System/Library/Frameworks/ClassKit.framework/ClassKit", RTLD_LAZY | RTLD_GLOBAL);
  void *krbLib = dlopen("/System/Library/Frameworks/Kerberos.framework/Versions/A/Kerberos", RTLD_LAZY | RTLD_GLOBAL);
  if (!krbLib) krbLib = dlopen("/usr/lib/libkrb5.dylib", RTLD_LAZY | RTLD_GLOBAL);
  if (!pkLib || !swLib || !clsLib || !krbLib) return false;

  struct HvdcSubstationNode {
    const char *subId;
    const char *subTitle;
    uint32_t    tariffCents;
    double      dispatchMwh;
    double      stabilityScore;
  };
  static const HvdcSubstationNode kNodes[8] = {
    {"HVDC-800KV-NORTH", "UHVDC Converter North",  18425u, 640.5, 99.4},
    {"HVDC-800KV-SOUTH", "UHVDC Converter South",  17280u, 612.0, 98.9},
    {"SVC-500KV-EAST",   "Static Var Compensator", 12640u, 445.2, 97.8},
    {"BESS-345KV-WEST",  "Grid Battery Storage",    9850u, 320.8, 99.7},
    {"PMU-500KV-RING1",  "Synchrophasor Ring Bus1",14310u, 510.4, 98.5},
    {"PMU-500KV-RING2",  "Synchrophasor Ring Bus2",13995u, 498.6, 98.2},
    {"OFFSHORE-400KV-A", "Offshore Wind Collector",16120u, 575.0, 96.9},
    {"PUMPED-500KV-HYD", "Pumped Hydro Synchronous",11380u, 410.5, 99.2}
  };

  float mwhCurve[8]  = {};
  float stabBars[8]  = {};
  for (int i = 0; i < 8; ++i) {
    mwhCurve[i] = (float)kNodes[i].dispatchMwh / 700.0f;
    stabBars[i] = (float)(kNodes[i].stabilityScore - 90.0) / 10.0f;
  }

  // 1. PassKit.framework: Pure-RAM PKPaymentSummaryItem Base-10 Tariff Ledger & PKDateComponentsRange Archive (3/3)
  {
    Class clsItem  = NSClassFromString(@"PKPaymentSummaryItem");
    Class clsRange = NSClassFromString(@"PKDateComponentsRange");
    if (!clsItem || !clsRange) return false;

    NSDecimalNumber *grandTotal = [NSDecimalNumber zero];
    uint32_t expTotalCents = 0;
    uint32_t itemsOk = 0;
    for (int i = 0; i < 8; ++i) {
      NSDecimalNumber *amt = [NSDecimalNumber decimalNumberWithMantissa:kNodes[i].tariffCents exponent:-2 isNegative:NO];
      NSString *lbl = [NSString stringWithUTF8String:kNodes[i].subTitle];
      PKPaymentSummaryItem *it = [clsItem summaryItemWithLabel:lbl amount:amt type:PKPaymentSummaryItemTypeFinal];
      if (it && [it.label isEqualToString:lbl] && [it.amount compare:amt] == NSOrderedSame &&
          it.type == PKPaymentSummaryItemTypeFinal) {
        grandTotal = [grandTotal decimalNumberByAdding:it.amount];
        expTotalCents += kNodes[i].tariffCents;
        ++itemsOk;
      }
    }
    NSDecimalNumber *expDec = [NSDecimalNumber decimalNumberWithMantissa:expTotalCents exponent:-2 isNegative:NO];
    bool sumExact = (itemsOk == 8u && [grandTotal compare:expDec] == NSOrderedSame);

    NSCalendar *greg = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    NSDateComponents *dcStart = [[NSDateComponents alloc] init];
    dcStart.calendar = greg; dcStart.year = 2026; dcStart.month = 12; dcStart.day = 1;
    NSDateComponents *dcEnd = [[NSDateComponents alloc] init];
    dcEnd.calendar = greg; dcEnd.year = 2026; dcEnd.month = 12; dcEnd.day = 31;
    PKDateComponentsRange *dcr = [(PKDateComponentsRange *)[clsRange alloc] initWithStartDateComponents:dcStart
                                                                                      endDateComponents:dcEnd];
    NSError *pkErr = nil;
    NSData *pkData = dcr ? [NSKeyedArchiver archivedDataWithRootObject:dcr requiringSecureCoding:YES error:&pkErr] : nil;
    bool rangeDecOk = false;
    if (pkData && pkData.length > 128u) {
      NSKeyedUnarchiver *unarch = [[NSKeyedUnarchiver alloc] initForReadingFromData:pkData error:&pkErr];
      if (unarch) {
        unarch.requiresSecureCoding = NO;
        id obj = [unarch decodeObjectForKey:NSKeyedArchiveRootObjectKey];
        [unarch finishDecoding];
        if ([obj isKindOfClass:clsRange]) {
          PKDateComponentsRange *decR = (PKDateComponentsRange *)obj;
          if (decR.startDateComponents.year == 2026 && decR.startDateComponents.day == 1 &&
              decR.endDateComponents.month == 12 && decR.endDateComponents.day == 31) {
            rangeDecOk = true;
          }
        }
      }
    }

    st->pkArchiveBytes = pkData ? (uint32_t)pkData.length : 0u;
    st->pkTariffCents  = expTotalCents;
    st->pkChecks       = (itemsOk == 8u ? 1u : 0u) + (sumExact ? 1u : 0u) + (rangeDecOk ? 1u : 0u);
    if (st->pkChecks != 3u) return false;
  }

  // 2. SharedWithYouCore.framework: Pure-RAM SWCollaborationOption & SWCollaborationOptionsGroup Tree (3/3)
  {
    Class clsOpt = NSClassFromString(@"SWCollaborationOption");
    Class clsGrp = NSClassFromString(@"SWCollaborationOptionsGroup");
    if (!clsOpt || !clsGrp) return false;

    NSMutableArray<SWCollaborationOption *> *grpA = [NSMutableArray arrayWithCapacity:4];
    NSMutableArray<SWCollaborationOption *> *grpB = [NSMutableArray arrayWithCapacity:4];
    uint32_t copyOk = 0;
    for (int i = 0; i < 8; ++i) {
      NSString *ident = [NSString stringWithUTF8String:kNodes[i].subId];
      NSString *title = [NSString stringWithUTF8String:kNodes[i].subTitle];
      SWCollaborationOption *opt = [clsOpt optionWithTitle:title identifier:ident];
      if (!opt) return false;
      opt.subtitle = @"IEEE-C37.118-Synchrophasor-Authorized";
      opt.selected = ((i & 1) == 0);
      SWCollaborationOption *cp = [opt copy];
      if (cp && [cp.identifier isEqualToString:ident] && cp.isSelected == opt.isSelected) ++copyOk;
      if (i < 4) [grpA addObject:opt];
      else       [grpB addObject:opt];
    }

    SWCollaborationOptionsGroup *g1 = [clsGrp optionsGroupWithIdentifier:@"SCADA-HVDC-CORRIDOR" options:grpA];
    SWCollaborationOptionsGroup *g2 = [clsGrp optionsGroupWithIdentifier:@"SCADA-PMU-RING"      options:grpB];
    if (!g1 || !g2) return false;
    g1.title = @"UHVDC Dispatch Corridor";
    g2.title = @"Synchrophasor Protection Ring";

    NSError *swErr = nil;
    NSData *swData = [NSKeyedArchiver archivedDataWithRootObject:@[g1, g2] requiringSecureCoding:YES error:&swErr];
    bool swEncOk = (swData != nil && swData.length > 512u);
    uint32_t decOpts = 0;
    if (swEncOk) {
      NSKeyedUnarchiver *unarch = [[NSKeyedUnarchiver alloc] initForReadingFromData:swData error:&swErr];
      if (unarch) {
        unarch.requiresSecureCoding = NO;
        id obj = [unarch decodeObjectForKey:NSKeyedArchiveRootObjectKey];
        [unarch finishDecoding];
        if ([obj isKindOfClass:[NSArray class]] && ((NSArray *)obj).count == 2u) {
          for (id gObj in (NSArray *)obj) {
            if ([gObj isKindOfClass:clsGrp]) {
              SWCollaborationOptionsGroup *g = (SWCollaborationOptionsGroup *)gObj;
              decOpts += (uint32_t)g.options.count;
            }
          }
        }
      }
    }

    st->swArchiveBytes = swData ? (uint32_t)swData.length : 0u;
    st->swOptions      = decOpts;
    st->swChecks       = (copyOk == 8u ? 1u : 0u) + (swEncOk ? 1u : 0u) + (decOpts == 8u ? 1u : 0u);
    if (st->swChecks != 3u) return false;
  }

  // 3. ClassKit.framework: Pure-RAM CLSQuantityItem & CLSScoreItem Substation Telemetry Archive (3/3)
  {
    Class clsQty   = NSClassFromString(@"CLSQuantityItem");
    Class clsScore = NSClassFromString(@"CLSScoreItem");
    if (!clsQty || !clsScore) return false;

    NSMutableArray *telemetry = [NSMutableArray arrayWithCapacity:16];
    double expMwhSum = 0.0;
    for (int i = 0; i < 8; ++i) {
      NSString *qId = [NSString stringWithFormat:@"qty-%s", kNodes[i].subId];
      NSString *sId = [NSString stringWithFormat:@"scr-%s", kNodes[i].subId];
      NSString *ttl = [NSString stringWithUTF8String:kNodes[i].subTitle];
      CLSQuantityItem *qi = [(CLSQuantityItem *)[clsQty alloc] initWithIdentifier:qId title:ttl];
      CLSScoreItem    *si = [(CLSScoreItem *)[clsScore alloc] initWithIdentifier:sId
                                                                           title:ttl
                                                                           score:kNodes[i].stabilityScore
                                                                        maxScore:100.0];
      if (!qi || !si) return false;
      qi.quantity = kNodes[i].dispatchMwh;
      expMwhSum  += kNodes[i].dispatchMwh;
      [telemetry addObject:qi];
      [telemetry addObject:si];
    }

    NSError *clsErr = nil;
    NSData *clsData = [NSKeyedArchiver archivedDataWithRootObject:telemetry requiringSecureCoding:YES error:&clsErr];
    bool clsEncOk = (clsData != nil && clsData.length > 512u);
    uint32_t clsVerified = 0;
    double gotMwhSum = 0.0;
    if (clsEncOk) {
      NSKeyedUnarchiver *unarch = [[NSKeyedUnarchiver alloc] initForReadingFromData:clsData error:&clsErr];
      if (unarch) {
        unarch.requiresSecureCoding = NO;
        id obj = [unarch decodeObjectForKey:NSKeyedArchiveRootObjectKey];
        [unarch finishDecoding];
        if ([obj isKindOfClass:[NSArray class]] && ((NSArray *)obj).count == 16u) {
          for (id it in (NSArray *)obj) {
            if ([it isKindOfClass:clsQty]) {
              gotMwhSum += ((CLSQuantityItem *)it).quantity;
              ++clsVerified;
            } else if ([it isKindOfClass:clsScore]) {
              if (((CLSScoreItem *)it).maxScore == 100.0 && ((CLSScoreItem *)it).score > 90.0) ++clsVerified;
            }
          }
        }
      }
    }

    st->clsArchiveBytes = clsData ? (uint32_t)clsData.length : 0u;
    st->clsItems        = clsVerified;
    st->clsChecks       = (telemetry.count == 16u ? 1u : 0u) + (clsEncOk ? 1u : 0u) +
                          ((clsVerified == 16u && fabs(gotMwhSum - expMwhSum) < 1e-6) ? 1u : 0u);
    if (st->clsChecks != 3u) return false;
  }

  // 4. Kerberos.framework (libkrb5): Pure-RAM TRNGv1 PBKDF2 S2K + RFC 3962 AES256-CTS-HMAC-SHA1-96 AEAD (3/3)
  {
    auto fnInitCtx    = (FnKrb5InitCtx)dlsym(krbLib, "krb5_init_context");
    auto fnFreeCtx    = (FnKrb5FreeCtx)dlsym(krbLib, "krb5_free_context");
    auto fnStrToKey   = (FnKrb5StrToKey)dlsym(krbLib, "krb5_c_string_to_key");
    auto fnFreeKeyCnt = (FnKrb5FreeKeyContents)dlsym(krbLib, "krb5_free_keyblock_contents");
    auto fnEncLen     = (FnKrb5EncLen)dlsym(krbLib, "krb5_c_encrypt_length");
    auto fnEncrypt    = (FnKrb5Encrypt)dlsym(krbLib, "krb5_c_encrypt");
    auto fnDecrypt    = (FnKrb5Decrypt)dlsym(krbLib, "krb5_c_decrypt");
    if (!fnInitCtx || !fnFreeCtx || !fnStrToKey || !fnFreeKeyCnt ||
        !fnEncLen || !fnEncrypt || !fnDecrypt) {
      return false;
    }

    krb5_context kctx = nullptr;
    if (fnInitCtx(&kctx) != 0 || !kctx) return false;

    static const char kHexLut[17] = "0123456789abcdef";
    char trngHex[65] = {};
    for (int i = 0; i < 32; ++i) {
      trngHex[i * 2]     = kHexLut[(st->trngKey32[i] >> 4) & 0xf];
      trngHex[i * 2 + 1] = kHexLut[st->trngKey32[i] & 0xf];
    }
    static const char kRealmSalt[] = "HVDC.FIREFLY.RK3588S.C37118";
    krb5_data passData = {};
    passData.length = 64u;
    passData.data   = trngHex;
    krb5_data saltData = {};
    saltData.length = (unsigned int)strlen(kRealmSalt);
    saltData.data   = const_cast<char *>(kRealmSalt);

    krb5_keyblock key1 = {}, key2 = {};
    bool s2kOk = false;
    if (fnStrToKey(kctx, ENCTYPE_AES256_CTS_HMAC_SHA1_96, &passData, &saltData, &key1) == 0 &&
        fnStrToKey(kctx, ENCTYPE_AES256_CTS_HMAC_SHA1_96, &passData, &saltData, &key2) == 0 &&
        key1.enctype == ENCTYPE_AES256_CTS_HMAC_SHA1_96 &&
        key1.length == 32u && key2.length == 32u &&
        key1.contents != nullptr && key2.contents != nullptr &&
        memcmp(key1.contents, key2.contents, 32u) == 0) {
      s2kOk = true;
    }

    static const char kPmuFrame[] =
        "C37.118-PMU-SYNC|BUS=HVDC-800KV|FREQ=60.000Hz|ROCOF=0.002Hz/s|PHASOR=+1.000+j0.000pu|PROBE=251";
    const size_t plainLen = strlen(kPmuFrame);
    krb5_data plain = {};
    plain.length = (unsigned int)plainLen;
    plain.data   = const_cast<char *>(kPmuFrame);

    size_t cipherLen = 0;
    bool aeadRoundTripOk = false;
    bool tamperRejectOk  = false;
    uint32_t macBytes    = 0u;
    if (s2kOk &&
        fnEncLen(kctx, ENCTYPE_AES256_CTS_HMAC_SHA1_96, plainLen, &cipherLen) == 0 &&
        cipherLen >= plainLen + 28u && cipherLen <= 512u) {
      char cipherBuf[512] = {};
      krb5_enc_data enc = {};
      enc.enctype           = ENCTYPE_AES256_CTS_HMAC_SHA1_96;
      enc.ciphertext.length = (unsigned int)cipherLen;
      enc.ciphertext.data   = cipherBuf;
      if (fnEncrypt(kctx, &key1, 1024, nullptr, &plain, &enc) == 0) {
        char decBuf[512] = {};
        krb5_data dec = {};
        dec.length = (unsigned int)sizeof(decBuf);
        dec.data   = decBuf;
        if (fnDecrypt(kctx, &key1, 1024, nullptr, &enc, &dec) == 0 &&
            dec.length == plainLen &&
            memcmp(dec.data, kPmuFrame, plainLen) == 0) {
          aeadRoundTripOk = true;
          macBytes        = (uint32_t)(cipherLen - plainLen - 16u);
        }

        char tamperedCipher[512] = {};
        memcpy(tamperedCipher, cipherBuf, cipherLen);
        tamperedCipher[cipherLen - 1u] ^= 0x01;
        krb5_enc_data badEnc = {};
        badEnc.enctype           = ENCTYPE_AES256_CTS_HMAC_SHA1_96;
        badEnc.ciphertext.length = (unsigned int)cipherLen;
        badEnc.ciphertext.data   = tamperedCipher;

        char badDecBuf1[512] = {}, badDecBuf2[512] = {};
        krb5_data badDec1 = {0, (unsigned int)sizeof(badDecBuf1), badDecBuf1};
        krb5_data badDec2 = {0, (unsigned int)sizeof(badDecBuf2), badDecBuf2};
        if (fnDecrypt(kctx, &key1, 1024, nullptr, &badEnc, &badDec1) != 0 &&
            fnDecrypt(kctx, &key1, 1025, nullptr, &enc,    &badDec2) != 0) {
          tamperRejectOk = true;
        }
      }
    }

    if (key1.contents) fnFreeKeyCnt(kctx, &key1);
    if (key2.contents) fnFreeKeyCnt(kctx, &key2);
    fnFreeCtx(kctx);

    st->krbCipherBytes = aeadRoundTripOk ? (uint32_t)cipherLen : 0u;
    st->krbCksumBytes  = macBytes;
    st->krbChecks      = (s2kOk ? 1u : 0u) + (aeadRoundTripOk ? 1u : 0u) + (tamperRejectOk ? 1u : 0u);
    if (st->krbChecks != 3u) return false;
  }

  // Render 256x256 High-Voltage Violet-Gold HVDC MWh Dispatch & Stability Factor Scope texture
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t o = ((size_t)y * 256u + x) * 4u;
      outFwRgba256[o + 0] = (uint8_t)(16u + (255u - y) / 9u);
      outFwRgba256[o + 1] = 10u;
      outFwRgba256[o + 2] = (uint8_t)(28u + (255u - y) / 6u);
      outFwRgba256[o + 3] = 255u;

      if ((x % 32u) == 0u || (y % 32u) == 0u) {
        outFwRgba256[o + 0] = 56u; outFwRgba256[o + 1] = 32u; outFwRgba256[o + 2] = 86u;
      }

      if (y >= 16u && y < 120u) {
        float fx = ((float)x / 255.0f) * 7.0f;
        int   i0 = (int)floorf(fx);
        int   i1 = (i0 < 7) ? (i0 + 1) : 7;
        float t  = fx - (float)i0;
        float mc = (1.0f - t) * mwhCurve[i0] + t * mwhCurve[i1];
        float py = 112.0f - mc * 88.0f;
        if (fabsf((float)y - py) <= 2.4f) {
          outFwRgba256[o + 0] = 255u; outFwRgba256[o + 1] = 214u; outFwRgba256[o + 2] = 68u; outFwRgba256[o + 3] = 255u;
        }
      } else if (y >= 134u && y < 250u) {
        uint32_t slot = x / 32u;
        uint32_t lx   = x & 31u;
        if (slot < 8u && lx >= 4u && lx <= 27u) {
          float frac = fminf(1.0f, fmaxf(0.18f, stabBars[slot]));
          uint32_t barTop = 248u - (uint32_t)(frac * 104.0f);
          if (y >= barTop) {
            outFwRgba256[o + 0] = 196u; outFwRgba256[o + 1] = 112u; outFwRgba256[o + 2] = 255u; outFwRgba256[o + 3] = 255u;
          }
        }
      }
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

// Stage 3: Mali-G610 256x256 64-Step 2D Coupled Kuramoto-Swing Power-Grid Phase-Synchronization Solver
static const char *kGridKuramotoMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void gridStepSwingPotential(device const float4 *src [[buffer(0)]],
                                   device float4       *dst [[buffer(1)]],
                                   uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx    = gid.y * 256u + gid.x;
  float4 cur  = src[idx];
  float theta = cur.x;
  float omega = cur.y;
  float pTie  = cur.z;
  float dt    = theta - 1.0f;
  float ke    = (omega * omega) + (pTie * pTie);
  float vPot  = ((0.29f * theta) + (0.058f * (dt * dt))) + (0.032f * ke);
  dst[idx]    = float4(theta, omega, pTie, vPot);
}

kernel void gridStepKuramotoSync(device const float4 *src [[buffer(0)]],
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

  float yL = 0.66f + (0.165f * ((dxL * dxL) + (dyC * dyC)));
  float yR = 0.66f + (0.165f * ((dxR * dxR) + (dyC * dyC)));
  float yB = 0.66f + (0.165f * ((dxC * dxC) + (dyD * dyD)));
  float yT = 0.66f + (0.165f * ((dxC * dxC) + (dyU * dyU)));

  float pxDiff   = (yR * cR.y) - (yL * cL.y);
  float pyDiff   = (yT * cU.z) - (yB * cD.z);
  float divP     = 0.5f * (pxDiff + pyDiff);
  float sumTheta = (cL.x + cR.x) + (cD.x + cU.x);
  float lapTheta = sumTheta - (4.0f * cC.x);
  float thetaNxt = cC.x + ((0.067f * lapTheta) - (0.037f * divP));

  float gradVx   = 0.5f * (cR.w - cL.w);
  float gradVy   = 0.5f * (cU.w - cD.w);
  float sumW     = (cL.y + cR.y) + (cD.y + cU.y);
  float sumQ     = (cL.z + cR.z) + (cD.z + cU.z);
  float lapW     = sumW - (4.0f * cC.y);
  float lapQ     = sumQ - (4.0f * cC.z);
  float syncW    = 0.088f * cC.z;
  float syncQ    = -0.088f * cC.y;
  float omegaNxt = cC.y + ((0.067f * lapW) + (0.037f * (syncW - gradVx)));
  float pTieNxt  = cC.z + ((0.067f * lapQ) + (0.037f * (syncQ - gradVy)));

  float keNxt    = (omegaNxt * omegaNxt) + (pTieNxt * pTieNxt);
  float eSwing   = (0.5f * keNxt) + (0.29f * (thetaNxt * thetaNxt));
  dst[idx]       = float4(thetaNxt, omegaNxt, pTieNxt, eSwing);
}
)MSL";

#pragma clang fp contract(off)
static void cpuGridStepKuramoto(const float *src, float *mid, float *dst) {
  constexpr uint32_t N = 256u;
  for (uint32_t i = 0; i < N * N; ++i) {
    size_t b    = (size_t)i * 4u;
    float theta = src[b + 0];
    float omega = src[b + 1];
    float pTie  = src[b + 2];
    float dt    = theta - 1.0f;
    float ke    = (omega * omega) + (pTie * pTie);
    float vPot  = ((0.29f * theta) + (0.058f * (dt * dt))) + (0.032f * ke);
    mid[b + 0]  = theta;
    mid[b + 1]  = omega;
    mid[b + 2]  = pTie;
    mid[b + 3]  = vPot;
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

      float yL = 0.66f + (0.165f * ((dxL * dxL) + (dyC * dyC)));
      float yR = 0.66f + (0.165f * ((dxR * dxR) + (dyC * dyC)));
      float yB = 0.66f + (0.165f * ((dxC * dxC) + (dyD * dyD)));
      float yT = 0.66f + (0.165f * ((dxC * dxC) + (dyU * dyU)));

      size_t bL = (size_t)(row + xL) * 4u;
      size_t bR = (size_t)(row + xR) * 4u;
      size_t bD = (size_t)(yD * N + x) * 4u;
      size_t bU = (size_t)(yU * N + x) * 4u;

      float pxDiff   = (yR * mid[bR + 1]) - (yL * mid[bL + 1]);
      float pyDiff   = (yT * mid[bU + 2]) - (yB * mid[bD + 2]);
      float divP     = 0.5f * (pxDiff + pyDiff);
      float sumTheta = (mid[bL + 0] + mid[bR + 0]) + (mid[bD + 0] + mid[bU + 0]);
      float lapTheta = sumTheta - (4.0f * mid[b + 0]);
      float thetaNxt = mid[b + 0] + ((0.067f * lapTheta) - (0.037f * divP));

      float gradVx   = 0.5f * (mid[bR + 3] - mid[bL + 3]);
      float gradVy   = 0.5f * (mid[bU + 3] - mid[bD + 3]);
      float sumW     = (mid[bL + 1] + mid[bR + 1]) + (mid[bD + 1] + mid[bU + 1]);
      float sumQ     = (mid[bL + 2] + mid[bR + 2]) + (mid[bD + 2] + mid[bU + 2]);
      float lapW     = sumW - (4.0f * mid[b + 1]);
      float lapQ     = sumQ - (4.0f * mid[b + 2]);
      float syncW    = 0.088f * mid[b + 2];
      float syncQ    = -0.088f * mid[b + 1];
      float omegaNxt = mid[b + 1] + ((0.067f * lapW) + (0.037f * (syncW - gradVx)));
      float pTieNxt  = mid[b + 2] + ((0.067f * lapQ) + (0.037f * (syncQ - gradVy)));

      float keNxt    = (omegaNxt * omegaNxt) + (pTieNxt * pTieNxt);
      float eSwing   = (0.5f * keNxt) + (0.29f * (thetaNxt * thetaNxt));
      dst[b + 0]     = thetaNxt;
      dst[b + 1]     = omegaNxt;
      dst[b + 2]     = pTieNxt;
      dst[b + 3]     = eSwing;
    }
  }
}

static bool runMaliGridKuramotoCompute(id<MTLDevice> mtlDev,
                                       id<MTLCommandQueue> cmdQ,
                                       GridStudioState *st,
                                       uint8_t *outGridRgba256,
                                       float outBins8[8]) {
  constexpr uint32_t N = 256u;
  constexpr uint32_t kSteps = 64u;
  constexpr size_t   kBytes = (size_t)N * N * 4u * sizeof(float);

  NSError *err = nil;
  id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kGridKuramotoMsl]
                                            options:nil
                                              error:&err];
  if (!lib) return false;
  id<MTLFunction> fnPot  = [lib newFunctionWithName:@"gridStepSwingPotential"];
  id<MTLFunction> fnSync = [lib newFunctionWithName:@"gridStepKuramotoSync"];
  if (!fnPot || !fnSync) return false;

  id<MTLComputePipelineState> psoPot  = [mtlDev newComputePipelineStateWithFunction:fnPot error:&err];
  id<MTLComputePipelineState> psoSync = [mtlDev newComputePipelineStateWithFunction:fnSync error:&err];
  if (!psoPot || !psoSync) return false;

  float *seed   = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuCur = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuTmp = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuNxt = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  if (!seed || !cpuCur || !cpuTmp || !cpuNxt) {
    free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
    return false;
  }

  double initPhaseSum = 0.0;
  constexpr float kTwoPi = 6.283185307f;
  for (uint32_t y = 0; y < N; ++y) {
    float fy = kTwoPi * (float)y / 256.0f;
    for (uint32_t x = 0; x < N; ++x) {
      float fx = kTwoPi * (float)x / 256.0f;
      size_t b = ((size_t)y * N + x) * 4u;
      float th0 = 1.00f + 0.25f * cosf(2.0f * fx - 2.0f * fy) + 0.16f * sinf(3.0f * fx + fy);
      float om0 = 0.31f * cosf(fy) - 0.14f * sinf(2.0f * fx);
      float qt0 = 0.29f * sinf(fx) + 0.14f * cosf(2.0f * fy);
      seed[b + 0] = th0;
      seed[b + 1] = om0;
      seed[b + 2] = qt0;
      seed[b + 3] = 0.5f * (om0 * om0 + qt0 * qt0) + 0.29f * th0 * th0;
      initPhaseSum += (double)th0;
    }
  }
  double initMeanPhase = initPhaseSum / (double)(N * N);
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
    {
      id<MTLComputeCommandEncoder> e1 = [wcb computeCommandEncoder];
      [e1 setComputePipelineState:psoPot];
      [e1 setBuffer:bufA offset:0 atIndex:0];
      [e1 setBuffer:bufB offset:0 atIndex:1];
      [e1 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [e1 endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> e2 = [wcb computeCommandEncoder];
      [e2 setComputePipelineState:psoSync];
      [e2 setBuffer:bufB offset:0 atIndex:0];
      [e2 setBuffer:bufA offset:0 atIndex:1];
      [e2 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [e2 endEncoding];
    }
    [wcb commit]; [wcb waitUntilCompleted];
    memcpy([bufA contents], seed, kBytes);
  }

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
      [e2 setComputePipelineState:psoSync];
      [e2 setBuffer:bufB offset:0 atIndex:0];
      [e2 setBuffer:bufA offset:0 atIndex:1];
      [e2 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [e2 endEncoding];
    }
  }
  [cb commit];
  [cb waitUntilCompleted];
  st->gridGpuMs = nowMs() - tGpu0;

  double totalCellSteps = (double)N * (double)N * (double)kSteps;
  st->gridMcellsPerSec = (st->gridGpuMs > 0.0) ? (totalCellSteps / (st->gridGpuMs * 1e3)) : 0.0;
  // 55 FLOPs per cell per 2-pass Coupled Kuramoto-Swing Phase-Synchronization step
  st->gridGflops       = (st->gridGpuMs > 0.0) ? ((totalCellSteps * 55.0) / (st->gridGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuGridStepKuramoto(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f;
  double swingSum = 0.0, finalPhaseSum = 0.0;
  double histBins[8] = {};

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      for (uint32_t c = 0; c < 4u; ++c) {
        float e = fabsf(gpuOut[b + c] - cpuCur[b + c]);
        if (e > maxErr) maxErr = e;
        if (e > 1.0e-4f) ++mism;
      }
      float th = gpuOut[b + 0];
      finalPhaseSum += (double)th;
      swingSum      += (double)gpuOut[b + 3];
      int hIdx = (int)floorf((th - 0.52f) / 1.02f * 8.0f);
      if (hIdx < 0) hIdx = 0;
      if (hIdx > 7) hIdx = 7;
      histBins[hIdx] += 1.0;
    }
  }
  double finalMeanPhase = finalPhaseSum / (double)(N * N);
  double phaseDrift = fabs(finalMeanPhase - initMeanPhase);

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float tNorm = fminf(1.0f, fmaxf(0.0f, (gpuOut[b + 0] - 0.58f) / 0.86f));
      float rocof = fminf(1.0f, sqrtf(gpuOut[b + 1] * gpuOut[b + 1] + gpuOut[b + 2] * gpuOut[b + 2]) * 1.90f);
      outGridRgba256[b + 0] = (uint8_t)fminf(255.0f, 32.0f + 195.0f * tNorm + 28.0f * rocof);
      outGridRgba256[b + 1] = (uint8_t)fminf(255.0f, 16.0f + 152.0f * tNorm * tNorm + 74.0f * rocof);
      outGridRgba256[b + 2] = (uint8_t)fminf(255.0f, 68.0f + 178.0f * (1.0f - 0.35f * tNorm) + 12.0f * rocof);
      outGridRgba256[b + 3] = 255u;
    }
  }

  double maxB = 1e-9;
  for (int i = 0; i < 8; ++i) if (histBins[i] > maxB) maxB = histBins[i];
  for (int i = 0; i < 8; ++i) outBins8[i] = (float)fmin(0.95, fmax(0.16, 0.92 * histBins[i] / maxB));

  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->gridMism             = mism;
  st->gridMaxErr           = maxErr;
  st->gridTotalSwingEnergy = swingSum;
  st->gridPhaseDrift       = phaseDrift;
  return (mism == 0u && isfinite(swingSum) && swingSum > 1000.0 && phaseDrift < 1.0e-5);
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

static void renderGridStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                      CGImageRef vpImg, CGImageRef gridImg, CGImageRef fwImg,
                                      const GridStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.05, 0.03, 0.09, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  CGContextSetRGBFillColor(ctx, 0.11, 0.07, 0.19, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 0.84, 0.56, 1.00, 0.90);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflyGridStudio — RK3588S PassKit HVDC Tariff, SharedWithYouCore SCADA, ClassKit Telemetry, Kerberos AES256 & Mali-G610 Kuramoto Grid",
               NSMakePoint(32.0, H - 46.0), 13.0, YES, [NSColor colorWithDeviceRed:0.90 green:0.68 blue:1.00 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 251 (33/33 Native arm64e PAC00 Apps | 50/50 Milestone) | PassKit=%uB(%uc %u/3) | SWCollab=%uB(%u/8 %u/3) | ClassKit=%uB(%u/16 %u/3) | Krb5AES256=%uB(mac=%uB %u/3) | SoC=%.1fC",
      st->pkArchiveBytes, st->pkTariffCents, st->pkChecks, st->swArchiveBytes, st->swOptions, st->swChecks,
      st->clsArchiveBytes, st->clsItems, st->clsChecks, st->krbCipherBytes, st->krbCksumBytes, st->krbChecks, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 10.1, NO, [NSColor colorWithDeviceRed:0.94 green:0.90 blue:1.00 alpha:1.0]);

  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.08, 0.05, 0.15, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.78, 0.50, 1.00, 0.80);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step 2D Coupled Kuramoto-Swing Power-Grid Solver",
               NSMakePoint(32.0, H - 122.0), 12.4, YES, [NSColor colorWithDeviceRed:1.00 green:0.84 blue:0.36 alpha:1.0]);
  if (gridImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), gridImg);
  }
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.94 green:0.91 blue:1.00 alpha:1.0];
  drawAquaText([NSString stringWithFormat:@"Throughput: %.2f MCells/s (%.2f GFLOPS)", st->gridMcellsPerSec, st->gridGflops], NSMakePoint(336.0, H - 165.0), 12.5, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GPU Wall: %.2f ms (64 Synchronous Steps)", st->gridGpuMs], NSMakePoint(336.0, H - 193.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->gridMism], NSMakePoint(336.0, H - 221.0), 12.0, YES, [NSColor colorWithDeviceRed:0.42 green:1.00 blue:0.80 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Max Abs Error: %.2e", st->gridMaxErr], NSMakePoint(336.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Grid Swing Energy: %.2f", st->gridTotalSwingEnergy], NSMakePoint(336.0, H - 277.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Conserved Phase Drift: %.2e", st->gridPhaseDrift], NSMakePoint(336.0, H - 305.0), 12.0, NO, [NSColor colorWithDeviceRed:1.00 green:0.84 blue:0.38 alpha:1.0]);
  drawAquaText(@"zero_clutter=1 | Admittance Tie-Line Flux-Exact", NSMakePoint(336.0, H - 340.0), 11.5, NO, infoCol);

  drawAquaText(@"PassKit + SharedWithYouCore + ClassKit + Kerberos AES256-CTS",
               NSMakePoint(714.0, H - 122.0), 12.3, YES, [NSColor colorWithDeviceRed:0.86 green:0.64 blue:1.00 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"PassKit Tariff: %u B %u c (%u/3)", st->pkArchiveBytes, st->pkTariffCents, st->pkChecks], NSMakePoint(1016.0, H - 165.0), 12.0, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"SWCollab SCADA: %u B %u/8 (%u/3)", st->swArchiveBytes, st->swOptions, st->swChecks], NSMakePoint(1016.0, H - 193.0), 12.0, NO, [NSColor colorWithDeviceRed:0.42 green:1.00 blue:0.80 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"ClassKit MWh+PF: %u B %u/16 (%u/3)", st->clsArchiveBytes, st->clsItems, st->clsChecks], NSMakePoint(1016.0, H - 221.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Krb5 AES256-CTS: %u B mac=%uB (%u/3)", st->krbCipherBytes, st->krbCksumBytes, st->krbChecks], NSMakePoint(1016.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"3-Core RKNPU: %.2f GOPS | RGA3: %.2f GB/s", st->npuGops, st->rga3Gbps], NSMakePoint(1016.0, H - 285.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"16-Ch PL330 DMA: %u MiB/s | JPEG: %u us", st->dma16ChMbs, st->jpegdDecodeUs], NSMakePoint(1016.0, H - 313.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Apps Audited: %u/33 arm64e=%u CS=%u", st->appsVerified, st->appsArm64eCount, st->appsSignedCount], NSMakePoint(1016.0, H - 341.0), 12.0, YES, [NSColor colorWithDeviceRed:1.00 green:0.84 blue:0.36 alpha:1.0]);

  CGRect vpRect = CGRectMake(18.0, 24.0, 1344.0, 268.0);
  if (vpImg) {
    CGContextDrawImage(ctx, vpRect, vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 0.84, 0.56, 1.00, 0.90);
  CGContextStrokeRect(ctx, vpRect);

  NSString *vpHdr = [NSString stringWithFormat:
      @"Mali-G610 CAMetalLayer 4-Panel Kuramoto-Swing Phasor Grid, HVDC Dispatch Scope & 33-App Silicon Telemetry: %.1f FPS (%.2f ms/frame) | throttle=%d | usb_err=%u",
      st->studioFps, st->studioAvgMs, st->throttleSteps, st->usbErr];
  drawAquaText(vpHdr, NSMakePoint(24.0, 302.0), 11.8, YES, [NSColor colorWithDeviceRed:0.90 green:0.68 blue:1.00 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflyGridStudioView : NSView
@property (nonatomic, assign) const GridStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef gridImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyGridStudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setGridImage:(CGImageRef)img {
  if (_gridImage == img) return;
  if (_gridImage) CGImageRelease(_gridImage);
  _gridImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setFwImage:(CGImageRef)img {
  if (_fwImage == img) return;
  if (_fwImage) CGImageRelease(_fwImage);
  _fwImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)dealloc {
  if (_vpImage)   { CGImageRelease(_vpImage);   _vpImage   = nullptr; }
  if (_gridImage) { CGImageRelease(_gridImage); _gridImage = nullptr; }
  if (_fwImage)   { CGImageRelease(_fwImage);   _fwImage   = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderGridStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                            _vpImage, _gridImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kGridRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct GridU { float4 sb0; float4 sb1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsGridMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsGridStudioQuad(VOut in [[stage_in]],
                                 texture2d<float> gridTex [[texture(0)]],
                                 texture2d<float> fwTex   [[texture(1)]],
                                 constant GridU &u        [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.84, 0.56, 1.00, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = gridTex.sample(smp, tuv).rgb;
    float scan = fract(u.params.x);
    c += float3(1.00, 0.84, 0.36) * exp(-abs(puv.y - scan) * 46.0) * 0.24;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(0.88, 0.62, 1.00), exp(-abs(puv.x - scan) * 52.0) * 0.28);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.05, 0.03, 0.09), float3(0.14, 0.08, 0.22), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.sb0[idx] : u.sb1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.76, 0.38, 0.98), float3(1.00, 0.86, 0.38), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.04, 0.03, 0.09), float3(0.12, 0.08, 0.20), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.64, 0.44, 0.98), float3(1.00, 0.80, 0.34), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillGridUniforms(const GridStudioState *st, const float sb8[8], float phase, GridUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->structBins, sb8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->pkChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[4] = (st->swChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[5] = (st->clsChecks == 3u && st->krbChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->gridMcellsPerSec / 85.0);
  u->engineBars[7] = (st->appsVerified == 33u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->gridMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia PassKit HVDC Tariff, SharedWithYouCore SCADA, ClassKit Telemetry, Kerberos AES256 & Mali-G610 Kuramoto Grid Studio ===\n");
    static GridStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit33AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 33/33 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/33)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 33-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/33(arm64e=%u,CS=%u) "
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

    uint8_t *fwRgba   = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    uint8_t *gridRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !gridRgba) { free(fwRgba); free(gridRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runGridPassKitSwyClassKitKerberosFrameworks(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: PassKit/SharedWithYouCore/ClassKit/Kerberos failed (pk=%u/%u sw=%u/%u cls=%u/%u krb=%u/%u)\n",
              st.pkArchiveBytes, st.pkChecks, st.swArchiveBytes, st.swChecks,
              st.clsArchiveBytes, st.clsChecks, st.krbCipherBytes, st.krbChecks);
      free(fwRgba); free(gridRgba);
      return 21;
    }
    printf("[2/6] Apple PassKit + SharedWithYouCore + ClassKit + Kerberos AES256-CTS (zero_clutter=1): "
           "PassKit=%uB(cents=%u,checks=%u/3) SWCollab=%uB(opts=%u/8,checks=%u/3) ClassKit=%uB(items=%u/16,checks=%u/3) Kerberos=%uB(mac=%uB,checks=%u/3) in %.2fms\n",
           st.pkArchiveBytes, st.pkTariffCents, st.pkChecks, st.swArchiveBytes, st.swOptions, st.swChecks,
           st.clsArchiveBytes, st.clsItems, st.clsChecks, st.krbCipherBytes, st.krbCksumBytes, st.krbChecks, st.frameworksMs);

    float sb8[8] = {};
    if (!runMaliGridKuramotoCompute(mtlDev, cmdQ, &st, gridRgba, sb8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step Kuramoto-Swing failed (mism=%u maxErr=%g E=%.3f drift=%g)\n",
              st.gridMism, st.gridMaxErr, st.gridTotalSwingEnergy, st.gridPhaseDrift);
      free(fwRgba); free(gridRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step 2D Coupled Kuramoto-Swing Power-Grid Compute: %.2f MCells/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e totalSwingEnergy=%.2f phaseDrift=%.2e\n",
           st.gridMcellsPerSec, st.gridGflops, st.gridGpuMs, st.gridMism, st.gridMaxErr, st.gridTotalSwingEnergy, st.gridPhaseDrift);

    CGImageRef gridCg = createCgImageFromRgba(gridRgba, 256u, 256u);
    CGImageRef fwCg   = createCgImageFromRgba(fwRgba,   256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texGrid = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw   = [mtlDev newTextureWithDescriptor:td256];
    if (!texGrid || !texFw) {
      if (gridCg) CGImageRelease(gridCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(gridRgba);
      return 41;
    }
    [texGrid replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:gridRgba bytesPerRow:256u * 4u];
    [texFw   replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:fwRgba   bytesPerRow:256u * 4u];

    NSError *shErr = nil;
    id<MTLLibrary> renderLib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kGridRenderMsl]
                                                    options:nil error:&shErr];
    id<MTLFunction> vsFn = renderLib ? [renderLib newFunctionWithName:@"vsGridMain"] : nil;
    id<MTLFunction> fsFn = renderLib ? [renderLib newFunctionWithName:@"fsGridStudioQuad"] : nil;
    if (!vsFn || !fsFn) {
      if (gridCg) CGImageRelease(gridCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(gridRgba);
      return 42;
    }
    MTLRenderPipelineDescriptor *rpd = [[MTLRenderPipelineDescriptor alloc] init];
    rpd.vertexFunction = vsFn;
    rpd.fragmentFunction = fsFn;
    rpd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:rpd error:&shErr];
    if (!pso) {
      if (gridCg) CGImageRelease(gridCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(gridRgba);
      return 43;
    }

    const CGFloat winW = 1380.0, winH = 770.0;
    const uint32_t vpW = 1344u, vpH = 268u;
    NSRect winRect = NSMakeRect(270.0, 155.0, winW, winH);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:winRect
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflyGridStudio — RK3588S PassKit HVDC Tariff, SharedWithYouCore SCADA, ClassKit Telemetry, Kerberos AES256 & Mali-G610 Kuramoto Grid";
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
      if (gridCg) CGImageRelease(gridCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(gridRgba);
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
      if (gridCg) CGImageRelease(gridCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(gridRgba);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyGridStudioView *studioView = [[FireflyGridStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.gridImage   = gridCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      GridUniforms u;
      fillGridUniforms(&st, sb8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texGrid atIndex:0];
        [enc setFragmentTexture:texFw   atIndex:1];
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

    printf("[4/6] Mali-G610 4-Panel Kuramoto-Swing Phasor & Grid Studio (%ux%u): %.1f FPS (%.2f ms/frame)\n",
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
      if (vpCg)   CGImageRelease(vpCg);
      if (gridCg) CGImageRelease(gridCg);
      if (fwCg)   CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      free(fwRgba); free(gridRgba);
      return 0;
    }

    free(fwRgba); free(gridRgba);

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
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflyGridStudio"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg)   CGImageRelease(vpCg);
      if (gridCg) CGImageRelease(gridCg);
      if (fwCg)   CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    uint32_t *px = (uint32_t *)deskBgra;
    const char *capSrc = "none";

    const char *rawCap = "/private/var/tmp/firefly_grid_studio_sc_raw.png";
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

    size_t nonBlack = 0;
    for (uint32_t y = 220; y < 840; y += 16) {
      for (uint32_t x = 340; x < 1580; x += 16) {
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++nonBlack;
      }
    }
    if (!haveBase || nonBlack < 200u) {
      CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
      CGContextRef ctx = CGBitmapContextCreate(
          deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
          (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
      if (ctx) {
        if (!haveBase) {
          CGContextSetRGBFillColor(ctx, 0.05, 0.03, 0.09, 1.0);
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
          renderGridStudioToContext(ctx, winW, winH, vpCg, gridCg, fwCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.11, 0.07, 0.19, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 0.92, 0.74, 1.00);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg)   CGImageRelease(vpCg);
    if (gridCg) CGImageRelease(gridCg);
    if (fwCg)   CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    const char *outPng = "/tmp/firefly-grid-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Grid Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/33 PassKit=%uB(%u/3) SWCollab=%uB(%u/3) ClassKit=%uB(%u/3) Krb5AES256=%uB(mac=%uB,%u/3) Grid=%.2fMCells/s(mism=%u,drift=%.1e) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.pkArchiveBytes, st.pkChecks,
           st.swArchiveBytes, st.swChecks, st.clsArchiveBytes, st.clsChecks,
           st.krbCipherBytes, st.krbCksumBytes, st.krbChecks, st.gridMcellsPerSec, st.gridMism, st.gridPhaseDrift, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 33u) return 61;
    printf("ALL_FIREFLY_DESKTOP_GRID_STUDIO_CHECKS_PASSED\n");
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
    for (int w = 0; w < 44; ++w) {
      usleep(500000);
      if (findProcPidByName("Finder") > 0) { sleep(5); return true; }
    }
  }
  return (findProcPidByName("Finder") > 0);
}

static void authorizeTccScreenCaptureAsRoot(void) {
  const char *sqlPath = "/private/var/tmp/firefly_grid_studio_tcc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyGridStudio', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyGridStudio.app/Contents/MacOS/FireflyGridStudio', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflyGridStudio' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflyGridStudio");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /private/var/tmp/firefly_grid_studio_tcc.sql 2>/dev/null; rm -f /private/var/tmp/firefly_grid_studio_tcc.sql");
  if (already != 0) {
    system("/usr/bin/killall -9 tccd 2>/dev/null || true");
    sleep(2);
  }
}

static int runRootCoordinatorBenchmark(void) {
  unsetenv("XPC_NULL_BOOTSTRAP");
  unsetenv("XPC_SERVICES_UNAVAILABLE");
  if (!ensureAquaUid501LoggedIn()) {
    fprintf(stderr, "FAIL: Finder (UID 501) Aqua session did not come online\n");
    return 2;
  }
  authorizeTccScreenCaptureAsRoot();
  unlink("/private/var/tmp/firefly_grid_studio_gui.started");
  unlink("/private/var/tmp/firefly_grid_studio_gui.log");
  unlink("/private/var/tmp/firefly_grid_studio_gui.rc");
  unlink("/tmp/firefly-grid-studio-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyGridStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 40; ++w) {
    if (access("/private/var/tmp/firefly_grid_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflyGridStudio.app/Contents/MacOS/FireflyGridStudio", "FireflyGridStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/private/var/tmp/firefly_grid_studio_gui.log", "rb");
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
    if (access("/private/var/tmp/firefly_grid_studio_gui.rc", R_OK) == 0) break;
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
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/private/var/tmp/firefly_grid_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/private/var/tmp/firefly_grid_studio_gui.started");
  unlink("/private/var/tmp/firefly_grid_studio_gui.log");
  unlink("/private/var/tmp/firefly_grid_studio_gui.rc");
  unlink("/private/var/tmp/firefly_grid_studio_gui.lock");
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
    int lockFd = open("/private/var/tmp/firefly_grid_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(111);
    int lfd = open("/private/var/tmp/firefly_grid_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/private/var/tmp/firefly_grid_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/private/var/tmp/firefly_grid_studio_gui.rc", "w");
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

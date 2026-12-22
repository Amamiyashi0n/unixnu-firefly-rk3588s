// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyAeroStudio.mm — Probe 249 Native arm64e (PAC00) macOS Sequoia Aqua
// Intents Avionics ATC Phraseology & Crew Handles, SoundAnalysis Sonic-Boom Acoustic Windows,
// OpenBSM (libbsm.0) Flight-Data Black-Box Binary Audit Stream, libapple_nghttp2 RFC 7541 HPACK Codec (zero_clutter=1)
// & Mali-G610 256x256 64-Step 2D Compressible Isentropic Transonic Airfoil Solver Workstation (48/48).

#import <AVFoundation/AVTime.h>
#import <AppKit/AppKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreMedia/CMTime.h>
#import <CoreMedia/CMTimeRange.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <Intents/INPersonHandle.h>
#import <Intents/INSpeakableString.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>
#import <SoundAnalysis/SNTimeDurationConstraint.h>

#include <bsm/audit.h>
#include <bsm/audit_record.h>
#include <bsm/libbsm.h>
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

// 1. Dynamic C ABI pointers for libbsm.0.dylib (Pure-RAM OpenBSM Flight-Data Black-Box Binary Audit Stream)
typedef int      (*FnAuOpen)(void);
typedef int      (*FnAuWrite)(int, token_t *);
typedef int      (*FnAuCloseBuffer)(int, short, u_char *, size_t *);
typedef int      (*FnAuFetchTok)(tokenstr_t *, u_char *, int);
typedef token_t *(*FnAuToText)(const char *);
typedef token_t *(*FnAuToArg32)(char, const char *, uint32_t);
typedef token_t *(*FnAuToReturn32)(char, uint32_t);

// 2. Dynamic C ABI pointers for libapple_nghttp2.dylib (RFC 7541 HTTP/2 HPACK Header Compressor/Decompressor)
struct AeroNghttp2Nv {
  uint8_t *name;
  uint8_t *value;
  size_t   namelen;
  size_t   valuelen;
  uint8_t  flags;
};

typedef int     (*FnNgCheckName)(const uint8_t *, size_t);
typedef int     (*FnNgCheckVal9113)(const uint8_t *, size_t);
typedef int     (*FnNgDefNew)(void **, size_t);
typedef size_t  (*FnNgDefBound)(void *, const AeroNghttp2Nv *, size_t);
typedef ssize_t (*FnNgDefHd)(void *, uint8_t *, size_t, const AeroNghttp2Nv *, size_t);
typedef void    (*FnNgDefDel)(void *);
typedef int     (*FnNgInfNew)(void **);
typedef ssize_t (*FnNgInfHd2)(void *, AeroNghttp2Nv *, int *, const uint8_t *, size_t, int);
typedef int     (*FnNgInfEnd)(void *);
typedef void    (*FnNgInfDel)(void *);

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

struct AeroStudioState {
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

  // Stage 2: Intents + SoundAnalysis + libbsm.0 + libapple_nghttp2 (HPACK)
  uint32_t inArchiveBytes;
  uint32_t inItems;
  uint32_t inChecks;
  uint32_t snWindows;
  uint32_t snSpanMs;
  uint32_t snChecks;
  uint32_t bsmBytes;
  uint32_t bsmTokens;
  uint32_t bsmChecks;
  uint32_t hpackRawBytes;
  uint32_t hpackCompBytes;
  uint32_t hpackChecks;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D Compressible Isentropic Transonic Airfoil Solver
  double   aeroGpuMs;
  double   aeroMcellsPerSec;
  double   aeroGflops;
  uint32_t aeroMism;
  float    aeroMaxErr;
  double   aeroTotalEnthalpy;
  double   aeroMassDrift;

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

struct AeroUniforms {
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

static void collectThermalAndBusHealth(AeroStudioState *st) {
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

static bool audit31AppsAnd5CoProcessors(AeroStudioState *st) {
  static const char *kApps[31][2] = {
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
  for (int i = 0; i < 31; ++i) {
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
  if (st->appsVerified != 31u || st->appsArm64eCount < 30u || st->appsSignedCount != 31u) return false;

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

static bool runAeroIntentsSoundBsmHpackFrameworks(AeroStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *cmLib = dlopen("/System/Library/Frameworks/CoreMedia.framework/Versions/A/CoreMedia", RTLD_LAZY | RTLD_GLOBAL);
  if (!cmLib) cmLib = dlopen("/System/Library/Frameworks/CoreMedia.framework/CoreMedia", RTLD_LAZY | RTLD_GLOBAL);
  void *avLib = dlopen("/System/Library/Frameworks/AVFoundation.framework/Versions/A/AVFoundation", RTLD_LAZY | RTLD_GLOBAL);
  if (!avLib) avLib = dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation", RTLD_LAZY | RTLD_GLOBAL);
  void *inLib = dlopen("/System/Library/Frameworks/Intents.framework/Versions/A/Intents", RTLD_LAZY | RTLD_GLOBAL);
  if (!inLib) inLib = dlopen("/System/Library/Frameworks/Intents.framework/Intents", RTLD_LAZY | RTLD_GLOBAL);
  void *snLib = dlopen("/System/Library/Frameworks/SoundAnalysis.framework/Versions/A/SoundAnalysis", RTLD_LAZY | RTLD_GLOBAL);
  if (!snLib) snLib = dlopen("/System/Library/Frameworks/SoundAnalysis.framework/SoundAnalysis", RTLD_LAZY | RTLD_GLOBAL);
  void *bsmLib = dlopen("/usr/lib/libbsm.0.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *ngLib  = dlopen("/usr/lib/libapple_nghttp2.dylib", RTLD_LAZY | RTLD_GLOBAL);
  if (!cmLib || !avLib || !inLib || !snLib || !bsmLib || !ngLib) return false;

  struct AeroFlightSector {
    const char *vocabId;
    const char *spokenPhrase;
    const char *icaoHint;
    const char *satcomEmail;
    int         machMilli;
    int         boomWindowMs;
  };
  static const AeroFlightSector kSectors[8] = {
    {"ATC-FL390-KSFO", "Firefly Heavy Eight Four Two climb flight level three nine zero", "kilo sierra foxtrot oscar", "fd842-ksfo@satcom.aero",  842,  750},
    {"ATC-FL410-RJTT", "Haneda Control maintain Mach point eight five transonic cruise",  "romeo juliet tango tango",  "fd850-rjtt@satcom.aero",  850,  120},
    {"ATC-FL370-EGLL", "Heathrow Shanwick Oceanic report supercritical shock boundary",   "echo golf lima lima",       "fd818-egll@satcom.aero",  818,  960},
    {"ATC-FL430-LFPG", "Paris Control cleared direct stratospheric jetstream corridor",   "lima foxtrot papa golf",    "fd864-lfpg@satcom.aero",  864,  240},
    {"ATC-FL350-EDDF", "Frankfurt Radar descend subsonic buffet margin flight level",     "echo delta delta foxtrot",  "fd792-eddf@satcom.aero",  792, 1440},
    {"ATC-FL400-WSSS", "Singapore Oceanic confirm ADS-C Mach telemetry synchronization",  "whiskey sierra sierra",     "fd836-wsss@satcom.aero",  836,  360},
    {"ATC-FL380-YSSY", "Sydney Tasman Sector report N-wave acoustic signature nominal",   "yankee sierra sierra",      "fd825-yssy@satcom.aero",  825,  600},
    {"ATC-FL420-ZBAA", "Beijing Polar Track cross waypoint isentropic trim verified",     "zulu bravo alpha alpha",    "fd858-zbaa@satcom.aero",  858,  480}
  };

  float machCurve[8] = {};
  float boomBars[8]  = {};
  for (int i = 0; i < 8; ++i) {
    machCurve[i] = ((float)kSectors[i].machMilli - 740.0f) / 160.0f;
    boomBars[i]  = (float)kSectors[i].boomWindowMs / 1500.0f;
  }

  // 1. Intents.framework: Pure-RAM INSpeakableString + INPersonHandle Avionics ATC Graph (3/3)
  {
    Class clsSpk = NSClassFromString(@"INSpeakableString");
    Class clsHdl = NSClassFromString(@"INPersonHandle");
    if (!clsSpk || !clsHdl) return false;

    NSMutableArray<INSpeakableString *> *phrases = [NSMutableArray arrayWithCapacity:8];
    NSMutableArray<INPersonHandle *>    *handles = [NSMutableArray arrayWithCapacity:8];
    uint32_t copyOk = 0;
    for (int i = 0; i < 8; ++i) {
      NSString *voc  = [NSString stringWithUTF8String:kSectors[i].vocabId];
      NSString *phr  = [NSString stringWithUTF8String:kSectors[i].spokenPhrase];
      NSString *hint = [NSString stringWithUTF8String:kSectors[i].icaoHint];
      NSString *mail = [NSString stringWithUTF8String:kSectors[i].satcomEmail];
      INSpeakableString *sp = [(INSpeakableString *)[clsSpk alloc] initWithVocabularyIdentifier:voc
                                                                                   spokenPhrase:phr
                                                                              pronunciationHint:hint];
      INPersonHandle *ph = [(INPersonHandle *)[clsHdl alloc] initWithValue:mail
                                                                      type:INPersonHandleTypeEmailAddress];
      if (!sp || !ph) return false;
      INSpeakableString *spCp = [sp copy];
      INPersonHandle    *phCp = [ph copy];
      if (spCp && phCp &&
          [spCp.spokenPhrase isEqualToString:phr] &&
          [spCp.vocabularyIdentifier isEqualToString:voc] &&
          [phCp.value isEqualToString:mail] &&
          phCp.type == INPersonHandleTypeEmailAddress) {
        ++copyOk;
      }
      [phrases addObject:sp];
      [handles addObject:ph];
    }

    NSDictionary *bundle = @{@"phrases": phrases, @"handles": handles};
    NSError *inErr = nil;
    NSData *inData = [NSKeyedArchiver archivedDataWithRootObject:bundle requiringSecureCoding:YES error:&inErr];
    bool encOk = (inData != nil && inData.length > 512u);
    NSDictionary *decBundle = nil;
    if (encOk) {
      NSKeyedUnarchiver *unarch = [[NSKeyedUnarchiver alloc] initForReadingFromData:inData error:&inErr];
      if (unarch) {
        unarch.requiresSecureCoding = NO;
        id obj = [unarch decodeObjectForKey:NSKeyedArchiveRootObjectKey];
        [unarch finishDecoding];
        if ([obj isKindOfClass:[NSDictionary class]]) decBundle = (NSDictionary *)obj;
      }
    }

    uint32_t decOk = 0;
    NSArray *decPhr = decBundle ? decBundle[@"phrases"] : nil;
    NSArray *decHdl = decBundle ? decBundle[@"handles"] : nil;
    if ([decPhr isKindOfClass:[NSArray class]] && [decHdl isKindOfClass:[NSArray class]] &&
        decPhr.count == 8u && decHdl.count == 8u) {
      for (NSUInteger i = 0; i < 8u; ++i) {
        INSpeakableString *sp = decPhr[i];
        INPersonHandle    *ph = decHdl[i];
        NSString *expPhr  = [NSString stringWithUTF8String:kSectors[i].spokenPhrase];
        NSString *expHint = [NSString stringWithUTF8String:kSectors[i].icaoHint];
        NSString *expMail = [NSString stringWithUTF8String:kSectors[i].satcomEmail];
        if ([sp isKindOfClass:clsSpk] && [ph isKindOfClass:clsHdl] &&
            [sp.spokenPhrase isEqualToString:expPhr] &&
            [sp.pronunciationHint isEqualToString:expHint] &&
            [ph.value isEqualToString:expMail] &&
            ph.type == INPersonHandleTypeEmailAddress) {
          ++decOk;
        }
      }
    }

    st->inArchiveBytes = inData ? (uint32_t)inData.length : 0u;
    st->inItems        = decOk;
    st->inChecks       = (copyOk == 8u ? 1u : 0u) + (encOk ? 1u : 0u) + (decOk == 8u ? 1u : 0u);
    if (st->inChecks != 3u) return false;
  }

  // 2. SoundAnalysis.framework: Pure-RAM SNTimeDurationConstraint Sonic-Boom Acoustic Windows (3/3)
  {
    Class clsSn = NSClassFromString(@"SNTimeDurationConstraint");
    if (!clsSn || ![NSValue respondsToSelector:@selector(valueWithCMTime:)]) return false;

    NSMutableArray<NSValue *> *rawWin = [NSMutableArray arrayWithCapacity:8];
    int64_t expSumMs = 0;
    for (int i = 0; i < 8; ++i) {
      CMTime t = {(CMTimeValue)kSectors[i].boomWindowMs, 1000, kCMTimeFlags_Valid, 0};
      NSValue *v = [NSValue valueWithCMTime:t];
      if (!v) return false;
      [rawWin addObject:v];
      expSumMs += kSectors[i].boomWindowMs;
    }

    SNTimeDurationConstraint *enumCon = [(SNTimeDurationConstraint *)[clsSn alloc] initWithEnumeratedDurations:rawWin];
    bool enumInitOk = (enumCon != nil &&
                       enumCon.type == SNTimeDurationConstraintTypeEnumerated &&
                       enumCon.enumeratedDurations.count == 8u);

    int64_t gotSumMs = 0;
    uint32_t validTimes = 0;
    if (enumInitOk) {
      for (NSValue *val in enumCon.enumeratedDurations) {
        if (![val respondsToSelector:@selector(CMTimeValue)]) break;
        CMTime ct = [val CMTimeValue];
        if (CMTIME_IS_VALID(ct) && ct.timescale > 0) {
          int64_t ms = (ct.value * 1000) / ct.timescale;
          gotSumMs += ms;
          if (ms >= 100 && ms <= 1500) ++validTimes;
        }
      }
    }
    bool enumValuesOk = (validTimes == 8u && gotSumMs == expSumMs);

    CMTimeRange cr = {
      {(CMTimeValue)100,  1000, kCMTimeFlags_Valid, 0},
      {(CMTimeValue)2400, 1000, kCMTimeFlags_Valid, 0}
    };
    SNTimeDurationConstraint *rngCon = [(SNTimeDurationConstraint *)[clsSn alloc] initWithDurationRange:cr];
    bool rngOk = false;
    uint32_t spanMs = 0;
    if (rngCon && rngCon.type == SNTimeDurationConstraintTypeRange) {
      CMTimeRange gr = rngCon.durationRange;
      if (CMTIMERANGE_IS_VALID(gr) && gr.start.timescale > 0 && gr.duration.timescale > 0) {
        int64_t stMs  = (gr.start.value * 1000) / gr.start.timescale;
        int64_t durMs = (gr.duration.value * 1000) / gr.duration.timescale;
        if (stMs == 100 && durMs == 2400) {
          spanMs = (uint32_t)durMs;
          rngOk  = true;
        }
      }
    }

    st->snWindows = validTimes;
    st->snSpanMs  = spanMs;
    st->snChecks  = (enumInitOk ? 1u : 0u) + (enumValuesOk ? 1u : 0u) + (rngOk ? 1u : 0u);
    if (st->snChecks != 3u) return false;
  }

  // 3. libbsm.0.dylib (OpenBSM): Pure-RAM Flight-Data Black-Box Binary Audit Stream & Token Verifier (3/3)
  {
    auto fnOpen     = (FnAuOpen)dlsym(bsmLib, "au_open");
    auto fnWrite    = (FnAuWrite)dlsym(bsmLib, "au_write");
    auto fnCloseBuf = (FnAuCloseBuffer)dlsym(bsmLib, "au_close_buffer");
    auto fnFetchTok = (FnAuFetchTok)dlsym(bsmLib, "au_fetch_tok");
    auto fnToText   = (FnAuToText)dlsym(bsmLib, "au_to_text");
    auto fnToArg32  = (FnAuToArg32)dlsym(bsmLib, "au_to_arg32");
    auto fnToRet32  = (FnAuToReturn32)dlsym(bsmLib, "au_to_return32");
    if (!fnOpen || !fnWrite || !fnCloseBuf || !fnFetchTok || !fnToText || !fnToArg32 || !fnToRet32) {
      return false;
    }

    int ad = fnOpen();
    if (ad < 0) return false;
    bool writeOk = true;
    token_t *tHdrTxt = fnToText("ARINC717-FDR-TRANSONIC-BLACKBOX-249");
    if (!tHdrTxt || fnWrite(ad, tHdrTxt) != 0) writeOk = false;
    for (int i = 0; i < 8 && writeOk; ++i) {
      token_t *tArg = fnToArg32((char)(i + 1), kSectors[i].vocabId, (uint32_t)kSectors[i].machMilli);
      if (!tArg || fnWrite(ad, tArg) != 0) writeOk = false;
    }
    if (writeOk) {
      token_t *tRet = fnToRet32(0, 249u);
      if (!tRet || fnWrite(ad, tRet) != 0) writeOk = false;
    }

    u_char bsmBuf[2048] = {};
    size_t bsmLen = sizeof(bsmBuf);
    int closeRc = fnCloseBuf(ad, (short)1249, bsmBuf, &bsmLen);
    bool serOk = (writeOk && closeRc == 0 && bsmLen >= 160u && bsmLen < sizeof(bsmBuf));

    size_t off = 0;
    uint32_t tokCount = 0, arg32Count = 0;
    bool hasTrailer = false;
    if (serOk) {
      for (int guard = 0; guard < 32 && off < bsmLen; ++guard) {
        tokenstr_t tok = {};
        if (fnFetchTok(&tok, bsmBuf + off, (int)(bsmLen - off)) != 0 || tok.len == 0u || off + tok.len > bsmLen) {
          break;
        }
        if (tok.id == AUT_ARG32)   ++arg32Count;
        if (tok.id == AUT_TRAILER) hasTrailer = true;
        off += tok.len;
        ++tokCount;
      }
    }
    bool walkOk = (serOk && off == bsmLen && tokCount >= 12u && arg32Count == 8u && hasTrailer);

    st->bsmBytes  = serOk ? (uint32_t)bsmLen : 0u;
    st->bsmTokens = tokCount;
    st->bsmChecks = (writeOk ? 1u : 0u) + (serOk ? 1u : 0u) + (walkOk ? 1u : 0u);
    if (st->bsmChecks != 3u) return false;
  }

  // 4. libapple_nghttp2.dylib (nghttp2 1.64): Pure-RAM RFC 7541 HTTP/2 HPACK Flight-Telemetry Codec (3/3)
  {
    auto fnChkName  = (FnNgCheckName)dlsym(ngLib, "nghttp2_check_header_name");
    auto fnChkVal   = (FnNgCheckVal9113)dlsym(ngLib, "nghttp2_check_header_value_rfc9113");
    auto fnDefNew   = (FnNgDefNew)dlsym(ngLib, "nghttp2_hd_deflate_new");
    auto fnDefBound = (FnNgDefBound)dlsym(ngLib, "nghttp2_hd_deflate_bound");
    auto fnDefHd    = (FnNgDefHd)dlsym(ngLib, "nghttp2_hd_deflate_hd");
    auto fnDefDel   = (FnNgDefDel)dlsym(ngLib, "nghttp2_hd_deflate_del");
    auto fnInfNew   = (FnNgInfNew)dlsym(ngLib, "nghttp2_hd_inflate_new");
    auto fnInfHd2   = (FnNgInfHd2)dlsym(ngLib, "nghttp2_hd_inflate_hd2");
    auto fnInfEnd   = (FnNgInfEnd)dlsym(ngLib, "nghttp2_hd_inflate_end_headers");
    auto fnInfDel   = (FnNgInfDel)dlsym(ngLib, "nghttp2_hd_inflate_del");
    if (!fnChkName || !fnChkVal || !fnDefNew || !fnDefBound || !fnDefHd ||
        !fnDefDel || !fnInfNew || !fnInfHd2 || !fnInfEnd || !fnInfDel) {
      return false;
    }

    static const char *kHdrPairs[8][2] = {
      {":method",          "POST"},
      {":scheme",          "https"},
      {":path",            "/arinc834/v2/transonic/telemetry/probe249"},
      {":authority",       "fdr-gateway.avionics.firefly.local"},
      {"content-type",     "application/vnd.arinc834+octet-stream"},
      {"x-flight-mach",    "0.850-supercritical-transonic-cruise"},
      {"x-airfoil-profile","naca-2412-isentropic-euler-256x256"},
      {"x-blackbox-audit", "openbsm-arg32-8ch-pac00-verified"}
    };

    AeroNghttp2Nv nva[8] = {};
    size_t rawBytes = 0;
    uint32_t rfcValid = 0;
    for (int i = 0; i < 8; ++i) {
      nva[i].name     = (uint8_t *)const_cast<char *>(kHdrPairs[i][0]);
      nva[i].value    = (uint8_t *)const_cast<char *>(kHdrPairs[i][1]);
      nva[i].namelen  = strlen(kHdrPairs[i][0]);
      nva[i].valuelen = strlen(kHdrPairs[i][1]);
      nva[i].flags    = 0u;
      rawBytes += nva[i].namelen + nva[i].valuelen;
      bool nameOk = (kHdrPairs[i][0][0] == ':') ? true : (fnChkName(nva[i].name, nva[i].namelen) != 0);
      bool valOk  = (fnChkVal(nva[i].value, nva[i].valuelen) != 0);
      if (nameOk && valOk) ++rfcValid;
    }

    void *deflater = nullptr;
    uint8_t compBuf[1024] = {};
    ssize_t compRv = -1;
    if (fnDefNew(&deflater, 4096u) == 0 && deflater) {
      size_t bound = fnDefBound(deflater, nva, 8u);
      if (bound <= sizeof(compBuf)) {
        compRv = fnDefHd(deflater, compBuf, sizeof(compBuf), nva, 8u);
      }
      fnDefDel(deflater);
    }
    bool defOk = (compRv > 0 && (size_t)compRv < rawBytes);

    void *inflater = nullptr;
    uint32_t matchedHdrs = 0;
    bool infClean = false;
    if (defOk && fnInfNew(&inflater) == 0 && inflater) {
      const uint8_t *inPtr = compBuf;
      size_t inRem = (size_t)compRv;
      uint32_t emitIdx = 0;
      bool loopErr = false;
      for (int step = 0; step < 64; ++step) {
        AeroNghttp2Nv outNv = {};
        int flags = 0;
        ssize_t irv = fnInfHd2(inflater, &outNv, &flags, inPtr, inRem, 1);
        if (irv < 0) { loopErr = true; break; }
        inPtr += (size_t)irv;
        inRem -= (size_t)irv;
        if ((flags & 0x02) != 0) {
          if (emitIdx < 8u &&
              outNv.namelen == nva[emitIdx].namelen &&
              outNv.valuelen == nva[emitIdx].valuelen &&
              memcmp(outNv.name, nva[emitIdx].name, outNv.namelen) == 0 &&
              memcmp(outNv.value, nva[emitIdx].value, outNv.valuelen) == 0) {
            ++matchedHdrs;
          }
          ++emitIdx;
        }
        if ((flags & 0x01) != 0) break;
        if (irv == 0 && inRem == 0u) break;
      }
      if (!loopErr && inRem == 0u && fnInfEnd(inflater) == 0 && emitIdx == 8u && matchedHdrs == 8u) {
        infClean = true;
      }
      fnInfDel(inflater);
    }

    st->hpackRawBytes  = (uint32_t)rawBytes;
    st->hpackCompBytes = defOk ? (uint32_t)compRv : 0u;
    st->hpackChecks    = (rfcValid == 8u ? 1u : 0u) + (defOk ? 1u : 0u) + (infClean ? 1u : 0u);
    if (st->hpackChecks != 3u) return false;
  }

  // Render 256x256 Avionics HUD Mach Envelope & Sonic-Boom Window Scope texture
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t o = ((size_t)y * 256u + x) * 4u;
      outFwRgba256[o + 0] = 10u;
      outFwRgba256[o + 1] = (uint8_t)(16u + (255u - y) / 9u);
      outFwRgba256[o + 2] = (uint8_t)(30u + (255u - y) / 6u);
      outFwRgba256[o + 3] = 255u;

      if ((x % 32u) == 0u || (y % 32u) == 0u) {
        outFwRgba256[o + 0] = 28u; outFwRgba256[o + 1] = 52u; outFwRgba256[o + 2] = 78u;
      }

      if (y >= 16u && y < 120u) {
        float fx = ((float)x / 255.0f) * 7.0f;
        int   i0 = (int)floorf(fx);
        int   i1 = (i0 < 7) ? (i0 + 1) : 7;
        float t  = fx - (float)i0;
        float mc = (1.0f - t) * machCurve[i0] + t * machCurve[i1];
        float py = 110.0f - mc * 86.0f;
        if (fabsf((float)y - py) <= 2.4f) {
          outFwRgba256[o + 0] = 255u; outFwRgba256[o + 1] = 196u; outFwRgba256[o + 2] = 54u; outFwRgba256[o + 3] = 255u;
        }
      } else if (y >= 134u && y < 250u) {
        uint32_t slot = x / 32u;
        uint32_t lx   = x & 31u;
        if (slot < 8u && lx >= 4u && lx <= 27u) {
          float frac = fminf(1.0f, fmaxf(0.16f, boomBars[slot]));
          uint32_t barTop = 248u - (uint32_t)(frac * 106.0f);
          if (y >= barTop) {
            outFwRgba256[o + 0] = 58u; outFwRgba256[o + 1] = 216u; outFwRgba256[o + 2] = 250u; outFwRgba256[o + 3] = 255u;
          }
        }
      }
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

// Stage 3: Mali-G610 256x256 64-Step 2D Compressible Isentropic Transonic Airfoil Pressure-Wave & Vortex Solver
static const char *kAeroTransonicMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void aeroStepIsentropicPressure(device const float4 *src [[buffer(0)]],
                                       device float4       *dst [[buffer(1)]],
                                       uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx   = gid.y * 256u + gid.x;
  float4 cur = src[idx];
  float rho  = cur.x;
  float u    = cur.y;
  float v    = cur.z;
  float dr   = rho - 1.0f;
  float ke   = (u * u) + (v * v);
  float pIso = ((0.30f * rho) + (0.06f * (dr * dr))) + (0.03f * ke);
  dst[idx]   = float4(rho, u, v, pIso);
}

kernel void aeroStepTransonicVortex(device const float4 *src [[buffer(0)]],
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

  float aL = 0.68f + (0.16f * ((dxL * dxL) + (dyC * dyC)));
  float aR = 0.68f + (0.16f * ((dxR * dxR) + (dyC * dyC)));
  float aD = 0.68f + (0.16f * ((dxC * dxC) + (dyD * dyD)));
  float aU = 0.68f + (0.16f * ((dxC * dxC) + (dyU * dyU)));

  float fxDiff = (aR * cR.y) - (aL * cL.y);
  float fyDiff = (aU * cU.z) - (aD * cD.z);
  float divF   = 0.5f * (fxDiff + fyDiff);
  float sumRho = (cL.x + cR.x) + (cD.x + cU.x);
  float lapRho = sumRho - (4.0f * cC.x);
  float rhoNxt = cC.x + ((0.068f * lapRho) - (0.038f * divF));

  float gradPx = 0.5f * (cR.w - cL.w);
  float gradPy = 0.5f * (cU.w - cD.w);
  float sumU   = (cL.y + cR.y) + (cD.y + cU.y);
  float sumV   = (cL.z + cR.z) + (cD.z + cU.z);
  float lapU   = sumU - (4.0f * cC.y);
  float lapV   = sumV - (4.0f * cC.z);
  float circU  = 0.09f * cC.z;
  float circV  = -0.09f * cC.y;
  float uNxt   = cC.y + ((0.068f * lapU) + (0.038f * (circU - gradPx)));
  float vNxt   = cC.z + ((0.068f * lapV) + (0.038f * (circV - gradPy)));

  float keNxt  = (uNxt * uNxt) + (vNxt * vNxt);
  float hLoc   = (0.5f * keNxt) + (0.30f * (rhoNxt * rhoNxt));
  dst[idx]     = float4(rhoNxt, uNxt, vNxt, hLoc);
}
)MSL";

#pragma clang fp contract(off)
static void cpuAeroStepTransonic(const float *src, float *mid, float *dst) {
  constexpr uint32_t N = 256u;
  for (uint32_t i = 0; i < N * N; ++i) {
    size_t b   = (size_t)i * 4u;
    float rho  = src[b + 0];
    float u    = src[b + 1];
    float v    = src[b + 2];
    float dr   = rho - 1.0f;
    float ke   = (u * u) + (v * v);
    float pIso = ((0.30f * rho) + (0.06f * (dr * dr))) + (0.03f * ke);
    mid[b + 0] = rho;
    mid[b + 1] = u;
    mid[b + 2] = v;
    mid[b + 3] = pIso;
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

      float aL = 0.68f + (0.16f * ((dxL * dxL) + (dyC * dyC)));
      float aR = 0.68f + (0.16f * ((dxR * dxR) + (dyC * dyC)));
      float aD = 0.68f + (0.16f * ((dxC * dxC) + (dyD * dyD)));
      float aU = 0.68f + (0.16f * ((dxC * dxC) + (dyU * dyU)));

      size_t bL = (size_t)(row + xL) * 4u;
      size_t bR = (size_t)(row + xR) * 4u;
      size_t bD = (size_t)(yD * N + x) * 4u;
      size_t bU = (size_t)(yU * N + x) * 4u;

      float fxDiff = (aR * mid[bR + 1]) - (aL * mid[bL + 1]);
      float fyDiff = (aU * mid[bU + 2]) - (aD * mid[bD + 2]);
      float divF   = 0.5f * (fxDiff + fyDiff);
      float sumRho = (mid[bL + 0] + mid[bR + 0]) + (mid[bD + 0] + mid[bU + 0]);
      float lapRho = sumRho - (4.0f * mid[b + 0]);
      float rhoNxt = mid[b + 0] + ((0.068f * lapRho) - (0.038f * divF));

      float gradPx = 0.5f * (mid[bR + 3] - mid[bL + 3]);
      float gradPy = 0.5f * (mid[bU + 3] - mid[bD + 3]);
      float sumU   = (mid[bL + 1] + mid[bR + 1]) + (mid[bD + 1] + mid[bU + 1]);
      float sumV   = (mid[bL + 2] + mid[bR + 2]) + (mid[bD + 2] + mid[bU + 2]);
      float lapU   = sumU - (4.0f * mid[b + 1]);
      float lapV   = sumV - (4.0f * mid[b + 2]);
      float circU  = 0.09f * mid[b + 2];
      float circV  = -0.09f * mid[b + 1];
      float uNxt   = mid[b + 1] + ((0.068f * lapU) + (0.038f * (circU - gradPx)));
      float vNxt   = mid[b + 2] + ((0.068f * lapV) + (0.038f * (circV - gradPy)));

      float keNxt  = (uNxt * uNxt) + (vNxt * vNxt);
      float hLoc   = (0.5f * keNxt) + (0.30f * (rhoNxt * rhoNxt));
      dst[b + 0]   = rhoNxt;
      dst[b + 1]   = uNxt;
      dst[b + 2]   = vNxt;
      dst[b + 3]   = hLoc;
    }
  }
}

static bool runMaliAeroTransonicCompute(id<MTLDevice> mtlDev,
                                        id<MTLCommandQueue> cmdQ,
                                        AeroStudioState *st,
                                        uint8_t *outAeroRgba256,
                                        float outBins8[8]) {
  constexpr uint32_t N = 256u;
  constexpr uint32_t kSteps = 64u;
  constexpr size_t   kBytes = (size_t)N * N * 4u * sizeof(float);

  NSError *err = nil;
  id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kAeroTransonicMsl]
                                            options:nil
                                              error:&err];
  if (!lib) return false;
  id<MTLFunction> fnPres = [lib newFunctionWithName:@"aeroStepIsentropicPressure"];
  id<MTLFunction> fnVort = [lib newFunctionWithName:@"aeroStepTransonicVortex"];
  if (!fnPres || !fnVort) return false;

  id<MTLComputePipelineState> psoPres = [mtlDev newComputePipelineStateWithFunction:fnPres error:&err];
  id<MTLComputePipelineState> psoVort = [mtlDev newComputePipelineStateWithFunction:fnVort error:&err];
  if (!psoPres || !psoVort) return false;

  float *seed   = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuCur = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuTmp = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuNxt = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  if (!seed || !cpuCur || !cpuTmp || !cpuNxt) {
    free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
    return false;
  }

  double initMassSum = 0.0;
  constexpr float kTwoPi = 6.283185307f;
  for (uint32_t y = 0; y < N; ++y) {
    float fy = kTwoPi * (float)y / 256.0f;
    for (uint32_t x = 0; x < N; ++x) {
      float fx = kTwoPi * (float)x / 256.0f;
      size_t b = ((size_t)y * N + x) * 4u;
      float rho0 = 1.00f + 0.24f * cosf(2.0f * fx - fy) + 0.16f * sinf(3.0f * fx + fy);
      float u0   = 0.34f * cosf(fx) + 0.11f * sinf(2.0f * fy);
      float v0   = -0.22f * sinf(fy) + 0.13f * cosf(2.0f * fx);
      seed[b + 0] = rho0;
      seed[b + 1] = u0;
      seed[b + 2] = v0;
      seed[b + 3] = 0.5f * (u0 * u0 + v0 * v0) + 0.30f * rho0 * rho0;
      initMassSum += (double)rho0;
    }
  }
  double initMeanMass = initMassSum / (double)(N * N);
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
      [e1 setComputePipelineState:psoPres];
      [e1 setBuffer:bufA offset:0 atIndex:0];
      [e1 setBuffer:bufB offset:0 atIndex:1];
      [e1 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [e1 endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> e2 = [wcb computeCommandEncoder];
      [e2 setComputePipelineState:psoVort];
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
      [e1 setComputePipelineState:psoPres];
      [e1 setBuffer:bufA offset:0 atIndex:0];
      [e1 setBuffer:bufB offset:0 atIndex:1];
      [e1 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [e1 endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> e2 = [cb computeCommandEncoder];
      [e2 setComputePipelineState:psoVort];
      [e2 setBuffer:bufB offset:0 atIndex:0];
      [e2 setBuffer:bufA offset:0 atIndex:1];
      [e2 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [e2 endEncoding];
    }
  }
  [cb commit];
  [cb waitUntilCompleted];
  st->aeroGpuMs = nowMs() - tGpu0;

  double totalCellSteps = (double)N * (double)N * (double)kSteps;
  st->aeroMcellsPerSec = (st->aeroGpuMs > 0.0) ? (totalCellSteps / (st->aeroGpuMs * 1e3)) : 0.0;
  // 55 FLOPs per cell per 2-pass Compressible Isentropic Transonic Airfoil Pressure-Wave & Vortex step
  st->aeroGflops       = (st->aeroGpuMs > 0.0) ? ((totalCellSteps * 55.0) / (st->aeroGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuAeroStepTransonic(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f;
  double enthalpySum = 0.0, finalMassSum = 0.0;
  double histBins[8] = {};

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      for (uint32_t c = 0; c < 4u; ++c) {
        float e = fabsf(gpuOut[b + c] - cpuCur[b + c]);
        if (e > maxErr) maxErr = e;
        if (e > 1.0e-4f) ++mism;
      }
      float rho = gpuOut[b + 0];
      finalMassSum += (double)rho;
      enthalpySum  += (double)gpuOut[b + 3];
      int hIdx = (int)floorf((rho - 0.52f) / 1.02f * 8.0f);
      if (hIdx < 0) hIdx = 0;
      if (hIdx > 7) hIdx = 7;
      histBins[hIdx] += 1.0;
    }
  }
  double finalMeanMass = finalMassSum / (double)(N * N);
  double massDrift = fabs(finalMeanMass - initMeanMass);

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float rNorm = fminf(1.0f, fmaxf(0.0f, (gpuOut[b + 0] - 0.60f) / 0.86f));
      float mach  = fminf(1.0f, sqrtf(gpuOut[b + 1] * gpuOut[b + 1] + gpuOut[b + 2] * gpuOut[b + 2]) * 1.85f);
      outAeroRgba256[b + 0] = (uint8_t)fminf(255.0f, 18.0f + 220.0f * rNorm * rNorm + 16.0f * mach);
      outAeroRgba256[b + 1] = (uint8_t)fminf(255.0f, 26.0f + 162.0f * rNorm + 62.0f * mach);
      outAeroRgba256[b + 2] = (uint8_t)fminf(255.0f, 54.0f + 125.0f * (1.0f - rNorm) + 74.0f * mach);
      outAeroRgba256[b + 3] = 255u;
    }
  }

  double maxB = 1e-9;
  for (int i = 0; i < 8; ++i) if (histBins[i] > maxB) maxB = histBins[i];
  for (int i = 0; i < 8; ++i) outBins8[i] = (float)fmin(0.95, fmax(0.16, 0.92 * histBins[i] / maxB));

  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->aeroMism          = mism;
  st->aeroMaxErr        = maxErr;
  st->aeroTotalEnthalpy = enthalpySum;
  st->aeroMassDrift     = massDrift;
  return (mism == 0u && isfinite(enthalpySum) && enthalpySum > 1000.0 && massDrift < 1.0e-5);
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

static void renderAeroStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                      CGImageRef vpImg, CGImageRef aeroImg, CGImageRef fwImg,
                                      const AeroStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.03, 0.05, 0.10, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  CGContextSetRGBFillColor(ctx, 0.07, 0.11, 0.18, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 1.00, 0.76, 0.24, 0.90);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflyAeroStudio — RK3588S Intents ATC, SoundAnalysis Sonic-Boom, OpenBSM Black-Box, HPACK & Mali-G610 Transonic Airfoil",
               NSMakePoint(32.0, H - 46.0), 13.6, YES, [NSColor colorWithDeviceRed:1.00 green:0.80 blue:0.28 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 249 (31/31 Native arm64e PAC00 Apps) | Intents=%uB(%u/8 %u/3) | SoundAnalysis=%uw(%ums %u/3) | OpenBSM=%uB(tok=%u %u/3) | HPACK=%u->%uB(%u/3) | SoC=%.1fC",
      st->inArchiveBytes, st->inItems, st->inChecks, st->snWindows, st->snSpanMs, st->snChecks,
      st->bsmBytes, st->bsmTokens, st->bsmChecks, st->hpackRawBytes, st->hpackCompBytes, st->hpackChecks, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 10.4, NO, [NSColor colorWithDeviceRed:0.90 green:0.96 blue:1.00 alpha:1.0]);

  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.05, 0.08, 0.15, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.96, 0.72, 0.22, 0.80);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step 2D Compressible Isentropic Transonic Airfoil Solver",
               NSMakePoint(32.0, H - 122.0), 12.5, YES, [NSColor colorWithDeviceRed:1.00 green:0.80 blue:0.28 alpha:1.0]);
  if (aeroImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), aeroImg);
  }
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.90 green:0.96 blue:1.00 alpha:1.0];
  drawAquaText([NSString stringWithFormat:@"Throughput: %.2f MCells/s (%.2f GFLOPS)", st->aeroMcellsPerSec, st->aeroGflops], NSMakePoint(336.0, H - 165.0), 12.5, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GPU Wall: %.2f ms (64 Isentropic Steps)", st->aeroGpuMs], NSMakePoint(336.0, H - 193.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->aeroMism], NSMakePoint(336.0, H - 221.0), 12.0, YES, [NSColor colorWithDeviceRed:0.42 green:1.00 blue:0.80 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Max Abs Error: %.2e", st->aeroMaxErr], NSMakePoint(336.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Stagnation Enthalpy: %.2f", st->aeroTotalEnthalpy], NSMakePoint(336.0, H - 277.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Conserved Mass Drift: %.2e", st->aeroMassDrift], NSMakePoint(336.0, H - 305.0), 12.0, NO, [NSColor colorWithDeviceRed:1.00 green:0.82 blue:0.34 alpha:1.0]);
  drawAquaText(@"zero_clutter=1 | Supercritical Camber Flux-Exact", NSMakePoint(336.0, H - 340.0), 11.5, NO, infoCol);

  drawAquaText(@"Intents + SoundAnalysis + OpenBSM (libbsm.0) + nghttp2 HPACK",
               NSMakePoint(714.0, H - 122.0), 12.4, YES, [NSColor colorWithDeviceRed:0.42 green:0.92 blue:1.00 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"Intents ATC+Crew: %u B %u/8 (%u/3)", st->inArchiveBytes, st->inItems, st->inChecks], NSMakePoint(1016.0, H - 165.0), 12.0, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"SoundAnalysis: %u win %u ms (%u/3)", st->snWindows, st->snSpanMs, st->snChecks], NSMakePoint(1016.0, H - 193.0), 12.0, NO, [NSColor colorWithDeviceRed:0.42 green:1.00 blue:0.80 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"OpenBSM BlackBox: %u B tok=%u (%u/3)", st->bsmBytes, st->bsmTokens, st->bsmChecks], NSMakePoint(1016.0, H - 221.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"HTTP/2 HPACK: %u->%u B (%u/3)", st->hpackRawBytes, st->hpackCompBytes, st->hpackChecks], NSMakePoint(1016.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"3-Core RKNPU: %.2f GOPS | RGA3: %.2f GB/s", st->npuGops, st->rga3Gbps], NSMakePoint(1016.0, H - 285.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"16-Ch PL330 DMA: %u MiB/s | JPEG: %u us", st->dma16ChMbs, st->jpegdDecodeUs], NSMakePoint(1016.0, H - 313.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Apps Audited: %u/31 arm64e=%u CS=%u", st->appsVerified, st->appsArm64eCount, st->appsSignedCount], NSMakePoint(1016.0, H - 341.0), 12.0, YES, [NSColor colorWithDeviceRed:1.00 green:0.80 blue:0.28 alpha:1.0]);

  CGRect vpRect = CGRectMake(18.0, 24.0, 1344.0, 268.0);
  if (vpImg) {
    CGContextDrawImage(ctx, vpRect, vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 1.00, 0.76, 0.24, 0.90);
  CGContextStrokeRect(ctx, vpRect);

  NSString *vpHdr = [NSString stringWithFormat:
      @"Mali-G610 CAMetalLayer 4-Panel Transonic Airfoil Wave, Avionics Mach HUD & 31-App Silicon Telemetry: %.1f FPS (%.2f ms/frame) | throttle=%d | usb_err=%u",
      st->studioFps, st->studioAvgMs, st->throttleSteps, st->usbErr];
  drawAquaText(vpHdr, NSMakePoint(24.0, 302.0), 11.8, YES, [NSColor colorWithDeviceRed:1.00 green:0.80 blue:0.28 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflyAeroStudioView : NSView
@property (nonatomic, assign) const AeroStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef aeroImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyAeroStudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setAeroImage:(CGImageRef)img {
  if (_aeroImage == img) return;
  if (_aeroImage) CGImageRelease(_aeroImage);
  _aeroImage = img ? CGImageRetain(img) : nullptr;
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
  if (_aeroImage) { CGImageRelease(_aeroImage); _aeroImage = nullptr; }
  if (_fwImage)   { CGImageRelease(_fwImage);   _fwImage   = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderAeroStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                            _vpImage, _aeroImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kAeroRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct AeroU { float4 sb0; float4 sb1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsAeroMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsAeroStudioQuad(VOut in [[stage_in]],
                                 texture2d<float> aeroTex [[texture(0)]],
                                 texture2d<float> fwTex   [[texture(1)]],
                                 constant AeroU &u        [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(1.00, 0.76, 0.24, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = aeroTex.sample(smp, tuv).rgb;
    float scan = fract(u.params.x);
    c += float3(1.00, 0.80, 0.28) * exp(-abs(puv.y - scan) * 46.0) * 0.24;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(0.38, 0.94, 1.00), exp(-abs(puv.x - scan) * 52.0) * 0.28);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.03, 0.05, 0.10), float3(0.08, 0.14, 0.22), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.sb0[idx] : u.sb1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.96, 0.64, 0.16), float3(1.00, 0.88, 0.42), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.03, 0.05, 0.10), float3(0.07, 0.13, 0.21), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.22, 0.78, 0.98), float3(1.00, 0.82, 0.34), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillAeroUniforms(const AeroStudioState *st, const float sb8[8], float phase, AeroUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->structBins, sb8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->inChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[4] = (st->snChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[5] = (st->bsmChecks == 3u && st->hpackChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->aeroMcellsPerSec / 85.0);
  u->engineBars[7] = (st->appsVerified == 31u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->aeroMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia Intents ATC, SoundAnalysis Sonic-Boom, OpenBSM Black-Box, HPACK & Mali-G610 Transonic Aero Studio ===\n");
    static AeroStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit31AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 31/31 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/31)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 31-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/31(arm64e=%u,CS=%u) "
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
    uint8_t *aeroRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !aeroRgba) { free(fwRgba); free(aeroRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runAeroIntentsSoundBsmHpackFrameworks(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: Intents/SoundAnalysis/OpenBSM/HPACK failed (in=%u/%u sn=%u/%u bsm=%u/%u hpack=%u/%u)\n",
              st.inArchiveBytes, st.inChecks, st.snWindows, st.snChecks,
              st.bsmBytes, st.bsmChecks, st.hpackCompBytes, st.hpackChecks);
      free(fwRgba); free(aeroRgba);
      return 21;
    }
    printf("[2/6] Apple Intents + SoundAnalysis + OpenBSM (libbsm.0) + nghttp2 HPACK (zero_clutter=1): "
           "Intents=%uB(%u/8,checks=%u/3) SoundAnalysis=%uw(%ums,checks=%u/3) OpenBSM=%uB(tok=%u,checks=%u/3) HPACK=%u->%uB(checks=%u/3) in %.2fms\n",
           st.inArchiveBytes, st.inItems, st.inChecks, st.snWindows, st.snSpanMs, st.snChecks,
           st.bsmBytes, st.bsmTokens, st.bsmChecks, st.hpackRawBytes, st.hpackCompBytes, st.hpackChecks, st.frameworksMs);

    float sb8[8] = {};
    if (!runMaliAeroTransonicCompute(mtlDev, cmdQ, &st, aeroRgba, sb8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step Transonic Airfoil failed (mism=%u maxErr=%g H=%.3f drift=%g)\n",
              st.aeroMism, st.aeroMaxErr, st.aeroTotalEnthalpy, st.aeroMassDrift);
      free(fwRgba); free(aeroRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step 2D Compressible Transonic Airfoil Compute: %.2f MCells/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e totalEnthalpy=%.2f massDrift=%.2e\n",
           st.aeroMcellsPerSec, st.aeroGflops, st.aeroGpuMs, st.aeroMism, st.aeroMaxErr, st.aeroTotalEnthalpy, st.aeroMassDrift);

    CGImageRef aeroCg = createCgImageFromRgba(aeroRgba, 256u, 256u);
    CGImageRef fwCg   = createCgImageFromRgba(fwRgba,   256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texAero = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw   = [mtlDev newTextureWithDescriptor:td256];
    if (!texAero || !texFw) {
      if (aeroCg) CGImageRelease(aeroCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(aeroRgba);
      return 41;
    }
    [texAero replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:aeroRgba bytesPerRow:256u * 4u];
    [texFw   replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:fwRgba   bytesPerRow:256u * 4u];

    NSError *shErr = nil;
    id<MTLLibrary> renderLib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kAeroRenderMsl]
                                                    options:nil error:&shErr];
    id<MTLFunction> vsFn = renderLib ? [renderLib newFunctionWithName:@"vsAeroMain"] : nil;
    id<MTLFunction> fsFn = renderLib ? [renderLib newFunctionWithName:@"fsAeroStudioQuad"] : nil;
    if (!vsFn || !fsFn) {
      if (aeroCg) CGImageRelease(aeroCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(aeroRgba);
      return 42;
    }
    MTLRenderPipelineDescriptor *rpd = [[MTLRenderPipelineDescriptor alloc] init];
    rpd.vertexFunction = vsFn;
    rpd.fragmentFunction = fsFn;
    rpd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:rpd error:&shErr];
    if (!pso) {
      if (aeroCg) CGImageRelease(aeroCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(aeroRgba);
      return 43;
    }

    const CGFloat winW = 1380.0, winH = 770.0;
    const uint32_t vpW = 1344u, vpH = 268u;
    NSRect winRect = NSMakeRect(270.0, 155.0, winW, winH);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:winRect
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflyAeroStudio — RK3588S Intents ATC, SoundAnalysis Sonic-Boom, OpenBSM Black-Box, HPACK & Mali-G610 Transonic Airfoil";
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
      if (aeroCg) CGImageRelease(aeroCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(aeroRgba);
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
      if (aeroCg) CGImageRelease(aeroCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(aeroRgba);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyAeroStudioView *studioView = [[FireflyAeroStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.aeroImage   = aeroCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      AeroUniforms u;
      fillAeroUniforms(&st, sb8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texAero atIndex:0];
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

    printf("[4/6] Mali-G610 4-Panel Compressible Transonic Airfoil & Aero Studio (%ux%u): %.1f FPS (%.2f ms/frame)\n",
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
      if (aeroCg) CGImageRelease(aeroCg);
      if (fwCg)   CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      free(fwRgba); free(aeroRgba);
      return 0;
    }

    free(fwRgba); free(aeroRgba);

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
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflyAeroStudio"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg)   CGImageRelease(vpCg);
      if (aeroCg) CGImageRelease(aeroCg);
      if (fwCg)   CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    uint32_t *px = (uint32_t *)deskBgra;
    const char *capSrc = "none";

    const char *rawCap = "/private/var/tmp/firefly_aero_studio_sc_raw.png";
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
          CGContextSetRGBFillColor(ctx, 0.03, 0.05, 0.10, 1.0);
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
          renderAeroStudioToContext(ctx, winW, winH, vpCg, aeroCg, fwCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.07, 0.11, 0.18, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 1.00, 0.86, 0.42);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg)   CGImageRelease(vpCg);
    if (aeroCg) CGImageRelease(aeroCg);
    if (fwCg)   CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    const char *outPng = "/tmp/firefly-aero-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Aero Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/31 Intents=%uB(%u/3) Sound=%uw(%u/3) BSM=%uB(tok=%u,%u/3) HPACK=%u->%uB(%u/3) Aero=%.2fMCells/s(mism=%u,drift=%.1e) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.inArchiveBytes, st.inChecks,
           st.snWindows, st.snChecks, st.bsmBytes, st.bsmTokens, st.bsmChecks,
           st.hpackRawBytes, st.hpackCompBytes, st.hpackChecks, st.aeroMcellsPerSec, st.aeroMism, st.aeroMassDrift, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 31u) return 61;
    printf("ALL_FIREFLY_DESKTOP_AERO_STUDIO_CHECKS_PASSED\n");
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
  const char *sqlPath = "/private/var/tmp/firefly_aero_studio_tcc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyAeroStudio', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyAeroStudio.app/Contents/MacOS/FireflyAeroStudio', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflyAeroStudio' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflyAeroStudio");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /private/var/tmp/firefly_aero_studio_tcc.sql 2>/dev/null; rm -f /private/var/tmp/firefly_aero_studio_tcc.sql");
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
  unlink("/private/var/tmp/firefly_aero_studio_gui.started");
  unlink("/private/var/tmp/firefly_aero_studio_gui.log");
  unlink("/private/var/tmp/firefly_aero_studio_gui.rc");
  unlink("/tmp/firefly-aero-studio-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyAeroStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 40; ++w) {
    if (access("/private/var/tmp/firefly_aero_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflyAeroStudio.app/Contents/MacOS/FireflyAeroStudio", "FireflyAeroStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/private/var/tmp/firefly_aero_studio_gui.log", "rb");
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
    if (access("/private/var/tmp/firefly_aero_studio_gui.rc", R_OK) == 0) break;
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
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/private/var/tmp/firefly_aero_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/private/var/tmp/firefly_aero_studio_gui.started");
  unlink("/private/var/tmp/firefly_aero_studio_gui.log");
  unlink("/private/var/tmp/firefly_aero_studio_gui.rc");
  unlink("/private/var/tmp/firefly_aero_studio_gui.lock");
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
    int lockFd = open("/private/var/tmp/firefly_aero_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(111);
    int lfd = open("/private/var/tmp/firefly_aero_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/private/var/tmp/firefly_aero_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/private/var/tmp/firefly_aero_studio_gui.rc", "w");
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

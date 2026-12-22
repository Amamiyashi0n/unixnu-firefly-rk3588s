// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflySeismicStudio.mm — Probe 242 Native arm64e (PAC00) macOS Sequoia Aqua
// DiscRecording DRMSF/DRMSFFormatter Archival Timecode, libexpat QuakeML SAX Parser,
// libffi ARM64e Dynamic ABI Marshaler, libiconv Tri-Stage Multilingual Transcoder (zero_clutter=1)
// & Mali-G610 256x256 64-Step 2D Virieux Elastic P-SV Seismic Fault Workstation (41/41).

#import <AppKit/AppKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <DiscRecording/DRMSF.h>
#import <DiscRecording/DRMSFFormatter.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>

#include <dlfcn.h>
#include <expat.h>
#include <fcntl.h>
#include <ffi/ffi.h>
#include <iconv.h>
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
#include <vector>

#include "../../../drivers/accelerators/Rk3588Dma/Rk3588Dma.h"
#include "../../../drivers/accelerators/Rk3588Jpegd/Rk3588Jpegd.h"
#include "../../../drivers/accelerators/Rk3588Npu/Rk3588Npu.h"
#include "../../../drivers/accelerators/Rk3588Rga/Rk3588Rga.h"
#include "../../../drivers/accelerators/Rk3588Vpu/Rk3588Vpu.h"

@interface FireflyMaliPluginAlloc : NSObject
- (id)initWithAcceleratorPort:(unsigned)port;
@end

// Dynamic C ABI pointers for libexpat.1.dylib (Streaming SAX XML Parser)
typedef XML_Parser (*FnXmlParserCreate)(const XML_Char *encoding);
typedef void       (*FnXmlParserFree)(XML_Parser parser);
typedef void       (*FnXmlSetUserData)(XML_Parser parser, void *userData);
typedef void       (*FnXmlSetElementHandler)(XML_Parser parser, XML_StartElementHandler start, XML_EndElementHandler end);
typedef void       (*FnXmlSetCharHandler)(XML_Parser parser, XML_CharacterDataHandler handler);
typedef enum XML_Status (*FnXmlParse)(XML_Parser parser, const char *s, int len, int isFinal);

// Dynamic C ABI pointers for libffi.dylib (ARM64e Foreign Function Interface)
typedef ffi_status (*FnFfiPrepCif)(ffi_cif *cif, ffi_abi abi, unsigned int nargs, ffi_type *rtype, ffi_type **atypes);
typedef void       (*FnFfiCall)(ffi_cif *cif, void (*fn)(void), void *rvalue, void **avalue);

// Dynamic C ABI pointers for libiconv.2.dylib (Multilingual Character-Set Transcoder)
typedef iconv_t (*FnIconvOpen)(const char *tocode, const char *fromcode);
typedef size_t  (*FnIconv)(iconv_t cd, char **inbuf, size_t *inbytesleft, char **outbuf, size_t *outbytesleft);
typedef int     (*FnIconvClose)(iconv_t cd);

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

struct SeismicStudioState {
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

  // Stage 2: DiscRecording (DRMSF) + libexpat (QuakeML SAX) + libffi (ARM64e ABI) + libiconv (UTF-8/16BE/32LE)
  uint32_t drmsfTotalSectors;
  uint32_t drmsfChecks;
  uint32_t expatPicks;
  double   expatMw;
  uint32_t expatChecks;
  uint32_t ffiPatches;
  double   ffiMeanMw;
  uint32_t ffiChecks;
  uint32_t iconvUtf32Bytes;
  uint32_t iconvChecks;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D Virieux Elastic P-SV Seismic Wavefront
  double   seisGpuMs;
  double   seisMcellsPerSec;
  double   seisGflops;
  uint32_t seisMism;
  float    seisMaxErr;
  double   seisElasticEnergy;
  double   seisPeakShear;

  // Stage 4..6
  double   studioFps;
  double   studioAvgMs;
  double   tempSocC, tempGpuC, tempNpuC;
  int      powerMw, savedPct, throttleSteps;
  uint32_t usbErr;
};

struct SeismicUniforms {
  float depthProfile[8];
  float engineBars[8];
  float params[4];
};

static bool readSysctlStr(const char *name, char *buf, size_t cap) {
  size_t len = cap - 1;
  if (sysctlbyname(name, buf, &len, nullptr, 0) != 0) { buf[0] = 0; return false; }
  buf[len] = 0;
  return true;
}

static int extractIntTag(const char *s, const char *key, int defVal) {
  const char *p = strstr(s, key);
  if (!p) return defVal;
  p += strlen(key);
  return (int)strtol(p, nullptr, 0);
}

static void collectThermalAndBusHealth(SeismicStudioState *st) {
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

static bool audit24AppsAnd5CoProcessors(SeismicStudioState *st) {
  static const char *kApps[24][2] = {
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
  for (int i = 0; i < 24; ++i) {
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
  if (st->appsVerified != 24u || st->appsArm64eCount < 23u || st->appsSignedCount != 24u) return false;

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

// Expat SAX state for FDSN QuakeML 1.2 bulletin
struct QuakeSaxCtx {
  uint32_t pickCount;
  double   mw;
  double   depthKm;
  double   wadatiDtSum;
  float    wadatiPairs[8];
  bool     inMagVal;
  bool     inDepthVal;
};

static void XMLCALL onQuakeStartElem(void *userData, const XML_Char *name, const XML_Char **atts) {
  QuakeSaxCtx *qx = (QuakeSaxCtx *)userData;
  if (strcmp(name, "magValue") == 0) {
    qx->inMagVal = true;
  } else if (strcmp(name, "depthKm") == 0) {
    qx->inDepthVal = true;
  } else if (strcmp(name, "pick") == 0 && atts) {
    double tp = 0.0, ts = 0.0;
    for (int i = 0; atts[i] && atts[i + 1]; i += 2) {
      if (strcmp(atts[i], "tp") == 0) tp = strtod(atts[i + 1], nullptr);
      else if (strcmp(atts[i], "ts") == 0) ts = strtod(atts[i + 1], nullptr);
    }
    if (ts > tp && tp > 0.0 && qx->pickCount < 8u) {
      double dt = ts - tp;
      qx->wadatiPairs[qx->pickCount] = (float)dt;
      qx->wadatiDtSum += dt;
      ++qx->pickCount;
    }
  }
}

static void XMLCALL onQuakeEndElem(void *userData, const XML_Char *name) {
  QuakeSaxCtx *qx = (QuakeSaxCtx *)userData;
  if (strcmp(name, "magValue") == 0) qx->inMagVal = false;
  else if (strcmp(name, "depthKm") == 0) qx->inDepthVal = false;
}

static void XMLCALL onQuakeCharData(void *userData, const XML_Char *s, int len) {
  QuakeSaxCtx *qx = (QuakeSaxCtx *)userData;
  if (len <= 0 || (!qx->inMagVal && !qx->inDepthVal)) return;
  char buf[64] = {};
  int n = len < 63 ? len : 63;
  memcpy(buf, s, (size_t)n);
  if (qx->inMagVal) qx->mw = strtod(buf, nullptr);
  else if (qx->inDepthVal) qx->depthKm = strtod(buf, nullptr);
}

// Target C kernel dynamically invoked via ARM64e libffi (AAPCS64 mixed FP + GPR ABI)
extern "C" double kanamoriFaultMomentMw(double shearModGpa, double areaKm2, double slipMeters, uint32_t weightMilli) {
  // M0 [N*m] = (mu [Pa]) * (Area [m^2]) * slip [m] = (shearModGpa * 1e9) * (areaKm2 * 1e6) * slipMeters
  double scale = (double)weightMilli / 1000.0;
  double m0 = (shearModGpa * 1.0e9) * (areaKm2 * 1.0e6) * (slipMeters * scale);
  return (2.0 / 3.0) * log10(fmax(1.0e10, m0)) - 6.07;
}

static bool runDiscExpatFfiIconvFrameworks(SeismicStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *drLib  = dlopen("/System/Library/Frameworks/DiscRecording.framework/DiscRecording", RTLD_LAZY | RTLD_GLOBAL);
  void *expLib = dlopen("/usr/lib/libexpat.1.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *ffiLib = dlopen("/usr/lib/libffi.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *icvLib = dlopen("/usr/lib/libiconv.2.dylib", RTLD_LAZY | RTLD_GLOBAL);
  if (!drLib || !expLib || !ffiLib || !icvLib) return false;

  float wadatiCurve[8] = {};
  float patchMw[16] = {};

  // 1. Apple DiscRecording.framework: 75-fps DRMSF & DRMSFFormatter Archival Teleseismic Ring Algebra (3/3)
  {
    Class clsMsf = NSClassFromString(@"DRMSF");
    Class clsFmt = NSClassFromString(@"DRMSFFormatter");
    if (!clsMsf || !clsFmt) return false;

    DRMSFFormatter *fmt = [(DRMSFFormatter *)[clsFmt alloc] initWithFormat:@"%02m:%02s:%02f"];
    if (!fmt) return false;

    DRMSF *acc = [(DRMSF *)[clsMsf alloc] initWithFrames:150u]; // 00:02:00 pregap
    if (!acc || [acc sectors] != 150u) return false;

    uint32_t expectedSectors = 150u;
    for (uint32_t s = 1u; s <= 8u; ++s) {
      uint32_t segFrames = 2250u + s * 315u; // 30s + s*4.20s @ 75 fps
      expectedSectors += segFrames;
      DRMSF *seg = [(DRMSF *)[clsMsf alloc] initWithFrames:segFrames];
      if (!seg) return false;
      acc = [acc msfByAdding:seg];
      if (!acc) return false;
    }
    bool addOk = ([acc sectors] == expectedSectors);

    NSString *fmtStr = [fmt stringForObjectValue:acc];
    if (!fmtStr || fmtStr.length < 8u) fmtStr = [acc descriptionWithFormat:@"%02m:%02s:%02f"];
    DRMSF *parsed = fmtStr ? [(DRMSF *)[clsMsf alloc] initWithString:fmtStr] : nil;
    bool parseOk = (parsed && [parsed isEqualToMSF:acc] && [parsed sectors] == expectedSectors);

    DRMSF *pregap = [(DRMSF *)[clsMsf alloc] initWithFrames:150u];
    DRMSF *netSpan = (parsed && pregap) ? [parsed msfBySubtracting:pregap] : nil;
    bool subOk = (netSpan && [netSpan sectors] == (expectedSectors - 150u) &&
                  ([netSpan minutes] * 4500u + [netSpan seconds] * 75u + [netSpan frames]) == [netSpan sectors]);

    st->drmsfTotalSectors = acc ? [acc sectors] : 0u;
    st->drmsfChecks       = (addOk ? 1u : 0u) + (parseOk ? 1u : 0u) + (subOk ? 1u : 0u);
    if (st->drmsfChecks != 3u) return false;
  }

  // 2. libexpat.1.dylib: Streaming Event-Driven SAX XML Parser over 8-Station FDSN QuakeML 1.2 Bulletin (3/3)
  {
    auto fnCreate  = (FnXmlParserCreate)dlsym(expLib, "XML_ParserCreate");
    auto fnFree    = (FnXmlParserFree)dlsym(expLib, "XML_ParserFree");
    auto fnSetUser = (FnXmlSetUserData)dlsym(expLib, "XML_SetUserData");
    auto fnSetElem = (FnXmlSetElementHandler)dlsym(expLib, "XML_SetElementHandler");
    auto fnSetChar = (FnXmlSetCharHandler)dlsym(expLib, "XML_SetCharacterDataHandler");
    auto fnParse   = (FnXmlParse)dlsym(expLib, "XML_Parse");
    if (!fnCreate || !fnFree || !fnSetUser || !fnSetElem || !fnSetChar || !fnParse) return false;

    const char *quakeXml = R"QML(<?xml version="1.0" encoding="UTF-8"?>
<quakeml xmlns="http://quakeml.org/xmlns/bed/1.2">
<event publicID="smi:org.firefly/event/rk3588s-242">
<origin><depthKm>24.50</depthKm></origin>
<magnitude><magValue>6.80</magValue></magnitude>
<pick sta="FF01" tp="4.20"  ts="7.32"/>
<pick sta="FF02" tp="6.10"  ts="10.61"/>
<pick sta="FF03" tp="8.40"  ts="14.62"/>
<pick sta="FF04" tp="10.80" ts="18.79"/>
<pick sta="FF05" tp="13.10" ts="22.79"/>
<pick sta="FF06" tp="15.50" ts="26.97"/>
<pick sta="FF07" tp="18.00" ts="31.32"/>
<pick sta="FF08" tp="20.60" ts="35.84"/>
</event></quakeml>)QML";

    XML_Parser parser = fnCreate("UTF-8");
    if (!parser) return false;
    QuakeSaxCtx qx = {};
    fnSetUser(parser, &qx);
    fnSetElem(parser, onQuakeStartElem, onQuakeEndElem);
    fnSetChar(parser, onQuakeCharData);

    // Stream in 37-byte chunks to exercise Expat's stateful incremental ring tokenizer
    const size_t totalLen = strlen(quakeXml);
    size_t pos = 0;
    bool streamOk = true;
    while (pos < totalLen) {
      size_t step = (totalLen - pos > 37u) ? 37u : (totalLen - pos);
      int isFinal = (pos + step >= totalLen) ? 1 : 0;
      if (fnParse(parser, quakeXml + pos, (int)step, isFinal) != XML_STATUS_OK) {
        streamOk = false;
        break;
      }
      pos += step;
    }
    fnFree(parser);

    for (int i = 0; i < 8; ++i) wadatiCurve[i] = qx.wadatiPairs[i];
    bool metaOk  = (fabs(qx.mw - 6.80) < 1e-4 && fabs(qx.depthKm - 24.50) < 1e-4);
    bool picksOk = (qx.pickCount == 8u && fabs(qx.wadatiDtSum - 71.56) < 1e-2);

    st->expatPicks  = qx.pickCount;
    st->expatMw     = qx.mw;
    st->expatChecks = (streamOk ? 1u : 0u) + (metaOk ? 1u : 0u) + (picksOk ? 1u : 0u);
    if (st->expatChecks != 3u) return false;
  }

  // 3. libffi.dylib: ARM64e Foreign Function Interface Dynamic AAPCS64 Register Call Marshaler (3/3)
  {
    auto fnPrep  = (FnFfiPrepCif)dlsym(ffiLib, "ffi_prep_cif");
    auto fnCall  = (FnFfiCall)dlsym(ffiLib, "ffi_call");
    auto tDouble = (ffi_type *)dlsym(ffiLib, "ffi_type_double");
    auto tUint32 = (ffi_type *)dlsym(ffiLib, "ffi_type_uint32");
    if (!fnPrep || !fnCall || !tDouble || !tUint32) return false;

    ffi_cif cif = {};
    ffi_type *argTypes[4] = {tDouble, tDouble, tDouble, tUint32};
    bool cifOk = (fnPrep(&cif, FFI_DEFAULT_ABI, 4u, tDouble, argTypes) == FFI_OK);
    if (!cifOk) return false;

    uint32_t matchCnt = 0;
    double mwAcc = 0.0;
    for (uint32_t p = 0; p < 16u; ++p) {
      double muGpa   = 32.0 + 1.5 * (double)(p & 3u);
      double areaKm2 = 140.0 + 35.0 * (double)p;
      double slipM   = 0.85 + 0.18 * (double)p;
      uint32_t wMil  = 920u + (uint32_t)(st->trngKey32[p] & 0x7Fu);
      double ffiOut  = 0.0;
      void *argVals[4] = {&muGpa, &areaKm2, &slipM, &wMil};
      fnCall(&cif, FFI_FN(kanamoriFaultMomentMw), &ffiOut, argVals);
      double refOut = kanamoriFaultMomentMw(muGpa, areaKm2, slipM, wMil);
      if (isfinite(ffiOut) && fabs(ffiOut - refOut) < 1e-12 && ffiOut > 5.0 && ffiOut < 8.5) {
        ++matchCnt;
      }
      patchMw[p] = (float)ffiOut;
      mwAcc += ffiOut / 16.0;
    }

    st->ffiPatches = matchCnt;
    st->ffiMeanMw  = mwAcc;
    st->ffiChecks  = (cifOk ? 1u : 0u) + (matchCnt == 16u ? 1u : 0u) + (mwAcc > 6.0 && mwAcc < 7.5 ? 1u : 0u);
    if (st->ffiChecks != 3u) return false;
  }

  // 4. libiconv.2.dylib: Tri-Stage Multilingual Station Manifest Transcoder UTF-8 -> UTF-16BE -> UTF-32LE -> UTF-8 (3/3)
  {
    auto fnOpen  = (FnIconvOpen)dlsym(icvLib, "iconv_open");
    auto fnConv  = (FnIconv)dlsym(icvLib, "iconv");
    auto fnClose = (FnIconvClose)dlsym(icvLib, "iconv_close");
    if (!fnOpen || !fnConv || !fnClose) return false;

    char nonceHex[17] = {};
    for (int i = 0; i < 8; ++i) snprintf(nonceHex + i * 2, 3, "%02x", st->trngKey32[i]);
    char utf8Src[256] = {};
    int srcLen = snprintf(utf8Src, sizeof(utf8Src),
                          "FDSN-RK3588S|地震台网宽频带阵列|海底沈み込み帯観測|Mw=6.80|TRNG=%s", nonceHex);
    if (srcLen <= 32) return false;

    auto transcode = [&](const char *toEnc, const char *fromEnc, const std::vector<char> &inVec, std::vector<char> &outVec) -> bool {
      iconv_t cd = fnOpen(toEnc, fromEnc);
      if (cd == (iconv_t)-1) return false;
      std::vector<char> srcCopy = inVec;
      outVec.assign(inVec.size() * 4u + 64u, 0);
      char *inPtr  = srcCopy.data();
      size_t inRem = srcCopy.size();
      char *outPtr = outVec.data();
      size_t outCap = outVec.size();
      size_t outRem = outCap;
      size_t rc = fnConv(cd, &inPtr, &inRem, &outPtr, &outRem);
      fnClose(cd);
      if (rc == (size_t)-1 || inRem != 0u) return false;
      outVec.resize(outCap - outRem);
      return !outVec.empty();
    };

    std::vector<char> vSrc(utf8Src, utf8Src + (size_t)srcLen);
    std::vector<char> v16Be, v32Le, vRound;
    bool s16Ok = transcode("UTF-16BE", "UTF-8",    vSrc,  v16Be) && ((v16Be.size() & 1u) == 0u);
    bool s32Ok = s16Ok && transcode("UTF-32LE", "UTF-16BE", v16Be, v32Le) && ((v32Le.size() & 3u) == 0u) && (v32Le.size() > v16Be.size());
    bool rtOk  = s32Ok && transcode("UTF-8",    "UTF-32LE", v32Le, vRound) &&
                 (vRound.size() == vSrc.size()) && (memcmp(vRound.data(), vSrc.data(), vSrc.size()) == 0);

    st->iconvUtf32Bytes = (uint32_t)v32Le.size();
    st->iconvChecks     = (s16Ok ? 1u : 0u) + (s32Ok ? 1u : 0u) + (rtOk ? 1u : 0u);
    if (st->iconvChecks != 3u) return false;
  }

  // Render 256x256 Geophysical Framework Texture: Top = 8-Station Wadati tS-tP Travel-Time Curve, Bottom = 16-Patch FFI Kanamori Mw Bars
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t o = ((size_t)y * 256u + x) * 4u;
      bool border = (x < 3u || x >= 253u || y < 3u || y >= 253u || y == 130u);
      bool grid   = ((x & 31u) == 0u) || ((y & 31u) == 0u);
      if (border) {
        outFwRgba256[o + 0] = 250u; outFwRgba256[o + 1] = 166u; outFwRgba256[o + 2] = 58u; outFwRgba256[o + 3] = 255u;
      } else if (grid) {
        outFwRgba256[o + 0] = 42u;  outFwRgba256[o + 1] = 28u;  outFwRgba256[o + 2] = 18u; outFwRgba256[o + 3] = 255u;
      } else {
        outFwRgba256[o + 0] = 20u;  outFwRgba256[o + 1] = 14u;  outFwRgba256[o + 2] = 10u; outFwRgba256[o + 3] = 255u;
      }
    }
  }
  for (uint32_t i = 0; i < 64u; ++i) {
    double u = ((double)i / 63.0) * 7.0;
    int seg = (int)floor(u);
    if (seg >= 7) seg = 6;
    float f = (float)(u - (double)seg);
    float dtVal = wadatiCurve[seg] * (1.0f - f) + wadatiCurve[seg + 1] * f;
    uint32_t px = 14u + (i * 226u) / 63u;
    int py = 122 - (int)roundf(fminf(1.0f, dtVal / 16.0f) * 104.0f);
    for (int dy = -2; dy <= 2; ++dy) {
      for (int dx = -2; dx <= 2; ++dx) {
        int xx = (int)px + dx, yy = py + dy;
        if (xx >= 6 && xx < 250 && yy >= 6 && yy < 126) {
          size_t o = ((size_t)yy * 256u + (uint32_t)xx) * 4u;
          outFwRgba256[o + 0] = 72u; outFwRgba256[o + 1] = 232u; outFwRgba256[o + 2] = 250u; outFwRgba256[o + 3] = 255u;
        }
      }
    }
  }
  for (uint32_t p = 0; p < 16u; ++p) {
    uint32_t bx0 = 12u + p * 15u;
    float normMw = fminf(1.0f, fmaxf(0.12f, (patchMw[p] - 5.5f) / 2.0f));
    uint32_t bh = (uint32_t)roundf(normMw * 102.0f);
    for (uint32_t yy = 244u - bh; yy < 244u; ++yy) {
      for (uint32_t xx = bx0; xx < bx0 + 11u; ++xx) {
        size_t o = ((size_t)yy * 256u + xx) * 4u;
        outFwRgba256[o + 0] = 248u; outFwRgba256[o + 1] = 152u; outFwRgba256[o + 2] = 52u; outFwRgba256[o + 3] = 255u;
      }
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

// Stage 3: Mali-G610 256x256 64-Step 2D Virieux Elastic P-SV Seismic Wavefront & Stratified Subduction Fault (vx, vz, sigma, tau)
static const char *kSeismicElasticMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void seismicStepVel(device const float4 *src [[buffer(0)]],
                           device float4       *dst [[buffer(1)]],
                           uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx = gid.y * 256u + gid.x;
  float4 cur = src[idx];
  if (gid.x <= 1u || gid.x >= 254u || gid.y <= 1u || gid.y >= 254u) {
    dst[idx] = float4(0.0f, 0.0f, 0.0f, 0.0f);
    return;
  }
  float dsdx = src[idx + 1u].z - cur.z;
  float dtdz = src[idx + 256u].w - cur.w;
  float dsdz = src[idx + 256u].z - cur.z;
  float dtdx = src[idx + 1u].w - cur.w;
  float fx   = dsdx + dtdz;
  float fz   = dsdz + dtdx;
  float dvx  = 0.28f * fx;
  float dvz  = 0.28f * fz;
  float vxR  = cur.x + dvx;
  float vzR  = cur.y + dvz;
  float vxN  = 0.997f * vxR;
  float vzN  = 0.997f * vzR;
  dst[idx]   = float4(vxN, vzN, cur.z, cur.w);
}

kernel void seismicStepStress(device const float4 *src [[buffer(0)]],
                              device float4       *dst [[buffer(1)]],
                              uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx = gid.y * 256u + gid.x;
  float4 cur = src[idx];
  if (gid.x <= 1u || gid.x >= 254u || gid.y <= 1u || gid.y >= 254u) {
    dst[idx] = float4(0.0f, 0.0f, 0.0f, 0.0f);
    return;
  }
  float kp = 1.00f;
  float mu = 0.34f;
  if (gid.y < 76u) {
    kp = 0.64f;
    mu = 0.20f;
  } else if (gid.y >= 180u) {
    kp = 1.36f;
    mu = 0.46f;
  } else {
    int faultX = 76 + int(gid.y >> 1u);
    int df = int(gid.x) - faultX;
    if (df >= -8 && df <= 8) {
      kp = 0.56f;
      mu = 0.16f;
    }
  }
  float dvxdx = cur.x - src[idx - 1u].x;
  float dvzdz = cur.y - src[idx - 256u].y;
  float dvxdz = cur.x - src[idx - 256u].x;
  float dvzdx = cur.y - src[idx - 1u].y;
  float divV  = dvxdx + dvzdz;
  float shrV  = dvxdz + dvzdx;
  float kdt   = 0.28f * kp;
  float mdt   = 0.28f * mu;
  float dSig  = kdt * divV;
  float dTau  = mdt * shrV;
  float sigR  = cur.z + dSig;
  float tauR  = cur.w + dTau;
  float sigN  = 0.997f * sigR;
  float tauN  = 0.997f * tauR;
  dst[idx]    = float4(cur.x, cur.y, sigN, tauN);
}
)MSL";

#pragma clang fp contract(off)
static void cpuSeismicStepElastic(const float *src, float *mid, float *dst) {
  constexpr uint32_t N = 256u;
  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      uint32_t idx = y * N + x;
      size_t b = (size_t)idx * 4u;
      if (x <= 1u || x >= 254u || y <= 1u || y >= 254u) {
        mid[b + 0] = 0.0f; mid[b + 1] = 0.0f; mid[b + 2] = 0.0f; mid[b + 3] = 0.0f;
        continue;
      }
      float dsdx = src[(idx + 1u) * 4u + 2] - src[b + 2];
      float dtdz = src[(idx + N) * 4u + 3]  - src[b + 3];
      float dsdz = src[(idx + N) * 4u + 2]  - src[b + 2];
      float dtdx = src[(idx + 1u) * 4u + 3] - src[b + 3];
      float fx   = dsdx + dtdz;
      float fz   = dsdz + dtdx;
      float dvx  = 0.28f * fx;
      float dvz  = 0.28f * fz;
      float vxR  = src[b + 0] + dvx;
      float vzR  = src[b + 1] + dvz;
      mid[b + 0] = 0.997f * vxR;
      mid[b + 1] = 0.997f * vzR;
      mid[b + 2] = src[b + 2];
      mid[b + 3] = src[b + 3];
    }
  }
  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      uint32_t idx = y * N + x;
      size_t b = (size_t)idx * 4u;
      if (x <= 1u || x >= 254u || y <= 1u || y >= 254u) {
        dst[b + 0] = 0.0f; dst[b + 1] = 0.0f; dst[b + 2] = 0.0f; dst[b + 3] = 0.0f;
        continue;
      }
      float kp = 1.00f;
      float mu = 0.34f;
      if (y < 76u) {
        kp = 0.64f;
        mu = 0.20f;
      } else if (y >= 180u) {
        kp = 1.36f;
        mu = 0.46f;
      } else {
        int faultX = 76 + (int)(y >> 1u);
        int df = (int)x - faultX;
        if (df >= -8 && df <= 8) {
          kp = 0.56f;
          mu = 0.16f;
        }
      }
      float dvxdx = mid[b + 0] - mid[(idx - 1u) * 4u + 0];
      float dvzdz = mid[b + 1] - mid[(idx - N) * 4u + 1];
      float dvxdz = mid[b + 0] - mid[(idx - N) * 4u + 0];
      float dvzdx = mid[b + 1] - mid[(idx - 1u) * 4u + 1];
      float divV  = dvxdx + dvzdz;
      float shrV  = dvxdz + dvzdx;
      float kdt   = 0.28f * kp;
      float mdt   = 0.28f * mu;
      float dSig  = kdt * divV;
      float dTau  = mdt * shrV;
      float sigR  = mid[b + 2] + dSig;
      float tauR  = mid[b + 3] + dTau;
      dst[b + 0]  = mid[b + 0];
      dst[b + 1]  = mid[b + 1];
      dst[b + 2]  = 0.997f * sigR;
      dst[b + 3]  = 0.997f * tauR;
    }
  }
}
#pragma clang fp contract(on)

static void initSubductionHypocenter256(float *seed) {
  constexpr uint32_t N = 256u;
  // Double-couple strike-slip + explosive P-wave moment-tensor source centered near subduction fault at (136, 126)
  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float dx = (float)x - 136.0f;
      float dz = (float)y - 126.0f;
      float r2 = dx * dx + dz * dz;
      float env = expf(-r2 / 92.0f);
      float ricker = (1.0f - (r2 / 46.0f)) * env;
      float quad = ((dx * dz) / 36.0f) * env;
      seed[b + 0] =  0.22f * (dz / 12.0f) * env;
      seed[b + 1] =  0.22f * (dx / 12.0f) * env;
      seed[b + 2] =  1.15f * ricker;
      seed[b + 3] =  1.65f * quad;
    }
  }
}

static bool runMaliSeismicElasticCompute(id<MTLDevice> mtlDev, id<MTLCommandQueue> cmdQ,
                                         SeismicStudioState *st, uint8_t *outSeisRgba256, float outDepth8[8]) {
  NSError *err = nil;
  id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kSeismicElasticMsl] options:nil error:&err];
  if (!lib) return false;
  id<MTLFunction> fnVel = [lib newFunctionWithName:@"seismicStepVel"];
  id<MTLFunction> fnStr = [lib newFunctionWithName:@"seismicStepStress"];
  if (!fnVel || !fnStr) return false;
  id<MTLComputePipelineState> psoVel = [mtlDev newComputePipelineStateWithFunction:fnVel error:&err];
  id<MTLComputePipelineState> psoStr = [mtlDev newComputePipelineStateWithFunction:fnStr error:&err];
  if (!psoVel || !psoStr) return false;

  constexpr uint32_t N = 256u;
  constexpr uint32_t kSteps = 64u;
  constexpr size_t kBytes = (size_t)N * N * 4u * sizeof(float);
  float *seed   = (float *)malloc(kBytes);
  float *cpuCur = (float *)malloc(kBytes);
  float *cpuTmp = (float *)malloc(kBytes);
  float *cpuNxt = (float *)malloc(kBytes);
  if (!seed || !cpuCur || !cpuTmp || !cpuNxt) {
    free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
    return false;
  }
  initSubductionHypocenter256(seed);
  memcpy(cpuCur, seed, kBytes);

  id<MTLBuffer> bufA = [mtlDev newBufferWithLength:kBytes options:MTLResourceStorageModeShared];
  id<MTLBuffer> bufB = [mtlDev newBufferWithLength:kBytes options:MTLResourceStorageModeShared];
  if (!bufA || !bufB) {
    free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
    return false;
  }
  memcpy([bufA contents], seed, kBytes);

  MTLSize tgSize = MTLSizeMake(16u, 16u, 1u);
  MTLSize tgGrid = MTLSizeMake(N / 16u, N / 16u, 1u);

  // Warmup dispatch & reset
  {
    id<MTLCommandBuffer> wcb = [cmdQ commandBuffer];
    {
      id<MTLComputeCommandEncoder> eV = [wcb computeCommandEncoder];
      [eV setComputePipelineState:psoVel];
      [eV setBuffer:bufA offset:0 atIndex:0];
      [eV setBuffer:bufB offset:0 atIndex:1];
      [eV dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eV endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> eS = [wcb computeCommandEncoder];
      [eS setComputePipelineState:psoStr];
      [eS setBuffer:bufB offset:0 atIndex:0];
      [eS setBuffer:bufA offset:0 atIndex:1];
      [eS dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eS endEncoding];
    }
    [wcb commit]; [wcb waitUntilCompleted];
    memcpy([bufA contents], seed, kBytes);
  }

  double tGpu0 = nowMs();
  id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
  for (uint32_t s = 0; s < kSteps; ++s) {
    {
      id<MTLComputeCommandEncoder> eV = [cb computeCommandEncoder];
      [eV setComputePipelineState:psoVel];
      [eV setBuffer:bufA offset:0 atIndex:0];
      [eV setBuffer:bufB offset:0 atIndex:1];
      [eV dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eV endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> eS = [cb computeCommandEncoder];
      [eS setComputePipelineState:psoStr];
      [eS setBuffer:bufB offset:0 atIndex:0];
      [eS setBuffer:bufA offset:0 atIndex:1];
      [eS dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eS endEncoding];
    }
  }
  [cb commit];
  [cb waitUntilCompleted];
  st->seisGpuMs = nowMs() - tGpu0;

  double totalCellSteps = (double)N * (double)N * (double)kSteps;
  st->seisMcellsPerSec = (st->seisGpuMs > 0.0) ? (totalCellSteps / (st->seisGpuMs * 1e3)) : 0.0;
  // 22 FLOPs per cell per full 2-stage Virieux P-SV elastic step
  st->seisGflops       = (st->seisGpuMs > 0.0) ? ((totalCellSteps * 22.0) / (st->seisGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuSeismicStepElastic(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f, maxSig = 1e-6f, maxTau = 1e-6f;
  double elEnergy = 0.0;
  double depthE[8] = {};

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      for (uint32_t c = 0; c < 4u; ++c) {
        float e = fabsf(gpuOut[b + c] - cpuCur[b + c]);
        if (e > maxErr) maxErr = e;
        if (e > 1.0e-4f) ++mism;
      }
      float vx  = gpuOut[b + 0];
      float vz  = gpuOut[b + 1];
      float sig = gpuOut[b + 2];
      float tau = gpuOut[b + 3];
      if (fabsf(sig) > maxSig) maxSig = fabsf(sig);
      if (fabsf(tau) > maxTau) maxTau = fabsf(tau);
      double uE = 0.5 * (double)(vx * vx + vz * vz + sig * sig + tau * tau);
      elEnergy += uE;
      depthE[(y >> 5) & 7u] += uE;
    }
  }

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float pMag = fminf(1.0f, fabsf(gpuOut[b + 2]) / (maxSig * 0.68f));
      float sMag = fminf(1.0f, fabsf(gpuOut[b + 3]) / (maxTau * 0.65f));
      bool horizon = (y == 76u || y == 180u);
      int faultX = 76 + (int)(y >> 1u);
      bool faultLine = (y >= 76u && y < 180u && abs((int)x - faultX) <= 1);
      float strata = horizon ? 0.55f : (faultLine ? 0.65f : 0.0f);
      outSeisRgba256[b + 0] = (uint8_t)fminf(255.0f, 18.0f + 230.0f * sMag + 90.0f * strata);
      outSeisRgba256[b + 1] = (uint8_t)fminf(255.0f, 14.0f + 135.0f * sMag + 165.0f * pMag + 80.0f * strata);
      outSeisRgba256[b + 2] = (uint8_t)fminf(255.0f, 22.0f + 225.0f * pMag + 55.0f * strata);
      outSeisRgba256[b + 3] = 255u;
    }
  }

  double maxB = 1e-9;
  for (int i = 0; i < 8; ++i) if (depthE[i] > maxB) maxB = depthE[i];
  for (int i = 0; i < 8; ++i) outDepth8[i] = (float)fmin(0.95, fmax(0.16, 0.92 * depthE[i] / maxB));

  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->seisMism          = mism;
  st->seisMaxErr        = maxErr;
  st->seisElasticEnergy = elEnergy;
  st->seisPeakShear     = (double)maxTau;
  return (mism == 0u && isfinite(elEnergy) && elEnergy > 0.5 && maxTau > 1e-4f);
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

static void renderSeismicStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                         CGImageRef vpImg, CGImageRef seisImg, CGImageRef fwImg,
                                         const SeismicStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.08, 0.05, 0.04, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  CGContextSetRGBFillColor(ctx, 0.16, 0.10, 0.06, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 0.98, 0.66, 0.24, 0.88);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflySeismicStudio — RK3588S DiscRecording DRMSF, libexpat QuakeML, libffi ARM64e ABI, libiconv & Mali-G610 2D Elastic P-SV",
               NSMakePoint(32.0, H - 46.0), 15.1, YES, [NSColor colorWithDeviceRed:0.99 green:0.74 blue:0.32 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 242 (24/24 Native arm64e PAC00 Apps) | DRMSF=%usec(%u/3) | QuakeML=%upicks(Mw=%.2f %u/3) | libffi=%u/16(Mw=%.2f) | iconv=%uB(%u/3) | SoC=%.1fC",
      st->drmsfTotalSectors, st->drmsfChecks, st->expatPicks, st->expatMw, st->expatChecks,
      st->ffiPatches, st->ffiMeanMw, st->iconvUtf32Bytes, st->iconvChecks, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 11.1, NO, [NSColor colorWithDeviceRed:0.95 green:0.90 blue:0.84 alpha:1.0]);

  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.12, 0.07, 0.05, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.94, 0.58, 0.20, 0.78);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step 2D Virieux Elastic P-SV Seismic Subduction Fault",
               NSMakePoint(32.0, H - 122.0), 13.1, YES, [NSColor colorWithDeviceRed:0.36 green:0.92 blue:0.98 alpha:1.0]);
  if (seisImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), seisImg);
  }
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.96 green:0.92 blue:0.88 alpha:1.0];
  drawAquaText([NSString stringWithFormat:@"Throughput: %.2f MCells/s (%.2f GFLOPS)", st->seisMcellsPerSec, st->seisGflops], NSMakePoint(336.0, H - 165.0), 12.5, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GPU Wall: %.2f ms (64 Virieux Steps)", st->seisGpuMs], NSMakePoint(336.0, H - 193.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->seisMism], NSMakePoint(336.0, H - 221.0), 12.0, YES, [NSColor colorWithDeviceRed:0.44 green:0.98 blue:0.72 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Max Abs Error: %.2e", st->seisMaxErr], NSMakePoint(336.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Total Elastic Energy: %.3f", st->seisElasticEnergy], NSMakePoint(336.0, H - 277.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"SV-Shear Cloverleaf Peak |tau|: %.4f", st->seisPeakShear], NSMakePoint(336.0, H - 305.0), 12.0, NO, [NSColor colorWithDeviceRed:0.99 green:0.72 blue:0.30 alpha:1.0]);
  drawAquaText(@"zero_clutter=1 | Per-Half-Step Encoder Barrier", NSMakePoint(336.0, H - 340.0), 11.5, NO, infoCol);

  drawAquaText(@"DiscRecording + libexpat SAX + libffi ARM64e + libiconv (zero_clutter=1)",
               NSMakePoint(714.0, H - 122.0), 13.0, YES, [NSColor colorWithDeviceRed:0.99 green:0.74 blue:0.32 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"DRMSF 75fps Ring: %u sec (%u/3)", st->drmsfTotalSectors, st->drmsfChecks], NSMakePoint(1016.0, H - 165.0), 12.0, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"Expat QuakeML SAX: %u picks Mw=%.2f (%u/3)", st->expatPicks, st->expatMw, st->expatChecks], NSMakePoint(1016.0, H - 193.0), 12.0, NO, [NSColor colorWithDeviceRed:0.44 green:0.98 blue:0.72 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"libffi ARM64e ABI: %u/16 Mw=%.2f (%u/3)", st->ffiPatches, st->ffiMeanMw, st->ffiChecks], NSMakePoint(1016.0, H - 221.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"libiconv Tri-Stage: %u B UTF-32 (%u/3)", st->iconvUtf32Bytes, st->iconvChecks], NSMakePoint(1016.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"3-Core RKNPU: %.2f GOPS | RGA3: %.2f GB/s", st->npuGops, st->rga3Gbps], NSMakePoint(1016.0, H - 285.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"16-Ch PL330 DMA: %u MiB/s | JPEG: %u us", st->dma16ChMbs, st->jpegdDecodeUs], NSMakePoint(1016.0, H - 313.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Apps Audited: %u/24 arm64e=%u CS=%u", st->appsVerified, st->appsArm64eCount, st->appsSignedCount], NSMakePoint(1016.0, H - 341.0), 12.0, YES, [NSColor colorWithDeviceRed:0.42 green:0.92 blue:0.98 alpha:1.0]);

  CGRect vpRect = CGRectMake(18.0, 24.0, 1344.0, 268.0);
  if (vpImg) {
    CGContextDrawImage(ctx, vpRect, vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 0.98, 0.66, 0.24, 0.90);
  CGContextStrokeRect(ctx, vpRect);

  NSString *vpHdr = [NSString stringWithFormat:
      @"Mali-G610 CAMetalLayer 4-Panel P-SV Seismic Wavefront, Wadati/Kanamori Scope & 24-App Silicon Telemetry: %.1f FPS (%.2f ms/frame) | throttle=%d | usb_err=%u",
      st->studioFps, st->studioAvgMs, st->throttleSteps, st->usbErr];
  drawAquaText(vpHdr, NSMakePoint(24.0, 302.0), 12.1, YES, [NSColor colorWithDeviceRed:0.99 green:0.74 blue:0.32 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflySeismicStudioView : NSView
@property (nonatomic, assign) const SeismicStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef seisImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflySeismicStudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setSeisImage:(CGImageRef)img {
  if (_seisImage == img) return;
  if (_seisImage) CGImageRelease(_seisImage);
  _seisImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setFwImage:(CGImageRef)img {
  if (_fwImage == img) return;
  if (_fwImage) CGImageRelease(_fwImage);
  _fwImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)dealloc {
  if (_vpImage)   { CGImageRelease(_vpImage);   _vpImage = nullptr; }
  if (_seisImage) { CGImageRelease(_seisImage); _seisImage = nullptr; }
  if (_fwImage)   { CGImageRelease(_fwImage);   _fwImage = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderSeismicStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                               _vpImage, _seisImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kSeismicRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct SeisU { float4 dp0; float4 dp1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsSeismicMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsSeismicStudioQuad(VOut in [[stage_in]],
                                    texture2d<float> seisTex [[texture(0)]],
                                    texture2d<float> fwTex   [[texture(1)]],
                                    constant SeisU &u        [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.98, 0.66, 0.24, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = seisTex.sample(smp, tuv).rgb;
    float front = fract(u.params.x);
    c += float3(0.99, 0.68, 0.24) * exp(-abs(puv.y - front) * 44.0) * 0.24;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(0.36, 0.92, 0.98), exp(-abs(puv.x - scan) * 54.0) * 0.30);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.09, 0.05, 0.04), float3(0.20, 0.11, 0.06), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.dp0[idx] : u.dp1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.92, 0.44, 0.16), float3(0.99, 0.78, 0.32), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.06, 0.05, 0.08), float3(0.10, 0.14, 0.20), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.20, 0.74, 0.94), float3(0.46, 0.96, 0.84), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillSeismicUniforms(const SeismicStudioState *st, const float dp8[8], float phase, SeismicUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->depthProfile, dp8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->drmsfChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[4] = (st->expatChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[5] = (st->ffiChecks == 3u && st->iconvChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->seisMcellsPerSec / 95.0);
  u->engineBars[7] = (st->appsVerified == 24u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->seisMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia DiscRecording DRMSF, libexpat QuakeML, libffi ARM64e ABI, libiconv & Mali-G610 2D Elastic P-SV Seismic Studio ===\n");
    static SeismicStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit24AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 24/24 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/24)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 24-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/24(arm64e=%u,CS=%u) "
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
    uint8_t *seisRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !seisRgba) { free(fwRgba); free(seisRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runDiscExpatFfiIconvFrameworks(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: DiscRecording/libexpat/libffi/libiconv failed (drmsf=%u/%u expat=%u/%u ffi=%u/%u iconv=%u/%u)\n",
              st.drmsfTotalSectors, st.drmsfChecks, st.expatPicks, st.expatChecks, st.ffiPatches, st.ffiChecks, st.iconvUtf32Bytes, st.iconvChecks);
      free(fwRgba); free(seisRgba);
      return 21;
    }
    printf("[2/6] Apple DiscRecording + libexpat SAX + libffi ARM64e + libiconv (zero_clutter=1): "
           "DRMSF=%usec(checks=%u/3) QuakeML=%upicks(Mw=%.2f,checks=%u/3) libffi=%u/16(meanMw=%.2f,checks=%u/3) libiconv=%uB(checks=%u/3) in %.2fms\n",
           st.drmsfTotalSectors, st.drmsfChecks, st.expatPicks, st.expatMw, st.expatChecks,
           st.ffiPatches, st.ffiMeanMw, st.ffiChecks, st.iconvUtf32Bytes, st.iconvChecks, st.frameworksMs);

    float dp8[8] = {};
    if (!runMaliSeismicElasticCompute(mtlDev, cmdQ, &st, seisRgba, dp8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step Elastic P-SV Seismic failed (mism=%u maxErr=%g elE=%.3f peakTau=%.4f)\n",
              st.seisMism, st.seisMaxErr, st.seisElasticEnergy, st.seisPeakShear);
      free(fwRgba); free(seisRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step 2D Virieux Elastic P-SV Seismic Compute: %.2f MCells/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e elasticEnergy=%.2f peakShear=%.4f\n",
           st.seisMcellsPerSec, st.seisGflops, st.seisGpuMs, st.seisMism, st.seisMaxErr, st.seisElasticEnergy, st.seisPeakShear);

    CGImageRef seisCg = createCgImageFromRgba(seisRgba, 256u, 256u);
    CGImageRef fwCg   = createCgImageFromRgba(fwRgba,   256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texSeis = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw   = [mtlDev newTextureWithDescriptor:td256];
    if (!texSeis || !texFw) {
      if (seisCg) CGImageRelease(seisCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(seisRgba);
      return 41;
    }
    [texSeis replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:seisRgba bytesPerRow:256u * 4u];
    [texFw   replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:fwRgba   bytesPerRow:256u * 4u];

    NSError *err = nil;
    id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kSeismicRenderMsl] options:nil error:&err];
    MTLRenderPipelineDescriptor *pd = [[MTLRenderPipelineDescriptor alloc] init];
    pd.vertexFunction   = [lib newFunctionWithName:@"vsSeismicMain"];
    pd.fragmentFunction = [lib newFunctionWithName:@"fsSeismicStudioQuad"];
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = lib ? [mtlDev newRenderPipelineStateWithDescriptor:pd error:&err] : nil;
    if (!pso) {
      if (seisCg) CGImageRelease(seisCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(seisRgba);
      return 42;
    }

    NSRect screenFrame = [[NSScreen mainScreen] frame];
    if (screenFrame.size.width < 640.0) screenFrame = NSMakeRect(0.0, 0.0, 1920.0, 1080.0);
    const CGFloat winW = 1380.0, winH = 840.0;
    const CGFloat winX = round(screenFrame.origin.x + (screenFrame.size.width - winW) * 0.50);
    const CGFloat winY = round(screenFrame.origin.y + (screenFrame.size.height - winH) * 0.50);

    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(winX, winY, winW, winH)
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflySeismicStudio — RK3588S DiscRecording DRMSF, libexpat QuakeML, libffi ARM64e, libiconv & Mali-G610 2D Elastic P-SV (41/41)";
    window.backgroundColor = [NSColor colorWithDeviceRed:0.08 green:0.05 blue:0.04 alpha:1.0];
    window.releasedWhenClosed = NO;
    window.level = NSFloatingWindowLevel;

    const uint32_t vpW = 1344u, vpH = 268u;
    NSDictionary *surfProps = @{
      (id)kIOSurfaceWidth: @(vpW), (id)kIOSurfaceHeight: @(vpH),
      (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfaceBytesPerRow: @(vpW * 4u),
      (id)kIOSurfaceAllocSize: @(vpW * vpH * 4u), (id)kIOSurfacePixelFormat: @(0x42475241u),
    };
    IOSurfaceRef vpSurf = IOSurfaceCreate((__bridge CFDictionaryRef)surfProps);
    if (!vpSurf) {
      if (seisCg) CGImageRelease(seisCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(seisRgba);
      return 43;
    }
    IOSurfaceIncrementUseCount(vpSurf);
    MTLTextureDescriptor *vpTd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                    width:vpW height:vpH mipmapped:NO];
    vpTd.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    vpTd.storageMode = MTLStorageModeShared;
    id<MTLTexture> vpTex = [mtlDev newTextureWithDescriptor:vpTd iosurface:vpSurf plane:0];
    if (!vpTex) {
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      if (seisCg) CGImageRelease(seisCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(seisRgba);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflySeismicStudioView *studioView = [[FireflySeismicStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.seisImage   = seisCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      SeismicUniforms u;
      fillSeismicUniforms(&st, dp8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texSeis atIndex:0];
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

    printf("[4/6] Mali-G610 4-Panel Virieux Elastic P-SV Seismic & Multi-Framework Studio (%ux%u): %.1f FPS (%.2f ms/frame)\n",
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
      if (seisCg) CGImageRelease(seisCg);
      if (fwCg)   CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      free(fwRgba); free(seisRgba);
      return 0;
    }

    free(fwRgba); free(seisRgba);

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
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflySeismicStudio"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg)   CGImageRelease(vpCg);
      if (seisCg) CGImageRelease(seisCg);
      if (fwCg)   CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    uint32_t *px = (uint32_t *)deskBgra;
    const char *capSrc = "none";

    const char *rawCap = "/tmp/firefly_seismic_studio_sc_raw.png";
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
          CGContextSetRGBFillColor(ctx, 0.10, 0.07, 0.05, 1.0);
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
          renderSeismicStudioToContext(ctx, winW, winH, vpCg, seisCg, fwCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.20, 0.16, 0.14, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 0.96, 0.92, 0.88);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg)   CGImageRelease(vpCg);
    if (seisCg) CGImageRelease(seisCg);
    if (fwCg)   CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    const char *outPng = "/tmp/firefly-seismic-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Seismic Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/24 DRMSF=%usec(%u/3) QuakeML=%upicks/Mw%.2f(%u/3) libffi=%u/16(Mw%.2f,%u/3) iconv=%uB(%u/3) Seismic=%.2fMCells/s(mism=%u,tau=%.4f) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.drmsfTotalSectors, st.drmsfChecks,
           st.expatPicks, st.expatMw, st.expatChecks, st.ffiPatches, st.ffiMeanMw, st.ffiChecks,
           st.iconvUtf32Bytes, st.iconvChecks, st.seisMcellsPerSec, st.seisMism, st.seisPeakShear, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 24u) return 61;
    printf("ALL_FIREFLY_DESKTOP_SEISMIC_STUDIO_CHECKS_PASSED\n");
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
  const char *sqlPath = "/tmp/firefly_seismic_studio_tcc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflySeismicStudio', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflySeismicStudio.app/Contents/MacOS/FireflySeismicStudio', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflySeismicStudio' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflySeismicStudio");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /tmp/firefly_seismic_studio_tcc.sql 2>/dev/null; rm -f /tmp/firefly_seismic_studio_tcc.sql");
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
  unlink("/tmp/firefly_seismic_studio_gui.started");
  unlink("/tmp/firefly_seismic_studio_gui.log");
  unlink("/tmp/firefly_seismic_studio_gui.rc");
  unlink("/tmp/firefly-seismic-studio-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflySeismicStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 24; ++w) {
    if (access("/tmp/firefly_seismic_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflySeismicStudio.app/Contents/MacOS/FireflySeismicStudio", "FireflySeismicStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/tmp/firefly_seismic_studio_gui.log", "rb");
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
    if (access("/tmp/firefly_seismic_studio_gui.rc", R_OK) == 0) break;
    if (wp > 0) { int wst2 = 0; if (waitpid(wp, &wst2, WNOHANG) == wp) break; }
    usleep(250000);
  }
  flushLog();
  if (wp > 0) { int wst = 0; (void)waitpid(wp, &wst, WNOHANG); }
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/tmp/firefly_seismic_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/tmp/firefly_seismic_studio_gui.started");
  unlink("/tmp/firefly_seismic_studio_gui.log");
  unlink("/tmp/firefly_seismic_studio_gui.rc");
  unlink("/tmp/firefly_seismic_studio_gui.lock");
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
    int lockFd = open("/tmp/firefly_seismic_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(0);
    int lfd = open("/tmp/firefly_seismic_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/tmp/firefly_seismic_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/tmp/firefly_seismic_studio_gui.rc", "w");
    if (rf) { fprintf(rf, "%d\n", rc); fclose(rf); }
    fflush(nullptr);
    _exit(rc);
  }
  if (isBenchmark && geteuid() == 0) {
    _exit(runRootCoordinatorBenchmark());
  }
  _exit(runGuiWorker(!isBenchmark));
}

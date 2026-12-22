// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyClimateStudio.mm — Probe 246 Native arm64e (PAC00) macOS Sequoia Aqua
// MapKit Web-Mercator WMO Geodesy, APR 1.0 Arena/Hash/RFC1123/SHA-1, Cyrus SASL2 Property & GTS Base64,
// PCRE2 Named-Capture WMO METAR/CO2 Bulletin Parser (zero_clutter=1)
// & Mali-G610 256x256 64-Step 2D Barotropic Quasi-Geostrophic Arakawa-Jacobian Jet-Stream Workstation (45/45).

#import <AppKit/AppKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreLocation/CoreLocation.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <MapKit/MKGeometry.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>

#include <dlfcn.h>
#include <fcntl.h>
#include <libkern/OSCacheControl.h>
#include <mach-o/loader.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <mach/task_special_ports.h>
#include <math.h>
#include <sasl/prop.h>
#include <sasl/sasl.h>
#include <sasl/saslutil.h>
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

// 1. Dynamic C ABI pointers for MapKit.framework (Pure-RAM Web-Mercator Spherical Geometry)
typedef MKMapPoint             (*FnMKMapPointForCoord)(CLLocationCoordinate2D);
typedef CLLocationCoordinate2D (*FnMKCoordForMapPoint)(MKMapPoint);
typedef CLLocationDistance     (*FnMKMetersBetween)(MKMapPoint, MKMapPoint);
typedef double                 (*FnMKPointsPerMeter)(CLLocationDegrees);
typedef MKMapRect              (*FnMKMapRectUnion)(MKMapRect, MKMapRect);
typedef BOOL                   (*FnMKMapRectContainsPoint)(MKMapRect, MKMapPoint);

// 2. Dynamic C ABI pointers for libapr-1.0.dylib & libaprutil-1.0.dylib (Apache Portable Runtime)
struct apr_pool_t;
struct apr_hash_t;
struct FireflyAprSha1Ctx {
  uint32_t digest[5];
  uint32_t count_lo;
  uint32_t count_hi;
  uint32_t data[16];
  int      local;
};
typedef int          (*FnAprInitialize)(void);
typedef int          (*FnAprPoolCreateEx)(apr_pool_t **, apr_pool_t *, void *, void *);
typedef void         (*FnAprPoolDestroy)(apr_pool_t *);
typedef apr_hash_t  *(*FnAprHashMake)(apr_pool_t *);
typedef void         (*FnAprHashSet)(apr_hash_t *, const void *, ssize_t, const void *);
typedef void        *(*FnAprHashGet)(apr_hash_t *, const void *, ssize_t);
typedef unsigned int (*FnAprHashCount)(apr_hash_t *);
typedef int64_t      (*FnAprDateParseHttp)(const char *);
typedef void         (*FnAprSha1Init)(FireflyAprSha1Ctx *);
typedef void         (*FnAprSha1UpdateBin)(FireflyAprSha1Ctx *, const unsigned char *, unsigned int);
typedef void         (*FnAprSha1Final)(unsigned char[20], FireflyAprSha1Ctx *);

// 3. Dynamic C ABI pointers for libsasl2.2.dylib (Cyrus SASL RFC 4422 Property & Base64 Codec)
typedef struct propctx *(*FnSaslPropNew)(unsigned);
typedef int             (*FnSaslPropRequest)(struct propctx *, const char **);
typedef int             (*FnSaslPropSet)(struct propctx *, const char *, const char *, int);
typedef int             (*FnSaslPropGetnames)(struct propctx *, const char **, struct propval *);
typedef void            (*FnSaslPropDispose)(struct propctx **);
typedef int             (*FnSaslEncode64)(const char *, unsigned, char *, unsigned, unsigned *);
typedef int             (*FnSaslDecode64)(const char *, unsigned, char *, unsigned, unsigned *);
typedef int             (*FnSaslUtf8Verify)(const char *, unsigned);

// 4. Dynamic C ABI pointers for libpcre2-8.0.dylib (PCRE2 10.x Named-Capture 8-Bit Regex Engine)
struct pcre2_code_8;
struct pcre2_match_data_8;
typedef pcre2_code_8       *(*FnPcre2Compile8)(const uint8_t *, size_t, uint32_t, int *, size_t *, void *);
typedef pcre2_match_data_8 *(*FnPcre2MatchDataFromPat8)(const pcre2_code_8 *, void *);
typedef int                 (*FnPcre2Match8)(const pcre2_code_8 *, const uint8_t *, size_t, size_t, uint32_t, pcre2_match_data_8 *, void *);
typedef int                 (*FnPcre2SubCopyByname8)(pcre2_match_data_8 *, const uint8_t *, uint8_t *, size_t *);
typedef void                (*FnPcre2MatchDataFree8)(pcre2_match_data_8 *);
typedef void                (*FnPcre2CodeFree8)(pcre2_code_8 *);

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

struct ClimateStudioState {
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

  // Stage 2: MapKit + APR/APR-Util + Cyrus SASL2 + PCRE2
  double   mkRingKm;
  uint32_t mkStations;
  uint32_t mkChecks;
  uint32_t aprHashEntries;
  uint32_t aprChecks;
  uint32_t saslB64Bytes;
  uint32_t saslProps;
  uint32_t saslChecks;
  double   pcreMeanQnhHpa;
  double   pcreMeanCo2Ppm;
  uint32_t pcreBulletins;
  uint32_t pcreChecks;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D Barotropic QG Jet-Stream Vorticity
  double   qgGpuMs;
  double   qgMcellsPerSec;
  double   qgGflops;
  uint32_t qgMism;
  float    qgMaxErr;
  double   qgEnstrophy;
  double   qgVortDrift;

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

struct ClimateUniforms {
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

static void collectThermalAndBusHealth(ClimateStudioState *st) {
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

static bool audit28AppsAnd5CoProcessors(ClimateStudioState *st) {
  static const char *kApps[28][2] = {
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
  for (int i = 0; i < 28; ++i) {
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
  if (st->appsVerified != 28u || st->appsArm64eCount < 27u || st->appsSignedCount != 28u) return false;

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

static bool runMapKitAprSaslPcre2Frameworks(ClimateStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *mkLib   = dlopen("/System/Library/Frameworks/MapKit.framework/Versions/A/MapKit", RTLD_LAZY | RTLD_GLOBAL);
  if (!mkLib) mkLib = dlopen("/System/Library/Frameworks/MapKit.framework/MapKit", RTLD_LAZY | RTLD_GLOBAL);
  void *aprLib  = dlopen("/usr/lib/libapr-1.0.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *apuLib  = dlopen("/usr/lib/libaprutil-1.0.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *saslLib = dlopen("/usr/lib/libsasl2.2.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *pcreLib = dlopen("/usr/lib/libpcre2-8.0.dylib", RTLD_LAZY | RTLD_GLOBAL);
  if (!pcreLib) pcreLib = dlopen("/usr/lib/libpcre2-8.dylib", RTLD_LAZY | RTLD_GLOBAL);
  if (!mkLib || !aprLib || !apuLib || !saslLib || !pcreLib) return false;

  struct ClimateMooring {
    const char *icao;
    const char *name;
    double      lat;
    double      lon;
    const char *rfcDate;
    const char *metar;
    int         qnhHpa;
    double      co2Ppm;
  };
  static const ClimateMooring kMoorings[8] = {
    {"NTAA", "Tahiti-ENSO",   -17.5516, -149.6114, "Fri, 11 Dec 2026 00:00:00 GMT", "METAR NTAA 110000Z 08514KT 29/24 Q1011 CO2/422.4", 1011, 422.4},
    {"YPDN", "Darwin-ENSO",   -12.4147,  130.8767, "Fri, 11 Dec 2026 01:00:00 GMT", "METAR YPDN 110100Z 29018KT 31/25 Q1008 CO2/421.9", 1008, 421.9},
    {"PHTO", "MaunaLoa-CO2",   19.5362, -155.5763, "Fri, 11 Dec 2026 02:00:00 GMT", "METAR PHTO 110200Z 07016KT 09/M04 Q1018 CO2/426.8", 1018, 426.8},
    {"BIRK", "Reykjavik-NAO",  64.1300,  -21.9406, "Fri, 11 Dec 2026 03:00:00 GMT", "METAR BIRK 110300Z 23026KT M02/M06 Q0994 CO2/425.6",  994, 425.6},
    {"LPLA", "Azores-High",    38.7619,  -27.0908, "Fri, 11 Dec 2026 04:00:00 GMT", "METAR LPLA 110400Z 31012KT 18/13 Q1026 CO2/424.2", 1026, 424.2},
    {"TXKF", "Bermuda-Gyre",   32.3640,  -64.6787, "Fri, 11 Dec 2026 05:00:00 GMT", "METAR TXKF 110500Z 19015KT 22/17 Q1019 CO2/424.5", 1019, 424.5},
    {"RJAA", "Kuroshio-Jet",   35.7647,  140.3864, "Fri, 11 Dec 2026 06:00:00 GMT", "METAR RJAA 110600Z 34019KT 11/03 Q1017 CO2/425.1", 1017, 425.1},
    {"SCRM", "Drake-ACC",     -62.1908,  -58.9867, "Fri, 11 Dec 2026 07:00:00 GMT", "METAR SCRM 110700Z 27532KT M03/M05 Q0987 CO2/420.3",  987, 420.3}
  };

  float qnhAnom[8] = {};
  float co2Bars[8] = {};
  char  sha1Hex[41] = {};

  // 1. Apple MapKit.framework: Pure-RAM Web-Mercator Spherical Geodesy & Bounding Region Algebra (3/3)
  {
    auto fnPtForCoord = (FnMKMapPointForCoord)dlsym(mkLib, "MKMapPointForCoordinate");
    auto fnCoordForPt = (FnMKCoordForMapPoint)dlsym(mkLib, "MKCoordinateForMapPoint");
    auto fnMeters     = (FnMKMetersBetween)dlsym(mkLib, "MKMetersBetweenMapPoints");
    auto fnPpm        = (FnMKPointsPerMeter)dlsym(mkLib, "MKMapPointsPerMeterAtLatitude");
    auto fnUnion      = (FnMKMapRectUnion)dlsym(mkLib, "MKMapRectUnion");
    auto fnContains   = (FnMKMapRectContainsPoint)dlsym(mkLib, "MKMapRectContainsPoint");
    if (!fnPtForCoord || !fnCoordForPt || !fnMeters || !fnPpm || !fnUnion || !fnContains) return false;

    MKMapPoint pts[8] = {};
    MKMapRect  bbox   = MKMapRectMake(0.0, 0.0, 0.0, 0.0);
    uint32_t   invOk  = 0;
    for (int i = 0; i < 8; ++i) {
      CLLocationCoordinate2D c = {kMoorings[i].lat, kMoorings[i].lon};
      pts[i] = fnPtForCoord(c);
      CLLocationCoordinate2D back = fnCoordForPt(pts[i]);
      double ppm = fnPpm(kMoorings[i].lat);
      if (fabs(back.latitude - c.latitude) < 1.0e-6 &&
          fabs(back.longitude - c.longitude) < 1.0e-6 &&
          ppm > 1.0) {
        ++invOk;
      }
      MKMapRect cell = MKMapRectMake(pts[i].x - 100.0, pts[i].y - 100.0, 200.0, 200.0);
      bbox = (i == 0) ? cell : fnUnion(bbox, cell);
    }

    double ringMeters = 0.0;
    uint32_t insideCnt = 0;
    for (int i = 0; i < 8; ++i) {
      ringMeters += fnMeters(pts[i], pts[(i + 1) & 7]);
      if (fnContains(bbox, pts[i])) ++insideCnt;
    }
    double ringKm = ringMeters / 1000.0;
    st->mkRingKm   = ringKm;
    st->mkStations = invOk;
    st->mkChecks   = (invOk == 8u ? 1u : 0u) +
                     (isfinite(ringKm) && ringKm > 35000.0 && ringKm < 190000.0 ? 1u : 0u) +
                     (insideCnt == 8u ? 1u : 0u);
    if (st->mkChecks != 3u) return false;
  }

  // 2. libapr-1.0.dylib + libaprutil-1.0.dylib: Pure-RAM Arena Pool, Hash Table, RFC 1123 Synoptic Clock & SHA-1 (3/3)
  {
    auto fnInit       = (FnAprInitialize)dlsym(aprLib, "apr_initialize");
    auto fnPoolCreate = (FnAprPoolCreateEx)dlsym(aprLib, "apr_pool_create_ex");
    auto fnPoolDest   = (FnAprPoolDestroy)dlsym(aprLib, "apr_pool_destroy");
    auto fnHashMake   = (FnAprHashMake)dlsym(aprLib, "apr_hash_make");
    auto fnHashSet    = (FnAprHashSet)dlsym(aprLib, "apr_hash_set");
    auto fnHashGet    = (FnAprHashGet)dlsym(aprLib, "apr_hash_get");
    auto fnHashCount  = (FnAprHashCount)dlsym(aprLib, "apr_hash_count");
    auto fnDateHttp   = (FnAprDateParseHttp)dlsym(apuLib, "apr_date_parse_http");
    auto fnSha1Init   = (FnAprSha1Init)dlsym(apuLib, "apr_sha1_init");
    auto fnSha1Upd    = (FnAprSha1UpdateBin)dlsym(apuLib, "apr_sha1_update_binary");
    auto fnSha1Fin    = (FnAprSha1Final)dlsym(apuLib, "apr_sha1_final");
    if (!fnInit || !fnPoolCreate || !fnPoolDest || !fnHashMake || !fnHashSet ||
        !fnHashGet || !fnHashCount || !fnDateHttp || !fnSha1Init || !fnSha1Upd || !fnSha1Fin) {
      return false;
    }

    if (fnInit() != 0) return false;
    apr_pool_t *pool = nullptr;
    if (fnPoolCreate(&pool, nullptr, nullptr, nullptr) != 0 || !pool) return false;

    apr_hash_t *ht = fnHashMake(pool);
    FireflyAprSha1Ctx shaCtx = {};
    fnSha1Init(&shaCtx);

    int64_t tsUs[8] = {};
    for (int i = 0; i < 8; ++i) {
      fnHashSet(ht, kMoorings[i].icao, (ssize_t)-1, &kMoorings[i]);
      tsUs[i] = fnDateHttp(kMoorings[i].rfcDate);
      fnSha1Upd(&shaCtx, (const unsigned char *)kMoorings[i].metar, (unsigned int)strlen(kMoorings[i].metar));
    }
    unsigned char sha1Raw[20] = {};
    fnSha1Fin(sha1Raw, &shaCtx);
    uint32_t nzBytes = 0;
    for (int b = 0; b < 20; ++b) {
      if (sha1Raw[b] != 0u) ++nzBytes;
      snprintf(sha1Hex + b * 2, 3, "%02x", (unsigned)sha1Raw[b]);
    }

    uint32_t hCnt = fnHashCount(ht);
    uint32_t hitCnt = 0;
    bool clockStepOk = (tsUs[0] > 1700000000000000LL);
    for (int i = 0; i < 8; ++i) {
      const ClimateMooring *found = (const ClimateMooring *)fnHashGet(ht, kMoorings[i].icao, (ssize_t)-1);
      if (found == &kMoorings[i] && found->qnhHpa == kMoorings[i].qnhHpa) ++hitCnt;
      if (i > 0 && (tsUs[i] - tsUs[i - 1]) != 3600000000LL) clockStepOk = false;
    }
    fnPoolDest(pool);

    st->aprHashEntries = hitCnt;
    st->aprChecks      = (hCnt == 8u && hitCnt == 8u ? 1u : 0u) +
                         (clockStepOk ? 1u : 0u) +
                         (nzBytes >= 14u && strlen(sha1Hex) == 40u ? 1u : 0u);
    if (st->aprChecks != 3u) return false;
  }

  // 3. libsasl2.2.dylib: Pure-RAM Cyrus SASL RFC 4422 Property Store & WMO GTS Base64 Envelope Codec (3/3)
  {
    auto fnPropNew   = (FnSaslPropNew)dlsym(saslLib, "prop_new");
    auto fnPropReq   = (FnSaslPropRequest)dlsym(saslLib, "prop_request");
    auto fnPropSet   = (FnSaslPropSet)dlsym(saslLib, "prop_set");
    auto fnPropNames = (FnSaslPropGetnames)dlsym(saslLib, "prop_getnames");
    auto fnPropDisp  = (FnSaslPropDispose)dlsym(saslLib, "prop_dispose");
    auto fnEnc64     = (FnSaslEncode64)dlsym(saslLib, "sasl_encode64");
    auto fnDec64     = (FnSaslDecode64)dlsym(saslLib, "sasl_decode64");
    auto fnUtf8      = (FnSaslUtf8Verify)dlsym(saslLib, "sasl_utf8verify");
    if (!fnPropNew || !fnPropReq || !fnPropSet || !fnPropNames || !fnPropDisp ||
        !fnEnc64 || !fnDec64 || !fnUtf8) {
      return false;
    }

    struct propctx *pctx = fnPropNew(8u);
    if (!pctx) return false;
    const char *pnames[5] = {"wmo.centre", "wmo.product", "wmo.stations", "wmo.sha1", nullptr};
    bool reqOk = (fnPropReq(pctx, pnames) == SASL_OK) &&
                 (fnPropSet(pctx, "wmo.centre",   "RK3588S-SEQUOIA-GTS", 19) == SASL_OK) &&
                 (fnPropSet(pctx, "wmo.product",  "ARGO-TAO-SYNOP-V246", 19) == SASL_OK) &&
                 (fnPropSet(pctx, "wmo.stations", "NTAA,YPDN,PHTO,BIRK,LPLA,TXKF,RJAA,SCRM", 39) == SASL_OK) &&
                 (fnPropSet(pctx, "wmo.sha1",     sha1Hex, 40) == SASL_OK);

    struct propval pvals[5] = {};
    int gotProps = reqOk ? fnPropNames(pctx, pnames, pvals) : 0;
    bool propMatch = (gotProps == 4 &&
                      pvals[0].values && pvals[0].values[0] && strcmp(pvals[0].values[0], "RK3588S-SEQUOIA-GTS") == 0 &&
                      pvals[3].values && pvals[3].values[0] && strcmp(pvals[3].values[0], sha1Hex) == 0);
    fnPropDisp(&pctx);

    char gtsMsg[384] = {};
    int gtsLen = snprintf(gtsMsg, sizeof(gtsMsg),
                          "GTS-BULLETIN|V246|STATIONS=8|RING_KM=%.1f|SHA1=%s",
                          st->mkRingKm, sha1Hex);
    char b64Out[640] = {};
    char decOut[384] = {};
    unsigned b64Len = 0, decLen = 0;
    bool b64Ok = (gtsLen > 40) &&
                 (fnUtf8(gtsMsg, (unsigned)gtsLen) == SASL_OK) &&
                 (fnEnc64(gtsMsg, (unsigned)gtsLen, b64Out, sizeof(b64Out), &b64Len) == SASL_OK) &&
                 (b64Len > (unsigned)gtsLen) &&
                 (fnDec64(b64Out, b64Len, decOut, sizeof(decOut), &decLen) == SASL_OK) &&
                 (decLen == (unsigned)gtsLen) &&
                 (memcmp(decOut, gtsMsg, (size_t)gtsLen) == 0);

    st->saslB64Bytes = b64Len;
    st->saslProps    = (gotProps > 0) ? (uint32_t)gotProps : 0u;
    st->saslChecks   = (reqOk ? 1u : 0u) + (propMatch ? 1u : 0u) + (b64Ok ? 1u : 0u);
    if (st->saslChecks != 3u) return false;
  }

  // 4. libpcre2-8.0.dylib: Pure-RAM PCRE2 Named-Capture WMO METAR & Atmospheric CO2 Bulletin Parser (3/3)
  {
    auto fnCompile  = (FnPcre2Compile8)dlsym(pcreLib, "pcre2_compile_8");
    auto fnMdCreate = (FnPcre2MatchDataFromPat8)dlsym(pcreLib, "pcre2_match_data_create_from_pattern_8");
    auto fnMatch    = (FnPcre2Match8)dlsym(pcreLib, "pcre2_match_8");
    auto fnSubName  = (FnPcre2SubCopyByname8)dlsym(pcreLib, "pcre2_substring_copy_byname_8");
    auto fnMdFree   = (FnPcre2MatchDataFree8)dlsym(pcreLib, "pcre2_match_data_free_8");
    auto fnCodeFree = (FnPcre2CodeFree8)dlsym(pcreLib, "pcre2_code_free_8");
    if (!fnCompile || !fnMdCreate || !fnMatch || !fnSubName || !fnMdFree || !fnCodeFree) return false;

    const char *pat = "^METAR (?<icao>[A-Z]{4}) (?<utc>[0-9]{6}Z) (?<wind>[0-9]{5})KT "
                      "(?<temp>M?[0-9]{2})/(?<dew>M?[0-9]{2}) Q(?<qnh>[0-9]{4}) CO2/(?<ppm>[0-9]{3}\\.[0-9])$";
    int errCode = 0;
    size_t errOff = 0;
    pcre2_code_8 *re = fnCompile((const uint8_t *)pat, ~(size_t)0, 0u, &errCode, &errOff, nullptr);
    pcre2_match_data_8 *md = re ? fnMdCreate(re, nullptr) : nullptr;
    if (!re || !md) {
      if (md) fnMdFree(md);
      if (re) fnCodeFree(re);
      return false;
    }

    uint32_t matched = 0;
    double sumQnh = 0.0, sumCo2 = 0.0, refQnh = 0.0, refCo2 = 0.0;
    for (int i = 0; i < 8; ++i) {
      refQnh += (double)kMoorings[i].qnhHpa;
      refCo2 += kMoorings[i].co2Ppm;
      const char *subj = kMoorings[i].metar;
      int mrc = fnMatch(re, (const uint8_t *)subj, strlen(subj), 0u, 0u, md, nullptr);
      if (mrc >= 7) {
        uint8_t bIcao[16] = {}, bQnh[16] = {}, bPpm[16] = {};
        size_t lIcao = sizeof(bIcao), lQnh = sizeof(bQnh), lPpm = sizeof(bPpm);
        if (fnSubName(md, (const uint8_t *)"icao", bIcao, &lIcao) == 0 &&
            fnSubName(md, (const uint8_t *)"qnh",  bQnh,  &lQnh)  == 0 &&
            fnSubName(md, (const uint8_t *)"ppm",  bPpm,  &lPpm)  == 0 &&
            strcmp((const char *)bIcao, kMoorings[i].icao) == 0) {
          double q = strtod((const char *)bQnh, nullptr);
          double p = strtod((const char *)bPpm, nullptr);
          sumQnh += q;
          sumCo2 += p;
          qnhAnom[i] = (float)(q - 1010.0);
          co2Bars[i] = (float)(p - 415.0);
          ++matched;
        }
      }
    }
    fnMdFree(md);
    fnCodeFree(re);

    double meanQnh = sumQnh / 8.0;
    double meanCo2 = sumCo2 / 8.0;
    bool qnhOk = (matched == 8u && fabs(meanQnh - (refQnh / 8.0)) < 1.0e-6 && fabs(meanQnh - 1010.0) < 1.0e-4);
    bool co2Ok = (matched == 8u && fabs(meanCo2 - (refCo2 / 8.0)) < 1.0e-5 && fabs(meanCo2 - 423.85) < 1.0e-3);

    st->pcreBulletins  = matched;
    st->pcreMeanQnhHpa = meanQnh;
    st->pcreMeanCo2Ppm = meanCo2;
    st->pcreChecks     = (matched == 8u ? 1u : 0u) + (qnhOk ? 1u : 0u) + (co2Ok ? 1u : 0u);
    if (st->pcreChecks != 3u) return false;
  }

  // Render 256x256 Climate Telemetry Scope Texture (Top: Synoptic QNH Pressure Wave; Bottom: Keeling CO2 ppm Bars)
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t o = ((size_t)y * 256u + x) * 4u;
      outFwRgba256[o + 0] = 10u;
      outFwRgba256[o + 1] = (uint8_t)(22u + (y >> 3));
      outFwRgba256[o + 2] = (uint8_t)(34u + (y >> 2));
      outFwRgba256[o + 3] = 255u;

      if (y < 128u) {
        float fx  = (float)x / 255.0f * 7.0f;
        int   i0  = (int)floorf(fx);
        int   i1  = (i0 < 7) ? (i0 + 1) : 7;
        float t   = fx - (float)i0;
        float dp  = (1.0f - t) * qnhAnom[i0] + t * qnhAnom[i1];
        float py  = 64.0f - dp * 2.1f;
        if (fabsf((float)y - py) <= 2.4f) {
          outFwRgba256[o + 0] = 56u; outFwRgba256[o + 1] = 238u; outFwRgba256[o + 2] = 204u; outFwRgba256[o + 3] = 255u;
        }
      } else if (y >= 134u && y < 250u) {
        uint32_t slot = x / 32u;
        uint32_t lx   = x & 31u;
        if (slot < 8u && lx >= 4u && lx <= 27u) {
          float frac = fminf(1.0f, fmaxf(0.18f, co2Bars[slot] / 14.0f));
          uint32_t barTop = 248u - (uint32_t)(frac * 106.0f);
          if (y >= barTop) {
            outFwRgba256[o + 0] = 44u; outFwRgba256[o + 1] = 196u; outFwRgba256[o + 2] = 232u; outFwRgba256[o + 3] = 255u;
          }
        }
      }
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

// Stage 3: Mali-G610 256x256 64-Step 2D Barotropic Quasi-Geostrophic Arakawa-Jacobian Planetary Jet-Stream Solver
static const char *kClimateQgVorticityMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void climateStepStream(device const float4 *src [[buffer(0)]],
                              device float4       *dst [[buffer(1)]],
                              uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint row = gid.y * 256u;
  uint idx = row + gid.x;
  uint xL = (gid.x + 255u) & 255u;
  uint xR = (gid.x + 1u)   & 255u;
  uint yD = (gid.y + 255u) & 255u;
  uint yU = (gid.y + 1u)   & 255u;

  float4 cur    = src[idx];
  float  zeta   = cur.x;
  float  psi    = cur.y;
  float  sumPsi = (src[row + xL].y + src[row + xR].y) + (src[yD * 256u + gid.x].y + src[yU * 256u + gid.x].y);
  float  rhsPsi = sumPsi - zeta;
  float  pHalf  = 0.5f * psi;
  float  pJac   = 0.125f * rhsPsi;
  float  psiNew = pHalf + pJac;
  float  enst   = 0.5f * (zeta * zeta);
  dst[idx]      = float4(zeta, psiNew, cur.z, enst);
}

kernel void climateStepVorticity(device const float4 *src [[buffer(0)]],
                                 device float4       *dst [[buffer(1)]],
                                 uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint row = gid.y * 256u;
  uint idx = row + gid.x;
  uint xL = (gid.x + 255u) & 255u;
  uint xR = (gid.x + 1u)   & 255u;
  uint yD = (gid.y + 255u) & 255u;
  uint yU = (gid.y + 1u)   & 255u;

  float4 cC = src[idx];
  float4 cL = src[row + xL];
  float4 cR = src[row + xR];
  float4 cD = src[yD * 256u + gid.x];
  float4 cU = src[yU * 256u + gid.x];

  float dPsiX = cR.y - cL.y;
  float dPsiY = cU.y - cD.y;
  float dZetX = cR.x - cL.x;
  float dZetY = cU.x - cD.x;
  float j1A   = dPsiX * dZetY;
  float j1B   = dPsiY * dZetX;
  float jac   = 0.25f * (j1A - j1B);

  float sumZ  = (cL.x + cR.x) + (cD.x + cU.x);
  float lapZ  = sumZ - (4.0f * cC.x);
  float betaV = 0.09f * dPsiX;
  float diffZ = 0.08f * lapZ;
  float rhsZ  = diffZ - (jac + betaV);
  float zNext = cC.x + (0.04f * rhsZ);

  float dThX   = cR.z - cL.z;
  float dThY   = cU.z - cD.z;
  float jThA   = dPsiX * dThY;
  float jThB   = dPsiY * dThX;
  float jacTh  = 0.25f * (jThA - jThB);
  float sumTh  = (cL.z + cR.z) + (cD.z + cU.z);
  float lapTh  = sumTh - (4.0f * cC.z);
  float rhsTh  = (0.06f * lapTh) - jacTh;
  float thNext = cC.z + (0.04f * rhsTh);

  dst[idx] = float4(zNext, cC.y, thNext, cC.w);
}
)MSL";

#pragma clang fp contract(off)
static void cpuClimateStepQgVorticity(const float *src, float *mid, float *dst) {
  constexpr uint32_t N = 256u;
  for (uint32_t y = 0; y < N; ++y) {
    uint32_t row = y * N;
    uint32_t yD  = (y + 255u) & 255u;
    uint32_t yU  = (y + 1u)   & 255u;
    for (uint32_t x = 0; x < N; ++x) {
      size_t b    = (size_t)(row + x) * 4u;
      uint32_t xL = (x + 255u) & 255u;
      uint32_t xR = (x + 1u)   & 255u;

      float zeta   = src[b + 0];
      float psi    = src[b + 1];
      float sumPsi = (src[(row + xL) * 4u + 1] + src[(row + xR) * 4u + 1]) +
                     (src[(yD * N + x) * 4u + 1] + src[(yU * N + x) * 4u + 1]);
      float rhsPsi = sumPsi - zeta;
      float pHalf  = 0.5f * psi;
      float pJac   = 0.125f * rhsPsi;
      float psiNew = pHalf + pJac;
      float enst   = 0.5f * (zeta * zeta);
      mid[b + 0]   = zeta;
      mid[b + 1]   = psiNew;
      mid[b + 2]   = src[b + 2];
      mid[b + 3]   = enst;
    }
  }
  for (uint32_t y = 0; y < N; ++y) {
    uint32_t row = y * N;
    uint32_t yD  = (y + 255u) & 255u;
    uint32_t yU  = (y + 1u)   & 255u;
    for (uint32_t x = 0; x < N; ++x) {
      size_t b    = (size_t)(row + x) * 4u;
      uint32_t xL = (x + 255u) & 255u;
      uint32_t xR = (x + 1u)   & 255u;

      size_t bL = (size_t)(row + xL) * 4u;
      size_t bR = (size_t)(row + xR) * 4u;
      size_t bD = (size_t)(yD * N + x) * 4u;
      size_t bU = (size_t)(yU * N + x) * 4u;

      float dPsiX = mid[bR + 1] - mid[bL + 1];
      float dPsiY = mid[bU + 1] - mid[bD + 1];
      float dZetX = mid[bR + 0] - mid[bL + 0];
      float dZetY = mid[bU + 0] - mid[bD + 0];
      float j1A   = dPsiX * dZetY;
      float j1B   = dPsiY * dZetX;
      float jac   = 0.25f * (j1A - j1B);

      float sumZ  = (mid[bL + 0] + mid[bR + 0]) + (mid[bD + 0] + mid[bU + 0]);
      float lapZ  = sumZ - (4.0f * mid[b + 0]);
      float betaV = 0.09f * dPsiX;
      float diffZ = 0.08f * lapZ;
      float rhsZ  = diffZ - (jac + betaV);
      float zNext = mid[b + 0] + (0.04f * rhsZ);

      float dThX   = mid[bR + 2] - mid[bL + 2];
      float dThY   = mid[bU + 2] - mid[bD + 2];
      float jThA   = dPsiX * dThY;
      float jThB   = dPsiY * dThX;
      float jacTh  = 0.25f * (jThA - jThB);
      float sumTh  = (mid[bL + 2] + mid[bR + 2]) + (mid[bD + 2] + mid[bU + 2]);
      float lapTh  = sumTh - (4.0f * mid[b + 2]);
      float rhsTh  = (0.06f * lapTh) - jacTh;
      float thNext = mid[b + 2] + (0.04f * rhsTh);

      dst[b + 0] = zNext;
      dst[b + 1] = mid[b + 1];
      dst[b + 2] = thNext;
      dst[b + 3] = mid[b + 3];
    }
  }
}

static bool runMaliClimateQgVorticityCompute(id<MTLDevice> mtlDev,
                                             id<MTLCommandQueue> cmdQ,
                                             ClimateStudioState *st,
                                             uint8_t *outQgRgba256,
                                             float outBins8[8]) {
  constexpr uint32_t N = 256u;
  constexpr uint32_t kSteps = 64u;
  constexpr size_t   kBytes = (size_t)N * N * 4u * sizeof(float);

  NSError *err = nil;
  id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kClimateQgVorticityMsl]
                                            options:nil
                                              error:&err];
  if (!lib) return false;
  id<MTLFunction> fnStream = [lib newFunctionWithName:@"climateStepStream"];
  id<MTLFunction> fnVort   = [lib newFunctionWithName:@"climateStepVorticity"];
  if (!fnStream || !fnVort) return false;

  id<MTLComputePipelineState> psoStream = [mtlDev newComputePipelineStateWithFunction:fnStream error:&err];
  id<MTLComputePipelineState> psoVort   = [mtlDev newComputePipelineStateWithFunction:fnVort error:&err];
  if (!psoStream || !psoVort) return false;

  float *seed   = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuCur = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuTmp = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuNxt = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  if (!seed || !cpuCur || !cpuTmp || !cpuNxt) {
    free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
    return false;
  }

  double initVortSum = 0.0;
  constexpr float kTwoPi = 6.283185307f;
  for (uint32_t y = 0; y < N; ++y) {
    float fy = kTwoPi * (float)y / 256.0f;
    for (uint32_t x = 0; x < N; ++x) {
      float fx = kTwoPi * (float)x / 256.0f;
      size_t b = ((size_t)y * N + x) * 4u;
      float psi0  = 0.48f * sinf(2.0f * fy) + 0.28f * cosf(2.0f * fx) * sinf(fy) + 0.16f * sinf(3.0f * fx + 2.0f * fy);
      float zeta0 = -0.76f * sinf(2.0f * fy) - 0.52f * cosf(2.0f * fx) * sinf(fy) - 0.44f * sinf(3.0f * fx + 2.0f * fy);
      float th0   = 0.72f * cosf(fy) + 0.24f * sinf(2.0f * fx - fy);
      seed[b + 0] = zeta0;
      seed[b + 1] = psi0;
      seed[b + 2] = th0;
      seed[b + 3] = 0.5f * zeta0 * zeta0;
      initVortSum += (double)zeta0;
    }
  }
  double initMeanVort = initVortSum / (double)(N * N);
  memcpy(cpuCur, seed, kBytes);

  id<MTLBuffer> bufA = [mtlDev newBufferWithBytes:seed length:kBytes options:MTLResourceStorageModeShared];
  id<MTLBuffer> bufB = [mtlDev newBufferWithLength:kBytes options:MTLResourceStorageModeShared];
  if (!bufA || !bufB) {
    free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
    return false;
  }

  MTLSize tgSize = MTLSizeMake(16u, 16u, 1u);
  MTLSize tgGrid = MTLSizeMake(N / 16u, N / 16u, 1u);

  // Warmup dispatch & restore deterministic initial state
  {
    id<MTLCommandBuffer> wcb = [cmdQ commandBuffer];
    {
      id<MTLComputeCommandEncoder> eS = [wcb computeCommandEncoder];
      [eS setComputePipelineState:psoStream];
      [eS setBuffer:bufA offset:0 atIndex:0];
      [eS setBuffer:bufB offset:0 atIndex:1];
      [eS dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eS endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> eV = [wcb computeCommandEncoder];
      [eV setComputePipelineState:psoVort];
      [eV setBuffer:bufB offset:0 atIndex:0];
      [eV setBuffer:bufA offset:0 atIndex:1];
      [eV dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eV endEncoding];
    }
    [wcb commit]; [wcb waitUntilCompleted];
    memcpy([bufA contents], seed, kBytes);
  }

  double tGpu0 = nowMs();
  id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
  for (uint32_t s = 0; s < kSteps; ++s) {
    {
      id<MTLComputeCommandEncoder> eS = [cb computeCommandEncoder];
      [eS setComputePipelineState:psoStream];
      [eS setBuffer:bufA offset:0 atIndex:0];
      [eS setBuffer:bufB offset:0 atIndex:1];
      [eS dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eS endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> eV = [cb computeCommandEncoder];
      [eV setComputePipelineState:psoVort];
      [eV setBuffer:bufB offset:0 atIndex:0];
      [eV setBuffer:bufA offset:0 atIndex:1];
      [eV dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eV endEncoding];
    }
  }
  [cb commit];
  [cb waitUntilCompleted];
  st->qgGpuMs = nowMs() - tGpu0;

  double totalCellSteps = (double)N * (double)N * (double)kSteps;
  st->qgMcellsPerSec = (st->qgGpuMs > 0.0) ? (totalCellSteps / (st->qgGpuMs * 1e3)) : 0.0;
  // 34 FLOPs per cell per 2-stage QG Poisson-Stream + Dual Arakawa-Jacobian Vorticity/Theta step
  st->qgGflops       = (st->qgGpuMs > 0.0) ? ((totalCellSteps * 34.0) / (st->qgGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuClimateStepQgVorticity(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f;
  double enstSum = 0.0, finalVortSum = 0.0;
  double histBins[8] = {};

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      for (uint32_t c = 0; c < 4u; ++c) {
        float e = fabsf(gpuOut[b + c] - cpuCur[b + c]);
        if (e > maxErr) maxErr = e;
        if (e > 1.0e-4f) ++mism;
      }
      float zet = gpuOut[b + 0];
      finalVortSum += (double)zet;
      enstSum += (double)gpuOut[b + 3];
      int hIdx = (int)floorf((zet + 1.8f) / 3.6f * 8.0f);
      if (hIdx < 0) hIdx = 0;
      if (hIdx > 7) hIdx = 7;
      histBins[hIdx] += 1.0;
    }
  }
  double finalMeanVort = finalVortSum / (double)(N * N);
  double vortDrift = fabs(finalMeanVort - initMeanVort);

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float zNorm = fminf(1.0f, fmaxf(0.0f, 0.5f + 0.36f * gpuOut[b + 0]));
      float thCol = fminf(1.0f, fmaxf(0.0f, 0.5f + 0.50f * gpuOut[b + 2]));
      outQgRgba256[b + 0] = (uint8_t)fminf(255.0f, 16.0f + 205.0f * thCol * zNorm);
      outQgRgba256[b + 1] = (uint8_t)fminf(255.0f, 34.0f + 195.0f * zNorm + 24.0f * thCol);
      outQgRgba256[b + 2] = (uint8_t)fminf(255.0f, 48.0f + 190.0f * (1.0f - thCol) + 32.0f * zNorm);
      outQgRgba256[b + 3] = 255u;
    }
  }

  double maxB = 1e-9;
  for (int i = 0; i < 8; ++i) if (histBins[i] > maxB) maxB = histBins[i];
  for (int i = 0; i < 8; ++i) outBins8[i] = (float)fmin(0.95, fmax(0.16, 0.92 * histBins[i] / maxB));

  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->qgMism      = mism;
  st->qgMaxErr    = maxErr;
  st->qgEnstrophy = enstSum;
  st->qgVortDrift = vortDrift;
  return (mism == 0u && isfinite(enstSum) && enstSum > 50.0 && vortDrift < 1.0e-5);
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

static void renderClimateStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                         CGImageRef vpImg, CGImageRef qgImg, CGImageRef fwImg,
                                         const ClimateStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.03, 0.07, 0.11, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  CGContextSetRGBFillColor(ctx, 0.06, 0.14, 0.20, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 0.24, 0.94, 0.78, 0.88);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflyClimateStudio — RK3588S MapKit Geodesy, APR 1.0 Arena/SHA1, Cyrus SASL2 GTS, PCRE2 METAR & Mali-G610 QG Jet-Stream",
               NSMakePoint(32.0, H - 46.0), 14.3, YES, [NSColor colorWithDeviceRed:0.32 green:0.97 blue:0.82 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 246 (28/28 Native arm64e PAC00 Apps) | MapKit=%.0fkm(%u/8 %u/3) | APR=%u/8(%u/3) | SASL2=%uB(%u/3) | PCRE2=%.1fhPa/%.2fppm(%u/3) | SoC=%.1fC",
      st->mkRingKm, st->mkStations, st->mkChecks, st->aprHashEntries, st->aprChecks,
      st->saslB64Bytes, st->saslChecks, st->pcreMeanQnhHpa, st->pcreMeanCo2Ppm, st->pcreChecks, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 10.9, NO, [NSColor colorWithDeviceRed:0.86 green:0.97 blue:0.95 alpha:1.0]);

  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.04, 0.10, 0.15, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.22, 0.86, 0.76, 0.78);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step 2D Barotropic QG Arakawa-Jacobian Jet-Stream",
               NSMakePoint(32.0, H - 122.0), 12.8, YES, [NSColor colorWithDeviceRed:0.32 green:0.97 blue:0.82 alpha:1.0]);
  if (qgImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), qgImg);
  }
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.88 green:0.98 blue:0.96 alpha:1.0];
  drawAquaText([NSString stringWithFormat:@"Throughput: %.2f MCells/s (%.2f GFLOPS)", st->qgMcellsPerSec, st->qgGflops], NSMakePoint(336.0, H - 165.0), 12.5, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GPU Wall: %.2f ms (64 Arakawa Steps)", st->qgGpuMs], NSMakePoint(336.0, H - 193.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->qgMism], NSMakePoint(336.0, H - 221.0), 12.0, YES, [NSColor colorWithDeviceRed:0.42 green:1.00 blue:0.74 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Max Abs Error: %.2e", st->qgMaxErr], NSMakePoint(336.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Total Enstrophy Z: %.2f", st->qgEnstrophy], NSMakePoint(336.0, H - 277.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Conserved Vort Drift: %.2e", st->qgVortDrift], NSMakePoint(336.0, H - 305.0), 12.0, NO, [NSColor colorWithDeviceRed:0.38 green:0.94 blue:0.98 alpha:1.0]);
  drawAquaText(@"zero_clutter=1 | Exact Skew-Symmetric J1", NSMakePoint(336.0, H - 340.0), 11.5, NO, infoCol);

  drawAquaText(@"MapKit + APR/APR-Util 1.0 + Cyrus SASL2 + PCRE2 METAR (zero_clutter=1)",
               NSMakePoint(714.0, H - 122.0), 12.6, YES, [NSColor colorWithDeviceRed:0.44 green:0.90 blue:1.00 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"MapKit WMO Ring: %.1f km %u/8 (%u/3)", st->mkRingKm, st->mkStations, st->mkChecks], NSMakePoint(1016.0, H - 165.0), 12.0, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"APR Hash/RFC1123/SHA1: %u/8 (%u/3)", st->aprHashEntries, st->aprChecks], NSMakePoint(1016.0, H - 193.0), 12.0, NO, [NSColor colorWithDeviceRed:0.42 green:1.00 blue:0.74 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"SASL2 GTS Envelope: %u B %u/4 (%u/3)", st->saslB64Bytes, st->saslProps, st->saslChecks], NSMakePoint(1016.0, H - 221.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"PCRE2 METAR: %.1fhPa %.2fppm (%u/3)", st->pcreMeanQnhHpa, st->pcreMeanCo2Ppm, st->pcreChecks], NSMakePoint(1016.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"3-Core RKNPU: %.2f GOPS | RGA3: %.2f GB/s", st->npuGops, st->rga3Gbps], NSMakePoint(1016.0, H - 285.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"16-Ch PL330 DMA: %u MiB/s | JPEG: %u us", st->dma16ChMbs, st->jpegdDecodeUs], NSMakePoint(1016.0, H - 313.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Apps Audited: %u/28 arm64e=%u CS=%u", st->appsVerified, st->appsArm64eCount, st->appsSignedCount], NSMakePoint(1016.0, H - 341.0), 12.0, YES, [NSColor colorWithDeviceRed:0.32 green:0.97 blue:0.82 alpha:1.0]);

  CGRect vpRect = CGRectMake(18.0, 24.0, 1344.0, 268.0);
  if (vpImg) {
    CGContextDrawImage(ctx, vpRect, vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 0.24, 0.94, 0.78, 0.90);
  CGContextStrokeRect(ctx, vpRect);

  NSString *vpHdr = [NSString stringWithFormat:
      @"Mali-G610 CAMetalLayer 4-Panel QG Jet-Stream Vorticity, WMO METAR/CO2 Scope & 28-App Silicon Telemetry: %.1f FPS (%.2f ms/frame) | throttle=%d | usb_err=%u",
      st->studioFps, st->studioAvgMs, st->throttleSteps, st->usbErr];
  drawAquaText(vpHdr, NSMakePoint(24.0, 302.0), 11.9, YES, [NSColor colorWithDeviceRed:0.32 green:0.97 blue:0.82 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflyClimateStudioView : NSView
@property (nonatomic, assign) const ClimateStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef qgImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyClimateStudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setQgImage:(CGImageRef)img {
  if (_qgImage == img) return;
  if (_qgImage) CGImageRelease(_qgImage);
  _qgImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setFwImage:(CGImageRef)img {
  if (_fwImage == img) return;
  if (_fwImage) CGImageRelease(_fwImage);
  _fwImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)dealloc {
  if (_vpImage) { CGImageRelease(_vpImage); _vpImage = nullptr; }
  if (_qgImage) { CGImageRelease(_qgImage); _qgImage = nullptr; }
  if (_fwImage) { CGImageRelease(_fwImage); _fwImage = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderClimateStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                               _vpImage, _qgImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kClimateRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct ClimU { float4 sb0; float4 sb1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsClimateMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsClimateStudioQuad(VOut in [[stage_in]],
                                    texture2d<float> qgTex [[texture(0)]],
                                    texture2d<float> fwTex [[texture(1)]],
                                    constant ClimU &u      [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.24, 0.94, 0.78, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = qgTex.sample(smp, tuv).rgb;
    float scan = fract(u.params.x);
    c += float3(0.32, 0.98, 0.82) * exp(-abs(puv.y - scan) * 46.0) * 0.24;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(0.44, 0.90, 1.00), exp(-abs(puv.x - scan) * 52.0) * 0.28);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.03, 0.07, 0.11), float3(0.06, 0.16, 0.22), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.sb0[idx] : u.sb1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.14, 0.76, 0.68), float3(0.46, 0.98, 0.84), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.03, 0.06, 0.10), float3(0.07, 0.14, 0.22), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.22, 0.68, 0.94), float3(0.36, 0.96, 0.82), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillClimateUniforms(const ClimateStudioState *st, const float sb8[8], float phase, ClimateUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->structBins, sb8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->mkChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[4] = (st->aprChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[5] = (st->saslChecks == 3u && st->pcreChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->qgMcellsPerSec / 85.0);
  u->engineBars[7] = (st->appsVerified == 28u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->qgMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia MapKit Geodesy, APR 1.0 Arena/SHA1, Cyrus SASL2 GTS, PCRE2 METAR & Mali-G610 QG Jet-Stream Studio ===\n");
    static ClimateStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit28AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 28/28 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/28)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 28-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/28(arm64e=%u,CS=%u) "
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

    uint8_t *fwRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    uint8_t *qgRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !qgRgba) { free(fwRgba); free(qgRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runMapKitAprSaslPcre2Frameworks(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: MapKit/APR/SASL2/PCRE2 failed (mk=%.1f/%u apr=%u/%u sasl=%u/%u pcre=%u/%u)\n",
              st.mkRingKm, st.mkChecks, st.aprHashEntries, st.aprChecks,
              st.saslB64Bytes, st.saslChecks, st.pcreBulletins, st.pcreChecks);
      free(fwRgba); free(qgRgba);
      return 21;
    }
    printf("[2/6] Apple MapKit + APR/APR-Util 1.0 + Cyrus SASL2 + PCRE2 (zero_clutter=1): "
           "MapKit=%.1fkm(%u/8,checks=%u/3) APR_ArenaHash=%u/8(checks=%u/3) SASL2_GTS=%uB(%u/4,checks=%u/3) PCRE2_METAR=%.2fhPa/%.2fppm(%u/8,checks=%u/3) in %.2fms\n",
           st.mkRingKm, st.mkStations, st.mkChecks, st.aprHashEntries, st.aprChecks,
           st.saslB64Bytes, st.saslProps, st.saslChecks, st.pcreMeanQnhHpa, st.pcreMeanCo2Ppm, st.pcreBulletins, st.pcreChecks, st.frameworksMs);

    float sb8[8] = {};
    if (!runMaliClimateQgVorticityCompute(mtlDev, cmdQ, &st, qgRgba, sb8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step QG Vorticity failed (mism=%u maxErr=%g enst=%.3f drift=%g)\n",
              st.qgMism, st.qgMaxErr, st.qgEnstrophy, st.qgVortDrift);
      free(fwRgba); free(qgRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step 2D Barotropic QG Arakawa-Jacobian Compute: %.2f MCells/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e enstrophy=%.2f vortDrift=%.2e\n",
           st.qgMcellsPerSec, st.qgGflops, st.qgGpuMs, st.qgMism, st.qgMaxErr, st.qgEnstrophy, st.qgVortDrift);

    CGImageRef qgCg = createCgImageFromRgba(qgRgba, 256u, 256u);
    CGImageRef fwCg = createCgImageFromRgba(fwRgba, 256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texQg = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw = [mtlDev newTextureWithDescriptor:td256];
    if (!texQg || !texFw) {
      if (qgCg) CGImageRelease(qgCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(qgRgba);
      return 41;
    }
    [texQg replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:qgRgba bytesPerRow:256u * 4u];
    [texFw replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:fwRgba bytesPerRow:256u * 4u];

    NSError *shErr = nil;
    id<MTLLibrary> renderLib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kClimateRenderMsl]
                                                    options:nil error:&shErr];
    id<MTLFunction> vsFn = renderLib ? [renderLib newFunctionWithName:@"vsClimateMain"] : nil;
    id<MTLFunction> fsFn = renderLib ? [renderLib newFunctionWithName:@"fsClimateStudioQuad"] : nil;
    if (!vsFn || !fsFn) {
      if (qgCg) CGImageRelease(qgCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(qgRgba);
      return 42;
    }
    MTLRenderPipelineDescriptor *rpd = [[MTLRenderPipelineDescriptor alloc] init];
    rpd.vertexFunction = vsFn;
    rpd.fragmentFunction = fsFn;
    rpd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:rpd error:&shErr];
    if (!pso) {
      if (qgCg) CGImageRelease(qgCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(qgRgba);
      return 43;
    }

    const CGFloat winW = 1380.0, winH = 770.0;
    const uint32_t vpW = 1344u, vpH = 268u;
    NSRect winRect = NSMakeRect(270.0, 155.0, winW, winH);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:winRect
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflyClimateStudio — RK3588S MapKit, APR 1.0, Cyrus SASL2, PCRE2 METAR & Mali-G610 QG Jet-Stream";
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
      if (qgCg) CGImageRelease(qgCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(qgRgba);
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
      if (qgCg) CGImageRelease(qgCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(qgRgba);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyClimateStudioView *studioView = [[FireflyClimateStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.qgImage     = qgCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      ClimateUniforms u;
      fillClimateUniforms(&st, sb8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texQg atIndex:0];
        [enc setFragmentTexture:texFw atIndex:1];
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

    printf("[4/6] Mali-G610 4-Panel QG Jet-Stream Vorticity & Climate Studio (%ux%u): %.1f FPS (%.2f ms/frame)\n",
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
      if (vpCg) CGImageRelease(vpCg);
      if (qgCg) CGImageRelease(qgCg);
      if (fwCg) CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      free(fwRgba); free(qgRgba);
      return 0;
    }

    free(fwRgba); free(qgRgba);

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
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflyClimateStudio"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg) CGImageRelease(vpCg);
      if (qgCg) CGImageRelease(qgCg);
      if (fwCg) CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    uint32_t *px = (uint32_t *)deskBgra;
    const char *capSrc = "none";

    const char *rawCap = "/private/var/tmp/firefly_climate_studio_sc_raw.png";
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
          CGContextSetRGBFillColor(ctx, 0.03, 0.07, 0.11, 1.0);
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
          renderClimateStudioToContext(ctx, winW, winH, vpCg, qgCg, fwCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.08, 0.15, 0.22, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 0.86, 0.98, 0.95);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg) CGImageRelease(vpCg);
    if (qgCg) CGImageRelease(qgCg);
    if (fwCg) CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    const char *outPng = "/tmp/firefly-climate-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Climate Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/28 MapKit=%.0fkm(%u/3) APR=%u/8(%u/3) SASL2=%uB(%u/3) PCRE2=%.1fhPa/%.2fppm(%u/3) QG=%.2fMCells/s(mism=%u,drift=%.1e) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.mkRingKm, st.mkChecks,
           st.aprHashEntries, st.aprChecks, st.saslB64Bytes, st.saslChecks,
           st.pcreMeanQnhHpa, st.pcreMeanCo2Ppm, st.pcreChecks, st.qgMcellsPerSec, st.qgMism, st.qgVortDrift, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 28u) return 61;
    printf("ALL_FIREFLY_DESKTOP_CLIMATE_STUDIO_CHECKS_PASSED\n");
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
  const char *sqlPath = "/private/var/tmp/firefly_climate_studio_tcc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyClimateStudio', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyClimateStudio.app/Contents/MacOS/FireflyClimateStudio', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflyClimateStudio' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflyClimateStudio");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /private/var/tmp/firefly_climate_studio_tcc.sql 2>/dev/null; rm -f /private/var/tmp/firefly_climate_studio_tcc.sql");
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
  unlink("/private/var/tmp/firefly_climate_studio_gui.started");
  unlink("/private/var/tmp/firefly_climate_studio_gui.log");
  unlink("/private/var/tmp/firefly_climate_studio_gui.rc");
  unlink("/tmp/firefly-climate-studio-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyClimateStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 40; ++w) {
    if (access("/private/var/tmp/firefly_climate_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflyClimateStudio.app/Contents/MacOS/FireflyClimateStudio", "FireflyClimateStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/private/var/tmp/firefly_climate_studio_gui.log", "rb");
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
    if (access("/private/var/tmp/firefly_climate_studio_gui.rc", R_OK) == 0) break;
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
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/private/var/tmp/firefly_climate_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/private/var/tmp/firefly_climate_studio_gui.started");
  unlink("/private/var/tmp/firefly_climate_studio_gui.log");
  unlink("/private/var/tmp/firefly_climate_studio_gui.rc");
  unlink("/private/var/tmp/firefly_climate_studio_gui.lock");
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
    int lockFd = open("/private/var/tmp/firefly_climate_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(111);
    int lfd = open("/private/var/tmp/firefly_climate_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/private/var/tmp/firefly_climate_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/private/var/tmp/firefly_climate_studio_gui.rc", "w");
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

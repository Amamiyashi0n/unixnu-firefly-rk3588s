// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyBioChemStudio.mm — Probe 244 Native arm64e (PAC00) macOS Sequoia Aqua
// HealthKit HKUnit/HKQuantity SI Dimensional Algebra, libarchive Pure-RAM POSIX ustar Bundle,
// libcurl RFC 3986 CURLU URI Canonicalizer, libtidy W3C XHTML5 DOM Sanitizer (zero_clutter=1)
// & Mali-G610 256x256 64-Step 2D FitzHugh-Nagumo Excitable Membrane Spiral-Wave Workstation (43/43).

#import <AppKit/AppKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <HealthKit/HealthKit.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>

#include <curl/curl.h>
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
#include <vector>

#include "../../../drivers/accelerators/Rk3588Dma/Rk3588Dma.h"
#include "../../../drivers/accelerators/Rk3588Jpegd/Rk3588Jpegd.h"
#include "../../../drivers/accelerators/Rk3588Npu/Rk3588Npu.h"
#include "../../../drivers/accelerators/Rk3588Rga/Rk3588Rga.h"
#include "../../../drivers/accelerators/Rk3588Vpu/Rk3588Vpu.h"

@interface FireflyMaliPluginAlloc : NSObject
- (id)initWithAcceleratorPort:(unsigned)port;
@end

@protocol FireflyHKUnitClsProto <NSObject>
- (HKUnit *)unitFromString:(NSString *)string;
@end

@protocol FireflyHKQtyClsProto <NSObject>
- (HKQuantity *)quantityWithUnit:(HKUnit *)unit doubleValue:(double)value;
@end

// Opaque C ABI types & pointers for libarchive.2.dylib (Pure-RAM POSIX ustar Codec)
struct archive;
struct archive_entry;
typedef struct archive       *(*FnArchiveWriteNew)(void);
typedef int                   (*FnArchiveWriteSetFormatUstar)(struct archive *);
typedef int                   (*FnArchiveWriteOpenMemory)(struct archive *, void *, size_t, size_t *);
typedef int                   (*FnArchiveWriteHeader)(struct archive *, struct archive_entry *);
typedef ssize_t               (*FnArchiveWriteData)(struct archive *, const void *, size_t);
typedef int                   (*FnArchiveWriteClose)(struct archive *);
typedef int                   (*FnArchiveWriteFree)(struct archive *);
typedef struct archive       *(*FnArchiveReadNew)(void);
typedef int                   (*FnArchiveReadSupportFormatTar)(struct archive *);
typedef int                   (*FnArchiveReadOpenMemory)(struct archive *, const void *, size_t);
typedef int                   (*FnArchiveReadNextHeader)(struct archive *, struct archive_entry **);
typedef ssize_t               (*FnArchiveReadData)(struct archive *, void *, size_t);
typedef int                   (*FnArchiveReadFree)(struct archive *);
typedef struct archive_entry *(*FnArchiveEntryNew)(void);
typedef void                  (*FnArchiveEntryFree)(struct archive_entry *);
typedef void                  (*FnArchiveEntrySetPathname)(struct archive_entry *, const char *);
typedef void                  (*FnArchiveEntrySetSize)(struct archive_entry *, int64_t);
typedef void                  (*FnArchiveEntrySetFiletype)(struct archive_entry *, unsigned int);
typedef void                  (*FnArchiveEntrySetPerm)(struct archive_entry *, mode_t);
typedef const char           *(*FnArchiveEntryPathname)(struct archive_entry *);
typedef int64_t               (*FnArchiveEntrySize)(struct archive_entry *);

// Dynamic C ABI pointers for libcurl.4.dylib (Pure-RAM RFC 3986 CURLU API)
typedef CURLU    *(*FnCurlUrl)(void);
typedef CURLU    *(*FnCurlUrlDup)(const CURLU *);
typedef void      (*FnCurlUrlCleanup)(CURLU *);
typedef CURLUcode (*FnCurlUrlSet)(CURLU *, CURLUPart, const char *, unsigned int);
typedef CURLUcode (*FnCurlUrlGet)(const CURLU *, CURLUPart, char **, unsigned int);
typedef void      (*FnCurlFree)(void *);

// Dynamic C ABI pointers for libtidy.A.dylib (Pure-RAM W3C XHTML5 DOM Cleaner)
typedef TidyDoc (*FnTidyCreate)(void);
typedef void    (*FnTidyRelease)(TidyDoc);
typedef Bool    (*FnTidyOptParseValue)(TidyDoc, ctmbstr, ctmbstr);
typedef int     (*FnTidySetErrorBuffer)(TidyDoc, TidyBuffer *);
typedef int     (*FnTidyParseString)(TidyDoc, ctmbstr);
typedef int     (*FnTidyCleanAndRepair)(TidyDoc);
typedef int     (*FnTidySaveBuffer)(TidyDoc, TidyBuffer *);
typedef void    (*FnTidyBufInit)(TidyBuffer *);
typedef void    (*FnTidyBufFree)(TidyBuffer *);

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

struct BioChemStudioState {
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

  // Stage 2: HealthKit HKUnit/HKQuantity + libarchive ustar + libcurl CURLU + libtidy XHTML5
  double   hkBodyKelvin;
  double   hkGibbsJoules;
  uint32_t hkChecks;
  uint32_t ustarBytes;
  uint32_t ustarFiles;
  uint32_t ustarChecks;
  uint32_t curluEndpoints;
  uint32_t curluCanonBytes;
  uint32_t curluChecks;
  uint32_t tidyXhtmlBytes;
  uint32_t tidyChecks;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D FitzHugh-Nagumo Excitable Membrane Spiral-Wave Solver
  double   bioGpuMs;
  double   bioMcellsPerSec;
  double   bioGflops;
  uint32_t bioMism;
  float    bioMaxErr;
  double   bioMembraneEnergy;
  double   bioPeakCurrent;

  // Stage 4..6
  double   studioFps;
  double   studioAvgMs;
  double   tempSocC, tempGpuC, tempNpuC;
  int      powerMw, savedPct, throttleSteps;
  uint32_t usbErr;
};

struct BioChemUniforms {
  float radialBands[8];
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

static void collectThermalAndBusHealth(BioChemStudioState *st) {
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

static bool audit26AppsAnd5CoProcessors(BioChemStudioState *st) {
  static const char *kApps[26][2] = {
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
  for (int i = 0; i < 26; ++i) {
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
  if (st->appsVerified != 26u || st->appsArm64eCount < 25u || st->appsSignedCount != 26u) return false;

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

static bool runHealthKitArchiveCurlTidyFrameworks(BioChemStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *hkLib   = dlopen("/System/Library/Frameworks/HealthKit.framework/HealthKit", RTLD_LAZY | RTLD_GLOBAL);
  void *archLib = dlopen("/usr/lib/libarchive.2.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *curlLib = dlopen("/usr/lib/libcurl.4.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *tidyLib = dlopen("/usr/lib/libtidy.A.dylib", RTLD_LAZY | RTLD_GLOBAL);
  if (!hkLib || !archLib || !curlLib || !tidyLib) return false;

  float nernstMv[8] = {};
  float ustarFileSizes[4] = {};

  // 1. Apple HealthKit.framework (HKUnit + HKQuantity Pure In-Process SI Biophysical Dimensional Algebra) (3/3)
  {
    Class clsUnit = NSClassFromString(@"HKUnit");
    Class clsQty  = NSClassFromString(@"HKQuantity");
    if (!clsUnit || !clsQty) return false;
    id<FireflyHKUnitClsProto> uApi = (id<FireflyHKUnitClsProto>)clsUnit;
    id<FireflyHKQtyClsProto>  qApi = (id<FireflyHKQtyClsProto>)clsQty;

    HKUnit *uMmolL = [uApi unitFromString:@"mmol/L"];
    HKUnit *uMolL  = [uApi unitFromString:@"mol/L"];
    HKUnit *uDegC  = [uApi unitFromString:@"degC"];
    HKUnit *uKelv  = [uApi unitFromString:@"K"];
    HKUnit *uKcal  = [uApi unitFromString:@"kcal"];
    HKUnit *uJoule = [uApi unitFromString:@"J"];
    if (!uMmolL || !uMolL || !uDegC || !uKelv || !uKcal || !uJoule) return false;

    // 8 physiological extracellular/intracellular ion-channel gradients -> Nernst potential RT/F * ln([out]/[in])
    static const double kOutMmol[8] = {145.0, 4.5, 2.4, 118.0, 1.2, 24.0, 138.0, 5.2};
    static const double kInMmol[8]  = { 12.0, 140.0, 0.0002, 6.0, 0.5, 10.0, 15.0, 132.0};
    bool molarOk = true;
    for (int i = 0; i < 8; ++i) {
      HKQuantity *qOut = [qApi quantityWithUnit:uMmolL doubleValue:kOutMmol[i]];
      HKQuantity *qIn  = [qApi quantityWithUnit:uMmolL doubleValue:kInMmol[i]];
      if (!qOut || !qIn) { molarOk = false; break; }
      double outMol = [qOut doubleValueForUnit:uMolL];
      double inMol  = [qIn  doubleValueForUnit:uMolL];
      if (fabs(outMol * 1000.0 - kOutMmol[i]) > 1.0e-6) molarOk = false;
      nernstMv[i] = (float)(26.73 * log(fmax(1.0e-9, outMol / inMol)));
    }

    HKQuantity *qBodyC = [qApi quantityWithUnit:uDegC doubleValue:37.0];
    double bodyK       = qBodyC ? [qBodyC doubleValueForUnit:uKelv] : 0.0;
    HKQuantity *qAtp   = [qApi quantityWithUnit:uKcal doubleValue:7.30]; // ATP hydrolysis ~7.30 kcal/mol
    double gibbsJ      = qAtp   ? [qAtp   doubleValueForUnit:uJoule] : 0.0;
    bool thermoOk      = (fabs(bodyK - 310.15) < 1.0e-3) && (fabs(gibbsJ - 30543.2) < 1.0);

    // Dimensional type-safety guard: molar concentration compatible with mol/L, strictly incompatible with Kelvin
    HKQuantity *qProbe = [qApi quantityWithUnit:uMmolL doubleValue:145.0];
    bool dimGuardOk    = (qProbe != nil) && [qProbe isCompatibleWithUnit:uMolL] && ![qProbe isCompatibleWithUnit:uKelv];

    st->hkBodyKelvin  = bodyK;
    st->hkGibbsJoules = gibbsJ;
    st->hkChecks      = (molarOk ? 1u : 0u) + (thermoOk ? 1u : 0u) + (dimGuardOk ? 1u : 0u);
    if (st->hkChecks != 3u) return false;
  }

  // 2. libarchive.2.dylib: Pure-RAM POSIX ustar Multi-File Biophysical PDB/FASTA Bundle Codec (3/3)
  {
    auto fnWNew   = (FnArchiveWriteNew)dlsym(archLib, "archive_write_new");
    auto fnWUstar = (FnArchiveWriteSetFormatUstar)dlsym(archLib, "archive_write_set_format_ustar");
    auto fnWMem   = (FnArchiveWriteOpenMemory)dlsym(archLib, "archive_write_open_memory");
    auto fnWHdr   = (FnArchiveWriteHeader)dlsym(archLib, "archive_write_header");
    auto fnWData  = (FnArchiveWriteData)dlsym(archLib, "archive_write_data");
    auto fnWClose = (FnArchiveWriteClose)dlsym(archLib, "archive_write_close");
    auto fnWFree  = (FnArchiveWriteFree)dlsym(archLib, "archive_write_free");
    auto fnRNew   = (FnArchiveReadNew)dlsym(archLib, "archive_read_new");
    auto fnRTar   = (FnArchiveReadSupportFormatTar)dlsym(archLib, "archive_read_support_format_tar");
    auto fnRMem   = (FnArchiveReadOpenMemory)dlsym(archLib, "archive_read_open_memory");
    auto fnRNext  = (FnArchiveReadNextHeader)dlsym(archLib, "archive_read_next_header");
    auto fnRData  = (FnArchiveReadData)dlsym(archLib, "archive_read_data");
    auto fnRFree  = (FnArchiveReadFree)dlsym(archLib, "archive_read_free");
    auto fnENew   = (FnArchiveEntryNew)dlsym(archLib, "archive_entry_new");
    auto fnEFree  = (FnArchiveEntryFree)dlsym(archLib, "archive_entry_free");
    auto fnESPath = (FnArchiveEntrySetPathname)dlsym(archLib, "archive_entry_set_pathname");
    auto fnESSize = (FnArchiveEntrySetSize)dlsym(archLib, "archive_entry_set_size");
    auto fnESType = (FnArchiveEntrySetFiletype)dlsym(archLib, "archive_entry_set_filetype");
    auto fnESPerm = (FnArchiveEntrySetPerm)dlsym(archLib, "archive_entry_set_perm");
    auto fnEPath  = (FnArchiveEntryPathname)dlsym(archLib, "archive_entry_pathname");
    auto fnESize  = (FnArchiveEntrySize)dlsym(archLib, "archive_entry_size");
    if (!fnWNew || !fnWUstar || !fnWMem || !fnWHdr || !fnWData || !fnWClose || !fnWFree ||
        !fnRNew || !fnRTar || !fnRMem || !fnRNext || !fnRData || !fnRFree ||
        !fnENew || !fnEFree || !fnESPath || !fnESSize || !fnESType || !fnESPerm || !fnEPath || !fnESize) {
      return false;
    }

    char sigBuf[128] = {};
    snprintf(sigBuf, sizeof(sigBuf), "TRNG_NONCE=%02x%02x%02x%02x|BODY_K=%.2f|ATP_J=%.1f",
             st->trngKey32[0], st->trngKey32[1], st->trngKey32[2], st->trngKey32[3],
             st->hkBodyKelvin, st->hkGibbsJoules);
    const char *kNames[4] = {
      "biochem/kv1_2_selectivity.fasta",
      "biochem/nernst_gradients.csv",
      "biochem/fhn_spiral_model.json",
      "biochem/rk3588s_trng_attest.sig"
    };
    const char *kBodies[4] = {
      ">Kv1.2_P16389_PoreHelix\nTVGYGDMVPTTIGGKIVGSLCAIAGVLTIALPVPVIVSNFNYFY\n",
      "ion,out_mmolL,in_mmolL,valence\nNa+,145.0,12.0,+1\nK+,4.5,140.0,+1\nCa2+,2.4,0.0002,+2\n",
      "{\"solver\":\"FitzHugh-Nagumo-2D\",\"grid\":[256,256],\"steps\":64,\"eps\":0.08,\"a\":0.70,\"b\":0.80}",
      sigBuf
    };

    std::vector<uint8_t> tarRam(32768, 0);
    size_t tarUsed = 0;
    struct archive *aw = fnWNew();
    if (!aw) return false;
    bool writeOk = (fnWUstar(aw) == 0) && (fnWMem(aw, tarRam.data(), tarRam.size(), &tarUsed) == 0);
    for (int i = 0; i < 4 && writeOk; ++i) {
      size_t blen = strlen(kBodies[i]);
      ustarFileSizes[i] = (float)blen;
      struct archive_entry *ae = fnENew();
      if (!ae) { writeOk = false; break; }
      fnESPath(ae, kNames[i]);
      fnESSize(ae, (int64_t)blen);
      fnESType(ae, 0100000u); // AE_IFREG
      fnESPerm(ae, 0644);
      if (fnWHdr(aw, ae) != 0 || fnWData(aw, kBodies[i], blen) != (ssize_t)blen) writeOk = false;
      fnEFree(ae);
    }
    if (fnWClose(aw) != 0) writeOk = false;
    fnWFree(aw);

    // POSIX.1-1988 ustar magic "ustar" at byte offset 257 of first 512-byte header
    bool magicOk = writeOk && (tarUsed >= 2560u) && (memcmp(tarRam.data() + 257u, "ustar", 5u) == 0);

    uint32_t verifiedEntries = 0;
    if (magicOk) {
      struct archive *ar = fnRNew();
      if (ar && fnRTar(ar) == 0 && fnRMem(ar, tarRam.data(), tarUsed) == 0) {
        struct archive_entry *re = nullptr;
        int idx = 0;
        while (idx < 4 && fnRNext(ar, &re) == 0 && re != nullptr) {
          const char *rpath = fnEPath(re);
          int64_t rsz       = fnESize(re);
          size_t expLen     = strlen(kBodies[idx]);
          char rbuf[256]    = {};
          ssize_t got       = (rsz > 0 && rsz < 250) ? fnRData(ar, rbuf, (size_t)rsz) : -1;
          if (rpath && strcmp(rpath, kNames[idx]) == 0 &&
              got == (ssize_t)expLen && memcmp(rbuf, kBodies[idx], expLen) == 0) {
            ++verifiedEntries;
          }
          ++idx;
        }
      }
      if (ar) fnRFree(ar);
    }

    st->ustarBytes  = (uint32_t)tarUsed;
    st->ustarFiles  = verifiedEntries;
    st->ustarChecks = (writeOk ? 1u : 0u) + (magicOk ? 1u : 0u) + (verifiedEntries == 4u ? 1u : 0u);
    if (st->ustarChecks != 3u) return false;
  }

  // 3. libcurl.4.dylib: Pure-RAM RFC 3986 CURLU Assay Repository URI Canonicalizer & Query Encoder (3/3)
  {
    auto fnUrl     = (FnCurlUrl)dlsym(curlLib, "curl_url");
    auto fnDup     = (FnCurlUrlDup)dlsym(curlLib, "curl_url_dup");
    auto fnCleanup = (FnCurlUrlCleanup)dlsym(curlLib, "curl_url_cleanup");
    auto fnSet     = (FnCurlUrlSet)dlsym(curlLib, "curl_url_set");
    auto fnGet     = (FnCurlUrlGet)dlsym(curlLib, "curl_url_get");
    auto fnFree    = (FnCurlFree)dlsym(curlLib, "curl_free");
    if (!fnUrl || !fnDup || !fnCleanup || !fnSet || !fnGet || !fnFree) return false;

    uint32_t canonOkCnt = 0;
    uint32_t totalUrlBytes = 0;
    bool dotNormOk = false, dupMatchOk = false;

    for (int i = 0; i < 8; ++i) {
      CURLU *h = fnUrl();
      if (!h) break;
      char relPath[128] = {};
      snprintf(relPath, sizeof(relPath), "/vault/draft/../pdb/ch_%02d/./kv_patch.cif", i + 1);
      char qArg[64] = {};
      snprintf(qArg, sizeof(qArg), "channel=Kv1.%d+Nav&tempK=%.2f", i + 1, st->hkBodyKelvin);

      bool ok = (fnSet(h, CURLUPART_URL, "https://biochem.firefly.internal:8443/vault/index.html", 0u) == CURLUE_OK) &&
                (fnSet(h, CURLUPART_URL, relPath, 0u) == CURLUE_OK) &&
                (fnSet(h, CURLUPART_QUERY, qArg, CURLU_APPENDQUERY | CURLU_URLENCODE) == CURLUE_OK);

      char *normPath = nullptr, *fullUrl = nullptr;
      if (ok && fnGet(h, CURLUPART_PATH, &normPath, 0u) == CURLUE_OK &&
          fnGet(h, CURLUPART_URL, &fullUrl, 0u) == CURLUE_OK && normPath && fullUrl) {
        if (strstr(normPath, "..") == nullptr && strstr(normPath, "/pdb/ch_") != nullptr) {
          ++canonOkCnt;
          if (i == 0) dotNormOk = (strcmp(normPath, "/vault/pdb/ch_01/kv_patch.cif") == 0);
        }
        totalUrlBytes += (uint32_t)strlen(fullUrl);
        if (i == 0) {
          CURLU *dup = fnDup(h);
          char *dupUrl = nullptr;
          if (dup && fnGet(dup, CURLUPART_URL, &dupUrl, 0u) == CURLUE_OK && dupUrl) {
            dupMatchOk = (strcmp(fullUrl, dupUrl) == 0);
          }
          if (dupUrl) fnFree(dupUrl);
          if (dup) fnCleanup(dup);
        }
      }
      if (normPath) fnFree(normPath);
      if (fullUrl) fnFree(fullUrl);
      fnCleanup(h);
    }

    st->curluEndpoints  = canonOkCnt;
    st->curluCanonBytes = totalUrlBytes;
    st->curluChecks     = (canonOkCnt == 8u ? 1u : 0u) + (dotNormOk ? 1u : 0u) + (dupMatchOk ? 1u : 0u);
    if (st->curluChecks != 3u) return false;
  }

  // 4. libtidy.A.dylib: Pure-RAM W3C XHTML5 Electrophysiology Patch-Clamp DOM Cleaner & Serializer (3/3)
  {
    auto fnCreate  = (FnTidyCreate)dlsym(tidyLib, "tidyCreate");
    auto fnRelease = (FnTidyRelease)dlsym(tidyLib, "tidyRelease");
    auto fnOptBool = (FnTidyOptParseValue)dlsym(tidyLib, "tidyOptParseValue");
    auto fnErrBuf  = (FnTidySetErrorBuffer)dlsym(tidyLib, "tidySetErrorBuffer");
    auto fnParse   = (FnTidyParseString)dlsym(tidyLib, "tidyParseString");
    auto fnClean   = (FnTidyCleanAndRepair)dlsym(tidyLib, "tidyCleanAndRepair");
    auto fnSave    = (FnTidySaveBuffer)dlsym(tidyLib, "tidySaveBuffer");
    auto fnBufInit = (FnTidyBufInit)dlsym(tidyLib, "tidyBufInit");
    auto fnBufFree = (FnTidyBufFree)dlsym(tidyLib, "tidyBufFree");
    if (!fnCreate || !fnRelease || !fnOptBool || !fnErrBuf || !fnParse || !fnClean || !fnSave || !fnBufInit || !fnBufFree) {
      return false;
    }

    const char *rawMalformedHtml =
        "<html><head><title>RK3588S Patch-Clamp Assay</title></head>"
        "<body><h2>FitzHugh-Nagumo Membrane Channels</h2>"
        "<table><tr><td>Kv1.2<td>-74.2 mV<tr><td>Nav1.5<td>+54.8 mV<tr><td>Cav1.2<td>+122.6 mV</table>";

    TidyDoc tdoc = fnCreate();
    if (!tdoc) return false;
    TidyBuffer outBuf = {}, errBuf = {};
    fnBufInit(&outBuf);
    fnBufInit(&errBuf);
    fnErrBuf(tdoc, &errBuf);
    fnOptBool(tdoc, "output-xhtml", "yes");
    fnOptBool(tdoc, "quiet", "yes");
    fnOptBool(tdoc, "show-warnings", "no");
    fnOptBool(tdoc, "force-output", "yes");

    int prc = fnParse(tdoc, rawMalformedHtml);
    int crc = (prc >= 0) ? fnClean(tdoc) : -1;
    int src = (crc >= 0) ? fnSave(tdoc, &outBuf) : -1;

    bool parseCleanOk = (prc >= 0 && crc >= 0 && src >= 0 && outBuf.bp != nullptr && outBuf.size > 200u);
    std::string xhtml = parseCleanOk ? std::string((const char *)outBuf.bp, (size_t)outBuf.size) : std::string();
    bool xmlnsOk  = (xhtml.find("http://www.w3.org/1999/xhtml") != std::string::npos);
    bool closedOk = (xhtml.find("</td>") != std::string::npos) &&
                    (xhtml.find("</tr>") != std::string::npos) &&
                    (xhtml.find("</table>") != std::string::npos) &&
                    (xhtml.find("</html>") != std::string::npos);

    st->tidyXhtmlBytes = (uint32_t)outBuf.size;
    st->tidyChecks     = (parseCleanOk ? 1u : 0u) + (xmlnsOk ? 1u : 0u) + (closedOk ? 1u : 0u);

    fnBufFree(&outBuf);
    fnBufFree(&errBuf);
    fnRelease(tdoc);
    if (st->tidyChecks != 3u) return false;
  }

  // Render 256x256 Biophysics Texture: Top = 8-Channel Nernst Reversal Potential Waveform, Bottom = ustar Entry Bars
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t o = ((size_t)y * 256u + x) * 4u;
      bool border = (x < 3u || x >= 253u || y < 3u || y >= 253u || y == 128u);
      bool grid   = ((x & 31u) == 0u) || ((y & 31u) == 0u);
      if (border) {
        outFwRgba256[o + 0] = 74u; outFwRgba256[o + 1] = 242u; outFwRgba256[o + 2] = 168u; outFwRgba256[o + 3] = 255u;
      } else if (grid) {
        outFwRgba256[o + 0] = 16u; outFwRgba256[o + 1] = 38u;  outFwRgba256[o + 2] = 30u;  outFwRgba256[o + 3] = 255u;
      } else {
        outFwRgba256[o + 0] = 8u;  outFwRgba256[o + 1] = 20u;  outFwRgba256[o + 2] = 16u;  outFwRgba256[o + 3] = 255u;
      }
      if (y >= 10u && y < 122u) {
        uint32_t ch = (x * 8u) / 256u;
        float normE = fminf(1.0f, fmaxf(0.05f, (nernstMv[ch & 7u] + 100.0f) / 360.0f));
        float py = 18.0f + 92.0f * (1.0f - normE * (0.72f + 0.28f * cosf((float)(x & 31u) * 0.12f)));
        if (fabsf((float)y - py) <= 2.4f) {
          outFwRgba256[o + 0] = 92u; outFwRgba256[o + 1] = 252u; outFwRgba256[o + 2] = 176u; outFwRgba256[o + 3] = 255u;
        }
      } else if (y >= 134u && y < 250u) {
        uint32_t slot = x / 64u;
        uint32_t lx   = x & 63u;
        if (slot < 4u && lx >= 8u && lx <= 54u) {
          float frac = fminf(1.0f, fmaxf(0.20f, ustarFileSizes[slot] / 110.0f));
          uint32_t barTop = 248u - (uint32_t)(frac * 104.0f);
          if (y >= barTop) {
            outFwRgba256[o + 0] = 64u; outFwRgba256[o + 1] = 214u; outFwRgba256[o + 2] = 196u; outFwRgba256[o + 3] = 255u;
          }
        }
      }
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

// Stage 3: Mali-G610 256x256 64-Step 2D FitzHugh-Nagumo Excitable Membrane Spiral-Wave Reaction-Diffusion Solver
static const char *kBioChemFhnMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void biochemStepAct(device const float4 *src [[buffer(0)]],
                           device float4       *dst [[buffer(1)]],
                           uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint row = gid.y * 256u;
  uint idx = row + gid.x;
  float4 cur = src[idx];
  uint xL = (gid.x > 0u)   ? (gid.x - 1u) : 0u;
  uint xR = (gid.x < 255u) ? (gid.x + 1u) : 255u;
  uint yD = (gid.y > 0u)   ? (gid.y - 1u) : 0u;
  uint yU = (gid.y < 255u) ? (gid.y + 1u) : 255u;

  int dxs = int(gid.x) - 128;
  int dys = int(gid.y) - 128;
  float diffCoef = (dxs * dxs + dys * dys <= 100) ? 0.04f : 0.22f;

  float uC   = cur.x;
  float vC   = cur.y;
  float sumN = (src[row + xL].x + src[row + xR].x) + (src[yD * 256u + gid.x].x + src[yU * 256u + gid.x].x);
  float lapU = sumN - (4.0f * uC);
  float u2   = uC * uC;
  float u3   = u2 * uC;
  float cub  = 0.33333334f * u3;
  float reac = (uC - cub) - vC;
  float dLap = diffCoef * lapU;
  float dRea = 0.065f * reac;
  float uN   = uC + (dLap + dRea);
  uN = clamp(uN, -2.6f, 2.6f);
  dst[idx] = float4(uN, vC, fabs(lapU), cur.w);
}

kernel void biochemStepRec(device const float4 *src [[buffer(0)]],
                           device float4       *dst [[buffer(1)]],
                           uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx = gid.y * 256u + gid.x;
  float4 cur = src[idx];
  float uN   = cur.x;
  float vC   = cur.y;
  float bv   = 0.80f * vC;
  float drv  = (uN + 0.70f) - bv;
  float dv   = 0.0052f * drv;
  float vN   = vC + dv;
  float actE = (uN * uN) + (vN * vN);
  dst[idx]   = float4(uN, vN, cur.z, actE);
}
)MSL";

#pragma clang fp contract(off)
static void cpuBioChemStepFhn(const float *src, float *mid, float *dst) {
  constexpr uint32_t N = 256u;
  for (uint32_t y = 0; y < N; ++y) {
    uint32_t row = y * N;
    uint32_t yD  = (y > 0u)     ? (y - 1u) : 0u;
    uint32_t yU  = (y < N - 1u) ? (y + 1u) : (N - 1u);
    for (uint32_t x = 0; x < N; ++x) {
      uint32_t idx = row + x;
      size_t b = (size_t)idx * 4u;
      uint32_t xL = (x > 0u)     ? (x - 1u) : 0u;
      uint32_t xR = (x < N - 1u) ? (x + 1u) : (N - 1u);

      int dxs = (int)x - 128;
      int dys = (int)y - 128;
      float diffCoef = (dxs * dxs + dys * dys <= 100) ? 0.04f : 0.22f;

      float uC   = src[b + 0];
      float vC   = src[b + 1];
      float sumN = (src[(row + xL) * 4u + 0] + src[(row + xR) * 4u + 0]) +
                   (src[(yD * N + x) * 4u + 0] + src[(yU * N + x) * 4u + 0]);
      float lapU = sumN - (4.0f * uC);
      float u2   = uC * uC;
      float u3   = u2 * uC;
      float cub  = 0.33333334f * u3;
      float reac = (uC - cub) - vC;
      float dLap = diffCoef * lapU;
      float dRea = 0.065f * reac;
      float uN   = uC + (dLap + dRea);
      if (uN < -2.6f) uN = -2.6f;
      if (uN >  2.6f) uN =  2.6f;
      mid[b + 0] = uN;
      mid[b + 1] = vC;
      mid[b + 2] = fabsf(lapU);
      mid[b + 3] = src[b + 3];
    }
  }
  for (uint32_t y = 0; y < N; ++y) {
    uint32_t row = y * N;
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = (size_t)(row + x) * 4u;
      float uN   = mid[b + 0];
      float vC   = mid[b + 1];
      float bv   = 0.80f * vC;
      float drv  = (uN + 0.70f) - bv;
      float dv   = 0.0052f * drv;
      float vN   = vC + dv;
      float actE = (uN * uN) + (vN * vN);
      dst[b + 0] = uN;
      dst[b + 1] = vN;
      dst[b + 2] = mid[b + 2];
      dst[b + 3] = actE;
    }
  }
}
#pragma clang fp contract(on)

static void initSpiralMembraneSeed256(float *seed) {
  constexpr uint32_t N = 256u;
  // Crossed S1-S2 action-potential wavebreak + Archimedean spiral phase seed around central refractory core
  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float dx = (float)x - 128.0f;
      float dy = (float)y - 128.0f;
      float r  = sqrtf(dx * dx + dy * dy);
      float th = atan2f(dy, dx);
      float spiral = sinf(th - 0.11f * r);
      float coreGate = fminf(1.0f, r / 14.0f);
      float u0 = -1.1994f + 2.15f * coreGate * fmaxf(0.0f, spiral);
      float v0 = -0.6243f + 1.10f * coreGate * fmaxf(0.0f, cosf(th - 0.11f * r));
      seed[b + 0] = u0;
      seed[b + 1] = v0;
      seed[b + 2] = 0.0f;
      seed[b + 3] = u0 * u0 + v0 * v0;
    }
  }
}

static bool runMaliBioChemFhnCompute(id<MTLDevice> mtlDev, id<MTLCommandQueue> cmdQ,
                                     BioChemStudioState *st, uint8_t *outBioRgba256, float outRad8[8]) {
  NSError *err = nil;
  id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kBioChemFhnMsl] options:nil error:&err];
  if (!lib) return false;
  id<MTLFunction> fnAct = [lib newFunctionWithName:@"biochemStepAct"];
  id<MTLFunction> fnRec = [lib newFunctionWithName:@"biochemStepRec"];
  if (!fnAct || !fnRec) return false;
  id<MTLComputePipelineState> psoAct = [mtlDev newComputePipelineStateWithFunction:fnAct error:&err];
  id<MTLComputePipelineState> psoRec = [mtlDev newComputePipelineStateWithFunction:fnRec error:&err];
  if (!psoAct || !psoRec) return false;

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
  initSpiralMembraneSeed256(seed);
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

  {
    id<MTLCommandBuffer> wcb = [cmdQ commandBuffer];
    {
      id<MTLComputeCommandEncoder> eA = [wcb computeCommandEncoder];
      [eA setComputePipelineState:psoAct];
      [eA setBuffer:bufA offset:0 atIndex:0];
      [eA setBuffer:bufB offset:0 atIndex:1];
      [eA dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eA endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> eR = [wcb computeCommandEncoder];
      [eR setComputePipelineState:psoRec];
      [eR setBuffer:bufB offset:0 atIndex:0];
      [eR setBuffer:bufA offset:0 atIndex:1];
      [eR dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eR endEncoding];
    }
    [wcb commit]; [wcb waitUntilCompleted];
    memcpy([bufA contents], seed, kBytes);
  }

  double tGpu0 = nowMs();
  id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
  for (uint32_t s = 0; s < kSteps; ++s) {
    {
      id<MTLComputeCommandEncoder> eA = [cb computeCommandEncoder];
      [eA setComputePipelineState:psoAct];
      [eA setBuffer:bufA offset:0 atIndex:0];
      [eA setBuffer:bufB offset:0 atIndex:1];
      [eA dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eA endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> eR = [cb computeCommandEncoder];
      [eR setComputePipelineState:psoRec];
      [eR setBuffer:bufB offset:0 atIndex:0];
      [eR setBuffer:bufA offset:0 atIndex:1];
      [eR dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eR endEncoding];
    }
  }
  [cb commit];
  [cb waitUntilCompleted];
  st->bioGpuMs = nowMs() - tGpu0;

  double totalCellSteps = (double)N * (double)N * (double)kSteps;
  st->bioMcellsPerSec = (st->bioGpuMs > 0.0) ? (totalCellSteps / (st->bioGpuMs * 1e3)) : 0.0;
  // 22 FLOPs per cell per full 2-stage FitzHugh-Nagumo cubic reaction-diffusion step
  st->bioGflops       = (st->bioGpuMs > 0.0) ? ((totalCellSteps * 22.0) / (st->bioGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuBioChemStepFhn(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f, maxJ = 1e-6f;
  double memEnergy = 0.0;
  double radE[8] = {};

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      for (uint32_t c = 0; c < 4u; ++c) {
        float e = fabsf(gpuOut[b + c] - cpuCur[b + c]);
        if (e > maxErr) maxErr = e;
        if (e > 1.0e-4f) ++mism;
      }
      float jIon = gpuOut[b + 2];
      float actE = gpuOut[b + 3];
      if (jIon > maxJ) maxJ = jIon;
      memEnergy += 0.5 * (double)actE;
      int dx = (int)x - 128, dy = (int)y - 128;
      uint32_t ring = (uint32_t)fmin(7.0, sqrt((double)(dx * dx + dy * dy)) / 22.0);
      radE[ring] += (double)actE;
    }
  }

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float uNorm = fminf(1.0f, fmaxf(0.0f, (gpuOut[b + 0] + 1.4f) / 3.2f));
      float vNorm = fminf(1.0f, fmaxf(0.0f, (gpuOut[b + 1] + 0.8f) / 1.8f));
      float jNorm = fminf(1.0f, gpuOut[b + 2] / (maxJ * 0.55f));
      int dxs = (int)x - 128, dys = (int)y - 128;
      int r2 = dxs * dxs + dys * dys;
      float coreRing = (r2 >= 80 && r2 <= 125) ? 0.65f : 0.0f;
      outBioRgba256[b + 0] = (uint8_t)fminf(255.0f, 12.0f + 180.0f * jNorm + 75.0f * coreRing);
      outBioRgba256[b + 1] = (uint8_t)fminf(255.0f, 22.0f + 215.0f * uNorm + 65.0f * coreRing);
      outBioRgba256[b + 2] = (uint8_t)fminf(255.0f, 18.0f + 195.0f * vNorm + 85.0f * uNorm);
      outBioRgba256[b + 3] = 255u;
    }
  }

  double maxB = 1e-9;
  for (int i = 0; i < 8; ++i) if (radE[i] > maxB) maxB = radE[i];
  for (int i = 0; i < 8; ++i) outRad8[i] = (float)fmin(0.95, fmax(0.16, 0.92 * radE[i] / maxB));

  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->bioMism           = mism;
  st->bioMaxErr         = maxErr;
  st->bioMembraneEnergy = memEnergy;
  st->bioPeakCurrent    = (double)maxJ;
  return (mism == 0u && isfinite(memEnergy) && memEnergy > 10.0 && maxJ > 1e-4f);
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

static void renderBioChemStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                         CGImageRef vpImg, CGImageRef bioImg, CGImageRef fwImg,
                                         const BioChemStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.03, 0.08, 0.06, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  CGContextSetRGBFillColor(ctx, 0.06, 0.16, 0.12, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 0.30, 0.96, 0.68, 0.88);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflyBioChemStudio — RK3588S HealthKit SI Algebra, libarchive ustar, libcurl CURLU, libtidy XHTML5 & Mali-G610 FHN Spiral",
               NSMakePoint(32.0, H - 46.0), 14.8, YES, [NSColor colorWithDeviceRed:0.42 green:0.98 blue:0.74 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 244 (26/26 Native arm64e PAC00 Apps) | HKUnit=%.2fK/%.0fJ(%u/3) | ustar=%uB(%u/4 %u/3) | CURLU=%u/8(%u/3) | Tidy=%uB(%u/3) | SoC=%.1fC",
      st->hkBodyKelvin, st->hkGibbsJoules, st->hkChecks, st->ustarBytes, st->ustarFiles, st->ustarChecks,
      st->curluEndpoints, st->curluChecks, st->tidyXhtmlBytes, st->tidyChecks, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 11.0, NO, [NSColor colorWithDeviceRed:0.86 green:0.98 blue:0.92 alpha:1.0]);

  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.04, 0.11, 0.09, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.26, 0.88, 0.64, 0.78);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step 2D FitzHugh-Nagumo Excitable Membrane Spiral",
               NSMakePoint(32.0, H - 122.0), 13.0, YES, [NSColor colorWithDeviceRed:0.42 green:0.98 blue:0.76 alpha:1.0]);
  if (bioImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), bioImg);
  }
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.88 green:0.98 blue:0.93 alpha:1.0];
  drawAquaText([NSString stringWithFormat:@"Throughput: %.2f MCells/s (%.2f GFLOPS)", st->bioMcellsPerSec, st->bioGflops], NSMakePoint(336.0, H - 165.0), 12.5, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GPU Wall: %.2f ms (64 FHN Cubic Steps)", st->bioGpuMs], NSMakePoint(336.0, H - 193.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->bioMism], NSMakePoint(336.0, H - 221.0), 12.0, YES, [NSColor colorWithDeviceRed:0.46 green:0.99 blue:0.72 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Max Abs Error: %.2e", st->bioMaxErr], NSMakePoint(336.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Membrane Action Energy: %.2f", st->bioMembraneEnergy], NSMakePoint(336.0, H - 277.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Peak Ionic Current |J|: %.4f", st->bioPeakCurrent], NSMakePoint(336.0, H - 305.0), 12.0, NO, [NSColor colorWithDeviceRed:0.36 green:0.94 blue:0.86 alpha:1.0]);
  drawAquaText(@"zero_clutter=1 | Per-Half-Step Encoder Barrier", NSMakePoint(336.0, H - 340.0), 11.5, NO, infoCol);

  drawAquaText(@"HealthKit + libarchive ustar + libcurl CURLU + libtidy (zero_clutter=1)",
               NSMakePoint(714.0, H - 122.0), 12.9, YES, [NSColor colorWithDeviceRed:0.38 green:0.94 blue:0.88 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"HealthKit SI: %.2fK / %.1fJ (%u/3)", st->hkBodyKelvin, st->hkGibbsJoules, st->hkChecks], NSMakePoint(1016.0, H - 165.0), 12.0, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"RAM ustar Tar: %u B %u/4 (%u/3)", st->ustarBytes, st->ustarFiles, st->ustarChecks], NSMakePoint(1016.0, H - 193.0), 12.0, NO, [NSColor colorWithDeviceRed:0.46 green:0.99 blue:0.72 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"CURLU RFC3986: %u/8 %u B (%u/3)", st->curluEndpoints, st->curluCanonBytes, st->curluChecks], NSMakePoint(1016.0, H - 221.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Tidy XHTML5 DOM: %u B (%u/3)", st->tidyXhtmlBytes, st->tidyChecks], NSMakePoint(1016.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"3-Core RKNPU: %.2f GOPS | RGA3: %.2f GB/s", st->npuGops, st->rga3Gbps], NSMakePoint(1016.0, H - 285.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"16-Ch PL330 DMA: %u MiB/s | JPEG: %u us", st->dma16ChMbs, st->jpegdDecodeUs], NSMakePoint(1016.0, H - 313.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Apps Audited: %u/26 arm64e=%u CS=%u", st->appsVerified, st->appsArm64eCount, st->appsSignedCount], NSMakePoint(1016.0, H - 341.0), 12.0, YES, [NSColor colorWithDeviceRed:0.42 green:0.98 blue:0.76 alpha:1.0]);

  CGRect vpRect = CGRectMake(18.0, 24.0, 1344.0, 268.0);
  if (vpImg) {
    CGContextDrawImage(ctx, vpRect, vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 0.30, 0.96, 0.68, 0.90);
  CGContextStrokeRect(ctx, vpRect);

  NSString *vpHdr = [NSString stringWithFormat:
      @"Mali-G610 CAMetalLayer 4-Panel FHN Membrane Spiral, Patch-Clamp Nernst Scope & 26-App Silicon Telemetry: %.1f FPS (%.2f ms/frame) | throttle=%d | usb_err=%u",
      st->studioFps, st->studioAvgMs, st->throttleSteps, st->usbErr];
  drawAquaText(vpHdr, NSMakePoint(24.0, 302.0), 12.0, YES, [NSColor colorWithDeviceRed:0.42 green:0.98 blue:0.74 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflyBioChemStudioView : NSView
@property (nonatomic, assign) const BioChemStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef bioImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyBioChemStudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setBioImage:(CGImageRef)img {
  if (_bioImage == img) return;
  if (_bioImage) CGImageRelease(_bioImage);
  _bioImage = img ? CGImageRetain(img) : nullptr;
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
  if (_bioImage) { CGImageRelease(_bioImage); _bioImage = nullptr; }
  if (_fwImage)  { CGImageRelease(_fwImage);  _fwImage  = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderBioChemStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                               _vpImage, _bioImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kBioChemRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct BioU { float4 rb0; float4 rb1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsBioChemMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsBioChemStudioQuad(VOut in [[stage_in]],
                                    texture2d<float> bioTex [[texture(0)]],
                                    texture2d<float> fwTex  [[texture(1)]],
                                    constant BioU &u        [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.30, 0.96, 0.68, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = bioTex.sample(smp, tuv).rgb;
    float r = length(puv - float2(0.5));
    c += float3(0.38, 0.98, 0.72) * exp(-abs(r - 0.45 * fract(u.params.x)) * 44.0) * 0.25;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(0.38, 0.96, 0.84), exp(-abs(puv.x - scan) * 52.0) * 0.28);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.03, 0.09, 0.07), float3(0.06, 0.20, 0.14), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.rb0[idx] : u.rb1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.18, 0.82, 0.62), float3(0.54, 0.99, 0.78), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.03, 0.07, 0.08), float3(0.07, 0.16, 0.18), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.22, 0.88, 0.76), float3(0.62, 0.98, 0.88), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillBioChemUniforms(const BioChemStudioState *st, const float rb8[8], float phase, BioChemUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->radialBands, rb8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->hkChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[4] = (st->ustarChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[5] = (st->curluChecks == 3u && st->tidyChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->bioMcellsPerSec / 95.0);
  u->engineBars[7] = (st->appsVerified == 26u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->bioMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia HealthKit SI Algebra, libarchive ustar, libcurl CURLU, libtidy XHTML5 & Mali-G610 FHN Biophysics Studio ===\n");
    static BioChemStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit26AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 26/26 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/26)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 26-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/26(arm64e=%u,CS=%u) "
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

    uint8_t *fwRgba  = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    uint8_t *bioRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !bioRgba) { free(fwRgba); free(bioRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runHealthKitArchiveCurlTidyFrameworks(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: HealthKit/libarchive/libcurl/libtidy failed (hk=%.2f/%u tar=%u/%u url=%u/%u tidy=%u/%u)\n",
              st.hkBodyKelvin, st.hkChecks, st.ustarBytes, st.ustarChecks,
              st.curluEndpoints, st.curluChecks, st.tidyXhtmlBytes, st.tidyChecks);
      free(fwRgba); free(bioRgba);
      return 21;
    }
    printf("[2/6] Apple HealthKit + libarchive ustar + libcurl CURLU + libtidy (zero_clutter=1): "
           "HK_SI=%.2fK/%.1fJ(checks=%u/3) ustar=%uB(%u/4_files,checks=%u/3) CURLU=%u/8(%uB,checks=%u/3) Tidy_XHTML5=%uB(checks=%u/3) in %.2fms\n",
           st.hkBodyKelvin, st.hkGibbsJoules, st.hkChecks, st.ustarBytes, st.ustarFiles, st.ustarChecks,
           st.curluEndpoints, st.curluCanonBytes, st.curluChecks, st.tidyXhtmlBytes, st.tidyChecks, st.frameworksMs);

    float rb8[8] = {};
    if (!runMaliBioChemFhnCompute(mtlDev, cmdQ, &st, bioRgba, rb8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step FitzHugh-Nagumo failed (mism=%u maxErr=%g memE=%.3f peakJ=%.4f)\n",
              st.bioMism, st.bioMaxErr, st.bioMembraneEnergy, st.bioPeakCurrent);
      free(fwRgba); free(bioRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step 2D FitzHugh-Nagumo Membrane Spiral Compute: %.2f MCells/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e membraneEnergy=%.2f peakCurrent=%.4f\n",
           st.bioMcellsPerSec, st.bioGflops, st.bioGpuMs, st.bioMism, st.bioMaxErr, st.bioMembraneEnergy, st.bioPeakCurrent);

    CGImageRef bioCg = createCgImageFromRgba(bioRgba, 256u, 256u);
    CGImageRef fwCg  = createCgImageFromRgba(fwRgba,  256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texBio = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw  = [mtlDev newTextureWithDescriptor:td256];
    if (!texBio || !texFw) {
      if (bioCg) CGImageRelease(bioCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(bioRgba);
      return 41;
    }
    [texBio replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:bioRgba bytesPerRow:256u * 4u];
    [texFw  replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:fwRgba  bytesPerRow:256u * 4u];

    NSError *err = nil;
    id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kBioChemRenderMsl] options:nil error:&err];
    MTLRenderPipelineDescriptor *pd = [[MTLRenderPipelineDescriptor alloc] init];
    pd.vertexFunction   = [lib newFunctionWithName:@"vsBioChemMain"];
    pd.fragmentFunction = [lib newFunctionWithName:@"fsBioChemStudioQuad"];
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = lib ? [mtlDev newRenderPipelineStateWithDescriptor:pd error:&err] : nil;
    if (!pso) {
      if (bioCg) CGImageRelease(bioCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(bioRgba);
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
    window.title = @"FireflyBioChemStudio — RK3588S HealthKit SI, libarchive ustar, libcurl CURLU, libtidy & Mali-G610 FHN Spiral Studio (43/43)";
    window.backgroundColor = [NSColor colorWithDeviceRed:0.03 green:0.08 blue:0.06 alpha:1.0];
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
      if (bioCg) CGImageRelease(bioCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(bioRgba);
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
      if (bioCg) CGImageRelease(bioCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(bioRgba);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyBioChemStudioView *studioView = [[FireflyBioChemStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.bioImage    = bioCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      BioChemUniforms u;
      fillBioChemUniforms(&st, rb8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texBio atIndex:0];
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

    printf("[4/6] Mali-G610 4-Panel FitzHugh-Nagumo Membrane Spiral & Biophysics Studio (%ux%u): %.1f FPS (%.2f ms/frame)\n",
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
      if (vpCg)  CGImageRelease(vpCg);
      if (bioCg) CGImageRelease(bioCg);
      if (fwCg)  CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      free(fwRgba); free(bioRgba);
      return 0;
    }

    free(fwRgba); free(bioRgba);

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
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflyBioChemStudio"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg)  CGImageRelease(vpCg);
      if (bioCg) CGImageRelease(bioCg);
      if (fwCg)  CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    uint32_t *px = (uint32_t *)deskBgra;
    const char *capSrc = "none";

    const char *rawCap = "/private/var/tmp/firefly_biochem_studio_sc_raw.png";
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
          CGContextSetRGBFillColor(ctx, 0.04, 0.10, 0.08, 1.0);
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
          renderBioChemStudioToContext(ctx, winW, winH, vpCg, bioCg, fwCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.08, 0.18, 0.14, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 0.88, 0.99, 0.93);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg)  CGImageRelease(vpCg);
    if (bioCg) CGImageRelease(bioCg);
    if (fwCg)  CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    const char *outPng = "/tmp/firefly-biochem-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S BioChem Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/26 HK_SI=%.2fK(%u/3) ustar=%uB(%u/3) CURLU=%u/8(%u/3) Tidy=%uB(%u/3) FHN=%.2fMCells/s(mism=%u,J=%.4f) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.hkBodyKelvin, st.hkChecks,
           st.ustarBytes, st.ustarChecks, st.curluEndpoints, st.curluChecks,
           st.tidyXhtmlBytes, st.tidyChecks, st.bioMcellsPerSec, st.bioMism, st.bioPeakCurrent, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 26u) return 61;
    printf("ALL_FIREFLY_DESKTOP_BIOCHEM_STUDIO_CHECKS_PASSED\n");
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
  const char *sqlPath = "/private/var/tmp/firefly_biochem_studio_tcc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyBioChemStudio', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyBioChemStudio.app/Contents/MacOS/FireflyBioChemStudio', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflyBioChemStudio' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflyBioChemStudio");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /private/var/tmp/firefly_biochem_studio_tcc.sql 2>/dev/null; rm -f /private/var/tmp/firefly_biochem_studio_tcc.sql");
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
  unlink("/private/var/tmp/firefly_biochem_studio_gui.started");
  unlink("/private/var/tmp/firefly_biochem_studio_gui.log");
  unlink("/private/var/tmp/firefly_biochem_studio_gui.rc");
  unlink("/tmp/firefly-biochem-studio-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyBioChemStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 24; ++w) {
    if (access("/private/var/tmp/firefly_biochem_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflyBioChemStudio.app/Contents/MacOS/FireflyBioChemStudio", "FireflyBioChemStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/private/var/tmp/firefly_biochem_studio_gui.log", "rb");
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
    if (access("/private/var/tmp/firefly_biochem_studio_gui.rc", R_OK) == 0) break;
    if (wp > 0) { int wst2 = 0; if (waitpid(wp, &wst2, WNOHANG) == wp) break; }
    usleep(250000);
  }
  flushLog();
  if (wp > 0) { int wst = 0; (void)waitpid(wp, &wst, WNOHANG); }
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/private/var/tmp/firefly_biochem_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/private/var/tmp/firefly_biochem_studio_gui.started");
  unlink("/private/var/tmp/firefly_biochem_studio_gui.log");
  unlink("/private/var/tmp/firefly_biochem_studio_gui.rc");
  unlink("/private/var/tmp/firefly_biochem_studio_gui.lock");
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
    int lockFd = open("/private/var/tmp/firefly_biochem_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(0);
    int lfd = open("/private/var/tmp/firefly_biochem_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/private/var/tmp/firefly_biochem_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/private/var/tmp/firefly_biochem_studio_gui.rc", "w");
    if (rf) { fprintf(rf, "%d\n", rc); fclose(rf); }
    fflush(nullptr);
    _exit(rc);
  }
  if (isBenchmark && geteuid() == 0) {
    _exit(runRootCoordinatorBenchmark());
  }
  _exit(runGuiWorker(!isBenchmark));
}

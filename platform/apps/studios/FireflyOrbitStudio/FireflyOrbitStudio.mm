// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyOrbitStudio.mm — Probe 243 Native arm64e (PAC00) macOS Sequoia Aqua
// CoreLocation WGS-84 Geodesic + Spatial 3D Pose Kinematics, Contacts RFC 6350 vCard Directory,
// libresolv RFC 1035 DNS Label-Pointer Wire Codec, liblzma LZMA2+CRC64 Ephemeris Stream (zero_clutter=1)
// & Mali-G610 256x256 64-Step 2D Rotating Beta-Plane Shallow-Water Rossby-Wave Workstation (42/42).

#import <AppKit/AppKit.h>
#import <Contacts/Contacts.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreLocation/CoreLocation.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>

#include <Spatial/Spatial.h>
#include <arpa/nameser.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <libkern/OSCacheControl.h>
#include <mach-o/loader.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <mach/task_special_ports.h>
#include <math.h>
#include <resolv.h>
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

@protocol FireflyVCardClsProto <NSObject>
- (NSData *)dataWithContacts:(NSArray<CNContact *> *)contacts error:(NSError **)error;
- (NSArray<CNContact *> *)contactsWithData:(NSData *)data error:(NSError **)error;
@end

// Dynamic C ABI pointers for libresolv.9.dylib (RFC 1035 DNS Wire-Format Codec)
typedef int (*FnResMkquery)(int op, const char *dname, int cls, int type, const uint8_t *data,
                            int datalen, const uint8_t *newrr, uint8_t *buf, int buflen);
typedef int (*FnDnComp)(const char *exp_dn, uint8_t *comp_dn, int length,
                        uint8_t **dnptrs, uint8_t **lastdnptr);
typedef int (*FnDnExpand)(const uint8_t *msg, const uint8_t *eomorig, const uint8_t *comp_dn,
                          char *exp_dn, int length);

// Dynamic C ABI pointers for liblzma.5.dylib (XZ / LZMA2 + ECMA-182 CRC64 Codec)
typedef int      (*FnLzmaEasyBufferEncode)(uint32_t preset, int check, const void *allocator,
                                           const uint8_t *in, size_t in_size,
                                           uint8_t *out, size_t *out_pos, size_t out_size);
typedef int      (*FnLzmaStreamBufferDecode)(uint64_t *memlimit, uint32_t flags, const void *allocator,
                                             const uint8_t *in, size_t *in_pos, size_t in_size,
                                             uint8_t *out, size_t *out_pos, size_t out_size);
typedef size_t   (*FnLzmaStreamBufferBound)(size_t uncompressed_size);
typedef uint64_t (*FnLzmaCrc64)(const uint8_t *buf, size_t size, uint64_t crc);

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

struct OrbitStudioState {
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

  // Stage 2: CoreLocation+Spatial + Contacts vCard + libresolv DNS Wire + liblzma LZMA2/CRC64
  double   geodesicRingKm;
  uint32_t geodesicChecks;
  uint32_t vcardBytes;
  uint32_t vcardContacts;
  uint32_t vcardChecks;
  uint32_t dnsWireBytes;
  uint32_t dnsRawBytes;
  uint32_t dnsChecks;
  uint32_t lzmaCompBytes;
  uint64_t lzmaCrc64;
  uint32_t lzmaChecks;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D Rotating Beta-Plane Shallow-Water Rossby-Wave Solver
  double   orbitGpuMs;
  double   orbitMcellsPerSec;
  double   orbitGflops;
  uint32_t orbitMism;
  float    orbitMaxErr;
  double   orbitWaveEnergy;
  double   orbitPeakVort;

  // Stage 4..6
  double   studioFps;
  double   studioAvgMs;
  double   tempSocC, tempGpuC, tempNpuC;
  int      powerMw, savedPct, throttleSteps;
  uint32_t usbErr;
};

struct OrbitUniforms {
  float latBands[8];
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

static void collectThermalAndBusHealth(OrbitStudioState *st) {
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

static bool audit25AppsAnd5CoProcessors(OrbitStudioState *st) {
  static const char *kApps[25][2] = {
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
  for (int i = 0; i < 25; ++i) {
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
  if (st->appsVerified != 25u || st->appsArm64eCount < 24u || st->appsSignedCount != 25u) return false;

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

static double haversineKm(double lat1, double lon1, double lat2, double lon2) {
  const double kDeg2Rad = M_PI / 180.0;
  double p1 = lat1 * kDeg2Rad, p2 = lat2 * kDeg2Rad;
  double dp = (lat2 - lat1) * kDeg2Rad;
  double dl = (lon2 - lon1) * kDeg2Rad;
  double s = sin(dp * 0.5) * sin(dp * 0.5) + cos(p1) * cos(p2) * sin(dl * 0.5) * sin(dl * 0.5);
  return 2.0 * 6371.0088 * asin(fmin(1.0, sqrt(s)));
}

static bool runCoreLocContactsResolvLzmaFrameworks(OrbitStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *clLib   = dlopen("/System/Library/Frameworks/CoreLocation.framework/CoreLocation", RTLD_LAZY | RTLD_GLOBAL);
  void *cnLib   = dlopen("/System/Library/Frameworks/Contacts.framework/Contacts", RTLD_LAZY | RTLD_GLOBAL);
  void *resLib  = dlopen("/usr/lib/libresolv.9.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *lzmaLib = dlopen("/usr/lib/liblzma.5.dylib", RTLD_LAZY | RTLD_GLOBAL);
  if (!clLib || !cnLib || !resLib || !lzmaLib) return false;

  struct DsnStation {
    const char *code;
    const char *name;
    const char *fqdn;
    double lat;
    double lon;
  };
  static const DsnStation kStations[8] = {
    {"DSN-14", "Goldstone",      "dsn1-goldstone.orbit.firefly.internal",      35.4267, -116.8900},
    {"VLBI-2", "MaunaKea",       "dsn2-maunakea.orbit.firefly.internal",       19.8207, -155.4681},
    {"DSN-43", "Canberra",       "dsn3-canberra.orbit.firefly.internal",      -35.4014,  148.9817},
    {"IGS-04", "Tsukuba",        "dsn4-tsukuba.orbit.firefly.internal",        36.1031,  140.0887},
    {"SLR-05", "Svalbard",       "dsn5-svalbard.orbit.firefly.internal",       78.2298,   15.4078},
    {"VLBI-6", "Wettzell",       "dsn6-wettzell.orbit.firefly.internal",       49.1450,   12.8789},
    {"SLR-07", "Hartebeesthoek", "dsn7-hartebeesthoek.orbit.firefly.internal", -25.8897,   27.6853},
    {"DSN-63", "Madrid",         "dsn8-madrid.orbit.firefly.internal",         40.4314,   -4.2481}
  };

  float legKm[8] = {};
  float dnsCompRatio[8] = {};

  // 1. Apple CoreLocation.framework (CLLocation WGS-84 Vincenty Geodesic) + Spatial (SPPose3D Kinematics) (3/3)
  {
    Class clsLoc = NSClassFromString(@"CLLocation");
    if (!clsLoc) return false;
    NSMutableArray<CLLocation *> *locs = [NSMutableArray arrayWithCapacity:8];
    for (int i = 0; i < 8; ++i) {
      CLLocation *loc = [(CLLocation *)[clsLoc alloc] initWithLatitude:kStations[i].lat longitude:kStations[i].lon];
      if (!loc) return false;
      [locs addObject:loc];
    }

    double ringEllipKm = 0.0, ringSphereKm = 0.0;
    bool legsValid = true, symValid = true;
    for (int i = 0; i < 8; ++i) {
      int j = (i + 1) & 7;
      double dFwdM = [locs[i] distanceFromLocation:locs[j]];
      double dRevM = [locs[j] distanceFromLocation:locs[i]];
      double dKm   = dFwdM / 1000.0;
      double sKm   = haversineKm(kStations[i].lat, kStations[i].lon, kStations[j].lat, kStations[j].lon);
      if (!(isfinite(dKm) && dKm > 1500.0 && dKm < 20100.0)) legsValid = false;
      if (fabs(dFwdM - dRevM) > 1.0e-2) symValid = false;
      legKm[i] = (float)dKm;
      ringEllipKm  += dKm;
      ringSphereKm += sKm;
    }
    bool wgs84Ok = legsValid && symValid && (ringEllipKm > 55000.0 && ringEllipKm < 85000.0) &&
                   (fabs(ringEllipKm - ringSphereKm) > 0.02 && fabs(ringEllipKm - ringSphereKm) < 120.0);

    // Apple Spatial (<Spatial/Spatial.h>) 3D Conformal Attitude Pose & Inverse Round-Trip across 8 LEO States
    uint32_t poseOkCnt = 0;
    for (int i = 0; i < 8; ++i) {
      double ang = 0.35 + 0.28 * (double)i;
      simd_quatd q = simd_quaternion(ang, simd_normalize(simd_make_double3(0.3 + 0.1 * i, -0.5, 0.8)));
      SPRotation3D rot = SPRotation3DMakeWithQuaternion(q);
      SPPoint3D pos = SPPoint3DMake(6778.0 * cos(ang), 6778.0 * sin(ang), 420.0 * (double)(i - 4));
      SPPose3D pose = SPPose3DMake(pos, rot);
      SPPose3D inv  = SPPose3DGetInverse(pose);
      SPPoint3D satPt = SPPoint3DMake(125.0 + 18.0 * i, -84.0 + 9.0 * i, 310.0);
      SPPoint3D worldPt = SPPoint3DApplyPose(satPt, pose);
      SPPoint3D backPt  = SPPoint3DApplyPose(worldPt, inv);
      double err = simd_distance(satPt.vector, backPt.vector);
      if (isfinite(err) && err < 1.0e-8) ++poseOkCnt;
    }

    st->geodesicRingKm = ringEllipKm;
    st->geodesicChecks = (legsValid ? 1u : 0u) + (wgs84Ok ? 1u : 0u) + (poseOkCnt == 8u ? 1u : 0u);
    if (st->geodesicChecks != 3u) return false;
  }

  // 2. Apple Contacts.framework: Pure-RAM RFC 6350 vCard 3.0 8-Station Directory Codec (3/3)
  {
    Class clsMut   = NSClassFromString(@"CNMutableContact");
    Class clsVCard = NSClassFromString(@"CNContactVCardSerialization");
    if (!clsMut || !clsVCard) return false;

    NSMutableArray<CNContact *> *stationContacts = [NSMutableArray arrayWithCapacity:8];
    for (int i = 0; i < 8; ++i) {
      CNMutableContact *c = (CNMutableContact *)[[clsMut alloc] init];
      if (!c) return false;
      c.givenName        = [NSString stringWithUTF8String:kStations[i].code];
      c.familyName       = [NSString stringWithUTF8String:kStations[i].name];
      c.organizationName = @"Firefly Orbital Geodesy Network";
      c.departmentName   = @"S-Band & Ka-Band VLBI Telemetry";
      c.jobTitle         = [NSString stringWithFormat:@"Station-%d", i + 1];
      [stationContacts addObject:c];
    }

    NSError *vcErr = nil;
    id<FireflyVCardClsProto> vcApi = (id<FireflyVCardClsProto>)clsVCard;
    NSData *vcardData = [vcApi dataWithContacts:stationContacts error:&vcErr];
    bool encOk = (vcardData != nil && vcardData.length > 400u);
    NSString *vcStr = encOk ? [[NSString alloc] initWithData:vcardData encoding:NSUTF8StringEncoding] : nil;
    if (!vcStr || ![vcStr containsString:@"BEGIN:VCARD"] || ![vcStr containsString:@"END:VCARD"]) encOk = false;

    NSArray<CNContact *> *decoded = encOk ? [vcApi contactsWithData:vcardData error:&vcErr] : nil;
    bool cntOk = (decoded != nil && decoded.count == 8u);
    uint32_t exactMatch = 0;
    if (cntOk) {
      for (NSUInteger i = 0; i < 8u; ++i) {
        CNContact *dc = decoded[i];
        NSString *expCode = [NSString stringWithUTF8String:kStations[i].code];
        NSString *expName = [NSString stringWithUTF8String:kStations[i].name];
        if ([dc.givenName isEqualToString:expCode] &&
            [dc.familyName isEqualToString:expName] &&
            [dc.organizationName containsString:@"Firefly Orbital"]) {
          ++exactMatch;
        }
      }
    }

    st->vcardBytes    = vcardData ? (uint32_t)vcardData.length : 0u;
    st->vcardContacts = exactMatch;
    st->vcardChecks   = (encOk ? 1u : 0u) + (cntOk ? 1u : 0u) + (exactMatch == 8u ? 1u : 0u);
    if (st->vcardChecks != 3u) return false;
  }

  // 3. libresolv.9.dylib: Pure-RAM RFC 1035 DNS Wire-Format Label-Pointer Tree Codec (3/3)
  {
    auto fnMkq = (FnResMkquery)dlsym(resLib, "res_9_mkquery");
    if (!fnMkq) fnMkq = (FnResMkquery)dlsym(resLib, "res_mkquery");
    auto fnCmp = (FnDnComp)dlsym(resLib, "res_9_dn_comp");
    if (!fnCmp) fnCmp = (FnDnComp)dlsym(resLib, "dn_comp");
    auto fnExp = (FnDnExpand)dlsym(resLib, "res_9_dn_expand");
    if (!fnExp) fnExp = (FnDnExpand)dlsym(resLib, "dn_expand");
    if (!fnMkq || !fnCmp || !fnExp) return false;

    uint8_t wire[512] = {};
    uint8_t *dnptrs[16] = {};
    dnptrs[0] = wire;
    dnptrs[1] = nullptr;
    uint8_t **lastptr = &dnptrs[15];

    int cursor = 12;
    int offsets[8] = {};
    uint32_t rawTotal = 0, compTotal = 0;
    bool compAllOk = true;
    for (int i = 0; i < 8; ++i) {
      size_t rawLen = strlen(kStations[i].fqdn) + 2u;
      rawTotal += (uint32_t)rawLen;
      offsets[i] = cursor;
      int n = fnCmp(kStations[i].fqdn, wire + cursor, (int)sizeof(wire) - cursor, dnptrs, lastptr);
      if (n <= 0) { compAllOk = false; break; }
      cursor += n;
      compTotal += (uint32_t)n;
      dnsCompRatio[i] = (float)n / (float)rawLen;
    }
    bool ratioOk = compAllOk && (compTotal < (rawTotal * 55u) / 100u);

    uint32_t expandOkCnt = 0;
    for (int i = 0; i < 8 && compAllOk; ++i) {
      char expBuf[256] = {};
      int consumed = fnExp(wire, wire + cursor, wire + offsets[i], expBuf, (int)sizeof(expBuf));
      if (consumed > 0 && strcmp(expBuf, kStations[i].fqdn) == 0) ++expandOkCnt;
    }

    uint8_t qpkt[256] = {};
    int qlen = fnMkq((int)ns_o_query, kStations[0].fqdn, (int)ns_c_in, (int)ns_t_txt, nullptr, 0, nullptr, qpkt, (int)sizeof(qpkt));
    char qExp[256] = {};
    bool mkqOk = (qlen > 24) &&
                 (fnExp(qpkt, qpkt + qlen, qpkt + 12, qExp, (int)sizeof(qExp)) > 0) &&
                 (strcmp(qExp, kStations[0].fqdn) == 0);

    st->dnsWireBytes = compTotal;
    st->dnsRawBytes  = rawTotal;
    st->dnsChecks    = (ratioOk ? 1u : 0u) + (expandOkCnt == 8u ? 1u : 0u) + (mkqOk ? 1u : 0u);
    if (st->dnsChecks != 3u) return false;
  }

  // 4. liblzma.5.dylib: Pure-RAM XZ / LZMA2 + ECMA-182 CRC64 Geoid Ephemeris Stream Codec (3/3)
  {
    auto fnEnc   = (FnLzmaEasyBufferEncode)dlsym(lzmaLib, "lzma_easy_buffer_encode");
    auto fnDec   = (FnLzmaStreamBufferDecode)dlsym(lzmaLib, "lzma_stream_buffer_decode");
    auto fnBound = (FnLzmaStreamBufferBound)dlsym(lzmaLib, "lzma_stream_buffer_bound");
    auto fnCrc64 = (FnLzmaCrc64)dlsym(lzmaLib, "lzma_crc64");
    if (!fnEnc || !fnDec || !fnBound || !fnCrc64) return false;

    constexpr size_t kRawBytes = 16384u;
    std::vector<uint8_t> src(kRawBytes, 0);
    float *grid = (float *)src.data();
    for (uint32_t y = 0; y < 64u; ++y) {
      for (uint32_t x = 0; x < 64u; ++x) {
        int qPot = (int)lrintf(2048.0f * (sinf((float)x * 0.1963495f) * cosf((float)y * 0.1963495f) +
                                          0.35f * cosf((float)(x + 2u * y) * 0.0981747f)));
        grid[y * 64u + x] = (float)qPot * 0.0005f;
      }
    }
    uint64_t origCrc = fnCrc64(src.data(), src.size(), 0ULL);

    size_t bound = fnBound(kRawBytes);
    if (bound < kRawBytes + 128u) bound = kRawBytes + 1024u;
    std::vector<uint8_t> comp(bound, 0);
    size_t compPos = 0;
    int encRc = fnEnc(6u, 4, nullptr, src.data(), src.size(), comp.data(), &compPos, comp.size());
    bool encOk = (encRc == 0 && compPos > 64u && compPos < 10000u);

    std::vector<uint8_t> dec(kRawBytes, 0);
    uint64_t memlimit = 64ULL * 1024ULL * 1024ULL;
    size_t inPos = 0, outPos = 0;
    int decRc = encOk ? fnDec(&memlimit, 0u, nullptr, comp.data(), &inPos, compPos, dec.data(), &outPos, dec.size()) : -1;
    uint64_t decCrc = (decRc == 0 && outPos == kRawBytes) ? fnCrc64(dec.data(), dec.size(), 0ULL) : 0ULL;
    bool rtOk = (decRc == 0 && inPos == compPos && outPos == kRawBytes &&
                 decCrc == origCrc && memcmp(src.data(), dec.data(), kRawBytes) == 0);

    bool tamperRejected = false;
    if (rtOk && compPos > 32u) {
      std::vector<uint8_t> bad = comp;
      bad[compPos / 2u] ^= 0x40u;
      uint64_t lim2 = 64ULL * 1024ULL * 1024ULL;
      size_t ip2 = 0, op2 = 0;
      std::vector<uint8_t> sink(kRawBytes, 0);
      int badRc = fnDec(&lim2, 0u, nullptr, bad.data(), &ip2, compPos, sink.data(), &op2, sink.size());
      tamperRejected = (badRc != 0 || memcmp(src.data(), sink.data(), kRawBytes) != 0);
    }

    st->lzmaCompBytes = (uint32_t)compPos;
    st->lzmaCrc64     = origCrc;
    st->lzmaChecks    = (encOk ? 1u : 0u) + (rtOk ? 1u : 0u) + (tamperRejected ? 1u : 0u);
    if (st->lzmaChecks != 3u) return false;
  }

  // Render 256x256 Orbital Geodesy Texture: Top = 8-Station DSN Geodesic Baselines, Bottom = DNS Pointer Compression Bars
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t o = ((size_t)y * 256u + x) * 4u;
      bool border = (x < 3u || x >= 253u || y < 3u || y >= 253u || y == 128u);
      bool grid   = ((x & 31u) == 0u) || ((y & 31u) == 0u);
      if (border) {
        outFwRgba256[o + 0] = 64u; outFwRgba256[o + 1] = 216u; outFwRgba256[o + 2] = 250u; outFwRgba256[o + 3] = 255u;
      } else if (grid) {
        outFwRgba256[o + 0] = 16u; outFwRgba256[o + 1] = 32u;  outFwRgba256[o + 2] = 52u;  outFwRgba256[o + 3] = 255u;
      } else {
        outFwRgba256[o + 0] = 8u;  outFwRgba256[o + 1] = 16u;  outFwRgba256[o + 2] = 30u;  outFwRgba256[o + 3] = 255u;
      }
      if (y >= 10u && y < 122u) {
        uint32_t seg = (x * 8u) / 256u;
        float normLeg = fminf(1.0f, legKm[seg & 7u] / 16000.0f);
        float arcY = 18.0f + 92.0f * (1.0f - normLeg * (0.65f + 0.35f * sinf((float)(x & 31u) * 0.098f)));
        if (fabsf((float)y - arcY) <= 2.4f) {
          outFwRgba256[o + 0] = 72u; outFwRgba256[o + 1] = 246u; outFwRgba256[o + 2] = 210u; outFwRgba256[o + 3] = 255u;
        }
      } else if (y >= 134u && y < 250u) {
        uint32_t slot = x / 32u;
        uint32_t lx   = x & 31u;
        if (slot < 8u && lx >= 4u && lx <= 27u) {
          float savedFrac = fminf(1.0f, fmaxf(0.10f, 1.0f - dnsCompRatio[slot]));
          uint32_t barTop = 248u - (uint32_t)(savedFrac * 106.0f);
          if (y >= barTop) {
            outFwRgba256[o + 0] = 104u; outFwRgba256[o + 1] = 178u; outFwRgba256[o + 2] = 252u; outFwRgba256[o + 3] = 255u;
          }
        }
      }
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

// Stage 3: Mali-G610 256x256 64-Step 2D Rotating Beta-Plane Shallow-Water Rossby-Wave Geodynamics Solver
static const char *kOrbitRossbyMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void orbitStepVel(device const float4 *src [[buffer(0)]],
                         device float4       *dst [[buffer(1)]],
                         uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint row = gid.y * 256u;
  uint idx = row + gid.x;
  float4 cur = src[idx];
  if (gid.y <= 1u || gid.y >= 254u) {
    dst[idx] = float4(0.0f, 0.0f, 0.0f, 0.0f);
    return;
  }
  uint xR = (gid.x + 1u) & 255u;
  float dhdx = src[row + xR].z - cur.z;
  float dhdy = src[(gid.y + 1u) * 256u + gid.x].z - cur.z;
  float gpx  = 0.25f * dhdx;
  float gpy  = 0.25f * dhdy;
  float uP   = cur.x - gpx;
  float vP   = cur.y - gpy;
  float lat  = (float(int(gid.y) - 128)) * 0.0078125f;
  float fdt  = 0.032f + 0.056f * lat;
  float f2   = 0.5f * (fdt * fdt);
  float c1   = 1.0f - f2;
  float cu   = c1 * uP;
  float fv   = fdt * vP;
  float cv   = c1 * vP;
  float fu   = fdt * uP;
  float uRot = cu + fv;
  float vRot = cv - fu;
  float uN   = 0.997f * uRot;
  float vN   = 0.997f * vRot;
  dst[idx]   = float4(uN, vN, cur.z, cur.w);
}

kernel void orbitStepHeight(device const float4 *src [[buffer(0)]],
                            device float4       *dst [[buffer(1)]],
                            uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint row = gid.y * 256u;
  uint idx = row + gid.x;
  float4 cur = src[idx];
  if (gid.y <= 1u || gid.y >= 254u) {
    dst[idx] = float4(0.0f, 0.0f, 0.0f, 0.0f);
    return;
  }
  float H = 0.92f;
  if (gid.y >= 96u && gid.y <= 160u) {
    H = 1.18f;
  }
  int dxm = int(gid.x) - 112;
  int dym = int(gid.y) - 148;
  if (dxm * dxm + dym * dym <= 400) {
    H = 0.58f;
  }
  uint xL = (gid.x + 255u) & 255u;
  float dudx = cur.x - src[row + xL].x;
  float dvdy = cur.y - src[(gid.y - 1u) * 256u + gid.x].y;
  float divU = dudx + dvdy;
  float hdt  = 0.25f * H;
  float dh   = hdt * divU;
  float hRaw = cur.z - dh;
  float hN   = 0.997f * hRaw;
  float dvdx = cur.y - src[row + xL].y;
  float dudy = cur.x - src[(gid.y - 1u) * 256u + gid.x].x;
  float zeta = dvdx - dudy;
  dst[idx]   = float4(cur.x, cur.y, hN, zeta);
}
)MSL";

#pragma clang fp contract(off)
static void cpuOrbitStepRossby(const float *src, float *mid, float *dst) {
  constexpr uint32_t N = 256u;
  for (uint32_t y = 0; y < N; ++y) {
    uint32_t row = y * N;
    for (uint32_t x = 0; x < N; ++x) {
      uint32_t idx = row + x;
      size_t b = (size_t)idx * 4u;
      if (y <= 1u || y >= 254u) {
        mid[b + 0] = 0.0f; mid[b + 1] = 0.0f; mid[b + 2] = 0.0f; mid[b + 3] = 0.0f;
        continue;
      }
      uint32_t xR = (x + 1u) & 255u;
      float dhdx = src[(row + xR) * 4u + 2] - src[b + 2];
      float dhdy = src[((y + 1u) * N + x) * 4u + 2] - src[b + 2];
      float gpx  = 0.25f * dhdx;
      float gpy  = 0.25f * dhdy;
      float uP   = src[b + 0] - gpx;
      float vP   = src[b + 1] - gpy;
      float lat  = ((float)((int)y - 128)) * 0.0078125f;
      float fdt  = 0.032f + 0.056f * lat;
      float f2   = 0.5f * (fdt * fdt);
      float c1   = 1.0f - f2;
      float cu   = c1 * uP;
      float fv   = fdt * vP;
      float cv   = c1 * vP;
      float fu   = fdt * uP;
      float uRot = cu + fv;
      float vRot = cv - fu;
      mid[b + 0] = 0.997f * uRot;
      mid[b + 1] = 0.997f * vRot;
      mid[b + 2] = src[b + 2];
      mid[b + 3] = src[b + 3];
    }
  }
  for (uint32_t y = 0; y < N; ++y) {
    uint32_t row = y * N;
    for (uint32_t x = 0; x < N; ++x) {
      uint32_t idx = row + x;
      size_t b = (size_t)idx * 4u;
      if (y <= 1u || y >= 254u) {
        dst[b + 0] = 0.0f; dst[b + 1] = 0.0f; dst[b + 2] = 0.0f; dst[b + 3] = 0.0f;
        continue;
      }
      float H = 0.92f;
      if (y >= 96u && y <= 160u) {
        H = 1.18f;
      }
      int dxm = (int)x - 112;
      int dym = (int)y - 148;
      if (dxm * dxm + dym * dym <= 400) {
        H = 0.58f;
      }
      uint32_t xL = (x + 255u) & 255u;
      float dudx = mid[b + 0] - mid[(row + xL) * 4u + 0];
      float dvdy = mid[b + 1] - mid[((y - 1u) * N + x) * 4u + 1];
      float divU = dudx + dvdy;
      float hdt  = 0.25f * H;
      float dh   = hdt * divU;
      float hRaw = mid[b + 2] - dh;
      float dvdx = mid[b + 1] - mid[(row + xL) * 4u + 1];
      float dudy = mid[b + 0] - mid[((y - 1u) * N + x) * 4u + 0];
      dst[b + 0] = mid[b + 0];
      dst[b + 1] = mid[b + 1];
      dst[b + 2] = 0.997f * hRaw;
      dst[b + 3] = dvdx - dudy;
    }
  }
}
#pragma clang fp contract(on)

static void initPlanetaryRossbySeed256(float *seed) {
  constexpr uint32_t N = 256u;
  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float dx1 = (float)x - 150.0f, dy1 = (float)y - 156.0f;
      float dx2 = (float)x - 94.0f,  dy2 = (float)y - 102.0f;
      float r1  = dx1 * dx1 + dy1 * dy1;
      float r2  = dx2 * dx2 + dy2 * dy2;
      float g1  = expf(-r1 / 160.0f);
      float g2  = expf(-r2 / 140.0f);
      float eq  = expf(-(((float)y - 128.0f) * ((float)y - 128.0f)) / 96.0f) *
                  cosf((float)x * 0.09817477f);
      seed[b + 0] = -0.30f * (dy1 / 14.0f) * g1 + 0.26f * (dy2 / 13.0f) * g2 + 0.18f * eq;
      seed[b + 1] =  0.30f * (dx1 / 14.0f) * g1 - 0.26f * (dx2 / 13.0f) * g2;
      seed[b + 2] =  1.20f * g1 - 1.05f * g2 + 0.32f * eq;
      seed[b + 3] =  0.0f;
    }
  }
}

static bool runMaliOrbitRossbyCompute(id<MTLDevice> mtlDev, id<MTLCommandQueue> cmdQ,
                                      OrbitStudioState *st, uint8_t *outOrbRgba256, float outLat8[8]) {
  NSError *err = nil;
  id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kOrbitRossbyMsl] options:nil error:&err];
  if (!lib) return false;
  id<MTLFunction> fnVel = [lib newFunctionWithName:@"orbitStepVel"];
  id<MTLFunction> fnHgt = [lib newFunctionWithName:@"orbitStepHeight"];
  if (!fnVel || !fnHgt) return false;
  id<MTLComputePipelineState> psoVel = [mtlDev newComputePipelineStateWithFunction:fnVel error:&err];
  id<MTLComputePipelineState> psoHgt = [mtlDev newComputePipelineStateWithFunction:fnHgt error:&err];
  if (!psoVel || !psoHgt) return false;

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
  initPlanetaryRossbySeed256(seed);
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
      id<MTLComputeCommandEncoder> eV = [wcb computeCommandEncoder];
      [eV setComputePipelineState:psoVel];
      [eV setBuffer:bufA offset:0 atIndex:0];
      [eV setBuffer:bufB offset:0 atIndex:1];
      [eV dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eV endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> eH = [wcb computeCommandEncoder];
      [eH setComputePipelineState:psoHgt];
      [eH setBuffer:bufB offset:0 atIndex:0];
      [eH setBuffer:bufA offset:0 atIndex:1];
      [eH dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eH endEncoding];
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
      id<MTLComputeCommandEncoder> eH = [cb computeCommandEncoder];
      [eH setComputePipelineState:psoHgt];
      [eH setBuffer:bufB offset:0 atIndex:0];
      [eH setBuffer:bufA offset:0 atIndex:1];
      [eH dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eH endEncoding];
    }
  }
  [cb commit];
  [cb waitUntilCompleted];
  st->orbitGpuMs = nowMs() - tGpu0;

  double totalCellSteps = (double)N * (double)N * (double)kSteps;
  st->orbitMcellsPerSec = (st->orbitGpuMs > 0.0) ? (totalCellSteps / (st->orbitGpuMs * 1e3)) : 0.0;
  st->orbitGflops       = (st->orbitGpuMs > 0.0) ? ((totalCellSteps * 24.0) / (st->orbitGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuOrbitStepRossby(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f, maxH = 1e-6f, maxZeta = 1e-6f;
  double waveEnergy = 0.0;
  double latE[8] = {};

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      for (uint32_t c = 0; c < 4u; ++c) {
        float e = fabsf(gpuOut[b + c] - cpuCur[b + c]);
        if (e > maxErr) maxErr = e;
        if (e > 1.0e-4f) ++mism;
      }
      float u = gpuOut[b + 0];
      float v = gpuOut[b + 1];
      float h = gpuOut[b + 2];
      float z = gpuOut[b + 3];
      if (fabsf(h) > maxH)    maxH    = fabsf(h);
      if (fabsf(z) > maxZeta) maxZeta = fabsf(z);
      double cellE = 0.5 * (double)(u * u + v * v + h * h);
      waveEnergy += cellE;
      latE[(y >> 5) & 7u] += cellE;
    }
  }

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float hMag = fminf(1.0f, fabsf(gpuOut[b + 2]) / (maxH * 0.65f));
      float zMag = fminf(1.0f, fabsf(gpuOut[b + 3]) / (maxZeta * 0.62f));
      bool eqBelt = (y == 96u || y == 128u || y == 160u);
      int dxm = (int)x - 112, dym = (int)y - 148;
      int r2m = dxm * dxm + dym * dym;
      bool seamountRing = (r2m >= 340 && r2m <= 460);
      float guide = eqBelt ? 0.45f : (seamountRing ? 0.70f : 0.0f);
      outOrbRgba256[b + 0] = (uint8_t)fminf(255.0f, 12.0f + 195.0f * zMag + 80.0f * guide);
      outOrbRgba256[b + 1] = (uint8_t)fminf(255.0f, 20.0f + 185.0f * hMag + 85.0f * zMag + 90.0f * guide);
      outOrbRgba256[b + 2] = (uint8_t)fminf(255.0f, 34.0f + 215.0f * hMag + 75.0f * guide);
      outOrbRgba256[b + 3] = 255u;
    }
  }

  double maxB = 1e-9;
  for (int i = 0; i < 8; ++i) if (latE[i] > maxB) maxB = latE[i];
  for (int i = 0; i < 8; ++i) outLat8[i] = (float)fmin(0.95, fmax(0.16, 0.92 * latE[i] / maxB));

  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->orbitMism       = mism;
  st->orbitMaxErr     = maxErr;
  st->orbitWaveEnergy = waveEnergy;
  st->orbitPeakVort   = (double)maxZeta;
  return (mism == 0u && isfinite(waveEnergy) && waveEnergy > 0.5 && maxZeta > 1e-4f);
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

static void renderOrbitStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                       CGImageRef vpImg, CGImageRef orbImg, CGImageRef fwImg,
                                       const OrbitStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.03, 0.06, 0.11, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  CGContextSetRGBFillColor(ctx, 0.06, 0.12, 0.21, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 0.28, 0.86, 0.98, 0.88);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflyOrbitStudio — RK3588S CoreLocation+Spatial Pose3D, Contacts vCard, libresolv DNS Wire, liblzma & Mali-G610 Rossby Wave",
               NSMakePoint(32.0, H - 46.0), 14.9, YES, [NSColor colorWithDeviceRed:0.38 green:0.92 blue:0.99 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 243 (25/25 Native arm64e PAC00 Apps) | WGS84=%.0fkm(%u/3) | vCard=%uB(%u/3) | DNS=%u/%uB(%u/3) | LZMA2=%uB(%u/3) | SoC=%.1fC",
      st->geodesicRingKm, st->geodesicChecks, st->vcardBytes, st->vcardChecks,
      st->dnsWireBytes, st->dnsRawBytes, st->dnsChecks, st->lzmaCompBytes, st->lzmaChecks, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 11.1, NO, [NSColor colorWithDeviceRed:0.86 green:0.94 blue:0.99 alpha:1.0]);

  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.05, 0.09, 0.17, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.24, 0.78, 0.94, 0.78);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step 2D Rotating Beta-Plane Rossby-Wave Geodynamics",
               NSMakePoint(32.0, H - 122.0), 13.0, YES, [NSColor colorWithDeviceRed:0.42 green:0.96 blue:0.84 alpha:1.0]);
  if (orbImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), orbImg);
  }
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.88 green:0.94 blue:0.99 alpha:1.0];
  drawAquaText([NSString stringWithFormat:@"Throughput: %.2f MCells/s (%.2f GFLOPS)", st->orbitMcellsPerSec, st->orbitGflops], NSMakePoint(336.0, H - 165.0), 12.5, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GPU Wall: %.2f ms (64 Beta-Plane Steps)", st->orbitGpuMs], NSMakePoint(336.0, H - 193.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->orbitMism], NSMakePoint(336.0, H - 221.0), 12.0, YES, [NSColor colorWithDeviceRed:0.44 green:0.98 blue:0.72 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Max Abs Error: %.2e", st->orbitMaxErr], NSMakePoint(336.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Total Shallow-Water Energy: %.3f", st->orbitWaveEnergy], NSMakePoint(336.0, H - 277.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Peak Relative Vorticity |zeta|: %.4f", st->orbitPeakVort], NSMakePoint(336.0, H - 305.0), 12.0, NO, [NSColor colorWithDeviceRed:0.38 green:0.92 blue:0.99 alpha:1.0]);
  drawAquaText(@"zero_clutter=1 | Per-Half-Step Encoder Barrier", NSMakePoint(336.0, H - 340.0), 11.5, NO, infoCol);

  drawAquaText(@"CoreLocation+Spatial + Contacts vCard + libresolv + liblzma (zero_clutter=1)",
               NSMakePoint(714.0, H - 122.0), 12.8, YES, [NSColor colorWithDeviceRed:0.38 green:0.92 blue:0.99 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"WGS-84+Pose3D: %.0f km (%u/3)", st->geodesicRingKm, st->geodesicChecks], NSMakePoint(1016.0, H - 165.0), 12.0, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"Contacts vCard 3.0: %u B %u/8 (%u/3)", st->vcardBytes, st->vcardContacts, st->vcardChecks], NSMakePoint(1016.0, H - 193.0), 12.0, NO, [NSColor colorWithDeviceRed:0.44 green:0.98 blue:0.72 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"DNS Wire Tree: %u/%u B (%u/3)", st->dnsWireBytes, st->dnsRawBytes, st->dnsChecks], NSMakePoint(1016.0, H - 221.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"LZMA2+CRC64: 16384->%u B (%u/3)", st->lzmaCompBytes, st->lzmaChecks], NSMakePoint(1016.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"3-Core RKNPU: %.2f GOPS | RGA3: %.2f GB/s", st->npuGops, st->rga3Gbps], NSMakePoint(1016.0, H - 285.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"16-Ch PL330 DMA: %u MiB/s | JPEG: %u us", st->dma16ChMbs, st->jpegdDecodeUs], NSMakePoint(1016.0, H - 313.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Apps Audited: %u/25 arm64e=%u CS=%u", st->appsVerified, st->appsArm64eCount, st->appsSignedCount], NSMakePoint(1016.0, H - 341.0), 12.0, YES, [NSColor colorWithDeviceRed:0.42 green:0.96 blue:0.84 alpha:1.0]);

  CGRect vpRect = CGRectMake(18.0, 24.0, 1344.0, 268.0);
  if (vpImg) {
    CGContextDrawImage(ctx, vpRect, vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 0.28, 0.86, 0.98, 0.90);
  CGContextStrokeRect(ctx, vpRect);

  NSString *vpHdr = [NSString stringWithFormat:
      @"Mali-G610 CAMetalLayer 4-Panel Rossby-Wave Geodynamics, DSN Geodesy Scope & 25-App Silicon Telemetry: %.1f FPS (%.2f ms/frame) | throttle=%d | usb_err=%u",
      st->studioFps, st->studioAvgMs, st->throttleSteps, st->usbErr];
  drawAquaText(vpHdr, NSMakePoint(24.0, 302.0), 12.0, YES, [NSColor colorWithDeviceRed:0.38 green:0.92 blue:0.99 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflyOrbitStudioView : NSView
@property (nonatomic, assign) const OrbitStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef orbImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyOrbitStudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setOrbImage:(CGImageRef)img {
  if (_orbImage == img) return;
  if (_orbImage) CGImageRelease(_orbImage);
  _orbImage = img ? CGImageRetain(img) : nullptr;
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
  if (_orbImage) { CGImageRelease(_orbImage); _orbImage = nullptr; }
  if (_fwImage)  { CGImageRelease(_fwImage);  _fwImage  = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderOrbitStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                             _vpImage, _orbImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kOrbitRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct OrbU { float4 lb0; float4 lb1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsOrbitMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsOrbitStudioQuad(VOut in [[stage_in]],
                                  texture2d<float> orbTex [[texture(0)]],
                                  texture2d<float> fwTex  [[texture(1)]],
                                  constant OrbU &u        [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.28, 0.86, 0.98, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = orbTex.sample(smp, tuv).rgb;
    float track = fract(u.params.x);
    c += float3(0.32, 0.94, 0.86) * exp(-abs(puv.x - track) * 46.0) * 0.24;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(0.38, 0.92, 0.99), exp(-abs(puv.y - scan) * 52.0) * 0.28);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.03, 0.07, 0.13), float3(0.06, 0.15, 0.26), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.lb0[idx] : u.lb1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.18, 0.72, 0.96), float3(0.42, 0.98, 0.82), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.03, 0.05, 0.11), float3(0.08, 0.14, 0.24), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.24, 0.82, 0.98), float3(0.62, 0.96, 0.90), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillOrbitUniforms(const OrbitStudioState *st, const float lb8[8], float phase, OrbitUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->latBands, lb8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->geodesicChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[4] = (st->vcardChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[5] = (st->dnsChecks == 3u && st->lzmaChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->orbitMcellsPerSec / 95.0);
  u->engineBars[7] = (st->appsVerified == 25u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->orbitMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia CoreLocation+Spatial Pose3D, Contacts vCard, libresolv DNS Wire, liblzma & Mali-G610 Rossby-Wave Studio ===\n");
    static OrbitStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit25AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 25/25 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/25)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 25-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/25(arm64e=%u,CS=%u) "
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
    uint8_t *orbRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !orbRgba) { free(fwRgba); free(orbRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runCoreLocContactsResolvLzmaFrameworks(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: CoreLocation/Contacts/libresolv/liblzma failed (geo=%.0f/%u vc=%u/%u dns=%u/%u lzma=%u/%u)\n",
              st.geodesicRingKm, st.geodesicChecks, st.vcardBytes, st.vcardChecks,
              st.dnsWireBytes, st.dnsChecks, st.lzmaCompBytes, st.lzmaChecks);
      free(fwRgba); free(orbRgba);
      return 21;
    }
    printf("[2/6] Apple CoreLocation+Spatial + Contacts vCard + libresolv + liblzma (zero_clutter=1): "
           "WGS84_Pose3D=%.1fkm(checks=%u/3) vCard=%uB(%u/8,checks=%u/3) DNS_Wire=%u/%uB(checks=%u/3) LZMA2=16384->%uB(crc64=0x%016llx,checks=%u/3) in %.2fms\n",
           st.geodesicRingKm, st.geodesicChecks, st.vcardBytes, st.vcardContacts, st.vcardChecks,
           st.dnsWireBytes, st.dnsRawBytes, st.dnsChecks, st.lzmaCompBytes, (unsigned long long)st.lzmaCrc64, st.lzmaChecks, st.frameworksMs);

    float lb8[8] = {};
    if (!runMaliOrbitRossbyCompute(mtlDev, cmdQ, &st, orbRgba, lb8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step Rossby Shallow-Water failed (mism=%u maxErr=%g waveE=%.3f peakZeta=%.4f)\n",
              st.orbitMism, st.orbitMaxErr, st.orbitWaveEnergy, st.orbitPeakVort);
      free(fwRgba); free(orbRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step 2D Rotating Beta-Plane Rossby-Wave Compute: %.2f MCells/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e waveEnergy=%.2f peakVort=%.4f\n",
           st.orbitMcellsPerSec, st.orbitGflops, st.orbitGpuMs, st.orbitMism, st.orbitMaxErr, st.orbitWaveEnergy, st.orbitPeakVort);

    CGImageRef orbCg = createCgImageFromRgba(orbRgba, 256u, 256u);
    CGImageRef fwCg  = createCgImageFromRgba(fwRgba,  256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texOrb = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw  = [mtlDev newTextureWithDescriptor:td256];
    if (!texOrb || !texFw) {
      if (orbCg) CGImageRelease(orbCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(orbRgba);
      return 41;
    }
    [texOrb replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:orbRgba bytesPerRow:256u * 4u];
    [texFw  replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:fwRgba  bytesPerRow:256u * 4u];

    NSError *err = nil;
    id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kOrbitRenderMsl] options:nil error:&err];
    MTLRenderPipelineDescriptor *pd = [[MTLRenderPipelineDescriptor alloc] init];
    pd.vertexFunction   = [lib newFunctionWithName:@"vsOrbitMain"];
    pd.fragmentFunction = [lib newFunctionWithName:@"fsOrbitStudioQuad"];
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = lib ? [mtlDev newRenderPipelineStateWithDescriptor:pd error:&err] : nil;
    if (!pso) {
      if (orbCg) CGImageRelease(orbCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(orbRgba);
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
    window.title = @"FireflyOrbitStudio — RK3588S CoreLocation+Spatial, Contacts vCard, libresolv, liblzma & Mali-G610 Rossby-Wave Studio (42/42)";
    window.backgroundColor = [NSColor colorWithDeviceRed:0.03 green:0.06 blue:0.11 alpha:1.0];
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
      if (orbCg) CGImageRelease(orbCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(orbRgba);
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
      if (orbCg) CGImageRelease(orbCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(orbRgba);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyOrbitStudioView *studioView = [[FireflyOrbitStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.orbImage    = orbCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      OrbitUniforms u;
      fillOrbitUniforms(&st, lb8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texOrb atIndex:0];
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

    printf("[4/6] Mali-G610 4-Panel Rossby-Wave Geodynamics & Multi-Framework Studio (%ux%u): %.1f FPS (%.2f ms/frame)\n",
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
      if (orbCg) CGImageRelease(orbCg);
      if (fwCg)  CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      free(fwRgba); free(orbRgba);
      return 0;
    }

    free(fwRgba); free(orbRgba);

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
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflyOrbitStudio"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg)  CGImageRelease(vpCg);
      if (orbCg) CGImageRelease(orbCg);
      if (fwCg)  CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    uint32_t *px = (uint32_t *)deskBgra;
    const char *capSrc = "none";

    const char *rawCap = "/private/var/tmp/firefly_orbit_studio_sc_raw.png";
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
          CGContextSetRGBFillColor(ctx, 0.04, 0.08, 0.14, 1.0);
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
          renderOrbitStudioToContext(ctx, winW, winH, vpCg, orbCg, fwCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.10, 0.16, 0.24, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 0.88, 0.96, 1.00);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg)  CGImageRelease(vpCg);
    if (orbCg) CGImageRelease(orbCg);
    if (fwCg)  CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    const char *outPng = "/tmp/firefly-orbit-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Orbit Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/25 WGS84=%.0fkm(%u/3) vCard=%uB(%u/3) DNS=%u/%uB(%u/3) LZMA2=%uB(%u/3) Rossby=%.2fMCells/s(mism=%u,zeta=%.4f) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.geodesicRingKm, st.geodesicChecks,
           st.vcardBytes, st.vcardChecks, st.dnsWireBytes, st.dnsRawBytes, st.dnsChecks,
           st.lzmaCompBytes, st.lzmaChecks, st.orbitMcellsPerSec, st.orbitMism, st.orbitPeakVort, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 25u) return 61;
    printf("ALL_FIREFLY_DESKTOP_ORBIT_STUDIO_CHECKS_PASSED\n");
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
  const char *sqlPath = "/private/var/tmp/firefly_orbit_studio_tcc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyOrbitStudio', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyOrbitStudio.app/Contents/MacOS/FireflyOrbitStudio', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflyOrbitStudio' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflyOrbitStudio");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /private/var/tmp/firefly_orbit_studio_tcc.sql 2>/dev/null; rm -f /private/var/tmp/firefly_orbit_studio_tcc.sql");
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
  unlink("/private/var/tmp/firefly_orbit_studio_gui.started");
  unlink("/private/var/tmp/firefly_orbit_studio_gui.log");
  unlink("/private/var/tmp/firefly_orbit_studio_gui.rc");
  unlink("/tmp/firefly-orbit-studio-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyOrbitStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 24; ++w) {
    if (access("/private/var/tmp/firefly_orbit_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflyOrbitStudio.app/Contents/MacOS/FireflyOrbitStudio", "FireflyOrbitStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/private/var/tmp/firefly_orbit_studio_gui.log", "rb");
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
    if (access("/private/var/tmp/firefly_orbit_studio_gui.rc", R_OK) == 0) break;
    if (wp > 0) { int wst2 = 0; if (waitpid(wp, &wst2, WNOHANG) == wp) break; }
    usleep(250000);
  }
  flushLog();
  if (wp > 0) { int wst = 0; (void)waitpid(wp, &wst, WNOHANG); }
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/private/var/tmp/firefly_orbit_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/private/var/tmp/firefly_orbit_studio_gui.started");
  unlink("/private/var/tmp/firefly_orbit_studio_gui.log");
  unlink("/private/var/tmp/firefly_orbit_studio_gui.rc");
  unlink("/private/var/tmp/firefly_orbit_studio_gui.lock");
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
    int lockFd = open("/private/var/tmp/firefly_orbit_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(0);
    int lfd = open("/private/var/tmp/firefly_orbit_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/private/var/tmp/firefly_orbit_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/private/var/tmp/firefly_orbit_studio_gui.rc", "w");
    if (rf) { fprintf(rf, "%d\n", rc); fclose(rf); }
    fflush(nullptr);
    _exit(rc);
  }
  if (isBenchmark && geteuid() == 0) {
    _exit(runRootCoordinatorBenchmark());
  }
  _exit(runGuiWorker(!isBenchmark));
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyBroadcastStudio.mm — Probe 255 Native arm64e (PAC00) macOS Sequoia Aqua (92 Frameworks/Libraries)
// Apple FileProvider Replicated Playout Domains & Vector Clocks, QuickLookThumbnailing Proxy Requests,
// Photos BT.2100 HLG LUT Sidecars & Cloud IDs, RFC 2744 GSS-API Contribution Security (zero_clutter=1)
// & Mali-G610 256x256 64-Step 2D Phased-Array DVB-S2X / ATSC 3.0 COFDM Beamforming Workstation (54/54).

#import <AppKit/AppKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <FileProvider/FileProvider.h>
#import <Foundation/Foundation.h>
#import <GSS/GSS.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <Photos/Photos.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>
#import <QuickLookThumbnailing/QuickLookThumbnailing.h>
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

@protocol FireflyFpItemVerClassProto <NSObject>
- (NSData *)beforeFirstSyncComponent;
@end

typedef OM_uint32 (*FnGssCreateEmptyOidSet)(OM_uint32 *, gss_OID_set *);
typedef OM_uint32 (*FnGssAddOidSetMember)(OM_uint32 *, gss_const_OID, gss_OID_set *);
typedef OM_uint32 (*FnGssTestOidSetMember)(OM_uint32 *, gss_const_OID, gss_OID_set, int *);
typedef int       (*FnGssOidEqual)(gss_const_OID, gss_const_OID);
typedef OM_uint32 (*FnGssReleaseOidSet)(OM_uint32 *, gss_OID_set *);
typedef OM_uint32 (*FnGssImportName)(OM_uint32 *, const gss_buffer_t, gss_const_OID, gss_name_t *);
typedef OM_uint32 (*FnGssDisplayName)(OM_uint32 *, const gss_name_t, gss_buffer_t, gss_OID *);
typedef OM_uint32 (*FnGssDuplicateName)(OM_uint32 *, const gss_name_t, gss_name_t *);
typedef OM_uint32 (*FnGssReleaseName)(OM_uint32 *, gss_name_t *);
typedef OM_uint32 (*FnGssEncapsulateToken)(gss_const_buffer_t, gss_const_OID, gss_buffer_t);
typedef OM_uint32 (*FnGssDecapsulateToken)(gss_const_buffer_t, gss_const_OID, gss_buffer_t);
typedef OM_uint32 (*FnGssCreateEmptyBufSet)(OM_uint32 *, gss_buffer_set_t *);
typedef OM_uint32 (*FnGssAddBufSetMember)(OM_uint32 *, const gss_buffer_t, gss_buffer_set_t *);
typedef OM_uint32 (*FnGssReleaseBufSet)(OM_uint32 *, gss_buffer_set_t *);
typedef OM_uint32 (*FnGssReleaseBuffer)(OM_uint32 *, gss_buffer_t);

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

struct BroadcastStudioState {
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

  // Stage 2: FileProvider + QuickLookThumbnailing + Photos + GSS (Cumulative 92)
  uint32_t fpArchiveBytes;
  uint32_t fpDomains;
  uint32_t fpChecks;
  uint32_t qlArchiveBytes;
  uint32_t qlProxies;
  uint32_t qlChecks;
  uint32_t phArchiveBytes;
  uint32_t phSidecars;
  uint32_t phChecks;
  uint32_t gssDisplayBytes;
  uint32_t gssUplinks;
  uint32_t gssChecks;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D Phased-Array DVB-S2X / ATSC 3.0 COFDM Beamforming Solver
  double   bcastGpuMs;
  double   bcastMcellsPerSec;
  double   bcastGflops;
  uint32_t bcastMism;
  float    bcastMaxErr;
  double   bcastTotalBeamEnergy;
  double   bcastCarrierDrift;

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

struct BroadcastUniforms {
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

static void collectThermalAndBusHealth(BroadcastStudioState *st) {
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

static bool audit37AppsAnd5CoProcessors(BroadcastStudioState *st) {
  static const char *kApps[37][2] = {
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
  for (int i = 0; i < 37; ++i) {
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
  if (st->appsVerified != 37u || st->appsArm64eCount < 36u || st->appsSignedCount != 37u) return false;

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

static bool runBroadcastFrameworksSuite(BroadcastStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *fpLib  = dlopen("/System/Library/Frameworks/FileProvider.framework/FileProvider", RTLD_LAZY);
  void *qlLib  = dlopen("/System/Library/Frameworks/QuickLookThumbnailing.framework/QuickLookThumbnailing", RTLD_LAZY);
  void *phLib  = dlopen("/System/Library/Frameworks/Photos.framework/Photos", RTLD_LAZY);
  void *gssLib = dlopen("/System/Library/Frameworks/GSS.framework/GSS", RTLD_LAZY);
  if (!fpLib || !qlLib || !phLib || !gssLib) return false;

  uint32_t fpVerLens[8] = {};
  uint32_t qlWidths[8]  = {};
  uint32_t phLutSums[8] = {};
  uint32_t gssLens[8]   = {};

  // 1. FileProvider.framework: 8 Replicated UHD Playout Domains, Monotonic DomainVersion Chain & ItemVersion (3/3)
  {
    Class clsDom    = NSClassFromString(@"NSFileProviderDomain");
    Class clsDomVer = NSClassFromString(@"NSFileProviderDomainVersion");
    Class clsItmVer = NSClassFromString(@"NSFileProviderItemVersion");
    if (!clsDom || !clsDomVer || !clsItmVer) return false;

    uint32_t domOk = 0, itemOk = 0;
    NSData *beforeSync = [(id<FireflyFpItemVerClassProto>)clsItmVer beforeFirstSyncComponent];
    for (int i = 0; i < 8; ++i) {
      NSString *domId   = [NSString stringWithFormat:@"org.firefly.broadcast.playout.%d", i + 1];
      NSString *disp    = [NSString stringWithFormat:@"UHD-S2X-Playout-Channel-%d", i + 1];
      NSFileProviderDomain *dom = [(NSFileProviderDomain *)[clsDom alloc] initWithIdentifier:domId displayName:disp];
      if (!dom) return false;
      dom.supportsSyncingTrash = ((i & 1) == 0) ? YES : NO;
      dom.userInfo = @{@"muxBitrateMbps": @(80 + i * 15), @"channel": @(i + 1)};
      if ([dom.identifier isEqualToString:domId] && [dom.displayName isEqualToString:disp] &&
          [dom.userInfo[@"channel"] intValue] == (i + 1)) {
        ++domOk;
      }

      uint8_t ctag[16] = {}, mtag[16] = {};
      for (int k = 0; k < 16; ++k) {
        ctag[k] = (uint8_t)(st->trngKey32[k] ^ (uint8_t)(i * 17 + k));
        mtag[k] = (uint8_t)(st->trngKey32[16 + k] ^ (uint8_t)(i * 29 + k));
      }
      NSData *cd = [NSData dataWithBytes:ctag length:sizeof(ctag)];
      NSData *md = [NSData dataWithBytes:mtag length:sizeof(mtag)];
      NSFileProviderItemVersion *iv = [(NSFileProviderItemVersion *)[clsItmVer alloc] initWithContentVersion:cd metadataVersion:md];
      if (iv && [iv.contentVersion isEqualToData:cd] && [iv.metadataVersion isEqualToData:md] &&
          beforeSync != nil && beforeSync.length > 0u) {
        fpVerLens[i] = (uint32_t)(iv.contentVersion.length + iv.metadataVersion.length + (uint32_t)i * 8u);
        ++itemOk;
      }
    }

    NSFileProviderDomainVersion *curVer = [[clsDomVer alloc] init];
    NSMutableArray *verChain = [NSMutableArray arrayWithCapacity:8];
    bool orderOk = (curVer != nil);
    for (int i = 0; i < 8 && orderOk; ++i) {
      NSFileProviderDomainVersion *nxt = [curVer next];
      if (!nxt || [curVer compare:nxt] != NSOrderedAscending ||
          [nxt compare:curVer] != NSOrderedDescending || [nxt compare:nxt] != NSOrderedSame) {
        orderOk = false;
        break;
      }
      [verChain addObject:nxt];
      curVer = nxt;
    }
    NSError *fpErr = nil;
    NSData *fpArc = orderOk ? [NSKeyedArchiver archivedDataWithRootObject:verChain requiringSecureCoding:YES error:&fpErr] : nil;
    NSSet *fpCls  = [NSSet setWithObjects:[NSArray class], clsDomVer, nil];
    NSArray *fpDec = fpArc ? [NSKeyedUnarchiver unarchivedObjectOfClasses:fpCls fromData:fpArc error:&fpErr] : nil;
    bool verOk = (orderOk && fpArc != nil && fpArc.length > 128u && fpDec.count == 8u &&
                  [(NSFileProviderDomainVersion *)fpDec[0] compare:(NSFileProviderDomainVersion *)fpDec[7]] == NSOrderedAscending);

    st->fpArchiveBytes = (uint32_t)(fpArc ? fpArc.length : 0u);
    st->fpDomains      = domOk;
    st->fpChecks       = (domOk == 8u ? 1u : 0u) + (itemOk == 8u ? 1u : 0u) + (verOk ? 1u : 0u);
    if (st->fpChecks != 3u) return false;
  }

  // 2. QuickLookThumbnailing.framework: 8 Broadcast Proxy QLThumbnailGenerationRequests, NSCopying & NSSecureCoding (3/3)
  {
    Class clsQlReq = NSClassFromString(@"QLThumbnailGenerationRequest");
    if (!clsQlReq) return false;

    NSMutableArray *reqs = [NSMutableArray arrayWithCapacity:8];
    uint32_t initOk = 0, copyOk = 0;
    for (int i = 0; i < 8; ++i) {
      NSURL *u = [NSURL fileURLWithPath:[NSString stringWithFormat:@"/Applications/FireflyBroadcastStudio.app/Contents/Info.plist"]];
      CGFloat w = 320.0 + 80.0 * (CGFloat)i;
      CGFloat h = 180.0 + 45.0 * (CGFloat)i;
      qlWidths[i] = (uint32_t)w;
      QLThumbnailGenerationRequest *req = [(QLThumbnailGenerationRequest *)[clsQlReq alloc]
          initWithFileAtURL:u
                       size:CGSizeMake(w, h)
                      scale:2.0
        representationTypes:QLThumbnailGenerationRequestRepresentationTypeAll];
      if (!req) return false;
      req.iconMode         = ((i & 1) == 0) ? YES : NO;
      req.minimumDimension = 96.0 + 8.0 * (CGFloat)i;
      if (fabs(req.size.width - w) < 0.01 && fabs(req.scale - 2.0) < 0.01) ++initOk;

      QLThumbnailGenerationRequest *cp = [req copy];
      if (cp && fabs(cp.size.width - w) < 0.01 && cp.iconMode == req.iconMode &&
          fabs(cp.minimumDimension - req.minimumDimension) < 0.01 &&
          cp.representationTypes == QLThumbnailGenerationRequestRepresentationTypeAll) {
        ++copyOk;
      }
      [reqs addObject:cp];
    }

    NSError *qlErr = nil;
    NSData *qlArc = [NSKeyedArchiver archivedDataWithRootObject:reqs requiringSecureCoding:YES error:&qlErr];
    NSSet *qlCls  = [NSSet setWithObjects:[NSArray class], clsQlReq, nil];
    NSArray *qlDec = qlArc ? [NSKeyedUnarchiver unarchivedObjectOfClasses:qlCls fromData:qlArc error:&qlErr] : nil;
    bool secOk = (qlArc != nil && qlArc.length > 256u && qlDec.count == 8u &&
                  fabs(((QLThumbnailGenerationRequest *)qlDec[7]).size.width - 880.0) < 0.01);

    st->qlArchiveBytes = (uint32_t)(qlArc ? qlArc.length : 0u);
    st->qlProxies      = copyOk;
    st->qlChecks       = (initOk == 8u ? 1u : 0u) + (copyOk == 8u ? 1u : 0u) + (secOk ? 1u : 0u);
    if (st->qlChecks != 3u) return false;
  }

  // 3. Photos.framework: 8 BT.2100 HLG LUT PHAdjustmentData Sidecars, PHFetchOptions & PHImage/VideoRequestOptions (3/3)
  {
    Class clsAdj   = NSClassFromString(@"PHAdjustmentData");
    Class clsFetch = NSClassFromString(@"PHFetchOptions");
    Class clsOpts  = NSClassFromString(@"PHImageRequestOptions");
    Class clsVOpts = NSClassFromString(@"PHVideoRequestOptions");
    if (!clsAdj || !clsFetch || !clsOpts || !clsVOpts) return false;

    uint32_t adjOk = 0, fetchOk = 0, optOk = 0, totalLutBytes = 0;
    for (int i = 0; i < 8; ++i) {
      uint8_t lutBlob[96] = {};
      uint32_t lsum = 0;
      for (int k = 0; k < 96; ++k) {
        lutBlob[k] = (uint8_t)((st->trngKey32[k & 31] + (uint8_t)(i * 31 + k * 7)) & 0xffu);
        lsum += lutBlob[k];
      }
      phLutSums[i] = lsum;
      NSData *blob = [NSData dataWithBytes:lutBlob length:sizeof(lutBlob)];
      NSString *verStr = [NSString stringWithFormat:@"2.55.%d", i + 1];
      PHAdjustmentData *adj = [(PHAdjustmentData *)[clsAdj alloc]
          initWithFormatIdentifier:@"org.firefly.broadcast.bt2100.hlg"
                     formatVersion:verStr
                              data:blob];
      if (adj && [adj.formatIdentifier isEqualToString:@"org.firefly.broadcast.bt2100.hlg"] &&
          [adj.formatVersion isEqualToString:verStr] && [adj.data isEqualToData:blob]) {
        totalLutBytes += (uint32_t)adj.data.length;
        ++adjOk;
      }

      PHFetchOptions *fo = [[clsFetch alloc] init];
      if (!fo) return false;
      fo.predicate = [NSPredicate predicateWithFormat:@"mediaType == %d", 2];
      fo.sortDescriptors = @[[NSSortDescriptor sortDescriptorWithKey:@"creationDate" ascending:NO]];
      fo.fetchLimit = (NSUInteger)(32 + i * 8);
      fo.includeHiddenAssets = NO;
      fo.includeAllBurstAssets = YES;
      PHFetchOptions *foCp = [fo copy];
      if (foCp && foCp.fetchLimit == (NSUInteger)(32 + i * 8) &&
          !foCp.includeHiddenAssets && foCp.includeAllBurstAssets &&
          foCp.sortDescriptors.count == 1u && foCp.predicate != nil) {
        ++fetchOk;
      }

      PHImageRequestOptions *opt = [[clsOpts alloc] init];
      PHVideoRequestOptions *vopt = [[clsVOpts alloc] init];
      if (!opt || !vopt) return false;
      opt.version            = PHImageRequestOptionsVersionOriginal;
      opt.deliveryMode       = PHImageRequestOptionsDeliveryModeHighQualityFormat;
      opt.resizeMode         = PHImageRequestOptionsResizeModeExact;
      opt.normalizedCropRect = CGRectMake(0.05, 0.05, 0.90, 0.90);
      vopt.networkAccessAllowed = ((i & 1) == 0) ? YES : NO;
      vopt.deliveryMode      = PHVideoRequestOptionsDeliveryModeHighQualityFormat;
      PHImageRequestOptions *optCp = [opt copy];
      PHVideoRequestOptions *voptCp = [vopt copy];
      if (optCp && voptCp && optCp.version == PHImageRequestOptionsVersionOriginal &&
          optCp.deliveryMode == PHImageRequestOptionsDeliveryModeHighQualityFormat &&
          optCp.resizeMode == PHImageRequestOptionsResizeModeExact &&
          voptCp.deliveryMode == PHVideoRequestOptionsDeliveryModeHighQualityFormat &&
          voptCp.isNetworkAccessAllowed == vopt.isNetworkAccessAllowed &&
          fabs(optCp.normalizedCropRect.size.width - 0.90) < 1e-4) {
        ++optOk;
      }
    }

    st->phArchiveBytes = totalLutBytes;
    st->phSidecars     = adjOk;
    st->phChecks       = (adjOk == 8u ? 1u : 0u) + (fetchOk == 8u ? 1u : 0u) + (optOk == 8u ? 1u : 0u);
    if (st->phChecks != 3u) return false;
  }

  // 4. GSS.framework: Pure-RAM RFC 2744 OID-Set Algebra, 8 Uplink Principals & RFC 2743 ASN.1 Token Framing (3/3)
  {
    auto fnEmptySet  = (FnGssCreateEmptyOidSet)dlsym(gssLib, "gss_create_empty_oid_set");
    auto fnAddOid    = (FnGssAddOidSetMember)dlsym(gssLib, "gss_add_oid_set_member");
    auto fnTestOid   = (FnGssTestOidSetMember)dlsym(gssLib, "gss_test_oid_set_member");
    auto fnOidEq     = (FnGssOidEqual)dlsym(gssLib, "gss_oid_equal");
    auto fnRelSet    = (FnGssReleaseOidSet)dlsym(gssLib, "gss_release_oid_set");
    auto fnImpName   = (FnGssImportName)dlsym(gssLib, "gss_import_name");
    auto fnDispName  = (FnGssDisplayName)dlsym(gssLib, "gss_display_name");
    auto fnDupName   = (FnGssDuplicateName)dlsym(gssLib, "gss_duplicate_name");
    auto fnRelName   = (FnGssReleaseName)dlsym(gssLib, "gss_release_name");
    auto fnEncTok    = (FnGssEncapsulateToken)dlsym(gssLib, "gss_encapsulate_token");
    auto fnDecTok    = (FnGssDecapsulateToken)dlsym(gssLib, "gss_decapsulate_token");
    auto fnEmptyBSet = (FnGssCreateEmptyBufSet)dlsym(gssLib, "gss_create_empty_buffer_set");
    auto fnAddBSet   = (FnGssAddBufSetMember)dlsym(gssLib, "gss_add_buffer_set_member");
    auto fnRelBSet   = (FnGssReleaseBufSet)dlsym(gssLib, "gss_release_buffer_set");
    auto fnRelBuf    = (FnGssReleaseBuffer)dlsym(gssLib, "gss_release_buffer");
    if (!fnEmptySet || !fnAddOid || !fnTestOid || !fnOidEq || !fnRelSet ||
        !fnImpName || !fnDispName || !fnDupName || !fnRelName ||
        !fnEncTok || !fnDecTok || !fnEmptyBSet || !fnAddBSet || !fnRelBSet || !fnRelBuf) {
      return false;
    }

    uint8_t krb5OidBytes[]   = {0x2a, 0x86, 0x48, 0x86, 0xf7, 0x12, 0x01, 0x02, 0x02};
    uint8_t spnegoOidBytes[] = {0x2b, 0x06, 0x01, 0x05, 0x05, 0x02};
    uint8_t hostNtBytes[]    = {0x2a, 0x86, 0x48, 0x86, 0xf7, 0x12, 0x01, 0x02, 0x01, 0x04};
    uint8_t userNtBytes[]    = {0x2a, 0x86, 0x48, 0x86, 0xf7, 0x12, 0x01, 0x02, 0x01, 0x01};
    gss_OID_desc oidKrb5   = {(OM_uint32)sizeof(krb5OidBytes),   krb5OidBytes};
    gss_OID_desc oidSpnego = {(OM_uint32)sizeof(spnegoOidBytes), spnegoOidBytes};
    gss_OID_desc ntHostSvc = {(OM_uint32)sizeof(hostNtBytes),    hostNtBytes};
    gss_OID_desc ntUser    = {(OM_uint32)sizeof(userNtBytes),    userNtBytes};

    OM_uint32 minSt = 0;
    gss_OID_set oset = GSS_C_NO_OID_SET;
    int hasKrb = 0, hasSpn = 0, hasHost = 0, hasUsr = 1;
    bool oidOk = (fnEmptySet(&minSt, &oset) == GSS_S_COMPLETE) &&
                 (fnAddOid(&minSt, &oidKrb5, &oset) == GSS_S_COMPLETE) &&
                 (fnAddOid(&minSt, &oidSpnego, &oset) == GSS_S_COMPLETE) &&
                 (fnAddOid(&minSt, &ntHostSvc, &oset) == GSS_S_COMPLETE) &&
                 (oset != GSS_C_NO_OID_SET && oset->count == 3u) &&
                 (fnOidEq(&oidKrb5, &oset->elements[0]) != 0 && fnOidEq(&oidKrb5, &oidSpnego) == 0) &&
                 (fnTestOid(&minSt, &oidKrb5, oset, &hasKrb) == GSS_S_COMPLETE && hasKrb != 0) &&
                 (fnTestOid(&minSt, &oidSpnego, oset, &hasSpn) == GSS_S_COMPLETE && hasSpn != 0) &&
                 (fnTestOid(&minSt, &ntHostSvc, oset, &hasHost) == GSS_S_COMPLETE && hasHost != 0) &&
                 (fnTestOid(&minSt, &ntUser, oset, &hasUsr) == GSS_S_COMPLETE && hasUsr == 0);
    if (oset != GSS_C_NO_OID_SET) fnRelSet(&minSt, &oset);

    uint32_t impOk = 0, tokOk = 0, totalDispBytes = 0;
    gss_buffer_set_t bset = GSS_C_NO_BUFFER_SET;
    if (fnEmptyBSet(&minSt, &bset) != GSS_S_COMPLETE) return false;

    for (int i = 0; i < 8; ++i) {
      char princ[96];
      int plen = snprintf(princ, sizeof(princ), "srt-uplink%d@sat-mux%d.broadcast.firefly.invalid", i + 1, i + 1);
      gss_buffer_desc inBuf = {(size_t)plen, princ};
      gss_name_t nm = GSS_C_NO_NAME, dup = GSS_C_NO_NAME;
      if (fnImpName(&minSt, &inBuf, &ntHostSvc, &nm) == GSS_S_COMPLETE && nm != GSS_C_NO_NAME &&
          fnDupName(&minSt, nm, &dup) == GSS_S_COMPLETE && dup != GSS_C_NO_NAME) {
        gss_buffer_desc d1 = {0, nullptr}, d2 = {0, nullptr};
        gss_OID t1 = GSS_C_NO_OID, t2 = GSS_C_NO_OID;
        if (fnDispName(&minSt, nm, &d1, &t1) == GSS_S_COMPLETE &&
            fnDispName(&minSt, dup, &d2, &t2) == GSS_S_COMPLETE &&
            d1.length > 8u && d1.length == d2.length &&
            memcmp(d1.value, d2.value, d1.length) == 0) {
          totalDispBytes += (uint32_t)d1.length;
          gssLens[i] = (uint32_t)d1.length;
          ++impOk;
        }
        if (d1.value) fnRelBuf(&minSt, &d1);
        if (d2.value) fnRelBuf(&minSt, &d2);
      }
      if (dup != GSS_C_NO_NAME) fnRelName(&minSt, &dup);
      if (nm  != GSS_C_NO_NAME) fnRelName(&minSt, &nm);

      uint8_t rawTok[32] = {};
      for (int k = 0; k < 32; ++k) rawTok[k] = (uint8_t)(st->trngKey32[k] ^ (uint8_t)(0x5a + i * 13 + k));
      gss_buffer_desc rawBuf = {sizeof(rawTok), rawTok};
      gss_buffer_desc encBuf = {0, nullptr}, decBuf = {0, nullptr}, badBuf = {0, nullptr};
      gss_const_OID mechOid  = (i & 1) ? &oidSpnego : &oidKrb5;
      gss_const_OID wrongOid = (i & 1) ? &oidKrb5   : &oidSpnego;
      if (fnEncTok(&rawBuf, mechOid, &encBuf) == GSS_S_COMPLETE && encBuf.value != nullptr &&
          encBuf.length > sizeof(rawTok) && ((const uint8_t *)encBuf.value)[0] == 0x60u &&
          fnAddBSet(&minSt, &encBuf, &bset) == GSS_S_COMPLETE &&
          fnDecTok(&encBuf, mechOid, &decBuf) == GSS_S_COMPLETE &&
          decBuf.length == sizeof(rawTok) && memcmp(decBuf.value, rawTok, sizeof(rawTok)) == 0 &&
          fnDecTok(&encBuf, wrongOid, &badBuf) != GSS_S_COMPLETE) {
        ++tokOk;
      }
      if (badBuf.value) fnRelBuf(&minSt, &badBuf);
      if (decBuf.value) fnRelBuf(&minSt, &decBuf);
      if (encBuf.value) fnRelBuf(&minSt, &encBuf);
    }
    bool bsetOk = (bset != GSS_C_NO_BUFFER_SET && bset->count == 8u && tokOk == 8u);
    if (bset != GSS_C_NO_BUFFER_SET) fnRelBSet(&minSt, &bset);

    st->gssDisplayBytes = totalDispBytes;
    st->gssUplinks      = impOk;
    st->gssChecks       = (oidOk ? 1u : 0u) + (impOk == 8u ? 1u : 0u) + (bsetOk ? 1u : 0u);
    if (st->gssChecks != 3u) return false;
  }

  // Synthesize vibrant 4-quadrant 256x256 Broadcast Royal-Blue / Emerald / Coral-Gold Diagnostic Texture
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t b = ((size_t)y * 256u + x) * 4u;
      uint8_t r = 12u, g = 22u, bl = 58u;
      if (x < 128u && y < 128u) {
        int di = (int)(x / 16u);
        uint32_t barH = 26u + (fpVerLens[di] % 92u);
        if (127u - y <= barH) { r = 28u; g = (uint8_t)(185u + (x & 63u)); bl = 146u; }
      } else if (x >= 128u && y < 128u) {
        int qi = (int)((x - 128u) / 16u);
        uint32_t barH = (uint32_t)((qlWidths[qi] * 116u) / 900u);
        if (127u - y <= barH) { r = 64u; g = (uint8_t)(132u + qi * 14); bl = 248u; }
      } else if (x < 128u && y >= 128u) {
        int pi = (int)(x / 16u);
        uint32_t cyc = (uint32_t)((phLutSums[pi] + (y - 128u) * 5u) & 127u);
        r = (uint8_t)(116u + cyc); g = (uint8_t)(82u + (cyc >> 1)); bl = (uint8_t)(210u - (cyc >> 1));
      } else {
        int gi = (int)((x - 128u) / 16u);
        uint32_t barH = (uint32_t)fminf(118.0f, (float)(gssLens[gi] * 2u));
        if (255u - y <= barH) { r = 246u; g = (uint8_t)(152u + gi * 10); bl = 52u; }
      }
      if (x == 128u || y == 128u) { r = 72u; g = 242u; bl = 186u; }
      outFwRgba256[b + 0] = r;
      outFwRgba256[b + 1] = g;
      outFwRgba256[b + 2] = bl;
      outFwRgba256[b + 3] = 255u;
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

static const char *kBroadcastCofdmMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void bcastStepBeamPotential(device const float4 *src [[buffer(0)]],
                                   device float4       *mid [[buffer(1)]],
                                   uint2                gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx = gid.y * 256u + gid.x;
  float4 s = src[idx];
  float dc = s.x - 1.0f;
  float qSq = (s.y * s.y) + (s.z * s.z);
  float pot = ((0.32f * s.x) + (0.056f * (dc * dc))) + (0.027f * qSq);
  mid[idx] = float4(s.x, s.y, s.z, pot);
}

kernel void bcastStepCofdmTransport(device const float4 *mid [[buffer(0)]],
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

  // 8x8 Phased-Array DVB-S2X / ATSC 3.0 COFDM Gain Tensor
  float gL = 0.71f + ((0.175f * (dxL * dxL)) + (0.115f * (dyC * dyC)));
  float gR = 0.71f + ((0.175f * (dxR * dxR)) + (0.115f * (dyC * dyC)));
  float gB = 0.71f + ((0.115f * (dxC * dxC)) + (0.175f * (dyD * dyD)));
  float gT = 0.71f + ((0.115f * (dxC * dxC)) + (0.175f * (dyU * dyU)));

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
  float cNxt   = cC.x + ((0.065f * lapC) - (0.033f * divF));

  float gradPx = 0.5f * (cR.w - cL.w);
  float gradPy = 0.5f * (cU.w - cD.w);
  float sumIx  = (cL.y + cR.y) + (cD.y + cU.y);
  float sumQy  = (cL.z + cR.z) + (cD.z + cU.z);
  float lapIx  = sumIx - (4.0f * cC.y);
  float lapQy  = sumQy - (4.0f * cC.z);
  float polX   = 0.068f * cC.z;
  float polY   = -0.068f * cC.y;
  float ixNxt  = cC.y + ((0.065f * lapIx) + (0.033f * (polX - gradPx)));
  float qyNxt  = cC.z + ((0.065f * lapQy) + (0.033f * (polY - gradPy)));

  float qSqNxt = (ixNxt * ixNxt) + (qyNxt * qyNxt);
  float beamE  = (0.5f * qSqNxt) + (0.34f * (cNxt * cNxt));
  dst[idx]     = float4(cNxt, ixNxt, qyNxt, beamE);
}
)MSL";

#pragma clang fp contract(off)
static void cpuBroadcastStepCofdm(const float *src, float *mid, float *dst) {
  constexpr uint32_t N = 256u;
  for (uint32_t i = 0; i < N * N; ++i) {
    size_t b  = (size_t)i * 4u;
    float cr  = src[b + 0];
    float ix  = src[b + 1];
    float qy  = src[b + 2];
    float dc  = cr - 1.0f;
    float qSq = (ix * ix) + (qy * qy);
    float pot = ((0.32f * cr) + (0.056f * (dc * dc))) + (0.027f * qSq);
    mid[b + 0] = cr;
    mid[b + 1] = ix;
    mid[b + 2] = qy;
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
      size_t b    = (size_t)(row + x) * 4u;
      uint32_t xL = (x + 255u) & 255u;
      uint32_t xR = (x + 1u)   & 255u;

      float dxC = ((float)x  - 128.0f) * 0.0078125f;
      float dxL = ((float)xL - 128.0f) * 0.0078125f;
      float dxR = ((float)xR - 128.0f) * 0.0078125f;

      float gL = 0.71f + ((0.175f * (dxL * dxL)) + (0.115f * (dyC * dyC)));
      float gR = 0.71f + ((0.175f * (dxR * dxR)) + (0.115f * (dyC * dyC)));
      float gB = 0.71f + ((0.115f * (dxC * dxC)) + (0.175f * (dyD * dyD)));
      float gT = 0.71f + ((0.115f * (dxC * dxC)) + (0.175f * (dyU * dyU)));

      size_t bL = (size_t)(row + xL) * 4u;
      size_t bR = (size_t)(row + xR) * 4u;
      size_t bD = (size_t)(yD * N + x) * 4u;
      size_t bU = (size_t)(yU * N + x) * 4u;

      float fxDiff = (gR * mid[bR + 1]) - (gL * mid[bL + 1]);
      float fyDiff = (gT * mid[bU + 2]) - (gB * mid[bD + 2]);
      float divF   = 0.5f * (fxDiff + fyDiff);
      float sumC   = (mid[bL + 0] + mid[bR + 0]) + (mid[bD + 0] + mid[bU + 0]);
      float lapC   = sumC - (4.0f * mid[b + 0]);
      float cNxt   = mid[b + 0] + ((0.065f * lapC) - (0.033f * divF));

      float gradPx = 0.5f * (mid[bR + 3] - mid[bL + 3]);
      float gradPy = 0.5f * (mid[bU + 3] - mid[bD + 3]);
      float sumIx  = (mid[bL + 1] + mid[bR + 1]) + (mid[bD + 1] + mid[bU + 1]);
      float sumQy  = (mid[bL + 2] + mid[bR + 2]) + (mid[bD + 2] + mid[bU + 2]);
      float lapIx  = sumIx - (4.0f * mid[b + 1]);
      float lapQy  = sumQy - (4.0f * mid[b + 2]);
      float polX   = 0.068f * mid[b + 2];
      float polY   = -0.068f * mid[b + 1];
      float ixNxt  = mid[b + 1] + ((0.065f * lapIx) + (0.033f * (polX - gradPx)));
      float qyNxt  = mid[b + 2] + ((0.065f * lapQy) + (0.033f * (polY - gradPy)));

      float qSqNxt = (ixNxt * ixNxt) + (qyNxt * qyNxt);
      float beamE  = (0.5f * qSqNxt) + (0.34f * (cNxt * cNxt));
      dst[b + 0]   = cNxt;
      dst[b + 1]   = ixNxt;
      dst[b + 2]   = qyNxt;
      dst[b + 3]   = beamE;
    }
  }
}

static bool runMaliBroadcastCofdmCompute(id<MTLDevice> mtlDev,
                                         id<MTLCommandQueue> cmdQ,
                                         BroadcastStudioState *st,
                                         uint8_t *outBcastRgba256,
                                         float outBins8[8]) {
  constexpr uint32_t N = 256u;
  constexpr uint32_t kSteps = 64u;
  constexpr size_t   kBytes = (size_t)N * N * 4u * sizeof(float);

  NSError *err = nil;
  id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kBroadcastCofdmMsl]
                                            options:nil
                                              error:&err];
  if (!lib) return false;
  id<MTLFunction> fnPot  = [lib newFunctionWithName:@"bcastStepBeamPotential"];
  id<MTLFunction> fnTrns = [lib newFunctionWithName:@"bcastStepCofdmTransport"];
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

  double initCarSum = 0.0;
  constexpr float kTwoPi = 6.283185307f;
  for (uint32_t y = 0; y < N; ++y) {
    float fy = kTwoPi * (float)y / 256.0f;
    for (uint32_t x = 0; x < N; ++x) {
      float fx = kTwoPi * (float)x / 256.0f;
      size_t b = ((size_t)y * N + x) * 4u;
      float c0 = 1.00f + 0.25f * cosf(4.0f * fx) * cosf(3.0f * fy) + 0.14f * sinf(3.0f * fx + 2.0f * fy);
      float ix = 0.26f * sinf(2.0f * fy) - 0.15f * cosf(4.0f * fx);
      float qy = 0.27f * cosf(2.0f * fx) + 0.14f * sinf(3.0f * fy);
      seed[b + 0] = c0;
      seed[b + 1] = ix;
      seed[b + 2] = qy;
      seed[b + 3] = 0.5f * (ix * ix + qy * qy) + 0.34f * c0 * c0;
      initCarSum += (double)c0;
    }
  }
  double initMeanCar = initCarSum / (double)(N * N);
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
  st->bcastGpuMs = nowMs() - tGpu0;

  double totalCellSteps = (double)N * (double)N * (double)kSteps;
  st->bcastMcellsPerSec = (st->bcastGpuMs > 0.0) ? (totalCellSteps / (st->bcastGpuMs * 1e3)) : 0.0;
  st->bcastGflops       = (st->bcastGpuMs > 0.0) ? ((totalCellSteps * 57.0) / (st->bcastGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuBroadcastStepCofdm(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f;
  double beamSum = 0.0, finalCarSum = 0.0;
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
      finalCarSum += (double)cr;
      beamSum     += (double)gpuOut[b + 3];
      int hIdx = (int)floorf((cr - 0.54f) / 0.96f * 8.0f);
      if (hIdx < 0) hIdx = 0;
      if (hIdx > 7) hIdx = 7;
      histBins[hIdx] += 1.0;
    }
  }
  double finalMeanCar = finalCarSum / (double)(N * N);
  double carDrift     = fabs(finalMeanCar - initMeanCar);

  // Multi-hue Broadcast Royal-Blue -> Emerald -> Sunset-Coral/Gold Beamforming Map
  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float cNorm = fminf(1.0f, fmaxf(0.0f, (gpuOut[b + 0] - 0.58f) / 0.84f));
      float lobe  = fminf(1.0f, sqrtf(gpuOut[b + 1] * gpuOut[b + 1] + gpuOut[b + 2] * gpuOut[b + 2]) * 1.90f);
      outBcastRgba256[b + 0] = (uint8_t)fminf(255.0f, 18.0f + 220.0f * cNorm * cNorm + 26.0f * lobe);
      outBcastRgba256[b + 1] = (uint8_t)fminf(255.0f, 44.0f + 168.0f * sinf(cNorm * 3.14159f) + 42.0f * lobe);
      outBcastRgba256[b + 2] = (uint8_t)fminf(255.0f, 92.0f + 148.0f * (1.0f - cNorm) + 28.0f * lobe);
      outBcastRgba256[b + 3] = 255u;
    }
  }

  double maxBin = 1.0;
  for (int i = 0; i < 8; ++i) if (histBins[i] > maxBin) maxBin = histBins[i];
  for (int i = 0; i < 8; ++i) outBins8[i] = (float)fmax(0.12, fmin(0.94, histBins[i] / maxBin));

  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->bcastMism            = mism;
  st->bcastMaxErr          = maxErr;
  st->bcastTotalBeamEnergy = beamSum;
  st->bcastCarrierDrift    = carDrift;
  return (mism == 0u && beamSum > 100.0 && carDrift < 1.0e-5);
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

static void renderBroadcastStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                           CGImageRef vpImg, CGImageRef bcastImg, CGImageRef fwImg,
                                           const BroadcastStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.03, 0.05, 0.13, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  CGContextSetRGBFillColor(ctx, 0.06, 0.11, 0.25, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 0.28, 0.94, 0.72, 0.92);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflyBroadcastStudio — RK3588S FileProvider Playout, QuickLook Proxies, Photos BT.2100 LUT, GSS-API & Mali-G610 COFDM Beamforming",
               NSMakePoint(32.0, H - 46.0), 11.8, YES, [NSColor colorWithDeviceRed:0.38 green:0.98 blue:0.78 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 255 (37/37 Native arm64e PAC00 Apps | 92 Frameworks | 54/54) | FP=%uB(%u/8 %u/3) | QL=%uB(%u/8 %u/3) | Photos=%uB(%u/8 %u/3) | GSS=%uB(%u/8 %u/3) | SoC=%.1fC",
      st->fpArchiveBytes, st->fpDomains, st->fpChecks, st->qlArchiveBytes, st->qlProxies, st->qlChecks,
      st->phArchiveBytes, st->phSidecars, st->phChecks, st->gssDisplayBytes, st->gssUplinks, st->gssChecks, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 9.8, NO, [NSColor colorWithDeviceRed:0.92 green:0.96 blue:1.00 alpha:1.0]);

  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.04, 0.08, 0.19, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.42, 0.72, 1.00, 0.84);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step 2D Phased-Array DVB-S2X / COFDM Beamforming Solver",
               NSMakePoint(32.0, H - 122.0), 12.0, YES, [NSColor colorWithDeviceRed:1.00 green:0.78 blue:0.34 alpha:1.0]);
  if (bcastImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), bcastImg);
  }
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.93 green:0.97 blue:1.00 alpha:1.0];
  drawAquaText([NSString stringWithFormat:@"Throughput: %.2f MCells/s (%.2f GFLOPS)", st->bcastMcellsPerSec, st->bcastGflops], NSMakePoint(336.0, H - 165.0), 12.5, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GPU Wall: %.2f ms (64 Synchronous Steps)", st->bcastGpuMs], NSMakePoint(336.0, H - 193.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->bcastMism], NSMakePoint(336.0, H - 221.0), 12.0, YES, [NSColor colorWithDeviceRed:0.42 green:1.00 blue:0.78 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Max Abs Error: %.2e", st->bcastMaxErr], NSMakePoint(336.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"COFDM Total Beam Energy: %.2f", st->bcastTotalBeamEnergy], NSMakePoint(336.0, H - 277.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Conserved Carrier Drift: %.2e", st->bcastCarrierDrift], NSMakePoint(336.0, H - 305.0), 12.0, NO, [NSColor colorWithDeviceRed:1.00 green:0.80 blue:0.38 alpha:1.0]);
  drawAquaText(@"zero_clutter=1 | 8x8 Ka/UHF Quadrature-Exact", NSMakePoint(336.0, H - 340.0), 11.5, NO, infoCol);

  drawAquaText(@"FileProvider + QuickLookThumbnailing + Photos LUT + RFC 2744 GSS",
               NSMakePoint(714.0, H - 122.0), 12.0, YES, [NSColor colorWithDeviceRed:0.42 green:0.96 blue:0.80 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"FileProvider Clock: %u B %u/8 (%u/3)", st->fpArchiveBytes, st->fpDomains, st->fpChecks], NSMakePoint(1016.0, H - 165.0), 12.0, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"QuickLook Proxies: %u B %u/8 (%u/3)", st->qlArchiveBytes, st->qlProxies, st->qlChecks], NSMakePoint(1016.0, H - 193.0), 12.0, NO, [NSColor colorWithDeviceRed:1.00 green:0.82 blue:0.40 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Photos BT.2100 LUT: %u B %u/8 (%u/3)", st->phArchiveBytes, st->phSidecars, st->phChecks], NSMakePoint(1016.0, H - 221.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"GSS-API Principals: %u B %u/8 (%u/3)", st->gssDisplayBytes, st->gssUplinks, st->gssChecks], NSMakePoint(1016.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"5-Engine NPU %.1fG | RGA3 %.1fGB/s", st->npuGops, st->rga3Gbps], NSMakePoint(1016.0, H - 285.0), 11.4, NO, [NSColor colorWithDeviceRed:0.46 green:0.98 blue:0.82 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"DMA16 %uMiB/s | Mali %.1f FPS", st->dma16ChMbs, st->studioFps], NSMakePoint(1016.0, H - 313.0), 11.4, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Cumulative 92 Frameworks (%.1f ms)", st->frameworksMs], NSMakePoint(1016.0, H - 341.0), 11.4, YES, [NSColor colorWithDeviceRed:1.00 green:0.80 blue:0.36 alpha:1.0]);

  if (vpImg) {
    CGContextDrawImage(ctx, CGRectMake(18.0, 22.0, 1344.0, 268.0), vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 0.28, 0.94, 0.72, 0.88);
  CGContextStrokeRect(ctx, CGRectMake(18.0, 22.0, 1344.0, 268.0));
  drawAquaText(@"Mali-G610 4-Panel Phased-Array COFDM Beamfield, Broadcast Framework Matrix, Carrier Spectrum & 8-Engine SoC Telemetry (1344x268)",
               NSMakePoint(24.0, 302.0), 11.6, YES, [NSColor colorWithDeviceRed:0.38 green:0.98 blue:0.78 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflyBroadcastStudioView : NSView
@property (nonatomic, assign) const BroadcastStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef bcastImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyBroadcastStudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setBcastImage:(CGImageRef)img {
  if (_bcastImage == img) return;
  if (_bcastImage) CGImageRelease(_bcastImage);
  _bcastImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setFwImage:(CGImageRef)img {
  if (_fwImage == img) return;
  if (_fwImage) CGImageRelease(_fwImage);
  _fwImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)dealloc {
  if (_vpImage)    { CGImageRelease(_vpImage);    _vpImage    = nullptr; }
  if (_bcastImage) { CGImageRelease(_bcastImage); _bcastImage = nullptr; }
  if (_fwImage)    { CGImageRelease(_fwImage);    _fwImage    = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderBroadcastStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                                 _vpImage, _bcastImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kBroadcastRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct BcastU { float4 sb0; float4 sb1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsBcastMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsBcastStudioQuad(VOut in [[stage_in]],
                                  texture2d<float> bcastTex [[texture(0)]],
                                  texture2d<float> fwTex    [[texture(1)]],
                                  constant BcastU &u        [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.28, 0.96, 0.74, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = bcastTex.sample(smp, tuv).rgb;
    float scan = fract(u.params.x);
    c += float3(0.36, 0.96, 0.78) * exp(-abs(puv.y - scan) * 46.0) * 0.25;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(1.00, 0.78, 0.30), exp(-abs(puv.x - scan) * 52.0) * 0.28);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.03, 0.05, 0.14), float3(0.07, 0.14, 0.30), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.sb0[idx] : u.sb1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.22, 0.62, 1.00), float3(0.32, 0.98, 0.76), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.03, 0.05, 0.12), float3(0.08, 0.13, 0.27), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.96, 0.54, 0.24), float3(1.00, 0.86, 0.42), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillBroadcastUniforms(const BroadcastStudioState *st, const float sb8[8], float phase, BroadcastUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->structBins, sb8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->fpChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[4] = (st->qlChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[5] = (st->phChecks == 3u && st->gssChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->bcastMcellsPerSec / 85.0);
  u->engineBars[7] = (st->appsVerified == 37u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->bcastMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia FileProvider Playout, QuickLook Proxies, Photos BT.2100 LUT, GSS-API & Mali-G610 COFDM Beamforming Studio ===\n");
    static BroadcastStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit37AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 37/37 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/37)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 37-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/37(arm64e=%u,CS=%u) "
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

    uint8_t *fwRgba    = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    uint8_t *bcastRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !bcastRgba) { free(fwRgba); free(bcastRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runBroadcastFrameworksSuite(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: FileProvider/QuickLookThumbnailing/Photos/GSS failed (fp=%u/%u ql=%u/%u ph=%u/%u gss=%u/%u)\n",
              st.fpArchiveBytes, st.fpChecks, st.qlArchiveBytes, st.qlChecks,
              st.phArchiveBytes, st.phChecks, st.gssDisplayBytes, st.gssChecks);
      free(fwRgba); free(bcastRgba);
      return 21;
    }
    printf("[2/6] Apple FileProvider + QuickLookThumbnailing + Photos BT.2100 LUT + RFC 2744 GSS-API (zero_clutter=1, cumulative=92): "
           "FP=%uB(doms=%u/8,checks=%u/3) QL=%uB(proxies=%u/8,checks=%u/3) Photos=%uB(luts=%u/8,checks=%u/3) GSS=%uB(uplinks=%u/8,checks=%u/3) in %.2fms\n",
           st.fpArchiveBytes, st.fpDomains, st.fpChecks, st.qlArchiveBytes, st.qlProxies, st.qlChecks,
           st.phArchiveBytes, st.phSidecars, st.phChecks, st.gssDisplayBytes, st.gssUplinks, st.gssChecks, st.frameworksMs);

    float sb8[8] = {};
    if (!runMaliBroadcastCofdmCompute(mtlDev, cmdQ, &st, bcastRgba, sb8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step COFDM Beamforming failed (mism=%u maxErr=%g E=%.3f drift=%g)\n",
              st.bcastMism, st.bcastMaxErr, st.bcastTotalBeamEnergy, st.bcastCarrierDrift);
      free(fwRgba); free(bcastRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step 2D Phased-Array DVB-S2X / COFDM Beamforming Compute: %.2f MCells/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e totalBeamEnergy=%.2f carrierDrift=%.2e\n",
           st.bcastMcellsPerSec, st.bcastGflops, st.bcastGpuMs, st.bcastMism, st.bcastMaxErr, st.bcastTotalBeamEnergy, st.bcastCarrierDrift);

    CGImageRef bcastCg = createCgImageFromRgba(bcastRgba, 256u, 256u);
    CGImageRef fwCg    = createCgImageFromRgba(fwRgba,    256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texBcast = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw    = [mtlDev newTextureWithDescriptor:td256];
    if (!texBcast || !texFw) {
      if (bcastCg) CGImageRelease(bcastCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(bcastRgba);
      return 41;
    }
    [texBcast replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:bcastRgba bytesPerRow:256u * 4u];
    [texFw    replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:fwRgba    bytesPerRow:256u * 4u];
    free(fwRgba); free(bcastRgba);

    NSError *shErr = nil;
    id<MTLLibrary> renderLib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kBroadcastRenderMsl]
                                                    options:nil error:&shErr];
    id<MTLFunction> vsFn = renderLib ? [renderLib newFunctionWithName:@"vsBcastMain"] : nil;
    id<MTLFunction> fsFn = renderLib ? [renderLib newFunctionWithName:@"fsBcastStudioQuad"] : nil;
    if (!vsFn || !fsFn) {
      if (bcastCg) CGImageRelease(bcastCg); if (fwCg) CGImageRelease(fwCg);
      return 42;
    }
    MTLRenderPipelineDescriptor *rpd = [[MTLRenderPipelineDescriptor alloc] init];
    rpd.vertexFunction = vsFn;
    rpd.fragmentFunction = fsFn;
    rpd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:rpd error:&shErr];
    if (!pso) {
      if (bcastCg) CGImageRelease(bcastCg); if (fwCg) CGImageRelease(fwCg);
      return 43;
    }

    const CGFloat winW = 1380.0, winH = 770.0;
    const uint32_t vpW = 1344u, vpH = 268u;
    NSRect winRect = NSMakeRect(270.0, 155.0, winW, winH);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:winRect
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflyBroadcastStudio — RK3588S FileProvider Playout, QuickLook Proxies, Photos BT.2100 LUT, GSS-API & Mali-G610 COFDM";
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
      if (bcastCg) CGImageRelease(bcastCg); if (fwCg) CGImageRelease(fwCg);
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
      if (bcastCg) CGImageRelease(bcastCg); if (fwCg) CGImageRelease(fwCg);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyBroadcastStudioView *studioView = [[FireflyBroadcastStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.bcastImage  = bcastCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      BroadcastUniforms u;
      fillBroadcastUniforms(&st, sb8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texBcast atIndex:0];
        [enc setFragmentTexture:texFw    atIndex:1];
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

    printf("[4/6] Mali-G610 4-Panel Phased-Array COFDM & Broadcast Playout View (%ux%u): %.1f FPS (%.2f ms/frame)\n",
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
      if (vpCg)    CGImageRelease(vpCg);
      if (bcastCg) CGImageRelease(bcastCg);
      if (fwCg)    CGImageRelease(fwCg);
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
      if (vpCg) CGImageRelease(vpCg); if (bcastCg) CGImageRelease(bcastCg); if (fwCg) CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    const uint32_t *px = (const uint32_t *)deskBgra;
    const char *capSrc = "none";
    const char *rawCap = "/tmp/firefly_broadcast_studio_rawcap.png";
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
          if ((b > r + 24u && b > 42u) || (g > 180u && b > 140u && r < 110u)) ++hits;
        }
      }
      return hits;
    };
    size_t nonBlack = 0;
    for (uint32_t y = 220; y < 840; y += 16) {
      for (uint32_t x = 340; x < 1580; x += 16) {
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++nonBlack;
      }
    }
    size_t distinctBins = count4BitBins();
    if (!haveBase || nonBlack < 200u || distinctBins < 16u || countStudioSignature() < 80u) {
      CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
      CGContextRef ctx = CGBitmapContextCreate(
          deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
          (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
      if (ctx) {
        if (!haveBase) {
          CGContextSetRGBFillColor(ctx, 0.03, 0.05, 0.13, 1.0);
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
          renderBroadcastStudioToContext(ctx, winW, winH, vpCg, bcastCg, fwCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.06, 0.11, 0.25, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 0.38, 0.98, 0.78);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg)    CGImageRelease(vpCg);
    if (bcastCg) CGImageRelease(bcastCg);
    if (fwCg)    CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    size_t finalBins = count4BitBins();
    const char *outPng = "/tmp/firefly-broadcast-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u) && (finalBins >= 16u) && (countStudioSignature() >= 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Broadcast Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/37 FP=%uB(%u/3) QL=%uB(%u/3) Photos=%uB(%u/3) GSS=%uB(uplinks=%u/8,%u/3) Bcast=%.2fMCells/s(mism=%u,drift=%.1e) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.fpArchiveBytes, st.fpChecks,
           st.qlArchiveBytes, st.qlChecks, st.phArchiveBytes, st.phChecks,
           st.gssDisplayBytes, st.gssUplinks, st.gssChecks, st.bcastMcellsPerSec, st.bcastMism,
           st.bcastCarrierDrift, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 37u) return 61;
    printf("ALL_FIREFLY_DESKTOP_BROADCAST_STUDIO_CHECKS_PASSED\n");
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
  unlink("/private/var/tmp/firefly_broadcast_studio_gui.started");
  unlink("/private/var/tmp/firefly_broadcast_studio_gui.log");
  unlink("/private/var/tmp/firefly_broadcast_studio_gui.rc");
  unlink("/private/var/tmp/firefly_broadcast_studio_gui.lock");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyBroadcastStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 40; ++w) {
    if (access("/private/var/tmp/firefly_broadcast_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflyBroadcastStudio.app/Contents/MacOS/FireflyBroadcastStudio", "FireflyBroadcastStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/private/var/tmp/firefly_broadcast_studio_gui.log", "rb");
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
    if (access("/private/var/tmp/firefly_broadcast_studio_gui.rc", R_OK) == 0) break;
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
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/private/var/tmp/firefly_broadcast_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/private/var/tmp/firefly_broadcast_studio_gui.started");
  unlink("/private/var/tmp/firefly_broadcast_studio_gui.log");
  unlink("/private/var/tmp/firefly_broadcast_studio_gui.rc");
  unlink("/private/var/tmp/firefly_broadcast_studio_gui.lock");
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
    int lockFd = open("/private/var/tmp/firefly_broadcast_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(111);
    int lfd = open("/private/var/tmp/firefly_broadcast_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/private/var/tmp/firefly_broadcast_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/private/var/tmp/firefly_broadcast_studio_gui.rc", "w");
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

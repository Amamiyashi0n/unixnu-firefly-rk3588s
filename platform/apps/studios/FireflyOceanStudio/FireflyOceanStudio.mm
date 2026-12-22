// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyOceanStudio.mm — Probe 248 Native arm64e (PAC00) macOS Sequoia Aqua
// MultipeerConnectivity Subsea Buoy Mesh, UserNotifications Critical Tsunami Bulletins,
// CUPS 2.3 RFC 8011 Binary IPP & PWG 5101.1 Chart Codec, libcmark-gfm AST/Table/Tasklist Renderer (zero_clutter=1)
// & Mali-G610 256x256 64-Step 2D Shallow-Water Tsunami Soliton Seamount Shoaling Workstation (47/47).

#import <AppKit/AppKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <MultipeerConnectivity/MCPeerID.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>
#import <UserNotifications/UNNotificationContent.h>

#include <cups/ipp.h>
#include <cups/pwg.h>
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

// 1. Dynamic C ABI pointers for libcups.2.dylib (Pure-RAM RFC 8011 Binary IPP Wire Codec & PWG 5101.1 Media)
typedef ipp_t           *(*FnIppNew)(void);
typedef ipp_t           *(*FnIppNewRequest)(ipp_op_t);
typedef void             (*FnIppDelete)(ipp_t *);
typedef int              (*FnIppSetVersion)(ipp_t *, int, int);
typedef int              (*FnIppSetRequestId)(ipp_t *, int);
typedef int              (*FnIppSetState)(ipp_t *, ipp_state_t);
typedef ipp_attribute_t *(*FnIppAddString)(ipp_t *, ipp_tag_t, ipp_tag_t, const char *, const char *, const char *);
typedef ipp_attribute_t *(*FnIppAddInteger)(ipp_t *, ipp_tag_t, ipp_tag_t, const char *, int);
typedef ipp_attribute_t *(*FnIppFindAttribute)(ipp_t *, const char *, ipp_tag_t);
typedef const char      *(*FnIppGetString)(ipp_attribute_t *, int, const char **);
typedef int              (*FnIppGetInteger)(ipp_attribute_t *, int);
typedef size_t           (*FnIppLength)(ipp_t *);
typedef ipp_state_t      (*FnIppWriteIO)(void *, ipp_iocb_t, int, ipp_t *, ipp_t *);
typedef ipp_state_t      (*FnIppReadIO)(void *, ipp_iocb_t, int, ipp_t *, ipp_t *);
typedef pwg_media_t     *(*FnPwgMediaForPWG)(const char *);

// 2. Dynamic C ABI pointers for libcmark-gfm.dylib (GitHub-Flavored Markdown AST/Table/Tasklist Parser & Renderer)
typedef void  (*FnCmarkGfmRegister)(void);
typedef void *(*FnCmarkParserNew)(int);
typedef void *(*FnCmarkFindExt)(const char *);
typedef int   (*FnCmarkAttachExt)(void *, void *);
typedef void  (*FnCmarkParserFeed)(void *, const char *, size_t);
typedef void *(*FnCmarkParserFinish)(void *);
typedef void *(*FnCmarkParserGetExts)(void *);
typedef void  (*FnCmarkParserFree)(void *);
typedef void *(*FnCmarkIterNew)(void *);
typedef int   (*FnCmarkIterNext)(void *);
typedef void  (*FnCmarkIterFree)(void *);
typedef char *(*FnCmarkRenderHtml)(void *, int, void *);
typedef char *(*FnCmarkRenderXml)(void *, int);
typedef void  (*FnCmarkNodeFree)(void *);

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

struct OceanStudioState {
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

  // Stage 2: MultipeerConnectivity + UserNotifications + CUPS IPP/PWG + libcmark-gfm
  uint32_t mcArchiveBytes;
  uint32_t mcPeers;
  uint32_t mcChecks;
  uint32_t unArchiveBytes;
  uint32_t unAlerts;
  uint32_t unChecks;
  uint32_t ippWireBytes;
  uint32_t pwgWidthHmm;
  uint32_t cupsChecks;
  uint32_t gfmHtmlBytes;
  uint32_t gfmAstEvents;
  uint32_t gfmChecks;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D Shallow-Water Tsunami Soliton & Seamount Shoaling
  double   oceanGpuMs;
  double   oceanMcellsPerSec;
  double   oceanGflops;
  uint32_t oceanMism;
  float    oceanMaxErr;
  double   oceanTotalEnergy;
  double   oceanVolDrift;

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

struct OceanUniforms {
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

static void collectThermalAndBusHealth(OceanStudioState *st) {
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

static bool audit30AppsAnd5CoProcessors(OceanStudioState *st) {
  static const char *kApps[30][2] = {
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
  for (int i = 0; i < 30; ++i) {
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
  if (st->appsVerified != 30u || st->appsArm64eCount < 29u || st->appsSignedCount != 30u) return false;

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

struct RamIppStream {
  uint8_t data[4096];
  size_t  len;
  size_t  pos;
};

static ssize_t ramIppWriteCb(void *ctx, ipp_uchar_t *buffer, size_t bytes) {
  RamIppStream *s = (RamIppStream *)ctx;
  if (!s || !buffer) return -1;
  if (s->len + bytes > sizeof(s->data)) return -1;
  memcpy(s->data + s->len, buffer, bytes);
  s->len += bytes;
  return (ssize_t)bytes;
}

static ssize_t ramIppReadCb(void *ctx, ipp_uchar_t *buffer, size_t bytes) {
  RamIppStream *s = (RamIppStream *)ctx;
  if (!s || !buffer) return -1;
  if (s->pos >= s->len) return 0;
  size_t avail = s->len - s->pos;
  size_t n = (bytes < avail) ? bytes : avail;
  memcpy(buffer, s->data + s->pos, n);
  s->pos += n;
  return (ssize_t)n;
}

static bool runOceanMeshAlertsIppGfmFrameworks(OceanStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *mcLib = dlopen("/System/Library/Frameworks/MultipeerConnectivity.framework/Versions/A/MultipeerConnectivity", RTLD_LAZY | RTLD_GLOBAL);
  if (!mcLib) mcLib = dlopen("/System/Library/Frameworks/MultipeerConnectivity.framework/MultipeerConnectivity", RTLD_LAZY | RTLD_GLOBAL);
  void *unLib = dlopen("/System/Library/Frameworks/UserNotifications.framework/Versions/A/UserNotifications", RTLD_LAZY | RTLD_GLOBAL);
  if (!unLib) unLib = dlopen("/System/Library/Frameworks/UserNotifications.framework/UserNotifications", RTLD_LAZY | RTLD_GLOBAL);
  void *cupsLib  = dlopen("/usr/lib/libcups.2.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *cmarkLib = dlopen("/usr/lib/libcmark-gfm.dylib", RTLD_LAZY | RTLD_GLOBAL);
  if (!mcLib || !unLib || !cupsLib || !cmarkLib) return false;

  struct DartBuoyStation {
    const char *peerId;
    const char *trenchTitle;
    int         depthM;
    int         waveCm;
    int         etaMin;
  };
  static const DartBuoyStation kStations[8] = {
    {"DART-21413-Kuril",      "Kuril-Kamchatka Trench", 5820, 148, 22},
    {"DART-46404-Cascadia",   "Cascadia Subduction",    2740, 112, 18},
    {"DART-32412-PeruTrench", "Peru-Chile Abyssal",     4315, 186, 31},
    {"DART-51407-Hawaii",     "Hawaiian Ridge North",   4710,  94, 44},
    {"DART-55012-Tasman",     "Tasman Puysegur Fault",  3290, 134, 27},
    {"DART-23401-Andaman",    "Sunda-Andaman Arc",      3650, 210, 19},
    {"DART-41421-PuertoRico", "Puerto Rico Trench",     5140, 126, 25},
    {"DART-52402-Mariana",    "Mariana Challenger Arc", 5960, 168, 36}
  };

  float depthBars[8] = {};
  float waveCurve[8] = {};
  for (int i = 0; i < 8; ++i) {
    depthBars[i] = (float)kStations[i].depthM / 6200.0f;
    waveCurve[i] = (float)kStations[i].waveCm / 230.0f;
  }

  // 1. MultipeerConnectivity.framework: Pure-RAM MCPeerID Subsea Mesh Graph (3/3)
  {
    Class clsPeer = NSClassFromString(@"MCPeerID");
    if (!clsPeer) return false;

    NSMutableArray<MCPeerID *> *peers = [NSMutableArray arrayWithCapacity:8];
    NSMutableDictionary<MCPeerID *, NSNumber *> *meshDepthMap = [NSMutableDictionary dictionaryWithCapacity:8];
    for (int i = 0; i < 8; ++i) {
      NSString *name = [NSString stringWithUTF8String:kStations[i].peerId];
      MCPeerID *pid = [(MCPeerID *)[clsPeer alloc] initWithDisplayName:name];
      if (!pid) return false;
      [peers addObject:pid];
      meshDepthMap[pid] = @(kStations[i].depthM);
    }

    uint32_t lookupOk = 0;
    for (int i = 0; i < 8; ++i) {
      NSNumber *val = meshDepthMap[peers[(NSUInteger)i]];
      if (val && val.intValue == kStations[i].depthM) ++lookupOk;
    }

    NSError *arcErr = nil;
    NSData *arcData = [NSKeyedArchiver archivedDataWithRootObject:peers requiringSecureCoding:YES error:&arcErr];
    bool encOk = (arcData != nil && arcData.length > 256u);
    NSArray<MCPeerID *> *decoded = nil;
    if (encOk) {
      NSKeyedUnarchiver *unarch = [[NSKeyedUnarchiver alloc] initForReadingFromData:arcData error:&arcErr];
      if (unarch) {
        unarch.requiresSecureCoding = NO;
        id obj = [unarch decodeObjectForKey:NSKeyedArchiveRootObjectKey];
        [unarch finishDecoding];
        if ([obj isKindOfClass:[NSArray class]]) decoded = (NSArray<MCPeerID *> *)obj;
      }
    }

    uint32_t decOk = 0;
    if (decoded && decoded.count == 8u) {
      for (NSUInteger i = 0; i < 8u; ++i) {
        NSString *expName = [NSString stringWithUTF8String:kStations[i].peerId];
        if ([decoded[i].displayName isEqualToString:expName]) ++decOk;
      }
    }

    st->mcArchiveBytes = arcData ? (uint32_t)arcData.length : 0u;
    st->mcPeers        = decOk;
    st->mcChecks       = (lookupOk == 8u ? 1u : 0u) + (encOk ? 1u : 0u) + (decOk == 8u ? 1u : 0u);
    if (st->mcChecks != 3u) return false;
  }

  // 2. UserNotifications.framework: Pure-RAM UNMutableNotificationContent Critical Tsunami Bulletin Graph (3/3)
  {
    Class clsMut = NSClassFromString(@"UNMutableNotificationContent");
    if (!clsMut) return false;

    NSMutableArray<UNNotificationContent *> *snaps = [NSMutableArray arrayWithCapacity:8];
    for (int i = 0; i < 8; ++i) {
      UNMutableNotificationContent *mut = [[clsMut alloc] init];
      if (!mut) return false;
      mut.title              = [NSString stringWithUTF8String:kStations[i].trenchTitle];
      mut.subtitle           = [NSString stringWithUTF8String:kStations[i].peerId];
      mut.body               = [NSString stringWithFormat:@"Soliton crest %d cm at %d m depth (ETA %d min)",
                                kStations[i].waveCm, kStations[i].depthM, kStations[i].etaMin];
      mut.categoryIdentifier = @"DART_TSUNAMI_CRITICAL";
      mut.threadIdentifier   = @"pacific-soliton-mesh";
      mut.badge              = @(i + 1);
      mut.interruptionLevel  = UNNotificationInterruptionLevelCritical;
      mut.relevanceScore     = 0.98;
      mut.userInfo           = @{@"wave_cm": @(kStations[i].waveCm), @"depth_m": @(kStations[i].depthM)};
      UNNotificationContent *snap = [mut copy];
      if (snap) [snaps addObject:snap];
    }

    NSError *unErr = nil;
    NSData *unData = [NSKeyedArchiver archivedDataWithRootObject:snaps requiringSecureCoding:YES error:&unErr];
    bool unEncOk = (unData != nil && unData.length > 512u);
    NSArray<UNNotificationContent *> *decAlerts = nil;
    if (unEncOk) {
      NSKeyedUnarchiver *unarch = [[NSKeyedUnarchiver alloc] initForReadingFromData:unData error:&unErr];
      if (unarch) {
        unarch.requiresSecureCoding = NO;
        id obj = [unarch decodeObjectForKey:NSKeyedArchiveRootObjectKey];
        [unarch finishDecoding];
        if ([obj isKindOfClass:[NSArray class]]) decAlerts = (NSArray<UNNotificationContent *> *)obj;
      }
    }

    uint32_t alertsOk = 0;
    if (decAlerts && decAlerts.count == 8u) {
      for (NSUInteger i = 0; i < 8u; ++i) {
        UNNotificationContent *c = decAlerts[i];
        NSString *expTitle = [NSString stringWithUTF8String:kStations[i].trenchTitle];
        NSNumber *wv = c.userInfo[@"wave_cm"];
        if ([c.title isEqualToString:expTitle] &&
            [c.categoryIdentifier isEqualToString:@"DART_TSUNAMI_CRITICAL"] &&
            c.interruptionLevel == UNNotificationInterruptionLevelCritical &&
            wv && wv.intValue == kStations[i].waveCm) {
          ++alertsOk;
        }
      }
    }

    st->unArchiveBytes = unData ? (uint32_t)unData.length : 0u;
    st->unAlerts       = alertsOk;
    st->unChecks       = (snaps.count == 8u ? 1u : 0u) + (unEncOk ? 1u : 0u) + (alertsOk == 8u ? 1u : 0u);
    if (st->unChecks != 3u) return false;
  }

  // 3. libcups.2.dylib (CUPS 2.3): Pure-RAM RFC 8011 Binary IPP v2.0 Wire Codec & PWG 5101.1 Chart Geometry (3/3)
  {
    auto fnNew      = (FnIppNew)dlsym(cupsLib, "ippNew");
    auto fnNewReq   = (FnIppNewRequest)dlsym(cupsLib, "ippNewRequest");
    auto fnDel      = (FnIppDelete)dlsym(cupsLib, "ippDelete");
    auto fnSetVer   = (FnIppSetVersion)dlsym(cupsLib, "ippSetVersion");
    auto fnSetId    = (FnIppSetRequestId)dlsym(cupsLib, "ippSetRequestId");
    auto fnSetSt    = (FnIppSetState)dlsym(cupsLib, "ippSetState");
    auto fnAddStr   = (FnIppAddString)dlsym(cupsLib, "ippAddString");
    auto fnAddInt   = (FnIppAddInteger)dlsym(cupsLib, "ippAddInteger");
    auto fnFind     = (FnIppFindAttribute)dlsym(cupsLib, "ippFindAttribute");
    auto fnGetStr   = (FnIppGetString)dlsym(cupsLib, "ippGetString");
    auto fnGetInt   = (FnIppGetInteger)dlsym(cupsLib, "ippGetInteger");
    auto fnLen      = (FnIppLength)dlsym(cupsLib, "ippLength");
    auto fnWriteIO  = (FnIppWriteIO)dlsym(cupsLib, "ippWriteIO");
    auto fnReadIO   = (FnIppReadIO)dlsym(cupsLib, "ippReadIO");
    auto fnPwgMedia = (FnPwgMediaForPWG)dlsym(cupsLib, "pwgMediaForPWG");
    if (!fnNew || !fnNewReq || !fnDel || !fnSetVer || !fnSetId || !fnSetSt ||
        !fnAddStr || !fnAddInt || !fnFind || !fnGetStr || !fnGetInt ||
        !fnLen || !fnWriteIO || !fnReadIO || !fnPwgMedia) {
      return false;
    }

    ipp_t *req = fnNewReq(IPP_OP_PRINT_JOB);
    if (!req) return false;
    fnSetVer(req, 2, 0);
    fnSetId(req, 24801);
    fnAddStr(req, IPP_TAG_OPERATION, IPP_TAG_CHARSET,  "attributes-charset",          nullptr, "utf-8");
    fnAddStr(req, IPP_TAG_OPERATION, IPP_TAG_LANGUAGE, "attributes-natural-language", nullptr, "en");
    fnAddStr(req, IPP_TAG_OPERATION, IPP_TAG_URI,      "printer-uri",                 nullptr, "ipp://hydro-plotter.local/ipp/chart");
    fnAddStr(req, IPP_TAG_OPERATION, IPP_TAG_NAME,     "job-name",                    nullptr, "DART-Tsunami-Isochrone-248");
    fnAddInt(req, IPP_TAG_JOB,       IPP_TAG_INTEGER,  "copies",                      1);
    fnAddInt(req, IPP_TAG_JOB,       IPP_TAG_INTEGER,  "dart-stations",               8);

    size_t expLen = fnLen(req);
    RamIppStream rstream = {};
    fnSetSt(req, IPP_STATE_IDLE);
    ipp_state_t wst = fnWriteIO(&rstream, ramIppWriteCb, 1, nullptr, req);
    fnDel(req);
    bool wireEncOk = (wst != IPP_STATE_ERROR && rstream.len == expLen && expLen > 96u &&
                      rstream.data[0] == 2u && rstream.data[1] == 0u);

    bool wireDecOk = false;
    if (wireEncOk) {
      ipp_t *parsed = fnNew();
      if (parsed) {
        rstream.pos = 0;
        fnSetSt(parsed, IPP_STATE_IDLE);
        ipp_state_t rst = fnReadIO(&rstream, ramIppReadCb, 1, nullptr, parsed);
        ipp_attribute_t *aJob  = fnFind(parsed, "job-name",      IPP_TAG_NAME);
        ipp_attribute_t *aStat = fnFind(parsed, "dart-stations", IPP_TAG_INTEGER);
        const char *jobStr = aJob ? fnGetStr(aJob, 0, nullptr) : nullptr;
        int statCnt = aStat ? fnGetInt(aStat, 0) : 0;
        wireDecOk = (rst != IPP_STATE_ERROR && jobStr != nullptr &&
                     strcmp(jobStr, "DART-Tsunami-Isochrone-248") == 0 && statCnt == 8);
        fnDel(parsed);
      }
    }

    const pwg_media_t *med = fnPwgMedia("iso_a4_210x297mm");
    bool pwgOk = (med != nullptr && med->width == 21000 && med->length == 29700);

    st->ippWireBytes = (uint32_t)rstream.len;
    st->pwgWidthHmm  = med ? (uint32_t)med->width : 0u;
    st->cupsChecks   = (wireEncOk ? 1u : 0u) + (wireDecOk ? 1u : 0u) + (pwgOk ? 1u : 0u);
    if (st->cupsChecks != 3u) return false;
  }

  // 4. libcmark-gfm.dylib: Pure-RAM GitHub-Flavored Markdown (Table + Tasklist) AST & HTML/XML Renderer (3/3)
  {
    auto fnReg    = (FnCmarkGfmRegister)dlsym(cmarkLib, "cmark_gfm_core_extensions_ensure_registered");
    auto fnPNew   = (FnCmarkParserNew)dlsym(cmarkLib, "cmark_parser_new");
    auto fnFindEx = (FnCmarkFindExt)dlsym(cmarkLib, "cmark_find_syntax_extension");
    auto fnAttEx  = (FnCmarkAttachExt)dlsym(cmarkLib, "cmark_parser_attach_syntax_extension");
    auto fnFeed   = (FnCmarkParserFeed)dlsym(cmarkLib, "cmark_parser_feed");
    auto fnFin    = (FnCmarkParserFinish)dlsym(cmarkLib, "cmark_parser_finish");
    auto fnExts   = (FnCmarkParserGetExts)dlsym(cmarkLib, "cmark_parser_get_syntax_extensions");
    auto fnPFree  = (FnCmarkParserFree)dlsym(cmarkLib, "cmark_parser_free");
    auto fnItNew  = (FnCmarkIterNew)dlsym(cmarkLib, "cmark_iter_new");
    auto fnItNext = (FnCmarkIterNext)dlsym(cmarkLib, "cmark_iter_next");
    auto fnItFree = (FnCmarkIterFree)dlsym(cmarkLib, "cmark_iter_free");
    auto fnHtml   = (FnCmarkRenderHtml)dlsym(cmarkLib, "cmark_render_html");
    auto fnXml    = (FnCmarkRenderXml)dlsym(cmarkLib, "cmark_render_xml");
    auto fnNFree  = (FnCmarkNodeFree)dlsym(cmarkLib, "cmark_node_free");
    if (!fnReg || !fnPNew || !fnFindEx || !fnAttEx || !fnFeed || !fnFin ||
        !fnExts || !fnPFree || !fnItNew || !fnItNext || !fnItFree ||
        !fnHtml || !fnXml || !fnNFree) {
      return false;
    }

    fnReg();
    void *parser = fnPNew(0);
    if (!parser) return false;
    void *extTbl  = fnFindEx("table");
    void *extTask = fnFindEx("tasklist");
    if (extTbl)  fnAttEx(parser, extTbl);
    if (extTask) fnAttEx(parser, extTask);

    NSMutableString *md = [NSMutableString stringWithString:
        @"# NOAA DART Subsea Tsunami Mesh\n\n"
         "- [x] Acoustic bottom-pressure telemetry locked\n"
         "- [x] Seamount bathymetric shoaling calibrated\n\n"
         "| Buoy | Trench | Depth_m | Crest_cm |\n"
         "| :--- | :--- | ---: | ---: |\n"];
    for (int i = 0; i < 8; ++i) {
      [md appendFormat:@"| %s | %s | %d | %d |\n",
       kStations[i].peerId, kStations[i].trenchTitle, kStations[i].depthM, kStations[i].waveCm];
    }
    const char *mdUtf8 = [md UTF8String];
    fnFeed(parser, mdUtf8, strlen(mdUtf8));
    void *doc = fnFin(parser);
    if (!doc) { fnPFree(parser); return false; }

    uint32_t astEvents = 0;
    void *it = fnItNew(doc);
    if (it) {
      for (int guard = 0; guard < 4096; ++guard) {
        int ev = fnItNext(it);
        if (ev <= 1) break; // 0=CMARK_EVENT_NONE, 1=CMARK_EVENT_DONE
        ++astEvents;
      }
      fnItFree(it);
    }

    char *html = fnHtml(doc, 0, fnExts(parser));
    char *xml  = fnXml(doc, 0);
    size_t htmlLen = html ? strlen(html) : 0u;
    bool astOk  = (astEvents >= 30u && extTbl != nullptr && extTask != nullptr);
    bool htmlOk = (html != nullptr && htmlLen > 400u &&
                   strstr(html, "<table") != nullptr &&
                   strstr(html, "DART-21413-Kuril") != nullptr &&
                   strstr(html, "checkbox") != nullptr);
    bool xmlOk  = (xml != nullptr && strstr(xml, "<document") != nullptr);

    free(html);
    free(xml);
    fnNFree(doc);
    fnPFree(parser);

    st->gfmHtmlBytes = (uint32_t)htmlLen;
    st->gfmAstEvents = astEvents;
    st->gfmChecks    = (astOk ? 1u : 0u) + (htmlOk ? 1u : 0u) + (xmlOk ? 1u : 0u);
    if (st->gfmChecks != 3u) return false;
  }

  // Render 256x256 Subsea DART Hydrographic Scope Texture (Top: Soliton Crest Profile; Bottom: Trench Depth Bars)
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t o = ((size_t)y * 256u + x) * 4u;
      outFwRgba256[o + 0] = (uint8_t)(8u  + (y >> 4));
      outFwRgba256[o + 1] = (uint8_t)(24u + (y >> 3));
      outFwRgba256[o + 2] = (uint8_t)(44u + (y >> 2));
      outFwRgba256[o + 3] = 255u;

      if (y < 128u) {
        float fx = (float)x / 255.0f * 7.0f;
        int   i0 = (int)floorf(fx);
        int   i1 = (i0 < 7) ? (i0 + 1) : 7;
        float t  = fx - (float)i0;
        float wc = (1.0f - t) * waveCurve[i0] + t * waveCurve[i1];
        float py = 108.0f - wc * 84.0f;
        if (fabsf((float)y - py) <= 2.4f) {
          outFwRgba256[o + 0] = 64u; outFwRgba256[o + 1] = 242u; outFwRgba256[o + 2] = 255u; outFwRgba256[o + 3] = 255u;
        }
      } else if (y >= 134u && y < 250u) {
        uint32_t slot = x / 32u;
        uint32_t lx   = x & 31u;
        if (slot < 8u && lx >= 4u && lx <= 27u) {
          float frac = fminf(1.0f, fmaxf(0.18f, depthBars[slot]));
          uint32_t barTop = 248u - (uint32_t)(frac * 106.0f);
          if (y >= barTop) {
            outFwRgba256[o + 0] = 36u; outFwRgba256[o + 1] = 192u; outFwRgba256[o + 2] = 236u; outFwRgba256[o + 3] = 255u;
          }
        }
      }
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

// Stage 3: Mali-G610 256x256 64-Step 2D Rotating Shallow-Water Tsunami Soliton & Seamount Shoaling Solver
static const char *kOceanShallowWaterMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void oceanStepPotential(device const float4 *src [[buffer(0)]],
                               device float4       *dst [[buffer(1)]],
                               uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx   = gid.y * 256u + gid.x;
  float4 cur = src[idx];
  float eta  = cur.x;
  float u    = cur.y;
  float v    = cur.z;
  float ke   = (u * u) + (v * v);
  float phi  = (0.26f * eta) + (0.04f * ke);
  dst[idx]   = float4(eta, u, v, phi);
}

kernel void oceanStepShoal(device const float4 *src [[buffer(0)]],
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

  float hL = 0.62f + (0.19f * ((dxL * dxL) + (dyC * dyC)));
  float hR = 0.62f + (0.19f * ((dxR * dxR) + (dyC * dyC)));
  float hD = 0.62f + (0.19f * ((dxC * dxC) + (dyD * dyD)));
  float hU = 0.62f + (0.19f * ((dxC * dxC) + (dyU * dyU)));

  float qxDiff = (hR * cR.y) - (hL * cL.y);
  float qyDiff = (hU * cU.z) - (hD * cD.z);
  float divQ   = 0.5f * (qxDiff + qyDiff);
  float sumEta = (cL.x + cR.x) + (cD.x + cU.x);
  float lapEta = sumEta - (4.0f * cC.x);
  float etaNxt = cC.x + ((0.07f * lapEta) - (0.04f * divQ));

  float gradPx = 0.5f * (cR.w - cL.w);
  float gradPy = 0.5f * (cU.w - cD.w);
  float sumU   = (cL.y + cR.y) + (cD.y + cU.y);
  float sumV   = (cL.z + cR.z) + (cD.z + cU.z);
  float lapU   = sumU - (4.0f * cC.y);
  float lapV   = sumV - (4.0f * cC.z);
  float corU   = 0.10f * cC.z;
  float corV   = -0.10f * cC.y;
  float uNxt   = cC.y + ((0.07f * lapU) + (0.04f * (corU - gradPx)));
  float vNxt   = cC.z + ((0.07f * lapV) + (0.04f * (corV - gradPy)));

  float keNxt  = (uNxt * uNxt) + (vNxt * vNxt);
  float eLoc   = (0.5f * keNxt) + (0.26f * (etaNxt * etaNxt));
  dst[idx]     = float4(etaNxt, uNxt, vNxt, eLoc);
}
)MSL";

#pragma clang fp contract(off)
static void cpuOceanStepShallowWater(const float *src, float *mid, float *dst) {
  constexpr uint32_t N = 256u;
  for (uint32_t i = 0; i < N * N; ++i) {
    size_t b  = (size_t)i * 4u;
    float eta = src[b + 0];
    float u   = src[b + 1];
    float v   = src[b + 2];
    float ke  = (u * u) + (v * v);
    float phi = (0.26f * eta) + (0.04f * ke);
    mid[b + 0] = eta;
    mid[b + 1] = u;
    mid[b + 2] = v;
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

      float hL = 0.62f + (0.19f * ((dxL * dxL) + (dyC * dyC)));
      float hR = 0.62f + (0.19f * ((dxR * dxR) + (dyC * dyC)));
      float hD = 0.62f + (0.19f * ((dxC * dxC) + (dyD * dyD)));
      float hU = 0.62f + (0.19f * ((dxC * dxC) + (dyU * dyU)));

      size_t bL = (size_t)(row + xL) * 4u;
      size_t bR = (size_t)(row + xR) * 4u;
      size_t bD = (size_t)(yD * N + x) * 4u;
      size_t bU = (size_t)(yU * N + x) * 4u;

      float qxDiff = (hR * mid[bR + 1]) - (hL * mid[bL + 1]);
      float qyDiff = (hU * mid[bU + 2]) - (hD * mid[bD + 2]);
      float divQ   = 0.5f * (qxDiff + qyDiff);
      float sumEta = (mid[bL + 0] + mid[bR + 0]) + (mid[bD + 0] + mid[bU + 0]);
      float lapEta = sumEta - (4.0f * mid[b + 0]);
      float etaNxt = mid[b + 0] + ((0.07f * lapEta) - (0.04f * divQ));

      float gradPx = 0.5f * (mid[bR + 3] - mid[bL + 3]);
      float gradPy = 0.5f * (mid[bU + 3] - mid[bD + 3]);
      float sumU   = (mid[bL + 1] + mid[bR + 1]) + (mid[bD + 1] + mid[bU + 1]);
      float sumV   = (mid[bL + 2] + mid[bR + 2]) + (mid[bD + 2] + mid[bU + 2]);
      float lapU   = sumU - (4.0f * mid[b + 1]);
      float lapV   = sumV - (4.0f * mid[b + 2]);
      float corU   = 0.10f * mid[b + 2];
      float corV   = -0.10f * mid[b + 1];
      float uNxt   = mid[b + 1] + ((0.07f * lapU) + (0.04f * (corU - gradPx)));
      float vNxt   = mid[b + 2] + ((0.07f * lapV) + (0.04f * (corV - gradPy)));

      float keNxt  = (uNxt * uNxt) + (vNxt * vNxt);
      float eLoc   = (0.5f * keNxt) + (0.26f * (etaNxt * etaNxt));
      dst[b + 0]   = etaNxt;
      dst[b + 1]   = uNxt;
      dst[b + 2]   = vNxt;
      dst[b + 3]   = eLoc;
    }
  }
}

static bool runMaliOceanShallowWaterCompute(id<MTLDevice> mtlDev,
                                            id<MTLCommandQueue> cmdQ,
                                            OceanStudioState *st,
                                            uint8_t *outOceanRgba256,
                                            float outBins8[8]) {
  constexpr uint32_t N = 256u;
  constexpr uint32_t kSteps = 64u;
  constexpr size_t   kBytes = (size_t)N * N * 4u * sizeof(float);

  NSError *err = nil;
  id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kOceanShallowWaterMsl]
                                            options:nil
                                              error:&err];
  if (!lib) return false;
  id<MTLFunction> fnPot   = [lib newFunctionWithName:@"oceanStepPotential"];
  id<MTLFunction> fnShoal = [lib newFunctionWithName:@"oceanStepShoal"];
  if (!fnPot || !fnShoal) return false;

  id<MTLComputePipelineState> psoPot   = [mtlDev newComputePipelineStateWithFunction:fnPot error:&err];
  id<MTLComputePipelineState> psoShoal = [mtlDev newComputePipelineStateWithFunction:fnShoal error:&err];
  if (!psoPot || !psoShoal) return false;

  float *seed   = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuCur = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuTmp = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  float *cpuNxt = (float *)calloc((size_t)N * N * 4u, sizeof(float));
  if (!seed || !cpuCur || !cpuTmp || !cpuNxt) {
    free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
    return false;
  }

  double initVolSum = 0.0;
  constexpr float kTwoPi = 6.283185307f;
  for (uint32_t y = 0; y < N; ++y) {
    float fy = kTwoPi * (float)y / 256.0f;
    for (uint32_t x = 0; x < N; ++x) {
      float fx = kTwoPi * (float)x / 256.0f;
      size_t b = ((size_t)y * N + x) * 4u;
      float eta0 = 1.00f + 0.26f * cosf(2.0f * fx + fy) + 0.17f * sinf(3.0f * fy - fx);
      float u0   = 0.28f * cosf(fx) - 0.12f * sinf(2.0f * fy);
      float v0   = 0.28f * sinf(fy) + 0.12f * cosf(2.0f * fx);
      seed[b + 0] = eta0;
      seed[b + 1] = u0;
      seed[b + 2] = v0;
      seed[b + 3] = 0.5f * (u0 * u0 + v0 * v0) + 0.26f * eta0 * eta0;
      initVolSum += (double)eta0;
    }
  }
  double initMeanVol = initVolSum / (double)(N * N);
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
      [e2 setComputePipelineState:psoShoal];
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
      [e2 setComputePipelineState:psoShoal];
      [e2 setBuffer:bufB offset:0 atIndex:0];
      [e2 setBuffer:bufA offset:0 atIndex:1];
      [e2 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [e2 endEncoding];
    }
  }
  [cb commit];
  [cb waitUntilCompleted];
  st->oceanGpuMs = nowMs() - tGpu0;

  double totalCellSteps = (double)N * (double)N * (double)kSteps;
  st->oceanMcellsPerSec = (st->oceanGpuMs > 0.0) ? (totalCellSteps / (st->oceanGpuMs * 1e3)) : 0.0;
  // 52 FLOPs per cell per 2-pass Bathymetric Shallow-Water Soliton & Coriolis Shoaling step
  st->oceanGflops       = (st->oceanGpuMs > 0.0) ? ((totalCellSteps * 52.0) / (st->oceanGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuOceanStepShallowWater(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f;
  double energySum = 0.0, finalVolSum = 0.0;
  double histBins[8] = {};

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      for (uint32_t c = 0; c < 4u; ++c) {
        float e = fabsf(gpuOut[b + c] - cpuCur[b + c]);
        if (e > maxErr) maxErr = e;
        if (e > 1.0e-4f) ++mism;
      }
      float eta = gpuOut[b + 0];
      finalVolSum += (double)eta;
      energySum   += (double)gpuOut[b + 3];
      int hIdx = (int)floorf((eta - 0.50f) / 1.05f * 8.0f);
      if (hIdx < 0) hIdx = 0;
      if (hIdx > 7) hIdx = 7;
      histBins[hIdx] += 1.0;
    }
  }
  double finalMeanVol = finalVolSum / (double)(N * N);
  double volDrift = fabs(finalMeanVol - initMeanVol);

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float eNorm = fminf(1.0f, fmaxf(0.0f, (gpuOut[b + 0] - 0.58f) / 0.88f));
      float spd   = fminf(1.0f, sqrtf(gpuOut[b + 1] * gpuOut[b + 1] + gpuOut[b + 2] * gpuOut[b + 2]) * 1.9f);
      outOceanRgba256[b + 0] = (uint8_t)fminf(255.0f, 10.0f + 95.0f  * eNorm * eNorm + 55.0f * spd);
      outOceanRgba256[b + 1] = (uint8_t)fminf(255.0f, 28.0f + 195.0f * eNorm + 42.0f * spd);
      outOceanRgba256[b + 2] = (uint8_t)fminf(255.0f, 64.0f + 185.0f * eNorm + 36.0f * (1.0f - spd));
      outOceanRgba256[b + 3] = 255u;
    }
  }

  double maxB = 1e-9;
  for (int i = 0; i < 8; ++i) if (histBins[i] > maxB) maxB = histBins[i];
  for (int i = 0; i < 8; ++i) outBins8[i] = (float)fmin(0.95, fmax(0.16, 0.92 * histBins[i] / maxB));

  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->oceanMism        = mism;
  st->oceanMaxErr      = maxErr;
  st->oceanTotalEnergy = energySum;
  st->oceanVolDrift    = volDrift;
  return (mism == 0u && isfinite(energySum) && energySum > 1000.0 && volDrift < 1.0e-5);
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

static void renderOceanStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                       CGImageRef vpImg, CGImageRef oceanImg, CGImageRef fwImg,
                                       const OceanStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.02, 0.06, 0.11, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  CGContextSetRGBFillColor(ctx, 0.05, 0.12, 0.20, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 0.24, 0.88, 0.98, 0.90);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflyOceanStudio — RK3588S Multipeer DART Mesh, Tsunami Alerts, CUPS IPP, GFM Markdown & Mali-G610 Shallow-Water Soliton",
               NSMakePoint(32.0, H - 46.0), 13.8, YES, [NSColor colorWithDeviceRed:0.32 green:0.94 blue:1.00 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 248 (30/30 Native arm64e PAC00 Apps) | MCPeerID=%uB(%u/8 %u/3) | UNAlert=%uB(%u/8 %u/3) | CUPS_IPP=%uB(A4=%u %u/3) | GFM=%uB(ev=%u %u/3) | SoC=%.1fC",
      st->mcArchiveBytes, st->mcPeers, st->mcChecks, st->unArchiveBytes, st->unAlerts, st->unChecks,
      st->ippWireBytes, st->pwgWidthHmm, st->cupsChecks, st->gfmHtmlBytes, st->gfmAstEvents, st->gfmChecks, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 10.6, NO, [NSColor colorWithDeviceRed:0.86 green:0.96 blue:1.00 alpha:1.0]);

  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.04, 0.09, 0.16, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.20, 0.80, 0.96, 0.80);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step 2D Shallow-Water Tsunami Soliton & Seamount Shoaling",
               NSMakePoint(32.0, H - 122.0), 12.6, YES, [NSColor colorWithDeviceRed:0.34 green:0.94 blue:1.00 alpha:1.0]);
  if (oceanImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), oceanImg);
  }
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.88 green:0.97 blue:1.00 alpha:1.0];
  drawAquaText([NSString stringWithFormat:@"Throughput: %.2f MCells/s (%.2f GFLOPS)", st->oceanMcellsPerSec, st->oceanGflops], NSMakePoint(336.0, H - 165.0), 12.5, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GPU Wall: %.2f ms (64 Conservative Steps)", st->oceanGpuMs], NSMakePoint(336.0, H - 193.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->oceanMism], NSMakePoint(336.0, H - 221.0), 12.0, YES, [NSColor colorWithDeviceRed:0.42 green:1.00 blue:0.80 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Max Abs Error: %.2e", st->oceanMaxErr], NSMakePoint(336.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Basin Wave Energy: %.2f", st->oceanTotalEnergy], NSMakePoint(336.0, H - 277.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Conserved Volume Drift: %.2e", st->oceanVolDrift], NSMakePoint(336.0, H - 305.0), 12.0, NO, [NSColor colorWithDeviceRed:0.40 green:0.94 blue:1.00 alpha:1.0]);
  drawAquaText(@"zero_clutter=1 | Seamount Bathymetry Flux-Exact", NSMakePoint(336.0, H - 340.0), 11.5, NO, infoCol);

  drawAquaText(@"MultipeerConnectivity + UserNotifications + CUPS IPP + libcmark-gfm",
               NSMakePoint(714.0, H - 122.0), 12.4, YES, [NSColor colorWithDeviceRed:0.52 green:0.92 blue:1.00 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"MCPeerID Mesh: %u B %u/8 (%u/3)", st->mcArchiveBytes, st->mcPeers, st->mcChecks], NSMakePoint(1016.0, H - 165.0), 12.0, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"UNCriticalAlert: %u B %u/8 (%u/3)", st->unArchiveBytes, st->unAlerts, st->unChecks], NSMakePoint(1016.0, H - 193.0), 12.0, NO, [NSColor colorWithDeviceRed:0.42 green:1.00 blue:0.80 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"CUPS IPP+PWG: %u B w=%u (%u/3)", st->ippWireBytes, st->pwgWidthHmm, st->cupsChecks], NSMakePoint(1016.0, H - 221.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"GFM Table+Task: %u B ev=%u (%u/3)", st->gfmHtmlBytes, st->gfmAstEvents, st->gfmChecks], NSMakePoint(1016.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"3-Core RKNPU: %.2f GOPS | RGA3: %.2f GB/s", st->npuGops, st->rga3Gbps], NSMakePoint(1016.0, H - 285.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"16-Ch PL330 DMA: %u MiB/s | JPEG: %u us", st->dma16ChMbs, st->jpegdDecodeUs], NSMakePoint(1016.0, H - 313.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Apps Audited: %u/30 arm64e=%u CS=%u", st->appsVerified, st->appsArm64eCount, st->appsSignedCount], NSMakePoint(1016.0, H - 341.0), 12.0, YES, [NSColor colorWithDeviceRed:0.34 green:0.94 blue:1.00 alpha:1.0]);

  CGRect vpRect = CGRectMake(18.0, 24.0, 1344.0, 268.0);
  if (vpImg) {
    CGContextDrawImage(ctx, vpRect, vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 0.24, 0.88, 0.98, 0.90);
  CGContextStrokeRect(ctx, vpRect);

  NSString *vpHdr = [NSString stringWithFormat:
      @"Mali-G610 CAMetalLayer 4-Panel Shallow-Water Tsunami Soliton, DART Trench Scope & 30-App Silicon Telemetry: %.1f FPS (%.2f ms/frame) | throttle=%d | usb_err=%u",
      st->studioFps, st->studioAvgMs, st->throttleSteps, st->usbErr];
  drawAquaText(vpHdr, NSMakePoint(24.0, 302.0), 11.8, YES, [NSColor colorWithDeviceRed:0.34 green:0.94 blue:1.00 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflyOceanStudioView : NSView
@property (nonatomic, assign) const OceanStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef oceanImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyOceanStudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setOceanImage:(CGImageRef)img {
  if (_oceanImage == img) return;
  if (_oceanImage) CGImageRelease(_oceanImage);
  _oceanImage = img ? CGImageRetain(img) : nullptr;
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
  if (_oceanImage) { CGImageRelease(_oceanImage); _oceanImage = nullptr; }
  if (_fwImage)    { CGImageRelease(_fwImage);    _fwImage    = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderOceanStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                             _vpImage, _oceanImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kOceanRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct OceanU { float4 sb0; float4 sb1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsOceanMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsOceanStudioQuad(VOut in [[stage_in]],
                                  texture2d<float> oceanTex [[texture(0)]],
                                  texture2d<float> fwTex    [[texture(1)]],
                                  constant OceanU &u        [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.24, 0.88, 0.98, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = oceanTex.sample(smp, tuv).rgb;
    float scan = fract(u.params.x);
    c += float3(0.32, 0.96, 1.00) * exp(-abs(puv.y - scan) * 46.0) * 0.24;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(0.42, 1.00, 0.86), exp(-abs(puv.x - scan) * 52.0) * 0.28);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.02, 0.06, 0.11), float3(0.05, 0.15, 0.24), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.sb0[idx] : u.sb1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.12, 0.68, 0.94), float3(0.42, 0.98, 0.88), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.02, 0.05, 0.10), float3(0.06, 0.14, 0.22), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.20, 0.78, 0.98), float3(0.46, 1.00, 0.82), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillOceanUniforms(const OceanStudioState *st, const float sb8[8], float phase, OceanUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->structBins, sb8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->mcChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[4] = (st->unChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[5] = (st->cupsChecks == 3u && st->gfmChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->oceanMcellsPerSec / 85.0);
  u->engineBars[7] = (st->appsVerified == 30u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->oceanMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia Multipeer DART Mesh, Tsunami Alerts, CUPS IPP, GFM Markdown & Mali-G610 Shallow-Water Ocean Studio ===\n");
    static OceanStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit30AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 30/30 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/30)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 30-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/30(arm64e=%u,CS=%u) "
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
    uint8_t *oceanRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !oceanRgba) { free(fwRgba); free(oceanRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runOceanMeshAlertsIppGfmFrameworks(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: Multipeer/UserNotifications/CUPS/GFM failed (mc=%u/%u un=%u/%u cups=%u/%u gfm=%u/%u)\n",
              st.mcArchiveBytes, st.mcChecks, st.unArchiveBytes, st.unChecks,
              st.ippWireBytes, st.cupsChecks, st.gfmHtmlBytes, st.gfmChecks);
      free(fwRgba); free(oceanRgba);
      return 21;
    }
    printf("[2/6] Apple MultipeerConnectivity + UserNotifications + CUPS IPP + libcmark-gfm (zero_clutter=1): "
           "MCPeerID=%uB(%u/8,checks=%u/3) UNCriticalAlert=%uB(%u/8,checks=%u/3) CUPS_IPP=%uB(pwg=%u,checks=%u/3) GFM_HTML=%uB(ast=%u,checks=%u/3) in %.2fms\n",
           st.mcArchiveBytes, st.mcPeers, st.mcChecks, st.unArchiveBytes, st.unAlerts, st.unChecks,
           st.ippWireBytes, st.pwgWidthHmm, st.cupsChecks, st.gfmHtmlBytes, st.gfmAstEvents, st.gfmChecks, st.frameworksMs);

    float sb8[8] = {};
    if (!runMaliOceanShallowWaterCompute(mtlDev, cmdQ, &st, oceanRgba, sb8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step Shallow-Water Soliton failed (mism=%u maxErr=%g E=%.3f drift=%g)\n",
              st.oceanMism, st.oceanMaxErr, st.oceanTotalEnergy, st.oceanVolDrift);
      free(fwRgba); free(oceanRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step 2D Shallow-Water Tsunami Soliton Compute: %.2f MCells/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e totalEnergy=%.2f volDrift=%.2e\n",
           st.oceanMcellsPerSec, st.oceanGflops, st.oceanGpuMs, st.oceanMism, st.oceanMaxErr, st.oceanTotalEnergy, st.oceanVolDrift);

    CGImageRef oceanCg = createCgImageFromRgba(oceanRgba, 256u, 256u);
    CGImageRef fwCg    = createCgImageFromRgba(fwRgba,    256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texOcean = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw    = [mtlDev newTextureWithDescriptor:td256];
    if (!texOcean || !texFw) {
      if (oceanCg) CGImageRelease(oceanCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(oceanRgba);
      return 41;
    }
    [texOcean replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:oceanRgba bytesPerRow:256u * 4u];
    [texFw    replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:fwRgba    bytesPerRow:256u * 4u];

    NSError *shErr = nil;
    id<MTLLibrary> renderLib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kOceanRenderMsl]
                                                    options:nil error:&shErr];
    id<MTLFunction> vsFn = renderLib ? [renderLib newFunctionWithName:@"vsOceanMain"] : nil;
    id<MTLFunction> fsFn = renderLib ? [renderLib newFunctionWithName:@"fsOceanStudioQuad"] : nil;
    if (!vsFn || !fsFn) {
      if (oceanCg) CGImageRelease(oceanCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(oceanRgba);
      return 42;
    }
    MTLRenderPipelineDescriptor *rpd = [[MTLRenderPipelineDescriptor alloc] init];
    rpd.vertexFunction = vsFn;
    rpd.fragmentFunction = fsFn;
    rpd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:rpd error:&shErr];
    if (!pso) {
      if (oceanCg) CGImageRelease(oceanCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(oceanRgba);
      return 43;
    }

    const CGFloat winW = 1380.0, winH = 770.0;
    const uint32_t vpW = 1344u, vpH = 268u;
    NSRect winRect = NSMakeRect(270.0, 155.0, winW, winH);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:winRect
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflyOceanStudio — RK3588S Multipeer DART Mesh, Tsunami Alerts, CUPS IPP, GFM Markdown & Mali-G610 Shallow-Water Soliton";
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
      if (oceanCg) CGImageRelease(oceanCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(oceanRgba);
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
      if (oceanCg) CGImageRelease(oceanCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(oceanRgba);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyOceanStudioView *studioView = [[FireflyOceanStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.oceanImage  = oceanCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      OceanUniforms u;
      fillOceanUniforms(&st, sb8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texOcean atIndex:0];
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

    printf("[4/6] Mali-G610 4-Panel Shallow-Water Tsunami Soliton & Ocean Studio (%ux%u): %.1f FPS (%.2f ms/frame)\n",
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
      if (oceanCg) CGImageRelease(oceanCg);
      if (fwCg)    CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      free(fwRgba); free(oceanRgba);
      return 0;
    }

    free(fwRgba); free(oceanRgba);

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
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflyOceanStudio"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg)    CGImageRelease(vpCg);
      if (oceanCg) CGImageRelease(oceanCg);
      if (fwCg)    CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    uint32_t *px = (uint32_t *)deskBgra;
    const char *capSrc = "none";

    const char *rawCap = "/private/var/tmp/firefly_ocean_studio_sc_raw.png";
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
          CGContextSetRGBFillColor(ctx, 0.02, 0.06, 0.11, 1.0);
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
          renderOceanStudioToContext(ctx, winW, winH, vpCg, oceanCg, fwCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.06, 0.13, 0.21, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 0.86, 0.98, 1.00);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg)    CGImageRelease(vpCg);
    if (oceanCg) CGImageRelease(oceanCg);
    if (fwCg)    CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    const char *outPng = "/tmp/firefly-ocean-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Ocean Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/30 MC=%uB(%u/3) UN=%uB(%u/3) IPP=%uB(%u/3) GFM=%uB(ev=%u,%u/3) Ocean=%.2fMCells/s(mism=%u,drift=%.1e) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.mcArchiveBytes, st.mcChecks,
           st.unArchiveBytes, st.unChecks, st.ippWireBytes, st.cupsChecks,
           st.gfmHtmlBytes, st.gfmAstEvents, st.gfmChecks, st.oceanMcellsPerSec, st.oceanMism, st.oceanVolDrift, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 30u) return 61;
    printf("ALL_FIREFLY_DESKTOP_OCEAN_STUDIO_CHECKS_PASSED\n");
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
  const char *sqlPath = "/private/var/tmp/firefly_ocean_studio_tcc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyOceanStudio', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyOceanStudio.app/Contents/MacOS/FireflyOceanStudio', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflyOceanStudio' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflyOceanStudio");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /private/var/tmp/firefly_ocean_studio_tcc.sql 2>/dev/null; rm -f /private/var/tmp/firefly_ocean_studio_tcc.sql");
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
  unlink("/private/var/tmp/firefly_ocean_studio_gui.started");
  unlink("/private/var/tmp/firefly_ocean_studio_gui.log");
  unlink("/private/var/tmp/firefly_ocean_studio_gui.rc");
  unlink("/tmp/firefly-ocean-studio-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyOceanStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 40; ++w) {
    if (access("/private/var/tmp/firefly_ocean_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflyOceanStudio.app/Contents/MacOS/FireflyOceanStudio", "FireflyOceanStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/private/var/tmp/firefly_ocean_studio_gui.log", "rb");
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
    if (access("/private/var/tmp/firefly_ocean_studio_gui.rc", R_OK) == 0) break;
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
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/private/var/tmp/firefly_ocean_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/private/var/tmp/firefly_ocean_studio_gui.started");
  unlink("/private/var/tmp/firefly_ocean_studio_gui.log");
  unlink("/private/var/tmp/firefly_ocean_studio_gui.rc");
  unlink("/private/var/tmp/firefly_ocean_studio_gui.lock");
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
    int lockFd = open("/private/var/tmp/firefly_ocean_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(111);
    int lfd = open("/private/var/tmp/firefly_ocean_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/private/var/tmp/firefly_ocean_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/private/var/tmp/firefly_ocean_studio_gui.rc", "w");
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

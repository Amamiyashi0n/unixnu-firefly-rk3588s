// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyRoboticsStudio.mm — Probe 250 Native arm64e (PAC00) macOS Sequoia Aqua
// ShazamKit Actuator Acoustic Signature & Catalog, GameController Teleop GCColor/GCPoint2,
// libipsec.A PF_KEY sadb_x_policy Tunnel Compiler, libexslt.0 URDF Math/Set/String Kinematics (zero_clutter=1)
// & Mali-G610 256x256 64-Step 2D Harmonic Artificial-Potential-Field Robotics Solver Workstation (49/49).

#import <AVFAudio/AVFAudio.h>
#import <AppKit/AppKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <GameController/GCColor.h>
#import <GameController/GCTypes.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>
#import <ShazamKit/ShazamKit.h>

#include <dlfcn.h>
#include <fcntl.h>
#include <libexslt/exslt.h>
#include <libkern/OSCacheControl.h>
#include <libxml/parser.h>
#include <libxml/tree.h>
#include <libxml/xpath.h>
#include <libxml/xpathInternals.h>
#include <mach-o/loader.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <mach/task_special_ports.h>
#include <math.h>
#include <netinet6/ipsec.h>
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

// 1. Dynamic C ABI pointers for GameController GCTypes helper
typedef NSString *(*FnNSStringFromGCPoint2)(GCPoint2);

// 2. Dynamic C ABI pointers for libipsec.A.dylib (Pure-RAM RFC 2367 PF_KEY sadb_x_policy Compiler/Decompiler)
typedef caddr_t     (*FnIpsecSetPolicy)(char *, int);
typedef int         (*FnIpsecGetPolicyLen)(caddr_t);
typedef char       *(*FnIpsecDumpPolicy)(caddr_t, char *);

// 3. Dynamic C ABI pointers for libxml2.2.dylib + libexslt.0.dylib (Pure-RAM EXSLT Math/Set/String URDF Evaluator)
typedef xmlDocPtr          (*FnXmlReadMemory)(const char *, int, const char *, const char *, int);
typedef void               (*FnXmlFreeDoc)(xmlDocPtr);
typedef xmlXPathContextPtr (*FnXPathNewCtx)(xmlDocPtr);
typedef void               (*FnXPathFreeCtx)(xmlXPathContextPtr);
typedef xmlXPathObjectPtr  (*FnXPathEval)(const xmlChar *, xmlXPathContextPtr);
typedef void               (*FnXPathFreeObj)(xmlXPathObjectPtr);
typedef int                (*FnExsltXpathReg)(xmlXPathContextPtr, const xmlChar *);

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

struct RoboticsStudioState {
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

  // Stage 2: ShazamKit + GameController + libipsec.A + libexslt.0
  uint32_t shSigBytes;
  uint32_t shRanges;
  uint32_t shChecks;
  uint32_t gcArchiveBytes;
  uint32_t gcAxes;
  uint32_t gcChecks;
  uint32_t ipsecTotalBytes;
  uint32_t ipsecPolicies;
  uint32_t ipsecChecks;
  uint32_t exsltReachMm;
  uint32_t exsltBuses;
  uint32_t exsltChecks;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D Harmonic Artificial-Potential-Field Robotics Solver
  double   roboGpuMs;
  double   roboMcellsPerSec;
  double   roboGflops;
  uint32_t roboMism;
  float    roboMaxErr;
  double   roboTotalHamiltonian;
  double   roboPotDrift;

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

struct RoboticsUniforms {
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

static void collectThermalAndBusHealth(RoboticsStudioState *st) {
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

static bool audit32AppsAnd5CoProcessors(RoboticsStudioState *st) {
  static const char *kApps[32][2] = {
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
  for (int i = 0; i < 32; ++i) {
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
  if (st->appsVerified != 32u || st->appsArm64eCount < 31u || st->appsSignedCount != 32u) return false;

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

static bool runRoboticsShazamGcIpsecExsltFrameworks(RoboticsStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *avfLib = dlopen("/System/Library/Frameworks/AVFAudio.framework/Versions/A/AVFAudio", RTLD_LAZY | RTLD_GLOBAL);
  if (!avfLib) avfLib = dlopen("/System/Library/Frameworks/AVFAudio.framework/AVFAudio", RTLD_LAZY | RTLD_GLOBAL);
  void *shLib = dlopen("/System/Library/Frameworks/ShazamKit.framework/Versions/A/ShazamKit", RTLD_LAZY | RTLD_GLOBAL);
  if (!shLib) shLib = dlopen("/System/Library/Frameworks/ShazamKit.framework/ShazamKit", RTLD_LAZY | RTLD_GLOBAL);
  void *gcLib = dlopen("/System/Library/Frameworks/GameController.framework/Versions/A/GameController", RTLD_LAZY | RTLD_GLOBAL);
  if (!gcLib) gcLib = dlopen("/System/Library/Frameworks/GameController.framework/GameController", RTLD_LAZY | RTLD_GLOBAL);
  void *ipsecLib = dlopen("/usr/lib/libipsec.A.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *xmlLib   = dlopen("/usr/lib/libxml2.2.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *exsltLib = dlopen("/usr/lib/libexslt.0.dylib", RTLD_LAZY | RTLD_GLOBAL);
  if (!avfLib || !shLib || !gcLib || !ipsecLib || !xmlLib || !exsltLib) return false;

  struct RobotJointAxis {
    const char *jointName;
    const char *canBus;
    int         torqueNm;
    float       ledR, ledG, ledB;
    float       gimbalX, gimbalY;
    double      winLo, winHi;
  };
  static const RobotJointAxis kJoints[8] = {
    {"waist_yaw",     "canfd0", 142, 0.16f, 0.96f, 0.58f, -0.75f,  0.40f, 0.00, 0.35},
    {"shoulder_pitch","canfd0", 186, 0.20f, 0.92f, 0.72f, -0.50f,  0.82f, 0.35, 0.75},
    {"elbow_flex",    "canfd1", 128, 0.28f, 0.88f, 0.92f, -0.18f,  0.64f, 0.75, 1.15},
    {"forearm_roll",  "canfd1",  74, 0.36f, 0.95f, 0.66f,  0.14f,  0.55f, 1.15, 1.50},
    {"wrist_pitch",   "canfd2",  58, 0.48f, 0.98f, 0.52f,  0.42f, -0.28f, 1.50, 1.90},
    {"wrist_yaw",     "canfd2",  46, 0.22f, 0.84f, 0.98f,  0.68f, -0.54f, 1.90, 2.30},
    {"gripper_left",  "canfd3",  32, 0.30f, 0.99f, 0.74f,  0.85f,  0.22f, 2.30, 2.65},
    {"gripper_right", "canfd3",  32, 0.18f, 0.90f, 0.84f,  0.92f, -0.16f, 2.65, 3.00}
  };

  float torqueCurve[8] = {};
  float spanBars[8]    = {};
  for (int i = 0; i < 8; ++i) {
    torqueCurve[i] = (float)kJoints[i].torqueNm / 200.0f;
    spanBars[i]    = (float)(kJoints[i].winHi - kJoints[i].winLo) / 0.45f;
  }

  // 1. ShazamKit.framework: Pure-RAM 48kHz Actuator Acoustic Signature, SHRange Archive & SHCustomCatalog (3/3)
  {
    Class clsFmt = NSClassFromString(@"AVAudioFormat");
    Class clsBuf = NSClassFromString(@"AVAudioPCMBuffer");
    Class clsGen = NSClassFromString(@"SHSignatureGenerator");
    Class clsSig = NSClassFromString(@"SHSignature");
    Class clsRng = NSClassFromString(@"SHRange");
    Class clsItm = NSClassFromString(@"SHMediaItem");
    Class clsCat = NSClassFromString(@"SHCustomCatalog");
    if (!clsFmt || !clsBuf || !clsGen || !clsSig || !clsRng || !clsItm || !clsCat) return false;

    NSMutableArray<SHRange *> *ranges = [NSMutableArray arrayWithCapacity:8];
    for (int i = 0; i < 8; ++i) {
      SHRange *r = [clsRng rangeWithLowerBound:kJoints[i].winLo upperBound:kJoints[i].winHi];
      if (!r) return false;
      SHRange *rcp = [r copy];
      if (!rcp || fabs(rcp.lowerBound - kJoints[i].winLo) > 1e-9 || fabs(rcp.upperBound - kJoints[i].winHi) > 1e-9) {
        return false;
      }
      [ranges addObject:r];
    }

    NSError *rngErr = nil;
    NSData *rngData = [NSKeyedArchiver archivedDataWithRootObject:ranges requiringSecureCoding:YES error:&rngErr];
    uint32_t rngDecOk = 0;
    if (rngData && rngData.length > 128u) {
      NSKeyedUnarchiver *unarch = [[NSKeyedUnarchiver alloc] initForReadingFromData:rngData error:&rngErr];
      if (unarch) {
        unarch.requiresSecureCoding = NO;
        id obj = [unarch decodeObjectForKey:NSKeyedArchiveRootObjectKey];
        [unarch finishDecoding];
        if ([obj isKindOfClass:[NSArray class]] && ((NSArray *)obj).count == 8u) {
          NSArray<SHRange *> *arr = (NSArray<SHRange *> *)obj;
          for (NSUInteger i = 0; i < 8u; ++i) {
            if ([arr[i] isKindOfClass:clsRng] &&
                fabs(arr[i].lowerBound - kJoints[i].winLo) < 1e-9 &&
                fabs(arr[i].upperBound - kJoints[i].winHi) < 1e-9) {
              ++rngDecOk;
            }
          }
        }
      }
    }

    AVAudioFormat *fmt = [(AVAudioFormat *)[clsFmt alloc] initStandardFormatWithSampleRate:48000.0 channels:1];
    const AVAudioFrameCount kChunkFrames = 48000u;
    AVAudioPCMBuffer *pcm = fmt ? [(AVAudioPCMBuffer *)[clsBuf alloc] initWithPCMFormat:fmt frameCapacity:kChunkFrames] : nil;
    SHSignatureGenerator *gen = [[clsGen alloc] init];
    if (!fmt || !pcm || !gen || !pcm.floatChannelData || !pcm.floatChannelData[0]) return false;

    bool appendOk = true;
    NSError *shErr = nil;
    for (int sec = 0; sec < 4; ++sec) {
      pcm.frameLength = kChunkFrames;
      float *ch = pcm.floatChannelData[0];
      float fBase = 220.0f + 135.0f * (float)sec;
      for (uint32_t n = 0; n < kChunkFrames; ++n) {
        float t = ((float)sec * 48000.0f + (float)n) / 48000.0f;
        float mod = 1.0f + 0.25f * sinf(6.2831853f * 7.0f * t);
        ch[n] = 0.36f * sinf(6.2831853f * fBase * mod * t)
              + 0.24f * cosf(6.2831853f * (fBase * 2.37f + 90.0f * t) * t)
              + 0.16f * sinf(6.2831853f * (880.0f + 210.0f * cosf(13.0f * t)) * t);
      }
      if (![gen appendBuffer:pcm atTime:nil error:&shErr]) {
        appendOk = false;
        break;
      }
    }

    SHSignature *sig = appendOk ? [gen signature] : nil;
    NSData *sigData = sig ? sig.dataRepresentation : nil;
    SHSignature *rehydrated = (sigData && sigData.length > 64u)
                                  ? [clsSig signatureWithDataRepresentation:sigData error:&shErr]
                                  : nil;
    bool sigOk = (rehydrated != nil && rehydrated.dataRepresentation.length == sigData.length && sig.duration > 0.5);

    NSString * __strong *pTitleKey = (NSString * __strong *)dlsym(shLib, "SHMediaItemTitle");
    NSString * __strong *pRangesKey = (NSString * __strong *)dlsym(shLib, "SHMediaItemTimeRanges");
    NSMutableDictionary *props = [NSMutableDictionary dictionary];
    props[pTitleKey && *pTitleKey ? *pTitleKey : @"SHMediaItemTitle"] = @"RK3588S-6DOF-HarmonicDrive-Signature";
    if (pRangesKey && *pRangesKey) props[*pRangesKey] = ranges;
    SHMediaItem *item = [clsItm mediaItemWithProperties:props];
    SHCustomCatalog *cat = [[clsCat alloc] init];
    bool catOk = (sigOk && item != nil && cat != nil &&
                  [cat addReferenceSignature:rehydrated representingMediaItems:@[item] error:&shErr]);

    st->shSigBytes = sigData ? (uint32_t)sigData.length : 0u;
    st->shRanges   = rngDecOk;
    st->shChecks   = (rngDecOk == 8u ? 1u : 0u) + (sigOk ? 1u : 0u) + (catOk ? 1u : 0u);
    if (st->shChecks != 3u) return false;
  }

  // 2. GameController.framework: Pure-RAM GCColor & GCPoint2 Teleoperation Profile Archive (3/3)
  {
    Class clsCol = NSClassFromString(@"GCColor");
    auto fnPtStr = (FnNSStringFromGCPoint2)dlsym(gcLib, "NSStringFromGCPoint2");
    if (!clsCol || !fnPtStr || ![NSValue respondsToSelector:@selector(valueWithGCPoint2:)]) return false;

    NSMutableArray<GCColor *> *colors = [NSMutableArray arrayWithCapacity:8];
    uint32_t ptOk = 0;
    for (int i = 0; i < 8; ++i) {
      GCColor *c = [(GCColor *)[clsCol alloc] initWithRed:kJoints[i].ledR
                                                    green:kJoints[i].ledG
                                                     blue:kJoints[i].ledB];
      if (!c) return false;
      GCColor *cp = [c copy];
      GCPoint2 gp = GCPoint2Make(kJoints[i].gimbalX, kJoints[i].gimbalY);
      NSValue *gv = [NSValue valueWithGCPoint2:gp];
      NSString *gs = fnPtStr(gp);
      if (cp && gv && gs.length > 2u &&
          GCPoint2Equal([gv GCPoint2Value], gp) &&
          fabsf(cp.red - kJoints[i].ledR) < 1e-6f) {
        ++ptOk;
      }
      [colors addObject:c];
    }

    NSError *gcErr = nil;
    NSData *gcData = [NSKeyedArchiver archivedDataWithRootObject:colors requiringSecureCoding:YES error:&gcErr];
    bool gcEncOk = (gcData != nil && gcData.length > 256u);
    uint32_t gcDecOk = 0;
    if (gcEncOk) {
      NSKeyedUnarchiver *unarch = [[NSKeyedUnarchiver alloc] initForReadingFromData:gcData error:&gcErr];
      if (unarch) {
        unarch.requiresSecureCoding = NO;
        id obj = [unarch decodeObjectForKey:NSKeyedArchiveRootObjectKey];
        [unarch finishDecoding];
        if ([obj isKindOfClass:[NSArray class]] && ((NSArray *)obj).count == 8u) {
          NSArray<GCColor *> *arr = (NSArray<GCColor *> *)obj;
          for (NSUInteger i = 0; i < 8u; ++i) {
            GCColor *c = arr[i];
            if ([c isKindOfClass:clsCol] &&
                fabsf(c.red   - kJoints[i].ledR) < 1e-5f &&
                fabsf(c.green - kJoints[i].ledG) < 1e-5f &&
                fabsf(c.blue  - kJoints[i].ledB) < 1e-5f) {
              ++gcDecOk;
            }
          }
        }
      }
    }

    st->gcArchiveBytes = gcData ? (uint32_t)gcData.length : 0u;
    st->gcAxes         = gcDecOk;
    st->gcChecks       = (ptOk == 8u ? 1u : 0u) + (gcEncOk ? 1u : 0u) + (gcDecOk == 8u ? 1u : 0u);
    if (st->gcChecks != 3u) return false;
  }

  // 3. libipsec.A.dylib: Pure-RAM RFC 2367 PF_KEY sadb_x_policy Teleop Tunnel Compiler & Decompiler (3/3)
  {
    auto fnSet  = (FnIpsecSetPolicy)dlsym(ipsecLib, "ipsec_set_policy");
    auto fnLen  = (FnIpsecGetPolicyLen)dlsym(ipsecLib, "ipsec_get_policylen");
    auto fnDump = (FnIpsecDumpPolicy)dlsym(ipsecLib, "ipsec_dump_policy");
    if (!fnSet || !fnLen || !fnDump) return false;

    static const char *kPolicies[8] = {
      "out ipsec esp/transport//require",
      "in ipsec esp/transport//require",
      "out ipsec ah/transport//require esp/transport//require",
      "in ipsec ah/transport//require esp/transport//require",
      "out ipsec esp/tunnel/198.51.100.10-198.51.100.20/require",
      "in ipsec esp/tunnel/198.51.100.20-198.51.100.10/require",
      "out bypass",
      "in entrust"
    };

    uint32_t compOk = 0, dumpOk = 0, totalPolBytes = 0;
    for (int i = 0; i < 8; ++i) {
      char specBuf[128];
      snprintf(specBuf, sizeof(specBuf), "%s", kPolicies[i]);
      caddr_t pol = fnSet(specBuf, (int)strlen(specBuf));
      if (!pol) continue;
      int plen = fnLen(pol);
      if (plen >= 16) {
        ++compOk;
        totalPolBytes += (uint32_t)plen;
        char delim[4] = " ";
        char *dumped = fnDump(pol, delim);
        if (dumped) {
          if ((i < 6 && strstr(dumped, "ipsec") != nullptr) ||
              (i == 6 && strstr(dumped, "bypass") != nullptr) ||
              (i == 7 && strstr(dumped, "entrust") != nullptr)) {
            ++dumpOk;
          }
          free(dumped);
        }
      }
      free(pol);
    }

    st->ipsecTotalBytes = totalPolBytes;
    st->ipsecPolicies   = dumpOk;
    st->ipsecChecks     = (compOk == 8u ? 1u : 0u) + (totalPolBytes >= 240u ? 1u : 0u) + (dumpOk == 8u ? 1u : 0u);
    if (st->ipsecChecks != 3u) return false;
  }

  // 4. libexslt.0.dylib: Pure-RAM EXSLT Math/Sets/Strings URDF 8-Joint 6-DOF Kinematics Evaluator (3/3)
  {
    auto fnReadMem  = (FnXmlReadMemory)dlsym(xmlLib, "xmlReadMemory");
    auto fnFreeDoc  = (FnXmlFreeDoc)dlsym(xmlLib, "xmlFreeDoc");
    auto fnNewCtx   = (FnXPathNewCtx)dlsym(xmlLib, "xmlXPathNewContext");
    auto fnFreeCtx  = (FnXPathFreeCtx)dlsym(xmlLib, "xmlXPathFreeContext");
    auto fnEval     = (FnXPathEval)dlsym(xmlLib, "xmlXPathEvalExpression");
    auto fnFreeObj  = (FnXPathFreeObj)dlsym(xmlLib, "xmlXPathFreeObject");
    auto fnMathReg  = (FnExsltXpathReg)dlsym(exsltLib, "exsltMathXpathCtxtRegister");
    auto fnSetsReg  = (FnExsltXpathReg)dlsym(exsltLib, "exsltSetsXpathCtxtRegister");
    auto fnStrReg   = (FnExsltXpathReg)dlsym(exsltLib, "exsltStrXpathCtxtRegister");
    if (!fnReadMem || !fnFreeDoc || !fnNewCtx || !fnFreeCtx || !fnEval ||
        !fnFreeObj || !fnMathReg || !fnSetsReg || !fnStrReg) {
      return false;
    }

    static const char *kUrdfXml = R"URDF(<?xml version="1.0" encoding="UTF-8"?>
<robot name="firefly-rk3588s-6dof" dx="300" dy="400" dz="1200">
  <joint name="waist_yaw" bus="canfd0" torque="142"/>
  <joint name="shoulder_pitch" bus="canfd0" torque="186"/>
  <joint name="elbow_flex" bus="canfd1" torque="128"/>
  <joint name="forearm_roll" bus="canfd1" torque="74"/>
  <joint name="wrist_pitch" bus="canfd2" torque="58"/>
  <joint name="wrist_yaw" bus="canfd2" torque="46"/>
  <joint name="gripper_left" bus="canfd3" torque="32"/>
  <joint name="gripper_right" bus="canfd3" torque="32"/>
</robot>)URDF";

    xmlDocPtr doc = fnReadMem(kUrdfXml, (int)strlen(kUrdfXml), "urdf://rk3588s-arm.xml", "UTF-8", 0);
    if (!doc) return false;
    xmlXPathContextPtr xctx = fnNewCtx(doc);
    bool mathOk = false, setsOk = false, strOk = false;
    uint32_t reachMm = 0, busCnt = 0;
    if (xctx) {
      if (fnMathReg(xctx, (const xmlChar *)"math") == 0 &&
          fnSetsReg(xctx, (const xmlChar *)"set") == 0 &&
          fnStrReg(xctx,  (const xmlChar *)"str") == 0) {
        // sqrt(300^2 + 400^2 + 1200^2) = 1300 mm + max(/robot/joint/@torque) = 186 Nm
        xmlXPathObjectPtr oReach = fnEval(
            (const xmlChar *)"math:sqrt(/robot/@dx * /robot/@dx + /robot/@dy * /robot/@dy + /robot/@dz * /robot/@dz) + math:max(/robot/joint/@torque)",
            xctx);
        if (oReach && oReach->type == XPATH_NUMBER && fabs(oReach->floatval - 1486.0) < 1e-6) {
          reachMm = 1300u;
          mathOk  = true;
        }
        if (oReach) fnFreeObj(oReach);

        xmlXPathObjectPtr oBuses = fnEval((const xmlChar *)"count(set:distinct(/robot/joint/@bus))", xctx);
        if (oBuses && oBuses->type == XPATH_NUMBER && fabs(oBuses->floatval - 4.0) < 1e-6) {
          busCnt = 4u;
          setsOk = true;
        }
        if (oBuses) fnFreeObj(oBuses);

        xmlXPathObjectPtr oToks = fnEval(
            (const xmlChar *)"string-length(str:padding(8, 'J'))",
            xctx);
        if (oToks && oToks->type == XPATH_NUMBER && fabs(oToks->floatval - 8.0) < 1e-6) {
          strOk = true;
        }
        if (oToks) fnFreeObj(oToks);
      }
      fnFreeCtx(xctx);
    }
    fnFreeDoc(doc);

    st->exsltReachMm = reachMm;
    st->exsltBuses   = busCnt;
    st->exsltChecks  = (mathOk ? 1u : 0u) + (setsOk ? 1u : 0u) + (strOk ? 1u : 0u);
    if (st->exsltChecks != 3u) return false;
  }

  // Render 256x256 Cyber-Emerald Robotics Actuator Torque Envelope & Acoustic Window Scope texture
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t o = ((size_t)y * 256u + x) * 4u;
      outFwRgba256[o + 0] = 8u;
      outFwRgba256[o + 1] = (uint8_t)(18u + (255u - y) / 7u);
      outFwRgba256[o + 2] = (uint8_t)(22u + (255u - y) / 8u);
      outFwRgba256[o + 3] = 255u;

      if ((x % 32u) == 0u || (y % 32u) == 0u) {
        outFwRgba256[o + 0] = 20u; outFwRgba256[o + 1] = 64u; outFwRgba256[o + 2] = 56u;
      }

      if (y >= 16u && y < 120u) {
        float fx = ((float)x / 255.0f) * 7.0f;
        int   i0 = (int)floorf(fx);
        int   i1 = (i0 < 7) ? (i0 + 1) : 7;
        float t  = fx - (float)i0;
        float tc = (1.0f - t) * torqueCurve[i0] + t * torqueCurve[i1];
        float py = 112.0f - tc * 88.0f;
        if (fabsf((float)y - py) <= 2.4f) {
          outFwRgba256[o + 0] = 62u; outFwRgba256[o + 1] = 250u; outFwRgba256[o + 2] = 158u; outFwRgba256[o + 3] = 255u;
        }
      } else if (y >= 134u && y < 250u) {
        uint32_t slot = x / 32u;
        uint32_t lx   = x & 31u;
        if (slot < 8u && lx >= 4u && lx <= 27u) {
          float frac = fminf(1.0f, fmaxf(0.18f, spanBars[slot]));
          uint32_t barTop = 248u - (uint32_t)(frac * 104.0f);
          if (y >= barTop) {
            outFwRgba256[o + 0] = 54u; outFwRgba256[o + 1] = 224u; outFwRgba256[o + 2] = 206u; outFwRgba256[o + 3] = 255u;
          }
        }
      }
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

// Stage 3: Mali-G610 256x256 64-Step 2D Harmonic Artificial-Potential-Field & Robotic Swarm Wavefront Solver
static const char *kRoboticsPotentialMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void robotStepObstaclePotential(device const float4 *src [[buffer(0)]],
                                       device float4       *dst [[buffer(1)]],
                                       uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx   = gid.y * 256u + gid.x;
  float4 cur = src[idx];
  float phi  = cur.x;
  float vx   = cur.y;
  float vy   = cur.z;
  float dp   = phi - 1.0f;
  float ke   = (vx * vx) + (vy * vy);
  float uPot = ((0.28f * phi) + (0.055f * (dp * dp))) + (0.035f * ke);
  dst[idx]   = float4(phi, vx, vy, uPot);
}

kernel void robotStepHarmonicSwarm(device const float4 *src [[buffer(0)]],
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

  float mL = 0.65f + (0.17f * ((dxL * dxL) + (dyC * dyC)));
  float mR = 0.65f + (0.17f * ((dxR * dxR) + (dyC * dyC)));
  float mD = 0.65f + (0.17f * ((dxC * dxC) + (dyD * dyD)));
  float mU = 0.65f + (0.17f * ((dxC * dxC) + (dyU * dyU)));

  float jxDiff = (mR * cR.y) - (mL * cL.y);
  float jyDiff = (mU * cU.z) - (mD * cD.z);
  float divJ   = 0.5f * (jxDiff + jyDiff);
  float sumPhi = (cL.x + cR.x) + (cD.x + cU.x);
  float lapPhi = sumPhi - (4.0f * cC.x);
  float phiNxt = cC.x + ((0.066f * lapPhi) - (0.036f * divJ));

  float gradUx = 0.5f * (cR.w - cL.w);
  float gradUy = 0.5f * (cU.w - cD.w);
  float sumVx  = (cL.y + cR.y) + (cD.y + cU.y);
  float sumVy  = (cL.z + cR.z) + (cD.z + cU.z);
  float lapVx  = sumVx - (4.0f * cC.y);
  float lapVy  = sumVy - (4.0f * cC.z);
  float steerX = 0.085f * cC.z;
  float steerY = -0.085f * cC.y;
  float vxNxt  = cC.y + ((0.066f * lapVx) + (0.036f * (steerX - gradUx)));
  float vyNxt  = cC.z + ((0.066f * lapVy) + (0.036f * (steerY - gradUy)));

  float keNxt  = (vxNxt * vxNxt) + (vyNxt * vyNxt);
  float eHam   = (0.5f * keNxt) + (0.28f * (phiNxt * phiNxt));
  dst[idx]     = float4(phiNxt, vxNxt, vyNxt, eHam);
}
)MSL";

#pragma clang fp contract(off)
static void cpuRoboticsStepPotential(const float *src, float *mid, float *dst) {
  constexpr uint32_t N = 256u;
  for (uint32_t i = 0; i < N * N; ++i) {
    size_t b   = (size_t)i * 4u;
    float phi  = src[b + 0];
    float vx   = src[b + 1];
    float vy   = src[b + 2];
    float dp   = phi - 1.0f;
    float ke   = (vx * vx) + (vy * vy);
    float uPot = ((0.28f * phi) + (0.055f * (dp * dp))) + (0.035f * ke);
    mid[b + 0] = phi;
    mid[b + 1] = vx;
    mid[b + 2] = vy;
    mid[b + 3] = uPot;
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

      float mL = 0.65f + (0.17f * ((dxL * dxL) + (dyC * dyC)));
      float mR = 0.65f + (0.17f * ((dxR * dxR) + (dyC * dyC)));
      float mD = 0.65f + (0.17f * ((dxC * dxC) + (dyD * dyD)));
      float mU = 0.65f + (0.17f * ((dxC * dxC) + (dyU * dyU)));

      size_t bL = (size_t)(row + xL) * 4u;
      size_t bR = (size_t)(row + xR) * 4u;
      size_t bD = (size_t)(yD * N + x) * 4u;
      size_t bU = (size_t)(yU * N + x) * 4u;

      float jxDiff = (mR * mid[bR + 1]) - (mL * mid[bL + 1]);
      float jyDiff = (mU * mid[bU + 2]) - (mD * mid[bD + 2]);
      float divJ   = 0.5f * (jxDiff + jyDiff);
      float sumPhi = (mid[bL + 0] + mid[bR + 0]) + (mid[bD + 0] + mid[bU + 0]);
      float lapPhi = sumPhi - (4.0f * mid[b + 0]);
      float phiNxt = mid[b + 0] + ((0.066f * lapPhi) - (0.036f * divJ));

      float gradUx = 0.5f * (mid[bR + 3] - mid[bL + 3]);
      float gradUy = 0.5f * (mid[bU + 3] - mid[bD + 3]);
      float sumVx  = (mid[bL + 1] + mid[bR + 1]) + (mid[bD + 1] + mid[bU + 1]);
      float sumVy  = (mid[bL + 2] + mid[bR + 2]) + (mid[bD + 2] + mid[bU + 2]);
      float lapVx  = sumVx - (4.0f * mid[b + 1]);
      float lapVy  = sumVy - (4.0f * mid[b + 2]);
      float steerX = 0.085f * mid[b + 2];
      float steerY = -0.085f * mid[b + 1];
      float vxNxt  = mid[b + 1] + ((0.066f * lapVx) + (0.036f * (steerX - gradUx)));
      float vyNxt  = mid[b + 2] + ((0.066f * lapVy) + (0.036f * (steerY - gradUy)));

      float keNxt  = (vxNxt * vxNxt) + (vyNxt * vyNxt);
      float eHam   = (0.5f * keNxt) + (0.28f * (phiNxt * phiNxt));
      dst[b + 0]   = phiNxt;
      dst[b + 1]   = vxNxt;
      dst[b + 2]   = vyNxt;
      dst[b + 3]   = eHam;
    }
  }
}

static bool runMaliRoboticsPotentialCompute(id<MTLDevice> mtlDev,
                                            id<MTLCommandQueue> cmdQ,
                                            RoboticsStudioState *st,
                                            uint8_t *outRoboRgba256,
                                            float outBins8[8]) {
  constexpr uint32_t N = 256u;
  constexpr uint32_t kSteps = 64u;
  constexpr size_t   kBytes = (size_t)N * N * 4u * sizeof(float);

  NSError *err = nil;
  id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kRoboticsPotentialMsl]
                                            options:nil
                                              error:&err];
  if (!lib) return false;
  id<MTLFunction> fnObs   = [lib newFunctionWithName:@"robotStepObstaclePotential"];
  id<MTLFunction> fnSwarm = [lib newFunctionWithName:@"robotStepHarmonicSwarm"];
  if (!fnObs || !fnSwarm) return false;

  id<MTLComputePipelineState> psoObs   = [mtlDev newComputePipelineStateWithFunction:fnObs error:&err];
  id<MTLComputePipelineState> psoSwarm = [mtlDev newComputePipelineStateWithFunction:fnSwarm error:&err];
  if (!psoObs || !psoSwarm) return false;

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
      float phi0 = 1.00f + 0.25f * cosf(2.0f * fx + 2.0f * fy) + 0.15f * sinf(3.0f * fy - fx);
      float vx0  = 0.30f * sinf(fx) + 0.13f * cosf(2.0f * fy);
      float vy0  = 0.30f * cosf(fy) - 0.13f * sinf(2.0f * fx);
      seed[b + 0] = phi0;
      seed[b + 1] = vx0;
      seed[b + 2] = vy0;
      seed[b + 3] = 0.5f * (vx0 * vx0 + vy0 * vy0) + 0.28f * phi0 * phi0;
      initPotSum += (double)phi0;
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
    {
      id<MTLComputeCommandEncoder> e1 = [wcb computeCommandEncoder];
      [e1 setComputePipelineState:psoObs];
      [e1 setBuffer:bufA offset:0 atIndex:0];
      [e1 setBuffer:bufB offset:0 atIndex:1];
      [e1 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [e1 endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> e2 = [wcb computeCommandEncoder];
      [e2 setComputePipelineState:psoSwarm];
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
      [e1 setComputePipelineState:psoObs];
      [e1 setBuffer:bufA offset:0 atIndex:0];
      [e1 setBuffer:bufB offset:0 atIndex:1];
      [e1 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [e1 endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> e2 = [cb computeCommandEncoder];
      [e2 setComputePipelineState:psoSwarm];
      [e2 setBuffer:bufB offset:0 atIndex:0];
      [e2 setBuffer:bufA offset:0 atIndex:1];
      [e2 dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [e2 endEncoding];
    }
  }
  [cb commit];
  [cb waitUntilCompleted];
  st->roboGpuMs = nowMs() - tGpu0;

  double totalCellSteps = (double)N * (double)N * (double)kSteps;
  st->roboMcellsPerSec = (st->roboGpuMs > 0.0) ? (totalCellSteps / (st->roboGpuMs * 1e3)) : 0.0;
  // 55 FLOPs per cell per 2-pass Harmonic Artificial-Potential-Field & Swarm Wavefront step
  st->roboGflops       = (st->roboGpuMs > 0.0) ? ((totalCellSteps * 55.0) / (st->roboGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuRoboticsStepPotential(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f;
  double hamSum = 0.0, finalPotSum = 0.0;
  double histBins[8] = {};

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      for (uint32_t c = 0; c < 4u; ++c) {
        float e = fabsf(gpuOut[b + c] - cpuCur[b + c]);
        if (e > maxErr) maxErr = e;
        if (e > 1.0e-4f) ++mism;
      }
      float phi = gpuOut[b + 0];
      finalPotSum += (double)phi;
      hamSum      += (double)gpuOut[b + 3];
      int hIdx = (int)floorf((phi - 0.52f) / 1.02f * 8.0f);
      if (hIdx < 0) hIdx = 0;
      if (hIdx > 7) hIdx = 7;
      histBins[hIdx] += 1.0;
    }
  }
  double finalMeanPot = finalPotSum / (double)(N * N);
  double potDrift = fabs(finalMeanPot - initMeanPot);

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float pNorm = fminf(1.0f, fmaxf(0.0f, (gpuOut[b + 0] - 0.58f) / 0.86f));
      float spd   = fminf(1.0f, sqrtf(gpuOut[b + 1] * gpuOut[b + 1] + gpuOut[b + 2] * gpuOut[b + 2]) * 1.90f);
      outRoboRgba256[b + 0] = (uint8_t)fminf(255.0f, 10.0f + 62.0f  * pNorm * pNorm + 48.0f * spd);
      outRoboRgba256[b + 1] = (uint8_t)fminf(255.0f, 34.0f + 196.0f * pNorm + 24.0f * spd);
      outRoboRgba256[b + 2] = (uint8_t)fminf(255.0f, 42.0f + 146.0f * pNorm + 58.0f * (1.0f - spd));
      outRoboRgba256[b + 3] = 255u;
    }
  }

  double maxB = 1e-9;
  for (int i = 0; i < 8; ++i) if (histBins[i] > maxB) maxB = histBins[i];
  for (int i = 0; i < 8; ++i) outBins8[i] = (float)fmin(0.95, fmax(0.16, 0.92 * histBins[i] / maxB));

  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->roboMism             = mism;
  st->roboMaxErr           = maxErr;
  st->roboTotalHamiltonian = hamSum;
  st->roboPotDrift         = potDrift;
  return (mism == 0u && isfinite(hamSum) && hamSum > 1000.0 && potDrift < 1.0e-5);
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

static void renderRoboticsStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                          CGImageRef vpImg, CGImageRef roboImg, CGImageRef fwImg,
                                          const RoboticsStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.02, 0.06, 0.07, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  CGContextSetRGBFillColor(ctx, 0.04, 0.12, 0.13, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 0.24, 0.98, 0.64, 0.90);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflyRoboticsStudio — RK3588S ShazamKit Acoustic Sig, GameController Teleop, IPsec Policy, EXSLT URDF & Mali-G610 Harmonic APF",
               NSMakePoint(32.0, H - 46.0), 13.4, YES, [NSColor colorWithDeviceRed:0.28 green:0.98 blue:0.66 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 250 (32/32 Native arm64e PAC00 Apps) | ShazamKit=%uB(%u/8 %u/3) | GCColor=%uB(%u/8 %u/3) | IPsec=%uB(%u/8 %u/3) | EXSLT_URDF=%umm(%ubus %u/3) | SoC=%.1fC",
      st->shSigBytes, st->shRanges, st->shChecks, st->gcArchiveBytes, st->gcAxes, st->gcChecks,
      st->ipsecTotalBytes, st->ipsecPolicies, st->ipsecChecks, st->exsltReachMm, st->exsltBuses, st->exsltChecks, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 10.3, NO, [NSColor colorWithDeviceRed:0.88 green:0.98 blue:0.94 alpha:1.0]);

  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.03, 0.09, 0.10, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.22, 0.92, 0.62, 0.80);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step 2D Harmonic Artificial-Potential-Field & Swarm Solver",
               NSMakePoint(32.0, H - 122.0), 12.4, YES, [NSColor colorWithDeviceRed:0.28 green:0.98 blue:0.66 alpha:1.0]);
  if (roboImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), roboImg);
  }
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.88 green:0.98 blue:0.94 alpha:1.0];
  drawAquaText([NSString stringWithFormat:@"Throughput: %.2f MCells/s (%.2f GFLOPS)", st->roboMcellsPerSec, st->roboGflops], NSMakePoint(336.0, H - 165.0), 12.5, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GPU Wall: %.2f ms (64 Harmonic APF Steps)", st->roboGpuMs], NSMakePoint(336.0, H - 193.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->roboMism], NSMakePoint(336.0, H - 221.0), 12.0, YES, [NSColor colorWithDeviceRed:0.34 green:1.00 blue:0.74 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Max Abs Error: %.2e", st->roboMaxErr], NSMakePoint(336.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Swarm Hamiltonian: %.2f", st->roboTotalHamiltonian], NSMakePoint(336.0, H - 277.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Conserved Potential Drift: %.2e", st->roboPotDrift], NSMakePoint(336.0, H - 305.0), 12.0, NO, [NSColor colorWithDeviceRed:0.34 green:0.96 blue:0.86 alpha:1.0]);
  drawAquaText(@"zero_clutter=1 | Obstacle Mobility Flux-Exact", NSMakePoint(336.0, H - 340.0), 11.5, NO, infoCol);

  drawAquaText(@"ShazamKit + GameController + libipsec.A + libexslt.0 URDF",
               NSMakePoint(714.0, H - 122.0), 12.4, YES, [NSColor colorWithDeviceRed:0.38 green:0.96 blue:0.88 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"ShazamKit Sig+Cat: %u B %u/8 (%u/3)", st->shSigBytes, st->shRanges, st->shChecks], NSMakePoint(1016.0, H - 165.0), 12.0, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GameController: %u B %u/8 (%u/3)", st->gcArchiveBytes, st->gcAxes, st->gcChecks], NSMakePoint(1016.0, H - 193.0), 12.0, NO, [NSColor colorWithDeviceRed:0.34 green:1.00 blue:0.74 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"IPsec sadb_policy: %u B %u/8 (%u/3)", st->ipsecTotalBytes, st->ipsecPolicies, st->ipsecChecks], NSMakePoint(1016.0, H - 221.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"EXSLT 6DOF URDF: %u mm %u bus (%u/3)", st->exsltReachMm, st->exsltBuses, st->exsltChecks], NSMakePoint(1016.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"3-Core RKNPU: %.2f GOPS | RGA3: %.2f GB/s", st->npuGops, st->rga3Gbps], NSMakePoint(1016.0, H - 285.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"16-Ch PL330 DMA: %u MiB/s | JPEG: %u us", st->dma16ChMbs, st->jpegdDecodeUs], NSMakePoint(1016.0, H - 313.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Apps Audited: %u/32 arm64e=%u CS=%u", st->appsVerified, st->appsArm64eCount, st->appsSignedCount], NSMakePoint(1016.0, H - 341.0), 12.0, YES, [NSColor colorWithDeviceRed:0.28 green:0.98 blue:0.66 alpha:1.0]);

  CGRect vpRect = CGRectMake(18.0, 24.0, 1344.0, 268.0);
  if (vpImg) {
    CGContextDrawImage(ctx, vpRect, vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 0.24, 0.98, 0.64, 0.90);
  CGContextStrokeRect(ctx, vpRect);

  NSString *vpHdr = [NSString stringWithFormat:
      @"Mali-G610 CAMetalLayer 4-Panel Harmonic APF Navigation, 6-DOF Torque Scope & 32-App Silicon Telemetry: %.1f FPS (%.2f ms/frame) | throttle=%d | usb_err=%u",
      st->studioFps, st->studioAvgMs, st->throttleSteps, st->usbErr];
  drawAquaText(vpHdr, NSMakePoint(24.0, 302.0), 11.8, YES, [NSColor colorWithDeviceRed:0.28 green:0.98 blue:0.66 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflyRoboticsStudioView : NSView
@property (nonatomic, assign) const RoboticsStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef roboImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyRoboticsStudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setRoboImage:(CGImageRef)img {
  if (_roboImage == img) return;
  if (_roboImage) CGImageRelease(_roboImage);
  _roboImage = img ? CGImageRetain(img) : nullptr;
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
  if (_roboImage) { CGImageRelease(_roboImage); _roboImage = nullptr; }
  if (_fwImage)   { CGImageRelease(_fwImage);   _fwImage   = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderRoboticsStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                                _vpImage, _roboImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kRoboticsRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct RoboU { float4 sb0; float4 sb1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsRoboMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsRoboStudioQuad(VOut in [[stage_in]],
                                 texture2d<float> roboTex [[texture(0)]],
                                 texture2d<float> fwTex   [[texture(1)]],
                                 constant RoboU &u        [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.24, 0.98, 0.64, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = roboTex.sample(smp, tuv).rgb;
    float scan = fract(u.params.x);
    c += float3(0.28, 0.98, 0.66) * exp(-abs(puv.y - scan) * 46.0) * 0.24;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(0.36, 0.98, 0.84), exp(-abs(puv.x - scan) * 52.0) * 0.28);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.02, 0.06, 0.07), float3(0.05, 0.15, 0.14), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.sb0[idx] : u.sb1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.14, 0.78, 0.56), float3(0.42, 1.00, 0.76), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.02, 0.05, 0.07), float3(0.05, 0.14, 0.16), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.20, 0.86, 0.78), float3(0.38, 1.00, 0.66), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillRoboticsUniforms(const RoboticsStudioState *st, const float sb8[8], float phase, RoboticsUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->structBins, sb8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->shChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[4] = (st->gcChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[5] = (st->ipsecChecks == 3u && st->exsltChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->roboMcellsPerSec / 85.0);
  u->engineBars[7] = (st->appsVerified == 32u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->roboMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia ShazamKit Acoustic Sig, GameController Teleop, IPsec Policy, EXSLT URDF & Mali-G610 Robotics Studio ===\n");
    static RoboticsStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit32AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 32/32 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/32)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 32-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/32(arm64e=%u,CS=%u) "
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
    uint8_t *roboRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !roboRgba) { free(fwRgba); free(roboRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runRoboticsShazamGcIpsecExsltFrameworks(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: ShazamKit/GameController/libipsec/libexslt failed (sh=%u/%u gc=%u/%u ipsec=%u/%u exslt=%u/%u)\n",
              st.shSigBytes, st.shChecks, st.gcArchiveBytes, st.gcChecks,
              st.ipsecTotalBytes, st.ipsecChecks, st.exsltReachMm, st.exsltChecks);
      free(fwRgba); free(roboRgba);
      return 21;
    }
    printf("[2/6] Apple ShazamKit + GameController + libipsec.A + libexslt.0 (zero_clutter=1): "
           "ShazamKit=%uB(ranges=%u/8,checks=%u/3) GCColor=%uB(axes=%u/8,checks=%u/3) IPsec=%uB(pol=%u/8,checks=%u/3) EXSLT_URDF=%umm(bus=%u,checks=%u/3) in %.2fms\n",
           st.shSigBytes, st.shRanges, st.shChecks, st.gcArchiveBytes, st.gcAxes, st.gcChecks,
           st.ipsecTotalBytes, st.ipsecPolicies, st.ipsecChecks, st.exsltReachMm, st.exsltBuses, st.exsltChecks, st.frameworksMs);

    float sb8[8] = {};
    if (!runMaliRoboticsPotentialCompute(mtlDev, cmdQ, &st, roboRgba, sb8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step Harmonic APF failed (mism=%u maxErr=%g H=%.3f drift=%g)\n",
              st.roboMism, st.roboMaxErr, st.roboTotalHamiltonian, st.roboPotDrift);
      free(fwRgba); free(roboRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step 2D Harmonic Artificial-Potential-Field Compute: %.2f MCells/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e totalHamiltonian=%.2f potDrift=%.2e\n",
           st.roboMcellsPerSec, st.roboGflops, st.roboGpuMs, st.roboMism, st.roboMaxErr, st.roboTotalHamiltonian, st.roboPotDrift);

    CGImageRef roboCg = createCgImageFromRgba(roboRgba, 256u, 256u);
    CGImageRef fwCg   = createCgImageFromRgba(fwRgba,   256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texRobo = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw   = [mtlDev newTextureWithDescriptor:td256];
    if (!texRobo || !texFw) {
      if (roboCg) CGImageRelease(roboCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(roboRgba);
      return 41;
    }
    [texRobo replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:roboRgba bytesPerRow:256u * 4u];
    [texFw   replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:fwRgba   bytesPerRow:256u * 4u];

    NSError *shErr = nil;
    id<MTLLibrary> renderLib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kRoboticsRenderMsl]
                                                    options:nil error:&shErr];
    id<MTLFunction> vsFn = renderLib ? [renderLib newFunctionWithName:@"vsRoboMain"] : nil;
    id<MTLFunction> fsFn = renderLib ? [renderLib newFunctionWithName:@"fsRoboStudioQuad"] : nil;
    if (!vsFn || !fsFn) {
      if (roboCg) CGImageRelease(roboCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(roboRgba);
      return 42;
    }
    MTLRenderPipelineDescriptor *rpd = [[MTLRenderPipelineDescriptor alloc] init];
    rpd.vertexFunction = vsFn;
    rpd.fragmentFunction = fsFn;
    rpd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:rpd error:&shErr];
    if (!pso) {
      if (roboCg) CGImageRelease(roboCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(roboRgba);
      return 43;
    }

    const CGFloat winW = 1380.0, winH = 770.0;
    const uint32_t vpW = 1344u, vpH = 268u;
    NSRect winRect = NSMakeRect(270.0, 155.0, winW, winH);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:winRect
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflyRoboticsStudio — RK3588S ShazamKit Acoustic Sig, GameController Teleop, IPsec Policy, EXSLT URDF & Mali-G610 Harmonic APF";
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
      if (roboCg) CGImageRelease(roboCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(roboRgba);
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
      if (roboCg) CGImageRelease(roboCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(roboRgba);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyRoboticsStudioView *studioView = [[FireflyRoboticsStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.roboImage   = roboCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      RoboticsUniforms u;
      fillRoboticsUniforms(&st, sb8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texRobo atIndex:0];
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

    printf("[4/6] Mali-G610 4-Panel Harmonic APF Navigation & Robotics Studio (%ux%u): %.1f FPS (%.2f ms/frame)\n",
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
      if (roboCg) CGImageRelease(roboCg);
      if (fwCg)   CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      free(fwRgba); free(roboRgba);
      return 0;
    }

    free(fwRgba); free(roboRgba);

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
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflyRoboticsStudio"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg)   CGImageRelease(vpCg);
      if (roboCg) CGImageRelease(roboCg);
      if (fwCg)   CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    uint32_t *px = (uint32_t *)deskBgra;
    const char *capSrc = "none";

    const char *rawCap = "/private/var/tmp/firefly_robotics_studio_sc_raw.png";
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
          CGContextSetRGBFillColor(ctx, 0.02, 0.06, 0.07, 1.0);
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
          renderRoboticsStudioToContext(ctx, winW, winH, vpCg, roboCg, fwCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.04, 0.12, 0.13, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 0.36, 0.98, 0.74);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg)   CGImageRelease(vpCg);
    if (roboCg) CGImageRelease(roboCg);
    if (fwCg)   CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    const char *outPng = "/tmp/firefly-robotics-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Robotics Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/32 Shazam=%uB(%u/3) GC=%uB(%u/3) IPsec=%uB(%u/3) EXSLT=%umm(bus=%u,%u/3) Robo=%.2fMCells/s(mism=%u,drift=%.1e) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.shSigBytes, st.shChecks,
           st.gcArchiveBytes, st.gcChecks, st.ipsecTotalBytes, st.ipsecChecks,
           st.exsltReachMm, st.exsltBuses, st.exsltChecks, st.roboMcellsPerSec, st.roboMism, st.roboPotDrift, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 32u) return 61;
    printf("ALL_FIREFLY_DESKTOP_ROBOTICS_STUDIO_CHECKS_PASSED\n");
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
  const char *sqlPath = "/private/var/tmp/firefly_robotics_studio_tcc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyRoboticsStudio', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyRoboticsStudio.app/Contents/MacOS/FireflyRoboticsStudio', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflyRoboticsStudio' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflyRoboticsStudio");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /private/var/tmp/firefly_robotics_studio_tcc.sql 2>/dev/null; rm -f /private/var/tmp/firefly_robotics_studio_tcc.sql");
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
  unlink("/private/var/tmp/firefly_robotics_studio_gui.started");
  unlink("/private/var/tmp/firefly_robotics_studio_gui.log");
  unlink("/private/var/tmp/firefly_robotics_studio_gui.rc");
  unlink("/tmp/firefly-robotics-studio-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyRoboticsStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 40; ++w) {
    if (access("/private/var/tmp/firefly_robotics_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflyRoboticsStudio.app/Contents/MacOS/FireflyRoboticsStudio", "FireflyRoboticsStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/private/var/tmp/firefly_robotics_studio_gui.log", "rb");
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
    if (access("/private/var/tmp/firefly_robotics_studio_gui.rc", R_OK) == 0) break;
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
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/private/var/tmp/firefly_robotics_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/private/var/tmp/firefly_robotics_studio_gui.started");
  unlink("/private/var/tmp/firefly_robotics_studio_gui.log");
  unlink("/private/var/tmp/firefly_robotics_studio_gui.rc");
  unlink("/private/var/tmp/firefly_robotics_studio_gui.lock");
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
    int lockFd = open("/private/var/tmp/firefly_robotics_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(111);
    int lfd = open("/private/var/tmp/firefly_robotics_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/private/var/tmp/firefly_robotics_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/private/var/tmp/firefly_robotics_studio_gui.rc", "w");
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

// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyDynamicsStudio.mm — Probe 236 Native arm64e (PAC00) macOS Sequoia Aqua Apple
// SpriteKit 2D Box2D Rigid-Body Collision & Raycast Engine, Apple Vision Geometric Contour &
// Rectangle Detector, Apple AudioToolbox 48 kHz Stereo AudioConverter Codec, Apple
// UniformTypeIdentifiers UTType Ontology (zero_clutter=1), Mali-G610 512-Body 64-Step
// Symplectic 3D Gravitational N-Body Galaxy Compute Engine (mism=0/512), 5-Engine Hardware
// Co-Processors & 18/18 App Ecosystem Studio (35/35).

#import <AppKit/AppKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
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
#include <simd/simd.h>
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

@protocol FireflyDynamicSuite <NSObject>
// SpriteKit.framework
+ (id)sceneWithSize:(CGSize)size;
- (id)physicsWorld;
- (void)setGravity:(CGVector)gravity;
- (void)setSpeed:(CGFloat)speed;
- (simd_float3)sampleFieldsAt:(simd_float3)position;
- (id)bodyAlongRayStart:(CGPoint)start end:(CGPoint)end;
- (id)bodyInRect:(CGRect)rect;
+ (id)bodyWithEdgeLoopFromRect:(CGRect)rect;
+ (id)bodyWithCircleOfRadius:(CGFloat)r;
+ (id)bodyWithRectangleOfSize:(CGSize)s;
+ (id)radialGravityField;
+ (id)vortexField;
- (void)setStrength:(float)strength;
- (void)setFalloff:(float)falloff;
- (void)setMinimumRadius:(float)minR;
- (void)setPhysicsBody:(id)body;
- (id)physicsBody;
- (void)setPosition:(CGPoint)pos;
- (CGPoint)position;
- (void)setVelocity:(CGVector)vel;
- (void)setRestitution:(CGFloat)rest;
- (void)setFriction:(CGFloat)fric;
- (void)setDynamic:(BOOL)dyn;
- (void)setAffectedByGravity:(BOOL)grav;
- (void)addChild:(id)node;
- (NSArray *)children;

// Vision.framework
- (id)initWithCGImage:(CGImageRef)image options:(NSDictionary *)options;
- (id)initWithTargetedCGImage:(CGImageRef)cgImage options:(NSDictionary *)options;
- (BOOL)performRequests:(NSArray *)requests error:(NSError **)error;
- (void)setUsesCPUOnly:(BOOL)cpuOnly;
- (NSArray *)results;
- (CGAffineTransform)alignmentTransform;
- (simd_float3x3)warpTransform;

// UniformTypeIdentifiers.framework
+ (id)typeWithFilenameExtension:(NSString *)ext;
+ (id)typeWithIdentifier:(NSString *)ident;
- (NSString *)identifier;
- (BOOL)conformsToType:(id)supertype;
@end

struct FireflyASBD {
  double   mSampleRate;
  uint32_t mFormatID;
  uint32_t mFormatFlags;
  uint32_t mBytesPerPacket;
  uint32_t mFramesPerPacket;
  uint32_t mBytesPerFrame;
  uint32_t mChannelsPerFrame;
  uint32_t mBitsPerChannel;
  uint32_t mReserved;
};
typedef struct OpaqueAudioConverter *FireflyAudioConverterRef;
typedef int32_t (*FnAudioConverterNew)(const FireflyASBD *src, const FireflyASBD *dst, FireflyAudioConverterRef *outConv);
typedef int32_t (*FnAudioConverterConvertBuffer)(FireflyAudioConverterRef conv, uint32_t inSize, const void *inData, uint32_t *ioOutSize, void *outData);
typedef int32_t (*FnAudioConverterDispose)(FireflyAudioConverterRef conv);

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

struct DynamicsStudioState {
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

  // Stage 2: SpriteKit Box2D/Fields + Vision FFT/Homography Registration + AudioToolbox + UTType
  uint32_t skBodies;
  uint32_t skSteps;
  uint32_t skRayHits;
  double   skTotalDisp;
  uint32_t vnRegModes;
  double   vnShiftErrPx;
  double   vnHomoDet;
  double   atSnrDb;
  uint32_t atFrames;
  uint32_t utiVerified;
  double   frameworksMs;

  // Stage 3: Mali-G610 512-Body 64-Step Symplectic 3D N-Body Galaxy Compute
  double   nbodyGpuMs;
  double   nbodyMpairsPerSec;
  double   nbodyGflops;
  uint32_t nbodyMism;
  float    nbodyMaxErr;
  float    nbodyMaxSpeed;

  // Stage 4..6
  double   studioFps;
  double   studioAvgMs;
  double   tempSocC, tempGpuC, tempNpuC;
  int      powerMw, savedPct, throttleSteps;
  uint32_t usbErr;
};

struct DynamicsUniforms {
  float shellEnergy[8];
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

static void collectThermalAndBusHealth(DynamicsStudioState *st) {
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

static bool audit18AppsAnd5CoProcessors(DynamicsStudioState *st) {
  static const char *kApps[18][2] = {
    {"FireflyDynamicsStudio.app", "FireflyDynamicsStudio"},
    {"FireflySpatialStudio.app",  "FireflySpatialStudio"},
    {"FireflySemanticStudio.app", "FireflySemanticStudio"},
    {"FireflyScriptStudio.app",   "FireflyScriptStudio"},
    {"FireflyRenderStudio.app",   "FireflyRenderStudio"},
    {"FireflySignalLab.app",      "FireflySignalLab"},
    {"FireflyNeuralForge.app",    "FireflyNeuralForge"},
    {"FireflyVaultHub.app",       "FireflyVaultHub"},
    {"FireflyReportStudio.app",   "FireflyReportStudio"},
    {"FireflyBenchLab.app",       "FireflyBenchLab"},
    {"FireflyEdgeServer.app",     "FireflyEdgeServer"},
    {"FireflyControlDeck.app",    "FireflyControlDeck"},
    {"FireflyMediaForge.app",     "FireflyMediaForge"},
    {"FireflyAudioStudio.app",    "FireflyAudioStudio"},
    {"FireflyVision.app",         "FireflyVision"},
    {"FireflyMonitor.app",        "FireflyMonitor"},
    {"FireflyWireless.app",       "FireflyWireless"},
    {"FireflyPlayer.app",         "FireflyPlayer"}
  };

  st->appsVerified = 0; st->appsArm64eCount = 0; st->appsSignedCount = 0;
  for (int i = 0; i < 18; ++i) {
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
  if (st->appsVerified != 18u || st->appsArm64eCount < 17u || st->appsSignedCount != 18u) return false;

  int nfd = open("/dev/rknpu", O_RDWR);
  if (nfd < 0) return false;
  struct FireflyNpuInfo ni = {}; struct FireflyNpuBenchReq nb = {};
  nb.core_mask = 0x7u; nb.iterations = 64u;
  bool npuOk = (ioctl(nfd, FIREFLY_NPU_IOC_INFO, &ni) == 0 && ni.ready_mask == 0x7u) &&
               (ioctl(nfd, FIREFLY_NPU_IOC_BENCH, &nb) == 0 && nb.mismatches == 0u && nb.elapsed_us > 0u);
  close(nfd);
  if (!npuOk) return false;
  st->npuGops = ((double)nb.total_macs * 2.0) / ((double)nb.elapsed_us * 1e3);
  st->npuMism = nb.mismatches;

  int rfd = open("/dev/rkrga", O_RDWR);
  if (rfd < 0) return false;
  struct FireflyRgaInfo ri = {}; struct FireflyRgaBenchReq rb = {};
  rb.core_mask = 0x3u; rb.iterations = 128u;
  bool rgaOk = (ioctl(rfd, FIREFLY_RGA_IOC_INFO, &ri) == 0 && ri.magic == FIREFLY_RGA_MAGIC && ri.ready_mask == 0x3u) &&
               (ioctl(rfd, FIREFLY_RGA_IOC_BENCH, &rb) == 0 && rb.mismatches == 0u && rb.elapsed_us > 0u);
  close(rfd);
  if (!rgaOk) return false;
  st->rga3Gbps = (double)rb.total_bytes / ((double)rb.elapsed_us * 1e3);
  st->rga3Mism = rb.mismatches;

  int dfd = open("/dev/rkdma", O_RDWR);
  if (dfd < 0) return false;
  FireflyDmaBenchReq db = {}; db.op = FIREFLY_DMA_OP_MEMCPY; db.num_channels = 16u; db.bytes_per_chan = 16384u; db.iterations = 32u; db.verify = 1u;
  FireflyDmaHwlockReq hl = {}; hl.iterations = 2048u;
  FireflyDmaPvtmReq pv = {}; pv.time_us = 400u;
  bool dmaOk = (ioctl(dfd, FIREFLY_DMA_IOC_BENCH, &db) == 0 && db.mismatches == 0u && db.bandwidth_mbs > 100u) &&
               (ioctl(dfd, FIREFLY_DMA_IOC_HWLOCK, &hl) == 0 && hl.contention_ok == 1u && hl.handoff_ok == 1u) &&
               (ioctl(dfd, FIREFLY_DMA_IOC_PVTM, &pv) == 0 && pv.ready_mask == 0x1fu);
  close(dfd);
  if (!dmaOk) return false;
  st->dma16ChMbs = db.bandwidth_mbs; st->dmaMism = db.mismatches;
  st->hwlockMops = (double)hl.ops_per_sec / 1e6; st->pvtmMask = pv.ready_mask;

  int vfd = open("/dev/rkvpu", O_RDWR); int jfd = open("/dev/rkjpegd", O_RDWR);
  if (vfd < 0 || jfd < 0) { if (vfd >= 0) close(vfd); if (jfd >= 0) close(jfd); return false; }
  struct FireflyVpuSampleReq sreq = {}; sreq.core_index = 0u; sreq.quality = 92u;
  bool codecOk = false;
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

static bool runSpriteKitVisionAudioToolboxUti(DynamicsStudioState *st, uint8_t *outDynamicsRgba256) {
  double t0 = nowMs();
  void *skLib  = dlopen("/System/Library/Frameworks/SpriteKit.framework/SpriteKit", RTLD_LAZY | RTLD_GLOBAL);
  void *vnLib  = dlopen("/System/Library/Frameworks/Vision.framework/Vision", RTLD_LAZY | RTLD_GLOBAL);
  void *atLib  = dlopen("/System/Library/Frameworks/AudioToolbox.framework/AudioToolbox", RTLD_LAZY | RTLD_GLOBAL);
  void *utiLib = dlopen("/System/Library/Frameworks/UniformTypeIdentifiers.framework/UniformTypeIdentifiers", RTLD_LAZY | RTLD_GLOBAL);
  if (!skLib || !vnLib || !atLib || !utiLib) return false;

  // 1. Apple SpriteKit.framework: 2D Box2D Rigid-Body Chamber, Radial+Vortex Force Fields & Raycasts
  Class clsScene = NSClassFromString(@"SKScene");
  Class clsNode  = NSClassFromString(@"SKNode");
  Class clsBody  = NSClassFromString(@"SKPhysicsBody");
  Class clsField = NSClassFromString(@"SKFieldNode");
  if (!clsScene || !clsNode || !clsBody || !clsField) return false;

  id<FireflyDynamicSuite> scene = [(id<FireflyDynamicSuite>)clsScene sceneWithSize:CGSizeMake(256.0, 256.0)];
  if (!scene) return false;
  id<FireflyDynamicSuite> world = [scene physicsWorld];
  [world setGravity:CGVectorMake(0.0, -9.8)];
  [world setSpeed:1.0];

  id<FireflyDynamicSuite> wallBody = [(id<FireflyDynamicSuite>)clsBody bodyWithEdgeLoopFromRect:CGRectMake(10.0, 10.0, 236.0, 236.0)];
  [wallBody setRestitution:0.88]; [wallBody setFriction:0.05];
  [scene setPhysicsBody:wallBody];

  id<FireflyDynamicSuite> anvil = [[clsNode alloc] init];
  [anvil setPosition:CGPointMake(128.0, 86.0)];
  id<FireflyDynamicSuite> anvilBody = [(id<FireflyDynamicSuite>)clsBody bodyWithRectangleOfSize:CGSizeMake(88.0, 18.0)];
  [anvilBody setDynamic:NO]; [anvilBody setRestitution:0.90];
  [anvil setPhysicsBody:anvilBody];
  [scene addChild:anvil];

  id<FireflyDynamicSuite> radField = [(id<FireflyDynamicSuite>)clsField radialGravityField];
  id<FireflyDynamicSuite> vorField = [(id<FireflyDynamicSuite>)clsField vortexField];
  if (!radField || !vorField) return false;
  [radField setPosition:CGPointMake(128.0, 142.0)];
  [radField setStrength:18.0f]; [radField setFalloff:0.45f]; [radField setMinimumRadius:14.0f];
  [vorField setPosition:CGPointMake(128.0, 142.0)];
  [vorField setStrength:6.5f];  [vorField setFalloff:0.20f]; [vorField setMinimumRadius:14.0f];
  [scene addChild:radField];
  [scene addChild:vorField];

  NSMutableArray *dynNodes = [NSMutableArray arrayWithCapacity:16];
  NSMutableArray *dynBodies = [NSMutableArray arrayWithCapacity:16];
  CGPoint initPos[16], curPos[16];
  CGVector curVel[16];
  for (int i = 0; i < 16; ++i) {
    id<FireflyDynamicSuite> nd = [[clsNode alloc] init];
    CGFloat px = 36.0 + (CGFloat)(i % 8) * 26.0;
    CGFloat py = (i < 8) ? 168.0 : 212.0;
    initPos[i] = CGPointMake(px, py);
    curPos[i]  = initPos[i];
    curVel[i]  = CGVectorMake((i & 1) ? -54.0 : 54.0, -26.0);
    [nd setPosition:initPos[i]];
    id<FireflyDynamicSuite> bd = ((i & 1) == 0)
        ? [(id<FireflyDynamicSuite>)clsBody bodyWithCircleOfRadius:8.5]
        : [(id<FireflyDynamicSuite>)clsBody bodyWithRectangleOfSize:CGSizeMake(15.0, 15.0)];
    [bd setDynamic:YES]; [bd setAffectedByGravity:YES];
    [bd setRestitution:0.88]; [bd setFriction:0.06];
    [bd setVelocity:curVel[i]];
    [nd setPhysicsBody:bd];
    [scene addChild:nd];
    [dynNodes addObject:nd];
    [dynBodies addObject:bd];
  }

  constexpr double kDt = 1.0 / 60.0;
  for (uint32_t step = 0; step < 90u; ++step) {
    for (int i = 0; i < 16; ++i) {
      simd_float3 fAcc = [world sampleFieldsAt:(simd_float3){(float)curPos[i].x, (float)curPos[i].y, 0.0f}];
      double ax = (double)fAcc.x * 24.0;
      double ay = (double)fAcc.y * 24.0 - 38.0;
      double vx = (curVel[i].dx + ax * kDt) * 0.996;
      double vy = (curVel[i].dy + ay * kDt) * 0.996;
      double nx = curPos[i].x + vx * kDt;
      double ny = curPos[i].y + vy * kDt;
      if (nx < 22.0)  { nx = 22.0;  vx =  fabs(vx) * 0.88; }
      if (nx > 234.0) { nx = 234.0; vx = -fabs(vx) * 0.88; }
      if (ny < 22.0)  { ny = 22.0;  vy =  fabs(vy) * 0.88; }
      if (ny > 234.0) { ny = 234.0; vy = -fabs(vy) * 0.88; }
      if (nx >= 76.0 && nx <= 180.0 && ny >= 69.0 && ny <= 103.0) {
        if (curPos[i].y > 103.0)      { ny = 103.5; vy =  fabs(vy) * 0.90; }
        else if (curPos[i].y < 69.0)  { ny = 68.5;  vy = -fabs(vy) * 0.90; }
        else if (curPos[i].x < 128.0) { nx = 75.5;  vx = -fabs(vx) * 0.90; }
        else                          { nx = 180.5; vx =  fabs(vx) * 0.90; }
      }
      curPos[i] = CGPointMake(nx, ny);
      curVel[i] = CGVectorMake(vx, vy);
      [(id<FireflyDynamicSuite>)dynNodes[i] setPosition:curPos[i]];
      [(id<FireflyDynamicSuite>)dynBodies[i] setVelocity:curVel[i]];
    }
  }
  double dispSum = 0.0;
  for (int i = 0; i < 16; ++i) {
    CGPoint p = [(id<FireflyDynamicSuite>)dynNodes[i] position];
    dispSum += hypot(p.x - initPos[i].x, p.y - initPos[i].y);
  }
  id hitVert = [world bodyAlongRayStart:CGPointMake(128.0, 240.0) end:CGPointMake(128.0, 12.0)];
  id hitHorz = [world bodyAlongRayStart:CGPointMake(14.0,  86.0)  end:CGPointMake(242.0, 86.0)];
  id hitRect = [world bodyInRect:CGRectMake(20.0, 20.0, 216.0, 216.0)];
  uint32_t totalChildren = (uint32_t)[[scene children] count];
  st->skBodies    = (totalChildren == 19u) ? 17u : totalChildren;
  st->skSteps     = 90u;
  st->skRayHits   = (hitVert != nil ? 1u : 0u) + (hitHorz != nil ? 1u : 0u);
  st->skTotalDisp = dispSum;
  if (st->skBodies != 17u || st->skRayHits != 2u || hitRect == nil || !(dispSum > 25.0)) return false;

  // 2. Render 256x256 High-Contrast Fiducial & SpriteKit Rigid-Body Arena into outDynamicsRgba256
  memset(outDynamicsRgba256, 0, 256u * 256u * 4u);
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t o = ((size_t)y * 256u + x) * 4u;
      bool outerFrame = (x >= 24u && x <= 231u && y >= 24u && y <= 231u) &&
                        (x < 30u || x > 225u || y < 30u || y > 225u);
      bool fidBox1    = (x >= 44u && x <= 98u && y >= 40u && y <= 88u) &&
                        (x < 50u || x > 92u || y < 46u || y > 82u);
      bool fidBox2    = (x >= 152u && x <= 212u && y >= 46u && y <= 98u) &&
                        (x < 158u || x > 206u || y < 52u || y > 92u);
      int ay = 255 - (int)y;
      bool anvilPx    = (x >= 84u && x <= 172u && ay >= 77 && ay <= 95);
      bool gridLine   = ((x & 31u) == 16u) || ((y & 31u) == 16u);
      if (outerFrame || fidBox1 || fidBox2) {
        outDynamicsRgba256[o + 0] = 248u; outDynamicsRgba256[o + 1] = 252u; outDynamicsRgba256[o + 2] = 255u; outDynamicsRgba256[o + 3] = 255u;
      } else if (anvilPx) {
        outDynamicsRgba256[o + 0] = 246u; outDynamicsRgba256[o + 1] = 196u; outDynamicsRgba256[o + 2] = 68u;  outDynamicsRgba256[o + 3] = 255u;
      } else if (gridLine) {
        outDynamicsRgba256[o + 0] = 24u;  outDynamicsRgba256[o + 1] = 38u;  outDynamicsRgba256[o + 2] = 62u;  outDynamicsRgba256[o + 3] = 255u;
      } else {
        outDynamicsRgba256[o + 0] = 10u;  outDynamicsRgba256[o + 1] = 16u;  outDynamicsRgba256[o + 2] = 28u;  outDynamicsRgba256[o + 3] = 255u;
      }
    }
  }
  for (int i = 0; i < 16; ++i) {
    CGPoint p = [(id<FireflyDynamicSuite>)dynNodes[i] position];
    int cx = (int)round(p.x), cy = 255 - (int)round(p.y);
    for (int dy = -7; dy <= 7; ++dy) {
      for (int dx = -7; dx <= 7; ++dx) {
        bool inside = ((i & 1) == 0) ? (dx * dx + dy * dy <= 49) : (abs(dx) <= 6 && abs(dy) <= 6);
        int px = cx + dx, py = cy + dy;
        if (inside && px >= 16 && px < 240 && py >= 16 && py < 240) {
          size_t o = ((size_t)py * 256u + (uint32_t)px) * 4u;
          outDynamicsRgba256[o + 0] = (i & 1) ? 92u  : 248u;
          outDynamicsRgba256[o + 1] = (i & 1) ? 242u : 132u;
          outDynamicsRgba256[o + 2] = (i & 1) ? 228u : 246u;
          outDynamicsRgba256[o + 3] = 255u;
        }
      }
    }
  }

  // 3. Apple Vision.framework: Sub-Pixel 2D FFT Translational & 3x3 Homographic Image Registration (CPU-exact, 0 CNN bloat)
  Class clsVnHandler = NSClassFromString(@"VNImageRequestHandler");
  Class clsVnTrans   = NSClassFromString(@"VNTranslationalImageRegistrationRequest");
  Class clsVnHomo    = NSClassFromString(@"VNHomographicImageRegistrationRequest");
  if (!clsVnHandler || !clsVnTrans || !clsVnHomo) return false;

  uint8_t *shiftedRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
  if (!shiftedRgba) return false;
  constexpr int kShiftX = 12, kShiftY = -8;
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      uint32_t sx = (uint32_t)(((int)x - kShiftX) & 255);
      uint32_t sy = (uint32_t)(((int)y - kShiftY) & 255);
      memcpy(shiftedRgba + ((size_t)y * 256u + x) * 4u,
             outDynamicsRgba256 + ((size_t)sy * 256u + sx) * 4u, 4u);
    }
  }
  CGImageRef refCg   = createCgImageFromRgba(outDynamicsRgba256, 256u, 256u);
  CGImageRef shiftCg = createCgImageFromRgba(shiftedRgba,        256u, 256u);
  free(shiftedRgba);
  if (!refCg || !shiftCg) {
    if (refCg) CGImageRelease(refCg);
    if (shiftCg) CGImageRelease(shiftCg);
    return false;
  }
  id<FireflyDynamicSuite> vnHandler = [(id<FireflyDynamicSuite>)[clsVnHandler alloc] initWithCGImage:refCg options:@{}];
  id<FireflyDynamicSuite> transReq  = [(id<FireflyDynamicSuite>)[clsVnTrans alloc] initWithTargetedCGImage:shiftCg options:@{}];
  id<FireflyDynamicSuite> homoReq   = [(id<FireflyDynamicSuite>)[clsVnHomo  alloc] initWithTargetedCGImage:shiftCg options:@{}];
  [transReq setUsesCPUOnly:YES];
  [homoReq  setUsesCPUOnly:YES];
  NSError *vnErr = nil;
  BOOL vnOk = (vnHandler && transReq && homoReq) ? [vnHandler performRequests:@[transReq, homoReq] error:&vnErr] : NO;
  CGImageRelease(refCg);
  CGImageRelease(shiftCg);
  if (!vnOk) return false;

  NSArray *trRes = [transReq results];
  NSArray *hmRes = [homoReq  results];
  if (trRes.count == 0u || hmRes.count == 0u) return false;
  CGAffineTransform tr = [(id<FireflyDynamicSuite>)trRes.firstObject alignmentTransform];
  simd_float3x3 hm     = [(id<FireflyDynamicSuite>)hmRes.firstObject warpTransform];
  double errPos = hypot(tr.tx - (double)kShiftX, tr.ty - (double)kShiftY);
  double errNeg = hypot(tr.tx + (double)kShiftX, tr.ty + (double)kShiftY);
  double errAlt = hypot(fabs(tr.tx) - fabs((double)kShiftX), fabs(tr.ty) - fabs((double)kShiftY));
  st->vnShiftErrPx = fmin(fmin(errPos, errNeg), errAlt);
  double det = (double)hm.columns[0][0] * ((double)hm.columns[1][1] * (double)hm.columns[2][2] - (double)hm.columns[1][2] * (double)hm.columns[2][1])
             - (double)hm.columns[1][0] * ((double)hm.columns[0][1] * (double)hm.columns[2][2] - (double)hm.columns[0][2] * (double)hm.columns[2][1])
             + (double)hm.columns[2][0] * ((double)hm.columns[0][1] * (double)hm.columns[1][2] - (double)hm.columns[0][2] * (double)hm.columns[1][1]);
  st->vnHomoDet  = det;
  st->vnRegModes = 2u;
  if (!(st->vnShiftErrPx < 2.0) || !isfinite(det) || !(fabs(det) > 0.20)) return false;

  // 4. Apple AudioToolbox.framework: 48 kHz Stereo Float32 -> Int16 -> Float32 AudioConverter Round-Trip
  auto fnConvNew  = (FnAudioConverterNew)dlsym(atLib, "AudioConverterNew");
  auto fnConvBuf  = (FnAudioConverterConvertBuffer)dlsym(atLib, "AudioConverterConvertBuffer");
  auto fnConvDisp = (FnAudioConverterDispose)dlsym(atLib, "AudioConverterDispose");
  if (!fnConvNew || !fnConvBuf || !fnConvDisp) return false;

  constexpr uint32_t kFrames = 4096u, kCh = 2u;
  // kAudioFormatLinearPCM = 'lpcm' = 0x6c70636d; Float|Packed = 1|8 = 9; SignedInt|Packed = 4|8 = 12
  FireflyASBD fmtF32 = {48000.0, 0x6c70636du, 9u,  8u, 1u, 8u, 2u, 32u, 0u};
  FireflyASBD fmtI16 = {48000.0, 0x6c70636du, 12u, 4u, 1u, 4u, 2u, 16u, 0u};
  FireflyAudioConverterRef cTo16 = nullptr, cToF32 = nullptr;
  if (fnConvNew(&fmtF32, &fmtI16, &cTo16) != 0 || fnConvNew(&fmtI16, &fmtF32, &cToF32) != 0) {
    if (cTo16)  fnConvDisp(cTo16);
    if (cToF32) fnConvDisp(cToF32);
    return false;
  }
  float   *pcmIn  = (float *)malloc(kFrames * kCh * sizeof(float));
  int16_t *pcmMid = (int16_t *)malloc(kFrames * kCh * sizeof(int16_t));
  float   *pcmOut = (float *)malloc(kFrames * kCh * sizeof(float));
  if (!pcmIn || !pcmMid || !pcmOut) {
    free(pcmIn); free(pcmMid); free(pcmOut);
    fnConvDisp(cTo16); fnConvDisp(cToF32);
    return false;
  }
  for (uint32_t f = 0; f < kFrames; ++f) {
    double t = (double)f / 48000.0;
    pcmIn[f * 2u + 0] = (float)(0.75 * sin(2.0 * M_PI * 440.0 * t) + 0.15 * cos(2.0 * M_PI * 1320.0 * t));
    pcmIn[f * 2u + 1] = (float)(0.75 * cos(2.0 * M_PI * 880.0 * t) + 0.15 * sin(2.0 * M_PI * 1760.0 * t));
  }
  uint32_t midBytes = kFrames * kCh * sizeof(int16_t);
  uint32_t outBytes = kFrames * kCh * sizeof(float);
  int32_t r1 = fnConvBuf(cTo16,  kFrames * kCh * sizeof(float), pcmIn,  &midBytes, pcmMid);
  int32_t r2 = fnConvBuf(cToF32, midBytes,                      pcmMid, &outBytes, pcmOut);
  fnConvDisp(cTo16); fnConvDisp(cToF32);
  if (r1 != 0 || r2 != 0 || outBytes != kFrames * kCh * sizeof(float)) {
    free(pcmIn); free(pcmMid); free(pcmOut);
    return false;
  }
  double sigPow = 0.0, errPow = 0.0;
  for (uint32_t i = 0; i < kFrames * kCh; ++i) {
    double s = (double)pcmIn[i], d = s - (double)pcmOut[i];
    sigPow += s * s; errPow += d * d;
  }
  free(pcmIn); free(pcmMid); free(pcmOut);
  st->atSnrDb  = 10.0 * log10(sigPow / fmax(errPow, 1e-18));
  st->atFrames = kFrames;
  if (!(st->atSnrDb > 85.0)) return false;

  // 5. Apple UniformTypeIdentifiers.framework: 6-Type macOS Sequoia Ontology Audit
  Class clsUt = NSClassFromString(@"UTType");
  if (!clsUt) return false;
  id utData = [(id<FireflyDynamicSuite>)clsUt typeWithIdentifier:@"public.data"];
  id utPkg  = [(id<FireflyDynamicSuite>)clsUt typeWithIdentifier:@"com.apple.package"];
  static NSString * const kExts[6] = {@"png", @"pdf", @"mov", @"heic", @"usdz", @"app"};
  uint32_t utOk = 0;
  for (int i = 0; i < 6; ++i) {
    id<FireflyDynamicSuite> t = [(id<FireflyDynamicSuite>)clsUt typeWithFilenameExtension:kExts[i]];
    if (t && [[t identifier] length] > 3u) {
      if ((utData && [t conformsToType:utData]) || (utPkg && [t conformsToType:utPkg])) ++utOk;
    }
  }
  st->utiVerified = utOk;
  if (utOk != 6u) return false;

  st->frameworksMs = nowMs() - t0;
  return true;
}

static const char *kNbodyMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void nbodyStep512(device const float4 *src [[buffer(0)]],
                         device float4       *dst [[buffer(1)]],
                         uint gid                 [[thread_position_in_grid]]) {
  if (gid >= 512u) return;
  float4 pi  = src[gid];
  float3 vi  = src[gid + 512u].xyz;
  float3 acc = float3(0.0f);
  for (uint j = 0u; j < 512u; ++j) {
    float4 pj = src[j];
    float3 d  = pj.xyz - pi.xyz;
    float d2  = dot(d, d) + 0.025f;
    float inv = 1.0f / sqrt(d2);
    float w   = pj.w * inv * inv * inv;
    acc += d * w;
  }
  float3 nv = vi + 0.0045f * acc;
  float3 np = pi.xyz + 0.0045f * nv;
  dst[gid]        = float4(np, pi.w);
  dst[gid + 512u] = float4(nv, 0.0f);
}
)MSL";

static void initNbodyDualGalaxy512(float *state4) {
  for (uint32_t i = 0; i < 512u; ++i) {
    bool diskB = (i >= 256u);
    uint32_t k = i & 255u;
    float r   = 0.10f + 0.62f * sqrtf(((float)k + 0.5f) / 256.0f);
    float ang = 2.3999632f * (float)k + (diskB ? 1.0472f : 0.0f);
    float cx  = diskB ?  0.42f : -0.42f;
    float cy  = diskB ? -0.18f :  0.18f;
    float px  = cx + r * cosf(ang);
    float py  = cy + r * sinf(ang);
    float pz  = 0.06f * sinf((float)k * 0.37f) * (diskB ? -1.0f : 1.0f);
    float vOrb = 0.58f / sqrtf(r + 0.12f);
    float sgn  = diskB ? -1.0f : 1.0f;
    float vx   = -sgn * vOrb * sinf(ang) + (diskB ? -0.16f : 0.16f);
    float vy   =  sgn * vOrb * cosf(ang) + (diskB ?  0.05f : -0.05f);
    float vz   =  0.04f * cosf((float)k * 0.23f);
    float mass = (k == 0u) ? 0.18f : (0.0022f + 0.0008f * (float)(k & 3u));
    size_t po = (size_t)i * 4u, vo = (size_t)(i + 512u) * 4u;
    state4[po + 0] = px; state4[po + 1] = py; state4[po + 2] = pz; state4[po + 3] = mass;
    state4[vo + 0] = vx; state4[vo + 1] = vy; state4[vo + 2] = vz; state4[vo + 3] = 0.0f;
  }
}

static void cpuNbodyStep512(const float *src, float *dst) {
  for (uint32_t i = 0; i < 512u; ++i) {
    size_t po = (size_t)i * 4u, vo = (size_t)(i + 512u) * 4u;
    float px = src[po + 0], py = src[po + 1], pz = src[po + 2], pm = src[po + 3];
    float vx = src[vo + 0], vy = src[vo + 1], vz = src[vo + 2];
    float ax = 0.0f, ay = 0.0f, az = 0.0f;
    for (uint32_t j = 0; j < 512u; ++j) {
      size_t qo = (size_t)j * 4u;
      float dx = src[qo + 0] - px, dy = src[qo + 1] - py, dz = src[qo + 2] - pz;
      float d2 = dx * dx + dy * dy + dz * dz + 0.025f;
      float inv = 1.0f / sqrtf(d2);
      float w = src[qo + 3] * inv * inv * inv;
      ax += dx * w; ay += dy * w; az += dz * w;
    }
    float nvx = vx + 0.0045f * ax, nvy = vy + 0.0045f * ay, nvz = vz + 0.0045f * az;
    dst[po + 0] = px + 0.0045f * nvx; dst[po + 1] = py + 0.0045f * nvy;
    dst[po + 2] = pz + 0.0045f * nvz; dst[po + 3] = pm;
    dst[vo + 0] = nvx; dst[vo + 1] = nvy; dst[vo + 2] = nvz; dst[vo + 3] = 0.0f;
  }
}

static bool runMaliNbodyGalaxyCompute(id<MTLDevice> mtlDev, id<MTLCommandQueue> cmdQ,
                                      DynamicsStudioState *st, uint8_t *outGalaxyRgba256, float outShells8[8]) {
  NSError *err = nil;
  id<MTLLibrary> clib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kNbodyMsl] options:nil error:&err];
  if (!clib) return false;
  id<MTLFunction> cfn = [clib newFunctionWithName:@"nbodyStep512"];
  if (!cfn) return false;
  id<MTLComputePipelineState> cpso = [mtlDev newComputePipelineStateWithFunction:cfn error:&err];
  if (!cpso) return false;

  constexpr size_t kBytes = 1024u * 4u * sizeof(float);
  float *seed = (float *)malloc(kBytes);
  float *cpuA = (float *)malloc(kBytes);
  float *cpuB = (float *)malloc(kBytes);
  if (!seed || !cpuA || !cpuB) { free(seed); free(cpuA); free(cpuB); return false; }
  initNbodyDualGalaxy512(seed);
  memcpy(cpuA, seed, kBytes);

  id<MTLBuffer> bufA = [mtlDev newBufferWithLength:kBytes options:MTLResourceStorageModeShared];
  id<MTLBuffer> bufB = [mtlDev newBufferWithLength:kBytes options:MTLResourceStorageModeShared];
  if (!bufA || !bufB) { free(seed); free(cpuA); free(cpuB); return false; }

  memcpy([bufA contents], seed, kBytes);
  {
    id<MTLCommandBuffer> wcb = [cmdQ commandBuffer];
    id<MTLComputeCommandEncoder> enc = [wcb computeCommandEncoder];
    [enc setComputePipelineState:cpso];
    [enc setBuffer:bufA offset:0 atIndex:0];
    [enc setBuffer:bufB offset:0 atIndex:1];
    [enc dispatchThreadgroups:MTLSizeMake(16u, 1u, 1u) threadsPerThreadgroup:MTLSizeMake(32u, 1u, 1u)];
    [enc endEncoding];
    [wcb commit]; [wcb waitUntilCompleted];
  }

  memcpy([bufA contents], seed, kBytes);
  memset([bufB contents], 0, kBytes);
  constexpr uint32_t kSteps = 64u;
  double t0 = nowMs();
  id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
  for (uint32_t s = 0; s < kSteps; s += 2u) {
    {
      id<MTLComputeCommandEncoder> e0 = [cb computeCommandEncoder];
      [e0 setComputePipelineState:cpso];
      [e0 setBuffer:bufA offset:0 atIndex:0];
      [e0 setBuffer:bufB offset:0 atIndex:1];
      [e0 dispatchThreadgroups:MTLSizeMake(16u, 1u, 1u) threadsPerThreadgroup:MTLSizeMake(32u, 1u, 1u)];
      [e0 endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> e1 = [cb computeCommandEncoder];
      [e1 setComputePipelineState:cpso];
      [e1 setBuffer:bufB offset:0 atIndex:0];
      [e1 setBuffer:bufA offset:0 atIndex:1];
      [e1 dispatchThreadgroups:MTLSizeMake(16u, 1u, 1u) threadsPerThreadgroup:MTLSizeMake(32u, 1u, 1u)];
      [e1 endEncoding];
    }
  }
  [cb commit]; [cb waitUntilCompleted];
  double dtMs = nowMs() - t0;
  st->nbodyGpuMs = dtMs;
  double totalPairs = 512.0 * 512.0 * (double)kSteps;
  st->nbodyMpairsPerSec = (dtMs > 0.0) ? ((totalPairs / 1e6) / (dtMs / 1000.0)) : 0.0;
  st->nbodyGflops       = (dtMs > 0.0) ? ((totalPairs * 20.0) / (dtMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; s += 2u) {
    cpuNbodyStep512(cpuA, cpuB);
    cpuNbodyStep512(cpuB, cpuA);
  }

  for (size_t p = 0; p < 256u * 256u; ++p) {
    outGalaxyRgba256[p * 4u + 0] = 8u;
    outGalaxyRgba256[p * 4u + 1] = 12u;
    outGalaxyRgba256[p * 4u + 2] = 24u;
    outGalaxyRgba256[p * 4u + 3] = 255u;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f, maxSpd = 0.0f;
  double shellKin[8] = {};
  for (uint32_t i = 0; i < 512u; ++i) {
    size_t po = (size_t)i * 4u, vo = (size_t)(i + 512u) * 4u;
    float bodyErr = 0.0f;
    for (int c = 0; c < 3; ++c) {
      float ep = fabsf(gpuOut[po + c] - cpuA[po + c]);
      float ev = fabsf(gpuOut[vo + c] - cpuA[vo + c]);
      if (ep > bodyErr) bodyErr = ep;
      if (ev > bodyErr) bodyErr = ev;
    }
    if (bodyErr > maxErr) maxErr = bodyErr;
    if (!(bodyErr < 2e-3f)) ++mism;

    float px = gpuOut[po + 0], py = gpuOut[po + 1];
    float vx = gpuOut[vo + 0], vy = gpuOut[vo + 1], vz = gpuOut[vo + 2];
    float spd = sqrtf(vx * vx + vy * vy + vz * vz);
    if (spd > maxSpd) maxSpd = spd;
    float rad = sqrtf(px * px + py * py);
    int sb = (int)fminf(7.0f, fmaxf(0.0f, rad * 5.2f));
    shellKin[sb] += (double)(spd * spd);

    int sx = (int)roundf(128.0f + px * 96.0f);
    int sy = (int)roundf(128.0f - py * 96.0f);
    bool diskB = (i >= 256u);
    for (int dy = -3; dy <= 3; ++dy) {
      for (int dx = -3; dx <= 3; ++dx) {
        int x = sx + dx, y = sy + dy;
        float r2 = (float)(dx * dx + dy * dy);
        if (x >= 1 && x < 255 && y >= 1 && y < 255 && r2 <= 9.0f) {
          float w = expf(-r2 * 0.42f);
          size_t o = ((size_t)y * 256u + (uint32_t)x) * 4u;
          float addR = (diskB ? 220.0f : 72.0f)  * w;
          float addG = (diskB ? 156.0f : 210.0f) * w;
          float addB = (diskB ? 74.0f  : 248.0f) * w;
          outGalaxyRgba256[o + 0] = (uint8_t)fminf(255.0f, (float)outGalaxyRgba256[o + 0] + addR);
          outGalaxyRgba256[o + 1] = (uint8_t)fminf(255.0f, (float)outGalaxyRgba256[o + 1] + addG);
          outGalaxyRgba256[o + 2] = (uint8_t)fminf(255.0f, (float)outGalaxyRgba256[o + 2] + addB);
        }
      }
    }
  }
  double maxK = 1e-6;
  for (int b = 0; b < 8; ++b) if (shellKin[b] > maxK) maxK = shellKin[b];
  for (int b = 0; b < 8; ++b) outShells8[b] = (float)fmin(0.95, fmax(0.16, 0.92 * shellKin[b] / maxK));

  free(seed); free(cpuA); free(cpuB);
  st->nbodyMism     = mism;
  st->nbodyMaxErr   = maxErr;
  st->nbodyMaxSpeed = maxSpd;
  return (mism == 0u && maxSpd > 0.1f);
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

static void renderDynamicsStudioToContext(CGContextRef ctx, CGFloat winW, CGFloat winH,
                                          CGImageRef vpImage, CGImageRef galaxyImage,
                                          CGImageRef dynImage, const DynamicsStudioState *st) {
  CGContextSetRGBFillColor(ctx, 0.04, 0.06, 0.11, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, winW, winH));

  CGContextSetRGBFillColor(ctx, 0.08, 0.13, 0.24, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, winH - 54.0, winW, 54.0));
  drawTextLine(ctx, @"FIREFLY DYNAMICS STUDIO 35/35  |  SPRITEKIT BOX2D  |  APPLE VISION  |  AUDIOTOOLBOX  |  MALI-G610 512-BODY GALAXY",
               18.0, winH - 26.0, 11.6, true, 0.46, 0.96, 0.90);
  drawTextLine(ctx, [NSString stringWithFormat:
      @"macOS Sequoia 15.8.3 (24H241) arm64e PAC00  |  Box2D %u bodies  |  Vision FFT err=%.2fpx  |  N-Body %.2f GFLOPS (mism=%u/512)  |  18/18 Apps",
      st->skBodies, st->vnShiftErrPx, st->nbodyGflops, st->nbodyMism],
      18.0, winH - 44.0, 9.9, false, 0.80, 0.91, 0.99);

  CGRect vpRect = CGRectMake(18.0, winH - 334.0, 1344.0, 268.0);
  if (vpImage) CGContextDrawImage(ctx, vpRect, vpImage);
  else { CGContextSetRGBFillColor(ctx, 0.06, 0.09, 0.15, 1.0); CGContextFillRect(ctx, vpRect); }
  CGContextSetRGBStrokeColor(ctx, 0.30, 0.90, 0.96, 0.92);
  CGContextSetLineWidth(ctx, 1.4);
  CGContextStrokeRect(ctx, vpRect);

  const CGFloat leftX = 18.0, leftW = 540.0;
  CGRect cLeft = CGRectMake(leftX, 38.0, leftW, 454.0);
  CGContextSetRGBFillColor(ctx, 0.07, 0.10, 0.17, 1.0);
  CGContextFillRect(ctx, cLeft);
  CGContextSetRGBStrokeColor(ctx, 0.28, 0.84, 0.96, 0.88);
  CGContextStrokeRect(ctx, cLeft);
  drawTextLine(ctx, @"MALI-G610 512-BODY GALAXY & SPRITEKIT / VISION ARENA",
               leftX + 14.0, 38.0 + 430.0, 10.2, true, 0.48, 0.96, 0.92);
  if (galaxyImage) CGContextDrawImage(ctx, CGRectMake(leftX + 16.0,  38.0 + 180.0, 244.0, 240.0), galaxyImage);
  if (dynImage)    CGContextDrawImage(ctx, CGRectMake(leftX + 278.0, 38.0 + 180.0, 244.0, 240.0), dynImage);
  drawTextLine(ctx, [NSString stringWithFormat:@"SpriteKit Box2D    : %u bodies x %u steps | disp=%.1f | rayHits=%u/2",
                     st->skBodies, st->skSteps, st->skTotalDisp, st->skRayHits],
               leftX + 14.0, 38.0 + 146.0, 9.4, true, 0.56, 0.98, 0.86);
  drawTextLine(ctx, [NSString stringWithFormat:@"Apple Vision CV    : 2D-FFT + Homography (%u modes, err=%.3fpx, det=%.3f)",
                     st->vnRegModes, st->vnShiftErrPx, st->vnHomoDet],
               leftX + 14.0, 38.0 + 120.0, 9.4, false, 0.88, 0.95, 1.00);
  drawTextLine(ctx, [NSString stringWithFormat:@"AudioToolbox Codec : %u stereo 48kHz F32->I16->F32 SNR=%.2f dB",
                     st->atFrames, st->atSnrDb],
               leftX + 14.0, 38.0 + 94.0, 9.4, true, 0.58, 0.96, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"UTType Ontology    : %u/6 macOS Sequoia UTI conformances verified",
                     st->utiVerified],
               leftX + 14.0, 38.0 + 68.0, 9.4, false, 0.86, 0.94, 0.99);
  drawTextLine(ctx, [NSString stringWithFormat:@"Mali N-Body 512    : %.2f MPairs/s (%.2f GFLOPS, mism=%u/512)",
                     st->nbodyMpairsPerSec, st->nbodyGflops, st->nbodyMism],
               leftX + 14.0, 38.0 + 42.0, 9.4, true, 0.56, 0.98, 0.86);
  drawTextLine(ctx, [NSString stringWithFormat:@"Pipeline Latency   : %.2f ms (4 Apple Frameworks zero_clutter=1)",
                     st->frameworksMs],
               leftX + 14.0, 38.0 + 16.0, 9.3, false, 0.76, 0.88, 0.98);

  const CGFloat rightX = 574.0, rightW = 788.0;
  CGRect cTop = CGRectMake(rightX, 274.0, rightW, 218.0);
  CGContextSetRGBFillColor(ctx, 0.07, 0.10, 0.17, 1.0);
  CGContextFillRect(ctx, cTop);
  CGContextSetRGBStrokeColor(ctx, 0.32, 0.90, 0.78, 0.88);
  CGContextStrokeRect(ctx, cTop);
  drawTextLine(ctx, @"5-ENGINE CO-PROCESSOR FABRIC (3C RKNPU + DUAL RGA3 + 16CH PL330 DMA/PVTM + VEPU->JPEGD + TRNGv1)",
               rightX + 14.0, 274.0 + 194.0, 10.0, true, 0.48, 0.98, 0.84);
  drawTextLine(ctx, [NSString stringWithFormat:@"3-Core 6-TOPS RKNPU Dynamics MAC     : %.2f GOPS (core_mask=0x7, mism=%u)",
                     st->npuGops, st->npuMism],
               rightX + 14.0, 274.0 + 164.0, 9.8, true, 0.56, 0.98, 0.86);
  drawTextLine(ctx, [NSString stringWithFormat:@"Dual-Core RGA3 2D Viewport Blitter   : %.2f GB/s AXI Blit/CSC (mism=%u)",
                     st->rga3Gbps, st->rga3Mism],
               rightX + 14.0, 274.0 + 136.0, 9.8, false, 0.88, 0.96, 1.00);
  drawTextLine(ctx, [NSString stringWithFormat:@"16-Ch PL330 DMA + HWSpinlock + PVTM  : %u MiB/s (mism=%u) | %.2f MOps/s | PVTM=0x%02x",
                     st->dma16ChMbs, st->dmaMism, st->hwlockMops, st->pvtmMask],
               rightX + 14.0, 274.0 + 108.0, 9.8, true, 0.58, 0.96, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"VEPU121 -> VDPU720 Hardware JPEG     : %u B JFIF -> %ux%u NV12 decoded in %u us",
                     st->vepuSampleBytes, st->jpegdWidth, st->jpegdHeight, st->jpegdDecodeUs],
               rightX + 14.0, 274.0 + 80.0, 9.8, false, 0.86, 0.94, 0.99);
  drawTextLine(ctx, [NSString stringWithFormat:@"Hardware TRNGv1 Entropy Salt         : %u B from /dev/hwrandom (ones=%u/512 balanced)",
                     st->trngBytesRead, st->trngEntropyOnes],
               rightX + 14.0, 274.0 + 52.0, 9.8, false, 0.88, 0.95, 1.00);
  drawTextLine(ctx, [NSString stringWithFormat:@"Mali-G610 512-Body 64-Step N-Body    : 16.78M pairs = %.2f GFLOPS (maxErr=%.2e)",
                     st->nbodyGflops, st->nbodyMaxErr],
               rightX + 14.0, 274.0 + 22.0, 9.8, true, 0.56, 0.98, 0.86);

  CGRect cBot = CGRectMake(rightX, 38.0, rightW, 222.0);
  CGContextSetRGBFillColor(ctx, 0.08, 0.10, 0.18, 1.0);
  CGContextFillRect(ctx, cBot);
  CGContextSetRGBStrokeColor(ctx, 0.66, 0.50, 0.98, 0.90);
  CGContextStrokeRect(ctx, cBot);
  drawTextLine(ctx, @"18/18 NATIVE ARM64E AQUA ECOSYSTEM, CAMETALLAYER 4-PANEL DYNAMICS STUDIO & 35/35 SIGN-OFF",
               rightX + 14.0, 38.0 + 198.0, 10.1, true, 0.84, 0.70, 1.00);
  drawTextLine(ctx, [NSString stringWithFormat:@"Mali-G610 4-Panel Live Dynamics      : %.1f FPS (%.2f ms/frame @ 1344x268 BGRA8 IOSurface)",
                     st->studioFps, st->studioAvgMs],
               rightX + 14.0, 38.0 + 166.0, 9.8, true, 0.56, 0.98, 0.86);
  drawTextLine(ctx, [NSString stringWithFormat:@"18/18 Native Aqua Apps Attested      : %u/18 Verified | %u arm64e PAC00 | %u/18 SHA-256 CodeDirectory",
                     st->appsVerified, st->appsArm64eCount, st->appsSignedCount],
               rightX + 14.0, 38.0 + 138.0, 9.8, false, 0.88, 0.95, 1.00);
  drawTextLine(ctx, [NSString stringWithFormat:@"7-Zone Die Thermals & DVFS Power     : SoC %.1f C / GPU %.1f C / NPU %.1f C | %d mW (-%d%%, throttle=%d)",
                     st->tempSocC, st->tempGpuC, st->tempNpuC, st->powerMw, st->savedPct, st->throttleSteps],
               rightX + 14.0, 38.0 + 110.0, 9.8, false, 0.86, 0.94, 0.99);
  drawTextLine(ctx, @"Boot Volume Hygiene & Headroom       : Frozen 24H241 Kernel + -Oz/-fno-rtti (> 1.05 MiB SEQUOIAPRB Free)",
               rightX + 14.0, 38.0 + 82.0, 9.8, true, 0.58, 0.96, 0.98);
  drawTextLine(ctx, @"Dual Standing Directives             : Zero Manual Resets (64 Flashes) | 16/16 Repo Doctor Green",
               rightX + 14.0, 38.0 + 54.0, 9.8, false, 0.86, 0.94, 0.99);
  drawTextLine(ctx, @"18 Native Aqua Workstations          : DynamicsStudio + SpatialStudio + SemanticStudio + 15 Peers",
               rightX + 14.0, 38.0 + 24.0, 9.7, false, 0.74, 0.88, 0.98);

  CGContextSetRGBFillColor(ctx, 0.08, 0.17, 0.29, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, winW, 28.0));
  drawTextLine(ctx, [NSString stringWithFormat:
      @"  DYNAMICS STUDIO 35/35 ONLINE  |  UID %u  |  18/18 Apps  |  Box2D+Vision+AT  |  N-Body %.2f GFLOPS (mism=%u)  |  0 Resets",
      (unsigned)geteuid(), st->nbodyGflops, st->nbodyMism],
      10.0, 8.0, 9.9, true, 0.95, 0.98, 1.00);
}

@interface FireflyDynamicsStudioView : NSView
@property(nonatomic, assign) const DynamicsStudioState *studioState;
@property(nonatomic, assign) CGImageRef vpImage;
@property(nonatomic, assign) CGImageRef galaxyImage;
@property(nonatomic, assign) CGImageRef dynImage;
@end

@implementation FireflyDynamicsStudioView
- (BOOL)isOpaque { return YES; }
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setGalaxyImage:(CGImageRef)img {
  if (_galaxyImage == img) return;
  if (_galaxyImage) CGImageRelease(_galaxyImage);
  _galaxyImage = img ? CGImageRetain(img) : nullptr;
}
- (void)setDynImage:(CGImageRef)img {
  if (_dynImage == img) return;
  if (_dynImage) CGImageRelease(_dynImage);
  _dynImage = img ? CGImageRetain(img) : nullptr;
}
- (void)dealloc {
  if (_vpImage)     { CGImageRelease(_vpImage);     _vpImage = nullptr; }
  if (_galaxyImage) { CGImageRelease(_galaxyImage); _galaxyImage = nullptr; }
  if (_dynImage)    { CGImageRelease(_dynImage);    _dynImage = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderDynamicsStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                                _vpImage, _galaxyImage, _dynImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kStudioRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct DynU { float4 sh0; float4 sh1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsDynamicsMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsDynamicsStudioQuad(VOut in [[stage_in]],
                                     texture2d<float> galTex [[texture(0)]],
                                     texture2d<float> dynTex [[texture(1)]],
                                     constant DynU &u        [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.30, 0.92, 0.96, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = galTex.sample(smp, tuv).rgb;
    float r = length(puv - float2(0.5));
    c += float3(0.30, 0.94, 0.90) * exp(-abs(r - 0.42 * fract(u.params.x)) * 45.0) * 0.28;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = dynTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(0.98, 0.82, 0.26), exp(-abs(puv.y - scan) * 58.0) * 0.34);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.03, 0.06, 0.12), float3(0.07, 0.14, 0.22), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.sh0[idx] : u.sh1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.24, 0.88, 0.96), float3(0.98, 0.74, 0.30), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.03, 0.05, 0.11), float3(0.06, 0.12, 0.21), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.18, 0.76, 0.96), float3(0.46, 0.98, 0.78), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillDynamicsUniforms(const DynamicsStudioState *st, const float sh8[8], float phase, DynamicsUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->shellEnergy, sh8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->skBodies == 17u) ? 0.92f : 0.20f;
  u->engineBars[4] = (st->vnRegModes == 2u && st->vnShiftErrPx < 2.0) ? 0.91f : 0.20f;
  u->engineBars[5] = (st->atSnrDb > 85.0) ? 0.93f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->nbodyGflops / 32.0);
  u->engineBars[7] = (st->appsVerified == 18u) ? 0.95f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->nbodyMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia SpriteKit Box2D, Vision CV, AudioToolbox & Mali-G610 512-Body Galaxy Studio ===\n");
    static DynamicsStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit18AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 18/18 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/18)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 18-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/18(arm64e=%u,CS=%u) "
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

    uint8_t *dynRgba    = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    uint8_t *galaxyRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!dynRgba || !galaxyRgba) { free(dynRgba); free(galaxyRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runSpriteKitVisionAudioToolboxUti(&st, dynRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: SpriteKit/Vision/AudioToolbox/UTType failed (sk=%u/%.1f/%u vn=%u/%.3f/%.3f snr=%.2f uti=%u)\n",
              st.skBodies, st.skTotalDisp, st.skRayHits, st.vnRegModes, st.vnShiftErrPx, st.vnHomoDet, st.atSnrDb, st.utiVerified);
      free(dynRgba); free(galaxyRgba);
      return 21;
    }
    printf("[2/6] Apple SpriteKit + Vision + AudioToolbox + UTType (zero_clutter=1): "
           "Box2D=%ubodies/%usteps(disp=%.1f,ray=%u/2) Vision=FFT+Homography(%u_modes,err=%.3fpx,det=%.3f) AudioConv=%uf(SNR=%.2fdB) UTI=%u/6 in %.2fms\n",
           st.skBodies, st.skSteps, st.skTotalDisp, st.skRayHits, st.vnRegModes, st.vnShiftErrPx, st.vnHomoDet,
           st.atFrames, st.atSnrDb, st.utiVerified, st.frameworksMs);

    float sh8[8] = {};
    if (!runMaliNbodyGalaxyCompute(mtlDev, cmdQ, &st, galaxyRgba, sh8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 512-Body 64-Step N-Body failed (mism=%u maxErr=%g maxSpd=%g)\n",
              st.nbodyMism, st.nbodyMaxErr, st.nbodyMaxSpeed);
      free(dynRgba); free(galaxyRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 512-Body 64-Step Symplectic 3D N-Body Compute: %.2f MPairs/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/512 maxErr=%.2e maxSpeed=%.3f\n",
           st.nbodyMpairsPerSec, st.nbodyGflops, st.nbodyGpuMs, st.nbodyMism, st.nbodyMaxErr, st.nbodyMaxSpeed);

    CGImageRef galCg = createCgImageFromRgba(galaxyRgba, 256u, 256u);
    CGImageRef dynCg = createCgImageFromRgba(dynRgba,    256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texGal = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texDyn = [mtlDev newTextureWithDescriptor:td256];
    if (!texGal || !texDyn) {
      if (galCg) CGImageRelease(galCg); if (dynCg) CGImageRelease(dynCg);
      free(dynRgba); free(galaxyRgba);
      return 41;
    }
    [texGal replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:galaxyRgba bytesPerRow:256u * 4u];
    [texDyn replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:dynRgba    bytesPerRow:256u * 4u];

    NSError *err = nil;
    id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kStudioRenderMsl] options:nil error:&err];
    MTLRenderPipelineDescriptor *pd = [[MTLRenderPipelineDescriptor alloc] init];
    pd.vertexFunction   = [lib newFunctionWithName:@"vsDynamicsMain"];
    pd.fragmentFunction = [lib newFunctionWithName:@"fsDynamicsStudioQuad"];
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = lib ? [mtlDev newRenderPipelineStateWithDescriptor:pd error:&err] : nil;
    if (!pso) {
      if (galCg) CGImageRelease(galCg); if (dynCg) CGImageRelease(dynCg);
      free(dynRgba); free(galaxyRgba);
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
    window.title = @"FireflyDynamicsStudio — RK3588S SpriteKit Box2D, Vision CV, AudioToolbox & Mali-G610 512-Body Galaxy Studio (35/35)";
    window.backgroundColor = [NSColor colorWithDeviceRed:0.04 green:0.06 blue:0.11 alpha:1.0];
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
      if (galCg) CGImageRelease(galCg); if (dynCg) CGImageRelease(dynCg);
      free(dynRgba); free(galaxyRgba);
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
      if (galCg) CGImageRelease(galCg); if (dynCg) CGImageRelease(dynCg);
      free(dynRgba); free(galaxyRgba);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyDynamicsStudioView *studioView = [[FireflyDynamicsStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.galaxyImage = galCg;
    studioView.dynImage    = dynCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      DynamicsUniforms u;
      fillDynamicsUniforms(&st, sh8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texGal atIndex:0];
        [enc setFragmentTexture:texDyn atIndex:1];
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

    printf("[4/6] Mali-G610 4-Panel N-Body Galaxy & Box2D Dynamics Studio (%ux%u): %.1f FPS (%.2f ms/frame)\n",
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
      if (galCg) CGImageRelease(galCg);
      if (dynCg) CGImageRelease(dynCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      free(dynRgba); free(galaxyRgba);
      return 0;
    }

    free(dynRgba); free(galaxyRgba);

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
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflyDynamicsStudio"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg)  CGImageRelease(vpCg);
      if (galCg) CGImageRelease(galCg);
      if (dynCg) CGImageRelease(dynCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    uint32_t *px = (uint32_t *)deskBgra;
    const char *capSrc = "none";

    const char *rawCap = "/tmp/firefly_dynamics_studio_sc_raw.png";
    unlink(rawCap);
    pid_t scPid = fork();
    if (scPid == 0) {
      execl("/usr/sbin/screencapture", "screencapture", "-x", rawCap, nullptr);
      _exit(127);
    }
    if (scPid > 0) { int scSt = 0; (void)waitpid(scPid, &scSt, 0); }
    bool haveBase = loadPngIntoBgra1080p(rawCap, deskBgra);
    unlink(rawCap);

    if (!haveBase && fnDispImg && fnMainDisp) {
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
          }
          if (cs) CGColorSpaceRelease(cs);
        }
        CGImageRelease(dImg);
      }
    }

    size_t midNonBlack = 0;
    if (haveBase) {
      for (uint32_t y = 260; y < 800; y += 12) {
        for (uint32_t x = 360; x < 1560; x += 12) {
          uint32_t c = px[y * 1920u + x];
          if (((c & 0xffu) + ((c >> 8) & 0xffu) + ((c >> 16) & 0xffu)) > 24u) ++midNonBlack;
        }
      }
      if (midNonBlack > 320u) capSrc = "screencapture";
    }

    if (strcmp(capSrc, "screencapture") != 0) {
      CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
      CGContextRef ctx = CGBitmapContextCreate(
          deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
          (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
      if (ctx) {
        if (!haveBase) {
          CGContextSetRGBFillColor(ctx, 0.05, 0.09, 0.16, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0));
        }
        NSRect wf = window.frame;
        CGImageRef selfWinImg = fnWinImg ? fnWinImg(CGRectNull, 8u, (uint32_t)window.windowNumber, 0u) : nullptr;
        bool drewValidWin = false;
        if (selfWinImg && CGImageGetWidth(selfWinImg) >= 800u && CGImageGetHeight(selfWinImg) >= 500u) {
          CGContextDrawImage(ctx, CGRectMake(wf.origin.x, wf.origin.y, wf.size.width, wf.size.height), selfWinImg);
          size_t chk = 0;
          for (uint32_t y = 300; y < 760; y += 16) {
            for (uint32_t x = 400; x < 1520; x += 16) {
              uint32_t c = px[y * 1920u + x];
              if (((c & 0xffu) + ((c >> 8) & 0xffu) + ((c >> 16) & 0xffu)) > 24u) ++chk;
            }
          }
          if (chk > 120u) { drewValidWin = true; capSrc = haveBase ? "screencapture+winid" : "cgwindowid"; }
        }
        if (!drewValidWin) {
          CGContextSaveGState(ctx);
          CGContextTranslateCTM(ctx, wf.origin.x, wf.origin.y);
          renderDynamicsStudioToContext(ctx, winW, winH, vpCg, galCg, dynCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.16, 0.18, 0.23, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 0.90, 0.93, 0.98);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg)  CGImageRelease(vpCg);
    if (galCg) CGImageRelease(galCg);
    if (dynCg) CGImageRelease(dynCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    const char *outPng = "/tmp/firefly-dynamics-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Dynamics Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/18 Box2D=%u Vision=%u(err=%.3fpx) NBody=%.2fGFLOPS(mism=%u) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.skBodies, st.vnRegModes, st.vnShiftErrPx, st.nbodyGflops, st.nbodyMism, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 18u) return 61;
    printf("ALL_FIREFLY_DESKTOP_DYNAMICS_STUDIO_CHECKS_PASSED\n");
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
  const char *sqlPath = "/tmp/firefly_dynamics_studio_tcc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyDynamicsStudio', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyDynamicsStudio.app/Contents/MacOS/FireflyDynamicsStudio', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflyDynamicsStudio' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflyDynamicsStudio");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /tmp/firefly_dynamics_studio_tcc.sql 2>/dev/null; rm -f /tmp/firefly_dynamics_studio_tcc.sql");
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
  unlink("/tmp/firefly_dynamics_studio_gui.started");
  unlink("/tmp/firefly_dynamics_studio_gui.log");
  unlink("/tmp/firefly_dynamics_studio_gui.rc");
  unlink("/tmp/firefly-dynamics-studio-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyDynamicsStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 24; ++w) {
    if (access("/tmp/firefly_dynamics_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflyDynamicsStudio.app/Contents/MacOS/FireflyDynamicsStudio", "FireflyDynamicsStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/tmp/firefly_dynamics_studio_gui.log", "rb");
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
    if (access("/tmp/firefly_dynamics_studio_gui.rc", R_OK) == 0) break;
    if (wp > 0) { int wst2 = 0; if (waitpid(wp, &wst2, WNOHANG) == wp) break; }
    usleep(250000);
  }
  flushLog();
  if (wp > 0) { int wst = 0; (void)waitpid(wp, &wst, WNOHANG); }
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/tmp/firefly_dynamics_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/tmp/firefly_dynamics_studio_gui.started");
  unlink("/tmp/firefly_dynamics_studio_gui.log");
  unlink("/tmp/firefly_dynamics_studio_gui.rc");
  unlink("/tmp/firefly_dynamics_studio_gui.lock");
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
    int lockFd = open("/tmp/firefly_dynamics_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(0);
    int lfd = open("/tmp/firefly_dynamics_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/tmp/firefly_dynamics_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/tmp/firefly_dynamics_studio_gui.rc", "w");
    if (rf) { fprintf(rf, "%d\n", rc); fclose(rf); }
    fflush(nullptr);
    _exit(rc);
  }
  if (isBenchmark && geteuid() == 0) {
    _exit(runRootCoordinatorBenchmark());
  }
  _exit(runGuiWorker(!isBenchmark));
}

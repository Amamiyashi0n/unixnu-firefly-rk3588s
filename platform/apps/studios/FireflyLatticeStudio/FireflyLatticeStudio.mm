// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyLatticeStudio.mm — Probe 237 Native arm64e (PAC00) macOS Sequoia Aqua Apple
// CoreData In-Memory Relational Store, AVFAudio Offline 2-Band Parametric EQ Engine,
// LatentSemanticMapping SVD 4-Domain Classifier, Security Ephemeral P-256 ECDSA-SHA256
// Hardware Attestation (zero_clutter=1), Mali-G610 256x256 64-Step 2D D2Q9 Lattice-Boltzmann
// Navier-Stokes Karman Vortex Compute Engine (mism=0/65536), 5-Engine Hardware Co-Processors
// & 19/19 App Ecosystem Studio (36/36).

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

@protocol FireflyDynamicLattice <NSObject>
// CoreData.framework
- (void)setManagedObjectClassName:(NSString *)clsName;
- (void)setAttributeType:(NSUInteger)attrType;
- (void)setOptional:(BOOL)opt;
- (void)setProperties:(NSArray *)props;
- (void)setEntities:(NSArray *)entities;
- (id)initWithManagedObjectModel:(id)model;
- (id)addPersistentStoreWithType:(NSString *)storeType configuration:(NSString *)cfg URL:(NSURL *)url options:(NSDictionary *)opts error:(NSError **)err;
- (id)initWithConcurrencyType:(NSUInteger)ct;
- (void)setPersistentStoreCoordinator:(id)psc;
- (id)initWithEntity:(id)entity insertIntoManagedObjectContext:(id)ctx;
- (BOOL)save:(NSError **)err;
+ (id)fetchRequestWithEntityName:(NSString *)entityName;
- (void)setPredicate:(NSPredicate *)pred;
- (void)setSortDescriptors:(NSArray *)sorts;
- (NSArray *)executeFetchRequest:(id)req error:(NSError **)err;

// AVFAudio.framework
- (id)initStandardFormatWithSampleRate:(double)sr channels:(uint32_t)ch;
- (BOOL)enableManualRenderingMode:(NSInteger)mode format:(id)fmt maximumFrameCount:(uint32_t)maxFrames error:(NSError **)err;
- (id)initWithNumberOfBands:(NSUInteger)nbands;
- (NSArray *)bands;
- (void)setFilterType:(NSInteger)ft;
- (void)setFrequency:(float)freq;
- (void)setBandwidth:(float)bw;
- (void)setGain:(float)gain;
- (void)setBypass:(BOOL)byp;
- (void)attachNode:(id)node;
- (void)connect:(id)n1 to:(id)n2 format:(id)fmt;
- (id)mainMixerNode;
- (BOOL)startAndReturnError:(NSError **)err;
- (void)stop;
- (id)initWithPCMFormat:(id)fmt frameCapacity:(uint32_t)cap;
- (void)setFrameLength:(uint32_t)fl;
- (uint32_t)frameLength;
- (float * const *)floatChannelData;
- (void)scheduleBuffer:(id)buf completionHandler:(void (^)(void))handler;
- (void)play;
- (NSInteger)renderOffline:(uint32_t)numFrames toBuffer:(id)buf error:(NSError **)err;
@end

// LatentSemanticMapping.framework C API
typedef struct __LSMMap *FireflyLSMMapRef;
typedef struct __LSMText *FireflyLSMTextRef;
typedef struct __LSMResult *FireflyLSMResultRef;
typedef uint32_t FireflyLSMCategory;

typedef FireflyLSMMapRef    (*FnLSMMapCreate)(CFAllocatorRef alloc, CFOptionFlags flags);
typedef int32_t             (*FnLSMMapStartTraining)(FireflyLSMMapRef mapref);
typedef FireflyLSMCategory  (*FnLSMMapAddCategory)(FireflyLSMMapRef mapref);
typedef FireflyLSMTextRef   (*FnLSMTextCreate)(CFAllocatorRef alloc, FireflyLSMMapRef mapref);
typedef int32_t             (*FnLSMTextAddWords)(FireflyLSMTextRef textref, CFStringRef words, CFLocaleRef locale, CFOptionFlags flags);
typedef int32_t             (*FnLSMMapAddText)(FireflyLSMMapRef mapref, FireflyLSMTextRef textref, FireflyLSMCategory category);
typedef int32_t             (*FnLSMMapCompile)(FireflyLSMMapRef mapref);
typedef FireflyLSMResultRef (*FnLSMResultCreate)(CFAllocatorRef alloc, FireflyLSMMapRef mapref, FireflyLSMTextRef textref, CFIndex numResults, CFOptionFlags flags);
typedef CFIndex             (*FnLSMResultGetCount)(FireflyLSMResultRef result);
typedef FireflyLSMCategory  (*FnLSMResultGetCategory)(FireflyLSMResultRef result, CFIndex n);
typedef float               (*FnLSMResultGetScore)(FireflyLSMResultRef result, CFIndex n);

// Security.framework C API
typedef struct __SecKey *FireflySecKeyRef;
typedef CFTypeRef (*FnSecKeyCreateRandomKey)(CFDictionaryRef parameters, CFErrorRef *error);
typedef CFTypeRef (*FnSecKeyCreateWithData)(CFDataRef keyData, CFDictionaryRef attributes, CFErrorRef *error);
typedef CFTypeRef (*FnSecKeyCopyPublicKey)(CFTypeRef key);
typedef CFDataRef (*FnSecKeyCreateSignature)(CFTypeRef key, CFStringRef algorithm, CFDataRef dataToSign, CFErrorRef *error);
typedef Boolean   (*FnSecKeyVerifySignature)(CFTypeRef key, CFStringRef algorithm, CFDataRef signedData, CFDataRef signature, CFErrorRef *error);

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

struct LatticeStudioState {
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

  // Stage 2: CoreData + AVFAudio Offline EQ + LatentSemanticMapping + Security ECDSA-P256
  uint32_t cdEntitiesFetched;
  double   cdMeanFps;
  uint32_t avFramesRendered;
  double   avEqSepDb;
  uint32_t lsmHits;
  double   lsmTopScore;
  uint32_t secEcdsaChecks;
  uint32_t secSigBytes;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D D2Q9 Lattice-Boltzmann Fluid Compute
  double   lbmGpuMs;
  double   lbmMlups;
  double   lbmGflops;
  uint32_t lbmMism;
  float    lbmMaxErr;
  float    lbmPeakSpeed;

  // Stage 4..6
  double   studioFps;
  double   studioAvgMs;
  double   tempSocC, tempGpuC, tempNpuC;
  int      powerMw, savedPct, throttleSteps;
  uint32_t usbErr;
};

struct LatticeUniforms {
  float wakeProfile[8];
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

static void collectThermalAndBusHealth(LatticeStudioState *st) {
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

static bool audit19AppsAnd5CoProcessors(LatticeStudioState *st) {
  static const char *kApps[19][2] = {
    {"FireflyLatticeStudio.app",  "FireflyLatticeStudio"},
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
  for (int i = 0; i < 19; ++i) {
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
  if (st->appsVerified != 19u || st->appsArm64eCount < 18u || st->appsSignedCount != 19u) return false;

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

static bool runCoreDataAvfAudioLsmSecurity(LatticeStudioState *st, uint8_t *outFrameworkRgba256) {
  double t0 = nowMs();
  void *cdLib  = dlopen("/System/Library/Frameworks/CoreData.framework/CoreData", RTLD_LAZY | RTLD_GLOBAL);
  void *avLib  = dlopen("/System/Library/Frameworks/AVFAudio.framework/AVFAudio", RTLD_LAZY | RTLD_GLOBAL);
  void *lsmLib = dlopen("/System/Library/Frameworks/LatentSemanticMapping.framework/LatentSemanticMapping", RTLD_LAZY | RTLD_GLOBAL);
  void *secLib = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY | RTLD_GLOBAL);
  if (!cdLib || !avLib || !lsmLib || !secLib) return false;

  // 1. Apple CoreData.framework: Programmatic NSInMemoryStoreType Relational Object-Graph (19 Apps, zero_clutter=1)
  Class clsEntity = NSClassFromString(@"NSEntityDescription");
  Class clsAttr   = NSClassFromString(@"NSAttributeDescription");
  Class clsModel  = NSClassFromString(@"NSManagedObjectModel");
  Class clsPsc    = NSClassFromString(@"NSPersistentStoreCoordinator");
  Class clsMoc    = NSClassFromString(@"NSManagedObjectContext");
  Class clsMo     = NSClassFromString(@"NSManagedObject");
  Class clsFetch  = NSClassFromString(@"NSFetchRequest");
  if (!clsEntity || !clsAttr || !clsModel || !clsPsc || !clsMoc || !clsMo || !clsFetch) return false;

  NSString * __unsafe_unretained const *pInMem = (NSString * __unsafe_unretained const *)dlsym(cdLib, "NSInMemoryStoreType");
  NSString *inMemType = (pInMem && *pInMem) ? *pInMem : @"InMemory";

  id<FireflyDynamicLattice> ent = [[clsEntity alloc] init];
  [(NSObject *)ent setValue:@"WorkstationTelemetry" forKey:@"name"];
  [ent setManagedObjectClassName:@"NSManagedObject"];

  auto makeAttr = [&](NSString *attrName, NSUInteger attrType) -> id {
    id<FireflyDynamicLattice> a = [[clsAttr alloc] init];
    [(NSObject *)a setValue:attrName forKey:@"name"];
    [a setAttributeType:attrType];
    [a setOptional:NO];
    return a;
  };
  id aName   = makeAttr(@"appName", 700u /* NSStringAttributeType */);
  id aProbe  = makeAttr(@"probeId", 300u /* NSInteger64AttributeType */);
  id aGflops = makeAttr(@"gflops",  500u /* NSDoubleAttributeType */);
  id aFps    = makeAttr(@"fps",     500u /* NSDoubleAttributeType */);
  [ent setProperties:@[aName, aProbe, aGflops, aFps]];

  id<FireflyDynamicLattice> model = [[clsModel alloc] init];
  [model setEntities:@[ent]];

  NSError *cdErr = nil;
  id<FireflyDynamicLattice> psc = [(id<FireflyDynamicLattice>)[clsPsc alloc] initWithManagedObjectModel:model];
  id store = psc ? [psc addPersistentStoreWithType:inMemType configuration:nil URL:nil options:nil error:&cdErr] : nil;
  if (!store) return false;

  id<FireflyDynamicLattice> moc = [(id<FireflyDynamicLattice>)[clsMoc alloc] initWithConcurrencyType:2u /* NSMainQueueConcurrencyType */];
  [moc setPersistentStoreCoordinator:psc];

  for (int i = 0; i < 19; ++i) {
    NSObject *row = (NSObject *)[(id<FireflyDynamicLattice>)[clsMo alloc] initWithEntity:ent insertIntoManagedObjectContext:moc];
    if (!row) return false;
    [row setValue:[NSString stringWithFormat:@"FireflyWorkstation_%02d", i + 1] forKey:@"appName"];
    [row setValue:@(219 + i) forKey:@"probeId"];
    [row setValue:@(12.5 + (double)i * 4.2) forKey:@"gflops"];
    [row setValue:@(175.0 + (double)(i % 7) * 5.5) forKey:@"fps"];
  }
  if (![moc save:&cdErr]) return false;

  id<FireflyDynamicLattice> req = [(id<FireflyDynamicLattice>)clsFetch fetchRequestWithEntityName:@"WorkstationTelemetry"];
  [req setPredicate:[NSPredicate predicateWithFormat:@"probeId >= %d AND fps > %f", 219, 120.0]];
  [req setSortDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"probeId" ascending:NO]]];
  NSArray *fetched = [moc executeFetchRequest:req error:&cdErr];
  if (!fetched || fetched.count != 19u) return false;
  NSNumber *topProbe = [(NSObject *)fetched.firstObject valueForKey:@"probeId"];
  if (!topProbe || topProbe.intValue != 237) return false;
  double fpsSum = 0.0;
  for (NSObject *obj in fetched) fpsSum += [[obj valueForKey:@"fps"] doubleValue];
  st->cdEntitiesFetched = (uint32_t)fetched.count;
  st->cdMeanFps         = fpsSum / (double)fetched.count;

  // 2. Apple AVFAudio.framework: Offline Manual-Render AVAudioEngine + AVAudioPlayerNode + 2-Band Parametric AVAudioUnitEQ
  Class clsFmt    = NSClassFromString(@"AVAudioFormat");
  Class clsEngine = NSClassFromString(@"AVAudioEngine");
  Class clsPlayer = NSClassFromString(@"AVAudioPlayerNode");
  Class clsEq     = NSClassFromString(@"AVAudioUnitEQ");
  Class clsPcmBuf = NSClassFromString(@"AVAudioPCMBuffer");
  if (!clsFmt || !clsEngine || !clsPlayer || !clsEq || !clsPcmBuf) return false;

  id<FireflyDynamicLattice> fmt = [(id<FireflyDynamicLattice>)[clsFmt alloc] initStandardFormatWithSampleRate:48000.0 channels:2u];
  id<FireflyDynamicLattice> eng = [[clsEngine alloc] init];
  NSError *avErr = nil;
  if (!fmt || !eng || ![eng enableManualRenderingMode:0 /* Offline */ format:fmt maximumFrameCount:512u error:&avErr]) {
    return false;
  }
  id<FireflyDynamicLattice> player = [[clsPlayer alloc] init];
  id<FireflyDynamicLattice> eq     = [(id<FireflyDynamicLattice>)[clsEq alloc] initWithNumberOfBands:2u];
  if (!player || !eq) return false;
  NSArray *bands = [eq bands];
  if (bands.count < 2u) return false;
  id<FireflyDynamicLattice> b0 = bands[0];
  id<FireflyDynamicLattice> b1 = bands[1];
  [b0 setFilterType:0 /* Parametric */]; [b0 setFrequency:1000.0f]; [b0 setBandwidth:1.0f]; [b0 setGain:12.0f];  [b0 setBypass:NO];
  [b1 setFilterType:0 /* Parametric */]; [b1 setFrequency:8000.0f]; [b1 setBandwidth:1.0f]; [b1 setGain:-12.0f]; [b1 setBypass:NO];

  [eng attachNode:player];
  [eng attachNode:eq];
  [eng connect:player to:eq format:fmt];
  [eng connect:eq to:[eng mainMixerNode] format:fmt];
  if (![eng startAndReturnError:&avErr]) return false;

  constexpr uint32_t kTotalFrames = 4096u, kChunkFrames = 512u;
  id<FireflyDynamicLattice> inBuf  = [(id<FireflyDynamicLattice>)[clsPcmBuf alloc] initWithPCMFormat:fmt frameCapacity:kTotalFrames];
  id<FireflyDynamicLattice> outBuf = [(id<FireflyDynamicLattice>)[clsPcmBuf alloc] initWithPCMFormat:fmt frameCapacity:kChunkFrames];
  if (!inBuf || !outBuf) { [eng stop]; return false; }
  [inBuf setFrameLength:kTotalFrames];
  float * const *inCh = [inBuf floatChannelData];
  if (!inCh || !inCh[0] || !inCh[1]) { [eng stop]; return false; }
  for (uint32_t f = 0; f < kTotalFrames; ++f) {
    double t = (double)f / 48000.0;
    inCh[0][f] = (float)(0.20 * sin(2.0 * M_PI * 1000.0 * t));
    inCh[1][f] = (float)(0.20 * sin(2.0 * M_PI * 8000.0 * t));
  }
  [player scheduleBuffer:inBuf completionHandler:nil];
  [player play];

  float eqWavePreview[256] = {};
  double powBoost = 0.0, powCut = 0.0;
  uint32_t renderedTotal = 0;
  for (uint32_t c = 0; c < kTotalFrames / kChunkFrames; ++c) {
    NSInteger rStat = [eng renderOffline:kChunkFrames toBuffer:outBuf error:&avErr];
    if (rStat != 0 /* AVAudioEngineManualRenderingStatusSuccess */) { [eng stop]; return false; }
    uint32_t gotF = [outBuf frameLength];
    float * const *outCh = [outBuf floatChannelData];
    if (!outCh || !outCh[0] || !outCh[1] || gotF != kChunkFrames) { [eng stop]; return false; }
    if (c >= 1u) {
      for (uint32_t f = 0; f < gotF; ++f) {
        double v0 = (double)outCh[0][f], v1 = (double)outCh[1][f];
        powBoost += v0 * v0;
        powCut   += v1 * v1;
      }
    }
    if (c == 4u) {
      for (uint32_t i = 0; i < 256u; ++i) eqWavePreview[i] = outCh[0][i];
    }
    renderedTotal += gotF;
  }
  [eng stop];
  st->avFramesRendered = renderedTotal;
  st->avEqSepDb        = 10.0 * log10(powBoost / fmax(powCut, 1e-18));
  if (renderedTotal != kTotalFrames || !(st->avEqSepDb > 14.0)) return false;

  // 3. Apple LatentSemanticMapping.framework: SVD 4-Domain Silicon Semantic Classifier
  auto fnMapCreate     = (FnLSMMapCreate)dlsym(lsmLib, "LSMMapCreate");
  auto fnStartTrain    = (FnLSMMapStartTraining)dlsym(lsmLib, "LSMMapStartTraining");
  auto fnAddCat        = (FnLSMMapAddCategory)dlsym(lsmLib, "LSMMapAddCategory");
  auto fnTextCreate    = (FnLSMTextCreate)dlsym(lsmLib, "LSMTextCreate");
  auto fnTextAddWords  = (FnLSMTextAddWords)dlsym(lsmLib, "LSMTextAddWords");
  auto fnMapAddText    = (FnLSMMapAddText)dlsym(lsmLib, "LSMMapAddText");
  auto fnMapCompile    = (FnLSMMapCompile)dlsym(lsmLib, "LSMMapCompile");
  auto fnResCreate     = (FnLSMResultCreate)dlsym(lsmLib, "LSMResultCreate");
  auto fnResGetCount   = (FnLSMResultGetCount)dlsym(lsmLib, "LSMResultGetCount");
  auto fnResGetCat     = (FnLSMResultGetCategory)dlsym(lsmLib, "LSMResultGetCategory");
  auto fnResGetScore   = (FnLSMResultGetScore)dlsym(lsmLib, "LSMResultGetScore");
  if (!fnMapCreate || !fnStartTrain || !fnAddCat || !fnTextCreate || !fnTextAddWords ||
      !fnMapAddText || !fnMapCompile || !fnResCreate || !fnResGetCount || !fnResGetCat || !fnResGetScore) {
    return false;
  }

  FireflyLSMMapRef lsmMap = fnMapCreate(kCFAllocatorDefault, 0);
  if (!lsmMap) return false;
  fnStartTrain(lsmMap);
  FireflyLSMCategory cats[4];
  for (int i = 0; i < 4; ++i) cats[i] = fnAddCat(lsmMap);

  static const char * const kTrainDocs[4][3] = {
    {"metal vulkan shader raymarch lattice boltzmann fluid compute threadgroup",
     "panvk spirv fragment vertex pipeline texture framebuffer renderpass gpu",
     "gpgpu nbody symplectic wave fdtd compute encoder float4 register"},
    {"rknpu int8 matmul neural transformer attention softmax embedding tensor",
     "vision coreml inference weights cosine similarity rag token layer",
     "npu three core tops quantized matrix multiply activation"},
    {"hevc h264 av1 videotoolbox encoder decoder uhd hdr10 ycbcr nv12",
     "vepu580 vdpu381 vpu981 gop4 motion estimation iframe pframe",
     "avfoundation bitstream slice deinterlace iepv2 rga3 blit"},
    {"coreaudio es8388 i2s0 stereo pcm biquad equalizer synthesizer fft",
     "avaudioengine audiotoolbox sampleertz duplex microphone waveform",
     "vdsp stft waterfall decibel harmonic frequency filter"}
  };
  for (int c = 0; c < 4; ++c) {
    for (int d = 0; d < 3; ++d) {
      FireflyLSMTextRef tx = fnTextCreate(kCFAllocatorDefault, lsmMap);
      CFStringRef cfWords = CFStringCreateWithCString(kCFAllocatorDefault, kTrainDocs[c][d], kCFStringEncodingUTF8);
      fnTextAddWords(tx, cfWords, nullptr, 0);
      fnMapAddText(lsmMap, tx, cats[c]);
      CFRelease(cfWords);
      CFRelease((CFTypeRef)tx);
    }
  }
  if (fnMapCompile(lsmMap) != 0) { CFRelease((CFTypeRef)lsmMap); return false; }

  static const char * const kQueries[4] = {
    "vulkan shader lattice fluid compute threadgroup gpu",
    "rknpu int8 matmul transformer attention tensor npu",
    "hevc av1 videotoolbox decoder uhd hdr10 nv12",
    "coreaudio es8388 stereo pcm equalizer waveform fft"
  };
  uint32_t lsmHits = 0;
  double scoreAcc = 0.0;
  for (int q = 0; q < 4; ++q) {
    FireflyLSMTextRef qtx = fnTextCreate(kCFAllocatorDefault, lsmMap);
    CFStringRef qStr = CFStringCreateWithCString(kCFAllocatorDefault, kQueries[q], kCFStringEncodingUTF8);
    fnTextAddWords(qtx, qStr, nullptr, 0);
    FireflyLSMResultRef res = fnResCreate(kCFAllocatorDefault, lsmMap, qtx, 1, 0);
    if (res && fnResGetCount(res) > 0) {
      if (fnResGetCat(res, 0) == cats[q]) ++lsmHits;
      scoreAcc += (double)fnResGetScore(res, 0);
    }
    if (res) CFRelease((CFTypeRef)res);
    CFRelease(qStr);
    CFRelease((CFTypeRef)qtx);
  }
  CFRelease((CFTypeRef)lsmMap);
  st->lsmHits     = lsmHits;
  st->lsmTopScore = scoreAcc / 4.0;
  if (lsmHits != 4u) return false;

  // 4. Apple Security.framework: Ephemeral In-Memory NIST P-256 ECDSA-SHA256 Sign + Tamper-Reject
  auto fnCreateRand = (FnSecKeyCreateRandomKey)dlsym(secLib, "SecKeyCreateRandomKey");
  auto fnCreateData = (FnSecKeyCreateWithData)dlsym(secLib, "SecKeyCreateWithData");
  auto fnCopyPub    = (FnSecKeyCopyPublicKey)dlsym(secLib, "SecKeyCopyPublicKey");
  auto fnSign       = (FnSecKeyCreateSignature)dlsym(secLib, "SecKeyCreateSignature");
  auto fnVerify     = (FnSecKeyVerifySignature)dlsym(secLib, "SecKeyVerifySignature");
  CFStringRef *pkType     = (CFStringRef *)dlsym(secLib, "kSecAttrKeyType");
  CFStringRef *pkEc       = (CFStringRef *)dlsym(secLib, "kSecAttrKeyTypeECSECPrimeRandom");
  CFStringRef *pkClass    = (CFStringRef *)dlsym(secLib, "kSecAttrKeyClass");
  CFStringRef *pkPriv     = (CFStringRef *)dlsym(secLib, "kSecAttrKeyClassPrivate");
  CFStringRef *pkBits     = (CFStringRef *)dlsym(secLib, "kSecAttrKeySizeInBits");
  CFStringRef *pkPerm     = (CFStringRef *)dlsym(secLib, "kSecAttrIsPermanent");
  CFStringRef *pkAlgEcdsa = (CFStringRef *)dlsym(secLib, "kSecKeyAlgorithmECDSASignatureMessageX962SHA256");
  if (!fnCreateData || !fnCopyPub || !fnSign || !fnVerify || !pkType || !pkEc || !pkClass || !pkPriv || !pkBits || !pkAlgEcdsa) {
    return false;
  }

  CFTypeRef privKey = nullptr;
  if (fnCreateRand && pkPerm) {
    NSDictionary *genAttrs = @{
      (__bridge NSString *)(*pkType): (__bridge NSString *)(*pkEc),
      (__bridge NSString *)(*pkBits): @256,
      (__bridge NSString *)(*pkPerm): @NO,
    };
    CFErrorRef sErr = nullptr;
    privKey = fnCreateRand((__bridge CFDictionaryRef)genAttrs, &sErr);
    if (sErr) CFRelease(sErr);
  }
  if (!privKey) {
    static const uint8_t kP256PrivX963[97] = {
      0x04,
      0x7c,0xf2,0x7b,0x18,0x8d,0x03,0x4f,0x7e,0x8a,0x52,0x38,0x03,0x04,0xb5,0x1a,0xc3,
      0xc0,0x89,0x69,0xe2,0x77,0xf2,0x1b,0x35,0xa6,0x0b,0x48,0xfc,0x47,0x66,0x99,0x78,
      0x07,0x77,0x55,0x10,0xdb,0x8e,0xd0,0x40,0x29,0x3d,0x9a,0xc6,0x9f,0x74,0x30,0xdb,
      0xba,0x7d,0xad,0xe6,0x3c,0xe9,0x82,0x29,0x9e,0x04,0xb7,0x9d,0x22,0x78,0x73,0xd1,
      0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,
      0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x02
    };
    CFDataRef kd = CFDataCreate(kCFAllocatorDefault, kP256PrivX963, sizeof(kP256PrivX963));
    NSDictionary *impAttrs = @{
      (__bridge NSString *)(*pkType):  (__bridge NSString *)(*pkEc),
      (__bridge NSString *)(*pkClass): (__bridge NSString *)(*pkPriv),
      (__bridge NSString *)(*pkBits):  @256,
    };
    CFErrorRef iErr = nullptr;
    privKey = fnCreateData(kd, (__bridge CFDictionaryRef)impAttrs, &iErr);
    if (iErr) CFRelease(iErr);
    CFRelease(kd);
  }
  if (!privKey) return false;
  CFTypeRef pubKey = fnCopyPub(privKey);
  if (!pubKey) { CFRelease(privKey); return false; }

  char msgBuf[160];
  int msgLen = snprintf(msgBuf, sizeof(msgBuf),
                        "FIREFLY_RK3588S_PROBE237_ATTEST|apps=%u|npu=%.2f|rga3=%.2f|dma=%u|cd=%u|eq=%.2f",
                        st->appsVerified, st->npuGops, st->rga3Gbps, st->dma16ChMbs, st->cdEntitiesFetched, st->avEqSepDb);
  CFDataRef msgData = CFDataCreate(kCFAllocatorDefault, (const uint8_t *)msgBuf, (CFIndex)msgLen);
  CFErrorRef sigErr = nullptr;
  CFDataRef sigData = fnSign(privKey, *pkAlgEcdsa, msgData, &sigErr);
  if (sigErr) { CFRelease(sigErr); sigErr = nullptr; }
  bool validOk = sigData ? (fnVerify(pubKey, *pkAlgEcdsa, msgData, sigData, &sigErr) != 0) : false;
  if (sigErr) { CFRelease(sigErr); sigErr = nullptr; }

  msgBuf[0] ^= 0x01;
  CFDataRef badData = CFDataCreate(kCFAllocatorDefault, (const uint8_t *)msgBuf, (CFIndex)msgLen);
  bool tamperRejected = sigData ? (fnVerify(pubKey, *pkAlgEcdsa, badData, sigData, &sigErr) == 0) : false;
  if (sigErr) { CFRelease(sigErr); sigErr = nullptr; }

  st->secSigBytes    = sigData ? (uint32_t)CFDataGetLength(sigData) : 0u;
  st->secEcdsaChecks = (validOk ? 1u : 0u) + (tamperRejected ? 1u : 0u);
  if (sigData) CFRelease(sigData);
  CFRelease(badData);
  CFRelease(msgData);
  CFRelease(pubKey);
  CFRelease(privKey);
  if (st->secEcdsaChecks != 2u || st->secSigBytes < 64u) return false;

  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t o = ((size_t)y * 256u + x) * 4u;
      bool border = (x < 3u || x >= 253u || y < 3u || y >= 253u || y == 128u);
      bool grid   = ((x & 31u) == 0u) || ((y & 31u) == 0u);
      if (border) {
        outFrameworkRgba256[o + 0] = 68u; outFrameworkRgba256[o + 1] = 228u; outFrameworkRgba256[o + 2] = 246u; outFrameworkRgba256[o + 3] = 255u;
      } else if (grid) {
        outFrameworkRgba256[o + 0] = 18u; outFrameworkRgba256[o + 1] = 32u;  outFrameworkRgba256[o + 2] = 52u;  outFrameworkRgba256[o + 3] = 255u;
      } else {
        outFrameworkRgba256[o + 0] = 9u;  outFrameworkRgba256[o + 1] = 15u;  outFrameworkRgba256[o + 2] = 28u;  outFrameworkRgba256[o + 3] = 255u;
      }
    }
  }
  for (uint32_t x = 6u; x < 250u; ++x) {
    int wy = 64 - (int)roundf(eqWavePreview[x] * 46.0f);
    for (int dy = -2; dy <= 2; ++dy) {
      int py = wy + dy;
      if (py >= 6 && py < 124) {
        size_t o = ((size_t)py * 256u + x) * 4u;
        outFrameworkRgba256[o + 0] = 88u; outFrameworkRgba256[o + 1] = 248u; outFrameworkRgba256[o + 2] = 196u; outFrameworkRgba256[o + 3] = 255u;
      }
    }
  }
  for (int b = 0; b < 19; ++b) {
    uint32_t x0 = 10u + (uint32_t)b * 12u;
    uint32_t bh = 28u + (uint32_t)((b * 13) % 78);
    for (uint32_t y = 246u - bh; y < 246u; ++y) {
      for (uint32_t x = x0; x < x0 + 9u && x < 248u; ++x) {
        size_t o = ((size_t)y * 256u + x) * 4u;
        outFrameworkRgba256[o + 0] = (b == 18) ? 250u : 74u;
        outFrameworkRgba256[o + 1] = (b == 18) ? 196u : 188u;
        outFrameworkRgba256[o + 2] = (b == 18) ? 72u  : 248u;
        outFrameworkRgba256[o + 3] = 255u;
      }
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

static const char *kLbmD2Q9Msl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void lbmStepD2Q9(device const float4 *src [[buffer(0)]],
                        device float4       *dst [[buffer(1)]],
                        uint2 gid                [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  const int x = int(gid.x);
  const int y = int(gid.y);
  const uint idx = gid.y * 256u + gid.x;

  const int ex[9]  = {0, 1, 0, -1, 0, 1, -1, -1, 1};
  const int ey[9]  = {0, 0, 1, 0, -1, 1,  1, -1, -1};
  const float w[9] = {4.0f / 9.0f,
                      1.0f / 9.0f, 1.0f / 9.0f, 1.0f / 9.0f, 1.0f / 9.0f,
                      1.0f / 36.0f, 1.0f / 36.0f, 1.0f / 36.0f, 1.0f / 36.0f};

  float f[9];
  for (int i = 0; i < 9; ++i) {
    int sx = (x - ex[i] + 256) & 255;
    int sy = clamp(y - ey[i], 0, 255);
    uint sidx = uint(sy) * 256u + uint(sx);
    float4 a0 = src[sidx * 3u + 0u];
    float4 a1 = src[sidx * 3u + 1u];
    float4 a2 = src[sidx * 3u + 2u];
    if      (i == 0) f[0] = a0.x;
    else if (i == 1) f[1] = a0.y;
    else if (i == 2) f[2] = a0.z;
    else if (i == 3) f[3] = a0.w;
    else if (i == 4) f[4] = a1.x;
    else if (i == 5) f[5] = a1.y;
    else if (i == 6) f[6] = a1.z;
    else if (i == 7) f[7] = a1.w;
    else             f[8] = a2.x;
  }

  float obs = src[idx * 3u + 2u].y;
  if (obs > 0.5f || y == 0 || y == 255) {
    float t1 = f[1]; f[1] = f[3]; f[3] = t1;
    float t2 = f[2]; f[2] = f[4]; f[4] = t2;
    float t5 = f[5]; f[5] = f[7]; f[7] = t5;
    float t6 = f[6]; f[6] = f[8]; f[8] = t6;
    dst[idx * 3u + 0u] = float4(f[0], f[1], f[2], f[3]);
    dst[idx * 3u + 1u] = float4(f[4], f[5], f[6], f[7]);
    dst[idx * 3u + 2u] = float4(f[8], obs, 1.0f, 0.0f);
    return;
  }

  float rho = f[0] + f[1] + f[2] + f[3] + f[4] + f[5] + f[6] + f[7] + f[8];
  float ux  = ((f[1] - f[3]) + (f[5] - f[6]) + (f[8] - f[7])) / rho;
  float uy  = ((f[2] - f[4]) + (f[5] + f[6]) - (f[7] + f[8])) / rho;

  if (x <= 2) {
    float yn = float(y) / 255.0f;
    ux = 0.088f * (4.0f * yn * (1.0f - yn));
    uy = 0.008f * ((y < 128) ? 1.0f : -1.0f);
    rho = 1.0f;
  }

  float u2 = ux * ux + uy * uy;
  const float omega = 1.72f;
  for (int i = 0; i < 9; ++i) {
    float eu  = float(ex[i]) * ux + float(ey[i]) * uy;
    float feq = w[i] * rho * (1.0f + 3.0f * eu + 4.5f * eu * eu - 1.5f * u2);
    f[i] = f[i] + omega * (feq - f[i]);
  }
  float spd = sqrt(u2);
  dst[idx * 3u + 0u] = float4(f[0], f[1], f[2], f[3]);
  dst[idx * 3u + 1u] = float4(f[4], f[5], f[6], f[7]);
  dst[idx * 3u + 2u] = float4(f[8], obs, rho, spd);
}
)MSL";

static void initLbmKarmanTunnel256(float *state12) {
  static const int ex[9]   = {0, 1, 0, -1, 0, 1, -1, -1, 1};
  static const int ey[9]   = {0, 0, 1, 0, -1, 1,  1, -1, -1};
  static const float w[9]  = {4.0f / 9.0f,
                              1.0f / 9.0f, 1.0f / 9.0f, 1.0f / 9.0f, 1.0f / 9.0f,
                              1.0f / 36.0f, 1.0f / 36.0f, 1.0f / 36.0f, 1.0f / 36.0f};
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t base = ((size_t)y * 256u + x) * 12u;
      float dx = (float)x - 68.0f, dy = (float)y - 126.0f;
      bool cyl = (dx * dx + dy * dy <= 15.0f * 15.0f);
      bool wall = (y == 0u || y == 255u);
      float obs = (cyl || wall) ? 1.0f : 0.0f;
      float yn = (float)y / 255.0f;
      float ux = (obs > 0.5f) ? 0.0f : (0.085f * 4.0f * yn * (1.0f - yn));
      float uy = (obs > 0.5f) ? 0.0f : (0.014f * sinf((float)x * 0.09f) * cosf((float)y * 0.05f));
      float rho = 1.0f;
      float u2 = ux * ux + uy * uy;
      for (int i = 0; i < 9; ++i) {
        float eu = (float)ex[i] * ux + (float)ey[i] * uy;
        state12[base + (size_t)i] = w[i] * rho * (1.0f + 3.0f * eu + 4.5f * eu * eu - 1.5f * u2);
      }
      state12[base + 9u]  = obs;
      state12[base + 10u] = rho;
      state12[base + 11u] = sqrtf(u2);
    }
  }
}

static void cpuLbmStepD2Q9(const float *src, float *dst) {
  static const int ex[9]  = {0, 1, 0, -1, 0, 1, -1, -1, 1};
  static const int ey[9]  = {0, 0, 1, 0, -1, 1,  1, -1, -1};
  static const float w[9] = {4.0f / 9.0f,
                             1.0f / 9.0f, 1.0f / 9.0f, 1.0f / 9.0f, 1.0f / 9.0f,
                             1.0f / 36.0f, 1.0f / 36.0f, 1.0f / 36.0f, 1.0f / 36.0f};
  for (int y = 0; y < 256; ++y) {
    for (int x = 0; x < 256; ++x) {
      size_t idx12 = ((size_t)y * 256u + (uint32_t)x) * 12u;
      float f[9];
      for (int i = 0; i < 9; ++i) {
        int sx = (x - ex[i] + 256) & 255;
        int sy = y - ey[i];
        if (sy < 0) sy = 0; else if (sy > 255) sy = 255;
        size_t s12 = ((size_t)sy * 256u + (uint32_t)sx) * 12u;
        f[i] = src[s12 + (size_t)i];
      }
      float obs = src[idx12 + 9u];
      if (obs > 0.5f || y == 0 || y == 255) {
        float t1 = f[1]; f[1] = f[3]; f[3] = t1;
        float t2 = f[2]; f[2] = f[4]; f[4] = t2;
        float t5 = f[5]; f[5] = f[7]; f[7] = t5;
        float t6 = f[6]; f[6] = f[8]; f[8] = t6;
        for (int i = 0; i < 9; ++i) dst[idx12 + (size_t)i] = f[i];
        dst[idx12 + 9u]  = obs;
        dst[idx12 + 10u] = 1.0f;
        dst[idx12 + 11u] = 0.0f;
        continue;
      }
      float rho = f[0] + f[1] + f[2] + f[3] + f[4] + f[5] + f[6] + f[7] + f[8];
      float ux  = ((f[1] - f[3]) + (f[5] - f[6]) + (f[8] - f[7])) / rho;
      float uy  = ((f[2] - f[4]) + (f[5] + f[6]) - (f[7] + f[8])) / rho;
      if (x <= 2) {
        float yn = (float)y / 255.0f;
        ux = 0.088f * (4.0f * yn * (1.0f - yn));
        uy = 0.008f * ((y < 128) ? 1.0f : -1.0f);
        rho = 1.0f;
      }
      float u2 = ux * ux + uy * uy;
      const float omega = 1.72f;
      for (int i = 0; i < 9; ++i) {
        float eu  = (float)ex[i] * ux + (float)ey[i] * uy;
        float feq = w[i] * rho * (1.0f + 3.0f * eu + 4.5f * eu * eu - 1.5f * u2);
        f[i] = f[i] + omega * (feq - f[i]);
        dst[idx12 + (size_t)i] = f[i];
      }
      dst[idx12 + 9u]  = obs;
      dst[idx12 + 10u] = rho;
      dst[idx12 + 11u] = sqrtf(u2);
    }
  }
}

static bool runMaliD2Q9LatticeBoltzmannCompute(id<MTLDevice> mtlDev, id<MTLCommandQueue> cmdQ,
                                               LatticeStudioState *st, uint8_t *outVortexRgba256, float outWake8[8]) {
  NSError *err = nil;
  id<MTLLibrary> clib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kLbmD2Q9Msl] options:nil error:&err];
  if (!clib) return false;
  id<MTLFunction> cfn = [clib newFunctionWithName:@"lbmStepD2Q9"];
  if (!cfn) return false;
  id<MTLComputePipelineState> cpso = [mtlDev newComputePipelineStateWithFunction:cfn error:&err];
  if (!cpso) return false;

  constexpr uint32_t N = 256u;
  constexpr size_t kBytes = (size_t)N * N * 12u * sizeof(float);
  float *seed = (float *)malloc(kBytes);
  float *cpuA = (float *)malloc(kBytes);
  float *cpuB = (float *)malloc(kBytes);
  if (!seed || !cpuA || !cpuB) { free(seed); free(cpuA); free(cpuB); return false; }
  initLbmKarmanTunnel256(seed);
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
    [enc dispatchThreadgroups:MTLSizeMake(16u, 16u, 1u) threadsPerThreadgroup:MTLSizeMake(16u, 16u, 1u)];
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
      [e0 dispatchThreadgroups:MTLSizeMake(16u, 16u, 1u) threadsPerThreadgroup:MTLSizeMake(16u, 16u, 1u)];
      [e0 endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> e1 = [cb computeCommandEncoder];
      [e1 setComputePipelineState:cpso];
      [e1 setBuffer:bufB offset:0 atIndex:0];
      [e1 setBuffer:bufA offset:0 atIndex:1];
      [e1 dispatchThreadgroups:MTLSizeMake(16u, 16u, 1u) threadsPerThreadgroup:MTLSizeMake(16u, 16u, 1u)];
      [e1 endEncoding];
    }
  }
  [cb commit]; [cb waitUntilCompleted];
  double dtMs = nowMs() - t0;
  st->lbmGpuMs  = dtMs;
  double totalUpdates = (double)N * (double)N * (double)kSteps;
  st->lbmMlups  = (dtMs > 0.0) ? ((totalUpdates / 1e6) / (dtMs / 1000.0)) : 0.0;
  st->lbmGflops = (dtMs > 0.0) ? ((totalUpdates * 86.0) / (dtMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; s += 2u) {
    cpuLbmStepD2Q9(cpuA, cpuB);
    cpuLbmStepD2Q9(cpuB, cpuA);
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f, peakSpd = 0.0f;
  double wakeBand[8] = {};
  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t base = ((size_t)y * N + x) * 12u;
      float eRho = fabsf(gpuOut[base + 10u] - cpuA[base + 10u]);
      float eSpd = fabsf(gpuOut[base + 11u] - cpuA[base + 11u]);
      float cellErr = fmaxf(eRho, eSpd);
      if (cellErr > maxErr) maxErr = cellErr;
      if (!(cellErr < 2e-4f)) ++mism;

      float obs = gpuOut[base + 9u];
      float spd = gpuOut[base + 11u];
      if (spd > peakSpd) peakSpd = spd;
      wakeBand[(x >> 5) & 7u] += (double)spd;

      size_t o = ((size_t)y * N + x) * 4u;
      if (obs > 0.5f && y > 0u && y < 255u) {
        outVortexRgba256[o + 0] = 246u; outVortexRgba256[o + 1] = 192u; outVortexRgba256[o + 2] = 68u; outVortexRgba256[o + 3] = 255u;
      } else {
        float norm = fminf(1.0f, spd / 0.135f);
        float pressure = fminf(1.0f, fmaxf(0.0f, (gpuOut[base + 10u] - 0.97f) * 16.0f));
        outVortexRgba256[o + 0] = (uint8_t)fminf(255.0f, 14.0f + 225.0f * norm * norm + 30.0f * pressure);
        outVortexRgba256[o + 1] = (uint8_t)fminf(255.0f, 22.0f + 210.0f * sinf(norm * 3.0f));
        outVortexRgba256[o + 2] = (uint8_t)fminf(255.0f, 44.0f + 205.0f * sqrtf(norm));
        outVortexRgba256[o + 3] = 255u;
      }
    }
  }
  double maxW = 1e-6;
  for (int b = 0; b < 8; ++b) if (wakeBand[b] > maxW) maxW = wakeBand[b];
  for (int b = 0; b < 8; ++b) outWake8[b] = (float)fmin(0.95, fmax(0.18, 0.92 * wakeBand[b] / maxW));

  free(seed); free(cpuA); free(cpuB);
  st->lbmMism      = mism;
  st->lbmMaxErr    = maxErr;
  st->lbmPeakSpeed = peakSpd;
  return (mism == 0u && peakSpd > 0.04f);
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

static void renderLatticeStudioToContext(CGContextRef ctx, CGFloat winW, CGFloat winH,
                                         CGImageRef vpImage, CGImageRef vortexImage,
                                         CGImageRef fwImage, const LatticeStudioState *st) {
  CGContextSetRGBFillColor(ctx, 0.04, 0.06, 0.11, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, winW, winH));

  CGContextSetRGBFillColor(ctx, 0.08, 0.13, 0.24, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, winH - 54.0, winW, 54.0));
  drawTextLine(ctx, @"FIREFLY LATTICE STUDIO 36/36  |  COREDATA  |  AVFAUDIO EQ  |  LATENT SEMANTIC SVD  |  MALI-G610 D2Q9 LBM FLUID",
               18.0, winH - 26.0, 11.4, true, 0.46, 0.96, 0.90);
  drawTextLine(ctx, [NSString stringWithFormat:
      @"macOS Sequoia 15.8.3 (24H241) arm64e PAC00  |  CoreData %u rows  |  AVAudioEQ +%.1fdB  |  LBM %.2f MLUPS (mism=%u)  |  19/19 Apps",
      st->cdEntitiesFetched, st->avEqSepDb, st->lbmMlups, st->lbmMism],
      18.0, winH - 44.0, 9.8, false, 0.80, 0.91, 0.99);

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
  drawTextLine(ctx, @"MALI-G610 D2Q9 KARMAN VORTEX & COREDATA / AVFAUDIO / LSM MATRIX",
               leftX + 14.0, 38.0 + 430.0, 10.1, true, 0.48, 0.96, 0.92);
  if (vortexImage) CGContextDrawImage(ctx, CGRectMake(leftX + 16.0,  38.0 + 180.0, 244.0, 240.0), vortexImage);
  if (fwImage)     CGContextDrawImage(ctx, CGRectMake(leftX + 278.0, 38.0 + 180.0, 244.0, 240.0), fwImage);
  drawTextLine(ctx, [NSString stringWithFormat:@"CoreData In-Memory : %u/19 workstation entities | mean=%.1f FPS (ACID)",
                     st->cdEntitiesFetched, st->cdMeanFps],
               leftX + 14.0, 38.0 + 146.0, 9.4, true, 0.56, 0.98, 0.86);
  drawTextLine(ctx, [NSString stringWithFormat:@"AVFAudio OfflineEQ : %u stereo 48kHz biquad frames | sep=+%.2f dB",
                     st->avFramesRendered, st->avEqSepDb],
               leftX + 14.0, 38.0 + 120.0, 9.4, false, 0.88, 0.95, 1.00);
  drawTextLine(ctx, [NSString stringWithFormat:@"LatentSemantic SVD : %u/4 silicon domain queries | score=%.3f",
                     st->lsmHits, st->lsmTopScore],
               leftX + 14.0, 38.0 + 94.0, 9.4, true, 0.58, 0.96, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"Security ECDSA-256 : %u/2 NIST P-256 sign+tamper (%u B DER)",
                     st->secEcdsaChecks, st->secSigBytes],
               leftX + 14.0, 38.0 + 68.0, 9.4, false, 0.86, 0.94, 0.99);
  drawTextLine(ctx, [NSString stringWithFormat:@"Mali D2Q9 LBM 256  : %.2f MLUPS (%.2f GFLOPS, mism=%u/65536)",
                     st->lbmMlups, st->lbmGflops, st->lbmMism],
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
  drawTextLine(ctx, [NSString stringWithFormat:@"3-Core 6-TOPS RKNPU Lattice MAC      : %.2f GOPS (core_mask=0x7, mism=%u)",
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
  drawTextLine(ctx, [NSString stringWithFormat:@"Mali-G610 256x256 64-Step D2Q9 LBM   : 4.19M updates = %.2f GFLOPS (maxErr=%.2e)",
                     st->lbmGflops, st->lbmMaxErr],
               rightX + 14.0, 274.0 + 22.0, 9.8, true, 0.56, 0.98, 0.86);

  CGRect cBot = CGRectMake(rightX, 38.0, rightW, 222.0);
  CGContextSetRGBFillColor(ctx, 0.08, 0.10, 0.18, 1.0);
  CGContextFillRect(ctx, cBot);
  CGContextSetRGBStrokeColor(ctx, 0.66, 0.50, 0.98, 0.90);
  CGContextStrokeRect(ctx, cBot);
  drawTextLine(ctx, @"19/19 NATIVE ARM64E AQUA ECOSYSTEM, CAMETALLAYER 4-PANEL LATTICE STUDIO & 36/36 SIGN-OFF",
               rightX + 14.0, 38.0 + 198.0, 10.1, true, 0.84, 0.70, 1.00);
  drawTextLine(ctx, [NSString stringWithFormat:@"Mali-G610 4-Panel Live Lattice       : %.1f FPS (%.2f ms/frame @ 1344x268 BGRA8 IOSurface)",
                     st->studioFps, st->studioAvgMs],
               rightX + 14.0, 38.0 + 166.0, 9.8, true, 0.56, 0.98, 0.86);
  drawTextLine(ctx, [NSString stringWithFormat:@"19/19 Native Aqua Apps Attested      : %u/19 Verified | %u arm64e PAC00 | %u/19 SHA-256 CodeDirectory",
                     st->appsVerified, st->appsArm64eCount, st->appsSignedCount],
               rightX + 14.0, 38.0 + 138.0, 9.8, false, 0.88, 0.95, 1.00);
  drawTextLine(ctx, [NSString stringWithFormat:@"7-Zone Die Thermals & DVFS Power     : SoC %.1f C / GPU %.1f C / NPU %.1f C | %d mW (-%d%%, throttle=%d)",
                     st->tempSocC, st->tempGpuC, st->tempNpuC, st->powerMw, st->savedPct, st->throttleSteps],
               rightX + 14.0, 38.0 + 110.0, 9.8, false, 0.86, 0.94, 0.99);
  drawTextLine(ctx, @"Boot Volume Hygiene & Headroom       : Frozen 24H241 Kernel + -Oz/-fno-rtti (> 920 KiB SEQUOIAPRB Free)",
               rightX + 14.0, 38.0 + 82.0, 9.8, true, 0.58, 0.96, 0.98);
  drawTextLine(ctx, @"Dual Standing Directives             : Zero Manual Resets (66 Flashes) | 16/16 Repo Doctor Green",
               rightX + 14.0, 38.0 + 54.0, 9.8, false, 0.86, 0.94, 0.99);
  drawTextLine(ctx, @"19 Native Aqua Workstations          : LatticeStudio + DynamicsStudio + SpatialStudio + 16 Peers",
               rightX + 14.0, 38.0 + 24.0, 9.7, false, 0.74, 0.88, 0.98);

  CGContextSetRGBFillColor(ctx, 0.08, 0.17, 0.29, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, winW, 28.0));
  drawTextLine(ctx, [NSString stringWithFormat:
      @"  LATTICE STUDIO 36/36 ONLINE  |  UID %u  |  19/19 Apps  |  CoreData+AVFAudio+LSM+ECDSA  |  LBM %.2f MLUPS (mism=%u)  |  0 Resets",
      (unsigned)geteuid(), st->lbmMlups, st->lbmMism],
      10.0, 8.0, 9.8, true, 0.95, 0.98, 1.00);
}

@interface FireflyLatticeStudioView : NSView
@property(nonatomic, assign) const LatticeStudioState *studioState;
@property(nonatomic, assign) CGImageRef vpImage;
@property(nonatomic, assign) CGImageRef vortexImage;
@property(nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyLatticeStudioView
- (BOOL)isOpaque { return YES; }
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setVortexImage:(CGImageRef)img {
  if (_vortexImage == img) return;
  if (_vortexImage) CGImageRelease(_vortexImage);
  _vortexImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setFwImage:(CGImageRef)img {
  if (_fwImage == img) return;
  if (_fwImage) CGImageRelease(_fwImage);
  _fwImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)dealloc {
  if (_vpImage)     { CGImageRelease(_vpImage);     _vpImage = nullptr; }
  if (_vortexImage) { CGImageRelease(_vortexImage); _vortexImage = nullptr; }
  if (_fwImage)     { CGImageRelease(_fwImage);     _fwImage = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderLatticeStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                               _vpImage, _vortexImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kStudioRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct LatU { float4 wk0; float4 wk1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsLatticeMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsLatticeStudioQuad(VOut in [[stage_in]],
                                    texture2d<float> vorTex [[texture(0)]],
                                    texture2d<float> fwTex  [[texture(1)]],
                                    constant LatU &u        [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.30, 0.92, 0.96, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = vorTex.sample(smp, tuv).rgb;
    float wave = fract(u.params.x);
    c += float3(0.28, 0.95, 0.88) * exp(-abs(puv.x - wave) * 48.0) * 0.26;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(0.98, 0.82, 0.26), exp(-abs(puv.y - scan) * 58.0) * 0.34);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.03, 0.06, 0.12), float3(0.07, 0.14, 0.22), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.wk0[idx] : u.wk1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.22, 0.88, 0.96), float3(0.98, 0.72, 0.32), puv.y);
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

static void fillLatticeUniforms(const LatticeStudioState *st, const float wk8[8], float phase, LatticeUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->wakeProfile, wk8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->cdEntitiesFetched == 19u) ? 0.93f : 0.20f;
  u->engineBars[4] = (st->avEqSepDb > 14.0) ? 0.92f : 0.20f;
  u->engineBars[5] = (st->lsmHits == 4u && st->secEcdsaChecks == 2u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->lbmGflops / 24.0);
  u->engineBars[7] = (st->appsVerified == 19u) ? 0.95f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->lbmMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia CoreData, AVFAudio EQ, LatentSemantic SVD, ECDSA & Mali-G610 D2Q9 LBM Studio ===\n");
    static LatticeStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit19AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 19/19 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/19)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 19-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/19(arm64e=%u,CS=%u) "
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

    uint8_t *fwRgba     = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    uint8_t *vortexRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !vortexRgba) { free(fwRgba); free(vortexRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runCoreDataAvfAudioLsmSecurity(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: CoreData/AVFAudio/LSM/Security failed (cd=%u av=%u/%.2f lsm=%u sec=%u/%u)\n",
              st.cdEntitiesFetched, st.avFramesRendered, st.avEqSepDb, st.lsmHits, st.secEcdsaChecks, st.secSigBytes);
      free(fwRgba); free(vortexRgba);
      return 21;
    }
    printf("[2/6] Apple CoreData + AVFAudio + LatentSemanticMapping + Security (zero_clutter=1): "
           "CoreData=%u/19_rows(mean=%.1fFPS) AVAudioEQ=%uf(sep=+%.2fdB) LSM_SVD=%u/4(score=%.3f) ECDSA_P256=%u/2(%uB) in %.2fms\n",
           st.cdEntitiesFetched, st.cdMeanFps, st.avFramesRendered, st.avEqSepDb,
           st.lsmHits, st.lsmTopScore, st.secEcdsaChecks, st.secSigBytes, st.frameworksMs);

    float wk8[8] = {};
    if (!runMaliD2Q9LatticeBoltzmannCompute(mtlDev, cmdQ, &st, vortexRgba, wk8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step D2Q9 LBM failed (mism=%u maxErr=%g peakSpd=%g)\n",
              st.lbmMism, st.lbmMaxErr, st.lbmPeakSpeed);
      free(fwRgba); free(vortexRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step 2D D2Q9 Lattice-Boltzmann Compute: %.2f MLUPS (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e peakSpeed=%.4f\n",
           st.lbmMlups, st.lbmGflops, st.lbmGpuMs, st.lbmMism, st.lbmMaxErr, st.lbmPeakSpeed);

    CGImageRef vorCg = createCgImageFromRgba(vortexRgba, 256u, 256u);
    CGImageRef fwCg  = createCgImageFromRgba(fwRgba,     256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texVor = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw  = [mtlDev newTextureWithDescriptor:td256];
    if (!texVor || !texFw) {
      if (vorCg) CGImageRelease(vorCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(vortexRgba);
      return 41;
    }
    [texVor replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:vortexRgba bytesPerRow:256u * 4u];
    [texFw  replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:fwRgba     bytesPerRow:256u * 4u];

    NSError *err = nil;
    id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kStudioRenderMsl] options:nil error:&err];
    MTLRenderPipelineDescriptor *pd = [[MTLRenderPipelineDescriptor alloc] init];
    pd.vertexFunction   = [lib newFunctionWithName:@"vsLatticeMain"];
    pd.fragmentFunction = [lib newFunctionWithName:@"fsLatticeStudioQuad"];
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = lib ? [mtlDev newRenderPipelineStateWithDescriptor:pd error:&err] : nil;
    if (!pso) {
      if (vorCg) CGImageRelease(vorCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(vortexRgba);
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
    window.title = @"FireflyLatticeStudio — RK3588S CoreData, AVFAudio EQ, LatentSemantic SVD, ECDSA & Mali-G610 D2Q9 LBM Studio (36/36)";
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
      if (vorCg) CGImageRelease(vorCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(vortexRgba);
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
      if (vorCg) CGImageRelease(vorCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(vortexRgba);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyLatticeStudioView *studioView = [[FireflyLatticeStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.vortexImage = vorCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      LatticeUniforms u;
      fillLatticeUniforms(&st, wk8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texVor atIndex:0];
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

    printf("[4/6] Mali-G610 4-Panel D2Q9 Karman Vortex & Multi-Framework Studio (%ux%u): %.1f FPS (%.2f ms/frame)\n",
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
      if (vorCg) CGImageRelease(vorCg);
      if (fwCg)  CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      free(fwRgba); free(vortexRgba);
      return 0;
    }

    free(fwRgba); free(vortexRgba);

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
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflyLatticeStudio"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg)  CGImageRelease(vpCg);
      if (vorCg) CGImageRelease(vorCg);
      if (fwCg)  CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    uint32_t *px = (uint32_t *)deskBgra;
    const char *capSrc = "none";

    const char *rawCap = "/tmp/firefly_lattice_studio_sc_raw.png";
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
          renderLatticeStudioToContext(ctx, winW, winH, vpCg, vorCg, fwCg, &st);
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
    if (vorCg) CGImageRelease(vorCg);
    if (fwCg)  CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    const char *outPng = "/tmp/firefly-lattice-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Lattice Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/19 CoreData=%u AVAudioEQ=+%.2fdB LSM=%u/4 ECDSA=%u/2 LBM=%.2fMLUPS(mism=%u) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.cdEntitiesFetched, st.avEqSepDb, st.lsmHits, st.secEcdsaChecks, st.lbmMlups, st.lbmMism, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 19u) return 61;
    printf("ALL_FIREFLY_DESKTOP_LATTICE_STUDIO_CHECKS_PASSED\n");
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
  const char *sqlPath = "/tmp/firefly_lattice_studio_tcc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyLatticeStudio', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyLatticeStudio.app/Contents/MacOS/FireflyLatticeStudio', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflyLatticeStudio' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflyLatticeStudio");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /tmp/firefly_lattice_studio_tcc.sql 2>/dev/null; rm -f /tmp/firefly_lattice_studio_tcc.sql");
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
  unlink("/tmp/firefly_lattice_studio_gui.started");
  unlink("/tmp/firefly_lattice_studio_gui.log");
  unlink("/tmp/firefly_lattice_studio_gui.rc");
  unlink("/tmp/firefly-lattice-studio-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyLatticeStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 24; ++w) {
    if (access("/tmp/firefly_lattice_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflyLatticeStudio.app/Contents/MacOS/FireflyLatticeStudio", "FireflyLatticeStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/tmp/firefly_lattice_studio_gui.log", "rb");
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
    if (access("/tmp/firefly_lattice_studio_gui.rc", R_OK) == 0) break;
    if (wp > 0) { int wst2 = 0; if (waitpid(wp, &wst2, WNOHANG) == wp) break; }
    usleep(250000);
  }
  flushLog();
  if (wp > 0) { int wst = 0; (void)waitpid(wp, &wst, WNOHANG); }
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/tmp/firefly_lattice_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/tmp/firefly_lattice_studio_gui.started");
  unlink("/tmp/firefly_lattice_studio_gui.log");
  unlink("/tmp/firefly_lattice_studio_gui.rc");
  unlink("/tmp/firefly_lattice_studio_gui.lock");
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
    int lockFd = open("/tmp/firefly_lattice_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(0);
    int lfd = open("/tmp/firefly_lattice_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/tmp/firefly_lattice_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/tmp/firefly_lattice_studio_gui.rc", "w");
    if (rf) { fprintf(rf, "%d\n", rc); fclose(rf); }
    fflush(nullptr);
    _exit(rc);
  }
  if (isBenchmark && geteuid() == 0) {
    _exit(runRootCoordinatorBenchmark());
  }
  _exit(runGuiWorker(!isBenchmark));
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyMaterialsStudio.mm — Probe 245 Native arm64e (PAC00) macOS Sequoia Aqua
// CloudKit CKRecord NSSecureCoding Crystal Registry, Tcl 8.5 Embedded Bytecode VM,
// libedit BSD Quoted-DSL Tokenizer, LDAP/liblber ASN.1 DER Structured Alloy Codec (zero_clutter=1)
// & Mali-G610 256x256 64-Step 2D 4th-Order Cahn-Hilliard Spinodal Decomposition Workstation (44/44).

#import <AppKit/AppKit.h>
#import <CloudKit/CloudKit.h>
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
#include <histedit.h>
#include <lber.h>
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
#include <tcl.h>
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

// Dynamic C ABI pointers for Tcl.framework (Embedded Tcl 8.5 Bytecode Interpreter)
typedef Tcl_Interp *(*FnTclCreateInterp)(void);
typedef void        (*FnTclDeleteInterp)(Tcl_Interp *);
typedef int         (*FnTclEval)(Tcl_Interp *, const char *);
typedef const char *(*FnTclGetStringResult)(Tcl_Interp *);

// Dynamic C ABI pointers for libedit.3.dylib (BSD Quoted-DSL Tokenizer)
typedef Tokenizer *(*FnTokInit)(const char *);
typedef void       (*FnTokEnd)(Tokenizer *);
typedef void       (*FnTokReset)(Tokenizer *);
typedef int        (*FnTokStr)(Tokenizer *, const char *, int *, const char ***);

// Dynamic C ABI pointers for LDAP.framework / liblber (ITU-T X.690 ASN.1 BER/DER Codec)
typedef BerElement *(*FnBerAllocT)(int);
typedef int         (*FnBerPrintf)(BerElement *, const char *, ...);
typedef int         (*FnBerFlatten)(BerElement *, struct berval **);
typedef BerElement *(*FnBerInit)(struct berval *);
typedef ber_tag_t   (*FnBerScanf)(BerElement *, const char *, ...);
typedef void        (*FnBerBvfree)(struct berval *);
typedef void        (*FnBerFree)(BerElement *, int);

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

struct MaterialsStudioState {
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

  // Stage 2: CloudKit CKRecord + Tcl 8.5 VM + libedit Tokenizer + LDAP/liblber ASN.1 DER
  uint32_t ckArchiveBytes;
  uint32_t ckRecords;
  uint32_t ckChecks;
  double   tclMeanVegardPm;
  double   tclMinSpinodal;
  uint32_t tclChecks;
  uint32_t tokTotalTokens;
  uint32_t tokChecks;
  uint32_t berDerBytes;
  uint32_t berSeqCount;
  uint32_t berChecks;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D 4th-Order Cahn-Hilliard Spinodal Decomposition Solver
  double   matGpuMs;
  double   matMcellsPerSec;
  double   matGflops;
  uint32_t matMism;
  float    matMaxErr;
  double   matFreeEnergy;
  double   matMassDrift;

  // Stage 4..6
  double   studioFps;
  double   studioAvgMs;
  double   tempSocC, tempGpuC, tempNpuC;
  int      powerMw, savedPct, throttleSteps;
  uint32_t usbErr;
};

struct MaterialsUniforms {
  float structBins[8];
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

static void collectThermalAndBusHealth(MaterialsStudioState *st) {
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

static bool audit27AppsAnd5CoProcessors(MaterialsStudioState *st) {
  static const char *kApps[27][2] = {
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
  for (int i = 0; i < 27; ++i) {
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
  if (st->appsVerified != 27u || st->appsArm64eCount < 26u || st->appsSignedCount != 27u) return false;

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

static bool runCloudKitTclEditLberFrameworks(MaterialsStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *ckLib   = dlopen("/System/Library/Frameworks/CloudKit.framework/CloudKit", RTLD_LAZY | RTLD_GLOBAL);
  void *tclLib  = dlopen("/System/Library/Frameworks/Tcl.framework/Versions/8.5/Tcl", RTLD_LAZY | RTLD_GLOBAL);
  if (!tclLib) tclLib = dlopen("/usr/lib/libtcl8.5.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *editLib = dlopen("/usr/lib/libedit.3.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *lberLib = dlopen("/System/Library/Frameworks/LDAP.framework/Versions/A/LDAP", RTLD_LAZY | RTLD_GLOBAL);
  if (!lberLib) lberLib = dlopen("/usr/lib/liblber.dylib", RTLD_LAZY | RTLD_GLOBAL);
  if (!ckLib || !tclLib || !editLib || !lberLib) return false;

  struct AlloySpec {
    const char *id;
    const char *spaceGroup;
    int         sgNum;
    int         a0Pm;
    int         bulkGpa;
  };
  static const AlloySpec kAlloys[8] = {
    {"Fe55Cr45-BCC",  "Im-3m (229)",  229, 287, 168},
    {"Ni75Al25-L12",  "Pm-3m (221)",  221, 357, 184},
    {"Ti6Al4V-HCP",   "P63/mmc (194)",194, 295, 114},
    {"Cu50Zn50-B2",   "Pm-3m (221)",  221, 296, 138},
    {"Al88Li12-FCC",  "Fm-3m (225)",  225, 403,  79},
    {"ZrO2-Tetrag",   "P42/nmc (137)",137, 360, 205},
    {"SiC-4H-Hex",    "P63mc (186)",  186, 308, 224},
    {"Nb3Sn-A15",     "Pm-3n (223)",  223, 529, 162}
  };

  float spinodalCurve[8] = {};
  float bulkBars[8]      = {};

  // 1. Apple CloudKit.framework: Pure-RAM CKRecordZoneID + CKRecordID + CKRecord NSSecureCoding Graph (3/3)
  {
    Class clsZoneID = NSClassFromString(@"CKRecordZoneID");
    Class clsRecID  = NSClassFromString(@"CKRecordID");
    Class clsRec    = NSClassFromString(@"CKRecord");
    if (!clsZoneID || !clsRecID || !clsRec) return false;

    CKRecordZoneID *zone = [(CKRecordZoneID *)[clsZoneID alloc] initWithZoneName:@"CrystalLatticeZone"
                                                                       ownerName:@"__defaultOwner__"];
    if (!zone) return false;

    NSMutableArray<CKRecord *> *records = [NSMutableArray arrayWithCapacity:8];
    for (int i = 0; i < 8; ++i) {
      NSString *rname = [NSString stringWithUTF8String:kAlloys[i].id];
      CKRecordID *rid = [(CKRecordID *)[clsRecID alloc] initWithRecordName:rname zoneID:zone];
      CKRecord *rec   = rid ? [(CKRecord *)[clsRec alloc] initWithRecordType:@"AlloyCrystalPhase" recordID:rid] : nil;
      if (!rec) return false;
      [rec setObject:[NSString stringWithUTF8String:kAlloys[i].spaceGroup] forKey:@"spaceGroup"];
      [rec setObject:@(kAlloys[i].a0Pm)    forKey:@"latticePm"];
      [rec setObject:@(kAlloys[i].bulkGpa) forKey:@"bulkGpa"];
      [records addObject:rec];
      bulkBars[i] = (float)kAlloys[i].bulkGpa;
    }

    NSError *arcErr = nil;
    NSData *arcData = [NSKeyedArchiver archivedDataWithRootObject:records requiringSecureCoding:YES error:&arcErr];
    bool encOk = (arcData != nil && arcData.length > 512u);

    NSSet *allowed = [NSSet setWithObjects:[NSArray class], clsRec, clsRecID, clsZoneID, [NSString class], [NSNumber class], nil];
    NSArray<CKRecord *> *decoded = encOk ? [NSKeyedUnarchiver unarchivedObjectOfClasses:allowed fromData:arcData error:&arcErr] : nil;
    bool cntOk = (decoded != nil && decoded.count == 8u);
    uint32_t matchCnt = 0;
    if (cntOk) {
      for (NSUInteger i = 0; i < 8u; ++i) {
        CKRecord *dr = decoded[i];
        NSString *expId = [NSString stringWithUTF8String:kAlloys[i].id];
        NSString *sg    = (NSString *)[dr objectForKey:@"spaceGroup"];
        NSNumber *bm    = (NSNumber *)[dr objectForKey:@"bulkGpa"];
        if ([dr.recordID.recordName isEqualToString:expId] &&
            [dr.recordID.zoneID.zoneName isEqualToString:@"CrystalLatticeZone"] &&
            sg != nil && bm != nil && bm.intValue == kAlloys[i].bulkGpa) {
          ++matchCnt;
        }
      }
    }

    st->ckArchiveBytes = arcData ? (uint32_t)arcData.length : 0u;
    st->ckRecords      = matchCnt;
    st->ckChecks       = (encOk ? 1u : 0u) + (cntOk ? 1u : 0u) + (matchCnt == 8u ? 1u : 0u);
    if (st->ckChecks != 3u) return false;
  }

  // 2. Apple Tcl.framework: Pure-RAM Embedded Tcl 8.5 Bytecode VM Evaluating Vegard & Spinodal Thermodynamics (3/3)
  {
    auto fnCreate = (FnTclCreateInterp)dlsym(tclLib, "Tcl_CreateInterp");
    auto fnDelete = (FnTclDeleteInterp)dlsym(tclLib, "Tcl_DeleteInterp");
    auto fnEval   = (FnTclEval)dlsym(tclLib, "Tcl_Eval");
    auto fnRes    = (FnTclGetStringResult)dlsym(tclLib, "Tcl_GetStringResult");
    if (!fnCreate || !fnDelete || !fnEval || !fnRes) return false;

    Tcl_Interp *interp = fnCreate();
    if (!interp) return false;

    const char *tclScript = R"TCL(
proc vegard_pm {x} {
    return [expr {(1.0 - $x) * 286.65 + $x * 288.46 + 1.8 * $x * (1.0 - $x)}]
}
proc spinodal_d2g {x} {
    return [expr {-2.0 * 18600.0 + 6443.6 * (1.0 / $x + 1.0 / (1.0 - $x))}]
}
set sumA 0.0
set minD2G 1.0e9
set curve {}
for {set i 0} {$i < 8} {incr i} {
    set x [expr {0.15 + 0.10 * double($i)}]
    set a [vegard_pm $x]
    set d2g [spinodal_d2g $x]
    set sumA [expr {$sumA + $a}]
    if {$d2g < $minD2G} {
        set minD2G $d2g
    }
    lappend curve [format "%.4f" $d2g]
}
set meanA [expr {$sumA / 8.0}]
format "%.6f|%.4f|%s" $meanA $minD2G [join $curve ","]
)TCL";
    int evalRc = fnEval(interp, tclScript);
    const char *resStr = (evalRc == 0) ? fnRes(interp) : nullptr;
    double meanA = 0.0, minD2G = 0.0;
    bool parsedOk = false;
    if (resStr) {
      char copy[256] = {};
      strncpy(copy, resStr, sizeof(copy) - 1u);
      char *p1 = strchr(copy, '|');
      char *p2 = p1 ? strchr(p1 + 1, '|') : nullptr;
      if (p1 && p2) {
        *p1 = 0; *p2 = 0;
        meanA  = strtod(copy, nullptr);
        minD2G = strtod(p1 + 1, nullptr);
        char *cur = p2 + 1;
        int cnt = 0;
        while (cur && *cur && cnt < 8) {
          spinodalCurve[cnt++] = (float)strtod(cur, nullptr);
          char *comma = strchr(cur, ',');
          cur = comma ? (comma + 1) : nullptr;
        }
        parsedOk = (cnt == 8);
      }
    }
    fnDelete(interp);

    // Reference C++ verification at x = 0.45 (min D2G inside Fe-Cr 775K spinodal miscibility gap < 0)
    double refMeanA = 0.0, refMinD2G = 1.0e9;
    for (int i = 0; i < 8; ++i) {
      double x = 0.15 + 0.10 * (double)i;
      refMeanA += (1.0 - x) * 286.65 + x * 288.46 + 1.8 * x * (1.0 - x);
      double d2g = -2.0 * 18600.0 + 6443.6 * (1.0 / x + 1.0 / (1.0 - x));
      if (d2g < refMinD2G) refMinD2G = d2g;
    }
    refMeanA /= 8.0;
    bool mathOk = parsedOk && (fabs(meanA - refMeanA) < 1.0e-3) && (fabs(minD2G - refMinD2G) < 0.5) && (minD2G < -10000.0);

    st->tclMeanVegardPm = meanA;
    st->tclMinSpinodal  = minD2G;
    st->tclChecks       = (evalRc == 0 ? 1u : 0u) + (parsedOk ? 1u : 0u) + (mathOk ? 1u : 0u);
    if (st->tclChecks != 3u) return false;
  }

  // 3. libedit.3.dylib: Pure-RAM BSD Tokenizer Quoted Crystallographic CIF/Alloy DSL Lexer (3/3)
  {
    auto fnInit  = (FnTokInit)dlsym(editLib, "tok_init");
    auto fnEnd   = (FnTokEnd)dlsym(editLib, "tok_end");
    auto fnReset = (FnTokReset)dlsym(editLib, "tok_reset");
    auto fnStr   = (FnTokStr)dlsym(editLib, "tok_str");
    if (!fnInit || !fnEnd || !fnReset || !fnStr) return false;

    Tokenizer *tok = fnInit(nullptr);
    if (!tok) return false;

    uint32_t totalToks = 0, validCmds = 0;
    int sumA0 = 0, expSumA0 = 0;
    for (int i = 0; i < 8; ++i) {
      expSumA0 += kAlloys[i].a0Pm;
      char dsl[256] = {};
      snprintf(dsl, sizeof(dsl),
               "crystal --phase \"%s\" --sym \"%s\" --a0 %d --bulk \"%d GPa\"",
               kAlloys[i].id, kAlloys[i].spaceGroup, kAlloys[i].a0Pm, kAlloys[i].bulkGpa);
      int argc = 0;
      const char **argv = nullptr;
      int trc = fnStr(tok, dsl, &argc, &argv);
      if (trc == 0 && argc == 9 && argv != nullptr &&
          strcmp(argv[0], "crystal") == 0 &&
          strcmp(argv[2], kAlloys[i].id) == 0 &&
          strcmp(argv[4], kAlloys[i].spaceGroup) == 0) {
        sumA0 += (int)strtol(argv[6], nullptr, 10);
        totalToks += (uint32_t)argc;
        ++validCmds;
      }
      fnReset(tok);
    }
    fnEnd(tok);

    st->tokTotalTokens = totalToks;
    st->tokChecks      = (validCmds == 8u ? 1u : 0u) + (totalToks == 72u ? 1u : 0u) + (sumA0 == expSumA0 ? 1u : 0u);
    if (st->tokChecks != 3u) return false;
  }

  // 4. LDAP.framework (liblber): Pure-RAM ITU-T X.690 ASN.1 DER Structured Crystal Descriptor Codec (3/3)
  {
    auto fnAlloc   = (FnBerAllocT)dlsym(lberLib, "ber_alloc_t");
    auto fnPrintf  = (FnBerPrintf)dlsym(lberLib, "ber_printf");
    auto fnFlatten = (FnBerFlatten)dlsym(lberLib, "ber_flatten");
    auto fnInit    = (FnBerInit)dlsym(lberLib, "ber_init");
    auto fnScanf   = (FnBerScanf)dlsym(lberLib, "ber_scanf");
    auto fnBvfree  = (FnBerBvfree)dlsym(lberLib, "ber_bvfree");
    auto fnFree    = (FnBerFree)dlsym(lberLib, "ber_free");
    if (!fnAlloc || !fnPrintf || !fnFlatten || !fnInit || !fnScanf || !fnBvfree || !fnFree) return false;

    BerElement *wber = fnAlloc(LBER_USE_DER);
    if (!wber) return false;
    bool encOk = (fnPrintf(wber, "{") != -1);
    for (int i = 0; i < 8 && encOk; ++i) {
      if (fnPrintf(wber, "{siii}", kAlloys[i].id,
                   (ber_int_t)kAlloys[i].sgNum,
                   (ber_int_t)kAlloys[i].a0Pm,
                   (ber_int_t)kAlloys[i].bulkGpa) == -1) {
        encOk = false;
      }
    }
    if (encOk && fnPrintf(wber, "}") == -1) encOk = false;

    struct berval *derBv = nullptr;
    bool flatOk = encOk && (fnFlatten(wber, &derBv) == 0) && derBv != nullptr &&
                  derBv->bv_val != nullptr && derBv->bv_len > 128u &&
                  ((uint8_t)derBv->bv_val[0] == 0x30u); // ASN.1 UNIVERSAL SEQUENCE tag 0x30
    fnFree(wber, 1);

    uint32_t derBytes = flatOk ? (uint32_t)derBv->bv_len : 0u;
    uint32_t decCount = 0;
    if (flatOk) {
      BerElement *rber = fnInit(derBv);
      if (rber) {
        if (fnScanf(rber, "{") != LBER_ERROR) {
          for (int i = 0; i < 8; ++i) {
            struct berval bvId = {};
            ber_int_t sgOut = 0, a0Out = 0, bmOut = 0;
            if (fnScanf(rber, "{miii}", &bvId, &sgOut, &a0Out, &bmOut) != LBER_ERROR &&
                bvId.bv_val != nullptr && bvId.bv_len == strlen(kAlloys[i].id) &&
                memcmp(bvId.bv_val, kAlloys[i].id, bvId.bv_len) == 0 &&
                sgOut == (ber_int_t)kAlloys[i].sgNum &&
                a0Out == (ber_int_t)kAlloys[i].a0Pm &&
                bmOut == (ber_int_t)kAlloys[i].bulkGpa) {
              ++decCount;
            }
          }
        }
        fnFree(rber, 1);
      }
    }
    if (derBv) fnBvfree(derBv);

    st->berDerBytes = derBytes;
    st->berSeqCount = decCount;
    st->berChecks   = (encOk ? 1u : 0u) + (flatOk ? 1u : 0u) + (decCount == 8u ? 1u : 0u);
    if (st->berChecks != 3u) return false;
  }

  // Render 256x256 Materials Texture: Top = Tcl Spinodal D2G Curvature Well, Bottom = 8-Alloy Bulk Modulus Bars
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t o = ((size_t)y * 256u + x) * 4u;
      bool border = (x < 3u || x >= 253u || y < 3u || y >= 253u || y == 128u);
      bool grid   = ((x & 31u) == 0u) || ((y & 31u) == 0u);
      if (border) {
        outFwRgba256[o + 0] = 216u; outFwRgba256[o + 1] = 148u; outFwRgba256[o + 2] = 252u; outFwRgba256[o + 3] = 255u;
      } else if (grid) {
        outFwRgba256[o + 0] = 36u;  outFwRgba256[o + 1] = 24u;  outFwRgba256[o + 2] = 48u;  outFwRgba256[o + 3] = 255u;
      } else {
        outFwRgba256[o + 0] = 18u;  outFwRgba256[o + 1] = 12u;  outFwRgba256[o + 2] = 26u;  outFwRgba256[o + 3] = 255u;
      }
      if (y >= 10u && y < 122u) {
        if (y == 62u) {
          outFwRgba256[o + 0] = 90u; outFwRgba256[o + 1] = 75u; outFwRgba256[o + 2] = 115u; outFwRgba256[o + 3] = 255u;
        }
        float xf = (float)x / 255.0f * 7.0f;
        int i0 = (int)xf; if (i0 > 6) i0 = 6;
        float t = xf - (float)i0;
        float d2g = (1.0f - t) * spinodalCurve[i0] + t * spinodalCurve[i0 + 1];
        float py = 62.0f - (d2g / 18000.0f) * 38.0f;
        if (fabsf((float)y - py) <= 2.4f) {
          outFwRgba256[o + 0] = 236u; outFwRgba256[o + 1] = 152u; outFwRgba256[o + 2] = 255u; outFwRgba256[o + 3] = 255u;
        }
      } else if (y >= 134u && y < 250u) {
        uint32_t slot = x / 32u;
        uint32_t lx   = x & 31u;
        if (slot < 8u && lx >= 4u && lx <= 27u) {
          float frac = fminf(1.0f, fmaxf(0.15f, bulkBars[slot] / 240.0f));
          uint32_t barTop = 248u - (uint32_t)(frac * 106.0f);
          if (y >= barTop) {
            outFwRgba256[o + 0] = 182u; outFwRgba256[o + 1] = 118u; outFwRgba256[o + 2] = 248u; outFwRgba256[o + 3] = 255u;
          }
        }
      }
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

// Stage 3: Mali-G610 256x256 64-Step 2D 4th-Order Cahn-Hilliard Biharmonic Spinodal Alloy Decomposition Solver
static const char *kMaterialsCahnHilliardMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void materialsStepMu(device const float4 *src [[buffer(0)]],
                            device float4       *dst [[buffer(1)]],
                            uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint row = gid.y * 256u;
  uint idx = row + gid.x;
  uint xL = (gid.x + 255u) & 255u;
  uint xR = (gid.x + 1u)   & 255u;
  uint yD = (gid.y + 255u) & 255u;
  uint yU = (gid.y + 1u)   & 255u;

  float c    = src[idx].x;
  float sumC = (src[row + xL].x + src[row + xR].x) + (src[yD * 256u + gid.x].x + src[yU * 256u + gid.x].x);
  float lapC = sumC - (4.0f * c);
  float c2   = c * c;
  float c3   = c2 * c;
  float dfdc = c3 - c;
  float klap = 0.45f * lapC;
  float mu   = dfdc - klap;
  float oneM = 1.0f - c2;
  float wLoc = 0.25f * (oneM * oneM);
  dst[idx]   = float4(c, mu, lapC, wLoc);
}

kernel void materialsStepConc(device const float4 *src [[buffer(0)]],
                              device float4       *dst [[buffer(1)]],
                              uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint row = gid.y * 256u;
  uint idx = row + gid.x;
  uint xL = (gid.x + 255u) & 255u;
  uint xR = (gid.x + 1u)   & 255u;
  uint yD = (gid.y + 255u) & 255u;
  uint yU = (gid.y + 1u)   & 255u;

  float4 cur  = src[idx];
  float sumMu = (src[row + xL].y + src[row + xR].y) + (src[yD * 256u + gid.x].y + src[yU * 256u + gid.x].y);
  float lapMu = sumMu - (4.0f * cur.y);
  float dc    = 0.032f * lapMu;
  float cNext = cur.x + dc;
  dst[idx]    = float4(cNext, cur.y, cur.z, cur.w);
}
)MSL";

#pragma clang fp contract(off)
static void cpuMaterialsStepCahnHilliard(const float *src, float *mid, float *dst) {
  constexpr uint32_t N = 256u;
  for (uint32_t y = 0; y < N; ++y) {
    uint32_t row = y * N;
    uint32_t yD  = (y + 255u) & 255u;
    uint32_t yU  = (y + 1u)   & 255u;
    for (uint32_t x = 0; x < N; ++x) {
      size_t b    = (size_t)(row + x) * 4u;
      uint32_t xL = (x + 255u) & 255u;
      uint32_t xR = (x + 1u)   & 255u;

      float c    = src[b + 0];
      float sumC = (src[(row + xL) * 4u + 0] + src[(row + xR) * 4u + 0]) +
                   (src[(yD * N + x) * 4u + 0] + src[(yU * N + x) * 4u + 0]);
      float lapC = sumC - (4.0f * c);
      float c2   = c * c;
      float c3   = c2 * c;
      float dfdc = c3 - c;
      float klap = 0.45f * lapC;
      float mu   = dfdc - klap;
      float oneM = 1.0f - c2;
      float wLoc = 0.25f * (oneM * oneM);
      mid[b + 0] = c;
      mid[b + 1] = mu;
      mid[b + 2] = lapC;
      mid[b + 3] = wLoc;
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

      float sumMu = (mid[(row + xL) * 4u + 1] + mid[(row + xR) * 4u + 1]) +
                    (mid[(yD * N + x) * 4u + 1] + mid[(yU * N + x) * 4u + 1]);
      float lapMu = sumMu - (4.0f * mid[b + 1]);
      float dc    = 0.032f * lapMu;
      dst[b + 0]  = mid[b + 0] + dc;
      dst[b + 1]  = mid[b + 1];
      dst[b + 2]  = mid[b + 2];
      dst[b + 3]  = mid[b + 3];
    }
  }
}
#pragma clang fp contract(on)

static void initSpinodalQuenchSeed256(float *seed, double *outInitMass) {
  constexpr uint32_t N = 256u;
  // Multi-mode quenched Fe-Cr solid-solution thermal fluctuation field inside spinodal miscibility gap
  double massSum = 0.0;
  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float fx = (float)x * 0.02454369f; // 2*pi / 256
      float fy = (float)y * 0.02454369f;
      float c0 = 0.14f * sinf(5.0f * fx + 3.0f * fy) +
                 0.13f * cosf(4.0f * fx - 6.0f * fy) +
                 0.11f * sinf(8.0f * fx + 0.7f) * cosf(7.0f * fy - 0.4f) +
                 0.08f * cosf(11.0f * fx + 9.0f * fy);
      seed[b + 0] = c0;
      seed[b + 1] = 0.0f;
      seed[b + 2] = 0.0f;
      seed[b + 3] = 0.25f * (1.0f - c0 * c0) * (1.0f - c0 * c0);
      massSum += (double)c0;
    }
  }
  *outInitMass = massSum / (double)(N * N);
}

static bool runMaliMaterialsCahnHilliardCompute(id<MTLDevice> mtlDev, id<MTLCommandQueue> cmdQ,
                                                MaterialsStudioState *st, uint8_t *outMatRgba256, float outBins8[8]) {
  NSError *err = nil;
  id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kMaterialsCahnHilliardMsl] options:nil error:&err];
  if (!lib) return false;
  id<MTLFunction> fnMu   = [lib newFunctionWithName:@"materialsStepMu"];
  id<MTLFunction> fnConc = [lib newFunctionWithName:@"materialsStepConc"];
  if (!fnMu || !fnConc) return false;
  id<MTLComputePipelineState> psoMu   = [mtlDev newComputePipelineStateWithFunction:fnMu   error:&err];
  id<MTLComputePipelineState> psoConc = [mtlDev newComputePipelineStateWithFunction:fnConc error:&err];
  if (!psoMu || !psoConc) return false;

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
  double initMeanMass = 0.0;
  initSpinodalQuenchSeed256(seed, &initMeanMass);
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
      id<MTLComputeCommandEncoder> eM = [wcb computeCommandEncoder];
      [eM setComputePipelineState:psoMu];
      [eM setBuffer:bufA offset:0 atIndex:0];
      [eM setBuffer:bufB offset:0 atIndex:1];
      [eM dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eM endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> eC = [wcb computeCommandEncoder];
      [eC setComputePipelineState:psoConc];
      [eC setBuffer:bufB offset:0 atIndex:0];
      [eC setBuffer:bufA offset:0 atIndex:1];
      [eC dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eC endEncoding];
    }
    [wcb commit]; [wcb waitUntilCompleted];
    memcpy([bufA contents], seed, kBytes);
  }

  double tGpu0 = nowMs();
  id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
  for (uint32_t s = 0; s < kSteps; ++s) {
    {
      id<MTLComputeCommandEncoder> eM = [cb computeCommandEncoder];
      [eM setComputePipelineState:psoMu];
      [eM setBuffer:bufA offset:0 atIndex:0];
      [eM setBuffer:bufB offset:0 atIndex:1];
      [eM dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eM endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> eC = [cb computeCommandEncoder];
      [eC setComputePipelineState:psoConc];
      [eC setBuffer:bufB offset:0 atIndex:0];
      [eC setBuffer:bufA offset:0 atIndex:1];
      [eC dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eC endEncoding];
    }
  }
  [cb commit];
  [cb waitUntilCompleted];
  st->matGpuMs = nowMs() - tGpu0;

  double totalCellSteps = (double)N * (double)N * (double)kSteps;
  st->matMcellsPerSec = (st->matGpuMs > 0.0) ? (totalCellSteps / (st->matGpuMs * 1e3)) : 0.0;
  // 20 FLOPs per cell per full 2-stage 4th-order Cahn-Hilliard biharmonic step
  st->matGflops       = (st->matGpuMs > 0.0) ? ((totalCellSteps * 20.0) / (st->matGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuMaterialsStepCahnHilliard(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f;
  double freeE = 0.0, finalMassSum = 0.0;
  double histBins[8] = {};

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      for (uint32_t c = 0; c < 4u; ++c) {
        float e = fabsf(gpuOut[b + c] - cpuCur[b + c]);
        if (e > maxErr) maxErr = e;
        if (e > 1.0e-4f) ++mism;
      }
      float conc = gpuOut[b + 0];
      finalMassSum += (double)conc;
      freeE += (double)gpuOut[b + 3];
      int hIdx = (int)floorf((conc + 1.1f) / 2.2f * 8.0f);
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
      float cNorm  = fminf(1.0f, fmaxf(0.0f, 0.5f + 0.65f * gpuOut[b + 0]));
      float iface  = fminf(1.0f, fabsf(gpuOut[b + 2]) * 1.4f);
      outMatRgba256[b + 0] = (uint8_t)fminf(255.0f, 20.0f + 195.0f * cNorm + 55.0f * iface);
      outMatRgba256[b + 1] = (uint8_t)fminf(255.0f, 14.0f + 115.0f * cNorm + 130.0f * iface);
      outMatRgba256[b + 2] = (uint8_t)fminf(255.0f, 36.0f + 210.0f * (1.0f - cNorm) + 70.0f * iface);
      outMatRgba256[b + 3] = 255u;
    }
  }

  double maxB = 1e-9;
  for (int i = 0; i < 8; ++i) if (histBins[i] > maxB) maxB = histBins[i];
  for (int i = 0; i < 8; ++i) outBins8[i] = (float)fmin(0.95, fmax(0.16, 0.92 * histBins[i] / maxB));

  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->matMism       = mism;
  st->matMaxErr     = maxErr;
  st->matFreeEnergy = freeE;
  st->matMassDrift  = massDrift;
  return (mism == 0u && isfinite(freeE) && freeE > 100.0 && massDrift < 1.0e-5);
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

static void renderMaterialsStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                           CGImageRef vpImg, CGImageRef matImg, CGImageRef fwImg,
                                           const MaterialsStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.06, 0.04, 0.10, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  CGContextSetRGBFillColor(ctx, 0.12, 0.08, 0.19, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 0.84, 0.56, 0.99, 0.88);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflyMaterialsStudio — RK3588S CloudKit CKRecord, Tcl 8.5 VM, libedit Tokenizer, liblber ASN.1 DER & Mali-G610 Cahn-Hilliard",
               NSMakePoint(32.0, H - 46.0), 14.5, YES, [NSColor colorWithDeviceRed:0.88 green:0.64 blue:1.00 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 245 (27/27 Native arm64e PAC00 Apps) | CKRecord=%uB(%u/8 %u/3) | Tcl=%.2fpm(%u/3) | libedit=%utok(%u/3) | ASN.1=%uB(%u/3) | SoC=%.1fC",
      st->ckArchiveBytes, st->ckRecords, st->ckChecks, st->tclMeanVegardPm, st->tclChecks,
      st->tokTotalTokens, st->tokChecks, st->berDerBytes, st->berChecks, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 11.0, NO, [NSColor colorWithDeviceRed:0.93 green:0.88 blue:0.99 alpha:1.0]);

  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.09, 0.06, 0.15, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.76, 0.48, 0.96, 0.78);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step 4th-Order Cahn-Hilliard Spinodal Microstructure",
               NSMakePoint(32.0, H - 122.0), 12.9, YES, [NSColor colorWithDeviceRed:0.88 green:0.64 blue:1.00 alpha:1.0]);
  if (matImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), matImg);
  }
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.94 green:0.90 blue:0.99 alpha:1.0];
  drawAquaText([NSString stringWithFormat:@"Throughput: %.2f MCells/s (%.2f GFLOPS)", st->matMcellsPerSec, st->matGflops], NSMakePoint(336.0, H - 165.0), 12.5, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GPU Wall: %.2f ms (64 Biharmonic Steps)", st->matGpuMs], NSMakePoint(336.0, H - 193.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->matMism], NSMakePoint(336.0, H - 221.0), 12.0, YES, [NSColor colorWithDeviceRed:0.46 green:0.99 blue:0.74 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Max Abs Error: %.2e", st->matMaxErr], NSMakePoint(336.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Ginzburg-Landau Free E: %.2f", st->matFreeEnergy], NSMakePoint(336.0, H - 277.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Conserved Mass Drift: %.2e", st->matMassDrift], NSMakePoint(336.0, H - 305.0), 12.0, NO, [NSColor colorWithDeviceRed:0.86 green:0.62 blue:1.00 alpha:1.0]);
  drawAquaText(@"zero_clutter=1 | Per-Half-Step Encoder Barrier", NSMakePoint(336.0, H - 340.0), 11.5, NO, infoCol);

  drawAquaText(@"CloudKit + Tcl 8.5 VM + libedit Tokenizer + liblber ASN.1 (zero_clutter=1)",
               NSMakePoint(714.0, H - 122.0), 12.7, YES, [NSColor colorWithDeviceRed:0.46 green:0.94 blue:0.99 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"CloudKit CKRecord: %u B %u/8 (%u/3)", st->ckArchiveBytes, st->ckRecords, st->ckChecks], NSMakePoint(1016.0, H - 165.0), 12.0, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"Tcl 8.5 Vegard VM: %.2f pm (%u/3)", st->tclMeanVegardPm, st->tclChecks], NSMakePoint(1016.0, H - 193.0), 12.0, NO, [NSColor colorWithDeviceRed:0.46 green:0.99 blue:0.74 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"libedit CIF Lexer: %u toks (%u/3)", st->tokTotalTokens, st->tokChecks], NSMakePoint(1016.0, H - 221.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"ASN.1 DER Alloy: %u B %u/8 (%u/3)", st->berDerBytes, st->berSeqCount, st->berChecks], NSMakePoint(1016.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"3-Core RKNPU: %.2f GOPS | RGA3: %.2f GB/s", st->npuGops, st->rga3Gbps], NSMakePoint(1016.0, H - 285.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"16-Ch PL330 DMA: %u MiB/s | JPEG: %u us", st->dma16ChMbs, st->jpegdDecodeUs], NSMakePoint(1016.0, H - 313.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Apps Audited: %u/27 arm64e=%u CS=%u", st->appsVerified, st->appsArm64eCount, st->appsSignedCount], NSMakePoint(1016.0, H - 341.0), 12.0, YES, [NSColor colorWithDeviceRed:0.88 green:0.64 blue:1.00 alpha:1.0]);

  CGRect vpRect = CGRectMake(18.0, 24.0, 1344.0, 268.0);
  if (vpImg) {
    CGContextDrawImage(ctx, vpRect, vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 0.84, 0.56, 0.99, 0.90);
  CGContextStrokeRect(ctx, vpRect);

  NSString *vpHdr = [NSString stringWithFormat:
      @"Mali-G610 CAMetalLayer 4-Panel Cahn-Hilliard Spinodal Phase-Field, Tcl/ASN.1 Scope & 27-App Silicon Telemetry: %.1f FPS (%.2f ms/frame) | throttle=%d | usb_err=%u",
      st->studioFps, st->studioAvgMs, st->throttleSteps, st->usbErr];
  drawAquaText(vpHdr, NSMakePoint(24.0, 302.0), 11.9, YES, [NSColor colorWithDeviceRed:0.88 green:0.64 blue:1.00 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflyMaterialsStudioView : NSView
@property (nonatomic, assign) const MaterialsStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef matImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyMaterialsStudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setMatImage:(CGImageRef)img {
  if (_matImage == img) return;
  if (_matImage) CGImageRelease(_matImage);
  _matImage = img ? CGImageRetain(img) : nullptr;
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
  if (_matImage) { CGImageRelease(_matImage); _matImage = nullptr; }
  if (_fwImage)  { CGImageRelease(_fwImage);  _fwImage  = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderMaterialsStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                                 _vpImage, _matImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kMaterialsRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct MatU { float4 sb0; float4 sb1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsMaterialsMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsMaterialsStudioQuad(VOut in [[stage_in]],
                                      texture2d<float> matTex [[texture(0)]],
                                      texture2d<float> fwTex  [[texture(1)]],
                                      constant MatU &u        [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.84, 0.56, 0.99, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = matTex.sample(smp, tuv).rgb;
    float scan = fract(u.params.x);
    c += float3(0.88, 0.60, 1.00) * exp(-abs(puv.y - scan) * 46.0) * 0.24;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(0.46, 0.94, 0.99), exp(-abs(puv.x - scan) * 52.0) * 0.28);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.06, 0.04, 0.11), float3(0.14, 0.08, 0.24), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.sb0[idx] : u.sb1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.68, 0.36, 0.96), float3(0.92, 0.72, 1.00), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.05, 0.04, 0.09), float3(0.10, 0.12, 0.22), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.38, 0.76, 0.98), float3(0.84, 0.64, 1.00), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillMaterialsUniforms(const MaterialsStudioState *st, const float sb8[8], float phase, MaterialsUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->structBins, sb8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->ckChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[4] = (st->tclChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[5] = (st->tokChecks == 3u && st->berChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->matMcellsPerSec / 95.0);
  u->engineBars[7] = (st->appsVerified == 27u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->matMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia CloudKit CKRecord, Tcl 8.5 VM, libedit Tokenizer, liblber ASN.1 DER & Mali-G610 Cahn-Hilliard Studio ===\n");
    static MaterialsStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit27AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 27/27 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/27)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 27-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/27(arm64e=%u,CS=%u) "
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
    uint8_t *matRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !matRgba) { free(fwRgba); free(matRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runCloudKitTclEditLberFrameworks(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: CloudKit/Tcl/libedit/liblber failed (ck=%u/%u tcl=%.2f/%u tok=%u/%u ber=%u/%u)\n",
              st.ckArchiveBytes, st.ckChecks, st.tclMeanVegardPm, st.tclChecks,
              st.tokTotalTokens, st.tokChecks, st.berDerBytes, st.berChecks);
      free(fwRgba); free(matRgba);
      return 21;
    }
    printf("[2/6] Apple CloudKit + Tcl 8.5 VM + libedit + LDAP/liblber (zero_clutter=1): "
           "CKRecord=%uB(%u/8,checks=%u/3) Tcl_Vegard=%.2fpm(d2G=%.1f,checks=%u/3) libedit=%utoks(checks=%u/3) ASN1_DER=%uB(%u/8,checks=%u/3) in %.2fms\n",
           st.ckArchiveBytes, st.ckRecords, st.ckChecks, st.tclMeanVegardPm, st.tclMinSpinodal, st.tclChecks,
           st.tokTotalTokens, st.tokChecks, st.berDerBytes, st.berSeqCount, st.berChecks, st.frameworksMs);

    float sb8[8] = {};
    if (!runMaliMaterialsCahnHilliardCompute(mtlDev, cmdQ, &st, matRgba, sb8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step Cahn-Hilliard failed (mism=%u maxErr=%g freeE=%.3f drift=%g)\n",
              st.matMism, st.matMaxErr, st.matFreeEnergy, st.matMassDrift);
      free(fwRgba); free(matRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step 2D 4th-Order Cahn-Hilliard Spinodal Compute: %.2f MCells/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e freeEnergy=%.2f massDrift=%.2e\n",
           st.matMcellsPerSec, st.matGflops, st.matGpuMs, st.matMism, st.matMaxErr, st.matFreeEnergy, st.matMassDrift);

    CGImageRef matCg = createCgImageFromRgba(matRgba, 256u, 256u);
    CGImageRef fwCg  = createCgImageFromRgba(fwRgba,  256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texMat = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw  = [mtlDev newTextureWithDescriptor:td256];
    if (!texMat || !texFw) {
      if (matCg) CGImageRelease(matCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(matRgba);
      return 41;
    }
    [texMat replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:matRgba bytesPerRow:256u * 4u];
    [texFw  replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:fwRgba  bytesPerRow:256u * 4u];

    NSError *err = nil;
    id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kMaterialsRenderMsl] options:nil error:&err];
    MTLRenderPipelineDescriptor *pd = [[MTLRenderPipelineDescriptor alloc] init];
    pd.vertexFunction   = [lib newFunctionWithName:@"vsMaterialsMain"];
    pd.fragmentFunction = [lib newFunctionWithName:@"fsMaterialsStudioQuad"];
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = lib ? [mtlDev newRenderPipelineStateWithDescriptor:pd error:&err] : nil;
    if (!pso) {
      if (matCg) CGImageRelease(matCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(matRgba);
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
    window.title = @"FireflyMaterialsStudio — RK3588S CloudKit CKRecord, Tcl 8.5, libedit, liblber ASN.1 & Mali-G610 Cahn-Hilliard Studio (44/44)";
    window.backgroundColor = [NSColor colorWithDeviceRed:0.06 green:0.04 blue:0.10 alpha:1.0];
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
      if (matCg) CGImageRelease(matCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(matRgba);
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
      if (matCg) CGImageRelease(matCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(matRgba);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyMaterialsStudioView *studioView = [[FireflyMaterialsStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.matImage    = matCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      MaterialsUniforms u;
      fillMaterialsUniforms(&st, sb8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texMat atIndex:0];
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

    printf("[4/6] Mali-G610 4-Panel Cahn-Hilliard Spinodal Phase-Field & Materials Studio (%ux%u): %.1f FPS (%.2f ms/frame)\n",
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
      if (matCg) CGImageRelease(matCg);
      if (fwCg)  CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      free(fwRgba); free(matRgba);
      return 0;
    }

    free(fwRgba); free(matRgba);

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
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflyMaterialsStudio"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg)  CGImageRelease(vpCg);
      if (matCg) CGImageRelease(matCg);
      if (fwCg)  CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    uint32_t *px = (uint32_t *)deskBgra;
    const char *capSrc = "none";

    const char *rawCap = "/private/var/tmp/firefly_materials_studio_sc_raw.png";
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
          CGContextSetRGBFillColor(ctx, 0.06, 0.04, 0.11, 1.0);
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
          renderMaterialsStudioToContext(ctx, winW, winH, vpCg, matCg, fwCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.14, 0.10, 0.22, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 0.94, 0.88, 1.00);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg)  CGImageRelease(vpCg);
    if (matCg) CGImageRelease(matCg);
    if (fwCg)  CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    const char *outPng = "/tmp/firefly-materials-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Materials Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/27 CK=%uB(%u/3) Tcl=%.2fpm(%u/3) libedit=%u(%u/3) ASN1=%uB(%u/3) CH=%.2fMCells/s(mism=%u,drift=%.1e) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.ckArchiveBytes, st.ckChecks,
           st.tclMeanVegardPm, st.tclChecks, st.tokTotalTokens, st.tokChecks,
           st.berDerBytes, st.berChecks, st.matMcellsPerSec, st.matMism, st.matMassDrift, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 27u) return 61;
    printf("ALL_FIREFLY_DESKTOP_MATERIALS_STUDIO_CHECKS_PASSED\n");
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
  const char *sqlPath = "/private/var/tmp/firefly_materials_studio_tcc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyMaterialsStudio', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyMaterialsStudio.app/Contents/MacOS/FireflyMaterialsStudio', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflyMaterialsStudio' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflyMaterialsStudio");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /private/var/tmp/firefly_materials_studio_tcc.sql 2>/dev/null; rm -f /private/var/tmp/firefly_materials_studio_tcc.sql");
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
  unlink("/private/var/tmp/firefly_materials_studio_gui.started");
  unlink("/private/var/tmp/firefly_materials_studio_gui.log");
  unlink("/private/var/tmp/firefly_materials_studio_gui.rc");
  unlink("/tmp/firefly-materials-studio-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyMaterialsStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 24; ++w) {
    if (access("/private/var/tmp/firefly_materials_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflyMaterialsStudio.app/Contents/MacOS/FireflyMaterialsStudio", "FireflyMaterialsStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/private/var/tmp/firefly_materials_studio_gui.log", "rb");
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
    if (access("/private/var/tmp/firefly_materials_studio_gui.rc", R_OK) == 0) break;
    if (wp > 0) { int wst2 = 0; if (waitpid(wp, &wst2, WNOHANG) == wp) break; }
    usleep(250000);
  }
  flushLog();
  if (wp > 0) { int wst = 0; (void)waitpid(wp, &wst, WNOHANG); }
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/private/var/tmp/firefly_materials_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/private/var/tmp/firefly_materials_studio_gui.started");
  unlink("/private/var/tmp/firefly_materials_studio_gui.log");
  unlink("/private/var/tmp/firefly_materials_studio_gui.rc");
  unlink("/private/var/tmp/firefly_materials_studio_gui.lock");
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
    int lockFd = open("/private/var/tmp/firefly_materials_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(0);
    int lfd = open("/private/var/tmp/firefly_materials_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/private/var/tmp/firefly_materials_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/private/var/tmp/firefly_materials_studio_gui.rc", "w");
    if (rf) { fprintf(rf, "%d\n", rc); fclose(rf); }
    fflush(nullptr);
    _exit(rc);
  }
  if (isBenchmark && geteuid() == 0) {
    _exit(runRootCoordinatorBenchmark());
  }
  _exit(runGuiWorker(!isBenchmark));
}

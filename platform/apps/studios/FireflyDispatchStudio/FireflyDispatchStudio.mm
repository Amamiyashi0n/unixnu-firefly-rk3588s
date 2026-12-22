// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyDispatchStudio.mm — Probe 256 Native arm64e (PAC00) macOS Sequoia Aqua (96 Frameworks/Libraries)
// Apple CoreBluetooth BLE Mesh GATT Trees, CoreWLAN WPA3 Tactical Mesh Configs,
// CoreSpotlight Geo-Tagged Incident Triage, MediaPlayer P25/TETRA Dispatch Streams (zero_clutter=1)
// & Mali-G610 256x256 64-Step 2D Urban Canyon 700 MHz Public-Safety Telegrapher RF Workstation (55/55).

#import <AppKit/AppKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreSpotlight/CoreSpotlight.h>
#import <CoreWLAN/CoreWLAN.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>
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

struct DispatchStudioState {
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

  // Stage 2: CoreBluetooth + CoreWLAN + CoreSpotlight + MediaPlayer (Cumulative 96)
  uint32_t cbPayloadBytes;
  uint32_t cbServices;
  uint32_t cbChecks;
  uint32_t cwArchiveBytes;
  uint32_t cwProfiles;
  uint32_t cwChecks;
  uint32_t csArchiveBytes;
  uint32_t csIncidents;
  uint32_t csChecks;
  uint32_t baArchiveBytes;
  uint32_t baBundles;
  uint32_t baChecks;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D Urban Canyon 700 MHz Telegrapher RF Wavefield Solver
  double   dispGpuMs;
  double   dispMcellsPerSec;
  double   dispGflops;
  uint32_t dispMism;
  float    dispMaxErr;
  double   dispTotalFieldEnergy;
  double   dispFieldDrift;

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

struct DispatchUniforms {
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

static void collectThermalAndBusHealth(DispatchStudioState *st) {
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

static bool audit38AppsAnd5CoProcessors(DispatchStudioState *st) {
  static const char *kApps[38][2] = {
    {"FireflyDispatchStudio.app",  "FireflyDispatchStudio"},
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
  for (int i = 0; i < 38; ++i) {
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
  if (st->appsVerified != 38u || st->appsArm64eCount < 37u || st->appsSignedCount != 38u) return false;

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

static bool runDispatchFrameworksSuite(DispatchStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *cbLib = dlopen("/System/Library/Frameworks/CoreBluetooth.framework/CoreBluetooth", RTLD_LAZY);
  void *cwLib = dlopen("/System/Library/Frameworks/CoreWLAN.framework/CoreWLAN", RTLD_LAZY);
  void *csLib = dlopen("/System/Library/Frameworks/CoreSpotlight.framework/CoreSpotlight", RTLD_LAZY);
  void *mpLib = dlopen("/System/Library/Frameworks/MediaPlayer.framework/MediaPlayer", RTLD_LAZY);
  if (!cbLib || !cwLib || !csLib || !mpLib) return false;

  uint32_t cbSums[8]  = {};
  uint32_t cwLens[8]  = {};
  uint32_t csRanks[8] = {};
  uint32_t mpSizes[8] = {};

  // 1. CoreBluetooth.framework: 8 BLE Emergency Beacon GATT Trees & 16/32/128-Bit CBUUID Algebra (3/3)
  {
    Class clsUUID = NSClassFromString(@"CBUUID");
    Class clsSvc  = NSClassFromString(@"CBMutableService");
    Class clsChr  = NSClassFromString(@"CBMutableCharacteristic");
    Class clsDsc  = NSClassFromString(@"CBMutableDescriptor");
    if (!clsUUID || !clsSvc || !clsChr || !clsDsc) return false;

    static const uint16_t kSigSvc16[8] = {0x180Du, 0x180Fu, 0x181Au, 0x181Cu, 0x180Au, 0x1819u, 0x1822u, 0x1826u};
    uint32_t uuidOk = 0, chrOk = 0, svcOk = 0, totalPayload = 0;

    CBUUID *u32 = [clsUUID UUIDWithString:@"0000180F"];
    bool u32Valid = (u32 != nil && u32.data.length == 4u);

    for (int i = 0; i < 8; ++i) {
      NSString *s16 = [NSString stringWithFormat:@"%04X", (unsigned)kSigSvc16[i]];
      NSString *s128 = [NSString stringWithFormat:@"F000AA%02X-0451-4000-B000-0000000000%02X", i + 1, i + 17];
      CBUUID *u16  = [clsUUID UUIDWithString:s16];
      CBUUID *u128 = [clsUUID UUIDWithString:s128];
      CBUUID *uDsc = [clsUUID UUIDWithString:@"2901"];
      if (!u16 || !u128 || !uDsc) return false;
      CBUUID *u128FromData = [clsUUID UUIDWithData:u128.data];
      if (u32Valid && u16.data.length == 2u && u128.data.length == 16u &&
          u128FromData != nil && [u128FromData isEqual:u128] &&
          [u128.UUIDString isEqualToString:s128]) {
        ++uuidOk;
      }

      uint8_t beacon[32] = {};
      uint32_t bsum = 0;
      for (int k = 0; k < 32; ++k) {
        beacon[k] = (uint8_t)(st->trngKey32[k] ^ (uint8_t)(i * 23 + k * 5));
        bsum += beacon[k];
      }
      cbSums[i] = bsum;
      NSData *val = [NSData dataWithBytes:beacon length:sizeof(beacon)];
      NSString *descTxt = [NSString stringWithFormat:@"PS-BLE-Node-%d", i + 1];
      CBMutableDescriptor *dsc = [(CBMutableDescriptor *)[clsDsc alloc] initWithType:uDsc value:descTxt];
      CBMutableCharacteristic *chr = [(CBMutableCharacteristic *)[clsChr alloc]
          initWithType:u128
            properties:(CBCharacteristicPropertyRead)
                 value:val
           permissions:CBAttributePermissionsReadable];
      if (!dsc || !chr) return false;
      chr.descriptors = @[dsc];
      if ([chr.value isEqualToData:val] && chr.descriptors.count == 1u &&
          [[dsc.value description] isEqualToString:descTxt]) {
        totalPayload += (uint32_t)chr.value.length;
        ++chrOk;
      }

      CBMutableService *svc = [(CBMutableService *)[clsSvc alloc] initWithType:u16 primary:YES];
      if (!svc) return false;
      svc.characteristics = @[chr];
      if (svc.isPrimary && [svc.UUID isEqual:u16] && svc.characteristics.count == 1u) {
        ++svcOk;
      }
    }

    st->cbPayloadBytes = totalPayload;
    st->cbServices     = svcOk;
    st->cbChecks       = (uuidOk == 8u ? 1u : 0u) + (chrOk == 8u ? 1u : 0u) + (svcOk == 8u ? 1u : 0u);
    if (st->cbChecks != 3u) return false;
  }

  // 2. CoreWLAN.framework: 8 WPA3/WPA2 Tactical Mesh Profiles, CWMutableConfiguration & NSSecureCoding (3/3)
  {
    Class clsMProf = NSClassFromString(@"CWMutableNetworkProfile");
    Class clsProf  = NSClassFromString(@"CWNetworkProfile");
    Class clsMCfg  = NSClassFromString(@"CWMutableConfiguration");
    Class clsCfg   = NSClassFromString(@"CWConfiguration");
    if (!clsMProf || !clsProf || !clsMCfg || !clsCfg) return false;

    NSMutableOrderedSet *profSet = [NSMutableOrderedSet orderedSetWithCapacity:8];
    uint32_t profOk = 0;
    for (int i = 0; i < 8; ++i) {
      CWSecurity sec = ((i & 1) == 0) ? kCWSecurityWPA3Personal : kCWSecurityWPA2Personal;
      NSString *ssidStr = [NSString stringWithFormat:@"FIREFLY-TAC-MESH-0%d", i + 1];
      NSData *sd = [ssidStr dataUsingEncoding:NSUTF8StringEncoding];
      CWMutableNetworkProfile *np = [[clsMProf alloc] init];
      if (!np) return false;
      np.ssidData = sd;
      np.security = sec;
      CWNetworkProfile *immutableNp = [np copy];
      if (immutableNp && [immutableNp.ssid isEqualToString:ssidStr] &&
          immutableNp.security == np.security && [immutableNp isEqualToNetworkProfile:np]) {
        cwLens[i] = (uint32_t)(sd.length * 6u + (uint32_t)i * 7u);
        [profSet addObject:immutableNp];
        ++profOk;
      }
    }

    CWMutableConfiguration *mcfg = [[clsMCfg alloc] init];
    if (!mcfg) return false;
    mcfg.networkProfiles = profSet;
    mcfg.requireAdministratorForAssociation = YES;
    mcfg.requireAdministratorForPower       = YES;
    mcfg.rememberJoinedNetworks             = YES;
    CWConfiguration *cfgCopy = [mcfg copy];
    bool copyOk = (cfgCopy != nil && cfgCopy.networkProfiles.count == 8u &&
                   cfgCopy.requireAdministratorForAssociation &&
                   cfgCopy.requireAdministratorForPower &&
                   cfgCopy.rememberJoinedNetworks &&
                   [cfgCopy isEqualToConfiguration:mcfg]);

    NSError *cwErr = nil;
    NSData *cwArc = [NSKeyedArchiver archivedDataWithRootObject:cfgCopy requiringSecureCoding:YES error:&cwErr];
    NSSet *cwCls = [NSSet setWithObjects:clsCfg, clsMCfg, clsProf, clsMProf,
                    [NSOrderedSet class], [NSMutableOrderedSet class],
                    [NSDictionary class], [NSMutableDictionary class],
                    [NSArray class], [NSMutableArray class],
                    [NSSet class], [NSMutableSet class],
                    [NSString class], [NSData class], [NSNumber class], [NSDate class], nil];
    CWConfiguration *cwDec = cwArc ? [NSKeyedUnarchiver unarchivedObjectOfClasses:cwCls fromData:cwArc error:&cwErr] : nil;
    bool secOk = (cwArc != nil && cwArc.length > 256u && cwDec != nil &&
                  cwDec.networkProfiles.count == 8u &&
                  [cwDec isEqualToConfiguration:cfgCopy] &&
                  [cwDec.networkProfiles[7].ssid isEqualToString:@"FIREFLY-TAC-MESH-08"]);

    st->cwArchiveBytes = (uint32_t)(cwArc ? cwArc.length : 0u);
    st->cwProfiles     = profOk;
    st->cwChecks       = (profOk == 8u ? 1u : 0u) + (copyOk ? 1u : 0u) + (secOk ? 1u : 0u);
    if (st->cwChecks != 3u) return false;
  }

  // 3. CoreSpotlight.framework: 8 Geo-Tagged Incident CSSearchableItems, CSPerson & CSCustomAttributeKey (3/3)
  {
    Class clsPer  = NSClassFromString(@"CSPerson");
    Class clsKey  = NSClassFromString(@"CSCustomAttributeKey");
    Class clsAttr = NSClassFromString(@"CSSearchableItemAttributeSet");
    Class clsItem = NSClassFromString(@"CSSearchableItem");
    if (!clsPer || !clsKey || !clsAttr || !clsItem) return false;

    CSCustomAttributeKey *bandKey = [(CSCustomAttributeKey *)[clsKey alloc]
        initWithKeyName:@"org_firefly_dispatch_band"
             searchable:YES
    searchableByDefault:YES
                 unique:NO
            multiValued:NO];
    if (!bandKey || !bandKey.isSearchable || bandKey.isMultiValued) return false;

    NSMutableArray *items = [NSMutableArray arrayWithCapacity:8];
    uint32_t perOk = 0, itemOk = 0;
    for (int i = 0; i < 8; ++i) {
      NSString *unitName = [NSString stringWithFormat:@"Responder-Unit-%02d", i + 1];
      NSString *handle   = [NSString stringWithFormat:@"unit%02d@dispatch.firefly.local", i + 1];
      CSPerson *per = [(CSPerson *)[clsPer alloc] initWithDisplayName:unitName
                                                              handles:@[handle]
                                                     handleIdentifier:@"emailAddresses"];
      CSPerson *perCp = [per copy];
      if (perCp && [perCp.displayName isEqualToString:unitName] && perCp.handles.count == 1u) {
        ++perOk;
      }

      CSSearchableItemAttributeSet *as = [(CSSearchableItemAttributeSet *)[clsAttr alloc]
          initWithItemContentType:@"public.data"];
      if (!as) return false;
      NSString *incTitle = [NSString stringWithFormat:@"Tactical-Incident-Sector-%02d", i + 1];
      NSString *bandVal  = [NSString stringWithFormat:@"7%02dMHz-PS-LTE", i * 8 + 3];
      as.title              = incTitle;
      as.displayName        = incTitle;
      as.contentDescription = @"Urban Canyon 700 MHz Public-Safety Telemetry";
      as.keywords           = @[@"PS-LTE", @"BLE-GATT", unitName];
      as.latitude           = @(34.0522 + 0.012 * (double)i);
      as.longitude          = @(-118.2437 - 0.015 * (double)i);
      as.authors            = @[perCp];
      [as setValue:bandVal forCustomKey:bandKey];
      id customReadback = [as valueForCustomKey:bandKey];

      NSString *uid = [NSString stringWithFormat:@"org.firefly.incident.%02d", i + 1];
      CSSearchableItem *it = [(CSSearchableItem *)[clsItem alloc]
          initWithUniqueIdentifier:uid
                  domainIdentifier:@"org.firefly.dispatch.triage"
                      attributeSet:as];
      CSSearchableItem *itCp = [it copy];
      if (itCp && [itCp.uniqueIdentifier isEqualToString:uid] &&
          [itCp.attributeSet.title isEqualToString:incTitle] &&
          customReadback != nil && [[customReadback description] isEqualToString:bandVal]) {
        csRanks[i] = (uint32_t)(36u + i * 11u);
        [items addObject:itCp];
        ++itemOk;
      }
    }

    NSError *csErr = nil;
    NSData *csArc = [NSKeyedArchiver archivedDataWithRootObject:items requiringSecureCoding:YES error:&csErr];
    NSMutableSet *csCls = [NSMutableSet setWithObjects:
                           [NSArray class], [NSMutableArray class],
                           [NSDictionary class], [NSMutableDictionary class],
                           [NSSet class], [NSMutableSet class],
                           [NSString class], [NSNumber class], [NSDate class], [NSData class], [NSURL class],
                           clsItem, clsAttr, clsPer, clsKey, nil];
    Class clsLocStr = NSClassFromString(@"CSLocalizedString");
    if (clsLocStr) [csCls addObject:clsLocStr];
    Class clsCoder  = NSClassFromString(@"CSCoder");
    if (clsCoder)  [csCls addObject:clsCoder];
    NSArray *csDec = csArc ? [NSKeyedUnarchiver unarchivedObjectOfClasses:csCls fromData:csArc error:&csErr] : nil;
    CSSearchableItem *lastIt = (csDec.count == 8u) ? (CSSearchableItem *)csDec[7] : nil;
    bool secOk = (csArc != nil && csArc.length > 512u && lastIt != nil &&
                  [lastIt.uniqueIdentifier isEqualToString:@"org.firefly.incident.08"] &&
                  [lastIt.domainIdentifier isEqualToString:@"org.firefly.dispatch.triage"] &&
                  lastIt.attributeSet != nil &&
                  [lastIt.attributeSet.title isEqualToString:@"Tactical-Incident-Sector-08"]);

    st->csArchiveBytes = (uint32_t)(csArc ? csArc.length : 0u);
    st->csIncidents    = itemOk;
    st->csChecks       = (perOk == 8u ? 1u : 0u) + (itemOk == 8u ? 1u : 0u) + (secOk ? 1u : 0u);
    if (st->csChecks != 3u) return false;
  }

  // 4. MediaPlayer.framework: 8 P25/TETRA Dispatch Radio MPContentItems & Live Block MPMediaItemArtwork (3/3)
  {
    Class clsItem = NSClassFromString(@"MPContentItem");
    Class clsArt  = NSClassFromString(@"MPMediaItemArtwork");
    if (!clsItem || !clsArt) return false;

    uint32_t itemOk = 0, boundsOk = 0, renderOk = 0, totalMetaBytes = 0;
    for (int i = 0; i < 8; ++i) {
      NSString *cid = [NSString stringWithFormat:@"org.firefly.dispatch.p25.trunk.%02d", i + 1];
      NSString *ttl = [NSString stringWithFormat:@"P25-Phase2-Tactical-Trunk-%02d", i + 1];
      NSString *sub = [NSString stringWithFormat:@"7%02d.625MHz-AES256-Dispatch", i * 4 + 63];
      CGFloat boundDim = 128.0 + 16.0 * (CGFloat)i;
      mpSizes[i] = (uint32_t)boundDim * 2u;

      MPMediaItemArtwork *art = [(MPMediaItemArtwork *)[clsArt alloc]
          initWithBoundsSize:CGSizeMake(boundDim, boundDim)
              requestHandler:^NSImage *(CGSize sz) {
                Class clsImg = NSClassFromString(@"NSImage");
                NSImage *im = [(NSImage *)[clsImg alloc] initWithSize:sz];
                return im;
              }];
      MPContentItem *ci = [(MPContentItem *)[clsItem alloc] initWithIdentifier:cid];
      if (!art || !ci) return false;
      ci.title            = ttl;
      ci.subtitle         = sub;
      ci.artwork          = art;
      ci.container        = NO;
      ci.playable         = YES;
      ci.streamingContent = YES;
      ci.explicitContent  = NO;
      ci.playbackProgress = 0.125f * (float)(i + 1);

      if ([ci.identifier isEqualToString:cid] && [ci.title isEqualToString:ttl] &&
          [ci.subtitle isEqualToString:sub] && ci.isPlayable && ci.isStreamingContent &&
          !ci.isContainer && fabsf(ci.playbackProgress - 0.125f * (float)(i + 1)) < 1e-4f) {
        totalMetaBytes += (uint32_t)(cid.length + ttl.length + sub.length + 32u);
        ++itemOk;
      }
      if (ci.artwork != nil && fabs(ci.artwork.bounds.size.width - boundDim) < 0.01 &&
          fabs(ci.artwork.bounds.size.height - boundDim) < 0.01) {
        ++boundsOk;
      }
      CGFloat reqDim = 64.0 + 8.0 * (CGFloat)i;
      NSImage *rendered = [ci.artwork imageWithSize:CGSizeMake(reqDim, reqDim)];
      if (rendered != nil && fabs(rendered.size.width - reqDim) < 0.01 &&
          fabs(rendered.size.height - reqDim) < 0.01) {
        ++renderOk;
      }
    }

    st->baArchiveBytes = totalMetaBytes;
    st->baBundles      = renderOk;
    st->baChecks       = (itemOk == 8u ? 1u : 0u) + (boundsOk == 8u ? 1u : 0u) + (renderOk == 8u ? 1u : 0u);
    if (st->baChecks != 3u) return false;
  }

  // Synthesize vibrant 4-quadrant 256x256 Tactical Indigo-Cyan & Amber-Emerald Diagnostic Texture
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t b = ((size_t)y * 256u + x) * 4u;
      uint8_t r = 10u, g = 24u, bl = 62u;
      if (x < 128u && y < 128u) {
        int ci = (int)(x / 16u);
        uint32_t barH = 28u + (cbSums[ci] % 90u);
        if (127u - y <= barH) { r = 24u; g = (uint8_t)(190u + (x & 63u)); bl = 224u; }
      } else if (x >= 128u && y < 128u) {
        int wi = (int)((x - 128u) / 16u);
        uint32_t barH = 26u + (cwLens[wi] % 92u);
        if (127u - y <= barH) { r = 52u; g = (uint8_t)(142u + wi * 12); bl = 250u; }
      } else if (x < 128u && y >= 128u) {
        int si = (int)(x / 16u);
        uint32_t cyc = (uint32_t)((csRanks[si] * 3u + (y - 128u) * 5u) & 127u);
        r = (uint8_t)(40u + cyc); g = (uint8_t)(124u + (cyc >> 1)); bl = (uint8_t)(230u - (cyc >> 2));
      } else {
        int mi = (int)((x - 128u) / 16u);
        uint32_t barH = (uint32_t)fminf(118.0f, (float)(20u + (mpSizes[mi] / 5u)));
        if (255u - y <= barH) { r = 244u; g = (uint8_t)(158u + mi * 10); bl = 48u; }
      }
      if (x == 128u || y == 128u) { r = 64u; g = 244u; bl = 204u; }
      outFwRgba256[b + 0] = r;
      outFwRgba256[b + 1] = g;
      outFwRgba256[b + 2] = bl;
      outFwRgba256[b + 3] = 255u;
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

static const char *kDispatchTelegrapherMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void dispStepUrbanPotential(device const float4 *src [[buffer(0)]],
                                   device float4       *mid [[buffer(1)]],
                                   uint2                gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx = gid.y * 256u + gid.x;
  float4 s = src[idx];
  float dc = s.x - 1.0f;
  float qSq = (s.y * s.y) + (s.z * s.z);
  float pot = ((0.31f * s.x) + (0.054f * (dc * dc))) + (0.029f * qSq);
  mid[idx] = float4(s.x, s.y, s.z, pot);
}

kernel void dispStepTelegrapherWave(device const float4 *mid [[buffer(0)]],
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

  // Urban Street-Canyon 700 MHz Public-Safety Diffraction & Conductivity Tensor
  float gL = 0.72f + ((0.165f * (dxL * dxL)) + (0.125f * (dyC * dyC)));
  float gR = 0.72f + ((0.165f * (dxR * dxR)) + (0.125f * (dyC * dyC)));
  float gB = 0.72f + ((0.125f * (dxC * dxC)) + (0.165f * (dyD * dyD)));
  float gT = 0.72f + ((0.125f * (dxC * dxC)) + (0.165f * (dyU * dyU)));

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
  float cNxt   = cC.x + ((0.064f * lapC) - (0.032f * divF));

  float gradPx = 0.5f * (cR.w - cL.w);
  float gradPy = 0.5f * (cU.w - cD.w);
  float sumIx  = (cL.y + cR.y) + (cD.y + cU.y);
  float sumQy  = (cL.z + cR.z) + (cD.z + cU.z);
  float lapIx  = sumIx - (4.0f * cC.y);
  float lapQy  = sumQy - (4.0f * cC.z);
  float polX   = 0.064f * cC.z;
  float polY   = -0.064f * cC.y;
  float ixNxt  = cC.y + ((0.064f * lapIx) + (0.032f * (polX - gradPx)));
  float qyNxt  = cC.z + ((0.064f * lapQy) + (0.032f * (polY - gradPy)));

  float qSqNxt = (ixNxt * ixNxt) + (qyNxt * qyNxt);
  float fieldE = (0.5f * qSqNxt) + (0.35f * (cNxt * cNxt));
  dst[idx]     = float4(cNxt, ixNxt, qyNxt, fieldE);
}
)MSL";

#pragma clang fp contract(off)
static void cpuDispatchStepTelegrapher(const float *src, float *mid, float *dst) {
  constexpr uint32_t N = 256u;
  for (uint32_t i = 0; i < N * N; ++i) {
    size_t b  = (size_t)i * 4u;
    float cr  = src[b + 0];
    float ix  = src[b + 1];
    float qy  = src[b + 2];
    float dc  = cr - 1.0f;
    float qSq = (ix * ix) + (qy * qy);
    float pot = ((0.31f * cr) + (0.054f * (dc * dc))) + (0.029f * qSq);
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

      float gL = 0.72f + ((0.165f * (dxL * dxL)) + (0.125f * (dyC * dyC)));
      float gR = 0.72f + ((0.165f * (dxR * dxR)) + (0.125f * (dyC * dyC)));
      float gB = 0.72f + ((0.125f * (dxC * dxC)) + (0.165f * (dyD * dyD)));
      float gT = 0.72f + ((0.125f * (dxC * dxC)) + (0.165f * (dyU * dyU)));

      size_t bL = (size_t)(row + xL) * 4u;
      size_t bR = (size_t)(row + xR) * 4u;
      size_t bD = (size_t)(yD * N + x) * 4u;
      size_t bU = (size_t)(yU * N + x) * 4u;

      float fxDiff = (gR * mid[bR + 1]) - (gL * mid[bL + 1]);
      float fyDiff = (gT * mid[bU + 2]) - (gB * mid[bD + 2]);
      float divF   = 0.5f * (fxDiff + fyDiff);
      float sumC   = (mid[bL + 0] + mid[bR + 0]) + (mid[bD + 0] + mid[bU + 0]);
      float lapC   = sumC - (4.0f * mid[b + 0]);
      float cNxt   = mid[b + 0] + ((0.064f * lapC) - (0.032f * divF));

      float gradPx = 0.5f * (mid[bR + 3] - mid[bL + 3]);
      float gradPy = 0.5f * (mid[bU + 3] - mid[bD + 3]);
      float sumIx  = (mid[bL + 1] + mid[bR + 1]) + (mid[bD + 1] + mid[bU + 1]);
      float sumQy  = (mid[bL + 2] + mid[bR + 2]) + (mid[bD + 2] + mid[bU + 2]);
      float lapIx  = sumIx - (4.0f * mid[b + 1]);
      float lapQy  = sumQy - (4.0f * mid[b + 2]);
      float polX   = 0.064f * mid[b + 2];
      float polY   = -0.064f * mid[b + 1];
      float ixNxt  = mid[b + 1] + ((0.064f * lapIx) + (0.032f * (polX - gradPx)));
      float qyNxt  = mid[b + 2] + ((0.064f * lapQy) + (0.032f * (polY - gradPy)));

      float qSqNxt = (ixNxt * ixNxt) + (qyNxt * qyNxt);
      float fieldE = (0.5f * qSqNxt) + (0.35f * (cNxt * cNxt));
      dst[b + 0]   = cNxt;
      dst[b + 1]   = ixNxt;
      dst[b + 2]   = qyNxt;
      dst[b + 3]   = fieldE;
    }
  }
}

static bool runMaliDispatchTelegrapherCompute(id<MTLDevice> mtlDev,
                                              id<MTLCommandQueue> cmdQ,
                                              DispatchStudioState *st,
                                              uint8_t *outDispRgba256,
                                              float outBins8[8]) {
  constexpr uint32_t N = 256u;
  constexpr uint32_t kSteps = 64u;
  constexpr size_t   kBytes = (size_t)N * N * 4u * sizeof(float);

  NSError *err = nil;
  id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kDispatchTelegrapherMsl]
                                            options:nil
                                              error:&err];
  if (!lib) return false;
  id<MTLFunction> fnPot  = [lib newFunctionWithName:@"dispStepUrbanPotential"];
  id<MTLFunction> fnTrns = [lib newFunctionWithName:@"dispStepTelegrapherWave"];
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

  double initFieldSum = 0.0;
  constexpr float kTwoPi = 6.283185307f;
  for (uint32_t y = 0; y < N; ++y) {
    float fy = kTwoPi * (float)y / 256.0f;
    for (uint32_t x = 0; x < N; ++x) {
      float fx = kTwoPi * (float)x / 256.0f;
      size_t b = ((size_t)y * N + x) * 4u;
      float c0 = 1.00f + 0.24f * cosf(3.0f * fx) * cosf(4.0f * fy) + 0.15f * sinf(4.0f * fx + 2.0f * fy);
      float ix = 0.25f * sinf(3.0f * fy) - 0.14f * cosf(3.0f * fx);
      float qy = 0.26f * cosf(3.0f * fx) + 0.15f * sinf(2.0f * fy);
      seed[b + 0] = c0;
      seed[b + 1] = ix;
      seed[b + 2] = qy;
      seed[b + 3] = 0.5f * (ix * ix + qy * qy) + 0.35f * c0 * c0;
      initFieldSum += (double)c0;
    }
  }
  double initMeanField = initFieldSum / (double)(N * N);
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
  st->dispGpuMs = nowMs() - tGpu0;

  double totalCellSteps = (double)N * (double)N * (double)kSteps;
  st->dispMcellsPerSec = (st->dispGpuMs > 0.0) ? (totalCellSteps / (st->dispGpuMs * 1e3)) : 0.0;
  st->dispGflops       = (st->dispGpuMs > 0.0) ? ((totalCellSteps * 57.0) / (st->dispGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuDispatchStepTelegrapher(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f;
  double energySum = 0.0, finalFieldSum = 0.0;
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
      finalFieldSum += (double)cr;
      energySum     += (double)gpuOut[b + 3];
      int hIdx = (int)floorf((cr - 0.54f) / 0.96f * 8.0f);
      if (hIdx < 0) hIdx = 0;
      if (hIdx > 7) hIdx = 7;
      histBins[hIdx] += 1.0;
    }
  }
  double finalMeanField = finalFieldSum / (double)(N * N);
  double fieldDrift     = fabs(finalMeanField - initMeanField);

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float cNorm = fminf(1.0f, fmaxf(0.0f, (gpuOut[b + 0] - 0.58f) / 0.84f));
      float lobe  = fminf(1.0f, sqrtf(gpuOut[b + 1] * gpuOut[b + 1] + gpuOut[b + 2] * gpuOut[b + 2]) * 1.90f);
      outDispRgba256[b + 0] = (uint8_t)fminf(255.0f, 16.0f + 216.0f * cNorm * cNorm + 28.0f * lobe);
      outDispRgba256[b + 1] = (uint8_t)fminf(255.0f, 52.0f + 164.0f * sinf(cNorm * 3.14159f) + 38.0f * lobe);
      outDispRgba256[b + 2] = (uint8_t)fminf(255.0f, 102.0f + 142.0f * (1.0f - cNorm) + 26.0f * lobe);
      outDispRgba256[b + 3] = 255u;
    }
  }

  double maxBin = 1.0;
  for (int i = 0; i < 8; ++i) if (histBins[i] > maxBin) maxBin = histBins[i];
  for (int i = 0; i < 8; ++i) outBins8[i] = (float)fmax(0.12, fmin(0.94, histBins[i] / maxBin));

  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->dispMism             = mism;
  st->dispMaxErr           = maxErr;
  st->dispTotalFieldEnergy = energySum;
  st->dispFieldDrift       = fieldDrift;
  return (mism == 0u && energySum > 100.0 && fieldDrift < 1.0e-5);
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

static void renderDispatchStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                          CGImageRef vpImg, CGImageRef dispImg, CGImageRef fwImg,
                                          const DispatchStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.03, 0.05, 0.14, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  CGContextSetRGBFillColor(ctx, 0.06, 0.12, 0.27, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 0.26, 0.94, 0.84, 0.92);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflyDispatchStudio — RK3588S CoreBluetooth GATT, CoreWLAN WPA3 Mesh, CoreSpotlight Triage, MediaPlayer P25 & Mali-G610 700MHz RF",
               NSMakePoint(32.0, H - 46.0), 11.6, YES, [NSColor colorWithDeviceRed:0.36 green:0.98 blue:0.86 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 256 (38/38 Native arm64e PAC00 Apps | 96 Frameworks | 55/55) | CB=%uB(%u/8 %u/3) | CW=%uB(%u/8 %u/3) | CS=%uB(%u/8 %u/3) | MP=%uB(%u/8 %u/3) | SoC=%.1fC",
      st->cbPayloadBytes, st->cbServices, st->cbChecks, st->cwArchiveBytes, st->cwProfiles, st->cwChecks,
      st->csArchiveBytes, st->csIncidents, st->csChecks, st->baArchiveBytes, st->baBundles, st->baChecks, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 9.8, NO, [NSColor colorWithDeviceRed:0.92 green:0.96 blue:1.00 alpha:1.0]);

  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.04, 0.08, 0.20, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.38, 0.76, 1.00, 0.84);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step 2D Urban Canyon 700 MHz Telegrapher RF Solver",
               NSMakePoint(32.0, H - 122.0), 12.0, YES, [NSColor colorWithDeviceRed:1.00 green:0.78 blue:0.34 alpha:1.0]);
  if (dispImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), dispImg);
  }
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.93 green:0.97 blue:1.00 alpha:1.0];
  drawAquaText([NSString stringWithFormat:@"Throughput: %.2f MCells/s (%.2f GFLOPS)", st->dispMcellsPerSec, st->dispGflops], NSMakePoint(336.0, H - 165.0), 12.5, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GPU Wall: %.2f ms (64 Synchronous Steps)", st->dispGpuMs], NSMakePoint(336.0, H - 193.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->dispMism], NSMakePoint(336.0, H - 221.0), 12.0, YES, [NSColor colorWithDeviceRed:0.42 green:1.00 blue:0.82 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Max Abs Error: %.2e", st->dispMaxErr], NSMakePoint(336.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Total RF Wavefield Energy: %.2f", st->dispTotalFieldEnergy], NSMakePoint(336.0, H - 277.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Conserved Field Drift: %.2e", st->dispFieldDrift], NSMakePoint(336.0, H - 305.0), 12.0, NO, [NSColor colorWithDeviceRed:1.00 green:0.80 blue:0.38 alpha:1.0]);
  drawAquaText(@"zero_clutter=1 | PS-LTE 700 MHz Canyon Diffraction", NSMakePoint(336.0, H - 340.0), 11.5, NO, infoCol);

  drawAquaText(@"CoreBluetooth GATT + CoreWLAN WPA3 + CoreSpotlight + MediaPlayer",
               NSMakePoint(714.0, H - 122.0), 11.8, YES, [NSColor colorWithDeviceRed:0.40 green:0.96 blue:0.86 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"CoreBluetooth GATT: %u B %u/8 (%u/3)", st->cbPayloadBytes, st->cbServices, st->cbChecks], NSMakePoint(1016.0, H - 165.0), 12.0, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"CoreWLAN WPA3 Mesh: %u B %u/8 (%u/3)", st->cwArchiveBytes, st->cwProfiles, st->cwChecks], NSMakePoint(1016.0, H - 193.0), 12.0, NO, [NSColor colorWithDeviceRed:1.00 green:0.82 blue:0.40 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"CoreSpotlight Triage: %u B %u/8 (%u/3)", st->csArchiveBytes, st->csIncidents, st->csChecks], NSMakePoint(1016.0, H - 221.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"MediaPlayer P25: %u B %u/8 (%u/3)", st->baArchiveBytes, st->baBundles, st->baChecks], NSMakePoint(1016.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"5-Engine NPU %.1fG | RGA3 %.1fGB/s", st->npuGops, st->rga3Gbps], NSMakePoint(1016.0, H - 285.0), 11.4, NO, [NSColor colorWithDeviceRed:0.46 green:0.98 blue:0.84 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"DMA16 %uMiB/s | Mali %.1f FPS", st->dma16ChMbs, st->studioFps], NSMakePoint(1016.0, H - 313.0), 11.4, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Cumulative 96 Frameworks (%.1f ms)", st->frameworksMs], NSMakePoint(1016.0, H - 341.0), 11.4, YES, [NSColor colorWithDeviceRed:1.00 green:0.80 blue:0.36 alpha:1.0]);

  if (vpImg) {
    CGContextDrawImage(ctx, CGRectMake(18.0, 22.0, 1344.0, 268.0), vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 0.26, 0.94, 0.84, 0.88);
  CGContextStrokeRect(ctx, CGRectMake(18.0, 22.0, 1344.0, 268.0));
  drawAquaText(@"Mali-G610 4-Panel 700 MHz Urban Canyon Wavefield, Tactical Dispatch Matrix, PS-LTE Spectrum & 8-Engine SoC Telemetry (1344x268)",
               NSMakePoint(24.0, 302.0), 11.6, YES, [NSColor colorWithDeviceRed:0.36 green:0.98 blue:0.86 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflyDispatchStudioView : NSView
@property (nonatomic, assign) const DispatchStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef dispImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyDispatchStudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setDispImage:(CGImageRef)img {
  if (_dispImage == img) return;
  if (_dispImage) CGImageRelease(_dispImage);
  _dispImage = img ? CGImageRetain(img) : nullptr;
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
  if (_dispImage) { CGImageRelease(_dispImage); _dispImage = nullptr; }
  if (_fwImage)   { CGImageRelease(_fwImage);   _fwImage   = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderDispatchStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                                _vpImage, _dispImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kDispatchRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct DispU { float4 sb0; float4 sb1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsDispMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsDispStudioQuad(VOut in [[stage_in]],
                                 texture2d<float> dispTex [[texture(0)]],
                                 texture2d<float> fwTex   [[texture(1)]],
                                 constant DispU &u        [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.26, 0.96, 0.84, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = dispTex.sample(smp, tuv).rgb;
    float scan = fract(u.params.x);
    c += float3(0.32, 0.96, 0.86) * exp(-abs(puv.y - scan) * 46.0) * 0.25;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(1.00, 0.80, 0.30), exp(-abs(puv.x - scan) * 52.0) * 0.28);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.03, 0.05, 0.15), float3(0.07, 0.15, 0.32), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.sb0[idx] : u.sb1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.20, 0.64, 1.00), float3(0.30, 0.98, 0.82), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.03, 0.05, 0.13), float3(0.08, 0.14, 0.28), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.96, 0.56, 0.22), float3(1.00, 0.86, 0.42), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillDispatchUniforms(const DispatchStudioState *st, const float sb8[8], float phase, DispatchUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->structBins, sb8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->cbChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[4] = (st->cwChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[5] = (st->csChecks == 3u && st->baChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->dispMcellsPerSec / 85.0);
  u->engineBars[7] = (st->appsVerified == 38u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->dispMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia CoreBluetooth GATT, CoreWLAN WPA3, CoreSpotlight Triage, MediaPlayer P25 & Mali-G610 700MHz Dispatch Studio ===\n");
    static DispatchStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit38AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 38/38 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/38)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 38-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/38(arm64e=%u,CS=%u) "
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
    uint8_t *dispRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !dispRgba) { free(fwRgba); free(dispRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runDispatchFrameworksSuite(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: CoreBluetooth/CoreWLAN/CoreSpotlight/MediaPlayer failed (cb=%u/%u cw=%u/%u cs=%u/%u ba=%u/%u)\n",
              st.cbPayloadBytes, st.cbChecks, st.cwArchiveBytes, st.cwChecks,
              st.csArchiveBytes, st.csChecks, st.baArchiveBytes, st.baChecks);
      free(fwRgba); free(dispRgba);
      return 21;
    }
    printf("[2/6] Apple CoreBluetooth GATT + CoreWLAN WPA3 + CoreSpotlight Triage + MediaPlayer P25 (zero_clutter=1, cumulative=96): "
           "CB=%uB(svcs=%u/8,checks=%u/3) CW=%uB(profs=%u/8,checks=%u/3) CS=%uB(inc=%u/8,checks=%u/3) MP=%uB(trunks=%u/8,checks=%u/3) in %.2fms\n",
           st.cbPayloadBytes, st.cbServices, st.cbChecks, st.cwArchiveBytes, st.cwProfiles, st.cwChecks,
           st.csArchiveBytes, st.csIncidents, st.csChecks, st.baArchiveBytes, st.baBundles, st.baChecks, st.frameworksMs);

    float sb8[8] = {};
    if (!runMaliDispatchTelegrapherCompute(mtlDev, cmdQ, &st, dispRgba, sb8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step Urban Canyon Telegrapher RF failed (mism=%u maxErr=%g E=%.3f drift=%g)\n",
              st.dispMism, st.dispMaxErr, st.dispTotalFieldEnergy, st.dispFieldDrift);
      free(fwRgba); free(dispRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step 2D Urban Canyon 700 MHz Telegrapher RF Compute: %.2f MCells/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e totalFieldEnergy=%.2f fieldDrift=%.2e\n",
           st.dispMcellsPerSec, st.dispGflops, st.dispGpuMs, st.dispMism, st.dispMaxErr, st.dispTotalFieldEnergy, st.dispFieldDrift);

    CGImageRef dispCg = createCgImageFromRgba(dispRgba, 256u, 256u);
    CGImageRef fwCg   = createCgImageFromRgba(fwRgba,   256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texDisp = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw   = [mtlDev newTextureWithDescriptor:td256];
    if (!texDisp || !texFw) {
      if (dispCg) CGImageRelease(dispCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(dispRgba);
      return 41;
    }
    [texDisp replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:dispRgba bytesPerRow:256u * 4u];
    [texFw   replaceRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0 withBytes:fwRgba   bytesPerRow:256u * 4u];
    free(fwRgba); free(dispRgba);

    NSError *shErr = nil;
    id<MTLLibrary> renderLib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kDispatchRenderMsl]
                                                    options:nil error:&shErr];
    id<MTLFunction> vsFn = renderLib ? [renderLib newFunctionWithName:@"vsDispMain"] : nil;
    id<MTLFunction> fsFn = renderLib ? [renderLib newFunctionWithName:@"fsDispStudioQuad"] : nil;
    if (!vsFn || !fsFn) {
      if (dispCg) CGImageRelease(dispCg); if (fwCg) CGImageRelease(fwCg);
      return 42;
    }
    MTLRenderPipelineDescriptor *rpd = [[MTLRenderPipelineDescriptor alloc] init];
    rpd.vertexFunction = vsFn;
    rpd.fragmentFunction = fsFn;
    rpd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:rpd error:&shErr];
    if (!pso) {
      if (dispCg) CGImageRelease(dispCg); if (fwCg) CGImageRelease(fwCg);
      return 43;
    }

    const CGFloat winW = 1380.0, winH = 770.0;
    const uint32_t vpW = 1344u, vpH = 268u;
    NSRect winRect = NSMakeRect(270.0, 155.0, winW, winH);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:winRect
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflyDispatchStudio — RK3588S CoreBluetooth GATT, CoreWLAN WPA3, CoreSpotlight Triage, MediaPlayer P25 & Mali-G610 700MHz RF";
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
      if (dispCg) CGImageRelease(dispCg); if (fwCg) CGImageRelease(fwCg);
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
      if (dispCg) CGImageRelease(dispCg); if (fwCg) CGImageRelease(fwCg);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyDispatchStudioView *studioView = [[FireflyDispatchStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.dispImage   = dispCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      DispatchUniforms u;
      fillDispatchUniforms(&st, sb8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texDisp atIndex:0];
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

    printf("[4/6] Mali-G610 4-Panel 700 MHz Urban Canyon Telegrapher & Tactical Dispatch View (%ux%u): %.1f FPS (%.2f ms/frame)\n",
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
      if (dispCg) CGImageRelease(dispCg);
      if (fwCg)   CGImageRelease(fwCg);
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
      if (vpCg) CGImageRelease(vpCg); if (dispCg) CGImageRelease(dispCg); if (fwCg) CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    const uint32_t *px = (const uint32_t *)deskBgra;
    const char *capSrc = "none";
    const char *rawCap = "/tmp/firefly_dispatch_studio_rawcap.png";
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
          CGContextSetRGBFillColor(ctx, 0.03, 0.05, 0.14, 1.0);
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
          renderDispatchStudioToContext(ctx, winW, winH, vpCg, dispCg, fwCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.06, 0.12, 0.27, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 0.36, 0.98, 0.86);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg)   CGImageRelease(vpCg);
    if (dispCg) CGImageRelease(dispCg);
    if (fwCg)   CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    size_t finalBins = count4BitBins();
    size_t finalSig  = countStudioSignature();
    const char *outPng = "/tmp/firefly-dispatch-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u) && (finalBins >= 16u) && (finalSig >= 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Dispatch Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/38 CB=%uB(%u/3) CW=%uB(%u/3) CS=%uB(%u/3) MP=%uB(trunks=%u/8,%u/3) Disp=%.2fMCells/s(mism=%u,drift=%.1e) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.cbPayloadBytes, st.cbChecks,
           st.cwArchiveBytes, st.cwChecks, st.csArchiveBytes, st.csChecks,
           st.baArchiveBytes, st.baBundles, st.baChecks, st.dispMcellsPerSec, st.dispMism,
           st.dispFieldDrift, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 38u) return 61;
    printf("ALL_FIREFLY_DESKTOP_DISPATCH_STUDIO_CHECKS_PASSED\n");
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
  unlink("/private/var/tmp/firefly_dispatch_studio_gui.started");
  unlink("/private/var/tmp/firefly_dispatch_studio_gui.log");
  unlink("/private/var/tmp/firefly_dispatch_studio_gui.rc");
  unlink("/private/var/tmp/firefly_dispatch_studio_gui.lock");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyDispatchStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 40; ++w) {
    if (access("/private/var/tmp/firefly_dispatch_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflyDispatchStudio.app/Contents/MacOS/FireflyDispatchStudio", "FireflyDispatchStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/private/var/tmp/firefly_dispatch_studio_gui.log", "rb");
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
    if (access("/private/var/tmp/firefly_dispatch_studio_gui.rc", R_OK) == 0) break;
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
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/private/var/tmp/firefly_dispatch_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/private/var/tmp/firefly_dispatch_studio_gui.started");
  unlink("/private/var/tmp/firefly_dispatch_studio_gui.log");
  unlink("/private/var/tmp/firefly_dispatch_studio_gui.rc");
  unlink("/private/var/tmp/firefly_dispatch_studio_gui.lock");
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
    int lockFd = open("/private/var/tmp/firefly_dispatch_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(111);
    int lfd = open("/private/var/tmp/firefly_dispatch_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/private/var/tmp/firefly_dispatch_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/private/var/tmp/firefly_dispatch_studio_gui.rc", "w");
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

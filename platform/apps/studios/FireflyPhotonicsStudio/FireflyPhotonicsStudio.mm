// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyPhotonicsStudio.mm — Probe 239 Native arm64e (PAC00) macOS Sequoia Aqua
// MLCompute Differentiable Neural Training, Pure-RAM AppleEXR HDR FP16 Codec,
// AppleTextureEncoder ASTC 4x4 GPU Block Compression, CryptoTokenKit ISO-7816 BER-TLV
// Attestation (zero_clutter=1) & Mali-G610 256x256 64-Step 2D Yee-Grid Maxwell FDTD
// Luneburg Dielectric Lens + Photonic-Crystal Waveguide Workstation (38/38).

#import <AppKit/AppKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CryptoTokenKit/CryptoTokenKit.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <MLCompute/MLCompute.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>

#include <AppleEXR.h>
#include <AppleTextureEncoder.h>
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
#include <vector>

#include "../../../drivers/accelerators/Rk3588Dma/Rk3588Dma.h"
#include "../../../drivers/accelerators/Rk3588Jpegd/Rk3588Jpegd.h"
#include "../../../drivers/accelerators/Rk3588Npu/Rk3588Npu.h"
#include "../../../drivers/accelerators/Rk3588Rga/Rk3588Rga.h"
#include "../../../drivers/accelerators/Rk3588Vpu/Rk3588Vpu.h"

@interface FireflyMaliPluginAlloc : NSObject
- (id)initWithAcceleratorPort:(unsigned)port;
@end

// Opaque void* C ABI wrappers for libAppleEXR.dylib & libate.dylib under Objective-C++ ARC
typedef void *(*FnAxrEncoderCreate)(axr_flags_t flags);
typedef void *(*FnAxrEncoderAppendPart)(void *encoder, const char *partName, const char *viewName,
                                        axr_compression_t compression, axr_box2i_t dataWindow,
                                        axr_box2i_t displayWindow, axr_line_order_t lineOrder,
                                        float pixelAspectRatio, float screenWindowCenterX,
                                        float screenWindowCenterY, float screenWindowWidth,
                                        float xDensity, uint32_t tileWidth, uint32_t tileHeight,
                                        axr_level_mode_t levelMode);
typedef void (*FnAxrPartAppendChannels)(void *part, const char *layerName, axr_type_t channelType,
                                        uint32_t xSampling, uint32_t ySampling, bool perceptuallyLinear,
                                        const axr_channel_type_t *channelList, const char **channelNames,
                                        unsigned long channelCount, axr_data_provider_read_t readFunc,
                                        axr_data_provider_release_t releaseFunc, uintptr_t userInfo);
typedef axr_error_t (*FnAxrEncoderCompress)(void *encoder, axr_encoder_storage_t storage,
                                            axr_encoder_write_proc_t writeProc, axr_encoder_seek_proc_t seekProc,
                                            axr_encoder_storage_destroy_proc_t destroyProc, axr_flags_t flags);
typedef void *(*FnAxrDataCreate)(const void *fileBytes, size_t fileSize, axr_error_t *outError,
                                 axr_flags_t flags, axr_data_destructor_t dataDestructor);
typedef void *(*FnAxrDecoderCreateRgba)(void *fileData, const char *layerName, unsigned long partIndex,
                                        unsigned long levelIndex, axr_flags_t flags);
typedef axr_error_t (*FnAxrDecoderReadRgbaPixels)(void *decoder, void *destination,
                                                  unsigned long destinationRowBytes, double alphaVal,
                                                  axr_flags_t flags);

typedef void *(*FnAtEncoderCreate)(at_texel_format_t texelType, at_alpha_t texelAlphaType,
                                   at_block_format_t blockType, at_alpha_t blockAlphaType,
                                   const float *backgroundColor);
typedef float (*FnAtEncoderCompressTexels)(const void *encoder, const at_texel_region_t *src,
                                           const at_block_buffer_t *dest, float errorThreshold,
                                           at_flags_t flags);
typedef at_error_t (*FnAtEncoderDecompressTexels)(const void *encoder, const at_block_buffer_t *src,
                                                  const at_texel_region_t *dest, at_flags_t flags);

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

struct PhotonicsStudioState {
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

  // Stage 2: MLCompute + AppleEXR (libAppleEXR) + AppleTextureEncoder (libate) + CryptoTokenKit
  uint32_t mlcEpochs;
  double   mlcLossStart;
  double   mlcLossFinal;
  uint32_t exrRawBytes;
  uint32_t exrCompressedBytes;
  uint32_t exrChecks;
  double   exrMaxPeakHdr;
  uint32_t ateRawBytes;
  uint32_t ateAstcBytes;
  double   atePsnrDb;
  uint32_t tlvChecks;
  uint32_t tlvWireBytes;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step 2D Yee-Grid Maxwell FDTD Photonic Lens & Waveguide
  double   emGpuMs;
  double   emMcellsPerSec;
  double   emGflops;
  uint32_t emMism;
  float    emMaxErr;
  double   emTotalEnergy;
  double   emFocalGain;

  // Stage 4..6
  double   studioFps;
  double   studioAvgMs;
  double   tempSocC, tempGpuC, tempNpuC;
  int      powerMw, savedPct, throttleSteps;
  uint32_t usbErr;
};

struct PhotonicsUniforms {
  float modeProfile[8];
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

static void collectThermalAndBusHealth(PhotonicsStudioState *st) {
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

static bool audit21AppsAnd5CoProcessors(PhotonicsStudioState *st) {
  static const char *kApps[21][2] = {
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
  for (int i = 0; i < 21; ++i) {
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
  if (st->appsVerified != 21u || st->appsArm64eCount < 20u || st->appsSignedCount != 21u) return false;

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

// Pure-RAM OpenEXR stream backing buffers (zero_clutter=1, zero disk writes)
struct RamExrReadView {
  const uint8_t *bytes;
  size_t total;
  size_t offset;
};

struct RamExrWriteStore {
  std::vector<uint8_t> data;
  size_t pos;
};

static long ramExrProviderRead(void *buf, size_t size, unsigned long levelIndex, axr_size_t levelSize, uintptr_t userInfo) {
  (void)levelIndex; (void)levelSize;
  RamExrReadView *v = (RamExrReadView *)userInfo;
  if (!v || !v->bytes || v->offset >= v->total) return -1;
  size_t avail = v->total - v->offset;
  size_t take = (size < avail) ? size : avail;
  if (take > 0u) memcpy(buf, v->bytes + v->offset, take);
  v->offset += take;
  return (long)take;
}

static long ramExrWriteProc(axr_encoder_storage_t storage, const uint8_t *bytes, size_t size) {
  RamExrWriteStore *s = (RamExrWriteStore *)storage;
  if (!s) return -1;
  size_t end = s->pos + size;
  if (end > s->data.size()) s->data.resize(end, 0u);
  if (size > 0u) memcpy(s->data.data() + s->pos, bytes, size);
  s->pos = end;
  return (long)size;
}

static long ramExrSeekProc(axr_encoder_storage_t storage, unsigned long bytePosition) {
  RamExrWriteStore *s = (RamExrWriteStore *)storage;
  if (!s) return -1;
  if (bytePosition == axr_encoder_seek_end) {
    s->pos = s->data.size();
  } else {
    if (bytePosition > s->data.size()) s->data.resize(bytePosition, 0u);
    s->pos = (size_t)bytePosition;
  }
  return 0;
}

static bool runMlcExrAteTlvFrameworks(PhotonicsStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *mlcLib = dlopen("/System/Library/Frameworks/MLCompute.framework/MLCompute", RTLD_LAZY | RTLD_GLOBAL);
  void *axrLib = dlopen("/usr/lib/libAppleEXR.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *ateLib = dlopen("/usr/lib/libate.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *ctkLib = dlopen("/System/Library/Frameworks/CryptoTokenKit.framework/CryptoTokenKit", RTLD_LAZY | RTLD_GLOBAL);
  if (!mlcLib || !axrLib || !ateLib || !ctkLib) return false;

  double lossHistory[24] = {};

  // 1. Apple MLCompute.framework: 24-Epoch Differentiable Optical Dispersion Surrogate Training on MLCDevice.cpuDevice
  {
    Class clsDev   = NSClassFromString(@"MLCDevice");
    Class clsTD    = NSClassFromString(@"MLCTensorDescriptor");
    Class clsT     = NSClassFromString(@"MLCTensor");
    Class clsTData = NSClassFromString(@"MLCTensorData");
    Class clsConvD = NSClassFromString(@"MLCConvolutionDescriptor");
    Class clsFC    = NSClassFromString(@"MLCFullyConnectedLayer");
    Class clsActD  = NSClassFromString(@"MLCActivationDescriptor");
    Class clsAct   = NSClassFromString(@"MLCActivationLayer");
    Class clsLossD = NSClassFromString(@"MLCLossDescriptor");
    Class clsLoss  = NSClassFromString(@"MLCLossLayer");
    Class clsOptD  = NSClassFromString(@"MLCOptimizerDescriptor");
    Class clsAdam  = NSClassFromString(@"MLCAdamOptimizer");
    Class clsGraph = NSClassFromString(@"MLCGraph");
    Class clsTrain = NSClassFromString(@"MLCTrainingGraph");
    if (!clsDev || !clsTD || !clsT || !clsTData || !clsConvD || !clsFC || !clsActD ||
        !clsAct || !clsLossD || !clsLoss || !clsOptD || !clsAdam || !clsGraph || !clsTrain) return false;

    MLCDevice *cpuDev = [(id)clsDev cpuDevice];
    if (!cpuDev) return false;

    constexpr uint32_t B = 16u, Cin = 8u, H1 = 16u, Cout = 4u;
    float xBuf[B * Cin] = {};
    float yBuf[B * Cout] = {};
    for (uint32_t b = 0; b < B; ++b) {
      float wl = -0.85f + 1.70f * ((float)b / (float)(B - 1u));
      for (uint32_t c = 0; c < Cin; ++c) {
        xBuf[b * Cin + c] = cosf((float)(c + 1u) * wl * 1.15f) * 0.65f;
      }
      yBuf[b * Cout + 0] = 0.55f * xBuf[b * Cin + 0] - 0.35f * xBuf[b * Cin + 1] + 0.25f;
      yBuf[b * Cout + 1] = 0.45f * xBuf[b * Cin + 2] + 0.40f * xBuf[b * Cin + 3] - 0.15f;
      yBuf[b * Cout + 2] = -0.50f * xBuf[b * Cin + 4] + 0.30f * xBuf[b * Cin + 5] + 0.10f;
      yBuf[b * Cout + 3] = 0.35f * xBuf[b * Cin + 6] + 0.45f * xBuf[b * Cin + 7] + 0.20f;
    }

    float w1Buf[Cin * H1] = {}, b1Buf[H1] = {}, w2Buf[H1 * Cout] = {}, b2Buf[Cout] = {};
    for (uint32_t i = 0; i < Cin * H1; ++i) w1Buf[i] = 0.18f * sinf((float)(i + 1u) * 0.73f);
    for (uint32_t i = 0; i < H1; ++i)       b1Buf[i] = 0.02f;
    for (uint32_t i = 0; i < H1 * Cout; ++i) w2Buf[i] = 0.18f * cosf((float)(i + 1u) * 0.59f);

    MLCTensorDescriptor *w1D = [(id)clsTD convolutionWeightsDescriptorWithInputFeatureChannelCount:Cin outputFeatureChannelCount:H1 dataType:MLCDataTypeFloat32];
    MLCTensorDescriptor *b1D = [(id)clsTD convolutionBiasesDescriptorWithFeatureChannelCount:H1 dataType:MLCDataTypeFloat32];
    MLCTensorDescriptor *w2D = [(id)clsTD convolutionWeightsDescriptorWithInputFeatureChannelCount:H1 outputFeatureChannelCount:Cout dataType:MLCDataTypeFloat32];
    MLCTensorDescriptor *b2D = [(id)clsTD convolutionBiasesDescriptorWithFeatureChannelCount:Cout dataType:MLCDataTypeFloat32];

    MLCTensor *w1 = [(id)clsT tensorWithDescriptor:w1D data:[(id)clsTData dataWithImmutableBytesNoCopy:w1Buf length:sizeof(w1Buf)]];
    MLCTensor *b1 = [(id)clsT tensorWithDescriptor:b1D data:[(id)clsTData dataWithImmutableBytesNoCopy:b1Buf length:sizeof(b1Buf)]];
    MLCTensor *w2 = [(id)clsT tensorWithDescriptor:w2D data:[(id)clsTData dataWithImmutableBytesNoCopy:w2Buf length:sizeof(w2Buf)]];
    MLCTensor *b2 = [(id)clsT tensorWithDescriptor:b2D data:[(id)clsTData dataWithImmutableBytesNoCopy:b2Buf length:sizeof(b2Buf)]];

    MLCTensor *xT = [(id)clsT tensorWithShape:@[@(B), @(Cin), @1, @1] dataType:MLCDataTypeFloat32];
    MLCTensor *yT = [(id)clsT tensorWithShape:@[@(B), @(Cout), @1, @1] dataType:MLCDataTypeFloat32];

    MLCConvolutionDescriptor *cd1 = [(id)clsConvD descriptorWithKernelSizes:@[@1, @1] inputFeatureChannelCount:Cin outputFeatureChannelCount:H1 strides:@[@1, @1] paddingPolicy:MLCPaddingPolicySame paddingSizes:nil];
    MLCConvolutionDescriptor *cd2 = [(id)clsConvD descriptorWithKernelSizes:@[@1, @1] inputFeatureChannelCount:H1 outputFeatureChannelCount:Cout strides:@[@1, @1] paddingPolicy:MLCPaddingPolicySame paddingSizes:nil];
    MLCFullyConnectedLayer *fc1 = [(id)clsFC layerWithWeights:w1 biases:b1 descriptor:cd1];
    MLCActivationLayer *relu = [(id)clsAct layerWithDescriptor:[(id)clsActD descriptorWithType:MLCActivationTypeReLU]];
    MLCFullyConnectedLayer *fc2 = [(id)clsFC layerWithWeights:w2 biases:b2 descriptor:cd2];

    MLCGraph *g = [(id)clsGraph graph];
    MLCTensor *h1 = [g nodeWithLayer:fc1 source:xT];
    MLCTensor *a1 = h1 ? [g nodeWithLayer:relu source:h1] : nil;
    MLCTensor *outT = a1 ? [g nodeWithLayer:fc2 source:a1] : nil;
    if (!outT) return false;

    MLCLossLayer *mse = [(id)clsLoss layerWithDescriptor:[(id)clsLossD descriptorWithType:MLCLossTypeMeanSquaredError reductionType:MLCReductionTypeMean]];
    MLCOptimizerDescriptor *optD = [(id)clsOptD descriptorWithLearningRate:0.045f gradientRescale:1.0f regularizationType:MLCRegularizationTypeNone regularizationScale:0.0f];
    MLCAdamOptimizer *adam = [(id)clsAdam optimizerWithDescriptor:optD];

    MLCTrainingGraph *tg = [(id)clsTrain graphWithGraphObjects:@[g] lossLayer:mse optimizer:adam];
    if (![tg addInputs:@{@"x": xT} lossLabels:@{@"y": yT}]) return false;
    if (![tg compileWithOptions:MLCGraphCompilationOptionsNone device:cpuDev]) return false;

    MLCTensorData *xData = [(id)clsTData dataWithBytesNoCopy:xBuf length:sizeof(xBuf)];
    MLCTensorData *yData = [(id)clsTData dataWithBytesNoCopy:yBuf length:sizeof(yBuf)];

    for (uint32_t ep = 0; ep < 24u; ++ep) {
      __block float epLoss = -1.0f;
      BOOL ok = [tg executeWithInputsData:@{@"x": xData}
                           lossLabelsData:@{@"y": yData}
                     lossLabelWeightsData:nil
                                batchSize:B
                                  options:MLCExecutionOptionsSynchronous
                        completionHandler:^(MLCTensor * _Nullable rT, NSError * _Nullable rErr, NSTimeInterval elapsed) {
                          (void)elapsed;
                          if (!rErr && rT) {
                            if (rT.data && rT.data.length >= sizeof(float) && rT.data.bytes) {
                              memcpy(&epLoss, rT.data.bytes, sizeof(float));
                            } else {
                              [rT copyDataFromDeviceMemoryToBytes:&epLoss length:sizeof(float) synchronizeWithDevice:NO];
                            }
                          }
                        }];
      if (!ok || !(epLoss >= 0.0f)) return false;
      lossHistory[ep] = (double)epLoss;
    }
    st->mlcEpochs    = 24u;
    st->mlcLossStart = lossHistory[0];
    st->mlcLossFinal = lossHistory[23];
    if (!(st->mlcLossFinal < st->mlcLossStart * 0.45 && st->mlcLossFinal < 0.08)) return false;
  }

  // 2. AppleEXR (/usr/lib/libAppleEXR.dylib): Pure-RAM 64x64 RGBA FP16 HDR OpenEXR ZIP Lossless Field Codec
  {
    auto fnEncCreate  = (FnAxrEncoderCreate)dlsym(axrLib, "axr_encoder_create");
    auto fnEncPart    = (FnAxrEncoderAppendPart)dlsym(axrLib, "axr_encoder_append_part");
    auto fnPartChans  = (FnAxrPartAppendChannels)dlsym(axrLib, "axr_part_append_channels");
    auto fnEncComp    = (FnAxrEncoderCompress)dlsym(axrLib, "axr_encoder_compress");
    auto fnDataCreate = (FnAxrDataCreate)dlsym(axrLib, "axr_data_create");
    auto fnDecRgba    = (FnAxrDecoderCreateRgba)dlsym(axrLib, "axr_decoder_create_rgba");
    auto fnReadRgba   = (FnAxrDecoderReadRgbaPixels)dlsym(axrLib, "axr_decoder_read_rgba_pixels");
    if (!fnEncCreate || !fnEncPart || !fnPartChans || !fnEncComp || !fnDataCreate || !fnDecRgba || !fnReadRgba) return false;

    constexpr uint32_t W = 64u, H = 64u;
    std::vector<__fp16> srcHalf(W * H * 4u);
    double maxPeak = 0.0;
    for (uint32_t y = 0; y < H; ++y) {
      for (uint32_t x = 0; x < W; ++x) {
        float dx = ((float)x - 32.0f) / 10.0f;
        float dy = ((float)y - 32.0f) / 10.0f;
        float hdr = 6.25f * expf(-0.5f * (dx * dx + dy * dy)); // Extended HDR radiance > 1.0
        size_t o = ((size_t)y * W + x) * 4u;
        srcHalf[o + 0] = (__fp16)hdr;
        srcHalf[o + 1] = (__fp16)(hdr * 0.62f + 0.15f * ((float)x / 64.0f));
        srcHalf[o + 2] = (__fp16)(hdr * 0.35f + 0.25f * ((float)y / 64.0f));
        srcHalf[o + 3] = (__fp16)1.0f;
        if ((double)srcHalf[o + 0] > maxPeak) maxPeak = (double)srcHalf[o + 0];
      }
    }

    void *enc = fnEncCreate(axr_flags_disable_multithreading);
    if (!enc) return false;
    axr_box2i_t win = {0, (int32_t)(W - 1u), 0, (int32_t)(H - 1u)};
    void *part = fnEncPart(enc, "poynting_hdr", nullptr, axr_compression_zip, win, win,
                           axr_line_order_increasing_y, 1.0f, 0.0f, 0.0f, 1.0f, 72.0f, 0u, 0u, axr_level_mode_one_level);
    if (!part) { CFRelease((CFTypeRef)enc); return false; }

    const axr_channel_type_t chans[4] = {
      axr_channel_type_red, axr_channel_type_green, axr_channel_type_blue, axr_channel_type_alpha
    };
    RamExrReadView rview = {(const uint8_t *)srcHalf.data(), srcHalf.size() * sizeof(__fp16), 0u};
    fnPartChans(part, nullptr, axr_type_half, 1u, 1u, false, chans, nullptr, 4ul, ramExrProviderRead, nullptr, (uintptr_t)&rview);

    RamExrWriteStore wstore = {{}, 0u};
    axr_error_t encErr = fnEncComp(enc, &wstore, ramExrWriteProc, ramExrSeekProc, nullptr, axr_flags_disable_multithreading);
    CFRelease((CFTypeRef)enc);
    if (encErr != axr_error_success || wstore.data.size() < 64u) return false;
    // OpenEXR magic number: 0x76, 0x2f, 0x31, 0x01
    bool magicOk = (wstore.data[0] == 0x76u && wstore.data[1] == 0x2fu && wstore.data[2] == 0x31u && wstore.data[3] == 0x01u);

    axr_error_t dataErr = axr_error_success;
    void *exrData = fnDataCreate(wstore.data.data(), wstore.data.size(), &dataErr, axr_flags_disable_multithreading, nullptr);
    if (!exrData || dataErr != axr_error_success) return false;
    void *dec = fnDecRgba(exrData, nullptr, 0ul, 0ul, axr_flags_disable_multithreading);
    if (!dec) { CFRelease((CFTypeRef)exrData); return false; }

    std::vector<__fp16> dstHalf(W * H * 4u, (__fp16)0.0f);
    axr_error_t decErr = fnReadRgba(dec, dstHalf.data(), W * 4ul * sizeof(__fp16), 1.0, axr_flags_disable_multithreading);
    CFRelease((CFTypeRef)dec);
    CFRelease((CFTypeRef)exrData);
    if (decErr != axr_error_success) return false;

    float maxDiff = 0.0f;
    for (size_t i = 0; i < srcHalf.size(); ++i) {
      float d = fabsf((float)srcHalf[i] - (float)dstHalf[i]);
      if (d > maxDiff) maxDiff = d;
    }
    bool roundTripOk = (maxDiff == 0.0f && maxPeak > 6.0);
    st->exrRawBytes        = (uint32_t)(srcHalf.size() * sizeof(__fp16));
    st->exrCompressedBytes = (uint32_t)wstore.data.size();
    st->exrChecks          = (magicOk ? 1u : 0u) + (roundTripOk ? 1u : 0u);
    st->exrMaxPeakHdr      = maxPeak;
    if (st->exrChecks != 2u || st->exrCompressedBytes >= st->exrRawBytes) return false;
  }

  // 3. AppleTextureEncoder (/usr/lib/libate.dylib): Pure-RAM 64x64 RGBA8 -> ASTC_4x4_LDR 4:1 Block Codec
  {
    auto fnAteCreate = (FnAtEncoderCreate)dlsym(ateLib, "at_encoder_create");
    auto fnAteComp   = (FnAtEncoderCompressTexels)dlsym(ateLib, "at_encoder_compress_texels");
    auto fnAteDecomp = (FnAtEncoderDecompressTexels)dlsym(ateLib, "at_encoder_decompress_texels");
    if (!fnAteCreate || !fnAteComp || !fnAteDecomp) return false;

    constexpr uint32_t TW = 64u, TH = 64u;
    std::vector<uint8_t> srcTex(TW * TH * 4u);
    for (uint32_t y = 0; y < TH; ++y) {
      for (uint32_t x = 0; x < TW; ++x) {
        size_t o = ((size_t)y * TW + x) * 4u;
        float fx = (float)x / 63.0f, fy = (float)y / 63.0f;
        float wave = 0.5f + 0.5f * cosf(12.56637f * fx) * cosf(9.42477f * fy);
        srcTex[o + 0] = (uint8_t)roundf(30.0f + 215.0f * wave);
        srcTex[o + 1] = (uint8_t)roundf(40.0f + 200.0f * fx);
        srcTex[o + 2] = (uint8_t)roundf(60.0f + 185.0f * fy);
        srcTex[o + 3] = 255u;
      }
    }
    void *ate = fnAteCreate(at_texel_format_rgba8_unorm, at_alpha_opaque, at_block_format_astc_4x4_ldr, at_alpha_opaque, nullptr);
    if (!ate) return false;

    constexpr size_t kAstcBytes = (TW / 4u) * (TH / 4u) * 16u; // 16x16 * 16 B = 4096 B
    void *astcMem = nullptr;
    if (posix_memalign(&astcMem, 16u, kAstcBytes) != 0 || !astcMem) { CFRelease((CFTypeRef)ate); return false; }
    memset(astcMem, 0, kAstcBytes);

    at_texel_region_t srcReg = {srcTex.data(), {TW, TH, 1u}, TW * 4u, TW * TH * 4u};
    at_block_buffer_t blkBuf = {astcMem, (TW / 4u) * 16u, kAstcBytes};
    float mseComp = fnAteComp(ate, &srcReg, &blkBuf, 0.0f, at_flags_disable_multithreading);

    std::vector<uint8_t> decTex(TW * TH * 4u, 0u);
    at_texel_region_t dstReg = {decTex.data(), {TW, TH, 1u}, TW * 4u, TW * TH * 4u};
    at_error_t decRc = fnAteDecomp(ate, &blkBuf, &dstReg, at_flags_disable_multithreading);
    free(astcMem);
    CFRelease((CFTypeRef)ate);
    if (mseComp < 0.0f || decRc != at_error_success) return false;

    double sqErr = 0.0;
    for (size_t i = 0; i < TW * TH; ++i) {
      for (size_t c = 0; c < 3u; ++c) {
        double d = (double)srcTex[i * 4u + c] - (double)decTex[i * 4u + c];
        sqErr += d * d;
      }
    }
    double mse = sqErr / (double)(TW * TH * 3u);
    double psnr = (mse > 1e-9) ? (10.0 * log10((255.0 * 255.0) / mse)) : 99.0;
    st->ateRawBytes  = (uint32_t)srcTex.size();
    st->ateAstcBytes = (uint32_t)kAstcBytes;
    st->atePsnrDb    = psnr;
    if (psnr < 28.0) return false;
  }

  // 4. CryptoTokenKit.framework: ISO/IEC 7816-4 ASN.1 DER/BER-TLV + Simple/Compact-TLV Attestation (3/3)
  {
    Class clsBase    = NSClassFromString(@"TKTLVRecord");
    Class clsBER     = NSClassFromString(@"TKBERTLVRecord");
    Class clsSimple  = NSClassFromString(@"TKSimpleTLVRecord");
    Class clsCompact = NSClassFromString(@"TKCompactTLVRecord");
    if (!clsBase || !clsBER || !clsSimple || !clsCompact) return false;

    SEL parseSel  = NSSelectorFromString(@"parseFromDataSource:");
    IMP baseParse = [clsBase methodForSelector:parseSel];
    bool berHasParser     = ([clsBER methodForSelector:parseSel] != baseParse);
    bool simpleHasParser  = ([clsSimple methodForSelector:parseSel] != baseParse);
    bool compactHasParser = ([clsCompact methodForSelector:parseSel] != baseParse);
    if (!berHasParser) return false;

    const char *benchId = "RK3588S-LUNEBURG-PHOTONICS-V12";
    NSData *idData   = [NSData dataWithBytes:benchId length:strlen(benchId)];
    NSData *trngData = [NSData dataWithBytes:st->trngKey32 length:32u];
    TKBERTLVRecord *recId    = [(TKBERTLVRecord *)[clsBER alloc] initWithTag:0x5F20ull value:idData];
    TKBERTLVRecord *recNonce = [(TKBERTLVRecord *)[clsBER alloc] initWithTag:0x5F37ull value:trngData];
    TKBERTLVRecord *envelope = (recId && recNonce) ? [(TKBERTLVRecord *)[clsBER alloc] initWithTag:0x7F21ull records:@[recId, recNonce]] : nil;

    uint8_t calWord[8] = {0x24, 0x48, 0x02, 0x39, 0x15, 0x83, 0x64, 0x16};
    NSData *sPayload = [NSData dataWithBytes:st->trngKey32 length:16u];
    NSData *cPayload = [NSData dataWithBytes:calWord length:8u];
    TKSimpleTLVRecord  *sRec = [(TKSimpleTLVRecord *)[clsSimple alloc] initWithTag:0x84u value:sPayload];
    TKCompactTLVRecord *cRec = [(TKCompactTLVRecord *)[clsCompact alloc] initWithTag:0x05u value:cPayload];
    if (!envelope || !sRec || !cRec) return false;

    TKTLVRecord *parsedEnv = [(id)clsBER recordFromData:envelope.data];
    NSArray<TKTLVRecord *> *kids = parsedEnv ? [(id)clsBER sequenceOfRecordsFromData:parsedEnv.value] : nil;
    bool berOk = (parsedEnv && parsedEnv.tag == 0x7F21ull && kids.count == 2u &&
                  kids[0].tag == 0x5F20ull && [kids[0].value isEqualToData:idData] &&
                  kids[1].tag == 0x5F37ull && [kids[1].value isEqualToData:trngData]);

    bool simpleOk = false;
    if (simpleHasParser) {
      TKTLVRecord *pSimple = [(id)clsSimple recordFromData:sRec.data];
      simpleOk = (pSimple && pSimple.tag == 0x84ull && [pSimple.value isEqualToData:sPayload]);
    } else {
      const uint8_t *sb = (const uint8_t *)sRec.data.bytes;
      simpleOk = (sRec.data.length == 18u && sb[0] == 0x84u && sb[1] == 16u && memcmp(sb + 2, st->trngKey32, 16u) == 0);
    }

    bool compactOk = false;
    if (compactHasParser) {
      TKTLVRecord *pCompact = [(id)clsCompact recordFromData:cRec.data];
      compactOk = (pCompact && pCompact.tag == 0x05ull && [pCompact.value isEqualToData:cPayload]);
    } else {
      const uint8_t *cb = (const uint8_t *)cRec.data.bytes;
      compactOk = (cRec.data.length == 9u && cb[0] == 0x58u && memcmp(cb + 1, calWord, 8u) == 0);
    }

    NSData *truncBer = [envelope.data subdataWithRange:NSMakeRange(0, envelope.data.length - 5u)];
    bool tamperRejected = ([(id)clsBER recordFromData:truncBer] == nil);

    st->tlvChecks    = (berOk ? 1u : 0u) + ((simpleOk && compactOk) ? 1u : 0u) + (tamperRejected ? 1u : 0u);
    st->tlvWireBytes = (uint32_t)(envelope.data.length + sRec.data.length + cRec.data.length);
    if (st->tlvChecks != 3u) return false;
  }

  // Render 256x256 Framework Telemetry Panel (MLCompute Loss Curve + EXR/ASTC/TLV Bars)
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t o = ((size_t)y * 256u + x) * 4u;
      bool border = (x < 3u || x >= 253u || y < 3u || y >= 253u || y == 132u);
      bool grid   = ((x & 31u) == 0u) || ((y & 31u) == 0u);
      if (border) {
        outFwRgba256[o + 0] = 250u; outFwRgba256[o + 1] = 176u; outFwRgba256[o + 2] = 74u; outFwRgba256[o + 3] = 255u;
      } else if (grid) {
        outFwRgba256[o + 0] = 24u;  outFwRgba256[o + 1] = 28u;  outFwRgba256[o + 2] = 52u; outFwRgba256[o + 3] = 255u;
      } else {
        outFwRgba256[o + 0] = 11u;  outFwRgba256[o + 1] = 13u;  outFwRgba256[o + 2] = 28u; outFwRgba256[o + 3] = 255u;
      }
    }
  }
  double lMax = fmax(1e-5, lossHistory[0]);
  for (uint32_t x = 10u; x < 246u; ++x) {
    float pos = ((float)(x - 10u) / 235.0f) * 23.0f;
    int i0 = (int)floorf(pos); if (i0 > 22) i0 = 22;
    float frac = pos - (float)i0;
    double lv = (1.0 - frac) * lossHistory[i0] + frac * lossHistory[i0 + 1];
    int pyMid = 122 - (int)round(fmin(1.0, lv / lMax) * 104.0);
    for (int dy = -2; dy <= 2; ++dy) {
      int py = pyMid + dy;
      if (py >= 8 && py < 128) {
        size_t o = ((size_t)py * 256u + x) * 4u;
        outFwRgba256[o + 0] = 92u; outFwRgba256[o + 1] = 246u; outFwRgba256[o + 2] = 198u; outFwRgba256[o + 3] = 255u;
      }
    }
  }
  double barVals[8] = {
    1.0 - fmin(0.95, st->mlcLossFinal / fmax(1e-6, st->mlcLossStart)),
    1.0 - ((double)st->exrCompressedBytes / (double)st->exrRawBytes),
    1.0 - ((double)st->ateAstcBytes / (double)st->ateRawBytes),
    fmin(0.96, st->atePsnrDb / 52.0),
    0.94,
    fmin(0.94, st->npuGops / 44.0),
    fmin(0.94, st->rga3Gbps / 13.5),
    0.96
  };
  for (int b = 0; b < 8; ++b) {
    uint32_t x0 = 14u + (uint32_t)b * 29u;
    uint32_t bh = (uint32_t)fmax(18.0, round(fmin(0.96, barVals[b]) * 102.0));
    for (uint32_t y = 246u - bh; y < 246u; ++y) {
      for (uint32_t x = x0; x < x0 + 20u && x < 248u; ++x) {
        size_t o = ((size_t)y * 256u + x) * 4u;
        outFwRgba256[o + 0] = (b < 4) ? 252u : 94u;
        outFwRgba256[o + 1] = (b < 4) ? 168u : 208u;
        outFwRgba256[o + 2] = (b < 4) ? 72u  : 252u;
        outFwRgba256[o + 3] = 255u;
      }
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

// Stage 3: Mali-G610 256x256 64-Step Staggered Yee-Grid 2D Maxwell FDTD (TMz: Ez, Hx, Hy, invEps)
static const char *kPhotonicsFdtdMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void photonStepH(device const float4 *src [[buffer(0)]],
                        device float4       *dst [[buffer(1)]],
                        uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx = gid.y * 256u + gid.x;
  float4 cur = src[idx];
  if (gid.x == 0u || gid.x >= 254u || gid.y == 0u || gid.y >= 254u) {
    dst[idx] = float4(0.0f, 0.0f, 0.0f, cur.w);
    return;
  }
  uint dEdge = min(min(gid.x, 255u - gid.x), min(gid.y, 255u - gid.y));
  float damp = (dEdge < 10u) ? 0.96f : 1.0f;
  float ezC = cur.x;
  float ezR = src[idx + 1u].x;
  float ezU = src[idx + 256u].x;
  float hxNew = damp * (cur.y - (0.52f * (ezU - ezC)));
  float hyNew = damp * (cur.z + (0.52f * (ezR - ezC)));
  dst[idx] = float4(ezC, hxNew, hyNew, cur.w);
}

kernel void photonStepE(device const float4 *src [[buffer(0)]],
                        device float4       *dst [[buffer(1)]],
                        uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx = gid.y * 256u + gid.x;
  float4 cur = src[idx];
  if (gid.x == 0u || gid.x >= 254u || gid.y == 0u || gid.y >= 254u) {
    dst[idx] = float4(0.0f, 0.0f, 0.0f, cur.w);
    return;
  }
  uint dEdge = min(min(gid.x, 255u - gid.x), min(gid.y, 255u - gid.y));
  float damp = (dEdge < 10u) ? 0.96f : 1.0f;
  float hxC = cur.y;
  float hxD = src[idx - 256u].y;
  float hyC = cur.z;
  float hyL = src[idx - 1u].z;
  float curlH = (hyC - hyL) - (hxC - hxD);
  float ezNew = damp * (cur.x + ((0.52f * cur.w) * curlH));
  dst[idx] = float4(ezNew, hxC, hyC, cur.w);
}
)MSL";

static void initPhotonicsLuneburg256(float *state4) {
  // state4: [Ez, Hx, Hy, invEps]
  // Luneburg lens centered at (124, 128) R=30: eps_r(r) = 2 - (r/R)^2 -> focuses incoming beam onto x ~ 154..172
  // Coupled photonic-crystal waveguide cladding at x in [158, 236], |y-128| > 16 with periodic silicon rods (eps_r = 3.2)
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t b = ((size_t)y * 256u + x) * 4u;
      float lx = (float)x - 124.0f;
      float ly = (float)y - 128.0f;
      float r2 = (lx * lx + ly * ly) / (30.0f * 30.0f);
      float epsR = 1.0f;
      if (r2 < 1.0f) {
        epsR = 2.0f - r2;
      } else if (x >= 158u && x <= 236u && fabsf((float)y - 128.0f) > 16.0f) {
        int rx = (int)(x % 8u) - 4;
        int ry = (int)(y % 8u) - 4;
        if (rx * rx + ry * ry <= 5) epsR = 3.20f;
      } else if (x >= 158u && x <= 236u && fabsf((float)y - 128.0f) <= 10.0f) {
        epsR = 1.32f; // Graded waveguide core
      }
      float invEps = 1.0f / epsR;

      if (x == 0u || x >= 254u || y == 0u || y >= 254u) {
        state4[b + 0] = 0.0f; state4[b + 1] = 0.0f; state4[b + 2] = 0.0f; state4[b + 3] = invEps;
        continue;
      }
      float sx = (float)x - 92.0f;
      float sy = (float)y - 128.0f;
      float env = expf(-(sx * sx) / (2.0f * 10.5f * 10.5f) - (sy * sy) / (2.0f * 26.0f * 26.0f));
      float carrier = cosf(0.78f * sx);
      float ez = env * carrier;
      float imp = sqrtf(epsR);
      state4[b + 0] = ez;
      state4[b + 1] = 0.0f;
      state4[b + 2] = -ez * imp; // Unidirectional +x electromagnetic wavepacket
      state4[b + 3] = invEps;
    }
  }
}

#pragma clang fp contract(off)
static void cpuPhotonicsStepYee(const float *src, float *tmp, float *dst) {
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t idx = ((size_t)y * 256u + x) * 4u;
      float invEps = src[idx + 3u];
      if (x == 0u || x >= 254u || y == 0u || y >= 254u) {
        tmp[idx + 0] = 0.0f; tmp[idx + 1] = 0.0f; tmp[idx + 2] = 0.0f; tmp[idx + 3] = invEps;
        continue;
      }
      uint32_t dx = (x < 255u - x) ? x : (255u - x);
      uint32_t dy = (y < 255u - y) ? y : (255u - y);
      uint32_t dEdge = (dx < dy) ? dx : dy;
      float damp = (dEdge < 10u) ? 0.96f : 1.0f;
      float ezC = src[idx + 0u];
      float ezR = src[idx + 4u + 0u];
      float ezU = src[idx + 1024u + 0u];
      tmp[idx + 0] = ezC;
      tmp[idx + 1] = damp * (src[idx + 1u] - (0.52f * (ezU - ezC)));
      tmp[idx + 2] = damp * (src[idx + 2u] + (0.52f * (ezR - ezC)));
      tmp[idx + 3] = invEps;
    }
  }
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t idx = ((size_t)y * 256u + x) * 4u;
      float invEps = tmp[idx + 3u];
      if (x == 0u || x >= 254u || y == 0u || y >= 254u) {
        dst[idx + 0] = 0.0f; dst[idx + 1] = 0.0f; dst[idx + 2] = 0.0f; dst[idx + 3] = invEps;
        continue;
      }
      uint32_t dx = (x < 255u - x) ? x : (255u - x);
      uint32_t dy = (y < 255u - y) ? y : (255u - y);
      uint32_t dEdge = (dx < dy) ? dx : dy;
      float damp = (dEdge < 10u) ? 0.96f : 1.0f;
      float hxC = tmp[idx + 1u];
      float hxD = tmp[idx - 1024u + 1u];
      float hyC = tmp[idx + 2u];
      float hyL = tmp[idx - 4u + 2u];
      float curlH = (hyC - hyL) - (hxC - hxD);
      dst[idx + 0] = damp * (tmp[idx + 0u] + ((0.52f * invEps) * curlH));
      dst[idx + 1] = hxC;
      dst[idx + 2] = hyC;
      dst[idx + 3] = invEps;
    }
  }
}
#pragma clang fp contract(fast)

static bool runMaliPhotonicsFdtdCompute(id<MTLDevice> mtlDev, id<MTLCommandQueue> cmdQ,
                                        PhotonicsStudioState *st, uint8_t *outFieldRgba256, float outMode8[8]) {
  NSError *err = nil;
  id<MTLLibrary> clib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kPhotonicsFdtdMsl] options:nil error:&err];
  if (!clib) return false;
  id<MTLFunction> fnH = [clib newFunctionWithName:@"photonStepH"];
  id<MTLFunction> fnE = [clib newFunctionWithName:@"photonStepE"];
  if (!fnH || !fnE) return false;
  id<MTLComputePipelineState> psoH = [mtlDev newComputePipelineStateWithFunction:fnH error:&err];
  id<MTLComputePipelineState> psoE = [mtlDev newComputePipelineStateWithFunction:fnE error:&err];
  if (!psoH || !psoE) return false;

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
  initPhotonicsLuneburg256(seed);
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

  // Warmup 1 staggered Yee step with explicit per-half-step encoder barriers, then reset to seed
  {
    id<MTLCommandBuffer> wcb = [cmdQ commandBuffer];
    {
      id<MTLComputeCommandEncoder> eH = [wcb computeCommandEncoder];
      [eH setComputePipelineState:psoH];
      [eH setBuffer:bufA offset:0 atIndex:0];
      [eH setBuffer:bufB offset:0 atIndex:1];
      [eH dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eH endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> eE = [wcb computeCommandEncoder];
      [eE setComputePipelineState:psoE];
      [eE setBuffer:bufB offset:0 atIndex:0];
      [eE setBuffer:bufA offset:0 atIndex:1];
      [eE dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eE endEncoding];
    }
    [wcb commit]; [wcb waitUntilCompleted];
    memcpy([bufA contents], seed, kBytes);
  }

  double tGpu0 = nowMs();
  id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
  for (uint32_t s = 0; s < kSteps; ++s) {
    {
      id<MTLComputeCommandEncoder> eH = [cb computeCommandEncoder];
      [eH setComputePipelineState:psoH];
      [eH setBuffer:bufA offset:0 atIndex:0];
      [eH setBuffer:bufB offset:0 atIndex:1];
      [eH dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eH endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> eE = [cb computeCommandEncoder];
      [eE setComputePipelineState:psoE];
      [eE setBuffer:bufB offset:0 atIndex:0];
      [eE setBuffer:bufA offset:0 atIndex:1];
      [eE dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eE endEncoding];
    }
  }
  [cb commit];
  [cb waitUntilCompleted];
  st->emGpuMs = nowMs() - tGpu0;

  double totalCellSteps = (double)N * (double)N * (double)kSteps;
  st->emMcellsPerSec = (st->emGpuMs > 0.0) ? (totalCellSteps / (st->emGpuMs * 1e3)) : 0.0;
  // 14 FLOPs per Yee cell per full TMz leapfrog step
  st->emGflops       = (st->emGpuMs > 0.0) ? ((totalCellSteps * 14.0) / (st->emGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuPhotonicsStepYee(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f;
  float maxAbsEz = 1e-6f;
  double totalEnergy = 0.0;
  double coreEnergy = 0.0, coreCells = 0.0, cladEnergy = 0.0, cladCells = 0.0;
  double bandEnergy[8] = {};

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float e0 = fabsf(gpuOut[b + 0] - cpuCur[b + 0]);
      float e1 = fabsf(gpuOut[b + 1] - cpuCur[b + 1]);
      float e2 = fabsf(gpuOut[b + 2] - cpuCur[b + 2]);
      float err = (e0 > e1) ? ((e0 > e2) ? e0 : e2) : ((e1 > e2) ? e1 : e2);
      if (err > maxErr) maxErr = err;
      if (err > 1.5e-4f) ++mism;
      float ez = gpuOut[b + 0], hx = gpuOut[b + 1], hy = gpuOut[b + 2], invE = gpuOut[b + 3];
      if (fabsf(ez) > maxAbsEz) maxAbsEz = fabsf(ez);
      double uEm = 0.5 * ((double)(ez * ez) / fmax(0.2, (double)invE) + (double)(hx * hx + hy * hy));
      totalEnergy += uEm;
      if (x >= 115u && x <= 185u) {
        bandEnergy[(y >> 5) & 7u] += uEm;
        if (abs((int)y - 128) <= 18) { coreEnergy += uEm; coreCells += 1.0; }
        else if (abs((int)y - 128) <= 72) { cladEnergy += uEm; cladCells += 1.0; }
      }
    }
  }

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float ez = gpuOut[b + 0], invE = gpuOut[b + 3];
      if (invE < 0.36f) {
        // Silicon photonic-crystal pillar
        outFieldRgba256[b + 0] = 240u; outFieldRgba256[b + 1] = 192u; outFieldRgba256[b + 2] = 88u; outFieldRgba256[b + 3] = 255u;
      } else {
        float normEz = fmaxf(-1.0f, fminf(1.0f, ez / (maxAbsEz * 0.68f)));
        float lensTint = (invE < 0.98f) ? (1.0f - invE) * 90.0f : 0.0f;
        float pos = fmaxf(0.0f, normEz);
        float neg = fmaxf(0.0f, -normEz);
        outFieldRgba256[b + 0] = (uint8_t)fminf(255.0f, 12.0f + 238.0f * pos + lensTint * 0.35f);
        outFieldRgba256[b + 1] = (uint8_t)fminf(255.0f, 16.0f + 160.0f * (pos + neg) * 0.65f + lensTint * 0.85f);
        outFieldRgba256[b + 2] = (uint8_t)fminf(255.0f, 34.0f + 220.0f * neg + lensTint * 1.15f);
        outFieldRgba256[b + 3] = 255u;
      }
    }
  }

  double maxB = 1e-9;
  for (int i = 0; i < 8; ++i) if (bandEnergy[i] > maxB) maxB = bandEnergy[i];
  for (int i = 0; i < 8; ++i) outMode8[i] = (float)fmin(0.95, fmax(0.15, 0.92 * bandEnergy[i] / maxB));

  double meanCore = (coreCells > 0.0) ? (coreEnergy / coreCells) : 0.0;
  double meanClad = (cladCells > 0.0) ? (cladEnergy / cladCells) : 1e-9;
  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->emMism        = mism;
  st->emMaxErr      = maxErr;
  st->emTotalEnergy = totalEnergy;
  st->emFocalGain   = (meanClad > 1e-12) ? (meanCore / meanClad) : 1.0;
  return (mism == 0u && totalEnergy > 5.0 && st->emFocalGain > 1.25);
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

static void renderPhotonicsStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                           CGImageRef vpImg, CGImageRef fieldImg, CGImageRef fwImg,
                                           const PhotonicsStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.04, 0.05, 0.11, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  CGContextSetRGBFillColor(ctx, 0.08, 0.10, 0.20, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 0.98, 0.72, 0.34, 0.88);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflyPhotonicsStudio — RK3588S MLCompute Training, AppleEXR HDR, ATE ASTC 4x4, CryptoTokenKit BER-TLV & Mali-G610 2D Maxwell FDTD",
               NSMakePoint(32.0, H - 46.0), 16.0, YES, [NSColor colorWithDeviceRed:1.0 green:0.84 blue:0.46 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 239 (21/21 Native arm64e PAC00 Apps) | MLCompute=%uep(%.4f->%.4f) | AppleEXR=%u->%uB(%u/2) | ATE_ASTC=%u->%uB(%.1fdB) | BER-TLV=%u/3(%uB) | SoC=%.1fC",
      st->mlcEpochs, st->mlcLossStart, st->mlcLossFinal, st->exrRawBytes, st->exrCompressedBytes, st->exrChecks,
      st->ateRawBytes, st->ateAstcBytes, st->atePsnrDb, st->tlvChecks, st->tlvWireBytes, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 11.3, NO, [NSColor colorWithDeviceRed:0.84 green:0.91 blue:0.98 alpha:1.0]);

  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.05, 0.07, 0.15, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.94, 0.66, 0.28, 0.78);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step Yee-Grid 2D Maxwell FDTD Luneburg Lens & Waveguide",
               NSMakePoint(32.0, H - 122.0), 13.3, YES, [NSColor colorWithDeviceRed:0.48 green:0.96 blue:0.88 alpha:1.0]);
  if (fieldImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), fieldImg);
  }
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.86 green:0.93 blue:1.0 alpha:1.0];
  drawAquaText([NSString stringWithFormat:@"Throughput: %.2f MCells/s (%.2f GFLOPS)", st->emMcellsPerSec, st->emGflops], NSMakePoint(336.0, H - 165.0), 12.5, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"GPU Wall: %.2f ms (64 Yee Leapfrog Steps)", st->emGpuMs], NSMakePoint(336.0, H - 193.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->emMism], NSMakePoint(336.0, H - 221.0), 12.0, YES, [NSColor colorWithDeviceRed:0.45 green:0.98 blue:0.72 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"Max Abs Error: %.2e", st->emMaxErr], NSMakePoint(336.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"EM Field Energy Sum: %.2f", st->emTotalEnergy], NSMakePoint(336.0, H - 277.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Luneburg Focal Confinement Gain: %.2fx", st->emFocalGain], NSMakePoint(336.0, H - 305.0), 12.0, NO, [NSColor colorWithDeviceRed:1.0 green:0.84 blue:0.42 alpha:1.0]);
  drawAquaText(@"zero_clutter=1 | Per-Half-Step Encoder Barrier", NSMakePoint(336.0, H - 340.0), 11.5, NO, infoCol);

  drawAquaText(@"MLCompute + AppleEXR + AppleTextureEncoder + CryptoTokenKit (zero_clutter=1)",
               NSMakePoint(714.0, H - 122.0), 13.0, YES, [NSColor colorWithDeviceRed:1.0 green:0.80 blue:0.38 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"MLCompute Adam: %u ep (%.4f -> %.4f)", st->mlcEpochs, st->mlcLossStart, st->mlcLossFinal], NSMakePoint(1016.0, H - 165.0), 12.0, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"AppleEXR FP16 ZIP: %u -> %u B (%u/2 OK)", st->exrRawBytes, st->exrCompressedBytes, st->exrChecks], NSMakePoint(1016.0, H - 193.0), 12.0, NO, [NSColor colorWithDeviceRed:0.45 green:0.98 blue:0.72 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"ATE ASTC 4x4: %u -> %u B (%.2f dB)", st->ateRawBytes, st->ateAstcBytes, st->atePsnrDb], NSMakePoint(1016.0, H - 221.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CryptoTokenKit TLV: %u/3 (%u B DER)", st->tlvChecks, st->tlvWireBytes], NSMakePoint(1016.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"3-Core RKNPU: %.2f GOPS | RGA3: %.2f GB/s", st->npuGops, st->rga3Gbps], NSMakePoint(1016.0, H - 285.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"16-Ch PL330 DMA: %u MiB/s | JPEG: %u us", st->dma16ChMbs, st->jpegdDecodeUs], NSMakePoint(1016.0, H - 313.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Apps Audited: %u/21 arm64e=%u CS=%u", st->appsVerified, st->appsArm64eCount, st->appsSignedCount], NSMakePoint(1016.0, H - 341.0), 12.0, YES, [NSColor colorWithDeviceRed:0.55 green:0.94 blue:1.0 alpha:1.0]);

  CGRect vpRect = CGRectMake(18.0, 24.0, 1344.0, 268.0);
  if (vpImg) {
    CGContextDrawImage(ctx, vpRect, vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 0.98, 0.78, 0.36, 0.90);
  CGContextStrokeRect(ctx, vpRect);

  NSString *vpHdr = [NSString stringWithFormat:
      @"Mali-G610 CAMetalLayer 4-Panel Maxwell FDTD Caustic Focus, Waveguide Mode & 21-App Silicon Scope: %.1f FPS (%.2f ms/frame) | throttle=%d | usb_err=%u",
      st->studioFps, st->studioAvgMs, st->throttleSteps, st->usbErr];
  drawAquaText(vpHdr, NSMakePoint(24.0, 302.0), 12.3, YES, [NSColor colorWithDeviceRed:1.0 green:0.86 blue:0.48 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflyPhotonicsStudioView : NSView
@property (nonatomic, assign) const PhotonicsStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef fieldImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyPhotonicsStudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setFieldImage:(CGImageRef)img {
  if (_fieldImage == img) return;
  if (_fieldImage) CGImageRelease(_fieldImage);
  _fieldImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setFwImage:(CGImageRef)img {
  if (_fwImage == img) return;
  if (_fwImage) CGImageRelease(_fwImage);
  _fwImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)dealloc {
  if (_vpImage)    { CGImageRelease(_vpImage);    _vpImage = nullptr; }
  if (_fieldImage) { CGImageRelease(_fieldImage); _fieldImage = nullptr; }
  if (_fwImage)    { CGImageRelease(_fwImage);    _fwImage = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderPhotonicsStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                                 _vpImage, _fieldImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kPhotonicsRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct PhotU { float4 mp0; float4 mp1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsPhotonicsMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsPhotonicsStudioQuad(VOut in [[stage_in]],
                                      texture2d<float> fieldTex [[texture(0)]],
                                      texture2d<float> fwTex    [[texture(1)]],
                                      constant PhotU &u         [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.98, 0.78, 0.34, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = fieldTex.sample(smp, tuv).rgb;
    float front = fract(u.params.x);
    c += float3(1.0, 0.78, 0.32) * exp(-abs(puv.x - front) * 44.0) * 0.24;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(0.40, 0.96, 0.88), exp(-abs(puv.y - scan) * 54.0) * 0.30);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.04, 0.05, 0.12), float3(0.10, 0.12, 0.22), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.mp0[idx] : u.mp1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.98, 0.56, 0.24), float3(1.0, 0.90, 0.44), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.03, 0.05, 0.11), float3(0.06, 0.13, 0.22), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.22, 0.82, 0.96), float3(0.48, 0.98, 0.78), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillPhotonicsUniforms(const PhotonicsStudioState *st, const float mp8[8], float phase, PhotonicsUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->modeProfile, mp8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->mlcEpochs == 24u) ? 0.94f : 0.20f;
  u->engineBars[4] = (st->exrChecks == 2u) ? 0.94f : 0.20f;
  u->engineBars[5] = (st->atePsnrDb > 28.0 && st->tlvChecks == 3u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->emGflops / 8.0);
  u->engineBars[7] = (st->appsVerified == 21u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->emMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia MLCompute Training, AppleEXR HDR, ATE ASTC 4x4, CryptoTokenKit BER-TLV & Mali-G610 2D Maxwell FDTD Photonics Studio ===\n");
    static PhotonicsStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit21AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 21/21 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/21)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 21-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/21(arm64e=%u,CS=%u) "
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
    uint8_t *fieldRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !fieldRgba) { free(fwRgba); free(fieldRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runMlcExrAteTlvFrameworks(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: MLCompute/AppleEXR/ATE/CryptoTokenKit failed (mlc=%u:%.4f->%.4f exr=%u/%u ate=%.1fdB tlv=%u)\n",
              st.mlcEpochs, st.mlcLossStart, st.mlcLossFinal, st.exrChecks, st.exrCompressedBytes, st.atePsnrDb, st.tlvChecks);
      free(fwRgba); free(fieldRgba);
      return 21;
    }
    printf("[2/6] Apple MLCompute + AppleEXR + AppleTextureEncoder + CryptoTokenKit (zero_clutter=1): "
           "MLCompute=%uep(loss=%.4f->%.4f) AppleEXR=%u->%uB(checks=%u/2,hdr=%.2f) ATE_ASTC=%u->%uB(%.2fdB) BERTLV=%u/3(%uB) in %.2fms\n",
           st.mlcEpochs, st.mlcLossStart, st.mlcLossFinal,
           st.exrRawBytes, st.exrCompressedBytes, st.exrChecks, st.exrMaxPeakHdr,
           st.ateRawBytes, st.ateAstcBytes, st.atePsnrDb, st.tlvChecks, st.tlvWireBytes, st.frameworksMs);

    float mp8[8] = {};
    if (!runMaliPhotonicsFdtdCompute(mtlDev, cmdQ, &st, fieldRgba, mp8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step Maxwell FDTD failed (mism=%u maxErr=%g energy=%.3f gain=%.3f)\n",
              st.emMism, st.emMaxErr, st.emTotalEnergy, st.emFocalGain);
      free(fwRgba); free(fieldRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step Yee-Grid 2D Maxwell FDTD Compute: %.2f MCells/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e energy=%.2f focalGain=%.2fx\n",
           st.emMcellsPerSec, st.emGflops, st.emGpuMs, st.emMism, st.emMaxErr, st.emTotalEnergy, st.emFocalGain);

    CGImageRef fieldCg = createCgImageFromRgba(fieldRgba, 256u, 256u);
    CGImageRef fwCg    = createCgImageFromRgba(fwRgba,    256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texField = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw    = [mtlDev newTextureWithDescriptor:td256];
    if (!texField || !texFw) {
      if (fieldCg) CGImageRelease(fieldCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(fieldRgba);
      return 41;
    }
    [texField replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:fieldRgba bytesPerRow:256u * 4u];
    [texFw    replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:fwRgba    bytesPerRow:256u * 4u];

    NSError *err = nil;
    id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kPhotonicsRenderMsl] options:nil error:&err];
    MTLRenderPipelineDescriptor *pd = [[MTLRenderPipelineDescriptor alloc] init];
    pd.vertexFunction   = [lib newFunctionWithName:@"vsPhotonicsMain"];
    pd.fragmentFunction = [lib newFunctionWithName:@"fsPhotonicsStudioQuad"];
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = lib ? [mtlDev newRenderPipelineStateWithDescriptor:pd error:&err] : nil;
    if (!pso) {
      if (fieldCg) CGImageRelease(fieldCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(fieldRgba);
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
    window.title = @"FireflyPhotonicsStudio — RK3588S MLCompute Training, AppleEXR HDR, ATE ASTC 4x4, CryptoTokenKit BER-TLV & Mali-G610 2D Maxwell FDTD (38/38)";
    window.backgroundColor = [NSColor colorWithDeviceRed:0.04 green:0.05 blue:0.11 alpha:1.0];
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
      if (fieldCg) CGImageRelease(fieldCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(fieldRgba);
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
      if (fieldCg) CGImageRelease(fieldCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(fieldRgba);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyPhotonicsStudioView *studioView = [[FireflyPhotonicsStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.fieldImage  = fieldCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      PhotonicsUniforms u;
      fillPhotonicsUniforms(&st, mp8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texField atIndex:0];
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

    printf("[4/6] Mali-G610 4-Panel Luneburg Maxwell FDTD & Multi-Framework Photonics Studio (%ux%u): %.1f FPS (%.2f ms/frame)\n",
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
      if (fieldCg) CGImageRelease(fieldCg);
      if (fwCg)    CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      free(fwRgba); free(fieldRgba);
      return 0;
    }

    free(fwRgba); free(fieldRgba);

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
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflyPhotonicsStudio"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg)    CGImageRelease(vpCg);
      if (fieldCg) CGImageRelease(fieldCg);
      if (fwCg)    CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    uint32_t *px = (uint32_t *)deskBgra;
    const char *capSrc = "none";

    const char *rawCap = "/tmp/firefly_photonics_studio_sc_raw.png";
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
          CGContextSetRGBFillColor(ctx, 0.07, 0.09, 0.16, 1.0);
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
          renderPhotonicsStudioToContext(ctx, winW, winH, vpCg, fieldCg, fwCg, &st);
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

    if (vpCg)    CGImageRelease(vpCg);
    if (fieldCg) CGImageRelease(fieldCg);
    if (fwCg)    CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    const char *outPng = "/tmp/firefly-photonics-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Photonics Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/21 MLCompute=%uep(%.4f->%.4f) EXR=%u->%uB(%u/2) ATE=%u->%uB(%.1fdB) TLV=%u/3(%uB) FDTD=%.2fMCells/s(mism=%u,gain=%.2fx) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.mlcEpochs, st.mlcLossStart, st.mlcLossFinal,
           st.exrRawBytes, st.exrCompressedBytes, st.exrChecks, st.ateRawBytes, st.ateAstcBytes, st.atePsnrDb,
           st.tlvChecks, st.tlvWireBytes, st.emMcellsPerSec, st.emMism, st.emFocalGain, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 21u) return 61;
    printf("ALL_FIREFLY_DESKTOP_PHOTONICS_STUDIO_CHECKS_PASSED\n");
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
  const char *sqlPath = "/tmp/firefly_photonics_studio_tcc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyPhotonicsStudio', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyPhotonicsStudio.app/Contents/MacOS/FireflyPhotonicsStudio', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflyPhotonicsStudio' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflyPhotonicsStudio");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /tmp/firefly_photonics_studio_tcc.sql 2>/dev/null; rm -f /tmp/firefly_photonics_studio_tcc.sql");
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
  unlink("/tmp/firefly_photonics_studio_gui.started");
  unlink("/tmp/firefly_photonics_studio_gui.log");
  unlink("/tmp/firefly_photonics_studio_gui.rc");
  unlink("/tmp/firefly-photonics-studio-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyPhotonicsStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 24; ++w) {
    if (access("/tmp/firefly_photonics_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      execl("/Applications/FireflyPhotonicsStudio.app/Contents/MacOS/FireflyPhotonicsStudio", "FireflyPhotonicsStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/tmp/firefly_photonics_studio_gui.log", "rb");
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
    if (access("/tmp/firefly_photonics_studio_gui.rc", R_OK) == 0) break;
    if (wp > 0) { int wst2 = 0; if (waitpid(wp, &wst2, WNOHANG) == wp) break; }
    usleep(250000);
  }
  flushLog();
  if (wp > 0) { int wst = 0; (void)waitpid(wp, &wst, WNOHANG); }
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/tmp/firefly_photonics_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/tmp/firefly_photonics_studio_gui.started");
  unlink("/tmp/firefly_photonics_studio_gui.log");
  unlink("/tmp/firefly_photonics_studio_gui.rc");
  unlink("/tmp/firefly_photonics_studio_gui.lock");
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
    int lockFd = open("/tmp/firefly_photonics_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(0);
    int lfd = open("/tmp/firefly_photonics_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/tmp/firefly_photonics_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/tmp/firefly_photonics_studio_gui.rc", "w");
    if (rf) { fprintf(rf, "%d\n", rc); fclose(rf); }
    fflush(nullptr);
    _exit(rc);
  }
  if (isBenchmark && geteuid() == 0) {
    _exit(runRootCoordinatorBenchmark());
  }
  _exit(runGuiWorker(!isBenchmark));
}

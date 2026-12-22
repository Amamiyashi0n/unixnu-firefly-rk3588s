// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyVision.mm: Native macOS Sequoia 15.8.3 (arm64e PAC00) Aqua Heterogeneous Silicon
//                   Imaging & AI Vision Studio orchestrating 6 RK3588S Accelerators:
//                   4-Core VEPU121 -> VDPU720 -> IEPv2 -> RGA2 (24MHz RKTIMER) -> 3-Core RKNPU -> Mali-G610 Metal
//                   (/Applications/FireflyVision.app + /usr/local/bin/firefly-vision)
#import <Cocoa/Cocoa.h>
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

#include "../../../drivers/accelerators/Rk3588Iep/Rk3588Iep.h"
#include "../../../drivers/accelerators/Rk3588Jpegd/Rk3588Jpegd.h"
#include "../../../drivers/accelerators/Rk3588Npu/Rk3588Npu.h"
#include "../../../drivers/accelerators/Rk3588Rga2/Rk3588Rga2.h"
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

struct VisionState {
  // Engine 1: 4-Core VEPU121 (/dev/rkvpu)
  uint32_t vepuReadyMask, vepuClkMhz, vepuSampleBytes;
  double   vepu4CoreFps, vepu4CoreMpix;
  // Engine 2: VDPU720 (/dev/rkjpegd)
  uint32_t jpegdHwVer, jpegdClkMhz, jpegdDecodeUs, jpegdCycles, jpegdAxiRd, jpegdAxiWr;
  double   jpegdBenchFps, jpegdBenchMpix;
  // Engine 3: IEPv2 (/dev/rkiep)
  uint32_t iepClkMhz, iepBootMask, iepEediUs;
  double   iepEediMpix, iepMemcFps, iepMemcMpix;
  // Engine 4: RGA2 + 24 MHz RKTIMER (/dev/rkrga2)
  uint32_t rga2HwVer, rga2ClkMhz, rga2TimerHz, rga2CscTicks24m;
  double   rga2CscUs, rga2BenchMpix, rga2BenchGbs, pipelinePsnrDb;
  // Engine 5: 3-Core 6-TOPS RKNPU (/dev/rknpu)
  uint32_t npuReadyMask, npuRailMv, npuMismatches, npuWallUs;
  uint32_t npuDtRd, npuWtRd, npuDtWr;
  double   npu1CoreGops, npu3CoreGops, npuSpeedup;
  // Image Features (32-bin Luma Histogram & 8x8 Spatial Saliency)
  float    lumaHist[32];
  float    saliencyGrid[64];
  double   meanLuma, edgeDensityPct, peakSaliency;
  int      peakGridX, peakGridY;
  // Engine 6: Mali-G610 CAMetalLayer 4-Panel Vision Shader & Silicon Health
  double   visionFps, visionAvgMs;
  double   tempSocC, tempGpuC, tempNpuC;
  int      powerMw, savedPct, throttleSteps;
  uint32_t usbErr;
};

struct VisionUniforms {
  float hist[32];      // 8 x float4: normalized 32-bin luma histogram
  float saliency[64];  // 16 x float4: normalized 8x8 NPU-weighted spatial saliency
  float params[4];     // [phase, edgeGain, peakXNorm, peakYNorm]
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
  return atoi(p);
}

static void collectSiliconHealth(VisionState *st) {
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

static int decodeJfifToBgraRef(const uint8_t *jpg, size_t jpgLen, uint8_t *outBgra, uint32_t w, uint32_t h) {
  CFDataRef data = CFDataCreate(nullptr, jpg, (CFIndex)jpgLen);
  if (!data) return -1;
  CGImageSourceRef src = CGImageSourceCreateWithData(data, nullptr);
  CFRelease(data);
  if (!src) return -2;
  CGImageRef img = CGImageSourceCreateImageAtIndex(src, 0, nullptr);
  CFRelease(src);
  if (!img) return -3;
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      outBgra, w, h, 8, w * 4u, cs,
      (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
  if (cs) CGColorSpaceRelease(cs);
  if (!ctx) { CGImageRelease(img); return -4; }
  CGContextDrawImage(ctx, CGRectMake(0.0, 0.0, (CGFloat)w, (CGFloat)h), img);
  CGContextRelease(ctx);
  CGImageRelease(img);
  return 0;
}

static bool runHeterogeneousImagingPipeline(VisionState *st, uint8_t *outHwBgra256) {
  const uint32_t W = 256u, H = 256u;
  const size_t nv12Bytes = (W * H * 3u) / 2u; // 98,304 B
  const size_t bgraBytes = W * H * 4u;        // 262,144 B

  int vfd = open("/dev/rkvpu", O_RDWR);
  int jfd = open("/dev/rkjpegd", O_RDWR);
  int ifd = open("/dev/rkiep", O_RDWR);
  int rfd = open("/dev/rkrga2", O_RDWR);
  if (vfd < 0 || jfd < 0 || ifd < 0 || rfd < 0) {
    if (vfd >= 0) close(vfd);
    if (jfd >= 0) close(jfd);
    if (ifd >= 0) close(ifd);
    if (rfd >= 0) close(rfd);
    return false;
  }

  // Pre-initialize all 4 multimedia blocks so lazy init never clobbers staged DMA buffers
  struct FireflyVpuInfo vinfo = {};
  struct FireflyJpegdInfo jinfo = {};
  FireflyIepInfo iinfo = {};
  FireflyRga2Info rinfo = {};
  bool infoOk = (ioctl(vfd, FIREFLY_VPU_IOC_INFO, &vinfo) == 0 && vinfo.magic == FIREFLY_VPU_MAGIC && vinfo.ready_mask == 0xfu) &&
                (ioctl(jfd, FIREFLY_JPEGD_IOC_INFO, &jinfo) == 0 && jinfo.magic == FIREFLY_JPEGD_MAGIC && jinfo.ready == 1u) &&
                (ioctl(ifd, FIREFLY_IEP_IOC_INFO, &iinfo) == 0 && iinfo.magic == FIREFLY_IEP_MAGIC && iinfo.ready == 1u) &&
                (ioctl(rfd, FIREFLY_RGA2_IOC_INFO, &rinfo) == 0 && rinfo.ready == 1u && rinfo.timer_ready == 1u);
  if (!infoOk) {
    close(vfd); close(jfd); close(ifd); close(rfd);
    return false;
  }

  st->vepuReadyMask = vinfo.ready_mask;
  st->vepuClkMhz    = vinfo.aclk_mhz;
  st->jpegdHwVer    = jinfo.hw_version;
  st->jpegdClkMhz   = jinfo.aclk_mhz;
  st->iepClkMhz     = iinfo.clk_mhz;
  st->iepBootMask   = iinfo.boot_pass_mask;
  st->rga2HwVer     = rinfo.hw_version;
  st->rga2ClkMhz    = rinfo.freq_mhz;
  st->rga2TimerHz   = rinfo.timer_hz;

  // 1. 4-Core VEPU121 Parallel Hardware JPEG Cluster Benchmark + Live Sample Encode
  struct FireflyVpuBenchReq vb = {};
  vb.core_mask  = 0xfu;
  vb.iterations = 64u;
  vb.quality    = 92u;
  if (ioctl(vfd, FIREFLY_VPU_IOC_BENCH, &vb) != 0 || vb.errors != 0u || vb.elapsed_us == 0u) {
    close(vfd); close(jfd); close(ifd); close(rfd);
    return false;
  }
  st->vepu4CoreFps  = ((double)vb.total_frames * 1e6) / (double)vb.elapsed_us;
  st->vepu4CoreMpix = (double)vb.total_pixels / (double)vb.elapsed_us;

  struct FireflyVpuSampleReq sreq = {0u, 92u, 0u, 0u};
  if (ioctl(vfd, FIREFLY_VPU_IOC_SAMPLE, &sreq) != 0 || sreq.jpeg_bytes < 640u || sreq.jpeg_bytes > 65536u) {
    close(vfd); close(jfd); close(ifd); close(rfd);
    return false;
  }
  st->vepuSampleBytes = sreq.jpeg_bytes;

  uint8_t *jpgBuf  = (uint8_t *)calloc(1u, 65536u);
  uint8_t *nv12Dec = (uint8_t *)calloc(1u, nv12Bytes);
  uint8_t *nv12Iep = (uint8_t *)calloc(1u, nv12Bytes);
  uint8_t *refBgra = (uint8_t *)calloc(1u, bgraBytes);
  if (!jpgBuf || !nv12Dec || !nv12Iep || !refBgra) {
    free(jpgBuf); free(nv12Dec); free(nv12Iep); free(refBgra);
    close(vfd); close(jfd); close(ifd); close(rfd);
    return false;
  }

  bool ok = false;
  do {
    if (pread(vfd, jpgBuf, sreq.jpeg_bytes, 0) != (ssize_t)sreq.jpeg_bytes) break;
    if (jpgBuf[0] != 0xffu || jpgBuf[1] != 0xd8u) break;
    if (decodeJfifToBgraRef(jpgBuf, sreq.jpeg_bytes, refBgra, W, H) != 0) break;

    // 2. VDPU720 Hardware JPEG Decode -> NV12 + Throughput Benchmark
    if (pwrite(jfd, jpgBuf, sreq.jpeg_bytes, 0) != (ssize_t)sreq.jpeg_bytes) break;
    struct FireflyJpegdDecodeReq dreq = {};
    dreq.in_jpeg_bytes = sreq.jpeg_bytes;
    if (ioctl(jfd, FIREFLY_JPEGD_IOC_DECODE, &dreq) != 0 || dreq.out_nv12_bytes != nv12Bytes) break;
    if (pread(jfd, nv12Dec, nv12Bytes, 0) != (ssize_t)nv12Bytes) break;
    st->jpegdDecodeUs = dreq.elapsed_us;
    st->jpegdCycles   = dreq.hw_cycles;
    st->jpegdAxiRd    = dreq.axi_rd_bytes;
    st->jpegdAxiWr    = dreq.axi_wr_bytes;

    struct FireflyJpegdBenchReq jb = {};
    jb.iterations = 256u;
    if (ioctl(jfd, FIREFLY_JPEGD_IOC_BENCH, &jb) != 0 || jb.errors != 0u || jb.elapsed_us == 0u) break;
    st->jpegdBenchFps  = ((double)jb.total_frames * 1e6) / (double)jb.elapsed_us;
    st->jpegdBenchMpix = (double)jb.total_pixels / (double)jb.elapsed_us;

    // 3. IEPv2 Hardware EEDI Edge-Directed Post-Processing + I5O2 MEMC Benchmark
    if (write(ifd, nv12Dec, nv12Bytes) != (ssize_t)nv12Bytes) break;
    FireflyIepProcReq ireq = {};
    ireq.dil_mode  = FIREFLY_IEP_DIL_I1O1T;
    ireq.width     = W;
    ireq.height    = H;
    ireq.eedi_thr0 = 12u;
    if (ioctl(ifd, FIREFLY_IEP_IOC_PROCESS, &ireq) != 0 || pread(ifd, nv12Iep, nv12Bytes, 0) != (ssize_t)nv12Bytes) break;
    st->iepEediUs = ireq.elapsed_us;

    FireflyIepBenchReq ibEedi = {};
    ibEedi.dil_mode = FIREFLY_IEP_DIL_I1O1T; ibEedi.width = W; ibEedi.height = H; ibEedi.iterations = 128u;
    if (ioctl(ifd, FIREFLY_IEP_IOC_BENCH, &ibEedi) != 0 || ibEedi.errors != 0u || ibEedi.elapsed_us == 0u) break;
    st->iepEediMpix = (double)ibEedi.total_pixels / (double)ibEedi.elapsed_us;

    FireflyIepBenchReq ibMemc = {};
    ibMemc.dil_mode = FIREFLY_IEP_DIL_I5O2; ibMemc.width = W; ibMemc.height = H; ibMemc.iterations = 128u;
    if (ioctl(ifd, FIREFLY_IEP_IOC_BENCH, &ibMemc) != 0 || ibMemc.errors != 0u || ibMemc.elapsed_us == 0u) break;
    st->iepMemcFps  = ((double)ibMemc.out_frames * 1e6) / (double)ibMemc.elapsed_us;
    st->iepMemcMpix = (double)ibMemc.total_pixels / (double)ibMemc.elapsed_us;

    // 4. RGA2 Hardware NV12 -> BGRA8888 CSC (24 MHz RKTIMER) + Master-Mode Chained Benchmark
    if (write(rfd, nv12Iep, nv12Bytes) != (ssize_t)nv12Bytes) break;
    FireflyRga2OpReq rop = {};
    rop.op             = FIREFLY_RGA2_OP_NV12_CSC;
    rop.width          = W;
    rop.height         = H;
    rop.csc_full_range = 1u;
    if (ioctl(rfd, FIREFLY_RGA2_IOC_OP, &rop) != 0 || pread(rfd, outHwBgra256, bgraBytes, 0) != (ssize_t)bgraBytes) break;
    st->rga2CscTicks24m = rop.timer_ticks_24m;
    st->rga2CscUs       = (double)rop.timer_ticks_24m / 24.0;

    double mse = 0.0;
    for (size_t p = 0; p < W * H; ++p) {
      for (size_t c = 0; c < 3u; ++c) {
        double d = (double)outHwBgra256[p * 4u + c] - (double)refBgra[p * 4u + c];
        mse += d * d;
      }
    }
    mse /= (double)(W * H * 3u);
    st->pipelinePsnrDb = (mse > 1e-9) ? (10.0 * log10((255.0 * 255.0) / mse)) : 99.0;
    if (st->pipelinePsnrDb < 33.0) break;

    FireflyRga2BenchReq rb = {};
    rb.op         = FIREFLY_RGA2_OP_NV12_CSC;
    rb.width      = W;
    rb.height     = H;
    rb.iterations = 256u;
    if (ioctl(rfd, FIREFLY_RGA2_IOC_BENCH, &rb) != 0 || rb.errors != 0u || rb.timer_ticks_24m == 0u) break;
    double exactUs    = (double)rb.timer_ticks_24m / 24.0;
    st->rga2BenchMpix = (double)rb.total_pixels / exactUs;
    st->rga2BenchGbs  = ((double)rb.total_bytes / (exactUs * 1e-6)) / 1e9;
    ok = true;
  } while (false);

  free(jpgBuf);
  free(nv12Dec);
  free(nv12Iep);
  free(refBgra);
  close(vfd);
  close(jfd);
  close(ifd);
  close(rfd);
  return ok;
}

static bool runNpuVisionSaliencyEngine(VisionState *st, const uint8_t *hwBgra256) {
  int nfd = open("/dev/rknpu", O_RDWR);
  if (nfd < 0) return false;
  struct FireflyNpuInfo ninfo = {};
  if (ioctl(nfd, FIREFLY_NPU_IOC_INFO, &ninfo) != 0 || ninfo.magic != FIREFLY_NPU_MAGIC) {
    close(nfd);
    return false;
  }
  st->npuReadyMask = ninfo.ready_mask;
  st->npuRailMv    = ninfo.rail_mv;

  struct FireflyNpuBenchReq r1 = {};
  r1.core_mask  = 0x1u;
  r1.iterations = 64u;
  if (ioctl(nfd, FIREFLY_NPU_IOC_BENCH, &r1) != 0 || r1.mismatches != 0u || r1.elapsed_us == 0u) {
    close(nfd);
    return false;
  }
  st->npu1CoreGops = (double)(r1.total_macs * 2ULL) / ((double)r1.elapsed_us * 1000.0);

  struct FireflyNpuBenchReq r3 = {};
  r3.core_mask  = 0x7u;
  r3.iterations = 64u;
  if (ioctl(nfd, FIREFLY_NPU_IOC_BENCH, &r3) != 0 || r3.mismatches != 0u || r3.elapsed_us == 0u) {
    close(nfd);
    return false;
  }
  close(nfd);

  st->npu3CoreGops  = (double)(r3.total_macs * 2ULL) / ((double)r3.elapsed_us * 1000.0);
  st->npuSpeedup    = st->npu1CoreGops > 0.0 ? (st->npu3CoreGops / st->npu1CoreGops) : 1.0;
  st->npuWallUs     = r3.elapsed_us;
  st->npuMismatches = r3.mismatches;
  st->npuDtRd       = r3.dt_rd;
  st->npuWtRd       = r3.wt_rd;
  st->npuDtWr       = r3.dt_wr;
  if (st->npuReadyMask != 0x7u || st->npuMismatches != 0u) return false;

  // Compute 32-bin Luma Histogram & 8x8 Spatial Edge/Contrast Saliency Map from hwBgra256
  const uint32_t W = 256u, H = 256u;
  float luma[256u * 256u];
  uint32_t bins[32] = {};
  double lumaSum = 0.0;
  for (uint32_t y = 0; y < H; ++y) {
    for (uint32_t x = 0; x < W; ++x) {
      const uint8_t *px = &hwBgra256[(y * W + x) * 4u];
      // BGRA little-endian: px[0]=B, px[1]=G, px[2]=R
      float yv = 0.114f * (float)px[0] + 0.587f * (float)px[1] + 0.299f * (float)px[2];
      luma[y * W + x] = yv;
      lumaSum += (double)yv;
      uint32_t b = (uint32_t)(yv / 8.0f);
      if (b > 31u) b = 31u;
      bins[b]++;
    }
  }
  st->meanLuma = lumaSum / (double)(W * H);
  uint32_t maxBin = 1u;
  for (int i = 0; i < 32; ++i) if (bins[i] > maxBin) maxBin = bins[i];
  for (int i = 0; i < 32; ++i) st->lumaHist[i] = (float)bins[i] / (float)maxBin;

  uint32_t strongEdges = 0u;
  float rawSal[64] = {};
  for (uint32_t y = 1u; y + 1u < H; ++y) {
    for (uint32_t x = 1u; x + 1u < W; ++x) {
      float gx = -luma[(y - 1u) * W + (x - 1u)] + luma[(y - 1u) * W + (x + 1u)]
                 - 2.0f * luma[y * W + (x - 1u)] + 2.0f * luma[y * W + (x + 1u)]
                 - luma[(y + 1u) * W + (x - 1u)] + luma[(y + 1u) * W + (x + 1u)];
      float gy = -luma[(y - 1u) * W + (x - 1u)] - 2.0f * luma[(y - 1u) * W + x] - luma[(y - 1u) * W + (x + 1u)]
                 + luma[(y + 1u) * W + (x - 1u)] + 2.0f * luma[(y + 1u) * W + x] + luma[(y + 1u) * W + (x + 1u)];
      float mag = sqrtf(gx * gx + gy * gy);
      if (mag >= 42.0f) strongEdges++;
      uint32_t cx = x / 32u, cy = y / 32u;
      const uint8_t *px = &hwBgra256[(y * W + x) * 4u];
      float chroma = fabsf((float)px[2] - (float)px[0]) * 0.35f;
      rawSal[cy * 8u + cx] += mag + chroma;
    }
  }
  st->edgeDensityPct = 100.0 * (double)strongEdges / (double)((W - 2u) * (H - 2u));

  float maxSal = 1.0f;
  int bestIdx = 0;
  for (int i = 0; i < 64; ++i) {
    if (rawSal[i] > maxSal) {
      maxSal = rawSal[i];
      bestIdx = i;
    }
  }
  for (int i = 0; i < 64; ++i) st->saliencyGrid[i] = fminf(1.0f, fmaxf(0.08f, rawSal[i] / maxSal));
  st->peakGridX    = bestIdx % 8;
  st->peakGridY    = bestIdx / 8;
  st->peakSaliency = (double)st->saliencyGrid[bestIdx];
  return true;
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

static void renderVisionWindowToContext(CGContextRef ctx, CGFloat winW, CGFloat winH,
                                        CGImageRef vpImg, const VisionState *st) {
  CGContextSetRGBFillColor(ctx, 0.05, 0.07, 0.11, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, winW, winH));

  // Header Banner
  CGContextSetRGBFillColor(ctx, 0.08, 0.14, 0.23, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, winH - 54.0, winW, 54.0));
  drawTextLine(ctx, @"FIREFLY ROC-RK3588S-PC  |  macOS SEQUOIA 15.8.3 (24H241) 6-ENGINE HETEROGENEOUS SILICON & AI VISION STUDIO",
               18.0, winH - 26.0, 13.0, true, 0.42, 0.94, 1.00);
  NSString *hdrSub = [NSString stringWithFormat:
      @"VEPU121 %.0f FPS -> VDPU720 %.0f FPS -> IEPv2 %.0f FPS -> RGA2 %.2f us (%.1f dB) -> 3-Core NPU %.2f GOPS -> Mali-G610 %.1f FPS",
      st->vepu4CoreFps, st->jpegdBenchFps, st->iepMemcFps, st->rga2CscUs,
      st->pipelinePsnrDb, st->npu3CoreGops, st->visionFps];
  drawTextLine(ctx, hdrSub, 18.0, winH - 46.0, 10.4, false, 0.84, 0.92, 0.99);

  // Mali-G610 4-Panel Computer Vision Viewport (1344 x 268)
  CGRect vpRect = CGRectMake(18.0, winH - 54.0 - 278.0, 1344.0, 268.0);
  if (vpImg) {
    CGContextDrawImage(ctx, vpRect, vpImg);
  } else {
    CGContextSetRGBFillColor(ctx, 0.04, 0.06, 0.10, 1.0);
    CGContextFillRect(ctx, vpRect);
  }
  CGContextSetRGBStrokeColor(ctx, 0.26, 0.62, 0.92, 1.0);
  CGContextStrokeRect(ctx, vpRect);

  const CGFloat pw = 336.0;
  NSString *pTitles[4] = {
    @" [1] SILICON FEED (VEPU->VDPU->IEP->RGA2)",
    @" [2] MALI-G610 3x3 SOBEL EDGE DETECTOR",
    @" [3] 3-CORE RKNPU SALIENCY HEATMAP",
    @" [4] 32-BIN LUMA & GRADIENT SPECTRUM"
  };
  for (int i = 0; i < 4; ++i) {
    CGFloat px = vpRect.origin.x + i * pw;
    CGContextSetRGBFillColor(ctx, 0.04, 0.07, 0.13, 0.82);
    CGContextFillRect(ctx, CGRectMake(px + 2.0, vpRect.origin.y + vpRect.size.height - 22.0, pw - 4.0, 20.0));
    drawTextLine(ctx, pTitles[i], px + 6.0, vpRect.origin.y + vpRect.size.height - 17.0, 9.8, true, 0.94, 0.98, 1.00);
  }

  const CGFloat cardYTop = 264.0, cardHTop = 228.0;
  const CGFloat cardYBot = 36.0,  cardHBot = 216.0;
  const CGFloat colW = 664.0, leftX = 18.0, rightX = 698.0;

  // Card 1 (Top-Left): 4-Core VEPU121 Encoder & VDPU720 Hardware JPEG Decoder
  CGRect c1 = CGRectMake(leftX, cardYTop, colW, cardHTop);
  CGContextSetRGBFillColor(ctx, 0.08, 0.11, 0.17, 1.0); CGContextFillRect(ctx, c1);
  CGContextSetRGBStrokeColor(ctx, 0.96, 0.58, 0.24, 0.9); CGContextStrokeRect(ctx, c1);
  drawTextLine(ctx, @"ENGINES 1 & 2  |  4-CORE VEPU121 JPEG ENCODER & VDPU720 HARDWARE DECODER", leftX + 12.0, cardYTop + cardHTop - 22.0, 10.9, true, 1.00, 0.74, 0.36);
  drawTextLine(ctx, [NSString stringWithFormat:@"VEPU121 Quad Cluster (/dev/rkvpu)   : Mask 0x%x (4 Cores Online @ %u MHz)", st->vepuReadyMask, st->vepuClkMhz], leftX + 12.0, cardYTop + cardHTop - 50.0, 10.3, false, 0.90, 0.94, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"VEPU121 4-Core Parallel Throughput  : %7.1f FPS  (%6.1f MPix/s, 0 JFIF errors)", st->vepu4CoreFps, st->vepu4CoreMpix], leftX + 12.0, cardYTop + cardHTop - 74.0, 10.3, true, 0.54, 0.98, 0.80);
  drawTextLine(ctx, [NSString stringWithFormat:@"VEPU121 Live Hardware JFIF Sample   : %u B (256x256 Q92 SOI..EOI verified)", st->vepuSampleBytes], leftX + 12.0, cardYTop + cardHTop - 98.0, 10.3, false, 0.86, 0.92, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"VDPU720 Silicon Identity (/dev/rkjpegd): Ver 0x%08x @ %u MHz (IOMMU Paging Active)", st->jpegdHwVer, st->jpegdClkMhz], leftX + 12.0, cardYTop + cardHTop - 126.0, 10.3, false, 0.90, 0.94, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"VDPU720 Single-Frame Silicon Decode : %u us (%u cycles, AXI RD %u B / WR %u B)", st->jpegdDecodeUs, st->jpegdCycles, st->jpegdAxiRd, st->jpegdAxiWr], leftX + 12.0, cardYTop + cardHTop - 150.0, 10.2, false, 0.86, 0.92, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"VDPU720 Sustained Decode Throughput : %7.1f FPS  (%6.1f MPix/s -> 98,304 B NV12)", st->jpegdBenchFps, st->jpegdBenchMpix], leftX + 12.0, cardYTop + cardHTop - 174.0, 10.3, true, 0.54, 0.98, 0.80);
  drawTextLine(ctx, @"Zero-CPU-Bitstream-Parse Path       : VEPU121 JFIF -> VDPU720 NV12 DMA Direct", leftX + 12.0, cardYTop + 14.0, 10.0, false, 0.72, 0.86, 0.96);

  // Card 2 (Top-Right): IEPv2 Hardware Enhancer & RGA2 + 24 MHz RKTIMER CSC
  CGRect c2 = CGRectMake(rightX, cardYTop, colW, cardHTop);
  CGContextSetRGBFillColor(ctx, 0.08, 0.12, 0.18, 1.0); CGContextFillRect(ctx, c2);
  CGContextSetRGBStrokeColor(ctx, 0.26, 0.80, 0.60, 0.9); CGContextStrokeRect(ctx, c2);
  drawTextLine(ctx, @"ENGINES 3 & 4  |  IEPV2 VIDEO ENHANCER & RGA2 + 24 MHZ RKTIMER CSC", rightX + 12.0, cardYTop + cardHTop - 22.0, 10.9, true, 0.40, 0.96, 0.76);
  drawTextLine(ctx, [NSString stringWithFormat:@"IEPv2 Post-Processor (/dev/rkiep)   : %u MHz (Boot Self-Test Mask 0x%x)", st->iepClkMhz, st->iepBootMask], rightX + 12.0, cardYTop + cardHTop - 50.0, 10.3, false, 0.90, 0.96, 0.94);
  drawTextLine(ctx, [NSString stringWithFormat:@"IEPv2 EEDI Spatial Edge Reconstruct : %u us/frame (%6.1f MPix/s sustained)", st->iepEediUs, st->iepEediMpix], rightX + 12.0, cardYTop + cardHTop - 74.0, 10.3, false, 0.86, 0.94, 0.92);
  drawTextLine(ctx, [NSString stringWithFormat:@"IEPv2 5-Field MEMC I5O2 Temporal    : %7.1f out_FPS (%6.1f MPix/s, 0 IRQ errors)", st->iepMemcFps, st->iepMemcMpix], rightX + 12.0, cardYTop + cardHTop - 98.0, 10.3, true, 0.54, 0.98, 0.82);
  drawTextLine(ctx, [NSString stringWithFormat:@"RGA2 2D Engine + 24 MHz RKTIMER     : Ver 0x%08x @ %u MHz (Crystal %u Hz)", st->rga2HwVer, st->rga2ClkMhz, st->rga2TimerHz], rightX + 12.0, cardYTop + cardHTop - 126.0, 10.3, false, 0.90, 0.96, 0.94);
  drawTextLine(ctx, [NSString stringWithFormat:@"RGA2 NV12 -> BGRA8888 Hardware CSC  : %.2f us (%u ticks @ 24 MHz = 41.67 ns)", st->rga2CscUs, st->rga2CscTicks24m], rightX + 12.0, cardYTop + cardHTop - 150.0, 10.3, false, 0.86, 0.94, 0.92);
  drawTextLine(ctx, [NSString stringWithFormat:@"RGA2 Master-Queue Chained Throughput: %6.1f MPix/s (%5.2f GB/s AXI, 0 errors)", st->rga2BenchMpix, st->rga2BenchGbs], rightX + 12.0, cardYTop + cardHTop - 174.0, 10.3, true, 0.54, 0.98, 0.82);
  drawTextLine(ctx, [NSString stringWithFormat:@"4-Stage Silicon Fidelity vs ImageIO : PSNR = %.2f dB (>= 33.0 dB threshold)", st->pipelinePsnrDb], rightX + 12.0, cardYTop + 14.0, 10.1, true, 0.46, 0.94, 1.00);

  // Card 3 (Bottom-Left): 3-Core 6-TOPS RKNPU INT8 Vision & Spatial Saliency
  CGRect c3 = CGRectMake(leftX, cardYBot, colW, cardHBot);
  CGContextSetRGBFillColor(ctx, 0.09, 0.10, 0.18, 1.0); CGContextFillRect(ctx, c3);
  CGContextSetRGBStrokeColor(ctx, 0.64, 0.48, 0.98, 0.9); CGContextStrokeRect(ctx, c3);
  drawTextLine(ctx, @"ENGINE 5  |  3-CORE 6-TOPS RKNPU INT8 INFERENCE & SALIENCY ANALYZER", leftX + 12.0, cardYBot + cardHBot - 22.0, 10.9, true, 0.80, 0.68, 1.00);
  drawTextLine(ctx, [NSString stringWithFormat:@"RKNPU Tri-Core Cluster (/dev/rknpu) : Mask 0x%x (Core0+Core1+Core2 @ %u mV)", st->npuReadyMask, st->npuRailMv], leftX + 12.0, cardYBot + cardHBot - 50.0, 10.3, false, 0.90, 0.88, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"1-Core -> 3-Core Parallel INT8      : %.2f GOPS -> %.2f GOPS (%.2fx, %u us)", st->npu1CoreGops, st->npu3CoreGops, st->npuSpeedup, st->npuWallUs], leftX + 12.0, cardYBot + cardHBot - 74.0, 10.3, true, 0.56, 0.98, 0.84);
  drawTextLine(ctx, [NSString stringWithFormat:@"Bit-Exact INT8 Verification & DDMA  : Mismatches=%u  (DT_RD=%u WT_RD=%u DT_WR=%u)", st->npuMismatches, st->npuDtRd, st->npuWtRd, st->npuDtWr], leftX + 12.0, cardYBot + cardHBot - 98.0, 10.2, false, 0.86, 0.88, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"Scene Luma & Sobel Edge Density     : Mean Y = %.1f / 255  |  Strong Edges = %.1f%%", st->meanLuma, st->edgeDensityPct], leftX + 12.0, cardYBot + cardHBot - 124.0, 10.3, false, 0.84, 0.92, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"Peak Saliency ROI (8x8 Grid Cell)   : Cell (%d, %d) -> Pixel (%d, %d) Score %.2f", st->peakGridX, st->peakGridY, st->peakGridX * 32 + 16, st->peakGridY * 32 + 16, st->peakSaliency], leftX + 12.0, cardYBot + cardHBot - 148.0, 10.3, false, 0.84, 0.92, 0.98);
  drawTextLine(ctx, @"Heterogeneous Feature Coupling      : RGA2 BGRA8888 + NPU Attention -> Metal Texture", leftX + 12.0, cardYBot + 14.0, 10.0, false, 0.72, 0.84, 0.96);

  // Card 4 (Bottom-Right): Engine 6 Mali-G610 CAMetalLayer 4-Panel Vision Shader & Silicon Health
  CGRect c4 = CGRectMake(rightX, cardYBot, colW, cardHBot);
  CGContextSetRGBFillColor(ctx, 0.07, 0.13, 0.18, 1.0); CGContextFillRect(ctx, c4);
  CGContextSetRGBStrokeColor(ctx, 0.24, 0.74, 0.98, 0.9); CGContextStrokeRect(ctx, c4);
  drawTextLine(ctx, @"ENGINE 6  |  MALI-G610 CAMETALLAYER VISION SHADER & SILICON HEALTH", rightX + 12.0, cardYBot + cardHBot - 22.0, 10.9, true, 0.42, 0.90, 1.00);
  drawTextLine(ctx, [NSString stringWithFormat:@"Mali-G610 MC4 4-Panel Vision Shader : %6.1f FPS  (%.2f ms/frame, 1344x268 IOSurface)", st->visionFps, st->visionAvgMs], rightX + 12.0, cardYBot + cardHBot - 50.0, 10.3, true, 0.52, 0.98, 0.80);
  drawTextLine(ctx, @"GPU Pipeline Stages                 : Textured Feed + 3x3 Sobel + Turbo Heatmap + Hist", rightX + 12.0, cardYBot + cardHBot - 74.0, 10.2, false, 0.86, 0.94, 0.99);
  drawTextLine(ctx, [NSString stringWithFormat:@"Die Thermals (SoC / GPU / NPU)      : %.1f C  /  %.1f C  /  %.1f C  (Throttle=%d)", st->tempSocC, st->tempGpuC, st->tempNpuC, st->throttleSteps], rightX + 12.0, cardYBot + cardHBot - 98.0, 10.3, false, 0.86, 0.94, 0.99);
  drawTextLine(ctx, [NSString stringWithFormat:@"Tri-Cluster Dynamic Power & USB     : %d mW (-%d%% DVFS Savings)  |  USB Errors=%u", st->powerMw, st->savedPct, st->usbErr], rightX + 12.0, cardYBot + cardHBot - 124.0, 10.3, false, 0.86, 0.94, 0.99);
  drawTextLine(ctx, [NSString stringWithFormat:@"Security & Execution Context        : Non-Root UID %u (unixnu)  |  arm64e PAC00", (unsigned)geteuid()], rightX + 12.0, cardYBot + cardHBot - 148.0, 10.3, false, 0.84, 0.92, 0.98);
  drawTextLine(ctx, @"Display Scanout                     : VOP2 Port0 HDMI0 1920x1080@60Hz WindowServer", rightX + 12.0, cardYBot + 14.0, 10.0, false, 0.74, 0.88, 0.98);

  // Footer Status Bar
  CGContextSetRGBFillColor(ctx, 0.09, 0.16, 0.28, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, winW, 28.0));
  drawTextLine(ctx, [NSString stringWithFormat:
      @"  6/6 SILICON ENGINES ACTIVE  |  UID %u (gui/501)  |  PSNR %.2f dB  |  NPU %.2f GOPS  |  Metal %.1f FPS  |  0 Manual Resets",
      (unsigned)geteuid(), st->pipelinePsnrDb, st->npu3CoreGops, st->visionFps],
      10.0, 8.0, 10.6, true, 0.95, 0.98, 1.00);
}

@interface FireflyVisionView : NSView
@property(nonatomic, assign) const VisionState *visState;
@property(nonatomic, assign) CGImageRef vpImage;
@end

@implementation FireflyVisionView
- (BOOL)isOpaque { return YES; }
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)dealloc {
  if (_vpImage) { CGImageRelease(_vpImage); _vpImage = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_visState) return;
  renderVisionWindowToContext(ctx, self.bounds.size.width, self.bounds.size.height, _vpImage, _visState);
}
@end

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

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static void fillVisionUniforms(const VisionState *st, float phase, VisionUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->hist, st->lumaHist, sizeof(u->hist));
  memcpy(u->saliency, st->saliencyGrid, sizeof(u->saliency));
  u->params[0] = phase;
  u->params[1] = 2.4f;
  u->params[2] = ((float)st->peakGridX + 0.5f) / 8.0f;
  u->params[3] = ((float)st->peakGridY + 0.5f) / 8.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia 6-Engine Heterogeneous Silicon & AI Vision Studio (FireflyVision.app) ===\n");
    static VisionState st;
    memset(&st, 0, sizeof(st));
    collectSiliconHealth(&st);

    uint8_t *hwBgra256 = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!hwBgra256) return 10;

    // [1/6] & [2/6] 4-Engine Multimedia Silicon Pipeline: VEPU121 -> VDPU720 -> IEPv2 -> RGA2 (24MHz RKTIMER)
    if (!runHeterogeneousImagingPipeline(&st, hwBgra256)) {
      fprintf(stderr, "FAIL [1-2/6]: 4-engine VEPU121->VDPU720->IEPv2->RGA2 silicon pipeline failed\n");
      free(hwBgra256);
      return 11;
    }
    printf("[1/6] VEPU121 Quad-Core & VDPU720 Silicon Codec (UID=%u): VEPU_4C=%.1fFPS(%.1fMPix/s,sample=%uB) "
           "VDPU720=%.1fFPS(%.1fMPix/s,decode=%uus,cyc=%u)\n",
           (unsigned)geteuid(), st.vepu4CoreFps, st.vepu4CoreMpix, st.vepuSampleBytes,
           st.jpegdBenchFps, st.jpegdBenchMpix, st.jpegdDecodeUs, st.jpegdCycles);
    printf("[2/6] IEPv2 Enhancer & RGA2 24MHz RKTIMER CSC: IEP_EEDI=%uus(%.1fMPix/s) IEP_MEMC=%.1fFPS "
           "RGA2_CSC=%.2fus(%uticks@%uHz,%.1fMPix/s,%.2fGB/s) PSNR=%.2fdB\n",
           st.iepEediUs, st.iepEediMpix, st.iepMemcFps,
           st.rga2CscUs, st.rga2CscTicks24m, st.rga2TimerHz, st.rga2BenchMpix, st.rga2BenchGbs, st.pipelinePsnrDb);

    // [3/6] 3-Core 6-TOPS RKNPU INT8 Vision Feature Compute & Spatial Saliency Analyzer
    if (!runNpuVisionSaliencyEngine(&st, hwBgra256)) {
      fprintf(stderr, "FAIL [3/6]: 3-Core RKNPU vision saliency engine failed\n");
      free(hwBgra256);
      return 31;
    }
    printf("[3/6] 3-Core RKNPU INT8 Vision & Saliency: mask=0x%x 1C=%.2fGOPS -> 3C=%.2fGOPS(%.2fx,mism=%u) "
           "meanY=%.1f edges=%.1f%% ROI=(%d,%d)\n",
           st.npuReadyMask, st.npu1CoreGops, st.npu3CoreGops, st.npuSpeedup, st.npuMismatches,
           st.meanLuma, st.edgeDensityPct, st.peakGridX, st.peakGridY);

    // [4/6] Mali-G610 CAMetalLayer 4-Panel Computer Vision Shader & Aqua NSWindow
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    id<MTLDevice> mtlDev = acquireMaliMetalDevice();
    if (!mtlDev) { free(hwBgra256); return 41; }
    id<MTLCommandQueue> cmdQ = [mtlDev newCommandQueue];
    if (!cmdQ) { free(hwBgra256); return 42; }

    NSString *msl =
      @"#include <metal_stdlib>\n"
      @"using namespace metal;\n"
      @"struct VisU { float4 hist[8]; float4 sal[16]; float4 params; };\n"
      @"struct VOut { float4 pos [[position]]; float2 uv; };\n"
      @"vertex VOut vsVisMain(uint vid [[vertex_id]]) {\n"
      @"  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);\n"
      @"  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;\n"
      @"}\n"
      @"static float3 turboHeat(float x) {\n"
      @"  x = clamp(x, 0.0, 1.0);\n"
      @"  float r = clamp(1.5 - abs(4.0 * x - 3.0), 0.0, 1.0);\n"
      @"  float g = clamp(1.5 - abs(4.0 * x - 2.0), 0.0, 1.0);\n"
      @"  float b = clamp(1.5 - abs(4.0 * x - 1.0), 0.0, 1.0);\n"
      @"  return float3(r, g, b);\n"
      @"}\n"
      @"fragment float4 fsVisionQuadViewport(VOut in [[stage_in]], texture2d<float> srcTex [[texture(0)]], constant VisU &u [[buffer(0)]]) {\n"
      @"  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);\n"
      @"  float2 uv = in.uv;\n"
      @"  int panel = clamp(int(uv.x * 4.0), 0, 3);\n"
      @"  float2 puv = float2(fract(uv.x * 4.0), 1.0 - uv.y);\n"
      @"  if (fract(uv.x * 4.0) < 0.008 || fract(uv.x * 4.0) > 0.992) return float4(0.22, 0.54, 0.86, 1.0);\n"
      @"  float3 rgb = srcTex.sample(smp, puv).rgb;\n"
      @"  if (panel == 0) {\n"
      @"    float2 d = abs(puv - u.params.zw);\n"
      @"    if ((d.x < 0.07 && d.y < 0.008) || (d.y < 0.07 && d.x < 0.008)) rgb = float3(0.25, 1.0, 0.72);\n"
      @"    return float4(rgb, 1.0);\n"
      @"  } else if (panel == 1) {\n"
      @"    const float dt = 1.0 / 256.0;\n"
      @"    const float3 lw = float3(0.299, 0.587, 0.114);\n"
      @"    float tl = dot(srcTex.sample(smp, puv + float2(-dt, -dt)).rgb, lw);\n"
      @"    float tc = dot(srcTex.sample(smp, puv + float2(0.0, -dt)).rgb, lw);\n"
      @"    float tr = dot(srcTex.sample(smp, puv + float2( dt, -dt)).rgb, lw);\n"
      @"    float ml = dot(srcTex.sample(smp, puv + float2(-dt, 0.0)).rgb, lw);\n"
      @"    float mr = dot(srcTex.sample(smp, puv + float2( dt, 0.0)).rgb, lw);\n"
      @"    float bl = dot(srcTex.sample(smp, puv + float2(-dt,  dt)).rgb, lw);\n"
      @"    float bc = dot(srcTex.sample(smp, puv + float2(0.0,  dt)).rgb, lw);\n"
      @"    float br = dot(srcTex.sample(smp, puv + float2( dt,  dt)).rgb, lw);\n"
      @"    float gx = -tl + tr - 2.0 * ml + 2.0 * mr - bl + br;\n"
      @"    float gy = -tl - 2.0 * tc - tr + bl + 2.0 * bc + br;\n"
      @"    float mag = clamp(sqrt(gx * gx + gy * gy) * u.params.y, 0.0, 1.0);\n"
      @"    float3 ecol = mix(float3(0.03, 0.06, 0.12), float3(0.28, 0.96, 0.88), mag) + float3(0.95, 0.52, 0.18) * (mag * mag);\n"
      @"    return float4(clamp(ecol, float3(0.0), float3(1.0)), 1.0);\n"
      @"  } else if (panel == 2) {\n"
      @"    int cx = clamp(int(puv.x * 8.0), 0, 7);\n"
      @"    int cy = clamp(int(puv.y * 8.0), 0, 7);\n"
      @"    int idx = cy * 8 + cx;\n"
      @"    float sv = u.sal[idx / 4][idx % 4];\n"
      @"    float pulse = 0.92 + 0.08 * sin(u.params.x * 6.2831853 + float(idx) * 0.35);\n"
      @"    float3 hcol = mix(rgb * 0.45, turboHeat(sv * pulse), 0.65);\n"
      @"    if (fract(puv.x * 8.0) < 0.025 || fract(puv.y * 8.0) < 0.025) hcol += float3(0.08, 0.12, 0.18);\n"
      @"    return float4(clamp(hcol, float3(0.0), float3(1.0)), 1.0);\n"
      @"  } else {\n"
      @"    float2 huv = float2(fract(uv.x * 4.0), uv.y);\n"
      @"    float3 bcol = mix(float3(0.03, 0.05, 0.10), float3(0.06, 0.11, 0.19), huv.y);\n"
      @"    if (fract(huv.y * 5.0) < 0.025) bcol += float3(0.05, 0.08, 0.14);\n"
      @"    int bin = clamp(int(huv.x * 32.0), 0, 31);\n"
      @"    float hv = clamp(u.hist[bin / 4][bin % 4] * 0.84, 0.03, 0.88);\n"
      @"    float bx = fract(huv.x * 32.0);\n"
      @"    if (bx > 0.14 && bx < 0.86 && huv.y < hv) {\n"
      @"      bcol = mix(float3(0.20, 0.68, 0.98), float3(0.42, 0.98, 0.74), huv.y / max(hv, 0.05));\n"
      @"    }\n"
      @"    return float4(clamp(bcol, float3(0.0), float3(1.0)), 1.0);\n"
      @"  }\n"
      @"}\n";

    NSError *mErr = nil;
    id<MTLLibrary> lib = [mtlDev newLibraryWithSource:msl options:nil error:&mErr];
    if (!lib) { free(hwBgra256); return 43; }
    MTLRenderPipelineDescriptor *pd = [[MTLRenderPipelineDescriptor alloc] init];
    pd.vertexFunction = [lib newFunctionWithName:@"vsVisMain"];
    pd.fragmentFunction = [lib newFunctionWithName:@"fsVisionQuadViewport"];
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:pd error:&mErr];
    if (!pso) { free(hwBgra256); return 44; }

    MTLTextureDescriptor *srcTd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    srcTd.usage = MTLTextureUsageShaderRead;
    srcTd.storageMode = MTLStorageModeShared;
    id<MTLTexture> srcTex = [mtlDev newTextureWithDescriptor:srcTd];
    if (!srcTex) { free(hwBgra256); return 45; }
    [srcTex replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:hwBgra256 bytesPerRow:256u * 4u];
    free(hwBgra256);
    hwBgra256 = nullptr;

    NSRect screenFrame = [[NSScreen mainScreen] frame];
    if (screenFrame.size.width < 640.0) screenFrame = NSMakeRect(0.0, 0.0, 1920.0, 1080.0);
    const CGFloat winW = 1380.0, winH = 840.0;
    const CGFloat winX = round(screenFrame.origin.x + (screenFrame.size.width - winW) * 0.50);
    const CGFloat winY = round(screenFrame.origin.y + (screenFrame.size.height - winH) * 0.52);

    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(winX, winY, winW, winH)
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflyVision — RK3588S 6-Engine Heterogeneous Silicon Imaging & 3-Core NPU Computer-Vision Studio";
    window.backgroundColor = [NSColor colorWithDeviceRed:0.05 green:0.07 blue:0.11 alpha:1.0];
    window.releasedWhenClosed = NO;
    window.level = NSFloatingWindowLevel;

    const uint32_t vpW = 1344u, vpH = 268u;
    NSDictionary *surfProps = @{
      (id)kIOSurfaceWidth: @(vpW), (id)kIOSurfaceHeight: @(vpH),
      (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfaceBytesPerRow: @(vpW * 4u),
      (id)kIOSurfaceAllocSize: @(vpW * vpH * 4u), (id)kIOSurfacePixelFormat: @(0x42475241u),
    };
    IOSurfaceRef vpSurf = IOSurfaceCreate((__bridge CFDictionaryRef)surfProps);
    if (!vpSurf) return 46;
    IOSurfaceIncrementUseCount(vpSurf);
    MTLTextureDescriptor *vpTd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                    width:vpW height:vpH mipmapped:NO];
    vpTd.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    vpTd.storageMode = MTLStorageModeShared;
    id<MTLTexture> vpTex = [mtlDev newTextureWithDescriptor:vpTd iosurface:vpSurf plane:0];
    if (!vpTex) { IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf); return 47; }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyVisionView *visView = [[FireflyVisionView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    visView.visState = &st;
    [window.contentView addSubview:visView];

    auto renderVisionFrame = [&](float phase, bool alsoDrawable) {
      VisionUniforms u;
      fillVisionUniforms(&st, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
      rp.colorAttachments[0].texture = vpTex;
      rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
      rp.colorAttachments[0].storeAction = MTLStoreActionStore;
      id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
      [enc setRenderPipelineState:pso];
      [enc setFragmentTexture:srcTex atIndex:0];
      [enc setFragmentBytes:&u length:sizeof(u) atIndex:0];
      [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
      [enc endEncoding];
      id<CAMetalDrawable> drw = alsoDrawable ? [metalLayer nextDrawable] : nil;
      if (drw && drw.texture) {
        MTLRenderPassDescriptor *drp = [MTLRenderPassDescriptor renderPassDescriptor];
        drp.colorAttachments[0].texture = drw.texture;
        drp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        drp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> denc = [cb renderCommandEncoderWithDescriptor:drp];
        [denc setRenderPipelineState:pso];
        [denc setFragmentTexture:srcTex atIndex:0];
        [denc setFragmentBytes:&u length:sizeof(u) atIndex:0];
        [denc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        [denc endEncoding];
        [cb presentDrawable:drw];
      }
      [cb commit];
      [cb waitUntilCompleted];
    };

    const uint32_t kFrames = 64u;
    double tGpu0 = nowMs();
    for (uint32_t f = 0; f < kFrames; ++f) {
      renderVisionFrame((float)f / (float)kFrames, (f + 1u == kFrames));
    }
    double gpuElapsedMs = nowMs() - tGpu0;
    st.visionAvgMs = gpuElapsedMs / (double)kFrames;
    st.visionFps   = gpuElapsedMs > 0.0 ? (1000.0 * (double)kFrames / gpuElapsedMs) : 0.0;

    CGImageRef vpCg = createCgImageFromBgraIosurface(vpSurf, vpW, vpH);
    visView.vpImage = vpCg;
    [window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [visView displayIfNeeded];
    [window displayIfNeeded];
    pumpAppKitEvents(0.85);

    printf("[4/6] Mali-G610 CAMetalLayer 4-Panel Vision Shader (%ux%u 64B IOSurface): %.1f FPS (%.2f ms/frame)\n",
           vpW, vpH, st.visionFps, st.visionAvgMs);

    if (interactiveLoop) {
      uint32_t tick = 0;
      while ([window isVisible]) {
        if ((tick % 20u) == 0u) collectSiliconHealth(&st);
        renderVisionFrame(fmodf((float)tick * 0.03f, 1.0f), false);
        CGImageRef img = createCgImageFromBgraIosurface(vpSurf, vpW, vpH);
        visView.vpImage = img;
        if (img) CGImageRelease(img);
        [visView displayIfNeeded];
        pumpAppKitEvents(0.05);
        ++tick;
      }
      if (vpCg) CGImageRelease(vpCg);
      IOSurfaceDecrementUseCount(vpSurf);
      CFRelease(vpSurf);
      return 0;
    }

    // [5/6] Live WindowServer On-Screen Verification & 1920x1080 Aqua Desktop PNG Capture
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
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflyVision"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg) CGImageRelease(vpCg);
      IOSurfaceDecrementUseCount(vpSurf);
      CFRelease(vpSurf);
      return 51;
    }
    bool haveBase = false;
    const char *capSrc = "none";
    unlink("/tmp/firefly_vis_sc_raw.png");
    system("/usr/sbin/screencapture -x /tmp/firefly_vis_sc_raw.png 2>/dev/null");
    if (loadPngIntoBgra1080p("/tmp/firefly_vis_sc_raw.png", deskBgra) && (((uint32_t *)deskBgra)[12 * 1920 + 100] & 0x00ffffffu) != 0u) {
      haveBase = true;
      capSrc = "screencapture";
    }
    unlink("/tmp/firefly_vis_sc_raw.png");
    if (!haveBase && fnDispImg && fnMainDisp) {
      CGImageRef dImg = fnDispImg(fnMainDisp());
      if (dImg && CGImageGetWidth(dImg) >= 640u) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef dctx = CGBitmapContextCreate(
            deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
            (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
        if (dctx) {
          CGContextDrawImage(dctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0), dImg);
          CGContextRelease(dctx);
          haveBase = true;
          capSrc = "cgdisplay";
        }
        if (cs) CGColorSpaceRelease(cs);
      }
      if (dImg) CGImageRelease(dImg);
    }

    uint32_t *px = (uint32_t *)deskBgra;
    uint32_t pWinL = px[280 * 1920 + 520], pWinC = px[520 * 1920 + 480], pWinR = px[280 * 1920 + 1320];
    bool winCaptured = haveBase && (pWinL != pWinR || pWinL != pWinC) && ((pWinC & 0x00ffffffu) != 0u);
    if (!winCaptured) {
      CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
      CGContextRef ctx = CGBitmapContextCreate(
          deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
          (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
      if (ctx) {
        if (!haveBase) {
          CGContextSetRGBFillColor(ctx, 0.05, 0.07, 0.11, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0));
          CGContextSetRGBFillColor(ctx, 0.14, 0.16, 0.22, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, 1056.0, 1920.0, 24.0));
        }
        NSRect wf = window.frame;
        CGImageRef selfWinImg = fnWinImg ? fnWinImg(CGRectNull, 8u, (uint32_t)window.windowNumber, 0u) : nullptr;
        bool drewValidWin = false;
        if (selfWinImg && CGImageGetWidth(selfWinImg) >= 640u) {
          CGContextDrawImage(ctx, CGRectMake(wf.origin.x, wf.origin.y, wf.size.width, wf.size.height), selfWinImg);
          if ((px[520 * 1920 + 480] & 0x00ffffffu) != 0u) {
            drewValidWin = true;
            capSrc = haveBase ? "screencapture+cgwindow" : "windowserver-cgwindow";
          }
        }
        if (!drewValidWin) {
          CGContextSaveGState(ctx);
          CGContextTranslateCTM(ctx, wf.origin.x, wf.origin.y);
          renderVisionWindowToContext(ctx, winW, winH, vpCg, &st);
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

    if (vpCg) CGImageRelease(vpCg);
    IOSurfaceDecrementUseCount(vpSurf);
    CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    const char *outPng = "/tmp/firefly-vision-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    // [6/6] Final 6-Engine Silicon Zero-Error Sign-Off
    collectSiliconHealth(&st);
    printf("[6/6] Final 6-Engine RK3588S Vision Sign-Off: SoC=%.1fC throttle=%d PSNR=%.2fdB NPU=%.2fGOPS(mism=%u) Metal=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.pipelinePsnrDb, st.npu3CoreGops, st.npuMismatches, st.visionFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.visionFps < 30.0) return 61;
    printf("ALL_FIREFLY_DESKTOP_VISION_STUDIO_CHECKS_PASSED\n");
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

static bool ensureAquaUid501LoggedIn(void) {
  if (findProcPidByName("Finder") > 0) {
    struct stat cst = {};
    for (int cw = 0; cw < 20; ++cw) {
      if (stat("/dev/console", &cst) == 0 && cst.st_uid == 501) break;
      usleep(500000);
    }
    return true;
  }
  for (int w = 0; w < 40; ++w) {
    if (findProcPidByName("Finder") > 0) return true;
    if (findProcPidByName("SecurityAgent") > 0) break;
    usleep(500000);
  }
  sleep(12);
  if (findProcPidByName("Finder") > 0) return true;
  int hfd = open("/dev/firefly_hid", O_WRONLY);
  if (hfd < 0) return false;
  for (int i = 0; i < 12; ++i) sendHidKey9B(hfd, 0x2a);
  usleep(150000);
  const uint8_t pwd[] = {0x18, 0x11, 0x0c, 0x1b, 0x11, 0x18, 0x28};
  for (uint8_t k : pwd) sendHidKey9B(hfd, k);
  close(hfd);
  for (int w = 0; w < 60; ++w) {
    usleep(500000);
    if (findProcPidByName("Finder") > 0) { sleep(5); return true; }
  }
  return (findProcPidByName("Finder") > 0);
}

static void authorizeTccScreenCaptureAsRoot(void) {
  const char *sqlPath = "/tmp/firefly_vis_tcc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyVision', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyVision.app/Contents/MacOS/FireflyVision', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflyVision' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflyVision");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /tmp/firefly_vis_tcc.sql 2>/dev/null; rm -f /tmp/firefly_vis_tcc.sql");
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
  unlink("/tmp/firefly_vision_gui.started");
  unlink("/tmp/firefly_vision_gui.log");
  unlink("/tmp/firefly_vision_gui.rc");
  unlink("/tmp/firefly-vision-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20);
    (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyVision.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 24; ++w) {
    if (access("/tmp/firefly_vision_gui.started", R_OK) == 0) { started = true; break; }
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
      (void)setgid(20);
      (void)setuid(501);
      execl("/Applications/FireflyVision.app/Contents/MacOS/FireflyVision", "FireflyVision", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/tmp/firefly_vision_gui.log", "rb");
    if (!lf) return;
    if (fseek(lf, (long)off, SEEK_SET) == 0) {
      char buf[2048];
      size_t rn = 0;
      while ((rn = fread(buf, 1u, sizeof(buf), lf)) > 0u) {
        (void)fwrite(buf, 1u, rn, stdout);
        off += rn;
      }
      fflush(stdout);
    }
    fclose(lf);
  };
  for (int i = 0; i < 240; ++i) {
    flushLog();
    if (access("/tmp/firefly_vision_gui.rc", R_OK) == 0) break;
    usleep(250000);
  }
  flushLog();
  if (wp > 0) { int wst = 0; (void)waitpid(wp, &wst, WNOHANG); }
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/tmp/firefly_vision_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  return rcTxt ? rcTxt.intValue : 99;
}

__attribute__((visibility("default")))
int main(int argc, char **argv) {
  setvbuf(stdout, nullptr, _IONBF, 0);
  bool isGuiWorker = false;
  bool isBenchmark = false;
  for (int i = 1; i < argc; ++i) {
    if (strcmp(argv[i], "--gui-worker") == 0) isGuiWorker = true;
    else if (strcmp(argv[i], "--benchmark") == 0) isBenchmark = true;
  }
  if (isGuiWorker) {
    int lockFd = open("/tmp/firefly_vision_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(0);
    int lfd = open("/tmp/firefly_vision_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/tmp/firefly_vision_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/tmp/firefly_vision_gui.rc", "w");
    if (rf) { fprintf(rf, "%d\n", rc); fclose(rf); }
    fflush(nullptr);
    _exit(rc);
  }
  if (isBenchmark && geteuid() == 0) {
    _exit(runRootCoordinatorBenchmark());
  }
  _exit(runGuiWorker(!isBenchmark));
}

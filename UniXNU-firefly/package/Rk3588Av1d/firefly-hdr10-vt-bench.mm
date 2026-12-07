// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-hdr10-vt-bench.mm: Native 10-Bit HDR10 (BT.2020 / SMPTE ST 2084 PQ) Dual-Codec Hardware Decode,
//                            macOS Sequoia (arm64e PAC) In-Process VideoToolbox Hardware Codec Plugin Bridge,
//                            & Zero-Copy 4K 'x420' (P010) IOSurface -> Mali-G610 Metal/PanVK 1.4 HDR10 PQ Suite
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <ImageIO/ImageIO.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#import <VideoToolbox/VideoToolbox.h>
#import <IOKit/IOKitLib.h>
#include <objc/message.h>
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <time.h>

#include "FireflyVideoToolboxBridge.h"
#include "Rk3588Av1dStreams.inc"
#include "../Rk3588Vdec/Rk3588VdecHdr10Streams.inc"

extern "C" {
int firefly_hevc_ref_decode_gop_p010(const uint8_t *bs, size_t bs_len, uint32_t num_frames, uint32_t exp_w, uint32_t exp_h, uint16_t *out_p010_seq);
int firefly_dav1d_decode_ivf_p010(const uint8_t *ivf, size_t ivf_len, uint32_t exp_w, uint32_t exp_h, uint16_t *out_p010, int max_frames);
}

static uint32_t rdLe32(const uint8_t *p) {
  return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static size_t parseIvfFrames(const uint8_t *ivf, size_t len, const uint8_t **fPtrs, size_t *fLens, size_t maxF) {
  if (!ivf || len < 32u || memcmp(ivf, "DKIF", 4) != 0) return 0u;
  size_t pos = 32u, cnt = 0u;
  while (pos + 12u <= len && cnt < maxF) {
    uint32_t sz = rdLe32(ivf + pos);
    pos += 12u;
    if (pos + sz > len) break;
    fPtrs[cnt] = ivf + pos;
    fLens[cnt] = sz;
    ++cnt;
    pos += sz;
  }
  return cnt;
}

static size_t splitHevcAccessUnits(const uint8_t *bs, size_t len, const uint8_t **auPtrs, size_t *auLens, size_t maxAu) {
  const uint8_t *nalPtrs[64];
  size_t nalLens[64];
  const size_t n = fireflySplitAnnexBNalus(bs, len, nalPtrs, nalLens, 64u);
  size_t auCnt = 0;
  const uint8_t *curStart = nullptr;
  for (size_t i = 0; i < n && auCnt < maxAu; ++i) {
    const uint8_t *sc = nalPtrs[i] - ((nalPtrs[i] >= bs + 4 && nalPtrs[i][-4] == 0) ? 4 : 3);
    if (!curStart) curStart = sc;
    uint8_t nt = (nalPtrs[i][0] >> 1) & 0x3fu;
    if (nt < 32u) { // VCL NALU ends this single-slice AU
      const uint8_t *auEnd = nalPtrs[i] + nalLens[i];
      auPtrs[auCnt] = curStart;
      auLens[auCnt] = (size_t)(auEnd - curStart);
      ++auCnt;
      curStart = nullptr;
    }
  }
  return auCnt;
}

static void countP010DiffsAndLsb(const uint16_t *hw, const uint16_t *ref, size_t nSamples, size_t *outMism, size_t *outLsbNz) {
  size_t mism = 0, lsbNz = 0;
  for (size_t i = 0; i < nSamples; ++i) {
    if (hw[i] != ref[i]) ++mism;
    if (((hw[i] >> 6) & 0x3u) != 0u) ++lsbNz;
  }
  *outMism = mism;
  *outLsbNz = lsbNz;
}

static double calcPsnr8(const uint8_t *a, const uint8_t *b, size_t n) {
  double mse = 0.0;
  for (size_t i = 0; i < n; ++i) {
    double d = (double)a[i] - (double)b[i];
    mse += d * d;
  }
  mse /= (double)n;
  if (mse < 1e-9) return 99.0;
  return 10.0 * log10((255.0 * 255.0) / mse);
}

static void synthMoving4kNv12(uint8_t *nv12, uint32_t w, uint32_t h, uint32_t fidx) {
  uint8_t *yPlane = nv12;
  uint8_t *uvPlane = nv12 + (size_t)w * h;
  const int cx = (int)(w / 3u) + (int)(fidx * 72u);
  const int cy = (int)(h / 3u) + (int)(fidx * 40u);
  const int r2 = 260 * 260;
  for (uint32_t y = 0; y < h; ++y) {
    uint8_t *row = yPlane + (size_t)y * w;
    const int dy = (int)y - cy, dy2 = dy * dy;
    for (uint32_t x = 0; x < w; ++x) {
      uint32_t bar = (x * 8u) / w;
      uint8_t v = (uint8_t)(24u + bar * 24u + (((x >> 2) + (y >> 2)) & 31u));
      int dx = (int)x - cx;
      if (dx * dx + dy2 < r2) v = 232u;
      row[x] = v;
    }
  }
  for (uint32_t cy_i = 0; cy_i < h / 2u; ++cy_i) {
    uint8_t *uvRow = uvPlane + (size_t)cy_i * w;
    const int dy = (int)(cy_i * 2u) - cy, dy2 = dy * dy;
    for (uint32_t cx_i = 0; cx_i < w / 2u; ++cx_i) {
      uint32_t bar = (cx_i * 8u) / (w / 2u);
      uint8_t cb = (uint8_t)(72u + bar * 18u);
      uint8_t cr = (uint8_t)(200u - bar * 16u);
      int dx = (int)(cx_i * 2u) - cx;
      if (dx * dx + dy2 < r2) { cb = 90u; cr = 240u; }
      uvRow[cx_i * 2u + 0u] = cb;
      uvRow[cx_i * 2u + 1u] = cr;
    }
  }
}

static int saveBgraPng(const char *path, void *bgra, uint32_t w, uint32_t h) {
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      bgra, w, h, 8, w * 4u, cs,
      (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaPremultipliedFirst);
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

struct VtCaptureVec {
  CMSampleBufferRef sbufs[8];
  size_t            sbufCount;
  CVPixelBufferRef  pixBufs[8];
  size_t            pixCount;
};

static void vtEncOutCb(void *outputCallbackRefCon, void *sourceFrameRefCon,
                       OSStatus status, VTEncodeInfoFlags infoFlags, CMSampleBufferRef sampleBuffer) {
  (void)sourceFrameRefCon; (void)infoFlags;
  VtCaptureVec *cap = (VtCaptureVec *)outputCallbackRefCon;
  if (status == noErr && sampleBuffer && cap && cap->sbufCount < 8u) {
    cap->sbufs[cap->sbufCount++] = (CMSampleBufferRef)CFRetain(sampleBuffer);
  }
}

static void vtDecOutCb(void *decompressionOutputRefCon, void *sourceFrameRefCon,
                       OSStatus status, VTDecodeInfoFlags infoFlags, CVImageBufferRef imageBuffer,
                       CMTime pts, CMTime dur) {
  (void)sourceFrameRefCon; (void)infoFlags; (void)pts; (void)dur;
  VtCaptureVec *cap = (VtCaptureVec *)decompressionOutputRefCon;
  if (status == noErr && imageBuffer && cap && cap->pixCount < 8u) {
    cap->pixBufs[cap->pixCount++] = CVPixelBufferRetain(imageBuffer);
  }
}

@interface FireflyMaliPluginAlloc : NSObject
- (id)initWithAcceleratorPort:(unsigned)port;
@end

#include <mach-o/dyld.h>
#include <signal.h>
#include <sys/ucontext.h>

static volatile const char *gHdr10Step = "init";

static void fireflyFaultHandler(int sig, siginfo_t *si, void *uap) {
  ucontext_t *uc = (ucontext_t *)uap;
  uint64_t pc = uc && uc->uc_mcontext ? (uint64_t)__darwin_arm_thread_state64_get_pc(uc->uc_mcontext->__ss) : 0ULL;
  uint64_t lr = uc && uc->uc_mcontext ? (uint64_t)__darwin_arm_thread_state64_get_lr(uc->uc_mcontext->__ss) : 0ULL;
  uint64_t far = si ? (uint64_t)(uintptr_t)si->si_addr : 0ULL;
  uint64_t base = (uint64_t)(uintptr_t)_dyld_get_image_header(0);
  char buf[256];
  int n = snprintf(buf, sizeof(buf), "\n[FIREFLY_FAULT] sig=%d step=%s pc=0x%llx(off=0x%llx) lr=0x%llx far=0x%llx\n",
                   sig, gHdr10Step ? (const char *)gHdr10Step : "?",
                   (unsigned long long)pc, (unsigned long long)(pc - base),
                   (unsigned long long)lr, (unsigned long long)far);
  if (n > 0) (void)write(2, buf, (size_t)n);
  _exit(128 + sig);
}

static void installFireflyFaultHandler(void) {
  static bool installed = false;
  if (installed) return;
  installed = true;
  struct sigaction sa = {};
  sa.sa_sigaction = fireflyFaultHandler;
  sa.sa_flags = SA_SIGINFO;
  sigaction(SIGSEGV, &sa, nullptr);
  sigaction(SIGBUS,  &sa, nullptr);
  sigaction(SIGILL,  &sa, nullptr);
  sigaction(SIGABRT, &sa, nullptr);
}

static id<MTLDevice> acquireMaliMetalDevice(void) {
  gHdr10Step = "8.0_MTLCreateSystemDefaultDevice";
  id<MTLDevice> mtlDev = MTLCreateSystemDefaultDevice();
  if (!mtlDev) {
    gHdr10Step = "8.0_MTLCopyAllDevices";
    NSArray<id<MTLDevice>> *devs = MTLCopyAllDevices();
    if (devs.count > 0) mtlDev = devs.firstObject;
  }
  if (!mtlDev) {
    gHdr10Step = "8.0_dlopen_NativeMaliMetal";
    dlopen("/Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/NativeMaliMetal", RTLD_LAZY | RTLD_GLOBAL);
    Class devCls = NSClassFromString(@"NativeMaliMetalDevice");
    io_service_t accel = IOServiceGetMatchingService(MACH_PORT_NULL, IOServiceMatching("AGXAccelerator"));
    if (!accel) accel = IOServiceGetMatchingService(MACH_PORT_NULL, IOServiceMatching("IOAccelerator"));
    if (devCls && accel) {
      gHdr10Step = "8.0_initWithAcceleratorPort";
      mtlDev = (id<MTLDevice>)[(FireflyMaliPluginAlloc *)[devCls alloc] initWithAcceleratorPort:(unsigned)accel];
      IOObjectRelease(accel);
    }
  }
  return mtlDev;
}

static int runZeroCopy4kHdr10MaliBench(IOSurfaceRef x420Surf4k) {
  installFireflyFaultHandler();
  @autoreleasepool {
    if (!x420Surf4k || IOSurfaceGetPixelFormat(x420Surf4k) != 0x78343230u) {
      fprintf(stderr, "FAIL: invalid x420Surf4k\n");
      return -1;
    }
    IOSurfaceSetValue(x420Surf4k, CFSTR("IOSurfaceYCbCrMatrix"), CFSTR("ITU_R_2020"));
    IOSurfaceIncrementUseCount(x420Surf4k);
    IOSurfaceLock(x420Surf4k, kIOSurfaceLockReadOnly, nullptr);
    IOSurfaceUnlock(x420Surf4k, kIOSurfaceLockReadOnly, nullptr);

    id<MTLDevice> mtlDev = acquireMaliMetalDevice();
    if (!mtlDev) {
      fprintf(stderr, "FAIL: NativeMaliMetalDevice unavailable\n");
      IOSurfaceDecrementUseCount(x420Surf4k);
      return -2;
    }

    gHdr10Step = "8.1_newCommandQueue";
    id<MTLCommandQueue> cmdQ = [mtlDev newCommandQueue];
    if (!cmdQ) {
      fprintf(stderr, "FAIL: newCommandQueue nil\n");
      IOSurfaceDecrementUseCount(x420Surf4k);
      return -2;
    }
    NSError *err = nil;
    NSString *msl =
      @"#include <metal_stdlib>\n"
      @"using namespace metal;\n"
      @"struct VSOut { float4 pos [[position]]; float2 uv; };\n"
      @"vertex VSOut vsMain(uint vid [[vertex_id]]) {\n"
      @"  float2 p[3] = { float2(-1.0f, -1.0f), float2(3.0f, -1.0f), float2(-1.0f, 3.0f) };\n"
      @"  VSOut o; o.pos = float4(p[vid], 0.0f, 1.0f);\n"
      @"  o.uv = float2(0.5f * (p[vid].x + 1.0f), 0.5f * (1.0f - p[vid].y));\n"
      @"  return o;\n"
      @"}\n"
      @"fragment float4 fsHdr10PqToSdr(VSOut in [[stage_in]],\n"
      @"                               texture2d<float> hdrYcbcr10Tex [[texture(0)]]) {\n"
      @"  constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);\n"
      @"  float3 rgbPq = clamp(hdrYcbcr10Tex.sample(s, in.uv).rgb, float3(0.0f), float3(1.0f));\n"
      @"  // Algebraic SMPTE ST 2084 PQ EOTF -> Nits (rational/polynomial, zero transcendental pow)\n"
      @"  float3 e2 = rgbPq * rgbPq;\n"
      @"  float3 e4 = e2 * e2;\n"
      @"  float3 nits2020 = 10000.0f * (e4 * e2) / (1.0f + 0.85f * (1.0f - rgbPq));\n"
      @"  float3 lin2020 = nits2020 * (1.0f / 203.0f);\n"
      @"  float3 lin709 = max(float3(\n"
      @"     1.6604910f * lin2020.r - 0.5876411f * lin2020.g - 0.0728499f * lin2020.b,\n"
      @"    -0.1245505f * lin2020.r + 1.1328999f * lin2020.g - 0.0083494f * lin2020.b,\n"
      @"    -0.0181508f * lin2020.r - 0.1005789f * lin2020.g + 1.1187297f * lin2020.b), float3(0.0f));\n"
      @"  float3 tm = clamp((lin709 * (2.51f * lin709 + 0.03f)) / (lin709 * (2.43f * lin709 + 0.59f) + 0.14f), float3(0.0f), float3(1.0f));\n"
      @"  float3 srgb = sqrt(tm);\n"
      @"  return float4(srgb, 1.0f);\n"
      @"}\n";

    gHdr10Step = "8.2_newLibraryWithSource";
    id<MTLLibrary> lib = [mtlDev newLibraryWithSource:msl options:nil error:&err];
    if (!lib) {
      fprintf(stderr, "FAIL: HDR10 MSL compile: %s\n", (err && err.localizedDescription) ? (err.localizedDescription.UTF8String ?: "?") : "nil-err");
      IOSurfaceDecrementUseCount(x420Surf4k);
      return -3;
    }
    MTLRenderPipelineDescriptor *rpd = [[MTLRenderPipelineDescriptor alloc] init];
    rpd.vertexFunction = [lib newFunctionWithName:@"vsMain"];
    rpd.fragmentFunction = [lib newFunctionWithName:@"fsHdr10PqToSdr"];
    rpd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    gHdr10Step = "8.3_newRenderPipelineState";
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:rpd error:&err];
    if (!pso) {
      fprintf(stderr, "FAIL: HDR10 PSO: %s\n", (err && err.localizedDescription) ? (err.localizedDescription.UTF8String ?: "?") : "nil-err");
      IOSurfaceDecrementUseCount(x420Surf4k);
      return -4;
    }

    // MTLPixelFormatYCBCR10_420_2P = 505u: zero-copy in-place 10-bit biplanar 'x420' (R16G16_UINT planes + ITU_R_2020)
    MTLTextureDescriptor *hdrTd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:(MTLPixelFormat)505u width:3840 height:2160 mipmapped:NO];
    hdrTd.usage = MTLTextureUsageShaderRead;
    hdrTd.storageMode = MTLStorageModeShared;
    gHdr10Step = "8.4_newTexture505";
    id<MTLTexture> hdrTex = [mtlDev newTextureWithDescriptor:hdrTd iosurface:x420Surf4k plane:0];
    if (!hdrTex) {
      fprintf(stderr, "FAIL: x420 YCBCR10_420_2P (505) zero-copy import failed\n");
      IOSurfaceDecrementUseCount(x420Surf4k);
      return -5;
    }

    NSDictionary *outProps = @{
      (id)kIOSurfaceWidth: @1920, (id)kIOSurfaceHeight: @1080,
      (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfaceBytesPerRow: @(1920 * 4),
      (id)kIOSurfaceAllocSize: @(1920 * 1080 * 4), (id)kIOSurfacePixelFormat: @(0x42475241u),
    };
    IOSurfaceRef outSurf = IOSurfaceCreate((__bridge CFDictionaryRef)outProps);
    if (!outSurf) {
      fprintf(stderr, "FAIL: outSurf IOSurfaceCreate returned null\n");
      IOSurfaceDecrementUseCount(x420Surf4k);
      return -5;
    }
    IOSurfaceIncrementUseCount(outSurf);
    IOSurfaceLock(outSurf, 0, nullptr);
    IOSurfaceUnlock(outSurf, 0, nullptr);

    MTLTextureDescriptor *outTd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:1920 height:1080 mipmapped:NO];
    outTd.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    outTd.storageMode = MTLStorageModeShared;
    gHdr10Step = "8.5_newOutTexture";
    id<MTLTexture> outTex = [mtlDev newTextureWithDescriptor:outTd iosurface:outSurf plane:0];
    if (!outTex) {
      fprintf(stderr, "FAIL: outTex newTextureWithDescriptor returned nil\n");
      IOSurfaceDecrementUseCount(outSurf);
      CFRelease(outSurf);
      IOSurfaceDecrementUseCount(x420Surf4k);
      return -5;
    }

    {
      gHdr10Step = "8.6_draw";
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
      rp.colorAttachments[0].texture = outTex;
      rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
      rp.colorAttachments[0].storeAction = MTLStoreActionStore;
      id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
      [enc setRenderPipelineState:pso];
      [enc setFragmentTexture:hdrTex atIndex:0];
      [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
      [enc endEncoding]; [cb commit]; [cb waitUntilCompleted];
    }

    const unsigned kFrames = 64;
    const uint64_t t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    for (unsigned i = 0; i < kFrames; ++i) {
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
      rp.colorAttachments[0].texture = outTex;
      rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
      rp.colorAttachments[0].storeAction = MTLStoreActionStore;
      id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
      [enc setRenderPipelineState:pso];
      [enc setFragmentTexture:hdrTex atIndex:0];
      [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
      [enc endEncoding]; [cb commit]; [cb waitUntilCompleted];
    }
    const double totalMs = (double)(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - t0) / 1e6;
    const double avgMs   = totalMs / (double)kFrames;
    const double fps     = 1000.0 / avgMs;

    IOSurfaceLock(outSurf, kIOSurfaceLockReadOnly, nullptr);
    uint32_t *px = (uint32_t *)IOSurfaceGetBaseAddress(outSurf);
    size_t nonZero = 0, totalSamples = 0;
    for (size_t idx = 0; px && idx < 1920u * 1080u; idx += 32u) {
      ++totalSamples;
      if ((px[idx] & 0x00ffffffu) != 0u) ++nonZero;
    }
    uint32_t pxRampLow  = px ? px[540 * 1920 + 200] : 0u;
    uint32_t pxSunPeak  = px ? px[360 * 1920 + 700] : 0u;
    uint32_t pxRampHigh = px ? px[540 * 1920 + 1700] : 0u;
    int pngRc = px ? saveBgraPng("/tmp/firefly-4k-hdr10-x420-mali.png", px, 1920, 1080) : -1;
    IOSurfaceUnlock(outSurf, kIOSurfaceLockReadOnly, nullptr);
    IOSurfaceDecrementUseCount(outSurf);
    CFRelease(outSurf);
    IOSurfaceDecrementUseCount(x420Surf4k);

    printf("[8/9] Zero-Copy 4K 'x420' (YCBCR10_420_2P fmt=505 BT.2020) -> Mali-G610 Metal/PanVK HDR10 PQ->BT.709 ACES Present: %.1f FPS (%.2f ms/frame, %u frames) valid_px=%zu/%zu px=[0x%08x,0x%08x,0x%08x] png=%s\n",
           fps, avgMs, kFrames, nonZero, totalSamples, pxRampLow, pxSunPeak, pxRampHigh,
           pngRc == 0 ? "/tmp/firefly-4k-hdr10-x420-mali.png" : "ERR");
    fflush(stdout);
    return (nonZero * 100u >= totalSamples * 95u && pxRampLow != pxRampHigh && pngRc == 0) ? 0 : -6;
  }
}

static int runVt4kEncodeDecodeLoopback(CMVideoCodecType codec, CFStringRef encId, CFStringRef decId,
                                       const uint8_t *inSeq4k, double *outPsnr) {
  const uint32_t w = 3840u, h = 2160u;
  const size_t sz4k = (size_t)w * h * 3u / 2u;
  VtCaptureVec cap = {};

  NSMutableDictionary *encSpec = [NSMutableDictionary dictionary];
  encSpec[(__bridge NSString *)kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder] = @YES;
  encSpec[(__bridge NSString *)kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder] = @YES;
  if (encId) encSpec[(__bridge NSString *)kVTVideoEncoderList_EncoderID] = (__bridge NSString *)encId;

  VTCompressionSessionRef comp = nullptr;
  OSStatus st = VTCompressionSessionCreate(
      kCFAllocatorDefault, (int32_t)w, (int32_t)h, codec,
      (__bridge CFDictionaryRef)encSpec, nullptr, kCFAllocatorDefault,
      vtEncOutCb, &cap, &comp);
  if (st != noErr || !comp) { fprintf(stderr, "FAIL: VTCompressionSessionCreate(%u)=%d\n", (unsigned)codec, (int)st); return -1; }

  CFBooleanRef hwEnc = nullptr;
  VTSessionCopyProperty(comp, kVTCompressionPropertyKey_UsingHardwareAcceleratedVideoEncoder, kCFAllocatorDefault, &hwEnc);
  bool isHwEnc = (hwEnc == kCFBooleanTrue);
  if (hwEnc) CFRelease(hwEnc);

  for (uint32_t f = 0; f < 4u; ++f) {
    IOSurfaceRef surf = fireflyCreate420vSurface(inSeq4k + f * sz4k, w, h);
    CVPixelBufferRef pb = nullptr;
    CVPixelBufferCreateWithIOSurface(kCFAllocatorDefault, surf, nullptr, &pb);
    CFRelease(surf);
    CMTime pts = CMTimeMake((int64_t)f, 60);
    CMTime dur = CMTimeMake(1, 60);
    st = VTCompressionSessionEncodeFrame(comp, pb, pts, dur, nullptr, (void *)(uintptr_t)f, nullptr);
    CVPixelBufferRelease(pb);
    if (st != noErr) { VTCompressionSessionInvalidate(comp); CFRelease(comp); return -2; }
  }
  VTCompressionSessionCompleteFrames(comp, kCMTimeInvalid);
  VTCompressionSessionInvalidate(comp);
  CFRelease(comp);
  if (!isHwEnc || cap.sbufCount != 4u) { fprintf(stderr, "FAIL: codec=%u isHwEnc=%d sbufCount=%zu\n", (unsigned)codec, (int)isHwEnc, cap.sbufCount); return -3; }

  CMFormatDescriptionRef fmt = CMSampleBufferGetFormatDescription(cap.sbufs[0]);
  NSMutableDictionary *decSpec = [NSMutableDictionary dictionary];
  decSpec[(__bridge NSString *)kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder] = @YES;
  decSpec[(__bridge NSString *)kVTVideoDecoderSpecification_RequireHardwareAcceleratedVideoDecoder] = @YES;
  decSpec[@"AllowAlternateDecoderSelection"] = @YES;
  decSpec[@"IsWrappedDecoder"] = @YES;
  if (decId && codec == kCMVideoCodecType_H264) decSpec[(__bridge NSString *)kVTVideoDecoderList_DecoderID] = (__bridge NSString *)decId;

  VTDecompressionOutputCallbackRecord cbRec = { vtDecOutCb, &cap };
  VTDecompressionSessionRef decomp = nullptr;
  st = VTDecompressionSessionCreate(kCFAllocatorDefault, fmt, (__bridge CFDictionaryRef)decSpec, nullptr, &cbRec, &decomp);
  if (st != noErr || !decomp) { fprintf(stderr, "FAIL: VTDecompressionSessionCreate(%u)=%d\n", (unsigned)codec, (int)st); return -4; }

  CFBooleanRef hwDec = nullptr;
  OSStatus dpSt = VTSessionCopyProperty(decomp, kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder, kCFAllocatorDefault, &hwDec);
  if (dpSt != noErr || !hwDec) VTSessionCopyProperty(decomp, kVTVideoDecoder_IsHardwareAccelerated, kCFAllocatorDefault, &hwDec);
  bool isHwDec = (hwDec == kCFBooleanTrue);
  if (hwDec) CFRelease(hwDec);

  for (size_t f = 0; f < 4u; ++f) {
    st = VTDecompressionSessionDecodeFrame(decomp, cap.sbufs[f], 0, (void *)f, nullptr);
    if (st != noErr) { VTDecompressionSessionInvalidate(decomp); CFRelease(decomp); return -5; }
  }
  VTDecompressionSessionWaitForAsynchronousFrames(decomp);
  VTDecompressionSessionInvalidate(decomp);
  CFRelease(decomp);
  if (!isHwDec || cap.pixCount != 4u) { fprintf(stderr, "FAIL: codec=%u isHwDec=%d dpSt=%d pixCount=%zu\n", (unsigned)codec, (int)isHwDec, (int)dpSt, cap.pixCount); return -6; }

  uint8_t *decNv12 = (uint8_t *)malloc(sz4k);
  double minPsnr = 99.0;
  for (size_t f = 0; f < 4u; ++f) {
    CVPixelBufferLockBaseAddress(cap.pixBufs[f], kCVPixelBufferLock_ReadOnly);
    const uint8_t *yP  = (const uint8_t *)CVPixelBufferGetBaseAddressOfPlane(cap.pixBufs[f], 0);
    const uint8_t *uvP = (const uint8_t *)CVPixelBufferGetBaseAddressOfPlane(cap.pixBufs[f], 1);
    const size_t yBpr  = CVPixelBufferGetBytesPerRowOfPlane(cap.pixBufs[f], 0);
    const size_t uvBpr = CVPixelBufferGetBytesPerRowOfPlane(cap.pixBufs[f], 1);
    for (uint32_t r = 0; r < h; ++r) memcpy(decNv12 + (size_t)r * w, yP + (size_t)r * yBpr, w);
    for (uint32_t r = 0; r < h / 2u; ++r) memcpy(decNv12 + (size_t)w * h + (size_t)r * w, uvP + (size_t)r * uvBpr, w);
    CVPixelBufferUnlockBaseAddress(cap.pixBufs[f], kCVPixelBufferLock_ReadOnly);
    double p = calcPsnr8(inSeq4k + f * sz4k, decNv12, sz4k);
    if (p < minPsnr) minPsnr = p;
    CVPixelBufferRelease(cap.pixBufs[f]);
    CFRelease(cap.sbufs[f]);
  }
  free(decNv12);
  *outPsnr = minPsnr;
  return (minPsnr > 34.0) ? 0 : -7;
}

int main(void) {
  setvbuf(stdout, nullptr, _IONBF, 0);
  @autoreleasepool {
    printf("=== Firefly RK3588S Native 10-Bit HDR10 (BT.2020/PQ) Dual-Codec, VideoToolbox Plugin & Zero-Copy 'x420' Mali-G610 Suite ===\n");

    int venc_fd = open("/dev/rkvenc", O_RDWR);
    int vdec_fd = open("/dev/rkvdec", O_RDWR);
    int av1d_fd = open("/dev/rkav1d", O_RDWR);
    if (venc_fd < 0 || vdec_fd < 0 || av1d_fd < 0) { perror("open /dev/rk*"); return 2; }

    FireflyVencInfo veInfo = {};
    FireflyVdecInfo vdInfo = {};
    FireflyAv1dInfo avInfo = {};
    if (ioctl(venc_fd, FIREFLY_VENC_IOC_INFO, &veInfo) != 0 ||
        ioctl(vdec_fd, FIREFLY_VDEC_IOC_INFO, &vdInfo) != 0 ||
        ioctl(av1d_fd, FIREFLY_AV1D_IOC_INFO, &avInfo) != 0) return 3;

    FireflyVTRegisteredIDs vtIds = {};
    OSStatus vtRegSt = fireflyVtRegisterAllHardwareCodecs(&vtIds);
    Boolean inProc = VTAreVideoDecodersRunningInProcess();
    uint32_t freePages = 0; size_t fpSz = sizeof(freePages);
    sysctlbyname("vm.page_free_count", &freePages, &fpSz, nullptr, 0);

    printf("[1/9] Silicon & macOS Sequoia VideoToolbox In-Process Plugin Registration:\n");
    printf("  VTApplyRestrictions(1)->inProcess=%d reg=%d encIDs=[%s, %s]\n",
           (int)inProc, (int)vtRegSt,
           vtIds.avcEncoderID ? CFStringGetCStringPtr(vtIds.avcEncoderID, kCFStringEncodingUTF8) ?: "registered" : "MISS",
           vtIds.hevcEncoderID ? CFStringGetCStringPtr(vtIds.hevcEncoderID, kCFStringEncodingUTF8) ?: "registered" : "MISS");
    printf("  decIDs=[%s, %s, %s] free_16k=%u(%uMiB)\n",
           vtIds.avcDecoderID ? "vdpu381-avc" : "MISS",
           vtIds.hevcDecoderID ? "vdpu381-hevc" : "MISS",
           vtIds.av1DecoderID ? "vpu981-av1" : "MISS",
           freePages, (freePages * 16u) / 1024u);
    if (vtRegSt != noErr || !inProc || !vtIds.avcEncoderID || !vtIds.hevcEncoderID ||
        !vtIds.avcDecoderID || !vtIds.hevcDecoderID || !vtIds.av1DecoderID) return 4;

    const size_t samp1080 = 1920ULL * 1080ULL * 3ULL / 2ULL;
    const size_t samp2160 = 3840ULL * 2160ULL * 3ULL / 2ULL;
    const size_t nv15_1080 = 3888000ULL;
    const size_t nv15_2160 = 15552000ULL;

    uint16_t *hwP010   = (uint16_t *)malloc(samp2160 * 4u * sizeof(uint16_t));
    uint16_t *hwP010C1 = (uint16_t *)malloc(samp2160 * 4u * sizeof(uint16_t));
    uint16_t *refP010  = (uint16_t *)malloc(samp2160 * 4u * sizeof(uint16_t));
    uint8_t  *nv15Buf  = (uint8_t  *)malloc(nv15_2160);
    if (!hwP010 || !hwP010C1 || !refP010 || !nv15Buf) return 5;

    // [2/9] Dual-Core VDPU381 1080p 10-Bit HDR10 HEVC Main10 GOP4 (IDR0+3P) Bit-Exact Check
    {
      const uint8_t *auP[8]; size_t auL[8];
      if (splitHevcAccessUnits(kHevc10Gop4_1080p, sizeof(kHevc10Gop4_1080p), auP, auL, 8u) != 4u) return 10;
      if (firefly_hevc_ref_decode_gop_p010(kHevc10Gop4_1080p, sizeof(kHevc10Gop4_1080p), 4u, 1920u, 1080u, refP010) != 0) return 11;
      for (uint32_t core = 0; core < 2u; ++core) {
        uint16_t *dstSeq = (core == 0u) ? hwP010 : hwP010C1;
        for (uint32_t f = 0; f < 4u; ++f) {
          if (pwrite(vdec_fd, auP[f], auL[f], 0) != (ssize_t)auL[f]) return 12;
          FireflyVdecDecodeReq req = {};
          req.core_sel = FIREFLY_VDEC_PACK_CORE_GOP(core, f);
          req.res_mode = FIREFLY_VDEC_RES_HEVC10_1920x1080;
          req.in_bytes = (uint32_t)auL[f];
          if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &req) != 0 || req.out_nv12_bytes != nv15_1080) return 13;
          if (pread(vdec_fd, nv15Buf, nv15_1080, 0) != (ssize_t)nv15_1080) return 14;
          uint16_t *fDst = dstSeq + f * samp1080;
          fireflyUnpackNv15ToP010Planes(nv15Buf, 1920u, 1080u, fDst, 1920u * 2u, fDst + 1920u * 1080u, 1920u * 2u);
        }
      }
      size_t mism0 = 0, lsb0 = 0, mismC1 = 0, lsbC1 = 0;
      countP010DiffsAndLsb(hwP010, refP010, samp1080 * 4u, &mism0, &lsb0);
      countP010DiffsAndLsb(hwP010C1, hwP010, samp1080 * 4u, &mismC1, &lsbC1);
      printf("[2/9] Dual-Core VDPU381 1080p HDR10 HEVC Main10 GOP4 (IDR0+3P): mism_vs_libde265=%zu/%zu core0_vs_core1=%zu 10bit_lsb_nz=%zu\n",
             mism0, samp1080 * 4u, mismC1, lsb0);
      if (mism0 != 0u || mismC1 != 0u || lsb0 < 8000000u) return 15;
    }

    // [3/9] Dual-Core VDPU381 4K Ultra-HD (3840x2160) 10-Bit HDR10 HEVC Main10@L5.1 GOP4 Bit-Exact Check
    {
      const uint8_t *auP[8]; size_t auL[8];
      if (splitHevcAccessUnits(kHevc10Gop4_2160p, sizeof(kHevc10Gop4_2160p), auP, auL, 8u) != 4u) return 20;
      if (firefly_hevc_ref_decode_gop_p010(kHevc10Gop4_2160p, sizeof(kHevc10Gop4_2160p), 4u, 3840u, 2160u, refP010) != 0) return 21;
      for (uint32_t core = 0; core < 2u; ++core) {
        uint16_t *dstSeq = (core == 0u) ? hwP010 : hwP010C1;
        for (uint32_t f = 0; f < 4u; ++f) {
          if (pwrite(vdec_fd, auP[f], auL[f], 0) != (ssize_t)auL[f]) return 22;
          FireflyVdecDecodeReq req = {};
          req.core_sel = FIREFLY_VDEC_PACK_CORE_GOP(core, f);
          req.res_mode = FIREFLY_VDEC_RES_HEVC10_3840x2160;
          req.in_bytes = (uint32_t)auL[f];
          if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &req) != 0 || req.out_nv12_bytes != nv15_2160) return 23;
          if (pread(vdec_fd, nv15Buf, nv15_2160, 0) != (ssize_t)nv15_2160) return 24;
          uint16_t *fDst = dstSeq + f * samp2160;
          fireflyUnpackNv15ToP010Planes(nv15Buf, 3840u, 2160u, fDst, 3840u * 2u, fDst + 3840ULL * 2160ULL, 3840u * 2u);
        }
      }
      size_t mism0 = 0, lsb0 = 0, mismC1 = 0, lsbC1 = 0;
      countP010DiffsAndLsb(hwP010, refP010, samp2160 * 4u, &mism0, &lsb0);
      countP010DiffsAndLsb(hwP010C1, hwP010, samp2160 * 4u, &mismC1, &lsbC1);
      printf("[3/9] Dual-Core VDPU381 4K UHD (3840x2160) HDR10 HEVC Main10@L5.1 GOP4: mism_vs_libde265=%zu/%zu core0_vs_core1=%zu 10bit_lsb_nz=%zu\n",
             mism0, samp2160 * 4u, mismC1, lsb0);
      if (mism0 != 0u || mismC1 != 0u || lsb0 < 30000000u) return 25;
    }

    // [4/9] Dedicated VPU981 1080p & 4K UHD 10-Bit HDR10 AV1 Main 10-Bit@L5.1 GOP4 Bit-Exact Check
    uint16_t *av1Ref2160 = (uint16_t *)malloc(samp2160 * 4u * sizeof(uint16_t));
    if (!av1Ref2160) return 29;
    {
      const uint8_t *fP[8]; size_t fL[8];
      if (parseIvfFrames(kAv1Ivf1080_10b_Gop4, sizeof(kAv1Ivf1080_10b_Gop4), fP, fL, 8u) != 4u) return 30;
      if (firefly_dav1d_decode_ivf_p010(kAv1Ivf1080_10b_Gop4, sizeof(kAv1Ivf1080_10b_Gop4), 1920u, 1080u, hwP010C1, 4) != 4) return 31;
      for (uint32_t f = 0; f < 4u; ++f) {
        if (pwrite(av1d_fd, fP[f], fL[f], 0) != (ssize_t)fL[f]) return 32;
        FireflyAv1dDecodeReq req = {};
        req.flags = FIREFLY_AV1D_PACK_GOP(f);
        req.res_mode = FIREFLY_AV1D_RES_10B_1920x1080;
        req.in_bytes = (uint32_t)fL[f];
        if (ioctl(av1d_fd, FIREFLY_AV1D_IOC_DECODE, &req) != 0 || req.out_nv12_bytes != nv15_1080) return 33;
        if (pread(av1d_fd, nv15Buf, nv15_1080, 0) != (ssize_t)nv15_1080) return 34;
        uint16_t *fDst = hwP010 + f * samp1080;
        fireflyUnpackNv15ToP010Planes(nv15Buf, 1920u, 1080u, fDst, 1920u * 2u, fDst + 1920u * 1080u, 1920u * 2u);
      }
      size_t mism1080 = 0, lsb1080 = 0;
      countP010DiffsAndLsb(hwP010, hwP010C1, samp1080 * 4u, &mism1080, &lsb1080);

      if (parseIvfFrames(kAv1Ivf2160_10b_Gop4, sizeof(kAv1Ivf2160_10b_Gop4), fP, fL, 8u) != 4u) return 35;
      if (firefly_dav1d_decode_ivf_p010(kAv1Ivf2160_10b_Gop4, sizeof(kAv1Ivf2160_10b_Gop4), 3840u, 2160u, av1Ref2160, 4) != 4) return 36;
      for (uint32_t f = 0; f < 4u; ++f) {
        if (pwrite(av1d_fd, fP[f], fL[f], 0) != (ssize_t)fL[f]) return 37;
        FireflyAv1dDecodeReq req = {};
        req.flags = FIREFLY_AV1D_PACK_GOP(f);
        req.res_mode = FIREFLY_AV1D_RES_10B_3840x2160;
        req.in_bytes = (uint32_t)fL[f];
        if (ioctl(av1d_fd, FIREFLY_AV1D_IOC_DECODE, &req) != 0 || req.out_nv12_bytes != nv15_2160) return 38;
        if (pread(av1d_fd, nv15Buf, nv15_2160, 0) != (ssize_t)nv15_2160) return 39;
        uint16_t *fDst = hwP010 + f * samp2160;
        fireflyUnpackNv15ToP010Planes(nv15Buf, 3840u, 2160u, fDst, 3840u * 2u, fDst + 3840ULL * 2160ULL, 3840u * 2u);
      }
      size_t mism2160 = 0, lsb2160 = 0;
      countP010DiffsAndLsb(hwP010, av1Ref2160, samp2160 * 4u, &mism2160, &lsb2160);
      printf("[4/9] Dedicated VPU981 HDR10 AV1 Main 10-Bit@L5.1 GOP4: 1080p_mism=%zu/%zu(lsb=%zu) | 4K_mism=%zu/%zu(lsb=%zu)\n",
             mism1080, samp1080 * 4u, lsb1080, mism2160, samp2160 * 4u, lsb2160);
      if (mism1080 != 0u || mism2160 != 0u || lsb2160 < 30000000u) return 40;
    }

    // [5/9] Native VideoToolbox VTCompressionSession + VTDecompressionSession 4K UHD (3840x2160) H.264 & HEVC GOP4 Loopback
    const size_t sz4k8 = 3840ULL * 2160ULL * 3ULL / 2ULL;
    uint8_t *inSeq4k8 = (uint8_t *)malloc(sz4k8 * 4u);
    if (!inSeq4k8) return 49;
    for (uint32_t f = 0; f < 4u; ++f) synthMoving4kNv12(inSeq4k8 + f * sz4k8, 3840u, 2160u, f);
    double avcVtPsnr = 0.0, hevcVtPsnr = 0.0;
    if (runVt4kEncodeDecodeLoopback(kCMVideoCodecType_H264, vtIds.avcEncoderID, vtIds.avcDecoderID, inSeq4k8, &avcVtPsnr) != 0) return 50;
    if (runVt4kEncodeDecodeLoopback(kCMVideoCodecType_HEVC, vtIds.hevcEncoderID, vtIds.hevcDecoderID, inSeq4k8, &hevcVtPsnr) != 0) return 51;
    printf("[5/9] VideoToolbox 4K UHD (3840x2160) Hardware VTCompression+VTDecompression GOP4: H.264_minPSNR=%.2fdB HEVC_minPSNR=%.2fdB (hw_enc=%u hw_dec8=%u)\n",
           avcVtPsnr, hevcVtPsnr, gFireflyVtStats.encFrames, gFireflyVtStats.decFrames8Bit);

    // [6/9] Native VideoToolbox VTDecompressionSession 4K HDR10 ('hvc1' Main10 & 'av01' Main 10-Bit) -> Zero-Copy 'x420' CVPixelBuffer
    IOSurfaceRef vtEmittedHdr10Surf = nullptr;
    {
      // 6a. HEVC Main10 4K via VTDecompressionSession
      const uint8_t *auP[8]; size_t auL[8];
      splitHevcAccessUnits(kHevc10Gop4_2160p, sizeof(kHevc10Gop4_2160p), auP, auL, 8u);
      const uint8_t *nP[16]; size_t nL[16];
      size_t nCnt = fireflySplitAnnexBNalus(auP[0], auL[0], nP, nL, 16u);
      const uint8_t *psP[4]; size_t psL[4]; size_t psC = 0;
      for (size_t i = 0; i < nCnt && psC < 4u; ++i) {
        uint8_t nt = (nP[i][0] >> 1) & 0x3fu;
        if (nt == 32u || nt == 33u || nt == 34u) { psP[psC] = nP[i]; psL[psC] = nL[i]; ++psC; }
      }
      CMVideoFormatDescriptionRef hevc10Fmt = nullptr;
      if (CMVideoFormatDescriptionCreateFromHEVCParameterSets(kCFAllocatorDefault, psC, psP, psL, 4, nullptr, &hevc10Fmt) != noErr || !hevc10Fmt) return 60;

      VtCaptureVec capH10 = {};
      NSDictionary *decSpecH = @{
        (__bridge NSString *)kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder: @YES,
        (__bridge NSString *)kVTVideoDecoderSpecification_RequireHardwareAcceleratedVideoDecoder: @YES,
        @"AllowAlternateDecoderSelection": @YES,
        @"IsWrappedDecoder": @YES,
        
      };
      VTDecompressionOutputCallbackRecord cbH = { vtDecOutCb, &capH10 };
      VTDecompressionSessionRef decH10 = nullptr;
      if (VTDecompressionSessionCreate(kCFAllocatorDefault, hevc10Fmt, (__bridge CFDictionaryRef)decSpecH, nullptr, &cbH, &decH10) != noErr || !decH10) return 61;

      for (uint32_t f = 0; f < 4u; ++f) {
        CMBlockBufferRef bb = nullptr;
        CMBlockBufferCreateWithMemoryBlock(kCFAllocatorDefault, nullptr, auL[f], kCFAllocatorDefault, nullptr, 0, auL[f], kCMBlockBufferAssureMemoryNowFlag, &bb);
        CMBlockBufferReplaceDataBytes(auP[f], bb, 0, auL[f]);
        CMSampleBufferRef sb = nullptr;
        CMSampleTimingInfo ti = { CMTimeMake(1, 60), CMTimeMake(f, 60), kCMTimeInvalid };
        CMSampleBufferCreateReady(kCFAllocatorDefault, bb, hevc10Fmt, 1, 1, &ti, 1, &auL[f], &sb);
        CFRelease(bb);
        if (f > 0u) {
          CFArrayRef at = CMSampleBufferGetSampleAttachmentsArray(sb, true);
          CFDictionarySetValue((CFMutableDictionaryRef)CFArrayGetValueAtIndex(at, 0), kCMSampleAttachmentKey_NotSync, kCFBooleanTrue);
        }
        if (VTDecompressionSessionDecodeFrame(decH10, sb, 0, (void *)(uintptr_t)f, nullptr) != noErr) return 62;
        CFRelease(sb);
      }
      VTDecompressionSessionInvalidate(decH10);
      CFRelease(decH10);
      CFRelease(hevc10Fmt);
      if (capH10.pixCount != 4u) return 63;

      size_t vtHevc10Mism = 0;
      for (size_t f = 0; f < 4u; ++f) {
        if (CVPixelBufferGetPixelFormatType(capH10.pixBufs[f]) != 0x78343230u) return 64;
        CVPixelBufferLockBaseAddress(capH10.pixBufs[f], kCVPixelBufferLock_ReadOnly);
        const uint16_t *yS  = (const uint16_t *)CVPixelBufferGetBaseAddressOfPlane(capH10.pixBufs[f], 0);
        const uint16_t *uvS = (const uint16_t *)CVPixelBufferGetBaseAddressOfPlane(capH10.pixBufs[f], 1);
        const uint16_t *rBase = refP010 + f * samp2160;
        for (size_t i = 0; i < 3840ULL * 2160ULL; ++i) if (yS[i] != rBase[i]) ++vtHevc10Mism;
        for (size_t i = 0; i < 3840ULL * 1080ULL; ++i) if (uvS[i] != rBase[3840ULL * 2160ULL + i]) ++vtHevc10Mism;
        CVPixelBufferUnlockBaseAddress(capH10.pixBufs[f], kCVPixelBufferLock_ReadOnly);
        CVPixelBufferRelease(capH10.pixBufs[f]);
      }

      // 6b. AV1 Main 10-Bit 4K via VTDecompressionSession
      const uint8_t *afP[8]; size_t afL[8];
      parseIvfFrames(kAv1Ivf2160_10b_Gop4, sizeof(kAv1Ivf2160_10b_Gop4), afP, afL, 8u);
      const uint8_t av1cBytes[4] = { 0x81u, 0x0du, 0x4cu, 0x00u }; // marker=1,ver=1, profile=0,level=5.1(13), high_bitdepth=1(0x40),chroma=420
      NSData *av1cData = [NSData dataWithBytes:av1cBytes length:4];
      NSDictionary *av1Ext = @{
        (__bridge NSString *)kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms: @{ @"av1C": av1cData }
      };
      CMVideoFormatDescriptionRef av1Fmt = nullptr;
      if (CMVideoFormatDescriptionCreate(kCFAllocatorDefault, kCMVideoCodecType_AV1, 3840, 2160, (__bridge CFDictionaryRef)av1Ext, &av1Fmt) != noErr || !av1Fmt) return 65;

      VtCaptureVec capA10 = {};
      NSDictionary *decSpecA = @{
        (__bridge NSString *)kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder: @YES,
        (__bridge NSString *)kVTVideoDecoderSpecification_RequireHardwareAcceleratedVideoDecoder: @YES,
        @"AllowAlternateDecoderSelection": @YES,
        @"IsWrappedDecoder": @YES,
        
      };
      VTDecompressionOutputCallbackRecord cbA = { vtDecOutCb, &capA10 };
      VTDecompressionSessionRef decA10 = nullptr;
      if (VTDecompressionSessionCreate(kCFAllocatorDefault, av1Fmt, (__bridge CFDictionaryRef)decSpecA, nullptr, &cbA, &decA10) != noErr || !decA10) return 66;

      for (uint32_t f = 0; f < 4u; ++f) {
        CMBlockBufferRef bb = nullptr;
        CMBlockBufferCreateWithMemoryBlock(kCFAllocatorDefault, nullptr, afL[f], kCFAllocatorDefault, nullptr, 0, afL[f], kCMBlockBufferAssureMemoryNowFlag, &bb);
        CMBlockBufferReplaceDataBytes(afP[f], bb, 0, afL[f]);
        CMSampleBufferRef sb = nullptr;
        CMSampleTimingInfo ti = { CMTimeMake(1, 60), CMTimeMake(f, 60), kCMTimeInvalid };
        CMSampleBufferCreateReady(kCFAllocatorDefault, bb, av1Fmt, 1, 1, &ti, 1, &afL[f], &sb);
        CFRelease(bb);
        if (f > 0u) {
          CFArrayRef at = CMSampleBufferGetSampleAttachmentsArray(sb, true);
          CFDictionarySetValue((CFMutableDictionaryRef)CFArrayGetValueAtIndex(at, 0), kCMSampleAttachmentKey_NotSync, kCFBooleanTrue);
        }
        if (VTDecompressionSessionDecodeFrame(decA10, sb, 0, (void *)(uintptr_t)f, nullptr) != noErr) return 67;
        CFRelease(sb);
      }
      VTDecompressionSessionInvalidate(decA10);
      CFRelease(decA10);
      CFRelease(av1Fmt);
      if (capA10.pixCount != 4u) return 68;

      size_t vtAv1_10Mism = 0;
      vtEmittedHdr10Surf = (IOSurfaceRef)CFRetain(CVPixelBufferGetIOSurface(capA10.pixBufs[0]));
      IOSurfaceIncrementUseCount(vtEmittedHdr10Surf);
      for (size_t f = 0; f < 4u; ++f) {
        if (CVPixelBufferGetPixelFormatType(capA10.pixBufs[f]) != 0x78343230u) return 69;
        CVPixelBufferLockBaseAddress(capA10.pixBufs[f], kCVPixelBufferLock_ReadOnly);
        const uint16_t *yS  = (const uint16_t *)CVPixelBufferGetBaseAddressOfPlane(capA10.pixBufs[f], 0);
        const uint16_t *uvS = (const uint16_t *)CVPixelBufferGetBaseAddressOfPlane(capA10.pixBufs[f], 1);
        const uint16_t *rBase = av1Ref2160 + f * samp2160;
        for (size_t i = 0; i < 3840ULL * 2160ULL; ++i) if (yS[i] != rBase[i]) ++vtAv1_10Mism;
        for (size_t i = 0; i < 3840ULL * 1080ULL; ++i) if (uvS[i] != rBase[3840ULL * 2160ULL + i]) ++vtAv1_10Mism;
        CVPixelBufferUnlockBaseAddress(capA10.pixBufs[f], kCVPixelBufferLock_ReadOnly);
        CVPixelBufferRelease(capA10.pixBufs[f]);
      }
      printf("[6/9] VideoToolbox 4K HDR10 VTDecompressionSession -> Zero-Copy 'x420' (BT.2020/PQ): HEVC10_mism=%zu/%zu AV1_10_mism=%zu/%zu (hw_dec10=%u)\n",
             vtHevc10Mism, samp2160 * 4u, vtAv1_10Mism, samp2160 * 4u, gFireflyVtStats.decFrames10Bit);
      if (vtHevc10Mism != 0u || vtAv1_10Mism != 0u) return 70;
    }

    // [7/9] 4K HDR10 AV1 Main 10-Bit (VPU981) -> 8-Bit SDR Tone-Mapped -> VideoToolbox 4K HEVC (VEPU580 -> VDPU381) Transcode
    {
      for (uint32_t f = 0; f < 4u; ++f) {
        const uint16_t *src10 = av1Ref2160 + f * samp2160;
        uint8_t *dst8 = inSeq4k8 + f * sz4k8;
        for (size_t i = 0; i < samp2160; ++i) dst8[i] = (uint8_t)(src10[i] >> 8);
      }
      double xcodePsnr = 0.0;
      if (runVt4kEncodeDecodeLoopback(kCMVideoCodecType_HEVC, vtIds.hevcEncoderID, vtIds.hevcDecoderID, inSeq4k8, &xcodePsnr) != 0) return 75;
      printf("[7/9] 4K HDR10 AV1 (VPU981) -> SDR -> VideoToolbox 4K HEVC (VEPU580->VDPU381) GOP4 Transcode: min_PSNR=%.2f dB\n", xcodePsnr);
    }

    // Release 460 MiB temporary host verification buffers before opening PanVK / Metal & 1080p IOSurface
    free(inSeq4k8);  inSeq4k8  = nullptr;
    free(av1Ref2160); av1Ref2160 = nullptr;
    free(nv15Buf);   nv15Buf   = nullptr;
    free(refP010);   refP010   = nullptr;
    free(hwP010C1);  hwP010C1  = nullptr;
    free(hwP010);    hwP010    = nullptr;
    fflush(stdout);

    // [8/9] Zero-Copy 4K 'x420' (P010) IOSurface -> Mali-G610 Metal/PanVK 1.4 HDR10 PQ->BT.709 ACES Presentation
    if (runZeroCopy4kHdr10MaliBench(vtEmittedHdr10Surf) != 0) return 80;
    IOSurfaceDecrementUseCount(vtEmittedHdr10Surf);
    CFRelease(vtEmittedHdr10Surf);

    // [9/9] Sustained 10-Bit HDR10 Kernel Throughput Benchmarks (128 Frames / Core)
    FireflyVdecBenchReq h10_1080_1c = {}, h10_1080_2c = {}, h10_2160_1c = {}, h10_2160_2c = {};
    const uint8_t *au1080[8], *au2160[8]; size_t l1080[8], l2160[8];
    splitHevcAccessUnits(kHevc10Gop4_1080p, sizeof(kHevc10Gop4_1080p), au1080, l1080, 8u);
    splitHevcAccessUnits(kHevc10Gop4_2160p, sizeof(kHevc10Gop4_2160p), au2160, l2160, 8u);

    if (pwrite(vdec_fd, au1080[0], l1080[0], 0) != (ssize_t)l1080[0]) return 81;
    h10_1080_1c.num_cores = 1u; h10_1080_1c.res_mode = FIREFLY_VDEC_RES_HEVC10_1920x1080; h10_1080_1c.in_bytes = (uint32_t)l1080[0]; h10_1080_1c.frames_per_core = 128u;
    h10_1080_2c = h10_1080_1c;  h10_1080_2c.num_cores = 2u;
    if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_BENCH, &h10_1080_1c) != 0 || ioctl(vdec_fd, FIREFLY_VDEC_IOC_BENCH, &h10_1080_2c) != 0) return 82;

    if (pwrite(vdec_fd, au2160[0], l2160[0], 0) != (ssize_t)l2160[0]) return 83;
    h10_2160_1c.num_cores = 1u; h10_2160_1c.res_mode = FIREFLY_VDEC_RES_HEVC10_3840x2160; h10_2160_1c.in_bytes = (uint32_t)l2160[0]; h10_2160_1c.frames_per_core = 128u;
    h10_2160_2c = h10_2160_1c;  h10_2160_2c.num_cores = 2u;
    if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_BENCH, &h10_2160_1c) != 0 || ioctl(vdec_fd, FIREFLY_VDEC_IOC_BENCH, &h10_2160_2c) != 0) return 84;

    const uint8_t *af1080[8], *af2160[8]; size_t al1080[8], al2160[8];
    parseIvfFrames(kAv1Ivf1080_10b_Gop4, sizeof(kAv1Ivf1080_10b_Gop4), af1080, al1080, 8u);
    parseIvfFrames(kAv1Ivf2160_10b_Gop4, sizeof(kAv1Ivf2160_10b_Gop4), af2160, al2160, 8u);

    FireflyAv1dBenchReq a10_1080_key = {}, a10_1080_gop = {}, a10_2160_key = {}, a10_2160_gop = {};
    if (pwrite(av1d_fd, kAv1Ivf1080_10b_Gop4, sizeof(kAv1Ivf1080_10b_Gop4), 0) != (ssize_t)sizeof(kAv1Ivf1080_10b_Gop4)) return 85;
    a10_1080_key.res_mode = FIREFLY_AV1D_RES_10B_1920x1080; a10_1080_key.gop_len = 1u; a10_1080_key.in_bytes = (uint32_t)sizeof(kAv1Ivf1080_10b_Gop4); a10_1080_key.frames = 128u;
    if (ioctl(av1d_fd, FIREFLY_AV1D_IOC_BENCH, &a10_1080_key) != 0) return 86;
    a10_1080_gop.res_mode = FIREFLY_AV1D_RES_10B_1920x1080; a10_1080_gop.gop_len = 4u; a10_1080_gop.in_bytes = (uint32_t)sizeof(kAv1Ivf1080_10b_Gop4); a10_1080_gop.frames = 128u;
    if (ioctl(av1d_fd, FIREFLY_AV1D_IOC_BENCH, &a10_1080_gop) != 0) return 87;

    if (pwrite(av1d_fd, kAv1Ivf2160_10b_Gop4, sizeof(kAv1Ivf2160_10b_Gop4), 0) != (ssize_t)sizeof(kAv1Ivf2160_10b_Gop4)) return 88;
    a10_2160_key.res_mode = FIREFLY_AV1D_RES_10B_3840x2160; a10_2160_key.gop_len = 1u; a10_2160_key.in_bytes = (uint32_t)sizeof(kAv1Ivf2160_10b_Gop4); a10_2160_key.frames = 128u;
    if (ioctl(av1d_fd, FIREFLY_AV1D_IOC_BENCH, &a10_2160_key) != 0) return 89;
    a10_2160_gop.res_mode = FIREFLY_AV1D_RES_10B_3840x2160; a10_2160_gop.gop_len = 4u; a10_2160_gop.in_bytes = (uint32_t)sizeof(kAv1Ivf2160_10b_Gop4); a10_2160_gop.frames = 128u;
    if (ioctl(av1d_fd, FIREFLY_AV1D_IOC_BENCH, &a10_2160_gop) != 0) return 90;

    printf("[9/9] Sustained 10-Bit HDR10 Hardware Decode Throughput (128 Frames/Core, 0 Errors):\n");
    printf("  VDPU381 1080p HEVC Main10 : 1-Core=%6.1f FPS (%4u MPix/s) | 2-Core=%6.1f FPS (%4u MPix/s)\n",
           h10_1080_1c.fps_x10 / 10.0, h10_1080_1c.mpix_s, h10_1080_2c.fps_x10 / 10.0, h10_1080_2c.mpix_s);
    printf("  VDPU381 4K    HEVC Main10 : 1-Core=%6.1f FPS (%4u MPix/s) | 2-Core=%6.1f FPS (%4u MPix/s)\n",
           h10_2160_1c.fps_x10 / 10.0, h10_2160_1c.mpix_s, h10_2160_2c.fps_x10 / 10.0, h10_2160_2c.mpix_s);
    printf("  VPU981  1080p AV1  10-Bit : KEY   =%6.1f FPS (%4u MPix/s) | GOP4  =%6.1f FPS (%4u MPix/s)\n",
           a10_1080_key.fps_x10 / 10.0, a10_1080_key.mpix_s, a10_1080_gop.fps_x10 / 10.0, a10_1080_gop.mpix_s);
    printf("  VPU981  4K    AV1  10-Bit : KEY   =%6.1f FPS (%4u MPix/s) | GOP4  =%6.1f FPS (%4u MPix/s)\n",
           a10_2160_key.fps_x10 / 10.0, a10_2160_key.mpix_s, a10_2160_gop.fps_x10 / 10.0, a10_2160_gop.mpix_s);
    printf("ALL_FIREFLY_HDR10_10BIT_AND_VIDEOTOOLBOX_CHECKS_PASSED\n");

    free(inSeq4k8); free(av1Ref2160); free(nv15Buf); free(refP010); free(hwP010C1); free(hwP010);
    close(av1d_fd); close(vdec_fd); close(venc_fd);
    fflush(stdout);
    _exit(0);
  }
}

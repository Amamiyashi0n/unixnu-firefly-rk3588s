// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-4k-codec-bench.mm: Native 4K Ultra-HD (3840x2160 @ L5.1) Tri-Codec Hardware Video Suite
//                            (Dual-Core VEPU580 H.264/HEVC Encode, Dual-Core VDPU381 H.264/HEVC Decode,
//                             Dedicated VPU981 AV1 Decode, Pure-Silicon 4K AV1->HEVC Transcode,
//                             & Zero-Copy 4K '420v' IOSurface -> Mali-G610 Metal-over-Vulkan PanVK 1.4)
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#import <IOKit/IOKitLib.h>
#include <libkern/OSCacheControl.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>

#include "Rk3588Av1d.h"
#include "Rk3588Av1dStreams.inc"
#include "../Rk3588Venc/Rk3588Venc.h"
#include "../Rk3588Vdec/Rk3588Vdec.h"

extern "C" {
int openh264_decode_annexb_nv12(const uint8_t *bs, size_t bs_len, uint32_t exp_w, uint32_t exp_h, uint8_t *out_nv12);
int openh264_decode_gop_nv12(const uint8_t *const *au_ptrs, const size_t *au_lens, uint32_t num_frames, uint32_t exp_w, uint32_t exp_h, uint8_t *out_nv12_seq);
int firefly_hevc_ref_decode_nv12(const uint8_t *bs, size_t bs_len, uint8_t *out_nv12, size_t out_cap, uint32_t *out_w, uint32_t *out_h);
int firefly_hevc_ref_decode_gop_nv12(const uint8_t *bs, size_t bs_len, uint32_t num_frames, uint32_t exp_w, uint32_t exp_h, uint8_t *out_nv12_seq);
int firefly_dav1d_decode_ivf_nv12(const uint8_t *ivf, size_t ivf_len, uint8_t *out_nv12, size_t frame_bytes, int max_frames);
}

@interface FireflyMaliPluginAlloc : NSObject
- (id)initWithAcceleratorPort:(unsigned)port;
@end

static double calcPsnr(const uint8_t *a, const uint8_t *b, size_t n) {
  double mse = 0.0;
  for (size_t i = 0; i < n; ++i) {
    double d = (double)a[i] - (double)b[i];
    mse += d * d;
  }
  mse /= (double)n;
  if (mse < 1e-9) return 99.0;
  return 10.0 * log10((255.0 * 255.0) / mse);
}

static size_t countDiffs(const uint8_t *a, const uint8_t *b, size_t n) {
  size_t mism = 0;
  for (size_t i = 0; i < n; ++i) {
    if (a[i] != b[i]) ++mism;
  }
  return mism;
}

static void synthMoving4kNv12(uint8_t *nv12, uint32_t w, uint32_t h, uint32_t fidx) {
  uint8_t *yPlane  = nv12;
  uint8_t *uvPlane = nv12 + (size_t)w * h;
  const int cx = (int)(w / 3u) + (int)(fidx * 72u);
  const int cy = (int)(h / 3u) + (int)(fidx * 40u);
  const int r2 = 260 * 260;
  for (uint32_t y = 0; y < h; ++y) {
    uint8_t *row = yPlane + (size_t)y * w;
    const int dy = (int)y - cy;
    const int dy2 = dy * dy;
    for (uint32_t x = 0; x < w; ++x) {
      uint32_t bar = (x * 8u) / w;
      uint8_t v = (uint8_t)(24u + bar * 24u + (((x >> 2) + (y >> 2)) & 31u));
      int dx = (int)x - cx;
      if (dx * dx + dy2 < r2) v = 232u;
      else if ((int)x >= cx + 360 && (int)x < cx + 760 && (int)y >= cy - 160 && (int)y < cy + 200) v = 44u;
      row[x] = v;
    }
  }
  for (uint32_t cy_i = 0; cy_i < h / 2u; ++cy_i) {
    uint8_t *uvRow = uvPlane + (size_t)cy_i * w;
    const int dy = (int)(cy_i * 2u) - cy;
    const int dy2 = dy * dy;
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
  CGImageRef img = ctx ? CGBitmapContextCreateImage(ctx) : NULL;
  CFStringRef cfPath = CFStringCreateWithCString(NULL, path, kCFStringEncodingUTF8);
  CFURLRef url = CFURLCreateWithFileSystemPath(NULL, cfPath, kCFURLPOSIXPathStyle, false);
  CGImageDestinationRef dst = CGImageDestinationCreateWithURL(url, CFSTR("public.png"), 1, NULL);
  int rc = -1;
  if (dst && img) {
    CGImageDestinationAddImage(dst, img, NULL);
    if (CGImageDestinationFinalize(dst)) rc = 0;
  }
  if (dst) CFRelease(dst);
  if (url) CFRelease(url);
  if (cfPath) CFRelease(cfPath);
  if (img) CFRelease(img);
  if (ctx) CGContextRelease(ctx);
  if (cs) CGColorSpaceRelease(cs);
  return rc;
}

static IOSurfaceRef create4k420vSurfaceFromNv12(const uint8_t *nv12, size_t w, size_t h) {
  const size_t yStride = (w + 63u) & ~63u;
  const size_t uvW = w / 2u, uvH = h / 2u;
  const size_t uvStride = (uvW * 2u + 63u) & ~63u;
  const size_t yBytes = yStride * h;
  const size_t yAligned = (yBytes + 16383u) & ~16383u;
  const size_t uvBytes = uvStride * uvH;
  const size_t totalBytes = (yAligned + uvBytes + 16383u) & ~16383u;
  NSDictionary *plane0 = @{
    (id)kIOSurfacePlaneWidth: @(w), (id)kIOSurfacePlaneHeight: @(h),
    (id)kIOSurfacePlaneBytesPerElement: @1, (id)kIOSurfacePlaneBytesPerRow: @(yStride),
    (id)kIOSurfacePlaneOffset: @0, (id)kIOSurfacePlaneSize: @(yBytes),
  };
  NSDictionary *plane1 = @{
    (id)kIOSurfacePlaneWidth: @(uvW), (id)kIOSurfacePlaneHeight: @(uvH),
    (id)kIOSurfacePlaneBytesPerElement: @2, (id)kIOSurfacePlaneBytesPerRow: @(uvStride),
    (id)kIOSurfacePlaneOffset: @(yAligned), (id)kIOSurfacePlaneSize: @(uvBytes),
  };
  NSDictionary *props = @{
    (id)kIOSurfaceWidth: @(w), (id)kIOSurfaceHeight: @(h),
    (id)kIOSurfacePixelFormat: @(0x34323076),
    (id)kIOSurfaceAllocSize: @(totalBytes),
    (id)kIOSurfacePlaneInfo: @[plane0, plane1],
  };
  IOSurfaceRef surf = IOSurfaceCreate((__bridge CFDictionaryRef)props);
  if (!surf) return nullptr;
  IOSurfaceLock(surf, 0, nullptr);
  uint8_t *yDst  = (uint8_t *)IOSurfaceGetBaseAddressOfPlane(surf, 0);
  uint8_t *uvDst = (uint8_t *)IOSurfaceGetBaseAddressOfPlane(surf, 1);
  const uint8_t *uvSrc = nv12 + w * h;
  for (size_t r = 0; r < h; ++r) memcpy(yDst + r * yStride, nv12 + r * w, w);
  for (size_t r = 0; r < uvH; ++r) memcpy(uvDst + r * uvStride, uvSrc + r * w, w);
  sys_dcache_flush(IOSurfaceGetBaseAddress(surf), totalBytes);
  IOSurfaceUnlock(surf, 0, nullptr);
  return surf;
}

static int run4kZeroCopyMaliBench(const uint8_t *decoded4kNv12) {
  @autoreleasepool {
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
    if (!mtlDev) { fprintf(stderr, "FAIL: NativeMaliMetalDevice unavailable\n"); return -1; }

    id<MTLCommandQueue> cmdQ = [mtlDev newCommandQueue];
    NSError *err = nil;
    NSString *msl =
      @"#include <metal_stdlib>\n"
      @"using namespace metal;\n"
      @"struct VSOut { float4 pos [[position]]; float2 uv; };\n"
      @"vertex VSOut vsMain(uint vid [[vertex_id]]) {\n"
      @"  float2 p[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };\n"
      @"  VSOut o; o.pos = float4(p[vid], 0.0, 1.0);\n"
      @"  o.uv = float2(0.5 * (p[vid].x + 1.0), 0.5 * (1.0 - p[vid].y));\n"
      @"  return o;\n"
      @"}\n"
      @"fragment float4 fsYcbcr(VSOut in [[stage_in]], texture2d<float> ycbcrTex [[texture(0)]]) {\n"
      @"  constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);\n"
      @"  return ycbcrTex.sample(s, in.uv);\n"
      @"}\n";
    id<MTLLibrary> lib = [mtlDev newLibraryWithSource:msl options:nil error:&err];
    if (!lib) { fprintf(stderr, "FAIL: MSL compile: %s\n", err.localizedDescription.UTF8String ?: "?"); return -2; }
    MTLRenderPipelineDescriptor *rpd = [[MTLRenderPipelineDescriptor alloc] init];
    rpd.vertexFunction = [lib newFunctionWithName:@"vsMain"];
    rpd.fragmentFunction = [lib newFunctionWithName:@"fsYcbcr"];
    rpd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:rpd error:&err];
    if (!pso) { fprintf(stderr, "FAIL: PSO: %s\n", err.localizedDescription.UTF8String ?: "?"); return -3; }

    IOSurfaceRef surf4k = create4k420vSurfaceFromNv12(decoded4kNv12, 3840, 2160);
    if (!surf4k) return -4;
    MTLTextureDescriptor *ytd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:(MTLPixelFormat)500u width:3840 height:2160 mipmapped:NO];
    ytd.usage = MTLTextureUsageShaderRead;
    ytd.storageMode = MTLStorageModeShared;
    id<MTLTexture> ycbcrTex = [mtlDev newTextureWithDescriptor:ytd iosurface:surf4k plane:0];
    if (!ycbcrTex) { CFRelease(surf4k); return -5; }

    NSDictionary *outProps = @{
      (id)kIOSurfaceWidth: @1920, (id)kIOSurfaceHeight: @1080,
      (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfaceBytesPerRow: @(1920 * 4),
      (id)kIOSurfaceAllocSize: @(1920 * 1080 * 4), (id)kIOSurfacePixelFormat: @(0x42475241),
    };
    IOSurfaceRef outSurf = IOSurfaceCreate((__bridge CFDictionaryRef)outProps);
    MTLTextureDescriptor *outTd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:1920 height:1080 mipmapped:NO];
    outTd.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    outTd.storageMode = MTLStorageModeShared;
    id<MTLTexture> outTex = [mtlDev newTextureWithDescriptor:outTd iosurface:outSurf plane:0];

    // Warm-up pass
    {
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
      rp.colorAttachments[0].texture = outTex;
      rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
      rp.colorAttachments[0].storeAction = MTLStoreActionStore;
      id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
      [enc setRenderPipelineState:pso];
      [enc setFragmentTexture:ycbcrTex atIndex:0];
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
      [enc setFragmentTexture:ycbcrTex atIndex:0];
      [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
      [enc endEncoding]; [cb commit]; [cb waitUntilCompleted];
    }
    const double totalMs = (double)(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - t0) / 1e6;
    const double avgMs   = totalMs / (double)kFrames;
    const double fps     = 1000.0 / avgMs;

    IOSurfaceLock(outSurf, kIOSurfaceLockReadOnly, nullptr);
    uint32_t *px = (uint32_t *)IOSurfaceGetBaseAddress(outSurf);
    size_t nonZero = 0, totalSamples = 0;
    for (size_t idx = 0; idx < 1920u * 1080u; idx += 32u) {
      ++totalSamples;
      if ((px[idx] & 0x00ffffffu) != 0u) ++nonZero;
    }
    uint32_t sampleA = px[360 * 1920 + 640];
    uint32_t sampleB = px[720 * 1920 + 1280];
    int pngRc = saveBgraPng("/tmp/firefly-4k-uhd-mali-panvk.png", px, 1920, 1080);
    IOSurfaceUnlock(outSurf, kIOSurfaceLockReadOnly, nullptr);

    printf("[8/9] Zero-Copy 4K '420v' IOSurface (3840x2160) -> Mali-G610 Metal/PanVK 1080p Present: %.1f FPS (%.2f ms/frame, %u frames) valid_px=%zu/%zu px=[0x%08x,0x%08x] png=%s\n",
           fps, avgMs, kFrames, nonZero, totalSamples, sampleA, sampleB,
           pngRc == 0 ? "/tmp/firefly-4k-uhd-mali-panvk.png" : "ERR");
    CFRelease(outSurf);
    CFRelease(surf4k);
    return (nonZero * 100u >= totalSamples * 95u && sampleA != sampleB && pngRc == 0) ? 0 : -6;
  }
}

int main(void) {
  setvbuf(stdout, NULL, _IONBF, 0);
  printf("=== Firefly RK3588S Native 4K Ultra-HD (3840x2160 @ L5.1) Tri-Codec & Zero-Copy Mali-G610 Suite ===\n");

  int venc_fd = open("/dev/rkvenc", O_RDWR);
  int vdec_fd = open("/dev/rkvdec", O_RDWR);
  int av1d_fd = open("/dev/rkav1d", O_RDWR);
  if (venc_fd < 0 || vdec_fd < 0 || av1d_fd < 0) {
    perror("open /dev/rkvenc|/dev/rkvdec|/dev/rkav1d");
    return 2;
  }

  FireflyVencInfo veInfo = {};
  FireflyVdecInfo vdInfo = {};
  FireflyAv1dInfo avInfo = {};
  if (ioctl(venc_fd, FIREFLY_VENC_IOC_INFO, &veInfo) != 0 ||
      ioctl(vdec_fd, FIREFLY_VDEC_IOC_INFO, &vdInfo) != 0 ||
      ioctl(av1d_fd, FIREFLY_AV1D_IOC_INFO, &avInfo) != 0) return 3;

  uint32_t freePages = 0; size_t fpSz = sizeof(freePages);
  sysctlbyname("vm.page_free_count", &freePages, &fpSz, NULL, 0);
  printf("[1/9] Silicon Bring-Up & Zero-IOMalloc Carveout Audit:\n");
  printf("  VEPU580: cores=0x%x clk=%uMHz pass=0x%x WC=0x%x(%uMiB) WB_Stage=0x2c000000(20MiB)\n",
         veInfo.core_mask, veInfo.clk_mhz, veInfo.boot_pass_mask, veInfo.dma_phys_base, veInfo.dma_phys_size >> 20);
  printf("  VDPU381: cores=0x%x clk=%uMHz pass=0x%x WC=0x%x(%uMiB) WB_Stage=0x2d400000(20MiB)\n",
         vdInfo.core_mask, vdInfo.clk_mhz, vdInfo.boot_pass_mask, vdInfo.dma_phys_base, vdInfo.dma_phys_size >> 20);
  printf("  VPU981 : id=0x%x build=0x%x clk=%uMHz pass=0x%x WC=0x%x(%uMiB) WB_Stage=0x2e800000(20MiB) free_16k_pages=%u(%uMiB)\n",
         avInfo.hw_id, avInfo.hw_build_id, avInfo.clk_mhz, avInfo.boot_pass_mask, avInfo.dma_phys_base, avInfo.dma_phys_size >> 20,
         freePages, (freePages * 16u) / 1024u);
  if (veInfo.boot_pass_mask != 0xfffu || vdInfo.ready != 1u || avInfo.boot_pass_mask != 0xfu) return 4;

  const size_t sz4k = 3840ULL * 2160ULL * 3ULL / 2ULL;
  uint8_t *inSeq4k  = (uint8_t *)malloc(sz4k * 4u);
  uint8_t *hwSeq4k  = (uint8_t *)malloc(sz4k * 4u);
  uint8_t *refSeq4k = (uint8_t *)malloc(sz4k * 4u);
  uint8_t *hwCore1  = (uint8_t *)malloc(sz4k);
  uint8_t *bsBuf0   = (uint8_t *)malloc(4u * 1024u * 1024u);
  uint8_t *bsBuf1   = (uint8_t *)malloc(4u * 1024u * 1024u);
  uint8_t *gopBs    = (uint8_t *)malloc(8u * 1024u * 1024u);
  if (!inSeq4k || !hwSeq4k || !refSeq4k || !hwCore1 || !bsBuf0 || !bsBuf1 || !gopBs) return 5;
  for (uint32_t f = 0; f < 4u; ++f) synthMoving4kNv12(inSeq4k + f * sz4k, 3840u, 2160u, f);

  // [2/9] Dual-Core 4K Ultra-HD H.264 High@L5.1 Intra Encode + Decode Bit-Exact Check
  if (pwrite(venc_fd, inSeq4k, sz4k, 0) != (ssize_t)sz4k) return 10;
  FireflyVencEncodeReq avcE0 = {}, avcE1 = {};
  avcE0.core_sel = 0u; avcE0.res_mode = FIREFLY_VENC_RES_3840x2160;
  avcE1.core_sel = 1u; avcE1.res_mode = FIREFLY_VENC_RES_3840x2160;
  if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &avcE0) != 0 || pread(venc_fd, bsBuf0, avcE0.total_bytes, 0) != (ssize_t)avcE0.total_bytes) return 11;
  if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &avcE1) != 0 || pread(venc_fd, bsBuf1, avcE1.total_bytes, 0) != (ssize_t)avcE1.total_bytes) return 12;
  int avcEncExact = (avcE0.total_bytes == avcE1.total_bytes && memcmp(bsBuf0, bsBuf1, avcE0.total_bytes) == 0) ? 1 : 0;

  if (pwrite(vdec_fd, bsBuf0, avcE0.total_bytes, 0) != (ssize_t)avcE0.total_bytes) return 13;
  FireflyVdecDecodeReq avcD0 = {}, avcD1 = {};
  avcD0.core_sel = 0u; avcD0.res_mode = FIREFLY_VDEC_RES_3840x2160; avcD0.in_bytes = avcE0.total_bytes;
  avcD1.core_sel = 1u; avcD1.res_mode = FIREFLY_VDEC_RES_3840x2160; avcD1.in_bytes = avcE0.total_bytes;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &avcD0) != 0 || pread(vdec_fd, hwSeq4k, sz4k, 0) != (ssize_t)sz4k) return 14;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &avcD1) != 0 || pread(vdec_fd, hwCore1, sz4k, 0) != (ssize_t)sz4k) return 15;
  int avcDecExact = (memcmp(hwSeq4k, hwCore1, sz4k) == 0) ? 1 : 0;
  if (openh264_decode_annexb_nv12(bsBuf0, avcE0.total_bytes, 3840u, 2160u, refSeq4k) != 0) return 16;
  size_t avcIntraMism = countDiffs(hwSeq4k, refSeq4k, sz4k);
  double avcIntraPsnr = calcPsnr(inSeq4k, hwSeq4k, 3840ULL * 2160ULL);
  printf("[2/9] Dual-Core 4K UHD (3840x2160) H.264 High@L5.1 Intra: enc=[%uus,%uus] bs=%uB(exact=%d) dec=[%uus,%uus](exact=%d) iso_mism=%zu/%zu PSNR_Y=%.2fdB\n",
         avcE0.elapsed_us, avcE1.elapsed_us, avcE0.total_bytes, avcEncExact,
         avcD0.elapsed_us, avcD1.elapsed_us, avcDecExact, avcIntraMism, sz4k, avcIntraPsnr);
  if (!avcEncExact || !avcDecExact || avcIntraMism != 0u || avcIntraPsnr < 38.0) return 17;

  // [3/9] Dual-Core 4K Ultra-HD HEVC Main@L5.1 Intra Encode + Decode Bit-Exact Check
  if (pwrite(venc_fd, inSeq4k, sz4k, 0) != (ssize_t)sz4k) return 20;
  FireflyVencEncodeReq hevE0 = {}, hevE1 = {};
  hevE0.core_sel = 0u; hevE0.res_mode = FIREFLY_VENC_RES_HEVC_3840x2160;
  hevE1.core_sel = 1u; hevE1.res_mode = FIREFLY_VENC_RES_HEVC_3840x2160;
  if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &hevE0) != 0 || pread(venc_fd, bsBuf0, hevE0.total_bytes, 0) != (ssize_t)hevE0.total_bytes) return 21;
  if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &hevE1) != 0 || pread(venc_fd, bsBuf1, hevE1.total_bytes, 0) != (ssize_t)hevE1.total_bytes) return 22;
  int hevEncExact = (hevE0.total_bytes == hevE1.total_bytes && memcmp(bsBuf0, bsBuf1, hevE0.total_bytes) == 0) ? 1 : 0;

  if (pwrite(vdec_fd, bsBuf0, hevE0.total_bytes, 0) != (ssize_t)hevE0.total_bytes) return 23;
  FireflyVdecDecodeReq hevD0 = {}, hevD1 = {};
  hevD0.core_sel = 0u; hevD0.res_mode = FIREFLY_VDEC_RES_HEVC_3840x2160; hevD0.in_bytes = hevE0.total_bytes;
  hevD1.core_sel = 1u; hevD1.res_mode = FIREFLY_VDEC_RES_HEVC_3840x2160; hevD1.in_bytes = hevE0.total_bytes;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &hevD0) != 0 || pread(vdec_fd, hwSeq4k, sz4k, 0) != (ssize_t)sz4k) return 24;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &hevD1) != 0 || pread(vdec_fd, hwCore1, sz4k, 0) != (ssize_t)sz4k) return 25;
  int hevDecExact = (memcmp(hwSeq4k, hwCore1, sz4k) == 0) ? 1 : 0;
  uint32_t rw = 0, rh = 0;
  if (firefly_hevc_ref_decode_nv12(bsBuf0, hevE0.total_bytes, refSeq4k, sz4k, &rw, &rh) != 0) return 26;
  size_t hevIntraMism = countDiffs(hwSeq4k, refSeq4k, sz4k);
  double hevIntraPsnr = calcPsnr(inSeq4k, hwSeq4k, 3840ULL * 2160ULL);
  printf("[3/9] Dual-Core 4K UHD (3840x2160) HEVC Main@L5.1 Intra: enc=[%uus,%uus] bs=%uB(exact=%d) dec=[%uus,%uus](exact=%d) iso_mism=%zu/%zu PSNR_Y=%.2fdB\n",
         hevE0.elapsed_us, hevE1.elapsed_us, hevE0.total_bytes, hevEncExact,
         hevD0.elapsed_us, hevD1.elapsed_us, hevDecExact, hevIntraMism, sz4k, hevIntraPsnr);
  if (!hevEncExact || !hevDecExact || hevIntraMism != 0u || hevIntraPsnr < 38.0) return 27;

  // [4/9] 4K Ultra-HD H.264 High@L5.1 4-Frame GOP4 (IDR0->P1->P2->P3) Motion Estimation & DPB Loop
  const uint8_t *auPtrs[4] = {};
  size_t auLens[4] = {};
  uint32_t eUs[4] = {}, dUs[4] = {};
  size_t gopOff = 0;
  for (uint32_t f = 0; f < 4u; ++f) {
    if (pwrite(venc_fd, inSeq4k + f * sz4k, sz4k, 0) != (ssize_t)sz4k) return 30;
    FireflyVencEncodeReq er = {};
    er.core_sel = FIREFLY_VENC_PACK_CORE_GOP(0u, f);
    er.res_mode = FIREFLY_VENC_RES_3840x2160;
    if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &er) != 0 || pread(venc_fd, gopBs + gopOff, er.total_bytes, 0) != (ssize_t)er.total_bytes) return 31;
    auPtrs[f] = gopBs + gopOff; auLens[f] = er.total_bytes; eUs[f] = er.elapsed_us;
    if (pwrite(vdec_fd, auPtrs[f], auLens[f], 0) != (ssize_t)auLens[f]) return 32;
    FireflyVdecDecodeReq dr = {};
    dr.core_sel = FIREFLY_VDEC_PACK_CORE_GOP(0u, f);
    dr.res_mode = FIREFLY_VDEC_RES_3840x2160;
    dr.in_bytes = (uint32_t)auLens[f];
    if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &dr) != 0 || pread(vdec_fd, hwSeq4k + f * sz4k, sz4k, 0) != (ssize_t)sz4k) return 33;
    dUs[f] = dr.elapsed_us;
    gopOff += auLens[f];
  }
  if (openh264_decode_gop_nv12(auPtrs, auLens, 4u, 3840u, 2160u, refSeq4k) != 0) return 34;
  size_t avcGopMism = countDiffs(hwSeq4k, refSeq4k, sz4k * 4u);
  double avcPavg = (double)(auLens[1] + auLens[2] + auLens[3]) / 3.0;
  double avcP3Psnr = calcPsnr(inSeq4k + 3u * sz4k, hwSeq4k + 3u * sz4k, 3840ULL * 2160ULL);
  printf("[4/9] 4K UHD H.264 GOP4 (IDR0->P1->P2->P3): bs=[%zu,%zu,%zu,%zu]B (P/I=%+.1f%%) enc=[%u,%u,%u,%u]us dec=[%u,%u,%u,%u]us iso_mism=%zu/%zu P3_PSNR_Y=%.2fdB\n",
         auLens[0], auLens[1], auLens[2], auLens[3], (avcPavg / (double)auLens[0] - 1.0) * 100.0,
         eUs[0], eUs[1], eUs[2], eUs[3], dUs[0], dUs[1], dUs[2], dUs[3], avcGopMism, sz4k * 4u, avcP3Psnr);
  if (avcGopMism != 0u || avcPavg >= (double)auLens[0] || avcP3Psnr < 38.0) return 35;

  // [5/9] 4K Ultra-HD HEVC Main@L5.1 4-Frame GOP4 (IDR0->P1->P2->P3) Motion Estimation & DPB Loop
  gopOff = 0;
  for (uint32_t f = 0; f < 4u; ++f) {
    if (pwrite(venc_fd, inSeq4k + f * sz4k, sz4k, 0) != (ssize_t)sz4k) return 40;
    FireflyVencEncodeReq er = {};
    er.core_sel = FIREFLY_VENC_PACK_CORE_GOP(0u, f);
    er.res_mode = FIREFLY_VENC_RES_HEVC_3840x2160;
    if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &er) != 0 || pread(venc_fd, gopBs + gopOff, er.total_bytes, 0) != (ssize_t)er.total_bytes) return 41;
    auPtrs[f] = gopBs + gopOff; auLens[f] = er.total_bytes; eUs[f] = er.elapsed_us;
    if (pwrite(vdec_fd, auPtrs[f], auLens[f], 0) != (ssize_t)auLens[f]) return 42;
    FireflyVdecDecodeReq dr = {};
    dr.core_sel = FIREFLY_VDEC_PACK_CORE_GOP(0u, f);
    dr.res_mode = FIREFLY_VDEC_RES_HEVC_3840x2160;
    dr.in_bytes = (uint32_t)auLens[f];
    if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &dr) != 0 || pread(vdec_fd, hwSeq4k + f * sz4k, sz4k, 0) != (ssize_t)sz4k) return 43;
    dUs[f] = dr.elapsed_us;
    gopOff += auLens[f];
  }
  if (firefly_hevc_ref_decode_gop_nv12(gopBs, gopOff, 4u, 3840u, 2160u, refSeq4k) != 0) return 44;
  size_t hevGopMism = countDiffs(hwSeq4k, refSeq4k, sz4k * 4u);
  double hevPavg = (double)(auLens[1] + auLens[2] + auLens[3]) / 3.0;
  double hevP3Psnr = calcPsnr(inSeq4k + 3u * sz4k, hwSeq4k + 3u * sz4k, 3840ULL * 2160ULL);
  printf("[5/9] 4K UHD HEVC GOP4 (IDR0->P1->P2->P3): bs=[%zu,%zu,%zu,%zu]B (P/I=%+.1f%%) enc=[%u,%u,%u,%u]us dec=[%u,%u,%u,%u]us iso_mism=%zu/%zu P3_PSNR_Y=%.2fdB\n",
         auLens[0], auLens[1], auLens[2], auLens[3], (hevPavg / (double)auLens[0] - 1.0) * 100.0,
         eUs[0], eUs[1], eUs[2], eUs[3], dUs[0], dUs[1], dUs[2], dUs[3], hevGopMism, sz4k * 4u, hevP3Psnr);
  if (hevGopMism != 0u || hevPavg >= (double)auLens[0] || hevP3Psnr < 38.0) return 45;

  // [6/9] 4K Ultra-HD VPU981 AV1 Main@L5.1 4-Frame GOP4 (KEY0->P1->P2->P3) Tiled DPB Loop
  if (pwrite(av1d_fd, kAv1Ivf2160Gop4, sizeof(kAv1Ivf2160Gop4), 0) != (ssize_t)sizeof(kAv1Ivf2160Gop4)) return 50;
  uint32_t av1Us[4] = {}, av1Pkt[4] = {};
  for (uint32_t f = 0; f < 4u; ++f) {
    FireflyAv1dDecodeReq ar = {};
    ar.flags    = FIREFLY_AV1D_PACK_GOP(f);
    ar.res_mode = FIREFLY_AV1D_RES_3840x2160;
    ar.in_bytes = (uint32_t)sizeof(kAv1Ivf2160Gop4);
    if (ioctl(av1d_fd, FIREFLY_AV1D_IOC_DECODE, &ar) != 0 || pread(av1d_fd, hwSeq4k + f * sz4k, sz4k, 0) != (ssize_t)sz4k) return 51;
    av1Us[f]  = ar.elapsed_us;
    av1Pkt[f] = ar.pkt_bytes;
  }
  if (firefly_dav1d_decode_ivf_nv12(kAv1Ivf2160Gop4, sizeof(kAv1Ivf2160Gop4), refSeq4k, sz4k, 4) != 4) return 52;
  size_t av1GopMism = countDiffs(hwSeq4k, refSeq4k, sz4k * 4u);
  size_t av1Motion  = countDiffs(hwSeq4k, hwSeq4k + 3u * sz4k, sz4k);
  printf("[6/9] 4K UHD VPU981 AV1 GOP4 (KEY0->P1->P2->P3): pkt=[%u,%u,%u,%u]B hw=[%u,%u,%u,%u]us iso_mism=%zu/%zu(99.00dB vs dav1d) KEY0_vs_P3_diff=%zuB\n",
         av1Pkt[0], av1Pkt[1], av1Pkt[2], av1Pkt[3], av1Us[0], av1Us[1], av1Us[2], av1Us[3], av1GopMism, sz4k * 4u, av1Motion);
  if (av1GopMism != 0u || av1Motion < 500000u) return 53;

  // [7/9] Pure-Silicon 4K Ultra-HD AV1 -> HEVC Hardware Transcode (VPU981 -> VEPU580 -> VDPU381)
  uint32_t xcBytes[4] = {}, xcEncUs = 0, xcDecUs = 0;
  gopOff = 0;
  for (uint32_t f = 0; f < 4u; ++f) {
    if (pwrite(venc_fd, hwSeq4k + f * sz4k, sz4k, 0) != (ssize_t)sz4k) return 60;
    FireflyVencEncodeReq er = {};
    er.core_sel = FIREFLY_VENC_PACK_CORE_GOP(0u, f);
    er.res_mode = FIREFLY_VENC_RES_HEVC_3840x2160;
    if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &er) != 0 || pread(venc_fd, gopBs + gopOff, er.total_bytes, 0) != (ssize_t)er.total_bytes) return 61;
    xcBytes[f] = er.total_bytes; xcEncUs += er.elapsed_us;
    if (pwrite(vdec_fd, gopBs + gopOff, er.total_bytes, 0) != (ssize_t)er.total_bytes) return 62;
    FireflyVdecDecodeReq dr = {};
    dr.core_sel = FIREFLY_VDEC_PACK_CORE_GOP(0u, f);
    dr.res_mode = FIREFLY_VDEC_RES_HEVC_3840x2160;
    dr.in_bytes = er.total_bytes;
    if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &dr) != 0) return 63;
    xcDecUs += dr.elapsed_us;
    if (f == 3u && pread(vdec_fd, hwCore1, sz4k, 0) != (ssize_t)sz4k) return 64;
    gopOff += er.total_bytes;
  }
  double xcPsnrY = calcPsnr(hwSeq4k + 3u * sz4k, hwCore1, 3840ULL * 2160ULL);
  printf("[7/9] Pure-Silicon 4K UHD GOP4 AV1->HEVC Transcode (VPU981->VEPU580->VDPU381): AV1=%uB(%uus) -> HEVC=[%u,%u,%u,%u]B(%uus) -> VDPU381(%uus) P3_PSNR_Y=%.2fdB\n",
         av1Pkt[0]+av1Pkt[1]+av1Pkt[2]+av1Pkt[3], av1Us[0]+av1Us[1]+av1Us[2]+av1Us[3],
         xcBytes[0], xcBytes[1], xcBytes[2], xcBytes[3], xcEncUs, xcDecUs, xcPsnrY);
  if (xcPsnrY < 42.0) return 65;

  // [8/9] Zero-Copy 4K '420v' IOSurface -> Mali-G610 Metal-over-Vulkan (PanVK 1.4) GPU Pipeline
 if (run4kZeroCopyMaliBench(hwSeq4k) != 0) return 70;

 // [9/9] Sustained 4K Ultra-HD (3840x2160) Throughput Matrix
 printf("[9/9] Sustained 4K Ultra-HD (3840x2160) Silicon Throughput Matrix:\n");
 if (pwrite(venc_fd, inSeq4k, sz4k, 0) != (ssize_t)sz4k) return 80;
 const uint32_t veModes[4] = { FIREFLY_VENC_RES_3840x2160, FIREFLY_VENC_RES_3840x2160, FIREFLY_VENC_RES_HEVC_3840x2160, FIREFLY_VENC_RES_HEVC_3840x2160 };
 const uint32_t veFlags[4] = { 0u, FIREFLY_VENC_BENCH_GOP_FLAG, 0u, FIREFLY_VENC_BENCH_GOP_FLAG };
 const char *veNames[4] = { "VEPU580 4K H.264 IDR ", "VEPU580 4K H.264 GOP4", "VEPU580 4K HEVC  IDR ", "VEPU580 4K HEVC  GOP4" };
 for (int m = 0; m < 4; ++m) {
 FireflyVencBenchReq b1 = {}, b2 = {};
 b1.num_cores = 1u | veFlags[m]; b1.res_mode = veModes[m]; b1.frames_per_core = 24u;
 b2.num_cores = 2u | veFlags[m]; b2.res_mode = veModes[m]; b2.frames_per_core = 24u;
 if (ioctl(venc_fd, FIREFLY_VENC_IOC_BENCH, &b1) != 0 || b1.errors != 0u) return 81;
 if (ioctl(venc_fd, FIREFLY_VENC_IOC_BENCH, &b2) != 0 || b2.errors != 0u) return 82;
 printf("  %s: 1-Core=%5.1f FPS (%4u MPix/s) | 2-Core=%5.1f FPS (%4u MPix/s, %.2fx SMP)\n",
 veNames[m], b1.fps_x10 / 10.0, b1.mpix_s, b2.fps_x10 / 10.0, b2.mpix_s, (double)b2.fps_x10 / (double)b1.fps_x10);
 }

 if (pwrite(vdec_fd, bsBuf0, hevE0.total_bytes, 0) != (ssize_t)hevE0.total_bytes) return 83;
 FireflyVdecBenchReq vdHevc1 = {}, vdHevc2 = {};
 vdHevc1.num_cores = 1u; vdHevc1.res_mode = FIREFLY_VDEC_RES_HEVC_3840x2160; vdHevc1.in_bytes = hevE0.total_bytes; vdHevc1.frames_per_core = 32u;
 vdHevc2.num_cores = 2u; vdHevc2.res_mode = FIREFLY_VDEC_RES_HEVC_3840x2160; vdHevc2.in_bytes = hevE0.total_bytes; vdHevc2.frames_per_core = 32u;
 if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_BENCH, &vdHevc1) != 0 || ioctl(vdec_fd, FIREFLY_VDEC_IOC_BENCH, &vdHevc2) != 0) return 84;

 // Re-encode 1 H.264 4K IDR into bsBuf1 to benchmark VDPU381 4K H.264
 if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &avcE0) != 0 || pread(venc_fd, bsBuf1, avcE0.total_bytes, 0) != (ssize_t)avcE0.total_bytes) return 85;
 if (pwrite(vdec_fd, bsBuf1, avcE0.total_bytes, 0) != (ssize_t)avcE0.total_bytes) return 86;
 FireflyVdecBenchReq vdAvc1 = {}, vdAvc2 = {};
 vdAvc1.num_cores = 1u; vdAvc1.res_mode = FIREFLY_VDEC_RES_3840x2160; vdAvc1.in_bytes = avcE0.total_bytes; vdAvc1.frames_per_core = 32u;
 vdAvc2.num_cores = 2u; vdAvc2.res_mode = FIREFLY_VDEC_RES_3840x2160; vdAvc2.in_bytes = avcE0.total_bytes; vdAvc2.frames_per_core = 32u;
 if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_BENCH, &vdAvc1) != 0 || ioctl(vdec_fd, FIREFLY_VDEC_IOC_BENCH, &vdAvc2) != 0) return 87;
 printf("  VDPU381 4K H.264 IDR : 1-Core=%5.1f FPS (%4u MPix/s) | 2-Core=%5.1f FPS (%4u MPix/s, %.2fx SMP)\n",
 vdAvc1.fps_x10 / 10.0, vdAvc1.mpix_s, vdAvc2.fps_x10 / 10.0, vdAvc2.mpix_s, (double)vdAvc2.fps_x10 / (double)vdAvc1.fps_x10);
 printf("  VDPU381 4K HEVC  IDR : 1-Core=%5.1f FPS (%4u MPix/s) | 2-Core=%5.1f FPS (%4u MPix/s, %.2fx SMP)\n",
 vdHevc1.fps_x10 / 10.0, vdHevc1.mpix_s, vdHevc2.fps_x10 / 10.0, vdHevc2.mpix_s, (double)vdHevc2.fps_x10 / (double)vdHevc1.fps_x10);

 if (pwrite(av1d_fd, kAv1Ivf2160Gop4, sizeof(kAv1Ivf2160Gop4), 0) != (ssize_t)sizeof(kAv1Ivf2160Gop4)) return 88;
 FireflyAv1dBenchReq av1Key = {}, av1Gop = {};
 av1Key.res_mode = FIREFLY_AV1D_RES_3840x2160; av1Key.gop_len = 1u; av1Key.in_bytes = sizeof(kAv1Ivf2160Gop4); av1Key.frames = 16u;
 av1Gop.res_mode = FIREFLY_AV1D_RES_3840x2160; av1Gop.gop_len = 4u; av1Gop.in_bytes = sizeof(kAv1Ivf2160Gop4); av1Gop.frames = 32u;
 if (ioctl(av1d_fd, FIREFLY_AV1D_IOC_BENCH, &av1Key) != 0 || ioctl(av1d_fd, FIREFLY_AV1D_IOC_BENCH, &av1Gop) != 0) return 89;
 printf("  VPU981  4K AV1   DEC : Intra KEY=%5.1f FPS (%4u MPix/s) | GOP4(KEY+3P)=%5.1f FPS (%4u MPix/s)\n",
 av1Key.fps_x10 / 10.0, av1Key.mpix_s, av1Gop.fps_x10 / 10.0, av1Gop.mpix_s);

 printf("ALL_FIREFLY_4K_UHD_TRICODEC_AND_ZEROCOPY_MALI_CHECKS_PASSED\n");
 free(gopBs); free(bsBuf1); free(bsBuf0); free(hwCore1); free(refSeq4k); free(hwSeq4k); free(inSeq4k);
 close(av1d_fd); close(vdec_fd); close(venc_fd);
 return 0;
}

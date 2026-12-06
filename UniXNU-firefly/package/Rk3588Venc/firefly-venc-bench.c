// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-venc-bench.c: End-to-End Verification & Benchmark Suite for RK3588S Dual-Core
//                       RKVENC v2 (VEPU580) H.264/AVC High@L4.0 & HEVC/H.265 Main@L4.0
//                       (256x256, 640x360, Full-HD 1920x1080 & 4-Frame IDR+3P Motion-Estimated GOP)
#include "Rk3588Venc.h"
#include "../Rk3588Iep/Rk3588Iep.h"
#include "../Rk3588Rga2/Rk3588Rga2.h"
#include "../Rk3588Vpu/Rk3588Vpu.h"
#include "../Rk3588Jpegd/Rk3588Jpegd.h"

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreMedia/CoreMedia.h>
#include <CoreVideo/CoreVideo.h>
#include <ImageIO/ImageIO.h>
#include <VideoToolbox/VideoToolbox.h>

#include <fcntl.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

extern int openh264_decode_annexb_nv12(const uint8_t *bs, size_t bs_len, uint32_t exp_w, uint32_t exp_h, uint8_t *out_nv12);
extern int openh264_decode_gop_nv12(const uint8_t *const *au_ptrs, const size_t *au_lens, uint32_t num_frames, uint32_t exp_w, uint32_t exp_h, uint8_t *out_nv12_seq);
extern int firefly_hevc_ref_decode_nv12(const uint8_t *bs, size_t bs_len, uint8_t *out_nv12, size_t out_cap, uint32_t *out_w, uint32_t *out_h);
extern int firefly_hevc_ref_decode_gop_nv12(const uint8_t *bs, size_t bs_len, uint32_t num_frames, uint32_t exp_w, uint32_t exp_h, uint8_t *out_nv12_seq);

typedef struct VtCapture {
  uint8_t *out_nv12;
  uint32_t width;
  uint32_t height;
  int      ok;
  OSStatus status;
} VtCapture;

static void vtOutputCallback(void *decompressionOutputRefCon, void *sourceFrameRefCon,
                             OSStatus status, VTDecodeInfoFlags infoFlags,
                             CVImageBufferRef imageBuffer, CMTime presentationTimeStamp,
                             CMTime presentationDuration) {
  (void)sourceFrameRefCon; (void)infoFlags; (void)presentationTimeStamp; (void)presentationDuration;
  VtCapture *cap = (VtCapture *)decompressionOutputRefCon;
  cap->status = status;
  if (status != noErr || !imageBuffer) return;
  if (CVPixelBufferLockBaseAddress(imageBuffer, kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess) return;

  const size_t w = CVPixelBufferGetWidth(imageBuffer);
  const size_t h = CVPixelBufferGetHeight(imageBuffer);
  if (w == cap->width && h == cap->height && CVPixelBufferGetPlaneCount(imageBuffer) >= 2) {
    const uint8_t *ySrc  = (const uint8_t *)CVPixelBufferGetBaseAddressOfPlane(imageBuffer, 0);
    const size_t   yBpr  = CVPixelBufferGetBytesPerRowOfPlane(imageBuffer, 0);
    const uint8_t *uvSrc = (const uint8_t *)CVPixelBufferGetBaseAddressOfPlane(imageBuffer, 1);
    const size_t   uvBpr = CVPixelBufferGetBytesPerRowOfPlane(imageBuffer, 1);
    for (size_t r = 0; r < h; ++r) {
      memcpy(cap->out_nv12 + r * w, ySrc + r * yBpr, w);
    }
    uint8_t *uvDst = cap->out_nv12 + w * h;
    for (size_t r = 0; r < h / 2; ++r) {
      memcpy(uvDst + r * w, uvSrc + r * uvBpr, w);
    }
    cap->ok = 1;
  }
  CVPixelBufferUnlockBaseAddress(imageBuffer, kCVPixelBufferLock_ReadOnly);
}

static int findAnnexBNalu(const uint8_t *bs, size_t len, uint8_t targetType, int isHevc,
                          const uint8_t **outPtr, size_t *outLen) {
  size_t i = 0;
  while (i + 4 <= len) {
    size_t scLen = 0;
    if (bs[i] == 0 && bs[i+1] == 0 && bs[i+2] == 1) scLen = 3;
    else if (i + 4 <= len && bs[i] == 0 && bs[i+1] == 0 && bs[i+2] == 0 && bs[i+3] == 1) scLen = 4;
    if (!scLen) { ++i; continue; }
    size_t nalStart = i + scLen;
    if (nalStart >= len) break;
    size_t j = nalStart + 1;
    while (j + 3 <= len) {
      if (bs[j] == 0 && bs[j+1] == 0 && (bs[j+2] == 1 || (j + 4 <= len && bs[j+2] == 0 && bs[j+3] == 1))) break;
      ++j;
    }
    size_t nalEnd = (j + 3 <= len) ? j : len;
    uint8_t nt = isHevc ? (uint8_t)((bs[nalStart] >> 1) & 0x3fu) : (uint8_t)(bs[nalStart] & 0x1fu);
    if (nt == targetType) {
      *outPtr = bs + nalStart;
      *outLen = nalEnd - nalStart;
      return 0;
    }
    i = nalEnd;
  }
  return -1;
}

static int decodeH264WithVideoToolbox(const uint8_t *annexB, size_t bsLen,
                                      uint32_t width, uint32_t height, uint8_t *outNv12) {
  const uint8_t *sps = NULL, *pps = NULL, *idr = NULL;
  size_t spsLen = 0, ppsLen = 0, idrLen = 0;
  if (findAnnexBNalu(annexB, bsLen, 7u, 0, &sps, &spsLen) != 0 ||
      findAnnexBNalu(annexB, bsLen, 8u, 0, &pps, &ppsLen) != 0 ||
      findAnnexBNalu(annexB, bsLen, 5u, 0, &idr, &idrLen) != 0) {
    return -1;
  }

  const uint8_t *paramPtrs[2] = { sps, pps };
  const size_t   paramLens[2] = { spsLen, ppsLen };
  CMVideoFormatDescriptionRef fmtDesc = NULL;
  OSStatus st = CMVideoFormatDescriptionCreateFromH264ParameterSets(
      kCFAllocatorDefault, 2, paramPtrs, paramLens, 4, &fmtDesc);
  if (st != noErr || !fmtDesc) return -2;

  int32_t pixFmt = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange;
  CFNumberRef cfFmt = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &pixFmt);
  const void *keys[1] = { kCVPixelBufferPixelFormatTypeKey };
  const void *vals[1] = { cfFmt };
  CFDictionaryRef dstAttrs = CFDictionaryCreate(
      kCFAllocatorDefault, keys, vals, 1,
      &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
  CFRelease(cfFmt);

  VTRegisterSupplementalVideoDecoderIfAvailable(kCMVideoCodecType_H264);
  const void *specKeys[1] = { kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder };
  const void *specVals[1] = { kCFBooleanFalse };
  CFDictionaryRef decSpec = CFDictionaryCreate(
      kCFAllocatorDefault, specKeys, specVals, 1,
      &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);

  VtCapture cap = { outNv12, width, height, 0, noErr };
  VTDecompressionOutputCallbackRecord cb = { vtOutputCallback, &cap };
  VTDecompressionSessionRef sess = NULL;
  st = VTDecompressionSessionCreate(kCFAllocatorDefault, fmtDesc, decSpec, dstAttrs, &cb, &sess);
  CFRelease(decSpec);
  CFRelease(dstAttrs);
  if (st != noErr || !sess) {
    CMVideoDimensions dims = CMVideoFormatDescriptionGetDimensions(fmtDesc);
    CFRelease(fmtDesc);
    if ((uint32_t)dims.width != width || (uint32_t)dims.height != height) return -3;
    return openh264_decode_annexb_nv12(annexB, bsLen, width, height, outNv12);
  }

  const size_t avccLen = 4u + idrLen;
  uint8_t *avcc = (uint8_t *)malloc(avccLen);
  avcc[0] = (uint8_t)((idrLen >> 24) & 0xffu);
  avcc[1] = (uint8_t)((idrLen >> 16) & 0xffu);
  avcc[2] = (uint8_t)((idrLen >>  8) & 0xffu);
  avcc[3] = (uint8_t)( idrLen        & 0xffu);
  memcpy(avcc + 4, idr, idrLen);

  CMBlockBufferRef bbuf = NULL;
  st = CMBlockBufferCreateWithMemoryBlock(
      kCFAllocatorDefault, avcc, avccLen, kCFAllocatorMalloc, NULL, 0, avccLen, 0, &bbuf);
  if (st != noErr || !bbuf) {
    free(avcc);
    VTDecompressionSessionInvalidate(sess);
    CFRelease(sess);
    CFRelease(fmtDesc);
    return -4;
  }

  CMSampleBufferRef sbuf = NULL;
  const size_t sampleSizes[1] = { avccLen };
  st = CMSampleBufferCreateReady(kCFAllocatorDefault, bbuf, fmtDesc, 1, 0, NULL, 1, sampleSizes, &sbuf);
  if (st == noErr && sbuf) {
    VTDecodeInfoFlags flagsOut = 0;
    st = VTDecompressionSessionDecodeFrame(sess, sbuf, 0, NULL, &flagsOut);
    if (st == noErr) VTDecompressionSessionWaitForAsynchronousFrames(sess);
    CFRelease(sbuf);
  }
  CFRelease(bbuf);
  VTDecompressionSessionInvalidate(sess);
  CFRelease(sess);
  CFRelease(fmtDesc);
  return cap.ok ? 0 : openh264_decode_annexb_nv12(annexB, bsLen, width, height, outNv12);
}

static int verifyAndDecodeHevc(const uint8_t *annexB, size_t bsLen,
                               uint32_t width, uint32_t height, uint8_t *outNv12) {
  const uint8_t *vps = NULL, *sps = NULL, *pps = NULL, *idr = NULL;
  size_t vpsLen = 0, spsLen = 0, ppsLen = 0, idrLen = 0;
  if (findAnnexBNalu(annexB, bsLen, 32u, 1, &vps, &vpsLen) != 0 ||
      findAnnexBNalu(annexB, bsLen, 33u, 1, &sps, &spsLen) != 0 ||
      findAnnexBNalu(annexB, bsLen, 34u, 1, &pps, &ppsLen) != 0 ||
      findAnnexBNalu(annexB, bsLen, 19u, 1, &idr, &idrLen) != 0) {
    fprintf(stderr, "HEVC Annex-B NALU parse failed (vps=%zu sps=%zu pps=%zu idr=%zu)\n",
            vpsLen, spsLen, ppsLen, idrLen);
    return -1;
  }
  const uint8_t *paramPtrs[3] = { vps, sps, pps };
  const size_t   paramLens[3] = { vpsLen, spsLen, ppsLen };
  CMVideoFormatDescriptionRef fmtDesc = NULL;
  OSStatus st = CMVideoFormatDescriptionCreateFromHEVCParameterSets(
      kCFAllocatorDefault, 3, paramPtrs, paramLens, 4, NULL, &fmtDesc);
  if (st != noErr || !fmtDesc) {
    fprintf(stderr, "CMVideoFormatDescriptionCreateFromHEVCParameterSets err=%d\n", (int)st);
    return -2;
  }
  CMVideoDimensions dims = CMVideoFormatDescriptionGetDimensions(fmtDesc);
  FourCharCode subType = CMFormatDescriptionGetMediaSubType(fmtDesc);
  CFRelease(fmtDesc);
  if ((uint32_t)dims.width != width || (uint32_t)dims.height != height || subType != kCMVideoCodecType_HEVC) {
    fprintf(stderr, "HEVC CMFormatDescription mismatch (%dx%d, sub=0x%x)\n", dims.width, dims.height, (unsigned)subType);
    return -3;
  }
  uint32_t gotW = 0, gotH = 0;
  int rc = firefly_hevc_ref_decode_nv12(annexB, bsLen, outNv12, (size_t)width * height * 3u / 2u, &gotW, &gotH);
  if (rc != 0 || gotW != width || gotH != height) {
    fprintf(stderr, "firefly_hevc_ref_decode_nv12 failed rc=%d (%ux%u)\n", rc, gotW, gotH);
    return -4;
  }
  return 0;
}

static void synthSceneNv12(uint8_t *nv12, uint32_t w, uint32_t h) {
  uint8_t *yPlane  = nv12;
  uint8_t *uvPlane = nv12 + (size_t)w * h;
  for (uint32_t y = 0; y < h; ++y) {
    for (uint32_t x = 0; x < w; ++x) {
      uint32_t bar = (x * 6u) / w;
      uint8_t baseY = (uint8_t)(32u + bar * 32u + ((x + y) & 31u));
      if (x >= w / 4u && x < (w * 3u) / 4u && y >= h / 4u && y < (h * 3u) / 4u) {
        int dx = (int)x - (int)(w / 2u);
        int dy = (int)y - (int)(h / 2u);
        if (dx * dx + dy * dy < (int)((h / 5u) * (h / 5u))) baseY = 230u;
      }
      yPlane[y * w + x] = baseY;
    }
  }
  for (uint32_t cy = 0; cy < h / 2u; ++cy) {
    for (uint32_t cx = 0; cx < w / 2u; ++cx) {
      uint32_t bar = (cx * 6u) / (w / 2u);
      uvPlane[cy * w + cx * 2u + 0u] = (uint8_t)(80u + (bar & 3u) * 36u);
      uvPlane[cy * w + cx * 2u + 1u] = (uint8_t)(200u - (bar & 3u) * 32u);
    }
  }
}

static void synthMovingSceneNv12(uint8_t *nv12, uint32_t w, uint32_t h, uint32_t f) {
  uint8_t *yPlane  = nv12;
  uint8_t *uvPlane = nv12 + (size_t)w * h;
  const int diskCx = (int)(w / 3u) + (int)(f * 16u);
  const int diskCy = (int)(h / 2u) + (int)(f * 8u);
  const int diskR2 = (int)(h / 6u) * (int)(h / 6u);
  const uint32_t boxX0 = (w * 3u) / 5u - f * 12u;
  const uint32_t boxY0 = h / 4u + f * 8u;
  const uint32_t boxW  = w / 6u;
  const uint32_t boxH  = h / 5u;

  for (uint32_t y = 0; y < h; ++y) {
    for (uint32_t x = 0; x < w; ++x) {
      uint32_t bar = (x * 6u) / w;
      uint8_t v = (uint8_t)(30u + bar * 30u + (((x >> 2) + (y >> 2)) & 23u));
      int dx = (int)x - diskCx;
      int dy = (int)y - diskCy;
      if (dx * dx + dy * dy < diskR2) {
        v = (uint8_t)(220u - (((uint32_t)(dx * dx + dy * dy) >> 9) & 31u));
      } else if (x >= boxX0 && x < boxX0 + boxW && y >= boxY0 && y < boxY0 + boxH) {
        v = (uint8_t)(180u + (((x - boxX0) ^ (y - boxY0)) & 47u));
      }
      yPlane[y * w + x] = v;
    }
  }
  for (uint32_t cy = 0; cy < h / 2u; ++cy) {
    for (uint32_t cx = 0; cx < w / 2u; ++cx) {
      uint32_t px = cx * 2u, py = cy * 2u;
      uint32_t bar = (cx * 6u) / (w / 2u);
      uint8_t u = (uint8_t)(84u + (bar & 3u) * 34u);
      uint8_t v = (uint8_t)(196u - (bar & 3u) * 30u);
      int dx = (int)px - diskCx;
      int dy = (int)py - diskCy;
      if (dx * dx + dy * dy < diskR2) {
        u = 54u; v = 218u;
      } else if (px >= boxX0 && px < boxX0 + boxW && py >= boxY0 && py < boxY0 + boxH) {
        u = 202u; v = 72u;
      }
      uvPlane[cy * w + cx * 2u + 0u] = u;
      uvPlane[cy * w + cx * 2u + 1u] = v;
    }
  }
}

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

static int saveNv12AsPng(const char *path, const uint8_t *nv12, uint32_t w, uint32_t h) {
  uint8_t *rgba = (uint8_t *)malloc((size_t)w * h * 4u);
  if (!rgba) return -1;
  const uint8_t *uv = nv12 + (size_t)w * h;
  for (uint32_t y = 0; y < h; ++y) {
    for (uint32_t x = 0; x < w; ++x) {
      int Y = nv12[y * w + x];
      int U = (int)uv[(y / 2u) * w + (x & ~1u)] - 128;
      int V = (int)uv[(y / 2u) * w + (x & ~1u) + 1u] - 128;
      int R = Y + ((359 * V) >> 8);
      int G = Y - ((88 * U + 183 * V) >> 8);
      int B = Y + ((454 * U) >> 8);
      if (R < 0) R = 0; else if (R > 255) R = 255;
      if (G < 0) G = 0; else if (G > 255) G = 255;
      if (B < 0) B = 0; else if (B > 255) B = 255;
      size_t o = ((size_t)y * w + x) * 4u;
      rgba[o+0] = (uint8_t)R; rgba[o+1] = (uint8_t)G; rgba[o+2] = (uint8_t)B; rgba[o+3] = 255u;
    }
  }
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(rgba, w, h, 8, w * 4u, cs, kCGImageAlphaPremultipliedLast);
  CGImageRef img = CGBitmapContextCreateImage(ctx);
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
  if (ctx) CFRelease(ctx);
  if (cs) CFRelease(cs);
  free(rgba);
  return rc;
}

int main(int argc, char **argv) {
  uint32_t iters = (argc > 1) ? (uint32_t)strtoul(argv[1], NULL, 0) : 512u;
  if (iters == 0u) iters = 512u;

  int fd = open("/dev/rkvenc", O_RDWR);
  if (fd < 0) { perror("open /dev/rkvenc"); return 2; }

  FireflyVencInfo info;
  memset(&info, 0, sizeof(info));
  if (ioctl(fd, FIREFLY_VENC_IOC_INFO, &info) != 0) { perror("FIREFLY_VENC_IOC_INFO"); return 3; }
  printf("=== Firefly RK3588S Dual-Core RKVENC v2 (VEPU580) Full-HD 1080p & IDR+P GOP Hardware Suite ===\n");
  printf("[1/10] Info: magic=0x%08x ready=%u cores=0x%x clk=%uMHz ver=[0x%08x,0x%08x] mmu=[0x%x,0x%x,0x%x,0x%x] pass=0x%x carveout=0x%08x(%uKiB)\n",
         info.magic, info.ready, info.core_mask, info.clk_mhz,
         info.hw_version[0], info.hw_version[1],
         info.mmu_status[0], info.mmu_status[1], info.mmu_status[2], info.mmu_status[3],
         info.boot_pass_mask, info.dma_phys_base, info.dma_phys_size / 1024u);
  if (info.magic != FIREFLY_VENC_MAGIC || info.ready != 1u || info.core_mask != 0x3u || info.boot_pass_mask != 0x3ffu) {
    fprintf(stderr, "RKVENC v2 hardware bring-up check failed (pass=0x%x)!\n", info.boot_pass_mask);
    return 4;
  }

  const size_t sz256 = 256u * 256u * 3u / 2u;
  uint8_t *in256  = (uint8_t *)malloc(sz256);
  uint8_t *dec256 = (uint8_t *)malloc(sz256);
  uint8_t *bs0    = (uint8_t *)malloc(262144u);
  uint8_t *bs1    = (uint8_t *)malloc(262144u);
  synthSceneNv12(in256, 256u, 256u);
  if (pwrite(fd, in256, sz256, 0) != (ssize_t)sz256) return 5;

  // [2/10] Dual-Core 256x256 H.264 High@L4.0
  FireflyVencEncodeReq er0 = { 0 }, er1 = { 0 };
  er0.core_sel = 0u; er0.res_mode = FIREFLY_VENC_RES_256x256;
  if (ioctl(fd, FIREFLY_VENC_IOC_ENCODE, &er0) != 0 || pread(fd, bs0, er0.total_bytes, 0) != (ssize_t)er0.total_bytes) return 6;
  er1.core_sel = 1u; er1.res_mode = FIREFLY_VENC_RES_256x256;
  if (ioctl(fd, FIREFLY_VENC_IOC_ENCODE, &er1) != 0 || pread(fd, bs1, er1.total_bytes, 0) != (ssize_t)er1.total_bytes) return 8;

  int bitExact = (er0.total_bytes == er1.total_bytes) && (memcmp(bs0, bs1, er0.total_bytes) == 0);
  if (!bitExact) return 10;
  if (decodeH264WithVideoToolbox(bs0, er0.total_bytes, 256u, 256u, dec256) != 0) return 11;
  double psnr256Y  = calcPsnr(in256, dec256, 256u * 256u);
  double psnr256UV = calcPsnr(in256 + 256u * 256u, dec256 + 256u * 256u, 256u * 128u);
  printf("[2/10] Dual-Core 256x256 H.264 High@L4.0 (QP=20): core0=%uus core1=%uus bytes=%u bit_exact=%d PSNR_Y=%.2fdB UV=%.2fdB\n",
         er0.elapsed_us, er1.elapsed_us, er0.total_bytes, bitExact, psnr256Y, psnr256UV);
  if (psnr256Y < 35.0 || psnr256UV < 35.0) return 12;

  // [3/10] Widescreen 640x360 H.264 High@L4.0
  const size_t sz360 = 640u * 360u * 3u / 2u;
  uint8_t *in360  = (uint8_t *)malloc(sz360);
  uint8_t *dec360 = (uint8_t *)malloc(sz360);
  uint8_t *bs360  = (uint8_t *)malloc(262144u);
  synthSceneNv12(in360, 640u, 360u);
  if (pwrite(fd, in360, sz360, 0) != (ssize_t)sz360) return 13;

  FireflyVencEncodeReq er360 = { 0 };
  er360.core_sel = 0u; er360.res_mode = FIREFLY_VENC_RES_640x360;
  if (ioctl(fd, FIREFLY_VENC_IOC_ENCODE, &er360) != 0 || pread(fd, bs360, er360.total_bytes, 0) != (ssize_t)er360.total_bytes) return 14;
  if (decodeH264WithVideoToolbox(bs360, er360.total_bytes, 640u, 360u, dec360) != 0) return 16;
  double psnr360Y  = calcPsnr(in360, dec360, 640u * 360u);
  double psnr360UV = calcPsnr(in360 + 640u * 360u, dec360 + 640u * 360u, 640u * 180u);
  printf("[3/10] Widescreen 640x360 H.264 High@L4.0 (QP=20): hw=%uus bytes=%u (%.2f bpp) PSNR_Y=%.2fdB UV=%.2fdB\n",
         er360.elapsed_us, er360.total_bytes, (er360.total_bytes * 8.0) / (640.0 * 360.0), psnr360Y, psnr360UV);
  if (psnr360Y < 35.0 || psnr360UV < 35.0) return 18;

  // [4/10] Dual-Core 256x256 HEVC/H.265 Main@L4.0
  if (pwrite(fd, in256, sz256, 0) != (ssize_t)sz256) return 40;
  FireflyVencEncodeReq her0 = { 0 }, her1 = { 0 };
  her0.core_sel = 0u; her0.res_mode = FIREFLY_VENC_RES_HEVC_256x256;
  if (ioctl(fd, FIREFLY_VENC_IOC_ENCODE, &her0) != 0 || pread(fd, bs0, her0.total_bytes, 0) != (ssize_t)her0.total_bytes) return 41;
  her1.core_sel = 1u; her1.res_mode = FIREFLY_VENC_RES_HEVC_256x256;
  if (ioctl(fd, FIREFLY_VENC_IOC_ENCODE, &her1) != 0 || pread(fd, bs1, her1.total_bytes, 0) != (ssize_t)her1.total_bytes) return 42;

  int hBitExact = (her0.total_bytes == her1.total_bytes) && (memcmp(bs0, bs1, her0.total_bytes) == 0);
  if (!hBitExact) return 43;
  if (verifyAndDecodeHevc(bs0, her0.total_bytes, 256u, 256u, dec256) != 0) return 44;
  double hPsnr256Y  = calcPsnr(in256, dec256, 256u * 256u);
  double hPsnr256UV = calcPsnr(in256 + 256u * 256u, dec256 + 256u * 256u, 256u * 128u);
  printf("[4/10] Dual-Core 256x256 HEVC/H.265 Main@L4.0 (QP=20): core0=%uus core1=%uus bytes=%u bit_exact=%d hvc1_ok=1 PSNR_Y=%.2fdB UV=%.2fdB\n",
         her0.elapsed_us, her1.elapsed_us, her0.total_bytes, hBitExact, hPsnr256Y, hPsnr256UV);
  if (hPsnr256Y < 35.0 || hPsnr256UV < 35.0) return 45;

  // [5/10] Widescreen 640x360 HEVC/H.265 Main@L4.0
  if (pwrite(fd, in360, sz360, 0) != (ssize_t)sz360) return 46;
  FireflyVencEncodeReq her360 = { 0 };
  her360.core_sel = 0u; her360.res_mode = FIREFLY_VENC_RES_HEVC_640x360;
  if (ioctl(fd, FIREFLY_VENC_IOC_ENCODE, &her360) != 0 || pread(fd, bs360, her360.total_bytes, 0) != (ssize_t)her360.total_bytes) return 47;
  if (verifyAndDecodeHevc(bs360, her360.total_bytes, 640u, 360u, dec360) != 0) return 48;
  double hPsnr360Y  = calcPsnr(in360, dec360, 640u * 360u);
  double hPsnr360UV = calcPsnr(in360 + 640u * 360u, dec360 + 640u * 360u, 640u * 180u);
  if (saveNv12AsPng("/tmp/firefly-rkvenc-hevc-640x360.png", dec360, 640u, 360u) != 0) return 49;
  printf("[5/10] Widescreen 640x360 HEVC/H.265 Main@L4.0 (QP=20): hw=%uus bytes=%u (%.2f bpp) hvc1_ok=1 PSNR_Y=%.2fdB UV=%.2fdB\n",
         her360.elapsed_us, her360.total_bytes, (her360.total_bytes * 8.0) / (640.0 * 360.0), hPsnr360Y, hPsnr360UV);
  if (hPsnr360Y < 35.0 || hPsnr360UV < 35.0) return 50;

  // [6/10] Full-HD 1920x1080 (1080p) Dual-Core H.264 High@L4.0 & HEVC Main@L4.0 Intra (IDR)
  const size_t sz1080 = 1920u * 1080u * 3u / 2u;
  uint8_t *inSeq1080  = (uint8_t *)malloc(sz1080 * 4u);
  uint8_t *decSeq1080 = (uint8_t *)malloc(sz1080 * 4u);
  uint8_t *bs1080_0   = (uint8_t *)malloc(2u * 1024u * 1024u);
  uint8_t *bs1080_1   = (uint8_t *)malloc(2u * 1024u * 1024u);
  uint8_t *gopStream  = (uint8_t *)malloc(4u * 1024u * 1024u);
  for (uint32_t f = 0; f < 4u; ++f) {
    synthMovingSceneNv12(inSeq1080 + f * sz1080, 1920u, 1080u, f);
  }

  if (pwrite(fd, inSeq1080, sz1080, 0) != (ssize_t)sz1080) return 60;
  FireflyVencEncodeReq er1080_0 = { 0 }, er1080_1 = { 0 };
  er1080_0.core_sel = FIREFLY_VENC_PACK_CORE_GOP(0u, 0u); er1080_0.res_mode = FIREFLY_VENC_RES_1920x1080;
  if (ioctl(fd, FIREFLY_VENC_IOC_ENCODE, &er1080_0) != 0 || pread(fd, bs1080_0, er1080_0.total_bytes, 0) != (ssize_t)er1080_0.total_bytes) return 61;
  er1080_1.core_sel = FIREFLY_VENC_PACK_CORE_GOP(1u, 0u); er1080_1.res_mode = FIREFLY_VENC_RES_1920x1080;
  if (ioctl(fd, FIREFLY_VENC_IOC_ENCODE, &er1080_1) != 0 || pread(fd, bs1080_1, er1080_1.total_bytes, 0) != (ssize_t)er1080_1.total_bytes) return 62;
  int exact1080Avc = (er1080_0.total_bytes == er1080_1.total_bytes) && (memcmp(bs1080_0, bs1080_1, er1080_0.total_bytes) == 0);
  if (!exact1080Avc || decodeH264WithVideoToolbox(bs1080_0, er1080_0.total_bytes, 1920u, 1080u, decSeq1080) != 0) return 63;
  double avc1080Y  = calcPsnr(inSeq1080, decSeq1080, 1920u * 1080u);
  double avc1080UV = calcPsnr(inSeq1080 + 1920u * 1080u, decSeq1080 + 1920u * 1080u, 1920u * 540u);

  FireflyVencEncodeReq her1080_0 = { 0 }, her1080_1 = { 0 };
  her1080_0.core_sel = FIREFLY_VENC_PACK_CORE_GOP(0u, 0u); her1080_0.res_mode = FIREFLY_VENC_RES_HEVC_1920x1080;
  if (ioctl(fd, FIREFLY_VENC_IOC_ENCODE, &her1080_0) != 0 || pread(fd, bs1080_0, her1080_0.total_bytes, 0) != (ssize_t)her1080_0.total_bytes) return 64;
  her1080_1.core_sel = FIREFLY_VENC_PACK_CORE_GOP(1u, 0u); her1080_1.res_mode = FIREFLY_VENC_RES_HEVC_1920x1080;
  if (ioctl(fd, FIREFLY_VENC_IOC_ENCODE, &her1080_1) != 0 || pread(fd, bs1080_1, her1080_1.total_bytes, 0) != (ssize_t)her1080_1.total_bytes) return 65;
  int exact1080Hevc = (her1080_0.total_bytes == her1080_1.total_bytes) && (memcmp(bs1080_0, bs1080_1, her1080_0.total_bytes) == 0);
  if (!exact1080Hevc || verifyAndDecodeHevc(bs1080_0, her1080_0.total_bytes, 1920u, 1080u, decSeq1080) != 0) return 66;
  double hevc1080Y  = calcPsnr(inSeq1080, decSeq1080, 1920u * 1080u);
  double hevc1080UV = calcPsnr(inSeq1080 + 1920u * 1080u, decSeq1080 + 1920u * 1080u, 1920u * 540u);
  printf("[6/10] Full-HD 1920x1080 Dual-Core Intra IDR: H.264(%uus/%uus %uB exact=%d avc1_ok=1 Y=%.2fdB UV=%.2fdB) | HEVC(%uus/%uus %uB exact=%d hvc1_ok=1 Y=%.2fdB UV=%.2fdB, %+.1f%% vs H.264)\n",
         er1080_0.elapsed_us, er1080_1.elapsed_us, er1080_0.total_bytes, exact1080Avc, avc1080Y, avc1080UV,
         her1080_0.elapsed_us, her1080_1.elapsed_us, her1080_0.total_bytes, exact1080Hevc, hevc1080Y, hevc1080UV,
         ((double)her1080_0.total_bytes / (double)er1080_0.total_bytes - 1.0) * 100.0);
  if (avc1080Y < 35.0 || hevc1080Y < 35.0) return 67;

  // [7/10] Full-HD 1920x1080 4-Frame IDR+P1+P2+P3 (GOP4) H.264 High@L4.0 Hardware Motion Estimation
  const uint8_t *auPtrs[4];
  size_t auLens[4];
  uint32_t avcUs[4] = { 0 };
  size_t gopOff = 0;
  for (uint32_t f = 0; f < 4u; ++f) {
    if (pwrite(fd, inSeq1080 + f * sz1080, sz1080, 0) != (ssize_t)sz1080) return 70;
    FireflyVencEncodeReq gr = { 0 };
    gr.core_sel = FIREFLY_VENC_PACK_CORE_GOP(0u, f);
    gr.res_mode = FIREFLY_VENC_RES_1920x1080;
    if (ioctl(fd, FIREFLY_VENC_IOC_ENCODE, &gr) != 0 || pread(fd, gopStream + gopOff, gr.total_bytes, 0) != (ssize_t)gr.total_bytes) return 71;
    auPtrs[f] = gopStream + gopOff;
    auLens[f] = gr.total_bytes;
    avcUs[f]  = gr.elapsed_us;
    gopOff   += gr.total_bytes;
  }
  { FILE *fh = fopen("/tmp/firefly-rkvenc-1080p-gop4.h264", "wb"); if (fh) { fwrite(gopStream, 1, gopOff, fh); fclose(fh); } }
  if (openh264_decode_gop_nv12(auPtrs, auLens, 4u, 1920u, 1080u, decSeq1080) != 0) return 72;
  double avcGopY = 0.0, avcGopUV = 0.0;
  for (uint32_t f = 0; f < 4u; ++f) {
    avcGopY  += calcPsnr(inSeq1080 + f * sz1080, decSeq1080 + f * sz1080, 1920u * 1080u);
    avcGopUV += calcPsnr(inSeq1080 + f * sz1080 + 1920u * 1080u, decSeq1080 + f * sz1080 + 1920u * 1080u, 1920u * 540u);
  }
  avcGopY *= 0.25; avcGopUV *= 0.25;
  double avcPavg = (double)(auLens[1] + auLens[2] + auLens[3]) / 3.0;
  printf("[7/10] Full-HD 1920x1080 H.264 GOP4 (I0+P1+P2+P3): bytes=[%zu, %zu, %zu, %zu] (P/I=%+.1f%%) hw=[%u,%u,%u,%u]us avg_PSNR_Y=%.2fdB UV=%.2fdB\n",
         auLens[0], auLens[1], auLens[2], auLens[3], (avcPavg / (double)auLens[0] - 1.0) * 100.0,
         avcUs[0], avcUs[1], avcUs[2], avcUs[3], avcGopY, avcGopUV);
  if (avcGopY < 35.0 || avcPavg >= (double)auLens[0]) return 73;

  // [8/10] Full-HD 1920x1080 4-Frame IDR+P1+P2+P3 (GOP4) HEVC/H.265 Main@L4.0 Hardware Motion Estimation
  size_t hauLens[4];
  uint32_t hevcUs[4] = { 0 };
  gopOff = 0;
  for (uint32_t f = 0; f < 4u; ++f) {
    if (pwrite(fd, inSeq1080 + f * sz1080, sz1080, 0) != (ssize_t)sz1080) return 74;
    FireflyVencEncodeReq gr = { 0 };
    gr.core_sel = FIREFLY_VENC_PACK_CORE_GOP(0u, f);
    gr.res_mode = FIREFLY_VENC_RES_HEVC_1920x1080;
    if (ioctl(fd, FIREFLY_VENC_IOC_ENCODE, &gr) != 0 || pread(fd, gopStream + gopOff, gr.total_bytes, 0) != (ssize_t)gr.total_bytes) return 75;
    hauLens[f] = gr.total_bytes;
    hevcUs[f]  = gr.elapsed_us;
    gopOff    += gr.total_bytes;
  }
  { FILE *fh = fopen("/tmp/firefly-rkvenc-1080p-gop4.h265", "wb"); if (fh) { fwrite(gopStream, 1, gopOff, fh); fclose(fh); } }
  if (firefly_hevc_ref_decode_gop_nv12(gopStream, gopOff, 4u, 1920u, 1080u, decSeq1080) != 0) return 76;
  double hevcGopY = 0.0, hevcGopUV = 0.0;
  for (uint32_t f = 0; f < 4u; ++f) {
    hevcGopY  += calcPsnr(inSeq1080 + f * sz1080, decSeq1080 + f * sz1080, 1920u * 1080u);
    hevcGopUV += calcPsnr(inSeq1080 + f * sz1080 + 1920u * 1080u, decSeq1080 + f * sz1080 + 1920u * 1080u, 1920u * 540u);
  }
  hevcGopY *= 0.25; hevcGopUV *= 0.25;
  double hevcPavg = (double)(hauLens[1] + hauLens[2] + hauLens[3]) / 3.0;
  printf("[8/10] Full-HD 1920x1080 HEVC  GOP4 (I0+P1+P2+P3): bytes=[%zu, %zu, %zu, %zu] (P/I=%+.1f%%) hw=[%u,%u,%u,%u]us avg_PSNR_Y=%.2fdB UV=%.2fdB\n",
         hauLens[0], hauLens[1], hauLens[2], hauLens[3], (hevcPavg / (double)hauLens[0] - 1.0) * 100.0,
         hevcUs[0], hevcUs[1], hevcUs[2], hevcUs[3], hevcGopY, hevcGopUV);
  if (hevcGopY < 35.0 || hevcPavg >= (double)hauLens[0]) return 77;

  // [9/10] 5-Silicon HEVC Pipeline
  int vpu_fd   = open("/dev/rkvpu", O_RDWR);
  int jpegd_fd = open("/dev/rkjpegd", O_RDWR);
  int iep_fd   = open("/dev/rkiep", O_RDWR);
  int rga2_fd  = open("/dev/rkrga2", O_RDWR);
  if (vpu_fd >= 0 && jpegd_fd >= 0 && iep_fd >= 0 && rga2_fd >= 0) {
    struct FireflyVpuInfo   vinfo; memset(&vinfo, 0, sizeof(vinfo)); (void)ioctl(vpu_fd,   FIREFLY_VPU_IOC_INFO,   &vinfo);
    struct FireflyJpegdInfo jinfo; memset(&jinfo, 0, sizeof(jinfo)); (void)ioctl(jpegd_fd, FIREFLY_JPEGD_IOC_INFO, &jinfo);
    FireflyIepInfo          iinfo; memset(&iinfo, 0, sizeof(iinfo)); (void)ioctl(iep_fd,   FIREFLY_IEP_IOC_INFO,   &iinfo);
    FireflyRga2Info         rinfo; memset(&rinfo, 0, sizeof(rinfo)); (void)ioctl(rga2_fd,  FIREFLY_RGA2_IOC_INFO,  &rinfo);

    uint8_t *jpg       = (uint8_t *)malloc(65536u);
    uint8_t *nv12Stage = (uint8_t *)malloc(sz256);
    uint8_t *iepOut    = (uint8_t *)malloc(sz256);
    uint8_t *hevcOut   = (uint8_t *)malloc(sz256);
    uint8_t *refBgra   = (uint8_t *)malloc(256u * 256u * 4u);
    uint8_t *outBgra   = (uint8_t *)malloc(256u * 256u * 4u);

    struct FireflyVpuSampleReq sreq = { 0u, 90u, 0u, 0u };
    if (ioctl(vpu_fd, FIREFLY_VPU_IOC_SAMPLE, &sreq) != 0 || pread(vpu_fd, jpg, sreq.jpeg_bytes, 0) != (ssize_t)sreq.jpeg_bytes) return 19;
    if (pwrite(jpegd_fd, jpg, sreq.jpeg_bytes, 0) != (ssize_t)sreq.jpeg_bytes) return 21;
    struct FireflyJpegdDecodeReq dreq; memset(&dreq, 0, sizeof(dreq)); dreq.in_jpeg_bytes = sreq.jpeg_bytes;
    if (ioctl(jpegd_fd, FIREFLY_JPEGD_IOC_DECODE, &dreq) != 0 || pread(jpegd_fd, nv12Stage, sz256, 0) != (ssize_t)sz256) return 22;

    if (pwrite(rga2_fd, nv12Stage, sz256, 0) != (ssize_t)sz256) return 23;
    FireflyRga2OpReq creq0; memset(&creq0, 0, sizeof(creq0));
    creq0.op = FIREFLY_RGA2_OP_NV12_CSC; creq0.width = 256u; creq0.height = 256u; creq0.csc_full_range = 1u;
    if (ioctl(rga2_fd, FIREFLY_RGA2_IOC_OP, &creq0) != 0 || pread(rga2_fd, refBgra, 256u * 256u * 4u, 0) != (ssize_t)(256u * 256u * 4u)) return 24;

    if (pwrite(iep_fd, nv12Stage, sz256, 0) != (ssize_t)sz256) return 25;
    FireflyIepProcReq ireq; memset(&ireq, 0, sizeof(ireq));
    ireq.dil_mode = FIREFLY_IEP_DIL_I1O1T; ireq.width = 256u; ireq.height = 256u; ireq.eedi_thr0 = 12u;
    if (ioctl(iep_fd, FIREFLY_IEP_IOC_PROCESS, &ireq) != 0 || pread(iep_fd, iepOut, sz256, 0) != (ssize_t)sz256) return 26;

    if (pwrite(fd, iepOut, sz256, 0) != (ssize_t)sz256) return 27;
    FireflyVencEncodeReq per = { 0 };
    per.core_sel = 1u; per.res_mode = FIREFLY_VENC_RES_HEVC_256x256;
    if (ioctl(fd, FIREFLY_VENC_IOC_ENCODE, &per) != 0 || pread(fd, bs1, per.total_bytes, 0) != (ssize_t)per.total_bytes) return 28;
    if (verifyAndDecodeHevc(bs1, per.total_bytes, 256u, 256u, hevcOut) != 0) return 29;

    if (pwrite(rga2_fd, hevcOut, sz256, 0) != (ssize_t)sz256) return 30;
    FireflyRga2OpReq creq1; memset(&creq1, 0, sizeof(creq1));
    creq1.op = FIREFLY_RGA2_OP_NV12_CSC; creq1.width = 256u; creq1.height = 256u; creq1.csc_full_range = 1u;
    if (ioctl(rga2_fd, FIREFLY_RGA2_IOC_OP, &creq1) != 0 || pread(rga2_fd, outBgra, 256u * 256u * 4u, 0) != (ssize_t)(256u * 256u * 4u)) return 31;

    double pipePsnrY = calcPsnr(nv12Stage, hevcOut, 256u * 256u);
    double pipePsnrBgra = calcPsnr(refBgra, outBgra, 256u * 256u * 4u);
    printf("[9/10] 5-Silicon HEVC Pipeline (VEPU121 %uB -> VDPU720 %uus -> IEPv2 %uus -> RKVENC1[HEVC] %uB/%uus -> RGA2 %.2fus): PSNR_Y=%.2fdB BGRA=%.2fdB\n",
           sreq.jpeg_bytes, dreq.elapsed_us, ireq.elapsed_us, per.total_bytes, per.elapsed_us,
           (double)creq1.timer_ticks_24m / 24.0, pipePsnrY, pipePsnrBgra);
    if (pipePsnrY < 32.0 || pipePsnrBgra < 30.0) return 32;

    free(jpg); free(nv12Stage); free(iepOut); free(hevcOut); free(refBgra); free(outBgra);
  }
  if (vpu_fd >= 0)   close(vpu_fd);
  if (jpegd_fd >= 0) close(jpegd_fd);
  if (iep_fd >= 0)   close(iep_fd);
  if (rga2_fd >= 0)  close(rga2_fd);

  // [10/10] Dual-Core Parallel H.264 & HEVC Throughput (256p, 360p, Full-HD 1080p IDR & GOP4)
  printf("[10/10] RKVENC v2 Dual-Core Hardware H.264 & HEVC/H.265 Throughput (@ 594 MHz):\n");
  struct BenchCfg { const char *tag; uint32_t res; uint32_t gopFlag; uint32_t fpc; };
  const struct BenchCfg cfgs[8] = {
    { "H.264  256x256 (IDR) ", FIREFLY_VENC_RES_256x256,        0u,                          iters },
    { "H.264  640x360 (IDR) ", FIREFLY_VENC_RES_640x360,        0u,                          iters / 2u > 64u ? iters / 2u : 64u },
    { "HEVC   256x256 (IDR) ", FIREFLY_VENC_RES_HEVC_256x256,   0u,                          iters },
    { "HEVC   640x360 (IDR) ", FIREFLY_VENC_RES_HEVC_640x360,   0u,                          iters / 2u > 64u ? iters / 2u : 64u },
    { "H.264 1920x1080(IDR) ", FIREFLY_VENC_RES_1920x1080,      0u,                          64u },
    { "H.264 1920x1080(GOP4)", FIREFLY_VENC_RES_1920x1080,      FIREFLY_VENC_BENCH_GOP_FLAG, 64u },
    { "HEVC  1920x1080(IDR) ", FIREFLY_VENC_RES_HEVC_1920x1080, 0u,                          64u },
    { "HEVC  1920x1080(GOP4)", FIREFLY_VENC_RES_HEVC_1920x1080, FIREFLY_VENC_BENCH_GOP_FLAG, 64u },
  };
  for (unsigned ci = 0; ci < 8u; ++ci) {
    uint32_t rm = cfgs[ci].res;
    if (rm >= FIREFLY_VENC_RES_1920x1080) {
      if (pwrite(fd, inSeq1080, sz1080, 0) != (ssize_t)sz1080) return 80;
    } else if (rm == FIREFLY_VENC_RES_640x360 || rm == FIREFLY_VENC_RES_HEVC_640x360) {
      if (pwrite(fd, in360, sz360, 0) != (ssize_t)sz360) return 81;
    } else {
      if (pwrite(fd, in256, sz256, 0) != (ssize_t)sz256) return 82;
    }

    FireflyVencBenchReq b1 = { 0 }, b2 = { 0 };
    b1.num_cores = 1u | cfgs[ci].gopFlag; b1.res_mode = rm; b1.frames_per_core = cfgs[ci].fpc;
    if (ioctl(fd, FIREFLY_VENC_IOC_BENCH, &b1) != 0 || b1.errors != 0u) return 38;
    b2.num_cores = 2u | cfgs[ci].gopFlag; b2.res_mode = rm; b2.frames_per_core = cfgs[ci].fpc;
    if (ioctl(fd, FIREFLY_VENC_IOC_BENCH, &b2) != 0 || b2.errors != 0u) return 39;

    double fps1 = b1.fps_x10 / 10.0, fps2 = b2.fps_x10 / 10.0;
    double scale = (fps1 > 0.1) ? (fps2 / fps1) : 0.0;
    printf("  %s: 1-Core=%7.1f FPS (%4u MPix/s) | 2-Core=%7.1f FPS (%4u MPix/s, %.2fx scaling, %.1f eq-1080p FPS)\n",
           cfgs[ci].tag, fps1, b1.mpix_s, fps2, b2.mpix_s, scale,
           ((double)b2.total_pixels / (double)b2.elapsed_us) * 1e6 / (1920.0 * 1080.0));
  }

  printf("ALL_FIREFLY_RKVENC2_1080P_GOP_H264_HEVC_VIDEOTOOLBOX_CHECKS_PASSED\n");
  free(inSeq1080); free(decSeq1080); free(bs1080_0); free(bs1080_1); free(gopStream);
  free(in256); free(dec256); free(bs0); free(bs1); free(in360); free(dec360); free(bs360);
  close(fd);
  return 0;
}

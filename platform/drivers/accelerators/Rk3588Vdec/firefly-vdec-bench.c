// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-vdec-bench.c: End-to-End Verification & Benchmark Suite for RK3588S Dual-Core
//                       RKVDEC2 (VDPU381) H.264/AVC High@L4.0 & HEVC/H.265 Main@L4.0
//                       (256x256, 640x360, Full-HD 1920x1080 & 4-Frame IDR+3P DPB Reference Loop)
#include "Rk3588Vdec.h"
#include "../Rk3588Venc/Rk3588Venc.h"
#include "../Rk3588Iep/Rk3588Iep.h"
#include "../Rk3588Rga2/Rk3588Rga2.h"
#include "../Rk3588Vpu/Rk3588Vpu.h"
#include "../Rk3588Jpegd/Rk3588Jpegd.h"

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>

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

static void synthSceneNv12(uint8_t *nv12, uint32_t w, uint32_t h) {
  uint8_t *yPlane  = nv12;
  uint8_t *uvPlane = nv12 + (size_t)w * h;
  for (uint32_t y = 0; y < h; ++y) {
    for (uint32_t x = 0; x < w; ++x) {
      uint32_t bar = (x * 6u) / w;
      uint8_t baseY = (uint8_t)(28u + bar * 34u + ((x * 3u + y) & 31u));
      if (x >= w / 4u && x < (w * 3u) / 4u && y >= h / 4u && y < (h * 3u) / 4u) {
        int dx = (int)x - (int)(w / 2u);
        int dy = (int)y - (int)(h / 2u);
        if (dx * dx + dy * dy < (int)((h / 5u) * (h / 5u))) baseY = 235u;
      }
      yPlane[y * w + x] = baseY;
    }
  }
  for (uint32_t cy = 0; cy < h / 2u; ++cy) {
    for (uint32_t cx = 0; cx < w / 2u; ++cx) {
      uint32_t bar = (cx * 6u) / (w / 2u);
      uvPlane[cy * w + cx * 2u + 0u] = (uint8_t)(76u + (bar & 3u) * 38u);
      uvPlane[cy * w + cx * 2u + 1u] = (uint8_t)(204u - (bar & 3u) * 34u);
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

static size_t countDiffs(const uint8_t *a, const uint8_t *b, size_t n) {
  size_t mism = 0;
  for (size_t i = 0; i < n; ++i) {
    if (a[i] != b[i]) ++mism;
  }
  return mism;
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

  int vdec_fd = open("/dev/rkvdec", O_RDWR);
  if (vdec_fd < 0) { perror("open /dev/rkvdec"); return 2; }
  int venc_fd = open("/dev/rkvenc", O_RDWR);
  if (venc_fd < 0) { perror("open /dev/rkvenc"); return 3; }

  FireflyVdecInfo dinfo; memset(&dinfo, 0, sizeof(dinfo));
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_INFO, &dinfo) != 0) { perror("FIREFLY_VDEC_IOC_INFO"); return 4; }
  FireflyVencInfo einfo; memset(&einfo, 0, sizeof(einfo));
  if (ioctl(venc_fd, FIREFLY_VENC_IOC_INFO, &einfo) != 0) { perror("FIREFLY_VENC_IOC_INFO"); return 5; }

  printf("=== Firefly RK3588S Dual-Core RKVDEC2 (VDPU381) Full-HD 1080p & IDR+P DPB Hardware Suite ===\n");
  printf("[1/11] Info: magic=0x%08x ready=%u cores=0x%x clk=%uMHz id=[0x%08x,0x%08x] mmu=[0x%x,0x%x,0x%x,0x%x] pass=0x%x carveout=0x%08x(%uKiB)\n",
         dinfo.magic, dinfo.ready, dinfo.core_mask, dinfo.clk_mhz,
         dinfo.hw_id[0], dinfo.hw_id[1],
         dinfo.mmu_status[0], dinfo.mmu_status[1], dinfo.mmu_status[2], dinfo.mmu_status[3],
         dinfo.boot_pass_mask, dinfo.dma_phys_base, dinfo.dma_phys_size / 1024u);
  if (dinfo.magic != FIREFLY_VDEC_MAGIC || dinfo.ready != 1u || dinfo.core_mask != 0x3u) {
    fprintf(stderr, "RKVDEC2 hardware bring-up failed!\n");
    return 6;
  }

  // [2/11] Dual-Core 256x256 H.264 High@L4.0 Silicon Loopback
  const size_t sz256 = 256u * 256u * 3u / 2u;
  uint8_t *in256   = (uint8_t *)malloc(sz256);
  uint8_t *hw256_0 = (uint8_t *)malloc(sz256);
  uint8_t *hw256_1 = (uint8_t *)malloc(sz256);
  uint8_t *ref256  = (uint8_t *)malloc(sz256);
  uint8_t *bs256   = (uint8_t *)malloc(262144u);
  uint8_t *hbs256  = (uint8_t *)malloc(262144u);
  synthSceneNv12(in256, 256u, 256u);
  if (pwrite(venc_fd, in256, sz256, 0) != (ssize_t)sz256) return 7;
  FireflyVencEncodeReq er256 = { 0 };
  er256.core_sel = 0u; er256.res_mode = FIREFLY_VENC_RES_256x256;
  if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &er256) != 0 || pread(venc_fd, bs256, er256.total_bytes, 0) != (ssize_t)er256.total_bytes) return 8;

  if (pwrite(vdec_fd, bs256, er256.total_bytes, 0) != (ssize_t)er256.total_bytes) return 9;
  FireflyVdecDecodeReq dr0 = { 0 }, dr1 = { 0 };
  dr0.core_sel = 0u; dr0.res_mode = FIREFLY_VDEC_RES_256x256; dr0.in_bytes = er256.total_bytes;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &dr0) != 0 || pread(vdec_fd, hw256_0, sz256, 0) != (ssize_t)sz256) return 10;
  dr1.core_sel = 1u; dr1.res_mode = FIREFLY_VDEC_RES_256x256; dr1.in_bytes = er256.total_bytes;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &dr1) != 0 || pread(vdec_fd, hw256_1, sz256, 0) != (ssize_t)sz256) return 11;
  if (openh264_decode_annexb_nv12(bs256, er256.total_bytes, 256u, 256u, ref256) != 0) return 12;
  int coreExact256  = (memcmp(hw256_0, hw256_1, sz256) == 0) ? 1 : 0;
  size_t isoMism256 = countDiffs(hw256_0, ref256, sz256);
  double psnr256Y   = calcPsnr(in256, hw256_0, 256u * 256u);
  printf("[2/11] Dual-Core 256x256 H.264 High@L4.0 Decode: core0=%uus(%ucyc) core1=%uus(%ucyc) core_exact=%d iso_mism=%zu PSNR_Y=%.2fdB\n",
         dr0.elapsed_us, dr0.hw_cycles, dr1.elapsed_us, dr1.hw_cycles, coreExact256, isoMism256, psnr256Y);
  if (!coreExact256 || isoMism256 != 0u || psnr256Y < 35.0) return 13;

  // [3/11] Widescreen 640x360 H.264 High@L4.0 Silicon Loopback
  const size_t sz360 = 640u * 360u * 3u / 2u;
  uint8_t *in360   = (uint8_t *)malloc(sz360);
  uint8_t *hw360   = (uint8_t *)malloc(sz360);
  uint8_t *ref360  = (uint8_t *)malloc(sz360);
  uint8_t *bs360   = (uint8_t *)malloc(262144u);
  uint8_t *hbs360  = (uint8_t *)malloc(262144u);
  synthSceneNv12(in360, 640u, 360u);
  if (pwrite(venc_fd, in360, sz360, 0) != (ssize_t)sz360) return 14;
  FireflyVencEncodeReq er360 = { 0 };
  er360.core_sel = 0u; er360.res_mode = FIREFLY_VENC_RES_640x360;
  if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &er360) != 0 || pread(venc_fd, bs360, er360.total_bytes, 0) != (ssize_t)er360.total_bytes) return 15;

  if (pwrite(vdec_fd, bs360, er360.total_bytes, 0) != (ssize_t)er360.total_bytes) return 16;
  FireflyVdecDecodeReq dr360 = { 0 };
  dr360.core_sel = 0u; dr360.res_mode = FIREFLY_VDEC_RES_640x360; dr360.in_bytes = er360.total_bytes;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &dr360) != 0 || pread(vdec_fd, hw360, sz360, 0) != (ssize_t)sz360) return 17;
  if (openh264_decode_annexb_nv12(bs360, er360.total_bytes, 640u, 360u, ref360) != 0) return 18;
  size_t isoMism360 = countDiffs(hw360, ref360, sz360);
  double psnr360Y   = calcPsnr(in360, hw360, 640u * 360u);
  printf("[3/11] Widescreen 640x360 H.264 High@L4.0 Decode: hw=%uus(%ucyc) in=%uB iso_mism=%zu PSNR_Y=%.2fdB\n",
         dr360.elapsed_us, dr360.hw_cycles, er360.total_bytes, isoMism360, psnr360Y);
  if (isoMism360 != 0u || psnr360Y < 35.0) return 19;

  // [4/11] Dual-Core 256x256 HEVC/H.265 Main@L4.0 Silicon Loopback
  if (pwrite(venc_fd, in256, sz256, 0) != (ssize_t)sz256) return 40;
  FireflyVencEncodeReq her256 = { 0 };
  her256.core_sel = 0u; her256.res_mode = FIREFLY_VENC_RES_HEVC_256x256;
  if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &her256) != 0 || pread(venc_fd, hbs256, her256.total_bytes, 0) != (ssize_t)her256.total_bytes) return 41;

  if (pwrite(vdec_fd, hbs256, her256.total_bytes, 0) != (ssize_t)her256.total_bytes) return 42;
  FireflyVdecDecodeReq hdr0 = { 0 }, hdr1 = { 0 };
  hdr0.core_sel = 0u; hdr0.res_mode = FIREFLY_VDEC_RES_HEVC_256x256; hdr0.in_bytes = her256.total_bytes;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &hdr0) != 0 || pread(vdec_fd, hw256_0, sz256, 0) != (ssize_t)sz256) return 43;
  hdr1.core_sel = 1u; hdr1.res_mode = FIREFLY_VDEC_RES_HEVC_256x256; hdr1.in_bytes = her256.total_bytes;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &hdr1) != 0 || pread(vdec_fd, hw256_1, sz256, 0) != (ssize_t)sz256) return 44;
  uint32_t rw = 0, rh = 0;
  if (firefly_hevc_ref_decode_nv12(hbs256, her256.total_bytes, ref256, sz256, &rw, &rh) != 0) return 45;
  int hCoreExact256  = (memcmp(hw256_0, hw256_1, sz256) == 0) ? 1 : 0;
  size_t hIsoMism256 = countDiffs(hw256_0, ref256, sz256);
  double hPsnr256Y   = calcPsnr(in256, hw256_0, 256u * 256u);
  printf("[4/11] Dual-Core 256x256 HEVC/H.265 Main@L4.0 Decode: core0=%uus(%ucyc) core1=%uus(%ucyc) core_exact=%d iso_mism=%zu PSNR_Y=%.2fdB\n",
         hdr0.elapsed_us, hdr0.hw_cycles, hdr1.elapsed_us, hdr1.hw_cycles, hCoreExact256, hIsoMism256, hPsnr256Y);
  if (!hCoreExact256 || hIsoMism256 != 0u || hPsnr256Y < 35.0) return 46;

  // [5/11] Widescreen 640x360 HEVC/H.265 Main@L4.0 Silicon Loopback
  if (pwrite(venc_fd, in360, sz360, 0) != (ssize_t)sz360) return 47;
  FireflyVencEncodeReq her360 = { 0 };
  her360.core_sel = 0u; her360.res_mode = FIREFLY_VENC_RES_HEVC_640x360;
  if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &her360) != 0 || pread(venc_fd, hbs360, her360.total_bytes, 0) != (ssize_t)her360.total_bytes) return 48;

  if (pwrite(vdec_fd, hbs360, her360.total_bytes, 0) != (ssize_t)her360.total_bytes) return 49;
  FireflyVdecDecodeReq hdr360 = { 0 };
  hdr360.core_sel = 0u; hdr360.res_mode = FIREFLY_VDEC_RES_HEVC_640x360; hdr360.in_bytes = her360.total_bytes;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &hdr360) != 0 || pread(vdec_fd, hw360, sz360, 0) != (ssize_t)sz360) return 50;
  if (firefly_hevc_ref_decode_nv12(hbs360, her360.total_bytes, ref360, sz360, &rw, &rh) != 0) return 51;
  size_t hIsoMism360 = countDiffs(hw360, ref360, sz360);
  double hPsnr360Y   = calcPsnr(in360, hw360, 640u * 360u);
  if (saveNv12AsPng("/tmp/firefly-rkvdec-hevc-640x360-hw.png", hw360, 640u, 360u) != 0) return 52;
  printf("[5/11] Widescreen 640x360 HEVC/H.265 Main@L4.0 Decode: hw=%uus(%ucyc) in=%uB iso_mism=%zu PSNR_Y=%.2fdB\n",
         hdr360.elapsed_us, hdr360.hw_cycles, her360.total_bytes, hIsoMism360, hPsnr360Y);
  if (hIsoMism360 != 0u || hPsnr360Y < 35.0) return 53;

  // [6/11] Full-HD 1920x1080 Dual-Core Bit-Exact Intra Decode (H.264 High@L4.0 & HEVC Main@L4.0)
  const size_t sz1080 = 1920u * 1080u * 3u / 2u;
  uint8_t *inSeq1080  = (uint8_t *)malloc(sz1080 * 4u);
  uint8_t *hwSeq1080  = (uint8_t *)malloc(sz1080 * 4u);
  uint8_t *hwCore1    = (uint8_t *)malloc(sz1080);
  uint8_t *refSeq1080 = (uint8_t *)malloc(sz1080 * 4u);
  uint8_t *bs1080Avc  = (uint8_t *)malloc(2u * 1024u * 1024u);
  uint8_t *bs1080Hevc = (uint8_t *)malloc(2u * 1024u * 1024u);
  uint8_t *gopStream  = (uint8_t *)malloc(4u * 1024u * 1024u);
  for (uint32_t f = 0; f < 4u; ++f) {
    synthMovingSceneNv12(inSeq1080 + f * sz1080, 1920u, 1080u, f);
  }

  if (pwrite(venc_fd, inSeq1080, sz1080, 0) != (ssize_t)sz1080) return 62;
  FireflyVencEncodeReq er1080 = { 0 }, her1080 = { 0 };
  er1080.core_sel = 0u; er1080.res_mode = FIREFLY_VENC_RES_1920x1080;
  if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &er1080) != 0 || pread(venc_fd, bs1080Avc, er1080.total_bytes, 0) != (ssize_t)er1080.total_bytes) return 63;
  her1080.core_sel = 0u; her1080.res_mode = FIREFLY_VENC_RES_HEVC_1920x1080;
  if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &her1080) != 0 || pread(venc_fd, bs1080Hevc, her1080.total_bytes, 0) != (ssize_t)her1080.total_bytes) return 64;

  if (pwrite(vdec_fd, bs1080Avc, er1080.total_bytes, 0) != (ssize_t)er1080.total_bytes) return 65;
  FireflyVdecDecodeReq dr1080_0 = { 0 }, dr1080_1 = { 0 };
  dr1080_0.core_sel = FIREFLY_VDEC_PACK_CORE_GOP(0u, 0u); dr1080_0.res_mode = FIREFLY_VDEC_RES_1920x1080; dr1080_0.in_bytes = er1080.total_bytes;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &dr1080_0) != 0 || pread(vdec_fd, hwSeq1080, sz1080, 0) != (ssize_t)sz1080) return 66;
  dr1080_1.core_sel = FIREFLY_VDEC_PACK_CORE_GOP(1u, 0u); dr1080_1.res_mode = FIREFLY_VDEC_RES_1920x1080; dr1080_1.in_bytes = er1080.total_bytes;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &dr1080_1) != 0 || pread(vdec_fd, hwCore1, sz1080, 0) != (ssize_t)sz1080) return 67;
  if (openh264_decode_annexb_nv12(bs1080Avc, er1080.total_bytes, 1920u, 1080u, refSeq1080) != 0) return 68;
  int avcExact1080 = (memcmp(hwSeq1080, hwCore1, sz1080) == 0) ? 1 : 0;
  size_t avcMism1080 = countDiffs(hwSeq1080, refSeq1080, sz1080);

  if (pwrite(vdec_fd, bs1080Hevc, her1080.total_bytes, 0) != (ssize_t)her1080.total_bytes) return 69;
  FireflyVdecDecodeReq hdr1080_0 = { 0 }, hdr1080_1 = { 0 };
  hdr1080_0.core_sel = FIREFLY_VDEC_PACK_CORE_GOP(0u, 0u); hdr1080_0.res_mode = FIREFLY_VDEC_RES_HEVC_1920x1080; hdr1080_0.in_bytes = her1080.total_bytes;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &hdr1080_0) != 0 || pread(vdec_fd, hwSeq1080, sz1080, 0) != (ssize_t)sz1080) return 70;
  hdr1080_1.core_sel = FIREFLY_VDEC_PACK_CORE_GOP(1u, 0u); hdr1080_1.res_mode = FIREFLY_VDEC_RES_HEVC_1920x1080; hdr1080_1.in_bytes = her1080.total_bytes;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &hdr1080_1) != 0 || pread(vdec_fd, hwCore1, sz1080, 0) != (ssize_t)sz1080) return 71;
  if (firefly_hevc_ref_decode_nv12(bs1080Hevc, her1080.total_bytes, refSeq1080, sz1080, &rw, &rh) != 0) return 72;
  int hevcExact1080 = (memcmp(hwSeq1080, hwCore1, sz1080) == 0) ? 1 : 0;
  size_t hevcMism1080 = countDiffs(hwSeq1080, refSeq1080, sz1080);

  printf("[6/11] Full-HD 1920x1080 Dual-Core Intra Decode: H.264(%uus/%ucyc & %uus/%ucyc exact=%d iso_mism=%zu/3110400) | HEVC(%uus/%ucyc & %uus/%ucyc exact=%d iso_mism=%zu/3110400)\n",
         dr1080_0.elapsed_us, dr1080_0.hw_cycles, dr1080_1.elapsed_us, dr1080_1.hw_cycles, avcExact1080, avcMism1080,
         hdr1080_0.elapsed_us, hdr1080_0.hw_cycles, hdr1080_1.elapsed_us, hdr1080_1.hw_cycles, hevcExact1080, hevcMism1080);
  if (!avcExact1080 || avcMism1080 != 0u || !hevcExact1080 || hevcMism1080 != 0u) return 73;

  // [7/11] Full-HD 1920x1080 4-Frame IDR+P1+P2+P3 (GOP4) H.264 High@L4.0 DPB Reference Loop
  const uint8_t *auPtrs[4];
  size_t auLens[4];
  uint32_t decUs[4] = { 0 }, decCyc[4] = { 0 };
  size_t gopOff = 0;
  for (uint32_t f = 0; f < 4u; ++f) {
    if (pwrite(venc_fd, inSeq1080 + f * sz1080, sz1080, 0) != (ssize_t)sz1080) return 74;
    FireflyVencEncodeReq gr = { 0 };
    gr.core_sel = FIREFLY_VENC_PACK_CORE_GOP(0u, f);
    gr.res_mode = FIREFLY_VENC_RES_1920x1080;
    if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &gr) != 0 || pread(venc_fd, gopStream + gopOff, gr.total_bytes, 0) != (ssize_t)gr.total_bytes) return 75;
    auPtrs[f] = gopStream + gopOff;
    auLens[f] = gr.total_bytes;
    gopOff   += gr.total_bytes;

    if (pwrite(vdec_fd, auPtrs[f], auLens[f], 0) != (ssize_t)auLens[f]) return 76;
    FireflyVdecDecodeReq gdr = { 0 };
    gdr.core_sel = FIREFLY_VDEC_PACK_CORE_GOP(0u, f);
    gdr.res_mode = FIREFLY_VDEC_RES_1920x1080;
    gdr.in_bytes = (uint32_t)auLens[f];
    if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &gdr) != 0 || pread(vdec_fd, hwSeq1080 + f * sz1080, sz1080, 0) != (ssize_t)sz1080) {
      fprintf(stderr, "RKVDEC0 H.264 1080p GOP frame %u decode failed irq=0x%x\n", f, gdr.irq_status);
      return 77;
    }
    decUs[f]  = gdr.elapsed_us;
    decCyc[f] = gdr.hw_cycles;
  }
  if (openh264_decode_gop_nv12(auPtrs, auLens, 4u, 1920u, 1080u, refSeq1080) != 0) return 78;
  size_t avcGopMism = countDiffs(hwSeq1080, refSeq1080, sz1080 * 4u);
  size_t avcMotionDiff = countDiffs(hwSeq1080, hwSeq1080 + 3u * sz1080, sz1080);
  double avcP3PsnrY = calcPsnr(inSeq1080 + 3u * sz1080, hwSeq1080 + 3u * sz1080, 1920u * 1080u);
  printf("[7/11] Full-HD 1920x1080 H.264 GOP4 DPB Decode (I0->P1->P2->P3): hw=[%u,%u,%u,%u]us cyc=[%u,%u,%u,%u] iso_mism=%zu/12441600(%.2fdB) I0_vs_P3_changed=%zuB P3_PSNR_Y=%.2fdB\n",
         decUs[0], decUs[1], decUs[2], decUs[3], decCyc[0], decCyc[1], decCyc[2], decCyc[3],
         avcGopMism, calcPsnr(hwSeq1080, refSeq1080, sz1080 * 4u), avcMotionDiff, avcP3PsnrY);
  if (avcGopMism != 0u || avcMotionDiff < 100000u || avcP3PsnrY < 35.0) return 79;

  // [8/11] Full-HD 1920x1080 4-Frame IDR+P1+P2+P3 (GOP4) HEVC/H.265 Main@L4.0 DPB Reference Loop
  uint32_t hdecUs[4] = { 0 }, hdecCyc[4] = { 0 };
  gopOff = 0;
  for (uint32_t f = 0; f < 4u; ++f) {
    if (pwrite(venc_fd, inSeq1080 + f * sz1080, sz1080, 0) != (ssize_t)sz1080) return 80;
    FireflyVencEncodeReq gr = { 0 };
    gr.core_sel = FIREFLY_VENC_PACK_CORE_GOP(0u, f);
    gr.res_mode = FIREFLY_VENC_RES_HEVC_1920x1080;
    if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &gr) != 0 || pread(venc_fd, gopStream + gopOff, gr.total_bytes, 0) != (ssize_t)gr.total_bytes) return 81;
    const uint8_t *au = gopStream + gopOff;
    size_t auLen = gr.total_bytes;
    gopOff += auLen;

    if (pwrite(vdec_fd, au, auLen, 0) != (ssize_t)auLen) return 82;
    FireflyVdecDecodeReq gdr = { 0 };
    gdr.core_sel = FIREFLY_VDEC_PACK_CORE_GOP(0u, f);
    gdr.res_mode = FIREFLY_VDEC_RES_HEVC_1920x1080;
    gdr.in_bytes = (uint32_t)auLen;
    if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &gdr) != 0 || pread(vdec_fd, hwSeq1080 + f * sz1080, sz1080, 0) != (ssize_t)sz1080) {
      fprintf(stderr, "RKVDEC0 HEVC 1080p GOP frame %u decode failed irq=0x%x\n", f, gdr.irq_status);
      return 83;
    }
    hdecUs[f]  = gdr.elapsed_us;
    hdecCyc[f] = gdr.hw_cycles;
  }
  if (firefly_hevc_ref_decode_gop_nv12(gopStream, gopOff, 4u, 1920u, 1080u, refSeq1080) != 0) return 84;
  size_t hevcGopMism = countDiffs(hwSeq1080, refSeq1080, sz1080 * 4u);
  size_t hevcMotionDiff = countDiffs(hwSeq1080, hwSeq1080 + 3u * sz1080, sz1080);
  double hevcP3PsnrY = calcPsnr(inSeq1080 + 3u * sz1080, hwSeq1080 + 3u * sz1080, 1920u * 1080u);
  if (saveNv12AsPng("/tmp/firefly-rkvdec-hevc-1080p-gop-p3.png", hwSeq1080 + 3u * sz1080, 1920u, 1080u) != 0) return 85;
  printf("[8/11] Full-HD 1920x1080 HEVC  GOP4 DPB Decode (I0->P1->P2->P3): hw=[%u,%u,%u,%u]us cyc=[%u,%u,%u,%u] iso_mism=%zu/12441600(%.2fdB) I0_vs_P3_changed=%zuB P3_PSNR_Y=%.2fdB -> /tmp/firefly-rkvdec-hevc-1080p-gop-p3.png\n",
         hdecUs[0], hdecUs[1], hdecUs[2], hdecUs[3], hdecCyc[0], hdecCyc[1], hdecCyc[2], hdecCyc[3],
         hevcGopMism, calcPsnr(hwSeq1080, refSeq1080, sz1080 * 4u), hevcMotionDiff, hevcP3PsnrY);
  if (hevcGopMism != 0u || hevcMotionDiff < 100000u || hevcP3PsnrY < 35.0) return 86;

  // [9/11] & [10/11] 6-Silicon Pure-Hardware H.264 & HEVC Multimedia Pipelines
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
    uint8_t *vdecOut   = (uint8_t *)malloc(sz256);
    uint8_t *pipeRef   = (uint8_t *)malloc(sz256);
    uint8_t *pipeBs    = (uint8_t *)malloc(262144u);
    uint8_t *refBgra   = (uint8_t *)malloc(256u * 256u * 4u);
    uint8_t *outBgra   = (uint8_t *)malloc(256u * 256u * 4u);

    struct FireflyVpuSampleReq sreq = { 0u, 90u, 0u, 0u };
    if (ioctl(vpu_fd, FIREFLY_VPU_IOC_SAMPLE, &sreq) != 0 || pread(vpu_fd, jpg, sreq.jpeg_bytes, 0) != (ssize_t)sreq.jpeg_bytes) return 21;
    if (pwrite(jpegd_fd, jpg, sreq.jpeg_bytes, 0) != (ssize_t)sreq.jpeg_bytes) return 22;
    struct FireflyJpegdDecodeReq jdr; memset(&jdr, 0, sizeof(jdr)); jdr.in_jpeg_bytes = sreq.jpeg_bytes;
    if (ioctl(jpegd_fd, FIREFLY_JPEGD_IOC_DECODE, &jdr) != 0 || pread(jpegd_fd, nv12Stage, sz256, 0) != (ssize_t)sz256) return 23;

    if (pwrite(rga2_fd, nv12Stage, sz256, 0) != (ssize_t)sz256) return 24;
    FireflyRga2OpReq creq0; memset(&creq0, 0, sizeof(creq0));
    creq0.op = FIREFLY_RGA2_OP_NV12_CSC; creq0.width = 256u; creq0.height = 256u; creq0.csc_full_range = 1u;
    if (ioctl(rga2_fd, FIREFLY_RGA2_IOC_OP, &creq0) != 0 || pread(rga2_fd, refBgra, 256u * 256u * 4u, 0) != (ssize_t)(256u * 256u * 4u)) return 25;

    if (pwrite(iep_fd, nv12Stage, sz256, 0) != (ssize_t)sz256) return 26;
    FireflyIepProcReq ireq; memset(&ireq, 0, sizeof(ireq));
    ireq.dil_mode = FIREFLY_IEP_DIL_I1O1T; ireq.width = 256u; ireq.height = 256u; ireq.eedi_thr0 = 12u;
    if (ioctl(iep_fd, FIREFLY_IEP_IOC_PROCESS, &ireq) != 0 || pread(iep_fd, iepOut, sz256, 0) != (ssize_t)sz256) return 27;

    if (pwrite(venc_fd, iepOut, sz256, 0) != (ssize_t)sz256) return 28;
    FireflyVencEncodeReq per = { 0 };
    per.core_sel = 1u; per.res_mode = FIREFLY_VENC_RES_256x256;
    if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &per) != 0 || pread(venc_fd, pipeBs, per.total_bytes, 0) != (ssize_t)per.total_bytes) return 29;
    if (pwrite(vdec_fd, pipeBs, per.total_bytes, 0) != (ssize_t)per.total_bytes) return 30;
    FireflyVdecDecodeReq pdr = { 0 };
    pdr.core_sel = 0u; pdr.res_mode = FIREFLY_VDEC_RES_256x256; pdr.in_bytes = per.total_bytes;
    if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &pdr) != 0 || pread(vdec_fd, vdecOut, sz256, 0) != (ssize_t)sz256) return 31;
    if (pwrite(rga2_fd, vdecOut, sz256, 0) != (ssize_t)sz256) return 32;
    FireflyRga2OpReq creq1; memset(&creq1, 0, sizeof(creq1));
    creq1.op = FIREFLY_RGA2_OP_NV12_CSC; creq1.width = 256u; creq1.height = 256u; creq1.csc_full_range = 1u;
    if (ioctl(rga2_fd, FIREFLY_RGA2_IOC_OP, &creq1) != 0 || pread(rga2_fd, outBgra, 256u * 256u * 4u, 0) != (ssize_t)(256u * 256u * 4u)) return 33;
    printf("[9/11] 6-Silicon H.264 Pipeline (VEPU121 %uB -> VDPU720 %uus -> IEPv2 %uus -> RKVENC1 %uB/%uus -> RKVDEC0 %uus/%ucyc -> RGA2 %.2fus): PSNR_Y=%.2fdB BGRA=%.2fdB\n",
           sreq.jpeg_bytes, jdr.elapsed_us, ireq.elapsed_us, per.total_bytes, per.elapsed_us,
           pdr.elapsed_us, pdr.hw_cycles, (double)creq1.timer_ticks_24m / 24.0,
           calcPsnr(nv12Stage, vdecOut, 256u * 256u), calcPsnr(refBgra, outBgra, 256u * 256u * 4u));

    if (pwrite(venc_fd, iepOut, sz256, 0) != (ssize_t)sz256) return 54;
    FireflyVencEncodeReq hper = { 0 };
    hper.core_sel = 1u; hper.res_mode = FIREFLY_VENC_RES_HEVC_256x256;
    if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &hper) != 0 || pread(venc_fd, pipeBs, hper.total_bytes, 0) != (ssize_t)hper.total_bytes) return 55;
    if (pwrite(vdec_fd, pipeBs, hper.total_bytes, 0) != (ssize_t)hper.total_bytes) return 56;
    FireflyVdecDecodeReq hpdr = { 0 };
    hpdr.core_sel = 0u; hpdr.res_mode = FIREFLY_VDEC_RES_HEVC_256x256; hpdr.in_bytes = hper.total_bytes;
    if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &hpdr) != 0 || pread(vdec_fd, vdecOut, sz256, 0) != (ssize_t)sz256) return 57;
    if (firefly_hevc_ref_decode_nv12(pipeBs, hper.total_bytes, pipeRef, sz256, &rw, &rh) != 0) return 58;
    size_t pipeIsoMism = countDiffs(vdecOut, pipeRef, sz256);

    if (pwrite(rga2_fd, vdecOut, sz256, 0) != (ssize_t)sz256) return 59;
    FireflyRga2OpReq creq2; memset(&creq2, 0, sizeof(creq2));
    creq2.op = FIREFLY_RGA2_OP_NV12_CSC; creq2.width = 256u; creq2.height = 256u; creq2.csc_full_range = 1u;
    if (ioctl(rga2_fd, FIREFLY_RGA2_IOC_OP, &creq2) != 0 || pread(rga2_fd, outBgra, 256u * 256u * 4u, 0) != (ssize_t)(256u * 256u * 4u)) return 60;
    double hPipePsnrY    = calcPsnr(nv12Stage, vdecOut, 256u * 256u);
    double hPipePsnrBgra = calcPsnr(refBgra, outBgra, 256u * 256u * 4u);
    printf("[10/11] 6-Silicon HEVC Pipeline (VEPU121 %uB -> VDPU720 %uus -> IEPv2 %uus -> RKVENC1[HEVC] %uB/%uus -> RKVDEC0[HEVC] %uus/%ucyc iso_mism=%zu -> RGA2 %.2fus): PSNR_Y=%.2fdB BGRA=%.2fdB\n",
           sreq.jpeg_bytes, jdr.elapsed_us, ireq.elapsed_us, hper.total_bytes, hper.elapsed_us,
           hpdr.elapsed_us, hpdr.hw_cycles, pipeIsoMism, (double)creq2.timer_ticks_24m / 24.0,
           hPipePsnrY, hPipePsnrBgra);
    if (pipeIsoMism != 0u || hPipePsnrY < 32.0 || hPipePsnrBgra < 30.0) return 61;

    free(jpg); free(nv12Stage); free(iepOut); free(vdecOut); free(pipeRef); free(pipeBs); free(refBgra); free(outBgra);
  } else {
    return 35;
  }
  close(vpu_fd); close(jpegd_fd); close(iep_fd); close(rga2_fd);

  // [11/11] Dual-Core Parallel RKVDEC2 Hardware H.264 & HEVC Decode Throughput (256p, 360p, Full-HD 1080p)
  printf("[11/11] RKVDEC2 Dual-Core Hardware H.264 & HEVC/H.265 Decode Throughput (@ 594 MHz):\n");
  const char *mtags[6] = {
    "H.264  256x256 ", "H.264  640x360 ",
    "HEVC   256x256 ", "HEVC   640x360 ",
    "H.264 1920x1080", "HEVC  1920x1080"
  };
  const uint8_t *bsArr[6] = { bs256, bs360, hbs256, hbs360, bs1080Avc, bs1080Hevc };
  const uint32_t bsLen[6] = {
    er256.total_bytes, er360.total_bytes,
    her256.total_bytes, her360.total_bytes,
    er1080.total_bytes, her1080.total_bytes
  };
  const uint32_t fpcArr[6] = {
    iters, (iters / 2u > 64u ? iters / 2u : 64u),
    iters, (iters / 2u > 64u ? iters / 2u : 64u),
    64u,   64u
  };
  for (uint32_t res = 0; res <= 5u; ++res) {
    if (pwrite(vdec_fd, bsArr[res], bsLen[res], 0) != (ssize_t)bsLen[res]) return 36;

    FireflyVdecBenchReq b1 = { 0 }, b2 = { 0 };
    b1.num_cores = 1u; b1.res_mode = res; b1.in_bytes = bsLen[res]; b1.frames_per_core = fpcArr[res];
    if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_BENCH, &b1) != 0 || b1.errors != 0u) return 37;
    b2.num_cores = 2u; b2.res_mode = res; b2.in_bytes = bsLen[res]; b2.frames_per_core = fpcArr[res];
    if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_BENCH, &b2) != 0 || b2.errors != 0u) return 38;

    double fps1  = b1.fps_x10 / 10.0, fps2 = b2.fps_x10 / 10.0;
    double scale = (fps1 > 0.1) ? (fps2 / fps1) : 0.0;
    printf("  %s: 1-Core=%7.1f FPS (%4u MPix/s) | 2-Core=%7.1f FPS (%4u MPix/s, %.2fx scaling, %.1f eq-1080p FPS)\n",
           mtags[res], fps1, b1.mpix_s, fps2, b2.mpix_s, scale,
           ((double)b2.total_pixels / (double)b2.elapsed_us) * 1e6 / (1920.0 * 1080.0));
  }

  printf("ALL_FIREFLY_RKVDEC2_1080P_GOP_H264_HEVC_DECODER_CHECKS_PASSED\n");
  free(inSeq1080); free(hwSeq1080); free(hwCore1); free(refSeq1080); free(bs1080Avc); free(bs1080Hevc); free(gopStream);
  free(in256); free(hw256_0); free(hw256_1); free(ref256); free(bs256); free(hbs256);
  free(in360); free(hw360); free(ref360); free(bs360); free(hbs360);
  close(venc_fd); close(vdec_fd);
  return 0;
}

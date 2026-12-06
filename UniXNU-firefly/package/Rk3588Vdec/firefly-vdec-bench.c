// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-vdec-bench.c: End-to-End Verification & Benchmark Suite for RK3588S Dual-Core
//                       RKVDEC2 (VDPU381) Hardware H.264/AVC High@L4.0 & HEVC/H.265 Main@L4.0
//                       Video Decoder + 6-Silicon Pure-Hardware H.264 & HEVC Pipelines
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
extern int firefly_hevc_ref_decode_nv12(const uint8_t *bs, size_t bs_len, uint8_t *out_nv12, size_t out_cap, uint32_t *out_w, uint32_t *out_h);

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

  printf("=== Firefly RK3588S Dual-Core RKVDEC2 (VDPU381) H.264/AVC & HEVC/H.265 Hardware Decoder Suite ===\n");
  printf("[1/8] Info: magic=0x%08x ready=%u cores=0x%x clk=%uMHz id=[0x%08x,0x%08x] mmu=[0x%x,0x%x,0x%x,0x%x] pass=0x%x carveout=0x%08x(%uKiB)\n",
         dinfo.magic, dinfo.ready, dinfo.core_mask, dinfo.clk_mhz,
         dinfo.hw_id[0], dinfo.hw_id[1],
         dinfo.mmu_status[0], dinfo.mmu_status[1], dinfo.mmu_status[2], dinfo.mmu_status[3],
         dinfo.boot_pass_mask, dinfo.dma_phys_base, dinfo.dma_phys_size / 1024u);
  if (dinfo.magic != FIREFLY_VDEC_MAGIC || dinfo.ready != 1u || dinfo.core_mask != 0x3u) {
    fprintf(stderr, "RKVDEC2 hardware bring-up failed!\n");
    return 6;
  }

  // [2/8] Dual-Core 256x256 H.264 High@L4.0 Silicon Loopback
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
  double isoPsnr256 = calcPsnr(hw256_0, ref256, sz256);
  double psnr256Y   = calcPsnr(in256, hw256_0, 256u * 256u);
  double psnr256UV  = calcPsnr(in256 + 256u * 256u, hw256_0 + 256u * 256u, 256u * 128u);
  printf("[2/8] Dual-Core 256x256 H.264 High@L4.0 Decode: core0=%uus(%ucyc) core1=%uus(%ucyc) in=%uB core_exact=%d iso_mism=%zu(%.2fdB) PSNR_Y=%.2fdB UV=%.2fdB\n",
         dr0.elapsed_us, dr0.hw_cycles, dr1.elapsed_us, dr1.hw_cycles, er256.total_bytes,
         coreExact256, isoMism256, isoPsnr256, psnr256Y, psnr256UV);
  if (!coreExact256 || isoMism256 != 0u || psnr256Y < 35.0) return 13;

  // [3/8] Widescreen 640x360 H.264 High@L4.0 Silicon Loopback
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
  double isoPsnr360 = calcPsnr(hw360, ref360, sz360);
  double psnr360Y   = calcPsnr(in360, hw360, 640u * 360u);
  double psnr360UV  = calcPsnr(in360 + 640u * 360u, hw360 + 640u * 360u, 640u * 180u);
  printf("[3/8] Widescreen 640x360 H.264 High@L4.0 Decode: hw=%uus(%ucyc) in=%uB iso_mism=%zu(%.2fdB) PSNR_Y=%.2fdB UV=%.2fdB\n",
         dr360.elapsed_us, dr360.hw_cycles, er360.total_bytes, isoMism360, isoPsnr360, psnr360Y, psnr360UV);
  if (isoMism360 != 0u || psnr360Y < 35.0) return 19;

  // [4/8] Dual-Core 256x256 HEVC/H.265 Main@L4.0 Silicon Loopback (VEPU580 HEVC -> VDPU381 Core0 & Core1)
  if (pwrite(venc_fd, in256, sz256, 0) != (ssize_t)sz256) return 40;
  FireflyVencEncodeReq her256 = { 0 };
  her256.core_sel = 0u; her256.res_mode = FIREFLY_VENC_RES_HEVC_256x256;
  if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &her256) != 0 || pread(venc_fd, hbs256, her256.total_bytes, 0) != (ssize_t)her256.total_bytes) return 41;

  if (pwrite(vdec_fd, hbs256, her256.total_bytes, 0) != (ssize_t)her256.total_bytes) return 42;
  FireflyVdecDecodeReq hdr0 = { 0 }, hdr1 = { 0 };
  hdr0.core_sel = 0u; hdr0.res_mode = FIREFLY_VDEC_RES_HEVC_256x256; hdr0.in_bytes = her256.total_bytes;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &hdr0) != 0 || pread(vdec_fd, hw256_0, sz256, 0) != (ssize_t)sz256) {
    fprintf(stderr, "RKVDEC0 HEVC 256x256 decode failed irq=0x%x\n", hdr0.irq_status);
    return 43;
  }
  hdr1.core_sel = 1u; hdr1.res_mode = FIREFLY_VDEC_RES_HEVC_256x256; hdr1.in_bytes = her256.total_bytes;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &hdr1) != 0 || pread(vdec_fd, hw256_1, sz256, 0) != (ssize_t)sz256) {
    fprintf(stderr, "RKVDEC1 HEVC 256x256 decode failed irq=0x%x\n", hdr1.irq_status);
    return 44;
  }
  uint32_t rw = 0, rh = 0;
  if (firefly_hevc_ref_decode_nv12(hbs256, her256.total_bytes, ref256, sz256, &rw, &rh) != 0) return 45;
  int hCoreExact256  = (memcmp(hw256_0, hw256_1, sz256) == 0) ? 1 : 0;
  size_t hIsoMism256 = countDiffs(hw256_0, ref256, sz256);
  double hIsoPsnr256 = calcPsnr(hw256_0, ref256, sz256);
  double hPsnr256Y   = calcPsnr(in256, hw256_0, 256u * 256u);
  double hPsnr256UV  = calcPsnr(in256 + 256u * 256u, hw256_0 + 256u * 256u, 256u * 128u);
  printf("[4/8] Dual-Core 256x256 HEVC/H.265 Main@L4.0 Decode: core0=%uus(%ucyc) core1=%uus(%ucyc) in=%uB core_exact=%d iso_mism=%zu(%.2fdB) PSNR_Y=%.2fdB UV=%.2fdB\n",
         hdr0.elapsed_us, hdr0.hw_cycles, hdr1.elapsed_us, hdr1.hw_cycles, her256.total_bytes,
         hCoreExact256, hIsoMism256, hIsoPsnr256, hPsnr256Y, hPsnr256UV);
  if (!hCoreExact256 || hIsoPsnr256 < 60.0 || hPsnr256Y < 35.0) return 46;

  // [5/8] Widescreen 640x360 HEVC/H.265 Main@L4.0 Silicon Loopback
  if (pwrite(venc_fd, in360, sz360, 0) != (ssize_t)sz360) return 47;
  FireflyVencEncodeReq her360 = { 0 };
  her360.core_sel = 0u; her360.res_mode = FIREFLY_VENC_RES_HEVC_640x360;
  if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &her360) != 0 || pread(venc_fd, hbs360, her360.total_bytes, 0) != (ssize_t)her360.total_bytes) return 48;

  if (pwrite(vdec_fd, hbs360, her360.total_bytes, 0) != (ssize_t)her360.total_bytes) return 49;
  FireflyVdecDecodeReq hdr360 = { 0 };
  hdr360.core_sel = 0u; hdr360.res_mode = FIREFLY_VDEC_RES_HEVC_640x360; hdr360.in_bytes = her360.total_bytes;
  if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &hdr360) != 0 || pread(vdec_fd, hw360, sz360, 0) != (ssize_t)sz360) {
    fprintf(stderr, "RKVDEC0 HEVC 640x360 decode failed irq=0x%x\n", hdr360.irq_status);
    return 50;
  }
  if (firefly_hevc_ref_decode_nv12(hbs360, her360.total_bytes, ref360, sz360, &rw, &rh) != 0) return 51;
  size_t hIsoMism360 = countDiffs(hw360, ref360, sz360);
  double hIsoPsnr360 = calcPsnr(hw360, ref360, sz360);
  double hPsnr360Y   = calcPsnr(in360, hw360, 640u * 360u);
  double hPsnr360UV  = calcPsnr(in360 + 640u * 360u, hw360 + 640u * 360u, 640u * 180u);
  if (saveNv12AsPng("/tmp/firefly-rkvdec-hevc-640x360-hw.png", hw360, 640u, 360u) != 0) return 52;
  printf("[5/8] Widescreen 640x360 HEVC/H.265 Main@L4.0 Decode: hw=%uus(%ucyc) in=%uB iso_mism=%zu(%.2fdB) PSNR_Y=%.2fdB UV=%.2fdB -> /tmp/firefly-rkvdec-hevc-640x360-hw.png\n",
         hdr360.elapsed_us, hdr360.hw_cycles, her360.total_bytes, hIsoMism360, hIsoPsnr360, hPsnr360Y, hPsnr360UV);
  if (hIsoPsnr360 < 60.0 || hPsnr360Y < 35.0) return 53;

  // [6/8] & [7/8] 6-Silicon Pure-Hardware H.264 & HEVC Multimedia Pipelines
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

    // [6/8] H.264 6-Silicon Pipeline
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
    printf("[6/8] 6-Silicon H.264 Pipeline (VEPU121 %uB -> VDPU720 %uus -> IEPv2 %uus -> RKVENC1 %uB/%uus -> RKVDEC0 %uus/%ucyc -> RGA2 %.2fus): PSNR_Y=%.2fdB BGRA=%.2fdB\n",
           sreq.jpeg_bytes, jdr.elapsed_us, ireq.elapsed_us, per.total_bytes, per.elapsed_us,
           pdr.elapsed_us, pdr.hw_cycles, (double)creq1.timer_ticks_24m / 24.0,
           calcPsnr(nv12Stage, vdecOut, 256u * 256u), calcPsnr(refBgra, outBgra, 256u * 256u * 4u));

    // [7/8] HEVC/H.265 6-Silicon Pure-Hardware Pipeline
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
    printf("[7/8] 6-Silicon HEVC Pipeline  (VEPU121 %uB -> VDPU720 %uus -> IEPv2 %uus -> RKVENC1[HEVC] %uB/%uus -> RKVDEC0[HEVC] %uus/%ucyc iso_mism=%zu -> RGA2 %.2fus): PSNR_Y=%.2fdB BGRA=%.2fdB\n",
           sreq.jpeg_bytes, jdr.elapsed_us, ireq.elapsed_us, hper.total_bytes, hper.elapsed_us,
           hpdr.elapsed_us, hpdr.hw_cycles, pipeIsoMism, (double)creq2.timer_ticks_24m / 24.0,
           hPipePsnrY, hPipePsnrBgra);
    if (hPipePsnrY < 32.0 || hPipePsnrBgra < 30.0) return 61;

    free(jpg); free(nv12Stage); free(iepOut); free(vdecOut); free(pipeRef); free(pipeBs); free(refBgra); free(outBgra);
  } else {
    return 35;
  }
  close(vpu_fd); close(jpegd_fd); close(iep_fd); close(rga2_fd);

  // [8/8] Dual-Core Parallel RKVDEC2 Hardware H.264 & HEVC Decode Throughput
  printf("[8/8] RKVDEC2 Dual-Core Hardware H.264 & HEVC/H.265 Decode Throughput (@ 594 MHz):\n");
  const char *mtags[4]   = { "H.264 256x256", "H.264 640x360", "HEVC  256x256", "HEVC  640x360" };
  const uint8_t *bsArr[4] = { bs256, bs360, hbs256, hbs360 };
  const uint32_t bsLen[4] = { er256.total_bytes, er360.total_bytes, her256.total_bytes, her360.total_bytes };
  for (uint32_t res = 0; res <= 3u; ++res) {
    const uint32_t is360 = (res & 1u);
    const uint32_t fpc   = (!is360) ? iters : (iters / 2u > 64u ? iters / 2u : 64u);
    if (pwrite(vdec_fd, bsArr[res], bsLen[res], 0) != (ssize_t)bsLen[res]) return 36;

    FireflyVdecBenchReq b1 = { 0 }, b2 = { 0 };
    b1.num_cores = 1u; b1.res_mode = res; b1.in_bytes = bsLen[res]; b1.frames_per_core = fpc;
    if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_BENCH, &b1) != 0 || b1.errors != 0u) return 37;
    b2.num_cores = 2u; b2.res_mode = res; b2.in_bytes = bsLen[res]; b2.frames_per_core = fpc;
    if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_BENCH, &b2) != 0 || b2.errors != 0u) return 38;

    double fps1  = b1.fps_x10 / 10.0, fps2 = b2.fps_x10 / 10.0;
    double scale = (fps1 > 0.1) ? (fps2 / fps1) : 0.0;
    printf("  %s: 1-Core=%7.1f FPS (%4u MPix/s) | 2-Core=%7.1f FPS (%4u MPix/s, %.2fx scaling, %.1f eq-1080p FPS)\n",
           mtags[res], fps1, b1.mpix_s, fps2, b2.mpix_s, scale,
           ((double)b2.total_pixels / (double)b2.elapsed_us) * 1e6 / (1920.0 * 1080.0));
  }

  printf("ALL_FIREFLY_RKVDEC2_H264_HEVC_DECODER_CHECKS_PASSED\n");
  free(in256); free(hw256_0); free(hw256_1); free(ref256); free(bs256); free(hbs256);
  free(in360); free(hw360); free(ref360); free(bs360); free(hbs360);
  close(venc_fd); close(vdec_fd);
  return 0;
}

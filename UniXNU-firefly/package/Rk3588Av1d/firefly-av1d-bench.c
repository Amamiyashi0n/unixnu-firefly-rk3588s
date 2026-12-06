// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-av1d-bench.c: End-to-End Verification, Bit-Exact dav1d Cross-Check, Throughput
//                       & Full-HD 1080p AV1->HEVC Silicon Transcode Suite for RK3588S VPU981
#include "Rk3588Av1d.h"
#include "Rk3588Av1dStreams.inc"
#include "../Rk3588Venc/Rk3588Venc.h"
#include "../Rk3588Vdec/Rk3588Vdec.h"
#include "../Rk3588Iep/Rk3588Iep.h"
#include "../Rk3588Rga2/Rk3588Rga2.h"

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

extern int firefly_dav1d_decode_ivf_nv12(const uint8_t *ivf, size_t ivf_len,
                                         uint8_t *out_nv12, size_t frame_bytes,
                                         int max_frames);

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

static int saveRgbaPng(const char *path, uint8_t *rgba, uint32_t w, uint32_t h) {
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
  if (img) CGImageRelease(img);
  if (ctx) CGContextRelease(ctx);
  if (cs) CGColorSpaceRelease(cs);
  return rc;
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
      rgba[o + 0] = (uint8_t)R;
      rgba[o + 1] = (uint8_t)G;
      rgba[o + 2] = (uint8_t)B;
      rgba[o + 3] = 255u;
    }
  }
  int rc = saveRgbaPng(path, rgba, w, h);
  free(rgba);
  return rc;
}

static int saveBgraAsPng(const char *path, const uint8_t *bgra, uint32_t w, uint32_t h) {
  uint8_t *rgba = (uint8_t *)malloc((size_t)w * h * 4u);
  if (!rgba) return -1;
  for (size_t i = 0; i < (size_t)w * h; ++i) {
    rgba[i * 4u + 0u] = bgra[i * 4u + 2u];
    rgba[i * 4u + 1u] = bgra[i * 4u + 1u];
    rgba[i * 4u + 2u] = bgra[i * 4u + 0u];
    rgba[i * 4u + 3u] = 255u;
  }
  int rc = saveRgbaPng(path, rgba, w, h);
  free(rgba);
  return rc;
}

int main(int argc, char **argv) {
  uint32_t iters = 512u;
  if (argc > 1) {
    int v = atoi(argv[1]);
    if (v >= 4 && v <= 4096) iters = (uint32_t)v;
  }

  printf("=== Firefly RK3588S Dedicated VPU981 AV1 Hardware Decoder (av1d@fdc70000) Suite (iters=%u) ===\n", iters);

  int fd = open("/dev/rkav1d", O_RDWR);
  if (fd < 0) { perror("open /dev/rkav1d"); return 2; }

  /* [1/9] Hardware Info */
  FireflyAv1dInfo inf;
  memset(&inf, 0, sizeof(inf));
  if (ioctl(fd, FIREFLY_AV1D_IOC_INFO, &inf) != 0) { perror("FIREFLY_AV1D_IOC_INFO"); return 3; }
  printf("[1/9] /dev/rkav1d Info: magic=0x%08x ready=%u clk=%uMHz id=0x%08x build=0x%08x syn=0x%08x mmu_cfg=0x%x pass=0x%x dma=0x%08x(%uMiB)\n",
         inf.magic, inf.ready, inf.clk_mhz, inf.hw_id, inf.hw_build_id, inf.hw_syn_id,
         inf.mmu_cfg, inf.boot_pass_mask, inf.dma_phys_base, inf.dma_phys_size >> 20);
  if (inf.magic != FIREFLY_AV1D_MAGIC || inf.ready != 1u || inf.boot_pass_mask != 0x7u) {
    fprintf(stderr, "FAIL: VPU981 not ready!\n");
    return 4;
  }

  /* [2/9] 256x256 AV1 Main@L4.0 Intra KEY vs VideoLAN dav1d */
  const size_t sz256 = 256u * 256u * 3u / 2u;
  uint8_t *hw256  = (uint8_t *)calloc(1, sz256);
  uint8_t *ref256 = (uint8_t *)calloc(1, sz256);
  if (firefly_dav1d_decode_ivf_nv12(kAv1Ivf256, sizeof(kAv1Ivf256), ref256, sz256, 1) != 1) return 10;
  if (pwrite(fd, kAv1Ivf256, sizeof(kAv1Ivf256), 0) != (ssize_t)sizeof(kAv1Ivf256)) return 11;
  FireflyAv1dDecodeReq d256;
  memset(&d256, 0, sizeof(d256));
  d256.res_mode = FIREFLY_AV1D_RES_256x256;
  d256.in_bytes = (uint32_t)sizeof(kAv1Ivf256);
  if (ioctl(fd, FIREFLY_AV1D_IOC_DECODE, &d256) != 0) { perror("DECODE 256"); return 12; }
  if (pread(fd, hw256, sz256, 0) != (ssize_t)sz256) return 13;
  size_t mism256 = countDiffs(hw256, ref256, sz256);
  double psnr256 = calcPsnr(hw256, ref256, sz256);
  if (saveNv12AsPng("/tmp/firefly-rkav1d-256x256-hw.png", hw256, 256u, 256u) != 0) return 14;
  printf("[2/9] 256x256 AV1 Intra KEY Decode: obu=%uB irq=0x%x hw=%uus axi=%u/%u iso_mism=%zu/%zu(%.2fdB) -> /tmp/firefly-rkav1d-256x256-hw.png\n",
         d256.pkt_bytes, d256.irq_status, d256.elapsed_us, d256.axi_rd_words, d256.axi_wr_words, mism256, sz256, psnr256);
  if (mism256 != 0u) { fprintf(stderr, "FAIL: 256x256 mismatch=%zu!\n", mism256); return 15; }

  /* [3/9] 640x360 AV1 Main@L4.0 Intra KEY vs VideoLAN dav1d */
  const size_t sz360 = 640u * 360u * 3u / 2u;
  uint8_t *hw360  = (uint8_t *)calloc(1, sz360);
  uint8_t *ref360 = (uint8_t *)calloc(1, sz360);
  if (firefly_dav1d_decode_ivf_nv12(kAv1Ivf360, sizeof(kAv1Ivf360), ref360, sz360, 1) != 1) return 20;
  if (pwrite(fd, kAv1Ivf360, sizeof(kAv1Ivf360), 0) != (ssize_t)sizeof(kAv1Ivf360)) return 21;
  FireflyAv1dDecodeReq d360;
  memset(&d360, 0, sizeof(d360));
  d360.res_mode = FIREFLY_AV1D_RES_640x360;
  d360.in_bytes = (uint32_t)sizeof(kAv1Ivf360);
  if (ioctl(fd, FIREFLY_AV1D_IOC_DECODE, &d360) != 0) { perror("DECODE 360"); return 22; }
  if (pread(fd, hw360, sz360, 0) != (ssize_t)sz360) return 23;
  size_t mism360 = countDiffs(hw360, ref360, sz360);
  double psnr360 = calcPsnr(hw360, ref360, sz360);
  if (saveNv12AsPng("/tmp/firefly-rkav1d-640x360-hw.png", hw360, 640u, 360u) != 0) return 24;
  printf("[3/9] 640x360 AV1 Intra KEY Decode: obu=%uB irq=0x%x hw=%uus axi=%u/%u iso_mism=%zu/%zu(%.2fdB) -> /tmp/firefly-rkav1d-640x360-hw.png\n",
         d360.pkt_bytes, d360.irq_status, d360.elapsed_us, d360.axi_rd_words, d360.axi_wr_words, mism360, sz360, psnr360);
  if (mism360 != 0u) { fprintf(stderr, "FAIL: 640x360 mismatch=%zu!\n", mism360); return 25; }

  /* [4/9] & [5/9] Full-HD 1920x1080 Intra KEY + 4-Frame GOP4 (KEY0->P1->P2->P3) DPB Loop vs dav1d */
  const size_t sz1080 = 1920u * 1080u * 3u / 2u;
  uint8_t *hw1080Seq  = (uint8_t *)calloc(4u, sz1080);
  uint8_t *ref1080Seq = (uint8_t *)calloc(4u, sz1080);
  if (firefly_dav1d_decode_ivf_nv12(kAv1Ivf1080Gop4, sizeof(kAv1Ivf1080Gop4), ref1080Seq, sz1080, 4) != 4) return 30;
  if (pwrite(fd, kAv1Ivf1080Gop4, sizeof(kAv1Ivf1080Gop4), 0) != (ssize_t)sizeof(kAv1Ivf1080Gop4)) return 31;

  uint32_t gopUs[4] = {0}, gopPkt[4] = {0}, gopAxi[4] = {0};
  for (uint32_t g = 0; g < 4u; ++g) {
    FireflyAv1dDecodeReq dg;
    memset(&dg, 0, sizeof(dg));
    dg.flags    = FIREFLY_AV1D_PACK_GOP(g);
    dg.res_mode = FIREFLY_AV1D_RES_1920x1080;
    dg.in_bytes = (uint32_t)sizeof(kAv1Ivf1080Gop4);
    if (ioctl(fd, FIREFLY_AV1D_IOC_DECODE, &dg) != 0) { perror("DECODE 1080p GOP"); return 32 + (int)g; }
    if (pread(fd, hw1080Seq + (size_t)g * sz1080, sz1080, 0) != (ssize_t)sz1080) return 36 + (int)g;
    gopUs[g]  = dg.elapsed_us;
    gopPkt[g] = dg.pkt_bytes;
    gopAxi[g] = dg.axi_rd_words + dg.axi_wr_words;
  }
  size_t mism1080Key = countDiffs(hw1080Seq, ref1080Seq, sz1080);
  double psnr1080Key = calcPsnr(hw1080Seq, ref1080Seq, sz1080);
  printf("[4/9] Full-HD 1920x1080 AV1 Intra KEY0 Decode: obu=%uB hw=%uus axi_words=%u iso_mism=%zu/%zu(%.2fdB)\n",
         gopPkt[0], gopUs[0], gopAxi[0], mism1080Key, sz1080, psnr1080Key);
  if (mism1080Key != 0u) { fprintf(stderr, "FAIL: 1080p KEY0 mismatch=%zu!\n", mism1080Key); return 40; }

  size_t mism1080Gop = countDiffs(hw1080Seq, ref1080Seq, 4u * sz1080);
  double psnr1080Gop = calcPsnr(hw1080Seq, ref1080Seq, 4u * sz1080);
  size_t key0VsP3    = countDiffs(hw1080Seq, hw1080Seq + 3u * sz1080, sz1080);
  if (saveNv12AsPng("/tmp/firefly-rkav1d-1080p-gop-p3.png", hw1080Seq + 3u * sz1080, 1920u, 1080u) != 0) return 41;
  printf("[5/9] Full-HD 1920x1080 AV1 GOP4 DPB Decode (KEY0->P1->P2->P3): obu=[%u,%u,%u,%u]B hw=[%u,%u,%u,%u]us iso_mism=%zu/%zu(%.2fdB) KEY0_vs_P3_changed=%zuB -> /tmp/firefly-rkav1d-1080p-gop-p3.png\n",
         gopPkt[0], gopPkt[1], gopPkt[2], gopPkt[3],
         gopUs[0], gopUs[1], gopUs[2], gopUs[3],
         mism1080Gop, 4u * sz1080, psnr1080Gop, key0VsP3);
  if (mism1080Gop != 0u || key0VsP3 < 50000u) {
    fprintf(stderr, "FAIL: 1080p GOP4 mismatch=%zu changed=%zu!\n", mism1080Gop, key0VsP3);
    return 42;
  }

  /* [6/9] 256x256 & 640x360 Throughput */
  if (pwrite(fd, kAv1Ivf256, sizeof(kAv1Ivf256), 0) != (ssize_t)sizeof(kAv1Ivf256)) return 50;
  FireflyAv1dBenchReq b256;
  memset(&b256, 0, sizeof(b256));
  b256.res_mode = FIREFLY_AV1D_RES_256x256;
  b256.gop_len  = 1u;
  b256.in_bytes = (uint32_t)sizeof(kAv1Ivf256);
  b256.frames   = iters;
  if (ioctl(fd, FIREFLY_AV1D_IOC_BENCH, &b256) != 0 || b256.errors != 0u) return 51;

  if (pwrite(fd, kAv1Ivf360, sizeof(kAv1Ivf360), 0) != (ssize_t)sizeof(kAv1Ivf360)) return 52;
  FireflyAv1dBenchReq b360;
  memset(&b360, 0, sizeof(b360));
  b360.res_mode = FIREFLY_AV1D_RES_640x360;
  b360.gop_len  = 1u;
  b360.in_bytes = (uint32_t)sizeof(kAv1Ivf360);
  b360.frames   = iters;
  if (ioctl(fd, FIREFLY_AV1D_IOC_BENCH, &b360) != 0 || b360.errors != 0u) return 53;
  printf("[6/9] VPU981 AV1 SD/nHD Throughput (%u frames): 256x256=%u.%u FPS (%u MPix/s, %uus) | 640x360=%u.%u FPS (%u MPix/s, %uus) errs=0\n",
         iters, b256.fps_x10 / 10u, b256.fps_x10 % 10u, b256.mpix_s, b256.elapsed_us,
         b360.fps_x10 / 10u, b360.fps_x10 % 10u, b360.mpix_s, b360.elapsed_us);

  /* [7/9] Full-HD 1920x1080 Intra KEY & GOP4 Throughput */
  if (pwrite(fd, kAv1Ivf1080Gop4, sizeof(kAv1Ivf1080Gop4), 0) != (ssize_t)sizeof(kAv1Ivf1080Gop4)) return 60;
  FireflyAv1dBenchReq b1080Key, b1080Gop;
  memset(&b1080Key, 0, sizeof(b1080Key));
  b1080Key.res_mode = FIREFLY_AV1D_RES_1920x1080;
  b1080Key.gop_len  = 1u;
  b1080Key.in_bytes = (uint32_t)sizeof(kAv1Ivf1080Gop4);
  b1080Key.frames   = iters;
  if (ioctl(fd, FIREFLY_AV1D_IOC_BENCH, &b1080Key) != 0 || b1080Key.errors != 0u) return 61;

  memset(&b1080Gop, 0, sizeof(b1080Gop));
  b1080Gop.res_mode = FIREFLY_AV1D_RES_1920x1080;
  b1080Gop.gop_len  = 4u;
  b1080Gop.in_bytes = (uint32_t)sizeof(kAv1Ivf1080Gop4);
  b1080Gop.frames   = iters;
  if (ioctl(fd, FIREFLY_AV1D_IOC_BENCH, &b1080Gop) != 0 || b1080Gop.errors != 0u) return 62;
  printf("[7/9] Full-HD 1920x1080 VPU981 AV1 Throughput (%u frames): Intra KEY=%u.%u FPS (%u MPix/s, %uus) | GOP4(KEY+3P)=%u.%u FPS (%u MPix/s, %uus) errs=0\n",
         iters, b1080Key.fps_x10 / 10u, b1080Key.fps_x10 % 10u, b1080Key.mpix_s, b1080Key.elapsed_us,
         b1080Gop.fps_x10 / 10u, b1080Gop.fps_x10 % 10u, b1080Gop.mpix_s, b1080Gop.elapsed_us);

  /* [8/9] Pure-Silicon Full-HD 1920x1080 4-Frame AV1 -> HEVC Hardware Transcode (AV1D -> VEPU580 -> VDPU381) */
  int venc_fd = open("/dev/rkvenc", O_RDWR);
  int vdec_fd = open("/dev/rkvdec", O_RDWR);
  if (venc_fd < 0 || vdec_fd < 0) { perror("open /dev/rkvenc or /dev/rkvdec"); return 70; }
  uint8_t *hevcBs    = (uint8_t *)malloc(512u * 1024u);
  uint8_t *hevcRecon = (uint8_t *)calloc(1, sz1080);
  uint32_t hevcBytes[4] = {0}, encUsSum = 0u, decUsSum = 0u;
  for (uint32_t g = 0; g < 4u; ++g) {
    const uint8_t *srcFrm = hw1080Seq + (size_t)g * sz1080;
    if (pwrite(venc_fd, srcFrm, sz1080, 0) != (ssize_t)sz1080) return 71;
    FireflyVencEncodeReq ereq;
    memset(&ereq, 0, sizeof(ereq));
    ereq.core_sel = FIREFLY_VENC_PACK_CORE_GOP(0u, g);
    ereq.res_mode = FIREFLY_VENC_RES_HEVC_1920x1080;
    if (ioctl(venc_fd, FIREFLY_VENC_IOC_ENCODE, &ereq) != 0) { perror("VEPU580 HEVC ENCODE"); return 72; }
    if (pread(venc_fd, hevcBs, ereq.total_bytes, 0) != (ssize_t)ereq.total_bytes) return 73;
    hevcBytes[g] = ereq.total_bytes;
    encUsSum    += ereq.elapsed_us;

    if (pwrite(vdec_fd, hevcBs, ereq.total_bytes, 0) != (ssize_t)ereq.total_bytes) return 74;
    FireflyVdecDecodeReq vreq;
    memset(&vreq, 0, sizeof(vreq));
    vreq.core_sel = FIREFLY_VDEC_PACK_CORE_GOP(0u, g);
    vreq.res_mode = FIREFLY_VDEC_RES_HEVC_1920x1080;
    vreq.in_bytes = ereq.total_bytes;
    if (ioctl(vdec_fd, FIREFLY_VDEC_IOC_DECODE, &vreq) != 0) { perror("VDPU381 HEVC DECODE"); return 75; }
    decUsSum += vreq.elapsed_us;
    if (g == 3u) {
      if (pread(vdec_fd, hevcRecon, sz1080, 0) != (ssize_t)sz1080) return 76;
    }
  }
  double xcodePsnrY = calcPsnr(hw1080Seq + 3u * sz1080, hevcRecon, 1920u * 1080u);
  uint32_t av1TotB  = gopPkt[0] + gopPkt[1] + gopPkt[2] + gopPkt[3];
  uint32_t hevcTotB = hevcBytes[0] + hevcBytes[1] + hevcBytes[2] + hevcBytes[3];
  uint32_t av1UsSum = gopUs[0] + gopUs[1] + gopUs[2] + gopUs[3];
  printf("[8/9] Pure-Silicon 1080p GOP4 AV1->HEVC Transcode (VPU981->VEPU580->VDPU381): AV1=%uB(%uus) -> HEVC=[%u,%u,%u,%u]B(tot=%uB, %uus) -> VDPU381(%uus) P3_PSNR_Y=%.2fdB\n",
         av1TotB, av1UsSum, hevcBytes[0], hevcBytes[1], hevcBytes[2], hevcBytes[3],
         hevcTotB, encUsSum, decUsSum, xcodePsnrY);
  if (xcodePsnrY < 42.0) { fprintf(stderr, "FAIL: Low transcode PSNR %.2fdB!\n", xcodePsnrY); return 77; }

  /* [9/9] 3-Silicon Post-Processing & Display Pipeline (AV1D -> IEPv2 -> RGA2 NV12->BGRA8888) */
  int iep_fd  = open("/dev/rkiep", O_RDWR);
  int rga2_fd = open("/dev/rkrga2", O_RDWR);
  if (iep_fd < 0 || rga2_fd < 0) { perror("open /dev/rkiep or /dev/rkrga2"); return 80; }
  if (pwrite(iep_fd, hw256, sz256, 0) != (ssize_t)sz256) return 81;
  FireflyIepProcReq ipr;
  memset(&ipr, 0, sizeof(ipr));
  ipr.dil_mode = FIREFLY_IEP_DIL_BYPASS;
  ipr.width    = 256u;
  ipr.height   = 256u;
  if (ioctl(iep_fd, FIREFLY_IEP_IOC_PROCESS, &ipr) != 0) return 82;
  uint8_t *iepNv12 = (uint8_t *)malloc(sz256);
  if (pread(iep_fd, iepNv12, sz256, 0) != (ssize_t)sz256) return 83;

  if (pwrite(rga2_fd, iepNv12, sz256, 0) != (ssize_t)sz256) return 84;
  FireflyRga2OpReq rop;
  memset(&rop, 0, sizeof(rop));
  rop.op             = FIREFLY_RGA2_OP_NV12_CSC;
  rop.width          = 256u;
  rop.height         = 256u;
  rop.csc_full_range = 1u;
  if (ioctl(rga2_fd, FIREFLY_RGA2_IOC_OP, &rop) != 0) return 85;
  uint8_t *bgra256 = (uint8_t *)malloc(256u * 256u * 4u);
  if (pread(rga2_fd, bgra256, 256u * 256u * 4u, 0) != (ssize_t)(256u * 256u * 4u)) return 86;
  if (saveBgraAsPng("/tmp/firefly-rkav1d-pipeline-256p.png", bgra256, 256u, 256u) != 0) return 87;
  printf("[9/9] 3-Silicon AV1 Post-Proc Pipeline (VPU981->IEPv2->RGA2): av1=%uus -> iep=%uus -> rga2=%uus(%uticks) -> /tmp/firefly-rkav1d-pipeline-256p.png\n",
         d256.elapsed_us, ipr.elapsed_us, rop.elapsed_us, rop.timer_ticks_24m);

  printf("ALL 9 RK3588S VPU981 AV1D HARDWARE TESTS PASSED (0 BYTE MISMATCHES VS DAV1D)!\n");

  free(bgra256); free(iepNv12); free(hevcRecon); free(hevcBs);
  free(ref1080Seq); free(hw1080Seq); free(ref360); free(hw360); free(ref256); free(hw256);
  close(rga2_fd); close(iep_fd); close(vdec_fd); close(venc_fd); close(fd);
  return 0;
}

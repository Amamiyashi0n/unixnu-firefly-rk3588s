// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-iep-bench.c: End-to-End RK3588S IEPv2 Hardware Video Deinterlacer (EEDI & MEMC I5O2),
//                      Comb/Motion-Histogram Analyzer & 4-Stage Silicon Pipeline
//                      (VEPU121 -> VDPU720 -> IEPv2 -> RGA2) Verification Suite
#include "Rk3588Iep.h"
#include "../Rk3588Vpu/Rk3588Vpu.h"
#include "../Rk3588Jpegd/Rk3588Jpegd.h"
#include "../Rk3588Rga2/Rk3588Rga2.h"
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <fcntl.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static int decode_jfif_bgra(const uint8_t *jpg, size_t jpgLen, uint8_t *outBgra, uint32_t w, uint32_t h) {
  CFDataRef data = CFDataCreate(NULL, jpg, (CFIndex)jpgLen);
  if (!data) return -1;
  CGImageSourceRef src = CGImageSourceCreateWithData(data, NULL);
  CFRelease(data);
  if (!src) return -2;
  CGImageRef img = CGImageSourceCreateImageAtIndex(src, 0, NULL);
  CFRelease(src);
  if (!img) return -3;
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(outBgra, w, h, 8, w * 4,
      cs, kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst);
  CGColorSpaceRelease(cs);
  if (!ctx) { CGImageRelease(img); return -4; }
  CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), img);
  CGContextRelease(ctx);
  CGImageRelease(img);
  return 0;
}

static void fill_diagonal_nv12(uint8_t *nv12, uint32_t w, uint32_t h, int shiftX) {
  uint8_t *yPlane  = nv12;
  uint8_t *uvPlane = nv12 + w * h;
  for (uint32_t y = 0; y < h; ++y) {
    for (uint32_t x = 0; x < w; ++x) {
      int sx = (int)x - shiftX;
      // Smooth anti-aliased diagonal ramp + edge band for EEDI & MEMC evaluation
      int d = sx - (int)y;
      int lum = 128 + d * 2;
      if (lum < 24)  lum = 24;
      if (lum > 232) lum = 232;
      yPlane[y * w + x] = (uint8_t)lum;
    }
  }
  for (uint32_t cy = 0; cy < h / 2u; ++cy) {
    for (uint32_t cx = 0; cx < w / 2u; ++cx) {
      uvPlane[cy * w + cx * 2u + 0u] = (uint8_t)(96u + ((cx + cy) & 63u));
      uvPlane[cy * w + cx * 2u + 1u] = (uint8_t)(160u - ((cx + cy) & 63u));
    }
  }
}

static double calc_luma_psnr(const uint8_t *a, const uint8_t *b, size_t count) {
  double mse = 0.0;
  for (size_t i = 0; i < count; ++i) {
    double d = (double)a[i] - (double)b[i];
    mse += d * d;
  }
  mse /= (double)count;
  return (mse > 0.0) ? (10.0 * log10((255.0 * 255.0) / mse)) : 99.0;
}

int main(int argc, char **argv) {
  uint32_t iters = 512u;
  if (argc > 1) {
    int v = atoi(argv[1]);
    if (v > 0 && v <= 2048) iters = (uint32_t)v;
  }

  int fd = open("/dev/rkiep", O_RDWR);
  if (fd < 0) { perror("open(/dev/rkiep)"); return 1; }

  FireflyIepInfo info;
  memset(&info, 0, sizeof(info));
  if (ioctl(fd, FIREFLY_IEP_IOC_INFO, &info) != 0) { perror("FIREFLY_IEP_IOC_INFO"); return 2; }
  printf("[1/6] IEPv2 Silicon Identity & IOMMUv2 State:\n");
  printf("  iep @ 0xfdbb0000: ready=%u clk=%uMHz mmu=0x%x boot_pass=0x%x hw_frm_cnt=%u carveout=0x%x\n",
         info.ready, info.clk_mhz, info.mmu_status, info.boot_pass_mask, info.hw_frm_cnt, info.dma_phys_base);
  if (!info.ready || (info.mmu_status & 1u) == 0u || info.boot_pass_mask != 0x7u) {
    fprintf(stderr, "FAIL: unexpected IEPv2 hardware init state\n");
    return 3;
  }

  const uint32_t W = 256u, H = 256u;
  const size_t nv12Bytes = (W * H * 3u) / 2u;
  uint8_t *inBuf  = (uint8_t *)malloc(nv12Bytes * 3u);
  uint8_t *gtBuf  = (uint8_t *)malloc(nv12Bytes);
  uint8_t *outBuf = (uint8_t *)malloc(nv12Bytes * 2u);
  if (!inBuf || !gtBuf || !outBuf) return 4;

  // 2. Hardware BYPASS NV12 DMA bit-exact verification
  printf("[2/6] IEPv2 Hardware BYPASS NV12 DMA Integrity (256x256):\n");
  fill_diagonal_nv12(gtBuf, W, H, 0);
  if (write(fd, gtBuf, nv12Bytes) != (ssize_t)nv12Bytes) return 5;
  {
    FireflyIepProcReq req;
    memset(&req, 0, sizeof(req));
    req.dil_mode = FIREFLY_IEP_DIL_BYPASS; req.width = W; req.height = H;
    if (ioctl(fd, FIREFLY_IEP_IOC_PROCESS, &req) != 0 || pread(fd, outBuf, nv12Bytes, 0) != (ssize_t)nv12Bytes) return 6;
    uint32_t mism = 0u;
    for (size_t i = 0; i < nv12Bytes; ++i) if (outBuf[i] != gtBuf[i]) ++mism;
    printf("  DIL_MODE_BYPASS: %u us (irq=0x%x) | %zu B NV12 mism=%u\n", req.elapsed_us, req.irq_status, nv12Bytes, mism);
    if (mism != 0u) return 7;
  }

  // 3. Hardware Edge-Directed Spatial Deinterlacing (EEDI I1O1T & I1O1B)
  printf("[3/6] IEPv2 Edge-Directed Spatial Deinterlacing (EEDI I1O1T & I1O1B):\n");
  memcpy(inBuf, gtBuf, nv12Bytes);
  // Corrupt odd lines with a +24 px shifted comb field to simulate severe interlaced combing
  for (uint32_t y = 1u; y < H; y += 2u) {
    for (uint32_t x = 0; x < W; ++x) {
      inBuf[y * W + x] = gtBuf[y * W + ((x + 24u) & (W - 1u))];
    }
  }
  double combedPsnr = calc_luma_psnr(inBuf, gtBuf, W * H);
  if (write(fd, inBuf, nv12Bytes) != (ssize_t)nv12Bytes) return 8;
  {
    FireflyIepProcReq req;
    memset(&req, 0, sizeof(req));
    req.dil_mode = FIREFLY_IEP_DIL_I1O1T; req.width = W; req.height = H; req.eedi_thr0 = 12u;
    if (ioctl(fd, FIREFLY_IEP_IOC_PROCESS, &req) != 0 || pread(fd, outBuf, nv12Bytes, 0) != (ssize_t)nv12Bytes) return 9;
    double eediTopPsnr = calc_luma_psnr(outBuf, gtBuf, W * H);
    printf("  EEDI_I1O1T 256x256: %u us (irq=0x%x) | combed_in=%.2f dB -> reconstructed=%.2f dB (+%.2f dB gain)\n",
           req.elapsed_us, req.irq_status, combedPsnr, eediTopPsnr, eediTopPsnr - combedPsnr);
    if (eediTopPsnr < 32.0 || eediTopPsnr <= combedPsnr + 4.0) return 10;
  }
  // Corrupt even lines and reconstruct from Bottom field via I1O1B
  memcpy(inBuf, gtBuf, nv12Bytes);
  for (uint32_t y = 0u; y < H; y += 2u) {
    for (uint32_t x = 0; x < W; ++x) {
      inBuf[y * W + x] = gtBuf[y * W + ((x + 24u) & (W - 1u))];
    }
  }
  if (write(fd, inBuf, nv12Bytes) != (ssize_t)nv12Bytes) return 11;
  {
    FireflyIepProcReq req;
    memset(&req, 0, sizeof(req));
    req.dil_mode = FIREFLY_IEP_DIL_I1O1B; req.field_order = 1u; req.width = W; req.height = H; req.eedi_thr0 = 12u;
    if (ioctl(fd, FIREFLY_IEP_IOC_PROCESS, &req) != 0 || pread(fd, outBuf, nv12Bytes, 0) != (ssize_t)nv12Bytes) return 12;
    double eediBotPsnr = calc_luma_psnr(outBuf, gtBuf, W * H);
    printf("  EEDI_I1O1B 256x256: %u us (irq=0x%x) | combed_in=%.2f dB -> reconstructed=%.2f dB (+%.2f dB gain)\n",
           req.elapsed_us, req.irq_status, combedPsnr, eediBotPsnr, eediBotPsnr - combedPsnr);
    if (eediBotPsnr < 32.0) return 13;
  }

  // 4. Hardware 5-Field Motion-Compensated Temporal Deinterlacing (I5O2 MEMC + MV Histogram)
  printf("[4/6] IEPv2 5-Field Motion-Adaptive Temporal Deinterlacing (I5O2 MEMC & MV Histogram):\n");
  fill_diagonal_nv12(inBuf + 0u * nv12Bytes, W, H, 0);  // CUR
  fill_diagonal_nv12(inBuf + 1u * nv12Bytes, W, H, 4);  // NXT (+4 px pan)
  fill_diagonal_nv12(inBuf + 2u * nv12Bytes, W, H, -4); // PRE (-4 px pan)
  if (write(fd, inBuf, nv12Bytes * 3u) != (ssize_t)(nv12Bytes * 3u)) return 14;
  {
    FireflyIepProcReq req;
    memset(&req, 0, sizeof(req));
    req.dil_mode = FIREFLY_IEP_DIL_I5O2; req.width = W; req.height = H;
    // Run 2 passes so temporal MD/MV history buffers warm up on frame t-1 -> frame t
    if (ioctl(fd, FIREFLY_IEP_IOC_PROCESS, &req) != 0) return 15;
    if (ioctl(fd, FIREFLY_IEP_IOC_PROCESS, &req) != 0 || pread(fd, outBuf, nv12Bytes * 2u, 0) != (ssize_t)(nv12Bytes * 2u)) return 16;
    double psnrTop = calc_luma_psnr(outBuf, gtBuf, W * H);
    double psnrBot = calc_luma_psnr(outBuf + nv12Bytes, gtBuf, W * H);
    printf("  MEMC_I5O2 256x256 -> 2 frames: %u us | top=%.2f dB bot=%.2f dB | mv_hist_sum=%u peak_bin=%u grad=[%u,%u] comb=%u\n",
           req.elapsed_us, psnrTop, psnrBot, req.mv_hist_sum, req.mv_peak_bin, req.ff_gradt_tcnt, req.ff_gradt_bcnt, req.out_comb_cnt);
    if (psnrTop < 28.0 || psnrBot < 28.0) return 17;
  }

  // 5. 4-Stage Pure Silicon Multimedia Pipeline: VEPU121 -> VDPU720 -> IEPv2 -> RGA2
  printf("[5/6] 4-Stage Pure Silicon Multimedia Pipeline (VEPU121 -> VDPU720 -> IEPv2 -> RGA2):\n");
  int vpu_fd   = open("/dev/rkvpu", O_RDWR);
  int jpegd_fd = open("/dev/rkjpegd", O_RDWR);
  int rga2_fd  = open("/dev/rkrga2", O_RDWR);
  if (vpu_fd >= 0 && jpegd_fd >= 0 && rga2_fd >= 0) {
    // Pre-initialize all lazy hardware blocks first so no boot self-test overwrites staged buffers
    struct FireflyVpuInfo   vinfo; memset(&vinfo, 0, sizeof(vinfo)); (void)ioctl(vpu_fd,   FIREFLY_VPU_IOC_INFO,   &vinfo);
    struct FireflyJpegdInfo jinfo; memset(&jinfo, 0, sizeof(jinfo)); (void)ioctl(jpegd_fd, FIREFLY_JPEGD_IOC_INFO, &jinfo);
    FireflyRga2Info         rinfo; memset(&rinfo, 0, sizeof(rinfo)); (void)ioctl(rga2_fd,  FIREFLY_RGA2_IOC_INFO,  &rinfo);

    struct FireflyVpuSampleReq sreq = { 0u, 90u, 0u, 0u };
    if (ioctl(vpu_fd, FIREFLY_VPU_IOC_SAMPLE, &sreq) != 0) return 18;
    uint8_t *jpg     = (uint8_t *)malloc(65536);
    uint8_t *refBgra = (uint8_t *)malloc(W * H * 4u);
    uint8_t *hwBgra  = (uint8_t *)malloc(W * H * 4u);
    if (pread(vpu_fd, jpg, sreq.jpeg_bytes, 0) != (ssize_t)sreq.jpeg_bytes) return 19;
    if (decode_jfif_bgra(jpg, sreq.jpeg_bytes, refBgra, W, H) != 0) return 20;

    if (pwrite(jpegd_fd, jpg, sreq.jpeg_bytes, 0) != (ssize_t)sreq.jpeg_bytes) return 21;
    struct FireflyJpegdDecodeReq dreq; memset(&dreq, 0, sizeof(dreq)); dreq.in_jpeg_bytes = sreq.jpeg_bytes;
    if (ioctl(jpegd_fd, FIREFLY_JPEGD_IOC_DECODE, &dreq) != 0 || pread(jpegd_fd, inBuf, nv12Bytes, 0) != (ssize_t)nv12Bytes) return 22;

    if (write(fd, inBuf, nv12Bytes) != (ssize_t)nv12Bytes) return 23;
    FireflyIepProcReq ireq; memset(&ireq, 0, sizeof(ireq));
    ireq.dil_mode = FIREFLY_IEP_DIL_I1O1T; ireq.width = W; ireq.height = H; ireq.eedi_thr0 = 12u;
    if (ioctl(fd, FIREFLY_IEP_IOC_PROCESS, &ireq) != 0 || pread(fd, outBuf, nv12Bytes, 0) != (ssize_t)nv12Bytes) return 24;

    if (write(rga2_fd, outBuf, nv12Bytes) != (ssize_t)nv12Bytes) return 25;
    FireflyRga2OpReq creq; memset(&creq, 0, sizeof(creq));
    creq.op = FIREFLY_RGA2_OP_NV12_CSC; creq.width = W; creq.height = H; creq.csc_full_range = 1u;
    if (ioctl(rga2_fd, FIREFLY_RGA2_IOC_OP, &creq) != 0 || pread(rga2_fd, hwBgra, W * H * 4u, 0) != (ssize_t)(W * H * 4u)) return 26;

    double mse = 0.0;
    for (size_t p = 0; p < W * H * 3u; ++p) {
      size_t idx = (p / 3u) * 4u + (p % 3u);
      double d = (double)hwBgra[idx] - (double)refBgra[idx];
      mse += d * d;
    }
    mse /= (double)(W * H * 3u);
    double psnr = (mse > 0.0) ? (10.0 * log10((255.0 * 255.0) / mse)) : 99.0;
    printf("  VEPU121 (%u B JFIF) -> VDPU720 (%u us NV12) -> IEPv2 (%u us EEDI) -> RGA2 (%.2f us BGRA) | PSNR=%.2f dB\n",
           sreq.jpeg_bytes, dreq.elapsed_us, ireq.elapsed_us, (double)creq.timer_ticks_24m / 24.0, psnr);
    free(jpg); free(refBgra); free(hwBgra);
    close(vpu_fd); close(jpegd_fd); close(rga2_fd);
    if (psnr < 33.0) return 27;
  } else {
    return 28;
  }

  // 6. IEPv2 Hardware Throughput Benchmark (BYPASS, EEDI I1O1T, MEMC I5O2)
  printf("[6/6] IEPv2 Hardware Throughput (%u passes/mode @ 594 MHz):\n", iters);
  const uint32_t modes[3] = { FIREFLY_IEP_DIL_BYPASS, FIREFLY_IEP_DIL_I1O1T, FIREFLY_IEP_DIL_I5O2 };
  const char *mnames[3]   = { "BYPASS_NV12", "EEDI_I1O1T ", "MEMC_I5O2  " };
  for (int m = 0; m < 3; ++m) {
    FireflyIepBenchReq br;
    memset(&br, 0, sizeof(br));
    br.dil_mode = modes[m]; br.width = W; br.height = H; br.iterations = iters;
    if (ioctl(fd, FIREFLY_IEP_IOC_BENCH, &br) != 0 || br.errors != 0u) return 29;
    double fps  = ((double)br.out_frames * 1e6) / (double)br.elapsed_us;
    double mpix = (double)br.total_pixels / (double)br.elapsed_us;
    double gbs  = ((double)br.total_bytes / ((double)br.elapsed_us * 1e-6)) / 1e9;
    printf("  %s: %8.1f out_FPS | %7.1f MPix/s (%5.2f GB/s AXI) | %llu frames in %.2f ms\n",
           mnames[m], fps, mpix, gbs, (unsigned long long)br.out_frames, (double)br.elapsed_us / 1000.0);
  }

  printf("ALL_FIREFLY_IEP2_VIDEO_ENHANCE_CHECKS_PASSED\n");
  free(inBuf); free(gtBuf); free(outBuf);
  close(fd);
  return 0;
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-rga2-bench.c: End-to-End RGA2 Compositor/Rotator/CSC + 24 MHz RKTIMER +
//                       3-Stage Silicon Pipeline (VEPU121 -> VDPU720 -> RGA2) +
//                       3-Core Heterogeneous RGA Cluster (RGA3 x2 + RGA2 x1) Suite
#include "Rk3588Rga2.h"
#include "../Rk3588Rga/Rk3588Rga.h"
#include "../Rk3588Vpu/Rk3588Vpu.h"
#include "../Rk3588Jpegd/Rk3588Jpegd.h"
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <fcntl.h>
#include <math.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static uint64_t host_now_us(void) {
  static mach_timebase_info_data_t tb = {0, 0};
  if (tb.denom == 0) mach_timebase_info(&tb);
  return (mach_absolute_time() * tb.numer) / (tb.denom * 1000ULL);
}

struct Rga3ThreadCtx {
  int fd;
  uint32_t iters;
  struct FireflyRgaBenchReq req;
  int rc;
};

static void *rga3_worker(void *arg) {
  struct Rga3ThreadCtx *ctx = (struct Rga3ThreadCtx *)arg;
  memset(&ctx->req, 0, sizeof(ctx->req));
  ctx->req.core_mask  = 0x3u;
  ctx->req.iterations = ctx->iters;
  ctx->rc = ioctl(ctx->fd, FIREFLY_RGA_IOC_BENCH, &ctx->req);
  return NULL;
}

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

int main(int argc, char **argv) {
  uint32_t iters = 512u;
  if (argc > 1) {
    int v = atoi(argv[1]);
    if (v > 0 && v <= 1024) iters = (uint32_t)v;
  }

  int fd = open("/dev/rkrga2", O_RDWR);
  if (fd < 0) { perror("open(/dev/rkrga2)"); return 1; }

  FireflyRga2Info info;
  memset(&info, 0, sizeof(info));
  if (ioctl(fd, FIREFLY_RGA2_IOC_INFO, &info) != 0) { perror("IOC_INFO"); return 2; }
  printf("[1/6] RGA2 Silicon Identity & 24 MHz 64-Bit RKTIMER:\n");
  printf("  rga2 @ 0xfdb80000: ready=%u ver=0x%08x (%u.%u) clk=%uMHz boot_pass=0x%x\n",
         info.ready, info.hw_version, info.ver_major, info.ver_minor, info.freq_mhz, info.boot_pass_mask);
  printf("  rktimer @ 0xfeae0000: ready=%u measured_hz=%u Hz ticks=%llu (41.67 ns/tick)\n",
         info.timer_ready, info.timer_hz, (unsigned long long)info.timer_ticks);
  if (!info.ready || info.boot_pass_mask != 0xfu || !info.timer_ready || info.timer_hz < 23000000u || info.timer_hz > 25000000u) {
    fprintf(stderr, "FAIL: unexpected RGA2/RKTIMER init state\n");
    return 3;
  }

  const uint32_t W = 256u, H = 256u;
  const size_t surfBytes = W * H * 4u;
  uint32_t *src0 = (uint32_t *)malloc(surfBytes * 2u);
  uint32_t *out  = (uint32_t *)malloc(surfBytes);
  if (!src0 || !out) return 4;

  // 2. Verify Solid Fill, 0/90/180/270 Orthogonal Rotation, and Porter-Duff SRC_OVER
  printf("[2/6] RGA2 Hardware Fill, Orthogonal Rotation (0/90/180/270) & SRC_OVER Alpha Blend:\n");
  {
    FireflyRga2OpReq fop;
    memset(&fop, 0, sizeof(fop));
    fop.op = FIREFLY_RGA2_OP_FILL; fop.width = W; fop.height = H; fop.fill_color = 0xffdecaf0u;
    if (ioctl(fd, FIREFLY_RGA2_IOC_OP, &fop) != 0 || pread(fd, out, surfBytes, 0) != (ssize_t)surfBytes) return 5;
    for (uint32_t i = 0; i < W * H; ++i) if (out[i] != 0xffdecaf0u) return 6;
    printf("  RECTANGLE_FILL 256x256: %u us (%u ticks @ 24MHz = %.2f us) | mism=0\n",
           fop.elapsed_us, fop.timer_ticks_24m, (double)fop.timer_ticks_24m / 24.0);
  }

  for (uint32_t y = 0; y < H; ++y)
    for (uint32_t x = 0; x < W; ++x)
      src0[y * W + x] = 0xff000000u | (y << 8) | x;
  if (write(fd, src0, surfBytes) != (ssize_t)surfBytes) return 7;

  const uint32_t rots[4] = { 0u, 90u, 180u, 270u };
  for (int r = 0; r < 4; ++r) {
    FireflyRga2OpReq rop;
    memset(&rop, 0, sizeof(rop));
    rop.op = FIREFLY_RGA2_OP_BLIT_ROT; rop.width = W; rop.height = H; rop.rotate_deg = rots[r];
    if (ioctl(fd, FIREFLY_RGA2_IOC_OP, &rop) != 0 || pread(fd, out, surfBytes, 0) != (ssize_t)surfBytes) return 8;
    uint32_t mism = 0u;
    for (uint32_t sy = 0; sy < H; ++sy) {
      for (uint32_t sx = 0; sx < W; ++sx) {
        uint32_t dx = sx, dy = sy;
        if (rots[r] == 90u)       { dx = W - 1u - sy; dy = sx; }
        else if (rots[r] == 180u) { dx = W - 1u - sx; dy = H - 1u - sy; }
        else if (rots[r] == 270u) { dx = sy; dy = H - 1u - sx; }
        if (out[dy * W + dx] != src0[sy * W + sx]) ++mism;
      }
    }
    printf("  ROTATE_%3u 256x256: %u us (%.2f us @ 24MHz) | mism=%u\n", rots[r], rop.elapsed_us, (double)rop.timer_ticks_24m / 24.0, mism);
    if (mism != 0u) return 9;
  }

  // Premultiplied SRC_OVER test
  uint32_t *src1 = src0 + W * H;
  for (uint32_t i = 0; i < W * H; ++i) {
    src0[i] = 0x80204060u; // A=128, B=32, G=64, R=96 premultiplied
    src1[i] = 0xffa08020u; // A=255, B=160, G=128, R=32 opaque
  }
  if (write(fd, src0, surfBytes * 2u) != (ssize_t)(surfBytes * 2u)) return 10;
  {
    FireflyRga2OpReq bop;
    memset(&bop, 0, sizeof(bop));
    bop.op = FIREFLY_RGA2_OP_BLEND; bop.width = W; bop.height = H;
    if (ioctl(fd, FIREFLY_RGA2_IOC_OP, &bop) != 0 || pread(fd, out, surfBytes, 0) != (ssize_t)surfBytes) return 11;
    // Expected: Sa_hw=129, inv=127 -> R=96+(32*127>>8)=111, G=64+(128*127>>8)=127, B=32+(160*127>>8)=111, A>=254
    uint32_t p = out[0];
    int r0 = (int)(p & 0xff), g0 = (int)((p >> 8) & 0xff), b0 = (int)((p >> 16) & 0xff), a0 = (int)((p >> 24) & 0xff);
    printf("  PORTER_DUFF_SRC_OVER 256x256: %u us (%.2f us @ 24MHz) | out_rgba=(%d,%d,%d,%d)\n",
           bop.elapsed_us, (double)bop.timer_ticks_24m / 24.0, r0, g0, b0, a0);
    if (abs(r0 - 111) > 2 || abs(g0 - 127) > 2 || abs(b0 - 111) > 2 || a0 < 253) return 12;
  }

  // 3. 3-Stage Pure Silicon Pipeline: VEPU121 (JPEG Enc) -> VDPU720 (JPEG Dec NV12) -> RGA2 (NV12->BGRA CSC)
  printf("[3/6] 3-Stage Pure Silicon Multimedia Pipeline (VEPU121 -> VDPU720 -> RGA2):\n");
  int vpu_fd   = open("/dev/rkvpu", O_RDWR);
  int jpegd_fd = open("/dev/rkjpegd", O_RDWR);
  if (vpu_fd >= 0 && jpegd_fd >= 0) {
    struct FireflyVpuSampleReq sreq = { 0u, 90u, 0u, 0u };
    if (ioctl(vpu_fd, FIREFLY_VPU_IOC_SAMPLE, &sreq) != 0) return 13;
    uint8_t *jpg = (uint8_t *)malloc(65536);
    uint8_t *nv12 = (uint8_t *)malloc(W * H * 2);
    uint8_t *refBgra = (uint8_t *)malloc(surfBytes);
    if (pread(vpu_fd, jpg, sreq.jpeg_bytes, 0) != (ssize_t)sreq.jpeg_bytes) return 14;
    if (decode_jfif_bgra(jpg, sreq.jpeg_bytes, refBgra, W, H) != 0) return 15;

    if (write(jpegd_fd, jpg, sreq.jpeg_bytes) != (ssize_t)sreq.jpeg_bytes) return 16;
    struct FireflyJpegdDecodeReq dreq;
    memset(&dreq, 0, sizeof(dreq));
    dreq.in_jpeg_bytes = sreq.jpeg_bytes;
    if (ioctl(jpegd_fd, FIREFLY_JPEGD_IOC_DECODE, &dreq) != 0) return 17;
    if (pread(jpegd_fd, nv12, dreq.out_nv12_bytes, 0) != (ssize_t)dreq.out_nv12_bytes) return 18;

    if (write(fd, nv12, dreq.out_nv12_bytes) != (ssize_t)dreq.out_nv12_bytes) return 19;
    FireflyRga2OpReq cop;
    memset(&cop, 0, sizeof(cop));
    cop.op = FIREFLY_RGA2_OP_NV12_CSC; cop.width = W; cop.height = H; cop.csc_full_range = 1u;
    if (ioctl(fd, FIREFLY_RGA2_IOC_OP, &cop) != 0 || pread(fd, out, surfBytes, 0) != (ssize_t)surfBytes) return 20;

    double mse = 0.0;
    const uint8_t *hwBgra = (const uint8_t *)out;
    for (size_t p = 0; p < W * H; ++p) {
      for (int c = 0; c < 3; ++c) {
        double d = (double)hwBgra[p * 4 + c] - (double)refBgra[p * 4 + c];
        mse += d * d;
      }
    }
    mse /= (double)(W * H * 3u);
    double psnr = (mse > 0.0) ? (10.0 * log10((255.0 * 255.0) / mse)) : 99.0;
    printf("  VEPU121 (%u B JFIF) -> VDPU720 (%u us NV12) -> RGA2 (%.2f us BGRA CSC) | PSNR_vs_ImageIO=%.2f dB\n",
           sreq.jpeg_bytes, dreq.elapsed_us, (double)cop.timer_ticks_24m / 24.0, psnr);
    free(jpg); free(nv12); free(refBgra);
    close(vpu_fd); close(jpegd_fd);
    if (psnr < 35.0) return 21;
  }

  // 4. Master-Mode Command Queue Throughput (FILL, BLIT, BLEND, NV12_CSC)
  printf("[4/6] RGA2 Master Command-Queue Throughput (%u chained hardware tasks/doorbell):\n", iters);
  const char *opNames[4] = { "RECT_FILL  ", "BITBLT_COPY", "SRC_OVER   ", "NV12_TO_RGB" };
  for (uint32_t op = 0; op < 4u; ++op) {
    FireflyRga2BenchReq br;
    memset(&br, 0, sizeof(br));
    br.op = op; br.width = W; br.height = H; br.iterations = iters;
    if (ioctl(fd, FIREFLY_RGA2_IOC_BENCH, &br) != 0 || br.errors != 0u) return 22;
    double exactUs = (double)br.timer_ticks_24m / 24.0;
    double mpix = (double)br.total_pixels / exactUs;
    double gbs  = ((double)br.total_bytes / (exactUs * 1e-6)) / 1e9;
    printf("  %s: %7.1f MPix/s (%6.2f GB/s) | %u frames in %.2f ms (24MHz timer)\n",
           opNames[op], mpix, gbs, br.iterations, exactUs / 1000.0);
  }

  // 5. 3-Core Heterogeneous RGA Cluster (RGA3_core0 + RGA3_core1 + RGA2_core0 simultaneous!)
  printf("[5/6] 3-Core Heterogeneous RGA Cluster (RGA3 x2 + RGA2 x1 Simultaneous):\n");
  int rga3_fd = open("/dev/rkrga", O_RDWR);
  if (rga3_fd >= 0) {
    struct Rga3ThreadCtx tctx;
    tctx.fd = rga3_fd; tctx.iters = iters; tctx.rc = -1;
    pthread_t th;
    FireflyRga2BenchReq b2;
    memset(&b2, 0, sizeof(b2));
    b2.op = FIREFLY_RGA2_OP_BLIT_ROT; b2.width = W; b2.height = H; b2.iterations = iters;
    uint64_t wall0 = host_now_us();
    pthread_create(&th, NULL, rga3_worker, &tctx);
    int rc2 = ioctl(fd, FIREFLY_RGA2_IOC_BENCH, &b2);
    pthread_join(th, NULL);
    uint64_t wallUs = host_now_us() - wall0;
    close(rga3_fd);
    if (tctx.rc != 0 || rc2 != 0 || tctx.req.mismatches != 0u || b2.errors != 0u) return 23;
    uint64_t totPix = tctx.req.total_pixels + b2.total_pixels;
    uint64_t totBytes = tctx.req.total_bytes + b2.total_bytes;
    double combMpix = (double)totPix / (double)wallUs;
    double combGbs  = ((double)totBytes / ((double)wallUs * 1e-6)) / 1e9;
    printf("  3-Core RGA (2x RGA3 + 1x RGA2, %u frames total): %.1f MPix/s (%.2f GB/s) in %.2f ms | mism=0\n",
           iters * 3u, combMpix, combGbs, (double)wallUs / 1000.0);
  }

  printf("[6/6] ALL_FIREFLY_RGA2_RKTIMER_PIPELINE_CHECKS_PASSED\n");
  free(src0); free(out);
  close(fd);
  return 0;
}

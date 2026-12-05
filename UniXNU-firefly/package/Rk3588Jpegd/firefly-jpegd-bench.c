// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-jpegd-bench: RK3588S VDPU720 Hardware JPEG Decoder + Silicon-to-Silicon (VEPU121 -> VDPU720) Verification Suite

#include "Rk3588Jpegd.h"
#include "../Rk3588Vpu/Rk3588Vpu.h"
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

static void sample_expected_rgb(unsigned core, uint32_t x, uint32_t y, uint8_t *r, uint8_t *g, uint8_t *b) {
  uint32_t cx = (x + core * 24u) & 0xffu;
  uint32_t cy = (y + core * 16u) & 0xffu;
  uint32_t rv = 32u + ((cx * 176u) >> 8);
  uint32_t gv = 32u + ((cy * 176u) >> 8);
  uint32_t bv = 40u + (((255u - cx + cy) * 88u) >> 8);
  if (x >= 128u && y < 128u) rv = (rv + 180u) >> 1;
  if (x < 128u && y >= 128u) gv = (gv + 180u) >> 1;
  if (x >= 128u && y >= 128u) bv = (bv + 196u) >> 1;
  *r = (uint8_t)(rv > 255u ? 255u : rv);
  *g = (uint8_t)(gv > 255u ? 255u : gv);
  *b = (uint8_t)(bv > 255u ? 255u : bv);
}

static uint8_t clamp_u8(int v) {
  if (v < 0) return 0u;
  if (v > 255) return 255u;
  return (uint8_t)v;
}

static void nv12_to_rgb_jfif(uint8_t y, uint8_t cb, uint8_t cr, uint8_t *r, uint8_t *g, uint8_t *b) {
  int c_cb = (int)cb - 128;
  int c_cr = (int)cr - 128;
  int rv = (int)y + ((359 * c_cr + 128) >> 8);
  int gv = (int)y - ((88 * c_cb + 183 * c_cr + 128) >> 8);
  int bv = (int)y + ((454 * c_cb + 128) >> 8);
  *r = clamp_u8(rv);
  *g = clamp_u8(gv);
  *b = clamp_u8(bv);
}

static int apple_decode_rgba(const uint8_t *jpg, size_t jpg_len, uint8_t *out_rgba) {
  CFDataRef cf = CFDataCreate(NULL, jpg, (CFIndex)jpg_len);
  if (!cf) return -1;
  CGImageSourceRef src = CGImageSourceCreateWithData(cf, NULL);
  CFRelease(cf);
  if (!src) return -2;
  CGImageRef img = CGImageSourceCreateImageAtIndex(src, 0, NULL);
  CFRelease(src);
  if (!img) return -3;
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      out_rgba, 256, 256, 8, 256 * 4, cs,
      (uint32_t)kCGImageAlphaNoneSkipLast | (uint32_t)kCGBitmapByteOrder32Big);
  CGColorSpaceRelease(cs);
  if (!ctx) { CGImageRelease(img); return -4; }
  CGContextDrawImage(ctx, CGRectMake(0, 0, 256, 256), img);
  CGContextRelease(ctx);
  CGImageRelease(img);
  return 0;
}

int main(int argc, char **argv) {
  uint32_t iters = (argc > 1) ? (uint32_t)strtoul(argv[1], NULL, 0) : 512u;
  if (iters == 0u) iters = 512u;

  int fd_dec = open("/dev/rkjpegd", O_RDWR);
  if (fd_dec < 0) { perror("open /dev/rkjpegd"); return 1; }
  int fd_enc = open("/dev/rkvpu", O_RDONLY);
  if (fd_enc < 0) { perror("open /dev/rkvpu"); close(fd_dec); return 2; }

  struct FireflyJpegdInfo info;
  memset(&info, 0, sizeof(info));
  if (ioctl(fd_dec, FIREFLY_JPEGD_IOC_INFO, &info) != 0 || info.magic != FIREFLY_JPEGD_MAGIC) {
    fprintf(stderr, "FAIL: FIREFLY_JPEGD_IOC_INFO failed\n");
    return 3;
  }
  printf("=== Firefly RK3588S macOS Sequoia VDPU720 Hardware JPEG Decoder Suite ===\n");
  printf("VDPU720_HW_OK ready=%u ver=0x%08x clk=%uMHz mmu=0x%x boot_pass=%u\n",
         info.ready, info.hw_version, info.aclk_mhz, info.mmu_status, info.boot_pass);
  if (info.ready != 1u || info.boot_pass != 1u) {
    fprintf(stderr, "FAIL: VDPU720 self-test not ready\n");
    return 4;
  }

  struct FireflyVpuInfo vinfo;
  memset(&vinfo, 0, sizeof(vinfo));
  if (ioctl(fd_enc, FIREFLY_VPU_IOC_INFO, &vinfo) != 0 || vinfo.ready_mask != 0xfu) {
    fprintf(stderr, "FAIL: VEPU121 encoder cluster not ready\n");
    return 5;
  }

  uint8_t *jpg_buf   = (uint8_t *)calloc(1, 65536);
  uint8_t *nv12_buf  = (uint8_t *)calloc(1, 256 * 256 * 3 / 2);
  uint8_t *apple_rgb = (uint8_t *)calloc(256 * 256, 4);

  for (unsigned c = 0; c < 4u; ++c) {
    struct FireflyVpuSampleReq sreq;
    memset(&sreq, 0, sizeof(sreq));
    sreq.core_index = c;
    sreq.quality = 90u;
    if (ioctl(fd_enc, FIREFLY_VPU_IOC_SAMPLE, &sreq) != 0 || sreq.jpeg_bytes == 0u) {
      fprintf(stderr, "FAIL: VEPU121 sample failed on core %u\n", c);
      return 6;
    }
    if (pread(fd_enc, jpg_buf, sreq.jpeg_bytes, 0) != (ssize_t)sreq.jpeg_bytes) return 7;
    if (pwrite(fd_dec, jpg_buf, sreq.jpeg_bytes, 0) != (ssize_t)sreq.jpeg_bytes) return 8;

    struct FireflyJpegdDecodeReq dreq;
    memset(&dreq, 0, sizeof(dreq));
    dreq.in_jpeg_bytes = sreq.jpeg_bytes;
    if (ioctl(fd_dec, FIREFLY_JPEGD_IOC_DECODE, &dreq) != 0 || dreq.out_nv12_bytes != 98304u) {
      fprintf(stderr, "FAIL: VDPU720 hardware decode failed on core%u stream (irq=0x%x)\n", c, dreq.irq_status);
      return 9;
    }
    if (pread(fd_dec, nv12_buf, dreq.out_nv12_bytes, 0) != (ssize_t)dreq.out_nv12_bytes) return 10;
    if (apple_decode_rgba(jpg_buf, sreq.jpeg_bytes, apple_rgb) != 0) return 11;

    double sq_gt = 0.0, sq_apple = 0.0;
    const uint8_t *y_plane  = nv12_buf;
    const uint8_t *uv_plane = nv12_buf + 256 * 256;
    for (uint32_t y = 0; y < 256u; ++y) {
      for (uint32_t x = 0; x < 256u; ++x) {
        uint8_t yv = y_plane[y * 256u + x];
        uint8_t cb = uv_plane[(y >> 1) * 256u + (x & ~1u) + 0u];
        uint8_t cr = uv_plane[(y >> 1) * 256u + (x & ~1u) + 1u];
        uint8_t hr, hg, hb, er, eg, eb;
        nv12_to_rgb_jfif(yv, cb, cr, &hr, &hg, &hb);
        sample_expected_rgb(c, x, y, &er, &eg, &eb);
        const uint8_t *ap = &apple_rgb[(y * 256u + x) * 4u];
        double dr1 = (double)hr - (double)er, dg1 = (double)hg - (double)eg, db1 = (double)hb - (double)eb;
        double dr2 = (double)hr - (double)ap[0], dg2 = (double)hg - (double)ap[1], db2 = (double)hb - (double)ap[2];
        sq_gt    += dr1 * dr1 + dg1 * dg1 + db1 * db1;
        sq_apple += dr2 * dr2 + dg2 * dg2 + db2 * db2;
      }
    }
    double psnr_gt    = 10.0 * log10((255.0 * 255.0) / (sq_gt / (256.0 * 256.0 * 3.0)));
    double psnr_apple = 10.0 * log10((255.0 * 255.0) / (sq_apple / (256.0 * 256.0 * 3.0)));
    printf("VEPU121[c%u] -> VDPU720 Silicon Round-Trip: %u B -> %ux%u NV12 in %u us (irq=0x%x axi_rd=%u axi_wr=%u cyc=%u) PSNR_GT=%.2f dB PSNR_vs_ImageIO=%.2f dB\n",
           c, sreq.jpeg_bytes, dreq.out_width, dreq.out_height, dreq.elapsed_us, dreq.irq_status,
           dreq.axi_rd_bytes, dreq.axi_wr_bytes, dreq.hw_cycles, psnr_gt, psnr_apple);
    if (psnr_gt < 35.0 || psnr_apple < 38.0) {
      fprintf(stderr, "FAIL: PSNR below threshold\n");
      return 12;
    }
  }

  struct FireflyJpegdBenchReq breq;
  memset(&breq, 0, sizeof(breq));
  breq.iterations = iters;
  if (ioctl(fd_dec, FIREFLY_JPEGD_IOC_BENCH, &breq) != 0 || breq.errors != 0u) {
    fprintf(stderr, "FAIL: VDPU720 benchmark failed (errors=%u)\n", breq.errors);
    return 13;
  }
  double fps  = ((double)breq.total_frames * 1e6) / (double)breq.elapsed_us;
  double mpix = (double)breq.total_pixels / (double)breq.elapsed_us;
  double axi_mbs = ((double)(breq.total_axi_rd + breq.total_axi_wr) / (1024.0 * 1024.0)) / ((double)breq.elapsed_us / 1e6);
  printf("VDPU720_BENCH_OK frames=%llu res=%ux%u elapsed_us=%u fps=%.1f mpix_s=%.1f axi_bw_mbs=%.1f errors=%u\n",
         (unsigned long long)breq.total_frames, breq.width, breq.height, breq.elapsed_us, fps, mpix, axi_mbs, breq.errors);
  printf("ALL_FIREFLY_JPEGD_VDPU720_CHECKS_PASSED\n");

  free(apple_rgb);
  free(nv12_buf);
  free(jpg_buf);
  close(fd_enc);
  close(fd_dec);
  return 0;
}

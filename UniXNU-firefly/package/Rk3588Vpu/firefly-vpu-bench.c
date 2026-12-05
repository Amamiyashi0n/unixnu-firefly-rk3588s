// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-vpu-bench: End-to-end RK3588S 4-Core VEPU121 Hardware JPEG Encoder + Apple ImageIO/CoreGraphics Decode & PSNR Suite

#include "Rk3588Vpu.h"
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

static int decode_and_check_psnr(unsigned core, const uint8_t *jpg, size_t jpg_len, double *out_psnr) {
  if (jpg_len < 640 || jpg[0] != 0xff || jpg[1] != 0xd8 || jpg[jpg_len - 2] != 0xff || jpg[jpg_len - 1] != 0xd9) {
    fprintf(stderr, "FAIL: core%u invalid JFIF SOI/EOI markers (len=%zu)\n", core, jpg_len);
    return -1;
  }

  CFDataRef cf_data = CFDataCreate(NULL, jpg, (CFIndex)jpg_len);
  if (!cf_data) return -2;

  CGImageSourceRef src = CGImageSourceCreateWithData(cf_data, NULL);
  CFRelease(cf_data);
  if (!src) {
    fprintf(stderr, "FAIL: core%u CGImageSourceCreateWithData returned NULL\n", core);
    return -3;
  }

  CGImageRef img = CGImageSourceCreateImageAtIndex(src, 0, NULL);
  CFRelease(src);
  if (!img) {
    fprintf(stderr, "FAIL: core%u CGImageSourceCreateImageAtIndex failed to decode hardware JPEG\n", core);
    return -4;
  }

  size_t w = CGImageGetWidth(img);
  size_t h = CGImageGetHeight(img);
  if (w != 256 || h != 256) {
    fprintf(stderr, "FAIL: core%u unexpected decoded size %zux%zu\n", core, w, h);
    CGImageRelease(img);
    return -5;
  }

  uint8_t *rgba = (uint8_t *)calloc(256 * 256, 4);
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      rgba, 256, 256, 8, 256 * 4, cs,
      (uint32_t)kCGImageAlphaNoneSkipLast | (uint32_t)kCGBitmapByteOrder32Big);
  CGColorSpaceRelease(cs);
  if (!ctx) {
    free(rgba);
    CGImageRelease(img);
    return -6;
  }

  CGContextDrawImage(ctx, CGRectMake(0, 0, 256, 256), img);
  CGContextRelease(ctx);
  CGImageRelease(img);

  double sum_sq = 0.0;
  for (uint32_t y = 0; y < 256; ++y) {
    for (uint32_t x = 0; x < 256; ++x) {
      uint8_t er = 0, eg = 0, eb = 0;
      sample_expected_rgb(core, x, y, &er, &eg, &eb);
      const uint8_t *p = &rgba[(y * 256 + x) * 4];
      double dr = (double)p[0] - (double)er;
      double dg = (double)p[1] - (double)eg;
      double db = (double)p[2] - (double)eb;
      sum_sq += (dr * dr + dg * dg + db * db);
    }
  }
  free(rgba);

  double mse = sum_sq / (256.0 * 256.0 * 3.0);
  *out_psnr = (mse <= 1e-9) ? 99.0 : (10.0 * log10((255.0 * 255.0) / mse));
  return (*out_psnr >= 32.0) ? 0 : -7;
}

int main(int argc, char **argv) {
  uint32_t iters = (argc > 1) ? (uint32_t)strtoul(argv[1], NULL, 0) : 256u;
  if (iters == 0u) iters = 256u;

  int fd = open("/dev/rkvpu", O_RDONLY);
  if (fd < 0) {
    perror("open /dev/rkvpu");
    return 1;
  }

  struct FireflyVpuInfo info;
  memset(&info, 0, sizeof(info));
  if (ioctl(fd, FIREFLY_VPU_IOC_INFO, &info) != 0 || info.magic != FIREFLY_VPU_MAGIC) {
    fprintf(stderr, "FAIL: FIREFLY_VPU_IOC_INFO failed\n");
    close(fd);
    return 2;
  }

  printf("VEPU121 info: ready=0x%x vpu121=%u aclk=%uMHz mmu=[0x%x,0x%x,0x%x,0x%x,0x%x] boot_pass=0x%x boot_jpg=[%u,%u,%u,%u]B\n",
         info.ready_mask, info.vpu121_ready, info.aclk_mhz,
         info.mmu_status[0], info.mmu_status[1], info.mmu_status[2], info.mmu_status[3], info.mmu_status[4],
         info.boot_pass_mask,
         info.boot_jpeg_bytes[0], info.boot_jpeg_bytes[1], info.boot_jpeg_bytes[2], info.boot_jpeg_bytes[3]);

  if (info.ready_mask != 0xfu || info.boot_pass_mask != 0xfu) {
    fprintf(stderr, "FAIL: expected all 4 VEPU121 cores ready (0xf)\n");
    close(fd);
    return 3;
  }

  uint8_t jpg_buf[65536];
  for (unsigned c = 0; c < 4u; ++c) {
    struct FireflyVpuSampleReq sreq;
    memset(&sreq, 0, sizeof(sreq));
    sreq.core_index = c;
    sreq.quality = 90u;
    if (ioctl(fd, FIREFLY_VPU_IOC_SAMPLE, &sreq) != 0 || sreq.jpeg_bytes == 0u || sreq.jpeg_bytes > sizeof(jpg_buf)) {
      fprintf(stderr, "FAIL: FIREFLY_VPU_IOC_SAMPLE failed on core%u (st=0x%x len=%u)\n", c, sreq.status, sreq.jpeg_bytes);
      close(fd);
      return 4;
    }
    ssize_t rd = pread(fd, jpg_buf, sreq.jpeg_bytes, 0);
    if (rd != (ssize_t)sreq.jpeg_bytes) {
      fprintf(stderr, "FAIL: pread(/dev/rkvpu) got %zd expected %u\n", rd, sreq.jpeg_bytes);
      close(fd);
      return 5;
    }
    double psnr = 0.0;
    int rc = decode_and_check_psnr(c, jpg_buf, sreq.jpeg_bytes, &psnr);
    printf("Core %u ImageIO/CoreGraphics decode: len=%u B status=0x%x PSNR=%.2f dB (%s)\n",
           c, sreq.jpeg_bytes, sreq.status, psnr, (rc == 0) ? "PASS" : "FAIL");
    if (rc != 0) {
      close(fd);
      return 6;
    }
    if (c == 0u) {
      int out_fd = open("/private/var/tmp/firefly-vepu-c0.jpg", O_CREAT | O_TRUNC | O_WRONLY, 0644);
      if (out_fd >= 0) {
        (void)write(out_fd, jpg_buf, sreq.jpeg_bytes);
        close(out_fd);
      }
    }
  }

  struct FireflyVpuBenchReq b1, b4;
  memset(&b1, 0, sizeof(b1));
  b1.core_mask = 0x1u;
  b1.iterations = iters;
  b1.quality = 90u;
  if (ioctl(fd, FIREFLY_VPU_IOC_BENCH, &b1) != 0 || b1.errors != 0u) {
    fprintf(stderr, "FAIL: 1-core bench failed (errors=%u)\n", b1.errors);
    close(fd);
    return 7;
  }

  memset(&b4, 0, sizeof(b4));
  b4.core_mask = 0xfu;
  b4.iterations = iters;
  b4.quality = 90u;
  if (ioctl(fd, FIREFLY_VPU_IOC_BENCH, &b4) != 0 || b4.errors != 0u) {
    fprintf(stderr, "FAIL: 4-core parallel bench failed (errors=%u)\n", b4.errors);
    close(fd);
    return 8;
  }

  double fps1  = ((double)b1.total_frames * 1e6) / (double)b1.elapsed_us;
  double mpix1 = (double)b1.total_pixels / (double)b1.elapsed_us;
  double fps4  = ((double)b4.total_frames * 1e6) / (double)b4.elapsed_us;
  double mpix4 = (double)b4.total_pixels / (double)b4.elapsed_us;
  double scale = fps4 / (fps1 > 0.0 ? fps1 : 1.0);

  printf("1-Core VEPU121 (%u frames): %.1f FPS (%.1f MPix/s, %u us, errors=%u)\n",
         iters, fps1, mpix1, b1.elapsed_us, b1.errors);
  printf("4-Core Parallel VEPU121 (%u frames total): %.1f FPS (%.1f MPix/s, %.2fx scaling, %u us, errors=%u)\n",
         (unsigned)b4.total_frames, fps4, mpix4, scale, b4.elapsed_us, b4.errors);
  printf("ALL_FIREFLY_VEPU121_QUAD_CHECKS_PASSED\n");
  close(fd);
  return 0;
}

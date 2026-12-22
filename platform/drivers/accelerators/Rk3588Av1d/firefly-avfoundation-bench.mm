// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-avfoundation-bench.mm: Non-Root UID 501 System-Wide Hardware Video Codec Bundle
//                                (libFireflyVideoToolbox.dylib + FireflyVideoCodec.bundle),
//                                Stock AVFoundation (AVURLAsset / AVAssetReader / AVAssetWriter)
//                                4K & 10-Bit HDR10 (.mp4 / .mov) Hardware Encode/Decode/Transcode,
//                                Zero-Link Pure Client Injection & Zero-Copy 'x420' Mali-G610 Suite
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <ImageIO/ImageIO.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#import <VideoToolbox/VideoToolbox.h>
#import <IOKit/IOKitLib.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <math.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/ucontext.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "FireflyVideoCodecPlugin.h"
#include "Rk3588Av1dStreams.inc"
#include "../Rk3588Vdec/Rk3588VdecHdr10Streams.inc"

extern char **environ;

extern "C" {
Boolean  VTAreVideoDecodersRunningInProcess(void);
OSStatus VTCopyVideoDecoderList(CFDictionaryRef options, CFArrayRef *listOfVideoDecodersOut);
extern const CFStringRef kVTVideoDecoderList_DecoderID;
extern const CFStringRef kVTVideoEncoderListOption_RevealHardwareAcceleratedEncoders;
void sys_dcache_flush(void *start, size_t length);
int firefly_hevc_ref_decode_gop_p010(const uint8_t *bs, size_t bs_len, uint32_t num_frames, uint32_t exp_w, uint32_t exp_h, uint16_t *out_p010_seq);
int firefly_dav1d_decode_ivf_p010(const uint8_t *ivf, size_t ivf_len, uint32_t exp_w, uint32_t exp_h, uint16_t *out_p010, int max_frames);
}

@interface FireflyMaliPluginAlloc : NSObject
- (id)initWithAcceleratorPort:(unsigned)port;
@end

static volatile const char *gAvfStep = "init";

static void avfFaultHandler(int sig, siginfo_t *si, void *uap) {
  ucontext_t *uc = (ucontext_t *)uap;
  uint64_t pc = uc && uc->uc_mcontext ? (uint64_t)__darwin_arm_thread_state64_get_pc(uc->uc_mcontext->__ss) : 0ULL;
  uint64_t lr = uc && uc->uc_mcontext ? (uint64_t)__darwin_arm_thread_state64_get_lr(uc->uc_mcontext->__ss) : 0ULL;
  uint64_t far = si ? (uint64_t)(uintptr_t)si->si_addr : 0ULL;
  uint64_t base = (uint64_t)(uintptr_t)_dyld_get_image_header(0);
  char buf[256];
  int n = snprintf(buf, sizeof(buf), "\n[FIREFLY_AVF_FAULT] sig=%d step=%s pc=0x%llx(off=0x%llx) lr=0x%llx far=0x%llx\n",
                   sig, gAvfStep ? (const char *)gAvfStep : "?",
                   (unsigned long long)pc, (unsigned long long)(pc - base),
                   (unsigned long long)lr, (unsigned long long)far);
  if (n > 0) (void)write(2, buf, (size_t)n);
  _exit(128 + sig);
}

static void installAvfFaultHandler(void) {
  struct sigaction sa = {};
  sa.sa_sigaction = avfFaultHandler;
  sa.sa_flags = SA_SIGINFO;
  sigaction(SIGSEGV, &sa, nullptr);
  sigaction(SIGBUS,  &sa, nullptr);
  sigaction(SIGILL,  &sa, nullptr);
  sigaction(SIGABRT, &sa, nullptr);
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

static size_t splitAnnexBNalus(const uint8_t *bs, size_t len, const uint8_t **nalPtrs, size_t *nalLens, size_t maxNals) {
  size_t count = 0, i = 0;
  while (i + 3 < len && count < maxNals) {
    size_t scLen = 0;
    if (bs[i] == 0 && bs[i + 1] == 0 && bs[i + 2] == 1) scLen = 3;
    else if (i + 4 <= len && bs[i] == 0 && bs[i + 1] == 0 && bs[i + 2] == 0 && bs[i + 3] == 1) scLen = 4;
    if (scLen == 0) { ++i; continue; }
    size_t start = i + scLen, j = start;
    while (j + 3 <= len) {
      if (bs[j] == 0 && bs[j + 1] == 0 && (bs[j + 2] == 1 || (j + 3 < len && bs[j + 2] == 0 && bs[j + 3] == 1))) break;
      ++j;
    }
    if (j + 3 > len) j = len;
    if (j > start) { nalPtrs[count] = bs + start; nalLens[count] = j - start; ++count; }
    i = j;
  }
  return count;
}

static size_t splitHevcAccessUnits(const uint8_t *bs, size_t len, const uint8_t **auPtrs, size_t *auLens, size_t maxAu) {
  const uint8_t *nalPtrs[64]; size_t nalLens[64];
  const size_t n = splitAnnexBNalus(bs, len, nalPtrs, nalLens, 64u);
  size_t auCnt = 0; const uint8_t *curStart = nullptr;
  for (size_t i = 0; i < n && auCnt < maxAu; ++i) {
    const uint8_t *sc = nalPtrs[i] - ((nalPtrs[i] >= bs + 4 && nalPtrs[i][-4] == 0) ? 4 : 3);
    if (!curStart) curStart = sc;
    uint8_t nt = (nalPtrs[i][0] >> 1) & 0x3fu;
    if (nt < 32u) {
      auPtrs[auCnt] = curStart;
      auLens[auCnt] = (size_t)((nalPtrs[i] + nalLens[i]) - curStart);
      ++auCnt;
      curStart = nullptr;
    }
  }
  return auCnt;
}

static void synthMoving4kNv12(uint8_t *nv12, uint32_t w, uint32_t h, uint32_t fidx) {
  uint8_t *yPlane = nv12;
  uint8_t *uvPlane = nv12 + (size_t)w * h;
  const int cx = (int)(w / 4u) + (int)((fidx & 3u) * 80u) + (int)((fidx >> 2) * 36u);
  const int cy = (int)(h / 3u) + (int)((fidx & 3u) * 44u);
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

static CVPixelBufferRef create420vPixelBufferFromNv12(const uint8_t *nv12, uint32_t w, uint32_t h) {
  const size_t yStride = ((size_t)w + 63u) & ~63u;
  const size_t uvW = w / 2u, uvH = h / 2u;
  const size_t uvStride = (uvW * 2u + 63u) & ~63u;
  const size_t yBytes = yStride * h;
  const size_t yAligned = (yBytes + 16383u) & ~16383u;
  const size_t uvBytes = uvStride * uvH;
  const size_t totalBytes = (yAligned + uvBytes + 16383u) & ~16383u;
  NSDictionary *p0 = @{
    (id)kIOSurfacePlaneWidth: @(w), (id)kIOSurfacePlaneHeight: @(h),
    (id)kIOSurfacePlaneBytesPerElement: @1, (id)kIOSurfacePlaneBytesPerRow: @(yStride),
    (id)kIOSurfacePlaneOffset: @0, (id)kIOSurfacePlaneSize: @(yBytes),
  };
  NSDictionary *p1 = @{
    (id)kIOSurfacePlaneWidth: @(uvW), (id)kIOSurfacePlaneHeight: @(uvH),
    (id)kIOSurfacePlaneBytesPerElement: @2, (id)kIOSurfacePlaneBytesPerRow: @(uvStride),
    (id)kIOSurfacePlaneOffset: @(yAligned), (id)kIOSurfacePlaneSize: @(uvBytes),
  };
  NSDictionary *props = @{
    (id)kIOSurfaceWidth: @(w), (id)kIOSurfaceHeight: @(h),
    (id)kIOSurfacePixelFormat: @(0x34323076u),
    (id)kIOSurfaceAllocSize: @(totalBytes),
    (id)kIOSurfacePlaneInfo: @[p0, p1],
  };
  IOSurfaceRef surf = IOSurfaceCreate((__bridge CFDictionaryRef)props);
  if (!surf) return nullptr;
  IOSurfaceLock(surf, 0, nullptr);
  uint8_t *yDst = (uint8_t *)IOSurfaceGetBaseAddressOfPlane(surf, 0);
  uint8_t *uvDst = (uint8_t *)IOSurfaceGetBaseAddressOfPlane(surf, 1);
  const uint8_t *uvSrc = nv12 + (size_t)w * h;
  for (uint32_t r = 0; r < h; ++r) memcpy(yDst + r * yStride, nv12 + (size_t)r * w, w);
  for (uint32_t r = 0; r < uvH; ++r) memcpy(uvDst + r * uvStride, uvSrc + (size_t)r * w, w);
  IOSurfaceUnlock(surf, 0, nullptr);
  CVPixelBufferRef pb = nullptr;
  CVPixelBufferCreateWithIOSurface(kCFAllocatorDefault, surf, nullptr, &pb);
  CFRelease(surf);
  return pb;
}

// Standards-compliant ISO-BMFF (.mp4 / .mov) writer for 4K 10-bit HDR10 ('hvc1' & 'av01' + BT.2020/PQ colr nclx)
static void putBe16(NSMutableData *d, uint16_t v) { uint8_t b[2] = {(uint8_t)(v >> 8), (uint8_t)v}; [d appendBytes:b length:2]; }
static void putBe32(NSMutableData *d, uint32_t v) { uint8_t b[4] = {(uint8_t)(v >> 24), (uint8_t)(v >> 16), (uint8_t)(v >> 8), (uint8_t)v}; [d appendBytes:b length:4]; }
static void putFourCC(NSMutableData *d, const char *fcc) { [d appendBytes:fcc length:4]; }
static void putZeros(NSMutableData *d, size_t n) { NSMutableData *z = [NSMutableData dataWithLength:n]; [d appendData:z]; }
static NSData *makeBox(const char *type, NSData *payload) {
  NSMutableData *b = [NSMutableData dataWithCapacity:8 + payload.length];
  putBe32(b, (uint32_t)(8 + payload.length));
  putFourCC(b, type);
  if (payload) [b appendData:payload];
  return b;
}

static bool writeIsoBmffHdr10Container(
    NSString *outPath, bool isQuickTimeMov, const char *sampleFourCC,
    uint16_t width, uint16_t height,
    const char *cfgBoxFourCC, NSData *cfgPayload,
    NSArray<NSData *> *samples) {
  [[NSFileManager defaultManager] removeItemAtPath:outPath error:nil];
  NSMutableData *ftypP = [NSMutableData data];
  if (isQuickTimeMov) {
    putFourCC(ftypP, "qt  "); putBe32(ftypP, 0x00000200u); putFourCC(ftypP, "qt  ");
  } else {
    putFourCC(ftypP, "mp42"); putBe32(ftypP, 0u);
    putFourCC(ftypP, "mp42"); putFourCC(ftypP, "isom"); putFourCC(ftypP, sampleFourCC);
  }
  NSData *ftyp = makeBox("ftyp", ftypP);

  NSMutableData *mdatP = [NSMutableData data];
  for (NSData *s in samples) [mdatP appendData:s];
  NSData *mdat = makeBox("mdat", mdatP);
  const uint32_t mdatPayloadOffset = (uint32_t)ftyp.length + 8u;

  const uint32_t timescale = 60000u;
  const uint32_t frameDelta = 1000u;
  const uint32_t duration = (uint32_t)samples.count * frameDelta;

  // mvhd
  NSMutableData *mvhdP = [NSMutableData data];
  putBe32(mvhdP, 0u); putBe32(mvhdP, 0u); putBe32(mvhdP, 0u);
  putBe32(mvhdP, timescale); putBe32(mvhdP, duration);
  putBe32(mvhdP, 0x00010000u); putBe16(mvhdP, 0x0100u); putZeros(mvhdP, 10);
  const uint32_t mat[9] = {0x00010000u,0,0, 0,0x00010000u,0, 0,0,0x40000000u};
  for (int i = 0; i < 9; ++i) putBe32(mvhdP, mat[i]);
  putZeros(mvhdP, 24); putBe32(mvhdP, 2u);
  NSData *mvhd = makeBox("mvhd", mvhdP);

  // tkhd (flags = 0x000007 enabled|in_movie|in_preview)
  NSMutableData *tkhdP = [NSMutableData data];
  putBe32(tkhdP, 0x00000007u); putBe32(tkhdP, 0u); putBe32(tkhdP, 0u);
  putBe32(tkhdP, 1u); putBe32(tkhdP, 0u); putBe32(tkhdP, duration);
  putZeros(tkhdP, 8); putBe16(tkhdP, 0u); putBe16(tkhdP, 0u); putBe16(tkhdP, 0u); putBe16(tkhdP, 0u);
  for (int i = 0; i < 9; ++i) putBe32(tkhdP, mat[i]);
  putBe32(tkhdP, (uint32_t)width << 16); putBe32(tkhdP, (uint32_t)height << 16);
  NSData *tkhd = makeBox("tkhd", tkhdP);

  // mdhd + hdlr
  NSMutableData *mdhdP = [NSMutableData data];
  putBe32(mdhdP, 0u); putBe32(mdhdP, 0u); putBe32(mdhdP, 0u);
  putBe32(mdhdP, timescale); putBe32(mdhdP, duration);
  putBe16(mdhdP, 0x55c4u); putBe16(mdhdP, 0u);
  NSData *mdhd = makeBox("mdhd", mdhdP);

  NSMutableData *hdlrP = [NSMutableData data];
  putBe32(hdlrP, 0u); putFourCC(hdlrP, isQuickTimeMov ? "mhlr" : "\0\0\0\0");
  putFourCC(hdlrP, "vide");
  if (isQuickTimeMov) {
    putFourCC(hdlrP, "appl"); putZeros(hdlrP, 8);
    const char *qh = "Core Media Video";
    uint8_t qlen = (uint8_t)strlen(qh);
    [hdlrP appendBytes:&qlen length:1]; [hdlrP appendBytes:qh length:qlen];
  } else {
    putZeros(hdlrP, 12);
    const char *mh = "Core Media Video";
    [hdlrP appendBytes:mh length:strlen(mh) + 1];
  }
  NSData *hdlr = makeBox("hdlr", hdlrP);

  // vmhd + (dhlr for QuickTime .mov) + dinf
  NSMutableData *vmhdP = [NSMutableData data];
  putBe32(vmhdP, 0x00000001u); putZeros(vmhdP, 8);
  NSData *vmhd = makeBox("vmhd", vmhdP);

  NSData *dhlr = nil;
  NSData *dinf = nil;
  if (isQuickTimeMov) {
    NSMutableData *dhP = [NSMutableData data];
    putBe32(dhP, 0u); putFourCC(dhP, "dhlr"); putFourCC(dhP, "alis"); putFourCC(dhP, "appl"); putZeros(dhP, 8);
    const char *dn = "Core Media Data Handler";
    uint8_t dlen = (uint8_t)strlen(dn);
    [dhP appendBytes:&dlen length:1]; [dhP appendBytes:dn length:dlen];
    dhlr = makeBox("hdlr", dhP);
    NSMutableData *alisP = [NSMutableData data]; putBe32(alisP, 0x00000001u);
    NSMutableData *drefP = [NSMutableData data]; putBe32(drefP, 0u); putBe32(drefP, 1u); [drefP appendData:makeBox("alis", alisP)];
    dinf = makeBox("dinf", makeBox("dref", drefP));
  } else {
    NSMutableData *urlP = [NSMutableData data]; putBe32(urlP, 0x00000001u);
    NSMutableData *drefP = [NSMutableData data]; putBe32(drefP, 0u); putBe32(drefP, 1u); [drefP appendData:makeBox("url ", urlP)];
    dinf = makeBox("dinf", makeBox("dref", drefP));
  }

  // colr (BT.2020 = 9, SMPTE ST 2084 PQ = 16, BT.2020 NCL = 9)
  NSMutableData *colrP = [NSMutableData data];
  if (isQuickTimeMov) {
    putFourCC(colrP, "nclc"); putBe16(colrP, 9u); putBe16(colrP, 16u); putBe16(colrP, 9u);
  } else {
    putFourCC(colrP, "nclx"); putBe16(colrP, 9u); putBe16(colrP, 16u); putBe16(colrP, 9u);
    uint8_t fr = 0x00u; [colrP appendBytes:&fr length:1];
  }
  NSData *colr = makeBox("colr", colrP);
  NSData *cfgBox = makeBox(cfgBoxFourCC, cfgPayload);

  // VisualSampleEntry
  NSMutableData *vseP = [NSMutableData data];
  putZeros(vseP, 6); putBe16(vseP, 1u); putZeros(vseP, 16);
  putBe16(vseP, width); putBe16(vseP, height);
  putBe32(vseP, 0x00480000u); putBe32(vseP, 0x00480000u);
  putBe32(vseP, 0u); putBe16(vseP, 1u);
  putZeros(vseP, 32); putBe16(vseP, 0x0018u); putBe16(vseP, 0xffffu);
  [vseP appendData:cfgBox];
  [vseP appendData:colr];
  NSData *vse = makeBox(sampleFourCC, vseP);

  NSMutableData *stsdP = [NSMutableData data];
  putBe32(stsdP, 0u); putBe32(stsdP, 1u); [stsdP appendData:vse];
  NSData *stsd = makeBox("stsd", stsdP);

  NSMutableData *sttsP = [NSMutableData data];
  putBe32(sttsP, 0u); putBe32(sttsP, 1u); putBe32(sttsP, (uint32_t)samples.count); putBe32(sttsP, frameDelta);
  NSData *stts = makeBox("stts", sttsP);

  NSMutableData *stssP = [NSMutableData data];
  putBe32(stssP, 0u);
  uint32_t syncCnt = ((uint32_t)samples.count + 3u) / 4u;
  putBe32(stssP, syncCnt);
  for (uint32_t s = 0; s < (uint32_t)samples.count; s += 4u) putBe32(stssP, s + 1u);
  NSData *stss = makeBox("stss", stssP);

  NSMutableData *stscP = [NSMutableData data];
  putBe32(stscP, 0u); putBe32(stscP, 1u); putBe32(stscP, 1u); putBe32(stscP, (uint32_t)samples.count); putBe32(stscP, 1u);
  NSData *stsc = makeBox("stsc", stscP);

  NSMutableData *stszP = [NSMutableData data];
  putBe32(stszP, 0u); putBe32(stszP, 0u); putBe32(stszP, (uint32_t)samples.count);
  for (NSData *s in samples) putBe32(stszP, (uint32_t)s.length);
  NSData *stsz = makeBox("stsz", stszP);

  NSMutableData *stcoP = [NSMutableData data];
  putBe32(stcoP, 0u); putBe32(stcoP, 1u); putBe32(stcoP, mdatPayloadOffset);
  NSData *stco = makeBox("stco", stcoP);

  NSMutableData *stblP = [NSMutableData data];
  [stblP appendData:stsd]; [stblP appendData:stts]; [stblP appendData:stss];
  [stblP appendData:stsc]; [stblP appendData:stsz]; [stblP appendData:stco];
  NSData *stbl = makeBox("stbl", stblP);

  NSMutableData *minfP = [NSMutableData data];
  [minfP appendData:vmhd]; if (dhlr) [minfP appendData:dhlr]; [minfP appendData:dinf]; [minfP appendData:stbl];
  NSData *minf = makeBox("minf", minfP);

  NSMutableData *mdiaP = [NSMutableData data];
  [mdiaP appendData:mdhd]; [mdiaP appendData:hdlr]; [mdiaP appendData:minf];
  NSData *mdia = makeBox("mdia", mdiaP);

  NSMutableData *trakP = [NSMutableData data];
  [trakP appendData:tkhd]; [trakP appendData:mdia];
  NSData *trak = makeBox("trak", trakP);

  NSMutableData *moovP = [NSMutableData data];
  [moovP appendData:mvhd]; [moovP appendData:trak];
  NSData *moov = makeBox("moov", moovP);

  NSMutableData *fileData = [NSMutableData dataWithCapacity:ftyp.length + mdat.length + moov.length];
  [fileData appendData:ftyp]; [fileData appendData:mdat]; [fileData appendData:moov];
  return [fileData writeToFile:outPath atomically:YES];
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

static id<MTLDevice> acquireMaliMetalDevice(void) {
  gAvfStep = "7.0_MTLCreateSystemDefaultDevice";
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
  return mtlDev;
}

static int runZeroCopyAvfX420MaliPresent(IOSurfaceRef x420Surf4k, const char *pngOutPath) {
  @autoreleasepool {
    if (!x420Surf4k || IOSurfaceGetPixelFormat(x420Surf4k) != 0x78343230u) return -1;
    IOSurfaceSetValue(x420Surf4k, CFSTR("IOSurfaceYCbCrMatrix"), CFSTR("ITU_R_2020"));
    IOSurfaceIncrementUseCount(x420Surf4k);

    id<MTLDevice> mtlDev = acquireMaliMetalDevice();
    if (!mtlDev) { IOSurfaceDecrementUseCount(x420Surf4k); return -2; }
    id<MTLCommandQueue> cmdQ = [mtlDev newCommandQueue];
    if (!cmdQ) { IOSurfaceDecrementUseCount(x420Surf4k); return -3; }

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

    id<MTLLibrary> lib = [mtlDev newLibraryWithSource:msl options:nil error:&err];
    if (!lib) { IOSurfaceDecrementUseCount(x420Surf4k); return -4; }
    MTLRenderPipelineDescriptor *rpd = [[MTLRenderPipelineDescriptor alloc] init];
    rpd.vertexFunction = [lib newFunctionWithName:@"vsMain"];
    rpd.fragmentFunction = [lib newFunctionWithName:@"fsHdr10PqToSdr"];
    rpd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:rpd error:&err];
    if (!pso) { IOSurfaceDecrementUseCount(x420Surf4k); return -5; }

    MTLTextureDescriptor *hdrTd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:(MTLPixelFormat)505u width:3840 height:2160 mipmapped:NO];
    hdrTd.usage = MTLTextureUsageShaderRead;
    hdrTd.storageMode = MTLStorageModeShared;
    id<MTLTexture> hdrTex = [mtlDev newTextureWithDescriptor:hdrTd iosurface:x420Surf4k plane:0];
    if (!hdrTex) { IOSurfaceDecrementUseCount(x420Surf4k); return -6; }

    NSDictionary *outProps = @{
      (id)kIOSurfaceWidth: @1920, (id)kIOSurfaceHeight: @1080,
      (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfaceBytesPerRow: @(1920 * 4),
      (id)kIOSurfaceAllocSize: @(1920 * 1080 * 4), (id)kIOSurfacePixelFormat: @(0x42475241u),
    };
    IOSurfaceRef outSurf = IOSurfaceCreate((__bridge CFDictionaryRef)outProps);
    if (!outSurf) { IOSurfaceDecrementUseCount(x420Surf4k); return -7; }
    IOSurfaceIncrementUseCount(outSurf);
    MTLTextureDescriptor *outTd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:1920 height:1080 mipmapped:NO];
    outTd.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    outTd.storageMode = MTLStorageModeShared;
    id<MTLTexture> outTex = [mtlDev newTextureWithDescriptor:outTd iosurface:outSurf plane:0];
    if (!outTex) { IOSurfaceDecrementUseCount(outSurf); CFRelease(outSurf); IOSurfaceDecrementUseCount(x420Surf4k); return -8; }

    for (unsigned warm = 0; warm < 2; ++warm) {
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
    const double avgMs = totalMs / (double)kFrames;
    const double fps = 1000.0 / avgMs;

    unlink(pngOutPath);
    IOSurfaceLock(outSurf, kIOSurfaceLockReadOnly, nullptr);
    uint32_t *px = (uint32_t *)IOSurfaceGetBaseAddress(outSurf);
    size_t nonZero = 0, totalSamples = 0;
    for (size_t idx = 0; px && idx < 1920u * 1080u; idx += 32u) {
      ++totalSamples;
      if ((px[idx] & 0x00ffffffu) != 0u) ++nonZero;
    }
    uint32_t pLow = px ? px[540 * 1920 + 200] : 0u;
    uint32_t pSun = px ? px[360 * 1920 + 700] : 0u;
    uint32_t pHi  = px ? px[540 * 1920 + 1700] : 0u;
    int pngRc = px ? saveBgraPng(pngOutPath, px, 1920, 1080) : -1;
    IOSurfaceUnlock(outSurf, kIOSurfaceLockReadOnly, nullptr);
    IOSurfaceDecrementUseCount(outSurf); CFRelease(outSurf);
    IOSurfaceDecrementUseCount(x420Surf4k);

    printf("[7/7] Zero-Copy AVAssetReader 4K 'x420' (fmt=505 BT.2020) -> Mali-G610 Metal/PanVK ACES Present: %.1f FPS (%.2f ms/frame, %u frames) valid_px=%zu/%zu px=[0x%08x,0x%08x,0x%08x] png=%s\n",
           fps, avgMs, kFrames, nonZero, totalSamples, pLow, pSun, pHi, pngRc == 0 ? pngOutPath : "ERR");
    return (nonZero * 100u >= totalSamples * 95u && pLow != pHi && pngRc == 0) ? 0 : -9;
  }
}

static bool author4kContainerViaAVAssetWriter(NSString *path, AVFileType fileType, AVVideoCodecType codec,
                                              const uint8_t *seq4k, uint32_t numFrames, unsigned long long *outBytes) {
  [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
  NSError *err = nil;
  AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:[NSURL fileURLWithPath:path] fileType:fileType error:&err];
  if (!writer) return false;
  NSDictionary *settings = @{
    AVVideoCodecKey: codec,
    AVVideoWidthKey: @3840,
    AVVideoHeightKey: @2160,
  };
  AVAssetWriterInput *in = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:settings];
  in.expectsMediaDataInRealTime = NO;
  AVAssetWriterInputPixelBufferAdaptor *adaptor =
      [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:in
                                                                       sourcePixelBufferAttributes:nil];
  if (![writer canAddInput:in]) return false;
  [writer addInput:in];
  if (![writer startWriting]) return false;
  [writer startSessionAtSourceTime:kCMTimeZero];

  const size_t frameBytes = 3840ULL * 2160ULL * 3ULL / 2ULL;
  for (uint32_t f = 0; f < numFrames; ++f) {
    while (!in.readyForMoreMediaData) usleep(1000);
    CVPixelBufferRef pb = create420vPixelBufferFromNv12(seq4k + (size_t)f * frameBytes, 3840u, 2160u);
    if (!pb) return false;
    BOOL ok = [adaptor appendPixelBuffer:pb withPresentationTime:CMTimeMake((int64_t)f, 60)];
    CVPixelBufferRelease(pb);
    if (!ok) return false;
  }
  [in markAsFinished];
  dispatch_semaphore_t sem = dispatch_semaphore_create(0);
  [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(sem); }];
  dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
  if (writer.status != AVAssetWriterStatusCompleted) return false;
  NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
  *outBytes = [attrs fileSize];
  return (*outBytes > 4096ULL);
}

static bool decode4k8BitViaAVAssetReader(NSString *path, const uint8_t *refSeq, uint32_t expFrames, double *outMinPsnr) {
  NSError *err = nil;
  AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
  AVAssetTrack *track = [[asset tracksWithMediaType:AVMediaTypeVideo] firstObject];
  if (!track) return false;
  AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:&err];
  if (!reader) return false;
  AVAssetReaderTrackOutput *out = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track
      outputSettings:@{ (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange) }];
  out.alwaysCopiesSampleData = NO;
  [reader addOutput:out];
  if (![reader startReading]) return false;

  const size_t sz4k = 3840ULL * 2160ULL * 3ULL / 2ULL;
  uint8_t *decNv12 = (uint8_t *)malloc(sz4k);
  if (!decNv12) return false;
  uint32_t cnt = 0;
  double minP = 99.0;
  while (CMSampleBufferRef sb = [out copyNextSampleBuffer]) {
    CVImageBufferRef ib = CMSampleBufferGetImageBuffer(sb);
    if (!ib || !CVPixelBufferGetIOSurface(ib) ||
        CVPixelBufferGetWidth(ib) != 3840 || CVPixelBufferGetHeight(ib) != 2160 ||
        CVPixelBufferGetPixelFormatType(ib) != kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange) {
      CFRelease(sb); free(decNv12); return false;
    }
    if (cnt < expFrames) {
      CVPixelBufferLockBaseAddress(ib, kCVPixelBufferLock_ReadOnly);
      const uint8_t *yP  = (const uint8_t *)CVPixelBufferGetBaseAddressOfPlane(ib, 0);
      const uint8_t *uvP = (const uint8_t *)CVPixelBufferGetBaseAddressOfPlane(ib, 1);
      const size_t yBpr  = CVPixelBufferGetBytesPerRowOfPlane(ib, 0);
      const size_t uvBpr = CVPixelBufferGetBytesPerRowOfPlane(ib, 1);
      for (uint32_t r = 0; r < 2160u; ++r) memcpy(decNv12 + (size_t)r * 3840u, yP + (size_t)r * yBpr, 3840u);
      for (uint32_t r = 0; r < 1080u; ++r) memcpy(decNv12 + 3840ULL * 2160ULL + (size_t)r * 3840u, uvP + (size_t)r * uvBpr, 3840u);
      CVPixelBufferUnlockBaseAddress(ib, kCVPixelBufferLock_ReadOnly);
      double p = calcPsnr8(refSeq + (size_t)cnt * sz4k, decNv12, sz4k);
      if (p < minP) minP = p;
    }
    ++cnt;
    CFRelease(sb);
  }
  free(decNv12);
  *outMinPsnr = minP;
  return (cnt == expFrames && reader.status == AVAssetReaderStatusCompleted);
}

__attribute__((visibility("default"))) int main(void) {
  setvbuf(stdout, nullptr, _IONBF, 0);
  installAvfFaultHandler();

  // Capture pre-main constructor bootstrap state BEFORE any explicit call!
  FireflyVTCodecStats bootSt = {};
  FireflyVideoToolboxGetStats(&bootSt);

  // Enforce non-root desktop UID 501 (unixnu / staff) execution
  if (geteuid() == 0) {
    (void)setgid(20);
    if (setuid(501) != 0) { perror("setuid(501)"); return 2; }
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    setenv("HOME", "/Users/unixnu", 1);
    setenv("TMPDIR", "/tmp", 1);
  }

  @autoreleasepool {
    printf("=== Firefly RK3588S System-Wide Sequoia Codec Bundle & Non-Root UID 501 Stock AVFoundation 4K/HDR10 Suite ===\n");

    // [1/7] Verify non-root UID 501, pre-main auto-bootstrap, bundle files & non-root /dev/rk* access
    const uid_t uid = geteuid();
    const bool devOk = (access("/dev/rkvenc", R_OK | W_OK) == 0 &&
                        access("/dev/rkvdec", R_OK | W_OK) == 0 &&
                        access("/dev/rkav1d", R_OK | W_OK) == 0);
    const bool bundleOk = (access("/Library/Video/Plug-Ins/FireflyVideoCodec.bundle/Contents/MacOS/FireflyVideoCodec", R_OK) == 0 &&
                           access("/Library/Video/Plug-Ins/FireflyVideoCodec.bundle/Contents/Info.plist", R_OK) == 0 &&
                           access("/usr/local/lib/libFireflyVideoToolbox.dylib", R_OK) == 0);
    NSDictionary *encOpts = @{ (__bridge NSString *)kVTVideoEncoderListOption_RevealHardwareAcceleratedEncoders: @YES };
    CFArrayRef encArr = nullptr, decArr = nullptr;
    VTCopyVideoEncoderList((__bridge CFDictionaryRef)encOpts, &encArr);
    VTCopyVideoDecoderList(nullptr, &decArr);
    const long encCnt = encArr ? CFArrayGetCount(encArr) : 0;
    const long decCnt = decArr ? CFArrayGetCount(decArr) : 0;
    if (encArr) CFRelease(encArr);
    if (decArr) CFRelease(decArr);
    printf("[1/7] Non-Root Desktop UID=%u Auto-Bootstrap: preMainInit=%u inProcess=%u dev0666=%d bundle=%d vtEncList=%ld vtDecList=%ld\n",
           (unsigned)uid, bootSt.initialized, bootSt.inProcessDecoders, (int)devOk, (int)bundleOk, encCnt, decCnt);
    if (uid != 501u || !bootSt.initialized || !bootSt.inProcessDecoders || !devOk || !bundleOk) return 10;

    // [2/7] Stock AVAssetWriter 4K Ultra-HD (3840x2160 @ 60fps, 8 frames = 2x GOP4) .mp4 (H.264) & .mov (HEVC)
    gAvfStep = "2_AVAssetWriter_4K";
    const uint32_t kNum8 = 8u;
    const size_t sz4k8 = 3840ULL * 2160ULL * 3ULL / 2ULL;
    uint8_t *seq4k8 = (uint8_t *)malloc(sz4k8 * kNum8);
    if (!seq4k8) return 19;
    for (uint32_t f = 0; f < kNum8; ++f) synthMoving4kNv12(seq4k8 + (size_t)f * sz4k8, 3840u, 2160u, f);

    FireflyVideoToolboxResetStats();
    NSString *mp4AvcPath  = @"/tmp/firefly_uid501_4k_avc.mp4";
    NSString *movHevcPath = @"/tmp/firefly_uid501_4k_hevc.mov";
    unsigned long long mp4AvcBytes = 0, movHevcBytes = 0;
    if (!author4kContainerViaAVAssetWriter(mp4AvcPath, AVFileTypeMPEG4, AVVideoCodecTypeH264, seq4k8, kNum8, &mp4AvcBytes)) return 20;
    if (!author4kContainerViaAVAssetWriter(movHevcPath, AVFileTypeQuickTimeMovie, AVVideoCodecTypeHEVC, seq4k8, kNum8, &movHevcBytes)) return 21;
    FireflyVTCodecStats st2 = {};
    FireflyVideoToolboxGetStats(&st2);
    printf("[2/7] Stock AVAssetWriter 4K UHD (3840x2160, 8f=2xGOP4) Hardware VEPU580 Authoring: avc.mp4=%lluB hevc.mov=%lluB hw_enc_frames=%u interComp=%u\n",
           mp4AvcBytes, movHevcBytes, st2.encFrames, st2.interposedCompCreates);
    if (st2.encFrames != 16u || st2.interposedCompCreates < 2u) return 22;

    // [3/7] Stock AVURLAsset + AVAssetReader + AVAssetReaderTrackOutput 4K .mp4 & .mov Hardware VDPU381 Decode
    gAvfStep = "3_AVAssetReader_4K_8Bit";
    double avcMinPsnr = 0.0, hevcMinPsnr = 0.0;
    if (!decode4k8BitViaAVAssetReader(mp4AvcPath, seq4k8, kNum8, &avcMinPsnr)) return 30;
    if (!decode4k8BitViaAVAssetReader(movHevcPath, seq4k8, kNum8, &hevcMinPsnr)) return 31;
    FireflyVTCodecStats st3 = {};
    FireflyVideoToolboxGetStats(&st3);
    printf("[3/7] Stock AVURLAsset+AVAssetReader 4K UHD Hardware VDPU381 Demux+Decode: avc.mp4_minPSNR=%.2fdB hevc.mov_minPSNR=%.2fdB hw_dec8=%u decSessions=%u\n",
           avcMinPsnr, hevcMinPsnr, st3.decFrames8Bit, st3.decSessions);
    if (avcMinPsnr < 45.0 || hevcMinPsnr < 45.0 || st3.decFrames8Bit != 16u || st3.decSessions < 2u) return 32;

    // [4/7] ISO-BMFF 4K 10-Bit HDR10 (BT.2020/PQ) .mov ('hvc1' Main10) & .mp4 ('av01' Main 10-Bit) -> Stock AVAssetReader Zero-Copy 'x420'
    gAvfStep = "4_AVAssetReader_4K_HDR10";
    const size_t samp2160 = 3840ULL * 2160ULL * 3ULL / 2ULL;
    uint16_t *refHevc10 = (uint16_t *)malloc(samp2160 * 4u * sizeof(uint16_t));
    uint16_t *refAv1_10 = (uint16_t *)malloc(samp2160 * 4u * sizeof(uint16_t));
    if (!refHevc10 || !refAv1_10) return 39;
    if (firefly_hevc_ref_decode_gop_p010(kHevc10Gop4_2160p, sizeof(kHevc10Gop4_2160p), 4u, 3840u, 2160u, refHevc10) != 0) return 40;
    if (firefly_dav1d_decode_ivf_p010(kAv1Ivf2160_10b_Gop4, sizeof(kAv1Ivf2160_10b_Gop4), 3840u, 2160u, refAv1_10, 4) != 4) return 41;

    // 4a. Build canonical hvcC + HVCC length-prefixed samples -> /tmp/firefly_uid501_4k_hdr10_hevc10.mov
    const uint8_t *auP[8]; size_t auL[8];
    if (splitHevcAccessUnits(kHevc10Gop4_2160p, sizeof(kHevc10Gop4_2160p), auP, auL, 8u) != 4u) return 42;
    const uint8_t *nP0[16]; size_t nL0[16];
    size_t nC0 = splitAnnexBNalus(auP[0], auL[0], nP0, nL0, 16u);
    const uint8_t *psP[4]; size_t psL[4]; size_t psC = 0;
    for (size_t i = 0; i < nC0 && psC < 4u; ++i) {
      uint8_t nt = (nP0[i][0] >> 1) & 0x3fu;
      if (nt == 32u || nt == 33u || nt == 34u) { psP[psC] = nP0[i]; psL[psC] = nL0[i]; ++psC; }
    }
    CMVideoFormatDescriptionRef tmpHevcFmt = nullptr;
    if (CMVideoFormatDescriptionCreateFromHEVCParameterSets(kCFAllocatorDefault, psC, psP, psL, 4, nullptr, &tmpHevcFmt) != noErr || !tmpHevcFmt) return 43;
    NSDictionary *hExts = (__bridge NSDictionary *)CMFormatDescriptionGetExtensions(tmpHevcFmt);
    NSData *hvccData = hExts[(__bridge NSString *)kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms][@"hvcC"];
    if (!hvccData) { CFRelease(tmpHevcFmt); return 44; }
    NSMutableArray<NSData *> *hevcSamples = [NSMutableArray arrayWithCapacity:4];
    for (uint32_t f = 0; f < 4u; ++f) {
      const uint8_t *fnP[16]; size_t fnL[16];
      size_t fnC = splitAnnexBNalus(auP[f], auL[f], fnP, fnL, 16u);
      NSMutableData *sd = [NSMutableData data];
      for (size_t i = 0; i < fnC; ++i) {
        uint8_t nt = (fnP[i][0] >> 1) & 0x3fu;
        if (nt == 32u || nt == 33u || nt == 34u) continue;
        putBe32(sd, (uint32_t)fnL[i]);
        [sd appendBytes:fnP[i] length:fnL[i]];
      }
      [hevcSamples addObject:sd];
    }
    NSString *hdr10HevcMov = @"/tmp/firefly_uid501_4k_hdr10_hevc10.mov";
    if (!writeIsoBmffHdr10Container(hdr10HevcMov, true, "hvc1", 3840, 2160, "hvcC", hvccData, hevcSamples)) return 45;
    CFRelease(tmpHevcFmt);

    // 4b. Build canonical av1C + raw OBU samples -> /tmp/firefly_uid501_4k_hdr10_av1_10.mp4
    const uint8_t *afP[8]; size_t afL[8];
    if (parseIvfFrames(kAv1Ivf2160_10b_Gop4, sizeof(kAv1Ivf2160_10b_Gop4), afP, afL, 8u) != 4u) return 46;
    // Extract Sequence Header OBU from afP[0] into av1C configOBUs alongside 4-byte AV1CodecConfigurationRecord header
    NSMutableData *av1cP = [NSMutableData data];
    const uint8_t av1cHdr[4] = { 0x81u, 0x0du, 0x4cu, 0x00u }; // Main 10-bit @ L5.1, 4:2:0
    [av1cP appendBytes:av1cHdr length:4];
    if (afL[0] > 2u && afP[0][0] == 0x12u && afP[0][1] == 0x00u && (((afP[0][2] >> 3) & 0xfu) == 1u)) {
      uint8_t seqSz = afP[0][3];
      if (4u + (size_t)seqSz <= afL[0]) [av1cP appendBytes:(afP[0] + 2) length:(2u + (size_t)seqSz)];
    }
    NSMutableArray<NSData *> *av1Samples = [NSMutableArray arrayWithCapacity:4];
    for (uint32_t f = 0; f < 4u; ++f) [av1Samples addObject:[NSData dataWithBytes:afP[f] length:afL[f]]];
    NSString *hdr10Av1Mp4 = @"/tmp/firefly_uid501_4k_hdr10_av1_10.mp4";
    if (!writeIsoBmffHdr10Container(hdr10Av1Mp4, false, "av01", 3840, 2160, "av1C", av1cP, av1Samples)) return 47;

    // 4c. Decode BOTH HDR10 containers via stock AVURLAsset + AVAssetReader ('x420') & verify 0/49,766,400 bit-exact
    IOSurfaceRef liveAvfX420Surf = nullptr;
    size_t hevc10Mism = 0, av1_10Mism = 0;
    for (int which = 0; which < 2; ++which) {
      NSString *p = (which == 0) ? hdr10HevcMov : hdr10Av1Mp4;
      const uint16_t *refBase = (which == 0) ? refHevc10 : refAv1_10;
      size_t *mismOut = (which == 0) ? &hevc10Mism : &av1_10Mism;
      NSError *err = nil;
      AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:p] options:nil];
      AVAssetTrack *track = [[asset tracksWithMediaType:AVMediaTypeVideo] firstObject];
      if (!track) { fprintf(stderr, "FAIL: no video track in %s\n", p.UTF8String); return 48; }
      AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:&err];
      AVAssetReaderTrackOutput *out = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track
          outputSettings:@{ (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange) }];
      out.alwaysCopiesSampleData = NO;
      [reader addOutput:out];
      if (![reader startReading]) { fprintf(stderr, "FAIL: startReading %s: %s\n", p.UTF8String, err.localizedDescription.UTF8String ?: "?"); return 49; }
      uint32_t fCnt = 0;
      while (CMSampleBufferRef sb = [out copyNextSampleBuffer]) {
        CVImageBufferRef ib = CMSampleBufferGetImageBuffer(sb);
        if (!ib || CVPixelBufferGetPixelFormatType(ib) != 0x78343230u || !CVPixelBufferGetIOSurface(ib)) {
          CFRelease(sb); return 50;
        }
        if (which == 1 && fCnt == 0 && !liveAvfX420Surf) {
          liveAvfX420Surf = (IOSurfaceRef)CFRetain(CVPixelBufferGetIOSurface(ib));
        }
        CVPixelBufferLockBaseAddress(ib, kCVPixelBufferLock_ReadOnly);
        const uint8_t *yB  = (const uint8_t *)CVPixelBufferGetBaseAddressOfPlane(ib, 0);
        const uint8_t *uvB = (const uint8_t *)CVPixelBufferGetBaseAddressOfPlane(ib, 1);
        const size_t yBpr  = CVPixelBufferGetBytesPerRowOfPlane(ib, 0);
        const size_t uvBpr = CVPixelBufferGetBytesPerRowOfPlane(ib, 1);
        const uint16_t *rF = refBase + (size_t)fCnt * samp2160;
        for (uint32_t r = 0; r < 2160u; ++r) {
          const uint16_t *row = (const uint16_t *)(yB + (size_t)r * yBpr);
          const uint16_t *rr  = rF + (size_t)r * 3840u;
          for (uint32_t x = 0; x < 3840u; ++x) if (row[x] != rr[x]) ++(*mismOut);
        }
        for (uint32_t r = 0; r < 1080u; ++r) {
          const uint16_t *row = (const uint16_t *)(uvB + (size_t)r * uvBpr);
          const uint16_t *rr  = rF + 3840ULL * 2160ULL + (size_t)r * 3840u;
          for (uint32_t x = 0; x < 3840u; ++x) if (row[x] != rr[x]) ++(*mismOut);
        }
        CVPixelBufferUnlockBaseAddress(ib, kCVPixelBufferLock_ReadOnly);
        ++fCnt;
        CFRelease(sb);
      }
      if (fCnt != 4u || reader.status != AVAssetReaderStatusCompleted) return 51;
    }
    FireflyVTCodecStats st4 = {};
    FireflyVideoToolboxGetStats(&st4);
    printf("[4/7] Stock AVURLAsset+AVAssetReader 4K 10-Bit HDR10 (.mov 'hvc1' & .mp4 'av01') -> Zero-Copy 'x420': HEVC10_mism=%zu/%zu AV1_10_mism=%zu/%zu hw_dec10=%u\n",
           hevc10Mism, samp2160 * 4u, av1_10Mism, samp2160 * 4u, st4.decFrames10Bit);
    if (hevc10Mism != 0u || av1_10Mism != 0u || st4.decFrames10Bit != 8u || !liveAvfX420Surf) return 52;

    // [5/7] End-to-End File-to-File Stock AVAssetReader (4K HDR10 AV1 .mp4 on VPU981) -> AVAssetWriter (4K HEVC .mov on VEPU580)
    gAvfStep = "5_AVFoundation_FileToFile_Transcode";
    NSString *transMovPath = @"/tmp/firefly_uid501_4k_transcoded_hevc.mov";
    [[NSFileManager defaultManager] removeItemAtPath:transMovPath error:nil];
    {
      NSError *err = nil;
      AVURLAsset *inAsset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:hdr10Av1Mp4] options:nil];
      AVAssetTrack *inTrack = [[inAsset tracksWithMediaType:AVMediaTypeVideo] firstObject];
      AVAssetReader *rd = [AVAssetReader assetReaderWithAsset:inAsset error:&err];
      AVAssetReaderTrackOutput *ro = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:inTrack
          outputSettings:@{ (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange) }];
      [rd addOutput:ro];
      AVAssetWriter *wr = [AVAssetWriter assetWriterWithURL:[NSURL fileURLWithPath:transMovPath]
                                                   fileType:AVFileTypeQuickTimeMovie error:&err];
      AVAssetWriterInput *wi = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo
          outputSettings:@{ AVVideoCodecKey: AVVideoCodecTypeHEVC, AVVideoWidthKey: @3840, AVVideoHeightKey: @2160 }];
      wi.expectsMediaDataInRealTime = NO;
      AVAssetWriterInputPixelBufferAdaptor *ad =
          [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:wi
                                                                           sourcePixelBufferAttributes:nil];
      [wr addInput:wi];
      if (![rd startReading] || ![wr startWriting]) return 55;
      [wr startSessionAtSourceTime:kCMTimeZero];
      uint32_t tf = 0;
      while (CMSampleBufferRef sb = [ro copyNextSampleBuffer]) {
        CVImageBufferRef ib = CMSampleBufferGetImageBuffer(sb);
        while (!wi.readyForMoreMediaData) usleep(1000);
        if (!ib || ![ad appendPixelBuffer:ib withPresentationTime:CMTimeMake((int64_t)tf, 60)]) { CFRelease(sb); return 56; }
        ++tf;
        CFRelease(sb);
      }
      [wi markAsFinished];
      dispatch_semaphore_t sem = dispatch_semaphore_create(0);
      [wr finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(sem); }];
      dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
      if (tf != 4u || wr.status != AVAssetWriterStatusCompleted) return 57;
    }
    uint8_t *refAv1_8 = (uint8_t *)malloc(sz4k8 * 4u);
    if (!refAv1_8) return 58;
    for (size_t i = 0; i < samp2160 * 4u; ++i) refAv1_8[i] = (uint8_t)(refAv1_10[i] >> 8);
    double transMinPsnr = 0.0;
    if (!decode4k8BitViaAVAssetReader(transMovPath, refAv1_8, 4u, &transMinPsnr)) return 59;
    free(refAv1_8);
    FireflyVTCodecStats st5 = {};
    FireflyVideoToolboxGetStats(&st5);
    printf("[5/7] File-to-File Stock AVAssetReader (4K HDR10 AV1 .mp4) -> AVAssetWriter (4K HEVC .mov): min_PSNR=%.2f dB (hw_enc=%u hw_dec8=%u hw_dec10=%u)\n",
           transMinPsnr, st5.encFrames, st5.decFrames8Bit, st5.decFrames10Bit);
    if (transMinPsnr < 50.0) return 60;

    // [6/7] Zero-Link Unmodified Pure Apple AVFoundation Client via DYLD_INSERT_LIBRARIES as UID 501
    gAvfStep = "6_Pure_AVFoundation_Client";
    const char *pureStatsFile = "/tmp/firefly_uid501_pure_vt.stats";
    const char *pureOutMov    = "/tmp/firefly_uid501_pure_out.mov";
    unlink(pureStatsFile); unlink(pureOutMov);
    {
      NSMutableArray<NSString *> *envList = [NSMutableArray array];
      for (char **ep = environ; ep && *ep; ++ep) {
        NSString *s = [NSString stringWithUTF8String:*ep];
        if (s && ![s hasPrefix:@"DYLD_INSERT_LIBRARIES="] && ![s hasPrefix:@"FIREFLY_VT_STATS_FILE="]) [envList addObject:s];
      }
      [envList addObject:@"DYLD_INSERT_LIBRARIES=/usr/local/lib/libFireflyVideoToolbox.dylib"];
      [envList addObject:[NSString stringWithFormat:@"FIREFLY_VT_STATS_FILE=%s", pureStatsFile]];
      const size_t envN = envList.count;
      char **childEnv = (char **)calloc(envN + 1, sizeof(char *));
      for (size_t i = 0; i < envN; ++i) childEnv[i] = strdup(envList[i].UTF8String);
      const char *prog = "/usr/local/bin/firefly-avf-pure-client";
      char * const args[] = {
        (char *)prog,
        (char *)hdr10HevcMov.UTF8String,
        (char *)hdr10Av1Mp4.UTF8String,
        (char *)pureOutMov,
        nullptr
      };
      pid_t cpid = 0;
      int spRc = posix_spawn(&cpid, prog, nullptr, nullptr, args, childEnv);
      for (size_t i = 0; i < envN; ++i) free(childEnv[i]);
      free(childEnv);
      if (spRc != 0) { fprintf(stderr, "FAIL: posix_spawn pure client=%d\n", spRc); return 61; }
      int wstatus = 0;
      waitpid(cpid, &wstatus, 0);
      if (!WIFEXITED(wstatus) || WEXITSTATUS(wstatus) != 0) {
        fprintf(stderr, "FAIL: pure client exit=%d\n", WEXITSTATUS(wstatus));
        return 62;
      }
      NSString *statsTxt = [[NSString stringWithContentsOfFile:[NSString stringWithUTF8String:pureStatsFile]
                                                      encoding:NSUTF8StringEncoding error:nil]
                            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
      if (!statsTxt || ![statsTxt containsString:@"uid=501"] || ![statsTxt containsString:@"dec10=8"] || ![statsTxt containsString:@"encFrames=4"]) {
        fprintf(stderr, "FAIL: unexpected pure client stats: %s\n", statsTxt ? statsTxt.UTF8String : "nil");
        return 63;
      }
      printf("[6/7] Zero-Link Stock AVFoundation Client (DYLD_INSERT_LIBRARIES): %s\n", statsTxt.UTF8String);
    }

    // [7/7] Zero-Copy AVAssetReader 4K 'x420' IOSurface -> Mali-G610 Metal/PanVK HDR10 PQ->BT.709 ACES Present
    gAvfStep = "7_ZeroCopy_Mali_ACES";
    if (runZeroCopyAvfX420MaliPresent(liveAvfX420Surf, "/tmp/firefly-4k-avfoundation-hdr10-mali.png") != 0) return 70;
    CFRelease(liveAvfX420Surf);
    free(refAv1_10); free(refHevc10); free(seq4k8);

    printf("ALL_FIREFLY_AVFOUNDATION_SYSTEM_CODEC_CHECKS_PASSED\n");
    fflush(stdout);
    _exit(0);
  }
}

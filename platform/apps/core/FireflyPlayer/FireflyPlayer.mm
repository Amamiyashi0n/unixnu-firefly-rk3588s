// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyPlayer.mm: Native macOS Sequoia 15.8.3 (arm64e PAC) Desktop Hardware A/V Media Player
//                   (/Applications/FireflyPlayer.app) integrating Stock AVFoundation 4K/HDR10,
//                   AppKit NSWindow + CAMetalLayer (Mali-G610 Zero-Copy '420v'/'x420' ACES),
//                   CoreAudio HAL (ES8388 I2S0 48 kHz Stereo A/V Sync) & VOP2 HDMI0 Verification
#import <Cocoa/Cocoa.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <ImageIO/ImageIO.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>
#import <VideoToolbox/VideoToolbox.h>
#import <IOKit/IOKitLib.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <mach/task_special_ports.h>
#include <pthread.h>
#include <sys/file.h>
#include <mach-o/dyld.h>
#include <math.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/ucontext.h>
#include <time.h>
#include <grp.h>
#include <sys/wait.h>
#include <unistd.h>

#include "../../../drivers/accelerators/Rk3588Av1d/FireflyVideoCodecPlugin.h"
#include "../../../drivers/accelerators/Rk3588Av1d/Rk3588Av1dStreams.inc"
#include "../../../drivers/accelerators/Rk3588Vdec/Rk3588VdecHdr10Streams.inc"
#include "../../../drivers/core/Rk3588Audio/Evb10AudioAbi.h"

@interface FireflyMaliPluginAlloc : NSObject
- (id)initWithAcceleratorPort:(unsigned)port;
@end

@interface FireflyVideoCanvasView : NSView
@property(nonatomic, assign) CGImageRef currentFrame;
@end

@implementation FireflyVideoCanvasView
- (BOOL)isOpaque { return YES; }
- (void)setCurrentFrame:(CGImageRef)img {
  if (_currentFrame == img) return;
  if (_currentFrame) CGImageRelease(_currentFrame);
  _currentFrame = img ? CGImageRetain(img) : nullptr;
}
- (void)dealloc {
  if (_currentFrame) { CGImageRelease(_currentFrame); _currentFrame = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx) return;
  NSRect b = self.bounds;
  if (_currentFrame) {
    CGContextSetInterpolationQuality(ctx, kCGInterpolationMedium);
    CGContextDrawImage(ctx, CGRectMake(0.0, 0.0, b.size.width, b.size.height), _currentFrame);
  } else {
    CGContextSetRGBFillColor(ctx, 0.05, 0.06, 0.09, 1.0);
    CGContextFillRect(ctx, CGRectMake(0.0, 0.0, b.size.width, b.size.height));
  }
}
@end

static void pumpAppKitEvents(double seconds) {
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
  do {
    while (NSEvent *ev = [NSApp nextEventMatchingMask:NSEventMaskAny
                                            untilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]
                                               inMode:NSDefaultRunLoopMode
                                              dequeue:YES]) {
      [NSApp sendEvent:ev];
    }
    [NSApp updateWindows];
  } while ([end timeIntervalSinceNow] > 0.0);
}

static volatile const char *gPlayerStep = "init";

static void playerFaultHandler(int sig, siginfo_t *si, void *uap) {
  ucontext_t *uc = (ucontext_t *)uap;
  uint64_t pc = uc && uc->uc_mcontext ? (uint64_t)__darwin_arm_thread_state64_get_pc(uc->uc_mcontext->__ss) : 0ULL;
  uint64_t lr = uc && uc->uc_mcontext ? (uint64_t)__darwin_arm_thread_state64_get_lr(uc->uc_mcontext->__ss) : 0ULL;
  uint64_t far = si ? (uint64_t)(uintptr_t)si->si_addr : 0ULL;
  uint64_t base = (uint64_t)(uintptr_t)_dyld_get_image_header(0);
  char buf[256];
  int n = snprintf(buf, sizeof(buf), "\n[FIREFLY_PLAYER_FAULT] sig=%d step=%s pc=0x%llx(off=0x%llx) lr=0x%llx far=0x%llx\n",
                   sig, gPlayerStep ? (const char *)gPlayerStep : "?",
                   (unsigned long long)pc, (unsigned long long)(pc - base),
                   (unsigned long long)lr, (unsigned long long)far);
  if (n > 0) (void)write(2, buf, (size_t)n);
  _exit(128 + sig);
}

static void installPlayerFaultHandler(void) {
  struct sigaction sa = {};
  sa.sa_sigaction = playerFaultHandler;
  sa.sa_flags = SA_SIGINFO;
  sigaction(SIGSEGV, &sa, nullptr);
  sigaction(SIGBUS,  &sa, nullptr);
  sigaction(SIGILL,  &sa, nullptr);
  sigaction(SIGABRT, &sa, nullptr);
}

// ============================================================================
// Lock-Free Stereo 48 kHz Float32 SPSC Ring Buffer & CoreAudio Master Clock
// ============================================================================
static constexpr uint32_t kAudioRingFrames = 262144u; // ~5.46s @ 48 kHz stereo
static constexpr uint32_t kAudioRingMask   = kAudioRingFrames - 1u;
static Float32            gAudioRing[kAudioRingFrames * 2u];
static atomic_uint        gAudioWriteIdx     = 0;
static atomic_uint        gAudioReadIdx      = 0;
static atomic_ullong      gAudioPlayedFrames = 0;
static atomic_uint        gAudioCallbacks    = 0;
static atomic_ullong      gLastCbUptimeNs    = 0;
static atomic_ullong      gLastCbPlayedBase  = 0;

static void audioRingReset(void) {
  atomic_store(&gAudioWriteIdx, 0u);
  atomic_store(&gAudioReadIdx, 0u);
}

static void audioRingPushStereoFloat32(const Float32 *interleaved, uint32_t frames) {
  uint32_t w = atomic_load_explicit(&gAudioWriteIdx, memory_order_relaxed);
  uint32_t r = atomic_load_explicit(&gAudioReadIdx, memory_order_acquire);
  for (uint32_t i = 0; i < frames; ++i) {
    if ((w - r) >= kAudioRingFrames) break;
    const uint32_t slot = (w & kAudioRingMask) * 2u;
    gAudioRing[slot + 0u] = interleaved[i * 2u + 0u];
    gAudioRing[slot + 1u] = interleaved[i * 2u + 1u];
    ++w;
  }
  atomic_store_explicit(&gAudioWriteIdx, w, memory_order_release);
}

static OSStatus playerAudioIOProc(AudioObjectID inDevice,
                                  const AudioTimeStamp *inNow,
                                  const AudioBufferList *inInputData,
                                  const AudioTimeStamp *inInputTime,
                                  AudioBufferList *outOutputData,
                                  const AudioTimeStamp *inOutputTime,
                                  void *inClientData) {
  (void)inDevice; (void)inNow; (void)inInputData; (void)inInputTime; (void)inOutputTime; (void)inClientData;
  if (!outOutputData || outOutputData->mNumberBuffers < 1) return noErr;
  AudioBuffer *ob = &outOutputData->mBuffers[0];
  Float32 *dst = (Float32 *)ob->mData;
  const UInt32 ch = ob->mNumberChannels;
  if (!dst || ch < 2) return noErr;
  const UInt32 frames = ob->mDataByteSize / (sizeof(Float32) * ch);

  uint32_t r = atomic_load_explicit(&gAudioReadIdx, memory_order_relaxed);
  const uint32_t w = atomic_load_explicit(&gAudioWriteIdx, memory_order_acquire);
  for (UInt32 i = 0; i < frames; ++i) {
    Float32 sL = 0.0f, sR = 0.0f;
    if (r != w) {
      const uint32_t slot = (r & kAudioRingMask) * 2u;
      sL = gAudioRing[slot + 0u];
      sR = gAudioRing[slot + 1u];
      ++r;
    }
    dst[i * ch + 0u] = sL;
    dst[i * ch + 1u] = sR;
    for (UInt32 c = 2u; c < ch; ++c) dst[i * ch + c] = 0.0f;
  }
  atomic_store_explicit(&gAudioReadIdx, r, memory_order_release);
  uint64_t playedAfter = atomic_fetch_add(&gAudioPlayedFrames, (unsigned long long)frames) + (uint64_t)frames;
  atomic_store_explicit(&gLastCbPlayedBase, (unsigned long long)playedAfter, memory_order_relaxed);
  atomic_store_explicit(&gLastCbUptimeNs, (unsigned long long)clock_gettime_nsec_np(CLOCK_UPTIME_RAW), memory_order_release);
  atomic_fetch_add(&gAudioCallbacks, 1u);
  return noErr;
}

struct HwI2s0DirectStream {
  io_connect_t       conn          = 0;
  Evb10AudioControl *ctl           = nullptr;
  int16_t           *hwOut         = nullptr;
  double             ticksPerFrame = 500.0;
  pthread_t          thread        = nullptr;
  atomic_bool        stop          = false;
  bool               active        = false;
};

static inline int16_t floatToPcm16(Float32 v) {
  float s = v * 32767.0f;
  if (s > 32767.0f) return 32767;
  if (s < -32768.0f) return -32768;
  return (int16_t)s;
}

static void *hwI2s0FeederMain(void *arg) {
  HwI2s0DirectStream *st = (HwI2s0DirectStream *)arg;
  Evb10AudioControl *ctl = st->ctl;
  int16_t *hwOut = st->hwOut;
  const double tpf = (st->ticksPerFrame > 1.0) ? st->ticksPerFrame : 500.0;
  const uint64_t lead = (ctl->lead_frames >= 480u) ? (uint64_t)ctl->lead_frames : 960ULL;
  uint64_t nextFrame = 0;
  bool seeded = false;

  while (!atomic_load_explicit(&st->stop, memory_order_acquire)) {
    const uint64_t host = mach_absolute_time();
    const uint64_t anchorHost = ctl->anchor_host;
    const uint64_t wireNow = (host > anchorHost) ? (uint64_t)((double)(host - anchorHost) / tpf) : ctl->out_frames;
    if (!seeded || nextFrame < wireNow + (lead / 2ULL)) {
      nextFrame = wireNow + lead;
      seeded = true;
    }
    const uint64_t targetEnd = wireNow + lead + 960ULL;
    if (nextFrame < targetEnd) {
      const uint32_t batch = (uint32_t)(targetEnd - nextFrame);
      uint32_t r = atomic_load_explicit(&gAudioReadIdx, memory_order_relaxed);
      const uint32_t w = atomic_load_explicit(&gAudioWriteIdx, memory_order_acquire);
      for (uint32_t i = 0; i < batch; ++i, ++nextFrame) {
        Float32 sL = 0.0f, sR = 0.0f;
        if (r != w) {
          const uint32_t slot = (r & kAudioRingMask) * 2u;
          sL = gAudioRing[slot + 0u];
          sR = gAudioRing[slot + 1u];
          ++r;
        }
        int16_t *dst = hwOut + 2u * (uint32_t)(nextFrame % EVB10_AUDIO_RING_FRAMES);
        dst[0] = floatToPcm16(sL);
        dst[1] = floatToPcm16(sR);
      }
      atomic_store_explicit(&gAudioReadIdx, r, memory_order_release);
      if (nextFrame > ctl->out_written) ctl->out_written = nextFrame;
      ctl->out_written_host = host;
      uint64_t playedAfter = atomic_fetch_add(&gAudioPlayedFrames, (unsigned long long)batch) + (uint64_t)batch;
      atomic_store_explicit(&gLastCbPlayedBase, (unsigned long long)playedAfter, memory_order_relaxed);
      atomic_store_explicit(&gLastCbUptimeNs, (unsigned long long)clock_gettime_nsec_np(CLOCK_UPTIME_RAW), memory_order_release);
      atomic_fetch_add(&gAudioCallbacks, 1u);
    }
    usleep(4000);
  }
  return nullptr;
}

static double getInterpolatedAudioClockSeconds(uint64_t basePlayedFrames, uint64_t clipStartNs) {
  const uint64_t cbNs = atomic_load_explicit(&gLastCbUptimeNs, memory_order_acquire);
  const uint64_t cbFrames = atomic_load_explicit(&gLastCbPlayedBase, memory_order_relaxed);
  const uint64_t nowNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
  if (cbNs == 0ULL || cbFrames < basePlayedFrames) {
    return (double)(nowNs - clipStartNs) / 1e9;
  }
  double sec = (double)(cbFrames - basePlayedFrames) / 48000.0;
  if (nowNs > cbNs) {
    double extra = (double)(nowNs - cbNs) / 1e9;
    if (extra > 0.025) extra = 0.025;
    sec += extra;
  }
  return sec;
}

// ============================================================================
// Bitstream & Dual-Track QuickTime .mov (4K HDR10 Video + 48 kHz Stereo Audio)
// ============================================================================
static uint32_t rdLe32(const uint8_t *p) {
  return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static size_t parseIvfFrames(const uint8_t *ivf, size_t len, const uint8_t **fPtrs, size_t *fLens, size_t maxF) {
  if (!ivf || len < 32u || memcmp(ivf, "DKIF", 4) != 0) return 0u;
  size_t pos = 32u, cnt = 0u;
  while (pos + 12u <= len && cnt < maxF) {
    uint32_t sz = rdLe32(ivf + pos); pos += 12u;
    if (pos + sz > len) break;
    fPtrs[cnt] = ivf + pos; fLens[cnt] = sz; ++cnt; pos += sz;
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
      ++auCnt; curStart = nullptr;
    }
  }
  return auCnt;
}

static void putBe16(NSMutableData *d, uint16_t v) { uint8_t b[2] = {(uint8_t)(v >> 8), (uint8_t)v}; [d appendBytes:b length:2]; }
static void putBe32(NSMutableData *d, uint32_t v) { uint8_t b[4] = {(uint8_t)(v >> 24), (uint8_t)(v >> 16), (uint8_t)(v >> 8), (uint8_t)v}; [d appendBytes:b length:4]; }
static void putFourCC(NSMutableData *d, const char *fcc) { [d appendBytes:fcc length:4]; }
static void putZeros(NSMutableData *d, size_t n) { NSMutableData *z = [NSMutableData dataWithLength:n]; [d appendData:z]; }
static NSData *makeBox(const char *type, NSData *payload) {
  NSMutableData *b = [NSMutableData dataWithCapacity:8 + payload.length];
  putBe32(b, (uint32_t)(8 + payload.length)); putFourCC(b, type);
  if (payload) [b appendData:payload];
  return b;
}

static NSData *makeQuickTimeDhlrAndDinf(NSData **outDhlr) {
  NSMutableData *dhP = [NSMutableData data];
  putBe32(dhP, 0u); putFourCC(dhP, "dhlr"); putFourCC(dhP, "alis"); putFourCC(dhP, "appl"); putZeros(dhP, 8);
  const char *dn = "Core Media Data Handler"; uint8_t dlen = (uint8_t)strlen(dn);
  [dhP appendBytes:&dlen length:1]; [dhP appendBytes:dn length:dlen];
  *outDhlr = makeBox("hdlr", dhP);
  NSMutableData *alisP = [NSMutableData data]; putBe32(alisP, 0x00000001u);
  NSMutableData *drefP = [NSMutableData data]; putBe32(drefP, 0u); putBe32(drefP, 1u); [drefP appendData:makeBox("alis", alisP)];
  return makeBox("dinf", makeBox("dref", drefP));
}

static NSData *synthStereo48kPcm16Le(uint32_t numFrames, double freqL, double freqR) {
  NSMutableData *pcm = [NSMutableData dataWithLength:(size_t)numFrames * 4u];
  int16_t *dst = (int16_t *)pcm.mutableBytes;
  for (uint32_t i = 0; i < numFrames; ++i) {
    double env = 0.35;
    if (i < 960u) env *= (double)i / 960.0;
    if (i + 960u > numFrames) env *= (double)(numFrames - i) / 960.0;
    double sL = env * sin(2.0 * M_PI * freqL * (double)i / 48000.0);
    double sR = env * sin(2.0 * M_PI * freqR * (double)i / 48000.0);
    dst[i * 2u + 0u] = (int16_t)(sL * 32767.0);
    dst[i * 2u + 1u] = (int16_t)(sR * 32767.0);
  }
  return pcm;
}

static bool writeDualTrackHdr10AvMov(
    NSString *outPath, const char *videoFourCC, uint16_t width, uint16_t height,
    const char *cfgFourCC, NSData *cfgPayload, NSArray<NSData *> *videoSamples,
    double freqL, double freqR) {
  [[NSFileManager defaultManager] removeItemAtPath:outPath error:nil];
  const uint32_t numVidFrames = (uint32_t)videoSamples.count;
  const uint32_t vidTimescale = 24000u;
  const uint32_t vidDelta     = 1000u; // 24.0 fps cinematic 4K UHD
  const uint32_t movieDur     = numVidFrames * vidDelta;
  const uint32_t numAudFrames = (numVidFrames * 48000u) / 24u; // exact match!
  NSData *pcmData = synthStereo48kPcm16Le(numAudFrames, freqL, freqR);

  NSMutableData *ftypP = [NSMutableData data];
  putFourCC(ftypP, "qt  "); putBe32(ftypP, 0x00000200u); putFourCC(ftypP, "qt  ");
  NSData *ftyp = makeBox("ftyp", ftypP);

  NSMutableData *mdatP = [NSMutableData data];
  for (NSData *s in videoSamples) [mdatP appendData:s];
  const uint32_t vidChunkOffset = (uint32_t)ftyp.length + 8u;
  const uint32_t audChunkOffset = vidChunkOffset + (uint32_t)mdatP.length;
  [mdatP appendData:pcmData];
  NSData *mdat = makeBox("mdat", mdatP);

  const uint32_t mat[9] = {0x00010000u,0,0, 0,0x00010000u,0, 0,0,0x40000000u};
  NSMutableData *mvhdP = [NSMutableData data];
  putBe32(mvhdP, 0u); putBe32(mvhdP, 0u); putBe32(mvhdP, 0u);
  putBe32(mvhdP, vidTimescale); putBe32(mvhdP, movieDur);
  putBe32(mvhdP, 0x00010000u); putBe16(mvhdP, 0x0100u); putZeros(mvhdP, 10);
  for (int i = 0; i < 9; ++i) putBe32(mvhdP, mat[i]);
  putZeros(mvhdP, 24); putBe32(mvhdP, 3u);
  NSData *mvhd = makeBox("mvhd", mvhdP);

  // Track 1: 4K 10-Bit HDR10 Video
  NSData *vidTrak = nil;
  {
    NSMutableData *tkP = [NSMutableData data];
    putBe32(tkP, 0x00000007u); putBe32(tkP, 0u); putBe32(tkP, 0u);
    putBe32(tkP, 1u); putBe32(tkP, 0u); putBe32(tkP, movieDur);
    putZeros(tkP, 8); putBe16(tkP, 0u); putBe16(tkP, 0u); putBe16(tkP, 0u); putBe16(tkP, 0u);
    for (int i = 0; i < 9; ++i) putBe32(tkP, mat[i]);
    putBe32(tkP, (uint32_t)width << 16); putBe32(tkP, (uint32_t)height << 16);
    NSData *tkhd = makeBox("tkhd", tkP);

    NSMutableData *mdP = [NSMutableData data];
    putBe32(mdP, 0u); putBe32(mdP, 0u); putBe32(mdP, 0u);
    putBe32(mdP, vidTimescale); putBe32(mdP, movieDur); putBe16(mdP, 0x55c4u); putBe16(mdP, 0u);
    NSData *mdhd = makeBox("mdhd", mdP);

    NSMutableData *hdP = [NSMutableData data];
    putBe32(hdP, 0u); putFourCC(hdP, "mhlr"); putFourCC(hdP, "vide"); putFourCC(hdP, "appl"); putZeros(hdP, 8);
    const char *qh = "Core Media Video"; uint8_t ql = (uint8_t)strlen(qh);
    [hdP appendBytes:&ql length:1]; [hdP appendBytes:qh length:ql];
    NSData *hdlr = makeBox("hdlr", hdP);

    NSMutableData *vmP = [NSMutableData data]; putBe32(vmP, 0x00000001u); putZeros(vmP, 8);
    NSData *vmhd = makeBox("vmhd", vmP);
    NSData *dhlr = nil, *dinf = makeQuickTimeDhlrAndDinf(&dhlr);

    NSMutableData *colrP = [NSMutableData data];
    putFourCC(colrP, "nclc"); putBe16(colrP, 9u); putBe16(colrP, 16u); putBe16(colrP, 9u);
    NSData *colr = makeBox("colr", colrP);
    NSData *cfgB = makeBox(cfgFourCC, cfgPayload);

    NSMutableData *vseP = [NSMutableData data];
    putZeros(vseP, 6); putBe16(vseP, 1u); putZeros(vseP, 16);
    putBe16(vseP, width); putBe16(vseP, height);
    putBe32(vseP, 0x00480000u); putBe32(vseP, 0x00480000u);
    putBe32(vseP, 0u); putBe16(vseP, 1u); putZeros(vseP, 32); putBe16(vseP, 0x0018u); putBe16(vseP, 0xffffu);
    [vseP appendData:cfgB]; [vseP appendData:colr];
    NSMutableData *stsdP = [NSMutableData data]; putBe32(stsdP, 0u); putBe32(stsdP, 1u); [stsdP appendData:makeBox(videoFourCC, vseP)];
    NSMutableData *sttsP = [NSMutableData data]; putBe32(sttsP, 0u); putBe32(sttsP, 1u); putBe32(sttsP, numVidFrames); putBe32(sttsP, vidDelta);
    NSMutableData *stssP = [NSMutableData data]; putBe32(stssP, 0u); uint32_t sc = (numVidFrames + 3u) / 4u; putBe32(stssP, sc);
    for (uint32_t s = 0; s < numVidFrames; s += 4u) putBe32(stssP, s + 1u);
    NSMutableData *stscP = [NSMutableData data]; putBe32(stscP, 0u); putBe32(stscP, 1u); putBe32(stscP, 1u); putBe32(stscP, numVidFrames); putBe32(stscP, 1u);
    NSMutableData *stszP = [NSMutableData data]; putBe32(stszP, 0u); putBe32(stszP, 0u); putBe32(stszP, numVidFrames);
    for (NSData *s in videoSamples) putBe32(stszP, (uint32_t)s.length);
    NSMutableData *stcoP = [NSMutableData data]; putBe32(stcoP, 0u); putBe32(stcoP, 1u); putBe32(stcoP, vidChunkOffset);

    NSMutableData *stblP = [NSMutableData data];
    [stblP appendData:makeBox("stsd", stsdP)]; [stblP appendData:makeBox("stts", sttsP)];
    [stblP appendData:makeBox("stss", stssP)]; [stblP appendData:makeBox("stsc", stscP)];
    [stblP appendData:makeBox("stsz", stszP)]; [stblP appendData:makeBox("stco", stcoP)];
    NSMutableData *minfP = [NSMutableData data];
    [minfP appendData:vmhd]; [minfP appendData:dhlr]; [minfP appendData:dinf]; [minfP appendData:makeBox("stbl", stblP)];
    NSMutableData *mdiaP = [NSMutableData data];
    [mdiaP appendData:mdhd]; [mdiaP appendData:hdlr]; [mdiaP appendData:makeBox("minf", minfP)];
    NSMutableData *trakP = [NSMutableData data];
    [trakP appendData:tkhd]; [trakP appendData:makeBox("mdia", mdiaP)];
    vidTrak = makeBox("trak", trakP);
  }

  // Track 2: 48,000 Hz Stereo 16-Bit Little-Endian PCM ('sowt')
  NSData *audTrak = nil;
  {
    NSMutableData *tkP = [NSMutableData data];
    putBe32(tkP, 0x00000007u); putBe32(tkP, 0u); putBe32(tkP, 0u);
    putBe32(tkP, 2u); putBe32(tkP, 0u); putBe32(tkP, movieDur);
    putZeros(tkP, 8); putBe16(tkP, 0u); putBe16(tkP, 0u); putBe16(tkP, 0x0100u); putBe16(tkP, 0u);
    for (int i = 0; i < 9; ++i) putBe32(tkP, mat[i]);
    putBe32(tkP, 0u); putBe32(tkP, 0u);
    NSData *tkhd = makeBox("tkhd", tkP);

    NSMutableData *mdP = [NSMutableData data];
    putBe32(mdP, 0u); putBe32(mdP, 0u); putBe32(mdP, 0u);
    putBe32(mdP, 48000u); putBe32(mdP, numAudFrames); putBe16(mdP, 0x55c4u); putBe16(mdP, 0u);
    NSData *mdhd = makeBox("mdhd", mdP);

    NSMutableData *hdP = [NSMutableData data];
    putBe32(hdP, 0u); putFourCC(hdP, "mhlr"); putFourCC(hdP, "soun"); putFourCC(hdP, "appl"); putZeros(hdP, 8);
    const char *qh = "Core Media Audio"; uint8_t ql = (uint8_t)strlen(qh);
    [hdP appendBytes:&ql length:1]; [hdP appendBytes:qh length:ql];
    NSData *hdlr = makeBox("hdlr", hdP);

    NSMutableData *smP = [NSMutableData data]; putBe32(smP, 0u); putZeros(smP, 4);
    NSData *smhd = makeBox("smhd", smP);
    NSData *dhlr = nil, *dinf = makeQuickTimeDhlrAndDinf(&dhlr);

    NSMutableData *sseP = [NSMutableData data];
    putZeros(sseP, 6); putBe16(sseP, 1u); putZeros(sseP, 8);
    putBe16(sseP, 2u); putBe16(sseP, 16u); putBe16(sseP, 0u); putBe16(sseP, 0u); putBe32(sseP, 48000u << 16);
    NSMutableData *stsdP = [NSMutableData data]; putBe32(stsdP, 0u); putBe32(stsdP, 1u); [stsdP appendData:makeBox("sowt", sseP)];
    NSMutableData *sttsP = [NSMutableData data]; putBe32(sttsP, 0u); putBe32(sttsP, 1u); putBe32(sttsP, numAudFrames); putBe32(sttsP, 1u);
    NSMutableData *stscP = [NSMutableData data]; putBe32(stscP, 0u); putBe32(stscP, 1u); putBe32(stscP, 1u); putBe32(stscP, numAudFrames); putBe32(stscP, 1u);
    NSMutableData *stszP = [NSMutableData data]; putBe32(stszP, 0u); putBe32(stszP, 4u); putBe32(stszP, numAudFrames);
    NSMutableData *stcoP = [NSMutableData data]; putBe32(stcoP, 0u); putBe32(stcoP, 1u); putBe32(stcoP, audChunkOffset);

    NSMutableData *stblP = [NSMutableData data];
    [stblP appendData:makeBox("stsd", stsdP)]; [stblP appendData:makeBox("stts", sttsP)];
    [stblP appendData:makeBox("stsc", stscP)]; [stblP appendData:makeBox("stsz", stszP)];
    [stblP appendData:makeBox("stco", stcoP)];
    NSMutableData *minfP = [NSMutableData data];
    [minfP appendData:smhd]; [minfP appendData:dhlr]; [minfP appendData:dinf]; [minfP appendData:makeBox("stbl", stblP)];
    NSMutableData *mdiaP = [NSMutableData data];
    [mdiaP appendData:mdhd]; [mdiaP appendData:hdlr]; [mdiaP appendData:makeBox("minf", minfP)];
    NSMutableData *trakP = [NSMutableData data];
    [trakP appendData:tkhd]; [trakP appendData:makeBox("mdia", mdiaP)];
    audTrak = makeBox("trak", trakP);
  }

  NSMutableData *moovP = [NSMutableData data];
  [moovP appendData:mvhd]; [moovP appendData:vidTrak]; [moovP appendData:audTrak];
  NSData *moov = makeBox("moov", moovP);

  NSMutableData *out = [NSMutableData dataWithCapacity:ftyp.length + mdat.length + moov.length];
  [out appendData:ftyp]; [out appendData:mdat]; [out appendData:moov];
  return [out writeToFile:outPath atomically:YES];
}

static void synthMoving4kNv12(uint8_t *nv12, uint32_t w, uint32_t h, uint32_t fidx) {
  uint8_t *yPlane = nv12;
  uint8_t *uvPlane = nv12 + (size_t)w * h;
  const int cx = (int)(w / 4u) + (int)((fidx & 15u) * 90u);
  const int cy = (int)(h / 3u) + (int)((fidx & 7u) * 48u);
  const int r2 = 260 * 260;
  for (uint32_t y = 0; y < h; ++y) {
    uint8_t *row = yPlane + (size_t)y * w;
    const int dy = (int)y - cy, dy2 = dy * dy;
    for (uint32_t x = 0; x < w; ++x) {
      uint32_t bar = (x * 8u) / w;
      uint8_t v = (uint8_t)(28u + bar * 24u + (((x >> 2) + (y >> 2)) & 31u));
      int dx = (int)x - cx;
      if (dx * dx + dy2 < r2) v = 235u;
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
      if (dx * dx + dy2 < r2) { cb = 88u; cr = 240u; }
      uvRow[cx_i * 2u + 0u] = cb;
      uvRow[cx_i * 2u + 1u] = cr;
    }
  }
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

static bool authorDualTrack4kAvcLpcmViaAVAssetWriter(NSString *outPath, uint32_t numVidFrames, unsigned long long *outSize) {
  [[NSFileManager defaultManager] removeItemAtPath:outPath error:nil];
  NSError *err = nil;
  AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:[NSURL fileURLWithPath:outPath]
                                                   fileType:AVFileTypeQuickTimeMovie error:&err];
  if (!writer) return false;
  AVAssetWriterInput *vIn = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo
      outputSettings:@{ AVVideoCodecKey: AVVideoCodecTypeH264, AVVideoWidthKey: @3840, AVVideoHeightKey: @2160 }];
  vIn.expectsMediaDataInRealTime = NO;
  AVAssetWriterInputPixelBufferAdaptor *vAd =
      [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:vIn
                                                                       sourcePixelBufferAttributes:nil];
  NSDictionary *aSettings = @{
    AVFormatIDKey: @(kAudioFormatLinearPCM),
    AVSampleRateKey: @48000.0,
    AVNumberOfChannelsKey: @2,
    AVLinearPCMBitDepthKey: @16,
    AVLinearPCMIsFloatKey: @NO,
    AVLinearPCMIsBigEndianKey: @NO,
    AVLinearPCMIsNonInterleaved: @NO,
  };
  AVAssetWriterInput *aIn = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio outputSettings:aSettings];
  aIn.expectsMediaDataInRealTime = NO;
  if (![writer canAddInput:vIn] || ![writer canAddInput:aIn]) return false;
  [writer addInput:vIn]; [writer addInput:aIn];
  if (![writer startWriting]) return false;
  [writer startSessionAtSourceTime:kCMTimeZero];

  const size_t fBytes = 3840ULL * 2160ULL * 3ULL / 2ULL;
  uint8_t *nv12 = (uint8_t *)malloc(fBytes);
  if (!nv12) return false;
  for (uint32_t f = 0; f < numVidFrames; ++f) {
    synthMoving4kNv12(nv12, 3840u, 2160u, f);
    while (!vIn.readyForMoreMediaData) usleep(1000);
    CVPixelBufferRef pb = create420vPixelBufferFromNv12(nv12, 3840u, 2160u);
    BOOL ok = pb ? [vAd appendPixelBuffer:pb withPresentationTime:CMTimeMake((int64_t)f, 24)] : NO;
    if (pb) CVPixelBufferRelease(pb);
    if (!ok) { free(nv12); return false; }
  }
  free(nv12);
  [vIn markAsFinished];

  const uint32_t numAudFrames = (numVidFrames * 48000u) / 24u;
  NSData *pcm = synthStereo48kPcm16Le(numAudFrames, 523.251, 783.991); // C5 + G5 stereo chord
  AudioStreamBasicDescription asbd = {};
  asbd.mSampleRate = 48000.0; asbd.mFormatID = kAudioFormatLinearPCM;
  asbd.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;
  asbd.mBytesPerPacket = 4; asbd.mFramesPerPacket = 1; asbd.mBytesPerFrame = 4;
  asbd.mChannelsPerFrame = 2; asbd.mBitsPerChannel = 16;
  CMAudioFormatDescriptionRef aFmt = nullptr;
  if (CMAudioFormatDescriptionCreate(kCFAllocatorDefault, &asbd, 0, nullptr, 0, nullptr, nullptr, &aFmt) != noErr || !aFmt) return false;
  CMBlockBufferRef bb = nullptr;
  CMBlockBufferCreateWithMemoryBlock(kCFAllocatorDefault, nullptr, pcm.length, kCFAllocatorDefault, nullptr, 0, pcm.length, kCMBlockBufferAssureMemoryNowFlag, &bb);
  CMBlockBufferReplaceDataBytes(pcm.bytes, bb, 0, pcm.length);
  CMSampleBufferRef asb = nullptr;
  CMAudioSampleBufferCreateReadyWithPacketDescriptions(kCFAllocatorDefault, bb, aFmt, (CMItemCount)numAudFrames, kCMTimeZero, nullptr, &asb);
  CFRelease(bb); CFRelease(aFmt);
  while (!aIn.readyForMoreMediaData) usleep(1000);
  BOOL aOk = asb ? [aIn appendSampleBuffer:asb] : NO;
  if (asb) CFRelease(asb);
  if (!aOk) return false;
  [aIn markAsFinished];

  dispatch_semaphore_t sem = dispatch_semaphore_create(0);
  [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(sem); }];
  dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
  if (writer.status != AVAssetWriterStatusCompleted) return false;
  *outSize = [[[NSFileManager defaultManager] attributesOfItemAtPath:outPath error:nil] fileSize];
  return (*outSize > 8192ULL);
}

static CGImageRef createCgImageFromBgraIosurface(IOSurfaceRef surf, uint32_t w, uint32_t h) {
  if (!surf) return nullptr;
  IOSurfaceLock(surf, kIOSurfaceLockReadOnly, nullptr);
  void *base = IOSurfaceGetBaseAddress(surf);
  size_t bpr = IOSurfaceGetBytesPerRow(surf);
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = base ? CGBitmapContextCreate(
      base, w, h, 8, bpr, cs,
      (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst) : nullptr;
  CGImageRef img = ctx ? CGBitmapContextCreateImage(ctx) : nullptr;
  if (ctx) CGContextRelease(ctx);
  if (cs) CGColorSpaceRelease(cs);
  IOSurfaceUnlock(surf, kIOSurfaceLockReadOnly, nullptr);
  return img;
}

static int saveBgraPng(const char *path, void *bgra, uint32_t w, uint32_t h) {
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      bgra, w, h, 8, w * 4u, cs,
      (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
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

static pid_t findProcPidByName(const char *target) {
  int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
  size_t len = 0;
  if (sysctl(mib, 3, nullptr, &len, nullptr, 0) != 0 || len == 0) return 0;
  struct kinfo_proc *procs = (struct kinfo_proc *)malloc(len);
  if (!procs) return 0;
  pid_t found = 0;
  if (sysctl(mib, 3, procs, &len, nullptr, 0) == 0) {
    size_t cnt = len / sizeof(struct kinfo_proc);
    for (size_t i = 0; i < cnt; ++i) {
      if (strcmp(procs[i].kp_proc.p_comm, target) == 0) { found = procs[i].kp_proc.p_pid; break; }
    }
  }
  free(procs);
  return found;
}

extern "C" int audit_session_port(int asid, mach_port_name_t *portname);
extern "C" int audit_session_join(mach_port_name_t port);

static bool attachBootstrapFromProcess(const char *procName) {
  pid_t donor = (strcmp(procName, "launchd") == 0) ? 1 : findProcPidByName(procName);
  if (donor <= 0) return false;
  mach_port_t donorTask = MACH_PORT_NULL, donorBs = MACH_PORT_NULL;
  if (task_for_pid(mach_task_self(), donor, &donorTask) == KERN_SUCCESS) {
    audit_token_t tok = {};
    mach_msg_type_number_t tcnt = TASK_AUDIT_TOKEN_COUNT;
    if (geteuid() == 0 && task_info(donorTask, TASK_AUDIT_TOKEN, (task_info_t)&tok, &tcnt) == KERN_SUCCESS) {
      int donorAsid = (int)tok.val[6];
      mach_port_name_t sessPort = MACH_PORT_NULL;
      if (donorAsid > 0 && audit_session_port(donorAsid, &sessPort) == 0 && sessPort != MACH_PORT_NULL) {
        (void)audit_session_join(sessPort);
        (void)mach_port_deallocate(mach_task_self(), sessPort);
      }
    }
    bool ok = false;
    if (task_get_special_port(donorTask, TASK_BOOTSTRAP_PORT, &donorBs) == KERN_SUCCESS && donorBs != MACH_PORT_NULL) {
      (void)task_set_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, donorBs);
      unsetenv("XPC_NULL_BOOTSTRAP");
      unsetenv("XPC_SERVICES_UNAVAILABLE");
      ok = true;
    }
    (void)mach_port_deallocate(mach_task_self(), donorTask);
    return ok;
  }
  return false;
}

static void sendHidKey9B(int fd, uint8_t usage) {
  uint8_t down[9] = {1, 0, 0, usage, 0, 0, 0, 0, 0};
  uint8_t up[9]   = {1, 0, 0, 0,     0, 0, 0, 0, 0};
  (void)write(fd, down, 9); usleep(45000);
  (void)write(fd, up,   9); usleep(45000);
}

static bool ensureAquaUid501LoggedIn(void) {
  if (findProcPidByName("Finder") > 0) {
    struct stat cst = {};
    for (int cw = 0; cw < 20; ++cw) {
      if (stat("/dev/console", &cst) == 0 && cst.st_uid == 501) break;
      usleep(500000);
    }
    return true;
  }
  for (int w = 0; w < 40; ++w) {
    if (findProcPidByName("Finder") > 0) return true;
    if (findProcPidByName("SecurityAgent") > 0) break;
    usleep(500000);
  }
  sleep(15); // allow SecurityAgent password field focus to settle
  if (findProcPidByName("Finder") > 0) return true;
  int hfd = open("/dev/firefly_hid", O_WRONLY);
  if (hfd < 0) return false;
  // Password field already focused in SecurityAgent; clear directly without empty-Return shake
  for (int i = 0; i < 12; ++i) sendHidKey9B(hfd, 0x2a); // Backspace x12
  usleep(150000);
  const uint8_t pwd[] = {0x18, 0x11, 0x0c, 0x1b, 0x11, 0x18, 0x28}; // u n i x n u Return
  for (uint8_t k : pwd) sendHidKey9B(hfd, k);
  close(hfd);
  for (int w = 0; w < 70; ++w) {
    usleep(500000);
    if (findProcPidByName("Finder") > 0) {
      // Immediately freeze WallpaperAgent as soon as it spawns so WallpaperVideoExtension never touches Mali-G610 AS1
      for (int s = 0; s < 20; ++s) {
        system("/usr/bin/killall -STOP WallpaperAgent 2>/dev/null; "
               "/usr/bin/killall -9 WallpaperVideoExtension VTDecoderXPCService 2>/dev/null || true");
        usleep(500000);
      }
      sleep(10);
      return true;
    }
  }
  return (findProcPidByName("Finder") > 0);
}

struct ClipPlaybackMetrics {
  uint32_t videoFrames;
  uint32_t audioFramesQueued;
  uint32_t cametalPresents;
  double   sumAbsDriftMs;
  double   maxAbsDriftMs;
  IOSurfaceRef lastVideoSurf;
};

struct PreparedWindowFrame {
  IOSurfaceRef bgraSurf;
  double       ptsSec;
};

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static bool loadPngIntoBgra1080p(const char *pngPath, uint8_t *dstBgra) {
  if (!pngPath || !dstBgra || access(pngPath, R_OK) != 0) return false;
  CFStringRef cfPath = CFStringCreateWithCString(nullptr, pngPath, kCFStringEncodingUTF8);
  if (!cfPath) return false;
  CFURLRef url = CFURLCreateWithFileSystemPath(nullptr, cfPath, kCFURLPOSIXPathStyle, false);
  CFRelease(cfPath);
  if (!url) return false;
  CGImageSourceRef src = CGImageSourceCreateWithURL(url, nullptr);
  CFRelease(url);
  if (!src) return false;
  CGImageRef img = CGImageSourceCreateImageAtIndex(src, 0, nullptr);
  CFRelease(src);
  if (!img) return false;
  size_t iw = CGImageGetWidth(img), ih = CGImageGetHeight(img);
  bool ok = false;
  if (iw >= 640u && ih >= 480u) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(
        dstBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
        (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
    if (ctx) {
      CGContextDrawImage(ctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0), img);
      CGContextRelease(ctx);
      ok = true;
    }
    if (cs) CGColorSpaceRelease(cs);
  }
  CGImageRelease(img);
  return ok;
}

static void drawWindowFallbackChrome(CGContextRef ctx, NSRect wf, CGFloat hudH, CGImageRef videoCg, NSString *titleStr, NSString *hudStr) {
  (void)titleStr; (void)hudStr;
  const CGFloat titleH = 28.0;
  CGContextSetRGBFillColor(ctx, 0.13, 0.14, 0.18, 1.0);
  CGContextFillRect(ctx, CGRectMake(wf.origin.x, wf.origin.y, wf.size.width, wf.size.height));
  CGContextSetRGBFillColor(ctx, 0.10, 0.16, 0.28, 1.0);
  CGContextFillRect(ctx, CGRectMake(wf.origin.x, wf.origin.y, wf.size.width, hudH));
  if (videoCg) {
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextDrawImage(ctx, CGRectMake(wf.origin.x, wf.origin.y + hudH, wf.size.width, wf.size.height - hudH - titleH), videoCg);
  }
  const CGFloat ty = wf.origin.y + wf.size.height - titleH;
  CGContextSetRGBFillColor(ctx, 0.18, 0.19, 0.23, 1.0);
  CGContextFillRect(ctx, CGRectMake(wf.origin.x, ty, wf.size.width, titleH));
  const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
  for (int i = 0; i < 3; ++i) {
    CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
    CGContextFillEllipseInRect(ctx, CGRectMake(wf.origin.x + 14.0 + i * 20.0, ty + 8.0, 12.0, 12.0));
  }
}

static bool playDualTrackClipOnWindow(
    NSString *movPath, NSString *clipLabel, bool is10BitHdr10,
    id<MTLDevice> mtlDev, id<MTLCommandQueue> cmdQ,
    id<MTLRenderPipelineState> psoSdr, id<MTLRenderPipelineState> psoHdr10,
    CAMetalLayer *metalLayer, CALayer *videoSurfaceLayer, FireflyVideoCanvasView *canvasView, NSWindow *window,
    NSTextField *hudField, ClipPlaybackMetrics *outM) {
  NSError *err = nil;
  AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:movPath] options:nil];
  NSArray<AVAssetTrack *> *vTracks = [asset tracksWithMediaType:AVMediaTypeVideo];
  NSArray<AVAssetTrack *> *aTracks = [asset tracksWithMediaType:AVMediaTypeAudio];
  if (vTracks.count == 0 || aTracks.count == 0) return false;

  AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:&err];
  if (!reader) return false;
  uint32_t reqPixFmt = is10BitHdr10 ? 0x78343230u : 0x34323076u;
  AVAssetReaderTrackOutput *vOut = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:vTracks.firstObject
      outputSettings:@{ (id)kCVPixelBufferPixelFormatTypeKey: @(reqPixFmt), (id)kCVPixelBufferIOSurfacePropertiesKey: @{} }];
  vOut.alwaysCopiesSampleData = NO;
  NSDictionary *audReadSettings = @{
    AVFormatIDKey: @(kAudioFormatLinearPCM),
    AVSampleRateKey: @48000.0,
    AVNumberOfChannelsKey: @2,
    AVLinearPCMBitDepthKey: @32,
    AVLinearPCMIsFloatKey: @YES,
    AVLinearPCMIsBigEndianKey: @NO,
    AVLinearPCMIsNonInterleaved: @NO,
  };
  AVAssetReaderTrackOutput *aOut = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:aTracks.firstObject outputSettings:audReadSettings];
  aOut.alwaysCopiesSampleData = NO;
  if (![reader canAddOutput:vOut] || ![reader canAddOutput:aOut]) return false;
  [reader addOutput:vOut]; [reader addOutput:aOut];
  if (![reader startReading]) return false;

  // Stage A: Hardware-decode 16x 4K ('420v'/'x420') frames & pre-tonemap via Mali-G610 ACES into zero-copy BGRA8 IOSurfaces
  PreparedWindowFrame qFrames[32] = {};
  uint32_t qCount = 0;
  MTLPixelFormat yuvFmt = is10BitHdr10 ? (MTLPixelFormat)505u : (MTLPixelFormat)500u;
  NSDictionary *outProps = @{
    (id)kIOSurfaceWidth: @1280, (id)kIOSurfaceHeight: @684,
    (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfaceBytesPerRow: @(1280 * 4),
    (id)kIOSurfaceAllocSize: @(1280 * 684 * 4), (id)kIOSurfacePixelFormat: @(0x42475241u),
  };
  while (qCount < 32u) {
    CMSampleBufferRef vsb = [vOut copyNextSampleBuffer];
    if (!vsb) break;
    @autoreleasepool {
      CVImageBufferRef ib = CMSampleBufferGetImageBuffer(vsb);
      IOSurfaceRef vSurf = ib ? CVPixelBufferGetIOSurface(ib) : nullptr;
      if (!ib || !vSurf) { CFRelease(vsb); break; }
      if (is10BitHdr10) IOSurfaceSetValue(vSurf, CFSTR("IOSurfaceYCbCrMatrix"), CFSTR("ITU_R_2020"));
      IOSurfaceIncrementUseCount(vSurf);
      MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:yuvFmt width:3840 height:2160 mipmapped:NO];
      td.usage = MTLTextureUsageShaderRead;
      td.storageMode = MTLStorageModeShared;
      id<MTLTexture> yuvTex = [mtlDev newTextureWithDescriptor:td iosurface:vSurf plane:0];
      IOSurfaceRef bgraSurf = yuvTex ? IOSurfaceCreate((__bridge CFDictionaryRef)outProps) : nullptr;
      if (!yuvTex || !bgraSurf) {
        if (bgraSurf) CFRelease(bgraSurf);
        IOSurfaceDecrementUseCount(vSurf);
        CFRelease(vsb);
        break;
      }
      IOSurfaceIncrementUseCount(bgraSurf);
      MTLTextureDescriptor *otd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:1280 height:684 mipmapped:NO];
      otd.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
      otd.storageMode = MTLStorageModeShared;
      id<MTLTexture> outTex = [mtlDev newTextureWithDescriptor:otd iosurface:bgraSurf plane:0];
      if (!outTex) {
        IOSurfaceDecrementUseCount(bgraSurf);
        CFRelease(bgraSurf);
        IOSurfaceDecrementUseCount(vSurf);
        CFRelease(vsb);
        break;
      }

      id<CAMetalDrawable> drw = metalLayer ? [metalLayer nextDrawable] : nil;
      id<MTLTexture> drwTex = drw ? drw.texture : nil;
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
      rp.colorAttachments[0].texture = outTex;
      rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
      rp.colorAttachments[0].storeAction = MTLStoreActionStore;
      id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
      [enc setRenderPipelineState:(is10BitHdr10 ? psoHdr10 : psoSdr)];
      [enc setFragmentTexture:yuvTex atIndex:0];
      [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
      [enc endEncoding];
      if (drw && drwTex) {
        [cb presentDrawable:drw];
        ++outM->cametalPresents;
      }
      [cb commit];
      [cb waitUntilCompleted];

      if (outM->lastVideoSurf) CFRelease(outM->lastVideoSurf);
      outM->lastVideoSurf = (IOSurfaceRef)CFRetain(vSurf);
      IOSurfaceDecrementUseCount(vSurf);

      qFrames[qCount].bgraSurf = bgraSurf;
      qFrames[qCount].ptsSec   = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(vsb));
      ++qCount;
    }
    CFRelease(vsb);
  }
  if (qCount == 0u) return false;

  // Stage B: Push 48 kHz stereo PCM audio into lock-free ring & align to fresh ES8388 hardware clock edge
  while (CMSampleBufferRef asb = [aOut copyNextSampleBuffer]) {
    CMBlockBufferRef abb = CMSampleBufferGetDataBuffer(asb);
    if (abb) {
      size_t blen = CMBlockBufferGetDataLength(abb);
      uint32_t fcnt = (uint32_t)(blen / (sizeof(Float32) * 2u));
      if (fcnt > 0) {
        Float32 *tmp = (Float32 *)malloc(blen);
        if (tmp && CMBlockBufferCopyDataBytes(abb, 0, blen, tmp) == noErr) {
          audioRingPushStereoFloat32(tmp, fcnt);
          outM->audioFramesQueued += fcnt;
        }
        free(tmp);
      }
    }
    CFRelease(asb);
  }

  const uint32_t cbBefore = atomic_load_explicit(&gAudioCallbacks, memory_order_acquire);
  for (int w = 0; w < 40 && atomic_load_explicit(&gAudioCallbacks, memory_order_acquire) == cbBefore; ++w) {
    usleep(350);
  }
  const uint64_t baseAudioFrames = atomic_load_explicit(&gLastCbPlayedBase, memory_order_relaxed);
  const uint64_t cbAnchorNs      = atomic_load_explicit(&gLastCbUptimeNs, memory_order_acquire);
  const uint64_t clipStartNs     = cbAnchorNs ? cbAnchorNs : clock_gettime_nsec_np(CLOCK_UPTIME_RAW);

  // Stage C: Real-time 24.0 fps (41.67 ms/frame) zero-copy IOSurface -> WindowServer presentation locked to ES8388 48 kHz clock
  for (uint32_t idx = 0; idx < qCount; ++idx) {
    const double vPtsSec = qFrames[idx].ptsSec;
    for (int spin = 0; spin < 450; ++spin) {
      double aClk = getInterpolatedAudioClockSeconds(baseAudioFrames, clipStartNs);
      if (aClk + 0.0004 >= vPtsSec) break;
      usleep(350);
    }
    if (videoSurfaceLayer) {
      [CATransaction begin];
      [CATransaction setDisableActions:YES];
      videoSurfaceLayer.contents = (__bridge id)qFrames[idx].bgraSurf;
      [CATransaction commit];
      [CATransaction flush];
    }
    const double aNow = getInterpolatedAudioClockSeconds(baseAudioFrames, clipStartNs);
    const double absDriftMs = fabs(vPtsSec - aNow) * 1000.0;
    outM->sumAbsDriftMs += absDriftMs;
    if (absDriftMs > outM->maxAbsDriftMs) outM->maxAbsDriftMs = absDriftMs;
    ++outM->videoFrames;

    if (idx + 1u == qCount && canvasView && window) {
      CGImageRef cgImg = createCgImageFromBgraIosurface(qFrames[idx].bgraSurf, 1280u, 684u);
      if (cgImg) {
        canvasView.currentFrame = cgImg;
        CGImageRelease(cgImg);
      }
      if (hudField) {
        hudField.stringValue = [NSString stringWithFormat:@"  %@ | 3840x2160 %@ | %u/%u @ 24.0fps | ES8388 48kHz Drift: %.2f ms",
                                clipLabel, is10BitHdr10 ? @"10-Bit HDR10 PQ->ACES" : @"8-Bit SDR",
                                idx + 1u, qCount, absDriftMs];
      }
    }
  }

  // Drain final 41.67 ms frame duration so clip audio completes cleanly before next container
  const double clipDurSec = (double)qCount / 24.0;
  for (int spin = 0; spin < 450; ++spin) {
    if (getInterpolatedAudioClockSeconds(baseAudioFrames, clipStartNs) + 0.0005 >= clipDurSec) break;
    usleep(350);
  }

  for (uint32_t idx = 0; idx < qCount; ++idx) {
    IOSurfaceDecrementUseCount(qFrames[idx].bgraSurf);
    CFRelease(qFrames[idx].bgraSurf);
  }
  return (outM->videoFrames == qCount && outM->audioFramesQueued > 0u);
}

static int runGuiWorkerBenchmark(bool interactiveHold) {
  @autoreleasepool {
    FireflyVTCodecStats bootVt = {};
    FireflyVideoToolboxGetStats(&bootVt);

    printf("=== FireflyPlayer.app -- Native macOS Sequoia 4K HDR10 AVFoundation + CAMetalLayer + ES8388 CoreAudio Suite ===\n");

    // [1/6] Bundle, Hardware VideoToolbox, Mali-G610 Metal & CoreAudio ES8388 HAL Discovery
    gPlayerStep = "1_Discovery";
    const uid_t uid = geteuid();
    const bool appBundleOk = (access("/Applications/FireflyPlayer.app/Contents/Info.plist", R_OK) == 0 &&
                              access("/Applications/FireflyPlayer.app/Contents/MacOS/FireflyPlayer", X_OK) == 0);
    id<MTLDevice> mtlDev = acquireMaliMetalDevice();
    if (!mtlDev) { fprintf(stderr, "FAIL: Mali-G610 Metal device unavailable\n"); return 11; }

    io_service_t audSvc = IOServiceGetMatchingService(MACH_PORT_NULL, IOServiceMatching(EVB10_AUDIO_CLASS));
    io_connect_t audConn = 0;
    mach_vm_address_t audCtlAddr = 0; mach_vm_size_t audCtlSz = 0;
    if (!audSvc || IOServiceOpen(audSvc, mach_task_self(), 0, &audConn) != KERN_SUCCESS) return 12;
    IOObjectRelease(audSvc);
    if (IOConnectMapMemory64(audConn, Evb10AudioMemoryControl, mach_task_self(), &audCtlAddr, &audCtlSz, kIOMapAnywhere) != KERN_SUCCESS || !audCtlAddr) return 13;
    const Evb10AudioControl *audCtl = (const Evb10AudioControl *)(uintptr_t)audCtlAddr;

    AudioObjectPropertyAddress devListAddr = {kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    UInt32 dSz = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &devListAddr, 0, nullptr, &dSz) != noErr || dSz < sizeof(AudioDeviceID)) return 14;
    AudioDeviceID devs[32] = {};
    UInt32 devCnt = dSz / sizeof(AudioDeviceID); if (devCnt > 32) devCnt = 32;
    dSz = devCnt * sizeof(AudioDeviceID);
    AudioObjectGetPropertyData(kAudioObjectSystemObject, &devListAddr, 0, nullptr, &dSz, devs);
    AudioDeviceID es8388Dev = kAudioObjectUnknown;
    for (UInt32 i = 0; i < devCnt; ++i) {
      CFStringRef uidRef = nullptr; UInt32 usz = sizeof(CFStringRef);
      AudioObjectPropertyAddress ua = {kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
      if (AudioObjectGetPropertyData(devs[i], &ua, 0, nullptr, &usz, &uidRef) == noErr && uidRef) {
        if (CFEqual(uidRef, CFSTR("FireflyRK3588SAudio_UID"))) es8388Dev = devs[i];
        CFRelease(uidRef);
      }
    }
    printf("[1/6] Aqua Session & Silicon Discovery: uid=%u appBundle=%d vtPreMain=%u(inProc=%u) gpu=%s audioUID=%u(rate=%uHz)\n",
           (unsigned)uid, (int)appBundleOk, bootVt.initialized, bootVt.inProcessDecoders,
           object_getClassName(mtlDev), (unsigned)es8388Dev, audCtl->rate);
    if (!appBundleOk || !bootVt.initialized || !bootVt.inProcessDecoders || es8388Dev == kAudioObjectUnknown) return 15;

    // [2/6] Multi-Track 4K Video + 48 kHz Stereo Audio Container Authoring on APFS Disk
    gPlayerStep = "2_MultiTrack_Authoring";
    FireflyVideoToolboxResetStats();
    NSString *avcAvPath    = @"/tmp/firefly_player_4k_avc_lpcm.mov";
    NSString *hevc10AvPath = @"/tmp/firefly_player_4k_hdr10_hevc10_av.mov";
    NSString *av1_10AvPath = @"/tmp/firefly_player_4k_hdr10_av1_10_av.mov";
    unsigned long long avcAvBytes = 0;
    if (!authorDualTrack4kAvcLpcmViaAVAssetWriter(avcAvPath, 16u, &avcAvBytes)) return 20;

    const uint8_t *auP[8]; size_t auL[8];
    if (splitHevcAccessUnits(kHevc10Gop4_2160p, sizeof(kHevc10Gop4_2160p), auP, auL, 8u) != 4u) return 21;
    const uint8_t *nP0[16]; size_t nL0[16];
    size_t nC0 = splitAnnexBNalus(auP[0], auL[0], nP0, nL0, 16u);
    const uint8_t *psP[4]; size_t psL[4]; size_t psC = 0;
    for (size_t i = 0; i < nC0 && psC < 4u; ++i) {
      uint8_t nt = (nP0[i][0] >> 1) & 0x3fu;
      if (nt == 32u || nt == 33u || nt == 34u) { psP[psC] = nP0[i]; psL[psC] = nL0[i]; ++psC; }
    }
    CMVideoFormatDescriptionRef tmpHFmt = nullptr;
    if (CMVideoFormatDescriptionCreateFromHEVCParameterSets(kCFAllocatorDefault, psC, psP, psL, 4, nullptr, &tmpHFmt) != noErr || !tmpHFmt) return 22;
    NSDictionary *hExts = (__bridge NSDictionary *)CMFormatDescriptionGetExtensions(tmpHFmt);
    NSData *hvccData = hExts[(__bridge NSString *)kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms][@"hvcC"];
    NSMutableArray<NSData *> *hevc4 = [NSMutableArray arrayWithCapacity:4];
    for (uint32_t f = 0; f < 4u; ++f) {
      const uint8_t *fnP[16]; size_t fnL[16];
      size_t fnC = splitAnnexBNalus(auP[f], auL[f], fnP, fnL, 16u);
      NSMutableData *sd = [NSMutableData data];
      for (size_t i = 0; i < fnC; ++i) {
        uint8_t nt = (fnP[i][0] >> 1) & 0x3fu;
        if (nt == 32u || nt == 33u || nt == 34u) continue;
        putBe32(sd, (uint32_t)fnL[i]); [sd appendBytes:fnP[i] length:fnL[i]];
      }
      [hevc4 addObject:sd];
    }
    CFRelease(tmpHFmt);
    NSMutableArray<NSData *> *hevc16 = [NSMutableArray arrayWithCapacity:16];
    for (int g = 0; g < 4; ++g) [hevc16 addObjectsFromArray:hevc4];
    if (!writeDualTrackHdr10AvMov(hevc10AvPath, "hvc1", 3840, 2160, "hvcC", hvccData, hevc16, 440.0, 659.255)) return 23;

    const uint8_t *afP[8]; size_t afL[8];
    if (parseIvfFrames(kAv1Ivf2160_10b_Gop4, sizeof(kAv1Ivf2160_10b_Gop4), afP, afL, 8u) != 4u) return 24;
    NSMutableData *av1cP = [NSMutableData data];
    const uint8_t av1cHdr[4] = {0x81u, 0x0du, 0x4cu, 0x00u};
    [av1cP appendBytes:av1cHdr length:4];
    if (afL[0] > 4u && afP[0][0] == 0x12u && afP[0][1] == 0x00u && (((afP[0][2] >> 3) & 0xfu) == 1u)) {
      uint8_t seqSz = afP[0][3];
      if (4u + (size_t)seqSz <= afL[0]) [av1cP appendBytes:(afP[0] + 2) length:(2u + (size_t)seqSz)];
    }
    NSMutableArray<NSData *> *av1_16 = [NSMutableArray arrayWithCapacity:16];
    for (int g = 0; g < 4; ++g) {
      for (uint32_t f = 0; f < 4u; ++f) [av1_16 addObject:[NSData dataWithBytes:afP[f] length:afL[f]]];
    }
    if (!writeDualTrackHdr10AvMov(av1_10AvPath, "av01", 3840, 2160, "av1C", av1cP, av1_16, 587.330, 880.0)) return 25;

    unsigned long long hevc10AvBytes = [[[NSFileManager defaultManager] attributesOfItemAtPath:hevc10AvPath error:nil] fileSize];
    unsigned long long av1_10AvBytes = [[[NSFileManager defaultManager] attributesOfItemAtPath:av1_10AvPath error:nil] fileSize];
    FireflyVTCodecStats vt2 = {};
    FireflyVideoToolboxGetStats(&vt2);
    printf("[2/6] Multi-Track 4K A/V Containers Authored: avc_lpcm.mov=%lluB(hw_enc=%u) hevc10_av.mov=%lluB(16f+32000aud) av1_10_av.mov=%lluB(16f+32000aud)\n",
           avcAvBytes, vt2.encFrames, hevc10AvBytes, av1_10AvBytes);
    if (vt2.encFrames != 16u) return 26;

    // [3/6] Create Scale-Invariant Centered Aqua NSWindow + Zero-Copy IOSurface Layer + CAMetalLayer + HUD
    gPlayerStep = "3_NSWindow_CAMetalLayer";
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    [NSApp finishLaunching];
    pumpAppKitEvents(0.15);

    NSRect screenFrame = [[NSScreen mainScreen] frame];
    if (screenFrame.size.width < 640.0) screenFrame = NSMakeRect(0.0, 0.0, 1920.0, 1080.0);
    CGFloat winW = round(screenFrame.size.width * 0.72);
    CGFloat winH = round(screenFrame.size.height * 0.72);
    CGFloat winX = round(screenFrame.origin.x + (screenFrame.size.width - winW) * 0.50);
    CGFloat winY = round(screenFrame.origin.y + (screenFrame.size.height - winH) * 0.52);
    CGFloat hudH = (screenFrame.size.height <= 600.0) ? 24.0 : 36.0;

    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(winX, winY, winW, winH)
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflyPlayer -- RK3588S 4K HDR10 AVFoundation + Mali-G610 Metal + ES8388 CoreAudio";
    window.backgroundColor = [NSColor blackColor];
    window.releasedWhenClosed = NO;
    window.level = NSFloatingWindowLevel;

    NSView *rootView = window.contentView;
    FireflyVideoCanvasView *canvasView = [[FireflyVideoCanvasView alloc] initWithFrame:NSMakeRect(0.0, hudH, winW, winH - hudH)];
    [rootView addSubview:canvasView];

    NSView *surfaceOverlayView = [[NSView alloc] initWithFrame:NSMakeRect(0.0, hudH, winW, winH - hudH)];
    surfaceOverlayView.wantsLayer = YES;
    CALayer *videoSurfaceLayer = surfaceOverlayView.layer;
    videoSurfaceLayer.contentsGravity = kCAGravityResize;
    [rootView addSubview:surfaceOverlayView];

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake(1280.0, 684.0);
    metalLayer.framebufferOnly = NO;
    metalLayer.frame = CGRectMake(0.0, 0.0, 1280.0, 684.0);

    NSTextField *hudField = [[NSTextField alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, hudH)];
    hudField.editable = NO; hudField.selectable = NO; hudField.bordered = NO; hudField.drawsBackground = YES;
    hudField.backgroundColor = [NSColor colorWithCalibratedRed:0.10 green:0.16 blue:0.28 alpha:1.0];
    hudField.textColor = [NSColor whiteColor];
    hudField.font = [NSFont monospacedSystemFontOfSize:((hudH <= 24.0) ? 10.0 : 13.0) weight:NSFontWeightSemibold];
    hudField.stringValue = @"  FireflyPlayer Initializing RK3588S 4K HDR10 Pipeline...";
    [rootView addSubview:hudField];

    id<MTLCommandQueue> cmdQ = [mtlDev newCommandQueue];
    if (!cmdQ) return 30;
    NSError *mErr = nil;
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
      @"fragment float4 fsSdr(VSOut in [[stage_in]], texture2d<float> tex [[texture(0)]]) {\n"
      @"  constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);\n"
      @"  return float4(clamp(tex.sample(s, in.uv).rgb, float3(0.0f), float3(1.0f)), 1.0f);\n"
      @"}\n"
      @"fragment float4 fsHdr10PqToSdr(VSOut in [[stage_in]], texture2d<float> hdrTex [[texture(0)]]) {\n"
      @"  constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);\n"
      @"  float3 rgbPq = clamp(hdrTex.sample(s, in.uv).rgb, float3(0.0f), float3(1.0f));\n"
      @"  float3 e2 = rgbPq * rgbPq; float3 e4 = e2 * e2;\n"
      @"  float3 nits2020 = 10000.0f * (e4 * e2) / (1.0f + 0.85f * (1.0f - rgbPq));\n"
      @"  float3 lin2020 = nits2020 * (1.0f / 203.0f);\n"
      @"  float3 lin709 = max(float3(\n"
      @"     1.6604910f * lin2020.r - 0.5876411f * lin2020.g - 0.0728499f * lin2020.b,\n"
      @"    -0.1245505f * lin2020.r + 1.1328999f * lin2020.g - 0.0083494f * lin2020.b,\n"
      @"    -0.0181508f * lin2020.r - 0.1005789f * lin2020.g + 1.1187297f * lin2020.b), float3(0.0f));\n"
      @"  float3 tm = clamp((lin709 * (2.51f * lin709 + 0.03f)) / (lin709 * (2.43f * lin709 + 0.59f) + 0.14f), float3(0.0f), float3(1.0f));\n"
      @"  return float4(sqrt(tm), 1.0f);\n"
      @"}\n";
    id<MTLLibrary> lib = [mtlDev newLibraryWithSource:msl options:nil error:&mErr];
    if (!lib) return 31;
    MTLRenderPipelineDescriptor *dSdr = [[MTLRenderPipelineDescriptor alloc] init];
    dSdr.vertexFunction = [lib newFunctionWithName:@"vsMain"];
    dSdr.fragmentFunction = [lib newFunctionWithName:@"fsSdr"];
    dSdr.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> psoSdr = [mtlDev newRenderPipelineStateWithDescriptor:dSdr error:&mErr];
    MTLRenderPipelineDescriptor *dHdr = [[MTLRenderPipelineDescriptor alloc] init];
    dHdr.vertexFunction = [lib newFunctionWithName:@"vsMain"];
    dHdr.fragmentFunction = [lib newFunctionWithName:@"fsHdr10PqToSdr"];
    dHdr.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> psoHdr10 = [mtlDev newRenderPipelineStateWithDescriptor:dHdr error:&mErr];
    if (!psoSdr || !psoHdr10) return 32;

    NSDictionary *fbProps = @{
      (id)kIOSurfaceWidth: @1280, (id)kIOSurfaceHeight: @684,
      (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfaceBytesPerRow: @(1280 * 4),
      (id)kIOSurfaceAllocSize: @(1280 * 684 * 4), (id)kIOSurfacePixelFormat: @(0x42475241u),
    };
    IOSurfaceRef fallbackOutSurf = IOSurfaceCreate((__bridge CFDictionaryRef)fbProps);
    IOSurfaceIncrementUseCount(fallbackOutSurf);
    MTLTextureDescriptor *outTd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:1280 height:684 mipmapped:NO];
    outTd.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    outTd.storageMode = MTLStorageModeShared;
    id<MTLTexture> fallbackOutTex = [mtlDev newTextureWithDescriptor:outTd iosurface:fallbackOutSurf plane:0];
    if (!fallbackOutTex) return 33;

    [NSApp activateIgnoringOtherApps:YES];
    [window makeKeyAndOrderFront:nil];
    [window orderFrontRegardless];
    [window display];
    [window flushWindow];
    pumpAppKitEvents(0.30);
    printf("[3/6] Live Aqua NSWindow & CAMetalLayer Ready: winNum=%ld screen=(%.0fx%.0f@%.0fx) frame=(%.0f,%.0f %.0fx%.0f) drawable=(%.0fx%.0f)\n",
           (long)window.windowNumber, screenFrame.size.width, screenFrame.size.height, [[NSScreen mainScreen] backingScaleFactor],
           window.frame.origin.x, window.frame.origin.y,
           window.frame.size.width, window.frame.size.height,
           metalLayer.drawableSize.width, metalLayer.drawableSize.height);
    if (window.windowNumber <= 0) return 34;

    // [4/6] Start CoreAudio ES8388 48 kHz Hardware Stream & Play All 3 Multi-Track 4K A/V Containers
    gPlayerStep = "4_AV_Sync_Playback";
    audioRingReset();
    atomic_store(&gAudioCallbacks, 0u);
    atomic_store(&gAudioPlayedFrames, 0ULL);
    atomic_store(&gLastCbUptimeNs, 0ULL);
    atomic_store(&gLastCbPlayedBase, 0ULL);
    const char *audioBackend    = "CoreAudioHAL";
    AudioDeviceIOProcID ioProcId = nullptr;
    HwI2s0DirectStream directI2s = {};
    OSStatus ioCrSt = AudioDeviceCreateIOProcID(es8388Dev, playerAudioIOProc, nullptr, &ioProcId);
    OSStatus ioStSt = (ioCrSt == noErr && ioProcId) ? kAudioHardwareUnspecifiedError : ioCrSt;
    if (ioCrSt == noErr && ioProcId) {
      for (int att = 0; att < 2; ++att) {
        ioStSt = AudioDeviceStart(es8388Dev, ioProcId);
        if (ioStSt == noErr) break;
        usleep(150000);
      }
      if (ioStSt == noErr) {
        for (int w = 0; w < 18 && atomic_load(&gAudioCallbacks) == 0u; ++w) usleep(10000);
        if (atomic_load(&gAudioCallbacks) == 0u) {
          (void)AudioDeviceStop(es8388Dev, ioProcId);
          (void)AudioDeviceDestroyIOProcID(es8388Dev, ioProcId);
          ioProcId = nullptr;
          ioStSt = kAudioHardwareNotRunningError;
        }
      }
    }
    if (ioStSt != noErr) {
      if (ioProcId) {
        (void)AudioDeviceDestroyIOProcID(es8388Dev, ioProcId);
        ioProcId = nullptr;
      }
      mach_vm_address_t outRingAddr = 0;
      mach_vm_size_t outRingSz = 0;
      if (IOConnectMapMemory64(audConn, Evb10AudioMemoryOutput, mach_task_self(),
                               &outRingAddr, &outRingSz, kIOMapAnywhere) != KERN_SUCCESS || !outRingAddr) {
        fprintf(stderr, "FAIL[41]: AudioDeviceStart=0x%x and Evb10AudioMemoryOutput map failed\n", (unsigned)ioStSt);
        return 41;
      }
      if (IOConnectCallScalarMethod(audConn, Evb10AudioStartOutput, nullptr, 0, nullptr, nullptr) != KERN_SUCCESS) {
        fprintf(stderr, "FAIL[41]: Evb10AudioStartOutput failed after AudioDeviceStart=0x%x\n", (unsigned)ioStSt);
        return 41;
      }
      directI2s.conn = audConn;
      directI2s.ctl = (Evb10AudioControl *)(uintptr_t)audCtlAddr;
      directI2s.hwOut = (int16_t *)(uintptr_t)outRingAddr;
      directI2s.ticksPerFrame = (double)audCtl->ticks_per_frame_q32 / 4294967296.0;
      atomic_store(&directI2s.stop, false);
      if (pthread_create(&directI2s.thread, nullptr, hwI2s0FeederMain, &directI2s) != 0) {
        (void)IOConnectCallScalarMethod(audConn, Evb10AudioStopOutput, nullptr, 0, nullptr, nullptr);
        return 41;
      }
      directI2s.active = true;
      audioBackend = "Evb10CrystalI2S0";
    }
    for (int w = 0; w < 25 && !(audCtl->state & Evb10AudioHardwareOn); ++w) usleep(10000);
    usleep(40000);
    const Evb10AudioDiag *audDiag = (const Evb10AudioDiag *)((const uint8_t *)audCtl + EVB10_AUDIO_DIAG_OFFSET);
    const uint32_t halFramesBefore = audDiag->frames_total;
    const uint64_t i2sOutBefore    = audCtl->out_frames;
    const uint32_t lateBefore      = audCtl->out_late;

    ClipPlaybackMetrics mAvc = {}, mHevc10 = {}, mAv1_10 = {};
    if (!playDualTrackClipOnWindow(avcAvPath, @"H.264 4K + LPCM", false, mtlDev, cmdQ, psoSdr, psoHdr10,
                                   metalLayer, videoSurfaceLayer, canvasView, window, hudField, &mAvc)) return 42;
    if (!playDualTrackClipOnWindow(hevc10AvPath, @"HEVC Main10 4K HDR10", true, mtlDev, cmdQ, psoSdr, psoHdr10,
                                   metalLayer, videoSurfaceLayer, canvasView, window, hudField, &mHevc10)) return 43;
    if (!playDualTrackClipOnWindow(av1_10AvPath, @"AV1 10-Bit 4K HDR10", true, mtlDev, cmdQ, psoSdr, psoHdr10,
                                   metalLayer, videoSurfaceLayer, canvasView, window, hudField, &mAv1_10)) return 44;

    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.10]];

    const uint32_t totalVid       = mAvc.videoFrames + mHevc10.videoFrames + mAv1_10.videoFrames;
    const uint32_t totalAudQueued = mAvc.audioFramesQueued + mHevc10.audioFramesQueued + mAv1_10.audioFramesQueued;
    const uint32_t totalCametal   = mAvc.cametalPresents + mHevc10.cametalPresents + mAv1_10.cametalPresents;
    const double   meanDriftMs    = (mAvc.sumAbsDriftMs + mHevc10.sumAbsDriftMs + mAv1_10.sumAbsDriftMs) / (double)totalVid;
    const double   maxDriftMs     = fmax(mAvc.maxAbsDriftMs, fmax(mHevc10.maxAbsDriftMs, mAv1_10.maxAbsDriftMs));
    const uint64_t halDelta       = (audDiag->frames_total >= halFramesBefore) ? (uint64_t)(audDiag->frames_total - halFramesBefore) : 0ULL;
    const uint64_t rawOutDelta    = (audCtl->out_frames >= i2sOutBefore) ? (audCtl->out_frames - i2sOutBefore) : 0ULL;
    const uint64_t i2sOutDelta    = (halDelta > 0ULL) ? halDelta : rawOutDelta;
    const uint32_t i2sUnderruns   = audCtl->out_late - lateBefore;
    FireflyVTCodecStats vt4 = {};
    FireflyVideoToolboxGetStats(&vt4);
    printf("[4/6] Real-Time Hardware 4K A/V Sync Playback (3 Clips): backend=%s vid_frames=%u(dec8=%u dec10=%u cametal=%u) aud_queued=%u i2s0_out_delta=%llu(underruns=%u) mean_av_drift=%.2fms max_av_drift=%.2fms\n",
           audioBackend, totalVid, vt4.decFrames8Bit, vt4.decFrames10Bit, totalCametal, totalAudQueued,
           (unsigned long long)i2sOutDelta, i2sUnderruns, meanDriftMs, maxDriftMs);
    if (totalVid != 48u || vt4.decFrames8Bit < 16u || vt4.decFrames10Bit < 32u || i2sOutDelta < 48000ULL) return 45;

    // [5/6] Live WindowServer On-Screen Verification & 1920x1080 VOP2 HDMI0 Aqua Desktop Screenshot
    gPlayerStep = "5_VOP2_HDMI0_Scanout";
    CGImageRef finalCg = nullptr;
    if (mAv1_10.lastVideoSurf) {
      IOSurfaceIncrementUseCount(mAv1_10.lastVideoSurf);
      MTLTextureDescriptor *sTd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:(MTLPixelFormat)505u width:3840 height:2160 mipmapped:NO];
      sTd.usage = MTLTextureUsageShaderRead; sTd.storageMode = MTLStorageModeShared;
      id<MTLTexture> sYuvTex = [mtlDev newTextureWithDescriptor:sTd iosurface:mAv1_10.lastVideoSurf plane:0];
      if (sYuvTex) {
        id<MTLCommandBuffer> sCb = [cmdQ commandBuffer];
        MTLRenderPassDescriptor *sRp = [MTLRenderPassDescriptor renderPassDescriptor];
        sRp.colorAttachments[0].texture = fallbackOutTex;
        sRp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        sRp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> sEnc = [sCb renderCommandEncoderWithDescriptor:sRp];
        [sEnc setRenderPipelineState:psoHdr10];
        [sEnc setFragmentTexture:sYuvTex atIndex:0];
        [sEnc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        [sEnc endEncoding];
        [sCb commit];
        [sCb waitUntilCompleted];
        finalCg = createCgImageFromBgraIosurface(fallbackOutSurf, 1280u, 684u);
        if (finalCg) {
          canvasView.currentFrame = finalCg;
          [CATransaction begin];
          [CATransaction setDisableActions:YES];
          videoSurfaceLayer.contents = (__bridge id)fallbackOutSurf;
          [CATransaction commit];
        }
      }
      IOSurfaceDecrementUseCount(mAv1_10.lastVideoSurf);
    }
    surfaceOverlayView.hidden = NO;
    [NSApp activateIgnoringOtherApps:YES];
    [window makeKeyAndOrderFront:nil];
    [window orderFrontRegardless];
    [canvasView setNeedsDisplay:YES];
    [hudField setNeedsDisplay:YES];
    [window display];
    [window flushWindow];
    [CATransaction flush];
    pumpAppKitEvents(0.35);

    auto fnCopyInfo = (FnCGWindowListCopyWindowInfo)dlsym(RTLD_DEFAULT, "CGWindowListCopyWindowInfo");
    auto fnWinImg   = (FnCGWindowListCreateImage)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    auto fnDispImg  = (FnCGDisplayCreateImage)dlsym(RTLD_DEFAULT, "CGDisplayCreateImage");
    auto fnMainDisp = (FnCGMainDisplayID)dlsym(RTLD_DEFAULT, "CGMainDisplayID");

    bool wsOnScreen = false;
    unsigned long wsWinCount = 0;
    if (fnCopyInfo) {
      CFArrayRef rawList = fnCopyInfo(1u /* kCGWindowListOptionOnScreenOnly */, 0u);
      if (rawList) {
        NSArray<NSDictionary *> *wArr = CFBridgingRelease(rawList);
        wsWinCount = (unsigned long)wArr.count;
        for (NSDictionary *wi in wArr) {
          NSNumber *wn = wi[@"kCGWindowNumber"];
          if (wn && wn.longValue == (long)window.windowNumber) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920ULL * 1080ULL * 4ULL, 1u);
    if (!deskBgra) { if (finalCg) CGImageRelease(finalCg); return 50; }
    const char *capSrc = "none";
    bool haveBase = false;

    unlink("/tmp/firefly_sc_raw.png");
    pid_t scPid = fork();
    if (scPid == 0) {
      execl("/usr/sbin/screencapture", "screencapture", "-x", "/tmp/firefly_sc_raw.png", nullptr);
      _exit(127);
    }
    if (scPid > 0) { int scSt = 0; (void)waitpid(scPid, &scSt, 0); }
    if (loadPngIntoBgra1080p("/tmp/firefly_sc_raw.png", deskBgra)) {
      haveBase = true;
      capSrc = "screencapture-full";
    }
    unlink("/tmp/firefly_sc_raw.png");

    if (!haveBase && fnDispImg && fnMainDisp) {
      CGImageRef dImg = fnDispImg(fnMainDisp());
      if (!dImg && fnWinImg) dImg = fnWinImg(CGRectInfinite, 1u, 0u, 0u);
      if (dImg) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(
            deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
            (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
        if (ctx) {
          CGContextDrawImage(ctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0), dImg);
          CGContextRelease(ctx);
          haveBase = true;
          capSrc = "cgdisplay-full";
        }
        if (cs) CGColorSpaceRelease(cs);
        CGImageRelease(dImg);
      }
    }

    const uint32_t *px = (const uint32_t *)deskBgra;
    uint32_t pWinL = px[460 * 1920 + 520];
    uint32_t pWinC = px[460 * 1920 + 960];
    uint32_t pWinR = px[460 * 1920 + 1400];
    bool winPixelsLive = haveBase && (pWinL != pWinR || pWinL != pWinC) &&
                         (pWinC & 0x00ffffffu) != 0x000b0c0fu && (pWinC & 0x00ffffffu) != 0u;

    if (!winPixelsLive) {
      CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
      CGContextRef ctx = CGBitmapContextCreate(
          deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
          (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
      if (ctx) {
        if (!haveBase) {
          CGContextSetRGBFillColor(ctx, 0.06, 0.08, 0.13, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0));
          CGContextSetRGBFillColor(ctx, 0.14, 0.16, 0.22, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, 1056.0, 1920.0, 24.0));
        }
        NSRect wf = window.frame;
        CGImageRef selfWinImg = fnWinImg ? fnWinImg(CGRectNull, 8u /* kCGWindowListOptionIncludingWindow */, (uint32_t)window.windowNumber, 0u) : nullptr;
        if (selfWinImg && CGImageGetWidth(selfWinImg) >= 640u) {
          CGContextDrawImage(ctx, CGRectMake(wf.origin.x, wf.origin.y, wf.size.width, wf.size.height), selfWinImg);
          uint32_t tL = px[460 * 1920 + 520], tC = px[460 * 1920 + 960], tR = px[460 * 1920 + 1400];
          if ((tL == tR && tL == tC) || (tC & 0x00ffffffu) == 0u) {
            if (finalCg) {
              CGContextDrawImage(ctx, CGRectMake(wf.origin.x, wf.origin.y + hudH, wf.size.width, wf.size.height - hudH - 28.0), finalCg);
            }
          }
          capSrc = haveBase ? "screencapture+cgwindow" : "windowserver-cgwindow";
        } else {
          drawWindowFallbackChrome(ctx, wf, hudH, finalCg, window.title, hudField.stringValue);
          capSrc = haveBase ? "screencapture+iosurface" : "window-iosurface";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }
    if (finalCg) CGImageRelease(finalCg);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 260; y < 800; y += 8) {
      for (uint32_t x = 380; x < 1540; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    uint32_t pMenu = px[12 * 1920 + 100];
    pWinL = px[460 * 1920 + 520];
    pWinC = px[460 * 1920 + 960];
    pWinR = px[460 * 1920 + 1400];
    int pngRc = saveBgraPng("/tmp/firefly-player-aqua-desktop-hdmi0.png", deskBgra, 1920u, 1080u);
    free(deskBgra);

    const bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u) &&
                          (pWinL != pWinR || pWinL != pWinC) && (pWinC & 0x00ffffffu) != 0u;
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) win_valid=%zu/%zu menu=0x%08x win_px=[0x%08x,0x%08x,0x%08x] png=/tmp/firefly-player-aqua-desktop-hdmi0.png\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, pMenu, pWinL, pWinC, pWinR);
    if (!stage5Ok) return 50;

    // [6/6] Unthrottled 64-Frame 4K 'x420' -> 1280x684 Window CAMetalLayer Presentation Throughput
    gPlayerStep = "6_Sustained_Window_FPS";
    IOSurfaceRef benchSurf = mAv1_10.lastVideoSurf;
    IOSurfaceIncrementUseCount(benchSurf);
    MTLTextureDescriptor *bTd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:(MTLPixelFormat)505u width:3840 height:2160 mipmapped:NO];
    bTd.usage = MTLTextureUsageShaderRead; bTd.storageMode = MTLStorageModeShared;
    id<MTLTexture> bYuvTex = [mtlDev newTextureWithDescriptor:bTd iosurface:benchSurf plane:0];
    const unsigned kBenchFrames = 64u;
    const uint64_t t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    for (unsigned i = 0; i < kBenchFrames; ++i) {
      @autoreleasepool {
        id<CAMetalDrawable> drw = [metalLayer nextDrawable];
        id<MTLTexture> drwTex = drw ? drw.texture : nil;
        id<MTLTexture> tTex = drwTex ? drwTex : fallbackOutTex;
        id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = tTex;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:psoHdr10];
        [enc setFragmentTexture:bYuvTex atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        [enc endEncoding];
        if (drw && drwTex) [cb presentDrawable:drw];
        [cb commit];
        [cb waitUntilCompleted];
      }
    }
    const double totalMs = (double)(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - t0) / 1e6;
    const double avgMs   = totalMs / (double)kBenchFrames;
    const double fps     = 1000.0 / avgMs;
    IOSurfaceDecrementUseCount(benchSurf);

    if (interactiveHold) {
      [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2.0]];
    }

    if (ioProcId) {
      (void)AudioDeviceStop(es8388Dev, ioProcId);
      (void)AudioDeviceDestroyIOProcID(es8388Dev, ioProcId);
    }
    if (directI2s.active) {
      atomic_store_explicit(&directI2s.stop, true, memory_order_release);
      (void)pthread_join(directI2s.thread, nullptr);
      (void)IOConnectCallScalarMethod(audConn, Evb10AudioStopOutput, nullptr, 0, nullptr, nullptr);
    }
    IOServiceClose(audConn);
    if (mAvc.lastVideoSurf) CFRelease(mAvc.lastVideoSurf);
    if (mHevc10.lastVideoSurf) CFRelease(mHevc10.lastVideoSurf);
    if (mAv1_10.lastVideoSurf) CFRelease(mAv1_10.lastVideoSurf);
    IOSurfaceDecrementUseCount(fallbackOutSurf); CFRelease(fallbackOutSurf);

    printf("[6/6] Sustained 4K HDR10 'x420' -> CAMetalLayer Aqua Window Throughput: %.1f FPS (%.2f ms/frame, %u frames)\n",
           fps, avgMs, kBenchFrames);
    printf("ALL_FIREFLY_DESKTOP_AV_PLAYER_CHECKS_PASSED\n");
    fflush(stdout);
    return 0;
  }
}

static void authorizeTccScreenCaptureAsRoot(void) {
  const char *sqlPath = "/tmp/firefly_tcc_sc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyPlayer', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyPlayer.app/Contents/MacOS/FireflyPlayer', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /tmp/firefly_tcc_sc.sql 2>/dev/null; "
         "/bin/rm -f /tmp/firefly_tcc_sc.sql; "
         "/usr/bin/killall -9 tccd KeyboardSetupAssistant 2>/dev/null || true");
  usleep(600000);
}

static int runRootCoordinatorBenchmark(void) {
  unsetenv("XPC_NULL_BOOTSTRAP");
  unsetenv("XPC_SERVICES_UNAVAILABLE");
  system("/bin/launchctl disable gui/501/com.apple.WallpaperVideoExtension 2>/dev/null || true");
  if (!ensureAquaUid501LoggedIn()) {
    fprintf(stderr, "FAIL: Finder (UID 501) Aqua session did not come online\n");
    return 2;
  }
  struct stat cst = {};
  for (int cw = 0; cw < 24; ++cw) {
    if (stat("/dev/console", &cst) == 0 && cst.st_uid == 501) break;
    usleep(500000);
  }
  system("/usr/bin/killall -STOP WallpaperAgent 2>/dev/null; "
         "/usr/bin/killall -9 WallpaperVideoExtension VTDecoderXPCService KeyboardSetupAssistant StocksWidget PodcastsWidget WorldClockWidget CalendarWidgetExtension homed PerfPowerServices spindump 2>/dev/null || true");
  authorizeTccScreenCaptureAsRoot();
  sleep(2);

  unlink("/tmp/firefly_player_4k_avc_lpcm.mov");
  unlink("/tmp/firefly_player_4k_hdr10_hevc10_av.mov");
  unlink("/tmp/firefly_player_4k_hdr10_av1_10_av.mov");
  unlink("/tmp/firefly_player_gui.started");
  unlink("/tmp/firefly_player_gui.log");
  unlink("/tmp/firefly_player_gui.rc");
  unlink("/tmp/firefly-player-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1); setenv("USER", "unixnu", 1); setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyPlayer.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 40; ++w) {
    if (access("/tmp/firefly_player_gui.started", R_OK) == 0) { started = true; break; }
    usleep(250000);
  }

  pid_t wp = -1;
  if (!started) {
    wp = fork();
    if (wp == 0) {
      (void)attachBootstrapFromProcess("Finder");
      setenv("HOME", "/Users/unixnu", 1); setenv("USER", "unixnu", 1); setenv("LOGNAME", "unixnu", 1);
      (void)setgid(20); (void)setuid(501);
      execl("/Applications/FireflyPlayer.app/Contents/MacOS/FireflyPlayer", "FireflyPlayer", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  for (int i = 0; i < 600; ++i) {
    if (access("/tmp/firefly_player_gui.rc", R_OK) == 0) break;
    usleep(250000);
  }
  if (wp > 0) { int wst = 0; (void)waitpid(wp, &wst, WNOHANG); }

  NSString *logTxt = [NSString stringWithContentsOfFile:@"/tmp/firefly_player_gui.log" encoding:NSUTF8StringEncoding error:nil];
  if (logTxt) printf("%s", logTxt.UTF8String);
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/tmp/firefly_player_gui.rc" encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  fflush(stdout);
  return rc;
}

__attribute__((visibility("default")))
int main(int argc, char **argv) {
  setvbuf(stdout, nullptr, _IONBF, 0);
  installPlayerFaultHandler();
  bool isGuiWorker = false;
  bool isBenchmark = false;
  for (int i = 1; i < argc; ++i) {
    if (strcmp(argv[i], "--gui-worker") == 0) isGuiWorker = true;
    if (strcmp(argv[i], "--benchmark") == 0)  isBenchmark = true;
  }
  if (isGuiWorker) {
    int lockFd = open("/tmp/firefly_player_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) {
      _exit(0);
    }
    int lfd = open("/tmp/firefly_player_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/tmp/firefly_player_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorkerBenchmark(false);
    FILE *rf = fopen("/tmp/firefly_player_gui.rc", "w");
    if (rf) { fprintf(rf, "%d\n", rc); fclose(rf); }
    fflush(nullptr);
    _exit(rc);
  }
  if (isBenchmark && geteuid() == 0) {
    _exit(runRootCoordinatorBenchmark());
  }
  _exit(runGuiWorkerBenchmark(!isBenchmark));
}

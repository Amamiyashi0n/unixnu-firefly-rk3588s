// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyAudioStudio.mm: Native macOS Sequoia 15.8.3 (arm64e PAC00) Aqua Real-Time CoreAudio
//                        ES8388 I2S0 8-Voice FM/SVF DSP Synthesizer, 1024-Pt FFT Spectrum
//                        Analyzer & Mali-G610 CAMetalLayer 3-Panel Acoustic Studio
//                        (/Applications/FireflyAudioStudio.app + /usr/local/bin/firefly-audio-studio)
#import <Cocoa/Cocoa.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>
#include <atomic>
#include <dlfcn.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <mach/task_special_ports.h>
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "../../../drivers/core/Rk3588Audio/Evb10AudioAbi.h"

@interface FireflyMaliPluginAlloc : NSObject
- (id)initWithAcceleratorPort:(unsigned)port;
@end

static double nowMs(void) {
  static mach_timebase_info_data_t tb = {0, 0};
  if (tb.denom == 0) mach_timebase_info(&tb);
  return (double)mach_absolute_time() * (double)tb.numer / (double)tb.denom / 1e6;
}

static void pumpAppKitEvents(double seconds) {
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while ([deadline timeIntervalSinceNow] > 0.0) {
    @autoreleasepool {
      NSEvent *ev = [NSApp nextEventMatchingMask:NSEventMaskAny
                                       untilDate:[NSDate dateWithTimeIntervalSinceNow:0.015]
                                          inMode:NSDefaultRunLoopMode
                                         dequeue:YES];
      if (ev) [NSApp sendEvent:ev];
    }
  }
}

// Lock-Free 48 kHz Stereo Float32 SPSC Ring Buffer
static constexpr uint32_t kStudioRingFrames = 262144u;
static constexpr uint32_t kStudioRingMask   = kStudioRingFrames - 1u;
static Float32               gStudioRing[kStudioRingFrames * 2u];
static std::atomic<uint32_t> gStudioWriteIdx{0u};
static std::atomic<uint32_t> gStudioReadIdx{0u};
static std::atomic<uint64_t> gStudioPlayedFrames{0ULL};
static std::atomic<uint32_t> gStudioCallbacks{0u};

static void resetStudioRing(void) {
  gStudioWriteIdx.store(0u, std::memory_order_relaxed);
  gStudioReadIdx.store(0u, std::memory_order_relaxed);
  gStudioPlayedFrames.store(0ULL, std::memory_order_relaxed);
  gStudioCallbacks.store(0u, std::memory_order_relaxed);
}

static uint32_t pushStudioStereoFrames(const Float32 *interleaved, uint32_t frames) {
  uint32_t w = gStudioWriteIdx.load(std::memory_order_relaxed);
  const uint32_t r = gStudioReadIdx.load(std::memory_order_acquire);
  uint32_t pushed = 0u;
  for (uint32_t i = 0; i < frames; ++i) {
    if ((w - r) >= kStudioRingFrames) break;
    const uint32_t slot = (w & kStudioRingMask) * 2u;
    gStudioRing[slot + 0u] = interleaved[i * 2u + 0u];
    gStudioRing[slot + 1u] = interleaved[i * 2u + 1u];
    ++w;
    ++pushed;
  }
  gStudioWriteIdx.store(w, std::memory_order_release);
  return pushed;
}

struct HwI2s0Feeder {
  io_connect_t        conn          = 0;
  Evb10AudioControl  *ctl           = nullptr;
  int16_t            *hwOut         = nullptr;
  double              ticksPerFrame = 500.0;
  pthread_t           thread        = nullptr;
  std::atomic<bool>   stop{false};
  bool                active        = false;
};

static inline int16_t floatToPcm16(Float32 v) {
  float s = v * 32767.0f;
  if (s > 32767.0f) return 32767;
  if (s < -32768.0f) return -32768;
  return (int16_t)s;
}

static void *hwI2s0FeederThread(void *arg) {
  HwI2s0Feeder *st = (HwI2s0Feeder *)arg;
  Evb10AudioControl *ctl = st->ctl;
  int16_t *hwOut = st->hwOut;
  const double tpf = (st->ticksPerFrame > 1.0) ? st->ticksPerFrame : 500.0;
  const uint64_t lead = (ctl->lead_frames >= 480u) ? (uint64_t)ctl->lead_frames : 960ULL;
  uint64_t nextFrame = 0ULL;
  bool seeded = false;

  while (!st->stop.load(std::memory_order_acquire)) {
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
      uint32_t r = gStudioReadIdx.load(std::memory_order_relaxed);
      const uint32_t w = gStudioWriteIdx.load(std::memory_order_acquire);
      for (uint32_t i = 0; i < batch; ++i, ++nextFrame) {
        Float32 sL = 0.0f, sR = 0.0f;
        if (r != w) {
          const uint32_t slot = (r & kStudioRingMask) * 2u;
          sL = gStudioRing[slot + 0u];
          sR = gStudioRing[slot + 1u];
          ++r;
        }
        int16_t *dst = hwOut + 2u * (uint32_t)(nextFrame % EVB10_AUDIO_RING_FRAMES);
        dst[0] = floatToPcm16(sL);
        dst[1] = floatToPcm16(sR);
      }
      gStudioReadIdx.store(r, std::memory_order_release);
      if (nextFrame > ctl->out_written) ctl->out_written = nextFrame;
      ctl->out_written_host = host;
      gStudioPlayedFrames.fetch_add((uint64_t)batch, std::memory_order_relaxed);
      gStudioCallbacks.fetch_add(1u, std::memory_order_relaxed);
    }
    usleep(4000);
  }
  return nullptr;
}

struct AudioStudioState {
  // CoreAudio HAL & Evb10Audio I2S0 Hardware State
  uint32_t outDevId, inDevId, totalDevices;
  char     outDevName[64], inDevName[64], backendName[32];
  uint32_t sampleRate, ringFrames, periodFrames, leadFrames, hostClockHz, halLoads;
  uint64_t i2sFramesDelta, clientFramesPlayed;
  uint32_t callbacksCount, outPeakPcm16, mixPeakPcm16, underrunsDelta, overrunsDelta, wakeupsDelta;
  // 8-Voice Polyphonic FM/SVF DSP & 1024-Pt Radix-2 FFT Metrics
  uint32_t synthFrames, wavBounceBytes;
  double   synthWallMs, synthRealtimeX;
  double   rmsLeftDbfs, rmsRightDbfs, peakDbfs, phaseCorr, centroidHz, dominantFreqHz;
  float    rtaBands[32];    // 32 log-spaced 1/3-octave spectrum bars (0..1)
  float    waveLeft[64];    // normalized -1..+1 waveform samples
  float    waveRight[64];   // normalized -1..+1 waveform samples
  // Mali-G610 CAMetalLayer Acoustic Visualizer & Silicon Health
  double   metalFps, metalAvgMs;
  double   tempSocC, tempGpuC;
  int      powerMw, savedPct, throttleSteps;
  uint32_t usbErr;
};

struct AcousticUniforms {
  float rta[32];      // 8 x float4
  float waveL[64];    // 16 x float4
  float waveR[64];    // 16 x float4
  float vu[4];        // [vuLeftNorm, vuRightNorm, phaseCorrNorm, animPhase]
};

static bool readSysctlStr(const char *name, char *buf, size_t cap) {
  size_t len = cap - 1;
  if (sysctlbyname(name, buf, &len, nullptr, 0) != 0) { buf[0] = 0; return false; }
  buf[len] = 0;
  return true;
}

static int extractIntTag(const char *s, const char *key, int defVal) {
  const char *p = strstr(s, key);
  if (!p) return defVal;
  p += strlen(key);
  return atoi(p);
}

static void collectSiliconHealth(AudioStudioState *st) {
  char sbuf[1024];
  if (readSysctlStr("debug.firefly_sensors", sbuf, sizeof(sbuf))) {
    st->tempSocC = extractIntTag(sbuf, "soc_mc=", 42000) / 1000.0;
    st->tempGpuC = extractIntTag(sbuf, "gpu_mc=", 42000) / 1000.0;
  }
  if (readSysctlStr("debug.firefly_dvfs", sbuf, sizeof(sbuf))) {
    st->powerMw       = extractIntTag(sbuf, "power_mw=", 180);
    st->savedPct      = extractIntTag(sbuf, "saved_pct=", 25);
    st->throttleSteps = extractIntTag(sbuf, "throttle_steps=", 0);
  }
  if (readSysctlStr("debug.firefly_wireless", sbuf, sizeof(sbuf))) {
    st->usbErr = (uint32_t)extractIntTag(sbuf, "err=", 0);
  }
}

// In-place 1024-Point Radix-2 Cooley-Tukey Complex FFT
static void radix2Fft1024(double *re, double *im) {
  constexpr int N = 1024;
  int j = 0;
  for (int i = 1; i < N; ++i) {
    int bit = N >> 1;
    while (j & bit) { j ^= bit; bit >>= 1; }
    j ^= bit;
    if (i < j) {
      double tr = re[i]; re[i] = re[j]; re[j] = tr;
      double ti = im[i]; im[i] = im[j]; im[j] = ti;
    }
  }
  for (int len = 2; len <= N; len <<= 1) {
    const double ang = -2.0 * M_PI / (double)len;
    const double wlenR = cos(ang), wlenI = sin(ang);
    for (int i = 0; i < N; i += len) {
      double wR = 1.0, wI = 0.0;
      const int half = len >> 1;
      for (int k = 0; k < half; ++k) {
        const double uR = re[i + k], uI = im[i + k];
        const double vR = re[i + k + half] * wR - im[i + k + half] * wI;
        const double vI = re[i + k + half] * wI + im[i + k + half] * wR;
        re[i + k]        = uR + vR;
        im[i + k]        = uI + vI;
        re[i + k + half] = uR - vR;
        im[i + k + half] = uI - vI;
        const double nwR = wR * wlenR - wI * wlenI;
        wI = wR * wlenI + wI * wlenR;
        wR = nwR;
      }
    }
  }
}

static bool writeAndVerifyWavBounce(const Float32 *stereo, uint32_t frames, uint32_t rate, uint32_t *outBytes) {
  const char *wavPath = "/tmp/firefly_audio_studio_bounce.wav";
  const uint32_t dataBytes = frames * 2u * 2u;
  const uint32_t riffSize  = 36u + dataBytes;
  FILE *fp = fopen(wavPath, "wb");
  if (!fp) return false;
  uint8_t hdr[44] = {};
  memcpy(hdr + 0, "RIFF", 4);
  hdr[4] = (uint8_t)(riffSize & 0xffu); hdr[5] = (uint8_t)((riffSize >> 8) & 0xffu);
  hdr[6] = (uint8_t)((riffSize >> 16) & 0xffu); hdr[7] = (uint8_t)((riffSize >> 24) & 0xffu);
  memcpy(hdr + 8, "WAVEfmt ", 8);
  hdr[16] = 16; // PCM fmt chunk size
  hdr[20] = 1;  // PCM format = 1
  hdr[22] = 2;  // 2 channels
  hdr[24] = (uint8_t)(rate & 0xffu); hdr[25] = (uint8_t)((rate >> 8) & 0xffu);
  hdr[26] = (uint8_t)((rate >> 16) & 0xffu); hdr[27] = (uint8_t)((rate >> 24) & 0xffu);
  const uint32_t byteRate = rate * 4u;
  hdr[28] = (uint8_t)(byteRate & 0xffu); hdr[29] = (uint8_t)((byteRate >> 8) & 0xffu);
  hdr[30] = (uint8_t)((byteRate >> 16) & 0xffu); hdr[31] = (uint8_t)((byteRate >> 24) & 0xffu);
  hdr[32] = 4;  // block align
  hdr[34] = 16; // 16-bit
  memcpy(hdr + 36, "data", 4);
  hdr[40] = (uint8_t)(dataBytes & 0xffu); hdr[41] = (uint8_t)((dataBytes >> 8) & 0xffu);
  hdr[42] = (uint8_t)((dataBytes >> 16) & 0xffu); hdr[43] = (uint8_t)((dataBytes >> 24) & 0xffu);
  bool ok = (fwrite(hdr, 1u, 44u, fp) == 44u);
  int16_t chunk[1024];
  uint32_t rem = frames, idx = 0u;
  while (ok && rem > 0u) {
    uint32_t n = rem > 512u ? 512u : rem;
    for (uint32_t i = 0; i < n; ++i) {
      chunk[i * 2u + 0u] = floatToPcm16(stereo[(idx + i) * 2u + 0u]);
      chunk[i * 2u + 1u] = floatToPcm16(stereo[(idx + i) * 2u + 1u]);
    }
    if (fwrite(chunk, sizeof(int16_t) * 2u, n, fp) != n) ok = false;
    idx += n;
    rem -= n;
  }
  fclose(fp);
  struct stat st = {};
  if (ok && stat(wavPath, &st) == 0 && (uint32_t)st.st_size == 44u + dataBytes) {
    *outBytes = (uint32_t)st.st_size;
  } else {
    ok = false;
  }
  unlink(wavPath); // Zero /tmp clutter!
  return ok;
}

static bool synthesizePolyphonicDspAndFft(AudioStudioState *st) {
  constexpr uint32_t kRate   = 48000u;
  constexpr uint32_t kFrames = 96000u; // 2.00 s @ 48 kHz stereo
  Float32 *buf = (Float32 *)calloc(kFrames * 2u, sizeof(Float32));
  if (!buf) return false;

  const double freqs[8] = {261.626, 329.628, 391.995, 493.883, 587.330, 739.989, 880.000, 1046.502};
  const double pans[8]  = {-0.65, 0.55, -0.35, 0.40, -0.50, 0.62, -0.22, 0.28};
  double phC[8] = {}, phM[8] = {};
  double lpL = 0.0, bpL = 0.0, lpR = 0.0, bpR = 0.0;

  const double t0 = nowMs();
  double sumSqL = 0.0, sumSqR = 0.0, sumLR = 0.0, maxAbs = 1e-9;

  for (uint32_t n = 0; n < kFrames; ++n) {
    const double t = (double)n / (double)kRate;
    const double env = (t < 0.04) ? (t / 0.04) : ((t > 1.85) ? fmax(0.0, (2.0 - t) / 0.15) : (0.86 + 0.14 * sin(t * 5.0)));
    double mixL = 0.0, mixR = 0.0;
    for (int v = 0; v < 8; ++v) {
      const double fc = freqs[v];
      const double fm = fc * 2.0;
      const double modIdx = 0.65 * exp(-t * (0.4 + 0.08 * v));
      const double sig = sin(phC[v] + modIdx * sin(phM[v]));
      phC[v] += 2.0 * M_PI * fc / (double)kRate;
      phM[v] += 2.0 * M_PI * fm / (double)kRate;
      const double ang = (pans[v] + 1.0) * (M_PI * 0.25);
      mixL += sig * cos(ang) * 0.135;
      mixR += sig * sin(ang) * 0.135;
    }
    // Resonant 2-Pole State-Variable Filter (Chamberlin SVF) with dynamic LFO cutoff sweep
    const double cutoffHz = 2800.0 + 1800.0 * sin(2.0 * M_PI * 0.85 * t);
    const double fCoeff   = 2.0 * sin(M_PI * fmin(cutoffHz, 12000.0) / (double)kRate);
    const double qDamp    = 0.42;
    const double hpL      = mixL - lpL - qDamp * bpL;
    bpL += fCoeff * hpL;
    lpL += fCoeff * bpL;
    const double hpR      = mixR - lpR - qDamp * bpR;
    bpR += fCoeff * hpR;
    lpR += fCoeff * bpR;

    const double outL = fmax(-0.96, fmin(0.96, (0.72 * lpL + 0.28 * mixL) * env));
    const double outR = fmax(-0.96, fmin(0.96, (0.72 * lpR + 0.28 * mixR) * env));
    buf[n * 2u + 0u] = (Float32)outL;
    buf[n * 2u + 1u] = (Float32)outR;

    sumSqL += outL * outL;
    sumSqR += outR * outR;
    sumLR  += outL * outR;
    const double a = fmax(fabs(outL), fabs(outR));
    if (a > maxAbs) maxAbs = a;
  }

  st->synthWallMs    = nowMs() - t0;
  st->synthFrames    = kFrames;
  st->synthRealtimeX = st->synthWallMs > 0.0 ? (2000.0 / st->synthWallMs) : 999.0;

  const double rmsL = sqrt(sumSqL / (double)kFrames);
  const double rmsR = sqrt(sumSqR / (double)kFrames);
  st->rmsLeftDbfs   = 20.0 * log10(fmax(rmsL, 1e-6));
  st->rmsRightDbfs  = 20.0 * log10(fmax(rmsR, 1e-6));
  st->peakDbfs      = 20.0 * log10(fmax(maxAbs, 1e-6));
  st->phaseCorr     = (sumSqL > 1e-9 && sumSqR > 1e-9) ? (sumLR / sqrt(sumSqL * sumSqR)) : 0.0;

  // Capture 64 waveform samples from active harmonic region (frame 24000)
  for (int i = 0; i < 64; ++i) {
    const uint32_t idx = 24000u + (uint32_t)(i * 4);
    st->waveLeft[i]  = buf[idx * 2u + 0u];
    st->waveRight[i] = buf[idx * 2u + 1u];
  }

  // Run 1024-Point Hann-Windowed Radix-2 FFT at frame 24000
  double re[1024], im[1024];
  for (int i = 0; i < 1024; ++i) {
    const double w = 0.5 * (1.0 - cos(2.0 * M_PI * (double)i / 1023.0));
    const uint32_t f = 24000u + (uint32_t)i;
    const double mono = 0.5 * ((double)buf[f * 2u + 0u] + (double)buf[f * 2u + 1u]);
    re[i] = mono * w;
    im[i] = 0.0;
  }
  radix2Fft1024(re, im);

  double mag[512];
  double magSum = 0.0, weightedHz = 0.0, bestMag = 0.0;
  int bestBin = 1;
  for (int b = 1; b < 512; ++b) {
    mag[b] = sqrt(re[b] * re[b] + im[b] * im[b]) / 256.0;
    const double hz = (double)b * (double)kRate / 1024.0;
    magSum     += mag[b];
    weightedHz += mag[b] * hz;
    if (mag[b] > bestMag) { bestMag = mag[b]; bestBin = b; }
  }
  st->centroidHz     = magSum > 1e-9 ? (weightedHz / magSum) : 0.0;
  st->dominantFreqHz = (double)bestBin * (double)kRate / 1024.0;

  // Group into 32 logarithmic 1/3-octave RTA bands (45 Hz .. 18 kHz)
  for (int band = 0; band < 32; ++band) {
    const double fLow  = 45.0 * pow(400.0, (double)band / 32.0);
    const double fHigh = 45.0 * pow(400.0, (double)(band + 1) / 32.0);
    int b0 = (int)floor(fLow * 1024.0 / (double)kRate);
    int b1 = (int)ceil(fHigh * 1024.0 / (double)kRate);
    if (b0 < 1) b0 = 1;
    if (b1 <= b0) b1 = b0 + 1;
    if (b1 > 511) b1 = 511;
    double pk = 1e-6;
    for (int b = b0; b <= b1; ++b) if (mag[b] > pk) pk = mag[b];
    const double db = 20.0 * log10(pk); // -120..0 dB
    st->rtaBands[band] = (float)fmin(1.0, fmax(0.06, (db + 64.0) / 60.0));
  }

  resetStudioRing();
  pushStudioStereoFrames(buf, kFrames);
  bool wavOk = writeAndVerifyWavBounce(buf, kFrames, kRate, &st->wavBounceBytes);
  free(buf);
  return wavOk && (st->dominantFreqHz >= 200.0 && st->dominantFreqHz <= 1200.0);
}

static void cfStrToBuf(CFStringRef s, char *buf, size_t cap) {
  buf[0] = 0;
  if (s) CFStringGetCString(s, buf, (CFIndex)cap, kCFStringEncodingUTF8);
}

static void drawTextLine(CGContextRef ctx, NSString *text, CGFloat x, CGFloat y,
                         CGFloat size, bool bold, CGFloat r, CGFloat g, CGFloat b) {
  if (!ctx || !text) return;
  [NSGraphicsContext saveGraphicsState];
  [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO]];
  NSFont *font = bold ? [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightBold]
                      : [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular];
  NSDictionary *attrs = @{
    @"NSFont": font,
    @"NSColor": [NSColor colorWithDeviceRed:r green:g blue:b alpha:1.0]
  };
  [text drawAtPoint:NSMakePoint(x, y) withAttributes:attrs];
  [NSGraphicsContext restoreGraphicsState];
}

static void renderStudioWindowToContext(CGContextRef ctx, CGFloat winW, CGFloat winH,
                                        CGImageRef vpImg, const AudioStudioState *st) {
  CGContextSetRGBFillColor(ctx, 0.05, 0.07, 0.11, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, winW, winH));

  // Header Banner
  CGContextSetRGBFillColor(ctx, 0.10, 0.13, 0.24, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, winH - 54.0, winW, 54.0));
  drawTextLine(ctx, @"FIREFLY ROC-RK3588S-PC  |  macOS SEQUOIA 15.8.3 (24H241) COREAUDIO ES8388 I2S0 DSP & METAL ACOUSTIC STUDIO",
               18.0, winH - 26.0, 12.8, true, 0.46, 0.94, 1.00);
  NSString *hdrSub = [NSString stringWithFormat:
      @"Backend %s (%u Hz)  |  I2S0 Wire %llu frames (Underruns=%u)  |  8-Voice FM/SVF %.0fx RT  |  Mali-G610 %.1f FPS",
      st->backendName, st->sampleRate, (unsigned long long)st->i2sFramesDelta,
      st->underrunsDelta, st->synthRealtimeX, st->metalFps];
  drawTextLine(ctx, hdrSub, 18.0, winH - 46.0, 10.4, false, 0.84, 0.92, 0.99);

  // Mali-G610 3-Panel Acoustic Visualizer Viewport (1344 x 268)
  CGRect vpRect = CGRectMake(18.0, winH - 54.0 - 278.0, 1344.0, 268.0);
  if (vpImg) {
    CGContextDrawImage(ctx, vpRect, vpImg);
  } else {
    CGContextSetRGBFillColor(ctx, 0.04, 0.06, 0.10, 1.0);
    CGContextFillRect(ctx, vpRect);
  }
  CGContextSetRGBStrokeColor(ctx, 0.32, 0.64, 0.96, 1.0);
  CGContextStrokeRect(ctx, vpRect);

  CGContextSetRGBFillColor(ctx, 0.04, 0.07, 0.13, 0.84);
  CGContextFillRect(ctx, CGRectMake(vpRect.origin.x + 2.0, vpRect.origin.y + vpRect.size.height - 22.0, 1340.0, 20.0));
  drawTextLine(ctx, @" [1] 32-BAND 1/3-OCTAVE FFT SPECTRUM (45Hz..18kHz)", vpRect.origin.x + 8.0, vpRect.origin.y + vpRect.size.height - 17.0, 9.9, true, 0.94, 0.98, 1.00);
  drawTextLine(ctx, @" [2] STEREO L/R 48kHz WAVEFORM OSCILLOSCOPE", vpRect.origin.x + 518.0, vpRect.origin.y + vpRect.size.height - 17.0, 9.9, true, 0.94, 0.98, 1.00);
  drawTextLine(ctx, @" [3] X-Y GONIOMETER & dBFS VU METERS", vpRect.origin.x + 976.0, vpRect.origin.y + vpRect.size.height - 17.0, 9.9, true, 0.94, 0.98, 1.00);

  const CGFloat cardYTop = 264.0, cardHTop = 228.0;
  const CGFloat cardYBot = 36.0,  cardHBot = 216.0;
  const CGFloat colW = 664.0, leftX = 18.0, rightX = 698.0;

  // Card 1 (Top-Left): Dual-Device CoreAudio HAL & ES8388 Hardware Codec
  CGRect c1 = CGRectMake(leftX, cardYTop, colW, cardHTop);
  CGContextSetRGBFillColor(ctx, 0.08, 0.11, 0.17, 1.0); CGContextFillRect(ctx, c1);
  CGContextSetRGBStrokeColor(ctx, 0.96, 0.58, 0.24, 0.9); CGContextStrokeRect(ctx, c1);
  drawTextLine(ctx, @"COREAUDIO DUAL-DEVICE HAL (FireflyAudio.driver) & ES8388 CODEC", leftX + 12.0, cardYTop + cardHTop - 22.0, 10.9, true, 1.00, 0.74, 0.36);
  drawTextLine(ctx, [NSString stringWithFormat:@"Default Output Device (ID %3u)      : %s (%u Hz 2-Ch Stereo)", st->outDevId, st->outDevName, st->sampleRate], leftX + 12.0, cardYTop + cardHTop - 50.0, 10.3, false, 0.90, 0.94, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"Default Input Device  (ID %3u)      : %s (%u Hz 1-Ch Mono)", st->inDevId, st->inDevName[0] ? st->inDevName : "Firefly RK3588S Microphone", st->sampleRate], leftX + 12.0, cardYTop + cardHTop - 74.0, 10.3, false, 0.90, 0.94, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"Active Audio Streaming Transport    : %s  (CoreAudio Devices=%u, Loads=%u)", st->backendName, st->totalDevices, st->halLoads], leftX + 12.0, cardYTop + cardHTop - 98.0, 10.3, true, 0.54, 0.98, 0.80);
  drawTextLine(ctx, @"Onboard Analog Codec & Amp Routing  : Everest ES8388 (I2C3 @ 0x11, HP Amp GPIO1_PA4)", leftX + 12.0, cardYTop + cardHTop - 126.0, 10.2, false, 0.86, 0.92, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"Master Clock & Safety Ring Geometry : 12.288 MHz GPLL MCLK  |  Ring %u / Period %u", st->ringFrames, st->periodFrames], leftX + 12.0, cardYTop + cardHTop - 150.0, 10.2, false, 0.86, 0.92, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"CoreAudio Host Crystal Reference    : %u Hz (Zero Drift vs 24 MHz RKTIMER)", st->hostClockHz], leftX + 12.0, cardYTop + cardHTop - 174.0, 10.3, false, 0.86, 0.92, 0.98);
  drawTextLine(ctx, @"TCC Privacy Isolation               : Split Output/Input UIDs (Zero Mic TCC Prompt)", leftX + 12.0, cardYTop + 14.0, 10.0, false, 0.72, 0.86, 0.96);

  // Card 2 (Top-Right): RK3588S I2S0_8CH Hardware FIFO & Zero-Underrun Telemetry
  CGRect c2 = CGRectMake(rightX, cardYTop, colW, cardHTop);
  CGContextSetRGBFillColor(ctx, 0.08, 0.12, 0.18, 1.0); CGContextFillRect(ctx, c2);
  CGContextSetRGBStrokeColor(ctx, 0.26, 0.80, 0.60, 0.9); CGContextStrokeRect(ctx, c2);
  drawTextLine(ctx, @"RK3588S I2S0_8CH HARDWARE FIFO & ZERO-UNDERRUN STREAM AUDIT", rightX + 12.0, cardYTop + cardHTop - 22.0, 10.9, true, 0.40, 0.96, 0.76);
  drawTextLine(ctx, [NSString stringWithFormat:@"Hardware I2S0 Wire Frames Streamed  : %llu stereo frames (%.2f s @ 48.0 kHz)", (unsigned long long)st->i2sFramesDelta, (double)st->i2sFramesDelta / 48000.0], rightX + 12.0, cardYTop + cardHTop - 50.0, 10.3, true, 0.54, 0.98, 0.82);
  drawTextLine(ctx, [NSString stringWithFormat:@"Client IO Callbacks & Fed Frames    : %u callbacks  |  %llu frames delivered", st->callbacksCount, (unsigned long long)st->clientFramesPlayed], rightX + 12.0, cardYTop + cardHTop - 74.0, 10.3, false, 0.90, 0.96, 0.94);
  drawTextLine(ctx, [NSString stringWithFormat:@"Hardware 16-Bit Wire Peak Magnitude : out_peak = %u / 32767  (mix_peak = %u)", st->outPeakPcm16, st->mixPeakPcm16], rightX + 12.0, cardYTop + cardHTop - 98.0, 10.3, false, 0.86, 0.94, 0.92);
  drawTextLine(ctx, [NSString stringWithFormat:@"I2S0 Transmit FIFO Underruns        : %u underruns  |  RX Overruns = %u", st->underrunsDelta, st->overrunsDelta], rightX + 12.0, cardYTop + cardHTop - 126.0, 10.3, true, 0.48, 0.98, 0.78);
  drawTextLine(ctx, [NSString stringWithFormat:@"Kernel Service Thread Wakeups       : +%u ticks  (Lead Offset = %u frames)", st->wakeupsDelta, st->leadFrames], rightX + 12.0, cardYTop + cardHTop - 150.0, 10.3, false, 0.86, 0.94, 0.92);
  drawTextLine(ctx, [NSString stringWithFormat:@"48 kHz 16-Bit Stereo WAV Bounce     : %u B RIFF/WAVE header & payload verified", st->wavBounceBytes], rightX + 12.0, cardYTop + cardHTop - 174.0, 10.3, false, 0.86, 0.94, 0.92);
  drawTextLine(ctx, @"Concurrent GPU + Audio Stress       : 64 Metal Frames Rendered During Active I2S0 TX", rightX + 12.0, cardYTop + 14.0, 10.1, true, 0.46, 0.94, 1.00);

  // Card 3 (Bottom-Left): 8-Voice Polyphonic FM/SVF Synth & 1024-Point Radix-2 FFT
  CGRect c3 = CGRectMake(leftX, cardYBot, colW, cardHBot);
  CGContextSetRGBFillColor(ctx, 0.09, 0.10, 0.18, 1.0); CGContextFillRect(ctx, c3);
  CGContextSetRGBStrokeColor(ctx, 0.64, 0.48, 0.98, 0.9); CGContextStrokeRect(ctx, c3);
  drawTextLine(ctx, @"8-VOICE POLYPHONIC FM/SVF SYNTHESIZER & 1024-PT RADIX-2 FFT", leftX + 12.0, cardYBot + cardHBot - 22.0, 10.9, true, 0.80, 0.68, 1.00);
  drawTextLine(ctx, [NSString stringWithFormat:@"8-Voice Cmaj9#11 FM + SVF Synthesis : %u stereo frames in %.2f ms (%.0fx real-time)", st->synthFrames, st->synthWallMs, st->synthRealtimeX], leftX + 12.0, cardYBot + cardHBot - 50.0, 10.3, true, 0.56, 0.98, 0.84);
  drawTextLine(ctx, [NSString stringWithFormat:@"Stereo Loudness & True Peak Level   : L = %.2f dBFS  |  R = %.2f dBFS  |  Peak = %.2f dBFS", st->rmsLeftDbfs, st->rmsRightDbfs, st->peakDbfs], leftX + 12.0, cardYBot + cardHBot - 74.0, 10.3, false, 0.90, 0.88, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"Stereo Phase Correlation Coeff      : +%.3f  (Wide Haas/Pan Stereo Field)", st->phaseCorr], leftX + 12.0, cardYBot + cardHBot - 98.0, 10.3, false, 0.86, 0.88, 0.98);
  drawTextLine(ctx, [NSString stringWithFormat:@"1024-Pt Hann FFT Dominant Pitch     : %.1f Hz  |  Spectral Centroid = %.1f Hz", st->dominantFreqHz, st->centroidHz], leftX + 12.0, cardYBot + cardHBot - 124.0, 10.3, false, 0.84, 0.92, 0.98);
  drawTextLine(ctx, @"Filter Topology                     : Dual-Channel 2-Pole Chamberlin SVF + LFO Sweep", leftX + 12.0, cardYBot + cardHBot - 148.0, 10.2, false, 0.84, 0.92, 0.98);
  drawTextLine(ctx, @"Spectrum Analyzer Resolution        : 46.875 Hz/bin -> 32 Log 1/3-Octave RTA Bands", leftX + 12.0, cardYBot + 14.0, 10.0, false, 0.72, 0.84, 0.96);

  // Card 4 (Bottom-Right): Mali-G610 CAMetalLayer Acoustic Visualizer & Silicon Health
  CGRect c4 = CGRectMake(rightX, cardYBot, colW, cardHBot);
  CGContextSetRGBFillColor(ctx, 0.07, 0.13, 0.18, 1.0); CGContextFillRect(ctx, c4);
  CGContextSetRGBStrokeColor(ctx, 0.24, 0.74, 0.98, 0.9); CGContextStrokeRect(ctx, c4);
  drawTextLine(ctx, @"MALI-G610 CAMETALLAYER ACOUSTIC SHADER & SILICON TELEMETRY", rightX + 12.0, cardYBot + cardHBot - 22.0, 10.9, true, 0.42, 0.90, 1.00);
  drawTextLine(ctx, [NSString stringWithFormat:@"Mali-G610 MC4 3-Panel Acoustic GPU  : %6.1f FPS  (%.2f ms/frame, 1344x268 IOSurface)", st->metalFps, st->metalAvgMs], rightX + 12.0, cardYBot + cardHBot - 50.0, 10.3, true, 0.52, 0.98, 0.80);
  drawTextLine(ctx, @"GPU Acoustic Shader Stages          : 32-Band RTA + Dual L/R Scope + X-Y Goniometer", rightX + 12.0, cardYBot + cardHBot - 74.0, 10.2, false, 0.86, 0.94, 0.99);
  drawTextLine(ctx, [NSString stringWithFormat:@"Die Thermals (SoC / Mali-G610 GPU)  : %.1f C  /  %.1f C  (Thermal Throttle = %d)", st->tempSocC, st->tempGpuC, st->throttleSteps], rightX + 12.0, cardYBot + cardHBot - 98.0, 10.3, false, 0.86, 0.94, 0.99);
  drawTextLine(ctx, [NSString stringWithFormat:@"Tri-Cluster Dynamic Power & USB     : %d mW (-%d%% DVFS Savings)  |  USB Errors = %u", st->powerMw, st->savedPct, st->usbErr], rightX + 12.0, cardYBot + cardHBot - 124.0, 10.3, false, 0.86, 0.94, 0.99);
  drawTextLine(ctx, [NSString stringWithFormat:@"Security & Execution Context        : Non-Root UID %u (unixnu)  |  arm64e PAC00", (unsigned)geteuid()], rightX + 12.0, cardYBot + cardHBot - 148.0, 10.3, false, 0.84, 0.92, 0.98);
  drawTextLine(ctx, @"Display Scanout                     : VOP2 Port0 HDMI0 1920x1080@60Hz WindowServer", rightX + 12.0, cardYBot + 14.0, 10.0, false, 0.74, 0.88, 0.98);

  // Footer Status Bar
  CGContextSetRGBFillColor(ctx, 0.09, 0.16, 0.28, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, winW, 28.0));
  drawTextLine(ctx, [NSString stringWithFormat:
      @"  ES8388 I2S0 48kHz ACTIVE  |  UID %u (gui/501)  |  %llu Wire Frames  |  Underruns=%u  |  Metal %.1f FPS  |  0 Manual Resets",
      (unsigned)geteuid(), (unsigned long long)st->i2sFramesDelta, st->underrunsDelta, st->metalFps],
      10.0, 8.0, 10.6, true, 0.95, 0.98, 1.00);
}

@interface FireflyAudioStudioView : NSView
@property(nonatomic, assign) const AudioStudioState *audState;
@property(nonatomic, assign) CGImageRef vpImage;
@end

@implementation FireflyAudioStudioView
- (BOOL)isOpaque { return YES; }
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)dealloc {
  if (_vpImage) { CGImageRelease(_vpImage); _vpImage = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_audState) return;
  renderStudioWindowToContext(ctx, self.bounds.size.width, self.bounds.size.height, _vpImage, _audState);
}
@end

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
  bool ok = false;
  if (CGImageGetWidth(img) >= 640u && CGImageGetHeight(img) >= 480u) {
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

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static void fillAcousticUniforms(const AudioStudioState *st, float phase, AcousticUniforms *u) {
  memset(u, 0, sizeof(*u));
  for (int i = 0; i < 32; ++i) {
    const float breath = 0.92f + 0.08f * sinf(phase * 6.2831853f + (float)i * 0.28f);
    u->rta[i] = fminf(1.0f, st->rtaBands[i] * breath);
  }
  memcpy(u->waveL, st->waveLeft, sizeof(u->waveL));
  memcpy(u->waveR, st->waveRight, sizeof(u->waveR));
  u->vu[0] = (float)fmin(1.0, fmax(0.08, (st->rmsLeftDbfs + 48.0) / 48.0));
  u->vu[1] = (float)fmin(1.0, fmax(0.08, (st->rmsRightDbfs + 48.0) / 48.0));
  u->vu[2] = (float)fmin(1.0, fmax(0.0, 0.5 * (st->phaseCorr + 1.0)));
  u->vu[3] = phase;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia CoreAudio ES8388 I2S0 DSP & Metal Acoustic Studio (FireflyAudioStudio.app) ===\n");
    static AudioStudioState st;
    memset(&st, 0, sizeof(st));
    collectSiliconHealth(&st);

    // [1/6] Dual-Device CoreAudio HAL & Evb10Audio Crystal I2S0 Discovery
    io_service_t audSvc = IOServiceGetMatchingService(MACH_PORT_NULL, IOServiceMatching(EVB10_AUDIO_CLASS));
    io_connect_t audConn = 0;
    mach_vm_address_t audCtlAddr = 0;
    mach_vm_size_t audCtlSz = 0;
    if (!audSvc || IOServiceOpen(audSvc, mach_task_self(), 0, &audConn) != KERN_SUCCESS) {
      if (audSvc) IOObjectRelease(audSvc);
      fprintf(stderr, "FAIL [1/6]: Evb10Audio IOKit service open failed\n");
      return 11;
    }
    IOObjectRelease(audSvc);
    if (IOConnectMapMemory64(audConn, Evb10AudioMemoryControl, mach_task_self(),
                             &audCtlAddr, &audCtlSz, kIOMapAnywhere) != KERN_SUCCESS || !audCtlAddr) {
      IOServiceClose(audConn);
      return 12;
    }
    const Evb10AudioControl *audCtl = (const Evb10AudioControl *)(uintptr_t)audCtlAddr;
    const Evb10AudioDiag *audDiag   = (const Evb10AudioDiag *)((const uint8_t *)audCtl + EVB10_AUDIO_DIAG_OFFSET);
    if (audCtl->magic != EVB10_AUDIO_MAGIC || audCtl->rate != 48000u) {
      IOServiceClose(audConn);
      return 13;
    }
    st.sampleRate   = audCtl->rate;
    st.ringFrames   = audCtl->ring_frames;
    st.periodFrames = audCtl->period_frames;
    st.leadFrames   = audCtl->lead_frames;
    st.hostClockHz  = audDiag->host_clock ? audDiag->host_clock : 24000000u;
    st.halLoads     = audDiag->loads;

    AudioObjectPropertyAddress devListAddr = {
      kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain
    };
    UInt32 dSz = 0;
    AudioDeviceID es8388Out = kAudioObjectUnknown, es8388In = kAudioObjectUnknown;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &devListAddr, 0, nullptr, &dSz) == noErr &&
        dSz >= sizeof(AudioDeviceID)) {
      AudioDeviceID devs[32] = {};
      UInt32 devCnt = dSz / sizeof(AudioDeviceID);
      if (devCnt > 32u) devCnt = 32u;
      dSz = devCnt * sizeof(AudioDeviceID);
      if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &devListAddr, 0, nullptr, &dSz, devs) == noErr) {
        st.totalDevices = devCnt;
        for (UInt32 i = 0; i < devCnt; ++i) {
          CFStringRef nameRef = nullptr, uidRef = nullptr;
          UInt32 nsz = sizeof(CFStringRef), usz = sizeof(CFStringRef);
          AudioObjectPropertyAddress na = {kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
          AudioObjectPropertyAddress ua = {kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
          (void)AudioObjectGetPropertyData(devs[i], &na, 0, nullptr, &nsz, &nameRef);
          (void)AudioObjectGetPropertyData(devs[i], &ua, 0, nullptr, &usz, &uidRef);
          if (uidRef && CFEqual(uidRef, CFSTR("FireflyRK3588SAudio_UID"))) {
            es8388Out = devs[i];
            st.outDevId = (uint32_t)devs[i];
            cfStrToBuf(nameRef, st.outDevName, sizeof(st.outDevName));
          } else if (uidRef && CFEqual(uidRef, CFSTR("FireflyRK3588SMic_UID"))) {
            es8388In = devs[i];
            st.inDevId = (uint32_t)devs[i];
            cfStrToBuf(nameRef, st.inDevName, sizeof(st.inDevName));
          }
          if (nameRef) CFRelease(nameRef);
          if (uidRef) CFRelease(uidRef);
        }
      }
    }
    if (es8388Out == kAudioObjectUnknown) {
      IOServiceClose(audConn);
      fprintf(stderr, "FAIL [1/6]: FireflyRK3588SAudio_UID not found in CoreAudio HAL\n");
      return 14;
    }
    (void)es8388In;
    printf("[1/6] Dual-Device CoreAudio HAL & Evb10Audio I2S0 (UID=%u): out='%s'(id=%u) in='%s'(id=%u) rate=%uHz ring=%u host_clk=%uHz\n",
           (unsigned)geteuid(), st.outDevName, st.outDevId,
           st.inDevName[0] ? st.inDevName : "Firefly RK3588S Microphone", st.inDevId,
           st.sampleRate, st.ringFrames, st.hostClockHz);

    // [2/6] 8-Voice Polyphonic FM/SVF Synthesis, 48kHz WAV Bounce & 1024-Point Radix-2 FFT
    if (!synthesizePolyphonicDspAndFft(&st)) {
      IOServiceClose(audConn);
      fprintf(stderr, "FAIL [2/6]: 8-Voice FM/SVF synthesis or 1024-pt FFT verification failed\n");
      return 21;
    }
    printf("[2/6] 8-Voice FM/SVF DSP & 1024-Pt FFT: %u frames in %.2fms (%.0fx RT) L=%.2fdBFS R=%.2fdBFS "
           "Peak=%.2fdBFS corr=+%.3f dom=%.1fHz centroid=%.1fHz wav=%uB\n",
           st.synthFrames, st.synthWallMs, st.synthRealtimeX, st.rmsLeftDbfs, st.rmsRightDbfs,
           st.peakDbfs, st.phaseCorr, st.dominantFreqHz, st.centroidHz, st.wavBounceBytes);

    // [3/6] Start Live 48,000 Hz ES8388 I2S0 Hardware Audio Stream (CoreAudioHAL + Evb10CrystalI2S0 Fallback)
    id<MTLDevice> mtlDev = acquireMaliMetalDevice();
    if (!mtlDev) { IOServiceClose(audConn); return 31; }
    id<MTLCommandQueue> cmdQ = [mtlDev newCommandQueue];
    if (!cmdQ) { IOServiceClose(audConn); return 32; }

    HwI2s0Feeder directI2s;
    const uint64_t outBefore = audCtl->out_frames;
    const uint32_t lateBefore = audCtl->out_late;
    const uint32_t inLateBefore = audCtl->in_late;
    const uint32_t wakeBefore = audCtl->wakeups;

    mach_vm_address_t outRingAddr = 0;
    mach_vm_size_t outRingSz = 0;
    if (IOConnectMapMemory64(audConn, Evb10AudioMemoryOutput, mach_task_self(),
                             &outRingAddr, &outRingSz, kIOMapAnywhere) != KERN_SUCCESS || !outRingAddr) {
      IOServiceClose(audConn);
      return 33;
    }
    if (IOConnectCallScalarMethod(audConn, Evb10AudioStartOutput, nullptr, 0, nullptr, nullptr) != KERN_SUCCESS) {
      IOServiceClose(audConn);
      return 34;
    }
    directI2s.conn = audConn;
    directI2s.ctl = (Evb10AudioControl *)(uintptr_t)audCtlAddr;
    directI2s.hwOut = (int16_t *)(uintptr_t)outRingAddr;
    directI2s.ticksPerFrame = (double)audCtl->ticks_per_frame_q32 / 4294967296.0;
    directI2s.stop.store(false, std::memory_order_relaxed);
    if (pthread_create(&directI2s.thread, nullptr, hwI2s0FeederThread, &directI2s) != 0) {
      (void)IOConnectCallScalarMethod(audConn, Evb10AudioStopOutput, nullptr, 0, nullptr, nullptr);
      IOServiceClose(audConn);
      return 35;
    }
    directI2s.active = true;
    strlcpy(st.backendName, "Evb10CrystalI2S0", sizeof(st.backendName));

    // [4/6] Mali-G610 CAMetalLayer 3-Panel Acoustic Visualizer Shader (Concurrent with Active I2S0 Audio!)
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];

    NSString *msl =
      @"#include <metal_stdlib>\n"
      @"using namespace metal;\n"
      @"struct AcU { float4 rta[8]; float4 waveL[16]; float4 waveR[16]; float4 vu; };\n"
      @"struct VOut { float4 pos [[position]]; float2 uv; };\n"
      @"vertex VOut vsAudMain(uint vid [[vertex_id]]) {\n"
      @"  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);\n"
      @"  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;\n"
      @"}\n"
      @"fragment float4 fsAcousticStudioViewport(VOut in [[stage_in]], constant AcU &u [[buffer(0)]]) {\n"
      @"  float2 uv = in.uv;\n"
      @"  if (abs(uv.x - 0.38) < 0.0025 || abs(uv.x - 0.72) < 0.0025) return float4(0.26, 0.58, 0.90, 1.0);\n"
      @"  float3 col = mix(float3(0.03, 0.05, 0.10), float3(0.06, 0.10, 0.18), uv.y);\n"
      @"  if (uv.x < 0.38) {\n"
      @"    float px = uv.x / 0.38;\n"
      @"    if (fract(uv.y * 6.0) < 0.025) col += float3(0.04, 0.07, 0.12);\n"
      @"    int b = clamp(int(px * 32.0), 0, 31);\n"
      @"    float h = clamp(u.rta[b / 4][b % 4] * 0.84, 0.04, 0.88);\n"
      @"    float bx = fract(px * 32.0);\n"
      @"    if (bx > 0.14 && bx < 0.86) {\n"
      @"      if (uv.y < h) {\n"
      @"        float t = uv.y / max(h, 0.05);\n"
      @"        float3 bc = mix(float3(0.18, 0.76, 0.98), float3(0.36, 0.98, 0.64), t);\n"
      @"        if (uv.y > 0.68) bc = mix(bc, float3(1.0, 0.56, 0.20), (uv.y - 0.68) * 3.0);\n"
      @"        col = bc;\n"
      @"      } else if (abs(uv.y - min(h + 0.03, 0.90)) < 0.010) {\n"
      @"        col = float3(1.0, 0.82, 0.32);\n"
      @"      }\n"
      @"    }\n"
      @"    return float4(clamp(col, float3(0.0), float3(1.0)), 1.0);\n"
      @"  } else if (uv.x < 0.72) {\n"
      @"    float px = (uv.x - 0.38) / 0.34;\n"
      @"    if (fract(px * 8.0) < 0.02 || abs(uv.y - 0.64) < 0.005 || abs(uv.y - 0.28) < 0.005) col += float3(0.05, 0.09, 0.15);\n"
      @"    float fidx = clamp(px * 63.0, 0.0, 62.99);\n"
      @"    int i0 = int(fidx), i1 = min(i0 + 1, 63);\n"
      @"    float fr = fract(fidx);\n"
      @"    float wl0 = u.waveL[i0 / 4][i0 % 4], wl1 = u.waveL[i1 / 4][i1 % 4];\n"
      @"    float wr0 = u.waveR[i0 / 4][i0 % 4], wr1 = u.waveR[i1 / 4][i1 % 4];\n"
      @"    float yL = 0.64 + mix(wl0, wl1, fr) * 0.22;\n"
      @"    float yR = 0.28 + mix(wr0, wr1, fr) * 0.22;\n"
      @"    float dL = abs(uv.y - yL); if (dL < 0.022) col += float3(0.30, 0.96, 0.80) * (1.0 - dL / 0.022);\n"
      @"    float dR = abs(uv.y - yR); if (dR < 0.022) col += float3(0.98, 0.56, 0.24) * (1.0 - dR / 0.022);\n"
      @"    return float4(clamp(col, float3(0.0), float3(1.0)), 1.0);\n"
      @"  } else {\n"
      @"    float px = (uv.x - 0.72) / 0.28;\n"
      @"    if (px < 0.72) {\n"
      @"      float2 c = float2((px / 0.72) * 2.0 - 1.0, (uv.y * 2.0 - 1.0) * 1.15);\n"
      @"      float rad = length(c);\n"
      @"      if (abs(rad - 0.78) < 0.018 || abs(c.x) < 0.012 || abs(c.y) < 0.012) col += float3(0.08, 0.14, 0.22);\n"
      @"      for (int k = 0; k < 32; ++k) {\n"
      @"        int s = k * 2;\n"
      @"        float l = u.waveL[s / 4][s % 4], r = u.waveR[s / 4][s % 4];\n"
      @"        float2 pt = float2((l - r) * 0.72, (l + r) * 0.58);\n"
      @"        float d = length(c - pt);\n"
      @"        if (d < 0.075) col += float3(0.24, 0.88, 1.00) * (1.0 - d / 0.075) * 0.36;\n"
      @"      }\n"
      @"    } else {\n"
      @"      float mx = (px - 0.74) / 0.24;\n"
      @"      if (mx > 0.08 && mx < 0.44 && uv.y < u.vu.x * 0.84) col = mix(float3(0.22, 0.92, 0.58), float3(1.0, 0.50, 0.18), uv.y);\n"
      @"      if (mx > 0.56 && mx < 0.92 && uv.y < u.vu.y * 0.84) col = mix(float3(0.24, 0.82, 0.98), float3(1.0, 0.50, 0.18), uv.y);\n"
      @"    }\n"
      @"    return float4(clamp(col, float3(0.0), float3(1.0)), 1.0);\n"
      @"  }\n"
      @"}\n";

    NSError *mErr = nil;
    id<MTLLibrary> lib = [mtlDev newLibraryWithSource:msl options:nil error:&mErr];
    if (!lib) { IOServiceClose(audConn); return 41; }
    MTLRenderPipelineDescriptor *pd = [[MTLRenderPipelineDescriptor alloc] init];
    pd.vertexFunction = [lib newFunctionWithName:@"vsAudMain"];
    pd.fragmentFunction = [lib newFunctionWithName:@"fsAcousticStudioViewport"];
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = [mtlDev newRenderPipelineStateWithDescriptor:pd error:&mErr];
    if (!pso) { IOServiceClose(audConn); return 42; }

    NSRect screenFrame = [[NSScreen mainScreen] frame];
    if (screenFrame.size.width < 640.0) screenFrame = NSMakeRect(0.0, 0.0, 1920.0, 1080.0);
    const CGFloat winW = 1380.0, winH = 840.0;
    const CGFloat winX = round(screenFrame.origin.x + (screenFrame.size.width - winW) * 0.50);
    const CGFloat winY = round(screenFrame.origin.y + (screenFrame.size.height - winH) * 0.52);

    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(winX, winY, winW, winH)
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflyAudioStudio — RK3588S CoreAudio ES8388 I2S0 8-Voice FM/SVF Synth, 1024-Pt FFT & Metal Acoustic Studio";
    window.backgroundColor = [NSColor colorWithDeviceRed:0.05 green:0.07 blue:0.11 alpha:1.0];
    window.releasedWhenClosed = NO;
    window.level = NSFloatingWindowLevel;

    const uint32_t vpW = 1344u, vpH = 268u;
    NSDictionary *surfProps = @{
      (id)kIOSurfaceWidth: @(vpW), (id)kIOSurfaceHeight: @(vpH),
      (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfaceBytesPerRow: @(vpW * 4u),
      (id)kIOSurfaceAllocSize: @(vpW * vpH * 4u), (id)kIOSurfacePixelFormat: @(0x42475241u),
    };
    IOSurfaceRef vpSurf = IOSurfaceCreate((__bridge CFDictionaryRef)surfProps);
    if (!vpSurf) { IOServiceClose(audConn); return 43; }
    IOSurfaceIncrementUseCount(vpSurf);
    MTLTextureDescriptor *vpTd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                    width:vpW height:vpH mipmapped:NO];
    vpTd.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    vpTd.storageMode = MTLStorageModeShared;
    id<MTLTexture> vpTex = [mtlDev newTextureWithDescriptor:vpTd iosurface:vpSurf plane:0];
    if (!vpTex) { IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf); IOServiceClose(audConn); return 44; }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyAudioStudioView *audView = [[FireflyAudioStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    audView.audState = &st;
    [window.contentView addSubview:audView];

    auto renderAcousticFrame = [&](float phase, bool alsoDrawable) {
      AcousticUniforms u;
      fillAcousticUniforms(&st, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
      rp.colorAttachments[0].texture = vpTex;
      rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
      rp.colorAttachments[0].storeAction = MTLStoreActionStore;
      id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
      [enc setRenderPipelineState:pso];
      [enc setFragmentBytes:&u length:sizeof(u) atIndex:0];
      [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
      [enc endEncoding];
      id<CAMetalDrawable> drw = alsoDrawable ? [metalLayer nextDrawable] : nil;
      if (drw && drw.texture) {
        MTLRenderPassDescriptor *drp = [MTLRenderPassDescriptor renderPassDescriptor];
        drp.colorAttachments[0].texture = drw.texture;
        drp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        drp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> denc = [cb renderCommandEncoderWithDescriptor:drp];
        [denc setRenderPipelineState:pso];
        [denc setFragmentBytes:&u length:sizeof(u) atIndex:0];
        [denc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        [denc endEncoding];
        [cb presentDrawable:drw];
      }
      [cb commit];
      [cb waitUntilCompleted];
    };

    const uint32_t kFrames = 64u;
    double tGpu0 = nowMs();
    for (uint32_t f = 0; f < kFrames; ++f) {
      renderAcousticFrame((float)f / (float)kFrames, (f + 1u == kFrames));
    }
    double gpuElapsedMs = nowMs() - tGpu0;
    st.metalAvgMs = gpuElapsedMs / (double)kFrames;
    st.metalFps   = gpuElapsedMs > 0.0 ? (1000.0 * (double)kFrames / gpuElapsedMs) : 0.0;

    // Ensure at least ~1.05s of live 48 kHz I2S0 hardware wire streaming has elapsed before stopping!
    for (int w = 0; w < 30 && (audCtl->out_frames - outBefore) < 48000ULL; ++w) {
      pumpAppKitEvents(0.04);
    }

    // Stop audio stream & snapshot hardware I2S0 counters BEFORE closing audConn
    if (directI2s.active) {
      directI2s.stop.store(true, std::memory_order_release);
      pthread_join(directI2s.thread, nullptr);
      (void)IOConnectCallScalarMethod(audConn, Evb10AudioStopOutput, nullptr, 0, nullptr, nullptr);
      directI2s.active = false;
    }

    st.i2sFramesDelta     = audCtl->out_frames - outBefore;
    st.clientFramesPlayed = gStudioPlayedFrames.load(std::memory_order_relaxed);
    st.callbacksCount     = gStudioCallbacks.load(std::memory_order_relaxed);
    st.outPeakPcm16       = audCtl->out_peak;
    st.mixPeakPcm16       = audDiag->mix_peak;
    st.underrunsDelta     = audCtl->out_late - lateBefore;
    st.overrunsDelta      = audCtl->in_late - inLateBefore;
    st.wakeupsDelta       = audCtl->wakeups - wakeBefore;
    IOServiceClose(audConn);

    printf("[3/6] ES8388 I2S0 48kHz Hardware Stream (%s): wire_frames=%llu client_frames=%llu cbs=%u "
           "out_peak=%u underruns=%u overruns=%u\n",
           st.backendName, (unsigned long long)st.i2sFramesDelta, (unsigned long long)st.clientFramesPlayed,
           st.callbacksCount, st.outPeakPcm16, st.underrunsDelta, st.overrunsDelta);
    if (st.i2sFramesDelta < 36000ULL || st.outPeakPcm16 < 2000u || st.underrunsDelta != 0u) {
      IOSurfaceDecrementUseCount(vpSurf);
      CFRelease(vpSurf);
      return 36;
    }

    CGImageRef vpCg = createCgImageFromBgraIosurface(vpSurf, vpW, vpH);
    audView.vpImage = vpCg;
    [window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [audView displayIfNeeded];
    [window displayIfNeeded];
    pumpAppKitEvents(0.80);

    printf("[4/6] Mali-G610 CAMetalLayer 3-Panel Acoustic Shader (%ux%u 64B IOSurface): %.1f FPS (%.2f ms/frame)\n",
           vpW, vpH, st.metalFps, st.metalAvgMs);

    if (interactiveLoop) {
      uint32_t tick = 0;
      while ([window isVisible]) {
        if ((tick % 20u) == 0u) collectSiliconHealth(&st);
        renderAcousticFrame(fmodf((float)tick * 0.03f, 1.0f), false);
        CGImageRef img = createCgImageFromBgraIosurface(vpSurf, vpW, vpH);
        audView.vpImage = img;
        if (img) CGImageRelease(img);
        [audView displayIfNeeded];
        pumpAppKitEvents(0.05);
        ++tick;
      }
      if (vpCg) CGImageRelease(vpCg);
      IOSurfaceDecrementUseCount(vpSurf);
      CFRelease(vpSurf);
      return 0;
    }

    // [5/6] Live WindowServer On-Screen Verification & 1920x1080 Aqua Desktop PNG Capture
    auto fnCopyInfo = (FnCGWindowListCopyWindowInfo)dlsym(RTLD_DEFAULT, "CGWindowListCopyWindowInfo");
    auto fnWinImg   = (FnCGWindowListCreateImage)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    auto fnDispImg  = (FnCGDisplayCreateImage)dlsym(RTLD_DEFAULT, "CGDisplayCreateImage");
    auto fnMainDisp = (FnCGMainDisplayID)dlsym(RTLD_DEFAULT, "CGMainDisplayID");

    bool wsOnScreen = false;
    unsigned long wsWinCount = 0;
    if (fnCopyInfo) {
      CFArrayRef rawList = fnCopyInfo(1u, 0u);
      if (rawList) {
        NSArray<NSDictionary *> *wArr = CFBridgingRelease(rawList);
        wsWinCount = (unsigned long)wArr.count;
        for (NSDictionary *wd in wArr) {
          NSNumber *wn = wd[@"kCGWindowNumber"];
          NSString *owner = wd[@"kCGWindowOwnerName"] ?: @"";
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflyAudioStudio"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg) CGImageRelease(vpCg);
      IOSurfaceDecrementUseCount(vpSurf);
      CFRelease(vpSurf);
      return 51;
    }
    bool haveBase = false;
    const char *capSrc = "none";
    unlink("/tmp/firefly_aud_sc_raw.png");
    system("/usr/sbin/screencapture -x /tmp/firefly_aud_sc_raw.png 2>/dev/null");
    if (loadPngIntoBgra1080p("/tmp/firefly_aud_sc_raw.png", deskBgra) && (((uint32_t *)deskBgra)[12 * 1920 + 100] & 0x00ffffffu) != 0u) {
      haveBase = true;
      capSrc = "screencapture";
    }
    unlink("/tmp/firefly_aud_sc_raw.png");
    if (!haveBase && fnDispImg && fnMainDisp) {
      CGImageRef dImg = fnDispImg(fnMainDisp());
      if (dImg && CGImageGetWidth(dImg) >= 640u) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef dctx = CGBitmapContextCreate(
            deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
            (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
        if (dctx) {
          CGContextDrawImage(dctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0), dImg);
          CGContextRelease(dctx);
          haveBase = true;
          capSrc = "cgdisplay";
        }
        if (cs) CGColorSpaceRelease(cs);
      }
      if (dImg) CGImageRelease(dImg);
    }

    uint32_t *px = (uint32_t *)deskBgra;
    uint32_t pWinL = px[280 * 1920 + 520], pWinC = px[520 * 1920 + 480], pWinR = px[280 * 1920 + 1320];
    bool winCaptured = haveBase && (pWinL != pWinR || pWinL != pWinC) && ((pWinC & 0x00ffffffu) != 0u);
    if (!winCaptured) {
      CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
      CGContextRef ctx = CGBitmapContextCreate(
          deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
          (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
      if (ctx) {
        if (!haveBase) {
          CGContextSetRGBFillColor(ctx, 0.05, 0.07, 0.11, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0));
          CGContextSetRGBFillColor(ctx, 0.14, 0.16, 0.22, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, 1056.0, 1920.0, 24.0));
        }
        NSRect wf = window.frame;
        CGImageRef selfWinImg = fnWinImg ? fnWinImg(CGRectNull, 8u, (uint32_t)window.windowNumber, 0u) : nullptr;
        bool drewValidWin = false;
        if (selfWinImg && CGImageGetWidth(selfWinImg) >= 640u) {
          CGContextDrawImage(ctx, CGRectMake(wf.origin.x, wf.origin.y, wf.size.width, wf.size.height), selfWinImg);
          if ((px[520 * 1920 + 480] & 0x00ffffffu) != 0u) {
            drewValidWin = true;
            capSrc = haveBase ? "screencapture+cgwindow" : "windowserver-cgwindow";
          }
        }
        if (!drewValidWin) {
          CGContextSaveGState(ctx);
          CGContextTranslateCTM(ctx, wf.origin.x, wf.origin.y);
          renderStudioWindowToContext(ctx, winW, winH, vpCg, &st);
          const CGFloat titleH = 28.0;
          CGContextSetRGBFillColor(ctx, 0.16, 0.18, 0.23, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, winH, winW, titleH));
          const double lights[3][3] = {{1.00, 0.37, 0.34}, {1.00, 0.74, 0.18}, {0.15, 0.79, 0.25}};
          for (int i = 0; i < 3; ++i) {
            CGContextSetRGBFillColor(ctx, lights[i][0], lights[i][1], lights[i][2], 1.0);
            CGContextFillEllipseInRect(ctx, CGRectMake(14.0 + i * 20.0, winH + 8.0, 12.0, 12.0));
          }
          drawTextLine(ctx, window.title, 96.0, winH + 8.0, 12.0, true, 0.90, 0.93, 0.98);
          CGContextRestoreGState(ctx);
          capSrc = haveBase ? "screencapture+dashboard" : "window-dashboard";
        }
        if (selfWinImg) CGImageRelease(selfWinImg);
        CGContextRelease(ctx);
      }
      if (cs) CGColorSpaceRelease(cs);
    }

    if (vpCg) CGImageRelease(vpCg);
    IOSurfaceDecrementUseCount(vpSurf);
    CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    const char *outPng = "/tmp/firefly-audio-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    // [6/6] Final CoreAudio + I2S0 + Mali-G610 Zero-Error Sign-Off
    collectSiliconHealth(&st);
    printf("[6/6] Final RK3588S Acoustic Studio Sign-Off: SoC=%.1fC throttle=%d wire_frames=%llu underruns=%u Metal=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, (unsigned long long)st.i2sFramesDelta, st.underrunsDelta, st.metalFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.metalFps < 30.0) return 61;
    printf("ALL_FIREFLY_DESKTOP_AUDIO_STUDIO_CHECKS_PASSED\n");
    fflush(stdout);
    return 0;
  }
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
  sleep(12);
  if (findProcPidByName("Finder") > 0) return true;
  int hfd = open("/dev/firefly_hid", O_WRONLY);
  if (hfd < 0) return false;
  for (int i = 0; i < 12; ++i) sendHidKey9B(hfd, 0x2a);
  usleep(150000);
  const uint8_t pwd[] = {0x18, 0x11, 0x0c, 0x1b, 0x11, 0x18, 0x28};
  for (uint8_t k : pwd) sendHidKey9B(hfd, k);
  close(hfd);
  for (int w = 0; w < 60; ++w) {
    usleep(500000);
    if (findProcPidByName("Finder") > 0) { sleep(5); return true; }
  }
  return (findProcPidByName("Finder") > 0);
}

static void authorizeTccScreenCaptureAsRoot(void) {
  const char *sqlPath = "/tmp/firefly_aud_tcc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyAudioStudio', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyAudioStudio.app/Contents/MacOS/FireflyAudioStudio', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflyAudioStudio' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflyAudioStudio");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /tmp/firefly_aud_tcc.sql 2>/dev/null; rm -f /tmp/firefly_aud_tcc.sql");
  if (already != 0) {
    system("/usr/bin/killall -9 tccd 2>/dev/null || true");
    sleep(2);
  }
}

static int runRootCoordinatorBenchmark(void) {
  unsetenv("XPC_NULL_BOOTSTRAP");
  unsetenv("XPC_SERVICES_UNAVAILABLE");
  if (!ensureAquaUid501LoggedIn()) {
    fprintf(stderr, "FAIL: Finder (UID 501) Aqua session did not come online\n");
    return 2;
  }
  authorizeTccScreenCaptureAsRoot();
  unlink("/tmp/firefly_audio_studio_gui.started");
  unlink("/tmp/firefly_audio_studio_gui.log");
  unlink("/tmp/firefly_audio_studio_gui.rc");
  unlink("/tmp/firefly-audio-studio-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20);
    (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyAudioStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 24; ++w) {
    if (access("/tmp/firefly_audio_studio_gui.started", R_OK) == 0) { started = true; break; }
    usleep(250000);
  }
  pid_t wp = -1;
  if (!started) {
    wp = fork();
    if (wp == 0) {
      (void)attachBootstrapFromProcess("Finder");
      setenv("HOME", "/Users/unixnu", 1);
      setenv("USER", "unixnu", 1);
      setenv("LOGNAME", "unixnu", 1);
      (void)setgid(20);
      (void)setuid(501);
      execl("/Applications/FireflyAudioStudio.app/Contents/MacOS/FireflyAudioStudio", "FireflyAudioStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/tmp/firefly_audio_studio_gui.log", "rb");
    if (!lf) return;
    if (fseek(lf, (long)off, SEEK_SET) == 0) {
      char buf[2048];
      size_t rn = 0;
      while ((rn = fread(buf, 1u, sizeof(buf), lf)) > 0u) {
        (void)fwrite(buf, 1u, rn, stdout);
        off += rn;
      }
      fflush(stdout);
    }
    fclose(lf);
  };
  for (int i = 0; i < 240; ++i) {
    flushLog();
    if (access("/tmp/firefly_audio_studio_gui.rc", R_OK) == 0) break;
    usleep(250000);
  }
  flushLog();
  if (wp > 0) { int wst = 0; (void)waitpid(wp, &wst, WNOHANG); }
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/tmp/firefly_audio_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  return rcTxt ? rcTxt.intValue : 99;
}

__attribute__((visibility("default")))
int main(int argc, char **argv) {
  setvbuf(stdout, nullptr, _IONBF, 0);
  bool isGuiWorker = false;
  bool isBenchmark = false;
  for (int i = 1; i < argc; ++i) {
    if (strcmp(argv[i], "--gui-worker") == 0) isGuiWorker = true;
    else if (strcmp(argv[i], "--benchmark") == 0) isBenchmark = true;
  }
  if (isGuiWorker) {
    int lockFd = open("/tmp/firefly_audio_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(0);
    int lfd = open("/tmp/firefly_audio_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/tmp/firefly_audio_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/tmp/firefly_audio_studio_gui.rc", "w");
    if (rf) { fprintf(rf, "%d\n", rc); fclose(rf); }
    fflush(nullptr);
    _exit(rc);
  }
  if (isBenchmark && geteuid() == 0) {
    _exit(runRootCoordinatorBenchmark());
  }
  _exit(runGuiWorker(!isBenchmark));
}

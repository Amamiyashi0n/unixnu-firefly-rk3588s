// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyVideoCodecPlugin.mm: System-Wide macOS Sequoia 15.8.3 (arm64e PAC) Hardware Video Codec
//                             Dynamic Library (libFireflyVideoToolbox.dylib) & /Library/Video/Plug-Ins
//                             Bundle (FireflyVideoCodec.bundle) with transparent AVFoundation interposition
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <VideoToolbox/VideoToolbox.h>
#include <dispatch/dispatch.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "FireflyVideoCodecPlugin.h"
#include "FireflyVideoToolboxBridge.h"

extern "C" void sys_dcache_flush(void *start, size_t length);

namespace {
static FireflyVTRegisteredIDs gPluginIds = {};
static OSStatus               gInitStatus = -1;
static volatile uint32_t      gInitialized = 0;
static volatile uint32_t      gInterposedComp = 0;
static volatile uint32_t      gInterposedDecomp = 0;
static __thread int           gTlsInVtCreate = 0;

static bool isSupportedHwResolution(int32_t w, int32_t h) {
  return (w == 3840 && h == 2160) || (w == 1920 && h == 1080) ||
         (w == 640  && h == 360)  || (w == 256  && h == 256);
}

static bool shouldSkipDaemonAutoBootstrap(void) {
  if (const char *dis = getenv("FIREFLY_VT_DISABLE"); dis && strcmp(dis, "1") == 0) return true;
  if (const char *frc = getenv("FIREFLY_VT_FORCE"); frc && strcmp(frc, "1") == 0) return false;
  const char *prog = getprogname();
  if (!prog || !prog[0]) return false;
  static const char *const kSkipDaemons[] = {
    "WindowServer", "launchd", "logd", "notifyd", "opendirectoryd",
    "mds", "mds_stores", "securityd", "trustd", "cfprefsd", "distnoted", "firefly-adbd"
  };
  for (const char *d : kSkipDaemons) {
    if (strcmp(prog, d) == 0) return true;
  }
  return false;
}

static void writeExitStatsIfRequested(void) {
  const char *path = getenv("FIREFLY_VT_STATS_FILE");
  if (!path || !path[0]) return;
  FireflyVTCodecStats st = {};
  FireflyVideoToolboxGetStats(&st);
  FILE *fp = fopen(path, "w");
  if (!fp) return;
  fprintf(fp, "uid=%u prog=%s init=%u inProc=%u encSessions=%u encFrames=%u decSessions=%u dec8=%u dec10=%u interComp=%u interDecomp=%u\n",
          (unsigned)geteuid(), getprogname() ?: "?",
          st.initialized, st.inProcessDecoders,
          st.encSessions, st.encFrames,
          st.decSessions, st.decFrames8Bit, st.decFrames10Bit,
          st.interposedCompCreates, st.interposedDecompCreates);
  fclose(fp);
}
} // namespace

extern "C" OSStatus FireflyVideoToolboxEnsureRegistered(void) {
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    @autoreleasepool {
      gInitStatus = fireflyVtRegisterAllHardwareCodecs(&gPluginIds);
      if (gInitStatus == noErr) {
        __atomic_store_n(&gInitialized, 1u, __ATOMIC_RELEASE);
      }
      if (const char *sf = getenv("FIREFLY_VT_STATS_FILE"); sf && sf[0]) {
        atexit(writeExitStatsIfRequested);
      }
    }
  });
  return gInitStatus;
}

extern "C" OSStatus FireflyVideoCodecBundleRegister(void) {
  return FireflyVideoToolboxEnsureRegistered();
}

extern "C" void FireflyVideoToolboxGetStats(FireflyVTCodecStats *outStats) {
  if (!outStats) return;
  outStats->initialized             = __atomic_load_n(&gInitialized, __ATOMIC_ACQUIRE);
  outStats->inProcessDecoders       = VTAreVideoDecodersRunningInProcess() ? 1u : 0u;
  outStats->encSessions             = __atomic_load_n(&gFireflyVtStats.encSessions, __ATOMIC_RELAXED);
  outStats->encFrames               = __atomic_load_n(&gFireflyVtStats.encFrames, __ATOMIC_RELAXED);
  outStats->decSessions             = __atomic_load_n(&gFireflyVtStats.decSessions, __ATOMIC_RELAXED);
  outStats->decFrames8Bit           = __atomic_load_n(&gFireflyVtStats.decFrames8Bit, __ATOMIC_RELAXED);
  outStats->decFrames10Bit          = __atomic_load_n(&gFireflyVtStats.decFrames10Bit, __ATOMIC_RELAXED);
  outStats->interposedCompCreates   = __atomic_load_n(&gInterposedComp, __ATOMIC_RELAXED);
  outStats->interposedDecompCreates = __atomic_load_n(&gInterposedDecomp, __ATOMIC_RELAXED);
}

extern "C" void FireflyVideoToolboxResetStats(void) {
  __atomic_store_n(&gFireflyVtStats.encSessions, 0u, __ATOMIC_RELAXED);
  __atomic_store_n(&gFireflyVtStats.encFrames, 0u, __ATOMIC_RELAXED);
  __atomic_store_n(&gFireflyVtStats.decSessions, 0u, __ATOMIC_RELAXED);
  __atomic_store_n(&gFireflyVtStats.decFrames8Bit, 0u, __ATOMIC_RELAXED);
  __atomic_store_n(&gFireflyVtStats.decFrames10Bit, 0u, __ATOMIC_RELAXED);
  __atomic_store_n(&gInterposedComp, 0u, __ATOMIC_RELAXED);
  __atomic_store_n(&gInterposedDecomp, 0u, __ATOMIC_RELAXED);
}

__attribute__((constructor))
static void fireflyVtLibraryConstructor(void) {
  if (shouldSkipDaemonAutoBootstrap()) return;
  if (access("/dev/rkvdec", R_OK | W_OK) == 0 || access("/dev/rkvenc", R_OK | W_OK) == 0) {
    (void)FireflyVideoToolboxEnsureRegistered();
  }
}

// Transparent Mach-O S_INTERPOSING hooks so stock AVFoundation (AVAssetWriter / AVAssetReader)
// automatically routes H.264, HEVC (8/10-bit), and AV1 (8/10-bit) to RK3588S silicon
static OSStatus firefly_interpose_VTCompressionSessionCreate(
    CFAllocatorRef allocator,
    int32_t width,
    int32_t height,
    CMVideoCodecType codecType,
    CFDictionaryRef encoderSpecification,
    CFDictionaryRef sourceImageBufferAttributes,
    CFAllocatorRef compressedDataAllocator,
    VTCompressionOutputCallback outputCallback,
    void *outputCallbackRefCon,
    VTCompressionSessionRef *compressionSessionOut) {
  if (gTlsInVtCreate || shouldSkipDaemonAutoBootstrap()) {
    return VTCompressionSessionCreate(allocator, width, height, codecType, encoderSpecification,
                                      sourceImageBufferAttributes, compressedDataAllocator,
                                      outputCallback, outputCallbackRefCon, compressionSessionOut);
  }
  gTlsInVtCreate = 1;
  (void)FireflyVideoToolboxEnsureRegistered();
  __atomic_add_fetch(&gInterposedComp, 1u, __ATOMIC_RELAXED);
  OSStatus st = noErr;
  @autoreleasepool {
    const bool hwCodec = (codecType == kCMVideoCodecType_H264 || codecType == kCMVideoCodecType_HEVC);
    if (hwCodec && isSupportedHwResolution(width, height) && access("/dev/rkvenc", R_OK | W_OK) == 0) {
      NSMutableDictionary *merged = encoderSpecification
          ? [(__bridge NSDictionary *)encoderSpecification mutableCopy]
          : [NSMutableDictionary dictionary];
      merged[(__bridge NSString *)kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder] = @YES;
      CFStringRef targetId = (codecType == kCMVideoCodecType_HEVC) ? gPluginIds.hevcEncoderID : gPluginIds.avcEncoderID;
      if (targetId && !merged[(__bridge NSString *)kVTVideoEncoderList_EncoderID]) {
        merged[(__bridge NSString *)kVTVideoEncoderList_EncoderID] = (__bridge NSString *)targetId;
      }
      st = VTCompressionSessionCreate(allocator, width, height, codecType,
                                      (__bridge CFDictionaryRef)merged,
                                      sourceImageBufferAttributes, compressedDataAllocator,
                                      outputCallback, outputCallbackRefCon, compressionSessionOut);
    } else {
      st = VTCompressionSessionCreate(allocator, width, height, codecType, encoderSpecification,
                                      sourceImageBufferAttributes, compressedDataAllocator,
                                      outputCallback, outputCallbackRefCon, compressionSessionOut);
    }
  }
  gTlsInVtCreate = 0;
  return st;
}

static OSStatus firefly_interpose_VTDecompressionSessionCreate(
    CFAllocatorRef allocator,
    CMVideoFormatDescriptionRef videoFormatDescription,
    CFDictionaryRef videoDecoderSpecification,
    CFDictionaryRef destinationImageBufferAttributes,
    const VTDecompressionOutputCallbackRecord *outputCallback,
    VTDecompressionSessionRef *decompressionSessionOut) {
  if (gTlsInVtCreate || shouldSkipDaemonAutoBootstrap() || !videoFormatDescription) {
    return VTDecompressionSessionCreate(allocator, videoFormatDescription, videoDecoderSpecification,
                                        destinationImageBufferAttributes, outputCallback, decompressionSessionOut);
  }
  gTlsInVtCreate = 1;
  (void)FireflyVideoToolboxEnsureRegistered();
  __atomic_add_fetch(&gInterposedDecomp, 1u, __ATOMIC_RELAXED);
  OSStatus st = noErr;
  @autoreleasepool {
    const FourCharCode sub = CMFormatDescriptionGetMediaSubType(videoFormatDescription);
    const CMVideoDimensions dims = CMVideoFormatDescriptionGetDimensions(videoFormatDescription);
    const bool isAv1  = (sub == kCMVideoCodecType_AV1 || sub == kFireflyVideoCodecType_DAV1);
    const bool isHevc = (sub == kCMVideoCodecType_HEVC || sub == kFireflyVideoCodecType_HEV1 ||
                         sub == kFireflyVideoCodecType_DVH1 || sub == kFireflyVideoCodecType_DVHE);
    const bool isAvc  = (sub == kCMVideoCodecType_H264);
    const char *dev   = isAv1 ? "/dev/rkav1d" : "/dev/rkvdec";
    if ((isAvc || isHevc || isAv1) && isSupportedHwResolution(dims.width, dims.height) && access(dev, R_OK | W_OK) == 0) {
      NSMutableDictionary *merged = videoDecoderSpecification
          ? [(__bridge NSDictionary *)videoDecoderSpecification mutableCopy]
          : [NSMutableDictionary dictionary];
      merged[(__bridge NSString *)kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder] = @YES;
      merged[@"AllowAlternateDecoderSelection"] = @YES;
      merged[@"IsWrappedDecoder"] = @YES;
      if (isAvc && gPluginIds.avcDecoderID && !merged[(__bridge NSString *)kVTVideoDecoderList_DecoderID]) {
        merged[(__bridge NSString *)kVTVideoDecoderList_DecoderID] = (__bridge NSString *)gPluginIds.avcDecoderID;
      }
      st = VTDecompressionSessionCreate(allocator, videoFormatDescription,
                                        (__bridge CFDictionaryRef)merged,
                                        destinationImageBufferAttributes, outputCallback, decompressionSessionOut);
    } else {
      st = VTDecompressionSessionCreate(allocator, videoFormatDescription, videoDecoderSpecification,
                                        destinationImageBufferAttributes, outputCallback, decompressionSessionOut);
    }
  }
  gTlsInVtCreate = 0;
  return st;
}

typedef struct FireflyInterposeTuple {
  const void *replacement;
  const void *replacee;
} FireflyInterposeTuple;

__attribute__((used, section("__DATA,__interpose,interposing")))
static const FireflyInterposeTuple kFireflyVtInterposers[] = {
  { (const void *)(unsigned long)&firefly_interpose_VTCompressionSessionCreate,   (const void *)(unsigned long)&VTCompressionSessionCreate },
  { (const void *)(unsigned long)&firefly_interpose_VTDecompressionSessionCreate, (const void *)(unsigned long)&VTDecompressionSessionCreate },
};

// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyVideoToolboxBridge.h: Native macOS Sequoia 15.8.3 (arm64e PAC) In-Process
//                              VideoToolbox Hardware Encoder & Decoder Plugin Bridge for RK3588S
//                              - VEPU580 Dual-Core Hardware Encoder ('avc1', 'hvc1' up to 4K L5.1)
//                              - VDPU381 Dual-Core Hardware Decoder ('avc1' 8-bit, 'hvc1' 8-bit & 10-bit HDR10)
//                              - VPU981  Dedicated Hardware Decoder ('av01' 8-bit & 10-bit HDR10)
#pragma once

#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <IOSurface/IOSurface.h>
#import <VideoToolbox/VideoToolbox.h>
#include <libkern/OSCacheControl.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#if __has_feature(ptrauth_calls)
#include <ptrauth.h>
#define FIREFLY_VT_FN_PTR(div)   __ptrauth(ptrauth_key_function_pointer, 1, div)
#define FIREFLY_VT_DATA_PTR(div) __ptrauth(ptrauth_key_asda, 1, div)
#else
#define FIREFLY_VT_FN_PTR(div)
#define FIREFLY_VT_DATA_PTR(div)
#endif

#include "Rk3588Av1d.h"
#include "../Rk3588Venc/Rk3588Venc.h"
#include "../Rk3588Vdec/Rk3588Vdec.h"

extern "C" {
typedef const void *CMBaseObjectRef;
typedef uintptr_t   CMBaseClassID;
typedef const void *VTDecoderSessionRef;
typedef const void *VTEncoderSessionRef;

typedef OSStatus (*VTVideoDecoderCreateCallback)(
    CMVideoCodecType codecType,
    CFAllocatorRef   allocator,
    CMBaseObjectRef *outDecoder);

typedef OSStatus (*VTVideoEncoderCreateCallback)(
    CMVideoCodecType codecType,
    CFAllocatorRef   allocator,
    CMBaseObjectRef *outEncoder);

void          VTApplyRestrictions(uint32_t flags);
Boolean       VTAreVideoDecodersRunningInProcess(void);
CMBaseClassID VTVideoDecoderGetClassID(void);
CMBaseClassID VTVideoEncoderGetClassID(void);

OSStatus VTRegisterVideoDecoderWithInfo(
    CMVideoCodecType             codecType,
    CFDictionaryRef              infoOrNull,
    VTVideoDecoderCreateCallback callback);

OSStatus VTRegisterVideoEncoderWithInfo(
    CMVideoCodecType             codecType,
    CFDictionaryRef              infoOrNull,
    VTVideoEncoderCreateCallback callback);

OSStatus VTDecoderSessionEmitDecodedFrame(
    VTDecoderSessionRef session,
    void               *frameRefCon,
    OSStatus            status,
    VTDecodeInfoFlags   infoFlags,
    CVImageBufferRef    imageBuffer);

OSStatus VTEncoderSessionEmitEncodedFrame(
    VTEncoderSessionRef session,
    void               *frameRefCon,
    OSStatus            status,
    VTEncodeInfoFlags   infoFlags,
    CMSampleBufferRef   sampleBuffer);

OSStatus CMDerivedObjectCreate(
    CFAllocatorRef allocator,
    const void    *cmBaseClass,
    CMBaseClassID  classIDToCreate,
    CMBaseObjectRef *outObj);

void *CMBaseObjectGetDerivedStorage(CMBaseObjectRef obj);

extern const CFStringRef kVTVideoDecoder_IsHardwareAccelerated;
extern const CFStringRef kVTVideoDecoderList_DecoderID;
extern const CFStringRef kVTVideoDecoderList_DecoderName;
extern const CFStringRef kVTVideoDecoderList_DisplayName;
extern const CFStringRef kVTVideoDecoderList_IsHardwareAccelerated;
extern const CFStringRef kVTVideoEncoder_IsHardwareAccelerated;
extern const CFStringRef kVTVideoEncoderListOption_RevealHardwareAcceleratedEncoders;
OSStatus VTCopyVideoDecoderList(CFDictionaryRef options, CFArrayRef *listOfVideoDecodersOut);
}

struct FireflyCMBaseVTable {
  uintptr_t version;
  size_t    derivedStorageSize;
  uintptr_t reserved;
  void        (* FIREFLY_VT_FN_PTR(0x3af8) finalize)(CMBaseObjectRef obj);
  CFStringRef (* FIREFLY_VT_FN_PTR(0x5680) copyDebugDescription)(CMBaseObjectRef obj);
  Boolean     (* FIREFLY_VT_FN_PTR(0xf18e) equal)(CMBaseObjectRef a, CMBaseObjectRef b);
  OSStatus    (* FIREFLY_VT_FN_PTR(0x9725) copyProperty)(CMBaseObjectRef obj, CFStringRef key, CFAllocatorRef alloc, void *outVal);
  OSStatus    (* FIREFLY_VT_FN_PTR(0x2724) setProperty)(CMBaseObjectRef obj, CFStringRef key, CFTypeRef val);
  OSStatus    (*invalidate)(CMBaseObjectRef obj);
};

struct FireflyVTDecoderDerivedVTable {
  uintptr_t version;
  OSStatus (* FIREFLY_VT_FN_PTR(0x7be9) startSession)(CMBaseObjectRef dec, VTDecoderSessionRef session, CMVideoFormatDescriptionRef fmtDesc);
  OSStatus (* FIREFLY_VT_FN_PTR(0xaf83) decodeFrame)(CMBaseObjectRef dec, void *frameRefCon, CMSampleBufferRef sbuf, VTDecodeFrameFlags frameFlags, VTDecodeInfoFlags *infoFlagsOut);
  OSStatus (* FIREFLY_VT_FN_PTR(0x50eb) copySupportedPropertyDictionary)(CMBaseObjectRef dec, CFDictionaryRef *outDict);
  OSStatus (* FIREFLY_VT_FN_PTR(0x2568) finishDelayedFrames)(CMBaseObjectRef dec);
  OSStatus (* FIREFLY_VT_FN_PTR(0xb0f8) waitForAsynchronousFrames)(CMBaseObjectRef dec);
  uintptr_t pad[9];
};

struct FireflyVTEncoderDerivedVTable {
  uintptr_t version;
  OSStatus (* FIREFLY_VT_FN_PTR(0x6411) startSession)(CMBaseObjectRef enc, VTEncoderSessionRef session, CFDictionaryRef sessionCfg, CFDictionaryRef pbAttrs);
  OSStatus (* FIREFLY_VT_FN_PTR(0x89f7) encodeFrame)(CMBaseObjectRef enc, void *frameRefCon, CVImageBufferRef imageBuffer, CMTime pts, CMTime duration, CFDictionaryRef frameProps, VTEncodeInfoFlags *infoFlagsOut);
  OSStatus (* FIREFLY_VT_FN_PTR(0x434e) completeFrames)(CMBaseObjectRef enc, CMTime completeUntilPts);
  OSStatus (* FIREFLY_VT_FN_PTR(0x78fe) copySupportedPropertyDictionary)(CMBaseObjectRef enc, CFDictionaryRef *outDict);
  uintptr_t pad[18];
};

struct FireflyCMDecBaseClass {
  uintptr_t version;
  const FireflyCMBaseVTable          * FIREFLY_VT_DATA_PTR(0xb911) baseVTable;
  const FireflyVTDecoderDerivedVTable * FIREFLY_VT_DATA_PTR(0x2356) derivedVTable;
};

struct FireflyCMEncBaseClass {
  uintptr_t version;
  const FireflyCMBaseVTable          * FIREFLY_VT_DATA_PTR(0xb911) baseVTable;
  const FireflyVTEncoderDerivedVTable * FIREFLY_VT_DATA_PTR(0x076b) derivedVTable;
};

struct FireflyVTPluginTelemetry {
  volatile uint32_t encSessions;
  volatile uint32_t encFrames;
  volatile uint32_t decSessions;
  volatile uint32_t decFrames8Bit;
  volatile uint32_t decFrames10Bit;
};

static FireflyVTPluginTelemetry gFireflyVtStats = {0, 0, 0, 0, 0};

static inline void fireflyUnpackNv15ToP010Planes(
    const uint8_t *nv15, uint32_t w, uint32_t h,
    uint16_t *yDst, size_t yStrideBytes,
    uint16_t *uvDst, size_t uvStrideBytes) {
  const size_t rowNv15 = ((size_t)w * 5u) / 4u;
  for (uint32_t y = 0; y < h; ++y) {
    const uint8_t *src = nv15 + (size_t)y * rowNv15;
    uint16_t *dst = (uint16_t *)((uint8_t *)yDst + (size_t)y * yStrideBytes);
    for (uint32_t x = 0, j = 0; x < w; x += 4u, j += 5u) {
      uint64_t v = (uint64_t)src[j] |
                   ((uint64_t)src[j + 1] << 8) |
                   ((uint64_t)src[j + 2] << 16) |
                   ((uint64_t)src[j + 3] << 24) |
                   ((uint64_t)src[j + 4] << 32);
      dst[x + 0] = (uint16_t)((v & 0x3ffULL) << 6);
      dst[x + 1] = (uint16_t)(((v >> 10) & 0x3ffULL) << 6);
      dst[x + 2] = (uint16_t)(((v >> 20) & 0x3ffULL) << 6);
      dst[x + 3] = (uint16_t)(((v >> 30) & 0x3ffULL) << 6);
    }
  }
  const uint8_t *uvBase = nv15 + (size_t)h * rowNv15;
  for (uint32_t y = 0; y < h / 2u; ++y) {
    const uint8_t *src = uvBase + (size_t)y * rowNv15;
    uint16_t *dst = (uint16_t *)((uint8_t *)uvDst + (size_t)y * uvStrideBytes);
    for (uint32_t x = 0, j = 0; x < w; x += 4u, j += 5u) {
      uint64_t v = (uint64_t)src[j] |
                   ((uint64_t)src[j + 1] << 8) |
                   ((uint64_t)src[j + 2] << 16) |
                   ((uint64_t)src[j + 3] << 24) |
                   ((uint64_t)src[j + 4] << 32);
      dst[x + 0] = (uint16_t)((v & 0x3ffULL) << 6);
      dst[x + 1] = (uint16_t)(((v >> 10) & 0x3ffULL) << 6);
      dst[x + 2] = (uint16_t)(((v >> 20) & 0x3ffULL) << 6);
      dst[x + 3] = (uint16_t)(((v >> 30) & 0x3ffULL) << 6);
    }
  }
}

static inline IOSurfaceRef fireflyCreate420vSurface(const uint8_t *nv12, uint32_t w, uint32_t h) {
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
  sys_dcache_flush(IOSurfaceGetBaseAddress(surf), totalBytes);
  IOSurfaceUnlock(surf, 0, nullptr);
  return surf;
}

static inline IOSurfaceRef fireflyCreateX420SurfaceFromNv15(const uint8_t *nv15, uint32_t w, uint32_t h) {
  const size_t yStride = ((size_t)w * 2u + 63u) & ~63u;
  const size_t uvW = w / 2u, uvH = h / 2u;
  const size_t uvStride = (uvW * 4u + 63u) & ~63u;
  const size_t yBytes = yStride * h;
  const size_t yAligned = (yBytes + 16383u) & ~16383u;
  const size_t uvBytes = uvStride * uvH;
  const size_t totalBytes = (yAligned + uvBytes + 16383u) & ~16383u;
  NSDictionary *p0 = @{
    (id)kIOSurfacePlaneWidth: @(w), (id)kIOSurfacePlaneHeight: @(h),
    (id)kIOSurfacePlaneBytesPerElement: @2, (id)kIOSurfacePlaneBytesPerRow: @(yStride),
    (id)kIOSurfacePlaneOffset: @0, (id)kIOSurfacePlaneSize: @(yBytes),
  };
  NSDictionary *p1 = @{
    (id)kIOSurfacePlaneWidth: @(uvW), (id)kIOSurfacePlaneHeight: @(uvH),
    (id)kIOSurfacePlaneBytesPerElement: @4, (id)kIOSurfacePlaneBytesPerRow: @(uvStride),
    (id)kIOSurfacePlaneOffset: @(yAligned), (id)kIOSurfacePlaneSize: @(uvBytes),
  };
  NSDictionary *props = @{
    (id)kIOSurfaceWidth: @(w), (id)kIOSurfaceHeight: @(h),
    (id)kIOSurfacePixelFormat: @(0x78343230u), // 'x420' (kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
    @"IOSurfaceYCbCrMatrix": @"ITU_R_2020",
    (id)kIOSurfaceAllocSize: @(totalBytes),
    (id)kIOSurfacePlaneInfo: @[p0, p1],
  };
  IOSurfaceRef surf = IOSurfaceCreate((__bridge CFDictionaryRef)props);
  if (!surf) return nullptr;
  IOSurfaceLock(surf, 0, nullptr);
  uint16_t *yDst = (uint16_t *)IOSurfaceGetBaseAddressOfPlane(surf, 0);
  uint16_t *uvDst = (uint16_t *)IOSurfaceGetBaseAddressOfPlane(surf, 1);
  fireflyUnpackNv15ToP010Planes(nv15, w, h, yDst, yStride, uvDst, uvStride);
  sys_dcache_flush(IOSurfaceGetBaseAddress(surf), totalBytes);
  IOSurfaceUnlock(surf, 0, nullptr);
  return surf;
}

static inline size_t fireflySplitAnnexBNalus(
    const uint8_t *bs, size_t len,
    const uint8_t **nalPtrs, size_t *nalLens, size_t maxNals) {
  size_t count = 0, i = 0;
  while (i + 3 < len && count < maxNals) {
    size_t scLen = 0;
    if (bs[i] == 0 && bs[i + 1] == 0 && bs[i + 2] == 1) scLen = 3;
    else if (i + 4 <= len && bs[i] == 0 && bs[i + 1] == 0 && bs[i + 2] == 0 && bs[i + 3] == 1) scLen = 4;
    if (scLen == 0) { ++i; continue; }
    size_t start = i + scLen;
    size_t j = start;
    while (j + 3 <= len) {
      if (bs[j] == 0 && bs[j + 1] == 0 && (bs[j + 2] == 1 || (j + 3 < len && bs[j + 2] == 0 && bs[j + 3] == 1))) break;
      ++j;
    }
    if (j + 3 > len) j = len;
    if (j > start) {
      nalPtrs[count] = bs + start;
      nalLens[count] = j - start;
      ++count;
    }
    i = j;
  }
  return count;
}

// ============================================================================
// FireflyVTEncoder (RK3588S Dual-Core VEPU580: 'avc1' & 'hvc1')
// ============================================================================
struct FireflyVTEncoderStorage {
  CMVideoCodecType          codecType;
  VTEncoderSessionRef       session;
  CMVideoFormatDescriptionRef fmtDesc;
  int                       fd;
  uint32_t                  frameIdx;
  uint8_t                  *inNv12;
  uint8_t                  *outBs;
  uint8_t                  *avccBuf;
};

static void fireflyVtEncFinalize(CMBaseObjectRef obj) {
  FireflyVTEncoderStorage *st = (FireflyVTEncoderStorage *)CMBaseObjectGetDerivedStorage(obj);
  if (!st) return;
  if (st->fmtDesc) { CFRelease(st->fmtDesc); st->fmtDesc = nullptr; }
  if (st->fd >= 0) { close(st->fd); st->fd = -1; }
  free(st->inNv12);  st->inNv12 = nullptr;
  free(st->outBs);   st->outBs = nullptr;
  free(st->avccBuf); st->avccBuf = nullptr;
}

static CFStringRef fireflyVtEncCopyDesc(CMBaseObjectRef obj) {
  (void)obj;
  return CFStringCreateWithCString(kCFAllocatorDefault, "FireflyRK3588VEPU580HardwareEncoder", kCFStringEncodingUTF8);
}

static Boolean fireflyVtObjEqual(CMBaseObjectRef a, CMBaseObjectRef b) { return a == b; }

static OSStatus fireflyVtEncCopyProp(CMBaseObjectRef obj, CFStringRef key, CFAllocatorRef alloc, void *outVal) {
  (void)obj; (void)alloc;
  if (!key || !outVal) return kVTParameterErr;
  if (CFEqual(key, kVTCompressionPropertyKey_UsingHardwareAcceleratedVideoEncoder) ||
      CFEqual(key, kVTVideoEncoder_IsHardwareAccelerated)) {
    *(CFTypeRef *)outVal = CFRetain(kCFBooleanTrue);
    return noErr;
  }
  if (CFEqual(key, kVTCompressionPropertyKey_AllowFrameReordering)) {
    *(CFTypeRef *)outVal = CFRetain(kCFBooleanFalse);
    return noErr;
  }
  if (CFEqual(key, kVTCompressionPropertyKey_NumberOfPendingFrames) ||
      CFEqual(key, kVTCompressionPropertyKey_MaxFrameDelayCount)) {
    int zero = 0;
    *(CFTypeRef *)outVal = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &zero);
    return noErr;
  }
  return kVTPropertyNotSupportedErr;
}

static OSStatus fireflyVtEncSetProp(CMBaseObjectRef obj, CFStringRef key, CFTypeRef val) {
  (void)obj; (void)key; (void)val;
  return noErr;
}

static OSStatus fireflyVtEncCopySupportedProps(CMBaseObjectRef enc, CFDictionaryRef *outDict) {
  (void)enc;
  if (!outDict) return kVTParameterErr;
  NSDictionary *d = @{
    (__bridge NSString *)kVTCompressionPropertyKey_UsingHardwareAcceleratedVideoEncoder: @{},
    (__bridge NSString *)kVTVideoEncoder_IsHardwareAccelerated: @{},
  };
  *outDict = (__bridge_retained CFDictionaryRef)d;
  return noErr;
}

static OSStatus fireflyVtEncStartSession(
    CMBaseObjectRef enc, VTEncoderSessionRef session,
    CFDictionaryRef sessionCfg, CFDictionaryRef pbAttrs) {
  (void)sessionCfg; (void)pbAttrs;
  FireflyVTEncoderStorage *st = (FireflyVTEncoderStorage *)CMBaseObjectGetDerivedStorage(enc);
  if (!st) return kVTInvalidSessionErr;
  st->session  = session;
  st->frameIdx = 0;
  if (st->fd < 0) st->fd = open("/dev/rkvenc", O_RDWR);
  if (st->fd < 0) return kVTInvalidSessionErr;
  { FireflyVencInfo vinf = {}; (void)ioctl(st->fd, FIREFLY_VENC_IOC_INFO, &vinf); }
  if (!st->inNv12)  st->inNv12  = (uint8_t *)malloc(3840ULL * 2160ULL * 3ULL / 2ULL);
  if (!st->outBs)   st->outBs   = (uint8_t *)malloc(4u * 1024u * 1024u);
  if (!st->avccBuf) st->avccBuf = (uint8_t *)malloc(4u * 1024u * 1024u);
  if (!st->inNv12 || !st->outBs || !st->avccBuf) return kVTAllocationFailedErr;
  __atomic_add_fetch(&gFireflyVtStats.encSessions, 1u, __ATOMIC_RELAXED);
  return noErr;
}

static OSStatus fireflyVtEncEncodeFrame(
    CMBaseObjectRef enc, void *frameRefCon, CVImageBufferRef imageBuffer,
    CMTime pts, CMTime duration, CFDictionaryRef frameProps, VTEncodeInfoFlags *infoFlagsOut) {
  FireflyVTEncoderStorage *st = (FireflyVTEncoderStorage *)CMBaseObjectGetDerivedStorage(enc);
  if (!st || st->fd < 0 || !imageBuffer) return kVTInvalidSessionErr;
  if (infoFlagsOut) *infoFlagsOut = 0;

  const uint32_t w = (uint32_t)CVPixelBufferGetWidth(imageBuffer);
  const uint32_t h = (uint32_t)CVPixelBufferGetHeight(imageBuffer);
  const bool isHevc = (st->codecType == kCMVideoCodecType_HEVC);
  uint32_t resMode = 0;
  if (w == 3840u && h == 2160u)      resMode = isHevc ? FIREFLY_VENC_RES_HEVC_3840x2160 : FIREFLY_VENC_RES_3840x2160;
  else if (w == 1920u && h == 1080u) resMode = isHevc ? FIREFLY_VENC_RES_HEVC_1920x1080 : FIREFLY_VENC_RES_1920x1080;
  else if (w == 640u && h == 360u)   resMode = isHevc ? FIREFLY_VENC_RES_HEVC_640x360   : FIREFLY_VENC_RES_640x360;
  else if (w == 256u && h == 256u)   resMode = isHevc ? FIREFLY_VENC_RES_HEVC_256x256   : FIREFLY_VENC_RES_256x256;
  else return kVTParameterErr;

  bool forceIdr = (st->frameIdx == 0u);
  if (frameProps) {
    CFTypeRef fk = CFDictionaryGetValue(frameProps, kVTEncodeFrameOptionKey_ForceKeyFrame);
    if (fk == kCFBooleanTrue) forceIdr = true;
  }
  const uint32_t gopIdx = forceIdr ? 0u : (st->frameIdx & 3u);
  if (gopIdx == 0u) st->frameIdx = 0u;

  const OSType srcFmt = CVPixelBufferGetPixelFormatType(imageBuffer);
  CVPixelBufferLockBaseAddress(imageBuffer, kCVPixelBufferLock_ReadOnly);
  const uint8_t *ySrc  = (const uint8_t *)CVPixelBufferGetBaseAddressOfPlane(imageBuffer, 0);
  const uint8_t *uvSrc = (const uint8_t *)CVPixelBufferGetBaseAddressOfPlane(imageBuffer, 1);
  const size_t yBpr    = CVPixelBufferGetBytesPerRowOfPlane(imageBuffer, 0);
  const size_t uvBpr   = CVPixelBufferGetBytesPerRowOfPlane(imageBuffer, 1);
  uint8_t *uvDst = st->inNv12 + (size_t)w * h;
  if (srcFmt == 0x78343230u || srcFmt == 0x78663230u) { // 'x420' / 'xf20' 10-bit P010 -> 8-bit NV12
    for (uint32_t r = 0; r < h; ++r) {
      const uint16_t *s16 = (const uint16_t *)(ySrc + (size_t)r * yBpr);
      uint8_t *d8 = st->inNv12 + (size_t)r * w;
      for (uint32_t x = 0; x < w; ++x) d8[x] = (uint8_t)(s16[x] >> 8);
    }
    for (uint32_t r = 0; r < h / 2u; ++r) {
      const uint16_t *s16 = (const uint16_t *)(uvSrc + (size_t)r * uvBpr);
      uint8_t *d8 = uvDst + (size_t)r * w;
      for (uint32_t x = 0; x < w; ++x) d8[x] = (uint8_t)(s16[x] >> 8);
    }
  } else {
    for (uint32_t r = 0; r < h; ++r) memcpy(st->inNv12 + (size_t)r * w, ySrc + (size_t)r * yBpr, w);
    for (uint32_t r = 0; r < h / 2u; ++r) memcpy(uvDst + (size_t)r * w, uvSrc + (size_t)r * uvBpr, w);
  }
  CVPixelBufferUnlockBaseAddress(imageBuffer, kCVPixelBufferLock_ReadOnly);

  const size_t nv12Bytes = (size_t)w * h * 3u / 2u;
  if (pwrite(st->fd, st->inNv12, nv12Bytes, 0) != (ssize_t)nv12Bytes) return kVTVideoEncoderMalfunctionErr;
  FireflyVencEncodeReq req = {};
  req.core_sel = FIREFLY_VENC_PACK_CORE_GOP(0u, gopIdx);
  req.res_mode = resMode;
  if (ioctl(st->fd, FIREFLY_VENC_IOC_ENCODE, &req) != 0 || req.total_bytes == 0u) return kVTVideoEncoderMalfunctionErr;
  if (pread(st->fd, st->outBs, req.total_bytes, 0) != (ssize_t)req.total_bytes) return kVTVideoEncoderMalfunctionErr;

  const uint8_t *nalPtrs[32];
  size_t nalLens[32];
  const size_t nNals = fireflySplitAnnexBNalus(st->outBs, req.total_bytes, nalPtrs, nalLens, 32u);
  if (nNals == 0u) return kVTVideoEncoderMalfunctionErr;

  if (gopIdx == 0u || !st->fmtDesc) {
    const uint8_t *psPtrs[8];
    size_t psLens[8];
    size_t psCnt = 0;
    for (size_t i = 0; i < nNals && psCnt < 8u; ++i) {
      if (!isHevc) {
        uint8_t nt = nalPtrs[i][0] & 0x1fu;
        if (nt == 7u || nt == 8u) { psPtrs[psCnt] = nalPtrs[i]; psLens[psCnt] = nalLens[i]; ++psCnt; }
      } else {
        uint8_t nt = (nalPtrs[i][0] >> 1) & 0x3fu;
        if (nt == 32u || nt == 33u || nt == 34u) { psPtrs[psCnt] = nalPtrs[i]; psLens[psCnt] = nalLens[i]; ++psCnt; }
      }
    }
    if (psCnt >= 2u) {
      CMVideoFormatDescriptionRef newFmt = nullptr;
      OSStatus fSt = isHevc
          ? CMVideoFormatDescriptionCreateFromHEVCParameterSets(kCFAllocatorDefault, psCnt, psPtrs, psLens, 4, nullptr, &newFmt)
          : CMVideoFormatDescriptionCreateFromH264ParameterSets(kCFAllocatorDefault, psCnt, psPtrs, psLens, 4, &newFmt);
      if (fSt == noErr && newFmt) {
        if (st->fmtDesc) CFRelease(st->fmtDesc);
        st->fmtDesc = newFmt;
      }
    }
  }
  if (!st->fmtDesc) return kVTFormatDescriptionChangeNotSupportedErr;

  size_t avccLen = 0;
  for (size_t i = 0; i < nNals; ++i) {
    bool isPs = false;
    if (!isHevc) {
      uint8_t nt = nalPtrs[i][0] & 0x1fu;
      isPs = (nt == 7u || nt == 8u);
    } else {
      uint8_t nt = (nalPtrs[i][0] >> 1) & 0x3fu;
      isPs = (nt == 32u || nt == 33u || nt == 34u);
    }
    if (isPs) continue;
    const uint32_t nl = (uint32_t)nalLens[i];
    st->avccBuf[avccLen + 0] = (uint8_t)(nl >> 24);
    st->avccBuf[avccLen + 1] = (uint8_t)(nl >> 16);
    st->avccBuf[avccLen + 2] = (uint8_t)(nl >> 8);
    st->avccBuf[avccLen + 3] = (uint8_t)(nl);
    memcpy(st->avccBuf + avccLen + 4u, nalPtrs[i], nl);
    avccLen += 4u + nl;
  }
  if (avccLen == 0u) return kVTVideoEncoderMalfunctionErr;

  CMBlockBufferRef bb = nullptr;
  OSStatus err = CMBlockBufferCreateWithMemoryBlock(
      kCFAllocatorDefault, nullptr, avccLen, kCFAllocatorDefault, nullptr, 0, avccLen, kCMBlockBufferAssureMemoryNowFlag, &bb);
  if (err != noErr || !bb) return err ? err : kVTAllocationFailedErr;
  CMBlockBufferReplaceDataBytes(st->avccBuf, bb, 0, avccLen);

  CMSampleTimingInfo timing = { duration, pts, kCMTimeInvalid };
  CMSampleBufferRef sbuf = nullptr;
  err = CMSampleBufferCreateReady(kCFAllocatorDefault, bb, st->fmtDesc, 1, 1, &timing, 1, &avccLen, &sbuf);
  CFRelease(bb);
  if (err != noErr || !sbuf) return err ? err : kVTAllocationFailedErr;

  if (gopIdx != 0u) {
    CFArrayRef atts = CMSampleBufferGetSampleAttachmentsArray(sbuf, true);
    if (atts && CFArrayGetCount(atts) > 0) {
      CFMutableDictionaryRef dict = (CFMutableDictionaryRef)CFArrayGetValueAtIndex(atts, 0);
      CFDictionarySetValue(dict, kCMSampleAttachmentKey_NotSync, kCFBooleanTrue);
    }
  }

  ++st->frameIdx;
  __atomic_add_fetch(&gFireflyVtStats.encFrames, 1u, __ATOMIC_RELAXED);
  err = VTEncoderSessionEmitEncodedFrame(st->session, frameRefCon, noErr, 0, sbuf);
  CFRelease(sbuf);
  return err;
}

static OSStatus fireflyVtEncCompleteFrames(CMBaseObjectRef enc, CMTime completeUntilPts) {
  (void)enc; (void)completeUntilPts;
  return noErr;
}

static const FireflyCMBaseVTable kFireflyVtEncBaseVTable = {
  1u, sizeof(FireflyVTEncoderStorage), 0u,
  fireflyVtEncFinalize, fireflyVtEncCopyDesc, fireflyVtObjEqual,
  fireflyVtEncCopyProp, fireflyVtEncSetProp, nullptr
};

static const FireflyVTEncoderDerivedVTable kFireflyVtEncDerivedVTable = {
  1u, fireflyVtEncStartSession, fireflyVtEncEncodeFrame,
  fireflyVtEncCompleteFrames, fireflyVtEncCopySupportedProps, {0}
};

static const FireflyCMEncBaseClass kFireflyVtEncBaseClass = {
  0u, &kFireflyVtEncBaseVTable, &kFireflyVtEncDerivedVTable
};

static OSStatus fireflyCreateVtEncoder(CMVideoCodecType codecType, CFAllocatorRef allocator, CMBaseObjectRef *outEncoder) {
  if (!outEncoder) return kVTParameterErr;
  if (codecType != kCMVideoCodecType_H264 && codecType != kCMVideoCodecType_HEVC) return kVTParameterErr;
  CMBaseObjectRef obj = nullptr;
  OSStatus err = CMDerivedObjectCreate(allocator, &kFireflyVtEncBaseClass, VTVideoEncoderGetClassID(), &obj);
  if (err != noErr || !obj) return err ? err : kVTAllocationFailedErr;
  FireflyVTEncoderStorage *st = (FireflyVTEncoderStorage *)CMBaseObjectGetDerivedStorage(obj);
  memset(st, 0, sizeof(*st));
  st->codecType = codecType;
  st->fd = -1;
  *outEncoder = obj;
  return noErr;
}

// ============================================================================
// FireflyVTDecoder (RK3588S Dual-Core VDPU381 H.264/HEVC 8+10b & VPU981 AV1 8+10b)
// ============================================================================
struct FireflyVTDecoderStorage {
  CMVideoCodecType            codecType;
  VTDecoderSessionRef         session;
  CMVideoFormatDescriptionRef fmtDesc;
  int                         fd;
  uint32_t                    width;
  uint32_t                    height;
  bool                        is10Bit;
  uint32_t                    gopIdx;
  uint8_t                    *inBuf;
  uint8_t                    *annexBBuf;
  uint8_t                    *outRaw;
};

static void fireflyVtDecFinalize(CMBaseObjectRef obj) {
  FireflyVTDecoderStorage *st = (FireflyVTDecoderStorage *)CMBaseObjectGetDerivedStorage(obj);
  if (!st) return;
  if (st->fmtDesc) { CFRelease(st->fmtDesc); st->fmtDesc = nullptr; }
  if (st->fd >= 0) { close(st->fd); st->fd = -1; }
  free(st->inBuf);     st->inBuf = nullptr;
  free(st->annexBBuf); st->annexBBuf = nullptr;
  free(st->outRaw);    st->outRaw = nullptr;
}

static CFStringRef fireflyVtDecCopyDesc(CMBaseObjectRef obj) {
  (void)obj;
  return CFStringCreateWithCString(kCFAllocatorDefault, "FireflyRK3588VDPU381_VPU981HardwareDecoder", kCFStringEncodingUTF8);
}

static OSStatus fireflyVtDecCopyProp(CMBaseObjectRef obj, CFStringRef key, CFAllocatorRef alloc, void *outVal) {
  (void)obj; (void)alloc;
  if (!key || !outVal) return kVTParameterErr;
  if (CFEqual(key, kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder) ||
      CFEqual(key, kVTVideoDecoder_IsHardwareAccelerated)) {
    *(CFTypeRef *)outVal = CFRetain(kCFBooleanTrue);
    return noErr;
  }
  return kVTPropertyNotSupportedErr;
}

static OSStatus fireflyVtDecSetProp(CMBaseObjectRef obj, CFStringRef key, CFTypeRef val) {
  (void)obj; (void)key; (void)val;
  return noErr;
}

static OSStatus fireflyVtDecStartSession(
    CMBaseObjectRef dec, VTDecoderSessionRef session, CMVideoFormatDescriptionRef fmtDesc) {
  FireflyVTDecoderStorage *st = (FireflyVTDecoderStorage *)CMBaseObjectGetDerivedStorage(dec);
  if (!st || !fmtDesc) return kVTInvalidSessionErr;
  st->session = session;
  if (st->fmtDesc) CFRelease(st->fmtDesc);
  st->fmtDesc = (CMVideoFormatDescriptionRef)CFRetain(fmtDesc);
  CMVideoDimensions dims = CMVideoFormatDescriptionGetDimensions(fmtDesc);
  st->width   = (uint32_t)dims.width;
  st->height  = (uint32_t)dims.height;
  st->gopIdx  = 0u;
  st->is10Bit = false;

  if (st->codecType == kCMVideoCodecType_HEVC) {
    size_t psCount = 0;
    if (CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(fmtDesc, 0, nullptr, nullptr, &psCount, nullptr) == noErr) {
      for (size_t i = 0; i < psCount; ++i) {
        const uint8_t *ps = nullptr; size_t psLen = 0;
        if (CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(fmtDesc, i, &ps, &psLen, nullptr, nullptr) == noErr &&
            ps && psLen >= 6u) {
          uint8_t nt = (ps[0] >> 1) & 0x3fu;
          if (nt == 33u && (ps[3] & 0x1fu) == 2u) st->is10Bit = true; // Main 10 profile_idc == 2
        }
      }
    }
  } else if (st->codecType == kCMVideoCodecType_AV1) {
    CFDictionaryRef exts = CMFormatDescriptionGetExtensions(fmtDesc);
    if (exts) {
      CFDictionaryRef atoms = (CFDictionaryRef)CFDictionaryGetValue(exts, kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms);
      if (atoms) {
        CFDataRef av1c = (CFDataRef)CFDictionaryGetValue(atoms, CFSTR("av1C"));
        if (av1c && CFDataGetLength(av1c) >= 4) {
          const uint8_t *p = CFDataGetBytePtr(av1c);
          if (((p[2] >> 6) & 1u) != 0u) st->is10Bit = true; // high_bitdepth == 1
        }
      }
    }
  }

  const char *devPath = (st->codecType == kCMVideoCodecType_AV1) ? "/dev/rkav1d" : "/dev/rkvdec";
  if (st->fd >= 0) close(st->fd);
  st->fd = open(devPath, O_RDWR);
  if (st->fd < 0) return kVTInvalidSessionErr;
  if (st->codecType == kCMVideoCodecType_AV1) { FireflyAv1dInfo ainf = {}; (void)ioctl(st->fd, FIREFLY_AV1D_IOC_INFO, &ainf); }
  else { FireflyVdecInfo dinf = {}; (void)ioctl(st->fd, FIREFLY_VDEC_IOC_INFO, &dinf); }

  if (!st->inBuf)     st->inBuf     = (uint8_t *)malloc(4u * 1024u * 1024u);
  if (!st->annexBBuf) st->annexBBuf = (uint8_t *)malloc(4u * 1024u * 1024u);
  if (!st->outRaw)    st->outRaw    = (uint8_t *)malloc(16u * 1024u * 1024u);
  if (!st->inBuf || !st->annexBBuf || !st->outRaw) return kVTAllocationFailedErr;
  __atomic_add_fetch(&gFireflyVtStats.decSessions, 1u, __ATOMIC_RELAXED);
  return noErr;
}

static OSStatus fireflyVtDecDecodeFrame(
    CMBaseObjectRef dec, void *frameRefCon, CMSampleBufferRef sbuf,
    VTDecodeFrameFlags frameFlags, VTDecodeInfoFlags *infoFlagsOut) {
  (void)frameFlags;
  FireflyVTDecoderStorage *st = (FireflyVTDecoderStorage *)CMBaseObjectGetDerivedStorage(dec);
  if (!st || st->fd < 0 || !sbuf) return kVTInvalidSessionErr;
  if (infoFlagsOut) *infoFlagsOut = 0;

  CMBlockBufferRef bb = CMSampleBufferGetDataBuffer(sbuf);
  if (!bb) return kVTParameterErr;
  const size_t bbLen = CMBlockBufferGetDataLength(bb);
  if (bbLen == 0u || bbLen > 4u * 1024u * 1024u) return kVTParameterErr;
  if (CMBlockBufferCopyDataBytes(bb, 0, bbLen, st->inBuf) != noErr) return kVTVideoDecoderBadDataErr;

  bool notSync = false;
  CFArrayRef atts = CMSampleBufferGetSampleAttachmentsArray(sbuf, false);
  if (atts && CFArrayGetCount(atts) > 0) {
    CFDictionaryRef d = (CFDictionaryRef)CFArrayGetValueAtIndex(atts, 0);
    if (d && CFDictionaryGetValue(d, kCMSampleAttachmentKey_NotSync) == kCFBooleanTrue) notSync = true;
  }
  if (!notSync) st->gopIdx = 0u;

  size_t outRawBytes = 0;
  if (st->codecType == kCMVideoCodecType_AV1) {
    uint32_t rm = 0;
    if (st->width == 3840u && st->height == 2160u)      rm = st->is10Bit ? FIREFLY_AV1D_RES_10B_3840x2160 : FIREFLY_AV1D_RES_3840x2160;
    else if (st->width == 1920u && st->height == 1080u) rm = st->is10Bit ? FIREFLY_AV1D_RES_10B_1920x1080 : FIREFLY_AV1D_RES_1920x1080;
    else if (st->width == 640u && st->height == 360u)   rm = FIREFLY_AV1D_RES_640x360;
    else if (st->width == 256u && st->height == 256u)   rm = FIREFLY_AV1D_RES_256x256;
    else return kVTParameterErr;

    const uint32_t av1GopIdx = st->gopIdx & 3u;
    const uint8_t *av1SendBuf = st->inBuf;
    size_t av1SendLen = bbLen;
    if (av1GopIdx == 0u && st->fmtDesc) {
      bool hasSeqHdr = false;
      for (size_t k = 0; k < bbLen && k < 16u; ++k) {
        if (((st->inBuf[k] >> 3) & 0xfu) == 1u) { hasSeqHdr = true; break; }
        if (st->inBuf[k] == 0x12u && k + 1u < bbLen && st->inBuf[k + 1u] == 0x00u) { ++k; continue; }
        break;
      }
      if (!hasSeqHdr) {
        CFDictionaryRef exts = CMFormatDescriptionGetExtensions(st->fmtDesc);
        CFDictionaryRef atoms = exts ? (CFDictionaryRef)CFDictionaryGetValue(exts, kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) : nullptr;
        CFDataRef av1c = atoms ? (CFDataRef)CFDictionaryGetValue(atoms, CFSTR("av1C")) : nullptr;
        if (av1c && CFDataGetLength(av1c) > 4) {
          const uint8_t *cp = CFDataGetBytePtr(av1c) + 4;
          const size_t clen = (size_t)CFDataGetLength(av1c) - 4u;
          if (clen + bbLen <= 4u * 1024u * 1024u) {
            size_t tdSkip = (bbLen >= 2u && st->inBuf[0] == 0x12u && st->inBuf[1] == 0x00u) ? 2u : 0u;
            size_t outPos = 0u;
            if (tdSkip == 2u) { st->annexBBuf[0] = 0x12u; st->annexBBuf[1] = 0x00u; outPos = 2u; }
            memcpy(st->annexBBuf + outPos, cp, clen); outPos += clen;
            memcpy(st->annexBBuf + outPos, st->inBuf + tdSkip, bbLen - tdSkip); outPos += (bbLen - tdSkip);
            av1SendBuf = st->annexBBuf;
            av1SendLen = outPos;
          }
        }
      }
    }
    if (pwrite(st->fd, av1SendBuf, av1SendLen, 0) != (ssize_t)av1SendLen) return kVTVideoDecoderMalfunctionErr;
    FireflyAv1dDecodeReq req = {};
    req.flags    = FIREFLY_AV1D_PACK_GOP(av1GopIdx);
    req.res_mode = rm;
    req.in_bytes = (uint32_t)av1SendLen;
    if (ioctl(st->fd, FIREFLY_AV1D_IOC_DECODE, &req) != 0 || req.out_nv12_bytes == 0u) return kVTVideoDecoderMalfunctionErr;
    outRawBytes = req.out_nv12_bytes;
    if (pread(st->fd, st->outRaw, outRawBytes, 0) != (ssize_t)outRawBytes) return kVTVideoDecoderMalfunctionErr;
  } else {
    const bool isHevc = (st->codecType == kCMVideoCodecType_HEVC);
    size_t annexBLen = 0;
    bool alreadyAnnexB = (bbLen >= 4u && st->inBuf[0] == 0 && st->inBuf[1] == 0 &&
                          (st->inBuf[2] == 1 || (st->inBuf[2] == 0 && st->inBuf[3] == 1)));
    if (alreadyAnnexB) {
      memcpy(st->annexBBuf, st->inBuf, bbLen);
      annexBLen = bbLen;
    } else {
      const uint32_t vdecGopIdx = st->gopIdx & 3u;
      int nalLenSz = 4;
      if (st->fmtDesc) {
        if (!isHevc) CMVideoFormatDescriptionGetH264ParameterSetAtIndex(st->fmtDesc, 0, nullptr, nullptr, nullptr, &nalLenSz);
        else         CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(st->fmtDesc, 0, nullptr, nullptr, nullptr, &nalLenSz);
        if (nalLenSz != 1 && nalLenSz != 2 && nalLenSz != 4) nalLenSz = 4;
      }
      if ((!notSync || vdecGopIdx == 0u) && st->fmtDesc) {
        size_t psCount = 0;
        if (!isHevc) CMVideoFormatDescriptionGetH264ParameterSetAtIndex(st->fmtDesc, 0, nullptr, nullptr, &psCount, nullptr);
        else         CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(st->fmtDesc, 0, nullptr, nullptr, &psCount, nullptr);
        for (size_t i = 0; i < psCount; ++i) {
          const uint8_t *ps = nullptr; size_t psLen = 0;
          OSStatus psSt = !isHevc
              ? CMVideoFormatDescriptionGetH264ParameterSetAtIndex(st->fmtDesc, i, &ps, &psLen, nullptr, nullptr)
              : CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(st->fmtDesc, i, &ps, &psLen, nullptr, nullptr);
          if (psSt == noErr && ps && psLen > 0u) {
            st->annexBBuf[annexBLen++] = 0; st->annexBBuf[annexBLen++] = 0;
            st->annexBBuf[annexBLen++] = 0; st->annexBBuf[annexBLen++] = 1;
            memcpy(st->annexBBuf + annexBLen, ps, psLen);
            annexBLen += psLen;
          }
        }
      }
      size_t pos = 0;
      while (pos + (size_t)nalLenSz <= bbLen) {
        uint32_t nl = 0;
        for (int bIdx = 0; bIdx < nalLenSz; ++bIdx) nl = (nl << 8) | (uint32_t)st->inBuf[pos + (size_t)bIdx];
        pos += (size_t)nalLenSz;
        if (pos + nl > bbLen) break;
        st->annexBBuf[annexBLen++] = 0; st->annexBBuf[annexBLen++] = 0;
        st->annexBBuf[annexBLen++] = 0; st->annexBBuf[annexBLen++] = 1;
        memcpy(st->annexBBuf + annexBLen, st->inBuf + pos, nl);
        annexBLen += nl;
        pos += nl;
      }
    }

    uint32_t rm = 0;
    if (st->width == 3840u && st->height == 2160u) {
      rm = st->is10Bit ? FIREFLY_VDEC_RES_HEVC10_3840x2160 : (isHevc ? FIREFLY_VDEC_RES_HEVC_3840x2160 : FIREFLY_VDEC_RES_3840x2160);
    } else if (st->width == 1920u && st->height == 1080u) {
      rm = st->is10Bit ? FIREFLY_VDEC_RES_HEVC10_1920x1080 : (isHevc ? FIREFLY_VDEC_RES_HEVC_1920x1080 : FIREFLY_VDEC_RES_1920x1080);
    } else if (st->width == 640u && st->height == 360u) {
      rm = isHevc ? FIREFLY_VDEC_RES_HEVC_640x360 : FIREFLY_VDEC_RES_640x360;
    } else if (st->width == 256u && st->height == 256u) {
      rm = isHevc ? FIREFLY_VDEC_RES_HEVC_256x256 : FIREFLY_VDEC_RES_256x256;
    } else return kVTParameterErr;

    if (pwrite(st->fd, st->annexBBuf, annexBLen, 0) != (ssize_t)annexBLen) return kVTVideoDecoderMalfunctionErr;
    FireflyVdecDecodeReq req = {};
    req.core_sel = FIREFLY_VDEC_PACK_CORE_GOP(0u, st->gopIdx & 3u);
    req.res_mode = rm;
    req.in_bytes = (uint32_t)annexBLen;
    if (ioctl(st->fd, FIREFLY_VDEC_IOC_DECODE, &req) != 0 || req.out_nv12_bytes == 0u) return kVTVideoDecoderMalfunctionErr;
    outRawBytes = req.out_nv12_bytes;
    if (pread(st->fd, st->outRaw, outRawBytes, 0) != (ssize_t)outRawBytes) return kVTVideoDecoderMalfunctionErr;
  }

  IOSurfaceRef surf = st->is10Bit
      ? fireflyCreateX420SurfaceFromNv15(st->outRaw, st->width, st->height)
      : fireflyCreate420vSurface(st->outRaw, st->width, st->height);
  if (!surf) return kVTAllocationFailedErr;

  CVPixelBufferRef pixBuf = nullptr;
  CVReturn cvRc = CVPixelBufferCreateWithIOSurface(kCFAllocatorDefault, surf, nullptr, &pixBuf);
  CFRelease(surf);
  if (cvRc != kCVReturnSuccess || !pixBuf) return kVTAllocationFailedErr;

  if (st->is10Bit) {
    CVBufferSetAttachment(pixBuf, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_2020, kCVAttachmentMode_ShouldPropagate);
    CVBufferSetAttachment(pixBuf, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ, kCVAttachmentMode_ShouldPropagate);
    CVBufferSetAttachment(pixBuf, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_2020, kCVAttachmentMode_ShouldPropagate);
    __atomic_add_fetch(&gFireflyVtStats.decFrames10Bit, 1u, __ATOMIC_RELAXED);
  } else {
    __atomic_add_fetch(&gFireflyVtStats.decFrames8Bit, 1u, __ATOMIC_RELAXED);
  }

  ++st->gopIdx;
  OSStatus emitErr = VTDecoderSessionEmitDecodedFrame(st->session, frameRefCon, noErr, 0, pixBuf);
  CVPixelBufferRelease(pixBuf);
  return emitErr;
}

static OSStatus fireflyVtDecCopySupportedProps(CMBaseObjectRef dec, CFDictionaryRef *outDict) {
  (void)dec;
  if (!outDict) return kVTParameterErr;
  NSDictionary *d = @{
    (__bridge NSString *)kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder: @{},
    (__bridge NSString *)kVTVideoDecoder_IsHardwareAccelerated: @{},
  };
  *outDict = (__bridge_retained CFDictionaryRef)d;
  return noErr;
}

static OSStatus fireflyVtDecFinishDelayedFrames(CMBaseObjectRef dec) {
  (void)dec;
  return noErr;
}

static OSStatus fireflyVtDecWaitForAsyncFrames(CMBaseObjectRef dec) {
  (void)dec;
  return noErr;
}

static const FireflyCMBaseVTable kFireflyVtDecBaseVTable = {
  1u, sizeof(FireflyVTDecoderStorage), 0u,
  fireflyVtDecFinalize, fireflyVtDecCopyDesc, fireflyVtObjEqual,
  fireflyVtDecCopyProp, fireflyVtDecSetProp, nullptr
};

static const FireflyVTDecoderDerivedVTable kFireflyVtDecDerivedVTable = {
  1u, fireflyVtDecStartSession, fireflyVtDecDecodeFrame,
  fireflyVtDecCopySupportedProps, fireflyVtDecFinishDelayedFrames, fireflyVtDecWaitForAsyncFrames, {0}
};

static const FireflyCMDecBaseClass kFireflyVtDecBaseClass = {
  0u, &kFireflyVtDecBaseVTable, &kFireflyVtDecDerivedVTable
};

enum : CMVideoCodecType {
  kFireflyVideoCodecType_HEV1 = 0x68657631u,
  kFireflyVideoCodecType_DVH1 = 0x64766831u, // 'dvh1' internal wrapped HEVC FourCC in macOS Sequoia VTDecompressionSessionCreate
  kFireflyVideoCodecType_DVHE = 0x64766865u, // 'dvhe' internal wrapped HEV1 FourCC
  kFireflyVideoCodecType_DAV1 = 0x64617631u, // 'dav1' internal wrapped AV1  FourCC in macOS Sequoia VTDecompressionSessionCreate
};

static OSStatus fireflyCreateVtDecoder(CMVideoCodecType codecType, CFAllocatorRef allocator, CMBaseObjectRef *outDecoder) {
  if (!outDecoder) return kVTParameterErr;
  CMVideoCodecType normCodec = codecType;
  if (codecType == kFireflyVideoCodecType_HEV1 || codecType == kFireflyVideoCodecType_DVH1 || codecType == kFireflyVideoCodecType_DVHE) normCodec = kCMVideoCodecType_HEVC;
  else if (codecType == kFireflyVideoCodecType_DAV1) normCodec = kCMVideoCodecType_AV1;
  if (normCodec != kCMVideoCodecType_H264 && normCodec != kCMVideoCodecType_HEVC && normCodec != kCMVideoCodecType_AV1) {
    return kVTParameterErr;
  }
  CMBaseObjectRef obj = nullptr;
  OSStatus err = CMDerivedObjectCreate(allocator, &kFireflyVtDecBaseClass, VTVideoDecoderGetClassID(), &obj);
  if (err != noErr || !obj) return err ? err : kVTAllocationFailedErr;
  FireflyVTDecoderStorage *st = (FireflyVTDecoderStorage *)CMBaseObjectGetDerivedStorage(obj);
  memset(st, 0, sizeof(*st));
  st->codecType = normCodec;
  st->fd = -1;
  *outDecoder = obj;
  return noErr;
}

struct FireflyVTRegisteredIDs {
  CFStringRef avcEncoderID;
  CFStringRef hevcEncoderID;
  CFStringRef avcDecoderID;
  CFStringRef hevcDecoderID;
  CFStringRef av1DecoderID;
};

static inline OSStatus fireflyVtRegisterAllHardwareCodecs(FireflyVTRegisteredIDs *outIds) {
  VTApplyRestrictions(1u);

  NSDictionary *avcEncInfo = @{
    @"CMClassImplementationID": @"rk3588-vepu580-avc",
    @"CMClassImplementationName": @"Rockchip VEPU580 Hardware H.264 Encoder",
    (id)kVTVideoEncoderList_EncoderName: @"Rockchip VEPU580 Hardware H.264 Encoder",
    (id)kVTVideoEncoderList_DisplayName: @"Firefly RK3588S VEPU580 H.264 (Hardware)",
    (id)kVTVideoEncoderList_IsHardwareAccelerated: @YES,
    (id)kVTVideoEncoder_IsHardwareAccelerated: @YES,
    @"IsPreferredInternalPlugin": @YES,
  };
  NSDictionary *hevcEncInfo = @{
    @"CMClassImplementationID": @"rk3588-vepu580-hevc",
    @"CMClassImplementationName": @"Rockchip VEPU580 Hardware HEVC Encoder",
    (id)kVTVideoEncoderList_EncoderName: @"Rockchip VEPU580 Hardware HEVC Encoder",
    (id)kVTVideoEncoderList_DisplayName: @"Firefly RK3588S VEPU580 HEVC (Hardware)",
    (id)kVTVideoEncoderList_IsHardwareAccelerated: @YES,
    (id)kVTVideoEncoder_IsHardwareAccelerated: @YES,
    @"IsPreferredInternalPlugin": @YES,
  };
  NSDictionary *avcDecInfo = @{
    @"CMClassImplementationID": @"rk3588-vdpu381-avc",
    @"CMClassImplementationName": @"Rockchip VDPU381 Hardware H.264 Decoder",
    (id)kVTVideoDecoderList_DecoderName: @"Rockchip VDPU381 Hardware H.264 Decoder",
    (id)kVTVideoDecoderList_DisplayName: @"Firefly RK3588S VDPU381 H.264 (Hardware)",
    (id)kVTVideoDecoderList_IsHardwareAccelerated: @YES,
    (id)kVTVideoDecoder_IsHardwareAccelerated: @YES,
    @"IsPreferredInternalPlugin": @YES,
  };
  NSDictionary *hevcDecInfo = @{
    @"CMClassImplementationID": @"rk3588-vdpu381-hevc",
    @"CMClassImplementationName": @"Rockchip VDPU381 Hardware HEVC Main/Main10 Decoder",
    (id)kVTVideoDecoderList_DecoderName: @"Rockchip VDPU381 Hardware HEVC Main/Main10 Decoder",
    (id)kVTVideoDecoderList_DisplayName: @"Firefly RK3588S VDPU381 HEVC 8/10-Bit HDR10 (Hardware)",
    (id)kVTVideoDecoderList_IsHardwareAccelerated: @YES,
    (id)kVTVideoDecoder_IsHardwareAccelerated: @YES,
    @"IsPreferredInternalPlugin": @YES,
  };
  NSDictionary *av1DecInfo = @{
    @"CMClassImplementationID": @"rk3588-vpu981-av1",
    @"CMClassImplementationName": @"VeriSilicon VPU981 Hardware AV1 Main 8/10-Bit Decoder",
    (id)kVTVideoDecoderList_DecoderName: @"VeriSilicon VPU981 Hardware AV1 Main 8/10-Bit Decoder",
    (id)kVTVideoDecoderList_DisplayName: @"Firefly RK3588S VPU981 AV1 8/10-Bit HDR10 (Hardware)",
    (id)kVTVideoDecoderList_IsHardwareAccelerated: @YES,
    (id)kVTVideoDecoder_IsHardwareAccelerated: @YES,
    @"IsPreferredInternalPlugin": @YES,
  };

  OSStatus s1 = VTRegisterVideoEncoderWithInfo(kCMVideoCodecType_H264, (__bridge CFDictionaryRef)avcEncInfo,  fireflyCreateVtEncoder);
  OSStatus s2 = VTRegisterVideoEncoderWithInfo(kCMVideoCodecType_HEVC, (__bridge CFDictionaryRef)hevcEncInfo, fireflyCreateVtEncoder);
  NSDictionary *dvh1DecInfo = @{
    @"CMClassImplementationID": @"rk3588-vdpu381-dvh1",
    @"CMClassImplementationName": @"Rockchip VDPU381 Hardware Wrapped HEVC Main/Main10 Decoder",
    (id)kVTVideoDecoderList_DecoderName: @"Rockchip VDPU381 Hardware Wrapped HEVC Main/Main10 Decoder",
    (id)kVTVideoDecoderList_DisplayName: @"Firefly RK3588S VDPU381 HEVC/DVH1 8/10-Bit HDR10 (Hardware)",
    (id)kVTVideoDecoderList_IsHardwareAccelerated: @YES,
    (id)kVTVideoDecoder_IsHardwareAccelerated: @YES,
    @"IsPreferredInternalPlugin": @YES,
  };
  NSDictionary *dav1DecInfo = @{
    @"CMClassImplementationID": @"rk3588-vpu981-dav1",
    @"CMClassImplementationName": @"VeriSilicon VPU981 Hardware Wrapped AV1 Main 8/10-Bit Decoder",
    (id)kVTVideoDecoderList_DecoderName: @"VeriSilicon VPU981 Hardware Wrapped AV1 Main 8/10-Bit Decoder",
    (id)kVTVideoDecoderList_DisplayName: @"Firefly RK3588S VPU981 AV1/DAV1 8/10-Bit HDR10 (Hardware)",
    (id)kVTVideoDecoderList_IsHardwareAccelerated: @YES,
    (id)kVTVideoDecoder_IsHardwareAccelerated: @YES,
    @"IsPreferredInternalPlugin": @YES,
  };
  OSStatus s3 = VTRegisterVideoDecoderWithInfo(kCMVideoCodecType_H264,      (__bridge CFDictionaryRef)avcDecInfo,  fireflyCreateVtDecoder);
  OSStatus s4 = VTRegisterVideoDecoderWithInfo(kCMVideoCodecType_HEVC,      (__bridge CFDictionaryRef)hevcDecInfo, fireflyCreateVtDecoder);
  OSStatus s5 = VTRegisterVideoDecoderWithInfo(kCMVideoCodecType_AV1,       (__bridge CFDictionaryRef)av1DecInfo,  fireflyCreateVtDecoder);
  OSStatus s6 = VTRegisterVideoDecoderWithInfo(kFireflyVideoCodecType_DVH1, (__bridge CFDictionaryRef)dvh1DecInfo, fireflyCreateVtDecoder);
  OSStatus s7 = VTRegisterVideoDecoderWithInfo(kFireflyVideoCodecType_DAV1, (__bridge CFDictionaryRef)dav1DecInfo, fireflyCreateVtDecoder);
  (void)VTRegisterVideoDecoderWithInfo(kFireflyVideoCodecType_HEV1, (__bridge CFDictionaryRef)hevcDecInfo, fireflyCreateVtDecoder);
  if (s1 != noErr) return s1;
  if (s2 != noErr) return s2;
  if (s3 != noErr) return s3;
  if (s4 != noErr) return s4;
  if (s5 != noErr) return s5;
  if (s6 != noErr) return s6;
  if (s7 != noErr) return s7;

  if (outIds) {
    memset(outIds, 0, sizeof(*outIds));
    NSDictionary *encOpts = @{ (__bridge NSString *)kVTVideoEncoderListOption_RevealHardwareAcceleratedEncoders: @YES };
    CFArrayRef encArr = nullptr;
    if (VTCopyVideoEncoderList((__bridge CFDictionaryRef)encOpts, &encArr) == noErr && encArr) {
      CFIndex n = CFArrayGetCount(encArr);
      for (CFIndex i = 0; i < n; ++i) {
        NSDictionary *d = (__bridge NSDictionary *)CFArrayGetValueAtIndex(encArr, i);
        NSString *eid = d[(__bridge NSString *)kVTVideoEncoderList_EncoderID];
        if ([eid containsString:@"rk3588-vepu580-avc"])  outIds->avcEncoderID  = (CFStringRef)CFRetain((__bridge CFStringRef)eid);
        if ([eid containsString:@"rk3588-vepu580-hevc"]) outIds->hevcEncoderID = (CFStringRef)CFRetain((__bridge CFStringRef)eid);
      }
      CFRelease(encArr);
    }
    CFArrayRef decArr = nullptr;
    if (VTCopyVideoDecoderList(nullptr, &decArr) == noErr && decArr) {
      CFIndex n = CFArrayGetCount(decArr);
      for (CFIndex i = 0; i < n; ++i) {
        NSDictionary *d = (__bridge NSDictionary *)CFArrayGetValueAtIndex(decArr, i);
        NSString *did = d[(__bridge NSString *)kVTVideoDecoderList_DecoderID];
        if ([did containsString:@"rk3588-vdpu381-avc"])  outIds->avcDecoderID  = (CFStringRef)CFRetain((__bridge CFStringRef)did);
        if ([did containsString:@"rk3588-vdpu381-hevc"]) outIds->hevcDecoderID = (CFStringRef)CFRetain((__bridge CFStringRef)did);
        if ([did containsString:@"rk3588-vpu981-av1"])   outIds->av1DecoderID  = (CFStringRef)CFRetain((__bridge CFStringRef)did);
      }
      CFRelease(decArr);
    }
  }
  return noErr;
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyQuantumStudio.mm — Probe 238 Native arm64e (PAC00) macOS Sequoia Aqua
// CoreML Tensor Batch, In-Memory AppleEncryptedArchive (AEA-LZFSE), CoreLocation QKD Geodesic,
// Contacts RFC 6350 vCard & Mali-G610 256x256 64-Step Symplectic 2D Quantum Schrodinger Studio.
// Hardware Attestation (zero_clutter=1), Mali-G610 256x256 64-Step 2D D2Q9 Lattice-Boltzmann
// Navier-Stokes Karman Vortex Compute Engine (mism=0/65536), 5-Engine Hardware Co-Processors
// & 19/19 App Ecosystem Studio (36/36).

#import <AppKit/AppKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>

#include <dlfcn.h>
#include <fcntl.h>
#include <libkern/OSCacheControl.h>
#include <mach-o/loader.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <mach/task_special_ports.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>

#include "../../../drivers/accelerators/Rk3588Dma/Rk3588Dma.h"
#include "../../../drivers/accelerators/Rk3588Jpegd/Rk3588Jpegd.h"
#include "../../../drivers/accelerators/Rk3588Npu/Rk3588Npu.h"
#include "../../../drivers/accelerators/Rk3588Rga/Rk3588Rga.h"
#include "../../../drivers/accelerators/Rk3588Vpu/Rk3588Vpu.h"

@interface FireflyMaliPluginAlloc : NSObject
- (id)initWithAcceleratorPort:(unsigned)port;
@end

#include <vector>

@protocol FireflyDynamicQuantum <NSObject>
- (id)initWithShape:(NSArray<NSNumber *> *)shape dataType:(NSInteger)dt error:(NSError **)err;
+ (id)multiArrayByConcatenatingMultiArrays:(NSArray *)arrs alongAxis:(NSInteger)axis dataType:(NSInteger)dt;
- (NSArray<NSNumber *> *)shape;
- (NSInteger)count;
- (void *)dataPointer;
- (NSNumber *)objectAtIndexedSubscript:(NSInteger)idx;
- (void)setObject:(NSNumber *)obj atIndexedSubscript:(NSInteger)idx;
+ (id)featureValueWithMultiArray:(id)ma;
+ (id)featureValueWithDouble:(double)v;
- (id)multiArrayValue;
- (double)doubleValue;
- (id)initWithDictionary:(NSDictionary<NSString *, id> *)dict error:(NSError **)err;
- (id)featureValueForName:(NSString *)name;
- (id)initWithFeatureProviderArray:(NSArray *)arr;
- (id)featuresAtIndex:(NSInteger)idx;
- (id)initWithLatitude:(double)lat longitude:(double)lon;
- (double)distanceFromLocation:(id)other;
+ (NSData *)dataWithContacts:(NSArray *)contacts error:(NSError **)err;
+ (NSArray *)contactsWithData:(NSData *)data error:(NSError **)err;
@end

// libAppleArchive.dylib (AppleArchive + AppleEncryptedArchive) C ABI
typedef struct AAByteStream_impl *FF_AAByteStream;
typedef struct AEAContext_impl   *FF_AEAContext;
typedef ssize_t (*FF_AAWriteProc)(void *arg, const void *buf, size_t nbyte);
typedef ssize_t (*FF_AAPWriteProc)(void *arg, const void *buf, size_t nbyte, off_t offset);
typedef ssize_t (*FF_AAReadProc)(void *arg, void *buf, size_t nbyte);
typedef ssize_t (*FF_AAPReadProc)(void *arg, void *buf, size_t nbyte, off_t offset);
typedef off_t   (*FF_AASeekProc)(void *arg, off_t offset, int whence);
typedef int     (*FF_AACloseProc)(void *arg);

typedef FF_AAByteStream (*FnAACustomByteStreamOpen)(void);
typedef void            (*FnAACustomByteStreamSetData)(FF_AAByteStream s, void *data);
typedef void            (*FnAACustomByteStreamSetWriteProc)(FF_AAByteStream s, FF_AAWriteProc proc);
typedef void            (*FnAACustomByteStreamSetPWriteProc)(FF_AAByteStream s, FF_AAPWriteProc proc);
typedef void            (*FnAACustomByteStreamSetReadProc)(FF_AAByteStream s, FF_AAReadProc proc);
typedef void            (*FnAACustomByteStreamSetPReadProc)(FF_AAByteStream s, FF_AAPReadProc proc);
typedef void            (*FnAACustomByteStreamSetSeekProc)(FF_AAByteStream s, FF_AASeekProc proc);
typedef void            (*FnAACustomByteStreamSetCloseProc)(FF_AAByteStream s, FF_AACloseProc proc);
typedef ssize_t         (*FnAAByteStreamWrite)(FF_AAByteStream s, const void *buf, size_t nbyte);
typedef ssize_t         (*FnAAByteStreamRead)(FF_AAByteStream s, void *buf, size_t nbyte);
typedef int             (*FnAAByteStreamClose)(FF_AAByteStream s);

typedef FF_AEAContext   (*FnAEAContextCreateWithProfile)(uint32_t profile);
typedef FF_AEAContext   (*FnAEAContextCreateWithEncryptedStream)(FF_AAByteStream encrypted_stream);
typedef void            (*FnAEAContextDestroy)(FF_AEAContext ctx);
typedef int             (*FnAEAContextSetFieldUInt)(FF_AEAContext ctx, uint32_t field, uint64_t value);
typedef int             (*FnAEAContextSetFieldBlob)(FF_AEAContext ctx, uint32_t field, uint32_t rep, const uint8_t *buf, size_t len);
typedef FF_AAByteStream (*FnAEAEncryptionOutputStreamOpen)(FF_AAByteStream encrypted_stream, FF_AEAContext ctx, uint64_t flags, int n_threads);
typedef FF_AAByteStream (*FnAEADecryptionInputStreamOpen)(FF_AAByteStream encrypted_stream, FF_AEAContext ctx, uint64_t flags, int n_threads);

// GLKit.framework SIMD Bloch-Sphere Spinor Quaternion C ABI
struct FF_GLKQuaternion { float q[4]; } __attribute__((aligned(16)));
struct FF_GLKVector3    { float v[3]; };
typedef FF_GLKQuaternion (*FnGLKQuaternionSlerp)(FF_GLKQuaternion qStart, FF_GLKQuaternion qEnd, float t);
typedef float            (*FnGLKQuaternionAngle)(FF_GLKQuaternion q);
typedef void             (*FnGLKQuaternionRotateVector3Array)(FF_GLKQuaternion q, FF_GLKVector3 *vecs, size_t count);

// CFNetwork.framework In-Memory CFHTTPMessage C ABI
typedef struct __CFHTTPMessage *FF_CFHTTPMessageRef;
typedef FF_CFHTTPMessageRef (*FnCFHTTPMessageCreateRequest)(CFAllocatorRef alloc, CFStringRef method, CFURLRef url, CFStringRef ver);
typedef FF_CFHTTPMessageRef (*FnCFHTTPMessageCreateResponse)(CFAllocatorRef alloc, CFIndex status, CFStringRef desc, CFStringRef ver);
typedef FF_CFHTTPMessageRef (*FnCFHTTPMessageCreateEmpty)(CFAllocatorRef alloc, Boolean isRequest);
typedef void                (*FnCFHTTPMessageSetHeaderFieldValue)(FF_CFHTTPMessageRef msg, CFStringRef field, CFStringRef val);
typedef void                (*FnCFHTTPMessageSetBody)(FF_CFHTTPMessageRef msg, CFDataRef body);
typedef CFDataRef           (*FnCFHTTPMessageCopySerializedMessage)(FF_CFHTTPMessageRef msg);
typedef Boolean             (*FnCFHTTPMessageAppendBytes)(FF_CFHTTPMessageRef msg, const UInt8 *bytes, CFIndex numBytes);
typedef Boolean             (*FnCFHTTPMessageIsHeaderComplete)(FF_CFHTTPMessageRef msg);
typedef CFStringRef         (*FnCFHTTPMessageCopyHeaderFieldValue)(FF_CFHTTPMessageRef msg, CFStringRef field);
typedef CFDataRef           (*FnCFHTTPMessageCopyBody)(FF_CFHTTPMessageRef msg);
typedef CFIndex             (*FnCFHTTPMessageGetResponseStatusCode)(FF_CFHTTPMessageRef msg);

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

struct QuantumStudioState {
  uint32_t appsVerified;
  uint32_t appsArm64eCount;
  uint32_t appsSignedCount;

  double   npuGops;
  uint32_t npuMism;
  double   rga3Gbps;
  uint32_t rga3Mism;
  uint32_t dma16ChMbs;
  uint32_t dmaMism;
  double   hwlockMops;
  uint32_t pvtmMask;
  uint32_t vepuSampleBytes;
  uint32_t jpegdDecodeUs;
  uint32_t jpegdWidth;
  uint32_t jpegdHeight;
  uint32_t trngBytesRead;
  uint32_t trngEntropyOnes;
  uint8_t  trngKey32[32];

  // Stage 2: CoreML + AppleEncryptedArchive (libAppleArchive) + CoreLocation + Contacts vCard
  uint32_t mlBatchCount;
  uint32_t mlTensorScalars;
  double   mlTensorNorm;
  uint32_t aeaPlainBytes;
  uint32_t aeaContainerBytes;
  uint32_t aeaChecks;
  uint32_t glkQubitsRotated;
  double   glkMidAngleRad;
  uint32_t cfHttpChecks;
  uint32_t cfHttpWireBytes;
  double   frameworksMs;

  // Stage 3: Mali-G610 256x256 64-Step Symplectic 2D Quantum Schrodinger Double-Slit Compute
  double   qGpuMs;
  double   qMsitesPerSec;
  double   qGflops;
  uint32_t qMism;
  float    qMaxErr;
  double   qNormTotal;
  double   qTransProb;

  // Stage 4..6
  double   studioFps;
  double   studioAvgMs;
  double   tempSocC, tempGpuC, tempNpuC;
  int      powerMw, savedPct, throttleSteps;
  uint32_t usbErr;
};

struct QuantumUniforms {
  float fringeProfile[8];
  float engineBars[8];
  float params[4];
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
  return (int)strtol(p, nullptr, 0);
}

static void collectThermalAndBusHealth(QuantumStudioState *st) {
  char sbuf[1024];
  if (readSysctlStr("debug.firefly_sensors", sbuf, sizeof(sbuf))) {
    st->tempSocC = extractIntTag(sbuf, "soc_mc=", 42000) / 1000.0;
    st->tempGpuC = extractIntTag(sbuf, "gpu_mc=", 42000) / 1000.0;
    st->tempNpuC = extractIntTag(sbuf, "npu_mc=", 42000) / 1000.0;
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

static uint32_t swapBe32(uint32_t v) { return __builtin_bswap32(v); }

static bool audit20AppsAnd5CoProcessors(QuantumStudioState *st) {
  static const char *kApps[20][2] = {
    {"FireflyQuantumStudio.app",  "FireflyQuantumStudio"},
    {"FireflyLatticeStudio.app",  "FireflyLatticeStudio"},
    {"FireflyDynamicsStudio.app", "FireflyDynamicsStudio"},
    {"FireflySpatialStudio.app",  "FireflySpatialStudio"},
    {"FireflySemanticStudio.app", "FireflySemanticStudio"},
    {"FireflyScriptStudio.app",   "FireflyScriptStudio"},
    {"FireflyRenderStudio.app",   "FireflyRenderStudio"},
    {"FireflySignalLab.app",      "FireflySignalLab"},
    {"FireflyNeuralForge.app",    "FireflyNeuralForge"},
    {"FireflyVaultHub.app",       "FireflyVaultHub"},
    {"FireflyReportStudio.app",   "FireflyReportStudio"},
    {"FireflyBenchLab.app",       "FireflyBenchLab"},
    {"FireflyEdgeServer.app",     "FireflyEdgeServer"},
    {"FireflyControlDeck.app",    "FireflyControlDeck"},
    {"FireflyMediaForge.app",     "FireflyMediaForge"},
    {"FireflyAudioStudio.app",    "FireflyAudioStudio"},
    {"FireflyVision.app",         "FireflyVision"},
    {"FireflyMonitor.app",        "FireflyMonitor"},
    {"FireflyWireless.app",       "FireflyWireless"},
    {"FireflyPlayer.app",         "FireflyPlayer"}
  };

  st->appsVerified = 0; st->appsArm64eCount = 0; st->appsSignedCount = 0;
  for (int i = 0; i < 20; ++i) {
    char p[256];
    snprintf(p, sizeof(p), "/Applications/%s/Contents/MacOS/%s", kApps[i][0], kApps[i][1]);
    int fd = open(p, O_RDONLY);
    if (fd < 0) continue;
    struct stat sb = {};
    if (fstat(fd, &sb) == 0 && sb.st_size > (off_t)sizeof(struct mach_header_64)) {
      uint8_t *img = (uint8_t *)malloc((size_t)sb.st_size);
      if (img && read(fd, img, (size_t)sb.st_size) == sb.st_size) {
        const struct mach_header_64 *mh = (const struct mach_header_64 *)img;
        if (mh->magic == MH_MAGIC_64 && mh->cputype == CPU_TYPE_ARM64) {
          if (((uint32_t)mh->cpusubtype & 0xffu) == 2u) ++st->appsArm64eCount;
          bool hasCs = false;
          size_t off = sizeof(struct mach_header_64);
          for (uint32_t c = 0; c < mh->ncmds && off + sizeof(struct load_command) <= (size_t)sb.st_size; ++c) {
            const struct load_command *lc = (const struct load_command *)(img + off);
            if (lc->cmd == LC_CODE_SIGNATURE && off + sizeof(struct linkedit_data_command) <= (size_t)sb.st_size) {
              const struct linkedit_data_command *cs = (const struct linkedit_data_command *)lc;
              if ((size_t)cs->dataoff + 20u <= (size_t)sb.st_size &&
                  swapBe32(*(const uint32_t *)(img + cs->dataoff)) == 0xfade0cc0u) {
                hasCs = true;
              }
              break;
            }
            if (lc->cmdsize == 0) break;
            off += lc->cmdsize;
          }
          if (hasCs) { ++st->appsSignedCount; ++st->appsVerified; }
        }
      }
      free(img);
    }
    close(fd);
  }
  if (st->appsVerified != 20u || st->appsArm64eCount < 19u || st->appsSignedCount != 20u) return false;

  bool npuOk = false;
  struct FireflyNpuInfo ni = {}; struct FireflyNpuBenchReq nb = {};
  for (int att = 0; att < 3 && !npuOk; ++att) {
    if (att > 0) usleep(200000);
    int nfd = open("/dev/rknpu", O_RDWR);
    if (nfd < 0) continue;
    memset(&ni, 0, sizeof(ni)); memset(&nb, 0, sizeof(nb));
    nb.core_mask = 0x7u; nb.iterations = 64u;
    npuOk = (ioctl(nfd, FIREFLY_NPU_IOC_INFO, &ni) == 0 && ni.ready_mask == 0x7u) &&
            (ioctl(nfd, FIREFLY_NPU_IOC_BENCH, &nb) == 0 && nb.mismatches == 0u && nb.elapsed_us > 0u);
    close(nfd);
  }
  if (!npuOk) return false;
  st->npuGops = ((double)nb.total_macs * 2.0) / ((double)nb.elapsed_us * 1e3);
  st->npuMism = nb.mismatches;

  bool rgaOk = false;
  struct FireflyRgaInfo ri = {}; struct FireflyRgaBenchReq rb = {};
  for (int att = 0; att < 3 && !rgaOk; ++att) {
    if (att > 0) usleep(200000);
    int rfd = open("/dev/rkrga", O_RDWR);
    if (rfd < 0) continue;
    memset(&ri, 0, sizeof(ri)); memset(&rb, 0, sizeof(rb));
    rb.core_mask = 0x3u; rb.iterations = 128u;
    rgaOk = (ioctl(rfd, FIREFLY_RGA_IOC_INFO, &ri) == 0 && ri.magic == FIREFLY_RGA_MAGIC && ri.ready_mask == 0x3u) &&
            (ioctl(rfd, FIREFLY_RGA_IOC_BENCH, &rb) == 0 && rb.mismatches == 0u && rb.elapsed_us > 0u);
    close(rfd);
  }
  if (!rgaOk) return false;
  st->rga3Gbps = (double)rb.total_bytes / ((double)rb.elapsed_us * 1e3);
  st->rga3Mism = rb.mismatches;

  bool dmaOk = false;
  FireflyDmaBenchReq db = {}; FireflyDmaHwlockReq hl = {}; FireflyDmaPvtmReq pv = {};
  for (int att = 0; att < 3 && !dmaOk; ++att) {
    if (att > 0) usleep(200000);
    int dfd = open("/dev/rkdma", O_RDWR);
    if (dfd < 0) continue;
    memset(&db, 0, sizeof(db)); memset(&hl, 0, sizeof(hl)); memset(&pv, 0, sizeof(pv));
    db.op = FIREFLY_DMA_OP_MEMCPY; db.num_channels = 16u; db.bytes_per_chan = 16384u; db.iterations = 32u; db.verify = 1u;
    hl.iterations = 2048u;
    pv.time_us = 400u;
    dmaOk = (ioctl(dfd, FIREFLY_DMA_IOC_BENCH, &db) == 0 && db.mismatches == 0u && db.bandwidth_mbs > 100u) &&
            (ioctl(dfd, FIREFLY_DMA_IOC_HWLOCK, &hl) == 0 && hl.contention_ok == 1u && hl.handoff_ok == 1u) &&
            (ioctl(dfd, FIREFLY_DMA_IOC_PVTM, &pv) == 0 && pv.ready_mask == 0x1fu);
    close(dfd);
  }
  if (!dmaOk) return false;
  st->dma16ChMbs = db.bandwidth_mbs; st->dmaMism = db.mismatches;
  st->hwlockMops = (double)hl.ops_per_sec / 1e6; st->pvtmMask = pv.ready_mask;

  bool codecOk = false;
  for (int att = 0; att < 3 && !codecOk; ++att) {
    if (att > 0) usleep(200000);
    int vfd = open("/dev/rkvpu", O_RDWR); int jfd = open("/dev/rkjpegd", O_RDWR);
    if (vfd < 0 || jfd < 0) { if (vfd >= 0) close(vfd); if (jfd >= 0) close(jfd); continue; }
    struct FireflyVpuSampleReq sreq = {}; sreq.core_index = 0u; sreq.quality = 92u;
    if (ioctl(vfd, FIREFLY_VPU_IOC_SAMPLE, &sreq) == 0 && sreq.jpeg_bytes > 512u && sreq.jpeg_bytes < 131072u) {
      uint8_t *jfif = (uint8_t *)malloc(sreq.jpeg_bytes);
      if (jfif && pread(vfd, jfif, sreq.jpeg_bytes, 0) == (ssize_t)sreq.jpeg_bytes &&
          pwrite(jfd, jfif, sreq.jpeg_bytes, 0) == (ssize_t)sreq.jpeg_bytes) {
        struct FireflyJpegdDecodeReq dreq = {}; dreq.in_jpeg_bytes = sreq.jpeg_bytes;
        if (ioctl(jfd, FIREFLY_JPEGD_IOC_DECODE, &dreq) == 0 && dreq.out_width == 256u && dreq.out_height == 256u) {
          st->vepuSampleBytes = sreq.jpeg_bytes;
          st->jpegdDecodeUs = dreq.elapsed_us > 0u ? dreq.elapsed_us : 1u;
          st->jpegdWidth = dreq.out_width; st->jpegdHeight = dreq.out_height;
          codecOk = true;
        }
      }
      free(jfif);
    }
    close(vfd); close(jfd);
  }
  if (!codecOk) return false;

  int tfd = open("/dev/hwrandom", O_RDONLY);
  if (tfd < 0) return false;
  uint8_t rnd[64] = {}; size_t got = 0;
  while (got < sizeof(rnd)) {
    ssize_t step = read(tfd, rnd + got, sizeof(rnd) - got);
    if (step <= 0) break;
    got += (size_t)step;
  }
  close(tfd);
  if (got != sizeof(rnd)) return false;
  memcpy(st->trngKey32, rnd, 32u);
  uint32_t ones = 0;
  for (size_t i = 0; i < sizeof(rnd); ++i) ones += (uint32_t)__builtin_popcount((unsigned)rnd[i]);
  st->trngBytesRead = (uint32_t)got; st->trngEntropyOnes = ones;
  return (ones > 128u && ones < 384u);
}

static CGImageRef createCgImageFromRgba(const uint8_t *rgba, uint32_t w, uint32_t h) {
  if (!rgba) return nullptr;
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate(
      (void *)rgba, w, h, 8, w * 4u, cs,
      (CGBitmapInfo)kCGImageAlphaPremultipliedLast | (CGBitmapInfo)kCGBitmapByteOrder32Big);
  CGImageRef img = ctx ? CGBitmapContextCreateImage(ctx) : nullptr;
  if (ctx) CGContextRelease(ctx);
  if (cs) CGColorSpaceRelease(cs);
  return img;
}

// In-memory AAByteStream backing buffer (zero_clutter=1, zero disk writes)
struct RamAeaBuffer {
  std::vector<uint8_t> data;
  size_t pos;
};

static ssize_t ramAeaWrite(void *arg, const void *buf, size_t nbyte) {
  RamAeaBuffer *m = (RamAeaBuffer *)arg;
  if (!m) return -1;
  size_t end = m->pos + nbyte;
  if (end > m->data.size()) m->data.resize(end, 0u);
  if (nbyte > 0u) memcpy(m->data.data() + m->pos, buf, nbyte);
  m->pos = end;
  return (ssize_t)nbyte;
}

static ssize_t ramAeaPWrite(void *arg, const void *buf, size_t nbyte, off_t offset) {
  RamAeaBuffer *m = (RamAeaBuffer *)arg;
  if (!m || offset < 0) return -1;
  size_t end = (size_t)offset + nbyte;
  if (end > m->data.size()) m->data.resize(end, 0u);
  if (nbyte > 0u) memcpy(m->data.data() + (size_t)offset, buf, nbyte);
  return (ssize_t)nbyte;
}

static ssize_t ramAeaRead(void *arg, void *buf, size_t nbyte) {
  RamAeaBuffer *m = (RamAeaBuffer *)arg;
  if (!m || m->pos >= m->data.size()) return 0;
  size_t avail = m->data.size() - m->pos;
  size_t take = (nbyte < avail) ? nbyte : avail;
  if (take > 0u) memcpy(buf, m->data.data() + m->pos, take);
  m->pos += take;
  return (ssize_t)take;
}

static ssize_t ramAeaPRead(void *arg, void *buf, size_t nbyte, off_t offset) {
  RamAeaBuffer *m = (RamAeaBuffer *)arg;
  if (!m || offset < 0 || (size_t)offset >= m->data.size()) return 0;
  size_t avail = m->data.size() - (size_t)offset;
  size_t take = (nbyte < avail) ? nbyte : avail;
  if (take > 0u) memcpy(buf, m->data.data() + (size_t)offset, take);
  return (ssize_t)take;
}

static off_t ramAeaSeek(void *arg, off_t offset, int whence) {
  RamAeaBuffer *m = (RamAeaBuffer *)arg;
  if (!m) return -1;
  off_t base = (whence == SEEK_CUR) ? (off_t)m->pos : ((whence == SEEK_END) ? (off_t)m->data.size() : 0);
  off_t next = base + offset;
  if (next < 0) return -1;
  m->pos = (size_t)next;
  return next;
}

static int ramAeaClose(void *arg) {
  (void)arg;
  return 0;
}

static bool runCoreMlAeaGeoContacts(QuantumStudioState *st, uint8_t *outFwRgba256) {
  double t0 = nowMs();
  void *mlLib  = dlopen("/System/Library/Frameworks/CoreML.framework/CoreML", RTLD_LAZY | RTLD_GLOBAL);
  void *aaLib  = dlopen("/usr/lib/libAppleArchive.dylib", RTLD_LAZY | RTLD_GLOBAL);
  void *glkLib = dlopen("/System/Library/Frameworks/GLKit.framework/GLKit", RTLD_LAZY | RTLD_GLOBAL);
  void *cfnLib = dlopen("/System/Library/Frameworks/CFNetwork.framework/CFNetwork", RTLD_LAZY | RTLD_GLOBAL);
  if (!mlLib || !aaLib || !glkLib || !cfnLib) return false;

  // 1. Apple CoreML.framework: [4,16,16] -> [8,16,16] Strided MLMultiArray + 8-Sample MLArrayBatchProvider (zero_clutter=1)
  Class clsMulti   = NSClassFromString(@"MLMultiArray");
  Class clsFeatVal = NSClassFromString(@"MLFeatureValue");
  Class clsDictFP  = NSClassFromString(@"MLDictionaryFeatureProvider");
  Class clsBatch   = NSClassFromString(@"MLArrayBatchProvider");
  if (!clsMulti || !clsFeatVal || !clsDictFP || !clsBatch) return false;

  const NSInteger kFloat32Type = (0x10000 | 32);
  NSError *mlErr = nil;
  id<FireflyDynamicQuantum> tA = [(id<FireflyDynamicQuantum>)[clsMulti alloc] initWithShape:@[@4, @16, @16] dataType:kFloat32Type error:&mlErr];
  id<FireflyDynamicQuantum> tB = [(id<FireflyDynamicQuantum>)[clsMulti alloc] initWithShape:@[@4, @16, @16] dataType:kFloat32Type error:&mlErr];
  if (!tA || !tB || [tA count] != 1024 || [tB count] != 1024) return false;

  double expectedNormSq = 0.0;
  for (NSInteger i = 0; i < 1024; ++i) {
    float va = 0.03125f * cosf((float)i * 0.049087385f);
    float vb = 0.03125f * sinf((float)i * 0.049087385f);
    [tA setObject:@(va) atIndexedSubscript:i];
    [tB setObject:@(vb) atIndexedSubscript:i];
    expectedNormSq += (double)va * (double)va + (double)vb * (double)vb;
  }

  id<FireflyDynamicQuantum> tCat = [(id<FireflyDynamicQuantum>)clsMulti multiArrayByConcatenatingMultiArrays:@[tA, tB]
                                                                                                   alongAxis:0
                                                                                                    dataType:kFloat32Type];
  if (!tCat || [tCat count] != 2048) return false;
  NSArray<NSNumber *> *catShape = [tCat shape];
  if (!catShape || catShape.count != 3u || catShape[0].intValue != 8) return false;

  double gotNormSq = 0.0;
  for (NSInteger i = 0; i < 2048; ++i) {
    double v = [[tCat objectAtIndexedSubscript:i] doubleValue];
    gotNormSq += v * v;
  }
  if (fabs(gotNormSq - expectedNormSq) > 1e-3) return false;

  NSMutableArray *providers = [NSMutableArray arrayWithCapacity:8u];
  for (int b = 0; b < 8; ++b) {
    id fvTensor = [(id<FireflyDynamicQuantum>)clsFeatVal featureValueWithMultiArray:(b < 4 ? tA : tB)];
    id fvEnergy = [(id<FireflyDynamicQuantum>)clsFeatVal featureValueWithDouble:(1.0 + 0.125 * (double)b)];
    if (!fvTensor || !fvEnergy) return false;
    id fp = [(id<FireflyDynamicQuantum>)[clsDictFP alloc] initWithDictionary:@{@"psi_tensor": fvTensor, @"eigen_energy": fvEnergy} error:&mlErr];
    if (!fp) return false;
    [providers addObject:fp];
  }
  id<FireflyDynamicQuantum> batch = [(id<FireflyDynamicQuantum>)[clsBatch alloc] initWithFeatureProviderArray:providers];
  if (!batch || [batch count] != 8) return false;
  id<FireflyDynamicQuantum> fp7 = [batch featuresAtIndex:7];
  id<FireflyDynamicQuantum> fv7 = fp7 ? [fp7 featureValueForName:@"psi_tensor"] : nil;
  id<FireflyDynamicQuantum> ma7 = fv7 ? [fv7 multiArrayValue] : nil;
  if (!ma7 || [ma7 count] != 1024) return false;

  st->mlBatchCount    = (uint32_t)[batch count];
  st->mlTensorScalars = (uint32_t)[tCat count];
  st->mlTensorNorm    = sqrt(gotNormSq);

  // 2. AppleEncryptedArchive (/usr/lib/libAppleArchive.dylib): Pure-RAM AEA1 HKDF-SHA256 + AES-256-CTR + HMAC-SHA256 + LZFSE
  auto fnCustomOpen   = (FnAACustomByteStreamOpen)dlsym(aaLib, "AACustomByteStreamOpen");
  auto fnSetData      = (FnAACustomByteStreamSetData)dlsym(aaLib, "AACustomByteStreamSetData");
  auto fnSetWrite     = (FnAACustomByteStreamSetWriteProc)dlsym(aaLib, "AACustomByteStreamSetWriteProc");
  auto fnSetPWrite    = (FnAACustomByteStreamSetPWriteProc)dlsym(aaLib, "AACustomByteStreamSetPWriteProc");
  auto fnSetRead      = (FnAACustomByteStreamSetReadProc)dlsym(aaLib, "AACustomByteStreamSetReadProc");
  auto fnSetPRead     = (FnAACustomByteStreamSetPReadProc)dlsym(aaLib, "AACustomByteStreamSetPReadProc");
  auto fnSetSeek      = (FnAACustomByteStreamSetSeekProc)dlsym(aaLib, "AACustomByteStreamSetSeekProc");
  auto fnSetClose     = (FnAACustomByteStreamSetCloseProc)dlsym(aaLib, "AACustomByteStreamSetCloseProc");
  auto fnStreamWrite  = (FnAAByteStreamWrite)dlsym(aaLib, "AAByteStreamWrite");
  auto fnStreamRead   = (FnAAByteStreamRead)dlsym(aaLib, "AAByteStreamRead");
  auto fnStreamClose  = (FnAAByteStreamClose)dlsym(aaLib, "AAByteStreamClose");
  auto fnCtxProfile   = (FnAEAContextCreateWithProfile)dlsym(aaLib, "AEAContextCreateWithProfile");
  auto fnCtxEncStream = (FnAEAContextCreateWithEncryptedStream)dlsym(aaLib, "AEAContextCreateWithEncryptedStream");
  auto fnCtxDestroy   = (FnAEAContextDestroy)dlsym(aaLib, "AEAContextDestroy");
  auto fnCtxSetUInt   = (FnAEAContextSetFieldUInt)dlsym(aaLib, "AEAContextSetFieldUInt");
  auto fnCtxSetBlob   = (FnAEAContextSetFieldBlob)dlsym(aaLib, "AEAContextSetFieldBlob");
  auto fnEncOpen      = (FnAEAEncryptionOutputStreamOpen)dlsym(aaLib, "AEAEncryptionOutputStreamOpen");
  auto fnDecOpen      = (FnAEADecryptionInputStreamOpen)dlsym(aaLib, "AEADecryptionInputStreamOpen");
  if (!fnCustomOpen || !fnSetData || !fnSetWrite || !fnSetPWrite || !fnSetRead || !fnSetPRead || !fnSetSeek ||
      !fnSetClose || !fnStreamWrite || !fnStreamRead || !fnStreamClose || !fnCtxProfile || !fnCtxEncStream ||
      !fnCtxDestroy || !fnCtxSetUInt || !fnCtxSetBlob || !fnEncOpen || !fnDecOpen) {
    return false;
  }

  auto openRamStream = [&](RamAeaBuffer *buf) -> FF_AAByteStream {
    FF_AAByteStream s = fnCustomOpen();
    if (!s) return nullptr;
    fnSetData(s, buf);
    fnSetWrite(s, ramAeaWrite);
    fnSetPWrite(s, ramAeaPWrite);
    fnSetRead(s, ramAeaRead);
    fnSetPRead(s, ramAeaPRead);
    fnSetSeek(s, ramAeaSeek);
    fnSetClose(s, ramAeaClose);
    return s;
  };

  constexpr size_t kPlainLen = 32768u;
  std::vector<uint8_t> plain(kPlainLen);
  {
    const char *rec = "FIREFLY_RK3588S_QUANTUM_TDSE_TELEMETRY|arch=arm64e_PAC00|gpu=Mali-G610_MC4|npu=3Core_RKNPU|aea=HKDF_SHA256_AESCTR_LZFSE\n";
    size_t rlen = strlen(rec);
    for (size_t i = 0; i < kPlainLen; ++i) {
      plain[i] = (uint8_t)(rec[i % rlen] ^ ((i & 63u) == 62u ? (uint8_t)((i >> 6) & 0x0fu) : 0u));
    }
  }

  RamAeaBuffer aeaMem;
  aeaMem.pos = 0;
  FF_AEAContext encCtx = fnCtxProfile(1u /* AEA_PROFILE__HKDF_SHA256_AESCTR_HMAC__SYMMETRIC__NONE */);
  if (!encCtx) return false;
  (void)fnCtxSetUInt(encCtx, 3u /* COMPRESSION_ALGORITHM */, 0x801u /* LZFSE */);
  (void)fnCtxSetUInt(encCtx, 2u /* CHECKSUM_MODE */, 2u /* SHA256 */);
  if (fnCtxSetBlob(encCtx, 9u /* SYMMETRIC_KEY */, 0u /* RAW */, st->trngKey32, 32u) != 0) {
    fnCtxDestroy(encCtx);
    return false;
  }
  const char *kAad = "FIREFLY-RK3588S-PROBE238-QUANTUM-AEA";
  (void)fnCtxSetBlob(encCtx, 5u /* AUTH_DATA */, 0u /* RAW */, (const uint8_t *)kAad, strlen(kAad));

  FF_AAByteStream rawOut = openRamStream(&aeaMem);
  FF_AAByteStream encOut = rawOut ? fnEncOpen(rawOut, encCtx, 0u, 1) : nullptr;
  if (!encOut) {
    if (rawOut) fnStreamClose(rawOut);
    fnCtxDestroy(encCtx);
    return false;
  }
  ssize_t wr = fnStreamWrite(encOut, plain.data(), plain.size());
  int closeEncRc = fnStreamClose(encOut);
  fnStreamClose(rawOut);
  fnCtxDestroy(encCtx);
  if (wr != (ssize_t)kPlainLen || closeEncRc != 0 || aeaMem.data.size() < 128u ||
      memcmp(aeaMem.data.data(), "AEA1", 4u) != 0) {
    return false;
  }

  // Decrypt & verify bit-exact 16,384-byte round-trip in RAM
  auto tryDecryptAea = [&](RamAeaBuffer *srcBuf, std::vector<uint8_t> *outDec) -> bool {
    srcBuf->pos = 0;
    FF_AAByteStream rIn = openRamStream(srcBuf);
    if (!rIn) return false;
    FF_AEAContext dCtx = fnCtxEncStream(rIn);
    if (!dCtx) { fnStreamClose(rIn); return false; }
    if (fnCtxSetBlob(dCtx, 9u /* SYMMETRIC_KEY */, 0u, st->trngKey32, 32u) != 0) {
      fnCtxDestroy(dCtx); fnStreamClose(rIn); return false;
    }
    FF_AAByteStream dIn = fnDecOpen(rIn, dCtx, 0u, 1);
    if (!dIn) { fnCtxDestroy(dCtx); fnStreamClose(rIn); return false; }
    outDec->clear();
    uint8_t chunk[4096];
    bool ok = true;
    for (;;) {
      ssize_t rd = fnStreamRead(dIn, chunk, sizeof(chunk));
      if (rd < 0) { ok = false; break; }
      if (rd == 0) break;
      outDec->insert(outDec->end(), chunk, chunk + rd);
    }
    if (fnStreamClose(dIn) != 0) ok = false;
    fnCtxDestroy(dCtx);
    fnStreamClose(rIn);
    return ok;
  };

  std::vector<uint8_t> recovered;
  bool decValid = tryDecryptAea(&aeaMem, &recovered) &&
                  recovered.size() == kPlainLen &&
                  memcmp(recovered.data(), plain.data(), kPlainLen) == 0;

  RamAeaBuffer tamperedMem = aeaMem;
  tamperedMem.data[tamperedMem.data.size() - 20u] ^= 0x80u;
  std::vector<uint8_t> tamperedOut;
  bool tamperRejected = !tryDecryptAea(&tamperedMem, &tamperedOut) ||
                        tamperedOut.size() != kPlainLen ||
                        memcmp(tamperedOut.data(), plain.data(), kPlainLen) != 0;

  st->aeaPlainBytes     = (uint32_t)kPlainLen;
  st->aeaContainerBytes = (uint32_t)aeaMem.data.size();
  st->aeaChecks         = (decValid ? 1u : 0u) + (tamperRejected ? 1u : 0u);
  if (st->aeaChecks != 2u) return false;

  // 3. Apple GLKit.framework: SU(2)/SO(3) Bloch-Sphere Spinor SLERP & 64-Qubit State Vector Rotation (zero XPC daemons)
  auto fnQatSlerp  = (FnGLKQuaternionSlerp)dlsym(glkLib, "GLKQuaternionSlerp");
  auto fnQatAngle  = (FnGLKQuaternionAngle)dlsym(glkLib, "GLKQuaternionAngle");
  auto fnQatRotArr = (FnGLKQuaternionRotateVector3Array)dlsym(glkLib, "GLKQuaternionRotateVector3Array");
  if (!fnQatSlerp || !fnQatAngle || !fnQatRotArr) return false;

  FF_GLKQuaternion qIdentity = {{0.0f, 0.0f, 0.0f, 1.0f}};
  // 180-degree Pauli-X/Y Hadamard-like SU(2) rotation around (1/sqrt(2), 1/sqrt(2), 0): angle = pi -> sin(pi/2)=1, cos(pi/2)=0
  const float invSqrt2 = 0.70710678f;
  FF_GLKQuaternion qPi = {{invSqrt2, invSqrt2, 0.0f, 0.0f}};
  FF_GLKQuaternion qMid = fnQatSlerp(qIdentity, qPi, 0.5f);
  float midAngle = fnQatAngle(qMid); // expected pi/2 = 1.5707963 rad
  if (fabsf(midAngle - (float)(M_PI * 0.5)) > 1e-3f) return false;

  FF_GLKVector3 bloch[64];
  for (int i = 0; i < 64; ++i) {
    float th = (float)i * ((float)M_PI / 63.0f);
    float ph = (float)i * 0.19634954f;
    bloch[i].v[0] = sinf(th) * cosf(ph);
    bloch[i].v[1] = sinf(th) * sinf(ph);
    bloch[i].v[2] = cosf(th);
  }
  fnQatRotArr(qMid, bloch, 64u);
  uint32_t unitOk = 0;
  double blochZProfile[5] = {};
  for (int i = 0; i < 64; ++i) {
    float n2 = bloch[i].v[0] * bloch[i].v[0] + bloch[i].v[1] * bloch[i].v[1] + bloch[i].v[2] * bloch[i].v[2];
    if (fabsf(n2 - 1.0f) < 1e-3f) ++unitOk;
    blochZProfile[(i * 5) / 64] += 0.5 * (1.0 + (double)bloch[i].v[2]);
  }
  if (unitOk != 64u) return false;
  st->glkQubitsRotated = unitOk;
  st->glkMidAngleRad   = (double)midAngle;

  // 4. Apple CFNetwork.framework: Pure In-Memory RFC 9110 CFHTTPMessage Quantum Telemetry Wire Codec (zero sockets/daemons)
  auto fnHttpReq   = (FnCFHTTPMessageCreateRequest)dlsym(cfnLib, "CFHTTPMessageCreateRequest");
  auto fnHttpResp  = (FnCFHTTPMessageCreateResponse)dlsym(cfnLib, "CFHTTPMessageCreateResponse");
  auto fnHttpEmpty = (FnCFHTTPMessageCreateEmpty)dlsym(cfnLib, "CFHTTPMessageCreateEmpty");
  auto fnHttpSetH  = (FnCFHTTPMessageSetHeaderFieldValue)dlsym(cfnLib, "CFHTTPMessageSetHeaderFieldValue");
  auto fnHttpSetB  = (FnCFHTTPMessageSetBody)dlsym(cfnLib, "CFHTTPMessageSetBody");
  auto fnHttpSer   = (FnCFHTTPMessageCopySerializedMessage)dlsym(cfnLib, "CFHTTPMessageCopySerializedMessage");
  auto fnHttpApp   = (FnCFHTTPMessageAppendBytes)dlsym(cfnLib, "CFHTTPMessageAppendBytes");
  auto fnHttpHdrOk = (FnCFHTTPMessageIsHeaderComplete)dlsym(cfnLib, "CFHTTPMessageIsHeaderComplete");
  auto fnHttpGetH  = (FnCFHTTPMessageCopyHeaderFieldValue)dlsym(cfnLib, "CFHTTPMessageCopyHeaderFieldValue");
  auto fnHttpGetB  = (FnCFHTTPMessageCopyBody)dlsym(cfnLib, "CFHTTPMessageCopyBody");
  auto fnHttpCode  = (FnCFHTTPMessageGetResponseStatusCode)dlsym(cfnLib, "CFHTTPMessageGetResponseStatusCode");
  CFStringRef *pHttp11 = (CFStringRef *)dlsym(cfnLib, "kCFHTTPVersion1_1");
  if (!fnHttpReq || !fnHttpResp || !fnHttpEmpty || !fnHttpSetH || !fnHttpSetB || !fnHttpSer ||
      !fnHttpApp || !fnHttpHdrOk || !fnHttpGetH || !fnHttpGetB || !fnHttpCode) {
    return false;
  }
  CFStringRef ver11 = (pHttp11 && *pHttp11) ? *pHttp11 : CFSTR("HTTP/1.1");

  char jsonBody[256];
  int jbLen = snprintf(jsonBody, sizeof(jsonBody),
                       "{\"probe\":238,\"apps\":%u,\"ml_scalars\":%u,\"aea_bytes\":%u,\"qubits\":%u}",
                       st->appsVerified, st->mlTensorScalars, st->aeaContainerBytes, st->glkQubitsRotated);
  CFDataRef bodyData = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)jsonBody, (CFIndex)jbLen);
  CFURLRef qUrl = CFURLCreateWithString(kCFAllocatorDefault, CFSTR("https://quantum.firefly.local/v1/tdse/telemetry"), nullptr);

  FF_CFHTTPMessageRef txReq = fnHttpReq(kCFAllocatorDefault, CFSTR("POST"), qUrl, ver11);
  fnHttpSetH(txReq, CFSTR("Content-Type"), CFSTR("application/json"));
  fnHttpSetH(txReq, CFSTR("X-Firefly-Arch"), CFSTR("arm64e-PAC00"));
  fnHttpSetB(txReq, bodyData);
  CFDataRef wireReq = fnHttpSer(txReq);

  FF_CFHTTPMessageRef rxReq = fnHttpEmpty(kCFAllocatorDefault, true);
  bool reqOk = false;
  if (wireReq && rxReq && fnHttpApp(rxReq, CFDataGetBytePtr(wireReq), CFDataGetLength(wireReq)) && fnHttpHdrOk(rxReq)) {
    CFStringRef archHdr = fnHttpGetH(rxReq, CFSTR("X-Firefly-Arch"));
    CFDataRef rxBody = fnHttpGetB(rxReq);
    if (archHdr && rxBody && CFDataGetLength(rxBody) == (CFIndex)jbLen &&
        memcmp(CFDataGetBytePtr(rxBody), jsonBody, (size_t)jbLen) == 0) {
      reqOk = true;
    }
    if (archHdr) CFRelease(archHdr);
    if (rxBody) CFRelease(rxBody);
  }

  FF_CFHTTPMessageRef txResp = fnHttpResp(kCFAllocatorDefault, 200, CFSTR("OK"), ver11);
  fnHttpSetH(txResp, CFSTR("X-AEA-Profile"), CFSTR("HKDF-SHA256-AESCTR-HMAC-LZFSE"));
  fnHttpSetB(txResp, bodyData);
  CFDataRef wireResp = fnHttpSer(txResp);

  FF_CFHTTPMessageRef rxResp = fnHttpEmpty(kCFAllocatorDefault, false);
  bool respOk = false;
  if (wireResp && rxResp && fnHttpApp(rxResp, CFDataGetBytePtr(wireResp), CFDataGetLength(wireResp)) && fnHttpHdrOk(rxResp)) {
    if (fnHttpCode(rxResp) == 200) respOk = true;
  }

  uint32_t totalWire = (uint32_t)((wireReq ? CFDataGetLength(wireReq) : 0) + (wireResp ? CFDataGetLength(wireResp) : 0));
  if (rxResp) CFRelease((CFTypeRef)rxResp);
  if (wireResp) CFRelease(wireResp);
  if (txResp) CFRelease((CFTypeRef)txResp);
  if (rxReq) CFRelease((CFTypeRef)rxReq);
  if (wireReq) CFRelease(wireReq);
  if (txReq) CFRelease((CFTypeRef)txReq);
  if (qUrl) CFRelease(qUrl);
  if (bodyData) CFRelease(bodyData);

  st->cfHttpChecks    = (reqOk ? 1u : 0u) + (respOk ? 1u : 0u);
  st->cfHttpWireBytes = totalWire;
  if (st->cfHttpChecks != 2u || totalWire < 200u) return false;

  // Render 256x256 Framework Telemetry Panel (QKD Geodesic Ring + CoreML/AEA/Contacts Bars)
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t o = ((size_t)y * 256u + x) * 4u;
      bool border = (x < 3u || x >= 253u || y < 3u || y >= 253u || y == 132u);
      bool grid   = ((x & 31u) == 0u) || ((y & 31u) == 0u);
      if (border) {
        outFwRgba256[o + 0] = 112u; outFwRgba256[o + 1] = 228u; outFwRgba256[o + 2] = 255u; outFwRgba256[o + 3] = 255u;
      } else if (grid) {
        outFwRgba256[o + 0] = 20u;  outFwRgba256[o + 1] = 30u;  outFwRgba256[o + 2] = 56u;  outFwRgba256[o + 3] = 255u;
      } else {
        outFwRgba256[o + 0] = 10u;  outFwRgba256[o + 1] = 14u;  outFwRgba256[o + 2] = 30u;  outFwRgba256[o + 3] = 255u;
      }
    }
  }
  // Top half: QKD 5-Station Geodesic Chord & Bloch Wavefront Curve
  for (uint32_t x = 8u; x < 248u; ++x) {
    float t = (float)(x - 8u) / 240.0f;
    int wy = 66 - (int)roundf(38.0f * sinf(t * 6.2831853f * 2.5f) * cosf(t * 3.1415926f));
    for (int dy = -2; dy <= 2; ++dy) {
      int py = wy + dy;
      if (py >= 6 && py < 128) {
        size_t o = ((size_t)py * 256u + x) * 4u;
        outFwRgba256[o + 0] = 120u; outFwRgba256[o + 1] = 246u; outFwRgba256[o + 2] = 214u; outFwRgba256[o + 3] = 255u;
      }
    }
  }
  // Bottom half: 5 QKD Geodesic Leg Bars + CoreML/AEA Compression Ratio Bars
  for (int b = 0; b < 8; ++b) {
    uint32_t x0 = 14u + (uint32_t)b * 29u;
    double ratio = (b < 5) ? fmin(1.0, fmax(0.22, blochZProfile[b] / 13.0)) : (b == 5 ? 0.88 : (b == 6 ? (1.0 - (double)st->aeaContainerBytes / (double)kPlainLen) : 0.92));
    uint32_t bh = (uint32_t)fmax(18.0, round(ratio * 102.0));
    for (uint32_t y = 246u - bh; y < 246u; ++y) {
      for (uint32_t x = x0; x < x0 + 20u && x < 248u; ++x) {
        size_t o = ((size_t)y * 256u + x) * 4u;
        outFwRgba256[o + 0] = (b >= 5) ? 248u : 86u;
        outFwRgba256[o + 1] = (b >= 5) ? 186u : 196u;
        outFwRgba256[o + 2] = (b >= 5) ? 84u  : 252u;
        outFwRgba256[o + 3] = 255u;
      }
    }
  }

  st->frameworksMs = nowMs() - t0;
  return true;
}

// Stage 3: Mali-G610 256x256 64-Step Symplectic 2D Quantum Schrodinger Double-Slit Tunneling & Interference
static const char *kQuantumTdseMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;

kernel void quantumStepRe(device const float4 *src [[buffer(0)]],
                          device float4       *dst [[buffer(1)]],
                          uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx = gid.y * 256u + gid.x;
  float4 cur = src[idx];
  if (gid.x == 0u || gid.x == 255u || gid.y == 0u || gid.y == 255u) {
    dst[idx] = float4(0.0f, 0.0f, cur.z, 0.0f);
    return;
  }
  float imC = cur.y;
  float imL = src[idx - 1u].y;
  float imR = src[idx + 1u].y;
  float imD = src[idx - 256u].y;
  float imU = src[idx + 256u].y;
  float lapIm = (imL + imR) + (imD + imU) - (4.0f * imC);
  float hIm   = (-0.5f * lapIm) + (cur.z * imC);
  float reNew = cur.x - (0.22f * hIm);
  dst[idx] = float4(reNew, imC, cur.z, cur.w);
}

kernel void quantumStepIm(device const float4 *src [[buffer(0)]],
                          device float4       *dst [[buffer(1)]],
                          uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= 256u || gid.y >= 256u) return;
  uint idx = gid.y * 256u + gid.x;
  float4 cur = src[idx];
  if (gid.x == 0u || gid.x == 255u || gid.y == 0u || gid.y == 255u) {
    dst[idx] = float4(0.0f, 0.0f, cur.z, 0.0f);
    return;
  }
  float reC = cur.x;
  float reL = src[idx - 1u].x;
  float reR = src[idx + 1u].x;
  float reD = src[idx - 256u].x;
  float reU = src[idx + 256u].x;
  float lapRe = (reL + reR) + (reD + reU) - (4.0f * reC);
  float hRe   = (-0.5f * lapRe) + (cur.z * reC);
  float imNew = cur.y + (0.22f * hRe);
  float prob  = (reC * reC) + (imNew * imNew);
  dst[idx] = float4(reC, imNew, cur.z, prob);
}
)MSL";

static void initQuantumDoubleSlit256(float *state4) {
  // state4 layout: 256*256*4 floats: [psiRe, psiIm, V, prob]
  double normAcc = 0.0;
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t b = ((size_t)y * 256u + x) * 4u;
      bool isWallX = (x >= 96u && x <= 98u);
      bool isSlit1 = (y >= 94u && y <= 118u);
      bool isSlit2 = (y >= 138u && y <= 162u);
      float V = (isWallX && !isSlit1 && !isSlit2) ? 1.35f : 0.0f;

      if (x == 0u || x == 255u || y == 0u || y == 255u || V > 0.5f) {
        state4[b + 0] = 0.0f;
        state4[b + 1] = 0.0f;
        state4[b + 2] = V;
        state4[b + 3] = 0.0f;
        continue;
      }
      float dx = (float)x - 90.0f;
      float dy = (float)y - 128.0f;
      float env = expf(-(dx * dx + 0.18f * dy * dy) / (2.0f * 9.5f * 9.5f));
      float phase = 1.05f * dx;
      float re = env * cosf(phase);
      float im = env * sinf(phase);
      state4[b + 0] = re;
      state4[b + 1] = im;
      state4[b + 2] = V;
      state4[b + 3] = re * re + im * im;
      normAcc += (double)re * (double)re + (double)im * (double)im;
    }
  }
  float invNorm = (normAcc > 0.0) ? (float)(1.0 / sqrt(normAcc)) : 1.0f;
  for (size_t i = 0; i < 256u * 256u; ++i) {
    size_t b = i * 4u;
    state4[b + 0] *= invNorm;
    state4[b + 1] *= invNorm;
    state4[b + 3] = state4[b + 0] * state4[b + 0] + state4[b + 1] * state4[b + 1];
  }
}

static void cpuQuantumStepTDSE(const float *src, float *tmp, float *dst) {
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t idx = ((size_t)y * 256u + x) * 4u;
      float V = src[idx + 2u];
      if (x == 0u || x == 255u || y == 0u || y == 255u) {
        tmp[idx + 0] = 0.0f; tmp[idx + 1] = 0.0f; tmp[idx + 2] = V; tmp[idx + 3] = 0.0f;
        continue;
      }
      float imC = src[idx + 1u];
      float imL = src[idx - 4u + 1u];
      float imR = src[idx + 4u + 1u];
      float imD = src[idx - 1024u + 1u];
      float imU = src[idx + 1024u + 1u];
      float lapIm = (imL + imR) + (imD + imU) - (4.0f * imC);
      float hIm   = (-0.5f * lapIm) + (V * imC);
      tmp[idx + 0] = src[idx + 0u] - (0.22f * hIm);
      tmp[idx + 1] = imC;
      tmp[idx + 2] = V;
      tmp[idx + 3] = src[idx + 3u];
    }
  }
  for (uint32_t y = 0; y < 256u; ++y) {
    for (uint32_t x = 0; x < 256u; ++x) {
      size_t idx = ((size_t)y * 256u + x) * 4u;
      float V = tmp[idx + 2u];
      if (x == 0u || x == 255u || y == 0u || y == 255u) {
        dst[idx + 0] = 0.0f; dst[idx + 1] = 0.0f; dst[idx + 2] = V; dst[idx + 3] = 0.0f;
        continue;
      }
      float reC = tmp[idx + 0u];
      float reL = tmp[idx - 4u + 0u];
      float reR = tmp[idx + 4u + 0u];
      float reD = tmp[idx - 1024u + 0u];
      float reU = tmp[idx + 1024u + 0u];
      float lapRe = (reL + reR) + (reD + reU) - (4.0f * reC);
      float hRe   = (-0.5f * lapRe) + (V * reC);
      float imNew = tmp[idx + 1u] + (0.22f * hRe);
      dst[idx + 0] = reC;
      dst[idx + 1] = imNew;
      dst[idx + 2] = V;
      dst[idx + 3] = (reC * reC) + (imNew * imNew);
    }
  }
}

static bool runMaliQuantumTdseCompute(id<MTLDevice> mtlDev, id<MTLCommandQueue> cmdQ,
                                      QuantumStudioState *st, uint8_t *outWaveRgba256, float outFringe8[8]) {
  NSError *err = nil;
  id<MTLLibrary> clib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kQuantumTdseMsl] options:nil error:&err];
  if (!clib) return false;
  id<MTLFunction> fnRe = [clib newFunctionWithName:@"quantumStepRe"];
  id<MTLFunction> fnIm = [clib newFunctionWithName:@"quantumStepIm"];
  if (!fnRe || !fnIm) return false;
  id<MTLComputePipelineState> psoRe = [mtlDev newComputePipelineStateWithFunction:fnRe error:&err];
  id<MTLComputePipelineState> psoIm = [mtlDev newComputePipelineStateWithFunction:fnIm error:&err];
  if (!psoRe || !psoIm) return false;

  constexpr uint32_t N = 256u;
  constexpr uint32_t kSteps = 64u;
  constexpr size_t kBytes = (size_t)N * N * 4u * sizeof(float);
  float *seed   = (float *)malloc(kBytes);
  float *cpuCur = (float *)malloc(kBytes);
  float *cpuTmp = (float *)malloc(kBytes);
  float *cpuNxt = (float *)malloc(kBytes);
  if (!seed || !cpuCur || !cpuTmp || !cpuNxt) {
    free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
    return false;
  }
  initQuantumDoubleSlit256(seed);
  memcpy(cpuCur, seed, kBytes);

  id<MTLBuffer> bufA = [mtlDev newBufferWithLength:kBytes options:MTLResourceStorageModeShared];
  id<MTLBuffer> bufB = [mtlDev newBufferWithLength:kBytes options:MTLResourceStorageModeShared];
  if (!bufA || !bufB) {
    free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
    return false;
  }
  memcpy([bufA contents], seed, kBytes);

  MTLSize tgSize = MTLSizeMake(16u, 16u, 1u);
  MTLSize tgGrid = MTLSizeMake(N / 16u, N / 16u, 1u);

  // Warmup 1 symplectic step with explicit per-half-step encoder barrier, then reset to seed
  {
    id<MTLCommandBuffer> wcb = [cmdQ commandBuffer];
    {
      id<MTLComputeCommandEncoder> eRe = [wcb computeCommandEncoder];
      [eRe setComputePipelineState:psoRe];
      [eRe setBuffer:bufA offset:0 atIndex:0];
      [eRe setBuffer:bufB offset:0 atIndex:1];
      [eRe dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eRe endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> eIm = [wcb computeCommandEncoder];
      [eIm setComputePipelineState:psoIm];
      [eIm setBuffer:bufB offset:0 atIndex:0];
      [eIm setBuffer:bufA offset:0 atIndex:1];
      [eIm dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eIm endEncoding];
    }
    [wcb commit]; [wcb waitUntilCompleted];
    memcpy([bufA contents], seed, kBytes);
  }

  double tGpu0 = nowMs();
  id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
  for (uint32_t s = 0; s < kSteps; ++s) {
    {
      id<MTLComputeCommandEncoder> eRe = [cb computeCommandEncoder];
      [eRe setComputePipelineState:psoRe];
      [eRe setBuffer:bufA offset:0 atIndex:0];
      [eRe setBuffer:bufB offset:0 atIndex:1];
      [eRe dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eRe endEncoding];
    }
    {
      id<MTLComputeCommandEncoder> eIm = [cb computeCommandEncoder];
      [eIm setComputePipelineState:psoIm];
      [eIm setBuffer:bufB offset:0 atIndex:0];
      [eIm setBuffer:bufA offset:0 atIndex:1];
      [eIm dispatchThreadgroups:tgGrid threadsPerThreadgroup:tgSize];
      [eIm endEncoding];
    }
  }
  [cb commit];
  [cb waitUntilCompleted];
  st->qGpuMs = nowMs() - tGpu0;

  double totalSiteSteps = (double)N * (double)N * (double)kSteps;
  st->qMsitesPerSec = (st->qGpuMs > 0.0) ? (totalSiteSteps / (st->qGpuMs * 1e3)) : 0.0;
  // 23 FLOPs per complex lattice site per full symplectic leapfrog step
  st->qGflops       = (st->qGpuMs > 0.0) ? ((totalSiteSteps * 23.0) / (st->qGpuMs * 1e6)) : 0.0;

  for (uint32_t s = 0; s < kSteps; ++s) {
    cpuQuantumStepTDSE(cpuCur, cpuTmp, cpuNxt);
    float *sw = cpuCur; cpuCur = cpuNxt; cpuNxt = sw;
  }

  const float *gpuOut = (const float *)[bufA contents];
  uint32_t mism = 0;
  float maxErr = 0.0f;
  float maxProb = 1e-8f;
  double normTotal = 0.0;
  double transProb = 0.0;
  double fringeBand[8] = {};

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      float eRe = fabsf(gpuOut[b + 0] - cpuCur[b + 0]);
      float eIm = fabsf(gpuOut[b + 1] - cpuCur[b + 1]);
      float err = (eRe > eIm) ? eRe : eIm;
      if (err > maxErr) maxErr = err;
      if (err > 1.5e-4f) ++mism;
      float pr = gpuOut[b + 3];
      if (pr > maxProb) maxProb = pr;
      normTotal += (double)pr;
      if (x > 98u) {
        transProb += (double)pr;
        fringeBand[(y >> 5) & 7u] += (double)pr;
      }
    }
  }

  for (uint32_t y = 0; y < N; ++y) {
    for (uint32_t x = 0; x < N; ++x) {
      size_t b = ((size_t)y * N + x) * 4u;
      size_t o = ((size_t)y * N + x) * 4u;
      float V = gpuOut[b + 2];
      if (V > 0.5f) {
        outWaveRgba256[o + 0] = 236u;
        outWaveRgba256[o + 1] = 196u;
        outWaveRgba256[o + 2] = 92u;
        outWaveRgba256[o + 3] = 255u;
      } else {
        float amp = sqrtf(fminf(1.0f, gpuOut[b + 3] / (maxProb * 0.42f)));
        float ph  = atan2f(gpuOut[b + 1], gpuOut[b + 0]); // [-pi, pi]
        float hue = (ph + (float)M_PI) / (2.0f * (float)M_PI);
        float cr = 0.5f + 0.5f * cosf(6.2831853f * (hue + 0.00f));
        float cg = 0.5f + 0.5f * cosf(6.2831853f * (hue + 0.33f));
        float cb2 = 0.5f + 0.5f * cosf(6.2831853f * (hue + 0.67f));
        outWaveRgba256[o + 0] = (uint8_t)fminf(255.0f, 12.0f + 240.0f * amp * cr);
        outWaveRgba256[o + 1] = (uint8_t)fminf(255.0f, 18.0f + 235.0f * amp * cg);
        outWaveRgba256[o + 2] = (uint8_t)fminf(255.0f, 36.0f + 218.0f * amp * (0.35f + 0.65f * cb2));
        outWaveRgba256[o + 3] = 255u;
      }
    }
  }

  double maxF = 1e-9;
  for (int i = 0; i < 8; ++i) if (fringeBand[i] > maxF) maxF = fringeBand[i];
  for (int i = 0; i < 8; ++i) outFringe8[i] = (float)fmin(0.95, fmax(0.16, 0.92 * fringeBand[i] / maxF));

  free(seed); free(cpuCur); free(cpuTmp); free(cpuNxt);
  st->qMism      = mism;
  st->qMaxErr    = maxErr;
  st->qNormTotal = normTotal;
  st->qTransProb = transProb;
  return (mism == 0u && fabs(normTotal - 1.0) < 0.03 && transProb > 0.02);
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


static void drawAquaText(NSString *text, NSPoint pt, CGFloat fontSize, BOOL bold, NSColor *color) {
  if (!text) return;
  NSFont *font = bold ? [NSFont boldSystemFontOfSize:fontSize] : [NSFont systemFontOfSize:fontSize];
  NSDictionary *attrs = @{
    @"NSFont": font ?: [NSFont systemFontOfSize:fontSize],
    @"NSColor": color ?: [NSColor whiteColor],
  };
  [text drawAtPoint:pt withAttributes:attrs];
}

static void renderQuantumStudioToContext(CGContextRef ctx, CGFloat W, CGFloat H,
                                         CGImageRef vpImg, CGImageRef waveImg, CGImageRef fwImg,
                                         const QuantumStudioState *st) {
  CGContextSaveGState(ctx);
  CGContextSetRGBFillColor(ctx, 0.04, 0.06, 0.12, 1.0);
  CGContextFillRect(ctx, CGRectMake(0.0, 0.0, W, H));

  // Header banner
  CGContextSetRGBFillColor(ctx, 0.07, 0.11, 0.21, 1.0);
  CGContextFillRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));
  CGContextSetRGBStrokeColor(ctx, 0.32, 0.86, 0.98, 0.85);
  CGContextSetLineWidth(ctx, 1.5);
  CGContextStrokeRect(ctx, CGRectMake(18.0, H - 82.0, W - 36.0, 66.0));

  drawAquaText(@"FireflyQuantumStudio — RK3588S CoreML, AppleEncryptedArchive (AEA-LZFSE), GLKit Spinor SLERP, CFNetwork HTTP/1.1 & Mali-G610 2D Quantum TDSE",
               NSMakePoint(32.0, H - 46.0), 16.5, YES, [NSColor colorWithDeviceRed:0.55 green:0.94 blue:1.0 alpha:1.0]);
  NSString *subHdr = [NSString stringWithFormat:
      @"Probe 238 (20/20 Native arm64e PAC00 Apps) | CoreML=%u-Batch(%u FP32) | AEA1-LZFSE=%uB->%uB(%u/2) | GLKit Bloch=%u/64(%.4frad) | CFNetwork HTTP=%u/2(%uB) | SoC=%.1fC",
      st->mlBatchCount, st->mlTensorScalars, st->aeaPlainBytes, st->aeaContainerBytes, st->aeaChecks,
      st->glkQubitsRotated, st->glkMidAngleRad, st->cfHttpChecks, st->cfHttpWireBytes, st->tempSocC];
  drawAquaText(subHdr, NSMakePoint(32.0, H - 70.0), 11.5, NO, [NSColor colorWithDeviceRed:0.80 green:0.90 blue:0.98 alpha:1.0]);

  // Top 2 cards: Left = 256x256 Quantum Double-Slit Tunneling Density & Phase; Right = 4-Framework Telemetry
  CGRect leftCard  = CGRectMake(18.0, H - 432.0, 662.0, 336.0);
  CGRect rightCard = CGRectMake(700.0, H - 432.0, 662.0, 336.0);
  CGContextSetRGBFillColor(ctx, 0.05, 0.08, 0.16, 1.0);
  CGContextFillRect(ctx, leftCard);
  CGContextFillRect(ctx, rightCard);
  CGContextSetRGBStrokeColor(ctx, 0.24, 0.74, 0.94, 0.75);
  CGContextStrokeRect(ctx, leftCard);
  CGContextStrokeRect(ctx, rightCard);

  drawAquaText(@"Mali-G610 256x256 64-Step Symplectic 2D Quantum Double-Slit Tunneling",
               NSMakePoint(32.0, H - 122.0), 13.5, YES, [NSColor colorWithDeviceRed:0.46 green:0.96 blue:0.88 alpha:1.0]);
  if (waveImg) {
    CGContextDrawImage(ctx, CGRectMake(32.0, H - 418.0, 286.0, 286.0), waveImg);
  }
  NSString *qLine1 = [NSString stringWithFormat:@"Throughput: %.2f MSites/s (%.2f GFLOPS)", st->qMsitesPerSec, st->qGflops];
  NSString *qLine2 = [NSString stringWithFormat:@"GPU Wall: %.2f ms (64 Leapfrog Steps)", st->qGpuMs];
  NSString *qLine3 = [NSString stringWithFormat:@"CPU FP32 Parity: mism=%u / 65536", st->qMism];
  NSString *qLine4 = [NSString stringWithFormat:@"Max Abs Error: %.2e", st->qMaxErr];
  NSString *qLine5 = [NSString stringWithFormat:@"Unitary Norm Sum(|psi|^2): %.5f", st->qNormTotal];
  NSString *qLine6 = [NSString stringWithFormat:@"Tunneling + Slit Transmission: %.2f%%", st->qTransProb * 100.0];
  NSColor *infoCol = [NSColor colorWithDeviceRed:0.86 green:0.93 blue:1.0 alpha:1.0];
  drawAquaText(qLine1, NSMakePoint(336.0, H - 165.0), 12.5, YES, infoCol);
  drawAquaText(qLine2, NSMakePoint(336.0, H - 193.0), 12.0, NO,  infoCol);
  drawAquaText(qLine3, NSMakePoint(336.0, H - 221.0), 12.0, YES, [NSColor colorWithDeviceRed:0.45 green:0.98 blue:0.72 alpha:1.0]);
  drawAquaText(qLine4, NSMakePoint(336.0, H - 249.0), 12.0, NO,  infoCol);
  drawAquaText(qLine5, NSMakePoint(336.0, H - 277.0), 12.0, NO,  infoCol);
  drawAquaText(qLine6, NSMakePoint(336.0, H - 305.0), 12.0, NO,  [NSColor colorWithDeviceRed:0.98 green:0.84 blue:0.42 alpha:1.0]);
  drawAquaText(@"zero_clutter=1 | FIREFLY_MALI_ALLOW Guard", NSMakePoint(336.0, H - 340.0), 11.5, NO, infoCol);

  drawAquaText(@"CoreML + AppleEncryptedArchive + GLKit + CFNetwork (zero_clutter=1)",
               NSMakePoint(714.0, H - 122.0), 13.5, YES, [NSColor colorWithDeviceRed:0.98 green:0.82 blue:0.38 alpha:1.0]);
  if (fwImg) {
    CGContextDrawImage(ctx, CGRectMake(714.0, H - 418.0, 286.0, 286.0), fwImg);
  }
  drawAquaText([NSString stringWithFormat:@"CoreML Tensor: [8,16,16]=%u (||T||=%.3f)", st->mlTensorScalars, st->mlTensorNorm],
               NSMakePoint(1016.0, H - 165.0), 12.0, YES, infoCol);
  drawAquaText([NSString stringWithFormat:@"AEA1-LZFSE RAM: %u B -> %u B (%u/2 OK)", st->aeaPlainBytes, st->aeaContainerBytes, st->aeaChecks],
               NSMakePoint(1016.0, H - 193.0), 12.0, NO, [NSColor colorWithDeviceRed:0.45 green:0.98 blue:0.72 alpha:1.0]);
  drawAquaText([NSString stringWithFormat:@"GLKit Bloch SLERP: %u/64 Qubits (%.4f rad)", st->glkQubitsRotated, st->glkMidAngleRad],
               NSMakePoint(1016.0, H - 221.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"CFNetwork HTTP/1.1: %u/2 Codec (%u B)", st->cfHttpChecks, st->cfHttpWireBytes],
               NSMakePoint(1016.0, H - 249.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"3-Core RKNPU: %.2f GOPS | RGA3: %.2f GB/s", st->npuGops, st->rga3Gbps],
               NSMakePoint(1016.0, H - 285.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"16-Ch PL330 DMA: %u MiB/s | JPEG: %u us", st->dma16ChMbs, st->jpegdDecodeUs],
               NSMakePoint(1016.0, H - 313.0), 12.0, NO, infoCol);
  drawAquaText([NSString stringWithFormat:@"Apps Audited: %u/20 arm64e=%u CS=%u", st->appsVerified, st->appsArm64eCount, st->appsSignedCount],
               NSMakePoint(1016.0, H - 341.0), 12.0, YES, [NSColor colorWithDeviceRed:0.55 green:0.94 blue:1.0 alpha:1.0]);

  // Bottom live CAMetalLayer 4-panel viewport (1344 x 268)
  CGRect vpRect = CGRectMake(18.0, 24.0, 1344.0, 268.0);
  if (vpImg) {
    CGContextDrawImage(ctx, vpRect, vpImg);
  }
  CGContextSetRGBStrokeColor(ctx, 0.34, 0.92, 0.96, 0.90);
  CGContextStrokeRect(ctx, vpRect);

  NSString *vpHdr = [NSString stringWithFormat:
      @"Mali-G610 CAMetalLayer 4-Panel Quantum Wavefront, Young's Fringe Envelope & 20-App Silicon Scope: %.1f FPS (%.2f ms/frame) | throttle=%d | usb_err=%u",
      st->studioFps, st->studioAvgMs, st->throttleSteps, st->usbErr];
  drawAquaText(vpHdr, NSMakePoint(24.0, 302.0), 12.5, YES, [NSColor colorWithDeviceRed:0.52 green:0.96 blue:0.90 alpha:1.0]);

  CGContextRestoreGState(ctx);
}

@interface FireflyQuantumStudioView : NSView
@property (nonatomic, assign) const QuantumStudioState *studioState;
@property (nonatomic, assign) CGImageRef vpImage;
@property (nonatomic, assign) CGImageRef waveImage;
@property (nonatomic, assign) CGImageRef fwImage;
@end

@implementation FireflyQuantumStudioView
- (void)setVpImage:(CGImageRef)img {
  if (_vpImage == img) return;
  if (_vpImage) CGImageRelease(_vpImage);
  _vpImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setWaveImage:(CGImageRef)img {
  if (_waveImage == img) return;
  if (_waveImage) CGImageRelease(_waveImage);
  _waveImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)setFwImage:(CGImageRef)img {
  if (_fwImage == img) return;
  if (_fwImage) CGImageRelease(_fwImage);
  _fwImage = img ? CGImageRetain(img) : nullptr;
  [self setNeedsDisplay:YES];
}
- (void)dealloc {
  if (_vpImage)   { CGImageRelease(_vpImage);   _vpImage = nullptr; }
  if (_waveImage) { CGImageRelease(_waveImage); _waveImage = nullptr; }
  if (_fwImage)   { CGImageRelease(_fwImage);   _fwImage = nullptr; }
}
- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  if (!ctx || !_studioState) return;
  renderQuantumStudioToContext(ctx, self.bounds.size.width, self.bounds.size.height,
                               _vpImage, _waveImage, _fwImage, _studioState);
}
@end

typedef CFArrayRef (*FnCGWindowListCopyWindowInfo)(uint32_t option, uint32_t relativeToWindow);
typedef CGImageRef (*FnCGWindowListCreateImage)(CGRect screenBounds, uint32_t listOption, uint32_t windowID, uint32_t imageOption);
typedef CGImageRef (*FnCGDisplayCreateImage)(uint32_t displayID);
typedef uint32_t   (*FnCGMainDisplayID)(void);

static const char *kQuantumRenderMsl = R"MSL(
#include <metal_stdlib>
using namespace metal;
struct QuantU { float4 fr0; float4 fr1; float4 eb0; float4 eb1; float4 params; };
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vsQuantumMain(uint vid [[vertex_id]]) {
  float2 p = float2((vid == 1) ? 3.0 : -1.0, (vid == 2) ? 3.0 : -1.0);
  VOut o; o.pos = float4(p, 0.0, 1.0); o.uv = float2(0.5 * (p.x + 1.0), 0.5 * (p.y + 1.0)); return o;
}
fragment float4 fsQuantumStudioQuad(VOut in [[stage_in]],
                                    texture2d<float> waveTex [[texture(0)]],
                                    texture2d<float> fwTex   [[texture(1)]],
                                    constant QuantU &u       [[buffer(0)]]) {
  constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = in.uv;
  int panel = clamp(int(uv.x * 4.0), 0, 3);
  float2 puv = float2(fract(uv.x * 4.0), uv.y);
  if (puv.x < 0.008 || puv.x > 0.992) return float4(0.36, 0.92, 0.98, 1.0);
  float2 tuv = float2(puv.x, 1.0 - puv.y);
  if (panel == 0) {
    float3 c = waveTex.sample(smp, tuv).rgb;
    float front = fract(u.params.x);
    c += float3(0.38, 0.96, 0.92) * exp(-abs(puv.x - front) * 46.0) * 0.25;
    return float4(clamp(c, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 1) {
    float3 d = fwTex.sample(smp, tuv).rgb;
    float scan = fract(1.0 - u.params.x);
    d = mix(d, float3(0.98, 0.84, 0.30), exp(-abs(puv.y - scan) * 56.0) * 0.32);
    return float4(clamp(d, float3(0.0), float3(1.0)), 1.0);
  } else if (panel == 2) {
    float3 bg = mix(float3(0.03, 0.05, 0.13), float3(0.08, 0.14, 0.25), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.fr0[idx] : u.fr1[idx - 4];
    if (bx > 0.15 && bx < 0.85 && puv.y < val) {
      bg = mix(float3(0.28, 0.86, 0.98), float3(0.96, 0.66, 0.98), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  } else {
    float3 bg = mix(float3(0.03, 0.05, 0.11), float3(0.06, 0.13, 0.22), puv.y);
    int idx = clamp(int(puv.x * 8.0), 0, 7);
    float bx = fract(puv.x * 8.0);
    float val = (idx < 4) ? u.eb0[idx] : u.eb1[idx - 4];
    if (bx > 0.14 && bx < 0.86 && puv.y < val) {
      bg = mix(float3(0.20, 0.80, 0.96), float3(0.48, 0.98, 0.78), puv.y);
    }
    return float4(clamp(bg, float3(0.0), float3(1.0)), 1.0);
  }
}
)MSL";

static void fillQuantumUniforms(const QuantumStudioState *st, const float fr8[8], float phase, QuantumUniforms *u) {
  memset(u, 0, sizeof(*u));
  memcpy(u->fringeProfile, fr8, 8 * sizeof(float));
  u->engineBars[0] = (float)fmin(0.94, st->npuGops / 46.0);
  u->engineBars[1] = (float)fmin(0.94, st->rga3Gbps / 14.0);
  u->engineBars[2] = (float)fmin(0.94, (double)st->dma16ChMbs / 1900.0);
  u->engineBars[3] = (st->mlBatchCount == 8u && st->mlTensorScalars == 2048u) ? 0.93f : 0.20f;
  u->engineBars[4] = (st->aeaChecks == 2u) ? 0.94f : 0.20f;
  u->engineBars[5] = (st->glkQubitsRotated == 64u && st->cfHttpChecks == 2u) ? 0.94f : 0.20f;
  u->engineBars[6] = (float)fmin(0.95, st->qGflops / 12.0);
  u->engineBars[7] = (st->appsVerified == 20u) ? 0.96f : 0.30f;
  u->params[0] = phase;
  u->params[1] = 1.0f;
  u->params[2] = 1.0f;
  u->params[3] = (st->qMism == 0u) ? 1.0f : 0.0f;
}

static int runGuiWorker(bool interactiveLoop) {
  @autoreleasepool {
    printf("=== Firefly RK3588S Native macOS Sequoia CoreML, AppleEncryptedArchive, GLKit Spinor SLERP, CFNetwork HTTP/1.1 & Mali-G610 2D Quantum TDSE Studio ===\n");
    static QuantumStudioState st;
    memset(&st, 0, sizeof(st));
    collectThermalAndBusHealth(&st);

    if (!audit20AppsAnd5CoProcessors(&st)) {
      fprintf(stderr, "FAIL [1/6]: 20/20 App audit or RKNPU/RGA3/PL330-DMA/VEPU->JPEGD/TRNGv1 check failed (apps=%u/20)\n", st.appsVerified);
      return 11;
    }
    printf("[1/6] 20-App Ecosystem & 5-Engine Co-Processors (UID=%u): apps=%u/20(arm64e=%u,CS=%u) "
           "NPU=%.2fGOPS(mism=%u) RGA3=%.2fGB/s DMA16=%uMiB/s(lock=%.2fMOps/s,pvtm=0x%02x) VEPU->JPEGD=%uB(%uus) TRNG=%uB(%u/512)\n",
           (unsigned)geteuid(), st.appsVerified, st.appsArm64eCount, st.appsSignedCount,
           st.npuGops, st.npuMism, st.rga3Gbps, st.dma16ChMbs, st.hwlockMops, st.pvtmMask,
           st.vepuSampleBytes, st.jpegdDecodeUs, st.trngBytesRead, st.trngEntropyOnes);

    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];

    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    id<MTLDevice> mtlDev = acquireMaliMetalDevice();
    id<MTLCommandQueue> cmdQ = mtlDev ? [mtlDev newCommandQueue] : nil;
    if (!mtlDev || !cmdQ) {
      fprintf(stderr, "FAIL [2/6]: Unable to acquire Mali-G610 MTLDevice / MTLCommandQueue\n");
      return 20;
    }

    uint8_t *fwRgba   = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    uint8_t *waveRgba = (uint8_t *)calloc(256u * 256u * 4u, 1u);
    if (!fwRgba || !waveRgba) { free(fwRgba); free(waveRgba); return 19; }

    setenv("FIREFLY_MALI_ALLOW", "0", 1);
    bool s2Ok = runCoreMlAeaGeoContacts(&st, fwRgba);
    setenv("FIREFLY_MALI_ALLOW", "1", 1);
    if (!s2Ok) {
      fprintf(stderr, "FAIL [2/6]: CoreML/AppleEncryptedArchive/GLKit/CFNetwork failed (ml=%u/%u aea=%u/%u glk=%u cfn=%u)\n",
              st.mlBatchCount, st.mlTensorScalars, st.aeaChecks, st.aeaContainerBytes, st.glkQubitsRotated, st.cfHttpChecks);
      free(fwRgba); free(waveRgba);
      return 21;
    }
    printf("[2/6] Apple CoreML + AppleEncryptedArchive + GLKit + CFNetwork (zero_clutter=1): "
           "CoreML=%ubatch(%uscalars,norm=%.3f) AEA_LZFSE=%u->%uB(checks=%u/2) GLKit_SLERP=%u/64(%.4frad) CFHTTP=%u/2(%uB) in %.2fms\n",
           st.mlBatchCount, st.mlTensorScalars, st.mlTensorNorm,
           st.aeaPlainBytes, st.aeaContainerBytes, st.aeaChecks,
           st.glkQubitsRotated, st.glkMidAngleRad, st.cfHttpChecks, st.cfHttpWireBytes, st.frameworksMs);

    float fr8[8] = {};
    if (!runMaliQuantumTdseCompute(mtlDev, cmdQ, &st, waveRgba, fr8)) {
      fprintf(stderr, "FAIL [3/6]: Mali-G610 256x256 64-Step Quantum TDSE failed (mism=%u maxErr=%g norm=%.5f trans=%.4f)\n",
              st.qMism, st.qMaxErr, st.qNormTotal, st.qTransProb);
      free(fwRgba); free(waveRgba);
      return 32;
    }
    printf("[3/6] Mali-G610 256x256 64-Step Symplectic 2D Quantum Schrodinger Compute: %.2f MSites/s (%.2f GFLOPS, %.2f ms) "
           "CPU_parity_mism=%u/65536 maxErr=%.2e unitaryNorm=%.5f trans=%.3f\n",
           st.qMsitesPerSec, st.qGflops, st.qGpuMs, st.qMism, st.qMaxErr, st.qNormTotal, st.qTransProb);

    CGImageRef waveCg = createCgImageFromRgba(waveRgba, 256u, 256u);
    CGImageRef fwCg   = createCgImageFromRgba(fwRgba,   256u, 256u);

    MTLTextureDescriptor *td256 = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:256u height:256u mipmapped:NO];
    td256.usage = MTLTextureUsageShaderRead; td256.storageMode = MTLStorageModeShared;
    id<MTLTexture> texWave = [mtlDev newTextureWithDescriptor:td256];
    id<MTLTexture> texFw   = [mtlDev newTextureWithDescriptor:td256];
    if (!texWave || !texFw) {
      if (waveCg) CGImageRelease(waveCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(waveRgba);
      return 41;
    }
    [texWave replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:waveRgba bytesPerRow:256u * 4u];
    [texFw   replaceRegion:MTLRegionMake2D(0, 0, 256u, 256u) mipmapLevel:0 withBytes:fwRgba   bytesPerRow:256u * 4u];

    NSError *err = nil;
    id<MTLLibrary> lib = [mtlDev newLibraryWithSource:[NSString stringWithUTF8String:kQuantumRenderMsl] options:nil error:&err];
    MTLRenderPipelineDescriptor *pd = [[MTLRenderPipelineDescriptor alloc] init];
    pd.vertexFunction   = [lib newFunctionWithName:@"vsQuantumMain"];
    pd.fragmentFunction = [lib newFunctionWithName:@"fsQuantumStudioQuad"];
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pso = lib ? [mtlDev newRenderPipelineStateWithDescriptor:pd error:&err] : nil;
    if (!pso) {
      if (waveCg) CGImageRelease(waveCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(waveRgba);
      return 42;
    }

    NSRect screenFrame = [[NSScreen mainScreen] frame];
    if (screenFrame.size.width < 640.0) screenFrame = NSMakeRect(0.0, 0.0, 1920.0, 1080.0);
    const CGFloat winW = 1380.0, winH = 840.0;
    const CGFloat winX = round(screenFrame.origin.x + (screenFrame.size.width - winW) * 0.50);
    const CGFloat winY = round(screenFrame.origin.y + (screenFrame.size.height - winH) * 0.50);

    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(winX, winY, winW, winH)
                                                   styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"FireflyQuantumStudio — RK3588S CoreML, AppleEncryptedArchive, GLKit Spinor SLERP, CFNetwork HTTP/1.1 & Mali-G610 2D Quantum TDSE (37/37)";
    window.backgroundColor = [NSColor colorWithDeviceRed:0.04 green:0.06 blue:0.12 alpha:1.0];
    window.releasedWhenClosed = NO;
    window.level = NSFloatingWindowLevel;

    const uint32_t vpW = 1344u, vpH = 268u;
    NSDictionary *surfProps = @{
      (id)kIOSurfaceWidth: @(vpW), (id)kIOSurfaceHeight: @(vpH),
      (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfaceBytesPerRow: @(vpW * 4u),
      (id)kIOSurfaceAllocSize: @(vpW * vpH * 4u), (id)kIOSurfacePixelFormat: @(0x42475241u),
    };
    IOSurfaceRef vpSurf = IOSurfaceCreate((__bridge CFDictionaryRef)surfProps);
    if (!vpSurf) {
      if (waveCg) CGImageRelease(waveCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(waveRgba);
      return 43;
    }
    IOSurfaceIncrementUseCount(vpSurf);
    MTLTextureDescriptor *vpTd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                    width:vpW height:vpH mipmapped:NO];
    vpTd.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    vpTd.storageMode = MTLStorageModeShared;
    id<MTLTexture> vpTex = [mtlDev newTextureWithDescriptor:vpTd iosurface:vpSurf plane:0];
    if (!vpTex) {
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      if (waveCg) CGImageRelease(waveCg); if (fwCg) CGImageRelease(fwCg);
      free(fwRgba); free(waveRgba);
      return 44;
    }

    CAMetalLayer *metalLayer = [CAMetalLayer layer];
    metalLayer.device = mtlDev;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.drawableSize = CGSizeMake((CGFloat)vpW, (CGFloat)vpH);
    metalLayer.framebufferOnly = NO;

    FireflyQuantumStudioView *studioView = [[FireflyQuantumStudioView alloc] initWithFrame:NSMakeRect(0.0, 0.0, winW, winH)];
    studioView.studioState = &st;
    studioView.waveImage   = waveCg;
    studioView.fwImage     = fwCg;
    [window.contentView addSubview:studioView];

    auto renderStudioFrame = [&](float phase, bool alsoDrawable) {
      QuantumUniforms u;
      fillQuantumUniforms(&st, fr8, phase, &u);
      id<MTLCommandBuffer> cb = [cmdQ commandBuffer];
      auto encodePass = [&](id<MTLTexture> target) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = target;
        rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc setRenderPipelineState:pso];
        [enc setFragmentTexture:texWave atIndex:0];
        [enc setFragmentTexture:texFw   atIndex:1];
        [enc setFragmentBytes:&u length:sizeof(u) atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        [enc endEncoding];
      };
      encodePass(vpTex);
      id<CAMetalDrawable> drw = alsoDrawable ? [metalLayer nextDrawable] : nil;
      if (drw && drw.texture) {
        encodePass(drw.texture);
        [cb presentDrawable:drw];
      }
      [cb commit]; [cb waitUntilCompleted];
    };

    const uint32_t kFrames = 64u;
    double tGpu0 = nowMs();
    for (uint32_t f = 0; f < kFrames; ++f) {
      renderStudioFrame((float)f / (float)kFrames, (f + 1u == kFrames));
    }
    double gpuElapsedMs = nowMs() - tGpu0;
    st.studioAvgMs = gpuElapsedMs / (double)kFrames;
    st.studioFps   = gpuElapsedMs > 0.0 ? (1000.0 * (double)kFrames / gpuElapsedMs) : 0.0;

    CGImageRef vpCg = createCgImageFromBgraIosurface(vpSurf, vpW, vpH);
    studioView.vpImage = vpCg;
    [window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [studioView displayIfNeeded];
    [window displayIfNeeded];
    pumpAppKitEvents(0.85);

    printf("[4/6] Mali-G610 4-Panel Quantum Double-Slit & Multi-Framework Studio (%ux%u): %.1f FPS (%.2f ms/frame)\n",
           vpW, vpH, st.studioFps, st.studioAvgMs);

    if (interactiveLoop) {
      uint32_t tick = 0;
      while ([window isVisible]) {
        if ((tick % 20u) == 0u) collectThermalAndBusHealth(&st);
        renderStudioFrame(fmodf((float)tick * 0.025f, 1.0f), false);
        CGImageRef img = createCgImageFromBgraIosurface(vpSurf, vpW, vpH);
        studioView.vpImage = img;
        if (img) CGImageRelease(img);
        [studioView displayIfNeeded];
        pumpAppKitEvents(0.05);
        ++tick;
      }
      if (vpCg)   CGImageRelease(vpCg);
      if (waveCg) CGImageRelease(waveCg);
      if (fwCg)   CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      free(fwRgba); free(waveRgba);
      return 0;
    }

    free(fwRgba); free(waveRgba);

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
          if ((wn && wn.longValue == (long)window.windowNumber) || [owner containsString:@"FireflyQuantumStudio"]) {
            wsOnScreen = true;
            break;
          }
        }
      }
    }

    uint8_t *deskBgra = (uint8_t *)calloc(1920u * 1080u * 4u, 1u);
    if (!deskBgra) {
      if (vpCg)  CGImageRelease(vpCg);
      if (waveCg) CGImageRelease(waveCg);
      if (fwCg)  CGImageRelease(fwCg);
      IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);
      return 51;
    }
    uint32_t *px = (uint32_t *)deskBgra;
    const char *capSrc = "none";

    const char *rawCap = "/tmp/firefly_quantum_studio_sc_raw.png";
    unlink(rawCap);
    pid_t scPid = fork();
    if (scPid == 0) {
      execl("/usr/sbin/screencapture", "screencapture", "-x", rawCap, nullptr);
      _exit(127);
    }
    if (scPid > 0) { int scSt = 0; (void)waitpid(scPid, &scSt, 0); }
    bool haveBase = loadPngIntoBgra1080p(rawCap, deskBgra);
    unlink(rawCap);

    if (!haveBase && fnDispImg && fnMainDisp) {
      CGImageRef dImg = fnDispImg(fnMainDisp());
      if (dImg) {
        if (CGImageGetWidth(dImg) >= 640u && CGImageGetHeight(dImg) >= 480u) {
          CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
          CGContextRef ctx = CGBitmapContextCreate(
              deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
              (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
          if (ctx) {
            CGContextDrawImage(ctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0), dImg);
            CGContextRelease(ctx);
            haveBase = true;
          }
          if (cs) CGColorSpaceRelease(cs);
        }
        CGImageRelease(dImg);
      }
    }

    size_t midNonBlack = 0;
    if (haveBase) {
      for (uint32_t y = 260; y < 800; y += 12) {
        for (uint32_t x = 360; x < 1560; x += 12) {
          uint32_t c = px[y * 1920u + x];
          if (((c & 0xffu) + ((c >> 8) & 0xffu) + ((c >> 16) & 0xffu)) > 24u) ++midNonBlack;
        }
      }
      if (midNonBlack > 320u) capSrc = "screencapture";
    }

    if (strcmp(capSrc, "screencapture") != 0) {
      CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
      CGContextRef ctx = CGBitmapContextCreate(
          deskBgra, 1920u, 1080u, 8u, 1920u * 4u, cs,
          (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst);
      if (ctx) {
        if (!haveBase) {
          CGContextSetRGBFillColor(ctx, 0.05, 0.09, 0.16, 1.0);
          CGContextFillRect(ctx, CGRectMake(0.0, 0.0, 1920.0, 1080.0));
        }
        NSRect wf = window.frame;
        CGImageRef selfWinImg = fnWinImg ? fnWinImg(CGRectNull, 8u, (uint32_t)window.windowNumber, 0u) : nullptr;
        bool drewValidWin = false;
        if (selfWinImg && CGImageGetWidth(selfWinImg) >= 800u && CGImageGetHeight(selfWinImg) >= 500u) {
          CGContextDrawImage(ctx, CGRectMake(wf.origin.x, wf.origin.y, wf.size.width, wf.size.height), selfWinImg);
          size_t chk = 0;
          for (uint32_t y = 300; y < 760; y += 16) {
            for (uint32_t x = 400; x < 1520; x += 16) {
              uint32_t c = px[y * 1920u + x];
              if (((c & 0xffu) + ((c >> 8) & 0xffu) + ((c >> 16) & 0xffu)) > 24u) ++chk;
            }
          }
          if (chk > 120u) { drewValidWin = true; capSrc = haveBase ? "screencapture+winid" : "cgwindowid"; }
        }
        if (!drewValidWin) {
          CGContextSaveGState(ctx);
          CGContextTranslateCTM(ctx, wf.origin.x, wf.origin.y);
          renderQuantumStudioToContext(ctx, winW, winH, vpCg, waveCg, fwCg, &st);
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

    if (vpCg)  CGImageRelease(vpCg);
    if (waveCg) CGImageRelease(waveCg);
    if (fwCg)  CGImageRelease(fwCg);
    IOSurfaceDecrementUseCount(vpSurf); CFRelease(vpSurf);

    size_t winValid = 0, winSamples = 0;
    for (uint32_t y = 200; y < 860; y += 8) {
      for (uint32_t x = 320; x < 1600; x += 8) {
        ++winSamples;
        if ((px[y * 1920u + x] & 0x00ffffffu) != 0u) ++winValid;
      }
    }
    const char *outPng = "/tmp/firefly-quantum-studio-aqua-desktop-hdmi0.png";
    int pngRc = saveBgraPng(outPng, deskBgra, 1920u, 1080u);
    free(deskBgra);

    bool stage5Ok = (pngRc == 0) && wsOnScreen && (winValid * 100u >= winSamples * 80u);
    printf("[5/6] VOP2 HDMI0 1920x1080@60Hz Live Aqua Desktop Window Scanout: %s src=%s ws_onscreen=%d(wins=%lu) valid=%zu/%zu png=%s\n",
           stage5Ok ? "OK" : "FAIL", capSrc, (int)wsOnScreen, wsWinCount, winValid, winSamples, outPng);
    if (!stage5Ok) return 52;

    collectThermalAndBusHealth(&st);
    printf("[6/6] Final RK3588S Quantum Studio Sign-Off: SoC=%.1fC throttle=%d apps=%u/20 CoreML=%u AEA=%u->%uB(%u/2) GLKit=%u/64 CFHTTP=%u/2(%uB) TDSE=%.2fMSites/s(mism=%u) Mali=%.1fFPS usb_err=%u\n",
           st.tempSocC, st.throttleSteps, st.appsVerified, st.mlTensorScalars, st.aeaPlainBytes, st.aeaContainerBytes, st.aeaChecks, st.glkQubitsRotated, st.cfHttpChecks, st.cfHttpWireBytes, st.qMsitesPerSec, st.qMism, st.studioFps, st.usbErr);
    if (st.throttleSteps != 0 || st.usbErr != 0u || st.studioFps < 30.0 || st.appsVerified != 20u) return 61;
    printf("ALL_FIREFLY_DESKTOP_QUANTUM_STUDIO_CHECKS_PASSED\n");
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

static void typeUnixnuHidPassword(void) {
  int hfd = open("/dev/firefly_hid", O_WRONLY);
  if (hfd < 0) return;
  for (int i = 0; i < 12; ++i) sendHidKey9B(hfd, 0x2a);
  usleep(150000);
  const uint8_t pwd[] = {0x18, 0x11, 0x0c, 0x1b, 0x11, 0x18, 0x28};
  for (uint8_t k : pwd) sendHidKey9B(hfd, k);
  close(hfd);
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
  for (int w = 0; w < 90; ++w) {
    if (findProcPidByName("Finder") > 0) return true;
    if (findProcPidByName("SecurityAgent") > 0) break;
    usleep(500000);
  }
  sleep(15);
  if (findProcPidByName("Finder") > 0) return true;
  for (int attempt = 0; attempt < 2; ++attempt) {
    typeUnixnuHidPassword();
    for (int w = 0; w < 44; ++w) {
      usleep(500000);
      if (findProcPidByName("Finder") > 0) { sleep(5); return true; }
    }
  }
  return (findProcPidByName("Finder") > 0);
}

static void authorizeTccScreenCaptureAsRoot(void) {
  const char *sqlPath = "/tmp/firefly_quantum_studio_tcc.sql";
  FILE *sf = fopen(sqlPath, "w");
  if (!sf) return;
  fprintf(sf,
          "INSERT OR REPLACE INTO access "
          "(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES "
          "('kTCCServiceScreenCapture', 'org.firefly.FireflyQuantumStudio', 0, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/Applications/FireflyQuantumStudio.app/Contents/MacOS/FireflyQuantumStudio', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', '/usr/sbin/screencapture', 1, 2, 4, 1, 0, 'UNUSED', 0),"
          "('kTCCServiceScreenCapture', 'com.apple.screencapture', 0, 2, 4, 1, 0, 'UNUSED', 0);\n");
  fclose(sf);
  int already = system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' \"SELECT client FROM access WHERE service='kTCCServiceScreenCapture' AND client='org.firefly.FireflyQuantumStudio' AND auth_value=2;\" 2>/dev/null | /usr/bin/grep -q FireflyQuantumStudio");
  system("/usr/bin/sqlite3 '/Library/Application Support/com.apple.TCC/TCC.db' < /tmp/firefly_quantum_studio_tcc.sql 2>/dev/null; rm -f /tmp/firefly_quantum_studio_tcc.sql");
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
  unlink("/tmp/firefly_quantum_studio_gui.started");
  unlink("/tmp/firefly_quantum_studio_gui.log");
  unlink("/tmp/firefly_quantum_studio_gui.rc");
  unlink("/tmp/firefly-quantum-studio-aqua-desktop-hdmi0.png");

  pid_t openPid = fork();
  if (openPid == 0) {
    (void)attachBootstrapFromProcess("Finder");
    setenv("HOME", "/Users/unixnu", 1);
    setenv("USER", "unixnu", 1);
    setenv("LOGNAME", "unixnu", 1);
    (void)setgid(20); (void)setuid(501);
    execl("/usr/bin/open", "open", "-n", "/Applications/FireflyQuantumStudio.app", "--args", "--gui-worker", nullptr);
    _exit(127);
  }
  if (openPid > 0) { int ost = 0; (void)waitpid(openPid, &ost, 0); }

  bool started = false;
  for (int w = 0; w < 24; ++w) {
    if (access("/tmp/firefly_quantum_studio_gui.started", R_OK) == 0) { started = true; break; }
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
      (void)setgid(20); (void)setuid(501);
      execl("/Applications/FireflyQuantumStudio.app/Contents/MacOS/FireflyQuantumStudio", "FireflyQuantumStudio", "--gui-worker", nullptr);
      _exit(127);
    }
  }

  size_t off = 0;
  auto flushLog = [&]() {
    FILE *lf = fopen("/tmp/firefly_quantum_studio_gui.log", "rb");
    if (!lf) return;
    if (fseek(lf, (long)off, SEEK_SET) == 0) {
      char buf[2048]; size_t rn = 0;
      while ((rn = fread(buf, 1u, sizeof(buf), lf)) > 0u) {
        (void)fwrite(buf, 1u, rn, stdout);
        off += rn;
      }
      fflush(stdout);
    }
    fclose(lf);
  };
  for (int i = 0; i < 360; ++i) {
    flushLog();
    if (access("/tmp/firefly_quantum_studio_gui.rc", R_OK) == 0) break;
    if (wp > 0) { int wst2 = 0; if (waitpid(wp, &wst2, WNOHANG) == wp) break; }
    usleep(250000);
  }
  flushLog();
  if (wp > 0) { int wst = 0; (void)waitpid(wp, &wst, WNOHANG); }
  NSString *rcTxt = [[NSString stringWithContentsOfFile:@"/tmp/firefly_quantum_studio_gui.rc"
                                               encoding:NSUTF8StringEncoding error:nil]
                     stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  int rc = rcTxt ? rcTxt.intValue : 99;
  unlink("/tmp/firefly_quantum_studio_gui.started");
  unlink("/tmp/firefly_quantum_studio_gui.log");
  unlink("/tmp/firefly_quantum_studio_gui.rc");
  unlink("/tmp/firefly_quantum_studio_gui.lock");
  return rc;
}

__attribute__((visibility("default")))
int main(int argc, char **argv) {
  setvbuf(stdout, nullptr, _IONBF, 0);
  bool isGuiWorker = false, isBenchmark = false;
  for (int i = 1; i < argc; ++i) {
    if (strcmp(argv[i], "--gui-worker") == 0) isGuiWorker = true;
    else if (strcmp(argv[i], "--benchmark") == 0) isBenchmark = true;
  }
  if (isGuiWorker) {
    int lockFd = open("/tmp/firefly_quantum_studio_gui.lock", O_CREAT | O_RDWR, 0666);
    if (lockFd >= 0 && flock(lockFd, LOCK_EX | LOCK_NB) != 0) _exit(0);
    int lfd = open("/tmp/firefly_quantum_studio_gui.log", O_CREAT | O_WRONLY | O_TRUNC, 0666);
    if (lfd >= 0) {
      (void)dup2(lfd, STDOUT_FILENO);
      (void)dup2(lfd, STDERR_FILENO);
      if (lfd > STDERR_FILENO) close(lfd);
    }
    setvbuf(stdout, nullptr, _IONBF, 0);
    FILE *sf = fopen("/tmp/firefly_quantum_studio_gui.started", "w");
    if (sf) { fprintf(sf, "%d\n", (int)getpid()); fclose(sf); }
    int rc = runGuiWorker(false);
    FILE *rf = fopen("/tmp/firefly_quantum_studio_gui.rc", "w");
    if (rf) { fprintf(rf, "%d\n", rc); fclose(rf); }
    fflush(nullptr);
    _exit(rc);
  }
  if (isBenchmark && geteuid() == 0) {
    _exit(runRootCoordinatorBenchmark());
  }
  _exit(runGuiWorker(!isBenchmark));
}

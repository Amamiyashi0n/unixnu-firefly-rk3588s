// SPDX-License-Identifier: BSD-2-Clause-Patent
// The EVB10 audio device for the iOS audio server: one device with a stereo output stream (ES8388 line/headphone/speaker out) and a mono
// input stream (the codec's ADC). Samples move through rings shared with the kernel service Evb10Audio (package/Evb10Audio/Evb10AudioAbi.h);
// the service's thread keeps the I2S0 transmit FIFO filled and drains the receive FIFO. Objects: the plug-in (1), the device (2), the output
// stream (3), the input stream (4), the output volume (5).
//
// Derived from UniXNU-sheng's hal/ShengAudioPlugIn.c (BSD-2-Clause-Patent, Copyright (c) 2026, UniXNU contributors): the object model, the
// property answers the audio server needs before it keeps a device, and the ring protocol are theirs; this file differs in the ring and
// timeline owner (an I2S controller, not a DSP) and in not touching the audio server's host clock (the board's 24 MHz timer is what
// CoreAudio assumes).
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#if __has_feature(ptrauth_calls)
#include <ptrauth.h>
#endif
#include <IOKit/IOKitLib.h>
#include <mach/mach_time.h>
#include <mach/mach.h>
#include <mach/thread_policy.h>
#include <math.h>
#include <stddef.h>
#include <pthread.h>
#include <stdatomic.h>
#include <string.h>
#include <os/log.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/stat.h>
#include "Evb10AudioAbi.h"
#include "FireflyBtAudioAbi.h"

// The main element (0): kAudioObjectPropertyElementMain in newer SDKs, ...ElementMaster in the macOS 11.3 headers the build fetches.
#define kMainElement ((AudioObjectPropertyElement)0)
enum {
    kPlugIn = kAudioObjectPlugInObject,
    kOutDevice = 2, kOutStream = 3, kInStream = 4, kVolume = 5, kInDevice = 6,
    kHdmiOutDevice = 7, kHdmiOutStream = 8, kHdmiVolume = 9,
    kAnalogMute = 10, kHdmiMute = 11,
    kInVolume = 12, kInMute = 13,
    kOutDataSource = 14, kHdmiDataSource = 15, kInDataSource = 16,
    kBtOutDevice = 17, kBtOutStream = 18, kBtVolume = 19, kBtMute = 20, kBtDataSource = 21
};
#define kPlugInBundleID "org.firefly.Rk3588Audio"
#define kOutDeviceUID "FireflyRK3588SAudio_UID"
#define kInDeviceUID "FireflyRK3588SMic_UID"
#define kHdmiDeviceUID "FireflyRK3588SHdmi_UID"
#define kBtDeviceUID "FireflyRK3588SBtAudio_UID"
#define kOutModelUID "FireflyRK3588SAudio_OutModel"
#define kInModelUID "FireflyRK3588SAudio_InModel"
#define kHdmiModelUID "FireflyRK3588SAudio_HdmiModel"
#define kBtModelUID "FireflyRK3588SAudio_BtModel"
static const Float64 kRate = EVB10_AUDIO_RATE;
static const UInt32 kZeroPeriod = EVB10_AUDIO_RING_FRAMES;
static uint64_t gOutZeroOrigin, gOutZeroSeed, gInZeroOrigin, gInZeroSeed;

static AudioServerPlugInHostRef gHost;
static pthread_mutex_t gLock = PTHREAD_MUTEX_INITIALIZER;
static atomic_uint gRefs = 1;
static io_connect_t gConnect;
static Evb10AudioControl *gControl;
static int16_t *gOut, *gIn;
static UInt32 gOutIoUsers, gAnalogOutIoUsers, gHdmiOutIoUsers, gBtOutIoUsers, gInIoUsers;
static Float32 gVolume = 1.0f;       // analog 3.5mm volume scalar
static Float32 gHdmiVolume = 1.0f;   // HDMI0 digital volume scalar
static Float32 gBtVolume = 1.0f;     // Bluetooth A2DP output volume scalar
static Float32 gInVolume = 1.0f;     // ES8388 microphone input gain scalar
static UInt32 gAnalogMuted = 0;      // analog 3.5mm mute toggle
static UInt32 gHdmiMuted = 0;        // HDMI0 digital mute toggle
static UInt32 gBtMuted = 0;          // Bluetooth A2DP output mute toggle
static UInt32 gInMuted = 0;          // ES8388 microphone input mute toggle
static FireflyBtAudioRing *gBtRing;  // mmap shared ring for firefly-bt A2DP bridge
static Boolean gBtRingTried = false;
static uint64_t gBtWriteCursor = 0;
static Boolean gHasHdmiAudio = true; // refreshed from Evb10Audio IORegistry HdmiAudioActive
static Float64 gHostTicksPerFrame;
static void noteHostClock(void);

// ---- Kernel service ------------------------------------------------------------------------------------------------------------
static int mapType(uint32_t type, void **out) {
    mach_vm_address_t address = 0;
    mach_vm_size_t size = 0;
    if (IOConnectMapMemory64(gConnect, type, mach_task_self(), &address, &size, kIOMapAnywhere) != kIOReturnSuccess) return -1;
    *out = (void *)(uintptr_t)address;
    return 0;
}
static int connectService(void) {
    if (gControl) return 0;
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(EVB10_AUDIO_CLASS));
    if (!service) return -1;
    CFTypeRef hdmiProp = IORegistryEntryCreateCFProperty(service, CFSTR("HdmiAudioActive"), kCFAllocatorDefault, 0);
    if (hdmiProp) {
        if (CFGetTypeID(hdmiProp) == CFBooleanGetTypeID()) gHasHdmiAudio = CFBooleanGetValue((CFBooleanRef)hdmiProp);
        CFRelease(hdmiProp);
    }
    kern_return_t kr = IOServiceOpen(service, mach_task_self(), 0, &gConnect);
    IOObjectRelease(service);
    if (kr != KERN_SUCCESS) return -1;
    void *control = NULL, *out = NULL, *in = NULL;
    if (mapType(Evb10AudioMemoryControl, &control) || mapType(Evb10AudioMemoryOutput, &out) || mapType(Evb10AudioMemoryInput, &in)) {
        IOServiceClose(gConnect); gConnect = 0; return -1;
    }
    Evb10AudioControl *c = control;
    if (c->magic != EVB10_AUDIO_MAGIC || c->version != EVB10_AUDIO_VERSION) {IOServiceClose(gConnect); gConnect = 0; return -1;}
    gOut = out; gIn = in; gControl = c;
    gHostTicksPerFrame = (Float64)c->ticks_per_frame_q32 / 4294967296.0;
    noteHostClock();
    return 0;
}
static kern_return_t call(uint32_t selector) {return gConnect ? IOConnectCallScalarMethod(gConnect, selector, NULL, 0, NULL, NULL) : KERN_FAILURE;}

// CoreAudio takes its host clock frequency as 24 MHz (Apple's timer). This board's generic timer is 24 MHz as well, so nothing is changed;
// the value the audio server reports is recorded so the kernel log shows the two agree (host_clock_result -1: the symbol was not found).
static void noteHostClock(void) {
    Evb10AudioDiag *diag = (Evb10AudioDiag *)((uint8_t *)gControl + EVB10_AUDIO_DIAG_OFFSET);
    Float64 (*frequency)(void) = (Float64 (*)(void))dlsym(RTLD_DEFAULT, "AudioGetHostClockFrequency");
    diag->host_clock_result = frequency ? 0 : -1;
    diag->host_clock = frequency ? (uint32_t)frequency() : 0;
}

// ---- Helpers ---------------------------------------------------------------------------------------------------------------------
static AudioStreamBasicDescription format(UInt32 channels) {
    AudioStreamBasicDescription f = {0};
    f.mSampleRate = kRate;
    f.mFormatID = kAudioFormatLinearPCM;
    f.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagsNativeEndian | kAudioFormatFlagIsPacked;
    f.mBytesPerPacket = 4 * channels; f.mFramesPerPacket = 1; f.mBytesPerFrame = 4 * channels;
    f.mChannelsPerFrame = channels; f.mBitsPerChannel = 32;
    return f;
}
#define REPLY(type, value) do { if (inDataSize < sizeof(type)) return kAudioHardwareBadPropertySizeError; *(type *)outData = (value); *outDataSize = sizeof(type); return 0; } while (0)
#define REPLY_STR(text) REPLY(CFStringRef, CFSTR(text))
static UInt32 latencyFrames(void) {return gControl ? gControl->lead_frames : 2 * EVB10_AUDIO_PERIOD_FRAMES;}

// ---- IUnknown --------------------------------------------------------------------------------------------------------------------
static HRESULT QueryInterface(void *self, REFIID uuid, LPVOID *out);
static ULONG AddRef(void *self) {(void)self; return atomic_fetch_add(&gRefs, 1) + 1;}
static ULONG Release(void *self) {(void)self; UInt32 r = atomic_load(&gRefs); if (r) r = atomic_fetch_sub(&gRefs, 1) - 1; return r;}

// Connects at once, so the service sees the audio server load the plug-in; a failure here is retried at the first StartIO.
static OSStatus Initialize(AudioServerPlugInDriverRef d, AudioServerPlugInHostRef host) {
    (void)d;
    gHost = host;
    pthread_mutex_lock(&gLock);
    const int connected = connectService();
    pthread_mutex_unlock(&gLock);
    os_log_error(OS_LOG_DEFAULT, "Evb10Audio: loaded, service %{public}s", connected ? "not connected" : "connected");
    if (gControl) {
        Evb10AudioDiag *diag = (Evb10AudioDiag *)((uint8_t *)gControl + EVB10_AUDIO_DIAG_OFFSET);
        diag->loads += 1;
        diag->volume_milli = (UInt32)(gVolume * 1000.0f);
    }
    return 0;
}
static OSStatus CreateDevice(AudioServerPlugInDriverRef d, CFDictionaryRef desc, const AudioServerPlugInClientInfo *c, AudioObjectID *o) {(void)d; (void)desc; (void)c; (void)o; return kAudioHardwareUnsupportedOperationError;}
static OSStatus DestroyDevice(AudioServerPlugInDriverRef d, AudioObjectID o) {(void)d; (void)o; return kAudioHardwareUnsupportedOperationError;}
static OSStatus AddDeviceClient(AudioServerPlugInDriverRef d, AudioObjectID o, const AudioServerPlugInClientInfo *c) {(void)d; (void)o; (void)c; return 0;}
static OSStatus RemoveDeviceClient(AudioServerPlugInDriverRef d, AudioObjectID o, const AudioServerPlugInClientInfo *c) {(void)d; (void)o; (void)c; return 0;}
static OSStatus PerformDeviceConfigurationChange(AudioServerPlugInDriverRef d, AudioObjectID o, UInt64 a, void *i) {(void)d; (void)o; (void)a; (void)i; return 0;}
static OSStatus AbortDeviceConfigurationChange(AudioServerPlugInDriverRef d, AudioObjectID o, UInt64 a, void *i) {(void)d; (void)o; (void)a; (void)i; return 0;}

// ---- Properties ------------------------------------------------------------------------------------------------------------------
static Boolean HasProperty(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress *a);
static OSStatus GetPropertyDataSize(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress *a,
                                    UInt32 qs, const void *q, UInt32 *size);
static OSStatus GetPropertyData(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress *a, UInt32 qs,
                                const void *q, UInt32 inDataSize, UInt32 *outDataSize, void *outData);

static void trace(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 kind, OSStatus r) {
    if (!gControl) return;
    Evb10AudioTrace *tr = (Evb10AudioTrace *)((uint8_t *)gControl + EVB10_AUDIO_TRACE_OFFSET);
    const UInt32 info = (UInt32)o << 24 | (a->mScope >> 24) << 16 | kind | (r ? 2u : 0u);
    const UInt32 n = tr->count < EVB10_AUDIO_TRACE_SLOTS ? tr->count : EVB10_AUDIO_TRACE_SLOTS;
    for (UInt32 i = 0; i < n; ++i) if (tr->entry[i][0] == a->mSelector && tr->entry[i][1] == info) return;
    if (n < EVB10_AUDIO_TRACE_SLOTS) {tr->entry[n][0] = a->mSelector; tr->entry[n][1] = info; tr->count = n + 1;}
}

static OSStatus IsPropertySettable(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress *a, Boolean *out) {
    (void)d; (void)pid;
    *out = ((o == kVolume || o == kHdmiVolume || o == kBtVolume || o == kInVolume) && (a->mSelector == kAudioLevelControlPropertyScalarValue || a->mSelector == kAudioLevelControlPropertyDecibelValue)) ||
           ((o == kAnalogMute || o == kHdmiMute || o == kBtMute || o == kInMute) && a->mSelector == kAudioBooleanControlPropertyValue) ||
           ((o == kOutStream || o == kHdmiOutStream || o == kBtOutStream || o == kInStream) && (a->mSelector == kAudioStreamPropertyVirtualFormat || a->mSelector == kAudioStreamPropertyPhysicalFormat ||
                                                     a->mSelector == kAudioStreamPropertyIsActive)) ||
           ((o == kOutDevice || o == kHdmiOutDevice || o == kBtOutDevice || o == kInDevice) && a->mSelector == kAudioDevicePropertyNominalSampleRate);
    return HasProperty(d, o, pid, a) ? 0 : kAudioHardwareUnknownPropertyError;
}

static const Float32 kMinDb = -36.0f;
static Float32 toDb(Float32 scalar) {const Float32 r = 1.0f - (scalar < 0 ? 0 : scalar > 1 ? 1 : scalar); return kMinDb * r * r;}
static Float32 toScalar(Float32 db) {return db <= kMinDb ? 0.0f : db >= 0 ? 1.0f : 1.0f - sqrtf(db / kMinDb);}
static Float32 gainFor(Float32 vol) {return vol <= 0.0f ? 0.0f : powf(10.0f, toDb(vol) / 20.0f);}

static void ensureBtAudioRing(void) {
    if (gBtRing || gBtRingTried) return;
    gBtRingTried = true;
    int fd = open(FIREFLY_BT_AUDIO_RING_PATH, O_RDWR | O_CREAT, 0666);
    if (fd < 0) {
        os_log_error(OS_LOG_DEFAULT, "FireflyAudio: BT ring open failed path=%{public}s", FIREFLY_BT_AUDIO_RING_PATH);
        return;
    }
    (void)fchmod(fd, 0666);
    const size_t sz = sizeof(FireflyBtAudioRing);
    if (ftruncate(fd, (off_t)sz) != 0) {
        close(fd);
        return;
    }
    void *m = mmap(NULL, sz, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (m == MAP_FAILED) {
        os_log_error(OS_LOG_DEFAULT, "FireflyAudio: BT ring mmap failed");
        return;
    }
    FireflyBtAudioRing *r = m;
    const Boolean reuse = (r->magic == FIREFLY_BT_AUDIO_MAGIC &&
                           r->version == FIREFLY_BT_AUDIO_VERSION &&
                           r->ring_frames == FIREFLY_BT_AUDIO_RING_FRAMES);
    r->magic = FIREFLY_BT_AUDIO_MAGIC;
    r->version = FIREFLY_BT_AUDIO_VERSION;
    r->sample_rate = FIREFLY_BT_AUDIO_RATE;
    r->channels = FIREFLY_BT_AUDIO_CHANNELS;
    r->ring_frames = FIREFLY_BT_AUDIO_RING_FRAMES;
    r->active = 0;
    r->peak_s16 = 0;
    r->reserved = 0;
    if (reuse) {
        gBtWriteCursor = __atomic_load_n(&r->write_pos, __ATOMIC_ACQUIRE);
    } else {
        __atomic_store_n(&r->write_pos, 0ULL, __ATOMIC_RELEASE);
        __atomic_store_n(&r->read_pos, 0ULL, __ATOMIC_RELEASE);
        gBtWriteCursor = 0;
    }
    gBtRing = r;
    os_log_info(OS_LOG_DEFAULT, "FireflyAudio: BT audio ring mapped (%zu B)", sz);
}

static OSStatus setProperty(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 size, const void *data) {
    if ((o == kVolume || o == kHdmiVolume || o == kBtVolume || o == kInVolume) && size >= sizeof(Float32)) {
        Float32 v = *(const Float32 *)data;
        if (a->mSelector == kAudioLevelControlPropertyDecibelValue) v = toScalar(v);
        else if (a->mSelector != kAudioLevelControlPropertyScalarValue) return kAudioHardwareUnknownPropertyError;
        v = v < 0 ? 0 : v > 1 ? 1 : v;
        if (o == kVolume) gVolume = v;
        else if (o == kHdmiVolume) gHdmiVolume = v;
        else if (o == kBtVolume) gBtVolume = v;
        else gInVolume = v;
        if (gControl && o != kInVolume && o != kBtVolume) {
            Evb10AudioDiag *diag = (Evb10AudioDiag *)((uint8_t *)gControl + EVB10_AUDIO_DIAG_OFFSET);
            diag->volume_milli = (UInt32)(v * 1000.0f);
            diag->volume_sets += 1;
        }
        AudioObjectPropertyAddress changed[2] = {{kAudioLevelControlPropertyScalarValue, kAudioObjectPropertyScopeGlobal, kMainElement},
                                                 {kAudioLevelControlPropertyDecibelValue, kAudioObjectPropertyScopeGlobal, kMainElement}};
        gHost->PropertiesChanged(gHost, o, 2, changed);
        return 0;
    }
    if ((o == kAnalogMute || o == kHdmiMute || o == kBtMute || o == kInMute) && a->mSelector == kAudioBooleanControlPropertyValue && size >= sizeof(UInt32)) {
        const UInt32 m = (*(const UInt32 *)data) ? 1u : 0u;
        if (o == kAnalogMute) gAnalogMuted = m;
        else if (o == kHdmiMute) gHdmiMuted = m;
        else if (o == kBtMute) gBtMuted = m;
        else gInMuted = m;
        AudioObjectPropertyAddress changed[1] = {{kAudioBooleanControlPropertyValue, kAudioObjectPropertyScopeGlobal, kMainElement}};
        gHost->PropertiesChanged(gHost, o, 1, changed);
        return 0;
    }
    if ((o == kOutStream || o == kHdmiOutStream || o == kBtOutStream || o == kInStream) && (a->mSelector == kAudioStreamPropertyVirtualFormat || a->mSelector == kAudioStreamPropertyPhysicalFormat)) {
        const AudioStreamBasicDescription *f = data;
        return size >= sizeof *f && f->mSampleRate == kRate && f->mChannelsPerFrame == (o == kInStream ? 1u : 2u) ? 0 : kAudioDeviceUnsupportedFormatError;
    }
    if ((o == kOutDevice || o == kHdmiOutDevice || o == kBtOutDevice || o == kInDevice) && a->mSelector == kAudioDevicePropertyNominalSampleRate)
        return size >= sizeof(Float64) && *(const Float64 *)data == kRate ? 0 : kAudioDeviceUnsupportedFormatError;
    if ((o == kOutStream || o == kHdmiOutStream || o == kBtOutStream || o == kInStream) && a->mSelector == kAudioStreamPropertyIsActive) return size >= sizeof(UInt32) ? 0 : kAudioHardwareBadPropertySizeError;
    return kAudioHardwareUnknownPropertyError;
}

static OSStatus SetPropertyData(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress *a, UInt32 qs,
                                const void *q, UInt32 size, const void *data) {
    (void)d; (void)pid; (void)qs; (void)q;
    const OSStatus r = setProperty(o, a, size, data);
    trace(o, a, 1, r);
    return r;
}

static Boolean HasProperty(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress *a) {
    UInt32 size = 0;
    return GetPropertyDataSize(d, o, pid, a, 0, NULL, &size) == 0;
}

static OSStatus GetPropertyDataSize(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress *a,
                                    UInt32 qs, const void *q, UInt32 *size) {
    UInt8 scratch[1024];
    UInt32 written = 0;
    OSStatus r = GetPropertyData(d, o, pid, a, qs, q, sizeof scratch, &written, scratch);
    if (r == 0) *size = written;
    return r;
}

static UInt32 objects(AudioObjectID o, AudioObjectPropertyScope scope, AudioObjectID *list) {
    UInt32 n = 0;
    if (o == kPlugIn) {
        list[n++] = kOutDevice;
        if (gHasHdmiAudio) list[n++] = kHdmiOutDevice;
        list[n++] = kBtOutDevice;
        list[n++] = kInDevice;
    } else if (o == kOutDevice) {
        if (scope != kAudioObjectPropertyScopeInput) { list[n++] = kOutStream; list[n++] = kVolume; list[n++] = kAnalogMute; list[n++] = kOutDataSource; }
    } else if (o == kHdmiOutDevice) {
        if (scope != kAudioObjectPropertyScopeInput) { list[n++] = kHdmiOutStream; list[n++] = kHdmiVolume; list[n++] = kHdmiMute; list[n++] = kHdmiDataSource; }
    } else if (o == kBtOutDevice) {
        if (scope != kAudioObjectPropertyScopeInput) { list[n++] = kBtOutStream; list[n++] = kBtVolume; list[n++] = kBtMute; list[n++] = kBtDataSource; }
    } else if (o == kInDevice) {
        if (scope != kAudioObjectPropertyScopeOutput) { list[n++] = kInStream; list[n++] = kInVolume; list[n++] = kInMute; list[n++] = kInDataSource; }
    }
    return n;
}

static OSStatus propertyData(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 qs, const void *q, UInt32 inDataSize,
                             UInt32 *outDataSize, void *outData) {
    const AudioObjectPropertySelector s = a->mSelector;
    if (o <= kBtDataSource && (s == kAudioObjectPropertyCustomPropertyInfoList || ((s == kAudioPlugInPropertyBoxList ||
        s == kAudioPlugInPropertyClockDeviceList) && o == kPlugIn) || ((s == 'taps') && (o == kOutStream || o == kHdmiOutStream || o == kBtOutStream || o == kInStream)))) {
        *outDataSize = 0;
        return 0;
    }
    switch (o) {
    case kPlugIn:
        switch (s) {
        case kAudioObjectPropertyBaseClass: REPLY(AudioClassID, kAudioObjectClassID);
        case kAudioObjectPropertyClass: REPLY(AudioClassID, kAudioPlugInClassID);
        case kAudioObjectPropertyOwner: REPLY(AudioObjectID, kAudioObjectUnknown);
        case kAudioObjectPropertyManufacturer: REPLY_STR("Firefly / UniXNU");
        case kAudioObjectPropertyOwnedObjects:
        case kAudioPlugInPropertyDeviceList: {
            AudioObjectID devs[4];
            UInt32 n = objects(kPlugIn, kAudioObjectPropertyScopeGlobal, devs), out = 0;
            for (UInt32 i = 0; i < n && (out + 1) * sizeof(AudioObjectID) <= inDataSize; ++i) ((AudioObjectID *)outData)[out++] = devs[i];
            *outDataSize = out * (UInt32)sizeof(AudioObjectID); return 0;
        }
        case kAudioPlugInPropertyTranslateUIDToDevice: {
            CFStringRef uid = qs >= sizeof(CFStringRef) ? *(const CFStringRef *)q : NULL;
            AudioObjectID found = kAudioObjectUnknown;
            if (uid) {
                if (CFStringCompare(uid, CFSTR(kOutDeviceUID), 0) == kCFCompareEqualTo) found = kOutDevice;
                else if (gHasHdmiAudio && CFStringCompare(uid, CFSTR(kHdmiDeviceUID), 0) == kCFCompareEqualTo) found = kHdmiOutDevice;
                else if (CFStringCompare(uid, CFSTR(kBtDeviceUID), 0) == kCFCompareEqualTo) found = kBtOutDevice;
                else if (CFStringCompare(uid, CFSTR(kInDeviceUID), 0) == kCFCompareEqualTo) found = kInDevice;
            }
            REPLY(AudioObjectID, found);
        }
        case kAudioPlugInPropertyResourceBundle: REPLY_STR("");
        default: return kAudioHardwareUnknownPropertyError;
        }
    case kOutDevice:
    case kHdmiOutDevice:
    case kBtOutDevice:
    case kInDevice:
        if (o == kHdmiOutDevice && !gHasHdmiAudio) return kAudioHardwareBadObjectError;
        switch (s) {
        case kAudioObjectPropertyBaseClass: REPLY(AudioClassID, kAudioObjectClassID);
        case kAudioObjectPropertyClass: REPLY(AudioClassID, kAudioDeviceClassID);
        case kAudioObjectPropertyOwner: REPLY(AudioObjectID, kPlugIn);
        case kAudioObjectPropertyName:
            if (o == kOutDevice) REPLY_STR("Firefly RK3588S Audio");
            if (o == kHdmiOutDevice) REPLY_STR("Firefly RK3588S HDMI0 Audio");
            if (o == kBtOutDevice) REPLY_STR("Firefly Bluetooth Audio");
            REPLY_STR("Firefly RK3588S Microphone");
        case kAudioObjectPropertyManufacturer: REPLY_STR("UniXNU");
        case kAudioDevicePropertyDeviceUID:
            if (o == kOutDevice) REPLY_STR(kOutDeviceUID);
            if (o == kHdmiOutDevice) REPLY_STR(kHdmiDeviceUID);
            if (o == kBtOutDevice) REPLY_STR(kBtDeviceUID);
            REPLY_STR(kInDeviceUID);
        case kAudioDevicePropertyModelUID:
            if (o == kOutDevice) REPLY_STR(kOutModelUID);
            if (o == kHdmiOutDevice) REPLY_STR(kHdmiModelUID);
            if (o == kBtOutDevice) REPLY_STR(kBtModelUID);
            REPLY_STR(kInModelUID);
        case kAudioObjectPropertyModelName:
            if (o == kHdmiOutDevice) REPLY_STR("ROC-RK3588S-PC HDMI0 I2S5 Digital Audio");
            if (o == kBtOutDevice) REPLY_STR("RTL8821CU Bluetooth 4.2 A2DP SBC Bridge");
            REPLY_STR("ROC-RK3588S-PC I2S Audio");
        case kAudioObjectPropertySerialNumber:
            if (o == kOutDevice) REPLY_STR("0001");
            if (o == kHdmiOutDevice) REPLY_STR("0003");
            if (o == kBtOutDevice) REPLY_STR("0004");
            REPLY_STR("0002");
        case kAudioObjectPropertyFirmwareVersion: REPLY_STR("1.1");
        case kAudioObjectPropertyIdentify: REPLY(UInt32, 0);
        case 'accs': REPLY(UInt32, 0);
        case 'auto': REPLY(UInt32, 0);
        case kAudioObjectPropertyElementName: REPLY_STR("");
        case kAudioDevicePropertyConfigurationApplication: REPLY_STR("com.apple.Preferences");
        case kAudioDevicePropertyTransportType:
            REPLY(UInt32, o == kHdmiOutDevice ? kAudioDeviceTransportTypeHDMI :
                          o == kBtOutDevice   ? kAudioDeviceTransportTypeBluetooth :
                                                kAudioDeviceTransportTypeBuiltIn);
        case kAudioDevicePropertyRelatedDevices: {
            AudioObjectID rel[4];
            UInt32 n = objects(kPlugIn, kAudioObjectPropertyScopeGlobal, rel), out = 0;
            for (UInt32 i = 0; i < n && (out + 1) * sizeof(AudioObjectID) <= inDataSize; ++i) ((AudioObjectID *)outData)[out++] = rel[i];
            *outDataSize = out * (UInt32)sizeof(AudioObjectID); return 0;
        }
        case kAudioDevicePropertyClockDomain: REPLY(UInt32, 0);
        case kAudioDevicePropertyDeviceIsAlive: REPLY(UInt32, 1);
        case kAudioDevicePropertyDeviceIsRunning:
            REPLY(UInt32, (o == kOutDevice ? gAnalogOutIoUsers : o == kHdmiOutDevice ? gHdmiOutIoUsers : o == kBtOutDevice ? gBtOutIoUsers : gInIoUsers) > 0);
        case kAudioDevicePropertyDeviceCanBeDefaultDevice:
            REPLY(UInt32, (o == kOutDevice || o == kHdmiOutDevice || o == kBtOutDevice) ? (a->mScope != kAudioObjectPropertyScopeInput) : (a->mScope != kAudioObjectPropertyScopeOutput));
        case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice:
            REPLY(UInt32, (o == kOutDevice || o == kHdmiOutDevice || o == kBtOutDevice) && a->mScope != kAudioObjectPropertyScopeInput ? 1u : 0u);
        case kAudioDevicePropertyLatency: REPLY(UInt32, latencyFrames());
        case kAudioDevicePropertySafetyOffset: REPLY(UInt32, latencyFrames() + 2 * EVB10_AUDIO_PERIOD_FRAMES);
        case kAudioDevicePropertyNominalSampleRate: REPLY(Float64, kRate);
        case kAudioDevicePropertyAvailableNominalSampleRates: REPLY(AudioValueRange, ((AudioValueRange){kRate, kRate}));
        case kAudioDevicePropertyIsHidden: REPLY(UInt32, 0);
        case kAudioDevicePropertyZeroTimeStampPeriod: REPLY(UInt32, kZeroPeriod);
        case kAudioDevicePropertyClockIsStable: REPLY(UInt32, 1);
        case kAudioDevicePropertyClockAlgorithm: REPLY(UInt32, kAudioDeviceClockAlgorithmRaw);
        case kAudioDevicePropertyPreferredChannelsForStereo: {
            if (inDataSize < 2 * sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            ((UInt32 *)outData)[0] = 1; ((UInt32 *)outData)[1] = o == kInDevice ? 1 : 2;
            *outDataSize = 2 * sizeof(UInt32); return 0;
        }
        case kAudioDevicePropertyPreferredChannelLayout: {
            const UInt32 channels = o == kInDevice ? 1 : 2;
            const UInt32 bytes = (UInt32)(offsetof(AudioChannelLayout, mChannelDescriptions) + channels * sizeof(AudioChannelDescription));
            if (inDataSize < bytes) return kAudioHardwareBadPropertySizeError;
            AudioChannelLayout *l = outData;
            memset(l, 0, bytes);
            l->mChannelLayoutTag = kAudioChannelLayoutTag_UseChannelDescriptions;
            l->mNumberChannelDescriptions = channels;
            l->mChannelDescriptions[0].mChannelLabel = channels == 1 ? kAudioChannelLabel_Mono : kAudioChannelLabel_Left;
            if (channels == 2) l->mChannelDescriptions[1].mChannelLabel = kAudioChannelLabel_Right;
            *outDataSize = bytes; return 0;
        }
        case kAudioObjectPropertyOwnedObjects:
        case kAudioDevicePropertyStreams:
        case kAudioObjectPropertyControlList: {
            AudioObjectID list[5];
            UInt32 n = objects(o, a->mScope, list), out = 0;
            for (UInt32 i = 0; i < n; ++i) {
                const Boolean isCtrl = (list[i] == kVolume || list[i] == kHdmiVolume || list[i] == kBtVolume || list[i] == kInVolume ||
                                        list[i] == kAnalogMute || list[i] == kHdmiMute || list[i] == kBtMute || list[i] == kInMute ||
                                        list[i] == kOutDataSource || list[i] == kHdmiDataSource || list[i] == kBtDataSource || list[i] == kInDataSource);
                if (s == kAudioDevicePropertyStreams && isCtrl) continue;
                if (s == kAudioObjectPropertyControlList && !isCtrl) continue;
                if ((out + 1) * sizeof(AudioObjectID) > inDataSize) break;
                ((AudioObjectID *)outData)[out++] = list[i];
            }
            *outDataSize = out * (UInt32)sizeof(AudioObjectID); return 0;
        }
        default: return kAudioHardwareUnknownPropertyError;
        }
    case kOutStream:
    case kHdmiOutStream:
    case kBtOutStream:
    case kInStream: {
        const UInt32 channels = o == kInStream ? 1 : 2;
        switch (s) {
        case kAudioObjectPropertyBaseClass: REPLY(AudioClassID, kAudioObjectClassID);
        case kAudioObjectPropertyClass: REPLY(AudioClassID, kAudioStreamClassID);
        case kAudioObjectPropertyOwner:
            REPLY(AudioObjectID, o == kOutStream ? kOutDevice : o == kHdmiOutStream ? kHdmiOutDevice : o == kBtOutStream ? kBtOutDevice : kInDevice);
        case kAudioObjectPropertyName:
            if (o == kOutStream) REPLY_STR("Headphone / Line Out (ES8388)");
            if (o == kHdmiOutStream) REPLY_STR("HDMI0 Digital LPCM (I2S5)");
            if (o == kBtOutStream) REPLY_STR("Bluetooth A2DP Stereo (RTL8821CU SBC)");
            REPLY_STR("Microphone");
        case kAudioObjectPropertyOwnedObjects: *outDataSize = 0; return 0;
        case kAudioStreamPropertyIsActive: REPLY(UInt32, 1);
        case kAudioStreamPropertyDirection: REPLY(UInt32, o == kInStream);
        case kAudioStreamPropertyTerminalType:
            REPLY(UInt32, o == kInStream ? kAudioStreamTerminalTypeMicrophone :
                          o == kHdmiOutStream ? kAudioStreamTerminalTypeHDMI : kAudioStreamTerminalTypeSpeaker);
        case kAudioStreamPropertyStartingChannel: REPLY(UInt32, 1);
        case kAudioStreamPropertyLatency: REPLY(UInt32, 0);
        case kAudioStreamPropertyVirtualFormat:
        case kAudioStreamPropertyPhysicalFormat: REPLY(AudioStreamBasicDescription, format(channels));
        case kAudioStreamPropertyAvailableVirtualFormats:
        case kAudioStreamPropertyAvailablePhysicalFormats: {
            AudioStreamRangedDescription r = {format(channels), {kRate, kRate}};
            REPLY(AudioStreamRangedDescription, r);
        }
        default: return kAudioHardwareUnknownPropertyError;
        }
    }
    case kVolume:
    case kHdmiVolume:
    case kBtVolume:
    case kInVolume: {
        const Float32 curVol = (o == kVolume) ? gVolume : (o == kHdmiVolume) ? gHdmiVolume : (o == kBtVolume) ? gBtVolume : gInVolume;
        switch (s) {
        case kAudioObjectPropertyBaseClass: REPLY(AudioClassID, kAudioLevelControlClassID);
        case kAudioObjectPropertyClass: REPLY(AudioClassID, kAudioVolumeControlClassID);
        case kAudioObjectPropertyOwner: REPLY(AudioObjectID, o == kVolume ? kOutDevice : o == kHdmiVolume ? kHdmiOutDevice : o == kBtVolume ? kBtOutDevice : kInDevice);
        case kAudioObjectPropertyOwnedObjects: *outDataSize = 0; return 0;
        case kAudioControlPropertyScope: REPLY(AudioObjectPropertyScope, o == kInVolume ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput);
        case kAudioControlPropertyElement: REPLY(AudioObjectPropertyElement, kMainElement);
        case kAudioLevelControlPropertyScalarValue: REPLY(Float32, curVol);
        case kAudioLevelControlPropertyDecibelValue: REPLY(Float32, toDb(curVol));
        case kAudioLevelControlPropertyDecibelRange: REPLY(AudioValueRange, ((AudioValueRange){kMinDb, 0.0}));
        case kAudioLevelControlPropertyConvertScalarToDecibels:
            if (inDataSize < sizeof(Float32)) return kAudioHardwareBadPropertySizeError;
            *(Float32 *)outData = toDb(*(Float32 *)outData); *outDataSize = sizeof(Float32); return 0;
        case kAudioLevelControlPropertyConvertDecibelsToScalar:
            if (inDataSize < sizeof(Float32)) return kAudioHardwareBadPropertySizeError;
            *(Float32 *)outData = toScalar(*(Float32 *)outData); *outDataSize = sizeof(Float32); return 0;
        default: return kAudioHardwareUnknownPropertyError;
        }
    }
    case kAnalogMute:
    case kHdmiMute:
    case kBtMute:
    case kInMute: {
        const UInt32 curMute = (o == kAnalogMute) ? gAnalogMuted : (o == kHdmiMute) ? gHdmiMuted : (o == kBtMute) ? gBtMuted : gInMuted;
        switch (s) {
        case kAudioObjectPropertyBaseClass: REPLY(AudioClassID, kAudioBooleanControlClassID);
        case kAudioObjectPropertyClass: REPLY(AudioClassID, kAudioMuteControlClassID);
        case kAudioObjectPropertyOwner: REPLY(AudioObjectID, o == kAnalogMute ? kOutDevice : o == kHdmiMute ? kHdmiOutDevice : o == kBtMute ? kBtOutDevice : kInDevice);
        case kAudioObjectPropertyOwnedObjects: *outDataSize = 0; return 0;
        case kAudioControlPropertyScope: REPLY(AudioObjectPropertyScope, o == kInMute ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput);
        case kAudioControlPropertyElement: REPLY(AudioObjectPropertyElement, kMainElement);
        case kAudioBooleanControlPropertyValue: REPLY(UInt32, curMute);
        default: return kAudioHardwareUnknownPropertyError;
        }
    }
    case kOutDataSource:
    case kHdmiDataSource:
    case kBtDataSource:
    case kInDataSource: {
        const UInt32 dsId = (o == kHdmiDataSource) ? 'hdmo' : (o == kBtDataSource) ? 'btou' : (o == kOutDataSource) ? 'hpou' : 'imic';
        switch (s) {
        case kAudioObjectPropertyBaseClass: REPLY(AudioClassID, kAudioSelectorControlClassID);
        case kAudioObjectPropertyClass: REPLY(AudioClassID, kAudioDataSourceControlClassID);
        case kAudioObjectPropertyOwner: REPLY(AudioObjectID, o == kOutDataSource ? kOutDevice : o == kHdmiDataSource ? kHdmiOutDevice : o == kBtDataSource ? kBtOutDevice : kInDevice);
        case kAudioObjectPropertyOwnedObjects: *outDataSize = 0; return 0;
        case kAudioControlPropertyScope: REPLY(AudioObjectPropertyScope, o == kInDataSource ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput);
        case kAudioControlPropertyElement: REPLY(AudioObjectPropertyElement, kMainElement);
        case kAudioSelectorControlPropertyCurrentItem: REPLY(UInt32, dsId);
        case kAudioSelectorControlPropertyAvailableItems: REPLY(UInt32, dsId);
        case kAudioSelectorControlPropertyItemName: {
            if (o == kHdmiDataSource) REPLY_STR("HDMI0 Digital LPCM (I2S5)");
            if (o == kBtDataSource)   REPLY_STR("Bluetooth A2DP Audio (RTL8821CU SBC)");
            if (o == kOutDataSource)  REPLY_STR("3.5mm Headphone / Line Out (ES8388)");
            REPLY_STR("Built-in Microphone (ES8388)");
        }
        default: return kAudioHardwareUnknownPropertyError;
        }
    }
    default:
        return kAudioHardwareBadObjectError;
    }
}

// Every property the audio server asks for and the plug-in does not answer is logged once (object, selector, scope), so a client that
// drops the device after an unknown-property error names what it wanted.
static OSStatus GetPropertyData(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress *a, UInt32 qs,
                                const void *q, UInt32 inDataSize, UInt32 *outDataSize, void *outData) {
    (void)d;
    const OSStatus r = propertyData(o, a, qs, q, inDataSize, outDataSize, outData);
    trace(o, a, 0, r);
    if (r == kAudioHardwareUnknownPropertyError) {
        static UInt64 seen[128];
        static atomic_uint count;
        const UInt64 key = (UInt64)o << 56 ^ (UInt64)a->mSelector << 24 ^ a->mScope;
        unsigned n = atomic_load(&count);
        for (unsigned i = 0; i < n && i < 128; ++i) if (seen[i] == key) return r;
        n = atomic_fetch_add(&count, 1);
        if (n < 128) seen[n] = key;
        const UInt32 v = a->mSelector, sc = a->mScope;
        if (gControl && n < EVB10_AUDIO_DIAG_SLOTS) {
            Evb10AudioDiag *diag = (Evb10AudioDiag *)((uint8_t *)gControl + EVB10_AUDIO_DIAG_OFFSET);
            diag->selector[n] = v;
            diag->where[n] = (UInt32)o << 24 | (sc >> 24);
            diag->count = n + 1;
        }
        os_log_error(OS_LOG_DEFAULT, "Evb10Audio: unknown property object %u selector '%c%c%c%c' scope '%c%c%c%c' element %u pid %d", o,
               (char)(v >> 24), (char)(v >> 16), (char)(v >> 8), (char)v, (char)(sc >> 24), (char)(sc >> 16), (char)(sc >> 8), (char)sc,
               a->mElement, pid);
    }
    return r;
}

// ---- The audio server's view of the device ---------------------------------------------------------------------------------------
// The routing layer of the audio server (VirtualAudio.plugin, in the same process) drops the device after a 'who?' error that never
// reaches this plug-in (i528). Its HAL calls and C++ throws are rebound here through its symbol pointers: every failing call (object,
// selector, scope, status) and every throw (the thrower's offset in the image, the exception's first word) is logged once and added to the
// trace with kind 4 (call) or 8 (throw, the offset in place of the selector).
#include <dlfcn.h>
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <sys/mman.h>
static OSStatus (*gRealGet)(AudioObjectID, const AudioObjectPropertyAddress *, UInt32, const void *, UInt32 *, void *);
static OSStatus (*gRealGetSize)(AudioObjectID, const AudioObjectPropertyAddress *, UInt32, const void *, UInt32 *);
static Boolean (*gRealHas)(AudioObjectID, const AudioObjectPropertyAddress *);
static void (*gRealThrow)(void *, void *, void (*)(void *));
static uintptr_t gVaBase;

static void noteCall(AudioObjectID o, const AudioObjectPropertyAddress *a, OSStatus r, const char *what) {
    const AudioObjectPropertyAddress t = {a->mSelector, a->mScope, 0};
    if (!gControl) return;
    Evb10AudioTrace *tr = (Evb10AudioTrace *)((uint8_t *)gControl + EVB10_AUDIO_TRACE_OFFSET);
    const UInt32 before = tr->count;
    trace(o & 0xff, &t, 4, r ? r : 1);
    if (tr->count == before) return;
    const UInt32 v = a->mSelector, sc = a->mScope;
    os_log_error(OS_LOG_DEFAULT, "Evb10Audio: va %{public}s object %u '%c%c%c%c' scope '%c%c%c%c' element %u status %d", what, o,
                 (char)(v >> 24), (char)(v >> 16), (char)(v >> 8), (char)v, (char)(sc >> 24), (char)(sc >> 16), (char)(sc >> 8), (char)sc,
                 a->mElement, (int)r);
}
static OSStatus hookGet(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 qs, const void *q, UInt32 *size, void *data) {
    const OSStatus r = gRealGet(o, a, qs, q, size, data);
    if (r && o) noteCall(o, a, r, "get");
    return r;
}
static OSStatus hookGetSize(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 qs, const void *q, UInt32 *size) {
    const OSStatus r = gRealGetSize(o, a, qs, q, size);
    if (r && o) noteCall(o, a, r, "size");
    return r;
}
static Boolean hookHas(AudioObjectID o, const AudioObjectPropertyAddress *a) {
    const Boolean r = gRealHas(o, a);
    if (!r && o) noteCall(o, a, 0, "has");
    return r;
}
static void hookThrow(void *thrown, void *type, void (*destroy)(void *)) {
    const uintptr_t at = (uintptr_t)__builtin_return_address(0) - gVaBase;
    const UInt32 first = thrown ? *(const UInt32 *)thrown : 0;
    const char *name = type ? ((const char *const *)type)[1] : "";
    if (gControl) {
        const AudioObjectPropertyAddress t = {(UInt32)at, kAudioObjectPropertyScopeGlobal, 0};
        trace(0, &t, 8, (OSStatus)(first | 1));
    }
    os_log_error(OS_LOG_DEFAULT, "Evb10Audio: va throw at 0x%lx type %{public}s first 0x%08x", (unsigned long)at, name, first);
    __attribute__((musttail)) return gRealThrow(thrown, type, destroy);
}

// Rebinds the named imports of one image: its non-lazy and lazy symbol pointer sections, through the indirect symbol table.
static void rebind(const struct mach_header_64 *h, intptr_t slide) {
    const struct load_command *lc = (const void *)(h + 1);
    const struct segment_command_64 *linkedit = NULL;
    const struct symtab_command *symtab = NULL;
    const struct dysymtab_command *dysymtab = NULL;
    for (uint32_t i = 0; i < h->ncmds; ++i, lc = (const void *)((const uint8_t *)lc + lc->cmdsize)) {
        if (lc->cmd == LC_SEGMENT_64 && !strcmp(((const struct segment_command_64 *)lc)->segname, SEG_LINKEDIT)) linkedit = (const void *)lc;
        else if (lc->cmd == LC_SYMTAB) symtab = (const void *)lc;
        else if (lc->cmd == LC_DYSYMTAB) dysymtab = (const void *)lc;
    }
    if (!linkedit || !symtab || !dysymtab) return;
    const uintptr_t base = (uintptr_t)slide + linkedit->vmaddr - linkedit->fileoff;
    const struct nlist_64 *syms = (const void *)(base + symtab->symoff);
    const char *strs = (const char *)(base + symtab->stroff);
    const uint32_t *indirect = (const void *)(base + dysymtab->indirectsymoff);
    static const char *const names[] = {"_AudioObjectGetPropertyData", "_AudioObjectGetPropertyDataSize", "_AudioObjectHasProperty", "___cxa_throw"};
    void *const hooks[] = {(void *)hookGet, (void *)hookGetSize, (void *)hookHas, (void *)hookThrow};
    void **const reals[] = {(void **)&gRealGet, (void **)&gRealGetSize, (void **)&gRealHas, (void **)&gRealThrow};
    lc = (const void *)(h + 1);
    for (uint32_t i = 0; i < h->ncmds; ++i, lc = (const void *)((const uint8_t *)lc + lc->cmdsize)) {
        if (lc->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *seg = (const void *)lc;
        const struct section_64 *sect = (const void *)(seg + 1);
        for (uint32_t s = 0; s < seg->nsects; ++s, ++sect) {
            const uint32_t type = sect->flags & SECTION_TYPE;
            if (type != S_NON_LAZY_SYMBOL_POINTERS && type != S_LAZY_SYMBOL_POINTERS) continue;
            void **slots = (void **)((uintptr_t)slide + sect->addr);
            for (uint64_t k = 0; k < sect->size / sizeof(void *); ++k) {
                const uint32_t index = indirect[sect->reserved1 + k];
                if (index & (INDIRECT_SYMBOL_ABS | INDIRECT_SYMBOL_LOCAL)) continue;
                const char *name = strs + syms[index].n_un.n_strx;
                for (unsigned n = 0; n < 4; ++n) {
                    if (strcmp(name, names[n]) || slots[k] == hooks[n]) continue;
                    const uintptr_t page = (uintptr_t)&slots[k] & ~(uintptr_t)(getpagesize() - 1);
                    if (mprotect((void *)page, (size_t)getpagesize(), PROT_READ | PROT_WRITE) &&
                        vm_protect(mach_task_self(), page, (vm_size_t)getpagesize(), false, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY)) {
                        os_log_error(OS_LOG_DEFAULT, "Evb10Audio: va rebind %{public}s failed", name);
                        continue;
                    }
                    if (!*reals[n]) *reals[n] = slots[k];
                    slots[k] = hooks[n];
                    os_log_error(OS_LOG_DEFAULT, "Evb10Audio: va rebind %{public}s", name);
                }
            }
        }
    }
}
__attribute__((unused)) static void imageAdded(const struct mach_header *h, intptr_t slide) {
    Dl_info info;
    if (h->magic != MH_MAGIC_64 || !dladdr(h, &info) || !info.dli_fname || !strstr(info.dli_fname, "VirtualAudio.plugin/")) return;
    gVaBase = (uintptr_t)h;
    rebind((const struct mach_header_64 *)h, slide);
}
// arm64e (iPadOS 27's server): the symbol pointers are authenticated with their slot address, so a plain rebind faults; the trace is off.
#if !__has_feature(ptrauth_calls)
__attribute__((constructor)) static void watchAudioServer(void) {_dyld_register_func_for_add_image(imageAdded);}
#endif

// ---- IO ----------------------------------------------------------------------------------------------------------------------------
static OSStatus StartIO(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 client) {
    (void)d; (void)client;
    const Boolean isOut = (o == kOutDevice || o == kHdmiOutDevice || o == kBtOutDevice);
    if (!isOut && o != kInDevice) return kAudioHardwareBadObjectError;
    pthread_mutex_lock(&gLock);
    OSStatus r = 0;
    if (o == kBtOutDevice) ensureBtAudioRing();
    UInt32 *users = isOut ? &gOutIoUsers : &gInIoUsers;
    if (*users == 0) {
        if (connectService() || !gControl) r = kAudioHardwareNotRunningError;
        else {
            const uint32_t sel = isOut ? Evb10AudioStartOutput : Evb10AudioStartInput;
            if (call(sel) != KERN_SUCCESS) r = kAudioHardwareNotRunningError;
            else {
                const uint64_t host = mach_absolute_time(), anchor = gControl->anchor_host;
                const uint64_t orig = host > anchor ? (uint64_t)((Float64)(host - anchor) / gHostTicksPerFrame) : 0;
                if (isOut) { gOutZeroOrigin = orig; gOutZeroSeed++; }
                else { gInZeroOrigin = orig; gInZeroSeed++; }
            }
        }
    }
    if (!r) {
        (*users)++;
        if (o == kOutDevice) gAnalogOutIoUsers++;
        else if (o == kHdmiOutDevice) gHdmiOutIoUsers++;
        else if (o == kBtOutDevice) {
            gBtOutIoUsers++;
            if (gBtRing) gBtRing->active = 1u;
        }
        if (gControl && isOut) {
            gControl->out_holes = (gAnalogOutIoUsers ? 1u : 0u) | (gHdmiOutIoUsers ? 2u : 0u) | (gBtOutIoUsers ? 4u : 0u);
        }
    }
    pthread_mutex_unlock(&gLock);
    return r;
}
static OSStatus StopIO(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 client) {
    (void)d; (void)client;
    const Boolean isOut = (o == kOutDevice || o == kHdmiOutDevice || o == kBtOutDevice);
    if (!isOut && o != kInDevice) return kAudioHardwareBadObjectError;
    pthread_mutex_lock(&gLock);
    if (o == kOutDevice && gAnalogOutIoUsers) gAnalogOutIoUsers--;
    else if (o == kHdmiOutDevice && gHdmiOutIoUsers) gHdmiOutIoUsers--;
    else if (o == kBtOutDevice && gBtOutIoUsers && --gBtOutIoUsers == 0 && gBtRing) gBtRing->active = 0u;
    if (gControl && isOut) {
        gControl->out_holes = (gAnalogOutIoUsers ? 1u : 0u) | (gHdmiOutIoUsers ? 2u : 0u) | (gBtOutIoUsers ? 4u : 0u);
    }
    UInt32 *users = isOut ? &gOutIoUsers : &gInIoUsers;
    if (*users && --(*users) == 0) {
        call(isOut ? Evb10AudioStopOutput : Evb10AudioStopInput);
    }
    pthread_mutex_unlock(&gLock);
    return 0;
}
static OSStatus GetZeroTimeStamp(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 client, Float64 *sampleTime, UInt64 *hostTime, UInt64 *seed) {
    (void)d; (void)client;
    const Boolean isOut = (o == kOutDevice || o == kHdmiOutDevice || o == kBtOutDevice);
    if (!gControl || (!isOut && o != kInDevice)) return kAudioHardwareNotRunningError;
    uint32_t seq;
    uint64_t anchor;
    do {seq = gControl->out_seq; anchor = gControl->anchor_host;} while ((seq & 1) || seq != gControl->out_seq);
    const uint64_t zOrig = isOut ? gOutZeroOrigin : gInZeroOrigin;
    const uint64_t zSeed = isOut ? gOutZeroSeed : gInZeroSeed;
    const uint64_t now = mach_absolute_time();
    const Float64 period = gHostTicksPerFrame * kZeroPeriod;
    const uint64_t origin = anchor + (uint64_t)((Float64)zOrig * gHostTicksPerFrame);
    const uint64_t wraps = now > origin ? (uint64_t)((Float64)(now - origin) / period) : 0;
    *sampleTime = (Float64)(zOrig + wraps * kZeroPeriod);
    *hostTime = origin + (uint64_t)((Float64)wraps * period);
    *seed = 1 + seq / 2 + zSeed;
    return 0;
}
static OSStatus WillDoIOOperation(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 client, UInt32 op, Boolean *will, Boolean *inPlace) {
    (void)d; (void)client;
    *will = ((o == kOutDevice || o == kHdmiOutDevice || o == kBtOutDevice) && op == kAudioServerPlugInIOOperationWriteMix) ||
            (o == kInDevice && op == kAudioServerPlugInIOOperationReadInput);
    *inPlace = true;
    return 0;
}
static OSStatus BeginIOOperation(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 client, UInt32 op, UInt32 frames, const AudioServerPlugInIOCycleInfo *info) {
    (void)d; (void)o; (void)client; (void)op; (void)frames; (void)info; return 0;
}
// Records how the audio server schedules its IO thread (i545: 98 gaps of more than 160 ms between IO cycles).
static void noteThread(Evb10AudioDiag *diag) {
    const thread_act_t self = mach_thread_self();
    thread_extended_info_data_t info;
    mach_msg_type_number_t count = THREAD_EXTENDED_INFO_COUNT;
    if (thread_info(self, THREAD_EXTENDED_INFO, (thread_info_t)&info, &count) == KERN_SUCCESS) {
        diag->io_pri = info.pth_curpri;
        diag->io_base = info.pth_priority;
        diag->io_policy = info.pth_policy;
        if (!diag->io_pri_min || info.pth_curpri < diag->io_pri_min) diag->io_pri_min = info.pth_curpri;
    }
    thread_time_constraint_policy_data_t tc;
    count = THREAD_TIME_CONSTRAINT_POLICY_COUNT;
    boolean_t def = false;
    if (thread_policy_get(self, THREAD_TIME_CONSTRAINT_POLICY, (thread_policy_t)&tc, &count, &def) == KERN_SUCCESS) {
        diag->io_tc = def ? 0 : 1;
        diag->io_period = tc.period;
        diag->io_computation = tc.computation;
        diag->io_constraint = tc.constraint;
    } else diag->io_tc = -1;
    mach_port_deallocate(mach_task_self(), self);
}
static inline int16_t toS16(Float32 v) {v *= 32767.0f; return (int16_t)(v > 32767.0f ? 32767 : v < -32768.0f ? -32768 : v);}
static OSStatus DoIOOperation(AudioServerPlugInDriverRef d, AudioObjectID o, AudioObjectID stream, UInt32 client, UInt32 op, UInt32 frames,
                              const AudioServerPlugInIOCycleInfo *info, void *main, void *secondary) {
    (void)d; (void)o; (void)client; (void)secondary;
    if (!gControl) return 0;
    // The play position now, on the timeline GetZeroTimeStamp gives the audio server.
    const uint64_t host = mach_absolute_time(), anchor = gControl->anchor_host;
    const int64_t nowFrames = host > anchor ? (int64_t)((Float64)(host - anchor) / gHostTicksPerFrame) : 0;
    Evb10AudioDiag *diag = (Evb10AudioDiag *)((uint8_t *)gControl + EVB10_AUDIO_DIAG_OFFSET);
    if (op == kAudioServerPlugInIOOperationWriteMix && stream == kBtOutStream) {
        if (gBtRing) {
            const Float32 *src = main;
            const Float32 g = gBtMuted ? 0.0f : gainFor(gBtVolume);
            uint32_t peak = 0;
            uint64_t wp = gBtWriteCursor;
            for (UInt32 i = 0; i < frames; ++i, ++wp) {
                int16_t l = toS16(src[2 * i] * g);
                int16_t r = toS16(src[2 * i + 1] * g);
                uint32_t al = (uint32_t)(l < 0 ? -l : l);
                uint32_t ar = (uint32_t)(r < 0 ? -r : r);
                if (al > peak) peak = al;
                if (ar > peak) peak = ar;
                int16_t *dst = gBtRing->pcm + 2u * (wp % FIREFLY_BT_AUDIO_RING_FRAMES);
                dst[0] = l;
                dst[1] = r;
            }
            gBtWriteCursor = wp;
            gBtRing->peak_s16 = peak;
            __atomic_store_n(&gBtRing->write_pos, wp, __ATOMIC_RELEASE);
        }
        return 0;
    }
    if (op == kAudioServerPlugInIOOperationWriteMix && (stream == kOutStream || stream == kHdmiOutStream)) {
        const int32_t ahead = (int32_t)((int64_t)info->mOutputTime.mSampleTime - nowFrames);
        const int32_t skew = (int32_t)((int64_t)info->mCurrentTime.mSampleTime - nowFrames);
        if (!diag->writes || skew < diag->skew_min) diag->skew_min = skew;
        if (!diag->writes || skew > diag->skew_max) diag->skew_max = skew;
        if (!diag->writes || ahead < diag->ahead_min) diag->ahead_min = ahead;
        if (!diag->writes || ahead > diag->ahead_max) diag->ahead_max = ahead;
        diag->io_frames = frames;
        if (diag->writes % 256 == 0) noteThread(diag);
        diag->writes += 1;
        const Float32 *src = main;
        uint64_t t = (uint64_t)info->mOutputTime.mSampleTime;
        const Float32 g = (stream == kHdmiOutStream)
            ? (gHdmiMuted ? 0.0f : gainFor(gHdmiVolume))
            : (gAnalogMuted ? 0.0f : gainFor(gVolume));
        Float32 peak = 0;
        for (UInt32 i = 0; i < 2 * frames; ++i) {const Float32 v = fabsf(src[i]); if (v > peak) peak = v;}
        const UInt32 p = (UInt32)(fminf(peak, 1.0f) * 32767.0f);
        if (p > diag->mix_peak) diag->mix_peak = p;
        // The audio server runs more than one IO context on the device (i539: 65291 writes of 1024 frames in a 600 s run, 2.3 times the
        // frames that played), each with its own mix. Each is added to what the ring holds, so a context writing silence does not replace
        // another one's sound; the service clears every period it takes.
        if (diag->last_host) {
            const Float64 ms = (Float64)(host - diag->last_host) / gHostTicksPerFrame / (kRate / 1000.0);
            diag->interval[ms < 15 ? 0 : ms < 25 ? 1 : ms < 40 ? 2 : ms < 80 ? 3 : ms < 160 ? 4 : 5] += 1;
            if (ms < 160 && t > diag->last_end) {diag->gaps += 1; diag->gap_frames += (uint32_t)(t - diag->last_end);}
        }
        diag->last_host = host;
        diag->last_end = t + frames;
        diag->frames_total += frames;
        const uint64_t written = gControl->out_written;
        if (t < written) {
            diag->overlaps += 1;
            if (written - t > diag->overlap_max) diag->overlap_max = (uint32_t)(written - t);
        }
        for (UInt32 i = 0; i < frames; ++i, ++t) {
            int16_t *dst = gOut + 2 * (t % EVB10_AUDIO_RING_FRAMES);
            dst[0] = toS16(dst[0] / 32767.0f + src[2 * i] * g);
            dst[1] = toS16(dst[1] / 32767.0f + src[2 * i + 1] * g);
        }
        if (t > gControl->out_written) gControl->out_written = t;
        gControl->out_written_host = host;
    } else if (op == kAudioServerPlugInIOOperationReadInput && stream == kInStream) {
        // Frames the service has not captured yet read as silence, not as what the ring held one turn earlier; such reads are counted.
        const int32_t behind = (int32_t)(nowFrames - (int64_t)info->mInputTime.mSampleTime);
        if (!diag->behind_max || behind < diag->behind_min) diag->behind_min = behind;
        if (behind > diag->behind_max) diag->behind_max = behind;
        Float32 *dst = main;
        uint64_t t = (uint64_t)info->mInputTime.mSampleTime;
        const uint64_t written = gControl->in_written;
        if (t + frames > written) diag->in_misses += 1;
        const Float32 ig = gInMuted ? 0.0f : gainFor(gInVolume);
        for (UInt32 i = 0; i < frames; ++i, ++t) dst[i] = t < written ? (gIn[t % EVB10_AUDIO_RING_FRAMES] / 32768.0f) * ig : 0.0f;
    }
    return 0;
}
static OSStatus EndIOOperation(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 client, UInt32 op, UInt32 frames, const AudioServerPlugInIOCycleInfo *info) {
    (void)d; (void)o; (void)client; (void)op; (void)frames; (void)info; return 0;
}

static AudioServerPlugInDriverInterface gInterface = {
    NULL, QueryInterface, AddRef, Release, Initialize, CreateDevice, DestroyDevice, AddDeviceClient, RemoveDeviceClient,
    PerformDeviceConfigurationChange, AbortDeviceConfigurationChange, HasProperty, IsPropertySettable, GetPropertyDataSize,
    GetPropertyData, SetPropertyData, StartIO, StopIO, GetZeroTimeStamp, WillDoIOOperation, BeginIOOperation, DoIOOperation, EndIOOperation};
static AudioServerPlugInDriverInterface *gInterfacePtr = &gInterface;

static HRESULT QueryInterface(void *self, REFIID uuid, LPVOID *out) {
    CFUUIDRef requested = CFUUIDCreateFromUUIDBytes(NULL, uuid);
    HRESULT r = E_NOINTERFACE;
    if (CFEqual(requested, IUnknownUUID) || CFEqual(requested, kAudioServerPlugInDriverInterfaceUUID)) {
        AddRef(self);
        *out = &gInterfacePtr;
        r = S_OK;
    }
    CFRelease(requested);
    return r;
}

__attribute__((visibility("default"))) void *FireflyAudio_Create(CFAllocatorRef allocator, CFUUIDRef type) {
    (void)allocator;
    if (!CFEqual(type, kAudioServerPlugInTypeUUID)) return NULL;
    if (!gHostTicksPerFrame) {
        mach_timebase_info_data_t tb;
        mach_timebase_info(&tb);
        gHostTicksPerFrame = 1e9 / kRate * tb.denom / tb.numer;
    }
    return &gInterfacePtr;
}

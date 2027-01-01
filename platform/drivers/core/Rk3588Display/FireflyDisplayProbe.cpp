// Minimal macOS Sequoia display probe for Firefly ROC-RK3588S-PC
#include <IOKit/IOPlatformExpert.h>
#include <IOKit/IODeviceMemory.h>
#include <IOKit/IODeviceTreeSupport.h>
#include <IOKit/IOLib.h>
#include <kern/clock.h>
#include <IOKit/IOUserClient.h>
#include <libkern/c++/OSMetaClass.h>
#include <libkern/c++/OSData.h>
#include <libkern/c++/OSArray.h>
#include <libkern/c++/OSDictionary.h>
#include <libkern/c++/OSString.h>
#include <libkern/c++/OSKext.h>
#include <libkern/OSKextLib.h>
#include <kern/task.h>
#include <pexpert/pexpert.h>
#include <mach/kmod.h>

extern "C" kmod_info_t g_kernel_kmod_info;
extern "C" void native_legacy_display_static_init(void) __asm__("__GLOBAL__sub_I_NativeLegacyDisplay.cpp");
extern "C" IOService *native_legacy_display_allocate(void);
extern "C" void native_gop_presenter_static_init(void) __asm__("__GLOBAL__sub_I_NativeGOPPresenter.cpp");
extern "C" IOService *native_gop_presenter_create(void);
extern "C" void native_gop_presenter_set_source(IOService *presenter, IOService *nub);
extern "C" bool native_gop_gpu_offer(IOService *, void *display, IOMemoryDescriptor *, uint64_t stride, uint32_t width, uint32_t height, uint32_t format);
extern "C" void native_ethernet_static_init(void) __asm__("__GLOBAL__sub_I_NativeEthernet.cpp");
extern "C" IOService *native_ethernet_allocate(void);
extern "C" void mali_start(void);
extern "C" void firefly_usb_adb_start(void);
extern "C" void firefly_gmac1_start(void);
extern "C" void firefly_audio_start(void);
extern "C" void firefly_pciesata_start(void);
extern "C" void firefly_sdmmc_start(void);
extern "C" void firefly_spdif_start(void);
extern "C" void firefly_vdpu121_start(void);
extern "C" void firefly_typecdp_start(void);
extern "C" void firefly_vi_start(void);
extern "C" void firefly_boardio_start(void);
extern "C" void firefly_fabric_start(void);
extern "C" void firefly_nocqos_start(void);
extern "C" void firefly_iommu_start(void);
extern "C" void firefly_pmucru_start(void);
extern "C" void firefly_gicphy_start(void);
extern "C" void firefly_emmcphy_start(void);
extern "C" void firefly_sramcpu_start(void);
extern "C" void firefly_vodphy_start(void);
extern "C" void firefly_vopusb_start(void);
extern "C" void firefly_gpuaud_start(void);
extern "C" void firefly_pvtmcap_start(void);
extern "C" void firefly_mipivi64_start(void);
extern "C" void firefly_usbsys64_start(void);
extern "C" void firefly_phpaud64_start(void);
extern "C" void firefly_crupll64_start(void);
extern "C" void firefly_pinnoc64_start(void);
extern "C" void firefly_gictmr64_start(void);
extern "C" void firefly_sensors_start(void);
extern "C" void rk3588_dvfs_start(void);
extern "C" void firefly_trng_start(void);
extern "C" void firefly_usb_host_start(void);
extern "C" void firefly_npu_start(void);
extern "C" void firefly_rga_start(void);
extern "C" void firefly_vpu_start(void);
extern "C" void firefly_jpegd_start(void);
extern "C" void firefly_dma_start(void);
extern "C" void firefly_rga2_start(void);
extern "C" void firefly_iep_start(void);
extern "C" void firefly_venc_start(void);
extern "C" void firefly_vdec_start(void);
extern "C" void firefly_av1d_start(void);
extern "C" void firefly_wireless_start(void);
extern "C" void firefly_hid_static_init(void) __asm__("__GLOBAL__sub_I_FireflyHid.cpp");
extern "C" IOService *firefly_hid_create_and_start(void);
extern "C" void firefly_hid_dispatch_raw(void *hidObj, const uint8_t *data, size_t len) __asm__("__ZN10FireflyHid14dispatchReportEPKhm");

static IOService *gFireflyHidInst = nullptr;
static bool hidInitDone = false;
static void firefly_hid_late_probe(void) {
    if (hidInitDone) return;
    hidInitDone = true;
    int st = OSKextLoadKextWithIdentifier("com.apple.iokit.IOHIDFamily");
    IOLog(([]() -> const char * { static const char __attribute__((section("__DATA_CONST,__const"))) s[] = "FireflyHid: load IOHIDFamily=%d\n"; return s; }()), st);
    if (st != 0) return;
    void *h = OSMetaClass::preModLoad(g_kernel_kmod_info.name);
    if (!h) { IOLog(([]() -> const char * { static const char __attribute__((section("__DATA_CONST,__const"))) s[] = "FireflyHid: preModLoad failed\n"; return s; }())); return; }
    firefly_hid_static_init();
    OSMetaClass::postModLoad(h);
    gFireflyHidInst = firefly_hid_create_and_start();
}

extern "C" void firefly_hid_inject_report(const uint8_t *data, size_t len) {
    if (gFireflyHidInst && data && len > 0 && len <= 64) {
        firefly_hid_dispatch_raw(gFireflyHidInst, data, len);
    }
}
extern "C" uint32_t native_legacy_surface_planes(OSObject *);
extern "C" uint64_t native_legacy_surface_raw_stride(OSObject *);
extern "C" uint64_t native_legacy_surface_plane_stride(OSObject *, uint32_t plane);
extern "C" uint64_t native_legacy_surface_plane_offset(OSObject *, uint32_t plane);
extern "C" uint64_t native_legacy_surface_plane_base(OSObject *, uint32_t plane);
extern "C" uint64_t native_legacy_surface_base_offset(OSObject *);

static uintptr_t gGopVa = 0;
static uint64_t gGopLen = 0;
static uint32_t gGopW = 0;
static uint32_t gGopH = 0;
static uint64_t gGopRowBytes = 0;

static IOService *pendingLegacyDisplay = nullptr;
static IOService *activeLegacyDisplay = nullptr;
static IOService *activeGOPNub = nullptr;
static bool displayStaticInitDone = false;
static bool ethernetInitDone = false;

extern "C" {
volatile uint32_t native_legacy_stage = 0;
volatile uint32_t native_legacy_guard_slot = 0;
volatile uint64_t native_legacy_guard_object = 0;
volatile uint64_t native_legacy_guard_caller = 0;
volatile uint64_t native_legacy_transfers = 0;
volatile uint64_t native_legacy_retirements = 0;
volatile uint64_t native_legacy_clients = 0;

__attribute__((noreturn)) void native_legacy_backend_guard(unsigned slot, void *obj, void *caller) {
    native_legacy_guard_slot = slot;
    native_legacy_guard_object = (uintptr_t)obj;
    native_legacy_guard_caller = (uintptr_t)caller;
    panic("FireflyDisplay: unimplemented IOMobileFramebufferLegacy slot %u obj=%p caller=%p", slot, obj, caller);
}

uint64_t native_legacy_surface_stride(OSObject *surface) {
    if (!surface) return 0;
    uint64_t raw = native_legacy_surface_raw_stride(surface);
    uint32_t planes = native_legacy_surface_planes(surface);
    uint64_t p0 = planes ? native_legacy_surface_plane_stride(surface, 0) : 0;
    static uint32_t planarLogs = 0;
    if (planes && planarLogs < 6) {
        planarLogs++;
        uint64_t off0 = native_legacy_surface_plane_offset(surface, 0);
        uint64_t base0 = native_legacy_surface_plane_base(surface, 0);
        uint64_t baseOff = native_legacy_surface_base_offset(surface);
        IOLog("FireflyDisplay: planar surf=%p planes=%u raw=%llu p0=%llu p0_off=%llu p0_base=0x%llx base_off=%llu\n",
              surface, planes, (unsigned long long)raw, (unsigned long long)p0,
              (unsigned long long)off0, (unsigned long long)base0, (unsigned long long)baseOff);
    }
    return (p0 > raw) ? p0 : raw;
}

bool native_legacy_gop_mapping_observed(IOService *obj, IOMemoryMap *mapping, uint32_t width, uint32_t height) {
    if (mapping && mapping->getVirtualAddress() != 0) {
        gGopVa = (uintptr_t)mapping->getVirtualAddress();
        gGopLen = (uint64_t)mapping->getLength();
        gGopW = width;
        gGopH = height;
        PE_Video v = {};
        gGopRowBytes = (PE_current_console(&v) == 0 && v.v_rowBytes >= (uint64_t)width * 4) ? v.v_rowBytes : (uint64_t)width * 4;
    }
    IOLog("FireflyDisplay: GOP mapped %ux%u va=%p pa=0x%llx len=0x%llx row=%llu obj=%p\n",
          width, height, (void *)(mapping ? mapping->getVirtualAddress() : 0),
          (unsigned long long)(mapping ? mapping->getPhysicalAddress() : 0),
          (unsigned long long)(mapping ? mapping->getLength() : 0),
          (unsigned long long)gGopRowBytes, obj);
    return mapping && mapping->getVirtualAddress() != 0;
}

void native_legacy_registration_observed(IOService *display) {
    IOLog("FireflyDisplay: NativeLegacyDisplay registered (%p)\n", display);
}

void native_legacy_swap_stage(unsigned stage) {
    native_legacy_stage = stage;
}

void native_legacy_client_enter(task_t task, uint32_t type) {
    (void)task; (void)type;
}

void native_legacy_client_observed(IOReturn status, IOUserClient *client) {
    native_legacy_clients = native_legacy_clients + 1;
    if (native_legacy_clients <= 4 || status != kIOReturnSuccess) {
        IOLog("FireflyDisplay: newUserClient #%llu status=0x%x client=%p\n",
              (unsigned long long)native_legacy_clients, (unsigned)status, client);
    }
}

void native_legacy_pm_observed(unsigned step, IOReturn status, unsigned long ordinal) {
    IOLog("FireflyDisplay: PM step=%u status=0x%x ordinal=%lu\n", step, (unsigned)status, ordinal);
}

void native_legacy_frame_observed(unsigned kind, uint64_t count, uint64_t minx, uint64_t miny, uint64_t maxx, uint64_t maxy) {
    static uint32_t logs = 0;
    if (logs < 6) {
        logs++;
        IOLog("FireflyDisplay: frame kind=%u nonblack=%llu bbox=(%llu,%llu..%llu,%llu)\n",
              kind, (unsigned long long)count, (unsigned long long)minx, (unsigned long long)miny,
              (unsigned long long)maxx, (unsigned long long)maxy);
    }
}

void native_legacy_frame_colors_observed(const uint32_t *colors, const uint64_t *counts, uint64_t other) {
    static uint32_t logs = 0;
    if (logs < 6 && colors && counts) {
        logs++;
        IOLog("FireflyDisplay: frame colors [0x%08x:%llu 0x%08x:%llu 0x%08x:%llu 0x%08x:%llu other=%llu]\n",
              colors[0], (unsigned long long)counts[0], colors[1], (unsigned long long)counts[1],
              colors[2], (unsigned long long)counts[2], colors[3], (unsigned long long)counts[3],
              (unsigned long long)other);
    }
}

/* FIREFLY_SWAP_REJECT_DETAIL FIREFLY_SWAP_REJECT_V2 */
extern "C" uint64_t native_legacy_surface_width(OSObject *), native_legacy_surface_height(OSObject *);
extern "C" uint32_t native_legacy_surface_format(OSObject *), native_legacy_surface_planes(OSObject *);
void native_legacy_swap_validation_observed(bool accepted, unsigned reason, const void *request, const void *surface) {
    static uint32_t rejectedLogs = 0, acceptedLogs = 0;
    if (!accepted) {
        rejectedLogs++;
        if (rejectedLogs <= 12 || (rejectedLogs % 50) == 0) {
            if (request) {
                const uint8_t *b = reinterpret_cast<const uint8_t *>(request);
                uint32_t upd = 0, dis = 0, bg = 0, dw = 0, dh = 0, o0 = 0, o1 = 0, o2 = 0;
                uint32_t r0[4] = {}, r1[4] = {};
                OSObject *s[4] = {};
                memcpy(&upd, b + 792, 4); memcpy(&dis, b + 796, 4); memcpy(&bg, b + 800, 4);
                memcpy(&o0, b + 804, 4); memcpy(&o1, b + 808, 4); memcpy(&o2, b + 812, 4);
                memcpy(&dw, b + 816, 4); memcpy(&dh, b + 820, 4);
                memcpy(r0, b + 17, 16); memcpy(r1, b + 81, 16);
                memcpy(s, b + 2632, sizeof(s));
                uint64_t s0w = s[0] ? native_legacy_surface_width(s[0]) : 0, s0h = s[0] ? native_legacy_surface_height(s[0]) : 0;
                uint32_t s0f = s[0] ? native_legacy_surface_format(s[0]) : 0, s0p = s[0] ? native_legacy_surface_planes(s[0]) : 0;
                uint64_t s1w = s[1] ? native_legacy_surface_width(s[1]) : 0, s1h = s[1] ? native_legacy_surface_height(s[1]) : 0;
                uint32_t s1f = s[1] ? native_legacy_surface_format(s[1]) : 0, s1p = s[1] ? native_legacy_surface_planes(s[1]) : 0;
                IOLog("FireflyDisplay: validateSwap rejected #%u reason=%u s0=%p(%llux%llu/0x%x/p%u) s1=%p(%llux%llu/0x%x/p%u) s2=%p s3=%p upd=0x%x dis=0x%x bg=0x%x opt=[%x,%x,%x] dims=%ux%u r0=(%u,%u,%u,%u) r1=(%u,%u,%u,%u)\n",
                      rejectedLogs, reason,
                      s[0], (unsigned long long)s0w, (unsigned long long)s0h, s0f, s0p,
                      s[1], (unsigned long long)s1w, (unsigned long long)s1h, s1f, s1p,
                      s[2], s[3], upd, dis, bg, o0, o1, o2, dw, dh,
                      r0[0], r0[1], r0[2], r0[3], r1[0], r1[1], r1[2], r1[3]);
            } else {
                IOLog("FireflyDisplay: validateSwap rejected #%u reason=%u req=0 surf=%p\n", rejectedLogs, reason, surface);
            }
        }
    } else if (accepted && acceptedLogs < 5) {
        acceptedLogs++;
        IOLog("FireflyDisplay: validateSwap ACCEPTED #%u reason=%u req=%p surf=%p\n", acceptedLogs, reason, request, surface);
    }
}

void native_legacy_surface_rejected(uint64_t w, uint64_t h, uint32_t fmt, uint32_t planes, uint64_t stride, uint64_t alloc, uint64_t len) {
    static uint32_t logs = 0;
    if (logs < 8) {
        logs++;
        IOLog("FireflyDisplay: surface rejected %llux%llu fmt=0x%x planes=%u stride=%llu alloc=%llu len=%llu\n",
              (unsigned long long)w, (unsigned long long)h, fmt, planes,
              (unsigned long long)stride, (unsigned long long)alloc, (unsigned long long)len);
    }
}

bool native_legacy_prepare_scanout(void) {
    return true;
}

static void firefly_sample_gop(uint64_t xferNum) {
    if (!gGopVa || !gGopW || !gGopH || gGopRowBytes < (uint64_t)gGopW * 4 || gGopLen < gGopRowBytes * gGopH) return;
    uint32_t nonblack = 0, total = 0;
    uint32_t minx = gGopW, miny = gGopH, maxx = 0, maxy = 0;
    uint32_t colors[4] = {0, 0, 0, 0};
    uint32_t counts[4] = {0, 0, 0, 0};
    uint32_t used = 0, other = 0;
    for (uint32_t y = 0; y < gGopH; y += 4) {
        const volatile uint32_t *row = reinterpret_cast<const volatile uint32_t *>(gGopVa + (uint64_t)y * gGopRowBytes);
        for (uint32_t x = 0; x < gGopW; x += 4) {
            uint32_t px = row[x];
            total++;
            if (px & 0x00ffffffU) {
                nonblack++;
                if (x < minx) minx = x;
                if (y < miny) miny = y;
                if (x > maxx) maxx = x;
                if (y > maxy) maxy = y;
            }
            uint32_t i = 0;
            while (i < used && colors[i] != px) i++;
            if (i < used) counts[i]++;
            else if (used < 4) { colors[used] = px; counts[used] = 1; used++; }
            else other++;
        }
    }
    IOLog("FireflyDisplay: scanout #%llu sample=%u/%u bbox=(%u,%u..%u,%u) colors=[0x%08x:%u 0x%08x:%u 0x%08x:%u 0x%08x:%u other=%u]\n",
          (unsigned long long)xferNum, nonblack, total, minx, miny, maxx, maxy,
          colors[0], counts[0], colors[1], counts[1], colors[2], counts[2], colors[3], counts[3], other);
}

bool firefly_get_gop(uintptr_t *va, uint32_t *w, uint32_t *h, uint64_t *row, uint64_t *len) {
    if (!gGopVa || !gGopW || !gGopH || gGopRowBytes < (uint64_t)gGopW * 4 || gGopLen < gGopRowBytes * gGopH) return false;
    if (va) *va = gGopVa;
    if (w) *w = gGopW;
    if (h) *h = gGopH;
    if (row) *row = gGopRowBytes;
    if (len) *len = gGopLen;
    return true;
}

void native_legacy_transfer_observed(IOReturn status, const void *request, uint64_t bytes) {
    native_legacy_transfers = native_legacy_transfers + 1;
    uint64_t n = native_legacy_transfers;
    if (n <= 5 || n == 20 || (n % 60) == 0 || status != kIOReturnSuccess) {
        IOLog("FireflyDisplay: transfer #%llu status=0x%x req=%p bytes=%llu\n",
              (unsigned long long)n, (unsigned)status, request, (unsigned long long)bytes);
        if (status == kIOReturnSuccess && (n <= 3 || n == 5 || n == 20 || n == 60 || n == 120 || (n % 240) == 0)) {
            firefly_sample_gop(n);
        }
    }
}

void native_legacy_copy_timing_observed(uint64_t ticks, uint64_t bytes) {
    (void)ticks; (void)bytes;
}

void native_legacy_retirement_observed(IOService *display) {
    (void)display;
    native_legacy_retirements = native_legacy_retirements + 1;
}

bool native_legacy_gpu_offer(void *display, IOMemoryDescriptor *memory, uint64_t stride, uint32_t width, uint32_t height, uint32_t format) {
    (void)display; (void)memory; (void)stride; (void)width; (void)height; (void)format;
    return false;
}

void native_legacy_gpu_fallback_observed(int status) {
    (void)status;
}

void native_legacy_vsync_observed(unsigned event, unsigned hz) {
    if (event == 4 || event == 5) {
        IOLog("FireflyDisplay: vsync event=%u hz=%u\n", event, hz);
    }
}

bool native_gpu_trace_enabled(void) { return false; }
void native_gpu_trace_record(uint32_t a, uint32_t b, uint64_t c, uint64_t d, uint64_t e, uint64_t f, uint64_t g, uint64_t h) {
    (void)a; (void)b; (void)c; (void)d; (void)e; (void)f; (void)g; (void)h;
}
extern "C" int mali_fence_take(uint64_t *entries, unsigned cap);
extern "C" int mali_fence_done(const uint64_t *entries, unsigned count);
extern "C" void mali_fence_describe(const uint64_t *entries, unsigned count);

static constexpr unsigned kMaliFenceCap = 24;
static uint64_t gMaliFenceEntries[3 * kMaliFenceCap] = {};
static uint32_t gMaliFenceSeq = 0;
static bool gMaliFenceWaiting = false;
static bool gMaliFenceSnapped = false;
static unsigned gMaliFenceCount = 0;
static uint64_t gMaliFenceStartAbs = 0;
static uint32_t gMaliFenceWaits = 0;
static uint32_t gMaliFenceTimeouts = 0;

bool native_adreno_fences_detail(uint32_t *submitted, uint32_t *retired, uint32_t *detail) {
    if (detail) { detail[0] = 0; detail[1] = 0; detail[2] = 0; }
    unsigned disableFence = 0;
    PE_parse_boot_argn("firefly-no-mali-fence", &disableFence, sizeof(disableFence));
    if (disableFence == 1) {
        if (submitted) *submitted = gMaliFenceSeq;
        if (retired) *retired = gMaliFenceSeq;
        return true;
    }

    if (!gMaliFenceWaiting) {
        const int n = mali_fence_take(gMaliFenceEntries, kMaliFenceCap);
        if (n == 0) {
            if (submitted) *submitted = gMaliFenceSeq;
            if (retired) *retired = gMaliFenceSeq;
            return true;
        }
        gMaliFenceWaiting = true;
        gMaliFenceStartAbs = mach_absolute_time();
        if (n == -1) {
            gMaliFenceSnapped = false;
            gMaliFenceCount = 0;
        } else {
            gMaliFenceSnapped = true;
            gMaliFenceCount = (n < 0) ? ~0u : static_cast<unsigned>(n);
        }
        if (submitted) *submitted = gMaliFenceSeq + 1;
        if (retired) *retired = gMaliFenceSeq;
        return true;
    }

    if (!gMaliFenceSnapped) {
        const int n = mali_fence_take(gMaliFenceEntries, kMaliFenceCap);
        if (n == 0) {
            gMaliFenceWaiting = false;
            ++gMaliFenceSeq;
            if (submitted) *submitted = gMaliFenceSeq;
            if (retired) *retired = gMaliFenceSeq;
            return true;
        }
        if (n != -1) {
            gMaliFenceSnapped = true;
            gMaliFenceCount = (n < 0) ? ~0u : static_cast<unsigned>(n);
        }
    }

    if (gMaliFenceSnapped) {
        const int done = mali_fence_done(gMaliFenceEntries, gMaliFenceCount);
        if (done == 1) {
            uint64_t ns = 0;
            absolutetime_to_nanoseconds(mach_absolute_time() - gMaliFenceStartAbs, &ns);
            ++gMaliFenceWaits;
            if (gMaliFenceWaits <= 5 || (gMaliFenceWaits % 120) == 0) {
                IOLog("FireflyVop: mali-fence #%u synced in %llu us (queues=%u timeouts=%u)\n",
                      gMaliFenceWaits, (unsigned long long)(ns / 1000ULL),
                      gMaliFenceCount == ~0u ? 99u : gMaliFenceCount, gMaliFenceTimeouts);
            }
            gMaliFenceWaiting = false;
            gMaliFenceSnapped = false;
            ++gMaliFenceSeq;
            if (submitted) *submitted = gMaliFenceSeq;
            if (retired) *retired = gMaliFenceSeq;
            return true;
        }
    }

    uint64_t ns = 0;
    absolutetime_to_nanoseconds(mach_absolute_time() - gMaliFenceStartAbs, &ns);
    if (ns >= 250000000ULL) {
        ++gMaliFenceTimeouts;
        if (gMaliFenceSnapped) mali_fence_describe(gMaliFenceEntries, gMaliFenceCount);
        gMaliFenceWaiting = false;
        gMaliFenceSnapped = false;
        ++gMaliFenceSeq;
        if (submitted) *submitted = gMaliFenceSeq;
        if (retired) *retired = gMaliFenceSeq;
        return true;
    }

    if (submitted) *submitted = gMaliFenceSeq + 1;
    if (retired) *retired = gMaliFenceSeq;
    return true;
}

bool native_adreno_fences(uint32_t *submitted, uint32_t *retired) {
    // Pure read-only telemetry query (called by NativeLegacyDisplay::note());
    // do not mutate the Mali fence state machine used by gpuWrote().
    if (submitted) *submitted = gMaliFenceWaiting ? (gMaliFenceSeq + 1) : gMaliFenceSeq;
    if (retired) *retired = gMaliFenceSeq;
    return true;
}
bool native_ufs_dpu_map(void *a, void *b, void *c, void *d) { (void)a; (void)b; (void)c; (void)d; return false; }
bool native_ufs_dpu_state(void *a, void *b) { (void)a; (void)b; return false; }

void native_legacy_display_probe(void) {
    if (displayStaticInitDone) return;
    displayStaticInitDone = true;

    int avStatus = OSKextLoadKextWithIdentifier("com.apple.iokit.IOAVFamily");
    int mfbStatus = OSKextLoadKextWithIdentifier("com.apple.iokit.IOMobileGraphicsFamily");
    IOLog("FireflyDisplay: early probe IOAVFamily=%d IOMobileGraphicsFamily=%d\n", avStatus, mfbStatus);
    if (mfbStatus != 0) return;

    void *handle = OSMetaClass::preModLoad(g_kernel_kmod_info.name);
    if (!handle) {
        IOLog("FireflyDisplay: preModLoad failed\n");
        return;
    }
    native_legacy_display_static_init();
    native_gop_presenter_static_init();
    OSReturn postStatus = OSMetaClass::postModLoad(handle);
    IOLog("FireflyDisplay: postModLoad=%d\n", (int)postStatus);
    if (postStatus != kOSReturnSuccess) return;

    PE_Video video = {};
    int vret = PE_current_console(&video);
    IOLog(([]() -> const char * { static const char __attribute__((section("__DATA_CONST,__const"))) s[] = "FireflyDisplay: PE_current_console ret=%d base=0x%lx %lux%lu depth=%lu row=%lu disp=%lu rot=%lu\n"; return s; }()),
          vret, video.v_baseAddr, video.v_width, video.v_height, video.v_depth, video.v_rowBytes, video.v_display, (unsigned long)video.v_rotate);
    if (vret || !video.v_baseAddr || !video.v_width || !video.v_height || video.v_depth != 32) return;

    IOService *display = native_legacy_display_allocate();
    if (!display) {
        IOLog("FireflyDisplay: allocate failed\n");
        return;
    }
    uint32_t sz = display->getMetaClass()->getClassSize();
    bool parentOk = display->metaCast("IOMobileFramebufferLegacy") && display->metaCast("IOMobileFramebuffer") && display->metaCast("IOService");
    bool initOk = display->init();
    IOLog("FireflyDisplay: alloc=%p size=0x%x parentOk=%d initOk=%d\n", display, sz, parentOk ? 1 : 0, initOk ? 1 : 0);
    if (initOk && parentOk) {
        pendingLegacyDisplay = display;
    } else {
        display->release();
    }
}

static void native_ethernet_late_probe(void) {
    if (ethernetInitDone) return;
    ethernetInitDone = true;
    uint32_t wantEth = 0;
    if (!PE_parse_boot_argn("ethernet", &wantEth, sizeof(wantEth)) || !wantEth) return;

    int netStatus = OSKextLoadKextWithIdentifier("com.apple.iokit.IONetworkingFamily");
    IOLog("FireflyNet: load IONetworkingFamily=%d\n", netStatus);
    if (netStatus != 0) return;

    void *handle = OSMetaClass::preModLoad(g_kernel_kmod_info.name);
    if (!handle) {
        IOLog("FireflyNet: preModLoad failed\n");
        return;
    }
    native_ethernet_static_init();
    OSReturn postStatus = OSMetaClass::postModLoad(handle);
    IOLog("FireflyNet: postModLoad=%d\n", (int)postStatus);
    if (postStatus != kOSReturnSuccess) return;

    IOService *parent = IOService::getResourceService();
    IOService *nub = new IOService;
    IOService *eth = native_ethernet_allocate();
    bool ok = false;
    if (parent && nub && eth && nub->init() && eth->init()) {
        nub->setName("ethernet0");
        static const uint8_t kBuiltIn = 1;
        OSData *bi = OSData::withBytes(&kBuiltIn, sizeof(kBuiltIn));
        if (bi) {
            nub->setProperty("built-in", bi);
            bi->release();
        }
        if (nub->attach(parent) && nub->start(parent)) {
            eth->setName("NativeEthernet");
            if (eth->attach(nub) && eth->start(nub)) {
                ok = true;
            } else {
                eth->detach(nub);
                nub->stop(parent);
                nub->detach(parent);
            }
        }
    }
    IOLog("FireflyNet: start ok=%d nub=%p eth=%p\n", ok ? 1 : 0, nub, eth);
    if (!ok) {
        OSSafeReleaseNULL(eth);
        OSSafeReleaseNULL(nub);
    }
}

void native_legacy_display_late_probe(void) {
    IOService *display = pendingLegacyDisplay;
    pendingLegacyDisplay = nullptr;
    if (display) {
        int surfStatus = OSKextLoadKextWithIdentifier("com.apple.iokit.IOSurface");
        OSDictionary *matching = IOService::serviceMatching("IOSurfaceRoot");
        IOService *surface = matching ? IOService::waitForMatchingService(matching, 5000000000ULL) : nullptr;
        bool surfaceFound = (surface != nullptr);
        OSSafeReleaseNULL(surface);
        OSSafeReleaseNULL(matching);

        PE_Video video = {};
        int vret = PE_current_console(&video);
        IOLog("FireflyDisplay: late probe IOSurface=%d root=%d console=%d base=0x%lx %lux%lu\n",
              surfStatus, surfaceFound ? 1 : 0, vret, video.v_baseAddr, video.v_width, video.v_height);
        if (surfStatus == 0 && surfaceFound && vret == 0 && video.v_baseAddr && video.v_width && video.v_height && video.v_depth == 32) {
            IOService *parent = IOService::getResourceService();
            IOService *nub = new IOService;
            IODeviceMemory *mem = IODeviceMemory::withRange(video.v_baseAddr, video.v_rowBytes * video.v_height);
            const OSObject *memObj = mem;
            OSArray *memArray = mem ? OSArray::withObjects(&memObj, 1) : nullptr;
            bool ok = false;
            bool dtAttached = false;
            bool probeOk = false;
            IORegistryEntry *dtParent = nullptr;
            if (parent && nub && memArray && nub->init()) {
                nub->setName("NativeGOPFramebuffer");
                nub->setDeviceMemory(memArray);
                if (nub->attach(parent) && nub->start(parent)) {
                    dtParent = IORegistryEntry::fromPath("/arm-io", gIODTPlane);
                    const char devType[] = "display-subsystem";
                    OSData *typeData = OSData::withBytes(devType, sizeof(devType));
                    if (dtParent && typeData && nub->setProperty("device_type", typeData)) {
                        nub->setName("gop-display", gIODTPlane);
                        dtAttached = nub->attachToParent(dtParent, gIODTPlane);
                    }
                    OSSafeReleaseNULL(typeData);
                    display->setName("AppleCLCD");
                    SInt32 score = 0;
                    probeOk = dtAttached && (display->probe(nub, &score) == display);
                    if (probeOk && display->attach(nub) && display->start(nub)) {
                        activeGOPNub = nub;
                        activeLegacyDisplay = display;
                        ok = true;
                        // Sequoia 15.8.3 IODisplay is abstract (alloc()==NULL); attach concrete AppleDisplay subclass for CoreDisplay EDID/ContainerID.
                        OSReturn gfxLoad = OSKextLoadKextWithIdentifier("com.apple.iokit.IOGraphicsFamily");
                        OSObject *dispObj = (gfxLoad == kOSReturnSuccess || gfxLoad == kOSKextReturnStartStopError)
                            ? OSMetaClass::allocClassWithName("AppleDisplay") : nullptr;
                        IOService *dispSvc = OSDynamicCast(IOService, dispObj);
                        OSData *edid = OSDynamicCast(OSData, display->getProperty("NativeDisplayEDID"));
                        bool edidAttached = false;
                        if (dispSvc && edid && edid->getLength() >= 12 && dispSvc->init()) {
                            const uint8_t *b = static_cast<const uint8_t *>(edid->getBytesNoCopy());
                            dispSvc->setProperty("IODisplayEDID", edid);
                            dispSvc->setProperty("DisplayVendorID", (unsigned long long)((b[8] << 8) | b[9]), 32);
                            dispSvc->setProperty("DisplayProductID", (unsigned long long)(b[10] | (b[11] << 8)), 32);
                            dispSvc->setProperty("DisplaySerialNumber", 0xfd626d62ULL, 32); // match CGSDisplayStatusQuery(1, 0xd) for SPDisplaysReporter
                            if (OSDictionary *names = OSDictionary::withCapacity(1)) {
                                if (OSString *enName = OSString::withCString("Firefly HDMI0 1080p60")) {
                                    names->setObject("en_US", enName);
                                    enName->release();
                                }
                                dispSvc->setProperty("DisplayProductName", names);
                                names->release();
                            }
                            dispSvc->setName("NativeDisplay");
                            edidAttached = dispSvc->attach(display);
                            if (edidAttached) dispSvc->registerService();
                        }
                        IOLog("FireflyDisplay: AppleDisplay attached=%d (kext=%d obj=%p edid=%p)\n",
                              edidAttached ? 1 : 0, (int)gfxLoad, dispObj, edid);
                        OSSafeReleaseNULL(dispObj);
                    } else {
                        display->detach(nub);
                        if (dtAttached && dtParent) nub->detachFromParent(dtParent, gIODTPlane);
                        nub->stop(parent);
                        nub->detach(parent);
                    }
                }
            }
            OSSafeReleaseNULL(dtParent);
            IOLog("FireflyDisplay: late start dt=%d probe=%d ok=%d nub=%p display=%p\n",
                  dtAttached ? 1 : 0, probeOk ? 1 : 0, ok ? 1 : 0, nub, display);
            OSSafeReleaseNULL(memArray);
            OSSafeReleaseNULL(mem);
            if (!ok) {
                OSSafeReleaseNULL(nub);
                display->release();
            }
        } else {
            display->release();
        }
    }

    firefly_gmac1_start();
    mali_start();
    // Publish native macOS System Information metadata for Hardware (SPHardwareDataType)
    // on IOPlatformExpertDevice (plat->getProvider()) and Arm Mali-G610 MC4 GPU (SPDisplaysDataType)
    // via a registered 'sgx' parent node carrying device_type='display', model, gpu-core-count & VRAM.
    if (IOService *plat = IOService::getPlatform()) {
        if (IOService *platDev = plat->getProvider()) {
            platDev->setProperty("IOPlatformSerialNumber", "FFRK3588S008");
            platDev->setProperty("ProvisioningUniqueDeviceID", "00003588-000800FF35880008");
            if (OSData *mn = OSData::withBytes("ROC-RK3588S-PC V12", 19)) {
                platDev->setProperty("model-number", mn);
                mn->release();
            }
            if (OSData *bid = OSData::withBytes("ROC-RK3588S-PC-V12", 19)) {
                platDev->setProperty("board-id", bid);
                bid->release();
            }
        }
        if (IORegistryEntry *cpusNode = IORegistryEntry::fromPath("/cpus", gIODTPlane)) {
            const uint32_t pCores = 4u, eCores = 4u;
            if (OSData *pd = OSData::withBytes(&pCores, 4)) { cpusNode->setProperty("p-core-count", pd); pd->release(); }
            if (OSData *ed = OSData::withBytes(&eCores, 4)) { cpusNode->setProperty("e-core-count", ed); ed->release(); }
            cpusNode->release();
        }
        // Populate IODeviceTree:/product/udid-version = 2 so MobileGestalt derives a real
        // %08llX-%016llX ProvisioningUniqueDeviceID / UniqueDeviceID from chip-id & unique-chip-id.
        if (IORegistryEntry *prodNode = IORegistryEntry::fromPath("/product", gIODTPlane)) {
            const uint32_t udidVer = 2u;
            if (OSData *uv = OSData::withBytes(&udidVer, 4)) { prodNode->setProperty("udid-version", uv); uv->release(); }
            prodNode->release();
        }
        // Populate IODeviceTree:/chosen dram-type/dram-vendor (SPMemoryReporter reads /chosen)
        // and IODeviceTree:/memory for full hardware LPDDR4 type & vendor reporting.
        if (IORegistryEntry *chosenNode = IORegistryEntry::fromPath("/chosen", gIODTPlane)) {
            if (OSData *dt = OSData::withBytes("LPDDR4", 6))           { chosenNode->setProperty("dram-type", dt); dt->release(); }
            if (OSData *dv = OSData::withBytes("Rockchip 64-bit", 15)) { chosenNode->setProperty("dram-vendor", dv); dv->release(); }
            chosenNode->release();
        }
        if (IORegistryEntry *memNode = IORegistryEntry::fromPath("/memory", gIODTPlane)) {
            if (OSData *dt = OSData::withBytes("LPDDR4", 6))           { memNode->setProperty("dram-type", dt); dt->release(); }
            if (OSData *dv = OSData::withBytes("Rockchip 64-bit", 15)) { memNode->setProperty("dram-vendor", dv); dv->release(); }
            memNode->release();
        } else if (IORegistryEntry *dtRoot = IORegistryEntry::fromPath("/", gIODTPlane)) {
            if (IOService *mn = new IOService) {
                if (mn->init()) {
                    mn->setName("memory", gIODTPlane);
                    if (OSData *dt = OSData::withBytes("LPDDR4", 6))           { mn->setProperty("dram-type", dt); dt->release(); }
                    if (OSData *dv = OSData::withBytes("Rockchip 64-bit", 15)) { mn->setProperty("dram-vendor", dv); dv->release(); }
                    (void)mn->attachToParent(dtRoot, gIODTPlane);
                }
                mn->release();
            }
            dtRoot->release();
        }
        // Populate IODeviceTree:/efi/platform for SPPlatformReporter and remoted.
        IORegistryEntry *efiPlatExisting = IORegistryEntry::fromPath("/efi/platform", gIODTPlane);
        if (efiPlatExisting) {
            efiPlatExisting->release();
        } else if (IORegistryEntry *dtRoot = IORegistryEntry::fromPath("/", gIODTPlane)) {
            IORegistryEntry *efiNode = IORegistryEntry::fromPath("/efi", gIODTPlane);
            if (!efiNode) {
                if (IOService *en = new IOService) {
                    if (en->init()) {
                        en->setName("efi", gIODTPlane);
                        if (en->attachToParent(dtRoot, gIODTPlane)) efiNode = en;
                        else en->release();
                    } else {
                        en->release();
                    }
                }
            }
            if (efiNode) {
                if (IOService *ep = new IOService) {
                    if (ep->init()) {
                        ep->setName("platform", gIODTPlane);
                        if (OSData *ct = OSData::withBytes("Mini", 4))                { ep->setProperty("chassis-type", ct); ct->release(); }
                        if (OSData *md = OSData::withBytes("ROC-RK3588S-PC V12", 18)) { ep->setProperty("Model", md); md->release(); }
                        if (OSData *sn = OSData::withBytes("FFRK3588S008", 12))       { ep->setProperty("SystemSerialNumber", sn); sn->release(); }
                        (void)ep->attachToParent(efiNode, gIODTPlane);
                    }
                    ep->release();
                }
                efiNode->release();
            }
            dtRoot->release();
        }
        // Ensure IOUSBHostFamily is loaded so USB/BT kexts resolve host types cleanly.
        (void)OSKextLoadKextWithIdentifier("com.apple.iokit.IOUSBHostFamily");
        IOService *agxSvc = nullptr;
        if (OSIterator *it = plat->getChildIterator(gIOServicePlane)) {
            while (IORegistryEntry *ch = OSDynamicCast(IORegistryEntry, it->getNextObject())) {
                if (ch->metaCast("IOAccelerator") || strcmp(ch->getName(), "AGXAccelerator") == 0) {
                    agxSvc = OSDynamicCast(IOService, ch);
                    if (agxSvc) agxSvc->retain();
                    break;
                }
            }
            it->release();
        }
        if (IOService *sgx = new IOService) {
            if (sgx->init()) {
                sgx->setName("sgx");
                const uint32_t gpuCores = 4u, vendId = 0x13b5u, devId = 0xa867u;
                const uint8_t builtIn = 1u;
                if (OSData *d = OSData::withBytes("sgx", 4))               { sgx->setProperty("device_type", d); d->release(); }
                if (OSData *d = OSData::withBytes("Arm Mali-G610 MC4", 18)){ sgx->setProperty("model", d); d->release(); }
                if (OSData *d = OSData::withBytes("ARM", 4))               { sgx->setProperty("vendor-name", d); d->release(); }
                if (OSData *d = OSData::withBytes("Arm Mali-G610 MC4", 18)){ sgx->setProperty("device-name", d); d->release(); }
                if (OSData *d = OSData::withBytes(&gpuCores, 4))           { sgx->setProperty("gpu-core-count", d); d->release(); }
                if (OSData *d = OSData::withBytes(&vendId, 4))             { sgx->setProperty("vendor-id", d); d->release(); }
                if (OSData *d = OSData::withBytes(&devId, 4))              { sgx->setProperty("device-id", d); d->release(); }
                if (OSData *d = OSData::withBytes(&builtIn, 1))            { sgx->setProperty("built-in", d); d->release(); }
                uint32_t poolMib = 512u;
                PE_parse_boot_argn("mali-pool", &poolMib, sizeof(poolMib));
                if (!poolMib) poolMib = 512u;
                const uint64_t vramBytes = static_cast<uint64_t>(poolMib) << 20;
                sgx->setProperty("VRAM,totalMB", static_cast<uint64_t>(poolMib), 32);
                sgx->setProperty("IOFBMemorySize", vramBytes, 32);
                sgx->setProperty("MetalPluginName", "NativeMaliMetal");
                sgx->setProperty("MetalPluginClassName", "NativeMaliMetalDevice");
                if (sgx->attach(plat)) {
                    if (IORegistryEntry *armIo = IORegistryEntry::fromPath("/arm-io", gIODTPlane)) {
                        sgx->setName("sgx", gIODTPlane);
                        (void)sgx->attachToParent(armIo, gIODTPlane);
                        armIo->release();
                    }
                    sgx->registerService();
                    if (agxSvc) {
                        const uint32_t gpuVend = 0x13b5u, gpuDev = 0xa867u;
                        agxSvc->setProperty("model", "Arm Mali-G610 MC4");
                        agxSvc->setProperty("vendor-name", "ARM");
                        agxSvc->setProperty("device-name", "Arm Mali-G610 MC4");
                        if (OSData *vd = OSData::withBytes(&gpuVend, 4)) { agxSvc->setProperty("vendor-id", vd); vd->release(); }
                        if (OSData *dd = OSData::withBytes(&gpuDev, 4))  { agxSvc->setProperty("device-id", dd); dd->release(); }
                        agxSvc->setProperty("gpu-core-count", 4ULL, 32);
                        agxSvc->setProperty("VRAM,totalMB", static_cast<uint64_t>(poolMib), 32);
                        agxSvc->setProperty("IOFBMemorySize", vramBytes, 32);
                        if (agxSvc->attach(sgx)) {
                            agxSvc->detach(plat);
                        }
                    }
                }
            }
            sgx->release();
        }
        OSSafeReleaseNULL(agxSvc);
    }
    firefly_usb_adb_start();
    firefly_hid_late_probe();
    firefly_sensors_start();
    rk3588_dvfs_start();
    firefly_trng_start();
    firefly_usb_host_start();
    firefly_npu_start();
    firefly_rga_start();
    firefly_vpu_start();
    firefly_jpegd_start();
    firefly_dma_start();
    firefly_rga2_start();
    firefly_iep_start();
    firefly_venc_start();
    firefly_vdec_start();
    firefly_av1d_start();
    firefly_wireless_start();
    firefly_audio_start();
    firefly_pciesata_start();
    firefly_sdmmc_start();
    firefly_spdif_start();
    firefly_vdpu121_start();
    firefly_typecdp_start();
    firefly_vi_start();
    firefly_boardio_start();
    firefly_fabric_start();
    firefly_nocqos_start();
    firefly_iommu_start();
    firefly_pmucru_start();
    firefly_gicphy_start();
    firefly_emmcphy_start();
    firefly_sramcpu_start();
    firefly_vodphy_start();
    firefly_vopusb_start();
    firefly_gpuaud_start();
    firefly_pvtmcap_start();
    firefly_mipivi64_start();
    firefly_usbsys64_start();
    firefly_phpaud64_start();
    firefly_crupll64_start();
    firefly_pinnoc64_start();
    firefly_gictmr64_start();
}
}

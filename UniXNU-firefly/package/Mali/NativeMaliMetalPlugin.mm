// SPDX-License-Identifier: MIT
// macOS Sequoia (arm64e) Mali-G610 Metal plugin:
//   IOAccelerator (AGXAccelerator) -> MetalPluginName=NativeMaliMetal ->
//   /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/NativeMaliMetal ->
//   NativeMaliMetalDevice (subclass of IOGPUMetalDevice) ->
//   NativeBridgeMetalFrontend (metal2vulkan) -> PanVK (libvulkan_panfrost.dylib) -> MaliService
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <IOKit/IOKitLib.h>
#include <dlfcn.h>
#include <errno.h>
#include <mach-o/dyld.h>
#include <os/log.h>
#include <pthread.h>
#include <pwd.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>

#include "NativeRenderServer.h"
#include "NativeBridgeMetalFrontend.h"
#include <initializer_list>
#include "IOGPUMetalDeviceShim.h"
#include "mali_uapi.h"

/* FIREFLY_DC_CIVAC_FLUSH */
#include <mach/mach.h>
#include <algorithm>
extern "C" int sandbox_check(pid_t pid, const char *operation, int type, ...);

extern "C" void sys_dcache_flush(void *start, size_t length) {
    const size_t line = 64;
    uintptr_t from = (uintptr_t)start;
    const uintptr_t to = from + length;
    while (from < to) {
        vm_address_t address = from;
        vm_size_t size = 0;
        vm_region_basic_info_data_64_t info;
        mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
        mach_port_t object = MACH_PORT_NULL;
        if (vm_region_64(mach_task_self(), &address, &size, VM_REGION_BASIC_INFO_64,
                         (vm_region_info_t)&info, &count, &object) != KERN_SUCCESS || address >= to)
            break;
        const uintptr_t end = std::min<uintptr_t>(to, (uintptr_t)address + size);
        if (info.protection & VM_PROT_WRITE) {
            for (uintptr_t p = std::max<uintptr_t>(from, (uintptr_t)address) & ~(uintptr_t)(line - 1);
                 p < end; p += line) {
                __asm__ volatile("dc civac, %0" : : "r"(p) : "memory");
            }
        }
        from = (uintptr_t)address + size;
    }
    __asm__ volatile("dsb sy" : : : "memory");
}

@interface IOGPUMetalDevice : NSObject
@end

@interface NativeMaliMetalDevice : IOGPUMetalDevice
- (id)initWithAcceleratorPort:(unsigned)port;
@end

namespace {

// Deny non-GUI background analysis, indexing, conference, and widget daemons so they do not
// unnest 64 MiB of DYLD shared cache or wire Mali contexts/tiler heaps on 4064 MiB RAM,
// while preserving full Metal hardware acceleration for WindowServer, Aqua UI/SwiftUI agents, and apps.
static bool shouldOpenMaliDevice(bool server) {
    if (server) return true;
    if (const char *force = getenv("FIREFLY_MALI_ALLOW"); force && strcmp(force, "1") == 0)
        return true;
    if (const char *deny = getenv("FIREFLY_MALI_ALLOW"); deny && strcmp(deny, "0") == 0)
        return false;

    const char *prog = getprogname();
    if (!prog || !prog[0]) return false;

    static const char *const kShellAllow[] = {
        "WindowServer", "SecurityAgent", "loginwindow",
        "Dock", "com.apple.dock.extra", "Finder", "SystemUIServer", "ControlCenter",
        "WallpaperAgent", "gpu-test",
    };
    for (const char *ok : kShellAllow) {
        if (strcmp(prog, ok) == 0) return true;
    }

    if (strcmp(prog, "KeyboardSetupAssistant") == 0 || strncmp(prog, "KeyboardSetupAss", 16) == 0)
        return false;

    char execPath[1024] = {};
    uint32_t execSize = sizeof(execPath);
    if (_NSGetExecutablePath(execPath, &execSize) == 0) {
        if (strstr(execPath, ".appex/") || strstr(execPath, ".xpc/"))
            return false;
        if (strncmp(execPath, "/Applications/", 14) == 0 ||
            strncmp(execPath, "/System/Applications/", 21) == 0 ||
            strncmp(execPath, "/Users/", 7) == 0 ||
            strncmp(execPath, "/usr/local/", 11) == 0 ||
            strncmp(execPath, "/tmp/", 5) == 0 ||
            strncmp(execPath, "/private/tmp/", 13) == 0) {
            return true;
        }
    }
    return false;
}

static bool probeSharedUserCacheDir(char *out, size_t cap) {
    out[0] = '\0';
    if (getuid() < 500) return false;
    const struct passwd *pw = getpwuid(getuid());
    if (!pw || !pw->pw_dir || !pw->pw_dir[0]) return false;
    char rootDir[512] = {};
    snprintf(rootDir, sizeof(rootDir), "%s/Library/Caches/org.unixnu.metal", pw->pw_dir);
    if (sandbox_check(getpid(), nullptr, 0) == 1) {
        char probe[560] = {};
        snprintf(probe, sizeof(probe), "%s/.write-probe", rootDir);
        if (sandbox_check(getpid(), "file-write-create", 1 | 0x40000000, probe) != 0)
            return false;
    }
    mkdir(rootDir, 0700);
    struct stat st = {};
    if (lstat(rootDir, &st) != 0 || !S_ISDIR(st.st_mode) || st.st_uid != getuid() || (st.st_mode & 0022))
        return false;
    snprintf(out, cap, "%s/", rootDir);
    return true;
}

static io_connect_t gLogConn = MACH_PORT_NULL;
static pthread_mutex_t gLogMu = PTHREAD_MUTEX_INITIALIZER;

static void mlog(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void mlog(const char *fmt, ...) {
    char msg[196];
    va_list ap;
    va_start(ap, fmt);
    int n = snprintf(msg, sizeof(msg), "[%s:%d] ", getprogname(), (int)getpid());
    if (n > 0 && (size_t)n < sizeof(msg)) {
        vsnprintf(msg + n, sizeof(msg) - (size_t)n, fmt, ap);
    }
    va_end(ap);
    msg[sizeof(msg) - 1] = '\0';

    fprintf(stderr, "NativeMaliMetal: %s\n", msg);
    os_log(OS_LOG_DEFAULT, "NativeMaliMetal: %{public}s", msg);

    pthread_mutex_lock(&gLogMu);
    if (gLogConn == MACH_PORT_NULL) {
        io_service_t svc = IOServiceGetMatchingService(MACH_PORT_NULL, IOServiceMatching(MALI_SERVICE));
        if (svc != MACH_PORT_NULL) {
            IOServiceOpen(svc, mach_task_self(), 0, &gLogConn);
            IOObjectRelease(svc);
        }
    }
    if (gLogConn != MACH_PORT_NULL) {
        mali_log_in in = {};
        strlcpy(in.text, msg, sizeof(in.text));
        IOConnectCallStructMethod(gLogConn, MALI_LOG, &in, sizeof(in), nullptr, nullptr);
    }
    pthread_mutex_unlock(&gLogMu);
}

static bool bundleMacOSDir(char *out, size_t size) {
    Dl_info info = {};
    if (!dladdr(reinterpret_cast<const void *>(&bundleMacOSDir), &info) || !info.dli_fname)
        return false;
    strlcpy(out, info.dli_fname, size);
    char *slash = strrchr(out, '/');
    if (!slash) return false;
    *slash = '\0';
    return true;
}

static void missingSelector(const char *cls, const char *sel) {
    mlog("missing %s %s", cls ? cls : "?", sel ? sel : "?");
}

static void *statusThread(void *) {
    for (int i = 0; i < 24; ++i) {
        sleep(5);
        char status[160] = {};
        native_bridge_metal_status(status, sizeof(status));
        char prob[120] = {};
        uint64_t probs = native_bridge_metal_first_problem(prob, sizeof(prob));
        if (probs && prob[0]) {
            mlog("status(%ds): %s | prob(%llu): %s", (i + 1) * 5, status, (unsigned long long)probs, prob);
        } else {
            mlog("status(%ds): %s", (i + 1) * 5, status);
        }
    }
    return nullptr;
}

static id openMaliDevice(unsigned port) {
    const bool server = nativeIsRenderServer();
    if (!shouldOpenMaliDevice(server)) {
        return nil;
    }

    static id gDevice = nil;
    static pthread_mutex_t gInitMu = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&gInitMu);
    if (gDevice) {
        id ret = gDevice;
        pthread_mutex_unlock(&gInitMu);
        return ret;
    }

    const uint64_t t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000ULL;
    mlog("init port=%#x server=%d euid=%u", port, (int)server, (unsigned)geteuid());

    char dir[512] = {}, icd[640] = {};
    if (!bundleMacOSDir(dir, sizeof(dir))) {
        mlog("no bundle dir");
        pthread_mutex_unlock(&gInitMu);
        return nil;
    }
    snprintf(icd, sizeof(icd), "%s/libvulkan_panfrost.dylib", dir);
    if (access(icd, R_OK) != 0) {
        mlog("no PanVK at %s errno=%d", icd, errno);
        pthread_mutex_unlock(&gInitMu);
        return nil;
    }

    IOObjectRetain(port);
    uint64_t registryID = 0;
    IORegistryEntryGetRegistryEntryID(port, &registryID);

    setenv("CA_DISABLE_FRAMEBUFFER_COMPRESSION", "1", 1);
    setenv("CA_DISPLAY_EDR_HEADROOM", "1", 1);
    setenv("CA_FP16_MIN_HEADROOM", "1e30", 1);
    setenv("CA_ALLOW_EDR_MIRRORING", "0", 1);
    CFPreferencesSetAppValue(CFSTR("CAEnableFramebufferCompression"), kCFBooleanFalse, kCFPreferencesCurrentApplication);
    CFPreferencesSetAppValue(CFSTR("CAEnableIOSurfaceCompression"), kCFBooleanFalse, kCFPreferencesCurrentApplication);

    const uint64_t tDl0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000ULL;
    void *h = dlopen(icd, RTLD_LAZY | RTLD_LOCAL);
    const uint64_t tDl1 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000ULL;
    if (!h) {
        mlog("dlopen PanVK FAILED (%llu ms): %s", (unsigned long long)(tDl1 - tDl0), dlerror() ?: "?");
        pthread_mutex_unlock(&gInitMu);
        return nil;
    }
    mlog("dlopen PanVK OK (%llu ms)", (unsigned long long)(tDl1 - tDl0));

    char candidates[6][512] = {};
    probeSharedUserCacheDir(candidates[0], sizeof(candidates[0]) - 32);
    if (!confstr(_CS_DARWIN_USER_CACHE_DIR, candidates[1], sizeof(candidates[1]) - 32)) candidates[1][0] = 0;
    if (!confstr(_CS_DARWIN_USER_TEMP_DIR, candidates[2], sizeof(candidates[2]) - 32)) candidates[2][0] = 0;
    strlcpy(candidates[3], "/tmp/", sizeof(candidates[3]));
    strlcpy(candidates[4], "/private/var/tmp/", sizeof(candidates[4]));
    if (const struct passwd *pw = getpwuid(getuid()); pw && pw->pw_dir && pw->pw_dir[0]) {
        snprintf(candidates[5], sizeof(candidates[5]) - 32, "%s/Library/Caches/", pw->pw_dir);
    }

    id device = nil;
    const unsigned order[] = {0, 1, 2, 5, 3, 4};
    for (unsigned idx : order) {
        if (device || !candidates[idx][0]) continue;
        char cdir[560];
        if (idx == 0) {
            snprintf(cdir, sizeof(cdir), "%sm2v-shared", candidates[idx]);
        } else {
            snprintf(cdir, sizeof(cdir), "%sm2v-%s", candidates[idx], getprogname());
        }
        mkdir(cdir, 0700);
        if (access(cdir, W_OK) != 0) continue;
        char panvkCache[592];
        snprintf(panvkCache, sizeof(panvkCache), "%s/panvk", cdir);
        mkdir(panvkCache, 0700);
        if (access(panvkCache, W_OK) == 0) {
            setenv("MESA_SHADER_CACHE_DIR", panvkCache, 1);
        }
        mlog("opening bridge regID=%#llx cache=%s", (unsigned long long)registryID, cdir);
        @try {
            device = native_bridge_metal_open(icd, cdir, registryID, missingSelector);
        } @catch (NSException *ex) {
            mlog("bridge threw: %s", ex.reason.UTF8String ?: "?");
            device = nil;
        }
    }
    if (!device) {
        setenv("METAL2VULKAN_SHADER_CACHE_OPTIONAL", "1", 1);
        mlog("retrying bridge without shader cache");
        @try {
            device = native_bridge_metal_open(icd, "/tmp/m2v-nocache", registryID, missingSelector);
        } @catch (NSException *ex) {
            mlog("bridge fallback threw: %s", ex.reason.UTF8String ?: "?");
            device = nil;
        }
    }

    if (device) {
        iogpu::install(device, port);
        native_bridge_metal_problem_hook = [](const char *p) {
            mlog("first problem: %s", p ? p : "?");
        };
        gDevice = device;
        mlog("READY (%llu ms) class=%s",
             (unsigned long long)(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000ULL - t0),
             object_getClassName(device));
        if (server) {
            pthread_t th;
            if (pthread_create(&th, nullptr, statusThread, nullptr) == 0)
                pthread_detach(th);
        }
    } else {
        mlog("FAILED to create Metal device (%llu ms)",
             (unsigned long long)(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000ULL - t0));
    }

    pthread_mutex_unlock(&gInitMu);
    return device;
}

}  // namespace

@implementation NativeMaliMetalDevice
- (id)initWithAcceleratorPort:(unsigned)port {
    // CRITICAL ARC SAFETY: Always retain self in kept BEFORE any early nil return!
    // -[IOGPUMetalDevice dealloc] dereferences superclass state that is never initialized
    // without super init, causing SIGSEGV (rv=0xb) if ARC releases self on a nil return.
    static NSMutableArray *kept = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ kept = [NSMutableArray array]; });
    @synchronized(kept) { [kept addObject:self]; }
    if (!port) return nil;
    const bool server = nativeIsRenderServer();
    if (!shouldOpenMaliDevice(server)) return nil;
    return openMaliDevice(port);
}
@end

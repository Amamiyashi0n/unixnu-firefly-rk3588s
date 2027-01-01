// SPDX-License-Identifier: MIT
// macOS Sequoia (arm64e) Mali-G610 Metal-over-Vulkan plugin:
//   IOAccelerator (AGXAccelerator) -> MetalPluginName=NativeMaliMetal ->
//   /Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/NativeMaliMetal ->
//   NativeMaliMetalDevice (subclass of IOGPUMetalDevice) ->
//   NativeBridgeMetalFrontend (metal2vulkan) -> PanVK (libvulkan_panfrost.dylib) -> MaliService
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <IOKit/IOKitLib.h>
#include <ctype.h>
#include <dlfcn.h>
#include <errno.h>
#include <mach-o/dyld.h>
#include <objc/runtime.h>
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
extern "C" const char *nmb_last_error(void);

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

static bool bootArgValue(const char *key, char *out, size_t cap) {
    if (!key || !out || !cap) return false;
    out[0] = '\0';
    char args[1024] = {};
    size_t sz = sizeof(args) - 1;
    if (sysctlbyname("kern.bootargs", args, &sz, nullptr, 0) != 0) return false;
    const size_t klen = strlen(key);
    for (const char *p = args; *p;) {
        while (*p && isspace((unsigned char)*p)) ++p;
        if (!*p) break;
        const char *end = p;
        while (*end && !isspace((unsigned char)*end)) ++end;
        if ((size_t)(end - p) > klen + 1 && strncmp(p, key, klen) == 0 && p[klen] == '=') {
            const size_t vlen = std::min<size_t>((size_t)(end - (p + klen + 1)), cap - 1);
            memcpy(out, p + klen + 1, vlen);
            out[vlen] = '\0';
            return true;
        }
        p = end;
    }
    return false;
}

// Enable Mali-G610 Vulkan/Metal hardware acceleration across WindowServer, WallpaperVideoExtension,
// WallpaperSequoiaExtension, VTDecoderXPCService, Aqua UI/SwiftUI components, widgets, apps, and CLI tools.
// Only pure headless non-rendering indexing/Siri/ML background daemons are skipped.
static bool shouldOpenMaliDevice(bool server) {
    if (server) return true;
    if (const char *force = getenv("FIREFLY_MALI_ALLOW"); force && strcmp(force, "1") == 0)
        return true;
    if (const char *deny = getenv("FIREFLY_MALI_ALLOW"); deny && strcmp(deny, "0") == 0)
        return false;

    const char *prog = getprogname();
    if (!prog || !prog[0]) return false;

    static const char *const kDenyExact[] = {
        "KeyboardSetupAssistant",
        "mds", "mds_stores", "visiond", "parsecd", "suggestd", "triald",
        "financed", "tipsd", "weatherd", "routined", "passd",
        "rapportd", "aneuserd", "mil2ane", "sirittsd", "akd", "cloudd", "avconferenced",
    };
    for (const char *ex : kDenyExact) {
        if (strcmp(prog, ex) == 0) return false;
    }
    static const char *const kDenyPrefixes[] = {
        "KeyboardSetupAss", "Installer Progre", "mediaanalysisd", "photoanalysisd",
        "photolibraryd", "cloudphotod", "intelligenceplat", "knowledgeconstru",
        "naturallanguaged", "contextualunders", "proactiveeventtr", "generativeexperi",
        "modelmanagerd", "assistantd", "siriknowledged", "siriactionsd", "parsec-fbf",
        "BiomeAgent", "biomesyncd", "duetexpertd", "coreduetd",
        "mdworker", "corespotlightd", "spotlightknowled",
        "amsengagementd", "searchpartyd", "ScreenTime",
    };
    for (const char *pfx : kDenyPrefixes) {
        if (strncmp(prog, pfx, strlen(pfx)) == 0) return false;
    }
    return true;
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

    static int sStderr = -1;
    if (sStderr < 0) sStderr = (getenv("FIREFLY_MALI_LOG") != nullptr) ? 1 : 0;
    if (sStderr || strstr(msg, "missing ") || strstr(msg, "FAIL") || strstr(msg, "ERROR") || strstr(msg, "threw")) {
        fprintf(stderr, "NativeMaliMetal: %s\n", msg);
    }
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

static void extractTelemetryLine(const char *table, const char *prefix, char *out, size_t cap) {
    out[0] = '\0';
    if (!table || !prefix) return;
    const size_t plen = strlen(prefix);
    for (const char *p = table; *p;) {
        const char *nl = strchr(p, '\n');
        const size_t len = nl ? (size_t)(nl - p) : strlen(p);
        if (len >= plen && strncmp(p, prefix, plen) == 0) {
            const size_t cp = std::min<size_t>(len, cap - 1);
            memcpy(out, p, cp);
            out[cp] = '\0';
            return;
        }
        if (!nl) break;
        p = nl + 1;
    }
}

static void *statusThread(void *arg) {
    const bool server = (arg != nullptr);
    const unsigned sleepSec = server ? 10 : 15;
    const int maxTicks = server ? 36 : 16;
    char lastStatus[160] = {};
    char lastYc[140] = {};
    static thread_local char telem[6144];
    for (int i = 0; i < maxTicks; ++i) {
        sleep(sleepSec);
        char status[160] = {};
        native_bridge_metal_status(status, sizeof(status));
        if (char *bar = strstr(status, " native-metal:")) *bar = 0;
        if (char *bar2 = strstr(status, " | ")) *bar2 = 0;
        if (!server && strncmp(status, "c0/", 3) == 0 && strstr(status, " p0 ") != nullptr)
            continue;
        if (!server && strcmp(status, lastStatus) == 0)
            continue;
        strlcpy(lastStatus, status, sizeof(lastStatus));

        uint64_t ws[10] = {};
        native_bridge_metal_work_stats(ws);
        char ycLine[140] = {};
        const size_t tlen = native_bridge_metal_telemetry(telem, sizeof(telem) - 1);
        telem[tlen < sizeof(telem) ? tlen : sizeof(telem) - 1] = '\0';
        extractTelemetryLine(telem, "YC ", ycLine, sizeof(ycLine));

        char prob[96] = {};
        uint64_t probs = native_bridge_metal_first_problem(prob, sizeof(prob));
        if (probs && prob[0]) {
            mlog("vk(%us): %s vkpipe=%llu/%llums hit=%llu/%llu | prob(%llu): %s",
                 (i + 1) * sleepSec, status,
                 (unsigned long long)ws[0], (unsigned long long)(ws[1] / 1000ULL),
                 (unsigned long long)ws[7], (unsigned long long)ws[8],
                 (unsigned long long)probs, prob);
        } else {
            mlog("vk(%us): %s vkpipe=%llu/%llums hit=%llu/%llu",
                 (i + 1) * sleepSec, status,
                 (unsigned long long)ws[0], (unsigned long long)(ws[1] / 1000ULL),
                 (unsigned long long)ws[7], (unsigned long long)ws[8]);
        }
        if (ycLine[0] && strcmp(ycLine, lastYc) != 0) {
            strlcpy(lastYc, ycLine, sizeof(lastYc));
            char ncLine[140] = {};
            char peLine[140] = {};
            extractTelemetryLine(telem, "N no-copy ", ncLine, sizeof(ncLine));
            extractTelemetryLine(telem, "PE ", peLine, sizeof(peLine));
            mlog("vk-ycbcr(%us): %s | %s | %s", (i + 1) * sleepSec, ycLine, ncLine, peLine);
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
    const char *progFlow = getprogname();
    const char *flowDefault = (progFlow && strcmp(progFlow, "com.apple.WebKit.GPU") == 0) ? "6" : "7";
    setenv("NATIVE_METAL_FLOW", flowDefault, 0);
    setenv("METAL2VULKAN_SPLIT_VERTS", "120000", 0);
    setenv("NATIVE_METAL_YCBCR_PLANES", "1", 0);
    setenv("METAL2VULKAN_LOG_PIPELINES", "1", 0);
    char barg[64] = {};
    if (bootArgValue("mali-epri", barg, sizeof(barg)))
        setenv("NATIVE_METAL_ENCODE_PRIORITY", barg, 0);
    if (bootArgValue("mali-aflush", barg, sizeof(barg)))
        setenv("NATIVE_METAL_ASYNC_FLUSH", barg, 0);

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

    const bool isSandboxed = (sandbox_check(getpid(), nullptr, 0) == 1);
    auto sandboxAllowsDir = [isSandboxed](const char *dirPath) -> bool {
        if (!dirPath || !dirPath[0]) return false;
        if (!isSandboxed) return true;
        char probe[580] = {};
        snprintf(probe, sizeof(probe), "%s/.m2v-probe", dirPath);
        if (sandbox_check(getpid(), "file-write-create", 1 | 0x40000000, dirPath) == 0 ||
            sandbox_check(getpid(), "file-write-create", 1 | 0x40000000, probe) == 0) {
            return true;
        }
        /* Resolve /var -> /private/var symlink on parent directory for seatbelt matching. */
        char parent[512] = {};
        strlcpy(parent, dirPath, sizeof(parent));
        if (char *sl = strrchr(parent, '/'); sl && sl != parent) {
            const char *base = sl + 1;
            *sl = '\0';
            char rparent[PATH_MAX] = {};
            if (realpath(parent, rparent)) {
                char rdir[PATH_MAX + 64] = {};
                char rprobe[PATH_MAX + 80] = {};
                snprintf(rdir, sizeof(rdir), "%s/%s", rparent, base);
                snprintf(rprobe, sizeof(rprobe), "%s/.m2v-probe", rdir);
                if (sandbox_check(getpid(), "file-write-create", 1 | 0x40000000, rdir) == 0 ||
                    sandbox_check(getpid(), "file-write-create", 1 | 0x40000000, rprobe) == 0) {
                    return true;
                }
            }
        }
        return false;
    };

    char candidates[7][512] = {};
    probeSharedUserCacheDir(candidates[0], sizeof(candidates[0]) - 32);
    if (!confstr(_CS_DARWIN_USER_CACHE_DIR, candidates[1], sizeof(candidates[1]) - 32)) candidates[1][0] = 0;
    else if (size_t l = strlen(candidates[1]); l && candidates[1][l - 1] != '/') strlcat(candidates[1], "/", sizeof(candidates[1]));
    if (!confstr(_CS_DARWIN_USER_TEMP_DIR, candidates[2], sizeof(candidates[2]) - 32)) candidates[2][0] = 0;
    else if (size_t l = strlen(candidates[2]); l && candidates[2][l - 1] != '/') strlcat(candidates[2], "/", sizeof(candidates[2]));
    if (const char *td = getenv("TMPDIR"); td && td[0]) {
        snprintf(candidates[6], sizeof(candidates[6]) - 32, "%s%s", td, td[strlen(td) - 1] == '/' ? "" : "/");
    }
    strlcpy(candidates[3], "/tmp/", sizeof(candidates[3]));
    strlcpy(candidates[4], "/private/var/tmp/", sizeof(candidates[4]));
    if (const struct passwd *pw = getpwuid(getuid()); pw && pw->pw_dir && pw->pw_dir[0]) {
        snprintf(candidates[5], sizeof(candidates[5]) - 32, "%s/Library/Caches/", pw->pw_dir);
    }

    if (!server && candidates[0][0]) {
        char sharedLayer[560];
        snprintf(sharedLayer, sizeof(sharedLayer), "%sm2v-shared", candidates[0]);
        const uint32_t uid = getuid();
        native_bridge_metal_system_cache(sharedLayer, &uid, 1, false);
    }

    id device = nil;
    const char *progName = getprogname();
    const bool isWebKitGpu = (progName && strcmp(progName, "com.apple.WebKit.GPU") == 0);
    const unsigned order[] = {0, 1, 2, 6, 5, 3, 4};
    for (unsigned idx : order) {
        if (device || !candidates[idx][0]) continue;
        char cdir[560];
        if (idx == 0) {
            snprintf(cdir, sizeof(cdir), "%sm2v-shared", candidates[idx]);
        } else {
            snprintf(cdir, sizeof(cdir), "%sm2v-%s", candidates[idx], progName ? progName : "app");
        }
        /* For com.apple.WebKit.GPU, its sandbox grants r/w on DARWIN_USER_CACHE_DIR/TEMP_DIR
         * (idx=1,2,6) even when sandbox_check(file-write-create) is overly conservative; test
         * real mkdir+open(.m2v-probe) directly for those private container paths. */
        const bool directProbe = isWebKitGpu && (idx == 1 || idx == 2 || idx == 6);
        if (!directProbe && !sandboxAllowsDir(cdir)) continue;
        if (mkdir(cdir, 0700) != 0 && errno != EEXIST) {
            if (isWebKitGpu) mlog("wk cache mkdir fail idx=%u e=%d %s", idx, errno, cdir);
            continue;
        }
        if (access(cdir, W_OK) != 0) {
            if (isWebKitGpu) mlog("wk cache access fail idx=%u e=%d %s", idx, errno, cdir);
            continue;
        }
        char panvkCache[592];
        snprintf(panvkCache, sizeof(panvkCache), "%s/panvk", cdir);
        if (directProbe || sandboxAllowsDir(panvkCache)) {
            if (mkdir(panvkCache, 0700) == 0 || errno == EEXIST) {
                if (access(panvkCache, W_OK) == 0) {
                    char panvkSub[624];
                    snprintf(panvkSub, sizeof(panvkSub), "%s/mesa_shader_cache", panvkCache);
                    mkdir(panvkSub, 0700);
                    setenv("MESA_SHADER_CACHE_DIR", panvkCache, 1);
                    setenv("MESA_SHADER_CACHE_MAX_SIZE", "128M", 0);
                }
            }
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
        const char *forceSb = getenv("NATIVE_METAL_FORCE_SANDBOX_GPU");
        const char *prog = getprogname();
        bool isGuiApp = false;
        @autoreleasepool {
            NSString *bp = NSBundle.mainBundle.bundlePath;
            if (bp && [bp hasSuffix:@".app"]) {
                if ([bp hasPrefix:@"/System/Applications/"] ||
                    [bp hasPrefix:@"/Applications/"] ||
                    [bp hasPrefix:@"/System/Volumes/Preboot/Cryptexes/App/System/Applications/"]) {
                    isGuiApp = true;
                }
            }
        }
        const bool allowInMemoryCache = (forceSb && strcmp(forceSb, "1") == 0) ||
            isGuiApp ||
            (prog && (strcmp(prog, "com.apple.WebKit.GPU") == 0 ||
                      strcmp(prog, "Safari") == 0 ||
                      strcmp(prog, "Preview") == 0 ||
                      strcmp(prog, "QuickTime Player") == 0 ||
                      strcmp(prog, "Photos") == 0 ||
                      strcmp(prog, "Maps") == 0));
        if (isSandboxed && !allowInMemoryCache) {
            mlog("skipping Metal in tightly-sandboxed helper without writable cache");
            pthread_mutex_unlock(&gInitMu);
            return nil;
        }
        setenv("NATIVE_METAL_MEMORY_ONLY_CACHE", "1", 1);
        setenv("METAL2VULKAN_SHADER_CACHE_OPTIONAL", "1", 1);
        setenv("MESA_SHADER_CACHE_DISABLE", "1", 1);
        if (prog && strcmp(prog, "com.apple.WebKit.GPU") == 0) {
            mlog("wk cache miss c1=%s c2=%s c6=%s",
                 candidates[1][0] ? candidates[1] : "-",
                 candidates[2][0] ? candidates[2] : "-",
                 candidates[6][0] ? candidates[6] : "-");
        }
        mlog("opening bridge with pure in-memory shader cache");
        @try {
            device = native_bridge_metal_open(icd, "", registryID, missingSelector);
        } @catch (NSException *ex) {
            mlog("bridge fallback threw: %s", ex.reason.UTF8String ?: "?");
            device = nil;
        }
        if (!device) {
            const char *err = nmb_last_error();
            mlog("bridge fallback err: %s", (err && err[0]) ? err : "?");
        }
    }

    if (device) {
        // PanVK reports 4096 in VkMemoryRequirements::alignment (panvk_image.c:907), which makes
        // metal2vulkan's linear_alignment probe return 4096 for all linear/IOSurface alignment
        // queries. CoreAnimation rejects every normal IOSurface (e.g. 5312, 7552, 7680 row bytes)
        // when those return 4096. Report PanVK's actual linear row pitch alignment (64 bytes).
        if (Class cls = object_getClass(device)) {
            IMP noArg = (IMP)+[](id, SEL) -> NSUInteger { return 64; };
            IMP oneArg = (IMP)+[](id, SEL, NSUInteger) -> NSUInteger { return 64; };
            static const char *const kNoArg[] = {
                "iosurfaceReadOnlyTextureAlignmentBytes",
                "iosurfaceTextureAlignmentBytes",
                "deviceLinearReadOnlyTextureAlignmentBytes",
                "deviceLinearTextureAlignmentBytes",
                "linearTextureAlignmentBytes",
                nullptr
            };
            for (int i = 0; kNoArg[i]; ++i) {
                class_replaceMethod(cls, sel_registerName(kNoArg[i]), noArg, "Q16@0:8");
            }
            static const char *const kOneArg[] = {
                "minimumLinearTextureAlignmentForPixelFormat:",
                "minimumTextureBufferAlignmentForPixelFormat:",
                nullptr
            };
            for (int i = 0; kOneArg[i]; ++i) {
                class_replaceMethod(cls, sel_registerName(kOneArg[i]), oneArg, "Q24@0:8Q16");
            }
            // WebKit's ANGLE Metal backend gates EGL display creation in
            // angle::IsMetalRendererAvailable() on [device supportsFamily:MTLGPUFamilyMac2] (2002),
            // even though DisplayMtl::initialize() accepts MTLGPUFamilyApple1 (which Mali-G610
            // supports) and full GLSL ES 3.0 shader/draw/readback passes on Mali-G610 MC4.
            // Scope the Mac2 report strictly to com.apple.WebKit.GPU so WebGL1/2 work without
            // claiming desktop-only features to unrelated Metal apps.
            const char *progFam = getprogname();
            if (progFam && strcmp(progFam, "com.apple.WebKit.GPU") == 0) {
                if (Method famMeth = class_getInstanceMethod(cls, sel_registerName("supportsFamily:"))) {
                    static BOOL (*gOrigSupportsFamily)(id, SEL, NSInteger) = nullptr;
                    gOrigSupportsFamily = (BOOL (*)(id, SEL, NSInteger))method_getImplementation(famMeth);
                    IMP famHook = (IMP)+[](id self, SEL cmd, NSInteger fam) -> BOOL {
                        if (fam == 2002 /* MTLGPUFamilyMac2 */) return YES;
                        return gOrigSupportsFamily ? gOrigSupportsFamily(self, cmd, fam) : NO;
                    };
                    method_setImplementation(famMeth, famHook);
                    mlog("ANGLE WebGL enabled: supportsFamily(Mac2)=YES");
                }
            }
        }
        iogpu::install(device, port);
        native_bridge_metal_problem_hook = [](const char *p) {
            mlog("first problem: %s", p ? p : "?");
        };
        gDevice = device;
        mlog("READY (%llu ms) class=%s",
             (unsigned long long)(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000ULL - t0),
             object_getClassName(device));
        pthread_t th;
        if (pthread_create(&th, nullptr, statusThread, server ? (void *)1 : nullptr) == 0)
            pthread_detach(th);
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

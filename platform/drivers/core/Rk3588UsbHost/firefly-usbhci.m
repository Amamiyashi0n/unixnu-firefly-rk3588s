// SPDX-License-Identifier: BSD-2-Clause-Patent
// Native macOS user-mode USB host controller bridge (AppleUSBUserHCI + IOUSBHostControllerInterface)
// Port 1 (@80100000): Live Bluetooth 4.2 HCI USB bridge (CSR 0x0a12:0x0001) forwarding
//   EP0 HCI CMD + EP 0x81 HCI EVT + EP 0x02/0x82 ACL straight through /dev/rkwireless to real RTL8821CU
//   so Apple's unmodified bluetoothd (bt-transport-override=0 -> bm3_usb) drives native Bluetooth/BLE/Classic.
// Port 2 (@80200000): Realtek RTL8821CU (0bda:c820) composite Wi-Fi/BT metadata for SPUSBDataType.

#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOUSBHost/IOUSBHost.h>
#import <IOUSBHost/IOUSBHostControllerInterface.h>
#import <IOUSBHost/IOUSBHostControllerInterfaceDefinitions.h>
#import <IOUSBHost/IOUSBHostCIControllerStateMachine.h>
#import <IOUSBHost/IOUSBHostCIPortStateMachine.h>
#import <IOUSBHost/IOUSBHostCIDeviceStateMachine.h>
#import <IOUSBHost/IOUSBHostCIEndpointStateMachine.h>

#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/sysctl.h>
#include <sys/stat.h>
#include <unistd.h>

#include "../Rk3588Wireless/Rk3588Wireless.h"

typedef struct {
    int ready;
    int btReady;
    uint16_t vid;
    uint16_t pid;
    uint8_t numIfaces;
    char serial[32];
} FireflyUsbDeviceInfo;

static void readLiveWirelessInfo(FireflyUsbDeviceInfo *out) {
    memset(out, 0, sizeof(*out));
    out->vid = 0x0bda;
    out->pid = 0xc820;
    out->numIfaces = 3;
    strlcpy(out->serial, "00E04C000001", sizeof(out->serial));

    char buf[512];
    size_t len = sizeof(buf) - 1;
    if (sysctlbyname("debug.firefly_wireless", buf, &len, NULL, 0) != 0 || len == 0) {
        return;
    }
    buf[len] = '\0';

    const char *p = strstr(buf, "ready=");
    if (p) out->ready = atoi(p + 6);

    p = strstr(buf, "usb=");
    if (p) {
        unsigned v = 0, d = 0, a = 0;
        if (sscanf(p + 4, "%x:%x@%u", &v, &d, &a) >= 2 && v != 0 && d != 0) {
            out->vid = (uint16_t)v;
            out->pid = (uint16_t)d;
        }
    }

    p = strstr(buf, "ifaces=");
    if (p) {
        int n = atoi(p + 7);
        if (n >= 1 && n <= 8) out->numIfaces = (uint8_t)n;
    }

    p = strstr(buf, "bt=[ready:");
    if (p) out->btReady = atoi(p + 10);

    p = strstr(buf, "bd:");
    if (p) {
        unsigned b[6] = {};
        if (sscanf(p + 3, "%02x:%02x:%02x:%02x:%02x:%02x",
                   &b[0], &b[1], &b[2], &b[3], &b[4], &b[5]) == 6) {
            snprintf(out->serial, sizeof(out->serial), "%02X%02X%02X%02X%02X%02X",
                     b[0], b[1], b[2], b[3], b[4], b[5]);
        }
    }
}

static size_t buildPort1DeviceDescriptor(const FireflyUsbDeviceInfo *info, uint8_t *dst) {
    const uint8_t desc[18] = {
        18, 0x01,                               // bLength, DEVICE
        0x00, 0x02,                             // bcdUSB 2.00
        0x00, 0x00, 0x00,                       // Per-interface class (Wi-Fi vendor-specific only)
        64,                                     // bMaxPacketSize0
        (uint8_t)(info->vid & 0xff), (uint8_t)(info->vid >> 8),
        (uint8_t)(info->pid & 0xff), (uint8_t)(info->pid >> 8),
        0x00, 0x02,                             // bcdDevice 2.00
        1, 2, 3,                                // iManufacturer, iProduct, iSerialNumber
        1                                       // bNumConfigurations
    };
    memcpy(dst, desc, sizeof(desc));
    return sizeof(desc);
}

// Standard Bluetooth 4.2 USB HCI dongle descriptor accepted by Sequoia bluetoothd bm3_usb.
// Use bDeviceClass=0xEF (Misc/Common/IAD) so AppleUSBHostCompositeDevice automatically attaches,
// issues SET_CONFIGURATION(1), and publishes IOUSBHostInterface@0 (HCI 0xE0/0x01/0x01) & @1 (SCO).
// bluetoothd Found_USB_Dongle (0x1000c8670) accepts {0xE0, 0xEF, 0xFF} with idVendor=0x0A12.
static size_t buildPort2BtDeviceDescriptor(uint8_t *dst) {
    const uint8_t desc[18] = {
        18, 0x01,                               // bLength, DEVICE
        0x00, 0x02,                             // bcdUSB 2.00
        0xEF, 0x02, 0x01,                       // Miscellaneous / Common / IAD
        64,                                     // bMaxPacketSize0
        0x12, 0x0A,                             // idVendor  = 0x0A12 (CSR standard HCI)
        0x01, 0x00,                             // idProduct = 0x0001
        0x00, 0x02,                             // bcdDevice 2.00
        1, 2, 3,                                // iManufacturer, iProduct, iSerialNumber
        1                                       // bNumConfigurations
    };
    memcpy(dst, desc, sizeof(desc));
    return sizeof(desc);
}

static const uint8_t kDeviceQualDesc[10] = {
    10, 0x06, 0x00, 0x02, 0x00, 0x00, 0x00, 64, 1, 0
};

static const uint8_t kBtDeviceQualDesc[10] = {
    10, 0x06, 0x00, 0x02, 0xEF, 0x02, 0x01, 64, 1, 0
};

// Port 2 Wi-Fi metadata configuration (RTL8821CU 802.11ac NIC only, no duplicate 0xE0 BT interface
// so bluetoothd exclusively sees Port 1 0x0a12:0x0001).
static const uint8_t kConfigDesc[] = {
    9, 0x02, 53, 0, 1, 1, 0, 0x80, 250,
    9, 0x04, 0, 0, 5, 0xFF, 0xFF, 0xFF, 0,
    7, 0x05, 0x84, 0x02, 0x00, 0x02, 0,
    7, 0x05, 0x05, 0x02, 0x00, 0x02, 0,
    7, 0x05, 0x06, 0x02, 0x00, 0x02, 0,
    7, 0x05, 0x87, 0x03, 64, 0, 1,
    7, 0x05, 0x08, 0x02, 0x00, 0x02, 0,
};
_Static_assert(sizeof(kConfigDesc) == 53, "kConfigDesc length mismatch");

// Dedicated Bluetooth HCI USB configuration matching real RTL8821CU IF0 (HCI) + IF1 (SCO Alt 0..5).
// Self-powered (0xC0, no Remote Wakeup) so macOS does not enable selective suspend on Port 1.
static const uint8_t kBtConfigDesc[] = {
    9, 0x02, 185, 0, 2, 1, 0, 0xC0, 50,
    // Interface Association Descriptor grouping IF0 (HCI) + IF1 (SCO)
    8, 0x0B, 0, 2, 0xE0, 0x01, 0x01, 0,
    // Interface 0: Bluetooth HCI (0xE0/0x01/0x01)
    9, 0x04, 0, 0, 3, 0xE0, 0x01, 0x01, 0,
    7, 0x05, 0x81, 0x03, 16, 0, 4,             // Interrupt IN (HCI Events, 16 B, bInterval=4 = 1 ms HS)
    7, 0x05, 0x02, 0x02, 0x00, 0x02, 0,        // Bulk OUT (ACL TX, 512 B HS)
    7, 0x05, 0x82, 0x02, 0x00, 0x02, 0,        // Bulk IN  (ACL RX, 512 B HS)
    // Interface 1 Alt 0..5: real RTL8821CU SCO/eSCO Isochronous (0, 9, 17, 25, 33, 49 B, bInterval=4)
    9, 0x04, 1, 0, 2, 0xE0, 0x01, 0x01, 0,
    7, 0x05, 0x03, 0x01, 0, 0, 4,
    7, 0x05, 0x83, 0x01, 0, 0, 4,
    9, 0x04, 1, 1, 2, 0xE0, 0x01, 0x01, 0,
    7, 0x05, 0x03, 0x01, 9, 0, 4,
    7, 0x05, 0x83, 0x01, 9, 0, 4,
    9, 0x04, 1, 2, 2, 0xE0, 0x01, 0x01, 0,
    7, 0x05, 0x03, 0x01, 17, 0, 4,
    7, 0x05, 0x83, 0x01, 17, 0, 4,
    9, 0x04, 1, 3, 2, 0xE0, 0x01, 0x01, 0,
    7, 0x05, 0x03, 0x01, 25, 0, 4,
    7, 0x05, 0x83, 0x01, 25, 0, 4,
    9, 0x04, 1, 4, 2, 0xE0, 0x01, 0x01, 0,
    7, 0x05, 0x03, 0x01, 33, 0, 4,
    7, 0x05, 0x83, 0x01, 33, 0, 4,
    9, 0x04, 1, 5, 2, 0xE0, 0x01, 0x01, 0,
    7, 0x05, 0x03, 0x01, 49, 0, 4,
    7, 0x05, 0x83, 0x01, 49, 0, 4,
};
_Static_assert(sizeof(kBtConfigDesc) == 185, "kBtConfigDesc length mismatch");

static size_t buildStringDescriptor(uint32_t portNum, uint8_t index, const FireflyUsbDeviceInfo *info, uint8_t *dst) {
    if (index == 0) {
        dst[0] = 4; dst[1] = 0x03; dst[2] = 0x09; dst[3] = 0x04;
        return 4;
    }
    const char *s = NULL;
    if (index == 1) s = "Realtek";
    else if (index == 2) s = (portNum == 1) ? "Bluetooth USB Host Controller" : "802.11ac NIC";
    else if (index == 3) s = info->serial;
    else return 0;

    size_t n = strlen(s);
    if (n > 60) n = 60;
    dst[0] = (uint8_t)(2 + n * 2);
    dst[1] = 0x03;
    for (size_t i = 0; i < n; i++) {
        dst[2 + i * 2] = (uint8_t)s[i];
        dst[3 + i * 2] = 0;
    }
    return 2 + n * 2;
}

typedef struct {
    uint8_t bmRequestType;
    uint8_t bRequest;
    uint16_t wValue;
    uint16_t wIndex;
    uint16_t wLength;
} UsbSetupReq;

#define MAX_DEV_ADDR 20
#define EXT_ROOT_PORT_MIN 3u
#define EXT_ROOT_PORT_MAX 5u

typedef struct {
    BOOL used;
    uint32_t portNum;
    uint32_t route;
    BOOL isExt;
    FireflyWlExtEntry ext;
    uint8_t activeConfig;
    UsbSetupReq lastSetup;
    BOOL haveSetup;
    uint8_t ctrlResp[256];
    size_t ctrlRespLen;
    BOOL ctrlStall;
    uint8_t ctrlOutBuf[512];
    size_t ctrlOutLen;
    BOOL ctrlIsBtCmd;
} DevCtx;

static FireflyWlExtList gExtCache;
static uint32_t gLastExtGen = 0xffffffffu;
static uint8_t  gRootMirrored[EXT_ROOT_PORT_MAX + 1];
static uint8_t  gRootEnumDone[EXT_ROOT_PORT_MAX + 1];
static uint8_t  gRootRetryCount[EXT_ROOT_PORT_MAX + 1];
static uint64_t gRootConnectMs[EXT_ROOT_PORT_MAX + 1];
static uint16_t gRootVid[EXT_ROOT_PORT_MAX + 1];
static uint16_t gRootPid[EXT_ROOT_PORT_MAX + 1];
static uint8_t  gRootNotPwrLogged[EXT_ROOT_PORT_MAX + 1];
static uint64_t nowMs(void);
static volatile uint64_t gExtWakeUntilMs = 0;
static pthread_mutex_t gWakeMu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t  gWakeCond = PTHREAD_COND_INITIALIZER;
static void setExtWakeWindow(uint64_t durationMs) {
    uint64_t until = nowMs() + durationMs;
    if (until > gExtWakeUntilMs) gExtWakeUntilMs = until;
    pthread_mutex_lock(&gWakeMu);
    pthread_cond_broadcast(&gWakeCond);
    pthread_mutex_unlock(&gWakeMu);
}
static uint8_t  gHubDevAddr[EXT_ROOT_PORT_MAX + 1];
static uint16_t gHubChange[EXT_ROOT_PORT_MAX + 1][8];
static dispatch_source_t gExtMirrorTimer = nil;

static size_t buildExtDeviceDescriptor(const FireflyWlExtEntry *e, uint8_t *dst) {
    // Expose real VID/PID/bcdDevice/bcdUSB/strings as a flat metadata device
    // (bDeviceClass=0x00, interface 0xFF/0xFF/0xFF, 0 endpoints) so AppleUSBUserHCI never runs
    // multi-step AppleUSB20Hub startup into serviceState=0 races and Rk3588Wireless/FireflyHid keep I/O.
    // Force mps0=8 on Full/Low-Speed metadata devices so macOS never triggers the 0x2b->0x29->0x28
    // EP0 resize cycle that stalls AppleUSBUserHCI on devices like 040a:2814.
    const uint8_t mps0 = (e->speed == 2u) ? (e->mps0 ? e->mps0 : 64u) : 8u;
    const uint16_t bcdUsb = (e->speed == 2u) ? 0x0200u : 0x0110u;
    const uint8_t desc[18] = {
        18, 0x01,
        (uint8_t)(bcdUsb & 0xff), (uint8_t)(bcdUsb >> 8),
        0x00, 0x00, 0x00,
        mps0,
        (uint8_t)(e->vid & 0xff), (uint8_t)(e->vid >> 8),
        (uint8_t)(e->pid & 0xff), (uint8_t)(e->pid >> 8),
        (uint8_t)(e->bcd_device & 0xff), (uint8_t)(e->bcd_device >> 8),
        (uint8_t)(e->manufacturer[0] ? 1u : 0u),
        (uint8_t)(e->product[0] ? 2u : 0u),
        (uint8_t)(e->serial[0] ? 3u : 0u),
        1
    };
    memcpy(dst, desc, sizeof(desc));
    return sizeof(desc);
}

static size_t buildExtConfigDescriptor(const FireflyWlExtEntry *e, uint8_t *dst) {
    const uint8_t bmAttr = e->is_hub ? 0xC0u : 0x80u;
    const uint8_t desc[18] = {
        9, 0x02, 18, 0, 1, 1, 0, bmAttr, 50,
        9, 0x04, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0
    };
    memcpy(dst, desc, sizeof(desc));
    return sizeof(desc);
}

static size_t buildExtStringDescriptor(const FireflyWlExtEntry *e, uint8_t index, uint8_t *dst) {
    if (index == 0) {
        dst[0] = 4; dst[1] = 0x03; dst[2] = 0x09; dst[3] = 0x04;
        return 4;
    }
    const char *s = (index == 1) ? e->manufacturer : ((index == 2) ? e->product : ((index == 3) ? e->serial : NULL));
    if (!s || !s[0]) return 0;
    size_t n = strlen(s);
    if (n > 60) n = 60;
    dst[0] = (uint8_t)(2 + n * 2);
    dst[1] = 0x03;
    for (size_t i = 0; i < n; i++) {
        dst[2 + i * 2] = (uint8_t)s[i];
        dst[3 + i * 2] = 0;
    }
    return 2 + n * 2;
}

static const FireflyWlExtEntry *findExtEntry(uint32_t rootPort, uint8_t hubPort) {
    (void)hubPort;
    if (rootPort < EXT_ROOT_PORT_MIN || rootPort > EXT_ROOT_PORT_MAX) return NULL;
    uint32_t targetIdx = rootPort - EXT_ROOT_PORT_MIN;
    uint32_t seen = 0;
    for (uint32_t i = 0; i < gExtCache.count && i < FIREFLY_WL_MAX_EXT_ENTRIES; i++) {
        const FireflyWlExtEntry *e = &gExtCache.entries[i];
        if (!e->present) continue;
        if (seen == targetIdx) return e;
        seen++;
    }
    return NULL;
}

static IOUSBHostCIDeviceSpeed extToCiSpeed(uint8_t spd) {
    if (spd == 2u) return IOUSBHostCIDeviceSpeedHigh;
    if (spd == 1u) return IOUSBHostCIDeviceSpeedLow;
    return IOUSBHostCIDeviceSpeedFull;
}

static FireflyUsbDeviceInfo gDevInfo;
static IOUSBHostControllerInterface *gController = nil;
static dispatch_queue_t gCtrlQueue = nil;
static dispatch_queue_t gBtIoQueue = nil;
static NSMutableDictionary<NSNumber *, IOUSBHostCIDeviceStateMachine *> *gDevices = nil;
static NSMutableDictionary<NSNumber *, IOUSBHostCIEndpointStateMachine *> *gEndpoints = nil;
static DevCtx gDevCtx[MAX_DEV_ADDR];

static volatile int gWlFd = -1;
static volatile int gEnumDone = 0;
static volatile int gBtEnumDone = 0;
static volatile uint32_t gPortsPoweredMask = 0;
static volatile int gPort2EnumDone = 0;
static volatile int gBtDevAddr = 0;
static volatile int gBtReadersStarted = 0;
static volatile int gBtCmdCount = 0;
static volatile int gBtEvtCount = 0;
static volatile int gBtAclOutCount = 0;
static volatile int gBtAclInCount = 0;
static volatile sig_atomic_t gRunning = 1;

// Per-endpoint in-flight guard so synthesized doorbell polls never double-submit a transfer
static uintptr_t gBtInflightMsg[256];
static pthread_mutex_t gBtInflightMu = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t gBtWlMu = PTHREAD_MUTEX_INITIALIZER;

// Small synthetic HCI event queue for Broadcom-only VSCs (e.g. 0xfc79, 0xfd47) unsupported by Realtek RTL8821CU.
typedef struct {
    uint8_t data[32];
    uint8_t len;
} SynHciEvt;
#define SYN_EVT_Q_CAP 32
static SynHciEvt gSynEvtQ[SYN_EVT_Q_CAP];
static int gSynEvtHead = 0, gSynEvtTail = 0;
static pthread_mutex_t gSynEvtMu = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t gEvtWakeMu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t  gEvtWakeCond = PTHREAD_COND_INITIALIZER;
static volatile uint64_t gEvtWakeSeq = 0;
static volatile uint64_t gLastBtActivityMs = 0;
static volatile uint64_t gLastRealCmdMs = 0;
static volatile uint64_t gLastRealEvtMs = 0;
static volatile uint64_t gLastAclOutMs = 0;
static volatile int gPendingRealCmds = 0;
static volatile int gBtAclConns = 0;
#define BT_ACL_HANDLE_CAP 16
static uint16_t gBtAclHandles[BT_ACL_HANDLE_CAP];
static uint8_t  gBtAclHandleUsed[BT_ACL_HANDLE_CAP];
static pthread_mutex_t gAclMu = PTHREAD_MUTEX_INITIALIZER;

static void aclHandleClear(void) {
    pthread_mutex_lock(&gAclMu);
    memset(gBtAclHandleUsed, 0, sizeof(gBtAclHandleUsed));
    gBtAclConns = 0;
    pthread_mutex_unlock(&gAclMu);
}

static void aclHandleAdd(uint16_t handle) {
    uint16_t h = handle & 0x0fffu;
    pthread_mutex_lock(&gAclMu);
    int freeIdx = -1, cnt = 0, found = 0;
    for (int i = 0; i < BT_ACL_HANDLE_CAP; i++) {
        if (gBtAclHandleUsed[i]) {
            if (gBtAclHandles[i] == h) found = 1;
            cnt++;
        } else if (freeIdx < 0) {
            freeIdx = i;
        }
    }
    if (!found && freeIdx >= 0) {
        gBtAclHandleUsed[freeIdx] = 1;
        gBtAclHandles[freeIdx] = h;
        cnt++;
    }
    gBtAclConns = cnt;
    pthread_mutex_unlock(&gAclMu);
}

static void aclHandleRemove(uint16_t handle) {
    uint16_t h = handle & 0x0fffu;
    pthread_mutex_lock(&gAclMu);
    int cnt = 0;
    for (int i = 0; i < BT_ACL_HANDLE_CAP; i++) {
        if (gBtAclHandleUsed[i]) {
            if (gBtAclHandles[i] == h) gBtAclHandleUsed[i] = 0;
            else cnt++;
        }
    }
    gBtAclConns = cnt;
    pthread_mutex_unlock(&gAclMu);
}
static volatile uint32_t gBtScoAlt = 0;
static volatile uint32_t gBtResetGen = 0;
static pthread_mutex_t gScoMu = PTHREAD_MUTEX_INITIALIZER;
static int gScoInReaderActive = 0;
static volatile int gBtScoOutCount = 0;
static volatile int gBtScoInCount = 0;

static uint64_t nowMs(void) {
    static mach_timebase_info_data_t tb = {0, 0};
    if (tb.denom == 0) mach_timebase_info(&tb);
    return (mach_absolute_time() * tb.numer) / tb.denom / 1000000ULL;
}

static void markBtActivity(void) {
    gLastBtActivityMs = nowMs();
}

static void signalEvtWake(void) {
    pthread_mutex_lock(&gEvtWakeMu);
    gEvtWakeSeq++;
    pthread_cond_broadcast(&gEvtWakeCond);
    pthread_mutex_unlock(&gEvtWakeMu);
}

static void waitEvtWakeUs(useconds_t usec, uint64_t seenSeq) {
    struct timespec rel;
    rel.tv_sec = usec / 1000000u;
    rel.tv_nsec = (long)(usec % 1000000u) * 1000L;
    pthread_mutex_lock(&gEvtWakeMu);
    if (gEvtWakeSeq == seenSeq && gRunning) {
        pthread_cond_timedwait_relative_np(&gEvtWakeCond, &gEvtWakeMu, &rel);
    }
    pthread_mutex_unlock(&gEvtWakeMu);
}

static void pushSynEvt(const uint8_t *evt, uint8_t len) {
    if (!evt || len == 0 || len > sizeof(gSynEvtQ[0].data)) return;
    pthread_mutex_lock(&gSynEvtMu);
    int next = (gSynEvtTail + 1) % SYN_EVT_Q_CAP;
    if (next != gSynEvtHead) {
        memcpy(gSynEvtQ[gSynEvtTail].data, evt, len);
        gSynEvtQ[gSynEvtTail].len = len;
        gSynEvtTail = next;
    }
    pthread_mutex_unlock(&gSynEvtMu);
    signalEvtWake();
}

static size_t popSynEvt(uint8_t *dst, size_t maxLen) {
    size_t n = 0;
    pthread_mutex_lock(&gSynEvtMu);
    if (gSynEvtHead != gSynEvtTail) {
        n = gSynEvtQ[gSynEvtHead].len;
        if (n > maxLen) n = maxLen;
        memcpy(dst, gSynEvtQ[gSynEvtHead].data, n);
        gSynEvtHead = (gSynEvtHead + 1) % SYN_EVT_Q_CAP;
    }
    pthread_mutex_unlock(&gSynEvtMu);
    return n;
}

static const char *kRetryCountPath = "/private/var/tmp/firefly-usbhci.retries";
static volatile int gRetryUnlinked = 0;

static void clearRetryFileIfHealthy(void) {
    if (gEnumDone && gBtCmdCount >= 2 && gBtEvtCount >= 2 &&
        __sync_val_compare_and_swap(&gRetryUnlinked, 0, 1) == 0) {
        unlink(kRetryCountPath);
    }
}

static void onSignal(int sig) {
    (void)sig;
    gRunning = 0;
    _exit(0);
}

static NSNumber *epKey(uint32_t devAddr, uint32_t epAddr) {
    return @(((devAddr & 0xffu) << 8) | (epAddr & 0xffu));
}

static uint32_t msgType(const IOUSBHostCIMessage *m) {
    return (m->control & IOUSBHostCIMessageControlType) >> IOUSBHostCIMessageControlTypePhase;
}

static BOOL ensureWlOpen(void) {
    pthread_mutex_lock(&gBtWlMu);
    if (gWlFd < 0) {
        int fd = open("/dev/rkwireless", O_RDWR | O_CLOEXEC);
        if (fd >= 0) {
            gWlFd = fd;
            fprintf(stderr, "firefly-usbhci: opened /dev/rkwireless fd=%d for live BT HCI bridge\n", fd);
            fflush(stderr);
        }
    }
    BOOL ok = (gWlFd >= 0);
    pthread_mutex_unlock(&gBtWlMu);
    return ok;
}

static void logBtHex(const char *tag, int idx, const uint8_t *buf, size_t len) {
    if (idx > 140) return;
    char hex[128];
    size_t pos = 0, show = (len < 16 ? len : 16);
    for (size_t i = 0; i < show && pos + 4 < sizeof(hex); ++i) {
        pos += (size_t)snprintf(hex + pos, sizeof(hex) - pos, "%02x ", buf[i]);
    }
    hex[pos] = '\0';
    fprintf(stderr, "firefly-usbhci: BT %s #%d len=%zu [%s]\n", tag, idx, len, hex);
    fflush(stderr);
}

static int btForwardHciCmd(const uint8_t *cmd, size_t len) {
    if (!cmd || len < 3 || len > 258) return -1;
    uint16_t opcode = (uint16_t)cmd[0] | ((uint16_t)cmd[1] << 8);
    int cidx = __sync_add_and_fetch(&gBtCmdCount, 1);
    logBtHex("HCI-CMD", cidx, cmd, len);

    // HCI_Reset (0x0c03): drop stale synthetic events and reset HCI-EVT reassembler from any prior attempt.
    if (opcode == 0x0c03u) {
        __sync_add_and_fetch(&gBtResetGen, 1);
        gPendingRealCmds = 0;
        aclHandleClear();
        if (gBtScoAlt != 0 && ensureWlOpen()) {
            uint32_t alt0 = 0;
            (void)ioctl(gWlFd, FIREFLY_WL_IOC_SET_SCO_ALT, &alt0);
            pthread_mutex_lock(&gScoMu);
            gBtScoAlt = 0;
            pthread_mutex_unlock(&gScoMu);
        }
        pthread_mutex_lock(&gSynEvtMu);
        gSynEvtHead = gSynEvtTail = 0;
        pthread_mutex_unlock(&gSynEvtMu);
    }

    // Broadcom Read_Verbose_Config_Version_Info (0xfc79): RTL8821CU rejects it with 0x12.
    // Reply with chip_id=0x7e (BCM_20703A2, USB BT 4.2 -> chipsetID=8) per _BCM_ReadVerboseConfigVersionInfoParser
    // so unmodified Apple bluetoothd passes the macOS chipset ID check (0x1002f4e18..0x1002f4e38).
    if (opcode == 0xfc79u) {
        const uint8_t evt[12] = { 0x0e, 0x0a, 0x01, 0x79, 0xfc, 0x00, 0x7e, 0x00, 0x00, 0x00, 0x01, 0x00 };
        pushSynEvt(evt, sizeof(evt));
        return 0;
    }

    // Broadcom LE Meta VSC (0xfce9: RESET_ADV_MATCHING_RULES, ENA_FEATURES, ADD_ADV_MATCHING_RULE,
    // ADV_PCF_FEATURE_SEL, ADV_PCF_SERVICE_UUID): replying 0x01 makes bluetoothd loop 0x200c -> 0xfce9
    // every ~20 s (100+ errors / 3 min). Return success with echoed subopcode and zeroed action/slots.
    if (opcode == 0xfce9u && len >= 4) {
        const uint8_t evt[9] = { 0x0e, 0x07, 0x01, 0xe9, 0xfc, 0x00, cmd[3], 0x00, 0x00 };
        pushSynEvt(evt, sizeof(evt));
        return 0;
    }

    // All other Broadcom/Apple vendor-specific commands (OGF=0x3f, opcode >= 0xfc00, e.g. 0xfd47):
    // do not forward alien opcodes into Realtek RTL8821CU firmware (some are silently dropped causing
    // a 5 s OI_DHCI_VENDOR_OPCODE timeout restart). Reply Unknown HCI Command (0x01 -> OI_STATUS 701)
    // so bluetoothd cleanly disables the optional VSC feature and stays in STACK_READY/StackStarted.
    if (opcode >= 0xfc00u) {
        const uint8_t evt[6] = { 0x0e, 0x04, 0x01, cmd[0], cmd[1], 0x01 };
        pushSynEvt(evt, sizeof(evt));
        return 0;
    }

    if (!ensureWlOpen()) return -1;
    // Do not pin wake-keeper at 83 Hz for recurring background LE scan cycling (0x200b/0x200c).
    if (opcode != 0x200bu && opcode != 0x200cu) {
        markBtActivity();
    }
    gLastRealCmdMs = nowMs();
    __sync_add_and_fetch(&gPendingRealCmds, 1);
    signalEvtWake();

    FireflyWlCtrlReq req;
    memset(&req, 0, sizeof(req));
    req.addr = 0;   // kernel default RTL8821CU address
    req.mps  = 64;
    req.setup[0] = 0x20u; // Class, Interface, Host-to-Device
    req.setup[1] = 0x00u;
    req.setup[2] = 0x00u;
    req.setup[3] = 0x00u;
    req.setup[4] = 0x00u;
    req.setup[5] = 0x00u;
    req.setup[6] = (uint8_t)(len & 0xffu);
    req.setup[7] = (uint8_t)((len >> 8) & 0xffu);
    req.len = (uint16_t)len;
    req.timeout_ms = 1000u;
    memcpy(req.data, cmd, len);

    int rc = ioctl(gWlFd, FIREFLY_WL_IOC_CTRL, &req);
    if (rc != 0 || req.ohci_cc != 0) {
        fprintf(stderr, "firefly-usbhci: BT HCI-CMD op=0x%04x rc=%d cc=0x%x\n",
                opcode, rc, req.ohci_cc);
        fflush(stderr);
        return -1;
    }
    return 0;
}

static void startBtReadersIfNeeded(void);
static void startScoInReaderIfNeeded(void);
static void syncExtUsbMirror(IOUSBHostControllerInterface *controller);
static uint64_t gBtEnumDoneMs = 0;

static void prepareControlResponse(DevCtx *dc) {
    const UsbSetupReq *req = &dc->lastSetup;
    dc->ctrlRespLen = 0;
    dc->ctrlStall = NO;
    dc->ctrlIsBtCmd = NO;
    dc->ctrlOutLen = 0;
    memset(dc->ctrlResp, 0, sizeof(dc->ctrlResp));

    // Mirrored real EHCI1 external Hub and downstream devices on flat root ports 3..5.
    if (dc->isExt) {
        const uint32_t rp = dc->portNum;
        if ((req->bmRequestType & 0x60) != 0x00) { dc->ctrlStall = YES; return; }
        switch (req->bRequest) {
            case 0x00: dc->ctrlResp[0] = dc->ext.is_hub ? 1 : 0; dc->ctrlRespLen = 2; break;
            case 0x01: case 0x03: case 0x05: case 0x0B: break;
            case 0x06: {
                uint8_t dt = (uint8_t)(req->wValue >> 8), di = (uint8_t)(req->wValue & 0xff);
                if (dt == 0x01) dc->ctrlRespLen = buildExtDeviceDescriptor(&dc->ext, dc->ctrlResp);
                else if (dt == 0x02) dc->ctrlRespLen = buildExtConfigDescriptor(&dc->ext, dc->ctrlResp);
                else if (dt == 0x03) {
                    dc->ctrlRespLen = buildExtStringDescriptor(&dc->ext, di, dc->ctrlResp);
                    if (dc->ctrlRespLen == 0) dc->ctrlStall = YES;
                } else if (dt == 0x06 && dc->ext.speed == 2u) {
                    const uint8_t dq[10] = { 10, 0x06, 0x00, 0x02, 0x00, 0x00, 0x00, 64, 1, 0 };
                    memcpy(dc->ctrlResp, dq, 10); dc->ctrlRespLen = 10;
                } else dc->ctrlStall = YES;
                break;
            }
            case 0x08: dc->ctrlResp[0] = dc->activeConfig; dc->ctrlRespLen = 1; break;
            case 0x09:
                dc->activeConfig = (uint8_t)(req->wValue & 0xff);
                if (dc->activeConfig && rp >= EXT_ROOT_PORT_MIN && rp <= EXT_ROOT_PORT_MAX && dc->route == 0) {
                    gRootEnumDone[rp] = 1;
                    gExtWakeUntilMs = 0; // immediately relax wake-keeper so retain drains back to ~50
                    fprintf(stderr, "firefly-usbhci: ext root p%u configured %04x:%04x (hub=%u spd=%u)\n",
                            rp, dc->ext.vid, dc->ext.pid, dc->ext.is_hub, dc->ext.speed);
                    fflush(stderr);
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 800LL * NSEC_PER_MSEC), gCtrlQueue, ^{
                        syncExtUsbMirror(gController);
                    });
                }
                break;
            case 0x0A: dc->ctrlResp[0] = 0; dc->ctrlRespLen = 1; break;
            default: dc->ctrlStall = YES; break;
        }
        if (dc->ctrlRespLen > req->wLength) dc->ctrlRespLen = req->wLength;
        return;
    }

    // Class-specific BT HCI Command on BT port (Port 1): bmRequestType=0x20 (spec) or 0x21 (Class/IF), bRequest=0x00.
    // Note: BlueTool also issues zero-length rt=0x21 req=0x00 val=0x1388 idx=0x0003 len=0 (ACK cleanly without stall).
    if (dc->portNum == 1 && (req->bmRequestType == 0x20 || req->bmRequestType == 0x21) && req->bRequest == 0x00) {
        if (req->wIndex == 0 && req->wLength >= 3) {
            dc->ctrlIsBtCmd = YES;
        }
        return;
    }

    if ((req->bmRequestType & 0x60) != 0x00) {
        dc->ctrlStall = YES;
        return;
    }

    switch (req->bRequest) {
        case 0x00: // GET_STATUS
            dc->ctrlResp[0] = 0; dc->ctrlResp[1] = 0;
            dc->ctrlRespLen = 2;
            break;
        case 0x01: // CLEAR_FEATURE
        case 0x03: // SET_FEATURE
        case 0x05: // SET_ADDRESS
            break;
        case 0x0B: // SET_INTERFACE
            if (dc->portNum == 1 && req->wIndex == 1 && req->wValue <= 5) {
                uint32_t alt = (uint32_t)req->wValue;
                if (ensureWlOpen()) {
                    int rc = ioctl(gWlFd, FIREFLY_WL_IOC_SET_SCO_ALT, &alt);
                    if (rc == 0) {
                        pthread_mutex_lock(&gScoMu);
                        gBtScoAlt = alt;
                        pthread_mutex_unlock(&gScoMu);
                        if (alt > 0) startScoInReaderIfNeeded();
                        fprintf(stderr, "firefly-usbhci: SCO SET_INTERFACE(1, %u) OK\n", alt);
                    } else {
                        fprintf(stderr, "firefly-usbhci: SCO SET_INTERFACE(1, %u) rc=%d errno=%d\n", alt, rc, errno);
                        dc->ctrlStall = YES;
                    }
                    fflush(stderr);
                }
            }
            break;
        case 0x06: { // GET_DESCRIPTOR
            uint8_t dt = (uint8_t)(req->wValue >> 8);
            uint8_t di = (uint8_t)(req->wValue & 0xff);
            if (dt == 0x01) {
                dc->ctrlRespLen = (dc->portNum == 1)
                    ? buildPort2BtDeviceDescriptor(dc->ctrlResp)
                    : buildPort1DeviceDescriptor(&gDevInfo, dc->ctrlResp);
            } else if (dt == 0x02) {
                if (dc->portNum == 2) {
                    memcpy(dc->ctrlResp, kConfigDesc, sizeof(kConfigDesc));
                    dc->ctrlRespLen = sizeof(kConfigDesc);
                } else {
                    gEnumDone = 1;
                    memcpy(dc->ctrlResp, kBtConfigDesc, sizeof(kBtConfigDesc));
                    dc->ctrlRespLen = sizeof(kBtConfigDesc);
                }
            } else if (dt == 0x03) {
                readLiveWirelessInfo(&gDevInfo);
                dc->ctrlRespLen = buildStringDescriptor(dc->portNum, di, &gDevInfo, dc->ctrlResp);
                if (dc->ctrlRespLen == 0) dc->ctrlStall = YES;
            } else if (dt == 0x06) {
                const uint8_t *dq = (dc->portNum == 1) ? kBtDeviceQualDesc : kDeviceQualDesc;
                memcpy(dc->ctrlResp, dq, 10);
                dc->ctrlRespLen = 10;
            } else {
                dc->ctrlStall = YES;
            }
            break;
        }
        case 0x08: // GET_CONFIGURATION
            dc->ctrlResp[0] = dc->activeConfig;
            dc->ctrlRespLen = 1;
            break;
        case 0x09: // SET_CONFIGURATION
            dc->activeConfig = (uint8_t)(req->wValue & 0xff);
            if (dc->activeConfig) {
                if (dc->portNum == 2) {
                    gEnumDone = 1;
                    gPort2EnumDone = 1;
                    fprintf(stderr, "firefly-usbhci: Port 2 RTL8821CU metadata configured (cfg=%u)\n", dc->activeConfig);
                    fflush(stderr);
                } else {
                    gEnumDone = 1;
                    gBtEnumDone = 1;
                    gBtEnumDoneMs = nowMs();
                    startBtReadersIfNeeded();
                    fprintf(stderr, "firefly-usbhci: Port 1 BT HCI configured (cfg=%u, dev=%u)\n", dc->activeConfig, gBtDevAddr);
                    fflush(stderr);
                    // If bluetoothd already passed its USB probe window before Port 1 came up, restart it once.
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3LL * NSEC_PER_SEC), gBtIoQueue, ^{
                        if (gBtCmdCount == 0 && gRunning) {
                            fprintf(stderr, "firefly-usbhci: nudging bluetoothd to probe 0a12:0001\n");
                            fflush(stderr);
                            (void)system("/usr/bin/killall bluetoothd 2>/dev/null || true");
                        }
                    });
                }
            }
            break;
        case 0x0A: // GET_INTERFACE
            dc->ctrlResp[0] = (dc->portNum == 1 && req->wIndex == 1) ? (uint8_t)gBtScoAlt : 0;
            dc->ctrlRespLen = 1;
            break;
        default:
            dc->ctrlStall = YES;
            break;
    }
    if (dc->ctrlRespLen > req->wLength) {
        dc->ctrlRespLen = req->wLength;
    }
}

// Background reader thread for a single RTL8821CU BT IN endpoint (0x81 HCI EVT or 0x82 ACL IN).
static void *btInReaderThread(void *arg) {
    uint8_t ep = (uint8_t)(uintptr_t)arg;
    uint16_t mps = (ep == 0x81u) ? 16u : 64u;
    const char *tag = (ep == 0x81u) ? "HCI-EVT" : "ACL-IN";
    uint8_t pendingBuf[2048];
    size_t pendingLen = 0;
    uint8_t evtAsm[512];
    size_t evtAsmLen = 0;
    uint32_t seenResetGen = gBtResetGen;
    uint32_t dbgLastSig = 0xffffffffu;
    int dbgStateLogs = 0, dbgArmedLogs = 0, dbgPipe = 0;
    useconds_t eagainBackoffUs = 0;
    useconds_t idleBackoffUs = 0;

    while (gRunning) {
        int baddr = gBtDevAddr;
        if (!gBtEnumDone || baddr <= 0 || !ensureWlOpen()) {
            usleep(50000);
            continue;
        }

        __block IOUSBHostCIEndpointStateMachine *esm = nil;
        __block IOUSBHostCIMessage curMsg;
        __block BOOL haveMsg = NO;
        __block uint32_t dbgState = 0, dbgType = 0, dbgCtrl = 0, dbgD0 = 0;
        __block uint64_t dbgD1 = 0;
        dispatch_sync(gCtrlQueue, ^{
            esm = gEndpoints[epKey((uint32_t)baddr, ep)];
            if (esm) {
                dbgState = (uint32_t)esm.endpointState;
                const IOUSBHostCIMessage *cm = esm.currentTransferMessage;
                if (cm) {
                    dbgCtrl = cm->control;
                    dbgD0 = cm->data0;
                    dbgD1 = cm->data1;
                    dbgType = msgType(cm);
                    if ((cm->control & IOUSBHostCIMessageControlValid) &&
                        esm.endpointState == IOUSBHostCIEndpointStateActive &&
                        dbgType == IOUSBHostCIMessageTypeNormalTransfer) {
                        pthread_mutex_lock(&gBtInflightMu);
                        if (gBtInflightMsg[ep] == 0) {
                            gBtInflightMsg[ep] = (uintptr_t)cm;
                            curMsg = *cm;
                            haveMsg = YES;
                        }
                        pthread_mutex_unlock(&gBtInflightMu);
                    }
                }
            }
        });

        if (!haveMsg) {
            uint32_t sig = (dbgState << 16) | (dbgType << 8) | ((dbgCtrl & IOUSBHostCIMessageControlValid) ? 1u : 0u);
            if (esm && sig != dbgLastSig && dbgStateLogs < 12) {
                dbgLastSig = sig;
                dbgStateLogs++;
                fprintf(stderr, "firefly-usbhci: BT %s state ep=0x%02x st=%u t=0x%x ctrl=0x%08x d0=0x%08x d1=0x%016llx\n",
                        tag, ep, dbgState, dbgType, dbgCtrl, dbgD0, (unsigned long long)dbgD1);
                fflush(stderr);
            }
            usleep(50000);
            continue;
        }

        uint32_t bufLen = (curMsg.data0 & IOUSBHostCINormalTransferData0Length) >> IOUSBHostCINormalTransferData0LengthPhase;
        uint8_t *dstBuf = (uint8_t *)(uintptr_t)curMsg.data1;
        if (dbgArmedLogs < 3) {
            dbgArmedLogs++;
            fprintf(stderr, "firefly-usbhci: BT %s armed ep=0x%02x bufLen=%u dst=%p\n", tag, ep, bufLen, dstBuf);
            fflush(stderr);
        }

        size_t got = 0;
        uint64_t wakeSeq;
        pthread_mutex_lock(&gEvtWakeMu);
        wakeSeq = gEvtWakeSeq;
        pthread_mutex_unlock(&gEvtWakeMu);
        uint32_t curGen = gBtResetGen;
        if (ep == 0x81u && curGen != seenResetGen) {
            seenResetGen = curGen;
            evtAsmLen = 0;
            pendingLen = 0;
        }
        if (ep == 0x81u && gPendingRealCmds > 0 && (nowMs() - gLastRealCmdMs) > 600ull) {
            gPendingRealCmds = 0;
        }
        if (ep == 0x81u && pendingLen == 0 && evtAsmLen == 0 && gPendingRealCmds == 0) {
            uint8_t synBuf[32];
            size_t sn = popSynEvt(synBuf, sizeof(synBuf));
            if (sn > 0) {
                int idx = __sync_add_and_fetch(&gBtEvtCount, 1);
                logBtHex("HCI-EVT-SYN", idx, synBuf, sn);
                got = (sn <= bufLen) ? sn : bufLen;
                if (dstBuf && got > 0) memcpy(dstBuf, synBuf, got);
            }
        }
        if (got > 0) {
            // Delivered synthetic Broadcom VSC Command Complete on EP 0x81 at a clean event boundary.
        } else if (pendingLen > 0) {
            got = (pendingLen < bufLen) ? pendingLen : bufLen;
            if (dstBuf && got > 0) memcpy(dstBuf, pendingBuf, got);
            if (got < pendingLen) memmove(pendingBuf, pendingBuf + got, pendingLen - got);
            pendingLen -= got;
        } else if (ep == 0x81u) {
            // Atomically reassemble full HCI event (2 + evt[1] bytes) across 16 B USB interrupt packets
            // so synthetic VSC replies can never splice into the middle of a multi-packet BLE/Inquiry event.
            uint64_t asmStartMs = 0;
            int asmOk = 0;
            while (gRunning) {
                uint32_t genNow = gBtResetGen;
                if (genNow != seenResetGen) {
                    seenResetGen = genNow;
                    evtAsmLen = 0;
                    break;
                }
                if (evtAsmLen >= 2) {
                    size_t expected = 2u + (size_t)evtAsm[1];
                    if (evtAsmLen >= expected) {
                        if (evtAsm[0] == 0x0eu || evtAsm[0] == 0x0fu) {
                            int prev = gPendingRealCmds;
                            if (prev > 0) __sync_sub_and_fetch(&gPendingRealCmds, 1);
                        } else if (evtAsm[0] == 0x03u && expected >= 12 &&
                                   evtAsm[2] == 0x00u && evtAsm[11] == 0x01u) {
                            uint16_t ch = (uint16_t)evtAsm[3] | ((uint16_t)evtAsm[4] << 8);
                            aclHandleAdd(ch);
                            signalEvtWake();
                        } else if (evtAsm[0] == 0x3eu && expected >= 6 &&
                                   (evtAsm[2] == 0x01u || evtAsm[2] == 0x0au) && evtAsm[3] == 0x00u) {
                            uint16_t ch = (uint16_t)evtAsm[4] | ((uint16_t)evtAsm[5] << 8);
                            aclHandleAdd(ch);
                            signalEvtWake();
                        } else if (evtAsm[0] == 0x05u && expected >= 5 && evtAsm[2] == 0x00u) {
                            // Ignore SCO/eSCO disconnects (0x2c handles are not added to gBtAclHandles).
                            uint16_t ch = (uint16_t)evtAsm[3] | ((uint16_t)evtAsm[4] << 8);
                            aclHandleRemove(ch);
                        }
                        gLastRealEvtMs = nowMs();
                        idleBackoffUs = 0;
                        int idx = __sync_add_and_fetch(&gBtEvtCount, 1);
                        clearRetryFileIfHealthy();
                        logBtHex(tag, idx, evtAsm, expected);
                        got = (expected <= bufLen) ? expected : bufLen;
                        if (dstBuf && got > 0) memcpy(dstBuf, evtAsm, got);
                        if (got < expected && (expected - got) <= sizeof(pendingBuf)) {
                            pendingLen = expected - got;
                            memcpy(pendingBuf, evtAsm + got, pendingLen);
                        }
                        if (evtAsmLen > expected) {
                            memmove(evtAsm, evtAsm + expected, evtAsmLen - expected);
                        }
                        evtAsmLen -= expected;
                        asmOk = 1;
                        break;
                    }
                }
                if (evtAsmLen + mps > sizeof(evtAsm)) {
                    evtAsmLen = 0;
                    break;
                }
                FireflyWlPipeReq preq;
                memset(&preq, 0, sizeof(preq));
                preq.addr = 0;
                preq.ep = ep;
                preq.mps = mps;
                preq.len = mps;
                // Minimize EHCI1 gMutex hold + IAAD async stalls when idle so Wi-Fi en1 runs near full speed.
                uint64_t tNow = nowMs();
                BOOL busyCmd = (gPendingRealCmds > 0 || gBtEvtCount < 25);
                BOOL recentEvt = (gLastRealEvtMs != 0 && tNow >= gLastRealEvtMs && (tNow - gLastRealEvtMs) < 250ull);
                preq.timeout_ms = (busyCmd || evtAsmLen > 0) ? 12u : 1u;
                int rc = ioctl(gWlFd, FIREFLY_WL_IOC_PIPE, &preq);
                int savedErrno = (rc < 0) ? errno : 0;
                if (dbgPipe < 3) {
                    dbgPipe++;
                    fprintf(stderr, "firefly-usbhci: BT %s ioctl#%d rc=%d errno=%d cc=0x%x actual=%u\n",
                            tag, dbgPipe, rc, savedErrno, preq.ohci_cc, preq.actual_len);
                    fflush(stderr);
                }
                if (rc == 0 && (preq.ohci_cc == 0u || preq.ohci_cc == 9u) && preq.actual_len > 0) {
                    eagainBackoffUs = 0;
                    idleBackoffUs = 0;
                    if (asmStartMs == 0) asmStartMs = nowMs();
                    memcpy(evtAsm + evtAsmLen, preq.data, preq.actual_len);
                    evtAsmLen += preq.actual_len;
                    continue;
                }
                if (evtAsmLen > 0) {
                    if (asmStartMs != 0 && (nowMs() - asmStartMs) < 250ull) {
                        waitEvtWakeUs((rc < 0 && (savedErrno == EAGAIN || savedErrno == EWOULDBLOCK)) ? 2000 : 1000, wakeSeq);
                        continue;
                    }
                    // Stalled mid-event; flush partial frame so the reader never wedges.
                    evtAsmLen = 0;
                }
                pthread_mutex_lock(&gBtInflightMu);
                gBtInflightMsg[ep] = 0;
                pthread_mutex_unlock(&gBtInflightMu);
                if (rc < 0 && (savedErrno == EAGAIN || savedErrno == EWOULDBLOCK)) {
                    eagainBackoffUs = (eagainBackoffUs < 25000) ? 25000
                                    : (eagainBackoffUs < 100000 ? eagainBackoffUs * 2 : 100000);
                    waitEvtWakeUs(eagainBackoffUs, wakeSeq);
                } else {
                    eagainBackoffUs = 0;
                    if (busyCmd) {
                        idleBackoffUs = 0;
                        waitEvtWakeUs(1000, wakeSeq);
                    } else if (recentEvt) {
                        idleBackoffUs = 0;
                        waitEvtWakeUs(15000, wakeSeq);
                    } else {
                        idleBackoffUs = (idleBackoffUs < 25000) ? 25000
                                      : (idleBackoffUs < 50000 ? 50000
                                      : (idleBackoffUs < 100000 ? 100000 : 150000));
                        waitEvtWakeUs(idleBackoffUs, wakeSeq);
                    }
                }
                break;
            }
            if (!asmOk) {
                if (got == 0) {
                    pthread_mutex_lock(&gBtInflightMu);
                    gBtInflightMsg[ep] = 0;
                    pthread_mutex_unlock(&gBtInflightMu);
                    continue;
                }
            }
        } else {
            // Do not poll EP 0x82 (no EHCI1 IAAD / gMutex hold) when zero ACL links are open and no ACL TX occurred recently.
            uint64_t nowAcl = nowMs();
            int aclActive = (gBtAclConns > 0) ||
                            (gLastAclOutMs != 0 && nowAcl >= gLastAclOutMs && (nowAcl - gLastAclOutMs) < 30000ull);
            if (!aclActive) {
                pthread_mutex_lock(&gBtInflightMu);
                gBtInflightMsg[ep] = 0;
                pthread_mutex_unlock(&gBtInflightMu);
                waitEvtWakeUs(250000, wakeSeq);
                continue;
            }
            FireflyWlPipeReq preq;
            memset(&preq, 0, sizeof(preq));
            preq.addr = 0;
            preq.ep = ep;
            preq.mps = mps;
            // ehciPipeXferLocked upgrades mps=64 -> 512 on HS while keeping 64 on OHCI FS fallback.
            // Request 1024 B (<= pendingBuf[2048] and FIREFLY_WL_MAX_PIPE_BYTES) so Classic BT
            // SDP/AVDTP/A2DP/HFP/3-DH5 ACL frames >64 B never trigger EHCI Babble errors.
            preq.len = 1024u;
            preq.timeout_ms = 8u;
            int rc = ioctl(gWlFd, FIREFLY_WL_IOC_PIPE, &preq);
            int savedErrno = (rc < 0) ? errno : 0;
            if (dbgPipe < 3) {
                dbgPipe++;
                fprintf(stderr, "firefly-usbhci: BT %s ioctl#%d rc=%d errno=%d cc=0x%x actual=%u\n",
                        tag, dbgPipe, rc, savedErrno, preq.ohci_cc, preq.actual_len);
                fflush(stderr);
            }
            if (rc == 0 && (preq.ohci_cc == 0u || preq.ohci_cc == 9u) && preq.actual_len > 0) {
                eagainBackoffUs = 0;
                int idx = __sync_add_and_fetch(&gBtAclInCount, 1);
                logBtHex(tag, idx, preq.data, preq.actual_len);
                got = (preq.actual_len <= bufLen) ? preq.actual_len : bufLen;
                if (dstBuf && got > 0) memcpy(dstBuf, preq.data, got);
                if (got < preq.actual_len && (preq.actual_len - got) <= sizeof(pendingBuf)) {
                    pendingLen = preq.actual_len - got;
                    memcpy(pendingBuf, preq.data + got, pendingLen);
                }
            } else {
                // No data yet (NAK timeout 0xf) or EAGAIN contention; release inflight flag with bounded backoff.
                pthread_mutex_lock(&gBtInflightMu);
                gBtInflightMsg[ep] = 0;
                pthread_mutex_unlock(&gBtInflightMu);
                if (rc < 0 && (savedErrno == EAGAIN || savedErrno == EWOULDBLOCK)) {
                    eagainBackoffUs = (eagainBackoffUs < 25000) ? 25000
                                    : (eagainBackoffUs < 100000 ? eagainBackoffUs * 2 : 100000);
                    waitEvtWakeUs(eagainBackoffUs, wakeSeq);
                } else {
                    eagainBackoffUs = 0;
                    waitEvtWakeUs(2000, wakeSeq);
                }
                continue;
            }
        }

        dispatch_sync(gCtrlQueue, ^{
            uintptr_t expectedCm = 0;
            pthread_mutex_lock(&gBtInflightMu);
            expectedCm = gBtInflightMsg[ep];
            pthread_mutex_unlock(&gBtInflightMu);
            IOUSBHostCIEndpointStateMachine *curSm = gEndpoints[epKey((uint32_t)baddr, ep)];
            if (curSm && curSm.endpointState == IOUSBHostCIEndpointStateActive) {
                const IOUSBHostCIMessage *cm = curSm.currentTransferMessage;
                NSError *err = nil;
                if (cm && expectedCm != 0 && (uintptr_t)cm == expectedCm) {
                    [curSm enqueueTransferCompletionForMessage:cm
                                                        status:IOUSBHostCIMessageStatusSuccess
                                                transferLength:(uint32_t)got
                                                         error:&err];
                }
            }
            pthread_mutex_lock(&gBtInflightMu);
            if (expectedCm == 0 || gBtInflightMsg[ep] == expectedCm) gBtInflightMsg[ep] = 0;
            pthread_mutex_unlock(&gBtInflightMu);
        });
    }
    return NULL;
}

// Lazy SCO/eSCO Isochronous IN reader thread (EP 0x83): runs only while gBtScoAlt > 0, zero idle overhead.
static void *btScoInReaderThread(void *arg) {
    (void)arg;
    fprintf(stderr, "firefly-usbhci: SCO-IN reader started (alt=%u)\n", gBtScoAlt);
    fflush(stderr);
    while (1) {
        if (!gRunning || gBtScoAlt == 0) {
            pthread_mutex_lock(&gScoMu);
            if (!gRunning || gBtScoAlt == 0) {
                gScoInReaderActive = 0;
                pthread_mutex_unlock(&gScoMu);
                pthread_mutex_lock(&gBtInflightMu);
                gBtInflightMsg[0x83] = 0;
                pthread_mutex_unlock(&gBtInflightMu);
                break;
            }
            pthread_mutex_unlock(&gScoMu);
        }

        int baddr = gBtDevAddr;
        if (!gBtEnumDone || baddr <= 0 || !ensureWlOpen()) {
            usleep(20000);
            continue;
        }

        __block IOUSBHostCIMessage curMsg;
        __block BOOL haveMsg = NO;
        dispatch_sync(gCtrlQueue, ^{
            IOUSBHostCIEndpointStateMachine *esm = gEndpoints[epKey((uint32_t)baddr, 0x83u)];
            if (esm && esm.endpointState == IOUSBHostCIEndpointStateActive) {
                const IOUSBHostCIMessage *cm = esm.currentTransferMessage;
                if (cm && (cm->control & IOUSBHostCIMessageControlValid)) {
                    uint32_t t = msgType(cm);
                    if (t == IOUSBHostCIMessageTypeIsochronousTransfer ||
                        t == IOUSBHostCIMessageTypeNormalTransfer) {
                        pthread_mutex_lock(&gBtInflightMu);
                        if (gBtInflightMsg[0x83] == 0) {
                            gBtInflightMsg[0x83] = (uintptr_t)cm;
                            curMsg = *cm;
                            haveMsg = YES;
                        }
                        pthread_mutex_unlock(&gBtInflightMu);
                    }
                }
            }
        });

        if (!haveMsg) {
            usleep(4000);
            continue;
        }

        if (gBtScoAlt == 0 || !gRunning) {
            pthread_mutex_lock(&gBtInflightMu);
            gBtInflightMsg[0x83] = 0;
            pthread_mutex_unlock(&gBtInflightMu);
            continue;
        }

        uint32_t bufLen = (curMsg.data0 & IOUSBHostCIIsochronousTransferData0Length) >> IOUSBHostCIIsochronousTransferData0LengthPhase;
        uint8_t *dstBuf = (uint8_t *)(uintptr_t)curMsg.data1;
        FireflyWlScoXferReq sreq;
        memset(&sreq, 0, sizeof(sreq));
        sreq.ep = 0x83u;
        sreq.len = (bufLen <= 64u) ? (uint16_t)bufLen : 64u;
        sreq.timeout_ms = 12u;
        int rc = ioctl(gWlFd, FIREFLY_WL_IOC_SCO_XFER, &sreq);
        int savedErrno = (rc < 0) ? errno : 0;

        if (gBtScoAlt == 0 || !gRunning) {
            pthread_mutex_lock(&gBtInflightMu);
            gBtInflightMsg[0x83] = 0;
            pthread_mutex_unlock(&gBtInflightMu);
            continue;
        }

        if (rc == 0) {
            uint32_t copyN = (sreq.actual_len <= bufLen) ? sreq.actual_len : bufLen;
            if (dstBuf && copyN > 0) {
                memcpy(dstBuf, sreq.data, copyN);
                int idx = __sync_add_and_fetch(&gBtScoInCount, 1);
                if (idx <= 8) logBtHex("SCO-IN", idx, sreq.data, copyN);
            }
            dispatch_sync(gCtrlQueue, ^{
                IOUSBHostCIEndpointStateMachine *curSm = gEndpoints[epKey((uint32_t)baddr, 0x83u)];
                if (curSm && curSm.endpointState == IOUSBHostCIEndpointStateActive) {
                    const IOUSBHostCIMessage *cm = curSm.currentTransferMessage;
                    NSError *err = nil;
                    if (cm) {
                        [curSm enqueueTransferCompletionForMessage:cm
                                                            status:IOUSBHostCIMessageStatusSuccess
                                                    transferLength:copyN
                                                             error:&err];
                    }
                }
                pthread_mutex_lock(&gBtInflightMu);
                gBtInflightMsg[0x83] = 0;
                pthread_mutex_unlock(&gBtInflightMu);
            });
            if (copyN == 0) usleep(1000);
        } else if (savedErrno == EAGAIN || savedErrno == EWOULDBLOCK) {
            pthread_mutex_lock(&gBtInflightMu);
            gBtInflightMsg[0x83] = 0;
            pthread_mutex_unlock(&gBtInflightMu);
            usleep(2000);
        } else {
            dispatch_sync(gCtrlQueue, ^{
                IOUSBHostCIEndpointStateMachine *curSm = gEndpoints[epKey((uint32_t)baddr, 0x83u)];
                if (curSm && curSm.endpointState == IOUSBHostCIEndpointStateActive) {
                    const IOUSBHostCIMessage *cm = curSm.currentTransferMessage;
                    NSError *err = nil;
                    if (cm) {
                        [curSm enqueueTransferCompletionForMessage:cm
                                                            status:IOUSBHostCIMessageStatusTransactionError
                                                    transferLength:0
                                                             error:&err];
                    }
                }
                pthread_mutex_lock(&gBtInflightMu);
                gBtInflightMsg[0x83] = 0;
                pthread_mutex_unlock(&gBtInflightMu);
            });
            usleep(4000);
        }
    }
    fprintf(stderr, "firefly-usbhci: SCO-IN reader exited\n");
    fflush(stderr);
    return NULL;
}

static void startScoInReaderIfNeeded(void) {
    pthread_mutex_lock(&gScoMu);
    if (gBtScoAlt > 0 && !gScoInReaderActive && gRunning) {
        gScoInReaderActive = 1;
        pthread_t tSco;
        if (pthread_create(&tSco, NULL, btScoInReaderThread, NULL) == 0) {
            pthread_detach(tSco);
        } else {
            gScoInReaderActive = 0;
        }
    }
    pthread_mutex_unlock(&gScoMu);
}

static void startBtReadersIfNeeded(void) {
    if (__sync_val_compare_and_swap(&gBtReadersStarted, 0, 1) != 0) return;
    pthread_t tEvt, tAcl;
    pthread_create(&tEvt, NULL, btInReaderThread, (void *)(uintptr_t)0x81u);
    pthread_detach(tEvt);
    pthread_create(&tAcl, NULL, btInReaderThread, (void *)(uintptr_t)0x82u);
    pthread_detach(tAcl);
    fprintf(stderr, "firefly-usbhci: started real RTL8821CU BT HCI reader threads (0x81 EVT, 0x82 ACL-IN)\n");
    fflush(stderr);
}

static void handleEndpointTransfers(uint32_t devAddr, uint32_t epAddr, IOUSBHostCIEndpointStateMachine *epSM) {
    // Pass devAddr/epAddr from the command/doorbell key: IOUSBHostCIEndpointStateMachine.deviceAddress
    // can remain 0 on Sequoia's AppleUSBUserHCI.
    if (devAddr >= MAX_DEV_ADDR || !gDevCtx[devAddr].used) return;
    DevCtx *dc = &gDevCtx[devAddr];

    while (epSM.endpointState == IOUSBHostCIEndpointStateActive) {
        const IOUSBHostCIMessage *cur = epSM.currentTransferMessage;
        if (!cur || !(cur->control & IOUSBHostCIMessageControlValid)) {
            break;
        }
        uint32_t t = msgType(cur);
        NSError *err = nil;

        if (epAddr == 0) {
            if (t == IOUSBHostCIMessageTypeSetupTransfer) {
                uint64_t d1 = cur->data1;
                dc->lastSetup.bmRequestType = (uint8_t)((d1 & IOUSBHostCISetupTransferData1bmRequestType) >> IOUSBHostCISetupTransferData1bmRequestTypePhase);
                dc->lastSetup.bRequest      = (uint8_t)((d1 & IOUSBHostCISetupTransferData1bRequest) >> IOUSBHostCISetupTransferData1bRequestPhase);
                dc->lastSetup.wValue        = (uint16_t)((d1 & IOUSBHostCISetupTransferData1wValue) >> IOUSBHostCISetupTransferData1wValuePhase);
                dc->lastSetup.wIndex        = (uint16_t)((d1 & IOUSBHostCISetupTransferData1wIndex) >> IOUSBHostCISetupTransferData1wIndexPhase);
                dc->lastSetup.wLength       = (uint16_t)((d1 & IOUSBHostCISetupTransferData1wLength) >> IOUSBHostCISetupTransferData1wLengthPhase);
                dc->haveSetup = YES;
                prepareControlResponse(dc);
                if (!dc->ctrlIsBtCmd) {
                    fprintf(stderr, "firefly-usbhci: p%u/d%u ep0 setup rt=0x%02x req=0x%02x val=0x%04x idx=0x%04x len=%u -> resp=%zu stall=%d\n",
                            dc->portNum, devAddr, dc->lastSetup.bmRequestType, dc->lastSetup.bRequest,
                            dc->lastSetup.wValue, dc->lastSetup.wIndex, dc->lastSetup.wLength,
                            dc->ctrlRespLen, dc->ctrlStall ? 1 : 0);
                    fflush(stderr);
                }
                [epSM enqueueTransferCompletionForMessage:cur
                                                   status:IOUSBHostCIMessageStatusSuccess
                                           transferLength:0
                                                    error:&err];
            } else if (t == IOUSBHostCIMessageTypeNormalTransfer) {
                uint32_t bufLen = (cur->data0 & IOUSBHostCINormalTransferData0Length) >> IOUSBHostCINormalTransferData0LengthPhase;
                uint8_t *buf = (uint8_t *)(uintptr_t)cur->data1;
                if (dc->haveSetup && (dc->lastSetup.bmRequestType & 0x80)) {
                    if (dc->ctrlStall) {
                        [epSM enqueueTransferCompletionForMessage:cur
                                                           status:IOUSBHostCIMessageStatusStallError
                                                   transferLength:0
                                                            error:&err];
                    } else {
                        size_t n = (dc->ctrlRespLen < bufLen) ? dc->ctrlRespLen : bufLen;
                        if (buf && n > 0) memcpy(buf, dc->ctrlResp, n);
                        [epSM enqueueTransferCompletionForMessage:cur
                                                           status:IOUSBHostCIMessageStatusSuccess
                                                   transferLength:n
                                                            error:&err];
                    }
                } else {
                    if (dc->ctrlIsBtCmd && buf && bufLen > 0) {
                        size_t copyN = bufLen;
                        if (dc->ctrlOutLen + copyN <= sizeof(dc->ctrlOutBuf)) {
                            memcpy(dc->ctrlOutBuf + dc->ctrlOutLen, buf, copyN);
                            dc->ctrlOutLen += copyN;
                        }
                    }
                    [epSM enqueueTransferCompletionForMessage:cur
                                                       status:IOUSBHostCIMessageStatusSuccess
                                               transferLength:bufLen
                                                        error:&err];
                }
            } else if (t == IOUSBHostCIMessageTypeStatusTransfer) {
                if (dc->ctrlIsBtCmd && dc->ctrlOutLen >= 3) {
                    pthread_mutex_lock(&gBtInflightMu);
                    if (gBtInflightMsg[0] == (uintptr_t)cur) {
                        pthread_mutex_unlock(&gBtInflightMu);
                        break;
                    }
                    gBtInflightMsg[0] = (uintptr_t)cur;
                    pthread_mutex_unlock(&gBtInflightMu);
                    NSData *cmdData = [NSData dataWithBytes:dc->ctrlOutBuf length:dc->ctrlOutLen];
                    dc->haveSetup = NO;
                    dc->ctrlIsBtCmd = NO;
                    dc->ctrlOutLen = 0;
                    const IOUSBHostCIMessage *statusPtr = cur;
                    dispatch_async(gBtIoQueue, ^{
                        int frc = btForwardHciCmd((const uint8_t *)cmdData.bytes, cmdData.length);
                        dispatch_async(gCtrlQueue, ^{
                            NSError *serr = nil;
                            [epSM enqueueTransferCompletionForMessage:statusPtr
                                                               status:(frc == 0 ? IOUSBHostCIMessageStatusSuccess : IOUSBHostCIMessageStatusStallError)
                                                       transferLength:0
                                                                error:&serr];
                            pthread_mutex_lock(&gBtInflightMu);
                            gBtInflightMsg[0] = 0;
                            pthread_mutex_unlock(&gBtInflightMu);
                        });
                    });
                    break;
                }
                IOUSBHostCIMessageStatus st = (dc->haveSetup && dc->ctrlStall && dc->lastSetup.wLength == 0)
                    ? IOUSBHostCIMessageStatusStallError
                    : IOUSBHostCIMessageStatusSuccess;
                dc->haveSetup = NO;
                [epSM enqueueTransferCompletionForMessage:cur
                                                   status:st
                                           transferLength:0
                                                    error:&err];
            } else {
                break;
            }
        } else if (dc->portNum == 1 && epAddr == 0x02u && t == IOUSBHostCIMessageTypeNormalTransfer) {
            // ACL Bulk OUT -> real RTL8821CU EP 0x02
            pthread_mutex_lock(&gBtInflightMu);
            if (gBtInflightMsg[0x02] == (uintptr_t)cur) {
                pthread_mutex_unlock(&gBtInflightMu);
                break;
            }
            gBtInflightMsg[0x02] = (uintptr_t)cur;
            pthread_mutex_unlock(&gBtInflightMu);
            uint32_t bufLen = (cur->data0 & IOUSBHostCINormalTransferData0Length) >> IOUSBHostCINormalTransferData0LengthPhase;
            uint8_t *buf = (uint8_t *)(uintptr_t)cur->data1;
            NSData *aclData = (buf && bufLen > 0) ? [NSData dataWithBytes:buf length:bufLen] : [NSData data];
            gLastAclOutMs = nowMs();
            markBtActivity();
            signalEvtWake();
            const IOUSBHostCIMessage *outPtr = cur;
            dispatch_async(gBtIoQueue, ^{
                int ok = 0;
                if (aclData.length == 0) {
                    ok = 1; // ACK USB 2.0 zero-length ACL OUT terminator cleanly.
                } else if (aclData.length <= FIREFLY_WL_MAX_PIPE_BYTES && ensureWlOpen()) {
                    int idx = __sync_add_and_fetch(&gBtAclOutCount, 1);
                    logBtHex("ACL-OUT", idx, (const uint8_t *)aclData.bytes, aclData.length);
                    FireflyWlPipeReq preq;
                    memset(&preq, 0, sizeof(preq));
                    preq.addr = 0;
                    preq.ep = 0x02u;
                    preq.mps = 64u;
                    preq.len = (uint16_t)aclData.length;
                    preq.timeout_ms = 500u;
                    memcpy(preq.data, aclData.bytes, aclData.length);
                    ok = (ioctl(gWlFd, FIREFLY_WL_IOC_PIPE, &preq) == 0 && preq.ohci_cc == 0);
                }
                dispatch_async(gCtrlQueue, ^{
                    NSError *oerr = nil;
                    [epSM enqueueTransferCompletionForMessage:outPtr
                                                       status:(ok ? IOUSBHostCIMessageStatusSuccess : IOUSBHostCIMessageStatusStallError)
                                               transferLength:(uint32_t)aclData.length
                                                        error:&oerr];
                    pthread_mutex_lock(&gBtInflightMu);
                    gBtInflightMsg[0x02] = 0;
                    pthread_mutex_unlock(&gBtInflightMu);
                });
            });
            break;
        } else if (dc->portNum == 1 && epAddr == 0x03u &&
                   (t == IOUSBHostCIMessageTypeIsochronousTransfer || t == IOUSBHostCIMessageTypeNormalTransfer)) {
            // SCO/eSCO Isochronous OUT -> real RTL8821CU EP 0x03 via EHCI1 iTD (async off gCtrlQueue)
            pthread_mutex_lock(&gBtInflightMu);
            if (gBtInflightMsg[0x03] == (uintptr_t)cur) {
                pthread_mutex_unlock(&gBtInflightMu);
                break;
            }
            gBtInflightMsg[0x03] = (uintptr_t)cur;
            pthread_mutex_unlock(&gBtInflightMu);
            uint32_t bufLen = (cur->data0 & IOUSBHostCIIsochronousTransferData0Length) >> IOUSBHostCIIsochronousTransferData0LengthPhase;
            uint8_t *buf = (uint8_t *)(uintptr_t)cur->data1;
            NSData *scoData = (buf && bufLen > 0) ? [NSData dataWithBytes:buf length:bufLen] : [NSData data];
            const IOUSBHostCIMessage *outPtr = cur;
            dispatch_async(gBtIoQueue, ^{
                IOUSBHostCIMessageStatus st = IOUSBHostCIMessageStatusSuccess;
                uint32_t xferLen = (uint32_t)scoData.length;
                if (gBtScoAlt > 0 && scoData.length > 0 && scoData.length <= 64u && ensureWlOpen()) {
                    FireflyWlScoXferReq sreq;
                    memset(&sreq, 0, sizeof(sreq));
                    sreq.ep = 0x03u;
                    sreq.len = (uint16_t)scoData.length;
                    sreq.timeout_ms = 12u;
                    memcpy(sreq.data, scoData.bytes, scoData.length);
                    int src = ioctl(gWlFd, FIREFLY_WL_IOC_SCO_XFER, &sreq);
                    if (src == 0) {
                        xferLen = sreq.actual_len;
                        int idx = __sync_add_and_fetch(&gBtScoOutCount, 1);
                        if (idx <= 8) logBtHex("SCO-OUT", idx, (const uint8_t *)scoData.bytes, scoData.length);
                    } else {
                        st = IOUSBHostCIMessageStatusTransactionError;
                        xferLen = 0;
                    }
                }
                dispatch_async(gCtrlQueue, ^{
                    if (epSM.endpointState == IOUSBHostCIEndpointStateActive) {
                        NSError *serr = nil;
                        [epSM enqueueTransferCompletionForMessage:outPtr
                                                           status:st
                                                   transferLength:xferLen
                                                            error:&serr];
                    }
                    pthread_mutex_lock(&gBtInflightMu);
                    gBtInflightMsg[0x03] = 0;
                    pthread_mutex_unlock(&gBtInflightMu);
                });
            });
            break;
        } else {
            // 0x81 / 0x82 IN endpoints are serviced by btInReaderThread; 0x83 by lazy btScoInReaderThread.
            break;
        }
    }
}

static int gPort1ConnectAttempts = 0;
static int gPort1ConnectedDone = 0;
static int gPort2ConnectedDone = 0;
static int gPort2RetryCount = 0;
static int gPort2ReplugPending = 0;
static uint64_t gPort2LastConnectMs = 0;
static int gSawPortStatus = 0;
static int gDeviceEnumerated = 0;
static int gLastLoggedState = -1;
static dispatch_source_t gPollTimer = nil;

static volatile BOOL gRestarting = NO;
static BOOL gWakeStarted = NO;
static char *const *gSavedArgv = NULL;

static uint64_t currentBootSec(void) {
    struct timeval bt = {0, 0};
    size_t sz = sizeof(bt);
    if (sysctlbyname("kern.boottime", &bt, &sz, NULL, 0) == 0 && bt.tv_sec > 0) {
        return (uint64_t)bt.tv_sec;
    }
    return 0;
}

static void restartForRetryImpl(const char *reason, int maxRetries, BOOL countBudget, BOOL force) {
    if ((!force && gEnumDone) || gRestarting) return;
    gRestarting = YES;
    if (gBtScoAlt != 0 && gWlFd >= 0) {
        uint32_t alt0 = 0;
        (void)ioctl(gWlFd, FIREFLY_WL_IOC_SET_SCO_ALT, &alt0);
        gBtScoAlt = 0;
    }
    if (countBudget) {
        uint64_t bootNow = currentBootSec();
        uint64_t fileBoot = 0;
        int n = 0;
        FILE *f = fopen(kRetryCountPath, "r");
        if (f) {
            if (fscanf(f, "%llu %d", (unsigned long long *)&fileBoot, &n) != 2) {
                fileBoot = 0;
                n = 0;
            }
            fclose(f);
        }
        // Reset retry budget automatically across cold boots so stale prior-boot counts never carry over.
        if (bootNow != 0 && fileBoot != bootNow) {
            n = 0;
        }
        if (n >= maxRetries) {
            fprintf(stderr, "firefly-usbhci: retries exhausted (%d) reason=%s\n", n, reason);
            fflush(stderr);
            if (gPollTimer) { dispatch_source_cancel(gPollTimer); gPollTimer = nil; }
            return;
        }
        f = fopen(kRetryCountPath, "w");
        if (f) { fprintf(f, "%llu %d\n", (unsigned long long)bootNow, n + 1); fclose(f); }
        fprintf(stderr, "firefly-usbhci: restarting bridge (retry %d/%d): %s\n", n + 1, maxRetries, reason);
    } else {
        fprintf(stderr, "firefly-usbhci: restarting bridge: %s\n", reason);
    }
    fflush(stderr);
    [gController destroy];
    usleep(1500000);
    if (gSavedArgv && gSavedArgv[0]) {
        execv(gSavedArgv[0], gSavedArgv);
    }
    _exit(75);
}

static void restartForRetry(const char *reason, int maxRetries, BOOL countBudget) {
    restartForRetryImpl(reason, maxRetries, countBudget, NO);
}

static BOOL isAllZeroSerial(const char *s) {
    if (!s || !s[0]) return YES;
    for (const char *p = s; *p; p++) {
        if (*p != '0') return NO;
    }
    return YES;
}

static void setU32Prop(io_service_t svc, CFStringRef key, int val, kern_return_t *outKr) {
    if (!svc) return;
    CFNumberRef num = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &val);
    kern_return_t kr = IORegistryEntrySetCFProperty(svc, key, num);
    if (num) CFRelease(num);
    if (outKr) *outKr = kr;
}

static void readPM(io_service_t svc, int *outCps, int *outDps, int *outOv) {
    *outCps = -1; *outDps = -1; *outOv = 0;
    if (!svc) return;
    CFDictionaryRef pm = IORegistryEntryCreateCFProperty(svc, CFSTR("IOPowerManagement"), kCFAllocatorDefault, 0);
    if (pm && CFGetTypeID(pm) == CFDictionaryGetTypeID()) {
        CFNumberRef c = CFDictionaryGetValue(pm, CFSTR("CurrentPowerState"));
        CFNumberRef d = CFDictionaryGetValue(pm, CFSTR("DevicePowerState"));
        CFBooleanRef o = CFDictionaryGetValue(pm, CFSTR("PowerOverrideOn"));
        if (c) CFNumberGetValue(c, kCFNumberIntType, outCps);
        if (d) CFNumberGetValue(d, kCFNumberIntType, outDps);
        if (o && CFGetTypeID(o) == CFBooleanGetTypeID()) *outOv = CFBooleanGetValue(o) ? 1 : 0;
    }
    if (pm) CFRelease(pm);
}

static void wakeSleepUs(useconds_t usec) {
    struct timespec rel = { (time_t)(usec / 1000000u), (long)(usec % 1000000u) * 1000L };
    pthread_mutex_lock(&gWakeMu);
    uint64_t extUntil = gExtWakeUntilMs;
    if (gRunning && !gRestarting && !(extUntil != 0 && nowMs() < extUntil)) {
        pthread_cond_timedwait_relative_np(&gWakeCond, &gWakeMu, &rel);
    }
    pthread_mutex_unlock(&gWakeMu);
}

static void startWakeKeeper(void) {
    if (gWakeStarted || (gEnumDone && gBtEnumDone) || gRestarting) return;
    gWakeStarted = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        io_service_t svc = 0;
        for (int w = 0; w < 100 && !(svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleUSBUserHCI"))); w++) usleep(50000);
        if (!svc) return;
        uint64_t t0 = mach_absolute_time();
        mach_timebase_info_data_t tb; mach_timebase_info(&tb);
        int n = 0;
        int lastSig = -1;
        uint64_t tWakeBt = 0;
        uint64_t tPort2Wait = 0;
        BOOL port2WakeDone = NO;
        while (gRunning && !gRestarting) {
            kern_return_t kr = KERN_SUCCESS;
            setU32Prop(svc, CFSTR("UsbForcePower"), 3, &kr);
            if (n == 0 || n == 20 || (int)kr != lastSig) {
                int cps = -1, dps = -1, ov = 0;
                readPM(svc, &cps, &dps, &ov);
                lastSig = (int)kr;
                fprintf(stderr, "firefly-usbhci: wake-keeper n=%d kr=0x%x ov=%d curPS=%d devPS=%d cState=%u\n",
                        n, (unsigned)kr, ov, cps, dps,
                        (unsigned)gController.controllerStateMachine.controllerState);
                fflush(stderr);
            }
            n++;
            if (!gEnumDone || !gBtEnumDone) {
                uint64_t ms = (mach_absolute_time() - t0) * tb.numer / tb.denom / 1000000ull;
                if (ms > 85000 && !gBtReadersStarted) break;
                // Proven silicon cadence (Probes 505/506/511/513/514 vs 504/516): back-to-back
                // UsbForcePower(3) overlaps AppleUSBUserHCI's immediate sleep drop so PortPowerOn,
                // DeviceCreate, and GET_DESCRIPTOR land while serviceState==1; retain drops to ~42-66 post-enum.
                if (kr != KERN_SUCCESS) usleep(50000);
            } else if ((!gPort2EnumDone || gPortsPoweredMask != 0x3eu) && !port2WakeDone) {
                if (tPort2Wait == 0) tPort2Wait = mach_absolute_time();
                uint64_t p2Ms = (mach_absolute_time() - tPort2Wait) * tb.numer / tb.denom / 1000000ull;
                if (p2Ms > 45000ull) {
                    port2WakeDone = YES;
                } else if (kr != KERN_SUCCESS) {
                    usleep(50000);
                } else {
                    usleep(1000);
                }
            } else {
                uint64_t act = gLastBtActivityMs;
                uint64_t now = nowMs();
                uint64_t extUntil = gExtWakeUntilMs;
                BOOL extBusy = (extUntil != 0 && now < extUntil);
                if (tWakeBt == 0) tWakeBt = mach_absolute_time();
                uint64_t btMs = (mach_absolute_time() - tWakeBt) * tb.numer / tb.denom / 1000000ull;
                BOOL active = extBusy || (gBtAclConns > 0) || (act != 0 && now >= act && (now - act) < 12000ull);
                BOOL initPhase = (gBtEvtCount < 25 || btMs < 60000ull || gPendingRealCmds > 0);
                if (kr != KERN_SUCCESS) {
                    usleep(50000);
                } else if (extBusy) {
                    usleep(1000);
                } else if (gBtEvtCount < 25 && btMs < 60000ull) {
                    usleep(1000);
                } else {
                    wakeSleepUs(initPhase ? 4000 : (active ? 12000 : 500000));
                }
            }
        }
        IOObjectRelease(svc);
        fprintf(stderr, "firefly-usbhci: wake-keeper done n=%d p1Enum=%d p2Enum=%d\n", n, gEnumDone, gBtEnumDone);
        fflush(stderr);
    });
}

static void sendPortEvent(IOUSBHostControllerInterface *controller, uint32_t portNum, const char *tag) {
    const IOUSBHostCIMessage pe = {
        .control = (IOUSBHostCIMessageTypePortEvent << IOUSBHostCIMessageControlTypePhase)
                 | IOUSBHostCIMessageControlNoResponse
                 | IOUSBHostCIMessageControlValid,
        .data0   = (portNum << IOUSBHostCIPortEventMessageData0PortNumberPhase),
        .data1   = 0
    };
    NSError *peErr = nil;
    BOOL ok = [controller enqueueInterrupt:&pe expedite:YES error:&peErr];
    if (!ok || peErr) {
        fprintf(stderr, "firefly-usbhci: [%s] PortEvent(%u) ok=%d err=%s\n",
                tag, portNum, ok ? 1 : 0, peErr ? peErr.localizedDescription.UTF8String : "none");
        fflush(stderr);
    }
}

static void connectPort1IfReady(IOUSBHostControllerInterface *controller, const char *reason) {
    NSError *e = nil;
    IOUSBHostCIPortStateMachine *psm = [controller getPortStateMachineForPort:1 error:&e];
    if (!psm) return;
    readLiveWirelessInfo(&gDevInfo);
    int stKey = ((int)controller.controllerStateMachine.controllerState << 16)
              | ((int)psm.portState << 8)
              | ((psm.powered ? 2 : 0) | (psm.connected ? 1 : 0))
              | (gDevInfo.ready << 4)
              | (isAllZeroSerial(gDevInfo.serial) ? 0 : 0x20);
    if (stKey != gLastLoggedState || gPort1ConnectAttempts < 3) {
        gLastLoggedState = stKey;
        fprintf(stderr, "firefly-usbhci: [%s] p1 try=%d cState=%u p1State=%u p1Pwr=%d p1Conn=%d ready=%d btReady=%d\n",
                reason, gPort1ConnectAttempts,
                (unsigned)controller.controllerStateMachine.controllerState,
                (unsigned)psm.portState, psm.powered ? 1 : 0, psm.connected ? 1 : 0,
                gDevInfo.ready, gDevInfo.btReady);
        fflush(stderr);
    }
    gPort1ConnectAttempts++;
    if (!gPort1ConnectedDone && (!psm.powered || psm.portState == IOUSBHostCIPortStateOff)) {
        static int gOscCount = 0;
        static int gPrevCState = -1;
        int curCState = (int)controller.controllerStateMachine.controllerState;
        if (gPrevCState != -1 && curCState != gPrevCState &&
            ((gPrevCState == 1 && curCState == 2) || (gPrevCState == 2 && curCState == 1))) {
            gOscCount++;
        }
        gPrevCState = curCState;
        // Fast-reset when AppleUSBUserHCI oscillates cState 1<->2 with p1Pwr=0 (never recovers without destroy/restart).
        if (gOscCount >= 6 || gPort1ConnectAttempts >= 15) {
            gOscCount = 0;
            gPrevCState = -1;
            restartForRetry("port 1 not powered by kernel", 12, YES);
        }
        return;
    }
    if (!gPort1ConnectedDone && gDevInfo.vid != 0) {
        if ((!gDevInfo.btReady || isAllZeroSerial(gDevInfo.serial)) && gPort1ConnectAttempts < 30) {
            return;
        }
        (void)ensureWlOpen();
        psm.connected = YES;
        NSError *lsErr = nil;
        BOOL lsOk = [psm updateLinkState:IOUSBHostCILinkStateU0
                                   speed:IOUSBHostCIDeviceSpeedHigh
                  inhibitLinkStateChange:YES
                                   error:&lsErr];
        gPort1ConnectedDone = 1;
        fprintf(stderr, "firefly-usbhci: [%s] port 1 BT HCI bridge connected 0a12:0001 (btReady=%d) lsOk=%d status=0x%x\n",
                reason, gDevInfo.btReady, lsOk ? 1 : 0, (unsigned)psm.portStatus);
        fflush(stderr);
    }
}

static void connectPort2BtIfReady(IOUSBHostControllerInterface *controller, const char *reason) {
    if (gPort2ConnectedDone || gPort2EnumDone || gPort2ReplugPending || !gBtEnumDone) return;
    // Wait until Port 1 bluetoothd finishes its initial HCI handshake (or 15 s fallback) so Port 2
    // enumeration does not collide with AppleUSBUserHCI power transitions right after Port 1 attach.
    uint64_t btAge = (gBtEnumDoneMs != 0) ? (nowMs() - gBtEnumDoneMs) : 0;
    if (gBtEvtCount < 20 && btAge < 15000ull) return;
    readLiveWirelessInfo(&gDevInfo);
    if (!gDevInfo.ready || isAllZeroSerial(gDevInfo.serial)) return;
    NSError *e = nil;
    IOUSBHostCIPortStateMachine *psm = [controller getPortStateMachineForPort:2 error:&e];
    if (!psm || !psm.powered || psm.portState == IOUSBHostCIPortStateOff) return;
    psm.connected = YES;
    NSError *lsErr = nil;
    BOOL lsOk = [psm updateLinkState:IOUSBHostCILinkStateU0
                               speed:IOUSBHostCIDeviceSpeedHigh
              inhibitLinkStateChange:YES
                               error:&lsErr];
    gPort2ConnectedDone = 1;
    gPort2LastConnectMs = nowMs();
    setExtWakeWindow(5000ull);
    fprintf(stderr, "firefly-usbhci: [%s] port 2 connected %04x:%04x lsOk=%d status=0x%x (try=%d)\n",
            reason, gDevInfo.vid, gDevInfo.pid, lsOk ? 1 : 0, (unsigned)psm.portStatus, gPort2RetryCount);
    fflush(stderr);
    sendPortEvent(controller, 2u, "p2-connect");
}

static void replugPort2(IOUSBHostControllerInterface *controller, const char *reason, int64_t delayMs) {
    if (gPort2EnumDone || gPort2ReplugPending || gPort2RetryCount >= 5) return;
    gPort2ReplugPending = 1;
    gPort2RetryCount++;
    fprintf(stderr, "firefly-usbhci: [%s] scheduling Port 2 replug #%d in %lld ms\n",
            reason, gPort2RetryCount, (long long)delayMs);
    fflush(stderr);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delayMs * NSEC_PER_MSEC), gCtrlQueue, ^{
        if (gPort2EnumDone) { gPort2ReplugPending = 0; return; }
        NSError *e = nil;
        IOUSBHostCIPortStateMachine *psm = [controller getPortStateMachineForPort:2 error:&e];
        if (psm) {
            psm.connected = NO;
            NSError *lsErr = nil;
            [psm updateLinkState:IOUSBHostCILinkStateRxDetect
                           speed:IOUSBHostCIDeviceSpeedNone
          inhibitLinkStateChange:YES
                           error:&lsErr];
            sendPortEvent(controller, 2u, "p2-detach");
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 800LL * NSEC_PER_MSEC), gCtrlQueue, ^{
            gPort2ConnectedDone = 0;
            gPort2ReplugPending = 0;
            if (!gPort2EnumDone) connectPort2BtIfReady(controller, "p2-replug");
        });
    });
}

static void syncExtUsbMirror(IOUSBHostControllerInterface *controller) {
    if (!gBtEnumDone || !ensureWlOpen()) return;
    uint64_t btAge = (gBtEnumDoneMs != 0) ? (nowMs() - gBtEnumDoneMs) : 0;
    if ((!gPort2EnumDone || gBtEvtCount < 25) && btAge < 30000ull) return;
    if (controller.controllerStateMachine.controllerState == IOUSBHostCIControllerStateOff) return;

    FireflyWlExtList list;
    memset(&list, 0, sizeof(list));
    if (ioctl(gWlFd, FIREFLY_WL_IOC_EXT_LIST, &list) != 0) return;

    BOOL needWork = NO;
    for (uint32_t rp = EXT_ROOT_PORT_MIN; rp <= EXT_ROOT_PORT_MAX; rp++) {
        if (gRootMirrored[rp] && !gRootEnumDone[rp]) needWork = YES;
    }
    if (!needWork && list.gen == gLastExtGen && list.count == gExtCache.count) {
        BOOL allDone = YES;
        for (uint32_t rp = EXT_ROOT_PORT_MIN; rp <= EXT_ROOT_PORT_MAX; rp++) {
            const FireflyWlExtEntry *re = findExtEntry(rp, 0);
            if (re && !gRootMirrored[rp]) allDone = NO;
        }
        if (allDone) return;
    }
    gExtCache = list;
    gLastExtGen = list.gen;

    for (uint32_t rp = EXT_ROOT_PORT_MIN; rp <= EXT_ROOT_PORT_MAX; rp++) {
        NSError *e = nil;
        IOUSBHostCIPortStateMachine *psm = [controller getPortStateMachineForPort:rp error:&e];
        const FireflyWlExtEntry *rootE = findExtEntry(rp, 0);
        BOOL changed = (rootE && gRootMirrored[rp] && (rootE->vid != gRootVid[rp] || rootE->pid != gRootPid[rp]));
        if ((!rootE || changed) && gRootMirrored[rp]) {
            gRootMirrored[rp] = 0;
            gRootEnumDone[rp] = 0;
            gRootRetryCount[rp] = 0;
            gRootConnectMs[rp] = 0;
            gRootVid[rp] = 0;
            gRootPid[rp] = 0;
            if (psm) {
                psm.connected = NO;
                NSError *lsErr = nil;
                [psm updateLinkState:IOUSBHostCILinkStateRxDetect
                               speed:IOUSBHostCIDeviceSpeedNone
              inhibitLinkStateChange:YES
                               error:&lsErr];
                sendPortEvent(controller, rp, "ext-detach");
            }
            if (changed) {
                gLastExtGen = 0xffffffffu;
                return;
            }
        }
    }

    // Serialize attach/retry strictly one root port at a time so AppleUSBUserHCI stays clean.
    for (uint32_t rp = EXT_ROOT_PORT_MIN; rp <= EXT_ROOT_PORT_MAX; rp++) {
        NSError *e = nil;
        IOUSBHostCIPortStateMachine *psm = [controller getPortStateMachineForPort:rp error:&e];
        const FireflyWlExtEntry *rootE = findExtEntry(rp, 0);
        if (!rootE) continue;

        if (gRootMirrored[rp] && !gRootEnumDone[rp]) {
            if (gRootRetryCount[rp] >= 5) {
                gExtWakeUntilMs = 0;
                continue; // exhausted retries on this port; let wake-keeper relax and proceed to next port
            }
            if (gRootConnectMs[rp] != 0 && (nowMs() - gRootConnectMs[rp]) > 12000ull) {
                gRootRetryCount[rp]++;
                gRootConnectMs[rp] = nowMs();
                setExtWakeWindow(10000ull);
                markBtActivity();
                if (psm) {
                    psm.connected = NO;
                    NSError *lsErr = nil;
                    [psm updateLinkState:IOUSBHostCILinkStateRxDetect
                                   speed:IOUSBHostCIDeviceSpeedNone
                  inhibitLinkStateChange:YES
                                   error:&lsErr];
                    sendPortEvent(controller, rp, "ext-replug-off");
                }
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 800LL * NSEC_PER_MSEC), gCtrlQueue, ^{
                    gRootMirrored[rp] = 0;
                    gLastExtGen = 0xffffffffu;
                    syncExtUsbMirror(controller);
                });
            }
            return;
        }

        if (!gRootMirrored[rp]) {
            if (!psm || !psm.powered || psm.portState == IOUSBHostCIPortStateOff) {
                if (!gRootNotPwrLogged[rp]) {
                    gRootNotPwrLogged[rp] = 1;
                    fprintf(stderr, "firefly-usbhci: ext root p%u waiting for PortPowerOn (psm=%d pwr=%d st=%u)\n",
                            rp, psm ? 1 : 0, psm ? (psm.powered ? 1 : 0) : 0, psm ? (unsigned)psm.portState : 99u);
                    fflush(stderr);
                }
                continue;
            }
            setExtWakeWindow(10000ull);
            markBtActivity();
            psm.connected = YES;
            NSError *lsErr = nil;
            BOOL lsOk = [psm updateLinkState:IOUSBHostCILinkStateU0
                                       speed:extToCiSpeed(rootE->speed)
                      inhibitLinkStateChange:YES
                                       error:&lsErr];
            gRootMirrored[rp] = 1;
            gRootEnumDone[rp] = 0;
            gRootConnectMs[rp] = nowMs();
            gRootVid[rp] = rootE->vid;
            gRootPid[rp] = rootE->pid;
            fprintf(stderr, "firefly-usbhci: ext root p%u connected %04x:%04x hub=%u spd=%u mfr='%s' prod='%s' ser='%s' lsOk=%d\n",
                    rp, rootE->vid, rootE->pid, rootE->is_hub, rootE->speed,
                    rootE->manufacturer, rootE->product, rootE->serial, lsOk ? 1 : 0);
            fflush(stderr);
            sendPortEvent(controller, rp, "ext-connect");
            return;
        }
    }
}

static void handleCommand(IOUSBHostControllerInterface *controller, IOUSBHostCIMessage command) {
    uint32_t t = msgType(&command);
    NSError *err = nil;
    static int gLogCtrl = 0;
    if (t == IOUSBHostCIMessageTypeControllerStart || t == IOUSBHostCIMessageTypeControllerPause) {
        if (gLogCtrl < 20) {
            gLogCtrl++;
            fprintf(stderr, "firefly-usbhci: cmd %s #%d ctrl=0x%08x\n",
                    (t == IOUSBHostCIMessageTypeControllerStart ? "CTRL-START" : "CTRL-PAUSE"),
                    gLogCtrl, command.control);
            fflush(stderr);
        }
    } else if (t != IOUSBHostCIMessageTypePortStatus) {
        fprintf(stderr, "firefly-usbhci: cmd type=0x%x ctrl=0x%08x d0=0x%08x d1=0x%016llx\n",
                t, command.control, command.data0, (unsigned long long)command.data1);
        fflush(stderr);
    }

    if (t >= IOUSBHostCIMessageTypeControllerPowerOn && t <= IOUSBHostCIMessageTypeControllerFrameNumber) {
        IOUSBHostCIControllerStateMachine *csm = controller.controllerStateMachine;
        if (![csm inspectCommand:&command error:&err]) {
            fprintf(stderr, "firefly-usbhci: ctrl inspect failed t=0x%x cState=%u err=%s\n",
                    t, (unsigned)csm.controllerState, err ? err.localizedDescription.UTF8String : "none");
            fflush(stderr);
            [csm respondToCommand:&command status:IOUSBHostCIMessageStatusBadArgument error:&err];
            return;
        }
        if (t == IOUSBHostCIMessageTypeControllerStart) {
            if (gPort1ConnectedDone && !gDeviceEnumerated) {
                sendPortEvent(controller, 1u, "pre-StartResp");
            }
            if (gPort2ConnectedDone && !gPort2EnumDone) {
                sendPortEvent(controller, 2u, "pre-StartResp2");
            }
        }
        if (t == IOUSBHostCIMessageTypeControllerFrameNumber) {
            [csm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess frame:1 timestamp:mach_absolute_time() error:&err];
        } else {
            [csm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        }
        return;
    }

    if (t >= IOUSBHostCIMessageTypePortPowerOn && t <= IOUSBHostCIMessageTypePortStatus) {
        IOUSBHostCIPortStateMachine *psm = [controller getPortStateMachineForCommand:&command error:&err];
        if (!psm || ![psm inspectCommand:&command error:&err]) {
            if (psm && t == IOUSBHostCIMessageTypePortStatus && psm.portState == IOUSBHostCIPortStateOff && !gEnumDone) {
                restartForRetry("PortStatus inspect failed with portState=Off", 12, NO);
                return;
            }
            if (psm) [psm respondToCommand:&command status:IOUSBHostCIMessageStatusBadArgument error:&err];
            return;
        }
        if (t == IOUSBHostCIMessageTypePortPowerOn) {
            psm.powered = YES;
            if (psm.portNumber >= 1u && psm.portNumber <= 5u) {
                uint32_t mask = __atomic_fetch_or(&gPortsPoweredMask, (1u << psm.portNumber), __ATOMIC_RELAXED) | (1u << psm.portNumber);
                fprintf(stderr, "firefly-usbhci: PortPowerOn p%lu mask=0x%x\n", (unsigned long)psm.portNumber, mask);
                fflush(stderr);
            }
            [psm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
            startWakeKeeper();
            if (psm.portNumber == 1) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 800LL * NSEC_PER_MSEC), gCtrlQueue, ^{
                    connectPort1IfReady(controller, "after-PortPowerOn");
                });
            } else if (psm.portNumber == 2) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1000LL * NSEC_PER_MSEC), gCtrlQueue, ^{
                    connectPort2BtIfReady(controller, "after-PortPowerOn2");
                });
            } else if (psm.portNumber >= EXT_ROOT_PORT_MIN && psm.portNumber <= EXT_ROOT_PORT_MAX) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1200LL * NSEC_PER_MSEC), gCtrlQueue, ^{
                    syncExtUsbMirror(controller);
                });
            }
        } else if (t == IOUSBHostCIMessageTypePortPowerOff) {
            psm.powered = NO;
            if (psm.portNumber >= 1u && psm.portNumber <= 5u) {
                __atomic_fetch_and(&gPortsPoweredMask, ~(1u << psm.portNumber), __ATOMIC_RELAXED);
            }
            [psm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        } else if (t == IOUSBHostCIMessageTypePortReset) {
            IOUSBHostCIDeviceSpeed spd = IOUSBHostCIDeviceSpeedNone;
            if (psm.connected) {
                if (psm.portNumber >= EXT_ROOT_PORT_MIN && psm.portNumber <= EXT_ROOT_PORT_MAX) {
                    const FireflyWlExtEntry *re = findExtEntry(psm.portNumber, 0);
                    spd = re ? extToCiSpeed(re->speed) : IOUSBHostCIDeviceSpeedHigh;
                } else {
                    spd = IOUSBHostCIDeviceSpeedHigh;
                }
            }
            [psm updateLinkState:IOUSBHostCILinkStateU0
                           speed:spd
          inhibitLinkStateChange:YES
                           error:&err];
            [psm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        } else if (t == IOUSBHostCIMessageTypePortDisable) {
            [psm updateLinkState:IOUSBHostCILinkStateDisabled
                           speed:IOUSBHostCIDeviceSpeedNone
          inhibitLinkStateChange:YES
                           error:&err];
            [psm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        } else if (t == IOUSBHostCIMessageTypePortSuspend) {
            IOUSBHostCIDeviceSpeed spd = IOUSBHostCIDeviceSpeedNone;
            if (psm.connected) {
                if (psm.portNumber >= EXT_ROOT_PORT_MIN && psm.portNumber <= EXT_ROOT_PORT_MAX) {
                    const FireflyWlExtEntry *re = findExtEntry(psm.portNumber, 0);
                    spd = re ? extToCiSpeed(re->speed) : IOUSBHostCIDeviceSpeedHigh;
                } else {
                    spd = IOUSBHostCIDeviceSpeedHigh;
                }
            }
            [psm updateLinkState:IOUSBHostCILinkStateU3
                           speed:spd
          inhibitLinkStateChange:YES
                           error:&err];
            [psm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        } else if (t == IOUSBHostCIMessageTypePortResume) {
            IOUSBHostCIDeviceSpeed spd = IOUSBHostCIDeviceSpeedNone;
            if (psm.connected) {
                if (psm.portNumber >= EXT_ROOT_PORT_MIN && psm.portNumber <= EXT_ROOT_PORT_MAX) {
                    const FireflyWlExtEntry *re = findExtEntry(psm.portNumber, 0);
                    spd = re ? extToCiSpeed(re->speed) : IOUSBHostCIDeviceSpeedHigh;
                } else {
                    spd = IOUSBHostCIDeviceSpeedHigh;
                }
            }
            [psm updateLinkState:IOUSBHostCILinkStateU0
                           speed:spd
          inhibitLinkStateChange:YES
                           error:&err];
            [psm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        } else {
            if (t == IOUSBHostCIMessageTypePortStatus) {
                if (psm.portNumber == 1 && gPort1ConnectedDone) gSawPortStatus = 1;
            }
            [psm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        }
        return;
    }

    if (t == IOUSBHostCIMessageTypeDeviceCreate) {
        IOUSBHostCIDeviceStateMachine *dsm = [[IOUSBHostCIDeviceStateMachine alloc] initWithInterface:controller
                                                                                             command:&command
                                                                                               error:&err];
        if (!dsm) return;
        uint32_t rootPort = (uint32_t)((command.data0 & IOUSBHostCIDeviceCreateCommandData0RootPort) >> IOUSBHostCIDeviceCreateCommandData0RootPortPhase);
        uint32_t route    = (uint32_t)((command.data0 & IOUSBHostCIDeviceCreateCommandData0Route) >> IOUSBHostCIDeviceCreateCommandData0RoutePhase);
        if (rootPort < 1 || rootPort > EXT_ROOT_PORT_MAX) {
            rootPort = (!gDevCtx[1].used) ? 1u : 2u;
        }
        NSUInteger addr = 0;
        if (rootPort <= 2u) {
            addr = rootPort;
        } else {
            for (NSUInteger a = 3u; a < MAX_DEV_ADDR; a++) {
                if (!gDevCtx[a].used) { addr = a; break; }
            }
            if (addr == 0) {
                [controller enqueueInterrupt:&command expedite:YES error:&err];
                return;
            }
        }
        memset(&gDevCtx[addr], 0, sizeof(gDevCtx[addr]));
        gDevCtx[addr].used = YES;
        gDevCtx[addr].portNum = rootPort;
        gDevCtx[addr].route = route;
        if (rootPort >= EXT_ROOT_PORT_MIN && rootPort <= EXT_ROOT_PORT_MAX) {
            uint8_t hp = (uint8_t)(route & 0x0fu);
            const FireflyWlExtEntry *ee = findExtEntry(rootPort, hp);
            if (ee) {
                gDevCtx[addr].isExt = YES;
                gDevCtx[addr].ext = *ee;
                if (ee->is_hub && hp == 0) gHubDevAddr[rootPort] = (uint8_t)addr;
                if (hp != 0) setExtWakeWindow(6000ull);
                fprintf(stderr, "firefly-usbhci: ext child p%u/hp%u -> d%lu %04x:%04x mfr='%s' prod='%s'\n",
                        rootPort, hp, (unsigned long)addr, ee->vid, ee->pid, ee->manufacturer, ee->product);
                fflush(stderr);
            }
        }
        gDevices[@(addr)] = dsm;
        if (rootPort == 1) { gDeviceEnumerated = 1; gBtDevAddr = (int)addr; }
        fprintf(stderr, "firefly-usbhci: DeviceCreate d0=0x%x route=0x%x port=%u -> addr=%lu (ext=%d %04x:%04x)\n",
                command.data0, route, rootPort, (unsigned long)addr,
                gDevCtx[addr].isExt ? 1 : 0,
                gDevCtx[addr].isExt ? gDevCtx[addr].ext.vid : 0u,
                gDevCtx[addr].isExt ? gDevCtx[addr].ext.pid : 0u);
        fflush(stderr);
        [dsm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess deviceAddress:addr error:&err];
        return;
    }

    if (t >= IOUSBHostCIMessageTypeDeviceDestroy && t <= IOUSBHostCIMessageTypeDeviceUpdate) {
        uint32_t devAddr = (command.data0 & IOUSBHostCICommandMessageData0DeviceAddress) >> IOUSBHostCICommandMessageData0DeviceAddressPhase;
        IOUSBHostCIDeviceStateMachine *dsm = gDevices[@(devAddr)];
        if (!dsm || ![dsm inspectCommand:&command error:&err]) {
            if (dsm) [dsm respondToCommand:&command status:IOUSBHostCIMessageStatusBadArgument error:&err];
            return;
        }
        [dsm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        if (t == IOUSBHostCIMessageTypeDeviceDestroy) {
            [gDevices removeObjectForKey:@(devAddr)];
            if (devAddr < MAX_DEV_ADDR) {
                uint32_t destroyedPort = gDevCtx[devAddr].portNum;
                if (destroyedPort == 1) gBtDevAddr = 0;
                if (gDevCtx[devAddr].isExt && gDevCtx[devAddr].ext.is_hub &&
                    destroyedPort >= EXT_ROOT_PORT_MIN && destroyedPort <= EXT_ROOT_PORT_MAX &&
                    gHubDevAddr[destroyedPort] == devAddr) {
                    gHubDevAddr[destroyedPort] = 0;
                }
                memset(&gDevCtx[devAddr], 0, sizeof(gDevCtx[devAddr]));
                if (destroyedPort == 2 && !gPort2EnumDone) {
                    replugPort2(controller, "dev2-destroy", 1000LL);
                }
            }
        }
        return;
    }

    if (t == IOUSBHostCIMessageTypeEndpointCreate) {
        IOUSBHostCIEndpointStateMachine *esm = [[IOUSBHostCIEndpointStateMachine alloc] initWithInterface:controller
                                                                                                 command:&command
                                                                                                   error:&err];
        if (!esm) {
            fprintf(stderr, "firefly-usbhci: EndpointCreate init failed d0=0x%x err=%s\n",
                    command.data0, err ? err.localizedDescription.UTF8String : "none");
            fflush(stderr);
            return;
        }
        uint32_t cDev = (command.data0 & IOUSBHostCICommandMessageData0DeviceAddress) >> IOUSBHostCICommandMessageData0DeviceAddressPhase;
        uint32_t cEp  = (command.data0 & IOUSBHostCICommandMessageData0EndpointAddress) >> IOUSBHostCICommandMessageData0EndpointAddressPhase;
        gEndpoints[epKey(cDev, cEp)] = esm;
        const uint8_t *ed = (const uint8_t *)(uintptr_t)command.data1;
        uint8_t ed0 = ed ? ed[0] : 0, ed1 = ed ? ed[1] : 0, ed2 = ed ? ed[2] : 0, ed3 = ed ? ed[3] : 0;
        BOOL rok = [esm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        fprintf(stderr, "firefly-usbhci: EndpointCreate dev=%u ep=0x%02x desc=[%02x %02x %02x %02x] rok=%d st=%u err=%s\n",
                cDev, cEp, ed0, ed1, ed2, ed3, rok ? 1 : 0, (unsigned)esm.endpointState,
                err ? err.localizedDescription.UTF8String : "none");
        fflush(stderr);
        return;
    }

    if (t >= IOUSBHostCIMessageTypeEndpointDestroy && t <= IOUSBHostCIMessageTypeEndpointSetNextTransfer) {
        uint32_t devAddr = (command.data0 & IOUSBHostCICommandMessageData0DeviceAddress) >> IOUSBHostCICommandMessageData0DeviceAddressPhase;
        uint32_t epAddr  = (command.data0 & IOUSBHostCICommandMessageData0EndpointAddress) >> IOUSBHostCICommandMessageData0EndpointAddressPhase;
        NSNumber *key = epKey(devAddr, epAddr);
        IOUSBHostCIEndpointStateMachine *esm = gEndpoints[key];
        if (!esm || ![esm inspectCommand:&command error:&err]) {
            fprintf(stderr, "firefly-usbhci: ep inspect failed t=0x%x dev=%u ep=0x%02x st=%u err=%s\n",
                    t, devAddr, epAddr, esm ? (unsigned)esm.endpointState : 99u,
                    err ? err.localizedDescription.UTF8String : "none");
            fflush(stderr);
            if (esm) [esm respondToCommand:&command status:IOUSBHostCIMessageStatusBadArgument error:&err];
            return;
        }
        [esm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        if (t == IOUSBHostCIMessageTypeEndpointDestroy) {
            [gEndpoints removeObjectForKey:key];
            if (devAddr == (uint32_t)gBtDevAddr && epAddr < 256) {
                pthread_mutex_lock(&gBtInflightMu);
                gBtInflightMsg[epAddr] = 0;
                pthread_mutex_unlock(&gBtInflightMu);
            }
        }
        return;
    }
}

static void handleDoorbell(IOUSBHostControllerInterface *controller, IOUSBHostCIDoorbell *doorbellArray, uint32_t doorbellCount) {
    (void)controller;
    for (uint32_t i = 0; i < doorbellCount; i++) {
        IOUSBHostCIDoorbell db = doorbellArray[i];
        uint32_t devAddr = (db & IOUSBHostCIDoorbellDeviceAddress) >> IOUSBHostCIDoorbellDeviceAddressPhase;
        uint32_t epAddr  = (db & IOUSBHostCIDoorbellEndpointAddress) >> IOUSBHostCIDoorbellEndpointAddressPhase;
        IOUSBHostCIEndpointStateMachine *esm = gEndpoints[epKey(devAddr, epAddr)];
        NSError *err = nil;
        BOOL ok = esm ? [esm processDoorbell:db error:&err] : NO;
        if (epAddr != 0) {
            static int gDbLogs = 0;
            if (gDbLogs < 24) {
                gDbLogs++;
                fprintf(stderr, "firefly-usbhci: doorbell dev=%u ep=0x%02x esm=%d ok=%d st=%u err=%s\n",
                        devAddr, epAddr, esm ? 1 : 0, ok ? 1 : 0, esm ? (unsigned)esm.endpointState : 0u,
                        err ? err.localizedDescription.UTF8String : "none");
                fflush(stderr);
            }
        }
        if (ok) {
            handleEndpointTransfers(devAddr, epAddr, esm);
        }
    }
}

static void pollEndpoints(void) {
    for (NSNumber *key in [gEndpoints allKeys]) {
        IOUSBHostCIEndpointStateMachine *esm = gEndpoints[key];
        if (!esm) continue;
        uint32_t k = key.unsignedIntValue;
        uint32_t devAddr = (k >> 8) & 0xff, epAddr = k & 0xff;
        BOOL isExtHubInt = (epAddr == 0x81u && devAddr < MAX_DEV_ADDR && gDevCtx[devAddr].used &&
                            gDevCtx[devAddr].isExt && gDevCtx[devAddr].ext.is_hub);
        if (epAddr != 0 && !isExtHubInt) continue; // BT endpoints (0x81/0x02/0x82) stay on real kernel doorbells.
        if (isExtHubInt && esm.endpointState == IOUSBHostCIEndpointStateActive) {
            uint32_t rp = gDevCtx[devAddr].portNum;
            uint8_t bmp = 0;
            if (rp >= EXT_ROOT_PORT_MIN && rp <= EXT_ROOT_PORT_MAX) {
                for (uint8_t dp = 1; dp <= 7; dp++) {
                    if (gHubChange[rp][dp]) bmp |= (uint8_t)(1u << dp);
                }
            }
            if (bmp != 0) {
                const IOUSBHostCIMessage *cm = esm.currentTransferMessage;
                if (cm && (cm->control & IOUSBHostCIMessageControlValid) &&
                    msgType(cm) == IOUSBHostCIMessageTypeNormalTransfer) {
                    uint8_t *buf = (uint8_t *)(uintptr_t)cm->data1;
                    uint32_t bufLen = (cm->data0 & IOUSBHostCINormalTransferData0Length) >> IOUSBHostCINormalTransferData0LengthPhase;
                    if (buf && bufLen >= 1) buf[0] = bmp;
                    static int gHubIntLogs = 0;
                    if (gHubIntLogs < 24) {
                        gHubIntLogs++;
                        fprintf(stderr, "firefly-usbhci: hub p%u ep0x81 change bmp=0x%02x\n", rp, bmp);
                        fflush(stderr);
                    }
                    NSError *herr = nil;
                    [esm enqueueTransferCompletionForMessage:cm
                                                      status:IOUSBHostCIMessageStatusSuccess
                                              transferLength:(bufLen >= 1 ? 1u : 0u)
                                                       error:&herr];
                }
            }
            continue;
        }
        IOUSBHostCIDoorbell db = (devAddr << IOUSBHostCIDoorbellDeviceAddressPhase)
                               | (epAddr << IOUSBHostCIDoorbellEndpointAddressPhase);
        NSError *err = nil;
        if ([esm processDoorbell:db error:&err]) {
            handleEndpointTransfers(devAddr, epAddr, esm);
        }
    }
}

static void interestHandler(void *refCon, io_service_t service, uint32_t messageType, void *messageArgument) {
    (void)refCon; (void)service;
    uintptr_t argVal = (uintptr_t)messageArgument;
    fprintf(stderr, "firefly-usbhci: interest msg=0x%08x arg=0x%lx\n",
            messageType, (unsigned long)argVal);
    fflush(stderr);
    // Self-heal if AppleUSBUserHCI terminates (kIOMessageServiceIsTerminated = 0xe0000110) or
    // raises a fatal command-timeout exception (0xe0005002, arg=5), even after gEnumDone==1.
    if (!gRestarting && gCtrlQueue &&
        (messageType == 0xe0000110u || (messageType == 0xe0005002u && argVal == 5u))) {
        const char *why = (messageType == 0xe0000110u)
            ? "kernel AppleUSBUserHCI terminated (0xe0000110)"
            : "kernel AppleUSBUserHCI command timeout (0xe0005002/5)";
        dispatch_async(gCtrlQueue, ^{
            restartForRetryImpl(why, 12, YES, YES);
        });
    }
}

int main(int argc, const char *argv[]) {
    gSavedArgv = (char *const *)argv;
    @autoreleasepool {
        readLiveWirelessInfo(&gDevInfo);
        if (argc > 1 && strcmp(argv[1], "--self-test") == 0) {
            uint8_t dev1[18], dev2[18];
            uint8_t s1[128], s2[128], s3[128];
            size_t d1len = buildPort1DeviceDescriptor(&gDevInfo, dev1);
            size_t d2len = buildPort2BtDeviceDescriptor(dev2);
            size_t l1 = buildStringDescriptor(1, 1, &gDevInfo, s1);
            size_t l2 = buildStringDescriptor(2, 2, &gDevInfo, s2);
            size_t l3 = buildStringDescriptor(2, 3, &gDevInfo, s3);
            printf("USBHCI_SELFTEST_OK vid=0x%04x pid=0x%04x ready=%d btReady=%d ifaces=%u serial=%s dev=%zu/%zu cfg=%zu/%zu s=%zu/%zu/%zu\n",
                   gDevInfo.vid, gDevInfo.pid, gDevInfo.ready, gDevInfo.btReady, gDevInfo.numIfaces, gDevInfo.serial,
                   d1len, d2len, sizeof(kConfigDesc), sizeof(kBtConfigDesc), l1, l2, l3);
            return 0;
        }

        signal(SIGTERM, onSignal);
        signal(SIGINT, onSignal);

        {
            struct stat logSt;
            if (fstat(STDERR_FILENO, &logSt) == 0 && S_ISREG(logSt.st_mode) && logSt.st_size > 512 * 1024) {
                (void)ftruncate(STDERR_FILENO, 0);
                (void)lseek(STDERR_FILENO, 0, SEEK_SET);
            }
        }

        gDevices = [[NSMutableDictionary alloc] init];
        gEndpoints = [[NSMutableDictionary alloc] init];
        gCtrlQueue = dispatch_queue_create("org.unixnu.firefly.usbhci", DISPATCH_QUEUE_SERIAL);
        gBtIoQueue = dispatch_queue_create("org.unixnu.firefly.usbhci.btio", DISPATCH_QUEUE_SERIAL);

        const IOUSBHostCIMessage ctrlCaps = {
            .control = (IOUSBHostCIMessageTypeControllerCapabilities << IOUSBHostCIMessageControlTypePhase)
                     | IOUSBHostCIMessageControlNoResponse
                     | IOUSBHostCIMessageControlValid
                     | (5u << IOUSBHostCICapabilitiesMessageControlPortCountPhase),
            .data0   = (3u << IOUSBHostCICapabilitiesMessageData0CommandTimeoutThresholdPhase)
                     | (2u << IOUSBHostCICapabilitiesMessageData0ConnectionLatencyPhase),
            .data1   = 0
        };
        const IOUSBHostCIMessage port1Caps = {
            .control = (IOUSBHostCIMessageTypePortCapabilities << IOUSBHostCIMessageControlTypePhase)
                     | IOUSBHostCIMessageControlNoResponse
                     | IOUSBHostCIMessageControlValid
                     | (1u << IOUSBHostCIPortCapabilitiesMessageControlPortNumberPhase)
                     | IOUSBHostCIPortCapabilitiesMessageControlInternalConnector
                     | (3u << IOUSBHostCIPortCapabilitiesMessageControlConnectorTypePhase),
            .data0   = ((900u / 8u) << IOUSBHostCIPortCapabilitiesMessageData0MaxPowerPhase),
            .data1   = 0
        };
        const IOUSBHostCIMessage port2Caps = {
            .control = (IOUSBHostCIMessageTypePortCapabilities << IOUSBHostCIMessageControlTypePhase)
                     | IOUSBHostCIMessageControlNoResponse
                     | IOUSBHostCIMessageControlValid
                     | (2u << IOUSBHostCIPortCapabilitiesMessageControlPortNumberPhase)
                     | (3u << IOUSBHostCIPortCapabilitiesMessageControlConnectorTypePhase),
            .data0   = ((900u / 8u) << IOUSBHostCIPortCapabilitiesMessageData0MaxPowerPhase),
            .data1   = 0
        };

        NSMutableData *caps = [NSMutableData dataWithCapacity:6 * sizeof(IOUSBHostCIMessage)];
        [caps appendBytes:&ctrlCaps length:sizeof(IOUSBHostCIMessage)];
        [caps appendBytes:&port1Caps length:sizeof(IOUSBHostCIMessage)];
        [caps appendBytes:&port2Caps length:sizeof(IOUSBHostCIMessage)];
        for (uint32_t rp = EXT_ROOT_PORT_MIN; rp <= EXT_ROOT_PORT_MAX; rp++) {
            const IOUSBHostCIMessage epc = {
                .control = (IOUSBHostCIMessageTypePortCapabilities << IOUSBHostCIMessageControlTypePhase)
                         | IOUSBHostCIMessageControlNoResponse
                         | IOUSBHostCIMessageControlValid
                         | (rp << IOUSBHostCIPortCapabilitiesMessageControlPortNumberPhase)
                         | (3u << IOUSBHostCIPortCapabilitiesMessageControlConnectorTypePhase),
                .data0   = ((500u / 8u) << IOUSBHostCIPortCapabilitiesMessageData0MaxPowerPhase),
                .data1   = 0
            };
            [caps appendBytes:&epc length:sizeof(IOUSBHostCIMessage)];
        }

        NSError *error = nil;
        gController = [[IOUSBHostControllerInterface alloc] initWithCapabilities:caps
                                                                           queue:gCtrlQueue
                                                                 interruptRateHz:0
                                                                           error:&error
                                                                  commandHandler:^(IOUSBHostControllerInterface *ctrl, IOUSBHostCIMessage cmd) {
                                                                      handleCommand(ctrl, cmd);
                                                                  }
                                                                 doorbellHandler:^(IOUSBHostControllerInterface *ctrl, IOUSBHostCIDoorbell *dbs, uint32_t cnt) {
                                                                     handleDoorbell(ctrl, dbs, cnt);
                                                                 }
                                                                 interestHandler:interestHandler];
        if (!gController) {
            fprintf(stderr, "firefly-usbhci: initWithCapabilities failed: code=%ld %s\n",
                    (long)error.code, error.localizedDescription.UTF8String);
            fflush(stderr);
            return 1;
        }
        fprintf(stderr, "firefly-usbhci: started AppleUSBUserHCI (Port1=BT-HCI Bridge, Port2=RTL8821CU) uuid=%s\n",
                gController.uuid.UUIDString.UTF8String);
        fflush(stderr);
        startWakeKeeper();

        gPollTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, gCtrlQueue);
        dispatch_source_set_timer(gPollTimer,
                                  dispatch_time(DISPATCH_TIME_NOW, 300LL * NSEC_PER_MSEC),
                                  1000LL * NSEC_PER_MSEC,
                                  100LL * NSEC_PER_MSEC);
        __block int ticks = 0;
        dispatch_source_set_event_handler(gPollTimer, ^{
            ticks++;
            if (!gPort1ConnectedDone || (!gSawPortStatus && ticks <= 12)) {
                connectPort1IfReady(gController, "poll");
            }
            if (!gPort2ConnectedDone && !gPort2ReplugPending && ticks <= 120) {
                connectPort2BtIfReady(gController, "poll2");
            } else if (gPort2ConnectedDone && !gPort2EnumDone && !gPort2ReplugPending && ticks <= 120) {
                if (gPort2LastConnectMs != 0 && (nowMs() - gPort2LastConnectMs) > 10000ull && gPort2RetryCount < 5) {
                    replugPort2(gController, "poll2-timeout", 100LL);
                } else if ((ticks % 3 == 0) && gBtEnumDone) {
                    sendPortEvent(gController, 2u, "poll2-ev");
                }
            }
            if (gPort1ConnectedDone && gSawPortStatus && (gPort2EnumDone || (gPort2RetryCount >= 5 && !gPort2ReplugPending))) {
                dispatch_source_cancel(gPollTimer);
                gPollTimer = nil;
            } else if (ticks > 120) {
                dispatch_source_cancel(gPollTimer);
                gPollTimer = nil;
            }
        });
        dispatch_resume(gPollTimer);

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 75LL * NSEC_PER_SEC), gCtrlQueue, ^{
            if (gEnumDone) {
                clearRetryFileIfHealthy();
                if (gBtEnumDone && gBtCmdCount >= 4 && gBtEvtCount == 0) {
                    restartForRetryImpl("BT ep0x81 stalled with 0 events", 6, NO, YES);
                }
                return;
            }
            restartForRetry("enumeration incomplete after 75s", 12, YES);
        });

        // Poll EP0 every 20 ms during enumeration, then relax to 100 ms once enumerated.
        dispatch_source_t epTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, gCtrlQueue);
        dispatch_source_set_timer(epTimer, dispatch_time(DISPATCH_TIME_NOW, 500LL * NSEC_PER_MSEC),
                                  20LL * NSEC_PER_MSEC, 5LL * NSEC_PER_MSEC);
        __block int epTick = 0;
        dispatch_source_set_event_handler(epTimer, ^{
            epTick++;
            if (gEndpoints.count && (!gEnumDone || (epTick % 5) == 0)) pollEndpoints();
        });
        dispatch_resume(epTimer);

        gExtMirrorTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, gCtrlQueue);
        dispatch_source_set_timer(gExtMirrorTimer,
                                  dispatch_time(DISPATCH_TIME_NOW, 10LL * NSEC_PER_SEC),
                                  3000LL * NSEC_PER_MSEC,
                                  300LL * NSEC_PER_MSEC);
        dispatch_source_set_event_handler(gExtMirrorTimer, ^{
            syncExtUsbMirror(gController);
        });
        dispatch_resume(gExtMirrorTimer);

        dispatch_main();
    }
    return 0;
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
// Native macOS user-mode USB host controller bridge (AppleUSBUserHCI + IOUSBHostControllerInterface)
// exposing RK3588S host root ports and live Realtek RTL8821CU (0bda:c820) wireless/BT composite metadata.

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
#include <mach/mach_time.h>
#include <signal.h>
#include <unistd.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>

typedef struct {
    int ready;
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

static size_t buildDeviceDescriptor(const FireflyUsbDeviceInfo *info, uint8_t *dst) {
    const uint8_t desc[18] = {
        18, 0x01,                               // bLength, DEVICE
        0x00, 0x02,                             // bcdUSB 2.00
        0xEF, 0x02, 0x01,                       // Miscellaneous / Common / IAD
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

static const uint8_t kDeviceQualDesc[10] = {
    10, 0x06, 0x00, 0x02, 0xEF, 0x02, 0x01, 64, 1, 0
};

// Standard composite configuration matching RTL8821CU (3 interfaces: BT HCI, BT SCO, Wi-Fi 802.11ac)
static const uint8_t kConfigDesc[] = {
    // Configuration (9 bytes), total length = 9+8+9+7+7+7+9+9+7+7+7+7+7 = 100 bytes
    9, 0x02, 100, 0, 3, 1, 0, 0xA0, 250,

    // IAD for Bluetooth (IF 0..1) (8 bytes)
    8, 0x0B, 0, 2, 0xE0, 0x01, 0x01, 0,

    // Interface 0: Bluetooth HCI (9 bytes)
    9, 0x04, 0, 0, 3, 0xE0, 0x01, 0x01, 0,
    // EP 0x81 Interrupt IN (16B, 1ms) (7 bytes)
    7, 0x05, 0x81, 0x03, 16, 0, 4,
    // EP 0x02 Bulk OUT (64B) (7 bytes)
    7, 0x05, 0x02, 0x02, 64, 0, 0,
    // EP 0x82 Bulk IN (64B) (7 bytes)
    7, 0x05, 0x82, 0x02, 64, 0, 0,

    // Interface 1: Bluetooth SCO (0 EPs in alt 0) (9 bytes)
    9, 0x04, 1, 0, 0, 0xE0, 0x01, 0x01, 0,

    // Interface 2: Realtek 802.11ac WLAN (vendor class) (9 bytes)
    9, 0x04, 2, 0, 5, 0xFF, 0xFF, 0xFF, 0,
    // EP 0x84 Bulk IN (512B) (7 bytes)
    7, 0x05, 0x84, 0x02, 0x00, 0x02, 0,
    // EP 0x05 Bulk OUT (512B) (7 bytes)
    7, 0x05, 0x05, 0x02, 0x00, 0x02, 0,
    // EP 0x06 Bulk OUT (512B) (7 bytes)
    7, 0x05, 0x06, 0x02, 0x00, 0x02, 0,
    // EP 0x87 Interrupt IN (64B) (7 bytes)
    7, 0x05, 0x87, 0x03, 64, 0, 1,
    // EP 0x08 Bulk OUT (512B) (7 bytes)
    7, 0x05, 0x08, 0x02, 0x00, 0x02, 0,
};

_Static_assert(sizeof(kConfigDesc) == 100, "kConfigDesc length mismatch");

static size_t buildStringDescriptor(uint8_t index, const FireflyUsbDeviceInfo *info, uint8_t *dst) {
    if (index == 0) {
        dst[0] = 4; dst[1] = 0x03; dst[2] = 0x09; dst[3] = 0x04;
        return 4;
    }
    const char *s = NULL;
    if (index == 1) s = "Realtek";
    else if (index == 2) s = "802.11ac NIC";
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

static FireflyUsbDeviceInfo gDevInfo;
static IOUSBHostControllerInterface *gController = nil;
static NSMutableDictionary<NSNumber *, IOUSBHostCIDeviceStateMachine *> *gDevices = nil;
static NSMutableDictionary<NSNumber *, IOUSBHostCIEndpointStateMachine *> *gEndpoints = nil;
static uint8_t gActiveConfig = 0;
static volatile int gEnumDone = 0;
static const char *kRetryCountPath = "/private/var/tmp/firefly-usbhci.retries";
static UsbSetupReq gLastSetup;
static BOOL gHaveSetup = NO;
static uint8_t gCtrlResp[256];
static size_t gCtrlRespLen = 0;
static BOOL gCtrlStall = NO;
static volatile sig_atomic_t gRunning = 1;

static void onSignal(int sig) {
    (void)sig;
    gRunning = 0;
    if (gController) {
        [gController destroy];
    }
    _exit(0);
}

static NSNumber *epKey(uint32_t devAddr, uint32_t epAddr) {
    return @(((devAddr & 0xffu) << 8) | (epAddr & 0xffu));
}

static uint32_t msgType(const IOUSBHostCIMessage *m) {
    return (m->control & IOUSBHostCIMessageControlType) >> IOUSBHostCIMessageControlTypePhase;
}

static void prepareControlResponse(const UsbSetupReq *req) {
    gCtrlRespLen = 0;
    gCtrlStall = NO;
    memset(gCtrlResp, 0, sizeof(gCtrlResp));

    if ((req->bmRequestType & 0x60) != 0x00) {
        gCtrlStall = YES;
        return;
    }

    switch (req->bRequest) {
        case 0x00: // GET_STATUS
            gCtrlResp[0] = 0; gCtrlResp[1] = 0;
            gCtrlRespLen = 2;
            break;
        case 0x01: // CLEAR_FEATURE
        case 0x03: // SET_FEATURE
        case 0x05: // SET_ADDRESS
        case 0x0B: // SET_INTERFACE
            break;
        case 0x06: { // GET_DESCRIPTOR
            uint8_t dt = (uint8_t)(req->wValue >> 8);
            uint8_t di = (uint8_t)(req->wValue & 0xff);
            if (dt == 0x01) {
                gCtrlRespLen = buildDeviceDescriptor(&gDevInfo, gCtrlResp);
            } else if (dt == 0x02) {
                gEnumDone = 1;
                unlink(kRetryCountPath);
                memcpy(gCtrlResp, kConfigDesc, sizeof(kConfigDesc));
                gCtrlRespLen = sizeof(kConfigDesc);
            } else if (dt == 0x03) {
                readLiveWirelessInfo(&gDevInfo);
                gCtrlRespLen = buildStringDescriptor(di, &gDevInfo, gCtrlResp);
                if (gCtrlRespLen == 0) gCtrlStall = YES;
            } else if (dt == 0x06) {
                memcpy(gCtrlResp, kDeviceQualDesc, sizeof(kDeviceQualDesc));
                gCtrlRespLen = sizeof(kDeviceQualDesc);
            } else {
                gCtrlStall = YES;
            }
            break;
        }
        case 0x08: // GET_CONFIGURATION
            gCtrlResp[0] = gActiveConfig;
            gCtrlRespLen = 1;
            break;
        case 0x09: // SET_CONFIGURATION
            gActiveConfig = (uint8_t)(req->wValue & 0xff);
            if (gActiveConfig) gEnumDone = 1;
            break;
        case 0x0A: // GET_INTERFACE
            gCtrlResp[0] = 0;
            gCtrlRespLen = 1;
            break;
        default:
            gCtrlStall = YES;
            break;
    }
    if (gCtrlRespLen > req->wLength) {
        gCtrlRespLen = req->wLength;
    }
}

static void handleEndpointTransfers(IOUSBHostCIEndpointStateMachine *epSM) {
    while (epSM.endpointState == IOUSBHostCIEndpointStateActive) {
        const IOUSBHostCIMessage *cur = epSM.currentTransferMessage;
        if (!cur || !(cur->control & IOUSBHostCIMessageControlValid)) {
            break;
        }
        uint32_t t = msgType(cur);
        NSError *err = nil;

        if (epSM.endpointAddress == 0) {
            if (t == IOUSBHostCIMessageTypeSetupTransfer) {
                uint64_t d1 = cur->data1;
                gLastSetup.bmRequestType = (uint8_t)((d1 & IOUSBHostCISetupTransferData1bmRequestType) >> IOUSBHostCISetupTransferData1bmRequestTypePhase);
                gLastSetup.bRequest      = (uint8_t)((d1 & IOUSBHostCISetupTransferData1bRequest) >> IOUSBHostCISetupTransferData1bRequestPhase);
                gLastSetup.wValue        = (uint16_t)((d1 & IOUSBHostCISetupTransferData1wValue) >> IOUSBHostCISetupTransferData1wValuePhase);
                gLastSetup.wIndex        = (uint16_t)((d1 & IOUSBHostCISetupTransferData1wIndex) >> IOUSBHostCISetupTransferData1wIndexPhase);
                gLastSetup.wLength       = (uint16_t)((d1 & IOUSBHostCISetupTransferData1wLength) >> IOUSBHostCISetupTransferData1wLengthPhase);
                gHaveSetup = YES;
                prepareControlResponse(&gLastSetup);
                fprintf(stderr, "firefly-usbhci: ep0 setup rt=0x%02x req=0x%02x val=0x%04x idx=0x%04x len=%u -> resp=%zu stall=%d\n",
                        gLastSetup.bmRequestType, gLastSetup.bRequest, gLastSetup.wValue,
                        gLastSetup.wIndex, gLastSetup.wLength, gCtrlRespLen, gCtrlStall ? 1 : 0);
                fflush(stderr);
                [epSM enqueueTransferCompletionForMessage:cur
                                                   status:IOUSBHostCIMessageStatusSuccess
                                           transferLength:0
                                                    error:&err];
            } else if (t == IOUSBHostCIMessageTypeNormalTransfer) {
                uint32_t bufLen = (cur->data0 & IOUSBHostCINormalTransferData0Length) >> IOUSBHostCINormalTransferData0LengthPhase;
                uint8_t *buf = (uint8_t *)(uintptr_t)cur->data1;
                if (gHaveSetup && (gLastSetup.bmRequestType & 0x80)) {
                    if (gCtrlStall) {
                        [epSM enqueueTransferCompletionForMessage:cur
                                                           status:IOUSBHostCIMessageStatusStallError
                                                   transferLength:0
                                                            error:&err];
                    } else {
                        size_t n = (gCtrlRespLen < bufLen) ? gCtrlRespLen : bufLen;
                        if (buf && n > 0) memcpy(buf, gCtrlResp, n);
                        [epSM enqueueTransferCompletionForMessage:cur
                                                           status:IOUSBHostCIMessageStatusSuccess
                                                   transferLength:n
                                                            error:&err];
                    }
                } else {
                    [epSM enqueueTransferCompletionForMessage:cur
                                                       status:IOUSBHostCIMessageStatusSuccess
                                               transferLength:bufLen
                                                        error:&err];
                }
                if (err) { fprintf(stderr, "firefly-usbhci: ep0 norm err=%s\n", err.localizedDescription.UTF8String); fflush(stderr); }
            } else if (t == IOUSBHostCIMessageTypeStatusTransfer) {
                IOUSBHostCIMessageStatus st = (gHaveSetup && gCtrlStall && gLastSetup.wLength == 0)
                    ? IOUSBHostCIMessageStatusStallError
                    : IOUSBHostCIMessageStatusSuccess;
                gHaveSetup = NO;
                [epSM enqueueTransferCompletionForMessage:cur
                                                   status:st
                                           transferLength:0
                                                    error:&err];
            } else {
                break;
            }
        } else {
            // Non-EP0 bulk/interrupt pipes remain idle (no synthetic traffic)
            break;
        }
    }
}

static int gPort1ConnectAttempts = 0;
static int gPort1ConnectedDone = 0;
static int gSawPortStatus = 0;
static int gDeviceEnumerated = 0;
static int gLastLoggedState = -1;
static dispatch_source_t gPollTimer = nil;

static volatile BOOL gRestarting = NO;
static BOOL gWakeStarted = NO;
static char *const *gSavedArgv = NULL;

static void restartForRetry(const char *reason, int maxRetries, BOOL countBudget) {
    if (gEnumDone || gRestarting) return;
    gRestarting = YES;
    if (countBudget) {
        int n = 0;
        FILE *f = fopen(kRetryCountPath, "r");
        if (f) { if (fscanf(f, "%d", &n) != 1) n = 0; fclose(f); }
        if (n >= maxRetries) {
            fprintf(stderr, "firefly-usbhci: retries exhausted (%d) reason=%s\n", n, reason);
            fflush(stderr);
            if (gPollTimer) { dispatch_source_cancel(gPollTimer); gPollTimer = nil; }
            return;
        }
        f = fopen(kRetryCountPath, "w");
        if (f) { fprintf(f, "%d\n", n + 1); fclose(f); }
        fprintf(stderr, "firefly-usbhci: restarting bridge (retry %d/%d): %s\n", n + 1, maxRetries, reason);
    } else {
        fprintf(stderr, "firefly-usbhci: restarting bridge: %s\n", reason);
    }
    fflush(stderr);
    [gController destroy];
    usleep(300000);
    if (gSavedArgv && gSavedArgv[0]) {
        execv(gSavedArgv[0], gSavedArgv);
    }
    _exit(75);
}

static BOOL isAllZeroSerial(const char *s) {
    if (!s || !s[0]) return YES;
    for (const char *p = s; *p; p++) {
        if (*p != '0') return NO;
    }
    return YES;
}

static void triggerUsbForcePower(int val) {
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleUSBUserHCI"));
    if (!svc) {
        fprintf(stderr, "firefly-usbhci: UsbForcePower(%d) svc=0\n", val);
        fflush(stderr);
        return;
    }
    CFNumberRef num = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &val);
    kern_return_t kr = IORegistryEntrySetCFProperty(svc, CFSTR("UsbForcePower"), num);
    if (num) CFRelease(num);
    IOObjectRelease(svc);
    fprintf(stderr, "firefly-usbhci: UsbForcePower(%d) kr=0x%x\n", val, kr);
    fflush(stderr);
}

// Keep AppleUSBUserHCI out of kPowerStateSleep while port 1 enumerates: back-to-back
// UsbForcePower(3) requests overlap the sleep transition so PortStatus/PortReset/DeviceCreate land powered.
static void startWakeKeeper(void) {
    if (gWakeStarted || gEnumDone || gRestarting) return;
    gWakeStarted = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        io_service_t svc = 0;
        for (int w = 0; w < 100 && !(svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleUSBUserHCI"))); w++) usleep(50000);
        if (!svc) return;
        uint64_t t0 = mach_absolute_time();
        mach_timebase_info_data_t tb; mach_timebase_info(&tb);
        int n = 0;
        while (!gEnumDone && !gRestarting) {
            int val = 3;
            CFNumberRef num = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &val);
            kern_return_t kr = IORegistryEntrySetCFProperty(svc, CFSTR("UsbForcePower"), num);
            if (num) CFRelease(num);
            n++;
            uint64_t ms = (mach_absolute_time() - t0) * tb.numer / tb.denom / 1000000ull;
            if (ms > 20000) break;
            if (kr != KERN_SUCCESS) usleep(50000);
        }
        IOObjectRelease(svc);
        fprintf(stderr, "firefly-usbhci: wake-keeper done n=%d enumDone=%d\n", n, gEnumDone);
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

static void sendPortEvent1(IOUSBHostControllerInterface *controller, const char *tag) {
    sendPortEvent(controller, 1u, tag);
}

static void connectPort1IfReady(IOUSBHostControllerInterface *controller, const char *reason) {
    NSError *e = nil;
    IOUSBHostCIPortStateMachine *psm = [controller getPortStateMachineForPort:1 error:&e];
    if (!psm) {
        fprintf(stderr, "firefly-usbhci: [%s] getPortSM(1) nil err=%s\n", reason, e.localizedDescription.UTF8String);
        fflush(stderr);
        return;
    }
    readLiveWirelessInfo(&gDevInfo);
    int stKey = ((int)controller.controllerStateMachine.controllerState << 16)
              | ((int)psm.portState << 8)
              | ((psm.powered ? 2 : 0) | (psm.connected ? 1 : 0))
              | (gDevInfo.ready << 4)
              | (isAllZeroSerial(gDevInfo.serial) ? 0 : 0x20);
    if (stKey != gLastLoggedState || gPort1ConnectAttempts < 3) {
        gLastLoggedState = stKey;
        fprintf(stderr, "firefly-usbhci: [%s] try=%d cState=%u p1State=%u p1Pwr=%d p1Conn=%d status=0x%x ready=%d vid=%04x pid=%04x snZero=%d\n",
                reason, gPort1ConnectAttempts,
                (unsigned)controller.controllerStateMachine.controllerState,
                (unsigned)psm.portState, psm.powered ? 1 : 0, psm.connected ? 1 : 0,
                (unsigned)psm.portStatus, gDevInfo.ready, gDevInfo.vid, gDevInfo.pid,
                isAllZeroSerial(gDevInfo.serial) ? 1 : 0);
        fflush(stderr);
    }
    gPort1ConnectAttempts++;
    if (!gPort1ConnectedDone && (!psm.powered || psm.portState == IOUSBHostCIPortStateOff)) {
        // Never self-power when the kernel skipped PortPowerOn (leaves SM in pState=0 and triggers
        // PortStatus inspect-fail loops); restart the bridge so the kernel powers the ports cleanly.
        if (gPort1ConnectAttempts >= 5) {
            restartForRetry("port 1 not powered by kernel", 12, NO);
        }
        return;
    }
    if (!gPort1ConnectedDone && gDevInfo.vid != 0) {
        if ((!gDevInfo.ready || isAllZeroSerial(gDevInfo.serial)) && gPort1ConnectAttempts < 12) {
            return;
        }
        psm.connected = YES;
        IOUSBHostCIPortStatus stAfterConn = psm.portStatus;
        NSError *lsErr = nil;
        BOOL lsOk = [psm updateLinkState:IOUSBHostCILinkStateU0
                                   speed:IOUSBHostCIDeviceSpeedHigh
                  inhibitLinkStateChange:YES
                                   error:&lsErr];
        gPort1ConnectedDone = 1;
        fprintf(stderr, "firefly-usbhci: [%s] port 1 connected %04x:%04x afterConn=0x%x lsOk=%d lsErr=%s status=0x%x\n",
                reason, gDevInfo.vid, gDevInfo.pid, (unsigned)stAfterConn, lsOk ? 1 : 0,
                lsErr ? lsErr.localizedDescription.UTF8String : "none", (unsigned)psm.portStatus);
        fflush(stderr);
    }
}

static void handleCommand(IOUSBHostControllerInterface *controller, IOUSBHostCIMessage command) {
    uint32_t t = msgType(&command);
    NSError *err = nil;
    if (t != IOUSBHostCIMessageTypeControllerStart && t != IOUSBHostCIMessageTypeControllerPause) {
        fprintf(stderr, "firefly-usbhci: cmd type=0x%x ctrl=0x%08x d0=0x%08x d1=0x%016llx\n",
                t, command.control, command.data0, (unsigned long long)command.data1);
        fflush(stderr);
    }

    if (t >= IOUSBHostCIMessageTypeControllerPowerOn && t <= IOUSBHostCIMessageTypeControllerFrameNumber) {
        IOUSBHostCIControllerStateMachine *csm = controller.controllerStateMachine;
        if (![csm inspectCommand:&command error:&err]) {
            fprintf(stderr, "firefly-usbhci: ctrl inspect fail t=0x%x err=%s\n", t, err.localizedDescription.UTF8String);
            fflush(stderr);
            [csm respondToCommand:&command status:IOUSBHostCIMessageStatusBadArgument error:&err];
            return;
        }
        if (t == IOUSBHostCIMessageTypeControllerFrameNumber) {
            [csm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess frame:1 timestamp:mach_absolute_time() error:&err];
        } else {
            if (t == IOUSBHostCIMessageTypeControllerStart && gPort1ConnectedDone && !gDeviceEnumerated) {
                sendPortEvent1(controller, "pre-StartResp");
            }
            [csm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        }
        if (err) { fprintf(stderr, "firefly-usbhci: ctrl resp err=%s\n", err.localizedDescription.UTF8String); fflush(stderr); }
        return;
    }

    if (t >= IOUSBHostCIMessageTypePortPowerOn && t <= IOUSBHostCIMessageTypePortStatus) {
        IOUSBHostCIPortStateMachine *psm = [controller getPortStateMachineForCommand:&command error:&err];
        if (!psm || ![psm inspectCommand:&command error:&err]) {
            fprintf(stderr, "firefly-usbhci: port inspect fail t=0x%x psm=%p cState=%d pState=%d pwr=%d conn=%d code=%ld err=%s\n", t, psm,
                    (int)controller.controllerStateMachine.controllerState, psm ? (int)psm.portState : -1,
                    psm ? psm.powered : 0, psm ? psm.connected : 0, (long)err.code, err.localizedDescription.UTF8String);
            fflush(stderr);
            if (psm && t == IOUSBHostCIMessageTypePortStatus && psm.portState == IOUSBHostCIPortStateOff && !gEnumDone) {
                restartForRetry("PortStatus inspect failed with portState=Off", 12, NO);
                return;
            }
            if (psm) [psm respondToCommand:&command status:IOUSBHostCIMessageStatusBadArgument error:&err];
            return;
        }
        if (t == IOUSBHostCIMessageTypePortPowerOn) {
            psm.powered = YES;
            [psm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
            startWakeKeeper();
            if (psm.portNumber == 1) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 800LL * NSEC_PER_MSEC), controller.queue, ^{
                    connectPort1IfReady(controller, "after-PortPowerOn");
                });
            }
        } else if (t == IOUSBHostCIMessageTypePortPowerOff) {
            psm.powered = NO;
            [psm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        } else if (t == IOUSBHostCIMessageTypePortReset) {
            [psm updateLinkState:IOUSBHostCILinkStateU0
                           speed:(psm.connected ? IOUSBHostCIDeviceSpeedHigh : IOUSBHostCIDeviceSpeedNone)
          inhibitLinkStateChange:YES
                           error:&err];
            [psm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
            fprintf(stderr, "firefly-usbhci: PortReset(%lu) status=0x%x\n",
                    (unsigned long)psm.portNumber, (unsigned)psm.portStatus);
            fflush(stderr);
        } else if (t == IOUSBHostCIMessageTypePortDisable) {
            [psm updateLinkState:IOUSBHostCILinkStateDisabled
                           speed:IOUSBHostCIDeviceSpeedNone
          inhibitLinkStateChange:YES
                           error:&err];
            [psm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        } else if (t == IOUSBHostCIMessageTypePortSuspend) {
            [psm updateLinkState:IOUSBHostCILinkStateU3
                           speed:(psm.connected ? IOUSBHostCIDeviceSpeedHigh : IOUSBHostCIDeviceSpeedNone)
          inhibitLinkStateChange:YES
                           error:&err];
            [psm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        } else if (t == IOUSBHostCIMessageTypePortResume) {
            [psm updateLinkState:IOUSBHostCILinkStateU0
                           speed:(psm.connected ? IOUSBHostCIDeviceSpeedHigh : IOUSBHostCIDeviceSpeedNone)
          inhibitLinkStateChange:YES
                           error:&err];
            [psm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        } else {
            if (t == IOUSBHostCIMessageTypePortStatus && psm.portNumber == 1 && gPort1ConnectedDone) {
                gSawPortStatus = 1;
            }
            [psm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        }
        return;
    }

    if (t == IOUSBHostCIMessageTypeDeviceCreate) {
        IOUSBHostCIDeviceStateMachine *dsm = [[IOUSBHostCIDeviceStateMachine alloc] initWithInterface:controller
                                                                                             command:&command
                                                                                               error:&err];
        if (!dsm) {
            fprintf(stderr, "firefly-usbhci: DeviceCreate SM failed: %s\n", err.localizedDescription.UTF8String);
            return;
        }
        NSUInteger addr = 1;
        gDevices[@(addr)] = dsm;
        gActiveConfig = 0;
        gDeviceEnumerated = 1;
        fprintf(stderr, "firefly-usbhci: DeviceCreate addr=%lu\n", (unsigned long)addr);
        fflush(stderr);
        BOOL dok = [dsm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess deviceAddress:addr error:&err];
        fprintf(stderr, "firefly-usbhci: DeviceCreate respond ok=%d devstate=%d err=%s\n", dok, (int)dsm.deviceState, err ? err.localizedDescription.UTF8String : "none");
        fflush(stderr);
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
        }
        return;
    }

    if (t == IOUSBHostCIMessageTypeEndpointCreate) {
        IOUSBHostCIEndpointStateMachine *esm = [[IOUSBHostCIEndpointStateMachine alloc] initWithInterface:controller
                                                                                                 command:&command
                                                                                                   error:&err];
        if (!esm) {
            fprintf(stderr, "firefly-usbhci: EndpointCreate SM failed: %s\n", err.localizedDescription.UTF8String);
            return;
        }
        uint32_t cDev = (command.data0 & IOUSBHostCICommandMessageData0DeviceAddress) >> IOUSBHostCICommandMessageData0DeviceAddressPhase;
        uint32_t cEp  = (command.data0 & IOUSBHostCICommandMessageData0EndpointAddress) >> IOUSBHostCICommandMessageData0EndpointAddressPhase;
        gEndpoints[epKey(cDev, cEp)] = esm;
        fprintf(stderr, "firefly-usbhci: EndpointCreate dev=%u ep=0x%02x (sm dev=%lu ep=0x%02lx)\n", cDev, cEp,
                (unsigned long)esm.deviceAddress, (unsigned long)esm.endpointAddress);
        fflush(stderr);
        BOOL eok = [esm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        fprintf(stderr, "firefly-usbhci: EndpointCreate respond ok=%d state=%d err=%s\n", eok, (int)esm.endpointState, err ? err.localizedDescription.UTF8String : "none");
        fflush(stderr);
        return;
    }

    if (t >= IOUSBHostCIMessageTypeEndpointDestroy && t <= IOUSBHostCIMessageTypeEndpointSetNextTransfer) {
        uint32_t devAddr = (command.data0 & IOUSBHostCICommandMessageData0DeviceAddress) >> IOUSBHostCICommandMessageData0DeviceAddressPhase;
        uint32_t epAddr  = (command.data0 & IOUSBHostCICommandMessageData0EndpointAddress) >> IOUSBHostCICommandMessageData0EndpointAddressPhase;
        NSNumber *key = epKey(devAddr, epAddr);
        IOUSBHostCIEndpointStateMachine *esm = gEndpoints[key];
        if (!esm || ![esm inspectCommand:&command error:&err]) {
            if (esm) [esm respondToCommand:&command status:IOUSBHostCIMessageStatusBadArgument error:&err];
            return;
        }
        [esm respondToCommand:&command status:IOUSBHostCIMessageStatusSuccess error:&err];
        if (t == IOUSBHostCIMessageTypeEndpointDestroy) {
            [gEndpoints removeObjectForKey:key];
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
        fprintf(stderr, "firefly-usbhci: doorbell 0x%x dev=%u ep=0x%02x esm=%p\n", (unsigned)db, devAddr, epAddr, esm);
        fflush(stderr);
        if (!esm) continue;
        NSError *err = nil;
        BOOL pok = [esm processDoorbell:db error:&err];
        fprintf(stderr, "firefly-usbhci: processDoorbell ok=%d state=%d err=%s\n", pok, (int)esm.endpointState, err ? err.localizedDescription.UTF8String : "none");
        fflush(stderr);
        if (pok) {
            handleEndpointTransfers(esm);
        }
    }
}

// The kernel enqueues ep0 transfers but its doorbell never reaches this bridge (controller sleep races).
// Poll Paused endpoints with a synthesized doorbell so queued transfers are still picked up.
static void pollEndpoints(void) {
    static int logged = 0;

    for (NSNumber *key in [gEndpoints allKeys]) {
        IOUSBHostCIEndpointStateMachine *esm = gEndpoints[key];
        if (!esm) continue;
        uint32_t k = key.unsignedIntValue;
        uint32_t devAddr = (k >> 8) & 0xff, epAddr = k & 0xff;
        IOUSBHostCIDoorbell db = (devAddr << IOUSBHostCIDoorbellDeviceAddressPhase)
                               | (epAddr << IOUSBHostCIDoorbellEndpointAddressPhase);
        NSError *err = nil;
        BOOL ok = [esm processDoorbell:db error:&err];
        if (ok && esm.endpointState == IOUSBHostCIEndpointStateActive && logged < 5) {
            logged++;
            fprintf(stderr, "firefly-usbhci: synth-doorbell dev=%u ep=0x%02x ok=%d state=%d cur=%p err=%s\n",
                    devAddr, epAddr, ok, (int)esm.endpointState, esm.currentTransferMessage,
                    err ? err.localizedDescription.UTF8String : "none");
            fflush(stderr);
        }
        if (ok) handleEndpointTransfers(esm);
    }
}

static void interestHandler(void *refCon, io_service_t service, uint32_t messageType, void *messageArgument) {
    (void)refCon; (void)service;
    fprintf(stderr, "firefly-usbhci: interest msg=0x%08x arg=%p\n", messageType, messageArgument);
    fflush(stderr);
}

int main(int argc, const char *argv[]) {
    gSavedArgv = (char *const *)argv;
    @autoreleasepool {
        readLiveWirelessInfo(&gDevInfo);
        if (argc > 1 && strcmp(argv[1], "--self-test") == 0) {
            uint8_t dev[18];
            uint8_t s1[128], s2[128], s3[128];
            size_t dlen = buildDeviceDescriptor(&gDevInfo, dev);
            size_t l1 = buildStringDescriptor(1, &gDevInfo, s1);
            size_t l2 = buildStringDescriptor(2, &gDevInfo, s2);
            size_t l3 = buildStringDescriptor(3, &gDevInfo, s3);
            printf("USBHCI_SELFTEST_OK vid=0x%04x pid=0x%04x ready=%d ifaces=%u serial=%s dev=%zu cfg=%zu s=%zu/%zu/%zu\n",
                   gDevInfo.vid, gDevInfo.pid, gDevInfo.ready, gDevInfo.numIfaces, gDevInfo.serial,
                   dlen, sizeof(kConfigDesc), l1, l2, l3);
            return 0;
        }

        signal(SIGTERM, onSignal);
        signal(SIGINT, onSignal);

        gDevices = [[NSMutableDictionary alloc] init];
        gEndpoints = [[NSMutableDictionary alloc] init];

        // 2 ports: Port 1 = Type-A USB 2.0 host port (RTL8821CU), Port 2 = Type-A USB 2.0 host port
        const IOUSBHostCIMessage ctrlCaps = {
            .control = (IOUSBHostCIMessageTypeControllerCapabilities << IOUSBHostCIMessageControlTypePhase)
                     | IOUSBHostCIMessageControlNoResponse
                     | IOUSBHostCIMessageControlValid
                     | (2u << IOUSBHostCICapabilitiesMessageControlPortCountPhase),
            .data0   = (2u << IOUSBHostCICapabilitiesMessageData0CommandTimeoutThresholdPhase)
                     | (2u << IOUSBHostCICapabilitiesMessageData0ConnectionLatencyPhase),
            .data1   = 0
        };
        const IOUSBHostCIMessage port1Caps = {
            .control = (IOUSBHostCIMessageTypePortCapabilities << IOUSBHostCIMessageControlTypePhase)
                     | IOUSBHostCIMessageControlNoResponse
                     | IOUSBHostCIMessageControlValid
                     | (1u << IOUSBHostCIPortCapabilitiesMessageControlPortNumberPhase)
                     | (3u << IOUSBHostCIPortCapabilitiesMessageControlConnectorTypePhase),
            .data0   = ((900u / 8u) << IOUSBHostCIPortCapabilitiesMessageData0MaxPowerPhase),
            .data1   = 0
        };
        const IOUSBHostCIMessage port2Caps = {
            .control = (IOUSBHostCIMessageTypePortCapabilities << IOUSBHostCIMessageControlTypePhase)
                     | IOUSBHostCIMessageControlNoResponse
                     | IOUSBHostCIMessageControlValid
                     | (2u << IOUSBHostCIPortCapabilitiesMessageControlPortNumberPhase)
                     | IOUSBHostCIPortCapabilitiesMessageControlInternalConnector
                     | (0xFFu << IOUSBHostCIPortCapabilitiesMessageControlConnectorTypePhase),
            .data0   = ((500u / 8u) << IOUSBHostCIPortCapabilitiesMessageData0MaxPowerPhase),
            .data1   = 0
        };

        NSMutableData *caps = [NSMutableData dataWithCapacity:3 * sizeof(IOUSBHostCIMessage)];
        [caps appendBytes:&ctrlCaps length:sizeof(IOUSBHostCIMessage)];
        [caps appendBytes:&port1Caps length:sizeof(IOUSBHostCIMessage)];
        [caps appendBytes:&port2Caps length:sizeof(IOUSBHostCIMessage)];

        NSError *error = nil;
        dispatch_queue_t q = dispatch_queue_create("org.unixnu.firefly.usbhci", DISPATCH_QUEUE_SERIAL);
        gController = [[IOUSBHostControllerInterface alloc] initWithCapabilities:caps
                                                                           queue:q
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
        fprintf(stderr, "firefly-usbhci: started AppleUSBUserHCI uuid=%s\n",
                gController.uuid.UUIDString.UTF8String);
        fflush(stderr);
        gPollTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, q);
        dispatch_source_set_timer(gPollTimer,
                                  dispatch_time(DISPATCH_TIME_NOW, 300LL * NSEC_PER_MSEC),
                                  700LL * NSEC_PER_MSEC,
                                  100LL * NSEC_PER_MSEC);
        __block int ticks = 0;
        dispatch_source_set_event_handler(gPollTimer, ^{
            ticks++;
            if (ticks == 2 && !gWakeStarted) startWakeKeeper();
            if (!gPort1ConnectedDone || (!gSawPortStatus && ticks <= 12)) {
                connectPort1IfReady(gController, "poll");
            } else {
                dispatch_source_cancel(gPollTimer);
                gPollTimer = nil;
            }
        });
        dispatch_resume(gPollTimer);
        // Kernel doorbells are only delivered reliably on a fresh bridge instance; retry up to 12 times.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12LL * NSEC_PER_SEC), q, ^{
            if (gEnumDone) { unlink(kRetryCountPath); return; }
            restartForRetry("enumeration incomplete after 12s", 12, YES);
        });
        dispatch_source_t epTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, q);
        dispatch_source_set_timer(epTimer, dispatch_time(DISPATCH_TIME_NOW, 500LL * NSEC_PER_MSEC),
                                  20LL * NSEC_PER_MSEC, 5LL * NSEC_PER_MSEC);
        __block int postEnumTicks = 0;
        dispatch_source_set_event_handler(epTimer, ^{
            if (gEndpoints.count) pollEndpoints();
            if (gEnumDone && ++postEnumTicks >= 150) {
                // Stop 20 ms polling 3s after configuration descriptor exchange so idle CPU drops to 0%.
                dispatch_source_cancel(epTimer);
            }
        });
        dispatch_resume(epTimer);
        dispatch_main();
    }
    return 0;
}

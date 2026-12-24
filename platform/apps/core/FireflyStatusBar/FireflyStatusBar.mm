// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyStatusBar.mm: Native macOS Sequoia 15.8.3 (arm64e PAC) Control-Center Menu Bar Agent
//   (/Applications/FireflyStatusBar.app, LaunchAgent org.unixnu.firefly.statusbar).
//   Provides live RK3588S Wi-Fi (802.11ac 80 MHz + Nearby AP Submenu), Non-Disruptive
//   Bluetooth 4.2 BLE Submenu, Embedded CoreAudio Output/Mic Volume Sliders + 1-Click
//   HDMI0/3.5mm Output Switcher + Mute, and Live Hardware PWM11 Cooling Fan Control.
#import <Cocoa/Cocoa.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreFoundation/CoreFoundation.h>
#include <fcntl.h>
#include <math.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>

#include "../../../drivers/telemetry/Rk3588BoardIo/Rk3588BoardIo.h"

static NSString *readSysctlStr(const char *name) {
  char buf[512];
  memset(buf, 0, sizeof(buf));
  size_t len = sizeof(buf) - 1;
  if (sysctlbyname(name, buf, &len, nullptr, 0) != 0) return @"";
  return [NSString stringWithUTF8String:buf] ?: @"";
}

static NSString *extractKv(NSString *line, NSString *key) {
  NSString *pat = [key stringByAppendingString:@"="];
  NSRange r = [line rangeOfString:pat];
  if (r.location == NSNotFound) {
    pat = [key stringByAppendingString:@":"];
    r = [line rangeOfString:pat];
  }
  if (r.location == NSNotFound) return @"";
  NSUInteger start = r.location + r.length;
  NSRange rest = NSMakeRange(start, line.length - start);
  NSRange sp = [line rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@" ,]"] options:0 range:rest];
  if (sp.location == NSNotFound) return [line substringFromIndex:start];
  return [line substringWithRange:NSMakeRange(start, sp.location - start)];
}

static void writeWifiCmdFile(NSString *action, NSString *ssid, NSString *psk) {
  const char *cmdPath = "/private/tmp/firefly-wifi-cmd.conf";
  char tmpPath[128];
  snprintf(tmpPath, sizeof(tmpPath), "%s.%d", cmdPath, (int)getpid());
  int fd = open(tmpPath, O_CREAT | O_WRONLY | O_TRUNC, 0600);
  if (fd < 0) return;
  (void)fchmod(fd, 0600);
  FILE *f = fdopen(fd, "w");
  if (!f) { close(fd); unlink(tmpPath); return; }
  fprintf(f, "ACTION=%s\n", action.UTF8String);
  if (ssid.length > 0) fprintf(f, "SSID=%s\n", ssid.UTF8String);
  if (psk.length > 0) fprintf(f, "PSK=%s\n", psk.UTF8String);
  fclose(f);
  (void)rename(tmpPath, cmdPath);
}

static void launchDetached(const char *path, const char *arg1, const char *arg2) {
  pid_t p = fork();
  if (p == 0) {
    if (arg2) execl(path, path, arg1, arg2, nullptr);
    else if (arg1) execl(path, path, arg1, nullptr);
    else execl(path, path, nullptr);
    _exit(127);
  }
}

// ---- Hardware PWM11 Cooling Fan Control (/dev/rkboardio) ----
static int32_t getFanOverride(void) {
  int fd = open("/dev/rkboardio", O_RDWR);
  if (fd < 0) return -1;
  int32_t ov = -1;
  (void)ioctl(fd, FIREFLY_BOARDIO_IOC_GET_FAN, &ov);
  close(fd);
  return ov;
}

static bool setFanOverride(int32_t duty) {
  int fd = open("/dev/rkboardio", O_RDWR);
  if (fd < 0) return false;
  int rc = ioctl(fd, FIREFLY_BOARDIO_IOC_SET_FAN, &duty);
  close(fd);
  return rc == 0;
}

static int32_t getPowerProfile(void) {
  int fd = open("/dev/rkboardio", O_RDWR);
  if (fd < 0) return 0;
  int32_t prof = 0;
  (void)ioctl(fd, FIREFLY_BOARDIO_IOC_GET_POWER_PROFILE, &prof);
  close(fd);
  return prof;
}

static bool setPowerProfile(int32_t prof) {
  int fd = open("/dev/rkboardio", O_RDWR);
  if (fd < 0) return false;
  int rc = ioctl(fd, FIREFLY_BOARDIO_IOC_SET_POWER_PROFILE, &prof);
  close(fd);
  return rc == 0;
}

// ---- CoreAudio Live Device Discovery, Output/Input Switch, Volume & Mute ----
static AudioDeviceID getDefaultDevice(AudioObjectPropertySelector sel) {
  AudioDeviceID dev = kAudioObjectUnknown;
  UInt32 sz = sizeof(dev);
  AudioObjectPropertyAddress pa = {
    sel,
    kAudioObjectPropertyScopeGlobal,
    kAudioObjectPropertyElementMain
  };
  (void)AudioObjectGetPropertyData(kAudioObjectSystemObject, &pa, 0, nullptr, &sz, &dev);
  return dev;
}

static AudioDeviceID getDefaultOutputDevice(void) {
  return getDefaultDevice(kAudioHardwarePropertyDefaultOutputDevice);
}

static AudioDeviceID getDefaultInputDevice(void) {
  return getDefaultDevice(kAudioHardwarePropertyDefaultInputDevice);
}

static void setDefaultOutputDevice(AudioDeviceID dev) {
  if (dev == kAudioObjectUnknown) return;
  UInt32 sz = sizeof(dev);
  AudioObjectPropertyAddress paOut = {
    kAudioHardwarePropertyDefaultOutputDevice,
    kAudioObjectPropertyScopeGlobal,
    kAudioObjectPropertyElementMain
  };
  AudioObjectPropertyAddress paSys = {
    kAudioHardwarePropertyDefaultSystemOutputDevice,
    kAudioObjectPropertyScopeGlobal,
    kAudioObjectPropertyElementMain
  };
  (void)AudioObjectSetPropertyData(kAudioObjectSystemObject, &paOut, 0, nullptr, sz, &dev);
  (void)AudioObjectSetPropertyData(kAudioObjectSystemObject, &paSys, 0, nullptr, sz, &dev);
}

static AudioDeviceID findAudioDeviceByUid(const char *targetUid) {
  AudioObjectPropertyAddress pa = {
    kAudioHardwarePropertyDevices,
    kAudioObjectPropertyScopeGlobal,
    kAudioObjectPropertyElementMain
  };
  UInt32 sz = 0;
  if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &pa, 0, nullptr, &sz) != noErr || sz == 0)
    return kAudioObjectUnknown;
  UInt32 cnt = sz / sizeof(AudioDeviceID);
  if (cnt > 16) cnt = 16;
  AudioDeviceID devs[16];
  sz = cnt * sizeof(AudioDeviceID);
  if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &pa, 0, nullptr, &sz, devs) != noErr)
    return kAudioObjectUnknown;
  for (UInt32 i = 0; i < cnt; ++i) {
    CFStringRef uid = nullptr;
    UInt32 usz = sizeof(uid);
    AudioObjectPropertyAddress ua = {
      kAudioDevicePropertyDeviceUID,
      kAudioObjectPropertyScopeGlobal,
      kAudioObjectPropertyElementMain
    };
    if (AudioObjectGetPropertyData(devs[i], &ua, 0, nullptr, &usz, &uid) == noErr && uid) {
      char buf[128] = {};
      CFStringGetCString(uid, buf, sizeof(buf), kCFStringEncodingUTF8);
      CFRelease(uid);
      if (strcmp(buf, targetUid) == 0) return devs[i];
    }
  }
  return kAudioObjectUnknown;
}

static Float32 getDeviceVolume(AudioDeviceID dev, AudioObjectPropertyScope scope) {
  if (dev == kAudioObjectUnknown) return 1.0f;
  Float32 vol = 1.0f;
  UInt32 sz = sizeof(vol);
  AudioObjectPropertyAddress pa = {
    kAudioDevicePropertyVolumeScalar,
    scope,
    kAudioObjectPropertyElementMain
  };
  if (AudioObjectGetPropertyData(dev, &pa, 0, nullptr, &sz, &vol) == noErr) {
    return vol < 0.0f ? 0.0f : vol > 1.0f ? 1.0f : vol;
  }
  return 1.0f;
}

static void setDeviceVolume(AudioDeviceID dev, AudioObjectPropertyScope scope, Float32 vol) {
  if (dev == kAudioObjectUnknown) return;
  if (vol < 0.0f) vol = 0.0f;
  if (vol > 1.0f) vol = 1.0f;
  AudioObjectPropertyAddress pa = {
    kAudioDevicePropertyVolumeScalar,
    scope,
    kAudioObjectPropertyElementMain
  };
  (void)AudioObjectSetPropertyData(dev, &pa, 0, nullptr, sizeof(vol), &vol);
}

static bool getDeviceMuted(AudioDeviceID dev, AudioObjectPropertyScope scope) {
  if (dev == kAudioObjectUnknown) return false;
  UInt32 muted = 0;
  UInt32 sz = sizeof(muted);
  AudioObjectPropertyAddress pa = {
    kAudioDevicePropertyMute,
    scope,
    kAudioObjectPropertyElementMain
  };
  if (AudioObjectGetPropertyData(dev, &pa, 0, nullptr, &sz, &muted) == noErr) return muted != 0;
  return false;
}

static void setDeviceMuted(AudioDeviceID dev, AudioObjectPropertyScope scope, bool muted) {
  if (dev == kAudioObjectUnknown) return;
  UInt32 v = muted ? 1u : 0u;
  AudioObjectPropertyAddress pa = {
    kAudioDevicePropertyMute,
    scope,
    kAudioObjectPropertyElementMain
  };
  (void)AudioObjectSetPropertyData(dev, &pa, 0, nullptr, sizeof(v), &v);
}

@interface FireflyStatusBarController : NSObject
@property(nonatomic, strong) id statusItem;
@property(nonatomic, strong) id menu;
@property(nonatomic, strong) id miWifiHdr;
@property(nonatomic, strong) id miWifiSub;
@property(nonatomic, strong) id miNearbyWifi;
@property(nonatomic, strong) id nearbyWifiMenu;
@property(nonatomic, strong) id miBtHdr;
@property(nonatomic, strong) id miNearbyBle;
@property(nonatomic, strong) id nearbyBleMenu;
@property(nonatomic, strong) id miAudioHdr;
@property(nonatomic, strong) id miAudioHdmi;
@property(nonatomic, strong) id miAudioAnalog;
@property(nonatomic, strong) id miAudioMute;
@property(nonatomic, strong) id outVolSlider;
@property(nonatomic, strong) id outVolLabel;
@property(nonatomic, strong) id inVolSlider;
@property(nonatomic, strong) id inVolLabel;
@property(nonatomic, strong) id miMicMute;
@property(nonatomic, strong) id miFanSub;
@property(nonatomic, strong) id fanMenu;
@property(nonatomic, strong) id miFanAuto;
@property(nonatomic, strong) id miFanQuiet;
@property(nonatomic, strong) id miFanBal;
@property(nonatomic, strong) id miFanPerf;
@property(nonatomic, strong) id miFanMax;
@property(nonatomic, strong) id miPwrSub;
@property(nonatomic, strong) id pwrMenu;
@property(nonatomic, strong) id miPwrBal;
@property(nonatomic, strong) id miPwrPerf;
@property(nonatomic, strong) id miPwrEco;
@property(nonatomic, strong) id miHwHdr;
@property(nonatomic, strong) id miRtcHdr;
@property(nonatomic, copy)   NSString *lastSsid;
@property(nonatomic, copy)   NSString *lastBleSummary;
@property(nonatomic, assign) BOOL wifiScanning;
@property(nonatomic, assign) BOOL bleScanning;
@end

@implementation FireflyStatusBarController

- (id)makeItem:(NSString *)title action:(SEL)sel {
  Class clsMi = NSClassFromString(@"NSMenuItem");
  id item = [[clsMi alloc] initWithTitle:title action:sel keyEquivalent:@""];
  if (sel) [item setTarget:self];
  else [item setEnabled:NO];
  return item;
}

- (id)makeSliderItemWithLabel:(NSString *)prefix initial:(double)val action:(SEL)sel
                     outLabel:(__strong id *)lblOut outSlider:(__strong id *)sldOut {
  Class clsMi     = NSClassFromString(@"NSMenuItem");
  Class clsView   = NSClassFromString(@"NSView");
  Class clsTf     = NSClassFromString(@"NSTextField");
  Class clsSlider = NSClassFromString(@"NSSlider");
  if (!clsMi || !clsView || !clsTf || !clsSlider) return nil;

  NSView *v = [[clsView alloc] initWithFrame:NSMakeRect(0, 0, 260, 42)];
  NSTextField *lbl = [[clsTf alloc] initWithFrame:NSMakeRect(18, 22, 224, 16)];
  lbl.bezeled = NO;
  lbl.drawsBackground = NO;
  lbl.editable = NO;
  lbl.selectable = NO;
  lbl.stringValue = [NSString stringWithFormat:@"%@: %d%%", prefix, (int)lround(val * 100.0)];
  [v addSubview:lbl];

  id slider = [[clsSlider alloc] initWithFrame:NSMakeRect(18, 2, 224, 20)];
  [slider setMinValue:0.0];
  [slider setMaxValue:1.0];
  [slider setDoubleValue:val];
  [slider setContinuous:YES];
  [slider setTarget:self];
  [slider setAction:sel];
  [v addSubview:slider];

  id mi = [[clsMi alloc] initWithTitle:@"" action:nil keyEquivalent:@""];
  [mi setView:v];
  if (lblOut) *lblOut = lbl;
  if (sldOut) *sldOut = slider;
  return mi;
}

- (void)promptConnectForSsid:(NSString *)prefillSsid {
  Class clsAlert = NSClassFromString(@"NSAlert");
  Class clsTf    = NSClassFromString(@"NSTextField");
  Class clsStf   = NSClassFromString(@"NSSecureTextField");
  Class clsView  = NSClassFromString(@"NSView");
  if (!clsAlert || !clsTf || !clsStf || !clsView) return;

  [NSApp activateIgnoringOtherApps:YES];
  id alert = [[clsAlert alloc] init];
  [alert setMessageText:@"Connect to Wi-Fi Network"];
  [alert setInformativeText:@"Enter SSID and WPA2 Passphrase (saved to /private/etc/firefly-wifi.conf):"];
  [alert addButtonWithTitle:@"Connect"];
  [alert addButtonWithTitle:@"Cancel"];

  NSView *acc = [[clsView alloc] initWithFrame:NSMakeRect(0, 0, 300, 56)];
  NSTextField *sf = [[clsTf alloc] initWithFrame:NSMakeRect(0, 32, 300, 22)];
  sf.placeholderString = @"Wi-Fi SSID";
  NSString *initial = (prefillSsid.length > 0) ? prefillSsid : (_lastSsid ?: @"");
  if (initial.length > 0) sf.stringValue = initial;
  NSTextField *pf = [[clsStf alloc] initWithFrame:NSMakeRect(0, 4, 300, 22)];
  pf.placeholderString = @"Password (leave blank for Open)";
  [acc addSubview:sf];
  [acc addSubview:pf];
  [alert setAccessoryView:acc];

  NSModalResponse resp = (NSModalResponse)[alert runModal];
  if (resp == 1000 /* NSAlertFirstButtonReturn */) {
    NSString *ssid = [sf.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *psk  = pf.stringValue ?: @"";
    if (ssid.length > 0) {
      _lastSsid = ssid;
      writeWifiCmdFile(@"CONNECT", ssid, psk);
    }
  }
}

- (BOOL)setupStatusBar {
  Class clsBar  = NSClassFromString(@"NSStatusBar");
  Class clsMenu = NSClassFromString(@"NSMenu");
  Class clsMi   = NSClassFromString(@"NSMenuItem");
  if (!clsBar || !clsMenu || !clsMi) return NO;

  id sysBar = [clsBar performSelector:@selector(systemStatusBar)];
  if (!sysBar) return NO;
  _statusItem = [sysBar statusItemWithLength:-1.0 /* NSVariableStatusItemLength */];
  if (!_statusItem) return NO;

  _menu = [[clsMenu alloc] initWithTitle:@"Firefly RK3588S"];
  _miWifiHdr     = [self makeItem:@"Wi-Fi: Checking..." action:nil];
  _miWifiSub     = [self makeItem:@"  IP: -- | RX/TX: --" action:nil];
  _miNearbyWifi  = [self makeItem:@"Nearby Wi-Fi Networks" action:nil];
  [_miNearbyWifi setEnabled:YES];
  _nearbyWifiMenu = [[clsMenu alloc] initWithTitle:@"Nearby Wi-Fi Networks"];
  [_nearbyWifiMenu addItem:[self makeItem:@"Scan Nearby Networks (2.4 / 5 GHz)" action:@selector(onScanWifi:)]];
  [_nearbyWifiMenu addItem:[clsMi performSelector:@selector(separatorItem)]];
  [_nearbyWifiMenu addItem:[self makeItem:@"  (Click Scan to discover APs)" action:nil]];
  [_miNearbyWifi setSubmenu:_nearbyWifiMenu];

  _miBtHdr       = [self makeItem:@"Bluetooth 4.2: Checking..." action:nil];
  _miNearbyBle   = [self makeItem:@"Nearby BLE Devices" action:nil];
  [_miNearbyBle setEnabled:YES];
  _nearbyBleMenu = [[clsMenu alloc] initWithTitle:@"Nearby BLE Devices"];
  [_nearbyBleMenu addItem:[self makeItem:@"Scan Nearby BLE (Non-Disruptive)" action:@selector(onScanBle:)]];
  [_nearbyBleMenu addItem:[clsMi performSelector:@selector(separatorItem)]];
  [_nearbyBleMenu addItem:[self makeItem:@"  (Click Scan to list BLE peers)" action:nil]];
  [_miNearbyBle setSubmenu:_nearbyBleMenu];

  _miAudioHdr    = [self makeItem:@"Audio Output (48 kHz CoreAudio):" action:nil];
  _miAudioHdmi   = [self makeItem:@"  HDMI0 Digital Audio (I2S5)" action:@selector(onSelectHdmiAudio:)];
  _miAudioAnalog = [self makeItem:@"  3.5mm Headphone / Line Out (ES8388)" action:@selector(onSelectAnalogAudio:)];
  _miAudioMute   = [self makeItem:@"  Mute Audio Output" action:@selector(onToggleMute:)];
  _miMicMute     = [self makeItem:@"  Mute Built-in Microphone" action:@selector(onToggleMicMute:)];

  id outSliderItem = [self makeSliderItemWithLabel:@"Output Volume" initial:1.0
                                            action:@selector(onOutVolumeSlider:)
                                          outLabel:&_outVolLabel outSlider:&_outVolSlider];
  id inSliderItem  = [self makeSliderItemWithLabel:@"Mic Input Gain" initial:1.0
                                            action:@selector(onInVolumeSlider:)
                                          outLabel:&_inVolLabel outSlider:&_inVolSlider];

  _miFanSub   = [self makeItem:@"Cooling Fan (PWM11)" action:nil];
  [_miFanSub setEnabled:YES];
  _fanMenu    = [[clsMenu alloc] initWithTitle:@"Cooling Fan"];
  _miFanAuto  = [self makeItem:@"Auto (Thermal Curve)" action:@selector(onFanPreset:)];
  [_miFanAuto setTag:-1];
  _miFanQuiet = [self makeItem:@"Quiet (25%)" action:@selector(onFanPreset:)];
  [_miFanQuiet setTag:64];
  _miFanBal   = [self makeItem:@"Balanced (50%)" action:@selector(onFanPreset:)];
  [_miFanBal setTag:128];
  _miFanPerf  = [self makeItem:@"Performance (75%)" action:@selector(onFanPreset:)];
  [_miFanPerf setTag:192];
  _miFanMax   = [self makeItem:@"Max Cooling (100%)" action:@selector(onFanPreset:)];
  [_miFanMax setTag:255];
  [_fanMenu addItem:_miFanAuto];
  [_fanMenu addItem:[clsMi performSelector:@selector(separatorItem)]];
  [_fanMenu addItem:_miFanQuiet];
  [_fanMenu addItem:_miFanBal];
  [_fanMenu addItem:_miFanPerf];
  [_fanMenu addItem:_miFanMax];
  [_miFanSub setSubmenu:_fanMenu];

  _miPwrSub  = [self makeItem:@"Power Mode (Balanced)" action:nil];
  [_miPwrSub setEnabled:YES];
  _pwrMenu   = [[clsMenu alloc] initWithTitle:@"Power Mode"];
  _miPwrBal  = [self makeItem:@"Balanced (Auto CPU/GPU DVFS)" action:@selector(onPowerProfile:)];
  [_miPwrBal setTag:0];
  _miPwrPerf = [self makeItem:@"High Performance (2.4 GHz / 800 MHz GPU)" action:@selector(onPowerProfile:)];
  [_miPwrPerf setTag:1];
  _miPwrEco  = [self makeItem:@"Eco / Power Saver (1.6 GHz / 500 MHz GPU)" action:@selector(onPowerProfile:)];
  [_miPwrEco setTag:2];
  [_pwrMenu addItem:_miPwrBal];
  [_pwrMenu addItem:_miPwrPerf];
  [_pwrMenu addItem:_miPwrEco];
  [_miPwrSub setSubmenu:_pwrMenu];

  _miHwHdr  = [self makeItem:@"SoC: -- °C | Fan: -- | Power: -- mW" action:nil];
  _miRtcHdr = [self makeItem:@"RTC (HYM8563): --" action:nil];

  // Wi-Fi section
  [_menu addItem:_miWifiHdr];
  [_menu addItem:_miWifiSub];
  [_menu addItem:_miNearbyWifi];
  [_menu addItem:[self makeItem:@"Connect to Wi-Fi..." action:@selector(onConnectWifi:)]];
  [_menu addItem:[self makeItem:@"Reconnect Wi-Fi" action:@selector(onReconnectWifi:)]];
  [_menu addItem:[self makeItem:@"Disconnect Wi-Fi" action:@selector(onDisconnectWifi:)]];
  [_menu addItem:[self makeItem:@"Open Wireless Control Center..." action:@selector(onOpenWireless:)]];
  [_menu addItem:[clsMi performSelector:@selector(separatorItem)]];

  // Bluetooth section
  [_menu addItem:_miBtHdr];
  [_menu addItem:_miNearbyBle];
  [_menu addItem:[clsMi performSelector:@selector(separatorItem)]];

  // Audio section (Output + Embedded Sliders + Mic)
  [_menu addItem:_miAudioHdr];
  if (outSliderItem) [_menu addItem:outSliderItem];
  [_menu addItem:_miAudioHdmi];
  [_menu addItem:_miAudioAnalog];
  [_menu addItem:_miAudioMute];
  if (inSliderItem) [_menu addItem:inSliderItem];
  [_menu addItem:_miMicMute];
  [_menu addItem:[self makeItem:@"Open Sound Settings..." action:@selector(onOpenSoundSettings:)]];
  [_menu addItem:[self makeItem:@"Open Network Settings..." action:@selector(onOpenNetSettings:)]];
  [_menu addItem:[clsMi performSelector:@selector(separatorItem)]];

  // Thermal, Fan & Hardware section
  [_menu addItem:_miHwHdr];
  [_menu addItem:_miPwrSub];
  [_menu addItem:_miFanSub];
  [_menu addItem:_miRtcHdr];
  [_menu addItem:[self makeItem:@"Open System Monitor..." action:@selector(onOpenMonitor:)]];
  [_menu addItem:[self makeItem:@"Open Control Deck..." action:@selector(onOpenControlDeck:)]];

  [_statusItem setMenu:_menu];
  [self refreshStatus:nil];
  return YES;
}

- (void)refreshAudioMenu {
  AudioDeviceID curOut    = getDefaultOutputDevice();
  AudioDeviceID curIn     = getDefaultInputDevice();
  AudioDeviceID hdmiDev   = findAudioDeviceByUid("FireflyRK3588SHdmi_UID");
  AudioDeviceID analogDev = findAudioDeviceByUid("FireflyRK3588SAudio_UID");
  if (curIn == kAudioObjectUnknown) curIn = findAudioDeviceByUid("FireflyRK3588SMic_UID");

  bool hdmiSel   = (hdmiDev != kAudioObjectUnknown && curOut == hdmiDev);
  bool analogSel = (analogDev != kAudioObjectUnknown && curOut == analogDev);
  bool outMuted  = getDeviceMuted(curOut, kAudioObjectPropertyScopeOutput);
  Float32 outVol = getDeviceVolume(curOut, kAudioObjectPropertyScopeOutput);
  bool inMuted   = getDeviceMuted(curIn, kAudioObjectPropertyScopeInput);
  Float32 inVol  = getDeviceVolume(curIn, kAudioObjectPropertyScopeInput);

  [(NSMenuItem *)_miAudioHdmi setState:(hdmiSel ? 1 : 0)];
  [(NSMenuItem *)_miAudioHdmi setEnabled:(hdmiDev != kAudioObjectUnknown)];
  [(NSMenuItem *)_miAudioAnalog setState:(analogSel ? 1 : 0)];
  [(NSMenuItem *)_miAudioAnalog setEnabled:(analogDev != kAudioObjectUnknown)];
  [(NSMenuItem *)_miAudioMute setState:(outMuted ? 1 : 0)];
  [(NSMenuItem *)_miMicMute setState:(inMuted ? 1 : 0)];

  if (_outVolSlider) [_outVolSlider setDoubleValue:outVol];
  if (_outVolLabel) {
    [(NSTextField *)_outVolLabel setStringValue:[NSString stringWithFormat:@"Output Volume (%s): %d%%%s",
                                                 hdmiSel ? "HDMI0" : "3.5mm",
                                                 (int)lround(outVol * 100.0),
                                                 outMuted ? " [Muted]" : ""]];
  }
  if (_inVolSlider) [_inVolSlider setDoubleValue:inVol];
  if (_inVolLabel) {
    [(NSTextField *)_inVolLabel setStringValue:[NSString stringWithFormat:@"Mic Input Gain: %d%%%s",
                                                (int)lround(inVol * 100.0),
                                                inMuted ? " [Muted]" : ""]];
  }
  [_miAudioHdr setTitle:[NSString stringWithFormat:@"Audio (%s · %d%%%s):",
                         hdmiSel ? "HDMI0 48kHz" : "3.5mm 48kHz",
                         (int)lround(outVol * 100.0),
                         outMuted ? " · MUTED" : ""]];
}

- (void)refreshFanMenuWithPwmStr:(NSString *)fanPwmStr {
  int32_t ov = getFanOverride();
  int duty = [fanPwmStr intValue];
  int pct = (duty > 0) ? (int)lround((double)duty * 100.0 / 255.0) : 0;
  [_miFanSub setTitle:[NSString stringWithFormat:@"Cooling Fan (%s · %d%%)",
                       (ov < 0) ? "Auto" : "Manual", pct]];
  [(NSMenuItem *)_miFanAuto  setState:(ov < 0 ? 1 : 0)];
  [(NSMenuItem *)_miFanQuiet setState:(ov == 64 ? 1 : 0)];
  [(NSMenuItem *)_miFanBal   setState:(ov == 128 ? 1 : 0)];
  [(NSMenuItem *)_miFanPerf  setState:(ov == 192 ? 1 : 0)];
  [(NSMenuItem *)_miFanMax   setState:(ov == 255 ? 1 : 0)];
}

- (void)refreshPowerProfileMenu {
  int32_t prof = getPowerProfile();
  const char *lbl = (prof == 1) ? "High Performance" : (prof == 2) ? "Eco" : "Balanced";
  [_miPwrSub setTitle:[NSString stringWithFormat:@"Power Mode (%s)", lbl]];
  [(NSMenuItem *)_miPwrBal  setState:(prof == 0 ? 1 : 0)];
  [(NSMenuItem *)_miPwrPerf setState:(prof == 1 ? 1 : 0)];
  [(NSMenuItem *)_miPwrEco  setState:(prof == 2 ? 1 : 0)];
}

- (void)refreshStatus:(id)timer {
  (void)timer;
  NSString *barTitle = @"Wi-Fi Off";
  NSString *wifiHdr  = @"Wi-Fi: Disconnected";
  NSString *wifiSub  = @"  utun1 offline (802.11ac RTL8821CU)";

  NSData *staData = [NSData dataWithContentsOfFile:@"/private/var/run/firefly-wifi-sta.json"];
  if (staData) {
    NSDictionary *sj = [NSJSONSerialization JSONObjectWithData:staData options:0 error:nil];
    if ([sj isKindOfClass:[NSDictionary class]]) {
      NSString *st = [sj[@"state"] isKindOfClass:[NSString class]] ? sj[@"state"] : @"offline";
      NSString *ssid = [sj[@"ssid"] isKindOfClass:[NSString class]] ? sj[@"ssid"] : @"";
      if (ssid.length > 0) _lastSsid = ssid;
      if ([st isEqualToString:@"connected"]) {
        NSString *band = sj[@"band"] ?: @"5GHz";
        NSNumber *bw   = sj[@"bw_mhz"] ?: @80;
        NSNumber *ch   = sj[@"channel"] ?: @0;
        NSNumber *rssi = sj[@"rssi_dbm"] ?: @0;
        NSString *ip   = sj[@"ip"] ?: @"-";
        NSString *ifn  = sj[@"ifname"] ?: @"utun1";
        NSNumber *rxk  = sj[@"rx_kbps"] ?: @0;
        NSNumber *txk  = sj[@"tx_kbps"] ?: @0;
        NSString *bTag = [band hasPrefix:@"5"] ? @"5G" : @"2.4G";
        barTitle = [NSString stringWithFormat:@"Wi-Fi %@ %@dBm", bTag, rssi];
        wifiHdr  = ssid.length > 0
            ? [NSString stringWithFormat:@"Wi-Fi: %@ (%@ %@MHz ch%@ | %@ dBm)", ssid, band, bw, ch, rssi]
            : [NSString stringWithFormat:@"Wi-Fi: Online (%@ %@MHz ch%@ | %@ dBm)", band, bw, ch, rssi];
        wifiSub  = [NSString stringWithFormat:@"  %@ %@ | RX %@ / TX %@ kbps", ifn, ip, rxk, txk];
      } else {
        barTitle = [NSString stringWithFormat:@"Wi-Fi (%@)", st];
        wifiHdr  = [NSString stringWithFormat:@"Wi-Fi: %@", st];
      }
    }
  }

  id btn = [_statusItem performSelector:@selector(button)];
  if (btn) [btn setTitle:barTitle];
  [_miWifiHdr setTitle:wifiHdr];
  [_miWifiSub setTitle:wifiSub];

  NSString *wlSys = readSysctlStr("debug.firefly_wireless");
  NSString *btReady = extractKv(wlSys, @"bt=[ready");
  NSString *btFw    = extractKv(wlSys, @"fw");
  NSString *bleAdv  = extractKv(wlSys, @"ble_adv");
  if ([btReady isEqualToString:@"1"]) {
    NSString *btLine = [NSString stringWithFormat:@"Bluetooth 4.2: Ready (%@ | BLE adv=%@)", btFw, bleAdv];
    if (_lastBleSummary.length > 0) btLine = _lastBleSummary;
    [_miBtHdr setTitle:btLine];
  } else {
    [_miBtHdr setTitle:@"Bluetooth 4.2: Standby (RTL8821CU)"];
  }

  [self refreshAudioMenu];

  NSString *sens = readSysctlStr("debug.firefly_sensors");
  NSString *dvfs = readSysctlStr("debug.firefly_dvfs");
  int socMc = [extractKv(sens, @"soc_mc") intValue];
  NSString *fan = extractKv(sens, @"fan_pwm");
  NSString *rtc = extractKv(sens, @"rtc");
  NSString *pwr = extractKv(dvfs, @"power_mw");
  NSString *b01 = extractKv(dvfs, @"cpub01_mhz");
  NSString *gpu = extractKv(dvfs, @"gpu_mhz");
  [_miHwHdr setTitle:[NSString stringWithFormat:@"SoC %.1f°C | Big %@MHz | GPU %@MHz | %@ mW",
                      (double)socMc / 1000.0, b01.length ? b01 : @"-",
                      gpu.length ? gpu : @"-", pwr.length ? pwr : @"-"]];
  [_miRtcHdr setTitle:[NSString stringWithFormat:@"RTC (HYM8563): %@", rtc.length ? rtc : @"-"]];
  [self refreshPowerProfileMenu];
  [self refreshFanMenuWithPwmStr:fan];
}

// ---- Actions ----
- (void)onSelectHdmiAudio:(id)sender {
  (void)sender;
  setDefaultOutputDevice(findAudioDeviceByUid("FireflyRK3588SHdmi_UID"));
  [self refreshAudioMenu];
}

- (void)onSelectAnalogAudio:(id)sender {
  (void)sender;
  setDefaultOutputDevice(findAudioDeviceByUid("FireflyRK3588SAudio_UID"));
  [self refreshAudioMenu];
}

- (void)onOutVolumeSlider:(id)sender {
  Float32 vol = (Float32)[sender doubleValue];
  AudioDeviceID curOut = getDefaultOutputDevice();
  setDeviceVolume(curOut, kAudioObjectPropertyScopeOutput, vol);
  if (vol > 0.01f && getDeviceMuted(curOut, kAudioObjectPropertyScopeOutput)) {
    setDeviceMuted(curOut, kAudioObjectPropertyScopeOutput, false);
  }
  [self refreshAudioMenu];
}

- (void)onInVolumeSlider:(id)sender {
  Float32 vol = (Float32)[sender doubleValue];
  AudioDeviceID curIn = getDefaultInputDevice();
  if (curIn == kAudioObjectUnknown) curIn = findAudioDeviceByUid("FireflyRK3588SMic_UID");
  setDeviceVolume(curIn, kAudioObjectPropertyScopeInput, vol);
  if (vol > 0.01f && getDeviceMuted(curIn, kAudioObjectPropertyScopeInput)) {
    setDeviceMuted(curIn, kAudioObjectPropertyScopeInput, false);
  }
  [self refreshAudioMenu];
}

- (void)onToggleMute:(id)sender {
  (void)sender;
  AudioDeviceID curOut = getDefaultOutputDevice();
  setDeviceMuted(curOut, kAudioObjectPropertyScopeOutput, !getDeviceMuted(curOut, kAudioObjectPropertyScopeOutput));
  [self refreshAudioMenu];
}

- (void)onToggleMicMute:(id)sender {
  (void)sender;
  AudioDeviceID curIn = getDefaultInputDevice();
  if (curIn == kAudioObjectUnknown) curIn = findAudioDeviceByUid("FireflyRK3588SMic_UID");
  setDeviceMuted(curIn, kAudioObjectPropertyScopeInput, !getDeviceMuted(curIn, kAudioObjectPropertyScopeInput));
  [self refreshAudioMenu];
}

- (void)onFanPreset:(id)sender {
  int32_t duty = (int32_t)[(NSMenuItem *)sender tag];
  (void)setFanOverride(duty);
  [self refreshStatus:nil];
}

- (void)onPowerProfile:(id)sender {
  int32_t prof = (int32_t)[(NSMenuItem *)sender tag];
  (void)setPowerProfile(prof);
  [self refreshStatus:nil];
}

- (void)onConnectWifi:(id)sender {
  (void)sender;
  [self promptConnectForSsid:nil];
}

- (void)onSelectScannedSsid:(id)sender {
  NSString *ssid = [(NSMenuItem *)sender representedObject];
  if ([ssid isKindOfClass:[NSString class]] && ssid.length > 0) {
    [self promptConnectForSsid:ssid];
  }
}

- (void)onScanWifi:(id)sender {
  (void)sender;
  if (_wifiScanning) return;
  _wifiScanning = YES;
  Class clsMi = NSClassFromString(@"NSMenuItem");
  [_nearbyWifiMenu removeAllItems];
  [_nearbyWifiMenu addItem:[self makeItem:@"Scanning 2.4 / 5 GHz channels..." action:nil]];

  dispatch_async(dispatch_get_global_queue(0, 0), ^{
    NSMutableData *jsonBuf = [NSMutableData data];
    FILE *fp = popen("/usr/local/bin/firefly-wifi-scan --json --dwell=55 2>/dev/null", "r");
    if (fp) {
      char chunk[1024];
      size_t n;
      while ((n = fread(chunk, 1, sizeof(chunk), fp)) > 0) {
        [jsonBuf appendBytes:chunk length:n];
      }
      (void)pclose(fp);
    }
    NSMutableArray *rows = [NSMutableArray array];
    if (jsonBuf.length > 0) {
      id parsed = [NSJSONSerialization JSONObjectWithData:jsonBuf options:0 error:nil];
      NSArray *aps = [parsed isKindOfClass:[NSDictionary class]] ? parsed[@"aps"] : nil;
      if ([aps isKindOfClass:[NSArray class]]) {
        NSMutableSet *seen = [NSMutableSet set];
        for (id item in aps) {
          if (![item isKindOfClass:[NSDictionary class]]) continue;
          NSString *ssid = [item[@"ssid"] isKindOfClass:[NSString class]] ? item[@"ssid"] : @"";
          if (ssid.length == 0 || [seen containsObject:ssid]) continue;
          [seen addObject:ssid];
          [rows addObject:item];
          if (rows.count >= 16) break;
        }
      }
    }
    dispatch_async(dispatch_get_main_queue(), ^{
      _wifiScanning = NO;
      [_nearbyWifiMenu removeAllItems];
      [_nearbyWifiMenu addItem:[self makeItem:@"Scan Nearby Networks (2.4 / 5 GHz)" action:@selector(onScanWifi:)]];
      [_nearbyWifiMenu addItem:[clsMi performSelector:@selector(separatorItem)]];
      if (rows.count == 0) {
        [_nearbyWifiMenu addItem:[self makeItem:@"  (No SSIDs found — try again)" action:nil]];
      } else {
        for (NSDictionary *ap in rows) {
          NSString *ssid = ap[@"ssid"] ?: @"";
          NSString *band = ap[@"band"] ?: @"5G";
          NSNumber *ch   = ap[@"ch"] ?: @0;
          NSNumber *rssi = ap[@"rssi"] ?: @(-90);
          NSString *sec  = ap[@"sec"] ?: @"WPA2";
          NSString *lbl  = [NSString stringWithFormat:@"%@  [%@ ch%@ · %@ dBm · %@]",
                            ssid, band, ch, rssi, sec];
          id mi = [self makeItem:lbl action:@selector(onSelectScannedSsid:)];
          [mi setRepresentedObject:ssid];
          if (_lastSsid.length > 0 && [ssid isEqualToString:_lastSsid]) [(NSMenuItem *)mi setState:1];
          [_nearbyWifiMenu addItem:mi];
        }
      }
      [self refreshStatus:nil];
    });
  });
}

- (void)onReconnectWifi:(id)sender {
  (void)sender;
  FILE *lf = fopen("/private/var/run/firefly-wifi-sta.lock", "r");
  if (lf) {
    int spid = 0;
    if (fscanf(lf, "%d", &spid) == 1 && spid > 1) (void)kill((pid_t)spid, SIGHUP);
    fclose(lf);
  }
}

- (void)onDisconnectWifi:(id)sender {
  (void)sender;
  writeWifiCmdFile(@"DISCONNECT", @"", @"");
}

- (void)onScanBle:(id)sender {
  (void)sender;
  if (_bleScanning) return;
  _bleScanning = YES;
  Class clsMi = NSClassFromString(@"NSMenuItem");
  _lastBleSummary = @"Bluetooth 4.2: Scanning nearby BLE...";
  [_miBtHdr setTitle:_lastBleSummary];
  [_nearbyBleMenu removeAllItems];
  [_nearbyBleMenu addItem:[self makeItem:@"Scanning BLE (Wi-Fi stays online)..." action:nil]];

  dispatch_async(dispatch_get_global_queue(0, 0), ^{
    FILE *fp = popen("/usr/local/bin/firefly-wireless-bench --bt-only 2>/dev/null", "r");
    NSString *summary = @"Bluetooth 4.2: Ready";
    NSMutableArray *peers = [NSMutableArray array];
    if (fp) {
      char line[256];
      while (fgets(line, sizeof(line), fp)) {
        NSString *s = [[NSString stringWithUTF8String:line]
                       stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!s) continue;
        if ([s containsString:@"ota_adv_reports="]) {
          summary = [@"BT 4.2 BLE: " stringByAppendingString:s];
        } else if ([s hasPrefix:@"peer["] && peers.count < 16) {
          NSRange colon = [s rangeOfString:@": "];
          if (colon.location != NSNotFound) {
            [peers addObject:[s substringFromIndex:colon.location + 2]];
          }
        }
      }
      (void)pclose(fp);
    }
    dispatch_async(dispatch_get_main_queue(), ^{
      _bleScanning = NO;
      _lastBleSummary = summary;
      [_nearbyBleMenu removeAllItems];
      [_nearbyBleMenu addItem:[self makeItem:@"Scan Nearby BLE (Non-Disruptive)" action:@selector(onScanBle:)]];
      [_nearbyBleMenu addItem:[clsMi performSelector:@selector(separatorItem)]];
      if (peers.count == 0) {
        [_nearbyBleMenu addItem:[self makeItem:@"  (No BLE peers captured)" action:nil]];
      } else {
        for (NSString *p in peers) {
          [_nearbyBleMenu addItem:[self makeItem:p action:nil]];
        }
      }
      [self refreshStatus:nil];
    });
  });
}

- (void)onOpenWireless:(id)sender      { (void)sender; launchDetached("/usr/bin/open", "/Applications/FireflyWireless.app", nullptr); }
- (void)onOpenMonitor:(id)sender       { (void)sender; launchDetached("/usr/bin/open", "/Applications/FireflyMonitor.app", nullptr); }
- (void)onOpenControlDeck:(id)sender   { (void)sender; launchDetached("/usr/bin/open", "/Applications/FireflyControlDeck.app", nullptr); }
- (void)onOpenSoundSettings:(id)sender { (void)sender; launchDetached("/usr/bin/open", "x-apple.systempreferences:com.apple.Sound-Settings.extension", nullptr); }
- (void)onOpenNetSettings:(id)sender   { (void)sender; launchDetached("/usr/bin/open", "x-apple.systempreferences:com.apple.Network-Settings.extension", nullptr); }

@end

__attribute__((visibility("default")))
int main(int argc, char **argv) {
  bool selfTest = false;
  for (int i = 1; i < argc; ++i) {
    if (strcmp(argv[i], "--self-test") == 0) selfTest = true;
  }
  @autoreleasepool {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    [NSApp finishLaunching];

    FireflyStatusBarController *ctl = [[FireflyStatusBarController alloc] init];
    if (![ctl setupStatusBar]) {
      fprintf(stderr, "FAIL: NSStatusBar initialization failed\n");
      return 1;
    }
    if (selfTest) {
      id btn = [ctl.statusItem performSelector:@selector(button)];
      NSString *title = btn ? [btn title] : @"(none)";
      NSInteger items = [(NSMenu *)ctl.menu numberOfItems];
      printf("FIREFLY_STATUSBAR_OK title='%s' menu_items=%ld out_slider=%d in_slider=%d pwr_sub='%s' fan_sub='%s' wifi='%s' bt='%s' audio='%s' hw='%s' rtc='%s'\n",
             title.UTF8String, (long)items,
             ctl.outVolSlider ? 1 : 0, ctl.inVolSlider ? 1 : 0,
             [(NSMenuItem *)ctl.miPwrSub title].UTF8String,
             [(NSMenuItem *)ctl.miFanSub title].UTF8String,
             [(NSMenuItem *)ctl.miWifiHdr title].UTF8String,
             [(NSMenuItem *)ctl.miBtHdr title].UTF8String,
             [(NSMenuItem *)ctl.miAudioHdr title].UTF8String,
             [(NSMenuItem *)ctl.miHwHdr title].UTF8String,
             [(NSMenuItem *)ctl.miRtcHdr title].UTF8String);
      return (items >= 20 && ctl.outVolSlider && ctl.inVolSlider) ? 0 : 2;
    }

    [NSTimer scheduledTimerWithTimeInterval:3.0 target:ctl selector:@selector(refreshStatus:) userInfo:nil repeats:YES];
    [NSApp run];
  }
  return 0;
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyStatusBar.mm: Native macOS Sequoia 15.8.3 (arm64e PAC) Menu Bar Status Agent
//   (/Applications/FireflyStatusBar.app, LaunchAgent org.unixnu.firefly.statusbar).
//   Exposes live RK3588S Wi-Fi (802.11ac 80 MHz), Bluetooth 4.2 BLE, 1-Click CoreAudio
//   HDMI0/ES8388 Output Switcher + Mute Toggle, and SoC Thermal/Fan/DVFS/RTC telemetry
//   directly in the macOS Aqua top menu bar.
#import <Cocoa/Cocoa.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreFoundation/CoreFoundation.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>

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

// ---- CoreAudio Live Device Discovery, 1-Click Output Switch & Mute ----
static AudioDeviceID getDefaultOutputDevice(void) {
  AudioDeviceID dev = kAudioObjectUnknown;
  UInt32 sz = sizeof(dev);
  AudioObjectPropertyAddress pa = {
    kAudioHardwarePropertyDefaultOutputDevice,
    kAudioObjectPropertyScopeGlobal,
    kAudioObjectPropertyElementMain
  };
  (void)AudioObjectGetPropertyData(kAudioObjectSystemObject, &pa, 0, nullptr, &sz, &dev);
  return dev;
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

static bool getDeviceMuted(AudioDeviceID dev) {
  if (dev == kAudioObjectUnknown) return false;
  UInt32 muted = 0;
  UInt32 sz = sizeof(muted);
  AudioObjectPropertyAddress pa = {
    kAudioDevicePropertyMute,
    kAudioDevicePropertyScopeOutput,
    kAudioObjectPropertyElementMain
  };
  if (AudioObjectGetPropertyData(dev, &pa, 0, nullptr, &sz, &muted) == noErr) return muted != 0;
  return false;
}

static void setDeviceMuted(AudioDeviceID dev, bool muted) {
  if (dev == kAudioObjectUnknown) return;
  UInt32 v = muted ? 1u : 0u;
  AudioObjectPropertyAddress pa = {
    kAudioDevicePropertyMute,
    kAudioDevicePropertyScopeOutput,
    kAudioObjectPropertyElementMain
  };
  (void)AudioObjectSetPropertyData(dev, &pa, 0, nullptr, sizeof(v), &v);
}

@interface FireflyStatusBarController : NSObject
@property(nonatomic, strong) id statusItem;
@property(nonatomic, strong) id menu;
@property(nonatomic, strong) id miWifiHdr;
@property(nonatomic, strong) id miWifiSub;
@property(nonatomic, strong) id miBtHdr;
@property(nonatomic, strong) id miAudioHdr;
@property(nonatomic, strong) id miAudioHdmi;
@property(nonatomic, strong) id miAudioAnalog;
@property(nonatomic, strong) id miAudioMute;
@property(nonatomic, strong) id miHwHdr;
@property(nonatomic, strong) id miRtcHdr;
@property(nonatomic, copy)   NSString *lastSsid;
@property(nonatomic, copy)   NSString *lastBleSummary;
@end

@implementation FireflyStatusBarController

- (id)makeItem:(NSString *)title action:(SEL)sel {
  Class clsMi = NSClassFromString(@"NSMenuItem");
  id item = [[clsMi alloc] initWithTitle:title action:sel keyEquivalent:@""];
  if (sel) [item setTarget:self];
  else [item setEnabled:NO];
  return item;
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
  _miBtHdr       = [self makeItem:@"Bluetooth 4.2: Checking..." action:nil];
  _miAudioHdr    = [self makeItem:@"Audio Output (48 kHz CoreAudio):" action:nil];
  _miAudioHdmi   = [self makeItem:@"  HDMI0 Digital Audio (I2S5)" action:@selector(onSelectHdmiAudio:)];
  _miAudioAnalog = [self makeItem:@"  3.5mm Headphone / Line Out (ES8388)" action:@selector(onSelectAnalogAudio:)];
  _miAudioMute   = [self makeItem:@"  Mute Audio Output" action:@selector(onToggleMute:)];
  _miHwHdr       = [self makeItem:@"SoC: -- °C | Fan: -- | Power: -- mW" action:nil];
  _miRtcHdr      = [self makeItem:@"RTC (HYM8563): --" action:nil];

  [_menu addItem:_miWifiHdr];
  [_menu addItem:_miWifiSub];
  [_menu addItem:[self makeItem:@"Connect to Wi-Fi..." action:@selector(onConnectWifi:)]];
  [_menu addItem:[self makeItem:@"Reconnect Wi-Fi" action:@selector(onReconnectWifi:)]];
  [_menu addItem:[self makeItem:@"Disconnect Wi-Fi" action:@selector(onDisconnectWifi:)]];
  [_menu addItem:[self makeItem:@"Open Wireless Control Center..." action:@selector(onOpenWireless:)]];
  [_menu addItem:[clsMi performSelector:@selector(separatorItem)]];

  [_menu addItem:_miBtHdr];
  [_menu addItem:[self makeItem:@"Scan Nearby BLE Devices (Non-Disruptive)" action:@selector(onScanBle:)]];
  [_menu addItem:[clsMi performSelector:@selector(separatorItem)]];

  [_menu addItem:_miAudioHdr];
  [_menu addItem:_miAudioHdmi];
  [_menu addItem:_miAudioAnalog];
  [_menu addItem:_miAudioMute];
  [_menu addItem:[self makeItem:@"Open Sound Settings..." action:@selector(onOpenSoundSettings:)]];
  [_menu addItem:[self makeItem:@"Open Network Settings..." action:@selector(onOpenNetSettings:)]];
  [_menu addItem:[clsMi performSelector:@selector(separatorItem)]];

  [_menu addItem:_miHwHdr];
  [_menu addItem:_miRtcHdr];
  [_menu addItem:[self makeItem:@"Open System Monitor..." action:@selector(onOpenMonitor:)]];
  [_menu addItem:[self makeItem:@"Open Control Deck..." action:@selector(onOpenControlDeck:)]];

  [_statusItem setMenu:_menu];
  [self refreshStatus:nil];
  return YES;
}

- (void)refreshAudioMenu {
  AudioDeviceID curOut    = getDefaultOutputDevice();
  AudioDeviceID hdmiDev   = findAudioDeviceByUid("FireflyRK3588SHdmi_UID");
  AudioDeviceID analogDev = findAudioDeviceByUid("FireflyRK3588SAudio_UID");
  bool hdmiSel   = (hdmiDev != kAudioObjectUnknown && curOut == hdmiDev);
  bool analogSel = (analogDev != kAudioObjectUnknown && curOut == analogDev);
  bool muted     = getDeviceMuted(curOut);

  [(NSMenuItem *)_miAudioHdmi setState:(hdmiSel ? 1 : 0)];
  [(NSMenuItem *)_miAudioHdmi setEnabled:(hdmiDev != kAudioObjectUnknown)];
  [(NSMenuItem *)_miAudioAnalog setState:(analogSel ? 1 : 0)];
  [(NSMenuItem *)_miAudioAnalog setEnabled:(analogDev != kAudioObjectUnknown)];
  [(NSMenuItem *)_miAudioMute setState:(muted ? 1 : 0)];
  [_miAudioHdr setTitle:[NSString stringWithFormat:@"Audio Output (48 kHz%s):",
                         muted ? " | MUTED" : (hdmiSel ? " | HDMI0" : " | 3.5mm")]];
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
  [_miHwHdr setTitle:[NSString stringWithFormat:@"SoC %.1f°C | Fan %@ | %@ mW | Big %@MHz",
                      (double)socMc / 1000.0, fan.length ? fan : @"-", pwr.length ? pwr : @"-",
                      b01.length ? b01 : @"-"]];
  [_miRtcHdr setTitle:[NSString stringWithFormat:@"RTC (HYM8563): %@", rtc.length ? rtc : @"-"]];
}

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

- (void)onToggleMute:(id)sender {
  (void)sender;
  AudioDeviceID curOut = getDefaultOutputDevice();
  setDeviceMuted(curOut, !getDeviceMuted(curOut));
  [self refreshAudioMenu];
}

- (void)onConnectWifi:(id)sender {
  (void)sender;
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
  if (_lastSsid.length > 0) sf.stringValue = _lastSsid;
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
  _lastBleSummary = @"Bluetooth 4.2: Scanning nearby BLE...";
  [_miBtHdr setTitle:_lastBleSummary];
  dispatch_async(dispatch_get_global_queue(0, 0), ^{
    FILE *fp = popen("/usr/local/bin/firefly-wireless-bench --bt-only 2>/dev/null", "r");
    NSString *summary = @"Bluetooth 4.2: Ready";
    if (fp) {
      char line[256];
      while (fgets(line, sizeof(line), fp)) {
        if (strstr(line, "ota_adv_reports=")) {
          NSString *s = [[NSString stringWithUTF8String:line]
                         stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
          summary = [@"BT 4.2 BLE: " stringByAppendingString:s];
          break;
        }
      }
      (void)pclose(fp);
    }
    dispatch_async(dispatch_get_main_queue(), ^{
      _lastBleSummary = summary;
      [self refreshStatus:nil];
    });
  });
}

- (void)onOpenWireless:(id)sender { (void)sender; launchDetached("/usr/bin/open", "/Applications/FireflyWireless.app", nullptr); }
- (void)onOpenMonitor:(id)sender  { (void)sender; launchDetached("/usr/bin/open", "/Applications/FireflyMonitor.app", nullptr); }
- (void)onOpenControlDeck:(id)sender { (void)sender; launchDetached("/usr/bin/open", "/Applications/FireflyControlDeck.app", nullptr); }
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
      printf("FIREFLY_STATUSBAR_OK title='%s' menu_items=%ld wifi='%s' bt='%s' audio='%s' hw='%s' rtc='%s'\n",
             title.UTF8String, (long)items,
             [(NSMenuItem *)ctl.miWifiHdr title].UTF8String,
             [(NSMenuItem *)ctl.miBtHdr title].UTF8String,
             [(NSMenuItem *)ctl.miAudioHdr title].UTF8String,
             [(NSMenuItem *)ctl.miHwHdr title].UTF8String,
             [(NSMenuItem *)ctl.miRtcHdr title].UTF8String);
      return (items >= 15) ? 0 : 2;
    }

    [NSTimer scheduledTimerWithTimeInterval:3.0 target:ctl selector:@selector(refreshStatus:) userInfo:nil repeats:YES];
    [NSApp run];
  }
  return 0;
}

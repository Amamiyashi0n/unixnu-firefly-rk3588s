// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-sp-hook.m: Live hardware-backed macOS system_profiler hook (installed at /usr/local/bin/system_profiler)
// Enriches SPBluetoothDataType & SPDisplaysDataType from live kernel sysctl debug.firefly_wireless
// (real RTL8821CU BT 4.2 BD_ADDR/FW/state/USB vendor) and Mali-G610 MC4 identity while passing
// every other reporter & option straight through /usr/sbin/system_profiler untouched.
#import <Foundation/Foundation.h>
#include <errno.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

typedef struct {
  int  bt_ready;
  char bt_fw[32];
  char bt_bd[24];
} BtLiveInfo;

static BtLiveInfo query_live_bt(void) {
  BtLiveInfo info;
  memset(&info, 0, sizeof(info));
  char buf[512] = {0};
  size_t len = sizeof(buf) - 1;
  if (sysctlbyname("debug.firefly_wireless", buf, &len, NULL, 0) != 0) return info;
  buf[sizeof(buf) - 1] = '\0';
  const char *p = strstr(buf, "bt=[");
  if (!p) return info;
  const char *r = strstr(p, "ready:");
  if (r) info.bt_ready = (int)strtol(r + 6, NULL, 10);
  const char *f = strstr(p, "fw:");
  if (f) {
    f += 3;
    size_t i = 0;
    while (f[i] && f[i] != ',' && f[i] != ']' && i + 1 < sizeof(info.bt_fw)) {
      info.bt_fw[i] = f[i];
      i++;
    }
    info.bt_fw[i] = '\0';
  }
  const char *b = strstr(p, "bd:");
  if (b) {
    b += 3;
    size_t i = 0;
    while (b[i] && b[i] != ',' && b[i] != ']' && i + 1 < sizeof(info.bt_bd)) {
      char c = b[i];
      if (c >= 'a' && c <= 'f') c = (char)(c - 'a' + 'A');
      info.bt_bd[i] = c;
      i++;
    }
    info.bt_bd[i] = '\0';
  }
  return info;
}

static NSData *patch_xml_output(NSData *raw, const BtLiveInfo *bt) {
  if (!raw || raw.length == 0) return raw;
  NSPropertyListFormat fmt = NSPropertyListXMLFormat_v1_0;
  id obj = [NSPropertyListSerialization propertyListWithData:raw
                                                     options:NSPropertyListMutableContainersAndLeaves
                                                      format:&fmt
                                                       error:nil];
  if (![obj isKindOfClass:[NSArray class]]) return raw;
  BOOL changed = NO;
  for (id section in (NSArray *)obj) {
    if (![section isKindOfClass:[NSMutableDictionary class]]) continue;
    NSString *dt = section[@"_dataType"];
    NSArray *items = section[@"_items"];
    if (![items isKindOfClass:[NSArray class]]) continue;
    if ([dt isEqualToString:@"SPBluetoothDataType"] && bt->bt_ready) {
      for (id it in items) {
        if (![it isKindOfClass:[NSMutableDictionary class]]) continue;
        NSMutableDictionary *cp = it[@"controller_properties"];
        if (![cp isKindOfClass:[NSMutableDictionary class]]) continue;
        if (bt->bt_bd[0]) cp[@"controller_address"] = [NSString stringWithUTF8String:bt->bt_bd];
        cp[@"controller_chipset"] = @"Realtek RTL8821CU (Bluetooth 4.2)";
        if (bt->bt_fw[0]) cp[@"controller_firmwareVersion"] = [NSString stringWithUTF8String:bt->bt_fw];
        cp[@"controller_state"] = @"attrib_on";
        cp[@"controller_transport"] = @"USB";
        cp[@"controller_vendorID"] = @"0x0BDA (Realtek Semiconductor Corp.)";
        changed = YES;
      }
    } else if ([dt isEqualToString:@"SPDisplaysDataType"]) {
      for (id it in items) {
        if (![it isKindOfClass:[NSMutableDictionary class]]) continue;
        NSString *model = it[@"sppci_model"];
        if (!model || [model isEqualToString:@"Rockchip RK3588S"]) {
          it[@"sppci_model"] = @"Arm Mali-G610 MC4";
          it[@"_name"] = @"Arm Mali-G610 MC4";
          changed = YES;
        }
        NSString *vend = it[@"spdisplays_vendor"];
        if (!vend || [vend containsString:@"0x106b"] || [vend containsString:@"Apple"]) {
          it[@"spdisplays_vendor"] = @"ARM (0x13b5)";
          changed = YES;
        }
      }
    }
  }
  if (!changed) return raw;
  NSData *out = [NSPropertyListSerialization dataWithPropertyList:obj
                                                           format:NSPropertyListXMLFormat_v1_0
                                                          options:0
                                                            error:nil];
  return out ?: raw;
}

static NSString *patch_text_output(NSString *text, const BtLiveInfo *bt) {
  if (!text || text.length == 0) return text;
  NSArray<NSString *> *lines = [text componentsSeparatedByString:@"\n"];
  NSMutableArray<NSString *> *out = [NSMutableArray arrayWithCapacity:lines.count];
  BOOL inBt = NO, inDisp = NO, btAddrAdded = NO;
  for (NSString *line in lines) {
    NSString *trim = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([line hasPrefix:@"Bluetooth:"]) { inBt = YES; inDisp = NO; btAddrAdded = NO; }
    else if ([line hasPrefix:@"Graphics/Displays:"]) { inDisp = YES; inBt = NO; }
    else if (line.length > 0 && ![line hasPrefix:@" "] && [line hasSuffix:@":"]) { inBt = NO; inDisp = NO; }

    if (inBt && bt->bt_ready) {
      if ([trim hasPrefix:@"Address:"]) {
        btAddrAdded = YES;
        [out addObject:[NSString stringWithFormat:@"          Address: %s", bt->bt_bd]];
        continue;
      }
      if ([trim hasPrefix:@"State:"] && [trim containsString:@"Off"]) {
        if (!btAddrAdded && bt->bt_bd[0]) {
          [out addObject:[NSString stringWithFormat:@"          Address: %s", bt->bt_bd]];
          btAddrAdded = YES;
        }
        [out addObject:@"          State: On"];
        continue;
      }
      if ([trim hasPrefix:@"Chipset:"] &&
          ([trim containsString:@"APPLE_VIRTUAL"] || [trim containsString:@"BCM_4350C2"])) {
        [out addObject:@"          Chipset: Realtek RTL8821CU (Bluetooth 4.2)"];
        continue;
      }
      if ([trim hasPrefix:@"Firmware Version:"] &&
          ([trim isEqualToString:@"Firmware Version: v0"] || [trim isEqualToString:@"Firmware Version: v0 c0"]) &&
          bt->bt_fw[0]) {
        [out addObject:[NSString stringWithFormat:@"          Firmware Version: %s", bt->bt_fw]];
        continue;
      }
      if ([trim hasPrefix:@"Transport:"] && [trim containsString:@"PCIe"]) {
        [out addObject:@"          Transport: USB"];
        continue;
      }
      if ([trim hasPrefix:@"Vendor ID:"] && [trim containsString:@"0x004C"]) {
        [out addObject:@"          Vendor ID: 0x0BDA (Realtek Semiconductor Corp.)"];
        continue;
      }
    }
    if (inDisp) {
      if ([line isEqualToString:@"    Rockchip RK3588S:"]) {
        [out addObject:@"    Arm Mali-G610 MC4:"];
        continue;
      }
      if ([trim isEqualToString:@"Chipset Model: Rockchip RK3588S"]) {
        [out addObject:@"      Chipset Model: Arm Mali-G610 MC4"];
        continue;
      }
      if ([trim isEqualToString:@"Vendor: Apple (0x106b)"]) {
        [out addObject:@"      Vendor: ARM (0x13b5)"];
        continue;
      }
    }
    [out addObject:line];
  }
  return [out componentsJoinedByString:@"\n"];
}

int main(int argc, char **argv) {
  @autoreleasepool {
    BOOL wantXml = NO, wantBt = NO, wantDisp = NO, hasDataType = NO;
    for (int i = 1; i < argc; ++i) {
      if (strcmp(argv[i], "-xml") == 0) wantXml = YES;
      else if (strstr(argv[i], "DataType") != NULL) {
        hasDataType = YES;
        if (strcmp(argv[i], "SPBluetoothDataType") == 0) wantBt = YES;
        if (strcmp(argv[i], "SPDisplaysDataType") == 0) wantDisp = YES;
      }
    }
    if (hasDataType && !wantBt && !wantDisp) {
      execv("/usr/sbin/system_profiler", argv);
      perror("execv(/usr/sbin/system_profiler)");
      return 127;
    }

    int pfd[2];
    if (pipe(pfd) != 0) {
      execv("/usr/sbin/system_profiler", argv);
      return 127;
    }
    posix_spawn_file_actions_t fa;
    posix_spawn_file_actions_init(&fa);
    posix_spawn_file_actions_addclose(&fa, pfd[0]);
    posix_spawn_file_actions_adddup2(&fa, pfd[1], STDOUT_FILENO);
    posix_spawn_file_actions_addclose(&fa, pfd[1]);

    char **nargv = (char **)calloc((size_t)argc + 1, sizeof(char *));
    nargv[0] = (char *)"/usr/sbin/system_profiler";
    for (int i = 1; i < argc; ++i) nargv[i] = argv[i];

    pid_t pid = 0;
    int sret = posix_spawn(&pid, "/usr/sbin/system_profiler", &fa, NULL, nargv, environ);
    posix_spawn_file_actions_destroy(&fa);
    free(nargv);
    close(pfd[1]);
    if (sret != 0) {
      close(pfd[0]);
      return 127;
    }

    NSMutableData *buf = [NSMutableData data];
    uint8_t chunk[16384];
    ssize_t n = 0;
    while ((n = read(pfd[0], chunk, sizeof(chunk))) > 0) {
      [buf appendBytes:chunk length:(NSUInteger)n];
    }
    close(pfd[0]);
    int status = 0;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
    int exitCode = WIFEXITED(status) ? WEXITSTATUS(status) : 1;

    BtLiveInfo bt = query_live_bt();
    NSData *outData = buf;
    if (wantXml) {
      outData = patch_xml_output(buf, &bt);
    } else {
      NSString *txt = [[NSString alloc] initWithData:buf encoding:NSUTF8StringEncoding];
      if (txt) {
        NSString *patched = patch_text_output(txt, &bt);
        outData = [patched dataUsingEncoding:NSUTF8StringEncoding] ?: buf;
      }
    }
    (void)fwrite(outData.bytes, 1, outData.length, stdout);
    fflush(stdout);
    return exitCode;
  }
}

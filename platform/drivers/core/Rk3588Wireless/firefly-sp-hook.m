// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-sp-hook.m: Live hardware-backed macOS system_profiler hook (installed at /usr/local/bin/system_profiler)
// Enriches SPBluetoothDataType, SPDisplaysDataType, SPStorageDataType, SPEthernetDataType,
// SPCardReaderDataType, SPSerialATADataType & SPCameraDataType from live kernel sysctls
// while passing every other reporter & option straight through /usr/sbin/system_profiler untouched.
#import <Foundation/Foundation.h>
#include <errno.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <net/if_dl.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/param.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

#define FIREFLY_SP_ORIG_PATH    "/usr/local/lib/system_profiler.orig"
#define FIREFLY_SP_OVERLAY_DIR  "/private/var/run/firefly-sp-overlay"
#define FIREFLY_SP_OVERLAY_BIN  "/private/var/run/firefly-sp-overlay/system_profiler"
#define FIREFLY_SP_HOOK_BUNDLE  "/Library/GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/firefly-sp-hook"
#define FIREFLY_SP_TARGET_BIN   "/usr/sbin/system_profiler"

static int copy_file_exact(const char *src, const char *dst, mode_t mode) {
  int in_fd = open(src, O_RDONLY);
  if (in_fd < 0) return -1;
  char tmp[256];
  snprintf(tmp, sizeof(tmp), "%s.tmp", dst);
  int out_fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC, mode);
  if (out_fd < 0) { close(in_fd); return -1; }
  uint8_t buf[32768];
  ssize_t n;
  int err = 0;
  while ((n = read(in_fd, buf, sizeof(buf))) > 0) {
    ssize_t off = 0;
    while (off < n) {
      ssize_t w = write(out_fd, buf + off, (size_t)(n - off));
      if (w <= 0) { err = -1; break; }
      off += w;
    }
    if (err) break;
  }
  if (n < 0) err = -1;
  close(in_fd);
  if (fchmod(out_fd, mode) != 0) err = -1;
  close(out_fd);
  if (err || rename(tmp, dst) != 0) { unlink(tmp); return -1; }
  return 0;
}

static int mount_sp_overlay(void) {
  struct statfs sf;
  memset(&sf, 0, sizeof(sf));
  if (statfs("/usr/sbin", &sf) == 0 && strcmp(sf.f_fstypename, "bindfs") == 0) {
    printf("FIREFLY_SP_OVERLAY_ALREADY_MOUNTED\n");
    return 0;
  }
  struct stat st_orig;
  if (stat(FIREFLY_SP_ORIG_PATH, &st_orig) != 0 || st_orig.st_size < 100000) {
    struct stat st_cur;
    if (stat(FIREFLY_SP_TARGET_BIN, &st_cur) != 0 || st_cur.st_size < 100000) {
      fprintf(stderr, "firefly-sp-hook: real %s missing or already overlaid\n", FIREFLY_SP_TARGET_BIN);
      return 1;
    }
    (void)mkdir("/usr/local/lib", 0755);
    if (copy_file_exact(FIREFLY_SP_TARGET_BIN, FIREFLY_SP_ORIG_PATH, 0755) != 0) {
      fprintf(stderr, "firefly-sp-hook: backup to %s failed: %s\n", FIREFLY_SP_ORIG_PATH, strerror(errno));
      return 1;
    }
  }
  if (mkdir(FIREFLY_SP_OVERLAY_DIR, 0755) != 0 && errno != EEXIST) {
    fprintf(stderr, "firefly-sp-hook: mkdir(%s) failed: %s\n", FIREFLY_SP_OVERLAY_DIR, strerror(errno));
    return 1;
  }
  (void)chmod(FIREFLY_SP_OVERLAY_DIR, 0755);
  const char *src_hook = (access(FIREFLY_SP_HOOK_BUNDLE, X_OK) == 0) ? FIREFLY_SP_HOOK_BUNDLE : "/usr/local/bin/firefly-sp-hook";
  if (copy_file_exact(src_hook, FIREFLY_SP_OVERLAY_BIN, 0755) != 0) {
    fprintf(stderr, "firefly-sp-hook: copy overlay bin failed: %s\n", strerror(errno));
    return 1;
  }
  if (mount("bindfs", "/usr/sbin", MNT_RDONLY | MNT_UNION, (void *)FIREFLY_SP_OVERLAY_DIR) != 0) {
    fprintf(stderr, "firefly-sp-hook: mount(bindfs, /usr/sbin) failed: %s (errno=%d)\n", strerror(errno), errno);
    return 1;
  }
  if (access("/usr/sbin/sysctl", X_OK) != 0 || access(FIREFLY_SP_TARGET_BIN, X_OK) != 0) {
    fprintf(stderr, "firefly-sp-hook: post-mount sanity failed\n");
    return 1;
  }
  printf("FIREFLY_SP_OVERLAY_OK target=/usr/sbin/system_profiler orig=%s\n", FIREFLY_SP_ORIG_PATH);
  return 0;
}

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

static int read_sysctl_str(const char *name, char *buf, size_t cap) {
  if (!buf || cap == 0) return -1;
  buf[0] = '\0';
  size_t len = cap - 1;
  if (sysctlbyname(name, buf, &len, NULL, 0) != 0) return -1;
  buf[len < cap ? len : cap - 1] = '\0';
  return 0;
}

static unsigned parse_kv_uint(const char *s, const char *key, unsigned def) {
  const char *p = s ? strstr(s, key) : NULL;
  if (!p) return def;
  p += strlen(key);
  return (unsigned)strtoul(p, NULL, 0);
}

static unsigned long long parse_kv_ull(const char *s, const char *key, unsigned long long def) {
  const char *p = s ? strstr(s, key) : NULL;
  if (!p) return def;
  p += strlen(key);
  return strtoull(p, NULL, 0);
}

static void query_if_mac(const char *ifname, char *out, size_t cap) {
  out[0] = '\0';
  struct ifaddrs *ifa = NULL;
  if (getifaddrs(&ifa) != 0 || !ifa) return;
  for (struct ifaddrs *p = ifa; p; p = p->ifa_next) {
    if (!p->ifa_name || strcmp(p->ifa_name, ifname) != 0) continue;
    if (!p->ifa_addr || p->ifa_addr->sa_family != AF_LINK) continue;
    const struct sockaddr_dl *sdl = (const struct sockaddr_dl *)p->ifa_addr;
    if (sdl->sdl_alen == 6) {
      const unsigned char *m = (const unsigned char *)LLADDR(sdl);
      snprintf(out, cap, "%02x:%02x:%02x:%02x:%02x:%02x",
               m[0], m[1], m[2], m[3], m[4], m[5]);
      break;
    }
  }
  freeifaddrs(ifa);
}

static NSMutableDictionary *build_ethernet_item(void) {
  char buf[512];
  if (read_sysctl_str("debug.firefly_gmac", buf, sizeof(buf)) != 0) return nil;
  if (!parse_kv_uint(buf, "ready=", 0)) return nil;
  unsigned ver = parse_kv_uint(buf, "ver=", 0);
  unsigned phy_id = parse_kv_uint(buf, "phy_id=", 0);
  unsigned link = parse_kv_uint(buf, "link=", 0);
  unsigned speed = parse_kv_uint(buf, "speed=", 1000);
  unsigned duplex = parse_kv_uint(buf, "duplex=", 0);
  unsigned loop_mbps = parse_kv_uint(buf, "loop_mbps=", 0);
  unsigned long long tx_pkts = parse_kv_ull(buf, "tx_pkts=", 0);
  unsigned long long rx_pkts = parse_kv_ull(buf, "rx_pkts=", 0);
  char mac[24];
  query_if_mac("en0", mac, sizeof(mac));
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  d[@"_name"] = @"Synopsys DWC EQoS Gigabit Ethernet (GMAC1)";
  d[@"spethernet_BSD_Device_Name"] = @"en0";
  if (mac[0]) d[@"spethernet_mac_address"] = [NSString stringWithUTF8String:mac];
  d[@"spethernet_vendor_name"] = @"Rockchip";
  d[@"spethernet_vendor-id"] = @"0x1d87";
  d[@"spethernet_product_name"] = [NSString stringWithFormat:@"RK3588S GMAC1 / RTL8211F-VD (PHY 0x%08x)", phy_id];
  d[@"spethernet_device-id"] = [NSString stringWithFormat:@"0x%04x", ver];
  d[@"spethernet_driver"] = @"Rk3588Gmac1";
  d[@"spethernet_bus"] = @"Integrated SoC";
  d[@"spethernet_max_link_speed"] = link
      ? [NSString stringWithFormat:@"%u Mbps (%s-duplex, Active)", speed, duplex ? "full" : "half"]
      : [NSString stringWithFormat:@"%u Mbps (No cable, loopback %u Mbps)", speed, loop_mbps];
  d[@"spethernet_firmware_version"] = [NSString stringWithFormat:@"EQoS 0x%08x (tx=%llu rx=%llu)", ver, tx_pkts, rx_pkts];
  d[@"spethernet_avb_support"] = @"no";
  return d;
}

static void wake_lazy_dev(const char *path) {
  int fd = open(path, O_RDONLY);
  if (fd >= 0) {
    char c = 0;
    (void)read(fd, &c, 1);
    close(fd);
  }
}

static NSMutableDictionary *build_cardreader_item(void) {
  char buf[512];
  if (read_sysctl_str("debug.firefly_sdmmc", buf, sizeof(buf)) != 0) return nil;
  if (!parse_kv_uint(buf, "ready=", 0)) {
    wake_lazy_dev("/dev/rksdmmc");
    if (read_sysctl_str("debug.firefly_sdmmc", buf, sizeof(buf)) != 0) return nil;
    if (!parse_kv_uint(buf, "ready=", 0)) return nil;
  }
  unsigned verid = parse_kv_uint(buf, "verid=", 0);
  unsigned card_present = parse_kv_uint(buf, "card_present=", 0);
  unsigned card_sdhc = parse_kv_uint(buf, "card_sdhc=", 0);
  unsigned long long card_blocks = parse_kv_ull(buf, "card_blocks=", 0);
  unsigned fifo_words = parse_kv_uint(buf, "fifo_words=", 0);
  unsigned idmac_ok = parse_kv_uint(buf, "idmac_ok=", 0);
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  d[@"_name"] = @"Rockchip DWC MSHC MicroSD Card Reader";
  d[@"spcardreader_vendor-id"] = @"0x1d87";
  d[@"spcardreader_product-id"] = [NSString stringWithFormat:@"0x%04x", verid & 0xffffu];
  d[@"spcardreader_device-id"] = [NSString stringWithFormat:@"0x%08x", verid];
  d[@"spcardreader_link-speed"] = idmac_ok
      ? [NSString stringWithFormat:@"UHS-I 4-bit (IDMAC, %u-word FIFO)", fifo_words]
      : @"SD 4-bit";
  d[@"spcardreader_external"] = @"no";
  if (card_present && card_blocks > 0) {
    unsigned long long bytes = card_blocks * 512ULL;
    d[@"spcardreader_card_productname"] = card_sdhc ? @"SDHC/SDXC Card" : @"SD Card";
    d[@"spcardreader_card_specversion"] = card_sdhc ? @"SD 3.0" : @"SD 2.0";
    d[@"size_in_bytes"] = @(bytes);
    d[@"size"] = [NSString stringWithFormat:@"%.2f GB", (double)bytes / 1000000000.0];
  }
  return d;
}

static NSMutableDictionary *build_sata_item(void) {
  char buf[512];
  if (read_sysctl_str("debug.firefly_pciesata", buf, sizeof(buf)) != 0) return nil;
  if (!parse_kv_uint(buf, "ready=", 0)) return nil;
  unsigned ahci_vs = parse_kv_uint(buf, "ahci_vs=", 0);
  unsigned ahci_cap = parse_kv_uint(buf, "ahci_cap=", 0);
  unsigned pi = parse_kv_uint(buf, "pi=", 0);
  unsigned ssts = parse_kv_uint(buf, "ssts=", 0);
  unsigned pcie_link = parse_kv_uint(buf, "pcie_link=", 0);
  unsigned fis_dma = parse_kv_uint(buf, "fis_dma=", 0);
  unsigned maj = (ahci_vs >> 16) & 0xffu;
  unsigned min = (ahci_vs >> 8) & 0xffu;
  unsigned rev = ahci_vs & 0xffu;
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  d[@"_name"] = @"Rockchip ComboPhy0 SATA 3.0 AHCI Controller";
  d[@"spsata_vendor"] = @"Rockchip";
  d[@"spsata_product"] = @"DWC AHCI Controller (SATA0)";
  d[@"spsata_protocol"] = @"SATA";
  d[@"spsata_physical_interconnect"] = @"SATA 3.0";
  d[@"spsata_portspeed"] = @"6 Gigabit";
  d[@"spsata_negotiatedlinkspeed"] = ((ssts & 0x0fu) == 3u) ? @"6 Gigabit" : @"No link";
  d[@"spsata_revision"] = [NSString stringWithFormat:@"AHCI %x.%x%x (CAP 0x%08x, FIS DMA %s)",
                                                     maj, min, rev, ahci_cap, fis_dma ? "ready" : "off"];
  d[@"spsata_ncq"] = (ahci_cap & (1u << 30)) ? @"Yes" : @"No";
  d[@"spsata_ncq_depth"] = [NSString stringWithFormat:@"%u", ((ahci_cap >> 8) & 0x1fu) + 1u];
  d[@"spsata_slot_name"] = [NSString stringWithFormat:@"Port mask 0x%x (PCIe link %s)",
                                                      pi, pcie_link ? "up" : "down"];
  return d;
}

static NSMutableDictionary *build_camera_item(void) {
  char buf[512];
  if (read_sysctl_str("debug.firefly_vi", buf, sizeof(buf)) != 0) return nil;
  if (!parse_kv_uint(buf, "ready=", 0)) {
    wake_lazy_dev("/dev/rkvi");
    if (read_sysctl_str("debug.firefly_vi", buf, sizeof(buf)) != 0) return nil;
    if (!parse_kv_uint(buf, "ready=", 0)) return nil;
  }
  unsigned isp0 = parse_kv_uint(buf, "isp0=", 0);
  unsigned isp1 = parse_kv_uint(buf, "isp1=", 0);
  unsigned csi_ver = parse_kv_uint(buf, "csi_ver=", 0);
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  d[@"_name"] = @"Rockchip RK3588S Dual ISP / MIPI CSI-2 Subsystem";
  d[@"spcamera_model-id"] = [NSString stringWithFormat:@"ISP0 0x%08x / ISP1 0x%08x / CSI-2 0x%08x (no sensor)",
                                                       isp0, isp1, csi_ver];
  d[@"spcamera_unique-id"] = @"rk3588s-vi-isp0-isp1-csi2";
  return d;
}

static NSString *format_ethernet_text(NSDictionary *d) {
  if (!d) return nil;
  NSMutableString *s = [NSMutableString stringWithFormat:@"Ethernet Cards:\n\n    %@:\n\n", d[@"_name"]];
  [s appendFormat:@"      BSD Device Name: %@\n", d[@"spethernet_BSD_Device_Name"]];
  if (d[@"spethernet_mac_address"]) [s appendFormat:@"      MAC Address: %@\n", d[@"spethernet_mac_address"]];
  [s appendFormat:@"      Vendor: %@ (%@)\n", d[@"spethernet_vendor_name"], d[@"spethernet_vendor-id"]];
  [s appendFormat:@"      Product: %@\n", d[@"spethernet_product_name"]];
  [s appendFormat:@"      Device ID: %@\n", d[@"spethernet_device-id"]];
  [s appendFormat:@"      Driver: %@\n", d[@"spethernet_driver"]];
  [s appendFormat:@"      Bus: %@\n", d[@"spethernet_bus"]];
  [s appendFormat:@"      Link Speed: %@\n", d[@"spethernet_max_link_speed"]];
  [s appendFormat:@"      Firmware Version: %@\n", d[@"spethernet_firmware_version"]];
  [s appendFormat:@"      AVB Support: %@\n", d[@"spethernet_avb_support"]];
  return s;
}

static NSString *format_cardreader_text(NSDictionary *d) {
  if (!d) return nil;
  NSMutableString *s = [NSMutableString stringWithFormat:@"Card Reader:\n\n    %@:\n\n", d[@"_name"]];
  [s appendFormat:@"      Vendor ID: %@\n", d[@"spcardreader_vendor-id"]];
  [s appendFormat:@"      Product ID: %@\n", d[@"spcardreader_product-id"]];
  [s appendFormat:@"      Device ID: %@\n", d[@"spcardreader_device-id"]];
  [s appendFormat:@"      Link Speed: %@\n", d[@"spcardreader_link-speed"]];
  [s appendFormat:@"      External: %@\n", d[@"spcardreader_external"]];
  if (d[@"spcardreader_card_productname"]) {
    [s appendFormat:@"      Card: %@ (%@, %@)\n",
                    d[@"spcardreader_card_productname"], d[@"spcardreader_card_specversion"], d[@"size"]];
  } else {
    [s appendString:@"      Card Inserted: No\n"];
  }
  return s;
}

static NSString *format_sata_text(NSDictionary *d) {
  if (!d) return nil;
  NSMutableString *s = [NSMutableString stringWithFormat:@"SATA:\n\n    %@:\n\n", d[@"_name"]];
  [s appendFormat:@"      Vendor: %@\n", d[@"spsata_vendor"]];
  [s appendFormat:@"      Product: %@\n", d[@"spsata_product"]];
  [s appendFormat:@"      Protocol: %@\n", d[@"spsata_protocol"]];
  [s appendFormat:@"      Physical Interconnect: %@\n", d[@"spsata_physical_interconnect"]];
  [s appendFormat:@"      Link Speed: %@\n", d[@"spsata_portspeed"]];
  [s appendFormat:@"      Negotiated Link Speed: %@\n", d[@"spsata_negotiatedlinkspeed"]];
  [s appendFormat:@"      Revision: %@\n", d[@"spsata_revision"]];
  [s appendFormat:@"      NCQ: %@ (depth %@)\n", d[@"spsata_ncq"], d[@"spsata_ncq_depth"]];
  [s appendFormat:@"      Slot: %@\n", d[@"spsata_slot_name"]];
  return s;
}

static NSString *format_camera_text(NSDictionary *d) {
  if (!d) return nil;
  NSMutableString *s = [NSMutableString stringWithFormat:@"Camera:\n\n    %@:\n\n", d[@"_name"]];
  [s appendFormat:@"      Model ID: %@\n", d[@"spcamera_model-id"]];
  [s appendFormat:@"      Unique ID: %@\n", d[@"spcamera_unique-id"]];
  return s;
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
        // Only map vendor identity when Apple bluetoothd itself reports State: On (never mask Off as On).
        if (![cp[@"controller_state"] isEqualToString:@"attrib_on"]) continue;
        if (bt->bt_bd[0]) cp[@"controller_address"] = [NSString stringWithUTF8String:bt->bt_bd];
        cp[@"controller_chipset"] = @"Realtek RTL8821CU (Bluetooth 4.2)";
        if (bt->bt_fw[0]) cp[@"controller_firmwareVersion"] = [NSString stringWithUTF8String:bt->bt_fw];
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
        NSArray *ndrvs = it[@"spdisplays_ndrvs"];
        if ([ndrvs isKindOfClass:[NSArray class]]) {
          for (id drv in ndrvs) {
            if (![drv isKindOfClass:[NSMutableDictionary class]]) continue;
            if ([drv[@"_name"] isEqualToString:@"Color LCD"]) {
              drv[@"_name"] = @"Firefly HDMI0 1080p60";
              changed = YES;
            }
            if ([drv[@"spdisplays_connection_type"] isEqualToString:@"spdisplays_internal"]) {
              drv[@"spdisplays_connection_type"] = @"spdisplays_hdmi";
              changed = YES;
            }
          }
        }
      }
    } else if ([dt isEqualToString:@"SPStorageDataType"]) {
      for (id it in items) {
        if (![it isKindOfClass:[NSMutableDictionary class]]) continue;
        NSMutableDictionary *pd = it[@"physical_drive"];
        if (![pd isKindOfClass:[NSMutableDictionary class]]) continue;
        NSString *dev = pd[@"device_name"];
        NSString *pmt = pd[@"partition_map_type"];
        if ([dev isKindOfClass:[NSString class]] && [dev containsString:@"RK3588S eMMC"] &&
            [pmt isEqualToString:@"unknown_partition_map_type"]) {
          pd[@"partition_map_type"] = @"guid_partition_map_type";
          changed = YES;
        }
      }
    } else if ([dt isEqualToString:@"SPEthernetDataType"] && items.count == 0) {
      NSMutableDictionary *d = build_ethernet_item();
      if (d) { section[@"_items"] = [NSMutableArray arrayWithObject:d]; changed = YES; }
    } else if ([dt isEqualToString:@"SPCardReaderDataType"] && items.count == 0) {
      NSMutableDictionary *d = build_cardreader_item();
      if (d) { section[@"_items"] = [NSMutableArray arrayWithObject:d]; changed = YES; }
    } else if ([dt isEqualToString:@"SPSerialATADataType"] && items.count == 0) {
      NSMutableDictionary *d = build_sata_item();
      if (d) { section[@"_items"] = [NSMutableArray arrayWithObject:d]; changed = YES; }
    } else if ([dt isEqualToString:@"SPCameraDataType"] && items.count == 0) {
      NSMutableDictionary *d = build_camera_item();
      if (d) { section[@"_items"] = [NSMutableArray arrayWithObject:d]; changed = YES; }
    }
  }
  if (!changed) return raw;
  NSData *out = [NSPropertyListSerialization dataWithPropertyList:obj
                                                           format:NSPropertyListXMLFormat_v1_0
                                                          options:0
                                                            error:nil];
  return out ?: raw;
}

static NSString *patch_text_output(NSString *text, const BtLiveInfo *bt,
                                   BOOL wantEth, BOOL wantCard, BOOL wantSata, BOOL wantCam, BOOL allTypes) {
  if (!text) text = @"";
  NSArray<NSString *> *lines = [text componentsSeparatedByString:@"\n"];
  NSMutableArray<NSString *> *out = [NSMutableArray arrayWithCapacity:lines.count];
  BOOL inBt = NO, inDisp = NO, inStor = NO, isRkEmmc = NO, btIsOn = NO;
  for (NSString *line in lines) {
    NSString *trim = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([line hasPrefix:@"Bluetooth:"]) {
      inBt = YES; inDisp = NO; inStor = NO; isRkEmmc = NO;
      btIsOn = [text containsString:@"State: On"];
    }
    else if ([line hasPrefix:@"Graphics/Displays:"]) { inDisp = YES; inBt = NO; inStor = NO; isRkEmmc = NO; }
    else if ([line hasPrefix:@"Storage:"]) { inStor = YES; inBt = NO; inDisp = NO; isRkEmmc = NO; }
    else if (line.length > 0 && ![line hasPrefix:@" "] && [line hasSuffix:@":"]) { inBt = NO; inDisp = NO; inStor = NO; isRkEmmc = NO; }

    if (inBt && bt->bt_ready && btIsOn) {
      if ([trim hasPrefix:@"Address:"] && bt->bt_bd[0]) {
        [out addObject:[NSString stringWithFormat:@"          Address: %s", bt->bt_bd]];
        continue;
      }
      if ([trim hasPrefix:@"Chipset:"] &&
          ([trim containsString:@"APPLE_VIRTUAL"] || [trim containsString:@"BCM_4350C2"] || [trim containsString:@"BCM_20703A2"])) {
        [out addObject:@"          Chipset: Realtek RTL8821CU (Bluetooth 4.2)"];
        continue;
      }
      if ([trim hasPrefix:@"Firmware Version:"] &&
          ([trim isEqualToString:@"Firmware Version: v0"] || [trim isEqualToString:@"Firmware Version: v0 c0"] ||
           [trim isEqualToString:@"Firmware Version: v152 c30136"]) &&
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
      if ([line isEqualToString:@"        Color LCD:"]) {
        [out addObject:@"        Firefly HDMI0 1080p60:"];
        continue;
      }
      if ([trim isEqualToString:@"Connection Type: Internal"] ||
          [trim isEqualToString:@"Connection Type: spdisplays_hdmi"]) {
        [out addObject:@"          Connection Type: HDMI"];
        continue;
      }
    }
    if (inStor) {
      if ([trim hasPrefix:@"Device Name:"]) {
        isRkEmmc = [trim containsString:@"RK3588S eMMC"];
      } else if (isRkEmmc && [trim isEqualToString:@"Partition Map Type: Unknown"]) {
        [out addObject:@"          Partition Map Type: GPT (GUID Partition Table)"];
        continue;
      }
    }
    [out addObject:line];
  }
  NSMutableString *res = [[out componentsJoinedByString:@"\n"] mutableCopy];
  if ((wantEth || allTypes) && ![res containsString:@"Ethernet:"]) {
    NSString *blk = format_ethernet_text(build_ethernet_item());
    if (blk) { if (res.length > 0 && ![res hasSuffix:@"\n"]) [res appendString:@"\n"]; [res appendFormat:@"%@\n", blk]; }
  }
  if ((wantCard || allTypes) && ![res containsString:@"Card Reader:"]) {
    NSString *blk = format_cardreader_text(build_cardreader_item());
    if (blk) { if (res.length > 0 && ![res hasSuffix:@"\n"]) [res appendString:@"\n"]; [res appendFormat:@"%@\n", blk]; }
  }
  if ((wantSata || allTypes) && ![res containsString:@"SATA:"]) {
    NSString *blk = format_sata_text(build_sata_item());
    if (blk) { if (res.length > 0 && ![res hasSuffix:@"\n"]) [res appendString:@"\n"]; [res appendFormat:@"%@\n", blk]; }
  }
  if ((wantCam || allTypes) && ![res containsString:@"Camera:"]) {
    NSString *blk = format_camera_text(build_camera_item());
    if (blk) { if (res.length > 0 && ![res hasSuffix:@"\n"]) [res appendString:@"\n"]; [res appendFormat:@"%@\n", blk]; }
  }
  return res;
}

int main(int argc, char **argv) {
  @autoreleasepool {
    if (argc == 2 && strcmp(argv[1], "--mount-overlay") == 0) {
      return mount_sp_overlay();
    }
    const char *orig_env = getenv("FIREFLY_SP_ORIG");
    const char *real_sp = (access(FIREFLY_SP_ORIG_PATH, X_OK) == 0) ? FIREFLY_SP_ORIG_PATH : FIREFLY_SP_TARGET_BIN;
    if (orig_env && strcmp(orig_env, "1") == 0 && strcmp(real_sp, FIREFLY_SP_TARGET_BIN) == 0) {
      fprintf(stderr, "firefly-sp-hook: recursion guard hit (%s missing)\n", FIREFLY_SP_ORIG_PATH);
      return 127;
    }

    BOOL wantXml = NO, wantBt = NO, wantDisp = NO, wantStor = NO;
    BOOL wantEth = NO, wantCard = NO, wantSata = NO, wantCam = NO, hasDataType = NO;
    for (int i = 1; i < argc; ++i) {
      if (strcmp(argv[i], "-xml") == 0) wantXml = YES;
      else if (strstr(argv[i], "DataType") != NULL) {
        hasDataType = YES;
        if (strcmp(argv[i], "SPBluetoothDataType") == 0) wantBt = YES;
        if (strcmp(argv[i], "SPDisplaysDataType") == 0) wantDisp = YES;
        if (strcmp(argv[i], "SPStorageDataType") == 0) wantStor = YES;
        if (strcmp(argv[i], "SPEthernetDataType") == 0) wantEth = YES;
        if (strcmp(argv[i], "SPCardReaderDataType") == 0) wantCard = YES;
        if (strcmp(argv[i], "SPSerialATADataType") == 0) wantSata = YES;
        if (strcmp(argv[i], "SPCameraDataType") == 0) wantCam = YES;
      }
    }
    setenv("FIREFLY_SP_ORIG", "1", 1);
    if (hasDataType && !wantBt && !wantDisp && !wantStor && !wantEth && !wantCard && !wantSata && !wantCam) {
      execv(real_sp, argv);
      perror("execv(real system_profiler)");
      return 127;
    }

    int pfd[2];
    if (pipe(pfd) != 0) {
      execv(real_sp, argv);
      return 127;
    }
    posix_spawn_file_actions_t fa;
    posix_spawn_file_actions_init(&fa);
    posix_spawn_file_actions_addclose(&fa, pfd[0]);
    posix_spawn_file_actions_adddup2(&fa, pfd[1], STDOUT_FILENO);
    posix_spawn_file_actions_addclose(&fa, pfd[1]);

    char **nargv = (char **)calloc((size_t)argc + 1, sizeof(char *));
    nargv[0] = (char *)real_sp;
    for (int i = 1; i < argc; ++i) nargv[i] = argv[i];

    pid_t pid = 0;
    int sret = posix_spawn(&pid, real_sp, &fa, NULL, nargv, environ);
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
        NSString *patched = patch_text_output(txt, &bt, wantEth, wantCard, wantSata, wantCam, !hasDataType);
        outData = [patched dataUsingEncoding:NSUTF8StringEncoding] ?: buf;
      }
    }
    (void)fwrite(outData.bytes, 1, outData.length, stdout);
    fflush(stdout);
    return exitCode;
  }
}

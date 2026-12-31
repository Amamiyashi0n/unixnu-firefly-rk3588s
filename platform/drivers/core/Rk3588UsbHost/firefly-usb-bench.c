// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-usb-bench.c: End-to-End 5-Controller USB Host Audit (xHCI 1.10 + EHCI0/1 + OHCI0/1) & TRB DMA Latency Test
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/sysctl.h>
#include <unistd.h>
#include "Rk3588UsbHost.h"

static int wireless_hs_ready(void) {
  char wbuf[512];
  memset(wbuf, 0, sizeof(wbuf));
  size_t wlen = sizeof(wbuf) - 1;
  return (sysctlbyname("debug.firefly_wireless", wbuf, &wlen, NULL, 0) == 0 &&
          strstr(wbuf, "ready=1") != NULL &&
          strstr(wbuf, "wifi=[ready:1") != NULL) ? 1 : 0;
}

int main(int argc, char **argv) {
  int fd = open("/dev/rkusb", O_RDWR);
  if (fd < 0) {
    perror("open(/dev/rkusb)");
    return 1;
  }
  if (argc == 2 && (strcmp(argv[1], "--ext-disk-attach") == 0 || strcmp(argv[1], "--ext-disk-detach") == 0)) {
    uint32_t op = (strcmp(argv[1], "--ext-disk-attach") == 0) ? 1u : 0u;
    if (ioctl(fd, FIREFLY_USB_IOC_TEST_EXT_DISK, &op) != 0) {
      perror("FIREFLY_USB_IOC_TEST_EXT_DISK");
      close(fd);
      return 6;
    }
    close(fd);
    printf("EXT_DISK_OK op=%u\n", op);
    return 0;
  }
  FireflyUsbInfo info;
  memset(&info, 0, sizeof(info));
  if (ioctl(fd, FIREFLY_USB_IOC_INFO, &info) != 0) {
    perror("FIREFLY_USB_IOC_INFO");
    close(fd);
    return 2;
  }
  int hs_wifi_ok = (!info.ehci1_companion_safe && info.ehci1_hciver == 0x0100u && wireless_hs_ready());
  /* Wait up to 5s if Rk3588Wireless is mid-handoff from OHCI1 to EHCI1 during early boot. */
  if (!info.ehci1_companion_safe && info.ehci1_hciver == 0x0100u && !hs_wifi_ok) {
    for (int wait_i = 0; wait_i < 25; ++wait_i) {
      usleep(200000);
      if (wireless_hs_ready()) {
        hs_wifi_ok = 1;
        break;
      }
      if (ioctl(fd, FIREFLY_USB_IOC_INFO, &info) == 0 && info.ehci1_companion_safe == 1u) {
        break;
      }
    }
  }
  if (info.magic != FIREFLY_USB_MAGIC || info.controller_mask != 0x1fu ||
      !info.xhci_ready || (!info.ehci1_companion_safe && !hs_wifi_ok)) {
    fprintf(stderr, "USB5 info invalid: magic=0x%08x mask=0x%x xhci=%u ehci1_ver=0x%04x ehci1_safe=%u hs_wifi=%d\n",
            info.magic, info.controller_mask, info.xhci_ready, info.ehci1_hciver,
            info.ehci1_companion_safe, hs_wifi_ok);
    close(fd);
    return 3;
  }

  FireflyUsbTrbBenchReq req;
  memset(&req, 0, sizeof(req));
  req.iters = 64u;
  if (ioctl(fd, FIREFLY_USB_IOC_TRB_BENCH, &req) != 0) {
    perror("FIREFLY_USB_IOC_TRB_BENCH");
    close(fd);
    return 4;
  }
  close(fd);

  char sbuf[768];
  memset(sbuf, 0, sizeof(sbuf));
  size_t slen = sizeof(sbuf) - 1;
  int sc_ok = (sysctlbyname("debug.firefly_usb", sbuf, &slen, NULL, 0) == 0 && slen > 0);

  printf("[firefly-usb-bench] controllers=5/5(mask=0x%02x) xHCI(snpsid=0x%08x,ver=0x%04x) EHCI0(0x%04x) OHCI0(0x%02x) EHCI1(0x%04x,safe=%u,mode=%s) OHCI1(0x%02x,ctl=0x%08x)\n",
         info.controller_mask, info.snpsid, info.hci_ver, info.ehci0_hciver, info.ohci0_rev,
         info.ehci1_hciver, info.ehci1_companion_safe, hs_wifi_ok ? "HS-WiFi" : "OHCI1-safe",
         info.ohci1_rev, info.ohci1_control);
  printf("[firefly-usb-bench] XHCI_TRB_DMA completed=%u/%u elapsed_us=%u avg_rtt_ns=%u trbs_per_sec=%u sysctl_ok=%d\n",
         req.completed, req.iters, req.elapsed_us, req.avg_rtt_ns, req.trbs_per_sec, sc_ok);

  if (req.completed != 64u || !sc_ok) return 5;
  printf("FIREFLY_USB5_E2E_PASS\n");
  return 0;
}

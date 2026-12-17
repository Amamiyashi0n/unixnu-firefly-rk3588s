# Rk3588VopUsbDisp — Probe 267 30th Capstone `/dev/rk*` Display & 6x USB Matrix Driver

- **Device Node**: `/dev/rkvopusb` (`0666`, shared `16 KiB` `d_mmap` slot `29`, `FIREFLY_CDEV_MMAP_VERSION = 267`)
- **Sysctl Telemetry**: `sysctl debug.firefly_vopusb` (32nd `debug.firefly_*` kernel domain)
- **Hardware Coverage**:
  1. **Live VOP2 Display Processor (`vop@fdd90000`)**: Passive read-only verification of `VP2` `1920x1080@60Hz` scanout, `Esmart2` primary Aqua framebuffer `iova` / `stride = 7680`, `Esmart3` hardware cursor AXI read IDs, `OVL_LAYER_SEL`/`OVL_PORT_SEL`, dual `vop_mmu` paging (`0x19`), and live direct-scanout flip/remap counters.
  2. **DesignWare HDMI 2.1 QP TX (`hdmi@fde80000`), Samsung HDPTX HDMI 2.1 PHY (`hdptxphy0_grf@fd5e0000` -> `30/30` Non-Secure GRF/IOC) & Dual Samsung MIPI D/C-PHY Combo (`phy@feda0000`, `phy@fedb0000`)**.
  3. **Complete `6/6` Active SoC USB Controller Matrix**: `usb@fc000000` (DWC3 OTG0), `usb@fcd00000` (DWC3 HOST2 `xHCI 1.10`), `usb@fc800000` (`EHCI0`), `usb@fc840000` (`OHCI0`), `usb@fc880000` (`EHCI1`), and `usb@fc8c0000` (`OHCI1`), plus `usb_grf@fd5ac000` and `3/3` `usb2phy_grf` banks.

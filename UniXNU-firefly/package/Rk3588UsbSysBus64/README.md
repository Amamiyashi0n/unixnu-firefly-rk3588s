# Rk3588UsbSysBus64 — Probe 271 34th `/dev/rk*` Kernel Driver (64-Bit Dual-Arena `0x3ffffffffULL` Matrix)

- **Device Node & Arena 1 Slot**: `/dev/rkusbsys64` (`0666`, Slot `33` @ `0x31504000` in Arena 1 + 64-slot `FireflyCdevSummaryPage` @ `0x314d0000`), 36th `sysctl debug.firefly_usbsys64`, `0 B` XNU Mach-O segment growth.
- **Hardware Coverage**: 6/6 Multi-Protocol USB3/USB2 Controllers (`DWC3_OTG0`, `DWC3_HOST2`, `2xEHCI`, `2xOHCI`) + 5/5 Enabled USB/Combo PHYs (`3xUSB2PHY_GRF`, `USBDPPHY0_GRF`, `PIPEPHY2_GRF`), 26/26 Enabled Non-Secure `GRF/IOC` Syscon Banks (`0xfd588000..0xfd5f0000`), and 12/12 Coherent Bus Blocks (`DWCMSHC` eMMC, `GICD`, `2xGICv3-ITS`, `HWSPINLOCK` Slot `61`, `6x64-Bit RKTIMER`, `DW-WDT0`).

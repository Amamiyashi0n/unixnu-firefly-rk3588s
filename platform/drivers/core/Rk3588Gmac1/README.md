# Rk3588Gmac1 (RK3588S DWC EQoS 4.20a Gigabit Ethernet)

Native macOS Sequoia 15.8.3 BSD `ifnet` Gigabit Ethernet driver (`en0`) for the **Firefly ROC-RK3588S-PC V12** GMAC1 controller (`0xfe1c0000`, Realtek RTL8211F-VD GbE PHY).

## Features

- Preserves UEFI `GmacPlatformDxe` pinmux, RGMII delays, PHY reset, and OTP MAC (`7a:75:32:2a:56:9a`).
- Performs EQoS 4.20a DMA software reset, 125 MHz CSR 1us tick counter, 64-byte cache-line-aligned 32-slot TX/RX DMA descriptor rings (< 4 GiB contiguous DMA memory with `dc civac` maintenance), and MTL store-and-forward queues.
- Probes MDIO for the Realtek RTL8211F-VD PHY (`0x001c:0xc878` @ addr 1), polls link/speed/duplex every 500 ms, updates `PHP_GRF_CLK_CON1` (`0xfd5b0070`) for 10/100/1000 Mbps RGMII clocks, and exposes `en0` via `ifnet_allocate_extended` + `bpf_attach`.

## Hardware Verification (2026-12-01, Probe 147)

- Log: `inventory/sequoia-probe-147-gmac1-20261201.log`
- Verified on hardware: EQoS `version=0x00003051`, RTL8211F-VD PHY `0x001c:0xc878` detected at MDIO addr 1, `en0` attached with hardware MAC `7a:75:32:2a:56:9a`, live `ifconfig en0` verified via `adb shell` (link hot-plug ready).

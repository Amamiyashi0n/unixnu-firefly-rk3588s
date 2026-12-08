# Rk3588Wireless (`/dev/rkwireless` & `firefly-wireless-bench`)

Bare-metal macOS Sequoia 15.8.3 (`24H241`) kernel USB transport driver and 6-stage Bluetooth 4.2 + 802.11ac Dual-Band Wi-Fi hardware bring-up suite for the onboard **Realtek `RTL8821CU` (`0bda:c820`)** combo controller on **Firefly ROC-RK3588S-PC V12**.

## Architecture

- **Zero-Contention Lockless `OHCI1` `HcBulkHeadED` (`0x28`/`0x2c`) Engine (`Rk3588Wireless.cpp`):**
  - `FireflyHid.late.o` remains 100% untouched on `HcControlHeadED` (`0x20`/`0x24`, `CLF` bit 1), keeping downstream Hub (`1a40:0101`, `addr=2`) Port 2 physical USB HID (`1a81:101c`, `addr=5`) active without disruption.
  - `Rk3588Wireless` drives all Control (`EP0`), Interrupt (`EP 0x81`), and Bulk (`EP 0x02/0x82/0x84/0x05/0x06`) transfers to `0bda:c820` (`addr=4`, Full-Speed `12 Mbps`) exclusively through `HcBulkHeadED` (`0x28`) / `BLF` (bit 2) using a dedicated `256 KiB` Low-4G WC DMA carveout at `0x30d00000` mapped on `kernel_map` (`0` bytes in `g_io_map`, `ZERO_SIMD_OK`, `ZERO_CSTRING_OK`, `Segment __TEXT == 1,622,016` exact).
- **Bluetooth 4.2 + 802.11ac Wi-Fi Bring-Up (`/usr/local/bin/firefly-wireless-bench`):**
  - Parses Realtek `"Realtech"` EPATCH (`rtl8821c_fw.bin` + `rtl8821c_config.bin`), downloads firmware over HCI `0xfc20`, verifies `HCI_Reset` (`0x0c03`) + hardware `BD_ADDR` (`0x1009`), and executes a live 1.5 s 2.4 GHz over-the-air BLE active advertising scan (`0x200b`/`0x200c`).
  - Powers on the `RTL8821CU` 802.11ac MAC (`trans_carddis_to_cardemu_8821c` + `trans_cardemu_to_act_8821c`), reads and decompresses the 512-byte factory EFUSE (`0x8129`, IEEE 802.11 MAC at `0x107`, crystal cap, thermal meter), uploads `rtw8821c_fw.bin` (`139,472 B`, `v24.11`) via Bulk OUT + hardware `IDDMA` (`0x18780030 -> DMEM/IMEM`), boots the WL MCU to `REG_MCUFW_CTRL == 0xc078` (`FW_READY`), programs `REG_MACID` (`0x0610`), and updates `sysctl debug.firefly_wireless`.

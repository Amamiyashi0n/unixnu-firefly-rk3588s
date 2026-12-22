# FireflyWireless (`FireflyWireless.app`)

Native macOS Sequoia 15.8.3 (`24H241`, `arm64e` `PAC00`) desktop Dual-Band 802.11a/b/g/n/ac Wi-Fi & Bluetooth 4.2 BLE Control Center (`/Applications/FireflyWireless.app` + `/usr/local/bin/firefly-wireless`) for **Firefly ROC-RK3588S-PC** integrating:

- **Live Non-Root `UID 501` Dual-Band (2.4 GHz & 5 GHz) 22-Channel 802.11a/b/g/n/ac Active OTA Discovery:**
  - Drives `/dev/rkwireless` (`RTL8821CU` `0bda:c820` on lockless `OHCI1` `HcBulkHeadED`) and `/usr/local/bin/firefly-wifi-scan --json` natively inside `gui/501` across 2.4 GHz Ch 1–13 and 5 GHz Ch 36–48 & 149–165, reporting live per-AP SSID, BSSID, channel/frequency, RSSI dBm, `Wi-Fi 6/5/4/11g` PHY mode, and `OPEN/WPA/WPA2/WPA3-SAE` security.
- **Live Bluetooth 4.2 Active BLE Scanner (`SCAN_REQ` / `SCAN_RSP`) & GAP AD Decoder:**
  - Issues active 2.4 GHz BLE scanning (`HCI_LE_Set_Scan_Parameters` `type=0x01`) over USB HCI endpoints (`0x00` / `0x81`), decoding `ADV_IND`, `ADV_NONCONN_IND`, and `SCAN_RSP` GAP AD structures (Local Name, 16-bit Service UUIDs, TX Power, and Bluetooth SIG Company IDs) with shared-antenna `ltecoex(0x38)` PTA coexistence telemetry.
- **IEEE 802.11i `WPA2-PSK` (`PBKDF2-SHA1` / `PRF-384` / `EAPOL-Key` 4-Way Handshake / RFC 3610 `AES-CCMP-128`) & STA Frame Engine:**
  - Hardware-accelerated `CommonCrypto` implementation verified bit-exact against IEEE Std 802.11i-2004 Annex H.4 `PBKDF2` vectors, 4-Way EAPOL `KCK` MIC + RFC 3394 `KEK` `GTK` unwrap, and RFC 3610 Section 8 `AES-128-CCM` (`CCMP-128`) packet vector, plus 802.11ac MPDU wire-speed encryption/decryption benchmark and `--connect <SSID> --psk <passphrase>` STA Auth/Assoc/EAPOL synthesis.
- **`Mali-G610` `CAMetalLayer` Real-Time Dual-Band RF Spectrum Analyzer & Live `1920x1080@60Hz` Aqua Desktop Dashboard:**
  - Renders live 2.4 GHz & 5 GHz channel occupancy curves and BLE hopping activity via custom Metal shaders on `Mali-G610 MC4` (`800 MHz` PanVK Vulkan 1.4.354) paired with an `AppKit` / `CoreGraphics` dual-table Aqua `NSWindow` on `VOP2` `HDMI0`.

## Usage

```sh
# Automated 6-stage hardware/RF/crypto/GUI verification & privacy-masked 1920x1080 Aqua desktop capture
/usr/local/bin/firefly-wireless --benchmark

# Launch interactively inside UID 501 Aqua Desktop
open -n /Applications/FireflyWireless.app
```

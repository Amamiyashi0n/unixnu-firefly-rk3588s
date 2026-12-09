# Rk3588UsbAdb (Type-C DWC3 USB 2.0 Device + Native macOS `adbd`)

Synopsys DWC3 USB 2.0 High-Speed (480 Mbps) peripheral driver and zero-dependency native ARM64 macOS ADB daemon for the **Firefly ROC-RK3588S-PC V12** Type-C OTG0 port (`0xfc000000`).

## Components

- `Rk3588Dwc3Adb.cpp`:
  - Disables UEFI's Type-C 5V VBUS output (`GPIO1_PB1` @ `0xfec20000`), configures `USB_GRF` (`0xfd5ac000 + 0x01c = 0xffff0188`) for USB2-only OTG0, and sets `USB2PHY0_GRF` (`0xfd5d0000`) Device B-Valid.
  - Initializes DWC3 Device mode (`GCTL.PRTCAPDIR = 2`, 16-bit UTMI+, 64 KiB DMA buffer below 4 GiB with `dc civac` maintenance) and exposes standard ADB interface descriptors (`VID 0x2207`, `PID 0x0006`, class `0xFF/0x42/0x01`, Bulk OUT `0x01` / IN `0x81`, 512B MPS).
  - Registers BSD character device `/dev/firefly_adb` (`cdevsw_add` + `devfs_make_node`) with a 64 KiB RX ring buffer, serialized 16 KiB TX staging buffer, and full `DCTL.CSFTRST` soft-reconnect when `firefly-adbd` opens the device.
- `firefly-adbd.c`:
  - Native ARM64 macOS daemon (`-target arm64-apple-macos15.0 -Wl,-adhoc_codesign`, cdhash included in TrustCache) implementing ADB `CNXN` / `OPEN` / `OKAY` / `WRTE` / `CLSE` over `/dev/firefly_adb`.
  - Supports `shell:` (interactive PTY and command execution), `sync:` (`STAT` / `LIST` / `SEND` / `RECV`), and `reboot:`.

## Hardware Verification (2026-12-01, Probe 145)

- Log: `inventory/sequoia-probe-145-usb-adb-20261201.log`
- Verified `adb devices` (`522485aca1eb578e device`), 5 consecutive `adb shell` invocations (`exit=0`, `Darwin 24.6.0` / `macOS 15.8.3 24H241`), and 256 KiB random binary `adb push` + `adb pull` SHA-256 exact match.

## Watchdog Hold (Probe 146)

- `firefly_usb_adb_is_alive()` checks `userspaceOpen && configured && !sessionDisconnected` together with the `usbPollThread` heartbeat.
- `NativeEmmc` `wdtKicker()` feeds unconditionally during the initial `wdt-kick` grace window (default 1800 s) and then holds the watchdog indefinitely as long as ADB remains alive; 3 consecutive dead checks (15 s) release the watchdog so the board still auto-recovers on hangs.
- **Probe 220 Upgrade**: Added native `tcp:<port>` (`adb forward`) high-speed loopback socket forwarding (`TCP_NODELAY` + `shutdown(SHUT_RDWR)`), strict `FD_CLOEXEC` + child descriptor hygiene, and automatic `configd` Mach `TASK_BOOTSTRAP_PORT` attachment for spawned `shell:` sessions.

# UniXNU-firefly — Agent Notes

## Scope
Board integration repository for **Firefly ROC-RK3588S-PC V12** targeting **macOS Sequoia 15.8.3 (24H241)**.

## Important Context
- `board.toml` retains the historical `ipados-17.7.11-21H461` profile for vendored driver builds (`Rk3588Emmc`, `Mali`).
- The active macOS Sequoia 15.8.3 kernel build (`xnu-11417.140.69`, 16 KiB ARM64e + QARMA5 soft-PAuth) lives in `../build/sequoia-xnu/`, and the userspace Metal/PanVK stack lives in `../build/sequoia-metal/`.
- `scripts/inject-sequoia-root-adt.py` verifies the 229-byte `xsys` IM4P against the sealed OS snapshot name and injects `/chosen/root-snapshot-name` plus the 208-byte credential into `/chosen/secure-boot-hashes/system-volume-auth-blob`.
- `package/Rk3588Emmc/NativeEmmc.cpp` drives the eMMC `SHNGROOT` container (`mmcblk0p7`, LBA `21864448..122159039`) and feeds RK3588 WDT0 via `wdt-kick=1800`.

## Current Hardware Status (2026-11-30)
- Probe 141 (`../inventory/sequoia-probe-141-hdmi-vopreset-20261130.log`) boots macOS Sequoia 15.8.3 end-to-end on Firefly: sealed APFS ROSV root mount, `/sbin/launchd`, `WindowServer`, `loginwindow`, `SecurityAgent`, and `VTDecoderXPCService` all run cleanly on Mali-G610 (`NativeBridgeMetalDevice` / PanVK).
- Paired with the updated `uefi-firefly` (`Vop2Dxe` soft-reset + HDMI0-only 1080p60), the board now renders the full macOS Sequoia login screen over HDMI0.

## Pending Integration
- Unify the standalone `../build/sequoia-xnu/` macOS 15.8.3 profile into `board.toml` and update `porting.toml` schema status/evidence entries.
- Validate USB HID / desktop login (`Finder`, `Dock`) and evaluate RK3588 VOP2 direct scanout (`Rk3588VopDirect`).

## Type-C USB 2.0 ADB (2026-12-01, Probe 145)
- `package/Rk3588UsbAdb/Rk3588Dwc3Adb.cpp` + `firefly-adbd.c` implement RK3588S DWC3 USB 2.0 HS Device mode (`0xfc000000`), `/dev/firefly_adb`, and native ARM64 `adbd`.
- Verified on hardware (`../inventory/sequoia-probe-145-usb-adb-20261201.log`): `adb devices`, `adb shell` (`macOS 15.8.3 / Darwin 24.6.0`), and 256 KiB `adb push`/`pull` SHA-256 exact match.

## GMAC1 Ethernet & HID Input (2026-12-01, Probes 147–149)
- `package/Rk3588Gmac1/Rk3588Gmac1.cpp`: Native DWC EQoS 4.20a + RTL8211F-VD `en0` driver (`../inventory/sequoia-probe-147-gmac1-20261201.log`).
- `package/Rk3588Hid/FireflyHid.cpp`: Native `IOHIDDevice` subclass + `/dev/firefly_hid` + OHCI0/1 USB Boot HID poller (`../inventory/sequoia-probe-149-hid-20261201.log`).

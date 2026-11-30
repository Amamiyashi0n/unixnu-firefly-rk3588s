# UniXNU on Firefly ROC-RK3588S-PC

This device repository targets **macOS Sequoia 15.8.3 (24H241)** on the Firefly ROC-RK3588S-PC V12 (RK3588S, 8 GiB LPDDR4x, 64 GiB eMMC). The active source-kernel baseline is in `../build/sequoia-xnu/` and uses the macOS XNU build platform and kext ABI. `board.toml` selects the historical iPadOS 17.7.11 configuration for reproducing earlier hardware tests.

## Current evidence

- U-Boot starts a UEFI firmware-volume launcher from the eMMC ext4 `/boot` partition. The board has no SPI NOR.
- The iPadOS 17 XNU baseline mounted an eMMC APFS root and reached `launchd` in the 2026-11-08 capture at `../inventory/xnu-no-data-mount.log`.
- The historical iPadOS run then panicked after `tzinit` could not write to a Data volume.
- UART2 staged and booted the macOS source kernel. The 4 KiB and 16 KiB Firefly probes reached IOKit and stopped at the Image4 interface check in TrustCache initialization. See `../inventory/sequoia-probe-21.log` and `../inventory/sequoia-probe-25.log`.
- The revised DarwinBoot firmware handed off the 16 KiB source kernel on Firefly. The original 24H241 fileset reached its entry in QEMU and stopped at an Apple-specific register access.
- A stock-Linux probe on 2026-11-17 measured no native PAC on any of the eight RK3588S cores. The Apple 24H241 kernel collection contains ARM64e modules and requires an execution path with pointer authentication.

## Porting layout

| Path | Role |
| --- | --- |
| `board.toml`, `configs/`, `dts/` | Historical iPadOS configuration and shared board hardware description |
| `package/Rk3588Emmc`, `package/Mali` | Vendored driver snapshots; `.gitmodules` documents origins, but the current index contains regular files rather than gitlink submodules |
| `scripts/`, `patches/` | Mostly EVB10-derived builders and patches, pending a Firefly/macOS 15 audit |
| `porting.toml` | Status and next steps for the macOS 15 goal |
| `../uefi-firefly/` | Firefly UEFI platform and launcher |
| `../build/sequoia-xnu/` | Active macOS source baseline, packaging and UART2 test procedure |
| `../refs/` | Local vendor/reference source checkouts; see `../refs/README.md` |

RK3588 SoC support comes from `UniXNU-rk3588-common`. EVB10 and Orange Pi 5 are hardware and boot-flow references; their display, touch, Wi-Fi and audio results do not establish Firefly support. The board inventory records a USB RTL8821CU Wi-Fi device; the copied SDIO AP6398S code and `wlan` node need re-evaluation.

## macOS 15 path

1. Verify the 24H241 APFS volumes. The Apple installer BuildManifest already verifies the kernelcache and five trust caches.
2. Add a UniXNU profile for 24H241. The local source baseline pins public `xnu-11417.140.69`. The 24H241 binary identifies itself as `11417.140.69.713.47~2`.
3. Adapt the RK3588 patches, component bindings and authenticated execution path for the macOS 24H241 kernel collection.
4. Build System, cryptex and writable Data paths within the eMMC partition bounds; verify serial boot, root mount and `launchd` before display, input and GPU work.

See `../UNIXNU-PORT.md` for the project plan. Firmware, vendor binaries, Apple images, build products and hardware logs are not committed here.

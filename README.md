# UniXNU Firefly ROC-RK3588S-PC (macOS Sequoia 15.8.3 Port)

Bare-metal **macOS Sequoia 15.8.3 (24H241)** porting workspace for the **Firefly ROC-RK3588S-PC V12** (RK3588S, 8 GiB LPDDR4x, 64 GiB eMMC, no SPI NOR).

## Current Milestone (2026-12-02, Probe 175)

- **Boot, 4064 MiB High Memory & Userspace:** Boots macOS Sequoia 15.8.3 (24H241) on Firefly ROC-RK3588S-PC V12 using a source-built 16 KiB ARM64e XNU (`xnu-11417.140.69`), QARMA5 software PAuth (`tools/pauth/`), `cpumask=31` (4x Cortex-A76 big cores + boot core), `4064 MiB` physical RAM (`FIREFLY_OWNED_MEMORY_SIZE=0xFE000000`, **0 memory compressions**), sealed APFS ROSV root authentication (`28.2 MB/s` `dyld_shared_cache` reads), `/sbin/launchd`, and Mali-G610 750 MHz Metal-on-PanVK (`mali-pool=512`, CSF GPU fence sync).
- **VOP2 Zero-Copy Dual-Plane Scanout & 60 Hz Hardware Cursor:** Full-screen 1920x1080@60Hz HDMI0 output with zero-copy 40-bit PA `rockchip,iommu-v2` direct scanout on `Esmart2` (`layer0`) and premultiplied alpha hardware cursor overlay on `Esmart3` (`layer1`, unique AXI1 `ARID` `0x0a/0x0b` vs `0x0c/0x0d`, `vp2int=0x0` zero underflows), paired with arbitrary-position `TAILQ` out-of-order cursor swap retirement in `OriginalLegacyFramebufferABI.h` (`Rk3588Display` + `Rk3588VopDirect`).
- **Peripherals (USB Hub HID, Type-C ADB, Zero-Copy eMMC, Gigabit Ethernet):** Physical USB mouse/keyboard responsiveness verified on the macOS login screen via `Rk3588Hid` (OHCI0/1 + USB 2.0 Hub downstream enumeration), native Type-C `adb shell` / `adb push` (`Rk3588UsbAdb`), `273 MiB/s` zero-copy Scatter-Gather ADMA2 eMMC (`Rk3588Emmc`), and native RTL8211F-VD `en0` Gigabit Ethernet (`Rk3588Gmac1`).

## Repository Layout

| Directory | Description |
| --- | --- |
| `uefi-firefly/` | Firefly `edk2-rk3588` platform, ARM64 Image launcher, DarwinBoot Sequoia/entropy/PAuth patches, and local `Vop2Dxe` override |
| `UniXNU-firefly/` | Firefly board definitions, `firefly.dts`, Sequoia kernel driver packages (`Rk3588Display`, `Rk3588VopDirect`, `Rk3588Hid`, `Rk3588Emmc`, `Rk3588UsbAdb`, `Rk3588Gmac1`, `Mali`), and Sequoia root ADT injector |
| `tools/` | UART2 (1.5 Mbps) board-control/staging scripts and QARMA5 software PAuth implementation (`tools/pauth/`) |
| `patches/` | Host toolchain compatibility patches |
| `.agent/` | Agent handover docs covering architecture, operational workflows, safety rules, and progress/TODOs |
| `UNIXNU-PORT.md` | Historical porting design and reference overview |

See [`.agent/README.md`](.agent/README.md) and [`.agent/progress-and-todos.md`](.agent/progress-and-todos.md) for full architecture, build/flash workflows, and verified probe telemetry.

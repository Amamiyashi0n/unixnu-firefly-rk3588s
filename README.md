# UniXNU Firefly ROC-RK3588S-PC (macOS Sequoia 15.8.3 Port)

Bare-metal **macOS Sequoia 15.8.3 (24H241)** porting workspace for the **Firefly ROC-RK3588S-PC V12** (RK3588S, 8 GiB LPDDR4x with `4064 MiB` high RAM bank, 64 GiB eMMC, no SPI NOR).

## Current Milestone (2026-12-04, Probe 197)

- **EL0 `LDRAA`/`LDRAB` + `DIT` Soft-PAuth Fast Path, Cortex-A76 Scheduling & Full Aqua Desktop Session:** Boots macOS Sequoia 15.8.3 (24H241) autonomously on Firefly ROC-RK3588S-PC V12 (`xnu-11417.140.69`, 16 KiB ARM64e, `4064 MiB` high RAM) to macOS ADB online in **`74.1 s`** (`0` `armcpu` SMP warnings, 4x Cortex-A76 at `2,139–2,154 MHz` + A55 active) and logs into the full UID 501 Aqua desktop (`Finder`, `Dock`, `ControlCenter`, `Spotlight`, `NotificationCenter`, `WallpaperVideoExtension` `0.3%` steady CPU, `WindowServer` `0.0%–1.6%` steady CPU, `218 ms` interactive shell ping) using a 2,048-opcode `UDF #0xe800..0xefff` palette, 9-instruction PRF, 64B EL1 assembly fast paths, and `ptov_table`-safe EL0 `AT S1E0R` + `_pmap_valid_address` / `_phystokv` assembly fast paths for `retaa`/`retab`, `braa`/`blraa`, `pacia`/`autda`/`xpaci`, `ldraa`/`ldrab`, and ARMv8.4 `DIT`/`UAO`/`TCO`/`SSBS`/`SB`.
- **Mali-G610 800 MHz Native Vulkan 1.4.354 (`PanVK`) & Zero-Copy `'420v'` Video:** Runs Mali-G610 at `800 MHz` (`NPLL`, `mali-pool=320` `160 x 2 MiB` aligned pool, per-`Group` hardware `CSG_STATE_SUSPEND` / `CSG_STATE_RESUME` in MCU `AS0` `0x04400000 + idx * 0x40000`, `>=2`-chunk tiler heaps with `0` `CS_TILER_OOM`, `0 ms` `sandbox_check` preflight skipping for background helpers, `64 MiB` 4K media import cache, and 1-queue-per-client PanVK init). Concurrent live unlocked desktop `/usr/local/bin/mali-vk-bench` passes all checks (`224.9 us` compute, **`2,617.1 FPS`** 1080p dynamic rendering, **`94.6 FPS`** linear & **`87.6 FPS`** `_sRGB` 1080p `'420v'` zero-copy video with `YC planes 2 conv 0`, **`0` GPU stalls, `0` recoveries, `0` `fatal 0x49`, `0` MMU faults**).
- **VOP2 Zero-Copy Dual-Plane Scanout & 60 Hz Hardware Cursor:** Full-screen 1920x1080@60Hz HDMI0 output with zero-copy 40-bit PA `rockchip,iommu-v2` direct scanout on `Esmart2` (`layer0`) and premultiplied alpha hardware cursor overlay on `Esmart3` (`layer1`, distinct AXI1 `ARID` `0x0000b0a0` / `0x0000d0c0`, `vp2int=0x0`), paired with arbitrary-position `TAILQ` out-of-order cursor swap retirement in `OriginalLegacyFramebufferABI.h`.
- **Peripherals (USB Hub HID, Type-C ADB, Zero-Copy eMMC, Gigabit Ethernet):** Physical USB mouse/keyboard login & 60 Hz desktop cursor via `Rk3588Hid` (OHCI0/1 + USB 2.0 Hub downstream enumeration + `/dev/firefly_hid`), native Type-C `adb shell` / `adb push` (`Rk3588UsbAdb`), `273 MiB/s` zero-copy Scatter-Gather ADMA2 eMMC (`Rk3588Emmc`), and native RTL8211F-VD `en0` Gigabit Ethernet (`Rk3588Gmac1`).

- **3-Cluster CPU + DSU DVFS & Dual-Device CoreAudio HAL (`Rk3588Dvfs`, `FireflyAudio.driver`):** Scales `CPUB01` (`cpu 0..1`), `CPUB23` (`cpu 2..3`) (`408..2,400 MHz`, `675..1,000 mV` via `RK8602/RK8603` on `I2C0`), and `CPUL` + `DSU` (`cpu 4`, `408..1,800 MHz` via `RK806 DCDC_REG2` on `SPI2` + `SCMI 0x82000010`) every `16 ms` (`sysctl debug.firefly_dvfs`), cutting idle Aqua desktop core dynamic power from `3,042 mW` to `~802 mW` (`43.4 C` SoC, fan `60/255`) while keeping `Mali-G610` locked at `800 MHz` (`rk3588-gpu=0`); splits CoreAudio into dedicated `Firefly RK3588S Audio` (2-ch Default Output) and `Firefly RK3588S Microphone` (1-ch Default Input) for zero-TCC-prompt multi-session desktop playback.

## Repository Layout

| Directory | Description |
| --- | --- |
| `uefi-firefly/` | Firefly `edk2-rk3588` platform, ARM64 Image launcher, DarwinBoot Sequoia/entropy/PAuth patches, and local `Vop2Dxe` override |
| `UniXNU-firefly/` | Firefly board definitions, `firefly.dts`, Sequoia kernel driver packages (`Rk3588Display`, `Rk3588VopDirect`, `Rk3588Hid`, `Rk3588Emmc`, `Rk3588UsbAdb`, `Rk3588Gmac1`, `Rk3588Audio`, `Rk3588Sensors`, `Rk3588Dvfs`, `Mali`), and Sequoia root ADT injector |
| `tools/` | UART2 (1.5 Mbps) board-control/staging scripts and QARMA5/PRF software PAuth implementation (`tools/pauth/`) |
| `patches/` | Host toolchain compatibility patches |
| `.agent/` | Agent handover docs covering architecture, operational workflows, safety rules, and progress/TODOs |
| `UNIXNU-PORT.md` | Historical porting design and reference overview |

See [`.agent/README.md`](.agent/README.md) and [`.agent/progress-and-todos.md`](.agent/progress-and-todos.md) for full architecture, build/flash workflows, and verified probe telemetry.

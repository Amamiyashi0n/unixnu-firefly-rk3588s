# UniXNU Firefly ROC-RK3588S-PC (macOS Sequoia 15.8.3 Port)

Bare-metal **macOS Sequoia 15.8.3 (24H241)** porting workspace for the **Firefly ROC-RK3588S-PC V12** (RK3588S, 8 GiB LPDDR4x, 64 GiB eMMC, no SPI NOR).

## Current Milestone (2026-12-03, Probe 186)

- **Fast Soft-PAuth, Cortex-A76 Scheduling & Full Aqua Desktop Session:** Boots macOS Sequoia 15.8.3 (24H241) on Firefly ROC-RK3588S-PC V12 (`xnu-11417.140.69`, 16 KiB ARM64e, `4064 MiB` high RAM) to `WindowServer READY` in **`77.7–81.1 s`** (`4.4x` faster than Probe 176's `346.2 s`) and logs into the full UID 501 Aqua desktop (`Finder`, `Dock`, `ControlCenter`, `Spotlight`, `WindowServer` `< 2.1%` steady-state CPU) using a 2,048-opcode `UDF #0xe800..0xefff` palette + 9-instruction PRF + zero-full-frame EL1/EL0 assembly fast paths (`_pmap_valid_address` + `_phystokv` kernel linear-map EL0 instruction fetch, **0 panics** under VM page aging) and `sched-slowcpus=240` (`rk3588-slow-cores.patch`) prioritizing the 4x Cortex-A76 big cores.
- **Mali-G610 800 MHz Metal-on-PanVK & Lossless CSF Queue Backpressure:** Runs Mali-G610 at `800 MHz` (`NPLL`, `mali-pool=256`, decoupled `gPoolLock` + `48 MiB` Write-Combined BO recycle cache, `24 MiB` `WindowServer` / `8 MiB` app tiler heaps, `kIOReturnNotReady` lossless submit backpressure on `128 KiB` 1,024-job rings, `64 KiB` Read/Write `GPU VA 0x0` null-buffer scratch guard, `gpuHardRecover()` live MCU self-healing, ARC-safe `NativeMaliMetalPlugin` lifetime ordering, and shared `m2v-shared`/`panvk` shader caches), sustaining **`286,950+` desktop GPU submits (`3.76 us`/submit, max `5 ms`) with `0` MMU faults, `0` stalls, and `0` `WindowServer` crashes**.
- **VOP2 Zero-Copy Dual-Plane Scanout & 60 Hz Hardware Cursor:** Full-screen 1920x1080@60Hz HDMI0 output with zero-copy 40-bit PA `rockchip,iommu-v2` direct scanout on `Esmart2` (`layer0`) and premultiplied alpha hardware cursor overlay on `Esmart3` (`layer1`, distinct AXI1 `ARID` `0x0000b0a0` / `0x0000d0c0`, `vp2int=0x0`), paired with arbitrary-position `TAILQ` out-of-order cursor swap retirement in `OriginalLegacyFramebufferABI.h`.
- **Peripherals (USB Hub HID, Type-C ADB, Zero-Copy eMMC, Gigabit Ethernet):** Physical USB mouse/keyboard login & 60 Hz desktop cursor via `Rk3588Hid` (OHCI0/1 + USB 2.0 Hub downstream enumeration + `/dev/firefly_hid`), native Type-C `adb shell` / `adb push` (`Rk3588UsbAdb`), `275 MiB/s` zero-copy Scatter-Gather ADMA2 eMMC (`Rk3588Emmc`), and native RTL8211F-VD `en0` Gigabit Ethernet (`Rk3588Gmac1`).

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

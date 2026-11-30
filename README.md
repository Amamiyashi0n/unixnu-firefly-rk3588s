# UniXNU Firefly ROC-RK3588S-PC (macOS Sequoia 15.8.3 Port)

Bare-metal **macOS Sequoia 15.8.3 (24H241)** porting workspace for the **Firefly ROC-RK3588S-PC V12** (RK3588S, 8 GiB LPDDR4x, 64 GiB eMMC, no SPI NOR).

## Current Milestone (2026-11-30)

- **Boot & Userspace:** Boots macOS Sequoia 15.8.3 (24H241) on Firefly ROC-RK3588S-PC V12 using a source-built 16 KiB ARM64e XNU (`xnu-11417.140.69`), QARMA5 software PAuth (`tools/pauth/`), sealed APFS ROSV root authentication (`UniXNU-firefly/scripts/inject-sequoia-root-adt.py`), `/sbin/launchd`, and Mali-G610 Metal-on-PanVK (`WindowServer`, `loginwindow`, `SecurityAgent`, `VTDecoderXPCService` all `READY`).
- **HDMI0 Display:** Full-screen 1920x1080@60Hz HDMI0 output verified from DarwinBoot through the macOS Sequoia login screen via `uefi-firefly` (`VOP_OUTPUT_IF_HDMI0` only + local `Vop2Dxe` CRU soft-reset and unconditional `DCLK_VOP2` mux switch).

## Repository Layout

| Directory | Description |
| --- | --- |
| `uefi-firefly/` | Firefly `edk2-rk3588` platform, ARM64 Image launcher, DarwinBoot Sequoia/entropy/PAuth patches, and local `Vop2Dxe` override |
| `UniXNU-firefly/` | Firefly board definitions, `firefly.dts`, `NativeEmmc`, Sequoia root ADT injector, and porting records |
| `tools/` | UART2 (1.5 Mbps) board-control/staging scripts and QARMA5 software PAuth implementation (`tools/pauth/`) |
| `patches/` | Host toolchain compatibility patches |
| `.agent/` | Agent handover docs covering architecture, operational workflows, safety rules, and progress/TODOs |
| `UNIXNU-PORT.md` | Historical porting design and reference overview |

See [`.agent/README.md`](.agent/README.md) for full architecture, build/flash workflows, and next steps.

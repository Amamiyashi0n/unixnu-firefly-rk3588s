# RK3588 Firefly macOS Sequoia Port — Agent Handover Index

This `.agent/` directory documents the current architecture, workflows, verified milestones, and open tasks for porting **macOS Sequoia 15.8.3 (24H241)** onto the **Firefly ROC-RK3588S-PC V12** (RK3588S, 8 GiB LPDDR4x, 64 GiB eMMC, no SPI NOR).

## Document Map

| File | Scope |
| --- | --- |
| `.agent/README.md` | High-level workspace map and current status |
| `.agent/architecture.md` | Boot chain, UEFI/VOP2 display bring-up, soft-PAuth, XNU fileset, storage, and Metal/PanVK stack |
| `.agent/workflows.md` | Build commands, safe Linux flashing (protecting `mmcblk0p7`), U-Boot handoff, and diagnostics |
| `.agent/progress-and-todos.md` | Verified milestones through 2026-11-30 and prioritized next steps |
| `uefi-firefly/.agent/README.md` | UEFI platform repo rules, DarwinBoot patches, and HDMI0/VOP2 fix details |
| `UniXNU-firefly/.agent/README.md` | Board repo boundaries, Sequoia ADT/eMMC integration, and dual-track profile notes |

## Workspace Layout

| Path | Role | VCS |
| --- | --- | --- |
| `uefi-firefly/` | Firefly edk2-rk3588 platform, ARM64 Image launcher, DarwinBoot patches, and local `Vop2Dxe` override | Git (`master`) |
| `UniXNU-firefly/` | Firefly board definitions, `firefly.dts`, `NativeEmmc`, `inject-sequoia-root-adt.py`, and porting records | Git (`master`) |
| `build/sequoia-xnu/` | Independent `xnu-11417.140.69` 16 KiB ARM64e build tree, fileset prelink, and probe packager (`sequoia-probe-141.img`) | Untracked build workspace |
| `build/sequoia-metal/` | Userspace Metal-on-Mali stack: Mesa PanVK + `metal2vulkan` + `NativeMaliMetal.gpuaddon` | Untracked build workspace |
| `tools/` | UART2 (1.5 Mbps) staging/boot scripts and QARMA5 software PAuth decoder/rewriter (`tools/pauth/`) | Untracked host tooling |
| `inputs/` | Manifest-verified Apple Sequoia 15.8.3 (24H241) and 15.6.1 reference inputs (never commit) | Untracked |
| `refs/` | Read-only upstream/reference checkouts (`edk2-rk3588`, `xnu-macos15`, `UniXNU*`, `Mali*`) | Nested Git checkouts |
| `inventory/` | Hardware inventory (`board-inventory.md`), live DTB/DTS, and serial capture logs | Untracked logs |

## Current Milestone (2026-11-30)

- **Boot & Userspace:** macOS Sequoia 15.8.3 (24H241) boots on Firefly ROC-RK3588S-PC V12 via Probe 141 (`Darwin Kernel Version 24.6.0`, 16 KiB ARM64e + QARMA5 soft-PAuth) with sealed APFS ROSV root mount, `/sbin/launchd`, `WindowServer`, `loginwindow`, `SecurityAgent`, and `VTDecoderXPCService` all reaching `READY` on Mali-G610 (`NativeBridgeMetalDevice` / PanVK).
- **HDMI Display:** Fixed full-screen 1920x1080@60Hz HDMI0 output in `uefi-firefly` by removing conflicting `VOP_OUTPUT_IF_DP0`, forcing DVI signaling when HPD/EDID is absent, adding VOP2 soft-reset in `Vop2Dxe` to clear U-Boot residue, and unconditionally switching `DCLK_VOP2` to `CLK_HDMIPHY_PIXEL0_O`. Both DarwinBoot and the full macOS Sequoia login screen (`Firefly macOS`) now render cleanly over HDMI0.
- **Verification Log:** `inventory/sequoia-probe-141-hdmi-vopreset-20261130.log`.

# RK3588 Firefly macOS Sequoia Port — Agent Handover Index

This `.agent/` directory documents the current architecture, workflows, verified milestones, and open tasks for porting **macOS Sequoia 15.8.3 (24H241)** onto the **Firefly ROC-RK3588S-PC V12** (RK3588S, 8 GiB LPDDR4x, 64 GiB eMMC, no SPI NOR).

## Document Map

| File | Scope |
| --- | --- |
| `.agent/README.md` | High-level workspace map and current status |
| `.agent/architecture.md` | Boot chain, UEFI/VOP2 display bring-up, soft-PAuth, XNU fileset, storage, and Metal/PanVK stack |
| `.agent/workflows.md` | Build commands, safe Linux flashing (protecting `mmcblk0p7`), U-Boot handoff, and diagnostics |
| `.agent/progress-and-todos.md` | Verified milestones through 2026-12-02 (Probe 175) and prioritized next steps |
| `uefi-firefly/.agent/README.md` | UEFI platform repo rules, DarwinBoot patches, and HDMI0/VOP2 fix details |
| `UniXNU-firefly/.agent/README.md` | Board repo boundaries, Sequoia ADT/eMMC integration, and dual-track profile notes |

## Workspace Layout

| Path | Role | VCS |
| --- | --- | --- |
| `uefi-firefly/` | Firefly edk2-rk3588 platform, ARM64 Image launcher, DarwinBoot patches, and local `Vop2Dxe` override | Git (`master`) |
| `UniXNU-firefly/` | Firefly board definitions, `firefly.dts`, Sequoia kext packages (`Rk3588Display`, `Rk3588VopDirect`, `Rk3588Hid`, `Rk3588Emmc`, `Rk3588UsbAdb`, `Rk3588Gmac1`, `Mali`), and `inject-sequoia-root-adt.py` | Git (`main`) |
| `build/sequoia-xnu/` | Independent `xnu-11417.140.69` 16 KiB ARM64e build tree, fileset prelink, and probe packager (`sequoia-probe-141.img`) | Untracked build workspace |
| `build/sequoia-metal/` | Userspace Metal-on-Mali stack: Mesa PanVK + `metal2vulkan` + `NativeMaliMetal.gpuaddon` | Untracked build workspace |
| `tools/` | UART2 (1.5 Mbps) staging/boot scripts and QARMA5 software PAuth decoder/rewriter (`tools/pauth/`) | Untracked host tooling |
| `inputs/` | Manifest-verified Apple Sequoia 15.8.3 (24H241) and 15.6.1 reference inputs (never commit) | Untracked |
| `refs/` | Read-only upstream/reference checkouts (`edk2-rk3588`, `xnu-macos15`, `UniXNU*`, `Mali*`) | Nested Git checkouts |
| `inventory/` | Hardware inventory (`board-inventory.md`), live DTB/DTS, and serial capture logs | Untracked logs |

## Current Milestone (2026-12-02, Probe 175)

- **Boot, 4064 MiB Memory & Storage:** macOS Sequoia 15.8.3 (24H241) runs on Firefly ROC-RK3588S-PC V12 (`Darwin Kernel Version 24.6.0`, 16 KiB ARM64e + QARMA5 soft-PAuth, `cpumask=31`) with `4064 MiB` RAM (`0` memory compressions), `< 4 GiB` static write-combining DMA pool (`0x30000000–0x30400000`), `273 MiB/s` zero-copy Scatter-Gather ADMA2 eMMC (`28.2 MB/s` sealed APFS `dyld_shared_cache` reads), and Mali-G610 750 MHz Metal-on-PanVK (`mali-pool=512`, CSF GPU fence sync).
- **VOP2 Zero-Copy Dual-Plane Scanout & Hardware Cursor:** `Rk3588VopDirect` + `Rk3588Display` drive 1920x1080@60Hz HDMI0 zero-copy desktop flips on `Esmart2` (`layer0`) and premultiplied alpha hardware cursor overlay on `Esmart3` (`layer1`, distinct AXI1 `ARID` `0x0000b0a0` / `0x0000d0c0`, `vp2int=0x0`), with binary-verified `IOMobileFramebufferLegacy` `TAILQ` arbitrary-position swap retirement (`OriginalLegacyFramebufferABI.h`) delivering zero-backlog 60 Hz physical USB mouse responsiveness via `Rk3588Hid`.
- **Verification Log:** `inventory/sequoia-probe-175-hw-cursor-tailq-smooth-20261202.log`.

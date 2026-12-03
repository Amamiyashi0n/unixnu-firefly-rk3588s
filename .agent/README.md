# RK3588 Firefly macOS Sequoia Port — Agent Handover Index

This `.agent/` directory documents the current architecture, workflows, verified milestones, and open tasks for porting **macOS Sequoia 15.8.3 (24H241)** onto the **Firefly ROC-RK3588S-PC V12** (RK3588S, 8 GiB LPDDR4x, 64 GiB eMMC, no SPI NOR).

## Document Map

| File | Scope |
| --- | --- |
| `.agent/README.md` | High-level workspace map and current status |
| `.agent/architecture.md` | Boot chain, UEFI/VOP2 display bring-up, soft-PAuth, XNU fileset, storage, and Metal/PanVK stack |
| `.agent/workflows.md` | Build commands, safe Linux flashing (protecting `mmcblk0p7`), U-Boot handoff, and diagnostics |
| `.agent/progress-and-todos.md` | Verified milestones through 2026-12-03 (Probe 186) and prioritized next steps |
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

## Current Milestone (2026-12-03, Probe 186)

- **Fast Soft-PAuth & Cortex-A76 Scheduling (`tools/pauth/` + `rk3588-slow-cores.patch`):** 2,048-opcode `UDF #0xe800..0xefff` palette, 9-instruction keyed PRF (`FIREFLY_XNU_SOFT_FAST`), 64B EL1 assembly fast paths (94.7% of kernel PAC sites), `_pmap_valid_address` + `_phystokv` kernel linear-map EL0 vector (immune to `PTE.AF=0` page-aging faults on `SP1`), and `sched-slowcpus=240` big.LITTLE scheduling cut cold boot to `WindowServer READY` from `346.2 s` to `77.7–81.1 s` (`4.4x` faster) and login-screen `WindowServer` CPU from `97.1%` to `0.7%` (`138.7x` lower).
- **Full Aqua Desktop Mali-G610 800 MHz Stack (`Mali.cpp` + `NativeMaliMetalPlugin.mm`):** `800 MHz` `NPLL`, decoupled `gPoolLock` + `48 MiB` WC BO recycle pool, `mali-pool=256` (`99/128` steady-state granules on desktop), `kIOReturnNotReady` lossless ring-full backpressure (`1,024`-job `128 KiB` rings), `64 KiB` R/W `GPU VA 0x0` null-buffer guard, `gpuHardRecover()` live MCU soft-reset recovery, `24 MiB`/`8 MiB` tiler heaps, scoped `NativeSandboxGrantProcess` desktop allowlist (preventing widget 64 MiB DYLD shared-cache unnesting), ARC-safe `[kept addObject:self]` ordering, and `-no_corpses corpse_for_fatal_memkill=0 disable_exc_resource=1`.
- **Verification Logs:** `inventory/sequoia-probe-175-hw-cursor-tailq-smooth-20261202.log`, `inventory/sequoia-probe-180-aqua-desktop-zero-fault-20261202.log`, `inventory/sequoia-probe-186-aqua-desktop-smooth-20261202.log`.

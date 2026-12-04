# RK3588 Firefly macOS Sequoia Port — Agent Handover Index

This `.agent/` directory documents the current architecture, workflows, verified milestones, and open tasks for porting **macOS Sequoia 15.8.3 (24H241)** onto the **Firefly ROC-RK3588S-PC V12** (RK3588S, 8 GiB LPDDR4x with `4064 MiB` high RAM bank, 64 GiB eMMC, no SPI NOR).

## Document Map

| File | Scope |
| --- | --- |
| `.agent/README.md` | High-level workspace map and current hardware-verified milestone |
| `.agent/architecture.md` | Boot chain, UEFI/VOP2 display bring-up, Soft-PAuth, XNU fileset, storage, and Mali-G610 Vulkan 1.4 / Metal stack |
| `.agent/workflows.md` | Build commands, non-sparse Safe Linux flashing (protecting `mmcblk0p7`), UART2/WDT recovery, and desktop diagnostics |
| `.agent/progress-and-todos.md` | Verified milestones through 2026-12-04 (Probe 199) and prioritized next steps |
| `uefi-firefly/.agent/README.md` | UEFI platform repo rules, DarwinBoot patches, and HDMI0/VOP2 fix details |
| `UniXNU-firefly/.agent/README.md` | Board repo boundaries, Sequoia ADT/eMMC integration, and kernel driver status |

## Workspace Layout

| Path | Role | VCS |
| --- | --- | --- |
| `uefi-firefly/` | Firefly edk2-rk3588 platform, ARM64 Image launcher, DarwinBoot patches, and local `Vop2Dxe` override | Git |
| `UniXNU-firefly/` | Firefly board definitions, `firefly.dts`, Sequoia kext packages (`Rk3588Display`, `Rk3588VopDirect`, `Rk3588Hid`, `Rk3588Emmc`, `Rk3588UsbAdb`, `Rk3588Gmac1`, `Rk3588Audio`, `Rk3588Sensors`, `Rk3588Dvfs`, `Rk3588Trng`, `Rk3588UsbHost`, `Mali`), and `inject-sequoia-root-adt.py` | Git |
| `build/sequoia-xnu/` | Independent `xnu-11417.140.69` 16 KiB ARM64e build tree, fileset prelink, and probe packager (`sequoia-probe-199.img`) | Untracked build workspace |
| `build/sequoia-metal/` | Userspace Metal-over-Vulkan stack: Mesa PanVK (`1.4.354`) + `metal2vulkan` + `NativeMaliMetal.gpuaddon` | Untracked build workspace |
| `tools/` | UART2 (1.5 Mbps) staging/boot scripts and QARMA5/PRF software PAuth implementation (`tools/pauth/`) | Tracked (`tools/`) |
| `inputs/` | Manifest-verified Apple Sequoia 15.8.3 (24H241) and 15.6.1 reference inputs (never commit) | Untracked |
| `refs/` | Read-only upstream/reference checkouts (`edk2-rk3588`, `xnu-macos15`, `UniXNU*`, `Mali*`) | Untracked nested checkouts |
| `inventory/` | Hardware inventory (`board-inventory.md`), live DTB/DTS, and verified probe telemetry logs | Untracked logs |

## Current Milestone (2026-12-04, Probe 199)

- **EL0 `LDRAA`/`LDRAB` + `DIT` Soft-PAuth Fast Path, Cortex-A76 Scheduling & Clean SMP Bring-up (`tools/pauth/xnu-soft-vectors.S`, `armcpu-smp-step-guard.patch`):** 2,048-opcode `UDF #0xe800..0xefff` palette, 9-instruction keyed PRF (`FIREFLY_XNU_SOFT_FAST`), 64B EL1 assembly fast paths (94.7% of kernel PAC sites), and `ptov_table`-safe EL0 `AT S1E0R` + `_pmap_valid_address` / `_phystokv` assembly fast paths for `retaa`/`retab`, `braa`/`blraa`, `pacia`/`autda`/`xpaci`, `ldraa`/`ldrab` (`112 B` caller-saved sub-frame safe across RK3588S's `0xf0000000..0xffffffff` MMIO hole), and ARMv8.4 `DIT`/`UAO`/`TCO`/`SSBS`/`SB`. Boots autonomously to macOS 15.8.3 ADB online in **`74.1 s`** (`0` `armcpu: smp bring-up failed` warnings, 4x Cortex-A76 at `2,139–2,154 MHz` + A55 active), eliminates `WallpaperVideoExtension`'s `>60 s` XPC timeout livelock (`0.3%` steady CPU), and delivers **`218 ms`** interactive shell latency on the unlocked Aqua desktop.
- **Full Mali-G610 800 MHz Hardware Vulkan 1.4.354 (`PanVK`) & Zero-Copy `'420v'` Video (`Mali.cpp`, `NativeMaliMetalPlugin.mm`, `metal2vulkan`):** Per-`Group` CSF hardware `CSG_STATE_SUSPEND (2)` / `CSG_STATE_RESUME (3)` (`0x04400000 + idx * 0x40000` in MCU `AS0`, `csg-sr` `0` failures, `suspended = false` reset across `gpuHardRecover` `softReset()`), distinct CSG slot priorities (`WindowServer` `8..15`, clients `0..7`), `mali-pool=320` (`160 x 2 MiB`), `>=2`-chunk tiler heaps (`20 MiB` `WindowServer`, `8 MiB` active GPU/video, `4 MiB` light UI, `0` `CS_TILER_OOM`), `0 ms` `sandbox_check` preflight skip for tightly-sandboxed background helpers (`0` `Sandbox: ... m2v` denials vs `4,572 ms` stall), `64 MiB` 4K `CVPixelBufferPool` media import cache, and 1-queue-per-client PanVK init (`1,078x` fewer boot submits).
- **Live Unlocked UID 501 Aqua Desktop Concurrent Benchmark (`mali-vk-bench`, `BENCH_EXIT=0`):** Vulkan 1.4.354 compute `224.9 us` (`wrong=0`), 1080p dynamic rendering **`2,617.1 FPS`** (`0.38 ms/frame`), 1080p `'420v'` zero-copy linear (`fmt=500`) **`94.6 FPS`** & `_sRGB` (`fmt=520`) **`87.6 FPS`** (`YC planes 2 conv 0, img 0M`), `WindowServer` `0.0%–1.6%` steady CPU (`83.8–99.7 MiB` RSS), `Finder`/`Dock`/`ControlCenter`/`Spotlight`/`VTDecoderXPCService` `0.0%` steady CPU, and **`0` GPU stalls, `0` recoveries, `0` `fatal 0x49`, `0` MMU faults**.
- **Native CoreAudio HAL, ES8388/I2S0 Audio & TSADC/PWM11/HYM8563 Sensors (`Rk3588Audio`, `FireflyAudio.driver`, `Rk3588Sensors`):** Auto-probes onboard `ES8388` (`I2C3 @ 0x11`, `GPIO1_PA4` HP amp, `GPIO1_PA6` jack detect) + `I2S0_8CH` (`12.288 MHz` MCLK from `GPLL`, 16 KiB-aligned shared rings) and unpacks `FireflyAudio.driver` into `/Library/Audio/Plug-Ins/HAL/` (`48 kHz` Default Input/Output in `system_profiler SPAudioDataType`, `firefly-audio-bench` `ALL_FIREFLY_COREAUDIO_CHECKS_PASSED` with `101,376` frames & `0` underruns/overruns, optional `HDMI0` `I2S5_8CH` via `firefly-hdmi-audio=1`). `Rk3588Sensors` polls all 7 `TSADC` thermal zones (`sysctl debug.firefly_sensors`), drives the `20 kHz` `PWM11` cooling fan curve (`GPIO3_PD5`, `60..255` duty), and seeds XNU wall-clock calendar at boot (`clock_set_calendar_microtime`) from the battery-backed `HYM8563` RTC (`I2C2 @ 0x51`).
- **3-Cluster CPU + DSU DVFS & Unlocked-Desktop Dual-Device CoreAudio (Probe 198):** `Rk3588Dvfs` scales `CPUB01`/`CPUB23` (`408..2,400 MHz`, `675..1,000 mV`) and `CPUL`+`DSU` (`408..1,800 MHz`) via `SCMI` + `RK806` + `RK8602/RK8603` (`sysctl debug.firefly_dvfs`, `802 mW` settled Aqua idle at `43.4 C`), and `FireflyAudio.driver` exposes separate `Firefly RK3588S Audio` + `Firefly RK3588S Microphone` devices verified across consecutive `firefly-audio-bench` cycles (`152,576` frames, `0` underruns) and `afplay` (`RC=0`) on the unlocked `UID 501` Aqua desktop.
- **Hardware TRNGv1, 24/7 Always-On Desktop PM Guard, USB 3.0 xHCI + EHCI0 Host & Instant PSCI Reset (Probe 199):** `Rk3588Trng` drives `TRNGv1 @ 0xfe378000` (`ver=0x46bc`, 20k-bit FIPS 140-2 self-test, `write_random()` Fortuna reseeding, `/dev/hwrandom` `7.958 bits/byte`, `sysctl debug.firefly_trng`) and registers `IOPMrootDomain` `Firefly RK3588S Always-On` (`pmset -g assertions` `0x43=CPU,DSPLY`); `Rk3588UsbHost` brings up `ComboPhy2 @ 0xfee20000` + `DWC3 xHCI 1.10 @ 0xfcd00000` (`snpsid=0x5533300a`, `csz=64`, `ports=2`, `noop_dma_ok=2/2` in `< 4 GiB` DMA @ `0x30400000`) + Companion-Safe `EHCI0 @ 0xfc800000` + `BOT` SCSI `/dev/usb_disk0` (`sysctl debug.firefly_usb`); `rk3588-psci-restart.patch` delivers `< 0.35 s` instant ARM PSCI `SYSTEM_RESET` (`0x84000009`) via `/sbin/reboot -n -q` while `mali-vk-bench` reaches **`2,758.6 FPS`** on the unlocked `UID 501` Aqua desktop.

# UniXNU-firefly — Agent Notes

## Scope
Board integration repository for **Firefly ROC-RK3588S-PC V12** targeting **macOS Sequoia 15.8.3 (24H241)**.

## Important Context
- `board.toml` retains the historical `ipados-17.7.11-21H461` profile for vendored driver builds (`Rk3588Emmc`, `Mali`).
- The active macOS Sequoia 15.8.3 kernel build (`xnu-11417.140.69`, 16 KiB ARM64e + Palette/PRF Soft-PAuth) lives in `../build/sequoia-xnu/`, and the userspace Metal-over-Vulkan / PanVK stack lives in `../build/sequoia-metal/` (with patches archived under `package/Mali/patches/` and `patches/xnu/`).
- `scripts/inject-sequoia-root-adt.py` verifies the 229-byte `xsys` IM4P against the sealed OS snapshot name and injects `/chosen/root-snapshot-name` plus the 208-byte credential into `/chosen/secure-boot-hashes/system-volume-auth-blob`.

## Current Hardware Status (2026-12-04, Probe 201)
- **Full Unlocked UID 501 Aqua Desktop & Hardware Vulkan 1.4.354:** Boots autonomously via `/boot/extlinux/extlinux.conf` to macOS 15.8.3 ADB online in **`74.1 s`** (`0` `armcpu` SMP warnings, 4x Cortex-A76 at `2,139–2,154 MHz` + A55 active) and logs into the full Aqua desktop (`Finder`, `Dock`, `ControlCenter`, `Spotlight`, `NotificationCenter`, `WallpaperVideoExtension` `0.3%` steady CPU, `WindowServer` `0.0%–1.6%` steady CPU, `218 ms` `adb shell` ping).
- **Mali-G610 800 MHz (`package/Mali/`):** Hardware CSF `CSG_STATE_SUSPEND` / `CSG_STATE_RESUME` (`csg-sr` `0` failures), `320 MiB` (`160 x 2 MiB`) aligned buffer pool, `>=2`-chunk tiler heaps (`0` `CS_TILER_OOM`), `0 ms` `sandbox_check` preflight, native PanVK Vulkan `1.4.354` (`224.9 us` compute, `2,617.1 FPS` 1080p dynamic rendering), and zero-copy `'420v'` linear (`94.6 FPS`) & `_sRGB` (`87.6 FPS`) video (`0` GPU stalls, `0` `fatal 0x49`, `0` MMU faults).
- **VOP2 Dual-Plane Scanout & Peripherals:** 1920x1080@60Hz zero-copy `Esmart2` scanout + `Esmart3` hardware cursor (`package/Rk3588VopDirect/`, `package/Rk3588Display/`), `273 MiB/s` zero-copy ADMA2 eMMC + WDT hold (`package/Rk3588Emmc/`), Type-C USB 2.0 ADB (`package/Rk3588UsbAdb/`), `en0` Gigabit Ethernet (`package/Rk3588Gmac1/`), OHCI0/1 + USB 2.0 Hub physical mouse/keyboard HID (`package/Rk3588Hid/`), dual-device CoreAudio HAL + ES8388/I2S0 audio (`package/Rk3588Audio/`), 7-ch TSADC + PWM11 fan + HYM8563 boot RTC (`package/Rk3588Sensors/`), 3-cluster CPU + DSU SCMI/PMIC DVFS (`package/Rk3588Dvfs/`), hardware `TRNGv1` + `IOPMrootDomain` Always-On desktop guard (`package/Rk3588Trng/`), USB 3.0 `xHCI 1.10` + Companion-Safe `EHCI0` + `BOT` SCSI storage (`package/Rk3588UsbHost/`), 3-core 6 TOPS RKNPU accelerator + `/dev/rknpu` (`package/Rk3588Npu/`, `boot_pass=0x7`, `0` mismatches) + 8-ch `SARADCv2` & status LEDs (`package/Rk3588Sensors/`), dual-core `RGA3` 2D raster/blit/CSC accelerator + `/dev/rkrga` (`package/Rk3588Rga/`, `boot_pass=0x3`, `14.84–15.25 GB/s` 2-core parallel) + non-secure `OTPC` silicon telemetry (`package/Rk3588Sensors/`), and instant ARM PSCI `SYSTEM_RESET` (`patches/xnu/rk3588-psci-restart.patch`).

## Pending Integration
- Unify the standalone `../build/sequoia-xnu/` + `../build/sequoia-metal/` macOS 15.8.3 build pipeline into `board.toml` and update `porting.toml` evidence entries.
- Extend USB host support to EHCI/XHCI and evaluate USB/SDIO wireless peripherals.

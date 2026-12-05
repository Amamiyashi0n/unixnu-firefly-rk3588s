# Architecture Overview

## 1. Boot Chain (No SPI NOR)

```
BootROM -> eMMC idblock (SPL v1.13 / BL31 v1.44 / OP-TEE v1.15 / DDR v1.15)
        -> Stock U-Boot (autonomous extlinux.conf on eMMC p3 /boot, 238 MiB ext4)
        -> ARM64 Image launcher (/boot/uefi-sequoia-fileset.img) + non-sparse /boot/sequoia-probe.img (520 ms load)
        -> edk2-rk3588 + UniXNUFirefly (EL2 -> EL1 drop, TRNGv1 boot-seed, UniXNURamDiskDxe)
        -> DarwinBoot (patched for macOS 15 ARM64e filesets + PAuth handoff)
        -> XNU 16 KiB ARM64e (xnu-11417.140.69 + 24H241 kexts + Palette/PRF Soft-PAuth)
        -> Sealed APFS ROSV (eMMC p7 SHNGROOT) -> /sbin/launchd -> WindowServer -> UID 501 Aqua Desktop
```

## 2. Key Technical Solutions

### Software Pointer Authentication (Soft-PAuth) & big.LITTLE Scheduling
- RK3588S Cortex-A76/A55 cores lack hardware `FEAT_PAuth` (`ID_AA64ISAR1_EL1` APA/API/GPA/GPI = 0).
- `tools/pauth/` provides a 2-pass frequency-sorted 2,048-entry opcode palette (`UDF #0xe800..0xefff` -> `_firefly_pac_palette`), 9-instruction keyed PRF (`pauth_fast_pac` under `FIREFLY_XNU_SOFT_FAST` with QARMA5 fallback), and 64-byte zero-full-frame EL1 assembly fast paths for the top 11 kernel opcodes (94.7% of sites).
- `_firefly_soft_pauth_el0_vector` (`tools/pauth/xnu-soft-vectors.S`) accelerates EL0 `retaa`/`retab`, `braa`/`blraa`, `pacia`/`autda`/`xpaci`, `ldraa`/`ldrab` (using a `112 B` caller-saved sub-frame + `AT S1E0R` + `_pmap_valid_address` / `_phystokv` multi-bank `ptov_table` translation across RK3588S's `0xf0000000..0xffffffff` MMIO hole so reads never fault on `SP1` `PTE.AF=0` or discontiguous high RAM `0x100004000..0x1fe004000`), and ARMv8.4/v8.5 `DIT`/`UAO`/`TCO`/`SSBS`/`SB`/`SSBB`/`PSSBB` instructions.
- `UniXNU-firefly/patches/xnu/rk3588-slow-cores.patch` (`sched-slowcpus=240`) steers interactive threads onto the 4x Cortex-A76 big cores (`cpu 0..3`, `2.14–2.23 GHz`), and `UniXNU-firefly/patches/xnu/armcpu-smp-step-guard.patch` guards `ArmCpu::startThread` (`armcpu_smp_step[id] < 7`) to avoid overwriting secondary cores already brought online by `ml_processor_register`.
- UEFI (`UniXNUFirefly/Entropy/`) seeds `/chosen/random-seed` from the RK3588 TRNGv1 and populates early PAuth handoff keys (`firefly-early-pauth=1`).

### Storage & Watchdog (`NativeEmmc`)
- `UniXNU-firefly/package/Rk3588Emmc/` (`NativeEmmc.cpp`, `EmmcHost.h`) drives the DesignWare MSHC eMMC controller (`mmc@fe2e0000`) with 512 KiB zero-copy Scatter-Gather ADMA2 (`273 MiB/s` kernel DMA) and automatic `< 4 GiB` static DMA descriptor fallback (`0x30000000`) when system RAM resides at `0x100004000` (`4064 MiB`).
- eMMC partition 7 (`mmcblk0p7`, LBA `21864448..122159039`) holds the 46 GB `SHNGROOT` image containing the sealed Sequoia OS APFS container and reconstructed `SystemOS` cryptex.
- `UniXNU-firefly/scripts/inject-sequoia-root-adt.py` injects `/chosen/root-snapshot-name` and the 208-byte `xsys` credential under `/chosen/secure-boot-hashes/system-volume-auth-blob`.
- **Watchdog safety net:** `UniXNUBootWdtDxe` arms RK3588 DesignWare WDT0 (`0xFEAF0000`, ~89.5 s timeout). XNU feeds it via `wdt-kick=1800` (30-minute grace window, then held indefinitely while `firefly_usb_adb_is_alive()` is true; clamping USB `2207:0006` to `bConfigurationValue=0` after grace trips a clean hardware reset in ~97 s).

### Display Pipeline (UEFI VOP2/HDMI0 + XNU `FireflyDisplay`)
- **UEFI (`uefi-firefly`):**
  - `UniXNUFirefly.dsc` enables only `VOP_OUTPUT_IF_HDMI0` at `DISPLAY_MODE_1920_1080_60` (`148.5 MHz`) with `PcdHdmiSignalingMode = 1` (DVI/RGB fallback when HPD/EDID is absent).
  - `Silicon/Rockchip/Drivers/Vop2Dxe/Vop2Dxe.c` (local override via `PACKAGES_PATH`) performs a CRU soft-reset (`SRST_A_VOP`, `SRST_H_VOP`, `SRST_D_VOP0..3`, `SRST_D_VOP2HDMI_BRIDGE0`) and enables VOP clock gates before VOP2 init, then unconditionally switches `DCLK_VOP2` to `DCLK_VOP2_SEL_CLK_HDMIPHY_PIXEL0_O`.
  - Exposes GOP framebuffer at `0xE6EE0000` (`1920x1080`, 32 bpp, row stride `7680` bytes).
- **XNU (`UniXNU-firefly/package/Rk3588Display/` + `UniXNU-firefly/package/Rk3588VopDirect/`):**
  - `Rk3588VopDirect.cpp` programs 40-bit PA `rockchip,iommu-v2` page tables (`0xfdd97e00` / `0xfdd97f00`) for zero-copy `IOSurface` scanout on `VP2` `Esmart2` (`layer0`) and premultiplied BGRA hardware cursor compositing on `Esmart3` (`layer1`, `OVL_LAYER_SEL` layer 7 / mixer 6, distinct AXI1 `ARID` `0x1c04=0x0000b0a0` vs `0x1e04=0x0000d0c0`, `0x1e08=0x2`, `SMART_DLY_NUM=0x17171717`, `vp2int=0x0`).
  - `NativeLegacyDisplay.cpp` + `OriginalLegacyFramebufferABI.h` expose `max_layers = 2`, synchronize against Mali-G610 CSF fences, track swaps via `gFireflyValidated[256]`, and unlink out-of-order prepended cursor swaps (`TAILQ_INSERT_HEAD` on `self + 5744`) from any queue position before `retireSwapLocked()`.

### GPU, Native Vulkan 1.4 & Metal-over-Vulkan Stack (`Mali` + `build/sequoia-metal/`)
- **Kernel Mali-G610 CSF Driver (`UniXNU-firefly/package/Mali/Mali.cpp`):** Runs at `800 MHz` (`NPLL`, `mali=8 mali-pool=320 mali-postflush=1 mali-metal=1 mali-epri=50 mali-aflush=1 mali-ycbcr-filter=device`) with:
  - Per-`Group` hardware `CSG_STATE_SUSPEND (2)` / `CSG_STATE_RESUME (3)` (`ifaceBo`/`suspendBo`/`protmBo` mapped at `0x04400000 + idx * 0x40000` in MCU `AS0`), distinct CSG slot priorities (`WindowServer` `8..15`, clients `0..7`), and full `suspended = false` reset across `gpuHardRecover()` `softReset()`.
  - `320 MiB` (`160 x 2 MiB`) aligned physical buffer pool, decoupled `gPoolLock` + WC BO recycle cache, `>=2`-chunk hardware tiler heaps (`10` chunks / `20 MiB` for `WindowServer`, `4` chunks / `8 MiB` for active GPU/video apps, `2` chunks / `4 MiB` for light UI, preventing 1-chunk `CS_TILER_OOM`), `kIOReturnNotReady` lossless submit backpressure on `128 KiB` rings, `64 KiB` R/W `GPU VA 0x0` scratch guard, and `maliIsBlockedBgProcess` filtering non-UI background daemons/widgets from exhausting `AS1..AS7`.
- **Userspace Vulkan 1.4 & Metal Bridge (`NativeMaliMetal.gpuaddon` + `patches/`):**
  - Exposes native **Mesa PanVK** Vulkan `1.4.354` (`libvulkan.1.dylib` -> `libvulkan_panfrost.dylib`, verified via `/usr/local/bin/mali-vk-bench`) and bridges Metal via **metal2vulkan** (`NativeBridgeMetalDevice`).
  - Supports zero-copy biplanar `'420v'` YCbCr `IOSurface` sampling (`VkSamplerYcbcrConversion` for both linear `MTLPixelFormatBGRA8Unorm` `500` and `MTLPixelFormatBGRA8Unorm_sRGB` `520` via `VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT` + `VkImageFormatListCreateInfo` without shadow copies or CPU conversion), 1-queue-per-client startup without synthetic probe storms (`1,078x` fewer boot submits), `64 MiB` 4K media `gHeldImports` caching (`bridge-macos-rk3588-4k-pool-sandbox.patch`), and `0 ms` `sandbox_check` preflight skipping in `NativeMaliMetalPlugin.mm`.

### Type-C USB 2.0 Device & Native ADB (`UniXNU-firefly/package/Rk3588UsbAdb/`)
- **Kernel Driver (`Rk3588Dwc3Adb.cpp`):** Drives `usbdrd_dwc3_0` (`0xfc000000`) in USB 2.0 High-Speed Device mode (disables `GPIO1_PB1` 5V VBUS output, forces USB2-only via `USB_GRF + 0x01c = 0xffff0188`, sets Device B-Valid in `USB2PHY0_GRF`), exposes `VID 0x2207 / PID 0x0006` ADB interface (`0xFF/0x42/0x01`), and registers `/dev/firefly_adb` (`cdevsw_add` + `devfs_make_node`) with full `DCTL.CSFTRST` soft-reconnect on open.
- **Userspace Daemon (`firefly-adbd.c`):** Native ARM64 macOS binary (`-target arm64-apple-macos15.0 -Wl,-adhoc_codesign`, cdhash registered in `cdhashes.json` / TrustCache) auto-written to `/private/etc/firefly-adbd` and launched by `/private/etc/rc.server`, providing `adb shell`, `adb push`, `adb pull`, and `adb reboot`.

### Gigabit Ethernet (`UniXNU-firefly/package/Rk3588Gmac1/`)
- **Kernel Driver (`Rk3588Gmac1.cpp`):** Drives RK3588S GMAC1 (`0xfe1c0000`, DWC EQoS 4.20a) with 32-slot TX/RX DMA rings (< 4 GiB contiguous DMA), polls Realtek RTL8211F-VD PHY (`0x001c:0xc878` @ addr 1), switches `PHP_GRF_CLK_CON1` (`0xfd5b0070`) for 10/100/1000M RGMII clocks, and attaches BSD `en0` via `ifnet_allocate_extended` + `bpf_attach`.

### USB Host & HID Input (`UniXNU-firefly/package/Rk3588Hid/`)
- **Kernel Driver (`FireflyHid.cpp`):** Subclasses `IOHIDDevice` (`com.apple.iokit.IOHIDFamily`, 334-slot vtable, `sizeof=0xd0`) via late-init + `hid-vtable-divs.json` PAC patching, exposes Keyboard + Relative Mouse HID reports, registers `/dev/firefly_hid` for ADB/userspace injection, and polls RK3588S OHCI0/1 (`0xfc840000` / `0xfc8c0000`, `< 4 GiB` DMA pool `0x30200000`/`0x30210000`) across both root ports and downstream USB 2.0 Hub ports (`DataToggleMismatch` `cc == 3` auto-recovery, 8-bit/12-bit mouse decoder, continuous `HIDIdleTime` reset).

### Native Audio & Thermal/Fan/RTC Subsystem
- **Native CoreAudio HAL, ES8388/I2S0 Audio & TSADC/PWM11/HYM8563 Sensors (`Rk3588Audio`, `FireflyAudio.driver`, `Rk3588Sensors`):** Auto-probes onboard `ES8388` (`I2C3 @ 0x11`, `GPIO1_PA4` HP amp, `GPIO1_PA6` jack detect) + `I2S0_8CH` (`12.288 MHz` MCLK from `GPLL`, 16 KiB-aligned shared rings) and unpacks dual-device `FireflyAudio.driver` into `/Library/Audio/Plug-Ins/HAL/` (`Firefly RK3588S Audio` 2-ch Default Output + `Firefly RK3588S Microphone` 1-ch Default Input at `48 kHz` in `system_profiler SPAudioDataType`, decoupling output playback from microphone TCC; verified across consecutive `firefly-audio-bench` cycles with `152,576` frames & `0` underruns/overruns plus `afplay` `RC=0` under `UID 501` Aqua desktop, optional `HDMI0` `I2S5_8CH` via `firefly-hdmi-audio=1`). `Rk3588Sensors` polls all 7 `TSADC` thermal zones (`sysctl debug.firefly_sensors`), drives the `20 kHz` `PWM11` cooling fan curve (`GPIO3_PD5`, `60..255` duty), and seeds XNU wall-clock calendar at boot (`clock_set_calendar_microtime`) from the battery-backed `HYM8563` RTC (`I2C2 @ 0x51`).

### 3-Cluster CPU + DSU DVFS Subsystem (`UniXNU-firefly/package/Rk3588Dvfs/`)
- **SCMI + Dual-Bus PMIC Scaling:** Communicates with TF-A `SCMI` clock protocol (`0x82000010`, mailbox `0x0010f000`) and scales `RK806 DCDC_REG2` over `SPI2` (`0xfeb20000`, `vdd_cpu_lit_s0` `550..950 mV` for `CPUL` + `DSU` `408..1,800 MHz`) plus `RK8602` (`0x42`) and `RK8603` (`0x43`) over `I2C0` (`0xfd880000`, `vdd_cpu_big0_s0`/`big1_s0` `550..1,050 mV` for `CPUB01`/`CPUB23` `408..2,400 MHz`), raising voltage before frequency step-up and lowering voltage after frequency step-down.
- **16 ms Recount Governor & Thermal Guard:** Samples per-CPU XNU recount idle time (`rk3588_cpu_idle_mach`, `rk3588-dvfs=6`), applies `TSADC` thermal throttling above `85 C`, exports live metrics via `sysctl debug.firefly_dvfs`, and keeps `Mali-G610` pinned to its verified `800 MHz NPLL` clock via `rk3588-gpu=0`.

### Hardware TRNGv1, Always-On Desktop PM Guard & Instant PSCI Reset (`UniXNU-firefly/package/Rk3588Trng/`, `rk3588-psci-restart.patch`)
- **Hardware TRNGv1 & Kernel PRNG Reseeding:** Maps `rng@fe378000` (`rockchip,trngv1`, `VERSION = 0x46bc`), executes startup 20,000-bit FIPS 140-2 (`Monobit`, `Poker`, `Long-Run`) and NIST SP 800-90B continuous repetition health checks, feeds 512-bit hardware entropy batches into XNU's `cckprng` Fortuna pool via `write_random()`, registers `/dev/hwrandom`, and exports `sysctl debug.firefly_trng`.
- **24/7 Unattended Desktop PM Guard & PSCI Reset:** Calls `IOPMrootDomain::publishFeature(kRootDomainSleepNotSupported)` and holds `createPMAssertion` (`Firefly RK3588S Always-On`, `0x43=CPU,DSPLY`) so `powerd` never suspends userland daemons on bare-metal ARM64 without S2R wakeup firmware; `rk3588-psci-restart.patch` hooks `IOPlatformExpert::haltRestart(kPERestartCPU)` to `smc #0` ARM PSCI `SYSTEM_RESET` (`0x84000009`) for `< 0.35 s` instant hardware reboot.

### USB 3.0 SuperSpeed xHCI + Companion-Safe EHCI0 Host & BOT Storage (`UniXNU-firefly/package/Rk3588UsbHost/`)
- **P3-Safe DWC3 + ComboPhy2 Bring-up & `< 4 GiB` xHCI Rings:** Ungates `USB3OTG2`/`PIPEPHY2` CRU clocks, preserves UEFI `UsbHcdDxe`/`XhciDxe` Host-mode handoff (`preCap0 = 0x01100020`, `GSnpsId = 0x5533300a`, `HCCPARAMS1 = 0x0220fe64` -> `AC64=0`, `CSZ=64B`) without asserting `CORESOFTRESET` while `ComboPhy2` is in PIPE3 P3 (`dis_u3_susphy` + `dis_rxdet_inp3_quirk`, with full `SRST_REF_PIPE_PHY2` pulse recovery on cold boot), allocates Operational/Command/Event/Transfer rings in `0x30400000..0x3047ffff`, and validates live DMA via 2x `TRB_CMD_NOOP` completion round-trips (`noop_dma_ok=2`).
- **Companion-Safe EHCI0 & BOT SCSI Storage:** Enables `EHCI0` (`0xfc800000`, `480 Mbps`) with automatic Low/Full-Speed `PORT_OWNER` handoff to `OHCI0` while leaving `EHCI1` (`0xfc880000`) untouched so `OHCI1` (`1a40:0101` Hub + physical HID) stays uninterrupted, enumerates hotplug USB 3.0/2.0 Mass Storage (`0x08/0x06/0x50`) into `/dev/usb_disk0`, and exports `sysctl debug.firefly_usb`.

### 3-Core 6 TOPS RKNPU Accelerator, 8-Channel SARADCv2 & Board LEDs (`UniXNU-firefly/package/Rk3588Npu/`, `Rk3588Sensors/`)
- **PVTPLL-Safe Sequential Power-Domain & Multi-Core `PC_DMA` Engine (`Rk3588Npu.cpp`):** Enables `vdd_npu_s0` (`825 mV` on `I2C2` `RK8602@0x42`), holds `SCMI_CLK_NPU` at `200 MHz` `GPLL` while sequentially bringing up `SYS_PMU` `PD_NPU` (`8`) -> `PD_NPUTOP` (`9`) -> `PD_NPU1` (`10`) -> `PD_NPU2` (`11`) and ungating/deasserting each sub-domain's CRU clocks/resets after `repair`/`idle` handshake completion, then raises `SCMI_CLK_NPU` to `800 MHz`. Maps 4-port `rockchip,iommu-v2` (`0xfdab9000..0xfdada000`) over `< 4 GiB` write-combining DMA (`0x30480000..0x304fffff`, initialized via `volatile uint32_t` word stores to prevent `DC ZVA` alignment faults), programs slave-mode `PC_BASE_ADDRESS=0x1` + `CNA_S_POINTER`/`CORE_S_POINTER = 0xe | (0x10000000 * core)` + `PC_TASK_CON = 0x7001`, and dispatches `16x16 x 32->32` INT8 `CNA -> CORE -> DPU` tasks across 3 worker threads via `/dev/rknpu` and `sysctl debug.firefly_npu`.
- **8-Channel `SARADCv2`, `I2C2` Arbitration & Status LEDs (`Rk3588Sensors.cpp`):** Samples 8-ch 12-bit `SARADCv2 @ 0xfec10000` (`1.8 V` Vref: `CH0` Firefly V12 HW ID, `CH1` Recovery button), serializes `HYM8563@0x51` RTC and `RK8602@0x42` `vdd_npu_s0` rail accesses on `I2C2 @ 0xfeaa0000`, and drives `:power` (`GPIO1_PD5`) + `:user` (`GPIO3_PC0`) heartbeat LEDs via `HIWORD_UPDATE`.

### Dual-Core `RGA3` 2D Raster/Blit/CSC Accelerator & Non-Secure `OTPC` (`UniXNU-firefly/package/Rk3588Rga/`, `Rk3588Sensors/`)
- **Dual-Core `RGA3` Hardware Engine (`Rk3588Rga.cpp`):** Sequentially brings up `SYS_PMU` `PD_VCODEC` -> `PD_VDPU` -> `PD_RGA30` (`0xfdb60000`) and top-level `PD_RGA31` (`0xfdb70000`, `pwr_offset=0x4` bit 0 via `HIWORD_UPDATE`), clocks both cores at `594 MHz` (`GPLL / 2`), programs `rga3_0_mmu @ 0xfdb60f00` and `rga3_1_mmu @ 0xfdb70f00` over `0x30500000..0x306fffff` (`2 MiB`), and executes slave-mode 51-word command blocks (`0x100..0x1c8`) across 2 parallel worker threads via `/dev/rkrga` and `sysctl debug.firefly_rga`.
- **Non-Secure Silicon `OTPC` (`Rk3588Sensors.cpp`):** Ungates `CLKGATE_CON18` bits `9..13` and reads `otp@fecc0000` (`read_offset = 0xc00`) via `OTPC_AUTO_CTRL`, reporting silicon variant (`0x3588S`), revision (`0x08`), and 6-domain factory leakage currents (`cpub0`, `cpub1`, `cpul`, `gpu`, `npu`, `log` mA) in `debug.firefly_sensors`.

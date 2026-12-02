# Progress & Next Steps (as of 2026-12-01)

## Verified Milestones

- **Boot & Kernel (Probes 1–61):**
  - Independent `xnu-11417.140.69` 16 KiB ARM64e build + 24H241 kext prelink + QARMA5 soft-PAuth.
  - RK3588 TRNGv1 boot-seed and early PAuth handoff in `uefi-firefly`.
  - `NativeEmmc` GPT/PIO/DMA + sealed APFS ROSV root authentication (`inject-sequoia-root-adt.py`).
- **Userspace & GPU (Probes 62–141):**
  - `/sbin/launchd` (`RELEASE_ARM64E`) full boot through `fsck`, `mount-phase-1`, and system services.
  - Mali-G610 CSF driver + userspace `NativeMaliMetal.gpuaddon` (Mesa PanVK + `metal2vulkan`) serving `WindowServer`, `Installer Progress`, `loginwindow`, `SecurityAgent`, and `VTDecoderXPCService`.
  - Interactive serial console (`firefly-sequoia#`) + `debug.firefly_fb` and `debug.firefly_stacks` sysctls.
- **HDMI0 Physical Display Bring-up (2026-11-30):**
  - Fixed in `uefi-firefly` (`UniXNUFirefly.dsc` HDMI0-only 1080p60/DVI + local `Silicon/Rockchip/Drivers/Vop2Dxe/Vop2Dxe.c` CRU soft-reset and unconditional `DCLK_VOP2` mux switch).
  - Hardware-verified full-screen 1920x1080@60Hz DarwinBoot output and macOS Sequoia 15.8.3 login screen (`Firefly macOS`) over HDMI0 (`inventory/sequoia-probe-141-hdmi-vopreset-20261130.log`).
- **Type-C USB 2.0 DWC3 Device + Native macOS ADB (2026-12-01, Probes 142–145):**
  - Implemented `UniXNU-firefly/package/Rk3588UsbAdb/Rk3588Dwc3Adb.cpp` (DWC3 Device @ `0xfc000000`, `GPIO1_PB1` VBUS off, `USB2PHY0_GRF` / `USB_GRF` USB2-only HS 480 Mbps, `/dev/firefly_adb` BSD char device) and `firefly-adbd.c` (native ARM64 `shell:` / `sync:` / `reboot:`, TrustCache cdhash integrated, auto-deployed to `/private/etc/firefly-adbd`).
  - Hardware-verified on Probe 145 (`inventory/sequoia-probe-145-usb-adb-20261201.log`): `adb devices`, 5x consecutive `adb shell` (`Darwin 24.6.0` / `macOS 15.8.3`), and 256 KiB random binary `adb push`/`pull` SHA-256 exact match.

- **ADB-Aware Watchdog Hold (2026-12-01, Probe 146):**
  - Exported `firefly_usb_adb_is_alive()` (`userspaceOpen && configured && !sessionDisconnected` + `usbPollThread` heartbeat) and updated `NativeEmmc` `wdtKicker()` to hold WDT0 indefinitely while ADB is alive after the initial grace window.
- **Native RK3588S GMAC1 Gigabit Ethernet (2026-12-01, Probe 147):**
  - Implemented `UniXNU-firefly/package/Rk3588Gmac1/Rk3588Gmac1.cpp` (DWC EQoS 4.20a @ `0xfe1c0000`, 32-slot TX/RX DMA rings, Realtek RTL8211F-VD PHY `0x001c:0xc878` @ MDIO addr 1, `PHP_GRF` RGMII 10/100/1000M clock switching, BSD `ifnet`/`bpf` `en0`).
  - Hardware-verified on Probe 147 (`inventory/sequoia-probe-147-gmac1-20261201.log`).
- **Native `IOHIDDevice` + `/dev/firefly_hid` + OHCI0/1 USB HID (2026-12-01, Probes 148–149):**
  - Implemented `UniXNU-firefly/package/Rk3588Hid/` (`FireflyHid.cpp` + `24H241` 334-slot `IOHIDDevice` ABI + `hid-vtable-divs.json`).
  - Hardware-verified on Probe 149 (`inventory/sequoia-probe-149-hid-20261201.log`): `FireflyHid` + `IOHIDInterface` active in `ioreg`, OHCI0/1 (`rev=0x10`) initialized, and `/dev/firefly_hid` relative mouse, absolute pointer, and keyboard reports dispatched cleanly via `adb shell`.

- **XNU Block Descriptor PAC Compatibility + DriverKit Stability (2026-12-01, Probe 150):**
  - Updated `libkern/libkern/Block_private.h` (`_Block_get_descriptor`) and `libkern/libclosure/runtime.cpp` (`_Block_copy`) to detect and `autda`/`pacda` resign `0xC0BB`-signed block descriptors from Apple-built kexts while preserving unsigned Clang-built blocks.
  - Hardware-verified on Probe 150 (`inventory/sequoia-probe-150-block-pac-20261201.log`): `AppleUserHIDEventDriver::start(IOHIDInterface)` succeeded with 0 crashes and > 1 hr continuous uptime (`adb-hold` watchdog active).
- **VOP2 Zero-Copy Direct Scanout + USB Hub Physical HID Mouse/Keyboard (2026-12-01, Probes 151–153):**
  - Added `UniXNU-firefly/package/Rk3588VopDirect/Rk3588VopDirect.cpp` (`VP2`/`Esmart2` + dual-bank `vop_mmu` `paging=on`) wired into `NativeLegacyDisplay.cpp` (with 14 call-site `movk` PAC diversifiers aligned).
  - Upgraded `UniXNU-firefly/package/Rk3588Hid/FireflyHid.cpp` to enable `GPIO1_PB6` (`vcc5v0_host`) & `GPIO1_PB0` (`vcc_hub_reset`), enumerate USB Hubs (onboard Terminus 4-port Hub `1a40:0101` on OHCI1), skip non-HID devices (`0bda:c820`), and poll composite Boot Keyboard + Mouse endpoints.
  - Hardware-verified on Probe 153 (`inventory/sequoia-probe-153-usbhub-vop-20261201.log`): `FireflyVop` IOMMU `paging=on`, OHCI1 4-port Hub powered, and physical USB HID `1a81:101c` (`kbd_ep=1 mouse_ep=2`) enumerated on port 2.

- **Autonomous Default Boot (`extlinux.conf`) + Fast-Boot Tuning (2026-12-01, Probes 154–155):**
  - Fixed remaining 3 tail-call `braa` PAC diversifiers (total 17 `blraa`/`braa` call sites in `NativeLegacyDisplay.late.o`, Probe 154).
  - Enabled Mali-G610 750 MHz (`mali-pll=1 mali-div=1`), all 8 CPU cores (`cpumask=255`), trimmed serial spam (`debug=0x144`, removed `-v` / `-enable_kprintf_spam`), shortened `emmc-probe=16`, and installed `/boot/sequoia-probe.img` non-sparse (`cp --sparse=never`) so U-Boot loads 150 MiB in **520 ms (276.9 MiB/s)** instead of 35.8 s.
  - Updated `/boot/extlinux/extlinux.conf` with `default macos` (`/uefi-sequoia-fileset.img` + `/roc-rk3588s-pc.dtb` + `/sequoia-probe.img`) and `linux` Safe Linux (`/rk-kernel-no-userdata.dtb`) recovery entry.
  - Hardware-verified autonomous cold boot on Probe 155 (`inventory/sequoia-probe-155-autoboot-fast-20261201.log`): `T+2.7s` payload loaded, `T+16.3s` XNU started, `T+34.3s` eMMC DMA ON, `T+66.8s` VOP2 `paging=on` + Mali 750 MHz, `T+83.8s` OHCI1 USB Hub + physical HID `1a81:101c` ready, `T+160.7s` ADB `userspace=1` online (`hw.ncpu=8`, `macOS 15.8.3`).

- **VOP2 Zero-Copy Direct Scanout Live Flip + PAC Direct-Call Fix (2026-12-01, Probes 156–157):**
  - Unblocked `NativeLegacyDisplay::gpuWrote()` by updating `native_adreno_fences` / `native_adreno_fences_detail` stubs in `FireflyDisplayProbe.cpp` to return `true` with `submitted = retired = 0` (Probe 156).
  - Fixed `NativeLegacyDisplay.late.o` call-site PAC patcher to distinguish direct `__ZTV25IOMobileFramebufferLegacy` super-calls (`+0` offset: `0x42b8` -> `0xdcfc`, `0x4b10` -> `0x0caa`) from `vptr` virtual calls (`+16` offset), eliminating the post-flip `completeCurrentSwap()` PAC panic (Probe 157).
  - Hardware-verified on Probe 157 (`inventory/sequoia-probe-157-vop2-direct-flip-20261201.log`): autonomous `extlinux.conf` boot (`524 ms` U-Boot load, 8 cores, Mali 750 MHz), continuous zero-copy VOP2 flips (`FireflyVop: flip #1/#2/#3 iova=0xf3000000 stride=7680 remaps=1 zap_to=0`), zero panics, physical USB Hub HID `1a81:101c` ready, and ADB online.

- **Physical USB HID Mouse 12-bit Report Decoder + VOP2 IOMMU Tail Page Fix (2026-12-01, Probes 158–159):**
  - Identified why physical USB mouse `1a81:101c` (Holtek) failed to move the cursor or prevent idle display sleep (`powerstate 0`): despite returning success to `SET_PROTOCOL(0)`, it transmits 7-byte 12-bit packed Report Protocol packets (`[id=0x01, btns, x_lo, (y_lo<<4)|x_hi, y_hi, wheel, pan]`).
  - Fixed `FireflyHid.cpp`: removed conflicting Report ID 3 (Absolute Pointer) from `kHidReportDescriptor` (clean 2-in-1 Keyboard + Relative Mouse), upgraded `ohciIntIn` to full endpoint MPS with actual transfer length & CC error handling, and added a 7-byte 12-bit packed mouse decoder.
  - Hardened `Rk3588VopDirect.cpp`: rounded up 16 KiB page count in `pmap_set_cache_attributes` (`(bytes + PAGE_SIZE - 1) >> PAGE_SHIFT`).
  - Hardware-verified on Probe 159 (`inventory/sequoia-probe-159-usb-hid-12bit-mouse-20261201.log`): continuous zero-copy VOP2 flips, zero panics, `AppleUserHIDEventDriver` clean start, and `IOHIDSystem` `HIDIdleTime` continuously reset below ~1s by the physical USB mouse.

- **Real Mali-G610 GPU Fence Sync for VOP2 Direct Scanout (2026-12-01, Probe 160):**
  - Updated `FireflyMali.cpp` (`mali_fence_take` / `mali_fence_done`) to track `"WindowServer"` in addition to `"backboardd"`.
  - Wired `FireflyDisplayProbe.cpp` (`native_adreno_fences_detail` / `native_adreno_fences`) to real Mali GPU fences with 250 ms timeout guard and `firefly-no-mali-fence=1` fallback boot-arg.
  - Hardware-verified on Probe 160 (`inventory/sequoia-probe-160-mali-fence-vop2-20261201.log`): 1h18m+ continuous uptime, zero panics, zero fence timeouts, real Mali sync latencies (`236–7364 us`), and 600+ zero-copy VOP2 flips (`remaps=3 zap_to=0`).

- **Mali Fence Telemetry Isolation & Power Management Baseline (2026-12-01, Probe 161):**
  - Fixed `FireflyDisplayProbe.cpp` so the 2-arg `native_adreno_fences()` telemetry query from `NativeLegacyDisplay::note()` is pure read-only and does not mutate the `gpuWrote()` Mali fence state machine, eliminating spurious multi-second fence wait readings.
  - Persisted AC Power no-sleep settings (`Display Sleep Timer = 0`, `System Sleep Timer = 0`, `PowerNap = 0`) in `/Library/Preferences/com.apple.PowerManagement.plist`.
  - Verified on Probe 161 (`inventory/sequoia-probe-161-mali-fence-clean-20261201.log`): 516 ms U-Boot load, 120+ zero-copy VOP2 flips (`remaps=3 zap_to=0`), zero panics, and clean `AppleUserHIDEventDriver` bring-up.
  - Confirmed SIP (`enabled`) blocks runtime/plist overrides of system LaunchDaemons (`symptomsd`, `locationd`, `mds`, etc.) in `/private/var/db/com.apple.xpc.launchd/disabled.plist`; disabling them requires clearing SIP (`csr-active-config`) in the bootloader DT/NVRAM.

- **ADT `/chosen/asmb/lp-sip0` Hook & 31-Daemon Background Pruning (2026-12-01, Probe 162):**
  - Added `FIREFLY_SIP_CONFIG` ADT injection hook in `build/sequoia-xnu/package-probe.sh` to inject `/device-tree/chosen/asmb/lp-sip0` (verified live in `IODeviceTree` as `<6f00000000000000>`).
  - Persisted 31 non-essential background daemon disables (`symptomsd`, `symptomsd-diag`, `locationd`, `mobileassetd`, `softwareupdated`, `modelcatalogd`, `coreduetd`, `biomed`, `triald`, `ospredictiond`, `backupd`, `cameracaptured`, `UVCAssistant`, `analyticsd`, `cloudd`, `mds*`, etc.) into Data volume `/private/var/db/com.apple.xpc.launchd/disabled.plist` (34 total entries, verified persisted across cold reboot).
  - Hardware-verified on Probe 162 (`inventory/sequoia-probe-162-sip-pruned-daemons-20261201.log`): `ALL_PRUNED_CLEAN` (0 of 31 pruned daemons running), `WindowServer` first frame accelerated to `T+372.2s` (~36–51s faster than Probes 160–161), 1-min load dropped to `4.54` at 16m uptime, `mali-fence` sync `1325–1459 us` (`timeouts=0`), 240+ VOP2 zero-copy flips, and physical USB mouse `HIDIdleTime` continuously reset (`0.77s`).

- **Strict Single-Layer `validateSwap()` Eliminating Cursor-Plane `verify_swap` Spam (2026-12-01, Probe 163):**
  - Restored strict single-layer validation in `NativeLegacyDisplay::validateSwap()` (`primaryIdx == 0 && !surfaces[1..3] && native_legacy_single_layer_state(...)`, with `firefly-allow-multi=1` opt-in override), preventing SkyLight/`WindowServer` from entering the unsupported hardware cursor plane mode (`upd=0x2`, `s0=0, s1=128x128`) that previously spammed 68,000+ `AppleCLCD: verify_swap failed` lines.
  - Re-patched all 17 `blraa`/`braa` call-site PAC diversifiers (`DIRECT_ZTV` +0 / `VPTR` +16) in `NativeLegacyDisplay.late.o` and rebuilt 64-kext prelink (`unresolved: 0`).
  - Hardware-verified on Probe 163 (`inventory/sequoia-probe-163-strict-single-layer-20261201.log`): `AppleUserHIDEventDriver` ready at `T+325.9s`, `WindowServer` first frame at `T+375.4s`, `verify_swap failed` permanently frozen after initial probe (`91` total vs `68,350+` in Probe 162, 0 growth thereafter), `mali-fence` sync `3429–4207 us` (`timeouts=0`), `adb shell` responsive, `HIDIdleTime` continuously reset by physical USB mouse, and `ALL_PRUNED_CLEAN` persisted.

- **Zero-Copy Scatter-Gather ADMA2 eMMC Driver & Mali Pool Tuning (2026-12-02, Probes 164–165):**
  - Expanded `NativeEmmc` / `EmmcHost` transfer size from 64 KiB (`128` blocks) to 512 KiB (`1024` blocks), implemented zero-copy Scatter-Gather ADMA2 (`readSgDma`/`writeSgDma`, up to 256 descriptors) directly into caller physical pages via `phystokv` + targeted `dc cvac`/`dc ivac` cache maintenance, replaced `mach_absolute_time` + `delayUs(1)` with `cntpct_el0` + tight `yield` polling, enabled DMA for single-block reads, and declared `IOMaximumByteCountRead/Write = 524288` on `NativeEmmcBlock`.
  - Added `mali-pool=192` in `package-probe.sh` to free 320 MiB wired RAM for macOS userland/APFS cache.
  - Hardware-verified on Probe 165 (`inventory/sequoia-probe-165-emmc-sg-adma2-20261202.log`): kernel 512 KiB DMA bench hit **273 MiB/s** (`1828 us`), steady-state `/dev/rdisk0` improved to **87.1 MB/s** (`1m`, +2.1× vs 42.2 MB/s) and **1.66 MB/s** (`4k`, +3.5× vs 0.48 MB/s), APFS sealed `dyld_shared_cache` read doubled to **7.89 MB/s** (+2.1× vs 3.72 MB/s), `AppleUserHID` ready at `T+317.2s`, `WindowServer` first frame at `T+359.7s`, Mali fence `2317 us`, zero panics / zero eMMC errors.

- **4064 MiB High-Memory Scaling, Low-4G Static DMA Pool & Anti-Deadlock Menu (2026-12-02, Probes 166–168):**
  - Unlocked full 4064 MiB (`FIREFLY_OWNED_MEMORY_SIZE=0xFE000000`, `pa=0x100004000`, leaving 32 MiB alignment/metadata headroom inside the 4096 MiB high bank `0x100000000–0x200000000`) and switched default CPU mask to `cpumask=31` (4× Cortex-A76 big cores + boot core).
  - Enabled 40-bit PA VOP2 IOMMU page tables in `Rk3588VopDirect.cpp` (`tables=0x10b308000`) and added automatic `< 4 GiB` static write-combining DMA pool fallback (`ml_io_map_wcomb` in unused UEFI free region `0x30000000–0x30400000`) across all 32-bit DMA drivers: `NativeEmmc` (`0x30000000`), `Rk3588Dwc3Adb` (`0x30100000`), `FireflyHid` OHCI0/1 (`0x30200000`/`0x30210000`), and `Rk3588Gmac1` (`0x30300000`).
  - Added permanent `[[entry]]` `action = "reset"` (`Reboot (Cold Reset)`) to `unixnu.toml` in `package-probe.sh` so UEFI menu fallback can always be remotely cold-reset by sending `2`.
  - Hardware-verified on Probe 168 (`inventory/sequoia-probe-168-4gib-low-dma-pool-20261202.log`): `hw.memsize = 4261412864` (4064 MiB), `hw.ncpu = 5`, **zero memory compression (`Compressions: 0`, `Decompressions: 0`)**, `1.11 GiB` free + `1.70 GiB` file cache, `Pageins` dropped from `151,054` to `85,002`, APFS `dyld_shared_cache` 32M read jumped to **28.2 MB/s**, kernel eMMC 512 KiB DMA **241 MiB/s**, VOP2 40-bit IOMMU 240+ flips (`remaps=3 zap_to=0`), GMAC1 PHY (`0x001c:0xc878`), OHCI HID (`1a81:101c`), Type-C ADB, and `WindowServer` all operational with zero panics.

- **VOP2 `Esmart3` Zero-Copy Hardware Cursor, AXI1 Read-ID Separation & Out-of-Order `TAILQ` Swap Retirement (2026-12-02, Probes 169–175):**
  - Disabled crashing `com.apple.iomfb_bics_daemon` on the Data volume (`/private/var/db/com.apple.xpc.launchd/disabled.plist`), raised Mali buffer pool to `mali-pool=512` (`256 x 2 MiB` granules), and replaced the 8-slot swap ring with file-scope `gFireflyValidated[256]` (keeping `sizeof(NativeLegacyDisplay) == 0x1d38`).
  - Brought up RK3588 VOP2 `Esmart3` (`+0x1e00`) as `VP2` topmost hardware cursor plane (`layer=7`, premultiplied alpha `mixer=6`) over `Esmart2`, and resolved the AXI1 read-channel `ARID` collision causing `POST_BUF_EMPTY` HDMI top-strip truncation by assigning distinct read IDs (`Esmart2` `0x1c04 = 0x0000b0a0`, `Esmart3` `0x1e04 = 0x0000d0c0`), setting `0x1e08 = 0x2`, and syncing `SMART_DLY_NUM = 0x17171717` (`vp2int = 0x0`, zero underflows).
  - Reverse-engineered `24H241` `IOMobileGraphicsFamily` (`swap_end` @ `0xfffffe000c0c26d8`), proving cursor `layer1` swaps prepend (`TAILQ_INSERT_HEAD`) to `self + 5744` ahead of in-flight `layer0` `latchRequest`s; upgraded `activateOnlyPendingSwap()` in `OriginalLegacyFramebufferABI.h` to general BSD `TAILQ` arbitrary-position unlink with `finishTransfer()` fail-safe cleanup, `ffCursorExplicitHide` cumulative mask check, and monotonic `gFireflyLastCursorSwapId` guard.
  - Hardened `FireflyHid::ohciIntIn()` to clear `ED.headP.Halted` on OHCI `DataToggleMismatch` (`cc == 3`), and implemented hands-free remote reboot + non-blocking `500 Hz` U-Boot catch + Safe Linux auto-flash.
  - Hardware-verified on Probe 175 (`inventory/sequoia-probe-175-hw-cursor-tailq-smooth-20261202.log`, SHA-256 `8a73899394876d54b8382058fc1b28aa43d4fe4462bc2123be5de68ce9f6e9df`): physical USB mouse (`1c4f:0034` on `OHCI1` hub port 2) drives smooth 60 Hz hardware cursor movement across the macOS Sequoia login screen (`kickCursor #540+`, `flip #1080+`, `Swap Queue = 0`, `vp2int = 0x0`, `retireSwap failed = 0`, `swap-timeout = 0`, `WindowServer` steady at `16.4%` CPU).

## Prioritized Next Steps

1. **Interactive Login & Desktop Session Validation**
   - Complete physical USB keyboard + mouse login through `SecurityAgent` / `loginwindow` into the full macOS Sequoia Aqua desktop session and profile steady-state app rendering on Mali-G610 + VOP2 dual-plane scanout.
2. **USB 2.0 High-Speed (EHCI) & XHCI Host Expansion**
   - Extend USB host support beyond OHCI Full/Low-Speed HID to EHCI/DWC3 Host for High-Speed USB storage, audio DACs, and hubs.
3. **Audio & Wireless Bring-up**
   - Port HDMI0 I2S/audio output or onboard codec and evaluate PCIe/SDIO/USB Wi-Fi + Bluetooth adapters on Sequoia.
4. **Persist Default Boot & Watchdog Service**
   - Optionally switch `/boot/extlinux/extlinux.conf` default entry to `uefi-sequoia-fileset.img` + `sequoia-probe.img` while keeping Safe Linux (`/rk-kernel-no-userdata.dtb`) as fallback, and move steady-state watchdog feeding to a lightweight userspace daemon.

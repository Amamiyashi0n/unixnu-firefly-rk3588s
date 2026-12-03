# Architecture Overview

## 1. Boot Chain (No SPI NOR)

```
BootROM -> eMMC idblock (SPL v1.13 / BL31 v1.44 / OP-TEE v1.15 / DDR v1.15)
        -> Stock U-Boot (extlinux on eMMC p3 /boot, 238 MiB ext4)
        -> ARM64 Image launcher (/boot/uefi-sequoia-fileset.img)
        -> edk2-rk3588 + UniXNUFirefly (EL2 -> EL1 drop, TRNGv1 boot-seed, UniXNURamDiskDxe)
        -> DarwinBoot (patched for macOS 15 ARM64e filesets + PAuth handoff)
        -> XNU 16 KiB ARM64e (xnu-11417.140.69 + 24H241 kexts + QARMA5 soft-PAuth)
        -> Sealed APFS ROSV (eMMC p7 SHNGROOT) -> /sbin/launchd -> WindowServer / loginwindow
```

## 2. Key Technical Solutions

### Software Pointer Authentication (Soft-PAuth)
- RK3588S Cortex-A76/A55 cores lack hardware `FEAT_PAuth` (`ID_AA64ISAR1_EL1` APA/API/GPA/GPI = 0).
- `tools/pauth/` provides a 2-pass frequency-sorted 2,048-entry opcode palette (`UDF #0xe800..0xefff` -> `_firefly_pac_palette`), 9-instruction keyed PRF (`pauth_fast_pac` under `FIREFLY_XNU_SOFT_FAST` with QARMA5 fallback), 64-byte zero-full-frame EL1 assembly fast paths for the top 11 kernel opcodes (94.7% of sites), and an EL0 vector (`_firefly_soft_pauth_el0_vector`) that translates `ELR_EL1` via `AT S1E0R` + `_pmap_valid_address` + `_phystokv` so instruction reads never take an `SP1` Access-Flag fault when `vm_pageout` ages user code pages.
- UEFI (`UniXNUFirefly/Entropy/`) seeds `/chosen/random-seed` from the RK3588 TRNGv1 and populates early PAuth handoff keys (`firefly-early-pauth=1`).

### Storage & Watchdog (`NativeEmmc`)
- `UniXNU-firefly/package/Rk3588Emmc/` (`NativeEmmc.cpp`, `EmmcHost.h`) drives the DesignWare MSHC eMMC controller (`mmc@fe2e0000`) with 512 KiB zero-copy Scatter-Gather ADMA2 (`273 MiB/s` kernel DMA) and automatic `< 4 GiB` static DMA descriptor fallback (`0x30000000`) when system RAM resides at `0x100004000` (`4064 MiB`).
- eMMC partition 7 (`mmcblk0p7`, LBA `21864448..122159039`) holds the 46 GB `SHNGROOT` image containing the sealed Sequoia OS APFS container and reconstructed `SystemOS` cryptex.
- `UniXNU-firefly/scripts/inject-sequoia-root-adt.py` injects `/chosen/root-snapshot-name` and the 208-byte `xsys` credential under `/chosen/secure-boot-hashes/system-volume-auth-blob`.
- **Watchdog safety net:** `UniXNUBootWdtDxe` arms RK3588 DesignWare WDT0 (`0xFEAF0000`, ~89.5 s timeout, cannot be disarmed). XNU feeds it via `wdt-kick=1800` (30 minutes) so a hung run always self-recovers.

### Display Pipeline (UEFI VOP2/HDMI0 + XNU `FireflyDisplay`)
- **UEFI (`uefi-firefly`):**
  - `UniXNUFirefly.dsc` enables only `VOP_OUTPUT_IF_HDMI0` at `DISPLAY_MODE_1920_1080_60` (`148.5 MHz`) with `PcdHdmiSignalingMode = 1` (DVI/RGB fallback when HPD/EDID is absent).
  - `Silicon/Rockchip/Drivers/Vop2Dxe/Vop2Dxe.c` (local override via `PACKAGES_PATH`) performs a CRU soft-reset (`SRST_A_VOP`, `SRST_H_VOP`, `SRST_D_VOP0..3`, `SRST_D_VOP2HDMI_BRIDGE0`) and enables VOP clock gates before VOP2 init, then unconditionally switches `DCLK_VOP2` to `DCLK_VOP2_SEL_CLK_HDMIPHY_PIXEL0_O`.
  - Exposes GOP framebuffer at `0xE6EE0000` (`1920x1080`, 32 bpp, row stride `7680` bytes).
- **XNU (`UniXNU-firefly/package/Rk3588Display/` + `UniXNU-firefly/package/Rk3588VopDirect/`):**
  - `Rk3588VopDirect.cpp` programs 40-bit PA `rockchip,iommu-v2` page tables (`0xfdd97e00` / `0xfdd97f00`) for zero-copy `IOSurface` scanout on `VP2` `Esmart2` (`layer0`) and premultiplied BGRA hardware cursor compositing on `Esmart3` (`layer1`, `OVL_LAYER_SEL` layer 7 / mixer 6, distinct AXI1 `ARID` `0x1c04=0x0000b0a0` vs `0x1e04=0x0000d0c0`, `0x1e08=0x2`, `SMART_DLY_NUM=0x17171717`, `vp2int=0x0`).
  - `NativeLegacyDisplay.cpp` + `OriginalLegacyFramebufferABI.h` expose `max_layers = 2`, synchronize against Mali-G610 CSF fences, track swaps via `gFireflyValidated[256]`, and unlink out-of-order prepended cursor swaps (`TAILQ_INSERT_HEAD` on `self + 5744`) from any queue position before `retireSwapLocked()`.

### GPU & Metal Stack (`Mali` + `build/sequoia-metal/`)
- Kernel Mali-G610 CSF driver (`UniXNU-firefly/package/Mali/Mali.cpp`, 800 MHz `NPLL`, `mali=8 mali-pool=256 mali-postflush=1 mali-metal=1 mali-epri=50 mali-aflush=1 mali-ycbcr-filter=device`) with decoupled `gPoolLock`, `48 MiB` WC BO recycle cache, `kIOReturnNotReady` lossless ring-full backpressure (`128 KiB` 1,024-job rings), `64 KiB` R/W `GPU VA 0x0` null-buffer scratch guard, `gpuHardRecover()` live MCU self-healing, `24 MiB`/`8 MiB` per-process tiler heaps, and scoped `NativeSandboxGrantProcess` desktop allowlist.
- Userspace `NativeMaliMetal.gpuaddon` bridges Metal to **Mesa PanVK** via **metal2vulkan** (`NativeBridgeMetalDevice`), verified active for `WindowServer`, `Installer Progress`, `loginwindow`, `SecurityAgent`, and `VTDecoderXPCService`.

### Type-C USB 2.0 Device & Native ADB (`UniXNU-firefly/package/Rk3588UsbAdb/`)
- **Kernel Driver (`Rk3588Dwc3Adb.cpp`):** Drives `usbdrd_dwc3_0` (`0xfc000000`) in USB 2.0 High-Speed Device mode (disables `GPIO1_PB1` 5V VBUS output, forces USB2-only via `USB_GRF + 0x01c = 0xffff0188`, sets Device B-Valid in `USB2PHY0_GRF`), exposes `VID 0x2207 / PID 0x0006` ADB interface (`0xFF/0x42/0x01`), and registers `/dev/firefly_adb` (`cdevsw_add` + `devfs_make_node`) with full `DCTL.CSFTRST` soft-reconnect on open.
- **Userspace Daemon (`firefly-adbd.c`):** Native ARM64 macOS binary (`-target arm64-apple-macos15.0 -Wl,-adhoc_codesign`, cdhash registered in `cdhashes.json` / TrustCache) auto-written to `/private/etc/firefly-adbd` and launched by `/private/etc/rc.server`, providing `adb shell`, `adb push`, `adb pull`, and `adb reboot`.

### Gigabit Ethernet (`UniXNU-firefly/package/Rk3588Gmac1/`)
- **Kernel Driver (`Rk3588Gmac1.cpp`):** Drives RK3588S GMAC1 (`0xfe1c0000`, DWC EQoS 4.20a) with 32-slot TX/RX DMA rings (< 4 GiB contiguous DMA), polls Realtek RTL8211F-VD PHY (`0x001c:0xc878` @ addr 1), switches `PHP_GRF_CLK_CON1` (`0xfd5b0070`) for 10/100/1000M RGMII clocks, and attaches BSD `en0` via `ifnet_allocate_extended` + `bpf_attach`.

### USB Host & HID Input (`UniXNU-firefly/package/Rk3588Hid/`)
- **Kernel Driver (`FireflyHid.cpp`):** Subclasses `IOHIDDevice` (`com.apple.iokit.IOHIDFamily`, 334-slot vtable, `sizeof=0xd0`) via late-init + `hid-vtable-divs.json` PAC patching, exposes a 3-in-1 HID descriptor (Boot Keyboard + Relative Mouse + Absolute Pointer), registers `/dev/firefly_hid` for ADB/userspace injection, and polls RK3588S OHCI0/1 (`0xfc840000` / `0xfc8c0000`, `< 4 GiB` DMA pool `0x30200000`/`0x30210000`) across both root ports and downstream USB 2.0 Hub ports (`DataToggleMismatch` `cc == 3` auto-recovery, 8-bit/12-bit mouse decoder, continuous `HIDIdleTime` reset).

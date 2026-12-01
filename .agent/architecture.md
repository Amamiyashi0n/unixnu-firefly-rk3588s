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
- `tools/pauth/` provides a QARMA5 FEAT_PAuth2 XOR decoder and static Mach-O rewriter (`rewrite-xnu.py`) integrated into `build/sequoia-xnu/package-probe.sh`.
- UEFI (`UniXNUFirefly/Entropy/`) seeds `/chosen/random-seed` from the RK3588 TRNGv1 and populates early PAuth handoff keys (`firefly-early-pauth=1`).

### Storage & Watchdog (`NativeEmmc`)
- `UniXNU-firefly/package/Rk3588Emmc/NativeEmmc.cpp` drives the DesignWare MSHC eMMC controller (`mmc@fe2e0000`) using DMA below 4 GiB.
- eMMC partition 7 (`mmcblk0p7`, LBA `21864448..122159039`) holds the 46 GB `SHNGROOT` image containing the sealed Sequoia OS APFS container and reconstructed `SystemOS` cryptex.
- `UniXNU-firefly/scripts/inject-sequoia-root-adt.py` injects `/chosen/root-snapshot-name` and the 208-byte `xsys` credential under `/chosen/secure-boot-hashes/system-volume-auth-blob`.
- **Watchdog safety net:** `UniXNUBootWdtDxe` arms RK3588 DesignWare WDT0 (`0xFEAF0000`, ~89.5 s timeout, cannot be disarmed). XNU feeds it via `wdt-kick=1800` (30 minutes) so a hung run always self-recovers.

### Display Pipeline (UEFI VOP2/HDMI0 + XNU `FireflyDisplay`)
- **UEFI (`uefi-firefly`):**
  - `UniXNUFirefly.dsc` enables only `VOP_OUTPUT_IF_HDMI0` at `DISPLAY_MODE_1920_1080_60` (`148.5 MHz`) with `PcdHdmiSignalingMode = 1` (DVI/RGB fallback when HPD/EDID is absent).
  - `Silicon/Rockchip/Drivers/Vop2Dxe/Vop2Dxe.c` (local override via `PACKAGES_PATH`) performs a CRU soft-reset (`SRST_A_VOP`, `SRST_H_VOP`, `SRST_D_VOP0..3`, `SRST_D_VOP2HDMI_BRIDGE0`) and enables VOP clock gates before VOP2 init, then unconditionally switches `DCLK_VOP2` to `DCLK_VOP2_SEL_CLK_HDMIPHY_PIXEL0_O`.
  - Exposes GOP framebuffer at `0xE6EE0000` (`1920x1080`, 32 bpp, row stride `7680` bytes).
- **XNU (`build/sequoia-xnu/tree-sequoia-clean/build/sequoia-display/`):**
  - `NativeLegacyDisplay.cpp` + `FireflyDisplayProbe.cpp` map the GOP framebuffer with `kIOMapInhibitCache`, attach `AppleDisplay`, drive 60 Hz synthetic VSync (`vsync=60`), and transfer `WindowServer` swaps (`8,294,400` bytes/frame).

### GPU & Metal Stack (`Mali` + `build/sequoia-metal/`)
- Kernel Mali-G610 CSF driver (`mali=8 mali-postflush=1 mali-metal=1 mali-grant=* mali-plugin-grant=*`).
- Userspace `NativeMaliMetal.gpuaddon` bridges Metal to **Mesa PanVK** via **metal2vulkan** (`NativeBridgeMetalDevice`), verified active for `WindowServer`, `Installer Progress`, `loginwindow`, `SecurityAgent`, and `VTDecoderXPCService`.

### Networking (Current Status)
- `build/sequoia-xnu/tree-sequoia-clean/build/sequoia-net/NativeEthernet.cpp` is currently a minimal virtual `IOEthernetController` placeholder (`en0`, link-local only; no real GMAC1 RX/TX yet).

### Type-C USB 2.0 Device & Native ADB (`UniXNU-firefly/package/Rk3588UsbAdb/`)
- **Kernel Driver (`Rk3588Dwc3Adb.cpp`):** Drives `usbdrd_dwc3_0` (`0xfc000000`) in USB 2.0 High-Speed Device mode (disables `GPIO1_PB1` 5V VBUS output, forces USB2-only via `USB_GRF + 0x01c = 0xffff0188`, sets Device B-Valid in `USB2PHY0_GRF`), exposes `VID 0x2207 / PID 0x0006` ADB interface (`0xFF/0x42/0x01`), and registers `/dev/firefly_adb` (`cdevsw_add` + `devfs_make_node`) with full `DCTL.CSFTRST` soft-reconnect on open.
- **Userspace Daemon (`firefly-adbd.c`):** Native ARM64 macOS binary (`-target arm64-apple-macos15.0 -Wl,-adhoc_codesign`, cdhash registered in `cdhashes.json` / TrustCache) auto-written to `/private/etc/firefly-adbd` and launched by `/private/etc/rc.server`, providing `adb shell`, `adb push`, `adb pull`, and `adb reboot`.

### Gigabit Ethernet (`UniXNU-firefly/package/Rk3588Gmac1/`)
- **Kernel Driver (`Rk3588Gmac1.cpp`):** Drives RK3588S GMAC1 (`0xfe1c0000`, DWC EQoS 4.20a) with 32-slot TX/RX DMA rings (< 4 GiB contiguous DMA), polls Realtek RTL8211F-VD PHY (`0x001c:0xc878` @ addr 1), switches `PHP_GRF_CLK_CON1` (`0xfd5b0070`) for 10/100/1000M RGMII clocks, and attaches BSD `en0` via `ifnet_allocate_extended` + `bpf_attach`.

### USB Host & HID Input (`UniXNU-firefly/package/Rk3588Hid/`)
- **Kernel Driver (`FireflyHid.cpp`):** Subclasses `IOHIDDevice` (`com.apple.iokit.IOHIDFamily`, 334-slot vtable, `sizeof=0xd0`) via late-init + `hid-vtable-divs.json` PAC patching, exposes a 3-in-1 HID descriptor (Boot Keyboard + Relative Mouse + Absolute Pointer), registers `/dev/firefly_hid` for ADB/userspace injection, and polls RK3588S OHCI0/1 (`0xfc840000` / `0xfc8c0000`) for physical USB Boot HID devices.

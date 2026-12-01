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

## Prioritized Next Steps

1. **USB Host & HID (Keyboard/Mouse) Bring-up**
   - Enable RK3588S USB Host (`usbhost_dwc3_0 @ 0xfcd00000` or EHCI/OHCI `0xfc800000` / `0xfc880000`) for USB keyboard/mouse login into `Firefly macOS` desktop, or configure `com.apple.loginwindow` auto-login via `adb shell`.
2. **Real Networking (GMAC1 RTL8211F or USB Ethernet)**
   - Replace placeholder `NativeEthernet.cpp` with real RK3588 GMAC1 RX/TX or USB RNDIS/ECM networking.
3. **Display Performance (VOP2 Direct Scanout)**
   - Port/enable RK3588 VOP2 zero-copy IOMMU scanout (`Rk3588VopDirect`) on top of the working HDMI0 VP2/Esmart2 pipeline to replace CPU GOP copy.
4. **Persist Default Boot & Watchdog Tuning**
   - Update `/boot/extlinux/extlinux.conf` to boot the verified `uefi-sequoia-fileset.img` + `sequoia-probe.img` directly while keeping Safe Linux (`/rk-kernel-no-userdata.dtb`) as a recovery entry, and extend `wdt-kick` beyond 1800 s when needed.

# Progress & Next Steps (as of 2026-11-30)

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
  - Root-caused black screen / top-row green dashes to: (1) `VOP_OUTPUT_IF_DP0` overwriting VP2 `DclkOutDiv` (`divide: 0 -> 2`), and (2) U-Boot MIPI/VOP2 residue without VOP2 soft-reset in `Vop2Dxe`.
  - Fixed in `uefi-firefly` (`UniXNUFirefly.dsc` + local `Silicon/Rockchip/Drivers/Vop2Dxe/Vop2Dxe.c`).
  - Hardware-verified full-screen 1920x1080@60Hz DarwinBoot output and macOS Sequoia 15.8.3 login screen (`Firefly macOS`) over HDMI0 (`inventory/sequoia-probe-141-hdmi-vopreset-20261130.log`).

## Prioritized Next Steps

1. **Desktop Login & USB HID Validation**
   - Test USB keyboard/mouse login into `Firefly macOS` (`unixnu`, uid 501), or configure `com.apple.loginwindow` auto-login if USB HID needs bring-up.
   - Verify `Finder`, `Dock`, and basic macOS apps under PanVK/Metal.
2. **Persist Default Boot Configuration**
   - Update `/boot/extlinux/extlinux.conf` to boot the verified `uefi-sequoia-fileset.img` + `sequoia-probe.img` directly while keeping Safe Linux (`/rk-kernel-no-userdata.dtb`) as a recovery entry.
3. **Display Performance (VOP2 Direct Scanout)**
   - Port/enable RK3588 VOP2 zero-copy IOMMU scanout (`Rk3588VopDirect`) on top of the working HDMI0 VP2/Esmart2 pipeline to replace CPU GOP copy.
4. **Watchdog & Usability**
   - Extend or make `wdt-kick` configurable beyond 1800 s once desktop stability is confirmed.
   - Replace placeholder `NativeEthernet.cpp` with real RK3588 GMAC1 (RTL8211F) or USB networking support.
5. **Repository Consolidation**
   - Fold the standalone `build/sequoia-xnu/` scripts and macOS 15.8.3 profile definitions back into `UniXNU-firefly/` (`board.toml` / `porting.toml`) and keep `UNIXNU-PORT.md` synchronized.

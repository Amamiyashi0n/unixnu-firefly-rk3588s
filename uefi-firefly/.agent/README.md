# uefi-firefly — Agent Notes

## Scope
Firefly ROC-RK3588S-PC V12 UEFI firmware wrapper on top of `edk2-rk3588` (read-only upstream) for booting UniXNU and macOS Sequoia 15.8.3 (24H241) via U-Boot `extlinux` ARM64 Image launcher (no SPI NOR).

## Standing Rule: Zero Manual Physical Resets (尽量不要我进行手动重启操作 / 尽量不要进行手动重启操作)
- **核心约束（尽量不要进行手动重启操作 — 后续所有阶段必须严格遵循）：** 保持 `BootWdt` 硬件看门狗（`dw_wdt @ 0xfeaf0000`）始终在 UEFI 启动期挂起就绪，配合 macOS 内核 ARM PSCI `SYSTEM_RESET`（`/sbin/reboot -n -q`，`< 0.35 s`）与宿主机 `USBDEVFS_SETCONFIGURATION=0` / `USBDEVFS_RESET` 自愈机制，确保全部固件/内核迭代与测试流程 100% 免人工物理按键重启。

## Key Local Components
- `UniXNUFirefly/UniXNUFirefly.dsc`, `.Modules.fdf.inc`: Platform configuration, `PcdDisplayConnectors` (`VOP_OUTPUT_IF_HDMI0` only), `DISPLAY_MODE_1920_1080_60`, `PcdHdmiSignalingMode = 1` (DVI).
- `UniXNUFirefly/Library/RockchipPlatformLib/RockchipPlatformLib.c`: Enables `GPIO4_PB2` (`HDMI0_TX_ON_H`) in early init and `HdmiTxIomux(0)`.
- `Silicon/Rockchip/Drivers/Vop2Dxe/`: Local `PACKAGES_PATH` override of upstream `Vop2Dxe`:
  - Enables VOP CRU clock gates and performs CRU soft-reset (`SRST_A_VOP`, `SRST_H_VOP`, `SRST_D_VOP0..3`, `SRST_D_VOP2HDMI_BRIDGE0`) in `Vop2GlobalInitial()` to clear stock U-Boot MIPI/VOP2 residue.
  - Unconditionally switches `DCLK_VOP2` mux to `DCLK_VOP2_SEL_CLK_HDMIPHY_PIXEL0_O` for `HDMI0` in `Vop2Init()`.
- `UniXNUFirefly/Entropy/` & `UniXNUFirefly/patches/`: RK3588 TRNGv1 boot-seed, early PAuth handoff, and DarwinBoot macOS 15 ARM64e fileset patches.
- `UniXNUFirefly/RamDisk/`, `BootWdt/`, `MemMap/`, `tools/stub/`: Initrd FAT payload exposure, DesignWare WDT0 (~89.5 s) safety net, and ARM64 Image launcher wrapper.

## Build Command
```sh
BUILD_ROOT_LAUNCHER="$PWD/build-sequoia-fileset" \
OUT_LAUNCHER="$PWD/out/launcher-sequoia-hdmi" \
./build.sh -b DEBUG -L

OUT="$PWD/out/launcher-sequoia-hdmi" tools/stub/build.sh
```

## Hardware Verification (2026-11-30)
- Verified on Firefly ROC-RK3588S-PC V12 with Probe 141 (`../inventory/sequoia-probe-141-hdmi-vopreset-20261130.log`).
- Serial confirmed `[Firefly-VOP2] DCLK_VOP2 mux 0 -> 1`, `VOP update mode to: 1920x1080p60, type: HDMI0 for VP2`, `DclkRate = 148500(divide: 0)`, `DwHdmiQpSetup: Using DVI mode`, and `DARWINBOOT: video base=0xE6EE0000`.
- HDMI0 output displayed full-screen 1920x1080 DarwinBoot and the macOS Sequoia 15.8.3 login screen (`Firefly macOS`).
- Verified 100% hands-free Safe Linux flashing (`42 s` total) and cold boot (`~27–60 s` to macOS Sequoia 15.8.3 ADB online under armed `BootWdt`) through Probe 212 (`0` manual physical resets, with `693 MiB` `EfiConventionalMemory` at `0x13000000..0x3E5A3000` hosting `412 MiB` of `< 4 GiB` 4K UHD video & peripheral DMA carveouts across `0x18000000..0x37ffffff`).

<!-- PROBE_213_SYNC_20261207 -->
## Probe 213 Low-4G Carveout & Hands-Free Boot Sync (尽量不要我进行手动重启操作)
- **Standing Directive (尽量不要我进行手动重启操作)**: Boot and recovery remain 100% automated via UEFI /boot/sequoia-probe.img auto-boot and 3-tier Safe Linux fallback (14 consecutive hands-free flashes with 0 manual physical resets).
- **Low-4G Media Carveout Utilization**: Probe 213 10-bit HDR10 VDPU381 (0xc2000000, 64 MiB) and VPU981 (0xc8000000, 128 MiB with 18.5 MiB 10-bit reference slot stride and kOffPpOut = 0x04e00000) operate entirely inside existing Low-4G physical carveouts (0 B IOMalloc, no UEFI firmware flash needed).
<!-- PROBE_213_SYNC_20261207 -->

<!-- PROBE_214_SYNC_20261207 -->
## Probe 214 Hands-Free Boot & Low-4G Carveout Continuity (尽量不要我进行手动重启操作)
- **Standing Directive (尽量不要我进行手动重启操作)**: Verified across 16 consecutive hands-free UEFI/Safe-Linux flashes with 0 manual physical resets (`sequoia-probe-214.img` `sha256=b15d7ecb7d0170d45882865a659ef51c66b4d8d6c16b312013d56c0a4967a2e4`, `520 ms` contiguous `/boot/sequoia-probe.img` load, zero UEFI flash changes needed).
<!-- PROBE_214_SYNC_20261207 -->

<!-- PROBE_215_SYNC_20261208 -->
## Probe 215 Hands-Free Boot & VOP2 Direct-Scanout Continuity (尽量不要我进行手动重启操作)
- **Standing Directive (尽量不要我进行手动重启操作)**: Verified across **30 consecutive hands-free UEFI/Safe-Linux flashes** with `0` manual physical resets (`sequoia-probe-215.img` `sha256=2f5fb8f8db404a0902e7a8dcd8c4c4d7ca6456357597dd85fd8d122b84145d28`, `42 s` Tier-1 PSCI Safe Linux flash, zero UEFI firmware changes needed).
<!-- PROBE_215_SYNC_20261208 -->

<!-- PROBE_216_SYNC_20261208 -->
## Probe 216 Hands-Free Boot & Low-4G `0x30d00000` Wireless DMA Carveout Continuity (尽量不要我进行手动重启操作)
- **Standing Directive (`尽量不要我进行手动重启操作`)**: Verified across **33 consecutive hands-free UEFI/Safe-Linux flashes** with `0` manual physical resets (`sequoia-probe-216.img` `sha256=3c1cf3eb6a4295d565fe642744f069b30f52f37d9618321cfa6bd88de6e77f78`, `0x30d00000` `256 KiB` Low-4G WC DMA carveout for `OHCI1` `HcBulkHeadED`, zero UEFI flash changes required).
<!-- PROBE_216_SYNC_20261208 -->

<!-- PROBE_217_SYNC_20261208 -->
## Probe 217 Hands-Free Boot & `144 MiB` `/boot` Budget Continuity (`尽量不要我进行手动重启操作`)
- **Standing Directive (`尽量不要我进行手动重启操作`)**: Verified across **34 consecutive hands-free UEFI/Safe-Linux flashes** with `0` manual physical resets (`sequoia-probe-217.img` `150,994,944 B` / `144 MiB`, `sha256=a99cacb7a73cebd4e801855c8efaeb268b2766fbc76f8fb7983ee1485b66055e`, untouched kernel `24H241-soft-pauth-apfs-v216.macho`, zero UEFI flash changes required).
<!-- PROBE_217_SYNC_20261208 -->

<!-- PROBE_218_SYNC_20261208 -->
## Probe 218 Hands-Free Boot & `35.14 s` Tier-1 Safe-Linux Flash Continuity (`尽量不要我进行手动重启操作`)
- **Standing Directive (`尽量不要我进行手动重启操作`)**: Verified across **38 consecutive hands-free UEFI/Safe-Linux flashes** with `0` manual physical resets (`sequoia-probe-218.img` `150,994,944 B` / `144 MiB`, `sha256=cc481f696941030784cb7cfd535df8ac4459c8a4400787db5f3ddd6642a7f575`, `35.14 s` flash + `66.06 s` cold boot, untouched kernel `24H241-soft-pauth-apfs-v216.macho`, zero UEFI flash changes required).
<!-- PROBE_218_SYNC_20261208 -->

# uefi-firefly — Agent Notes

## Scope
Firefly ROC-RK3588S-PC V12 UEFI firmware wrapper on top of `edk2-rk3588` (read-only upstream) for booting UniXNU and macOS Sequoia 15.8.3 (24H241) via U-Boot `extlinux` ARM64 Image launcher (no SPI NOR).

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

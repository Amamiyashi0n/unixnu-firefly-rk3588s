# firmware/ (`uefi-firefly`) — Agent Notes

## Scope
Firefly ROC-RK3588S-PC V12 UEFI firmware wrapper on top of `edk2-rk3588` (read-only upstream) for booting UniXNU and macOS Sequoia 15.8.3 (24H241) via U-Boot `extlinux` ARM64 Image launcher (no SPI NOR).

## Permanent Dual Standing Directives
1. **Zero Manual Physical Resets (`尽量不要我进行手动重启操作`)**：保持 `BootWdt` 硬件看门狗（`dw_wdt @ 0xfeaf0000`，~89.5 s）在 UEFI 启动期常驻就绪，配合 macOS ARM PSCI `SYSTEM_RESET`（`/sbin/reboot -n -q`，`< 0.35 s`）与宿主机单步 `USBDEVFS_SETCONFIGURATION=0` 自愈机制，确保 100% 免物理按键重启迭代（已连续 206+ 次）。
2. **Repository Hygiene (`注意进行仓库文件的管理，不要东西乱放`)**：严禁修改 `../refs/edk2-rk3588`，所有板级覆盖集中在 `firmware/`；逐轮 Probe 历史归档见顶层 `.agent/history-probes.md`，本文件仅记录 UEFI 固件结构与约束。

## Key Local Components
- `UniXNUFirefly/UniXNUFirefly.dsc`, `.Modules.fdf.inc`: 仅启用 `VOP_OUTPUT_IF_HDMI0`（`1920x1080@60Hz`、`PcdHdmiSignalingMode = 1` DVI 回退）。
- `UniXNUFirefly/Library/RockchipPlatformLib/RockchipPlatformLib.c`: 早期拉高 `GPIO4_PB2`（`HDMI0_TX_ON_H`）并配置 `HdmiTxIomux(0)`。
- `Silicon/Rockchip/Drivers/Vop2Dxe/`: 本地 `PACKAGES_PATH` 覆盖——在 `Vop2GlobalInitial()` 中执行 VOP CRU 软复位清除 U-Boot 残留，并在 `Vop2Init()` 中强制将 `DCLK_VOP2` 切换至 `HDMI0` 像素时钟（导出 `0xE6EE0000` GOP）。
- `UniXNUFirefly/Entropy/` & `UniXNUFirefly/patches/`: RK3588 TRNGv1 启动熵种子、早期 PAuth 密钥交接与 DarwinBoot macOS 15 ARM64e fileset 补丁。
- `UniXNUFirefly/RamDisk/`, `BootWdt/`, `MemMap/`, `tools/stub/`: Initrd FAT 载荷挂载、WDT0 安全网与 ARM64 Image 启动器封装。

## Build Command
```sh
BUILD_ROOT_LAUNCHER="$PWD/build-sequoia-fileset" \
OUT_LAUNCHER="$PWD/out/launcher-sequoia-hdmi" \
./build.sh -b DEBUG -L

OUT="$PWD/out/launcher-sequoia-hdmi" tools/stub/build.sh
```
Output: `firmware/out/launcher-sequoia-hdmi/uefi-launcher.img`.

## Low-4G Memory & Boot Stability Baseline
- UEFI `EfiConventionalMemory` (`0x13000000..0x3E5A3000`, `693 MiB`) 承载全部 `< 4 GiB` 4K/HDR10 视频、无线、DMA 与 64 位 Dual-Arena `/dev/rk*`（Arena 0 `0x31400000`、独立汇总页 `0x314d0000`、Arena 1 `0x31500000+`）物理映射区；自 Probe 141 起固件本身保持稳定，后续 Probe 142–275 均无需重刷 UEFI 启动器。
- 镜像预算：`/boot/sequoia-probe.img` 维持 `148 MiB`（`155,189,248 B`）非稀疏连续落盘，U-Boot 加载耗时 `~520 ms`。

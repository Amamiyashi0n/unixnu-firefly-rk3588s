# platform/ (`UniXNU-firefly`) — Agent Notes

## Scope
Board integration repository for **Firefly ROC-RK3588S-PC V12** targeting **macOS Sequoia 15.8.3 (24H241)**.

## Permanent Dual Standing Directives
1. **Zero Manual Physical Resets (`尽量不要我进行手动重启操作`)**：
   - 严禁触碰 `status="disabled"` 或 TrustZone/EL3 防火墙保护寄存器（`crypto@fe370000`、`dfi@fe060000`、`decompress@fea80000`、`vepu@fdb50000`、`dsi1`、`hdcp0/1`）。
   - 所有新增 `< 4 GiB` DMA carveout 与 MMIO 窗口统一通过 `IOMemoryDescriptor` 映射至 `kernel_map`（`0 B` `g_io_map`），并采用 Lazy `ioctl` Bring-up，依托 UEFI `dw_wdt` 与 `< 0.35 s` ARM PSCI `/sbin/reboot -n -q` 保持 100% 免物理重启迭代。
2. **Repository Hygiene (`注意进行仓库文件的管理，不要东西乱放`)**：
   - 驱动分层归口于 `drivers/{core,accelerators,telemetry,legacy}/`，应用归口于 `apps/{core,studios}/`，内核补丁归口于 `patches/xnu/`，不留 `*.bak*`、`__pycache__` 或散落产物；逐轮 Probe 明细记录于顶层 `.agent/history-probes.md`，本文件仅维护本子仓边界与规则。

## Kernel Build & Binary Invariants
- 活跃 macOS Sequoia 15.8.3 独立内核构建位于 `../build/sequoia-xnu/`（`xnu-11417.140.69` 16 KiB ARM64e + Soft-PAuth），Metal/PanVK 用户态栈位于 `../build/sequoia-metal/`；`board.toml` 保留历史 `ipados-17.7.11-21H461` 配置供部分上游驱动引用。
- **预链接内核零段膨胀**：保持全段 VA/`vmsize` 零增长（`129,892,352 B`），驱动统一 `-Oz -fno-jump-tables -mgeneral-regs-only`、零浮点/SIMD、零 `__cstring` 增量，自定义虚表 PAC 分散子同步必须计入 `__DATA_CONST` 重定位偏移（`+0xa88000`）。
- **`cdevsw` 槽位复用**：新 `/dev/rk*` 字符设备不再新增 `cdevsw` 主设备号，而是挂载至既有主设备号的 `minor = 1`（如 `0x3e:1`、`0x3d:1`、`0x3c:1`、`0x3b:1`），并登记至 `Rk3588NocQos` 64 位 Dual-Arena（Arena 0 `0x31400000` / Arena 1 `0x31500000+` / 独立汇总页 `0x314d0000`）。
- **Root ADT 注入**：`scripts/inject-sequoia-root-adt.py` 校验 `xsys` IM4P 并注入 `/chosen/root-snapshot-name` 与 208 字节凭据。

## Package Tier Classification (48 `Rk3588*`/Core + 57 `Firefly*` Apps)

详见顶层 `.agent/consolidation-plan.md`：
- **Tier 1 — Core OS & Connectivity Drivers (14)**: `Mali`, `Rk3588Emmc`, `Rk3588Display`, `Rk3588VopDirect`, `Rk3588UsbAdb`, `Rk3588Hid`, `Rk3588Gmac1`, `Rk3588Audio`, `Rk3588Sensors`, `Rk3588Dvfs`, `Rk3588Trng`, `Rk3588UsbHost`, `Rk3588Wireless`, `Rk3588Net`。
- **Tier 2 — Hardware Accelerators & Media Engines (11)**: `Rk3588Npu`, `Rk3588Rga`, `Rk3588Rga2`, `Rk3588Vpu`, `Rk3588Jpegd`, `Rk3588Dma`, `Rk3588Iep`, `Rk3588Venc`, `Rk3588Vdec`, `Rk3588Av1d`, `Rk3588Vdpu121`。
- **Tier 3 — Extended SoC Peripherals & 64-Bit Telemetry/Audit Drivers (23)**: `Rk3588PcieSata`, `Rk3588Sdmmc`, `Rk3588Spdif`, `Rk3588TypecDp`, `Rk3588CameraVi`, `Rk3588BoardIo`, `Rk3588SysFabric`, `Rk3588NocQos`, `Rk3588IommuCru`, `Rk3588PmuCru`, `Rk3588GicPinPhy`, `Rk3588EmmcPhyGrf`, `Rk3588SramCpuTopo`, `Rk3588VoDphyClk`, `Rk3588VopUsbDisp`, `Rk3588GpuAudSpi`, `Rk3588PvtmCodecCap`, `Rk3588MipiDispVi64`, `Rk3588UsbSysBus64`, `Rk3588PhpAudPwr64`, `Rk3588CruPllClk64`, `Rk3588PinNocDdr64`, `Rk3588GicTmrWdt64`。
- **Tier 4 — Native Aqua Apps (57)**: 核心实用端（`FireflyPlayer`, `FireflyWireless`, `FireflyMonitor`, `FireflyControlDeck`, `FireflyAudioStudio`, `FireflyVision`, `FireflyMediaForge` 等）与面向框架/驱动覆盖回归的 `Firefly*Studio` 套件（最新为 Probe 275 `FireflyGicTmr64Studio`）。
- **Legacy / Shared Shims**: `Evb10*`、`KeyStoreProbe.cpp`、`LegacyDisplayProbe.cpp`、`LinkStubs.c`、`Rk3588DvfsBoard.cpp`。

## Pending Integration
- 收敛 `../build/sequoia-xnu/` 与 `../build/sequoia-metal/` 构建脚本至声明式配置（`board.toml` / `porting.toml`）。
- 为 `Rk3588UsbHost` 增加 `IOBlockStorageDevice` 支持以实现 Finder 自动挂载。

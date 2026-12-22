# RK3588 Firefly macOS Sequoia Port — Agent Handover Index

Bare-metal **macOS Sequoia 15.8.3 (24H241)** porting workspace for the **Firefly ROC-RK3588S-PC V12** (RK3588S, 8 GiB LPDDR4x with `4064 MiB` high RAM bank, 64 GiB eMMC, no SPI NOR).

## Permanent Dual Standing Directives (强制双铁律)

1. **铁律一（零手动物理重启）：`尽量不要我进行手动重启操作`**
   - 全流程（编译、打包、Safe Linux 刷盘、ADB 自愈、回归测试）必须 100% 远程免物理按键闭环，严禁依赖人工按 `RESET` 键或拔插电源（已连续达成 206+ 次免物理重启刷写与冷启动）。
   - 严禁触碰 DTS 中 `status = "disabled"` 或 TrustZone/EL3 防火墙保护的 IP 块（`crypto@fe370000`、`dfi@fe060000`、`decompress@fea80000`、`vepu@fdb50000`、`dsi1`、`hdcp0/1`）。
   - 新驱动强制采用 **Lazy `ioctl` Bring-up** 与 `kernel_map` 映射（`0 B` `g_io_map` 占用），Safe Linux 探测前必须先打开 `/dev/watchdog` 并严禁挂载 `mmcblk0p7`。
2. **铁律二（仓库卫生治理）：`注意进行仓库文件的管理，不要东西乱放`**
   - 严守根目录白名单（`ALLOWED_ROOT_ITEMS`），临时文件仅允许写入 `.agent-tmp/run-XXXXXX`（退出即销毁），宿主机 `/tmp` 与源码树严禁残留 `*.bak*`、`__pycache__` 或散落脚本。
   - **文档收敛规范**：严禁将同一段长 Probe 流水账重复复制到全部 6 份 `.agent/` 文件中。日常更新仅向 `.agent/progress-and-todos.md` 追加简明单行摘要（完整历史详见 `.agent/history-probes.md`）；仅当架构、工作流或子仓边界发生变化时，再更新对应专责文档。

## Document Map

| File | Responsibility |
| --- | --- |
| `.agent/README.md` | 总览入口、双铁律、目录地图、当前状态快照与命令速览 |
| `.agent/architecture.md` | 启动链、Soft-PAuth、显示/GPU/音视频/编解码/无线/网络及 64 位 Dual-Arena `/dev/rk*` 架构 |
| `.agent/workflows.md` | 免手动重启恢复策略、Safe Linux 安全刷盘、UEFI/用户态编译、`./firefly.sh` 与诊断指南 |
| `.agent/progress-and-todos.md` | 浓缩里程碑总表、Probe 275 收口清单与优先级 TODO |
| `.agent/consolidation-plan.md` | 代码包分层收敛方案（57 应用 + 48 驱动包）与磁盘空间盘点清理清单 |
| `.agent/history-probes.md` | Probes 1–274 完整历史技术归档（只追加/只读参考，不重复拷贝到其他文档） |
| `platform/.agent/README.md` | `platform/`（原 `UniXNU-firefly/`）驱动/应用分层边界、内核零膨胀与 PAC 虚表对齐规范 |
| `firmware/.agent/README.md` | `firmware/`（原 `uefi-firefly/`）启动器、`Vop2Dxe` 覆盖、BootWdt 与 Low-4G carveout 规范 |
| `docs/TREE.md` | 完整仓库目录树与命名规范手册 |

## Current Status Snapshot (2026-12-23)

- **最新已收官推送基线（Probe 274，`origin/main` `626455c`）**：
  - macOS Sequoia 15.8.3 (`24H241`) 裸机自主冷启动至 UID 501 Aqua 桌面，Mali-G610 800 MHz Vulkan 1.4.354 / Metal、VOP2 1080p60 双平面直出 + 硬件光标、4K/HDR10 三编解码 + 系统级 `AVFoundation`/`VideoToolbox`、ES8388 CoreAudio HAL、RTL8821CU 双频 Wi-Fi/BLE、`utun0` TLS 1.3 网络全通。
  - 已完成 **37/37** `/dev/rk*` 字符设备、**39/39** `sysctl` 域、**56 款** `arm64e` (`PAC00`) 原生 Aqua 应用、**168 个**零重叠系统框架、**92/92** 冷启动回归 `FAILS=0`、连续 **206 次**零手动重启。
- **当前进行中（Probe 275 — 收尾中）**：
  - 内核 `24H241-soft-pauth-apfs-v275.macho`（`129,892,352 B` 零膨胀，新增第 38 个驱动 `Rk3588GicTmrWdt64` -> `/dev/rkgictmr64`、40th `sysctl debug.firefly_gictmr64`）、第 57 款应用 `FireflyGicTmr64Studio.app`（累计 172 框架）、`sequoia-probe-275.img`（148 MiB）及 `scripts/device-verify.sh`（94/94）均已就绪。
  - `FireflyGicTmr64Studio.mm` 画布绘制的 Probe 274 残留文案已修复；待在宿主机重编 `FireflyGicTmr64Studio`、重打包刷机复拍截图、采集 94/94 脱敏日志并推送 `origin/main`。

## Workspace Layout

| Path | Role | VCS |
| --- | --- | --- |
| `firefly.sh`, `Makefile`, `scripts/` | 统一零残留工程工具链（`scripts/{lib,build,device,ops}/`） | Tracked |
| `docs/` | 仓库目录树规范（`TREE.md`）与历史移植设计文档（`unixnu-port.md`） | Tracked |
| `firmware/` | Firefly `edk2-rk3588` 平台、`Vop2Dxe` 本地覆盖、DarwinBoot 补丁与 `BootWdt`（原 `uefi-firefly/`） | Git |
| `platform/` | 板级 DTS、分层驱动（`drivers/{core,accelerators,telemetry,legacy}/`）、原生 Aqua 应用（`apps/{core,studios}/`）与 ADT 注入器（原 `UniXNU-firefly/`） | Git |
| `tools/` | `pauth/`、`launcher/`、`serial/`（UART2 控板）与 `recovery/`（Safe Linux 救援） | Tracked |
| `patches/` | 宿主机工具链兼容补丁 | Tracked |
| `build/` | 非跟踪构建工作区（`sequoia-xnu/`、`sequoia-metal/`） | Untracked |
| `inputs/` | Apple Sequoia 15.8.3 原始参考输入（30G，严禁提交） | Untracked |
| `refs/` | 只读上游参考仓（2.0G，严禁修改 `refs/edk2-rk3588`） | Untracked |
| `inventory/` | 实机证据库：`logs/`、`screenshots/`、`hardware/`、`INDEX.md`、`SHA256SUMS`（166M） | Untracked |

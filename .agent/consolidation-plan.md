# Consolidation Plan — Packages, Scripts & Disk Footprint (2026-12-23)

> 本方案遵循仓库两项永久工程铁律：**`尽量不要我进行手动重启操作`** 与 **`注意进行仓库文件的管理，不要东西乱放`**。所有清理与重构建议均分级标注风险，**未经确认绝不自动删除原始 Apple `inputs/` 或活跃源码**。

---

## 1. Documentation Consolidation (已完成)

### 收敛前问题
- 原 6 份 `.agent/` 文件合计 **~1.80 MB**（每份 274–343 KB），加根目录 `README.md`（73 KB），每次 Probe 都在全部文件重复粘贴同一段 4–6 KB 流水账。

### 收敛后结构与纪律
- 完整 Probes 1–274 历史已无损归档至单一文件 **`.agent/history-probes.md`**（只读历史账本，不跨文件复制）。
- 6 份 `.agent/` 主文件与根 `README.md` 回归专责、大幅瘦身（主文档总计压缩 >95%），且全部 6 份文件均保留双铁律校验关键字。
- **后续防膨胀规则**：新 Probe 收官时，仅向 `.agent/progress-and-todos.md` 里程碑表追加 1 行摘要；详细参数记入 `inventory/INDEX.md` 与 `inventory/SHA256SUMS`（如需长篇技术备忘再追加至 `.agent/history-probes.md`），严禁 6 文件全量复制粘贴。

---

## 2. Package & Script Consolidation (`UniXNU-firefly/package/` & `scripts/`)

当前 `UniXNU-firefly/package/` 包含 **48 个 `Rk3588*`/驱动目录** + **57 个 `Firefly*` 应用目录** + **6 个 `Evb10*` 历史兼容目录/文件**；`scripts/build-userland.sh` 达 **150 KB / 1,852 行**，单次全量构建与打包成本持续膨胀。建议按以下四层收敛：

| Tier | Category | Count | Representative Packages | Consolidation Action |
| --- | --- | --- | --- | --- |
| **Tier 1** | Core OS & Connectivity Drivers | 14 | `Mali`, `Rk3588Emmc`, `Rk3588Display`, `Rk3588VopDirect`, `Rk3588UsbAdb`, `Rk3588Hid`, `Rk3588Gmac1`, `Rk3588Audio`, `Rk3588Sensors`, `Rk3588Dvfs`, `Rk3588Trng`, `Rk3588UsbHost`, `Rk3588Wireless`, `Rk3588Net` | **长期主线维护**：优先完善 U 盘 `IOBlockStorageDevice` 自动挂载、Wi-Fi STA 联网与系统稳定性 |
| **Tier 2** | Hardware Accelerators & Media | 11 | `Rk3588Npu`, `Rk3588Rga`, `Rk3588Rga2`, `Rk3588Vpu`, `Rk3588Jpegd`, `Rk3588Dma`, `Rk3588Iep`, `Rk3588Venc`, `Rk3588Vdec`, `Rk3588Av1d`, `Rk3588Vdpu121` | **稳定冻结维护**：已达 4K/HDR10 + 系统级 `AVFoundation` 闭环，保持零回归即可 |
| **Tier 3** | SoC Telemetry & 64-Bit Audit Drivers | 23 | `Rk3588PcieSata`, `Rk3588Sdmmc`, `Rk3588Spdif`, `Rk3588TypecDp`, `Rk3588CameraVi`, `Rk3588BoardIo`, `Rk3588SysFabric`, `Rk3588NocQos`, `Rk3588IommuCru`, `Rk3588PmuCru`, `Rk3588GicPinPhy`, `Rk3588EmmcPhyGrf`, `Rk3588SramCpuTopo`, `Rk3588VoDphyClk`, `Rk3588VopUsbDisp`, `Rk3588GpuAudSpi`, `Rk3588PvtmCodecCap`, `Rk3588MipiDispVi64`, `Rk3588UsbSysBus64`, `Rk3588PhpAudPwr64`, `Rk3588CruPllClk64`, `Rk3588PinNocDdr64`, `Rk3588GicTmrWdt64` | **冻结不再横向叠加**：38/38 `/dev/rk*` 已覆盖全片主要外设与只读总线审计，停止新增纯只读审计驱动 |
| **Tier 4A** | Core Utility Aqua Apps | 8 | `FireflyPlayer`, `FireflyWireless`, `FireflyMonitor`, `FireflyControlDeck`, `FireflyAudioStudio`, `FireflyVision`, `FireflyMediaForge`, `FireflyEdgeServer` | **纳入 `core` 构建档位**：保留作为系统核心展示与实用工具 |
| **Tier 4B** | Framework/Probe Coverage Studios | 49 | `FireflyBenchLab`, `FireflyReportStudio`, `FireflyVaultHub`, `FireflyNeuralForge`, `FireflySignalLab` .. `FireflyPinNoc64Studio`, `FireflyGicTmr64Studio` | **归档冻结，拆出 `studios` 可选档位**：停止逐 Probe 拷贝模板新增 Studio；将 `build-userland.sh` 抽离公共编译函数并拆分 `core` / `e2e` / `studios` 三个 profile |

### 脚本收敛成果（全部已完成）
1. **`scripts/build-userland.sh`（已完成）**：从 **150 KB / 1,852 行** 重构为数据驱动结构（**21 KB / 403 行**，体积缩减 **86%**），拆分 `core`（15 核心目标）/ `e2e`（17 驱动套件）/ `studios`（49 覆盖工作站）/ `all`（81 全量，同步修复原版 `all` 漏编 `firefly-gictmr64-e2e` 的缺陷）。
2. **`scripts/device-verify.sh`（已完成）**：新增 `--core` / `--core-start` / `--core-poll`（29/29 核心系统/网络/无线/音视频/编解码/加速器/Mali-G610 快速全功能回归），并去重 `reclaim_mem()`，100% 兼容原有 `--quick` 与 `--full`（94/94）。
3. **`scripts/manage-artifacts.sh`（已完成）**：已将 `arm64-fileset/24H241-soft-pauth-apfs-v*.macho` 纳入 SHA-256 自动记账与 `--keep N` 滚动裁剪（同时强制保护当前 `FROZEN_KERNEL_REL` 冻结内核）。

---

## 3. Disk Footprint Audit & Safe Reclamation Plan (清理后 ~53.3 GiB)

当前大体积目录占用明细（P0 清理后，物理磁盘已净释放 **~21+ GiB**）：
- `inputs/`: **30 GiB** (`macos-15.8.3/SharedSupport.dmg` 15G + `macos-15.8.3/ota` 15G + `macos-15.6.1` 187M)
- `build/`: **20 GiB**（原 24 GiB；已清理 `arm64-fileset/qemu-*` 与 12 个旧核）
- `refs/`: **2.0 GiB**（原 21 GiB；已清理 `refs/UniXNU/out/`）
- `uefi-firefly/`: **1.1 GiB**
- `inventory/`: **166 MiB**（59 张 PNG 85 MiB + 402 份日志 73 MiB）

### 分级清理记录与剩余可选清单

| Priority | Target Path | Reclaimable Size | Status / Risk | Notes |
| --- | --- | --- | --- | --- |
| **P0 — 已完成** | `refs/UniXNU/out/` (`firefly` 9.8G + `ipsw` 8.0G + `feeds` 815M) | **~18.6 GiB** | 已清理 | 只读上游参考仓旧阶段输出，macOS Sequoia 流水线零引用 |
| **P0 — 已完成** | `build/sequoia-xnu/arm64-fileset/qemu-*`（35 个早期 QEMU 调试目录） | **~3.29 GiB** | 已清理 | 早期 QEMU 调试残留，零活跃引用 |
| **P0 — 已完成** | `build/sequoia-xnu/arm64-fileset/24H241-soft-pauth-apfs-v*.macho`（裁剪 12 个旧核，保留最近 5 版 `v270/271/272/274/275`） | **~1.45 GiB** | 已清理 | 全部旧核哈希已先写入 `build/sequoia-xnu/SHA256SUMS` 与 `inventory/SHA256SUMS` |
| **P1 — 已完成** | `build/sequoia-xnu/qemu-24H241-stock` + 73 个旧 `package-1*.log` / `.pre-fastboot` | **~112 MiB** | 已清理 | 早期 QEMU 股票镜像与旧打包日志（零引用） |
| **P1 — 已完成** | `inputs/macos-15.6.1/`（187 MiB） | **~187 MiB** | 已清理 | 旧 15.6.1 参考输入（零引用），主线已全面切换至 `15.8.3 (24H241)` |
| **P2 — 评估/冷归档** | `inputs/macos-15.8.3/ota/`（15 GiB）或 `SharedSupport.dmg`（15 GiB）二选一外移备份 | **15–30 GiB** | 待确认（中风险） | 两者为同一 15.8.3 OTA 的打包与解包副本；若无需重建 APFS 根盘或重提 cryptex，建议仅保留一份或冷备至外部存储 |
| **保留不动** | `build/sequoia-xnu/toolchain` (4.5G)、`tree-sequoia-clean` (1.7G)、`build/sequoia-metal/` (7.1G)、`refs/edk2-rk3588` (1.7G)、`inventory/` (166M) | `0 B` | 保留 | 活跃构建、Metal/PanVK 交叉编译与历史证据库所需 |

> **P0 级（3 项）**与 `/tmp` 杂项已全部安全清理完毕，磁盘可用空间由 `126 GiB` 提升至 `147 GiB`。

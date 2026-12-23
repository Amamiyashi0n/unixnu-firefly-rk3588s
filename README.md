# UniXNU Firefly ROC-RK3588S-PC (macOS Sequoia 15.8.3 Port)

Bare-metal **macOS Sequoia 15.8.3 (24H241)** porting workspace for the **Firefly ROC-RK3588S-PC V12** (RK3588S, 8 GiB LPDDR4x with `4064 MiB` high RAM bank, 64 GiB eMMC, no SPI NOR).

## Current Status

- **最新完整收官里程碑（Probe 279 — EHCI1 480 Mbps 零 IAAD + 802.11ac VHT 256-QAM 物理性能释放）**：
  - 自主冷启动至完整 `UID 501` Aqua 桌面（`xnu-11417.140.69` 16 KiB ARM64e + 2,048 槽 Soft-PAuth 快路径 + 4×Cortex-A76 调度，`0` `armcpu` 警告），冻结零膨胀内核 `v279`（`129,892,352 B`，248 槽自定义虚表 PAC 对齐，`Rk3588Wireless` 集成 `EHCI1 @ 0xfc880000` 480 Mbps 高速异步引擎、零 IAAD 持久 3-QH Bulk 环、16 KiB 指针直传与 OHCI1 安全回退）。
  - 已完成 **38/38** `/dev/rk*` 64 位 Dual-Arena 驱动、**40/40** `sysctl` 遥测域、**57 款**原生 `arm64e` (`PAC00`) Aqua 工作站（`FireflyWireless.app` 顶栏已集成实时 STA 在线 HUD）、**172 个**零重叠系统框架、**94/94** 冷启动端到端回归 `FAILS=0`；**真实 5 GHz 802.11ac WPA2-PSK Wi-Fi STA (`firefly-wifi-sta`)** 集成 2-call 批处理 AES-128-CCM、WMM QoS、64 槽 Block-Ack 重排缓冲、纯 TCP ACK 合并与修正后的 `BB -> AGC -> AGC_BTG` 射频增益链及非 LDPC VHT 能力协商，信号强度提升 **`+29 dB`（`-48..-59 dBm`）**、锁定 **99.9%+ `VHT1SS MCS6–8`（256-QAM）**，实测公网 HTTPS 单流 **`1.90–2.24 MB/s` (`15.2–17.9 Mbps`)**、双流并发 **`2.01 MB/s` (`16.06 Mbps`)**、Cloudflare 5MB **`1.32 MB/s` (`10.58 Mbps`, `3.78 s`)**、实时 PHY 峰值 **`20.06 Mbps`**、网关延迟 **`min 1.83–2.07 ms`**（较 Probe 277 基线再提速 **6–8×**，`0` USB/MIC/CRC/TX 错误，`0` TCP RTO），连续 **220+ 次**免手动物理按键在线刷盘与冷启动。
  - 全仓已按 [`docs/TREE.md`](docs/TREE.md) 完成结构重构与 P0/P1 冗余清理（净释放 ~21+ GiB），下一阶段转入实用能力增强（U 盘 `IOBlockStorageDevice` 自动挂载、80 MHz 固件 IQK 与图形配网）。

## Core Capabilities Matrix

| Subsystem | Status | Highlights |
| --- | --- | --- |
| **Boot & Soft-PAuth** | Verified | U-Boot `extlinux` -> `edk2-rk3588` -> DarwinBoot -> XNU 16 KiB ARM64e；EL0 `LDRAA`/`DIT` 快路径；`< 0.35 s` ARM PSCI 复位 |
| **Display & GPU** | Verified | VOP2 1080p60 双平面直出（`Esmart2` + `Esmart3` 60 Hz 硬光标）；Mali-G610 800 MHz PanVK Vulkan 1.4.354 (`2,617 FPS`) & Metal-over-Vulkan |
| **4K & HDR10 Video** | Verified | 双核 `VEPU580` 4K H.264/HEVC 编码、双核 `VDPU381` 4K 8-bit/`Main10` 解码、`VPU981` 4K 8/10-bit AV1 解码；系统级 `FireflyVideoCodec.bundle` + `AVFoundation` + 零拷贝 `'420v'`/`'x420'` ACES 渲染 (`87–112 FPS`) |
| **AI / 2D / DMA / JPEG** | Verified | 3 核 6 TOPS `RKNPU` (`48.8 GOPS`)、双核 `RGA3` (`15.2 GB/s`) + `RGA2` + `IEPv2`、4 核 `VEPU121` + `VDPU720` JPEG、双 `PL330` 16 通道 DMA + 64 槽 `HWSPINLOCK` + 5 岛 25 环 `PVTMv2` |
| **Audio / Power / Sensors** | Verified | `ES8388` `I2S0` 48 kHz 双设备 CoreAudio HAL (`FireflyAudio.driver`)、3 丛集 CPU+DSU DVFS (`~802 mW` 桌面空闲)、7 路 TSADC + PWM11 风扇 + HYM8563 RTC + 8 路 SARADCv2 + 非安全 OTPC + `TRNGv1` |
| **Storage, USB & Network** | Verified | `273 MiB/s` ADMA2 eMMC + 密封 APFS ROSV；Type-C ADB (`2207:0006`)；`OHCI0/1` USB Hub 键鼠；`xHCI 1.10` + `EHCI0`；`en0` RTL8211F-VD 千兆网；`RTL8821CU` 2.4/5 GHz **原生 Wi-Fi STA 联网**（`firefly-wifi-sta`：WPA2-PSK 4-Way + AES-CCMP-128 + DHCPv4 + ARP + `utun` + 全局 DNS，零 SLIRP 实测公网 HTTPS `HTTP/2 200`）+ BT 4.2 BLE；`utun0` 零 `sudo` SLIRP 备用网关 (`59.5 Mbps`) |
| **64-Bit `/dev/rk*` Matrix** | Verified | 双物理竞技场（Arena 0 `0x31400000` + Arena 1 `0x31500000+` + 独立汇总页 `0x314d0000`），`cdevsw` 次设备复用，100% 支持 POSIX `poll`/`select`/`SIGIO`/`*at()`/`iovec`、Darwin `kqueue`/GCD/Mach VM 与双向 16 KiB RW `d_mmap` |

## Standing Engineering Rules & Modular Toolkit (`./firefly.sh` / `Makefile`)

本仓库严格执行两项永久工程铁律（由 `./firefly.sh doctor` 强制校验）：
1. **尽量不要我进行手动重启操作**：全程免物理按键远程刷盘、冷启动与 ADB 自愈（`0` 次手动物理重启）。
2. **注意进行仓库文件的管理，不要东西乱放**：严守根目录白名单（`ALLOWED_ROOT_ITEMS`）、`.agent-tmp/run-XXXXXX` 退出即销毁与宿主机 `/tmp` 零残留规范。

### 常用命令
- `./firefly.sh doctor`（或 `make doctor`）：16 项仓库卫生、双铁律、DTB 安全、冻结内核与在线设备体检
- `./firefly.sh status`（或 `make status`）：查看开发板在线状态（ADB / UART / Rockusb）与系统遥测
- `./firefly.sh build-userland [core|e2e|studios|all|<target>]`：零残留交叉编译并签名 `arm64e` (`PAC00`) 应用与工具（`core` 档位仅编 15 个核心系统/工具目标）
- `./firefly.sh pack [PROBE_ID]`：打包可启动 148 MiB GPT/UEFI/APFS 探测镜像
- `./firefly.sh flash [--flash-only|--wait-boot] [IMG]`：零手动物理重启两阶段在线刷盘
- `./firefly.sh heal-adb`：零重启单步 `SETCONFIGURATION(0)` + UART2 自愈 USB ADB
- `./firefly.sh net --start|--stop|--status|--bench`：管理宿主机零 `sudo` SLIRP 网关并实测 TLS 1.3 HTTPS
- `./firefly.sh verify --quick|--core|--full`：执行快速冒烟、29/29 核心功能回归或 94/94 全量回归（均支持 `-start`/`-poll`）
- `./firefly.sh prune [--keep 5]`：记账 `SHA256SUMS` 并清理历史冗余镜像与杂项
- `./firefly.sh sync-git --check|--push "<msg>"`：隐私零泄漏审计、16 项体检与远端同步推送

## Repository Layout

| Directory | Description |
| --- | --- |
| `firefly.sh`, `Makefile`, `scripts/` | 统一零残留工程工具链（`scripts/{lib,build,device,ops}/`） |
| `docs/` | 仓库目录树规范（[`docs/TREE.md`](docs/TREE.md)）与早期移植设计文档（[`docs/unixnu-port.md`](docs/unixnu-port.md)） |
| `firmware/` | Firefly `edk2-rk3588` UEFI 平台、ARM64 Image 启动器、DarwinBoot 补丁与 `Vop2Dxe` 本地覆盖（原 `uefi-firefly/`） |
| `platform/` | 板级 DTS、48 个核心/加速器/审计驱动（`drivers/{core,accelerators,telemetry,legacy}/`）、57 个原生 Aqua 应用（`apps/{core,studios}/`）与 ADT 注入器（原 `UniXNU-firefly/`） |
| `tools/` | 底层工具集：`pauth/`（Soft-PAuth）、`launcher/`、`serial/`（UART2 控板）、`recovery/`（Safe Linux 救援） |
| `patches/` | 宿主机工具链兼容补丁 |
| `.agent/` | 交接架构、运维工作流、进度与收敛方案（完整 Probes 1–274 历史归档见 [`.agent/history-probes.md`](.agent/history-probes.md)） |
| `inventory/` | 实机硬件证据库：`logs/`、`screenshots/`、`hardware/`、`INDEX.md` 与 `SHA256SUMS` |

更多架构细节、运维流程与代码/磁盘收敛方案请查阅 [`.agent/README.md`](.agent/README.md)、[`.agent/architecture.md`](.agent/architecture.md)、[`.agent/workflows.md`](.agent/workflows.md)、[`.agent/progress-and-todos.md`](.agent/progress-and-todos.md) 与 [`.agent/consolidation-plan.md`](.agent/consolidation-plan.md)。

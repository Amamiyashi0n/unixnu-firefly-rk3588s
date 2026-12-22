# Repository Directory Tree & Naming Specification

本仓库遵循统一的小写连字符顶层目录规范与职责分层架构，严守根目录白名单（`ALLOWED_ROOT_ITEMS`）与双铁律（`尽量不要我进行手动重启操作`、`注意进行仓库文件的管理，不要东西乱放`）。

```text
rk3588-firefly/
├── README.md                         # 项目总览、核心能力矩阵与命令入口
├── Makefile                          # Make 快捷目标封装
├── firefly.sh                        # 统一模块化 CLI 分发入口
├── .gitignore                        # 仓库防杂物忽略规则
│
├── .agent/                           # Agent 交接体系（强制记录双铁律）
│   ├── README.md                     # 交接总入口与最新状态快照
│   ├── architecture.md               # 启动链、Soft-PAuth、显示/GPU/音视频与 Dual-Arena 架构
│   ├── workflows.md                  # 零手动重启恢复规范、编译刷盘与诊断指南
│   ├── progress-and-todos.md         # 浓缩里程碑总表与当前优先级 TODO
│   ├── consolidation-plan.md         # 代码包分层、脚本重构与磁盘回收方案
│   └── history-probes.md             # Probes 1–274 完整历史归档（单点留档）
│
├── docs/                             # 项目设计文档与结构索引
│   ├── TREE.md                       # 本文件：仓库目录树与命名规范
│   └── unixnu-port.md                # 早期移植设计参考文档（原 UNIXNU-PORT.md）
│
├── firmware/                         # UEFI 固件平台（原 uefi-firefly/）
│   ├── .agent/README.md              # UEFI 子仓规则与 Low-4G 内存约束
│   ├── UniXNUFirefly/                # 平台 DSC/FDF、Entropy、BootWdt、RamDisk、DarwinBoot 补丁
│   ├── Silicon/Rockchip/Drivers/     # 本地 PACKAGES_PATH 覆盖（Vop2Dxe 等）
│   ├── build.sh, env.sh, tools/      # 固件构建与 ARM64 Image 启动器封装
│   └── out/, build-*/                # 本地固件构建输出（git ignored）
│
├── platform/                         # RK3588S 板级驱动、应用与配置总仓（原 UniXNU-firefly/）
│   ├── .agent/README.md              # 板级子仓规则、内核零膨胀与 PAC 虚表对齐规范
│   ├── board.toml, porting.toml      # 板级描述与移植账本
│   ├── configs/, dts/, hal/          # 内核配置片段、firefly.dts、Audio HAL
│   ├── patches/                      # XNU 内核补丁集（patches/xnu/）
│   ├── scripts/                      # Sequoia Root ADT 注入器等板级脚本
│   ├── drivers/                      # 按分层归类的 53 个驱动目录
│   │   ├── core/                     # 14 个核心系统与连接驱动（Mali, Rk3588Emmc, Display, VopDirect, UsbAdb, Hid, Gmac1, Audio, Sensors, Dvfs, Trng, UsbHost, Wireless, Net）
│   │   ├── accelerators/             # 11 个硬件加速器（Npu, Rga, Rga2, Vpu, Jpegd, Dma, Iep, Venc, Vdec, Av1d, Vdpu121）
│   │   ├── telemetry/                # 23 个 SoC 拓扑与 64 位 Dual-Arena 审计驱动（NocQos .. GicTmrWdt64）
│   │   └── legacy/                   # 5 个 Evb10* 历史兼容驱动与共享桩文件
│   └── apps/                         # 57 个原生 arm64e (PAC00) macOS Sequoia Aqua 应用
│       ├── core/                     # 8 款核心实用 App（FireflyPlayer, Wireless, Monitor, ControlDeck, AudioStudio, Vision, MediaForge, EdgeServer）
│       └── studios/                  # 49 款框架/驱动覆盖演示 Studio（含 Probe 275 FireflyGicTmr64Studio）
│
├── scripts/                          # 模块化工程自动化脚本（由 firefly.sh 统一调用）
│   ├── lib/common.sh                 # 共享常量、冻结内核校验和、.agent-tmp 自动清理
│   ├── build/                        # 用户态交叉编译与镜像打包（build-userland.sh, pack-probe.sh）
│   ├── device/                       # 板端交互（device-flash/heal-adb/net/status/verify.sh, net-gateway.py）
│   └── ops/                          # 仓库治理（preflight.sh, manage-artifacts.sh, sync-git.sh）
│
├── tools/                            # 底层开发、串口与救援工具
│   ├── pauth/                        # Soft-PAuth 2,048 槽指令重写、PRF/QARMA5 与汇编快路径
│   ├── launcher/                     # ARM64 Image 启动器链接脚本与汇编
│   ├── serial/                       # UART2 (1.5 Mbps) 串口控板与阶段脚本
│   └── recovery/                     # Safe Linux 救援脚本（强制使用 /rk-kernel-no-userdata.dtb）
│
├── patches/                          # 宿主机编译工具链兼容补丁（GCC C23 bool 等）
│
├── inventory/                        # 实机硬件证据库（Untracked）
│   ├── INDEX.md                      # 证据总索引
│   ├── SHA256SUMS                    # 历史镜像、内核与证据 SHA-256 账本
│   ├── logs/                         # 402 份实机启动与回归日志
│   ├── screenshots/                  # 61 张 1080p HDMI0 Aqua 桌面截图
│   └── hardware/                     # 硬件清单、实机 DTS/DTB、内核配置与固件备份
│
├── build/                            # 本地构建工作区（Untracked: sequoia-xnu/, sequoia-metal/）
├── inputs/                           # Apple macOS Sequoia 15.8.3 原始参考输入（Untracked, 严禁提交）
└── refs/                             # 只读上游参考仓（Untracked: edk2-rk3588 等, 严禁修改）
```

## Naming Conventions

1. **顶层与功能分层目录**：统一使用简洁小写名词或 `kebab-case`（`firmware/`、`platform/`、`docs/`、`scripts/{lib,build,device,ops}/`、`tools/{pauth,launcher,serial,recovery}/`、`inventory/{logs,screenshots,hardware}/`）。
2. **驱动与应用模块目录**：位于 `platform/drivers/<tier>/` 与 `platform/apps/<tier>/` 下，保持 `PascalCase` 模块名与源码文件、macOS `.app` Bundle 及 `cdhashes.json` 键名 1-to-1 对应（例如 `platform/drivers/core/Rk3588Emmc/`、`platform/apps/core/FireflyPlayer/`）。
3. **相对 `#include` 规范**：驱动与工作站之间的跨目录头文件引用均采用精确相对路径，且修改目录结构后必须确保 0 断裂引用。

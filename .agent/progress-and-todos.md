# Progress, Milestones & Prioritized TODOs (as of 2026-12-23)

> **Permanent Dual Standing Directives:**
> 1. **零手动物理重启（`尽量不要我进行手动重启操作`）**：所有迭代保持 100% 免物理按键刷写、冷启动与自愈闭环（连续 206+ 次，`0` 次手动重启）。
> 2. **仓库卫生治理（`注意进行仓库文件的管理，不要东西乱放`）**：严守根目录白名单与零残留规范；历史 Probes 1–274 的完整逐轮记录已无损归档至 `.agent/history-probes.md`，本文件仅保留浓缩里程碑总表与当前活跃 TODO。

---

## 1. Consolidated Milestone Summary (Probes 1–275)

| Stage / Probes | Milestone Summary | Key Verified Metrics |
| --- | --- | --- |
| **Probes 1–61** | 裸机启动链与内核基线 | `xnu-11417.140.69` 16 KiB ARM64e + Soft-PAuth + `NativeEmmc` + 密封 APFS ROSV |
| **Probes 62–155** | 用户态、HDMI0 显示、ADB、千兆网卡、USB HID 与自主启动 | `Vop2Dxe` 1080p60、Type-C ADB (`2207:0006`)、`en0` RTL8211F-VD、USB Hub HID、VOP2 `Esmart2/3` 双平面直出 |
| **Probes 156–199** | Soft-PAuth 快路径、Mali-G610 800 MHz、CoreAudio、DVFS、TRNG 与 USB3 | EL0 `LDRAA`/`DIT` 快路径、PanVK 1.4.354 (`2,617 FPS`)、ES8388 双设备 HAL、3 丛集 DVFS、TRNGv1、xHCI 1.10、PSCI `<0.35 s` 复位 |
| **Probes 200–212** | 全片硬件加速器与 4K UHD 三编解码管线 | 3 核 RKNPU (`48.8 GOPS`)、2×RGA3、RGA2+RKTIMER、4×VEPU121/VDPU720 JPEG、2×PL330 DMA+PVTM、IEPv2、4K H.264/HEVC/AV1 比特精确编解码与零拷贝 `'420v'` 送显 |
| **Probes 213–218** | 10-Bit HDR10、系统级 AVFoundation 与无线/桌面生态 | 4K HDR10 (`'x420'` `87.3–90.3 FPS` ACES)、系统级 `FireflyVideoCodec.bundle`、`FireflyPlayer.app` (`1.69 ms` 同步)、`RTL8821CU` 2.4/5 GHz + BLE、`FireflyWireless.app` |
| **Probes 219–226** | 仓库治理、原生 `utun0` 网络栈与核心桌面套件 | `./firefly.sh` 16 项体检、20.89 GiB 冗余回收、`firefly-netd` TLS 1.3 (`59.5 Mbps`)、`FireflyMonitor`/`Vision`/`AudioStudio`/`MediaForge`/`ControlDeck`/`EdgeServer` |
| **Probes 227–262** | 全片 DTS 外设与 POSIX/kqueue/d_mmap 深化 | PCIe/SATA、SDMMC、SPDIF、Type-C DP、Camera VI、BoardIO、SysFabric、NoC QoS、19/19 IOMMU、28/28 PMU + 78 组 CRU；25/25 `/dev/rk*` 双向 16 KiB `d_mmap` + `kqueue` + 120 系统框架 |
| **Probes 263–269** | 满 32 位 (`0xffffffff`) `/dev/rk*` 收官 | 32/32 `/dev/rk*`、34 域 `sysctl`、51 款原生应用、148 系统框架、`0x314d0000` 独立汇总页、82/82 冷启动回归 `FAILS=0` |
| **Probes 270–274** | 64 位 Dual-Arena (`0x1fffffffffULL`) 与 `cdevsw` 次设备复用 | 突破 32 槽上限（Arena 0 `0x31400000` + Arena 1 `0x31500000+`）、零新 major 复用（`0x3e/0x3d/0x3c:1`）、**37/37** `/dev/rk*`、**39/39** `sysctl`、**56 款**应用、**168** 框架、**92/92** `FAILS=0`（已推 `origin/main` `626455c`） |
| **Probe 275 + Wi-Fi STA** | 第 38 路 `Rk3588GicTmrWdt64` (`/dev/rkgictmr64`, `0x3b:1`) + 第 57 款 `FireflyGicTmr64Studio.app` (172 框架) + 94/94 回归 + **真实 5 GHz WPA2-PSK Wi-Fi STA 联网 (`firefly-wifi-sta`)** | **38/38** `/dev/rk*`、**40/40** `sysctl`、**57 款**应用、**172** 框架、**94/94** `FAILS=0`；`RTL8821CU` 真实 5 GHz WPA2-PSK 4-Way 握手 + 软件 AES-CCMP-128 + DHCPv4 + ARP + 原生 `utun` + `SCDynamicStore` DNS 打通（零 SLIRP 实测公网 ICMP 0% 丢包、原生 DNS、HTTPS `HTTP/2 200`） |

> 完整逐轮技术参数、CDHash、SHA-256 与日志路径见 `.agent/history-probes.md`、`inventory/INDEX.md` 与 `inventory/SHA256SUMS`。

---

## 2. Immediate Action Items (下一阶段实用能力优先)

1. **U 盘 `IOBlockStorageDevice` 接入（Finder / DiskArbitration 自动挂载）**：
   - 将现有 `Rk3588UsbHost`（`/dev/usb_disk0`）向上桥接至 macOS `IOBlockStorageDevice` / `IOMedia`，支持外接 U 盘在 Finder 自动挂载读写。
2. **Wi-Fi STA 进阶体验（基础联网已打通）**：
   - `firefly-wifi-sta` 已打通真实 5 GHz/2.4 GHz WPA2-PSK 关联、DHCPv4、ARP、`utun` 数据面与 `SCDynamicStore` 全局 DNS；后续可补充自动重连、TKIP 组播解密（兼容混合加密路由器）及 `FireflyWireless.app` 图形连接入口。
3. **存储与构建收敛评估**：
   - 按 `.agent/consolidation-plan.md` 评估 `inputs/macos-15.8.3/` 中 `ota/` 与 `SharedSupport.dmg`（各 15 GiB）是否仅保留一份或冷备至外部存储。

---

## 3. Consolidated Medium-Term Priorities (收敛后的长期方向)

详见 `.agent/consolidation-plan.md`：

1. **停止无上限横向叠加演示包，转向核心实用能力收敛**：
   - 全仓已按 `docs/TREE.md` 重构完成（`firmware/`、`platform/drivers/{core,accelerators,telemetry,legacy}`、`platform/apps/{core,studios}`、`scripts/{lib,build,device,ops}`、`tools/{pauth,launcher,serial,recovery}`、`inventory/{logs,screenshots,hardware}`），`scripts/build/build-userland.sh` 与 `scripts/device/device-verify.sh` 均已拆分 `core` 档位。
2. **构建流水线与磁盘空间收敛**：
   - 按 `.agent/consolidation-plan.md` 的分级清理清单，分批评估回收 `refs/UniXNU/out/`（19 GiB 旧输出）与 `build/sequoia-xnu/arm64-fileset/qemu-*`（历史 QEMU 调试目录）等高冗余空间。
   - 逐步将 `build/sequoia-xnu/` + `build/sequoia-metal/` 独立构建流程收敛入 `UniXNU-firefly` 声明式配置（`board.toml` / `porting.toml`）。
3. **实用系统体验增强**：
   - 将 `Rk3588UsbHost` (`/dev/usb_disk0`) 接入 `IOBlockStorageDevice` 以支持 Finder / DiskArbitration 自动挂载 U 盘。
   - 探索真实可用 Wi-Fi STA 联网与实用桌面应用优化（替代重复新增纯框架探测 Studio）。

# Progress, Milestones & Prioritized TODOs (as of 2026-12-23)

> **Permanent Dual Standing Directives:**
> 1. **零手动物理重启（`尽量不要我进行手动重启操作`）**：所有迭代保持 100% 免物理按键刷写、冷启动与自愈闭环（连续 206+ 次，`0` 次手动重启）。
> 2. **仓库卫生治理（`注意进行仓库文件的管理，不要东西乱放`）**：严守根目录白名单与零残留规范；历史 Probes 1–274 的完整逐轮记录已无损归档至 `.agent/history-probes.md`，本文件仅保留浓缩里程碑总表与当前活跃 TODO。

---

## 1. Consolidated Milestone Summary (Probes 1–283)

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
| **Probe 275** | 第 38 路 `Rk3588GicTmrWdt64` (`/dev/rkgictmr64`, `0x3b:1`) + 第 57 款 `FireflyGicTmr64Studio.app` (172 框架) + 94/94 回归 | **38/38** `/dev/rk*`、**40/40** `sysctl`、**57 款**应用、**172** 框架、**94/94** `FAILS=0` |
| **Probe 276–277 (OHCI1 快路径 + 高速自动连网 Wi-Fi STA)** | 内核 `v277`（`129,892,352 B` 零膨胀 + 248 槽 PAC 对齐）：`Rk3588Wireless.cpp` OHCI 1.0a §5.2.7.1.2 `SF` 停表 + §6.4.2.5 空闲 ED 零等待快路径 + `FireflyHid` 礼让 + `cc=3` 翻转自动重试；`firefly-wifi-sta` 硬件 USB RX 聚合 (`0x0603`) + 实时速率遥测 + 开机免命令自动连网；`FireflyWireless.app` 顶栏 STA 状态集成 | 根除 OHCI1 锁死（实测 30 分钟连续在线 `0%` 丢包）；HTTPS 实测从 `44.4 KB/s` 暴涨 **7.4× 至 `330.1 KB/s` (`2.64 Mbps`, `0.768 s`)**，网关延迟 **`min 3.15 ms` / `avg 4.56 ms`**，`tx_errs=0`、`rx_mic_errs=0`、`rx_crc_errs=0`，`16/16` `./firefly.sh doctor` 全绿 |
| **Probe 278–279 (EHCI1 480 Mbps 零 IAAD + 802.11ac VHT 256-QAM 物理层全速释放)** | 冻结零膨胀内核 `v279`（`129,892,352 B` exact + 248 槽 PAC 对齐）：`Rk3588Wireless.cpp` 新增 `EHCI1 @ 0xfc880000` 480 Mbps 高速异步调度引擎 + 零 IAAD 持久 3-QH Bulk 环 + 16 KiB `FIREFLY_WL_IOC_PIPE_PTR` 指针直传 + 安全回退 OHCI1；`firefly-wifi-sta` 集成 2-call 批处理 CommonCrypto AES-128-CCM、802.11n/ac HT/VHT + WMM QoS + 64 槽 Block-Ack 重排缓冲（`40 ms` 超时 + `RCR BIT_ACF` 直收 BAR）、纯 TCP ACK 批量合并、修复 RTL8821C `rx_ldpc=false` VHT 能力位与 `MAC -> BB -> AGC -> AGC_BTG -> RF_A` 加载顺序及 `5 KiB / 256 µs` RX 聚合（`0x0805`） | 接收信号暴涨 **`+29 dB`（`-78..-81 dBm -> -48..-59 dBm`）**，解锁 **99.9%+ 802.11ac VHT1SS MCS6–8（`0x32–0x34`, 256-QAM）**；公网 HTTPS 吞吐再飙升 **6.1–6.8×**：单流镜像 **`1.90 MB/s` (`15.24 Mbps`，峰值 `2.24 MB/s` / `17.91 Mbps`)**、双流并发 **`2.01 MB/s` (`16.06 Mbps`)**、Cloudflare 5MB **`1.32 MB/s` (`10.58 Mbps`, `3.78 s`)**、实时 PHY 峰值 **`20.06 Mbps`**、网关延迟 **`min 1.83–2.07 ms`**；`26,904` 次 EHCI1 传输 `0` USB 错误、`0` MIC/CRC/TX 错误、`0` TCP RTO |
| **Probe 280 (EHCI1 全双工 8×16 KiB 硬件 RX Ring + 80 MHz VHT80 + FA 闭环 DIG 物理极限突破)** | 冻结零膨胀内核 `v280`（`129,892,352 B` exact + 248 槽 PAC 对齐）：`Rk3588Wireless.cpp` 在既有 `256 KiB` DMA 划区中新增 **8×16 KiB (`128 KiB`) 硬件链式 EHCI1 Bulk IN qTD 环**（`DTC=0` 硬件自动翻转 + `altNextQtd=nextQtd` 零 IAAD 哨兵尾回收 + 独立 `gRxMutex` 全双工解耦，新增 `FIREFLY_WL_IOC_RX_STREAM`/`RX_DEQ` ioctl）；`firefly-wifi-sta` 升级并发 `tx_worker_thread` 双工流水线、默认解锁 **80 MHz VHT80**（带 802.11ac Operating Mode Notification IE `id=199` + 5 GHz 纯 OFDM `RRSR=0x0150` + 固件 H2C Offload IQK 可选开关）、精准收敛 USB RX 聚合至 `0x1002`（`8 KiB / 512 µs` 严格 `< 16 KiB` EHCI qTD 根除跨 qTD 截断与 TCP 乱序）、集成 **EWMA RSSI + 2 秒周期 FA 闭环 DIG (`0x0c50`)** 消除 ADC 削波并降低基带 False Alarm `-97%`，同步提升 `utun` 1 MiB / TCP 512 KiB 缓冲 | 实测 **80 MHz VHT80 (`VHT1SS MCS6–7`, `rssi=-47..-51 dBm`)**：公网镜像 16 MiB 单流飙升至 **`3.87–5.54 MB/s` (`30.9–44.3 Mbps`, 最快 `3.03 s`，单流反超同 AP 下 Linux 宿主机参考速度 `4.95 MB/s`)**、4×8 MiB 并发达 **`3.81–5.47 MB/s` (`30.5–43.8 Mbps`, 实时 PHY RX 峰值 `60.36 Mbps` / `7.55 MB/s`)**、Cloudflare 5MB 达 **`1.71 MB/s` (`13.64 Mbps`, `2.93 s`)**、网关延迟 **`min 2.28–2.49 ms`**；`556 MB` 连续压测与冷启动验收保持 `0` USB 错误、`0` MIC 错误、`0` TX 错误、`0` TCP RTO，TCP 乱序降至 `0–2.2%`，`16/16` `./firefly.sh doctor` 全绿 |
| **Probe 281 (802.11ac A-MSDU + TX A-MPDU + 6 帧 USB TX 聚合 + 线性 TXAGC + FW IQK 满血物理释放)** | 沿用冻结零膨胀内核 `v280`（`129,892,352 B`），在 `firefly-wifi-sta` 中全面补齐剩余 802.11ac 物理层与 MAC/USB 加速特性：① 启用 **802.11ac A-MSDU inside A-MPDU 接收解聚合**（修正非 SPP CCMP AAD `0x0f` 掩码 + `8 KiB` AES-CCM 与 64 槽重排缓冲，每帧打包 2.06× IPv4 子帧，`crypto` 再降 `-26%`、`ba_reorders` 再降 `-39%`）；② 主动发起 TID 0 **TX A-MPDU (`ADDBA Request` -> `ACTIVE 64-MPDU`, `AGG_EN` + `SHORT_GI` + 独立单调 `tx_qos_seq`)** + 默认 **6 帧硬件 USB TX 聚合 (`txagg_max=6`)**；③ 扫频定位 5 GHz 80 MHz 功放非线性压缩并收敛 TXAGC 至线性甜点 **`0x26`** + 默认 1-tick **FW Offload IQK** (`fail_mask=0x00`) + 默认主 20 MHz 高 PSD 上行（`+6 dB` PSD，可选 `--tx-bw80`）与可选 **SU Beamformee (`--bfee`，实测 `+4 dB` 解锁 `VHT1SS MCS9` `433.3 Mbps`)**；④ 新增 **400 µs 纯 TCP ACK 微聚合窗口**（非 ACK 帧 `0 µs` 延迟） | 公网 16 MiB 单流 HTTPS 飙升至 **`4.12–7.25 MB/s` (`33.0–58.0 Mbps`, 最快 `2.31 s`，反超同 AP 宿主机单流 `4.95 MB/s` 达 `+46%` 并追平/反超宿主机 4 流并发上限 `7.15 MB/s`)**、4×8 MiB 并发达 **`5.34–5.63 MB/s` (`42.7–45.0 Mbps`, 4 流峰值和 `8.04 MB/s`)**、Cloudflare 5MB **`1.42–1.48 MB/s`**；纯局域网 RX 提升 `+27%` 至 **`2.84 MB/s`**、纯局域网 TX 从 `645 KB/s` 飙升至 **`0.97–1.41 MB/s`（80 MHz 主信道 TX，`+50–119%`；20 MHz 模式达 `2.56 MB/s` / `20.5 Mbps`）**、4 并发 TX **`1.67 MB/s`**；网关/`1.1.1.1` Ping **`min 2.11 ms` / `2.14 ms` (`0%` 丢包)**；冷启动零参数验收 **`0` USB 错误、`0` MIC 错误、`0` CRC 错误**，`16/16` `./firefly.sh doctor` 全绿 |
| **Probe 282 (P0 驱动缺口全项收敛：Wi-Fi LaunchDaemon 开机自连 + HYM8563 RTC 双向自动校时 + `FireflyWireless.app` 交互配网)** | 冻结零段膨胀内核 `v282`（`129,892,352 B` exact + 248 槽 PAC 对齐）：① `Rk3588Sensors.cpp` 新增纯整数 `HYM8563@0x51` 硬件 RTC 自动回写（当 XNU NTP/壁钟有效且与硬件 RTC 偏差 `> 5 s` 或 `VL=1` 时自动通过 I2C2 回写精确 UTC 并清除 `VL` 位，跨冷重启持久化）；② 新增 `/Library/LaunchDaemons/org.unixnu.firefly.wifista.plist`（`KeepAlive.PathState` 监听 `/private/etc/firefly-wifi.conf`）并加固 `firefly-wifi-sta`（`flock` 单实例锁、冷启动 30 s 等待 `/dev/rkwireless` 就绪、`SIGHUP` 热重载及 UID 501 安全 IPC）；③ `FireflyWireless.app` 升级为 STA 在线感知模式（打开不中断既有 EHCI1 连接）并内置图形化 SSID/密码配网与断连控制栏（点击 AP 列表自动填充） | 实机零手动重启冷启动验收：① 无人工干预开机自动由 `launchd` 拉起 `org.unixnu.firefly.wifista`（`runs=1`, `0` 退出），`utun1` `80 MHz VHT80` 自动上线、`sc_dns_ok=1`、`1.1.1.1` Ping `min 2.64 ms`（`0%` 丢包）、公网 16 MiB 单流 HTTPS **`3.98 MB/s` (`31.8 Mbps`)**、`0` USB/MIC/CRC/TX 错误；② `HYM8563` 硬件 RTC 自动同步至精确 UTC 并在二次冷重启后零偏差持久化（开机第 0 秒即精确 UTC）；③ `verify --quick` 与 `16/16` `./firefly.sh doctor` 全绿 |
| **Probe 283 (深度驱动扫描收敛：HDMI0 数字音频 `PD_VO1` 硅片位修复 + EHCI1 480M Wi-Fi/BT4.2 双模同启与零断网并发 BLE 扫描)** | 冻结零段膨胀内核 `v283`（`129,892,352 B` exact + 248 槽 PAC 对齐）：① 修复 `Rk3588Audio.cpp` 中潜伏的 `kPdVo1Repair` 电源域校验位缺陷（原 `1u << 13` 误指 `PD_FEC`，修正为 `PMU_REPAIR_STATUS` `bit 18` `PD_VO1`），并在 `pack-probe.sh` 为 `unixnu.toml` 默认注入 `firefly-hdmi-audio=1`，首次打通 `I2S5_8CH` + `DW-HDMI-QP` 48 kHz 2ch LPCM HDMI0 数字音频；② 升级 `firefly-wifi-sta` 开机自举 **BT 4.2 Realtek EPATCH 固件 (`0x75b8/0xf098`, `34.9 KiB`)** 并与 80 MHz Wi-Fi STA 同帧上报至 `debug.firefly_wireless`；③ 新增 `firefly-wireless-bench --bt-only` 无扰并发 BLE 扫描与 `FireflyWireless.app` 在线并发 BLE 扫描，并为 `firefly-wireless-bench`/`firefly-wifi-scan` 退出增加 `SIGHUP` 自动拉回 Wi-Fi STA | 实机零手动重启冷启动验收：① `Evb10Audio` 首次报 **`HdmiAudioActive = Yes`**、`DW-HDMI-QP` 从 DVI 切至 HDMI 音频封包模式（`link=0x0`, `ACR N=6144 CTS=148500`）、VOP2 1080p60 直扫零掉帧、`firefly-audio-bench` 全绿（`underruns=0`, `overruns=0`）；② 冷启即实现 **`bt=[ready:1, fw:0x75b8_f098]` 与 `wifi=[ready:1, 80 MHz VHT80]` 双模同启**；③ 在线并发 BLE 扫描捕获 **192–204 条广播 / 32 个 BLE 设备** 全程 Wi-Fi `0` 断连、`1.1.1.1` Ping `min 2.45 ms`（`0%` 丢包）、公网 16 MiB 单流 HTTPS 刷新至 **`7.73 MB/s` (`61.86 Mbps`, `2.17 s`)**、`0` USB 错误、`16/16` `./firefly.sh doctor` 全绿 |

> 完整逐轮技术参数、CDHash、SHA-256 与日志路径见 `.agent/history-probes.md`、`inventory/INDEX.md` 与 `inventory/SHA256SUMS`。

---

## 2. Immediate Action Items (下一阶段实用能力优先)

1. **U 盘 `IOBlockStorageDevice` 接入（Finder / DiskArbitration 自动挂载）**：
   - 将现有 `Rk3588UsbHost`（`/dev/usb_disk0`）向上桥接至 macOS `IOBlockStorageDevice` / `IOMedia`，支持外接 U 盘在 Finder 自动挂载读写（待连接实体 U 盘后实机验证）。
2. **MicroSD / PCIe-SATA 块设备桥接与原生网络面板注册（P1/P2）**：
   - HDMI0 数字音频（`I2S5_8CH` + `DW-HDMI-QP`）与 BT 4.2 + 80 MHz Wi-Fi EHCI1 双模并发已全部打通；后续可按需将 MicroSD（`Rk3588Sdmmc`）与 M.2 PCIe/SATA（`Rk3588PcieSata`）升级为原生 `IOBlockStorageDevice`，或为 `en0` 封装 `IOEthernetController` 以接入 macOS 系统设置网络面板。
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

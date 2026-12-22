# Architecture Overview

> **Standing Invariants:**
> 1. **Zero Manual Physical Resets (`尽量不要我进行手动重启操作`)**：所有驱动、`< 4 GiB` DMA carveout（`kernel_map` 映射，`0 B` `g_io_map`）、Lazy `ioctl` 初始化、`dw_wdt` 看门狗、`< 0.35 s` ARM PSCI `SYSTEM_RESET`（`/sbin/reboot -n -q`）及单步 `USBDEVFS_SETCONFIGURATION=0` 恢复机制均以 100% 免人工物理重启为前提设计。
> 2. **Repository Hygiene (`注意进行仓库文件的管理，不要东西乱放`)**：驱动归口 `platform/drivers/{core,accelerators,telemetry,legacy}/`，应用归口 `platform/apps/{core,studios}/`，脚本归口 `scripts/{lib,build,device,ops}/`，日志与截图归口 `inventory/{logs,screenshots,hardware}/`；本文件只维护技术架构，各 Probe 历史明细见 `.agent/history-probes.md`。

---

## 1. Boot Chain (No SPI NOR)

```text
BootROM -> eMMC idblock (SPL v1.13 / BL31 v1.44 / OP-TEE v1.15 / DDR v1.15)
        -> Stock U-Boot (autonomous extlinux.conf on eMMC p3 /boot, 238 MiB ext4)
        -> ARM64 Image launcher (/boot/uefi-sequoia-fileset.img) + contiguous /boot/sequoia-probe.img (~520 ms load)
        -> edk2-rk3588 + UniXNUFirefly (EL2 -> EL1, TRNGv1 boot-seed, UniXNURamDiskDxe, BootWdt)
        -> DarwinBoot (macOS 15 ARM64e fileset + PAuth handoff)
        -> XNU 16 KiB ARM64e (xnu-11417.140.69 + 24H241 kexts + Palette/PRF Soft-PAuth)
        -> Sealed APFS ROSV (eMMC p7 SHNGROOT) -> /sbin/launchd -> WindowServer -> UID 501 Aqua Desktop
```

---

## 2. Core Platform Subsystems

### Software Pointer Authentication (Soft-PAuth) & big.LITTLE Scheduling
- RK3588S Cortex-A76/A55 无硬件 `FEAT_PAuth`。`tools/pauth/` 实现 2,048 槽 `UDF #0xe800..0xefff` 调色板、9 指令 keyed PRF（`FIREFLY_XNU_SOFT_FAST`，QARMA5 回退）与 64B 零全帧 EL1 汇编快路径（覆盖 94.7% 内核 PAC 点）。
- `_firefly_soft_pauth_el0_vector`（`tools/pauth/xnu-soft-vectors.S`）加速 EL0 `retaa`/`retab`、`braa`/`blraa`、`pacia`/`autda`/`xpaci`、`ldraa`/`ldrab`（112 B 子帧 + `AT S1E0R` + `_pmap_valid_address`/`_phystokv`，兼容 RK3588S `0xf0000000..0xffffffff` MMIO 空洞与 `4064 MiB` 高位内存）及 ARMv8.4/8.5 `DIT`/`UAO`/`TCO`/`SSBS`/`SB`。
- `rk3588-slow-cores.patch`（`sched-slowcpus=240`）将交互线程调度至 4x Cortex-A76 大核；`armcpu-smp-step-guard.patch` 防止二次覆写已上线副核。
- **内核零段膨胀铁律**：预链接内核体积与全段 VA/`vmsize` 锁定零增长（`129,892,352 B`），驱动使用 `-Oz -fno-jump-tables -mgeneral-regs-only`，零浮点/SIMD、零 `__cstring` 增量，且必须对齐自定义虚表 PAC 分散子（计入 `__DATA_CONST` 重定位偏移 `+0xa88000`）。

### Storage, APFS Auth & Watchdog (`Rk3588Emmc`, `rk3588-psci-restart.patch`)
- `NativeEmmc.cpp` 驱动 DWCMSHC (`mmc@fe2e0000`) 512 KiB 零拷贝 Scatter-Gather ADMA2（`273 MiB/s`），`< 4 GiB` 描述符回退位于 `0x30000000`。
- `mmcblk0p7` 存放 46 GB `SHNGROOT` 密封 Sequoia APFS 容器与 `SystemOS` cryptex，由 `inject-sequoia-root-adt.py` 注入 `xsys` 认证凭据。
- `UniXNUBootWdtDxe` 启动 DesignWare `WDT0 @ 0xfeaf0000`（~89.5 s），XNU 启动后由 `wdt-kick=1800` 及 `firefly_usb_adb_is_alive()` 接管；`/sbin/reboot -n -q` 通过 `IOPlatformExpert::haltRestart` 调用 ARM PSCI `SYSTEM_RESET`（`0x84000009`，`< 0.35 s`）。

### Display & GPU Stack (`firmware/`, `Rk3588Display`, `Rk3588VopDirect`, `Mali`, `build/sequoia-metal/`)
- **UEFI VOP2**：仅启用 `HDMI0` `1920x1080@60Hz`（DVI 回退），本地 `Vop2Dxe` 覆盖执行 CRU 软复位并强制切换 `DCLK_VOP2` 至 `HDMI0` 像素时钟，导出 `0xE6EE0000` GOP 帧缓冲。
- **XNU VOP2 直出**：`Rk3588VopDirect.cpp` 配置双路 40-bit PA `rockchip,iommu-v2`（`0xfdd97e00`/`0xfdd97f00`），`Esmart2`（`layer0`）零拷贝扫描输出、`Esmart3`（`layer1`）硬光标叠加，并支持乱序光标 `TAILQ` 回收。
- **Mali-G610 MC4 @ 800 MHz (`NPLL`)**：`Mali.cpp` 提供 per-Group `CSG_STATE_SUSPEND`/`RESUME`、`320 MiB`（`160x2 MiB`）对齐缓冲池、>=2 chunk tiler heap、`sandbox_check` 0 ms 预检跳过；用户态 `NativeMaliMetal.gpuaddon` 组合 **Mesa PanVK Vulkan 1.4.354** 与 **metal2vulkan**，支持零拷贝 `'420v'` 与 10-bit `'x420'`（`MTLPixelFormatYCBCR10_420_2P = 505`）采样。
- **arm64e 链接铁律**：凡静态链接 C/C++ 编解码库且加载 `NativeMaliMetal`/`MTLCompiler` 的可执行文件，必须编译 `-fvisibility=hidden -fvisibility-inlines-hidden` 并链接 `-Wl,-exported_symbol,_main`，避免 `dyld` weak 符号与 Apple LLVM 冲突。

---

## 3. Peripheral, Connectivity & Audio Subsystems

| Subsystem | Package / Device | Key Hardware & Implementation Notes |
| --- | --- | --- |
| Type-C ADB | `Rk3588UsbAdb` (`/dev/firefly_adb`, `firefly-adbd`) | `usbdrd_dwc3_0 @ 0xfc000000` USB 2.0 HS Device (`2207:0006`), `O_CLOEXEC`, `tcp:<port>` 转发 |
| Native Net | `Rk3588Net` (`firefly-netd`, `scripts/device/net-gateway.py`) | XNU `utun0` (`10.241.0.2/1`) + `SCDynamicStore` 全局 DNS + 宿主机零 `sudo` SLIRP 网关（`59.5 Mbps` TCP / TLS 1.3） |
| Gigabit LAN | `Rk3588Gmac1` (`en0`, `/dev/rkgmac`) | DWC EQoS 4.20a @ `0xfe1c0000` + `RTL8211F-VD` PHY (`addr 1`), 32-slot DMA |
| USB Host & HID | `Rk3588Hid` (`/dev/firefly_hid`), `Rk3588UsbHost` (`/dev/rkusb`, `/dev/usb_disk0`) | `OHCI0/1` + USB 2.0 Hub 物理键鼠 HID；`ComboPhy2` + `DWC3 xHCI 1.10 @ 0xfcd00000` + Companion-Safe `EHCI0` + BOT 存储 |
| Wi-Fi & BLE | `Rk3588Wireless` (`/dev/rkwireless`) | 板载 `RTL8821CU` (`0bda:c820`) 经 `OHCI1` 无锁 `HcBulkHeadED`（`0x30d00000`），2.4/5 GHz 22 信道扫描 + BT 4.2 BLE + PTA 共存 |
| Audio | `Rk3588Audio`, `FireflyAudio.driver`, `Rk3588Spdif` | `ES8388` (`I2C3@0x11`) + `I2S0_8CH` 48 kHz 双独立 CoreAudio HAL 设备（分离麦克风 TCC）；可选 `I2S5_8CH` HDMI0 与 `SPDIF-TX1` |
| DVFS & Sensors | `Rk3588Dvfs`, `Rk3588Sensors`, `Rk3588Trng` | 3 丛集 CPU+DSU SCMI+PMIC (`RK806`/`RK8602`/`RK8603`) 16 ms 调频；7 路 TSADC + PWM11 风扇 + HYM8563 RTC + 8 路 SARADCv2 + 非安全 OTPC + `TRNGv1` (`/dev/hwrandom`) + Always-On PM 保护 |

---

## 4. Heterogeneous Accelerators & 4K/HDR10 Video Stack

- **AI / 2D / DMA / JPEG**：
  - `Rk3588Npu` (`/dev/rknpu`): 3 核 6 TOPS RKNPU (`0xfdab..fdad0000`, `800 MHz`, 4-port IOMMUv2)
  - `Rk3588Rga` (`/dev/rkrga`): 双核 RGA3 (`0xfdb6/fdb70000`, `594 MHz`)；`Rk3588Rga2` (`/dev/rkrga2`): RGA2 (`0xfdb80000`) + 24 MHz 64-bit `RKTIMER`
  - `Rk3588Vpu` (`/dev/rkvpu`): 4 核 `VEPU121` JPEG 编码；`Rk3588Jpegd` (`/dev/rkjpegd`): `VDPU720` JPEG 解码；`Rk3588Iep` (`/dev/rkiep`): `IEPv2` EEDI/MEMC 去隔行
  - `Rk3588Dma` (`/dev/rkdma`): 双 `ARM PL330` 16 通道 DMA + 64 槽 `HWSPINLOCK` + 5 岛 25 环 `PVTMv2`
- **4K UHD (`3840x2160 @ L5.1`) & 10-Bit HDR10 三编解码 + 系统级 VideoToolbox/AVFoundation**：
  - `Rk3588Venc` (`/dev/rkvenc`, `128 MiB @ 0x18000000`): 双核 `VEPU580` H.264/HEVC Intra+GOP4 编码
  - `Rk3588Vdec` (`/dev/rkvdec`, `128 MiB @ 0x20000000`): 双核 `VDPU381` H.264/HEVC 8-bit 与 `Main10` HDR10 比特精确解码
  - `Rk3588Av1d` (`/dev/rkav1d`, `96 MiB @ 0x32000000`): `VPU981` AV1 8-bit & 10-bit HDR10 比特精确解码
  - 系统级插件：`libFireflyVideoToolbox.dylib` + `/Library/Video/Plug-Ins/FireflyVideoCodec.bundle` 通过 `VTApplyRestrictions(1u)`、`IsPreferredInternalPlugin = @YES` 与 `S_INTERPOSING` 为非特权 `UID 501` `AVFoundation` 客户端提供零内核改动硬件加速（支持 `'420v'` / `'x420'` 零拷贝送显至 Mali-G610 ACES 管线）。

---

## 5. 64-Bit Dual-Arena `/dev/rk*` Architecture & `cdevsw` Multiplexing (Probes 263–275)

- **突破 32 位槽位与 `cdevsw[64]` 上限**：
  - 统一由 `Rk3588NocQos` 管理 64 位槽位掩码（`uint64_t`）与双物理共享页竞技场：
    - **Arena 0**：`0x31400000..0x3147ffff`（槽位 `0..31`，每槽 16 KiB RW 零拷贝 `d_mmap`）
    - **Arena 1**：`0x31500000+`（槽位 `32..63`，例如槽位 `36` `/dev/rkpinnoc64 @ 0x31510000`，槽位 `37` `/dev/rkgictmr64 @ 0x31514000`）
    - **独立汇总页**：`0x314d0000`（`FireflyCdevSummaryPage`，`16,384 B`，向后兼容历史 42+ 应用二进制偏移）
  - **主设备号次设备复用**：自 Probe 272 起不再消耗新 `cdevsw` major 槽位，而是复用到既有驱动主设备号的 `minor = 1`（如 `0x3e:1` `/dev/rkphpaud64`、`0x3d:1` `/dev/rkcrupll64`、`0x3c:1` `/dev/rkpinnoc64`、`0x3b:1` `/dev/rkgictmr64`）。
  - 全部 `/dev/rk*` 均统一支持 `0666` 非特权访问、POSIX `poll`/`select`/`SIGIO`/`*at()`/`flock`/`iovec`、Darwin `kqueue`/GCD/Mach VM 及双向 16 KiB RW `d_mmap`。

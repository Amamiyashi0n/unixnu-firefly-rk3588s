# Operational Workflows & Safety Rules

## 0. Permanent Dual Standing Directives (强制双铁律)

1. **Zero Manual Physical Resets (`尽量不要我进行手动重启操作`)**：
   - 严禁要求人工按物理 `RESET` 键或断电插拔；全部刷盘、启动、自愈与回归均通过软件与硬件看门狗闭环完成。
   - 严禁读写 DTS 中 `status = "disabled"` 或受 EL3/TrustZone 防火墙保护的寄存器（`crypto@fe370000`、`dfi@fe060000`、`decompress@fea80000`、`vepu@fdb50000`、`dsi1`、`hdcp0/1`）。
   - Safe Linux 下任何底层寄存器探测前必须先打开 `/dev/watchdog`（`dw_wdt`）。
   - 新增 macOS 驱动强制 Lazy `ioctl` Bring-up 与 `kernel_map` 映射（`0 B` `g_io_map`）。
2. **Repository Hygiene (`注意进行仓库文件的管理，不要东西乱放`)**：
   - 严守根目录白名单（`ALLOWED_ROOT_ITEMS`），临时构建目录统一使用 `.agent-tmp/run-XXXXXX`（退出自动销毁），不在根目录、源码树或宿主机 `/tmp` 留存 `*.bak*`、`__pycache__` 或临时脚本。
   - 遵循先宿主机四层脱敏校验落盘、再清理板端 `/private/tmp` 与 `/private/var/tmp` 的原子归档流程；文档收敛按专责更新，禁止把同一段长日志复制进全部 6 份 `.agent/` 文件。

---

## 1. Critical Safety Rules

1. **绝不在 Linux 下挂载 `mmcblk0p7`**：`mmcblk0p7` 存放密封 macOS `SHNGROOT` APFS 容器。Safe Linux 必须使用 `/rk-kernel-no-userdata.dtb`（`tools/recovery/rescue*.py` 已由 `scripts/ops/preflight.sh` 强制校验），操作 `/boot` 前确认 `mount | grep mmcblk0p7` 为空。
2. **非稀疏连续写入 `/boot/sequoia-probe.img`**：eMMC p3 (`/boot`) 仅 238 MiB。必须先 `adb push` 到 Safe Linux RAM `/tmp/probe.img`，删除旧 `/boot/sequoia-probe.img` 并 `sync`，再用 `cp --sparse=never /tmp/probe.img /boot/sequoia-probe.img && sync`，核验 `sha256sum` 后删除 `/tmp/probe.img` 并重启（确保 U-Boot `520 ms` 连续加载）。
3. **严禁修改 `refs/edk2-rk3588`**：UEFI 覆盖统一放在 `firmware/`（原 `uefi-firefly/`，`PACKAGES_PATH` 优先）。
4. **严禁提交隐私或宿主机路径**：本地路径/账号/IP 仅放 `.env`（ignored），推送前必须通过 `./firefly.sh sync-git --check` 安全门禁。
5. **ADB 恢复禁令**：恢复 USB ADB 时严禁调用 `adb reconnect offline`（会导致宿主机重置端口将 `bConfigurationValue` 清零）；必须使用 `./firefly.sh heal-adb`（`adb kill-server` -> 单步 `USBDEVFS_SETCONFIGURATION=0` -> `sleep 3` -> `adb start-server`）。
6. **HID 与根目录内存保护**：向 `/dev/firefly_hid` 仅注入 9 字节键盘报文；绝不在 5.6 GiB 内存根盘上设置 `ulimit -c unlimited`；登录 Aqua 后及时冻结 `WallpaperAgent` 以保证高负载 Metal 基准零 GPU stall。

---

## 2. Unified Modular CLI (`./firefly.sh` / `Makefile`)

```sh
./firefly.sh doctor                   # 16 项仓库卫生、双铁律、DTB 安全、冻结内核与设备体检
./firefly.sh status                   # 查看开发板在线状态（ADB / UART / Rockusb）与实时遥测
./firefly.sh build-userland [core|e2e|studios|all|<target>]  # 零残留交叉编译并签名（core=15 核心目标）
./firefly.sh pack [PROBE_ID]          # 重建 TrustCache + NativeMaliMetal.gpuaddon 并打包 148 MiB 镜像
./firefly.sh flash [--flash-only|--wait-boot] [IMG]  # 零手动重启两阶段在线刷盘（PSCI -> Safe Linux）
./firefly.sh heal-adb                 # 零重启单步 SETCONFIGURATION(0) + UART2 自愈 USB ADB
./firefly.sh net --start|--stop|--status|--bench     # 管理零 sudo SLIRP 网关与 UID 501 HTTPS 实测
./firefly.sh verify --quick|--core|--full            # 快速冒烟、29/29 核心回归或 94/94 全量回归（支持 -start/-poll）
./firefly.sh prune [--keep 5] [--dry-run]            # 记账 SHA256SUMS、裁剪旧镜像与清理杂项
./firefly.sh sync-git --check|--push "<msg>"         # 16 项体检 + 零隐私泄漏审计 + 同步推送 origin/main
```

---

## 3. Manual / Low-Level Build & Flash Reference

### Building `firmware/` (UEFI Launcher)
From `firmware/` (requires `.env` with `UPSTREAM`, `UNIXNU`, `CLANG_BIN`):
```sh
BUILD_ROOT_LAUNCHER="$PWD/build-sequoia-fileset" \
OUT_LAUNCHER="$PWD/out/launcher-sequoia-hdmi" \
./build.sh -b DEBUG -L
OUT="$PWD/out/launcher-sequoia-hdmi" tools/stub/build.sh
```
Output: `firmware/out/launcher-sequoia-hdmi/uefi-launcher.img`.

### Cross-Compiling `arm64e` (`PAC00`) Apps on Linux Host
- 头文件使用 `-isysroot <MacOSX15.5.sdk>`，链接使用 `-B/opt/unixnu-linux/CommandLineTools/usr/bin -Wl,-syslibroot,<sdk-stubs> -Wl,-F,<sdk-stubs>/System/Library/Frameworks -Wl,-L,<sdk-stubs>/usr/lib -fno-exceptions -fno-objc-exceptions -lc++abi`。
- 若静态链接编解码库并加载 Metal，必须加 `-fvisibility=hidden -fvisibility-inlines-hidden -Wl,-exported_symbol,_main`。
- `CAMetalLayer` drawable 宽度保持 16 像素倍数（64 B BGRA 对齐，如 `1344x268`）。

### Safe Linux U-Boot Sequence (Fallback Reference)
Instant reboot from macOS: `/sbin/reboot -n -q` (`< 0.35 s` ARM PSCI `SYSTEM_RESET`), catch U-Boot `=>` on UART2 (`1500000 8N1`):
```text
mmc dev 0
mmc rescan
load mmc 0:3 0x02080000 /Image-5.10.198
load mmc 0:3 0x0a100000 /rk-kernel-no-userdata.dtb
load mmc 0:3 0x0c000000 /initrd-5.10.198
booti 0x02080000 0x0c000000:0x8c72ae 0x0a100000
```

---

## 4. On-Device Diagnostics Quick Reference

- **内核遥测**：`sysctl debug.firefly_sensors debug.firefly_dvfs debug.firefly_trng debug.firefly_usb debug.firefly_gmac debug.firefly_wireless debug.firefly_gictmr64`（共 40 域），`sysctl debug.firefly_stacks`，`sysctl -b debug.firefly_fb > /tmp/fb.raw`。
- **核心基准**：`/usr/local/bin/mali-vk-bench`、`firefly-4k-codec-bench`、`firefly-hdr10-vt-bench`、`firefly-avfoundation-bench`、`firefly-audio-bench`、`firefly-wireless-bench`、`firefly-net-bench`、`firefly-drivers-e2e`、`firefly-gictmr64-e2e`。
- **CoreAudio 会话注意**：UID 501 登录 Aqua 后，`coreaudiod` 强制活动控制台 UID 所有权，桌面音频测试须在 `gui/501` 会话内执行。
- **零重编 GPU 跟踪**：使用 `SHENG_DIAG=1 NMB_LOG_STDERR=1` 查看 `m2v` 管线日志，无需重编内核或插件。

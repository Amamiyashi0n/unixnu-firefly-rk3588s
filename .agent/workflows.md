# Operational Workflows & Safety Rules

## 0. Mandatory Hands-Free Recovery Rule (尽量不要我进行手动重启操作 / Zero Manual Physical Resets)

- **Hard Engineering Mandate (`尽量不要进行手动重启操作` — applies permanently to all future milestones):** Never require manual physical board `RESET` button presses or power cycles; keep 100% of build, flash, boot, bring-up, and USB recovery loops automated in software + hardware watchdog:
  1. **Never access `status = "disabled"` or TrustZone/EL3-firewalled IP blocks:** Audit `inventory/firefly-live.dts` first and skip disabled/firewalled controllers (`crypto@fe370000`, `dfi@fe060000`, `decompress@fea80000`, `vepu@fdb50000`) that trigger synchronous EL3/SError bus halts.
  2. **Never probe raw MMIO / clocks in Safe Linux without arming `/dev/watchdog` (`dw_wdt`) first:** Safe Linux (`Image-5.10.198` via `booti`) leaves `dw_wdt` idle unless `/dev/watchdog` is opened; any low-level register probe in Safe Linux MUST open `/dev/watchdog` beforehand so an APB/AXI bus hang auto-resets into U-Boot within ~30 s.
  3. **Enforce lazy `ioctl` peripheral bring-up & `kernel_map` (`0`-byte `g_io_map`) mappings in macOS Sequoia:** Defer new accelerator/peripheral MMIO bring-up to on-demand userland `ioctl` calls after `firefly-adbd` is online (protected by UEFI's 30 s `dw_wdt` + `wdt-kick=1800` and `< 0.35 s` ARM PSCI `/sbin/reboot -n -q`), and map all new `< 4 GiB` DMA carveouts and MMIO ranges via `IOMemoryDescriptor::withPhysicalAddress` -> `createMappingInTask(kernel_task, 0, kIOMapAnywhere | cacheMode)` so `g_io_map` (`io_submap`) never overflows during early XNU boot.
  4. **Deterministic 2-Stage `42 s` PSCI -> U-Boot -> Safe Linux flashing & Explicit Subprocess Timeouts:** Pre-open `/dev/ttyUSB0` (`1.5 Mbps`) and send `/sbin/reboot -n -q` (`6 ms`-paced over UART or via `adb shell`) so U-Boot `=>` is caught on the first boot cycle (`SAFE_LINUX_ONLINE` in `~9.1 s`), wait `2.5 s` before `adb push`, explicitly pass `>= 48 s` subprocess timeouts to host packager/flash invocations (never rely on 30 s default child-process timeouts), and always verify `/boot/sequoia-probe.img` `sha256sum` matches the newly built probe image before rebooting into macOS.
  5. **Host-side USB/ADB self-healing & 9-byte keyboard-only HID:** If host `adb` bulk transfers ever stall on `usb:1-4`, run `adb kill-server`, issue single-step `ioctl(fd, USBDEVFS_SETCONFIGURATION, 0)` (`0x80045505`, triggering clean board-side `DWC3` re-enumeration — do NOT immediately write `1` back-to-back) or `USBDEVFS_RESET` (`0x5514`), then `sleep 3.0 && adb start-server && sleep 2.0` on the host instead of rebooting the board, and write only 9-byte keyboard reports (`type_unixnu_oct.sh`) to `/dev/firefly_hid` (if a redirected `adb shell` benchmark times out silently, verify completion on `/dev/ttyUSB0` before running single-step `SETCONFIGURATION=0` + `adb pull`, and prefer `2>&1 | /usr/bin/tee /tmp/suite.log` so continuous stdout keeps USB bulk-IN active without idle timeouts, and never spawn overlapping benchmark scripts, and wait ~20–30 s after initial UID 501 Aqua login so background Spotlight/Widget daemons settle before running multi-core throughput benchmarks).

## 1. Safety Rules (Critical)

1. **Never mount `mmcblk0p7` in Linux:** `mmcblk0p7` holds the sealed macOS `SHNGROOT` APFS container. Always boot Safe Linux with `/rk-kernel-no-userdata.dtb` and verify `mount | grep mmcblk0p7` is empty before touching `/boot`.
2. **Non-sparse contiguous `/boot/sequoia-probe.img` install:** eMMC p3 (`/boot`, ext4) is 238 MiB. Always push the probe image to `/tmp/` in RAM first, remove the old `/boot/sequoia-probe.img`, `sync`, copy with `cp --sparse=never /tmp/probe.img /boot/sequoia-probe.img`, `sync`, remove `/tmp/probe.img`, and verify `sha256sum` (contiguous extents let U-Boot load `150 MiB` in **`520 ms`** at `276.9 MiB/s` instead of `35.8 s`).
3. **Never modify `refs/edk2-rk3588`:** Place overrides in `uefi-firefly/` (which comes first on `PACKAGES_PATH`).
4. **No secrets or host paths in Git:** Keep local paths, IPs, accounts, and credentials strictly in ignored `.env` files; audit `git diff --cached` before every commit.
5. **Serial & U-Boot catch:** UART2 runs at `1500000 8N1`. Even if UART RX is disconnected/silent on the host adapter, anchoring on USB `2207:0006` (`1-4`) disconnect (`T=0`), sending `Ctrl+C` (`0x03`) for `4.2–4.4 s`, and transmitting the Safe Linux U-Boot commands blindly brings Safe Linux ADB online in `9.0–9.9 s`. If macOS is past its 30-minute `wdt-kick=1800` grace window, clamping `2207:0006` `bConfigurationValue=0` (`adb kill-server` + `USBDEVFS_SETCONFIGURATION`) triggers a clean hardware WDT reset in `~97 s`.

## 2. Building `uefi-firefly` (Launcher Image)

From `uefi-firefly/` (requires `.env` with `UPSTREAM`, `UNIXNU`, `CLANG_BIN`):

```sh
BUILD_ROOT_LAUNCHER="$PWD/build-sequoia-fileset" \
OUT_LAUNCHER="$PWD/out/launcher-sequoia-hdmi" \
./build.sh -b DEBUG -L

OUT="$PWD/out/launcher-sequoia-hdmi" tools/stub/build.sh
```

Output: `uefi-firefly/out/launcher-sequoia-hdmi/uefi-launcher.img` (5,251,560 bytes).

## 3. Booting Safe Linux & Flashing `/boot`

1. Trigger reboot from macOS (`adb shell "/sbin/reboot -n -q"` or `adb reboot`) and catch U-Boot (`=>`).
2. At U-Boot `=>`, boot Safe Linux:
   ```text
   mmc dev 0
   mmc rescan
   load mmc 0:3 0x02080000 /Image-5.10.198
   load mmc 0:3 0x0a100000 /rk-kernel-no-userdata.dtb
   load mmc 0:3 0x0c000000 /initrd-5.10.198
   booti 0x02080000 0x0c000000:0x8c72ae 0x0a100000
   ```
3. Once Safe Linux ADB is online (`~9.5 s`), verify `mount | grep mmcblk0p7` is empty, `adb push` the `150 MiB` probe image to `/tmp/probe.img`, install with `rm -f /boot/sequoia-probe.img && sync && cp --sparse=never /tmp/probe.img /boot/sequoia-probe.img && sync && rm -f /tmp/probe.img`, verify `sha256sum`, and run `adb shell /sbin/reboot`.

## 4. Autonomous macOS Sequoia Boot, Instant PSCI Reboot & Desktop Verification (Probe 201)

- **Instant PSCI Hardware Reboot (`< 0.35 s`):** From macOS (`adb shell` or UART2), run `/sbin/reboot -n -q` to invoke `IOPlatformExpert::haltRestart` -> ARM PSCI `SYSTEM_RESET` (`0x84000009`) immediately into U-Boot without waiting 95 s for the PMU watchdog.

`/boot/extlinux/extlinux.conf` defaults to `macos` (`/uefi-sequoia-fileset.img` + `/roc-rk3588s-pc.dtb` + `/sequoia-probe.img`):

- **T+21 s (kernel time):** 4x Cortex-A76 cores online at `2,139–2,154 MHz` (`hw.activecpu = 5`, `0` `armcpu` warnings) + `NativeEmmc` zero-copy ADMA2 ON.
- **T+46 s:** `Mali` clocked at `800 MHz` (`NPLL`), `320 MiB` (`160 x 2 MiB`) aligned buffer pool initialized, VOP2 `Esmart2` + `Esmart3` hardware cursor ready.
- **T+74 s (wall from reboot):** `firefly-adbd` online (`macOS 15.8.3 / Build 24H241`).
- **T+83–96 s:** `WindowServer` `READY (~4.1 s)`, `FireflyVop: flip #1`, `loginwindow` & `SecurityAgent` `READY`.
- **Desktop Unlock & GPU Benchmark:**
  - Unlock `UID 501` via `/dev/firefly_hid` USB HID keystrokes (`Finder`, `Dock`, `ControlCenter`, `Spotlight`, `NotificationCenter`, `WallpaperVideoExtension`, `VTDecoderXPCService`).
  - Run `/usr/local/bin/mali-vk-bench` (`ALL_MALI_VULKAN_ACCELERATION_CHECKS_PASSED`: Vulkan 1.4.354 compute, 1080p dynamic rendering, and linear + `_sRGB` `'420v'` zero-copy video).

## 5. Built-in Diagnostics

- `/usr/local/bin/firefly-4k-codec-bench` — end-to-end **Native 4K Ultra-HD (`3840x2160 @ L5.1`) Tri-Codec & Zero-Copy `'420v'` `Mali-G610` Vulkan Suite** verifying dual-core `VEPU580` 4K H.264/HEVC Intra + `GOP4` encode (**`108.3 / 105.7 FPS`** 2-core), dual-core `VDPU381` 4K H.264/HEVC `GOP4` decode (`iso_mism = 0 / 49,766,400` vs `OpenH264`/`libde265`, **`200.9 / 309.8 FPS`** 2-core), `VPU981` 4K AV1 `GOP4` decode (`iso_mism = 0 / 49,766,400` vs `dav1d 1.5.5`, **`91.8 FPS`**), **`54.97 dB`** pure-silicon 4K `AV1 -> HEVC` transcode, and **`101.0 FPS`** zero-copy `3840x2160` `'420v'` `IOSurface` -> `Mali-G610` Metal/PanVK 1080p presentation (`ALL_FIREFLY_4K_UHD_TRICODEC_AND_ZEROCOPY_MALI_CHECKS_PASSED`).
- `/usr/local/bin/firefly-av1d-bench [frames]` & `sysctl debug.firefly_av1d` — standalone Dedicated `VPU981` (`av1d @ 0xfdc70000`, `32 MiB` @ `0x36000000`, `396 MHz`) AOMedia AV1 Main@L4.0 hardware decode across `256x256` (**`912.7–1,266.7 FPS`**), `640x360` (**`329.8–441.2 FPS`**), **Full-HD `1920x1080` Intra `KEY` (**`94.4–113.1 FPS` / `234 MPix/s`**)**, and **4-frame `1920x1080` `KEY0->P1->P2->P3` (`GOP4`) multi-reference DPB loop (`iso_mism = 0 / 12,441,600` bit-exact vs VideoLAN `dav1d 1.5.5`, **`224.1–245.4 FPS` / `464–508 MPix/s`**)** + pure-silicon 1080p `AV1 -> HEVC` transcode (`51.32 dB`) and `VPU981 -> IEPv2 -> RGA2` pipeline.
- `/usr/local/bin/firefly-vdec-bench [frames]` & `sysctl debug.firefly_vdec` — standalone Dual-Core `RKVDEC2` (`VDPU381` @ `0xfdc38000`/`0xfdc48000`, `32 MiB` @ `0x34000000`) H.264/AVC High@L4.0 + HEVC/H.265 Main@L4.0 hardware decode across `256x256`, `640x360`, **Full-HD `1920x1080` (`769.1–781.5 FPS` / `1,620 MPix/s` H.264 & `1,147.2 FPS` / `2,379 MPix/s` HEVC 2-core)**, and **4-frame `1920x1080` `IDR+P1+P2+P3` DPB reference loop (`iso_mism = 0 / 12,441,600` bit-exact vs `OpenH264` & `libde265`)** + 6-silicon H.264/HEVC pipelines (`ALL_FIREFLY_RKVDEC2_1080P_GOP_H264_HEVC_DECODER_CHECKS_PASSED`).
- `/usr/local/bin/firefly-venc-bench [frames]` & `sysctl debug.firefly_venc` — standalone Dual-Core `RKVENC v2` (`VEPU580` @ `0xfdbd0000`/`0xfdbe0000`, `32 MiB` @ `0x32000000`) H.264/AVC High@L4.0 + HEVC/H.265 Main@L4.0 hardware encode across `256x256`, `640x360`, **Full-HD `1920x1080` Intra (`409.9 FPS` H.264 & `417.3 FPS` / `865 MPix/s` HEVC 2-core)**, and **4-frame `1920x1080` `IDR+P1+P2+P3` hardware motion estimation (`-93.9%` H.264 & `-98.0%` HEVC P-frame bitrate vs IDR, `413.0 FPS` H.264 & `405.7 FPS` HEVC 2-core)** + Apple `VideoToolbox`/`CoreMedia` (`avc1`/`hvc1`) & 5-silicon HEVC pipeline (`ALL_FIREFLY_RKVENC2_1080P_GOP_H264_HEVC_VIDEOTOOLBOX_CHECKS_PASSED`).
- `/usr/local/bin/firefly-iep-bench [iters]` & `sysctl debug.firefly_iep` — standalone `IEPv2` (`0xfdbb0000`) `BYPASS`, `EEDI` spatial, and `MEMC` `I5O2` temporal video deinterlacing + 4-stage silicon pipeline suite (`ALL_FIREFLY_IEP2_VIDEO_ENHANCE_CHECKS_PASSED`).
- `/usr/local/bin/firefly-rga2-bench [iters]` & `sysctl debug.firefly_rga2` — standalone `RGA2` (`0xfdb80000`) Master Command Queue + `24 MHz` `RKTIMER` + 3-core RGA cluster suite (`ALL_FIREFLY_RGA2_RKTIMER_PIPELINE_CHECKS_PASSED`).
- `/usr/local/bin/firefly-dma-bench [iters]` & `sysctl debug.firefly_dma` — standalone Dual `ARM PL330` (`0xfea10000`/`0xfea30000`, 16-ch `MEMCPY` / `DMASTZ` / 8-seg Scatter-Gather), 64-slot `hwspinlock@fe5a0000`, and 5-island 25-ring silicon `PVTM` verification (`ALL_FIREFLY_PL330_DMA_HWLOCK_PVTM_CHECKS_PASSED`).
- `/usr/local/bin/firefly-jpegd-bench [iters]` & `sysctl debug.firefly_jpegd` — standalone RK3588S `VDPU720` (`0xfdb90000`) hardware JPEG decode + 4-core `VEPU121 -> VDPU720` Silicon-to-Silicon round-trip & Apple `ImageIO` verification (`ALL_FIREFLY_JPEGD_VDPU720_CHECKS_PASSED`).
- `/usr/local/bin/firefly-vpu-bench [iters]` & `sysctl debug.firefly_vpu` — standalone 1-core & 4-core parallel RK3588S `VEPU121` (`0xfdba0000..0xfdbac000`) hardware JPEG encode + Apple `ImageIO`/`CoreGraphics` decode & PSNR verification (`ALL_FIREFLY_VEPU121_QUAD_CHECKS_PASSED`).
- `/usr/local/bin/firefly-rga-bench [iters]` & `sysctl debug.firefly_rga` — standalone 1-core & 2-core parallel RK3588S RGA3 (`0xfdb60000`/`0xfdb70000`) 2D hardware blit/CSC verification (`ALL_FIREFLY_RGA3_DUALCORE_CHECKS_PASSED`).
- `/usr/local/bin/firefly-npu-bench [iters]` & `sysctl debug.firefly_npu` — standalone 1-core & 3-core parallel RK3588S RKNPU (`0xfdab0000..0xfdad0000`) INT8 hardware MatMul verification (`ALL_FIREFLY_RKNPU_3CORE_CHECKS_PASSED`).
- `sysctl debug.firefly_trng` & `dd if=/dev/hwrandom bs=256 count=16` — live hardware TRNGv1 (`0xfe378000`) FIPS 140-2 self-test & entropy stream diagnostics, plus `/usr/bin/pmset -g assertions` to verify `Firefly RK3588S Always-On` (`0x43=CPU,DSPLY`).
- `sysctl debug.firefly_usb` & `/dev/usb_disk0` — live USB 3.0 `xHCI 1.10` (`0xfcd00000`, `noop_dma_ok=2`), Companion-Safe `EHCI0`, and `BOT` SCSI Mass Storage telemetry.
- `/usr/local/bin/firefly-audio-bench` — standalone end-to-end CoreAudio HAL + I2S0 48 kHz benchmark.
- `sysctl debug.firefly_dvfs` — live 3-cluster CPU (`cpub01`, `cpub23`, `cpul`) & `DSU` frequencies/voltages, throttle steps, and modeled dynamic power savings.
- `sysctl debug.firefly_sensors` — 7-channel TSADC temperatures, 8-channel SARADCv2 voltages, non-secure OTPC silicon binning (`0x3588S`), PMU1GRF DRAM topology (`ddr=LPDDR4(ch=0xf,64b)`), PWM11 fan duty & HYM8563 UTC RTC.
- **CoreAudio Console Session Note:** Once `UID 501` logs into Aqua (`/dev/console` owned by `501`), macOS `coreaudiod` enforces active-console UID ownership on `AudioDeviceStart`; run desktop audio checks inside the `gui/501` session (e.g. `LaunchAgents` or `Terminal.app`) rather than as `UID 0` under `firefly-adbd`.
- `/usr/local/bin/mali-vk-bench` — end-to-end native PanVK Vulkan 1.4.354 compute + 1080p graphics + Metal-over-Vulkan `'420v'` zero-copy video verification suite.
- `/sbin/dmesg` — inspect `mali:` CSF slot/pool/mapping telemetry (`csg-sr`, `wc-recycle`, `vk(...)`, `vk-ycbcr(...)`) and `FireflyVop:` flip counters.
- `sysctl -b debug.firefly_fb > /tmp/fb.raw` — dump raw 1920x1080 BGRA GOP framebuffer.
- `sysctl debug.firefly_stacks` — dump kernel/user thread states for display/login troubleshooting.

<!-- PROBE_213_SYNC_20261207 -->
## Hardened Zero-Reset ADB, Background Benchmark & arm64e Metal Build Rules (Probe 213)
- **Permanent Zero-Manual-Reset Policy (尽量不要我进行手动重启操作)**:
  1. **NEVER Call adb reconnect offline**: When restoring USB ADB via adb kill-server -> SETCONFIGURATION(0) -> SETCONFIGURATION(1) (ioctl 0x80045505) -> adb start-server, wait 3-6 seconds for the CNXN handshake to transition to device naturally. NEVER invoke adb reconnect offline — it triggers a host USB port reset that wipes bConfigurationValue back to 0 and drops the transport.
  2. **Host-Side Session Detachment & Non-Competing Polling**: Launch multi-stage adb shell suites via host-side Popen(..., start_new_session=True) writing remote .log/.rc files, and poll host PID completion (os.kill(pid, 0)) before issuing follow-up adb shell reads so high-priority (-n -20) benchmark runs are not contended.
  3. **No Core Dumps on Root Ramdisk & Zero-Rebuild GPU Tracing**: Never run ulimit -c unlimited on the 5.6 GiB root ramdisk (/). Use SHENG_DIAG=1 NMB_LOG_STDERR=1 to inspect /var/folders/zz/.../C/m2v-<prog>/pipelines-<pid>.log and /dev/ttyUSB0 FireflyExit telemetry without rebuilding.
<!-- PROBE_213_SYNC_20261207 -->

<!-- PROBE_214_SYNC_20261207 -->
## Probe 214 Instant Tier-2 PSCI Reboot & Non-Root UID 501 AVFoundation Diagnostics
- **Permanent Zero-Manual-Reset Policy (尽量不要我进行手动重启操作)**:
  - **Tier-2 ADB `device` Handshake Gate (`16` Consecutive Hands-Free Flashes)**: Within the 30-minute `wdt-kick=1800` grace window, wait up to 7 seconds after `SETCONFIGURATION(1)` + `adb start-server` for `adb devices` to reach `device` before firing `adb -s 522485aca1eb578e shell /sbin/reboot -n -q`, achieving `< 0.35 s` ARM PSCI reset into U-Boot and ~35 s end-to-end Safe Linux flashing.
  - **System-Wide `AVFoundation` Diagnostics**:
    - `/usr/local/bin/firefly-avfoundation-bench` — 7-stage non-root `UID 501` (`unixnu`) verification of `/Library/Video/Plug-Ins/FireflyVideoCodec.bundle` + `/usr/local/lib/libFireflyVideoToolbox.dylib`, stock `AVAssetWriter` 4K `.mp4`/`.mov` authoring (`VEPU580`), stock `AVURLAsset`+`AVAssetReader` 4K 8-bit (`56.06 / 57.62 dB`) & 10-bit HDR10 (`0 / 49,766,400` mismatches on `VDPU381` & `VPU981`) decode, file-to-file 4K HDR10 `AV1 .mp4 -> HEVC .mov` transcode (`63.52 dB`), zero-link pure client injection, and `90.3 FPS` zero-copy `'x420'` `Mali-G610` ACES presentation (`ALL_FIREFLY_AVFOUNDATION_SYSTEM_CODEC_CHECKS_PASSED`).
    - `DYLD_INSERT_LIBRARIES=/usr/local/lib/libFireflyVideoToolbox.dylib FIREFLY_VT_STATS_FILE=/tmp/vt.stats <app>` — zero-recompile hardware `AVFoundation` / `VideoToolbox` acceleration & telemetry for unmodified stock `arm64e` apps (`/usr/local/bin/firefly-avf-pure-client`).
<!-- PROBE_214_SYNC_20261207 -->

<!-- PROBE_215_SYNC_20261208 -->
## Probe 215 Native Desktop 4K HDR10 A/V Player & `O_CLOEXEC` ADB Workflow
- **Permanent Zero-Manual-Reset Policy (尽量不要我进行手动重启操作)**:
  - Verified across **30 consecutive hands-free flashes** (`0` manual physical `RESET` presses or power cycles); Tier-1 6ms-paced UART `/sbin/reboot -n -q` + U-Boot Safe Linux RAM flash completes in **`42 s`** (`sequoia-probe-215.img` `sha256=2f5fb8f8db404a0902e7a8dcd8c4c4d7ca6456357597dd85fd8d122b84145d28`).
  - **Immediate `WallpaperAgent` Freeze on Cold Login**: Always freeze `WallpaperAgent` (`killall -STOP WallpaperAgent && killall -9 WallpaperVideoExtension VTDecoderXPCService`) in a `0.5 s` poll loop as soon as `Finder` spawns so `WindowServer` sustains `0` GPU stalls during heavy 4K Metal workloads.
  - **Desktop A/V Player Benchmark & Interactive Launch**:
    - `/usr/local/bin/firefly-player --benchmark` (or `/Applications/FireflyPlayer.app/Contents/MacOS/FireflyPlayer --benchmark`) — auto-unlocks `UID 501` if needed, freezes `WallpaperAgent`, launches `FireflyPlayer.app` inside `gui/501`, runs all 6/6 stages (`AVAssetWriter` + `HEVC Main10` + `AV1 10-Bit` dual-track 4K `.mov` authoring, `24.0 fps` `ES8388` `48 kHz` A/V-synced playback, `1920x1080` live Aqua desktop PNG capture to `/tmp/firefly-player-aqua-desktop-hdmi0.png`, and `112.8 FPS` 4K `'x420'` ACES window throughput), and prints `ALL_FIREFLY_DESKTOP_AV_PLAYER_CHECKS_PASSED`.
<!-- PROBE_215_SYNC_20261208 -->

<!-- PROBE_216_SYNC_20261208 -->
## Probe 216 — Onboard Wireless/Bluetooth Verification & 33rd Hands-Free Flash Workflow (尽量不要我进行手动重启操作)
- **Permanent Zero-Manual-Reset Policy (`尽量不要我进行手动重启操作`)**: Verified across **33 consecutive hands-free Tier-1 PSCI -> U-Boot -> Safe Linux RAM flashes** (`~34.4–39.6 s` per flash, `0` manual physical resets).
- **Onboard `RTL8821CU` (`0bda:c820`) Wi-Fi + Bluetooth 4.2 Verification**:
  - `/usr/local/bin/firefly-wireless-bench` — runs all 6 hardware & RF OTA stages against `/dev/rkwireless` (`0666`), publishes live telemetry to `/usr/sbin/sysctl debug.firefly_wireless`, and prints `ALL_FIREFLY_RTL8821CU_WIFI_BT_CHECKS_PASSED` (`EXIT=0`).
  - Full cold-boot UART + **16/16** SoC regression capture archived at `inventory/sequoia-probe-216-rtl8821cu-wifi-bt-20261208.log`.
<!-- PROBE_216_SYNC_20261208 -->

<!-- PROBE_217_SYNC_20261208 -->
## Probe 217 — Dual-Band 802.11a/b/g/n/ac Wi-Fi Active OTA Scan & 34th Hands-Free Flash Workflow (`尽量不要我进行手动重启操作`)
- **Permanent Zero-Manual-Reset Policy (`尽量不要我进行手动重启操作`)**: Verified across **34 consecutive hands-free Tier-1 PSCI -> U-Boot -> Safe Linux RAM flashes** (`0` manual physical `RESET` button presses or power cycles; `package-probe.sh` keeps `144 MiB` = `150,994,944 B` image footprint within `/boot`'s `148 MiB` budget).
- **Non-Root `UID 501` Dual-Band Wi-Fi Active OTA Scan & WL/BT Coexistence Verification**:
  - `/usr/local/bin/firefly-wifi-scan --uid501 --benchmark` (or `--json` / `--dwell 65`) — auto-bootstraps BT EPATCH + `HCI_Reset` if cold-booted (`lmp_subver==0x8821`), boots `rtw8821c_fw.bin` (`v24.11`) to `0xc078`, calibrates all 5 MAC/AGC/BTG/BB/RF-A tables (`2,907` writes), transmits 44 IEEE 802.11 Probe Requests across 22 dual-band 2.4 GHz & 5 GHz channels (`45–49` live APs discovered, `crc_drop=0`), verifies post-scan Bluetooth 4.2 BLE advertising reception (`68` BLE reports), and prints `ALL_FIREFLY_RTL8821CU_DUALBAND_WIFI_SCAN_CHECKS_PASSED` (`EXIT=0`).
  - Full cold-boot `UID 501` Wi-Fi scan + **17/17** SoC regression capture archived at `inventory/sequoia-probe-217-rtl8821cu-dualband-wifi-scan-20261208.log`.
<!-- PROBE_217_SYNC_20261208 -->

<!-- PROBE_218_SYNC_20261208 -->
## Probe 218 — Desktop Wireless/BLE Control Center (`FireflyWireless.app`) & 38th Hands-Free Flash Workflow (`尽量不要我进行手动重启操作`)
- **Permanent Zero-Manual-Reset Policy (`尽量不要我进行手动重启操作`)**: Verified across **38 consecutive hands-free Tier-1 PSCI -> U-Boot -> Safe Linux RAM flashes** (`35.14 s` flash at `9.0 MB/s`, `0` manual physical `RESET` presses or power cycles).
- **Cross-Compiling `arm64e` (`PAC00`) Aqua Apps on Linux Host**:
  - Pass `-isysroot <MacOSX15.5.sdk>` for headers and `-B/opt/unixnu-linux/CommandLineTools/usr/bin -Wl,-syslibroot,<sdk-stubs> -Wl,-F,<sdk-stubs>/System/Library/Frameworks -Wl,-L,<sdk-stubs>/usr/lib -fno-exceptions -fno-objc-exceptions -lc++abi` so `cctools-port ld64-956.6` resolves `arm64e` ptrauth relocations against Mach-O stub dylibs without shadowing SDK headers, and keep `CAMetalLayer` drawable widths multiples of 16 pixels (`64 B` BGRA stride, e.g. `1344x236`) for zero-copy `221 FPS` WSI presentation.
- **Desktop Wireless & Bluetooth Control Center Verification**:
  - `/usr/local/bin/firefly-wireless --benchmark` (or `open -n /Applications/FireflyWireless.app`) — runs all 6 stages inside `gui/501` (`UID 501`), saves privacy-masked `1920x1080` Aqua desktop capture `/tmp/firefly-wireless-aqua-desktop-hdmi0.png`, and prints `ALL_FIREFLY_DESKTOP_WIRELESS_CONTROL_CENTER_CHECKS_PASSED` (`EXIT=0`).
  - Full cold-boot UART + **18/18** SoC regression archived at `inventory/sequoia-probe-218-desktop-wireless-control-center-20261208.log`.
<!-- PROBE_218_SYNC_20261208 -->

<!-- PROBE_219_SYNC_20261208 -->
## Probe 219 — 仓库文件治理、20.89 GiB 冗余回收与模块化 `./firefly.sh` 自动化工具链 (2026-12-08)

### 双重常驻最高工程铁律 (Permanent Dual Standing Directives)
- **铁律一（零手动物理重启）**：**尽量不要我进行手动重启操作** —— 所有内核/用户态编译、镜像打包、在线热刷写（`adb` / Rockusb Loader / Maskrom / UEFI 软复位）与自动化回归测试必须 100% 远程闭环完成，严禁要求用户按物理 `RESET` 键或手动拔插电源（目前已连续 **38 次** 全自动免按键刷写与冷/热启动闭环，`0` 次手动物理重启）。
- **铁律二（严格仓库文件治理）**：**注意进行仓库文件的管理，不要东西乱放** —— 严守根目录白名单（`ALLOWED_ROOT_ITEMS`），所有模块化工作流脚本统一归口至 `./firefly.sh`、`Makefile` 与 `scripts/`，构建产物与归档日志在 `build/sequoia-xnu/SHA256SUMS` 与 `inventory/SHA256SUMS` + `inventory/INDEX.md` 留存完整 SHA-256 账本后按配额滚动保留，临时文件仅允许写入 `.agent-tmp/run-XXXXXX` 并由 `EXIT` `trap` 自动销毁，严禁在仓库根目录、子模块或宿主机 `/tmp/` 遗留任何 `.bak*`、`__pycache__`、空日志或散落调试脚本。

### Probe 219 核心治理与工具链成果
- **20.89 GiB (`22,427,597,107 B`) 杂物与历史冗余无损回收**：清理根目录散落文件 3 项、各子目录 `*.bak*` 备份与 `__pycache__` 23 项、空日志与临时刷机残余 16 项、宿主机 `/tmp/` 散落 Firefly 调试文件 1,713 项与临时目录 29 个；在完整导出 79 个历史镜像与 73 个历史内核 Mach-O 的 `SHA256SUMS` 校验账本后，滚动保留最近 5 个 `sequoia-probe-214..218.img` 与冻结基线内核 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`）。
- **统一模块化零残留工具链 (`./firefly.sh` + `Makefile` + `scripts/*`)**：提供 `doctor`（16 项工程卫生、双铁律、DTB 安全、工具链、冻结内核签名与在线设备体检）、`status`、`prune`、`build-userland`、`pack`、`flash`、`heal-adb`、`verify`（`--quick` / `--full` 18 项全 SoC 回归）及 `sync-git` 一体化入口。
- **Linux 救援脚本 APFS 安全加固**：修正 `tools/rescue-linux.py` 与 `tools/rescue-to-linux.py` 统一使用 `/rk-kernel-no-userdata.dtb`（`:0x8c72ae`），彻底杜绝 Linux 救援模式误挂载擦除 macOS Sequoia APFS `userdata` 分区。

<!-- PROBE_220_SYNC_20261209 -->
## Probe 220 — 零内核改动全系统原生 IPv4/TCP/UDP/DNS 与 TLS 1.3 网络栈 (`firefly-netd` XNU `utun0` + 零 `sudo` 宿主机 SLIRP 网关 + 19/19 全芯片回归) (2026-12-09)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：全程依托 `./firefly.sh` 模块化工具链完成编译、打包与 **第 40 次连续全自动免按键在线刷写及冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：新源码统一归口于 `UniXNU-firefly/package/Rk3588Net/` 与 `UniXNU-firefly/package/Rk3588UsbAdb/`，宿主机零特权网关归口于 `scripts/net-gateway.py` 与 `scripts/device-net.sh`（运行态 PID/日志收纳于 `~/.cache/firefly-rk3588/`），`build/sequoia-xnu/` 自动滚动保留最近 5 个镜像（`sequoia-probe-216..220.img`）并更新 `SHA256SUMS` 账本，全仓与宿主机 `/tmp` 维持零杂物残留。

### Probe 220 实机验证关键指标
- **冻结内核零改动基线**：继续严格复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`），打包镜像 `sequoia-probe-220.img`（`144 MiB`，`sha256=7a66e375f222fbab36f292fd515220dc83e58cef074f29779e0606736b83b26c`）。
- **原生 XNU `utun0` + `SCDynamicStore` 全局 DNS + `firefly-adbd` `tcp:<port>` 高速转发**：`firefly-adbd`（`52,816 B`，`CDHash=cb1ab2674800099eb987fc52b6af64db7ea043f6`）新增 `tcp:<port>` 转发、`FD_CLOEXEC` 描述符隔离与 `configd` Mach `TASK_BOOTSTRAP_PORT` 挂载；`firefly-netd`（`36,336 B`，`CDHash=5a2b33fe94c25290fcb923018a075e5e879c8e39`）在动态链接初始化前自举挂载 `configd` 引导端口，自动创建 `utun0`（`10.241.0.2 -> 10.241.0.1`，`MTU 1500`）、写入系统默认路由并激活 `State:/Network/Global/{IPv4,DNS}`（`scutil --dns` 状态 `Reachable`，`sc_dns_ok=1`）。
- **非特权 `UID 501` 六阶段原生网络与 TLS 1.3 HTTPS 全通（`firefly-net-bench`，`CDHash=42f85af454a1beed13b64fe1959fb21ac7f516a9`）**：网关 `10.241.0.1` 与公网 `1.1.1.1` ICMP `0%` 丢包、`mDNSResponder` `getaddrinfo(www.apple.com)` `20.31 ms` 解析、`4 MiB` 逐字节校验 BSD TCP 流吞吐达 **`59.50 Mbps`**（`bad_bytes=0`）、系统自带 `/usr/bin/curl` 访问 `https://www.apple.com` 返回 **`HTTP/2 200`**（`612.8 ms`）、原生 `arm64e` (`PAC00`) `Foundation` `NSURLSession` + `trustd` X.509 校验拉取 `https://www.apple.com` 返回 **`HTTP 200`**（`258,757 B`，`580.0 ms`）。
- **19/19 全 SoC 硬件回归全通**：`ALL_19_OF_19_DONE FAILS=0`（累计隧道流量 `54.44 MB` / `45,640` 包，无线 USB `17,735` 次事务 `err=0`，SoC 温度 `49.9 °C`，`throttle_steps=0`）。

<!-- PROBE_221_SYNC_20261209 -->
## Probe 221 — 原生 macOS Sequoia Aqua 桌面全芯片温控电源、3 核 NPU、Mali-G610 示波器与实时 TLS 1.3 HTTPS 系统监控中心 (`FireflyMonitor.app` + 20/20 全芯片回归) (2026-12-09)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：升级 `scripts/device-flash.sh` 支持 `--flash-only` 与 `--wait-boot` 两阶段无超时协同，并加固 `scripts/device-heal-adb.sh` 总线重配后的二次串口唤醒，累计完成 **第 43 次连续全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：新增应用包源码严格归口于 `UniXNU-firefly/package/FireflyMonitor/`（`FireflyMonitor.mm`、`Info.plist`、`README.md`），实机 `1920x1080` 桌面截图与脱敏回归日志归档于 `inventory/` 并登记至 `inventory/INDEX.md` 与 `SHA256SUMS`，`build/sequoia-xnu/` 自动滚动保留最近 5 个镜像（`sequoia-probe-217..221.img`），板端 `/tmp`、仓库根目录与宿主机 `/tmp` 保持零杂物残留。

### Probe 221 实机验证关键指标
- **冻结内核零改动基线**：继续严格复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`），打包镜像 `sequoia-probe-221.img`（`144 MiB`，`sha256=1da0983473e632636137521d8e89fe8db84f3de61d789367774898fc5bb62f2a`）。
- **原生 `arm64e` (`PAC00`) Aqua 桌面系统监控中心（`/Applications/FireflyMonitor.app` + `/usr/local/bin/firefly-monitor`，`93,600 B`，`CDHash=c0d56fe30a6b26af4bb06ff6cadabb56e28d6d45`）**：在非特权 `UID 501` 下实时聚合 7 温区 `TSADC` 芯片结温（`45.3..49.9 °C`）、8 通道 `SARADC` 模拟轨电压、三丛集 `DVFS` 频率/电压/动态功耗与 5 核 Mach CPU 负载、16 KiB 页表内存与 APFS 容量、3 核 `6-TOPS RKNPU` 并行 `INT8` 矩阵算力（**`34.52 GOPS`**，`mism=0`）、XNU `utun0` 实时 `NSURLSession` TLS 1.3 X.509 `https://www.apple.com` 探测（**`HTTP 200`**，`258,757 B`）以及 **`197.8 FPS` (`5.06 ms`/frame)** `Mali-G610` `CAMetalLayer` 四通道硬件示波器，并通过原生 `screencapture` 实机抓取 `1920x1080@60Hz` HDMI0 全屏桌面截图（`533,602 B`）。
- **幂等 TCC 录屏授权加固与 20/20 全 SoC 硬件回归全通**：为 `FireflyMonitor.app`（`CDHash=c0d56fe30a6b26af4bb06ff6cadabb56e28d6d45`）与 `FireflyWireless.app`（`CDHash=d115678e9a72578a70e3e3c7eac096d5f5c3d33c`，频谱帧率提升至 `227.6 FPS`）统一加固幂等 `TCC.db` 检查与非黑窗口校验回退，**20/20 全芯片硬件回归全部 `EXIT=0`**（`ALL_20_OF_20_DONE FAILS=0`，SoC 结温 `46.2 °C`，`throttle_steps=0`，USB `err=0`）。

<!-- PROBE_222_SYNC_20261209 -->
## Probe 222 — 原生 macOS Sequoia Aqua 桌面 6 引擎异构硅片影像与 3 核 RKNPU 机器视觉工作站 (`FireflyVision.app` + 21/21 全芯片回归) (2026-12-09)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：升级 `scripts/device-flash.sh` 支持 Safe Linux 内存环境幂等直刷，并为 `scripts/device-verify.sh` 增加 `--full-start` / `--full-poll` 分段零超时轮询，累计完成 **第 44 次连续全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：新增应用包源码严格归口于 `UniXNU-firefly/package/FireflyVision/`（`FireflyVision.mm`、`Info.plist`、`README.md`），实机 `1920x1080` 桌面高清截图与脱敏 21/21 回归日志归档于 `inventory/` 并登记至 `inventory/INDEX.md` 与 `SHA256SUMS`，`build/sequoia-xnu/` 自动滚动保留最近 5 个镜像（`sequoia-probe-218..222.img`），板端 `/tmp`、仓库根目录与宿主机 `/tmp` 均维持零杂物残留并通过 `./firefly.sh doctor` **16/16** 全项体检。

### Probe 222 实机验证关键指标
- **冻结内核零改动基线**：继续严格复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`），打包镜像 `sequoia-probe-222.img`（`144 MiB`，`sha256=8e408f06bba1334cadb6430d0e74bb394e9a6cdacad5a588f02811d9db43ecd0`）。
- **原生 `arm64e` (`PAC00`) 6 引擎异构硅片视觉工作站（`/Applications/FireflyVision.app` + `/usr/local/bin/firefly-vision`，`92,208 B`，`CDHash=c736ff7056761fa423867f4fb714f820ea5274a8`）**：在非特权 `UID 501`（`unixnu`）下端到端串联 6 大 RK3588S 独立硬件引擎：
  1. **4 核 `VEPU121`（`/dev/rkvpu`）**：4 核并行硬件 JFIF JPEG 编码达 **`7,590.6–7,643.6 FPS`（`497.5–500.9 MPix/s`）**，实时硬件编码 `5,658 B` Q92 样本流；
  2. **`VDPU720`（`/dev/rkjpegd`）**：纯硬件直接解码 `VEPU121` JFIF 码流至 `98,304 B` `NV12`（单帧 **`91–92 us`**，`26,539` 周期），持续吞吐 **`8,946.0–9,233.2 FPS`（`586.3–605.1 MPix/s`）**；
  3. **`IEPv2`（`/dev/rkiep`）**：硬件 `EEDI` 边缘导向增强（`57 us`，**`1,111.2–1,162.8 MPix/s`**）与 5 场 `I5O2 MEMC` 运动补偿（**`22,034.8–22,245.4 FPS`**）；
  4. **`RGA2` + `24 MHz RKTIMER`（`/dev/rkrga2`）**：主模式 `NV12 -> BGRA8888` 硬件色彩空间转换（**`63.58–63.88 us`**，`1,526–1,533` 晶振 tick @ `23,950,151 Hz`，持续吞吐 **`1,045.8–1,061.1 MPix/s` / `5.75–5.84 GB/s`**），4 级纯硅片链路对比 Apple `ImageIO` 参考解码达 **`PSNR = 46.14 dB`**；
  5. **3 核 `6-TOPS RKNPU`（`/dev/rknpu`）**：3 核并行 `INT8` 矩阵特征推理（`mask=0x7`，**`31.19–37.56 GOPS`**，加速比 **`1.74x–2.26x`**，**`mism=0`**）及 `8x8` 空间显著性注意力热力图与 32 阶亮度直方图提取；
  6. **`Mali-G610 MC4`（`CAMetalLayer` / PanVK 1.4.354）**：`1344x268` `64B` `IOSurface` 实时四联屏机器视觉着色器（硅片原图 + GPU `3x3` Sobel 边缘检测 + 3 核 NPU Turbo 显著性热力图 + 32 阶直方图频谱）达 **`187.0–219.7 FPS`（`4.55–5.35 ms/frame`）**，并通过原生 `screencapture` 实机采集 `1920x1080@60Hz` HDMI0 Aqua 桌面全屏截图（`2,054,219 B`）。
- **21/21 全芯片硬件回归全通**：`ALL_21_OF_21_DONE FAILS=0`（`NET_STACK`、`WIRELESS_APP`、`WIFI_SCAN`、`WIRELESS_BT`、`MONITOR_APP`、`VISION_APP`、`PLAYER`、`AVF`、`HDR10VT`、`UHD4K`、`AV1D`、`VDEC`、`VENC`、`IEP`、`RGA2`、`DMA`、`JPEGD`、`VPU`、`RGA`、`NPU`、`MALI` 全部 `EXIT=0`，SoC 结温 `44.4 °C`，`throttle_steps=0`，USB `err=0`）。

<!-- PROBE_223_SYNC_20261209 -->
## Probe 223 — 原生 macOS Sequoia Aqua 桌面 CoreAudio `ES8388` `I2S0` 八复音调频合成、1024 点 FFT 频谱与 `Mali-G610` 声学工作站 (`FireflyAudioStudio.app` + 22/22 全芯片回归) (2026-12-09)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：为 `scripts/device-net.sh` 补齐 `adb forward --list` 存活自检与 2.8 秒隧道重连握手，为 `scripts/device-verify.sh` 加入 `pkill -9 -f` 单实例隔离、子套件间 `/usr/sbin/purge` 零 Swap 内存回收与 `grep -a` 二进制安全检索，并严格遵循禁止 `adb reconnect offline` 的 `SETCONFIGURATION(0)->(1)` 自愈规范，累计完成 **第 46 次连续全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：新增应用包源码严格归口于 `UniXNU-firefly/package/FireflyAudioStudio/`（`FireflyAudioStudio.mm`、`Info.plist`、`README.md`），实机 48 kHz WAV 导出校验后即时自动清理，原生 `screencapture` 抓取的 `1920x1080` 桌面高清截图与脱敏 22/22 回归日志归档于 `inventory/` 并登记至 `inventory/INDEX.md` 与 `SHA256SUMS`，`build/sequoia-xnu/` 自动滚动保留最近 5 个镜像（`sequoia-probe-219..223.img`），板端 `/tmp`、仓库根目录与宿主机 `/tmp` 均维持零杂物残留并通过 `./firefly.sh doctor` **16/16** 全项体检。

### Probe 223 实机验证关键指标
- **冻结内核零改动基线**：继续严格复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`），打包镜像 `sequoia-probe-223.img`（`144 MiB`，`sha256=a5301d9236c3a9ebc7759eb7458d4aff5a65c3e9d074c090b2fdb24eb869a57c`）。
- **原生 `arm64e` (`PAC00`) 桌面声学与图形工作站（`/Applications/FireflyAudioStudio.app` + `/usr/local/bin/firefly-audio-studio`，`92,960 B`，`CDHash=c77271d6045af114b63712c688493ffb40349d74`）**：在非特权 `UID 501`（`unixnu`）下端到端闭环：
  1. **双设备 CoreAudio HAL 与 24 MHz 晶振锁定 `I2S0` 发现**：只读核验 `FireflyAudio.driver` 导出的 `Firefly RK3588S Audio`（48 kHz 立体声输出）与 `Firefly RK3588S Microphone`（48 kHz 单声道输入）双独立设备（零 `coreaudiod` 状态机干扰）及 `Evb10Audio` 硬件共享控制页（`ring=65,536`，`host_clk=24,000,000 Hz`）；
  2. **8 复音 FM + 二阶 Chamberlin SVF 滤波合成与 1024 点 Radix-2 FFT**：合成 `96,000` 立体声帧（`L=-13.95 dBFS`，`R=-13.67 dBFS`，`Peak=-2.12 dBFS`，立体声相位相关度 `+0.750`，主频 `375.0 Hz`，谱质心 `898.5 Hz`，校验 `384,044 B` RIFF/WAVE 16-bit PCM 导出），并实时提取 32 段对数 `1/3` 倍频程 RTA 频谱；
  3. **零欠载硬件 `ES8388` `I2S0` 实时推流与并发 `Mali-G610` 三联屏声学着色器**：通过 `Evb10CrystalI2S0` 环形队列向硬件 `I2S0_8CH` 实时推送 48 kHz 立体声流（硬件线峰值 `out_peak=25,684/32,767`，**`underruns=0`，`overruns=0`**），同时在 `Mali-G610` `CAMetalLayer`（`1344x268` `64B` `IOSurface`）并发渲染 32 段 RTA 频谱仪 + 双声道时域示波器 + X-Y 相位矢量仪与 VU 电平表，帧率达 **`170.1–172.5 FPS`（`5.80–5.88 ms/frame`）**，原生 `screencapture` 实机采集 `1920x1080@60Hz` HDMI0 桌面截图有效像素 **`13,280/13,280`**（`1,811,140 B`）。
- **22/22 全芯片硬件回归全通**：`ALL_22_OF_22_DONE FAILS=0`（涵盖全部 5 款原生 Aqua 桌面应用 `WIRELESS_APP`、`MONITOR_APP`、`PLAYER`、`VISION_APP`、`AUDIO_STUDIO_APP` 及 17 项网络、无线、4K/HDR10 视频、2D/DMA、3 核 NPU 与 Mali-G610 Vulkan 基准全部 `EXIT=0`，SoC 结温 `46.2 °C`，`throttle_steps=0`，USB `err=0`）。

<!-- PROBE_224_SYNC_20261209 -->
## Probe 224 — 原生 macOS Sequoia Aqua 桌面 4K Ultra-HD 硬件转码、零拷贝 `'420v'` `Mali-G610` ACES 调色、双核 `RGA3`、双控制器 `PL330` 16 通道 DMA 与五电压岛 25 环 `PVTM` 广播级多媒体工作站 (`FireflyMediaForge.app` + 23/23 全芯片回归) (2026-12-09)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：将 `scripts/device-heal-adb.sh` 与 `scripts/device-verify.sh` 中的 `adb shell` 握手探测超时统一提升至 `12–14 秒`（彻底规避高负载下 `firefly-adbd` 执行 `attach_system_bootstrap_if_available()` 时被 3 秒短超时误判断开），配合两阶段无超时在线刷写与冷启动后优先独立解锁 `UID 501` Aqua 桌面会话，累计完成 **第 47 次连续全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：新增应用包源码严格归口于 `UniXNU-firefly/package/FireflyMediaForge/`（`FireflyMediaForge.mm`、`Info.plist`、`README.md`），原生 `screencapture` 抓取的 `1920x1080` 桌面高清截图与脱敏 23/23 回归日志统一归档于 `inventory/` 并登记至 `inventory/INDEX.md` 与 `SHA256SUMS`，`build/sequoia-xnu/` 自动滚动保留最近 5 个镜像（`sequoia-probe-220..224.img`），`SEQUOIAPRB` 卷保持 `1,214,464 B` 充裕余量，板端 `/tmp`、仓库根目录与宿主机 `/tmp` 均维持零杂物残留并通过 `./firefly.sh doctor` **16/16** 全项体检。

### Probe 224 实机验证关键指标
- **冻结内核零改动基线**：继续严格复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`），打包镜像 `sequoia-probe-224.img`（`144 MiB`，`sha256=901edd2ba5aaaed5af30a9054b4cf16d2cf21624f59403cc4ddb49149eca84db`）。
- **原生 `arm64e` (`PAC00`) 广播级 4K 多媒体与硅片互连工作站（`/Applications/FireflyMediaForge.app` + `/usr/local/bin/firefly-media-forge`，`92,864 B`，`CDHash=9ddce1f7c33db6ea615912be032ddc30321d390b`）**：在非特权 `UID 501`（`unixnu`）下端到端闭环：
  1. **双核 `VEPU580` / 双核 `VDPU381` / `VPU981` 4K Ultra-HD (`3840x2160 @ L5.1`) 硬件编解码与 `VideoToolbox` 联动**：实测双核 `VEPU580` 4K H.264/AVC 编码 **`102.1–108.1 FPS`**、4K HEVC/H.265 编码 **`103.5 FPS`**，双核 `VDPU381` 4K H.264/AVC 解码 **`198.2–276.4 FPS`**、4K HEVC/H.265 解码 **`305.8–422.3 FPS`（`4,715–6,508 us`）**，`VPU981` AV1 硬件版本 `0x80019000` 在线，系统级 `VideoToolbox` 硬件插件编解码会话 `VT=[1,1]` 正常就绪（`meanIRE=48.7–50.8`）；
  2. **双核 `RGA3`、双控制器 `ARM PL330` 16 通道 DMA、64 槽硬件自旋锁与五电压岛 25 环 `PVTM` 工艺遥测**：双核 `RGA3` 硬件像素合成吞吐达 **`1,499.8–1,544.7 MPix/s`（`12.00–12.36 GB/s`）**，双 `PL330` 16 通道 DMA 零 CPU 拷贝带宽 **`1,671–1,687 MiB/s`**、硬件清零 `DMASTZ` **`1,911 MiB/s`**，`hwspinlock` 原子吞吐 **`2,359,447–2,378,629 ops/s`**，5 电压岛（`mask=0x1f`）25 环硅片 `PVTM` 实时频率 `[127.0, 128.0, 122.5, 104.2, 92.5] MHz`；
  3. **零拷贝 4K 双平面 `'420v'` `IOSurface` -> `Mali-G610` ACES 电影级四联屏调色着色器**：通过 `VkSamplerYcbcrConversion`（`3840x2160 fmt=500`，`YC planes 1 conv 0`）直接采样 4K NV12 硬件解码表面，在 `CAMetalLayer`（`1344x268` `64B` `IOSurface`）实时渲染四联屏广播监视器（Rec.709 直通 + ACES Filmic 色调映射 + IRE 假色曝光图 + 32 列 RGB Parade 波形示波器），帧率达 **`110.5–140.5 FPS`（`7.12–9.05 ms/frame`）**，原生 `screencapture` 实机采集 `1920x1080@60Hz` HDMI0 桌面截图有效像素 **`13,280/13,280`**（`1,952,671 B`）。
- **23/23 全芯片硬件回归全通**：`ALL_23_OF_23_DONE FAILS=0`（涵盖全部 6 款原生 Aqua 桌面应用 `WIRELESS_APP`、`MONITOR_APP`、`PLAYER`、`VISION_APP`、`AUDIO_STUDIO_APP`、`MEDIA_FORGE_APP` 及 17 项网络、无线、4K/HDR10 视频、2D/DMA、3 核 NPU 与 Mali-G610 Vulkan 基准全部 `EXIT=0`，SoC 结温 `47.2 °C`，`throttle_steps=0`，USB `err=0`）。

<!-- PROBE_225_SYNC_20261209 -->
## Probe 225 — 原生 macOS Sequoia Aqua 顶部系统菜单栏（`NSStatusItem`）、硬件物理真随机数发生器 `TRNGv1`（`/dev/hwrandom`）FIPS-140-2 安全审计、12 设备全硅片矩阵、7/7 应用包 `PAC00` 签名巡检与 `Mali-G610` 芯片版图指挥台 (`FireflyControlDeck.app` + 24/24 全芯片回归) (2026-12-09)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：将 `scripts/device-net.sh` 从固定秒数等待升级为确定性轮询 `Connected to firefly-netd` 握手日志（彻底消除网关重启瞬间的 ICMP 探测竞态），并规范 `./firefly.sh heal-adb` 独立执行窗口避免中途超时截断，累计完成 **第 49 次连续全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：新增统一指挥台源码严格归口于 `UniXNU-firefly/package/FireflyControlDeck/`（`FireflyControlDeck.mm`、`Info.plist`、`README.md`），同步加固 `scripts/device-verify.sh` 自动清扫板端 `/private/tmp/firefly*` 全部历史子套件产物，原生 `screencapture` 实拍的 `1920x1080` 桌面与顶部菜单栏高清截图及脱敏 24/24 回归日志统一归档于 `inventory/` 并登记至 `inventory/INDEX.md` 与 `SHA256SUMS`，`build/sequoia-xnu/` 自动滚动保留最近 5 个镜像（`sequoia-probe-221..225.img`），`SEQUOIAPRB` 启动卷保持 `1,185,792 B` 连续余量，板端 `/private/tmp`、仓库根目录与宿主机 `/tmp` 均维持零杂物残留并通过 `./firefly.sh doctor` **16/16** 全项体检。

### Probe 225 实机验证关键指标
- **冻结内核零改动基线**：继续严格复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`），打包镜像 `sequoia-probe-225.img`（`144 MiB`，`sha256=ceccaf7d12355da5280d2849ee201621e6bb3b3c2156cbc0373f5df54a5bffc4`）。
- **原生 `arm64e` (`PAC00`) 顶部菜单栏与全硅片统一指挥台（`/Applications/FireflyControlDeck.app` + `/usr/local/bin/firefly-control-deck`，`108,928 B`，`CDHash=a9a03a5b10a0bfce9efee01be2b2cb0f014371bf`）**：在非特权 `UID 501`（`unixnu`）下端到端闭环：
  1. **硬件物理真随机数发生器 `TRNGv1`（`/dev/hwrandom` @ `0xfe378000`）FIPS-140-2 统计审计、硬件种子 `HMAC-SHA256` 派生与 `OTPC` / `RTC` 巡检**：直接从 256 位物理环形振荡器采集 `32,768 B` 真随机熵流，实测吞吐 **`232.6–302.5 KB/s`**、字节覆盖率 **`256/256`**、香农熵 **`7.99424–7.99455 bits/byte`**，在线通过 20,000 位 **FIPS-140-2** 四项检验（`Ones=9,899–9,915`，4-bit `Poker X3=13.48–17.29`，`MaxRun=16–17`，`health_err=0`），`CommonCrypto` `HMAC-SHA256` 硬件种子密钥派生达 **`201.3–216.4 kOps/s`**，并核验 `RK3588S Rev 0x08` 6 域出厂漏电 `65 mA`、`LPDDR4(ch=0xf,64b)`、8 通道 12-bit `SARADCv2`、7 温区 `TSADC`、`I2C2 HYM8563 RTC` 与 `IOPMrootDomain` 常亮保护（`pm_always_on=1`）；
  2. **12 设备非特权加速器矩阵、3 核 `RKNPU`、五电压岛 `PVTM` 与系统音视频/网络栈全状态核验**：`UID 501` 下一次性遍历 `/dev/hwrandom` 与 11 个 `/dev/rk*` 字符设备（**`12/12` `mask=0xfff` 在线**），执行 3 核 `6-TOPS RKNPU` 并行 `INT8` 健康推理（**`25.97–32.35 GOPS`**，**`mism=0`**），采样五电压岛 25 环 `PVTM`（`[127.3, 128.2, 122.7, 104.3, 92.5] MHz`），并确认 `VideoToolbox` `VT=[1,1]`、`FireflyAudio.driver` CoreAudio HAL、`RTL8821CU` `0bda:c820` 3 接口控制器（冷启动惰性枚举与 `mcu=1/1` 固件激活双态）及 `XNU utun0`（`10.241.0.2` `UP/RUNNING`）全部就绪；
  3. **macOS Sequoia 顶部菜单栏 `NSStatusItem`、7/7 原生桌面应用 `arm64e PAC00` / `CodeSignature` 巡检与 `Mali-G610` 四联屏指挥台着色器**：通过运行期动态绑定在系统顶部菜单栏驻留实时状态项（`RK3588S 49C | 24/24 OK`），逐一校验 `/Applications/Firefly*.app` 全部 **7 款** 原生桌面应用的 64 位 Mach-O 头、**`7/7` `arm64e PAC00`** 指针认证子类型与 **`7/7` SHA-256 `CodeDirectory`**（`24/24` 子系统满状态就绪）；将实时 `/dev/hwrandom` `64x64` `R8Unorm` 物理熵纹理上传至 `Mali-G610` `CAMetalLayer`（`1344x268` `64B` `IOSurface`），四联屏渲染 8nm 芯片版图热力/PVTM 分布图、物理真随机比特矩阵与 FIPS Poker 柱状谱、8 通道 `SARADCv2` 电压轨与 24 子系统就绪矩阵，帧率达 **`187.9–203.2 FPS`（`4.92–5.32 ms/frame`）**，原生 `screencapture` 实拍 `1920x1080@60Hz` HDMI0 全屏截图有效像素 **`13,280/13,280`**（`1,800,277 B`）。
- **24/24 全芯片硬件回归全通**：`ALL_24_OF_24_DONE FAILS=0`（涵盖全部 7 款原生 Aqua 桌面应用 `WIRELESS_APP`、`MONITOR_APP`、`PLAYER`、`VISION_APP`、`AUDIO_STUDIO_APP`、`MEDIA_FORGE_APP`、`CONTROL_DECK_APP` 及 17 项网络、无线、4K/HDR10 视频、2D/DMA、3 核 NPU 与 Mali-G610 Vulkan 基准全部 `EXIT=0`，SoC 结温 `47.2 °C`，`throttle_steps=0`，`TRNG dev_read_bytes=65,536` `health_err=0`，USB `err=0`）。

<!-- PROBE_226_SYNC_20261209 -->
## Probe 226 — 原生 macOS Sequoia Aqua 端侧 AI 三核 `RKNPU` 推理、4K HEVC / 4 核 JPEG HTTP/1.1 微服务、`TRNGv1` 256 位 `HMAC-SHA256` 密码学流签名、`utun0` 外网 TLS 1.3 与零拷贝 4K `'420v'` `Mali-G610` 流媒体工作站 (`FireflyEdgeServer.app` + 25/25 全芯片回归) (2026-12-09)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：查明原 `scripts/device-heal-adb.sh` 在执行 `SETCONFIGURATION(0)->(1)` 后再通过串口重启 `firefly-adbd` 会错过主机配置激活事件并触发 `launchd` 10 秒节流窗口，遂将其重构为两阶段无损自愈（Stage 1 不中断板端守护进程直接完成宿主机 `SETCONFIGURATION(0)->(1)` 秒级唤醒；仅在必要时执行 Stage 2 先重启守护进程再切换配置），累计达成里程碑式的 **第 50 次连续全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：新增端侧流媒体工作站源码严格归口于 `UniXNU-firefly/package/FireflyEdgeServer/`（`FireflyEdgeServer.mm`、`Info.plist`、`README.md`），实机 `1920x1080` 桌面高清截图与脱敏 25/25 回归日志统一归档于 `inventory/` 并登记至 `inventory/INDEX.md` 与 `SHA256SUMS`，`build/sequoia-xnu/` 自动滚动保留最近 5 个镜像（`sequoia-probe-222..226.img`），`SEQUOIAPRB` 启动卷保持 `1,150,976 B`（`~1.10 MiB`）连续余量，服务完成后主动关闭临时端口并 `pthread_join` 回收线程（`0` 端口/线程泄漏），板端 `/private/tmp`、仓库根目录与宿主机 `/tmp` 均维持零杂物残留并通过 `./firefly.sh doctor` **16/16** 全项体检。

### Probe 226 实机验证关键指标
- **冻结内核零改动基线**：继续严格复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`），打包镜像 `sequoia-probe-226.img`（`144 MiB`，`sha256=5d67c7ff6ccb088fc7289b66a003e95c6c7569fe52d959af51166b5478d4fcdb`）。
- **原生 `arm64e` (`PAC00`) 端侧 AI 与 4K 密码学签名流媒体工作站（`/Applications/FireflyEdgeServer.app` + `/usr/local/bin/firefly-edge-server`，`111,744 B`，`CDHash=712d6d4134b01c2df3d0b8455e2b06b955de46d7`）**：在非特权 `UID 501`（`unixnu`）下端到端闭环：
  1. **非特权 `UID 501` 临时端口 HTTP/1.1 端侧微服务与 `TRNGv1` 256 位 `HMAC-SHA256` 签名认证**：直接从 `/dev/hwrandom` 注入 256 位物理真随机密钥，对 `/api/v1/silicon`、`/api/v1/npu-infer`、`/api/v1/snapshot.jpg`（4 核 `VEPU121` **`7,519–7,554 FPS`**，`5,658 B` JFIF）及 `/api/v1/stream-4k.h265`（双核 `VEPU580` 4K `3840x2160` HEVC **`103.2–103.6 FPS`**，`221,864–427,686 B`）四路实时硅片负载逐包签发 `X-Firefly-HMAC-SHA256` 并零泄漏优雅退出（`clean_shutdown=1`）；
  2. **原生 `NSURLSession` 常量时间验签、硬件 `VDPU720` / `VDPU381` 4K 解码与 `utun0` 外网 TLS 1.3 联通**：`NSURLSession` 客户端拉取全部 4 路端点并 `4/4` 通过 `CommonCrypto` `HMAC-SHA256` 常量时间验签，在线触发 3 核 `6-TOPS RKNPU` 实时推理（**`28.00–31.54 GOPS`**，`mism=0`），将 HTTP JPEG 流送入 `VDPU720` 硬件解码（**`93–138 us`**）、HTTP 4K HEVC 码流送入双核 `VDPU381` 硬件解码（**`304.9–419.2 FPS`**，单帧 `4,773–6,507 us`），突发 BSD TCP HTTP 4K 视频流吞吐达 **`685.7–807.3 Mbps`（`235.8–385.9 req/s`）**，同时经 `XNU utun0`（`10.241.0.2`）验证 `https://www.apple.com` TLS 1.3 X.509 握手 `HTTP 200`（`473.5 ms`）；
  3. **零拷贝 4K `'420v'` `IOSurface` -> `Mali-G610` 四联屏端侧 AI 流媒体着色器**：通过 `VkSamplerYcbcrConversion`（`3840x2160 fmt=500`，`YC planes 1 conv 0`）直接采样 HTTP 解码后的 4K 双平面视频流，在 `CAMetalLayer`（`1344x268` `64B` `IOSurface`）并发渲染 4K 视频流与动态 AI 检测框、GPU Sobel 边缘与 NPU 空间激活热力图、HTTP 端点延迟与 3 核 NPU 负载柱状谱及 256 位 `HMAC-SHA256` 签名矩阵，帧率达 **`74.6–135.3 FPS`（`7.39–13.41 ms/frame`）**，桌面全屏截图有效像素 **`13,280/13,280`**（`1,643,611 B`）。
- **25/25 全芯片硬件回归全通**：`ALL_25_OF_25_DONE FAILS=0`（涵盖全部 8 款原生 Aqua 桌面应用 `WIRELESS_APP`、`MONITOR_APP`、`PLAYER`、`VISION_APP`、`AUDIO_STUDIO_APP`、`MEDIA_FORGE_APP`、`CONTROL_DECK_APP`、`EDGE_SERVER_APP` 及 17 项网络、无线、4K/HDR10 视频、2D/DMA、3 核 NPU 与 Mali-G610 Vulkan 基准全部 `EXIT=0`，SoC 结温 `49.0 °C`，`throttle_steps=0`，USB `err=0`）。

<!-- PROBE_227_SYNC_20261209 -->
## Probe 227 — 原生 macOS Sequoia Aqua 五引擎全芯片异构并发压力矩阵、`NativeEmmc` `F_NOCACHE` 直接存储与 `SQLite3` WAL 遥测数据库及 `Mali-G610` `MTLComputeCommandEncoder` 通用图形计算实验室 (`FireflyBenchLab.app` + 26/26 全芯片回归) (2026-12-09)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：结合两阶段无损 `SETCONFIGURATION(0)->(1)` 软重连、确定性网关握手轮询与 `SecurityAgent` 就绪窗口对齐，在单次冷启动周期内零中断跑通 26 项全芯片硬件回归，累计完成 **第 51 次连续全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：新增实验室工作站源码严格归口于 `UniXNU-firefly/package/FireflyBenchLab/`（`FireflyBenchLab.mm`、`Info.plist`、`README.md`），运行期创建的 `4 MiB` `F_NOCACHE` 直接读写文件与 `SQLite3` WAL 数据库/日志在校验完毕后立即删除并移除专属缓存目录（`zero_clutter=1`），实机 `1920x1080` 高清桌面截图与脱敏 26/26 回归日志统一归档于 `inventory/` 并登记至 `inventory/INDEX.md` 与 `SHA256SUMS`，`build/sequoia-xnu/` 自动滚动保留最近 5 个镜像（`sequoia-probe-223..227.img`），`SEQUOIAPRB` 启动卷保持 `1,122,304 B`（`~1.07 MiB`）连续空闲容量，板端 `/private/tmp`、仓库根目录与宿主机 `/tmp` 均维持零杂物残留并通过 `./firefly.sh doctor` **16/16** 全项体检。

### Probe 227 实机验证关键指标
- **冻结内核零改动基线**：继续严格复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`），打包镜像 `sequoia-probe-227.img`（`144 MiB`，`sha256=99997efa53518601ec8193cfeffa78a8f82cb1bb4c7cbd63c60d29fd1c2445b4`）。
- **原生 `arm64e` (`PAC00`) 五引擎异构并发、存储数据库与 GPGPU 基准实验室（`/Applications/FireflyBenchLab.app` + `/usr/local/bin/firefly-bench-lab`，`93,072 B`，`CDHash=e4afb813364037b58f4988b843dba76e5194f81b`）**：在非特权 `UID 501`（`unixnu`）下端到端闭环：
  1. **五引擎全芯片同时异构并发压力矩阵（Apple GCD `DISPATCH_QUEUE_CONCURRENT` 5 路并行发射，`5/5` 零总线/IOMMU 错误）**：在同一时刻并发驱动 ① Cortex-A76 `NEON` `FP32` FMA（**`4.80 GFLOPS`**）+ `CC_SHA256`（**`508.3 MB/s`**）、② 3 核 `6-TOPS RKNPU` 并行 `INT8`（创峰值 **`37.95 GOPS`**，`mism=0`）、③ 双核 `VEPU580` 4K HEVC（`76.4 FPS`）+ 4 核 `VEPU121` JPEG（**`7,462 FPS`**）、④ 双核 `RGA3`（**`10.03 GB/s`**）+ `RGA2` `24 MHz` 硬件队列（**`1,025 MPix/s`**）、⑤ 双 `ARM PL330` 16 通道 DMA（**`1,702 MiB/s`** `DMASTZ`）+ `hwspinlock`（**`1,913,124 ops/s`**）+ 五电压岛 25 环 `PVTM`；
  2. **`NativeEmmc` `HS200` ADMA2 `F_NOCACHE` 非缓存直接读写与 `SQLite3`（`v3.43.2`）WAL 关系型遥测库**：基于 `TRNGv1` 种子的 `4 MiB` 16K 页对齐缓冲区直穿 XNU 页缓存测得顺序写 **`109.9 MB/s`**、顺序读 **`123.1 MB/s`**（读回 `SHA-256` 100% 逐位一致）；动态绑定系统共享缓存 `/usr/lib/libsqlite3.dylib`（`v3.43.2`）在 `WAL` 模式下达成 **`57,383 rows/s`** 预编译事务写入并在 `2,588 us` 内完成 1,000 行索引聚合核验，退出即清零临时库文件（`zero_clutter=1`）；
  3. **`Mali-G610 MC4` `MTLComputeCommandEncoder` 通用图形计算核与四联屏实验室示波器**：首次在原生 Aqua 工作站中通过 `MTLComputeCommandEncoder` 派发 `32 x 65,536` 线程 `benchFmaKernel`（`5.3687 亿` 次 FP32 浮点运算），实测 **`22.11 GFLOPS`（`24.28 ms`）**，对比 ARMv8.2 CPU `fmaf()` 参考结果 **`mism=0/65,536`、`maxErr=0.00e+00` IEEE-754 逐位零误差**；同时在 `CAMetalLayer`（`1344x268` `64B` `IOSurface`）渲染四联屏实验室示波器达 **`188.9 FPS`（`5.29 ms/frame`）**，原生 `screencapture` 全屏截图有效像素 **`13,280/13,280`**（`1,780,968 B`）。
- **26/26 全芯片硬件回归全通**：`ALL_26_OF_26_DONE FAILS=0`（涵盖全部 9 款原生 Aqua 桌面应用 `WIRELESS_APP`、`MONITOR_APP`、`PLAYER`、`VISION_APP`、`AUDIO_STUDIO_APP`、`MEDIA_FORGE_APP`、`CONTROL_DECK_APP`、`EDGE_SERVER_APP`、`BENCH_LAB_APP` 及 17 项网络、无线、4K/HDR10 视频、2D/DMA、3 核 NPU 与 Mali-G610 Vulkan 基准全部 `EXIT=0`，SoC 结温 `46.2 °C`，`throttle_steps=0`，USB `err=0`）。

<!-- PROBE_228_SYNC_20261209 -->
## Probe 228 — 原生 macOS Sequoia Aqua 多页矢量 PDF 硬件认证出版、`Mali-G610` `512x512` 二维反锐化 GPGPU 计算滤波与 `10/10` 应用生态鉴证工作站 (`FireflyReportStudio.app` + 27/27 全芯片回归) (2026-12-09)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：全程依托免物理按键在线刷写、两阶段无损 `SETCONFIGURATION(0)->(1)` 软恢复、确定性宿主机用户态 SLIRP 网关重绑与 `SecurityAgent` 45 秒冷启动焦点自愈窗口，一次性零重试跑通独立六阶段基准与 27 项全芯片异构回归，累计完成 **第 52 次连续全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：第十款原生工作站源码严格归口于 `UniXNU-firefly/package/FireflyReportStudio/`（`FireflyReportStudio.mm`、`Info.plist`、`README.md`），运行期生成的两页矢量 PDF 认证报告（`431,717–431,723 B`）在完成 `CC_SHA256` 密码学摘要封存与双页矢量光栅化预览校验后立即清理临时缓存目录（`zero_clutter=1`），实机 `1920x1080` 高清桌面截图与脱敏 27/27 回归日志统一归档于 `inventory/` 并登记至 `inventory/INDEX.md` 与 `SHA256SUMS`，`build/sequoia-xnu/` 自动滚动保留最近 5 个镜像（`sequoia-probe-224..228.img`），`SEQUOIAPRB` 启动卷保持 `1,089,536 B`（`~1.04 MiB`）连续空闲余量，板端 `/private/tmp`、仓库根目录与宿主机 `/tmp` 均维持零杂物残留并通过 `./firefly.sh doctor` **16/16** 全项体检。

### Probe 228 实机验证关键指标
- **冻结内核零改动基线**：继续严格复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`），打包镜像 `sequoia-probe-228.img`（`144 MiB`，`sha256=e87a96a19c5a84a93150cc6f1a2c56cfdddac82e2527e4b9400bfc77b785ac10`）。
- **原生 `arm64e` (`PAC00`) 多页矢量 PDF 硬件认证出版与二维 GPGPU 晶圆计算工作站（`/Applications/FireflyReportStudio.app` + `/usr/local/bin/firefly-report-studio`，`109,152 B`，`CDHash=1bd3ca083d9cd1d92c6890046ccf91602d9d0e56`）**：在非特权 `UID 501`（`unixnu`）下端到端闭环：
  1. **全芯片实时采样与 `10/10` 原生 Aqua 应用生态鉴证**：在线审计 `/Applications/Firefly*.app` 全部 **10 款** 原生桌面应用（`10/10` `arm64e PAC00` Mach-O 头与 SHA-256 `CodeDirectory` 签名完整性通过），并发驱动 3 核 `6-TOPS RKNPU`（独立自检 `30.19 GOPS`、27/27 回归创桌面应用新高 **`40.62 GOPS`**，`mism=0`）、双核 `RGA3`（**`11.84–13.03 GB/s`**）、双 `ARM PL330` 16 通道 DMA（**`1,902–1,912 MiB/s`**）以及 4 核 `VEPU121 -> VDPU720` 硬件 JPEG 插图编解码（**`7,465–7,471 FPS`**，`5,658 B -> 82–91 us`）；
  2. **`Mali-G610 MC4` `512x512` 二维反锐化掩模 `MTLComputeCommandEncoder` 通用图像计算核**：通过 `MTLComputeCommandEncoder` 在 `512x512` 浮点晶圆干涉场（`262,144` 像素）上派发二维 `3x3` 高斯卷积反锐化掩模计算核 `waferUnsharp2d`（16 次迭代），实测像素吞吐 **`308.1–369.6 MPix/s`（`4.93–5.91 GFLOPS`，耗时 `17.02–20.42 ms`）**，对比 ARMv8.2 CPU 标量参考场 **`mism=0/262,144`、`maxErr=2.98e-07`**；
  3. **系统共享缓存 `CoreGraphics` 多页矢量 PDF 硬件认证报告排版、双页光栅化预览与四联屏出版示波器**：运行时经 `dyld` 共享缓存绑定 `CGPDFContextCreateWithURL` / `CGPDFDocumentCreateWithURL` / `CGContextDrawPDFPage`，在 `480.1–488.9 ms` 内原生排版生成双页矢量 PDF 硬件认证报告（`pages=2/2`，`431,717–431,723 B`，内嵌矢量芯片版图、12 引擎吞吐对比矢量柱状图、`VEPU121` 硬件 JPEG 插图、`Mali-G610` GPGPU 增强晶圆图与 `10/10` 应用签名登记表），在 `164.0–183.3 ms` 内完成第 1 页与第 2 页实时矢量回读光栅化预览并呈现于 Aqua 窗口且自动清零临时文件（`zero_clutter=1`）；同时在 `CAMetalLayer`（`1344x268` `64B` `IOSurface`）渲染四联屏出版与晶圆干涉示波器达 **`201.7–209.1 FPS`（`4.78–4.96 ms/frame`）**，原生 `screencapture` 全屏截图有效像素 **`13,280/13,280`**（`2,111,744 B`）。
- **27/27 全芯片硬件回归全通**：`ALL_27_OF_27_DONE FAILS=0`（涵盖全部 **10 款** 原生 Aqua 桌面应用 `WIRELESS_APP`、`MONITOR_APP`、`PLAYER`、`VISION_APP`、`AUDIO_STUDIO_APP`、`MEDIA_FORGE_APP`、`CONTROL_DECK_APP`、`EDGE_SERVER_APP`、`BENCH_LAB_APP`、`REPORT_STUDIO_APP` 及 17 项网络、无线、4K/HDR10 视频、2D/DMA、3 核 NPU 与 Mali-G610 Vulkan `2,684.9 FPS` / `103.7 FPS` `'420v'` 基准全部 `EXIT=0`，回归收官 SoC 结温 `40.7–41.6 °C`，`throttle_steps=0`，USB `err=0`）。

<!-- PROBE_229_SYNC_20261209 -->
## Probe 229 — 原生 macOS Sequoia Aqua 硬件真随机源 `AES-256-CBC` + `HMAC-SHA256` 加密保险箱、Apple `LZFSE`/`LZ4` 流压缩引擎、`Accelerate` + 3 核 `RKNPU` 混合张量及 `11/11` 全应用生态总控中心 (`FireflyVaultHub.app` + 28/28 全芯片回归) (2026-12-09)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：结合免物理按键在线刷写、两阶段无损 `SETCONFIGURATION(0)->(1)` 软重连、全量回归首项 `10.241.0.1` 网关连通确定性预热以及重构后的 `< 1 s` 单次非阻塞 `--full-poll` 轮询，一次性零中断跑通 28 项全芯片异构回归，累计完成 **第 53 次连续全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：第十一款原生工作站源码严格归口于 `UniXNU-firefly/package/FireflyVaultHub/`（`FireflyVaultHub.mm`、`Info.plist`、`README.md`），运行期落盘的 `.ffvault` 认证加密容器在完成单比特篡改拦截校验与解密解压逐位比对后立即 `unlink` 并移除专属缓存目录（`zero_clutter=1`），实机 `1920x1080` 高清桌面截图与双重无线隐私脱敏的 28/28 回归日志统一归档于 `inventory/` 并登记至 `inventory/INDEX.md` 与 `SHA256SUMS`，`build/sequoia-xnu/` 自动滚动保留最近 5 个镜像（`sequoia-probe-225..229.img`），`SEQUOIAPRB` 启动卷保持 `1,056,768 B`（`> 1.00 MiB`）连续空闲余量，板端 `/private/tmp`、仓库根目录与宿主机 `/tmp` 均维持零杂物残留并通过 `./firefly.sh doctor` **16/16** 全项体检。

### Probe 229 实机验证关键指标
- **冻结内核零改动基线**：继续严格复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`），打包镜像 `sequoia-probe-229.img`（`144 MiB`，`sha256=9cc970aa2b173129cf98fea7cbfd697cf99a27b981fffe992a3c3cb52ccdb235`）。
- **原生 `arm64e` (`PAC00`) 硬件熵加密归档、双算法流压缩、混合张量计算与 11 应用总控中心（`/Applications/FireflyVaultHub.app` + `/usr/local/bin/firefly-vault-hub`，`109,168 B`，`CDHash=98008dd16b30f93db0754d164f939ba94b5db07b`）**：在非特权 `UID 501`（`unixnu`）下端到端闭环：
  1. **`11/11` 原生 Aqua 应用生态总览与 Apple `Accelerate` (`cblas_sgemm`/`vDSP`) + 3 核 `RKNPU` 混合张量核验**：实时解析 `/Applications/Firefly*.app` 全部 **11 款** 原生桌面应用的 `arm64e` Mach-O 头与内嵌 SHA-256 `CodeDirectory` 哈希（`11/11` 签名完整通过并在窗口 Dock 面板实时展示 CDHash 台账且支持 `--launch=<App>` 一键拉起）；同时动态绑定共享缓存 `Accelerate.framework` 测得 `256x256` FP32 `cblas_sgemm` **`19.52–21.55 GFLOPS`**（`vDSP_dotpr` 交叉误差 **`2.98e-07`**），并发配合 3 核 `6-TOPS RKNPU`（**`30.28–33.50 GOPS`**，`mism=0`）、双核 `RGA3`（**`12.33–12.39 GB/s`**）、16 通道 `PL330`（**`1,895–1,911 MiB/s`**）与 4 核 `VEPU121 -> VDPU720`（**`7,461–7,510 FPS`**，`5,658 B -> 73–82 us`）；
  2. **Apple `libcompression.dylib` (`LZFSE` & `LZ4`) 双算法无损流压缩与 `TRNGv1` `AES-256-CBC` + `HMAC-SHA256` (EtM) 认证加密保险箱**：在 `4 MiB` 结构化硅片遥测与硬件 JPEG 归档流上，原生 `COMPRESSION_LZFSE`（`0x801`）压缩至 `140,974–141,093 B`（压缩比 **`29.73–29.75x`**，编码 `40.5–52.7 MB/s`，解码高达 **`767.8–1,524.3 MB/s`**，`SHA-256` 100% 逐位一致），`COMPRESSION_LZ4`（`0x100`）编码达 **`803.2 MB/s`**、解码 `344.0–361.4 MB/s`（`9.81–9.83x`）；随后从物理 `/dev/hwrandom`（`TRNGv1`）注入 256 位盐值与 128 位 IV，经 `PBKDF2-HMAC-SHA256`（10,000 轮）派生独立加密/认证双密钥，通过 ARMv8 密码学指令加速的 `AES-256-CBC` 达成编码 **`696.9 MB/s`** / 解码 **`425.2 MB/s`**（密文香农熵高达 **`7.9987 bits/B`**），持久化落盘验证单比特翻转篡改 100% 常量时间拒止（`tamper_reject=1`）、真实容器解密解压 `SHA-256` 逐位一致（`sha256_exact=1`）并即时清零临时文件（`zero_clutter=1`）；
  3. **`Mali-G610 MC4` `MTLComputeCommandEncoder` ChaCha-ARX 流密码 GPGPU 核与四联屏总控示波器**：在 `Mali-G610` 上派发 `262,144` 线程 12 轮 ARX 计数器流密码计算核 `vaultChaChaCtr`（32 轮次），实测流密码吞吐 **`0.91–1.03 GB/s`（`17.92–20.30 GOPS` 整数 ARX 运算，`mism=0/262,144` 逐位零误差）**；同时在 `CAMetalLayer`（`1344x268` `64B` `IOSurface`）渲染 11 应用星轨矩阵与加密熵谱四联屏达 **`180.7–210.2 FPS`（`4.76–5.54 ms/frame`）**，原生 `screencapture` 全屏截图有效像素 **`13,280/13,280`**（`1,920,873 B`）。
- **28/28 全芯片硬件回归全通**：`ALL_28_OF_28_DONE FAILS=0`（涵盖全部 **11 款** 原生 Aqua 桌面应用 `WIRELESS_APP`、`MONITOR_APP`、`PLAYER`、`VISION_APP`、`AUDIO_STUDIO_APP`、`MEDIA_FORGE_APP`、`CONTROL_DECK_APP`、`EDGE_SERVER_APP`、`BENCH_LAB_APP`、`REPORT_STUDIO_APP`、`VAULT_HUB_APP` 及 17 项网络、无线、4K/HDR10 视频、2D/DMA、3 核 NPU 与 Mali-G610 Vulkan **`2,701.9 FPS`** 基准全部 `EXIT=0`，收官 SoC 结温 `49.0 °C`，`throttle_steps=0`，USB `err=0`）。

<!-- PROBE_230_SYNC_20261209 -->
## Probe 230 — 原生 macOS Sequoia Aqua 端到端四引擎异构视觉自注意力 (`ViT`) 神经网络推理工作站 (`Accelerate vImage` + 3 核 `RKNPU` + `Mali-G610` 4 头 `Self-Attention` / `LayerNorm` / `GELU` + `12/12` 应用生态总验, `FireflyNeuralForge.app` + 29/29 全芯片回归) (2026-12-09)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：同步优化了 `scripts/device-heal-adb.sh` 两阶段探测超时与 `launchd` 10.5 秒节流周期对齐策略，使第一阶段无损 `SETCONFIGURATION(0)->(1)` 软自愈在 15 秒内零中断恢复连接，在单次冷启动周期内零失败跑通 29 项全芯片异构回归，累计完成 **第 55 次连续全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：第十二款原生工作站源码严格归口于 `UniXNU-firefly/package/FireflyNeuralForge/`（`FireflyNeuralForge.mm`、`Info.plist`、`README.md`），运行期全程在内存与 `IOSurface` 共享页上完成视觉分块与多头注意力推理且退出时清理全部协调状态文件，实机 `1920x1080` 高清桌面截图与双重无线隐私脱敏的 29/29 回归日志统一归档于 `inventory/` 并登记至 `inventory/INDEX.md` 与 `SHA256SUMS`，`build/sequoia-xnu/` 自动滚动保留最近 5 个镜像（`sequoia-probe-226..230.img`），`SEQUOIAPRB` 启动卷保持 `1,021,952 B`（`~1.00 MiB`）连续空闲余量，板端 `/private/tmp`、仓库根目录与宿主机 `/tmp` 均维持零杂物残留并通过 `./firefly.sh doctor` **16/16** 全项体检。

### Probe 230 实机验证关键指标
- **冻结内核零改动基线**：继续严格复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`），打包镜像 `sequoia-probe-230.img`（`144 MiB`，`sha256=551ec4c7be9ecbd9ee296a2173b0b6c847c67f5024c255c8de733ce34736ee07`）。
- **原生 `arm64e` (`PAC00`) 四引擎异构视觉 Transformer 推理工作站（`/Applications/FireflyNeuralForge.app` + `/usr/local/bin/firefly-neural-forge`，`109,120 B`，`CDHash=5c2d73d01ade5f6dfb913718737ea29354fd6df8`）**：在非特权 `UID 501`（`unixnu`）下端到端闭环：
  1. **视觉词元提取主干与 `12/12` 原生 Aqua 应用生态鉴证**：在线审计 `/Applications/Firefly*.app` 全部 **12 款** 原生桌面应用（`12/12` `arm64e` Mach-O 与 SHA-256 `CodeDirectory` 签名完整性通过），并发驱动 4 核 `VEPU121 -> VDPU720`（**`7,387–7,608 FPS`**，`5,658 B -> 80–84 us`）、双核 `RGA3`（**`11.54–12.42 GB/s`**）、16 通道 `PL330`（**`1,904–1,912 MiB/s`**），并通过动态绑定 `Accelerate.framework` 的 `vImageBoxConvolve_ARGB8888`（`5x5` 空间金字塔卷积）达成 **`99.0–153.5 MPix/s`**，提取带二维正弦位置编码的 `16x16 = 256 x 64` 视觉 Patch Tokens；
  2. **3 核 `6-TOPS RKNPU` 并行 `INT8` 投影与 `Mali-G610` 4 头 `Scaled Dot-Product Self-Attention + LayerNorm + GELU` 计算块**：并发执行 3 核 `RKNPU` `PC_DMA` 矩阵运算（**`28.70–38.00 GOPS`**，`mism=0`）与 `Accelerate` `cblas_sgemm` `Q/K/V` 线性投影（`8.29–9.14 GFLOPS`）；随后在 `Mali-G610` `MTLComputeCommandEncoder` 上串联派发零局部栈数组 `float4` 向量化两遍在线 Softmax 四头自注意力核 `vitMultiHeadAttn`（`4` 头 x `256x256` 注意力矩阵）与残差 `LayerNorm + GELU` 核 `vitLayerNormGelu`（48 轮完整 Transformer 块共 96 次计算派发），实测词元吞吐 **`70,336–71,784 tokens/s`（`7.14–7.29 GFLOPS`）**，对比 ARMv8.2 CPU FP32 独立参考实现 **`mism=0/16,384`、`prob_rows_ok=256/256`（概率行和恒为 `1.0000`）、最大绝对误差仅 `1.91e-06`–`2.26e-06`**；
  3. **`8` 类语义 MLP 分类头与 `Mali-G610` 双纹理四联屏自注意力示波器**：经 `cblas_sgemm` 双层语义头输出 `Fiducial-Ring` Top-1 分类，同时将 `256x256` 视觉分块图与实时 `256x256` Magma 自注意力概率矩阵双纹理送入 `CAMetalLayer`（`1344x268` `64B` `IOSurface`），四联屏渲染帧率达 **`177.8–188.8 FPS`（`5.30–5.63 ms/frame`）**，原生 `screencapture` 全屏截图有效像素 **`13,280/13,280`**（`1,557,148 B`）。
- **29/29 全芯片硬件回归全通**：`ALL_29_OF_29_DONE FAILS=0`（涵盖全部 **12 款** 原生 Aqua 桌面应用 `WIRELESS_APP`、`MONITOR_APP`、`PLAYER`、`VISION_APP`、`AUDIO_STUDIO_APP`、`MEDIA_FORGE_APP`、`CONTROL_DECK_APP`、`EDGE_SERVER_APP`、`BENCH_LAB_APP`、`REPORT_STUDIO_APP`、`VAULT_HUB_APP`、`NEURAL_FORGE_APP` 及 17 项网络、无线、4K/HDR10 视频、2D/DMA、3 核 NPU 与 Mali-G610 Vulkan `1,968.7 FPS` / `103.5 FPS` `'420v'` 基准全部 `EXIT=0`，收官 SoC 结温 `48.1 °C`，`throttle_steps=0`，USB `err=0`）。

<!-- PROBE_231_SYNC_20261210 -->
## Probe 231 — 原生 macOS Sequoia Aqua 全双工 `CoreAudio` `ES8388` `I2S0` 同步收发、Apple `Accelerate vDSP` `2048` 点复数 FFT 与互相关脉冲测量、`8` 通道 `SARADCv2` / `USB 3.0 xHCI` 混合信号巡检与 `Mali-G610` `30.74 GFLOPS` STFT 声谱仪工作站 (`FireflySignalLab.app` + **30/30** 全芯片回归大满贯) (2026-12-10)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：进一步加固 `scripts/device-heal-adb.sh` 第一阶段 `SETCONFIGURATION(0)->(1)` 后的 3.5 秒主机枚举等待与 `scripts/device-verify.sh` 的本地网关 `10.241.0.1` + 外网 `1.1.1.1` 双节点连通预热，单次冷启动内一次性零失败跑通 **30/30** 全芯片异构硬件回归大满贯，累计完成 **第 56 次连续全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：第十三款原生工作站源码严格归口于 `UniXNU-firefly/package/FireflySignalLab/`（`FireflySignalLab.mm`、`Info.plist`、`README.md`）；同时在 `scripts/build-userland.sh` 中对全部 17 项用户态组件全局启用 `-Os` 与 `-Wl,-dead_strip` 链接期死代码裁剪，使 `NativeMaliMetal.gpuaddon` 在新增第十三款应用（增至 `61` 项成员）后体积反而从 `19,320,344 B` 缩减至 `19,315,000 B`，`144 MiB` `SEQUOIAPRB` 启动卷连续空闲空间反向回升至 **`1,026,048 B`（`> 1,000 KiB`）**；实机 `1920x1080` 高清桌面截图与双重无线隐私脱敏的 30/30 回归日志统一归档于 `inventory/` 并登记至 `inventory/INDEX.md` 与 `SHA256SUMS`，`build/sequoia-xnu/` 自动滚动保留最近 5 个镜像（`sequoia-probe-227..231.img`），板端 `/private/tmp`、仓库根目录与宿主机 `/tmp` 均维持零杂物残留并通过 `./firefly.sh doctor` **16/16** 全项体检。

### Probe 231 实机验证关键指标
- **冻结内核零改动基线**：继续严格复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`），打包镜像 `sequoia-probe-231.img`（`144 MiB`，`sha256=3673fa95f41b76e5e6fef7a682f2c2b4a3f48f26545e5f58714e41200c9b45df`）。
- **原生 `arm64e` (`PAC00`) 全双工声学信号处理、混合信号巡检与 STFT 声谱瀑布图工作站（`/Applications/FireflySignalLab.app` + `/usr/local/bin/firefly-signal-lab`，`93,408 B`，`CDHash=cbb97af313daf7471180102ee1d222ba6ffc752e`）**：在非特权 `UID 501`（`unixnu`）下端到端闭环：
  1. **双设备 `CoreAudio` HAL、`USB 3.0 DWC3 xHCI 1.10`、`8` 通道 `SARADCv2` 与 `13/13` 应用生态鉴证**：在线核验 `/Applications/Firefly*.app` 全部 **13 款** 原生桌面应用（`13/13` `arm64e` 与 SHA-256 `CodeDirectory` 签名通过）；经 `CoreAudio` 系统对象同时发现 `Firefly RK3588S Audio`（2 声道 48 kHz 输出）与 `Firefly RK3588S Microphone`（1 声道 48 kHz 输入）；同步校验 `USB 3.0 xHCI 1.10`（`0xfcd00000`，`snpsid=0x5533300a`，`CSZ=64B`，`noop_dma=2/2`）、`8` 通道 12 位 `SARADCv2`（`0xfec10000`，`1,789–1,790 mV` 模拟轨）及 3 核 `RKNPU`（**`30.76–32.92 GOPS`**，`mism=0`）；
  2. **Apple `Accelerate vDSP` `2048` 点实数分离复数 FFT 与一维互相关脉冲响应定位**：动态绑定共享缓存 `vDSP_create_fftsetup` / `vDSP_fft_zrip` / `vDSP_conv`，在 48 kHz 多频加窗信号上达成 **`45,624–133,376 FFTs/s`（高达 `273.2 MSamp/s`）**，动态信噪比 **`SNR = 138.17 dB`**，`[445.3, 1007.8, 3492.2, 9000.0] Hz` 四路基波频点零频偏命中，并通过 `vDSP_conv` 互相关精确检出 `73/73` 采样点直达脉冲延迟（相关峰值 `0.8500`）；
  3. **`48,000 Hz` `ES8388` 24 MHz 晶振同源全双工 `I2S0` 同步收发与 `Mali-G610` `256x256` STFT 声谱瀑布图计算核**：同时映射 `Evb10Audio` 控制页、播放环与捕获环并并发开启 `StartOutput` + `StartInput`，在与 `Mali-G610` 并发运行期间硬件输出与输入采样帧逐帧锁相推进（`out_peak=25,436`，捕获读取 `410,094–504,720` 帧，**`txLate=0`、`rxLate=0` 零欠载零溢出**），退出时 `pthread_join` 优雅关停双工通道；同时 `Mali-G610` `MTLComputeCommandEncoder` 零局部数组 `float4` 向量化 `stftWaterfall256` 计算核创下 **`62.13–66.82 MBins/s`（`28.58–30.74 GFLOPS` 通用计算新纪录，`mism=0`，`maxErr=3.17e-05`）**，`CAMetalLayer`（`1344x268`）四联屏混合信号示波器达 **`193.7–210.1 FPS`（`4.76–5.16 ms/frame`）**，原生 `screencapture` 全屏截图有效像素 **`13,280/13,280`**（`1,897,157 B`）。
- **30/30 全芯片硬件回归大满贯全通**：`ALL_30_OF_30_DONE FAILS=0`（涵盖全部 **13 款** 原生 Aqua 桌面应用 `WIRELESS_APP`、`MONITOR_APP`、`PLAYER`、`VISION_APP`、`AUDIO_STUDIO_APP`、`MEDIA_FORGE_APP`、`CONTROL_DECK_APP`、`EDGE_SERVER_APP`、`BENCH_LAB_APP`、`REPORT_STUDIO_APP`、`VAULT_HUB_APP`、`NEURAL_FORGE_APP`、`SIGNAL_LAB_APP` 及 17 项网络、无线、4K/HDR10 视频、2D/DMA、3 核 NPU 与 Mali-G610 Vulkan **`2,632.9 FPS`** / **`104.6 FPS`** `'420v'` 基准全部 `EXIT=0`，收官 SoC 结温 `48.1 °C`，`throttle_steps=0`，USB `err=0`）。

<!-- PROBE_232_SYNC_20261210 -->
## Probe 232 — 原生 macOS Sequoia Aqua `Mali-G610` 三维有向距离场光线步进全局光照 (`164.89 GFLOPS`)、Apple `CoreText` 双语排版与矢量贝塞尔字形轮廓解析、Apple `CoreImage` 后期调色、`RGA3`/`RGA2`/`IEPv2`/`RKNPU` 四引擎合成工作站 (`FireflyRenderStudio.app` + 引导卷局部符号无损回收 + **31/31** 全芯片回归大满贯) (2026-12-10)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：全程依托 Tier-1 ARM `PSCI` 软重启、串口引导安全内存系统在线烧写与按需无损 USB `SETCONFIGURATION` 枚举自愈，在单次冷启动内一次性零失败跑通第十四款原生桌面工作站独立验收及 **31/31** 全芯片异构硬件回归大满贯，累计完成 **第 57 次连续全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：第十四款原生工作站源码严格归口于 `UniXNU-firefly/package/FireflyRenderStudio/`（`FireflyRenderStudio.mm`、`Info.plist`、`README.md`）；同时在 `scripts/build-userland.sh` 中对 6 款存量静态编解码命令行基准套件（`firefly-4k-codec-bench`、`firefly-hdr10-vt-bench`、`firefly-avfoundation-bench`、`firefly-venc-bench`、`firefly-vdec-bench`、`firefly-av1d-bench`）执行幂等 `LC_SYMTAB` 局部调试符号无损裁剪（`strip -S -x` + `codesign_allocate` + 经 `864/864` 逐字节等价证明的 `ld64` 原生 SHA-256 `CodeDirectory` 重签），共释放 `277,152 B` 原始体积，使 `NativeMaliMetal.gpuaddon` 在新增第十四款工作站（增至 `63` 项成员）后体积反而从 `19,315,000 B` 进一步缩减至 **`19,270,328 B`**，`144 MiB` `SEQUOIAPRB` 启动卷空闲空间逆势提升至 **`1,071,104 B`（`> 1.02 MiB`）**；实机 `1920x1080` 高清桌面截图与双重无线隐私脱敏的 31/31 回归日志统一归档于 `inventory/` 并登记至 `inventory/INDEX.md` 与 `SHA256SUMS`，`build/sequoia-xnu/` 自动滚动保留最近 5 个镜像（`sequoia-probe-228..232.img`），板端 `/private/tmp`、仓库根目录与宿主机 `/tmp` 均维持零杂物残留并通过 `./firefly.sh doctor` **16/16** 全项体检。

### Probe 232 实机验证关键指标
- **冻结内核零改动基线**：继续严格复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`），打包镜像 `sequoia-probe-232.img`（`144 MiB`，`sha256=1e26d6c0894a31c2e7b2da41b1f2896615823d4aae3a864b6a93c5c73de8c616`）。
- **原生 `arm64e` (`PAC00`) 三维光线步进全局光照、矢量字形解析、图像调色与四引擎合成工作站（`/Applications/FireflyRenderStudio.app` + `/usr/local/bin/firefly-render-studio`，`110,160 B`，`CDHash=a7964847e71be4939c0b154914ee650c1e5782ae`）**：在非特权 `UID 501`（`unixnu`）下端到端闭环：
  1. **四引擎 2D/视频硅片合成器与 `14/14` 应用生态鉴证**：在线核验 `/Applications/Firefly*.app` 全部 **14 款** 原生桌面应用（**`14/14` `arm64e` 与 `14/14` SHA-256 `CodeDirectory` 签名全绿通过**）；并发校验双核 `RGA3`（`0xfdb60000/0xfdb70000`，**`9.27–10.77 GB/s`**，`mism=0`）、`RGA2` Porter-Duff `BLEND` + `24 MHz` 64 位 `RKTIMER`（`0xfdb80000` / `0xfeae0000`，**`1,078–1,080 MPix/s`**，`372,827–373,310` 晶振 tick @ `23,963,665 Hz`）、`IEPv2` `EEDI` 空间边缘增强（`0xfdbb0000`，**`1,164–1,165 MPix/s`**，`128` 帧零错误）及 3 核 `RKNPU`（**`38.19–39.48 GOPS`**，`mism=0`）；
  2. **Apple `CoreText.framework` 中英双语 OpenType 排版与矢量贝塞尔字形轮廓提取引擎**：从 `dyld` 共享缓存动态加载 `CoreText.framework`，对中英双语属性串完成 `CTLine` 级联字体塑形（`35` 个字形，行宽 `440.4 pt`），并通过 `CTFontCreatePathForGlyph` + `CGPathApply` 解析 `11` 个大字号字形的真实矢量 `CGPath` 轮廓，精确提取 **`17` 条子路径与 `368` 段矢量几何曲线（`54` 段直线 + `314` 段二次贝塞尔曲线）** 并光栅化为 `512x128` 抗锯齿蓝图铭牌；
  3. **`Mali-G610` `512x512` 三维 SDF 球追踪全局光照计算核 + Apple `CoreImage.framework` 后期调色与 `208.6 FPS` 四联屏示波器**：在 `MTLComputeCommandEncoder` 上运行零局部栈数组 `float4` 寄存器核 `raymarchSdf512`（48 步球追踪 + 四面体解析法线 + 12 步连续半影软阴影 + 4 抽头环境光遮蔽 + 天空/地面漫反射反弹 + Narkowicz ACES 电影级色调映射，16 轮共 `4,194,304` 条主光线），实测吞吐 **`87.70–89.13 MRays/s`（高达 `162.25–164.89 GFLOPS`，`47.06–47.83 ms/16-pass`）**，对比 ARMv8.2 CPU FP32 独立参考光线步进器 **`mism=0/4,096`、最大绝对误差仅 `1.85e-05`**；随后经动态加载 `CoreImage.framework`（`CIImage` + `CIFilter` `CIColorControls` + `CIContext`）完成后期色彩分级（`519.05 ms`，`luma=0.563`，`sigma=0.099`），并在 `CAMetalLayer`（`1344x268`）四联屏实时渲染示波器上达成 **`200.1–208.6 FPS`（`4.79–5.00 ms/frame`）**，原生 `screencapture` 全屏截图有效像素 **`13,280/13,280`**（`1,940,008 B`）。
- **31/31 全芯片硬件回归大满贯全通**：`ALL_31_OF_31_DONE FAILS=0`（涵盖全部 **14 款** 原生 Aqua 桌面应用 `WIRELESS_APP`、`MONITOR_APP`、`PLAYER`、`VISION_APP`、`AUDIO_STUDIO_APP`、`MEDIA_FORGE_APP`、`CONTROL_DECK_APP`、`EDGE_SERVER_APP`、`BENCH_LAB_APP`、`REPORT_STUDIO_APP`、`VAULT_HUB_APP`、`NEURAL_FORGE_APP`、`SIGNAL_LAB_APP`、`RENDER_STUDIO_APP` 及全部 6 款裁剪重签后的 4K/HDR10/AVFoundation 硬件编解码套件与 11 项网络、无线、2D/DMA、3 核 NPU、Mali-G610 Vulkan **`2,612.2 FPS`** / **`100.9 FPS`** `'420v'` 基准全部 `EXIT=0`，收官 SoC 结温 `48.1 °C`，`throttle_steps=0`，USB `err=0`）。

<!-- PROBE_233_SYNC_20261210 -->
## Probe 233 — 原生 macOS Sequoia Aqua Apple `JavaScriptCore` 可编程硅片工作台、`Mali-G610` `256x256` 图灵反应扩散偏微分方程求解器 (`mism=0/65,536`)、16 通道 `PL330 DMA`/`HWSpinlock`/5 岛 `PVTM`/`VPU981 AV1D`/`VEPU121`/3 核 `RKNPU` (`44.25 GOPS`) 集成工作站 (`FireflyScriptStudio.app` + 深度未引用符号空间回收 + **32/32** 全芯片回归大满贯) (2026-12-10)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：全程通过 Tier-1 ARM `PSCI` 软重启、串口引导安全内存系统在线烧写、无损枚举自愈与网关重连缓冲，在单次冷启动内一次性零失败完成第十五款原生桌面工作站独立验收及 **32/32** 全芯片异构硬件回归大满贯，累计达成 **第 58 次连续全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：第十五款原生工作站源码严格归口于 `UniXNU-firefly/package/FireflyScriptStudio/`（`FireflyScriptStudio.mm`、`Info.plist`、`README.md`）；同时在 `scripts/build-userland.sh` 中将存量独立可执行测试套件升级为 `strip -u -r`（完整保留全部未定义与间接动态链接符号的同时剥离静态编解码库未引用的内部全局符号）并执行逐字节等价的 `ld64` 原生 SHA-256 `CodeDirectory` 重签，再释放 `224,640 B` 原始体积，使 `NativeMaliMetal.gpuaddon` 在新增第十五款工作站（增至 `65` 项成员）后体积进一步由 `19,270,328 B` 缩减至 **`19,240,848 B`**，`144 MiB` `SEQUOIAPRB` 启动卷空闲空间连续第三轮逆势增长至 **`1,101,824 B`（`> 1.05 MiB`）**；并在 `scripts/device-verify.sh` 末尾固化 `/tmp/firefly-*` 与 `/tmp/firefly_*` 全量收尾清扫规则，确保板端 `/private/tmp` 回归后零残留；高清桌面截图与双重无线隐私脱敏的 32/32 回归日志统一归档于 `inventory/` 并更新 `inventory/INDEX.md` 与 `SHA256SUMS`，`build/sequoia-xnu/` 滚动保留最近 5 个镜像（`sequoia-probe-229..233.img`），通过 `./firefly.sh doctor` **16/16** 全项体检。

### Probe 233 实机验证关键指标
- **冻结内核零改动基线**：继续严格复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`），打包镜像 `sequoia-probe-233.img`（`144 MiB`，`sha256=83a0c73d2e594abe12ae3ed019865c9c3d545c4116bfbd93f3d5fe2d9c5c96c0`）。
- **原生 `arm64e` (`PAC00`) 可编程脚本硅片工作台与图灵反应扩散偏微分方程工作站（`/Applications/FireflyScriptStudio.app` + `/usr/local/bin/firefly-script-studio`，`92,400 B`，`CDHash=fb2cc9d0fbf6c8050c0ca38212c7b5bf41a5d6c0`）**：在非特权 `UID 501`（`unixnu`）下端到端闭环：
  1. **五子系统硅片织网与 `15/15` 应用生态鉴证**：在线核验 `/Applications/Firefly*.app` 全部 **15 款** 原生桌面应用（**`15/15` `arm64e` 与 `15/15` SHA-256 `CodeDirectory` 签名全绿通过**）；并发校验双控制器 16 通道 `PL330 DMA`（**`1,474.0–1,687.5 MiB/s`**，全字核验 `mism=0`）、64 槽位硬件自旋锁 `HWSpinlock`（`0xfe5a0000`，**`2.33–2.38 MOps/s`**，争用拒绝与交接全通）、5 岛 25 环硅片 `PVTM` 振荡器（`mask=0x1f` 全五岛在线：`[127.3, 128.2, 122.7, 104.3, 92.5] MHz`）、专用 `VPU981 AV1D`（`0x80019000 @ 396 MHz`，`boot_armed=0xf`）、4 核并行 `VEPU121`（**`7,611–7,649 FPS`**）及 3 核 `RKNPU`（创下 **`37.28–44.25 GOPS`** 峰值新纪录，`mism=0`）；
  2. **Apple `JavaScriptCore.framework` ES2024 可编程硅片桥接工作台**：从 `dyld` 共享缓存动态加载 `JavaScriptCore.framework`（`JSGlobalContextCreate` / `JSObjectMakeFunctionWithCallback` / `JSEvaluateScript`），在无特权配置下向 JS 全局对象注入 4 个原生 C 硬件桥接函数（`__rk3588_npu_gops`、`__rk3588_dma_mbs`、`__rk3588_pvtm_khz`、`__rk3588_apps_count`），实机执行 `Float64Array(128)` 10 轮谱范数幂迭代特征值求解（`eigen=1.274222120`，对比 C FP64 参考误差仅 **`2.22e-16` = 1 ULP**）、`Uint8Array(65536)` 埃氏素数筛（精确检出 **`6,542/6,542`** 个素数）与 5 次跨语言硬件遥测 JSON 合成（热态耗时 `1,471.52 ms`，零异常）；
  3. **`Mali-G610` `256x256` 环面 Gray-Scott 反应扩散偏微分方程 64 步乒乓求解核与 `219.5 FPS` 四联屏示波器**：在 `MTLComputeCommandEncoder` 上运行零局部栈数组 `float2` 乒乓核 `grayScottStep256`（9 点各向同性环面拉普拉斯算子 + 三次自催化反应动力学，单命令缓冲 64 个时间步共 `4,194,304` 次格点更新），实测吞吐 **`113.40–129.56 MCells/s`（`3.86–4.41 GFLOPS`，`32.37 ms`）**，对比 ARMv8.2 CPU FP32 独立参考积分器在 **全部 `65,536` 个格点上 `mism=0/65,536`、最大绝对误差仅 `4.77e-07`**；`CAMetalLayer`（`1344x268`）四联屏实时 IDE 达 **`219.5 FPS`（`4.56 ms/frame`）**，原生 `screencapture` 全屏截图有效像素 **`13,270/13,280`**（`1,798,955 B`）。
- **32/32 全芯片硬件回归大满贯全通**：`ALL_32_OF_32_DONE FAILS=0`（涵盖全部 **15 款** 原生 Aqua 桌面应用 `WIRELESS_APP`、`MONITOR_APP`、`PLAYER`、`VISION_APP`、`AUDIO_STUDIO_APP`、`MEDIA_FORGE_APP`、`CONTROL_DECK_APP`、`EDGE_SERVER_APP`、`BENCH_LAB_APP`、`REPORT_STUDIO_APP`、`VAULT_HUB_APP`、`NEURAL_FORGE_APP`、`SIGNAL_LAB_APP`、`RENDER_STUDIO_APP`、`SCRIPT_STUDIO_APP` 及全部深度符号裁剪重签后的 4K/HDR10/AVFoundation 硬件编解码套件与 11 项网络、无线、2D/DMA、3 核 NPU、Mali-G610 Vulkan **`2,688.2 FPS`** 新纪录 / **`97.0 FPS`** `'420v'` 基准全部 `EXIT=0`，收官 SoC 结温 `49.0 °C`，`throttle_steps=0`，USB `err=0`）。

<!-- PROBE_234_SYNC_20261210 -->
## Probe 234 — 原生 macOS Sequoia Aqua Apple `NaturalLanguage` 三语种自然语言分析、Apple `PDFKit` 纯内存矢量文档摄入、`SQLite3 FTS5` BM25 知识图谱与 `Mali-G610` `256x256` 64 维稠密余弦语义检索工作站 (`FireflySemanticStudio.app` + **60 次** 免手动重启里程碑 + **33/33** 全芯片回归大满贯) (2026-12-10)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：同步将 `scripts/device-heal-adb.sh` 第二阶段枚举握手探活窗口由 7 轮扩展至 14 轮，全程依托 Tier-1 ARM `PSCI` 软重启、串口引导安全内存系统在线烧写与无损 USB 配置重枚举闭环，零人工干预完成第十六款原生桌面工作站独立验收及 **33/33** 全芯片异构硬件回归大满贯，正式跨越 **连续第 60 次全自动免按键在线刷写与冷启动** 里程碑（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：第十六款原生工作站源码严格归口于 `UniXNU-firefly/package/FireflySemanticStudio/`（`FireflySemanticStudio.mm`、`Info.plist`、`README.md`），其内部 2 页矢量技术手册通过 `CFMutableDataRef` -> `PDFDocument` 与 `SQLite3 :memory:` 全程纯内存生成与索引（**`zero_clutter=1`，零磁盘临时文件落地**）；`NativeMaliMetal.gpuaddon`（`67` 项成员，`19,270,192 B`）在容纳全部 **16 款** 原生桌面工作站后，`144 MiB` `SEQUOIAPRB` 启动卷依旧保有 **`1,071,104 B`（`> 1.02 MiB`）** 充裕空闲余量；实机 `1920x1080` 高清桌面截图与双重无线隐私脱敏的 33/33 回归日志统一归档于 `inventory/` 并更新 `inventory/INDEX.md` 与 `SHA256SUMS`，`build/sequoia-xnu/` 滚动保留最近 5 个镜像（`sequoia-probe-230..234.img`），板端 `/private/tmp`（`total 0`）、仓库根目录与宿主机 `/tmp` 均维持零杂物残留并通过 `./firefly.sh doctor` **16/16** 全项体检。

### Probe 234 实机验证关键指标
- **冻结内核零改动基线**：继续严格复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，原始 SHA-256 `e013c2e4009a5c44689cc6cbd2f4d0ea1a9b1ca65c2f4b2993344e30679bc573`），打包镜像 `sequoia-probe-234.img`（`144 MiB`，`sha256=b9c000a854f6e7b4fb3a3d163aae07a8550dca0db7b68a701750a25b4efffde5`）。
- **原生 `arm64e` (`PAC00`) 多语种自然语言、纯内存 PDFKit 文档摄入、FTS5 知识图谱与稠密余弦语义检索工作站（`/Applications/FireflySemanticStudio.app` + `/usr/local/bin/firefly-semantic-studio`，`93,208 B`，`CDHash=e60fed2cb827a0a2490c5569cf09406f0a8decf6`）**：在非特权 `UID 501`（`unixnu`）下端到端闭环：
  1. **四引擎协处理织网与 `16/16` 应用生态鉴证**：在线核验 `/Applications/Firefly*.app` 全部 **16 款** 原生桌面应用（**`16/16` `arm64e` 与 `16/16` SHA-256 `CodeDirectory` 签名全绿通过**）；并发校验 3 核 `RKNPU`（**`27.86–31.64 GOPS`**，`mism=0`）、双核 `RGA3`（**`10.56–10.62 GB/s`**，`mism=0`）、`VEPU121 -> VDPU720` 硬件 JPEG 编解码硅片闭环（`5,658 B` JFIF -> `256x256` NV12 硬件解码耗时仅 **`65–92 us`**）及 `TRNGv1` 32 字节硬件 FIFO 分块读取（`64 B` 真随机熵，汉明权重 `240–254/512` 理想均衡）；
  2. **Apple `NaturalLanguage.framework` + 纯内存 `PDFKit.framework` + `SQLite3 FTS5` 混合知识图谱**：从 `dyld` 共享缓存动态加载 `NaturalLanguage` 与 `PDFKit`，`NLLanguageRecognizer` 对英/简中/日技术语料实现 **`en/zh-Hans/ja`（`3/3`）** 零误判识别，`NLTokenizer` 完成跨语种 **`58` 词 / `3` 句** 切分；纯内存合成两页 `26,049 B` 十六应用架构矢量手册并由 `PDFDocument`/`PDFPage` 提取 **`2,666` 个字符**、命中 **`18` 处** 关键词检索并实时光栅化首页预览（`zero_clutter=1`）；同步在 `:memory:` `SQLite3 FTS5` 倒排表中完成 16 款工作站 `BM25` 排序召回（`hits=4`，Top-1 `FireflyScriptStudio` `bm25=-3.236`）；
  3. **`Mali-G610` `256x256` 64 维 L2 归一化余弦相似度稠密 RAG 计算核与 `194.9 FPS` 四联屏工作台**：在 `MTLComputeCommandEncoder` 上运行零局部栈数组 `float4` 寄存器核 `ragCosineMatrix256`（32 轮共 `2,097,152` 对 64 维向量余弦评估），实测吞吐 **`57.97–64.88 MPairs/s`（`11.36–12.72 GFLOPS`，`32.32 ms/32-pass`）**，对比 ARMv8.2 CPU FP32 参考引擎在 **全部 `65,536` 对向量上 `mism=0/65,536`、最大绝对误差仅 `2.98e-07`、对角 Top-1 自检索召回率 `256/256`（`100.0%`）**；`CAMetalLayer`（`1344x268`）四联屏实时工作台达 **`191.4–194.9 FPS`**，原生 `screencapture` 全屏截图有效像素 **`13,280/13,280`**（`1,557,334 B`）。
- **33/33 全芯片硬件回归大满贯全通**：`ALL_33_OF_33_DONE FAILS=0`（涵盖全部 **16 款** 原生 Aqua 桌面应用 `WIRELESS_APP`、`MONITOR_APP`、`PLAYER`、`VISION_APP`、`AUDIO_STUDIO_APP`、`MEDIA_FORGE_APP`、`CONTROL_DECK_APP`、`EDGE_SERVER_APP`、`BENCH_LAB_APP`、`REPORT_STUDIO_APP`、`VAULT_HUB_APP`、`NEURAL_FORGE_APP`、`SIGNAL_LAB_APP`、`RENDER_STUDIO_APP`、`SCRIPT_STUDIO_APP`、`SEMANTIC_STUDIO_APP` 及 17 项网络、无线、4K/HDR10 视频、2D/DMA、3 核 NPU ``39.28 GOPS``、Mali-G610 Vulkan **`2,704.3 FPS`** 首次突破两千七百帧新纪录 / **`101.7 FPS`** `'420v'` 基准全部 `EXIT=0`，收官 SoC 结温 `49.9 °C`，`throttle_steps=0`，USB `err=0`）。

<!-- PROBE_235_SYNC_20261210 -->
## Probe 235 — 原生 macOS Sequoia Aqua Apple `ModelIO` 三维布尔体素化、`SceneKit` 场景桥接、`GameplayKit` 柏林地形与网格图 A* 寻路、`ColorSync` 广色域校验与 `Mali-G610` `256x256` 辛几何二维声波水波 FDTD 工作站 (`FireflySpatialStudio.app` + **63 次** 免手动重启烧录) (2026-12-10)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：升级 `scripts/device-flash.sh` 支持 USB `1-4` 断开锚点（`T=0`）+ `4.35 s` 盲捕 U-Boot 双模安全烧写，并升级 `scripts/device-heal-adb.sh` 为复合接口解绑 + 单步 `SETCONFIGURATION(0)` 软重枚举（**`1.00 s`** 无损恢复新设备号，杜绝背靠背置 1 翻转失步），累计达成 **连续第 63 次全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：第十七款原生工作站源码严格归口于 `UniXNU-firefly/package/FireflySpatialStudio/`（`FireflySpatialStudio.mm`、`Info.plist`、`README.md`），三维网格体素布尔运算、场景图、A* 寻路与 ICC 校验全程纯内存执行（**`zero_clutter=1`**）；`NativeMaliMetal.gpuaddon`（`69` 项成员，`19,300,032 B`）在容纳全部 **17 款** 原生桌面工作站后，`144 MiB` `SEQUOIAPRB` 启动卷仍保有 **`1,042,432 B`** 空闲余量；`build/sequoia-xnu/` 滚动保留最近 5 个镜像（`sequoia-probe-231..235.img`）及 `SHA256SUMS`，实机 1080p 截图归档于 `inventory/` 并通过 `./firefly.sh doctor` 体检。

### Probe 235 实机验证关键指标
- **冻结内核零改动基线**：复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节），打包 `sequoia-probe-235.img`（`144 MiB`，`sha256=8ac13d76b6d24410013d71ed9bff49766e9f5df261e7c1dc68895d45c63e1a66`）。
- **原生 `arm64e` (`PAC00`) 空间物理工作站（`/Applications/FireflySpatialStudio.app` + `/usr/local/bin/firefly-spatial-studio`，`92,904 B`，`CDHash=7cafb6401cf7f11215fb70d4215b35ee84daaf9a`）**：非特权 `UID 501` 下 `SPATIAL_STUDIO_APP EXIT=0`：
  1. **五引擎协处理织网与 `17/17` 应用鉴证**：`17/17` `arm64e` 与 SHA-256 `CodeDirectory` 全绿；3 核 `RKNPU` **`34.10–41.14 GOPS`**（`mism=0`）、双核 `RGA3` **`10.03–11.21 GB/s`**、16 通道 `PL330 DMA` **`1,552–1,668 MiB/s`**（`HWSpinlock` `2.38 MOps/s`，`PVTM` `0x1f`）、`VEPU121 -> VDPU720` **`68–116 us`**、`TRNGv1` `64 B`；
  2. **四大 Apple 原生空间与色彩框架（`zero_clutter=1`）**：`ModelIO` 三维布尔体素化 `(Sphere U Box) \ Cut` **`668 -> 999 -> 783` 体素**（`3,456 + 150` 顶点）、`SceneKit` `3src/1elem/1node` 桥接、`GameplayKit` 5 阶柏林地形（`span=2.000`）+ `64x64` `GKGridGraph` 最优 A* 寻路 **`142` 航点**（`462` 障碍）、`ColorSync` `2/2` Display-P3（`536 B`）ICC 校验；
  3. **`Mali-G610` `256x256` 64 步辛几何二维声波水波 FDTD 与 `213.1 FPS` 四联屏工作台**：实测 **`128.72 MCells/s`（`1.42 GFLOPS`，`32.58 ms`）**，对比 ARMv8.2 CPU FP32 全网格 **`mism=0/65,536`、`maxErr=2.21e-07`**；`CAMetalLayer` 四联屏 **`213.1 FPS`（`4.69 ms/frame`）**，全屏截图 `valid=13,280/13,280`（`1,924,179 B`）。

<!-- PROBE_236_SYNC_20261210 -->
## Probe 236 — 原生 macOS Sequoia Aqua Apple `SpriteKit` 二维刚体力场碰撞与空间射线、`Vision` 频域亚像素与单应性双模态配准、`AudioToolbox` 立体声编解码转换、`UTType` 本体校验与 `Mali-G610` `512` 体辛几何三维引力场工作站 (`FireflyDynamicsStudio.app` + **35/35 全通** + **65 次** 免手动重启烧录) (2026-12-10)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：升级 `scripts/device-heal-adb.sh` 将高负载冷启动初期的健康探测超时放宽至 `10 s` 并将 `devnum` 软重枚举等待窗口扩展至 `22.0 s`（彻底根除桌面登录初期高负载下的误触发重置），配合 `NativeEmmc` 看门狗自动接管机制与双模 U-Boot 拦截链路，累计达成 **连续第 65 次全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）；同时在用户态框架调用期通过 `FIREFLY_MALI_ALLOW=0` 隔离 Apple 框架隐式图形设备探测，消除私有字节码引发的 GPU 微控制器自恢复。
- **注意进行仓库文件的管理，不要东西乱放**：第十八款原生工作站源码严格归口于 `UniXNU-firefly/package/FireflyDynamicsStudio/`（`FireflyDynamicsStudio.mm`、`Info.plist`、`README.md`），四大新增框架（`SpriteKit`、`Vision`、`AudioToolbox`、`UniformTypeIdentifiers`）全程纯内存执行（**`zero_clutter=1`**）；全量 22 个用户态目标统一启用 `-Oz -fno-rtti -fno-unwind-tables -fno-asynchronous-unwind-tables` 体积收敛，使 `NativeMaliMetal.gpuaddon`（`71` 项成员，`19,323,112 B`）在容纳全部 **18 款** 原生桌面工作站后，`144 MiB` `SEQUOIAPRB` 启动卷仍保有 **`1,017,856 B`** 空闲余量；板端 `/private/tmp` 保持 `total 0`，`build/sequoia-xnu/` 滚动保留最近 5 个镜像（`sequoia-probe-232..236.img`）及 `SHA256SUMS`，实机 1080p 截图与双重脱敏 **35/35** 回归日志归档于 `inventory/` 并通过 **16/16** `./firefly.sh doctor` 体检。

### Probe 236 实机验证关键指标
- **冻结内核零改动基线**：复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，`translated_sha256=b4d3bef863fa55f96873fb1e30bb94f9947c985d8fdfff8a833006b27acb27ac`），打包 `sequoia-probe-236.img`（`144 MiB`，`sha256=ac14f063f0ceb05f3f3cb785d2a077a45f74c8ba996f905f4b91a2157e8b3979`）。
- **第十八款原生 `arm64e` (`PAC00`) 动力学工作站（`/Applications/FireflyDynamicsStudio.app` + `/usr/local/bin/firefly-dynamics-studio`，`93,032 B`，`CDHash=5352ca0840f83890bfacf2bd9f485f30be5d9886`）**：非特权 `UID 501` 下 `DYNAMICS_STUDIO_APP EXIT=0`：
  1. **五引擎协处理织网与 `18/18` 应用生态鉴证**：`18/18` `arm64e`（`PAC00`）与 `18/18` SHA-256 `CodeDirectory` 签名全绿；3 核 `RKNPU` **`34.03–37.49 GOPS`**（`mism=0`）、双核 `RGA3` **`10.83–11.03 GB/s`**、16 通道 `PL330 DMA` **`1,669 MiB/s`**（`HWSpinlock` `2.31–2.38 MOps/s`，`PVTM` `0x1f`）、`VEPU121 -> VDPU720` **`65–125 us`**（`5,658 B` JFIF -> `256x256` NV12）、`TRNGv1` `64 B`（汉明权重 `244–255/512`）；
  2. **四大新增 Apple 原生框架（`zero_clutter=1`）**：`SpriteKit.framework` 17 刚体（圆/矩形/边界环与铁砧）+ 径向引力与涡旋双 `SKFieldNode` 力场 90 步碰撞演化（总位移 `1,918.9`）及 `2/2` 正交二维空间射线命中（`bodyAlongRayStart:end:`）；`Vision.framework` 纯 CPU 双模态图像配准（`VNTranslationalImageRegistrationRequest` 二维频域亚像素位移恢复误差 **`0.000 px`** + `VNHomographicImageRegistrationRequest` `3x3` 单应性矩阵行列式 **`det=1.000`**，耗时 `2,850.35–4,336.91 ms`）；`AudioToolbox.framework` `4,096` 帧 `48 kHz` 立体声 `Float32 -> Int16 -> Float32` 编解码转换往返 **`SNR = 95.87 dB`**；`UniformTypeIdentifiers.framework` `UTType` **`6/6`**（`png`/`pdf`/`mov`/`heic`/`usdz`/`app`）系统类型本体继承链核验；
  3. **`Mali-G610` `512` 体 64 步辛几何三维双星系碰撞引力场计算核与 `198.1 FPS` 四联屏工作台**：在 `MTLComputeCommandEncoder` 上执行 `16,777,216` 次三维引力对评估（`nbodyStep512`），实测 **`354.80–405.55 MPairs/s`（`7.10–8.11 GFLOPS`，`41.37–47.29 ms`）**，对比 ARMv8.2 CPU FP32 参考引擎 **`mism=0/512`、最大绝对误差仅 `1.79e-07`**；`CAMetalLayer`（`1344x268`）四联屏达 **`193.9–198.1 FPS`**，全高清 `screencapture` 截图归档 `1,882,147 B`。
- **35/35 全芯片硬件回归大满贯全通**：`ALL_35_OF_35_DONE FAILS=0`（单次冷启动一气呵成跑通全部 **18 款** 原生 Aqua 工作站含 `SPATIAL_STUDIO_APP` `98.62 MCells/s` `180.1 FPS` 与 `DYNAMICS_STUDIO_APP` `7.10 GFLOPS` `193.9 FPS` 及 17 项网络、双频 Wi-Fi `45 APs` / BLE `24 peers`、4K/HDR10 视频、2D/DMA、3 核 NPU `37.37 GOPS`、Mali-G610 Vulkan 1080p **`2,623.2 FPS`** / `420v` **`104.8 FPS`** 基准全部 `EXIT=0`，收官 SoC 结温 **`47.2 °C`**，`throttle_steps=0`，USB `err=0`）。

<!-- PROBE_237_SYNC_20261210 -->
## Probe 237 — 原生 macOS Sequoia Aqua Apple `CoreData` 内存关系图谱、`AVFAudio` 离线双段参量均衡引擎、`LatentSemanticMapping` 奇异值语义分类、`Security` P-256 椭圆曲线签验与 `Mali-G610` `256x256` 二维 `D2Q9` 格子玻尔兹曼卡门涡街流体工作站 (`FireflyLatticeStudio.app` + **36/36 全通** + **66 次** 免手动重启烧录) (2026-12-10)

### 双重常驻最高工程铁律持续执行记录
- **尽量不要我进行手动重启操作**：将 `scripts/device-heal-adb.sh` 第一阶段宿主机 USB 端点自愈升级为保留 Linux `actconfig=1` 激活配置的 `USBDEVFS_RESET`（`0x5514`，彻底根除 `SETCONFIGURATION(0)` 偶发遗留 `bConfigurationValue=""` 未配置态的边缘隐患），同时将双频无线扫描驻留调优至 `--dwell=65` 并在 `reclaim_mem()` 末尾增设 `1 s` OHCI 总线静默窗口；配合 `FIREFLY_MALI_ALLOW=0` 框架隐式 GPU 探测隔离、`NativeEmmc` 看门狗自动接管与双模 U-Boot 拦截链路，累计达成 **连续第 66 次全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：第十九款原生工作站源码严格归口于 `UniXNU-firefly/package/FireflyLatticeStudio/`（`FireflyLatticeStudio.mm`、`Info.plist`、`README.md`），四大新增框架（`CoreData`、`AVFAudio`、`LatentSemanticMapping`、`Security` 临时内存密钥）全程纯内存零落盘执行（**`zero_clutter=1`**，不向钥匙串或磁盘写入任何持久化文件）；全量 23 个用户态目标在 `-Oz` 紧凑构建下封装入 `NativeMaliMetal.gpuaddon`（`73` 项成员，`19,355,512 B`），容纳全部 **19 款** 原生桌面工作站后 `144 MiB` `SEQUOIAPRB` 启动卷仍保有 **`987,136 B`（`964 KiB`）** 空闲余量；板端 `/private/tmp` 与宿主机 `/tmp` 临时文件清零（`total 0`），`build/sequoia-xnu/` 滚动保留最近 5 个镜像（`sequoia-probe-233..237.img`）及 `SHA256SUMS`，实机 1080p 截图与多重脱敏 **36/36** 回归日志归档于 `inventory/` 并通过 **16/16** `./firefly.sh doctor` 体检。

### Probe 237 实机验证关键指标
- **冻结内核零改动基线**：复用 `24H241-soft-pauth-apfs-v216.macho`（`Segment __TEXT == 1,622,016` 字节，`translated_sha256=b4d3bef863fa55f96873fb1e30bb94f9947c985d8fdfff8a833006b27acb27ac`），打包 `sequoia-probe-237.img`（`144 MiB`，`sha256=79178b584071165cc325e703dade0cc2982df0e989ad345e7beddf37b4b46d43`，`TrustCache` `357,140 B`）。
- **第十九款原生 `arm64e` (`PAC00`) 晶格流体与多框架工作站（`/Applications/FireflyLatticeStudio.app` + `/usr/local/bin/firefly-lattice-studio`，`109,768 B`，`CDHash=22c83c0c26b469e15d258e90ddc5eec375d0e28d`）**：非特权 `UID 501` 下独立运行与全片回归 `LATTICE_STUDIO_APP EXIT=0`：
  1. **五引擎协处理织网与 `19/19` 应用生态鉴证**：`19/19` `arm64e`（`PAC00`）与 `19/19` SHA-256 `CodeDirectory` 签名全绿；3 核 `RKNPU` **`25.44–40.56 GOPS`**（`mism=0`）、双核 `RGA3` **`9.78–11.11 GB/s`**、16 通道 `PL330 DMA` **`1,640–1,669 MiB/s`**（`HWSpinlock` `2.20–2.38 MOps/s`，`PVTM=0x1f`）、`VEPU121 -> VDPU720` **`81–116 us`**（`5,658 B` JFIF -> `256x256` NV12）、`TRNGv1` `64 B`（汉明权重 `244–260/512`）；
  2. **四大全新解锁 Apple 原生框架（`zero_clutter=1`，`1,395.89–3,286.02 ms`）**：`CoreData.framework` 纯代码 `NSManagedObjectModel` + `NSInMemoryStoreType` 关系对象图谱持久化与 `NSPredicate`/`NSSortDescriptor` 聚合查询 **`19/19_rows`（`mean = 190.1 FPS`）**；`AVFAudio.framework` 离线手动渲染 `AVAudioEngine` + `AVAudioPlayerNode` + 双段参量 `AVAudioUnitEQ`（`+12 dB @ 1 kHz`、`-12 dB @ 8 kHz`）处理 `4,096` 帧 `48 kHz` 立体声波形（高低频带能量分离度 **`sep = +23.75 dB`**）；`LatentSemanticMapping.framework` 奇异值分解（SVD）四域芯片语义分类器 **`4/4`（`100%` 命中，`score = 0.400`）**；`Security.framework` 临时纯内存 `SecKeyCreateRandomKey`（`kSecAttrIsPermanent: @NO`）NIST P-256 `ECDSA-SHA256` 数字签名签发与单比特篡改拒止 **`2/2`（`70–71 B` DER 签名）**；
  3. **`Mali-G610` `256x256` 64 步二维 `D2Q9` 格子玻尔兹曼（LBM）纳维-斯托克斯卡门涡街流体计算核与 `215.8 FPS` 四联屏工作台**：在 `MTLComputeCommandEncoder` 上执行 BGK 碰撞松弛、9 速度分量流迁移与圆柱障碍物反弹边界（`lbmStepD2Q9`），实测 **`65.92–84.36 MLUPS`（`5.67–7.25 GFLOPS`，`49.72–63.63 ms`）**，对比 ARMv8.2 CPU FP32 全网格双缓冲参考解 **`mism=0/65,536`、最大绝对误差仅 `9.54e-07`**（峰值涡街流速 `peakSpeed=0.1595`）；`CAMetalLayer`（`1344x268`）四联屏达 **`185.2–215.8 FPS`**，全高清 `screencapture` 截图归档 `2,022,717 B`。
- **36/36 全芯片硬件回归大满贯全通**：`ALL_36_OF_36_DONE FAILS=0`（单次冷启动一气呵成跑通全部 **19 款** 原生 Aqua 工作站含 `LATTICE_STUDIO_APP` `84.36 MLUPS` / `7.25 GFLOPS` / `215.8 FPS` 及 17 项网络、双频 Wi-Fi `43–46 APs` / BLE `24–26 peers`、4K/HDR10 视频、2D/DMA、3 核 NPU `27.03–40.56 GOPS`、Mali-G610 Vulkan 1080p / `420v` `96.0–97.6 FPS` 基准全部 `EXIT=0`，收官 SoC 结温 **`45.3 °C`**，`throttle_steps=0`，USB `err=0`）。

<!-- PROBE_238_SYNC_20261210 -->
## Probe 238（已实机全通 & 37/37 全量 SoC 硬件回归 `EXIT=0`）— 原生 macOS Sequoia Aqua Apple `CoreML` 多维张量批次、纯内存 `AppleEncryptedArchive` (`AEA1-LZFSE`)、`GLKit` SU(2) 布洛赫球面四元数插值、`CFNetwork` HTTP/1.1 内存编解码与 `Mali-G610` `256x256` 二维辛蛙跳量子薛定谔双缝隧穿工作站 (`FireflyQuantumStudio.app` + **70 次** 免手动重启烧录) (2026-12-10)

- **尽量不要我进行手动重启操作**：升级 `scripts/device-flash.sh` 支持瞬时 `/sbin/reboot -n -q` 优先 + `2.5 s` 原生 `adb reboot` 回退与 `18.0 s` USB 断开物理锚定，在 `scripts/device-verify.sh` 中固化登录焦点 `12 s` 稳定期、`--dwell=85` 双频扫描驻留与 `WIFI_SCAN -> WIRELESS_BT` 间 `3 s` OHCI 中断排空窗口，单次完整跑通 **37/37 全量 SoC 硬件回归（`ALL_37_OF_37_DONE FAILS=0`，全程 `usb_err=0`、`throttle_steps=0`）**，累计达成 **连续第 70 次全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：第二十款原生 `arm64e` (`PAC00`) 工作站源码严格归口于 `UniXNU-firefly/package/FireflyQuantumStudio/`（`FireflyQuantumStudio.mm`、`Info.plist`、`README.md`，二进制 `110,008 B`，`CDHash=98d4334fb3df56bdeccc4628a14abe0bcdd5ca3c`），四大纯进程内零后台守护框架（`CoreML` `[8,16,16]=2,048` FP32 `MLMultiArray` + `MLArrayBatchProvider`、`libAppleArchive` 纯内存 `AACustomByteStream` `AEA1-LZFSE` `32,768 B -> 20,480 B` 加密压缩与 1-bit 篡改拒绝 `2/2`、`GLKit` `64/64` 量子比特 `GLKQuaternionSlerp` SU(2) 旋量演化、`CFNetwork` RFC 9110 `CFHTTPMessage` `2/2` `305 B` 编解码，`260.94 ms`）全程纯内存执行（**`zero_clutter=1`**）；`Mali-G610` `256x256` 64 步二维辛蛙跳含时薛定谔双缝量子隧穿与杨氏干涉引擎（显式半步计算编码器内存屏障）实测 **`76.21 MSites/s`（`1.75 GFLOPS`）**、全晶格 CPU 对拍 **`mism=0/65,536`（`maxErr=2.24e-08`，`unitaryNorm=1.00621`，`trans=0.050`）**、四面板 Studio **`223.9 FPS`（`4.47 ms/frame`）**；全量 24 个用户态目标封装入 `NativeMaliMetal.gpuaddon`（`75` 项成员，`19,387,768 B`），打包 `sequoia-probe-238.img`（`144 MiB`，`sha256=784c747d0df3c089a6749c843103b41c97822d0fa964b7602bfca890c1bdb17b`，`SEQUOIAPRB` 剩余 **`954,368 B`** 空闲空间），滚动保留最近 5 个镜像（`sequoia-probe-234..238.img`），板端 `/private/tmp` 清零（`total 0`），全高清桌面截图 `inventory/firefly-quantum-studio-coreml-aea-glkit-cfhttp-tdse-aqua-desktop-probe238.png`（`1,749,963 B`）与多层脱敏回归日志 `inventory/sequoia-probe-238-desktop-coreml-aea-glkit-cfhttp-quantum-tdse-studio-20261210.log`（`64,904 B`）已同步入库并登记至 `inventory/INDEX.md` 与 `inventory/SHA256SUMS`，**16/16** `./firefly.sh doctor` 体检全绿。

<!-- PROBE_239_SYNC_20261210 -->
## Probe 239（已实机全通 & 38/38 全量 SoC 硬件回归 `EXIT=0`）— 原生 macOS Sequoia Aqua Apple `MLCompute` 可微神经网络反向传播训练、纯内存 `AppleEXR` HDR FP16 编解码、`AppleTextureEncoder` (`ASTC_4x4_LDR`) 硬件块纹理压缩、`CryptoTokenKit` ISO-7816 `BER-TLV` 硬件认证与 `Mali-G610` `256x256` 二维交错网格麦克斯韦 FDTD 龙勃透镜光子晶体波导工作站 (`FireflyPhotonicsStudio.app` + **72 次** 免手动重启烧录) (2026-12-10)

- **尽量不要我进行手动重启操作**：全程通过 `scripts/device-flash.sh` 瞬时 `/sbin/reboot -n -q` 软重启、串口 U-Boot 引导与安全内存救援系统无缝写入 `sequoia-probe-239.img`，单次完整跑通 **38/38 全量 SoC 硬件回归（`ALL_38_OF_38_DONE FAILS=0`，全程 `usb_err=0`、`throttle_steps=0`）**，累计达成 **连续第 72 次全自动免按键在线刷写与冷启动**（`0` 次手动按物理 `RESET` 键或断电插拔）。
- **注意进行仓库文件的管理，不要东西乱放**：第二十一款原生 `arm64e` (`PAC00`) 工作站源码严格归口于 `UniXNU-firefly/package/FireflyPhotonicsStudio/`（`FireflyPhotonicsStudio.mm`、`Info.plist`、`README.md`，二进制 `109,848 B`，`CDHash=c8d3ef51650fdf45eafe372a42f901efa5ca13c8`），四大全新纯进程内零后台守护框架（`MLCompute` `MLCDevice.cpuDevice` 24 轮可微反向传播训练 `loss=0.1459->0.0030`、`libAppleEXR` 纯内存 `ZIP` 无损 `RGBA` FP16 HDR `32,768 B -> 16,302 B` 编解码 `2/2` `hdr=6.25`、`libate` `ASTC_4x4_LDR` `16,384 B -> 4,096 B` `4:1` 硬件块纹理编解码 `39.43 dB`、`CryptoTokenKit` ISO/IEC 7816-4 `DER/BER-TLV` + `Simple/Compact-TLV` 嵌套硬件熵认证与截断篡改拒绝 `3/3` `98 B`，总耗时 **`376.23 ms`**）全程纯内存执行（**`zero_clutter=1`**）；`Mali-G610` `256x256` 64 步二维交错 Yee 网格横磁模（`TMz`）麦克斯韦 FDTD 渐变折射率龙勃介质透镜与耦合硅光子晶体波导引擎（显式半步计算编码器内存屏障）实测 **`77.48 MCells/s`（`1.08 GFLOPS`，`54.14 ms`）**、全网格 CPU 对拍 **`mism=0/65,536`（`maxErr=6.03e-07`，焦点能量约束增益 `focalGain=8.95x`）**、四面板 Studio **`201.9 FPS`（`4.95 ms/frame`）**；全量 25 个用户态目标封装入 `NativeMaliMetal.gpuaddon`（`77` 项成员，`19,421,208 B`），`kernel.macho.trustcache` `357,188 B`，打包 `sequoia-probe-239.img`（`144 MiB`，`sha256=28d5e1b701683cff33cf83f6369d3382c679de12df3a65c7ae883096b106d04d`，`SEQUOIAPRB` 剩余 **`919,552 B`** 空闲空间），滚动保留最近 5 个镜像（`sequoia-probe-235..239.img`），板端 `/private/tmp` 清零（`total 0`），全高清桌面截图 `inventory/firefly-photonics-studio-mlcompute-exr-ate-bertlv-fdtd-aqua-desktop-probe239.png`（`1,558,442 B`）与多层脱敏回归日志 `inventory/sequoia-probe-239-desktop-mlcompute-appleexr-ate-bertlv-maxwell-fdtd-photonics-studio-20261210.log`（`66,507 B`）已同步入库并登记至 `inventory/INDEX.md` 与 `inventory/SHA256SUMS`，**16/16** `./firefly.sh doctor` 体检全绿。

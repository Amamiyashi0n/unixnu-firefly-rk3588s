# Operational Workflows & Safety Rules

## 1. Safety Rules (Critical)

1. **Never mount `mmcblk0p7` in Linux:** `mmcblk0p7` holds the sealed macOS `SHNGROOT` APFS container. Always boot Safe Linux with `/rk-kernel-no-userdata.dtb` and verify `mount | grep mmcblk0p7` is empty before touching `/boot`.
2. **`/boot` space limit:** eMMC p3 (`/boot`, ext4) is 238 MiB and nearly full (~229 MiB used). Always overwrite `/boot/uefi-sequoia-fileset.img` or `/boot/sequoia-probe.img` **in-place** (open `r+b`, seek 0, write, truncate, `fsync`, `sync`), never `cp` a second copy onto `/boot`.
3. **Never modify `refs/edk2-rk3588`:** Place overrides in `uefi-firefly/` (which comes first on `PACKAGES_PATH`).
4. **No secrets or host paths in Git:** Keep local paths, IPs, accounts, and passwords strictly in ignored `.env` files.
5. **Serial pacing:** UART2 runs at `1500000 8N1`. When sending commands into the macOS `firefly-sequoia#` console, pace transmission (~8–15 ms/byte) to avoid RX FIFO drops.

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

1. Reboot from `firefly-sequoia#` with `sync; /sbin/reboot -q` (or catch U-Boot on reset with `Ctrl+C` only after seeing `DDR ` / `BL31:` / `U-Boot `).
2. At U-Boot `=>`, boot Safe Linux:
   ```text
   mmc dev 0
   mmc rescan
   load mmc 0:3 0x02080000 /Image-5.10.198
   load mmc 0:3 0x0a100000 /rk-kernel-no-userdata.dtb
   load mmc 0:3 0x0c000000 /initrd-5.10.198
   booti 0x02080000 0x0c000000:0x8c72ae 0x0a100000
   ```
3. Once ADB is online, verify `mmcblk0p7` is unmounted, push the image to `/tmp/`, overwrite the target file in `/boot/` in-place, run `sync`, and verify `sha256sum`.

## 4. Booting macOS Sequoia Probe 141 from U-Boot

```text
mmc dev 0
mmc rescan
load mmc 0:3 0x0a000000 /uefi-sequoia-fileset.img
load mmc 0:3 0x0b000000 /roc-rk3588s-pc.dtb
load mmc 0:3 0x10000000 /sequoia-probe.img
booti 0x0a000000 0x10000000:0x9000000 0x0b000000
```

Expected timeline to login screen:
- ~10 s: UEFI HDMI0 1920x1080p60 init (`[Firefly-VOP2] DCLK_VOP2 mux 0 -> 1`, `DARWINBOOT: video base=0xE6EE0000`) -> DarwinBoot handoff.
- ~3 min (`wdt-kick feed 36`): `INTERACTIVE SHELL READY (sh -i on /dev/console)`.
- ~5 min (`feed 60`): `WindowServer` READY (mouse cursor visible).
- ~8–11 min (`feed 105–192`): `loginwindow`, `SecurityAgent`, `VTDecoderXPCService` READY -> full Sequoia login wallpaper rendered (`scanout #120 sample=129599/129600`).

## 5. Built-in Kernel Diagnostics (Probe 141)

From `firefly-sequoia#`:
- `sysctl -b debug.firefly_fb > /tmp/fb.raw` — dump raw 1920x1080 BGRA GOP framebuffer (16-byte `FFB1` header + pixels).
- `sysctl debug.firefly_stacks` — dump thread states and PC/LR for `WindowServer`, `loginwindow`, `Installer`, and `Language`.

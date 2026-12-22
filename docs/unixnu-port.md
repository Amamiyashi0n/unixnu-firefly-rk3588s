# Firefly ROC-RK3588S-PC: macOS 15 port

## Goal and scope

Run **macOS Sequoia 15.8.3** on the Firefly ROC-RK3588S-PC V12 (RK3588S, 8 GiB RAM, 64 GiB eMMC). Apple lists 15.8.3 as a Sequoia security release dated 2026-11-09: https://support.apple.com/en-us/149720. This is a target, not a claim that macOS boots here.

The active kernel baseline uses Apple's public macOS XNU tag `xnu-11417.140.69`, the `MacOSX.platform` build configuration, a macOS 15.0 deployment target and the macOS kext ABI. `build/sequoia-xnu/prepare.py` creates an independent Sequoia build tree from the pinned Apple and UniXNU references. Executable Apple kexts, trust caches and system volumes for this port come from the same Sequoia 15.8.3 (24H241) Mac release. The stock 24H241 kernel and macOS userspace still await a successful boot.

The historical iPadOS 17.7.11 eMMC experiment reached `launchd` in `inventory/xnu-no-data-mount.log` on 2026-11-08, then `tzinit` failed without writable Data. Its 500 MiB payload is a host artifact. Its configuration, kernelcache and modules serve as historical reference only.

## Source references

`refs/README.md` records the local vendor/reference checkouts and exact revisions. They are read-only porting inputs, not automatically selected by `board.toml` or `unixnu.lock`.

- `refs/UniXNU-latest` contains the 2026-11-17 upstream build system and a **macOS 27** profile. Its macOS profile is an architectural example, not a drop-in macOS 15 profile.
- `refs/UniXNU-latest/docs/porting/macos.md` describes the OS override, kernel, Data seed and packaging stages; `docs/porting/arm64e.md` requires native pointer authentication for that profile. These are useful checkpoints for the Firefly adaptation.
- `refs/xnu-macos15` contains public Apple `xnu-11417.140.69`, matching the version family reported by both inspected kernelcaches. The 15.6.1 cache reports `11417.140.69~1`. The 15.8.3 cache reports `11417.140.69.713.47~2`. The Apple XNU remote lists the base tag and earlier tags for this source family.
- `refs/xnu-latest` contains public Apple `xnu-12377.121.6` for comparison with the newer UniXNU macOS work, not for the macOS 15 target.
- `refs/UniXNU-evb10`, `refs/UniXNU-orangepi5` and `refs/UniXNU-rk3588-common` remain RK3588 driver and boot-flow references. Board-specific claims must be checked on Firefly.

## OS input decision

The target build is **15.8.3 (24H241)**. The Apple installer contains an OTA archive in the HFS+ volume of `SharedSupport.dmg`. The workspace has its `j516cap` BuildManifest, `mac15j` kernelcache and five trust cache assets. The six inputs match the SHA-384 digests declared by the corresponding BuildManifest entries. `inputs/macos-15.8.3/manifest-verified.json` records their provenance and hashes. The full installer remains in download, and the System and Data volumes are pending. The 15.6.1 (24G90) restore IPSW supplied the initial source-kernel experiment's version reference. [15.8.3 Apple installer](https://swcdn.apple.com/content/downloads/35/30/142-54123-A_L1FDSOKH17/4v632s6ip8ranyhu7hc09akv6d5239x9tq/InstallAssistant.pkg)

The 15.6.1 IPSW directory was inspected through Apple CDN byte ranges on 2026-11-17. Its BuildManifest declares 15.6.1 (24G90), and the `j516cap` identity selects `kernelcache.release.mac15j`, an OS image, SystemOS/AppOS cryptexes and trust caches. The extracted `mac15j` cache is a Mach-O `arm64e` fileset with SHA-256 `752fd359ba70371bb996e563bcfd6fc85a286d4676febf1762c3fd1664886fd6` after decompression. Its version string reports Darwin 24.6.0 and `xnu-11417.140.69~1`. The inspected members are in the local, untracked `inputs/macos-15.6.1/` directory; the full IPSW and its encrypted OS images have not been acquired.

## Board facts that shape the port

The physical layout is recorded in `inventory/board-inventory.md`. BootROM starts the eMMC loader and stock U-Boot, then extlinux reads `/boot` on eMMC partition 3. There is no SPI NOR. The verified UEFI route wraps a firmware volume in an ARM64 Image launcher. UART2 at 1,500,000 baud is the diagnostic path. On 2026-11-17 the live `/boot/extlinux/extlinux.conf` selected `default uefi`, with a separate `linux` recovery entry; do not describe Linux as the current default. The usable XNU allocation has been 2 GiB below 4 GiB for eMMC DMA. The board's Wi-Fi device was observed as USB RTL8821CU, while the EVB10 SDIO AP6398S code describes other hardware.

**CPU compatibility gate:** The RK3588S uses Cortex-A76 and Cortex-A55 cores. Arm's product specifications list Armv8.3 LDAPR as their only Armv8.3 addition, whereas the current UniXNU macOS arm64e profile requires native FEAT_PAuth on every enabled core. On 2026-11-17, a probe sent through the UART2 root console and preserved as `tools/pauth-probe.c` ran on stock Firefly Linux: all eight cores reported `ID_AA64ISAR1_EL1=0x0000000000100001`, with APA/API/GPA/GPI all zero; Linux HWCAP reported PACA=0 and PACG=0. The full console result is `inventory/pauth-probe-20261117.log`. Direct reuse of the native arm64e profile is therefore blocked on this board. A different execution strategy would need its own proof with the selected macOS 15 binaries. See https://support.arm.com/compute-ip/cortex-a76, https://support.arm.com/compute-ip/cortex-a55 and `refs/UniXNU-latest/docs/porting/arm64e.md`.

UART2 stages the Sequoia probe from the stock Linux console, controls U-Boot, captures XNU boot output, and returns the board to stock Linux after a watchdog reset or a UEFI serial warm reset. The 500 MiB historical payload exceeds the capacity of the 238 MiB ext4 `/boot` partition. The board loads the Sequoia probe from `/boot/sequoia-probe.img`. Standalone probes use 48 MiB or 64 MiB FAT images, and the source-only fileset uses a sparse 144 MiB FAT image. See `build/sequoia-xnu/README.md` for the serial commands and payload checks.

## Work remaining, in dependency order

Probe 21 ran the macOS source baseline on Firefly with 4 KiB pages and also verified the virtual timer comparator. Probe 29 ran the independent 16 KiB build from the pinned macOS source. Both crossed VM bootstrap and zone allocation, entered IOKit, passed 19 source corecrypto self-tests and stopped at the missing Image4 interface in TrustCache initialization. Probes 26 and 27 confirmed the revised DarwinBoot firmware on Firefly. A separate QEMU run entered the original 24H241 fileset and stopped at its first Apple-specific register access.

The Sequoia source build with the original 24H241 Mac corecrypto, AppleImage4, AMFI and pthread modules reached `IOFindBSDRoot` in PAC-capable QEMU. It registered the security interfaces, loaded the manifest-verified static trust cache and started the virtual platform drivers. The guest has no macOS root disk. See `build/sequoia-xnu/arm64-fileset/qemu-cortex-a55-root-discovery/gdb.log`.

1. **Resolve CPU compatibility.** The board probe found no native PAC on any core. The software QARMA5 decoder passed a UART2-driven Linux fixture on all eight physical cores. The boot CPU also passed the UEFI EL1 exception fixture with fresh keys from the RK3588 TRNGv1. Probe 36 executed the locally built macOS ARM64e kernel on Firefly through VM bootstrap, scheduler setup, serial KDP, IONVRAM and ulock initialization. The matching QEMU kernel reached `kernel_bootstrap_thread()` and then stopped at the PRNG refresh call in `read_random()`. The next checkpoint is a complete kernel bootstrap with the original 24H241 extension closure. See `inventory/sequoia-probe-36.log` and `tools/pauth/README.md`.
2. **Freeze inputs.** Record the 15.8.3 installer identity, APFS volumes and SHA-256 values alongside the verified kernelcache and trust caches. Keep proprietary and Apple images outside Git.
3. **Create the macOS 15 profile.** Record Darwin/XNU source revision, Mac product identity, target ABI, kernelcache closure, root UUIDs and OS-specific patch order. The independent macOS build lives in `build/sequoia-xnu/`. Its probe packager reads the hardware ADT settings from `UniXNU-firefly/board.toml`, which preserves the historical iPadOS 17 profile.
4. **Bring up the source kernel.** Rebase the ARM64 and RK3588 patches on the selected macOS 15 source, build with the exact SDK and prelink against the matching kernelcache. Treat the macOS 27 patches as examples that require review.
5. **Build root and Data.** Reuse the verified eMMC host only after checking macOS block-storage ABI and partition bounds. Provide System, cryptex and writable Data volumes with the correct volume identity and firmlinks; verify persistence and clean unmount.
6. **Qualify firmware and boot packaging.** Retain the stock Linux entry as a recovery path and review the extlinux default before each risky macOS attempt. Verify the payload size and the U-Boot `booti` initrd length agree; capture UEFI, DarwinBoot, XNU, root mount and `launchd` checkpoints on serial.
7. **Add board services.** Adapt Firefly display, keyboard/mouse or touch, Mali/Metal, USB networking, audio and power only after the macOS console/root path works. EVB10's panel and Wi-Fi results are reference data, not Firefly results.

The first macOS 15 success criterion is a reproducible build and a serial log showing the selected macOS root and `launchd` without a Data-volume panic. Desktop presentation and acceleration are later checkpoints.

## Current repository roles

| Location | Owner |
| --- | --- |
| `UniXNU-firefly/` | Firefly board configuration, current bootstrap, patches and driver integration |
| `uefi-firefly/` | Firefly edk2 platform, U-Boot launcher and payload disk handoff |
| `refs/` | Local vendor/reference source checkouts |
| `inventory/` | Hardware observations and historical serial captures |
| `tools/` | Local board-control scripts; audit image lengths and target identity before reuse |

The `UNIXNU-PORT.md` filename is historical; this document describes the macOS 15 goal and the iPadOS bootstrap separately.

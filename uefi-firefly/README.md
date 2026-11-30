# Firefly UniXNU UEFI

This repository integrates UniXNU and DarwinBoot into the edk2-rk3588 platform for the **Firefly ROC-RK3588S-PC V12**. The installed firmware has handed off the locally built macOS Sequoia source kernel on Firefly. The target remains Sequoia 15.8.3 (24H241). See `../inventory/sequoia-probe-21.log`.

The local build applies `UniXNUFirefly/patches/darwinboot-macos-fileset.patch` to a copy of the pinned vendor loader. The outer fileset supplies the actual entry, and the parser checks that the entry is in executable bytes of its nested kernel. The parser compares the architecture subtype of both headers and accepts their differing capability bits. ARM64e filesets use matching physical and virtual offsets within a 32 MiB block. The revised firmware passed host parser tests with the original 24H241 fileset and handed off the 16 KiB source kernel on Firefly. Probes 26 and 27 selected the test launcher by filename over UART2.

The boot-seed overlay fills a 256-byte zero reservation in the ADT from the raw EFI RNG or Firefly's RK3588 TRNGv1. Probe 30 verified the on-chip path through the DarwinBoot handoff into the 16 KiB Sequoia source kernel. See `../inventory/sequoia-probe-30.log`.

The board has no SPI NOR. Stock U-Boot starts from eMMC and reads `/boot/extlinux/extlinux.conf` on the ext4 boot partition. The Firefly path is the firmware-volume launcher, built with `./build.sh -b DEBUG -L` and wrapped by `tools/stub/build.sh`. The NOR packaging branch and several `tools/board/` NVMe/SPI utilities were inherited from Orange Pi 5 and are references, not Firefly deployment instructions.

## Firmware layout

| Path | Role |
| --- | --- |
| `UniXNUFirefly/UniXNUFirefly.dsc`, `.Modules.fdf.inc` | Firefly edk2 platform, upstream Rockchip modules and UniXNU modules |
| `UniXNUFirefly/Library/UniXNUPlatformLib` | Early EL2 to EL1 handoff used by DarwinBoot |
| `UniXNUFirefly/RamDisk` | Exposes the U-Boot initrd FAT payload as a UEFI disk |
| `UniXNUFirefly/BootWdt` | Hardware watchdog handoff |
| `UniXNUFirefly/MemMap` | Serial memory-map diagnostics |
| `tools/stub` | ARM64 Image launcher for the UEFI firmware volume |

## Build and status

Machine-specific paths belong in the ignored `.env` (template: `.env.example`). `UPSTREAM` names an edk2-rk3588 checkout, `UNIXNU` names a UniXNU checkout, and the build needs Clang, EDK II BaseTools and `iasl`.

```sh
./build.sh -b DEBUG -L
tools/stub/build.sh
```

The launcher output is `out/launcher/uefi-launcher.img`. The revised launcher booted the macOS 16 KiB source kernel on Firefly, reaching TrustCache initialization. The selected macOS system volumes and `launchd` still await a board test. See `../inventory/sequoia-probe-27.log` and `../inventory/sequoia-probe-recovery-27.log` for the handoff and UART2 recovery.

See `docs/first-boot.md` for the Firefly boot chain and checks, and `../UNIXNU-PORT.md` for the macOS 15 migration plan.

BSD-2-Clause-Patent; see `LICENSE`.

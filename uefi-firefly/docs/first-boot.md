# Firefly boot checks for the macOS 15 port

## Present state

The target is macOS Sequoia 15.8.3 (24H241). The installed firmware handed off the local macOS source kernel in `../../inventory/sequoia-probe-21.log`. That run reached TrustCache initialization. The firmware parser update accepts the exact 24H241 fileset in host tests. Direct execution remains gated by the lack of native PAC on the eight RK3588S cores. See `../../UNIXNU-PORT.md`.

## Physical boot route

```text
eMMC BootROM loader -> U-Boot -> extlinux on eMMC /boot (partition 3)
  -> ARM64 Image launcher -> edk2 Firefly firmware volume
  -> UniXNU/DarwinBoot -> FAT payload from U-Boot initrd
  -> XNU -> eMMC OS/SystemOS windows and a writable Data volume
```

The board has no SPI NOR. The live extlinux file checked on 2026-11-17 selects `default uefi`; its `linux` entry remains the recovery path. The serial console is UART2 at 1,500,000 baud, 8N1, 3.3 V TTL. A hang may require the watchdog reset or a manual power cycle; there is no remote power switch. The inherited Orange Pi 5 NVMe, SPI flash and `boot.scr` instructions do not describe this board.

## Host preparation

1. Build the firmware volume with `./build.sh -b DEBUG -L`, then wrap it with `tools/stub/build.sh`. Confirm `out/launcher/uefi-launcher.img` and the UniXNU/DarwinBoot modules exist.
2. Build the macOS source kernel and probe with the steps in `../../build/sequoia-xnu/README.md`. For a full system image, record the 24H241 kernelcache, trust caches, System and Data inputs.
3. Check the payload FAT filesystem and image SHA-256. `../../tools/boot-unixnu.sh` derives the U-Boot initrd length from the selected host payload and checks the eMMC-loaded size and CRC32 before `booti`.
4. Check the eMMC partition start and image boundaries before any write. `../../tools/flash-userdata.sh` requires repair and revalidation before reuse.

## Board checkpoints

Use UART2 as the primary control path. `../../tools/boot-unixnu.sh --wait 30` observes and saves a serial log. `--boot --wait 120` watches for a fresh U-Boot banner after a reset and interrupts autoboot. `--linux` boots stock eMMC Linux. Use `--at-prompt` at a known U-Boot prompt and `--linux --from-uefi` for a serial warm reset from the UEFI menu. The UniXNU path sends `booti` after the verified U-Boot prompt, successful loads and a matching payload size and CRC32.

Capture serial output before reboot. Confirm, in order: stock U-Boot and extlinux, the launcher jump, Firefly UEFI Front Page, UniXNURamDisk payload registration, DarwinBoot kernel/trust-cache/ADT validation, XNU UART output, eMMC window publication, the selected APFS root, writable Data mount, and `launchd` continuing without a panic. Record the exact source commits, image hashes, command and full log for each hardware claim. A host build or an older iPadOS run does not verify macOS 15.

See `../../UNIXNU-PORT.md` for the target, source references and migration sequence.

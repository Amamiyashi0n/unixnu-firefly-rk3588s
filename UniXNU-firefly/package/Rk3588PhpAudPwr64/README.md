# Rk3588PhpAudPwr64 — Probe 272 35th `/dev/rk*` Kernel Driver (64-Bit Dual-Arena `0x7ffffffffULL` Matrix)

- **Device Node & Arena 1 Slot**: `/dev/rkphpaud64` (`0666`, Slot `34` @ `0x31508000` in Arena 1 + 64-slot `FireflyCdevSummaryPage` @ `0x314d0000`), 37th `sysctl debug.firefly_phpaud64`, `0 B` XNU Mach-O segment growth.
- **Silicon Domains Audited (`24/24` Live Hardware Blocks, Passive Read-Only & Zero Controller Resets)**:
 1. **`6/6` High-Speed PHP / Storage / Gigabit Ethernet Fabric (`php_ok = 6`, `php_mask = 0x3f`)**: `GMAC1` (`ethernet@fe1c0000`), `SATA0` AHCI (`sata@fe210000`), `SDMMC` (`mmc@fe2c0000`), `eMMC` HS400ES (`mmc@fe2e0000`), `PIPE_PHY0_GRF` (`0xfd5bc000`), and `PIPE_PHY2_GRF` (`0xfd5c4000`) + `PHP_GRF` (`0xfd5b0000`).
 2. **`12/12` Tri-Audio, Dual-PWMv4, `SPI2` & `6/6` `I2C` Matrix (`audio_io_ok = 12`, `audio_io_mask = 0x0fff`)**: `SPDIF_TX` (`0xfddb0000`), `I2S0_8CH` (`0xfe470000`), `I2S5_8CH` (`0xfddf0000`), `PWM11` (`0xfebe0030`), `PWM14` (`0xfebf0020`), `SPI2` (`0xfeb20000`), and `I2C0/2/3/4/6/7`.
 3. **`6/6` Mixed-Signal Thermal / SARADCv2 / OTPC / TRNGv1 / CRU-PLL / PMU-BISR Silicon Health (`analog_sec_ok = 6`, `analog_sec_mask = 0x3f`)**: `TSADC` (`0xfec00000`), `SARADCv2` (`0xfec10000`), `OTPC_NS` (`0xfecc0000`), `TRNGv1` (`0xfe378000`, `0x46bc`), `CRU` PLL `MODE_CON0`, and `SYS_PMU` `BISR_STATUS` (`0xfd8d8290`).

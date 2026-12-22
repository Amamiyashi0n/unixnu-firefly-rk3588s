# Rk3588PcieSata — ComboPhy0 Dual-Mode PCIe 2.0 x1 & SATA 3.0 AHCI Driver

- **Device Node & Telemetry**: `/dev/rkpciesata` (`0666`, registered post-`devfs` in `kern_exec.c`), `sysctl debug.firefly_pciesata`.
- **Covered DTS Nodes**: `combphy0_ps@fee00000`, `pcie2x1l2@fe190000`, `sata@fe210000`, `php_grf@fd5b0000`, `pipe_phy0_grf@fd5bc000`.
- **Zero-`g_io_map` Lazy Bring-Up**: Maps `CRU`/`PHPTOPCRU`/`SYS_PMU`/`ComboPhy0`/`PCIe2x1l2`/`SATA0` and `64 KiB` `<4 GiB` WC DMA pool (`0x30e00000`) lazily via `IOMemoryDescriptor` on first `ioctl`, powering `PD_PHP` + `PD_PCIE` and validating both PCIe 2.0 LTSSM & SATA 3.0 AHCI 1.30 Port 0 FIS DMA (`FIREFLY_PCIESATA_IOC_INFO`, `FIREFLY_PCIESATA_IOC_SELFTEST`).

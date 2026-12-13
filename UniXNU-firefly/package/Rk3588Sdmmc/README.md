# Rk3588Sdmmc — DesignWare Mobile Storage Host SDMMC0 TF/SD Driver

- **Device Node & Telemetry**: `/dev/rksdmmc` (`0666`, registered post-`devfs` in `kern_exec.c`), `sysctl debug.firefly_sdmmc`.
- **Covered DTS Nodes**: `mmc@fe2c0000` (`VERID = 0x5342270a`).
- **Zero-`g_io_map` Lazy Bring-Up**: Ungates `HCLK_SDMMC0`/`CCLK_EMMC` via `IOMemoryDescriptor`, audits live card-detect status, performs CIU clock-update handshake, and runs 64-word DATA FIFO R/W + 16-descriptor chained IDMAC verification in `0x30e10000` (`64 KiB` `<4 GiB` WC DMA, `FIREFLY_SDMMC_IOC_INFO`, `FIREFLY_SDMMC_IOC_FIFO_BENCH`).

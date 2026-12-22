# Rk3588Vdpu121 — Legacy VDPU121 MPEG-2/Hantro Decoder & IOMMUv2 Driver

- **Device Node & Telemetry**: `/dev/rkvdpu121` (`0666`, registered post-`devfs` in `kern_exec.c`), `sysctl debug.firefly_vdpu121`.
- **Covered DTS Nodes**: `vdpu@fdb50400`, `iommu@fdb50800`, `vpu_service` (fused RK3588S `vepu@fdb50000` intentionally untouched).
- **Zero-`g_io_map` Lazy Bring-Up**: Wakes `PD_VDPU`, maps `1 MiB` `<4 GiB` WC DMA pool (`0x30f00000`), programs `IOMMUv2` page directory `DTE[195]` (`0x30c00000..0x30ffffff`), reads Hantro hardware synthesis IDs, and executes live Intra MPEG-2 macroblock hardware decode (`FIREFLY_VDPU121_IOC_INFO`, `FIREFLY_VDPU121_IOC_DECODE_BENCH`).

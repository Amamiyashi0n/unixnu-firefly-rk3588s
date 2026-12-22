# Rk3588CameraVi — PD_VI / PD_ISP1 Camera Subsystem, 6x MIPI-CSI2 & 3x IOMMUv2 Driver

- **Device Node & Telemetry**: `/dev/rkvi` (`0666`, registered post-`devfs` in `kern_exec.c`), `sysctl debug.firefly_vi`.
- **Covered DTS Nodes**: `rkcif@fdee0000`, `iommu@fdee0800`, `rkisp0@fdff0000`, `iommu@fdff1a00`, `rkisp1@fdff2000`, `iommu@fdff3a00`, `csi2_dphy0_hw@fedc0000`, `csi2_dphy1_hw@fedc8000`, `mipi0..5_csi2_hw@fded0000..fdeda000` (18 camera/VI nodes).
- **Zero-`g_io_map` Parent->Child Power Sequencing**: Sequentially powers `PD_VI` (bit 13) -> `PD_ISP1` (bit 15) and ungates `VI_CRU`/`ISP1_CRU` clocks before first MMIO access, programs `DTE[196]` across all 3 `IOMMUv2` units (`0x31000000` `512 KiB` DMA), and verifies all 14 hardware IP cores (`FIREFLY_VI_IOC_INFO`, `FIREFLY_VI_IOC_SELFTEST`).

# Rk3588Vpu — Native Quad-Core RK3588S VEPU121 Hardware JPEG Encoder Cluster

Drives all 4 RK3588S `VEPU121` hardware JPEG encoder cores (`jpege-core@fdba0000`, `0xfdba4000`, `0xfdba8000`, `0xfdbac000`) at `396 MHz` (`aclk_vdpu_low_root`) on macOS Sequoia 15.8.3 (`24H241`):

- Maps `< 4 GiB` write-combining DMA (`0x30700000..0x307fffff`, `1 MiB`) and MMIO apertures via `IOMemoryDescriptor::withPhysicalAddress` -> `createMappingInTask(kernel_task, 0, kIOMapAnywhere | ...)` (consuming `0` bytes of XNU's `g_io_map` `io_submap`).
- Honors DT `rockchip,skip-pmu-idle-request` on active `PD_VDPU`, programs 4x `rockchip,iommu-v2` (`0xfdba0800..0xfdbac800`, `ENABLE_STALL -> FORCE_RESET -> ZAP -> ENABLE_PAGING`), and dispatches ITU-T.81 baseline JFIF hardware DCT + quantization + Huffman scans across 4 worker threads (`rk3588-vpu-c0..c3`).
- Exposes `/dev/rkvpu`, `sysctl debug.firefly_vpu`, and `firefly-vpu-bench` (Apple `ImageIO.framework` + `CoreGraphics.framework` hardware JFIF decode & PSNR verification: `1,968.3–1,980.9 FPS` 1-core, `7,671.8–7,826.3 FPS` / `502.8–512.9 MPix/s` `3.90x–3.95x` 4-core parallel, `PSNR = 41.49..49.31 dB`, `0` errors).

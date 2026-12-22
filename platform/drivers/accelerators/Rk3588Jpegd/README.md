# Rk3588Jpegd — Native RK3588S VDPU720 Hardware JPEG Decoder (jpegd@fdb90000)

Drives the dedicated RK3588S `VDPU720` (`rockchip,rkv-jpeg-decoder-v1`, `0xfdb90000`, `ver=0xdb1f0005`) hardware JPEG decoder and `jpegd_mmu @ 0xfdb90480` (`rockchip,iommu-v2`) on macOS Sequoia 15.8.3 (`24H241`):

- Maps `< 4 GiB` write-combining DMA (`0x30800000..0x308fffff`, `1 MiB`) and MMIO windows on `kernel_map` via `IOMemoryDescriptor` (`0` bytes in `g_io_map`).
- Honors `rockchip,skip-pmu-idle-request` on active `PD_VDPU`, parses baseline JFIF streams (`SOF0`/`DQT`/`DHT`/`DRI`/`SOS`), builds `VDPU720` Q-table / Huffman mincode / Huffman value side-tables, and decodes directly in silicon to `NV12` with hardware AXI byte & cycle telemetry.
- Exposes `/dev/rkjpegd`, `sysctl debug.firefly_jpegd`, and `firefly-jpegd-bench` verifying end-to-end Silicon-to-Silicon `VEPU121` hardware encode -> `VDPU720` hardware decode round-trips against both ground truth and Apple `ImageIO`/`CoreGraphics`.
- **Verified Silicon Performance (`Probe 203`):** `78–84 us` (`~26.5k` cycles) per `256x256` JFIF -> `NV12` frame (`PSNR = 48.73..49.38 dB` vs ground truth, `42.62..55.11 dB` vs Apple `ImageIO`), **`8,567.9–9,399.8 FPS` (`561.5–616.0 MPix/s`, `928.6 MiB/s` AXI)** sustained decode with `0` errors.

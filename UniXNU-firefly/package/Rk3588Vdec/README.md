# Rk3588Vdec — Native Dual-Core RKVDEC2 (`VDPU381`) 4K Ultra-HD & `IDR + P` DPB Hardware H.264/AVC & HEVC/H.265 Decoder

- **Hardware Blocks:** `rkvdec0 @ 0xfdc38000` + `rkvdec1 @ 0xfdc48000` + `rkvdec_ccu @ 0xfdc30000` (`id=0x53813f05`) at `594 MHz` (`GPLL / 2`) with 4x `rockchip,iommu-v2` (`mmu=0x19`).
- **Memory & Safety:** Maps `128 MiB` `< 4 GiB` WC DMA carveout (`0x20000000..0x27ffffff`, `64 MiB`/core, `32 x 4 KiB` L2 IOMMU PTs) + `20 MiB` WC staging (`0x2d400000`) + `64 KiB` WB bounce & 64-bit funnel-shift alignment-safe copy (`0` B in `g_io_map`, `ZERO_SIMD_OK`, lazy `ioctl` bring-up).
- **Verified Silicon Performance (Probe 212):** **`0` byte mismatches (`99.00 dB`)** vs ISO `OpenH264` & `libde265` across **4K UHD `3840x2160` `GOP4`** (`0 / 49,766,400` B): **`200.9 FPS` (`1,666 MPix/s`, `2.00x` SMP)** 4K H.264 2-core, **`309.8 FPS` (`2,570 MPix/s`, `2.00x` SMP, eq. `8K@77.5 FPS`)** 4K HEVC 2-core, and **`782.9 / 1,145.4 FPS`** 1080p H.264/HEVC 2-core.

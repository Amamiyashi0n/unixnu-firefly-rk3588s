# Rk3588Av1d — Native RK3588S Dedicated AV1 Hardware Video Decoder (`VPU981`) & 4K Zero-Copy `Mali-G610` Suite

- **Hardware Blocks:** `av1d @ 0xfdc70000` (VeriSilicon `VPU981`, `id=0x80019000, build=0x1f8e`), `cache @ 0xfdc80000`, and `av1d_mmu @ 0xfdca0000` (`mmu_cfg=0x0` 1:1 physical bypass) on `PD_VCODEC -> PD_VDPU -> PD_AV1` at `396 MHz`.
- **Memory & Safety:** Maps `96 MiB` `< 4 GiB` WC DMA carveout (`0x32000000..0x37ffffff`: 3 deduplicated `AV1CDF` tables, 10 tile/GM descriptors, `4 x 16 MiB` 4K tiled DPB + ColMV slots, and `16 MiB` contiguous linear `NV12` PP output) + `20 MiB` WC staging (`0x2e800000`) + `64 KiB` WB bounce (`0` B in `g_io_map`, `ZERO_SIMD_OK`).
- **Interfaces:** `/dev/rkav1d` (`major=40`), `sysctl debug.firefly_av1d`, `firefly-av1d-bench`, and `firefly-4k-codec-bench`.
- **Verified Silicon Performance (Probe 212):** **`0` byte mismatches (`99.00 dB`)** vs VideoLAN `dav1d 1.5.5`:
  - **4K Ultra-HD `3840x2160 @ L5.1` `KEY0->P1->P2->P3` (`GOP4`):** **`iso_mism = 0 / 49,766,400`** (`hw=[14,233, 9,573, 9,563, 9,596] us`), **`69.8 FPS` (`579 MPix/s`)** Intra `KEY` & **`91.8 FPS` (`762 MPix/s`)** `GOP4`.
  - **Full-HD `1920x1080`, `640x360` & `256x256`:** `0 / 12,441,600` 1080p `GOP4` (**`242.2 FPS` / `502 MPix/s`**), **`440.4 FPS`** 360p, **`1,265.2 FPS`** 256p.
  - **Pure-Silicon 4K `AV1 -> HEVC` Transcode & Zero-Copy 4K `'420v'` `Mali-G610` Vulkan Presentation:** **`54.97 dB`** 4K `VPU981 -> VEPU580 -> VDPU381` transcode (`52.4 FPS`) and **`101.0 FPS` (`9.90 ms`/frame)** zero-copy `3840x2160` `'420v'` `IOSurface` -> `Mali-G610` Metal/PanVK 1080p presentation.

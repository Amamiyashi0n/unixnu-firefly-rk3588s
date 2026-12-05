# Rk3588Rga (RK3588S Dual-Core RGA3 2D Raster/Blit/CSC Accelerator + `/dev/rkrga` + `firefly-rga-bench`)

Native macOS Sequoia 15.8.3 (`24H241`) dual-core 2D raster graphics accelerator driver and benchmark suite for **Firefly ROC-RK3588S-PC V12**:

- **Sequential Power-Domain & `594 MHz` Clock Bring-Up**: Powers `SYS_PMU` `PD_VCODEC` -> `PD_VDPU` -> `PD_RGA30` (`rga3_core0 @ 0xfdb60000`) and `PD_RGA31` (`rga3_core1 @ 0xfdb70000`, single-bit `HIWORD_UPDATE` preserving `PD_VOP`), configures `CLK_RGA3_0_CORE` and `CLK_RGA3_1_CORE` at `594 MHz` (`GPLL / 2`), ungates/deasserts all `VDPU`/`RGA3` CRU gates and resets, and verifies `RGA3_VERSION_NUM = 0x30076831` on both cores.
- **Dual `rockchip,iommu-v2` & `< 4 GiB` Write-Combining DMA Carveout**: Programs `rga3_0_mmu @ 0xfdb60f00` and `rga3_1_mmu @ 0xfdb70f00` (`mmu_status=0x19`) over `0x30500000..0x306fffff` (`2 MiB`, `DC ZVA`-safe `volatile uint32_t` word stores, zero BSS reference footprint).
- **Hardware `BGRA8888 -> RGBA8888` Blit/Swap & Parallel Worker Dispatch**: Executes `256x256` 32-bpp raster blits with hardware R/B channel swap and bit-exact 262,144-byte CPU reference checking (`0` mismatches) across 1 core (`1,304.1 MPix/s`, `10.43 GB/s`) and both cores concurrently (`1,855.4–1,905 MPix/s`, `14.84–15.25 GB/s`) via `/dev/rkrga`, `/usr/local/bin/firefly-rga-bench`, and `sysctl debug.firefly_rga`.

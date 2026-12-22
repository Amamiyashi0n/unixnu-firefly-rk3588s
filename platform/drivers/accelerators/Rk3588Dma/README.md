# Rk3588Dma — Dual ARM PL330 16-Channel System DMA, 64-Slot HWSpinlock & 5-Island PVTM

- **Hardware Blocks:** `dmac0 @ 0xfea10000` + `dmac1 @ 0xfea30000` (`arm,pl330`, 16 microcoded hardware DMA threads), `hwlock @ 0xfe5a0000` (`rockchip,hwspinlock`, 64 atomic mutexes), and 5-island 25-ring silicon `PVTM` (`0xfda40000..0xfdb30000`).
- **Memory & Safety:** Maps dedicated `< 4 GiB` write-combining carveout `0x30900000..0x30afffff` (2 MiB) and MMIO apertures on `kernel_map` via `IOMemoryDescriptor::withPhysicalAddress` (0 bytes consumed from `g_io_map`), using 100% lazy on-demand `ioctl` bring-up.
- **Interfaces:** BSD character device `/dev/rkdma`, `sysctl debug.firefly_dma`, and TrustCache-signed `/usr/local/bin/firefly-dma-bench`.

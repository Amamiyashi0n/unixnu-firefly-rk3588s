# Rk3588SysFabric — 3rd PL330 (`dmac2`), HDMI0 8-Ch `I2S5_8CH`, Dual GICv3 `ITS0/ITS1` & PMUv3 Driver

- **Device Node & 24th `sysctl` Domain**: `/dev/rkfabric` (`0666`, registered post-`devfs` in `bsd/kern/kern_exec.c`), `sysctl debug.firefly_fabric`.
- **Zero-`g_io_map` Lazy `IOMemoryDescriptor` Architecture**: Maps dedicated `< 4 GiB` write-combining carveout `0x30e40000..0x30ebffff` (`512 KiB`) and MMIO apertures on `kernel_map` on first access (`0` bytes consumed from `g_io_map`).
- **Hardware Subsystems Driven**:
  1. **3rd ARM PrimeCell PL330 (`dma-controller@fed10000`, `dmac2`, `phandle = <0xee>`)**: Ungates `ACLK_DMAC2` (`CLKGATE_CON10` bit 7), verifies `PERIPHID = 0x00241330` / `PCELLID = 0xb105f00d`, and drives all 8 microcoded channels in parallel (`MEMCPY` + `DMASTZ`, `mism = 0`), completing **24/24 hardware PL330 DMA channels** across `dmac0 + dmac1 + dmac2`.
  2. **HDMI0 8-Channel Digital Audio TX (`i2s@fddf0000`, `I2S5_8CH`)**: Powers `PD_VO0`/`PD_VO1`, configures `GPLL` fractional divider (`CLKSEL_CON140..142`) to `12.288 MHz` (`256 * 48 kHz`), audits `DW-HDMI-QP @ 0xfde80000` read-only without disturbing 1080p60 scanout, and streams 24-bit `48 kHz` frames through the 32-entry hardware TX FIFO with `0` underruns.
  3. **Dual ARM GIC-600 ITS (`msi-controller@fe640000` & `0xfe660000`) & ARMv8.2 CoreSight/PMUv3**: Audits `GITS_IIDR`, `GITS_TYPER`, and `GITS_PIDR2` across `ITS0` and `ITS1` (`its_online_mask = 0x3`) plus architectural `ID_AA64DFR0_EL1.PMUVer` / `PMCR_EL0` / `PMCEID0_EL0` telemetry.
- **Full POSIX VFS Semantics**: Supports `open()`, `poll()`/`select()` (`POLLIN | POLLOUT`), `read()` (`cat /dev/rkfabric` formatted telemetry with EOF), `write()` (userland payload DMA `MEMCPY` + `I2S5_8CH` PCM FIFO streaming), and `ioctl()`.

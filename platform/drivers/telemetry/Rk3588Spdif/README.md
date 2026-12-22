# Rk3588Spdif — Rockchip IEC-60958 Digital Optical Audio TX Driver

- **Device Node & Telemetry**: `/dev/rkspdif` (`0666`, registered post-`devfs` in `kern_exec.c`), `sysctl debug.firefly_spdif`.
- **Covered DTS Nodes**: `spdif-tx@fddb0000` (`SPDIF2_TX` / `SPDIF_8CH_2`), `spdif2-sound`, `spdif-dit`.
- **Zero-`g_io_map` Lazy Bring-Up**: Configures `GPLL` fractional divider to `6.144 MHz` `MCLK` (`128 * Fs -> 48.000 kHz`), programs 24-bit consumer LPCM IEC-60958 channel status, and streams zero-underflow stereo sine bursts measurable against the 24 MHz ARM architected timer (`FIREFLY_SPDIF_IOC_INFO`, `FIREFLY_SPDIF_IOC_TONE_BENCH`).

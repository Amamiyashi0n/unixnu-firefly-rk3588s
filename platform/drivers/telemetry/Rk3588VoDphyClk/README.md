# Rk3588VoDphyClk — Probe 266 Display/VO GRF Syscons (29/29), Dual MIPI CSI-2 D-PHY Receivers & Clock-Gate-Link Kernel Driver

- **Device Node**: `/dev/rkvodphy` (`0666`, shared `16 KiB` `d_mmap` slot `28`, `FIREFLY_CDEV_MMAP_VERSION = 266`)
- **Sysctl Telemetry**: `sysctl debug.firefly_vodphy` (31st `debug.firefly_*` kernel domain)
- **Hardware Coverage**:
  1. `syscon@fd5a4000` (`vop_grf`), `syscon@fd5a6000` (`vo0_grf`), `syscon@fd5a8000` (`vo1_grf`) — passive read-only inspection completing **29/29** non-secure SoC GRF/IOC banks.
  2. `csi2-dphy0-hw@fedc0000` & `csi2-dphy1-hw@fedc8000` (`rockchip,rk3588-csi2-dphy-hw`) + `csidphy0..1_grf@fd5b4000..fd5b5000` — completing **2/2** physical MIPI CSI-2 D-PHY receivers.
  3. `mclkout-i2s0..3@fd58c318` (`SYS_GRF`), `20/20` non-HDCP Top-CRU `rockchip,rk3588-clock-gate-link` nodes, and `PWM14@febf0020` non-destructive hardware latch verification.
- **Standing Directives**: Enforces 100% hands-free software operation (`尽量不要我进行手动重启操作`, lazy `kernel_map` MMIO, zero `g_io_map` / prelinked kernel growth, never touching disabled/HDCP blocks) and strict repository hygiene (`注意进行仓库文件的管理，不要东西乱放`).

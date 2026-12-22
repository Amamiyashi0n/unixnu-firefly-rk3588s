# Rk3588EmmcPhyGrf — RK3588S DWCMSHC eMMC 5.1 HS400ES & Strobe DLL, USBDP Combo PHY0, 10-Bank GRF & 12-Block QoS Driver

- **Character Device & Sysctl**: `/dev/rkemmcphy` (`0666`, `FIREFLY_CDEV_SLOT_EMMCPHY = 26`) and 29th sysctl `debug.firefly_emmcphy`.
- **Zero `g_io_map` / Zero Prelinked Kernel Growth**: Built with `-mgeneral-regs-only` and `__DATA_CONST,__const` (`0` `__cstring`), mapping all `< 4 GiB` MMIO windows lazily on `kernel_map` at first userland access.
- **Hardware Domains**:
  1. **Synopsys DWCMSHC eMMC 5.1 HS400ES & 6-Tap Strobe DLL (`mmc@fe2e0000`)**: Passive read-only introspection of SDHCI v4.20 capabilities, 8-bit ADMA2 host state, vendor revision (`0x3137302a`), and live calibrated HS400ES Delay-Locked Loop lock/tap telemetry (`DLL_CTRL`, `DLL_RXCLK`, `DLL_TXCLK`, `DLL_STRBIN`, `DLL_CMDOUT`, `DLL_STATUS0..1`).
  2. **Type-C0 SuperSpeed+ USB 3.1 Gen2 / DisplayPort 1.4 4-Lane Combo PHY (`phy@fed80000` + `usbdpphy0_grf@fd5c8000`)**: Non-disruptive PMA `CMN`, 4-lane `TRSV`, `PCS`, and `USBDPPHY0_GRF` register telemetry.
  3. **10-Bank Cluster / Accelerator / Camera-Display GRF Matrix (`0xfd590000..0xfd5ec000`)**: Audits `bigcore0_grf`, `bigcore1_grf`, `litcore_grf`, `dsu_grf`, `gpu_grf`, `npu_grf`, `csidphy0/1_grf`, and `mipidcphy0/1_grf` (completing `26/26` total SoC GRF/IOC banks).
  4. **12-Block VI/ISP/NPU/SDMMC NoC QoS Extension (`0xfdf3d800..0xfdf72400`) & `PWM14` (`0xfebf0020`)**: Completes `42/42` active SoC NoC QoS shapers alongside `Rk3588NocQos`.
- **Userspace E2E Suite**: `firefly-emmcphy-atgcd-e2e` verifies all `27/27` `/dev/rk*` devices across POSIX `*at()` (`openat`/`fstatat`/`faccessat`), `F_DUPFD_CLOEXEC`, advisory `flock` (`216/216`), Darwin GCD `dispatch_source` (`54/54`), scatter-gather `iovec` (`162/162`), BSD `fctl` (`162/162`), `kqueue` (`54/54`), `v264` RW `16 KiB` `d_mmap` (`27/27`), and `29/29` `sysctl` nodes.

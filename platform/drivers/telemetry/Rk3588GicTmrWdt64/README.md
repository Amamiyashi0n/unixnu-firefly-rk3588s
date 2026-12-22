# Rk3588GicTmrWdt64 (`/dev/rkgictmr64` — Probe 275 38th `/dev/rk*` Driver)

- **Multiplexing & Dual-Arena Slot**: Attached onto `Rk3588GpuAudSpi` `cdevsw` major `0x3b` (`59`) minor `1` (`st_rdev = 0x3b000001`, `0` extra `cdevsw` majors), Slot `37` (`FIREFLY_CDEV_SLOT_GICTMR64`) @ Arena 1 `0x31514000`, `FIREFLY_CDEV_FULL_MASK_U64 = 0x3fffffffffULL`, 40th `sysctl debug.firefly_gictmr64`.
- **Hardware Coverage**:
 1. `8/8` ARM GIC-600 Interrupt Fabric (`GICD@fe600000` + `2xGITS@fe640000/fe660000` + `5xGICR@fe680000..fe71ffff`).
 2. `8/8` 24 MHz Precision Timer (`6xRKTIMER@feae0000` vs `CNTFRQ_EL0`), DesignWare `WDT0@feaf0000` & Persistent `FPST` Pstore (`0x314c0000`).
 3. `6/6` 4-Cluster CPU/DSU GRF (`0xfd590000..0xfd598fff`), 64-Slot `HWSPINLOCK` Slot 60 (`0xfe5a0000`), and `956 KiB` Multimedia `SysSRAM` (`0xff001000`).

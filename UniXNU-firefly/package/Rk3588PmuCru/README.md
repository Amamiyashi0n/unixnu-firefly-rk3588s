# Rk3588PmuCru (`/dev/rkpmucru` & `sysctl debug.firefly_pmucru`)

Lazy zero-`g_io_map` kernel driver package for Firefly ROC-RK3588S-PC on macOS Sequoia 15.8.3 (`24H241`):

- **`28/28` Enabled DTS `power-domain@*` Nodes (`26` Distinct `RK3588_PD_*` Hardware Domains)** (`power-management@fd8d8000`): Audits `PMU2_PWR_GATE_SFTCON0/1`, `PMU2_PWR_GATE_STS`, `PMU2_MEM_SD_GATE_STS0/1`, `PMU2_BISR_STATUS` memory repair, and `PMU2_BUS_IDLE_REQ/ACK/STS`, with parent-before-child idempotent domain wakeup (`>= 24/26` distinct domains / `>= 26/28` DTS nodes powered ON, leaving disabled `PD_FEC`/`PD_SDIO` blocks untouched).
- **Top `CRU` `78/78` `CLKGATE_CON` & `78/78` `SOFTRST_CON` + `20/20` Non-HDCP `rockchip,rk3588-clock-gate-link` Topology** (`clock-controller@fd7c0000`): Audits all `1,248` hardware clock gates, `1,248` reset lines, and `20` non-HDCP clock-gate-link registers.
- **Non-Secure `OTPC` `7/7` Domain Leakage + `8/8` Silicon OPP/PVT Binning Cells (`48 B`)** (`otp@fecc0000`): Reads words `0..27` (`112 B`) for `chip_code = 0x3588`, `cpu_version`, `7` leakage cells (`cpub0, cpub1, cpul, log, gpu, npu, codec`), and `8` `6 B` OPP cells (`cpul, cpub01, cpub23, gpu, npu, dmc, vop, venc`) with zero raw serial exposure.
- **DesignWare `WDT0` Read-Only Audit & `< 4 GiB` `64 KiB` Persistent Pstore Ring** (`watchdog@feaf0000` `0x44570120` + `0x314c0000..0x314cffff` `FPST` 64-record CRC32 telemetry ring).
- **POSIX/BSD VFS, `kqueue`, `FIONREAD`/`FIONBIO`/`FIOASYNC`/`TIOCSPGRP` & RW Zero-Copy `16 KiB` `SYS_mmap`**: Registered at `/dev/rkpmucru` (`0666`, slot `24`) and `sysctl debug.firefly_pmucru` (`27th` domain).

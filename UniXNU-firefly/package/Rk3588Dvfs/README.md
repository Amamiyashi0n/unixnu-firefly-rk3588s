# Rk3588Dvfs (RK3588S 3-Cluster CPU + DSU Dynamic Voltage & Frequency Scaling)

Native macOS Sequoia 15.8.3 (`24H241`) kernel DVFS governor and PMIC/SCMI driver for **Firefly ROC-RK3588S-PC V12**.

## Hardware Topology & Rails (`vendor-roc-rk3588s-pc.dts`)
- **SCMI Clock Protocol (`Rk3588Scmi.cpp`)**: SMC `0x82000010` with shared mailbox at `0x0010f000` (clocks `0=CPUL`, `1=DSU`, `2=CPUB01`, `3=CPUB23`, `5=GPU`).
- **PMIC Regulators (`Rk3588Pmic.cpp`, `Rk3588DvfsBoard.cpp`)**:
  - `vdd_cpu_lit_s0` (`CPUL` Cortex-A55 + `DSU`, `408..1800 MHz`): `RK806` `DCDC_REG2` on `SPI2` (`0xfeb20000` CS0, `550..950 mV`, `12.5 mV/us`).
  - `vdd_cpu_big0_s0` (`CPUB01` Cortex-A76 `cpu 0..1`, `408..2400 MHz`): `RK8602` @ `0x42` on `I2C0` (`0xfd880000`, `550..1050 mV`, `2.3 mV/us`).
  - `vdd_cpu_big1_s0` (`CPUB23` Cortex-A76 `cpu 2..3`, `408..2400 MHz`): `RK8603` @ `0x43` on `I2C0` (`0xfd880000`, `550..1050 mV`, `2.3 mV/us`).
  - `vdd_gpu_s0` (`Mali-G610 MC4`): kept locked at `800 MHz NPLL` via `rk3588-gpu=0`.
- **Governor & Telemetry (`Rk3588Governor.cpp`, `Rk3588Thermal.cpp`)**:
  - Samples per-CPU XNU recount idle residency (`rk3588_cpu_idle_mach`) every `16 ms` (`rk3588-dvfs=6`), scaling voltage before raising frequency and after lowering frequency, with 7-channel `TSADC` thermal step-down and live `sysctl debug.firefly_dvfs` telemetry.

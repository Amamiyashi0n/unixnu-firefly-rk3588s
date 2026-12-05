# Rk3588Sensors (TSADC, SARADCv2, Non-Secure OTPC, PWM11 Fan, I2C2 HYM8563 RTC & RK8602 NPU Rail, Status LEDs)

Native macOS Sequoia 15.8.3 (`24H241`) board environmental, analog-to-digital, silicon OTP, PMIC rail, RTC, and status LED driver for **Firefly ROC-RK3588S-PC V12**:

- **7-Channel TSADC (`0xfec00000`)**: Polls SoC, Big0, Big1, Little, Center, GPU, and NPU die temperatures every 5 s.
- **8-Channel 12-Bit SARADCv2 (`0xfec10000`, `1,800 mV` Vref)**: Samples all 8 analog channels (`CH0` Firefly V12 hardware board-ID divider `~1,790 mV`, `CH1` `adc-keys` Recovery button, `CH2..7` analog inputs).
- **Non-Secure Silicon OTPC (`0xfecc0000`)**: Reads hardware chip code & variant (`0x3588S`), CPU silicon revision (`0x08`), and 6-domain factory leakage currents (`cpub0`, `cpub1`, `cpul`, `gpu`, `npu`, `log` in mA) via `OTPC_AUTO_CTRL` (`read_offset = 0xc00`).
- **20 kHz PWM11 Cooling Fan (`0xfebe0030`, `GPIO3_PD5`)**: Smooth thermal fan curve (`60..255` duty).
- **Serialized `I2C2` (`0xfeaa0000`) Bus Manager**:
  - **HYM8563 (`0x51`)**: Hardware RTC readout + automatic XNU `clock_set_calendar_microtime()` seeding at boot.
  - **RK8602 (`0x42`, `vdd_npu_s0`)**: Live NPU voltage rail telemetry and on-demand `825 mV` enablement (`firefly_sensors_ensure_npu_rail()`).
- **Board Status LEDs**: Steady `:power` LED (`GPIO1_PD5`) + 5 s `:user` heartbeat LED (`GPIO3_PC0`) via single-bit `HIWORD_UPDATE` writes.
- **Telemetry**: Exported via `sysctl debug.firefly_sensors`.
- **PMU1GRF LPDDR4/4X DRAM Topology Telemetry:** Reads `PMU1GRF_OS_REG2` (`0xfd58a208`) and `PMU0_GRF_OS_REG2` (`0xfd588208`) to report DRAM type, active channel mask, and total bus width (`ddr=LPDDR4(ch=0xf,64b)`) in `sysctl debug.firefly_sensors`.

# Rk3588Sensors (RK3588S 7-Channel TSADC, PWM11 Cooling Fan & HYM8563 RTC)

Native macOS Sequoia 15.8.3 (`24H241`) kernel sensor, thermal cooling, and real-time clock driver for **Firefly ROC-RK3588S-PC V12**.

## Features
- **`TSADC` (`0xfec00000`)**: Polls all 7 on-die thermal channels (`soc`, `cpu_big0`, `cpu_big1`, `cpu_little`, `center`, `gpu`, `npu`) in millidegrees Celsius.
- **`PWM11` (`0xfebe0030`, `GPIO3_PD5` `pwm11m3`)**: Drives the 20 kHz cooling fan across a 7-step acoustic/thermal curve (`60..255`).
- **`HYM8563` (`0x51` on `I2C2` `0xfeaa0000`)**: Reads battery-backed UTC calendar time.
- **`sysctl debug.firefly_sensors`**: Exposes live die temperatures, fan PWM duty, and hardware RTC timestamp to userspace.

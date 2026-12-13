# Rk3588BoardIo — 160-Pin GPIO0..4, PWM11/14, 6x I2C, SPI2 RK806-1 PMIC & Full-SoC 136-Node E2E Suite

- **Device Node & Telemetry**: `/dev/rkboardio` (`0666`, registered post-`devfs` in `kern_exec.c`), `sysctl debug.firefly_boardio`.
- **Covered DTS Nodes**: `gpio0..4` (`VER_ID = 0x0101157c`), `pwm11@febe0030`, `pwm14@febf0020`, `i2c0/2/3/4/6/7`, `spi@feb20000` + `rk806single@0` (10-buck + 11-LDO PMIC), `rk8602@42`/`rk8603@43`, `watchdog@feaf0000`, `serial@feb50000`, plus `firefly-drivers-e2e.c` auditing all **136/136** `status = "okay"` DTS nodes.

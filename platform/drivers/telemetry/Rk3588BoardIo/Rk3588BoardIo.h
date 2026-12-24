// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588BoardIo.h: 5x GPIO0..4 (160-pin), Dual PWM11/14, 6x I2C0/2/3/4/6/7, SPI2 RK806-1 10-Buck PMIC, DW_WDT0 & UART2
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_BOARDIO_MAGIC 0x4244494fu /* 'BDIO' */

typedef struct FireflyBoardIoInfo {
  uint32_t magic;
  uint32_t ready;
  uint32_t gpio_ver_id[5];     /* 0x0101157c across GPIO0..4 */
  uint32_t gpio_ext_port[5];   /* Live 160-pin input snapshot */
  uint32_t gpio_ddr[5];        /* Direction masks */
  uint32_t pwm11_period;
  uint32_t pwm11_duty;
  uint32_t pwm14_period;
  uint32_t pwm14_duty;
  uint32_t pwm14_latch_ok;
  uint32_t i2c_online_mask;    /* 6 enabled buses: bit0=I2C0,1=I2C2,2=I2C3,3=I2C4,4=I2C6,5=I2C7 -> 0x3f */
  uint32_t rk8602_b0_uv;
  uint32_t rk8603_b1_uv;
  uint32_t rk806_chip_ver;
  uint32_t rk806_buck_mv[10];
  uint32_t wdt0_cr;
  uint32_t wdt0_torr;
  uint32_t wdt0_ccvr;
  uint32_t uart2_ucv;
  uint32_t uart2_cpr;
  uint32_t total_runs;
  uint32_t last_bench_us;
} FireflyBoardIoInfo;

typedef struct FireflyBoardIoBenchReq {
  uint32_t iters;
  uint32_t gpio_banks_ok;
  uint32_t i2c_buses_ok;
  uint32_t pmic_rails_ok;
  uint32_t pwm_latch_ok;
  uint32_t elapsed_us;
  uint32_t crc32;
} FireflyBoardIoBenchReq;

#define FIREFLY_BOARDIO_IOC_INFO              _IOR('B', 1, FireflyBoardIoInfo)
#define FIREFLY_BOARDIO_IOC_BENCH             _IOWR('B', 2, FireflyBoardIoBenchReq)
#define FIREFLY_BOARDIO_IOC_SET_FAN           _IOW('B', 3, int32_t)
#define FIREFLY_BOARDIO_IOC_GET_FAN           _IOR('B', 4, int32_t)
#define FIREFLY_BOARDIO_IOC_SET_POWER_PROFILE _IOW('B', 5, int32_t)
#define FIREFLY_BOARDIO_IOC_GET_POWER_PROFILE _IOR('B', 6, int32_t)

void firefly_boardio_start(void);
void firefly_boardio_register_dev(void);
size_t firefly_boardio_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

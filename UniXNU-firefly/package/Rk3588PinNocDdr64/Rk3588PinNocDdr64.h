// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588PinNocDdr64.h: Probe 274 37th /dev/rk* Kernel Driver (64-Bit Dual-Arena 37/37 Matrix)
// 5-Bank 160-Pin GPIOv2 Controller Matrix (gpio0@fd8a0000, gpio1..4@fec20000..fec50000),
// 8-Subbank Multi-Voltage Pinmux/Drive-Strength/Schmitt-IE IOC Crossbar (0xfd5f0000..0xfd5fdfff),
// 6-Domain 4-Ch 64-Bit LPDDR4x Geometry / PMU1-SYS-GRF / Live USB+VOP NoC QoS Fabric &
// 64-Bit 0x1fffffffffULL Dual-Arena /dev/rk* Matrix (/dev/rkpinnoc64 0666 slot 36 @ 0x31510000,
// cdevsw major 0x3c minor-1 mux on Rk3588PvtmCodecCap, 39th sysctl debug.firefly_pinnoc64, 0 B segment growth)

#ifndef FIREFLY_RK3588_PIN_NOC_DDR64_H
#define FIREFLY_RK3588_PIN_NOC_DDR64_H

#include <stdint.h>
#include <stddef.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_PINNOC64_MAGIC        0x504e3634u /* 'PN64' */
#define FIREFLY_PINNOC64_GPIO_COUNT   5u          /* GPIO0..GPIO4 (160 pins) */
#define FIREFLY_PINNOC64_IOC_COUNT    8u          /* PMU1, PMU2, BUS, VCCIO1_4, VCCIO3_5, VCCIO2, VCCIO6, EMMC */
#define FIREFLY_PINNOC64_MEMNOC_COUNT 6u          /* LPDDR4x OS_REG2, PMU1_CON0, CHIP_ID, PMU2_BISR, 4xUSB_QOS, 2xVOP_QOS */

typedef struct FireflyPinNoc64Info {
  uint32_t magic;            /* FIREFLY_PINNOC64_MAGIC */
  uint32_t ready;            /* 1 when 5/5 gpio + 8/8 ioc + 6/6 mem_noc pass */

  /* 1. 5-Bank 160-Pin Rockchip GPIOv2 Matrix */
  uint32_t gpio_ok;          /* 5 */
  uint32_t gpio_mask;        /* 0x1f */
  uint32_t gpio_ver_id;      /* 0x0101157c */
  uint32_t gpio_total_pins;  /* 160 */
  uint32_t gpio_out_pins;
  uint32_t gpio_high_pins;
  uint32_t gpio_irq_pins;
  uint32_t gpio_ext_port[FIREFLY_PINNOC64_GPIO_COUNT];

  /* 2. 8-Subbank Multi-Voltage Pinmux / Drive-Strength / Schmitt-IE IOC Crossbar */
  uint32_t ioc_ok;           /* 8 */
  uint32_t ioc_mask;         /* 0xff */
  uint32_t ioc_words[FIREFLY_PINNOC64_IOC_COUNT];
  uint32_t ioc_crc32;

  /* 3. 6-Domain LPDDR4x Geometry / Core-GRF-PMU2 / Live USB+VOP NoC QoS Fabric */
  uint32_t mem_noc_ok;       /* 6 */
  uint32_t mem_noc_mask;     /* 0x3f */
  uint32_t ddr_os_reg2;      /* PMU1_GRF + 0x0208 (4-ch 64-bit LPDDR4x geometry) */
  uint32_t pmu1_soc_con0;    /* PMU1_GRF + 0x0000 */
  uint32_t sys_chip_id;      /* 0x3588 */
  uint32_t pmu2_bisr_status; /* SYS_PMU + 0x0290 */
  uint32_t noc_shapers_ok;   /* 6 (4xUSB + 2xVOP live shapers) */
  uint32_t noc_usb_prio;     /* USB QoS + 0x08 */
  uint32_t noc_vop_prio;     /* VOP QoS + 0x08 */

  /* 4. 64-Bit Dual-Arena 37/37 Matrix */
  uint32_t cdev_slot_count;  /* 37 */
  uint32_t cdev_slot_id;     /* 36 (FIREFLY_CDEV_SLOT_PINNOC64) */
  uint32_t cdev_slot_phys;   /* 0x31510000u */
  uint32_t cdev_arena0_phys; /* 0x31400000u */
  uint32_t cdev_arena1_phys; /* 0x31500000u */
  uint32_t cdev_summary_phys;/* 0x314d0000u */
  uint64_t cdev_full64_mask; /* 0x0000001fffffffffULL */

  uint64_t total_writes;
  uint32_t total_runs;
  uint32_t last_bench_us;
  uint32_t last_crc32;
} FireflyPinNoc64Info;

typedef struct FireflyPinNoc64BenchReq {
  uint32_t iters;
  uint32_t gpio_ok;
  uint32_t ioc_ok;
  uint32_t mem_noc_ok;
  uint32_t cdev_slot_count;
  uint64_t cdev_full64_mask;
  uint32_t elapsed_us;
  uint32_t crc32;
} FireflyPinNoc64BenchReq;

#define FIREFLY_PINNOC64_IOC_INFO        _IOR('P', 1, FireflyPinNoc64Info)
#define FIREFLY_PINNOC64_IOC_AUDIT_BENCH _IOWR('P', 2, FireflyPinNoc64BenchReq)

#ifdef KERNEL
void   firefly_pinnoc64_start(void);
void   firefly_pinnoc64_register_dev(void);
size_t firefly_pinnoc64_format(char *buf, size_t cap);
#endif

#ifdef __cplusplus
}
#endif

#endif /* FIREFLY_RK3588_PIN_NOC_DDR64_H */

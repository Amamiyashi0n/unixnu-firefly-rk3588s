// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588GpuAudSpi.h: Probe 268 31st Capstone /dev/rk* Kernel Driver
//                    ARM Mali-G610 MC4 Valhall CSF Architecture & MMU/MCU Matrix (gpu@fb000000, gpu_grf@fd5a0000),
//                    Dual 8-Ch I2S-TDM Audio Controllers (i2s0_8ch@fe470000 ES8388 & i2s5_8ch@fddf0000 HDMI0),
//                    Rockchip SPI2 PMIC Master (spi@feb20000 + RK806), 6/6 Active I2C Masters,
//                    Dual Active PWMv4 (pwm11@febe0030 Fan & pwm14@febf0020), and 64-Slot HWSPINLOCK (hwspinlock@fe5a0000)
//                    (/dev/rkgpuaud 0666 slot 30, 33rd sysctl debug.firefly_gpuaud, 0 B g_io_map & 0 B kernel growth)

#ifndef FIREFLY_RK3588_GPU_AUD_SPI_H
#define FIREFLY_RK3588_GPU_AUD_SPI_H

#include <stdint.h>
#include <stddef.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_GPUAUD_MAGIC     0x47504153u /* 'GPAS' */
#define FIREFLY_GPUAUD_I2S_COUNT 2u          /* i2s0_8ch @ 0xfe470000, i2s5_8ch @ 0xfddf0000 */
#define FIREFLY_GPUAUD_I2C_COUNT 6u          /* i2c0, i2c2, i2c3, i2c4, i2c6, i2c7 */
#define FIREFLY_GPUAUD_PWM_COUNT 2u          /* pwm11 @ 0xfebe0030, pwm14 @ 0xfebf0020 */

typedef struct FireflyGpuAudInfo {
  uint32_t magic;              /* FIREFLY_GPUAUD_MAGIC ('GPAS') */
  uint32_t ready;              /* 1 when Mali-G610 MC4 + 2xI2S-TDM + SPI2/RK806 + 6xI2C + 2xPWM + HWSPINLOCK pass */

  /* 1. ARM Mali-G610 MC4 Valhall CSF GPU (gpu@fb000000, gpu_grf@fd5a0000) */
  uint32_t gpu_pd_on;          /* 1 when PD_GPU repaired & active */
  uint32_t gpu_id;             /* GPU + 0x0000 (0xa8670005 = Mali-G610 Valhall arch 10.8.6) */
  uint32_t gpu_l2_features;    /* GPU + 0x0004 */
  uint32_t gpu_core_features;  /* GPU + 0x0008 */
  uint32_t gpu_tiler_features; /* GPU + 0x000c */
  uint32_t gpu_mem_features;   /* GPU + 0x0010 */
  uint32_t gpu_mmu_features;   /* GPU + 0x0014 */
  uint32_t gpu_as_present;     /* GPU + 0x0018 */
  uint32_t gpu_csf_id;         /* GPU + 0x001c */
  uint32_t gpu_status;         /* GPU + 0x0034 */
  uint32_t gpu_thread_max;     /* GPU + 0x00a0 */
  uint32_t gpu_shader_present; /* GPU + 0x0100 (0x00050005 -> 4 MC4 shader cores) */
  uint32_t gpu_shader_cores;   /* popcount(gpu_shader_present) == 4 */
  uint32_t gpu_l2_present;     /* GPU + 0x0120 */
  uint32_t gpu_mcu_status;     /* GPU + 0x0704 */
  uint32_t gpu_stack_present;  /* GPU + 0x0e00 (0x55) */
  uint32_t gpu_grf_con0;       /* gpu_grf@fd5a0000 + 0x0000 */
  uint32_t gpu_clksel158;      /* CRU + 0x0578 */

  /* 2. Dual 8-Ch I2S-TDM Audio Controllers (i2s0_8ch@fe470000 & i2s5_8ch@fddf0000) */
  uint32_t pd_audio_on;        /* 1 when PD_AUDIO (domain 38) repaired & active */
  uint32_t i2s_ok;             /* 2 */
  uint32_t i2s_mask;           /* 0x03 */
  uint32_t i2s_txcr[FIREFLY_GPUAUD_I2S_COUNT];
  uint32_t i2s_rxcr[FIREFLY_GPUAUD_I2S_COUNT];
  uint32_t i2s_ckr[FIREFLY_GPUAUD_I2S_COUNT];
  uint32_t i2s_xfer[FIREFLY_GPUAUD_I2S_COUNT];
  uint32_t i2s_clkdiv[FIREFLY_GPUAUD_I2S_COUNT];

  /* 3. SPI2 PMIC Master (spi@feb20000 + RK806), 6/6 I2C, Dual PWMv4 & 64-Slot HWSPINLOCK */
  uint32_t spi2_ctrlr0;        /* SPI2 + 0x0000 */
  uint32_t spi2_baudr;         /* SPI2 + 0x0010 */
  uint32_t spi2_sr;            /* SPI2 + 0x0024 */
  uint32_t spi2_version;       /* SPI2 + 0x002c */
  uint32_t rk806_chip_ver;     /* (reg[0x5a] << 8) | reg[0x5b] */
  uint32_t rk806_gpu_buck1_mv; /* RK806 BUCK1 VDD_GPU rail in mV */
  uint32_t i2c_ok;             /* 6 */
  uint32_t i2c_mask;           /* 0x3f */
  uint32_t i2c_clkdiv[FIREFLY_GPUAUD_I2C_COUNT];
  uint32_t pwm_period[FIREFLY_GPUAUD_PWM_COUNT];
  uint32_t pwm_duty[FIREFLY_GPUAUD_PWM_COUNT];
  uint32_t pwm_ctrl[FIREFLY_GPUAUD_PWM_COUNT];
  uint32_t hwlock_slots;       /* 64 */
  uint32_t hwlock_slot62_ok;   /* 1 when atomic lock/contend/release/handoff passes on slot 62 */

  uint64_t total_writes;
  uint32_t total_runs;
  uint32_t last_bench_us;
  uint32_t last_crc32;
} FireflyGpuAudInfo;

typedef struct FireflyGpuAudBenchReq {
  uint32_t iters;              /* in: benchmark iterations (1..64, default 8) */
  uint32_t gpu_id;             /* out: 0xa8670005 */
  uint32_t gpu_shader_cores;   /* out: 4 */
  uint32_t i2s_ok;             /* out: 2 */
  uint32_t rk806_chip_ver;     /* out */
  uint32_t i2c_ok;             /* out: 6 */
  uint32_t hwlock_slot62_ok;   /* out: 1 */
  uint32_t elapsed_us;         /* out */
  uint32_t crc32;              /* out */
} FireflyGpuAudBenchReq;

#define FIREFLY_GPUAUD_IOC_INFO        _IOR('G', 1, FireflyGpuAudInfo)
#define FIREFLY_GPUAUD_IOC_AUDIT_BENCH _IOWR('G', 2, FireflyGpuAudBenchReq)

void   firefly_gpuaud_start(void);
void   firefly_gpuaud_register_dev(void);
size_t firefly_gpuaud_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

#endif /* FIREFLY_RK3588_GPU_AUD_SPI_H */

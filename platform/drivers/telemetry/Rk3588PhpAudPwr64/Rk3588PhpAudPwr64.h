// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588PhpAudPwr64.h: Probe 272 35th /dev/rk* Kernel Driver (64-Bit Dual-Arena 35/35 Matrix)
// 6-Block High-Speed PHP / Storage / Gigabit Ethernet Fabric (GMAC1 EQOS + SATA0 AHCI +
// SDMMC DWC_MSHC + eMMC DWCMSHC + PIPE_PHY0_GRF + PIPE_PHY2/PHP_GRF),
// 12-Block Tri-Audio (SPDIF_TX + I2S0_8CH + I2S5_8CH) / Dual-PWMv4 (PWM11 + PWM14) /
// SPI2 / 6-Controller I2C Matrix (I2C0, I2C2, I2C3, I2C4, I2C6, I2C7),
// 6-Block Mixed-Signal TSADC/SARADCv2/OTPC/TRNGv1/CRU-PLL/PMU-BISR Silicon Health &
// 64-Bit 0x7ffffffffULL Dual-Arena /dev/rk* Matrix (/dev/rkphpaud64 0666 slot 34 @ 0x31508000,
// 37th sysctl debug.firefly_phpaud64, 0 B Mach-O segment growth)

#ifndef FIREFLY_RK3588_PHP_AUD_PWR64_H
#define FIREFLY_RK3588_PHP_AUD_PWR64_H

#include <stdint.h>
#include <stddef.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_PHPAUD64_MAGIC 0x50413634u /* 'PA64' */
#define FIREFLY_PHPAUD64_PHP_COUNT 6u /* gmac1, sata0_ahci, sdmmc, emmc, pipe_phy0_grf, pipe_phy2_grf */
#define FIREFLY_PHPAUD64_AUDIO_COUNT 12u /* spdif_tx, i2s0, i2s5, pwm11, pwm14, spi2, i2c0/2/3/4/6/7 */
#define FIREFLY_PHPAUD64_ANALOG_COUNT 6u /* tsadc, saradc, otpc, trng, cru_pll, pmu_bisr */

typedef struct FireflyPhpAud64Info {
 uint32_t magic; /* FIREFLY_PHPAUD64_MAGIC ('PA64') */
 uint32_t ready; /* 1 when 6/6 php + 12/12 audio_io + 6/6 analog_sec pass */

 /* 1. 6-Block High-Speed PHP / Storage / Gigabit Ethernet Fabric */
 uint32_t php_ok; /* 6 */
 uint32_t php_mask; /* 0x3f */
 uint32_t php_id[FIREFLY_PHPAUD64_PHP_COUNT]; /* GMAC1 VER, AHCI VS, SDMMC VERID, eMMC VER, PHY0/2 GRF */
 uint32_t php_aux[FIREFLY_PHPAUD64_PHP_COUNT]; /* GMAC1 HWF1, AHCI CAP, SDMMC HCON, eMMC DLL0, PHP_GRF */

 /* 2. 12-Block Tri-Audio (SPDIF_TX + I2S0_8CH + I2S5_8CH), Dual-PWMv4, SPI2 & 6xI2C Matrix */
 uint32_t audio_io_ok; /* 12 */
 uint32_t audio_io_mask; /* 0x0fff */
 uint32_t audio_io_reg[FIREFLY_PHPAUD64_AUDIO_COUNT];/* CFGR, I2S0/5 CKR, PWM11/14 PER, SPI2 VER, 6xI2C DIV */
 uint32_t spdif_chnlr0; /* spdif-tx@fddb0000 + 0x00c0 */
 uint32_t i2s0_txcr; /* i2s0@fe470000 + 0x0000 */
 uint32_t i2s5_txcr; /* i2s5@fddf0000 + 0x0000 */

 /* 3. 6-Block Mixed-Signal Thermal/ADC/OTP/TRNG/CRU/PMU Health & 64-Bit Dual-Arena 35/35 */
 uint32_t analog_sec_ok; /* 6 */
 uint32_t analog_sec_mask; /* 0x3f */
 uint32_t tsadc_auto_con; /* tsadc@fec00000 + 0x0004 */
 uint32_t tsadc_code0; /* tsadc@fec00000 + 0x002c & 0x1ff */
 uint32_t saradc_data0; /* saradc@fec10000 + 0x0120 & 0xfff */
 uint32_t otpc_sbpi_ctrl; /* otpc@fecc0000 + 0x0004 */
 uint32_t trng_version; /* rng@fe378000 + 0x00f0 (0x46bc) */
 uint32_t cru_mode_con0; /* cru@fd7c0000 + 0x0280 */
 uint32_t pmu_bisr_status; /* pmu@fd8d8000 + 0x0290 */
 uint32_t pmu_pwr_status; /* pmu@fd8d8000 + 0x0180 */

 uint32_t cdev_slot_count; /* 35 */
 uint32_t cdev_slot_id; /* 34 (FIREFLY_CDEV_SLOT_PHPAUD64) */
 uint32_t cdev_slot_phys; /* 0x31508000u */
 uint32_t cdev_arena0_phys; /* 0x31400000u */
 uint32_t cdev_arena1_phys; /* 0x31500000u */
 uint32_t cdev_summary_phys; /* 0x314d0000u */
 uint64_t cdev_full64_mask; /* 0x00000007ffffffffULL */

 uint64_t total_writes;
 uint32_t total_runs;
 uint32_t last_bench_us;
 uint32_t last_crc32;
} FireflyPhpAud64Info;

typedef struct FireflyPhpAud64BenchReq {
 uint32_t iters;
 uint32_t php_ok;
 uint32_t audio_io_ok;
 uint32_t analog_sec_ok;
 uint32_t cdev_slot_count;
 uint64_t cdev_full64_mask;
 uint32_t elapsed_us;
 uint32_t crc32;
} FireflyPhpAud64BenchReq;

#define FIREFLY_PHPAUD64_IOC_INFO _IOR('H', 1, FireflyPhpAud64Info)
#define FIREFLY_PHPAUD64_IOC_AUDIT_BENCH _IOWR('H', 2, FireflyPhpAud64BenchReq)

#ifdef KERNEL
void firefly_phpaud64_start(void);
void firefly_phpaud64_register_dev(void);
size_t firefly_phpaud64_format(char *buf, size_t cap);
#endif

#ifdef __cplusplus
}
#endif

#endif /* FIREFLY_RK3588_PHP_AUD_PWR64_H */

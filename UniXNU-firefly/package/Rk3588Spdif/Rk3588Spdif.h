// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Spdif.h: Rockchip SPDIF_TX2 (spdif-tx@fddb0000) 24-bit 48 kHz IEC-60958 Digital Audio Transmitter
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <sys/ioccom.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIREFLY_SPDIF_MAGIC 0x53504446u /* 'SPDF' */

typedef struct FireflySpdifInfo {
  uint32_t magic;
  uint32_t ready;
  uint32_t mclk_hz;             /* 6,144,000 Hz (128 * 48,000 Hz) */
  uint32_t target_fs_hz;        /* 48,000 Hz */
  uint32_t measured_fs_hz;      /* Hardware crystal-drained stereo frame rate */
  uint32_t cfgr;
  uint32_t chnlr0;              /* IEC-60958 Consumer LPCM 48 kHz Channel Status */
  uint32_t chnlr1;
  uint32_t fifo_depth;          /* 32 subframes */
  uint32_t total_frames_tx;
  uint32_t underflows;
  uint32_t last_burst_us;
} FireflySpdifInfo;

typedef struct FireflySpdifTxReq {
  uint32_t stereo_frames;       /* 64..4096 (default 512 = 1,024 subframes) */
  uint32_t tone_hz;             /* default 1000 Hz */
  uint32_t subframes_pushed;
  uint32_t elapsed_us;
  uint32_t measured_fs_hz;
  uint32_t underflows;
} FireflySpdifTxReq;

#define FIREFLY_SPDIF_IOC_INFO _IOR('S', 1, FireflySpdifInfo)
#define FIREFLY_SPDIF_IOC_TX   _IOWR('S', 2, FireflySpdifTxReq)

void firefly_spdif_start(void);
void firefly_spdif_register_dev(void);
size_t firefly_spdif_format(char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

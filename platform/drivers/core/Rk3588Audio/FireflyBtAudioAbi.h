// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyBtAudioAbi.h: Shared lock-free stereo 48 kHz PCM ring buffer between
// FireflyAudio.driver (CoreAudio HAL "Firefly Bluetooth Audio") and firefly-bt (A2DP bridge).
#pragma once
#include <stdint.h>

#define FIREFLY_BT_AUDIO_RING_PATH   "/private/var/tmp/firefly-bt-audio.ring"
#define FIREFLY_BT_AUDIO_MAGIC       0x46425441u /* 'FBTA' */
#define FIREFLY_BT_AUDIO_VERSION     1u
#define FIREFLY_BT_AUDIO_RATE        48000u
#define FIREFLY_BT_AUDIO_CHANNELS    2u
#define FIREFLY_BT_AUDIO_RING_FRAMES 16384u

typedef struct FireflyBtAudioRing {
  uint32_t magic;
  uint32_t version;
  uint32_t sample_rate;
  uint32_t channels;
  uint32_t ring_frames;
  uint32_t active;
  uint32_t peak_s16;
  uint32_t reserved;
  uint64_t write_pos;
  uint64_t read_pos;
  int16_t  pcm[FIREFLY_BT_AUDIO_RING_FRAMES * FIREFLY_BT_AUDIO_CHANNELS];
} FireflyBtAudioRing;

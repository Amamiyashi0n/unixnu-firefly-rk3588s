// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-sbc.h: Minimal zero-dependency Bluetooth A2DP SBC encoder
// (8 subbands, 16 blocks, Stereo, Loudness allocation, 16..48 kHz, bitpool 2..53).
#pragma once

#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#define FIREFLY_SBC_SUBBANDS 8
#define FIREFLY_SBC_BLOCKS   16
#define FIREFLY_SBC_CHANNELS 2
#define FIREFLY_SBC_PCM_FRAMES (FIREFLY_SBC_SUBBANDS * FIREFLY_SBC_BLOCKS) /* 128 */
#define FIREFLY_SBC_MAX_FRAME_BYTES (12u + 2u * 53u) /* 118 B at bitpool=53 */

typedef struct FireflySbcEncoder {
  float x[FIREFLY_SBC_CHANNELS][80];
  float cos_tab[FIREFLY_SBC_SUBBANDS][16];
  float proto[80];
  uint8_t freq_idx; /* 0=16k, 1=32k, 2=44.1k, 3=48k */
  uint8_t bitpool;
  int inited;
} FireflySbcEncoder;

static inline size_t firefly_sbc_frame_len(uint8_t bitpool) {
  return 12u + 2u * (size_t)bitpool;
}

static inline uint8_t firefly_sbc_hdr1(uint8_t freq_idx) {
  /* 16 blocks (0x30) | STEREO (0x08) | LOUDNESS (0x00) | 8 subbands (0x01) */
  return (uint8_t)(((freq_idx & 0x03u) << 6) | 0x39u);
}

static inline uint8_t firefly_sbc_crc8(const uint8_t *hdr_after_sync, size_t nbytes) {
  uint8_t crc = 0x0fu;
  for (size_t i = 0; i < nbytes; ++i) {
    crc ^= hdr_after_sync[i];
    for (int b = 0; b < 8; ++b) {
      crc = (crc & 0x80u) ? (uint8_t)((crc << 1) ^ 0x1du) : (uint8_t)(crc << 1);
    }
  }
  return crc;
}

static inline double firefly_sbc_bessel_i0(double x) {
  double s = 1.0, t = 1.0;
  for (int k = 1; k < 24; ++k) {
    t *= (x * x) / (4.0 * (double)k * (double)k);
    s += t;
  }
  return s;
}

static inline void firefly_sbc_init(FireflySbcEncoder *enc, uint8_t freq_idx, uint8_t bitpool) {
  memset(enc, 0, sizeof(*enc));
  enc->freq_idx = (uint8_t)(freq_idx & 0x03u);
  if (bitpool < 2u) bitpool = 2u;
  if (bitpool > 53u) bitpool = 53u;
  enc->bitpool = bitpool;

  /* 80-tap Kaiser-windowed sinc prototype filter for 8-subband cosine-modulated PQMF */
  const double beta = 6.5;
  const double inv_i0 = 1.0 / firefly_sbc_bessel_i0(beta);
  double sum = 0.0;
  for (int n = 0; n < 80; ++n) {
    double dx = (double)n - 40.0;
    double sinc = (fabs(dx) < 1e-12) ? (1.0 / 16.0)
                                     : (sin(3.14159265358979323846 * dx / 16.0) /
                                        (3.14159265358979323846 * dx));
    double r = (2.0 * (double)n / 80.0) - 1.0;
    double rad = 1.0 - r * r;
    double w = firefly_sbc_bessel_i0(beta * sqrt(rad > 0.0 ? rad : 0.0)) * inv_i0;
    double v = sinc * w;
    enc->proto[n] = (float)v;
    sum += v;
  }
  /* Scale prototype to match A2DP 8-subband PQMF unity analysis/synthesis gain */
  const float gain = (sum > 0.0) ? (float)(2.0 / sum) : 1.0f;
  for (int n = 0; n < 80; ++n) enc->proto[n] *= gain;
  /* A2DP spec analysis filterbank sign pattern: negate odd 16-tap blocks (k=1,3 -> 16..31, 48..63) */
  for (int i = 16; i < 32; ++i) enc->proto[i] = -enc->proto[i];
  for (int i = 48; i < 64; ++i) enc->proto[i] = -enc->proto[i];

  /* Analysis cosine matrix: cos((sb + 0.5) * (i - 4) * pi / 8) */
  const double pi_8 = 3.14159265358979323846 / 8.0;
  for (int sb = 0; sb < FIREFLY_SBC_SUBBANDS; ++sb) {
    for (int i = 0; i < 16; ++i) {
      enc->cos_tab[sb][i] = (float)cos(((double)sb + 0.5) * ((double)i - 4.0) * pi_8);
    }
  }
  enc->inited = 1;
}

static inline void firefly_sbc_calc_bits_stereo(uint8_t freq_idx, uint8_t bitpool,
                                                const uint8_t sf[2][8],
                                                uint8_t bits[2][8]) {
  static const int8_t kOffset8[4][8] = {
    { -2,  0,  0,  0,  0,  0,  0,  1 }, /* 16 kHz */
    { -3,  0,  0,  0,  0,  0,  1,  2 }, /* 32 kHz */
    { -4,  0,  0,  0,  0,  0,  1,  2 }, /* 44.1 kHz */
    { -4,  0,  0,  0,  0,  0,  1,  2 }, /* 48 kHz */
  };
  int bitneed[2][8];
  int max_bitneed = 0;
  for (int ch = 0; ch < 2; ++ch) {
    for (int sb = 0; sb < 8; ++sb) {
      if (sf[ch][sb] == 0) {
        bitneed[ch][sb] = -5;
      } else {
        int loudness = (int)sf[ch][sb] - (int)kOffset8[freq_idx & 3u][sb];
        bitneed[ch][sb] = (loudness > 0) ? (loudness / 2) : loudness;
      }
      if (bitneed[ch][sb] > max_bitneed) max_bitneed = bitneed[ch][sb];
    }
  }

  int bitcount = 0;
  int slicecount = 0;
  int bitslice = max_bitneed + 1;
  do {
    bitslice--;
    bitcount += slicecount;
    slicecount = 0;
    for (int ch = 0; ch < 2; ++ch) {
      for (int sb = 0; sb < 8; ++sb) {
        if ((bitneed[ch][sb] > bitslice + 1) && (bitneed[ch][sb] < bitslice + 16)) {
          slicecount++;
        } else if (bitneed[ch][sb] == bitslice + 1) {
          slicecount += 2;
        }
      }
    }
  } while (bitcount + slicecount < (int)bitpool);

  if (bitcount + slicecount == (int)bitpool) {
    bitcount += slicecount;
    bitslice--;
  }

  /* Recompute exact bitcount after clamping [2..16] per A2DP spec */
  bitcount = 0;
  for (int ch = 0; ch < 2; ++ch) {
    for (int sb = 0; sb < 8; ++sb) {
      if (bitneed[ch][sb] < bitslice + 2) {
        bits[ch][sb] = 0;
      } else {
        int b = bitneed[ch][sb] - bitslice;
        bits[ch][sb] = (uint8_t)(b > 16 ? 16 : b);
        bitcount += bits[ch][sb];
      }
    }
  }

  /* A2DP spec STEREO remainder pass 1: iterate subband outer, channel inner */
  for (int sb = 0; sb < 8 && bitcount < (int)bitpool; ++sb) {
    for (int ch = 0; ch < 2 && bitcount < (int)bitpool; ++ch) {
      if ((bits[ch][sb] >= 2) && (bits[ch][sb] < 16)) {
        bits[ch][sb]++;
        bitcount++;
      } else if ((bitneed[ch][sb] == bitslice + 1) && ((int)bitpool > bitcount + 1)) {
        bits[ch][sb] = 2;
        bitcount += 2;
      }
    }
  }
  for (int sb = 0; sb < 8 && bitcount < (int)bitpool; ++sb) {
    for (int ch = 0; ch < 2 && bitcount < (int)bitpool; ++ch) {
      if (bits[ch][sb] < 16) {
        bits[ch][sb]++;
        bitcount++;
      }
    }
  }
}

/* Encodes 128 interleaved stereo Int16 PCM frames into one valid A2DP SBC frame. */
static inline size_t firefly_sbc_encode_frame(FireflySbcEncoder *enc,
                                              const int16_t pcm[FIREFLY_SBC_PCM_FRAMES * 2],
                                              uint8_t *out, size_t out_cap) {
  const size_t flen = firefly_sbc_frame_len(enc->bitpool);
  if (!enc->inited || !pcm || !out || out_cap < flen) return 0;

  /* 1. Polyphase analysis filterbank: 16 blocks x 2 channels x 8 subbands */
  float sb_sample[FIREFLY_SBC_BLOCKS][FIREFLY_SBC_CHANNELS][FIREFLY_SBC_SUBBANDS];
  for (int blk = 0; blk < FIREFLY_SBC_BLOCKS; ++blk) {
    for (int ch = 0; ch < FIREFLY_SBC_CHANNELS; ++ch) {
      float *x = enc->x[ch];
      for (int i = 79; i >= 8; --i) x[i] = x[i - 8];
      for (int i = 0; i < 8; ++i) {
        x[7 - i] = (float)pcm[(blk * 8 + i) * 2 + ch];
      }
      float y[16];
      for (int i = 0; i < 16; ++i) {
        float acc = 0.0f;
        for (int k = 0; k < 5; ++k) {
          acc += x[i + 16 * k] * enc->proto[i + 16 * k];
        }
        y[i] = acc;
      }
      for (int sb = 0; sb < FIREFLY_SBC_SUBBANDS; ++sb) {
        float acc = 0.0f;
        for (int i = 0; i < 16; ++i) acc += enc->cos_tab[sb][i] * y[i];
        sb_sample[blk][ch][sb] = acc;
      }
    }
  }

  /* 2. Scale factors (4 bits each, 0..15) */
  uint8_t sf[2][8];
  for (int ch = 0; ch < 2; ++ch) {
    for (int sb = 0; sb < 8; ++sb) {
      float m = 0.0f;
      for (int blk = 0; blk < FIREFLY_SBC_BLOCKS; ++blk) {
        float a = fabsf(sb_sample[blk][ch][sb]);
        if (a > m) m = a;
      }
      uint8_t s = 0;
      while (s < 15u && (float)(1u << (s + 1u)) <= m) s++;
      sf[ch][sb] = s;
    }
  }

  /* 3. Frame header + packed scale factors + A2DP CRC-8 */
  out[0] = 0x9cu;
  out[1] = firefly_sbc_hdr1(enc->freq_idx);
  out[2] = enc->bitpool;
  for (int ch = 0; ch < 2; ++ch) {
    for (int sb = 0; sb < 8; sb += 2) {
      out[4 + ch * 4 + (sb >> 1)] = (uint8_t)((sf[ch][sb] << 4) | (sf[ch][sb + 1] & 0x0fu));
    }
  }
  uint8_t crc_buf[10];
  crc_buf[0] = out[1];
  crc_buf[1] = out[2];
  memcpy(crc_buf + 2, out + 4, 8);
  out[3] = firefly_sbc_crc8(crc_buf, sizeof(crc_buf));

  /* 4. Bit allocation + MSB-first sample quantization */
  uint8_t bits[2][8];
  firefly_sbc_calc_bits_stereo(enc->freq_idx, enc->bitpool, sf, bits);

  memset(out + 12, 0, flen - 12);
  uint32_t bit_pos = 0;
  uint8_t *payload = out + 12;
  for (int blk = 0; blk < FIREFLY_SBC_BLOCKS; ++blk) {
    for (int ch = 0; ch < 2; ++ch) {
      for (int sb = 0; sb < 8; ++sb) {
        uint8_t nb = bits[ch][sb];
        if (nb == 0) continue;
        uint32_t levels = (1u << nb) - 1u;
        float scale = (float)(1u << (sf[ch][sb] + 1u));
        float norm = sb_sample[blk][ch][sb] / scale;
        if (norm > 1.0f) norm = 1.0f;
        if (norm < -1.0f) norm = -1.0f;
        int32_t q = (int32_t)floorf(((norm + 1.0f) * (float)levels) * 0.5f);
        if (q < 0) q = 0;
        if ((uint32_t)q >= levels) q = (int32_t)(levels - 1u);
        for (int b = (int)nb - 1; b >= 0; --b) {
          if (((uint32_t)q >> b) & 1u) {
            payload[bit_pos >> 3] |= (uint8_t)(1u << (7u - (bit_pos & 7u)));
          }
          bit_pos++;
        }
      }
    }
  }
  return flen;
}

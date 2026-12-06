#include <stdint.h>
#include <string.h>
#include "codec_api.h"
#include "codec_app_def.h"
#include "codec_def.h"

extern "C" int openh264_decode_annexb_nv12(const uint8_t *bs, size_t bs_len,
                                           uint32_t exp_w, uint32_t exp_h, uint8_t *out_nv12) {
  ISVCDecoder *dec = nullptr;
  if (WelsCreateDecoder(&dec) != 0 || !dec) return -1;
  SDecodingParam prm;
  memset(&prm, 0, sizeof(prm));
  prm.sVideoProperty.size = sizeof(prm.sVideoProperty);
  prm.sVideoProperty.eVideoBsType = VIDEO_BITSTREAM_AVC;
  prm.eEcActiveIdc = ERROR_CON_DISABLE;
  if (dec->Initialize(&prm) != cmResultSuccess) {
    WelsDestroyDecoder(dec);
    return -2;
  }
  uint8_t *dst[3] = { nullptr, nullptr, nullptr };
  SBufferInfo binfo;
  memset(&binfo, 0, sizeof(binfo));
  DECODING_STATE st = dec->DecodeFrameNoDelay(bs, (int)bs_len, dst, &binfo);
  if (binfo.iBufferStatus != 1) {
    memset(&binfo, 0, sizeof(binfo));
    st = dec->FlushFrame(dst, &binfo);
  }
  (void)st;
  int rc = -3;
  if (binfo.iBufferStatus == 1 && dst[0] && dst[1] && dst[2]) {
    uint32_t w = (uint32_t)binfo.UsrData.sSystemBuffer.iWidth;
    uint32_t h = (uint32_t)binfo.UsrData.sSystemBuffer.iHeight;
    int stY  = binfo.UsrData.sSystemBuffer.iStride[0];
    int stUV = binfo.UsrData.sSystemBuffer.iStride[1];
    if (w == exp_w && h == exp_h) {
      for (uint32_t y = 0; y < h; ++y) {
        memcpy(out_nv12 + (size_t)y * w, dst[0] + (size_t)y * stY, w);
      }
      uint8_t *uvDst = out_nv12 + (size_t)w * h;
      for (uint32_t cy = 0; cy < h / 2u; ++cy) {
        const uint8_t *uRow = dst[1] + (size_t)cy * stUV;
        const uint8_t *vRow = dst[2] + (size_t)cy * stUV;
        for (uint32_t cx = 0; cx < w / 2u; ++cx) {
          uvDst[cy * w + cx * 2u + 0u] = uRow[cx];
          uvDst[cy * w + cx * 2u + 1u] = vRow[cx];
        }
      }
      rc = 0;
    }
  }
  dec->Uninitialize();
  WelsDestroyDecoder(dec);
  return rc;
}

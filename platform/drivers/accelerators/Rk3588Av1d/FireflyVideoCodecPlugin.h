// SPDX-License-Identifier: BSD-2-Clause-Patent
// FireflyVideoCodecPlugin.h: System-Wide macOS Sequoia (arm64e PAC) Hardware VideoToolbox
//                            & AVFoundation Codec Bundle API for RK3588S (VEPU580 / VDPU381 / VPU981)
#pragma once
#include <CoreFoundation/CoreFoundation.h>
#include <MacTypes.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct FireflyVTCodecStats {
  uint32_t initialized;
  uint32_t inProcessDecoders;
  uint32_t encSessions;
  uint32_t encFrames;
  uint32_t decSessions;
  uint32_t decFrames8Bit;
  uint32_t decFrames10Bit;
  uint32_t interposedCompCreates;
  uint32_t interposedDecompCreates;
} FireflyVTCodecStats;

__attribute__((visibility("default"))) OSStatus FireflyVideoToolboxEnsureRegistered(void);
__attribute__((visibility("default"))) void     FireflyVideoToolboxGetStats(FireflyVTCodecStats *outStats);
__attribute__((visibility("default"))) void     FireflyVideoToolboxResetStats(void);
__attribute__((visibility("default"))) OSStatus FireflyVideoCodecBundleRegister(void);

#ifdef __cplusplus
}
#endif

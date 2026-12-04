// SPDX-License-Identifier: BSD-2-Clause-Patent
// firefly-audio-bench: End-to-end macOS Sequoia CoreAudio HAL + RK3588S I2S0 hardware FIFO benchmark

#include <CoreAudio/CoreAudio.h>
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <mach/mach.h>
#include <mach/task_special_ports.h>
#include <math.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <unistd.h>
#include "Evb10AudioAbi.h"

static atomic_uint gOutCallbacks = 0;
static atomic_uint gOutFramesGenerated = 0;
static atomic_uint gInFramesCaptured = 0;
static double gPhaseL = 0.0, gPhaseR = 0.0;

static void ensureSystemBootstrap(char **argv) {
  if (getenv("FIREFLY_BS_REEXEC")) return;
  const bool xpcBlocked = (getenv("XPC_NULL_BOOTSTRAP") != NULL) ||
                          (getenv("XPC_SERVICES_UNAVAILABLE") != NULL);
  mach_port_t curBs = MACH_PORT_NULL;
  (void)task_get_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, &curBs);
  if (!xpcBlocked && curBs != MACH_PORT_NULL) return;

  if (geteuid() == 0) {
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
    size_t len = 0;
    if (sysctl(mib, 3, NULL, &len, NULL, 0) == 0 && len > 0) {
      struct kinfo_proc *procs = (struct kinfo_proc *)malloc(len);
      if (procs) {
        if (sysctl(mib, 3, procs, &len, NULL, 0) == 0) {
          const size_t count = len / sizeof(struct kinfo_proc);
          pid_t donor = 0;
          for (size_t i = 0; i < count; ++i) {
            const char *nm = procs[i].kp_proc.p_comm;
            if (strcmp(nm, "Finder") == 0) { donor = procs[i].kp_proc.p_pid; break; }
            if (strcmp(nm, "loginwindow") == 0) donor = procs[i].kp_proc.p_pid;
            else if (!donor && strcmp(nm, "coreaudiod") == 0) donor = procs[i].kp_proc.p_pid;
          }
          if (donor > 0) {
            mach_port_t donorTask = MACH_PORT_NULL, donorBs = MACH_PORT_NULL;
            if (task_for_pid(mach_task_self(), donor, &donorTask) == KERN_SUCCESS &&
                task_get_special_port(donorTask, TASK_BOOTSTRAP_PORT, &donorBs) == KERN_SUCCESS &&
                donorBs != MACH_PORT_NULL) {
              (void)task_set_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, donorBs);
            }
          }
        }
        free(procs);
      }
    }
  }
  unsetenv("XPC_NULL_BOOTSTRAP");
  unsetenv("XPC_SERVICES_UNAVAILABLE");
  setenv("FIREFLY_BS_REEXEC", "1", 1);
  execv(argv[0], argv);
}

static OSStatus benchIOProc(AudioObjectID inDevice,
                            const AudioTimeStamp *inNow,
                            const AudioBufferList *inInputData,
                            const AudioTimeStamp *inInputTime,
                            AudioBufferList *outOutputData,
                            const AudioTimeStamp *inOutputTime,
                            void *inClientData) {
  (void)inDevice; (void)inNow; (void)inInputTime; (void)inOutputTime; (void)inClientData;
  if (inInputData && inInputData->mNumberBuffers >= 1) {
    const AudioBuffer *ib = &inInputData->mBuffers[0];
    if (ib->mData && ib->mNumberChannels >= 1) {
      UInt32 frames = ib->mDataByteSize / (sizeof(Float32) * ib->mNumberChannels);
      atomic_fetch_add(&gInFramesCaptured, frames);
    }
  }
  if (outOutputData && outOutputData->mNumberBuffers >= 1) {
    AudioBuffer *ob = &outOutputData->mBuffers[0];
    Float32 *dst = (Float32 *)ob->mData;
    const UInt32 ch = ob->mNumberChannels;
    if (dst && ch >= 2) {
      const UInt32 frames = ob->mDataByteSize / (sizeof(Float32) * ch);
      const double stepL = 2.0 * M_PI * 440.0 / 48000.0;
      const double stepR = 2.0 * M_PI * 659.255 / 48000.0;
      for (UInt32 i = 0; i < frames; ++i) {
        dst[i * ch + 0] = (Float32)(0.5 * sin(gPhaseL));
        dst[i * ch + 1] = (Float32)(0.5 * sin(gPhaseR));
        gPhaseL += stepL;
        gPhaseR += stepR;
      }
      atomic_fetch_add(&gOutCallbacks, 1);
      atomic_fetch_add(&gOutFramesGenerated, frames);
    }
  }
  return noErr;
}

static void cfStrToBuf(CFStringRef s, char *buf, size_t cap) {
  buf[0] = 0;
  if (s) CFStringGetCString(s, buf, (CFIndex)cap, kCFStringEncodingUTF8);
}

int main(int argc, char **argv) {
  (void)argc;
  setvbuf(stdout, NULL, _IONBF, 0);
  setvbuf(stderr, NULL, _IONBF, 0);
  ensureSystemBootstrap(argv);

  printf("=== Firefly RK3588S macOS Sequoia CoreAudio & I2S0 Hardware Benchmark ===\n");

  io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(EVB10_AUDIO_CLASS));
  if (!svc) {
    fprintf(stderr, "FAIL: IOKit service %s not registered\n", EVB10_AUDIO_CLASS);
    return 2;
  }
  io_connect_t conn = 0;
  kern_return_t kr = IOServiceOpen(svc, mach_task_self(), 0, &conn);
  IOObjectRelease(svc);
  if (kr != KERN_SUCCESS) {
    fprintf(stderr, "FAIL: IOServiceOpen(%s) returned 0x%x\n", EVB10_AUDIO_CLASS, kr);
    return 3;
  }
  mach_vm_address_t ctlAddr = 0;
  mach_vm_size_t ctlSize = 0;
  kr = IOConnectMapMemory64(conn, Evb10AudioMemoryControl, mach_task_self(), &ctlAddr, &ctlSize, kIOMapAnywhere);
  if (kr != KERN_SUCCESS || !ctlAddr) {
    fprintf(stderr, "FAIL: IOConnectMapMemory64(Control) returned 0x%x\n", kr);
    IOServiceClose(conn);
    return 4;
  }
  const Evb10AudioControl *ctl = (const Evb10AudioControl *)(uintptr_t)ctlAddr;
  const Evb10AudioDiag *diag = (const Evb10AudioDiag *)((const uint8_t *)ctl + EVB10_AUDIO_DIAG_OFFSET);
  printf("IOKIT_AUDIO_SERVICE_OK magic=0x%08x rate=%u ring=%u hal_loads=%u host_clock=%u\n",
         ctl->magic, ctl->rate, ctl->ring_frames, diag->loads, diag->host_clock);

  AudioObjectPropertyAddress devListAddr = {
    kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain
  };
  UInt32 dataSize = 0;
  OSStatus st = AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &devListAddr, 0, NULL, &dataSize);
  if (st != noErr || dataSize < sizeof(AudioDeviceID)) {
    fprintf(stderr, "FAIL: kAudioHardwarePropertyDevices status=%d size=%u\n", (int)st, (unsigned)dataSize);
    IOServiceClose(conn);
    return 5;
  }
  UInt32 devCount = dataSize / sizeof(AudioDeviceID);
  AudioDeviceID devs[32] = {};
  if (devCount > 32) devCount = 32;
  dataSize = devCount * sizeof(AudioDeviceID);
  st = AudioObjectGetPropertyData(kAudioObjectSystemObject, &devListAddr, 0, NULL, &dataSize, devs);
  if (st != noErr) {
    fprintf(stderr, "FAIL: AudioObjectGetPropertyData(Devices) status=%d\n", (int)st);
    IOServiceClose(conn);
    return 6;
  }

  AudioDeviceID fireflyDev = kAudioObjectUnknown;
  for (UInt32 i = 0; i < devCount; ++i) {
    CFStringRef nameRef = NULL, uidRef = NULL;
    UInt32 sz = sizeof(CFStringRef);
    AudioObjectPropertyAddress na = {kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    AudioObjectPropertyAddress ua = {kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    AudioObjectPropertyAddress ra = {kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    Float64 rate = 0.0;
    UInt32 rsz = sizeof(rate);
    (void)AudioObjectGetPropertyData(devs[i], &na, 0, NULL, &sz, &nameRef);
    sz = sizeof(CFStringRef);
    (void)AudioObjectGetPropertyData(devs[i], &ua, 0, NULL, &sz, &uidRef);
    (void)AudioObjectGetPropertyData(devs[i], &ra, 0, NULL, &rsz, &rate);
    char name[128], uid[128];
    cfStrToBuf(nameRef, name, sizeof name);
    cfStrToBuf(uidRef, uid, sizeof uid);
    if (nameRef) CFRelease(nameRef);
    if (uidRef) CFRelease(uidRef);
    printf("COREAUDIO_DEVICE[%u] id=%u name='%s' uid='%s' rate=%.0f\n",
           (unsigned)i, (unsigned)devs[i], name, uid, rate);
    if (strcmp(uid, "FireflyRK3588SAudio_UID") == 0) {
      fireflyDev = devs[i];
    }
  }

  if (fireflyDev == kAudioObjectUnknown) {
    fprintf(stderr, "FAIL: FireflyRK3588SAudio_UID not found among %u CoreAudio devices\n", (unsigned)devCount);
    IOServiceClose(conn);
    return 7;
  }

  const uint64_t outBefore = ctl->out_frames;
  const uint64_t inBefore  = ctl->in_frames;
  AudioDeviceIOProcID ioProcID = NULL;
  st = AudioDeviceCreateIOProcID(fireflyDev, benchIOProc, NULL, &ioProcID);
  if (st != noErr || !ioProcID) {
    fprintf(stderr, "FAIL: AudioDeviceCreateIOProcID status=%d\n", (int)st);
    IOServiceClose(conn);
    return 8;
  }
  for (unsigned cycle = 1; cycle <= 2; ++cycle) {
    st = AudioDeviceStart(fireflyDev, ioProcID);
    if (st != noErr) {
      fprintf(stderr, "FAIL: AudioDeviceStart(cycle=%u) status=%d\n", cycle, (int)st);
      AudioDeviceDestroyIOProcID(fireflyDev, ioProcID);
      IOServiceClose(conn);
      return 9;
    }
    usleep(650000);
    (void)AudioDeviceStop(fireflyDev, ioProcID);
    if (cycle == 1) usleep(150000);
  }
  (void)AudioDeviceDestroyIOProcID(fireflyDev, ioProcID);

  // Snapshot all shared-memory counters BEFORE IOServiceClose(conn) unmaps ctlAddr!
  const uint64_t outDelta = ctl->out_frames - outBefore;
  const uint64_t inDelta  = ctl->in_frames - inBefore;
  const uint32_t mixPeak  = diag->mix_peak;
  const uint32_t outPeak  = ctl->out_peak;
  const uint32_t inPeak   = ctl->in_peak;
  const uint32_t outLate  = ctl->out_late;
  const uint32_t inLate   = ctl->in_late;
  const unsigned cbs = atomic_load(&gOutCallbacks);
  const unsigned gen = atomic_load(&gOutFramesGenerated);
  const unsigned cap = atomic_load(&gInFramesCaptured);

  IOServiceClose(conn);

  printf("COREAUDIO_STREAM_OK callbacks=%u generated_frames=%u captured_frames=%u\n", cbs, gen, cap);
  printf("KERNEL_I2S0_FIFO_OK out_frames_delta=%llu in_frames_delta=%llu mix_peak=%u out_peak=%u in_peak=%u underruns=%u overruns=%u\n",
         (unsigned long long)outDelta, (unsigned long long)inDelta,
         mixPeak, outPeak, inPeak, outLate, inLate);

  if (cbs < 10 || gen < 32000 || outDelta < 40000 || outPeak < 4000) {
    fprintf(stderr, "FAIL: insufficient hardware frame throughput (cbs=%u gen=%u outDelta=%llu out_peak=%u)\n",
            cbs, gen, (unsigned long long)outDelta, outPeak);
    return 10;
  }

  printf("ALL_FIREFLY_COREAUDIO_CHECKS_PASSED\n");
  return 0;
}

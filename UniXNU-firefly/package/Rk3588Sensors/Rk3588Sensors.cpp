// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Sensors: Native RK3588S 7-channel TSADC thermal sensor, PWM11 cooling fan & HYM8563 I2C2 RTC driver

#include <IOKit/IOLib.h>
#include <kern/clock.h>
#include <machine/machine_routines.h>
#include <pexpert/pexpert.h>
#include <stdint.h>
#include <string.h>

extern "C" vm_offset_t ml_io_map(vm_offset_t phys_addr, vm_size_t size);
extern "C" kern_return_t kernel_thread_start(thread_continue_t continuation, void *parameter, thread_t *new_thread);
extern "C" void thread_set_thread_name(thread_t thread, const char *name);
extern "C" void thread_deallocate(thread_t thread);
extern "C" kern_return_t thread_terminate(thread_t thread);
extern "C" thread_t current_thread(void);

namespace {

constexpr uint64_t kCruPhys    = 0xfd7c0000ULL;
constexpr uint64_t kBusIocPhys = 0xfd5f8000ULL;
constexpr uint64_t kTsadcPhys  = 0xfec00000ULL;
constexpr uint64_t kPwm11Phys  = 0xfebe0030ULL; // PWM2 bank (0xfebe0000) ch 3 = PWM11
constexpr uint64_t kI2c2Phys   = 0xfeaa0000ULL; // HYM8563 RTC @ 0x51

// CRU TSADC: CLKSEL_CON(41) (0x3a4), CLKGATE_CON(12) (0x830), SOFTRST_CON(12) (0xa30)
constexpr uint32_t kCruSel41  = 0x300 + 41 * 4;
constexpr uint32_t kCruGate12 = 0x800 + 12 * 4;
constexpr uint32_t kCruRst12  = 0xa00 + 12 * 4;

// CRU PWM2 (PWM8..11): CLKSEL_CON(59) (0x3ec), CLKGATE_CON(15) (0x83c) bits 6..7, SOFTRST_CON(15) (0xa3c) bits 6..7
constexpr uint32_t kCruSel59  = 0x300 + 59 * 4;
constexpr uint32_t kCruGate15 = 0x800 + 15 * 4;
constexpr uint32_t kCruRst15  = 0xa00 + 15 * 4;

// TSADC registers
constexpr uint32_t kTsAutoCon = 0x04, kTsAutoSrcCon = 0x0c;
constexpr uint32_t kTsData0 = 0x2c, kTsHtDebounce = 0x14c, kTsShutDebounce = 0x150;
constexpr uint32_t kTsAutoPeriod = 0x154, kTsAutoPeriodHt = 0x158;

volatile uint32_t *gCru = nullptr, *gIoc = nullptr, *gTsadc = nullptr;
volatile uint32_t *gPwm11 = nullptr, *gI2c2 = nullptr;

inline void dsb() { __asm__ volatile("dsb sy" ::: "memory"); }
inline uint32_t rd(volatile uint32_t *b, uint32_t off) { return b[off / 4]; }
inline void wr(volatile uint32_t *b, uint32_t off, uint32_t v) {
  b[off / 4] = v;
  dsb();
}

struct TempPoint { unsigned code; int milli; };
constexpr TempPoint kTempTable[] = {
  {215, -40000}, {285, 25000}, {350, 85000}, {395, 125000}
};

volatile int gTempMilli[7] = {};
volatile int gTempMaxMilli = 0;
volatile uint32_t gFanDuty = 0;  // 0..255
volatile bool gTsadcReady = false;
volatile bool gPwmReady = false;
volatile bool gRtcValid = false;
char gRtcIso[32] = "unavailable";
IOLock *gSensorLock = nullptr;

bool initTsadc() {
  const uint32_t gate = rd(gCru, kCruGate12), rst = rd(gCru, kCruRst12);
  if (gate & 3u) {
    wr(gCru, kCruSel41, (0x1ffu << 16) | (1u << 8) | 11u); // 24 MHz / 12 = 2 MHz
    wr(gCru, kCruGate12, 3u << 16);
    IODelay(20);
  }
  if (rst & 3u) {
    wr(gCru, kCruRst12, 3u << 16);
    IODelay(20);
  }
  gTsadc = reinterpret_cast<volatile uint32_t *>(ml_io_map(kTsadcPhys, 0x400));
  if (!gTsadc) return false;
  if (!(rd(gTsadc, kTsAutoCon) & 1u)) {
    wr(gTsadc, kTsAutoPeriod, 250);
    wr(gTsadc, kTsAutoPeriodHt, 250);
    wr(gTsadc, kTsHtDebounce, 4);
    wr(gTsadc, kTsShutDebounce, 4);
    wr(gTsadc, kTsAutoCon, 1u << 24);
  }
  wr(gTsadc, kTsAutoSrcCon, (0x7fu << 16) | 0x7fu);
  wr(gTsadc, kTsAutoCon, (1u << 16) | 1u);
  IOSleep(25);
  gTsadcReady = true;
  return true;
}

bool readChannelMilli(unsigned ch, int *outMilli) {
  if (!gTsadcReady || ch >= 7) return false;
  const unsigned code = rd(gTsadc, kTsData0 + ch * 4) & 0x1ffu;
  if (code <= kTempTable[0].code || code >= 455) return false;
  unsigned i = 0;
  while (i + 2 < 4 && code >= kTempTable[i + 1].code) ++i;
  const TempPoint &a = kTempTable[i], &b = kTempTable[i + 1];
  *outMilli = a.milli + int((int64_t(int(code) - int(a.code)) * (b.milli - a.milli)) / int(b.code - a.code));
  return true;
}

void sampleTemperatures() {
  int hottest = -100000;
  for (unsigned c = 0; c < 7; ++c) {
    int m = 0;
    if (readChannelMilli(c, &m)) {
      gTempMilli[c] = m;
      if (c != 6 && m > hottest) hottest = m;
    }
  }
  if (hottest > -100000) gTempMaxMilli = hottest;
}

bool initPwm11Fan() {
  // Ungate PCLK_PWM2 (bit 6) & CLK_PWM2 (bit 7), select 24 MHz osc (CLKSEL_CON(59) [15:14] = 2)
  wr(gCru, kCruGate15, (3u << (6 + 16)));
  wr(gCru, kCruRst15,  (3u << (6 + 16)));
  wr(gCru, kCruSel59,  (3u << (14 + 16)) | (2u << 14));
  IODelay(20);
  // Route GPIO3_PD5 to PWM11_M3 (func 11 = 0xb) in BUS_IOC GPIO3D_H (0x7c, nibble 1)
  const uint32_t before = rd(gIoc, 0x7c);
  if ((before & 0x00f0u) != 0x00b0u) {
    wr(gIoc, 0x7c, (0x00f0u << 16) | 0x00b0u);
  }
  gPwm11 = reinterpret_cast<volatile uint32_t *>(ml_io_map(kPwm11Phys, 0x40));
  if (!gPwm11) return false;
  gPwmReady = true;
  return true;
}

void setFanDuty(uint32_t duty255) {
  if (!gPwmReady || !gPwm11) return;
  if (duty255 > 255) duty255 = 255;
  if (duty255 == gFanDuty && (rd(gPwm11, 0x0c) & 1u)) return;
  // 24 MHz * 50,000 ns = 1200 ticks (20 kHz ultrasonic PWM)
  const uint32_t period = 1200;
  const uint32_t dutyTicks = (duty255 * period) / 255;
  const uint32_t oldCtrl = rd(gPwm11, 0x0c);
  const uint32_t polarityBits = (oldCtrl & 1u) ? (oldCtrl & 0x18u) : 0x08u; // preserve firmware polarity or active-high
  wr(gPwm11, 0x0c, oldCtrl & ~1u);
  wr(gPwm11, 0x04, period);
  wr(gPwm11, 0x08, dutyTicks);
  wr(gPwm11, 0x0c, polarityBits | 0x03u); // continuous + enable
  gFanDuty = duty255;
}

uint32_t targetFanDutyForTemp(int maxMilli) {
  // Smooth quiet curve matching rk3588s-roc-pc.dts cooling-levels <60 100 140 160 185 220 255>
  if (maxMilli < 45000) return 60;
  if (maxMilli < 52000) return 100;
  if (maxMilli < 58000) return 140;
  if (maxMilli < 64000) return 165;
  if (maxMilli < 70000) return 195;
  if (maxMilli < 76000) return 225;
  return 255;
}

// Polled read of HYM8563 RTC @ 0x51 on I2C2 (0xfeaa0000)
uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000;
}

bool initI2c2() {
  // PCLK_I2C2 = gate10 bit 9, CLK_I2C2 = gate11 bit 1
  if ((rd(gCru, 0x828) >> 9) & 1u) wr(gCru, 0x828, 1u << (9 + 16));
  if ((rd(gCru, 0x82c) >> 1) & 1u) wr(gCru, 0x82c, 1u << (1 + 16));
  if ((rd(gCru, 0xa28) >> 9) & 1u) wr(gCru, 0xa28, 1u << (9 + 16));
  if ((rd(gCru, 0xa2c) >> 1) & 1u) wr(gCru, 0xa2c, 1u << (1 + 16));
  IODelay(10);
  gI2c2 = reinterpret_cast<volatile uint32_t *>(ml_io_map(kI2c2Phys, 0x1000));
  return gI2c2 != nullptr;
}

int i2c2Wait(uint32_t bit, uint32_t nak = 0) {
  const uint64_t dl = nowUs() + 30000;
  for (;;) {
    const uint32_t ipd = rd(gI2c2, 0x1c);
    if (nak && (ipd & nak)) { wr(gI2c2, 0x1c, nak); return -1; }
    if (ipd & bit) { wr(gI2c2, 0x1c, bit); return 0; }
    if (nowUs() >= dl) return -2;
    IODelay(5);
  }
}

unsigned decodeBcd(uint8_t v) { return (v & 0x0fu) + ((v >> 4) * 10u); }

bool readHym8563() {
  if (!gI2c2) return false;
  // Set ~100 kHz safe divider on 200 MHz / 100 MHz I2C2 clock
  wr(gI2c2, 0x18, 0);
  wr(gI2c2, 0x1c, 0x7fu);
  wr(gI2c2, 0x00, 0);
  wr(gI2c2, 0x04, (124u << 16) | 124u);
  const uint32_t cfg = (1u << 12) | (2u << 8) | (1u << 6);

  // Start TRX from chip 0x51 register 0x02 (7 bytes: sec..year)
  wr(gI2c2, 0x1c, 0x7fu);
  wr(gI2c2, 0x18, 1u << 4);
  wr(gI2c2, 0x00, 1u | (1u << 1) | (1u << 3) | cfg);
  if (i2c2Wait(1u << 4)) { wr(gI2c2, 0x00, 0); return false; }
  wr(gI2c2, 0x00, rd(gI2c2, 0x00) & ~(1u << 3));

  wr(gI2c2, 0x08, (1u << 24) | (0x51u << 1) | 1u);
  wr(gI2c2, 0x0c, (1u << 24) | 0x02u);
  wr(gI2c2, 0x00, (rd(gI2c2, 0x00) & ~(3u << 1)) | (1u << 1) | (1u << 5));
  wr(gI2c2, 0x1c, 0x7fu);
  wr(gI2c2, 0x18, (1u << 3) | (1u << 6));
  wr(gI2c2, 0x14, 7u);
  const int r = i2c2Wait(1u << 3, 1u << 6);
  uint32_t w0 = rd(gI2c2, 0x200), w1 = rd(gI2c2, 0x204);
  // Stop bit
  wr(gI2c2, 0x1c, 0x7fu);
  wr(gI2c2, 0x18, 1u << 5);
  wr(gI2c2, 0x00, (rd(gI2c2, 0x00) & ~(1u << 3)) | (1u << 4));
  (void)i2c2Wait(1u << 5);
  wr(gI2c2, 0x00, 0);
  if (r != 0) return false;

  uint8_t b[7];
  b[0] = w0 & 0xff; b[1] = (w0 >> 8) & 0xff; b[2] = (w0 >> 16) & 0xff; b[3] = (w0 >> 24) & 0xff;
  b[4] = w1 & 0xff; b[5] = (w1 >> 8) & 0xff; b[6] = (w1 >> 16) & 0xff;

  const bool vlLow = (b[0] & 0x80u) != 0;
  const unsigned sec  = decodeBcd(b[0] & 0x7fu);
  const unsigned min  = decodeBcd(b[1] & 0x7fu);
  const unsigned hour = decodeBcd(b[2] & 0x3fu);
  const unsigned day  = decodeBcd(b[3] & 0x3fu);
  const unsigned mon  = decodeBcd(b[5] & 0x1fu);
  const unsigned year = ((b[5] & 0x80u) ? 1900u : 2000u) + decodeBcd(b[6]);
  if (mon < 1 || mon > 12 || day < 1 || day > 31 || hour > 23 || min > 59 || sec > 59) return false;

  static bool gCalendarSeeded = false;
  if (gSensorLock) IOLockLock(gSensorLock);
  snprintf(gRtcIso, sizeof gRtcIso, "%04u-%02u-%02uT%02u:%02u:%02uZ%s",
           year, mon, day, hour, min, sec, vlLow ? "(VL)" : "");
  gRtcValid = true;
  if (gSensorLock) IOLockUnlock(gSensorLock);

  if (!vlLow && year >= 2024 && !gCalendarSeeded) {
    int64_t y = static_cast<int64_t>(year) - (mon <= 2 ? 1 : 0);
    const int64_t era = (y >= 0 ? y : y - 399) / 400;
    const unsigned yoe = static_cast<unsigned>(y - era * 400);
    const unsigned doy = (153u * (mon + (mon > 2 ? -3u : 9u)) + 2u) / 5u + day - 1u;
    const unsigned doe = yoe * 365u + yoe / 4u - yoe / 100u + doy;
    const int64_t days = era * 146097LL + static_cast<int64_t>(doe) - 719468LL;
    const int64_t epochSec = days * 86400LL + static_cast<int64_t>(hour) * 3600LL +
                             static_cast<int64_t>(min) * 60LL + static_cast<int64_t>(sec);
    clock_sec_t curSec = 0;
    clock_usec_t curUsec = 0;
    clock_get_calendar_microtime(&curSec, &curUsec);
    if (curSec < 1700000000 && epochSec >= 1700000000LL) {
      clock_set_calendar_microtime(static_cast<clock_sec_t>(epochSec), 0);
      printf("rk3588-sensors: seeded XNU calendar clock from HYM8563 RTC -> %s (epoch=%lld)\n",
             gRtcIso, static_cast<long long>(epochSec));
    }
    gCalendarSeeded = true;
  }
  return true;
}

void sensorsWorkerMain(void *, wait_result_t) {
  gCru = reinterpret_cast<volatile uint32_t *>(ml_io_map(kCruPhys, 0x1000));
  gIoc = reinterpret_cast<volatile uint32_t *>(ml_io_map(kBusIocPhys, 0x1000));
  if (!gCru || !gIoc) {
    thread_terminate(current_thread());
    return;
  }
  const bool tsOk  = initTsadc();
  const bool pwmOk = initPwm11Fan();
  const bool i2cOk = initI2c2();
  if (tsOk) sampleTemperatures();
  if (pwmOk) setFanDuty(targetFanDutyForTemp(gTempMaxMilli));
  if (i2cOk) (void)readHym8563();

  printf("rk3588-sensors: TSADC=%s (soc=%d.%dC big0=%d.%dC big1=%d.%dC lit=%d.%dC gpu=%d.%dC) PWM11_fan=%u/255 HYM8563_RTC=%s\n",
         tsOk ? "OK" : "FAIL",
         gTempMilli[0] / 1000, (gTempMilli[0] % 1000) / 100,
         gTempMilli[1] / 1000, (gTempMilli[1] % 1000) / 100,
         gTempMilli[2] / 1000, (gTempMilli[2] % 1000) / 100,
         gTempMilli[3] / 1000, (gTempMilli[3] % 1000) / 100,
         gTempMilli[5] / 1000, (gTempMilli[5] % 1000) / 100,
         gFanDuty, gRtcIso);

  for (;;) {
    IOSleep(5000);
    if (tsOk) sampleTemperatures();
    if (pwmOk) setFanDuty(targetFanDutyForTemp(gTempMaxMilli));
    if (i2cOk) (void)readHym8563();
  }
}

}  // namespace

extern "C" size_t firefly_sensors_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  char rtcCopy[32] = {};
  if (gSensorLock) IOLockLock(gSensorLock);
  strlcpy(rtcCopy, gRtcIso, sizeof rtcCopy);
  if (gSensorLock) IOLockUnlock(gSensorLock);
  int n = snprintf(
      buf, cap,
      "tsadc_ready=%d soc_mc=%d cpu_big0_mc=%d cpu_big1_mc=%d cpu_little_mc=%d center_mc=%d gpu_mc=%d npu_mc=%d max_mc=%d fan_pwm=%u/255 rtc=%s",
      gTsadcReady ? 1 : 0,
      gTempMilli[0], gTempMilli[1], gTempMilli[2], gTempMilli[3],
      gTempMilli[4], gTempMilli[5], gTempMilli[6], gTempMaxMilli,
      gFanDuty, rtcCopy);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

extern "C" void firefly_sensors_start(void) {
  static bool started = false;
  if (started) return;
  started = true;
  gSensorLock = IOLockAlloc();
  thread_t t = nullptr;
  if (kernel_thread_start(sensorsWorkerMain, nullptr, &t) == KERN_SUCCESS) {
    thread_set_thread_name(t, "rk3588-sensors");
    thread_deallocate(t);
  }
}

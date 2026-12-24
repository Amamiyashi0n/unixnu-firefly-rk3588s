// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Sensors: Native RK3588S 7-ch TSADC, PWM11 fan, HYM8563 RTC, RK8602 NPU rail, 8-ch SARADCv2 & Status LEDs

#include <IOKit/IOLib.h>
#include <IOKit/IOLocks.h>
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
constexpr uint64_t kSaradcPhys = 0xfec10000ULL;
constexpr uint64_t kOtpPhys     = 0xfecc0000ULL; // Non-secure OTPC (chip code, rev & 6-domain leakage)
constexpr uint64_t kPmu1GrfPhys = 0xfd58a000ULL; // PMU1GRF OS_REG2..4 DRAM topology
constexpr uint64_t kGpio1Phys  = 0xfec20000ULL; // GPIO1_PD5 (:power LED, pin 29)
constexpr uint64_t kGpio3Phys  = 0xfec40000ULL; // GPIO3_PC0 (:user LED, pin 16)
constexpr uint64_t kPwm11Phys  = 0xfebe0030ULL; // PWM2 bank (0xfebe0000) ch 3 = PWM11
constexpr uint64_t kI2c2Phys   = 0xfeaa0000ULL; // HYM8563 RTC @ 0x51 + RK8602 vdd_npu_s0 @ 0x42

// CRU TSADC: CLKSEL_CON(41) (0x3a4), CLKGATE_CON(12) (0x830), SOFTRST_CON(12) (0xa30)
constexpr uint32_t kCruSel40  = 0x300 + 40 * 4; // SARADC divider
constexpr uint32_t kCruSel41  = 0x300 + 41 * 4;
constexpr uint32_t kCruGate11 = 0x800 + 11 * 4; // bits 14..15 = PCLK_SARADC, CLK_SARADC
constexpr uint32_t kCruRst11  = 0xa00 + 11 * 4; // bit 14 = SRST_P_SARADC (reset 0xbe = 190)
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

// SARADCv2 registers (rockchip,rk3588-saradc @ 0xfec10000)
constexpr uint32_t kSarConvCon  = 0x000;
constexpr uint32_t kSarTPdSoc   = 0x004;
constexpr uint32_t kSarTDasSoc  = 0x00c;
constexpr uint32_t kSarEndIntEn = 0x104;
constexpr uint32_t kSarEndIntSt = 0x110;
constexpr uint32_t kSarDataBase = 0x120;

volatile uint32_t *gCru = nullptr, *gIoc = nullptr, *gTsadc = nullptr, *gSaradc = nullptr;
volatile uint32_t *gPwm11 = nullptr, *gI2c2 = nullptr;
volatile uint32_t *gGpio1 = nullptr, *gGpio3 = nullptr, *gOtp = nullptr;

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
volatile uint32_t gFanDuty = 0;      // 0..255
volatile int32_t gFanOverride = -1;  // -1 = Auto thermal curve, 0..255 = manual override (with >=75C safety guard)
volatile bool gTsadcReady = false;
volatile bool gSaradcReady = false;
volatile uint32_t gSaradcMv[8] = {};
volatile uint32_t gSaradcRaw[8] = {};
volatile bool gPwmReady = false;
volatile bool gRtcValid = false;
volatile uint32_t gNpuRailMv = 0;
volatile uint32_t gNpuRailEn = 0;
volatile uint32_t gNpuDieId = 0;
volatile uint32_t gLedHeartbeat = 0;
volatile bool gOtpReady = false;
volatile uint32_t gOtpChipCode = 0;
volatile char gOtpSpecChar = 'S';
volatile uint32_t gOtpCpuVer = 0;
volatile uint32_t gOtpLeakage[6] = {}; // b0, b1, lit, gpu, npu, log (mA)
volatile bool gDdrInfoReady = false;
const char *gDdrTypeStr = "unknown";
volatile uint32_t gDdrChMask = 0;
volatile uint32_t gDdrBusBits = 0;
char gRtcIso[32] = "unavailable";
IOLock *gSensorLock = nullptr;
IOLock *gI2c2Lock = nullptr;

uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000;
}

bool ensureCoreMapped() {
  if (!gCru) gCru = reinterpret_cast<volatile uint32_t *>(ml_io_map(kCruPhys, 0x4000));
  if (!gIoc) gIoc = reinterpret_cast<volatile uint32_t *>(ml_io_map(kBusIocPhys, 0x1000));
  return gCru != nullptr && gIoc != nullptr;
}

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

bool initSaradc() {
  // Ungate PCLK_SARADC (gate11 bit 14) & CLK_SARADC (gate11 bit 15); deassert SRST_P_SARADC (rst11 bit 14)
  if (rd(gCru, kCruGate11) & (3u << 14)) {
    wr(gCru, kCruSel40, (0xffu << 16) | 23u); // 24 MHz / 24 = 1 MHz
    wr(gCru, kCruGate11, 3u << (14 + 16));
    IODelay(20);
  }
  if (rd(gCru, kCruRst11) & (1u << 14)) {
    wr(gCru, kCruRst11, 1u << (14 + 16));
    IODelay(20);
  }
  gSaradc = reinterpret_cast<volatile uint32_t *>(ml_io_map(kSaradcPhys, 0x1000));
  if (!gSaradc) return false;
  wr(gSaradc, kSarTPdSoc, 0x20u);
  wr(gSaradc, kSarTDasSoc, 0x0cu);
  wr(gSaradc, kSarEndIntEn, 0x00010001u);
  gSaradcReady = true;
  return true;
}

void sampleSaradc() {
  if (!gSaradcReady || !gSaradc) return;
  for (unsigned ch = 0; ch < 8; ++ch) {
    wr(gSaradc, kSarEndIntSt, 1u);
    wr(gSaradc, kSarConvCon, 0xffff0000u | (1u << 5) | (1u << 4) | ch);
    const uint64_t dl = nowUs() + 2500;
    bool ok = false;
    while (nowUs() < dl) {
      if (rd(gSaradc, kSarEndIntSt) & 1u) {
        ok = true;
        break;
      }
      IODelay(2);
    }
    if (ok) {
      const uint32_t raw = rd(gSaradc, kSarDataBase + ch * 4) & 0xfffu;
      wr(gSaradc, kSarEndIntSt, 1u);
      gSaradcRaw[ch] = raw;
      gSaradcMv[ch] = (raw * 1800u) / 4096u;
    }
  }
  wr(gSaradc, kSarConvCon, 0xffff0000u);
}

bool initAndReadOtp() {
  // Ungate PCLK_OTPC_NS/CLK_OTPC_NS/ARB/AUTO_RD_G/PHY_G in CLKGATE_CON18 (0x0848 bits 9..13)
  wr(gCru, 0x0800u + 18u * 4u, 0x3e000000u);
  // Deassert SRST_P_OTPC_NS/SRST_OTPC_NS/SRST_OTPC_ARB in SOFTRST_CON18 (0x0a48 bits 9..11)
  wr(gCru, 0x0a00u + 18u * 4u, 0x0e000000u);
  IODelay(20);
  if (!gOtp) gOtp = reinterpret_cast<volatile uint32_t *>(ml_io_map(kOtpPhys, 0x1000));
  if (!gOtp) return false;

  uint8_t bytes[48] = {};
  for (unsigned w = 0; w < 12; ++w) {
    const uint32_t addr = 0x300u + w; // read_offset 0xc00 / 4 = 0x300
    wr(gOtp, 0x84u, 0x2u);
    wr(gOtp, 0x04u, (addr << 16) | (1u << 8));
    wr(gOtp, 0x08u, 1u);
    const uint64_t dl = nowUs() + 10000;
    bool ok = false;
    while (nowUs() < dl) {
      if (rd(gOtp, 0x84u) & 0x2u) {
        wr(gOtp, 0x84u, 0x2u);
        ok = true;
        break;
      }
      IODelay(2);
    }
    if (!ok) return false;
    const uint32_t val = rd(gOtp, 0x20u);
    bytes[w * 4 + 0] = static_cast<uint8_t>(val & 0xffu);
    bytes[w * 4 + 1] = static_cast<uint8_t>((val >> 8) & 0xffu);
    bytes[w * 4 + 2] = static_cast<uint8_t>((val >> 16) & 0xffu);
    bytes[w * 4 + 3] = static_cast<uint8_t>((val >> 24) & 0xffu);
  }
  gOtpChipCode = (static_cast<uint32_t>(bytes[2]) << 8) | static_cast<uint32_t>(bytes[3]);
  const uint32_t spec = bytes[6] & 0x1fu;
  gOtpSpecChar = (spec >= 1u && spec <= 26u) ? static_cast<char>('A' + spec - 1u) : '0';
  gOtpCpuVer = bytes[0x1c];
  gOtpLeakage[0] = bytes[0x17]; // cpub0
  gOtpLeakage[1] = bytes[0x18]; // cpub1
  gOtpLeakage[2] = bytes[0x19]; // cpul
  gOtpLeakage[3] = bytes[0x1b]; // gpu
  gOtpLeakage[4] = bytes[0x28]; // npu
  gOtpLeakage[5] = bytes[0x1a]; // log
  gOtpReady = (gOtpChipCode != 0);
  return gOtpReady;
}


bool initAndReadDdrInfo() {
  volatile uint32_t *pmuGrf = reinterpret_cast<volatile uint32_t *>(ml_io_map(kPmu1GrfPhys, 0x1000));
  if (!pmuGrf) return false;
  const uint32_t reg2 = rd(pmuGrf, 0x208u);
  const uint32_t reg3 = rd(pmuGrf, 0x20cu);
  const uint32_t reg4 = rd(pmuGrf, 0x210u);
  uint32_t dtype = (reg2 >> 13) & 0x7u;
  if (((reg3 >> 28) & 0xfu) >= 3u) {
    dtype |= ((reg3 >> 12) & 0x3u) << 3;
  }
  switch (dtype) {
    case 3u: gDdrTypeStr = "DDR3"; break;
    case 6u: gDdrTypeStr = "LPDDR3"; break;
    case 7u: gDdrTypeStr = "LPDDR4"; break;
    case 8u: gDdrTypeStr = "LPDDR4X"; break;
    case 9u: gDdrTypeStr = "LPDDR5"; break;
    default: gDdrTypeStr = "DRAM"; break;
  }
  const uint32_t chMask = ((reg2 >> 28) & 0x3u) | (((reg4 >> 28) & 0x3u) << 2);
  const uint32_t bwBytes[4] = {
    (((reg2 >> 2)  & 0x3u) == 0u) ? 4u : 2u,
    (((reg2 >> 18) & 0x3u) == 0u) ? 4u : 2u,
    (((reg4 >> 2)  & 0x3u) == 0u) ? 4u : 2u,
    (((reg4 >> 18) & 0x3u) == 0u) ? 4u : 2u,
  };
  uint32_t totalBits = 0u;
  for (unsigned c = 0; c < 4u; ++c) {
    if (chMask & (1u << c)) totalBits += bwBytes[c] * 8u;
  }
  gDdrChMask = chMask;
  gDdrBusBits = totalBits;
  gDdrInfoReady = (chMask != 0u);
  return gDdrInfoReady;
}

void initStatusLeds() {
  if (!gGpio1) gGpio1 = reinterpret_cast<volatile uint32_t *>(ml_io_map(kGpio1Phys, 0x100));
  if (!gGpio3) gGpio3 = reinterpret_cast<volatile uint32_t *>(ml_io_map(kGpio3Phys, 0x100));
  if (gGpio1) {
    // GPIO1_PD5 = pin 29 -> _H bit 13 (:power LED steady ON)
    wr(gGpio1, 0x0c, (1u << (13 + 16)) | (1u << 13));
    wr(gGpio1, 0x04, (1u << (13 + 16)) | (1u << 13));
  }
  if (gGpio3) {
    // GPIO3_PC0 = pin 16 -> _H bit 0 (:user LED heartbeat)
    gLedHeartbeat = 1u;
    wr(gGpio3, 0x0c, (1u << (0 + 16)) | 1u);
    wr(gGpio3, 0x04, (1u << (0 + 16)) | 1u);
  }
}

void toggleHeartbeatLed() {
  if (!gGpio3) return;
  gLedHeartbeat ^= 1u;
  wr(gGpio3, 0x04, (1u << (0 + 16)) | (gLedHeartbeat & 1u));
}

bool initPwm11Fan() {
  wr(gCru, kCruGate15, (3u << (6 + 16)));
  wr(gCru, kCruRst15,  (3u << (6 + 16)));
  wr(gCru, kCruSel59,  (3u << (14 + 16)) | (2u << 14));
  IODelay(20);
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
  const uint32_t period = 1200;
  const uint32_t dutyTicks = (duty255 * period) / 255;
  const uint32_t oldCtrl = rd(gPwm11, 0x0c);
  const uint32_t polarityBits = (oldCtrl & 1u) ? (oldCtrl & 0x18u) : 0x08u;
  wr(gPwm11, 0x0c, oldCtrl & ~1u);
  wr(gPwm11, 0x04, period);
  wr(gPwm11, 0x08, dutyTicks);
  wr(gPwm11, 0x0c, polarityBits | 0x03u);
  gFanDuty = duty255;
}

uint32_t targetFanDutyForTemp(int maxMilli) {
  if (maxMilli < 45000) return 60;
  if (maxMilli < 52000) return 100;
  if (maxMilli < 58000) return 140;
  if (maxMilli < 64000) return 165;
  if (maxMilli < 70000) return 195;
  if (maxMilli < 76000) return 225;
  return 255;
}

uint32_t effectiveFanDuty() {
  const uint32_t autoDuty = targetFanDutyForTemp(gTempMaxMilli);
  const int32_t ov = gFanOverride;
  if (ov < 0) return autoDuty;
  uint32_t manual = (ov > 255) ? 255u : static_cast<uint32_t>(ov);
  if (gTempMaxMilli >= 75000 && manual < autoDuty) return autoDuty;
  return manual;
}

bool ensureI2c2Locked() {
  if (!ensureCoreMapped()) return false;
  if ((rd(gCru, 0x828) >> 9) & 1u) wr(gCru, 0x828, 1u << (9 + 16));
  if ((rd(gCru, 0x82c) >> 1) & 1u) wr(gCru, 0x82c, 1u << (1 + 16));
  if ((rd(gCru, 0xa28) >> 9) & 1u) wr(gCru, 0xa28, 1u << (9 + 16));
  if ((rd(gCru, 0xa2c) >> 1) & 1u) wr(gCru, 0xa2c, 1u << (1 + 16));
  IODelay(10);
  if (!gI2c2) gI2c2 = reinterpret_cast<volatile uint32_t *>(ml_io_map(kI2c2Phys, 0x1000));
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

void i2c2StopLocked(uint32_t cfg) {
  wr(gI2c2, 0x1c, 0x7fu);
  wr(gI2c2, 0x18, 1u << 5);
  wr(gI2c2, 0x00, 1u | (1u << 4) | cfg);
  (void)i2c2Wait(1u << 5);
  wr(gI2c2, 0x00, 0);
}

bool i2c2ReadRegsLocked(uint8_t chip, uint8_t reg, uint8_t *out, unsigned count) {
  if (!gI2c2 || count == 0 || count > 8) return false;
  wr(gI2c2, 0x18, 0);
  wr(gI2c2, 0x1c, 0x7fu);
  wr(gI2c2, 0x00, 0);
  wr(gI2c2, 0x04, (124u << 16) | 124u);
  const uint32_t cfg = (1u << 12) | (2u << 8) | (1u << 6);

  wr(gI2c2, 0x1c, 0x7fu);
  wr(gI2c2, 0x18, 1u << 4);
  wr(gI2c2, 0x00, 1u | (1u << 1) | (1u << 3) | cfg);
  if (i2c2Wait(1u << 4)) { wr(gI2c2, 0x00, 0); return false; }
  wr(gI2c2, 0x00, rd(gI2c2, 0x00) & ~(1u << 3));

  wr(gI2c2, 0x08, (1u << 24) | (static_cast<uint32_t>(chip) << 1) | 1u);
  wr(gI2c2, 0x0c, (1u << 24) | static_cast<uint32_t>(reg));
  wr(gI2c2, 0x00, (rd(gI2c2, 0x00) & ~(3u << 1)) | (1u << 1) | (1u << 5));
  wr(gI2c2, 0x1c, 0x7fu);
  wr(gI2c2, 0x18, (1u << 3) | (1u << 6));
  wr(gI2c2, 0x14, count);
  const int r = i2c2Wait(1u << 3, 1u << 6);
  const uint32_t w0 = rd(gI2c2, 0x200), w1 = rd(gI2c2, 0x204);
  i2c2StopLocked(cfg);
  if (r != 0) return false;
  for (unsigned i = 0; i < count; ++i) {
    const uint32_t w = (i < 4) ? w0 : w1;
    out[i] = static_cast<uint8_t>((w >> ((i & 3u) * 8u)) & 0xffu);
  }
  return true;
}

bool i2c2WriteRegLocked(uint8_t chip, uint8_t reg, uint8_t val) {
  if (!gI2c2) return false;
  wr(gI2c2, 0x18, 0);
  wr(gI2c2, 0x1c, 0x7fu);
  wr(gI2c2, 0x00, 0);
  wr(gI2c2, 0x04, (124u << 16) | 124u);
  const uint32_t cfg = (1u << 12) | (2u << 8) | (1u << 6);

  const uint32_t txWord = (static_cast<uint32_t>(chip) << 1) |
                          (static_cast<uint32_t>(reg) << 8) |
                          (static_cast<uint32_t>(val) << 16);
  wr(gI2c2, 0x100, txWord);
  wr(gI2c2, 0x1c, 0x7fu);
  wr(gI2c2, 0x18, 1u << 4);
  wr(gI2c2, 0x00, 1u | (1u << 3) | cfg); // Mode TX (0)
  if (i2c2Wait(1u << 4)) { wr(gI2c2, 0x00, 0); return false; }
  wr(gI2c2, 0x00, rd(gI2c2, 0x00) & ~(1u << 3));

  wr(gI2c2, 0x18, (1u << 2) | (1u << 6)); // MBTF | NAK
  wr(gI2c2, 0x10, 3u);
  const int r = i2c2Wait(1u << 2, 1u << 6);
  i2c2StopLocked(cfg);
  return r == 0;
}

uint32_t probeRk8602Locked(bool ensureMin825Mv) {
  if (!ensureI2c2Locked()) return 0;
  uint8_t idReg = 0;
  if (!i2c2ReadRegsLocked(0x42, 0x03, &idReg, 1)) return gNpuRailMv;
  const uint32_t dieId = idReg & 0x0fu;
  gNpuDieId = dieId;
  if (dieId == 10u) {
    uint8_t r0 = 0, r6 = 0;
    if (!i2c2ReadRegsLocked(0x42, 0x00, &r0, 1) || !i2c2ReadRegsLocked(0x42, 0x06, &r6, 1)) return gNpuRailMv;
    uint32_t uv = 500000u + 6250u * static_cast<uint32_t>(r6);
    bool en = (r0 & 0x80u) != 0;
    if (ensureMin825Mv && (!en || uv < 825000u)) {
      if (uv < 825000u) (void)i2c2WriteRegLocked(0x42, 0x06, 52u); // 825 mV
      if (!en) (void)i2c2WriteRegLocked(0x42, 0x00, static_cast<uint8_t>(r0 | 0x80u));
      IODelay(300);
      (void)i2c2ReadRegsLocked(0x42, 0x00, &r0, 1);
      (void)i2c2ReadRegsLocked(0x42, 0x06, &r6, 1);
      uv = 500000u + 6250u * static_cast<uint32_t>(r6);
      en = (r0 & 0x80u) != 0;
    }
    gNpuRailEn = en ? 1u : 0u;
    gNpuRailMv = uv / 1000u;
    return gNpuRailMv;
  }
  if (dieId == 8u) {
    uint8_t r0 = 0;
    if (!i2c2ReadRegsLocked(0x42, 0x00, &r0, 1)) return gNpuRailMv;
    uint32_t uv = 712500u + 12500u * static_cast<uint32_t>(r0 & 0x3fu);
    bool en = (r0 & 0x80u) != 0;
    if (ensureMin825Mv && (!en || uv < 825000u)) {
      const uint8_t target = static_cast<uint8_t>(0x80u | (r0 & 0x40u) | 9u); // 825 mV
      (void)i2c2WriteRegLocked(0x42, 0x00, target);
      IODelay(300);
      (void)i2c2ReadRegsLocked(0x42, 0x00, &r0, 1);
      uv = 712500u + 12500u * static_cast<uint32_t>(r0 & 0x3fu);
      en = (r0 & 0x80u) != 0;
    }
    gNpuRailEn = en ? 1u : 0u;
    gNpuRailMv = uv / 1000u;
    return gNpuRailMv;
  }
  return gNpuRailMv;
}

unsigned decodeBcd(uint8_t v) { return (v & 0x0fu) + ((v >> 4) * 10u); }
uint8_t encodeBcd(unsigned v) { return static_cast<uint8_t>(((v / 10u) << 4) | (v % 10u)); }

bool writeHym8563Locked(int64_t epochSec) {
  if (epochSec < 1700000000LL || epochSec > 4102444799LL) return false;
  const int64_t days = epochSec / 86400LL;
  const unsigned rem = static_cast<unsigned>(epochSec % 86400LL);
  const unsigned hour = rem / 3600u;
  const unsigned min  = (rem % 3600u) / 60u;
  const unsigned sec  = rem % 60u;
  const unsigned wday = static_cast<unsigned>((days + 4LL) % 7LL); // 1970-01-01 was Thursday (4)
  // Howard Hinnant civil_from_days (pure integer, valid 2000..2099)
  const int64_t z   = days + 719468LL;
  const int64_t era = (z >= 0 ? z : z - 146096LL) / 146097LL;
  const unsigned doe = static_cast<unsigned>(z - era * 146097LL);
  const unsigned yoe = (doe - doe / 1460u + doe / 36524u - doe / 146096u) / 365u;
  const int64_t y   = static_cast<int64_t>(yoe) + era * 400LL;
  const unsigned doy = doe - (365u * yoe + yoe / 4u - yoe / 100u);
  const unsigned mp  = (5u * doy + 2u) / 153u;
  const unsigned day = doy - (153u * mp + 2u) / 5u + 1u;
  const unsigned mon = mp + (mp < 10u ? 3u : -9u);
  const unsigned year = static_cast<unsigned>(y + (mon <= 2u ? 1LL : 0LL));
  if (year < 2000u || year > 2099u) return false;

  const uint8_t regs[7] = {
    static_cast<uint8_t>(encodeBcd(sec) & 0x7fu), // clear VL bit 7
    encodeBcd(min),
    encodeBcd(hour),
    encodeBcd(day),
    static_cast<uint8_t>(wday & 0x07u),
    encodeBcd(mon), // century bit 7 = 0 => 2000..2099
    encodeBcd(year - 2000u),
  };
  for (unsigned i = 0; i < 7u; ++i) {
    if (!i2c2WriteRegLocked(0x51, static_cast<uint8_t>(0x02u + i), regs[i])) return false;
  }
  return true;
}

bool readHym8563Locked() {
  uint8_t b[7] = {};
  if (!i2c2ReadRegsLocked(0x51, 0x02, b, 7)) return false;

  const bool vlLow = (b[0] & 0x80u) != 0;
  const unsigned sec  = decodeBcd(b[0] & 0x7fu);
  const unsigned min  = decodeBcd(b[1] & 0x7fu);
  const unsigned hour = decodeBcd(b[2] & 0x3fu);
  const unsigned day  = decodeBcd(b[3] & 0x3fu);
  const unsigned mon  = decodeBcd(b[5] & 0x1fu);
  const unsigned year = ((b[5] & 0x80u) ? 1900u : 2000u) + decodeBcd(b[6]);
  if (mon < 1 || mon > 12 || day < 1 || day > 31 || hour > 23 || min > 59 || sec > 59) return false;

  static bool gCalendarSeeded = false;
  static int64_t gLastRtcWriteSec = 0;
  if (gSensorLock) IOLockLock(gSensorLock);
  snprintf(gRtcIso, sizeof gRtcIso, "%04u-%02u-%02uT%02u:%02u:%02uZ%s",
           year, mon, day, hour, min, sec, vlLow ? "(VL)" : "");
  gRtcValid = true;
  if (gSensorLock) IOLockUnlock(gSensorLock);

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

  if (!vlLow && year >= 2024 && !gCalendarSeeded) {
    if (curSec < 1700000000 && epochSec >= 1700000000LL) {
      clock_set_calendar_microtime(static_cast<clock_sec_t>(epochSec), 0);
      curSec = static_cast<clock_sec_t>(epochSec);
      printf("rk3588-sensors: seeded XNU calendar clock from HYM8563 RTC -> %s (epoch=%lld)\n",
             gRtcIso, static_cast<long long>(epochSec));
    }
    gCalendarSeeded = true;
  } else if (curSec >= 1700000000) {
    // Auto-sync XNU wall clock (e.g. NTP/timed/date) back to HYM8563 hardware RTC when drift > 5s
    const int64_t diff = static_cast<int64_t>(curSec) - epochSec;
    const int64_t absDiff = diff >= 0 ? diff : -diff;
    if ((vlLow || absDiff > 5LL) && (gLastRtcWriteSec == 0 || (static_cast<int64_t>(curSec) - gLastRtcWriteSec) >= 60LL || static_cast<int64_t>(curSec) < gLastRtcWriteSec)) {
      if (writeHym8563Locked(static_cast<int64_t>(curSec))) {
        gLastRtcWriteSec = static_cast<int64_t>(curSec);
        gCalendarSeeded = true;
      }
    }
  }
  return true;
}

void ensureLocks() {
  if (!gSensorLock) gSensorLock = IOLockAlloc();
  if (!gI2c2Lock) gI2c2Lock = IOLockAlloc();
}

void sensorsWorkerMain(void *, wait_result_t) {
  if (!ensureCoreMapped()) {
    thread_terminate(current_thread());
    return;
  }
  const bool tsOk  = initTsadc();
  const bool sarOk = initSaradc();
  const bool pwmOk = initPwm11Fan();
  const bool otpOk = initAndReadOtp();
  const bool ddrOk = initAndReadDdrInfo();
  (void)otpOk;
  (void)ddrOk;
  initStatusLeds();

  if (tsOk) sampleTemperatures();
  if (sarOk) sampleSaradc();
  if (pwmOk) setFanDuty(effectiveFanDuty());

  IOLockLock(gI2c2Lock);
  const bool i2cOk = ensureI2c2Locked();
  if (i2cOk) {
    (void)readHym8563Locked();
    (void)probeRk8602Locked(false);
  }
  IOLockUnlock(gI2c2Lock);

  printf("rk3588-sensors: TSADC=%s (soc=%d.%dC big0=%d.%dC gpu=%d.%dC) SARADC=%s (hw_id=%umV rec_key=%umV) NPU_rail=%umV PWM11=%u/255 RTC=%s\n",
         tsOk ? "OK" : "FAIL",
         gTempMilli[0] / 1000, (gTempMilli[0] % 1000) / 100,
         gTempMilli[1] / 1000, (gTempMilli[1] % 1000) / 100,
         gTempMilli[5] / 1000, (gTempMilli[5] % 1000) / 100,
         sarOk ? "OK" : "FAIL", gSaradcMv[0], gSaradcMv[1],
         gNpuRailMv, gFanDuty, gRtcIso);

  for (;;) {
    IOSleep(5000);
    if (tsOk) sampleTemperatures();
    if (sarOk) sampleSaradc();
    if (pwmOk) setFanDuty(effectiveFanDuty());
    toggleHeartbeatLed();
    IOLockLock(gI2c2Lock);
    if (i2cOk) {
      (void)readHym8563Locked();
      (void)probeRk8602Locked(false);
    }
    IOLockUnlock(gI2c2Lock);
  }
}

}  // namespace

extern "C" uint32_t firefly_sensors_ensure_npu_rail(void) {
  ensureLocks();
  IOLockLock(gI2c2Lock);
  const uint32_t mv = probeRk8602Locked(true);
  IOLockUnlock(gI2c2Lock);
  return mv;
}

extern "C" size_t firefly_sensors_format(char *buf, size_t cap) {
  if (!buf || cap < 64) return 0;
  char rtcCopy[32] = {};
  if (gSensorLock) IOLockLock(gSensorLock);
  strlcpy(rtcCopy, gRtcIso, sizeof rtcCopy);
  if (gSensorLock) IOLockUnlock(gSensorLock);
  const unsigned recBtn = (gSaradcReady && gSaradcMv[1] < 150u) ? 1u : 0u;
  int n = snprintf(
      buf, cap,
      "tsadc_ready=%d soc_mc=%d cpu_big0_mc=%d cpu_big1_mc=%d cpu_little_mc=%d center_mc=%d gpu_mc=%d npu_mc=%d max_mc=%d "
      "fan_pwm=%u/255 fan_mode=%s rtc=%s npu_rail_mv=%u npu_rail_en=%u saradc_ready=%d saradc_mv=[%u,%u,%u,%u,%u,%u,%u,%u] recovery_btn=%u leds=pwr:1,hb:%u otp_ready=%d chip=0x%04x%c rev=0x%02x lkg_ma=[%u,%u,%u,%u,%u,%u] ddr=%s(ch=0x%x,%ub)",
      gTsadcReady ? 1 : 0,
      gTempMilli[0], gTempMilli[1], gTempMilli[2], gTempMilli[3],
      gTempMilli[4], gTempMilli[5], gTempMilli[6], gTempMaxMilli,
      gFanDuty, (gFanOverride < 0) ? "auto" : "manual", rtcCopy, gNpuRailMv, gNpuRailEn,
      gSaradcReady ? 1 : 0,
      gSaradcMv[0], gSaradcMv[1], gSaradcMv[2], gSaradcMv[3],
      gSaradcMv[4], gSaradcMv[5], gSaradcMv[6], gSaradcMv[7],
      recBtn, gLedHeartbeat, gOtpReady ? 1 : 0, gOtpChipCode, gOtpSpecChar, gOtpCpuVer, gOtpLeakage[0], gOtpLeakage[1], gOtpLeakage[2], gOtpLeakage[3], gOtpLeakage[4], gOtpLeakage[5], gDdrTypeStr, gDdrChMask, gDdrBusBits);
  if (n < 0) return 0;
  return static_cast<size_t>(n) < cap ? static_cast<size_t>(n) : (cap - 1);
}

extern "C" void firefly_sensors_start(void) {
  static bool started = false;
  if (started) return;
  started = true;
  ensureLocks();
  thread_t t = nullptr;
  if (kernel_thread_start(sensorsWorkerMain, nullptr, &t) == KERN_SUCCESS) {
    thread_set_thread_name(t, "rk3588-sensors");
    thread_deallocate(t);
  }
}

extern "C" void firefly_sensors_set_fan_override(int32_t duty) {
  if (duty < 0) gFanOverride = -1;
  else if (duty > 255) gFanOverride = 255;
  else gFanOverride = duty;
  if (gPwmReady) setFanDuty(effectiveFanDuty());
}

extern "C" int32_t firefly_sensors_get_fan_override(void) {
  return gFanOverride;
}

extern "C" bool firefly_sensors_i2c2_read(uint8_t chip, uint8_t reg, uint8_t *out, unsigned count) {
  if (!out || count == 0 || count > 8) return false;
  ensureLocks();
  IOLockLock(gI2c2Lock);
  const bool ok = ensureI2c2Locked() && i2c2ReadRegsLocked(chip, reg, out, count);
  IOLockUnlock(gI2c2Lock);
  return ok;
}

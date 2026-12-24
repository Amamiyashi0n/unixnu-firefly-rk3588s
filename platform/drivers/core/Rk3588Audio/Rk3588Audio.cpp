// SPDX-License-Identifier: BSD-2-Clause-Patent
// Rk3588Audio: Native RK3588S I2S0 + ES8388/ES8323 + optional HDMI0 I2S5 audio driver for macOS Sequoia 15.8.3
// Board: Firefly ROC-RK3588S-PC V12 (I2C3 0xfeab0000 ES8388@0x11, I2S0_8CH 0xfe470000, GPIO1_PA4 HP amp, GPIO1_PA6 HP det)

#include <IOKit/IOLib.h>
#include <kern/thread_call.h>
#include <kern/clock.h>
#include <kern/cpu_number.h>
#include <IOKit/IOBufferMemoryDescriptor.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <IOKit/IOService.h>
#include <IOKit/IOPlatformExpert.h>
#include <IOKit/IOUserClient.h>
#include <libkern/c++/OSMetaClass.h>
#include <machine/machine_routines.h>
#include <pexpert/pexpert.h>
#include <stdint.h>
#include <string.h>
#include "Evb10AudioAbi.h"

extern "C" vm_offset_t ml_io_map(vm_offset_t phys_addr, vm_size_t size);
extern "C" kern_return_t kernel_thread_start(thread_continue_t continuation, void *parameter, thread_t *new_thread);
extern "C" kern_return_t kernel_thread_start_priority(thread_continue_t continuation, void *parameter, integer_t priority, thread_t *new_thread);
extern "C" void thread_set_thread_name(thread_t thread, const char *name);
extern "C" void thread_deallocate(thread_t thread);
extern "C" kern_return_t thread_terminate(thread_t thread);
extern "C" thread_t current_thread(void);
extern "C" void proc_selfname(char *buf, int size);

namespace {

constexpr uint64_t kBusIocPhys = 0xfd5f8000ULL;
constexpr uint64_t kCruPhys    = 0xfd7c0000ULL;
constexpr uint64_t kPmuPhys    = 0xfd8d8000ULL;
constexpr uint64_t kSysGrfPhys = 0xfd58c000ULL;
constexpr uint64_t kI2s0Phys   = 0xfe470000ULL;
constexpr uint64_t kI2s5Phys   = 0xfddf0000ULL;
constexpr uint64_t kHdmi0Phys  = 0xfde80000ULL;
constexpr uint64_t kGpio1Phys  = 0xfec20000ULL;

// Rockchip RK3588 I2C controller registers
enum : uint32_t {
  kCon = 0x00, kClkDiv = 0x04, kMrxAddr = 0x08, kMrxRaddr = 0x0c,
  kMtxCnt = 0x10, kMrxCnt = 0x14, kIen = 0x18, kIpd = 0x1c,
  kTxData = 0x100, kRxData = 0x200,
};
enum : uint32_t {
  kConEn = 1u << 0, kConStart = 1u << 3, kConStop = 1u << 4,
  kConLastAck = 1u << 5, kConActAck = 1u << 6,
  kModeTx = 0, kModeTrx = 1, kModeRx = 2,
  kIntMbtf = 1u << 2, kIntMbrf = 1u << 3, kIntStart = 1u << 4,
  kIntStop = 1u << 5, kIntNak = 1u << 6, kIntAll = 0x7f,
};
constexpr unsigned kI2cFifo = 32;

// Rockchip I2S-TDM registers
enum : uint32_t {
  kIsTxcr = 0x00, kIsRxcr = 0x04, kIsCkr = 0x08, kIsTxFifo = 0x0c,
  kIsDmacr = 0x10, kIsIntcr = 0x14, kIsIntsr = 0x18, kIsXfer = 0x1c,
  kIsClr = 0x20, kIsTxdr = 0x24, kIsRxdr = 0x28, kIsRxFifo = 0x2c,
  kIsTdmTx = 0x30, kIsTdmRx = 0x34, kIsClkdiv = 0x38,
};

volatile uint32_t *gI2c = nullptr, *gIoc = nullptr, *gCru = nullptr;
volatile uint32_t *gPmu = nullptr, *gGrf = nullptr, *gI2s0 = nullptr;
volatile uint32_t *gI2s5 = nullptr, *gHdmi0 = nullptr, *gGpio1 = nullptr;
bool gHasCodec = false;
bool gHdmiAudioActive = false;
const char *gCodecBusName = "none";
uint8_t gAddr = 0x11;
uint8_t gRegs[0x35] = {};

inline void dsb() { __asm__ volatile("dsb sy" ::: "memory"); }
inline uint32_t rd(volatile uint32_t *base, uint32_t off) { return base[off / 4]; }
inline void wr(volatile uint32_t *base, uint32_t off, uint32_t value) {
  base[off / 4] = value;
  dsb();
}
inline void maskWrite(volatile uint32_t *base, uint32_t off, uint32_t mask, uint32_t bits) {
  wr(base, off, (mask << 16) | (bits & mask));
}

uint64_t nowUs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000;
}

uint64_t nowMs() {
  uint64_t ns = 0;
  absolutetime_to_nanoseconds(mach_absolute_time(), &ns);
  return ns / 1000000;
}

uint32_t divUp(uint64_t a, uint64_t b) { return static_cast<uint32_t>((a + b - 1) / b); }

struct I2cMaster {
  unsigned cfg = 0;
  static constexpr uint64_t kTimeoutUs = 50000;

  void disable() {
    wr(gI2c, kIen, 0);
    wr(gI2c, kIpd, kIntAll);
    wr(gI2c, kCon, 0);
  }

  bool setSpeed(uint32_t sclRate, uint32_t clkRate) {
    unsigned startSetup = 0;
    uint32_t minLowNs, minHighNs, maxRiseNs, maxFallNs;
    if (sclRate <= 100000) {
      startSetup = 1;
      minLowNs = 4700; minHighNs = 4000; maxRiseNs = 1000; maxFallNs = 300;
    } else if (sclRate <= 400000) {
      minLowNs = 1300; minHighNs = 600; maxRiseNs = 300; maxFallNs = 300;
    } else {
      return false;
    }
    const uint32_t clkKhz = divUp(clkRate, 1000);
    const uint32_t sclKhz = sclRate / 1000;
    const uint32_t totalDiv = divUp(clkKhz, sclKhz * 8);
    uint32_t minHighDiv = divUp(static_cast<uint64_t>(clkKhz) * (minHighNs + maxRiseNs), 8000000);
    uint32_t minLowDiv  = divUp(static_cast<uint64_t>(clkKhz) * (minLowNs + maxFallNs), 8000000);
    if (minHighDiv < 1) minHighDiv = 1;
    if (minLowDiv < 1) minLowDiv = 1;
    uint32_t divH, divL;
    if (minHighDiv + minLowDiv > totalDiv) {
      divH = minHighDiv;
      divL = minLowDiv;
    } else {
      const uint32_t extra = totalDiv - minHighDiv - minLowDiv;
      const uint32_t extraLow = static_cast<uint32_t>(
          static_cast<uint64_t>(extra) * minLowDiv / (minHighDiv + minLowDiv));
      divL = minLowDiv + extraLow;
      divH = minHighDiv + (extra - extraLow);
    }
    if (divL > 0x10000 || divH > 0x10000 || divL < 1 || divH < 1) return false;
    const uint32_t sdaUpdate = divL >= 6 ? 2 : (divL >= 4 ? 1 : 0);
    cfg = (startSetup << 12) | (sdaUpdate << 8);
    wr(gI2c, kClkDiv, ((divH - 1) << 16) | (divL - 1));
    return true;
  }

  int waitIpd(uint32_t bit, uint32_t nakBit = 0) {
    const uint64_t deadline = nowUs() + kTimeoutUs;
    for (;;) {
      const uint32_t ipd = rd(gI2c, kIpd);
      if (nakBit && (ipd & nakBit)) {
        wr(gI2c, kIpd, nakBit);
        return -1;
      }
      if (ipd & bit) {
        wr(gI2c, kIpd, bit);
        return 0;
      }
      if (nowUs() >= deadline) return -2;
      IODelay(5);
    }
  }

  int startBit(uint32_t mode) {
    wr(gI2c, kIpd, kIntAll);
    wr(gI2c, kIen, kIntStart);
    wr(gI2c, kCon, kConEn | (mode << 1) | kConStart | cfg);
    const int r = waitIpd(kIntStart);
    wr(gI2c, kCon, rd(gI2c, kCon) & ~kConStart);
    return r;
  }

  void stopBit() {
    wr(gI2c, kIpd, kIntAll);
    wr(gI2c, kIen, kIntStop);
    wr(gI2c, kCon, (rd(gI2c, kCon) & ~kConStart) | kConStop);
    (void)waitIpd(kIntStop);
    wr(gI2c, kCon, rd(gI2c, kCon) & ~kConStop);
  }

  int writeBytes(uint8_t chip, const uint8_t *buf, unsigned len) {
    int r = startBit(kModeTx);
    if (r) return r;
    unsigned remain = len + 1;
    bool first = true;
    while (remain) {
      const unsigned now = remain > kI2cFifo ? kI2cFifo : remain;
      const unsigned words = divUp(now, 4);
      for (unsigned i = 0; i < words; ++i) {
        uint32_t data = 0;
        for (unsigned j = 0; j < 4; ++j) {
          const unsigned k = i * 4 + j;
          if (k >= now) break;
          const uint8_t byte = (first && k == 0) ? static_cast<uint8_t>(chip << 1) : *buf++;
          data |= static_cast<uint32_t>(byte) << (j * 8);
        }
        wr(gI2c, kTxData + i * 4, data);
      }
      first = false;
      wr(gI2c, kIpd, kIntAll);
      wr(gI2c, kIen, kIntMbtf | kIntNak);
      wr(gI2c, kMtxCnt, now);
      r = waitIpd(kIntMbtf, kIntNak);
      if (r) return r;
      remain -= now;
    }
    return 0;
  }

  int readBytes(uint8_t chip, uint8_t *buf, unsigned len, bool trx) {
    if (!len) return 0;
    int r = startBit(trx ? kModeTrx : kModeRx);
    if (r) return r;
    wr(gI2c, kMrxAddr, (1u << 24) | (static_cast<uint32_t>(chip) << 1) | 1u);
    wr(gI2c, kMrxRaddr, 0);
    unsigned remain = len;
    bool chunk = false;
    while (remain) {
      const unsigned now = remain > kI2cFifo ? kI2cFifo : remain;
      const unsigned words = divUp(now, 4);
      uint32_t con = rd(gI2c, kCon) & ~(3u << 1);
      con |= (chunk ? kModeRx : (trx ? kModeTrx : kModeRx)) << 1;
      if (remain == now) con |= kConLastAck;
      wr(gI2c, kCon, con);
      wr(gI2c, kIpd, kIntAll);
      wr(gI2c, kIen, kIntMbrf | kIntNak);
      wr(gI2c, kMrxCnt, now);
      r = waitIpd(kIntMbrf, kIntNak);
      if (r) return r;
      for (unsigned i = 0; i < words; ++i) {
        const uint32_t data = rd(gI2c, kRxData + i * 4);
        for (unsigned j = 0; j < 4; ++j) {
          if (i * 4 + j == now) break;
          *buf++ = static_cast<uint8_t>(data >> (j * 8));
        }
      }
      remain -= now;
      chunk = true;
    }
    return 0;
  }

  int xfer(uint8_t chip, const uint8_t *wbuf, unsigned wlen, uint8_t *rbuf, unsigned rlen) {
    cfg |= kConActAck;
    int r = 0;
    if (wlen) r = writeBytes(chip, wbuf, wlen);
    if (!r && rlen) r = readBytes(chip, rbuf, rlen, wlen != 0);
    stopBit();
    disable();
    return r;
  }

  bool probe(uint8_t chip) {
    uint8_t dummy = 0;
    cfg |= kConActAck;
    const int r = writeBytes(chip, &dummy, 0);
    stopBit();
    disable();
    return r == 0;
  }
} gBus;

int codecRead(uint8_t reg, uint8_t *value) {
  if (!gHasCodec) return -1;
  return gBus.xfer(gAddr, &reg, 1, value, 1);
}

int codecWrite(uint8_t reg, uint8_t value) {
  if (!gHasCodec) return -1;
  const uint8_t w[2] = {reg, value};
  return gBus.xfer(gAddr, w, 2, nullptr, 0);
}

struct I2cBusCandidate {
  const char *name;
  uint64_t phys;
  uint32_t selBit;   // CLKSEL_CON(38) (0x398): 0=200MHz, 1=100MHz
  uint32_t pclkBit;  // CLKGATE_CON(10) (0x828) & SOFTRST_CON(10) (0xa28)
  uint32_t clkBit;   // CLKGATE_CON(11) (0x82c) & SOFTRST_CON(11) (0xa2c)
  uint32_t iocOff;   // BUS_IOC offset (0 = keep firmware mux)
  uint32_t iocMask;
  uint32_t iocBits;
};

constexpr I2cBusCandidate kCodecBuses[] = {
  // Firefly ROC-RK3588S-PC V12 primary ES8388/ES8323 bus: I2C3m0 (GPIO1_PC0 SDA, GPIO1_PC1 SCL, func 9)
  {"I2C3", 0xfeab0000ULL, 8,  10, 2, 0x30, 0x00ff, 0x0099},
  // EVB10 / secondary RK3588 fallback: I2C7m0 (GPIO1_PD0 SCL, GPIO1_PD1 SDA, func 9)
  {"I2C7", 0xfec90000ULL, 12, 14, 6, 0x38, 0x00ff, 0x0099},
  // Enabled expansion buses on ROC-RK3588S-PC
  {"I2C4", 0xfeac0000ULL, 9,  11, 3, 0x00, 0x0000, 0x0000},
  {"I2C6", 0xfec80000ULL, 11, 13, 5, 0x00, 0x0000, 0x0000},
};

void iocSet(uint32_t off, uint32_t mask, uint32_t bits, const char *what) {
  const uint32_t before = rd(gIoc, off);
  if ((before & mask) != (bits & mask)) wr(gIoc, off, (mask << 16) | (bits & mask));
  printf("rk3588-audio: IOC %02x (%s) %08x -> %08x\n", off, what, before, rd(gIoc, off));
}

bool probeCodecBuses() {
  unsigned reqAddr = 0;
  if (PE_parse_boot_argn("firefly-audio-addr", &reqAddr, sizeof reqAddr) && reqAddr >= 0x08 && reqAddr < 0x78) {
    gAddr = static_cast<uint8_t>(reqAddr);
  }
  for (const auto &b : kCodecBuses) {
    // Open pclk & functional clock gates and release resets if asserted
    const uint32_t g10 = rd(gCru, 0x828), g11 = rd(gCru, 0x82c);
    const uint32_t r10 = rd(gCru, 0xa28), r11 = rd(gCru, 0xa2c);
    if ((g10 >> b.pclkBit) & 1) wr(gCru, 0x828, 1u << (b.pclkBit + 16));
    if ((g11 >> b.clkBit) & 1)  wr(gCru, 0x82c, 1u << (b.clkBit + 16));
    if ((r10 >> b.pclkBit) & 1) wr(gCru, 0xa28, 1u << (b.pclkBit + 16));
    if ((r11 >> b.clkBit) & 1)  wr(gCru, 0xa2c, 1u << (b.clkBit + 16));
    IODelay(20);

    uint32_t savedIoc = 0;
    if (b.iocMask) {
      savedIoc = rd(gIoc, b.iocOff);
      wr(gIoc, b.iocOff, (b.iocMask << 16) | (b.iocBits & b.iocMask));
      IODelay(10);
    }

    volatile uint32_t *mapped = reinterpret_cast<volatile uint32_t *>(ml_io_map(b.phys, 0x1000));
    if (!mapped) {
      if (b.iocMask) wr(gIoc, b.iocOff, (b.iocMask << 16) | (savedIoc & b.iocMask));
      continue;
    }
    gI2c = mapped;
    const uint32_t sel = rd(gCru, 0x398);
    const uint32_t clkHz = ((sel >> b.selBit) & 1) ? 100000000u : 200000000u;
    gBus.disable();
    if (!gBus.setSpeed(100000, clkHz)) {
      if (b.iocMask) wr(gIoc, b.iocOff, (b.iocMask << 16) | (savedIoc & b.iocMask));
      continue;
    }

    const uint8_t candidates[2] = {gAddr, static_cast<uint8_t>(gAddr == 0x11 ? 0x10 : 0x11)};
    for (uint8_t cand : candidates) {
      if (gBus.probe(cand)) {
        gAddr = cand;
        gHasCodec = true;
        gCodecBusName = b.name;
        for (unsigned r = 0; r < sizeof gRegs; ++r) {
          uint8_t v = 0;
          if (codecRead(static_cast<uint8_t>(r), &v) == 0) gRegs[r] = v;
        }
        printf("rk3588-audio: ES8388/ES8323 answered on %s @ 0x%02x (clk=%u Hz, reg00=%02x reg02=%02x reg04=%02x reg17=%02x)\n",
               b.name, gAddr, clkHz, gRegs[0x00], gRegs[0x02], gRegs[0x04], gRegs[0x17]);
        return true;
      }
    }
    if (b.iocMask) {
      wr(gIoc, b.iocOff, (b.iocMask << 16) | (savedIoc & b.iocMask));
    }
  }
  printf("rk3588-audio: no external ES8388 codec ACKed on I2C3/I2C7/I2C4/I2C6; running I2S0 master clock + FIFO engine\n");
  return false;
}

// PMU audio domain 38
enum : uint32_t {
  kPmuReq = 0x110, kPmuAck = 0x118, kPmuIdle = 0x120,
  kPmuPwr = 0x150, kPmuMem = 0x1a8, kPmuRepair = 0x290
};
constexpr uint32_t kPdAudioRepair = 1u << 19;
constexpr uint32_t kPdVo1Repair   = 1u << 18; // PMU_REPAIR_STATUS bit 18 = PD_VO1 (HDMI0/I2S5; bit 13 is PD_FEC)

// CRU I2S0_8CH clocks
enum : uint32_t {
  kSel24 = 0x360, kSel25 = 0x364, kSel26 = 0x368, kSel28 = 0x370,
  kGate7 = 0x81c, kRst7  = 0xa1c, kGrfMclkOut = 0x318
};
constexpr unsigned kGpllCon = 112;

uint64_t pllHz(unsigned con) {
  const uint32_t c0 = gCru[con], c1 = gCru[con + 1], c2 = gCru[con + 2];
  const uint64_t m = c0 & 0x3ff, p = c1 & 0x3f, s = (c1 >> 6) & 7, k = c2 & 0xffff;
  if (!p || (c1 & (1u << 13))) return 0;
  return ((24000000ull * (m * 65536 + k)) / 65536 / p) >> s;
}

uint64_t gcd64(uint64_t a, uint64_t b) {
  while (b) { uint64_t t = a % b; a = b; b = t; }
  return a;
}

bool ensureAudioPowerDomain() {
  if (rd(gPmu, kPmuRepair) & kPdAudioRepair) return true;
  // Power on PD_AUDIO (domain 38: pwr reg 0x150 bit 4 = 0, idle req 0x110 bit 1 = 0)
  maskWrite(gPmu, kPmuPwr, 1u << 4, 0);
  for (unsigned i = 0; i < 2000 && !(rd(gPmu, kPmuRepair) & kPdAudioRepair); ++i) IODelay(10);
  maskWrite(gPmu, kPmuReq, 1u << 1, 0);
  for (unsigned i = 0; i < 2000 && (rd(gPmu, kPmuIdle) & (1u << 17)); ++i) IODelay(10);
  const bool on = (rd(gPmu, kPmuRepair) & kPdAudioRepair) != 0;
  printf("rk3588-audio: PD_AUDIO(38) bring-up -> %s (repair=%08x idle=%08x)\n",
         on ? "ON" : "OFF", rd(gPmu, kPmuRepair), rd(gPmu, kPmuIdle));
  return on;
}

bool startI2s0Mclk() {
  const uint32_t mclk = 12288000;
  const uint64_t gpll = pllHz(kGpllCon);
  if (!gpll) {
    printf("rk3588-audio: GPLL is off\n");
    return false;
  }
  uint32_t div = static_cast<uint32_t>(gpll / (20ull * mclk));
  if (div < 1) div = 1;
  if (div > 32) div = 32;
  const uint64_t src = gpll / div;
  const uint64_t g = gcd64(mclk, src);
  uint64_t n = mclk / g, m = src / g;
  while (m > 0xffff || n > 0xffff) { n >>= 1; m >>= 1; }
  maskWrite(gCru, kGate7, 0x07f3, 0);  // audio root + I2S0 hclk + tx/rx src/frac/mclk gates open
  maskWrite(gCru, kRst7,  0x07f3, 0);  // ensure I2S0 resets deasserted
  maskWrite(gCru, kSel24, (1u << 9) | (0x1fu << 4), ((div - 1) << 4));
  wr(gCru, kSel25, static_cast<uint32_t>((n << 16) | m));
  maskWrite(gCru, kSel26, 3u, 1u);
  maskWrite(gCru, kSel28, 3u << 2, 0u);
  maskWrite(gGrf, kGrfMclkOut, 1u, 0u);
  printf("rk3588-audio: GPLL=%llu Hz /%u frac=%llu/%llu -> MCLK=%llu Hz (gate7=%08x)\n",
         static_cast<unsigned long long>(gpll), div,
         static_cast<unsigned long long>(n), static_cast<unsigned long long>(m),
         static_cast<unsigned long long>(src * n / m), rd(gCru, kGate7));
  return true;
}

void setupI2s0Pins() {
  iocSet(0x30, 0xff00, 0x1100, "GPIO1C_L: C2=I2S0_MCLK C3=I2S0_SCLK");
  iocSet(0x34, 0xf0f0, 0x1010, "GPIO1C_H: C5=I2S0_LRCK C7=I2S0_SDO0");
  iocSet(0x3c, 0x000f, 0x0002, "GPIO1D_H: D4=I2S0_SDI0");
}

void i2sSetupController(volatile uint32_t *base, bool enableRx) {
  wr(base, kIsXfer, 0);
  wr(base, kIsClr, enableRx ? 3u : 1u);
  for (unsigned i = 0; i < 1000 && (rd(base, kIsClr) & 3u); ++i) IODelay(1);
  const uint32_t fields = 0x1fu | (3u << 15) | (1u << 14) | (1u << 12) | (1u << 11) | (3u << 9) | (3u << 7) | (3u << 5);
  wr(base, kIsTxcr, (rd(base, kIsTxcr) & ~fields) | 15u);
  if (enableRx) {
    wr(base, kIsRxcr, (rd(base, kIsRxcr) & ~fields) | 15u);
  }
  const uint32_t ckr = (rd(base, kIsCkr) & ~((3u << 28) | (1u << 27) | (7u << 24) | 0xffffu)) | (1u << 28) | (63u << 8) | 63u;
  wr(base, kIsCkr, ckr);
  wr(base, kIsClkdiv, (rd(base, kIsClkdiv) & ~0xffffu) | (3u << 8) | 3u);
  wr(base, kIsDmacr, 0);
  wr(base, kIsIntcr, (1u << 2) | (1u << 18));
}

// Optional HDMI0 Digital Audio (I2S5_8CH @ 0xfddf0000 -> DW-HDMI-QP @ 0xfde80000)
// Enabled automatically when DW-HDMI-QP is already in HDMI mode (OPMODE_DVI == 0) or firefly-hdmi-audio=1.
void tryInitHdmiAudio() {
  unsigned forceHdmi = 0;
  PE_parse_boot_argn("firefly-hdmi-audio", &forceHdmi, sizeof forceHdmi);
  if (!(rd(gPmu, kPmuRepair) & kPdVo1Repair)) return;

  if (!gHdmi0) gHdmi0 = reinterpret_cast<volatile uint32_t *>(ml_io_map(kHdmi0Phys, 0x4000));
  if (!gHdmi0) return;
  const uint32_t cmuSt = rd(gHdmi0, 0xb0);
  if (cmuSt & ((1u << 5) | (1u << 3))) return;  // LINKQPCLK_OFF or VIDQPCLK_OFF

  const uint32_t linkCfg = rd(gHdmi0, 0x968);
  const bool isDvi = (linkCfg & (1u << 4)) != 0;
  if (isDvi && !forceHdmi) {
    printf("rk3588-audio: HDMI0 is in DVI signaling mode (LINK_CONFIG0=%08x); keeping video untouched (pass firefly-hdmi-audio=1 to enable HDMI packets)\n", linkCfg);
    return;
  }

  // Enable I2S5_8CH clocks in CRU: CLKSEL_CON(140..142) = 0x530..0x538, CLKGATE_CON(62) = 0x8f8, SOFTRST_CON(62) = 0xaf8
  const uint64_t gpll = pllHz(kGpllCon);
  if (!gpll) return;
  const uint32_t mclk = 12288000;
  uint32_t div = static_cast<uint32_t>(gpll / (20ull * mclk));
  if (div < 1) div = 1;
  if (div > 32) div = 32;
  const uint64_t src = gpll / div;
  const uint64_t g = gcd64(mclk, src);
  uint64_t n = mclk / g, m = src / g;
  while (m > 0xffff || n > 0xffff) { n >>= 1; m >>= 1; }

  maskWrite(gCru, 0x8f8, (1u << 12) | (0xfu << 6), 0);  // HCLK_I2S5_8CH + TX clocks on
  maskWrite(gCru, 0xaf8, (1u << 12) | (0xfu << 6), 0);  // release resets
  maskWrite(gCru, 0x530, (1u << 10) | (0x1fu << 5), ((div - 1) << 5));
  wr(gCru, 0x534, static_cast<uint32_t>((n << 16) | m));
  maskWrite(gCru, 0x538, 3u, 1u);

  if (!gI2s5) gI2s5 = reinterpret_cast<volatile uint32_t *>(ml_io_map(kI2s5Phys, 0x1000));
  if (!gI2s5) return;
  i2sSetupController(gI2s5, false);

  if (isDvi && forceHdmi) {
    wr(gHdmi0, 0x968, linkCfg & ~(1u << 4));
  }
  // DW-HDMI-QP LPCM 48 kHz 2ch audio packetizer setup (per upstream Linux dw-hdmi-qp.c)
  wr(gHdmi0, 0x40, 1u << 10);  // AVP_DATAPATH_PACKET_AUDIO_SWINIT_P
  wr(gHdmi0, 0xaa8, rd(gHdmi0, 0xaa8) & ~((1u << 1) | (1u << 2) | (1u << 15)));
  wr(gHdmi0, 0x82c, 1u);       // AUDIO_FIFO_CLR_P
  wr(gHdmi0, 0x820, (rd(gHdmi0, 0x820) & ~(0x3u | (0xfu << 4) | (0x7u << 24))) | 0x1u | (1u << 4) | (1u << 2));
  wr(gHdmi0, 0xe20, rd(gHdmi0, 0xe20) | 1u);  // AUDPKT_CHSTATUS_OVR_EN
  wr(gHdmi0, 0xe60, 0x00000000u);
  wr(gHdmi0, 0xe64, 0x2u | (0xdu << 12));     // 48 kHz IEC60958 SR + OSR
  wr(gHdmi0, 0xe40, 6144u);                   // ACR N = 6144 for 48 kHz
  wr(gHdmi0, 0xe44, (148500u << 4) | (1u << 1)); // ACR CTS = 148500 for 1080p60 148.5 MHz
  // CEA-861 Audio InfoFrame: HB0=0x84, HB1=0x01, HB2=0x0a; PB1=0x01 (2ch, refer-to-stream), PB0 checksum=0x70
  wr(gHdmi0, 0xc20, 0x000a0184u);
  wr(gHdmi0, 0xc24, 0x00000170u);
  wr(gHdmi0, 0xc28, 0x00000000u);
  wr(gHdmi0, 0xaa8, rd(gHdmi0, 0xaa8) | (1u << 1) | (1u << 15) | (1u << 2));
  gHdmiAudioActive = true;
  printf("rk3588-audio: HDMI0 digital audio enabled (I2S5_8CH + DW-HDMI-QP ACR N=6144 CTS=148500)\n");
}

// Firefly ROC-RK3588S-PC V12 GPIOs on GPIO1 (0xfec20000):
//   GPIO1_PA4 (pin 4): Headphone Amp enable (active high)
//   GPIO1_PA6 (pin 6): Headphone Jack detect (active low)
constexpr unsigned kHpConPin = 4;
constexpr unsigned kHpDetPin = 6;
unsigned gOutVolume = 30;  // 0 dB on ES8388 (0..33)

bool gpioOpen() {
  if (gGpio1) return true;
  const uint32_t g16 = rd(gCru, 0x840);
  if ((g16 >> 14) & 1) wr(gCru, 0x840, 1u << (14 + 16));
  // Ensure GPIO1_PA4 and GPIO1_PA6 are routed as GPIO (func 0) in BUS_IOC GPIO1A_H (0x24)
  iocSet(0x24, 0x0f0f, 0x0000, "GPIO1A_H: PA4=HP_AMP PA6=HP_DET");
  gGpio1 = reinterpret_cast<volatile uint32_t *>(ml_io_map(kGpio1Phys, 0x100));
  return gGpio1 != nullptr;
}

void gpioOut(volatile uint32_t *bank, unsigned pin, bool high) {
  const uint32_t half = pin >= 16 ? 4 : 0, bit = pin & 15;
  wr(bank, 0x00 + half, (1u << (bit + 16)) | (high ? (1u << bit) : 0u));
  wr(bank, 0x08 + half, (1u << (bit + 16)) | (1u << bit));
}

bool gpioIn(volatile uint32_t *bank, unsigned pin) {
  return ((rd(bank, 0x70) >> pin) & 1u) != 0;
}

void codecActive() {
  if (!gHasCodec) return;
  const uint8_t c1 = gRegs[0x00];
  codecWrite(0x00, static_cast<uint8_t>((c1 & ~3u) | 3u | 4u));
  IOSleep(60);
  codecWrite(0x01, 0x50);
  codecWrite(0x00, static_cast<uint8_t>((c1 & ~3u) | 1u | 4u));
  codecWrite(0x02, 0x00);
  codecWrite(0x03, 0x00);
  codecWrite(0x04, 0x3c);  // both DACs + LOUT1/ROUT1 + LOUT2/ROUT2 enabled
  codecWrite(0x08, 0x00);  // slave mode
  codecWrite(0x0c, 0x0c);  // ADC 16-bit I2S
  codecWrite(0x0d, 0x02);  // ADC 256*fs
  codecWrite(0x17, 0x18);  // DAC 16-bit I2S
  codecWrite(0x18, 0x02);  // DAC 256*fs
  codecWrite(0x2b, 0x80);  // shared LRCK
  codecWrite(0x19, 0x02);  // unmute DAC
  codecWrite(0x1a, 0x00);  // 0 dB digital
  codecWrite(0x1b, 0x00);
  codecWrite(0x26, 0x00);
  codecWrite(0x27, 0x80);
  codecWrite(0x28, 0x00);
  codecWrite(0x29, 0x00);
  codecWrite(0x2a, 0x80);
  for (uint8_t r = 0x2e; r <= 0x31; ++r) codecWrite(r, static_cast<uint8_t>(gOutVolume));
  codecWrite(0x09, 0x88);
  codecWrite(0x0a, 0xf8);
  codecWrite(0x0b, 0x82);
  codecWrite(0x0e, 0x30);
  codecWrite(0x0f, 0x20);
  codecWrite(0x10, 0x00);
  codecWrite(0x11, 0x00);
  IOSleep(10);
}

void codecIdle() {
  if (!gHasCodec) return;
  codecWrite(0x04, gRegs[0x04]);
  codecWrite(0x03, gRegs[0x03]);
  codecWrite(0x02, gRegs[0x02]);
  codecWrite(0x01, gRegs[0x01]);
  codecWrite(0x00, gRegs[0x00]);
}

IOMemoryDescriptor *audioMemory(uint32_t type);
IOReturn audioClientUpdate(uint32_t *clientMask, uint32_t selector);
void audioClientRelease(uint32_t *clientMask);

}  // namespace

class Evb10Audio : public IOService {
  OSDeclareDefaultStructors(Evb10Audio)
 public:
  using IOService::newUserClient;
  IOReturn newUserClient(task_t owningTask, void *securityID, UInt32 type, IOUserClient **handler) override;
};
OSDefineMetaClassAndStructors(Evb10Audio, IOService)

class Evb10AudioClient : public IOUserClient {
  OSDeclareDefaultStructors(Evb10AudioClient)
  char ownerName[17] = {};
  uint32_t activeMask = 0;

 public:
  using IOUserClient::initWithTask;
  using IOUserClient::clientMemoryForType;
  bool initWithTask(task_t owningTask, void *securityToken, UInt32 type) override;
  IOReturn clientClose() override;
  IOReturn clientMemoryForType(UInt32 type, IOOptionBits *options, IOMemoryDescriptor **memory) override;
  IOReturn externalMethod(uint32_t selector, IOExternalMethodArguments *arguments,
                          IOExternalMethodDispatch *dispatch, OSObject *target, void *reference) override;
};
OSDefineMetaClassAndStructors(Evb10AudioClient, IOUserClient)

IOReturn Evb10Audio::newUserClient(task_t owningTask, void *securityID, UInt32 type, IOUserClient **handler) {
  if (!handler) return kIOReturnBadArgument;
  Evb10AudioClient *client = OSTypeAlloc(Evb10AudioClient);
  if (!client) return kIOReturnNoMemory;
  bool attached = false;
  if (!client->initWithTask(owningTask, securityID, type) ||
      !(attached = client->attach(this)) || !client->start(this)) {
    if (attached) client->detach(this);
    client->release();
    return kIOReturnError;
  }
  *handler = client;
  return kIOReturnSuccess;
}

bool Evb10AudioClient::initWithTask(task_t owningTask, void *securityToken, UInt32 type) {
  if (!IOUserClient::initWithTask(owningTask, securityToken, type)) return false;
  proc_selfname(ownerName, sizeof ownerName);
  printf("rk3588-audio: client '%s' opened Evb10Audio\n", ownerName);
  return true;
}

IOReturn Evb10AudioClient::clientClose() {
  audioClientRelease(&activeMask);
  printf("rk3588-audio: client '%s' closed Evb10Audio\n", ownerName);
  if (!isInactive()) (void)terminate();
  return kIOReturnSuccess;
}

IOReturn Evb10AudioClient::clientMemoryForType(UInt32 type, IOOptionBits *options, IOMemoryDescriptor **memory) {
  if (!options || !memory) return kIOReturnBadArgument;
  IOMemoryDescriptor *m = audioMemory(type);
  if (!m) return kIOReturnBadArgument;
  *options = 0;
  *memory = m;
  return kIOReturnSuccess;
}

IOReturn Evb10AudioClient::externalMethod(uint32_t selector, IOExternalMethodArguments *arguments,
                                          IOExternalMethodDispatch *, OSObject *, void *) {
  if (selector > Evb10AudioStopInput || !arguments ||
      arguments->scalarInputCount || arguments->structureInputSize) {
    return kIOReturnBadArgument;
  }
  return audioClientUpdate(&activeMask, selector);
}

namespace {

struct Engine {
  IOBufferMemoryDescriptor *control = nullptr, *outRing = nullptr, *inRing = nullptr;
  Evb10AudioControl *ctl = nullptr;
  int16_t *out = nullptr, *in = nullptr;
  IOLock *lock = nullptr;
  volatile uint32_t want = 0;
  uint32_t outClients = 0, inClients = 0;
  volatile uint32_t hardware = 0;
  volatile uint32_t serving = 0;
  uint64_t n = 0, nIn = 0;
  unsigned lingerMs = 3000;
  uint32_t ticks = 0, underruns = 0, overruns = 0, skippedEvents = 0, level[4] = {};
  uint32_t gapBucket[6] = {};
  uint64_t pushed = 0, drained = 0;
  IOService *service = nullptr;
} gE;

constexpr uint32_t kFifoFrames = 28;
constexpr size_t kKernelPageBytes = 16384;

inline size_t roundPage16k(size_t n) {
  return (n + kKernelPageBytes - 1) & ~(kKernelPageBytes - 1);
}

uint64_t divQ32(uint64_t num, uint64_t den) {
  uint64_t whole = num / den, rest = num % den, fraction = 0;
  for (int i = 0; i < 32; ++i) {
    rest <<= 1;
    fraction <<= 1;
    if (rest >= den) {
      rest -= den;
      fraction |= 1;
    }
  }
  return (whole << 32) | fraction;
}

uint64_t framesAt(uint64_t host) {
  const uint64_t anchor = gE.ctl->anchor_host;
  return host > anchor ? divQ32(host - anchor, gE.ctl->ticks_per_frame_q32) : 0;
}

bool setupShared() {
  const IOOptionBits shared = static_cast<IOOptionBits>(kIODirectionInOut) |
                              static_cast<IOOptionBits>(kIOMemoryKernelUserShared);
  const size_t ctlBytes = kKernelPageBytes;
  const size_t outBytes = roundPage16k(static_cast<size_t>(EVB10_AUDIO_RING_FRAMES) * EVB10_AUDIO_OUT_CHANNELS * 2);
  const size_t inBytes  = roundPage16k(static_cast<size_t>(EVB10_AUDIO_RING_FRAMES) * EVB10_AUDIO_IN_CHANNELS * 2);
  gE.control = IOBufferMemoryDescriptor::inTaskWithOptions(kernel_task, shared, ctlBytes, kKernelPageBytes);
  gE.outRing = IOBufferMemoryDescriptor::inTaskWithOptions(kernel_task, shared, outBytes, kKernelPageBytes);
  gE.inRing  = IOBufferMemoryDescriptor::inTaskWithOptions(kernel_task, shared, inBytes,  kKernelPageBytes);
  if (!gE.control || !gE.outRing || !gE.inRing) return false;
  gE.ctl = static_cast<Evb10AudioControl *>(gE.control->getBytesNoCopy());
  gE.out = static_cast<int16_t *>(gE.outRing->getBytesNoCopy());
  gE.in  = static_cast<int16_t *>(gE.inRing->getBytesNoCopy());
  memset(gE.ctl, 0, ctlBytes);
  memset(gE.out, 0, outBytes);
  memset(gE.in,  0, inBytes);

  mach_timebase_info_data_t tb;
  clock_timebase_info(&tb);
  Evb10AudioControl *c = gE.ctl;
  c->rate = EVB10_AUDIO_RATE;
  c->out_channels = EVB10_AUDIO_OUT_CHANNELS;
  c->in_channels = EVB10_AUDIO_IN_CHANNELS;
  c->period_frames = EVB10_AUDIO_PERIOD_FRAMES;
  c->ring_frames = EVB10_AUDIO_RING_FRAMES;
  c->lead_frames = 64;
  c->fifo_frames = kFifoFrames;
  c->ticks_per_frame_q32 = divQ32(1000000000ULL * tb.denom, static_cast<uint64_t>(EVB10_AUDIO_RATE) * tb.numer);
  c->anchor_host = mach_absolute_time();
  c->version = EVB10_AUDIO_VERSION;
  printf("rk3588-audio: shared rings ready (%zu + %zu + %zu B, 16K-aligned, %llu.%03llu ticks/frame)\n",
         ctlBytes, outBytes, inBytes,
         static_cast<unsigned long long>(c->ticks_per_frame_q32 >> 32),
         static_cast<unsigned long long>(((c->ticks_per_frame_q32 & 0xffffffffULL) * 1000) >> 32));
  __atomic_store_n(&c->magic, EVB10_AUDIO_MAGIC, __ATOMIC_RELEASE);
  return true;
}

void resetStats() {
  gE.ticks = gE.underruns = gE.overruns = gE.skippedEvents = 0;
  for (auto &v : gE.level) v = 0;
  for (auto &v : gE.gapBucket) v = 0;
  gE.pushed = gE.drained = 0;
  gE.ctl->out_late = 0;
  gE.ctl->in_late = 0;
  gE.ctl->out_skipped_frames = 0;
  gE.ctl->out_peak = 0;
  gE.ctl->in_peak = 0;
  gE.ctl->wakeups = 0;
  gE.ctl->max_gap_us = 0;
}

bool hardwareStart() {
  resetStats();
  codecActive();
  const bool hpPlugged = gGpio1 ? !gpioIn(gGpio1, kHpDetPin) : false;
  if (gGpio1) {
    IOSleep(20);
    gpioOut(gGpio1, kHpConPin, true);
  }
  i2sSetupController(gI2s0, true);
  if (gHdmiAudioActive && gI2s5) {
    i2sSetupController(gI2s5, false);
  }
  memset(gE.in, 0, static_cast<size_t>(EVB10_AUDIO_RING_FRAMES) * EVB10_AUDIO_IN_CHANNELS * 2);
  for (unsigned i = 0; i < 24; ++i) {
    wr(gI2s0, kIsTxdr, 0);
    if (gHdmiAudioActive && gI2s5) wr(gI2s5, kIsTxdr, 0);
  }
  const uint64_t t0 = mach_absolute_time();
  wr(gI2s0, kIsXfer, 3u);
  if (gHdmiAudioActive && gI2s5) wr(gI2s5, kIsXfer, 1u);
  gE.n = framesAt(t0) + 24;
  gE.nIn = framesAt(t0);
  gE.ctl->out_frames = gE.n;
  gE.ctl->in_frames = gE.nIn;
  __atomic_store_n(&gE.ctl->in_written, gE.nIn, __ATOMIC_RELEASE);
  printf("rk3588-audio: hardware ON (codec=%s@%s hp_det=%s hp_amp=ON hdmi_i2s5=%s vol=%u)\n",
         gHasCodec ? "ES8388" : "I2S0-master", gCodecBusName,
         hpPlugged ? "plugged" : "unplugged", gHdmiAudioActive ? "ON" : "OFF", gOutVolume);
  return true;
}

void hardwareStop() {
  if (gGpio1) gpioOut(gGpio1, kHpConPin, false);
  IOSleep(20);
  wr(gI2s0, kIsXfer, 0);
  if (gHdmiAudioActive && gI2s5) wr(gI2s5, kIsXfer, 0);
  codecIdle();
  printf("rk3588-audio: hardware OFF (tx=%llu rx=%llu underruns=%u overruns=%u skipped=%u out_peak=%u in_peak=%u)\n",
         static_cast<unsigned long long>(gE.pushed), static_cast<unsigned long long>(gE.drained),
         gE.underruns, gE.overruns, gE.ctl->out_skipped_frames, gE.ctl->out_peak, gE.ctl->in_peak);
}

void tick(uint64_t &last) {
  Evb10AudioControl *c = gE.ctl;
  const uint64_t now = mach_absolute_time();
  const uint64_t wire = framesAt(now);
  if (last) {
    uint64_t ns = 0;
    absolutetime_to_nanoseconds(now - last, &ns);
    const uint32_t us = static_cast<uint32_t>(ns / 1000);
    if (us > c->max_gap_us) c->max_gap_us = us;
    ++gE.gapBucket[us < 300 ? 0 : us < 600 ? 1 : us < 1000 ? 2 : us < 2000 ? 3 : us < 5000 ? 4 : 5];
  }
  last = now;
  ++gE.ticks;
  c->wakeups = gE.ticks;

  const uint32_t sr = rd(gI2s0, kIsIntsr);
  if (sr & (1u << 1)) {
    ++gE.underruns;
    c->out_late = c->out_late + 1;
    wr(gI2s0, kIsIntcr, 1u << 2);
  }
  if (sr & (1u << 17)) {
    ++gE.overruns;
    c->in_late = c->in_late + 1;
    wr(gI2s0, kIsIntcr, 1u << 18);
  }

  uint32_t fill = rd(gI2s0, kIsTxFifo) & 0x3f;
  if (gE.ticks > 4) {
    if (fill < gE.level[0] || !gE.level[0]) gE.level[0] = fill;
    if (fill > gE.level[1]) gE.level[1] = fill;
  }
  const uint64_t earliest = wire + fill;
  if (gE.n + 2 < earliest) {
    const uint64_t skip = earliest - gE.n;
    const uint64_t clear = skip < EVB10_AUDIO_RING_FRAMES ? skip : EVB10_AUDIO_RING_FRAMES;
    for (uint64_t i = 0; i < clear; ++i) {
      int16_t *f = gE.out + 2 * ((gE.n + i) % EVB10_AUDIO_RING_FRAMES);
      f[0] = f[1] = 0;
    }
    gE.n = earliest;
    ++gE.skippedEvents;
    c->out_skipped_frames = c->out_skipped_frames + static_cast<uint32_t>(skip);
  }

  const uint64_t target = wire + kFifoFrames;
  uint32_t outPeak = 0;
  const uint32_t route = c->out_holes;
  const bool feedI2s0 = (route == 0u) || ((route & 1u) != 0u);
  const bool feedI2s5 = (route == 0u) || ((route & 2u) != 0u);
  while (gE.n < target && (rd(gI2s0, kIsTxFifo) & 0x3f) < 31) {
    int16_t *f = gE.out + 2 * (gE.n % EVB10_AUDIO_RING_FRAMES);
    const int16_t l = f[0], r = f[1];
    f[0] = f[1] = 0;
    const uint32_t al = static_cast<uint32_t>(l < 0 ? -int32_t(l) : int32_t(l));
    const uint32_t ar = static_cast<uint32_t>(r < 0 ? -int32_t(r) : int32_t(r));
    if (al > outPeak) outPeak = al;
    if (ar > outPeak) outPeak = ar;
    const uint32_t word = (static_cast<uint32_t>(static_cast<uint16_t>(r)) << 16) |
                          static_cast<uint32_t>(static_cast<uint16_t>(l));
    wr(gI2s0, kIsTxdr, feedI2s0 ? word : 0u);
    if (gHdmiAudioActive && gI2s5 && (rd(gI2s5, kIsTxFifo) & 0x3f) < 31) {
      wr(gI2s5, kIsTxdr, feedI2s5 ? word : 0u);
    }
    ++gE.n;
    ++gE.pushed;
  }
  if (outPeak > c->out_peak) c->out_peak = outPeak;
  c->out_frames = gE.n;

  uint32_t inPeak = 0;
  while ((rd(gI2s0, kIsRxFifo) & 0x3f) > 0) {
    const uint32_t w = rd(gI2s0, kIsRxdr);
    const int32_t l = static_cast<int16_t>(w & 0xffff), rr = static_cast<int16_t>(w >> 16);
    const int32_t m = (l + rr) / 2;
    gE.in[gE.nIn % EVB10_AUDIO_RING_FRAMES] = static_cast<int16_t>(m);
    const uint32_t am = static_cast<uint32_t>(m < 0 ? -m : m);
    if (am > inPeak) inPeak = am;
    ++gE.nIn;
    ++gE.drained;
  }
  if (inPeak > c->in_peak) c->in_peak = inPeak;
  c->in_frames = gE.nIn;
  __atomic_store_n(&c->in_written, gE.nIn, __ATOMIC_RELEASE);
}

void engineLoop() {
  for (;;) {
    IOLockLock(gE.lock);
    while (!gE.want) IOLockSleep(gE.lock, const_cast<uint32_t *>(&gE.want), THREAD_UNINT);
    IOLockUnlock(gE.lock);
    if (!hardwareStart()) {
      IOSleep(1000);
      continue;
    }
    __atomic_store_n(&gE.hardware, 1u, __ATOMIC_RELEASE);
    __atomic_or_fetch(&gE.ctl->state, static_cast<uint32_t>(Evb10AudioHardwareOn), __ATOMIC_ACQ_REL);
    uint64_t last = 0, lingerUntil = 0;
    for (;;) {
      tick(last);
      const uint32_t want = __atomic_load_n(&gE.want, __ATOMIC_ACQUIRE);
      if (want) {
        lingerUntil = 0;
      } else if (!lingerUntil) {
        lingerUntil = nowMs() + gE.lingerMs;
      } else if (nowMs() >= lingerUntil) {
        break;
      }
      delay_for_interval_with_leeway(200, 0, 1000);
    }
    __atomic_store_n(&gE.hardware, 0u, __ATOMIC_RELEASE);
    __atomic_and_fetch(&gE.ctl->state, ~static_cast<uint32_t>(Evb10AudioHardwareOn), __ATOMIC_ACQ_REL);
    hardwareStop();
  }
}

void reporterMain(void *, wait_result_t) {
  uint32_t seenLoads = 0, seenWrites = 0;
  for (;;) {
    IOSleep(1000);
    const Evb10AudioDiag *d = reinterpret_cast<const Evb10AudioDiag *>(
        reinterpret_cast<const uint8_t *>(gE.ctl) + EVB10_AUDIO_DIAG_OFFSET);
    if (d->loads != seenLoads) {
      seenLoads = d->loads;
      printf("rk3588-audio: CoreAudio HAL loaded FireflyAudio.driver (loads=%u host_clock=%u Hz)\n",
             seenLoads, d->host_clock);
    }
    if (d->writes != seenWrites && (seenWrites == 0 || d->writes - seenWrites >= 200)) {
      seenWrites = d->writes;
      printf("rk3588-audio: HAL writes=%u frames=%u ahead=%d..%d mix_peak=%u out_frames=%llu underruns=%u\n",
             d->writes, d->frames_total, d->ahead_min, d->ahead_max, d->mix_peak,
             static_cast<unsigned long long>(gE.ctl->out_frames), gE.underruns);
    }
  }
}

IOMemoryDescriptor *audioMemory(uint32_t type) {
  if (!__atomic_load_n(&gE.serving, __ATOMIC_ACQUIRE)) return nullptr;
  IOMemoryDescriptor *m = (type == Evb10AudioMemoryControl) ? gE.control
                        : (type == Evb10AudioMemoryOutput)  ? gE.outRing
                        : (type == Evb10AudioMemoryInput)   ? gE.inRing
                        : nullptr;
  if (m) m->retain();
  return m;
}

void recomputeWantLocked() {
  uint32_t w = 0;
  if (gE.outClients > 0) w |= Evb10AudioOutputRunning;
  if (gE.inClients > 0)  w |= Evb10AudioInputRunning;
  gE.want = w;
  gE.ctl->state = (gE.ctl->state & Evb10AudioHardwareOn) | w;
  IOLockWakeup(gE.lock, const_cast<uint32_t *>(&gE.want), false);
}

IOReturn audioClientUpdate(uint32_t *clientMask, uint32_t selector) {
  if (!__atomic_load_n(&gE.serving, __ATOMIC_ACQUIRE) || !clientMask) return kIOReturnNotReady;
  IOLockLock(gE.lock);
  switch (selector) {
    case Evb10AudioStartOutput:
      if (!(*clientMask & Evb10AudioOutputRunning)) {
        *clientMask |= Evb10AudioOutputRunning;
        ++gE.outClients;
      }
      break;
    case Evb10AudioStopOutput:
      if (*clientMask & Evb10AudioOutputRunning) {
        *clientMask &= ~static_cast<uint32_t>(Evb10AudioOutputRunning);
        if (gE.outClients > 0) --gE.outClients;
      }
      break;
    case Evb10AudioStartInput:
      if (!(*clientMask & Evb10AudioInputRunning)) {
        *clientMask |= Evb10AudioInputRunning;
        ++gE.inClients;
      }
      break;
    case Evb10AudioStopInput:
      if (*clientMask & Evb10AudioInputRunning) {
        *clientMask &= ~static_cast<uint32_t>(Evb10AudioInputRunning);
        if (gE.inClients > 0) --gE.inClients;
      }
      break;
    default:
      IOLockUnlock(gE.lock);
      return kIOReturnBadArgument;
  }
  recomputeWantLocked();
  IOLockUnlock(gE.lock);

  if (selector == Evb10AudioStartOutput || selector == Evb10AudioStartInput) {
    for (unsigned i = 0; i < 400 && !__atomic_load_n(&gE.hardware, __ATOMIC_ACQUIRE); ++i) IOSleep(5);
    if (!__atomic_load_n(&gE.hardware, __ATOMIC_ACQUIRE)) return kIOReturnNotReady;
  }
  return kIOReturnSuccess;
}

void audioClientRelease(uint32_t *clientMask) {
  if (!__atomic_load_n(&gE.serving, __ATOMIC_ACQUIRE) || !clientMask || !*clientMask) return;
  IOLockLock(gE.lock);
  if (*clientMask & Evb10AudioOutputRunning) {
    if (gE.outClients > 0) --gE.outClients;
  }
  if (*clientMask & Evb10AudioInputRunning) {
    if (gE.inClients > 0) --gE.inClients;
  }
  *clientMask = 0;
  recomputeWantLocked();
  IOLockUnlock(gE.lock);
}

void audioWorkerMain(void *, wait_result_t) {
  gIoc = reinterpret_cast<volatile uint32_t *>(ml_io_map(kBusIocPhys, 0x1000));
  gCru = reinterpret_cast<volatile uint32_t *>(ml_io_map(kCruPhys, 0x1000));
  gPmu = reinterpret_cast<volatile uint32_t *>(ml_io_map(kPmuPhys, 0x400));
  gGrf = reinterpret_cast<volatile uint32_t *>(ml_io_map(kSysGrfPhys, 0x1000));
  if (!gIoc || !gCru || !gPmu || !gGrf) {
    printf("rk3588-audio: MMIO map failed\n");
    thread_terminate(current_thread());
    return;
  }
  if (!ensureAudioPowerDomain() || !startI2s0Mclk()) {
    thread_terminate(current_thread());
    return;
  }
  setupI2s0Pins();
  gI2s0 = reinterpret_cast<volatile uint32_t *>(ml_io_map(kI2s0Phys, 0x1000));
  if (!gI2s0) {
    printf("rk3588-audio: cannot map I2S0_8CH\n");
    thread_terminate(current_thread());
    return;
  }
  (void)gpioOpen();
  (void)probeCodecBuses();
  tryInitHdmiAudio();

  unsigned volume = 30;
  if (PE_parse_boot_argn("firefly-audio-vol", &volume, sizeof volume) && volume <= 33) gOutVolume = volume;

  gE.lock = IOLockAlloc();
  if (!gE.lock || !setupShared()) {
    printf("rk3588-audio: failed to allocate shared audio rings\n");
    thread_terminate(current_thread());
    return;
  }
  gE.service = OSTypeAlloc(Evb10Audio);
  if (!gE.service || !gE.service->init() ||
      !gE.service->attach(IOService::getResourceService()) ||
      !gE.service->start(IOService::getResourceService())) {
    printf("rk3588-audio: failed to start Evb10Audio IOService\n");
    thread_terminate(current_thread());
    return;
  }
  char grant[192] = "Core Audio Drive,coreaudiod,com.apple.audio.,audiomxd,mediaserverd,firefly-audio-b";
  PE_parse_boot_argn("firefly-audio-grant", grant, sizeof grant);
  gE.service->setProperty("NativeSandboxGrantProcess", grant);
  gE.service->setProperty("CodecPresent", gHasCodec);
  gE.service->setProperty("CodecBus", gCodecBusName);
  gE.service->setProperty("HdmiAudioActive", gHdmiAudioActive);
  __atomic_store_n(&gE.serving, 1u, __ATOMIC_RELEASE);
  gE.service->registerService();
  printf("rk3588-audio: service '%s' registered (codec=%s@%s hdmi=%s grant='%s')\n",
         EVB10_AUDIO_CLASS, gHasCodec ? "ES8388" : "none", gCodecBusName,
         gHdmiAudioActive ? "on" : "off", grant);

  thread_t reporter = nullptr;
  if (kernel_thread_start(reporterMain, nullptr, &reporter) == KERN_SUCCESS) {
    thread_set_thread_name(reporter, "rk3588-audio-log");
    thread_deallocate(reporter);
  }
  engineLoop();
}

}  // namespace

extern "C" void firefly_audio_start(void) {
  static bool started = false;
  if (started) return;
  unsigned disable = 0;
  if (PE_parse_boot_argn("firefly-no-audio", &disable, sizeof disable) && disable == 1) {
    printf("rk3588-audio: disabled by firefly-no-audio=1\n");
    return;
  }
  started = true;
  thread_t t = nullptr;
  if (kernel_thread_start_priority(audioWorkerMain, nullptr, 95, &t) == KERN_SUCCESS) {
    thread_set_thread_name(t, "rk3588-audio");
    thread_deallocate(t);
  } else {
    printf("rk3588-audio: failed to spawn priority-95 engine thread\n");
  }
}

#include "pauth.h"

#include <Uefi.h>
#include <Protocol/Rng.h>
#include <stddef.h>

#define SMCCC_VERSION 0x80000000u
#define TRNG_VERSION  0x84000050u

extern UINT64 firmware_el1_trial(void);
extern UINT32 firmware_smccc(UINT32 function);
extern UINT64 firmware_read32(UINTN address);
extern UINT64 firmware_write32(UINTN address, UINT32 data);
extern const unsigned char firmware_negative[], firmware_rejected[], firmware_unexpected[];
extern const unsigned char firmware_smc_site[];
extern const unsigned char firmware_read_site[], firmware_write_site[], firmware_mmio_fault[];

/* RK3588 TRNGv1 as described by the Rockchip Linux driver. */
#define TRNG_BASE 0xfe378000u
#define TRNG_CONTROL 0x00
#define TRNG_STATUS 0x04
#define TRNG_MODE 0x08
#define TRNG_INTERRUPT 0x14
#define TRNG_OUTPUT 0x20
#define TRNG_ID 0xf0
#define TRNG_EXPECTED_ID 0x46bc
#define TRNG_SEEDED (1u << 9)
#define TRNG_BUSY ((1u << 30) | (1u << 31))
#define TRNG_READY 1u

static struct pauth_config config;
static unsigned traps;
static EFI_SYSTEM_TABLE *firmware;

_Static_assert(offsetof(struct pauth_frame, pc) == 256, "EL1 frame offset mismatch");

static void print(CHAR16 *message)
{
    firmware->ConOut->OutputString(firmware->ConOut, message);
}

static void value(CHAR16 *label, UINT64 data)
{
    CHAR16 digits[] = L"0123456789abcdef";
    CHAR16 text[] = L"0x0000000000000000\r\n";
    for (unsigned i = 0; i < 16; ++i)
        text[17 - i] = digits[(data >> (4 * i)) & 15];
    print(label);
    print(text);
}

static void clear_keys(void)
{
    volatile UINT8 *p = (volatile UINT8 *)config.keys;
    for (UINTN i = 0; i < sizeof(config.keys); ++i)
        p[i] = 0;
}

static bool firmware_entropy(void)
{
    EFI_GUID protocol = EFI_RNG_PROTOCOL_GUID, raw = EFI_RNG_ALGORITHM_RAW;
    EFI_RNG_PROTOCOL *rng;
    EFI_STATUS status = firmware->BootServices->LocateProtocol(&protocol, NULL, (VOID **)&rng);
    value(L"PAC_EFI RNG LocateProtocol ", status);
    if (EFI_ERROR(status))
        return false;
    status = rng->GetRNG(rng, &raw, sizeof(config.keys), (UINT8 *)config.keys);
    value(L"PAC_EFI RNG raw ", status);
    return !EFI_ERROR(status);
}

static UINT64 read_trng(UINTN offset)
{
    return firmware_read32(TRNG_BASE + offset);
}

static bool write_trng(UINTN offset, UINT32 data)
{
    return firmware_write32(TRNG_BASE + offset, data) == 0;
}

static bool wait_trng(UINTN offset, UINT32 mask, UINT32 expected)
{
    for (unsigned i = 0; i < 100; ++i) {
        UINT64 data = read_trng(offset);
        if (data > UINT32_MAX)
            return false;
        if ((data & mask) == expected)
            return true;
        firmware->BootServices->Stall(100);
    }
    return false;
}

static bool read_trng_block(UINT32 *out, unsigned words)
{
    UINT64 pending = read_trng(TRNG_INTERRUPT);
    if (pending > UINT32_MAX || (pending & TRNG_READY))
        return false;
    if (!write_trng(TRNG_CONTROL, 1))
        return false;
    bool ok = wait_trng(TRNG_INTERRUPT, TRNG_READY, TRNG_READY);
    for (unsigned i = 0; ok && i < words; ++i) {
        UINT64 data = read_trng(TRNG_OUTPUT + 4 * i);
        ok = data <= UINT32_MAX;
        out[i] = (UINT32)data;
    }
    bool stopped = write_trng(TRNG_CONTROL, 0);
    bool cleared = write_trng(TRNG_INTERRUPT, TRNG_READY);
    return ok && stopped && cleared;
}

static bool rockchip_entropy(void)
{
    UINT64 identity = read_trng(TRNG_ID);
    value(L"PAC_EFI RK3588 TRNG id ", identity);
    if (identity != TRNG_EXPECTED_ID)
        return false;
    UINT64 control = read_trng(TRNG_CONTROL);
    value(L"PAC_EFI RK3588 TRNG control ", control);
    value(L"PAC_EFI RK3588 TRNG status ", read_trng(TRNG_STATUS));
    if (control != 0 || !wait_trng(TRNG_STATUS, TRNG_SEEDED | TRNG_BUSY, TRNG_SEEDED))
        return false;
    UINT64 mode = read_trng(TRNG_MODE);
    if (mode > UINT32_MAX || !write_trng(TRNG_MODE, (UINT32)mode | 8))
        return false;
    bool ok = true;
    for (unsigned i = 0; ok && i < PAUTH_KEY_COUNT; i += 2) {
        UINT32 words[8];
        unsigned count = PAUTH_KEY_COUNT - i > 1 ? 2 : 1;
        ok = read_trng_block(words, 4 * count);
        if (ok) {
            for (unsigned n = 0; n < count; ++n) {
                const UINT32 *p = words + 4 * n;
                config.keys[i + n].lo = p[0] | ((UINT64)p[1] << 32);
                config.keys[i + n].hi = p[2] | ((UINT64)p[3] << 32);
            }
        }
        volatile UINT32 *wipe = words;
        for (unsigned n = 0; n < 8; ++n)
            wipe[n] = 0;
    }
    bool restored = write_trng(TRNG_MODE, (UINT32)mode);
    value(L"PAC_EFI RK3588 TRNG reads ", ok && restored);
    return ok && restored;
}

static bool distinct_keys(void)
{
    unsigned nonzero = 0;
    for (unsigned k = 0; k < PAUTH_KEY_COUNT; ++k) {
        nonzero += (config.keys[k].lo | config.keys[k].hi) != 0;
        for (unsigned j = 0; j < k; ++j)
            if (config.keys[k].lo == config.keys[j].lo && config.keys[k].hi == config.keys[j].hi)
                return false;
    }
    return nonzero == PAUTH_KEY_COUNT;
}

void firmware_dispatch(struct pauth_frame *frame, UINT64 esr)
{
    static const UINT32 originals[] = {
        0xdac10020, 0xd503233f, 0xdac10029, 0xd73f0921,
        0xd50323bf, 0xdac11020, 0xdac10820, 0xdac11820,
    };
    UINT64 exception_class = esr >> 26;
    if (exception_class == 0x25 &&
        (frame->pc == (UINTN)firmware_read_site || frame->pc == (UINTN)firmware_write_site)) {
        frame->pc = (UINTN)firmware_mmio_fault;
        return;
    }
    if (exception_class == 0) {
        if (frame->pc == (UINTN)firmware_smc_site) {
            frame->x[0] = UINT32_MAX;
            frame->pc += 4;
            return;
        }
        UINT32 slot = *(const UINT32 *)frame->pc;
        if (slot < sizeof(originals) / sizeof(originals[0])) {
            enum pauth_result result = pauth_execute(&config, frame, originals[slot]);
            if (result == PAUTH_EXECUTED) {
                ++traps;
                return;
            }
            if (result == PAUTH_REJECTED && frame->pc == (UINTN)firmware_negative && traps == 7) {
                frame->pc = (UINTN)firmware_rejected;
                return;
            }
        }
    }
    frame->pc = (UINTN)firmware_unexpected;
}

EFI_STATUS EFIAPI ProbeMain(EFI_HANDLE image, EFI_SYSTEM_TABLE *system)
{
    (void)image;
    firmware = system;
    UINT64 el, tcr;
    __asm__ volatile("mrs %0, CurrentEL" : "=r"(el));
    value(L"PAC_EFI CurrentEL ", el >> 2);
    if (el != 4)
        return EFI_UNSUPPORTED;
    __asm__ volatile("mrs %0, TCR_EL1" : "=r"(tcr));
    value(L"PAC_EFI TCR_EL1 ", tcr);
    unsigned va_bits = 64 - (tcr & 63);
    if (va_bits < 32 || va_bits > 54)
        return EFI_UNSUPPORTED;
    config.va_bits = va_bits;
    config.tbi_data = (tcr >> 37) & 1;
    config.tbi_code = config.tbi_data && !((tcr >> 51) & 1);

    UINT32 smccc = firmware_smccc(SMCCC_VERSION);
    value(L"PAC_EFI SMCCC version ", smccc);
    if (smccc >= 0x10001u && smccc < 0x80000000u)
        value(L"PAC_EFI TRNG version ", firmware_smccc(TRNG_VERSION));

    bool entropy = firmware_entropy() && distinct_keys();
    if (!entropy) {
        clear_keys();
        entropy = rockchip_entropy() && distinct_keys();
        if (entropy)
            print(L"PAC_EFI RK3588 TRNG furnished keys\r\n");
    }
    if (!entropy) {
        clear_keys();
        print(L"PAC_EFI raw entropy unavailable, using public fixture keys\r\n");
        config.keys[PAUTH_IA] = (struct pauth_key){0x0706050403020100, 0x0f0e0d0c0b0a0908};
        config.keys[PAUTH_DA] = (struct pauth_key){0xf7f6f5f4f3f2f1f0, 0xfffefdfcfbfaf9f8};
    }
    UINT64 result = firmware_el1_trial();
    clear_keys();
    value(L"PAC_EFI completed traps ", traps);
    value(L"PAC_EFI EL1 result ", result);
    print(entropy ? L"PAC_EFI hardware entropy accepted\r\n" :
                    L"PAC_EFI diagnostic keys only\r\n");
    return result ? EFI_DEVICE_ERROR : EFI_SUCCESS;
}

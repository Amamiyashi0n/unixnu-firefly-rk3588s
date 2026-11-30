#include "pauth.h"
#include "PauthHandoff.h"
#include <stddef.h>

extern uint64_t firefly_early_el1_trial(void);
extern const unsigned char firefly_early_negative[], firefly_early_rejected[], firefly_early_unexpected[];

static struct pauth_config config;
static unsigned traps;

_Static_assert(offsetof(struct pauth_frame, pc) == 256, "EL1 frame offset mismatch");
_Static_assert(sizeof(config.keys) == FIREFLY_PAUTH_HANDOFF_WORDS * sizeof(uint64_t),
               "PAuth handoff size mismatch");

static void clear_keys(void)
{
    volatile unsigned char *bytes = (volatile unsigned char *)config.keys;
    for (unsigned i = 0; i < sizeof(config.keys); ++i)
        bytes[i] = 0;
}

void firefly_early_dispatch(struct pauth_frame *frame, uint64_t esr)
{
    static const uint32_t operations[] = {
        0xdac10020, 0xd503233f, 0xdac10029, 0xd73f0921,
        0xd50323bf, 0xdac11020, 0xdac10820, 0xdac11820,
    };

    if ((esr >> 26) == 0) {
        uint32_t slot = *(const uint32_t *)frame->pc;
        if (slot < sizeof(operations) / sizeof(operations[0])) {
            enum pauth_result result = pauth_execute(&config, frame, operations[slot]);
            if (result == PAUTH_EXECUTED) {
                ++traps;
                return;
            }
            if (result == PAUTH_REJECTED && frame->pc == (uintptr_t)firefly_early_negative && traps == 7) {
                frame->pc = (uintptr_t)firefly_early_rejected;
                return;
            }
        }
    }
    frame->pc = (uintptr_t)firefly_early_unexpected;
}

unsigned firefly_pauth_early_probe(void *boot_args)
{
    volatile uint64_t *handoff = (volatile uint64_t *)
        ((uintptr_t)boot_args + FIREFLY_PAUTH_BOOTARG_OFFSET);
    if (handoff[0] != FIREFLY_PAUTH_HANDOFF_MAGIC)
        return 3;
    handoff[0] = 0;
    bool valid = true;
    for (unsigned key = 0; key < PAUTH_KEY_COUNT; ++key) {
        uint64_t lo = handoff[1 + 2 * key], hi = handoff[2 + 2 * key];
        handoff[1 + 2 * key] = handoff[2 + 2 * key] = 0;
        config.keys[key] = (struct pauth_key){lo, hi};
        valid &= (lo | hi) != 0;
        for (unsigned i = 0; i < key; ++i)
            valid &= lo != config.keys[i].lo || hi != config.keys[i].hi;
    }
    uint64_t tcr;
    __asm__ volatile("mrs %0, TCR_EL1" : "=r"(tcr));
    config.va_bits = 64 - ((tcr >> 16) & 63);
    config.tbi_data = (tcr >> 38) & 1;
    config.tbi_code = config.tbi_data && !((tcr >> 52) & 1);
    unsigned result = 4;
    if (valid && config.va_bits >= 32 && config.va_bits <= 54)
        result = (unsigned)firefly_early_el1_trial();
    clear_keys();
    return result;
}

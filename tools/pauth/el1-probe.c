#include "pauth.h"

#include <stddef.h>

extern const uint32_t negative[];
_Noreturn void finish(unsigned code);

static const struct pauth_config config = {
    .keys = {
        [PAUTH_IA] = {0x0706050403020100, 0x0f0e0d0c0b0a0908},
        [PAUTH_DA] = {0xf7f6f5f4f3f2f1f0, 0xfffefdfcfbfaf9f8},
    },
    .va_bits = 48,
};

_Static_assert(offsetof(struct pauth_frame, pc) == 256, "EL1 frame offset mismatch");
static unsigned traps;

static bool check_presigned_lr(void)
{
    const uint32_t paciasp = 0xd503233f, autiasp = 0xd50323bf;
    const uint64_t target = 0xfffffe000981fd90, corrupt_bit = 1ull << 50;
    struct pauth_frame frame;
    frame.sp = 0xfffffecfc3c27f30;
    frame.pc = target;
    frame.x[30] = target;
    if (pauth_execute(&config, &frame, paciasp) != PAUTH_EXECUTED)
        return false;
    const uint64_t signed_lr = frame.x[30];
    frame.x[30] = target ^ corrupt_bit;
    if (pauth_execute(&config, &frame, paciasp) != PAUTH_EXECUTED ||
        frame.x[30] != (signed_lr ^ corrupt_bit))
        return false;
    return pauth_execute(&config, &frame, autiasp) == PAUTH_REJECTED;
}

void dispatch(struct pauth_frame *frame, uint64_t esr)
{
    static const uint32_t originals[] = {
        0xdac10020, 0xd503233f, 0xdac10029, 0xd73f0921,
        0xd50323bf, 0xdac11020, 0xdac10820, 0xdac11820,
    };
    if (esr >> 26)
        finish(2);
    uint32_t slot = *(const uint32_t *)frame->pc;
    if (slot >= sizeof(originals) / sizeof(originals[0]))
        finish(3);

    enum pauth_result result = pauth_execute(&config, frame, originals[slot]);
    if (slot == 5) {
        bool expected = frame->pc == (uintptr_t)negative && traps == 7;
        finish(expected && result == PAUTH_REJECTED && check_presigned_lr() ? 0 : 4);
    }
    if (result != PAUTH_EXECUTED)
        finish(5);
    ++traps;
}

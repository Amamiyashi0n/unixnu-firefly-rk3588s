#include "pauth.h"

#ifdef FIREFLY_XNU_SOFT_FAST
#define PAUTH_CIPHER(v, t, k) pauth_fast_pac((v), (t), (k))
#else
#define PAUTH_CIPHER(v, t, k) pauth_qarma5((v), (t), (k))
#endif

enum action { UNKNOWN, SIGN, AUTH, STRIP, GENERIC, BRANCH, CALL, RETURN };
enum operand { REG31 = 31, USE_SP, USE_ZERO };

struct instruction {
    enum action action;
    enum pauth_key_id key;
    unsigned target, modifier, source;
};

static struct instruction decode(uint32_t op)
{
    unsigned target = op & 31, rn = (op >> 5) & 31;
    unsigned field = (op >> 10) & 31;
    unsigned modifier = rn == REG31 ? USE_SP : rn;

    if ((op & 0xffffe000) == 0xdac10000 ||
        ((op & 0xffffc3e0) == 0xdac103e0 && field < 16)) {
        return (struct instruction){field & 4 ? AUTH : SIGN, field & 3, target,
                                    field & 8 ? USE_ZERO : modifier, 0};
    }
    if ((op & 0xfffffbe0) == 0xdac143e0)
        return (struct instruction){STRIP, field & 1 ? PAUTH_DA : PAUTH_IA, target, 0, 0};
    if ((op & 0xffe0fc00) == 0x9ac03000) {
        unsigned rm = (op >> 16) & 31;
        return (struct instruction){GENERIC, PAUTH_GA, target, rm == REG31 ? USE_SP : rm, rn};
    }
    if ((op & 0xffffff3f) == 0xd503211f) {
        unsigned hint = (op >> 6) & 3;
        return (struct instruction){hint & 2 ? AUTH : SIGN, hint & 1, 17, 16, 0};
    }
    if ((op & 0xffffff1f) == 0xd503231f) {
        unsigned hint = (op >> 5) & 7;
        return (struct instruction){hint & 4 ? AUTH : SIGN, (hint >> 1) & 1, 30,
                                    hint & 1 ? USE_SP : USE_ZERO, 0};
    }
    if (op == 0xd50320ff)
        return (struct instruction){STRIP, PAUTH_IA, 30, 0, 0};
    if ((op & 0xfffffbff) == 0xd65f0bff)
        return (struct instruction){RETURN, (op >> 10) & 1, 30, USE_SP, 0};

    uint32_t branch = op & 0xffdff800;
    if (branch == 0xd71f0800 || (branch == 0xd61f0800 && target == REG31)) {
        modifier = target == REG31 ? USE_SP : target;
        return (struct instruction){op & (1u << 21) ? CALL : BRANCH, (op >> 10) & 1, rn,
                                    branch == 0xd61f0800 ? USE_ZERO : modifier, 0};
    }
    return (struct instruction){UNKNOWN, PAUTH_IA, 0, 0, 0};
}

bool pauth_recognizes(uint32_t op)
{
    return decode(op).action != UNKNOWN;
}

static uint64_t get(const struct pauth_frame *frame, unsigned operand)
{
    if (operand < REG31)
        return frame->x[operand];
    return operand == USE_SP ? frame->sp : 0;
}

static uint64_t strip(uint64_t pointer, uint64_t mask)
{
    return pointer & (1ull << 55) ? pointer | mask : pointer & ~mask;
}

enum pauth_result pauth_execute(const struct pauth_config *config,
                                struct pauth_frame *frame, uint32_t op)
{
    struct instruction insn = decode(op);
    if (insn.action == UNKNOWN)
        return PAUTH_UNKNOWN;
    uint64_t pointer = get(frame, insn.target);
    uint64_t modifier = get(frame, insn.modifier);
    uint64_t next = frame->pc + 4;
    bool upper = config->upper_va_bits && (pointer & (1ull << 55));
    unsigned va_bits = upper ? config->upper_va_bits : config->va_bits;
    if (va_bits < 32 || va_bits > 54)
        return PAUTH_REJECTED;
    bool data = insn.key >= PAUTH_DA;
    bool ignore_top = upper ? (data ? config->upper_tbi_data : config->upper_tbi_code)
                            : (data ? config->tbi_data : config->tbi_code);
    uint64_t top = ignore_top ? 0x00ffffffffffffffull : UINT64_MAX;
    uint64_t extension = top & (UINT64_MAX << va_bits);
    uint64_t tag = extension & ~(1ull << 55);
    uint64_t original = strip(pointer, extension);
    uint64_t result = original;

    switch (insn.action) {
    case SIGN: {
        const uint64_t range_bit = 1ull << 55;
        const unsigned extension_bit = ignore_top ? 55 : 63;
        const uint64_t signing_input = pointer & (1ull << extension_bit)
            ? pointer | extension : pointer & ~extension;
        const uint64_t pac = PAUTH_CIPHER(signing_input, modifier, config->keys[insn.key]);
        /* FEAT_PAuth2 XORs into the incoming field, even for a tagged LR. */
        result = (pointer & ~extension) | (signing_input & range_bit) |
            ((pointer ^ pac) & tag);
        break;
    }
    case AUTH:
    case BRANCH:
    case CALL:
    case RETURN:
        if (((pointer ^ original ^ PAUTH_CIPHER(original, modifier, config->keys[insn.key])) & tag))
            return PAUTH_REJECTED;
        if (insn.action != AUTH) {
            if (original & 3)
                return PAUTH_REJECTED;
            if (insn.action == CALL)
                frame->x[30] = next;
            frame->pc = original;
            return PAUTH_EXECUTED;
        }
        break;
    case GENERIC:
        result = PAUTH_CIPHER(get(frame, insn.source), modifier, config->keys[PAUTH_GA]);
        result &= 0xffffffff00000000ull;
        break;
    case STRIP:
        break;
    case UNKNOWN:
        return PAUTH_UNKNOWN;
    }
    if (insn.target < REG31)
        frame->x[insn.target] = result;
    frame->pc = next;
    return PAUTH_EXECUTED;
}

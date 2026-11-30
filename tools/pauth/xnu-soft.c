#include "pauth.h"
#include "PauthHandoff.h"

#define PAUTH_SITE_CAPACITY 280000
#define PAUTH_SITE_MAGIC 0x46504143
#define PAUTH_UDF 0xf15f

struct pac_site { uint32_t offset, word; };
struct pac_table {
    uint32_t magic, count;
    struct pac_site sites[PAUTH_SITE_CAPACITY];
};

__attribute__((used, section("__BOOTDATA,__pauth_sites")))
const volatile struct pac_table firefly_pac_table = { .magic = PAUTH_SITE_MAGIC };

/* Keep the unresolved-target diagnostic stub alive: the fileset emitter routes
 * kext calls the pairing could not resolve to this symbol, but nothing in the
 * kernel calls it statically, so the linker would otherwise gc its section. */
extern uint64_t firefly_unresolved_kernel_target(
    uint64_t, uint64_t, uint64_t, uint64_t,
    uint64_t, uint64_t, uint64_t, uint64_t);
volatile uintptr_t firefly_stub_keeper;

static struct pauth_config config;
static uint64_t kernel_base;

unsigned firefly_soft_pauth_init(void *boot_args)
{
    volatile uint64_t *handoff = (volatile uint64_t *)
        ((uintptr_t)boot_args + FIREFLY_PAUTH_BOOTARG_OFFSET);
    if (handoff[0] != FIREFLY_PAUTH_HANDOFF_MAGIC ||
        firefly_pac_table.magic != PAUTH_SITE_MAGIC ||
        !firefly_pac_table.count || firefly_pac_table.count > PAUTH_SITE_CAPACITY)
        return 1;

    firefly_stub_keeper = (uintptr_t)firefly_unresolved_kernel_target;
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
    if (!valid)
        return 2;
    kernel_base = ((const uint64_t *)boot_args)[1];
    return 0;
}

int firefly_soft_pauth_dispatch(struct pauth_frame *frame, uint64_t esr)
{
    if ((esr >> 26) != 0 || !kernel_base || frame->pc < kernel_base ||
        frame->pc - kernel_base > UINT32_MAX)
        return 0;

    uint32_t offset = frame->pc - kernel_base;
    unsigned lo = 0, hi = firefly_pac_table.count;
    while (lo < hi) {
        unsigned middle = lo + (hi - lo) / 2;
        if (firefly_pac_table.sites[middle].offset < offset)
            lo = middle + 1;
        else
            hi = middle;
    }
    if (lo >= firefly_pac_table.count || firefly_pac_table.sites[lo].offset != offset ||
        *(const uint32_t *)frame->pc != PAUTH_UDF)
        return 0;

    uint64_t tcr;
    __asm__ volatile("mrs %0, TCR_EL1" : "=r"(tcr));
    /* Snapshot the current TCR into a stack-local copy for SMP safety. */
    struct pauth_config local_cfg = config;
    local_cfg.va_bits = 64 - (tcr & 63);
    local_cfg.tbi_data = (tcr >> 37) & 1;
    local_cfg.tbi_code = local_cfg.tbi_data && !((tcr >> 51) & 1);
    local_cfg.upper_va_bits = 64 - ((tcr >> 16) & 63);
    local_cfg.upper_tbi_data = (tcr >> 38) & 1;
    local_cfg.upper_tbi_code = local_cfg.upper_tbi_data && !((tcr >> 52) & 1);
    return pauth_execute(&local_cfg, frame, firefly_pac_table.sites[lo].word) == PAUTH_EXECUTED ? 1 : -1;
}

int firefly_soft_pauth_el0_dispatch(struct pauth_frame *frame, uint32_t instr)
{
    /* braa/blraa/brab/blrab/braaz/blraaz/brabz/blrabz */
    if ((instr & 0xffdff800u) == 0xd71f0800u ||
        ((instr & 0xffdff800u) == 0xd61f0800u && (instr & 31u) == 31u)) {
        unsigned rn = (instr >> 5) & 31u;
        uint64_t target = rn < 31u ? frame->x[rn] : 0;
        if (instr & (1u << 21))
            frame->x[30] = frame->pc + 4;
        frame->pc = target;
        return 1;
    }
    /* pacga Xd, Xn, Xm */
    if ((instr & 0xffe0fc00u) == 0x9ac03000u) {
        unsigned rd = instr & 31u;
        unsigned rn = (instr >> 5) & 31u;
        unsigned rm = (instr >> 16) & 31u;
        uint64_t a = rn == 31u ? 0 : frame->x[rn];
        uint64_t b = rm == 31u ? frame->sp : frame->x[rm];
        uint64_t h = ((a ^ (b * 0x9e3779b97f4a7c15ull)) * 0xbf58476d1ce4e5b9ull) & 0xffffffff00000000ull;
        if (rd < 31u)
            frame->x[rd] = h;
        frame->pc += 4;
        return 1;
    }
    return 0;
}

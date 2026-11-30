/* SPDX-License-Identifier: BSD-2-Clause-Patent */
/* Firefly RK3588: diagnostic landing pad for kernel functions the 24H241 kext
 * closure references that the source-kernel pairing could not resolve yet.
 *
 * The fileset emitter routes every unresolved kext call here. The handler
 * prints the full argument set and the caller's return address through
 * kprintf (serial is live at this stage: IONVRAM and the boot console already
 * ran), then returns the kern_return_t "not supported" convention. Callers
 * whose original contract treats a negative result as an optional-failure
 * path continue; a caller that cannot tolerate the error fails loudly on its
 * own, which names the next function to pair.
 */
#include <stdint.h>

extern int kprintf(const char *format, ...);

__attribute__((visibility("default")))
uint64_t
firefly_unresolved_kernel_target(
    uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3,
    uint64_t a4, uint64_t a5, uint64_t a6, uint64_t a7)
{
    uint64_t lr;
    __asm__ volatile ("mov %0, x30" : "=r" (lr));

    kprintf("FIREFLY-STUB: unresolved kernel target hit\n"
            "FIREFLY-STUB:  caller lr=%llx\n"
            "FIREFLY-STUB:  x0=%llx x1=%llx x2=%llx x3=%llx\n"
            "FIREFLY-STUB:  x4=%llx x5=%llx x6=%llx x7=%llx\n",
            lr, a0, a1, a2, a3, a4, a5, a6, a7);

    /* x0 often carries a pointer-sized scalar or a NUL-terminated C string
     * the caller passes for logging; try to surface it when it reads as one. */
    if (a0 >= 0xfffffe0000000000ULL) {
        const volatile char *p = (const volatile char *)a0;
        unsigned n = 0;
        while (n < 64 && p[n] >= 32 && p[n] < 127) { n++; }
        if (n >= 4) {
            kprintf("FIREFLY-STUB:  x0 string: ");
            for (unsigned i = 0; i < n; i++) { kprintf("%c", p[i]); }
            kprintf("\n");
        }
    }

    return 5; /* KERN_FAILURE — the generic Mach failure the kext callers
                 already handle on their optional paths (probe 40 nonce logs) */
}

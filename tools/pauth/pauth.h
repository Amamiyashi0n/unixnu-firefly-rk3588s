#ifndef FIREFLY_PAUTH_H
#define FIREFLY_PAUTH_H

#include <stdbool.h>
#include <stdint.h>

struct pauth_key { uint64_t lo, hi; };

enum pauth_key_id { PAUTH_IA, PAUTH_IB, PAUTH_DA, PAUTH_DB, PAUTH_GA, PAUTH_KEY_COUNT };

struct pauth_config {
    struct pauth_key keys[PAUTH_KEY_COUNT];
    unsigned va_bits;
    bool tbi_code, tbi_data;
    unsigned upper_va_bits;
    bool upper_tbi_code, upper_tbi_data;
};

struct pauth_frame {
    uint64_t x[31], sp, pc;
};

enum pauth_result { PAUTH_UNKNOWN, PAUTH_EXECUTED, PAUTH_REJECTED };

uint64_t pauth_qarma5(uint64_t value, uint64_t tweak, struct pauth_key key);
bool pauth_recognizes(uint32_t op);
enum pauth_result pauth_execute(const struct pauth_config *config,
                                struct pauth_frame *frame, uint32_t op);

#endif

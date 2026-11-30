#define _GNU_SOURCE
#include "pauth.h"

#include <sched.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/random.h>
#include <sys/wait.h>
#include <ucontext.h>
#include <unistd.h>

extern const uint32_t fixture_begin[], fixture_end[];
extern const uint32_t fixture_data[], fixture_branch[], fixture_authenticated_return[];
extern const uint32_t fixture_authenticated_zero_branch[], fixture_tampered_pointer[];
extern const uint32_t fixture_tampered_branch[], fixture_generic[], fixture_strip[];

static struct pauth_config config = {.va_bits = 48};
static uint32_t originals[256];
static unsigned count;
static uint32_t *code;
static size_t size;
static volatile sig_atomic_t traps;

static void handle(int sig, siginfo_t *info, void *context)
{
    ucontext_t *uc = context;
    uintptr_t pc = uc->uc_mcontext.pc;
    (void)sig;
    if (info->si_code != ILL_ILLOPC || pc < (uintptr_t)code ||
        pc >= (uintptr_t)code + size || (pc & 3))
        _exit(87);
    uint32_t slot = *(const uint32_t *)pc;
    if (slot >= count)
        _exit(87);

    struct pauth_frame frame = {.sp = uc->uc_mcontext.sp, .pc = pc};
    for (unsigned i = 0; i < 31; ++i)
        frame.x[i] = uc->uc_mcontext.regs[i];
    enum pauth_result result = pauth_execute(&config, &frame, originals[slot]);
    if (result != PAUTH_EXECUTED)
        _exit(result == PAUTH_REJECTED ? 86 : 87);
    for (unsigned i = 0; i < 31; ++i)
        uc->uc_mcontext.regs[i] = frame.x[i];
    uc->uc_mcontext.pc = frame.pc;
    ++traps;
}

static uint64_t run(const uint32_t *operation, uint64_t a, uint64_t b)
{
    size_t offset = (uintptr_t)operation - (uintptr_t)fixture_begin;
    uint64_t (*function)(uint64_t, uint64_t) = (void *)((uintptr_t)code + offset);
    return function(a, b);
}

static bool rejected(const uint32_t *operation)
{
    pid_t child = fork();
    if (!child) {
        run(operation, 0x1234, 0x5678);
        _exit(88);
    }
    int status;
    return child > 0 && waitpid(child, &status, 0) == child &&
           WIFEXITED(status) && WEXITSTATUS(status) == 86;
}

int main(void)
{
    if (getrandom(config.keys, sizeof(config.keys), 0) != sizeof(config.keys)) {
        perror("getrandom");
        return 1;
    }
    size = (uintptr_t)fixture_end - (uintptr_t)fixture_begin;
    code = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (code == MAP_FAILED) {
        perror("mmap");
        return 1;
    }
    memcpy(code, fixture_begin, size);
    for (size_t i = 0; i < size / sizeof(*code); ++i) {
        if (pauth_recognizes(code[i])) {
            if (count >= sizeof(originals) / sizeof(originals[0]))
                return 1;
            originals[count] = code[i];
            code[i] = count++;  /* A64 UDF imm16. */
        }
    }
    if (count != 17) {
        fprintf(stderr, "expected 17 rewritten instructions, got %u\n", count);
        return 1;
    }
    __builtin___clear_cache((char *)code, (char *)code + size);
    if (mprotect(code, size, PROT_READ | PROT_EXEC)) {
        perror("mprotect");
        return 1;
    }
    struct sigaction action = {.sa_sigaction = handle, .sa_flags = SA_SIGINFO};
    if (sigaction(SIGILL, &action, NULL)) {
        perror("sigaction");
        return 1;
    }

    uint64_t mask = 0xffffffff00000000ull;
    uint64_t expected = pauth_qarma5(44, 12, config.keys[PAUTH_GA]) & mask;
    bool valid = run(fixture_data, 0, 19) == 0 &&
                 run(fixture_data, 0x1234, 19) == 0x1234 &&
                 run(fixture_branch, 0, 60) == 42 &&
                 run(fixture_authenticated_return, 0, 0) == 81 &&
                 run(fixture_authenticated_zero_branch, 0, 0) == 17 &&
                 run(fixture_strip, 0x1234, 11) == 0x1234 &&
                 run(fixture_generic, 44, 12) == expected &&
                 traps == 15;
    bool bad_data = rejected(fixture_tampered_pointer);
    bool bad_branch = rejected(fixture_tampered_branch);
    printf("core=%d rewritten=%u completed_traps=%d valid=%d bad_data_rejected=%d bad_branch_rejected=%d\n",
           sched_getcpu(), count, traps, valid, bad_data, bad_branch);
    return !(valid && bad_data && bad_branch);
}

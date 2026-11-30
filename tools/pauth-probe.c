/* Run on Firefly's stock Linux to check the PAC gate before any arm64e boot. */
#define _GNU_SOURCE
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/auxv.h>

int main(void) {
    unsigned long hwcap = getauxval(AT_HWCAP);
    printf("HWCAP=0x%lx PACA=%lu PACG=%lu\n", hwcap,
           (hwcap >> 30) & 1UL, (hwcap >> 31) & 1UL);
    for (int cpu = 0; cpu < 8; ++cpu) {
        cpu_set_t mask;
        CPU_ZERO(&mask);
        CPU_SET(cpu, &mask);
        if (sched_setaffinity(0, sizeof(mask), &mask) != 0) {
            perror("sched_setaffinity");
            return 2;
        }
        uint64_t isar1;
        __asm__ volatile("mrs %0, ID_AA64ISAR1_EL1" : "=r"(isar1));
        printf("cpu%d ID_AA64ISAR1_EL1=0x%016llx APA=%llu API=%llu GPA=%llu GPI=%llu\n",
               cpu, (unsigned long long)isar1,
               (unsigned long long)((isar1 >> 4) & 15),
               (unsigned long long)((isar1 >> 8) & 15),
               (unsigned long long)((isar1 >> 24) & 15),
               (unsigned long long)((isar1 >> 28) & 15));
    }
    return 0;
}

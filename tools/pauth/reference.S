/* Run at EL1 on the QEMU QARMA5 CPU and return the comparison status. */
.arch armv8.3-a
.text
.global _start
_start:
    ldr x0, =0x40040000
    mov sp, x0
    mov x0, #16
    movk x0, #16, lsl #16
    msr tcr_el1, x0
    mrs x0, sctlr_el1
    orr x0, x0, #(1 << 31)
    msr sctlr_el1, x0
    isb

    /* Public fixed vectors for the reference comparison only. */
    ldr x19, =0x0706050403020100
    ldr x20, =0x0f0e0d0c0b0a0908
    msr APGAKeyLo_EL1, x19
    msr APGAKeyHi_EL1, x20
    isb
    ldr x21, =0x0123456789abcdef
    ldr x22, =0x34838fa87143de45
    ldr x23, =0x9e3779b97f4a7c15
    mov x24, #256
1:
    pacga x25, x21, x22
    mov x0, x21
    mov x1, x22
    mov x2, x19
    mov x3, x20
    bl pauth_qarma5
    and x0, x0, #0xffffffff00000000
    cmp x0, x25
    b.ne 2f
    eor x21, x22, x21, ror #9
    add x22, x22, x23
    subs x24, x24, #1
    b.ne 1b
    mov x1, #0
    b 3f
2:
    mov x1, #1
3:
    mov x2, #0x20000
    add x2, x2, #0x26
    stp x2, x1, [sp, #-16]!
    mov x0, #0x20
    mov x1, sp
    hlt #0xf000

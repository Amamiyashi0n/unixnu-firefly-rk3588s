/* Temporarily install the probe's vectors at EL1, then restore firmware state. */
.arch armv8-a
.text
.macro install_vectors
    stp x19, x20, [sp, #-32]!
    stp x21, x30, [sp, #16]
    mov x21, sp
    mrs x19, vbar_el1
    mrs x20, daif
    msr daifset, #0xf
    adr x4, vectors
    msr vbar_el1, x4
    isb
.endm

.global firmware_smccc
firmware_smccc:
    install_vectors
    mov x1, #0
    mov x2, #0
    mov x3, #0
.global firmware_smc_site
firmware_smc_site:
    smc #0
    b restore

.global firmware_read32
firmware_read32:
    install_vectors
.global firmware_read_site
firmware_read_site:
    ldr w0, [x0]
    b restore

.global firmware_write32
firmware_write32:
    install_vectors
.global firmware_write_site
firmware_write_site:
    str w1, [x0]
    dsb sy
    mov x0, #0
    b restore

.global firmware_el1_trial
firmware_el1_trial:
    install_vectors
    bl trial
    cmp x0, #42
    b.ne failure
    bl roundtrip
    cbnz x0, failure
    adr x0, firmware_negative
    mov x1, #0x4321
    udf #0
    eor x0, x0, #(1 << 54)
.global firmware_negative
firmware_negative:
    udf #5
failure:
    mov x0, #1
    b restore

.global firmware_rejected
firmware_rejected:
    mov x0, #0
    b restore

.global firmware_unexpected
firmware_unexpected:
    mov x0, #2
    b restore

.global firmware_mmio_fault
firmware_mmio_fault:
    mov x0, #-1
restore:
    mov sp, x21
    msr vbar_el1, x19
    isb
    msr daif, x20
    ldp x21, x30, [sp, #16]
    ldp x19, x20, [sp], #32
    ret

trial:
    udf #1                       /* PACIASP */
    stp x29, x30, [sp, #-16]!
    adr x9, target
    mov x1, #0x4321
    udf #2                       /* PACIA x9, x1 */
    udf #3                       /* BLRAA x9, x1 */
    ldp x29, x30, [sp], #16
    udf #4                       /* AUTIASP */
    ret
target:
    mov x0, #42
    ret
roundtrip:
    mov x0, #0
    mov x1, #0x1234
    udf #6                       /* PACDA x0, x1 */
    udf #7                       /* AUTDA x0, x1 */
    ret

.balign 2048
vectors:
    b synchronous                /* current EL with SP0 */
    .space 0x200 - 4
    b synchronous                /* current EL with SPx */
    .space 0x600 - 4

synchronous:
    /* struct pauth_frame occupies 264 bytes, rounded up for SP alignment. */
    sub sp, sp, #272
    stp x0, x1, [sp, #0]
    stp x2, x3, [sp, #16]
    stp x4, x5, [sp, #32]
    stp x6, x7, [sp, #48]
    stp x8, x9, [sp, #64]
    stp x10, x11, [sp, #80]
    stp x12, x13, [sp, #96]
    stp x14, x15, [sp, #112]
    stp x16, x17, [sp, #128]
    stp x18, x19, [sp, #144]
    stp x20, x21, [sp, #160]
    stp x22, x23, [sp, #176]
    stp x24, x25, [sp, #192]
    stp x26, x27, [sp, #208]
    stp x28, x29, [sp, #224]
    add x1, sp, #272
    stp x30, x1, [sp, #240]
    mrs x2, elr_el1
    str x2, [sp, #256]
    mrs x1, esr_el1
    mov x0, sp
    bl firmware_dispatch
    ldr x2, [sp, #256]
    msr elr_el1, x2
    ldr x30, [sp, #240]
    ldp x28, x29, [sp, #224]
    ldp x26, x27, [sp, #208]
    ldp x24, x25, [sp, #192]
    ldp x22, x23, [sp, #176]
    ldp x20, x21, [sp, #160]
    ldp x18, x19, [sp, #144]
    ldp x16, x17, [sp, #128]
    ldp x14, x15, [sp, #112]
    ldp x12, x13, [sp, #96]
    ldp x10, x11, [sp, #80]
    ldp x8, x9, [sp, #64]
    ldp x6, x7, [sp, #48]
    ldp x4, x5, [sp, #32]
    ldp x2, x3, [sp, #16]
    ldp x0, x1, [sp, #0]
    add sp, sp, #272
    eret

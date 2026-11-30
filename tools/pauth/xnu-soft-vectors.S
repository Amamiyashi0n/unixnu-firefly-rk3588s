/* The two synchronous kernel vectors enter here before the XNU frame is built. */
.text
.macro restore_frame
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
.endm

.globl _firefly_soft_pauth_vector
_firefly_soft_pauth_vector:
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
    mrs x2, spsr_el1
    tbnz x2, #0, 1f
    mrs x1, sp_el0
    b 2f
1:
    add x1, sp, #272
2:
    stp x30, x1, [sp, #240]
    mrs x2, elr_el1
    str x2, [sp, #256]
    mrs x1, esr_el1
    mov x0, sp
    bl _firefly_soft_pauth_dispatch
    cmp w0, #1
    b.eq completed
    cbnz w0, failure
    mrs x2, spsr_el1
    tbnz x2, #0, original_sp1
    restore_frame
    b _firefly_pauth_original_sp0
original_sp1:
    restore_frame
    b _firefly_pauth_original_sp1
completed:
    ldr x2, [sp, #256]
    msr elr_el1, x2
    restore_frame
    eret
failure:
    brk #0xfa
    b .

.globl _firefly_soft_pauth_el0_vector
_firefly_soft_pauth_el0_vector:
    sub sp, sp, #32
    stp x0, x1, [sp, #0]
    stp x2, x3, [sp, #16]
    mrs x0, esr_el1
    lsr x0, x0, #26
    cbnz x0, el0_bail_fast
    mrs x1, elr_el1
    tst x1, #3
    b.ne el0_bail_fast
    at s1e0r, x1
    isb
    mrs x2, par_el1
    tbnz x2, #0, el0_bail_fast
    ldtr w0, [x1]
    /* Fast case 1: retaa (0xd65f0bff) / retab (0xd65f0fff) */
    and w2, w0, #0xfffffbff
    movz w3, #0x0bff
    movk w3, #0xd65f, lsl #16
    cmp w2, w3
    b.ne el0_check_pac
    msr elr_el1, x30
    ldp x2, x3, [sp, #16]
    ldp x0, x1, [sp, #0]
    add sp, sp, #32
    eret
el0_check_pac:
    /* Fast case 2a: (w0 & 0xffffe000) == 0xdac10000 */
    and w2, w0, #0xffffe000
    movz w3, #0x0000
    movk w3, #0xdac1, lsl #16
    cmp w2, w3
    b.eq el0_skip4
    /* Fast case 2b: (w0 & 0xfffffbe0) == 0xdac143e0 (xpaci/xpacd) */
    bic w2, w0, #0x1f
    bic w2, w2, #0x400
    movz w3, #0x43e0
    movk w3, #0xdac1, lsl #16
    cmp w2, w3
    b.eq el0_skip4
    /* Fast case 2c: (w0 & 0xffffc3e0) == 0xdac103e0 && ((w0 >> 10) & 31) < 16 */
    bic w2, w0, #0x1f
    bic w2, w2, #0x3c00
    movz w3, #0x03e0
    movk w3, #0xdac1, lsl #16
    cmp w2, w3
    b.ne el0_check_full
    ubfx w2, w0, #10, #5
    cmp w2, #16
    b.lo el0_skip4
el0_check_full:
    ldp x2, x3, [sp, #16]
    ldp x0, x1, [sp, #0]
    add sp, sp, #32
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
    mrs x1, sp_el0
    stp x30, x1, [sp, #240]
    mrs x2, elr_el1
    str x2, [sp, #256]
    ldtr w1, [x2]
    mov x0, sp
    bl _firefly_soft_pauth_el0_dispatch
    cbz w0, el0_bail_full
    ldr x2, [sp, #256]
    msr elr_el1, x2
    restore_frame
    eret
el0_bail_full:
    restore_frame
    b _firefly_pauth_original_el0
el0_skip4:
    add x1, x1, #4
    msr elr_el1, x1
    ldp x2, x3, [sp, #16]
    ldp x0, x1, [sp, #0]
    add sp, sp, #32
    eret
el0_bail_fast:
    ldp x2, x3, [sp, #16]
    ldp x0, x1, [sp, #0]
    add sp, sp, #32
    b _firefly_pauth_original_el0

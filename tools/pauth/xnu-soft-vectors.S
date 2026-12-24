/* Fast-path synchronous vectors for Firefly Sequoia software PAuth. */
.text
.p2align 4

/* Compute pauth_fast_pac(val=x4, tweak=x5, key_ptr=x2) -> result in x4, clobbers x2, x3, x5 */
.macro fast_pac_calc
    ldp x2, x3, [x2]
    eor x4, x4, x2
    movz x2, #0x7c15
    movk x2, #0x7f4a, lsl #16
    movk x2, #0x79b9, lsl #32
    movk x2, #0x9e37, lsl #48
    mul x5, x5, x2
    add x4, x4, x5
    eor x4, x4, x4, lsr #30
    orr x3, x3, #1
    mul x4, x4, x3
    eor x4, x4, x4, lsr #27
    movz x2, #0x11eb
    movk x2, #0x1331, lsl #16
    movk x2, #0x49bb, lsl #32
    movk x2, #0x94d0, lsl #48
    mul x4, x4, x2
    eor x4, x4, x4, lsr #31
.endm

.macro restore_fast6
    ldp x4, x5, [sp, #32]
    ldp x2, x3, [sp, #16]
    ldp x0, x1, [sp, #0]
    add sp, sp, #64
.endm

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
    sub sp, sp, #64
    stp x0, x1, [sp, #0]
    stp x2, x3, [sp, #16]
    stp x4, x5, [sp, #32]
    mrs x0, esr_el1
    lsr x2, x0, #26
    cbnz x2, Lel1_bail_fast
    mrs x1, elr_el1
    adrp x2, _firefly_kernel_base@page
    ldr x2, [x2, _firefly_kernel_base@pageoff]
    cbz x2, Lel1_bail_fast
    sub x3, x1, x2
    lsr x3, x3, #32
    cbnz x3, Lel1_bail_fast
    ldr w2, [x1]
    movz w3, #0xe800
    sub w3, w2, w3
    cmp w3, #2048
    b.hs Lel1_check_legacy_udf
    adrp x4, _firefly_pac_palette@page
    add x4, x4, _firefly_pac_palette@pageoff
    ldr w0, [x4, w3, uxtw #2]
    cbz w0, Lel1_bail_fast

    /* Check TCR_EL1 upper VA geometry for kernel-pointer fast paths: T1SZ in 10..32 and TBI1 == 0 */
    mrs x3, tcr_el1
    tbnz x3, #38, Lel1_slow_c
    ubfx x4, x3, #16, #6
    sub x5, x4, #10
    cmp x5, #22
    b.hi Lel1_slow_c
    mov x5, #64
    sub x4, x5, x4
    mov x3, #-1
    lsl x3, x3, x4              /* x3 = extension mask (UINT64_MAX << upper_va_bits) */

    /* Fast Op 1: autda x16, x17 (0xdac11a30) - 57,732 sites */
    movz w4, #0x1a30
    movk w4, #0xdac1, lsl #16
    cmp w0, w4
    b.eq Lfast_autda_16_17

    /* Fast Op 2: pacibsp (0xd503237f) - 47,226 sites */
    movz w4, #0x237f
    movk w4, #0xd503, lsl #16
    cmp w0, w4
    b.eq Lfast_pacibsp

    /* Fast Op 3: retab (0xd65f0fff) - 39,030 sites */
    movz w4, #0x0fff
    movk w4, #0xd65f, lsl #16
    cmp w0, w4
    b.eq Lfast_retab

    /* Fast Op 4: blraa x8, x17 (0xd73f0911) - 38,770 sites */
    movz w4, #0x0911
    movk w4, #0xd73f, lsl #16
    cmp w0, w4
    b.eq Lfast_blraa_8_17

    /* Fast Op 5: xpacd x17 (0xdac147f1) - 25,498 sites */
    movz w4, #0x47f1
    movk w4, #0xdac1, lsl #16
    cmp w0, w4
    b.eq Lfast_xpacd_17

    /* Fast Op 6: blraa x9, x17 (0xd73f0931) - 19,202 sites */
    movz w4, #0x0931
    movk w4, #0xd73f, lsl #16
    cmp w0, w4
    b.eq Lfast_blraa_9_17

    /* Fast Op 7: autibsp (0xd50323ff) - 11,727 sites */
    movz w4, #0x23ff
    movk w4, #0xd503, lsl #16
    cmp w0, w4
    b.eq Lfast_autibsp

    /* Fast Op 8: pacda x16, x17 (0xdac10a30) - 8,853 sites */
    movz w4, #0x0a30
    movk w4, #0xdac1, lsl #16
    cmp w0, w4
    b.eq Lfast_pacda_16_17

    /* Fast Op 9: pacia x16, x17 (0xdac10230) - 5,652 sites */
    movz w4, #0x0230
    movk w4, #0xdac1, lsl #16
    cmp w0, w4
    b.eq Lfast_pacia_16_17

    /* Fast Op 10: braa x16, x17 (0xd71f0a11) - 4,273 sites */
    movz w4, #0x0a11
    movk w4, #0xd71f, lsl #16
    cmp w0, w4
    b.eq Lfast_braa_16_17

    /* Fast Op 11: blraa x8, x16 (0xd73f0910) - 3,105 sites */
    movz w4, #0x0910
    movk w4, #0xd73f, lsl #16
    cmp w0, w4
    b.eq Lfast_blraa_8_16

    b Lel1_slow_c

Lfast_xpacd_17:
    tbz x17, #55, Lel1_slow_c
    orr x17, x17, x3
    add x1, x1, #4
    msr elr_el1, x1
    restore_fast6
    eret

Lfast_pacibsp:
    tbz x30, #55, Lel1_slow_c
    tbz x30, #63, Lel1_slow_c
    mrs x5, spsr_el1
    tbnz x5, #0, 1f
    mrs x5, sp_el0
    b 2f
1:  add x5, sp, #64
2:  orr x4, x30, x3             /* signing_input = x30 | ext */
    mov x0, x3                  /* save ext in x0 */
    adrp x2, _firefly_pauth_cfg@page
    add x2, x2, _firefly_pauth_cfg@pageoff
    add x2, x2, #16             /* PAUTH_IB = key[1] */
    fast_pac_calc               /* x4 = pac */
    eor x4, x4, x30
    mov x2, #(1 << 55)
    bic x3, x0, x2              /* tag = ext & ~(1 << 55) */
    and x4, x4, x3
    bic x30, x30, x0
    orr x30, x30, x2
    orr x30, x30, x4
    add x1, x1, #4
    msr elr_el1, x1
    restore_fast6
    eret

Lfast_retab:
    tbz x30, #55, Lel1_slow_c
    mrs x5, spsr_el1
    tbnz x5, #0, 1f
    mrs x5, sp_el0
    b 2f
1:  add x5, sp, #64
2:  orr x4, x30, x3             /* original = x30 | ext */
    tst x4, #3
    b.ne Lel1_fail_fast
    mov x0, x3                  /* ext */
    mov x1, x4                  /* save original as new ELR */
    adrp x2, _firefly_pauth_cfg@page
    add x2, x2, _firefly_pauth_cfg@pageoff
    add x2, x2, #16             /* PAUTH_IB */
    fast_pac_calc               /* x4 = pac */
    eor x4, x4, x30
    eor x4, x4, x1
    mov x2, #(1 << 55)
    bic x3, x0, x2              /* tag */
    tst x4, x3
    b.ne Lel1_fail_fast
    msr elr_el1, x1
    restore_fast6
    eret

Lfast_autibsp:
    tbz x30, #55, Lel1_slow_c
    mrs x5, spsr_el1
    tbnz x5, #0, 1f
    mrs x5, sp_el0
    b 2f
1:  add x5, sp, #64
2:  orr x4, x30, x3             /* original */
    mov x0, x3                  /* ext */
    adrp x2, _firefly_pauth_cfg@page
    add x2, x2, _firefly_pauth_cfg@pageoff
    add x2, x2, #16             /* PAUTH_IB */
    fast_pac_calc
    orr x3, x30, x0             /* original */
    eor x4, x4, x30
    eor x4, x4, x3
    mov x2, #(1 << 55)
    bic x2, x0, x2              /* tag */
    tst x4, x2
    b.ne Lel1_fail_fast
    mov x30, x3
    add x1, x1, #4
    msr elr_el1, x1
    restore_fast6
    eret

Lfast_autda_16_17:
    tbz x16, #55, Lel1_slow_c
    orr x4, x16, x3             /* original */
    mov x5, x17
    mov x0, x3                  /* ext */
    adrp x2, _firefly_pauth_cfg@page
    add x2, x2, _firefly_pauth_cfg@pageoff
    add x2, x2, #32             /* PAUTH_DA = key[2] */
    fast_pac_calc
    orr x3, x16, x0             /* original */
    eor x4, x4, x16
    eor x4, x4, x3
    mov x2, #(1 << 55)
    bic x2, x0, x2
    tst x4, x2
    b.ne Lel1_fail_fast
    mov x16, x3
    add x1, x1, #4
    msr elr_el1, x1
    restore_fast6
    eret

Lfast_pacda_16_17:
    tbz x16, #55, Lel1_slow_c
    tbz x16, #63, Lel1_slow_c
    orr x4, x16, x3
    mov x5, x17
    mov x0, x3
    adrp x2, _firefly_pauth_cfg@page
    add x2, x2, _firefly_pauth_cfg@pageoff
    add x2, x2, #32             /* PAUTH_DA */
    fast_pac_calc
    eor x4, x4, x16
    mov x2, #(1 << 55)
    bic x3, x0, x2
    and x4, x4, x3
    bic x16, x16, x0
    orr x16, x16, x2
    orr x16, x16, x4
    add x1, x1, #4
    msr elr_el1, x1
    restore_fast6
    eret

Lfast_pacia_16_17:
    tbz x16, #55, Lel1_slow_c
    tbz x16, #63, Lel1_slow_c
    orr x4, x16, x3
    mov x5, x17
    mov x0, x3
    adrp x2, _firefly_pauth_cfg@page
    add x2, x2, _firefly_pauth_cfg@pageoff /* PAUTH_IA = key[0] */
    fast_pac_calc
    eor x4, x4, x16
    mov x2, #(1 << 55)
    bic x3, x0, x2
    and x4, x4, x3
    bic x16, x16, x0
    orr x16, x16, x2
    orr x16, x16, x4
    add x1, x1, #4
    msr elr_el1, x1
    restore_fast6
    eret

Lfast_blraa_8_17:
    tbz x8, #55, Lel1_slow_c
    mov x5, x17
    orr x4, x8, x3
    b Lfast_blraa_common_8

Lfast_blraa_8_16:
    tbz x8, #55, Lel1_slow_c
    mov x5, x16
    orr x4, x8, x3
Lfast_blraa_common_8:
    tst x4, #3
    b.ne Lel1_fail_fast
    mov x0, x3
    adrp x2, _firefly_pauth_cfg@page
    add x2, x2, _firefly_pauth_cfg@pageoff /* PAUTH_IA */
    fast_pac_calc
    orr x3, x8, x0              /* original */
    eor x4, x4, x8
    eor x4, x4, x3
    mov x2, #(1 << 55)
    bic x2, x0, x2
    tst x4, x2
    b.ne Lel1_fail_fast
    add x30, x1, #4
    msr elr_el1, x3
    restore_fast6
    eret

Lfast_blraa_9_17:
    tbz x9, #55, Lel1_slow_c
    mov x5, x17
    orr x4, x9, x3
    tst x4, #3
    b.ne Lel1_fail_fast
    mov x0, x3
    adrp x2, _firefly_pauth_cfg@page
    add x2, x2, _firefly_pauth_cfg@pageoff /* PAUTH_IA */
    fast_pac_calc
    orr x3, x9, x0              /* original */
    eor x4, x4, x9
    eor x4, x4, x3
    mov x2, #(1 << 55)
    bic x2, x0, x2
    tst x4, x2
    b.ne Lel1_fail_fast
    add x30, x1, #4
    msr elr_el1, x3
    restore_fast6
    eret

Lfast_braa_16_17:
    tbz x16, #55, Lel1_slow_c
    mov x5, x17
    orr x4, x16, x3
    tst x4, #3
    b.ne Lel1_fail_fast
    mov x0, x3
    adrp x2, _firefly_pauth_cfg@page
    add x2, x2, _firefly_pauth_cfg@pageoff /* PAUTH_IA */
    fast_pac_calc
    orr x3, x16, x0             /* original */
    eor x4, x4, x16
    eor x4, x4, x3
    mov x2, #(1 << 55)
    bic x2, x0, x2
    tst x4, x2
    b.ne Lel1_fail_fast
    msr elr_el1, x3
    restore_fast6
    eret

Lel1_check_legacy_udf:
    movz w3, #0xf15f
    cmp w2, w3
    b.ne Lel1_bail_fast

Lel1_slow_c:
    restore_fast6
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
    b.eq L_completed
    cbnz w0, L_failure
    mrs x2, spsr_el1
    tbnz x2, #0, L_original_sp1
    restore_frame
    b _firefly_pauth_original_sp0
L_original_sp1:
    restore_frame
    b _firefly_pauth_original_sp1
L_completed:
    ldr x2, [sp, #256]
    msr elr_el1, x2
    restore_frame
    eret
Lel1_fail_fast:
    restore_fast6
L_failure:
    brk #0xfa
    b .

Lel1_bail_fast:
    mrs x2, spsr_el1
    tbnz x2, #0, 1f
    restore_fast6
    b _firefly_pauth_original_sp0
1:
    restore_fast6
    b _firefly_pauth_original_sp1

.macro restore_el0_fast
    ldr x30, [sp, #64]
    ldp x10, x11, [sp, #48]
    ldp x8, x9, [sp, #32]
    ldp x2, x3, [sp, #16]
    ldp x0, x1, [sp, #0]
    add sp, sp, #80
.endm

.p2align 4
.globl _firefly_soft_pauth_el0_vector
_firefly_soft_pauth_el0_vector:
    sub sp, sp, #80
    stp x0, x1, [sp, #0]
    stp x2, x3, [sp, #16]
    stp x8, x9, [sp, #32]
    stp x10, x11, [sp, #48]
    str x30, [sp, #64]
    mrs x0, esr_el1
    lsr x0, x0, #26
    cbnz x0, L_el0_bail_fast
    mrs x1, elr_el1
    tst x1, #3
    b.ne L_el0_bail_fast
    at s1e0r, x1
    isb
    mrs x2, par_el1
    tbnz x2, #0, L_el0_bail_fast
    /* Reject Device-nGnRnE MMIO mappings (PAR_EL1.ATTR[63:56] == 0) */
    lsr x3, x2, #56
    cbz x3, L_el0_bail_fast
    /* Read user instruction via XNU kernel linear map (AF=1 always, never faults on SP1 when user PTE AF=0!) */
    and x2, x2, #0x0000fffffffff000
    and x3, x1, #0xfff
    orr x2, x2, x3
    mov x0, x2
    bl _pmap_valid_address
    cbz w0, L_el0_bail_fast
    mov x0, x2
    bl _phystokv
    cbz x0, L_el0_bail_fast
    ldr w0, [x0]
    /* Fast case 1: retaa (0xd65f0bff) / retab (0xd65f0fff) */
    and w2, w0, #0xfffffbff
    movz w3, #0x0bff
    movk w3, #0xd65f, lsl #16
    cmp w2, w3
    b.ne L_el0_check_br
    ldr x3, [sp, #64]
    msr elr_el1, x3
    restore_el0_fast
    eret
L_el0_check_br:
    /* Fast case 2: braa/blraa/brab/blrab (0xd71f0800) or braaz/blraaz/brabz/blrabz (0xd61f081f) */
    movz w3, #0xf800
    movk w3, #0xffdf, lsl #16
    and w2, w0, w3
    movz w3, #0x0800
    movk w3, #0xd71f, lsl #16
    cmp w2, w3
    b.eq L_el0_do_br
    movz w3, #0x0800
    movk w3, #0xd61f, lsl #16
    cmp w2, w3
    b.ne L_el0_check_pac
    and w2, w0, #31
    cmp w2, #31
    b.ne L_el0_check_pac
L_el0_do_br:
    ubfx x2, x0, #5, #5
    adr x3, Lel0_rn_table
    add x3, x3, x2, lsl #3
    br x3
Lel0_rn_table:
    ldr x3, [sp, #0]
    b Lel0_br_target
    ldr x3, [sp, #8]
    b Lel0_br_target
    ldr x3, [sp, #16]
    b Lel0_br_target
    ldr x3, [sp, #24]
    b Lel0_br_target
    mov x3, x4
    b Lel0_br_target
    mov x3, x5
    b Lel0_br_target
    mov x3, x6
    b Lel0_br_target
    mov x3, x7
    b Lel0_br_target
    ldr x3, [sp, #32]
    b Lel0_br_target
    ldr x3, [sp, #40]
    b Lel0_br_target
    ldr x3, [sp, #48]
    b Lel0_br_target
    ldr x3, [sp, #56]
    b Lel0_br_target
    mov x3, x12
    b Lel0_br_target
    mov x3, x13
    b Lel0_br_target
    mov x3, x14
    b Lel0_br_target
    mov x3, x15
    b Lel0_br_target
    mov x3, x16
    b Lel0_br_target
    mov x3, x17
    b Lel0_br_target
    mov x3, x18
    b Lel0_br_target
    mov x3, x19
    b Lel0_br_target
    mov x3, x20
    b Lel0_br_target
    mov x3, x21
    b Lel0_br_target
    mov x3, x22
    b Lel0_br_target
    mov x3, x23
    b Lel0_br_target
    mov x3, x24
    b Lel0_br_target
    mov x3, x25
    b Lel0_br_target
    mov x3, x26
    b Lel0_br_target
    mov x3, x27
    b Lel0_br_target
    mov x3, x28
    b Lel0_br_target
    mov x3, x29
    b Lel0_br_target
    ldr x3, [sp, #64]
    b Lel0_br_target
    mov x3, xzr
Lel0_br_target:
    msr elr_el1, x3
    tbz w0, #21, 1f
    add x1, x1, #4
    str x1, [sp, #64]
1:
    restore_el0_fast
    eret

L_el0_check_pac:
    /* Fast case 3a: (w0 & 0xffffe000) == 0xdac10000 */
    and w2, w0, #0xffffe000
    movz w3, #0x0000
    movk w3, #0xdac1, lsl #16
    cmp w2, w3
    b.eq L_el0_skip4
    /* Fast case 3b: (w0 & 0xfffffbe0) == 0xdac143e0 (xpaci/xpacd) */
    bic w2, w0, #0x1f
    bic w2, w2, #0x400
    movz w3, #0x43e0
    movk w3, #0xdac1, lsl #16
    cmp w2, w3
    b.eq L_el0_skip4
    /* Fast case 3c: (w0 & 0xffffc3e0) == 0xdac103e0 && ((w0 >> 10) & 31) < 16 */
    bic w2, w0, #0x1f
    bic w2, w2, #0x3c00
    movz w3, #0x03e0
    movk w3, #0xdac1, lsl #16
    cmp w2, w3
    b.ne L_el0_check_lrcpc2
    ubfx w2, w0, #10, #5
    cmp w2, #16
    b.lo L_el0_skip4
L_el0_check_full:
    /* Fast case 4: ldraa / ldrab ((w0 & 0xff200400) == 0xf8200400) via AT S1E0R + ptov_table-safe _phystokv */
    movz w3, #0x0400
    movk w3, #0xff20, lsl #16
    and w2, w0, w3
    movz w3, #0x0400
    movk w3, #0xf820, lsl #16
    cmp w2, w3
    b.ne L_el0_check_dit
    ubfx x8, x0, #12, #9
    tbz w0, #22, 1f
    orr x8, x8, #~0x1ff
1:
    lsl x8, x8, #3
    ubfx x2, x0, #5, #5
    adr x3, Lel0_ldra_rn_table
    add x3, x3, x2, lsl #3
    br x3
Lel0_ldra_rn_table:
    ldr x9, [sp, #0]
    b Lel0_ldra_have_base
    ldr x9, [sp, #8]
    b Lel0_ldra_have_base
    ldr x9, [sp, #16]
    b Lel0_ldra_have_base
    ldr x9, [sp, #24]
    b Lel0_ldra_have_base
    mov x9, x4
    b Lel0_ldra_have_base
    mov x9, x5
    b Lel0_ldra_have_base
    mov x9, x6
    b Lel0_ldra_have_base
    mov x9, x7
    b Lel0_ldra_have_base
    ldr x9, [sp, #32]
    b Lel0_ldra_have_base
    ldr x9, [sp, #40]
    b Lel0_ldra_have_base
    ldr x9, [sp, #48]
    b Lel0_ldra_have_base
    ldr x9, [sp, #56]
    b Lel0_ldra_have_base
    mov x9, x12
    b Lel0_ldra_have_base
    mov x9, x13
    b Lel0_ldra_have_base
    mov x9, x14
    b Lel0_ldra_have_base
    mov x9, x15
    b Lel0_ldra_have_base
    mov x9, x16
    b Lel0_ldra_have_base
    mov x9, x17
    b Lel0_ldra_have_base
    mov x9, x18
    b Lel0_ldra_have_base
    mov x9, x19
    b Lel0_ldra_have_base
    mov x9, x20
    b Lel0_ldra_have_base
    mov x9, x21
    b Lel0_ldra_have_base
    mov x9, x22
    b Lel0_ldra_have_base
    mov x9, x23
    b Lel0_ldra_have_base
    mov x9, x24
    b Lel0_ldra_have_base
    mov x9, x25
    b Lel0_ldra_have_base
    mov x9, x26
    b Lel0_ldra_have_base
    mov x9, x27
    b Lel0_ldra_have_base
    mov x9, x28
    b Lel0_ldra_have_base
    mov x9, x29
    b Lel0_ldra_have_base
    ldr x9, [sp, #64]
    b Lel0_ldra_have_base
    mrs x9, sp_el0
    nop
Lel0_ldra_have_base:
    add x8, x9, x8
    tst x8, #7
    b.ne L_el0_bail_fast
    at s1e0r, x8
    isb
    mrs x9, par_el1
    tbnz x9, #0, L_el0_bail_fast
    lsr x3, x9, #56
    cbz x3, L_el0_bail_fast
    and x9, x9, #0x0000fffffffff000
    and x3, x8, #0xfff
    orr x9, x9, x3
    sub sp, sp, #112
    stp x4, x5, [sp, #0]
    stp x6, x7, [sp, #16]
    stp x12, x13, [sp, #32]
    stp x14, x15, [sp, #48]
    stp x16, x17, [sp, #64]
    stp x0, x8, [sp, #80]
    stp x9, x1, [sp, #96]
    mov x0, x9
    bl _pmap_valid_address
    cbz w0, Lel0_ldra_bail_sub
    ldr x0, [sp, #96]
    bl _phystokv
    cbz x0, Lel0_ldra_bail_sub
    ldr x9, [x0]
    ldp x4, x5, [sp, #0]
    ldp x6, x7, [sp, #16]
    ldp x12, x13, [sp, #32]
    ldp x14, x15, [sp, #48]
    ldp x16, x17, [sp, #64]
    ldp x0, x8, [sp, #80]
    ldr x1, [sp, #104]
    add sp, sp, #112
    and x2, x0, #31
    adr x3, Lel0_write_reg_table
    add x3, x3, x2, lsl #3
    blr x3
    tbz w0, #11, L_el0_skip4
    ubfx x2, x0, #5, #5
    cmp x2, #31
    b.eq Lel0_ldra_wb_sp
    mov x9, x8
    adr x3, Lel0_write_reg_table
    add x3, x3, x2, lsl #3
    blr x3
    b L_el0_skip4
Lel0_ldra_wb_sp:
    msr sp_el0, x8
    b L_el0_skip4
Lel0_ldra_bail_sub:
    ldp x4, x5, [sp, #0]
    ldp x6, x7, [sp, #16]
    ldp x12, x13, [sp, #32]
    ldp x14, x15, [sp, #48]
    ldp x16, x17, [sp, #64]
    add sp, sp, #112
    b L_el0_bail_fast

Lel0_write_reg_table:
    str x9, [sp, #0]
    ret
    str x9, [sp, #8]
    ret
    str x9, [sp, #16]
    ret
    str x9, [sp, #24]
    ret
    mov x4, x9
    ret
    mov x5, x9
    ret
    mov x6, x9
    ret
    mov x7, x9
    ret
    str x9, [sp, #32]
    ret
    str x9, [sp, #40]
    ret
    str x9, [sp, #48]
    ret
    str x9, [sp, #56]
    ret
    mov x12, x9
    ret
    mov x13, x9
    ret
    mov x14, x9
    ret
    mov x15, x9
    ret
    mov x16, x9
    ret
    mov x17, x9
    ret
    mov x18, x9
    ret
    mov x19, x9
    ret
    mov x20, x9
    ret
    mov x21, x9
    ret
    mov x22, x9
    ret
    mov x23, x9
    ret
    mov x24, x9
    ret
    mov x25, x9
    ret
    mov x26, x9
    ret
    mov x27, x9
    ret
    mov x28, x9
    ret
    mov x29, x9
    ret
    str x9, [sp, #64]
    ret
    nop
    ret

L_el0_check_dit:
    /* Fast case 5: ARMv8.4 DIT / UAO / TCO / SSBS / SB / SSBB / PSSBB */
    and w2, w0, #0xffffffe0
    movz w3, #0x42a0
    movk w3, #0xd53b, lsl #16
    cmp w2, w3
    b.ne 1f
    mov x9, xzr
    and x2, x0, #31
    adr x3, Lel0_write_reg_table
    add x3, x3, x2, lsl #3
    blr x3
    b L_el0_skip4
1:
    movz w3, #0x42a0
    movk w3, #0xd51b, lsl #16
    cmp w2, w3
    b.eq L_el0_skip4
    movz w3, #0xf0ff
    movk w3, #0xffff, lsl #16
    and w2, w0, w3
    movz w3, #0x405f
    movk w3, #0xd503, lsl #16
    cmp w2, w3
    b.eq L_el0_skip4
    movz w3, #0x403f
    movk w3, #0xd503, lsl #16
    cmp w2, w3
    b.eq L_el0_skip4
    movz w3, #0x409f
    movk w3, #0xd503, lsl #16
    cmp w2, w3
    b.eq L_el0_skip4
    movz w3, #0x40bf
    movk w3, #0xd503, lsl #16
    cmp w2, w3
    b.eq L_el0_skip4
    movz w3, #0x30ff
    movk w3, #0xd503, lsl #16
    cmp w0, w3
    b.eq L_el0_skip4
    movz w3, #0x309f
    movk w3, #0xd503, lsl #16
    cmp w0, w3
    b.eq L_el0_skip4
    movz w3, #0x349f
    movk w3, #0xd503, lsl #16
    cmp w0, w3
    b.eq L_el0_skip4
    b L_el0_check_pacga

L_el0_check_lrcpc2:
    /* Fast case 4 (promoted before ldraa/DIT): ARMv8.4 FEAT_LRCPC2 (STLUR/LDAPUR/LDAPURS B/H/W/X) via AT S1E0{R,W} + hardware ldar/stlr */
    movz w3, #0x0c00
    movk w3, #0x3f20, lsl #16
    and w2, w0, w3
    movz w3, #0x0000
    movk w3, #0x1900, lsl #16
    cmp w2, w3
    b.ne L_el0_check_full
    lsr w10, w0, #30            /* sz: 0=B, 1=H, 2=W, 3=X */
    ubfx w11, w0, #22, #2       /* opc: 0=STLUR, 1=LDAPUR, 2=LDAPURS64, 3=LDAPURS32 */
    cmp w11, #2
    b.lo Lel0_lrcpc2_valid
    b.eq 2f
    cmp w10, #1                 /* opc==3: valid iff sz <= 1 */
    b.hi L_el0_bail_fast
    b Lel0_lrcpc2_valid
2:
    cmp w10, #2                 /* opc==2: valid iff sz <= 2 */
    b.hi L_el0_bail_fast
Lel0_lrcpc2_valid:
    sbfx x8, x0, #12, #9        /* signed 9-bit byte offset imm9 */
    ubfx x2, x0, #5, #5         /* rn (31 = SP_EL0) */
    cmp x2, #31
    b.ne 3f
    mrs x9, sp_el0
    b 4f
3:
    adr x3, Lel0_read_reg_table
    add x3, x3, x2, lsl #3
    blr x3
4:
    add x8, x9, x8              /* effective user VA */
    mov w2, #1
    lsl w2, w2, w10             /* nbytes = 1, 2, 4, or 8 */
    sub w2, w2, #1
    tst x8, x2                  /* unaligned -> bail to C COPYIN/copyout (also prevents cross-page!) */
    b.ne L_el0_bail_fast
    cbnz w11, 5f
    at s1e0w, x8
    b 6f
5:
    at s1e0r, x8
6:
    isb
    mrs x9, par_el1
    tbnz x9, #0, L_el0_bail_fast
    lsr x3, x9, #56
    cbz x3, L_el0_bail_fast     /* reject Device-nGnRnE MMIO */
    and x9, x9, #0x0000fffffffff000
    and x3, x8, #0xfff
    orr x9, x9, x3              /* physical address */
    sub sp, sp, #32
    str w0, [sp, #0]
    str w10, [sp, #4]
    str w11, [sp, #8]
    str x1, [sp, #16]
    str x9, [sp, #24]
    mov x0, x9
    bl _pmap_valid_address
    cbz w0, Lel0_lrcpc2_bail_sub
    ldr x0, [sp, #24]
    bl _phystokv
    cbz x0, Lel0_lrcpc2_bail_sub
    mov x8, x0                  /* x8 = kernel linear VA */
    ldr w0, [sp, #0]            /* w0 = instr */
    ldr w10, [sp, #4]           /* w10 = sz */
    ldr w11, [sp, #8]           /* w11 = opc */
    ldr x1, [sp, #16]           /* x1 = elr_el1 */
    add sp, sp, #32             /* restore sp so [sp,#0..#64] are saved user regs */
    cbnz w11, Lel0_lrcpc2_load
    /* STLUR (opc == 0): read user X[rt] (31 = XZR) and emit hardware stlr* */
    and x2, x0, #31
    adr x3, Lel0_read_reg_table
    add x3, x3, x2, lsl #3
    blr x3
    cmp w10, #1
    b.lo 7f
    b.eq 8f
    cmp w10, #2
    b.eq 9f
    stlr x9, [x8]
    b L_el0_skip4
7:
    stlrb w9, [x8]
    b L_el0_skip4
8:
    stlrh w9, [x8]
    b L_el0_skip4
9:
    stlr w9, [x8]
    b L_el0_skip4
Lel0_lrcpc2_load:
    cmp w10, #1
    b.lo 10f
    b.eq 11f
    cmp w10, #2
    b.eq 12f
    ldar x9, [x8]
    b Lel0_lrcpc2_store_rt
10:
    ldarb w9, [x8]
    cmp w11, #2
    b.lo Lel0_lrcpc2_store_rt
    b.eq 13f
    sxtb w9, w9
    b Lel0_lrcpc2_store_rt
13:
    sxtb x9, w9
    b Lel0_lrcpc2_store_rt
11:
    ldarh w9, [x8]
    cmp w11, #2
    b.lo Lel0_lrcpc2_store_rt
    b.eq 14f
    sxth w9, w9
    b Lel0_lrcpc2_store_rt
14:
    sxth x9, w9
    b Lel0_lrcpc2_store_rt
12:
    ldar w9, [x8]
    cmp w11, #2
    b.ne Lel0_lrcpc2_store_rt
    sxtw x9, w9
Lel0_lrcpc2_store_rt:
    and x2, x0, #31
    adr x3, Lel0_write_reg_table
    add x3, x3, x2, lsl #3
    blr x3
    b L_el0_skip4
Lel0_lrcpc2_bail_sub:
    add sp, sp, #32
    b L_el0_bail_fast

Lel0_read_reg_table:
    ldr x9, [sp, #0]
    ret
    ldr x9, [sp, #8]
    ret
    ldr x9, [sp, #16]
    ret
    ldr x9, [sp, #24]
    ret
    mov x9, x4
    ret
    mov x9, x5
    ret
    mov x9, x6
    ret
    mov x9, x7
    ret
    ldr x9, [sp, #32]
    ret
    ldr x9, [sp, #40]
    ret
    ldr x9, [sp, #48]
    ret
    ldr x9, [sp, #56]
    ret
    mov x9, x12
    ret
    mov x9, x13
    ret
    mov x9, x14
    ret
    mov x9, x15
    ret
    mov x9, x16
    ret
    mov x9, x17
    ret
    mov x9, x18
    ret
    mov x9, x19
    ret
    mov x9, x20
    ret
    mov x9, x21
    ret
    mov x9, x22
    ret
    mov x9, x23
    ret
    mov x9, x24
    ret
    mov x9, x25
    ret
    mov x9, x26
    ret
    mov x9, x27
    ret
    mov x9, x28
    ret
    mov x9, x29
    ret
    ldr x9, [sp, #64]
    ret
    mov x9, xzr
    ret

L_el0_check_pacga:
    /* Only pacga (0x9ac03000) needs C dispatch; reject all other opcodes immediately */
    movz w3, #0xfc00
    movk w3, #0xffe0, lsl #16
    and w2, w0, w3
    movz w3, #0x3000
    movk w3, #0x9ac0, lsl #16
    cmp w2, w3
    b.ne L_el0_bail_fast
    sub sp, sp, #272
    str w0, [sp, #264]
    ldp x2, x3, [sp, #272]
    stp x2, x3, [sp, #0]
    ldp x2, x3, [sp, #288]
    stp x2, x3, [sp, #16]
    stp x4, x5, [sp, #32]
    stp x6, x7, [sp, #48]
    ldp x2, x3, [sp, #304]
    stp x2, x3, [sp, #64]
    ldp x2, x3, [sp, #320]
    stp x2, x3, [sp, #80]
    stp x12, x13, [sp, #96]
    stp x14, x15, [sp, #112]
    stp x16, x17, [sp, #128]
    stp x18, x19, [sp, #144]
    stp x20, x21, [sp, #160]
    stp x22, x23, [sp, #176]
    stp x24, x25, [sp, #192]
    stp x26, x27, [sp, #208]
    stp x28, x29, [sp, #224]
    ldr x30, [sp, #336]
    mrs x1, sp_el0
    stp x30, x1, [sp, #240]
    mrs x2, elr_el1
    str x2, [sp, #256]
    ldr w1, [sp, #264]
    mov x0, sp
    bl _firefly_soft_pauth_el0_dispatch
    cbz w0, L_el0_bail_full
    ldr x2, [sp, #256]
    msr elr_el1, x2
    restore_frame
    add sp, sp, #80
    eret
L_el0_bail_full:
    restore_frame
    add sp, sp, #80
    b _firefly_pauth_original_el0
L_el0_skip4:
    mrs x1, elr_el1
    add x1, x1, #4
    msr elr_el1, x1
    restore_el0_fast
    eret
L_el0_bail_fast:
    restore_el0_fast
    b _firefly_pauth_original_el0

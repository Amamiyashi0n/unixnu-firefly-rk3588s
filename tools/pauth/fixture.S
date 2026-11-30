/* The test copies this whole, position-independent instruction range. */
.arch armv8.3-a
.text
.balign 4

.global fixture_begin
fixture_begin:

.macro fixture name
.global fixture_\name
fixture_\name:
.endm

fixture data
    pacda x0, x1
    autda x0, x1
    ret

fixture branch
    paciasp
    stp x29, x30, [sp, #-16]!
    adr x9, 1f
    pacia x9, x1
    blraa x9, x1
    ldp x29, x30, [sp], #16
    autiasp
    ret
1:
    mov x0, #42
    ret

fixture authenticated_return
    pacibsp
    mov x0, #81
    retab

fixture authenticated_zero_branch
    adr x9, 1f
    paciza x9
    braaz x9
1:
    mov x0, #17
    ret

fixture tampered_pointer
    pacda x0, x1
    eor x0, x0, #(1 << 48)
    autda x0, x1
    ret

fixture tampered_branch
    adr x9, 1f
    paciza x9
    eor x9, x9, #(1 << 48)
    braaz x9
1:
    mov x0, #1
    ret

fixture generic
    pacga x0, x0, x1
    ret

fixture strip
    pacdb x0, x1
    xpacd x0
    ret

.global fixture_end
fixture_end:
.section .note.GNU-stack,"",@progbits

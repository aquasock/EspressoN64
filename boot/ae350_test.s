# SPDX-License-Identifier: GPL-3.0-or-later
# The N64's side of study/ae350/test.c: gives the RSP something to find, starts it, waits for its BREAK for three seconds, looks
# at a word that it had in its caches, and prints what the AE350 has left at 0032_0100. study/ae350/test.py reads it.
# It runs in DMEM below 0400, where test.c writes nothing.
        .set noreorder
        .set noat
        .text
        .word 0x80371240, 0xf, 0x80000400, 0, 0, 0, 0, 0
        .fill 32, 1, 0
start:  lui   $20, 0xb3ff
        lui   $21, 0xa460
        lui   $22, 0xa404
        lui   $23, 0x8032               # through the caches
        lui   $24, 0xa032               # and past them
        lui   $8, 0xa400                # DMEM and IMEM
        li    $9, 1
        sw    $9, 0xfc0($8)
        li    $9, 0x12345678
        sw    $9, 0xfc4($8)
        li    $9, 0xcafe0123
        sw    $9, 0x1000($8)
        li    $9, 0x55aa33cc
        sw    $9, 0x1ffc($8)
        li    $9, 128                   # nothing left of an earlier run
        addiu $10, $24, 0
1:      sw    $0, 0($10)
        addiu $9, $9, -1
        bnez  $9, 1b
        addiu $10, $10, 4
        li    $9, 0x0ddba11
        sw    $9, 0($23)                # the word, out to the second cache
        cache 0x19, 0($23)
        cache 0x11, 0($23)
        lw    $9, 0($23)
        li    $9, 0x105                 # go: not halted, not broken, an interrupt on BREAK
        sw    $9, 0x10($22)
        mfc0  $25, $9                   # Count
        li    $26, 140625000
        li    $16, 0
        li    $17, 0
2:      lw    $9, 0x40($24)             # Count between the two marks of test.c
        beqz  $9, 3f
        addiu $9, $9, -1
        beqz  $9, 5f
        nop
        bnez  $17, 3f
        nop
        b     3f
        mfc0  $17, $9
5:      bnez  $16, 3f
        nop
        mfc0  $16, $9
3:      cache 0x11, 0($23)              # read again and again
        lw    $11, 0($23)
        li    $27, 0x64656164           # "dead"
        mfc0  $9, $9
        subu  $9, $9, $25
        sltu  $9, $26, $9
        bnez  $9, say
        lw    $9, 0x10($22)
        andi  $9, $9, 2                 # broken
        beqz  $9, 2b
        nop
        li    $27, 0x776f7264           # "word"
        cache 0x11, 0($23)
        lw    $11, 0($23)
        li    $9, 0x600d600d
        bne   $9, $11, say
        nop
        li    $27, 0x696e7472           # "intr"
        lui   $9, 0xa430
        lw    $9, 8($9)
        andi  $9, $9, 1
        beqz  $9, say
        nop
        li    $27, 0x73746174           # "stat"
        lw    $9, 0x10($22)             # signal 1, the interrupt's bit, broken, halted
        li    $10, 0x143
        bne   $9, $10, say
        nop
        li    $27, 0x676f6f64           # "good"
say:    move  $10, $27
        jal   put
        subu  $16, $17, $16
        jal   hex                       # Count between the marks
        nop
        jal   hex                       # which part test.c was at
        lw    $16, 0x48($24)
        addiu $25, $24, 0x100
        li    $26, 16
6:      jal   hex
        lw    $16, 0($25)
        addiu $26, $26, -1
        bnez  $26, 6b
        addiu $25, $25, 4
        li    $10, 0x0a656e64           # "\nend"
        jal   put
        nop
        li    $10, 0x0a0a0a0a
        jal   put
        nop
7:      b     7b
        nop
put:    lw    $9, 0x10($21)             # the four characters in $10
        andi  $9, $9, 3
        bnez  $9, put
        nop
        sw    $10, 0x20($20)
8:      lw    $9, 0x10($21)
        andi  $9, $9, 3
        bnez  $9, 8b
        nop
        li    $9, 4
        jr    $31
        sw    $9, 0x14($20)
hex:    move  $18, $31                  # blanks and $16
        li    $10, 0x20202020
        jal   put
        li    $17, 2
9:      li    $10, 0
        li    $8, 4
10:     srl   $11, $16, 28
        sll   $16, $16, 4
        sltiu $9, $11, 10
        bnez  $9, 11f
        addiu $12, $11, 48
        addiu $12, $11, 87
11:     sll   $10, $10, 8
        addiu $8, $8, -1
        bnez  $8, 10b
        or    $10, $10, $12
        jal   put
        addiu $17, $17, -1
        bnez  $17, 9b
        nop
        jr    $18
        nop
        .balign 4096
        .fill 1048576, 1, 0

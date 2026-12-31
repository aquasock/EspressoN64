# SPDX-License-Identifier: GPL-3.0-or-later
# A cartridge for study/ae350/pad_test.sh: asks for the first controller as games do, by the SI's DMA and a block of commands in the
# PIF's memory, until its answer is not at rest any more, and prints the answer: buttons, x, y. The fourth byte before it has no error.
        .set noreorder
        .set noat
        .text
        .word 0x80371240, 0xf, 0x80000400, 0, 0, 0, 0, 0
        .fill 32, 1, 0
start:  lui   $20, 0xb3ff
        lui   $21, 0xa460
        lui   $22, 0xa480               # the SI
        lui   $23, 0xa010               # the block, in RDRAM
        li    $24, 200                  # times
again:  li    $8, 0xff010401            # one byte out, four back, 01: the buttons
        sw    $8, 0($23)
        li    $8, -1
        sw    $8, 4($23)
        li    $8, 0xfe000000
        sw    $8, 8($23)
        li    $9, 12
1:      addu  $10, $23, $9
        sw    $0, 0($10)
        addiu $9, $9, 4
        sltiu $10, $9, 60
        bnez  $10, 1b
        nop
        li    $8, 1
        sw    $8, 60($23)
        lui   $25, 0x1fc0
        ori   $25, $25, 0x07c0
        lui   $8, 0x0010
        sw    $8, 0($22)
        sw    $25, 0x10($22)            # to the PIF
        jal   si
        nop
        sw    $8, 0($22)
        sw    $25, 4($22)               # and back
        jal   si
        nop
        lw    $16, 4($23)
        beqz  $16, 2f
        nop
        jal   hex
        nop
        lw    $16, 0($23)
        jal   hex
        nop
        li    $10, 0x446f6e65           # "Done"
        jal   put
        nop
3:      b     3b
        nop
2:      li    $9, 20000
4:      bnez  $9, 4b
        addiu $9, $9, -1
        addiu $24, $24, -1
        bnez  $24, again
        nop
        li    $10, 0x446f6e65
        jal   put
        nop
5:      b     5b
        nop
si:     li    $9, 200
6:      bnez  $9, 6b
        addiu $9, $9, -1
7:      lw    $9, 0x18($22)
        andi  $9, $9, 3
        bnez  $9, 7b
        nop
        jr    $31
        nop
wait:   lw    $9, 0x10($21)
        andi  $9, $9, 3
        bnez  $9, wait
        nop
        jr    $31
        nop
put:    move  $19, $31                  # the four characters in $10
        jal   wait
        nop
        sw    $10, 0x20($20)
        jal   wait
        nop
        li    $9, 4
        sw    $9, 0x14($20)
        jr    $19
        nop
hex:    move  $18, $31                  # $16, two digits and two blanks at a time
        li    $17, 4
3:      srl   $11, $16, 28
        jal   digit
        sll   $16, $16, 4
        sll   $10, $12, 24
        srl   $11, $16, 28
        jal   digit
        sll   $16, $16, 4
        sll   $12, $12, 16
        or    $10, $10, $12
        ori   $10, $10, 0x2020
        addiu $17, $17, -1
        bnez  $17, 4f
        nop
        xori  $10, $10, 0x2a            # the last one ends the line
4:      jal   put
        nop
        bnez  $17, 3b
        nop
        jr    $18
        nop
digit:  sltiu $9, $11, 10
        bnez  $9, 5f
        addiu $12, $11, 48
        addiu $12, $11, 87
5:      jr    $31
        nop
        .balign 4096

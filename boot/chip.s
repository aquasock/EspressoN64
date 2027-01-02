# SPDX-License-Identifier: GPL-3.0-or-later
# A cartridge for study/ae350/chip_test.sh. It asks the lockout chip's questions through the PIF as the games for a 6105 do and prints the
# last 16 bytes of each answer: Jet Force Gemini's question, Banjo-Tooie's first two, and one more. Then steps of Count, 46.875 MHz: the
# cartridge's DMA of 4 and of 20 KB with the usual settings, and a read of the block for four controllers.
        .set noreorder
        .set noat
        .text
        .word 0x80371240, 0xf, 0x80000400, 0, 0, 0, 0, 0
        .fill 32, 1, 0
start:  lui   $20, 0xb3ff
        lui   $21, 0xa460
        lui   $22, 0xa480
        la    $23, asks
        li    $24, 4
1:      jal   block
        nop
        jal   si
        li    $4, 0x10
        jal   si
        li    $4, 4
        lui   $19, 0xa020
        li    $7, 4
2:      lw    $16, 0x30($19)
        jal   hex
        addiu $19, $19, 4
        addiu $7, $7, -1
        bnez  $7, 2b
        nop
        addiu $24, $24, -1
        bnez  $24, 1b
        nop
        li    $9, 0x40
        sw    $9, 0x14($21)
        li    $9, 0x12
        sw    $9, 0x18($21)
        li    $9, 7
        sw    $9, 0x1c($21)
        li    $9, 3
        sw    $9, 0x20($21)
        jal   dma
        li    $4, 4095
        jal   dma
        li    $4, 20479
        la    $23, pads
        jal   block
        nop
        jal   si
        li    $4, 0x10
        jal   si
        li    $4, 4
        jal   hex
        move  $16, $5
        li    $10, 0x0a656e64
        jal   put
        nop
        li    $10, 0x0a0a0a0a
        jal   put
        nop
12:     b     12b
        nop
block:  lui   $10, 0xa020               # 64 bytes from $23 on to 200000
        li    $11, 16
6:      lw    $12, 0($23)
        addiu $23, $23, 4
        sw    $12, 0($10)
        addiu $11, $11, -1
        bnez  $11, 6b
        addiu $10, $10, 4
        jr    $31
        nop
si:     lui   $9, 0x0020                # to the PIF ($4: 10) or from it (4); $5: how long
        sw    $9, 0($22)
        li    $10, 0x1fc007c0
        addu  $11, $22, $4
        mfc0  $5, $9
        sw    $10, 0($11)
7:      lw    $9, 0x18($22)
        andi  $9, $9, 3
        bnez  $9, 7b
        nop
        mfc0  $10, $9
        sw    $0, 0x18($22)
        jr    $31
        subu  $5, $10, $5
dma:    move  $6, $31
        li    $9, 0x00100780
        sw    $9, 0($21)
        lui   $9, 0x1000
        sw    $9, 4($21)
        mfc0  $5, $9
        sw    $4, 0xc($21)
4:      lw    $9, 0x10($21)
        andi  $9, $9, 3
        bnez  $9, 4b
        nop
        mfc0  $16, $9
        subu  $16, $16, $5
        li    $9, 2
        jal   hex
        sw    $9, 0x10($21)
        jr    $6
        nop
        .balign 4
asks:
        .word 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffff0f0f, 0xec3cb676, 0xb81dbb8f, 0x6b3a80ec, 0xedea5b02
        .word 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffff0f0f, 0x8b006200, 0x18000600, 0x0100c000, 0xb0000002
        .word 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffff0f0f, 0x58005600, 0x15000500, 0x01000000, 0x80000002
        .word 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffff0f0f, 0x01234567, 0x89abcdef, 0xfedcba98, 0x76543202
pads:   .word 0xff010401, 0xffffffff, 0xff010401, 0xffffffff, 0xff010401, 0xffffffff, 0xff010401, 0xffffffff, 0xfe000000, 0,0,0,0,0,0, 1
put:    lw    $9, 0x10($21)
        andi  $9, $9, 3
        bnez  $9, put
        nop
        sw    $10, 0x20($20)
9:      lw    $9, 0x10($21)
        andi  $9, $9, 3
        bnez  $9, 9b
        nop
        li    $9, 4
        jr    $31
        sw    $9, 0x14($20)
hex:    move  $18, $31
        li    $10, 0x20202020
        jal   put
        li    $17, 2
13:     li    $10, 0
        li    $8, 4
14:     srl   $11, $16, 28
        sll   $16, $16, 4
        sltiu $9, $11, 10
        bnez  $9, 15f
        addiu $12, $11, 48
        addiu $12, $11, 87
15:     sll   $10, $10, 8
        or    $10, $10, $12
        addiu $8, $8, -1
        bnez  $8, 14b
        nop
        jal   put
        addiu $17, $17, -1
        bnez  $17, 13b
        nop
        jr    $18
        nop
        .balign 4096

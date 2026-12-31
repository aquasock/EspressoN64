# SPDX-License-Identifier: GPL-3.0-or-later
# A cartridge for study/ae350/vi_test.sh, which puts WIDTH, HEIGHT, XSCALE, YSCALE and STATUS before it: a picture whose
# pixels tell where they are, x and y, shown for ever.
        .set noreorder
        .set noat
        .text
        .word 0x80371240, 0xf, 0x80000400, 0, 0, 0, 0, 0
        .fill 32, 1, 0
start:  lui   $8, 0xa400                # itself to the RDRAM, to run from the cache
        addiu $8, $8, main - 0xa4000000
        lui   $9, 0xa000
        ori   $9, $9, 0x400
        li    $11, 0x200
0:      lw    $10, 0($8)
        addiu $8, $8, 4
        sw    $10, 0($9)
        addiu $11, $11, -4
        bnez  $11, 0b
        addiu $9, $9, 4
        lui   $8, 0x8000
        ori   $8, $8, 0x400
        jr    $8
        nop
main:   lui   $8, 0xa020                # the picture
        move  $9, $0                    # y
1:      move  $10, $0                   # x
2:      andi  $11, $9, 31               # red y, green x / 16, blue x + 3 (y / 32)
        sll   $11, $11, 11
        srl   $12, $10, 4
        andi  $12, $12, 31
        sll   $12, $12, 6
        or    $11, $11, $12
        srl   $12, $9, 5
        sll   $13, $12, 1
        addu  $12, $12, $13
        addu  $12, $12, $10
        andi  $12, $12, 31
        sll   $12, $12, 1
        or    $11, $11, $12
        ori   $11, $11, 1
        sh    $11, 0($8)
        addiu $8, $8, 2
        addiu $10, $10, 1
        li    $11, WIDTH
        bne   $10, $11, 2b
        nop
        addiu $9, $9, 1
        li    $11, HEIGHT
        bne   $9, $11, 1b
        nop
        lui   $8, 0xa440
        li    $9, 0x200000 + WIDTH * 2
        sw    $9, 4($8)
        li    $9, WIDTH
        sw    $9, 8($8)
        li    $9, 0x3e52239
        sw    $9, 0x14($8)
        li    $9, 0x20d
        sw    $9, 0x18($8)
        li    $9, 0xc15
        sw    $9, 0x1c($8)
        li    $9, 0xc150c15
        sw    $9, 0x20($8)
        li    $9, 0x6c02ec
        sw    $9, 0x24($8)
        li    $9, 0x2501ff
        sw    $9, 0x28($8)
        li    $9, 0xe0204
        sw    $9, 0x2c($8)
        li    $9, XSCALE
        sw    $9, 0x30($8)
        li    $9, YSCALE
        sw    $9, 0x34($8)
        li    $9, STATUS
        sw    $9, 0($8)
3:      b     3b
        nop

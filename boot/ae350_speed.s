# SPDX-License-Identifier: GPL-3.0-or-later
# The N64's side of study/ae350/speed.c: shows a picture of 320x240, starts the RSP, and until its BREAK, when DMEM's last word but
# one is not 0, reads the memory through its caches so that every read misses. Then it prints the results. It runs in DMEM; that one
# loop runs in the first cache.
        .set noreorder
        .set noat
        .text
        .word 0x80371240, 0xf, 0x80000400, 0, 0, 0, 0, 0
        .fill 32, 1, 0
start:  lui   $20, 0xb3ff
        lui   $21, 0xa460
        lui   $22, 0xa404
        lui   $8, 0xa400
        sw    $0, 0xffc($8)
        lui   $23, 0xa440               # the VI
        la    $9, video
        li    $10, 13
1:      lw    $11, 0($9)
        addiu $9, $9, 4
        lw    $12, 0($9)
        addiu $9, $9, 4
        addu  $11, $11, $23
        addiu $10, $10, -1
        bnez  $10, 1b
        sw    $12, 0($11)
        la    $9, hot                   # the loop, to 0000_0400
        lui   $10, 0xa000
        li    $11, 32
2:      lw    $12, 0($9)
        sw    $12, 0x400($10)
        addiu $9, $9, 4
        addiu $11, $11, -1
        bnez  $11, 2b
        addiu $10, $10, 4
        lui   $15, 0x8000
        cache 0x10, 0x400($15)          # nothing old of it
        cache 0x10, 0x420($15)
        cache 0x10, 0x440($15)
        cache 0x10, 0x460($15)
        move  $12, $15
        li    $13, 0x803fffe0
        la    $14, done
        li    $26, 703125000            # 15 seconds of Count
        li    $27, 0x64656164           # "dead"
        li    $9, 0x105
        sw    $9, 0x10($22)
        mfc0  $25, $9
        ori   $15, $15, 0x400
        jr    $15
        nop
        .balign 32
hot:    lw    $9, 0x10($22)
        andi  $9, $9, 2
        bnez  $9, 4f
        mfc0  $9, $9
        subu  $9, $9, $25
        sltu  $9, $26, $9
        bnez  $9, 5f
        lw    $9, 0xffc($8)
        beqz  $9, hot
        li    $10, 64
3:      lw    $11, 0($12)
        addiu $10, $10, -1
        bnez  $10, 3b
        addiu $12, $12, 32
        b     hot
        and   $12, $12, $13
4:      li    $27, 0x676f6f64           # "good"
5:      jr    $14
        nop
done:   move  $10, $27
        jal   put
        lui   $25, 0xa07f
        lw    $26, 0($25)
        sltiu $9, $26, 65
        bnez  $9, 6f
        nop
        li    $26, 0
6:      sll   $26, $26, 3
        addiu $26, $26, 4
7:      jal   hex
        lw    $16, 0($25)
        addiu $26, $26, -1
        bnez  $26, 7b
        addiu $25, $25, 4
        li    $10, 0x0a656e64           # "\nend"
        jal   put
        nop
        li    $10, 0x0a0a0a0a
        jal   put
        nop
12:     b     12b
        nop
video:  .word 0x04, 0x100000, 0x08, 320, 0x0c, 2, 0x14, 0x03e52239, 0x18, 0x20d, 0x1c, 0xc15, 0x20, 0x0c150c15, 0x24, 0x006c02ec
        .word 0x28, 0x002501ff, 0x2c, 0x000e0204, 0x30, 0x200, 0x34, 0x400, 0x00, 0x302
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

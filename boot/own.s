# SPDX-License-Identifier: GPL-3.0-or-later
# A cartridge for study/ae350/boot_test.sh, which starts it as a game for another CIC than the 6102, by boot/start.s. "good" if the
# cartridge has the same boot code as it was started with, and the RSP still takes a task and is over with it, once.
        .set noreorder
        .set noat
        .text
        .word 0x80371240, 0xf, 0x80000400, 0, 0, 0, 0, 0
        .fill 32, 1, 0
start:  lui   $20, 0xb3ff
        lui   $21, 0xa460
        lui   $22, 0xa404
        lui   $8, 0xa400                # what was started, in DMEM, and the cartridge
        lui   $9, 0xb000
        li    $11, 0xfc0 / 4
1:      lw    $12, 0x40($8)
        lw    $13, 0x40($9)
        bne   $12, $13, bad
        addiu $8, $8, 4
        addiu $11, $11, -1
        bnez  $11, 1b
        addiu $9, $9, 4
        lw    $9, 0x10($22)             # the RSP is halted, and nothing else is set
        li    $10, 1
        bne   $9, $10, bad
        lui   $9, 0xa400                # a task that is nothing here
        li    $10, 7
        sw    $10, 0xfc0($9)
        li    $10, 0x1000
        sw    $10, 0xfd4($9)
        li    $10, 0x2b05
        sw    $10, 0x10($22)
2:      lw    $9, 0x10($22)
        andi  $10, $9, 2
        beqz  $10, 2b
        nop
        andi  $10, $9, 0x200            # signal 2: it was taken for a task
        beqz  $10, bad
        nop
        li    $10, 0x676f6f64           # "good"
        b     put
        nop
bad:    li    $10, 0x62616420           # "bad "
put:    lw    $9, 0x10($21)
        andi  $9, $9, 3
        bnez  $9, put
        nop
        sw    $10, 0x20($20)
3:      lw    $9, 0x10($21)
        andi  $9, $9, 3
        bnez  $9, 3b
        nop
        li    $10, 0x0a0a0a0a
        sw    $10, 0x24($20)
4:      lw    $9, 0x10($21)
        andi  $9, $9, 3
        bnez  $9, 4b
        nop
        li    $9, 8
        sw    $9, 0x14($20)
5:      b     5b
        nop

        .balign 4096
        .fill 1048576, 1, 0

# SPDX-License-Identifier: GPL-3.0-or-later
# A cartridge for study/ae350/sim.sh: gives the RSP something to find, starts it, waits for its BREAK, and
# then sees whether a word that it had in its caches is the one the AE350 has written meanwhile.
        .set noreorder
        .set noat
        .text
        .word 0x80371240, 0xf, 0x80000400, 0, 0, 0, 0, 0
        .fill 32, 1, 0
start:  lui   $20, 0xb3ff
        lui   $21, 0xa460
        lui   $22, 0xa404
        lui   $23, 0x8032
        lui   $8, 0xa400                # DMEM and IMEM
        li    $9, 1
        sw    $9, 0xfc0($8)
        li    $9, 0x12345678
        sw    $9, 0xfc4($8)
        li    $9, 0xcafe0123
        sw    $9, 0x1000($8)
        li    $9, 0x55aa33cc
        sw    $9, 0x1ffc($8)
        li    $9, 0x0ddba11
        sw    $9, 0($23)                # the word, out to the second cache
        cache 0x19, 0($23)
        cache 0x11, 0($23)
        lw    $10, 0($23)
        bne   $9, $10, bad
        nop
        li    $9, 0x105                 # go: not halted, not broken, an interrupt on BREAK
        sw    $9, 0x10($22)
1:      cache 0x11, 0($23)              # read again and again
        lw    $11, 0($23)
        lw    $9, 0x10($22)
        andi  $9, $9, 2                 # broken
        beqz  $9, 1b
        nop
        cache 0x11, 0($23)
        lw    $11, 0($23)
        li    $9, 0x600d600d
        bne   $9, $11, bad
        nop
        lui   $9, 0xa430                # the interrupt
        lw    $9, 8($9)
        andi  $9, $9, 1
        beqz  $9, bad
        nop
        lw    $9, 0x10($22)             # signal 1, the interrupt's bit, broken, halted
        li    $10, 0x143
        bne   $9, $10, bad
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

# SPDX-License-Identifier: GPL-3.0-or-later
# A cartridge for study/ae350/share_test.sh, with rsp.c behind it. Games align what the RSP writes to 16 bytes, the N64's cache lines; the
# AE350's have 32. Here a sound task saves 16 bytes again and again and the CPU counts in the other 16 of that line meanwhile: once
# before them and once behind. "good" if no count was lost and what the task saved is there.
        .set noreorder
        .set noat
        .equ LINE, 0x140000             # the line, and 0x100 further the other way round
        .equ FROM, 0x141000             # what is saved
        .equ LIST, 0x142000
        .equ DATA, 0x143000             # the sound program's data, by which rsp-hle knows it
        .equ SAVES, 400
        .text
        .word 0x80371240, 0xf, 0x80000400, 0, 0, 0, 0, 0
        .fill 32, 1, 0
start:  lui   $20, 0xb3ff
        lui   $21, 0xa460
        lui   $22, 0xa404
        lui   $8, 0xa000 + (DATA >> 16)
        li    $9, 1
        sw    $9, DATA & 0xffff($8)
        li    $9, 0xf0000f00
        sw    $9, (DATA & 0xffff) + 0x30($8)
        li    $9, 0x1e24138c
        sw    $9, (DATA & 0xffff) + 0x28($8)
        li    $23, 0x12345678
        sw    $23, FROM & 0xffff($8)
        sw    $23, (FROM & 0xffff) + 4($8)
        sw    $23, (FROM & 0xffff) + 8($8)
        sw    $23, (FROM & 0xffff) + 12($8)
        li    $18, 0                    # 0: it saves behind the count, 1: before it
round:  lui   $8, 0xa000 + (LIST >> 16)
        ori   $8, $8, LIST & 0xffff
        li    $9, 0x08000000            # SETBUFF: from and to 0, 16 bytes
        sw    $9, 0($8)
        li    $9, 16
        sw    $9, 4($8)
        li    $9, 0x04000000            # LOADBUFF
        sw    $9, 8($8)
        li    $9, FROM
        sw    $9, 12($8)
        li    $19, LINE                 # $19: where it saves, $17: where the count is
        bnez  $18, 1f
        addiu $17, $19, 0
        addiu $19, $19, 16
        b     2f
        nop
1:      addiu $17, $19, 0x110
        addiu $19, $19, 0x100
2:      li    $10, SAVES
        li    $9, 0x06000000            # SAVEBUFF
3:      sw    $9, 16($8)
        sw    $19, 20($8)
        addiu $10, $10, -1
        bnez  $10, 3b
        addiu $8, $8, 8
        lui   $10, 0xa000
        or    $17, $17, $10
        or    $19, $19, $10
        sw    $0, 0($17)
        sw    $0, 12($19)
        lui   $9, 0xa400                # the task
        li    $10, 2
        sw    $10, 0xfc0($9)
        sw    $0, 0xfc4($9)
        sw    $0, 0xfc8($9)
        li    $10, 0xd0
        sw    $10, 0xfcc($9)
        lui   $10, 2
        sw    $10, 0xfd0($9)
        li    $10, 0x1000
        sw    $10, 0xfd4($9)
        li    $10, DATA
        sw    $10, 0xfd8($9)
        li    $10, 0x800
        sw    $10, 0xfdc($9)
        li    $10, LIST
        sw    $10, 0xff0($9)
        li    $10, SAVES * 8 + 16
        sw    $10, 0xff4($9)
        li    $10, 0x2b05               # not halted, not broken, an interrupt on BREAK; signals 0 to 2 off
        sw    $10, 0x10($22)
        move  $16, $0                   # the count
4:      addiu $16, $16, 1
        lw    $10, 0($17)               # what was there, or it was lost
        addiu $11, $16, -1
        bne   $10, $11, lost
        nop
        sw    $16, 0($17)
        lw    $9, 0x10($22)
        andi  $9, $9, 2
        beqz  $9, 4b
        nop
        lw    $10, 0($17)
        bne   $10, $16, lost
        slti  $11, $16, 20              # it did count meanwhile
        bnez  $11, lost
        lw    $10, 12($19)
        bne   $10, $23, bad
        nop
        beqz  $18, round
        li    $18, 1
        li    $10, 0x676f6f64           # "good"
        b     put
        nop
lost:   li    $10, 0x6c6f7374           # "lost"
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

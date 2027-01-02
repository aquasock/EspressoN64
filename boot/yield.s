# SPDX-License-Identifier: GPL-3.0-or-later
# A cartridge for study/ae350/yield_test.sh, with rsp.c behind it: one list of triangles drawn twice, first in peace and then with
# the RSP asked for again and again, another task in between each time. "good" if the pictures are the same and it yielded.
        .set noreorder
        .set noat
        .equ TRIS, 250
        .equ LIST, 0x100000             # the display list, 0x110000 what it points to, 0x120000 the "microcode's data"
        .equ OUT, 0x130000              # the RDP's list: short, so that it is used more than once
        .equ KEEP, 0                    # where a program keeps what it needs to go on after it yielded, and how large that is
        .equ KEEP_SIZE, 0
        .equ ORDER, 0                   # 1: the RDP may say that the picture is done only after the RSP is over, as for a task without a buffer
        .equ PICS, 0x200000             # two pictures, 0x40000 apart
        .text
        .word 0x80371240, 0xf, 0x80000400, 0, 0, 0, 0, 0
        .fill 32, 1, 0
start:  lui   $8, 0xa400                # it works from the RDRAM, cached
        lui   $9, 0xa000
        li    $11, 0xf00 / 4
1:      lw    $12, 0($8)
        sw    $12, 0x1000($9)
        addiu $8, $8, 4
        addiu $11, $11, -1
        bnez  $11, 1b
        addiu $9, $9, 4
        lui   $9, 0x8000
        addiu $9, $9, 0x1000 + main - 0xa4000000
        jr    $9
        nop
main:   lui   $20, 0xb3ff               # from here on only bal: jal would go into DMEM, where the RDP's list may be
        lui   $21, 0xa460
        lui   $22, 0xa404
        lui   $8, 0xa400
        addiu $9, $8, table - 0xa4000000
        lui   $10, 0xa011               # matrix, viewport, name
        li    $11, (table_end - table) / 4
1:      lw    $12, 0($9)
        sw    $12, 0($10)
        addiu $9, $9, 4
        addiu $11, $11, -1
        bnez  $11, 1b
        addiu $10, $10, 4
        lui   $10, 0xa012
        addiu $9, $8, name - 0xa4000000
        li    $11, 8
1:      lw    $12, 0($9)
        sw    $12, 0($10)
        addiu $9, $9, 4
        addiu $11, $11, -1
        bnez  $11, 1b
        addiu $10, $10, 4
        lui   $10, 0xa011               # 32 vertices, anywhere
        ori   $10, $10, 0x1000
        li    $16, 12345
        li    $11, 32
1:      bal   rand
        nop
        andi  $12, $16, 0xff            # x, y: -128 to 127
        addiu $12, $12, -128
        sll   $12, $12, 16
        srl   $13, $16, 8
        andi  $13, $13, 0xff
        addiu $13, $13, -128
        andi  $13, $13, 0xffff
        or    $12, $12, $13
        sw    $12, 0($10)
        sw    $0, 4($10)
        sw    $0, 8($10)
        bal   rand
        nop
        ori   $12, $16, 0xff
        sw    $12, 12($10)
        addiu $11, $11, -1
        bnez  $11, 1b
        addiu $10, $10, 16
        lui   $10, 0xa010               # the list
        addiu $9, $8, head - 0xa4000000
        li    $11, (head_end - head) / 4
1:      lw    $12, 0($9)
        sw    $12, 0($10)
        addiu $9, $9, 4
        addiu $11, $11, -1
        bnez  $11, 1b
        addiu $10, $10, 4
        li    $11, TRIS
        lui   $13, 0xbf00
1:      bal   rand
        nop
        li    $12, 0x3e3e3e             # three of the vertices, twice their number
        and   $12, $16, $12
        sw    $13, 0($10)
        sw    $12, 4($10)
        addiu $11, $11, -1
        bnez  $11, 1b
        addiu $10, $10, 8
        lui   $12, 0xe900               # the RDP's end, the list's end
        sw    $12, 0($10)
        sw    $0, 4($10)
        .if ORDER                       # commands that do nothing, for long enough that the RDP gets to its end before them
        li    $11, 6000
1:      sw    $0, 8($10)
        sw    $0, 12($10)
        addiu $11, $11, -1
        bnez  $11, 1b
        addiu $10, $10, 8
        .endif
        lui   $12, 0xb800
        sw    $12, 8($10)
        sw    $0, 12($10)

        move  $19, $0                   # which picture
        move  $18, $0                   # how often it yielded
draw:   lui   $9, 0xa010                # the colour image: the sixth command
        sll   $10, $19, 18
        lui   $11, PICS >> 16
        addu  $10, $10, $11
        sw    $10, 0x2c($9)
        lui   $9, 0xa430                # no RDP interrupt left
        li    $10, 0x800
        sw    $10, 0($9)
        move  $17, $0                   # the task's flags
        li    $4, 1
again:  bal   go
        nop
        beqz  $19, wait
        nop
        li    $11, 2000                 # and now it is asked for
1:      bnez  $11, 1b
        addiu $11, $11, -1
        li    $9, 0x400
        sw    $9, 0x10($22)
wait:   bal   broken
        nop
        andi  $10, $9, 0x100            # signal 1: it yielded
        beqz  $10, over
        nop
        beqz  $19, bad                  # not asked for
        nop
        addiu $18, $18, 1
        li    $4, 7                     # another task: one that is nothing here, over at once
        move  $17, $0
        bal   go
        nop
        bal   broken
        nop
        li    $4, 1
        b     again
        li    $17, 1
over:   lui   $9, 0xa430                # the RDP too
        lw    $10, 8($9)
        andi  $10, $10, 0x20
        beqz  $10, over
        nop
        beqz  $19, draw
        li    $19, 1

        slti  $9, $18, 4
        bnez  $9, bad
        nop
        lui   $9, 0xa000 + (PICS >> 16)
        lui   $10, 0xa004 + (PICS >> 16)
        li    $11, 320 * 240 / 2
        move  $14, $0
1:      lw    $12, 0($9)
        lw    $13, 0($10)
        bne   $12, $13, bad
        addiu $9, $9, 4
        lui   $15, 0x55aa
        beq   $12, $15, 2f              # and something is drawn
        nop
        beqz  $12, 2f
        nop
        addiu $14, $14, 1
2:      addiu $11, $11, -1
        bnez  $11, 1b
        addiu $10, $10, 4
        slti  $14, $14, 2000
        bnez  $14, bad
        nop
        li    $10, 0x676f6f64           # "good"
        b     put
        nop
early:  li    $10, 0x73796e63           # "sync"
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

rand:   sll   $15, $16, 13
        xor   $16, $16, $15
        srl   $15, $16, 17
        xor   $16, $16, $15
        sll   $15, $16, 5
        jr    $31
        xor   $16, $16, $15
go:     lui   $9, 0xa400                # task $4 with flags $17
        sw    $4, 0xfc0($9)
        sw    $17, 0xfc4($9)
        lui   $10, 0x0000
        sw    $10, 0xfc8($9)
        li    $10, 0xd0
        sw    $10, 0xfcc($9)
        sll   $10, $4, 16               # its program's address: rsp-hle knows a task again by that
        sw    $10, 0xfd0($9)
        li    $10, 0x1000
        sw    $10, 0xfd4($9)
        li    $10, 0x120000
        sw    $10, 0xfd8($9)
        li    $10, 0x800
        sw    $10, 0xfdc($9)
        li    $10, OUT
        sw    $10, 0xfe8($9)
        li    $10, OUT + 0x3800
        sw    $10, 0xfec($9)
        li    $10, LIST
        sw    $10, 0xff0($9)
        li    $10, 0x1000
        sw    $10, 0xff4($9)
        li    $10, KEEP
        sw    $10, 0xff8($9)
        li    $10, KEEP_SIZE
        sw    $10, 0xffc($9)
        li    $10, 0x2b05               # not halted, not broken, an interrupt on BREAK; signals 0 to 2 off
        jr    $31
        sw    $10, 0x10($22)
broken: lui   $12, 0xa430               # the RDP's interrupt, looked at first
        lw    $12, 8($12)
        lw    $9, 0x10($22)
        andi  $10, $9, 2
        beqz  $10, broken
        andi  $12, $12, 0x20
        li    $10, ORDER
        beqz  $10, 1f
        nop
        bnez  $12, early
        nop
1:        jr    $31
        nop
        .balign 8
table:  .word 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000001   # 1/128 and w = 1
        .word 0x02000000, 0x00000000, 0x00000200, 0x00000000, 0x00000000, 0x02000000, 0x00000000, 0x00000000
        .word 0x00010000, 0x00000000, 0x00000001, 0x00000000, 0x00000000, 0x00010000, 0x00000000, 0x00000001   # 1
        .word 0, 0, 0, 0, 0, 0, 0, 0
        .word 0x028001e0, 0x01ff0000, 0x028001e0, 0x01ff0000                                    # the viewport
table_end:
name:   .ascii "RSP Gfx ucode F3DEX  1.21 test  "
head:   .word 0x03800010, 0x00110080, 0x01030040, 0x00110040, 0x01020040, 0x00110000            # viewport, projection, model
        .word 0xed000000, 0x005003c0, 0xef0000ff, 0x00000000                                    # scissor; one cycle, no blending
        .word 0xff10013f, 0x00200000, 0xfcffffff, 0xfffe7838, 0x0400801f, 0x00111000            # image; the shade's colour; 32 vertices
head_end:
        .balign 4096
        .fill 1048576, 1, 0

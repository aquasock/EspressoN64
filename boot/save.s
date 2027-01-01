# SPDX-License-Identifier: GPL-3.0-or-later
# A cartridge for study/ae350/save_test.sh, with what it saves in as KIND, n64_sys.v's number for it: prints the first and the last
# word of what was saved, writes near the start and at the end, prints both places read back, and "Done".
        .set noreorder
        .set noat
        .text
        .word 0x80371240, 0xf, 0x80000400, 0, 0, 0, 0, 0
        .fill 32, 1, 0
start:  lui   $20, 0xb3ff
        lui   $21, 0xa460
        lui   $22, 0xa480
        lui   $23, 0xa010               # what is read, and 400 on what is written
        li    $8, 0xa1b2c3d4
        li    $9, 32
        addiu $10, $23, 0x400
1:      sw    $8, 0($10)
        addiu $8, $8, 0x0101
        addiu $9, $9, -1
        bnez  $9, 1b
        addiu $10, $10, 4
.if KIND <= 2
  .if KIND == 1
        .set LAST, 63
  .else
        .set LAST, 255
  .endif
        jal   ee_read
        li    $4, 0
        lw    $16, 8($23)
        jal   hex
        nop
        li    $4, LAST
        jal   ee_read
        nop
        lw    $16, 12($23)
        jal   hex
        nop
        jal   ee_write
        li    $4, 1
        li    $4, LAST
        jal   ee_write
        nop
        jal   ee_read
        li    $4, 1
        lw    $16, 8($23)
        jal   hex
        nop
        li    $4, LAST
        jal   ee_read
        nop
        lw    $16, 12($23)
        jal   hex
        nop
.else
  .if KIND == 3
        .set LAST, 0x8000 - 128
  .elseif KIND == 4
        .set LAST, 0x18000 - 128
  .else
        .set LAST, 0x20000 - 128
        lui   $25, 0xa801               # Flash: to be read
        lui   $8, 0xf000
        sw    $8, 0($25)
  .endif
        jal   in
        li    $4, 0
        lw    $16, 0($23)
        jal   hex
        nop
        li    $4, LAST
        jal   in
        nop
        lw    $16, 124($23)
        jal   hex
        nop
        jal   out
        li    $4, 128
        li    $4, LAST
        jal   out
        nop
  .if KIND == 5
        lui   $8, 0xf000
        sw    $8, 0($25)
  .endif
        jal   in
        li    $4, 128
        lw    $16, 0($23)
        jal   hex
        nop
        li    $4, LAST
        jal   in
        nop
        lw    $16, 124($23)
        jal   hex
        nop
.endif
        li    $10, 0x446f6e65           # "Done"
        jal   put
        nop
        li    $10, 0x20202020
        jal   put
        nop
3:      b     3b
        nop
# 128 bytes at $4 of the save
in:     move  $26, $31
        lui   $8, 0x0010
        sw    $8, 0($21)
        lui   $8, 0x0800
        addu  $8, $8, $4
        sw    $8, 4($21)
        li    $8, 127
        sw    $8, 12($21)
        jal   wait
        nop
        jr    $26
        nop
out:    move  $26, $31
.if KIND == 5
        srl   $24, $4, 7
        lui   $8, 0x4b00
        or    $8, $8, $24
        sw    $8, 0($25)                # the page to clear
        jal   wait
        lui   $8, 0x7800
        sw    $8, 0($25)
        jal   wait
        lui   $8, 0xd200
        sw    $8, 0($25)
        jal   slow
        nop
        lui   $8, 0xb400
        sw    $8, 0($25)
        li    $4, 0
.endif
        lui   $8, 0x0010
        ori   $8, $8, 0x0400
        sw    $8, 0($21)
        lui   $8, 0x0800
        addu  $8, $8, $4
        sw    $8, 4($21)
        li    $8, 127
        sw    $8, 8($21)
        jal   wait
        nop
.if KIND == 5
        lui   $8, 0xa500
        or    $8, $8, $24
        sw    $8, 0($25)
        jal   wait
        lui   $8, 0xd200
        sw    $8, 0($25)
        jal   slow
        nop
.endif
        jr    $26
        nop
slow:   li    $9, 6000
8:      bnez  $9, 8b
        addiu $9, $9, -1
        jr    $31
        nop
# the block of 8 bytes $4: what it brings is at 8($23)
ee_read: move $26, $31
        sw    $0, 0($23)
        li    $8, 0x02080400
        or    $8, $8, $4
        sw    $8, 4($23)
        li    $8, -1
        sw    $8, 8($23)
        sw    $8, 12($23)
        lui   $8, 0xfe00
        b     ee
        sw    $8, 16($23)
ee_write: move $26, $31
        sw    $0, 0($23)
        li    $8, 0x0a010500
        or    $8, $8, $4
        sw    $8, 4($23)
        lw    $8, 0x400($23)
        sw    $8, 8($23)
        lw    $8, 0x404($23)
        sw    $8, 12($23)
        li    $8, 0xfffe0000
        sw    $8, 16($23)
ee:     li    $9, 20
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
        sw    $25, 0x10($22)
        jal   si
        nop
        sw    $8, 0($22)
        sw    $25, 4($22)
        jal   si
        nop
        jr    $26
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

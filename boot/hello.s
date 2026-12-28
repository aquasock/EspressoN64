# SPDX-License-Identifier: GPL-3.0-or-later
# A cartridge that only talks: its boot code, run from the RSP's memory as any
# cartridge's is, writes a word to the debug window, reads it back, and prints.
        .set noreorder
        .set noat
        .text
        .word 0x80371240, 0xf, 0x80000400, 0, 0, 0, 0, 0
        .fill 32, 1, 0
start:  lui   $20, 0xb3ff
        lui   $21, 0xa460
        li    $8, 0x12345678
        jal   wait
        nop
        sw    $8, 0x20($20)
        jal   wait
        nop
        lw    $9, 0x20($20)             # as nemu64-test finds the window
        li    $10, 0x4e6f200a           # "No \n"
        bne   $8, $9, 1f
        nop
        li    $10, 0x5965730a           # "Yes\n"
1:      move  $16, $9
        jal   put
        nop
        jal   hex                       # what was read
        nop
        lui   $9, 0xa430                # and the MI's version, over the bus
        lw    $16, 4($9)
        jal   hex
        nop
        li    $10, 0x446f6e65           # "Done"
        jal   put
        nop
2:      b     2b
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
        .fill 1048576, 1, 0

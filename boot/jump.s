# SPDX-License-Identifier: GPL-3.0-or-later
# For sim/sys_sim --elf: starts a program that is already in the RDRAM, with what
# libdragon's boot code leaves behind (the memory's size, the TV, the ELF's place).
        .set noreorder
        .set noat
        .text
        .word 0x80371240, 0xf, 0x80000400, 0, 0, 0, 0, 0
        .fill 32, 1, 0
start:  lui   $8, 0xa400
        lui   $9, 0x0080
        sw    $9, 0($8)
        li    $9, 0x00010000
        sw    $9, 8($8)
        li    $9, 0x00190000
        sw    $9, 12($8)
        lui   $9, 0xb000                # the entry point, from the header
        lw    $10, 8($9)
        lui   $29, 0x8080
        addiu $29, $29, -16
        jr    $10
        nop
        .balign 4096
        .fill 1048576, 1, 0

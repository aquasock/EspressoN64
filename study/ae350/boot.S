# SPDX-License-Identifier: GPL-3.0-or-later
# The AE350's first instructions, in one block RAM at its reset vector. The first time that the N64 starts its RSP, the
# cartridge is in the DDR3: the program is looked for behind it, on every 64 KiB (pack.py), put at 1C00_0000 of the DDR3 and
# started. {magic, magic, bytes, the sum of its words, entry, 0, 0, 0}, and the program, all in 32 bits. Without a program the
# RSP stops at once with BREAK, each time it is started. No caches, no compressed instructions.
    .globl _start
_start:
    csrw mie, zero
    li   s0, 0xe8008000             # whether the RSP runs
    li   s1, 0xe8004000
1:  lw   t0, 0(s0)
    beqz t0, 1b
    li   a0, 0x51000000             # the cartridge, of up to 64 MiB
    li   a1, 0x55010000
    li   a2, 0x10000
    li   t1, 0x31505352             # "RSP1"
    li   t2, 0x30353341             # "A350"
2:  lw   t0, 0(a0)
    bne  t0, t1, 4f
    lw   t0, 4(a0)
    bne  t0, t2, 4f
    lw   a3, 8(a0)
    li   t0, 0x200000
    bgtu a3, t0, 4f
    lw   a4, 12(a0)
    lw   a5, 16(a0)
    addi t3, a0, 32
    li   t4, 0x5c000000
    add  a3, a3, t4
3:  lw   t0, 0(t3)
    sw   t0, 0(t4)
    sub  a4, a4, t0
    addi t3, t3, 4
    addi t4, t4, 4
    bltu t4, a3, 3b
    bnez a4, 4f
    fence
    fence.i
    jr   a5
4:  add  a0, a0, a2
    bltu a0, a1, 2b
    li   t0, 1
    sw   t0, 0(s1)
5:  lw   t0, 0(s0)
    bnez t0, 5b
    j    1b

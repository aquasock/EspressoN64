# SPDX-License-Identifier: GPL-3.0-or-later
# speed.c's start, at 5C00_0000, a0 = its header behind the cartridge. A trap: the instruction is passed over and noted.
    .section .text.start, "ax"
    .globl _start
_start:
    csrw mie, zero
    csrci mstatus, 8
    la   t0, trap
    csrw mtvec, t0
    li   sp, 0x5c200000
    la   t0, __bss_start
    la   t1, __bss_end
1:  bgeu t0, t1, 2f
    sw   zero, 0(t0)
    addi t0, t0, 4
    j    1b
2:  j    speed
    .balign 4
trap:
    csrw mscratch, t0
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    la   t0, trapped
    sw   t0, 0(t0)
    csrr t0, mscratch
    mret

# SPDX-License-Identifier: GPL-3.0-or-later
# rsp.c's start, at 5C00_0000. A trap or the alarm: noted, and caught() ends it.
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
2:  j    rsp
    .balign 4
trap:
    csrw mscratch, t0
    la   t0, trap_ra
    sw   ra, 0(t0)
    csrr ra, mcause
    la   t0, trap_why
    sw   ra, 0(t0)
    csrr ra, mepc
    la   t0, trap_pc
    sw   ra, 0(t0)
    csrr ra, mtval
    la   t0, trap_val
    sw   ra, 0(t0)
    li   sp, 0x5c300000
    j    caught

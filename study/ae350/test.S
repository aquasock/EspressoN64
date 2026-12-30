# SPDX-License-Identifier: GPL-3.0-or-later
# test.c's start, at 5C00_0000: the stack 1 MiB above, no caches yet.
    .section .text.start, "ax"
    .globl _start
_start:
    csrw mie, zero
    csrci mstatus, 8
    la   t0, trap
    csrw mtvec, t0
    li   sp, 0x5c100000
    la   t0, __bss_start
    la   t1, __bss_end
1:  bgeu t0, t1, 2f
    sw   zero, 0(t0)
    addi t0, t0, 4
    j    1b
2:  call main
3:  j    3b
    .balign 4
trap:
    csrr a0, mcause
    csrr a1, mepc
    csrr a2, mtval
    call fault
4:  j    4b

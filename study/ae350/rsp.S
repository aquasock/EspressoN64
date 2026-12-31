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
# stack_swap(uint32_t* from, uint32_t to): this stack's pointer into *from, and on with the other. ilp32: no float is kept over a call
    .globl stack_swap
stack_swap:
    addi sp, sp, -64
    sw   ra, 0(sp)
    sw   s0, 4(sp)
    sw   s1, 8(sp)
    sw   s2, 12(sp)
    sw   s3, 16(sp)
    sw   s4, 20(sp)
    sw   s5, 24(sp)
    sw   s6, 28(sp)
    sw   s7, 32(sp)
    sw   s8, 36(sp)
    sw   s9, 40(sp)
    sw   s10, 44(sp)
    sw   s11, 48(sp)
    sw   sp, 0(a0)
    mv   sp, a1
    lw   ra, 0(sp)
    lw   s0, 4(sp)
    lw   s1, 8(sp)
    lw   s2, 12(sp)
    lw   s3, 16(sp)
    lw   s4, 20(sp)
    lw   s5, 24(sp)
    lw   s6, 28(sp)
    lw   s7, 32(sp)
    lw   s8, 36(sp)
    lw   s9, 40(sp)
    lw   s10, 44(sp)
    lw   s11, 48(sp)
    addi sp, sp, 64
    ret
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

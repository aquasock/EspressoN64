# SPDX-License-Identifier: GPL-3.0-or-later
# The AE350's first instructions, in one block RAM at its reset vector: waits until a program stands in the DDR3 above the
# console's part, and goes there. {"RSP1", entry} at 1C00_0000 of the DDR3.
    .globl _start
_start:
    csrw mie, zero
    li   t0, 0x5c000000
    li   t1, 0x31505352
1:  li   t2, 2000                   # not faster: it is the console's memory
2:  addi t2, t2, -1
    bnez t2, 2b
    lw   t2, 0(t0)
    bne  t2, t1, 1b
    lw   t2, 4(t0)
    fence
    fence.i
    jr   t2

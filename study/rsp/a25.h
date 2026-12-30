// SPDX-License-Identifier: GPL-3.0-or-later
// The A25's DSP instructions SWAP8 (the bytes of each half) and SWAP16 (the halves), one after the other. Their opcode is 7F, which
// the assembler takes for the start of a longer instruction, so they are put together here, with the registers' numbers by their names.
#pragma once
__asm__(".set r_zero,0\n.set r_ra,1\n.set r_sp,2\n.set r_gp,3\n.set r_tp,4\n.set r_t0,5\n.set r_t1,6\n.set r_t2,7\n.set r_s0,8\n.set r_s1,9\n.set r_a0,10\n.set r_a1,11\n.set r_a2,12\n.set r_a3,13\n.set r_a4,14\n.set r_a5,15\n.set r_a6,16\n.set r_a7,17\n.set r_s2,18\n.set r_s3,19\n.set r_s4,20\n.set r_s5,21\n.set r_s6,22\n.set r_s7,23\n.set r_s8,24\n.set r_s9,25\n.set r_s10,26\n.set r_s11,27\n.set r_t3,28\n.set r_t4,29\n.set r_t5,30\n.set r_t6,31\n");
#define A25_BSWAP32(v) __asm__(".4byte 0xad80007f | r_%0 << 7 | r_%0 << 15, 0xad90007f | r_%0 << 7 | r_%0 << 15" : "+r"(v))

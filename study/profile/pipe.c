// SPDX-License-Identifier: GPL-3.0-or-later
/* the console's own caches (imiss, dmiss; ld = the load misses of a cache its stores bring nothing into), and behind them a second one of 256 KiB (i2+d2) or 128 KiB (fp), 2 ways of 32 bytes */
#include "prof.h"
struct prof prof;
static uint32_t ni[512], nd[512], A[4096][2], B[2048][2], rn = 1;
static int two(uint32_t* t, uint32_t l) { if (t[0] == l + 1 || t[1] == l + 1) return 1; rn = rn * 1103515245 + 12345; t[rn >> 30 & 1] = l + 1; return 0; }
static void l2(uint32_t p, uint64_t* c) { uint32_t l = p >> 5; if (!two(A[l & 4095], l)) (*c)++; if (!two(B[l & 2047], l)) prof.fp++; }
static struct { uint32_t pc, t; int k; } btb[512];
/* ticks lost, beside one for each instruction and beside misses. ldst8 = both CPUs: multiply, divide, floating point;
   i64 = a VR4300's load-use; cop0 = study/core/core.v's: load-use, shift-use, branches taken, branches guessed wrong */
static uint32_t lpc = 1, o1, o2; static int d1, d2, k1, k2;            /* the last two: register written; 1 load, 2 shift */
static unsigned char bh[2048]; static uint32_t ras[8]; static int have; static uint32_t ptg; static int pt;
static struct { int on, taken, fast; uint32_t tgt, pc; } p1, p2;
uint64_t wrongs, takens;
static int srcs(uint32_t i, int* a, int* b) { unsigned m = i >> 26; *a = i >> 21 & 31; *b = m == 0 || (m >= 4 && m <= 5) || (m >= 20 && m <= 21) || (m >= 40 && m < 47) || m == 63 ? i >> 16 & 31 : 0; if (m == 2 || m == 3 || m == 15 || (m >= 16 && m < 20)) *a = 0; if (m >= 17 && m < 19 && (i >> 21 & 31) >= 4 && (i >> 21 & 31) <= 6) *b = i >> 16 & 31; if (m == 0 && (i & 63) < 4) *a = 0; return 0; }
static void pipe_(uint32_t pc, uint32_t op) {
    if (p2.on) {                                                     /* where did the branch two back really go */
        int t = pc != p2.pc + 8; if (pc == p2.pc || pc == p2.pc + 4) t = p2.taken;
        int ok = p2.taken ? pc == p2.tgt : !t; if (p2.on == 2) { unsigned char* h = &bh[p2.pc >> 2 & 2047]; if (t) { if (*h < 3) ++*h; } else if (*h) --*h; }
        if (!ok) { prof.cop0 += 5; if (p2.on == 1) prof.div += 5; } else if (p2.taken && !p2.fast) { prof.cop0++; prof.br++; }
        if (t && (pc != p2.pc + 4)) { btb[p2.pc >> 2 & 511].pc = p2.pc >> 11 & 255 | 256; btb[p2.pc >> 2 & 511].t = pc; }
    }
    p2 = p1; p1.on = 0;
    int a, b; srcs(op, &a, &b); unsigned m = op >> 26, f = op & 63, w = 0, k = 0;
    int h1 = d1 && (a == d1 || b == d1), h2 = d2 && (a == d2 || b == d2);
    int lost = h1 && k1 == 1 ? 2 : h1 && k1 == 2 ? 1 : h2 && k2 == 1 ? 1 : 0; prof.cop0 += lost;  if (h1 && k1 == 1) prof.i64++;
    if (m >= 32 && m < 40 || m == 55) { w = op >> 16 & 31; k = 1; }
    else if (m == 0) { w = op >> 11 & 31; if (f < 8 || (f >= 0x14 && f < 0x18) || f >= 0x38) k = 2; if (f == 8 || (f >= 0x18 && f < 0x20)) w = 0; }
    else if (m >= 8 && m < 16 || m == 24 || m == 25) w = op >> 16 & 31;
    else if (m == 17 && (op >> 21 & 31) < 3) { w = op >> 16 & 31; k = 1; }
    if (lost) { d2 = lost > 1 ? 0 : d1; k2 = lost > 1 ? 0 : k1; } else { d2 = d1; k2 = k1; } d1 = w; k1 = k;
    /* branches */
    uint32_t bt = pc + 4 + ((uint32_t)(int32_t)(int16_t)op << 2);
    if (m == 2 || m == 3) { p1.on = 1; p1.taken = 1; p1.tgt = (pc & 0x10000000) | (op & 0x3ffffff) << 2; }
    else if (m == 0 && f == 8 && (op >> 21 & 31) == 31) { p1.on = 1; p1.taken = 1; p1.tgt = ras[0]; for (int z = 0; z < 7; z++) ras[z] = ras[z + 1]; }
    else if (m == 0 && (f == 8 || f == 9)) { p1.on = 1; p1.taken = 0; if (btb[pc >> 2 & 511].pc == (pc >> 11 & 255 | 256)) { p1.taken = 1; p1.tgt = btb[pc >> 2 & 511].t; } }
    else if (m == 1 || (m >= 4 && m <= 7) || (m >= 20 && m <= 23) || (m == 17 && (op >> 21 & 31) == 8)) { p1.on = 2; p1.taken = bh[pc >> 2 & 2047] >> 1; p1.tgt = bt & 0x1fffffff; }
    p1.fast = btb[pc >> 2 & 511].pc == (pc >> 11 & 255 | 256); p1.pc = pc; if (m == 3 || (m == 0 && f == 9)) { for (int z = 7; z; z--) ras[z] = ras[z - 1]; ras[0] = pc + 8; }
    /* both */
    if (m == 0 && f >= 24 && f < 32) prof.ldst8 += (f == 24 || f == 25) ? 4 : (f == 28 || f == 29) ? 7 : f < 28 ? 36 : 68;
    if (m == 17 && (op >> 21 & 31) >= 16) { int d = (op >> 21 & 31) == 17; prof.ldst8 += f < 2 ? 2 : f == 2 ? (d ? 7 : 4) : f < 5 ? (d ? 57 : 28) : f < 8 ? 0 : f < 48 ? 4 : 0; }
}
void prof_ins(uint32_t pc, uint32_t op) {
    prof.ins++; pc &= 0x1fffffff; uint32_t l = pc >> 5;
    pipe_(pc, op);
    if (ni[l & 511] != l + 1) { ni[l & 511] = l + 1; prof.imiss++; l2(pc, &prof.i2); }
}
static int look(uint32_t* t, uint32_t l) { return t[0] == l + 1 || t[1] == l + 1; }
/* stores go through both caches and bring nothing in; i64 stays the VR4300's */
void prof_data(uint32_t p, int wr, uint32_t mask) {
    p &= 0x1fffffff; if (p >= 0x800000) { prof.io++; return; }
    static uint32_t rd[512]; uint32_t l = p >> 4;
    if (nd[l & 511] != l + 1) { nd[l & 511] = l + 1; prof.dmiss++; }
    if (wr) { static uint32_t cb; prof.st++; if (cb != p >> 5) { cb = p >> 5; prof.mul++; } return; }
    if (rd[l & 511] != l + 1) { rd[l & 511] = l + 1; prof.ld++; l2(p, &prof.d2); }
}

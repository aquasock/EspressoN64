// SPDX-License-Identifier: GPL-3.0-or-later
/* the console's own caches (imiss, dmiss), and behind them a 256 KiB (i2+d2) and a 128 KiB (i64) second level, 4 ways of 32 bytes */
#include "prof.h"
struct prof prof;
static uint32_t ni[512], nd[512], A[2048][4], B[1024][4];
static inline int four(uint32_t* t, uint32_t l) { uint32_t v = l + 1; if (t[0] == v) return 1; int i = 1; while (i < 4 && t[i] != v) i++; int h = i < 4; if (!h) i = 3; for (; i; i--) t[i] = t[i-1]; t[0] = v; return h; }
static void l2(uint32_t p, uint64_t* c) { uint32_t l = p >> 5; if (!four(A[l & 2047], l)) (*c)++;  }

/* ticks lost, beside one for each instruction and beside misses. ldst8 = both CPUs: multiply, divide, floating point;
   i64 = a VR4300's load-use; cop0 = build/core/core.v's: load-use, shift-use, branches taken, branches guessed wrong */
static uint32_t lpc = 1, o1, o2; static int d1, d2, k1, k2;            /* the last two: register written; 1 load, 2 shift */
static unsigned char bh[2048]; static uint32_t ras[4]; static int have; static uint32_t ptg; static int pt;
static struct { int on, taken; uint32_t tgt, pc; } p1, p2;
uint64_t wrongs, takens;
static int srcs(uint32_t i, int* a, int* b) { unsigned m = i >> 26; *a = i >> 21 & 31; *b = m == 0 || (m >= 4 && m <= 5) || (m >= 20 && m <= 21) || (m >= 40 && m < 47) || m == 63 ? i >> 16 & 31 : 0; if (m == 2 || m == 3 || m == 15 || (m >= 16 && m < 20)) *a = 0; if (m >= 17 && m < 19 && (i >> 21 & 31) >= 4 && (i >> 21 & 31) <= 6) *b = i >> 16 & 31; if (m == 0 && (i & 63) < 4) *a = 0; return 0; }
static void pipe_(uint32_t pc, uint32_t op) {
    if (p2.on) {                                                     /* where did the branch two back really go */
        int t = pc != p2.pc + 8; if (pc == p2.pc || pc == p2.pc + 4) t = p2.taken;
        int ok = p2.taken ? pc == p2.tgt : !t; if (p2.on == 2) { unsigned char* h = &bh[p2.pc >> 2 & 2047]; if (t) { if (*h < 3) ++*h; } else if (*h) --*h; }
        if (!ok) { prof.cop0 += 5; prof.mul += 5; if (p2.on == 1) prof.div += 5; } else if (p2.taken) { prof.cop0++; prof.br++; }
    }
    p2 = p1; p1.on = 0;
    int a, b; srcs(op, &a, &b); unsigned m = op >> 26, f = op & 63, w = 0, k = 0;
    int h1 = d1 && (a == d1 || b == d1), h2 = d2 && (a == d2 || b == d2);
    int lost = h1 && k1 == 1 ? 2 : h1 && k1 == 2 ? 1 : h2 && k2 == 1 ? 1 : 0; prof.cop0 += lost; if (lost && !(h1 && k1 == 2)) prof.st += lost; if (h1 && k1 == 1) prof.i64++;
    if (m >= 32 && m < 40 || m == 55) { w = op >> 16 & 31; k = 1; }
    else if (m == 0) { w = op >> 11 & 31; if (f < 8 || (f >= 0x14 && f < 0x18) || f >= 0x38) k = 2; if (f == 8 || (f >= 0x18 && f < 0x20)) w = 0; }
    else if (m >= 8 && m < 16 || m == 24 || m == 25) w = op >> 16 & 31;
    else if (m == 17 && (op >> 21 & 31) < 3) { w = op >> 16 & 31; k = 1; }
    if (lost) { d2 = lost > 1 ? 0 : d1; k2 = lost > 1 ? 0 : k1; } else { d2 = d1; k2 = k1; } d1 = w; k1 = k;
    /* branches */
    uint32_t bt = pc + 4 + ((uint32_t)(int32_t)(int16_t)op << 2);
    if (m == 2 || m == 3) { p1.on = 1; p1.taken = 1; p1.tgt = (pc & 0x10000000) | (op & 0x7ffffff) << 2; p1.tgt &= 0x1fffffff; }
    else if (m == 0 && f == 8 && (op >> 21 & 31) == 31) { p1.on = 1; p1.taken = 1; p1.tgt = ras[0]; ras[0] = ras[1]; ras[1] = ras[2]; ras[2] = ras[3]; }
    else if (m == 0 && (f == 8 || f == 9)) { p1.on = 1; p1.taken = 0; }
    else if (m == 1 || (m >= 4 && m <= 7) || (m >= 20 && m <= 23) || (m == 17 && (op >> 21 & 31) == 8)) { p1.on = 2; p1.taken = bh[pc >> 2 & 2047] >> 1; p1.tgt = bt & 0x1fffffff; }
    p1.pc = pc; if (m == 3 || (m == 0 && f == 9)) { ras[3] = ras[2]; ras[2] = ras[1]; ras[1] = ras[0]; ras[0] = pc + 8; }
    /* both */
    if (m == 0 && f >= 24 && f < 32) prof.ldst8 += (f == 24 || f == 25) ? 4 : (f == 28 || f == 29) ? 7 : f < 28 ? 36 : 68;
    if (m == 17 && (op >> 21 & 31) >= 16) { int d = (op >> 21 & 31) == 17; prof.ldst8 += f < 2 ? 2 : f == 2 ? (d ? 7 : 4) : f < 5 ? (d ? 57 : 28) : f < 8 ? 0 : f < 48 ? 4 : 0; }
}
void prof_ins(uint32_t pc, uint32_t op) {
    prof.ins++; pc &= 0x1fffffff; uint32_t l = pc >> 5;
    pipe_(pc, op);
    if (ni[l & 511] != l + 1) { ni[l & 511] = l + 1; prof.imiss++; l2(pc, &prof.i2); }
}
void prof_data(uint32_t p, int wr, uint32_t mask) {
    p &= 0x1fffffff; if (p >= 0x800000) { prof.io++; return; }
    uint32_t l = p >> 4; if (nd[l & 511] != l + 1) { nd[l & 511] = l + 1; prof.dmiss++; l2(p, &prof.d2); }
}

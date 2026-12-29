/* SPDX-License-Identifier: GPL-3.0-or-later
   Which floating point instructions a game runs, and what they would cost a CPU that goes on beside them: in place of
   the core's prof.o as ../rdp/cpu_trace.c, with record.c and -DTRACE. An instruction may go once what it reads is there,
   L clocks after the one that makes it went; columns of L, and the last where nothing that reads a floating point
   register goes before all is done. Beside them what a real one waits, which stands still. Ticks beyond one each. */
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "prof.h"
struct prof prof;
static uint64_t N, n[8][64], real, ls, mv, bc, dep[9]; static uint64_t now[9], rdy[9][33], all[9]; static uint32_t fcsr_e[64]; static uint64_t odd;
static const int Lat[9] = {4, 5, 6, 7, 8, 9, 10, 6, 8};           /* the last two hold everything */
static void need(int k, int r) { uint64_t w = k >= 7 ? all[k] : rdy[k][r]; if (w > now[k]) { dep[k] += w - now[k]; now[k] = w; } }
void prof_data(uint32_t p, int wr, uint32_t mask) {}
void trace_frame(int i) {} void trace_field(int v) {}
void prof_ins(uint32_t pc, uint32_t i) {
    int op = i >> 26, fmt = i >> 21 & 31, ft = i >> 16 & 31, fs = i >> 11 & 31, fd = i >> 6 & 31, fn = i & 63; N++;
    int cost = 0, slow = 0, wr = -1, r1 = -1, r2 = -1;
    if (op == 0x31 || op == 0x35) { ls++; for (int k = 0; k < 9; k++) { now[k]++; rdy[k][ft] = now[k] + 2; } if (op == 0x31 && (ft & 1)) odd++; return; }
    if (op == 0x39 || op == 0x3d) { ls++; r1 = ft; }
    else if (op == 0x11 && fmt < 8) { mv++; if (fmt < 2) r1 = fs; else if (fmt == 2) r1 = 32; }
    else if (op == 0x11 && fmt == 8) { bc++; r1 = 32; }
    else if (op == 0x11) { n[fmt & 7][fn]++; r1 = fs; if (fn < 4 || fn >= 48) r2 = ft; wr = fn >= 48 ? 32 : fd;
        cost = fn < 2 ? 3 : fn == 2 ? (fmt == 17 ? 8 : 5) : fn == 3 || fn == 4 ? (fmt == 17 ? 58 : 29) : fn < 8 ? 1 : fn >= 48 ? 1 : 5; if (fn == 33 && fmt == 16) cost = 1; if (fn == 32 && fmt == 17) cost = 2;
        slow = fn == 3 || fn == 4 ? (fmt == 17 ? 56 : 27) : fn == 2 && fmt == 17 ? 1 : 0; real += cost - 1; if (fn == 6) wr = fd; }
    for (int k = 0; k < 9; k++) { if (r1 >= 0) need(k, r1); if (r2 >= 0) need(k, r2); if (wr >= 0) { if (fn == 6 && op == 0x11) rdy[k][wr] = now[k] + 1; else { uint64_t d = now[k] + Lat[k] + slow; rdy[k][wr] = d; if (d > all[k]) all[k] = d; } } now[k]++; }
}
void trace_save(const char* tag) {
    double c = 100. / N; uint64_t t = 0; for (int f = 0; f < 8; f++) for (int j = 0; j < 64; j++) t += n[f][j];
    fprintf(stderr, "FP of %.0f million: ops %.2f%% loads/stores %.2f%% (odd %.2f%%) moves %.2f%% branches %.2f%% | waits a hundred: real %.1f |", N / 1e6, t * c, ls * c, odd * c, mv * c, bc * c, real * c);
    for (int k = 0; k < 9; k++) fprintf(stderr, " %s%d %.1f", k >= 7 ? "all" : "L", Lat[k], dep[k] * c); fprintf(stderr, "\nOPS");
    static const char* nm[] = {"add","sub","mul","div","sqrt","abs","mov","neg","round.l","trunc.l","ceil.l","floor.l","round.w","trunc.w","ceil.w","floor.w"}; static const char* fm[] = {"s","d","","","w","l"};
    for (int f = 0; f < 8; f++) for (int j = 0; j < 64; j++) if (n[f][j] * c >= .005) { char b[20]; if (j < 16) strcpy(b, nm[j]); else if (j >= 48) strcpy(b, "c"); else sprintf(b, "cvt.%s", fm[j & 7]); fprintf(stderr, " %s.%s%s %.2f", b, fm[f], j >= 48 ? (sprintf(b, "/%x", j & 15), b) : "", n[f][j] * c); } fprintf(stderr, "\n");
}

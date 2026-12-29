/* SPDX-License-Identifier: GPL-3.0-or-later
   What a CPU like study/core/ asks of the DDR3 while a game runs, for player.cpp: with -DTRACE and this file beside
   it record.c keeps, for each frame it keeps, the CPU's next 70 ms, GAME.csv0.cpu to 2, and the 40 ms of the
   whole run that ask the most, GAME.csvw.cpu. Built with ../profile/, in place of the core's own prof.o.
   A trace is lines of three words: ticks of the CPU since the last, not counting the memory's time; the line of
   32 bytes, bit 31 for a write; and the time, in ns, when a real N64's CPU, never waiting for others, is there.
   The caches do not see what DMA writes. */
#define prof_ins pipe_ins
#define prof_data pipe_data
#include "../profile/pipe.c"
#undef prof_ins
#undef prof_data
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define MAX (1 << 20)
struct ev { uint32_t gap, a, ns; };
struct tr { struct ev* e; unsigned n; uint64_t t0; double r0; int on; };
static struct tr slot[3], win, worst; static uint64_t last;
static uint32_t gl; static int gv; static uint64_t gt;            /* the line whose stores gather */
static uint64_t ticks(void) { return prof.ins + prof.ldst8 + prof.cop0 + 10 * prof.imiss + 11 * prof.ld; }
static double real(void) { return (prof.ins + prof.ldst8 + prof.i64) / .09375 + prof.imiss * 512. + prof.dmiss * 427.; }
static void start(struct tr* t) { if (!t->e) t->e = malloc(MAX * sizeof *t->e); t->n = 0; t->t0 = ticks(); t->r0 = real(); t->on = 1; }
static void add(struct tr* t, uint32_t a, uint64_t now, double r) { if (!t->on) return; if (t->n == MAX) { t->on = 0; return; } struct ev* e = &t->e[t->n++]; e->gap = now > t->t0 ? now - t->t0 : 0; e->a = a; e->ns = r - t->r0; if (now > t->t0) t->t0 = now; }
static void put(uint32_t a, uint64_t now) { double r = real(); for (int i = 0; i < 3; i++) { add(&slot[i], a, now, r); if (slot[i].on && r - slot[i].r0 > 70e6) slot[i].on = 0; } add(&win, a, now, r); }
static void flush(uint64_t now) { if (gv) put(gl | 1u << 31, now); gv = 0; }
void trace_frame(int i) { start(&slot[i]); }                       /* record.c keeps this frame as number i */
void trace_field(int vis) {
    if (win.on && real() - win.r0 < 40e6) return;
    if (win.on && vis > 300 && win.n > worst.n) { struct tr t = worst; worst = win; win = t; }
    start(&win);
}
static void save(struct tr* t, const char* tag, char c) { char n[300]; if (!t->n) return; snprintf(n, 300, "%s%c.cpu", tag, c); FILE* f = fopen(n, "wb"); fwrite(t->e, sizeof *t->e, t->n, f); fclose(f);
    unsigned w = 0; uint64_t g = 0; for (unsigned i = 0; i < t->n; i++) w += t->e[i].a >> 31, g += t->e[i].gap; fprintf(stderr, "cpu %c: %u reads, %u writes, %.1f million ticks, %.1f ms\n", c, t->n - w, w, g / 1e6, t->e[t->n - 1].ns / 1e6); }
void trace_save(const char* tag) { for (int i = 0; i < 3; i++) save(&slot[i], tag, '0' + i); save(&worst, tag, 'w'); }
void prof_ins(uint32_t pc, uint32_t op) {
    uint64_t m = prof.i2; pipe_ins(pc, op);
    if (gv && ticks() - gt > 32) flush(gt + 32);
    if (prof.i2 != m) { flush(ticks()); put((pc & 0x7fffff) >> 5, ticks()); }
}
void prof_data(uint32_t p, int wr, uint32_t mask) {
    uint64_t m = prof.d2; pipe_data(p, wr, mask); p &= 0x1fffffff; if (p >= 0x800000) return;
    if (wr) { if (gv && gl != p >> 5) flush(ticks()); gv = 1; gl = p >> 5; gt = ticks(); }
    else if (prof.d2 != m) { flush(ticks()); put(p >> 5, ticks()); }
}

// SPDX-License-Identifier: GPL-3.0-or-later
// rare_test.sh: Rare's own program, Diddy Kong Racing's (1) and Jet Force Gemini's (2). Random lists of what only they have: matrices side
// by side, some multiplied, corners of 10 bytes at any even address, loaded behind others and standing around corner 0, triangles by the
// block with their own places in the texture, words that go to the RDP as they are, pictures a little further on each time. Compared are
// the corners, the triangles and all other words for the RDP, with rare_want.h. With REAL the games' own programs run beside it and the
// header is printed, without the lists that have a sliver of a triangle, whose numbers are all rounding: rare_test SO SNAPSHOT KIND LISTS: mupen64plus-rsp-cxd4, a snapshot of build/prof/fe's, geo_rare
#include GEO
#include <stdio.h>
#include <stdlib.h>
#define CORNERS 12
#define KEPT 12
#define MOST 24
#ifdef REAL
#include "real.h"
#else
static uint8_t ram_[1 << 23], *ram = ram_;
#define M(a) (*(uint32_t*)(ram + ((a) & 0x7ffffc)))
#endif
struct want { int list, corner[CORNERS][5], tris, tri[MOST][9], words; uint32_t word[48]; };
#ifndef REAL
#include "rare_want.h"
#endif
int cmd_read(const uint32_t* c, unsigned n, int got[][9], int most);
static uint32_t seed; static int rnd(int a, int b) { seed = seed * 1103515245 + 12345; return a + (int)((seed >> 8) % (unsigned)(b - a + 1)); }
static void half_at(uint32_t a, int v) { const int s = a & 2 ? 0 : 16; M(a) = (M(a) & ~(0xffffu << s)) | (uint32_t)(v & 0xffff) << s; }
static void matrix_at(uint32_t a, const float* f) { for (int i = 0; i < 16; i += 2) { int32_t x = f[i] * 65536, y = f[i + 1] * 65536; M(a + i * 2) = (x & 0xffff0000) | (uint32_t)y >> 16; M(a + 32 + i * 2) = (uint32_t)x << 16 | (y & 0xffff); } }
static uint32_t pc; static void put(uint32_t x, uint32_t y) { M(pc) = x; M(pc + 4) = y; pc += 8; }
// list k at 1000, what it takes from 4000 on: matrices, corners, triangles, words
static void make(int kind, int k) {
    uint32_t d = 0x4000; pc = 0x1000; seed = k * 7919 + kind * 104729 + 1; for (int i = 0; i < 9; i++) rnd(0, 1);
    const int slots = kind == 1 ? 3 : 4; const uint32_t off = kind == 2 && k % 3 == 1 ? 0x40 : 0, voff = off ? 0x20 : 0;
    M(d) = 640 << 16 | 480; M(d + 4) = 511 << 16; M(d + 8) = 640 << 16 | 480; M(d + 12) = 511 << 16; put(0x03800010, d); d += 64;
    put(0xbc000006, 0); put(0xbb000001, 0x80008000); put(0xb6000000, 0xffffffff); put(0xb7000000, 0x204 | (rnd(0, 1) ? 0x10000 : 0) | (rnd(0, 2) ? 0 : 0x1000) | (k & 1)); put(0xbc000008, rnd(500, 2500) << 16 | (rnd(-600, 100) & 0xffff)); put(0xbc000404, 2);
    if (off) put(0xbf000000 | off, voff);
    for (int s = 0; s < slots; s++, d += 64) {
        float f[16] = { 0 }; const int times = kind == 2 && s && rnd(0, 1);
        if (times) { f[0] = f[5] = f[10] = f[15] = 1; f[1] = rnd(-20, 20) * .01f; f[4] = rnd(-20, 20) * .01f; f[12] = rnd(-30, 30); f[13] = rnd(-30, 30); f[14] = rnd(-30, 30); }
        else { f[0] = rnd(50, 120) * .01f; f[5] = rnd(50, 120) * .01f; f[1] = rnd(-20, 20) * .01f; f[4] = rnd(-20, 20) * .01f; f[10] = -.9f; f[11] = -rnd(20, 90) * .01f; f[12] = rnd(-50, 50); f[13] = rnd(-50, 50); f[14] = rnd(100, 300); f[15] = rnd(700, 1100); }
        matrix_at(d, f); put(0x01000040 | (kind == 1 ? s << 6 : times ? 0x80 | s : s) << 16, d - off);
    }
    // three loads: the second and the third behind the first, some of them around corner 0, each with its own matrix
    const int n[3] = { rnd(3, 5), rnd(1, 4), rnd(1, 3) }; int at = 0, top = n[0] + (n[1] > n[2] ? n[1] : n[2]);
    for (int i = 0; i < 3; i++) {
        const int low = 2 * rnd(0, 3); uint32_t v = d + low; for (int j = 0; j < n[i]; j++) { for (int m = 0; m < 3; m++) half_at(v + j*10 + m*2, m < 2 ? rnd(-350, 350) : rnd(-150, 150)); half_at(v + j*10 + 6, rnd(0, 65535)); half_at(v + j*10 + 8, rnd(0, 65535)); }
        put(0xbc00000a, rnd(0, slots - 1) << 6); put(0xbc000002, i && rnd(0, 1));
        if (kind == 1) put(0x04000000 | ((n[i] - 1) << 3 | low | !!i) << 16 | (n[i] * 18 + 8), v); else put(0x04000000 | (n[i] << 3 | low) << 16 | at << 9 | (n[i] * 10 + 8), v - voff);
        d += 64; if (!i) at = n[0]; if (kind == 2 && i == 1) { at += n[1]; top = at + n[2]; }
    }
    put(0xb6000000, rnd(0, 1) ? 0x2000 : 0);
    for (int i = 0; i < 2; i++) { const int m = rnd(1, 6); for (int j = 0; j < m; j++) { M(d + j*16) = (rnd(0, 1) ? 0x40000000 : 0) | rnd(0, top - 1) << 16 | rnd(0, top - 1) << 8 | rnd(0, top - 1); for (int w = 4; w < 16; w += 4) M(d + j*16 + w) = rnd(0, 2000) << 16 | rnd(0, 2000); } put(0x05000000 | ((m - 1) << 4 | !rnd(0, 3) ^ 1) << 16 | m * 16, d); d += 96; }
    // the modes, which a word that goes by does not change for what comes after it
    put(0xba001402, 0x00100000); static const uint32_t w[10] = { 0xfd100000, 0x00123458, 0xef0a0b0c, 0x01020304, 0xe4100040, 0x00020010, 0x00800040, 0x04000400, 0xfa000000, 0x11223344 };
    for (int i = 0; i < 10; i++) M(d + i*4) = w[i]; put(0x07050028, d); d += 64; put(0xef010203, 0x04050607); put(0xb9000002, k & 3); put(0xe4200080, 0x00100040); put(0xb3000000, 0x01000200); put(0xb2000000, 0x08000800); put(0xb3000000, 0xfb123456); put(0xb2000000, 0x789abcde); put(0xb1000000, 0x11112222);
    if (kind == 2) { for (int i = 0; i < 40; i++) half_at(d + i*2, rnd(0, 0x1fff) * 8); put(0x02000050, d); for (int i = 0; i < 3; i++) put(0xfd100000, 0x100000); put(0xbf000000, 0); put(0xfd100000, 0x100000); }
    put(0xe9000000, 0); put(0xb8000000, 0);
}
static uint32_t out[1 << 12];
static void results(const uint32_t* c, unsigned n, struct want* w) {
    static const int len[8] = { 8, 12, 24, 28, 24, 28, 40, 44 }; memset(w->tri, 0, sizeof w->tri); w->tris = cmd_read(c, n, w->tri, MOST); w->words = 0;
    for (unsigned i = 0; i < n; ) { const int op = c[i] >> 24 & 63; if (op > 7 && op < 16) { i += len[op - 8]; continue; } const int l = op == 0x24 || op == 0x25 ? 4 : 2; for (int j = 0; j < l; j++) if (w->words < 48) w->word[w->words++] = c[i + j] & (j ? ~0u : 0x3fffffff); i += l; }
}
static void ours(int kind, int k, struct want* w) {
    make(kind, k); geo_kind = 0; geo_rare = kind; const unsigned n = geo_list(ram, 0x1000, out, 1 << 12); results(out, n, w);
    for (int i = 0; i < CORNERS; i++) { const V* v = vb + i; const int a[5] = { v->x, v->y, v->z, v->w, (int)((uint32_t)v->r << 24 | (uint32_t)v->g << 16 | (uint32_t)v->b << 8 | (uint32_t)v->a) }; memcpy(w->corner[i], a, sizeof a); }
}
static int off(int a, int b, int may) { a -= b; return a > may || a < -may; }
// the numbers of a triangle are those at the line above its top, where the quarters of a point that the program rounds its corners to show
// most; what a wrong corner does is far more. Fog comes from 1/w, which the RSP has less exactly
static int compare(const struct want* a, const struct want* b, int say) {
    int bad = 0;
    for (int i = 0; i < CORNERS; i++) { const int *p = a->corner[i], *q = b->corner[i]; int w = 0; for (int j = 0; j < 4; j++) w |= off(p[j], q[j], 2); for (int j = 0; j < 32; j += 8) w |= off(p[4] >> j & 255, q[4] >> j & 255, j ? 2 : 16);
        if (w && !bad++ && say) { printf("  corner %d:", i); for (int j = 0; j < 5; j++) printf(j == 4 ? " %x/%x" : " %d/%d", p[j], q[j]); puts(""); } }
    if (a->tris != b->tris) { bad++; if (say) printf("  triangles: %d/%d\n", a->tris, b->tris); }
    for (int i = 0; i < a->tris && i < b->tris; i++) { int w = 0; for (int j = 0; j < 9; j++) w |= off((int16_t)(a->tri[i][j] - b->tri[i][j]), 0, j == 8 ? 300 : j == 3 || j == 4 ? 130 : j < 3 ? 30 : 3); if (w && !bad++ && say) { printf("  triangle %d:", i); for (int j = 0; j < 9; j++) printf(" %d/%d", a->tri[i][j], b->tri[i][j]); puts(""); } }
    if (a->words != b->words) { bad++; if (say) printf("  words: %d/%d\n", a->words, b->words); }
    for (int i = 0; i < a->words && i < b->words; i++) if (a->word[i] != b->word[i] && !bad++ && say) printf("  word %d: %x/%x\n", i, a->word[i], b->word[i]);
    return bad;
}
int main(int n, char** v) {
#ifdef REAL
    ram = mmap(0, 1 << 25, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); mprotect(ram, 1 << 24, PROT_READ | PROT_WRITE); begin(v); const int kind = atoi(v[3]), lists = atoi(v[4]), buf = kind == 1 ? 0x2d0 : 0x370; int wrong = 0, tris = 0, kept = 0;
    puts("{"); for (int k = 0; k < lists; k++) {
        struct want a, b; memset(&a, 0, sizeof a); ours(kind, k, &b); real(0x1000); results(got, ng, &a); tris += a.tris;
        for (int i = 0; i < CORNERS; i++) { const uint32_t* q = dmem + (buf + 40 * i) / 4; const int c[5] = { (int16_t)(q[0] >> 16), (int16_t)q[0], (int16_t)(q[1] >> 16), (int16_t)q[1], q[4] }; memcpy(a.corner[i], c, sizeof c); }
        int top = 0; for (int i = 0; i < CORNERS; i++) if (a.corner[i][3]) top = i + 1; for (int i = top; i < CORNERS; i++) memcpy(a.corner[i], b.corner[i], sizeof a.corner[i]);
        freopen("/dev/null", "w", stderr); const int bad = compare(&a, &b, 0); wrong += !!bad; if (bad && getenv("SAY")) { printf("list %d\n", k); compare(&a, &b, 1); }
        if (!bad && kept < KEPT && !getenv("SAY")) { kept++; printf("  {%d,{", k); for (int i = 0; i < CORNERS; i++) { printf("{"); for (int j = 0; j < 5; j++) printf("%d,", a.corner[i][j]); printf("},"); } printf("},%d,{", a.tris); for (int i = 0; i < a.tris; i++) { printf("{"); for (int j = 0; j < 9; j++) printf("%d,", a.tri[i][j]); printf("},"); } printf("},%d,{", a.words); for (int i = 0; i < a.words; i++) printf("0x%x,", a.word[i]); puts("}},"); } }
    puts("},"); printf("// %s  kind %d: %d lists, %d wrong, %d triangles\n", wrong ? "FAIL" : "PASS", kind, lists, wrong, tris); return !!wrong;
#else
    int bad = 0; for (int kind = 1; kind < 3; kind++) { int wrong = 0, tris = 0; for (int k = 0; k < KEPT; k++) { struct want w; memset(&w, 0, sizeof w); ours(kind, want[kind - 1][k].list, &w); tris += want[kind - 1][k].tris; wrong += !!compare(&want[kind - 1][k], &w, wrong < 3); }
        for (int i = 0; i < 8; i++) if (geo_missed[i]) { wrong++; printf("  %x passed over\n", geo_missed[i]); geo_missed[i] = 0; }
        printf("%s  %s: %d lists, %d triangles, %d wrong\n", wrong ? "FAIL" : "PASS", kind == 1 ? "Diddy Kong Racing's" : "Jet Force Gemini's", KEPT, tris, wrong); bad |= !!wrong; } return bad;
#endif
}

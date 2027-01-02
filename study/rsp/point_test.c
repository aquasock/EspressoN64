// SPDX-License-Identifier: GPL-3.0-or-later
// point_test.sh: lights that stand somewhere, Acclaim's and Conker's Bad Fur Day's. Random matrices, lights and corners, 16 corners a list;
// for each corner its colour with the alpha, and S and T where the texture goes by the normal. Without REAL they are compared with
// point_want.h. With it the games' own programs run beside it, and what they leave in their memory is compared and printed:
//   point_test SO SNAPSHOT KIND LISTS: mupen64plus-rsp-cxd4, a snapshot of build/prof/fe's, geo_points
static unsigned seen[8], seen_n;                        // the triangles that geo.c is asked for
#define SEEN(i, j, k) (seen[seen_n++ & 7] = (i) << 10 | (j) << 5 | (k))
#include GEO
#include <stdio.h>
#include <stdlib.h>
#define CORNERS 16
#define KEPT 12
#ifdef REAL
#include "real.h"
#else
static uint8_t ram_[1 << 23], *ram = ram_;
#define M(a) (*(uint32_t*)(ram + ((a) & 0x7ffffc)))
#include "point_want.h"
#endif
static uint32_t seed; static int rnd(int a, int b) { seed = seed * 1103515245 + 12345; return a + (int)((seed >> 8) % (unsigned)(b - a + 1)); }
static uint32_t two16(int a, int b) { return (uint32_t)a << 16 | (b & 0xffff); }
static void matrix_at(uint32_t a, const float* f) { for (int i = 0; i < 16; i += 2) { int32_t x = f[i] * 65536, y = f[i + 1] * 65536; M(a + i * 2) = (x & 0xffff0000) | (uint32_t)y >> 16; M(a + 32 + i * 2) = (uint32_t)x << 16 | (y & 0xffff); } }
// list k at 1000, its data from 2000 on; whether S and T are to be looked at
static int make(int kind, int k) {
    uint32_t pc = 0x1000, d = 0x2000; const int conker = kind > 1; seed = k * 7919 + kind * 104729 + 1; for (int i = 0; i < 9; i++) rnd(0, 1);
#define C(x, y) do { M(pc) = x; M(pc + 4) = y; pc += 8; } while (0)
    float p[16] = { 0 }, m[16] = { 0 }; p[0] = rnd(20, 200) * .01f; p[5] = rnd(20, 200) * .01f; p[10] = -rnd(50, 100) * .01f; p[11] = -rnd(1, 100) * .01f; p[14] = rnd(-50, 50); p[15] = k % 4 ? 0 : 1;
    for (int i = 0; i < 12; i++) if (i % 4 < 3) m[i] = rnd(-100, 100) * .01f; m[12] = rnd(-300, 300); m[13] = rnd(-300, 300); m[14] = rnd(-900, 100); m[15] = 1;
    matrix_at(d, p); matrix_at(d + 64, m); C(0xda380006, d); C(0xda380003, d + 64); C(0xd7000002, 0x80008000); C(0xdb0e0000, 0xffff);
    const int gen = k % 3 == 1, linear = gen && k % 2; uint32_t mode = 0x20000 | (gen ? 0x40000 : 0) | (linear ? 0x80000 : 0); int n = conker ? 1 + 2 * rnd(0, 4) : rnd(1, 2); uint32_t l = d + 0x100;
    if (conker) {
        if (k % 2) mode |= 0x400000;
        if (k % 5) for (int i = 0; i < 48; i += 8) { const int at = i >> 4; uint32_t a = at == 0 ? two16(rnd(-1, 1), rnd(-1, 1)) : at == 1 ? two16(rnd(0, 65535), rnd(0, 65535)) : two16(rnd(-300, 300), rnd(-300, 300)); if (i & 8) a = at == 2 ? two16(rnd(-300, 300), rnd(-9, 9)) : two16(a >> 16, 0); C(0xdb100000 | i, a); C(0xdb100000 | (i + 4) , a); }
        // the same numbers twice: x and y, then z and w, for each of the two corners that are done together
        if (k % 5) for (int i = 0; i < 3; i++) { const uint32_t xy = M(pc - 8 * (12 - i * 4) + 4), zw = M(pc - 8 * (12 - i * 4) + 20); for (int j = 0; j < 4; j++) C(0xdb100000 | (i * 16 + j * 4), j & 1 ? zw : xy); }
        for (int i = 0; i < n + 3; i++, l += 48) {       // two ways for the texture, the lights, the one for all
            const uint32_t c = (uint32_t)rnd(0, 255) << 24 | rnd(0, 255) << 16 | rnd(0, 255) << 8, way = (uint32_t)rnd(1, 127) << 24 | rnd(0, 255) << 16 | rnd(0, 255) << 8, xy = two16(rnd(-400, 400), rnd(-400, 400)), zw = two16(rnd(-400, 400), 0);
            M(l) = c; M(l + 4) = c; M(l + 8) = way; M(l + 12) = (uint32_t)(rnd(0, 5) ? rnd(0, 255) : 0) << 24; for (int j = 16; j < 48; j += 4) M(l + j) = 0; M(l + 32) = M(l + 40) = xy; M(l + 36) = M(l + 44) = zw;
            C(0xdc28000a | (i * 6) << 8, l);
        }
        for (int i = 0; i < 64; i += 4) M(l + i) = (uint32_t)rnd(0, 65535) << 16 | rnd(0, 65535); C(0xdc38000e, l); l += 64;
    } else {
        for (int i = 0; i < n + 3; i++, l += 16) { const uint32_t c = (uint32_t)rnd(0, 255) << 24 | rnd(0, 255) << 16 | rnd(0, 255) << 8; M(l) = M(l + 4) = c >> 1 & 0x7f7f7f00; M(l + 8) = (uint32_t)rnd(1, 127) << 24 | rnd(0, 255) << 16 | rnd(0, 255) << 8; M(l + 12) = 0; C(0xdc08000a | (i * 3) << 8, l); }
        if (k % 4) mode |= 0x80; if (k % 5 == 2) mode &= ~0xe0000;
        for (int i = n > 1 ? 1 : 0; i < 8; i++, l += 16) {
            const int reach = rnd(0, 4) ? rnd(1, 1500) : rnd(-300, 0); M(l) = two16(rnd(-400, 400), rnd(-400, 400)); M(l + 4) = two16(rnd(-400, 400), rnd(0, 65535)); M(l + 8) = two16(rnd(0, 65535), reach); M(l + 12) = two16(65535 / (reach > 2 ? reach : 9), 0);
            if (!(k & 1) || i == 7) C(0xdc08000a | (12 + i * 2) << 8, l); else if (i % 2 == 0) C(0xdc18000a | (12 + i * 2) << 8, l); else if (n > 1 && i == 1) C(0xdc08000a | 14 << 8, l);
        }
    }
    C(0xdb020000, n * (conker ? 48 : 24)); C(0xd9000000, mode);
    for (int i = 0; i < CORNERS; i++) { const uint32_t v = l + i * 16; M(v) = two16(rnd(-300, 300), rnd(-300, 300)); M(v + 4) = two16(rnd(-300, 300), rnd(0, 255) | (rnd(0, 5) ? 0 : 0x8000)); M(v + 8) = two16(rnd(-999, 999), rnd(-999, 999)); M(v + 12) = (uint32_t)rnd(0, 65535) << 16 | rnd(0, 65535); }
    C(0x01000000 | CORNERS << 12 | CORNERS << 1, l); C(0xe9000000, 0); C(0xdf000000, 0); return gen && mode & 0x40000;
}
static int near_to(uint32_t a, uint32_t b, int st) {    // colours to 5 of 255, as up to nine lights are added, places in the texture to 200 of 32,768 halves, by the arc 400: the programs keep the directions in bytes
    if (!st) { for (int i = 0; i < 32; i += 8) { int e = (int)(a >> i & 255) - (int)(b >> i & 255); if (e > 5 || e < -5) return 0; } return 1; }
    for (int i = 0; i < 32; i += 16) { int e = (int16_t)(a >> i) - (int16_t)(b >> i); if (e > st || e < -st) return 0; } return 1;
}
static uint32_t rgba(const V* v) { return (uint32_t)v->r << 24 | (uint32_t)v->g << 16 | (uint32_t)v->b << 8 | (uint32_t)v->a; }
static uint32_t place(const V* v) { return two16((int)(v->s*32768) >> 15, (int)(v->t*32768) >> 15); }
static uint32_t out[1 << 12];
int main(int n, char** v) {
    int bad = 0;
#ifdef REAL
    ram = mmap(0, 1 << 25, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); mprotect(ram, 1 << 24, PROT_READ | PROT_WRITE); begin(v); const int kind = atoi(v[3]), lists = atoi(v[4]), slot = kind > 1 ? 0x618 : 0x380; int wrong = 0, lit = 0;
    for (int k = 0; k < lists; k++) {
        const int st = make(kind, k); geo_kind = 2; geo_points = kind; geo_list(ram, 0x1000, out, 1 << 12); real(0x1000); int w = 0; if (k < KEPT) printf("    {");
        for (int i = 0; i < CORNERS; i++) { const uint32_t at = dmem[slot / 4 + i / 2] >> (i & 1 ? 0 : 16) & 0xffff, c = dmem[at / 4 + 4], t = dmem[at / 4 + 5]; if (k < KEPT) printf("%s0x%08x,0x%08x", i ? ", " : "", c, t);
            const int e = !near_to(rgba(vb + i), c, 0), f = st && !near_to(place(vb + i), t, k % 2 ? 400 : 200); lit += (c >> 8) != 0; if ((e || f) && !w++ && wrong < 8) fprintf(stderr, "list %d corner %d: %08x %08x, ours %08x %08x\n", k, i, c, t, rgba(vb + i), place(vb + i)); }
        if (k < KEPT) puts("},"); wrong += !!w; }
    fprintf(stderr, "%s  lights %d: %d lists, %d wrong, %d corners not black\n", wrong ? "FAIL" : "PASS", kind, lists, wrong, lit); return !!wrong;
#else
    for (int kind = 1; kind < 4; kind++) { int wrong = 0;
        for (int k = 0; k < KEPT; k++) { const int st = make(kind, k); geo_kind = 2; geo_points = kind; geo_list(ram, 0x1000, out, 1 << 12);
            for (int i = 0; i < CORNERS; i++) wrong += !near_to(rgba(vb + i), want[kind-1][k][2*i], 0) || st && !near_to(place(vb + i), want[kind-1][k][2*i+1], k % 2 ? 400 : 200); }
        printf("%s  %s: %d corners, %d wrong\n", wrong ? "FAIL" : "PASS", kind == 1 ? "Acclaim's lights" : kind == 2 ? "Conker's lights" : "Conker's lights and normals", KEPT * CORNERS, wrong); bad |= !!wrong; }
    // Conker's four triangles in a command, each corner in the place that the program's own code takes it from
    int wrong = 0; for (int k = 0; k < 200; k++) {
        make(3, k); uint32_t pc = 0x1000, t[4]; while (M(pc) >> 24 != 1) pc += 8; pc += 8; for (int i = 0; i < 4; i++) { const int a = rnd(0, 4), b = rnd(5, 9), c = rnd(10, 15); t[i] = a << 10 | b << 5 | c; }
        M(pc) = 0x10000000 | (t[3] >> 5) << 18 | (t[3] >> 2 & 7) << 15 | t[2]; M(pc) &= 0x1fffffff; M(pc + 4) = (t[3] & 3) << 30 | t[0] << 15 | t[1]; M(pc + 8) = 0xe9000000; M(pc + 12) = 0; M(pc + 16) = 0xdf000000; M(pc + 20) = 0;
        int calls = 0; seen_n = 0; geo_kind = 2; geo_points = 3; geo_list(ram, 0x1000, out, 1 << 12); calls = seen_n; wrong += calls != 4; for (int i = 0; i < 4 && i < calls; i++) wrong += seen[i] != t[i];
    }
    printf("%s  Conker's four triangles: 800, %d wrong\n", wrong ? "FAIL" : "PASS", wrong); return bad | !!wrong;
#endif
}

// SPDX-License-Identifier: GPL-3.0-or-later
// light_test.sh: lights whose colours are changed by themselves, textures laid on by a surface's direction, and a matrix written over.
// Each case is a list of one or three triangles whose corners are alike, for every triangle the colour, S and T, and its place.
#include "geo.h"
#include <stdio.h>
#include <string.h>
static void w(uint8_t* m, uint32_t a, uint32_t v) { memcpy(m + a, &v, 4); }
static void mtx(uint8_t* m, uint32_t a, const float* f) { for (int i = 0; i < 16; i += 2) { int32_t x = f[i] * 65536, y = f[i + 1] * 65536;
    w(m, a + i * 2, (x & 0xffff0000) | (uint32_t)y >> 16); w(m, a + 32 + i * 2, (uint32_t)x << 16 | (y & 0xffff)); } }
// writes the list at a, its data behind it
void light_list(uint8_t* m, uint32_t at, int kind) {
    static const float p[16] = { .01f,0,0,0, 0,.01f,0,0, 0,0,.01f,0, 0,0,0,1 }, one[16] = { 1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1 }, turned[16] = { 0,1,0,0, -.8f,0,.6f,0, .6f,0,.8f,0, 10,0,0,1 };
    uint32_t d = at + 0x1000, a = at; mtx(m, d, p); mtx(m, d + 64, one); mtx(m, d + 128, turned);
    w(m, d+192, 640 << 16 | 480); w(m, d+196, 511 << 16); w(m, d+200, 640 << 16 | 480); w(m, d+204, 511 << 16);
    static const uint32_t li[4][2] = { { 0xc0804000, 0x00007f00 }, { 0x20304000, 0 }, { 0, 0x00007f00 }, { 0x00800000, 0x5a5a0000 } };    // a light, the ambient one, and the way of S and of T as the games' library has them: the older programs want T's colour
    for (int i = 0; i < 4; i++) { w(m, d+208+16*i, li[i][0]); w(m, d+212+16*i, li[i][0]); w(m, d+216+16*i, li[i][1]); w(m, d+220+16*i, 0); }
    static const int16_t xy[3][2] = { { -50, -40 }, { 50, -40 }, { 0, 50 } }; static const uint32_t n[3] = { 0x7f0000ff, 0x007f00ff, 0x5a3c32ff };
    for (int k = 0; k < 3; k++) for (int i = 0; i < 3; i++) { uint32_t v = d + 0x200 + k * 48 + i * 16; w(m, v, (uint32_t)xy[i][0] << 16 | (uint16_t)xy[i][1]); w(m, v + 4, 0); w(m, v + 8, 0); w(m, v + 12, n[k]); }
#define C(x, y) do { w(m, a, x); w(m, a + 4, y); a += 8; } while (0)
#define NEW (kind == 2)
#define MODEL(x) C(NEW ? 0xda380003 : 0x01020040, x)
#define MOVE(i, o, v) C(NEW ? 0xdb000000 | (i) << 16 | (o) : 0xbc000000 | (o) << 8 | (i), v)
#define DRAW(k) do { uint32_t v = d + 0x200 + (k) * 48; C(NEW ? 0x01003006 : kind ? 0x04000c2f : 0x04200030, v); C(NEW ? 0x05000204 : 0xbf000000, NEW ? 0 : kind ? 0x000204 : 0x000a14); } while (0)
#define ALL do { DRAW(0); DRAW(1); DRAW(2); } while (0)
    C(NEW ? 0xda380007 ^ 1 : 0x01030040, d); C(NEW ? 0xda380003 : 0x01020040, d + 64); C(NEW ? 0xdc080008 : 0x03800010, d + 192);
    if (NEW) C(0xd9000000, 0x260004); else { C(0xb6000000, 0xffffffff); C(0xb7000000, 0x60204); } C(NEW ? 0xd7000002 : 0xbb000001, 0x08000400);
    MOVE(14, 0, 0xffff); if (NEW) C(0xdb020000, 24); else C(0xbc000002, 0x80000040);
    C(NEW ? 0xdc08060a : 0x03860010, d + 208); C(NEW ? 0xdc08090a : 0x03880010, d + 224);
    ALL;                                                                                                                 // the directions the program starts with
    C(NEW ? 0xdc08000a : 0x03840010, d + 240); C(NEW ? 0xdc08030a : 0x03820010, d + 256); MODEL(d + 64); ALL;                           // others
    MODEL(d + 128); ALL;                                                                                                 // and the model turned
    int amb = NEW ? 24 : 32; MOVE(10, 0, 0x4060a000); MOVE(10, 4, 0x4060a000); DRAW(2); MOVE(10, amb, 0x60504000); MOVE(10, amb + 4, 0x60504000); DRAW(2);      // the colours
    MOVE(0, 24, 0x0000ffff); MOVE(0, 56, 0x4000c000); DRAW(0); MOVE(10, 0, 0xc0804000); MOVE(10, 4, 0xc0804000); DRAW(0); MODEL(d + 64); DRAW(0);               // the place moved, kept with another light, gone with a matrix
    if (NEW) { MODEL(d + 128); C(0xd5000001, 0); } else MODEL(d + 128); MOVE(0, 0, 0); MOVE(0, 32, 0x00000200); DRAW(0);                                            // written over at once behind a matrix
    C(0xe9000000, 0); C(NEW ? 0xdf000000 : 0xb8000000, 0);
}
// the triangles of the RDP's commands
int light_read(const uint32_t* c, unsigned n, int got[][8], int most) {
    static const int len[8] = { 8, 12, 24, 28, 24, 28, 40, 44 }; int k = 0;
    for (unsigned i = 0; i < n && k < most; ) { int op = c[i] >> 24 & 63; if (op < 8 || op > 15) { i += op == 0x24 || op == 0x25 ? 4 : 2; continue; }
        const uint32_t* s = c + i + 8, *t = s + 16; float q = op >= 14 ? 32768.f / (int16_t)(t[1] >> 16) : 0;
        int v[8] = { s[0] >> 16, s[0] & 65535, s[1] >> 16, op >= 14 ? (int16_t)(t[0] >> 16) * q : 0, op >= 14 ? (int16_t)t[0] * q : 0, (int16_t)((c[i + 1] & 0x3fff) << 2) / 16, (int16_t)((c[i] & 0x3fff) << 2) / 16, (int16_t)(c[i + 4] >> 16) };
        memcpy(got[k++], v, sizeof v); i += len[op - 8]; }
    return k;
}
#ifndef LIST
#include "light_want.h"
int main(void) { static uint8_t ram[1 << 23]; static uint32_t out[1 << 16]; int bad = 0;
    for (int kind = 0; kind < 3; kind++) { light_list(ram, 0x2000, kind); geo_kind = kind; int got[32][8], n = light_read(out, geo_list(ram, 0x2000, out, 1 << 16), got, 32), wrong = n != CASES;
        for (int i = 0; i < n && i < CASES; i++) for (int j = 0; j < 8; j++) { int e = got[i][j] - want[kind][i][j]; if (e > 3 || e < -3) { wrong++; printf("  program %d, triangle %d, number %d: %d for %d\n", kind, i, j, got[i][j], want[kind][i][j]); } }
        printf("%s  program %d: %d triangles\n", wrong ? "FAIL" : "PASS", kind, n); bad |= !!wrong; }
    return bad; }
#endif

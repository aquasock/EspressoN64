// SPDX-License-Identifier: GPL-3.0-or-later
// cmd_test.sh: commands that few games use: a loaded corner changed, a part of the list passed over by distance, the product of the
// matrices given ready-made, the oldest programs' shape of four corners, and the second way of laying a reflection on.
// cmd_list writes a list of triangles for a program, cmd_read takes them out of the RDP's commands.
#include "geo.h"
#include <stdio.h>
#include <string.h>
static void w(uint8_t* m, uint32_t a, uint32_t v) { memcpy(m + a, &v, 4); }
static void mtx(uint8_t* m, uint32_t a, const float* f) { for (int i = 0; i < 16; i += 2) { int32_t x = f[i] * 65536, y = f[i + 1] * 65536;
    w(m, a + i * 2, (x & 0xffff0000) | (uint32_t)y >> 16); w(m, a + 32 + i * 2, (uint32_t)x << 16 | (y & 0xffff)); } }
// kind: geo.h's; byw: Zelda's program, which goes by W and not by Z
void cmd_list(uint8_t* m, uint32_t at, int kind, int byw) {
    static const float p[16] = { .01f,0,0,0, 0,.01f,0,0, 0,0,.01f,.005f, 0,0,0,1 }, one[16] = { 1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1 }, turned[16] = { 0,1,0,0, -.8f,0,.6f,0, .6f,0,.8f,0, 10,0,0,1 },
        ready[16] = { .0071f,.001f,0,0, -.0013f,.0083f,0,0, 0,0,.01f,0, .11f,-.07f,.2f,1.25f }, persp[16] = { .15f,0,0,0, 0,.15f,0,0, 0,0,.01f,.005f, 0,0,0,20 };
    uint32_t d = at + 0x2000, a = at, sub = at + 0x1000; int neu = kind == 2, old = kind == 0 || kind == 3, five = geo_five && !kind;
    mtx(m, d, p); mtx(m, d + 64, one); mtx(m, d + 128, turned); mtx(m, d + 0x400, ready); mtx(m, d + 0x440, persp);
    w(m, d+192, 640 << 16 | 480); w(m, d+196, 511 << 16); w(m, d+200, 640 << 16 | 480); w(m, d+204, 511 << 16);
    static const uint32_t li[4][2] = { { 0xc0804000, 0x00007f00 }, { 0x20304000, 0 }, { 0, 0x7f000000 }, { 0x00800000, 0x007f0000 } };
    for (int i = 0; i < 4; i++) { w(m, d+208+16*i, li[i][0]); w(m, d+212+16*i, li[i][0]); w(m, d+216+16*i, li[i][1]); w(m, d+220+16*i, 0); }
    static const int16_t xy[4][2] = { { -50, -40 }, { 50, -40 }, { 0, 50 }, { 60, 45 } }; static const uint32_t n[5] = { 0x7f0000ff, 0x007f00ff, 0x5a3c32ff, 0x1e96462f, 0xe2c4719b };
    for (int k = 0; k < 5; k++) for (int i = 0; i < 4; i++) { uint32_t v = d + 0x200 + k * 64 + i * (kind == 3 ? 12 : 16); w(m, v, (uint32_t)xy[i][0] << 16 | (uint16_t)xy[i][1]); w(m, v + 4, (i * 3u) << 16 | (kind == 3 ? k * 4 : 0)); w(m, v + 8, (i * 900u + 100) << 16 | (i * 500 + 50)); if (kind != 3) w(m, v + 12, n[k]); w(m, d + 0x500 + k * 4, n[k]); }
#define C(x, y) do { w(m, a, x); w(m, a + 4, y); a += 8; } while (0)
#define MODEL(x) C(neu ? 0xda380003 : 0x01020040, x)
#define PROJ(x) C(neu ? 0xda380007 : 0x01030040, x)
#define MOVE(i, o, v) C(neu ? 0xdb000000 | (i) << 16 | (o) : 0xbc000000 | (o) << 8 | (i), v)
#define LOAD(k) C(neu ? 0x01004008 : kind == 1 ? 0x0400103f : kind == 3 ? 0x04300030 : five ? 0x0400083f : 0x04300040, d + 0x200 + (k) * 64)
#define TRI(i, j, k) C(neu ? 0x05000000 | (i) * 2 << 16 | (j) * 2 << 8 | (k) * 2 : 0xbf000000, neu ? 0 : ((i) << 16 | (j) << 8 | (k)) * (five ? 5 : old ? 10 : 2))
#define MODE(x, y) do { if (neu) C(0xd9000000, y); else { C(0xb6000000, 0xffffffff); C(0xb7000000, x); } } while (0)
#define MODIFY(i, what, v) C(neu ? 0x02000000 | (what) << 16 | (i) * 2 : kind == 1 ? 0xb2000000 | (what) << 16 | (i) * 2 : 0xbc00000c | ((i) * 40 + (what)) << 8, v)
#define CALL(x) C(neu ? 0xde000000 : 0x06000000, x)
#define END C(neu ? 0xdf000000 : 0xb8000000, 0)
    if (neu) for (int i = 0; i < 4; i++) MOVE(4, 4 + 8 * i, i < 2 ? 2 : 0xfffe);      // without it Zelda's program draws nothing
    if (kind == 3) C(0x07100014, d + 0x500);
    PROJ(d); MODEL(d + 64); C(neu ? 0xdc080008 : 0x03800010, d + 192); MOVE(14, 0, 0xffff); C(neu ? 0xd7000002 : 0xbb000001, 0x40004000); if (neu) MOVE(2, 0, 24); else C(0xbc000002, 0x80000040);
    C(neu ? 0xdc08060a : 0x03860010, d + 208); C(neu ? 0xdc08090a : 0x03880010, d + 224); C(neu ? 0xdc08000a : 0x03840010, d + 240); C(neu ? 0xdc08030a : 0x03820010, d + 256);
    // reflections: the first way, then the second, straight and turned
    for (int way = 0; way < 2; way++) for (int t = 0; t < 2; t++) { MODE(0x60207 | way << 19, 0x260005 | way << 19); MODEL(t ? d + 128 : d + 64); for (int k = 0; k < 5; k++) { LOAD(k); TRI(0, 1, 2); } }
    // corners changed: colour, S and T, place, depth
    MODEL(d + 64); MODE(0x207, 0x200005); LOAD(2); MODIFY(0, 0x10, 0x12345678); TRI(0, 1, 2); MODIFY(0, 0x14, 0x0320fe70); TRI(0, 1, 2); MODIFY(0, 0x18, 200 << 18 | 30 << 2); TRI(0, 1, 2); MODIFY(0, 0x1c, 0x01234567); TRI(0, 1, 2);
    // the list goes on elsewhere if the corner is near enough, else here: each time one triangle of the two
    PROJ(d + 0x440);
    if (kind == 1 || neu) for (int i = 0; i < 6; i++) { static const uint32_t z[6] = { 0, 0x01ff0000, 0x02080000, 0x020a0000, 0x03ff0000, 0x00100000 }, wv[6] = { 0, 19, 20, 21, 0x7000, 1 }; int v = i == 5 ? 3 : i & 3;
        uint32_t s = sub + i * 0x80, e = s + 0x40, k = a; LOAD(0); CALL(s); LOAD(4); TRI(0, 1, 2); k = a; a = s; C(neu ? 0xe1000000 : 0xb4000000, e); C((neu ? 0x04000000 : 0xb0000000) | v * 5 << 12 | v * 2, byw ? wv[i] : z[i]); TRI(1, 2, 3); END; a = e; TRI(0, 1, 3); END; a = k; }
    // the product of the matrices ready-made: it stays for the next corners and goes with the next matrix
    PROJ(d); MODEL(d + 64);
    if (neu) { C(0xdc38000e, d + 0x400); MOVE(12, 0, 0x10000); } else for (int i = 0; i < 4; i++) C(0x03000010 | (i ? 0x96 + 2 * i : 0x9e) << 16, d + 0x400 + 16 * i);
    LOAD(1); TRI(0, 1, 2); LOAD(2); TRI(0, 1, 3); MODEL(d + 64); LOAD(1); TRI(0, 1, 2);
    if (five) { C(0xb5000000, 0x00050f0a); C(0xb5000000, 0x050f0a00); C(0xb1000002, 0x00000001); LOAD(0); C(0x0419083f, d + 0x280); MODE(0x5, 0); TRI(0, 1, 7); }      // its four corners; b1, which does nothing; corners loaded behind others, and no colour of one corner for all
    else if (old) { C(0xb5000000, 0x000a1e14); C(0xb5000000, 0x0a1e1400); }      // four corners
    if (kind == 1) { C(0xb5000000, 0x00020406); C(0xb5000000, 0x02040600); LOAD(0); C(0x0400103f + (4 << 17), d + 0x280); MODE(0x5, 0); C(0xb5000000, 0x000a0406); C(0xb5000000, 0x0a000604); }      // F3DEX 0.95 has it, the later ones not; without smooth shading both halves have the second corner's colour
    C(0xe9000000, 0); END;
}
// red, green, blue, S and T of the corner it begins with, the top, the bottom, x at the top, the depth
int cmd_read(const uint32_t* c, unsigned n, int got[][9], int most) {
    static const int len[8] = { 8, 12, 24, 28, 24, 28, 40, 44 }; int k = 0;
    for (unsigned i = 0; i < n && k < most; ) { int op = c[i] >> 24 & 63; if (op < 8 || op > 15) { i += op == 0x24 || op == 0x25 ? 4 : 2; continue; }
        const uint32_t *s = c + i + 8, *t = s + 16; float q = op >= 14 && t[1] >> 16 ? 32768.f / (int16_t)(t[1] >> 16) : 0;
        int v[9] = { s[0] >> 16, s[0] & 65535, s[1] >> 16, op >= 14 ? (int16_t)(t[0] >> 16) * q : 0, op >= 14 ? (int16_t)t[0] * q : 0, (int16_t)((c[i + 1] & 0x3fff) << 2) / 16, (int16_t)((c[i] & 0x3fff) << 2) / 16, (int16_t)(c[i + 4] >> 16), op & 1 ? (int)(c[i + len[op - 8] - 4] >> 16) : 0 };
        memcpy(got[k++], v, sizeof v); i += len[op - 8]; }
    return k;
}
#ifndef LIST
#include "cmd_want.h"
int main(void) { static uint8_t ram[1 << 23]; static uint32_t out[1 << 16]; int bad = 0;
    for (int p = 0; p < PROGRAMS; p++) { geo_kind = want[p].kind; geo_byw = want[p].byw; geo_early = want[p].early; geo_204 = want[p].old; geo_five = want[p].five; cmd_list(ram, 0x2000, geo_kind, geo_byw);
        int got[64][9], n = cmd_read(out, geo_list(ram, 0x2000, out, 1 << 16), got, 64), wrong = n != want[p].n;
        for (int i = 0; i < n && i < want[p].n; i++) for (int j = 0; j < 9; j++) { int e = got[i][j] - want[p].t[i][j];
            int may = j == 8 ? 16 : (j == 3 || j == 4) && i % 10 > 4 && i < 20 ? 70 : j == 4 && i > 23 ? 12 : 3;        // the RSP reckons a turned surface's direction in 8 bits
            if (e > may || e < -may) { wrong++; printf("  %s, triangle %d, number %d: %d for %d\n", want[p].name, i, j, got[i][j], want[p].t[i][j]); } }
        for (int i = 0; i < 8; i++) if (geo_missed[i]) { wrong++; printf("  %s: %x passed over\n", want[p].name, geo_missed[i]); geo_missed[i] = 0; }
        printf("%s  %s: %d triangles\n", wrong ? "FAIL" : "PASS", want[p].name, n); bad |= !!wrong; }
    return bad; }
#endif

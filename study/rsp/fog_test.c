// SPDX-License-Identifier: GPL-3.0-or-later
// fog_test.sh: the ground from before the camera to behind it, as a triangle with one corner or two behind. The fog grows with
// the distance and is none at the camera, so no point of what is left after the clipping may have more than the farthest corner.
#include "geo.h"
#include <stdio.h>
#include <string.h>
static uint8_t ram[1 << 23]; static uint32_t out[4096];
static void w(uint32_t a, uint32_t v) { memcpy(ram + a, &v, 4); }
static void half(uint32_t a, int i, float v) { int32_t x = (int32_t)(v * 65536); int s = i & 1 ? 0 : 16;     // a matrix's entry
    uint32_t h, l; memcpy(&h, ram + a + i / 2 * 4, 4); memcpy(&l, ram + a + 32 + i / 2 * 4, 4);
    h |= (uint32_t)(x >> 16 & 0xffff) << s; l |= (uint32_t)(x & 0xffff) << s; w(a + i / 2 * 4, h); w(a + 32 + i / 2 * 4, l); }
static int one(int kind, int behind) {
    static const int16_t p[2][3][3] = { { { -50, -20, -600 }, { 50, -20, -600 }, { 0, -20, 200 } }, { { 0, -20, -600 }, { 50, -20, 200 }, { -50, -20, 200 } } };
    memset(ram, 0, sizeof ram); memset(out, 0, sizeof out);
    const float n = 10, f = 1000, m[16] = { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, -(f + n) / (f - n), -1, 0, 0, -2 * f * n / (f - n), 0 };
    for (int i = 0; i < 16; i++) { half(0x1000, i, m[i]); half(0x1040, i, i % 5 == 0); }
    w(0x1080, 640 << 16 | 480); w(0x1084, 511 << 16); w(0x1088, 640 << 16 | 480); w(0x108c, 511 << 16);
    for (int i = 0; i < 3; i++) { const int16_t* q = p[behind - 1][i]; w(0x1100 + 16 * i, (uint32_t)q[0] << 16 | (uint16_t)q[1]); w(0x1104 + 16 * i, (uint32_t)q[2] << 16); w(0x110c + 16 * i, 0x808080ff); }
    uint32_t a = 0x2000;
#define C(x, y) do { w(a, x); w(a + 4, y); a += 8; } while (0)
    const uint32_t fog = 4000u << 16 | (uint16_t)-3700;     // none up to z/w = 0.925, all at 0.99
    if (kind == 2) { C(0xda380007 ^ 1, 0x1000); C(0xda380003 ^ 1, 0x1040); C(0xdc080008, 0x1080); C(0xdb080000, fog); C(0xd9000000, 0x210004); C(0x01003006, 0x1100); C(0x05000204, 0); C(0xdf000000, 0); }
    else { C(0x01030040, 0x1000); C(0x01020040, 0x1040); C(0x03800010, 0x1080); C(0xbc000008, fog); C(0xb7000000, 0x10204); C(0x04000c2f, 0x1100); C(0xbf000000, 0x000204); C(0xb8000000, 0); }
    geo_kind = kind; unsigned k = geo_list(ram, 0x2000, out, 4096), worst = 0, far = 0, tris = 0;
    for (unsigned i = 0; i < k; ) {
        if ((out[i] >> 24 & 0xc8) != 0x88) { i += 2; continue; }
        tris++;
        for (int c = 0; c < 3; c++) { unsigned al = out[i + 4 + c] & 255; float iw; memcpy(&iw, &out[i + 13 + c], 4);
            if (1 / iw > 590) { if (al > far) far = al; } else if (1 / iw < 20 && al > worst) worst = al; }
        i += 16;
    }
    int ok = tris && far > 100 && worst < far; printf("%s  program %d, %d behind: %u triangles, fog %u far off, at most %u near the camera\n", ok ? "PASS" : "FAIL", kind, behind, tris, far, worst); return !ok;
}
int main(void) { int bad = 0; for (int kind = 1; kind < 3; kind++) for (int b = 1; b < 3; b++) bad |= one(kind, b); return bad; }

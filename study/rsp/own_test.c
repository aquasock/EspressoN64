// SPDX-License-Identifier: GPL-3.0-or-later
// own_test.sh: triangles that a game makes itself, of every kind and among other commands, must come out as they went in, one that
// is not whole not at all. The numbers are made up.
#include <stdio.h>
#include <string.h>
#include "geo.h"
static uint8_t ram[0x800000]; static uint32_t out[65536], a = 0x1000;
static void c(uint32_t x, uint32_t y) { *(uint32_t*)(ram + a) = x; *(uint32_t*)(ram + a + 4) = y; a += 8; }
int main() {
    static const int len[8] = {8, 12, 24, 28, 24, 28, 40, 44}; int bad = 0;
    for (int prog = 0; prog < 4; prog++) for (int t = 0; t < 8; t++) for (int cut = -1; cut < 2; cut++) {
        if (prog == 2) continue; a = 0x1000; uint32_t w[64]; int n = len[t] + cut;      // one too few, whole, one too many
        for (int i = 0; i < n; i++) w[i] = i ? 0x9e3779b1u * (i + t * 64) : 0xc8000000 + (t << 24);
        c(0xe7000000, 0); for (int i = 0; i < n; i++) c((i == n - 1 ? 0xb3u : i & 1 ? 0xb2u : 0xb4u) << 24, w[i]); c(0xfa000000, 0x12345678); c(0xb8000000, 0);
        geo_kind = prog; int m = geo_list(ram, 0x1000, out, 65536), want = cut || prog == 1 ? 0 : n;      // F3DEX has other commands there
        int ok = m == want + 4 && out[0] == 0xe7000000 && !memcmp(out + 2, w, want * 4) && out[2 + want] == 0xfa000000 && out[3 + want] == 0x12345678;
        if (!ok) { printf("  program %d, triangle %x, %d words: %d come out, not %d\n", prog, 0xc8 + t, n, m, want + 4); bad++; }
    }
    printf("%s  72 triangles of a game's own, %d wrong\n", bad ? "FAIL" : "PASS", bad); return !!bad;
}

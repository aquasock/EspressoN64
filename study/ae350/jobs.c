// SPDX-License-Identifier: GPL-3.0-or-later
// jobs JOBS.pak OUT [NAME...]: the geometry jobs of study/rsp/pack.c as the console has them in its memory, for speed.c, each with
// what the PC gets for it. OUT: their number, and for each {name[24], kind, pages, words, sum, list, pages' numbers, pages, two free
// places in the RDRAM for the lists}, the two before the last as places in OUT. The lists have to be in the RDRAM's 8 MiB: DDR3Mux.vhd
// gives the RDP nothing from behind them. Free is what is neither a page of the job nor drawn on by it. Built with geo.c, -DFABRIC -DBIG=1. The jobs are games' data: they stay on the PC.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../rsp/geo.h"
struct job { char name[24]; int32_t kind; uint32_t pages, words, sum, list, at, data, out[2]; };
static uint8_t used[32]; static void use(uint32_t a, uint32_t n) { for (uint32_t e = a + n; a < e && a < 0x800000; a = (a | 0x3ffff) + 1) used[a >> 18] = 1; }
static uint8_t R[0x801000]; static uint32_t out[65536];
int main(int n, char** v) {
    FILE* f = fopen(v[1], "rb"); static struct job j[64]; int k = 0; uint8_t* d = calloc(1, 16 << 20); uint32_t end = 4096; if (!f) return 1;
    struct { char name[24]; int32_t kind; uint32_t pages, words, sum; } h;
    while (fread(&h, sizeof h, 1, f) == 1) {
        static uint32_t dm[1024], no[2048]; int want = n == 3 && h.kind >= 0; for (int i = 3; i < n; i++) want |= !strcmp(v[i], h.name);
        if (fread(dm, 4096, 1, f) != 1) return 1;
        memset(R, 0, sizeof R); uint32_t at = end, data = (at + 4 * h.pages + 4095) & ~4095;
        for (uint32_t i = 0; i < h.pages; i++) {
            if (fread(&no[i], 4, 1, f) != 1 || fread(R + no[i] * 4096, 4096, 1, f) != 1) return 1;
            uint32_t* w = (uint32_t*)(R + no[i] * 4096); for (int q = 0; q < 1024; q++) w[q] = __builtin_bswap32(w[q]);
            if (want) memcpy(d + data + 4096 * i, w, 4096);
        }
        if (!want) continue;
        geo_kind = h.kind; uint32_t w = geo_list(R, dm[0xff0 / 4], out, 65536), sum = 0;
        for (uint32_t i = 0; i < w; i++) sum = sum * 31 + out[i];
        if (w != h.words) printf("%s: %u words, %u in the pack\n", h.name, w, h.words);
        // 256 KiB each. Drawn on: 480 lines of an image as wide as 400 or more, else 240, and the z image is as large as the last
        memset(used, 0, sizeof used); used[0] = used[4] = used[31] = 1; uint32_t wide = 320, seg = 0; for (uint32_t i = 0; i < h.pages; i++) use(no[i] * 4096, 4096);
        for (uint32_t i = 0; i < w; ) { uint32_t c = __builtin_bswap32(out[i]), a = __builtin_bswap32(out[i + 1]) & 0xffffff, op = c >> 24 & 63;
            if (c >> 30 == 2) { i += 16; continue; }
            if (op == 0x3f) { wide = (c & 1023) + 1; use(a, wide * (wide >= 400 ? 480 : 240) * ((c >> 19 & 3) == 3 ? 4 : 2)); }
            if (op == 0x3e) use(a, wide * (wide >= 400 ? 480 : 240) * 2);
            i += op >> 3 == 1 ? 8 + (op & 4 ? 16 : 0) + (op & 2 ? 16 : 0) + (op & 1 ? 4 : 0) : op == 0x24 || op == 0x25 ? 4 : 2; }
        int o = 0; for (int b = 31; b >= 0 && o < 2; b--) if (!used[b]) j[k].out[o++] = b << 18;
        if (o < 2) { printf("%s: no room for its lists\n", h.name); return 1; }
        memcpy(d + at, no, 4 * h.pages); memcpy(j[k].name, h.name, 24); j[k].kind = h.kind; j[k].pages = h.pages; j[k].words = w; j[k].sum = sum; j[k].list = dm[0xff0 / 4]; j[k].at = at; j[k++].data = data; end = data + 4096 * h.pages;
    }
    *(uint32_t*)d = k; memcpy(d + 4, j, k * sizeof *j); f = fopen(v[2], "wb"); fwrite(d, 1, end, f); fclose(f); printf("%d jobs, %u bytes\n", k, end); return 0;
}

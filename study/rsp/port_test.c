// SPDX-License-Identifier: GPL-3.0-or-later
// port_test JOBS.pak: the sound jobs of a pack by port.py's sources, the memory with the high byte first, against the pack's sums (port_test.sh)
#include <stdio.h>
#include <string.h>
#include "hle_external.h"
#include "hle_internal.h"
#include "hle.h"
static uint8_t R[0x1001000], D[8192]; static unsigned reg[32]; static struct hle_t H; extern int hle_warned;
#ifdef ASIDE                                            // with what the AE350 does with parts of its cache's lines
#define ASIDE_RAM R
#define ASIDE_FLUSH() (void)0
#define ASIDE_PUT(to, from, n) memcpy(to, from, n)
#include "../ae350/aside.h"
void ram_save(uint32_t a, const void* from, unsigned n) { aside_save(a, from, n); }
#else
static int aside_most; static void aside_end(void) {}
#endif
int main(int n, char** v) {
    FILE* f = fopen(v[1], "rb"); struct { char name[24]; int32_t kind; uint32_t pages, words, sum; } h; int jobs = 0, bad = 0; if (!f) return 1;
    while (fread(&h, sizeof h, 1, f) == 1) {
        memset(R, 0, sizeof R); if (fread(D, 4096, 1, f) != 1) return 1;
        for (uint32_t i = 0, p; i < h.pages; i++) if (fread(&p, 4, 1, f) != 1 || fread(R + p * 4096, 4096, 1, f) != 1) return 1;
        if (h.kind >= 0) continue;
        uint32_t base = 0, sum = 0, *w = (uint32_t*)R; for (int k = 0; k < 0x200000; k++) { base = base * 31 - w[k]; w[k] = __builtin_bswap32(w[k]); }
        memset(&H, 0, sizeof H); hle_init(&H, R, D, D, reg, reg+1, reg+2, reg+3, reg+4, reg+5, reg+6, reg+7, reg+8, reg+9, reg+10, reg+11, reg+12, reg+13, reg+14, reg+15, reg+16, reg+17, 0);
        hle_execute(&H); aside_end(); for (int k = 0; k < 0x200000; k++) sum = sum * 31 + __builtin_bswap32(w[k]);
        int ok = sum + base == h.sum; jobs++; bad += !ok; if (!ok) printf("%s differs\n", h.name);
    }
    printf("%s  %d sound jobs, %d differ, %d warnings, %d lines kept at most\n", bad || !jobs || hle_warned ? "FAIL" : "PASS", jobs, bad, hle_warned, (int)aside_most); return bad || !jobs;
}

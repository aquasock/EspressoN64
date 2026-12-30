// SPDX-License-Identifier: GPL-3.0-or-later
// rsptime FILE: runs the RSP's jobs of a pack on the AE350 under EspressoOS, caches cold, interrupts off, each with the HDMI
// picture reading the DDR3 (p1) and without it (p0). For each the cycles, the cycles to write the data cache back after it, and
// from exts_perf.sv the lines missed and the bus clocks (75 MHz) spent waiting for them and with the RAM port not ready.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "geo.h"
#include "hle_external.h"
#include "hle_internal.h"
#include "hle.h"
const unsigned heap_size = 12 << 20;
#define REG(a) (*(volatile uint32_t*)(a))
#define PERF(o) REG(0xe8020000u + (o))
#define VID REG(0xe8010000u)
#define CSRR(n) ({ uint32_t v_; __asm__ volatile("csrr %0, " n : "=r"(v_)); v_; })
#define ON { __asm__ volatile("csrc mstatus, 8"); __asm__ volatile("csrs mstatus, %0" :: "r"(0x6000)); }
#define OFF { __asm__ volatile("csrc mstatus, %0" :: "r"(0x6000)); __asm__ volatile("csrs mstatus, 8"); }
static void flush(void) { __asm__ volatile("fence\n csrw 0x7cc, %0\n fence" :: "r"(6)); }          // L1D_WBINVAL_ALL, as the kernel does it
static unsigned reg[32]; static struct hle_t H; static uint8_t R[0x801000] __attribute__((aligned(4096))), dm[4096], D[8192];
int main(int n, char** v) {
    FILE* f = n > 1 ? fopen(v[1], "rb") : 0; uint32_t* out = malloc(262144); if (!f || !out) { puts("no file or memory"); return 1; }
    uint32_t vid = VID, bad = 0, t, i; ON
    t = CSRR("mcycle"); for (i = 0; i < 1000; i++) (void)PERF(4); uint32_t rd = CSRR("mcycle") - t;
    uint32_t pf = PERF(0x40); t = CSRR("mcycle"); for (i = 0; i < 1000; i++) PERF(0x40) = pf; uint32_t wr = CSRR("mcycle") - t;
    flush(); t = CSRR("mcycle"); flush(); uint32_t fl = CSRR("mcycle") - t; OFF
    printf("ids %08lx %08lx picture %lx ahead %lu; register read %lu.%03lu write %lu.%03lu clean flush %lu cycles\n", PERF(0), REG(0xe8010014u), vid, pf, rd / 1000, rd % 1000, wr / 1000, wr % 1000, fl);
    struct { char name[24]; int32_t kind; uint32_t pages, words, sum; } h; long at = 0;
    while (fseek(f, at, SEEK_SET) == 0 && fread(&h, sizeof h, 1, f) == 1) {
        for (int pic = 1; pic >= 0; pic--) {
            fseek(f, at + sizeof h, SEEK_SET); memset(R, 0, 0x800000); if (fread(dm, 4096, 1, f) != 1) return 1;
            for (i = 0; i < h.pages; i++) { uint32_t p; if (fread(&p, 4, 1, f) != 1 || p > 2047 || fread(R + p * 4096, 4096, 1, f) != 1) return 1; }
            memcpy(D, dm, 4096); uint32_t base = 0, w = 0; if (h.kind < 0) for (int k = 0; k < 0x200000; k++) base = base * 31 - ((uint32_t*)R)[k];
            memset(&H, 0, sizeof H); hle_init(&H, R, D, D, reg, reg+1, reg+2, reg+3, reg+4, reg+5, reg+6, reg+7, reg+8, reg+9, reg+10, reg+11, reg+12, reg+13, reg+14, reg+15, reg+16, reg+17, 0);
            if (h.kind >= 0) geo_kind = h.kind;
            ON VID = pic ? vid | 1 : vid & ~1u; flush(); __asm__ volatile("fence.i");
            uint32_t m = PERF(0x10), q = PERF(0x14), b = PERF(0x18), pn = PERF(0x44); t = CSRR("mcycle");
            if (h.kind >= 0) w = geo_list(R, *(uint32_t*)(D + 0xff0), out, 65536); else hle_execute(&H);
            uint32_t t1 = CSRR("mcycle"); flush(); uint32_t t2 = CSRR("mcycle");
            m = PERF(0x10) - m; q = PERF(0x14) - q; b = PERF(0x18) - b; pn = PERF(0x44) - pn; VID = vid; OFF
            uint32_t sum = 0; for (unsigned k = 0; k < w; k++) sum = sum * 31 + out[k];
            if (h.kind < 0) { for (int k = 0; k < 0x200000; k++) sum = sum * 31 + ((uint32_t*)R)[k]; sum += base; }
            int ok = sum == h.sum && w == h.words; bad += !ok;
            printf("%s p%d %lu cycles flush %lu miss %lu ahead %lu wait %lu busy %lu %s\n", h.name, pic, t1 - t, t2 - t1, m, pn, q, b, ok ? "same" : "differs"); fflush(stdout);
        }
        at += sizeof h + 4096 + h.pages * 4100L;
    }
    printf("end of jobs, %lu differ\n", bad); return 0;
}

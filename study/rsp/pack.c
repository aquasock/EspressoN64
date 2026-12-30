// SPDX-License-Identifier: GPL-3.0-or-later
// pack OUT KIND:NAME:FILE...: the pages each job touches
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>
#include <unistd.h>
#include <sys/mman.h>
#include "geo.h"
#include "hle_external.h"
#include "hle_internal.h"
#include "hle.h"
static uint8_t *R, hit[2049], D[4096]; static uint32_t out[65536], reg[32]; static struct hle_t H;
static void fault(int s, siginfo_t* i, void* c) { long p = ((uint8_t*)i->si_addr - R) >> 12; if (p < 0 || p > 2048) _exit(9); hit[p] = 1; mprotect(R + (p << 12), 4096, PROT_READ | PROT_WRITE); }
int main(int n, char** v) {
    FILE* o = fopen(v[1], "wb"); R = mmap(0, 0x801000, 3, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); struct sigaction a = { .sa_sigaction = fault, .sa_flags = SA_SIGINFO }; sigaction(SIGSEGV, &a, 0);
    static uint8_t src[0x801000]; long total = 0;
    for (int i = 2; i < n; i++) {
        int kind = atoi(strtok(v[i], ":")); char* name = strtok(0, ":"); FILE* f = fopen(strtok(0, ":"), "rb"); if (!f || fread(src, 1, sizeof src, f) != sizeof src) return 1; fclose(f);
        mprotect(R, 0x801000, 3); memcpy(R, src, 0x800000); memcpy(D, src + 0x800000, 4096); memset(hit, 0, sizeof hit); mprotect(R, 0x801000, PROT_NONE);
        int gfx = kind >= 0; unsigned w = 0;
        if (gfx) { geo_kind = kind; w = geo_list(R, *(uint32_t*)(D + 0xff0), out, 65536); }
        else { memset(&H, 0, sizeof H); hle_init(&H, R, D, D, reg, reg+1, reg+2, reg+3, reg+4, reg+5, reg+6, reg+7, reg+8, reg+9, reg+10, reg+11, reg+12, reg+13, reg+14, reg+15, reg+16, reg+17, 0); hle_execute(&H); }
        mprotect(R, 0x801000, 3); unsigned np = 0, sum = 0; for (int p = 0; p < 2048; p++) np += hit[p]; for (unsigned k = 0; k < w; k++) sum = sum * 31 + out[k]; if (!gfx) for (int k = 0; k < 0x200000; k++) sum = sum * 31 + ((uint32_t*)R)[k] - ((uint32_t*)src)[k];
        struct { char name[24]; int32_t kind; uint32_t pages, words, sum; } h = { "", kind, np, w, sum }; strncpy(h.name, name, 23);
        fwrite(&h, sizeof h, 1, o); fwrite(src + 0x800000, 4096, 1, o); for (uint32_t p = 0; p < 2048; p++) if (hit[p]) { fwrite(&p, 4, 1, o); fwrite(src + p * 4096, 4096, 1, o); }
        total += np; printf("%s %d pages %u words %08x\n", h.name, np, w, sum);
    }
    fclose(o); printf("%.1f MB\n", total * 4100 / 1e6);
}

// SPDX-License-Identifier: GPL-3.0-or-later
// How long the RSP's geometry takes the AE350 inside the console: each job of jobs.c with study/rsp/geo.c, its caches empty, four times:
// with bytes swapped by shifts and by the DSP instructions, and each with the rest quiet and busy. Busy is the RDP drawing that very job,
// the N64's CPU missing its caches all the time and the picture on the screen (boot/ae350_speed.s). The results go to the RDRAM at
// 007F_0000, {number of jobs, what the core can do, marks, 0} and 8 words a job; speed.py reads them.
#include <stdint.h>
#include <string.h>
#include "../rsp/a25.h"
typedef volatile uint32_t v32;
#define W(a) (*(v32*)(0xe8000000u + (a)))
#define CSRR(n) ({ uint32_t v_; __asm__ volatile("csrr %0, " n : "=r"(v_)); v_; })
extern int p_geo_kind, d_geo_kind;                      // geo.c twice: BIG=1 and BIG=2
unsigned p_geo_list(uint8_t*, uint32_t, uint32_t*, unsigned), d_geo_list(uint8_t*, uint32_t, uint32_t*, unsigned);
struct job { char name[24]; int32_t kind; uint32_t pages, words, sum, list, at, data, out[2]; };
static uint32_t* const RAM = (uint32_t*)0x40000000;
static uint32_t res[4 + 64 * 8]; volatile uint32_t trapped;
static uint32_t be(uint32_t v) { v = v >> 16 | v << 16; return (v >> 8 & 0xff00ff) | (v & 0xff00ff) << 8; }
static void flush(void) { __asm__ volatile("fence\n csrw 0x7cc, %0\n fence" :: "r"(6)); W(0x8000) = 0; __asm__ volatile("fence"); (void)*(v32*)0x5c1ff000; }
static void load(const uint8_t* d, const struct job* j) {
    const uint32_t* no = (const uint32_t*)(d + j->at); for (uint32_t i = 0; i < j->pages; i++) memcpy(RAM + no[i] * 1024, d + j->data + i * 4096, 4096);
}
static int idle(uint32_t ms) { uint32_t t = CSRR("mcycle"); while (W(0x300c) & 0x170) if (CSRR("mcycle") - t > ms * 750000) return 0; return 1; }     // busy: DMA, command buffer, pipe, TMEM
int speed(uint32_t* head) {
    const uint8_t* d = (const uint8_t*)head + head[5]; uint32_t n = *(const uint32_t*)d, dsp, stuck = 0; const struct job* J = (const struct job*)(d + 4);
    // SWAP8 and SWAP16, if they are there and are what they are taken for
    uint32_t x = 0x12345678; trapped = 0; __asm__ volatile("" : "+r"(x)); A25_BSWAP32(x); __asm__ volatile("" : "+r"(x) :: "memory"); dsp = !trapped && x == 0x78563412;
    __asm__ volatile("csrs 0x7ca, %0\n fence.i\n csrs mstatus, %1" :: "r"(3), "r"(0x6000));
    memset(res, 0, sizeof res); res[0] = n; res[1] = dsp | (trapped ? 2 : 0); res[3] = x;
    for (uint32_t i = 0; i < n; i++) {
        const struct job* j = J + i; uint32_t* r = res + 4 + 8 * i, ok = 0;
        for (int k = 0; k < 4; k++) {                   // plain, DSP; quiet, busy
            if ((k & 1) && !dsp) continue;
            if ((k & 2) && stuck) continue;
            load(d, j); flush();
            if (k & 2) {                                // what it drew the last time is still there: the list just made
                W(0xffc) = 1; W(0x300c) = 1; W(0x3000) = j->out[0]; W(0x3004) = j->out[0] + (j->words & ~1u) * 4;
            }
            // while the RDP reads the first the next list goes elsewhere, as a game's would
            uint32_t* o = RAM + j->out[k >> 1] / 4; __asm__ volatile("fence.i"); uint32_t t = CSRR("mcycle"), w;
            if (k & 1) { d_geo_kind = j->kind; w = d_geo_list((uint8_t*)RAM, j->list, o, 65536); } else { p_geo_kind = j->kind; w = p_geo_list((uint8_t*)RAM, j->list, o, 65536); }
            uint32_t t1 = CSRR("mcycle"); flush(); r[k] = t1 - t; r[4] += CSRR("mcycle") - t1;
            if (k & 2) { if (W(0x300c) & 0x170) ok |= 16 << k; W(0xffc) = 0; if (!idle(100)) stuck = (i + 1) | (W(0x300c) & 0xfff) << 8, res[3] = W(0x3008); }
            uint32_t sum = 0; for (uint32_t q = 0; q < w; q++) sum = sum * 31 + o[q];
            if (sum == j->sum && w == j->words) ok |= 1 << k;
        }
        r[5] = ok; r[6] = j->words; memcpy(r + 7, j->name, 4);
    }
    res[2] = stuck; for (uint32_t i = 0; i < 4 + 8 * n; i++) RAM[0x1fc000 + i] = be(res[i]);
    flush(); W(0x4000) = 1; for (;;) ;
}

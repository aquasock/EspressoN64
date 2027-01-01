// SPDX-License-Identifier: GPL-2.0-or-later
// The game's threads, for the second page of the stop screen. libultra, which nearly every game is built on, keeps all threads in one
// list, and the kernel's tables are at another place in each game: so the list is found by what it looks like, an OSThread after
// another by tlnext (0c) to the mark at its end, whose priority is -1. The longest such list is taken.
// out, 56 words: 7ead0000 and how many threads, the word given, 0, 0; then four words a thread, 13 at most: {id, priority, state, flags, a byte
// each}, the PC it goes on at, the queue it waits in, {messages in there, room for how many}, 16 bits each. States: 1 stopped, 2 ready,
// 4 runs, 8 waits. A thread with flags has made a fault, and a row more: ffff0000 and the cause, the bad address, ra, sp.
#pragma once
#include <stdint.h>
#ifndef THR_WORD
#define THR_WORD(v) (v)                                  // how a word of the memory is read: the AE350 has to turn it round
#endif
#define THREADS_END 0x800000u
static inline int thr_ram(uint32_t p) { return p >= 0x80000000u && p < 0x80000000u + THREADS_END - 0x1b0 && !(p & 7); }
static int thr_is(const uint32_t* r, uint32_t a) {      // r: the RDRAM
    const uint32_t* t = r + a / 4; uint32_t s = THR_WORD(t[4]) >> 16, pc = THR_WORD(t[0x11c / 4]);
    return s && s <= 8 && !(s & (s - 1)) && !(THR_WORD(t[4]) & 0xfffc) && THR_WORD(t[1]) < 256 && thr_ram(THR_WORD(t[3])) && pc && !(pc & 3);
}
static int threads(const uint32_t* r, uint32_t* out, uint32_t word) {
    uint32_t best = 0; int most = 0;
    for (uint32_t a = 0; a + 0x1b0 < THREADS_END; a += 8) {
        int n = 0; uint32_t p = a;
        while (n < 64 && thr_is(r, p)) { n++; p = THR_WORD(r[p / 4 + 3]) & (THREADS_END - 1); }
        if (n > most && n < 64 && THR_WORD(r[p / 4 + 1]) == ~0u) { most = n; best = a; }
    }
    for (int i = 0; i < 56; i++) out[i] = 0;
    out[0] = 0x7ead0000 | most; out[1] = word; uint32_t a = best;
    for (int i = 0, row = 1; i < most && row < 14; i++, a = THR_WORD(r[a / 4 + 3]) & (THREADS_END - 1)) {
        const uint32_t* t = r + a / 4; uint32_t* w = out + 4 * row++, q = THR_WORD(t[2]);
        w[0] = THR_WORD(t[5]) << 24 | THR_WORD(t[1]) << 16 | (THR_WORD(t[4]) >> 16) << 8 | (THR_WORD(t[4]) & 255); w[1] = THR_WORD(t[0x11c / 4]); w[2] = q;
        if (THR_WORD(t[4]) >> 16 == 8 && q >= 0x80000000u && q < 0x80000000u + THREADS_END - 0x20 && !(q & 3)) {
            uint32_t m = (q & (THREADS_END - 1)) / 4; if (THR_WORD(r[m + 4]) - 1 >= 0xffff || THR_WORD(r[m + 2]) > THR_WORD(r[m + 4])) m--;   // one that waits to send is in the queue's second list
            w[3] = THR_WORD(r[m + 2]) << 16 | (THR_WORD(r[m + 4]) & 0xffff);
        }
        if ((THR_WORD(t[4]) & 3) && row < 14) { w = out + 4 * row++; w[0] = 0xffff0000 | (THR_WORD(t[0x120 / 4]) & 0xffff); w[1] = THR_WORD(t[0x124 / 4]); w[2] = THR_WORD(t[0x104 / 4]); w[3] = THR_WORD(t[0xf4 / 4]); }
    }
    return most;
}

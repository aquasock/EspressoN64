// SPDX-License-Identifier: GPL-2.0-or-later
// What the sound code writes into a part of a cache line. The AE350's cache gives back whole lines of 32 bytes, and games put things of
// the N64's CPU into the other 16, as its own lines are no longer: whatever the CPU wrote there meanwhile would be lost. (A note of
// Mario Kart 64's so lost the address of its sound.) So such bytes wait here, where the sound code finds them again, and go to the
// memory past the cache at the task's end, byte for byte and no others. Whole lines go by the cache as ever.
// Whoever includes this gives ASIDE_RAM, the memory; ASIDE_FLUSH(), after which the cache holds nothing; and ASIDE_PUT(to, from, n),
// n bytes past the cache, 1, 2, 4 or 16 of them and to a multiple of n.
#pragma once
#include <stdint.h>
#include <string.h>
#define ASIDE_LINES 256                                 // at most; the table has twice as many places
struct aside { uint8_t b[32]; uint32_t line, mask, to_32[6]; };
#ifdef ASIDE_TABLE                                      // where the table is, all 0 at first
#define aside_tab ((struct aside*)ASIDE_TABLE)
#else
static struct aside aside_tab[2 * ASIDE_LINES] __attribute__((aligned(32)));
#endif
static uint16_t aside_used[ASIDE_LINES]; static uint32_t aside_n, aside_most;
uint32_t ram_kept[32];                                  // ram.h: a bit for each line that may be here
static struct aside* aside_at(uint32_t line) {          // its place, or a free one: mask 0
    uint32_t i = (line * 0x9e3779b1u) >> 23; while (aside_tab[i].mask && aside_tab[i].line != line) i = (i + 1) & (2 * ASIDE_LINES - 1); return &aside_tab[i];
}
static void aside_end(void) {
    if (!aside_n) return;
    ASIDE_FLUSH();                                      // the lines were read by the cache, which must not answer for them after this
    for (uint32_t k = 0; k < aside_n; k++) {
        struct aside* e = &aside_tab[aside_used[k]]; uint8_t* d = ASIDE_RAM + 32 * e->line;
        for (uint32_t i = 0; i < 32; ) {
            uint32_t m = e->mask >> i, n = !(i & 15) && (m & 0xffff) == 0xffff ? 16 : !(i & 3) && (m & 15) == 15 ? 4 : !(i & 1) && (m & 3) == 3 ? 2 : 1;
            if (m & 1) ASIDE_PUT(d + i, e->b + i, n);
            i += n;
        }
        e->mask = 0;
    }
    if (aside_n > aside_most) aside_most = aside_n; aside_n = 0; memset(ram_kept, 0, sizeof ram_kept);
}
static void aside_save(uint32_t a, const uint8_t* s, uint32_t n) {
    while (n) {
        uint32_t at = a & 31, k = 32 - at, line = a >> 5; if (k > n) k = n;
        int kept = ram_kept[line >> 5 & 31] >> (line & 31) & 1;
        if (k == 32) memcpy(ASIDE_RAM + a, s, 32);
        if (k < 32 || kept) {
            struct aside* e = aside_at(line);
            if (!e->mask && k < 32) {
                if (aside_n == ASIDE_LINES) { aside_end(); e = aside_at(line); }
                e->line = line; aside_used[aside_n++] = e - aside_tab; ram_kept[line >> 5 & 31] |= 1u << (line & 31);
            }
            if (e->mask || k < 32) { memcpy(e->b + at, s, k); e->mask |= (k == 32 ? ~0u : (1u << k) - 1) << at; }
        }
        a += k; s += k; n -= k;
    }
}
void ram_load(uint32_t a, void* to, unsigned n) {       // ram.h calls it only where a line may be here
    uint8_t* d = to;
    for (; n; n--, a++) { struct aside* e = aside_at(a >> 5); *d++ = e->mask >> (a & 31) & 1 ? e->b[a & 31] : ASIDE_RAM[a]; }
}

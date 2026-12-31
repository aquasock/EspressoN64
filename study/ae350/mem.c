// SPDX-License-Identifier: GPL-3.0-or-later
// Is what the AE350 reads right? A minute of reads as fast as they come, while the RDP draws, the N64's CPU misses its caches and the picture is on
// (boot/ae350_speed.s). Rounds by turns, ROUNDS says which: 1, 256 KiB written once and read 8 times; 2, copied 4 times, read back, with
// the program fetched anew for every KiB, so that fills, write-backs and fetches come among each other; 4, eight lines written, the
// cache emptied as rsp.c does it and the lines read, 32,768 times; 8, the same with 16 KiB, 256 times; 16, one word of a line changed, the
// cache emptied and eight lines looked at, 65,536 times. BESIDE: next to another program that has the console for itself (wake.py): it is
// let go on at once, no RDP, and the results go on its pictures, BESIDE's width, at 2 and 3 MiB. A wrong word is read again from the memory:
// right then, the read was wrong; wrong still, what stands there is. One wrong byte is planted at the start and must be found.
// Results to the RDRAM at 007F_0000, {records, 0, 0, 0} and 8 words each; mem.py reads them.
#include <stdint.h>
#include <string.h>
#include "hexpage.h"
typedef volatile uint32_t v32;
#define W(a) (*(v32*)(0xe8000000u + (a)))
#define CSRR(n) ({ uint32_t v_; __asm__ volatile("csrr %0, " n : "=r"(v_)); v_; })
#define A ((v32*)0x5e000000)
#define B ((v32*)0x5e100000)
#define D ((v32*)0x5e200000)
#ifndef SECONDS
#define SECONDS 60
#endif
#ifndef BESIDE
#define BESIDE 0
#endif
#ifndef RDP
#define RDP !BESIDE
#endif
#ifndef ROUNDS
#define ROUNDS 31
#endif
enum { WORDS = 1 << 16, KEPT = 12 };
volatile uint32_t trapped, trap_pc, trap_why, trap_ra, trap_val;
// 0 seconds, 1 KiB read, 2 KiB copied and read back, 3 words planted and found, 4 reads wrong, 5 words wrong in the memory,
// 6 of all wrong bytes those equal to the one 8 bytes before, 7 wrong bytes; 8..15 wrong bytes by lane; 16..20 a trap; 21 lines written and
// emptied; 22 lists drawn; 23 thousands of times one word was changed; then KEPT times {address, read, right, again, before, round, that word}
static uint32_t res[4 + 8 * (3 + KEPT)], *const r = res + 4, planted, seed, word;
static inline uint32_t right(uint32_t i) { if (seed & 2) return (i & 2 ? 0xffffffffu : 0) ^ seed * 0x01010101u; i = (i ^ seed << 16) * 0x9e3779b1u; return i ^ i >> 15; }
static void flush(void) { __asm__ volatile("fence\n csrw 0x7cc, %0\n fence" :: "r"(6) : "memory"); W(0x8000) = 0; __asm__ volatile("fence" ::: "memory"); (void)*(v32*)0x5c1ff000; }
static inline uint32_t be(uint32_t v) { v = v >> 16 | v << 16; return (v >> 8 & 0xff00ff) | (v & 0xff00ff) << 8; }
static void end(void) {
    static uint32_t* const RAM = (uint32_t*)0x40000000; res[0] = 3 + KEPT; r[16] = trapped; r[17] = trap_pc; r[18] = trap_why; r[19] = trap_ra; r[20] = trap_val;
    if (BESIDE) for (r[23] |= 0xbe000000; ; ) { hexpage((uint16_t*)(RAM + 0x80000), BESIDE, r); hexpage((uint16_t*)(RAM + 0xc0000), BESIDE, r); flush(); }
    for (uint32_t i = 0; i < sizeof res / 4; i++) RAM[0x1fc000 + i] = be(res[i]);
    W(0xffc) = 0; flush(); W(0x4000) = 1; for (;;) ;
}
void caught(void) { trapped = 1; end(); }
static __attribute__((noinline)) void wrong(v32* p, uint32_t i, uint32_t v) {
    uint32_t w = right(i), before = i >= 2 ? right(i - 2) : 0; flush(); uint32_t again = p[i];
    if (planted && p == A && i == 777) { r[3] += v == (w ^ 0x5500) && again == v; return; }
    uint32_t n = r[4] + r[5]; r[again == w ? 4 : 5]++;
    for (int b = 0; b < 4; b++) if ((v ^ w) >> 8 * b & 255) { r[7]++; r[8 + b + 4 * (i & 1)]++; r[6] += !((v ^ before) >> 8 * b & 255); }
    if (n < KEPT) { uint32_t* q = r + 24 + 8 * n; q[0] = (uint32_t)(p + i); q[1] = v; q[2] = w; q[3] = again; q[4] = before; q[5] = seed; q[6] = word; }
}
// the RDP fills 320 by 240 points of 32 bits over and over, a rectangle inside the other, each piece of work a list of its own
static void draw(void) {
    static uint32_t* const L = (uint32_t*)0x40700000; static int made;
    if (!RDP) return;
    if (!made) {
        static const uint32_t set[] = { 0xef300000, 0, 0xff18013f, 0x00500000, 0xed000000, 0x005003c0, 0xf7000000, 0x12345678 };
        uint32_t* o = L; for (int i = 0; i < 8; i++) *o++ = be(set[i]);
        for (int i = 0; i < 60; i++) { *o++ = be(0xf6000000 | (319 - i) << 14 | (239 - i) << 2); *o++ = be(i << 14 | i << 2); }
        *o++ = be(0xe9000000); *o++ = 0; made = (o - L) * 4; flush(); W(0x300c) = 1;
    }
    static int going;
    if (going && (W(0x300c) & 0x170)) return;           // still at it
    W(0x3000) = 0x700000; W(0x3004) = 0x700000 + made; going = 1; r[22]++;
}
static void look(v32* p, uint32_t from, uint32_t n, int fetch) { for (uint32_t i = from; i < from + n; i++) { uint32_t v = p[i]; if (!(i & 1023)) draw(); if (__builtin_expect(v != right(i), 0)) wrong(p, i, v); if (fetch && !(i & 255)) __asm__ volatile("fence.i"); } }
int rsp(void) {
    __asm__ volatile("csrs 0x7ca, %0\n fence.i" :: "r"(3)); memset(res, 0, sizeof res); if (BESIDE) W(0x4000) = 1; else W(0xffc) = 1;
    uint32_t t = CSRR("mcycle");
    for (seed = 0; ; seed++) {
        const int kind = (seed >> 2) % 5;                // four of a kind, for right()'s patterns
        if (seed && !(ROUNDS >> kind & 1)) continue;
        if (kind == 4) {
            for (uint32_t i = 0; i < 64; i++) D[i] = right(i);
            for (uint32_t k = 0; k < 65536; k++) {
                const uint32_t at = (k & 7) * 8; word = k; D[at] = word; flush();
                for (uint32_t i = 0; i < 64; i++) { uint32_t v = D[i]; if (__builtin_expect(v != (i == at ? word : right(i)), 0)) wrong(D, i, v); }
                D[at] = right(at);
            }
            r[23] += 65; word = 0;
            while (CSRR("mcycle") - t >= 750000000) { t += 750000000; if (++r[0] >= SECONDS) end(); }
            continue;
        }
        if (kind >= 2) {                                // other lines and other words each time
            const uint32_t n = kind == 2 ? 64 : 4096; uint32_t at = 0;
            for (int k = 0; k < (kind == 2 ? 32768 : 256); k++) {
                for (uint32_t i = at; i < at + n; i++) B[i] = right(i);
                flush(); look(B, at, n, 0); r[21] += n / 8;
                for (uint32_t i = at; i < at + n; i++) B[i] = ~right(i);
                flush(); at = (at + n) & (WORDS - 1);
            }
            while (CSRR("mcycle") - t >= 750000000) { t += 750000000; if (++r[0] >= SECONDS) end(); }
            continue;
        }
        for (uint32_t i = 0; i < WORDS; i++) A[i] = right(i);
        planted = !seed; if (planted) A[777] ^= 0x5500; flush();
        if (!kind) for (int k = 0; k < 8; k++) { look(A, 0, WORDS, 0); r[1] += 256; }
        else for (int k = 0; k < 4; k++) {
            for (uint32_t i = 0; i < WORDS; i++) { B[i] = A[i]; if (!(i & 255)) __asm__ volatile("fence.i"); }
            look(B, 0, WORDS, 1); r[2] += 256; for (uint32_t i = 0; i < WORDS; i++) B[i] = 0; }
        while (CSRR("mcycle") - t >= 750000000) { t += 750000000; if (++r[0] >= SECONDS) end(); }
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
// The AE350's first program in the console: does what the RSP's will, checks each way to the console, and leaves what it found
// in the RDRAM at 0032_0100 for the N64's CPU to print (boot/ae350_test.s, which starts it). test.py says what the words mean.
#include <stdint.h>
typedef volatile uint32_t v32;
#define M(a) (*(v32 *)(0x40000000u + (a)))              // the RDRAM. Its words are the N64's, the high byte first
#define W(a) (*(v32 *)(0xe8000000u + (a)))              // the window
#ifndef KEEP
#define KEEP 0                                          // 1: only the AE350's own cache is emptied; must fail
#endif
#define CSRR(n) ({ uint32_t v_; __asm__ volatile("csrr %0, " n : "=r"(v_)); v_; })
enum { STEPS, WRONG, WHERE, GOT, WANT, WINDOW, MISS, OUT, SPIN, CACHE, HART, FAULT, FLUSH, HIT, DRAW, DMA, WORDS };
static uint32_t r[WORDS], group;
static uint32_t be(uint32_t w) { return w >> 24 | (w >> 8 & 0xff00) | (w << 8 & 0xff0000) | w << 24; }
static uint32_t now(void) { return CSRR("mcycle"); }
// L1D_WBINVAL_ALL, then the bridge's own lines, then a read, which waits in its queue behind all that was written
static void flush(void) { __asm__ volatile("fence\n csrw 0x7cc, %0\n fence" :: "r"(6)); if (KEEP) return; W(0x8000) = 0; __asm__ volatile("fence"); (void)M(0x320080); }
static uint32_t pat(uint32_t k) { return 0x9e3779b9u * (k + 1) ^ k << 7; }
static void is(uint32_t got, uint32_t want) {
    r[STEPS]++;
    if (got != want && !r[WRONG]++) r[WHERE] = group << 16 | (r[STEPS] & 0xffff), r[GOT] = got, r[WANT] = want;
}
static uint32_t until(uint32_t a, uint32_t mask, uint32_t want) {                                              // about 0.1 s
    uint32_t t = now(), v; while (((v = W(a)) & mask) != want && now() - t < 75000000) ; is(v & mask, want); return now() - t;
}
static void end(void) {
    for (int i = 0; i < WORDS; i++) M(0x320100 + 4 * i) = be(r[i]);
    M(0x320000) = be(r[WRONG] ? 0xbad0bad0 : 0x600d600d);
    flush(); W(0x4000) = 1;                             // BREAK
}
void fault(uint32_t cause, uint32_t pc, uint32_t val) { r[WRONG]++; r[FAULT] = cause << 28 | (pc & 0xfffffff); r[GOT] = val; end(); }
static void dma(uint32_t sp, uint32_t ram, int out) {   // 512 bytes. What is written to is read before: the old must be forgotten
    if (out) { flush(); (void)M(ram); }
    W(0x2000) = sp; W(0x2004) = ram; W(out ? 0x200c : 0x2008) = 0x1ff; r[DMA] = until(0x2018, 1, 0); if (out) flush();
}
static void group_of(uint32_t n) { group = n; M(0x320048) = be(n); flush(); }
// a line known here and changed by the console, with nothing else read between that would drive it out: not even this code, the second time
static __attribute__((noinline)) uint32_t changed(uint32_t a, uint32_t v) {
    W(0x600) = v; flush(); (void)M(a);
    W(0x2000) = 0x600; W(0x2004) = a; W(0x200c) = 0x1ff; while (W(0x2018) & 1) ;
    flush(); return M(a);
}
void main(void) {
    uint32_t i, t, sim = CSRR("mimpid") == 0x53494d;
    for (int on = 0; on < 2; on++) {                    // first without its caches
        if (on) { __asm__ volatile("csrs 0x7ca, %0\n fence.i" :: "r"(3)); }
        group_of(1 + on * 16);                          // what the N64's CPU left in DMEM and IMEM
        is(W(0xfc0), 1); is(W(0xfc4), 0x12345678); is(W(0x1000), 0xcafe0123); is(W(0x1ffc), 0x55aa33cc);
        group_of(2 + on * 16);                          // the memory, by words, halves and bytes
        for (i = 0; i < 256; i++) M(0x300000 + 4 * i) = pat(i);
        for (i = 0; i < 64; i++) *(volatile uint16_t *)(0x40300400 + 2 * i) = pat(i), *(volatile uint8_t *)(0x40300500 + i) = pat(i);
        flush();
        for (i = 0; i < 256; i++) is(M(0x300000 + 4 * i), pat(i));
        for (i = 0; i < 64; i++) is(*(volatile uint16_t *)(0x40300400 + 2 * i), pat(i) & 0xffff), is(*(volatile uint8_t *)(0x40300500 + i), pat(i) & 0xff);
        group_of(3 + on * 16);                          // DMEM
        for (i = 0; i < 16; i++) W(0x400 + 4 * i) = 0x01020304 * (i + 1 + on);
        for (i = 0; i < 16; i++) is(W(0x400 + 4 * i), 0x01020304 * (i + 1 + on));
        group_of(4 + on * 16);                          // the RSP's DMA into DMEM and out of it
        dma(0x600, 0x300000, 0); for (i = 0; i < 128; i++) is(W(0x600 + 4 * i), be(pat(i)));
        dma(0x600, 0x301000 + 0x200 * on, 1); for (i = 0; i < 128; i++) is(M(0x301000 + 0x200 * on + 4 * i), pat(i));
        for (i = 1; i < 4; i++) is(changed(0x301000 + 0x200 * on, i), be(i));
        group_of(5 + on * 16);                          // the RSP's semaphore and signals
        W(0x201c) = 0; is(W(0x201c), 0); is(W(0x201c), 1); W(0x201c) = 0; is(W(0x201c), 0); W(0x201c) = 0;
        group_of(6 + on * 16);                          // the RDP: a rectangle of 32 by 8 pixels
        static const uint32_t list[12] = {0xff10001f, 0x00310000, 0xef300000, 0, 0xed000000, 0x00080020, 0xf7000000, 0xf8010843, 0xf607c01c, 0, 0xe9000000, 0};
        for (i = 0; i < 12; i++) M(0x302000 + 4 * i) = be(list[i] + (i == 1 ? on * 0x1000 : 0));
        for (i = 0; i < 144; i++) M(0x310000 + on * 0x1000 + 4 * i) = 0;
        flush(); t = now();
        W(0x300c) = 1; W(0x3000) = 0x302000; W(0x3004) = 0x302030; until(0x3008, 0xffffff, 0x302030); until(0x300c, 0x100, 0);
        // the last pixels are on their way when the RDP is done: looked for until they are there
        do { flush(); } while (M(0x3101fc + on * 0x1000) != be(0xf8010843) && now() - t < 75000000);
        r[DRAW] = now() - t;
        for (i = 0; i < 128; i++) is(M(0x310000 + on * 0x1000 + 4 * i), be(0xf8010843));
        is(M(0x310200 + on * 0x1000), 0);
    }
    group_of(40);                                       // times, in the AE350's cycles
    t = now(); for (i = 0; i < 64; i++) (void)W(0x2010); r[WINDOW] = (now() - t) >> 6;
    flush(); t = now(); for (i = 0; i < 256; i++) (void)M(0x200000 + 1056 * i); r[MISS] = (now() - t) >> 8;
    t = now(); for (i = 0; i < 256; i++) (void)M(0x200000 + 1056 * (i & 3)); r[HIT] = now() - t;
    t = now(); for (i = 0; i < 4096; i++) M(0x330000 + 4 * i) = i; flush(); r[OUT] = now() - t;
    t = now(); flush(); r[FLUSH] = now() - t;
    r[SPIN] = sim ? 200000 : 75000000;                  // the CPU's Count runs beside this
    M(0x320040) = be(1); flush(); t = now(); while (now() - t < r[SPIN]) ; M(0x320040) = be(2); flush(); r[SPIN] = now() - t;
    t = now(); while (now() - t < 100000) ;             // the CPU looks every few microseconds
    r[CACHE] = CSRR("0x7ca"); r[HART] = CSRR("marchid");
    W(0x2010) = 0x1000;                                 // signal 1
    end();
}

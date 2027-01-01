// SPDX-License-Identifier: GPL-2.0-or-later
// threads.h on a made-up memory: a kernel's list of threads among noise, threads left over from before, and lists that are none.
// With files, it prints the threads in those: 8 MB of RDRAM each, words with the low byte first
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "threads.h"
static uint32_t ram[THREADS_END / 4], page[56]; static int bad, tests;
static void is(const char* what, uint32_t got, uint32_t want) { tests++; if (got != want) { bad++; printf("FAIL  %s: %08x, not %08x\n", what, got, want); } }
static uint32_t rnd(void) { static uint32_t x = 2463534242u; x ^= x << 13; x ^= x >> 17; return x ^= x << 5; }
static void thread(uint32_t a, uint32_t next, int id, int pri, int state, int flags, uint32_t queue, uint32_t pc) {
    uint32_t* t = ram + a / 4; memset(t, 0, 0x1b0); t[1] = pri; t[2] = queue | 0x80000000; t[3] = next | 0x80000000; t[4] = state << 16 | flags; t[5] = id;
    t[0xf4 / 4] = 0x80300000 + id; t[0x104 / 4] = 0x80000100 + id; t[0x11c / 4] = pc; t[0x120 / 4] = 0x1000002c; t[0x124 / 4] = 0xdead0000 + id;
}
static void queue(uint32_t a, int have, int room) { uint32_t* q = ram + a / 4; q[0] = q[1] = 0x80001000; q[2] = have; q[3] = 0; q[4] = room; q[5] = 0x80002000; }
int main(int argc, char** argv) {
    for (int i = 1; i < argc; i++) {
        FILE* f = fopen(argv[i], "rb"); if (!f || fread(ram, 1, THREADS_END, f) != THREADS_END) return 2; fclose(f); threads(ram, page, 0);
        printf("%s\n", argv[i]); for (int k = 0; k < 56 && page[k & ~3]; k += 4) printf("  %08x %08x %08x %08x\n", page[k], page[k + 1], page[k + 2], page[k + 3]);
    }
    if (argc > 1) return 0;
    for (uint32_t i = 0; i < THREADS_END / 4; i++) ram[i] = rnd() & 3 ? rnd() : 0;
    threads(ram, page, 0x123); is("noise has no threads", page[0], 0x7ead0000); is("the word given", page[1], 0x123);
    memset(ram + 0x1000 / 4, 0, 32); ram[0x1004 / 4] = ~0u;                  // the list's end
    thread(0x40000, 0x52340, 4, 20, 8, 0, 0x60000, 0x80000400); queue(0x60000, 0, 8);
    thread(0x52340, 0x30008, 5, 30, 8, 0, 0x60024, 0x7f000404); queue(0x60020, 2, 2);        // waits to send: in the second list
    thread(0x30008, 0x70000, 6, 100, 1, 2, 0x1000, 0x80000408);                                // has made a fault
    thread(0x70000, 0x01000, 1, 0, 4, 0, 0x1000, 0x8000040c);
    thread(0x80000, 0x81000, 9, 9, 8, 0, 0x60000, 0x80000500); thread(0x81000, 0x01000, 9, 9, 8, 0, 0x60000, 0x80000500);      // shorter
    for (int i = 0; i < 6; i++) thread(0x90000 + i * 0x200, i < 5 ? 0x90200 + i * 0x200 : 0x2000, 7, 7, 8, 0, 0x60000, 0x80000600);      // longer, without that end
    ram[0x2004 / 4] = 5;
    for (int i = 0; i < 6; i++) thread(0xa0000 + i * 0x200, 0xa0000 + (i + 1) % 6 * 0x200, 7, 7, 8, 0, 0x60000, 0x80000700);               // a ring
    threads(ram, page, 0); is("how many", page[0], 0x7ead0004);
    static const uint32_t want[] = { 0x04140800, 0x80000400, 0x80060000, 0x00000008, 0x051e0800, 0x7f000404, 0x80060024, 0x00020002, 0x06640102, 0x80000408, 0x80001000, 0,
        0xffff002c, 0xdead0006, 0x80000106, 0x80300006, 0x01000400, 0x8000040c, 0x80001000, 0, 0 };
    for (int i = 0; i < 21; i++) is("the page", page[4 + i], want[i]);
    for (int i = 0; i < 20; i++) thread(0x100000 + i * 0x200, i < 19 ? 0x100200 + i * 0x200 : 0x1000, i, i, 8, 1, 0x7ffff8, 0x80000800);
    uint32_t guard[58]; guard[56] = guard[57] = 0x55; threads(ram, guard, 0); is("more than fit", guard[0], 0x7ead0014); is("nothing behind the page", guard[56], 0x55);
    printf("%s  %d of %d\n", bad ? "FAIL" : "PASS", tests - bad, tests); return bad != 0;
}

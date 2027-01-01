// SPDX-License-Identifier: GPL-2.0-or-later
// aside.h and ram.h's reads on the PC, beside a plain memory: random writes and reads of a task, with another that writes the bytes that the task
// does not. A cache is played by its worst case: each line that was written by the cache goes back whole at the end, as it then is.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
enum { SIZE = 1 << 16 };
static uint8_t cache[SIZE], mem[SIZE], plain[SIZE], own[SIZE], other[SIZE]; static int puts_, flushed; static long wrong;
static void put(uint8_t* to, const uint8_t* s, uint32_t n) {
    uint32_t a = to - cache; if (!flushed || a % n || (n != 1 && n != 2 && n != 4 && n != 16)) wrong++; for (uint32_t i = 0; i < n; i++) { if (own[a + i] != 1) wrong++; mem[a + i] = cache[a + i] = s[i]; } puts_++;      // the cache is empty then: what is read next comes from the memory
}
#define ASIDE_RAM cache
static void flush(void) {                             // a line that is not as in the memory goes back whole, so all of it has to be the task's
    for (uint32_t l = 0; l < SIZE; l += 32) if (memcmp(cache + l, mem + l, 32)) { for (int i = 0; i < 32; i++) if (!own[l + i]) { wrong++; break; } memcpy(mem + l, cache + l, 32); } flushed = 1;
}
#define ASIDE_FLUSH() flush()
#define ASIDE_PUT(to, from, n) put(to, from, n)
#include "aside.h"
static uint32_t rnd(void) { static uint32_t x = 2463534242u; x ^= x << 13; x ^= x >> 17; return x ^= x << 5; }
int main(void) {
    long reads = 0, lines = 0;
    for (int task = 0; task < 3000; task++) {
        memset(own, 0, sizeof own); flushed = 0; uint32_t few = task % 7 ? 2048 : SIZE - 256;      // now and then more lines than there are places for
        for (int i = 0; i < SIZE; i++) cache[i] = plain[i] = mem[i];
        for (int op = 0; op < (task % 7 ? 300 : 1500); op++) {
            uint32_t a = rnd() % few, n = 1 + rnd() % (rnd() & 1 ? 16 : 100); uint8_t b[100];
            if (rnd() & 1) { for (uint32_t i = 0; i < n; i++) { b[i] = rnd(); plain[a + i] = b[i]; own[a + i] = 1; } aside_save(a, b, n); flushed = 0; }
            else for (uint32_t i = 0; i < n; i++) { uint32_t p = a + i; uint8_t v = cache[p]; if (ram_kept[p >> 10 & 31] >> (p >> 5 & 31) & 1) ram_load(p, &v, 1); reads++; if (v != plain[p]) wrong++; }
        }
        for (int i = 0; i < SIZE; i++) if (!own[i]) mem[i] = plain[i] = rnd(), other[i] = 1; else other[i] = 0;        // the other's bytes meanwhile
        for (uint32_t l = 0; l < SIZE; l += 32) { int dirty = 0; for (int i = 0; i < 32; i++) dirty |= own[l + i] && cache[l + i] != mem[l + i]; if (!dirty) memcpy(cache + l, mem + l, 32); else for (int i = 0; i < 32; i++) if (other[l + i]) { wrong++; break; } }
        lines += aside_n; flush(); aside_end(); for (int i = 0; i < 32; i++) if (ram_kept[i]) wrong++;
        if (memcmp(mem, plain, SIZE)) wrong++;
    }
    printf("%s  3000 tasks, %ld bytes read, %ld lines kept, %d put, at most %u at once: %ld wrong\n", wrong ? "FAIL" : "PASS", reads, lines, puts_, aside_most, wrong); return wrong != 0;
}

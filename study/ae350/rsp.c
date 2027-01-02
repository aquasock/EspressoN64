// SPDX-License-Identifier: GPL-2.0-or-later
// The RSP's work on the AE350. When the N64 starts its RSP this reads the task from DMEM and does it itself: graphics with
// study/rsp/geo.c, sound and the rest with mupen64plus-rsp-hle as study/rsp/port.py changes it. The task's end is what a game's own
// program does, signal 2 and BREAK. rsp.S starts it, rsp.sh builds it, ae350_rsp.v says where everything is.
//
// The RDP's list goes where the game's program would put it, into the task's own buffer, and to the RDP a piece at a time while
// the rest is made. The N64's CPU works on meanwhile. So no cache line that holds anything of its own may ever be written back:
// the list's buffer is used from its first whole line to its last, and what the sound code writes into a part of a line goes past the cache, at the task's end (aside.h).
// A graphics task that is asked to yield, by signal 0, does so within 32 commands: signals 1 and 2 and BREAK. It has a stack of its
// own, which waits with all it knows until the N64 starts it again with the flag for that. What is in the RDP's list by then is
// given to the RDP before, so that it works on under the sound.
#include <stdint.h>
#include <string.h>
#include "a25.h"
#include "geo.h"
#include "hle_external.h"
#include "hle_internal.h"
#include "hle.h"
#include "memory.h"
#include "hexpage.h"
#define THR_WORD(v) __builtin_bswap32(v)                // the RDRAM has the high byte first
#include "threads.h"
typedef volatile uint32_t v32;
#define W(a) (*(v32*)(0xe8000000u + (a)))
#define CSRR(n) ({ uint32_t v_; __asm__ volatile("csrr %0, " n : "=r"(v_)); v_; })
#define FENCE __asm__ volatile("fence" ::: "memory")
#define RAM ((uint8_t*)0x40000000)
#ifndef BY_LINE
#define BY_LINE 0                                       // 1: the cache's commands for one line, where probe() finds them right
#endif
#ifndef WHOLE
#define WHOLE 0                                         // 1: the sound code's writes as they were until log 48, whole lines given back: for share_test.sh
#endif
#ifndef CHECK
#define CHECK 0                                         // each list made twice and compared with what the memory has, and more; it stops at the first fault
#endif
#ifndef WATCH
#define WATCH !CHECK
#endif
#ifndef PLANT
#define PLANT 0                                         // 1: a fault of each kind, to see them counted; with WATCH in a variable, and with 2 in the program
#endif
#ifndef PLANT_AT
#define PLANT_AT 2                                      // after how many graphics tasks
#endif
#ifndef VARS_AFTER
#define VARS_AFTER 1                                    // after how many graphics tasks the variables are compared too
#endif
#ifndef TELL
#define TELL 1                                          // what was mended is shown in the picture
#endif
#ifndef STILL
#define STILL 100                                       // the graphics tasks after which three seconds without a job are a stop: a game may load for longer before. 0: from the beginning, to see why a game does not start
#endif
#ifndef TRY
#define TRY 0                                           // N: the stall's screen after the Nth graphics task, to try it
#endif
enum { INVAL, WB, WBINVAL };
volatile uint32_t trapped, trap_pc, trap_why, trap_ra, trap_val; static int sim, by_line; static uint32_t line[24] __attribute__((aligned(32)));
static struct hle_t H; static uint32_t dmem[1024], imem[1024]; static unsigned reg, status;
struct seen { uint32_t tasks[8], cycles[8], words, wraps, unknown, trouble, yields; } seen;

// for the simulator only
static void put(char c) { if (sim) __asm__ volatile("csrw 0x8c0, %0" :: "r"(c)); }
static void say(const char* s) { while (*s) put(*s++); }
static void num(uint32_t v) { char b[10]; int n = 0; do b[n++] = '0' + v % 10; while (v /= 10); while (n) put(b[--n]); put(' '); }
static void hex(uint32_t v) { for (int i = 28; i >= 0; i -= 4) put("0123456789abcdef"[v >> i & 15]); put(' '); }

#ifndef QUIET
#define QUIET 0
#endif
static inline void cctl(const void* a, int what) { __asm__ volatile("csrw 0x7cb, %0\n csrw 0x7cc, %1" :: "r"(a), "r"(what) : "memory"); }
static void flush(void) { FENCE; __asm__ volatile("csrw 0x7cc, %0" :: "r"(6) : "memory"); FENCE; }
static inline void one(const void* a, int what) { if (by_line) cctl(a, what); else flush(); }
// what was written is in the memory when this is over: a read waits behind it, past the bridge's own lines and the cache
static void settle(void) { FENCE; W(0x8000) = 0; one(&line[16], WBINVAL); FENCE; (void)*(v32*)&line[16]; FENCE; }

// past the cache. No other access to memory between the two CSRs: what the cache holds is not seen there
#define PAST(op, a, v) __asm__ volatile("fence\n csrc 0x7ca, %2\n " op " %1, 0(%0)\n fence\n csrs 0x7ca, %2" :: "r"(a), "r"(v), "r"(2) : "memory")
static inline void past4(void* a, uint32_t p, uint32_t q, uint32_t r, uint32_t s) {
    __asm__ volatile("fence\n csrc 0x7ca, %5\n sw %1, 0(%0)\n sw %2, 4(%0)\n sw %3, 8(%0)\n sw %4, 12(%0)\n fence\n csrs 0x7ca, %5" :: "r"(a), "r"(p), "r"(q), "r"(r), "r"(s), "r"(2) : "memory");
}
static void past(uint8_t* d, const uint8_t* s, uint32_t n) {
    uint32_t v[4]; memcpy(v, s, n);
    if (n == 16) past4(d, v[0], v[1], v[2], v[3]); else if (n == 4) PAST("sw", d, v[0]); else if (n == 2) PAST("sh", d, v[0]); else PAST("sb", d, v[0]);
}
#define ASIDE_RAM RAM
#define ASIDE_TABLE 0x5f200000u                         // not among the variables, which are compared after each job
#define ASIDE_FLUSH() flush()
#define ASIDE_PUT(to, from, n) past(to, from, n)
#include "aside.h"
void ram_save(uint32_t a, const void* from, unsigned n) {
    if (a >= 0x800000 || n > 0x800000 - a) { seen.trouble++; return; }
    if (WHOLE) memcpy(RAM + a, from, n); else aside_save(a, from, n);
}
static inline uint32_t peek(const volatile void* p) {  // what the memory has, whatever the cache holds
    uint32_t v; __asm__ volatile("fence\n csrc 0x7ca, %2\n lw %0, 0(%1)\n fence\n csrs 0x7ca, %2" : "=&r"(v) : "r"(p), "r"(2) : "memory"); return v;
}
// whether the core knows the commands for one line, what is written past the cache is seen after them, and another line that
// waits in the cache comes through it all. A bit for each that fails
static uint32_t probe(void) {
    v32 *p = line, *q = line + 8; uint32_t bad = 0; *p = 1; *q = 1; flush(); *q = 7;
    *p = 2; cctl((void*)p, WBINVAL); bad |= peek(p) != 2;
    PAST("sw", p, 3); bad |= (*p != 3) << 1; cctl((void*)p, INVAL); PAST("sw", p, 4); bad |= (*p != 4) << 2;
    *p = 5; bad |= (peek(p) == 5) << 3;                 // it writes back late, or this proves nothing
    cctl((void*)p, WB); bad |= (peek(p) != 5) << 4; bad |= (*p != 5) << 5;
    bad |= (peek(q) != 1) << 6; bad |= (*q != 7) << 7; flush(); bad |= (peek(q) != 7) << 8;
    return bad | trapped << 31;
}

// the list
#define PIECE (BY_LINE ? 512 : 2048)                                       // words
#define ROOM 1536                                       // the most that one command of the game makes, and more
#define LITTLE 480                                      // for a small buffer: four triangles, each cut by all the planes, make 448. Perfect Dark's first tasks have 512 words
static int32_t room = ROOM;
static uint32_t *lo, *hi, *sent; static int going;
// Some programs ("xbus" in their names) send the RDP's list through DMEM, and their tasks have no buffer. geo.c then makes it here, and
// it goes to DMEM in two halves, of which the RDP reads one while the other is written. What is behind them is the task's own.
#define MINE ((uint32_t*)0x5c300000)
#define MINE_WORDS 0x4000
#define HALF 0x7c0u
static int xbus;                                        // what the RDP is given goes through DMEM
// The program watches itself. At the first fault it stops for good, with all there is to know in hexadecimal on the game's own
// pictures. why: 1 the RDP does not read on, 2 the game starts nothing, 3 TRY, 4 a task takes too long (trap_pc: where it was),
// 5 a trap, 6 the RDP is not where the list ends, 7 DMEM read twice differs, 8 a list is not the same made twice, 9 the program changed
// 10 the time for counting is over, 11 the program or its variables are not what they were, also when read again (WATCH), 12 a graphics program that is not known,
// 13 a graphics task with no room for the RDP's list (st 33 and 34: its end and start). 2 with WATCH: three seconds without a job after 100 pictures,
// in a game that gives the RSP its sound: StarCraft 64 does not, and has nothing for it to do while its picture stands still.
// 14 with QUIET: that many seconds with sound but without graphics, after 100 pictures: the game waits for something.
// With CHECK, what idle() and the lists made twice have counted, in st:
//  0 MB read from the DDR3, 1 words wrong, of these 2 right when read again from the cache, 3 right when fetched again, 4 wrong still
//  5 thousands of rounds of a sum in registers, 6 wrong; 7 thousands of loads from the first cache, 8 wrong; 9 lists wrong
// 10 the first five words wrong: {address, read, right, 1 to 3 as above}; 30 the first list wrong: {job, words, first word, there, made again, a third time}
static uint32_t st[36];
extern uint32_t _start[], __data_start[], __bss_start[];
static uint32_t probed, turns, sum0, bad[8];
static uint32_t sum(void) { uint32_t s = 0; for (uint32_t* p = _start; p < __data_start; p++) s = (s << 1 | s >> 31) + *p; return s; }
#define TIME(i) (((v32*)0xe6000000)[i])
static void alarm(uint32_t ms) { TIME(3) = ~0u; uint32_t h = TIME(1), l = TIME(0), t = l + ms * 75000; if (TIME(1) != h) { h = TIME(1); t = ms * 75000; l = 0; } TIME(2) = t; TIME(3) = ms ? h + (t < l) : ~0u; }
static void paint(const uint32_t* w) { for (int b = 0; b < 4; b++) if (geo_image[b] && geo_image[b] < 0x7d0000) hexpage((uint16_t*)(RAM + geo_image[b]), 320, w); flush(); settle(); }
// WATCH: after each job a quarter of the program is compared with a copy of it, and before the next this file's variables with
// what they were after the last. At the first word that is not right it stops (11) with st: 0 words wrong, 1 jobs done, 2 the last
// job's kind, 3 seconds, then three times {address, read, its copy, read again, cycles, the copy again, cycles, read from the DDR3}.
// "Again" is past the cache but not past the bridge, which keeps the last lines: if it took few cycles the bridge still had the
// line, and right then means that the line came right from the DDR3 and went wrong behind the bridge's store; wrong then and right
// from the DDR3 means that it came wrong into the store. 28 and 29: cycles of such a read when the bridge has the line, and when
// not; 30 good words read so to see whether it does have them, 31 of these with few cycles for both.
#define COPY ((uint32_t*)0x5f000000)
#define VARS ((uint32_t*)0x5f100000)
static int kept, last_kind;
static void differs(uint32_t* p, uint32_t x, uint32_t y, uint32_t v, uint32_t t, uint32_t u, uint32_t w) {
    flush(); W(0x8000) = 0; FENCE; uint32_t n = st[0]++; if (n < 3) { uint32_t* e = st + 4 + 8 * n; e[0] = (uint32_t)p; e[1] = x; e[2] = y; e[3] = v; e[4] = t; e[5] = u; e[6] = w; e[7] = *(v32*)p; }
}
// two words past the cache, and the cycles of each. All in registers: a line fetched for anything else would push one out of the bridge
#define TWICE(p, q, v, t, u, w) do { uint32_t c0_, c1_, c2_; __asm__ volatile("fence\n csrc 0x7ca, %7\n csrr %2, mcycle\n lw %0, 0(%5)\n fence\n csrr %3, mcycle\n lw %1, 0(%6)\n fence\n csrr %4, mcycle\n csrs 0x7ca, %7" \
    : "=&r"(v), "=&r"(u), "=&r"(c0_), "=&r"(c1_), "=&r"(c2_) : "r"(p), "r"(q), "r"(2) : "memory"); t = c1_ - c0_; w = c2_ - c1_; } while (0)
static void __attribute__((noinline)) far(void) {       // how long it takes when the bridge has no such line
    uint32_t v, t, u, w; for (int i = 0; i < 2; i++) { flush(); W(0x8000) = 0; FENCE; TWICE(COPY, COPY + 256, v, t, u, w); } st[29] = t < w ? t : w;
}
static void __attribute__((noinline)) same(uint32_t* a, uint32_t* b, uint32_t n) {
    uint32_t s = 0, few = st[29] / 2;                   // at the first word only to have the code in its cache
    for (uint32_t i = 0; ; i++) {
        uint32_t x, y, v, t, u, w;
        for (; ; i++) { if (i >= n) return; x = a[i]; y = b[i]; if (__builtin_expect(x != y || i == s, 0)) break; }
        TWICE(a + i, b + i, v, t, u, w);
        if (i == s) { if (s) { st[28] = t > w ? t : w; st[30]++; st[31] += t < few && w < few; s = ~0u; } else s = 514; }
        if (x != y) differs(a + i, x, y, v, t, u, w);
    }
}
static void program(int part, int parts) { uint32_t n = __data_start - _start, i = n * part / parts & ~7u, e = part + 1 == parts ? n : n * (part + 1) / parts & ~7u; same(_start + i, COPY + i, e - i); }
static uint32_t* const vars_end = imem;
static void keep(void) { memcpy(VARS, __bss_start, (vars_end - __bss_start) * 4); flush(); }     // so that what is compared comes from the memory
// the copy must be right from the start: it is compared as well, and made again if it is not
static void copied(void) { for (int i = 0; i < 4; i++) { st[0] = 0; memcpy(COPY, _start, (__data_start - _start) * 4); far(); program(0, 1); if (!st[0]) return; flush(); W(0x8000) = 0; FENCE; } }
static uint32_t since;
static void stall(uint32_t why);
static void watched(void) { if (!st[0]) return; st[1] = turns; st[2] = last_kind; st[3] = sim ? 0 : (TIME(0) - since) / 68181818; stall(11); }
static void unkept_(void) { uint32_t n = st - __bss_start; same(__bss_start, VARS, n); same(st + 36, VARS + n + 36, vars_end - st - 36); }
// Now and then a byte comes wrong from the DDR3 that is right in it (FPG-019). So at a difference all that is stored on the way is given up,
// the code's cache too, and the same is compared once more: if it is right now the game goes on, and the corner of its pictures shows
// fe and how many there were. If not, the memory itself is wrong, and it stops.
static uint32_t mended;
static int again(void) {
    if (!st[0]) return 0;
    st[0] = 0; flush(); W(0x8000) = 0; FENCE; __asm__ volatile("fence.i"); return 1;
}
static void is_mended(void) { watched(); mended++; if (TELL) geo_tell(0xfe00 | (mended & 0xff)); say("mended "); num(mended); hex(st[4]); hex(st[5]); hex(st[6]); say("\n"); }
static void unkept(void) { unkept_(); if (again()) { unkept_(); is_mended(); } }
static void unharmed(int part) { program(part, 4); if (again()) { program(part, 4); is_mended(); } }
// before the first picture no list has named one: take what the game's lists in the memory name, 16 bits a point and 320 wide
static void images(void) {
    int n = 0; flush(); W(0x8000) = 0; FENCE; const uint32_t* r = (uint32_t*)RAM;
    for (uint32_t i = 0; i < 0x1ffffe && n < 4; i++) if (r[i] == THR_WORD(0xff10013f)) { uint32_t a = THR_WORD(r[i + 1]), p = a & 0x7fffff, k = 0; if (a >> 24 & 0x5f || p < 0x400 || p & 63 || p >= 0x7d0000) continue; while (k < n && geo_image[k] != p) k++; if (k == n) geo_image[n++] = p; }
}
static void stall(uint32_t why) {
    static uint32_t w[60]; __asm__ volatile("csrci mstatus, 8"); if (!sim) alarm(0);
    for (int i = 0; i < 60; i++) w[i] = 0xeeeeeeee;
    if (WATCH && !sim && why != 11) { st[1] = turns; st[2] = last_kind; st[3] = (TIME(0) - since) / 68181818; program(0, 1); }
    w[0] = why; w[1] = probed; w[2] = trap_pc; w[3] = trap_why; w[4] = trap_ra; w[5] = trap_val; w[6] = sum0; w[7] = sum(); w[8] = seen.tasks[1]; w[9] = seen.tasks[2]; w[10] = turns; w[11] = seen.words;
    w[12] = (uint32_t)lo; w[13] = (uint32_t)hi; w[14] = (uint32_t)sent; w[15] = seen.wraps; w[16] = seen.unknown; w[17] = seen.trouble; w[18] = seen.cycles[1] / 750; w[19] = seen.cycles[2] / 750;
    for (int i = 0; i < 36; i++) w[20 + i] = st[i];
    if (!CHECK) w[20 + 35] = geo_missed[0];              // the first command passed over
    if (WATCH) w[20 + 32] = mended;
    if (why == 6 || why == 7) for (int i = 0; i < 8; i++) w[48 + i] = bad[i];
    paint(w);                                           // first without the console's registers: the way there may be what is stuck
    w[14] = W(0x3004); w[15] = W(0x3008); w[16] = W(0x300c); w[17] = W(0x2010);
    if (sim) { say("stall "); for (int i = 0; i < 56; i++) hex(w[i]); say("\n"); }
    static uint32_t page[56]; static const uint32_t none[4]; if (!memcmp(geo_image, none, 16)) images();
    for (uint32_t i = 0; ; i++) {                       // four seconds of each page; the threads are looked for anew each time, as the game may go on
        if (i % 8 == 4 || sim) { flush(); W(0x8000) = 0; FENCE; threads((uint32_t*)RAM, page, seen.unknown << 16 | (seen.yields & 0xffff)); if (sim) { say("threads "); for (int k = 0; k < 56; k++) hex(page[k]); say("\n"); for (;;) ; } }
        paint(i % 8 < 4 ? w : page); for (uint32_t t = CSRR("mcycle"); CSRR("mcycle") - t < 750000000; ) ;
    }
}
void caught(void) { stall(trap_why >> 31 ? 4 : 5); }    // from rsp.S
// graphics on its own stack: gfx_go() is over when the list is made, or, with held set, when the N64 has asked for the RSP
void stack_swap(uint32_t* from, uint32_t to);           // rsp.S
#define GFX_STACK 0x5c280000u
#define YIELD 0x80                                      // signal 0 in the RSP's status
static uint32_t main_sp, gfx_sp; static int held, gfx_over;
static void give(uint32_t* o);
static void gfx_list(void);
static void gfx_first(void) { gfx_list(); gfx_over = 1; stack_swap(&gfx_sp, main_sp); }
static void gfx_go(void) { stack_swap(&main_sp, gfx_sp); held = !gfx_over; }
static void gfx_yield(void) { if (!CHECK && W(0x2010) & YIELD) { flush(); stack_swap(&gfx_sp, main_sp); } }
static void gfx_poll(uint32_t* o) { if (!CHECK && W(0x2010) & YIELD) { give(o); gfx_yield(); } }
void HleProcessDlistList(void* u) {
    uint32_t* s = (uint32_t*)GFX_STACK - 16; for (int i = 0; i < 16; i++) s[i] = 0; s[0] = (uint32_t)gfx_first;    // as stack_swap leaves it
    gfx_sp = (uint32_t)s; gfx_over = 0; gfx_go();
}
static void rdp_reads(void) {                           // until it has read all it was given
    uint32_t t = CSRR("mcycle"); while (W(0x300c) & 0x700) { if (CSRR("mcycle") - t > 375000000) stall(1); if (W(0x2010) & YIELD) { gfx_yield(); t = CSRR("mcycle"); } }
    if (CHECK && !xbus && going && (W(0x3008) != W(0x3004) || W(0x3004) != ((uint32_t)sent & 0xffffff))) stall(6);
}
static uint32_t half;
static void half_free(void) { uint32_t t = CSRR("mcycle"); while (W(0x300c) & 0x600) { if (CSRR("mcycle") - t > 375000000) stall(1); if (W(0x2010) & YIELD) { gfx_yield(); t = CSRR("mcycle"); } } }
static void give_xbus(uint32_t* o) {
    while (sent != o) {
        // one piece may wait behind the one that is read: when none waits, the half that is not read is free
        half_free(); uint32_t n = o - sent; if (n > HALF / 4) n = HALF / 4;
        half ^= HALF; for (uint32_t i = 0; i < n; i++) W(half + 4 * i) = THR_WORD(sent[i]);
        W(0x3000) = half; W(0x3004) = half + 4 * n; going = 1; seen.words += n; sent += n;
    }
}
static void written(uint32_t* o) { if (by_line) for (uint8_t* p = (uint8_t*)((uintptr_t)sent & ~31u); p < (uint8_t*)o; p += 32) cctl(p, WB); else flush(); settle(); }
// The RDP's report that the picture is done must come after this program's own. On an N64 it does, and schedulers rely on it. Nintendo's ends
// a task without a buffer only when the RDP reports: if the RSP is not over by then, or has only yielded, nobody ends it, and the game waits
// for good while its sound goes on (Jet Force Gemini, after some 8,000 pictures). Conker's, whose tasks have a buffer, does not look at the
// RDP's report again if the sound had just asked for the RSP when the task ended. So the full sync at the end of every list is kept back,
// made ready, and the RDP is told of it only after BREAK.
static uint32_t late[2];                                // where it is; the second is 0: there is none
static void give(uint32_t* o) {
    if (o - sent >= 2 && THR_WORD(o[-2]) >> 24 == 0xe9) o -= 2;
    if (o == sent) return;
    if (xbus) { give_xbus(o); return; }
    written(o);
    if (!going) W(0x3000) = (uint32_t)((uint8_t*)sent - RAM);
    W(0x3004) = (uint32_t)((uint8_t*)o - RAM); going = 1; seen.words += o - sent; sent = o;
}
static void keep_late(uint32_t* o) {
    if (o == sent) return;
    if (xbus) { half_free(); half ^= HALF; for (int i = 0; i < o - sent; i++) W(half + 4 * i) = THR_WORD(sent[i]); late[0] = half; } else { written(o); late[0] = (uint32_t)((uint8_t*)sent - RAM); }
    late[1] = late[0] + 4 * (o - sent); seen.words += o - sent; sent = o;
}
static void give_late(void) { if (!late[1]) return; if (xbus || !going) W(0x3000) = late[0]; W(0x3004) = late[1]; going = 1; late[1] = 0; }
// back to the front, with what was kept back
static uint32_t* front(uint32_t* o) { uint32_t n = o - sent; for (uint32_t i = 0; i < n; i++) lo[i] = sent[i]; sent = lo; seen.wraps++; return lo + n; }
// where the next piece ends: never where a command could reach past the game's buffer
static uint32_t* mark(uint32_t* o) { return hi - o > PIECE + room ? o + PIECE : hi - room; }
static uint32_t* send(uint32_t* o) {
    give(o);
    if (xbus) o = front(o); else if (hi - o <= room) { rdp_reads(); o = front(o); going = 0; }
    geo_mark = mark(o); return o;
}
// which of the graphics programs: its data has its name in it, and NoN there if it draws what is nearer than the near plane
static uint32_t crc(uint32_t text) {                    // of its first 4 KB, each word's low byte first, as GLideN64 has them in its list
    uint32_t c = ~0u; for (int i = 0; i < 4096; i++) { c ^= RAM[((text + i) ^ 3) & 0x7fffff]; for (int k = 0; k < 8; k++) c = c >> 1 ^ (0xedb88320 & -(c & 1)); } return ~c;
}
static uint32_t word(uint32_t a) { uint32_t v = 0; for (int i = 0; i < 4; i++) v = v << 8 | RAM[(a + i) & 0x7fffff]; return v; }
static int kind_of(uint32_t text, uint32_t data) {
    // those that say RSP SW Version and do not cut at the near plane, which nothing in them tells: GLideN64's list, GBI.cpp; GoldenEye's and Perfect Dark's were tried
    static const uint32_t far[] = { 0x16c3a775, 0x302bca09, 0x54c558ba, 0x77195a68 };      // Aero Fighters, GoldenEye, Pilotwings 64 and Blast Corps, Dark Rift
    geo_near = 1; geo_byw = geo_early = geo_204 = geo_106 = geo_five = geo_points = geo_rare = 0;
    char t[0x800]; for (int i = 0; i < 0x800; i++) t[i] = RAM[(data + i) & 0x7fffff];
    for (int i = 0; i < 0x7c0; i++) {
        if (!memcmp(t + i, "RSP SW Version", 14)) { uint32_t c = crc(text); for (int k = 0; k < 4; k++) if (c == far[k]) geo_near = 0; geo_five = c == 0xd17906e2 || c == 0x94c4c833; return 0; }     // Wave Race 64's, Shadows of the Empire's
        if (!memcmp(t + i, "RSP Gfx", 7)) { for (int k = i + 7; k < i + 24; k++) if (!memcmp(t + k, "S2DEX", 5)) { for (; k < i + 60; k++) { if (!memcmp(t + k, " 2.", 3)) return 4; if (!memcmp(t + k, " 1.0", 4)) { geo_106 = t[k + 4] < '7'; break; } } return 5; } }    // "RSP Gfx ucode" or "RSP Gfx[Safe]"
        if (!memcmp(t + i, "RSP Gfx ucode ", 14)) { for (int k = i + 14; k < i + 40; k++) if (!memcmp(t + k, "NoN", 3)) geo_near = 0;
            geo_byw = !memcmp(t + i + 14, "F3DZEX", 6);
            // two with the name of an ordinary one: Acclaim's looks at the mode 80 behind a corner's light, Conker's has a command for four triangles
            if (word(text + 0x5bc) == 0x8c1301ec && word(text + 0x5c0) == 0x32730080) geo_points = 1; else if (word(text + 0x914) == 0x00180e02 && word(text + 0x918) == 0x3021003e) geo_points = memcmp(t + i + 14, "F3DEXBG", 7) ? 3 : 2;
            for (int k = i + 14; k < i + 60; k++) { if (!memcmp(t + k, " 2.", 3)) { geo_204 = t[k + 3] == '0' && t[k + 4] <= '4'; return 2; } if (!memcmp(t + k, " 0.9", 4)) geo_early = 1; } return 1; }
    }
    uint32_t c = crc(text); if (c == 0x1c4f7869) { geo_near = 0; return 3; }        // Perfect Dark's, which has no name
    geo_rare = c == 0x6e6fc893 || c == 0x8d91244f ? 1 : c == 0xbde9d1fb ? 2 : 0; if (geo_rare) return 0;      // nor have Rare's: Diddy Kong Racing's two, Jet Force Gemini's and Mickey's Speedway USA's
    st[34] = c; return -1;
}
// a task whose buffer is too small for what geo.c may put there is not drawn. The RDP's interrupt is made all the same, for without it
// the game waits for good, and ff 01 is drawn into the corner of the next pictures; with no room even for that it stops (13)
static void skipped(uint32_t at, uint32_t end) {
    seen.unknown++; say("no graphics for this\n"); st[34] = at; st[33] = end;
    if (!at || end > 0x800000 || hi - lo < 8) stall(13);
    geo_skipped(1); rdp_reads(); xbus = 0; W(0x300c) = 1; lo[0] = THR_WORD(0xe9000000); lo[1] = 0; sent = lo; going = 0; keep_late(lo + 2);
}
static void gfx_list(void) {
    static uint32_t data = 1; static int kind, near, byw, early, v204, v106, five, points, rare; uint32_t at = dmem[TASK_OUTPUT_BUFF / 4] & 0x7fffff, end = dmem[TASK_OUTPUT_BUFF_SIZE / 4], d = dmem[TASK_UCODE_DATA / 4] & 0x7fffff, u = dmem[TASK_UCODE / 4] & 0x7fffff;
    if (d != data) { kind = kind_of(u, d); near = geo_near; byw = geo_byw; early = geo_early; v204 = geo_204; v106 = geo_106; five = geo_five; points = geo_points; rare = geo_rare; data = d; say("graphics "); num(kind); hex(at); hex(end); say("\n"); }
    end &= 0xffffff; if (end <= at) end += at;           // where it ends, or how long it is
    // without a buffer: the one for what a program keeps when it yields, which nothing here needs, or else through DMEM
    int none = !at; if (none && dmem[TASK_YIELD_DATA_SIZE / 4] >= 0xc00) { at = dmem[TASK_YIELD_DATA_PTR / 4] & 0x7fffff; end = at + 0xc00; }
    lo = (uint32_t*)(RAM + ((at + 31) & ~31u)); hi = (uint32_t*)(RAM + (end & ~31u)); none &= !at; if (none) { lo = MINE; hi = lo + MINE_WORDS; }
    room = hi - lo < 2 * ROOM ? LITTLE : ROOM;           // Super Smash Bros.' title has 4 KB
    if (kind < 0) stall(12);                            // with its sum, for it would draw nothing at all
    if (!none && (end > 0x800000 || hi - lo < LITTLE + 32)) { skipped(at, end); return; }
    geo_kind = kind; geo_near = near; geo_byw = byw; geo_early = early; geo_204 = v204; geo_106 = v106; geo_five = five; geo_points = points; geo_rare = rare; geo_program = kind_of; rdp_reads(); xbus = none; W(0x300c) = xbus ? 2 : 1; sent = lo; going = 0; geo_mark = mark(lo); geo_send = send; geo_poll = gfx_poll;
    uint32_t wraps = seen.wraps, *first = lo, n = 0; give(lo + (n = geo_list(RAM, dmem[TASK_DATA_PTR / 4], lo, 1 << 24))); keep_late(lo + n);
    static uint32_t told; while (sim && told < 8 && geo_missed[told]) { say("passed over "); hex(geo_missed[told++]); say("\n"); }
    if (!CHECK) return;
    n = sent - lo; rdp_reads(); if (seen.wraps != wraps) return;       // what it began with is written over
    static uint32_t *again = (uint32_t*)0x5d000000, *old = (uint32_t*)0x5d400000; static int last; flush(); W(0x8000) = 0; FENCE;
    geo_mark = (uint32_t*)~(uintptr_t)3; uint32_t m = geo_list(RAM, dmem[TASK_DATA_PTR / 4], again, 1 << 20), k = 0; flush(); W(0x8000) = 0; FENCE;
    for (uint32_t i = 0; i < n; i++) k += first[i] != again[i];
    if ((k || m != n) && !st[9]++) {
        uint32_t i = 0; while (i < n && first[i] == again[i]) i++;
        st[30] = seen.tasks[1]; st[31] = m == n ? k : ~k; st[32] = i; st[33] = first[i]; st[34] = again[i];
        geo_list(RAM, dmem[TASK_DATA_PTR / 4], again, 1 << 20); st[35] = again[i];
    }
    uint32_t* t = old; old = again; again = t; last = n;
}
int HleForwardTask(void* u) { seen.unknown++; say("unknown task "); for (int i = 0; i < 16; i++) hex(dmem[TASK_TYPE / 4 + i]); say("\n"); return 1; }
void HleWarnMessage(void* u, const char* m, ...) { seen.trouble++; say("HLE: "); say(m); say("\n"); }
void HleErrorMessage(void* u, const char* m, ...) { HleWarnMessage(u, m); }
void HleVerboseMessage(void* u, const char* m, ...) {} void HleInfoMessage(void* u, const char* m, ...) {} void HleCheckInterrupts(void* u) {}
void HleProcessAlistList(void* u) {} void HleProcessRdpList(void* u) {} void HleShowCFB(void* u) {}

// while there is nothing to do: does what this core reads and reckons come out right? A few microseconds at a time
#define BLOCK ((v32*)0x5e000000)
enum { WORDS = 1 << 16 };                               // 256 KiB: none of it is in the first cache when its turn comes again
static uint32_t near_[1024] __attribute__((aligned(32)));
static inline uint32_t pattern(uint32_t i) { i *= 0x9e3779b1u; return i ^ i >> 15; }
static uint32_t reckon(void) {                          // in registers alone
    uint32_t a = 1, b = 0x12345678; float f = 1.5f, g = 0.75f;
    __asm__ volatile("" : "+r"(a), "+r"(b), "+f"(f), "+f"(g));
    for (int i = 0; i < 500; i++) { a = a * 0x41c64e6du + b; b ^= a >> 7; b += (uint32_t)(int32_t)(f * 1000.f); f = f * g + 1.25f; if (f > 100.f) f -= 99.f; g = g * 0.5f + (float)(int32_t)(a & 1023) * (1.f / 1024); }
    uint32_t u; memcpy(&u, &f, 4); return a ^ b ^ u;
}
static void idle(int start) {
    static uint32_t at, kb, right, rounds, loads, turn;
    if (start) { for (uint32_t i = 0; i < WORDS; i++) BLOCK[i] = pattern(i); for (int i = 0; i < 1024; i++) near_[i] = pattern(i); flush(); right = reckon(); if (PLANT) { BLOCK[77] ^= 1; right ^= PLANT; } return; }
    if (turn++ & 1) {
        for (uint32_t e = at + 256; at < e; at++) {
            uint32_t v = BLOCK[at], p = pattern(at); if (v == p) continue;
            uint32_t kind = 1, c = BLOCK[at]; if (c != p) { flush(); W(0x8000) = 0; FENCE; kind = BLOCK[at] == p ? 2 : 3; }
            if (st[1] < 5) { uint32_t* q = &st[10 + 4 * st[1]]; q[0] = (uint32_t)&BLOCK[at]; q[1] = v; q[2] = p; q[3] = kind; }
            st[1]++; st[1 + kind]++;
        }
        at &= WORDS - 1; st[0] = ++kb >> 10; return;
    }
    if (reckon() != right) { st[6]++; if (PLANT) right ^= PLANT; } st[5] = (rounds += 500) / 1000;
    volatile uint32_t* n = near_; uint32_t was = 0;     // the first time through may fetch it
    for (int i = 0; i < 1024; i++) was += n[i] != pattern(i);
    if (was) { for (int i = 0; i < 1024; i++) near_[i] = pattern(i); return; }
    for (int k = 0; k < 3; k++) for (int i = 0; i < 1024; i++) st[8] += n[i] != pattern(i);
    st[7] = (loads += 3072) / 1000;
}
// A game for another CIC than the 6102 starts with boot/start.s in the place of its boot code. That starts the RSP once before anything else
// does: here the game's own is put back on the cartridge, from where start.s says that it is (the first lui of an address up there).
#define CART ((uint32_t*)0x51000000)
static void own_boot(void) {
    if (CART[16] != THR_WORD(0x3c08a400) || CART[17] != THR_WORD(0x35091800)) return;
    for (int i = 18; i < 128; i++) { uint32_t w = THR_WORD(CART[i]); if (w >> 16 == 0x3c08 && (w & 0xffff) > 0xb000 && (w & 0xffff) <= 0xb400) { if (PLANT != 4) memcpy(CART + 16, CART + ((w & 0xffff) - 0xb000) * 0x4000, 0xfc0); break; } }
    while (!(W(0x4000) >> 31)) ;
    flush(); settle(); W(0x4000) = 1; say("the game's own boot code is back\n");
}
int rsp(void) {
    sim = CSRR("mimpid") == 0x53494d; __asm__ volatile("csrs 0x7ca, %0\n fence.i\n csrs mstatus, %1" :: "r"(3), "r"(0x6000));
    probed = BY_LINE ? probe() : 0; by_line = BY_LINE && !probed; trapped = 0; say(by_line ? "the RSP's program, cache by the line\n" : "the RSP's program, cache as a whole\n");
    memset(aside_tab, 0, 2 * ASIDE_LINES * sizeof *aside_tab);
    unsigned* r = &reg; hle_init(&H, RAM, (uint8_t*)dmem, (uint8_t*)imem, r, r, r, r, r, &status, r, r, r, r, r, r, r, r, r, r, r, r, 0);
    H.hle_gfx = 1; sum0 = sum(); if (WATCH) copied(); own_boot(); if (CHECK) idle(1); if (!sim) { alarm(0); __asm__ volatile("csrs mie, %0\n csrsi mstatus, 8" :: "r"(128)); }
    for (;;) {
        if (!sim && seen.tasks[1] == 1) since = TIME(0);
        if (!CHECK) {
            for (uint32_t t0 = CSRR("mcycle"); !(W(0x4000) >> 31); ) if (WATCH && (!STILL || !sim && seen.tasks[1] > STILL && seen.tasks[2]) && CSRR("mcycle") - t0 > (sim && turns ? 75000000 : 2250000000u)) stall(2);
            if (WATCH && kept && seen.tasks[1] > VARS_AFTER) unkept();
        }
        if (CHECK && (sim ? seen.tasks[1] == 3 : seen.tasks[1] > 1 && TIME(0) - since > 15u * 68181818)) stall(10);
        if (CHECK) for (uint32_t t0 = CSRR("mcycle"); idle(0), !(W(0x4000) >> 31); ) if (seen.tasks[1] && CSRR("mcycle") - t0 > 750000000) stall(2);
        turns++;                                        // bit 31, whether the RSP runs, is from its own clock: not true for a moment after BREAK as at E800_8000
        uint32_t t = CSRR("mcycle"); flush(); W(0x8000) = 0; FENCE;            // what the N64 has written since is not in here
        if (!sim) alarm(300);
        for (int i = 0x3f0; i < 0x400; i++) dmem[i] = W(4 * i);
        if (CHECK) for (int i = 0x3f0; i < 0x400; i++) if (W(4 * i) != dmem[i]) { bad[0] = i; bad[1] = W(4 * i); stall(7); }
        int task = dmem[TASK_UCODE_BOOT_SIZE / 4] <= 0x1000, k = task ? dmem[TASK_TYPE / 4] & 7 : 0;
        if (!task) for (int i = 0; i < 1024; i++) { imem[i] = W(0x1000 + 4 * i); if (i < 0x3f0) dmem[i] = W(4 * i); }
        status = 0;
        if (k == 1 && dmem[TASK_FLAGS / 4] & 1) { if (held) gfx_go(); status = SP_STATUS_TASKDONE; }     // goes on with what it was at
        else { if (k == 1) held = 0; hle_execute(&H); }
        int yields = k == 1 && held;
        flush(); aside_end(); settle(); t = CSRR("mcycle") - t; seen.tasks[k] += !yields; seen.cycles[k] += t; seen.yields += yields;
        if (CHECK && !(turns & 15) && sum() != sum0) stall(9);
        if (!sim) alarm(0);
        if (trapped) { say("trap "); num(trap_why); hex(trap_pc); say("\n"); trapped = 0; seen.trouble++; }
        if (sim) { say(yields ? "yields " : "task "); num(k); num(t / 750); if (k == 1) num(seen.words); say("\n"); }
        // a yield that was asked for while it was no graphics is taken back: it is over. Wave Race 64 asks when its second sound task comes
        // before the first has ended, and then marks a graphics task as yielded that it has not got yet: a load from address 4
        if (status & SP_STATUS_TASKDONE) W(0x2010) = yields ? 0x5000 : k == 1 ? 0x4000 : 0x4200;
        if (TRY && k == 1 && seen.tasks[1] == TRY) stall(3);
        W(0x4000) = 1; last_kind = k; if (!yields && k == 1) give_late();
        if (QUIET && !sim) { static uint32_t last; if (k == 1) last = TIME(0); else if (seen.tasks[1] > 100 && TIME(0) - last > QUIET * 68181818u) stall(14); }
        if (WATCH) { unharmed(turns & 3); kept = 1; keep(); if (PLANT == 1 && seen.tasks[1] == 2) ((uint8_t*)&sum0)[1] ^= 0x5a; if (PLANT == 2 && seen.tasks[1] == PLANT_AT) _start[3000] ^= 0x5500; }
    }
}

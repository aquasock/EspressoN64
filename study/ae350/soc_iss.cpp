// SPDX-License-Identifier: GPL-3.0-or-later
// An RV32IMF processor, with the A25's SWAP8 and SWAP16, for soc_iss.v, 11 cycles to a clock of the bus and an instruction to a cycle, with two caches of 32 KiB, four
// ways of 32-byte lines, the data's written back late, so that a program that forgets to is found out. One transfer at a time.
// Not the AE350's timing. mimpid is "SIM", for a program that wants to wait less here or to say something: CSR 8C0 is a character for stderr.
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ucontext.h>
#include "svdpi.h"
typedef uint32_t u32; typedef uint64_t u64; typedef int32_t i32;
static ucontext_t bus, cpu; static char stack[1 << 18]; static bool begun;
static struct { int kind; u32 a; bool w; int z; u64 d; bool err; } q;            // what the processor asks of the bus; kind 0: a clock goes by
static float fl(u32 v) { float f; memcpy(&f, &v, 4); return f; }
static u32 un(float f) { u32 v; memcpy(&v, &f, 4); return f != f ? 0x7fc00000 : v; }
static u64 cycles; static u32 f[32], x[32], pc, mc, mtvec, mepc, mcause, mtval, mstatus, mie, mscratch, cca;
// BADBUS=ADDRESS,N: the Nth time a doubleword of the memory is read its second byte comes as that of the doubleword before (FPG-019)
static u64 ask(int kind, u32 a, bool w, int z, u64 d) {
    static u32 bad = 0; static int n = -1; static u64 last; if (n < 0) { n = 0; if (const char* e = getenv("BADBUS")) sscanf(e, "%x,%d", &bad, &n); }
    q = {kind, a, w, z, d, false}; swapcontext(&cpu, &bus);
    if (kind == 2 && !w) { if (n && z == 3 && a == bad && !--n) { q.d = (q.d & ~0xff00ull) | (last & 0xff00); fprintf(stderr, "planted on the bus\n"); } last = q.d; }
    return q.d;
}
struct Line { u32 tag; bool v, dirty; uint8_t b[32]; }; static Line ic[256][4], dc[256][4]; static int rot;
static void die(const char* s, u32 a) { printf("ae350: %s %08x at %08x\n", s, a, pc); fflush(stdout); exit(1); }
static void out(Line& l, int set) { if (l.v && l.dirty) for (int i = 0; i < 4; i++) { u64 d; memcpy(&d, l.b + 8 * i, 8); ask(2, (l.tag << 13 | set << 5) + 8 * i, true, 3, d); } l.dirty = false; }
static uint8_t* line(Line (*c)[4], u32 a, bool w) {
    int s = a >> 5 & 255; u32 t = a >> 13; for (auto& l : c[s]) if (l.v && l.tag == t) { l.dirty |= w; return l.b; }
    Line& l = c[s][rot++ & 3]; out(l, s); l.v = false;
    for (int i = 0; i < 4; i++) { u64 d = ask(2, (a & ~31u) + 8 * i, false, 3, 0); if (q.err) die("error from the memory", a); memcpy(l.b + 8 * i, &d, 8); }
    l.tag = t; l.v = true; l.dirty = w; return l.b;
}
static bool ram(u32 a) { return a >> 30 == 1; }
static u32 load(u32 a, int z) {
    if (a & ((1 << z) - 1)) die("a crooked read", a); u32 v = 0;
    if (ram(a)) {
        if (mc & 2) { memcpy(&v, line(dc, a, false) + (a & 31), 1 << z); return v; }
        v = ask(2, a, false, z, 0) >> 8 * (a & 7);
    } else if (a >> 28 == 14) { v = ask(3, a, false, 2, 0) >> 8 * (a & 3); }
    else if (a >> 28 == 8) v = ask(1, a, false, 2, 0) >> 8 * (a & 3); else die("a read of nothing", a);
    if (q.err) die("error from the memory", a);
    return z == 2 ? v : v & ((1u << (8 << z)) - 1);
}
static void store(u32 a, int z, u32 v) {
    if (a & ((1 << z) - 1)) die("a crooked write", a);
    if (ram(a)) { if (mc & 2) memcpy(line(dc, a, true) + (a & 31), &v, 1 << z); else ask(2, a, true, z, (u64)v << 8 * (a & 7)); }
    else if (a >> 28 == 14 && z == 2) ask(3, a, true, 2, v); else die("a write to nothing", a);
}
static u32 csr(int n, bool w, u32 v) {
    u32 o = 0, *r = nullptr;
    switch (n) { case 0x300: r = &mstatus; break; case 0x304: r = &mie; break; case 0x305: r = &mtvec; break; case 0x340: r = &mscratch; break; case 0x341: r = &mepc; break; case 0x342: r = &mcause; break;
        case 0x343: r = &mtval; break; case 0x7ca: r = &mc; break; case 0x7cb: r = &cca; break; case 0x7cc: break; case 0x8c0: if (w) fputc(v, stderr); break; case 0xb00: case 0xc00: return cycles; case 0xb80: case 0xc80: return cycles >> 32;
        case 0xf12: return 0x8000000a; case 0xf13: return 0x53494d; default: die("no such register", n); }
    if (r) o = *r;
    if (w && r) *r = v;
    if (w && n == 0x7cc) { if (v < 3) { for (auto& l : dc[cca >> 5 & 255]) if (l.v && l.tag == cca >> 13) { if (v) out(l, cca >> 5 & 255); if (v != 1) l.v = false; } return o; }
        if (v != 6) die("cache command", v); for (int s = 0; s < 256; s++) for (auto& l : dc[s]) { out(l, s); l.v = false; } cycles += 1000; }
    return o;
}
static void run() {
    for (pc = 0x80000000;;) {
        if (++cycles % 11 == 0) ask(0, 0, false, 0, 0);
        u32 i; if (ram(pc) && (mc & 1)) memcpy(&i, line(ic, pc, false) + (pc & 31), 4); else i = ram(pc) ? (u32)(ask(2, pc, false, 2, 0) >> 8 * (pc & 4)) : pc >> 28 == 8 ? (u32)ask(1, pc, false, 2, 0) : (die("runs away", pc), 0);
        u32 op = i & 127, rd = i >> 7 & 31, f3 = i >> 12 & 7, a = x[i >> 15 & 31], b = x[i >> 20 & 31], f7 = i >> 25, im = (i32)i >> 20, np = pc + 4, v = 0; bool wr = true;
        switch (op) {
        case 0x37: v = i & 0xfffff000; break; case 0x17: v = pc + (i & 0xfffff000); break;
        case 0x6f: v = np; np = pc + (((i32)i >> 31 << 20) | (i & 0xff000) | (i >> 9 & 0x800) | (i >> 20 & 0x7fe)); break;
        case 0x67: v = np; np = (a + im) & ~1u; break;
        case 0x63: { bool t = f3 < 2 ? a == b : f3 < 6 ? (i32)a < (i32)b : a < b; if (f3 & 1) t = !t; if (t) np = pc + (((i32)i >> 31 << 12) | (i << 4 & 0x800) | (i >> 20 & 0x7e0) | (i >> 7 & 0x1e)); wr = false; break; }
        case 0x03: v = load(a + im, f3 & 3); if (f3 == 0) v = (int8_t)v; else if (f3 == 1) v = (int16_t)v; break;
        case 0x23: store(a + (((i32)i >> 25 << 5) | rd), f3, b); wr = false; break;
        case 0x13: case 0x33: { bool r = op == 0x33; u32 c = r ? b : im;
            if (r && f7 == 1) { i32 sa = a, sb = b; switch (f3) { case 0: v = a * b; break; case 1: v = (int64_t)sa * sb >> 32; break; case 2: v = (int64_t)sa * (int64_t)(u64)b >> 32; break; case 3: v = (u64)a * b >> 32; break;
                case 4: v = !b ? -1 : a == 0x80000000 && sb == -1 ? a : sa / sb; break; case 5: v = !b ? -1 : a / b; break; case 6: v = !b ? a : a == 0x80000000 && sb == -1 ? 0 : sa % sb; break; case 7: v = !b ? a : a % b; } break; }
            if (r ? f7 != 0 && !(f7 == 32 && (f3 == 0 || f3 == 5)) : (f3 == 1 && f7) || (f3 == 5 && f7 & ~32)) die("unknown instruction", i);
            switch (f3) { case 0: v = r && f7 ? a - c : a + c; break; case 1: v = a << (c & 31); break; case 2: v = (i32)a < (i32)c; break; case 3: v = a < c; break; case 4: v = a ^ c; break;
                case 5: v = f7 ? (u32)((i32)a >> (c & 31)) : a >> (c & 31); break; case 6: v = a | c; break; case 7: v = a & c; } break; }
        case 0x7f: { u32 k = i >> 20 & 31; if (f7 != 0x56 || f3 || (k != 24 && k != 25)) die("unknown instruction", i); v = k == 24 ? (a >> 8 & 0xff00ff) | (a & 0xff00ff) << 8 : a >> 16 | a << 16; break; }
        case 0x07: case 0x27: if (f3 != 2 || !(mstatus & 0x6000)) die("unknown instruction", i); if (op == 7) f[rd] = load(a + im, 2); else store(a + (((i32)i >> 25 << 5) | rd), 2, f[i >> 20 & 31]); wr = false; break;
        case 0x53: { if (!(mstatus & 0x6000)) die("no FPU", i); int r1 = i >> 15 & 31, r2 = i >> 20 & 31; float p = fl(f[r1]), q = fl(f[r2]); u32 fv = 0; bool toi = false;
            switch (f7) { case 0x00: fv = un(p + q); break; case 0x04: fv = un(p - q); break; case 0x08: fv = un(p * q); break; case 0x0c: fv = un(p / q); break; case 0x2c: fv = un(__builtin_sqrtf(p)); break;
                case 0x10: fv = (f[r1] & 0x7fffffff) | ((f3 == 0 ? f[r2] : f3 == 1 ? ~f[r2] : f[r1] ^ f[r2]) & 0x80000000); break; case 0x14: fv = un(f3 ? (p > q ? p : q) : (p < q ? p : q)); break;
                case 0x60: if (f3 != 1) die("a rounding", i); toi = true; v = r2 ? (p >= 4294967296.f || p != p ? ~0u : p <= 0 ? 0 : (u32)p) : p >= 2147483648.f || p != p ? 0x7fffffff : p < -2147483648.f ? 0x80000000 : (u32)(i32)p; break;
                case 0x68: fv = un(r2 ? (float)a : (float)(i32)a); break; case 0x70: if (f3) die("unknown instruction", i); toi = true; v = f[r1]; break; case 0x78: fv = a; break;
                case 0x50: toi = true; v = f3 == 2 ? p == q : f3 == 1 ? p < q : p <= q; break; default: die("unknown instruction", i); }
            if (!toi) { f[rd] = fv; wr = false; } break; }
        case 0x0f: if (f3 == 1) for (auto& s : ic) for (auto& l : s) l.v = false; wr = false; break;
        case 0x73: if (i == 0x30200073) { np = mepc; wr = false; } else if (f3) { u32 s = f3 & 4 ? i >> 15 & 31 : a, o = csr(i >> 20, false, 0); int k = f3 & 3; if (k == 1 || (i >> 15 & 31)) csr(i >> 20, true, k == 1 ? s : k == 2 ? o | s : o & ~s); v = o; } else die("unknown instruction", i); break;
        default: die("unknown instruction", i);
        }
        if (wr && rd) x[rd] = v;
        if (np & 3) die("runs crooked", np);
        pc = np;
    }
}
extern "C" void ae350_tick(svBit resetn, svBit rom_r, int rom_q, svBit ram_r, svBit ram_e, long long ram_q, svBit x_r, int x_q, int* what, int* adr, svBit* wr, int* size, long long* dat) {
    static int ph;                                                 // 0: nothing asked; 1: the address stands; 2: the data
    static struct { int what, adr, wr, size; long long dat; } o;                     // it all stands until the transfer is over
    struct Give { int *w, *a; svBit* r; int* z; long long* d; ~Give() { *w = o.what; *a = o.adr; *r = o.wr; *z = o.size; *d = o.dat; } } give{what, adr, wr, size, dat};
    if (!resetn) { o.what = 0; ph = 0; begun = false; return; }
    if (!begun) { begun = true; mc = 0; cycles = 0; memset(ic, 0, sizeof ic); memset(dc, 0, sizeof dc); getcontext(&cpu); cpu.uc_stack.ss_sp = stack; cpu.uc_stack.ss_size = sizeof stack; cpu.uc_link = nullptr; makecontext(&cpu, run, 0); }
    bool rdy = q.kind == 1 ? rom_r : q.kind == 2 ? ram_r : x_r;
    if (ph) cycles += 11;
    if (ph == 1) { if (!rdy) return; ph = 2; o.what = 0; return; }
    if (ph == 2) { if (!rdy) return; ph = 0; q.d = q.kind == 1 ? (u64)(u32)rom_q : q.kind == 2 ? (u64)ram_q : (u64)(u32)x_q; q.err = q.kind == 2 && ram_e; }
    swapcontext(&bus, &cpu);
    o.what = q.kind; if (!q.kind) return;
    ph = 1; o.adr = q.a; o.wr = q.w; o.size = q.z; o.dat = q.d;
}

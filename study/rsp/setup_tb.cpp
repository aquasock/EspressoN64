// SPDX-License-Identifier: GPL-3.0-or-later
// setup_tb SNAP KIND OUT.rdp: a snapshot's display list by geo.c and setup.v, as a frame for study/rdp/play.sh; with a fourth word, as geo.c gives it.
// setup_tb [PACK]: setup.v beside the same sums in long double. Random triangles, and those of a pack's display lists by geo.c, with the
// stream's other commands between them and both sides stalling at random. What it gives is compared where it matters, at the triangle's
// corners, as the RDP gets there: from a's scanline down the long edge and then across.
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include "Vsetup.h"
extern "C" {
#include "geo.h"
}
typedef uint32_t u32; typedef uint64_t u64; typedef int32_t s32; typedef long double ld;
struct Tri { u32 w[16]; };
static Vsetup t; static std::vector<u64> in, out; static std::vector<int> kind; static std::vector<Tri> tris; static u64 clocks, busy;
static u32 rnd() { static u64 x = 88172645463325252ull; x ^= x << 13; x ^= x >> 7; x ^= x << 17; return u32(x >> 16); }
static void add(const Tri& a) { for (int i = 0; i < 16; i += 2) in.push_back(u64(a.w[i]) << 32 | a.w[i + 1]); kind.push_back(1); tris.push_back(a); }
static void raw(std::vector<u64> v) { for (u64 x : v) in.push_back(x); kind.push_back(-(int)v.size()); }
static void run(bool stall) {
    size_t i = 0; u64 idle = 0; out.clear(); t.rst = 1; t.in_v = 0; t.out_r = 0; for (int k = 0; k < 4; k++) { t.clk = 0; t.eval(); t.clk = 1; t.eval(); } t.rst = 0;
    while (i < in.size() || idle < 400) {
        t.clk = 0; t.in_v = i < in.size() && !(stall && rnd() % 4 == 0); t.in_d = i < in.size() ? in[i] : 0; t.out_r = !(stall && rnd() % 3 == 0); t.eval();
        bool a = t.in_v && t.in_r, b = t.out_v && t.out_r; if (b) out.push_back(t.out_d); t.clk = 1; t.eval(); i += a; idle = a || b ? 0 : idle + 1; clocks++;
        if (idle > 5000) { printf("stands still at word %zu\n", i); exit(1); }
    }
    clocks -= 400;
}
static ld worst[6]; static const char* what[6] = { "x of an edge", "colour", "s, t", "w", "z", "slope" }; static u64 over[6], n_val, steep, total; static const ld lim[6] = { 1 / 16.L, 1 / 8.L, 2, 2, 2, 0 };
static void see(int k, ld e, const Tri& T) { n_val++; e = fabsl(e); if (e > worst[k]) worst[k] = e; if (e > lim[k] && over[k]++ < 3) { printf("%s off by %Lf:", what[k], e); for (u32 x : T.w) printf(" %08x", x); puts(""); } }
static int check() {
    size_t o = 0, i = 0, n = 0; int bad = 0;
    for (int k : kind) {
        if (k < 0) { for (int j = 0; j < -k; j++) if (o >= out.size() || out[o++] != in[i++]) { printf("word %zu not passed on\n", i); return 1; } continue; }
        i += 8; const Tri& T = tris[n++]; u32 h = T.w[0] >> 24; int need = 4 + (h & 4 ? 8 : 0) + (h & 2 ? 8 : 0) + (h & 1 ? 2 : 0);
        if (o + need > out.size()) { puts("too little came out"); return 1; }
        const u64* p = &out[o]; o += need; ld x[3], y[3]; for (int j = 0; j < 3; j++) { x[j] = int16_t(T.w[1 + j] >> 16) / 4.L; y[j] = int16_t(T.w[1 + j]) / 4.L; }
        ld d = (x[2] - x[0]) * (y[1] - y[0]) - (y[2] - y[0]) * (x[1] - x[0]);
        u64 head = u64(0xc0 | (h & 0x3f)) << 56 | u64(d < 0) << 55 | u64(T.w[0] >> 16 & 0x3f) << 48 | u64(T.w[3] & 0x3fff) << 32 | u64(T.w[2] & 0x3fff) << 16 | (T.w[1] & 0x3fff);
        if (p[0] != head) { printf("head %016llx, not %016llx\n", (unsigned long long)p[0], (unsigned long long)head); bad++; }
        auto hi = [](u64 v) { return s32(v >> 32) / 65536.L; }; auto lw = [](u64 v) { return s32(v) / 65536.L; };
        ld y0 = floorl(y[0]), xh = hi(p[2]), eh = lw(p[2]), xm = hi(p[3]), em = lw(p[3]), xl = hi(p[1]), el = lw(p[1]);
        if (y[2] == y[0]) continue;                             // the RDP draws nothing
        see(0, xh + eh * (y[2] - y0) - x[2], T); if (y[1] > y[0]) see(0, xm + em * (y[1] - y0) - x[1], T); see(0, xl - x[1], T); if (y[2] > y[1]) see(0, xl + el * (y[2] - y[1]) - x[2], T);
        if (fabsl(d) < .5) continue;                            // less than a quarter of a pixel
        ld iw[3], big = 0; for (int j = 0; j < 3; j++) { float f; memcpy(&f, &T.w[13 + j], 4); iw[j] = f; big = std::max(big, iw[j]); }
        auto at = [&](int c, ld v, ld dx, ld de) { ld xe = xh + eh * (y[c] - y0); return v + de * (y[c] - y0) + dx * (x[c] - xe); };
        auto four = [&](const u64* q, int l, ld* f) { int s = 48 - 16 * l; static const int g[4] = { 0, 1, 4, 5 }; for (int j = 0; j < 4; j++) f[j] = s32(u32(q[g[j]] >> s & 0xffff) << 16 | u32(q[g[j] + 2] >> s & 0xffff)) / 65536.L; };
        ld f[4]; const u64* q = p + 4;
        // What the RDP's numbers allow: slopes of 1/65536, an edge's too, over the triangle's size, and values of 1/1024 (s and t as shares of
        // 1/w in 22 bits) whose steps a thin triangle magnifies. Slopes the RDP cannot hold are left out, and counted.
        ld size = (fabsl(x[2] - x[0]) + fabsl(x[1] - x[0]) + y[2] - y0) / 65536 * 2;
        auto all = [&](int kd, ld* v) {
            ld m = v[1] - v[0], H = v[2] - v[0], gx = (H * (y[1] - y[0]) - m * (y[2] - y[0])) / d, gy = (m * (x[2] - x[0]) - H * (x[1] - x[0])) / d, ge = H / (y[2] - y[0]), v0 = v[0] + ge * (y0 - y[0]);
            if (std::max(fabsl(gx), std::max(fabsl(gy), fabsl(ge))) > 32000 || fabsl(v0) > 32767) { steep++; return; }
            ld q = (kd == 2 || kd == 3 ? .012L : .002L), by = 2 / 65536.L, mag = q * (fabsl(x[2] - x[0]) + fabsl(x[1] - x[0]) + fabsl(y[2] - y[0]) + fabsl(y[1] - y[0])) / fabsl(d);
            for (int c = 0; c < 3; c++) { ld e = fabsl(at(c, f[0], f[1], f[2]) - v[c]) - size * (1 + fabsl(gx)) - fabsl(gx) / 512 - mag * size * 65536; see(kd, e > 0 ? e : 0, T); }
            ld e = std::max(fabsl(f[3] - gy) - fabsl(gy) / 1e6L, fabsl(f[1] - gx) - fabsl(gx) / 1e6L) - by - mag; see(5, e > 0 ? e : 0, T); };
        if (h & 4) { for (int l = 0; l < 4; l++) { ld v[3]; for (int c = 0; c < 3; c++) v[c] = T.w[4 + c] >> (24 - 8 * l) & 255; four(q, l, f); all(1, v); } q += 8; }
        if (h & 2) { for (int l = 0; l < 3; l++) { ld v[3]; for (int c = 0; c < 3; c++) v[c] = (l == 0 ? int16_t(T.w[7 + c] >> 16) : l == 1 ? int16_t(T.w[7 + c]) : 32767) * iw[c] / big / 2; four(q, l, f); all(l == 2 ? 3 : 2, v); }
            for (int j = 0; j < 8; j++) if (q[j] & 0xffff) bad++; q += 8; }
        if (h & 1) { ld v[3]; for (int c = 0; c < 3; c++) v[c] = s32(T.w[10 + c]) / 1024.L; f[0] = hi(q[0]); f[1] = lw(q[0]); f[2] = hi(q[1]); f[3] = lw(q[1]); all(4, v); }
    }
    if (o != out.size()) { printf("%zu words too many\n", out.size() - o); return 1; }
    return bad;
}
static void report(const char* n) {
    printf("%s: %zu triangles, %zu other commands, %.0f clocks a triangle;", n, tris.size(), kind.size() - tris.size(), double(clocks) / tris.size()); for (int i = 0; i < 5; i++) printf(" %s %.4Lf%s", what[i], worst[i], i < 4 ? "," : ""); printf("; %llu values, %llu too steep for the RDP\n", (unsigned long long)n_val, (unsigned long long)steep); total += n_val; n_val = steep = 0; memset(worst, 0, sizeof worst);
    in.clear(); kind.clear(); tris.clear(); clocks = 0;
}
int main(int argc, char** argv) {
    int bad = 0;
    static u32 o[65536]; u32 n_o = 0;
    auto list = [&](const char* n, uint8_t* R, u32 at) {
        u32 w = n_o = geo_list(R, at, o, 65536);
        for (u32 i = 0; i < w;) if (o[i] >> 30 != 3) { if (o[i] >> 27 != 0x11) { printf("%s: word %u is %08x, no command\n", n, i, o[i]); exit(1); } Tri T; memcpy(T.w, o + i, 64); add(T); i += 16; }
            else { int c = o[i] >> 24 & 0x3f, l = c == 0x24 || c == 0x25 ? 2 : 1; std::vector<u64> v; for (int k = 0; k < l; k++) v.push_back(u64(o[i + 2 * k]) << 32 | o[i + 2 * k + 1]); raw(v); i += 2 * l; }
    };
    if (argc >= 4) {
        static uint8_t R[0x801000]; FILE* f = fopen(argv[1], "rb"); if (!f || fread(R, sizeof R, 1, f) != 1) return 1; fclose(f); geo_kind = atoi(argv[2]);
        list(argv[1], R, *(u32*)(R + 0x800ff0)); run(false); std::vector<u32> w; for (u64 x : out) { w.push_back(x >> 32); w.push_back(x); } if (argc == 5) w.assign(o, o + n_o);
        if ((w[w.size() - 2] >> 24 & 63) != 0x29) { w.push_back(0xe9000000); w.push_back(0); }
        f = fopen(argv[3], "wb"); u32 h[2] = { u32(w.size()), 0 }; fwrite(h, 8, 1, f); fwrite(w.data(), 4, w.size(), f); fwrite(R, 1, 0x800000, f); fclose(f); printf("%zu triangles, %zu words\n", tris.size(), w.size()); return 0;
    }
    for (int round = 0; round < 2; round++) {
        for (int i = 0; i < 30000; i++) {
            if (rnd() % 4 == 0) { static const int op[] = { 0x27, 0x24, 0x25, 0x36, 0x3a, 0x3f, 0x08, 0x0f, 0x0a, 0x0d }; int c = op[rnd() % 10], l = c == 0x24 || c == 0x25 ? 2 : c < 16 ? 4 + (c & 4 ? 8 : 0) + (c & 2 ? 8 : 0) + (c & 1 ? 2 : 0) : 1;
                std::vector<u64> v; v.push_back(u64(0xc0 | c) << 56 | rnd()); while ((int)v.size() < l) v.push_back(u64(rnd()) << 32 | rnd()); raw(v); }      // 10 may stand in what follows
            Tri T; int sz = rnd() % 3 == 0 ? 8 : rnd() % 2 ? 200 : 2400; int cx = int(rnd() % 1500) - 100, cy = int(rnd() % 1100) - 80; std::array<int, 2> p[3]; for (auto& q : p) { q[0] = cx + int(rnd() % (2 * sz)) - sz; q[1] = std::min(cy + int(rnd() % (2 * sz)) - sz, 8191); }
            std::sort(p, p + 3, [](const std::array<int, 2>& a, const std::array<int, 2>& b) { return a[1] < b[1]; });
            T.w[0] = (0x88 | (rnd() & 7)) << 24 | (rnd() & 0x3f) << 16; for (int c = 0; c < 3; c++) { T.w[1 + c] = u32(p[c][0]) << 16 | (p[c][1] & 0xffff); T.w[4 + c] = rnd(); T.w[7 + c] = rnd(); T.w[10 + c] = rnd() % (32767 << 10); float f = 1.f / (.01f + (rnd() % 100000) * (rnd() % 3 ? .001f : .1f)); memcpy(&T.w[13 + c], &f, 4); }
            add(T);
        }
        run(round); bad += check(); report(round ? "random, stalling" : "random");
    }
    if (argc > 1) {
        FILE* f = fopen(argv[1], "rb"); struct { char name[24]; s32 kind; u32 pages, words, sum; } h; static uint8_t R[0x801000], D[4096];
        while (f && fread(&h, sizeof h, 1, f) == 1) {
            memset(R, 0, sizeof R); if (fread(D, 4096, 1, f) != 1) return 1; for (u32 i = 0; i < h.pages; i++) { u32 p; if (fread(&p, 4, 1, f) != 1 || fread(R + p * 4096, 4096, 1, f) != 1) return 1; }
            if (h.kind < 0) continue; geo_kind = h.kind; list(h.name, R, *(u32*)(D + 0xff0));
        }
        if (tris.empty()) { puts("no triangles in the pack"); return 1; }
        run(false); bad += check(); report("recorded");
    }
    for (int i = 0; i < 6; i++) bad += over[i] != 0; printf("%llu values, %s\n", (unsigned long long)total, bad ? "WRONG" : "all as they should be"); return bad != 0;
}

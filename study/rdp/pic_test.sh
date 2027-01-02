#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# pic_test.sh: n64_pic.v beside a memory that stalls and answers late. Fields of changing rates, sizes and
# contents go in, interlaced or not; every frame that comes out must be one whole field, or of an interlaced
# picture two that follow each other, line by line, none older than the one before. HD=1: the picture of 1280 by 720.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here" && git rev-parse --show-toplevel); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
d=$root/build/rdp/${DIR:-pic${HD:+_hd}}; mkdir -p "$d"; cd "$d"
cat >tb.cpp <<'C'
#include "Vn64_pic.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <vector>
typedef unsigned u32; typedef unsigned long long u64;
static u32 pat(int f, int x, int y) { u32 h = f * 7919 + (y * 640 + x) * 2654435761u; h ^= h >> 15; return (h ^ f * 40503) & 0xffff; }
struct F { int w, h; bool up; };
#ifndef HD
#define HD 0
#endif
// what 1280 by 720 must be, worked out anew from the fields: 2 by 2 pixels make 3 by 3, or of one field each line three times
static u32 wide(u32 p) { u32 r = p >> 11, g = p >> 5 & 63, b = p & 31; return (r << 3 | r >> 2) << 16 | (g << 2 | g >> 4) << 8 | (b << 3 | b >> 2); }
static u32 mean(u32 a, u32 b) { u32 o = 0; for (int s = 0; s < 24; s += 8) o |= ((a >> s & 255) + (b >> s & 255)) / 2 << s; return o; }
static bool hd(const std::vector<u32>& out, const std::vector<unsigned char>&, const std::vector<F>& fs, int f, bool two) {
    auto px = [&](int l, int x) { int g = two && fs[f].up == (l & 1) ? f - 1 : f, y = two ? l / 2 : l; return wide(x < fs[g].w && y < fs[g].h ? pat(g, x, y) : 0); };
    for (int y = 0; y < 720; y++) { int a = two ? y / 3 * 2 + (y % 3 == 2) : y / 3, b = two ? y / 3 * 2 + (y % 3 > 0) : a;
        for (int x = 0; x < 1280; x++) { u32 want = 0; if (x >= 160 && x < 1120) { int q = (x - 160) / 3 * 2, r = (x - 160) % 3; u32 v0 = mean(px(a, q), px(b, q)), v1 = mean(px(a, q + 1), px(b, q + 1)); want = r == 0 ? v0 : r == 2 ? v1 : mean(v0, v1); }
            if (out[y * 1280 + x] != want) return false; } }
    return true;
}
int main(int, char** v) {
    int seed = atoi(v[1]); srand(seed); auto* t = new Vn64_pic; std::vector<unsigned char> mem(3 << 20); for (auto& b : mem) b = rand();
    std::vector<F> fs; std::deque<std::pair<u64, u32>> rd; u64 np = 0; int stall = 0, shown = -1, frames = 0, blue = 0, skipped = 0, repeated = 0;
    int cx = 0, cy = 0, div = 0; const int P = 19 + seed % 4, late = seed % 3 == 0 ? 150 : 24, busy = seed % 5 * 15;       // of a hundred, refused; the console's refuses up to 30, with Mario
    F cur = {640, seed % 7 ? 240 : 180, false}; bool lace = seed % 4 == 1 || seed % 4 == 2; int pairs = 0; int hb = 0; bool on = false; std::vector<u32> out; bool ovs = true; t->prst = 1; t->hblank = t->vblank = 1;
    for (u64 k = 0; frames < 14; k++) {
        bool ec = k % P == 0, ep = k * 1000 % 11520 < 1000, eo = HD ? k * 7425 % 90000 < 7425 : k % 36 == 5; if (!(ec | ep | eo)) continue;
        if (eo) { if (t->o_de) out.push_back(t->o_rgb);
            if (!t->o_vs && ovs) {
                if (out.size() == (HD ? 1280 * 720 : 640 * 480)) {
                    if (out[0] == 0x60 && out[5] == 0x60 && out[1000] == 0x60) blue++;
                    else {
                        int hit = -1; bool two = false; for (int f = (int)fs.size() - 1; f >= 0 && hit < 0; f--) { bool ok = true; two = f && fs[f].up != fs[f - 1].up;
                            if (HD) { ok = hd(out, mem, fs, f, two); if (!ok && two) { two = false; ok = hd(out, mem, fs, f, two); } } else for (int y = 0; ok && y < 480; y++) for (int x = 0; x < 640; x++) { int g_ = two && fs[f].up == (y & 1) ? f - 1 : f; u32 p = x < fs[g_].w && y / 2 < fs[g_].h ? pat(g_, x, y / 2) : 0, r = p >> 11, g = p >> 5 & 63, b = p & 31;
                                if (out[y * 640 + x] != ((r << 3 | r >> 2) << 16 | (g << 2 | g >> 4) << 8 | (b << 3 | b >> 2))) { ok = false; break; } } if (ok) hit = f; }
                        pairs += hit >= 0 && two; if (hit < 0 || hit < shown) { printf("seed %d: frame %d is not a field, or an old one (%d after %d)\n", seed, frames, hit, shown); return 1; }
                        repeated += hit == shown; if (shown >= 0 && hit > shown + 1) skipped += hit - shown - 1; shown = hit; frames++;
                    }
                }
                out.clear(); }
            ovs = t->o_vs; }
        if (ec) {               // a line is 773 pixels of 4 clocks, a field 262 lines
            if (on || np > 100) { on = true; if (++div == 4) { div = 0; if (++cx == 773) { cx = 0; if (++cy == 262 - (seed % 7 == 0) * 60) { cy = 0; bool up = cur.up; if (rand() % 3 == 0) cur = {rand() % 640 + 1, rand() % 240 + 1}; else cur = {640, seed % 7 ? 240 : 180}; if (seed % 7 == 0 && cur.h > 180) cur.h = 180; cur.up = up; } if (cy == (cur.h < 239 ? 22 + cur.h : 1)) { if (seed % 4 == 2 && rand() % 5 == 0) lace = !lace; cur.up = lace && !cur.up; t->upper = cur.up; } if (cy == 22) fs.push_back(cur); } } }
            int y = cy - 22; bool vb = y < 0 || y >= cur.h; t->vblank = vb; t->hblank = vb || cx < 100 || cx >= 100 + cur.w; t->ce = div == 0;
            if (!t->hblank) { u32 p = pat((int)fs.size() - 1, cx - 100, y); t->rgb = (p >> 11) << 19 | (p >> 5 & 63) << 10 | (p & 31) << 3; }
        }
        t->clk = ec; t->pclk = ep; t->pix = eo;
        bool take = false; if (ep) { np++; if (np == 50) t->prst = 0; }
        if (ep) { take = t->p_take && t->p_have; if (take) { u32 a = (t->p_adr * 32u) - 0x18000000u; if (a >= 3u << 20) { printf("seed %d: past the pictures: %x\n", seed, t->p_adr); return 1; }
            if (t->p_we) memcpy(&mem[a + t->p_sel * 8], &t->p_dat, 8); else rd.push_back({np + late + rand() % 8, a}); } }
        t->eval();
        if (ep) {
            if (!stall && rand() % 100 < 2) stall = rand() % (10 + busy); if (stall) stall--; t->p_take = 0; bool ok = !stall && rand() % 100 >= busy;
            t->p_got = 0; if (!rd.empty() && rd.front().first <= np) { t->p_got = 1; memcpy(&t->p_data, &mem[rd.front().second], 32); rd.pop_front(); }
            t->eval(); t->p_take = ok && t->p_have;
        }
        if (Verilated::gotFinish()) { printf("seed %d: stopped by a check\n", seed); return 1; }
        t->clk = t->pclk = t->pix = 0; t->eval();
    }
    printf("seed %d: %d frames whole, of %zu fields; %d shown again, %d passed over, %d blue; %d of two fields\n", seed, frames, fs.size(), repeated, skipped, blue, pairs); return 0;
}
C
verilator --cc --exe --build -j 8 --prefix Vn64_pic --top-module n64_pic -O3 -DSIM -Wno-fatal -Wno-lint -Wno-style --x-assign 0 --x-initial 0 --Mdir obj ${HD:+-DHD} -CFLAGS "-O2 -march=native ${HD:+-DHD=1}" -o "$d/tb" tb.cpp "${PIC:-$here/n64_pic.v}" >build.log 2>&1 || { grep -i error build.log | head; exit 1; }
seq 20 | xargs -P 14 -I{} ./tb {}      # PIC= another n64_pic.v, DIR= where to build

// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/gowin/n64_mem.v under random traffic on both of MiSTer's ports at once,
// every read held against a plain copy of the memory. mem_tb [SEED]
#include "Vn64_mem.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <vector>
typedef unsigned char u8; typedef unsigned u32; typedef unsigned long long u64;
int main(int argc, char** argv) {
    srand(argc > 1 ? atoi(argv[1]) : 1);
    auto* t = new Vn64_mem;
    std::vector<u8> ddr(512u << 20), ref(512u << 20);
    struct R { u64 at; u32 a; }; std::deque<R> rd; u64 np = 0, n2 = 0, n1 = 0; int refresh = 0;
    u64 bursts = 0, words = 0, dw = 0, sr = 0, sw = 0, bad = 0;
    const u64 SD = 0x10000000; static const int bases[4] = {0, 0x1000, 0x7ff000, 0x0ff800};
    int left = 0; u64 at = 0; bool dreq = false, wait1 = false, srnw = false; u32 sadr = 0; int idle1 = 0; u64 since2 = 0, since1 = 0;
    t->rst = 1; t->prst = 1;
    for (u64 k = 0; k < 90000000 && bad < 20; k++) {
        bool e1 = k % 30 == 0, e2 = k % 15 == 0, ep = k % 9 == 4;
        if (!(e1 | e2 | ep)) continue;
        bool V = t->x_valid && t->x_ready, W = t->x_we, B = t->ddr3_busy; u32 A = t->x_addr, M = t->x_wmask, D[8]; memcpy(D, &t->x_wdata, 32);
        t->clk1x = e1; t->clk2x = e2; t->pclk = ep; t->eval();
        if (ep) {
            np++; t->prst = np < 20;
            if (V) { u64 b = (u64)A * 32; if (W) { for (int i = 0; i < 32; i++) if (!(M >> i & 1)) ddr[b + i] = ((u8*)D)[i]; } else rd.push_back({np + 12 + rand() % 12, A}); }
            if (np % 700 == 0) refresh = 34; if (refresh) refresh--;
            t->x_ready = !refresh && rand() % 4 != 0; t->x_rvalid = 0;
            if (!rd.empty() && rd.front().at <= np) { t->x_rvalid = 1; memcpy(&t->x_rdata, &ddr[(u64)rd.front().a * 32], 32); rd.pop_front(); }
        }
        if (e2) {
            n2++; t->rst = n2 < 200;
            if (dreq && !B) {                                       // taken at this edge
                u64 b = (u64)t->ddr3_addr * 8;
                if (t->ddr3_rd) { left = t->ddr3_burstcnt; at = b; bursts++; since2 = n2; }
                else { for (int i = 0; i < 8; i++) if (t->ddr3_be >> i & 1) ref[b + i] = t->ddr3_din >> 8 * i; dw++; }
                dreq = false; t->ddr3_rd = t->ddr3_we = 0;
            }
            if (t->ddr3_dout_ready) {
                u64 w; memcpy(&w, &ref[at], 8);
                if (!left) { printf("a word nobody asked for\n"); bad++; } else if (w != t->ddr3_dout) { printf("ddram %llx: %016llx, not %016llx\n", at, (u64)t->ddr3_dout, w); bad++; }
                if (left) left--; at += 8; words++; since2 = n2;
            }
            if (left && n2 - since2 > 3000) { printf("ddram read stuck, %d left\n", left); return 1; }
            if (!dreq && !left && rand() % 3) {
                dreq = true; bool r = rand() % 3 == 0; t->ddr3_rd = r; t->ddr3_we = !r;
                t->ddr3_addr = (bases[rand() & 3] + (rand() & 0x7ff)) / 8 + (rand() & 7);
                t->ddr3_burstcnt = r ? (rand() % 4 == 0 ? 1 + rand() % 255 : 1 + rand() % 16) : 1;
                t->ddr3_be = rand() % 2 ? 255 : rand(); t->ddr3_din = (u64)rand() << 40 ^ (u64)rand() << 20 ^ rand();
            }
        }
        if (e1) {
            n1++; t->sdram_ena = 0;
            if (t->sdram_done) {
                if (!wait1) { printf("done twice\n"); bad++; }
                if (srnw) {
                    u64 b = SD + (sadr & ~3u); u8* p = &ref[b]; u32 w = p[0] | p[1] << 8 | p[2] << 16 | (u32)p[3] << 24; if (sadr & 2) w = w << 16 | w >> 16;
                    if (w != t->sdram_dataread) { printf("sdram %x: %08x, not %08x\n", sadr, t->sdram_dataread, w); bad++; }
                }
                wait1 = false; idle1 = rand() % 4;
            }
            if (wait1 && n1 - since1 > 3000) { printf("sdram stuck\n"); return 1; }
            // the console asks before it is let go, as MiSTer's does at power-up
            if (!wait1 && idle1-- <= 0 && (n1 > 120 || n1 == 5)) {
                wait1 = true; since1 = n1; srnw = n1 > 5 && rand() % 3; sadr = (rand() & 1 ? 0x1000000 : 0) + (rand() & 0x1fe); if (!srnw) sadr &= ~3u;
                t->sdram_ena = 1; t->sdram_rnw = srnw; t->sdram_adr = sadr; t->sdram_be = rand() & 15; t->sdram_datawrite = rand() * 3u;
                if (srnw) sr++; else { sw++; for (int i = 0; i < 4; i++) if (t->sdram_be >> i & 1) ref[SD + sadr + i] = t->sdram_datawrite >> 8 * i; }
            }
        }
        t->clk1x = t->clk2x = t->pclk = 0; t->eval();
    }
    printf("%llu bursts of %llu words and %llu writes; %llu cartridge reads, %llu writes; %llu bad\n", bursts, words, dw, sr, sw, bad);
    return bad != 0;
}

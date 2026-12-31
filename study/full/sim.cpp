// SPDX-License-Identifier: GPL-3.0-or-later
// The whole console on the board's clocks: see sim.sh. In 900ths of a microsecond: clk1x 20 (45 MHz), the CPU 13 (69.2 MHz),
// PCLK 12 (75; it is 78 on the board), the serial port's 18. The cartridge is put in the DDR3 at once.
// --ppm keeps the newest field of the picture as the HDMI port gives it, and every 15th as FILE.fNNNN.
#include "Vn64_sys.h"
#include "Vn64_sys___024root.h"
#include "Vddr3_time.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <string>
#include <vector>
typedef unsigned char u8; typedef unsigned u32; typedef unsigned long long u64;
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    auto* t = new Vn64_sys; auto* r = t->rootp; Vddr3_time ctl;
    std::vector<u8> ddr(512u << 20), rom(64 << 20);
    FILE* f = fopen(argv[1], "rb"); if (!f) return perror(argv[1]), 2;
    rom.resize(fread(rom.data(), 1, rom.size(), f)); fclose(f); while (rom.size() & 7) rom.push_back(0);
    u64 us = 1000000; std::string until, said, ppm;
    for (int i = 2; i < argc; i++) { std::string a = argv[i]; if (a == "--us") us = strtoull(argv[++i], 0, 10); else if (a == "--until") until = argv[++i]; else if (a == "--ppm") ppm = argv[++i]; }
    for (size_t i = (8 << 20) + (64 << 10); i < 16 << 20; i++) ddr[i] = rand();
    memcpy(&ddr[0x11000000], rom.data(), rom.size());
    // BADMEM=ADDRESS,N: the Nth time that line is read its byte 9 comes as its byte 1, as on the board (FPG-019)
    u64 bada = ~0ull; int badn = 0; if (const char* e = getenv("BADMEM")) sscanf(e, "%llx,%d", &bada, &badn);
    std::deque<u32> rd; u64 np = 0, ns = 0; int bb = 0, bd = 0; u8 bv = 0; bool stop = false, hvs = true; std::vector<u8> hp; int fields = 0;
    const double VP = 900 / 48.79; double vnext = 0;
    t->rx = 1; t->prst = 1; ctl.rst = 1;
    auto shot = [&](const std::string& n) { FILE* o = fopen(n.c_str(), "wb"); fprintf(o, "P6 640 480 255\n"); fwrite(hp.data(), 1, hp.size(), o); fclose(o); };
    for (u64 k = 0; !stop && k < us * 900; k++) {
        bool e1 = k % 20 == 0, ec = k % 13 == 0, ev = k >= vnext, eo = k % 36 == 9, es = k % 18 == 7, ep = k % 12 == 4;
        if (!(e1 | ec | ev | eo | es | ep)) continue; if (ev) vnext += VP;
        bool V = t->x_valid && t->x_ready, W = t->x_we, TX = t->tx; u32 A = t->x_addr, M = t->x_wmask, D[8]; memcpy(D, &t->x_wdata, 32);
        t->clk1x = t->clk2x = e1; t->clk93 = ec; t->clkvid = ev; t->sys_clk = es; t->pclk = ep; t->pix = eo;
        if (eo && !ppm.empty()) {
            if (t->o_de) { hp.push_back(t->o_rgb >> 16); hp.push_back(t->o_rgb >> 8); hp.push_back(t->o_rgb); }
            if (!t->o_vs && hvs) { if (hp.size() == 640 * 480 * 3 && ++fields % 15 == 0) { char n[16]; snprintf(n, sizeof n, ".f%04d", fields); shot(ppm + n); } hp.clear(); }
            hvs = t->o_vs;
        }
        if (ep) { ctl.v = t->x_valid; ctl.we = W; ctl.a = A; ctl.clk = 1; ctl.eval(); ctl.clk = 0; ctl.eval(); }
        t->eval();
        if (ep) {
            if (++np == 20) t->prst = ctl.rst = 0;
            if (V) { u64 b = (u64)A * 32; if (b + 32 > ddr.size()) return fprintf(stderr, "past the memory: %llx\n", b), 1;
                if (W) { for (int i = 0; i < 32; i++) if (!(M >> i & 1)) ddr[b + i] = ((u8*)D)[i]; } else rd.push_back(A); }
            t->x_ready = ctl.r; t->x_rvalid = 0;
            if (ctl.dv) { if (rd.empty()) return fprintf(stderr, "an answer to nobody\n"), 1; t->x_rvalid = 1; memcpy(&t->x_rdata, &ddr[(u64)rd.front() * 32], 32); if (rd.front() == bada / 32 && !--badn) { ((u8*)&t->x_rdata)[9] = ((u8*)&t->x_rdata)[1]; fprintf(stderr, "planted in the DDR3's answer\n"); } rd.pop_front(); }
        }
        if (es) {
            t->up = ++ns > 30; if (ns == 40) { r->n64_sys__DOT__size = rom.size(); r->n64_sys__DOT__ls = 4; }
            if (!bb) { if (!TX) bb = 1, bd = 0; }
            else if (++bd == 10 * bb + 4) { if (bb <= 8) bv = (bv >> 1) | (TX << 7); else { putchar(bv); if (bv == '\n') fflush(stdout); said += bv; if (!until.empty() && said.find(until) != std::string::npos) stop = true; } bb = bb == 9 ? 0 : bb + 1; }
        }
        t->clk1x = t->clk93 = t->clk2x = t->clkvid = t->sys_clk = t->pclk = t->pix = 0; t->eval();
        if (k % 90000000 == 0) fprintf(stderr, "[%llu ms]\n", k / 900000);
    }
    return until.empty() || stop ? 0 : 1;
}

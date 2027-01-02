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
#ifdef HAS_CARD
#include "card.h"
#endif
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
    // SAVE=KIND,IN,OUT: the PC's side of study/rdp/n64_save.v. The console starts as if its cartridge had just come, and the game once it
    // has IN; when it has said "Done" it is asked for what it saved, which goes to OUT, and then once more, for "save no".
    // (QUICK=1 leaves out IN, which takes the longest, and its memory is zeros.) The sum
    // of the first block is wrong the first time, and a byte of the second is left out; the first is asked for twice.
    int kind = 0; std::string sin, sout; std::vector<u8> sv, got, part; std::deque<u8> tx; int tb = 0, td = 0; bool dump = false, asked = false; size_t blk = 0; int tries = 0, again = 0; bool same = false;
    if (const char* e = getenv("SAVE")) { kind = e[0] - '0'; sin = strtok(strdup(e + 2), ","); sout = strtok(0, ","); FILE* g = fopen(sin.c_str(), "rb"); int c; while ((c = fgetc(g)) != EOF) sv.push_back(c); fclose(g); }
    auto give = [&](size_t b, int wrong) { u32 x = 0; for (int i = 0; i < 512; i++) { u8 v = sv[b * 512 + i]; x += v; if (wrong != 2 || i != 77) tx.push_back(v); } if (wrong == 1) x++; tx.push_back(x); tx.push_back(x >> 8); };
#ifdef HAS_CARD
    Card card; unsigned told = 0; bool serial = false; u64 begun = 0; if (const char* e = getenv("CARD")) { card.open(e); memset(&ddr[0x11000000], 0, rom.size()); memset(&ddr[0x11000000], 0x5a, card.file.size() - 12); }
#endif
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
            t->up = ++ns > 30;
#ifdef HAS_CARD
            card.tick(t->sd_clk, t->sd_cmd_o, t->sd_cmd_oe); t->sd_cmd_i = card.cmd; t->sd_dat_i = card.dat;
            if (card.on) {
                auto seen = [&](const char* w) { size_t i = said.find(w); if (i == said.npos) return false; printf("[%.3f ms] %s\n", ns / 50000., w); said.erase(0, i + strlen(w)); return true; };
                if (ns == 400) { u8 b[14] = {'N', '6', '4', 'C', (u8)kind, 0x9f, 0xf3, 0x2b, 0x75, 0x64, 0xd2, 0xc0, 0x81}; u8 x = 0; for (int i = 4; i < 13; i++) x -= b[i]; b[13] = x; tx.insert(tx.end(), b, b + 14); }
                if ((!told && seen("set ok")) || (told && told < card.runs.size() - (card.what == "cut") && seen("card ok"))) { auto v = card.tell(told++); tx.insert(tx.end(), v.begin(), v.end()); begun = begun ? begun : ns; }
                if (!serial && (seen("card bad") || seen("rom bad"))) { serial = true; if (card.what == "game") card.file[card.file.size() / 2] ^= 1; tx.insert(tx.end(), card.file.begin(), card.file.end()); }
            } else
#endif
            if (ns == 40) { r->n64_sys__DOT__size = rom.size(); r->n64_sys__DOT__kind = kind; r->n64_sys__DOT__ls = kind && !getenv("QUICK") ? 5 : 4; }
            if (td) td--; else if (tb) { t->rx = tb == 10 ? 0 : tb == 1 ? 1 : tx.front() >> (9 - tb) & 1; if (--tb == 0) tx.pop_front(); td = 9; } else if (!tx.empty()) { tb = 10; }
            if (!bb) { if (!TX) bb = 1, bd = 0; }
            else if (++bd == 10 * bb + 4) { if (bb <= 8) bv = (bv >> 1) | (TX << 7); else if (dump && (!part.empty() || bv == '<')) {
                    part.push_back(bv);
                    if (part.size() == 515) { u32 x = 0; for (int i = 1; i < 513; i++) x += part[i]; bool good = (x & 0xffff) == (part[513] | part[514] << 8u);
                        if (!good) printf("a block with a wrong sum\n");
                        if (!again++) { got.assign(part.begin() + 1, part.begin() + 513); tx.push_back('-'); }
                        else { if (again == 2) { if (!std::equal(got.begin(), got.end(), part.begin() + 1)) printf("not the same again\n"); got.clear(); } got.insert(got.end(), part.begin() + 1, part.begin() + 513); tx.push_back('+'); }
                        part.clear(); }
                } else { putchar(bv); if (bv == '\n') fflush(stdout); said += bv;
                    if (kind && said.find("save ok") == std::string::npos) {
                        if (bv == '>') { blk += tries > 0; tries = 1; give(blk, blk == 0 ? 1 : blk == 1 ? 2 : 0); } else if (bv == '!') { tries++; give(blk, 0); } }
                    if (kind && !asked && said.find("Done") != std::string::npos) { asked = true; tx.push_back('V'); }
                    if (!dump && said.size() > 10 && said.compare(said.size() - 10, 10, "save is \r\n") == 0) dump = true;
                    if (dump && said.find("save end") != std::string::npos && !same) { same = true; dump = false; FILE* g = fopen(sout.c_str(), "wb"); fwrite(got.data(), 1, got.size(), g); fclose(g); tx.push_back('V'); } if (!until.empty() && said.find(until) != std::string::npos) stop = true; } bb = bb == 9 ? 0 : bb + 1; }
        }
        t->clk1x = t->clk93 = t->clk2x = t->clkvid = t->sys_clk = t->pclk = t->pix = 0; t->eval();
        if (k % 90000000 == 0) fprintf(stderr, "[%llu ms]\n", k / 900000);
    }
    return until.empty() || stop ? 0 : 1;
}

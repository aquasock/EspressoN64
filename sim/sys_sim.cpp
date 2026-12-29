// SPDX-License-Identifier: GPL-3.0-or-later
// What the board runs, run on the PC: rtl/gowin/n64_sys.v at its own clocks
// (one of 30 MHz, or with --three 30/45/60; 50 for the serial port, 100 for the DDR3), with ddr3_ctl's
// port answering late, in order, and stopping for refreshes.
//   sys_sim ROM.z64 [--us N] [--until TEXT] [--serial] [--ask] [--dirty] [--three] [--elf ROM.z64] [--ppm FILE]
// --ppm keeps the newest whole field of picture in FILE, as rtl/gowin/n64_hdmi.v would get it.
// --elf puts the program of that cartridge in the RDRAM, for boot/jump.s to start.
// The cartridge is put in the DDR3; with --serial it goes in by the serial port.
#include "Vn64_sys.h"
#include "Vn64_sys___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <string>
#include <vector>
typedef unsigned char u8; typedef unsigned u32; typedef unsigned long long u64;
int main(int argc, char** argv) {
    auto* t = new Vn64_sys; auto* r = t->rootp;
    std::vector<u8> ddr(512u << 20), rom(64 << 20);
    FILE* f = fopen(argv[1], "rb"); if (!f) return perror(argv[1]), 2;
    rom.resize(fread(rom.data(), 1, rom.size(), f)); fclose(f); while (rom.size() & 7) rom.push_back(0);
    u64 us = 1000000; std::string until, said, elf, ppm; std::vector<u8> pic(1024 * 600 * 3); int px = 0, py = 0, mx = 0, fields = 0; bool hb = false, vb = false; bool serial = false, ask = false, dirty = false, one = true;
    for (int i = 2; i < argc; i++) {
        std::string a = argv[i];
        if (a == "--us") us = strtoull(argv[++i], 0, 10); else if (a == "--until") until = argv[++i];
        else if (a == "--serial") serial = true; else if (a == "--ask") ask = true; else if (a == "--dirty") dirty = true; else if (a == "--three") one = false; else if (a == "--elf") elf = argv[++i]; else if (a == "--ppm") ppm = argv[++i];
    }
    // the DDR3's own test leaves it full. The console's reset clears the RDRAM and the
    // 64 KB after it, which reads past its end come from (a boot code clears with them);
    // the simulated one (elab.sh, SIMU=1) mostly skips it: --dirty leaves out that clearing.
    for (size_t i = 0; i < 16 << 20; i++) ddr[i] = i < (8 << 20) + (64 << 10) && !dirty ? 0 : rand();
    std::deque<u8> out;
    if (serial) {
        u32 sum = 0; for (u8 b : rom) sum += b;
        for (char c : std::string("N64R")) out.push_back(c);
        for (int i = 0; i < 4; i++) out.push_back(rom.size() >> 8 * i);
        for (int i = 0; i < 4; i++) out.push_back(sum >> 8 * i);
        for (u8 b : rom) out.push_back(b);
    } else memcpy(&ddr[0x11000000], rom.data(), rom.size());
    if (ask) out.push_back('?');
    struct R { u64 at; u32 a; }; std::deque<R> rd; u64 np = 0, ns = 0; int refresh = 0;
    int tb = 0, td = 0; u32 tw = 0; int bb = 0, bd = 0; u8 bv = 0; bool stop = false;
    t->rx = 1; t->prst = 1; t->x_ready = 0;
    #define M(x) (unsigned)r->n64_sys__DOT__mem__DOT__##x
    #define X(x) (unsigned)r->n64_sys__DOT__n64__DOT__imemorymux__DOT__##x
    long trace = getenv("TRACE") ? atol(getenv("TRACE")) : 0;
    for (u64 k = 0; !stop && k < us * 900; k++) {
        bool e1 = k % 30 == 0, e93 = one ? e1 : k % 20 == 0, e2 = one ? e1 : k % 15 == 0, ev = one ? e1 : k % 36 == 0, es = k % 18 == 7, ep = k % 9 == 4;
        if (!(e1 | e93 | e2 | ev | es | ep)) continue;
        bool V = t->x_valid && t->x_ready, W = t->x_we; u32 A = t->x_addr, M = t->x_wmask; u32 D[8]; memcpy(D, &t->x_wdata, 32); bool TX = t->tx;
        if (e1 && trace > 0) {
            if (X(mem_request)) fprintf(stderr, "%.3f ask %c %08x\n", k / 900.0, X(mem_rnw) ? 'R' : 'W', X(mem_address)), trace--;
            if (X(mem_done)) fprintf(stderr, "%.3f done\n", k / 900.0), trace--;
        }
        t->clk1x = e1; t->clk93 = e93; t->clk2x = e2; t->clkvid = ev; t->sys_clk = es; t->pclk = ep;
        if (ev && !ppm.empty()) {
            if (t->vce && !t->hblank && !t->vblank && px < 1024 && py < 600) { u8* p = &pic[(py * 1024 + px++) * 3]; p[0] = t->rgb >> 16; p[1] = t->rgb >> 8; p[2] = t->rgb; if (px > mx) mx = px; }
            if (t->hblank && !hb) { if (px) py++; px = 0; }
            if (t->vblank && !vb && py) {
                FILE* o = fopen((ppm + ".new").c_str(), "wb"); fprintf(o, "P6 %d %d 255\n", mx, py); for (int y = 0; y < py; y++) fwrite(&pic[y * 1024 * 3], 3, mx, o); fclose(o);
                rename((ppm + ".new").c_str(), ppm.c_str()); fprintf(stderr, "field %d: %d x %d at %.1f ms\n", ++fields, mx, py, k / 900000.0); py = px = mx = 0; std::fill(pic.begin(), pic.end(), 0);
            }
            hb = t->hblank; vb = t->vblank;
        }
        t->eval();
        if (ep) {
            np++;
            if (np == 20) t->prst = 0;
            if (V) {
                u64 b = (u64)A * 32; if (b + 32 > ddr.size()) return fprintf(stderr, "past the memory: %llx\n", b), 1;
                if (W) { for (int i = 0; i < 32; i++) if (!(M >> i & 1)) ddr[b + i] = ((u8*)D)[i]; }
                else rd.push_back({np + 16 + (rand() % 8 == 0 ? 6 : 0), A});
            }
            if (np % 700 == 0) refresh = 34;
            if (refresh) refresh--;
            t->x_ready = !refresh && rand() % 16 != 0;
            t->x_rvalid = 0;
            if (!rd.empty() && rd.front().at <= np) { t->x_rvalid = 1; memcpy(&t->x_rdata, &ddr[(u64)rd.front().a * 32], 32); rd.pop_front(); }
        }
        if (es) {
            ns++;
            t->up = ns > 30;
            if (ns == 40 && !serial) { r->n64_sys__DOT__size = rom.size(); r->n64_sys__DOT__ls = 4; }
            if (ns == 30000 && !elf.empty()) {      // the reset is over, the boot has begun
                std::vector<u8> e(64 << 20); FILE* g = fopen(elf.c_str(), "rb"); if (!g) return perror(elf.c_str()), 2; e.resize(fread(e.data(), 1, e.size(), g)); fclose(g);
                auto be = [&](size_t p, int n) { u64 v = 0; while (n--) v = v << 8 | e[p++]; return v; };
                size_t h = 0; while (be(h, 4) != 0x7f454c46) h += 4;
                memcpy(&ddr[0x11000008], &e[h + 28], 4);
                for (u64 i = 0, ph = h + be(h + 32, 8), n = be(h + 56, 2); i < n; i++, ph += 56) if (be(ph, 4) == 1) memcpy(&ddr[be(ph + 16, 8) & 0x1fffffff], &e[h + be(ph + 8, 8)], be(ph + 32, 8));
            }
            if (ns > 100) {
                if (!tb) { if (!out.empty() && (serial || ns > 750000)) { tw = (out.front() << 1) | 0x600; out.pop_front(); tb = 11; td = 0; } }
                if (tb) { t->rx = tw & 1; if (++td == 10) { td = 0; tw >>= 1; tb--; } } else t->rx = 1;
            }
            if (!bb) { if (!TX) { bb = 1; bd = 0; } }
            else if (++bd == 10 * bb + 4) {
                if (bb <= 8) bv = (bv >> 1) | (TX << 7);
                else { putchar(bv); if (bv == '\n') fflush(stdout); said += bv; if (!until.empty() && said.find(until) != std::string::npos) stop = true; }
                bb = bb == 9 ? 0 : bb + 1;
            }
            if (ns % 1000000 == 0) fprintf(stderr, "[%llu ms] bus %c %08x cart %07x\n", ns / 50000, X(mem_rnw) ? 'R' : 'W', X(mem_address), M(s_adr));
        }
        t->clk1x = t->clk93 = t->clk2x = t->clkvid = t->sys_clk = t->pclk = 0; t->eval();
    }
    fprintf(stderr, "\nmemory: st %u s_adr %x rnw %u tog %u seen %u room %u open %u ask %u beats %u; bus %c %08x\n", M(st), M(s_adr), M(s_rnw),
        M(s_tog), M(s_seen), M(c_room), M(open), M(ask), M(beats), X(mem_rnw) ? 'R' : 'W', X(mem_address));
    if (dirty) {
        fprintf(stderr, "\nnot zero, by 256 KB:");
        for (u32 b = 0; b < 32; b++) { u32 n = 0; for (u32 i = 0; i < 1 << 18; i++) n += ddr[(b << 18) + i] != 0; fprintf(stderr, " %u", n); }
    }
    fprintf(stderr, "\nstopped at %.3f ms\n", ns / 50000.0);
    if (getenv("RAM")) { FILE* o = fopen(getenv("RAM"), "wb"); fwrite(ddr.data(), 1, 16 << 20, o); fclose(o); }
    return until.empty() || stop ? 0 : 1;
}

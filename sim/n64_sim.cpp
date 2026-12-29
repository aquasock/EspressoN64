// SPDX-License-Identifier: GPL-3.0-or-later
// The whole N64, run on the PC: n64_sim ROM.z64 PIF.hex [options]
//   --us N        stop after N microseconds of the console's time (at full speed)
//   --until TEXT  stop when TEXT has been printed
//   --ppm FILE    keep the last picture
//   --trace N     the CPU's bus requests, the first N
// What the cartridge prints to the debug window at 13FF0000 goes to stdout.
#include "Vn64top.h"
#include "Vn64top___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <string>
#include <vector>
typedef unsigned char u8; typedef unsigned u32; typedef unsigned long long u64;
static std::vector<u8> ram(16 << 20), sd(128 << 20);    // RDRAM; MiSTer's SDRAM: ROM at 16 MiB, saves, 9th bits
static u32 isv[256];
static int fields = 0;
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    auto* t = new Vn64top;
    if (argc < 3) return fprintf(stderr, "n64_sim ROM.z64 PIF.hex\n"), 2;
    FILE* f = fopen(argv[1], "rb"); if (!f) return perror(argv[1]), 2;
    u32 size = fread(&sd[16 << 20], 1, 64 << 20, f); fclose(f);
    std::vector<u32> pif; f = fopen(argv[2], "r"); if (!f) return perror(argv[2]), 2;
    for (u32 w; fscanf(f, "%x", &w) == 1;) pif.push_back(w);
    fclose(f);
    u64 us = 1000000; std::string until, said; const char* ppm = 0; long trace = 0;
    for (int i = 3; i < argc; i++) {
        std::string a = argv[i];
        if (a == "--us") us = strtoull(argv[++i], 0, 10);
        else if (a == "--until") until = argv[++i];
        else if (a == "--ppm") ppm = argv[++i];
        else if (a == "--trace") trace = atol(argv[++i]);
    }
    t->INSTRCACHEON = 1; t->DATACACHEON = 1; t->DATACACHETLBON = 1; t->RAMSIZE8 = 1; t->CICTYPE = 0;
    t->cartAvailable = 1; t->romcopy_size = size; t->FIXEDBLANKS = 1; t->write9 = 1; t->read9 = 1; t->wait9 = 1;
    t->writeZ = 1; t->readZ = 1; t->PADTYPE1 = 1; t->PADTYPE2 = 1; t->PADTYPE3 = 1; t->reset = 1; t->VI_7BITPERCOLOR = 1;
    t->toPad_readySNAC = 0; t->FASTROM = 0;

    std::deque<std::pair<u64, u64>> rd;                 // DDR3 reads: when, data
    u64 n2 = 0, n1 = 0, tick = 0;
    // SDRAM: one request at a time, as sdram.sv at 62.5 MHz: a read is answered before the next request is taken,
    // which SDRamMux.vhd counts on in its bursts
    bool sreq = false, srnw = false; u32 sadr = 0, sdat = 0; u8 sbe = 0; int sgo = 0; u64 sfree = 0; std::deque<std::pair<u64, u32>> sq; bool sdone_w = false;
    std::vector<u8> pic; int px = 0, py = 0, maxx = 0, maxy = 0; bool hb = false, vb = false; std::vector<u8> shot; int sw = 0, sh = 0;
    pic.resize(1024 * 1024 * 3);
    bool stop = false; auto* r = t->rootp;
#define MUX(x) r->n64top__DOT__imemorymux__DOT__##x
    u32 ta = 0; bool trw = false; u64 last = 0;
    // ticks of 1/375 us: clk1x every 6, clk93 every 4, clk2x every 3, clkvid every 7 (53.6 MHz)
    for (; !stop && n1 < us * 125 / 2; tick++) {
        bool e1 = tick % 6 == 0, e93 = tick % 4 == 0, e2 = tick % 3 == 0, ev = tick % 7 == 0;
        if (!(e1 | e93 | e2 | ev)) continue;
        // inputs change after the edge: sample the outputs before it
        u8 bsy = 0; (void)bsy;
        bool WE = t->ddr3_WE, RD = t->ddr3_RD; u32 A = t->ddr3_ADDR & 0x1ffffff; u32 BC = t->ddr3_BURSTCNT; u64 DI = t->ddr3_DIN; u8 BE = t->ddr3_BE;
        bool SE = t->sdram_ena, SR = t->sdram_rnw; u32 SA = t->sdram_Adr & 0x7ffffff, SD = t->sdram_dataWrite; u8 SB = t->sdram_be;
        bool IW = t->isv_write; u32 IA = t->isv_addr >> 2, ID = t->isv_dataWrite;
        if (e1 && MUX(mem_request)) {
            ta = MUX(mem_address); trw = MUX(mem_rnw); last = n1;
            if (trace > 0 && !trw) fprintf(stderr, "%8.2f W %08x %016llx\n", n1 / 62.5, ta, (u64)MUX(mem_datawrite)), trace--;
        }
        if (e1 && MUX(mem_done) && trw && trace > 0) fprintf(stderr, "%8.2f R %08x %016llx x%d\n", n1 / 62.5, ta, (u64)MUX(mem_dataread), MUX(mem_size)), trace--;
        if (e1) t->clk1x = 1;
        if (e93) t->clk93 = 1;
        if (e2) t->clk2x = 1;
        if (ev) t->clkvid = 1;
        t->eval();
        if (e2) {
            n2++;
            if (WE && A * 8 < ram.size()) for (int i = 0; i < 8; i++) if (BE >> i & 1) ram[A * 8 + i] = DI >> 8 * i;
            if (RD) for (u32 k = 0; k < BC; k++) {
                u64 v = 0; if ((A + k) * 8ull + 8 <= ram.size()) memcpy(&v, &ram[(A + k) * 8], 8);
                rd.push_back({std::max(n2 + 20 + k, rd.empty() ? 0 : rd.back().first + 1), v});
            }
            t->ddr3_DOUT_READY = 0;
            if (!rd.empty() && rd.front().first <= n2) { t->ddr3_DOUT_READY = 1; t->ddr3_DOUT = rd.front().second; rd.pop_front(); }
        }
        if (e1) {
            n1++;
            if (n1 <= 2052 && n1 > 4) { t->pifrom_wren = 1; t->pifrom_wraddress = n1 & 2047; u32 k = n1 & 511; t->pifrom_wrdata = k < pif.size() ? pif[k] : 0; }
            else t->pifrom_wren = 0;
            if (n1 == 2060) t->reset = 0;
            t->sdram_done = 0; t->sdram_reqprocessed = 0;
            if (SE) { sreq = true; srnw = SR; sadr = SA; sdat = SD; sbe = SB; }
            if (sreq && ++sgo >= 2 && n1 >= sfree) {
                sgo = 0; sreq = false; sfree = n1 + 5;
                if (srnw) {
                    u32 v = 0; memcpy(&v, &sd[sadr & ~1u], 4);
                    if (sadr >= (16u << 20) + ((size + 3) & ~3u)) v = 0;
                    sq.push_back({n1 + 4, v}); t->sdram_reqprocessed = 1;
                } else { for (int i = 0; i < 4; i++) if (sbe >> i & 1) sd[(sadr & ~1u) + i] = sdat >> 8 * i; sdone_w = true; }
            } else if (sdone_w) { t->sdram_done = 1; sdone_w = false; }
            if (!sq.empty() && sq.front().first <= n1) { t->sdram_done = 1; t->sdram_dataRead = sq.front().second; sq.pop_front(); }
            if (IW) {
                if (IA == 5) {
                    std::string s; for (u32 i = 0; i < ID && i < 512; i++) s += char(isv[(8 + i / 4) & 255] >> (24 - 8 * (i & 3)));
                    fwrite(s.data(), 1, s.size(), stdout); fflush(stdout); said += s;
                    if (!until.empty() && said.find(until) != std::string::npos) stop = true;
                }
                isv[IA & 255] = ID;
            }
            t->isv_dataRead = isv[IA & 255];
            if (n1 % 6250000 == 0) fprintf(stderr, "[%llu ms]\n", n1 / 62500);
        }
        if (ev && ppm && t->video_ce) {
            if (!t->video_hblank && !t->video_vblank && px < 1024 && py < 1024) {
                u8* p = &pic[(py * 1024 + px) * 3]; p[0] = t->video_r; p[1] = t->video_g; p[2] = t->video_b; px++; maxx = std::max(maxx, px);
            }
            if (t->video_hblank && !hb) { if (px) { py++; maxy = std::max(maxy, py); } px = 0; }
            if (t->video_vblank && !vb) { if (maxy > 100) {
                shot = pic; sw = maxx; sh = maxy;
                if (++fields % 15 == 0) {               // a look at a long run, FILE.fNNNN
                    char n[16]; snprintf(n, sizeof n, ".f%04d", fields); FILE* o = fopen((std::string(ppm) + n).c_str(), "wb");
                    fprintf(o, "P6 %d %d 255\n", sw, sh); for (int y = 0; y < sh; y++) fwrite(&shot[y * 1024 * 3], 3, sw, o); fclose(o);
                }
            } py = maxx = maxy = 0; }
            hb = t->video_hblank; vb = t->video_vblank;
        }
        t->clk1x = t->clk93 = t->clk2x = t->clkvid = 0;
        t->eval();
    }
    if (ppm && sw) { f = fopen(ppm, "wb"); fprintf(f, "P6 %d %d 255\n", sw, sh); for (int y = 0; y < sh; y++) fwrite(&shot[y * 1024 * 3], 3, sw, f); fclose(f); }
    fprintf(stderr, "last on the bus: %.2f us %c %08x\n", last / 62.5, trw ? 'R' : 'W', ta);
    fprintf(stderr, "stopped at %.3f ms of the console's time\n", n1 / 62500.0);
    return until.empty() || stop ? 0 : 1;
}

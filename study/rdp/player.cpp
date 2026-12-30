// SPDX-License-Identifier: GPL-3.0-or-later
// Plays one frame's RDP commands, as study/rdp/record.c keeps them, on the console of
// rtl/gowin/n64_sys.v, and counts the ticks until the RDP's full sync. The console boots
// boot/hello.s first; then the frame's memory is put in the RDRAM and the RDP is started.
//   RDP=FRAME.rdp OUT=NAME sim hello.z64      P, clk1x's period (900/P MHz)
// Meanwhile the console shows the frame's own picture, 60 fields a second, and the HDMI port reads it back:
// VI=0 leaves out both, PIC=0 the HDMI port's. The DDR3 is as slow as rtl/ddr3/ddr3_ctl.v makes it, or
// answers LATE PCLK after a request. The RDP starts with a field's first line.
// With SHOW set it goes on for three fields more, until the port shows what was drawn: see shown.py.
// With CPU=TRACE.cpu, from cpu_trace.c, a CPU of CPUMHZ (70) asks for what the game's did while the RDP drew:
// it waits for each line it reads, 70 ns longer than the memory takes, and for its writes when 16 are waiting (CPUQ).
// A write to a line that waits joins it. They go out together, once 12 wait (CPUGO), 2 us have gone or a read wants
// one of the lines, no more than the queue holds and then not for 40 PCLK; other reads go before them.
// It begins with the RDP and never idles; the trace goes round.
// It leaves OUT.mem, the 8 MB and then the ninth bits, OUT.ppm, the picture, and OUT.hdmi.ppm, the port's.
// With OLD defined it is for the console whose ninth bits are in the DDR3.
#include "Vn64_sys.h"
#include "Vn64_sys___024root.h"
#ifndef OLD
#include "Vddr3_time.h"
#endif
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <string>
#include <vector>
typedef unsigned char u8; typedef unsigned short u16; typedef unsigned u32; typedef unsigned long long u64;

static std::vector<u32> cm; static std::vector<u8> mm; static u32 cimg, cwid; static int nframe_done = 0;
static u32 CB = 0x410000;
static bool loadrdp(const char* n) { FILE* f = fopen(n, "rb"); if (!f) return false; u32 h[2]; if (fread(h, 4, 2, f) != 2) return false; cm.resize(h[0]); mm.resize(8 << 20); size_t a = fread(cm.data(), 4, h[0], f), b = fread(mm.data(), 1, mm.size(), f); fclose(f);
    static const unsigned char len[64] = { 1,1,1,1,1,1,1,1, 4,6,12,14,12,14,20,22, 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1, 1,1,1,1,2,2,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1 };
    auto LEN = [&](u32 w) { return w >> 30 == 2 ? 16 : len[w >> 24 & 63] * 2; };            // a short triangle: study/rsp/setup.v
    u32 z = 0; for (size_t i = 0; i < cm.size(); i += LEN(cm[i])) { if ((cm[i] >> 24 & 63) == 0x3e) z = cm[i + 1] & 0xffffff; } for (size_t i = 0; i < cm.size(); i += LEN(cm[i])) if ((cm[i] >> 24 & 63) == 0x3f && (cm[i + 1] & 0xffffff) != z) { cimg = cm[i + 1] & 0xffffff; cwid = (cm[i] & 1023) + 1; } return a && b; }
template<class V> static void place(V& d) { for (size_t i = 0; i < mm.size(); i++) d[i] = mm[i ^ 3]; for (size_t i = 0; i < cm.size(); i++) for (int k = 0; k < 4; k++) d[CB + i * 4 + k] = cm[i] >> (24 - 8 * k); }
template<class V> static void shotp(V& d, const char* n) { FILE* o = fopen(n, "wb"); fprintf(o, "P6 %u 240 255\n", cwid); for (u32 i = 0; i < cwid * 240; i++) { u32 a = (cimg + i * 2) & 0xffffff; u32 v = d[a] << 8 | d[a + 1]; u8 p[3] = { u8((v >> 11) * 8), u8((v >> 6 & 31) * 8), u8((v >> 1 & 31) * 8) }; fwrite(p, 1, 3, o); } fclose(o); }
#define R(x) r->n64_sys__DOT__n64__DOT__irdp__DOT__##x
// the ninth bits: all set, or into a file, a word for each 32 bytes
template<class T, class V> static void nines(T* r, V& d, FILE* o) {
#ifdef OLD
    if (o) fwrite(&d[0x10000000], 1, 1 << 20, o); else memset(&d[0x10000000], 255, 1 << 20);
#else
    auto& m = r->n64_sys__DOT__chip__DOT__m;
    if (!o) for (int i = 0; i < 1 << 19; i++) m[i] = 0xffff;
    else for (u32 w = 0; w < 1 << 18; w++) for (int h = 0; h < 2; h++) { u16 v = m[(w >> 10) << 11 | (((w >> 8) ^ (w >> 10) ^ (w >> 12)) & 3) << 9 | (w & 255) << 1 | h]; fwrite(&v, 2, 1, o); }
#endif
}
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
    std::deque<u8> out; const char* RDPF = getenv("RDP"); if (!RDPF || !loadrdp(RDPF)) return 3; const u64 LIM = getenv("LIM") ? atol(getenv("LIM")) : 12000000; if (strstr(RDPF, "/pd")) CB = 0x670000; const u64 START = 300000; const u64 P = getenv("P") ? atoi(getenv("P")) : 20, EP = 12; const u64 LATE = getenv("LATE") ? atoi(getenv("LATE")) : 24; 
#ifdef OLD
    const bool REAL = false,
    #define CTLACT 0
#else
    const bool REAL = !getenv("LATE"),
    #define CTLACT ctl.n_act
#endif
        VI = !getenv("VI") || atoi(getenv("VI")), PIC = VI && (!getenv("PIC") || atoi(getenv("PIC"))); u64 nreq[3] = {}, act0 = 0; const char* OUT = getenv("OUT") ? getenv("OUT") : "frame";
    if (serial) {
        u32 sum = 0; for (u8 b : rom) sum += b;
        for (char c : std::string("N64R")) out.push_back(c);
        for (int i = 0; i < 4; i++) out.push_back(rom.size() >> 8 * i);
        for (int i = 0; i < 4; i++) out.push_back(sum >> 8 * i);
        for (u8 b : rom) out.push_back(b);
    } else memcpy(&ddr[0x11000000], rom.data(), rom.size());
    if (ask) out.push_back('?');
    // the CPU: `due`, its time, in the simulation's 900 to the us; it stands still while a read is out
    struct EV { u32 gap, a, ns; }; std::vector<EV> tr; if (const char* n = getenv("CPU")) { FILE* g = fopen(n, "rb"); if (!g) return perror(n), 2; EV e; while (fread(&e, 12, 1, g) == 1) tr.push_back(e); fclose(g); }
    const double CT = 900. / (getenv("CPUMHZ") ? atof(getenv("CPUMHZ")) : 70), CX = 0.035 * 900; size_t ci = 0; double due = 0, cq0 = 0; bool crd = false, cwait = false, con = false, cgo = false; u32 cadr = 0; size_t cgrp = 0; u64 cpause = 0; const size_t CQ = getenv("CPUQ") ? atoi(getenv("CPUQ")) : 16, CGO = getenv("CPUGO") ? atoi(getenv("CPUGO")) : 12; std::deque<std::pair<double, u32>> cw;
    u64 crn = 0, cwn = 0, cmg = 0; double clat = 0, cns = 0, cbeg = 0, cend = 0;
    struct R { u64 at; u32 a; }; std::deque<R> rd; u64 np = 0, ns = 0; int refresh = 0;
    int tb = 0, td = 0; u32 tw = 0; int bb = 0, bd = 0; u8 bv = 0; bool stop = false;
    t->rx = 1; t->prst = 1; t->x_ready = 0;
    // the video's clock: 773 pixels of 4 and 263 lines 60 times a second, 48.8 MHz; at the port 25 MHz
    const double VP = 900 / 48.79; double vnext = 0; bool vbw = true, sync = false; std::vector<u8> hp; bool hvs = true; int hframes = 0, vfields = 0;
#ifndef OLD
    Vddr3_time ctl; ctl.rst = 1;
    #define VR(x) r->n64_sys__DOT__n64__DOT__ivi__DOT__vi_##x
#endif
    #define M(x) (unsigned)r->n64_sys__DOT__mem__DOT__##x
    #define X(x) (unsigned)r->n64_sys__DOT__n64__DOT__imemorymux__DOT__##x
    long trace = getenv("TRACE") ? atol(getenv("TRACE")) : 0;
    for (u64 k = 0; !stop && k < us * 900; k++) {
        bool e1 = k % P == 0, e93 = e1, e2 = e1, ev = k >= vnext, eo = k % 36 == 9, es = k % 18 == 7, ep = k % EP == 4;
        if (!(e1 | e93 | e2 | ev | es | ep | eo)) continue; if (ev) vnext += VP;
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
        if (ev) { if (vbw && !t->vblank) sync = true, vfields++; vbw = t->vblank; }
#ifndef OLD
        t->pix = eo;
        if (eo) { if (t->o_de) { hp.push_back(t->o_rgb >> 16); hp.push_back(t->o_rgb >> 8); hp.push_back(t->o_rgb); }
            if (!t->o_vs && hvs) { if (hp.size() == 640 * 480 * 3) { hframes++; FILE* o = fopen((std::string(OUT) + ".hdmi.ppm").c_str(), "wb"); fprintf(o, "P6 640 480 255\n"); fwrite(hp.data(), 1, hp.size(), o); fclose(o); } hp.clear(); }
            hvs = t->o_vs; }
        if (ep && REAL) { ctl.v = t->x_valid; ctl.we = W; ctl.a = A; ctl.clk = 1; ctl.eval(); ctl.clk = 0; ctl.eval(); }
#endif
#ifndef OLD
        bool ut = ep && t->u_have && t->u_take, ug = ep && t->u_got;
#endif
        t->eval();
#ifndef OLD
        if (ep && !tr.empty()) {
            if (ut) { if (t->u_we) { cw.pop_front(); cgrp++; } else cwait = false; }
            if (ug) { crd = false; clat += k + CX - cq0; due = k + CX; }
            while (con && !crd) {                           // its events that are due
                double at = due + tr[ci].gap * CT; u32 l = tr[ci].a & 0x3ffff; if (at > k) break;
                auto in = cw.begin(); while (in != cw.end() && in->second != l) in++;
                if (tr[ci].a >> 31) {
                    if (in == cw.end()) { if (cw.size() >= CQ) { due = k - tr[ci].gap * CT; break; } cw.push_back({at + CX, l}); cwn++; } else cmg++;
                } else { crn++; crd = cwait = true; cq0 = at; cadr = l; }
                due = at; cns += ci ? tr[ci].ns - tr[ci - 1].ns : 0; if (++ci == tr.size()) ci = 0;
            }
            bool own = false; if (cwait) for (auto& w : cw) own |= w.second == cadr;
            if (cw.empty() || (cgrp >= CQ && !own)) { if (cgo) cpause = np + 40; cgo = false; cgrp = 0; }
            else if (own || (np >= cpause && (cw.size() >= CGO || k > cw.front().first + 1800))) cgo = true;
            if (cwait && !own && k >= cq0 + CX) t->u_have = 1, t->u_we = 0, t->u_adr = cadr;
            else { t->u_have = cgo && cw.front().first <= k; if (t->u_have) t->u_we = 1, t->u_adr = cw.front().second; }
        }
#endif
        if (e1 && !stop) { static int ph = 0; static u64 c = 0, c0 = 0, st[8]; c++;
static u64 H[8]; if (ph == 1 && R(irdp_raster__DOT__linestate) == 0) { static u64 Q[8][8][32]; Q[R(memstate)][R(irdp_raster__DOT__polystate)][R(irdp_command__DOT__state)]++; struct D { ~D() { for (int a = 0; a < 8; a++) for (int b = 0; b < 8; b++) for (int d = 0; d < 32; d++) if (Q[a][b][d]) printf("Q mem%d poly%d cmd%d %llu\n", a, b, d, Q[a][b][d]); } }; static D dd; }
if (ph == 1) { static u64 h[8]; static u32 lastc; H[R(irdp_raster__DOT__linestate)]++; h[R(irdp_raster__DOT__linestate)]++; if ((c - c0) % (getenv("EV") ? atoi(getenv("EV")) : 100000) == 0) { fprintf(stderr, "T %llu cur %x mem %u poly %u line", c - c0, (u32)R(dpc_current) & 0xffffff, R(memstate), R(irdp_raster__DOT__polystate)); for (auto& z : h) fprintf(stderr, " %llu", z), z = 0; fprintf(stderr, "\n"); } (void)lastc; }
            static u64 sd = 0; if (!sd && said.find("Done") != std::string::npos) sd = c + 30000; if (ph == 0 && sd && c == sd - 25000) { place(ddr);     // what games set for 320x240 or 640x240
#ifndef OLD
                if (VI) { VR(origin) = cimg; VR(width) = cwid; VR(ctrl_aa_mode) = 1; VR(h_sync_length) = 3093; VR(v_sync) = 525; VR(hsync_width) = 57; VR(vsync_width) = 5; VR(h_video_start) = 0x6c; VR(h_video_end) = 0x2ec;
                    VR(v_video_start) = 0x25; VR(v_video_end) = 0x1ff; VR(x_scale_factor) = cwid > 400 ? 0x400 : 0x200; VR(y_scale_factor) = 0x400; VR(ctrl_type) = 2; }
#endif
                sync = false; vfields = 0; }
            if (ph == 0 && sd && c >= sd && (sync ? vfields > (PIC ? 2 : 1) : c > sd + 1000000)) { memset(nreq, 0, sizeof nreq); con = !tr.empty(); due = cbeg = k;
#ifndef OLD
                act0 = ctl.n_act;
#endif
                fprintf(stderr, "start at %llu\n", c); place(ddr); nines(r, ddr, 0); R(dpc_current) = CB; R(dpc_end) = CB + cm.size() * 4; R(dpc_status_freeze) = 0; R(dpc_status_xbus_dmem_dma) = 0; R(dpc_status_start_gclk) = 1; R(dpc_status_dma_busy) = 1; ph = 1; c0 = c; }
            else if (ph == 1 && !R(dpc_status_start_gclk)) { if (con) { con = false; cend = k; printf("CPU %s reads %llu writes %llu joined %llu wait %.0f ns, %.0f%% of a real one\n", RDPF, crn, cwn, cmg, clat / crn / .9, cns / ((cend - cbeg) / .9) * 100); } if (REAL) printf("MEM %s writes %llu reads %llu rows %llu\n", RDPF, nreq[1], nreq[0], (u64)CTLACT - act0); printf("%s %llu ticks H %llu %llu %llu %llu %llu %llu %llu H\n", RDPF, c - c0, H[0], H[1], H[2], H[3], H[4], H[5], H[6]); fflush(stdout); ph = 2; c0 = c; }
            else if (ph == 2 && c - c0 > (getenv("SHOW") ? 2700000 : 3000)) { { FILE* o = fopen((std::string(OUT) + ".mem").c_str(), "wb"); fwrite(ddr.data(), 1, 8 << 20, o); nines(r, ddr, o); fclose(o); } shotp(ddr, (std::string(OUT) + ".ppm").c_str()); stop = true; }
            else if (ph == 1 && c - c0 > LIM) {  printf("%s stuck at %x\n", RDPF, (unsigned)R(dpc_current)); shotp(ddr, (std::string(OUT) + ".ppm").c_str()); stop = true; } }
        if (ep) {
            np++;
            if (np == 20) t->prst = 0;
#ifndef OLD
            if (np == 20) { ctl.rst = 0; r->n64_sys__DOT__pic_off = !PIC; }
#endif
            if (V) {
                u64 b = (u64)A * 32; if (b + 32 > ddr.size()) return fprintf(stderr, "past the memory: %llx\n", b), 1;
                nreq[W]++; if (W) { for (int i = 0; i < 32; i++) if (!(M >> i & 1)) ddr[b + i] = ((u8*)D)[i]; }
                else rd.push_back({np + LATE + (rand() % 8 == 0 ? 6 : 0), A});
            }
            if (np % 590 == 0) refresh = 34;
            if (refresh) refresh--;
            t->x_ready = !refresh;
            t->x_rvalid = 0;
#ifndef OLD
            if (REAL) t->x_ready = ctl.r;
            if (REAL ? ctl.dv : !rd.empty() && rd.front().at <= np) {
#else
            if (!rd.empty() && rd.front().at <= np) {
#endif
                t->x_rvalid = 1; memcpy(&t->x_rdata, &ddr[(u64)rd.front().a * 32], 32); rd.pop_front(); }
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
        if (Verilated::gotFinish()) { printf("stopped by a check\n"); return 4; }
        t->clk1x = t->clk93 = t->clk2x = t->clkvid = t->sys_clk = t->pclk = 0;
#ifndef OLD
        t->pix = 0;
#endif
        t->eval();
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

#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# snd_test.sh: n64_snd.v and rtl/hdmi/ on n64_pic.v's timing, and a receiver that takes the HDMI words apart. The picture must
# come out as it went in, 640 by 480 of 800 by 525; every packet's check bytes must fit; the samples must be those sent, in order,
# none lost, 48,000 a second by the receiver's own reckoning (N, CTS), and each on the line between the game's two. Three
# broken copies must be caught. HD=1: 1280 by 720 of 1650 by 750, whose sync is the other way up. There the wrong buffer is only four samples older, so always the same one is taken.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here" && git rev-parse --show-toplevel); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
d=$root/build/rdp/snd${HD:+_hd}; mkdir -p "$d"; cd "$d"
cat >top.sv <<'V'
module top (input logic clk, tick, input logic [15:0] l, r, input logic pix, input logic [23:0] rgb, output logic de, snd, output logic [15:0] left, right, output logic [29:0] w);
    logic hs, vs;
    n64_pic pic (.clk(clk), .hblank(1'b1), .vblank(1'b1), .ce(1'b0), .rgb(24'd0), .upper(1'b0), .pclk(1'b0), .prst(1'b1), .p_have(), .p_we(), .p_adr(), .p_sel(), .p_dat(), .p_take(1'b0), .p_got(1'b0), .p_data(256'd0),
        .pix(pix), .o_rgb(), .o_de(de), .o_hs(hs), .o_vs(vs));
    n64_snd s (.*);
    hdmi_sound tx (.clk_pixel(pix), .clk_pixel_x5(1'b0), .rgb(rgb), .de(de), .vs(vs), .left(left), .right(right), .snd(snd), .tmds(), .tmds_clock());
    assign w = {tx.transmitter.tmds_internal[2], tx.transmitter.tmds_internal[1], tx.transmitter.tmds_internal[0]};
endmodule
V
cat >tb.cpp <<'C'
#include "Vtop.h"
#include "verilated.h"
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <deque>
#include <vector>
#ifndef HD
#define HD 0
#endif
enum { WIDE = HD ? 1280 : 640, HIGH = HD ? 720 : 480, FRAME = HD ? 1650 * 750 : 800 * 525 };
typedef unsigned u32; typedef unsigned long long u64;
static int terc(u32 s) { static const u32 T[16] = {0b1010011100, 0b1001100011, 0b1011100100, 0b1011100010, 0b0101110001, 0b0100011110, 0b0110001110, 0b0100111100, 0b1011001100, 0b0100111001, 0b0110011100, 0b1011000110, 0b1010001110, 0b1001110001, 0b0101100011, 0b1011000011}; for (int i = 0; i < 16; i++) if (T[i] == s) return i; return -1; }
static int ctl(u32 s) { static const u32 T[4] = {0b1101010100, 0b0010101011, 0b0101010100, 0b1010101011}; for (int i = 0; i < 4; i++) if (T[i] == s) return i; return -1; }
static u32 tmds(u32 s) { u32 q = s & 255; if (s >> 9 & 1) q ^= 255; u32 d = q & 1; for (int i = 1; i < 8; i++) d |= ((q >> i ^ q >> (i - 1) ^ !(s >> 8 & 1)) & 1) << i; return d; }
static u32 bch(u64 v, int n) { u32 e = 0; for (int i = 0; i < n; i++) { bool b = (e ^ v >> i) & 1; e = e >> 1 ^ (b ? 0x83 : 0); } return e; }
int seed; long px = 0;
#define BAD(...) do { printf("seed %d, clock %ld: ", seed, px); printf(__VA_ARGS__); puts(""); return 1; } while (0)
int main(int, char** v) {
    seed = atoi(v[1]); srand(seed); auto* t = new Vtop; const double CLK = 1000 / 48.684, PIX = HD ? 1000 / 74.25 : 40; static const int R[] = {32006, 22050, 44100, 48000, 27000, 11025}; int per = lround(48684000. / R[seed % 6]);
    double tc = 0, tp = rand() % 13, now; int cnt = 0; long ns = 0; short a[2] = {0, 0}, b[2] = {0, 0}; double tick = -1e9; const double f0 = 100 + rand() % 7000, f1 = 50 + rand() % 3000; bool square = seed % 4 == 3;
    std::deque<u32> pix; std::deque<std::pair<short, short>> sent; u64 hash = seed; bool settled = false; double ask = -1, wantl = 0, tol = 0, wantr = 0, tolr = 0; bool have = false;
    int mode = 0, run = 0, line = 0, lines = 0, frames = 0, isl = 0, prev = 0, got = 0, acr = 0, info[3] = {0, 0, 0}, cts = 0, since = 0, vsd = 0; long lastv = 0, from = 0; u64 bits[5]; bool vs0 = true, started = false; int frame = -1;
    auto F = [&](double T, int c, double& tl) { double x = (T - tick) / (per * CLK); if (x > 1) x = 1; if (x < 0) x = 0; double s = b[c] - a[c]; tl = 3 + fabs(s) * 4 / per; return a[c] + s * x; };
    t->rgb = 0;
    while (px < (long)FRAME * 9) {
        bool c = tc <= tp; now = c ? tc : tp;
        if (c) {
            tc += CLK; if (t->tick) t->tick = 0; if (++cnt == per) { cnt = 0; t->tick = 1; }
            bool tk = t->tick; if (tk) { ns++; double x = ns / (48684000. / per); a[0] = b[0]; a[1] = b[1]; b[0] = square ? (sin(6.2832 * f0 * x) > 0 ? 32767 : -32768) : lround(32700 * sin(6.2832 * f0 * x)); b[1] = lround(20000 * sin(6.2832 * f1 * x) + rand() % 9000); t->l = b[0]; t->r = b[1]; tick = now; }
            t->clk = 1; t->eval(); t->clk = 0; t->eval(); continue;
        }
        tp += PIX; px++;
        if (t->de) { pix.push_back(t->rgb); }
        if (t->snd) { sent.push_back({(short)t->left, (short)t->right});
            if (have && ns > 4) { double e = fabs((short)t->left - wantl), e2 = fabs((short)t->right - wantr); if (e > tol || e2 > tolr) BAD("a sample is %d %d, not %.0f %.0f", (short)t->left, (short)t->right, wantl, wantr); }
            have = true; wantl = F(now - PIX + 2.5 * CLK, 0, tol); wantr = F(now - PIX + 2.5 * CLK, 1, tolr); }      // it was asked for a pixel ago
        t->pix = 1; t->eval(); t->pix = 0; t->eval();
        hash = hash * 6364136223846793005ull + 1442695040888963407ull; t->rgb = t->de ? hash >> 40 : 0; t->eval();
        // ---- the receiver
        u32 w[3] = {t->w & 1023u, t->w >> 10 & 1023u, t->w >> 20 & 1023u}; int k[3] = {ctl(w[0]), ctl(w[1]), ctl(w[2])}; since++;
        if (!started && (px < FRAME + 10000 || k[0] < 0 || k[1] < 0 || k[2] < 0)) continue;      // the transmitter is let go in the first picture
        if (mode == 2) {                        // a line of picture: as long as no control word comes
            if (run < WIDE) { u32 p = tmds(w[2]) << 16 | tmds(w[1]) << 8 | tmds(w[0]); if (frame >= 1) { if (pix.empty()) BAD("a pixel too many"); if (pix.front() != p) BAD("frame %d line %d pixel %d is %06x, not %06x", frame, lines, run, p, pix.front()); } if (!pix.empty()) pix.pop_front(); run++; continue; }
            if (k[0] < 0 || k[1] < 0 || k[2] < 0) BAD("a line that is too long"); mode = 0; lines++; prev = 0;
        }
        if (mode == 1) {                        // an island: guard, packets, guard
            int d[3] = {terc(w[0]), terc(w[1]), terc(w[2])};
            if (run < 2) { if (w[1] != 0b0100110011 || w[2] != 0b0100110011 || d[0] < 12) BAD("an island's guard is wrong"); run++; isl = 0; continue; }
            if (w[1] == 0b0100110011 && w[2] == 0b0100110011 && isl % 32 == 0) { if (run++ == 3) { mode = 0; prev = 0; } continue; }
            if (d[0] < 0 || d[1] < 0 || d[2] < 0) BAD("not an island's word");
            int i = isl++ % 32; if (!i) for (auto& q : bits) q = 0; bits[4] |= (u64)(d[0] >> 2 & 1) << i; for (int s = 0; s < 4; s++) bits[s] |= (u64)(d[1] >> s & 1) << 2 * i | (u64)(d[2] >> s & 1) << (2 * i + 1);
            if (i == 31) {
                u32 h = bits[4] & 0xffffff; if (bch(h, 24) != bits[4] >> 24) BAD("a header's check byte"); int ty = h & 255;
                if (ty) for (int s = 0; s < 4; s++) if (bch(bits[s] & 0xffffffffffffffull, 56) != bits[s] >> 56) BAD("a packet's check byte");
                if (ty == 1) { auto by = [&](int n) { return (int)(bits[0] >> 8 * n & 255); }; cts = (by(1) & 15) << 16 | by(2) << 8 | by(3); int n = (by(4) & 15) << 16 | by(5) << 8 | by(6); if (++acr > 3 && (n != 6144 || cts != (HD ? 74250 : 25000))) BAD("N %d CTS %d", n, cts); }
                else if (ty == 2) { for (int s = 0; s < 4; s++) if (h >> (8 + s) & 1) { short L = bits[s] >> 8, Rr = bits[s] >> 32; u32 top = bits[s] >> 48 & 255; for (int c2 = 0; c2 < 2; c2++) { u32 x = bits[s] >> 24 * c2 & 0xffffff; if ((__builtin_parity(x) ^ __builtin_parity(top >> 4 * c2 & 15))) BAD("a sample's parity"); }
                        if (!settled) { while (sent.size() && !(sent.front().first == L && sent.front().second == Rr)) sent.pop_front(); if (sent.empty()) { continue; } settled = got > 40; }
                        if (sent.empty() || sent.front().first != L || sent.front().second != Rr) BAD("sample %d came as %d %d, sent %d %d", got, L, Rr, sent.empty() ? 0 : sent.front().first, sent.empty() ? 0 : sent.front().second); sent.pop_front(); got++; } }
                else if (ty >= 0x82 && ty <= 0x84) { int sum = (h & 255) + (h >> 8 & 255) + (h >> 16 & 255); for (int s = 0; s < 4; s++) for (int n = 0; n < 7; n++) sum += bits[s] >> 8 * n & 255; if (sum & 255) BAD("InfoFrame %x's sum", ty); info[ty - 0x82]++; }
                else if (ty) BAD("a packet of kind %x", ty);
            }
            continue;
        }
        if (k[0] >= 0 && k[1] >= 0 && k[2] >= 0) {
            bool vs = (k[0] >> 1) ^ HD; if (vs0 && !vs) { if (started) { if (lines != HIGH) BAD("%d lines", lines); if (px - lastv != FRAME) BAD("a frame of %ld", px - lastv); frame++; } else { started = true; from = px; frame = 1; pix.clear(); } lines = 0; lastv = px; }
            vs0 = vs; prev = k[1] == 1 && k[2] == 0 ? prev > 0 ? prev + 1 : 1 : k[1] == 1 && k[2] == 1 ? prev < 0 ? prev - 1 : -1 : 0; continue; }
        if (prev >= 8) { if (w[0] != 0b1011001100 || w[1] != 0b0100110011 || w[2] != 0b1011001100) BAD("a line's guard is wrong"); if (++vsd == 2) { vsd = 0; mode = 2; run = 0; prev = 0; } continue; }
        if (prev <= -8) { mode = 1; run = 1; isl = 0; prev = 0; continue; }
        if (started) BAD("words without a preamble: %x %x %x after %d", w[0], w[1], w[2], prev);
    }
    double want = (px - from) * 48000. / (HD ? 74.25e6 : 25e6); if (fabs(got - want) > 12 || (int)sent.size() > 12) BAD("%d samples of %.0f, %zu on the way", got, want, sent.size());
    if (frame < 5 || acr < 5 || info[0] < 5 || info[2] < 5) BAD("frames %d, clock packets %d, InfoFrames %d %d", frame, acr, info[0], info[2]);
    printf("seed %d: %d frames right, %d samples right from %d a second, N 6144 CTS %d, InfoFrames %d %d %d\n", seed, frame, got, R[seed % 6], cts, info[0], info[1], info[2]); return 0;
}
C
H=$(ls "$root"/rtl/hdmi/*.sv)
mk() { verilator --cc --exe --build -j 4 --prefix Vtop --top-module top -O3 -Wno-fatal -Wno-lint -Wno-style --x-assign 0 --x-initial 0 --Mdir "obj_$1" ${HD:+-DHD} -CFLAGS "-O2 -march=native ${HD:+-DHD=1}" -o "$d/tb_$1" tb.cpp top.sv "$2" "$here/n64_pic.v" $3 >"build_$1.log" 2>&1 || { echo "$1 did not build"; grep -i -A3 error "build_$1.log" | head; exit 1; }; }
sed 's/START_X(2)/START_X(3)/' "$root/rtl/hdmi/hdmi_sound.sv" >shift.sv; sed 's/rem <= t;/rem <= t >> 1;/' "$here/n64_snd.v" >half.v; sed "s/audio_sample_word_buffer\[!sample_buffer_current\];/audio_sample_word_buffer[${HD:+0 \&} sample_buffer_current];/" "$root/rtl/hdmi/packet_picker.sv" >buffer.sv
for f in shift.sv:hdmi_sound.sv buffer.sv:packet_picker.sv; do cmp -s ${f%:*} "$root/rtl/hdmi/${f#*:}" && { echo "nothing was broken"; exit 1; }; done; cmp -s half.v "$here/n64_snd.v" && { echo "nothing was broken"; exit 1; }
p=; mk new "$here/n64_snd.v" "$H" & p+=" $!"; mk shift "$here/n64_snd.v" "${H/$root\/rtl\/hdmi\/hdmi_sound.sv/shift.sv}" & p+=" $!"; mk half half.v "$H" & p+=" $!"; mk buffer "$here/n64_snd.v" "${H/$root\/rtl\/hdmi\/packet_picker.sv/buffer.sv}" & p+=" $!"; for i in $p; do wait "$i"; done
bad=0; seq 12 | xargs -P 12 -I{} ./tb_new {} || bad=1
for m in shift half buffer; do if x=$(./tb_$m 1); then echo "BAD  $m was not noticed"; bad=1; elif [[ $x == "seed 1, clock"* ]]; then echo "ok   $m is caught: $x"; else echo "BAD  $m did not run"; bad=1; fi; done
[[ $bad == 0 ]] && echo PASS || { echo FAIL; exit 1; }

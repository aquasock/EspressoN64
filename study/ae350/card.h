// SPDX-License-Identifier: GPL-3.0-or-later
// An SD card for the simulated console (study/full/sim.cpp) and the side of the BL616 that tells n64_card.v where the game is.
// CARD=FILE[,WHAT]: FILE, which begins with "N64R", its size and sum, lies on the card in pieces, with other things between. The card
// is strict: a command with a wrong check, out of its order, or too early or too fast a clock ends the run. WHAT goes wrong:
//   late  the card's bits come as late as they may        crc   a bit of a block is wrong     dead  there is no card
//   old   its sectors are told by bytes                   stall it stops in a block           sum   the BL616's words come wrong
//   game  the game's own sum is wrong on the card         cut   the last piece is not told
// After "N64 card bad" or "N64 rom bad" the game goes over the serial port.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <map>
#include <string>
#include <vector>
struct Card {
    typedef unsigned char u8; typedef unsigned u32;
    struct Run { u32 first, count; };
    std::vector<u8> file; std::map<u32, u32> where; std::vector<Run> runs; std::string what; bool on = false;
    u8 cmd = 1, dat = 15, cmd_n = 1, dat_n = 15; bool was = false;
    std::deque<u8> co, dout; std::vector<u8> in; int ups = 0, tries = 0, gap = 0, st = 0, wide = 0, busy = 0, since = 1000, blocks = 0; bool app = false, reading = false; u32 at = 0; long reads = 0;
    static int crc7(const std::vector<u8>& b) { int c = 0; for (u8 x : b) { int f = (c >> 6 ^ x) & 1; c = c << 1 & 127; if (f) c ^= 9; } return c; }
    void fail(const char* s, int n = 0) { printf("CARD  %s %d\n", s, n); fflush(stdout); exit(1); }
    void open(const char* e) {
        std::string s = e; size_t c = s.find(','); if (c != s.npos) what = s.substr(c + 1); FILE* f = fopen(s.substr(0, c).c_str(), "rb"); if (!f) { perror("the card's file"); exit(2); }
        file.resize(64 << 20); file.resize(fread(file.data(), 1, file.size(), f)); fclose(f); on = true; if (what == "game") file[file.size() / 2] ^= 1;
        u32 n = (file.size() + 511) / 512, a = 1000; const u32 P[] = {1, 7, 40}; for (u32 i = 0, k = 0; i < n; k++) { u32 m = k < 3 ? P[k] : n; if (m > n - i) m = n - i; runs.push_back({a, m}); for (u32 j = 0; j < m; j++) where[a + j] = i + j; i += m; a += m + 3001; }
    }
    std::vector<u8> tell(unsigned k) { u32 w[2] = {runs[k].first, runs[k].count}; std::vector<u8> v = {'N', '6', '4', 'D'}; u8 s = 0; for (int i = 0; i < 8; i++) { u8 b = w[i / 4] >> 8 * (i % 4); v.push_back(b); s += b; } v.push_back(-s + (what == "sum")); return v; }
    void say(int n, u32 arg, bool r1 = true, bool ck = true) { std::vector<u8> b = {0, 0}; for (int i = 5; i >= 0; i--) b.push_back(n >> i & 1); for (int i = 31; i >= 0; i--) b.push_back(arg >> i & 1); int c = ck ? crc7(b) : 127; for (int i = 6; i >= 0; i--) b.push_back(c >> i & 1); b.push_back(1); co.insert(co.end(), 2 + rand() % 30, 1); co.insert(co.end(), b.begin(), b.end()); }
    void block() {
        u8 b[512]; auto i = where.find(at); for (int k = 0; k < 512; k++) b[k] = i == where.end() || i->second * 512 + k >= file.size() ? rand() : file[i->second * 512 + k]; at++; blocks++; reads++;
        dout.insert(dout.end(), 2 + rand() % 200, 15); dout.push_back(0); int c[4] = {}; auto nib = [&](int v) { dout.push_back(v); for (int l = 0; l < 4; l++) { int f = (c[l] >> 15 ^ v >> l) & 1; c[l] = c[l] << 1 & 0xffff; if (f) c[l] ^= 0x1021; } };
        for (int k = 0; k < 512; k++) { nib(b[k] >> 4); nib(b[k] & 15); } for (int k = 15; k >= 0; k--) dout.push_back((c[0] >> k & 1) | (c[1] >> k & 1) << 1 | (c[2] >> k & 1) << 2 | (c[3] >> k & 1) << 3); dout.push_back(15);
        if (what == "crc" && reads == 5) dout[dout.size() - 600] ^= 4; if (what == "stall" && reads == 5) { dout.resize(dout.size() - 700); reading = false; }
    }
    void command() {
        std::vector<u8> h(in.begin(), in.begin() + 40); int c = 0, n = 0; for (int i = 40; i < 47; i++) c = c << 1 | in[i]; u32 a = 0; for (int i = 2; i < 8; i++) n = n << 1 | in[i]; for (int i = 8; i < 40; i++) a = a << 1 | in[i];
        if (!in[1] || !in[47] || c != crc7(h)) fail("a command's check is wrong, or its bits", n); bool acmd = app; app = false; if (ups < 74) fail("too few clocks before the first command", ups);
        switch (n) {
        case 0: st = 0; wide = 0; reading = false; dout.clear(); return;
        case 8: if (a != 0x1aa) fail("CMD8 with", a); say(8, a); return;
        case 55: if (st >= 2 && a != 0x12340000) fail("CMD55 for another card"); app = true; say(55, 0x120); return;
        case 41: if (!acmd || !(a >> 30 & 1)) fail("CMD41 as it should not be"); { bool up = ++tries > 3; if (up) st = 1; say(63, up ? what == "old" ? 0x80ff8000u : 0xc0ff8000u : 0x00ff8000u, false, false); } return;
        case 2: if (st != 1) fail("CMD2 in state", st); co.insert(co.end(), 5, 1); co.push_back(0); co.push_back(0); for (int i = 0; i < 133; i++) co.push_back(rand() & 1); co.push_back(1); return;
        case 3: if (st != 1) fail("CMD3 in state", st); st = 2; say(3, 0x12340500); return;
        case 7: if (st != 2 || a != 0x12340000) fail("CMD7 in state", st); st = 3; busy = 50; say(7, 0x700); return;
        case 6: if (!acmd || st != 3 || a != 2) fail("ACMD6 in state", st); wide = 1; say(6, 0x920); return;
        case 18: if (st != 3 || !wide || reading) fail("CMD18 in state", st); at = a; blocks = 0; reading = true; say(18, 0x900); return;
        case 12: if (!reading) fail("CMD12 without a read"); reading = false; gap = 2; busy = 40; say(12, 0xb00); return;
        default: fail("a command that is not to come:", n);
        }
    }
    // at the serial port's clock, 50 MHz, after it
    void tick(bool ck, bool o, bool oe) {
        if (what != "late") cmd = cmd_n, dat = dat_n;
        if (what == "dead") { cmd = 1; dat = 15; was = ck; return; }
        since++;
        if (ck && !was) {
            if (st < 3 && since < 125) fail("the clock is too fast, a period of", since); since = 0; ups++;
            bool b = oe ? o : 1; if (oe && !co.empty()) fail("both speak");
            if (!in.empty() || !b) in.push_back(b); if (in.size() == 48) { command(); in.clear(); }
        }
        if (!ck && was) {
            cmd_n = co.empty() ? 1 : co.front(); if (!co.empty()) co.pop_front();
            if (gap && !--gap) dout.clear(); if (reading && dout.empty()) block();
            dat_n = !dout.empty() ? dout.front() : busy && !reading && st == 3 ? (busy--, 14) : 15; if (!dout.empty()) dout.pop_front();
        }
        if (what == "late" ) { static u8 c1 = 1, d1 = 15; cmd = c1; dat = d1; c1 = cmd_n; d1 = dat_n; }
        was = ck;
    }
};

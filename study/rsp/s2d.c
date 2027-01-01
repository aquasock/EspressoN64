// SPDX-License-Identifier: GPL-2.0-only
// S2DEX's two background commands, strip by strip as the N64's own program loads and draws them.
// From GLideN64, src/uCodes/S2DEX.cpp (BgRectCopyStripped and BgRect1CycStripped), https://github.com/gonetz/GLideN64 at
// a04081ad6a966a9413bea63a55f502e0dc98bb18, by Sergey Lipskiy (gonetz) and GLideN64's contributors, GNU General Public License
// version 2. Changed for EspressoN64 in December 2026: C instead of C++, the words go to a real RDP with the waits it needs,
// the numbers that stood in the RSP's memory are variables, and the list may be handed on between two strips.
#include "s2d.h"
#define HI(v) ((uint16_t)((v) >> 16))
#define LO(v) ((uint16_t)(v))
#define OUT(a, b) do { s->emit(a); s->emit(b); } while (0)
#define LOADTILE 0xfff4
#define LOADSYNC OUT(0xe6000000, 0)
#define PIPESYNC OUT(0xe7000000, 0)
#define TILESYNC OUT(0xe8000000, 0)
struct bg { uint16_t imageX, imageW, frameW, imageY, imageH, frameH, load, pal, flip; int16_t frameX, frameY; uint32_t image; unsigned fmt, siz; };
static struct bg read_bg(const struct s2d* s, uint32_t a) {
    uint32_t w[7]; for (int i = 0; i < 7; i++) w[i] = s->word(a + 4 * i);
    return (struct bg){ .imageX = HI(w[0]), .imageW = LO(w[0]), .frameX = (int16_t)HI(w[1]), .frameW = LO(w[1]), .imageY = HI(w[2]), .imageH = LO(w[2]), .frameY = (int16_t)HI(w[3]), .frameH = LO(w[3]),
        .image = s->phys(w[4]), .load = HI(w[5]), .fmt = w[5] >> 8 & 7, .siz = w[5] & 3, .pal = HI(w[6]), .flip = LO(w[6]) };
}
static int max(int a, int b) { return a > b ? a : b; }
static int min(int a, int b) { return a < b ? a : b; }

void s2d_copy(const struct s2d* s, uint32_t at) {
    struct bg b = read_bg(s, at); uint32_t w7 = s->word(at + 28), w8 = s->word(at + 32), w9 = s->word(at + 36);
    const uint16_t tmemW = HI(w7), tmemH = LO(w7), loadSH = HI(w8), loadTH = LO(w8), sizeW = HI(w9), size = LO(w9); const int tile = b.load == LOADTILE;
    // what of the frame is to be seen, in quarters of a pixel
    int16_t Aw = max(0, b.frameX + b.frameW - s->x1);
    int16_t Bw = min(0, b.frameX - s->x0), Cw = b.frameW + Bw - Aw; if (Cw <= 0) return;
    int16_t Dw = (((b.imageX * 0x2000) >> 16) & 0xfffc) - Bw, Ew = b.frameX - Bw;
    int16_t Ah = max(0, b.frameY + b.frameH - s->y1), Bh = min(0, b.frameY - s->y0), Ch = b.frameH + Bh - Ah; if (Ch <= 0) return;
    int16_t Dh = (((b.imageY * 0x2000) >> 16) & 0xfffc) - Bh, Eh = b.frameY - Bh;
    int16_t F = Dh - b.imageH, G = F >= 0 ? F : Dh, H = b.flip ? Dw + Aw : Dw;
    const uint32_t J = (uint32_t)tmemW << 9;
    PIPESYNC; OUT(0xf5100000 | (tile ? J : 0), 0x27000000); OUT(0xf2000000, 0); OUT(0xf5000000 | (b.fmt << 2 | b.siz) << 19 | J, (uint32_t)b.pal << 20 | 0x0007c1f0);
    static const uint16_t sizes[4][3] = { { 0x3f, 0x800, 0x1000 }, { 0x1f, 0x1000, 0x2000 }, { 0xf, 0x2000, 0x4000 }, { 7, 0x4000, 0x8000 } };
    const uint16_t N0 = sizes[b.siz][0], N1 = sizes[b.siz][1], N2 = sizes[b.siz][2];
    G = (G * 0x4000) >> 16;
    const uint16_t O = (N0 & H) + Cw, Q = ((uint32_t)N2 * O) >> 16; const uint32_t P = ((N1 * H) >> 16) + sizeW * G;
    const uint32_t R = b.flip ? (uint32_t)((1 - O) * 8) << 16 : (uint32_t)((N0 & H) * 8) << 16;
    uint32_t S = ((P >> 1) << 3) + b.image, T0 = (uint32_t)(Ew & 0xfff) << 12; const uint32_t T2 = (uint32_t)((Ew + Cw - 1) & 0xfff) << 12;
    uint16_t A3 = (N1 * H) >> 16, T1 = Eh; int16_t AT = Ch, U = (b.imageH & 0xfffc) - (G << 2);
    const uint32_t Y = 0xfd100000 | (((uint32_t)sizeW << 1) - 1), X = ((uint32_t)(tile ? (Q << 2) - s->old : loadSH) | 0x7000) << 12;
    if (U <= 0) return;
    if (A3 > 0) U -= 4;
    if (U > AT) U = AT;
    AT -= U;
    for (int pass = 0; pass < 2; pass++) {              // once down the picture, and on from its top if the frame goes on
        if (U > 0) {
            uint32_t Z = s->old && tile ? (uint32_t)size << 16 | loadSH : size, AA = X | loadTH; uint16_t S5 = tmemH;
            do {
                U -= S5;
                if (U < 0) { Z += sizeW * U; S5 += U; AA = tile ? X | (S5 - 1) : ((Z - 2) | 0xe000) << 11 | loadTH; }
                const uint16_t BB = T1 + S5 - 1;
                s->rest(); LOADSYNC; OUT(Y, S); OUT(tile ? 0xf4000000 : 0xf3000000, AA); PIPESYNC; OUT(0xe4000000 | T2 | (BB & 0xfff), T0 | (T1 & 0xfff)); OUT(R, 0x10000400); PIPESYNC;
                T1 = BB + 1; S += Z;
            } while (U > 0);
            if (AT <= 0) return;
        }
        if (A3 > 0) {                                   // the line whose right part is at the picture's top
            A3 >>= 1; s->rest();
            LOADSYNC; OUT(Y, S); OUT(0xf5100000, 0x06000000); OUT(0xf3000000, 0x06000000 | (((((sizeW >> 1) - A3) << 2) - 1) << 12)); PIPESYNC;
            OUT(Y, b.image); OUT(0xf5100000 | (uint16_t)((sizeW >> 1) - A3), 0x06000000); OUT(0xf3000000, 0x06000000 | (((A3 << 2) - 1) << 12)); PIPESYNC;
            OUT(0xe4000000 | T2 | (T1 & 0xfff), T0 | (T1 & 0xfff)); OUT(R, 0x10000400); PIPESYNC;
            T1 += 4; AT -= 4; if (AT <= 0) return;
        }
        S = b.image + (A3 << 3); U = AT; AT = 0;
    }
}

// the rows from `row` of the tile, `rows` of them, from the address
static void load(const struct s2d* s, uint32_t settile, uint32_t image, uint32_t from, int tmem, int width, int rows) {
    TILESYNC; OUT(settile | (uint32_t)tmem, 0x27000000); OUT(image, from); LOADSYNC; OUT(0xf4000000, (uint32_t)(width + 0x6ff) << 16 | ((rows << 2) - 1));
}
// 2^31 / x as the RSP's VRCPL has it, from a table of 512 entries and a little too small: the strips' heights hang on that
static uint32_t rcp(uint32_t x) {
    if (!x) return 0x7fffffff; const int z = __builtin_clz(x); const uint32_t i = x << z >> 22 & 0x1ff;
    const uint32_t t = i ? (uint32_t)(((1ull << 34) / (i | 0x200) + 1) >> 8) & 0xffff : 0xffff; return (0x10000 | t) << 14 >> (31 - z);
}
void s2d_1cyc(const struct s2d* s, uint32_t at) {
    struct bg b = read_bg(s, at); const uint32_t w7 = s->word(at + 28); const uint16_t scaleW = HI(w7), scaleH = LO(w7); int32_t orig = s->word(at + 32); const int flip = b.flip & 1;
    if (!scaleW || !scaleH) return;
    const uint32_t upW = (rcp((int16_t)scaleW) >> 5) + 1, upH = (rcp((int16_t)scaleH) >> 5) + 1;      // how much larger it is drawn, 16.16
    int16_t Aw = b.frameW - ((((int64_t)upW * b.imageW >> 16) - 1) & 0xfffc); if (Aw < 0) Aw = 0; if (flip) b.frameX += Aw;
    int16_t Bw = max(0, s->x0 - b.frameX), Cw = max(0, b.frameX + b.frameW - s->x1 - Aw); if ((int16_t)b.frameW - Aw - Bw - Cw <= 0) return;
    const uint16_t left = b.frameX + Bw, right = b.frameX + b.frameW - Aw - Cw;
    int16_t Ah = b.frameH - ((((int64_t)upH * b.imageH >> 16) - 1) & 0xfffc); if (Ah < 0) Ah = 0;
    int16_t Bh = max(0, s->y0 - b.frameY), Ch = max(0, b.frameY + b.frameH - s->y1 - Ah); if ((int16_t)b.frameH - Ah - Bh - Ch <= 0) return;
    uint16_t y = ((b.frameY + Bh) * 0x4000) >> 16; int32_t lines = (int16_t)(((b.frameH - Ah - Bh - Ch) * 0x4000) >> 16);
    // where in the picture it begins
    const uint16_t Fw = b.imageW << 3, Fh = b.imageH << 3; if (!Fw || !Fh) return; const int seen = b.frameW - Aw - Bw - Cw; if (flip) Bw = Cw;
    int16_t Gw = ((scaleW * Bw * 0x200) >> 16) + b.imageX, Gh = ((scaleH * Bh * 0x200) >> 16) + b.imageY;
    while (Gw - Fw >= 0) { Gw -= Fw; Gh += 0x20; orig += 0x20; }
    while (Gh - Fh >= 0) { Gh -= Fh; orig -= Fh; }
    const int32_t I = ((int32_t)Gh - orig) << 5; const int16_t J = (scaleW * seen) >> 7;
    const int round = J + Gw + 0xb >= Fw, K = s->mode >> 3 & 1;
    static const uint16_t room[6] = { 0x400, 0x400, 0x200, 0x400, 0x400, 0 }, mask[4] = { 0x1ff, 0xff, 0x7f, 0x3f }, mul[4] = { 0x80, 0x100, 0x200, 0x400 };
    uint16_t N = ((b.frameW * scaleW) >> 7) + (K << 5); if (N >= Fw) N = Fw;
    const int width = ((uint32_t)((N + mask[b.siz]) * mul[b.siz]) >> 16) + 1;         // in TMEM's words
    uint16_t Q = (b.fmt < 6 ? room[b.fmt] : 0) * (uint64_t)rcp(width) >> 32; Q -= K; if (!Q) return;  // rows that one load brings
    const int32_t step = (uint64_t)(Q << 10) * upH >> 16; if (!step) return;
    const int32_t S0 = (int32_t)((int64_t)I * upH >> 16) & 0xfffffc00; int16_t V = (int16_t)((((int64_t)S0 * rcp(step) >> 16) * 2) >> 16);
    if (step * (V + 1) <= S0) V++;
    const int32_t W = step * V; uint32_t DD = step - S0 + W;
    const uint32_t C1 = ((uint32_t)((S0 - (W & 0xfffffc00)) * 0x40) >> 16) * scaleH; const uint16_t D1 = (C1 * 0x40) >> 16; const int16_t E1 = Q - D1; uint16_t frac = ((uint32_t)(LO(C1) << 11) >> 16) & 0x1f;
    int16_t A2 = (uint32_t)Q * V + D1 + ((orig << 11) >> 16); const uint16_t B2 = b.imageH >> 2; A2 = A2 < 0 ? A2 + B2 : A2 - B2 >= 0 ? A2 - B2 : A2;
    const int16_t C2 = (((int32_t)Gw * mul[b.siz]) >> 16) << 3, D2 = (((int32_t)Fw * mul[b.siz]) >> 16) << 3;
    uint32_t from = A2 * D2 + C2 + b.image; int16_t H2 = Gw & mask[b.siz]; if (flip) H2 = -(H2 + J);
    const uint32_t image = 0xfd100000 | ((D2 >> 1) - 1), settile = 0xf5100000 | (uint32_t)width << 9;
    PIPESYNC; OUT(settile, 0x27000000); OUT((settile & 0xff00ffff) | (b.fmt << 5 | b.siz << 3) << 16, (uint32_t)b.pal << 20 | 0x0007c1f0); OUT(0xf2000000, 0);
    int left_rows = B2 - A2, rows = E1; uint32_t skip = E1 * D2;
#define ROUND do { from = b.image + C2 + D2 * -left_rows; left_rows += B2; } while (0)
    for (int guard = 0; guard < 4000; guard++) {
        int n = DD >> 10;
        if (n <= 0) { left_rows -= rows; if (left_rows > 0) from += skip; else ROUND; }
        else {
            lines -= n; DD &= 0x3ff;
            if (lines < 0) { rows += ((scaleH * lines) >> 10) + 1; n += lines; if (rows > Q) rows = Q; }
            const uint16_t end = y + n; const int want = rows + K, have = left_rows - round; s->rest();
            if (have >= want) { OUT(image, from); LOADSYNC; OUT(0xf4000000, (uint32_t)(width + 0x6ff) << 16 | ((want << 2) - 1)); left_rows -= rows; from += skip; }
            else {
                int over = want - left_rows;            // what goes on at the picture's top
                if (over > 0) { int t = left_rows; uint32_t a = b.image + C2; if (t & 1) { t--; over++; a -= D2; } load(s, settile, image, a, t * width, width, over); }
                if (round) {                            // the row whose right part is at the next one's start
                    int t = have, r = have & 1; uint32_t a = b.image; if (r) { t--; a -= D2; }
                    const uint32_t c = from + t * D2; const int part = (uint16_t)(D2 - C2) >> 3, base = t * width;
                    load(s, settile, image, a, base + part, width - part, r + 1); load(s, settile, image, c, base, part, r + 1);
                }
                left_rows -= rows;
                if (have <= 0) OUT(settile, 0x27000000); else load(s, settile, image, from, 0, width, have);
                if (left_rows > 0) from += skip; else ROUND;
            }
            PIPESYNC; OUT(0xe4000000 | (uint32_t)(right & 0xfff) << 12 | ((end << 2) & 0xfff), (uint32_t)(left & 0xfff) << 12 | ((y << 2) & 0xfff)); OUT((uint32_t)(uint16_t)H2 << 16 | frac, (uint32_t)scaleW << 16 | scaleH); PIPESYNC;
            if (lines <= 0) return;
            y = end;
        }
        DD += step; rows = Q; skip = Q * D2; frac = 0;
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
// 56 words in hexadecimal, white on blue, on a picture of 16-bit points in the N64's memory: 14 rows of 4
#pragma once
#include <stdint.h>
static uint16_t glyph(uint32_t d) {                     // 3 by 5 points
    switch (d) { case 0: return 0x7b6f; case 1: return 0x2c97; case 2: return 0x73e7; case 3: return 0x73cf; case 4: return 0x5bc9; case 5: return 0x79cf; case 6: return 0x79ef; case 7: return 0x7249;
        case 8: return 0x7bef; case 9: return 0x7bcf; case 10: return 0x7bed; case 11: return 0x6bae; case 12: return 0x7927; case 13: return 0x6b6e; case 14: return 0x79e7; } return 0x79e4;
}
static void hexpage(volatile uint16_t* m, int wide, const uint32_t* w) {
    for (int i = 0; i < wide * 236; i++) m[i] = 0x1500;  // 0015: blue
    for (int i = 0; i < 56; i++) for (int k = 0; k < 8; k++) { uint32_t g = glyph(w[i] >> (28 - 4 * k) & 15);
        for (int y = 0; y < 10; y++) for (int x = 0; x < 6; x++) if (g >> (14 - y / 2 * 3 - x / 2) & 1) m[(12 + i / 4 * 15 + y) * wide + 16 + i % 4 * 72 + k * 8 + x] = 0xffff; }
}

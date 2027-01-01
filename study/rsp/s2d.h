// SPDX-License-Identifier: GPL-2.0-or-later
// The backgrounds of the N64's 2D graphics program, S2DEX, as the RDP's commands (s2d.c).
#pragma once
#include <stdint.h>
struct s2d {
    uint32_t (*word)(uint32_t at);      // the N64's memory, a word as the N64 reads it
    uint32_t (*phys)(uint32_t at);      // an address with its segment
    void (*emit)(uint32_t v);           // a word for the RDP
    void (*rest)(void);                 // between two strips: the list may be handed on
    int x0, y0, x1, y1;                 // the scissor, in quarters of a pixel
    uint32_t mode;                      // OBJ_RENDERMODE
    int old;                            // 2.05 and 1.07, which count a loaded tile's width one lower than newer ones
};
void s2d_copy(const struct s2d* s, uint32_t bg);        // BG_COPY
void s2d_1cyc(const struct s2d* s, uint32_t bg);        // BG_1CYC

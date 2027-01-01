// SPDX-License-Identifier: GPL-2.0-or-later
// The N64's 2D graphics program, S2DEX, its backgrounds and its sprites, as the RDP's commands (s2d.c).
#pragma once
#include <stdint.h>
struct s2d {
    uint32_t (*word)(uint32_t at);      // the N64's memory, a word as the N64 reads it
    uint32_t (*phys)(uint32_t at);      // an address with its segment
    void (*emit)(uint32_t v);           // a word for the RDP
    void (*rest)(void);                 // between two strips: the list may be handed on
    int x0, y0, x1, y1;                 // the scissor, in quarters of a pixel
    uint32_t mode;                      // OBJ_RENDERMODE
    int late;                           // from 1.07 on a loaded tile's width is counted one lower
    int32_t m[4]; int16_t x, y; uint16_t bw, bh;        // the sprites' matrix, A to D in 16.16, where it puts them and its scale
    uint32_t held[4];                   // what the game says of the textures it has loaded
    int copy;                           // the modes say that whole words are copied
    int tile;                           // the last sprite's: 0 and 2 by turns, so that none waits for the one before
};
struct s2d_corner { int16_t x, y, s, t; };              // in quarters of a pixel, in 32nds of a texel
void s2d_copy(const struct s2d* s, uint32_t bg);        // BG_COPY
void s2d_1cyc(const struct s2d* s, uint32_t bg);        // BG_1CYC
void s2d_reset(struct s2d* s);                          // as a list starts
void s2d_matrix(struct s2d* s, uint32_t at, int whole); // OBJ_MOVEMEM: all of it, or the place and the scale
void s2d_load(struct s2d* s, uint32_t texture);         // OBJ_LOADTXTR
void s2d_rect(struct s2d* s, uint32_t sprite, int moved);          // OBJ_RECTANGLE, or _R, which goes by the matrix's place and scale
int s2d_sprite(struct s2d* s, uint32_t sprite, struct s2d_corner c[4]);   // OBJ_SPRITE: its texture, and its corners: left and right above, left and right below; 0 if all is off the screen

// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>
struct geo_count { unsigned cmd, vtx, lit, tri, culled, rejected, clipped, drawn, rect, words; double px1, px2, pxfill, pxcopy, pxz; };
extern struct geo_count geo_n;
extern int geo_kind, geo_nolight;           // 0 F3D, 1 F3DEX, 2 F3DEX2, 3 Perfect Dark's; Conker's lighting is its own
unsigned geo_list(uint8_t *rdram, uint32_t list, uint32_t *out, unsigned words);
extern void (*geo_draw)(const float *a, const float *b, const float *c);

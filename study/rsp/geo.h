// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>
struct geo_count { unsigned cmd, vtx, lit, tri, culled, rejected, clipped, drawn, rect, words; double px1, px2, pxfill, pxcopy, pxz; };
extern struct geo_count geo_n;
extern int geo_kind, geo_nolight;           // 0 F3D, 1 F3DEX, 2 F3DEX2, 3 Perfect Dark's; Conker's lighting is its own
extern int geo_near;                        // what is nearer than the near plane is cut away; not by the programs with NoN in their names
unsigned geo_list(uint8_t *rdram, uint32_t list, uint32_t *out, unsigned words);
// between two commands, once the list has reached geo_mark: geo_send takes what there is and says where to go on
extern uint32_t *geo_mark, *(*geo_send)(uint32_t *o);
extern void (*geo_poll)(uint32_t *o);       // if set, called every 32 commands: something else may be done meanwhile
extern uint32_t geo_image[4];               // the last few colour images
extern void (*geo_draw)(const float *a, const float *b, const float *c);

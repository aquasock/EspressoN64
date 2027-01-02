// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once
#include <stdint.h>
struct geo_count { unsigned cmd, vtx, lit, tri, culled, rejected, clipped, drawn, rect, words; double px1, px2, pxfill, pxcopy, pxz; };
extern struct geo_count geo_n;
extern int geo_kind, geo_nolight;           // 0 F3D, 1 F3DEX, 2 F3DEX2, 3 Perfect Dark's; Conker's lighting is its own; 4 S2DEX2, 5 S2DEX
extern int geo_near;                        // what is nearer than the near plane is cut away; not by the programs with NoN in their names
extern int geo_byw;                         // Zelda's program: how near something is goes by W
extern int geo_204;                         // F3DEX2 2.04H: it lays the second kind of reflection on wrongly, and so do we
extern int geo_points;                      // lights that stand somewhere: 1 Acclaim's, 2 Conker's, 3 Conker's with normals
extern int geo_rare;                        // F3D as Rare changed it: 1 Diddy Kong Racing's, 2 Jet Force Gemini's and Mickey's Speedway USA's
extern int geo_106;                         // S2DEX before 1.07
extern int geo_early;                       // F3DEX before 1.0: no corners changed and no list left for another by distance, but shapes of four corners
extern int geo_five;                        // F3D as Wave Race 64 and Shadows of the Empire have it: corners counted in fives, more of them, always shaded from corner to corner, and b1 to b5 other commands
void geo_tell(uint32_t digits);              // five digits into the corner of the next 150 pictures
extern uint32_t geo_missed[8];              // the first commands that were passed over and would show: 1, the program, the command, its index, a byte each
void geo_skipped(int index);                // a whole list was: ff and this
extern int (*geo_program)(uint32_t text, uint32_t data);     // which of them is there, when a list goes on with another; less than 0: none that is known
unsigned geo_list(uint8_t *rdram, uint32_t list, uint32_t *out, unsigned words);
// between two commands, once the list has reached geo_mark: geo_send takes what there is and says where to go on
extern uint32_t *geo_mark, *(*geo_send)(uint32_t *o);
extern void (*geo_poll)(uint32_t *o);       // if set, called every 32 commands: something else may be done meanwhile
extern uint32_t geo_image[4];               // the last few colour images
extern void (*geo_draw)(const float *a, const float *b, const float *c);

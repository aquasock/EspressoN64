// SPDX-License-Identifier: GPL-3.0-or-later
// count KIND:NAME:FILE...: what each geometry job holds, for console.py. gcc -O2 -w -DCOUNT count.c geo.c
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "geo.h"
int main(int n, char** v) { static uint8_t s[0x801000]; static uint32_t o[65536];
 for (int i = 1; i < n; i++) { int k = atoi(strtok(v[i], ":")); char* m = strtok(0, ":"); if (k < 0) continue; FILE* f = fopen(strtok(0, ":"), "rb"); fread(s, 1, sizeof s, f); fclose(f); memset(&geo_n, 0, sizeof geo_n); geo_kind = k; geo_list(s, *(uint32_t*)(s + 0x800ff0), o, 65536);
 printf("%s %u %u %u %u %u %u %u\n", m, geo_n.cmd, geo_n.vtx, geo_n.lit, geo_n.tri, geo_n.drawn, geo_n.clipped, geo_n.words); } }

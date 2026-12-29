#pragma once
#include <stdint.h>
struct prof { uint64_t ins, ld, st, ldst8, fp, br, mul, div, i64, cop0, imiss, dmiss, i2, d2, io; };
extern struct prof prof __attribute__((visibility("default")));
void prof_ins(uint32_t pc, uint32_t op);
void prof_data(uint32_t phys, int wr, uint32_t mask);

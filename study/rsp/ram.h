// SPDX-License-Identifier: GPL-2.0-or-later
// The N64's memory for the sound code (port.py), its high byte first. On the AE350 (ram_save in study/ae350/rsp.c) nothing is
// written but the bytes asked for, as the N64's CPU may have others of the same cache line in use; a part of a line waits till the
// task's end (study/ae350/aside.h), and ram_kept says where a read has to ask for it.
#pragma once
#include <string.h>
#ifdef __riscv
#include "a25.h"
static inline uint32_t ram_swap(uint32_t v) { A25_BSWAP32(v); return v; }
#else
static inline uint32_t ram_swap(uint32_t v) { return __builtin_bswap32(v); }
#endif
#if defined __riscv || defined ASIDE                                           // ASIDE: the same on the PC, for port_test.sh
void ram_save(uint32_t a, const void* from, unsigned n);                        // bytes as they stand in the memory
#define RAM_SAVE(h, a, p, n) ram_save(a, p, n)
extern uint32_t ram_kept[32]; void ram_load(uint32_t a, void* to, unsigned n);
#define RAM_KEPT(a) __builtin_expect(ram_kept[((a) & 0xffffff) >> 10 & 31] >> (((a) & 0xffffff) >> 5 & 31) & 1, 0)
#else
#define RAM_KEPT(a) 0
#define ram_load(a, to, n) (void)0
#define RAM_SAVE(h, a, p, n) memcpy((h)->dram + (a), p, n)
#endif
typedef uint32_t __attribute__((may_alias)) ram_word; typedef uint16_t __attribute__((may_alias)) ram_half;        // the callers' arrays are of other types
static inline uint16_t ram_swap16(uint16_t v) { return v >> 8 | v << 8; }
static inline uint32_t* ram_at(struct hle_t* h, uint32_t a) { return (uint32_t*)(h->dram + (a & 0xffffff)); }
static inline uint8_t ram_get8(struct hle_t* h, uint32_t a) { if (RAM_KEPT(a)) { uint8_t v; ram_load(a & 0xffffff, &v, 1); return v; } return h->dram[a & 0xffffff]; }
static inline uint16_t ram_get16(struct hle_t* h, uint32_t a) { if (RAM_KEPT(a)) { uint16_t v; ram_load(a & 0xfffffe, &v, 2); return ram_swap16(v); } return ram_swap16(*(ram_half*)(h->dram + (a & 0xfffffe))); }
static inline uint32_t ram_get32(struct hle_t* h, uint32_t a) { if (RAM_KEPT(a)) { uint32_t v; ram_load(a & 0xfffffc, &v, 4); return ram_swap(v); } return ram_swap(*(ram_word*)(h->dram + (a & 0xfffffc))); }
static inline void ram_put8(struct hle_t* h, uint32_t a, uint8_t v) { RAM_SAVE(h, a & 0xffffff, &v, 1); }
static inline void ram_put16(struct hle_t* h, uint32_t a, uint16_t v) { v = ram_swap16(v); RAM_SAVE(h, a & 0xfffffe, &v, 2); }
static inline void ram_put32(struct hle_t* h, uint32_t a, uint32_t v) { v = ram_swap(v); RAM_SAVE(h, a & 0xfffffc, &v, 4); }
static inline void dram_load_u8(struct hle_t* h, uint8_t* d, uint32_t a, size_t n) { while (n--) *d++ = ram_get8(h, a++); }
static inline void dram_load_u16(struct hle_t* h, uint16_t* to, uint32_t a, size_t n) { ram_half* d = (ram_half*)to; for (; n--; a += 2) *d++ = ram_get16(h, a); }
static inline void dram_load_u32(struct hle_t* h, uint32_t* to, uint32_t a, size_t n) { ram_word* d = (ram_word*)to; for (; n--; a += 4) *d++ = ram_get32(h, a); }
static inline void dram_store_u8(struct hle_t* h, const uint8_t* s, uint32_t a, size_t n) { RAM_SAVE(h, a & 0xffffff, s, n); }
static inline void dram_store_u16(struct hle_t* h, const uint16_t* from, uint32_t a, size_t n) {
    const ram_half* s = (const ram_half*)from; uint16_t t[64]; while (n) { size_t k = n < 64 ? n : 64; for (size_t i = 0; i < k; i++) t[i] = ram_swap16(s[i]); RAM_SAVE(h, a & 0xfffffe, t, 2 * k); s += k; a += 2 * k; n -= k; }
}
static inline void dram_store_u32(struct hle_t* h, const uint32_t* from, uint32_t a, size_t n) {
    const ram_word* s = (const ram_word*)from; uint32_t t[64]; while (n) { size_t k = n < 64 ? n : 64; for (size_t i = 0; i < k; i++) t[i] = ram_swap(s[i]); RAM_SAVE(h, a & 0xfffffc, t, 4 * k); s += k; a += 4 * k; n -= k; }
}

#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""port.py SRC OUT: mupen64plus-rsp-hle's sources for the AE350 in the console. They take the N64's memory for words in the
processor's own order; there the high byte stands first, and what the N64's CPU has in the same cache line as a result must
not be written back. So every access to that memory goes through ram.h; DMEM and the sound code's buffers stay as they are."""
import os
import re
import sys

src, out = sys.argv[1:]
FILES = "alist alist_audio alist_naudio alist_nead audio cicx105 hle hvqm jpeg memory mp3 musyx re2".split()


def access(s):
    """*dram_uN(hle, X) = Y; and *dram_uN(hle, X), X with brackets of its own."""
    while True:
        m = re.search(r"\*\s*dram_u(8|16|32)\s*\(hle, ", s)
        if not m:
            return s
        i, d = m.end(), 1
        while d:
            d += {"(": 1, ")": -1}.get(s[i], 0)
            i += 1
        x, rest = s[m.end():i - 1], s[i:]
        w = re.match(r"\s*=(?!=)\s*([^;]*);", rest)
        s = s[:m.start()] + (f"ram_put{m[1]}(hle, {x}, {w[1]});" + rest[w.end():] if w else f"ram_get{m[1]}(hle, {x})" + rest)


def change(name, s, *pairs):
    for a, b, n in pairs:
        if s.count(a) != n:
            sys.exit(f"{name}: {a!r} stands {s.count(a)} times, not {n}: another version than ca44fa3?")
        s = s.replace(a, b)
    return s


os.makedirs(out, exist_ok=True)
for f in os.listdir(src):
    if f.endswith(".h") and f != "memory.h":
        open(f"{out}/{f}", "w").write(open(f"{src}/{f}").read())
h = open(f"{src}/memory.h").read()
i = h.index("/* convenient functions DRAM access */")
open(f"{out}/memory.h", "w").write(h[:i] + '#include "ram.h"\n#endif\n')
for f in FILES:
    s = access(open(f"{src}/{f}.c").read())
    if f == "alist":
        s = change(f, s, ("w1 = *(alist++);", "w1 = ram_swap(*(alist++));", 1), ("w2 = *(alist++);", "w2 = ram_swap(*(alist++));", 1),
                   ("= dram_u32(hle, *dmem_u32(hle, TASK_DATA_PTR));", "= ram_at(hle, *dmem_u32(hle, TASK_DATA_PTR));", 1),
                   ("memcpy(hle->alist_buffer + dmem, hle->dram + address, count);", "dram_load_u32(hle, (uint32_t*)(hle->alist_buffer + dmem), address, count >> 2);", 1),
                   ("memcpy(hle->dram + address, hle->alist_buffer + dmem, count);", "dram_store_u32(hle, (uint32_t*)(hle->alist_buffer + dmem), address, count >> 2);", 1),
                   ("memcpy((uint8_t *)save_buffer, (hle->dram + address), sizeof(save_buffer));", "dram_load_u32(hle, (uint32_t*)save_buffer, address, sizeof(save_buffer) >> 2);", 1),
                   ("memcpy(hle->dram + address, (uint8_t *)save_buffer, sizeof(save_buffer));", "dram_store_u32(hle, (uint32_t*)save_buffer, address, sizeof(save_buffer) >> 2);", 1),
                   ("memcpy((uint8_t *)save_buffer, (hle->dram + address), 80);", "dram_load_u32(hle, (uint32_t*)save_buffer, address, 20);", 1),
                   ("memcpy((uint8_t *)save_buffer, hle->dram + address, 80);", "dram_load_u32(hle, (uint32_t*)save_buffer, address, 20);", 1),
                   ("memcpy(hle->dram + address, (uint8_t *)save_buffer, 80);", "dram_store_u32(hle, (uint32_t*)save_buffer, address, 20);", 2),
                   ("int16_t* const lutt6 = (int16_t*)(hle->dram + lut_address[0]);", "int16_t lutt6[8], lutt5[8], first[8];", 1),
                   ("    int16_t* const lutt5 = (int16_t*)(hle->dram + lut_address[1]);\n", "", 1),
                   ("int16_t* in1 = (int16_t*)(hle->dram + address);", "int16_t* in1 = first;", 1),
                   ("        lutt5[x] = lutt6[x] = v;\n    }\n", "        lutt5[x] = lutt6[x] = v;\n    }\n    dram_store_u32(hle, (uint32_t*)lutt6, lut_address[0], 4); dram_store_u32(hle, (uint32_t*)lutt5, lut_address[1], 4);\n", 1),
                   ("    for (x = 0; x < 8; ++x) {\n        int32_t v = (lutt5[x]", "    dram_load_u32(hle, (uint32_t*)lutt6, lut_address[0], 4); dram_load_u32(hle, (uint32_t*)lutt5, lut_address[1], 4);\n"
                    "    dram_load_u32(hle, (uint32_t*)first, address, 4);\n    for (x = 0; x < 8; ++x) {\n        int32_t v = (lutt5[x]", 1),
                   ("memcpy(hle->dram + address, in2 - 8, 16);", "dram_store_u32(hle, (uint32_t*)(in2 - 8), address, 4);", 1))
    elif f == "mp3":
        s = change(f, s, ("memcpy(hle->mp3_buffer + 0xCE8, hle->dram + readPtr, 8);", "dram_load_u32(hle, (uint32_t*)(hle->mp3_buffer + 0xCE8), readPtr, 2);", 1),
                   ("memcpy(hle->mp3_buffer + 0xCF0, hle->dram + readPtr, 0x180);", "dram_load_u32(hle, (uint32_t*)(hle->mp3_buffer + 0xCF0), readPtr, 0x60);", 1),
                   ("memcpy(hle->dram + writePtr, hle->mp3_buffer + 0xe70, 0x180);", "dram_store_u32(hle, (uint32_t*)(hle->mp3_buffer + 0xe70), writePtr, 0x60);", 1))
    elif f == "musyx":
        s = change(f, s, ("dst  = dram_u32(hle, output_ptr);", "uint32_t both[SUBFRAME_SIZE]; dst = both;", 1), ("dst = dram_u32(hle, output_ptr);", "uint32_t both[SUBFRAME_SIZE]; dst = both;", 1))
        s, n = re.subn(r"(        \*\(dst\+\+\) = \(l << 16\) \| r;\n    \}\n)", r"\1    dram_store_u32(hle, both, output_ptr, SUBFRAME_SIZE);\n", s)
        assert n == 2
    elif f == "cicx105":                                 # IMEM is kept as words in the processor's order
        s = change(f, s, ('#include "hle_internal.h"', '#include "hle_internal.h"\n#include "memory.h"', 1), ("unsigned char *dst = hle->dram + 0x2fb1f0;", "uint32_t dst = 0x2fb1f0;", 1), ("memcpy(hle->imem + 0x120, hle->dram + 0x1e8, 0x1f0);", "dram_load_u32(hle, (uint32_t*)(hle->imem + 0x120), 0x1e8, 0x7c);", 1),
                   ("memcpy(dst, src, 8);", "dram_store_u32(hle, (uint32_t*)src, dst, 2);", 1))
    elif f == "hvqm":
        s = change(f, s, ("*(int8_t*)dram_u8(hle, arg.info)", "(int8_t)ram_get8(hle, arg.info)", 1))
    elif f == "hle":
        s = change(f, s, ("(void*)dram_u32(hle, ", "(void*)ram_at(hle, ", s.count("(void*)dram_u32(hle, ")))
        i = s.index("#ifdef ENABLE_TASK_DUMP\nstatic void dump_unknown_task(struct hle_t* hle, unsigned int uc_start)\n{")
        s = s[:i] + "/* the dumps are left out */\n"
    left = [x for x in re.findall(r".*(?:hle->dram\b|\bdram_u(?:8|16|32)\().*", s) if "= dram;" not in x]
    if left:
        sys.exit(f"{f}: still reaches the memory by itself: {left}")
    open(f"{out}/{f}.c", "w").write(s)

#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""test.py TEXT: what boot/ae350_test.s printed, for people. Ends with PASS or FAIL.

On the board: study/ae350/test.sh build/ae350_test.z64, then tools/run_test.py --rom build/ae350_test.z64 FILE.core TEXT."""
import re
import sys

text = open(sys.argv[1], "rb").read().decode("latin1")
m = re.search(r"(good|dead|word|intr|stat)((?: +[0-9a-f]{8}){18})", text)
if not m:
    sys.exit("FAIL  the N64's CPU has printed nothing of the test")
count, group, steps, wrong, where, got, want, window, miss, out, spin, cache, hart, fault, flush, hit, draw, dma = (int(x, 16) for x in m[2].split())
NAMES = {1: "the N64's words in DMEM and IMEM", 2: "the memory", 3: "DMEM", 4: "the RSP's DMA", 5: "the semaphore", 6: "the RDP's drawing", 40: "the times", 0: "none"}
name = lambda g: NAMES.get(g, NAMES.get(g - 16, "?")) + (", with its caches on" if 16 < g < 40 else "")
print({"good": "the N64's CPU saw it start and end", "dead": "the N64's CPU waited three seconds for nothing", "word": "the RSP stopped, but the word in the memory is not right",
       "intr": "no interrupt came with the end", "stat": "the RSP's status is not right"}[m[1]])
if steps == 0:
    print(f"the AE350's program left no results; it was at: {name(group)}")
else:
    print(f"{steps} checks, {wrong} wrong; caches {cache:x}, marchid {hart:x}")
    if fault:
        print(f"a trap, cause {fault >> 28}, at {fault & 0xfffffff | 0x50000000:08x}, value {got:08x}")
    elif wrong:
        print(f"the first: check {where & 0xffff}, in {name(where >> 16)}: {got:08x}, not {want:08x}")
if spin and count:
    mhz = spin / (count / 46.875)                   # Count goes at the console's clock
    print(f"the AE350's core at {mhz:.0f} MHz, if the console is at 46.875")
    ns = 1000 / mhz
    print(f"a read of the window {window * ns:.0f} ns, a line from the memory {miss * ns:.0f} ns, a word from the cache {hit / 256:.1f} cycles, an empty flush {flush * ns / 1000:.1f} us,")
    print(f"16 KiB written and flushed {out * ns / 1000:.1f} us, 512 bytes of the RSP's DMA {dma * ns / 1000:.1f} us, a rectangle of 32 by 8 {draw * ns / 1000:.1f} us")
ok = m[1] == "good" and steps == 1598 and not wrong
print("PASS" if ok else "FAIL")
sys.exit(not ok)

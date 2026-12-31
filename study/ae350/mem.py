#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""mem.py TEXT...: what mem.c found, as boot/ae350_speed.s printed it."""
import re
import sys

bad = False
for name in sys.argv[1:]:
    m = re.search(r"(good|dead)((?: +[0-9a-f]{8})+)", open(name, "rb").read().decode("latin1"))
    if not m or m[1] == "dead":
        print(f"{name}: FAIL  {'no results' if not m else 'the AE350 did not end in time'}")
        bad = True
        continue
    r = [int(x, 16) for x in m[2].split()][4:]
    ok = not r[4] and not r[5] and not r[16] and r[3]
    bad |= not ok
    print(f"{name}: {'PASS' if ok else 'FAIL'}  {r[0]} s, {r[1] / 1024:.0f} MB read, {r[2] / 1024:.0f} MB copied, {r[21] / 1e6:.1f} million lines emptied, {r[22]} lists drawn, {r[23] / 1e3:.1f} million single words changed; {r[4]} reads wrong, {r[5]} words wrong in the memory"
          + ("" if r[3] else "; the planted byte was not found") + (f"; TRAP {r[18]:x} at {r[17]:08x}, {r[20]:08x}" if r[16] else ""))
    if r[7]:
        print(f"  {r[7]} bytes wrong, {r[6]} of them the byte 8 before; by lane {r[8:16]}")
        for i in range(12):
            q = r[24 + 8 * i:32 + 8 * i]
            if q[0]:
                print("  at {:08x} read {:08x} right {:08x} again {:08x} 8 before {:08x} round {}".format(*q[:6]))
sys.exit(bad)

#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""ddr3_line.py TEXTFILE [LINES]: what rtl/gowin/ddr3_say.v said, in words."""
import re
import sys

lines = re.findall(r"DDR3 ([0-9a-f]{176})", open(sys.argv[1], "rb").read().decode("latin1"))
want = int(sys.argv[2]) if len(sys.argv) > 2 else 6
print(len(lines), "lines")
for x in lines[::max(1, len(lines) // want)] + lines[-1:]:
    a, d, b = x[:56], x[56:120], x[120:]
    f, w = int(a[:2], 16), int(a[10:12], 16)
    lanes = [int(b[12 + 6 * i:18 + 6 * i], 16) for i in range(4)][::-1]
    print(f"pll {f >> 7} dll {f >> 6 & 1} up {f >> 5 & 1} | training: tries {f >> 2 & 3} done {f >> 1 & 1} error {a[3]} step {int(a[4:6], 16)} "
          f"centred {a[8]} locked {a[9]} write d{w >> 3 & 7} b{w & 7} {int(a[12:20], 16) / 5e7:.1f} s lanes {a[20:28]} rot {a[28:32]} "
          f"windows {a[32:40]} | {'runs' if int(b[0], 16) & 8 else 'waits'} test state {b[1]} error {b[2]} passes {int(b[3], 16)} "
          f"read {int(b[4:12], 16)} wrong {lanes} at {b[36:44]} | multipliers {'wrong' if int(b[54], 16) & 4 else 'right' if int(b[54], 16) & 8 else '?'} read offset {b[55]}")
    if f & 2 and int(a[3], 16):
        for l in range(4):      # the search's trials: right, only the data wrong, and the nearest of those
            c, m, w, g = (int(d[16 * (3 - l) + 4 * i:][:4], 16) for i in range(4))
            print(f"    lane {l}: {g} trials right, {w} with only the data wrong, at best {m} of {c} reads")

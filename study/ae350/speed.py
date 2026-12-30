#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""speed.py TEXT [BOARD.txt]: what boot/ae350_speed.s printed: how long the geometry of each job of speed.sh takes the AE350 in the
console. BOARD.txt: study/rsp/run.py's times of the same jobs under EspressoOS, to compare with."""
import re
import sys

text = open(sys.argv[1], "rb").read().decode("latin1")
m = re.search(r"(good|dead)((?: +[0-9a-f]{8})+)", text)
if not m or m[1] == "dead":
    sys.exit("FAIL  " + ("no results" if not m else "the AE350 did not end in time"))
w = [int(x, 16) for x in m[2].split()]
n, dsp, stuck, state = w[0], w[1], w[2] & 255, w[2] >> 8
r = [w[4 + 8 * i:12 + 8 * i] for i in range(n)]
old = {}
if len(sys.argv) > 2:
    for a in re.finditer(r"(\S+) p1 (\d+) cycles", open(sys.argv[2]).read()):
        old[a[1]] = int(a[2])
print(f"{n} jobs; SWAP8 and SWAP16 {'work' if dsp & 1 else 'trap' if dsp & 2 else f'give {w[3]:08x}'}" + (f"; the RDP did not end after job {stuck}, busy runs stop there: its status {state:03x}, at {w[3]:06x}" if stuck else ""))
names = [x for x in old if "gfx" in x] if len(old) >= n else []
print("job           shifts   DSP | busy: shifts  DSP  (ms; * the RDP ended before)" + ("   to EspressoOS's" if names else ""))
tot, worst, bad, ratio = [0] * 4, 0, 0, []
for i, x in enumerate(r):
    name = names[i] if len(names) == n else "".join(chr(x[7] >> s & 255) for s in (0, 8, 16, 24)).strip("\0")
    ran = [k for k in range(4) if x[k]]
    bad += sum(not x[5] >> k & 1 for k in ran)
    ms = ["  -  " if not x[k] else f"{x[k] / 750e3:5.2f}{'*' if k > 1 and not x[5] >> (4 + k) & 1 else ' '}" for k in range(4)]
    best = [x[k] for k in (3, 2) if x[k]] or [x[k] for k in (1, 0) if x[k]]
    line = f"{name:12} {ms[0]} {ms[1]} |     {ms[2]} {ms[3]}"
    if names:
        ratio.append(best[0] / old[names[i]])
        line += f"   {ratio[-1]:.2f}"
    print(line)
    for k in range(4):
        tot[k] += x[k]
print("together, ms:", " ".join(f"{t / 750e3:.1f}" for t in tot))
if ratio:
    print(f"busy, the quicker way, to the time under EspressoOS: {sum(ratio) / n:.2f} on average, {min(ratio):.2f} to {max(ratio):.2f}")
print("FAIL  results not the PC's: %d" % bad if bad or not n else "PASS  every result is the PC's")
sys.exit(bool(bad or not n))

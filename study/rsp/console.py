# SPDX-License-Identifier: GPL-3.0-or-later
"""console.py CAPTURES CNT: what build/rsp/board.txt means for the console, whose DDR3 is slower and busier than EspressoTang's.
A job's cycles are split by exts_perf's counters into work and waits (a bus clock is 10 cycles). Then, for every frame of the
captures, the share of the AE350's time that its geometry and sound take:
  board    as measured with the HDMI picture on
  console  every wait stretched by WAIT / the wait of a miss on the board, but at least by CLOCK
  worst    a line missed waits WAIT; a line fetched ahead half of it, the most that two lines ahead can leave
and in the last two the hand-over: the cache written back before and after, twice as slow, and 20 us for the rest."""
import re
import sys

import numpy as np
from scipy.optimize import nnls

here = __file__.rsplit("/", 1)[0]
WAIT = 0.750        # us: the longest mean wait of the CPU's reads in study/rdp's frames with all traffic, 682 ns, and 70 for the bridge
CLOCK = 100 / 78.1  # the two controllers' clocks
CYC = 750.0         # cycles in a us
J = {}
for m in re.finditer(r"(\S+) p(\d) (\d+) cycles flush (\d+) miss (\d+) ahead (\d+) wait (\d+) busy (\d+) same", open(here + "/../../build/rsp/board.txt").read()):
    J[m[1], int(m[2])] = [int(x) for x in m.groups()[2:]]
names = [n for n, p in J if p == 1]
T = {k: {} for k in ("board", "console", "worst")}
share, per, pic = [], [], []
for n in names:
    c, fl, miss, ahead, wait, busy = J[n, 1]
    each = wait * 10 / CYC / miss
    share.append(busy * 10 / c); per.append(each); pic.append(c / J[n, 0][0])
    hand = 4 * fl + 20 * CYC
    T["board"][n] = c
    T["console"][n] = c + busy * 10 * (max(WAIT / each, CLOCK) - 1) + hand
    T["worst"][n] = c - wait * 10 + (busy - wait) * 10 * (WAIT / each - 1) + (miss + ahead / 2) * WAIT * CYC + hand
print(f"{len(names)} jobs; waiting for memory {np.mean(share) * 100:.0f}% of the time, at most {max(share) * 100:.0f}%; a miss waits {np.mean(per) * 1000:.0f} ns, "
      f"{min(per) * 1000:.0f} to {max(per) * 1000:.0f}; the picture costs {np.mean(pic) * 100 - 100:.1f}%, at most {max(pic) * 100 - 100:.1f}")
for k in ("console", "worst"):
    for t in ("gfx", "aud"):
        r = [T[k][n] / T["board"][n] for n in names if t in n]
        print(f"{k}: {t} takes {np.mean(r):.2f} times as long as on the board, at most {max(r):.2f}")
c = [x.split() for x in open(sys.argv[2])]
A = np.array([[float(y) for y in x[1:7]] + [1] for x in c])
V = 12.5e6
print(f"{'':8}" + "".join(f"| {k:>8}: mean  p99 worst >80% >100% " for k in T) + "| frames")
total = {k: [0, 0] for k in T}; count = 0
for g in "sm64 mk64 sf64 oot ge bk pd conker".split():
    for m in "01":
        r = np.genfromtxt(f"{sys.argv[1]}/{g}{m}", delimiter=",", names=True)
        na = np.diff(np.concatenate([[0], r["aun"]])); i = np.flatnonzero(r["dl"] > 0); i = i[r["tri"][i] > 200]
        line = f"{g + m:8}"
        for k in T:
            y = np.array([T[k][x[0]] for x in c]); w = 1 / y; q, _ = nnls(A * w[:, None], y * w)
            aud = max(T[k][f"{g}{m}.aud0"], T[k][f"{g}{m}.aud1"])
            gc = sum(r[a] * b for a, b in zip(("cmd", "vtx", "lit", "tri", "drawn", "clip"), q)) + q[6] * r["dl"]
            lo = np.array([(gc[a:b].sum() + na[a:b].sum() * aud) / ((b - a) * V) * 100 for a, b in zip(i[:-1], i[1:]) if b - a <= 8])
            total[k][0] += (lo > 80).sum(); total[k][1] += (lo > 100).sum()
            line += f"| {'':8}  {lo.mean():4.0f} {np.percentile(lo, 99):4.0f} {lo.max():5.0f} {(lo > 80).sum():4} {(lo > 100).sum():5} "
        count += len(lo); print(line + f"| {len(lo)}")
print(f"of {count} frames over 80% and over 100%:", {k: tuple(int(x) for x in v) for k, v in total.items()})

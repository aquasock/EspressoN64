# SPDX-License-Identifier: GPL-3.0-or-later
# compare.py: ticks and milliseconds of what play.sh ran, and the bytes and ninth-bit words in which new
# differs from old. A frame drawn with the RDP's noise differs from one memory delay to the next.
import os
from pathlib import Path
B = Path(__file__).resolve().parents[2] / "build/rdp"; MHZ = {"old": 45, "new": 45, "mister": 62.5}; T = {}
for k in MHZ:
    if (B / k / "ticks.txt").exists():
        T[k] = {l.split()[0]: int(l.split()[1]) for l in open(B / k / "ticks.txt") if "ticks" in l}
print("frame    " + "".join(f"{k + ' ms':>12}" for k in T) + "   bytes, ninth-bit words that differ")
for f in sorted(set().union(*T.values())):
    row = "".join(f"{T[k][f] / MHZ[k] / 1e3:12.1f}" if f in T[k] else f"{'-':>12}" for k in T)
    a, b = (B / k / (f + ".mem") for k in ("old", "new")); d = ""
    if a.exists() and b.exists():
        a, b = a.read_bytes(), b.read_bytes(); n = 8 << 20
        if a == b: d = "none"
        else: d = f"{sum(x != y for x, y in zip(a[:n], b[:n]))}, {sum(a[i:i+4] != b[i:i+4] for i in range(n, len(a), 4))}"
    print(f"{f:9}{row}   {d}")

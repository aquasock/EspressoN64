# SPDX-License-Identifier: GPL-3.0-or-later
"""path.py DUMP CLOCK N STA.py: the N slowest different paths of a clock, cell by cell with each wire's delay, by the walk of that sta.py."""
import sys, runpy, re, io, contextlib
src = re.sub(r"(?m)^(if __name__.*\n\s+main\(\)|main\(\)|sys\.exit\(main\(\)\))\s*$", "", open(sys.argv[4]).read()).replace("    bad = 0\n    print(\"from", "    globals().update(E=ends, INTO=into, ARR=arrive, KIND=kind)\n    bad = 0\n    print(\"from",1)
argv, sys.argv = sys.argv, ["sta", sys.argv[1], "1"]
g = {"__name__": "x"}; exec(src, g)
with contextlib.redirect_stdout(io.StringIO()):
    try: g["main"]()
    except SystemExit: pass
seen = set(); k = argv[2]
sh = lambda c: re.sub(r"^n64\.n64\.icpu\.iport\.", "", c)[:70]
for s, c, p, _, m in sorted(g["E"][k, k]):
    key = re.sub(r"\d+", "#", re.split(r"_(?:DFF|LUT|ALU|MUX|D_|Q_)", c)[0])
    if key in seen: continue
    seen.add(key)
    if len(seen) > int(argv[3]): break
    out = [sh(c) + "." + p]; c1, p1, d = g["INTO"][c][p]
    while True:
        out.append(f"  {sh(c1)}.{p1} [{d:.2f}]"); i = g["ARR"](c1, p1)[m][1]
        if i is None: break
        c1, p1, d = g["INTO"][c1][i]
    print(f"--- {s:.2f}"); print("\n".join(out))

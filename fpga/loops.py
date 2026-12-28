#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""loops.py NETLIST.json TOP: list combinational feedback in a mapped netlist; fails if there is any."""
import json, sys, collections
m = json.load(open(sys.argv[1]))["modules"][sys.argv[2]]
name = {}
for n, v in m["netnames"].items():
    for i, b in enumerate(v["bits"]): name.setdefault(b, f"{n}[{i}]")
src = collections.defaultdict(list)
for c, v in m["cells"].items():
    if not v["type"].startswith(("LUT", "MUX2", "ALU", "RAM16", "MULT")): continue
    if v["type"].startswith("MULT") and "CLK" in str(v["connections"].get("CLK")): continue
    k, d = v["connections"], v["port_directions"]
    ins = [b for p in k if d[p] == "input" and p not in ("CLK", "DI", "WAD", "WRE", "CE", "RESET") for b in k[p] if isinstance(b, int)]
    for p in k:
        if d[p] == "output":
            for b in k[p]: src[b] += ins
# Tarjan's components, without recursion
idx, low, on, st, n, bad = {}, {}, set(), [], 0, []
for r in list(src):
    if r in idx: continue
    w = [(r, iter(src[r]))]; idx[r] = low[r] = n; n += 1; st.append(r); on.add(r)
    while w:
        v, it = w[-1]
        for u in it:
            if u not in src: continue
            if u not in idx:
                idx[u] = low[u] = n; n += 1; st.append(u); on.add(u); w.append((u, iter(src[u]))); break
            if u in on: low[v] = min(low[v], idx[u])
        else:
            w.pop()
            if w: low[w[-1][0]] = min(low[w[-1][0]], low[v])
            if low[v] == idx[v]:
                g = []
                while True:
                    u = st.pop(); on.discard(u); g.append(u)
                    if u == v: break
                if len(g) > 1 or v in src[v]: bad.append(g)
for g in bad[:40]: print(len(g), sorted(name.get(b, "?") for b in g)[:3])
print(len(bad), "loops"); sys.exit(bool(bad))

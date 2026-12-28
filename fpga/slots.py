#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""slots.py NETLIST.json TOP: the logic slots a netlist needs, by part.

A GW5A flip-flop shares a slot only with the LUT or ALU that drives it (nextpnr's
slice_valid), so one fed by anything else takes a slot of its own, and a RAM16SDP4
keeps flip-flops out of its whole cell: eight slots. nextpnr's utilisation counts
neither. The GW5AST-138 has 138,240.
"""
import collections, json, sys
cells = json.load(open(sys.argv[1]))["modules"][sys.argv[2]]["cells"]
drv, part = {}, collections.defaultdict(collections.Counter)
for n, c in cells.items():
    t = c["type"]
    if t.startswith("LUT"): drv[c["connections"]["F"][0]] = n
    if t == "ALU" and c["connections"]["SUM"]: drv[c["connections"]["SUM"][0]] = n
used = set()
def name(n):
    p = n.split(".")
    return ".".join(p[:3] if p[:2] == ["n64", "n64"] and len(p) > 3 else p[:2] if len(p) > 2 else p[:1])[:34]
for n, c in cells.items():
    t, g = c["type"], part[name(n)]
    if t.startswith("LUT"): g["lut"] += 1
    elif t == "ALU": g["alu"] += 1
    elif t.startswith("RAM16"): g["ram"] += 8
    elif t.startswith("DFF"):
        d = drv.get(c["connections"]["D"][0])
        if d is None or d in used: g["lone ff"] += 1
        else: used.add(d)
tot = collections.Counter()
for g in part.values(): tot.update(g)
print("all", dict(tot), sum(tot.values()), f"{sum(tot.values()) / 1382.4:.0f}%")
for n, g in sorted(part.items(), key=lambda x: -sum(x[1].values()))[:int(sys.argv[3]) if len(sys.argv) > 3 else 14]: print(f"{sum(g.values()):6} {n:34} {dict(g)}")

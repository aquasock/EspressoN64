#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""pair_ffs.py IN.json OUT.json TOP [EXCEPT]: a LUT for every flip-flop that has none.

A GW5A flip-flop takes its input from its own slot's LUT or ALU. nextpnr ties one to
the LUT that drives it and lets the others float, counting them as free where a LUT
is already; its placer then packs cells where they cannot go and gives up. A LUT1
that passes the signal on, which is what the slot's LUT would be used for anyway,
makes each of them a pair with its true size. EXCEPT is a pattern for the names of
those to leave as they are: a few on half a clock of the DDR3's, which has no room for
it. Thousands left so and the placer gives up again.
"""
import json, re, sys
d = json.load(open(sys.argv[1]))
m = d["modules"][sys.argv[3]]
cells, nets = m["cells"], m["netnames"]
lut, bit = {}, 1 + max(b for n in nets.values() for b in n["bits"] if isinstance(b, int))
for n, c in cells.items():
    if c["type"].startswith("LUT"): lut[c["connections"]["F"][0]] = n
new, kept, left = {}, 0, 0
for n, c in cells.items():
    if not c["type"].startswith("DFF"): continue
    b = c["connections"]["D"][0]
    if not isinstance(b, int): continue
    if lut.pop(b, None): kept += 1; continue
    if len(sys.argv) > 4 and re.match(sys.argv[4], n): left += 1; continue
    new[n + "_pair"] = {"hide_name": 0, "type": "LUT1", "parameters": {"INIT": "10"}, "attributes": {},
                        "port_directions": {"F": "output", "I0": "input"}, "connections": {"F": [bit], "I0": [b]}}
    nets[n + "_pair_F"] = {"hide_name": 1, "bits": [bit], "attributes": {}}
    c["connections"]["D"] = [bit]
    bit += 1
cells.update(new)
json.dump(d, open(sys.argv[2], "w"))
print(f"{kept} flip-flops with a LUT of their own, {len(new)} given one, {left} left without")

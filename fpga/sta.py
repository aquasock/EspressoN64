#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""What nextpnr's own timing leaves out of the N64: paths through a DSP, and
paths from one of the console's three clocks to another, which come from one PLL
in step.

    [SYS_NS=T] sta.py DUMP.json [PATHS]        DUMP by TinyVCMI's tools/ddr3_sta.py; T: sys_clk's period in ns

Each clock pair is held to the shortest time from an edge of the one to the next
edge of the other. Clocks that share no PLL are not compared: those crossings
are two registers or a Gray count. The delays are nextpnr's for the slow corner,
the cells' are Apicula's, the DSP's is Gowin's (4.54 ns), and the clocks' own
arrival is counted. Hold is the same delays' shortest path against the clocks'
difference. Fails if anything is late.
"""
import collections
import json
import os
import re
import sys

TICK = 1000 / 900                                       # the console's PLL
CLOCKS = {"clk1x": (40.741, "n64"), "clk93": (20 * TICK, "n64"), "clk2x": (15 * TICK, "n64"),
          "clkvid": (36 * TICK, "vid"), "pclk": (12.8, "ddr"), "sys_clk": (20.0, "sys")}
LUT = {"I0": .686, "I1": .712, "I2": .578, "I3": .464}
MUX = {"I0": .336, "I1": .336, "S0": .131}
DSP = 4.54
FALL = "~"               # after a clock's name: launched by its falling edge


def gap(a, b, cycles=60):
    if CLOCKS[a][1] != "n64" or a == b:
        return CLOCKS[b][0]
    p, q = round(CLOCKS[a][0] / TICK), round(CLOCKS[b][0] / TICK)
    return TICK * min(y - x for x in range(0, cycles, p) for y in range(0, 2 * cycles + 1, q) if y > x)


def main():
    if "SYS_NS" in os.environ: CLOCKS["sys_clk"] = (float(os.environ["SYS_NS"]), "sys")
    nets = json.load(open(sys.argv[1]))["nets"]
    show = int(sys.argv[2]) if len(sys.argv) > 2 else 12
    kind, into, clk = {}, collections.defaultdict(dict), {}
    for n in nets:
        for c, p, t, d in n["users"]:
            kind[c] = t
        if n["drv"] is None:
            continue
        c0, p0, t0 = n["drv"]
        kind[c0] = t0
        for c, p, t, d in n["users"]:
            into[c][p] = (c0, p0, d or 0.0)
            if re.fullmatch(r"CLK[AB]?|CLK\[?0\]?", p):
                name = "sys_clk" if t0 == "IBUF" else next((k for k in CLOCKS if n["net"].split(".")[-1] == k), n["net"])
                clk.setdefault(c, {})[p[-1] if p[-1] in "AB" else ""] = (name, d or 0.0)
    ff = lambda t: t.startswith("DFF")
    ram = lambda t: bool(re.match(r"SDP|DP|SP|pROM", t))
    dsp = lambda t: t.startswith("MULT")

    def clock(c, p):
        k = clk.get(c, {})
        side = "B" if re.match(r"(DOB|ADB|DIB|WREB|CEB|OCEB|BLKSELB|RESETB)", p) else "A"
        return k.get(side) or k.get("") or next(iter(k.values()), (None, 0))

    memo = {}
    sys.setrecursionlimit(1000000)

    def arrive(c, p):       # {clock: (latest, from, earliest)} at an output
        key = (c, p)
        if key in memo:
            return memo[key]
        memo[key] = {}
        t, res = kind[c], {}
        if ff(t) or ram(t):
            k, d = clock(c, p)
            v = .29 if ff(t) else 2.82
            if t.startswith("DFFN") and k in CLOCKS:
                v += CLOCKS[k][0] / 2
                k += FALL
            if k:
                res[k] = (d + v, None, d + v)
        else:
            if t.startswith("LUT"): arcs = [(i, LUT[i]) for i in into[c] if i in LUT]
            elif t.startswith("MUX2"): arcs = [(i, MUX[i]) for i in into[c] if i in MUX]
            elif t == "ALU": arcs = [(i, (.587 if p == "SUM" else .044) if i == "CIN" else LUT.get(i, .7)) for i in into[c]]
            elif t.startswith("RAM16"):
                arcs = [(i, .712) for i in into[c] if i.startswith("RAD")]
                k, d = clock(c, p)
                if k: res[k] = (d + .392, None, d + .392)
            elif dsp(t): arcs = [(i, 1.0 if i.startswith("CAS") else DSP) for i in into[c] if not re.match(r"CLK|CE|RESET|PSEL|ADDSUB", i)]
            else: arcs = []
            for i, a in arcs:
                c0, p0, d = into[c][i]
                for k, (late, _, early) in arrive(c0, p0).items():
                    o = res.get(k, (-1, None, 1e9))
                    e = min(o[2], early + d + a)
                    res[k] = (late + d + a, i, e) if late + d + a > o[0] else (o[0], o[1], e)
        memo[key] = res
        return res

    ends = collections.defaultdict(list)
    dspends = 0
    for c, t in kind.items():
        if ff(t): ok = lambda p: p in ("D", "CE", "RESET", "SET")
        elif ram(t): ok = lambda p: not re.match(r"CLK|BLKSEL|OCE|RESET", p)
        elif t.startswith("RAM16"): ok = lambda p: re.match(r"DI|WAD|WRE", p)
        else: continue
        for p, (c0, p0, d) in into[c].items():
            if not ok(p): continue
            k, own = clock(c, p)
            if k not in CLOCKS: continue
            for m, (late, _, early) in arrive(c0, p0).items():
                l = m.removesuffix(FALL)
                if l not in CLOCKS or CLOCKS[l][1] != CLOCKS[k][1]: continue
                room = gap(l, k)
                wait = 0
                if t.startswith("DFFN") and l == k:     # from a falling edge to the next, a whole clock
                    room, wait = (room * 1.5, room / 2) if m != l else (room / 2, 0)
                ends[l, k].append((room + own - .06 - late - d, c, p, early + d - own - wait, m))
    bad = 0
    print("from    to       room  worst  slack   late of    paths  hold")
    for (l, k), e in sorted(ends.items()):
        w, h = min(e), min(x[3] for x in e)
        late = sum(x[0] < 0 for x in e)
        bad += late + (h < 0)
        print(f"{l:7} {k:7} {gap(l, k):5.2f} {gap(l, k) - w[0]:6.2f} {w[0]:6.2f} {late:6} {len(e):8}  {h:5.2f}")
    short = lambda c: re.sub(r"\d+", "#", re.split(r"_(?:DFF|LUT|ALU|MUX|RAM|D_|Q_)", c)[0])[-60:]
    seen = {}
    for s, l, k, c, p, m in sorted((s, l, k, c, p, m) for (l, k), e in ends.items() for s, c, p, _, m in e if s < 1 or show > 12)[:20000]:
        c1, p1, _ = into[c][p]
        via = collections.Counter()
        while True:
            i = arrive(c1, p1)[m][1]
            if i is None: break
            via[kind[c1][:4]] += 1
            c1, p1, _ = into[c1][i]
        g = (l, k, short(c1), short(c))
        seen.setdefault(g, [s, 0, dict(via)])[1] += 1
    for g, v in list(seen.items())[:show]:
        print(f"{v[0]:6.2f} x{v[1]:<4} {g[0]}>{g[1]} {g[2]} -> {g[3]} {v[2]}")
    sys.exit(bool(bad))


main()

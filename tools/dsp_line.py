#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Read what fpga/dsp_test says: tools/dsp_line.py < text. Fails if a multiplier did."""
import re
import sys

KINDS = (("MULT27X36", 30), ("MULTALU27X18", 60), ("MULTADDALU12X12", 4), ("MULT12X12", 8))
ALL = sum(n for _, n in KINDS)
FIELDS = (("made", 1), ("a", 27), ("b", 36), ("want36", 63), ("got36", 63), ("want18", 48), ("got18", 48),
          ("want2", 48), ("got2", 48), ("want12", 24), ("got12", 24), ("late", 16), ("rounds", 32), ("bad", ALL + 1))
WIDTH = sum(n for _, n in FIELDS)


def fields(text):
    value, left, out = int(text, 16), WIDTH, {}
    for name, n in FIELDS:
        left -= n
        out[name] = value >> left & (1 << n) - 1
    return out


def signed(value, bits):
    return value - (value >> bits - 1 << bits)


def judge(f):
    """What is wrong, in lines."""
    wrong = []
    if not f["made"] or not f["rounds"]:
        return ["no round finished"]
    a, b = signed(f["a"], 27), signed(f["b"], 36)
    low = lambda v, n: signed(v & (1 << n) - 1, n)
    pair = low(a, 12) * low(b, 12)
    for name, bits, true in (("want36", 63, a * b), ("want18", 48, a * low(b, 18)), ("want12", 24, pair),
                             ("want2", 48, pair + low(a >> 15, 12) * low(b >> 24, 12))):
        if signed(f[name], bits) != true:
            wrong.append(f"the reference {name} is itself wrong: {f[name]:x}")
    if not f["bad"] >> ALL & 1:
        wrong.append("the channel made to fail did not")
    at = 0
    for kind, n in KINDS:
        bad = f["bad"] >> at & (1 << n) - 1
        if bad:
            wrong.append(f"{kind}: {bad.bit_count()} of {n} wrong, {bad:0{(n + 3) // 4}x}")
        at += n
    # No register, those of the inputs, that of the output, and all with the product's.
    late = [f["late"] >> 4 * i & 15 for i in range(4)]
    if late != [0, 1, 1, 3]:
        wrong.append(f"clocks to the product: {late}, not [0, 1, 1, 3]")
    return wrong


if __name__ == "__main__":
    found = re.findall(r"N64DSP ([0-9a-f]{%d})\r?\n" % ((WIDTH + 3) // 4), sys.stdin.read())
    if len(found) < 2:
        sys.exit(f"{len(found)} whole lines")
    first, last = fields(found[0]), fields(found[-1])
    problems = judge(last)
    if last["rounds"] <= first["rounds"]:
        problems.append("the rounds do not go on")
    for name, n in FIELDS[1:]:
        print(f"{name:7} {last[name]:0{(n + 3) // 4}x}")
    print("\n".join(problems) or f"PASS: {ALL} multipliers, {last['rounds']} rounds, {len(found)} lines")
    sys.exit(bool(problems))

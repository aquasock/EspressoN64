#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""What storm.v says, and how to have it say it.

    storm.py read TEXT...                         the counts, each wrong read, and what goes before wrong reads more often than before good ones
    storm.py run FILE.core TEXT SECONDS [AT:CMD]...   on the board, from the repository's root with EspressoTang beside it: at second AT
                                                  after the training CMD is sent, six hex digits: W R V or L C A, the letter as 57 or 4c
"""
import collections
import re
import sys

BACK, NAME = 19, {7: ".", 3: "A", 5: "R", 4: "W", 2: "P", 1: "F"}


def gen(a, k):
    M = 0xffffffff
    x = ((a << 7 | k << 4) ^ 0x9e3779b9 * (k + 1)) & M
    x ^= x << 13 & M; x ^= x >> 17
    return x ^ x << 5 & M


def shot(t):
    c = int(t[:96], 16)
    cmd = [(NAME.get(c >> 6 * i & 7, "?"), c >> 6 * i + 3 & 7) for i in range(64)][::-1]        # the oldest first
    return cmd, int(t[96:160], 16), int(t[160:168], 16), int(t[168:176], 16), int(t[176], 16)


def marks(cmd):
    """What went before the read and came after it, in words that can be counted."""
    at = 63 - BACK; bank = cmd[at][1]; m = {}
    ago = lambda want, start=at - 1: next((at - i for i in range(start, -1, -1) if cmd[i][0] in want), None)
    d = ago("RW"); m["the CAS before"] = f"{cmd[at - d][0]}-{d}" if d and d < 16 else "none in 15"
    w = ago("W"); m["the write before"] = f"-{w}" if w and w < 16 else "none in 15"
    n = next((i - at for i in range(at + 1, 64) if cmd[i][0] in "RW"), None); m["the CAS after"] = f"{cmd[at + n][0]}+{n}" if n else "none in 19"
    m["the row opened"] = next((f"-{at - i}" for i in range(at - 1, at - 7, -1) if cmd[i][0] == "A" and cmd[i][1] == bank), "before")
    run = 0
    while run < 15 and cmd[at - run - 1][0] == "R": run += 1
    m["reads just before in a row"] = str(run)
    k = "".join(c for c, _ in cmd[at - 8:at]); m["the 4 PCLK before"] = k[4:]
    m["a refresh in 43"] = str(any(c == "F" for c, _ in cmd[:at])); m["bank"] = str(bank)
    return m


def read(names, most=12):
    E, G, S = [], [], []
    for n in names:
        for t, x in re.findall(r"([EGS]) ([0-9a-f]{184})\r?\n", open(n, "rb").read().decode("latin1")):
            {"E": E, "G": G, "S": S}[t].append(x)
    for x in S[-1:]:
        v = [int(x[8 * i:8 * i + 8], 16) for i in range(8)]
        print(f"{v[0]} reads, wrong in lanes 0 to 3: {v[4]} {v[3]} {v[2]} {v[1]}; {v[5]} writes, registers {v[6]:08x}, {v[7]} wrong reads not shown")
    print(f"{len(E)} wrong reads shown, {len(G)} good ones")
    kinds, bad, good, where = collections.Counter(), collections.defaultdict(collections.Counter), collections.defaultdict(collections.Counter), collections.Counter()
    for i, x in enumerate(E):
        cmd, w, a, at, lanes = shot(x); says = []
        for b in range(8):
            g, q = w >> 32 * b & 0xffffffff, gen(a, b)
            for l in range(4):
                y, z = g >> 8 * l & 255, q >> 8 * l & 255
                if y != z:
                    from_ = [f"beat {c}" for c in range(8) if gen(a, c) >> 8 * l & 255 == y]
                    says.append(f"lane {l} beat {b}: {y:02x} for {z:02x}" + (", as " + " or ".join(from_) if from_ else "")); kinds[f"lane {l} beat {b}" + (" as " + from_[0] if from_ else "")] += 1
        where[a] += 1
        for k, v in marks(cmd).items(): bad[k][v] += 1
        if i < most: print(f"  {a:07x} read {at}: {''.join(c for c, _ in cmd[:63 - BACK])}[R]{''.join(c for c, _ in cmd[64 - BACK:])}  {'; '.join(says[:3])}{' ...' if len(says) > 3 else ''}")
    for x in G:
        for k, v in marks(shot(x)[0]).items(): good[k][v] += 1
    print("which bytes:", ", ".join(f"{k} x{n}" for k, n in kinds.most_common(10)) or "none", "| addresses wrong more than once:", sum(n > 1 for n in where.values()))
    if E and G:
        for k in bad:
            r = sorted(((n / len(E), good[k][v] / len(G), v) for v, n in bad[k].items()), key=lambda r: -r[0])[:5]
            print(f"  {k}: " + ", ".join(f"{v} {100 * p:.0f}% (good {100 * q:.1f}%)" for p, q, v in r))
    return E, G, S


def run(core, text, seconds, cmds):
    import os
    import subprocess
    import time
    tang = os.environ.get("ESPRESSOTANG", "../EspressoTang")
    sys.path[:0] = [tang + "/tools", "tools"]
    import one_wire
    import over_ssh
    import run_test
    todo = sorted((float(t), bytes.fromhex(c)) for t, c in (x.split(":") for x in cmds)); name = "/sd/cores/" + os.path.basename(core)
    with one_wire.open_port(timeout=0.02) as ser:
        sh = run_test.prompt(ser); over_ssh.send(sh, run_test.BOARD, open(core, "rb").read(), name); ser.write(f"core {name}\r".encode())
        said, t0, end = bytearray(), None, time.monotonic() + 45
        while time.monotonic() < end:
            said += ser.read(65536)
            if t0 is None and b"\nS " in said[-4000:]: t0 = time.monotonic(); end = t0 + seconds; print("the storm runs")
            if t0 and todo and time.monotonic() - t0 >= todo[0][0]:
                said += f"\n# {time.monotonic() - t0:.1f} {todo[0][1].hex()}\n".encode(); ser.write(todo.pop(0)[1]); time.sleep(0.002)
    open(text, "wb").write(said)
    subprocess.run([sys.executable, tang + "/tools/bl616.py", "reload"], check=False, stdout=subprocess.DEVNULL); time.sleep(12)
    with one_wire.open_port(timeout=0.02) as ser: run_test.prompt(ser).run(f"rm {name}")


if __name__ == "__main__":
    if sys.argv[1] == "run": run(sys.argv[2], sys.argv[3], float(sys.argv[4]), sys.argv[5:]); read([sys.argv[3]])
    else: read(sys.argv[2:])

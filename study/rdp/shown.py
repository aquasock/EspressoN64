# SPDX-License-Identifier: GPL-3.0-or-later
"""shown.py NAME...: whether NAME.hdmi.ppm, the HDMI port's picture from player.cpp with SHOW=1, is what
the RDP drew, NAME.ppm: each of its pixels twice as large, 240 lines."""
import sys


def ppm(n):
    b = open(n, "rb").read()
    h, d = b.split(b"\n", 1)
    w, l = int(h.split()[1]), int(h.split()[2])
    return w, l, d


bad = 0
for n in sys.argv[1:]:
    w, l, d = ppm(n + ".ppm")
    W, L, D = ppm(n + ".hdmi.ppm")
    step = 2 if w > 400 else 1
    best = None
    for dy in range(-2, 3):             # the console's video may begin a line or some pixels off
        for dx in range(-4, 5):
            wrong = seen = 0
            for y in range(8, 232):
                for x in range(16, min(w // step, 320) - 16):
                    a = 3 * ((y + dy) * w + (x + dx) * step)
                    b = 3 * (2 * y * W + 2 * x)
                    seen += 1
                    wrong += any(d[a + i] >> 3 != D[b + i] >> 3 for i in range(3))
                if wrong > (best[0] if best else 1 << 30):
                    break
            else:
                if best is None or wrong < best[0]:
                    best = wrong, seen, dx, dy
    double = all(D[3 * (y * W + x):][:3] == D[3 * ((y & ~1) * W + (x & ~1)):][:3] for y in range(L) for x in range(W))
    print(f"{n}: {best[0]} of {best[1]} pixels differ, at {best[2]}, {best[3]}; {'doubled' if double else 'NOT doubled'}")
    bad |= best[0] > 0 or not double
sys.exit(bad)

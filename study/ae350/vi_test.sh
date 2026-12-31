#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# vi_test.sh: boot/picture.s in the simulated console of sim.sh, after it. Pictures of 320, 440 and 640 pixels a line, the
# second of 330 lines as GoldenEye's, come to the HDMI port: every pixel of every line must be the one the video interface is
# told to show, but for the first line and the last two, black in part, and the edges it leaves out.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); d=$root/build/ae350_sim; cd "$d"
one() {     # NAME WIDTH HEIGHT XSCALE YSCALE
    mkdir -p "vi_$1"; { printf '.set WIDTH, %s\n.set HEIGHT, %s\n.set XSCALE, %s\n.set YSCALE, %s\n.set STATUS, 0x3012\n' "$2" "$3" "$4" "$5"; cat "$root/boot/picture.s"; } >"vi_$1/p.s"
    bash "$root/boot/build.sh" "$d/vi_$1/p.z64" "$d/vi_$1/p.s"; truncate -s 1052672 "vi_$1/p.z64"; rm -f "vi_$1"/f.f*
    timeout 250 "${SIM:-./sim_iss}" "vi_$1/p.z64" --us "${6:-275000}" --ppm "vi_$1/f" >"vi_$1/out.txt" 2>&1 || true
    python3 - "vi_$1" "$2" "$4" "$5" <<'P'
import glob, sys
d, w, xs, ys = sys.argv[1], int(sys.argv[2]), int(sys.argv[3], 0), int(sys.argv[4], 0)
f = sorted(glob.glob(d + "/f.f*"))
if not f: sys.exit(f"FAIL  {w} pixels a line: no picture")
p = open(f[-1], "rb").read()[15:]; bad = wrong = 0
for r in range(1, 238):
    y = ((r - 1) * ys >> 10) + 1; n = 0           # line 1 on the first row that is not black, and evenly from there
    for c in range(10, 628):
        x = c * xs >> 10; i = (2 * r * 640 + c) * 3
        n += (p[i] >> 3, p[i + 1] >> 3, p[i + 2] >> 3) != (y & 31, x >> 4 & 31, (x + 3 * (y >> 5)) & 31)
    bad += n > 0; wrong += n
print(f"{'FAIL' if bad else 'PASS'}  {w} pixels a line: {bad} of 237 lines, {wrong} pixels wrong"); sys.exit(bad > 0)
P
}
one 320 320 240 0x200 0x400 & a=$!; one 440 440 334 0x2c0 0x580 & b=$!; one 640 640 240 0x400 0x400 310000 & c=$!
r=0; for j in $a $b $c; do wait $j || r=1; done; exit $r

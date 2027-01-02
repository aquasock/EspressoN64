#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# chip_test.sh: after sim.sh. boot/chip.s in the simulated console: the PIF must answer as a 6105 does (the answers are from mupen64plus-core's
# n64_cic_nus_6105.c, and the first is the one that Jet Force Gemini looks for), and the cartridge must be as fast as on a real N64: 1,132.5
# steps of Count for 128 bytes more (github.com/rasky/n64_pi_dma_test, FPG-032). The simulated clocks are not in the proportion of the board's (`on`). SIM= another console.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); cd "$root/build/ae350_sim"; n=${NAME:-chip}
bash "$root/boot/build.sh" "$PWD/$n.z64" "$root/boot/chip.s"; rm -f "$n.txt"
timeout 250 "${SIM:-./sim_bus}" "$n.z64" --us 400000 --until end >"$n.txt" 2>&1 || true
python3 - "$n.txt" <<'P'
import re, sys
w = [x for x in re.findall(r"\b[0-9a-f]{8}\b", re.sub(r"(?m)^(cpu:|\[).*$", "", open(sys.argv[1], errors="replace").read()))]
want = ["136af74cdb4f0bde4540c64ae7730b00", "3ec6c04ebd3715555a8c2a8cd3717100", "46ecf7176717104e63717171f9f9f900", "b48b98ab7e8338250a9b6019c4754800"]
if len(w) < 19: sys.exit(f"FAIL  the cartridge did not come to its end: {w}")
got = ["".join(w[i:i + 4]) for i in range(0, 16, 4)]; a, b, c = (int(x, 16) for x in w[16:19]); on = (46.875 / 48.684) / (20 / 13 * 46.875 / 69.444); per = (b - a) / 128 * on; bad = 0
for g, x in zip(got, want): ok = g == x; bad |= not ok; print("PASS " if ok else "FAIL ", "answer", g, "" if ok else "not " + x)
ok = abs(per / 1132.5 - 1) < 0.02; bad |= not ok; print("PASS " if ok else "FAIL ", f"{per:.1f} steps for 128 bytes of the cartridge; a real N64 1132.5"); print(f"      {c * on / 46.875:.0f} us for a read of four controllers")
sys.exit(bad)
P

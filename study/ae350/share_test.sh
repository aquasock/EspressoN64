#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# share_test.sh: boot/share.s with rsp.c behind it in the simulated console of sim.sh, after it: what the N64's CPU writes beside what a
# sound task saves, in the same 32 bytes, must not be lost; and it must be as the program was until log 48 (WHOLE), or the test shows nothing.
# Both cartridges, share.z64 and share_old.z64, also run on the board: tools/run_test.py.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); d=$root/build/ae350_sim; cd "$d"
rm -f share.{z64,txt} share_old.{z64,txt}     # nothing of an earlier run is to pass for this one
bash "$root/boot/build.sh" "$d/share0.z64" "$root/boot/share.s"
one() { DEFS="$2" bash "$here/rsp.sh" share0.z64 "$1.z64" >/dev/null; timeout 280 ./sim_iss "$1.z64" --us "${US:-400000}" --until $'\n\n\n' >"$1.txt" 2>&1 || true; }
one share "${DEFS:-}" & one share_old "-DWHOLE=1" & wait; bad=0
if grep -aq "^good" share.txt; then echo "PASS  nothing of the CPU's is lost; the tasks took $(grep -a "^task 2" share.txt | cut -d' ' -f3 | xargs) us"; else echo "FAIL"; tail -n 20 share.txt; bad=1; fi
if grep -aq "^lost" share_old.txt; then echo "PASS  whole lines given back are found out"; else echo "FAIL  whole lines given back are not found out"; tail -n 20 share_old.txt; bad=1; fi
exit $bad

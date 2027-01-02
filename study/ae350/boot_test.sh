#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# boot_test.sh: after sim.sh. boot/own.s as a game for a 6105, started by boot/start.s: it must find its own boot code on the cartridge, where
# start.s was, and the RSP as it should be. With a program that does not put it back (PLANT=4) the cartridge must say that it is another.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); cd "$root/build/ae350_sim"
bash "$root/boot/build.sh" "$PWD/own0.z64" "$root/boot/own.s"; export SEED_AS=91; rm -f own{,_p}.txt
one() { DEFS=${2:-} bash "$here/rsp.sh" own0.z64 "$1.z64" >/dev/null; timeout 110 ./sim_iss "$1.z64" --us 200000 --until $'\n\n\n' >"$1.txt" 2>&1 || true; }
one own & one own_p -DPLANT=4 & wait; bad=0
if grep -aq "^good" own.txt; then echo "PASS  the game's own boot code is on the cartridge"; else echo "FAIL"; tail -n 5 own.txt; bad=1; fi
if grep -aq "^bad" own_p.txt; then echo "PASS  another one is found out"; else echo "FAIL  another one is not found out"; tail -n 5 own_p.txt; bad=1; fi
exit $bad

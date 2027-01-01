#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# yield_test.sh: boot/yield.s with rsp.c behind it in the simulated console of sim.sh, after it: a graphics task that is asked for
# the RSP again and again must yield each time and still draw the picture that it draws in peace. In the same way with a buffer of 2 KB for the
# RDP's list, as Perfect Dark's first tasks have, and with one of 1 KB, too small: that is passed over, and the RDP must still say that it is done.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); d=$root/build/ae350_sim; cd "$d"
one() {     # NAME, the buffer's size
    sed "s/OUT + 0x3800/OUT + $2/" "$root/boot/yield.s" >"$1.s"; grep -q "OUT + $2" "$1.s"
    bash "$root/boot/build.sh" "$d/${1}0.z64" "$d/$1.s"; bash "$here/rsp.sh" "${1}0.z64" "$1.z64" >/dev/null
    timeout 280 ./sim_iss "$1.z64" --us "${US:-600000}" --until "${3:-$'\n\n\n'}" >"$1.txt" 2>&1 || true
}
rm -f yield{,_2k,_1k}.{z64,txt}              # nothing of an earlier run is to pass for this one
one yield 0x3800 "${END:-good}" & one yield_2k 0x800 good & one yield_1k 0x400 & wait
bad=0
for t in yield yield_2k; do n=$(grep -ac "^yields" $t.txt || true); if grep -aq good $t.txt && [ "$n" -gt 0 ]; then echo "PASS  $t: the same picture, $n yields"; else echo "FAIL  $t: $n yields"; tail -n 20 $t.txt; bad=1; fi; done
# the cartridge waits for the RDP after each list: it comes to its end, and finds that nothing was there to yield, only if that is said
if [ "$(grep -ac "no graphics for this" yield_1k.txt)" = 2 ] && grep -aq "^bad" yield_1k.txt; then echo "PASS  yield_1k: passed over twice, and the game goes on"; else echo "FAIL  yield_1k"; tail -n 20 yield_1k.txt; bad=1; fi
exit $bad

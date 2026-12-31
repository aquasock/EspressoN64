#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# yield_test.sh: boot/yield.s with rsp.c behind it in the simulated console of sim.sh, after it: a graphics task that is asked for
# the RSP again and again must yield each time and still draw the picture that it draws in peace.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); d=$root/build/ae350_sim; cd "$d"
bash "$root/boot/build.sh" "$d/yield0.z64" "$root/boot/yield.s"; bash "$here/rsp.sh" yield0.z64 yield.z64 >/dev/null
timeout 280 ./sim_iss yield.z64 --us "${US:-400000}" --until "${END:-$'\n\n\n'}" >yield.txt 2>&1 || true
n=$(grep -ac "^yields" yield.txt || true); if grep -aq good yield.txt; then echo "PASS  the same picture, $n yields"; else echo "FAIL  $n yields"; tail -n 20 yield.txt; exit 1; fi

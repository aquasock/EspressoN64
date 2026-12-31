#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# pad_test.sh: after sim.sh. boot/pad.s asks the simulated console for its first controller, a Wii Classic Controller at the port of
# ae_top.v that holds A with the stick to the right, by way of wii_pad.v, MiSTer's controller and PIF and the SI's DMA.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); d=$root/build/ae350_sim; cd "$d"
bash "$root/boot/build.sh" "$d/pad.z64" "$root/boot/pad.s"; timeout 280 ./sim_bus pad.z64 --us "${US:-400000}" --until Done >pad.txt 2>&1 || true
if tr -d ' \r\n' <pad.txt | grep -aq 80005000ff010401; then echo "PASS  A and the stick at 80"; else echo "FAIL"; tail -n 5 pad.txt; exit 1; fi

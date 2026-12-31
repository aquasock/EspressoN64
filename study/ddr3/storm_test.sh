#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# storm_test.sh: storm.v in simulation, with nothing wrong and with a fault that storm.py must trace to a read 3 PCLK after another.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH; d=$root/build/storm; mkdir -p "$d"
one() { iverilog -g2012 -s storm_tb -o "$d/$1.vvp" ${2:-} "$here"/storm{,_tb}.v "$root"/rtl/ddr3/{ddr3_ctl,wr_core,rd_align,rd_check}.v; timeout 110 vvp -n "$d/$1.vvp" >"$d/$1.txt"; }
one good & a=$!; one bad -DPLANT & b=$!; wait $a; wait $b
for n in good bad; do echo "== $n"; grep -aE "FAIL|^planted" "$d/$n.txt" || true; python3 "$here/storm.py" read "$d/$n.txt"; done

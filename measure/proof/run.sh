#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The reworked units do what MiSTer's do. After setup.sh; about a minute.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$here/../..; source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
cd "$root/build/n64"; rm -rf we; mkdir we; g="--std=08 -frelaxed --workdir=we"
y() { yosys -m ghdl -q "$@"; }
ghdl -a $g "$here"/r?.vhd "$root/rtl/cpu_mul.vhd"
y -p "ghdl $g ra; ghdl $g rb; proc; opt; miter -equiv -make_outputs -flatten ra rb m; sat -verify -prove trigger 0 m" && echo "address regions: proved"
y -p "ghdl $g cpu_mul; proc; write_verilog -noattr we/mul.v" 2>/dev/null
iverilog -g2012 -o we/mt "$here/mul_tb.v" we/mul.v; vvp we/mt | grep "^bad 0 of" && echo "multiplier: right"
bash lib.sh we0; bash lib.sh we1 "$root/rtl/RSP_divsqrt.vhd"
for w in we0 we1; do y -p "ghdl --std=08 -frelaxed --workdir=$w -P$w RSP_divsqrt; hierarchy -auto-top; proc; flatten; memory -nomap; opt_clean; rename -top $w; write_rtlil we/$w.il" 2>/dev/null; done
y -p "read_rtlil we/we0.il; read_rtlil we/we1.il; memory_map; proc; opt -full; equiv_make we0 we1 eq; hierarchy -top eq; opt_clean; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" && echo "reciprocal and square root: proved"

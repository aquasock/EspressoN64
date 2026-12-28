#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# USE2X=0: for one clock as clk1x, clk93 and clk2x, as the board has it.
# sim/elab.sh OUT.v: MiSTer's N64 with rtl/'s changes as one Verilog file. After measure/setup.sh.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$here/..; source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
out=$(realpath -m "$1"); cd "$root/build/n64"; wd=${WORK:-wt}
bash lib.sh $wd ${RTL:-../../rtl/*.vhd}; f="--std=08 -frelaxed --workdir=$wd -P$wd"
ghdl -a $f ../../rtl/n64top.vhd 2>&1 | { grep error || true; }
yosys -m ghdl -ql "$out.log" -p "ghdl --latches $f -guse2Xclock='${USE2X:-1}' -gis_simu='${SIMU:-0}' n64top; proc; opt_clean; delete =A:blackbox; write_rtlil $out.il; write_verilog -noattr $out" >/dev/null 2>&1 || { tail -5 "$out.log"; exit 1; }

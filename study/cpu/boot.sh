#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# study/cpu/boot.sh: build/cpu_boot/n64_sim, the whole N64 on the PC with this CPU in it and the rest MiSTer's, as
# sim/build.sh makes it with MiSTer's. After measure/setup.sh. Then
#   build/cpu_boot/n64_sim ROM.z64 build/pif.hex [options of sim/n64_sim.cpp] [+from=N +len=N: these instructions]
# ONLY=v: only the Verilog has changed.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(realpath "$here/../.."); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
d=$root/build/cpu_boot; mkdir -p "$d"
if [[ ${ONLY:-} != v ]]; then
    cd "$root/build/n64"; wd=wcpu
    sed -e 's/entity work\.cpu$/entity work.cpu_tang/' -e 's/entity work\.cpu\r$/entity work.cpu_tang/' \
        -e 's/^\( *SS_idle *=> open\) --SS_idle_cpu/\1, ddr3_WE => ddr3_WE, ddr3_ADDR => ddr3_ADDR, ddr3_DIN => ddr3_DIN, ddr3_BE => ddr3_BE/' "$root/rtl/n64top.vhd" >"$d/n64top.vhd"
    [[ $(grep -c 'cpu_tang\|ddr3_WE => ddr3_WE' "$d/n64top.vhd") == 2 ]]
    bash lib.sh $wd ../../rtl/*.vhd; f="--std=08 -frelaxed --workdir=$wd -P$wd"
    ghdl -a $f "$here/cpu_tang.vhd"; ghdl -a $f "$d/n64top.vhd"
    yosys -m ghdl -ql "$d/elab.log" -p "ghdl --latches $f -guse2Xclock='1' -gis_simu='${SIMU:-0}' n64top; proc; opt_clean; delete =A:blackbox; write_verilog -noattr $d/n64top.v" >/dev/null 2>&1 || { tail -5 "$d/elab.log"; exit 1; }
fi
DIR=$d bash "$root/sim/build.sh" "$here"/{bridge,cpu,core,fp,md,sys,l2}.v >"$d/verilator.log" 2>&1 || { grep -i -A3 error "$d/verilator.log" | head -20; exit 1; }

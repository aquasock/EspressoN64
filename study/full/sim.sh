#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# study/full/sim.sh: build/full_sim/sim, the console of study/rdp/ with study/cpu/'s CPU, on the board's clocks and with the
# DDR3 as slow as rtl/ddr3/ddr3_ctl.v makes it. After measure/setup.sh and boot/build.sh. Then, in that directory,
#   ./sim ROM.z64 [--us N] [--until TEXT] [--ppm FILE] [+from=N +len=N: these instructions]
# ONLY=v: only the Verilog has changed.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
d=$root/build/full_sim; mkdir -p "$d/rtl"; r=$root/study/rdp
if [[ ${ONLY:-} != v ]]; then
    cat "$r/RDP_fetch.vhd" "$r/RDP_FBread.vhd" >"$d/rtl/RDP_FBread.vhd"; python3 "$here/top.py" "$r/n64top.vhd" "$d/n64top.vhd"
    rtl="$d/rtl/RDP_FBread.vhd"; for f in AI VI_linefetch VI_outProcess RDP DDR3Mux RDP_raster RDP_pipeline RDP_TexTile RDP_TexSingle RDP_raster_perspcorr; do rtl+=" $r/$f.vhd"; done
    for f in "$root"/study/console/*.vhd "$root"/rtl/*.vhd; do [[ " $rtl" == */$(basename "$f")* ]] || rtl+=" $f"; done
    cd "$root/build/n64"; wd=wfull; f="--std=08 -frelaxed --workdir=$wd -P$wd"
    bash lib.sh $wd $rtl; ghdl -a $f "$here/cpu_tang.vhd"; ghdl -a $f "$d/n64top.vhd"
    yosys -m ghdl -ql "$d/elab.log" -p "ghdl --latches $f -guse2Xclock='0' -gis_simu='0' n64top; proc; opt_clean; delete =A:blackbox; write_verilog -noattr $d/n64top.v" >/dev/null 2>&1 || { tail -5 "$d/elab.log"; exit 1; }
fi
cd "$d"; cp "$root/build/pif.hex" .
verilator --cc --build -j 4 -O3 -Wno-fatal -Wno-lint --prefix Vddr3_time --Mdir obj_t "$r/ddr3_time.v" "$root/rtl/ddr3/ddr3_ctl.v" >build_t.log 2>&1
verilator --cc --exe --build -j 12 -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN --no-assert -DSIM -DFULL_CPU --Mdir obj --top-module n64_sys \
    -CFLAGS "-O3 -march=native" -o "$d/sim" "$here/sim.vlt" "$here/sim.cpp" "$d/obj_t/libVddr3_time.a" -CFLAGS "-I$d/obj_t" n64top.v \
    "$root/rtl/gowin/altera.v" "$r"/{n64_mem,n64_nine,n64_pic,n64_snd,n64_sys}.v "$here/cpu_port.v" "$root"/study/cpu/{cpu,core,fp,md,sys,l2}.v >build.log 2>&1 || { grep -i -A3 error build.log | head -20; exit 1; }

#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# study/ae350/sim.sh: study/full/'s console with ae350_rsp.v as its RSP. After measure/setup.sh and boot/build.sh. First with
# soc_sim.v in the place of the AE350 and boot/ae350.s: it ends with "good" from the CPU's side and "0 wrong" from the other. Then
# with soc_iss.v, which runs the AE350's own code: the boot ROM and test.c behind boot/ae350_test.s, whose lines test.py reads.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
d=$root/build/ae350_sim; mkdir -p "$d/rtl"; r=$root/study/rdp; u=$root/study/full
cat "$r/RDP_fetch.vhd" "$r/RDP_FBread.vhd" >"$d/rtl/RDP_FBread.vhd"; python3 "$u/top.py" "$r/n64top.vhd" "$d/n64top.vhd"
cp "$root"/build/n64/src/rtl/{RSP,RDP_command,PIF,Gamepad}.vhd "$root/rtl/PI.vhd" "$here/RSP_core.vhd" "$d/rtl/"; cp "$r"/{n64_mem,n64_sys}.v "$d/"; python3 "$here/edit.py" "$d"/rtl/{RSP,RDP_command,PIF,Gamepad,PI}.vhd "$d"/{n64top.vhd,n64_mem.v,n64_sys.v}
rtl=$(ls "$d"/rtl/*.vhd); for f in AI VI_linefetch VI_outProcess RDP DDR3Mux RDP_raster RDP_pipeline RDP_TexTile RDP_TexSingle RDP_raster_perspcorr; do rtl+=" $r/$f.vhd"; done
for f in "$root"/study/console/*.vhd "$root"/rtl/*.vhd; do [[ " $(echo $rtl)" == */$(basename "$f")* ]] || rtl+=" $f"; done
cd "$root/build/n64"; wd=wae350; f="--std=08 -frelaxed --workdir=$wd -P$wd"
bash lib.sh $wd $rtl; ghdl -a $f "$u/cpu_tang.vhd"; ghdl -a $f "$d/n64top.vhd" 2>&1 | { grep error || true; }
yosys -m ghdl -ql "$d/elab.log" -p "ghdl --latches $f -guse2Xclock='0' -gis_simu='0' n64top; proc; opt_clean; delete =A:blackbox; write_verilog -noattr $d/n64top.v" >elab.err 2>&1 || { grep -h rror elab.err "$d/elab.log" | head; exit 1; }
cd "$d"; cp "$root/build/pif.hex" .; bash "$here/rom.sh" ae350.hex; bash "$root/boot/build.sh" "$d/ae350.z64"
python3 - "$here/../full/sim.cpp" >sim.cpp <<'P'
import sys                                          # the same driver, its top a level higher
s = open(sys.argv[1]).read().replace("Vn64_sys", "Vae_top").replace("r->n64_sys__DOT__", "r->ae_top__DOT__n64__DOT__")
a = "__DOT__ls = kind && !getenv(\"QUICK\") ? 5 : 4; }"; assert s.count(a) == 1; print(s)
P
verilator --cc --build -j 4 -O3 -Wno-fatal -Wno-lint --prefix Vddr3_time --Mdir obj_t "$r/ddr3_time.v" "$root/rtl/ddr3/ddr3_ctl.v" >build_t.log 2>&1
bash "$here/test.sh" test.z64 2>&1 | grep -v warning; DEFS=-DKEEP=1 bash "$here/test.sh" keep.z64 >/dev/null 2>&1
one() {     # NAME, what stands for the AE350
    local n=$1; shift
    verilator --cc --exe --build -j 8 -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN --no-assert -DSIM -DFULL_CPU --Mdir "obj_$n" --top-module ae_top \
        -CFLAGS "-O3 -march=native -DHAS_CARD -I$here" -o "$d/sim_$n" "$u/sim.vlt" "$d/sim.cpp" "$d/obj_t/libVddr3_time.a" -CFLAGS "-I$d/obj_t" "$@" n64top.v \
        "$here"/{ae_top,ae350_rsp,rsp_window,ahb_ddr3,ahb_ram,ahb_boot_rom}.v "$root/study/rsp/setup.v" \
        "$root/rtl/gowin/altera.v" "$d"/{n64_mem,n64_sys}.v "$r"/{n64_nine,n64_pic,n64_snd,n64_save,n64_card,wii_pad,wii_model}.v "$u/cpu_port.v" "$root"/study/cpu/{cpu,core,fp,md,sys,l2}.v >"build_$n.log" 2>&1 || { grep -i -A3 error "build_$n.log" | head -20; return 1; }
}
one bus "$here/soc_sim.v" & a=$!; one iss "$here"/soc_iss.{v,cpp} & b=$!; wait $a; wait $b
timeout 250 ./sim_iss keep.z64 --us "${US:-400000}" --until end >keep.txt 2>&1 & c=$!
timeout 250 ./sim_bus ae350.z64 --us "${US:-400000}" --until good >bus.txt 2>&1 & a=$!; timeout 250 ./sim_iss test.z64 --us "${US:-400000}" --until end >iss.txt 2>&1 & b=$!
wait $a || true; wait $b || true; cat bus.txt; echo; python3 "$here/test.py" iss.txt || cat iss.txt
wait $c || true; if python3 "$here/test.py" keep.txt >/dev/null; then echo "FAIL  a program that leaves old lines in the bridge passes"; else echo "PASS  a program that leaves old lines in the bridge is found"; fi

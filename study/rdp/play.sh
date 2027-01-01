#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# play.sh new|short|old|mister FRAME.rdp...: ticks the RDP needs for frames that record.c kept, in simulation:
# of the RDP here, of it with study/rsp/setup.v before it for lists of short triangles, of study/console's, whose ninth bits are in the DDR3, or of MiSTer's as it is.
# After measure/setup.sh and boot/build.sh for build/hello.z64. JOBS=12 frames at once; LIM ticks at most.
# TRACES=DIR has a CPU beside the RDP, from DIR/FRAME.cpu.
# What each leaves is in build/rdp/KIND/; compare.py says whether two kinds left the same.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
kind=$1; shift; frames=$(realpath "$@"); d=$root/build/rdp/$kind; mkdir -p "$d/rtl"
if [[ ! -x $d/sim || -n $(find "$here" "$here/../rsp/setup.v" "$root/rtl" -newer "$d/sim" -name '*.[vch]*') ]]; then
    top=$root/rtl/n64top.vhd two=0 rtl=
    case $kind in
        mister) two=1; two_top=n64top ver=$root/rtl/gowin/altera.v cpp=mister rtl="$root/rtl/*.vhd";;
        old) rtl="$root/study/console/*.vhd $root/rtl/*.vhd"; cpp=player; ver="$root/rtl/gowin/altera.v $root/rtl/gowin/n64_mem.v $root/rtl/gowin/n64_sys.v";;
        new|short) cat "$here/RDP_fetch.vhd" "$here/RDP_FBread.vhd" >"$d/rtl/RDP_FBread.vhd"         # a file more than MiSTer's list has
            rtl="$d/rtl/RDP_FBread.vhd $here/AI.vhd $here/VI_linefetch.vhd $here/VI_outProcess.vhd $here/RDP.vhd $here/DDR3Mux.vhd $here/RDP_raster.vhd $here/RDP_pipeline.vhd $here/RDP_TexTile.vhd $here/RDP_TexSingle.vhd $here/RDP_raster_perspcorr.vhd"
            for f in "$root"/study/console/*.vhd "$root"/rtl/*.vhd; do [[ " $rtl" == */$(basename "$f")* ]] || rtl+=" $f"; done
            [[ $kind == new ]] || { cp "$root/build/n64/src/rtl/RDP_command.vhd" "$d/rtl/"; python3 "$here/../ae350/edit.py" "$d/rtl/RDP_command.vhd"; rtl+=" $d/rtl/RDP_command.vhd"; }
            top=$here/n64top.vhd cpp=player; ver="$root/rtl/gowin/altera.v $here/n64_mem.v $here/n64_nine.v $here/n64_pic.v $here/n64_snd.v $here/n64_sys.v $here/wii_pad.v $here/n64_save.v"; [[ $kind == new ]] || ver+=" $here/../rsp/setup.v"
            lib="$d/obj_t/libVddr3_time.a -CFLAGS -I$d/obj_t";;
    esac
    cd "$root/build/n64"; wd=wrdp_$kind; f="--std=08 -frelaxed --workdir=$wd -P$wd"
    bash lib.sh $wd $rtl; ghdl -a $f "$top" 2>&1 | { grep error || true; }
    yosys -m ghdl -ql "$d/elab.log" -p "ghdl --latches $f -guse2Xclock='$two' -gis_simu='1' n64top; proc; opt_clean; delete =A:blackbox; write_verilog -noattr $d/n64top.v" >/dev/null 2>&1
    cd "$d"; cp "$root/build/pif.hex" .
    [[ -z ${lib:-} ]] || verilator --cc --build -j 4 -O3 -Wno-fatal -Wno-lint --prefix Vddr3_time --Mdir obj_t "$here/ddr3_time.v" "$root/rtl/ddr3/ddr3_ctl.v" >build_t.log 2>&1 || { grep -i error build_t.log; exit 1; }
    verilator --cc --exe --build -j 12 -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN --no-assert -DSIM --Mdir obj \
        --top-module ${two_top:-n64_sys} -CFLAGS "-O2 -march=native $([[ $kind != old ]] || echo -DOLD)" -o "$d/sim" "$here/$cpp.vlt" "$here/$cpp.cpp" ${lib:-} n64top.v $ver >build.log 2>&1 || { grep -i error build.log | head; exit 1; }
fi
cd "$d"; export TRACES=${TRACES:-} LIM=${LIM:-9000000} EV=1000000000 kind
printf '%s\n' $frames | xargs -P "${JOBS:-12}" -I{} sh -c 'n=$(basename {} .rdp); RDP={} OUT=$n ${TRACES:+env CPU=$TRACES/$n.cpu} ./sim ../../hello.z64 pif.hex 2>/dev/null | grep -aoE "[0-9]+ ticks|stuck.*|sdram:.*|.* ran over|.* came late|(reads|writes) .*" | sed "s/^/$n /"' | sort | tee ticks.txt

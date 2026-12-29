#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# synth.sh DESIGN.il TOP OUT.json UNIT[=ABC,WIDTH]...: a design for the GW5A, the LUT
# mapping of each unit named (a module, or its name up to the hash GHDL gave it) in a
# process of its own, and of what is left. As one piece it takes far longer, and ABC
# has one delay to aim at: a fast part mapped with a slow one is not made fast.
#   ABC, REST   abc9's arguments and the widest LUT, for units with none and for the rest
#   EXTRA, HEX  Verilog to read beside DESIGN.il, and files for its $readmemh
#   SET         "MODULE NAME=VALUE..." parameters, lines
#   REUSE       an earlier OUT.json.d, for the units in it whose module has not changed
#   LEAVE_OUT   units to join empty, their outputs zero
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/.." && pwd); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
il=$(realpath "$1") top=$2 out=$(realpath -m "$3"); shift 3; d=$out.d; rm -rf "$d"; mkdir -p "$d"
[[ -z ${HEX:-} ]] || cp $HEX "$d/"
cd "$d"
lib="read_verilog -specify -lib +/gowin/cells_sim.v; read_verilog -specify -lib +/gowin/cells_xtra_gw5a.v"
map() {     # NAME ABC,WIDTH: from NAME.il to NAME.net.il; pads only with the rest
    local pads=-noiopads abc=${2%,*} wide=${2##*,} m=$1; [[ $1 == rest ]] && { pads=; m=$top; }
    yosys -ql "$1.log" -p "read_rtlil $1.il; $lib; hierarchy -check -top $m; flatten; opt; wreduce; peepopt; opt_clean; techmap -map $root/measure/mulmap.v
        synth_gowin -family gw5a $pads -nodsp -top $m -run coarse:map_ram; memory_map -rom-only
        synth_gowin -family gw5a $pads -nodsp -top $m -run map_ram:map_luts
        read_verilog -icells -lib -specify +/abc9_model.v; abc9 -maxlut $wide $abc; clean
        synth_gowin -family gw5a $pads -top $m -run map_cells:check
        select $m; write_rtlil -selected $1.net.il; select -clear; tee -q -o $1.stat stat" >"$1.err" 2>&1 || { echo "$1 failed"; grep ERROR "$1.err" "$1.log" | head -3; return 1; }
}
set_=; while read -r m p; do [[ -z $m ]] || for q in $p; do set_+="chparam -set ${q/=/ } $m; "; done; done <<<"${SET:-}"
yosys -ql all.log -p "read_rtlil $il; $lib; read_verilog -defer -sv $root/rtl/gowin/altera.v; ${EXTRA:+read_verilog -sv $EXTRA;} $set_ hierarchy -check -top $top; proc; opt_clean; write_rtlil whole.il" >all.err 2>&1 || { grep -h ERROR all.err; exit 1; }
# what is constant or unused at a unit's edge, before the units are cut apart. opt_hier stops at
# a port joined to nothing, and opt_clean at a start value on a wire that no flip-flop drives any more.
# KEEP names modules to leave as they are
sed -i -E '/^ +connect \\[^ ]+ \{ \}$/d' whole.il
yosys -ql hier.log -p "read_rtlil whole.il; select -set c * ${KEEP:-} %D; opt_hier @c; opt_expr @c; opt_hier @c; opt_expr @c; opt_hier @c
    select -set q t:\$*ff* t:\$*latch* %u %co1:+[Q]; tee -q -o noinit.txt select -list a:init @c %i @q %d; setattr -unset init a:init @c %i @q %d; opt_clean @c; write_rtlil all.il" >hier.err 2>&1 || { grep -h ERROR hier.err; exit 1; }
unit=() how=() real=()
for u in "$@"; do
    h=${ABC:--W 500},4; [[ $u == *=* ]] && h=${u#*=}; u=${u%%=*}
    m=$(grep -E "^module .${u}(_Barch(_[0-9a-f]{40})?)?\$" all.il | sed "s/module .//"); [[ -n $m ]] || { echo "no module $u"; exit 1; }
    unit+=("$u") how+=("$h") real+=("$m")
done
for i in "${!unit[@]}" rest; do
    b=; for j in "${!unit[@]}"; do [[ $j == "$i" ]] || b+="blackbox ${real[$j]}; "; done
    if [[ $i == rest ]]; then n=rest m=$top r=; else n=${unit[$i]} m=${real[$i]} r="rename $m $n;"; fi
    yosys -ql "$n.cut.log" -p "read_rtlil all.il; $b hierarchy -check -top $m; opt_clean; $r write_rtlil $n.il" >/dev/null 2>&1 || echo "$n: not cut" &
done; wait
for i in "${!unit[@]}"; do u=${unit[$i]}
    # yosys numbers cells and wires as it goes, so sources elsewhere can change a file that is the same
    if [[ -n ${REUSE:-} && -f $REUSE/$u.net.il ]] && cmp -s "$REUSE/$u.how" <(echo "${how[$i]}") && cmp -s "$REUSE/$u.il" "$u.il"; then cp "$REUSE/$u.net.il" .; echo "$u: as before"; else map "$u" "${how[$i]}" & fi
    echo "${how[$i]}" >"$u.how"
done; map rest "${REST:--W 500,4}" & wait
# one netlist of them all
join=; for i in "${!unit[@]}"; do u=${unit[$i]}
    cut_=; [[ " ${LEAVE_OUT:-} " == *" $u "* ]] && cut_="cd $u; delete c:*; setundef -undriven -zero; cd;"
    join+="read_rtlil $u.net.il; $cut_ rename $u ${real[$i]}; "
done
yosys -ql join.log -p "read_rtlil rest.net.il; $join $lib; hierarchy -check -top $top; flatten; opt_clean; check; blackbox =A:whitebox; tee -q -o $out.stat stat; write_json $out" >join.err 2>&1 || { grep ERROR join.err; exit 1; }
# (loops: fpga/loops.py, on the result; the RDP's VHDL has some that do not survive)
grep -hE 'conflicting drivers|has no driver' ./*.log && exit 1; exit 0

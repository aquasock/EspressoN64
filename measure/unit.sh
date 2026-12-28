# SPDX-License-Identifier: GPL-3.0-or-later
# unit.sh NEWNAME ENTITY WORKDIR ABC-ARGS: elaborate, synthesise, place; no routing
n=$1 e=$2 w=$3 abc=$4; g=; grep -q use2Xclock <(sed -n "/^entity $e is/,/port/p" src/rtl/$e.vhd) && g="-guse2Xclock='1'"
yosys -m ghdl -ql /dev/null -p "ghdl --latches --std=08 -frelaxed --workdir=$w -P$w $g $e; hierarchy -auto-top; proc; flatten; opt; wreduce; peepopt; opt_clean; delete =A:blackbox; write_rtlil u/$n.f.il" 2>u/$n.e0 >&2 || { grep -i "error\|raised" u/$n.e0; exit 1; }
python3 -I harness.py $n >/dev/null
yosys -ql u/$n.3.log -p "read_rtlil u/$n.f.il; read_verilog models.v; read_verilog -sv u/$n.h.v; read_verilog -specify -lib +/gowin/cells_sim.v; read_verilog -specify -lib +/gowin/cells_xtra_gw5a.v; hierarchy -top harness; proc; flatten; opt; techmap -map mulmap.v; synth_gowin -family gw5a -nodsp -run coarse:map_ram; memory_map -rom-only; synth_gowin -family gw5a -nodsp -run map_ram:map_luts; read_verilog -icells -lib -specify +/abc9_model.v; abc9 -maxlut 8 $abc; clean; synth_gowin -family gw5a -run map_cells:; write_json u/$n.json3" >u/$n.e3 2>&1 || { grep ERROR u/$n.e3; exit 1; }
b=${n%%_*}; cp u/$b.cst u/$n.cst; for s in ${SEEDS:-1}; do bash place.sh $n $s; done

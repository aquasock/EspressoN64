#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# [SB=12] speed.sh SEED...: cpu.v alone, its second cache of 2^SB sets of 64 bytes, mapped, placed and routed, a seed a process; nextpnr's own figure.
# STA=1 keeps every net's delay in 12.SEED.sta, by TinyVCMI's tools/ddr3_sta.py; "SYS_NS=14.4 python3 fpga/sta.py" on that
# is the stricter figure, with the clock's own arrival and the multipliers in it.
# NEXTPNR_HIMBAECHEL and APICULA_FORK as in the README: timing.patch must be in the nextpnr.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); source "$root/tools/env.sh"
out=$root/build/study_cpu; mkdir -p "$out"; cd "$here"
PATH=$OSS_CAD_SUITE/bin:$PATH yosys -ql "$out/yosys.log" -p "read_verilog -sv cpu.v core.v fp.v md.v sys.v l2.v harness.v; chparam -set SB ${SB:-12} harness; read_verilog -specify -lib +/gowin/cells_sim.v; read_verilog -specify -lib +/gowin/cells_xtra_gw5a.v; hierarchy -top harness; proc; flatten; opt; wreduce; peepopt; opt_clean; techmap -map ../../measure/mulmap.v
    synth_gowin -family gw5a -nodsp -top harness -run coarse:map_luts; read_verilog -icells -lib -specify +/abc9_model.v; abc9 -maxlut ${WIDTH:-6} -W 500; clean
    synth_gowin -family gw5a -top harness -run map_cells:; write_json $out/cpu${SB:-12}.json" >"$out/yosys.err" 2>&1 || { grep -h ERROR "$out/yosys.err"; exit 1; }
python3 "$root/fpga/slots.py" "$out/cpu${SB:-12}.json" harness 2>/dev/null | tail -n 1 || true
[ $# = 0 ] && exit
set +u; source "${TINYVCMI:-$root/../TinyVCMI}/tools/openflow_env.sh"; set -u
for s in "$@"; do (TINYVCMI_STA_DUMP=$out/${SB:-12}.$s.sta "$nextpnr_himbaechel" --placer-heap-beta 0.7 --json "$out/cpu${SB:-12}.json" --device "$gowin_device" --vopt cst=cpu.cst --sdc cpu.sdc --seed "$s" --timing-allow-fail ${STA:+--post-route "${TINYVCMI:-$root/../TinyVCMI}/tools/ddr3_sta.py"} >"$out/${SB:-12}.$s.log" 2>&1 || true
    echo "seed $s: $(grep 'Max freq' "$out/${SB:-12}.$s.log" | tail -n 1 | grep -oE '[0-9.]+ MHz' | head -n 1)") & done; wait

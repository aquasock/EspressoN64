#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# [SB=12] speed.sh SEED...: cpu.v alone, its second cache of 2^SB sets of 64 bytes, mapped, placed and routed, a seed a process; nextpnr's own figure.
# NEXTPNR_HIMBAECHEL and APICULA_FORK as in the README: timing.patch must be in the nextpnr.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); source "$root/tools/env.sh"
out=$root/build/study_core; mkdir -p "$out"; cd "$here"
PATH=$OSS_CAD_SUITE/bin:$PATH yosys -ql "$out/yosys.log" -p "read_verilog -sv cpu.v core.v l2.v harness.v; chparam -set SB ${SB:-12} harness; read_verilog -specify -lib +/gowin/cells_sim.v; read_verilog -specify -lib +/gowin/cells_xtra_gw5a.v; hierarchy -top harness; proc; flatten; opt
    synth_gowin -family gw5a -nodsp -top harness -run coarse:map_luts; read_verilog -icells -lib -specify +/abc9_model.v; abc9 -maxlut ${WIDTH:-6} -W 500; clean
    synth_gowin -family gw5a -top harness -run map_cells:; write_json $out/core${SB:-12}.json" >"$out/yosys.err" 2>&1 || { grep -h ERROR "$out/yosys.err"; exit 1; }
set +u; source "${TINYVCMI:-$root/../TinyVCMI}/tools/openflow_env.sh"; set -u
for s in "$@"; do ("$nextpnr_himbaechel" --placer-heap-beta 0.7 --json "$out/core${SB:-12}.json" --device "$gowin_device" --vopt cst=core.cst --sdc core.sdc --seed "$s" --timing-allow-fail >"$out/${SB:-12}.$s.log" 2>&1 || true
    echo "seed $s: $(grep 'Max freq' "$out/${SB:-12}.$s.log" | tail -n 1 | grep -oE '[0-9.]+ MHz' | head -n 1)") & done; wait

#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# setup_speed.sh SEED...: setup.v alone behind shift registers, its slots, and routed a seed a process; nextpnr's own figure. As study/cpu/speed.sh.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); source "$root/tools/env.sh"; o=$root/build/rsp; mkdir -p "$o"; cd "$o"
cat >harness.v <<'V'
module harness (input wire clk, input wire din, output reg dout);
    reg [66:0] i; reg [65:0] q; wire [63:0] d; wire v, r;
    setup u (.clk(clk), .rst(i[66]), .in_d(i[63:0]), .in_v(i[64]), .in_r(r), .out_d(d), .out_v(v), .out_r(i[65]));
    always @(posedge clk) begin i <= {i[65:0], din}; q <= i[0] ? {r, v, d} : q >> 1; dout <= q[0]; end
endmodule
V
PATH=$OSS_CAD_SUITE/bin:$PATH yosys -ql setup_y.log -p "read_verilog -sv $here/setup.v harness.v; read_verilog -specify -lib +/gowin/cells_sim.v; read_verilog -specify -lib +/gowin/cells_xtra_gw5a.v; hierarchy -top harness; proc; flatten; opt; wreduce; peepopt; opt_clean; techmap -map $root/measure/mulmap.v
    synth_gowin -family gw5a -nodsp -top harness -run coarse:map_luts; read_verilog -icells -lib -specify +/abc9_model.v; abc9 -maxlut 6 -W 500; clean
    synth_gowin -family gw5a -top harness -run map_cells:; write_json setup.json" >setup_y.err 2>&1 || { grep -h ERROR setup_y.err; exit 1; }
python3 "$root/fpga/slots.py" setup.json harness 4
python3 -c 'import json,collections; print({k: v for k, v in collections.Counter(c["type"] for c in json.load(open("setup.json"))["modules"]["harness"]["cells"].values()).items() if k[:3] in ("MUL", "SDP", "DPB", "pRO", "RAM", "DFF")})'
set +u; source "${TINYVCMI:-$root/../TinyVCMI}/tools/openflow_env.sh"; set -u
for s in "$@"; do ("$nextpnr_himbaechel" --placer-heap-beta 0.7 --json setup.json --device "$gowin_device" --vopt cst="$root/study/cpu/cpu.cst" --sdc "$root/study/cpu/cpu.sdc" --seed "$s" --timing-allow-fail >"setup.$s.log" 2>&1 || true
    echo "seed $s: $(grep 'Max freq' "setup.$s.log" | tail -n 1 | grep -oE '[0-9.]+ MHz' | head -n 1)") & done; wait

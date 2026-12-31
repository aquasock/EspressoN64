#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# ddr3_only.sh OUT MDIV ODIV [SEED...]: the DDR3 of top.v without the console, its
# memory clock 50 MHz * MDIV / ODIV, in a few minutes. It says how it trained.
# STORM=1: with study/ddr3/storm.v in the console's place.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); mkdir -p "$1"; out=$(realpath "$1") m=$2 o=$3; shift 3
cd "$root"; : >"$out/none.il"
{ echo '`define NO_N64'; [[ -z ${STORM:-} ]] || echo '`define STORM'; echo "\`define MDIV $m"; echo "\`define ODIV $o"; cat "$here/top.v"; } >"$out/top.v"
awk -v p="$(python3 -c "print(20.0*$o/$m)")" '/mclk/ {$5=sprintf("%.3f",p)} /pclk/ {$5=sprintf("%.3f",4*p)} !/clk1x/' "$here/open.sdc" >"$out/open.sdc"
files="$(echo rtl/ddr3/*.v | sed "s#rtl/#$root/rtl/#g") $root/rtl/gowin/ddr3_say.v $root/rtl/gowin/mul_probe.v ${STORM:+$root/study/ddr3/storm.v} $out/top.v"
if [[ -n ${AS_TANG:-} ]]; then      # EspressoTang's own recipe, to compare with
    source tools/env.sh
    PATH=$OSS_CAD_SUITE/bin:$PATH yosys -ql "$out/tang.log" -p "read_verilog -sv $files; chparam -set AUTOTRAIN 1 wr_core; chparam -set CPU 1 -set AUTO 1 ctrl_glue
        synth_gowin -family gw5a -top top -run :map_luts; sort; read_verilog -icells -lib -specify +/abc9_model.v; abc9 -maxlut 8 -W 3000 -D 9000; clean
        synth_gowin -family gw5a -top top -run map_cells:; write_json $out/top.json" >"$out/tang.err" 2>&1
else
    EXTRA=$files SET=$'wr_core AUTOTRAIN=1 DIAG=0\nctrl_glue CPU=1 AUTO=1' REST="-W 3000 -D 9000,8" KEEP='top *wr_core* *ctrl_glue* *ddr3_* *dfi_phy* *rd_align* *rd_check* *uart_* *async_queue* *bnd_ff*' \
        bash fpga/synth.sh "$out/none.il" top "$out/all.json"
    python3 fpga/pair_ffs.py "$out/all.json" "$out/top.json" top '(bnd_lo|bnd_hi)[[]|core[.]rb_neg' 2>/dev/null
fi
python3 fpga/n64/ddr3_boundary_check.py "$out/top.json"
SDC=$out/open.sdc bash "$here/pnr.sh" "$out/top.json" "$out" "${@:-1}"

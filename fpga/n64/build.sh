#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# build.sh: the board's netlist, build/syn/top.json, from MiSTer's console
# (measure/setup.sh), rtl/ and boot/. Then pnr.sh. LEAVE_OUT=rdp and REUSE= as synth.sh.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); out=${OUT:-$root/build/syn}; mkdir -p "$out"; cd "$root"
[[ -n ${REUSE:-} && -f $out/n64.v.il ]] || USE2X=0 WORK=ws bash sim/elab.sh "$out/n64.v"
bash boot/build.sh "$root/build/pif.hex"
fast="-W 3000 -D 9000,8"       # what is on the DDR3's 100 MHz, as EspressoTang maps it
EXTRA="$(echo "$root"/rtl/ddr3/*.v) $root/rtl/gowin/n64_mem.v $root/rtl/gowin/n64_sys.v $root/rtl/gowin/ddr3_say.v $root/rtl/gowin/n64_hdmi.v $root/rtl/gowin/dvi_tx.v $here/top.v" HEX=$root/build/pif.hex \
    SET=$'wr_core AUTOTRAIN=1 DIAG=0\nctrl_glue CPU=1 AUTO=1' REST=$fast KEEP='top *wr_core* *ctrl_glue* *ddr3_* *dfi_phy* *rd_align* *rd_check* *uart_* *async_queue* *n64_mem* *bnd_ff*' \
    bash fpga/synth.sh "$out/n64.v.il" top "$out/all.json" cpu rsp rdp vi n64_hdmi     # the DDR3's parts split off were slower
python3 fpga/pair_ffs.py "$out/all.json" "$out/top.json" top "${UNPAIRED:-(bnd_lo|bnd_hi)[[]|core[.]rb_neg}"
python3 fpga/n64/ddr3_boundary_check.py "$out/top.json"; python3 fpga/loops.py "$out/top.json" top; python3 fpga/slots.py "$out/top.json" top 0

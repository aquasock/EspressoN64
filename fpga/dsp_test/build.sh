#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# build.sh [SEED]: build the multiplier test core into build/dsp_test/sSEED, with EspressoTang's file for `core`.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd)
source "$root/tools/env.sh"
out=$root/build/dsp_test/s${1:-1}; mkdir -p "$out"
# Through RTLIL: read as Verilog, Yosys elaborates the top again at the end of
# synthesis, for the DSP cells' parameters, and slow_mul is gone by then.
export TT_YOSYS_READ="read_verilog -lib +/gowin/cells_xtra_gw5a.v
    read_verilog -sv $here/dsp_test.v $here/slow_mul.v
    hierarchy -check -top dsp_test; proc; flatten; delete =A:blackbox
    write_rtlil $out/read.il; design -reset; read_rtlil $out/read.il"
bash "$tt_build" -t dsp_test -c "$here/dsp_test.cst" -s "$here/dsp_test.sdc" -o "$root/build/dsp_test/s${1:-1}" -S "${1:-1}" -- "$here/dsp_test.v" "$here/slow_mul.v"
python3 "$n64_git/EspressoTang/tools/core_file.py" "$root/build/dsp_test/s${1:-1}/dsp_test.fs" "$root/build/dsp_test/s${1:-1}/dsptest${1:-1}.core"

#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# How long a 32-byte read waits in the DDR3 controller, alone and beside other traffic.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
mkdir -p "$root/build/study_ddr3"; cd "$root/build/study_ddr3"
verilator --cc --exe --build -j 4 -O3 -Wno-fatal -Wno-lint --top-module t --prefix Vt "$here/latency.v" "$root/rtl/ddr3/ddr3_ctl.v" "$here/latency.cpp" >verilator.log 2>&1 || { grep -i error verilator.log; exit 1; }
obj_dir/Vt

#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# check.sh [PROGRAMS]: core.v runs random programs, compared with an interpreter (tb.cpp).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
mkdir -p "$root/build/study_core"; cd "$root/build/study_core"
verilator --cc --exe --build -j 8 -O3 -Wno-fatal -Wno-lint -Wno-style --x-assign unique --x-initial unique "$here/core.v" "$here/tb.cpp" -o tb >verilator.log 2>&1 || { grep -i error verilator.log; exit 1; }
obj_dir/tb "${1:-20}"

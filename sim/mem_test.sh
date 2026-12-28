#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# mem_test.sh [SEED...]: build and run sim/mem_tb.cpp.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$here/..; source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
mkdir -p "$root/build/mem"; cd "$root/build/mem"
verilator --cc --exe --build -j 8 -O3 --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style --top-module n64_mem --Mdir obj -CFLAGS -O2 -o "$PWD/mem_tb" "$here/mem_tb.cpp" "$root/rtl/gowin/n64_mem.v" >build.log 2>&1 || { grep -E "rror" build.log | head; exit 1; }
for s in "${@:-1}"; do ./mem_tb "$s" & done; wait

#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# check.sh [PROGRAMS [SB [JOBS]]]: cpu.v runs random programs, compared with an interpreter (tb.cpp), JOBS processes
# with seeds of their own. The second cache has 2^SB sets of 64 bytes, 12 by default; small ones try it harder.
# LEN=9000 makes programs larger than the first code cache; KINDS=N leaves kinds of instructions out, as in tb.cpp.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
sb=${2:-12}; out=$root/build/study_cpu/sb$sb; mkdir -p "$out"; cd "$out"
verilator --cc --exe --build -j 8 -O3 -Wno-fatal -Wno-lint -Wno-style --x-assign unique --x-initial unique --public-flat-rw -GSB="$sb" --top-module cpu \
    "$here"/{cpu,core,fp,md,sys,l2}.v "$here/tb.cpp" -o tb >verilator.log 2>&1 || { grep -i error verilator.log; exit 1; }
seq 1 "${3:-1}" | xargs -P "${3:-1}" -I{} obj_dir/tb "${1:-20}" {}

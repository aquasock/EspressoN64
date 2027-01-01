#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# setup.sh [PACK]: setup.v against exact sums, on random triangles and on those of a pack's display lists (setup_tb.cpp).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH; o=$root/build/rsp; mkdir -p "$o"
gcc -O2 -w -DFABRIC -c "$here/geo.c" -o "$o/geo_pc.o"; gcc -O2 -w -c "$here/s2d.c" -o "$o/s2d_pc.o"
verilator --cc --exe --build -j 8 -O3 --x-assign unique --x-initial unique -Wno-fatal -Wno-lint --Mdir "$o/obj" --top-module setup -CFLAGS "-O2 -I$here" -o "$o/setup_tb" "$here/setup.v" "$here/setup_tb.cpp" "$o/geo_pc.o" "$o/s2d_pc.o" >"$o/setup.log" 2>&1 || { grep -iA3 error "$o/setup.log" | head -30; exit 1; }
"$o/setup_tb" "$@"

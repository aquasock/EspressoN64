#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# sim/build.sh: build/sim/n64_sim from what elab.sh wrote. THREADS=n for a run on n threads.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$here/..; source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
cd "${DIR:-$root/build/sim}"
verilator --cc --exe --build -j 16 -O3 --x-assign 0 --x-initial 0 --threads "${THREADS:-1}" -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN \
    -DSIM --top-module n64top --Mdir "obj${THREADS:-1}" -CFLAGS "-O3 -march=native -fno-stack-protector" --no-assert ${VERI:-} -o "$PWD/n64_sim${THREADS:-}" \
    "$here/public.vlt" "$here/n64_sim.cpp" n64top.v "$root/rtl/gowin/altera.v" "$@"

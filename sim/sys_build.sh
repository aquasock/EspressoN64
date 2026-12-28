#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# sim/sys_build.sh: sys_sim in build/sys or DIR, from the n64top.v there (elab.sh with USE2X=0 SIMU=1) and rtl/gowin.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$here/..; source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
d=${DIR:-$root/build/sys}; mkdir -p "$d"; cd "$d"; cp "$root/build/pif.hex" .
cat > pub.vlt <<'V'
`verilator_config
public_flat_rw -module "n64_sys" -var "ls"
public_flat_rw -module "n64_sys" -var "size"
public_flat_rd -module "n64_mem" -var "st"
public_flat_rd -module "n64_mem" -var "s_adr"
public_flat_rd -module "n64_mem" -var "s_rnw"
public_flat_rd -module "n64_mem" -var "s_tog"
public_flat_rd -module "n64_mem" -var "s_seen"
public_flat_rd -module "n64_mem" -var "c_room"
public_flat_rd -module "n64_mem" -var "open"
public_flat_rd -module "n64_mem" -var "ask"
public_flat_rd -module "n64_mem" -var "beats"
public_flat_rd -module "memorymux_Barch" -var "mem_address"
public_flat_rd -module "memorymux_Barch" -var "mem_rnw"
public_flat_rd -module "memorymux_Barch" -var "mem_request"
public_flat_rd -module "memorymux_Barch" -var "mem_done"
V
verilator --cc --exe --build -j 16 -O3 --x-assign 0 --x-initial 0 --threads "${THREADS:-4}" -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN --no-assert \
    -DSIM --top-module n64_sys --Mdir obj -CFLAGS "-O3 -march=native -fno-stack-protector" -o "$PWD/sys_sim" \
    pub.vlt "$here/sys_sim.cpp" n64top.v "$root"/rtl/gowin/{altera,n64_mem,n64_sys}.v

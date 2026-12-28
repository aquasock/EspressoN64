#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# pnr.sh NETLIST.json OUT_DIR SEED...: place, route, time and pack, a seed a process,
# as EspressoTang's fpga/core/build.sh does. Needs TinyVCMI beside this repository.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd); vcmi=${TINYVCMI:-$here/../../../TinyVCMI}; vcmi=$(cd "$vcmi" && pwd)
export PYTHONDONTWRITEBYTECODE=1; source "$vcmi/tools/openflow_env.sh"; export PLACE_DIR=$here
json=$(realpath "$1"); out=$(realpath -m "$2"); shift 2
one() {
    local s=$1 d=$out/s$1; mkdir -p "$d"
    TINYVCMI_STA_DUMP=$d/sta.json "$nextpnr_himbaechel" --json "$json" --write "$d/routed.json" --device "$gowin_device" \
        --freq 50 --seed "$s" --vopt "cst=$here/top.cst" --sdc "${SDC:-$here/open.sdc}" --timing-allow-fail \
        --placer-heap-beta "${BETA:-0.7}" ${NEXTPNR_EXTRA:-} --pre-place "$here/place.py" --post-route "$vcmi/tools/ddr3_sta.py" >"$d/nextpnr.log" 2>&1 ||
        { echo "seed $s: FAIL nextpnr: $(grep -h ERROR "$d/nextpnr.log" | head -1)"; return; }
    grep -qE 'matched no objects|Cell .* not found' "$d/nextpnr.log" && { echo "seed $s: FAIL a constraint matched nothing"; return; }
    "$oss_suite/py3bin/python3" -m apycula.gowin_pack -d "$gowin_family" --ready_as_gpio --done_as_gpio \
        --ddr3-context "$vcmi/fpga/ddr3/ddr3_balls.json" -o "$d/n64.fs" "$d/routed.json" >"$d/pack.log" 2>&1 ||
        { echo "seed $s: FAIL pack"; return; }
    (cd "$vcmi/tools" && python3 ddr3_image_check.py "$d/n64.fs" --exact-lanes \
        --vendor "$vcmi/build/ddr3_ctrl/vendor/impl/pnr/probe.fs") >"$d/check.log" 2>&1 ||
        { echo "seed $s: FAIL DDR3 settings"; return; }
    echo "seed $s: packed"; grep -E "Max frequency|hold" "$d/nextpnr.log" | tail -12
}
for s in "$@"; do one "$s" & done; wait

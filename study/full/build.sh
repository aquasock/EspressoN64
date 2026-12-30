#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# build.sh SEED...: study/rdp's console with study/cpu's CPU in the place of MiSTer's, to see whether it fits and how fast
# each part goes. Not an image to run: the RSP is left out and the clocks are not those of the PLL. The CPU is asked for
# 71.4 MHz and judged at 69.4. ONLY=netlist stops before routing, ONLY=pnr routes the netlist that is there.
# The same tools and settings as study/rdp/build.sh; no more seeds than memory allows. A seed whose log stands still for
# STUCK minutes (30) is stopped: some never end their placement.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); w=$root/build/study_full; mkdir -p "$w/syn"
source "$root/tools/env.sh"; TINYVCMI=${TINYVCMI:-$root/../TinyVCMI}; export TINYVCMI
if [[ ${ONLY:-} != pnr ]]; then
    rm -rf "$w/t"; mkdir "$w/t"; cd "$root"; cp -r fpga rtl boot sim tools measure study "$w/t/"; ln -s "$root/build" "$w/t/build"; (cd "$w/t"; patch -sp1 <"$root/study/console/clocks.patch")
    cd "$w/t"; cp study/console/*.vhd rtl/; python3 study/rdp/board.py "$w/t"; python3 "$here/board.py" "$w/t"
    sed -i 's/cpu rsp rdp vi n64_hdmi/"cpu=-W 500,6" rsp rdp vi n64_pic/' fpga/n64/build.sh; sed -i 's/^\[\[ -n .*|| USE2X/USE2X/; s/WORK=ws/WORK=wstudyfull/' fpga/n64/build.sh
    [[ -n ${LAST:-} ]] && export REUSE=$LAST
    export OUT=$w/syn LEAVE_OUT=rsp; RTL=$(ls "$w"/t/rtl/*.vhd); export RTL; bash fpga/n64/build.sh
fi
[[ ${ONLY:-} == netlist ]] && exit
cp "$root/fpga/n64/place.py" "$w/t/fpga/n64/"; cd "$w/t"
(while sleep 20; do for s in "$@"; do
    [[ -n $(find "$w/pnr/s$s/nextpnr.log" -mmin +"${STUCK:-30}" 2>/dev/null) ]] && pkill -f "$w/pnr/s$s/routed.json" && echo "seed $s stood still, stopped"
done; done) & watch=$!; trap 'kill $watch 2>/dev/null' EXIT
LOCK=regs CONSOLE_X=30 RAM_X=13 DDR3_X=80 SDC=$here/clocks.sdc bash fpga/n64/pnr.sh "$w/syn/top.json" "$w/pnr" "$@"
for s in "$@"; do echo "seed $s"; python3 fpga/sta.py "$w/pnr/s$s/sta.json" || true; done

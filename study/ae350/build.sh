#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# build.sh SEED...: study/full's console, the AE350 in the place of the RSP and the triangle setup in the RDP, to see whether it
# fits and how fast each part goes. The DDR3's core without its diagnostics (trim.py). On the PLLs' true clocks (board.py).
# ONLY=netlist stops before routing, ONLY=pnr routes the netlist that is there, PNR= to another place. No more than 8 seeds at once.
# A seed whose log stands still for STUCK minutes (30) is stopped: some never end their placement.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); w=$root/build/study_ae350 p=${PNR:-$root/build/study_ae350/pnr}; mkdir -p "$w/syn"
source "$root/tools/env.sh"; TINYVCMI=${TINYVCMI:-$root/../TinyVCMI}; export TINYVCMI
if [[ ${ONLY:-} != pnr ]]; then
    rm -rf "$w/t"; mkdir "$w/t"; cd "$root"; cp -r fpga rtl boot sim tools measure study "$w/t/"; ln -s "$root/build" "$w/t/build"; (cd "$w/t"; patch -sp1 <"$root/study/console/clocks.patch")
    cd "$w/t"; cp study/console/*.vhd rtl/; python3 study/rdp/board.py "$w/t"; python3 "$root/study/full/board.py" "$w/t"; python3 "$here/board.py" "$w/t"; rm -rf "$w/untrimmed"; mkdir -p "$w/untrimmed/rtl"; cp -r rtl/ddr3 "$w/untrimmed/rtl/"; python3 "$here/trim.py" "$w/t"
    bash "$here/hdmi.sh" "$w/t/hdmi_sound.v"
    sed -i 's/cpu rsp rdp vi n64_hdmi/"cpu=-W 500,6" rsp rdp vi n64_pic/; s/^\[\[ -n .*|| USE2X/USE2X/; s/WORK=ws/WORK=wstudyae350/' fpga/n64/build.sh
    [[ -n ${LAST:-} ]] && export REUSE=$LAST
    export OUT=$w/syn; RTL=$(ls "$w"/t/rtl/*.vhd); export RTL; bash fpga/n64/build.sh
fi
[[ ${ONLY:-} == netlist ]] && exit
cp "$root/fpga/n64/place.py" "$w/t/fpga/n64/"; cd "$w/t"
(while sleep 20; do for s in "$@"; do
    [[ -n $(find "$p/s$s/nextpnr.log" -mmin +"${STUCK:-30}" 2>/dev/null) ]] && pkill -f "$p/s$s/routed.json" && echo "seed $s stood still, stopped"
done; done) & watch=$!; trap 'kill $watch 2>/dev/null' EXIT
LOCK=regs CONSOLE_X=30 RAM_X=0 DDR3_X=80 SDC=$here/clocks.sdc bash fpga/n64/pnr.sh "$w/syn/top.json" "$p" "$@"
for s in "$@"; do echo "seed $s"; [[ -s $p/s$s/sta.json ]] && python3 fpga/sta.py "$p/s$s/sta.json" || true; done

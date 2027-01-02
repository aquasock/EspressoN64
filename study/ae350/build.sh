#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# build.sh SEED...: study/full's console, the AE350 in the place of the RSP and the triangle setup in the RDP, to see whether it
# fits and how fast each part goes. The DDR3's core without its diagnostics (trim.py). On the PLLs' true clocks (board.py).
# ONLY=netlist stops before routing, ONLY=pnr routes the netlist that is there, PNR= to another place. No more than 8 seeds at once.
# HD=1: 1280x720 on the HDMI port, not 640x480. NAME= another folder of build/ than study_ae350.
# The router and the database with fpga/nextpnr/'s and fpga/apicula/'s patches are build/npnr2 and build/apicula if nothing else is named.
# A seed with a clock on general wiring is stopped: it never ends (TOL-003).
# A seed whose log stands still for STUCK minutes (30) is stopped: some never end their placement.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); w=$root/build/${NAME:-study_ae350}; p=${PNR:-$w/pnr}; mkdir -p "$w/syn"
[[ -x $root/build/npnr2/nextpnr-himbaechel ]] && export NEXTPNR_HIMBAECHEL=${NEXTPNR_HIMBAECHEL:-$root/build/npnr2/nextpnr-himbaechel}
[[ -d $root/build/apicula ]] && export APICULA_FORK=${APICULA_FORK:-$root/build/apicula}
source "$root/tools/env.sh"
grep -q "(5, 'CLKOUT0')" "$APICULA_FORK/apycula/chipdb.py" || { echo "$APICULA_FORK lacks fpga/apicula/pll_clocks.patch"; exit 1; }
TINYVCMI=${TINYVCMI:-$root/../TinyVCMI}; export TINYVCMI
if [[ ${ONLY:-} != pnr ]]; then
    rm -rf "$w/t"; mkdir "$w/t"; cd "$root"; cp -r fpga rtl boot sim tools measure study "$w/t/"; ln -s "$root/build" "$w/t/build"; (cd "$w/t"; patch -sp1 <"$root/study/console/clocks.patch")
    cd "$w/t"; cp study/console/*.vhd rtl/; python3 study/rdp/board.py "$w/t"; python3 "$root/study/full/board.py" "$w/t"; python3 "$here/board.py" "$w/t"; rm -rf "$w/untrimmed"; mkdir -p "$w/untrimmed/rtl"; cp -r rtl/ddr3 "$w/untrimmed/rtl/"; python3 "$here/trim.py" "$w/t"
    bash "$here/hdmi.sh" "$w/t/hdmi_sound.v"
    sed -i 's/cpu rsp rdp vi n64_hdmi/"cpu=-W 500,6" rsp rdp vi n64_pic/; s/^\[\[ -n .*|| USE2X/USE2X/; s/WORK=ws/WORK=w'"${NAME:-studyae350}"'/' fpga/n64/build.sh
    [[ -n ${LAST:-} ]] && export REUSE=$LAST
    export OUT=$w/syn; RTL=$(ls "$w"/t/rtl/*.vhd); export RTL; bash fpga/n64/build.sh
fi
[[ ${ONLY:-} == netlist ]] && exit
cp "$root/fpga/n64/place.py" "$w/t/fpga/n64/"; cd "$w/t"
(while sleep 20; do for s in "$@"; do
    grep -qE "Failed to route net '(clk1x|clk93|pix|pclk|mclk)'" "$p/s$s/nextpnr.log" 2>/dev/null && pkill -f "$p/s$s/routed.json" && echo "seed $s has a clock on general wiring, stopped"
    [[ -n $(find "$p/s$s/nextpnr.log" -mmin +"${STUCK:-30}" 2>/dev/null) ]] && pkill -f "$p/s$s/routed.json" && echo "seed $s stood still, stopped"
done; done) & watch=$!; trap 'kill $watch 2>/dev/null' EXIT
LOCK=regs CONSOLE_X=30 RAM_X=0 DDR3_X=80 SDC=$w/t/clocks.sdc bash fpga/n64/pnr.sh "$w/syn/top.json" "$p" "$@"
for s in "$@"; do echo "seed $s"; [[ -s $p/s$s/sta.json ]] && python3 fpga/sta.py "$p/s$s/sta.json" || true; done

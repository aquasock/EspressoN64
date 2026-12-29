#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# build.sh SEED...: the console without its RSP, the CPU on a clock of its own, to see how fast each goes.
# It is not an image to run: with the RSP gone no game would. After measure/setup.sh. The CPU and the RDP
# are the files here, cut into shorter steps; clocks.patch changes the board's top. NEXTPNR_HIMBAECHEL and
# APICULA_FORK must have fpga/nextpnr/timing.patch and fpga/apicula/pll_clocks.patch. LAST=dir of an
# earlier all.json.d saves mapping what is as before; ONLY=netlist stops there.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); w=$root/build/study_console; mkdir -p "$w/syn"
source "$root/tools/env.sh"                     # the copy below is not beside the toolchain
rm -rf "$w/t"; mkdir "$w/t"; cd "$root"; cp -r fpga rtl boot sim tools measure study "$w/t/"; ln -s "$root/build" "$w/t/build"; (cd "$w/t"; patch -sp1 <"$here/clocks.patch")
cd "$w/t"; cp study/console/*.vhd rtl/
[[ -n ${LAST:-} ]] && export REUSE=$LAST
sed -i 's/cpu rsp rdp vi n64_hdmi/"cpu=-W 500,6" rsp rdp vi n64_hdmi/' fpga/n64/build.sh; sed -i 's/^\[\[ -n .*|| USE2X/USE2X/; s/WORK=ws/WORK=wstudy/' fpga/n64/build.sh
TINYVCMI=${TINYVCMI:-$root/../TinyVCMI}; export TINYVCMI; export OUT=$w/syn LEAVE_OUT=rsp; RTL=$(ls "$w"/t/rtl/*.vhd); export RTL; bash fpga/n64/build.sh; [[ ${ONLY:-} == netlist ]] && exit
LOCK=regs SDC=$here/clocks.sdc bash fpga/n64/pnr.sh "$w/syn/top.json" "$w/pnr" "$@"
for s in "$@"; do echo "seed $s"; python3 fpga/sta.py "$w/pnr/s$s/sta.json" || true; done

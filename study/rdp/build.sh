#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# build.sh SEED...: study/console's build with the RDP here, its SDRAM controller on the chip's pins and the
# changed read checker, to see how fast they go. Not an image to run, as there. The RDP is asked for 48 MHz
# and judged at 45. The same tools and settings as study/console/build.sh; no more seeds than memory allows.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); w=$root/build/study_rdp; mkdir -p "$w/syn"
source "$root/tools/env.sh"                     # the copy below is not beside the toolchain
rm -rf "$w/t"; mkdir "$w/t"; cd "$root"; cp -r fpga rtl boot sim tools measure study "$w/t/"; ln -s "$root/build" "$w/t/build"; (cd "$w/t"; patch -sp1 <"$root/study/console/clocks.patch")
cd "$w/t"; cp study/console/*.vhd rtl/; python3 study/rdp/board.py "$w/t"
[[ -n ${LAST:-} ]] && export REUSE=$LAST
sed -i 's/cpu rsp rdp vi n64_hdmi/"cpu=-W 500,6" rsp rdp vi n64_hdmi/' fpga/n64/build.sh; sed -i 's/^\[\[ -n .*|| USE2X/USE2X/; s/WORK=ws/WORK=wstudyrdp/' fpga/n64/build.sh
TINYVCMI=${TINYVCMI:-$root/../TinyVCMI}; export TINYVCMI; export OUT=$w/syn LEAVE_OUT=rsp; RTL=$(ls "$w"/t/rtl/*.vhd); export RTL; bash fpga/n64/build.sh; [[ ${ONLY:-} == netlist ]] && exit
LOCK=regs CONSOLE_X=30 DDR3_X=80 SDC=$here/clocks.sdc bash fpga/n64/pnr.sh "$w/syn/top.json" "$w/pnr" "$@"
for s in "$@"; do echo "seed $s"; python3 fpga/sta.py "$w/pnr/s$s/sta.json" || true; done

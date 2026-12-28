#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Get MiSTer's N64 core at the commit measured and make build/n64 for the scripts
# here to work in: lib.sh analyses the VHDL, unit.sh synthesises and places a unit
# alone behind shift registers, sta.py lists its slowest paths by register, with a
# multiplier's 4.54 ns counted, which nextpnr does not do.
#
#   measure/setup.sh; cd build/n64
#   bash lib.sh w0;                      bash unit.sh RSP_0 RSP w0 "-W 500"
#   bash lib.sh w1 ../../rtl/*.vhd;      bash unit.sh RSP_1 RSP w1 "-W 500"
#   python3 sta.py u/RSP_1.p1.sta clk1x        (the CPU's clock is clk93)
#
# The memories are Gowin's in size and speed but not in every mode of use, so
# nothing made here is to be run on the board.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(dirname "$here"); w=$root/build/n64
mkdir -p "$w"; cd "$w"
if [[ ! -d src ]]; then
    git init -q src; git -C src fetch -q --depth 1 https://github.com/MiSTer-devel/N64_MiSTer.git "$(cat "$here/upstream")"
    git -C src checkout -q "$(cat "$here/upstream")"
fi
git -C src checkout -q -- rtl; mkdir -p u alt
cp "$here"/*.cst u/
cp "$here"/{gen.py,harness.py,models.v,mulmap.v,sta.py,lib.sh,unit.sh,place.sh,Shiftreg.vhd} .
# What GHDL's synthesis cannot take, with the same meaning.
sed -i -E 's/(i_pixel_out_[xy]\s*:\s*in\s+)integer range [^;]*;/\1integer;/' src/rtl/VI_overlay.vhd
sed '/synthesis translate_off/,/synthesis translate_on/d' src/rtl/cpu.vhd | sed \
    -e 's/value1 <= x"FFFFFFFFFF")/value1 <= x"000000FFFFFFFFFF")/' \
    -e 's/(value1 <= x"ffffffffbfffffff") then null;/(value1 <= x"ffffffffbfffffff") then region_unused <= '"'0'"';/' > alt/cpu.vhd
python3 -I gen.py >/dev/null

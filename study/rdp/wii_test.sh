#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# wii_test.sh: wii_pad.v against the controller of wii_model.v (wii_tb.v), and four that are wrong, which must be found.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; cd "$t"
one() { iverilog -g2012 -o "$1.vvp" "$here/wii_tb.v" "$here/wii_model.v" "$2"; timeout 60 vvp "$1.vvp" >"$1.txt" || true; }
sed 's/left <= PAUSE;/left <= 0;/' "$here/wii_pad.v" >f1.v; sed "s/missed != 3'd7/1'b0/" "$here/wii_pad.v" >f2.v
sed 's/pad <= {b\[0\], b\[1\]/pad <= {b[1], b[0]/' "$here/wii_pad.v" >f3.v; sed 's/B2: if (scl) begin/B2: begin/' "$here/wii_pad.v" >f4.v
one good "$here/wii_pad.v" & g=$!; for i in 1 2 3 4; do ! cmp -s f$i.v "$here/wii_pad.v"; one f$i f$i.v & done; wait
cat good.txt; bad=0; grep -q "all as" good.txt || bad=1
for i in 1 2 3 4; do if grep -q "all as" f$i.txt; then echo "FAIL  wrong reader $i passes"; bad=1; else echo "PASS  wrong reader $i is found"; fi; done; exit $bad

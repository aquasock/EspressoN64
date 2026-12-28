#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# ram_test.sh PRIM_SIM.v: the console's block RAMs on Gowin's own models (GW5AST's, from its IDE).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$here/..; source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
p=$(realpath "$1"); mkdir -p "$root/build/ramtest"; cd "$root/build/ramtest"
{ echo '`define SIM'; awk '/^module n64_dpram /{p=1} p; /^endmodule/&&p{exit}' ../../rtl/gowin/altera.v | sed 's/module n64_dpram /module n64_dpram_ref /'; echo '`undef SIM'; } >ref.v
iverilog -g2012 -s tb -o tb "$here/ram_tb.v" ref.v ../../rtl/gowin/altera.v "$p" && vvp -n tb | grep -v "^WARNING"

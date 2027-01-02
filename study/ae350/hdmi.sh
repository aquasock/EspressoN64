#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# hdmi.sh OUT.v: rtl/hdmi/ as one module of plain Verilog, with HD=1 for 1280x720. Yosys' own reader does not take its array ports, slang does.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd); out=$(realpath -m "$1"); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
cat >"$out.cells" <<'V'
module DFFN (output Q, input CLK, D); endmodule
module OSER10 (output Q, input D0, D1, D2, D3, D4, D5, D6, D7, D8, D9, PCLK, FCLK, RESET); endmodule
V
yosys -m slang -ql "$out.log" -p "read_slang --std 1800-2017 -U SYNTHESIS -D GW_IDE ${HD:+-D HD} --allow-use-before-declare --blackboxed-module OSER10 --blackboxed-module DFFN --top hdmi_sound \
    $root/rtl/hdmi/*.sv $out.cells; hierarchy -check -top hdmi_sound; proc; flatten; opt_clean; check; delete =A:blackbox; write_verilog -noattr $out" >/dev/null || { grep -i error "$out.log" | head; exit 1; }

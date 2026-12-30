#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# burst_test.sh [ahb_ram.v]: the AE350's bridge under bursts as its caches make them, which soc_iss.v never does. TinyVCMI's
# tb_ahb_ddr3.v with the block RAM's part left out, as there is none here: it must pass, and the bridge must fail it with the wrong
# doubleword chosen, with a burst taken to stay in its line, and with a line kept past a write to it.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
d=$root/build/ae350_burst; mkdir -p "$d"; tb=${TINYVCMI:-$root/../TinyVCMI}/fpga/ae350_ddr3/tb_ahb_ddr3.v
python3 - "$tb" >"$d/tb.v" <<'P'
import sys
s = open(sys.argv[1]).read()
for a, b in (("                2: begin                    // the block RAM", "                12: begin"), ("case (r % 10)", "case (r % 10 == 2 ? 0 : r % 10)"),
             ("if ((r % 10) == 0) n_rburst", "if ((r % 10) != 1) n_rburst")):
    assert s.count(a) == 1, a
    s = s.replace(a, b)
print(s)
P
one() { iverilog -g2012 -s tb_ahb_ddr3 -o "$d/$1.vvp" ${2:+-D$2} "$d/tb.v" "${ram:-$here/ahb_ram.v}" "$here/ahb_ddr3.v" && vvp -n "$d/$1.vvp" >"$d/$1.log" 2>&1 || true; }
ram=${1:-}; for m in base: next:MUT_NEXT line:MUT_SEQLINE keep:MUT_CLKEEP; do one "${m%%:*}" "${m#*:}" & done; wait
bad=0; grep -E '^(PASS|FAIL)|no wait state|no demand' "$d/base.log" || true; grep -q ^PASS "$d/base.log" || bad=1
for m in next line keep; do if grep -q ^FAIL "$d/$m.log"; then echo "PASS  with $m broken it fails"; else echo "FAIL  with $m broken it passes"; bad=1; fi; done
exit $bad

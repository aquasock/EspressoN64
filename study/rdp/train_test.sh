#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# train_test.sh: the DDR3's training sequencer with train.patch against rtl/ddr3's, each training the model
# of TinyVCMI's fpga/ddr3_write/tb_seq.v with sixteen sets of hidden answers drawn at random and two with a
# pin that no pulses frame. What they find, the settings they leave and the commands they send must be the
# same. A sequencer that does not wait for its registered verdicts must differ. Needs iverilog.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here" && git rev-parse --show-toplevel); d=$root/build/rdp/train; mkdir -p "$d"; cd "$d"
source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
tb=${TINYVCMI:-$root/../TinyVCMI}/fpga/ddr3_write/tb_seq.v
cp "$root/rtl/ddr3/wr_core.v" old.v; cp old.v new.v; patch -s new.v "$here/train.patch"
sed 's/if (!seen) seen <= 1.b1;/if (1'"'"'b0) seen <= 1'"'"'b1;/' new.v >broken.v; ! cmp -s new.v broken.v
python3 - "$tb" <<'P'
import sys
s = open(sys.argv[1]).read()
def sub(a, b):
    global s
    assert s.count(a) == 1, (s.count(a), a)
    s = s.replace(a, b)
sub("            F[k] = (k * 5 + 3) % 8;\n", "            F[k] = seed == 0 ? (k * 5 + 3) % 8 : $urandom % 8;\n")
sub("        for (k = 0; k < 32; k = k + 1) begin\n", """        if ($value$plusargs("seed=%d", seed)) begin draw = seed; k = $urandom(draw); end
        if (seed != 0) for (k = 0; k < 4; k = k + 1) begin P[k] = $urandom % 9; R[k] = $urandom % 7; C[k] = $urandom % 8; U[k] = $urandom % 80; end
        if (seed > 16) stuck = seed == 17 ? 0 : 13;
        for (k = 0; k < 32; k = k + 1) begin
""")
sub("    integer drift = 0; ", "    integer seed = 0, draw = 0, stuck = -1, sum = 0;\n    integer drift = 0; ")
sub("                snap[64*l + 8*p +: 8] = (p % 2)", "                snap[64*l + 8*p +: 8] = 8*l + p == stuck ? 8'h00 : (p % 2)")
sub("    function in_state(", """    always @(posedge clk) if (req && !ack) sum = (sum * 31 + {cmd, arg}) % 1000003;
    function in_state(""")
sub("        if (errors == 0)\n", """        $display("SAME err%0d locked%h set%h cal%h u%h centred%h walign%0d wpass%h rot%h diag%h tried%0d sum%0d errors%0d", err, locked, lane_set, lane_cal,
            lane_u, centred, walign, wpass, rot, diag, tried, sum, errors);
        if (errors == 0)
""")
open("tb.v", "w").write(s)
P
for k in old new broken; do iverilog -g2012 -s tb_seq -o $k.vvp tb.v $k.v >$k.log 2>&1 || { tail -5 $k.log; exit 1; }; done
for k in old new broken; do for s in $(seq 0 18); do echo "$k $s"; done; done | xargs -P "${JOBS:-16}" -L1 sh -c 'vvp -n $0.vvp +seed=$1 >$0.$1.out'
bad=0 caught=0 whole=0
for s in $(seq 0 18); do
    grep -h SAME old.$s.out >o || { echo "seed $s: the old one did not end"; bad=1; }
    grep -h SAME new.$s.out | cmp -s o - || { echo "seed $s DIFFERS"; bad=1; }
    grep -h SAME broken.$s.out | cmp -s o - || caught=$((caught + 1))
    grep -q ' err0 lockedf' o && whole=$((whole + 1))
done
grep -q ^PASS new.0.out || { echo "tb_seq.v's own case fails"; bad=1; }
echo "19 trainings, $whole of them complete: $([[ $bad == 0 ]] && echo the same || echo NOT the same); without the wait $caught differ"
[[ $bad == 0 && $caught -gt 0 ]]

#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# trim_test.sh [TREE]: trim.py's DDR3 core against the one it came from (TREE's, or rtl/ddr3 with study/rdp's changes), in lockstep
# through ten whole trainings and two that must fail (trim_tb.v); three planted faults must show. Then the memory test and the
# hand-over, TinyVCMI's bench of them, trimmed: a clean memory is handed over, one that reads a word wrong is not.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); source "$root/tools/env.sh"; export PATH=$OSS_CAD_SUITE/bin:$PATH
d=$root/build/ae350_trim; rm -rf "$d"; mkdir -p "$d"/{old,new}/rtl; src=${1:-$root/build/study_ae350/untrimmed}
cp -r "$src/rtl/ddr3" "$d/old/rtl/"; cp -r "$src/rtl/ddr3" "$d/new/rtl/"; python3 "$here/trim.py" "$d/new" ddr3; cd "$d"
fast='s/BATCH = 131072/BATCH = 36000/; s/FILLW = 50000/FILLW = 16000/; s/STREAMW = 100000/STREAMW = 3000/; s/PWW = 1000/PWW = 300/; s/CALW = 2500/CALW = 200/; s/WARM = 50000/WARM = 300/'
sed -E "$fast; s/\b(wr_core|ddr3_seq|uart_rx_2mbaud|uart_tx_2mbaud)\b( #\(| \(| rx| tx| seq)/\1_old\2/" old/rtl/ddr3/wr_core.v >old.v
sed "$fast" new/rtl/ddr3/wr_core.v >new.v
one() { verilator --binary --timing -j 6 -O3 -CFLAGS -O2 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN --no-assert --top-module trim_tb -Mdir "o_$1" "$here/trim_tb.v" old.v "$2" old/rtl/ddr3/rd_align.v old/rtl/ddr3/rd_check.v >"$1.log" 2>&1 || { grep -A3 Error "$1.log" | head -20; exit 1; }; }
sed "s/\.lat(5'd20)/.lat(5'd13)/" new.v >f1.v; sed "s/12'd0, rc_lag_eval_s\[0 +: 20\]/22'd0, rc_lag_eval_s[0 +: 10]/; s/12'd0, tr_reads_s\[0 +: 20\]/22'd0, tr_reads_s[0 +: 10]/" new.v >f2.v; sed "/8'h2d: gate_req/d" new.v >f3.v
for f in 1 2 3; do ! cmp -s new.v f$f.v; done
one new new.v & one f1 f1.v & one f2 f2.v & one f3 f3.v & wait
# the memory test and the hand-over, as they were and trimmed (no word is read a second time),
# the memory whole or with a word written and one read wrong
python3 - "${TINYVCMI:-$root/../TinyVCMI}/fpga/ddr3_ctrl/tb_ctrl.v" >hand.v <<'P'
import sys
s = open(sys.argv[1]).read(); i = s.index("    initial begin\n        repeat (20) @(posedge pclk);\n        ctrl_own <= 1'b1;"); j = s.index("`ifdef TB_CPU\n    // After the test, command 0x3C 0x50")
s = s[:i] + """    initial begin
        repeat (20) @(posedge pclk);
        ctrl_own <= 1'b1;
        wait (!x_rst || dut.bist.passes == 16'd3);
        if (x_rst) $display("KEPT after %0d passes, a wrong word seen %b, %0d WRITEs", dut.bist.passes, dut.bist.err_seen, n_writes);
        else begin cpu_client; $display("HANDED over after %0d passes, %0d words read by the console, %0d wrong, %0d complaints", dut.bist.passes, x_reads, x_bad, errors); end
        $finish;
    end
""" + s[j:]
a = ".CPU(CPU), .HAND_LOG2(4))"; assert s.count(a) == 1
print(s.replace(a, ".CPU(CPU), .HAND_LOG2(4), .AUTO(1))"))
P
hand() { verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD --top-module tb_ctrl -DTB_CPU -DMODEL_RDO=6 ${3:-} -Mdir "h_$1" hand.v "$2"/rtl/ddr3/{ctrl_glue,dfi_phy,ddr3_derot,ddr3_bist,ddr3_ctl}.v >"h_$1.log" 2>&1 || { grep -A3 Error "h_$1.log" | head; exit 1; }
    ./h_$1/Vtb_ctrl >"h_$1.out" 2>&1 || true; }
hand old old & hand new new & hand oldf old -DMODEL_FAULTS & hand newf new -DMODEL_FAULTS & wait
grep -hE 'KEPT|HANDED|FAIL' h_old.out h_oldf.out | tee h1 || true; grep -hE 'KEPT|HANDED|FAIL' h_new.out h_newf.out >h2 || true; cmp h1 h2; [[ $(grep -c '^HANDED.* 0 wrong' h2) == 1 && $(grep -c '^KEPT' h2) == 1 ]]; echo "the test and the hand-over: the same"
{ for s in 1 2 3 4 5 6 7 8 9 10 101 102; do echo "new $s"; done; for f in f1 f2 f3; do echo "$f 1"; done; } | xargs -P 15 -L1 sh -c 'timeout 900 ./o_$0/Vtrim_tb +seed=$1 >$0.$1.out 2>&1 || true'
grep -h SAME new.*.out | sort -V || true; ok=$(grep -l '^ *SAME.*trained 1, owned 1' new.*.out | wc -l || true); no=$(grep -l '^ *SAME.*trained 0, owned 0' new.10?.out | wc -l || true); caught=$(grep -L '^ *SAME' f?.1.out | wc -l || true)
echo "$ok of 10 trainings done and the same, $no of 2 failures the same, $caught of 3 faults caught"
[[ $ok == 10 && $no == 2 && $caught == 3 ]]

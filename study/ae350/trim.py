#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""trim.py TREE: the DDR3's training and test in build.sh's copy of the repository, without what only a PC on the link or
the start-up report read. What the training finds, what it sets and when the controller is handed over stay as they are
(trim_test.sh). The names of what is left stay too, so that its places in ddr3_place.txt.gz still hold."""
import re
import sys

t = sys.argv[1]


def edit(name, *pairs):
    s = open(f"{t}/{name}").read()
    for a, b in pairs:
        assert s.count(a) == 1, (name, s.count(a), a[:90])
        s = s.replace(a, b)
    open(f"{t}/{name}", "w").write(s)


def low(name, lanes=1):         # a batch is under 2^19 PCLK: the low 20 bits of a counter of 32
    return "{" + ", ".join(f"12'd0, {name}[{32 * l} +: 20]" for l in reversed(range(lanes))) + "}"


edit("rtl/ddr3/wr_core.v",
     # the link: nothing comes in
     (".valid(rx_valid), .data(rx_data));", ".valid(), .data());\n    assign rx_valid = 1'b0, rx_data = 8'h00;"),
     # the checker as the training sets it before it first reads it: each word held from RVALID, no beat slip, looked at 20 on
     (".rv_enable(rv_en_p2)", ".rv_enable(1'b1)"), (".slip_enable(slip_en_p2), .slip(slip_p2)", ".slip_enable(1'b0), .slip(12'd0)"),
     (".lat(lat_p2), .step(rstep_p2)", ".lat(5'd20), .step(3'd0)"),
     (".log_skip(log_skip_p2), .log_page(log_page_p2), .log_go(log_go_pulse)", ".log_skip(8'd0), .log_page(6'd0), .log_go(1'b0)"),
     # the snapshot, once three words later to match the aligner's; a stream's words are all alike
     ("            snap <= dq_r4;", "            snap <= dq_ra;"),
     (".tr_reads(tr_reads_s),", f".tr_reads({low('tr_reads_s')}),"),
     (".rv_cnt(rv_cnt_s), .rb_fall(rb_fall_s), .rc_total(rc_total_s), .rc_class(rc_class_s),",
      f".rv_cnt({low('rv_cnt_s', 4)}),\n        .rb_fall({low('rb_fall_s', 4)}),\n        .rc_total({low('rc_total_s')}), .rc_class({low('rc_class_s')}),"),
     (".lag_eval(rc_lag_eval_s), .lane_own(seq_lane_own)", f".lag_eval({low('rc_lag_eval_s')}),\n        .lane_own({low('seq_lane_own', 4)})"))
# the commands the training does not send
s = open(t + "/rtl/ddr3/wr_core.v").read()
i = s.index("    task exec_cmd("); j = s.index("    endtask", i); k = s.index("ddr3_seq #(")
sent = set(re.findall(r"go_send\(8'h([0-9a-f]{2})", s[k:])); body = s[i:j]; out = []; gone = []
case = re.split(r"(?m)^(?=                    (?:8'h[0-9a-f]{2}|default):)", body)
for p in case[1:]:
    c = re.match(r"\s*8'h(..):", p)
    if c and c[1] in sent:
        out.append(p)
    else:
        gone.append(c[1] if c else "default")
assert len(sent) == 18 == len(out), (sorted(sent), len(out), gone)
s = s[:i] + case[0] + "".join(out) + "                    default: ;\n                endcase\n        end\n" + s[j:]
open(t + "/rtl/ddr3/wr_core.v", "w").write(s)
# a wrong word already keeps the controller from the console: it is not read again
edit("rtl/ddr3/ddr3_bist.v", ("if (!retry_pend && !retry_fly && (state == S_RD || state == S_RR)) begin", "if (1'b0) begin"))
if len(sys.argv) < 3:
    edit("fpga/n64/top.v", ("    ddr3_say say (.clk(sys_clk), .quiet(up[1]), .what({auto_state, test_state[223:8], muls_bad}), .tx(say_tx));\n", ""),
         ("    wire say_tx;\n", ""), ("up[1] ? n64_tx : say_tx", "up[1] ? n64_tx : 1'b1"))

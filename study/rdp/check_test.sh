#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# check_test.sh: the read checker here against rtl/ddr3's, every output at every clock, over 160
# settings drawn at random, each armed as the training does, sixteen runs at once. Needs iverilog.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here" && git rev-parse --show-toplevel); d=$root/build/rdp/${DIR:-check}; mkdir -p "$d"; cd "$d"
sed 's/^module rd_check /module rd_check_old /' "$root/rtl/ddr3/rd_check.v" >old.v
cat >tb.v <<'V'
module tb;
    reg clk = 0; always #5 clk = ~clk;
    reg rst = 1, arm = 0, rve = 0, issue = 0, es = 0, se = 0, lg = 0; reg [255:0] dq = 0; reg [3:0] rv = 0, idx = 0; reg [6:0] col = 0;
    reg [7:0] ex = 0; reg [2:0] rhi = 0, step = 0; reg [4:0] lat = 5; reg [11:0] slip = 0; reg [9:0] refi = 0;
    localparam N = 32*4+128+16+32+1280+11+1152+6+1+12+12+4+32*4+16+512+1+4+8+11+12+256;
    wire [N-1:0] a, b;
`define P(m, n, o) m n (.pclk(clk), .rst(rst), .arm(arm), .dq_q(dq), .rvalid(rv), .rv_enable(rve), .issue(issue), .issue_idx(idx), .issue_col(col), \
        .exp_sel(es), .issue_exp(ex), .issue_rhi(rhi), .lat(lat), .step(step), .slip_enable(se), .slip(slip), .refi(refi), .log_skip(8'd0), .log_page(6'd0), .log_go(lg)); \
    assign o = {n.n_both, n.n_only11, n.n_only19, n.n_other, n.pos_range, n.pos_cls, n.lag_eval, n.lag_cnt, n.log_n, n.log_buf, n.log_buf_page, n.locked, n.expect_rot, \
        n.last_rot, n.last_cls, n.total, n.good, n.class_ok, n.rot_moves, n.hist_n, n.hist, n.fail_seen, n.fail_lanes, n.fail_pat, n.fail_addr, n.fail_rot, n.fail_words};
    `P(rd_check_old, x, a)
    `P(rd_check, y, b)
    integer s, i, l, p, bad = 0, looked = 0, right = 0, goods = 0, k; reg [7:0] pat, w; reg [2:0] r;
    reg [7:0] pipe [0:31]; reg on [0:31];
    initial begin
        if (!$value$plusargs("seed=%d", s)) s = 1; i = $urandom(s);
        for (i = 0; i < 32; i = i + 1) begin pipe[i] = 0; on[i] = 0; end
        for (s = 0; s < 10; s = s + 1) begin
            @(negedge clk); rst = s == 0; issue = 0; rve = $urandom; se = $urandom; slip = $urandom; step = $urandom % 4 == 0 ? $urandom : 0; lat = $urandom % 2 ? 8 : $urandom; es = 1;
            r = $urandom; k = lat < 5 ? 1 : lat - 4;
            repeat (20) @(negedge clk) begin dq = {8{$urandom}}; rv = $urandom; end
            rst = 0; arm = 1; @(negedge clk) arm = 0; repeat (4) @(negedge clk);
            for (i = 0; i < 640; i = i + 1) begin
                @(negedge clk);
                if (a !== b) bad = bad + 1; looked = looked + 1;
                for (l = 31; l > 0; l = l - 1) begin pipe[l] = pipe[l-1]; on[l] = on[l-1]; end
                issue = i % 8 == 0; idx = $urandom; col = $urandom; rhi = $urandom; ex = 8'h0b; refi = refi + 1; pipe[0] = 8'h0b; on[0] = issue; lg = i == 600;
                rv = 0; dq = {8{$urandom}};
                if (on[k] && $urandom % 16 != 0) begin
                    rv = 4'hf; w = (pipe[k] << r) | (pipe[k] >> (8 - r));
                    for (l = 0; l < 4; l = l + 1) for (p = 0; p < 8; p = p + 1) dq[64*l + 8*p +: 8] = p % 2 ? ~w : w;
                    if ($urandom % 8 == 0) begin l = $urandom % 256; dq[l] = !dq[l]; end     // one pin wrong
                end
            end
            right = right + x.total; goods = goods + x.good;
        end
        $display("%0d clocks, %0d reads judged, %0d of them good, %0d clocks that differ", looked, right, goods, bad); $finish;
    end
endmodule
V
iverilog -g2012 -o tb tb.v old.v "${CHECK:-$here/rd_check.v}"      # CHECK= another one

seq 16 | xargs -P 16 -I{} vvp -n tb +seed={} | grep judged | awk '{c += $1; r += $3; g += $6; b += $10; n++} END {print n " runs: " c " clocks, " r " reads judged, " g " of them good, " b " clocks that differ"; exit b != 0 || n != 16}'

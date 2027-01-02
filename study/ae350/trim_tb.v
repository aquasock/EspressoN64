// SPDX-License-Identifier: GPL-3.0-or-later
// trim_test.sh's bench: the DDR3's training core as it was and trimmed, side by side on one made-up memory and PHY, each
// output and the training's whole report compared at every clock from power-up to the hand-over (or the third failure).
// The PHY's hidden answers are drawn from +seed: each lane's gate, RCLKSEL, CALIB count and window of taps (70 to 83, the board's are 74 to 83), each pin's
// framing, and the write alignment, of which one or two pass. Seeds from 100 on have a pin that nothing frames.
`timescale 1ns / 1ps
module trim_tb;
    reg sys_clk = 0, pclk = 0; always #10 sys_clk = ~sys_clk; always #5.333 pclk = ~pclk;
    localparam N = 1 + 1 + 1 + 4 + 1 + 12 + 1 + 4 + 1 + 16 + 32 + 1 + 32 + 8 + 9 + 3 + 16 + 1 + 7 + 7 + 12 + 1 + 480;
    reg up = 0, accept = 1, ctrl_rd = 0; reg [3:0] rvalid = 0, rburst = 0; reg [255:0] dq_q = 0;
    wire [N-1:0] a, b;
`define P(m, n, o) wire n``_t; m #(.AUTOTRAIN(1), .DIAG(0)) n (.sys_clk(sys_clk), .uart_rx(1'b1), .uart_tx(n``_t), .pll_lock(up), .dll_lock(up), .step(8'd43), .burst_tog(4'd0), .pclk(pclk), \
        .rvalid(rvalid), .rburst(rburst), .rflag(4'd0), .wflag(4'd0), .rpoint(12'd0), .wpoint(12'd0), .dq_q(dq_q), .ctrl_rd(ctrl_rd), .ctrl_accept(accept), .ext_status(512'd0)); \
    assign o = {n.pll_en, n.dll_rst, n.updncntl, n.hold, n.phy_rst, n.rclksel, n.rloadn, n.rmove, n.rdir, n.read_en, n.calib, n.wloadn, n.wstep, n.dq_pat, \
        n.dq_drive, n.dqs_drive, n.odt, n.ddr_reset_n, n.cke, n.cs_n, n.ras_n, n.cas_n, n.we_n, n.ba, n.addr, n.ctrl_own, n.ctrl_own_x, n.ctrl_walign, n.ctrl_rot, n.ctrl_trained, n.auto_state};
    `P(wr_core_old, x, a)
    `P(wr_core, y, b)

    integer s, l, p, i, bad = 0, clocks = 0, reads = 0, after = 0;
    integer P [0:3], R [0:3], C [0:3], U [0:3], F [0:31], pinc [0:31], tap [0:3], lcal [0:3], stuck = -1, W, two;
    reg [7:0] mem [0:32767];                            // {row's low 4, bank, burst}, each burst one pattern on every pin
    reg [15:0] row [0:7]; reg [79:0] hist = 0; reg [9:0] wp = 0; reg [14:0] wa [0:9]; reg [10:0] rp = 0; reg [7:0] rd [0:10]; reg [7:0] last = 0, w, v;
    reg [31:0] calib_d = 0; reg searching = 0;
    function [7:0] rot(input [7:0] q, input integer r); rot = (q << (r % 8)) | (q >> ((8 - r % 8) % 8)); endfunction
    function in_state(input integer n); in_state = {x.read_delay_p2[3*n +: 3], x.gate_p2[2*n +: 2]} == P[n] && x.rclksel[3*n +: 3] >= R[n]; endfunction
    function whole(input integer n); whole = in_state(n) && lcal[n] % 8 == C[n] && tap[n] >= 0 && tap[n] <= 4 + U[n]; endfunction
    wire [14:0] at = {row[x.ba][3:0], x.ba, x.addr[9:3]};
    always @(posedge pclk) begin
        clocks <= clocks + 1;
        if (a !== b) begin bad <= bad + 1; if (bad < 3) $display("DIFFERS at clock %0d: %h", clocks, a ^ b); end
        // the PHY's settings
        calib_d <= x.calib;
        for (i = 0; i < 32; i = i + 1) if (x.calib[i] && !calib_d[i]) begin pinc[i] = pinc[i] + 1; if (searching && i % 8 == 7) lcal[i / 8] = lcal[i / 8] + 1; end
        for (l = 0; l < 4; l = l + 1) if (!x.rloadn) tap[l] = 43; else if (x.rmove[l]) tap[l] = x.rdir ? tap[l] - 1 : tap[l] + 1;
        if (x.mode == 3'd4) searching <= 1;
        // commands and the words written, taken where the write alignment is right
        hist <= {x.dq_pat, hist[79:8]};                 // hist[7:0] is nine PCLK behind the newest once it is in
        wp <= {wp[8:0], !x.cs_n && {x.ras_n, x.cas_n, x.we_n} == 3'b100};
        for (i = 9; i > 0; i = i - 1) wa[i] <= wa[i-1];
        wa[0] <= at;
        if (!x.cs_n && {x.ras_n, x.cas_n, x.we_n} == 3'b011) row[x.ba] <= x.addr;
        if (wp[9]) mem[wa[9]] <= hist[W + (two != 0 && {x.walign_p2[6:4], x.walign_p2[2:0]} == W + 1) +: 8];
        // a READ's burst, ten PCLK later
        rp <= {rp[9:0], !x.cs_n && {x.ras_n, x.cas_n, x.we_n} == 3'b101};
        for (i = 10; i > 0; i = i - 1) rd[i] <= rd[i-1];
        rd[0] <= mem[at];
        if (rp[9]) begin last <= rd[9]; reads <= reads + 1; end
        for (l = 0; l < 4; l = l + 1) begin
            rvalid[l] <= x.mode == 3'd3 ? rp[9] : in_state(l) ? rp[9] : |rp[10:8];
            rburst[l] <= x.mode == 3'd3 ? rp[9] : |rp[9:7];
            w = x.mode == 3'd4 && !whole(l) ? last : rd[9];
            for (p = 0; p < 8; p = p + 1) begin
                v = rot(w, F[8*l + p] + pinc[8*l + p]); if (8*l + p == stuck) v = 8'h00;
                dq_q[64*l + 8*p +: 8] <= !rp[9] ? {$urandom} : p % 2 ? ~v : v;
            end
        end
        ctrl_rd <= x.ctrl_own && $urandom % 4 == 0;
        if (x.auto_done) after <= after + 1;
        if (after == 3000) begin
            $display("%s seed %0d: %0d clocks, %0d reads, trained %b, owned %b, err %0d, %0d trials, lanes %h, alignment %0d; %0d clocks differ", bad == 0 ? "SAME" : "NOT THE SAME",
                s, clocks, reads, x.ctrl_trained, x.ctrl_own, x.seq_err, x.seq_tried, x.seq_lane_set, x.seq_walign, bad);
            $finish;
        end
    end
    reg [31:0] draw;                                    // drawn here: $urandom takes no seed in Verilator
    function [31:0] d(input integer n); begin draw = draw ^ (draw << 13); draw = draw ^ (draw >> 17); draw = draw ^ (draw << 5); d = draw >> 5; end endfunction
    initial begin
        if (!$value$plusargs("seed=%d", s)) s = 1; draw = s * 32'h9e3779b9 + 32'h1234567;
        for (l = 0; l < 4; l = l + 1) begin P[l] = d(0) % 3; R[l] = d(0) % 7; C[l] = d(0) % 8; U[l] = 66 + d(0) % 14; tap[l] = 0; lcal[l] = 0; end
        for (i = 0; i < 4; i = i + 1) begin p = d(0) % 8; for (l = 0; l < 8; l = l + 1) begin F[8*i + l] = (p + d(0) % 3) % 8; pinc[8*i + l] = 0; end end
        W = d(0) % 62; two = d(0) % 2; if (s >= 100) stuck = d(0) % 32;
        for (i = 0; i < 32768; i = i + 1) mem[i] = 0;
        #500 up = 1;
    end
endmodule

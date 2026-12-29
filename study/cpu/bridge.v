// SPDX-License-Identifier: GPL-3.0-or-later
// cpu.v in the place of MiSTer's CPU: its lines of 32 bytes and its words of I/O as requests to MiSTer's memorymux,
// one at a time and in their order, on clk1x; and the notices of what others write to the RDRAM, taken where all
// writes pass, at the DDR3's port on clk2x. The three clocks need not be related: only toggles and a FIFO cross.
// On MiSTer's bus the bytes are in the order of their addresses, the first at the bottom; here it is at the top.
`default_nettype none
module cpu_bridge #(parameter integer KHZ = 93750) (             // clk93's rate, for Count
    input  wire clk1x, clk2x, clk93, rst, input wire irq, irq_cart, nmi,
    output reg  mem_request, mem_rnw, output reg [31:0] mem_address, output reg mem_req64, output reg [2:0] mem_size,
    output reg  [7:0] mem_writemask, output reg [63:0] mem_datawrite, input wire [63:0] mem_dataread, input wire mem_done,
    input  wire granted, input wire [63:0] ddr3_dout, input wire ddr3_dout_ready,        // a line's four words, clk2x
    input  wire ddr3_we, input wire [24:0] ddr3_addr, input wire [63:0] ddr3_din, input wire [7:0] ddr3_be
);
    function automatic [31:0] sw(input [31:0] x); sw = {x[7:0], x[15:8], x[23:16], x[31:24]}; endfunction
    function automatic [3:0] sm(input [3:0] x); sm = {x[0], x[1], x[2], x[3]}; endfunction
    // ---- the CPU
    reg  [3:0] rs = 4'hf; always @(posedge clk93) rs <= {rs[2:0], rst}; wire r = rs[3];
    reg  [17:0] acc = 18'd0; reg cnt = 1'b0;
    always @(posedge clk93) if (acc + 18'd46875 >= KHZ) begin acc <= acc + 18'd46875 - KHZ[17:0]; cnt <= 1'b1; end else begin acc <= acc + 18'd46875; cnt <= 1'b0; end
    reg  [2:0] ia, ib; always @(posedge clk93) begin ia <= {nmi, irq_cart, irq}; ib <= ia; end
    wire c_v, c_we, m_r, io_v, io_we, iv_rdy; wire [22:5] c_a; wire [255:0] c_d; wire [31:0] c_m, io_d; wire [28:2] io_a; wire [3:0] io_be;
    reg  m_v, io_rv; reg [255:0] m_d; reg [31:0] io_q; wire iv_v; wire [22:5] iv_a;
    wire t_v, t_we; wire [31:0] t_pc; wire [4:0] t_rd; wire [63:0] t_d;
    reg  busy; wire idle = !busy && !m_v && !io_rv;
    cpu c (.clk(clk93), .rst(r), .cnt(cnt), .ip({2'b00, ib}), .c_v(c_v), .c_we(c_we), .c_a(c_a), .c_d(c_d), .c_m(c_m), .c_r(idle), .m_v(m_v), .m_d(m_d), .m_r(m_r),
        .iv_v(iv_v), .iv_a(iv_a), .iv_rdy(iv_rdy), .io_v(io_v), .io_we(io_we), .io_a(io_a), .io_d(io_d), .io_be(io_be), .io_r(idle && !c_v), .io_rv(io_rv), .io_q(io_q),
        .t_v(t_v), .t_we(t_we), .t_pc(t_pc), .t_rd(t_rd), .t_d(t_d));
    // ---- a request at a time, held still until it is done
    reg         go = 1'b0, q_io, q_we; reg [28:2] q_a; reg [255:0] q_d; reg [31:0] q_m;
    reg         ack = 1'b0; reg [1:0] ak = 2'd0, gk = 2'd0; reg [255:0] ln; reg [31:0] word;
    always @(posedge clk93) begin
        ak <= {ak[0], ack}; io_rv <= 1'b0; if (m_r) m_v <= 1'b0;
        if (idle && (c_v || io_v)) begin
            busy <= 1'b1; go <= !go; q_io <= !c_v; q_we <= c_v ? c_we : io_we; q_a <= c_v ? {6'd0, c_a, 3'd0} : io_a; q_d <= c_v ? c_d : {io_d, 224'd0}; q_m <= c_v ? c_m : {io_be, 28'd0};
        end else if (busy && ak[1] == go) begin
            busy <= 1'b0; if (!q_we && !q_io) begin m_v <= 1'b1; m_d <= ln; end if (!q_we && q_io) begin io_rv <= 1'b1; io_q <= word; end
        end
        if (r) begin busy <= 1'b0; m_v <= 1'b0; io_rv <= 1'b0; go <= ak[1]; end
    end
    // ---- to memorymux: a line is read in one burst, and written in up to four requests
    reg  [1:0]  s = 2'd0, k = 2'd0; reg [1:0] r1 = 2'b11;
    wire [63:0] dw = q_d[255 - 64 * k -: 64]; wire [7:0] dm = q_m[31 - 8 * k -: 8];
    always @(posedge clk1x) begin
        gk <= {gk[0], go}; mem_request <= 1'b0; r1 <= {r1[0], rst};
        case (s)
        2'd0: if (gk[1] != ack) begin
            k <= 2'd0; s <= 2'd2;
            if (q_io || !q_we) begin
                mem_request <= 1'b1; mem_rnw <= !q_we; mem_address <= {3'd0, q_a, 2'd0}; mem_req64 <= 1'b0; mem_size <= q_io ? 3'd1 : 3'd4;
                mem_datawrite <= {32'd0, sw(q_d[255:224])}; mem_writemask <= {4'd0, sm(q_m[31:28])};
            end else s <= 2'd1;
        end
        2'd1: if (dm == 8'd0) begin k <= k + 2'd1; if (k == 2'd3) begin s <= 2'd0; ack <= gk[1]; end end
        else begin                                      // a word alone goes as a word: the MI's repeat mode wants to know
            s <= 2'd3; mem_request <= 1'b1; mem_rnw <= 1'b0; mem_size <= 3'd1; mem_req64 <= |dm[7:4] && |dm[3:0]; mem_address <= {3'd0, q_a[28:5], k, dm[7:4] == 4'd0, 2'd0};
            mem_datawrite <= dm[3:0] == 4'd0 ? {32'd0, sw(dw[63:32])} : {sw(dw[63:32]), sw(dw[31:0])}; mem_writemask <= dm[3:0] == 4'd0 ? {4'd0, sm(dm[7:4])} : {sm(dm[7:4]), sm(dm[3:0])};
        end
        2'd2: if (mem_done) begin word <= sw(mem_dataread[31:0]); ack <= gk[1]; s <= 2'd0; end
        2'd3: if (mem_done) begin k <= k + 2'd1; s <= 2'd1; if (k == 2'd3) begin s <= 2'd0; ack <= gk[1]; end end
        endcase
        if (r1[1]) begin s <= 2'd0; ack <= gk[1]; end
    end
    reg  [2:0] b = 3'd4;
    always @(posedge clk2x) if (granted) b <= 3'd0; else if (ddr3_dout_ready && !b[2]) begin b <= b + 3'd1; ln[255 - 64 * b[1:0] -: 64] <= {sw(ddr3_dout[31:0]), sw(ddr3_dout[63:32])}; end
    // ---- notices: every write but the CPU's own, which is known by its place, bytes and data. Those to one line within
    // eight clocks are one, sent after them
    reg          own, w_v = 1'b0; reg [22:5] w_a; reg cu = 1'b0; reg [2:0] ct; reg [22:5] ca;
    wire [63:0]  bits; genvar g; generate for (g = 0; g < 8; g = g + 1) begin : by assign bits[8*g +: 8] = {8{ddr3_be[g]}}; end endgenerate
    wire         mine = s == 2'd3 && ddr3_addr[19:0] == {q_a[22:5], k} && ddr3_be == {sm(dm[3:0]), sm(dm[7:4])} && ((ddr3_din ^ {sw(dw[31:0]), sw(dw[63:32])}) & bits) == 64'd0;
    (* ram_style = "distributed" *) reg [22:5] ff [0:63]; reg [6:0] wp = 7'd0, wg = 7'd0, rp = 7'd0, rg = 7'd0, w0 = 7'd0, w1 = 7'd0;
    wire         push = cu && (ct == 3'd0 || (w_v && w_a != ca)); wire [6:0] wn = wp + 7'd1, rn = rp + 7'd1;
    always @(posedge clk2x) begin
        w_v <= ddr3_we && ddr3_addr[24:20] == 5'd0 && !mine; w_a <= ddr3_addr[19:2]; ct <= ct - 3'd1;
        if (push) begin ff[wp[5:0]] <= ca; wp <= wn; wg <= wn ^ (wn >> 1); cu <= 1'b0; end
        if (w_v && (push || !cu)) begin cu <= 1'b1; ca <= w_a; ct <= 3'd7; end
    end
    assign iv_v = rg != w1 && !r; assign iv_a = ff[rp[5:0]];
    always @(posedge clk93) begin w0 <= wg; w1 <= w0; if ((iv_v && iv_rdy) || (r && rg != w1)) begin rp <= rn; rg <= rn ^ (rn >> 1); end end
`ifdef SIM
    // where it is, every 10 ms, and how many instructions that took; and what no cartridge should bring about
    reg [31:0] cy = 0, ni = 0, last = 0; integer from = 0, len = 0; reg [63:0] done = 0; initial begin if (!$value$plusargs("from=%d", from)) from = 0; if (!$value$plusargs("len=%d", len)) len = 0; end
    wire [6:0] lag = wp - rp;
    always @(posedge clk93) if (!r) begin
        cy <= cy + 1; if (t_v) begin ni <= ni + 1; last <= t_pc; done <= done + 1; if (done >= from && done < from + len) $fdisplay(32'h80000002, "%0d %08x r%0d %016x", done, t_pc, t_we ? t_rd : 5'd0, t_we ? t_d : 64'd0); end
        if (cy == KHZ * 10 - 1) begin cy <= 0; ni <= 0; $fdisplay(32'h80000002, "cpu: %08x, %0d instructions in 10 ms, %0d in all", last, ni, done); end
        if (lag > 60) begin $fdisplay(32'h80000002, "cpu: too many notices"); $finish; end
    end
`endif
endmodule
`default_nettype wire

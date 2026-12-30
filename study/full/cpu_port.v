// SPDX-License-Identifier: GPL-3.0-or-later
// study/cpu/'s CPU in the console of study/rdp/, on a clock of its own. Its I/O goes to MiSTer's memorymux on clk1x, its
// lines straight to the DDR3's port on u_clk (n64_mem.v). Between the clocks there are only toggles, what they speak of
// standing still meanwhile, and the queue of notices.
// The answer of an I/O read goes to the CPU as a mark in that queue, behind all that the others had written before it
// was given: who reads that a DMA is over also finds its data.
// Not here: the MI's repeat mode for a store to the RDRAM, which only memorymux.vhd knows.
`default_nettype none
module cpu_port #(parameter integer KHZ = 69444) (               // clk93's rate, for Count
    input  wire clk1x, clk93, rst, input wire irq, irq_cart, nmi,
    output reg  mem_request = 1'b0, output reg mem_rnw = 1'b0, output reg [31:0] mem_address = 32'd0,
    output reg  [3:0] mem_writemask = 4'd0, output reg [31:0] mem_datawrite = 32'd0, input wire [31:0] mem_dataread, input wire mem_done,
    input  wire u_clk, u_rst, output wire u_have, u_we, output wire [24:0] u_adr, output wire [255:0] u_dat, output wire [31:0] u_msk, input wire u_take, u_got, input wire [255:0] u_q,
    output reg  fence = 1'b0, output wire nt_room, input wire nt_put, input wire [19:0] nt_d
);
    function automatic [31:0] sw(input [31:0] x); sw = {x[7:0], x[15:8], x[23:16], x[31:24]}; endfunction
    // ---- the CPU
    (* async_reg = "true" *) reg [3:0] rs = 4'hf; always @(posedge clk93) rs <= {rs[2:0], rst}; wire r = rs[3];
    // the reset, far longer than any crossing, puts all the toggles back: it can come with a request half-way
    (* async_reg = "true" *) reg [2:0] rs1 = 3'h7, rsu = 3'h7; always @(posedge clk1x) rs1 <= {rs1[1:0], rst}; always @(posedge u_clk) rsu <= {rsu[1:0], rst || u_rst};
    reg  [17:0] acc = 18'd0; reg cnt = 1'b0; wire [17:0] ac1 = acc + 18'd46875, ac2 = acc + 18'd46875 - KHZ[17:0];
    always @(posedge clk93) begin acc <= ac2[17] ? ac1 : ac2; cnt <= !ac2[17]; end
    (* async_reg = "true" *) reg [2:0] ia = 3'd0, ib = 3'd0; always @(posedge clk93) begin ia <= {nmi, irq_cart, irq}; ib <= ia; end
    wire c_v, c_we, m_r, io_v, io_we, iv_rdy; wire [22:5] c_a; wire [255:0] c_d, m_d; wire [31:0] c_m, io_d; wire [28:2] io_a; wire [3:0] io_be;
    reg  c_r = 1'b0, m_v = 1'b0, io_r = 1'b0, io_rv = 1'b0, iv_v = 1'b0; reg [22:5] iv_a = 18'd0; reg [31:0] word = 32'd0;
    wire t_v, t_we; wire [31:0] t_pc; wire [4:0] t_rd; wire [63:0] t_d;
    cpu c (.clk(clk93), .rst(r), .cnt(cnt), .ip({2'b00, ib}), .c_v(c_v), .c_we(c_we), .c_a(c_a), .c_d(c_d), .c_m(c_m), .c_r(c_r), .m_v(m_v), .m_d(m_d), .m_r(m_r),
        .iv_v(iv_v), .iv_a(iv_a), .iv_rdy(iv_rdy), .io_v(io_v), .io_we(io_we), .io_a(io_a), .io_d(io_d), .io_be(io_be), .io_r(io_r), .io_rv(io_rv), .io_q(word),
        .t_v(t_v), .t_we(t_we), .t_pc(t_pc), .t_rd(t_rd), .t_d(t_d));
    // ---- lines: the second cache holds its request until c_r, and has one read under way
    reg          lg = 1'b0, lb = 1'b0, la = 1'b0, lq = 1'b0, l_o = 1'b0; reg [255:0] ld = 256'd0;
    (* async_reg = "true" *) reg [1:0] lg_u = 2'd0, la_c = 2'd0, lq_c = 2'd0; reg lq_1 = 1'b0;
    always @(posedge clk93) begin
        la_c <= {la_c[0], la}; lq_c <= {lq_c[0], lq}; lq_1 <= lq_c[1]; c_r <= 1'b0;
        if (!lb && c_v && !c_r && !r) begin lb <= 1'b1; lg <= !lg; end
        if (lb && la_c[1] == lg) begin lb <= 1'b0; c_r <= 1'b1; end
        if (m_r) m_v <= 1'b0; if (lq_c[1] != lq_1) m_v <= 1'b1;
        if (r) begin lb <= 1'b0; lg <= 1'b0; m_v <= 1'b0; end
    end
    assign u_have = lg_u[1] != la, u_we = c_we, u_adr = {7'd0, c_a};
    always @(posedge u_clk) begin lg_u <= {lg_u[0], lg}; if (u_take) la <= !la; if (u_got) begin ld <= u_q; lq <= !lq; end if (rsu[2]) begin la <= 1'b0; lq <= 1'b0; end end
    genvar g; generate for (g = 0; g < 32; g = g + 1) begin : by assign u_dat[8*g +: 8] = c_d[255-8*g -: 8]; assign u_msk[g] = c_m[31-g]; assign m_d[255-8*g -: 8] = ld[8*g +: 8]; end endgenerate
    // ---- I/O: a request at a time, held in the system unit until io_r
    reg          ig = 1'b0, ibz = 1'b0, irw = 1'b0, id = 1'b0, i_b = 1'b0; reg [31:0] w1 = 32'd0;
    (* async_reg = "true" *) reg [1:0] ig_1 = 2'd0, id_c = 2'd0; reg mark = 1'b0, i_t = 1'b0;                    // i_t: taken; the answer is a clock later
    always @(posedge clk93) begin
        id_c <= {id_c[0], id}; io_r <= 1'b0; io_rv <= 1'b0;
        if (!ibz && io_v && !io_r && !r) begin ibz <= 1'b1; irw <= !io_we; ig <= !ig; end
        else if (ibz && !irw && id_c[1] == ig) begin ibz <= 1'b0; io_r <= 1'b1; end
        else if (ibz && irw && mark && !iv_v && !i_t) begin io_r <= 1'b1; i_t <= 1'b1; end
        if (i_t) begin i_t <= 1'b0; ibz <= 1'b0; io_rv <= 1'b1; word <= w1; end
        if (r) begin ibz <= 1'b0; ig <= 1'b0; i_t <= 1'b0; end
    end
    always @(posedge clk1x) begin
        ig_1 <= {ig_1[0], ig}; mem_request <= 1'b0;
        if (!i_b && ig_1[1] != id) begin
            i_b <= 1'b1; mem_request <= 1'b1; mem_rnw <= !io_we; mem_address <= {3'd0, io_a, 2'd0}; mem_datawrite <= sw(io_d); mem_writemask <= {io_be[0], io_be[1], io_be[2], io_be[3]};
        end
        if (i_b && mem_done) begin i_b <= 1'b0; id <= !id; w1 <= sw(mem_dataread); if (mem_rnw) fence <= !fence; end
        if (rs1[2]) begin i_b <= 1'b0; id <= 1'b0; mem_request <= 1'b0; end
    end
    // ---- notices
    wire         nh; wire [19:0] nq; wire nk = nh && (!iv_v || iv_rdy) && !mark;
    async_queue #(.W(20), .N(4), .SPARE(6)) nt (.wclk(u_clk), .put(nt_put), .din(nt_d), .room(nt_room), .rclk(clk93), .rrst(1'b0), .take(nk), .have(nh), .dout(nq));
    always @(posedge clk93) begin
        if (!iv_v || iv_rdy) begin iv_v <= nk && nq[18] && !r; iv_a <= nq[17:0]; end
        if (i_t || r) mark <= 1'b0; else if (nk && nq[19]) mark <= 1'b1;
    end
`ifdef SIM
    // where it is, every 10 ms, and how many instructions that took
    reg [31:0] cy = 0, ni = 0, last = 0; reg [63:0] done = 0; integer from = 0, len = 0; initial begin if (!$value$plusargs("from=%d", from)) from = 0; if (!$value$plusargs("len=%d", len)) len = 0; end
    always @(posedge clk93) if (!r) begin
        cy <= cy + 1; if (t_v) begin ni <= ni + 1; last <= t_pc; done <= done + 1; if (done >= from && done < from + len) $fdisplay(32'h80000002, "%0d %08x r%0d %016x", done, t_pc, t_we ? t_rd : 5'd0, t_we ? t_d : 64'd0); end
        if (cy == KHZ * 10 - 1) begin cy <= 0; ni <= 0; $fdisplay(32'h80000002, "cpu: %08x, %0d instructions in 10 ms, %0d in all", last, ni, done); end
    end
`endif
endmodule
`default_nettype wire

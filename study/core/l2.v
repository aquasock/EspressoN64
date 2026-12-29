// SPDX-License-Identifier: GPL-3.0-or-later
// The second cache: two ways of 32-byte lines on physical addresses, for code and data, read by the core's misses
// and written through by its stores, which bring nothing in. In order, a request a clock:
//   A request | Q the RAMs' outputs | H hit | L the half line, twice
// What it lacks it asks of the memory, behind the stores that came before. A store that meets a line on its way
// from the memory (poison) goes to the memory alone, and the line is not kept here.
`default_nettype none
module l2 #(parameter integer SB = 12) (             // 2^SB sets of 64 bytes
    input  wire clk, rst,
    input  wire lk_v, input wire lk_i, input wire [1:0] lk_x, input wire [22:4] lk_a,          // a miss: take it only when lk_rdy
    output wire lk_rdy,
    input  wire st_v, input wire [22:3] st_a, input wire [63:0] st_d, input wire [7:0] st_be,
    output reg  st_full,                                                // no more stores but those on their way
    input  wire iv_v, input wire [22:5] iv_a, output wire iv_rdy,       // others wrote this line
    output reg  f_v, f_i, f_n, output reg [1:0] f_x, output reg [22:4] f_a, output reg [127:0] f_d,                  // halves of the line, the wanted one first
    output reg  gone, gone_i,                                                  // the lookup two clocks ago is not here
    output reg  back,                                                   // its line has come: f_v the clock after next
    // to the memory: line writes with a mask, and reads
    output reg  c_v, c_we, output reg [22:5] c_a, output reg [255:0] c_d, output reg [31:0] c_m, input wire c_r,
    input  wire m_v, input wire [255:0] m_d, output wire m_r
);
    localparam TB = 18 - SB;
    integer k;
    // ---- A
    reg a_v, a_st, a_iv, a_i; reg [22:3] a_a; reg [63:0] a_d; reg [7:0] a_be;
    reg q_v, q_st, q_iv, q_i; reg [22:3] q_a; reg [63:0] q_d; reg [7:0] q_be;
    reg h_v, h_st, h_iv, h_i; reg [22:3] h_a; reg [63:0] h_d; reg [7:0] h_be;
    reg wait_m;                                         // a line is on its way
    assign lk_rdy = !st_v && !wait_m && !(a_v && !a_st && !a_iv) && !(q_v && !q_st && !q_iv) && !(h_v && !h_st && !h_iv) && (lk_i || !near);
    // a load right behind a store to its line would read the RAM too soon
    wire near = (a_v && a_a[12:5] == lk_a[12:5]) || (q_v && q_a[12:5] == lk_a[12:5]) || (h_v && h_a[12:5] == lk_a[12:5]);
    reg [1:0] a_x, q_x, h_x, w_x; always @(posedge clk) begin a_x <= lk_x; q_x <= a_x; h_x <= q_x; end
    assign iv_rdy = !st_v && !lk_v;
    always @(posedge clk) begin
        a_v <= !rst && (st_v || (lk_v ? lk_rdy : iv_v)); a_st <= st_v; a_iv <= !st_v && !lk_v; a_i <= lk_i;
        a_a <= st_v ? st_a : lk_v ? {lk_a, 1'b0} : {iv_a, 2'b0}; a_d <= st_d; a_be <= st_be;
        q_v <= !rst && a_v; q_st <= a_st; q_iv <= a_iv; q_i <= a_i; q_a <= a_a; q_d <= a_d; q_be <= a_be;
        h_v <= !rst && q_v; h_st <= q_st; h_iv <= q_iv; h_i <= q_i; h_a <= q_a; h_d <= q_d; h_be <= q_be;
    end
    // ---- the RAMs: a read port and a write port each
    reg         t_we0, t_we1; reg [SB-1:0] t_a; reg [TB:0] t_d;
    reg  [63:0] d_we; reg [SB-1:0] d_a; reg [255:0] d_d;
    (* ram_style = "block", no_rw_check *) reg [TB:0] t0 [0:(1<<SB)-1]; (* ram_style = "block", no_rw_check *) reg [TB:0] t1 [0:(1<<SB)-1];
    initial for (k = 0; k < (1 << SB); k = k + 1) begin t0[k] = 0; t1[k] = 0; end
    reg  [TB:0] t0q, t1q; wire [255:0] d0q, d1q;
    always @(posedge clk) begin
        t0q <= t0[a_a[SB+4:5]]; t1q <= t1[a_a[SB+4:5]];
        if (t_we0) t0[t_a] <= t_d; if (t_we1) t1[t_a] <= t_d;
    end
    genvar g; generate for (g = 0; g < 32; g = g + 1) begin : by
        (* ram_style = "block", no_rw_check *) reg [7:0] m0 [0:(1<<SB)-1]; (* ram_style = "block", no_rw_check *) reg [7:0] m1 [0:(1<<SB)-1];
        reg [7:0] q0, q1;
        always @(posedge clk) begin
            q0 <= m0[a_a[SB+4:5]]; q1 <= m1[a_a[SB+4:5]];
            if (d_we[g]) m0[d_a] <= d_d[8*g +: 8]; if (d_we[32+g]) m1[d_a] <= d_d[8*g +: 8];
        end
        assign d0q[8*g +: 8] = q0; assign d1q[8*g +: 8] = q1;
    end endgenerate
    // ---- H: byte 0 of the line at the top
    reg         h0, h1; reg [255:0] l0, l1; reg vic;
    always @(posedge clk) begin
        h0 <= t0q == {1'b1, q_a[22:SB+5]}; h1 <= t1q == {1'b1, q_a[22:SB+5]}; l0 <= d0q; l1 <= d1q;
        vic <= rst ? 1'b0 : vic ^ (q_v && !q_st);
    end
    wire h_lk = h_v && !h_st && !h_iv, h_s = h_v && h_st;
    // ---- the line on its way
    reg  [22:4] w_a; reg w_i, w_poison, asked; reg [2:0] old; reg have; reg [255:0] w_l; reg w_two;
    wire        same = h_a[22:5] == w_a[22:5];
    wire        rset = old[2] && h_a[SB+4:5] == w_a[SB+4:5];
    wire        take = have && !h_s && !h_iv_v; wire h_iv_v = h_v && h_iv;
    assign      m_r = !have;
    // ---- L
    reg         s_v, s_i, s_n, s_h0, s_m; reg s2_v; reg [127:0] s_o;
    wire [255:0] pick = take ? w_l : h0 ? l0 : l1;
    wire        hi = take ? !w_a[4] : !h_a[4];          // the wanted half is the upper one
    always @(posedge clk) begin
        gone <= !rst && h_lk && !h0 && !h1; gone_i <= h_i;
        back <= !rst && m_v && m_r && wait_m;
        s2_v <= !rst && ((h_lk && (h0 || h1)) || take); f_v <= !rst && ((h_lk && (h0 || h1)) || take || s2_v);
        f_n <= !((h_lk && (h0 || h1)) || take);
        if ((h_lk && (h0 || h1)) || take) begin f_i <= take ? w_i : h_i; f_a <= take ? w_a : h_a[22:4]; f_x <= take ? w_x : h_x; end
        if (s2_v) f_d <= s_o; else f_d <= hi ? pick[255:128] : pick[127:0];
        s_o <= hi ? pick[127:0] : pick[255:128];
        // writes
        d_we <= 64'd0; t_we0 <= 1'b0; t_we1 <= 1'b0;
        d_a <= take ? w_a[SB+4:5] : h_a[SB+4:5]; d_d <= take ? w_l : {4{h_d}};
        t_a <= take ? w_a[SB+4:5] : h_a[SB+4:5]; t_d <= {take, take ? w_a[22:SB+5] : h_a[22:SB+5]};
        if (take && !w_poison) begin d_we <= w_two ? {32'hffffffff, 32'd0} : {32'd0, 32'hffffffff}; t_we0 <= !w_two; t_we1 <= w_two; end
        else if (h_s) d_we <= {h1 && !(rset && w_two) ? wbe : 32'd0, h0 && !(rset && !w_two) ? wbe : 32'd0};   // nor into a line that has just taken its place
        else if (h_iv_v) begin t_we0 <= h0; t_we1 <= h1; end
        if (h_v && (h_s || h_iv) && old[2] && same) begin t_we0 <= !w_two; t_we1 <= w_two; d_we <= 64'd0; end   // it read the tags before the line was there
        old <= rst ? 3'd0 : take && !w_poison ? 3'b111 : {old[1:0], 1'b0};
        if (rst) begin wait_m <= 1'b0; have <= 1'b0; end
        else begin
            if (h_lk && !h0 && !h1) begin wait_m <= 1'b1; w_a <= h_a[22:4]; w_i <= h_i; w_x <= h_x; w_two <= vic; w_poison <= 1'b0; end
            if (wait_m && h_v && (h_st || h_iv) && same) w_poison <= 1'b1;
            if (m_v && m_r) begin have <= 1'b1; w_l <= m_d; end
            if (take) begin have <= 1'b0; wait_m <= 1'b0; end
        end
    end
    wire [31:0] wbe; genvar b; generate for (b = 0; b < 32; b = b + 1) begin : be assign wbe[b] = h_be[b & 7] && h_a[4:3] == (3 - (b >> 3)); end endgenerate
    // ---- stores of one line gather, and leave when another line's comes, a read must pass, or they have waited
    reg         g_v; reg [22:5] g_a; reg [255:0] g_d; reg [31:0] g_m; reg [4:0] g_t; reg want;
    reg  [3:0]  fw, fr; reg [3:0] fn; reg push, p_we; reg [22:5] p_a; reg [255:0] p_d; reg [31:0] p_m;
    (* ram_style = "distributed" *) reg [306:0] fq [0:15];
    wire        gs = g_a == h_a[22:5];
    integer j;
    wire        pop = (!c_v || c_r) && fw != fr;
    always @(posedge clk) begin
        push <= 1'b0; p_we <= 1'b1; p_a <= g_a; p_d <= g_d; p_m <= g_m;
        if (rst) begin g_v <= 1'b0; want <= 1'b0; g_t <= 0; g_m <= 0; end
        else begin
            g_t <= h_s ? 5'd0 : g_t + 5'd1;
            if (h_lk && !h0 && !h1) want <= 1'b1;
            if (h_s) begin
                if (g_v && !gs) push <= 1'b1;
                g_v <= 1'b1; g_a <= h_a[22:5];
                for (j = 0; j < 32; j = j + 1) begin if (wbe[j]) g_d[8*j +: 8] <= h_d[8*(j&7) +: 8]; g_m[j] <= wbe[j] || (g_v && gs && g_m[j]); end
            end else if (g_v && (want || &g_t)) begin push <= 1'b1; g_v <= 1'b0; g_m <= 0; end
            else if (want) begin push <= 1'b1; p_we <= 1'b0; p_a <= w_a[22:5]; want <= 1'b0; end
        end
        if (push) fq[fw] <= {p_we, p_a, p_m, p_d};
        fw <= rst ? 4'd0 : fw + {3'd0, push}; fr <= rst ? 4'd0 : fr + {3'd0, pop}; fn <= rst ? 4'd0 : fw - fr;
        st_full <= !rst && fn >= 4'd6;
        if (rst) c_v <= 1'b0; else if (!c_v || c_r) begin c_v <= fw != fr; {c_we, c_a, c_m, c_d} <= fq[fr]; end
    end
endmodule
`default_nettype wire

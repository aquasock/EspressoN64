// SPDX-License-Identifier: GPL-3.0-or-later
// The second cache: two ways of 32-byte lines on physical addresses, for code and data, read by the core's misses
// and written through by its stores, which bring nothing in. In order, a request a clock:
//   A request | Q the RAMs' outputs | H hit | L the half line, twice
// What it lacks it asks of the memory, behind the stores that came before. A store that meets a line on its way
// from the memory (poison) goes to the memory alone, and the line is not kept here.
// Stores wait in a queue of 16 lines that later ones join. They leave in groups, once 8 wait, some time has gone,
// a read wants one of the lines or `sync` asks; reads of other lines go before them.
`default_nettype none
module l2 #(parameter integer SB = 12) (             // 2^SB sets of 64 bytes
    input  wire clk, rst,
    input  wire lk_v, input wire lk_i, input wire [2:0] lk_x, input wire [22:4] lk_a,          // a miss: take it only when lk_rdy
    input  wire [12:5] lk_n, output wire lk_rdy,                          // lk_n: lk_a, right only for a load
    input  wire st_v, input wire [22:3] st_a, input wire [63:0] st_d, input wire [7:0] st_be,
    output reg  st_full,                                                // no more stores but those on their way
    input  wire sync, output reg empty,                                 // out with the stores; none is left
    input  wire iv_v, input wire [22:5] iv_a, output wire iv_rdy,       // others wrote this line
    output reg  f_v, f_i, f_n, output reg [2:0] f_x, output reg [22:4] f_a, output reg [127:0] f_d,                  // halves of the line, the wanted one first
    output reg  gone, gone_i, gone_d,                                                  // the lookup two clocks ago is not here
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
    assign lk_rdy = !st_v && !iv_v && !wait_m && !(a_v && !a_st && !a_iv) && !(q_v && !q_st && !q_iv) && !(h_v && !h_st && !h_iv) && (lk_i || !near);
    // a load right behind a store to its line would read the RAM too soon
    wire near = (a_v && a_a[12:5] == lk_n) || (q_v && q_a[12:5] == lk_n) || (h_v && h_a[12:5] == lk_n);
    reg [2:0] a_x, q_x, h_x, w_x; always @(posedge clk) begin a_x <= lk_x; q_x <= a_x; h_x <= q_x; end
    assign iv_rdy = !st_v;
    always @(posedge clk) begin
        a_v <= !rst && (st_v || iv_v || (lk_v && lk_rdy)); a_st <= st_v; a_iv <= !st_v && iv_v; a_i <= lk_i;
        a_a <= st_v ? st_a : iv_v ? {iv_a, 2'b0} : {lk_a, 1'b0}; a_d <= st_d; a_be <= st_be;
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
        gone <= !rst && h_lk && !h0 && !h1; gone_i <= h_i; gone_d <= !rst && h_lk && !h0 && !h1 && !h_i;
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
    // ---- stores
    reg  [15:0] e_v; reg [22:5] e_a [0:15]; reg [3:0] hd, tl; reg [4:0] n;       // the queue: who waits, for which line
    reg  j_v, j_hit; reg [3:0] j_s; reg [22:5] j_a; reg [31:0] j_be; reg [63:0] j_d;   // a store on its way in
    wire [15:0] eq; genvar e; generate for (e = 0; e < 16; e = e + 1) begin : cam assign eq[e] = e_v[e] && e_a[e] == h_a[22:5]; end endgenerate
    wire        j_new = j_v && !j_hit;
    wire        jm = j_new && j_a == h_a[22:5];                                  // the one before it opens this very line; else `eq` knows, also if the line has begun to leave
    wire [3:0]  j_at = j_hit ? j_s : tl;
    wire [31:0] mj, mh; wire [255:0] dh; reg [255:0] lv_d; reg [31:0] lv_m;
    genvar w; generate for (w = 0; w < 32; w = w + 1) begin : sq
        (* ram_style = "distributed" *) reg [7:0] d [0:15];
        always @(posedge clk) if (j_v && j_be[w]) d[j_at] <= j_d[8*(w&7) +: 8];
        assign dh[8*w +: 8] = d[hd];
    end endgenerate
    (* ram_style = "distributed" *) reg [31:0] ma [0:15]; (* ram_style = "distributed" *) reg [31:0] mb [0:15];
    assign mj = ma[j_at]; assign mh = mb[hd];
    always @(posedge clk) if (j_v) begin ma[j_at] <= (j_hit ? mj : 32'd0) | j_be; mb[j_at] <= (j_hit ? mj : 32'd0) | j_be; end
    // leaving: out of the comparison first, a clock for a store that has just met it, then out
    reg  [1:0]  lv; reg grp; reg [3:0] cnt; reg [5:0] rest; reg [7:0] age; reg want, w1, own;
    integer j;
    wire        c_free = !c_v || c_r;
    wire        start = lv == 2'd0 && grp && e_v[hd] && !(want && w1 && !own);
    always @(posedge clk) begin
        j_v <= !rst && h_s; j_hit <= jm || |eq; j_a <= h_a[22:5]; j_be <= wbe; j_d <= h_d;
        j_s <= jm ? j_at : {|eq[15:8], |{eq[15:12], eq[7:4]}, |{eq[15:14], eq[11:10], eq[7:6], eq[3:2]}, |{eq[15], eq[13], eq[11], eq[9], eq[7], eq[5], eq[3], eq[1]}};
        if (j_new) begin e_v[tl] <= 1'b1; e_a[tl] <= j_a; tl <= tl + 4'd1; end
        own <= 1'b0; for (j = 0; j < 16; j = j + 1) if (e_v[j] && e_a[j] == w_a[22:5]) own <= 1'b1;
        if (h_lk && !h0 && !h1) begin want <= 1'b1; w1 <= 1'b0; end else w1 <= want && !j_v;                       // `own` is of the line, and of all before it
        if (start) begin e_v[hd] <= 1'b0; lv <= 2'd1; end
        if (lv == 2'd1) lv <= 2'd2;
        if (lv == 2'd2) begin lv_d <= dh; lv_m <= mh; lv <= 2'd3; end
        if (c_free) begin
            c_v <= 1'b0;
            if (lv == 2'd3) begin c_v <= 1'b1; c_we <= 1'b1; c_a <= e_a[hd]; c_m <= lv_m; c_d <= lv_d; hd <= hd + 4'd1; lv <= 2'd0; end
            else if (want && w1 && !own && lv == 2'd0) begin c_v <= 1'b1; c_we <= 1'b0; c_a <= w_a[22:5]; want <= 1'b0; w1 <= 1'b0; end
        end
        n <= n + {4'd0, j_new} - {4'd0, c_free && lv == 2'd3};
        age <= n == 0 || grp ? 8'd0 : age + {7'd0, age != 8'hff};
        if (rest != 0) rest <= rest - 6'd1;
        if (!grp) begin cnt <= 4'd0; if (n != 0 && (((n >= 5'd8 || age >= 8'd140) && rest == 0) || sync || (want && w1 && own))) grp <= 1'b1; end
        else begin
            if (c_free && lv == 2'd3) cnt <= cnt + {3'd0, cnt != 4'd15};
            if (n == 0 || (cnt == 4'd15 && !sync && !(want && own) && lv == 2'd0 && !start)) begin grp <= 1'b0; rest <= 6'd36; end
        end
        st_full <= n >= 5'd9;
        empty <= n == 0 && lv == 2'd0 && !c_v && !j_v && !h_s && !(q_v && q_st) && !(a_v && a_st) && !st_v;
        if (rst) begin e_v <= 16'd0; hd <= 4'd0; tl <= 4'd0; n <= 5'd0; lv <= 2'd0; grp <= 1'b0; rest <= 6'd0; age <= 8'd0; want <= 1'b0; w1 <= 1'b0; c_v <= 1'b0; st_full <= 1'b0; empty <= 1'b0; end
    end
endmodule
`default_nettype wire

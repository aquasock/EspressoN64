// SPDX-License-Identifier: GPL-3.0-or-later
// A timing study: the integer loop of a VR4300 cut for the GW5A's 13 ns.
//   F0 pc | F1 cache RAM | D decode, tag, predict | R registers | X forward, ALU | M1 data RAM address, branch | M2 align, tag | W
// A miss, or a load right behind a store to the same place, is run again from M2: nothing stalls on a late signal.
`default_nettype none
module core (
    input  wire clk, rst,
    // l2.v: misses, fills, stores
    output wire lk_v, lk_i, output wire [1:0] lk_x, output wire [22:4] lk_a, input wire lk_rdy,
    input  wire f_v, f_i, f_n, input wire [1:0] f_x, input wire [22:4] f_a, input wire [127:0] f_d, input wire gone, gone_i,
    output reg  s_we, output reg [31:0] s_addr, output reg [63:0] s_d, output reg [7:0] s_be, input wire st_full,
    input  wire map_on, input wire [19:0] iv, ip, dv, dp,                                                     // one page each, as MiSTer's small tables
    output reg  c_v, c_we, output reg [31:0] c_pc, output reg [4:0] c_rd, output reg [63:0] c_d
);
    // ------------------------------------------------ controls that cross stages
    wire        stall;                                  // R waits: F0 F1 D R hold, X gets nothing
    reg         rd_r, rd_an; reg [31:0] rd_pc;          // a branch went elsewhere; and its delay slot does not count
    reg         rp_r, rp_miss, rp_i; reg [31:0] rp_pc, rp_ma;   // run again from here
    reg         hold;                                   // a line is being fetched
    // ------------------------------------------------ F0
    reg  [31:0] pc = 32'h80000000;
    wire        ptk; wire [31:0] ptgt;
    wire [31:0] pc4 = pc + 32'd4;
    wire        go = !stall && !hold;
    always @(posedge clk)
        if (rst) pc <= 32'h80000000;
        else if (rp_r) pc <= rp_pc;
        else if (gd) pc <= sv_pc;
        else if (rd_r) pc <= rd_pc;
        else if (go) pc <= ptk ? ptgt : e1 ? e1_t : pc4;
    wire gd = gone && !gone_i; reg [31:0] sv_pc; always @(posedge clk) if (rp_r) sv_pc <= rp_pc;    // started again too early: the line is not in l2 either
    // ------------------------------------------------ caches' RAMs
    wire        fi_we = f_v && f_i, fd1 = f_v && !f_i && !f_n; reg fd2; reg [63:0] fd_l; reg [9:4] fd_h; reg [12:10] fd_x;
    wire [9:0]  fi_a = {f_x, f_a[11:5], f_a[4] ^ f_n};
    wire [20:0] f_t = {1'b1, 9'd0, f_a[22:12]};
    always @(posedge clk) begin fd2 <= fd1 && !rst; if (fd1) fd_l <= f_d[63:0]; end
    (* ram_style = "block" *) reg [63:0] ic0 [0:1023]; (* ram_style = "block" *) reg [63:0] ic1 [0:1023]; (* ram_style = "block" *) reg [31:0] bt [0:511]; (* ram_style = "block" *) reg [20:0] it [0:511];
    (* ram_style = "block" *) reg [1:0]  bh [0:2047];
    reg  [63:0] ic0_q, ic1_q; reg [31:0] bq; reg btw; reg [8:0] btw_a; reg [31:0] btw_d; reg [20:0] it_q; reg [1:0] bh_q; reg bw; reg [10:0] bw_a; reg [1:0] bw_d;
    integer k; initial begin for (k = 0; k < 512; k = k + 1) begin it[k] = 0; dt[k] = 0; bt[k] = 0; end for (k = 0; k < 2048; k = k + 1) bh[k] = 1; end
    always @(posedge clk) begin
        if (!stall) begin ic0_q <= ic0[pc[13:4]]; ic1_q <= ic1[pc[13:4]]; bq <= bt[pc[10:2]]; it_q <= it[pc[13:5]]; bh_q <= bh[pc[12:2]]; end
        if (fi_we) begin ic0[fi_a] <= f_d[127:64]; ic1[fi_a] <= f_d[63:0]; end
        if (fi_we) it[fi_a[9:1]] <= {f_n, f_t[19:0]};
        if (btw) bt[btw_a] <= btw_d;
        if (bw) bh[bw_a] <= bw_d;
    end
    // ------------------------------------------------ F1
    reg  v1; reg [31:0] pc1;
    wire kill = rp_r || rd_r || gd;
    // where a branch seen before went: {there, whatever the history says, pc[18:11], target[23:2]}
    wire e1 = v1 && bq[31] && bq[29:22] == pc1[18:11] && (bq[30] || bh_q[1]); wire [31:0] e1_t = {pc1[31:24], bq[21:0], 2'b00};                          // what is before X
    always @(posedge clk)
        if (rst || kill) v1 <= 1'b0;
        else if (!stall) begin v1 <= !hold && !ptk; pc1 <= pc; end
    // ------------------------------------------------ D
    reg         vd; reg [31:0] pcd, i; reg [20:0] td; reg [1:0] bd; reg [19:0] ipd; reg dsd;
    reg ed; reg [31:0] et;
    wire [31:0] raw = pc1[3] ? (pc1[2] ? ic1_q[31:0] : ic1_q[63:32]) : (pc1[2] ? ic0_q[31:0] : ic0_q[63:32]);
    always @(posedge clk)
        if (rst || kill) vd <= 1'b0;
        else if (!stall) begin
            vd <= v1; ed <= e1 && !ptk; et <= e1_t; pcd <= pc1; i <= raw; td <= it_q; bd <= bh_q;
            ipd <= map_on && pc1[31:12] == iv ? ip : {3'd0, pc1[28:12]};
        end
    wire [5:0]  op = i[31:26], fn = i[5:0];
    wire        ihit = td == {1'b1, ipd};
    wire        sp = op == 6'd0, ri = op == 6'd1;
    wire        d_j = op[5:1] == 5'd1, d_jr = sp && fn[5:1] == 5'd4;
    wire        d_cb = (ri && i[19:18] == 2'd0) || op[5:2] == 4'd1 || op[5:2] == 4'd5;
    wire        d_lk = op[5:2] == 4'd5 || (ri && i[17]);
    wire        d_link = op == 6'd3 || (sp && fn == 6'd9) || (ri && i[20]);
    wire        d_ra = d_jr && i[25:21] == 5'd31;
    wire [31:0] pcd4 = pcd + 32'd4, pcd8 = pcd + 32'd8;
    wire [31:0] d_bt = pcd4 + {{14{i[15]}}, i[15:0], 2'b00};
    reg  [31:0] ras0, ras1, ras2, ras3, ras4, ras5, ras6, ras7;
    // the target is chosen by a few bits of the instruction, whether to take it by a few more
    assign ptk  = vd && (((d_j || (d_cb && bd[1])) && !ed) || d_ra);
    wire   d_bog = ed && !d_j && !d_cb && !d_jr;        // the target of some other branch: forget it, and again
    assign ptgt = op[1] && !op[2] ? {pcd4[31:28], i[25:0], 2'b00} : sp ? ras0 : d_bt;
    always @(posedge clk) if (!stall && vd && !kill && ihit) begin
        if (d_link) begin ras0 <= pcd8; ras1 <= ras0; ras2 <= ras1; ras3 <= ras2; ras4 <= ras3; ras5 <= ras4; ras6 <= ras5; ras7 <= ras6; end
        else if (d_ra) begin ras0 <= ras1; ras1 <= ras2; ras2 <= ras3; ras3 <= ras4; ras4 <= ras5; ras5 <= ras6; ras6 <= ras7; end
    end
    always @(posedge clk) if (rst || kill) dsd <= 1'b0; else if (!stall && vd) dsd <= d_j || d_jr || d_cb;
    // ------------------------------------------------ R
    reg         vr, r_im, r_ds, r_we, r_ld, r_st, r_sh, r_imm, r_ua, r_ub; reg [31:0] pcr; reg [4:0] r_rs, r_rt, r_rd;
    reg  [63:0] r_iv; reg [15:0] r_i16; reg [31:0] r_pt; reg r_ptk, r_cb, r_jr, r_lk; reg [2:0] r_cc;
    reg  [2:0]  r_op; reg r_32, r_sub, r_uns; reg [1:0] r_shk; reg [5:0] r_sa; reg r_sv; reg [2:0] r_ms;
    localparam ADD = 0, AND_ = 1, OR_ = 2, XOR_ = 3, NOR_ = 4, SLT = 5, PASS = 6;
    wire d_shi = sp && ((fn[5:3] == 0 && fn[1:0] != 1) || (fn[5:4] == 1 && fn[2] && fn[1:0] != 1 && !fn[3]) || (fn[5:3] == 7 && fn[1:0] != 1));
    wire d_alu = sp && (fn[5:3] == 4 || fn[5:1] == 5'h15 || fn[5:2] == 4'hb);
    wire d_ai = op[5:3] == 3'd1 || op[5:1] == 5'h0c;
    wire d_ld = (op[5:3] == 3'd4 && op[1:0] != 2) || op == 6'h37, d_st = (op[5:3] == 3'd5 && !op[2] && op[1:0] != 2) || op == 6'h3f;
    always @(posedge clk)
        if (rst || kill) vr <= 1'b0;                        // a delay slot waits here one clock at most: it is past when its branch turns
        else if (!stall) begin
            vr <= vd; pcr <= pcd; r_im <= !ihit; r_ds <= dsd;
            r_we <= ihit && (((d_shi || d_alu || (sp && fn == 6'd9)) && i[15:11] != 0) || ((d_ai || d_ld) && i[20:16] != 0) || op == 6'd3 || (ri && i[20]));
            r_rd <= (op == 6'd3 || ri) ? 5'd31 : sp ? i[15:11] : i[20:16];
            r_ld <= ihit && d_ld; r_st <= ihit && d_st; r_sh <= d_shi; r_rs <= i[25:21]; r_rt <= i[20:16];
            r_ua <= i[25:21] != 0; r_ub <= i[20:16] != 0 && (sp || d_st || d_cb);
            r_imm <= d_ai || d_link; r_i16 <= i[15:0];
            r_iv <= d_link ? {{32{pcd8[31]}}, pcd8} : op[2:0] == 7 && op[3] ? {{32{i[15]}}, i[15:0], 16'd0} : op[3] && op[2] ? {48'd0, i[15:0]} : {{48{i[15]}}, i[15:0]};
            r_pt <= ed && !d_ra ? et : ptgt; r_ptk <= ed || ptk; r_j <= ihit && d_j; r_ra <= d_ra; r_bog <= ihit && d_bog; r_ack <= ei && lk_rdy; r_cb <= ihit && d_cb; r_jr <= ihit && d_jr; r_lk <= d_lk; r_cc <= {ri, ri ? i[16] : op[1], op[0]};
            r_op <= d_link || op == 6'h0f ? PASS : (sp ? fn[5:1] == 5'h15 : op[5:1] == 5'h05) ? SLT : (sp ? fn[2:0] == 4 : op == 6'h0c) ? AND_ : (sp ? fn[2:0] == 5 : op == 6'h0d) ? OR_ :
                    (sp ? fn[2:0] == 6 : op == 6'h0e) ? XOR_ : (sp && fn[2:0] == 7) ? NOR_ : ADD;
            if (sp && fn[5:2] == 4'hb) r_op <= ADD;
            r_32 <= sp ? fn[5:2] == 4'h8 : op[5:1] == 5'h04; r_sub <= sp && fn[1]; r_uns <= sp ? fn[0] : op[0];
            r_shk <= fn[1:0]; r_sv <= fn[2] && !fn[5]; r_sa <= {fn[5] && fn[2], i[10:6]};
            r_ms <= {fn[5] | fn[4], op[2], 1'b0};
            r_mz <= op[1:0]; r_mu <= op[2]; r_md <= op[4];
        end
    reg r_j, x_j, m1_j, r_ra, x_ra, m1_ra, r_bog, x_bog, m1_bog, m2_bog, r_ack, x_ack, m1_ack, m2_ack, x_pb, m1_pb;
    reg [1:0] r_mz; reg r_mu, r_md;                     // memory: size, unsigned, 64 bits
    (* ram_style = "distributed" *) reg [63:0] ra [0:31]; (* ram_style = "distributed" *) reg [63:0] rb [0:31];
    initial for (k = 0; k < 32; k = k + 1) begin ra[k] = 0; rb[k] = 0; end
    reg         w_we; reg [4:0] w_rd; reg [63:0] w_d;
    always @(posedge clk) if (w_we) begin ra[w_rd] <= w_d; rb[w_rd] <= w_d; end
    wire [63:0] ga = w_we && w_rd == r_rs ? w_d : ra[r_rs], gb = w_we && w_rd == r_rt ? w_d : rb[r_rt];
    // ------------------------------------------------ X
    reg         vx, x_im, x_ds, x_we, x_ld, x_st, x_sh; reg [31:0] pcx; reg [4:0] x_rd;
    reg  [63:0] x_a, x_b; reg [1:0] x_fa, x_fb; reg [15:0] x_i16; reg [31:0] x_pt; reg x_ptk, x_cb, x_jr, x_lk; reg [2:0] x_cc;
    reg  [2:0]  x_op; reg x_32, x_sub, x_uns; reg [1:0] x_shk; reg [5:0] x_sa; reg x_sv, x_s64; reg [1:0] x_mz; reg x_mu, x_md;
    reg         vm1, m1_im, m1_ds, m1_we, m1_ld, m1_st, m1_sh; reg [31:0] pcm1; reg [4:0] m1_rd; reg [63:0] m1_r;
    reg         vm2, m2_im, m2_ds, m2_we, m2_ld, m2_st; reg [31:0] pcm2; reg [4:0] m2_rd; reg [63:0] m2_r;
    wire ax = r_ua && x_we && x_rd == r_rs, am1 = r_ua && m1_we && m1_rd == r_rs, am2 = r_ua && m2_we && m2_rd == r_rs;
    wire bx = r_ub && x_we && x_rd == r_rt, bm1 = r_ub && m1_we && m1_rd == r_rt, bm2 = r_ub && m2_we && m2_rd == r_rt;
    assign stall = vr && (((ax || bx) && (x_ld || x_sh)) || ((am1 || bm1) && m1_ld));       // (x_we and m1_we are only of valid ones)
    wire kx = kill;
    always @(posedge clk) begin
        vx <= vr && !stall && !kx && !rst; x_we <= vr && !stall && !kx && !rst && r_we;
        pcx <= pcr; x_im <= r_im; x_ds <= r_ds; x_ld <= r_ld; x_st <= r_st; x_sh <= r_sh; x_rd <= r_rd;
        x_a <= ga; x_b <= r_imm ? r_iv : gb;
        x_fa <= ax ? 2'd1 : am1 ? 2'd2 : am2 ? 2'd3 : 2'd0; x_fb <= r_imm ? 2'd0 : bx ? 2'd1 : bm1 ? 2'd2 : bm2 ? 2'd3 : 2'd0;
        x_i16 <= r_i16; x_pt <= r_pt; x_ptk <= r_ptk; x_cb <= r_cb; x_jr <= r_jr; x_lk <= r_lk; x_cc <= r_cc;
        x_op <= r_op; x_32 <= r_32; x_sub <= r_sub; x_uns <= r_uns; x_shk <= r_shk; x_sa <= r_sa; x_sv <= r_sv; x_s64 <= r_ms[2];
        x_j <= r_j; x_ra <= r_ra; x_bog <= r_bog; x_ack <= r_ack; x_pb <= r_ptk && r_pt[23:2] != r_bt[23:2];
        x_mz <= r_mz; x_mu <= r_mu; x_md <= r_md;
    end
    wire [63:0] fa = x_fa[1] ? (x_fa[0] ? w_d : m2_r) : (x_fa[0] ? m1_r : x_a);
    wire [63:0] fb = x_fb[1] ? (x_fb[0] ? w_d : m2_r) : (x_fb[0] ? m1_r : x_b);
    wire [63:0] sum = x_sub ? fa - fb : fa + fb;
    wire        lt = x_uns ? fa < fb : $signed(fa) < $signed(fb);
    wire [63:0] lg = x_op[1:0] == 1 ? fa & fb : x_op[1:0] == 2 ? fa | fb : x_op[1:0] == 3 ? fa ^ fb : ~(fa | fb);
    reg  [63:0] alu;
    always @* case (x_op)
        ADD: alu = {x_32 ? {32{sum[31]}} : sum[63:32], sum[31:0]};
        SLT: alu = {63'd0, lt};
        PASS: alu = fb;
        default: alu = lg;
    endcase
    // shifts: turned right by the amount in two halves, then masked
    wire [5:0]  amt0 = x_sv ? {x_s64 && fa[5], fa[4:0]} : x_sa;
    wire [63:0] sv = x_s64 ? fb : {fb[31:0], fb[31:0]};
    // ------------------------------------------------ M1
    reg  [63:0] m1_a, m1_b, m1_v; reg [5:0] m1_amt; reg [1:0] m1_shk; reg m1_s64; reg [31:0] m1_ma, m1_pt; reg m1_ptk, m1_cb, m1_jr, m1_lk; reg [2:0] m1_cc;
    reg  [1:0]  m1_mz; reg m1_mu, m1_md;
    wire        k1 = rp_r || (rd_r && (vm1 || rd_an));   // X's: behind the delay slot
    always @(posedge clk) begin
        vm1 <= vx && !k1 && !rst; m1_we <= vx && !k1 && !rst && x_we;
        pcm1 <= pcx; m1_im <= x_im; m1_ds <= x_ds; m1_ld <= x_ld; m1_st <= x_st; m1_sh <= x_sh; m1_rd <= x_rd;
        m1_r <= alu; m1_a <= fa; m1_b <= fb; m1_v <= sv; m1_amt <= amt0; m1_shk <= x_shk; m1_s64 <= x_s64;
        m1_ma <= fa[31:0] + {{16{x_i16[15]}}, x_i16};
        m1_pt <= x_pt; m1_ptk <= x_ptk; m1_cb <= x_cb; m1_jr <= x_jr; m1_lk <= x_lk; m1_cc <= x_cc; m1_mz <= x_mz; m1_mu <= x_mu; m1_md <= x_md;
        m1_j <= x_j; m1_ra <= x_ra; m1_bog <= x_bog; m1_ack <= x_ack; m1_pb <= x_pb;
        if (rst) vm1 <= 1'b0;
    end
    // branch: 000 beq 001 bne 010 blez 011 bgtz 1x0 bltz 1x1 bgez ({ri, ri ? rt[0] : op[1], op[0]})
    wire        eq = m1_a == m1_b, neg = m1_a[63], zr = m1_a == 64'd0;
    wire        tk = m1_cc[2] ? neg ^ m1_cc[1] : m1_cc[1] ? (neg || zr) ^ m1_cc[0] : eq ^ m1_cc[0];
    wire        jd = m1_a[31:0] != m1_pt;
    wire [31:0] m1_p8 = pcm1 + 32'd8;
    wire        live1 = vm1 && !rp_r && !(rd_r && rd_an);
    always @(posedge clk) begin
        rd_r <= !rst && live1 && ((m1_cb && (tk != m1_ptk || (m1_lk && !tk) || m1_pb)) || (m1_j && (m1_pb || !m1_ptk)) || (m1_jr && (!m1_ptk || jd)));
        rd_an <= m1_cb && m1_lk && !tk;
        rd_pc <= m1_jr ? m1_a[31:0] : tk || m1_j ? m1_bt : m1_p8;
        btw <= (live1 && ((m1_cb && tk) || m1_j || (m1_jr && !m1_ra))) || (live1 && m1_bog); btw_a <= pcm1[10:2];
        btw_d <= {!m1_bog, !m1_cb, pcm1[18:11], m1_jr ? m1_a[23:2] : m1_bt[23:2]};
        bw <= live1 && m1_cb; bw_a <= pcm1[12:2]; bw_d <= tk ? (m1_bh[1] ? 2'd3 : m1_bh + 2'd1) : (m1_bh[1] ? m1_bh - 2'd1 : 2'd0);
    end
    reg [31:0] r_bt, x_bt, m1_bt; reg [1:0] r_bh, x_bh, m1_bh;
    always @(posedge clk) begin if (!stall) begin r_bt <= d_j ? {pcd4[31:28], i[25:0], 2'b00} : d_bt; r_bh <= bd; end x_bt <= r_bt; x_bh <= r_bh; m1_bt <= x_bt; m1_bh <= x_bh; end
    wire        left = m1_shk == 2'd0;
    wire [5:0]  turn = left ? -m1_amt : m1_amt;
    wire [127:0] t0 = {m1_v, m1_v} >> {turn[5:0]};
    // the mask: which bits came round
    wire [63:0] mk = left ? ~64'd0 << m1_amt : (m1_s64 ? ~64'd0 : 64'h00000000ffffffff) >> m1_amt;
    wire        sg = m1_shk == 2'd3 && (m1_s64 ? m1_v[63] : m1_v[31]);
    wire [63:0] s1 = (t0[63:0] & mk) | ({64{sg}} & ~mk);
    wire [63:0] shr = m1_s64 ? s1 : {{32{s1[31]}}, s1[31:0]};
    // ------------------------------------------------ data cache, 8 KiB
    (* ram_style = "block" *) reg [20:0] dt [0:511];
    reg  [20:0] dt_q; wire [63:0] dc_q;
    reg         w_st; reg [31:0] w_ma; reg [63:0] w_sd; reg [7:0] w_be;
    wire        fd_we = fd1 || fd2, dwe = fd_we || w_st;     // f_a and f_x stay a clock longer
    wire [9:0]  dwa = fd_we ? {f_x[0], f_a[11:4], fd2} : w_ma[12:3]; wire [63:0] dwd = fd2 ? fd_l : fd1 ? f_d[127:64] : w_sd; wire [7:0] dwb = fd_we ? 8'hff : w_be;
    genvar g; generate for (g = 0; g < 8; g = g + 1) begin : dc
        (* ram_style = "block" *) reg [7:0] m [0:1023]; reg [7:0] q;
        always @(posedge clk) begin q <= m[m1_ma[12:3]]; if (dwe && dwb[g]) m[dwa] <= dwd[8*g +: 8]; end
        assign dc_q[8*g +: 8] = q;
    end endgenerate
    always @(posedge clk) begin dt_q <= dt[m1_ma[12:4]]; if (fd1) dt[{f_x[0], f_a[11:4]}] <= f_t; end
    // ------------------------------------------------ M2
    reg  [31:0] m2_ma; reg [19:0] m2_pp; reg [63:0] m2_b; reg [1:0] m2_mz; reg m2_mu, m2_md, m2_cf;
    wire        kd = rp_r || (rd_r && rd_an);
    always @(posedge clk) begin
        vm2 <= vm1 && !kd && !rst; m2_we <= vm1 && !kd && !rst && m1_we;
        pcm2 <= pcm1; m2_im <= m1_im; m2_ds <= m1_ds; m2_ld <= m1_ld; m2_st <= m1_st; m2_rd <= m1_rd;
        m2_r <= m1_sh ? shr : m1_r; m2_b <= m1_b; m2_ma <= m1_ma; m2_mz <= m1_mz; m2_mu <= m1_mu; m2_md <= m1_md;
        m2_pp <= map_on && m1_ma[31:12] == dv ? dp : {3'd0, m1_ma[28:12]}; m2_bog <= m1_bog; m2_ack <= m1_ack; full <= st_full;
        m2_cf <= m1_ld && ((vm2 && m2_st && m2_ma[12:3] == m1_ma[12:3]) || (w_st && w_ma[12:3] == m1_ma[12:3]));
    end
    wire        dhit = dt_q == {1'b1, m2_pp};
    reg         full;
    wire        again = m2_im || (m2_ld && (!dhit || m2_cf)) || (m2_st && full) || m2_bog;
    wire [1:0]  z = m2_md ? 2'd3 : m2_mz;               // byte, half, (none), word; 64 bits by m2_md
    wire [31:0] lw = m2_ma[2] ? dc_q[31:0] : dc_q[63:32];
    wire [15:0] lh = m2_ma[1] ? lw[15:0] : lw[31:16];
    wire [7:0]  lb = m2_ma[0] ? lh[7:0] : lh[15:8];
    wire        lsg = !m2_mu && (m2_mz == 0 ? lb[7] : m2_mz == 1 ? lh[15] : lw[31]);
    wire [63:0] la = m2_md ? dc_q : {{32{lsg}}, m2_mz[1] ? lw[31:16] : {16{lsg}}, m2_mz[1] ? lw[15:8] : m2_mz[0] ? lh[15:8] : {8{lsg}}, m2_mz[1] ? lw[7:0] : m2_mz[0] ? lh[7:0] : lb};
    // ------------------------------------------------ W
    wire live2 = vm2 && !rp_r;
    wire [63:0] sd = m2_md ? m2_b : m2_mz[1] ? {2{m2_b[31:0]}} : m2_mz[0] ? {4{m2_b[15:0]}} : {8{m2_b[7:0]}};
    wire [7:0]  be = m2_md ? 8'hff : m2_mz[1] ? 8'hf0 >> {m2_ma[2], 2'b00} : m2_mz[0] ? 8'hc0 >> {m2_ma[2:1], 1'b0} : 8'h80 >> m2_ma[2:0];
    always @(posedge clk) begin
        w_we <= !rst && live2 && m2_we && !again; w_rd <= m2_rd; w_d <= m2_ld ? la : m2_r;
        w_st <= !rst && live2 && m2_st && !again && dhit; w_ma <= m2_ma; w_sd <= sd; w_be <= be;
        s_we <= !rst && live2 && m2_st && !m2_im && !full && !m2_bog; s_addr <= {m2_pp, m2_ma[11:3], 3'd0}; s_d <= sd; s_be <= be;
        rp_r <= !rst && live2 && again; rp_miss <= m2_im ? !m2_ack : m2_ld && !dhit && !m2_bog; rp_i <= m2_im;
        rp_pc <= m2_ds ? pcm2 - 32'd4 : pcm2; rp_ma <= m2_im ? {map_on && pcm2[31:12] == iv ? ip : {3'd0, pcm2[28:12]}, pcm2[11:0]} : {m2_pp, m2_ma[11:0]};
        rp_ix <= m2_im ? pcm2[13:12] : {1'b0, m2_ma[12]};
        c_v <= !rst && live2 && !again; c_we <= m2_we; c_pc <= pcm2; c_rd <= m2_rd; c_d <= m2_ld ? la : m2_r;
    end
    reg [1:0] rp_ix;                                    // the cache's own index: the address before its page is turned
    // ------------------------------------------------ misses
    // A load's: what follows starts again at once, and gets to M1 just as l2's answer is in. Code's: l2 is asked from D
    // (ei), and again from M2 if it could not listen then. hold stops the fetch when the line will take longer.
    reg         pend, busy; reg p_i; reg [1:0] p_x; reg [22:4] p_a;
    wire        rl = rp_r && rp_miss;
    wire        ei = vd && !ihit && !stall && !kill && !busy && !pend && !hold;
    assign      lk_v = rl || pend || ei;
    assign      lk_i = pend ? p_i : rl ? rp_i : 1'b1;
    assign      lk_x = pend ? p_x : rl ? rp_ix : pcd[13:12];
    assign      lk_a = pend ? p_a : rl ? rp_ma[22:4] : {ipd[10:0], pcd[11:4]};
    always @(posedge clk)
        if (rst) begin hold <= 1'b0; pend <= 1'b0; busy <= 1'b0; end
        else begin
            busy <= !kill && (busy || (ei && lk_rdy));
            if (rl && !pend) begin p_i <= rp_i; p_x <= rp_ix; p_a <= rp_ma[22:4]; end
            pend <= (rl || pend) && !lk_rdy;
            if (gd || (gone && busy && !kill) || (rl && (rp_i || !lk_rdy))) hold <= 1'b1;
            else if (f_v && (f_n || !f_i) && !pend && !rl) hold <= 1'b0;
        end
endmodule
`default_nettype wire

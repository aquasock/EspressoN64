// SPDX-License-Identifier: GPL-3.0-or-later
// The integer pipeline of a VR4300 cut for the GW5A's 13 ns; study/core/ with everything. Floating point is fp.v's; what it loads, stores and moves goes through here.
//   F0 pc | F1 cache RAM, page | D decode, tag, predict | R registers | X forward, ALU | M1 data RAM address, page, branch | M2 align, tag | W
// A miss, or a load right behind a store to the same place, is run again from M2: nothing stalls on a late signal.
// So does all that is rare: sys.v is told at W why (rp_x an exception, rp_w a page not in the small table, rp_o an
// I/O or uncached access), holds the fetch meanwhile (shold), and may send it elsewhere (sj).
// Uncached data and code go into the caches' RAMs without a tag; ext_v and ub say that the next one may have them.
// Instructions that change the system (sy) let nothing past R until they are done.
`default_nettype none
module core #(parameter [31:0] PC0 = 32'hbfc00000) (
    input  wire clk, rst,
    // l2.v: misses, fills, stores
    output wire lk_v, lk_i, output wire [2:0] lk_x, output wire [22:4] lk_a, output wire [12:5] lk_n, input wire lk_rdy,
    input  wire f_v, f_i, f_n, input wire [2:0] f_x, input wire [22:4] f_a, input wire [127:0] f_d, input wire gone, gone_i, gone_d,
    output reg  s_we, output reg [31:0] s_addr, output reg [63:0] s_d, output reg [7:0] s_be, input wire st_full,
    output reg  s_io,                                   // the store is not to the RDRAM
    // sys.v
    input  wire shold, sj, input wire [31:0] sj_pc, input wire irq, input wire [1:0] mode, input wire b64, input wire [3:0] cu, input wire llbit,
    output reg  rp_r, rp_x, rp_w, rp_o, rp_i, rp_st, rp_ds, output reg [4:0] rp_xc, output reg [1:0] rp_ce, output reg rp_dw, output reg [31:0] rp_pc, rp_va, output reg [28:0] rp_pa,
    output wire c_sy, output reg [4:0] sy_op, sy_rd, output wire [31:0] sy_a, output wire [63:0] sy_d, output wire kx, input wire sy_busy,
    output wire mf_v, mf_d, output wire [4:0] mf_rd, input wire mf_ok, input wire [63:0] mf_q,
    input  wire ut_i, ut_d, ut_clr, input wire [31:12] ut_va, input wire [28:12] ut_pa, input wire ut_c, ut_o, ut_w,     // a page for the small tables: uncached, I/O, may be written
    input  wire ci_i, ci_d, input wire [13:4] ci_a, output wire ci_ok,                                          // CACHE: forget this line
    input  wire o_v, o_i, input wire [28:4] o_a, input wire [1:0] o_x, input wire [127:0] o_q, output wire o_ok,        // I/O's answer
    // md.v
    input  wire fr,                                     // floating point's 32 registers, not 16
    output wire md_go, output wire [3:0] md_op, output wire [63:0] md_a, md_b, output reg md_ok, input wire md_busy, input wire [63:0] hi, lo,
    output wire c_v, output reg c_we, output reg [31:0] c_pc, output reg [4:0] c_rd, output reg [63:0] c_d
);
    // ------------------------------------------------ controls that cross stages
    wire        stall;                                  // R waits: F0 F1 D R hold, X gets nothing
    reg         rd_r, rd_an, rd_t; reg [31:0] rd_a, rd_b; wire [31:0] rd_pc = rd_t ? rd_a : rd_b;          // a branch went elsewhere; and its delay slot does not count
    reg         rp_miss, rp_u; reg ext_v, ext_t; wire ext = ext_v && !ext_t;               // run again from here
    reg         hold;                                   // a line is being fetched
    // ------------------------------------------------ F0
    reg  [31:0] pc = PC0;
    wire        ptk; wire [31:0] ptgt;
    wire [31:0] pc4 = pc + 32'd4;
    wire        go = !stall && !hold && !shold;
    wire gd = gone_d; reg [31:0] sv_pc; always @(posedge clk) if (rp_r) sv_pc <= rp_pc;    // started again too early: the line is not in l2 either
    // ------------------------------------------------ caches' RAMs
    assign      o_ok = !f_v;                            // I/O's answer goes in between the lines of l2
    wire        ov = o_v && !f_v;
    wire        ff_n = f_v && f_n; wire [2:0] ff_x = f_v ? f_x : {!o_i, o_x}; wire [11:4] ff_a = f_v ? f_a[11:4] : o_a[11:4];
    wire [127:0] ff_d = f_v ? f_d : o_q;
    wire        fi_we = f_v ? f_i : o_v && o_i, fd1 = f_v ? !f_i && !f_n : o_v && !o_i; wire f_unc = !f_v || f_x[2];      // not to be kept
    assign      ci_ok = !f_v && !o_v; reg fd2; reg [63:0] fd_l;
    wire [9:0]  fi_a = {ff_x[1:0], ff_a[11:5], ff_a[4] ^ ff_n};
    reg         meant;                                  // the line of code coming in is one that the program went to (below)
    wire [11:0] f_t = {!f_unc, f_a[22:12]};
    always @(posedge clk) begin fd2 <= fd1 && !rst; if (fd1) fd_l <= ff_d[63:0]; end
    // beside each two instructions, in the bits a block RAM has over, what kind they are: {SPECIAL, JR ra, a jump, a branch}. D
    // has to know that at once, and to find it after the RAM takes as long. (BC1 also with its unit off: an exception anyway)
    function [3:0] kind(input [31:0] w);
        kind = {w[31:26] == 6'd0, w[31:21] == 11'd31 && w[5:1] == 5'd4, w[31:27] == 5'd1, (w[31:26] == 6'd1 && w[19:18] == 2'd0) || w[31:28] == 4'd1 || w[31:28] == 4'd5 || w[31:21] == {6'h11, 5'd8}};
    endfunction
    (* ram_style = "block" *) reg [71:0] ic0 [0:1023]; (* ram_style = "block" *) reg [71:0] ic1 [0:1023]; (* ram_style = "block" *) reg [31:0] bt [0:511]; (* ram_style = "block" *) reg [11:0] it [0:511];
    (* ram_style = "block" *) reg [1:0]  bh [0:2047];
    reg  [71:0] ic0_q, ic1_q; reg [31:0] bq; reg btw; reg [8:0] btw_a; reg [31:0] btw_d; reg [11:0] it_q; reg [1:0] bh_q; reg bw; reg [10:0] bw_a; reg [1:0] bw_d;
    integer k; initial begin for (k = 0; k < 512; k = k + 1) begin it[k] = 0; dt[k] = 0; bt[k] = 0; end for (k = 0; k < 2048; k = k + 1) bh[k] = 1; end
    always @(posedge clk) begin
        if (!stall) begin ic0_q <= ic0[pc[13:4]]; ic1_q <= ic1[pc[13:4]]; bq <= bt[pc[10:2]]; it_q <= it[pc[13:5]]; bh_q <= bh[pc[12:2]]; end
        if (fi_we) begin ic0[fi_a] <= {kind(ff_d[127:96]), kind(ff_d[95:64]), ff_d[127:64]}; ic1[fi_a] <= {kind(ff_d[63:32]), kind(ff_d[31:0]), ff_d[63:0]}; end
        if (fi_we || (ci_i && ci_ok)) it[fi_we ? fi_a[9:1] : ci_a[13:5]] <= fi_we ? {f_t[11] && ff_n && meant, f_t[10:0]} : 12'd0;
        if (btw) bt[btw_a] <= btw_d;
        if (bw) bh[bw_a] <= bw_d;
    end
    // ------------------------------------------------ F1
    reg  v1; reg [31:0] pc1;
    wire kill = rp_r || rd_r || gd || sj;
    // where a branch seen before went: {there, whatever the history says, pc[18:11], target[23:2]}. The upper 8 bits are taken
    // from where it stands: M1 sees whether they are the target's (x_pf), and a jump that goes farther is not kept (m1_far)
    wire e1 = v1 && bq[31] && bq[29:22] == pc1[18:11] && (bq[30] || bh_q[1]); wire [31:0] e1_t = {pc1[31:24], bq[21:0], 2'b00};                          // what is before X
    // (the history comes late from its RAM: it chooses last)
    (* keep *) wire        pc_e = e1 && !ptk && !kill;
    (* keep *) wire        pc_p = ptk && !kill;
    (* keep *) wire [31:0] pc_o = rp_r ? rp_pc : gd ? sv_pc : sj ? sj_pc : rd_r ? rd_pc : pc4;
    (* keep *) wire [31:0] pc_n = pc_p ? ptgt : pc_o;
    always @(posedge clk) if (rst) pc <= PC0; else if (go || kill) pc <= pc_e ? e1_t : pc_n;
    always @(posedge clk)
        if (rst || kill) v1 <= 1'b0;
        else if (!stall) begin v1 <= !hold && !shold && !ptk; pc1 <= pc; end
    // the page: a table of 16, by the address' low bits: {page's upper bits, frame, uncached, I/O}
    integer n, y;
    (* ram_style = "distributed" *) reg [34:0] iu [0:15]; reg [15:0] iu_v;
    always @(posedge clk) begin if (ut_i) iu[ut_va[15:12]] <= {ut_va[31:16], ut_pa, ut_c, ut_o}; if (rst || ut_clr) iu_v <= 16'd0; else if (ut_i) iu_v[ut_va[15:12]] <= 1'b1; end
    wire [34:0] iu_q = iu[pc1[15:12]];
    wire        iun = pc1[31:30] == 2'b10;              // kseg0 and 1
    wire        i_o = iun ? pc1[28:23] != 6'd0 : iu_q[0], i_c = iun ? pc1[29] : iu_q[1];
    wire        i_ok = iun || (iu_v[pc1[15:12]] && iu_q[34:19] == pc1[31:16]);
    wire        i_ade = pc1[1:0] != 2'd0 || (mode[1] && pc1[31]) || (mode[0] && pc1[31] && pc1[31:29] != 3'b110);
    // uncached code: 16 bytes each of two places, for a branch and what follows it, until something is stored or a line
    // comes to the cache, which may take their place
    reg  [31:5] ub_a [0:1]; reg [1:0] ub_v; reg [31:4] ub_w;
    wire        ub_h = ub_v[pc1[4]] && ub_a[pc1[4]] == pc1[31:5];
    always @(posedge clk) begin
        if (rp_r) ub_w <= rp_va[31:4];
        if (fi_we && f_unc && !ff_n) begin ub_a[ub_w[4]] <= ub_w[31:5]; ub_v[ub_w[4]] <= 1'b1; end
        if (rst || s_we || s_io || c_sy || (fi_we && !f_unc)) ub_v <= 2'd0;
    end
    // ------------------------------------------------ D
    reg         vd; reg [31:0] pcd, i; reg [11:0] td; reg [1:0] bd; reg [28:12] ipd; reg dsd, d_ub, d_c, d_o, d_ok, d_ade;
    reg ed; reg [31:0] et;
    wire [31:0] raw = pc1[3] ? (pc1[2] ? ic1_q[31:0] : ic1_q[63:32]) : (pc1[2] ? ic0_q[31:0] : ic0_q[63:32]);
    reg         p_tk, p_ra, p_sp;                       // go where it says: a jump, or a branch that its history takes; a return; SPECIAL
    wire [3:0]  rk = pc1[3] ? (pc1[2] ? ic1_q[67:64] : ic1_q[71:68]) : (pc1[2] ? ic0_q[67:64] : ic0_q[71:68]);
    always @(posedge clk)
        if (rst || kill) vd <= 1'b0;
        else if (!stall) begin
            p_tk <= rk[1] || (rk[0] && bh_q[1]); p_ra <= rk[2]; p_sp <= rk[3];
            vd <= v1; ed <= e1 && !ptk; et <= e1_t; pcd <= pc1; i <= raw; td <= it_q; bd <= bh_q;
            ipd <= iun ? pc1[28:12] : iu_q[18:2]; d_ub <= ub_h && !i_ade; d_ok <= i_ok; d_c <= i_ok && !i_c && !i_o && !i_ade; d_o <= i_o; d_ade <= i_ade;
        end
    wire [5:0]  op = i[31:26], fn = i[5:0];
    wire        ihit = d_ub || (td == {1'b1, ipd[22:12]} && d_c);
    wire        sp = op == 6'd0, ri = op == 6'd1;
    wire        d_j = op[5:1] == 5'd1, d_jr = sp && fn[5:1] == 5'd4;
    wire        d_bc = op == 6'h11 && i[25:21] == 5'd8 && cu[1], d_cb = (ri && i[19:18] == 2'd0) || op[5:2] == 4'd1 || op[5:2] == 4'd5 || d_bc;
    wire        d_lk = op[5:2] == 4'd5 || ((ri || op[4]) && i[17]);
    wire        d_link = op == 6'd3 || (sp && fn == 6'd9) || (ri && i[20]);
    wire        d_ra = d_jr && i[25:21] == 5'd31;
    reg  [31:0] pcd4, pcd8; always @(posedge clk) if (!stall) begin pcd4 <= pc1 + 32'd4; pcd8 <= pc1 + 32'd8; end
    wire [31:0] d_bt = pcd4 + {{14{i[15]}}, i[15:0], 2'b00};
    reg  [31:0] ras0, ras1, ras2, ras3, ras4, ras5, ras6, ras7;
    // the target is chosen by a few bits of the instruction, whether to take it by a few more
    // the rest of the instructions
    wire        c0 = op == 6'h10;
    wire        d_mfc = c0 && i[25:23] == 3'd0 && i[22:21] <= 2'd1, d_mtc = c0 && i[25:23] == 3'd1 && i[22:21] <= 2'd1, d_c0 = c0 && i[25];
    wire        d_lr = op == 6'h22 || op == 6'h26 || op == 6'h1a || op == 6'h1b;     // LWL, LWR, LDL, LDR
    wire        d_sl = op == 6'h2a || op == 6'h2e || op == 6'h2c || op == 6'h2d;       // SWL, SWR, SDL, SDR
    wire        d_ll = op == 6'h30 || op == 6'h34, d_sc = op == 6'h38 || op == 6'h3c, d_ca = op == 6'h2f;
    wire        d_sc2 = d_sc && ext;                  // its store is done, now the answer
    wire        d_mdo = sp && (fn[5:3] == 3'd3 || (fn[5:2] == 4'd4 && fn[0])), d_mfh = sp && fn[5:2] == 4'd4 && !fn[0];
    wire        d_tr = sp && fn[5:3] == 3'd6 && fn[2:0] != 5 && fn[2:0] != 7, d_tri = ri && i[20:19] == 2'b01 && i[18:16] != 5 && i[18:16] != 7;
    wire        d_sy = d_mtc || d_ct || d_ca || d_ll || (d_c0 && (fn == 1 || fn == 2 || fn == 6 || fn == 8 || fn == 6'h18));
    wire        f1 = op == 6'h11, d_fl = op[5:3] == 3'd6 && op[1:0] == 2'd1, d_fs = op[5:3] == 3'd7 && op[1:0] == 2'd1, d_c1 = f1 || d_fl || d_fs, d_c2 = op == 6'h12;
    wire        d_mf1 = f1 && i[25:22] == 4'd0, d_cf = f1 && i[25:21] == 5'd2, d_mt1 = f1 && i[25:22] == 4'd2, d_ct = f1 && i[25:21] == 5'd6, d_mov = f1 && i[25:22] == 4'd8 && fn == 6'd6;
    wire        d_cpu = (c0 && !cu[0] && mode != 2'd0) || (d_c1 && !cu[1]) || (d_c2 && !cu[2]);
    wire        d_no = sp ? fn == 6'h01 || fn == 6'h05 || fn == 6'h0a || fn == 6'h0b || fn == 6'h0e || fn == 6'h15 || fn == 6'h28 || fn == 6'h29 || fn == 6'h35 || fn == 6'h37 || fn == 6'h39 || fn == 6'h3d :
                       ri ? i[19:18] != 2'd0 && !d_tri :
                       op[5:2] == 4'd7 || op == 6'h13 || (op[5:4] == 2'b11 && op[1:0] == 2'd2) || op == 6'h33 || op == 6'h3b || (f1 && i[25:24] == 2'b01 && i[23:21] != 3'd0) || d_c2;
    wire        d_x = d_ade || (ihit && (d_cpu || d_no || (sp && fn[5:1] == 5'd6)));
    assign ptk  = vd && ((p_tk && !ed) || p_ra);
    wire   d_bog = ed && !d_j && !d_cb && !d_jr;        // the target of some other branch: forget it, and again
    assign ptgt = op[1] && !op[2] ? {pcd4[31:28], i[25:0], 2'b00} : p_sp ? ras0 : d_bt;
    reg         ra_l, ra_p; reg [31:0] ra_t;            // a clock later: the call's delay slot is still to come
    always @(posedge clk) begin
        ra_l <= !stall && vd && !kill && ihit && d_link; ra_p <= !stall && vd && !kill && ihit && d_ra; ra_t <= pcd8;
        if (ra_l) begin ras0 <= ra_t; ras1 <= ras0; ras2 <= ras1; ras3 <= ras2; ras4 <= ras3; ras5 <= ras4; ras6 <= ras5; ras7 <= ras6; end
        else if (ra_p) begin ras0 <= ras1; ras1 <= ras2; ras2 <= ras3; ras3 <= ras4; ras4 <= ras5; ras5 <= ras6; ras6 <= ras7; end
    end
    always @(posedge clk) if (rst || rp_r || gd || sj) ext_t <= 1'b0; else if (!stall && vd && !kill && ihit && (d_ld || d_sc) && ext_v) ext_t <= 1'b1;     // for the first one only
    always @(posedge clk) if (rst || kill) dsd <= 1'b0; else if (!stall && vd) dsd <= d_j || d_jr || d_cb;
    // ------------------------------------------------ R
    reg         vr, r_im, r_ds, r_we, r_ld, r_st, r_sh, r_imm, r_ua, r_ub; reg [31:0] pcr; reg [4:0] r_rs, r_rt, r_rd;
    reg  [63:0] r_iv; reg [15:0] r_i16; reg [31:0] r_pt; reg r_ptk, r_cb, r_jr, r_lk; reg [2:0] r_cc;
    reg  [2:0]  r_op; reg r_32, r_sub, r_uns; reg [1:0] r_shk; reg [5:0] r_sa; reg r_sv; reg [2:0] r_ms;
    localparam ADD = 0, AND_ = 1, OR_ = 2, XOR_ = 3, NOR_ = 4, SLT = 5, PASS = 6;
    wire d_shi = sp && ((fn[5:3] == 0 && fn[1:0] != 1) || (fn[5:4] == 1 && fn[2] && fn[1:0] != 1 && !fn[3]) || (fn[5:3] == 7 && fn[1:0] != 1));
    wire d_alu = sp && (fn[5:3] == 4 || fn[5:1] == 5'h15 || fn[5:2] == 4'hb);
    wire d_ai = op[5:3] == 3'd1 || op[5:1] == 5'h0c;
    wire d_ld = op[5:3] == 3'd4 || op == 6'h37 || d_fl || op[5:1] == 5'h0d || d_ll, d_st = (op[5:3] == 3'd5 && op[2:0] != 7) || op == 6'h3f || d_fs || (d_sc && !ext);
    reg  r_sy, r_x, r_iw, r_iu, r_io, r_wt, r_hl, r_hi, r_mf, r_mfd, r_sc, r_md, r_ov, r_tr, r_te, r_tn, r_ext, r_mem; reg [4:0] r_syo, r_c0, r_xc; reg [1:0] r_ce; reg [2:0] r_mk;
    always @(posedge clk)
        if (rst || kx) begin vr <= 1'b0; r_wt <= 1'b0; end
        else if (!stall) begin
            vr <= vd && !kill; pcr <= pcd; r_im <= !ihit; r_ds <= dsd;
            r_we <= ihit && (((d_shi || d_alu || (sp && fn == 6'd9)) && i[15:11] != 0) || ((d_ai || (d_ld && !d_fl) || d_sc2 || d_mfc || d_mf1 || d_cf) && i[20:16] != 0) || (d_mfh && i[15:11] != 0) || op == 6'd3 || (ri && i[20]));
            r_rd <= d_fl || (f1 && !d_mf1 && !d_cf) ? f_rd : (op == 6'd3 || ri) ? 5'd31 : sp ? i[15:11] : i[20:16];
            r_ld <= ihit && d_ld; r_st <= ihit && d_st;
            r_mem <= ihit && (d_ld || d_st); r_sc <= ihit && d_sc && !ext; r_ext <= ihit && (d_ld || d_sc) && ext; r_mk <= {d_lr || d_sl, op[1:0] == 2 && op != 6'h1a ? 1'b0 : 1'b1, op == 6'h26 || op == 6'h1b || op == 6'h2e || op == 6'h2d};
            r_sy <= ihit && d_sy; r_syo <= {d_ll, d_ca, d_mtc, d_ct, i[21]}; r_c0 <= d_ca ? i[20:16] : d_c0 || d_mdo ? fn[4:0] : i[15:11];
            r_wt <= vd && !kill && ihit && (d_mfh || d_mfc || d_sc2 || d_cf); r_cf <= d_cf; r_fm <= d_mf1 || d_mov; r_fs <= d_fs; r_bc <= d_bc; r_hl <= d_mfh; r_hi <= !fn[1]; r_mf <= d_mfc; r_mfd <= i[21];
            r_md <= ihit && d_mdo; r_ov <= ihit && ((sp && fn[5:4] == 2 && fn[2] == fn[3] && !fn[0]) || op == 6'h08 || op == 6'h18);
            r_tr <= ihit && (d_tr || d_tri); r_te <= sp ? fn[2] : i[18]; r_tn <= sp ? fn[1] : i[17];
            r_x <= d_x; r_xc <= d_ade ? 5'd4 : d_cpu ? 5'd11 : d_no ? 5'd10 : fn[0] ? 5'd9 : 5'd8; r_ce <= ihit && d_cpu && !d_ade ? op[1:0] : 2'd0; r_iw <= !d_ok; r_iu <= !d_c && !d_o; r_io <= d_o; r_sh <= d_shi || d_mf1 || d_mov; r_rs <= i[25:21]; r_rt <= i[20:16];
            r_ua <= d_ua; r_ub <= d_ub_;
            r_imm <= d_ai || d_link || d_mfh || d_mfc || d_sc2 || d_tri || d_cf; r_i16 <= i[15:0];
            r_iv <= op[5:2] == 4'd0 && !(ri && i[19]) ? {{32{pcd8[31]}}, pcd8} : op[2:0] == 7 && op[3] ? {{32{i[15]}}, i[15:0], 16'd0} : op[3] && op[2] ? {48'd0, i[15:0]} : {{48{i[15]}}, i[15:0]};
            r_pt <= ed && !d_ra ? et : ptgt; r_ptk <= ed || ptk; r_j <= ihit && d_j; r_ra <= d_ra; r_bog <= ihit && d_bog; r_ack <= ei && lk_rdy; r_cb <= ihit && d_cb; r_jr <= ihit && d_jr; r_lk <= d_lk; r_cc <= {ri, ri ? i[16] : op[1], f1 ? i[16] : op[0]};
            r_op <= d_link || op == 6'h0f || d_mfh || d_mfc || d_sc2 || d_lr || d_mtc || f1 ? PASS : d_tr || d_tri ? SLT : (sp ? fn[5:1] == 5'h15 : op[5:1] == 5'h05) ? SLT : (sp ? fn[2:0] == 4 : op == 6'h0c) ? AND_ : (sp ? fn[2:0] == 5 : op == 6'h0d) ? OR_ :
                    (sp ? fn[2:0] == 6 : op == 6'h0e) ? XOR_ : (sp && fn[2:0] == 7) ? NOR_ : ADD;
            if (sp && fn[5:2] == 4'hb) r_op <= ADD;
            r_32 <= sp ? fn[5:2] == 4'h8 : op[5:1] == 5'h04; r_sub <= sp && fn[1]; r_uns <= sp ? fn[0] : ri ? i[16] : op[0];
            r_shk <= f1 ? 2'd2 : fn[1:0]; r_sv <= fn[2] && !fn[5] && !f1; r_sa <= f1 ? 6'd0 : {fn[5] && fn[2], i[10:6]};
            r_ms <= {f1 ? i[21] || i[25] : fn[5] | fn[4], op[2], 1'b0};
            r_mz <= d_sc || d_ll ? 2'd3 : d_fl || d_fs ? 2'd2 : op[1:0]; r_mu <= op[2] && !d_ll; r_mq <= op[5:4] == 2'b11 && op[2] && (op[1] == op[0] || !op[1]);
        end else if (r_wt && (r_mf ? mf_ok : r_cf ? f_idle && !syb : !mdb)) begin                          // HI, LO, a system register or SC's answer has come
            r_wt <= 1'b0; r_iv <= r_mf ? mf_q : r_cf ? (r_c0 == 5'd31 ? {32'd0, f_csr} : r_c0 == 5'd0 ? 64'ha00 : 64'd0) : r_hl ? (r_hi ? hi : lo) : {63'd0, llbit};
        end
    assign mf_v = vr && r_wt && r_mf && !syb, mf_d = r_mfd, mf_rd = r_c0;
    reg  r_cf, r_fm, r_fs, r_bc, x_fm, x_fs, x_bc, m1_bc, w_ct; wire f_wait, f_idle, f_trap, f_cc, f_pbx; wire [4:0] f_rd; wire [31:0] f_csr; wire [63:0] f_b;
    reg  x_mdv, x_syv, mdb, syb;                        // one of md's, of sys's, in X; there or further on
    reg r_j, x_j, m1_j, r_ra, x_ra, m1_ra, r_bog, x_bog, m1_bog, m2_bog, r_ack, x_ack, m1_ack, m2_ack, x_pb, m1_pb, x_pf, x_far, m1_far;
    reg [1:0] r_mz; reg r_mu, r_mq;                     // memory: size, unsigned, 64 bits
    (* ram_style = "distributed" *) reg [63:0] ra [0:31]; (* ram_style = "distributed" *) reg [63:0] rb [0:31];
    initial for (k = 0; k < 32; k = k + 1) begin ra[k] = 0; rb[k] = 0; end
    reg         w_wp, c_syp, c_vp, w_miss; wire w_we = w_wp && !w_miss; reg [4:0] w_rd; reg [63:0] w_d;
    always @(posedge clk) if (w_we) begin ra[w_rd] <= w_d; rb[w_rd] <= w_d; end
    wire [63:0] ga = w_we && w_rd == r_rs ? w_d : ra[r_rs], gb = w_we && w_rd == r_rt ? w_d : rb[r_rt];
    // ------------------------------------------------ X
    reg         vx, x_im, x_ds, x_we, x_ld, x_st, x_sh; reg [31:0] pcx; reg [4:0] x_rd;
    // (a start value: without, yosys has the register before the RAM and not behind it, and reads in X)
    reg  [63:0] x_a = 64'd0, x_b = 64'd0; reg [1:0] x_fa, x_fb; reg [15:0] x_i16; reg [31:0] x_pt; reg x_ptk, x_cb, x_jr, x_lk; reg [2:0] x_cc;
    reg  [2:0]  x_op; reg x_32, x_sub, x_uns; reg [1:0] x_shk; reg [5:0] x_sa; reg x_sv, x_s64; reg [1:0] x_mz; reg x_mu, x_mq;
    reg         x_x, x_iw, x_iu, x_io, x_sc, x_ov, x_tr, x_te, x_tn, x_ext, x_mem; reg [4:0] x_syo, x_c0, x_xc; reg [1:0] x_ce; reg [2:0] x_mk;
    reg         vm1, m1_im, m1_ds, m1_we, m1_ld, m1_st, m1_sh; reg [31:0] pcm1; reg [4:0] m1_rd; reg [63:0] m1_r;
    reg         vm2, m2_im, m2_ds, m2_we, m2_ld, m2_st; reg [31:0] pcm2; reg [4:0] m2_rd; reg [63:0] m2_r;
    wire ax = r_ua && x_we && x_rd == r_rs, am1 = r_ua && m1_we && m1_rd == r_rs, am2 = r_ua && m2_we && m2_rd == r_rs;
    wire bx = r_ub && x_we && x_rd == r_rt, bm1 = r_ub && m1_we && m1_rd == r_rt, bm2 = r_ub && m2_we && m2_rd == r_rt;
    // how long R waits for a load or a shift ahead of it is found in D: 2 clocks for a load right before, 1 for a shift there or a load before that
    reg  [1:0] r_hz; wire d_ua = i[25:21] != 0 && !f1, d_ub_ = i[20:16] != 0 && (sp || d_st || d_cb || d_lr || d_mtc || d_mt1 || d_ct) && !d_fs && !d_bc;
    // (whether the second register is read, sooner than d_ub_ knows it: now and then it is not, and the wait for nothing)
    wire d_ubw = op[5:3] != 3'd1 && !(op[5:3] == 3'd4 && op[1:0] != 2'd2) && !(op[5:4] == 2'b11 && op[1:0] == 2'd1) && !(f1 && i[25]);
    wire d_mr = r_we && ((!f1 && i[25:21] == r_rd) || (d_ubw && i[20:16] == r_rd)), d_mx = x_we && ((!f1 && i[25:21] == x_rd) || (d_ubw && i[20:16] == x_rd));     // (nothing writes register 0)
    always @(posedge clk) if (rst || kx) r_hz <= 2'd0; else if (stall) r_hz <= r_hz >> 1; else r_hz <= {d_mr && r_ld, (d_mr && (r_ld || r_sh)) || (d_mx && x_ld)};
    assign stall = (vr && (r_hz[0] || r_wt || f_wait || (r_md && mdb))) || syb;
    // the branch in M2 goes elsewhere, and what follows it still waits here, for HI or a system register
    assign kx = kill && !(rd_r && !rd_an && vr && r_ds && !vx && !vm1 && !rp_r && !gd && !sj);
    wire rgo = vr && !stall && !kx && !rst && !r_x;     // on to X, and nothing wrong with it: D has no time to look at that for each of what follows
    always @(posedge clk) begin
        vx <= vr && !stall && !kx && !rst; x_we <= rgo && r_we;
        pcx <= pcr; x_im <= r_im; x_ds <= r_ds; x_ld <= r_ld; x_st <= r_st && !(r_sc && !llbit); x_sh <= r_sh; x_rd <= r_rd;
        x_a <= ga; x_b <= r_imm ? r_iv : gb;
        x_fa <= ax ? 2'd1 : am1 ? 2'd2 : am2 ? 2'd3 : 2'd0; x_fb <= r_imm ? 2'd0 : bx ? 2'd1 : bm1 ? 2'd2 : bm2 ? 2'd3 : 2'd0;
        x_i16 <= r_i16; x_pt <= r_pt; x_ptk <= r_ptk; x_cb <= r_cb; x_jr <= r_jr; x_lk <= r_lk; x_cc <= r_cc;
        x_op <= r_op; x_32 <= r_32; x_sub <= r_sub; x_uns <= r_uns; x_shk <= r_shk; x_sa <= r_sa; x_sv <= r_sv; x_s64 <= r_ms[2];
        x_j <= r_j; x_ra <= r_ra; x_bog <= r_bog; x_ack <= r_ack; x_pb <= r_ptk && r_pt[23:2] != r_bt[23:2];
        x_pf <= r_ptk && r_pt[31:24] != r_bt[31:24]; x_far <= r_bt[31:24] != pcr[31:24];
        x_mz <= r_mz; x_mu <= r_mu; x_mq <= r_mq;
        x_mdv <= rgo && r_md; x_syv <= rgo && r_sy;
        mdb <= !rst && ((rgo && r_md) || x_mdv || m1_mdv || m2_mdv || md_ok || md_busy); syb <= !rst && ((rgo && r_sy) || x_syv || m1_syv || m2_syv || c_sy || sy_busy);
        x_x <= r_x || f_pbx; x_fm <= r_fm; x_fs <= r_fs; x_bc <= r_bc; m1_bc <= x_bc; x_iw <= r_iw; x_iu <= r_iu; x_io <= r_io; x_sc <= r_sc; x_ov <= r_ov; x_tr <= r_tr; x_te <= r_te; x_tn <= r_tn; x_ext <= r_ext; x_mem <= r_mem && !(r_sc && !llbit); x_mk <= r_mk;
        x_syo <= r_syo; x_c0 <= r_c0; x_xc <= f_pbx && !r_x ? 5'd15 : r_xc; x_ce <= r_ce;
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
    wire [63:0] sv = x_s64 || x_shk == 2'd3 ? fb : {fb[31:0], fb[31:0]};      // SRA brings in bits 32 and up, whatever they are, as the N64 does
    wire [5:0]  turn0 = x_shk == 2'd0 ? -amt0 : amt0;       // by 32 here already: of 32 bits both halves are the same
    // ------------------------------------------------ M1
    reg  [63:0] m1_a, m1_b, m1_v; reg [5:0] m1_amt; reg [4:0] m1_turn; reg m1_sg; reg [1:0] m1_shk; reg m1_s64; reg [31:0] m1_ma, m1_pt; reg m1_ptk, m1_cb, m1_jr, m1_lk; reg [2:0] m1_cc;
    reg  [1:0]  m1_mz; reg m1_mu, m1_mq;
    reg         m1_x, m1_iw, m1_iu, m1_io, m1_sc, m1_ov, m1_tr, m1_te, m1_tn, m1_ext, m1_mem, m1_sub, m1_32, m1_neg, m1_mdv, m1_syv, m2_mdv, m2_syv; reg [4:0] m1_syo, m1_c0, m1_xc; reg [1:0] m1_ce; reg [2:0] m1_mk;
    wire        k1 = rp_r || (rd_r && (vm1 || rd_an));   // X's: behind the delay slot
    always @(posedge clk) begin
        vm1 <= vx && !k1 && !rst; m1_we <= vx && !k1 && !rst && x_we;
        pcm1 <= pcx; m1_im <= x_im; m1_ds <= x_ds; m1_ld <= x_ld; m1_st <= x_st; m1_sh <= x_sh; m1_rd <= x_rd;
        m1_r <= alu; m1_a <= fa; m1_b <= x_fs ? f_b : fb; m1_v <= x_fm ? f_b : turn0[5] && x_s64 ? {sv[31:0], sv[63:32]} : sv; m1_amt <= amt0; m1_turn <= turn0[4:0]; m1_sg <= x_shk == 2'd3 && (x_s64 ? sv[63] : sv[31]); m1_shk <= x_shk; m1_s64 <= x_s64;
        m1_ma <= fa[31:0] + {{16{x_i16[15]}}, x_i16};
        m1_pt <= x_pt; m1_ptk <= x_ptk; m1_cb <= x_cb; m1_jr <= x_jr; m1_lk <= x_lk; m1_cc <= x_cc; m1_mz <= x_mz; m1_mu <= x_mu; m1_mq <= x_mq;
        m1_x <= x_x; m1_iw <= x_iw; m1_iu <= x_iu; m1_io <= x_io; m1_sc <= x_sc; m1_ov <= x_ov; m1_tr <= x_tr; m1_te <= x_te; m1_tn <= x_tn; m1_ext <= x_ext; m1_mem <= x_mem; m1_mk <= x_mk;
        m1_sub <= x_sub; m1_32 <= x_32; m1_neg <= x_i16[15]; m1_syo <= x_syo; m1_c0 <= x_c0; m1_xc <= x_xc; m1_ce <= x_ce;
        m1_mdv <= !k1 && !rst && x_mdv; m1_syv <= !k1 && !rst && x_syv;
        m1_j <= x_j; m1_ra <= x_ra; m1_bog <= x_bog; m1_ack <= x_ack; m1_pb <= x_pb || x_pf; m1_far <= x_far && !x_jr;
        if (rst) vm1 <= 1'b0;
    end
    // branch: 000 beq 001 bne 010 blez 011 bgtz 1x0 bltz 1x1 bgez ({ri, ri ? rt[0] : op[1], op[0]})
    wire        eq = m1_a == m1_b, neg = m1_a[63], zr = m1_a == 64'd0;
    wire        tk = m1_bc ? f_cc == m1_cc[0] : m1_cc[2] ? neg ^ m1_cc[1] : m1_cc[1] ? (neg || zr) ^ m1_cc[0] : eq ^ m1_cc[0];
    wire        jd = m1_a[31:0] != m1_pt;
    wire [31:0] m1_p8 = pcm1 + 32'd8;
    wire        live1 = vm1 && !rp_r && !(rd_r && rd_an);
    always @(posedge clk) begin
        rd_r <= !rst && live1 && ((m1_cb && (tk != m1_ptk || (m1_lk && !tk) || m1_pb)) || (m1_j && (m1_pb || !m1_ptk)) || (m1_jr && (!m1_ptk || jd)));
        rd_an <= m1_cb && m1_lk && !tk;
        rd_t <= !m1_jr && (tk || m1_j); rd_a <= m1_bt; rd_b <= m1_jr ? m1_a[31:0] : m1_p8;
        btw <= (live1 && ((m1_cb && tk) || m1_j || (m1_jr && !m1_ra))) || (live1 && m1_bog); btw_a <= pcm1[10:2];
        btw_d <= {!m1_bog && !m1_far, !m1_cb, pcm1[18:11], m1_jr ? m1_a[23:2] : m1_bt[23:2]};
        bw <= live1 && m1_cb; bw_a <= pcm1[12:2]; bw_d <= tk ? (m1_bh[1] ? 2'd3 : m1_bh + 2'd1) : (m1_bh[1] ? m1_bh - 2'd1 : 2'd0);
    end
    assign md_go = m1_mdv && !kd, md_op = m1_c0[3:0], md_a = m1_a, md_b = m1_b;
    // what an instruction finds wrong here
    wire        as = m1_32 ? m1_a[31] : m1_a[63], bs = (m1_32 ? m1_b[31] : m1_b[63]) ^ m1_sub;
    wire        ovf = m1_ov && as == bs && as != m1_r[63];
    wire        trp = m1_tr && (m1_te ? eq ^ m1_tn : m1_r[0] ^ !m1_tn);
    wire [1:0]  sz = m1_mq ? 2'd3 : m1_mz[1] ? 2'd2 : m1_mz;                                                       // 1, 2, 4, 8 bytes
    wire        ade = m1_mem && ((!m1_mk[2] && ((sz != 0 && m1_ma[0]) || (sz[1] && m1_ma[1]) || (sz == 3 && m1_ma[2]))) ||
                      (mode[1] && m1_ma[31]) || (mode[0] && m1_ma[31] && m1_ma[31:29] != 3'b110) ||
                      (!b64 && (m1_a[63:32] != {32{m1_a[31]}} || (m1_a[31] == m1_neg && m1_ma[31] != m1_neg))));
    reg [31:0] r_bt, x_bt, m1_bt; reg [1:0] r_bh, x_bh, m1_bh;
    always @(posedge clk) begin if (!stall) begin r_bt <= d_j ? {pcd4[31:28], i[25:0], 2'b00} : d_bt; r_bh <= bd; end x_bt <= r_bt; x_bh <= r_bh; m1_bt <= x_bt; m1_bh <= x_bh; end
    wire        left = m1_shk == 2'd0;
    wire [127:0] t0 = {m1_v, m1_v} >> m1_turn;
    // the mask: which bits came round
    wire [63:0] mk = left ? ~64'd0 << m1_amt : (m1_s64 || m1_shk == 2'd3 ? ~64'd0 : 64'h00000000ffffffff) >> m1_amt;
    wire [63:0] s1 = (t0[63:0] & mk) | ({64{m1_sg}} & ~mk);
    wire [63:0] shr = m1_s64 ? s1 : {{32{s1[31]}}, s1[31:0]};
    // ------------------------------------------------ data cache, 8 KiB
    (* ram_style = "block" *) reg [11:0] dt [0:511];
    reg  [11:0] dt_q; wire [63:0] dc_q;
    reg         w_st; reg [31:0] w_ma; reg [63:0] w_sd; reg [7:0] w_be;
    wire        fd_we = fd1 || fd2, dwe = fd_we || w_st;
    wire [9:0]  dwa = fd2 ? {fd_h2, 1'b1} : fd1 ? {ff_x[0], ff_a[11:4], 1'b0} : w_ma[12:3]; wire [63:0] dwd = fd2 ? fd_l : fd1 ? ff_d[127:64] : w_sd;
    reg  [8:0]  fd_h2; always @(posedge clk) if (fd1) fd_h2 <= {ff_x[0], ff_a[11:4]}; wire [7:0] dwb = fd_we ? 8'hff : w_be;
    genvar g; generate for (g = 0; g < 8; g = g + 1) begin : dc
        (* ram_style = "block" *) reg [7:0] m [0:1023]; reg [7:0] q;
        always @(posedge clk) begin q <= m[m1_ma[12:3]]; if (dwe && dwb[g]) m[dwa] <= dwd[8*g +: 8]; end
        assign dc_q[8*g +: 8] = q;
    end endgenerate
    always @(posedge clk) begin dt_q <= dt[m1_ma[12:4]]; if (fd1 || (ci_d && ci_ok)) dt[fd1 ? {ff_x[0], ff_a[11:4]} : ci_a[12:4]] <= fd1 ? f_t : 12'd0; end
    // its pages, as the code's, and whether they may be written
    (* ram_style = "distributed" *) reg [35:0] du [0:15]; reg [15:0] du_v;
    always @(posedge clk) begin if (ut_d) du[ut_va[15:12]] <= {ut_va[31:16], ut_pa, ut_c, ut_o, ut_w}; if (rst || ut_clr) du_v <= 16'd0; else if (ut_d) du_v[ut_va[15:12]] <= 1'b1; end
    wire [35:0] du_q = du[m1_ma[15:12]];
    wire        dun = m1_ma[31:30] == 2'b10, d1_ok = dun || (du_v[m1_ma[15:12]] && du_q[35:20] == m1_ma[31:16]);
    wire        d1_o = dun ? m1_ma[28:23] != 6'd0 : du_q[1], d1_c = dun ? m1_ma[29] : du_q[2];
    // ------------------------------------------------ M2
    reg  [31:0] m2_ma; reg [28:12] m2_pp; reg [63:0] m2_b; reg m2_cf;
    reg         m2_x, m2_iw, m2_iu, m2_io, m2_sc, m2_ext, m2_mem, m2_ok, m2_w, m2_c, m2_o, m2_u; reg [4:0] m2_syo, m2_c0, m2_xc; reg [1:0] m2_ce;
    reg  [2:0]  m2_k [0:7]; reg [2:0] m2_ks; reg [7:0] m2_old, m2_sgn, m2_be; reg m2_uns, m2_so, m2_dw;
    // floating point: what is wrong with an operation, or with what CTC1 writes
    wire        ct1 = m1_syv && m1_syo[1] && m1_c0 == 5'd31, fx = f_trap || (ct1 && (m1_b[17] || (m1_b[16:12] & m1_b[11:7]) != 5'd0));
    wire        kd = rp_r || (rd_r && rd_an);
    always @(posedge clk) begin
        vm2 <= vm1 && !kd && !rst; m2_we <= vm1 && !kd && !rst && m1_we;
        pcm2 <= pcm1; m2_im <= m1_im; m2_ds <= m1_ds; m2_ld <= m1_ld; m2_st <= m1_st; m2_rd <= m1_rd;
        m2_r <= m1_sh ? shr : m1_r; m2_b <= m1_b; m2_ma <= m1_ma;
        for (n = 0; n < 8; n = n + 1) m2_k[n] <= base - n[2:0];
        m2_ks <= sb; m2_old <= m1_ld ? old1 : 8'hff; m2_sgn <= sgn1; m2_uns <= m1_mu && !m1_mk[2]; m2_so <= m1_mk[2] && m1_mk == 3'b101 && m1_ma[1:0] != 2'd3; m2_be <= be1;
        m2_x <= m1_x || ovf || trp || ade || fx || (irq && !ext_v); m2_xc <= irq && !ext_v ? 5'd0 : m1_x ? m1_xc : ovf ? 5'd12 : trp ? 5'd13 : fx ? 5'd15 : m1_st ? 5'd5 : 5'd4; m2_ce <= irq && !ext_v ? 2'd0 : m1_ce;
        m2_iw <= m1_iw; m2_iu <= m1_iu; m2_io <= m1_io; m2_sc <= m1_sc; m2_ext <= m1_ext; m2_mem <= m1_mem; m2_ok <= d1_ok; m2_w <= !(d1_ok && (dun || du_q[0])); m2_c <= d1_ok && !d1_o && !d1_c; m2_o <= d1_o; m2_u <= d1_c;
        m2_syo <= m1_syo; m2_c0 <= m1_c0; m2_dw <= dbl; m2_mdv <= !kd && !rst && m1_mdv; m2_syv <= !kd && !rst && m1_syv;
        m2_pp <= dun ? m1_ma[28:12] : du_q[19:3]; m2_bog <= m1_bog; m2_ack <= m1_ack; full <= st_full;
        m2_cf <= m1_ld && ((vm2 && m2_st && m2_ma[12:3] == m1_ma[12:3]) || (w_st && w_ma[12:3] == m1_ma[12:3]));
    end
    // which byte of the eight goes where: a register's byte k is the memory's base - k; what a load leaves or fills with the sign
    wire        lft = m1_mk[2] && !m1_mk[0], rgt = m1_mk[2] && m1_mk[0], dbl = m1_mk[2] ? m1_mk[1] : sz == 2'd3;
    wire [2:0]  base = lft ? m1_ma[2:0] + (dbl ? 3'd7 : 3'd3) : rgt ? m1_ma[2:0] : m1_ma[2:0] | {dbl, sz[1], sz != 2'd0};
    wire [2:0]  sb = m1_mk[2] ? {m1_ma[2], lft ? m1_ma[1:0] : 2'd0} : m1_ma[2:0];                               // the byte with the sign
    reg  [7:0]  old1, sgn1, be1;
    always @* for (y = 0; y < 8; y = y + 1) begin
        old1[y] = lft ? y[2:0] < {dbl && m1_ma[2], m1_ma[1:0]} : rgt && y[2:0] > {dbl && m1_ma[2], m1_ma[1:0]} && (dbl || y < 4);
        sgn1[y] = !dbl && (m1_mk[2] || sz[1] ? y > 3 : y > sz);
        be1[y]  = lft ? y[2:0] >= m1_ma[2:0] && (dbl || y[2] == m1_ma[2]) : rgt ? y[2:0] <= m1_ma[2:0] && (dbl || y[2] == m1_ma[2]) :
                  dbl || (y[2] == m1_ma[2] && (sz[1] || (y[1] == m1_ma[1] && (sz[0] || y[0] == m1_ma[0]))));   // by the memory's byte
    end
    wire        dhit = (dt_q == {1'b1, m2_pp[22:12]} && m2_c) || m2_ext;
    reg         full;
    wire        st_no = full || m2_w;                   // no room, or not a page that may be written
    // whether a load has its line is known last: in W it is a word of its own, w_miss, and only what starts it again takes it at once
    wire        ag_ = m2_im || m2_x || (m2_ld && m2_cf && !m2_ext) || (m2_st && st_no) || m2_bog || m2_sc, again = ag_ || (m2_ld && !dhit);
    assign      c_v = c_vp && !w_miss, c_sy = c_syp && !w_miss;
    wire        sgn = !m2_uns && (m2_so ? m2_r[31] : dc_q[{~m2_ks, 3'd7}]);
    wire [63:0] sd, wd;                                 // what a store stores; what goes to the register: a load's bytes are m2_r's where it leaves them
    generate for (g = 0; g < 8; g = g + 1) begin : al
        assign wd[8*g +: 8] = m2_old[g] ? m2_r[8*g +: 8] : m2_sgn[g] ? {8{sgn}} : dc_q[{~m2_k[g], 3'd0} +: 8];
        assign sd[8*(7-g) +: 8] = m2_b[{m2_k[g], 3'd0} +: 8];                                                 // the memory's byte g: base - g again
    end endgenerate
    wire [7:0]  be = {m2_be[0], m2_be[1], m2_be[2], m2_be[3], m2_be[4], m2_be[5], m2_be[6], m2_be[7]};
    // ------------------------------------------------ W
    wire live2 = vm2 && !rp_r;
    assign sy_a = w_ma, sy_d = w_d;
    wire st_ok = live2 && m2_st && !m2_im && !m2_x && !st_no && !m2_bog;
    always @(posedge clk) begin
        w_wp <= !rst && live2 && m2_we && !ag_; w_miss <= m2_ld && !dhit; w_rd <= m2_rd; w_d <= wd;
        w_st <= !rst && st_ok && dhit; w_ma <= m2_ma; w_sd <= sd; w_be <= be;
        s_we <= !rst && st_ok && !m2_o; s_io <= !rst && st_ok && m2_o; s_addr <= {3'd0, m2_pp, m2_ma[11:3], 3'd0}; s_d <= sd; s_be <= be;
        rp_r <= !rst && live2 && again; rp_i <= m2_im;
        rp_miss <= !m2_x && (m2_im ? !m2_ack && !m2_iw && !m2_io : m2_ld && !dhit && !m2_bog && m2_ok && !m2_o); rp_u <= m2_im ? m2_iu : m2_u;
        rp_x <= !rst && live2 && m2_x; rp_xc <= m2_xc; rp_ce <= m2_ce; rp_ds <= m2_ds; rp_dw <= m2_dw; rp_st <= m2_st && !m2_im;
        rp_w <= !rst && live2 && !m2_x && (m2_im ? m2_iw : !m2_bog && ((m2_ld && !m2_ok && !m2_ext) || (m2_st && m2_w)));
        rp_o <= !rst && live2 && !m2_x && (m2_im ? !m2_iw && m2_io : !m2_bog && m2_ld && m2_ok && m2_o && !m2_ext);
        rp_pc <= m2_ds ? pcm2 - 32'd4 : pcm2; rp_va <= m2_im || (m2_x && m2_xim) ? pcm2 : m2_ma; rp_pa <= m2_im ? {m2_ip, pcm2[11:0]} : {m2_pp, m2_ma[11:0]};
        rp_ix <= m2_im ? pcm2[13:12] : {1'b0, m2_ma[12]};
        c_syp <= !rst && live2 && !ag_ && m2_syv; sy_op <= m2_syo; sy_rd <= m2_c0; md_ok <= !rst && live2 && !ag_ && m2_mdv;
        c_vp <= !rst && live2 && !ag_; c_we <= m2_we; c_pc <= pcm2; c_rd <= m2_rd; c_d <= wd;
        // what was fetched past the caches, or stored by SC, is there for the instruction when it comes again
        if (rst || (live2 && !ag_ && m2_ext)) ext_v <= 1'b0;
        else if ((fd1 && f_unc) || (st_ok && m2_sc) || (live2 && m2_sc && !m2_st && !m2_im && !m2_x && !m2_bog)) ext_v <= 1'b1;
    end
    reg m2_xim; always @(posedge clk) m2_xim <= m1_x && m1_xc == 5'd4;             // the address of the code itself is wrong
    reg [28:12] r_ip, x_ip, m1_ip, m2_ip; always @(posedge clk) begin if (!stall) r_ip <= ipd; x_ip <= r_ip; m1_ip <= x_ip; m2_ip <= m1_ip; end
    reg [1:0] rp_ix;                                    // the cache's own index: the address before its page is turned
    always @(posedge clk) w_ct <= m2_syv && m2_syo[1] && m2_c0 == 5'd31;
    fp f (.clk(clk), .rst(rst), .stall(stall), .dgo(vd && !kill && ihit && d_c1), .r_x(r_x), .i(i), .fr(fr), .vr(vr), .kx(kx), .sybusy(syb), .f_wait(f_wait), .d_rd(f_rd), .pb_x(f_pbx), .idle(f_idle), .csr(f_csr),
        .k1(k1), .kd(kd), .c_v(c_v), .comf(live2 && !m2_im && !m2_x && !m2_bog && !m2_sc), .trapped(live2 && m2_x && m2_xc == 5'd15), .r_rd(r_rd), .x_rd(x_rd), .m1_rd(m1_rd), .m2_rd(m2_rd), .w_rd(w_rd), .w_d(w_d),
        .x_b(f_b), .trap(f_trap), .cc(f_cc), .rp_r(rp_r), .vm1l(live1), .ct_we(w_ct && (c_sy || (rp_r && rp_x && rp_xc == 5'd15))));
    // ------------------------------------------------ misses
    // A load's: what follows starts again at once, and gets to M1 just as l2's answer is in. Code's: l2 is asked from D
    // (ei), and again from M2 if it could not listen then. hold stops the fetch when the line will take longer.
    // A line asked for from D may be a wrong guess's, and what is there may still be on its way from the cartridge: the N64 never
    // fetches such a line, so no program throws it out of the cache. It is kept only if it is the line of the last instruction
    // that got to M2 without its code, until two others have been through (a slot's branch is run again before it). That one is
    // fetched again and again until its line is kept: were it to be in M2 when the line comes, a wait in R could go on for ever.
    reg  [1:0]  need; reg [22:5] need_a; wire came = live2 && m2_im && !m2_x;
    always @(posedge clk) begin
        if (rst) need <= 2'd0; else if (came) need <= 2'b11; else if (c_vp) need <= need << 1;
        if (came) need_a <= {m2_ip, pcm2[11:5]};
        if (f_v && !f_n) meant <= (came && m2_ack) || (need[1] && need_a == f_a[22:5]);
    end
    reg         pend, busy, w_u; reg p_i; reg [2:0] p_x; reg [22:4] p_a;
    wire        rl = rp_r && rp_miss;
    wire        ei = vd && !ihit && d_c && !shold && !stall && !kill && !busy && !pend && !hold;
    assign      lk_v = rl || pend || ei;
    assign      lk_i = pend ? p_i : rl ? rp_i : 1'b1;
    assign      lk_x = pend ? p_x : rl ? {rp_u, rp_ix} : {1'b0, pcd[13:12]};
    assign      lk_n = pend ? p_a[12:5] : rp_pa[12:5];                          // a load's, sooner
    assign      lk_a = pend ? p_a : rl ? rp_pa[22:4] : {ipd[22:12], pcd[11:4]};
    always @(posedge clk)
        if (rst) begin hold <= 1'b0; pend <= 1'b0; busy <= 1'b0; w_u <= 1'b0; end
        else begin
            busy <= !kill && (busy || (ei && lk_rdy));
            if (rl && !pend) begin p_i <= rp_i; p_x <= {rp_u, rp_ix}; p_a <= rp_pa[22:4]; end
            pend <= (rl || pend) && !lk_rdy;
            if (gd || (gone && busy && !kill) || (rl && (rp_i || rp_u || !lk_rdy))) hold <= 1'b1;
            else if (f_v && (f_n || !f_i) && !pend && !rl && (!w_u || f_x[2])) begin hold <= 1'b0; w_u <= 1'b0; end
            if (rl && rp_u) w_u <= 1'b1;               // only the uncached one's own answer will do: a line of code may still be on its way
        end
endmodule
`default_nettype wire

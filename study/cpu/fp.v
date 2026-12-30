// SPDX-License-Identifier: GPL-3.0-or-later
// Floating point beside the pipeline of core.v: its registers, and a unit that takes an operation each clock.
//   E1 = X operands | E2 = M1 what is wrong with them, align, multiply | E3 = M2 add | E4 = W normalise | E5 round | U write
// An operation is counted, or not, at W, before anything of it is written. One that needs the result goes to X as it is
// in U. Loads, MTC1 and MOV write at W; a load that would write in U's clock waits one. Quotients and roots are made a
// bit a clock (dv_) beside all that, and go in at E2 when there is room, for E4 and E5 to finish.
// What is wrong with the operands is known in time for an exception at M2. What may be wrong with the result only when
// FCSR is not as the games have it (FS set; O, U and I not enabled): then an operation is tried first, from R (pb).
`default_nettype none
module fp (
    input  wire clk, rst,
    // D, and R's control. dgo: one of this unit's; in R r_x says that it is an exception instead, and then it may wait but not go
    input  wire stall, dgo, r_x, input wire [31:0] i, input wire fr, input wire vr, kx, sybusy,
    output wire f_wait, output wire [4:0] d_rd, output reg pb_x,        // R must wait; the register written; it was tried and is wrong
    output wire idle, output wire [31:0] csr,
    // the core's stages: which instructions there still count, and their registers
    input  wire k1, kd, c_v, comf, trapped, input wire [4:0] r_rd, x_rd, m1_rd, m2_rd, w_rd, input wire [63:0] w_d,
    // (comf: M2's counts, if it is no load or store; c_v: W's did)
    output wire [63:0] x_b, output wire trap, output reg cc,             // a store's value or MFC1's; the exception at M1; the condition for BC1
    input  wire rp_r, vm1l, ct_we                                       // run again; M1's counts; CTC1's value is in w_d
);
    // ------------------------------------------------ FCSR
    reg         fs, cc_c; reg [5:0] cause; reg [4:0] en, fl; reg [1:0] rm;
    assign      csr = {7'd0, fs, cc_c, 5'd0, cause, en, fl, rm};
    reg         slow;                                                            // !fs || en[2] || en[1] || en[0]
    // ------------------------------------------------ D
    wire [5:0]  op = i[31:26], fn = i[5:0]; wire [4:0] fm = i[25:21];
    wire        d_ld = op[5:3] == 3'd6, d_st = op[5:3] == 3'd7, c1 = op == 6'h11;                       // (dgo: it is one of this unit's)
    wire        d_ar = c1 && (fm[4] || fm[2:0] == 3'd3 || fm[2:0] == 3'd7) && !(fm[3] && !fm[4]);
    wire        ff = fm[4:1] == 4'd8, fi = fm[4:1] == 4'd10, d_mf = c1 && fm[4:1] == 4'd0, d_mt = c1 && fm[4:1] == 4'd2;
    wire        d_mv = d_ar && ff && fn == 6'd6, two = d_ar && ff && (fn[5:2] == 4'd0 || fn[5:4] == 2'd3);
    wire        d_cv = fn == 6'h20 ? fi || (ff && fm[0]) : fn == 6'h21 && (fi || (ff && !fm[0]));                 // CVT.S, CVT.D
    wire        d_fi = ff && (fn[5:3] == 3'd1 || fn[5:1] == 5'h12);
    wire        d_ok = d_cv || (ff && (fn[5:3] == 3'd0 || fn[5:4] == 2'd3)) || d_fi;
    wire [4:0]  da = {i[15:12], i[11] && fr}, db = {i[20:17], i[16] && (fr || d_ar)};
    assign      d_rd = d_ar ? i[10:6] : d_mt ? da : db;
    wire        ua = d_ar || d_mf || d_mt, ub = two || d_ld || d_st, ha = d_mv || !(d_mf && !fm[0] && (fr || !i[11])) && !(d_ar && !fm[0]), hb = d_ar ? fm[0] : d_st && !(d_st && !op[2] && (fr || !i[16]));
    // ------------------------------------------------ R
    reg         r_op, r_w, r_dv, r_l, r_mv, r_sl, r_dm, r_ar, r_id, r_bh, r_D, r_O, r_bs, pb_ok, pb_s; reg [1:0] r_lm; reg [4:0] r_fa, r_fb; reg [3:0] r_fw; reg [5:0] r_fn;
    reg         k_as, k_mu, k_sq, k_un, k_ab, k_ne, k_fi, k_if, k_cm, k_no;
    reg         x_v, x_w, x_dv, x_l, m1_w, m1_l, m2_w, m2_l; reg [1:0] x_lm, m1_lm, m2_lm;
    wire        rgo = vr && !stall && !kx && !rst && !r_x;
    wire        dv_act; wire [4:0] dv_rd;
    function [3:0] ws(input m, w, l, bad, input [1:0] at);                       // clocks to wait for one ahead, now in R, X, M1, M2
        ws = !m ? 4'd0 : w ? 4'b1111 >> at : l ? (bad ? 4'b0111 >> at : 4'b0011 >> at) : 4'd0;
    endfunction
    wire        rw = vr && r_w, rl = vr && r_l;                                  // (looked at only when R goes on)
    wire [3:0]  fw_a = ws(da == r_rd, rw, rl, ha && r_lm != 2'd3, 2'd0) | ws(da == x_rd, x_w, x_l, ha && x_lm != 2'd3, 2'd1) | ws(da == m1_rd, m1_w, m1_l, ha && m1_lm != 2'd3, 2'd2) | ws(da == m2_rd, m2_w, 1'b0, 1'b0, 2'd3);
    wire [3:0]  fw_b = ws(db == r_rd, rw, rl, hb && r_lm != 2'd3, 2'd0) | ws(db == x_rd, x_w, x_l, hb && x_lm != 2'd3, 2'd1) | ws(db == m1_rd, m1_w, m1_l, hb && m1_lm != 2'd3, 2'd2) | ws(db == m2_rd, m2_w, 1'b0, 1'b0, 2'd3);
    wire [3:0]  fw_m = ws(1'b1, rw, 1'b0, 1'b0, 2'd0) | ws(1'b1, x_w, 1'b0, 1'b0, 2'd1) | ws(1'b1, m1_w, 1'b0, 1'b0, 2'd2);          // MOV: behind all
    wire [4:0]  dq = r_dv && vr ? r_rd : dv_rd;
    always @(posedge clk)
        if (rst || kx) begin r_op <= 1'b0; r_l <= 1'b0; r_w <= 1'b0; r_dv <= 1'b0; r_fw <= 4'd0; r_dm <= 1'b0; r_sl <= 1'b0; r_id <= 1'b0; r_ar <= 1'b0; end
        else if (!stall) begin
            r_ar <= dgo && d_ar; r_op <= dgo && d_ar && !d_mv; r_mv <= d_mv; r_dv <= dgo && d_ar && ff && (fn == 6'd3 || fn == 6'd4);
            r_w <= dgo && d_ar && d_ok && !d_mv && fn[5:4] != 2'd3 && !(ff && (fn == 6'd3 || fn == 6'd4)); r_l <= dgo && (d_ld || d_mt || d_mv);
            r_lm <= d_mv || (d_ld && op[2]) || (d_mt && fm[0]) ? 2'd3 : !fr && (d_ld ? i[16] : i[11]) ? 2'd2 : 2'd1;
            r_sl <= dgo && d_ar && d_ok && !d_mv && fn[5:4] != 2'd3; r_id <= dgo && c1 && fm[4:0] == 5'd6;
            r_dm <= dgo && (dv_act || (r_dv && vr)) && ((ua && da == dq) || (ub && db == dq) || (d_ar && i[10:6] == dq) || (d_ar && ff && (fn == 6'd3 || fn == 6'd4)));
            r_fw <= !dgo ? 4'd0 : (ua ? fw_a : 4'd0) | (ub ? fw_b : 4'd0) | (d_mv ? fw_m : 4'd0);
            r_fa <= da; r_fb <= d_mf || d_mv ? da : db; r_bh <= !fr && (d_st ? !op[2] && i[16] : d_mf && !fm[0] && i[11]); r_bs <= two; r_fn <= fn;
            r_D <= fm[0]; r_O <= fn[5:3] == 3'd1 ? !fn[2] : fn[5] ? fn[0] : fm[0];
            k_as <= ff && fn[5:1] == 5'd0; k_mu <= ff && fn == 6'd2; k_sq <= ff && fn == 6'd4; k_ab <= ff && fn == 6'd5; k_ne <= ff && fn == 6'd7;
            k_un <= ff && (fn == 6'd5 || fn == 6'd7 || d_cv); k_fi <= d_fi; k_if <= fi && d_cv; k_cm <= ff && fn[5:4] == 2'd3; k_no <= !d_ok;
        end else r_fw <= {1'b0, r_fw[3:1]};
    wire        e2_v, pb_go, pb_end;
    wire        w0 = r_fw[0] || (r_dm && dv_act) || (r_l && e2_v) || (r_id && !idle);
    wire        pbw = r_sl && slow && !pb_ok;
    assign      f_wait = w0 || pbw;
    assign      pb_go = pbw && !pb_s && !w0 && !sybusy && vr && !kx;
    reg  [5:0]  pb_ca; wire pb_t; wire [5:0] pb_c;
    always @(posedge clk) if (rst || kx || !stall) begin pb_ok <= 1'b0; pb_s <= 1'b0; pb_x <= 1'b0; end
        else begin if (pb_go) pb_s <= 1'b1; if (pb_end && pb_s) begin pb_ok <= 1'b1; pb_x <= pb_t; pb_ca <= pb_c; end end
    // the registers, in halves
    (* ram_style = "distributed" *) reg [31:0] ah [0:31]; (* ram_style = "distributed" *) reg [31:0] al [0:31]; (* ram_style = "distributed" *) reg [31:0] bh [0:31]; (* ram_style = "distributed" *) reg [31:0] bl [0:31];
    integer k; initial for (k = 0; k < 32; k = k + 1) begin ah[k] = 0; al[k] = 0; bh[k] = 0; bl[k] = 0; end
    reg         u_we; reg [4:0] u_rd; reg [63:0] u_d; reg [1:0] w_lm;
    wire [1:0]  g_we = u_we ? 2'd3 : w_lm & {2{c_v}}; wire [4:0] g_rd = u_we ? u_rd : w_rd;
    wire [63:0] g_d = u_we ? u_d : {w_lm[0] ? w_d[63:32] : w_d[31:0], w_d[31:0]};
    always @(posedge clk) begin if (g_we[1]) begin ah[g_rd] <= g_d[63:32]; bh[g_rd] <= g_d[63:32]; end if (g_we[0]) begin al[g_rd] <= g_d[31:0]; bl[g_rd] <= g_d[31:0]; end end
    wire        ga = g_rd == r_fa, gb = g_rd == r_fb;
    reg         e5_w; reg [4:0] e5_rd;
    // ------------------------------------------------ E1 = X
    reg  [63:0] x_a = 64'd0, x_bb = 64'd0; reg x_sa, x_sb, x_bh, x_D, x_O, x_two, x_pb, x_px; reg [5:0] x_fn;
    reg         x_as, x_mu, x_sq, x_un, x_ab, x_ne, x_fi, x_if, x_cm, x_no;
    always @(posedge clk) begin
        x_v <= rgo && r_op || pb_go; x_pb <= pb_go; x_w <= rgo && r_w; x_dv <= rgo && r_dv || pb_go && r_dv; x_l <= rgo && r_l; x_lm <= r_lm; x_px <= pb_x;
        x_a <= {g_we[1] && ga ? g_d[63:32] : ah[r_fa], g_we[0] && ga ? g_d[31:0] : al[r_fa]}; x_bb <= {g_we[1] && gb ? g_d[63:32] : bh[r_fb], g_we[0] && gb ? g_d[31:0] : bl[r_fb]};
        x_sa <= (e5_w && e5_rd == r_fa) || (m2_l && m2_lm[0] && m2_rd == r_fa); x_sb <= (e5_w && e5_rd == r_fb) || (m2_l && m2_lm[0] && m2_rd == r_fb);
        x_bh <= r_bh; x_D <= r_D; x_O <= r_O; x_two <= r_bs; x_fn <= r_fn;
        x_as <= k_as; x_mu <= k_mu; x_sq <= k_sq; x_un <= k_un; x_ab <= k_ab; x_ne <= k_ne; x_fi <= k_fi; x_if <= k_if; x_cm <= k_cm; x_no <= k_no;
    end
    wire [63:0] fa = x_sa ? g_d : x_a, fb = x_sb ? g_d : x_bb;
    assign      x_b = {fb[63:32], x_bh ? fb[63:32] : fb[31:0]};
    wire        as_ = x_D ? fa[63] : fa[31], bs_ = x_D ? fb[63] : fb[31];
    wire [10:0] ae = x_D ? fa[62:52] : {3'd0, fa[30:23]}, be = x_D ? fb[62:52] : {3'd0, fb[30:23]};
    wire [51:0] am = x_D ? fa[51:0] : {fa[22:0], 29'd0}, bm = x_D ? fb[51:0] : {fb[22:0], 29'd0};
    wire [10:0] bk = x_fi ? (x_D ? 11'd1075 : 11'd179) : be;                       // where an integer's ones are
    // ------------------------------------------------ E2 = M1
    reg         e2_c, e2_pb, e2_dw, e2_q, e2_w, e2_dv; reg [4:0] e2_rd; reg e2_D, e2_O, e2_two, e2_px; reg [5:0] e2_fn;       // e2_c: one of the core's, not tried, not a quotient
    reg         as2, bs2, lt2, eq2, a0, a1, az, b0, b1, bz; reg [10:0] ae2, be2; reg [51:0] am2, bm2; reg [11:0] d1, d2;
    reg         am_1, am_0;                                                        // the fraction's upper 30 bits all set, the others none
    reg         c_as, c_mu, c_sq, c_un, c_ab, c_ne, c_fi, c_if, c_cm, c_no; reg [1:0] rm2;
    wire        dv_req, dv_pb, dv_O; reg dv_on;
    assign      e2_v = e2_c || e2_pb || e2_q;
    always @(posedge clk) begin
        e2_c <= !rst && x_v && !x_pb && !k1; e2_pb <= !rst && x_pb && !kx || (!x_v && dv_req && dv_pb && !kx); e2_q <= !rst && !x_v && dv_req && !(dv_pb && kx);
        e2_w <= x_w && !k1; e2_dv <= x_dv && !(x_pb ? kx : k1); e2_rd <= x_v ? x_rd : dv_rd; m1_w <= x_w && !k1 && !rst; m1_l <= x_l && !k1 && !rst; m1_lm <= x_lm;
        e2_D <= x_D; e2_O <= x_v ? x_O : dv_O; e2_two <= x_two; e2_px <= x_px; e2_fn <= x_fn;
        as2 <= as_; bs2 <= bs_ ^ (x_as && x_fn[0]); ae2 <= ae; be2 <= be; am2 <= am; bm2 <= bm;
        lt2 <= x_two ? {ae, am} < {be, bm} : x_fi || x_if; d1 <= {1'b0, ae} - {1'b0, bk}; d2 <= {1'b0, bk} - {1'b0, ae};
        eq2 <= {ae, am} == {be, bm}; a0 <= ae == 11'd0; a1 <= &ae[7:0] && (!x_D || &ae[10:8]); az <= am == 52'd0; b0 <= x_two && be == 11'd0; b1 <= x_two && &be[7:0] && (!x_D || &be[10:8]); bz <= bm == 52'd0;
        c_as <= x_as && x_v; c_mu <= x_mu && x_v; c_sq <= x_sq; c_un <= x_un; c_ab <= x_ab; c_ne <= x_ne; c_fi <= x_fi; c_if <= x_if; c_cm <= x_cm; c_no <= x_no;
        am_1 <= &am[51:22]; am_0 <= am[21:0] == 22'd0;
        rm2 <= x_v && x_fi && x_fn[3] ? x_fn[1:0] : rm;
    end
    wire        za = a0 && az, ia = a1 && az, na = a1 && !az, zb = b0 && bz, ib = b1 && bz, nb = b1 && !bz, sna = na && am2[51], snb = nb && bm2[51];
    wire        chk = !c_fi && !c_if && !c_cm && !c_no;
    wire        hi = d2[11] || (!e2_O && d2[10:0] < 11'd22 && !(d2[10:0] == 11'd21 && as2 && az));                                  // too large for the integer
    wire        hr = !e2_O && !as2 && d2[10:0] == 11'd22 && am_1 && (rm2 == 2'd0 ? am2[21] : rm2 == 2'd2 && !am_0);   // once rounded
    wire        un_ = c_no || (chk && ((a0 && !az) || (b0 && !bz) || (na && !sna) || (nb && !snb))) || (c_fi && ((a0 && !az) || hi || hr)) || (c_if && e2_D && ({ae2[10:3]} != {8{as2}}));
    wire        inv = !un_ && (chk ? sna || snb || (c_as && ia && ib && as2 != bs2) || (c_mu && ((ia && zb) || (ib && za))) || (e2_dv && !c_sq && ((ia && ib) || (za && zb))) || (c_sq && as2 && !za) :
                               c_cm && (sna || snb || (e2_fn[3] && (na || nb))));
    wire        dz = e2_dv && !c_sq && zb && !a0 && !a1;
    wire        tr2 = un_ || (inv && en[4]) || (dz && en[3]);
    assign      trap = e2_c && (tr2 || e2_px);
    // the condition
    wire        eq = (eq2 && as2 == bs2) || (za && zb), ls = as2 != bs2 ? as2 && !(za && zb) : as2 ? !lt2 && !eq : lt2;
    wire        cr = na || nb ? e2_fn[0] : (e2_fn[1] && eq) || (e2_fn[2] && ls);
    reg         m2_cm, m2_cr;
    always @(posedge clk) begin
        m2_cm <= e2_c && c_cm; m2_cr <= cr;
        if (comf && m2_cm) cc_c <= m2_cr;
        if (rp_r) cc <= cc_c; else if (e2_c && c_cm && vm1l && !(en[4] && (sna || snb || (e2_fn[3] && (na || nb))))) cc <= cr;
        if (ct_we) begin cc <= w_d[23]; cc_c <= w_d[23]; end
        if (rst) begin cc <= 1'b0; cc_c <= 1'b0; m2_cm <= 1'b0; end
    end
    // what is known without counting
    wire        s_n = inv, s_i = c_as ? ia || ib : c_mu ? ia || ib : e2_dv && !c_sq ? ia || zb : ia, s_z = c_mu ? za || zb : e2_dv && !c_sq ? za || ib : za;
    wire        sp2 = chk && (s_n || s_i || (s_z && !c_as));
    wire        sg2 = c_as && lt2 ? bs2 : !c_ab && (as2 ^ ((c_mu || (e2_dv && !c_sq)) && bs2) ^ c_ne);
    // align: the smaller one, or an integer's bits
    wire [55:0] iv = e2_D ? {ae2[3:0], am2} : {{25{as2}}, ae2[7:0], am2[51:29]};
    wire [52:0] sm = lt2 ? {!a0, am2} : {!b0, bm2};
    wire [55:0] s0 = {sm, 3'd0};
    wire [11:0] amt = lt2 ? d2 : d1; wire far = amt[11:6] != 6'd0;
    wire [55:0] s1 = amt[5] ? (amt[4] ? {48'd0, s0[55:48]} : {32'd0, s0[55:32]}) : (amt[4] ? {16'd0, s0[55:16]} : s0);
    wire [55:0] s2 = amt[3] ? (amt[2] ? {12'd0, s1[55:12]} : {8'd0, s1[55:8]}) : (amt[2] ? {4'd0, s1[55:4]} : s1);
    wire [55:0] s3 = amt[1] ? (amt[0] ? {3'd0, s2[55:3]} : {2'd0, s2[55:2]}) : (amt[0] ? {1'd0, s2[55:1]} : s2);
    wire        t1 = (amt[4] && s0[15:0] != 16'd0) || (amt[5] && (s0[31:0] != 32'd0 || (amt[4] && s0[47:32] != 16'd0))), t2 = (amt[2] && s1[3:0] != 4'd0) || (amt[3] && (s1[7:0] != 8'd0 || (amt[2] && s1[11:8] != 4'd0))), t3 = (amt[0] && s2[0]) || (amt[1] && (s2[1:0] != 2'd0 || (amt[0] && s2[2])));
    // the exponent of a leading one at bit 56, less what the bias of a product takes
    wire signed [12:0] ex = (c_if ? 13'd0 : {2'd0, lt2 && c_as ? be2 : ae2}) + (c_mu ? {2'd0, be2} : c_if ? (e2_O ? 13'd1079 : 13'd183) : c_un && !e2_D && e2_O ? 13'd897 : c_un && e2_D && !e2_O ? -13'sd895 : 13'd1);
    // ------------------------------------------------ E3 = M2
    reg         e3_c, e3_pb, e3_q, e3_w, e3_nw, e3_O, e3_sb, e3_st, e3_mu, e3_fi, e3_ng, e3_sg, e3_as, e3_sp, e3_n, e3_i, e3_tr, e3_px, e3_dw, e3_dv; reg [4:0] e3_rd; reg [2:0] e3_f; reg [1:0] rm3; reg [55:0] e3_b, e3_s; reg signed [12:0] e3_e;
    reg  [60:0] phh, pmb; reg [43:0] pll, pma; reg [52:0] pb;
    wire signed [35:0] mb1 = {1'b0, !b0, bm2[51:18]}; wire signed [18:0] mb0 = {1'b0, bm2[17:0]}; wire signed [26:0] ma1 = {1'b0, am2[51:26]}, ma0 = {1'b0, am2[25:0]};
    wire signed [62:0] q0 = ma1 * mb1, q1 = ma0 * mb1; wire signed [45:0] q2 = ma1 * mb0, q3 = ma0 * mb0;
    wire        e2_n = e2_dv && !sp2 && !tr2 && !e2_px;                                    // a quotient to be made
    always @(posedge clk) begin
        phh <= q0[60:0]; pmb <= q1[60:0]; pma <= q2[43:0]; pll <= q3[43:0]; pb <= {!b0, bm2};
        e3_c <= !rst && e2_c && !kd; e3_pb <= !rst && e2_pb && !kx && !(e2_n && !e2_q); e3_q <= !rst && e2_q && !(e2_pb && kx); m2_w <= !rst && m1_w && !kd; m2_l <= !rst && m1_l && !kd; m2_lm <= m1_lm;
        e3_w <= e2_q || (!c_cm && !tr2 && !(e2_dv && !sp2)); e3_dw <= e2_q || (e2_dv && (sp2 || tr2 || e2_px)); e3_nw <= e2_n && !e2_q; e3_dv <= e2_dv && !e2_q; e3_rd <= e2_rd; e3_O <= e2_O; rm3 <= rm2;
        e3_b <= c_if || c_fi ? 56'd0 : c_as && lt2 ? {!b0, bm2, 3'd0} : {!a0, am2, 3'd0}; e3_s <= c_if ? iv : far || c_un ? 56'd0 : s3; e3_st <= !c_if && !c_un && !c_mu && (far ? s0 != 56'd0 : t1 || t2 || t3);
        e3_sb <= c_if || c_fi ? as2 : c_as && as2 != bs2; e3_e <= ex; e3_mu <= c_mu && !e2_q; e3_fi <= c_fi && !e2_q; e3_as <= (c_as || c_if) && !e2_q; e3_ng <= c_if;
        e3_sg <= e2_q ? dv_sg : sg2 && !inv; e3_sp <= sp2 && !e2_q; e3_n <= s_n; e3_i <= s_i; e3_f <= {un_, inv, dz} & {3{!e2_q}}; e3_tr <= tr2 && !e2_q; e3_px <= e2_px && !e2_q;
    end
    wire [56:0] su = {1'b0, e3_b} + {1'b0, e3_s ^ {56{e3_sb}}} + {56'd0, e3_sb && !e3_fi && !e3_st};
    // ------------------------------------------------ quotients and roots: a bit a clock
    reg         dv_a, dv_p, dv_sq, dv_s, dv_o, dv_l, dv_b, dv_go, dv_k; reg e4_c, e4_dc; reg [4:0] dv_r; reg [5:0] dv_n; reg [56:0] rem; reg [54:0] quo; reg [53:0] dsr; reg signed [12:0] dv_e;
    assign      dv_act = dv_a, dv_rd = dv_r, dv_pb = dv_p, dv_O = dv_o; wire dv_sg = dv_s;
    assign      dv_req = dv_go && dv_n <= 6'd2;
    wire [57:0] dr = dv_sq ? {1'b0, rem[54:0], dsr[53:52]} : {1'b0, rem[55:0], dv_b}, ds = dv_sq ? {1'b0, quo, 2'b01} : {5'd0, dsr[52:0]};
    wire [57:0] dt = dr - ds;
    wire signed [12:0] de = (c_sq ? {2'd0, ae2} : {d1[11], d1}) + (e2_D ? 13'd1023 : 13'd127);
    wire        e4_dv_done, dv_c = e4_dv_done || (dv_p ? kx : (x_dv && k1) || (e2_dv && !e2_pb && !e2_q && kd) || dv_k);          // it is done, or does not count
    always @(posedge clk) begin
        if (dv_n != 6'd0) begin
            dv_n <= dv_n - 6'd1; rem <= dt[57] ? dr[56:0] : dt[56:0]; quo <= {quo[53:0], !dt[57]}; dv_b <= 1'b0; if (dv_sq) dsr <= {dsr[51:0], 2'd0};
        end
        if (e2_dv && !e2_q) begin
            dv_n <= e2_D ? 6'd55 : 6'd26; dv_sq <= c_sq; dv_s <= sg2; dv_o <= e2_O; dv_e <= c_sq ? de >>> 1 : de; quo <= 55'd0;
            rem <= c_sq ? 57'd0 : {5'd0, !a0, am2[51:1]}; dv_b <= am2[0]; dsr <= !c_sq ? {1'b0, !b0, bm2} : ae2[0] ? {2'b01, am2} : {1'b1, am2, 1'b0};
        end
        if (e3_nw) dv_go <= dv_a; else if (!x_v && dv_req) dv_go <= 1'b0;
        if ((rgo || pb_go) && r_dv) begin dv_a <= 1'b1; dv_r <= r_rd; dv_p <= pb_go; end else if (dv_c) dv_a <= 1'b0;
        if (dv_c) dv_go <= 1'b0;
        // one behind it is done before: Cause is that one's
        dv_l <= dv_a && (dv_l || (dv_on && e4_c)); dv_on <= dv_a && (dv_on || (e4_c && e4_dc)); dv_k <= !rst && e3_c && e3_dv && !comf && !trapped;
        if (rst) begin dv_a <= 1'b0; dv_go <= 1'b0; end
    end
    // ------------------------------------------------ E4 = W
    reg         e4_v, e4_pb, e4_w, e4_O, e4_st, e4_mu, e4_fi, e4_sg, e4_as, e4_sb, e4_sp, e4_n, e4_i, e4_tr, e4_px, e4_dw, e4_dv, e4_np; reg [4:0] e4_rd; reg [2:0] e4_f; reg [1:0] rm4; reg [56:0] e4_s; reg signed [12:0] e4_e;
    wire [56:0] d4 = e3_q ? (e3_O ? {quo, 2'd0} : {quo[25:0], 31'd0}) : {su[56] && !e3_sb, su[55:0]}; reg [3:1] y6; reg [15:0] yn; wire [63:0] z3 = {d4, 7'd0}; integer q;
    reg  [61:0] ph; reg [61:0] pm; reg [43:0] pl;
    always @(posedge clk) begin
        e4_v <= !rst && (e3_q && !(e3_pb && kx) || e3_pb && !kx || e3_c && (comf || trapped)) && !(e3_nw && !trapped); e4_c <= !rst && e3_c && (comf || trapped); e4_dc <= e3_dv; e4_pb <= e3_pb; e4_np <= e3_f[2] || e3_tr;
        e4_w <= e3_w && !e3_pb && (e3_q || (comf && !e3_px)); e4_tr <= e3_c && trapped; e4_px <= e3_px; e4_dw <= e3_dw; e4_dv <= e3_q; e4_rd <= e3_rd; e4_O <= e3_O; rm4 <= rm3;
        for (q = 0; q < 16; q = q + 1) yn[q] <= z3[4*q +: 4] != 4'd0;
        e4_s <= d4; y6 <= {d4[56:41] != 16'd0, d4[40:25] != 16'd0, d4[24:9] != 16'd0}; e4_st <= e3_q ? rem != 57'd0 : e3_st;
        e4_e <= e3_q ? dv_e : e3_e - (e3_mu ? (e3_O ? 13'd1022 : 13'd126) : 13'd0);
        e4_mu <= e3_mu; e4_fi <= e3_fi; e4_as <= e3_as; e4_sg <= e3_sg; e4_sb <= e3_sb && !e3_ng; e4_sp <= e3_sp; e4_n <= e3_n; e4_i <= e3_i; e4_f <= e3_f;
        ph <= {1'b0, phh} + {1'b0, pb, 8'd0}; pm <= {10'd0, pma, 8'd0} + {1'b0, pmb}; pl <= pll;
    end
    assign      e4_dv_done = e4_v && e4_dw;
    // a product's upper bits
    wire [87:0] pu = {ph, pl[43:18]} + {26'd0, pm}; wire pt = pu[87];
    wire [56:0] mn = pt ? pu[87:31] : pu[86:30]; wire mst = pl[17:0] != 18'd0 || pu[29:0] != 30'd0 || (pt && pu[30]);
    // the first one, in fours of sixteens
    wire [63:0] z0 = {e4_s, 7'd0};
    function [1:0] f1(input [3:0] v); f1 = v[3] ? 2'd0 : v[2] ? 2'd1 : v[1] ? 2'd2 : 2'd3; endfunction
    reg  [3:0]  y4; reg [1:0] c4 [0:3], c1_ [0:3]; integer m;                        // each sixteen's own, then the first sixteen's
    always @* for (m = 0; m < 4; m = m + 1) begin
        y4 = yn[4*m +: 4];
        c4[m] = f1(y4); c1_[m] = f1(z0[16*m + 4*(3 - c4[m]) +: 4]);
    end
    wire [1:0]  l6 = f1({y6, 1'b1}), l4 = c4[2'd3 - l6], l1 = c1_[2'd3 - l6];
    wire [1:0]  n6 = e4_fi ? 2'd0 : l6, n4 = e4_fi ? 2'd0 : l4;
    wire [56:0] a6 = n6[1] ? (n6[0] ? {e4_s[8:0], 48'd0} : {e4_s[24:0], 32'd0}) : (n6[0] ? {e4_s[40:0], 16'd0} : e4_s);
    wire [56:0] a4 = n4[1] ? (n4[0] ? {a6[44:0], 12'd0} : {a6[48:0], 8'd0}) : (n4[0] ? {a6[52:0], 4'd0} : a6);
    wire [1:0]  n1 = e4_fi ? 2'd0 : l1;
    wire [56:0] a2 = n1[1] ? (n1[0] ? {a4[53:0], 3'd0} : {a4[54:0], 2'd0}) : (n1[0] ? {a4[55:0], 1'd0} : a4);
    wire [10:0] eh = e4_e[12:2] - (e4_mu ? 11'd0 : {7'd0, n6, n4}); wire [2:0] el = {1'b0, e4_e[1:0]} - (e4_mu ? {2'd0, !pt} : {1'b0, n1});
    // ------------------------------------------------ E5: round
    reg         e5_v, e5_pb, e5_O, e5_st, e5_fi, e5_sg, e5_sp, e5_n, e5_i, e5_z, e5_tr, e5_px, e5_dv, e5_np, e5_pw; reg [2:0] e5_f; reg [1:0] rm5; reg [56:0] e5_s; reg signed [12:0] e5_e;
    always @(posedge clk) begin
        e5_v <= !rst && e4_v && !(e4_pb && kx); e5_pb <= e4_pb; e5_w <= !rst && e4_v && e4_w && !e4_pb; e5_pw <= e4_w || e4_pb; e5_rd <= e4_rd; e5_O <= e4_O; rm5 <= rm4; e5_tr <= e4_tr; e5_px <= e4_px; e5_dv <= e4_dv; e5_np <= e4_np;
        e5_s <= e4_mu ? mn : a2; e5_st <= e4_mu ? mst : e4_st; e5_e <= {el[2] ? eh - 11'd1 : eh, el[1:0]};
        e5_z <= e4_as && !e4_sp && e4_s == 57'd0 && !e4_st; e5_sg <= e4_as && !e4_sp && e4_s == 57'd0 && !e4_st ? (e4_sb ? rm4 == 2'd3 : e4_sg) : e4_sg;
        e5_fi <= e4_fi; e5_sp <= e4_sp; e5_n <= e4_n; e5_i <= e4_i; e5_f <= e4_f;
    end
    wire        l5 = e5_fi ? e5_s[3] ^ e5_sg : e5_O ? e5_s[4] : e5_s[33];
    wire        g5 = e5_fi ? e5_s[2] ^ e5_sg : e5_O ? e5_s[3] : e5_s[32];
    wire        o5 = e5_st || (e5_fi ? e5_s[1:0] != {2{e5_sg}} : e5_s[2:0] != 3'd0 || (!e5_O && e5_s[31:3] != 29'd0));
    wire        up = rm5 == 2'd0 ? g5 && (l5 || o5) : rm5[1] && (g5 || o5) && (rm5[0] == e5_sg);
    // one more, while that is found out, and then the one or the other
    wire [63:0] r0 = e5_fi ? {{11{e5_sg}}, e5_s[55:3]} : {1'b0, e5_e[10:0], e5_s[55:4]}, r1 = r0 + {34'd0, !e5_O && !e5_fi, 28'd0, e5_O || e5_fi};
    wire        ro_ = e5_fi ? up ^ e5_sg : up;
    wire        cn = !e5_sp && !e5_z && !e5_fi;                                  // it was counted
    wire        uf = cn && e5_e <= 13'sd0, ov0 = cn && !uf && e5_e >= (e5_O ? 13'sd2047 : 13'sd255),
                ov1 = ov0 || (cn && !uf && e5_e[10:0] == (e5_O ? 11'd2046 : 11'd254) && &e5_s[55:33] && (!e5_O || &e5_s[32:4])), ov = up ? ov1 : ov0;
    wire        ix = !e5_sp && !e5_z && (g5 || o5 || uf || ov);
    // instead of the sum: not a number, infinity or the largest, nothing or the smallest
    wire        aw = rm5[1] && rm5[0] == e5_sg;                                    // away from zero
    wire        inf = e5_sp ? e5_i && !e5_n : rm5 == 2'd0 || aw, sml = uf && aw && !e5_sp;
    function [63:0] fin(input [63:0] r, input v);                                  // the result of r, v: too large
        reg big, o_e, o_l, o_t, o_m, ovr; reg [51:0] rf; reg [10:0] re;
        begin
            ovr = !cn || uf || v; big = e5_sp ? e5_n || e5_i : v;
            o_e = big; o_l = big ? inf || (e5_sp && e5_n) : sml; o_t = big && !inf && !(e5_sp && e5_n); o_m = big && !inf;    // the exponent, its last bit, the first and the other bits of the fraction
            rf = ovr ? {o_t, {51{o_m}}} : r[51:0]; re = ovr ? {{10{o_e}}, o_l} : r[62:52];
            fin = e5_fi ? {e5_O ? r[63:32] : 32'd0, r[31:0]} : e5_O ? {e5_sg, re, rf} : {32'd0, e5_sg, re[7:0], rf[51:29]};
        end
    endfunction
    (* keep *) wire [63:0] u0 = fin(r0, ov0); (* keep *) wire [63:0] u1 = fin(r1, ov1);
    wire [5:0]  c5 = {e5_f, ov, uf, ix};                                          // E V Z O U I
    // tried only
    wire        uft = uf && (!fs || en[1] || en[0]);
    assign      pb_end = e5_v && e5_pb, pb_t = !e5_np && (uft || (ov && en[2]) || (ix && en[0])), pb_c = uft ? 6'h20 : c5;
    reg         dv_l4;
    reg         any; assign idle = !any;
    always @(posedge clk) begin
        u_we <= !rst && e5_w; u_rd <= e5_rd; w_lm <= !rst && m2_l ? m2_lm : 2'd0;
        u_d <= ro_ ? u1 : u0;
        any <= (vr && r_ar) || x_v || e2_v || e3_c || e3_pb || e3_q || e4_v || e5_v || dv_a;
        if (e5_v && !e5_pb) begin
            if (e5_tr) cause <= e5_px ? pb_ca : e5_f[2] ? 6'h20 : {e5_f, 3'd0};
            else begin if (!(e5_dv && dv_l4)) cause <= e5_pw ? c5 : {e5_f, 3'd0}; fl <= fl | (e5_pw ? c5[4:0] : {e5_f[1:0], 3'd0}); end
        end
        if (ct_we) begin slow <= !w_d[24] || w_d[9:7] != 3'd0; fs <= w_d[24]; cause <= w_d[17:12]; en <= w_d[11:7]; fl <= w_d[6:2]; rm <= w_d[1:0]; end
        if (rst) begin slow <= 1'b1; fs <= 1'b0; cause <= 6'd0; en <= 5'd0; fl <= 5'd0; rm <= 2'd0; any <= 1'b0; end
    end
    always @(posedge clk) dv_l4 <= dv_l || (dv_on && e4_c);
endmodule
`default_nettype wire

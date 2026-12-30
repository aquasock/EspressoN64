// SPDX-License-Identifier: GPL-3.0-or-later
// The N64's CPU for the GW5A, core.v the pipeline, fp.v floating point, md.v HI and LO, sys.v the system, l2.v
// the second cache. c_* and m_* are the RDRAM's 8 MB, 32 bytes at a time; io_* everything else, 32 bits.
`default_nettype none
module cpu #(parameter integer SB = 12, parameter [31:0] PC0 = 32'hbfc00000) (input wire clk, rst, cnt, input wire [4:0] ip,
    output wire c_v, c_we, output wire [22:5] c_a, output wire [255:0] c_d, output wire [31:0] c_m, input wire c_r, input wire m_v, input wire [255:0] m_d, output wire m_r,
    input wire iv_v, input wire [22:5] iv_a, output wire iv_rdy,                  // others wrote this line
    output wire io_v, io_we, output wire [28:2] io_a, output wire [31:0] io_d, output wire [3:0] io_be, input wire io_r, io_rv, input wire [31:0] io_q,
    output wire t_v, t_we, output wire [31:0] t_pc, output wire [4:0] t_rd, output wire [63:0] t_d);
    wire lk_v, lk_i, lk_rdy, f_v, f_i, f_n, gone, gone_i, gone_d, s_we, s_io, st_full, io_full, back; wire [2:0] lk_x, f_x; wire [22:4] lk_a, f_a; wire [12:5] lk_n; wire [127:0] f_d; wire [31:0] s_addr; wire [63:0] s_d; wire [7:0] s_be;
    wire shold, sj, irq, b64, fr, llbit, rp_r, rp_x, rp_w, rp_o, rp_i, rp_st, rp_ds, rp_dw, c_sy, kill, sy_busy, mf_v, mf_d, mf_ok, ut_i, ut_d, ut_clr, ut_c, ut_o, ut_w, ci_i, ci_d, ci_ok, o_v, o_i, o_ok, md_go, md_ok, md_busy, q_sync, q_empty;
    wire [31:0] sj_pc, rp_pc, rp_va, sy_a; wire [1:0] mode, rp_ce, o_x; wire [3:0] cu, md_op; wire [4:0] rp_xc, sy_op, sy_rd, mf_rd; wire [28:0] rp_pa; wire [63:0] mf_q, md_a, md_b, hi, lo, sy_d; wire [31:12] ut_va; wire [28:12] ut_pa; wire [13:4] ci_a; wire [28:4] o_a; wire [127:0] o_q;
    core #(.PC0(PC0)) u (.clk(clk), .rst(rst), .lk_v(lk_v), .lk_i(lk_i), .lk_x(lk_x), .lk_a(lk_a), .lk_n(lk_n), .lk_rdy(lk_rdy), .f_v(f_v), .f_i(f_i), .f_n(f_n), .f_x(f_x), .f_a(f_a), .f_d(f_d), .gone(gone), .gone_i(gone_i), .gone_d(gone_d),
        .s_we(s_we), .s_io(s_io), .s_addr(s_addr), .s_d(s_d), .s_be(s_be), .st_full(st_full || io_full),
        .shold(shold), .sj(sj), .sj_pc(sj_pc), .irq(irq), .mode(mode), .b64(b64), .cu(cu), .llbit(llbit),
        .rp_r(rp_r), .rp_x(rp_x), .rp_w(rp_w), .rp_o(rp_o), .rp_i(rp_i), .rp_st(rp_st), .rp_ds(rp_ds), .rp_xc(rp_xc), .rp_ce(rp_ce), .rp_dw(rp_dw), .rp_pc(rp_pc), .rp_va(rp_va), .rp_pa(rp_pa),
        .c_sy(c_sy), .sy_op(sy_op), .sy_rd(sy_rd), .sy_a(sy_a), .sy_d(sy_d), .kx(kill), .sy_busy(sy_busy), .mf_v(mf_v), .mf_d(mf_d), .mf_rd(mf_rd), .mf_ok(mf_ok), .mf_q(mf_q),
        .ut_i(ut_i), .ut_d(ut_d), .ut_clr(ut_clr), .ut_va(ut_va), .ut_pa(ut_pa), .ut_c(ut_c), .ut_o(ut_o), .ut_w(ut_w), .ci_i(ci_i), .ci_d(ci_d), .ci_a(ci_a), .ci_ok(ci_ok),
        .o_v(o_v), .o_i(o_i), .o_a(o_a), .o_x(o_x), .o_q(o_q), .o_ok(o_ok), .fr(fr), .md_go(md_go), .md_op(md_op), .md_a(md_a), .md_b(md_b), .md_ok(md_ok), .md_busy(md_busy), .hi(hi), .lo(lo),
        .c_v(t_v), .c_we(t_we), .c_pc(t_pc), .c_rd(t_rd), .c_d(t_d));
    md m (.clk(clk), .rst(rst), .go(md_go), .op(md_op), .a(md_a), .b(md_b), .ok(md_ok), .ab(rp_r), .busy(md_busy), .hi(hi), .lo(lo));
    sys s (.clk(clk), .rst(rst), .cnt(cnt), .ip(ip), .rp_r(rp_r), .rp_x(rp_x), .rp_w(rp_w), .rp_o(rp_o), .rp_i(rp_i), .rp_st(rp_st), .rp_ds(rp_ds), .rp_xc(rp_xc), .rp_ce(rp_ce), .rp_dw(rp_dw), .rp_pc(rp_pc), .rp_va(rp_va), .rp_pa(rp_pa),
        .c_v(t_v), .c_sy(c_sy), .sy_op(sy_op), .sy_rd(sy_rd), .sy_d(sy_d), .sy_a(sy_a), .sy_p(s_addr[28:12]), .kill(kill), .busy(sy_busy), .hold(shold), .sj(sj), .sj_pc(sj_pc), .irq(irq), .mode(mode), .b64(b64), .fr(fr), .cu(cu), .llbit(llbit),
        .mf_v(mf_v), .mf_d(mf_d), .mf_rd(mf_rd), .mf_ok(mf_ok), .mf_q(mf_q), .ut_i(ut_i), .ut_d(ut_d), .ut_clr(ut_clr), .ut_va(ut_va), .ut_pa(ut_pa), .ut_c(ut_c), .ut_o(ut_o), .ut_w(ut_w),
        .ci_i(ci_i), .ci_d(ci_d), .ci_a(ci_a), .ci_ok(ci_ok), .s_io(s_io), .s_a(s_addr[28:3]), .s_d(s_d), .s_be(s_be), .io_full(io_full), .o_v(o_v), .o_i(o_i), .o_a(o_a), .o_x(o_x), .o_q(o_q), .o_ok(o_ok),
        .q_sync(q_sync), .q_empty(q_empty), .io_v(io_v), .io_we(io_we), .io_a(io_a), .io_d(io_d), .io_be(io_be), .io_r(io_r), .io_rv(io_rv), .io_q(io_q));
    l2 #(.SB(SB)) l (.clk(clk), .rst(rst), .lk_v(lk_v), .lk_i(lk_i), .lk_x(lk_x), .lk_a(lk_a), .lk_n(lk_n), .lk_rdy(lk_rdy), .st_v(s_we), .st_a(s_addr[22:3]), .st_d(s_d), .st_be(s_be), .st_full(st_full), .sync(q_sync), .empty(q_empty),
        .iv_v(iv_v), .iv_a(iv_a), .iv_rdy(iv_rdy), .f_v(f_v), .f_i(f_i), .f_n(f_n), .f_x(f_x), .f_a(f_a), .f_d(f_d), .gone(gone), .gone_i(gone_i), .gone_d(gone_d), .back(back),
        .c_v(c_v), .c_we(c_we), .c_a(c_a), .c_d(c_d), .c_m(c_m), .c_r(c_r), .m_v(m_v), .m_d(m_d), .m_r(m_r));
endmodule
`default_nettype wire

// SPDX-License-Identifier: GPL-3.0-or-later
`default_nettype none
module cpu #(parameter integer SB = 12) (input wire clk, rst,
    output wire c_v, c_we, output wire [22:5] c_a, output wire [255:0] c_d, output wire [31:0] c_m, input wire c_r, input wire m_v, input wire [255:0] m_d, output wire m_r,
    input wire iv_v, input wire [22:5] iv_a, output wire iv_rdy,
    input wire map_on, input wire [19:0] iv, ip, dv, dp, output wire t_v, t_we, output wire [31:0] t_pc, output wire [4:0] t_rd, output wire [63:0] t_d);
    wire lk_v, lk_i, lk_rdy, f_v, f_i, f_n, gone, gone_i, s_we, st_full, back; wire [1:0] lk_x, f_x; wire [22:4] lk_a, f_a; wire [127:0] f_d; wire [31:0] s_addr; wire [63:0] s_d; wire [7:0] s_be;
    core u (.clk(clk), .rst(rst), .lk_v(lk_v), .lk_i(lk_i), .lk_x(lk_x), .lk_a(lk_a), .lk_rdy(lk_rdy), .f_v(f_v), .f_i(f_i), .f_n(f_n), .f_x(f_x), .f_a(f_a), .f_d(f_d), .gone(gone), .gone_i(gone_i),
        .s_we(s_we), .s_addr(s_addr), .s_d(s_d), .s_be(s_be), .st_full(st_full), .map_on(map_on), .iv(iv), .ip(ip), .dv(dv), .dp(dp), .c_v(t_v), .c_we(t_we), .c_pc(t_pc), .c_rd(t_rd), .c_d(t_d));
    l2 #(.SB(SB)) l (.clk(clk), .rst(rst), .lk_v(lk_v), .lk_i(lk_i), .lk_x(lk_x), .lk_a(lk_a), .lk_rdy(lk_rdy), .st_v(s_we), .st_a(s_addr[22:3]), .st_d(s_d), .st_be(s_be), .st_full(st_full),
        .iv_v(iv_v), .iv_a(iv_a), .iv_rdy(iv_rdy), .f_v(f_v), .f_i(f_i), .f_n(f_n), .f_x(f_x), .f_a(f_a), .f_d(f_d), .gone(gone), .gone_i(gone_i), .back(back),
        .c_v(c_v), .c_we(c_we), .c_a(c_a), .c_d(c_d), .c_m(c_m), .c_r(c_r), .m_v(m_v), .m_d(m_d), .m_r(m_r));
endmodule
`default_nettype wire

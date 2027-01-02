// SPDX-License-Identifier: GPL-3.0-or-later
// For sim.sh: the console and the AE350's side of it, on the CPU's clock, as top.v joins them on the board.
`default_nettype none
module ae_top (
    input  wire clk1x, clk93, clk2x, clkvid, sys_clk, up, rx, output wire tx, input wire pclk, prst, pix,
    output wire x_valid, input wire x_ready, output wire x_we, output wire [24:0] x_addr, output wire [255:0] x_wdata, output wire [31:0] x_wmask, input wire x_rvalid, input wire [255:0] x_rdata,
    output wire sd_clk, sd_cmd_o, sd_cmd_oe, input wire sd_cmd_i, input wire [3:0] sd_dat_i,
    output wire o_de, o_hs, o_vs, output wire [23:0] o_rgb
);
    wire a_have, a_we, a_take, a_got, h_go, h_we, h_ack, h_run; wire [24:0] a_adr; wire [255:0] a_dat; wire [31:0] a_msk, h_dat, h_q; wire [2:0] h_cmd; wire [11:2] h_adr;
    // a Classic Controller at the port, A held and its stick to the right: boot/pad.s asks for it
    wire scl_low, sda_low, w_low;
    wii_model wii (.clk(sys_clk), .in(up), .drop(1'b0), .report(64'he07c7976_0000_ffef), .scl(!scl_low), .sda(!(sda_low || w_low)), .low(w_low));
    n64_sys n64 (.sd_clk(sd_clk), .sd_cmd_o(sd_cmd_o), .sd_cmd_oe(sd_cmd_oe), .sd_cmd_i(sd_cmd_i), .sd_dat_i(sd_dat_i), .scl_in(!scl_low), .sda_in(!(sda_low || w_low)), .scl_low(scl_low), .sda_low(sda_low), .clk1x(clk1x), .clk93(clk93), .clk2x(clk2x), .clkvid(clkvid), .sys_clk(sys_clk), .up(up), .rx(rx), .tx(tx), .pclk(pclk), .prst(prst),
        .x_valid(x_valid), .x_ready(x_ready), .x_we(x_we), .x_addr(x_addr), .x_wdata(x_wdata), .x_wmask(x_wmask), .x_rvalid(x_rvalid), .x_rdata(x_rdata),
        .hsync(), .vsync(), .hblank(), .vblank(), .vce(), .rgb(), .pix(pix), .o_rgb(o_rgb), .o_de(o_de), .o_hs(o_hs), .o_vs(o_vs), .left(), .right(),
        .a_have(a_have), .a_we(a_we), .a_adr(a_adr), .a_dat(a_dat), .a_msk(a_msk), .a_take(a_take), .a_got(a_got),
        .h_go(h_go), .h_we(h_we), .h_cmd(h_cmd), .h_adr(h_adr), .h_dat(h_dat), .h_ack(h_ack), .h_run(h_run), .h_q(h_q));
    ae350_rsp ae (.clk(clk93), .core_clk(clk93), .run(up), .pclk(pclk), .prst(prst), .a_have(a_have), .a_take(a_take), .a_we(a_we), .a_adr(a_adr), .a_dat(a_dat), .a_msk(a_msk), .a_got(a_got), .a_q(x_rdata),
        .h_go(h_go), .h_we(h_we), .h_cmd(h_cmd), .h_adr(h_adr), .h_dat(h_dat), .h_ack(h_ack), .h_run(h_run), .h_q(h_q));
endmodule
`default_nettype wire

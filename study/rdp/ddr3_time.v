// SPDX-License-Identifier: GPL-3.0-or-later
// For player.cpp: when rtl/ddr3/ddr3_ctl.v takes a request and when its answer comes, with a PHY that
// answers as dfi_phy.v does, 15 PCLK after the command. The data is the player's own business.
module ddr3_time (input clk, rst, v, we, input [24:0] a, output r, dv, output [31:0] n_act);
    wire [3:0] en; reg [14:0] sh = 0; always @(posedge clk) sh <= {sh[13:0], |en};
    ddr3_ctl c (.pclk(clk), .rst(rst), .cmd_valid(v), .cmd_ready(r), .cmd_we(we), .cmd_addr(a), .cmd_wdata(256'd0), .cmd_wmask(32'd0), .rdata_valid(dv), .rdata(),
        .dfi_cs_n(), .dfi_ras_n(), .dfi_cas_n(), .dfi_we_n(), .dfi_address(), .dfi_bank(), .dfi_wrdata(), .dfi_wrmask(), .dfi_wrdata_en(), .dfi_rddata_en(en),
        .dfi_rddata(256'd0), .dfi_rddata_valid({4{sh[14]}}), .n_act(n_act), .n_ref());
endmodule

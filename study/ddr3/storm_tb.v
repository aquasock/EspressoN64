// SPDX-License-Identifier: GPL-3.0-or-later
// storm.v on ddr3_ctl.v with a memory that answers as dfi_phy.v does. A read 3 PCLK after another, a write not long before, comes with
// lane 1's third beat as its first (PLANT). Prints what storm.v says, for storm.py; storm_test.sh runs it.
`default_nettype none
`timescale 1ns/1ps
module storm_tb;
    reg pclk = 0, sys = 0, rst = 1, rx = 1; always #6.4 pclk = !pclk; always #10 sys = !sys;
    wire v, rdy, we, rv; wire [24:0] a; wire [255:0] wd, rd; wire [31:0] wm; wire tx, link;
    wire [3:0] cs, ras, cas, wen; wire [59:0] adr; wire [11:0] ba; wire [255:0] dwd; wire [31:0] dwm; reg [255:0] pipe [0:14]; reg [14:0] pv = 0;
    storm #(.LOG(14), .EVERY(150000)) dut (.pclk(pclk), .rst(rst), .sys_clk(sys), .run(!rst), .rx(rx), .tx(tx), .link(link), .x_valid(v), .x_ready(rdy), .x_we(we), .x_addr(a), .x_wdata(wd), .x_wmask(wm),
        .x_rvalid(rv), .x_rdata(rd), .tap({ba[2:0], cs[0] ? 3'd7 : {ras[0], cas[0], wen[0]}}));
    ddr3_ctl ctl (.pclk(pclk), .rst(rst), .cmd_valid(v), .cmd_ready(rdy), .cmd_we(we), .cmd_addr(a), .cmd_wdata(wd), .cmd_wmask(wm), .rdata_valid(rv), .rdata(rd),
        .dfi_cs_n(cs), .dfi_ras_n(ras), .dfi_cas_n(cas), .dfi_we_n(wen), .dfi_address(adr), .dfi_bank(ba), .dfi_wrdata(dwd), .dfi_wrmask(dwm), .dfi_wrdata_en(), .dfi_rddata_en(),
        .dfi_rddata(pipe[14]), .dfi_rddata_valid({4{pv[14]}}), .n_act(), .n_ref());
    reg [255:0] mem [0:262143]; reg [14:0] row [0:7]; reg [17:0] wi; reg w1 = 0; integer i, planted = 0, rd_ago = 99, wr_ago = 99; reg [255:0] q; wire [2:0] c = {ras[0], cas[0], wen[0]};
    wire [17:0] at = {row[ba[2:0]][7:0], ba[2:0], adr[9:3]};
    always @(posedge pclk) begin
        rd_ago = rd_ago + 1; wr_ago = wr_ago + 1; w1 <= 0; pv <= pv << 1; for (i = 14; i > 0; i = i - 1) pipe[i] <= pipe[i-1];
        if (w1) for (i = 0; i < 32; i = i + 1) if (!dwm[i]) mem[wi][8*i +: 8] = dwd[8*i +: 8];
        if (!cs[0]) case (c)
            3'b011: row[ba[2:0]] = adr[14:0];
            3'b100: begin wi <= at; w1 <= 1; wr_ago = 0; end
            3'b101: begin q = mem[at];
`ifdef PLANT
                if (rd_ago == 3 && wr_ago < 12) begin if (q[72 +: 8] != q[8 +: 8]) planted = planted + 1; q[72 +: 8] = q[8 +: 8]; end
`endif
                pipe[0] <= q; pv[0] <= 1; rd_ago = 0; end
            default: ;
        endcase
        if (dut.f_v && dut.cmds[6*dut.BACK +: 3] != 3'b101) begin $display("FAIL  the read is not at BACK"); $finish; end
    end
    // what it says, and what it hands on
    reg [7:0] ch; integer b, lb; initial forever begin @(negedge tx); #300; for (b = 0; b < 8; b = b + 1) begin ch[b] = tx; #200; end if (!tx) $display("FAIL  no stop bit"); $write("%c", ch); end
    wire lv; wire [7:0] ld; reg [31:0] got = 0; uart_rx_2mbaud lr (.clk(sys), .rx(link), .valid(lv), .data(ld)); always @(posedge sys) if (lv) got <= {got[23:0], ld};
    task put(input [7:0] x); begin rx = 0; #200; for (lb = 0; lb < 8; lb = lb + 1) begin rx = x[lb]; #200; end rx = 1; #200; end endtask
    initial begin
        #1000 rst = 0; wait (dut.filled); #100000; put("L"); put(8'h07); put(8'h21); #100000; if (got != 32'haa000721) $display("FAIL  the link got %h", got);
        put("W"); put(4); put(9); put("W"); put(0); put(6); put("W"); put(2); put(31); #20000; if (dut.set_q != 32'h091f0706) $display("FAIL  the registers are %h", dut.set_q);
        #5000000; $display("\nplanted %0d wrong %0d %0d %0d %0d reads %0d", planted, dut.wrong[3], dut.wrong[2], dut.wrong[1], dut.wrong[0], dut.reads); $finish;
    end
endmodule
`default_nettype wire

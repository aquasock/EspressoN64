// SPDX-License-Identifier: GPL-3.0-or-later
// The test core on Gowin's own models of its multipliers; prints what it sends.
`timescale 1ns/1ps
module tb;
    reg clk = 0; always #10 clk = ~clk;
    wire tx; GSR GSR (.GSRI(1'b1));
    dsp_test #(.EVERY(20000)) dut (.sys_clk(clk), .uart_tx(tx));
    reg [7:0] c; integer i;
    always begin
        @(negedge tx); #300;
        for (i = 0; i < 8; i = i + 1) begin c[i] = tx; #200; end
        $write("%c", c);
    end
    initial #1300000 $finish;
endmodule

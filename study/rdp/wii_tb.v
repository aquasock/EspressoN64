// SPDX-License-Identifier: GPL-3.0-or-later
// wii_pad.v with wii_model.v on the port: every button and both sticks, plugged in and out, a missed answer, a slow clock, a port that
// holds its lines low, a controller stopped within a byte, and one that is none.
`timescale 1ns/1ns
module wii_tb;
    reg clk = 0; always #10 clk = !clk;
    reg in = 0, drop = 0, empty = 1, slow = 0, hold = 0; reg [63:0] rep = {32'h7b7c7976, 16'h0000, 16'hffff}; integer bad = 0, i;
    reg [63:0] map = 64'h81C0D264752BF39F; wire cl, dl, ml, here, home; wire [31:0] pad; reg ps = 1; integer sc = 0, clocks = 0;
    wire scl = !(cl || empty || sc != 0), sda = !(dl || ml || empty || hold);
    always @(posedge clk) begin ps <= cl; if (cl && slow) sc <= 600; else if (sc != 0) sc <= sc - 1; end
    reg pc = 1; always @(posedge clk) begin pc <= scl; if (hold && scl && !pc) begin clocks = clocks + 1; if (clocks == 5) hold <= 0; end end
    wii_pad #(.QUARTER(20), .AGAIN(1000), .WAKE(100), .SET(200), .PAUSE(40), .POLL(50)) dut (.clk(clk), .scl_in(scl), .sda_in(sda), .scl_low(cl), .sda_low(dl), .map(map), .pad(pad), .home(home), .here(here));
    wii_model #(.PAUSE(600)) m (.clk(clk), .in(in), .drop(drop), .report(rep), .scl(scl), .sda(sda), .low(ml));
    task look(input [31:0] want, input h, input [40*8-1:0] what); begin if (pad !== want || here !== h) begin bad = bad + 1; $display("FAIL  %0s: %h %b, not %h %b", what, pad, here, want, h); end end endtask
    task some; #400000; endtask                         // four reports and more
    task btn(input integer b, input [31:0] want, input [40*8-1:0] what); reg [15:0] v; begin v = 16'hffff ^ (16'd1 << b); rep[15:0] = {v[7:0], v[15:8]}; some; look(want, 1, what); end endtask
    task st(input [31:0] s, input [31:0] want, input [40*8-1:0] what); begin rep[63:32] = s; some; look(want, 1, what); end endtask
    initial begin
        #1000000 look(0, 0, "an empty port"); empty = 0; #1000000 look(0, 0, "an adapter with nothing");
        in = 1; #2500000 look(0, 1, "at rest");
        btn(12, 32'h80000000, "A"); btn(14, 32'h40000000, "B"); btn(5, 32'h20000000, "L"); btn(10, 32'h20000000, "ZR"); btn(2, 32'h10000000, "+");
        btn(8, 32'h08000000, "up"); btn(6, 32'h04000000, "down"); btn(9, 32'h02000000, "left"); btn(7, 32'h01000000, "right");
        btn(15, 32'h00200000, "ZL"); btn(1, 32'h00100000, "R"); btn(4, 32'h00040000, "-"); btn(13, 32'h00020000, "Y"); btn(11, 32'h00010000, "X"); btn(3, 0, "home"); if (home) begin bad = bad + 1; $display("FAIL  HOME alone"); end
        rep[15:0] = 16'hffff ^ 16'h1800; some; look(32'h00040000, 1, "HOME and -"); if (!home) begin bad = bad + 1; $display("FAIL  HOME and - not seen"); end
        map = 64'hF1C0D264752BF398; btn(0, 32'h00200000, "another map: up is L"); btn(15, 0, "ZL is nothing"); btn(12, 32'h80000000, "A still"); map = 64'h81C0D264752BF39F; if (home) begin bad = bad + 1; $display("FAIL  HOME and - after"); end
        rep[15:0] = 16'hffff;
        st(32'he07c7976, 32'h00005000, "right"); st(32'h167c7976, 32'h0000b000, "left"); st(32'h7b7ce076, 32'h000000b0, "up is minus"); st(32'h7b7c1576, 32'h00000050, "down");
        st(32'h7d7c7776, 0, "nearly at rest"); st(32'hff7cff76, 32'h000050b0, "both, too far"); st(32'h7bf07976, 32'h00010000, "C right"); st(32'h7b107976, 32'h00020000, "C left"); st(32'h7b7c79f0, 32'h00080000, "C up"); st(32'h7b7c7910, 32'h00040000, "C down");
        rep = {32'he07c7976, 16'h0000, 16'hffef}; some; look(32'h80005000, 1, "A and right");
        drop = 1; #150000 drop = 0; look(32'h80005000, 1, "a missed answer changes nothing"); some; look(32'h80005000, 1, "nor after it");
        slow = 1; rep[4] = 1; #6000000 look(32'h00005000, 1, "a slow clock"); slow = 0;
        in = 0; #1500000 look(0, 0, "taken out"); rep = {32'h7b7c7976, 16'h0000, 16'hffef}; in = 1; #2500000 look(32'h80000000, 1, "back, with A held");
        empty = 1; #1500000 look(0, 0, "the adapter taken out"); hold = 1; empty = 0; in = 0; #100 in = 1; #4000000 look(32'h80000000, 1, "a controller stopped within a byte"); if (clocks < 5) begin bad = bad + 1; $display("FAIL  it was not freed"); end
        rep[63:32] = 32'hffffffff; #3000000 look(0, 0, "a report that is none");
        if (bad) $display("WRONG: %0d", bad); else $display("all as they should be"); $finish;
    end
endmodule

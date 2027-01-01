// SPDX-License-Identifier: GPL-3.0-or-later
// A Wii Classic Controller on the dock's USB-A port, by an adapter, as the N64's first: SDA is D+, SCL is D-, about 100 kHz.
// It is woken by 55 to F0 and 00 to FB, set to the report of 8 bytes by 03 to FE and must name itself as a Classic Controller. Each
// read is a write of the register's number, STOP, a pause, and a transfer of its own. The protocol: EspressoTang's records BRD-011 and
// BRD-014, and its fpga/core/rtl/exts_i2c.sv. It may be plugged in at any time. An empty port holds both lines low.
// The left stick is the stick and the right one the C buttons; map has a digit for each of the 16 bits of bytes 7 and 6 of the report,
// bit 0's the lowest: up, left, ZR, X, A, Y, B, ZL are bits 8 to 15, and R, +, HOME, -, L, down, right 1 to 7. The digit is the N64's
// button, 0 to 13 for A B Z start, cross up down left right, L R, C up down left right, or 15 for none. More than one may be the same.
// pad is as n64_sys.v has it: A B Z start, cross up down left right, 0 0 L R, C up down left right, the stick's x, and y with down for plus.
`default_nettype none
module wii_pad #(
    parameter integer QUARTER = 125,                    // clocks in a quarter of a bit: 2.5 us at 50 MHz. What follows is in them
    parameter integer AGAIN = 40000, WAKE = 4000, SET = 8000, PAUSE = 80, POLL = 400
) (
    input  wire        clk,
    input  wire        scl_in, sda_in,
    output reg         scl_low = 1'b0,                  // 1 pulls the line low, else a pull-up raises it
    output reg         sda_low = 1'b0,
    input  wire [63:0] map,
    output reg  [31:0] pad = 32'd0,
    output reg         home = 1'b0,                     // HOME and - are held
    output reg         here = 1'b0
);
    // the lines, each believed when four samples agree
    reg [5:0] cs = 6'd0, ds = 6'd0; reg scl = 1'b0, sda = 1'b0;
    always @(posedge clk) begin
        cs <= {cs[4:0], scl_in}; ds <= {ds[4:0], sda_in};
        if (&cs[5:2] || ~|cs[5:2]) scl <= cs[5];
        if (&ds[5:2] || ~|ds[5:2]) sda <= ds[5];
    end
    reg [7:0] q = 8'd0; reg tick = 1'b0;
    always @(posedge clk) begin tick <= q == QUARTER - 1; q <= q == QUARTER - 1 ? 8'd0 : q + 1'b1; end

    // the steps: three writes, the name, and then the report again and again. FREE lets go of SDA for nine clocks, for one that stopped within a byte
    localparam [2:0] FREE = 0, W1 = 1, W2 = 2, W3 = 3, NAME = 4, NAMED = 5, ASK = 6, TOLD = 7;
    reg  [2:0]  step = FREE;
    wire        rd = step == NAMED || step == TOLD;
    wire [15:0] say = step == W1 ? 16'hf055 : step == W2 ? 16'hfb00 : step == W3 ? 16'hfe03 : step == NAME ? 16'hfa00 : 16'h0000;
    wire [3:0]  last = step == FREE ? 4'd0 : step == NAMED ? 4'd6 : step == TOLD ? 4'd8 : step == NAME || step == ASK ? 4'd1 : 4'd2;
    localparam [3:0] WAIT = 0, S0 = 1, S1 = 2, B0 = 3, B1 = 4, B2 = 5, B3 = 6, P0 = 7, P1 = 8, P2 = 9;
    reg  [3:0]  st = WAIT, bitn = 4'd0, byten = 4'd0;
    reg  [15:0] left = AGAIN; reg [8:0] stuck = 9'd0; reg [2:0] missed = 3'd0; reg bad = 1'b0, d = 1'b0, told = 1'b0, told1 = 1'b0, told2 = 1'b0;
    reg  [63:0] rb = 64'd0;                             // what came, the first byte the highest
    wire [7:0]  now = byten == 0 ? {7'h52, rd} : byten == 1 ? say[15:8] : say[7:0];
    wire        ours = step != FREE && (byten == 0 || !rd);     // a byte that we send
    wire        name_ok = rb[31:16] == 16'ha420 && rb[7:0] == 8'h01;
    always @(posedge clk) begin
        told <= 1'b0;
        if (tick) begin
            stuck <= st == S0 || st == B2 || st == P2 ? stuck + 1'b1 : 9'd0;
            case (st)
                WAIT: if (left != 0) left <= left - 1'b1; else begin bad <= 1'b0; bitn <= 0; byten <= 0; st <= S0; end
                S0: if (scl && (sda || step == FREE)) begin
                        if (step == FREE) begin scl_low <= 1'b1; st <= B0; end else begin sda_low <= 1'b1; st <= S1; end end
                S1: begin scl_low <= 1'b1; st <= B0; end
                B0: begin sda_low <= bitn == 8 ? rd && byten != 0 && byten != last : ours && !now[3'd7 - bitn[2:0]]; st <= B1; end
                B1: begin scl_low <= 1'b0; st <= B2; end
                B2: if (scl) begin d <= sda; st <= B3; end          // it may hold the clock back
                B3: begin
                    scl_low <= 1'b1; st <= B0; bitn <= bitn + 1'b1;
                    if (bitn != 8 && rd && byten != 0) rb <= {rb[62:0], d};
                    if (bitn == 8) begin
                        bitn <= 0; byten <= byten + 1'b1;
                        if (ours && d) bad <= 1'b1;
                        if ((ours && d) || byten == last) st <= P0;
                    end
                end
                P0: begin sda_low <= 1'b1; st <= P1; end
                P1: begin scl_low <= 1'b0; st <= P2; end
                P2: if (scl) begin
                    sda_low <= 1'b0; st <= WAIT; left <= PAUSE;
                    if (bad || (step == NAMED && !name_ok) || (step == TOLD && &rb[63:32])) begin
                        // a report that fails is asked for again; after a few it is gone
                        missed <= missed + 1'b1;
                        if (step >= ASK && missed != 3'd7) begin step <= ASK; left <= POLL; end
                        else begin step <= FREE; left <= AGAIN; here <= 1'b0; end
                    end else case (step)
                        W1: begin step <= W2; left <= WAKE; end
                        W2: begin step <= W3; left <= SET; end
                        W3: begin step <= NAME; left <= SET; end
                        NAMED: begin step <= ASK; missed <= 0; end
                        TOLD: begin step <= ASK; left <= POLL; told <= 1'b1; missed <= 0; end
                        default: step <= step + 1'b1;
                    endcase
                end
                default: st <= WAIT;
            endcase
            if (&stuck) begin scl_low <= 1'b0; sda_low <= 1'b0; st <= WAIT; left <= AGAIN; step <= FREE; here <= 1'b0; end
        end
        if (told2) here <= 1'b1;
    end

    // the sticks: how far from where the first report had them, 3 for nothing, and 90 of about 100 is the N64's 80
    reg  [7:0]  mx = 8'd128, my = 8'd128;
    wire [7:0]  lx = rb[63:56], rx = rb[55:48], ly = rb[47:40], ry = rb[39:32];
    wire [15:0] h = ~{rb[7:0], rb[15:8]};               // held: byte 7, byte 6
    function [7:0] mid(input [7:0] v); mid = v >= 8'd104 && v <= 8'd152 ? v : 8'd128; endfunction
    function [7:0] stick(input signed [8:0] off); reg [7:0] m; begin
        m = off < 0 ? -off : off; m = m < 3 ? 8'd0 : m - 8'd3; m = m - (m >> 4) - (m >> 6); if (m > 80) m = 8'd80; stick = off < 0 ? -m : m; end endfunction
    reg signed [8:0] ox = 9'd0, oy = 9'd0;
    reg  [4:0]  k = 5'd16; reg [63:0] m = 64'd0; reg [15:0] hs = 16'd0; reg [13:0] b = 14'd0; reg ready = 1'b0;
    always @(posedge clk) begin
        told1 <= told; told2 <= told1;
        if (told && !here) begin mx <= mid(lx); my <= mid(ly); end
        ox <= $signed({1'b0, lx}) - $signed({1'b0, mx}); oy <= $signed({1'b0, my}) - $signed({1'b0, ly});
        // one button after another, a clock each, and then all of them at once
        if (told2) begin k <= 5'd0; m <= map; hs <= h; b <= {rx >= 8'd172, rx <= 8'd72, ry <= 8'd72, ry >= 8'd172, 10'd0}; end
        else if (!k[4]) begin k <= k + 1'b1; m <= m >> 4; hs <= hs >> 1; if (hs[0]) b <= b | 16'd1 << m[3:0]; end
        // reversed: b's bit 0 is A
        if (k == 5'd15) ready <= 1'b1; else if (ready) begin
            ready <= 1'b0; home <= h[3] && h[4];
            pad <= {b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], 2'b00, b[8], b[9], b[10], b[11], b[12], b[13], stick(ox), stick(oy)};
        end else if (!here) begin pad <= 32'd0; home <= 1'b0; end
    end
endmodule
`default_nettype wire

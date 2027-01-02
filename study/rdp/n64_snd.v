// SPDX-License-Identifier: GPL-3.0-or-later
// The console's sound at 48,000 samples a second, for the HDMI port. A game sets its own rate, 22 to 48 kHz; each sample
// going out lies on the straight line between the two of the game's around it, one of the game's samples late.
`default_nettype none
module n64_snd (
    input  wire         clk, tick, input wire [15:0] l, r,      // the game's: new with tick
    input  wire         pix,                                    // 25 MHz, or with HD 74.25
    output reg  [15:0]  left = 16'd0, output reg [15:0] right = 16'd0, output reg snd = 1'b0      // snd: they are new
);
    // ---- pix: 48,000 of 25,000,000 is 6 of 3125, of 74,250,000 8 of 12375; the last answer goes out and the next is asked for
`ifdef HD
    localparam [13:0] STEP = 14'd8, ALL = 14'd12375;
`else
    localparam [13:0] STEP = 14'd6, ALL = 14'd3125;
`endif
    reg  [13:0] ph = 14'd0;
    reg         ask = 1'b0;
    reg  [15:0] al = 16'd0, ar = 16'd0;                         // still long before they are taken
    always @(posedge pix) begin
        snd <= ph >= ALL - STEP; ph <= ph >= ALL - STEP ? ph - (ALL - STEP) : ph + STEP;
        if (ph >= ALL - STEP) begin ask <= !ask; left <= al; right <= ar; end
    end
    // ---- clk: how far between two of the game's, of how much
    reg  [15:0] l0 = 16'd0, l1 = 16'd0, r0 = 16'd0, r1 = 16'd0;
    reg  [14:0] t = 15'd0, period = 15'h7fff;
    (* async_reg = "true" *) reg [2:0] as = 3'd0;
    reg  [14:0] rem = 15'd0, per = 15'd1;
    reg  [15:0] bl = 16'd0, br = 16'd0;
    reg signed [16:0] dl = 17'd0, dr = 17'd0;
    reg signed [28:0] sl = 29'd0, sr = 29'd0;                   // the way so far, in 4096ths
    reg  [3:0]  n = 4'd0;
    reg         q = 1'b0, late = 1'b0;                          // late: the game's next is not there in time
    wire [15:0] two = {rem, 1'b0}, less = two - {1'b0, per};
    wire        bit_ = late || two >= {1'b0, per};
    wire signed [28:0] nl = (sl <<< 1) + (q ? dl : 17'sd0), nr = (sr <<< 1) + (q ? dr : 17'sd0);
    always @(posedge clk) begin
        as <= {as[1:0], ask};
        if (tick) begin l0 <= l1; l1 <= l; r0 <= r1; r1 <= r; period <= t + 1'b1; t <= 15'd0; end
        else if (!(&t)) t <= t + 1'b1;
        // rem / per, twelve bits from the top, and each bit's share of the way a clock behind
        if (as[2] != as[1]) begin
            rem <= t; per <= period; late <= t >= period; n <= 4'd14; q <= 1'b0; sl <= 29'd0; sr <= 29'd0;
            bl <= l0; br <= r0; dl <= $signed(l1) - $signed(l0); dr <= $signed(r1) - $signed(r0);
        end else if (n != 4'd0) begin
            n <= n - 1'b1; rem <= bit_ ? less[14:0] : two[14:0]; q <= bit_;
            if (n >= 4'd2) begin sl <= nl; sr <= nr; end
            else begin al <= bl + sl[27:12]; ar <= br + sr[27:12]; end
        end
    end
endmodule
`default_nettype wire

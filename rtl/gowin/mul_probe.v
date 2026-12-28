// SPDX-License-Identifier: GPL-3.0-or-later
// The multipliers as the console uses them, with inputs tied to a constant or to a
// sign, against shifts and adds. bad[k] stays set once shape k was wrong; n counts.
//   0 u16 x 100    1 s16 x s16    2 u26 x u32    3 s27 x s36    4 u16 x u16    5 s33 x s17
`default_nettype none
module mul_probe (input wire clk, output reg [5:0] bad = 6'd0, output reg [15:0] n = 16'd0);
    reg [63:0] s = 64'h9e3779b97f4a7c15;
    reg [26:0] a = 27'd0; reg [35:0] b = 36'd0;
    reg [6:0]  t = 7'd0;                                // the product is looked at 64 clocks on
    wire [62:0] p [0:5];
    assign p[0] = {39'd0, {8'd0, a[15:0]} * 24'd100};
    assign p[1] = $signed(a[15:0]) * $signed(b[15:0]);
    assign p[2] = {31'd0, a[25:0]} * {26'd0, b[31:0]};
    assign p[3] = $signed(a) * $signed(b);
    assign p[4] = {16'd0, a[15:0]} * {16'd0, b[15:0]};
    assign p[5] = $signed(b[32:0]) * $signed(a[16:0]);
    genvar k;
    generate for (k = 0; k < 6; k = k + 1) begin : c
        // both as 63 bits, signed or not, the reference a bit of y a clock
        wire [62:0] x = k == 0 ? {47'd0, a[15:0]} : k == 1 ? {{47{a[15]}}, a[15:0]} : k == 2 ? {37'd0, a[25:0]} :
                        k == 3 ? {{36{a[26]}}, a} : k == 4 ? {47'd0, a[15:0]} : {{46{a[16]}}, a[16:0]};
        wire [62:0] y = k == 0 ? 63'd100 : k == 1 ? {{47{b[15]}}, b[15:0]} : k == 2 ? {31'd0, b[31:0]} :
                        k == 3 ? {{27{b[35]}}, b} : k == 4 ? {47'd0, b[15:0]} : {{30{b[32]}}, b[32:0]};
        reg [62:0] r = 63'd0, xs = 63'd0, ys = 63'd0, q = 63'd0;
        always @(posedge clk) begin
            if (t == 7'd1) begin r <= 63'd0; xs <= x; ys <= y; end
            else begin if (ys[0]) r <= r + xs; xs <= xs << 1; ys <= ys >> 1; end
            q <= p[k];
            if (t == 7'd100 && q != r) bad[k] <= 1'b1;
        end
    end endgenerate
    always @(posedge clk) begin
        s <= {s[62:0], s[63] ^ s[62] ^ s[60] ^ s[59]};
        t <= t + 1'b1;
        if (t == 7'd0) begin a <= s[26:0]; b <= s[63:28]; end
        if (t == 7'd100 && n != 16'hffff) n <= n + 1'b1;
    end
endmodule
`default_nettype wire

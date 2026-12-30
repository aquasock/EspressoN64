// SPDX-License-Identifier: GPL-3.0-or-later
// HI, LO, the multiplier and the divider. An operation starts in M1, before it is known to count: `ok` says that
// it does, `ab` that it does not, and nothing is written before. 16 bits of a product a clock, one of a quotient.
`default_nettype none
module md (
    input  wire clk, rst, go, input wire [3:0] op,      // the instruction's: mul/div, 64 bits, divide, unsigned; or 1 MTHI, 3 MTLO
    input  wire [63:0] a, b, input wire ok, ab,
    output wire busy, output reg [63:0] hi, lo
);
    localparam IDLE = 0, ABS = 1, RUN = 2, WLO = 3, WHI = 4;
    reg  [2:0]  st; reg [6:0] n; reg known; reg [3:0] o; reg an, bn;
    reg  [63:0] q; reg [80:0] p; reg [63:0] d;          // a, then the low half or the quotient; the high half or the rest; b
    assign      busy = st != IDLE;
    wire        dw = o[2], dv = o[1];
    // the product of 16 bits of a and all of b
    wire [15:0] d16 = pv ? q[31:16] : q[15:0];          // q moves a clock after the product that makes room
    wire [16:0] dg = {an && n == 0, d16};
    reg  [49:0] p0; reg [49:0] p1; reg pv;
    wire signed [16:0] sdg = dg; wire signed [33:0] b0 = {1'b0, d[32:0]}; wire signed [33:0] b1 = {{3{bn}}, d[63:33]};
    wire signed [50:0] m0 = sdg * b0, m1 = sdg * b1;
    wire [80:0] row = {{31{p0[49]}}, p0} + {p1[47:0], 33'd0};
    // the quotient: d taken from the rest, or added when it is below zero
    wire [64:0] sh = {p[63:0], q[63]};
    wire [65:0] tr = // its top bit: too much
                     {1'b0, sh} + (bn ? {2'b11, d} : {2'b11, ~d}) + {65'd0, !bn};
    // one adder turns signs: a's before, the quotient's and the rest's after
    // (what it is given is settled a clock before)
    reg         s_hi, s_up, nx;
    wire [63:0] src = s_hi ? p[63:0] : s_up ? {32'd0, q[63:32]} : q;
    wire [63:0] fx = (src ^ {64{nx}}) + {63'd0, nx};
    wire [63:0] wd = o[3] && !dw ? {{32{fx[31]}}, fx[31:0]} : fx;
    wire        sa = !op[0] && (op[2] ? a[63] : a[31]), sb = !op[0] && (op[2] ? b[63] : b[31]);
    always @(posedge clk) begin
        pv <= st == RUN && !dv; p0 <= m0[49:0]; p1 <= m1[49:0];
        if (st == RUN) n <= n - 7'd1;
        known <= known || ok;
        case (st)
        IDLE: if (go) begin
            st <= !op[3] ? (op[1] ? WLO : WHI) : op[1] ? ABS : RUN; o <= op; an <= op[3] && sa; bn <= op[3] && sb; known <= ok;
            q <= op[3] && !op[2] ? {{32{sa}}, a[31:0]} : a; d <= op[2] ? b : {{32{sb}}, b[31:0]}; p <= {17'd0, a};
            n <= op[1] ? 7'd0 : op[2] ? 7'd3 : 7'd1;
            if (op[3]) p <= 81'd0;
            s_hi <= !op[3] && !op[1]; s_up <= 1'b0; nx <= op[3] && op[1] && sa;
        end
        ABS: begin st <= RUN; q <= dw ? fx : {fx[31:0], 32'd0}; n <= dw ? 7'd63 : 7'd31; end
        RUN: begin
            if (dv) begin q <= {q[62:0], !tr[65]}; p <= tr[65] ? {16'd0, sh} : {17'd0, tr[63:0]}; end
            if (n == 0) st <= WLO;
            s_hi <= 1'b0; s_up <= !dw && !dv; nx <= dv && (an ^ bn);
        end
        WLO: if (known || ok) begin if (!pv) begin lo <= wd; st <= o[3] ? WHI : IDLE; s_hi <= 1'b1; s_up <= 1'b0; nx <= dv && o[3] && an; end end
        WHI: if (known || ok) begin hi <= wd; st <= IDLE; end
        default: ;
        endcase
        if (pv) begin p <= {{16{nxt[80]}}, nxt[80:16]}; q <= {nxt[15:0], q[63:16]}; end
        if (rst || (ab && !known && !ok && st != IDLE)) begin st <= IDLE; pv <= 1'b0; end
    end
    wire [80:0] nxt = p + row;
endmodule
`default_nettype wire

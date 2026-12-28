// SPDX-License-Identifier: GPL-3.0-or-later
// Does the open flow's configuration of the GW5AST-138's DSP blocks multiply?
//
// Multipliers of every kind, on 128 of the 298 sites (another seed, other sites), get the same signed operands,
// and each is compared with a product made by shifting and adding, which uses no
// DSP. Four of the 27x36 kind, one for each way of registering it, are also
// timed: the clock edges from new operands until the product is right.
// One more channel is compared with a wrong product, so a checker that sees
// nothing cannot pass. A line goes out of the UART eight times a second:
//
//   N64DSP <hex of `line` below>\r\n        5,000,000 baud, 8N1
`default_nettype none
module dsp_test #(
    parameter integer N36 = 30,        // MULT27X36, two sites each
    parameter integer N18 = 60,         // MULTALU27X18, one site each
    parameter integer N2  = 4,          // MULTADDALU12X12, one site each
    parameter integer N12 = 8,          // MULT12X12, half a site each
    parameter integer EVERY = 6_250_000
) (
    input  wire sys_clk,                // 50 MHz
    output reg  uart_tx
);
    localparam integer NALL = N36 + N18 + N2 + N12;
    initial uart_tx = 1'b1;

    reg [7:0] por = 8'd0;
    wire      rst = !por[7];
    always @(posedge sys_clk) if (rst) por <= por + 1'b1;

    // ---- operands: a 64-bit Galois LFSR, stepped once a clock
    reg [63:0] lfsr = 64'h1;
    always @(posedge sys_clk)
        lfsr <= rst ? 64'h1234_5678_9abc_def1
                    : {1'b0, lfsr[63:1]} ^ (lfsr[0] ? 64'hd800_0000_0000_0000 : 64'd0);

    // ---- one round: 0 choose, 1..36 make the products, 40 hand over, 60 compare
    reg  [6:0]  step;
    reg  [26:0] na, a;
    reg  [35:0] nb, b;
    wire [62:0] want36;
    wire [47:0] want18, want2;
    wire [23:0] want12;
    reg  [62:0] r36;
    reg  [47:0] r18, r2;
    reg  [23:0] r12;
    wire        begin_mul = step == 7'd1;
    wire        hand_over = step == 7'd40;
    wire        compare   = step == 7'd60;
    reg  [31:0] rounds;
    // Every eighth round takes operands from the ends of their ranges.
    wire [26:0] edge_a = lfsr[1:0] == 0 ? 27'h4000000 : lfsr[1:0] == 1 ? 27'h3ffffff
                       : lfsr[1:0] == 2 ? 27'h7ffffff : 27'h0000001;
    wire [35:0] edge_b = lfsr[3:2] == 0 ? 36'h800000000 : lfsr[3:2] == 1 ? 36'h7ffffffff
                       : lfsr[3:2] == 2 ? 36'hfffffffff : 36'h000020000;
    always @(posedge sys_clk)
        if (rst) begin
            step <= 7'd0; na <= 27'd0; nb <= 36'd0; a <= 27'd0; b <= 36'd0;
            r36 <= 63'd0; r18 <= 48'd0; r2 <= 48'd0; r12 <= 24'd0;
            rounds <= 32'd0;
        end else begin
            step <= step == 7'd63 ? 7'd0 : step + 1'b1;
            if (step == 7'd0) begin
                na <= rounds[2:0] == 3'd7 ? edge_a : lfsr[26:0];
                nb <= rounds[2:0] == 3'd7 ? edge_b : lfsr[62:27];
            end
            if (hand_over) begin
                a <= na; b <= nb;
                r36 <= want36; r18 <= want18; r2 <= want2; r12 <= want12;
            end
            if (compare) rounds <= rounds + 1'b1;
        end

    slow_mul #(27, 36) m36 (.clk(sys_clk), .go(begin_mul), .a(na), .b(nb), .p(want36));
    wire [44:0] w18;
    slow_mul #(27, 18) m18 (.clk(sys_clk), .go(begin_mul), .a(na), .b(nb[17:0]), .p(w18));
    assign want18 = {{3{w18[44]}}, w18};
    slow_mul #(12, 12) m12 (.clk(sys_clk), .go(begin_mul), .a(na[11:0]), .b(nb[11:0]), .p(want12));
    wire [23:0] w12b;
    slow_mul #(12, 12) m2b (.clk(sys_clk), .go(begin_mul), .a(na[26:15]), .b(nb[35:24]), .p(w12b));
    assign want2 = {{24{want12[23]}}, want12} + {{24{w12b[23]}}, w12b};

    // ---- the multipliers under test
    reg  [NALL:0]   bad;                // sticky; the last is the one made to fail
    wire [NALL-1:0] now;
    wire [62:0]     p36 [0:N36-1];
    wire [47:0]     p18 [0:N18-1];
    wire [47:0]     p2  [0:N2-1];
    wire [23:0]     p12 [0:N12-1];
    genvar i;
    generate
        for (i = 0; i < N36; i = i + 1) begin : g36
            // Which registers are in use: none, the inputs', the output's, all.
            localparam integer K = i % 4;
            MULT27X36 #(
                .AREG_CLK(K[0] ? "CLK0" : "BYPASS"), .BREG_CLK(K[0] ? "CLK0" : "BYPASS"),
                .PREG_CLK(K == 3 ? "CLK0" : "BYPASS"),
                .OREG_CLK(K[1] ? "CLK0" : "BYPASS")
            ) u (.DOUT(p36[i]), .A(a), .B(b), .D(26'd0), .CLK({1'b0, sys_clk}),
                 .CE(2'b11), .RESET(2'b00), .PSEL(1'b0), .PADDSUB(1'b0));
            assign now[i] = p36[i] != r36;
        end
        for (i = 0; i < N18; i = i + 1) begin : g18
            MULTALU27X18 #(
                .AREG_CLK("CLK0"), .BREG_CLK("CLK0"), .OREG_CLK("CLK0"), .C_SEL(1'b0)
            ) u (.DOUT(p18[i]), .CASO(), .SOA(), .A(a), .SIA(27'd0), .B(b[17:0]), .C(48'd0),
                 .D(26'd0), .CASI(48'd0), .ACCSEL(1'b0), .PSEL(1'b0), .ASEL(1'b0),
                 .PADDSUB(1'b0), .CSEL(1'b0), .CASISEL(1'b0), .ADDSUB(2'b00),
                 .CLK({1'b0, sys_clk}), .CE(2'b11), .RESET(2'b00));
            assign now[N36 + i] = p18[i] != r18;
        end
        for (i = 0; i < N2; i = i + 1) begin : g2
            MULTADDALU12X12 #(
                .A0REG_CLK("CLK0"), .B0REG_CLK("CLK0"), .A1REG_CLK("CLK0"), .B1REG_CLK("CLK0"),
                .OREG_CLK("CLK0")
            ) u (.DOUT(p2[i]), .CASO(), .A0(a[11:0]), .B0(b[11:0]), .A1(a[26:15]), .B1(b[35:24]),
                 .CASI(48'd0), .ACCSEL(1'b0), .CASISEL(1'b0), .ADDSUB(2'b00),
                 .CLK({1'b0, sys_clk}), .CE(2'b11), .RESET(2'b00));
            assign now[N36 + N18 + i] = p2[i] != r2;
        end
        for (i = 0; i < N12; i = i + 1) begin : g12
            MULT12X12 #(.AREG_CLK("CLK0"), .BREG_CLK("CLK0"), .OREG_CLK("CLK0"))
              u (.DOUT(p12[i]), .A(a[11:0]), .B(b[11:0]), .CLK({1'b0, sys_clk}),
                 .CE(2'b11), .RESET(2'b00));
            assign now[N36 + N18 + N2 + i] = p12[i] != r12;
        end
    endgenerate
    always @(posedge sys_clk)
        if (rst) bad <= {(NALL + 1){1'b0}};
        else if (compare) bad <= bad | {p36[0] != (r36 ^ 63'd1), now};

    // ---- how long the first of each registering takes: the most ever seen,
    // 15 for never
    reg [15:0] late;
    reg [3:0]  since;
    reg [3:0]  hit;
    integer k;
    always @(posedge sys_clk)
        if (rst) begin
            late <= 16'd0; since <= 4'd0; hit <= 4'd0;
        end else if (hand_over) begin
            since <= 4'd0; hit <= 4'd0;
        end else if (step > 7'd40 && step < 7'd57) begin
            since <= since + 1'b1;
            for (k = 0; k < 4; k = k + 1)
                if (!hit[k] && (!now[k] || &since)) begin
                    hit[k] <= 1'b1;
                    if (since > late[4*k+:4]) late[4*k+:4] <= since;
                end
        end

    // ---- what one of each kind made, for looking at
    localparam integer W = 1 + 27 + 36 + 63*2 + 48*4 + 24*2 + 16 + 32 + NALL + 1;
    localparam integer L = (W + 3) / 4;
    localparam integer LEN = 7 + L + 2;
    reg [W-1:0] line;
    reg [L*4-1:0] out;
    reg [22:0]  wait_;
    reg         due, busy;
    reg [8:0]   at;
    reg [3:0]   bitn, div;
    reg [7:0]   ch;
    wire [55:0] head = "N64DSP ";
    wire [3:0]  nib = out[L*4-1-:4];
    always @* begin
        if (at < 9'd7) ch = head[8*(6 - at[2:0])+:8];
        else if (at == LEN - 2) ch = 8'h0d;
        else if (at == LEN - 1) ch = 8'h0a;
        else ch = nib < 4'd10 ? {4'h3, nib} : 8'h57 + {4'h0, nib};
    end
    always @(posedge sys_clk)
        if (rst) begin
            wait_ <= 23'd0; due <= 1'b0; busy <= 1'b0; at <= 9'd0; bitn <= 4'd0; div <= 4'd0;
            uart_tx <= 1'b1; out <= {(L*4){1'b0}}; line <= {W{1'b0}};
        end else begin
            if (compare) line <= {1'b1, a, b, r36, p36[0], r18, p18[0], r2, p2[0], r12, p12[0],
                                  late, rounds, bad};
            wait_ <= wait_ == EVERY - 1 ? 23'd0 : wait_ + 1'b1;
            if (wait_ == EVERY - 1) due <= 1'b1;
            if (!busy) begin
                if (due && step == 7'd0) begin
                    out <= {{(L*4-W){1'b0}}, line};
                    busy <= 1'b1; due <= 1'b0; at <= 9'd0; bitn <= 4'd0; div <= 4'd0;
                end
            end else begin
                div <= div == 4'd9 ? 4'd0 : div + 1'b1;     // 5 Mbaud
                if (div == 4'd0) uart_tx <= bitn == 4'd0 ? 1'b0 : bitn < 4'd9 ? ch[bitn - 1] : 1'b1;
                if (div == 4'd9) begin
                    bitn <= bitn == 4'd9 ? 4'd0 : bitn + 1'b1;
                    if (bitn == 4'd9) begin
                        at <= at + 1'b1;
                        if (at >= 9'd7) out <= out << 4;
                        if (at == LEN - 1) busy <= 1'b0;
                    end
                end
            end
        end
endmodule
`default_nettype wire

// SPDX-License-Identifier: GPL-3.0-or-later
`default_nettype none
// Signed A x B by adding A once for each bit of B: B clocks after `go`, held.
module slow_mul #(parameter integer A = 27, parameter integer B = 36) (
    input  wire clk, go,
    input  wire signed [A-1:0] a,
    input  wire [B-1:0] b,
    output reg  signed [A+B-1:0] p
);
    reg signed [A+B-1:0] add;
    reg [B-1:0] left;
    reg [6:0]   n;
    initial n = 7'd0;
    always @(posedge clk)
        if (go) begin
            p <= {(A+B){1'b0}}; add <= {{B{a[A-1]}}, a}; left <= b; n <= B;
        end else if (n != 7'd0) begin
            // The last bit of a two's complement number counts negative.
            if (left[0]) p <= n == 7'd1 ? p - add : p + add;
            add <= add <<< 1; left <= left >> 1; n <= n - 1'b1;
        end
endmodule
`default_nettype wire

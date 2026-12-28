// SPDX-License-Identifier: GPL-3.0-or-later
// The DDR3's training in text, 5 Mbaud, five times a second until `quiet`:
// "DDR3 " and N digits of hex, as top.v and wr_core's auto_state put them together.
`default_nettype none
module ddr3_say #(parameter integer BAUD_DIV = 10, parameter integer EVERY = 10_000_000, parameter integer N = 176) (
    input wire clk, input wire quiet, input wire [4*N-1:0] what, output wire tx);
    function [7:0] hex(input [3:0] n); hex = n < 4'd10 ? 8'h30 + n : 8'h57 + n; endfunction
    reg [23:0]  t = 24'd0;
    reg [4*N-1:0] v = 0;
    reg [7:0]   at = 8'd255;                            // 255 none
    reg [3:0]   bits = 4'd0, div = 4'd0;
    reg [9:0]   sh = 10'h3ff;
    reg [7:0]   ch;
    assign tx = sh[0];
    always @(*) case (at)
        8'd0, 8'd1: ch = "D";
        8'd2: ch = "R"; 8'd3: ch = "3"; 8'd4: ch = " ";
        N + 5: ch = 8'd13; N + 6: ch = 8'd10;
        default: ch = hex(v[4*N-1 -: 4]);
    endcase
    always @(posedge clk) begin
        t <= t == EVERY - 1 ? 24'd0 : t + 1'b1;
        if (bits != 4'd0) begin
            div <= div == BAUD_DIV - 1 ? 4'd0 : div + 1'b1;
            if (div == BAUD_DIV - 1) begin sh <= {1'b1, sh[9:1]}; bits <= bits - 1'b1; end
        end else if (at != 8'd255) begin
            sh <= {1'b1, ch, 1'b0}; bits <= 4'd10;
            at <= at == N + 6 ? 8'd255 : at + 1'b1;
            if (at >= 8'd5 && at < N + 5) v <= v << 4;
        end else if (t == 24'd0 && !quiet) begin
            v <= what; at <= 8'd0;
        end
    end
endmodule
`default_nettype wire

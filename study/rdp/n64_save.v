// SPDX-License-Identifier: GPL-3.0-or-later
// What the cartridge saves, over the serial port: the other side of MiSTer's savemem.vhd, which moves it in blocks of 512 bytes
// between here and the PIF's EEPROM or, for SRAM and Flash, the DDR3.
// In, while the console is in reset: '>' asks for a block, its 512 bytes and the sum of them, 16 bits, low byte first; '!' asks for
// the same again, if the sum is wrong or half a second brings nothing within a block.
// Out, while the game runs: '<', a block and its sum. '+' is answered by the next one, '-' by the same again.
`default_nettype none
module n64_save #(parameter integer SILENT = 25_000_000) (
    input  wire        clk,                             // the serial port's
    input  wire [2:0]  kind,                            // savemem's SAVETYPE, which stands still: EEPROM 512 bytes, 2 KB; SRAM 32, 96; Flash 128
    input  wire        go_in, go_out,
    input  wire        got, input wire [7:0] byte_in,
    output reg         have = 1'b0, output reg [7:0] byte_out = 8'd0, input wire take,
    output wire        busy,
    output reg         done = 1'b0,                     // and savemem has done its part
    // savemem's, on its own clock
    input  wire        clk1x,
    output reg         load = 1'b0, output reg save = 1'b0, output reg ack = 1'b0, output reg write = 1'b0,
    output reg  [7:0]  addr = 8'd0, output reg [15:0] data = 16'd0,
    input  wire        rd, wr, input wire [15:0] q
);
    localparam [2:0] IDLE = 0, WAIT = 1, FIRST = 2, MOVE = 3, SUM = 4, ANSWER = 5, CLOSE = 6, LAST = 7;
    reg  [2:0]  st = IDLE;
    reg         out = 1'b0, in_t = 1'b0, out_t = 1'b0, w_t = 1'b0, a = 1'b0;
    reg  [8:0]  left = 9'd0;                            // blocks
    reg  [9:0]  n = 10'd0;
    reg  [15:0] sum = 16'd0;
    reg  [7:0]  low = 8'd0;
    reg  [24:0] rest = 25'd0;                           // ticks since something happened
    (* async_reg = "true" *) reg [1:0] r_s = 2'd0;
    assign busy = st != IDLE;
    always @(posedge clk) begin
        r_s <= {r_s[0], rd | wr};
        done <= 1'b0;
        rest <= rest + 1'b1;
        if (take) have <= 1'b0;
        case (st)
            IDLE: if (go_in || go_out) begin
                out <= go_out; if (go_out) out_t <= ~out_t; else in_t <= ~in_t;
                left <= kind == 3'd1 ? 9'd1 : kind == 3'd2 ? 9'd4 : kind == 3'd3 ? 9'd64 : kind == 3'd4 ? 9'd192 : 9'd256;
                st <= WAIT; rest <= 0;
            end
            WAIT: if (r_s[1]) begin a <= 1'b1; st <= FIRST; rest <= 0; end
            FIRST: if (rest[6]) begin have <= 1'b1; byte_out <= out ? "<" : ">"; n <= 0; sum <= 0; rest <= 0; st <= MOVE; end
            MOVE: if (out) begin
                // the word has stood for a byte's time and more when it is read
                if (have) rest <= 0;
                else if (rest[5]) begin
                    have <= 1'b1; n <= n + 1'b1; rest <= 0;
                    if (!n[9]) begin byte_out <= n[0] ? q[15:8] : q[7:0]; sum <= sum + (n[0] ? q[15:8] : q[7:0]); if (n[0]) addr <= addr + 1'b1; end
                    else begin byte_out <= n[0] ? sum[15:8] : sum[7:0]; if (n[0]) st <= ANSWER; end
                end
            end else if (got) begin
                n <= n + 1'b1; rest <= 0;
                if (!n[9]) begin
                    sum <= sum + byte_in;
                    if (n[0]) begin data <= {byte_in, low}; addr <= n[8:1]; w_t <= ~w_t; end else low <= byte_in;
                end else if (n[0]) begin low <= byte_in == sum[15:8] && low == sum[7:0]; st <= SUM; end
                else low <= byte_in;
            end else if (n != 0 && rest == SILENT) begin low <= 8'd0; st <= SUM; end
            SUM: if (low[0]) begin st <= CLOSE; rest <= 0; end
                 else begin have <= 1'b1; byte_out <= "!"; n <= 0; sum <= 0; rest <= 0; st <= MOVE; end
            ANSWER: if (got) begin
                if (byte_in == "+") begin st <= CLOSE; rest <= 0; end
                else if (byte_in == "-") begin rest <= 0; st <= FIRST; end
            end
            CLOSE: if (rest[6]) begin
                a <= 1'b0;
                if (rest[8]) begin left <= left - 1'b1; st <= left == 1 ? LAST : WAIT; rest <= 0; end
            end
            LAST: if (rest[16]) begin done <= 1'b1; st <= IDLE; end       // a millisecond; the last block takes savemem a fifth of it
        endcase
        if (st == WAIT) addr <= 8'd0;
    end
    (* async_reg = "true" *) reg [2:0] i_s = 3'd0, o_s = 3'd0, w_s = 3'd0;
    (* async_reg = "true" *) reg a_s = 1'b0;
    always @(posedge clk1x) begin
        i_s <= {i_s[1:0], in_t}; o_s <= {o_s[1:0], out_t}; w_s <= {w_s[1:0], w_t}; a_s <= a; ack <= a_s;
        load <= i_s[2] != i_s[1]; save <= o_s[2] != o_s[1]; write <= w_s[2] != w_s[1];
    end
endmodule
`default_nettype wire

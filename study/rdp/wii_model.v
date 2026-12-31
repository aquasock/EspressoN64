// SPDX-License-Identifier: GPL-3.0-or-later
// For simulation: a Wii Classic Controller as wii_pad.v meets it. It answers only ff until it is woken, after a repeated START or
// without the pause between a register's number and the read, and another report until it is set to the one of 8 bytes.
`default_nettype none
module wii_model #(parameter integer PAUSE = 5000) (
    input wire clk, in, drop,                           // in: plugged in; drop: it does not acknowledge
    input wire [63:0] report,                           // the first byte the highest
    input wire scl, sda, output reg low = 1'b0);
    reg p = 1, pd = 1, act = 0, dead = 0, rep = 0, tx = 0, key = 0, woke = 0, f3 = 0; reg [3:0] n = 0, byten = 0; reg [7:0] sh = 0, ptr = 0, o = 0; integer gap = 0;
    wire [47:0] id = 48'h0100a4200301;
    wire [7:0] ok = !woke || rep || gap < PAUSE ? 8'hff : ptr >= 8'hfa ? id[8 * (8'hff - ptr) +: 8] : ptr > 7 ? 8'h00 : f3 ? report[8 * (7 - ptr) +: 8] : 8'haa;
    always @(posedge clk) begin
        p <= scl; pd <= sda; if (!act) gap <= gap + 1;
        if (!in) begin low <= 0; act <= 0; woke <= 0; key <= 0; f3 <= 0; tx <= 0; end
        else if (p && scl && pd && !sda) begin rep <= act; act <= 1; dead <= 0; n <= 0; byten <= 0; low <= 0; tx <= 0; end
        else if (p && scl && !pd && sda) begin act <= 0; low <= 0; tx <= 0; if (act) gap <= 0; end
        else if (act && !dead && !p && scl) begin sh <= {sh[6:0], sda}; n <= n + 1; end
        else if (act && !dead && p && !scl) begin
            if (n == 8) begin
                low <= 0;
                if (!tx) begin
                    if (byten == 0 && (sh[7:1] != 7'h52 || drop)) dead <= 1; else low <= 1;
                    if (byten == 1) ptr <= sh;
                    if (byten == 2) begin ptr <= ptr + 1; if (ptr == 8'hf0 && sh == 8'h55) key <= 1; if (ptr == 8'hfb && sh == 0 && key) woke <= 1; if (ptr == 8'hfe && woke) f3 <= sh == 3; end
                end
            end else if (n == 9) begin
                n <= 0; low <= 0; byten <= byten + 1;
                if (tx ? !sh[0] : byten == 0 && sh[1]) begin tx <= 1; low <= !ok[7]; o <= ok; ptr <= ptr + 1; end else if (tx) dead <= 1;
            end else if (tx) low <= !o[7 - n[2:0]];
        end
    end
endmodule
`default_nettype wire

// SPDX-License-Identifier: GPL-3.0-or-later
// In the console's place on the DDR3's port: reads and writes mixed as several users at once make them, every read checked, and for
// each wrong one the 64 PCLK of commands round it. storm.sh builds it, storm.py talks to it. Every word's data is made from its
// address alone, so a write never changes what a read is owed.
//
// Traffic: jobs of 1 to 8 words by one of four users. A user goes on where it was or, one time in four, somewhere else; there is a
// pause after a job. From the PC, three bytes: "W" R V sets register R:
//   0  writes, of 16 jobs      1  mask for a job's words less 1      2  mask for the pause, PCLK      3  1: stop, 2: clear the counts
//   4  a good read is shown each 2^V reads (0: none)
// and "L" C A gives wr_core's link the command C A (wr_core.v): 07 for a lane's read delay, 2C to 2E for its gate and RCLKSEL.
//
// To the PC, 5 Mbaud, a letter and 184 digits: E a wrong read, G a good one: 96 the commands, 64 the word, 8 its address, 8 the reads
// so far, 8 {lanes wrong, 28'd0}. S five times a second: 8 reads, 4 x 8 wrong words of lanes 3 to 0, 8 writes, 8 the registers, 8 wrong
// reads not shown, 0. Commands: 6 bits a PCLK, {bank, RAS#, CAS#, WE#}, the newest first; the read itself is always at BACK.
`default_nettype none
module storm #(parameter integer LOG = 18, parameter integer EVERY = 10_000_000) (
    input wire pclk, input wire rst, input wire sys_clk, input wire run, input wire rx, output wire tx, output wire link,
    output reg x_valid = 1'b0, input wire x_ready, output reg x_we = 1'b0, output reg [24:0] x_addr = 25'd0, output reg [255:0] x_wdata = 256'd0, output reg [31:0] x_wmask = 32'd0,
    input wire x_rvalid, input wire [255:0] x_rdata, input wire [5:0] tap);
    function [255:0] gen(input [24:0] a);
        integer k; reg [2:0] n; reg [31:0] x;
        for (k = 0; k < 8; k = k + 1) begin
            n = k; x = {a, n, 4'd0} ^ (32'h9e3779b9 * (k + 1)); x = x ^ (x << 13); x = x ^ (x >> 17); x = x ^ (x << 5); gen[32*k +: 32] = x;
        end
    endfunction
    // eight banks, and rows far apart
    function [24:0] place(input [LOG-1:0] i); place = {i[10], i[11], i[12], i[13], 3'd0, {(18-LOG){1'b0}}, i[LOG-1:10], i[9:7], i[6:0]}; endfunction

    // the registers, from sys_clk; they stand still long before they are looked at
    reg [31:0] set = {8'd17, 8'd15, 8'd7, 8'd4}; reg [1:0] ctl = 2'd0; reg [31:0] set_p = 32'd0, set_q = 32'd0; reg [1:0] ctl_p = 2'd0, ctl_q = 2'd0;
    always @(posedge pclk) begin set_p <= set; set_q <= set_p; ctl_p <= ctl; ctl_q <= ctl_p; end
    wire [4:0] n_wr = set_q[4:0]; wire [2:0] m_len = set_q[10:8]; wire [7:0] m_gap = set_q[23:16]; wire [4:0] show = set_q[28:24];

    // two generators of 32 and 31 bits, a step a PCLK
    reg [31:0] r = 32'h1234567; reg [30:0] s = 31'h7654321;
    always @(posedge pclk) begin r <= {r[30:0], 1'b0} ^ (r[31] ? 32'h04c11db7 : 32'd0); s <= {s[27:0], s[30:28] ^ s[27:25]}; end

    reg filled = 1'b0; reg [LOG:0] fill = 0;
    reg [LOG-1:0] user [0:3]; reg [1:0] u = 2'd0; reg [2:0] left = 3'd0; reg busy = 1'b0, j_we = 1'b0, j_mask = 1'b0; reg [7:0] pause = 8'd0;
    reg a_v = 1'b0, a_we = 1'b0, a_mask = 1'b0; reg [24:0] a_a = 25'd0;
    reg [6:0] open = 7'd0; reg room = 1'b1;                   // reads asked for and not back
    wire go = !x_valid || x_ready, take = x_valid && x_ready;
    integer k; initial for (k = 0; k < 4; k = k + 1) user[k] = k * 77777;
    always @(posedge pclk) begin
        open <= open + (take && !x_we) - x_rvalid; room <= open < 7'd56;
        if (go) begin
            x_valid <= a_v; x_we <= a_we; x_addr <= a_a; x_wdata <= gen(a_a); x_wmask <= a_mask ? r ^ {s, 1'b0} : 32'd0;
            a_v <= 1'b0;
            if (!filled) begin
                a_v <= !fill[LOG]; a_we <= 1'b1; a_mask <= 1'b0; a_a <= place(fill[LOG-1:0]); fill <= fill + !fill[LOG]; filled <= fill[LOG];
            end else if (busy && (j_we || room)) begin
                a_v <= 1'b1; a_we <= j_we; a_mask <= j_mask; a_a <= place(user[u]); user[u] <= user[u] + 1'b1;
                left <= left - 1'b1; busy <= left != 3'd0;
            end
        end
        if (filled && !busy) begin
            if (pause != 8'd0) pause <= pause - 1'b1;
            else if (!ctl_q[0]) begin
                busy <= 1'b1; u <= r[1:0]; left <= r[4:2] & m_len; j_we <= {1'b0, s[3:0]} < n_wr; j_mask <= s[4]; pause <= s[12:5] & m_gap;
                if (r[6:5] == 2'd0) user[r[1:0]] <= {s[30:13]} ^ r[24:7];
            end
        end
        if (rst) begin x_valid <= 1'b0; a_v <= 1'b0; busy <= 1'b0; filled <= 1'b0; fill <= 0; open <= 7'd0; pause <= 8'd0; end
    end

    // the check: the oldest address owed, its word, the difference. The commands go by all the while
    localparam integer BACK = 19;                              // READ at the controller's pins to the word judged: storm_tb.v looks
    reg [383:0] cmds = {64{6'h07}}; always @(posedge pclk) cmds <= {cmds[377:0], tap};
    (* ram_style = "distributed" *) reg [24:0] owed [0:63]; reg [5:0] ow = 6'd0, or_ = 6'd0;
    reg c_v = 1'b0, d_v = 1'b0, e_v = 1'b0; reg [24:0] c_a = 25'd0, d_a = 25'd0, e_a = 25'd0; reg [255:0] c_w = 256'd0, d_w = 256'd0, d_x = 256'd0, e_w = 256'd0; reg [31:0] d_b;
    reg [31:0] e_b = 32'd0; reg f_v = 1'b0; reg [3:0] f_l = 4'd0; reg [24:0] f_a = 25'd0; reg [255:0] f_w = 256'd0;
    reg [31:0] reads = 32'd0, writes = 32'd0, unseen = 32'd0; reg [31:0] wrong [0:3]; reg good = 1'b0; reg [23:0] since = 24'd0; reg due = 1'b0;
    integer l, b; initial for (l = 0; l < 4; l = l + 1) wrong[l] = 32'd0;
    always @(*) for (b = 0; b < 32; b = b + 1) d_b[b] = d_w[8*b +: 8] != d_x[8*b +: 8];
    // one line at a time waits for the serial port
    reg [735:0] line = 736'd0; reg [7:0] letter = 8'd0; reg give = 1'b0; reg [2:0] got = 3'd0; wire got_s;
    reg [23:0] tick = 24'd0; reg s_due = 1'b0; wire free = give == got[2];
    always @(posedge pclk) begin
        got <= {got[1:0], got_s};
        if (take && !x_we) begin owed[ow] <= x_addr; ow <= ow + 1'b1; end
        if (take && x_we) writes <= writes + 1'b1;
        c_v <= x_rvalid; if (x_rvalid) begin c_a <= owed[or_]; c_w <= x_rdata; or_ <= or_ + 1'b1; end
        d_v <= c_v; d_a <= c_a; d_w <= c_w; d_x <= gen(c_a);
        e_v <= d_v; e_a <= d_a; e_w <= d_w; e_b <= d_b;
        f_v <= e_v; f_a <= e_a; f_w <= e_w; for (l = 0; l < 4; l = l + 1) f_l[l] <= |{e_b[l], e_b[4+l], e_b[8+l], e_b[12+l], e_b[16+l], e_b[20+l], e_b[24+l], e_b[28+l]};
        tick <= tick == EVERY ? 24'd0 : tick + 1'b1; if (tick == EVERY) s_due <= 1'b1;
        due <= show != 5'd0 && since[show[4:0]];
        if (f_v) begin
            reads <= reads + 1'b1; since <= since + 1'b1;
            for (l = 0; l < 4; l = l + 1) if (f_l[l]) wrong[l] <= wrong[l] + 1'b1;
        end
        if (f_v && (|f_l || due) && free) begin
            letter <= |f_l ? "E" : "G"; line <= {cmds, f_w, 7'd0, f_a, reads, f_l, 28'd0}; give <= !give; since <= 24'd0; due <= 1'b0;
        end else if (f_v && |f_l) unseen <= unseen + 1'b1;
        else if (s_due && free) begin letter <= "S"; line <= {reads, wrong[3], wrong[2], wrong[1], wrong[0], writes, set_q, unseen, 480'd0}; give <= !give; s_due <= 1'b0; end
        if (ctl_q[1]) begin reads <= 32'd0; writes <= 32'd0; unseen <= 32'd0; for (l = 0; l < 4; l = l + 1) wrong[l] <= 32'd0; end
        if (rst) begin ow <= 6'd0; or_ <= 6'd0; {c_v, d_v, e_v, f_v} <= 4'd0; end
    end

    // to the PC
    reg [2:0] give_s = 3'd0; reg done = 1'b0; assign got_s = done;
    reg [735:0] v = 736'd0; reg [7:0] at = 8'd255, ch, first = 8'd0; reg [3:0] bits = 4'd0, div = 4'd0; reg [9:0] sh = 10'h3ff; assign tx = sh[0];
    function [7:0] hex(input [3:0] n); hex = n < 4'd10 ? 8'h30 + n : 8'h57 + n; endfunction
    always @(*) ch = at == 8'd0 ? first : at == 8'd1 ? " " : at == 8'd186 ? 8'd13 : at == 8'd187 ? 8'd10 : hex(v[735:732]);
    always @(posedge sys_clk) begin
        give_s <= {give_s[1:0], give};
        if (bits != 4'd0) begin
            div <= div == 4'd9 ? 4'd0 : div + 1'b1;
            if (div == 4'd9) begin sh <= {1'b1, sh[9:1]}; bits <= bits - 1'b1; end
        end else if (at != 8'd255) begin
            sh <= {1'b1, ch, 1'b0}; bits <= 4'd10; at <= at == 8'd187 ? 8'd255 : at + 1'b1;
            if (at >= 8'd2 && at < 8'd186) v <= v << 4;
            if (at == 8'd187) done <= !done;
        end else if (give_s[2] != done && run) begin v <= line; first <= letter; at <= 8'd0; end
    end

    // from the PC, and on to wr_core's link: AA 00 C A at 2 Mbaud
    reg [1:0] rx_s = 2'b11; reg [3:0] rb = 4'd0; reg [4:0] rt = 5'd0; reg [7:0] rd = 8'd0, m0 = 8'd0, m1 = 8'd0; reg [1:0] mn = 2'd0;
    reg [39:0] ls = {40{1'b1}}; reg [5:0] ln = 6'd0; reg [4:0] lt = 5'd0; assign link = ls[0];
    always @(posedge sys_clk) begin
        rx_s <= {rx_s[0], rx};
        if (ln != 6'd0) begin lt <= lt == 5'd24 ? 5'd0 : lt + 1'b1; if (lt == 5'd24) begin ls <= {1'b1, ls[39:1]}; ln <= ln - 1'b1; end end
        if (rb == 4'd0) begin if (!rx_s[1]) begin rb <= 4'd9; rt <= 5'd13; end end
        else if (rt != 5'd0) rt <= rt - 1'b1;
        else begin
            rt <= 5'd9; rb <= rb - 1'b1;
            if (rb != 4'd1) rd <= {rx_s[1], rd[7:1]};
            else if (!rx_s[1]) mn <= 2'd0;
            else begin
                m0 <= rd; m1 <= m0; mn <= mn + 1'b1;
                if (mn == 2'd0 && rd != "W" && rd != "L") mn <= 2'd0;
                if (mn == 2'd2) begin
                    mn <= 2'd0;
                    if (m1 == "L") begin ls <= {1'b1, rd, 1'b0, 1'b1, m0, 1'b0, 1'b1, 8'h00, 1'b0, 1'b1, 8'haa, 1'b0}; ln <= 6'd40; lt <= 5'd0; end
                    else case (m0[2:0]) 3'd0: set[7:0] <= rd; 3'd1: set[15:8] <= rd; 3'd2: set[23:16] <= rd; 3'd3: ctl <= rd[1:0]; 3'd4: set[31:24] <= rd; default: ; endcase
                end
            end
        end
    end
endmodule
`default_nettype wire

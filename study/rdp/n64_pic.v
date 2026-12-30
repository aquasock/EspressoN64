// SPDX-License-Identifier: GPL-3.0-or-later
// The console's picture on its way to the HDMI port, kept in the DDR3: 320x240 of 16 bits, every second
// pixel of a field's 640, shown twice as large as 640x480. The console's fields come at another rate than
// the port's, so there are three pictures: the one being shown, the last one whole and the one being
// written. On the chip are a queue of 512 words going out and 16 lines coming in.
//
//   DDR3 byte 1800_0000, 1804_0000 and 1808_0000, 640 bytes a line, a pixel's low byte first
//
// Every field is written whole: what the console leaves out of a line or of the field is black. Until the
// first one is there the port shows blue.
`default_nettype none
module n64_pic (
    // the console's picture
    input  wire         clk, hblank, vblank, ce, input wire [23:0] rgb,
    // to n64_mem.v's port on the controller, and the answers, in order
    input  wire         pclk, prst,
    output reg          p_have = 1'b0, output reg p_we = 1'b0, output reg [24:0] p_adr = 25'd0,  // 32 bytes each
    output reg  [1:0]   p_sel = 2'd0, output reg [63:0] p_dat = 64'd0, input wire p_take,        // which 8 to write
    input  wire         p_got, input wire [255:0] p_data,
    // the port's picture, for dvi_tx
    input  wire         pix,
    output wire [23:0]  o_rgb, output wire o_de, o_hs, o_vs
);
    // ---- a field in, four pixels to a word
    reg  [8:0]  ix9 = 9'd0;                     // pixels of the line so far, of 640 every second
    reg         odd = 1'b0, seen = 1'b0, any = 1'b0, fill = 1'b0;
    reg  [1:0]  sub = 2'd0;
    reg  [6:0]  pw = 7'd0;                      // the word in the line, and the line
    reg  [7:0]  pl = 8'd0;
    reg         full = 1'b0, line_done = 1'b0;  // the field, the line has all its words
    reg  [47:0] sh = 48'd0;
    reg         put = 1'b0;
    reg  [64:0] din = 65'd0;                    // {the field's first, data}
    reg         near = 1'b0;
    wire [15:0] px = {rgb[23:19], rgb[15:10], rgb[7:3]};
    wire        live = !hblank && !vblank && ce && !odd && !line_done && !full;
    wire        pad = hblank && !vblank && seen && !line_done && !full;     // the rest of a short line
    wire        word = (live || pad) ? sub == 2'd3 : fill && !near;
    always @(posedge clk) begin
        put <= word;
        din <= {pl == 0 && pw == 0, live ? {px, sh} : pad ? {16'd0, sh} : 64'd0};
        if (live || pad) begin sh <= {live ? px : 16'd0, sh[47:16]}; sub <= sub + 1'b1; any <= 1'b1; end
        if (word) begin
            pw <= pw == 7'd79 ? 7'd0 : pw + 1'b1;
            if (pw == 7'd79) begin
                line_done <= 1'b1;
                if (pl == 8'd239) full <= 1'b1; else pl <= pl + 1'b1;
            end
        end
        if (!hblank && !vblank && ce) begin odd <= !odd; seen <= 1'b1; end
        if (hblank) odd <= 1'b0;
        if (hblank && (line_done || !seen)) begin line_done <= 1'b0; seen <= 1'b0; end
        // between two fields: the lines that did not come, then ready for the next
        fill <= vblank && any && !full && !(word && pw == 7'd79 && pl == 8'd239);
        if (vblank) begin odd <= 1'b0; seen <= 1'b0; line_done <= 1'b0; sub <= 2'd0; end
        if (vblank && full) begin full <= 1'b0; any <= 1'b0; pl <= 8'd0; pw <= 7'd0; end
    end

    // ---- the queue out
    localparam integer N = 9;
    (* no_rw_check, ram_style = "block" *) reg [64:0] q [0:(1<<N)-1];
    reg  [N:0]  w = 0, wg = 0, r = 0, rg = 0;
    (* async_reg = "true" *) reg [N:0] wg1 = 0, wg2 = 0, rg1 = 0, rg2 = 0;
    reg  [N:0]  rb = 0;
    wire [N:0]  wn = w + put, rn = r + 1'b1, held = wn - rb, now = w - rb;     // in N+1 bits
    integer     i;
    always @(posedge clk) begin
        if (put) q[w[N-1:0]] <= din;
        w <= wn; wg <= wn ^ (wn >> 1); rg1 <= rg; rg2 <= rg1;
        for (i = 0; i <= N; i = i + 1) rb[i] <= ^(rg2 >> i);
        near <= held >= (1 << N) - 16;
`ifdef SIM
        if (put && now[N]) begin $display("the picture's queue ran over"); $finish; end
`endif
    end
    reg  [64:0] qd = 65'd0;
    reg         q_v = 1'b0;                     // qd is a word not yet used
    wire        q_use;
    // a run of them once 32 are there, so that a DDR3 row opened for one serves them all; a field is a whole number of runs
    reg  [N:0]  wb = 0;                         // w, back from Gray
    reg         run = 1'b0, turn = 1'b0;        // the next run is the blocks', if they want one
    reg         reading = 1'b0;                 // a run of 4 blocks
    wire        want;
    wire [N:0]  there = wb - r;
    wire        q_ask = run && (!q_v || q_use);
    always @(posedge pclk) begin
        wg1 <= wg; wg2 <= wg1;
        for (i = 0; i <= N; i = i + 1) wb[i] <= ^(wg2 >> i);
        if (!run) run <= |there[N:5] && !(turn && want);
        else if (q_ask && &r[4:0]) begin run <= 1'b0; turn <= 1'b1; end
        if (reading) turn <= 1'b0;
        if (q_ask) qd <= q[r[N-1:0]];
        if (q_ask) begin r <= rn; rg <= rn ^ (rn >> 1); end
        if (q_ask) q_v <= 1'b1; else if (q_use) q_v <= 1'b0;
    end

    // ---- at the controller: words out, blocks in, one thing waiting at the port at most
    reg  [1:0]  wbuf = 2'd0, whole = 2'd1, rbuf = 2'd1;     // being written, the last whole, being shown
    reg         have = 1'b0;                                // there is a whole one
    reg  [14:0] wa = 15'd0;                                 // the word of the picture
    reg         finished = 1'b0;
    reg  [12:0] ra = 13'd0;                                 // the block of the picture asked for
    reg  [7:0]  asked = 8'd240, back = 8'd0, shown = 8'd0;  // lines
    reg  [4:0]  ab = 5'd0, bb = 5'd0;                       // blocks of the line asked for, come back
    reg  [3:0]  way = 4'd0;                                 // blocks under way, or come back a clock ago: only ever too many
    reg         got = 1'b0;
    reg         was = 1'b0;                                 // reading, a clock ago: `room` is old
    (* async_reg = "true" *) reg [2:0] ns = 3'd0, ls = 3'd0;
    reg         nf = 1'b0, ld = 1'b0, start = 1'b0;         // the port's frame, its line pair is over
    reg         room = 1'b0;
    wire        free = !p_have || p_take;
    // a run of either is not broken by the other
    assign      want = room && !was && !start && way <= 4'd4;
    assign      q_use = q_v && free && !finished && !reading;
    wire        r_use = reading && free;
    wire        begin_now = start && !reading && way == 0 && !(p_have && !p_we) && asked == 8'd240;
    wire [14:0] wa_now = qd[64] ? 15'd0 : wa;
    always @(posedge pclk) begin
        ns <= {ns[1:0], nf}; ls <= {ls[1:0], ld};
        if (p_take) p_have <= 1'b0;
        if (q_use) begin
            p_have <= 1'b1; p_we <= 1'b1; p_adr <= {8'h60, 2'd0, wbuf, wa_now[14:2]}; p_sel <= wa_now[1:0]; p_dat <= qd[63:0];
            wa <= wa_now + 1'b1; finished <= wa_now == 15'd19199;
        end
        if (r_use) begin
            p_have <= 1'b1; p_we <= 1'b0; p_adr <= {8'h60, 2'd0, rbuf, ra}; ra <= ra + 1'b1;
            ab <= ab == 5'd19 ? 5'd0 : ab + 1'b1;
            if (ab == 5'd19) asked <= asked + 1'b1;
        end
        got <= p_got; way <= way + r_use - got;
        was <= reading;
        if (!reading) reading <= want && !q_v && !run && (turn || !(|there[N:5])); else if (r_use && &ra[1:0]) reading <= 1'b0;
        if (p_got) begin bb <= bb == 5'd19 ? 5'd0 : bb + 1'b1; if (bb == 5'd19) back <= back + 1'b1; end
        if (ls[2] != ls[1]) shown <= shown + 1'b1;
        room <= asked < 8'd240 && asked - shown < 8'd15;
        if (ns[2] != ns[1]) start <= 1'b1;
        // the last word of a picture goes before any read of it, so it may be shown from here
        if (begin_now) begin
            start <= 1'b0;
            if (have) begin rbuf <= whole; asked <= 8'd0; back <= 8'd0; shown <= 8'd0; ra <= 13'd0; room <= 1'b0; end
        end else if (finished) begin
            finished <= 1'b0; whole <= wbuf; have <= 1'b1; wbuf <= 2'd3 - wbuf - rbuf;
        end
        if (prst) begin
            p_have <= 1'b0; finished <= 1'b0; have <= 1'b0; asked <= 8'd240; way <= 4'd0; got <= 1'b0; ab <= 5'd0; bb <= 5'd0; room <= 1'b0; start <= 1'b0; reading <= 1'b0;
            wbuf <= 2'd0; whole <= 2'd1; rbuf <= 2'd1;
        end
    end
    (* no_rw_check, ram_style = "block" *) reg [255:0] lines [0:511];
    always @(posedge pclk) if (p_got) lines[{back[3:0], bb}] <= p_data;

    // ---- the picture out
    reg  [9:0]   x = 10'd0, y = 10'd0;
    reg  [8:0]   la = 9'd0;
    reg  [3:0]   s0 = 4'd0, s1 = 4'd0;
    reg  [255:0] lq = 256'd0;
    reg  [15:0]  rd = 16'd0;
    reg  [2:0]   de = 3'd0, hs = 3'd0, vs = 3'd0, in = 3'd0;
    (* async_reg = "true" *) reg [1:0] hv = 2'd0;
    reg          on = 1'b0;
    always @(posedge pix) begin
        hv <= {hv[0], have};
        x <= x == 10'd799 ? 10'd0 : x + 1'b1;
        if (x == 10'd799) y <= y == 10'd524 ? 10'd0 : y + 1'b1;
        if (x == 10'd799 && y == 10'd480) begin nf <= !nf; on <= hv[1]; end
        if (x == 10'd650 && y[0] && y < 10'd480) ld <= !ld;
        de <= {de[1:0], x < 10'd640 && y < 10'd480};
        in <= {in[1:0], on};
        hs <= {hs[1:0], !(x >= 10'd656 && x < 10'd752)};
        vs <= {vs[1:0], !(y >= 10'd490 && y < 10'd492)};
        la <= {y[4:1], x[9:5]}; s0 <= x[4:1]; s1 <= s0;
        lq <= lines[la];
        rd <= lq[16*s1 +: 16];
    end
    assign o_rgb = !in[2] ? 24'h000060 : {rd[15:11], rd[15:13], rd[10:5], rd[10:9], rd[4:0], rd[4:2]};
    assign o_de = de[2], o_hs = hs[2], o_vs = vs[2];
`ifdef SIM
    // a line is shown only once all of it is there
    reg  [7:0]  back_x = 8'd0; reg started = 1'b0;
    always @(posedge pix) begin
        back_x <= back; if (x == 10'd799 && y == 10'd523) started <= on;
        if (started && x == 10'd0 && y < 10'd480 && back_x <= y[8:1]) begin $display("the picture's line %0d came late", y[8:1]); $finish; end
    end
`endif
endmodule
`default_nettype wire

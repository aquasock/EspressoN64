// SPDX-License-Identifier: GPL-3.0-or-later
// The console's picture on its way to the HDMI port, kept in the DDR3: fields of 640x240, 16 bits a pixel, shown
// as 640x480. A field like the one before it is shown alone, each line twice; of an interlaced picture the last two
// are shown, line by line. The console's fields come at another rate than the port's, so there are six places: for
// the two being shown, the last two whole, the one being written and the next. On the chip are a queue of 512 words
// going out and 12 lines coming in. With HD the port has 1280x720 instead, and the field is 960x720 of it.
//
//   DDR3 byte 1800_0000 and every 8_0000 after it, 1280 bytes a line, a pixel's low byte first
//
// Every field is written whole: what the console leaves out of a line or of the field is black. Until the
// first one is there the port shows blue.
`default_nettype none
module n64_pic (
    // the console's picture
    input  wire         clk, hblank, vblank, ce, input wire [23:0] rgb, input wire upper,    // upper: always 0 if not interlaced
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
    reg         seen = 1'b0, any = 1'b0, fill = 1'b0;
    reg  [1:0]  sub = 2'd0;
    reg  [7:0]  pw = 8'd0;                      // the word in the line, and the line
    reg  [7:0]  pl = 8'd0;
    reg         full = 1'b0, line_done = 1'b0;  // the field, the line has all its words
    reg  [47:0] sh = 48'd0;
    reg         put = 1'b0;
    reg  [65:0] din = 66'd0;                    // {the upper field, the field's first, data}
    reg         near = 1'b0;
    wire [15:0] px = {rgb[23:19], rgb[15:10], rgb[7:3]};
    wire        live = !hblank && !vblank && ce && !line_done && !full;
    wire        pad = hblank && !vblank && seen && !line_done && !full;     // the rest of a short line
    wire        word = (live || pad) ? sub == 2'd3 : fill && !near;
    always @(posedge clk) begin
        put <= word;
        din <= {upper, pl == 0 && pw == 0, live ? {px, sh} : pad ? {16'd0, sh} : 64'd0};
        if (live || pad) begin sh <= {live ? px : 16'd0, sh[47:16]}; sub <= sub + 1'b1; any <= 1'b1; end
        if (word) begin
            pw <= pw == 8'd159 ? 8'd0 : pw + 1'b1;
            if (pw == 8'd159) begin
                line_done <= 1'b1;
                if (pl == 8'd239) full <= 1'b1; else pl <= pl + 1'b1;
            end
        end
        if (!hblank && !vblank && ce) seen <= 1'b1;
        if (hblank && (line_done || !seen)) begin line_done <= 1'b0; seen <= 1'b0; end
        // between two fields: the lines that did not come, then ready for the next
        fill <= vblank && any && !full && !(word && pw == 8'd159 && pl == 8'd239);
        if (vblank) begin seen <= 1'b0; line_done <= 1'b0; sub <= 2'd0; end
        if (vblank && full) begin full <= 1'b0; any <= 1'b0; pl <= 8'd0; pw <= 8'd0; end
    end

    // ---- the queue out
    localparam integer N = 9;
    (* no_rw_check, ram_style = "block" *) reg [65:0] q [0:(1<<N)-1];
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
    reg  [65:0] qd = 66'd0;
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
    reg  [2:0]  wbuf = 3'd0, last = 3'd1, prev = 3'd2;      // being written, the last whole, the one before
    reg  [2:0]  rup = 3'd1, rlow = 3'd1, next = 3'd3;       // being shown: the even lines, the odd ones; one that is free
    reg         have = 1'b0;                                // there is a whole one
    reg         w_up = 1'b0, l_up = 1'b0, both = 1'b0;      // it has the upper lines; so has the last; the last two are a pair
    reg         lace = 1'b0;                                // a pair is being shown
    reg  [15:0] wa = 16'd0;                                 // the word of the field
    reg         finished = 1'b0;
    reg  [13:0] ra = 14'd0;                                 // the block of the field asked for
    reg  [8:0]  asked = 9'd480, back = 9'd0, shown = 9'd0;  // lines
    reg         all = 1'b1;                                 // the last of them is asked for
    reg  [5:0]  ab = 6'd0, bb = 6'd0;                       // blocks of the line asked for, come back
    reg  [8:0]  bp = 9'd0;                                  // where the next goes, of 12 lines' 480
    reg  [3:0]  way = 4'd0;                                 // blocks under way, or come back a clock ago: only ever too many
    reg         got = 1'b0;
    reg         was = 1'b0;                                 // reading, a clock ago: `room` is old
    (* async_reg = "true" *) reg [2:0] ns = 3'd0, ls = 3'd0;
    reg         nf = 1'b0, ld = 1'b0, start = 1'b0;         // the port's frame, it is done with a line
    reg         room = 1'b0;
    wire        free = !p_have || p_take;
    // a run of either is not broken by the other
    assign      want = room && !was && !start && way <= 4'd4;
    assign      q_use = q_v && free && !finished && !reading;
    wire        r_use = reading && free;
    wire        begin_now = start && !reading && way == 0 && !(p_have && !p_we) && all;
    wire [15:0] wa_now = qd[64] ? 16'd0 : wa;
    wire        r_end = ab == 6'd39;
    wire [7:0]  used = 8'd1 << wbuf | 8'd1 << last | 8'd1 << prev | 8'd1 << rup | 8'd1 << rlow;
    always @(posedge pclk) next <= !used[0] ? 3'd0 : !used[1] ? 3'd1 : !used[2] ? 3'd2 : !used[3] ? 3'd3 : !used[4] ? 3'd4 : 3'd5;
    always @(posedge pclk) begin
        ns <= {ns[1:0], nf}; ls <= {ls[1:0], ld};
        if (p_take) p_have <= 1'b0;
        if (q_use) begin
            p_have <= 1'b1; p_we <= 1'b1; p_adr <= {8'h60, wbuf, wa_now[15:2]}; p_sel <= wa_now[1:0]; p_dat <= qd[63:0];
            wa <= wa_now + 1'b1; finished <= wa_now == 16'd38399; if (qd[64]) w_up <= qd[65];
        end
        if (r_use) begin
            p_have <= 1'b1; p_we <= 1'b0; p_adr <= {8'h60, asked[0] ? rlow : rup, ra};
            ra <= r_end && lace && !asked[0] ? ra - 14'd39 : ra + 1'b1;     // the same line of the other field
            ab <= r_end ? 6'd0 : ab + 1'b1;
            if (r_end) begin asked <= asked + 1'b1; all <= asked == (lace ? 9'd479 : 9'd239); end
        end
        got <= p_got; way <= way + r_use - got;
        was <= reading;
        if (!reading) reading <= want && !q_v && !run && (turn || !(|there[N:5])); else if (r_use && &ra[1:0]) reading <= 1'b0;
        if (p_got) begin bp <= bp == 9'd479 ? 9'd0 : bp + 1'b1; bb <= bb == 6'd39 ? 6'd0 : bb + 1'b1; if (bb == 6'd39) back <= back + 1'b1; end
        if (ls[2] != ls[1]) shown <= shown + 1'b1;
        room <= !all && asked - shown < 9'd11;
        if (ns[2] != ns[1]) start <= 1'b1;
        // the last word of a picture goes before any read of it, so it may be shown from here
        if (begin_now) begin
            start <= 1'b0;
            if (have) begin
                rup <= both && !l_up ? prev : last; rlow <= both && l_up ? prev : last; lace <= both;
                all <= 1'b0; asked <= 9'd0; back <= 9'd0; bp <= 9'd0; shown <= 9'd0; ra <= 14'd0; room <= 1'b0;
            end
        end else if (finished) begin
            finished <= 1'b0; last <= wbuf; prev <= last; have <= 1'b1; wbuf <= next; l_up <= w_up; both <= have && w_up != l_up;
        end
        if (prst) begin
            p_have <= 1'b0; finished <= 1'b0; have <= 1'b0; all <= 1'b1; lace <= 1'b0; both <= 1'b0; way <= 4'd0; got <= 1'b0; ab <= 6'd0; bb <= 6'd0; room <= 1'b0; start <= 1'b0; reading <= 1'b0;
            wbuf <= 3'd0; last <= 3'd1; prev <= 3'd2; rup <= 3'd1; rlow <= 3'd1;
        end
    end
    (* no_rw_check, ram_style = "block" *) reg [255:0] lines [0:511];
    always @(posedge pclk) if (p_got) lines[bp] <= p_data;

    // ---- the picture out
`ifdef HD
    // 1280x720 of 1650x750 at 74.25 MHz, CEA-861's. The field's 640 by 240 are 960 by 720 in the middle: three pixels of two, the one
    // between them their mean, so that one of a game's 320 is three alike. Three lines of each; of a pair of fields, three of
    // two, again with the mean between. So every pixel is made of a line A and a line B, mostly the same.
    localparam [10:0] LEFT = 11'd160, WIDE = 11'd960;
    reg  [10:0]  x = 11'd0;
    reg  [9:0]   y = 10'd0;
    reg  [1:0]   m3 = 2'd0;                                 // y mod 3
    reg  [1:0]   p = 2'd0;                                  // of the three, and which two pixels they are of
    reg  [8:0]   k = 9'd0;
    reg          act = 1'b0, seg = 1'b1;                    // x is in the field's part
    reg  [5:0]   de = 6'd0, hs = 6'h3f, vs = 6'h3f;         // no sync from the start: hdmi_sound.sv waits for one
    reg  [4:0]   in = 5'd0, ins = 5'd0;
    reg  [1:0]   p1 = 2'd0, p2 = 2'd0, p3 = 2'd0, p4 = 2'd0, p5 = 2'd0;
    reg  [2:0]   k1 = 3'd0, k2 = 3'd0;
    (* async_reg = "true" *) reg [1:0] hv = 2'd0;
    (* async_reg = "true" *) reg [1:0] lp = 2'd0;
    reg          on = 1'b0;
    reg          pair = 1'b0;                               // this frame's lines are of two fields
    reg  [8:0]   la = 9'd0, lb_a = 9'd0, lb_b = 9'd0;       // where the lines begin
    wire [8:0]   lb_n = lb_a == 9'd440 ? 9'd0 : lb_a + 9'd40;
    reg  [255:0] lq = 256'd0;
    reg  [31:0]  rd = 32'd0, ra_ = 32'd0;
    reg  [23:0]  v0 = 24'd0, v1 = 24'd0, o = 24'd0;
    reg          last_x = 1'b0;                             // x is 1649
    reg          rows = 1'b1;                               // y is under 720
    function automatic [23:0] wide(input [15:0] c); wide = {c[15:11], c[15:13], c[10:5], c[10:9], c[4:0], c[4:2]}; endfunction
    function automatic [7:0] half(input [7:0] a, b); reg [8:0] s; begin s = a + b; half = s[8:1]; end endfunction
    function automatic [23:0] mean(input [23:0] a, b); mean = {half(a[23:16], b[23:16]), half(a[15:8], b[15:8]), half(a[7:0], b[7:0])}; endfunction
    always @(posedge pix) begin
        hv <= {hv[0], have}; lp <= {lp[0], lace};
        last_x <= x == 11'd1648;
        x <= last_x ? 11'd0 : x + 1'b1;
        if (last_x) begin
            y <= y == 10'd749 ? 10'd0 : y + 1'b1; rows <= y == 10'd749 || y < 10'd719; m3 <= y == 10'd749 || m3 == 2'd2 ? 2'd0 : m3 + 1'b1;
            if (y == 10'd747) pair <= lp[1];
            if (y == 10'd748) begin lb_a <= 9'd0; lb_b <= 9'd0; end
            if (y == 10'd720) begin nf <= !nf; on <= hv[1]; end
        end
        // on to the next line, and one of them is done with
        if (x == 11'd1200 && rows) begin
            if (m3 == 2'd2 || (pair && m3 == 2'd1)) begin ld <= !ld; lb_a <= lb_n; lb_b <= lb_n; end
            else if (pair) lb_b <= lb_n;
        end
        if (x == LEFT - 11'd1) act <= 1'b1; else if (x == LEFT + WIDE - 11'd1) act <= 1'b0;
        if (!act) begin p <= 2'd0; k <= 9'd0; end else begin p <= p == 2'd2 ? 2'd0 : p + 1'b1; if (p == 2'd2) k <= k + 1'b1; end
        // A's 16 pixels in the first of three clocks, B's in the second; two of each, and the two lines' means for three clocks
        la <= (p == 2'd0 ? lb_a : lb_b) + k[8:3]; k1 <= k[2:0]; k2 <= k1;
        lq <= lines[la];
        rd <= lq[32*k2 +: 32];
        p1 <= p; p2 <= p1; p3 <= p2; p4 <= p3; p5 <= p4;
        if (p3 == 2'd0) ra_ <= rd;
        if (p4 == 2'd0) begin v0 <= mean(wide(ra_[15:0]), wide(rd[15:0])); v1 <= mean(wide(ra_[31:16]), wide(rd[31:16])); end
        in <= {in[3:0], act}; ins <= {ins[3:0], on};
        o <= !ins[4] ? 24'h000060 : !in[4] ? 24'd0 : p5 == 2'd0 ? v0 : p5 == 2'd1 ? mean(v0, v1) : v1;
        seg <= last_x || (seg && x != 11'd1279);
        de <= {de[4:0], seg && rows}; hs <= {hs[4:0], !(x >= 11'd1390 && x < 11'd1430)}; vs <= {vs[4:0], !(y >= 10'd725 && y < 10'd730)};
    end
    assign o_rgb = o, o_de = de[5], o_hs = hs[5], o_vs = vs[5];
`ifdef SIM
    // a line is used only once all of it is there
    reg  [8:0]  back_x = 9'd0; reg started = 1'b0; reg [8:0] src = 9'd0;
    always @(posedge pix) begin
        back_x <= back; if (last_x && y == 10'd748) begin started <= on; src <= 9'd0; end
        if (x == 11'd1201 && rows && (m3 == 2'd2 || (pair && m3 == 2'd1))) src <= src + 1'b1;
        if (started && x == 11'd100 && rows && back_x <= src + (pair && m3 == 2'd1)) begin $display("the picture's line %0d came late", y); $finish; end
    end
`endif
`else
    reg  [9:0]   x = 10'd0, y = 10'd0;
    reg  [8:0]   la = 9'd0;
    reg  [3:0]   s0 = 4'd0, s1 = 4'd0;
    reg  [255:0] lq = 256'd0;
    reg  [15:0]  rd = 16'd0;
    reg  [2:0]   de = 3'd0, hs = 3'd0, vs = 3'd0, in = 3'd0;
    (* async_reg = "true" *) reg [1:0] hv = 2'd0;
    reg          on = 1'b0;
    (* async_reg = "true" *) reg [1:0] lp = 2'd0;
    reg          pair = 1'b0;                               // this frame's lines are all different
    reg  [8:0]   lb = 9'd0;                                 // where the line begins
    always @(posedge pix) begin
        hv <= {hv[0], have}; lp <= {lp[0], lace};
        if (x == 10'd799 && y == 10'd522) pair <= lp[1];
        x <= x == 10'd799 ? 10'd0 : x + 1'b1;
        if (x == 10'd799) y <= y == 10'd524 ? 10'd0 : y + 1'b1;
        if (x == 10'd799 && y == 10'd480) begin nf <= !nf; on <= hv[1]; end
        if (x == 10'd650 && (y[0] || pair) && y < 10'd480) begin ld <= !ld; lb <= lb == 9'd440 ? 9'd0 : lb + 9'd40; end
        if (y == 10'd522) lb <= 9'd0;
        de <= {de[1:0], x < 10'd640 && y < 10'd480};
        in <= {in[1:0], on};
        hs <= {hs[1:0], !(x >= 10'd656 && x < 10'd752)};
        vs <= {vs[1:0], !(y >= 10'd490 && y < 10'd492)};
        la <= lb + x[9:4]; s0 <= x[3:0]; s1 <= s0;
        lq <= lines[la];
        rd <= lq[16*s1 +: 16];
    end
    assign o_rgb = !in[2] ? 24'h000060 : {rd[15:11], rd[15:13], rd[10:5], rd[10:9], rd[4:0], rd[4:2]};
    assign o_de = de[2], o_hs = hs[2], o_vs = vs[2];
`ifdef SIM
    // a line is shown only once all of it is there
    reg  [8:0]  back_x = 9'd0; reg started = 1'b0;
    always @(posedge pix) begin
        back_x <= back; if (x == 10'd799 && y == 10'd523) started <= on;
        if (started && x == 10'd0 && y < 10'd480 && back_x <= (pair ? y[8:0] : {1'b0, y[8:1]})) begin $display("the picture's line %0d came late", y); $finish; end
    end
`endif
`endif
endmodule
`default_nettype wire

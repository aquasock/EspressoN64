// SPDX-License-Identifier: GPL-3.0-or-later
// The N64 core's two memories in the board's one DDR3: MiSTer's DDRAM port
// (RDRAM; 64-bit words, reads of up to 255 of them, clk2x) and its SDRAM port
// (cartridge, saves and the RDRAM's ninth bits; 32-bit words, clk1x), and the
// cartridge's arrival, onto EspressoTang's ddr3_ctl through ctrl_glue: 256-bit
// words on pclk, served in order.
//
//   DDR3 byte 0000_0000  the DDRAM port, 256 MiB
//             1000_0000  the SDRAM port, 128 MiB: its cartridge is at 1100_0000
//             1800_0000  the picture for the HDMI port, n64_pic.v's
//
// Everything is decided on clk2x, of which clk1x is every second edge, one
// thing at a time, so what is written is there for the next read. Two queues
// lead to pclk and back.
//
// The SDRAM port reads two halfwords as MiSTer's chip bursts them: from an
// address with bit 1 set it wraps, giving that halfword and then the one
// before it. The 32 bytes last read for it are kept until something is written
// among the SDRAM's.
`default_nettype none
module n64_mem (
    input  wire         clk1x, clk2x, rst,              // rst on clk2x
    // MiSTer's DDRAM
    output wire         ddr3_busy,
    input  wire [7:0]   ddr3_burstcnt,
    input  wire [24:0]  ddr3_addr,                      // 64-bit words
    input  wire [63:0]  ddr3_din,
    input  wire [7:0]   ddr3_be,
    input  wire         ddr3_line,                      // a write's 8 bytes go to all four words of its 32
    input  wire         ddr3_we, ddr3_rd,
    input  wire         hold,                           // on clk2x: the console's RDRAM waits, its SDRAM does not
    output reg  [63:0]  ddr3_dout = 64'd0,
    output reg          ddr3_dout_ready = 1'b0,
    // MiSTer's SDRAM, on clk1x
    input  wire         sdram_ena, sdram_rnw,
    input  wire [26:0]  sdram_adr,
    input  wire [3:0]   sdram_be,
    input  wire [31:0]  sdram_datawrite,
    output reg          sdram_reqprocessed = 1'b0,
    output reg          sdram_done = 1'b0,
    output reg  [31:0]  sdram_dataread = 32'd0,
    // the RDP's framebuffer, on clk2x: blocks of 32 bytes in order, any number under way
    output wire         fb_room,
    input  wire         fb_put,
    input  wire [17:0]  fb_adr,
    output wire         fb_have,
    output wire [255:0] fb_data,
    input  wire         fb_take,
    // the loader: 64 bits at a time, on clk2x
    input  wire         load_we,
    input  wire [23:0]  load_addr,                      // 64-bit words of the SDRAM
    input  wire [63:0]  load_data,
    output wire         load_ready,
    // the HDMI port's picture, on pclk: one thing at a time, 32-byte blocks read, 8 bytes written; it goes first
    input  wire         p_have, p_we,
    input  wire [24:0]  p_adr,
    input  wire [1:0]   p_sel,
    input  wire [63:0]  p_dat,
    output wire         p_take, p_got,
    // the CPU's second cache, on pclk: a line at a time, before all but the picture. Bytes in the order of their
    // addresses from the bottom, u_msk set for those to write; u_got: the answer is x_rdata
    input  wire         u_have, u_we,
    input  wire [24:0]  u_adr,
    input  wire [255:0] u_dat,
    input  wire [31:0]  u_msk,
    output wire         u_take, u_got,
    // what it has to be told, on pclk, behind the writes it is about: {a mark, a line, which of the 8 MB's}. The mark
    // comes when all that was written before `fence` turned, on clk2x, is on its way to the memory. While !nt_room
    // the others' writes wait
    input  wire         fence, nt_room,
    output reg          nt_put = 1'b0,
    output reg  [19:0]  nt_d = 20'd0,
    // ctrl_glue's port
    input  wire         pclk, prst,
    output wire         x_valid,
    input  wire         x_ready,
    output wire         x_we,
    output wire [24:0]  x_addr,
    output wire [255:0] x_wdata,
    output wire [31:0]  x_wmask,
    input  wire         x_rvalid,
    input  wire [255:0] x_rdata
);
    // ---- the SDRAM port's request, from clk1x
    reg         s_tog = 1'b0, s_rnw = 1'b0;
    reg  [26:0] s_adr = 27'd0;
    reg  [3:0]  s_be = 4'd0;
    reg  [31:0] s_dat = 32'd0;
    always @(posedge clk1x)
        if (sdram_ena) begin
            s_tog <= ~s_tog;
            s_rnw <= sdram_rnw; s_adr <= sdram_adr; s_be <= sdram_be; s_dat <= sdram_datawrite;
        end
    // and its answer, to it
    reg         a_tog = 1'b0, a_was = 1'b0;
    reg  [31:0] a_dat = 32'd0;
    always @(posedge clk1x) begin
        a_was <= a_tog;
        sdram_done <= a_tog != a_was;
        sdram_reqprocessed <= (a_tog != a_was) && s_rnw;
        if (a_tog != a_was) sdram_dataread <= a_dat;
    end

    // ---- the queues
    localparam [2:0] SD = 3'b010;                       // 1000_0000, in 64-bit words
    reg          c_put = 1'b0;                          // {the whole 32 bytes, we, 64-bit word, bytes, data}
    reg  [100:0] c_in = 101'd0;
    wire         c_room, c_have, c_take;
    wire [100:0] c_out;
    async_queue #(.W(101), .N(4), .SPARE(3)) cq (
        .wclk(clk2x), .put(c_put), .din(c_in), .room(c_room),
        .rclk(pclk), .rrst(prst), .have(c_have), .take(c_take), .dout(c_out));
    wire         r_have, r_room;
    reg          r_take = 1'b0;
    wire [255:0] r_out;
    async_queue #(.W(256), .N(4), .SPARE(1)) rq (
        .wclk(pclk), .put(x_rvalid && kind == 2'd0), .din(x_rdata), .room(r_room),
        .rclk(clk2x), .rrst(1'b0), .have(r_have), .take(r_take), .dout(r_out));

    // the framebuffer's own two; what the first queue holds goes before it, so a block
    // is read after everything written before it was asked for
    wire         q_have, q_take, f_have, f_take;
    wire [17:0]  q_out, f_out;
    async_queue #(.W(18), .N(4), .SPARE(3)) fq (
        .wclk(clk2x), .put(fb_put), .din(fb_adr), .room(fb_room),
        .rclk(pclk), .rrst(prst), .have(q_have), .take(q_take), .dout(q_out));
    // two places before the port, so that whether the first queue holds something does not
    // reach into this one's pointer in the same clock
    reg  [1:0]   fn = 2'd0;
    reg  [17:0]  f0 = 18'd0, f1 = 18'd0;
    assign f_have = fn != 0, f_out = f0, q_take = q_have && !fn[1];
    always @(posedge pclk)
        if (prst) fn <= 2'd0;
        else begin
            fn <= fn + q_take - f_take;
            if (f_take || fn == 0) f0 <= fn[1] ? f1 : q_out;
            if (q_take) f1 <= q_out;
        end
    async_queue #(.W(256), .N(4), .SPARE(1)) fr (
        .wclk(pclk), .put(x_rvalid && kind == 2'd1), .din(x_rdata), .room(),
        .rclk(clk2x), .rrst(1'b0), .have(fb_have), .take(fb_take), .dout(fb_data));

    // to the controller, with a register before its port
    reg          v = 1'b0;
    reg  [1:0]   ofb = 2'd0;
    reg          o_we = 1'b0;
    reg  [24:0]  o_adr = 25'd0;
    reg  [31:0]  o_msk = 32'd0;
    reg  [255:0] o_dat = 256'd0;
    wire [1:0]   b_sel = p_have ? p_sel : c_out[73:72];     // one of four 64-bit words, from the other two writers
    wire [7:0]   b_en = p_have ? 8'hff : c_out[71:64];
    wire [31:0]  b_msk;
    assign u_take = u_have && !p_have && (!v || x_ready), u_got = x_rvalid && kind == 2'd3;
    assign p_take = p_have && (!v || x_ready), p_got = x_rvalid && kind == 2'd2;
    assign c_take = c_have && !p_have && !u_have && nt_room && (!v || x_ready);
    assign f_take = f_have && !c_have && !p_have && !u_have && (!v || x_ready);
    always @(posedge pclk)
        if (prst) v <= 1'b0;
        else if (!v || x_ready) begin
            v <= u_have || p_have || (c_have && nt_room) || (f_have && !c_have); ofb <= p_have ? 2'd2 : u_have ? 2'd3 : {1'b0, !c_have};
            o_we <= p_have ? p_we : u_have ? u_we : c_have && c_out[99];
            o_adr <= p_have ? p_adr : u_have ? u_adr : c_have ? c_out[98:74] : {7'd0, f_out};
            o_dat <= p_have ? {4{p_dat}} : u_have ? u_dat : {4{c_out[63:0]}};
            o_msk <= u_have && !p_have ? ~u_msk : b_msk;
        end
    // whose each answer is
    (* ram_style = "distributed" *) reg [1:0] kinds [0:63];
    reg  [5:0]  kw = 6'd0, kr = 6'd0;
    reg  [5:0]  kr1 = 6'd1;                    // kr + 1
    reg  [1:0]  kind = 2'd0;                   // the next answer's: written long before it comes
    always @(posedge pclk) kind <= x_rvalid ? kinds[kr1] : kinds[kr];
    always @(posedge pclk)
        if (prst) begin kw <= 6'd0; kr <= 6'd0; kr1 <= 6'd1; end
        else begin
            if (v && x_ready && !o_we) begin kinds[kw] <= ofb; kw <= kw + 1'b1; end
            if (x_rvalid) begin kr <= kr1; kr1 <= kr1 + 1'b1; end
        end
    assign x_valid = v;
    assign x_we = o_we;
    assign x_addr = o_adr;
    assign x_wdata = o_dat;
    assign x_wmask = o_msk;
    genvar g;
    generate for (g = 0; g < 4; g = g + 1) begin : lane
        assign b_msk[8*g +: 8] = b_sel == g ? ~b_en : p_have || !c_out[100] ? 8'hff : 8'h00;
    end endgenerate

    // ---- what the CPU has to be told. Writes to one line within four clocks are told of once, after the last
    localparam [2:0] MARK = 3'b011;                     // a write of no bytes, where nobody writes
    reg          n_w = 1'b0, n_m = 1'b0, n_c = 1'b0;
    reg  [17:0]  n_a = 18'd0, n_l = 18'd0;
    reg  [1:0]   n_t = 2'd0;
    wire         n_go = n_m || (n_c && (n_t == 2'd0 || (n_w && n_a != n_l)));
    always @(posedge pclk) begin
        n_w <= c_take && c_out[99] && c_out[98:92] == 7'd0; n_m <= c_take && c_out[99] && c_out[98:96] == MARK;
        n_a <= c_out[91:74]; n_t <= n_t - 1'b1;
        nt_put <= n_go; nt_d <= {n_m, n_c, n_l};
        if (n_w) begin n_c <= 1'b1; n_l <= n_a; if (!n_c || n_go) n_t <= 2'd3; end
        else if (n_go) n_c <= 1'b0;
        if (prst) begin n_w <= 1'b0; n_m <= 1'b0; n_c <= 1'b0; nt_put <= 1'b0; end
    end

    // ---- what to do
    localparam [2:0] IDLE = 0, BURST = 1, SREAD = 2, SHIT = 3;
    reg  [2:0]   st = IDLE;
    reg  [6:0]   ask = 7'd0;                            // lines still to ask for
    reg  [22:0]  ask_line = 23'd0;
    reg  [3:0]   open = 4'd0;                           // asked for, not yet taken
    reg  [7:0]   beats = 8'd0;
    reg  [1:0]   at = 2'd0;
    reg          s_seen = 1'b0;
    wire         s_new = s_tog != s_seen;
    reg          keep_v = 1'b0;
    reg  [21:0]  keep_at = 22'd0;
    reg  [255:0] keep = 256'd0;
    wire [31:0]  kword = keep[32*s_adr[4:2] +: 32];
    // DDRAM writes are taken in one clock while there is room, a read when idle
    wire         dd_go = st == IDLE && c_room && !rst;
    reg          fence_1 = 1'b0;
    wire         fencing = fence != fence_1;            // behind a write that waits, before a read
    assign       ddr3_busy = !dd_go || hold || (fencing && !ddr3_we);
    assign       load_ready = c_room;
    wire         asking = st == BURST && ask != 7'd0 && c_room && open < 4'd12;
    wire         taking = st == BURST && r_have && !r_take && (at == 2'd3 || beats == 8'd1);
    wire [8:0]   span = {1'b0, ddr3_burstcnt} + ddr3_addr[1:0] + 9'd3;
    always @(posedge clk2x) begin
        c_put <= 1'b0;
        r_take <= 1'b0;
        ddr3_dout_ready <= 1'b0;
        if (rst) begin
            // the console may already have asked for something: that waits
            st <= IDLE; ask <= 7'd0; keep_v <= 1'b0; open <= 4'd0;
            if (load_we) begin
                c_put <= 1'b1;
                c_in <= {1'b1, SD, load_addr, 8'hff, load_data};
            end
        end else case (st)
            IDLE:
                if (c_room) begin
                    if (ddr3_we && !hold) begin
                        c_put <= 1'b1;
                        c_in <= {ddr3_line, 1'b1, 2'b00, ddr3_addr, ddr3_be, ddr3_din};
                    end else if (fencing) begin
                        c_put <= 1'b1; fence_1 <= fence;
                        c_in <= {1'b1, MARK, 24'd0, 8'd0, 64'd0};
                    end else if (ddr3_rd && !hold) begin
                        st <= BURST;
                        ask <= span[8:2]; ask_line <= ddr3_addr[24:2];
                        beats <= ddr3_burstcnt; at <= ddr3_addr[1:0];
                    end else if (s_new) begin
                        if (!s_rnw) begin
                            c_put <= 1'b1;
                            c_in <= {1'b1, SD, s_adr[26:3], s_adr[2] ? {s_be, 4'd0} : {4'd0, s_be}, s_dat, s_dat};
                            if (keep_at == s_adr[26:5]) keep_v <= 1'b0;
                            s_seen <= s_tog; a_tog <= ~a_tog;
                        end else if (keep_v && keep_at == s_adr[26:5]) st <= SHIT;
                        else begin
                            c_put <= 1'b1;
                            c_in <= {1'b0, SD, s_adr[26:5], 2'd0, 8'd0, 64'd0};
                            st <= SREAD;
                        end
                    end
                end
            BURST: begin
                // more lines are asked for while the queue back could hold them
                if (asking) begin
                    c_put <= 1'b1;
                    c_in <= {1'b0, 2'b00, ask_line, 2'd0, 8'd0, 64'd0};
                    ask <= ask - 1'b1; ask_line <= ask_line + 1'b1;
                end
                if (r_have && !r_take) begin
                    ddr3_dout <= r_out[64*at +: 64];
                    ddr3_dout_ready <= 1'b1;
                    at <= at + 1'b1; beats <= beats - 1'b1;
                    r_take <= taking;
                    if (beats == 8'd1) st <= IDLE;
                end
            end
            SREAD:
                if (r_have && !r_take) begin
                    keep <= r_out; keep_v <= 1'b1; keep_at <= s_adr[26:5];
                    r_take <= 1'b1;
                    st <= SHIT;
                end
            SHIT: begin
                a_dat <= s_adr[1] ? {kword[15:0], kword[31:16]} : kword;
                a_tog <= ~a_tog; s_seen <= s_tog;
                st <= IDLE;
            end
            default: st <= IDLE;
        endcase
        if (!rst) open <= open + asking - taking;
    end
endmodule

// A queue between two clocks, 2^N deep, its first word out before it is taken.
// `room` falls with SPARE places left, for a writer that looks late.
module async_queue #(parameter integer W = 8, N = 4, SPARE = 1) (
    input  wire wclk, put, input wire [W-1:0] din, output reg room = 1'b0,
    input  wire rclk, rrst, take, output wire have, output wire [W-1:0] dout
);
    (* ram_style = "distributed" *) reg [W-1:0] m [0:(1<<N)-1];
    reg [N:0] w = 0, wg = 0, r = 0, rg = 0;
    reg [N:0] r1 = 1, rg1n = 1;                 // the reader's next place, and its Gray count: `take` only
                                                // has to let them in, not to add
    (* async_reg = "true" *) reg [N:0] wg1 = 0, wg2 = 0, rg1 = 0, rg2 = 0;
    wire [N:0] wn = w + put, r2 = r1 + 1'b1;
    reg  [N:0] rb;
    integer i;
    always @* for (i = 0; i <= N; i = i + 1) rb[i] = ^(rg2 >> i);
    wire [N:0] used = wn - rb;
    always @(posedge wclk) begin
        if (put) m[w[N-1:0]] <= din;
        w <= wn; wg <= wn ^ (wn >> 1);
        rg1 <= rg; rg2 <= rg1;
        room <= used < (1 << N) - SPARE;
    end
    always @(posedge rclk) begin
        wg1 <= wg; wg2 <= wg1;
        if (take) begin r <= r1; rg <= rg1n; r1 <= r2; rg1n <= r2 ^ (r2 >> 1); end
    end
    assign have = wg2 != rg && !rrst;
    assign dout = m[r[N-1:0]];
endmodule
`default_nettype wire

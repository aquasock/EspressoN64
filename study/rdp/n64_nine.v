// SPDX-License-Identifier: GPL-3.0-or-later
// The RDRAM's ninth bits in one of the board's SDRAM chips (16 bits, 32 MB, four banks of 512
// columns): 32-bit words, one for each 32 bytes of RDRAM. Runs of words to read and two queues of
// words to write come on clk1x; the chip runs on its own clock. Rows stay open; writes wait until
// there are some or nothing is to be read. A write taken from its queue comes before any
// read asked for once that queue shows empty.
`default_nettype none
module n64_nine #(parameter integer CL = 3, INIT = 7500) (
    input  wire         clk1x,
    output wire         r_room, input wire r_put, input wire [17:0] r_adr, input wire [7:0] r_count,
    output wire         r_have, output wire [31:0] r_data,          // a word a clock, always taken
    input  wire [53:0]  c_din, input wire c_wr, output wire c_nearfull, c_empty,    // enables, word, data
    input  wire [49:0]  z_din, input wire z_wr, output wire z_nearfull, z_empty,
    input  wire         sclk, srst,
    output reg          s_ras_n = 1'b1, output reg s_cas_n = 1'b1, output reg s_we_n = 1'b1,
    output reg  [1:0]   s_ba = 2'd0, output reg [12:0] s_a = 13'd0, output reg [1:0] s_dqm = 2'd3,
    output reg  [15:0]  s_dq_o = 16'd0, output reg s_dq_oe = 1'b0, input wire [15:0] s_dq_i
);
    wire        rq_have, cw_have, zw_have, u0, u1, u2;
    reg         rq_take = 1'b0, cw_take = 1'b0, zw_take = 1'b0;
    wire [25:0] rq;
    wire [53:0] cw;
    wire [49:0] zw;
    wire [5:0]  cw_n, zw_n;
    nine_queue #(.W(26), .N(4), .NEAR(12)) q0 (.wclk(clk1x), .put(r_put), .din({r_count, r_adr}), .near(u0), .empty(),
        .rclk(sclk), .take(rq_take), .have(rq_have), .dout(rq), .held());
    assign r_room = !u0;
    nine_queue #(.W(54), .N(5), .NEAR(12)) q1 (.wclk(clk1x), .put(c_wr), .din(c_din), .near(c_nearfull), .empty(c_empty),
        .rclk(sclk), .take(cw_take), .have(cw_have), .dout(cw), .held(cw_n));
    nine_queue #(.W(50), .N(5), .NEAR(12)) q2 (.wclk(clk1x), .put(z_wr), .din(z_din), .near(z_nearfull), .empty(z_empty),
        .rclk(sclk), .take(zw_take), .have(zw_have), .dout(zw), .held(zw_n));

    // a word has two columns; colour and depth seldom share a bank
    function automatic [1:0] bank(input [17:0] w); bank = w[9:8] ^ w[11:10] ^ w[13:12]; endfunction
    function automatic [12:0] row(input [17:0] w); row = {5'd0, w[17:10]}; endfunction

    localparam [2:0] START = 0, PICK = 1, RD = 2, WR = 3, REF = 4;
    reg  [2:0]  st = START;
    reg  [13:0] cnt = 14'd0;
    reg  [3:0]  open = 4'd0;
    reg  [12:0] orow [0:3];
    reg  [2:0]  hold = 3'd0;                    // clocks until the next row command or column
    reg  [2:0]  since_r = 3'd7;                 // since the last read: a write must wait for its data
    reg  [2:0]  since_w = 3'd7;                 // since the last write: a precharge must wait
    reg  [3:0]  ras [0:3];                      // clocks since each row was opened
    reg  [17:0] w = 18'd0;
    reg  [7:0]  left = 8'd0;
    reg         half = 1'b0, from_z = 1'b0, due = 1'b0;
    reg  [31:0] wd = 32'd0;
    reg  [3:0]  wb = 4'd0;
    reg  [9:0]  rfc = 10'd0;
    reg  [CL:0] coming = 0, second = 0;       // the answers on their way, and which half
    wire [1:0]  b = bank(w);
    // whether w's row is open: known at once when it is the last word's, else a clock later
    reg         hit = 1'b0, chk = 1'b0;
    reg         many = 1'b0;
    always @(posedge sclk) many <= cw_n >= 6'd8 || zw_n >= 6'd8;
    reg         batch = 1'b0;                   // writing until the queues are empty
    integer     i;
    reg  [15:0] lo = 16'd0;
    reg         rput = 1'b0;
    reg  [31:0] rd = 32'd0;
    always @(posedge sclk) begin
        {s_ras_n, s_cas_n, s_we_n} <= 3'b111; s_dq_oe <= 1'b0; s_dqm <= 2'b00;
        rq_take <= 1'b0; cw_take <= 1'b0; zw_take <= 1'b0; rput <= 1'b0;
        if (hold != 0) hold <= hold - 1'b1;
        if (since_r != 7) since_r <= since_r + 1'b1;
        if (since_w != 7) since_w <= since_w + 1'b1;
        for (i = 0; i < 4; i = i + 1) if (ras[i] != 15) ras[i] <= ras[i] + 1'b1;
        rfc <= rfc == 10'd560 ? 10'd0 : rfc + 1'b1;
        if (rfc == 10'd560) due <= 1'b1;
        coming <= coming << 1; second <= second << 1;
        if (coming[CL]) begin if (second[CL]) begin rput <= 1'b1; rd <= {s_dq_i, lo}; end else lo <= s_dq_i; end
        if (chk) begin hit <= open[b] && orow[b] == row(w); chk <= 1'b0; end
        case (st)
            START: begin                        // precharge, eight refreshes, the mode
                cnt <= cnt + 1'b1; open <= 4'd0;
                if (cnt == INIT) begin {s_ras_n, s_cas_n, s_we_n} <= 3'b010; s_a <= 13'h400; end
                if (cnt > INIT && cnt <= INIT + 64 && cnt[2:0] == 3'd7) {s_ras_n, s_cas_n, s_we_n} <= 3'b001;
                if (cnt == INIT + 80) begin {s_ras_n, s_cas_n, s_we_n} <= 3'b000; s_ba <= 2'd0; s_a <= CL << 4; end
                if (cnt == INIT + 84) st <= PICK;
            end
            PICK: begin
                chk <= 1'b1;
                if (due) begin
                    if (hold == 0 && since_w >= 2 && since_r >= 3 && ras[0] > 3 && ras[1] > 3 && ras[2] > 3 && ras[3] > 3) begin
                        {s_ras_n, s_cas_n, s_we_n} <= 3'b010; s_a <= 13'h400; open <= 4'd0; hold <= 3'd1; st <= REF;
                    end
                end else if (rq_have && !rq_take && !((many || batch) && (cw_have || zw_have))) begin
                    {left, w} <= rq; rq_take <= 1'b1; half <= 1'b0; st <= RD; batch <= 1'b0;
                end else if (cw_have && !cw_take || zw_have && !zw_take) begin
                    from_z <= !(cw_have && !cw_take);
                    if (cw_have && !cw_take) begin {wb, w, wd} <= cw; cw_take <= 1'b1; end
                    else begin wb <= 4'hf; {w, wd} <= zw; zw_take <= 1'b1; end
                    if (many) batch <= 1'b1;
                    half <= 1'b0; st <= WR;
                end else if (!cw_have && !zw_have) batch <= 1'b0;
            end
            REF: if (hold == 0) begin {s_ras_n, s_cas_n, s_we_n} <= 3'b001; hold <= 3'd6; due <= 1'b0; st <= PICK; end
            RD, WR: if (hold == 0 && !chk) begin
                s_ba <= b;
                if (hit) begin
                    s_a <= {4'd0, w[7:0], half};
                    if (st == RD) begin
                        {s_ras_n, s_cas_n, s_we_n} <= 3'b101; coming[0] <= 1'b1; second[0] <= half; since_r <= 3'd0;
                        half <= !half;
                        if (half) begin
                            w <= w + 1'b1; left <= left - 1'b1; chk <= &w[7:0];
                            if (left == 0) begin
                                // straight on to the next run
                                if (rq_have && !rq_take && !due && !many) begin {left, w} <= rq; rq_take <= 1'b1; chk <= rq[17:8] != w[17:8]; end else st <= PICK;
                            end
                        end
                    end else if (since_r >= CL + 1) begin
                        {s_ras_n, s_cas_n, s_we_n} <= 3'b100; s_dq_oe <= 1'b1; since_w <= 3'd0;
                        s_dq_o <= half ? wd[31:16] : wd[15:0]; s_dqm <= half ? ~wb[3:2] : ~wb[1:0];
                        half <= !half;
                        if (half) begin
                            if (!due && cw_have && !cw_take && (batch || !rq_have)) begin {wb, w, wd} <= cw; cw_take <= 1'b1; chk <= cw[49:40] != w[17:8]; end
                            else if (!due && zw_have && !zw_take && (batch || !rq_have)) begin wb <= 4'hf; {w, wd} <= zw; zw_take <= 1'b1; chk <= zw[49:40] != w[17:8]; end
                            else st <= PICK;
                        end
                    end
                end else if (open[b]) begin
                    if (since_w >= 2 && since_r >= 2 && ras[b] > 3) begin {s_ras_n, s_cas_n, s_we_n} <= 3'b010; s_a <= 13'd0; open[b] <= 1'b0; hold <= 3'd1; end
                end else begin
                    {s_ras_n, s_cas_n, s_we_n} <= 3'b011; s_a <= row(w); orow[b] <= row(w); open[b] <= 1'b1; ras[b] <= 4'd0; hold <= 3'd1; hit <= 1'b1;
                end
            end
            default: st <= START;
        endcase
        if (srst) begin st <= START; cnt <= 14'd0; end
    end
    initial for (i = 0; i < 4; i = i + 1) begin orow[i] = 13'd0; ras[i] = 4'd15; end
    nine_queue #(.W(32), .N(4), .NEAR(8)) q3 (.wclk(sclk), .put(rput), .din(rd), .near(), .empty(),
        .rclk(clk1x), .take(r_have), .have(r_have), .dout(r_data), .held());
endmodule

// a queue between two clocks, 2^N deep; `near` at NEAR of them, `empty` once all are taken
module nine_queue #(parameter integer W = 8, N = 4, NEAR = 8) (
    input  wire wclk, put, input wire [W-1:0] din, output reg near = 1'b0, output wire empty,
    input  wire rclk, take, output wire have, output wire [W-1:0] dout, output wire [N:0] held
);
    (* ram_style = "distributed" *) reg [W-1:0] m [0:(1<<N)-1];
    reg [N:0] w = 0, wg = 0, r = 0, rg = 0;
    (* async_reg = "true" *) reg [N:0] wg1 = 0, wg2 = 0, rg1 = 0, rg2 = 0;
    wire [N:0] wn = w + put, rn = r + take;
    reg  [N:0] rb, wb;
    integer i;
    always @* for (i = 0; i <= N; i = i + 1) begin rb[i] = ^(rg2 >> i); wb[i] = ^(wg2 >> i); end
    wire [N:0] used = wn - rb;
    wire [N:0] now = w - rb;
    assign empty = w == rb;
    always @(posedge wclk) begin
        if (put) m[w[N-1:0]] <= din;
        w <= wn; wg <= wn ^ (wn >> 1); rg1 <= rg; rg2 <= rg1;
        near <= used >= NEAR;
`ifdef SIM
        if (put && now[N]) begin $display("a ninth-bit queue ran over"); $finish; end
`endif
    end
    always @(posedge rclk) begin wg1 <= wg; wg2 <= wg1; r <= rn; rg <= rn ^ (rn >> 1); end
    assign have = wg2 != rg;
    assign dout = m[r[N-1:0]];
    assign held = wb - r;
endmodule

`ifdef SIM
// The chip, and its rules at 75 MHz: it says so and stops if one is broken.
module sdram_chip #(parameter integer CL = 3) (
    input  wire clk, ras_n, cas_n, we_n, input wire [1:0] ba, input wire [12:0] a, input wire [1:0] dqm,
    input  wire [15:0] dq_i, input wire dq_oe, output reg [15:0] dq_o = 16'd0
);
    reg [15:0] m [0:(1<<19)-1] /*verilator public_flat_rw*/;
    reg [3:0]  open = 0;
    reg [12:0] rw [0:3];
    integer    t = 0, act [0:3], pre [0:3], wrt [0:3], ref_t = 0, lastref = 0, i, up = 0;
    reg [15:0] p [0:7];
    reg [7:0]  pv = 0;
    reg [31:0] reads = 0, writes = 0, acts = 0;
    initial for (i = 0; i < 4; i = i + 1) begin act[i] = -99; pre[i] = -99; wrt[i] = -99; rw[i] = 0; end
    task bad(input [8*24-1:0] why); begin $display("sdram: %0s at %0d", why, t); $finish; end endtask
    wire [18:0] at = {rw[ba][7:0], ba, a[8:0]};
    always @(posedge clk) begin
        t <= t + 1;
        for (i = 1; i < 8; i = i + 1) p[i] <= p[i-1];
        pv <= pv << 1;
        dq_o <= pv[CL-2] ? p[CL-2] : 16'hdead;
        case ({ras_n, cas_n, we_n})
            3'b011: begin
                if (open[ba]) bad("row already open");
                if (t - pre[ba] < 2) bad("tRP"); if (t - ref_t < 6) bad("tRFC");
                open[ba] <= 1; rw[ba] <= a; act[ba] <= t; acts <= acts + 1;
            end
            3'b010: begin
                if (a[10]) begin for (i = 0; i < 4; i = i + 1) begin if (open[i] && t - act[i] < 4) bad("tRAS"); if (t - wrt[i] < 2) bad("tWR"); pre[i] <= t; end open <= 0; end
                else begin if (t - act[ba] < 4) bad("tRAS"); if (t - wrt[ba] < 2) bad("tWR"); open[ba] <= 0; pre[ba] <= t; end
            end
            3'b001: begin if (open != 0) bad("refresh, rows open"); for (i = 0; i < 4; i = i + 1) if (t - pre[i] < 2) bad("tRP"); ref_t <= t; if (up > 20 && t - ref_t > 700) bad("refresh late"); up <= up + 1; end
            3'b101: begin
                if (!open[ba]) bad("read, row closed"); if (t - act[ba] < 2) bad("tRCD");
                p[0] <= m[at]; pv[0] <= 1; reads <= reads + 1;
            end
            3'b100: begin
                if (!open[ba]) bad("write, row closed"); if (t - act[ba] < 2) bad("tRCD"); if (!dq_oe) bad("write, no data"); if (pv[CL-1:0] != 0) bad("bus shared");
                if (!dqm[0]) m[at][7:0] <= dq_i[7:0]; if (!dqm[1]) m[at][15:8] <= dq_i[15:8]; wrt[ba] <= t; writes <= writes + 1;
            end
            default: ;
        endcase
    end
endmodule
`endif
`default_nettype wire

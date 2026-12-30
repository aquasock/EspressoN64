// SPDX-License-Identifier: GPL-3.0-or-later
// The system side of the CPU: exceptions, the system registers, the TLB, CACHE, and what goes to the I/O. It does one
// thing at a time, in steps, while the pipeline waits. The registers and the TLB are in one block RAM of 64 bits:
//   0 the registers by their numbers, 7 the last value written to any | 32 the TLB's tags | 64 its two pages
//   a tag is {region, 6 bits of the mask, 16'd0, VPN2, G, 4'd0, ASID}, the pages {14'd0, odd, even}, each {frame, C, D, V}
// Status, Cause, Count, Compare, Random, Wired, Index and the ASID are registers of their own, or have a copy there.
`default_nettype none
module sys (
    input  wire clk, rst, input wire cnt,               // Count's steps, 46.875 MHz
    input  wire [4:0] ip,                               // the interrupts from outside
    // the core's word from W: run again, and why
    input  wire rp_r, rp_x, rp_w, rp_o, rp_i, rp_st, rp_ds, input wire [4:0] rp_xc, input wire [1:0] rp_ce, input wire rp_dw, input wire [31:0] rp_pc, rp_va, input wire [28:0] rp_pa,
    input  wire c_v, c_sy, input wire [4:0] sy_op, sy_rd, input wire [63:0] sy_d, input wire [31:0] sy_a, input wire [28:12] sy_p, input wire kill, output reg busy,
    output reg  hold, sj, output reg [31:0] sj_pc, output reg irq, output reg [1:0] mode, output reg b64, output wire fr, output wire [3:0] cu, output reg llbit,
    input  wire mf_v, mf_d, input wire [4:0] mf_rd, output reg mf_ok, output reg [63:0] mf_q,
    output reg  ut_i, ut_d, ut_clr, output wire [31:12] ut_va, output reg [28:12] ut_pa, output reg ut_c, ut_o, ut_w,
    output reg  ci_i, ci_d, output wire [13:4] ci_a, input wire ci_ok,
    // stores to the I/O, and its answers to the core
    input  wire s_io, input wire [28:3] s_a, input wire [63:0] s_d, input wire [7:0] s_be, output reg io_full,
    output reg  o_v, output reg o_i, output wire [28:4] o_a, output wire [1:0] o_x, output wire [127:0] o_q, input wire o_ok,
    output wire q_sync, input wire q_empty,             // l2's stores go before
    output reg  io_v, io_we, output reg [28:2] io_a, output reg [31:0] io_d, output reg [3:0] io_be, input wire io_r, input wire io_rv, input wire [31:0] io_q
);
    integer k;
    // ------------------------------------------------ registers
    reg [31:0] sr, count, compare; reg [4:0] xc; reg [1:0] ce; reg bd, ip7; reg [1:0] sw; reg [4:0] ipr; reg [7:0] asid; reg [5:0] rnd, wired, index; reg pf;
    wire       exl = sr[1], erl = sr[2];
    assign     cu = sr[31:28], fr = sr[26];
    wire [31:0] cause = {bd, 1'b0, ce, 12'd0, ip7, ipr, sw, 1'b0, xc, 2'b00};
    always @(posedge clk) begin
        mode <= exl || erl ? 2'd0 : sr[4] ? 2'd2 : {1'b0, sr[3]}; b64 <= exl || erl || sr[4:3] == 2'd0 ? sr[7] : sr[4] ? sr[5] : sr[6];
        irq <= !rst && sr[0] && !exl && !erl && |(sr[15:8] & cause[15:8]) && !hold && !busy; ipr <= ip;
    end
    // ------------------------------------------------ the RAM
    (* ram_style = "block", no_rw_check *) reg [63:0] cr [0:127];
    initial begin for (k = 0; k < 128; k = k + 1) cr[k] = 64'd0; for (k = 32; k < 64; k = k + 1) cr[k] = 64'h4000000000000000; cr[15] = 64'hb22; cr[16] = 64'h7006e463; end   // region 1 is nobody's
    reg  [6:0] ra, wa; reg we; reg [63:0] wd, q;
    always @(posedge clk) begin q <= cr[ra]; if (we) cr[wa] <= wd; end
    // ------------------------------------------------ steps
    localparam IDLE = 0, EXC = 1, WALK = 2, PAGE = 3, MT = 4, MF = 5, TW = 6, TR = 7, ERET = 8, CA = 9, LL = 10, IOR = 11, PROBE = 12, END = 13, PRE = 14;
    reg  [3:0]  s; reg [5:0] n;
    reg  [31:0] va, epc; reg [28:12] sp; reg [63:0] v; reg [4:0] rd, op; reg isi, isst, dw64, ds, refill; reg [4:0] code; reg [1:0] cop;
    reg  [28:0] key; reg [5:0] m6; reg gl; reg [24:0] lo0;   // the TLB's tag being looked for or made
    assign      ut_va = va[31:12], ci_a = va[13:4];
    // compare: a tag a clock, three clocks behind its address
    wire [11:0] tm = {{2{q[61]}}, {2{q[60]}}, {2{q[59]}}, {2{q[58]}}, {2{q[57]}}, {2{q[56]}}};
    reg         h_r, h_a, h_b, h_v;
    always @(posedge clk) begin
        h_r <= q[63:62] == key[28:27]; h_a <= ((q[39:25] ^ key[26:12]) == 15'd0) && (((q[24:19] ^ key[11:6]) & ~tm[11:6]) == 6'd0); h_b <= ((q[18:13] ^ key[5:0]) & ~tm[5:0]) == 6'd0 && (q[12] || q[7:0] == asid);
        h_v <= (s == WALK || s == PROBE) && n >= 6'd2 && n < 6'd34;
        // the mask of the tag that is hit, or that is being made
        if ((s == WALK && !hit) || (s == TR && n == 6'd1)) m6 <= q[61:56]; else if (s == TW && n == 6'd2) m6 <= {q[24], q[22], q[20], q[18], q[16], q[14]};
    end
    wire        hit = h_v && h_r && h_a && h_b;
    wire [5:0]  hx = n - 6'd3;
    // the page of the two, and its frame
    wire        odd = m6[5] ? va[24] : m6[4] ? va[22] : m6[3] ? va[20] : m6[2] ? va[18] : m6[1] ? va[16] : m6[0] ? va[14] : va[12];
    wire [24:0] pg = odd ? q[49:25] : q[24:0];
    wire [11:0] pm = {{2{m6[5]}}, {2{m6[4]}}, {2{m6[3]}}, {2{m6[2]}}, {2{m6[1]}}, {2{m6[0]}}};
    wire [19:0] pf_ = {pg[24:17], (pg[16:5] & ~pm) | (va[23:12] & pm)};
    // what a register keeps of a value
    reg  [63:0] mk;
    always @* case (rd)
        0: mk = 64'h8000003f; 2, 3: mk = 64'h3fffffff; 4: mk = 64'hffffffffff800000; 5: mk = 64'h01ffe000; 6: mk = 64'h3f; 10: mk = 64'hc00000ffffffe0ff; 14, 30: mk = ~64'd0;
        16: mk = 64'h0f00800f; 17: mk = 64'hffffffff; 18: mk = 64'hfffffffb; 19: mk = 64'hf; 20: mk = 64'hfffffffe00000000; 26: mk = 64'hff; 28: mk = 64'h0fffffc0; default: mk = 64'd0;
    endcase
    wire        lat = rd == 5'd7 || (rd[4:3] == 2'd2 && rd[2:0] >= 3'd5) || rd == 5'd24 || rd == 5'd25 || rd == 5'd31;      // those that are not there
    wire        ax = code == 5'd4 || code == 5'd5 || code == 5'd1 || code == 5'd2 || code == 5'd3;                         // it has an address
    reg  [63:0] x;
    reg  [4:0]  tx; always @(posedge clk) if (s == IDLE) tx <= sy_rd[2] ? rnd[4:0] : index[4:0];
    reg         io_req;
    always @(posedge clk) begin
        we <= 1'b0; sj <= 1'b0; mf_ok <= 1'b0; ut_i <= 1'b0; ut_d <= 1'b0; ut_clr <= 1'b0; io_req <= 1'b0; n <= n + 6'd1;
        if (cnt) begin count <= count + 32'd1; if (count + 32'd1 == compare) ip7 <= 1'b1; end
        if (c_v) rnd <= rnd == wired || rnd == 6'd0 ? 6'd31 : rnd - 6'd1;
        case (s)
        IDLE: begin
            n <= 6'd0; busy <= 1'b0;
            if (c_sy) begin
                busy <= 1'b1; rd <= sy_rd; op <= sy_op; v <= sy_op[0] ? sy_d : {{32{sy_d[31]}}, sy_d[31:0]}; va <= sy_a; sp <= sy_p;
                s <= sy_op[1] ? END : sy_op[4] ? LL : sy_op[3] ? CA : sy_op[2] ? MT : sy_rd == 5'd1 ? TR : sy_rd[4:3] == 2'd3 ? ERET : sy_rd[3] ? PRE : TW;
                ra <= sy_op[4:2] == 3'd0 && sy_rd == 5'd1 ? {2'd1, index[4:0]} : sy_rd[4:3] == 2'd3 ? (erl ? 7'd30 : 7'd14) : 7'd10;
            end else if (mf_v && !mf_ok) begin if (!kill) s <= MF; rd <= mf_rd; ra <= {2'd0, mf_rd}; dw64 <= mf_d; end
        end
        EXC: begin                                      // BadVAddr, EntryHi, EPC
            if (n == 0) begin we <= ax; wa <= 7'd8; wd <= {{32{va[31]}}, va}; end
            if (n == 1) begin we <= ax; wa <= 7'd10; wd <= {{2{va[31]}}, 22'd0, {8{va[31]}}, va[31:13], 5'd0, asid}; end
            if (n == 2) begin we <= !exl; wa <= 7'd14; wd <= {{32{epc[31]}}, epc}; if (!exl) bd <= ds; sr[1] <= 1'b1; xc <= code; ce <= cop; refill <= refill && !exl; end
            if (n == 3) begin sj <= 1'b1; sj_pc <= {sr[22] ? 24'hbfc002 : 24'h800000, refill ? {b64, 7'd0} : 8'h80} + (refill ? 32'd0 : 32'h100); s <= END; end
        end
        END: begin hold <= 1'b0; busy <= 1'b0; s <= IDLE; end
        PRE: if (n == 6'd1) begin key <= {q[63:62], q[39:13]}; n <= 6'd0; s <= PROBE; end
        WALK, PROBE: begin
            ra <= {2'd1, n[4:0]};
            if (hit) begin
                if (s == WALK) begin s <= PAGE; n <= 6'd0; ra <= {2'd2, hx[4:0]}; end
                else begin s <= END; index <= hx; pf <= 1'b0; we <= 1'b1; wa <= 7'd0; wd <= {58'd0, hx}; end
            end else if (n == 6'd35) begin
                if (s == WALK) begin s <= EXC; n <= 6'd0; code <= isst ? 5'd3 : 5'd2; refill <= 1'b1; end
                else begin s <= END; index <= 6'd0; pf <= 1'b1; we <= 1'b1; wa <= 7'd0; wd <= 64'h80000000; end
            end
        end
        PAGE: if (n == 6'd2) begin
            ut_pa <= pf_[16:0]; ut_c <= pg[4:2] == 3'd2; ut_o <= pf_[19:11] != 9'd0; ut_w <= pg[1];
            n <= 6'd0; refill <= 1'b0; cop <= 2'd0;
            if (!pg[0] || (isst && !pg[1])) begin s <= EXC; code <= !pg[0] ? (isst ? 5'd3 : 5'd2) : 5'd1; end
            else begin s <= END; ut_i <= isi; ut_d <= !isi; end
        end
        MT: begin
            if (n == 0) begin we <= mk != 64'd0; wa <= {2'd0, rd}; wd <= (v & mk) | (rd == 5'd16 ? 64'h70066460 : 64'd0); end
            if (n == 1) begin
                we <= 1'b1; wa <= 7'd7; wd <= v; s <= END;
                case (rd)
                0: begin index <= v[5:0]; pf <= v[31]; end
                6: begin wired <= v[5:0]; rnd <= 6'd31; end
                9: begin count <= v[31:0]; end
                10: begin asid <= v[7:0]; ut_clr <= 1'b1; end
                11: begin compare <= v[31:0]; ip7 <= 1'b0; end
                12: sr <= v[31:0] & 32'hff57ffff;
                13: sw <= v[9:8];
                default: ;
                endcase
            end
        end
        MF: begin                                       // a register read: Context and XContext have a part of BadVAddr in them
            if (n == 0) ra <= lat ? 7'd7 : {2'd0, rd};
            if (n == 1) ra <= 7'd8;
            if (n == 2) x <= rd == 5'd1 ? {58'd0, rnd} : rd == 5'd9 ? {32'd0, count} : rd == 5'd11 ? {32'd0, compare} : rd == 5'd12 ? {32'd0, sr} : rd == 5'd13 ? {32'd0, cause} : q;
            if (n == 3) begin mf_ok <= 1'b1; mf_q <= {dw64 ? x[63:32] : {32{x[31]}}, x[31:0]}; s <= IDLE;
                if (rd == 5'd4) mf_q[22:4] <= q[31:13];
                if (rd == 5'd20) begin mf_q[31:4] <= {q[62], q[39:13]}; if (dw64) mf_q[32] <= q[63]; else mf_q[63:32] <= {32{q[62]}}; end
            end
        end
        TW: begin                                       // TLBWI, TLBWR: EntryHi, PageMask and the two EntryLo together
            ra <= n == 0 ? 7'd5 : n == 1 ? 7'd2 : 7'd3;
            if (n == 1) key <= {q[63:62], q[39:13]};
            if (n == 3) begin lo0 <= q[25:1]; gl <= q[0]; end
            if (n == 4) begin we <= 1'b1; wa <= {2'd2, tx}; wd <= {14'd0, q[25:1], lo0}; gl <= gl && q[0]; end
            if (n == 5) begin we <= 1'b1; wa <= {2'd1, tx}; wd <= {key[28:27], m6, 16'd0, key[26:12], key[11:0] & ~pm, gl, 4'd0, asid}; ut_clr <= 1'b1; s <= END; end
        end
        TR: begin                                       // TLBR: and apart again
            ra <= {2'd2, index[4:0]};
            if (n == 1) begin we <= 1'b1; wa <= 7'd10; wd <= {q[63:62], 22'd0, q[39:13], 5'd0, q[7:0]}; asid <= q[7:0]; gl <= q[12]; end
            if (n == 2) begin we <= 1'b1; wa <= 7'd5; wd <= {39'd0, pm, 13'd0}; end
            if (n == 3) begin we <= 1'b1; wa <= 7'd2; wd <= {38'd0, q[24:0], gl}; end
            if (n == 4) begin we <= 1'b1; wa <= 7'd3; wd <= {38'd0, q[49:25], gl}; ut_clr <= 1'b1; s <= END; end
        end
        ERET: if (n == 6'd2) begin if (erl) sr[2] <= 1'b0; else sr[1] <= 1'b0; llbit <= 1'b0; sj_pc <= q[31:0]; end
              else if (n == 6'd4) begin sj <= 1'b1; s <= END; end           // the mode is in force
        CA: begin                                       // all caches are written through: whatever is asked, forget the line; but not for Create_Dirty_Exclusive and Hit_Write_Back
            if (n == 0) begin ci_i <= rd[1:0] == 2'd0 && rd[4:2] != 3'd1; ci_d <= rd[1:0] == 2'd1 && rd[4:2] != 3'd1 && rd[4:2] != 3'd3 && rd[4:2] != 3'd6; end
            else if (ci_ok) begin ci_i <= 1'b0; ci_d <= 1'b0; s <= END; end
        end
        LL: begin llbit <= 1'b1; we <= 1'b1; wa <= 7'd17; wd <= {39'd0, sp, va[11:4]}; s <= END; end
        IOR: if (o_v && o_ok) s <= END;
        default: s <= IDLE;
        endcase
        if (kill && s == MF) begin s <= IDLE; mf_ok <= 1'b0; end
        if (rp_r && (rp_x || rp_w || rp_o)) begin
            hold <= 1'b1; n <= 6'd0; va <= rp_va; epc <= rp_pc; ds <= rp_ds; isi <= rp_i; isst <= rp_st; code <= rp_xc; cop <= rp_ce; refill <= 1'b0; dw64 <= rp_dw;
            key <= {{2{rp_va[31]}}, {8{rp_va[31]}}, rp_va[31:13]};
            s <= rp_x ? EXC : rp_w ? WALK : IOR; io_req <= !rp_x && !rp_w;
        end
        if (rst) begin
            s <= IDLE; hold <= 1'b0; busy <= 1'b0; sr <= 32'h70400004; count <= 32'd0; compare <= 32'hffffffff; ip7 <= 1'b0; xc <= 5'd0; ce <= 2'd0; bd <= 1'b0; sw <= 2'd0; asid <= 8'd0; rnd <= 6'd31; wired <= 6'd0; index <= 6'd0; pf <= 1'b0;
            llbit <= 1'b0; we <= 1'b0; ci_i <= 1'b0; ci_d <= 1'b0;
        end
    end
    // ------------------------------------------------ the I/O: words. Stores wait in a queue of 8, and for l2's before them
    (* ram_style = "distributed" *) reg [97:0] fq [0:7]; reg [2:0] fw, fo_; reg [3:0] fn; reg f2;
    wire [97:0] fo = fq[fo_];
    reg         r_on; reg [1:0] r_n, r_g; reg [2:0] dly; reg [127:0] r_q; reg [28:4] r_a; reg [3:2] r_w; reg r_i, r_d; reg [1:0] r_x; reg r_all; reg [28:0] p_a;
    wire        idle = !io_v || io_r;
    assign      o_a = r_a, o_x = r_x, o_q = r_q, q_sync = fn != 4'd0 || r_on;
    wire        hi_ = !f2 && fo[7:4] != 4'd0;           // the upper word first
    wire        one = fo[7:4] == 4'd0 || fo[3:0] == 4'd0 || f2;
    wire        st_go = idle && fn != 4'd0 && q_empty && dly == 3'd0;
    always @(posedge clk) begin
        if (s_io) begin fq[fw] <= {s_a, s_d, s_be}; fw <= fw + 3'd1; end
        dly <= s_io || io_req ? 3'd7 : dly - {2'd0, dly != 3'd0};      // l2 has not seen what went before it yet
        if (io_r) io_v <= 1'b0;
        if (st_go) begin
            io_v <= 1'b1; io_we <= 1'b1; io_a <= {fo[97:72], !hi_}; io_d <= hi_ ? fo[71:40] : fo[39:8]; io_be <= hi_ ? fo[7:4] : fo[3:0];
            f2 <= !one; if (one) fo_ <= fo_ + 3'd1;
        end else if (idle && r_on && fn == 4'd0 && q_empty && dly == 3'd0 && !r_all) begin
            io_v <= 1'b1; io_we <= 1'b0; io_a <= {r_a, r_i ? r_n : r_d ? {r_w[3], r_n[0]} : r_w}; io_be <= 4'hf; r_n <= r_n + 2'd1; r_all <= r_n == (r_i ? 2'd3 : {1'b0, r_d});
        end
        fn <= fn + {3'd0, s_io} - {3'd0, st_go && one};
        io_full <= fn >= 4'd3;
        // the answer: a word is repeated over the line
        if (io_rv) begin r_g <= r_g + 2'd1; if (r_i) r_q <= {r_q[95:0], io_q}; else if (r_d) r_q <= {2{r_q[31:0], io_q}}; else r_q <= {4{io_q}}; if (r_g == (r_i ? 2'd3 : {1'b0, r_d})) begin o_v <= 1'b1; o_i <= r_i; end end
        if (o_v && o_ok) begin o_v <= 1'b0; r_on <= 1'b0; end
        if (io_req) begin r_on <= 1'b1; r_all <= 1'b0; r_n <= 2'd0; r_g <= 2'd0; r_a <= p_a[28:4]; r_w <= p_a[3:2]; r_i <= isi; r_d <= dw64; r_x <= isi ? va[13:12] : {1'b0, va[12]}; end
        if (rp_r) p_a <= rp_pa;
        if (rst) begin fw <= 3'd0; fo_ <= 3'd0; fn <= 4'd0; f2 <= 1'b0; io_v <= 1'b0; o_v <= 1'b0; r_on <= 1'b0; r_all <= 1'b0; io_full <= 1'b0; dly <= 3'd0; end
    end
endmodule
`default_nettype wire

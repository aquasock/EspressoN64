// SPDX-License-Identifier: GPL-3.0-or-later
// The RDP's triangles from their three corners, between the AE350, which does the RSP's geometry, and the RDP's command queue.
// What is not a short triangle passes through. A short one is 8 words of 64 bits, its first two bits 10, of 32-bit halves:
//    0 {10, 001 shade texture z, 0, level[2:0], tile[2:0], 16'd0}      1-3 {x, y} of a, b, c, quarter pixels, y rising
//    4-6 {r, g, b, a}      7-9 {s, t}      10-12 z, 10 bits of it a fraction      13-15 1/w, a float
// and becomes the RDP's of 4 to 22. All is multiplications by 1/hy, 1/my, 1/ly, 1/d and 1 / the largest 1/w:
//    h = vc - va, m = vb - va;  d/dx = (h my - m hy) / d,  d/dy = (m hx - h mx) / d,  d/de = h / hy,  v = va - (ya mod 1) d/de
// for each colour, texture coordinate and z, and for the three edges' x as if it were one of them. Values are Q10 until then.
`default_nettype none
module setup (
    input  wire clk, rst,
    input  wire [63:0] in_d, input wire in_v, output wire in_r,
    output wire [63:0] out_d, output wire out_v, input wire out_r
);
    localparam PASS = 3'd0, LOAD = 3'd1, WMAX = 3'd2, WREC = 3'd3, WMUL = 3'd4, RUN = 3'd5, OUT = 3'd6;
    reg [2:0]  st; reg [5:0] left; reg [2:0] n;
    // the stream's own commands: how many words are left of one
    wire [4:0] len = in_d[61:59] == 3'b001 ? 5'd3 + {1'b0, in_d[58], 3'b000} + {1'b0, in_d[57], 3'b000} + {3'b000, in_d[56], 1'b0} : in_d[61:57] == 5'h12 ? 5'd1 : 5'd0;
    wire       mark = st == PASS && left == 0 && in_v && in_d[63:62] == 2'b10;
    reg        o_v; reg [63:0] o_d;
    assign     in_r = st == LOAD || mark || (st == PASS && out_r && !o_v);
    assign     out_v = o_v || (st == PASS && in_v && !mark), out_d = o_v ? o_d : in_d;

    // the short triangle, a RAM of 8 words read half by half
    (* ram_style = "distributed" *) reg [63:0] raw [0:7];
    wire [2:0] wr_a = st == LOAD ? n : 3'd0;
    always @(posedge clk) if (st == LOAD ? in_v : mark) raw[wr_a] <= in_d;
    reg  [3:0]  ra; wire [63:0] rq = raw[ra[3:1]]; wire [31:0] rw = ra[0] ? rq[31:0] : rq[63:32];
    reg  [7:0]  hdr; reg [5:0] lt; reg signed [15:0] ax, ay, bx, by, cx, cy;
    wire        sh = hdr[2], tx = hdr[1], zb = hdr[0];

    wire signed [16:0] hx = cx - ax, hy = cy - ay, mx = bx - ax, my = by - ay, ly = cy - by;
    reg  signed [34:0] dd; wire neg = dd[34]; wire [33:0] da = (dd[33:0] ^ {34{neg}}) + neg;

    // one over: normalised, a guess of 8 bits and two of Newton's steps on one multiplier
    reg  [2:0]  rj, rs; reg rgo; reg [34:0] D; reg [5:0] lz; reg [25:0] rm; reg [26:0] rr; reg [25:0] re; reg r0; reg [23:0] wm;
    (* ram_style = "distributed" *) reg [33:0] rc [0:7];
    integer i;
    reg [7:0] guess [0:127]; initial for (i = 0; i < 128; i = i + 1) guess[i] = (65536 * 2 - 256 * (257 + 2 * i)) / (257 + 2 * i) > 255 ? 255 : (65536 * 2 - 256 * (257 + 2 * i)) / (257 + 2 * i);
    reg [5:0] z; reg [34:0] Dn;
    always @* begin Dn = D; z = 0;
        if (Dn[34:3] == 0) begin z[5] = 1; Dn = Dn << 32; end
        if (Dn[34:19] == 0) begin z[4] = 1; Dn = Dn << 16; end if (Dn[34:27] == 0) begin z[3] = 1; Dn = Dn << 8; end
        if (Dn[34:31] == 0) begin z[2] = 1; Dn = Dn << 4; end if (Dn[34:33] == 0) begin z[1] = 1; Dn = Dn << 2; end if (!Dn[34]) begin z[0] = 1; Dn = Dn << 1; end end
    wire signed [27:0] mr = {1'b0, rr}; wire signed [26:0] me = {1'b0, rs[0] ? rm : re}; wire signed [54:0] mp = mr * me;      // Q25 by Q26, or by Q24
    wire        rdone = rs == 3'd7;
    always @(posedge clk) begin
        dd <= hx * my - hy * mx;
        if (rgo) case (rs)
            3'd0: begin D <= rj == 0 ? {18'd0, hy} : rj == 1 ? {18'd0, my} : rj == 2 ? {18'd0, ly} : rj == 3 ? {1'b0, da} : {wm, 11'd0}; rs <= 3'd1; end
            3'd1: begin lz <= z; rm <= Dn[34:9]; r0 <= D == 0; rs <= 3'd2; end
            3'd2: begin rr <= {2'b01, guess[rm[24:18]], 17'd0}; rs <= 3'd3; end
            3'd3, 3'd5: begin re <= 26'h2000000 - mp[51:27]; rs <= rs + 1'b1; end                   // 2 - m r
            3'd4, 3'd6: begin rr <= mp[50:24]; rs <= rs + 1'b1; end
            default: begin rc[rj] <= {lz, r0 ? 27'd0 : rr, 1'b0}; rs <= 3'd0; rj <= rj + 1'b1; end
        endcase
        if (rst || st == PASS) begin rs <= 0; rj <= 0; end
    end
    always @* rgo = st != PASS && (rj < 4 ? (st != LOAD || n > 3'd3) : rj == 4 && st == WREC);

    // 1/w: each corner's as a share of the largest, Q22
    reg  [7:0]  em; reg [22:0] wa [0:2]; wire [7:0] sd = em - rw[30:23]; reg [23:0] im; reg [1:0] k, k1, k2; reg v1, v2; reg [22:0] wq;
    wire signed [27:0] wr = {1'b0, rr}; wire signed [24:0] ws = {1'b0, im}; wire signed [52:0] wp = wr * ws;

    // the values, a corner a clock and four clocks a value
    reg  [3:0]  it; reg [1:0] ph; reg go;
    localparam S = 4'd4, T = 4'd5, W = 4'd6, Z = 4'd7, L = 4'd8, H = 4'd9, M = 4'd10;
    wire [3:0]  nx = it == L ? H : it == H ? M : it == M ? (sh ? 4'd0 : tx ? S : zb ? Z : 4'd15) : it < 3 ? it + 1'b1 : it == 3 ? (tx ? S : zb ? Z : 4'd15) : it < W ? it + 1'b1 : it == W && zb ? Z : 4'd15;
    wire [1:0]  cn = it == L ? (ph == 0 ? 2'd1 : 2'd2) : it == M ? (ph == 0 ? 2'd0 : 2'd1) : ph;     // the edges' ends
    always @* case (st)
        WMAX, WMUL: ra = 4'd13 + k;
        default:    ra = (it[3] ? 4'd1 : it[2:1] == 2'b10 ? 4'd7 : it == Z ? 4'd10 : 4'd4) + cn;
    endcase
    reg signed [26:0] rv; reg signed [23:0] co; reg signed [27:0] va, vb, a0, a1; reg signed [28:0] h, m;
    wire signed [50:0] pr = rv * co; wire signed [27:0] pv = pr[39:12];
    reg  [6:0]  t1, t3, t4, t5, t7, t8;                            // {valid, value, step} on its way
    reg signed [17:0] U, V; wire signed [46:0] p0 = h * U, p1 = m * V; reg signed [47:0] N; reg signed [27:0] rs1; reg signed [76:0] sum; reg [5:0] ls, ls2; reg signed [31:0] res;
    reg  sw, hv; reg [1:0] sc; reg [3:0] hi; reg signed [31:0] vh;           // h and m are of value hi, and stand for its four steps
    wire [33:0] rq1 = rc[t3[1:0] != 2 ? 3'd3 : t3[5:2] == M ? 3'd1 : t3[5:2] == L ? 3'd2 : 3'd0]; wire signed [27:0] rp = {1'b0, rq1[27:1]};
    wire signed [52:0] q0 = $signed({1'b0, N[22:0]}) * rs1, q1 = $signed(N[47:23]) * rs1;
    wire signed [58:0] sf = $signed(sum[76:18]) >>> (6'd34 - ls2);
    wire signed [31:0] sat = sf[58:31] == {28{sf[58]}} ? sf[31:0] : {sf[58], {31{!sf[58]}}};
    // v = va - (ya mod 1) de; the edge from b has its x at b
    wire [1:0]  fr = t7[5:2] == L ? 2'd0 : ay[1:0];
    wire signed [34:0] fe = (fr[0] ? $signed(res) : 32'sd0) + (fr[1] ? $signed({res, 1'b0}) : 33'sd0); wire signed [35:0] sv = (a1 <<< 6) - (fe >>> 2);
    wire signed [31:0] vv = sv[35:31] == {5{sv[35]}} ? sv[31:0] : {sv[35], {31{!sv[35]}}};
    reg  signed [31:0] wd; reg [3:0] wa_a, we;
    (* ram_style = "distributed" *) reg [31:0] l0 [0:15]; (* ram_style = "distributed" *) reg [31:0] l1 [0:15];
    (* ram_style = "distributed" *) reg [31:0] l2 [0:15]; (* ram_style = "distributed" *) reg [31:0] l3 [0:15];
    // where a result goes: a lane for each of four, {group, v dx de dy}; z and the edges two and two beside each other
    wire [1:0]  fd = t8[1:0] == 0 ? 2'd1 : t8[1:0] == 1 ? 2'd3 : t8[1:0] == 2 ? 2'd2 : 2'd0; wire [3:0] ti = t8[5:2];
    always @(posedge clk) begin
        rv <= it[3] ? {{11{rw[31]}}, rw[31:16]} : it == Z ? rw[26:0] : it == W ? 27'sd32767 : it == S ? {{11{rw[31]}}, rw[31:16]} : it == T ? {{11{rw[15]}}, rw[15:0]}
            : {19'd0, it[1:0] == 0 ? rw[31:24] : it[1:0] == 1 ? rw[23:16] : it[1:0] == 2 ? rw[15:8] : rw[7:0]};
        co <= it[3] ? 24'sh100000 : it == Z ? 24'sh1000 : it[2] ? {2'b00, wa[cn][22:1]} : 24'sh400000;     // half of 1/w, as the N64's: the first line and the pixels beside an edge lie outside the corners, and w is over at 32768
        t1 <= {go && !rst, it, ph};
        if (t1[1:0] == 0) va <= pv; if (t1[1:0] == 1) vb <= pv;
        if (t1[1:0] == 2) begin h <= pv - va; m <= vb - va; a0 <= va; hi <= t1[5:2]; end
        if (t1[6] && t1[1:0] == 2) begin hv <= 1'b1; sc <= 2'd0; end else begin sc <= sc + 1'b1; if (sc == 3) hv <= 1'b0; end
        if (sc == 3) a1 <= a0;
        t3 <= {hv && !rst, hi, sc};                                             // d/dx, d/dy, d/de and v, which waits for d/de
        U <= sc == 0 ? my : sc == 1 ? mx : 17'sd1; V <= sc == 0 ? hy : sc == 1 ? hx : 17'sd0; sw <= sc == 0 ? neg : sc == 1 ? !neg : 1'b0;
        N <= p0 - p1; t4 <= t3; rs1 <= sw ? -rp : rp; ls <= rq1[33:28];
        sum <= (q1 <<< 23) + q0; ls2 <= ls; t5 <= t4;
        res <= sat; t7 <= t5;
        vh <= vv; wd <= t7[1:0] == 3 ? vh : res; t8 <= t7;
        if (t8[6]) begin
            if (ti[3] ? t8[1:0] == 3 : ti == Z ? !fd[0] : ti[1:0] == 0) l0[la] <= wd;
            if (ti[3] ? t8[1:0] == 2 : ti == Z ? fd[0] : ti[1:0] == 1) l1[la] <= wd;
            if (!ti[3] && ti[1:0] == 2) l2[la] <= wd;
            if (ti < 4 && ti[1:0] == 3) l3[la] <= wd;
        end
    end
    wire [3:0] la = ti[3] ? {2'd2, ti[1:0]} : ti == Z ? {3'b110, fd[1]} : {1'b0, ti[2], fd};

    // out: the head, the edges, the colours, the texture, z
    reg  [4:0]  on; wire [3:0] oa = on < 5'd4 ? {2'd2, on[1:0] - 2'd1} : on[4] && on[3] ? {3'b110, on[0]} : {1'b0, on[4], on[2], on[0]};
    wire [31:0] y0 = l0[oa], y1 = l1[oa], y2 = l2[oa], y3 = l3[oa]; wire lo = on[1];
    wire [4:0]  a_e = sh ? 5'd8 : a_s, a_s = tx ? 5'd16 : a_t, a_t = zb ? 5'd24 : 5'd31;
    wire [4:0]  on1 = on == 5'd3 ? a_e : on == 5'd15 ? a_s : on == 5'd23 ? a_t : on == 5'd25 ? 5'd31 : on + 1'b1;
    wire        ofree = !o_v || out_r;
    always @(posedge clk) begin
        if (out_r) o_v <= 1'b0;
        if (st == PASS && in_v && in_r && !mark) left <= left != 0 ? left - 1'b1 : {1'b0, len};
        v1 <= st == WMUL && k != 3; k1 <= k; v2 <= v1; k2 <= k1;
        im <= sd > 23 ? 24'd0 : {1'b1, rw[22:0]} >> sd[4:0]; wq <= wp[49:27]; if (v2) wa[k2] <= wq;
        case (st)
            PASS: if (mark) begin hdr <= in_d[63:56]; lt <= in_d[53:48]; ax <= in_d[31:16]; ay <= in_d[15:0]; n <= 3'd1; st <= LOAD; end
            LOAD: if (in_v) begin n <= n + 1'b1; if (n == 1) {bx, by, cx, cy} <= in_d; if (n == 7) begin st <= tx ? WMAX : RUN; k <= 0; wm <= 0; em <= 0; it <= L; ph <= 0; go <= 0; end end
            WMAX: begin if (rw[30:0] > {em, wm[22:0]}) begin em <= rw[30:23]; wm <= {1'b1, rw[22:0]}; end k <= k + 1'b1; if (k == 2) begin k <= 0; st <= WREC; end end
            WREC: if (rj == 4 && rdone) st <= WMUL;
            WMUL: begin if (k != 3) k <= k + 1'b1; else if (!v1 && !v2) st <= RUN; end
            RUN: begin
                if (!go) begin if (rj >= 4 && it != 4'd15) go <= 1'b1; end
                else begin ph <= ph + 1'b1; if (ph == 3) begin it <= nx; if (nx == 4'd15) go <= 1'b0; end end
                if (it == 4'd15 && !go && {t1[6], hv, t3[6], t4[6], t5[6], t7[6], t8[6]} == 0) begin st <= OUT; on <= 0; end end
            OUT: if (ofree) begin
                if (on == 5'd31) begin if (!o_v || out_r) st <= PASS; end
                else begin
                    o_v <= 1'b1; on <= on1;
                    o_d <= on == 0 ? {2'b11, hdr[5:0], neg, 1'b0, lt, 2'd0, cy[13:0], 2'd0, by[13:0], 2'd0, ay[13:0]} : on < 4 || on[4:3] == 2'b11 ? {y0, y1}
                         : lo ? {y0[15:0], y1[15:0], y2[15:0], on[4] ? 16'd0 : y3[15:0]} : {y0[31:16], y1[31:16], y2[31:16], on[4] ? 16'd0 : y3[31:16]};
                end end
            default: st <= PASS;
        endcase
        if (rst) begin st <= PASS; left <= 0; o_v <= 0; go <= 0; end
    end
endmodule

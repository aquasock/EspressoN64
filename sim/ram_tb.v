// SPDX-License-Identifier: GPL-3.0-or-later
// n64_dpram on Gowin's own block RAM models against its SIM form (n64_dpram_ref,
// renamed by ram_test.sh), in every shape the console uses.
`timescale 1ns/1ps
module pair #(parameter W = 8, D = 10, SEED = 1) (output reg done = 0, output reg [31:0] bad = 0, output reg [31:0] seen = 0);
    reg ca = 0, cb = 0; always #7.5 ca = ~ca; initial #2.1 forever #5 cb = ~cb;
    reg cea = 0, ceb = 0, wea = 0, web = 0; reg [D-1:0] aa = 0, ab = 0; reg [W-1:0] da = 0, db = 0;
    wire [W-1:0] qa, qb, ra, rb;
    n64_dpram #(.W(W), .D(D)) g (ca, cea, wea, aa, da, qa, cb, ceb, web, ab, db, qb);
    n64_dpram_ref #(.W(W), .D(D)) r (ca, cea, wea, aa, da, ra, cb, ceb, web, ab, db, rb);
    integer n = 0, s = SEED, near;
    // the ports keep to opposite halves, which swap now and then with both quiet
    reg half = 0;
    always @(negedge ca) begin
        n <= n + 1; cea <= $random(s); wea <= $random(s); aa <= {$random(s), $random(s)}; da <= {$random(s), $random(s)};
        aa[D-1] <= half; if ($random(s) & 1) aa[D-2:2] <= 0;
        if (n % 200 > 190) begin cea <= 0; wea <= 0; end
        if (n % 200 == 195) half <= ~half;
        if (n > 20 && qa !== ra) bad <= bad + 1; else if (qa != 0) seen <= seen + 1;
        if (n == 12000) done <= 1;
    end
    always @(negedge cb) begin
        ceb <= $random(s); web <= $random(s); ab <= {$random(s), $random(s)}; db <= {$random(s), $random(s)};
        ab[D-1] <= ~half; if ($random(s) & 1) ab[D-2:2] <= 0;
        if (n % 200 > 190) begin ceb <= 0; web <= 0; end
        if (n > 20 && qb !== rb) bad <= bad + 1;
    end
endmodule
module tb;
    GSR GSR (.GSRI(1'b1));
    localparam N = 16;
    localparam [16*N-1:0] SHAPE = {8'd8,8'd10, 8'd16,8'd5, 8'd8,8'd8, 8'd24,8'd11, 8'd64,8'd5, 8'd32,8'd6, 8'd16,8'd8, 8'd22,8'd9,
        8'd32,8'd11, 8'd8,8'd4, 8'd2,8'd6, 8'd32,8'd8, 8'd32,8'd9, 8'd8,8'd9, 8'd32,8'd10, 8'd16,8'd10};
    wire [N-1:0] done; genvar i;
    generate for (i = 0; i < N; i = i + 1) begin : t
        localparam W = SHAPE[16*i+8 +: 8], D = SHAPE[16*i +: 8];
        wire [31:0] bad, seen;
        pair #(.W(W), .D(D), .SEED(i + 5)) p (done[i], bad, seen);
        always @(posedge done[i]) $display("%0d x 2^%0d: %0d bad, %0d reads not zero", W, D, bad, seen);
    end endgenerate
    always @(&done) if (&done) $finish;
endmodule

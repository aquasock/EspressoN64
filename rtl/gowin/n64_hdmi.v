// SPDX-License-Identifier: GPL-3.0-or-later
// The console's picture on the HDMI port as 640x480, DVI: no sound. The console runs on
// the pixel clock, 24.545 MHz for VGA's 25.175 (58.4 Hz), so there is no clock to cross; its own
// fields come at another rate, so a field is kept in block RAM, 320x240 of 16 bits,
// and shown twice as large. Before the first field it is blue: the port works.
`default_nettype none
module n64_hdmi (
    input  wire        clk, clk5,
    input  wire        hblank, vblank, ce, input wire [23:0] rgb,
    output wire        tmds_clk_p, tmds_clk_n, output wire [2:0] tmds_d_p, tmds_d_n
);
    // ---- a field in: every second of its 640 pixels
    (* no_rw_check *) reg [15:0] mem [0:76799];
    reg  [9:0]  ix = 10'd0;
    reg  [8:0]  iy = 9'd0;
    reg  [16:0] row = 17'd0, wa = 17'd0;
    reg  [15:0] wd = 16'd0;
    reg         we = 1'b0, seen = 1'b0;                 // seen: this line had a pixel
    always @(posedge clk) begin
        we <= 1'b0;
        if (vblank) begin ix <= 10'd0; iy <= 9'd0; row <= 17'd0; seen <= 1'b0; end
        else if (hblank) begin
            ix <= 10'd0; seen <= 1'b0;
            if (seen && iy < 9'd240) begin iy <= iy + 1'b1; row <= row + 17'd320; end
        end else if (ce) begin
            seen <= 1'b1;
            if (ix < 10'd640) ix <= ix + 1'b1;
            we <= !ix[0] && ix < 10'd640 && iy < 9'd240;
            wa <= row + ix[9:1];
            wd <= {rgb[23:19], rgb[15:10], rgb[7:3]};
        end
        if (we) mem[wa] <= wd;
    end
    // ---- the picture out
    reg  [9:0]  x = 10'd0, y = 10'd0;
    reg  [16:0] orow = 17'd0, ra = 17'd0;
    reg         shown = 1'b0;
    reg  [15:0] rd = 16'd0, rd_1 = 16'd0;
    reg  [3:0]  de = 4'd0, hs = 4'd0, vs = 4'd0, in = 4'd0;
    always @(posedge clk) begin
        x <= x == 10'd799 ? 10'd0 : x + 1'b1;
        if (x == 10'd799) begin
            y <= y == 10'd524 ? 10'd0 : y + 1'b1;
            if (y == 10'd524) orow <= 17'd0; else if (y[0] && y < 10'd479) orow <= orow + 17'd320;
        end
        de <= {de[2:0], x < 10'd640 && y < 10'd480};
        if (we) shown <= 1'b1;
        in <= {in[2:0], shown};
        hs <= {hs[2:0], !(x >= 10'd656 && x < 10'd752)};
        vs <= {vs[2:0], !(y >= 10'd490 && y < 10'd492)};
        ra <= orow + (x >> 1);
        rd <= mem[ra];
        rd_1 <= rd;
    end
    wire [23:0] out = !in[2] ? 24'h000060 : {rd_1[15:11], rd_1[15:13], rd_1[10:5], rd_1[10:9], rd_1[4:0], rd_1[4:2]};
    dvi_tx tx (.pix_clk(clk), .pix_clk5(clk5), .rgb(out), .de(de[2]), .hs(hs[2]), .vs(vs[2]),
        .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n), .tmds_d_p(tmds_d_p), .tmds_d_n(tmds_d_n));
endmodule
`default_nettype wire

// SPDX-License-Identifier: GPL-3.0-or-later
// hdl-util's HDMI transmitter (hdmi.sv, MIT) behind the picture that n64_pic.v makes, with sound. Its own count of the
// picture is 800 by 525 on the same clock, as n64_pic.v's; it is let go once, at the first pixel of a picture, and stays in step.
// In the place of dvi_tx.v, whose words are the same but for the islands of sound.
module hdmi_sound (
    input  wire        clk_pixel, clk_pixel_x5,
    input  wire [23:0] rgb, input wire de, vs,
    input  wire [15:0] left, right, input wire snd,     // snd: they are new, for one clock, 48,000 times a second
    output wire [2:0]  tmds, output wire tmds_clock
);
    reg reset = 1'b1, armed = 1'b0;
    always_ff @(posedge clk_pixel) begin
        if (!vs) armed <= 1'b1;
        if (armed && de) reset <= 1'b0;
    end
    logic [15:0] word [1:0];
    assign word[0] = left, word[1] = right;
`ifdef HD
    localparam int CODE = 4;        // 1280x720, 1650 by 750 clocks
`else
    localparam int CODE = 1;
`endif
    hdmi #(.VIDEO_ID_CODE(CODE), .START_X(2), .VENDOR_NAME({"EspressN"}), .PRODUCT_DESCRIPTION({"EspressoN64", 40'd0})) transmitter (
        .clk_pixel_x5(clk_pixel_x5), .clk_pixel(clk_pixel), .clk_audio(snd), .audio_rate_48k(1'b1), .reset(reset), .reset_full(reset),
        .rgb(rgb), .audio_sample_word(word), .tmds(tmds), .tmds_clock(tmds_clock),
        .cx(), .cy(), .frame_width(), .frame_height(), .screen_width(), .screen_height());
endmodule

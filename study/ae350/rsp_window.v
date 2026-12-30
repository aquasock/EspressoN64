// SPDX-License-Identifier: GPL-3.0-or-later
// The AE350's window onto the RSP, an AHB slave of 32-bit words: one transfer at a time goes to RSP_core.vhd on the console's
// clock and the bus waits for its answer. The addresses are in ae350_rsp.v.
`default_nettype none
module rsp_window (
    input  wire clk, resetn,
    input  wire [15:0] haddr, input wire hsel, htrans1, hwrite, input wire [31:0] hwdata, output reg [31:0] hrdata = 32'd0, output reg hready = 1'b1,
    output wire runs, output reg drop = 1'b0,            // a write to 8000
    output reg  h_go = 1'b0, output reg h_we = 1'b0, output reg [2:0] h_cmd = 3'd0, output reg [11:2] h_adr = 10'd0, output reg [31:0] h_dat = 32'd0, input wire h_ack, h_run, input wire [31:0] h_q
);
    (* async_reg = "true" *) reg [1:0] ack = 2'd0, ru = 2'd0; assign runs = ru[1];
    reg here = 1'b0, first = 1'b0;
    always @(posedge clk) begin
        ack <= {ack[0], h_ack}; ru <= {ru[0], h_run};
        first <= 1'b0; drop <= first && here && h_we;
        if (hready) begin
            if (hsel && htrans1) begin hready <= 1'b0; first <= 1'b1; h_we <= hwrite; here <= haddr[15]; h_cmd <= haddr[14:12]; h_adr <= haddr[11:2]; end
        end else if (first) begin
            if (h_we) h_dat <= hwdata;
            if (!here) h_go <= !h_go;
        end else if (here || ack[1] == h_go) begin hready <= 1'b1; hrdata <= here ? {31'd0, ru[1]} : h_q; end
        // a request under way is left to end: the toggles stay together through a reset
        if (!resetn) begin first <= 1'b0; here <= 1'b0; hready <= 1'b1; end
    end
endmodule
`default_nettype wire

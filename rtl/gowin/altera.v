// SPDX-License-Identifier: GPL-3.0-or-later
// Altera's memories and multiplier as MiSTer's N64 core uses them, in a GW5A's
// block RAM, LUT RAM and DSP. With SIM defined, plain Verilog of the same
// behaviour. measure/gen.py declares them to GHDL.
//
// altsyncram: two ports with a clock each, one register deep, the port that
// writes reads the new data. Ports may differ in width by a power of two; the
// narrow port's low address bits then choose a bank, word 0 in the wide port's
// low bits. The ports' clocks and the ports themselves never meet on one
// address in the core, so what happens then is not defined here either.
`default_nettype none
module altsyncram #(
    parameter address_reg_b = " ", byte_size = 1, clock_enable_input_a = " ", clock_enable_input_b = " ",
    clock_enable_output_a = " ", clock_enable_output_b = " ", indata_reg_b = " ", init_file = " ",
    intended_device_family = " ", lpm_type = " ", numwords_a = 1, numwords_b = 1, operation_mode = " ",
    outdata_aclr_a = " ", outdata_aclr_b = " ", outdata_reg_a = " ", outdata_reg_b = " ",
    power_up_uninitialized = " ", read_during_write_mode_port_a = " ", read_during_write_mode_port_b = " ",
    width_a = 1, width_b = 1, width_byteena_a = 1, width_byteena_b = 1, widthad_a = 1, widthad_b = 1,
    wrcontrol_wraddress_reg_b = " "
) (
    input  wire [widthad_a-1:0] address_a,
    input  wire [widthad_b-1:0] address_b,
    input  wire [width_byteena_a-1:0] byteena_a,
    input  wire [width_byteena_b-1:0] byteena_b,
    input  wire clock0, clock1, clocken0, clocken1,
    input  wire [width_a-1:0] data_a,
    input  wire [width_b-1:0] data_b,
    output wire [width_a-1:0] q_a,
    output wire [width_b-1:0] q_b,
    input  wire wren_a, wren_b
);
    localparam integer LA = widthad_a > widthad_b ? widthad_a - widthad_b : 0;  // port A's bank bits
    localparam integer LB = widthad_b > widthad_a ? widthad_b - widthad_a : 0;
    localparam integer L  = LA + LB, BANKS = 1 << L;
    localparam integer W  = width_a < width_b ? width_a : width_b;
    localparam integer D  = widthad_a < widthad_b ? widthad_a : widthad_b;
    localparam integer EA = width_byteena_a > 1, EB = width_byteena_b > 1;
    localparam integer LANES = (EA || EB) ? W / 8 : 1, LW = W / LANES;
    generate
        if (width_a << widthad_a != width_b << widthad_b) altsyncram_ports_hold_different_sizes bad ();
        if (outdata_reg_a != "UNREGISTERED" || outdata_reg_b != "UNREGISTERED") altsyncram_registered_output bad ();
    endgenerate
    wire [BANKS*W-1:0] qa, qb;
    reg  [L:0] sa = 0, sb = 0;          // the bank last read
    always @(posedge clock0) if (clocken0) sa <= address_a[L:0];
    always @(posedge clock1) if (clocken1) sb <= address_b[L:0];
    genvar k, l;
    generate
        for (k = 0; k < BANKS; k = k + 1) begin : bank
            wire here_a = LA == 0 || (address_a & (BANKS - 1)) == k;
            wire here_b = LB == 0 || (address_b & (BANKS - 1)) == k;
            for (l = 0; l < LANES; l = l + 1) begin : lane
                localparam integer AT = (LA ? 0 : k * W) + l * LW, BT = (LB ? 0 : k * W) + l * LW;
                n64_dpram #(.W(LW), .D(D)) r (
                    .clk_a(clock0), .ce_a(clocken0), .we_a(wren_a && here_a && (!EA || byteena_a[EA ? AT / 8 : 0])),
                    .addr_a(address_a[widthad_a-1:LA]), .d_a(data_a[AT +: LW]), .q_a(qa[k*W + l*LW +: LW]),
                    .clk_b(clock1), .ce_b(clocken1), .we_b(wren_b && here_b && (!EB || byteena_b[EB ? BT / 8 : 0])),
                    .addr_b(address_b[widthad_b-1:LB]), .d_b(data_b[BT +: LW]), .q_b(qb[k*W + l*LW +: LW]));
            end
        end
        if (LA) assign q_a = qa[(sa & (BANKS - 1)) * W +: W]; else assign q_a = qa;
        if (LB) assign q_b = qb[(sb & (BANKS - 1)) * W +: W]; else assign q_b = qb;
    endgenerate
endmodule

module n64_dpram #(parameter integer W = 8, D = 10) (
    input  wire clk_a, ce_a, we_a, input wire [D-1:0] addr_a, input wire [W-1:0] d_a, output wire [W-1:0] q_a,
    input  wire clk_b, ce_b, we_b, input wire [D-1:0] addr_b, input wire [W-1:0] d_b, output wire [W-1:0] q_b
);
`ifdef SIM
    reg [W-1:0] m [0:(1<<D)-1];
    reg [W-1:0] ra = 0, rb = 0;
    integer i; initial for (i = 0; i < 1 << D; i = i + 1) m[i] = 0;
    always @(posedge clk_a) if (ce_a) begin if (we_a) m[addr_a] <= d_a; ra <= we_a ? d_a : m[addr_a]; end
    always @(posedge clk_b) if (ce_b) begin if (we_b) m[addr_b] <= d_b; rb <= we_b ? d_b : m[addr_b]; end
    assign q_a = ra; assign q_b = rb;
`else
    // Bits a block at each depth: 18 to 1K, 9 to 2K, 4, 2, 1.
    localparam integer B = D <= 10 ? (W <= 8 ? 8 : 18) : D == 11 ? (W <= 8 ? 8 : 9) : D == 12 ? 4 : D == 13 ? 2 : 1;
    localparam integer S = D <= 10 ? (B == 8 ? 3 : 4) : D == 11 ? 3 : D == 12 ? 2 : D == 13 ? 1 : 0;
    localparam integer N = (W + B - 1) / B, A = 14 - S;
    wire [N*B-1:0] da = d_a, db = d_b, qa, qb;
    assign q_a = qa[W-1:0]; assign q_b = qb[W-1:0];
    // of the 18-bit words' address the low two bits enable the bytes
    wire [A-1:0] xa = addr_a, xb = addr_b;
    wire [13:0] aa = {xa, {S{1'b1}}}, ab = {xb, {S{1'b1}}};
    genvar g;
    generate if (D > 14) n64_dpram_too_deep bad ();
    for (g = 0; g < N; g = g + 1) begin : b
        wire [17:0] oa, ob;
        if (B == 9 || B == 18)
            DPX9B #(.READ_MODE0(1'b0), .READ_MODE1(1'b0), .WRITE_MODE0(2'b01), .WRITE_MODE1(2'b01),
                    .BIT_WIDTH_0(B), .BIT_WIDTH_1(B), .RESET_MODE("SYNC")) r (
                .DOA(oa), .DOB(ob), .DIA({{18-B{1'b0}}, da[g*B +: B]}), .DIB({{18-B{1'b0}}, db[g*B +: B]}),
                .ADA(aa), .ADB(ab), .WREA(we_a), .WREB(we_b), .CEA(ce_a), .CEB(ce_b), .CLKA(clk_a), .CLKB(clk_b),
                .RESETA(1'b0), .RESETB(1'b0), .OCEA(1'b1), .OCEB(1'b1), .BLKSELA(3'b0), .BLKSELB(3'b0));
        else
            DPB #(.READ_MODE0(1'b0), .READ_MODE1(1'b0), .WRITE_MODE0(2'b01), .WRITE_MODE1(2'b01),
                  .BIT_WIDTH_0(B), .BIT_WIDTH_1(B), .RESET_MODE("SYNC")) r (
                .DOA(oa[15:0]), .DOB(ob[15:0]), .DIA({{16-B{1'b0}}, da[g*B +: B]}), .DIB({{16-B{1'b0}}, db[g*B +: B]}),
                .ADA(aa), .ADB(ab), .WREA(we_a), .WREB(we_b), .CEA(ce_a), .CEB(ce_b), .CLKA(clk_a), .CLKB(clk_b),
                .RESETA(1'b0), .RESETB(1'b0), .OCEA(1'b1), .OCEB(1'b1), .BLKSELA(3'b0), .BLKSELB(3'b0));
        assign qa[g*B +: B] = oa[B-1:0]; assign qb[g*B +: B] = ob[B-1:0];
    end endgenerate
`endif
endmodule

// A write port on the clock, a read port without one.
module altdpram #(
    parameter indata_aclr = " ", indata_reg = " ", intended_device_family = " ", lpm_type = " ", outdata_aclr = " ",
    outdata_reg = " ", ram_block_type = " ", rdaddress_aclr = " ", rdaddress_reg = " ", rdcontrol_aclr = " ",
    rdcontrol_reg = " ", read_during_write_mode_mixed_ports = " ", width = 1, width_byteena = 1, widthad = 1,
    wraddress_aclr = " ", wraddress_reg = " ", wrcontrol_aclr = " ", wrcontrol_reg = " "
) (
    input  wire [width-1:0] data, input wire inclock, output wire [width-1:0] q,
    input  wire [widthad-1:0] rdaddress, wraddress, input wire wren
);
    (* ram_style = "distributed" *) reg [width-1:0] m [0:(1<<widthad)-1];
`ifdef SIM
    integer i; initial for (i = 0; i < 1 << widthad; i = i + 1) m[i] = 0;
`endif
    always @(posedge inclock) if (wren) m[wraddress] <= data;
    assign q = m[rdaddress];
endmodule
`default_nettype wire
`ifdef SIM
// Only MiSTer's own cpu_mul uses this one: 64x64, one clock, for comparing with rtl/cpu_mul.vhd.
module altera_mult_add #(parameter width_a = 64, width_b = 64, width_result = 128) (
    input wire clock0, signa, signb, input wire [63:0] dataa, datab, output reg [127:0] result);
    wire signed [127:0] a = {{64{signa & dataa[63]}}, dataa}, b = {{64{signb & datab[63]}}, datab};
    always @(posedge clock0) result <= a * b;
endmodule
`endif

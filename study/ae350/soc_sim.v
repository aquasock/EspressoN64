// SPDX-License-Identifier: GPL-3.0-or-later
// In the place of the AE350 in simulation: a bus master that does what the RSP's program will, checks what it finds, and says so.
// boot/ae350.s runs on the N64's CPU meanwhile: it starts the RSP, waits for BREAK, and looks at a word through its caches.
`default_nettype none
module AE350_SOC (
    input wire POR_N, HW_RSTN, CORE_CLK, DDR_CLK, AHB_CLK, APB_CLK, DBG_TCK, RTC_CLK, CORE_CE, AXI_CE, DDR_CE, AHB_CE, input wire [7:0] APB_CE, input wire APB2AHB_CE, input wire [15:0] GP_INT, input wire [7:0] DMA_REQ,
    input wire WAKEUP_IN, SCAN_TEST, SCAN_EN, input wire [19:0] SCAN_IN, input wire TEST_CLK, TEST_MODE, TEST_RSTN, INTEG_TCK, INTEG_TDI, INTEG_TMS, INTEG_TRST, PGEN_CHAIN_I, input wire [2:0] EMA, input wire [1:0] EMAW, input wire EMAS, RET1N, RET2N,
    output reg [31:0] ROM_HADDR = 32'h80000000, output reg [1:0] ROM_HTRANS = 0, input wire [31:0] ROM_HRDATA, input wire ROM_HREADY, ROM_HRESP, input wire [31:0] APB_PRDATA, input wire APB_PREADY, APB_PSLVERR,
    output reg [31:0] EXTS_HADDR = 0, output reg EXTS_HSEL = 0, output reg [1:0] EXTS_HTRANS = 0, output reg EXTS_HWRITE = 0, output wire [2:0] EXTS_HSIZE, output reg [31:0] EXTS_HWDATA = 0, input wire [31:0] EXTS_HRDATA, input wire EXTS_HREADYIN, EXTS_HRESP,
    input wire [31:0] EXTM_HADDR, input wire [2:0] EXTM_HBURST, input wire [3:0] EXTM_HPROT, input wire EXTM_HREADY, EXTM_HSEL, input wire [2:0] EXTM_HSIZE, input wire [1:0] EXTM_HTRANS, input wire [63:0] EXTM_HWDATA, input wire EXTM_HWRITE,
    output reg [31:0] DDR_HADDR = 0, output reg [1:0] DDR_HTRANS = 0, output reg DDR_HWRITE = 0, output wire [2:0] DDR_HSIZE, DDR_HBURST, output wire [3:0] DDR_HPROT, output reg [63:0] DDR_HWDATA = 0, input wire [63:0] DDR_HRDATA, input wire DDR_HREADY, DDR_HRESP,
    input wire TMS_IN, TRST_IN, TDI_IN, SPI2_HOLDN_IN, SPI2_WPN_IN, SPI2_CLK_IN, SPI2_CSN_IN, SPI2_MISO_IN, SPI2_MOSI_IN, I2C_SCL_IN, I2C_SDA_IN,
    UART1_RXD, UART1_CTSN, UART1_DSRN, UART1_DCDN, UART1_RIN, UART2_RXD, UART2_CTSN, UART2_DSRN, UART2_DCDN, UART2_RIN, input wire [31:0] GPIO_IN
);
    assign DDR_HSIZE = 3'd3, DDR_HBURST = 3'd0, DDR_HPROT = 4'd3, EXTS_HSIZE = 3'd2;
    // one transfer after another. A program of steps: {what, address, data}; what: 0 end, 1 write memory, 2 read memory and compare, 3 write the window,
    // 4 read it and compare, 5 read it until what is masked by the data's upper half is its lower half, 6 read the ROM and compare
    reg [2:0] op [0:1023]; reg [31:0] ad [0:1023]; reg [63:0] da [0:1023]; integer n = 0, i, bad = 0, waits = 0; reg [9:0] pc = 0; reg [1:0] ph = 0;
    task s(input [2:0] o, input [31:0] a, input [63:0] d); begin op[n] = o; ad[n] = a; da[n] = d; n = n + 1; end endtask
    function [63:0] pat(input integer k); pat = {32'h9e3779b9 * (k + 1), 32'h7f4a7c15 * (k + 3)}; endfunction
    function [31:0] be(input [31:0] w); be = {w[7:0], w[15:8], w[23:16], w[31:24]}; endfunction
    reg [31:0] rom0 [0:511]; initial $readmemh("ae350.hex", rom0);
    initial begin
        s(6, 32'h80000000, 0); s(6, 32'h80000004, 1); s(6, 32'h8000001c, 7);
        s(5, 32'he8008000, {32'd1, 32'd1});                                                         // the N64 starts it
        s(4, 32'he8000fc0, 32'h00000001); s(4, 32'he8000fc4, 32'h12345678); s(4, 32'he8001000, 32'hcafe0123); s(4, 32'he8001ffc, 32'h55aa33cc);   // what its CPU left in DMEM and IMEM
        for (i = 0; i < 64; i = i + 1) s(1, 32'h40300000 + 8 * i, pat(i));                          // the memory, there and back
        for (i = 0; i < 64; i = i + 1) s(2, 32'h40300000 + 8 * i, pat(i));
        for (i = 0; i < 16; i = i + 1) s(3, 32'he8000400 + 4 * i, 32'h01020304 * (i + 1));          // DMEM
        for (i = 0; i < 16; i = i + 1) s(4, 32'he8000400 + 4 * i, 32'h01020304 * (i + 1));
        s(3, 32'he8002000, 32'h600); s(3, 32'he8002004, 32'h300000); s(3, 32'he8002008, 32'h1ff);   // the RSP's DMA into DMEM, and its registers
        s(5, 32'he8002018, {32'd1, 32'd0});
        for (i = 0; i < 64; i = i + 1) begin s(4, 32'he8000600 + 8 * i, be(pat(i))); s(4, 32'he8000604 + 8 * i, be(pat(i) >> 32)); end
        s(3, 32'he8002000, 32'h1000); s(3, 32'he8002004, 32'h300000); s(3, 32'he8002008, 32'h1ff); s(5, 32'he8002018, {32'd1, 32'd0});
        for (i = 0; i < 8; i = i + 1) s(4, 32'he8001000 + 8 * i, be(pat(i)));
        s(3, 32'he8002000, 32'h600); s(3, 32'he8002004, 32'h301000); s(3, 32'he800200c, 32'h1ff); s(5, 32'he8002018, {32'd1, 32'd0});               // and out of it
        for (i = 0; i < 64; i = i + 1) s(2, 32'h40301000 + 8 * i, pat(i));
        s(4, 32'he800201c, 0); s(4, 32'he800201c, 1); s(3, 32'he800201c, 0); s(4, 32'he800201c, 0);
        s(3, 32'he8002010, 32'h00001000); s(4, 32'he8002010, 32'h00000140);                         // signal 1 set; the CPU had set the interrupt on BREAK
        // the RDP: a rectangle of 32 by 8 pixels at 0031_0000, from a list in the memory. Its commands: set colour image, other modes, scissor, fill colour, fill, full sync
        s(1, 32'h40302000, {be(32'h00310000), be(32'hff10001f)}); s(1, 32'h40302008, {be(32'h0), be(32'hef300000)}); s(1, 32'h40302010, {be(32'h00080020), be(32'hed000000)});
        s(1, 32'h40302018, {be(32'hf8010843), be(32'hf7000000)}); s(1, 32'h40302020, {be(32'h00000000), be(32'hf607c01c)}); s(1, 32'h40302028, {32'd0, be(32'he9000000)});
        for (i = 0; i < 72; i = i + 1) s(1, 32'h40310000 + 8 * i, 64'd0);
        s(2, 32'h40302028, {32'd0, be(32'he9000000)}); s(2, 32'h40310238, 64'd0);
        s(3, 32'he800300c, 32'h1); s(3, 32'he8003000, 32'h302000); s(3, 32'he8003004, 32'h302030); s(5, 32'he800300c, {32'h0100, 32'd0}); s(4, 32'he8003008, 32'h302030);
        for (i = 0; i < 400; i = i + 1) s(4, 32'he8008000, 1);                                      // it draws
        for (i = 0; i < 64; i = i + 1) s(2, 32'h40310000 + 8 * i, {2{be(32'hf8010843)}});
        s(2, 32'h40310200, 64'd0);
        s(1, 32'h40320000, {32'd0, be(32'h600d600d)}); s(2, 32'h40320000, {32'd0, be(32'h600d600d)});                                              // the word the CPU has in its caches
        s(3, 32'he8004000, 1); s(5, 32'he8008000, {32'd1, 32'd0}); s(0, 0, 0);
    end
    wire [2:0]  o = op[pc]; wire [31:0] a = ad[pc]; wire [63:0] d = da[pc]; wire win = o >= 3 && o <= 5, rom = o == 6;
    wire        rdy = win ? EXTS_HREADYIN : rom ? ROM_HREADY : DDR_HREADY;
    wire [63:0] q = win ? {32'd0, EXTS_HRDATA} : rom ? {32'd0, ROM_HRDATA} : DDR_HRDATA, want = rom ? {32'd0, rom0[d[8:0]]} : win ? {32'd0, d[31:0]} : d;
    always @(posedge AHB_CLK) if (!HW_RSTN) begin pc <= 0; ph <= 0; end else if (o != 0) begin
        waits <= pc == 3 ? 0 : waits + 1;      // a cartridge may never start it, or late, after its save
        if (waits == 30000000) begin $display("ae350: stands at step %0d: %0d %h, last %h", pc, o, a, q); $finish; end
        case (ph)
            0: begin
                if (win) begin EXTS_HADDR <= a; EXTS_HSEL <= 1; EXTS_HTRANS <= 2; EXTS_HWRITE <= o == 3; end
                else if (rom) begin ROM_HADDR <= a; ROM_HTRANS <= 2; end else begin DDR_HADDR <= a; DDR_HTRANS <= 2; DDR_HWRITE <= o == 1; end
                ph <= 1; end
            1: if (rdy) begin EXTS_HSEL <= 0; EXTS_HTRANS <= 0; ROM_HTRANS <= 0; DDR_HTRANS <= 0; EXTS_HWDATA <= d[31:0]; DDR_HWDATA <= d; ph <= 2; end
            2: if (rdy) begin
                ph <= 0;
                if (o != 5 || (q[31:0] & d[63:32]) == d[31:0]) begin pc <= pc + 1; waits <= 0; end
                if ((o == 2 || o == 4 || o == 6) && q !== want) begin bad <= bad + 1; if (bad < 12) $display("ae350: step %0d, %h is %h, not %h", pc, a, q, want); end
                if (o == 2 && DDR_HRESP) bad <= bad + 1;
            end
        endcase
        if (op[pc + 1] == 0 && ph == 2 && rdy && (q[31:0] & d[63:32]) == d[31:0]) $display("ae350: %0d steps, %0d wrong", n, bad);
    end
endmodule
`default_nettype wire

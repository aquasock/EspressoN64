// SPDX-License-Identifier: GPL-3.0-or-later
// In the place of the AE350 in simulation: soc_iss.cpp, which runs its program, on the chip's three buses.
`default_nettype none
import "DPI-C" context function void ae350_tick(input bit resetn, input bit rom_r, input int rom_q, input bit ram_r, input bit ram_e, input longint ram_q, input bit x_r, input int x_q,
    output int what, output int adr, output bit wr, output int size, output longint dat);
module AE350_SOC (
    input wire POR_N, HW_RSTN, CORE_CLK, DDR_CLK, AHB_CLK, APB_CLK, DBG_TCK, RTC_CLK, CORE_CE, AXI_CE, DDR_CE, AHB_CE, input wire [7:0] APB_CE, input wire APB2AHB_CE, input wire [15:0] GP_INT, input wire [7:0] DMA_REQ,
    input wire WAKEUP_IN, SCAN_TEST, SCAN_EN, input wire [19:0] SCAN_IN, input wire TEST_CLK, TEST_MODE, TEST_RSTN, INTEG_TCK, INTEG_TDI, INTEG_TMS, INTEG_TRST, PGEN_CHAIN_I, input wire [2:0] EMA, input wire [1:0] EMAW, input wire EMAS, RET1N, RET2N,
    output reg [31:0] ROM_HADDR = 0, output reg [1:0] ROM_HTRANS = 0, input wire [31:0] ROM_HRDATA, input wire ROM_HREADY, ROM_HRESP, input wire [31:0] APB_PRDATA, input wire APB_PREADY, APB_PSLVERR,
    output reg [31:0] EXTS_HADDR = 0, output reg EXTS_HSEL = 0, output reg [1:0] EXTS_HTRANS = 0, output reg EXTS_HWRITE = 0, output wire [2:0] EXTS_HSIZE, output reg [31:0] EXTS_HWDATA = 0, input wire [31:0] EXTS_HRDATA, input wire EXTS_HREADYIN, EXTS_HRESP,
    input wire [31:0] EXTM_HADDR, input wire [2:0] EXTM_HBURST, input wire [3:0] EXTM_HPROT, input wire EXTM_HREADY, EXTM_HSEL, input wire [2:0] EXTM_HSIZE, input wire [1:0] EXTM_HTRANS, input wire [63:0] EXTM_HWDATA, input wire EXTM_HWRITE,
    output reg [31:0] DDR_HADDR = 0, output reg [1:0] DDR_HTRANS = 0, output reg DDR_HWRITE = 0, output reg [2:0] DDR_HSIZE = 0, output wire [2:0] DDR_HBURST, output wire [3:0] DDR_HPROT, output reg [63:0] DDR_HWDATA = 0, input wire [63:0] DDR_HRDATA, input wire DDR_HREADY, DDR_HRESP,
    input wire TMS_IN, TRST_IN, TDI_IN, SPI2_HOLDN_IN, SPI2_WPN_IN, SPI2_CLK_IN, SPI2_CSN_IN, SPI2_MISO_IN, SPI2_MOSI_IN, I2C_SCL_IN, I2C_SDA_IN,
    UART1_RXD, UART1_CTSN, UART1_DSRN, UART1_DCDN, UART1_RIN, UART2_RXD, UART2_CTSN, UART2_DSRN, UART2_DCDN, UART2_RIN, input wire [31:0] GPIO_IN
);
    assign DDR_HBURST = 3'd0, DDR_HPROT = 4'd3, EXTS_HSIZE = 3'd2;
    int what, adr, size; bit wr; longint dat;
    always @(posedge AHB_CLK) begin
        ae350_tick(HW_RSTN, ROM_HREADY, ROM_HRDATA, DDR_HREADY, DDR_HRESP, DDR_HRDATA, EXTS_HREADYIN, EXTS_HRDATA, what, adr, wr, size, dat);
        ROM_HTRANS <= what == 1 ? 2'd2 : 2'd0; ROM_HADDR <= adr;
        DDR_HTRANS <= what == 2 ? 2'd2 : 2'd0; DDR_HADDR <= adr; DDR_HWRITE <= wr; DDR_HSIZE <= size[2:0]; DDR_HWDATA <= dat;
        EXTS_HTRANS <= what == 3 ? 2'd2 : 2'd0; EXTS_HSEL <= what == 3; EXTS_HADDR <= adr; EXTS_HWRITE <= wr; EXTS_HWDATA <= dat[31:0];
    end
endmodule
`default_nettype wire

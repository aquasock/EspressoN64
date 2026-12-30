// SPDX-License-Identifier: GPL-3.0-only
// The AE350 as the N64's RSP: the chip's processor, a boot ROM of one block RAM, all of its memory in the DDR3 by EspressoTang's
// bridge (1 GiB at 4000_0000, the RDRAM first), and a window onto the RSP's memories and registers (RSP_core.vhd):
//    E800_0000 DMEM   E800_1000 IMEM   E800_2000 the RSP's registers   E800_3000 the RDP's   E800_4000 PC; 1 to it: BREAK
//    E800_8000 whether the RSP runs, without the way to the console; it is also interrupt GP_INT[0]. A write to it: the bridge
//              forgets the lines that it keeps, as the AE350 must before it reads what the console has written
// 32 bits at a time. The macro's ties and the reset are ae350_sys.sv's of EspressoTang e2d8907.
`default_nettype none
module ae350_rsp (
    input  wire clk, core_clk, run,                     // the bus's clock; run may come from any clock
    input  wire pclk, prst,
    output wire a_have, input wire a_take, output wire a_we, output wire [24:0] a_adr, output wire [255:0] a_dat, output wire [31:0] a_msk,
    input  wire a_got, input wire [255:0] a_q,
    output wire h_go, h_we, output wire [2:0] h_cmd, output wire [11:2] h_adr, output wire [31:0] h_dat, input wire h_ack, h_run, input wire [31:0] h_q
);
    (* async_reg = "true" *) reg [1:0] rs = 2'd0; reg [7:0] rn = 8'd0; reg resetn = 1'b0;
    always @(posedge clk) begin rs <= {rs[0], run}; if (!rs[1]) begin rn <= 8'd0; resetn <= 1'b0; end else if (!resetn) begin rn <= rn + 1'b1; resetn <= &rn; end end

    wire [31:0] rom_a, rom_q, ram_a, x_a, x_d, x_q; wire [1:0] rom_t, ram_t, x_t; wire rom_r, ram_w, ram_r, ram_e, x_s, x_w, x_r;
    wire [2:0]  ram_z, ram_b; wire [3:0] ram_p; wire [63:0] ram_d, ram_q;
    ahb_boot_rom rom (.clk(clk), .resetn(resetn), .haddr(rom_a), .htrans(rom_t), .hrdata(rom_q), .hready(rom_r));
    wire [1:0]  l_dw; wire l_hit, sd_req, sd_post, sd_ok, sd_ack; wire [63:0] l_d, sd_d, sd_q; wire [29:3] sd_a; wire [7:0] sd_l;
    ahb_ram ram (.clk(clk), .resetn(resetn), .haddr(ram_a), .htrans(ram_t), .hwrite(ram_w), .hsize(ram_z), .hburst(ram_b), .hprot0(ram_p[0]), .hwdata(ram_d), .hrdata(ram_q),
        .hready(ram_r), .hresp(ram_e), .stray(), .sd_ldw(l_dw), .sd_lhit(l_hit), .sd_ldata(l_d), .sd_req(sd_req), .sd_post(sd_post), .sd_post_ok(sd_ok), .sd_addr(sd_a), .sd_lanes(sd_l),
        .sd_wdata(sd_d), .sd_ack(sd_ack), .sd_rdata(sd_q));
    wire        drop, q_we; wire [3:0] q_wa, r_tog; wire [99:0] q_wd; wire [4:0] q_wg, q_rg; wire [1:0] r_way; wire [255:0] r_slot;
    ahb_ddr3_bus br (.clk(clk), .resetn(resetn), .l_dw(l_dw), .l_hit(l_hit), .l_data(l_d), .req(sd_req), .post(sd_post), .post_ok(sd_ok), .addr(sd_a), .lanes(sd_l), .wdata(sd_d), .ack(sd_ack),
        .rdata(sd_q), .pf_depth(2'd1), .drop(drop), .q_we(q_we), .q_waddr(q_wa), .q_wdata(q_wd), .q_wgray(q_wg), .q_rgray(q_rg), .r_tog(r_tog), .r_way(r_way), .r_slot(r_slot), .dbg(), .p_miss(), .p_wait(), .p_pf(), .p_pfhit());
    wire        p_have, p_take, p_we; wire [24:0] p_adr; wire [255:0] p_dat; wire [31:0] p_msk;
    ahb_ddr3_pclk px (.bus_clk(clk), .pclk(pclk), .prst(prst), .q_we(q_we), .q_waddr(q_wa), .q_wdata(q_wd), .q_wgray(q_wg), .q_rgray(q_rg), .r_tog(r_tog), .r_way(r_way), .r_slot(r_slot), .p_open(),
        .cmd_valid(p_have), .cmd_ready(p_take), .cmd_we(p_we), .cmd_addr(p_adr), .cmd_wdata(p_dat), .cmd_wmask(p_msk), .rdata_valid(a_got), .rdata_line(a_q));
    req_step rq (.pclk(pclk), .prst(prst), .p_have(p_have), .p_take(p_take), .p_d({p_we, p_adr, p_msk, p_dat[63:0]}), .a_have(a_have), .a_take(a_take), .a_d({a_we, a_adr, a_msk, a_dat[63:0]}));
    assign a_dat[255:64] = {3{a_dat[63:0]}};
    wire        runs;
    rsp_window win (.clk(clk), .resetn(resetn), .haddr(x_a[15:0]), .hsel(x_s), .htrans1(x_t[1]), .hwrite(x_w), .hwdata(x_d), .hrdata(x_q), .hready(x_r), .runs(runs), .drop(drop),
        .h_go(h_go), .h_we(h_we), .h_cmd(h_cmd), .h_adr(h_adr), .h_dat(h_dat), .h_ack(h_ack), .h_run(h_run), .h_q(h_q));

    AE350_SOC cpu (.POR_N(1'b1), .HW_RSTN(resetn), .CORE_CLK(core_clk), .DDR_CLK(clk), .AHB_CLK(clk), .APB_CLK(clk), .DBG_TCK(1'b1), .RTC_CLK(clk),
        .CORE_CE(1'b1), .AXI_CE(1'b1), .DDR_CE(1'b1), .AHB_CE(1'b1), .APB_CE(8'b00000001), .APB2AHB_CE(1'b1), .GP_INT({15'd0, runs}), .DMA_REQ(8'b0), .WAKEUP_IN(1'b0),
        .SCAN_TEST(1'b0), .SCAN_EN(1'b0), .SCAN_IN(20'hfffff), .TEST_CLK(1'b0), .TEST_MODE(1'b0), .TEST_RSTN(1'b1), .INTEG_TCK(1'b1), .INTEG_TDI(1'b1), .INTEG_TMS(1'b1), .INTEG_TRST(1'b0),
        .PGEN_CHAIN_I(1'b1), .EMA(3'b011), .EMAW(2'b01), .EMAS(1'b0), .RET1N(1'b1), .RET2N(1'b1),
        .ROM_HADDR(rom_a), .ROM_HTRANS(rom_t), .ROM_HRDATA(rom_q), .ROM_HREADY(rom_r), .ROM_HRESP(1'b0), .APB_PRDATA(32'b0), .APB_PREADY(1'b1), .APB_PSLVERR(1'b0),
        .EXTS_HADDR(x_a), .EXTS_HSEL(x_s), .EXTS_HTRANS(x_t), .EXTS_HWRITE(x_w), .EXTS_HSIZE(), .EXTS_HWDATA(x_d), .EXTS_HRDATA(x_q), .EXTS_HREADYIN(x_r), .EXTS_HRESP(1'b0),
        .EXTM_HADDR(32'b0), .EXTM_HBURST(3'b0), .EXTM_HPROT(4'b0), .EXTM_HREADY(1'b1), .EXTM_HSEL(1'b0), .EXTM_HSIZE(3'b0), .EXTM_HTRANS(2'b0), .EXTM_HWDATA(64'b0), .EXTM_HWRITE(1'b0),
        .DDR_HADDR(ram_a), .DDR_HTRANS(ram_t), .DDR_HWRITE(ram_w), .DDR_HSIZE(ram_z), .DDR_HBURST(ram_b), .DDR_HPROT(ram_p), .DDR_HWDATA(ram_d), .DDR_HRDATA(ram_q), .DDR_HREADY(ram_r), .DDR_HRESP(ram_e),
        .TMS_IN(1'b1), .TRST_IN(1'b1), .TDI_IN(1'b1), .SPI2_HOLDN_IN(1'b1), .SPI2_WPN_IN(1'b1), .SPI2_CLK_IN(1'b1), .SPI2_CSN_IN(1'b1), .SPI2_MISO_IN(1'b1), .SPI2_MOSI_IN(1'b1), .I2C_SCL_IN(1'b1), .I2C_SDA_IN(1'b1),
        .UART1_RXD(1'b1), .UART1_CTSN(1'b1), .UART1_DSRN(1'b1), .UART1_DCDN(1'b1), .UART1_RIN(1'b1), .UART2_RXD(1'b1), .UART2_CTSN(1'b1), .UART2_DSRN(1'b1), .UART2_DCDN(1'b1), .UART2_RIN(1'b1), .GPIO_IN(32'b0));
endmodule
// a request on its way to the console: the logic there answers this register, which can be beside it, and not the bridge's far off.
// Taken from the bridge when empty, so at most every other clock; a queue of one, so none is lost, doubled or passed by another.
module req_step (input wire pclk, prst, input wire p_have, output wire p_take, input wire [121:0] p_d, output wire a_have, input wire a_take, output wire [121:0] a_d);
    reg v = 1'b0; reg [121:0] d = 122'd0;
    assign p_take = !v, a_have = v, a_d = d;
    always @(posedge pclk) begin if (prst) v <= 1'b0; else v <= v ? !a_take : p_have; if (!v) d <= p_d; end
endmodule
`default_nettype wire

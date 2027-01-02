# SPDX-License-Identifier: GPL-3.0-or-later
"""board.py TREE: puts this RDP, its memories, the SDRAM's pins and the changed read checker into
build.sh's copy of the repository."""
import os
import re
import subprocess
import sys

t = sys.argv[1]
T = os.path.dirname(os.path.abspath(__file__)) + "/"


def sub(s, a, b):
    assert s.count(a) == 1, (s.count(a), a[:80])
    return s.replace(a, b)


open(t+'/rtl/RDP_FBread.vhd','w').write(open(T+'RDP_fetch.vhd').read()+open(T+'RDP_FBread.vhd').read())
for f in ('AI','VI_linefetch','VI_outProcess','RDP','DDR3Mux','RDP_raster','RDP_pipeline','RDP_TexTile','RDP_TexSingle','RDP_raster_perspcorr','n64top'): open(f'{t}/rtl/{f}.vhd','w').write(open(f'{T}{f}.vhd').read())
for f in ('n64_mem','n64_nine','n64_pic','n64_snd','n64_save','n64_card','wii_pad'): open(f'{t}/rtl/gowin/{f}.v','w').write(open(f'{T}{f}.v').read())
s=open(T+'n64_sys.v').read()
s=re.sub(r"    sdram_chip chip \(.*?\);\n","    assign sdr_ras = m_ras, sdr_cas = m_cas, sdr_we = m_we, sdr_ba = m_ba, sdr_a = m_a, sdr_dqm = m_dqm, sdr_o = m_out, sdr_oe = m_oe, m_in = sdr_i;\n",s)
s=sub(s,"#(.INIT(100)) nine","#(.INIT(15600)) nine")
s=sub(s,"    output wire [15:0]  left, right\n);","    output wire [15:0]  left, right,\n    output wire sdr_ras, sdr_cas, sdr_we, sdr_oe, output wire [1:0] sdr_ba, sdr_dqm, output wire [12:0] sdr_a, output wire [15:0] sdr_o, input wire [15:0] sdr_i\n);")
open(t+'/rtl/gowin/n64_sys.v','w').write(s)
s=open(t+'/fpga/n64/top.v').read()
s=sub(s,"module top (\n    input wire sys_clk,","module top (\n    output wire O_sdram_clk, O_sdram_cs_n, O_sdram_ras_n, O_sdram_cas_n, O_sdram_wen_n, output wire [1:0] O_sdram_ba, O_sdram_dqm, output wire [12:0] O_sdram_addr, inout wire [15:0] IO_sdram_dq, inout wire i2c_scl, i2c_sda, output wire sd_clk, inout wire sd_cmd, input wire [3:0] sd_dat,\n    input wire sys_clk,")
s=sub(s,".rgb(rgb), .left(), .right());",".rgb(rgb), .left(), .right(),\n        .sdr_ras(O_sdram_ras_n), .sdr_cas(O_sdram_cas_n), .sdr_we(O_sdram_wen_n), .sdr_oe(sdr_oe), .sdr_ba(O_sdram_ba), .sdr_dqm(O_sdram_dqm), .sdr_a(O_sdram_addr), .sdr_o(sdr_o), .sdr_i(IO_sdram_dq));\n    wire sdr_oe; wire [15:0] sdr_o;\n    assign IO_sdram_dq = sdr_oe ? sdr_o : 16'hzzzz, O_sdram_clk = pclk, O_sdram_cs_n = 1'b0;")
s=sub(s,".rx(uart_rx), .tx(n64_tx), .pclk(pclk),",".rx(uart_rx), .tx(n64_tx), .sd_clk(sd_clk), .sd_cmd_o(sd_cmd_o), .sd_cmd_oe(sd_cmd_oe), .sd_cmd_i(sd_cmd), .sd_dat_i(sd_dat), .scl_in(i2c_scl), .sda_in(i2c_sda), .scl_low(scl_low), .sda_low(sda_low), .pclk(pclk),")
s=sub(s,"    wire sdr_oe; wire","    wire sd_cmd_o, sd_cmd_oe; assign sd_cmd = sd_cmd_oe ? sd_cmd_o : 1'bz;\n    wire scl_low, sda_low; assign i2c_scl = scl_low ? 1'b0 : 1'bz, i2c_sda = sda_low ? 1'b0 : 1'bz;\n    wire sdr_oe; wire")
s=re.sub(r"    n64_hdmi hdmi \(.*?\);\n","    dvi_tx tx (.pix_clk(pix), .pix_clk5(clk5), .rgb(o_rgb), .de(o_de), .hs(o_hs), .vs(o_vs),\n        .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n), .tmds_d_p(tmds_d_p), .tmds_d_n(tmds_d_n));\n",s,flags=re.S)
s=sub(s,"    wire hblank, vblank, vce;\n","    wire o_de, o_hs, o_vs;\n    wire [23:0] o_rgb;\n"); s=sub(s,"    wire [23:0] rgb;\n","")
s=sub(s,".hblank(hblank), .vblank(vblank), .vce(vce), .rgb(rgb),",".hblank(), .vblank(), .vce(), .rgb(), .pix(pix), .o_rgb(o_rgb), .o_de(o_de), .o_hs(o_hs), .o_vs(o_vs),")
open(t+'/fpga/n64/top.v','w').write(s)
open(t+'/fpga/n64/top.cst','a').write('\n'+open(T+'sdram.cst').read()+open(T+'wii.cst').read()+open(T+'card.cst').read())
s=open(t+'/fpga/n64/build.sh').read(); s=sub(s,"$root/rtl/gowin/n64_mem.v","$root/rtl/gowin/n64_mem.v $root/rtl/gowin/n64_nine.v $root/rtl/gowin/n64_pic.v $root/rtl/gowin/n64_snd.v $root/rtl/gowin/wii_pad.v $root/rtl/gowin/n64_save.v $root/rtl/gowin/n64_card.v"); s=sub(s," $root/rtl/gowin/n64_hdmi.v",""); s=sub(s,"*n64_mem*","*n64_mem* *n64_nine* *nine_queue*"); open(t+'/fpga/n64/build.sh','w').write(s)
s=open(t+'/sim/elab.sh').read(); s=sub(s,"../../rtl/n64top.vhd","$root/rtl/n64top.vhd"); open(t+'/sim/elab.sh','w').write(s)
open(t+'/rtl/ddr3/rd_check.v','w').write(open(T+'rd_check.v').read())
subprocess.run(['patch','-sp1','-i',T+'train.patch'],cwd=t,check=True)
s=open(t+'/fpga/sta.py').read(); s=sub(s,'"clk1x": (24.0,','"clk1x": (22.222,'); open(t+'/fpga/sta.py','w').write(s)

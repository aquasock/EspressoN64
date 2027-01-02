# SPDX-License-Identifier: GPL-3.0-or-later
"""board.py TREE: the AE350 as the RSP and the triangle setup, into build.sh's copy of the repository, after study/full/board.py.

The clocks: two PLLs. PLL_R[0]'s at 750 MHz gives the AE350's core, its bus and the N64's CPU 68.18 MHz (a clock for both),
and the picture's 25 and 125; PLL_R[1]'s, at 925 MHz, the console's 48.684, for the 48.682 of an N64's video and sound. Nothing crosses between any two of them but by toggles,
queues and levels."""
import os
import shutil
import subprocess
import sys

t = sys.argv[1]
H = os.path.dirname(os.path.abspath(__file__))
R = os.path.dirname(os.path.dirname(H))


def edit(name, *pairs):
    s = open(f"{t}/{name}").read()
    for a, b in pairs:
        assert s.count(a) == 1, (name, s.count(a), a[:80])
        s = s.replace(a, b)
    open(f"{t}/{name}", "w").write(s)


for f in ("RSP.vhd", "RDP_command.vhd", "PIF.vhd", "Gamepad.vhd"):
    shutil.copy(f"{R}/build/n64/src/rtl/{f}", f"{t}/rtl/{f}")
shutil.copy(H + "/RSP_core.vhd", t + "/rtl/")
subprocess.run([sys.executable, H + "/edit.py"] + [f"{t}/{f}" for f in ("rtl/RSP.vhd", "rtl/RDP_command.vhd", "rtl/PIF.vhd", "rtl/Gamepad.vhd", "rtl/PI.vhd", "rtl/n64top.vhd", "rtl/gowin/n64_mem.v", "rtl/gowin/n64_sys.v")], check=True)

s = open(t + "/fpga/n64/top.v").read()
i = s.index("    PLL #(", s.index("(* keep *) wire clk1x;")); j = s.index("CLKOUT3(clk5));", i) + len("CLKOUT3(clk5));")
pll = s[i:j]
con = pll
for a, b in ((".MDIV_SEL(25)", ".MDIV_SEL(15)"), (".ODIV0_SEL(30), .ODIV1_SEL(20), .ODIV2_SEL(50), .ODIV3_SEL(10)", ".ODIV0_SEL(11), .ODIV1_SEL(1), .ODIV2_SEL(30), .ODIV3_SEL(6)"),
             (".CLKOUT0(clk1x), .CLKOUT1(clk93)", ".CLKOUT0(clk93), .CLKOUT1(core_clk)")):
    assert pll.count(a) == 1, a
    pll = pll.replace(a, b)
for a, b in ((".IDIV_SEL(1)", ".IDIV_SEL(2)"), (".MDIV_SEL(25)", ".MDIV_SEL(37)"), (".ODIV0_SEL(30), .ODIV1_SEL(20), .ODIV2_SEL(50), .ODIV3_SEL(10)", ".ODIV0_SEL(19)"),
             (', .CLKOUT1_EN("TRUE"), .CLKOUT2_EN("TRUE"), .CLKOUT3_EN("TRUE")', ""), (".ENCLK1(1'b1), .ENCLK2(1'b1), .ENCLK3(1'b1)", ".ENCLK1(1'b0), .ENCLK2(1'b0), .ENCLK3(1'b0)"),
             (") n64_pll (", ") con_pll ("), (".LOCK(n64_lock), .CLKOUT0(clk1x), .CLKOUT1(clk93), .CLKOUT2(pix), .CLKOUT3(clk5)", ".LOCK(con_lock), .CLKOUT0(clk1x)")):
    assert con.count(a) == 1, a
    con = con.replace(a, b)
s = s[:i] + "(* keep *) wire core_clk; wire con_lock;\n    wire [15:0] left, right; wire snd, tmds_clock; wire [2:0] tmds;\n" + pll + "\n" + con + s[j:]
open(t + "/fpga/n64/top.v", "w").write(s)
P = ("have", "we", "adr", "dat", "msk", "take", "got")
Q = ("go", "we", "cmd", "adr", "dat", "ack", "run", "q")
edit("fpga/n64/top.v",
     ("cpu_run && n64_lock}", "cpu_run && n64_lock && con_lock}"),
     (".left(), .right(),\n        .sdr_ras", ".left(left), .right(right), .snd(snd),\n        " + " ".join(f".a_{p}(a_{p})," for p in P) + "\n        " + " ".join(f".h_{p}(h_{p})," for p in Q) + "\n        .sdr_ras"),
     ("    wire sdr_oe;", """    wire a_have, a_we, a_take, a_got, h_go, h_we, h_ack, h_run; wire [24:0] a_adr; wire [255:0] a_dat; wire [31:0] a_msk, h_dat, h_q; wire [2:0] h_cmd; wire [11:2] h_adr;
    ae350_rsp ae (.clk(clk93), .core_clk(core_clk), .run(up[1]), .pclk(pclk), .prst(x_rst), .a_q(x_rdata),
        """ + " ".join(f".a_{p}(a_{p})," for p in P) + "\n        " + ", ".join(f".h_{p}(h_{p})" for p in Q) + ");\n    wire sdr_oe;"),
     # sound beside the picture: rtl/hdmi/, which build.sh has made into hdmi_sound.v
     (""".hs(o_hs), .vs(o_vs),
        .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n), .tmds_d_p(tmds_d_p), .tmds_d_n(tmds_d_n));""", """.vs(o_vs), .left(left), .right(right), .snd(snd), .tmds(tmds), .tmds_clock(tmds_clock));
    ELVDS_OBUF tmds_buf [3:0] (.I({tmds_clock, tmds}), .O({tmds_clk_p, tmds_d_p}), .OB({tmds_clk_n, tmds_d_n}));"""),
     ("    dvi_tx tx (.pix_clk(pix), .pix_clk5(clk5),", "    hdmi_sound tx (.clk_pixel(pix), .clk_pixel_x5(clk5),"))
open(t + "/fpga/n64/top.cst", "a").write('INS_LOC "con_pll" PLL_R[1];\n')
# the DDR3's read delay eight taps below the middle of what the training finds: FPG-034
edit("rtl/ddr3/wr_core.v", ("S_C5: if (cnt == 8'd0)", "S_C5: if (cnt == 8'hf8)"))
c = open(H + "/clocks.sdc").read()
if os.environ.get("HD"):
    # 74.25 MHz and its five times from two PLLs as EspressoTang has them, 50 x 27 / 50 and 27 x 55 / 20 and / 4. The second is at
    # PLL_L[1], whose first output reaches the global clock network (TOL-006): on general wiring short paths come too early
    s = open(t + "/fpga/n64/top.v").read(); i = s.index("    PLL #(", s.index("(* keep *) wire clk1x;")); one = s[i:s.index("CLKOUT3(clk5));", i) + len("CLKOUT3(clk5));")]
    out = '.ODIV0_SEL(11), .ODIV1_SEL(1), .ODIV2_SEL(30), .ODIV3_SEL(6)'; en = ', .CLKOUT1_EN("TRUE"), .CLKOUT2_EN("TRUE"), .CLKOUT3_EN("TRUE")'; last = ".LOCK(n64_lock), .CLKOUT0(clk93), .CLKOUT1(core_clk), .CLKOUT2(pix), .CLKOUT3(clk5)"
    def pll(name, out2, en2, last2, e, fin="50", m=15):
        r = one
        for a, b in ((out, out2), (en, en2), (last, last2), (") n64_pll (", f") {name} ("), (".ENCLK1(1'b1), .ENCLK2(1'b1), .ENCLK3(1'b1)", f".ENCLK1(1'b{int(e > 1)}), .ENCLK2(1'b0), .ENCLK3(1'b0)"), ('.FCLKIN("50")', f'.FCLKIN("{fin}")'), (".MDIV_SEL(15)", f".MDIV_SEL({m})")) + (((".CLKIN(sys_clk)", ".CLKIN(clk27)"),) if fin == "27" else ()):
            assert r.count(a) == 1, (name, a); r = r.replace(a, b)
        return r
    two = ', .CLKOUT1_EN("TRUE")'
    s = s.replace(one, "wire clk27;\n" + pll("n64_pll", ".ODIV0_SEL(11), .ODIV1_SEL(1)", two, ".LOCK(n64_lock), .CLKOUT0(clk93), .CLKOUT1(core_clk)", 2) + "\n"
                  + pll("pix_pll27", ".ODIV0_SEL(50)", "", ".LOCK(), .CLKOUT0(clk27)", 1, m=27) + "\n" + pll("pix_pll", ".ODIV0_SEL(20), .ODIV1_SEL(4)", two, ".LOCK(), .CLKOUT0(pix), .CLKOUT1(clk5)", 2, "27", 55))
    open(t + "/fpga/n64/top.v", "w").write(s)
    open(t + "/fpga/n64/top.cst", "a").write('INS_LOC "pix_pll27" PLL_R[3];\nINS_LOC "pix_pll" PLL_L[1];\n')
    for f in ("n64_pic", "n64_snd"):
        v = open(f"{t}/rtl/gowin/{f}.v").read(); open(f"{t}/rtl/gowin/{f}.v", "w").write("`define HD\n" + v)
    for a, b in (("-name pix -period 40.000", "-name pix -period 13.200"), ("-name clk5 -period 8.000", "-name clk5 -period 2.694")):
        assert c.count(a) == 1; c = c.replace(a, b)
    edit("fpga/sta.py", ('"pix": (40.0,', '"pix": (13.468,'))
open(t + "/clocks.sdc", "w").write(c)
for f in ("ae350_rsp", "rsp_window", "ahb_ddr3", "ahb_ram", "ahb_boot_rom"):
    shutil.copy(f"{H}/{f}.v", t + "/rtl/gowin/")
shutil.copy(R + "/study/rsp/setup.v", t + "/rtl/gowin/")
subprocess.run(["bash", H + "/rom.sh", t + "/ae350.hex"], check=True)
new = " ".join(f"$root/rtl/gowin/{f}.v" for f in ("ae350_rsp", "rsp_window", "ahb_ddr3", "ahb_ram", "ahb_boot_rom", "setup"))
edit("fpga/n64/build.sh", ("$root/rtl/gowin/n64_sys.v ", "$root/rtl/gowin/n64_sys.v " + new + " "), ("$root/rtl/gowin/dvi_tx.v", "$root/hdmi_sound.v"), ("HEX=$root/build/pif.hex", 'HEX="$root/build/pif.hex $root/ae350.hex"'),
     ("*n64_mem*", "*n64_mem* ae350_rsp rsp_window *ahb_* *xfifo* setup"))
edit("fpga/sta.py", ('"clk1x": (22.222,', '"clk1x": (20.541,'), ('"clk93": (14.4,', '"clk93": (14.667,'))
c = open(H + "/../full/cpu_port.v").read(); assert c.count("KHZ = 69444") == 1
open(t + "/rtl/gowin/cpu_port.v", "w").write(c.replace("KHZ = 69444", "KHZ = 68182"))
edit("fpga/n64/build.sh", (os.path.realpath(H + "/../full/cpu_port.v"), "$root/rtl/gowin/cpu_port.v"))

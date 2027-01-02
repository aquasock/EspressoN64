#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""edit.py FILE...: the console's files with the AE350 as the RSP and the triangle setup before the RDP, in place, each by its name:
RSP.vhd and RDP_command.vhd as MiSTer has them, n64top.vhd after study/full/top.py, n64_mem.v and n64_sys.v of study/rdp/."""
import os
import sys

H = [("h_go", "in", ""), ("h_we", "in", ""), ("h_cmd", "in", "(2 downto 0)"), ("h_adr", "in", "(11 downto 2)"), ("h_dat", "in", "(31 downto 0)"),
     ("h_ack", "out", ""), ("h_q", "out", "(31 downto 0)"), ("h_run", "out", "")]
PORTS = "".join(f"      {n:21} : {d:3} std_logic{'_vector' + w if w else ''};\n" for n, d, w in H)
MAP = "      " + ", ".join(f"{n} => {n}" for n, _, _ in H) + ",\n"
VH = ".h_go(h_go), .h_we(h_we), .h_cmd(h_cmd), .h_adr(h_adr), .h_dat(h_dat), .h_ack(h_ack), .h_q(h_q), .h_run(h_run),"

EDITS = {
    "RSP.vhd": [("   port \n   (\n      clk1x                : in  std_logic;\n", "   port \n   (\n" + PORTS + "      clk1x                : in  std_logic;\n"),
                ("   iRSP_core : entity work.RSP_core\n   port map\n   (\n", "   iRSP_core : entity work.RSP_core\n   port map\n   (\n" + MAP)],
    "n64top.vhd": [("      fb_room                 : in  std_logic;\n", PORTS + "      fb_room                 : in  std_logic;\n"),
                   ("   iRSP : entity work.RSP\n", "   iRSP : entity work.RSP\n@@")],
    # it clears the EEPROM a second after the start, when what was saved is in it: n64_save.v fills it always
    # MiSTer's waits are counted in ticks of 62.5 MHz, and clk1x has 48.684 here: 13600, 1420 and 1986 (a byte on the controller's line, 32 us)
    # are so many fewer, and the cartridge's count goes on by 9 in 7 ticks. CICTYPE says 6101 for all games: only those for a 6105 ask
    # for its answer, so the PIF gives it to whoever asks.
    "PIF.vhd": [("   signal INITDONE         : std_logic := '0';", "   signal INITDONE         : std_logic := '1';"),
                ("if (CICTYPE = CIC_TYPE_6105 or CICTYPE = CIC_TYPE_7105) then", "if (true) then"),
                ("slowcnt <= 13600;", "slowcnt <= 10594;"),
                ("                  slowcnt <= 1420;", "                  slowcnt <= 1106;"), ("slowcnt       <= 1420;", "slowcnt       <= 1106;")],
    "Gamepad.vhd": [("when (slowcnt = 1986) else", "when (slowcnt = 1547) else")],
    "PI.vhd": [("   signal rom_slow_cnt           : unsigned(31 downto 0) := (others => '0');", "   signal rom_slow_cnt           : unsigned(31 downto 0) := (others => '0');\n   signal rom_slow_of7           : integer range 0 to 6 := 0;"),
               ("            rom_slow_cnt <= rom_slow_cnt + 1;", """            if (rom_slow_of7 = 6) then rom_slow_of7 <= 0; else rom_slow_of7 <= rom_slow_of7 + 1; end if;
            if (rom_slow_of7 = 0 or rom_slow_of7 = 3) then rom_slow_cnt <= rom_slow_cnt + 2; else rom_slow_cnt <= rom_slow_cnt + 1; end if;""")],
    "RDP_command.vhd": [
        ("   signal zbuffer : std_logic;     \n", """   signal zbuffer : std_logic;     

   -- between the queue and the rest: study/rsp/setup.v
   component setup is
      port (clk, rst : in std_logic; in_d : in std_logic_vector(63 downto 0); in_v : in std_logic; in_r : out std_logic;
         out_d : out std_logic_vector(63 downto 0); out_v : out std_logic; out_r : in std_logic);
   end component;
   signal q_Dout : std_logic_vector(63 downto 0);
   signal q_Empty, q_Rd, s_ready, s_valid : std_logic;
"""),
        ("      Dout     => cmdfifo_Dout,    \n      Rd       => cmdfifo_Rd,      \n      Empty    => cmdfifo_Empty   \n   );\n", """      Dout     => q_Dout,
      Rd       => q_Rd,
      Empty    => q_Empty
   );
   isetup : setup
   port map (clk => clk1x, rst => reset, in_d => q_Dout, in_v => not q_Empty, in_r => s_ready, out_d => cmdfifo_Dout, out_v => s_valid, out_r => cmdfifo_Rd);
   q_Rd <= s_ready and not q_Empty; cmdfifo_Empty <= not s_valid;
""")],
    "n64_mem.v": [
        ("    // what it has to be told, on pclk,", """    // the AE350, on pclk, before all but those two: a line read, or bytes written (e_msk set for those not to write)
    input  wire         e_have, e_we,
    input  wire [24:0]  e_adr,
    input  wire [255:0] e_dat,
    input  wire [31:0]  e_msk,
    output wire         e_take, e_got,
    // what it has to be told, on pclk,"""),
        ("kind == 2'd0", "kind == 3'd0"), ("kind == 2'd1", "kind == 3'd1"), ("kind == 2'd2", "kind == 3'd2"), ("kind == 2'd3", "kind == 3'd3"),
        ("    reg  [1:0]   ofb = 2'd0;", "    reg  [2:0]   ofb = 3'd0;"), ("reg [1:0] kinds [0:63];", "reg [2:0] kinds [0:63];"), ("    reg  [1:0]  kind = 2'd0; ", "    reg  [2:0]  kind = 3'd0; "),
        ("    assign c_take = c_have && !p_have && !u_have && nt_room &&", """    wire         e_go = e_have && (nt_room || !e_we);
    assign e_take = e_go && !p_have && !u_have && (!v || x_ready), e_got = x_rvalid && kind == 3'd4;
    assign c_take = c_have && !p_have && !u_have && !e_go && nt_room &&"""),
        ("f_have && !c_have && !p_have && !u_have &&", "f_have && !c_have && !p_have && !u_have && !e_go &&"),
        ("v <= u_have || p_have ||", "v <= u_have || p_have || e_go ||"),
        ("ofb <= p_have ? 2'd2 : u_have ? 2'd3 : {1'b0, !c_have};", "ofb <= p_have ? 3'd2 : u_have ? 3'd3 : e_go ? 3'd4 : {2'b00, !c_have};"),
        ("u_have ? u_we : c_have && c_out[99]", "u_have ? u_we : e_go ? e_we : c_have && c_out[99]"),
        ("u_have ? u_adr : c_have ?", "u_have ? u_adr : e_go ? e_adr : c_have ?"),
        ("u_have ? u_dat : {4{", "u_have ? u_dat : e_go ? e_dat : {4{"),
        ("o_msk <= u_have && !p_have ? ~u_msk : b_msk;", "o_msk <= p_have ? b_msk : u_have ? ~u_msk : e_go ? e_msk : b_msk;"),
        ("n_w <= c_take && c_out[99] && c_out[98:92] == 7'd0;", "n_w <= (c_take && c_out[99] && c_out[98:92] == 7'd0) || (e_take && e_we && e_adr[24:18] == 7'd0);"),
        ("n_a <= c_out[91:74];", "n_a <= e_go ? e_adr[17:0] : c_out[91:74];")],
    "n64_sys.v": [
        ("    input  wire         pix, output wire o_de,", """    // the AE350: its memory, on pclk, whose answers are x_rdata, and its window onto the RSP
    input  wire a_have, a_we, input wire [24:0] a_adr, input wire [255:0] a_dat, input wire [31:0] a_msk, output wire a_take, a_got,
    input  wire h_go, h_we, input wire [2:0] h_cmd, input wire [11:2] h_adr, input wire [31:0] h_dat, output wire h_ack, h_run, output wire [31:0] h_q,
    input  wire         pix, output wire o_de,"""),
        ("        .clk1x(clk1x), .clk93(clk93), .clk2x(clk2x), .clkvid(clkvid), .reset(rst1),", "        " + VH + "\n        .clk1x(clk1x), .clk93(clk93), .clk2x(clk2x), .clkvid(clkvid), .reset(rst1),"),
        ("        .fence(fence), .nt_room(nt_room), .nt_put(nt_put), .nt_d(nt_d),\n        .pclk(pclk)",
         "        .e_have(a_have), .e_we(a_we), .e_adr(a_adr), .e_dat(a_dat), .e_msk(a_msk), .e_take(a_take), .e_got(a_got),\n        .fence(fence), .nt_room(nt_room), .nt_put(nt_put), .nt_d(nt_d),\n        .pclk(pclk)")],
}
if __name__ == "__main__":
    for f in sys.argv[1:]:
        s = open(f, encoding="latin-1", newline="").read(); crlf = "\r\n" in s; s = s.replace("\r\n", "\n")
        for a, b in EDITS[os.path.basename(f)]:
            assert s.count(a) == 1, (f, s.count(a), a)
            s = s.replace(a, b)
        if "@@" in s:                               # the first port map after the mark
            i = s.index("@@"); j = s.index("   (\n", s.index("port map", i)) + len("   (\n"); s = s[:i] + s[i + 2:j] + MAP + s[j:]
        open(f, "w", encoding="latin-1", newline="").write(s.replace("\n", "\r\n") if crlf else s)

# SPDX-License-Identifier: GPL-3.0-or-later
"""top.py IN.vhd OUT.vhd: study/rdp/n64top.vhd with cpu_tang.vhd in the place of MiSTer's CPU and its ports led outside."""
import sys
s = open(sys.argv[1]).read()
def sub(a, b):
    global s
    assert s.count(a) == 1, (s.count(a), a)
    s = s.replace(a, b)
P = [("u_clk", "in  std_logic"), ("u_rst", "in  std_logic"), ("u_have", "out std_logic"), ("u_we", "out std_logic"), ("u_adr", "out std_logic_vector(24 downto 0)"),
     ("u_dat", "out std_logic_vector(255 downto 0)"), ("u_msk", "out std_logic_vector(31 downto 0)"), ("u_take", "in  std_logic"), ("u_got", "in  std_logic"),
     ("u_q", "in  std_logic_vector(255 downto 0)"), ("fence", "out std_logic"), ("nt_room", "out std_logic"), ("nt_put", "in  std_logic"), ("nt_d", "in  std_logic_vector(19 downto 0)")]
sub("      fb_room                 : in  std_logic;\n", "".join(f"      {n:23} : {t};\n" for n, t in P) + "      fb_room                 : in  std_logic;\n")
sub("   icpu : entity work.cpu\n", "   icpu : entity work.cpu_tang\n")
sub("      SS_idle              => open --SS_idle_cpu\n", "      SS_idle              => open,\n      " + ", ".join(f"{n} => {n}" for n, _ in P) + "\n")
open(sys.argv[2], "w").write(s)

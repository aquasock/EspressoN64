# SPDX-License-Identifier: GPL-3.0-or-later
"""board.py TREE: puts study/cpu/'s CPU, on a clock of its own, into build.sh's copy of the repository, after study/rdp/board.py."""
import os
import subprocess
import sys

t = sys.argv[1]
H = os.path.dirname(os.path.abspath(__file__))
C = os.path.dirname(H) + "/cpu/"


def edit(name, *pairs):
    s = open(f"{t}/{name}").read()
    for a, b in pairs:
        assert s.count(a) == 1, (name, s.count(a), a[:80])
        s = s.replace(a, b)
    open(f"{t}/{name}", "w").write(s)


subprocess.run([sys.executable, H + "/top.py", t + "/rtl/n64top.vhd", t + "/rtl/n64top.new"], check=True)
os.replace(t + "/rtl/n64top.new", t + "/rtl/n64top.vhd")
open(t + "/cpu_tang.vhd", "w").write(open(H + "/cpu_tang.vhd").read())       # not in rtl/, whose files replace MiSTer's
edit("sim/elab.sh", ("ghdl -a $f $root/rtl/n64top.vhd", "ghdl -a $f $root/cpu_tang.vhd; ghdl -a $f $root/rtl/n64top.vhd"))
s = open(t + "/rtl/gowin/n64_sys.v").read()
open(t + "/rtl/gowin/n64_sys.v", "w").write("`define FULL_CPU\n" + s)
v = " ".join([H + "/cpu_port.v"] + [C + f + ".v" for f in ("cpu", "core", "fp", "md", "sys", "l2")])
edit("fpga/n64/build.sh", ("$root/rtl/gowin/n64_sys.v", "$root/rtl/gowin/n64_sys.v " + v),
     ("*nine_queue*", "*nine_queue* cpu_port cpu core fp md sys l2"))
# the CPU's clock is the same PLL's, but nothing crosses to it in one clock
edit("fpga/sta.py", ('"clk93": (16.0, "n64")', '"clk93": (14.4, "cpu")'))

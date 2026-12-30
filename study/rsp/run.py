# SPDX-License-Identifier: GPL-3.0-or-later
"""run.py ADDRESS: sends build/rsp/rsptime and jobs.pak to the board under EspressoOS, runs them once (about half a minute) and keeps
what they say in build/rsp/board.txt. TANG= EspressoTang, whose tools reach the board."""
import os
import sys
import time

here = os.path.dirname(os.path.abspath(__file__))
root = os.path.dirname(os.path.dirname(here))
sys.path.insert(0, os.environ.get("TANG", root + "/../EspressoTang") + "/tools")
import one_wire     # noqa: E402
import over_ssh     # noqa: E402

o = root + "/build/rsp/"
with one_wire.open_port(timeout=0.02) as s:
    sh = one_wire.Shell(s)
    s.write(b"\x03\x15\r")
    sh.wait(one_wire.PROMPT, 10)
    t = time.time()
    for f in ("rsptime", "jobs.pak"):
        over_ssh.send(sh, sys.argv[1], open(o + f, "rb").read(), "/tmp/" + f)
    print(f"sent in {time.time() - t:.0f} s")
    status, out = sh.run("/tmp/rsptime /tmp/jobs.pak", 100)
    open(o + "board.txt", "w").write(out)
    print("status", status, f"{time.time() - t:.0f} s", out[-60:])
    sh.run("rm /tmp/rsptime /tmp/jobs.pak", 10)

#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""ddr3_lock.py ROUTED.json [OUT]: keep where an image has the DDR3's logic, for place.py,
and that of n64_mem.v, whose RAMs find no empty cells between it otherwise.

ROUTED.json is pnr.sh's, of an image that passed its memory test on the board. OUT is
ddr3_place.txt.gz beside this file: a cell, its type and its place a line, tabs between.
"""
import gzip
import json
import os
import sys

out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "ddr3_place.txt.gz")
cells = json.load(open(sys.argv[1]))["modules"]["top"]["cells"]
rows = sorted(f"{n}\t{c['type']}\t{c['attributes']['NEXTPNR_BEL']}" for n, c in cells.items()
              if n.startswith(("bnd_lo", "bnd_hi", "core.", "glue.", "n64.mem.")) and "NEXTPNR_BEL" in c["attributes"])
with open(out, "wb") as f, gzip.GzipFile(filename="", mode="wb", fileobj=f, mtime=0) as z:
    z.write(("\n".join(rows) + "\n").encode())
print(len(rows), "places,", os.path.getsize(out), "bytes")

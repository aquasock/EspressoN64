#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""pack.py CART.z64 PROGRAM.bin OUT.z64: the AE350's program behind a cartridge, where boot.S looks for it. PROGRAM.bin starts at 5C00_0000."""
import struct
import sys

cart, prog = open(sys.argv[1], "rb").read(), open(sys.argv[2], "rb").read()
assert cart[:4] == bytes.fromhex("80371240"), "not a .z64"
prog += bytes(-len(prog) % 8)
total = sum(struct.unpack(f"<{len(prog) // 4}I", prog)) & 0xffffffff
assert len(prog) <= 0x200000
cart += bytes(-len(cart) % 0x10000)
assert len(cart) <= 64 << 20
open(sys.argv[3], "wb").write(cart + struct.pack("<8I", 0x31505352, 0x30353341, len(prog), total, 0x5c000000, 0, 0, 0) + prog)
print(f"{len(cart)} bytes of cartridge, {len(prog)} of program")

#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""pack.py CART.z64 PROGRAM.bin OUT.z64 [DATA]: the AE350's program behind a cartridge, where boot.S looks for it. PROGRAM.bin starts at 5C00_0000,
with the address of these eight words in a0; the sixth says how far behind them DATA stands."""
import struct
import sys

cart, prog = open(sys.argv[1], "rb").read(), open(sys.argv[2], "rb").read()
assert cart[:4] == bytes.fromhex("80371240"), "not a .z64"
prog += bytes(-len(prog) % 8)
total = sum(struct.unpack(f"<{len(prog) // 4}I", prog)) & 0xffffffff
assert len(prog) <= 0x200000
cart += bytes(-len(cart) % 0x10000)
data = open(sys.argv[4], "rb").read() if len(sys.argv) > 4 else b""
at = -(-(32 + len(prog)) // 4096) * 4096 if data else 0
assert len(cart) + at + len(data) <= 64 << 20
image = struct.pack("<8I", 0x31505352, 0x30353341, len(prog), total, 0x5c000000, at, 0, 0) + prog
open(sys.argv[3], "wb").write(cart + image + (bytes(at - len(image)) + data if data else b""))
print(f"{len(cart)} bytes of cartridge, {len(prog)} of program")

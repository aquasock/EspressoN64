#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""boot_rom.py GAME.z64 OUT.z64: a game for any CIC, made to start on a console that gives them all the 6102's seed.

boot/start.s takes the place of the game's boot code, which goes behind the game. A game for a 6101 or 6102 is left as it is.
Tried on the board with a 6103, Banjo-Kazooie. study/ae350/rsp.sh does this by itself. Needs MIPS binutils, as boot/build.sh."""
import os, subprocess, sys, tempfile, zlib
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SEED = {0x6170a4a1: 0x3f, 0x90bb6cb5: 0x3f, 0x0b050ee0: 0x78, 0x98bc2c86: 0x91, 0xacc8580a: 0x85}     # 6101, 6102, 6103, 6105, 6106
game = bytearray(open(sys.argv[1], "rb").read())
assert game[:4] == bytes.fromhex("80371240"), "not a .z64"
code = bytes(game[0x40:0x1000]); kind = zlib.crc32(code)
if os.environ.get("SEED_AS"): SEED[kind] = int(os.environ["SEED_AS"], 16)     # as if it were for that one: boot_test.sh
if kind not in SEED: print(f"boot code {kind:08x} is not a known one: left as it is")
elif SEED[kind] != 0x3f:
    game += bytes(-len(game) % 0x10000)
    with tempfile.TemporaryDirectory() as t:
        with open(t + "/s.s", "w") as out: out.write(f".set ORIG, {0xb0000000 + len(game)}\n.set SEED, {SEED[kind]}\n" + open(ROOT + "/boot/start.s").read())
        subprocess.run(["bash", ROOT + "/boot/build.sh", t + "/s.z64", t + "/s.s"], check=True); start = open(t + "/s.z64", "rb").read()[0x40:]
    assert len(start) <= len(code)
    game[0x40:0x40 + len(start)] = start; game += code
    print(f"boot code with seed {SEED[kind]:02x} goes behind the game")
open(sys.argv[2], "wb").write(game)

#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""launcher_file.py n64.program: what EspressoTang's `n64` puts behind each game, for /sd/cores on its card.

The AE350's program as study/ae350/rsp.sh has it, and boot/start.s, for games of other CICs than the 6101 and 6102, with the places of
the two numbers that depend on the game, and saves.txt. Needs what rsp.sh and boot/build.sh need. All numbers are 32 bits, low byte first:
"ETN2", the bytes after this head and their CRC-32, the starter's length, the places in it of ORIG's upper half and of SEED (two bytes
each, high byte first), the program's length, the list's, and the CRC-32 of these 32 bytes. Then the starter, the program with pack.py's eight words, and the
list: four letters and a byte, n64_sys.v's number for what such a game saves in; _ is any country that is not before it."""
import os, struct, subprocess, sys, tempfile, zlib
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")


def starter(folder, orig, seed):
    with open(folder + "/s.s", "w") as out: out.write(f".set ORIG, {orig}\n.set SEED, {seed}\n" + open(ROOT + "/boot/start.s").read())
    subprocess.run(["bash", ROOT + "/boot/build.sh", folder + "/s.z64", folder + "/s.s"], check=True)
    return open(folder + "/s.z64", "rb").read()[0x40:]


def place(one, other, was):
    """Where the only two bytes are in which they differ."""
    at = [i for i in range(0, len(one), 2) if one[i:i + 2] != other[i:i + 2]]
    assert len(one) == len(other) and len(at) == 1 and one[at[0]:at[0] + 2] == struct.pack(">H", was), at
    return at[0]


if len(sys.argv) != 2: sys.exit(__doc__)
with tempfile.TemporaryDirectory() as t:
    plain = starter(t, 0xb1230000, 0x45)
    orig, seed = place(plain, starter(t, 0xbedc0000, 0x45), 0xb123), place(plain, starter(t, 0xb1230000, 0x9a), 0x45)
    plain += bytes(-len(plain) % 4)
    # An empty cartridge, which rsp.sh leaves as it is.
    open(t + "/game", "wb").write(bytes.fromhex("80371240") + bytes(0xfffc))
    subprocess.run(["bash", ROOT + "/study/ae350/rsp.sh", t + "/game", t + "/out"], check=True)
    program = open(t + "/out", "rb").read()[0x10000:]
assert program[:8] == b"RSP1A350" and len(plain) <= 0xfc0
kinds = "none eeprom512 eeprom2k sram32k sram96k flash128k".split()
saves = sorted(line[:4].encode() + bytes([kinds.index(line.split()[1])]) for line in open(ROOT + "/tools/saves.txt") if line[0] != "#")
assert len({save[:4] for save in saves}) == len(saves) and all(b"A" <= save[3:4] <= b"_" for save in saves)     # _ is behind the letters
saves = b"".join(saves)
body = plain + program + saves
head = struct.pack("<4s7I", b"ETN2", len(body), zlib.crc32(body), len(plain), orig, seed, len(program), len(saves))
open(sys.argv[1], "wb").write(head + struct.pack("<I", zlib.crc32(head)) + body)
print(f"{sys.argv[1]}: {len(body) + 36} bytes, {len(plain)} of starter with its numbers at {orig} and {seed}, {len(program)} of program, {len(saves) // 5} games")

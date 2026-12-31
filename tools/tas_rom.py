#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""tas_rom.py GAME.z64 RUN.m64 OUT.z64: Super Mario 64 (Japan) that plays a recording of Mupen64's by itself.

The game reads the controller in one place, osContGetReadData. That function is replaced, in its own room, by one that takes
the next four bytes of the recording, which stands behind the game in the cartridge. After the last of them nothing is pressed.

OUT.z64 goes through study/ae350/rsp.sh and then to the board with run_test.py. The game and the recording are your own; the one
played here is TASVideos' "1 Key" (submission 7161), by its authors named in the README."""
import hashlib, struct, sys
AT, ROOM, BASE = 0x80322bf4, 42, 0x80246000 - 0x1000
rom, run = bytearray(open(sys.argv[1], "rb").read()), open(sys.argv[2], "rb").read()
assert hashlib.sha1(rom).hexdigest() == "8a20a5c83d6ceb0f0506cfc9fa20d8f438cafe51", "not Super Mario 64 (Japan) as .z64"
assert run[:4] == b"M64\x1a" and run[4] == 3 and run[0x15] == 1 and run[0x1c] == 2, "not a recording from power-on for one controller"
assert run[0xe4:0xe8] == rom[0x10:0x14], "the recording is for another version of the game"
n = struct.unpack_from("<I", run, 0x18)[0]
inputs = run[0x400:0x400 + 4 * n]      # one for each time the game takes them; the console is asked once more, at the start
n = len(inputs) // 4; assert n < 32768
zero, at, a0, t0, t1, t2, t3, t4, t5, t6, t7, ra = 0, 1, 4, 8, 9, 10, 11, 12, 13, 14, 15, 31
def i(op, rt, rs, im): return op << 26 | rs << 21 | rt << 16 | im & 0xffff
def r(f, rd, rs, rt, sh=0): return rs << 21 | rt << 16 | rd << 11 | sh << 6 | f
LUI, ADDIU, SLTIU, ANDI, LW, SW, SH, SB, BEQ, BNE = 15, 9, 11, 12, 35, 43, 41, 40, 4, 5
def code(ctr):
    hi, lo = (ctr + 0x8000) >> 16, ctr & 0xffff
    c = [i(LUI, t0, 0, hi), i(LW, t1, t0, lo), 0, i(SLTIU, at, t1, n), None, r(37, t2, 0, 0),       # t1: how many were read
         i(ADDIU, t3, t1, 1), i(SW, t3, t0, lo), r(0, t1, 0, t1, 2), i(LUI, t3, 0, 0xb000 + (len(rom) >> 16)), r(33, t3, t3, t1),
         0x40006000 | t4 << 16, i(ADDIU, t5, 0, -2), r(36, t5, t5, t4), 0x40806000 | t5 << 16, 0, 0, 0,      # nobody starts a DMA meanwhile
         i(LUI, t6, 0, 0xa460), i(LW, t7, t6, 0x10), i(ANDI, t7, t7, 3), i(BNE, 0, t7, -3), 0, i(LW, t2, t3, 0),
         0x40806000 | t4 << 16, 0]
    c[4] = i(BEQ, 0, at, len(c) - 5)
    return c + [r(2, t7, 0, t2, 16), i(SH, t7, a0, 0), r(2, t7, 0, t2, 8), i(SB, t7, a0, 2), i(SB, t2, a0, 3), r(8, 0, ra, 0), i(SB, 0, a0, 4)]
ctr = AT + 4 * (len(code(0)) + 1) & ~7
c = code(ctr); c += [0] * ((ctr - AT) // 4 - len(c)) + [0]
assert len(c) <= ROOM, len(c)
struct.pack_into(f">{len(c)}I", rom, AT - BASE, *c)
def crc(rom):       # the boot code's sum of the first MiB, for a cartridge with a CIC 6102
    m = 0xffffffff; t1 = t2 = t3 = t4 = t5 = t6 = 0xf8ca4ddc
    for d in struct.unpack_from(">262144I", rom, 0x1000):
        s = t6 + d & m
        if s < t6: t4 = t4 + 1 & m
        t6 = s; t3 ^= d; k = d & 31; q = (d << k | d >> (32 - k)) & m
        t5 = t5 + q & m
        t2 ^= q if t2 > d else t6 ^ d
        t1 = t1 + (t5 ^ d) & m
    return t6 ^ t4 ^ t3, t5 ^ t2 ^ t1
game = open(sys.argv[1], "rb").read()
assert crc(game) == struct.unpack_from(">2I", game, 0x10), "the sum over the untouched game is not its own"
struct.pack_into(">2I", rom, 0x10, *crc(rom))
open(sys.argv[3], "wb").write(rom + inputs)
print(f"{n} inputs behind {len(rom)} bytes of game, {len(c)} words in the place of osContGetReadData")

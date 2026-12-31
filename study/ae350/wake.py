#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""wake.py CART.z64 OUT.z64: a cartridge whose boot code first starts the RSP and waits until it stops, which wakes the AE350's
program behind it (boot.S). For boot code with room after 0xA84 and a first instruction that may be left out, as libdragon's."""
import struct
import sys

d = bytearray(open(sys.argv[1], "rb").read())
at = 0xA90
assert not any(d[at:at + 64]), "no room"
code = [0x3C08A404,  # lui   t0, 0xa404
        0xAD000010,  # sw    zero, 0x10(t0)    leave as it is
        0x3C09A408, 0xAD200000,                # SP_PC = 0
        0x24090005, 0xAD090010,                # neither halted nor broken
        0x8D090010,  # 1: lw t1, 0x10(t0)
        0x31290001, 0x1120FFFD, 0x00000000,    # until halted
        0x24090004, 0xAD090010]                # not broken either, as it was
back = 0x44
j = lambda a, to: 0x10000000 | ((to - a - 4) >> 2) & 0xffff
code += [j(at + 4 * len(code), back), 0]
struct.pack_into(f">{len(code)}I", d, at, *code)
struct.pack_into(">I", d, 0x40, j(0x40, at))
open(sys.argv[2], "wb").write(d)

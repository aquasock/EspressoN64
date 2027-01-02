#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Run a test core on the board and keep what it says.

    tools/run_test.py [--seconds N] [--rom ROM.z64] [--start TEXT] [--pad SECOND:HEX,...]
                      [--save KIND[:FILE]] <file.core> <text file>

The board must be on the PC's USB with EspressoOS at its prompt and be in the
PC's network: it fetches the file itself, to /sd/cores, and `core` loads it. The
core in the FPGA's flash is not touched, and comes back in the end by itself
(`reload` over USB), and the file is deleted. With --rom the core is asked to run
that cartridge (rtl/gowin/n64_sys.v), and the time starts when it does; a line of
its counters is asked for every five seconds and at the end. --pad presses the first
controller's buttons at those seconds, four bytes in hexadecimal as n64_sys.v has them.
--save says what the cartridge saves in, 1 to 5 as n64_save.v has them, and what is in there, or nothing yet;
what is there at the end goes to the text file's name with .sav, if the game has written anything.
"""
import argparse
import os
import struct
import subprocess
import sys
import time

TANG = os.environ.get("ESPRESSOTANG") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../EspressoTang")
sys.path.insert(0, os.path.join(TANG, "tools"))
import one_wire
import over_ssh

BOARD = os.environ.get("BOARD_ADDRESS", "10.10.0.32")


def prompt(ser):
    sh = one_wire.Shell(ser)
    ser.write(b"\x03\x15\r")        # out of the launcher
    sh.wait(one_wire.PROMPT, 10)
    return sh


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--seconds", type=float, default=6)
    parser.add_argument("--rom")
    parser.add_argument("--start", default="N64", help="what starts the time without --rom")
    parser.add_argument("--pad", default="")
    parser.add_argument("--save", default="0")
    parser.add_argument("core")
    parser.add_argument("text")
    args = parser.parse_args()
    pads = [(float(t), bytes.fromhex(b)) for t, b in (p.split(":") for p in args.pad.split(",") if p)]
    rom = b""
    if args.rom:
        with open(args.rom, "rb") as source:
            rom = source.read()
        assert rom[:4] == bytes.fromhex("80371240"), "not a .z64"
        rom += bytes(-len(rom) % 8)
        rom = b"N64R" + struct.pack("<II", len(rom), sum(rom) & 0xffffffff) + rom
    kind, _, saved = args.save.partition(":")
    kind = int(kind)
    size = [0, 512, 2048, 32768, 98304, 131072][kind]
    saved = open(saved, "rb").read() if saved else b"\xff" * size
    assert len(saved) == size, "not as large as that kind"
    settings = bytes([kind]) + 0x81C0D264752BF39F.to_bytes(8, "little")     # the usual buttons
    settings = b"N64C" + settings + bytes([-sum(settings) & 0xff])
    name = "/sd/cores/" + os.path.basename(args.core)
    with open(args.core, "rb") as source:
        data = source.read()
    start = (b"N64 save ok" if kind else b"N64 rom ok") if rom else args.start.encode()
    with one_wire.open_port(timeout=0.02) as ser:
        sh = prompt(ser)
        over_ssh.send(sh, BOARD, data, name)
        ser.write(f"core {name}\r".encode())
        said, ask, end, asked, at = b"", 0, time.monotonic() + 40, 0, 0
        while time.monotonic() < end:
            part = ser.read(65536)
            if part and start not in said and start in said + part:
                end = time.monotonic() + args.seconds
                began = time.monotonic()
                ask = time.monotonic() + 5
            said += part
            if rom and b"N64 ready" in said:
                begun = time.monotonic()
                ser.write_timeout = 30 + len(rom) / 250_000      # it goes at 500 KB a second
                if kind:
                    ser.write(settings)
                    while b"N64 set" not in said: said += ser.read(65536)
                ser.write(rom)
                print(f"cartridge sent in {time.monotonic() - begun:.1f} s")
                rom = b""
                end = time.monotonic() + 10
            wants = said.partition(b"N64 rom ok")[2].split()
            if kind and wants and start not in said and len(wants[0]) > asked:        # a block at a time, until it is right
                at += wants[0][asked:asked + 1] == b">"
                asked += 1
                block = saved[512 * at - 512:512 * at]
                ser.write(block + struct.pack("<H", sum(block) & 0xffff))
            if args.rom and start in said and pads and time.monotonic() - began >= pads[0][0]:
                ser.write(b"J" + pads.pop(0)[1])
            if args.rom and start in said and time.monotonic() > min(ask, end - 0.3):
                ser.write(b"?")
                ask = time.monotonic() + 5
        if kind and start in said:
            said += ser.read(65536)
            ser.write(b"V")
            line, have, mark = b"", b"", time.monotonic()
            while b"N64 save no" not in line and b"N64 save is" not in line and time.monotonic() - mark < 2: line += ser.read(1)
            while b"N64 save is" in line and len(have) < size:
                while ser.read(1) != b"<": assert time.monotonic() - mark < 20, "the save stopped"
                block = b""
                while len(block) < 514: block += ser.read(514 - len(block)); assert time.monotonic() - mark < 20, "the save stopped"
                good = sum(block[:512]) & 0xffff == struct.unpack("<H", block[512:])[0]
                have += block[:512] if good else b""
                ser.write(b"+" if good else b"-")
            print("saved:", f"{len(have)} bytes" if have else "nothing new" if b"save no" in line else "no answer")
            if have: open(args.text + ".sav", "wb").write(have)
    with open(args.text, "wb") as out:
        out.write(said)
    print(f"\n{len(said)} bytes kept")
    subprocess.run([sys.executable, os.path.join(TANG, "tools/bl616.py"), "reload"], check=False)
    time.sleep(12)
    with one_wire.open_port(timeout=0.02) as ser:
        prompt(ser).run(f"rm {name}")


if __name__ == "__main__":
    main()

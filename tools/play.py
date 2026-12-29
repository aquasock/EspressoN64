#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Play a cartridge on the board, with this PC's keyboard as the controller.

    tools/play.py [--log FILE] [--seconds N] <file.core> <ROM.z64>

As run_test.py, the core is loaded from EspressoOS's prompt and the FPGA's flash is
not touched: Q, or the time's end, brings EspressoOS back. A terminal says when a key
goes down but not when it comes up, so a button is held for a quarter of a second
after its last key.

    arrows  stick      X  A         C  B       Z  Z       Enter  start
    W A S D cross      I J K L  C buttons      E  R       Q  end
"""
import argparse
import os
import select
import struct
import subprocess
import sys
import termios
import time
import tty

import run_test
from run_test import one_wire, over_ssh

A, B, Z, START, UP, DOWN, LEFT, RIGHT = (1 << n for n in range(31, 23, -1))
L, R, CU, CD, CL, CR = (1 << n for n in range(21, 15, -1))
KEYS = {"x": A, "c": B, "z": Z, "\r": START, "\n": START, "w": UP, "s": DOWN, "a": LEFT, "d": RIGHT,
        "r": L, "e": R, "i": CU, "k": CD, "j": CL, "l": CR}
STICK = {"\x1b[A": (0, 1), "\x1b[B": (0, -1), "\x1b[C": (1, 0), "\x1b[D": (-1, 0)}
FAR, HOLD = 80, 0.25


def pad(held):
    """The four bytes rtl/gowin/n64_sys.v takes after a "J". MiSTer's stick is down for plus."""
    word = x = y = 0
    for key in held:
        word |= KEYS.get(key, 0)
        x += STICK.get(key, (0, 0))[0]
        y -= STICK.get(key, (0, 0))[1]
    return struct.pack(">Hbb", word >> 16, x * FAR, y * FAR)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--log")
    parser.add_argument("--seconds", type=float, default=0)
    parser.add_argument("core")
    parser.add_argument("rom")
    args = parser.parse_args()
    rom = open(args.rom, "rb").read()
    assert rom[:4] == bytes.fromhex("80371240"), "not a .z64"
    rom += bytes(-len(rom) % 8)
    name = "/sd/cores/" + os.path.basename(args.core)
    log = open(args.log, "wb") if args.log else None
    terminal = sys.stdin.isatty()
    with one_wire.open_port(timeout=0.02) as ser:
        def wait(text, seconds):
            said, end = b"", time.monotonic() + seconds
            while text not in said:
                if time.monotonic() > end:
                    sys.exit(f"the board did not say {text.decode()}: {said[-200:]!r}")
                part = ser.read(65536)
                said += part
                if log:
                    log.write(part)
        sh = run_test.prompt(ser)
        print("sending the core", flush=True)
        over_ssh.send(sh, run_test.BOARD, open(args.core, "rb").read(), name)
        ser.write(f"core {name}\r".encode())
        wait(b"N64 ready", 40)
        print("sending the cartridge", flush=True)
        ser.write_timeout = 180
        ser.write(b"N64R" + struct.pack("<II", len(rom), sum(rom) & 0xffffffff) + rom)
        wait(b"N64 rom ok", 15)
        print("it runs. Q ends it", flush=True)
        begun, ask, held, was = time.monotonic(), time.monotonic() + 5, {}, None
        old = termios.tcgetattr(sys.stdin) if terminal else None
        try:
            if terminal:
                tty.setcbreak(sys.stdin)
            while not args.seconds or time.monotonic() < begun + args.seconds:
                if terminal and select.select([sys.stdin], [], [], 0)[0]:
                    typed = os.read(sys.stdin.fileno(), 64).decode(errors="ignore")
                    while typed:
                        key = typed[:3] if typed[:3] in STICK else typed[0].lower()
                        typed = typed[len(key):]
                        if key == "q":
                            raise EOFError
                        if key in KEYS or key in STICK:
                            held[key] = time.monotonic() + HOLD
                held = {k: t for k, t in held.items() if t > time.monotonic()}
                if pad(held) != was:
                    was = pad(held)
                    ser.write(b"J" + was)
                if log and time.monotonic() > ask:
                    ser.write(b"?")
                    ask = time.monotonic() + 5
                part = ser.read(65536)
                if log:
                    log.write(part)
        except EOFError:
            pass
        finally:
            if terminal:
                termios.tcsetattr(sys.stdin, termios.TCSADRAIN, old)
            if log:
                log.close()
    subprocess.run([sys.executable, os.path.join(run_test.TANG, "tools/bl616.py"), "reload"], check=False)
    time.sleep(12)
    with one_wire.open_port(timeout=0.02) as ser:
        run_test.prompt(ser).run(f"rm {name}")


if __name__ == "__main__":
    main()

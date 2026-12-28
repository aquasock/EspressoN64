#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Run a test core on the board and keep what it says.

    tools/run_test.py [--seconds N] <file.core> <text file>

The board must be on the PC's USB with EspressoOS at its prompt and be in the
PC's network: it fetches the file itself, to /sd/cores, and `core` loads it. The
core in the FPGA's flash is not touched, and comes back in the end by itself
(`reload` over USB), and the file is deleted.
"""
import argparse
import os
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
    parser.add_argument("core")
    parser.add_argument("text")
    args = parser.parse_args()
    name = "/sd/cores/" + os.path.basename(args.core)
    with open(args.core, "rb") as source:
        data = source.read()
    with one_wire.open_port(timeout=0.02) as ser:
        sh = prompt(ser)
        over_ssh.send(sh, BOARD, data, name)
        ser.write(f"core {name}\r".encode())
        said, end = b"", time.monotonic() + 40
        while time.monotonic() < end:
            part = ser.read(65536)
            if part and b"N64" not in said and b"N64" in said + part:
                end = time.monotonic() + args.seconds
            said += part
    with open(args.text, "wb") as out:
        out.write(said)
    print(f"\n{len(said)} bytes kept")
    subprocess.run([sys.executable, os.path.join(TANG, "tools/bl616.py"), "reload"], check=False)
    time.sleep(12)
    with one_wire.open_port(timeout=0.02) as ser:
        prompt(ser).run(f"rm {name}")


if __name__ == "__main__":
    main()

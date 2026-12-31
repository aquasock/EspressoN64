#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# boot/build.sh OUT.hex: assemble pif.s, one 32-bit word a line; NAME.z64 [FILE.s]: NAME.s
# or that file. Needs MIPS
# binutils: Ubuntu's binutils-mips64-linux-gnuabi64, or MIPS=its unpacked root.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$here/..; MIPS=${MIPS:-$root/build/mips}
export LD_LIBRARY_PATH=$MIPS/usr/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
p=$MIPS/usr/bin/mips64-linux-gnuabi64-; [[ -x ${p}as ]] || p=mips64-linux-gnuabi64-
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
if [[ $1 == *.z64 ]]; then                       # hello.s or another, a cartridge
    "${p}as" -EB -march=vr4300 -mabi=32 -o "$t/o" "${2:-$here/$(basename "$1" .z64).s}"; "${p}ld" -m elf32btsmip -Ttext=0xa4000000 -e 0xa4000040 -o "$t/elf" "$t/o"
    "${p}objcopy" -O binary -j .text "$t/elf" "$1"; exit
fi
"${p}as" -EB -march=vr4300 -mabi=32 -o "$t/o" "$here/pif.s"
"${p}ld" -m elf32btsmip -Ttext=0xbfc00000 -e _start -o "$t/elf" "$t/o"
"${p}objcopy" -O binary -j .text "$t/elf" "$t/bin"
python3 -c 'import sys; b=open(sys.argv[1],"rb").read(); b=b.rstrip(b"\0"); b+=bytes(-len(b)%4)
assert len(b) <= 0x7c0, len(b); print("\n".join(b[i:i+4].hex() for i in range(0,len(b),4)))' "$t/bin" > "$1"

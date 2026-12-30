#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# rom.sh OUT.hex: the AE350's boot ROM, a 32-bit word a line. CC= riscv-none-elf-gcc.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); X=${CC:-$here/../../../Tang-Build/toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/bin/riscv-none-elf-gcc}; t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
"$X" -march=rv32imac_zicsr_zifencei -mabi=ilp32 -nostdlib -Wl,-Ttext=0x80000000 -o "$t/b" "$here/boot.S"; "${X%gcc}objcopy" -O binary -j .text "$t/b" "$t/bin"
python3 -c 'import sys; b=open(sys.argv[1],"rb").read(); b+=bytes(2048-len(b)); print("\n".join(b[i:i+4][::-1].hex() for i in range(0,2048,4)))' "$t/bin" >"$1"

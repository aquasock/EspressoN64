#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# test.sh OUT.z64: boot/ae350_test.s with test.c behind it. CC= riscv-none-elf-gcc.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
X=${CC:-$root/../Tang-Build/toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/bin/riscv-none-elf-gcc}
"$X" -march=rv32im_zicsr_zifencei -mabi=ilp32 -mcmodel=medany -O2 -ffreestanding -fno-builtin -Wall -Wno-main ${DEFS:-} -nostdlib -T "$here/test.ld" -o "$t/elf" "$here/test.S" "$here/test.c"
"${X%gcc}objcopy" -O binary -j .all "$t/elf" "$t/bin"; bash "$root/boot/build.sh" "$t/ae350_test.z64"; python3 "$here/pack.py" "$t/ae350_test.z64" "$t/bin" "$1"

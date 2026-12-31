#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# mem.sh OUT.z64: boot/ae350_speed.s, waiting 80 seconds and not 15, with mem.c behind it; with CART= that cartridge instead (wake.py), for
# DEFS=-DBESIDE=440. CC= riscv-none-elf-gcc.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
X=${CC:-$root/../Tang-Build/toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/bin/riscv-none-elf-gcc}
"$X" -march=rv32im_zicsr_zifencei -mabi=ilp32 -mcmodel=medany -O2 -std=gnu11 -Wall ${DEFS:-} -nostartfiles -Wl,--no-warn-rwx-segments -T "$here/test.ld" -o "$t/elf" "$here"/{rsp.S,mem.c}
"${X%gcc}objcopy" -O binary -j .all "$t/elf" "$t/bin"
[ -z "${CART:-}" ] || { python3 "$here/wake.py" "$CART" "$t/w.z64"; python3 "$here/pack.py" "$t/w.z64" "$t/bin" "$1"; exit; }
sed 's/li    \$26, 703125000 .*/li    $26, 0xdf847580/' "$root/boot/ae350_speed.s" >"$t/ae350_speed.s"; ! cmp -s "$t/ae350_speed.s" "$root/boot/ae350_speed.s"
bash "$root/boot/build.sh" "$t/m.z64" "$t/ae350_speed.s"; python3 "$here/pack.py" "$t/m.z64" "$t/bin" "$1"

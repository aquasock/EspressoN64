#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# rsp.sh GAME.z64 OUT.z64: a cartridge with the RSP's program (rsp.c) behind it, started by boot/start.s if its CIC is not a 6102. CC= riscv-none-elf-gcc, HLE= mupen64plus-rsp-hle's src.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; g=$root/study/rsp
X=${CC:-$root/../Tang-Build/toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/bin/riscv-none-elf-gcc}; S=${HLE:-$root/build/prof/mupen64plus-rsp-hle/src}
python3 "$g/port.py" "$S" "$t/p"; F="-march=rv32imf_zicsr_zifencei -mabi=ilp32 -mcmodel=medany -O2 -std=gnu11 -DNDEBUG -DFABRIC -DBIG=2 -ffp-contract=off ${DEFS:-} -ffunction-sections -fdata-sections -w -I$t/p -I$g"
for f in "$here"/rsp.{c,S} "$g"/{geo,s2d}.c "$t"/p/*.c; do "$X" $F -c -o "$t/$(basename "$f").o" "$f" & p+=" $!"; done; for i in $p; do wait "$i"; done
"$X" -march=rv32imf_zicsr_zifencei -mabi=ilp32 -nostartfiles -Wl,--no-warn-rwx-segments,--gc-sections -T "$here/test.ld" -o "$t/elf" "$t"/*.o -lm
[ -z "${ELF:-}" ] || cp "$t/elf" "$ELF"
"${X%gcc}objcopy" -O binary -j .all "$t/elf" "$t/bin"; python3 "$root/tools/boot_rom.py" "$1" "$t/game"; python3 "$here/pack.py" "$t/game" "$t/bin" "$2"

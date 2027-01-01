#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# speed.sh OUT.z64 JOBS.pak [NAME...]: boot/ae350_speed.s with speed.c behind it and the geometry jobs of a pack of study/rsp/. CC= riscv-none-elf-gcc.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; o=$1 p=$2; shift 2
X=${CC:-$root/../Tang-Build/toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/bin/riscv-none-elf-gcc}; g=$root/study/rsp
gcc -O2 -w -ffp-contract=off -DFABRIC -DBIG=1 -o "$t/jobs" "$here/jobs.c" "$g/geo.c" "$g/s2d.c"; "$t/jobs" "$p" "$t/data" "$@"
F="-march=rv32imf_zicsr_zifencei -mabi=ilp32 -mcmodel=medany -O2 -std=gnu11 -ffp-contract=off -w"
"$X" $F -c -o "$t/s.o" "$here/speed.c"; "$X" $F -c -o "$t/c.o" "$here/speed.S"; "$X" $F -c -o "$t/s2d.o" "$g/s2d.c"
for k in p1 d2; do "$X" $F -DFABRIC -DBIG=${k:1} -c -o "$t/$k.o" "$g/geo.c"; "${X%gcc}nm" "$t/$k.o" | awk -v k="${k:0:1}" '$2 != "U" { print $3, k "_" $3 }' >"$t/n"; "${X%gcc}objcopy" --redefine-syms="$t/n" "$t/$k.o"; done
"$X" -march=rv32imf_zicsr_zifencei -mabi=ilp32 -nostartfiles -Wl,--no-warn-rwx-segments -T "$here/test.ld" -o "$t/elf" "$t"/{c,s,s2d,p1,d2}.o
"${X%gcc}objcopy" -O binary -j .all "$t/elf" "$t/bin"; bash "$root/boot/build.sh" "$t/ae350_speed.z64"; python3 "$here/pack.py" "$t/ae350_speed.z64" "$t/bin" "$o" "$t/data"

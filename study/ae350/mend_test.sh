#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# mend_test.sh: after sim.sh. boot/yield.s with rsp.c, and now and then a byte that comes wrong from the DDR3 as on the board (BADMEM of study/full/sim.cpp,
# FPG-019): in a line of the program, at its 2nd to 6th reading, and in its variables. Whatever is compared after it must be found, fetched again
# and be right, and the picture with it. A word that is used before it is compared cannot be helped: main_sp is one, and with it the program loses its
# stack and runs away; such a run is named and not counted. With PLANT=2 the program is changed in the memory itself: there it must still stop.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); cd "$root/build/ae350_sim"; X=${CC:-$root/../Tang-Build/toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/bin/riscv-none-elf-gcc}
bash "$root/boot/build.sh" "$PWD/mend0.z64" "$root/boot/yield.s"; DEFS="-DTELL=0 -DVARS_AFTER=0" ELF=$PWD/mend.elf bash "$here/rsp.sh" mend0.z64 mend.z64 >/dev/null; DEFS="-DPLANT=2 -DPLANT_AT=1" bash "$here/rsp.sh" mend0.z64 mend_p.z64 >/dev/null
at() { "${X%gcc}nm" mend.elf | awk -v n="$1" '$3 == n { print substr($1, length($1) - 7) }'; }
# lines whose byte 9 is not their byte 1: one of the sound code's, and of the variables that with main_sp, an address in the third word
code=$(python3 -c "d = open('mend.z64', 'rb').read(); p = d[d.index(b'RSP1A350') + 32:]; a = int('$(at alist_envmix_exp)', 16) - 0x5c000000 + 31 & ~31; print('%x' % (0x1c000000 + next(i for i in range(a, len(p), 32) if p[i + 1] != p[i + 9])))")
vars=$(printf %x $((0x$(at main_sp) - 8 - 0x40000000))); rm -f mend_*.txt
[ $((0x$vars & 31)) = 0 ] || { echo "FAIL  main_sp is not the third word of its line any more: take another variable"; exit 1; }
one() { BADMEM=${2:-ffffffffff},${3:-1} timeout 280 ./sim_iss "${4:-mend}.z64" --us 600000 --until good >"mend_$1.txt" 2>&1 || true; }
for n in 2 4 5 6; do one code$n "$code" $n & done; for n in 4 8 12 16 20; do one vars$n "$vars" $n & done; (one plant "" "" mend_p) & wait
bad=0
for f in mend_code?.txt mend_vars*.txt; do n=$(grep -ac ^mended "$f" || true); case $f in *code*) c=$((${c:-0} + n));; *) v=$((${v:-0} + n));; esac
    if grep -aq ^good "$f" && ! grep -aq ^stall "$f"; then echo "PASS  $f: the same picture, $n mended"
    elif [[ $f == *vars* ]] && grep -aq "runs away 00000000 at 00000000" "$f" && [ "$n" = 0 ]; then echo "NOTE  $f: used before it was compared, which this cannot help"
    else echo "FAIL  $f: $n mended"; grep -av ^cpu "$f" | tail -n 3 | cut -c1-120; bad=1; fi; done
[ "${c:-0}" -gt 0 ] && [ "${v:-0}" -gt 0 ] || { echo "FAIL  mended ${c:-0} in the program and ${v:-0} in the variables: each must be some"; bad=1; }
if grep -aq "^stall 0000000b" mend_plant.txt; then echo "PASS  a program changed in the memory still stops"; else echo "FAIL  a changed program goes on"; bad=1; fi
exit $bad

#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# build.sh: build/rsp/rsptime for EspressoOS and build/rsp/pack for the PC. HLE= mupen64plus-rsp-hle's src, TANG= EspressoTang with its
# userland/c built, CC= riscv-none-elf-gcc. The jobs are recorded from cartridges of your own; none are here.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); o=$root/build/rsp; mkdir -p "$o/o"
S=${HLE:-$root/build/prof/mupen64plus-rsp-hle/src}; T=${TANG:-$root/../EspressoTang}; X=${CC:-$root/../Tang-Build/toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/bin/riscv-none-elf-gcc}
H=$(echo "$S"/{alist,alist_audio,alist_naudio,alist_nead,audio,cicx105,hle,hvqm,jpeg,memory,mp3,musyx,re2}.c)
gcc -O2 -w -DFABRIC -I"$S" -I"$here" "$here"/{pack,geo,stubs}.c $H -o "$o/pack" & p=$!
F="-march=rv32imfc_zicsr_zifencei -mabi=ilp32 -mcmodel=medany -fPIE -O2 -std=gnu11 -DFABRIC -w -ffp-contract=off -ffunction-sections -fdata-sections -I$S -I$here -I$T/userland/c"
for f in "$here"/{time,geo,stubs}.c $H; do p+=" "; "$X" $F -c "$f" -o "$o/o/$(basename "$f" .c).o" & p+=$!; done; for i in $p; do wait "$i"; done
PATH=$HOME/.cargo/bin:$PATH; L=$(ls "$(cd "$T" && rustc --print sysroot)"/lib/rustlib/*/bin/rust-lld | head -1); lib() { "$X" -march=rv32imc_zicsr -mabi=ilp32 -print-file-name=$1; }
"$L" -flavor gnu -pie --no-dynamic-linker -z notext -T "$T/userland/c/c.ld" -s --gc-sections --orphan-handling=error -o "$o/rsptime" "$o"/o/*.o "$T"/build/c/{espresso,crt0}.o "$(lib libm.a)" "$(lib libc.a)" "$(lib libgcc.a)"
ls -la "$o/rsptime" "$o/pack"

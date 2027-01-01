#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# threads_test.sh [RDRAM...]: the stop screen's list of the game's threads (threads.h) on a made-up memory, on the PC, and that faults
# planted in it are found; or what it says of memories read out of an emulator.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
build() { mkdir -p "$t/$1"; cp "$here/threads_test.c" "$t/$1/"; sed "$2" "$here/threads.h" >"$t/$1/threads.h"; gcc -O2 -fsanitize=address,undefined -fno-sanitize-recover -w "$t/$1/threads_test.c" -o "$t/$1/t"; }
build 0 ""; "$t/0/t" "$@"; [ $# = 0 ] || exit 0
build turned "s/^#ifndef THR_WORD/#define THR_WORD __builtin_bswap32\n&/"; sed -i "s/threads(ram,/turned(ram,/; s/^int main/static int turned(uint32_t* m, uint32_t* p, uint32_t w) { for (uint32_t i = 0; i < THREADS_END \/ 4; i++) m[i] = __builtin_bswap32(m[i]); int n = (threads)(m, p, w); for (uint32_t i = 0; i < THREADS_END \/ 4; i++) m[i] = __builtin_bswap32(m[i]); return n; }\n&/" "$t/turned/threads_test.c"
gcc -O2 -w "$t/turned/threads_test.c" -o "$t/turned/t"; "$t/turned/t"     # as the AE350 reads it
n=0; for f in 's/== ~0u/!= ~0u/' 's/n > most/n < 99/' 's/ m--;/ ;/' 's/0x104/0x100/' 's/row < 14; i++/row < 99; i++/' 's/t\[3\])) \&\& pc/t[3])) || pc/'; do
    n=$((n + 1)); build $n "$f"; if cmp -s "$t/$n/threads.h" "$here/threads.h"; then echo "FAIL  fault $n is not one"; exit 1; fi
    if "$t/$n/t" >/dev/null 2>&1; then echo "FAIL  planted fault $n is not found"; exit 1; fi
done; echo "PASS  $n planted faults are found"

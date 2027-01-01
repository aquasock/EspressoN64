#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# aside_test.sh: what the sound code writes into a part of a cache line (aside.h) on the PC, and that faults planted in it are found.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
build() { mkdir -p "$t/$1"; cp "$here/aside_test.c" "$t/$1/"; sed "$2" "$here/aside.h" >"$t/$1/aside.h"; gcc -O2 -w -fsanitize=address,undefined -fno-sanitize-recover "$t/$1/aside_test.c" -o "$t/$1/t"; }
build 0 ""; "$t/0/t"
fault() { build "$1" "$2"; if cmp -s "$t/$1/aside.h" "$here/aside.h"; then echo "FAIL  fault $1 is not one"; return 1; fi; if timeout 60 "$t/$1/t" >/dev/null 2>&1; then echo "FAIL  planted fault $1 is not found"; return 1; fi; }
n=0; p=; for f in 's/k < 32 || kept/k < 32/' 's/if (k == 32) memcpy/memcpy/' 's/    ASIDE_FLUSH();/    ;/' 's/ : ASIDE_RAM\[a\]/ : 0/' 's/(m \& 0xffff) == 0xffff/m/' 's/memset(ram_kept, 0, sizeof ram_kept)/;/' 's/aside_tab\[i\].line != line/0/'; do n=$((n + 1)); fault $n "$f" & p+=" $!"; done
for i in $p; do wait "$i"; done; echo "PASS  $n planted faults are found"

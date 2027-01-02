#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# rare_test.sh [GEO.c]: Rare's own graphics program, on the PC, against what the games' own programs make of the same lists (rare_test.c).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
geo=$(realpath "${1:-$here/geo.c}")
gcc -O2 -w -DLIST -DGEO="\"$geo\"" -I"$here" "$here/rare_test.c" "$here/cmd_test.c" "$here/s2d.c" -o "$t/t" -lm; "$t/t"

#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# s2d_test.sh [S2D.c]: the 2D program's backgrounds and sprites, on the PC, against what a game's own program makes of them (s2d_test.c).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
gcc -O2 -w -DFABRIC -I"$here" "$here/s2d_test.c" "$here/geo.c" "${1:-$here/s2d.c}" -o "$t/t" -lm; "$t/t"

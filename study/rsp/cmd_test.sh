#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# cmd_test.sh [GEO.c]: commands that few games use, on the PC, against what the games' own programs make of them (cmd_test.c).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
gcc -O2 -w -I"$here" "$here/cmd_test.c" "${1:-$here/geo.c}" "$here/s2d.c" -o "$t/t" -lm; "$t/t"

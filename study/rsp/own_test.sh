#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# own_test.sh [GEO.c]: triangles that a game makes itself and sends past the graphics program, on the PC (own_test.c).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
gcc -O2 -w -I"$here" "$here/own_test.c" "${1:-$here/geo.c}" "$here/s2d.c" -o "$t/t" -lm; "$t/t"

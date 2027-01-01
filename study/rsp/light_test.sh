#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# light_test.sh [GEO.c]: lights, reflections and matrices written over, on the PC, against the games' own programs.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
gcc -O2 -w -I"$here" "$here/light_test.c" "${1:-$here/geo.c}" "$here/s2d.c" -o "$t/t" -lm; "$t/t"

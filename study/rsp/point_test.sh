#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# point_test.sh [GEO.c]: lights that stand somewhere, Acclaim's and Conker's Bad Fur Day's, on the PC, against the games' own programs.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
geo=$(realpath "${1:-$here/geo.c}")
gcc -O2 -w -DFABRIC -DGEO="\"$geo\"" -I"$here" "$here/point_test.c" "$here/s2d.c" -o "$t/t" -lm; "$t/t"

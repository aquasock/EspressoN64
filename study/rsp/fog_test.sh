#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# fog_test.sh [GEO.c]: the fog of ground that goes on behind the camera, on the PC.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
gcc -O2 -w -DFABRIC -I"$here" "$here/fog_test.c" "${1:-$here/geo.c}" "$here/s2d.c" -o "$t/t" -lm; "$t/t"

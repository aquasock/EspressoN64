#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# port_test.sh JOBS.pak...: port.py's sound code on the PC, and once more with parts of cache lines kept aside as on the AE350. HLE= mupen64plus-rsp-hle's src.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); S=${HLE:-$here/../../build/prof/mupen64plus-rsp-hle/src}; t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
python3 "$here/port.py" "$S" "$t/p"; [ $# -gt 0 ] || { echo "port_test.sh JOBS.pak..."; exit 2; }
for x in "" -DASIDE; do gcc -O2 -w $x -I"$t/p" -I"$here" -o "$t/run$x" "$here"/{port_test,stubs}.c "$t"/p/*.c; for p in "$@"; do "$t/run$x" "$p"; done; done

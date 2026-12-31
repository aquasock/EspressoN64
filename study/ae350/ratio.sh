#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# ratio.sh SEED_DIR OUT_DIR N[:M]...: a routed design packed again with the bus of the AE350, and with it the N64's CPU, at 1/N of the
# AE350's 750 MHz, and the DDR3's clock at M * 12.5 MHz. Its timing was judged for 11:25. For tests on the board only.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); export APICULA_FORK=${APICULA_FORK:-$root/build/apicula}; source "$root/tools/env.sh"; in=$(realpath "$1"); out=$(realpath -m "$2"); shift 2; mkdir -p "$out"
vcmi=${TINYVCMI:-$root/../TinyVCMI}; export PYTHONDONTWRITEBYTECODE=1; set +u; source "$vcmi/tools/openflow_env.sh"; set -u
one() {
    python3 - "$in/routed.json" "$out/$1.json" "$1" <<'P'
import re, sys
s = open(sys.argv[1]).read(); at = [m for m in re.finditer(r'"ODIV0_SEL": "(0*1011)"', s)]; assert len(at) == 1, len(at)
n, m = (sys.argv[3] + ":25").split(":")[:2]
s = s[:at[0].start(1)] + format(int(n), f"0{len(at[0][1])}b") + s[at[0].end(1):]
at = [x for x in re.finditer(r'"MDIV_SEL": "(0*11001)"', s)]; assert len(at) == 1, len(at)
open(sys.argv[2], "w").write(s[:at[0].start(1)] + format(int(m), f"0{len(at[0][1])}b") + s[at[0].end(1):])
P
    "$oss_suite/py3bin/python3" -m apycula.gowin_pack -d "$gowin_family" --ready_as_gpio --done_as_gpio --ddr3-context "$vcmi/fpga/ddr3/ddr3_balls.json" -o "$out/$1.fs" "$out/$1.json" >"$out/$1.log" 2>&1
    (cd "$vcmi/tools" && python3 ddr3_image_check.py "$out/$1.fs" --exact-lanes --vendor "$vcmi/build/ddr3_ctrl/vendor/impl/pnr/probe.fs") >>"$out/$1.log" 2>&1; rm "$out/$1.json"; echo "$1 packed"
}
for n in "$@"; do one "$n" & p+=" $!"; done; for i in $p; do wait "$i"; done

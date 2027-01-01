#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# save_test.sh [KIND...]: after sim.sh. What was saved goes in over the serial port, boot/save.s reads and changes it as games do, and it
# comes out again, for each of KIND: 1 and 2 EEPROM, 3 and 4 SRAM, 5 Flash, as n64_sys.v has them; 1 2 3 5 without. study/full/sim.cpp is the other side, with
# wrong sums, a byte left out and a block asked for twice. As on a MiSTer, a file of SRAM or Flash has the four bytes of each word in reverse. 4 and 5 take three minutes.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); d=$root/build/ae350_sim; cd "$d"; mkdir -p save
one() {
    (echo ".set KIND, $1"; cat "$root/boot/save.s") >"save/$1.s"; bash "$root/boot/build.sh" "$d/save/$1.z64" "$d/save/$1.s"
    python3 -c "import random; random.seed($1); open('save/$1.in','wb').write(random.randbytes({1:512,2:2048,3:32768,4:98304,5:131072}[$1]))"
    SAVE=$1,save/$1.in,save/$1.out timeout "${LIMIT:-3600}" ./sim_bus "save/$1.z64" --us 4000000 --until "save no" >"save/$1.txt" 2>"save/$1.err" || true
    python3 - "$1" <<'P'
import struct, sys
k = int(sys.argv[1])
def order(d): return d if k <= 2 else struct.pack(f"<{len(d) // 4}I", *struct.unpack(f">{len(d) // 4}I", d))
a = bytearray(order(open(f"save/{k}.in", "rb").read())); t = open(f"save/{k}.txt", errors="replace").read()
w = struct.pack(">32I", *[0xa1b2c3d4 + 0x101 * i for i in range(32)])
said = ["".join(l.split()) for l in t.splitlines()]; said = [l for l in said if len(l) == 8 and all(c in "0123456789abcdef" for c in l)]
n, at = (8, 8) if k <= 2 else (128, 128)
old = [a[:4].hex(), a[-4:].hex()]; a[at:at + n] = w[:n]; a[-n:] = w[:n]; new = [w[:4].hex(), w[n - 4:n].hex()]
bad = [x for x in (said != old + new and f"the game said {said}, not {old + new}", "N64 save ok" not in t and "not all went in", "N64 save end" not in t and "not all came out", "N64 save no" not in t and "asked again it has more", "wrong sum" in t and "a wrong sum", "not the same" in t and "a block is not the same when asked for again") if x]
try: out = order(open(f"save/{k}.out", "rb").read())
except OSError: out = b""
if not bad and out != a: bad = [f"what came out is not what the game saved: {sum(x != y for x, y in zip(out, a))} bytes of {len(out)}"]
print("FAIL " if bad else "PASS ", ["", "EEPROM, 512 bytes", "EEPROM, 2 KB", "SRAM, 32 KB", "SRAM, 96 KB", "Flash, 128 KB"][k], *bad); sys.exit(bool(bad))
P
}
p=; for k in ${@:-1 2 3 5}; do one "$k" & p+=" $!"; done; bad=0; for i in $p; do wait "$i" || bad=1; done; exit $bad

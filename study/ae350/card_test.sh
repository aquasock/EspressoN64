#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# card_test.sh: after sim.sh. The game comes from a simulated SD card (card.h) by way of n64_card.v, in four pieces, and must run to its
# end. When something is wrong with the card, the piece or the game's sum, the core has to say so and take the game over the serial port.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); cd "$root/build/ae350_sim"
python3 - ae350.z64 card <<'P'
import struct, sys
d = open(sys.argv[1], "rb").read(); d += bytes(-len(d) % 8); e = d.rstrip(b"\0"); e += bytes(-len(e) % 4096)
for n, x in ("whole", d), ("used", e): open(f"{sys.argv[2]}.{n}", "wb").write(b"N64R" + struct.pack("<II", len(x), sum(x) & 0xffffffff) + x)
print(len(d), "bytes, used", len(e))
P
one() { CARD=card.$([[ $1 ]] && echo used || echo whole)${1:+,$1} timeout 280 ./sim_bus ae350.z64 --us "${US:-1800000}" --until good >"card_${1:-good}.txt" 2>&1 || true; }
p=; for w in "" late crc dead old stall sum game cut; do one "$w" & p+=" $!"; done; wait $p; bad=0
for w in good late crc dead old stall sum game cut; do f=card_$w.txt
    how=$(grep -ao "card bad\|rom bad" "$f" | head -1 || true); want=$(case $w in good|late) ;; game|cut) echo "rom bad";; *) echo "card bad";; esac)
    if grep -aq "^CARD" "$f" || ! grep -aq good "$f" || [[ $how != "$want" ]]; then echo "FAIL  $w: ${how:-nothing was wrong}"; tail -n 4 "$f" | cut -c1-200; bad=1
    else echo "PASS  $w: ${how:-from the card alone}"; fi
done; exit $bad

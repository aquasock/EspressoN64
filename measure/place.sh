# SPDX-License-Identifier: GPL-3.0-or-later
# placement only: place.sh UNIT SEED
t=$1; s=$2; source ../../../TinyVCMI/tools/openflow_env.sh
export STA_OUT=u/$t.p$s.sta; timeout ${PT:-280} $nextpnr_himbaechel --placer-heap-beta 0.7 --json u/$t.json3 --device GW5AST-LV138PG484AC1/I0 --freq ${3:-62.5} --vopt cst=u/$t.cst --sdc u/$t.sdc --seed $s --timing-allow-fail --pre-route sta.py --report u/$t.p$s.json > u/$t.p$s.log 2>&1; echo "$t.$s rc $? $(grep 'Max freq' u/$t.p$s.log | tail -3 | sed "s/.*clock *'u\.\(\S*\)': \([0-9.]*\).*/\1=\2/" | tr '\n' ' ')"

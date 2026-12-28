# SPDX-License-Identifier: GPL-3.0-or-later
# lib.sh WORKDIR OVERRIDES...: analyse everything, a file in OVERRIDES in place of its namesake
w=$1; shift; rm -rf $w; mkdir $w; f="-a --std=08 -frelaxed --workdir=$w -P$w"
ghdl $f --work=altera_mf mf.vhd
pick(){ for x in "$@"; do r=src/rtl/$x; [ $x = Shiftreg.vhd ] && r=Shiftreg.vhd; [ $x = cpu.vhd ] && r=alt/cpu.vhd; for o in $OV; do [ $(basename $o) = $x ] && r=$o; done; echo $r; done; }
OV="$*"; M=$(grep -o '[A-Za-z0-9_]*\.vhd' src/rtl/mem.qip); N=$(grep -o '[A-Za-z0-9_]*\.vhd' src/rtl/N64.qip | grep -v "^dpram\|RamMLAB\|Shiftreg\|n64top")
ghdl $f --work=mem $(pick dpram.vhd RamMLAB.vhd $M Shiftreg.vhd) 2>&1 | grep error; ghdl $f $(pick dpram.vhd RamMLAB.vhd $N) 2>&1 | grep error; true

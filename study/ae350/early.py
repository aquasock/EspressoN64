#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""early.py ROUTED.json OUT.json N: a routed image whose DDR3 training sets each lane's read delay N taps lower, without routing again (FPG-034).

The training goes down tap by tap until a counter is 0 (S_C5 in rtl/ddr3/wr_core.v). Two LUTs look at its eight bits; here they are made
to wait for -N instead. No wire changes, so the image's timing stays as it was judged. Then gowin_pack as in fpga/n64/pnr.sh. With N = 0
the packed image must be the same as before. N must be under a quarter of the range the training finds, which is 74 to 83 taps."""
import json,sys,re
src,dst,n=sys.argv[1],sys.argv[2],int(sys.argv[3]); assert 0<=n<=16
d=json.load(open(src)); m=d['modules']['top']; C=m['cells']
Q={v['connections']['Q'][0]:c for c,v in C.items() if v['type'].startswith('DFF') and re.fullmatch(r'core\.seq\.cnt_DFF\w*?_Q(_\d)?',c)}
assert len(Q)==8
# the bits' order: the chain of ALUs that counts down, from the lowest up by its carry
alu={c:v for c,v in C.items() if v['type']=='ALU' and v['connections'].get('I0') and v['connections']['I0'][0] in Q and v['parameters'].get('RAW_ALU_LUT','')[-16:] in('1010000010101010','0101000001011010')}
by_cin={v['connections']['CIN'][0]:c for c,v in alu.items() if v['connections'].get('CIN')}
first=[c for c,v in alu.items() if v['parameters']['RAW_ALU_LUT'][-16:]=='1010000010101010']; assert len(first)==1,first
bit={}; c=first[0]
while c:
    bit[alu[c]['connections']['I0'][0]]=len(bit); o=alu[c]['connections'].get('COUT'); c=by_cin.get(o[0]) if o else None
assert len(bit)==8==len(alu),(bit,len(alu)); print({Q[b][-9:]:i for b,i in bit.items()})
want=-n&255; done=set(); k=0
for c,v in C.items():
    if v['type']!='LUT4': continue
    bits=[bit.get(v['connections'][p][0]) if v['connections'].get(p) else None for p in('I0','I1','I2','I3')]
    if None in bits: continue
    init=v['parameters']['INIT']; assert init[-16:]=='0'*15+'1',(c,init)
    i=sum((want>>b&1)<<j for j,b in enumerate(bits)); v['parameters']['INIT']=init[:-16]+format(1<<i,'016b'); done|=set(bits); k+=1
    print(bits,'INIT',v['parameters']['INIT'],v['attributes']['NEXTPNR_BEL'],'->',[x['type'] for x in C.values() if any(b==v['connections']['F'] and x['port_directions'][p]=='input' for p,b in x['connections'].items())])
assert k==2 and done==set(range(8))
json.dump(d,open(dst,'w'))

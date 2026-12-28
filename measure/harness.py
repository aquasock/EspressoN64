# SPDX-License-Identifier: GPL-3.0-or-later
import re,sys
t=sys.argv[1]; L=open(f'u/{t}.f.il').read()
tops=[m for m in re.finditer(r'^module \\(\S+)\n(.*?)^end$',L,re.S|re.M)]
m=[x for x in tops if 'altsyncram' not in x[1] and 'altdpram' not in x[1] and 'mult_add' not in x[1]][-1]
name=m[1]; ins=[];outs=[];clk=[]
for w in re.finditer(r'^  wire (?:width (\d+) )?(?:offset \d+ )?(?:upto )?(input|output) \d+ (?:signed )?\\(\S+)$',m[2],re.M):
    n=int(w[1] or 1)
    if w[2]=='input': (clk if re.fullmatch(r'clk(1x|2x|93|vid)',w[3]) and n==1 else ins).append((w[3],n))
    else: outs.append((w[3],n))
ni=sum(n for _,n in ins); no=sum(n for _,n in outs)
c0=clk[0][0]
o=f"module harness({', '.join('input '+c for c,_ in clk)}, input din, output reg dout);\n reg [{ni-1}:0] sr, ir; always @(posedge {c0}) begin sr<={{sr[{ni-2}:0],din}}; ir<=sr; end\n wire [{no-1}:0] ow; reg [{no-1}:0] o1; reg [{no//8}:0] o2; reg [{no//64+1}:0] o3; integer i;\n always @(posedge {c0}) begin o1<=ow; for(i=0;i<={no//8};i=i+1) o2[i]<=^(o1>>(8*i)&8'hff); for(i=0;i<={no//64+1};i=i+1) o3[i]<=^(o2>>(8*i)&8'hff); dout<=^o3; end\n \\{name} u("
ps=[f'.\\{c} ({c})' for c,_ in clk]; k=0
for a,n in ins: ps.append(f'.\\{a} (ir[{k}+:{n}])'); k+=n
k=0
for a,n in outs: ps.append(f'.\\{a} (ow[{k}+:{n}])'); k+=n
open(f'u/{t}.h.v','w').write(o+',\n '.join(ps)+');\nendmodule\n')
F={'clk1x':62.5,'clk93':93.75,'clk2x':125,'clkvid':54}
open(f'u/{t}.sdc','w').write(''.join(f'create_clock -name {c} -period {1000/F.get(c,62.5):.3f} [get_ports {{{c}}}]\n' for c,_ in clk))
print(t,name,ni,no,clk)

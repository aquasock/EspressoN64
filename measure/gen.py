# SPDX-License-Identifier: GPL-3.0-or-later
import re,glob
C={}
for f in glob.glob('src/rtl/*.vhd'):
    s=re.sub(r'--.*','',open(f,errors='replace').read())
    for m in re.finditer(r'\w+\s*:\s*(altsyncram|altdpram|altera_mult_add)\s+generic\s+map\s*\((.*?)\)\s*port\s+map\s*\((.*?)\)\s*;',s,re.S|re.I):
        g,p=C.setdefault(m[1].lower(),({},set()))
        for x in re.finditer(r'(\w+)\s*=>\s*([^,]+)',m[2]):
            v=x[2].strip(); g[x[1].lower()]='string' if v.startswith('"') or 'init' in x[1].lower() else 'natural'
        p|={x[1].lower() for x in re.finditer(r'(\w+)\s*=>',m[3])}
print({k:(len(v[0]),sorted(v[1])) for k,v in C.items()})
o="library ieee; use ieee.std_logic_1164.all;\npackage altera_mf_components is\n"
for k,(g,p) in C.items():
    o+=f"component {k}\n generic ("+";\n ".join(f'{n} : {t} := '+('" "' if t=='string' else '1') for n,t in sorted(g.items()))+");\n port ("
    def ty(n):
        d='out' if n in('q_a','q_b','q','result') else 'in'
        w={'altsyncram':{'address_a':'widthad_a','address_b':'widthad_b','data_a':'width_a','data_b':'width_b','q_a':'width_a','q_b':'width_b','byteena_a':'width_byteena_a','byteena_b':'width_byteena_b'},
           'altdpram':{'data':'width','q':'width','wraddress':'widthad','rdaddress':'widthad','byteena':'width_byteena'},
           'altera_mult_add':{'dataa':'width_a','datab':'width_b','result':'width_result'}}[k].get(n)
        t=f'std_logic_vector({w}-1 downto 0)' if w else 'std_logic'
        if d=='out': return f'{n} : out {t}'
        df="(others => '1')" if 'byteena' in n else "(others => '0')"
        return f'{n} : in {t} := '+(df if w else "'1'" if 'clocken' in n or n=='rden_b' else "'0'")
    ps=set(p)
    o+=";\n ".join(ty(n) for n in sorted(ps))+");\nend component;\n"
open('mf.vhd','w').write(o+"end package;\n")

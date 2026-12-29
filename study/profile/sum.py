# SPDX-License-Identifier: GPL-3.0-or-later
"""The CPU's share of a real one, from what pipe.c counted: sum.py DIR, a GAME1.csv each, a line a field of picture."""
import sys, numpy as np
R={}
for g in 'sm64 mk64 sf64 oot ge bk pd conker'.split():
    r=np.genfromtxt(f'{sys.argv[1]}/{g}1.csv',delimiter=',',names=True,invalid_raise=False)
    n=len(r)//60*60; d={k:r[k][:n].reshape(-1,60).sum(1) for k in r.dtype.names}; w=(d['tri']>3000)&(d['dl']>5)
    if w.sum()<3: w[:]=True
    q={k:v[w].sum() for k,v in d.items()}; i=q['ins']; R[g]={k:v/i for k,v in q.items()}
print('lost per instruction: load-use, shift-use, right taken, wrong conditional, wrong register jump | VR load-use')
for g,q in R.items():
    print(f"{g:7} {q['st']:.3f} {q['cop0']-q['st']-q['br']-q['mul']:.3f} {q['br']:.3f} {q['mul']-q['div']:.3f} {q['div']:.3f} | {q['i64']:.3f}  misses {q['imiss']+q['dmiss']:.4f}, past 256 KiB {q['i2']+q['d2']:.4f}")
def share(q,f,T,cpi,l2,extra):
    real=(1+q['ldst8']+q['i64'])/93.75+(q['imiss']+q['dmiss'])*T
    m=q['imiss']+q['dmiss']; b=q['i2']+q['d2']
    return 100*real/((cpi+extra*m)/f+((m-b)*12/f+b*(T+4/f) if l2 else m*T))
print('share of a real N64 CPU: MiSTer CPU at 46 with and without the second cache; new core at 75, the same')
for T in (.3,.5,.7):
    for g,q in R.items():
        o=1+q['ldst8']+q['i64']; c=1+q['ldst8']+q['cop0']
        print(T,'us',f"{g:7}",*(f"{share(q,f,T,x,l,e):.0f}%" for f,x,l,e in((46,o,0,0),(46,o,1,0),(75,c,0,8),(75,c,1,8))))

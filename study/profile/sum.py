import sys, numpy as np
R={}; d0=sys.argv[1]
for g in 'sm64 mk64 sf64 oot ge bk pd conker'.split():
    r=np.genfromtxt(f'{d0}/{g}1.csv',delimiter=',',names=True,invalid_raise=False)
    n=len(r)//60*60; d={k:r[k][:n].reshape(-1,60).sum(1) for k in r.dtype.names}; w=(d['tri']>3000)&(d['dl']>5)
    if w.sum()<3: w[:]=True
    q={k:v[w].sum() for k,v in d.items()}; R[g]={k:v/q['ins'] for k,v in q.items()}
CI,CD=(float(x) for x in (sys.argv[2:4] or (10,11)))
print('misses: real i+d; new load misses, past 256K i+d, past 128K; stores, of them to a new line')
for g,q in R.items(): print(f"{g:7} {q['imiss']:.4f}+{q['dmiss']:.4f}; {q['ld']:.4f}; {q['i2']:.4f}+{q['d2']:.4f}; {q['fp']:.4f}; {q['st']:.3f} {q['mul']:.3f}")
T3=(.47,.54,.67)      # us past the second cache: the DDR3 controller 336, 400, 536 ns, 70 to cross clocks and back, 5 ticks
print("share of a real CPU in the heavy scenes; memory idle, 20 % and 40-60 % taken by others; real misses .512 and .427 us, never waiting")
for f,k in((65,'256'),(70,'256'),(75,'256'),(65,'128'),(70,'128'),(75,'128'),(80,'128')):
    print(f"{f} MHz {k} KB  ",end='')
    for g,q in R.items():
        c=1+q['ldst8']; b=q['i2']+q['d2'] if k=='256' else q['fp']; f0=c+q['cop0']+CI*q['imiss']+CD*q['ld']
        real=(c+q['i64'])/93.75+q['imiss']*.512+q['dmiss']*.427
        print(f"{g} "+'/'.join(f"{100*real/(f0/f+b*T):.0f}" for T in T3),end='  ')
    print()

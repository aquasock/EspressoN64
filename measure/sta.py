"""As nextpnr's --pre-route hook: dump nets. Alone: sta.py dump.json CLOCK [N]: worst end points, by register, with a DSP's delay counted."""
import sys,os,json,re,collections
if 'ctx' in globals():
    nets=[]
    for kv in ctx.nets:
        n=kv.second; d=n.driver
        if d is None or d.cell is None: continue
        us=[]
        for u in n.users:
            if u.cell is None: continue
            try: dl=ctx.getDelayNS(ctx.getNetinfoRouteDelay(n,u))
            except Exception:
                try: dl=ctx.getDelayNS(ctx.predictArcDelay(n,u))
                except Exception: dl=None
            us.append([u.cell.name,u.port,u.cell.type,dl])
        nets.append([n.name,d.cell.name,d.port,d.cell.type,us])
    f=open(os.environ['STA_OUT'],'w'); json.dump(nets,f); f.close(); sys.stdout.flush(); os._exit(0)
else:
    sys.setrecursionlimit(100000)
    nets=json.load(open(sys.argv[1])); clk=sys.argv[2]; N=int(sys.argv[3]) if len(sys.argv)>3 else 25
    DSP=float(os.environ.get('DSP','4.5'))
    L={"I0":.686,"I1":.712,"I2":.578,"I3":.464}; M={"I0":.336,"I1":.336,"S0":.131}
    drv={}; typ={}; ins=collections.defaultdict(list); none=0
    for n,c,p,t,us in nets:
        typ[c]=t
        for uc,up,ut,d in us:
            typ[uc]=ut; ins[uc].append(up); drv[uc,up]=(n,c,p,d); none+=d is None
    print(len(nets),'nets',none,'without delay')
    seq=lambda t:t.startswith('DFF')
    ck=lambda c:next((drv[c,p][0] for p in('CLK','CLKA','CLK0','CLK[0]') if (c,p) in drv),None)
    memo={}
    def arr(c,p):
        k=(c,p)
        if k in memo: return memo[k]
        memo[k]=(-1,None); t=typ[c]
        if seq(t): r=(.29,None) if clk in (ck(c) or '') else (-1,None)
        elif re.match('SDP|DP|SP|pROM|BSRAM|RAM16',t) and not t.startswith('RAM16'): r=(2.82,None) if clk in (ck(c) or '') else (-1,None)
        else:
            if t.startswith('LUT'): a=[(i,L[i]) for i in ins[c] if i in L]
            elif t.startswith('MUX2'): a=[(i,M[i]) for i in ins[c] if i in M]
            elif t=='ALU': a=[(i,(.587 if p=='SUM' else .044) if i=='CIN' else L.get(i,.7)) for i in ins[c]]
            elif t.startswith('RAM16'): a=[(i,.7) for i in ins[c] if i.startswith('RAD')]
            elif t.startswith('MULT'): a=[(i,DSP if not i.startswith('CASI') else 1.0) for i in ins[c] if re.match(r'[ABCD]\d|[ABCD]\[|CASI\d|CASI\[',i)]
            else: a=[]
            r=(-1,None)
            for i,d in a:
                n,dc,dp,nd=drv[c,i]; x=arr(dc,dp)[0]
                if x>=0 and x+(nd or 0)+d>r[0]: r=(x+(nd or 0)+d,(c,i))
        memo[k]=r; return r
    ends=[]
    for c,t in list(typ.items()):
        s=seq(t); b=bool(re.match('SDP|DP|SP|pROM',t))
        if not(s or b or t.startswith('RAM16')) : continue
        if t.startswith('RAM16'): ps=[p for p in ins[c] if re.match('DI|WAD|WRE',p)]
        else: ps=[p for p in ins[c] if not p.startswith('CLK') and not (b and p.startswith('RESET'))]
        if clk not in (ck(c) or ''): continue
        for p in ps:
            n,dc,dp,nd=drv[c,p]; x=arr(dc,dp)[0]
            if x>=0: ends.append((x+(nd or 0)+.044,c,p))
    ends.sort(reverse=True); print('worst',round(ends[0][0],2),'ns; over 16 ns:',sum(e[0]>16 for e in ends),'over 10.67:',sum(e[0]>10.67 for e in ends),'of',len(ends))
    short=lambda c:re.sub(r'\[?\d+\]?','#',re.split(r'_(?:DFF|LUT|ALU|MUX|RAM|D_|Q_)',c)[0])[:80]
    g=collections.OrderedDict()
    for e in ends:
        c,p=e[1],e[2]; n,dc,dp,_=drv[c,p]; lv=0; kinds=collections.Counter(); wire=(_ or 0)
        while True:
            m=arr(dc,dp)[1]
            if not m: break
            kinds[typ[dc][:4]]+=1; q=drv[m]; wire+=q[3] or 0; dc,dp=q[1],q[2]
        k=(short(dc),short(c)); g.setdefault(k,[e[0],0,wire,dict(kinds)]); g[k][1]+=1
        if len(g)>400: break
    for k,v in list(g.items())[:N]: print(f'{v[0]:6.2f} x{v[1]:<4} wire {v[2]:5.1f} {k[0]} -> {k[1]} {v[3]}')

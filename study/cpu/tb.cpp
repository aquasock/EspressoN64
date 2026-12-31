// SPDX-License-Identifier: GPL-3.0-or-later
// random programs on cpu.v and on a plain interpreter of the same machine: every register write is compared, and the
// memories at the end. Programs start in the I/O space, take exceptions and interrupts, have their pages filled in by
// a handler, and call code that is cached, uncached and mapped. What depends on time (Count, Random, the pending
// interrupts, which entry TLBWR takes, when an interrupt comes) the interpreter takes from the CPU.
#include "Vcpu.h"
#include "Vcpu___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include <deque>
#include <map>
#include "fpu.h"
typedef unsigned long long u64; typedef unsigned u32; typedef long long s64; typedef __int128 s128; typedef unsigned __int128 u128;
static u64 seed=88172645463325252ull; static u32 rnd(){ u64&s=seed; s^=s<<13; s^=s>>7; s^=s<<17; return s>>16; }
static const u32 MS=1<<21, XS=1<<16; typedef std::vector<unsigned char> V; static V M,N,X,Y;      // the interpreter's RDRAM and I/O are M and X, the CPU's N and Y
static u64 rd(V&m,u32 a,int n){ u64 v=0; for(int i=0;i<n;i++) v=v<<8|m[(a+i)&(m.size()-1)]; return v; }
static void wr(V&m,u32 a,int n,u64 v){ for(int i=n-1;i>=0;i--){ m[(a+i)&(m.size()-1)]=v; v>>=8; } }
static u64 R[32], HI, LO, C[32], latch; static u32 pc, npc; static bool annul, ll, ds; static struct{ u64 hi; u32 mask; u32 lo[2]; bool g; } T[32];
static u64 F[32]; static u32 fcsr; static std::deque<u64> fw[32]; static long nf, nfs;      // floating point: what its unit should write, in order
static Vcpu* t; static u64 nx[32];
struct Exc{ int code; int ce; bool refill; bool ad; u32 va; };
static u32 xl(u32 va,bool w){
    if((va>>30)==2) return va&0x1fffffff;
    u64 hi=(s64)(int)va; for(int i=0;i<32;i++){ u64 m=~(u64)(T[i].mask|0x1fff)&0xc00000ffffffffffull; if((hi&m)!=(T[i].hi&m)||(!T[i].g&&(T[i].hi&255)!=(C[10]&255))) continue;
        u32 half=((T[i].mask|0x1fff)+1)>>1; u32 lo=T[i].lo[(va&half)!=0]; if(!(lo&2)) throw Exc{w?3:2,0,false,true,va}; if(w&&!(lo&4)) throw Exc{1,0,false,true,va};
        return ((lo>>6<<12)&~(half-1))|(va&(half-1)); }
    throw Exc{w?3:2,0,true,true,va};
}
static u64 ld(u64 a,int n,int al){ u32 v=a; if(a!=(u64)(s64)(int)v||(v&(al-1))) throw Exc{4,0,false,true,v}; u32 p=xl(v,false); return p>=0x800000?rd(X,p,n):rd(M,p,n); }
static u32 chk(u64 a,int al){ u32 v=a; if(a!=(u64)(s64)(int)v||(v&(al-1))) throw Exc{5,0,false,true,v}; return xl(v,true); }
static void st(u32 p,int n,u64 v){ if(p>=0x800000) wr(X,p,n,v); else wr(M,p,n,v); }
static void take(Exc e){
    if(e.ad){ C[8]=(s64)(int)e.va; C[10]=(C[8]&0xc00000ffffffe000ull)|(C[10]&255); }
    bool x=C[12]>>1&1; if(!x){ C[14]=(s64)(int)(ds?pc-4:pc); C[13]=(C[13]&0x7fffffff)|(ds?1u<<31:0); } C[13]=(C[13]&~0x3000007cull)|e.code<<2|e.ce<<28;
    C[12]|=2; pc=(C[12]>>22&1?0xbfc00200:0x80000000)+(e.refill&&!x?0:0x180); npc=pc+4; ds=false; annul=false; nx[e.code]++;
}
struct St{ u32 pc; int rd; u64 v; bool br; bool loose; };
static const u64 mask0[32]={0x8000003f,0,0x3fffffff,0x3fffffff,0xffffffffff800000,0x01ffe000,0x3f,0,0,0xffffffff,0xc00000ffffffe0ff,0xffffffff,0xff57ffff,0x300,~0ull,0,0x0f00800f,0xffffffff,0xfffffffb,0xf,0xfffffffe00000000,0,0,0,0,0,0xff,0,0x0fffffc0,0,~0ull,0};
static u32 cur_op; static bool tell;
static void fixds(){ if(annul){ annul=false; pc=npc; npc=pc+4; ds=false; } }
static bool step(St&s){                                                          // false: it took an exception
    fixds(); s=St{pc,0,0,false,false}; u32 n2=npc+4; bool nds=false; bool nan=false;
    try{
    if((pc&3)) throw Exc{4,0,false,true,pc};
    u32 p=xl(pc,false); u32 i=p>=0x800000?rd(X,p,4):rd(M,p,4); cur_op=i; u32 op=i>>26, fn=i&63; int rs=i>>21&31, rt=i>>16&31, r=i>>11&31, sa=i>>6&31; u64 a=R[rs], b=R[rt]; s64 im=(short)i; u64 zi=i&0xffff; u32 bt=pc+4+(im<<2);
    auto w=[&](int d,u64 v){ if(d){ R[d]=v; s.rd=d; s.v=v; } }; auto sx=[](u64 v){ return (u64)(s64)(int)v; };
    auto br=[&](bool t,bool lk){ s.br=true; nds=true; if(t) n2=bt; else if(lk) nan=true; };
    auto ov=[&](s128 v,bool d){ if(d?v!=(s64)v:v!=(int)v) throw Exc{12,0,false,false,0}; return (u64)(s64)v; };
    auto trap=[&](bool c){ if(c) throw Exc{13,0,false,false,0}; };
    u64 e=a+im; u32 o=e&3, q=e&7;
    if(op==0) switch(fn){
        case 0: w(r,sx((u32)b<<sa)); break; case 2: w(r,sx((u32)b>>sa)); break; case 3: w(r,sx((s64)b>>sa)); break;
        case 4: w(r,sx((u32)b<<(a&31))); break; case 6: w(r,sx((u32)b>>(a&31))); break; case 7: w(r,sx((s64)b>>(a&31))); break;
        case 8: n2=a; s.br=nds=true; break; case 9: w(r,sx(pc+8)); n2=a; s.br=nds=true; break;
        case 12: throw Exc{8,0,false,false,0}; case 13: throw Exc{9,0,false,false,0}; case 15: break;
        case 0x10: w(r,HI); break; case 0x11: HI=a; break; case 0x12: w(r,LO); break; case 0x13: LO=a; break;
        case 0x18: { s64 v=(s64)(int)a*(int)b; LO=sx(v); HI=sx(v>>32); break; } case 0x19: { u64 v=(u64)(u32)a*(u32)b; LO=sx(v); HI=sx(v>>32); break; }
        case 0x1a: { s64 x=(int)a,y=(int)b; if(!y){ LO=x<0?1:-1; HI=x; } else { LO=sx(x/y); HI=sx(x%y); } break; } case 0x1b: { u32 x=a,y=b; if(!y){ LO=-1; HI=sx(x); } else { LO=sx(x/y); HI=sx(x%y); } break; }
        case 0x1c: { s128 v=(s128)(s64)a*(s64)b; LO=v; HI=v>>64; break; } case 0x1d: { u128 v=(u128)a*b; LO=v; HI=v>>64; break; }
        case 0x1e: { s64 x=a,y=b; if(!y){ LO=x<0?1:-1; HI=x; } else if(y==-1){ LO=-(u64)x; HI=0; } else { LO=x/y; HI=x%y; } break; } case 0x1f: { if(!b){ LO=-1; HI=a; } else { LO=a/b; HI=a%b; } break; }
        case 0x20: w(r,ov((s128)(int)a+(int)b,false)); break; case 0x22: w(r,ov((s128)(int)a-(int)b,false)); break; case 0x2c: w(r,ov((s128)(s64)a+(s64)b,true)); break; case 0x2e: w(r,ov((s128)(s64)a-(s64)b,true)); break;
        case 0x21: w(r,sx(a+b)); break; case 0x23: w(r,sx(a-b)); break; case 0x24: w(r,a&b); break; case 0x25: w(r,a|b); break; case 0x26: w(r,a^b); break; case 0x27: w(r,~(a|b)); break;
        case 0x2a: w(r,(s64)a<(s64)b); break; case 0x2b: w(r,a<b); break; case 0x2d: w(r,a+b); break; case 0x2f: w(r,a-b); break;
        case 0x30: trap((s64)a>=(s64)b); break; case 0x31: trap(a>=b); break; case 0x32: trap((s64)a<(s64)b); break; case 0x33: trap(a<b); break; case 0x34: trap(a==b); break; case 0x36: trap(a!=b); break;
        case 0x14: w(r,b<<(a&63)); break; case 0x16: w(r,b>>(a&63)); break; case 0x17: w(r,(s64)b>>(a&63)); break;
        case 0x38: w(r,b<<sa); break; case 0x3a: w(r,b>>sa); break; case 0x3b: w(r,(s64)b>>sa); break; case 0x3c: w(r,b<<(32+sa)); break; case 0x3e: w(r,b>>(32+sa)); break; case 0x3f: w(r,(s64)b>>(32+sa)); break;
        default: throw Exc{10,0,false,false,0};
    } else switch(op){
        case 1: if((rt&0xc)==0){ bool t=(rt&1)?(s64)a>=0:(s64)a<0; if(rt&16) w(31,sx(pc+8)); br(t,rt&2); break; }
            switch(rt){ case 8: trap((s64)a>=im); break; case 9: trap(a>=(u64)im); break; case 10: trap((s64)a<im); break; case 11: trap(a<(u64)im); break; case 12: trap((s64)a==im); break; case 14: trap((s64)a!=im); break; default: throw Exc{10,0,false,false,0}; } break;
        case 2: case 3: if(op==3) w(31,sx(pc+8)); n2=((pc+4)&0xf0000000)|(i&0x3ffffff)<<2; s.br=nds=true; break;
        case 4: case 20: br(a==b,op&16); break; case 5: case 21: br(a!=b,op&16); break; case 6: case 22: br((s64)a<=0,op&16); break; case 7: case 23: br((s64)a>0,op&16); break;
        case 8: w(rt,ov((s128)(int)a+im,false)); break; case 9: w(rt,sx(a+im)); break; case 10: w(rt,(s64)a<im); break; case 11: w(rt,a<(u64)im); break; case 12: w(rt,a&zi); break; case 13: w(rt,a|zi); break; case 14: w(rt,a^zi); break; case 15: w(rt,sx(i<<16)); break;
        case 0x18: w(rt,ov((s128)(s64)a+im,true)); break; case 0x19: w(rt,a+im); break;
        case 0x20: w(rt,(s64)(signed char)ld(e,1,1)); break; case 0x24: w(rt,ld(e,1,1)); break; case 0x21: w(rt,(s64)(short)ld(e,2,2)); break; case 0x25: w(rt,ld(e,2,2)); break;
        case 0x23: w(rt,sx(ld(e,4,4))); break; case 0x27: w(rt,ld(e,4,4)); break; case 0x37: w(rt,ld(e,8,8)); break;
        case 0x30: { u64 v=sx(ld(e,4,4)); w(rt,v); ll=true; C[17]=xl(e,false)>>4; break; } case 0x34: { u64 v=ld(e,8,8); w(rt,v); ll=true; C[17]=xl(e,false)>>4; break; }
        case 0x22: { ld(e,1,1); u32 v=ld(e-o,4,1); w(rt,sx(v<<(8*o)|((u32)b&((1ull<<(8*o))-1)))); break; }
        case 0x26: { ld(e,1,1); u32 v=ld(e-o,4,1); if(o==3) w(rt,sx(v)); else { u32 k=~0u>>(8*(3-o)); w(rt,sx((v>>(8*(3-o))&k)|((u32)b&~k))); } break; }
        case 0x1a: { ld(e,1,1); u64 v=ld(e-q,8,1); w(rt,q?v<<(8*q)|(b&((1ull<<(8*q))-1)):v); break; }
        case 0x1b: { ld(e,1,1); u64 v=ld(e-q,8,1); u64 k=~0ull>>(8*(7-q)); w(rt,(v>>(8*(7-q))&k)|(b&~k)); break; }
        case 0x28: st(chk(e,1),1,b); break; case 0x29: st(chk(e,2),2,b); break; case 0x2b: st(chk(e,4),4,b); break; case 0x3f: st(chk(e,8),8,b); break;
        case 0x38: if(ll) st(chk(e,4),4,b); w(rt,ll); break; case 0x3c: if(ll) st(chk(e,8),8,b); w(rt,ll); break;
        case 0x2a: { u32 p=chk(e,1); st(p,4-o,(u32)b>>(8*o)); break; } case 0x2e: { u32 p=chk(e,1); st(p-o,o+1,b); break; }
        case 0x2c: { u32 p=chk(e,1); st(p,8-q,b>>(8*q)); break; } case 0x2d: { u32 p=chk(e,1); st(p-q,q+1,b); break; }
        case 0x2f: break;
        case 0x11: { if(!(C[12]>>29&1)) throw Exc{11,1,false,false,0}; bool fr=C[12]>>26&1; int fs=fr?r:r&30, odd=!fr&&(r&1); if(rs>8&&rs<16) throw Exc{10,0,false,false,0};
            switch(rs){ case 0: w(rt,sx(odd?F[fs]>>32:F[fs])); break; case 1: w(rt,F[fs]); break; case 2: w(rt,r==31?fcsr:r==0?0xa00:0); break;
            case 4: F[fs]=odd?(F[fs]&0xffffffffull)|b<<32:(F[fs]&~0xffffffffull)|(u32)b; break; case 5: F[fs]=b; break;
            case 6: if(r==31){ fcsr=b&0x0183ffff; if((fcsr>>12&0x20)||(fcsr>>12&31&fcsr>>7)) throw Exc{15,0,false,false,0}; } break; case 8: br((rt&1)==(fcsr>>23&1),rt&2); break;
            default: { if(rs<18&&fn==6&&rs>=16){ F[sa]=F[fs]; break; } int x=0; u64 v=0; if(rs<16) x=fpu::FE; else v=fpu::run(fn,rs,F[fs],F[rt],fcsr&3,x); int en=fcsr>>7&31; nf++; if(!(fcsr>>24&1)||(en&7)) nfs++;
                if((x&fpu::FU)&&(!(fcsr>>24&1)||(en&3))) x=fpu::FE; fcsr=(fcsr&~0x3f000)|x<<12; if(x&(en|32)) throw Exc{15,0,false,false,0}; fcsr|=x<<2;
                if(fn>=48) fcsr=(fcsr&~(1u<<23))|(u32)v<<23; else { F[sa]=v; fw[sa].push_back(v); } } } break; }
        case 0x12: if(!(C[12]>>30&1)) throw Exc{11,2,false,false,0}; throw Exc{10,0,false,false,0};
        case 0x31: case 0x35: case 0x39: case 0x3d: { if(!(C[12]>>29&1)) throw Exc{11,1,false,false,0}; bool fr=C[12]>>26&1; int ft=fr?rt:rt&30; bool odd=!fr&&(rt&1);
            if(op==0x35) F[ft]=ld(e,8,8); else if(op==0x3d) st(chk(e,8),8,F[ft]); else if(op==0x39) st(chk(e,4),4,odd?F[ft]>>32:F[ft]); else { u32 v=ld(e,4,4); F[ft]=odd?(F[ft]&0xffffffffull)|(u64)v<<32:(F[ft]&~0xffffffffull)|v; } break; }
        case 0x10:
            if(i>>25&1){ int x=C[0]&31; auto put=[&](int x){ u32 k=(u32)C[5]>>14&0x555; k=(k|k<<1)<<13; T[x].mask=k; T[x].hi=C[10]&~(u64)k; T[x].g=C[2]&C[3]&1; T[x].lo[0]=C[2]&0x3fffffe; T[x].lo[1]=C[3]&0x3fffffe; };
                if(fn==1){ C[10]=T[x].hi; C[5]=T[x].mask; C[2]=T[x].lo[0]|T[x].g; C[3]=T[x].lo[1]|T[x].g; }
                else if(fn==2) put(x); else if(fn==6) put(t->rootp->cpu__DOT__s__DOT__tx);
                else if(fn==8){ C[0]=0x80000000; for(int j=0;j<32;j++){ u64 m=~(u64)(T[j].mask|0x1fff)&0xc00000ffffffffffull; if((C[10]&m)==(T[j].hi&m)&&(T[j].g||(T[j].hi&255)==(C[10]&255))){ C[0]=j; break; } } }
                else if(fn==0x18){ if(C[12]&4){ n2=C[30]; C[12]&=~4; } else { n2=C[14]; C[12]&=~2; } ll=false; pc=n2; npc=pc+4; ds=false; return true; }
            } else if(rs==0||rs==1){ u64 v=r==4?(C[4]&~0x7fffffull)|(C[8]>>13&0x7ffff)<<4:r==20?(C[20]&~0x1ffffffffull)|(C[8]>>62)<<31|(C[8]>>13&0x7ffffff)<<4:r==7||(r>=21&&r<=25)||r==31?latch:C[r]; if(r==1||r==9||r==13) s.loose=true; w(rt,rs?v:sx(v)); }
            else if(rs==4||rs==5){ u64 v=rs==5?b:sx(b); latch=v; if(r==16) C[16]=(v&mask0[16])|0x70066460; else if(mask0[r]&&r!=13) C[r]=v&mask0[r]; else if(r==13) C[13]=(C[13]&~0x300ull)|(v&0x300); }
            break;
        default: throw Exc{10,0,false,false,0};
    }
    pc=npc; npc=n2; ds=nds; annul=nan; if(nan) ds=false; return true;
    } catch(Exc e){ if(tell) printf("   exception %d at %x, op %08x f %016llx %016llx fcsr %x\n",e.code,pc,cur_op,F[cur_op>>11&31],F[cur_op>>16&31],fcsr); take(e); return false; }
}
static std::vector<u32> P;
static void E(u32 x){ P.push_back(x); } static u32 I(int op,int s,int t,int im){ return (u32)op<<26|s<<21|t<<16|(im&0xffff); } static u32 S(int s,int t,int d,int sa,int fn){ return (u32)(s<<21|t<<16|d<<11|sa<<6|fn); }
static u32 MFC(int t,int d,bool x=false){ return 0x40000000|x<<21|t<<16|d<<11; } static u32 MTC(int t,int d,bool x=false){ return 0x40800000|x<<21|t<<16|d<<11; }
static void handlers(){
    const int k0=26,k1=27; P.clear();
    // refill: the frame is 0x100000 (0x140000 uncached, by bit 24) + va[17:12]; bit 25 read only, bit 26 pages of 16 KB, bit 27 not global
    E(MFC(k0,8)); E(S(0,k0,k1,6,2)); E(I(12,k1,k1,0xf80)); E(I(13,k1,k1,0x401f&0xffff)); E(S(0,k0,k0,24,2)); E(I(12,k0,k0,1)); E(S(0,k0,k0,3,0)); E(S(k1,k0,k1,0,0x23)); E(S(0,k0,k0,9,0)); E(S(k1,k0,k1,0,0x21));
    E(MFC(k0,8)); E(S(0,k0,k0,23,2)); E(I(12,k0,k0,4)); E(S(k1,k0,k1,0,0x26)); E(MFC(k0,8)); E(S(0,k0,k0,27,2)); E(I(12,k0,k0,1)); E(S(k1,k0,k1,0,0x26));
    E(MFC(k0,8)); E(S(0,k0,k0,5,0)); { int at=P.size(); E(0); E(0); E(MTC(0,5)); E(MTC(k1,2)); E(I(9,k1,k1,0x40)); E(MTC(k1,3)); E(0x42000006); E(0x42000018);
      P[at]=I(1,k0,0,P.size()-at-1); }                    // bit 26 is the sign now: bltz
    E(I(15,0,k0,1)); E(I(9,0,k0,0x6000)); E(MTC(k0,5)); E(I(9,0,k0,-385)); E(S(k1,k0,k1,0,0x24)); E(MTC(k1,2)); E(I(9,k1,k1,0x100)); E(MTC(k1,3)); E(0x42000006); E(0x42000018);
    P.resize(0x60,0);
    // all others: a trap has another exception in here, in a branch's slot; an interrupt goes back, the rest skips the instruction, and the branch before it
    E(MFC(k0,13)); E(S(0,k0,k1,2,2)); E(I(12,k1,k1,31)); E(I(14,k1,k0,13)); E(I(5,k0,0,3)); E(MFC(k0,13)); E(I(4,0,0,1)); E(12); { int at=P.size(); E(0); E(0); E(MFC(k1,14)); int b2=P.size(); E(0); E(I(9,k1,k1,4)); E(I(9,k1,k1,4)); P[b2]=I(1,k0,1,P.size()-b2-1); E(MTC(k1,14)); E(MFC(k0,8,true)); E(MFC(k0,4,true)); E(MFC(k0,20,true)); E(MFC(k0,10,true)); E(0x42000018);
      P[at]=I(4,k1,0,P.size()-at-1); } E(MFC(k1,9)); E(MTC(k1,11)); E(0x42000018); P.resize(0x100,0);
}
int main(int c,char**v){
    int runs=c>1?atoi(v[1]):20, len=(getenv("LEN")?atoi(getenv("LEN")):3000)+0x100, LAT=30; long dbg=getenv("DBG")?atol(getenv("DBG")):0, N0=0,cy=0,mis=0; if(c>2) seed^=strtoull(v[2],0,10)*0x9e3779b97f4a7c15ull; for(int k=0;k<9;k++) rnd();
    const char* only=getenv("KINDS"); int kinds=only?strtol(only,0,0):0xffff;         // 1 mul/div 2 overflow and traps 4 unaligned 8 LL/SC, CACHE 16 system registers 32 mapped 64 uncached 128 I/O 256 interrupts 512 odd addresses 1024 floating point
    if(fpu::self([]{ return (u64)rnd()<<32|rnd(); },300000)<0) return 1;
    // numbers worth reckoning with: near one, of few bits, the edges, small integers
    auto num=[&](bool D)->u64{ int z=rnd()%64; u64 m=(u64)rnd()<<32|rnd(); if(rnd()%3==0) m&=(u64)rnd()<<32|rnd(); if(rnd()%5==0) m=~0ull<<(rnd()%52); if(rnd()%5==0) m=~0ull>>(12+rnd()%50); if(rnd()%6==0) m=1ull<<(rnd()%52);
        int b=D?1023:127, e=z<40?b-8+rnd()%16:z<56?b-60+rnd()%120:z<58?1+rnd()%30:z<60?2*b-rnd()%30:z==60?(rnd()%4?b:0):z==61?(rnd()%4?b:2*b+1):b+rnd()%56; if(z==62){ m=0; if(rnd()&1) e=0; else if(rnd()&1) e=2*b+1; } u64 s=rnd()&1;
        return D?s<<63|(u64)e<<52|(m&0xfffffffffffffull):s<<31|(u64)e<<23|(m>>(rnd()&1?29:0)&0x7fffff); };
    for(int run=0;run<runs;run++){
        M.assign(MS,0); for(auto&x:M) x=rnd(); X.assign(XS,0); for(auto&x:X) x=rnd(); bool fpx=(kinds&1024)&&rnd()%8, f32=rnd()%3; int fpc=fpx?rnd()%60:0; if(fpx) for(u32 a=0;a<MS;a+=8) if(rnd()%10<8){ int z=rnd()%8; u64 v=z<3?num(true):z<7?num(false)<<32|num(false):rnd()&1?(u64)(s64)(int)rnd()>>rnd()%32:(s64)((u64)rnd()<<32|rnd())>>(rnd()%60); wr(M,a,8,v); if(a<XS) wr(X,a,8,v); } handlers(); int sub=len+8, base=P.size();
        E(I(15,0,9,fpx?(f32?0x7400:0x7000):0x5400)); if(fpx){ E(I(15,0,30,0x100)); E(I(13,30,30,(rnd()%4?0x800:0)|(rnd()%3?0:rnd()&3))); } E(I(13,9,9,kinds&256?0xff01:0)); E(MTC(9,12)); for(int k=9;k<26;k++) E(I(15,0,k,rnd()));
        int kd[8]; for(int k=1;k<8;k++){ int z=rnd()%8; if(z==1||z==2) z=kinds&32?z:0; if(z==3) z=kinds&64?3:0; if(z==4) z=kinds&128?4:0; if(z>4) z=0; kd[k]=z;
            u32 a=z==0?0x80080000+k*0x2000:z==3?0xa0180000+k*0x1000:z==4?0xa4000000+(rnd()&0x1000):(rnd()&0x1f000)|(z==2?1<<24:0)|(rnd()%6==0?1<<25:0)|(rnd()&1)<<26|(rnd()&1)<<27|(rnd()%4==0?0xc0000000u:0);
            E(I(15,0,k,a>>16)); E(I(13,k,k,(a&0xf000)|(rnd()&0xff8))); }
        for(int k=9;k<26;k++) if(k!=8) E(I(0x37,1+k%7,k,(rnd()&0x3f8)));
        if(fpx){ E(0x44de0000|31<<11); for(int k=0;k<32;k++) E(I(0x35,1+k%7,k,(rnd()&0x3f8))); }
        E(I(9,0,8,14));  int top=P.size(); (void)base;
        auto reg=[&]{ return rnd()%5==0?(int)(rnd()%8==0?0:9+rnd()%17):9+rnd()%5; }; auto ptr=[&]{ return 1+(int)(rnd()%7); };
        auto offs=[&](int al){ int o=(rnd()%(rnd()%4?64:2048)); return (kinds&512)&&rnd()%60==0?o:o&-al; };
        auto fr_=[&]{ return (int)(rnd()%8==0?rnd()&31:rnd()%4==0?rnd()%16*2:rnd()%5*2); };
        auto fop=[&]()->u32{ int z=rnd()%64, D=rnd()%3==0; auto A=[&](int fm,int fn){ return 0x44000000u|fm<<21|fr_()<<16|fr_()<<11|fr_()<<6|fn; }; auto Q=[&](int rs,int t,int s){ return 0x44000000u|rs<<21|t<<16|s<<11; };
            if(z<8) return I(0x31,ptr(),fr_(),offs(4)); if(z<12) return I(0x35,ptr(),fr_(),offs(8)); if(z<15) return I(0x39,ptr(),fr_(),offs(4)); if(z<17) return I(0x3d,ptr(),fr_(),offs(8));
            if(z<23) return A(16+D,rnd()&1); if(z<28) return A(16+D,2); if(z<30) return A(16+D,3+rnd()%2); if(z<32) return A(16+D,5+rnd()%3); if(z<35) return A(16+D,8+rnd()%8); if(z<37) return A(16+D,36+rnd()%2); if(z<40) return A(16+D,33-D); if(z<43) return A(20+rnd()%2,32+rnd()%2);
            if(z<47) return A(16+D,48+rnd()%16); if(z<50) return Q(4,reg(),fr_()); if(z<51) return Q(5,reg(),fr_()); if(z<54) return Q(0,reg(),fr_()); if(z<55) return Q(1,reg(),fr_()); if(z<57) return Q(2,reg(),rnd()%8?31:0); if(z<59) return Q(6,30,31);
            if(z<60) return rnd()%12?Q(6,0,31):Q(6,reg(),31); if(z<61) return rnd()%6?A(16+D,6):rnd()&1?A(rnd()%4+16+(rnd()&1)*2,rnd()&63):Q(rnd()&1?3:7,reg(),fr_()); return A(16+D,rnd()%3); };
        auto alu0=[&]()->u32{ if(fpx&&(int)(rnd()%100)<fpc) return fop(); static const int f[]={0,2,3,4,6,7,0x21,0x23,0x24,0x25,0x26,0x27,0x2a,0x2b,0x2d,0x2f,0x14,0x16,0x17,0x38,0x3a,0x3b,0x3c,0x3e,0x3f}; static const int o[]={9,10,11,12,13,14,15,0x19};
            if(rnd()%6==0){ int z=rnd()%12;
                if(z<3&&(kinds&1)){ static const int m[]={0x10,0x12,0x10,0x12,0x11,0x13,0x18,0x19,0x1a,0x1b,0x1c,0x1d,0x1e,0x1f,0x18,0x1c}; int fn=m[rnd()%16]; return fn==0x10||fn==0x12?S(0,0,reg(),0,fn):S(reg(),reg(),0,0,fn); }
                if(z<4&&(kinds&2)){ static const int m[]={0x20,0x22,0x2c,0x2e,0x20,0x22,0x2c,0x2e,0x30,0x31,0x32,0x33,0x34,0x36,12,13,1,0x28}; int fn=m[rnd()%18]; if(rnd()%4==0) return I(rnd()&1?8:0x18,reg(),reg(),rnd()); if(rnd()%6==0){ static const int q[]={8,9,10,11,12,14}; return I(1,reg(),q[rnd()%6],rnd()); } if(rnd()%20==0) return I(fpx?0x12:0x11+rnd()%2,8,reg(),rnd()); return S(reg(),reg(),reg(),0,fn); }
                if(z<7&&(kinds&4)){ static const int m[]={0x22,0x26,0x1a,0x1b,0x2a,0x2e,0x2c,0x2d}; return I(m[rnd()%8],ptr(),reg(),rnd()%64); }
                if(z<9&&(kinds&8)){ int k=rnd()%6; if(k<2) return I(k?0x34:0x30,ptr(),reg(),offs(8)); if(k<4) return I(k&1?0x3c:0x38,ptr(),reg(),offs(8)); static const int m[]={0,4,1,5,8,9,0xd,0x10,0x11,0x14,0x15,0x18,0x19}; return I(0x2f,ptr(),m[rnd()%13],offs(1)); }
                if(z<11&&(kinds&16)){ static const int m[]={0,2,3,4,5,6,7,8,14,16,17,18,19,20,26,28,30,15,21,10,1,9,11,12,13}; int k=rnd()%9; if(k<5) return MFC(reg(),m[rnd()%25],rnd()&1); if(k<8){ int d=m[rnd()%17]; if(d==5||d==6||d==16) d=2; return rnd()%5?MTC(reg(),d,rnd()&1):MTC(rnd()%3?0:8,10); } return rnd()&1?0x42000008:0x42000001; }
            }
            int k=rnd()%10; if(k<5){ int fn=f[rnd()%25]; int sh=(fn<4||(fn>=0x38))?rnd()&31:0; return S(sh||fn<4||fn>=0x38?0:reg(),reg(),reg(),sh,fn); } if(k<7) return I(o[rnd()%8],reg(),reg(),rnd());
            static const int l[]={0x20,0x24,0x21,0x25,0x23,0x27,0x37}, sz[]={1,1,2,2,4,4,8}; static const int st[]={0x28,0x29,0x2b,0x3f}, zz[]={1,2,4,8};
            if(k<9){ int j=rnd()%7; return I(l[j],ptr(),reg(),offs(sz[j])); } int j=rnd()%4; return I(st[j],ptr(),reg(),offs(zz[j])); };
        // what changes the address space must not stand where the next instruction may be a page's: that is fetched by then, as in the real one
        auto alu=[&]{ return alu0(); }; auto alus=[&]{ u32 x; do x=alu0(); while(x==0x42000001||(x>>21==0x204&&(x>>11&31)==10)); return x; };
        while((int)P.size()<len){
            if(rnd()%7==0){ int k=rnd()%11, sk=1+rnd()%9; static const int b[]={4,5,6,7,20,21,22,23};
                if(fpx&&rnd()%3==0) E(0x45000000|(rnd()&3)<<16|sk); else if(k<6){ int o=b[rnd()%8]; E(I(o,reg(),(o&3)>1?0:reg(),sk)); }
                else if(k<7){ static const int q[]={0,1,2,3}; E(I(1,reg(),q[rnd()%4],sk)); }
                else if(k<8) E(3u<<26|(sub+(rnd()%4)*16));
                else if(k<9) E(2u<<26|(P.size()+1+sk));
                else if(k<10){ E(I(15,0,28,0x8000)); E(I(13,28,28,((int)P.size()+3+sk)*4)); E(S(28,0,rnd()&1?0:29,0,8+(rnd()&1))); if((P.back()&63)==8) P.back()&=~0xf800; }
                else { int z=rnd()%3; u32 a=z==0&&(kinds&64)?0xa0170000:z==1&&(kinds&32)?0x04030000|(rnd()&1)<<27:z==2&&(kinds&128)?0xa4006000:0x80170000; a+=z==1&&(kinds&32)&&rnd()%2?0x200+(rnd()&1)*0x100:(rnd()%4)*64; E(I(15,0,28,a>>16)); E(I(13,28,28,a)); E(S(28,0,31,0,9)); }   // the same four, uncached, mapped, or in the I/O
                E(alus()); for(int j=0;j<sk;j++) E(alu()); }
            else E(alu());
        }
        while((int)P.size()<len+2) E(0); P.resize(len+2); E(I(9,8,8,-1)); E(I(5,8,0,top-(int)P.size()-1)); E(0); E(2u<<26|P.size()); E(0);
        auto subs=[&](int at){ P.resize(at,0); for(int s=0;s<4;s++){ P.resize(at+s*16,0); for(int j=0;j<4+s*2;j++) E(alus()); E(S(31,0,0,0,8)); E(alus()); } P.resize(at+64,0); E(S(31,0,0,0,8)); E(0); E(S(31,0,0,0,8)); E(0); };
        subs(sub); for(size_t k=0;k<P.size();k++) wr(M,k*4,4,P[k]);
        P.clear(); subs(0); for(size_t k=0;k<P.size();k++){ wr(M,0x170000+k*4,4,P[k]); wr(M,0x130000+k*4,4,P[k]); wr(X,0x6000+k*4,4,P[k]); }       // (0x04030000 is mapped to 0x130000); no pointer reaches any of them
        // from there 32 MB on, where the same page is mapped again: a call and a jump whose targets differ from where they stand in the upper 8 bits
        P.assign(0xe0,0); P[0x80]=S(31,0,28,0,0x25); P[0x81]=3u<<26|0x06030280>>2; P[0x83]=S(28,0,0,0,8); P[0xa0]=S(31,0,0,0,8); P[0xa1]=I(9,9,9,1); P[0xc0]=2u<<26|0x06030340>>2; P[0xc1]=I(9,10,10,1); P[0xd0]=S(31,0,0,0,8); P[0xd1]=I(9,9,9,3);
        for(size_t k=0x80;k<P.size();k++) wr(M,0x130000+k*4,4,P[k]);
        P.clear(); E(I(15,0,9,0x5000)); E(MTC(9,12)); E(I(15,0,9,0x8000)); E(I(13,9,9,0x400)); E(S(9,0,0,0,8)); E(0); for(size_t k=0;k<P.size();k++) wr(X,k*4,4,P[k]);
        N=M; Y=X; memset(R,0,sizeof R); memset(C,0,sizeof C); memset(T,0,sizeof T); for(int j=0;j<32;j++) T[j].hi=1ull<<62; HI=LO=latch=0; C[12]=0x70400004; C[11]=0xffffffff; C[15]=0xb22; C[16]=0x7006e463; pc=0xbfc00000; npc=pc+4; annul=ll=ds=false; memset(F,0,sizeof F); fcsr=0; for(auto&q:fw) q.clear();
        t=new Vcpu; t->rst=1; t->clk=0; struct Q{ long first; unsigned char d[32]; }; std::deque<Q> q; std::deque<std::pair<long,u32>> qi; long cyc=0, slow=0; std::map<u32,long> due; std::deque<long> ios; St last{}; bool have=false; long cnt=0;
        auto tick=[&]{ t->clk=1; t->eval(); t->clk=0; t->eval(); cyc++; };
        for(int k=0;k<4;k++) tick(); t->rst=0; long idle=0; bool done=false; auto*r=t->rootp;
        while(cnt<100000){
            t->m_v=0; if(!q.empty()&&q.front().first<=cyc){ t->m_v=1; for(int k=0;k<32;k++){ auto*p=(unsigned char*)&t->m_d; p[31-k]=q.front().d[k]; } }
            if(rnd()%20000==0) slow=cyc+rnd()%4000; t->c_r=cyc>=slow&&rnd()%8!=0; t->iv_v=rnd()%64==0; t->iv_a=rnd()%(1<<16); t->cnt=rnd()%3!=0; if((kinds&256)&&rnd()%1500==0) t->ip=1<<rnd()%5;
            t->io_r=rnd()%4!=0; t->io_rv=0; if(!qi.empty()&&qi.front().first<=cyc){ t->io_rv=1; t->io_q=qi.front().second; }
            t->eval(); if(t->m_v&&t->m_r) q.pop_front(); if(t->io_rv) qi.pop_front();
            if(t->c_v&&t->c_r){ u32 a=t->c_a<<5; if(!t->c_we) { Q z; z.first=cyc+LAT+rnd()%8; for(int k=0;k<32;k++) z.d[k]=rd(N,a+k,1); q.push_back(z); } else { if(dbg&&cnt>=dbg) printf("   %ld: line %x written, %08x\n",cyc,a,t->c_m); auto*p=(unsigned char*)&t->c_d; for(int k=0;k<32;k++) if(t->c_m>>(31-k)&1){ N[(a+k)&(MS-1)]=p[31-k]; due.erase((a+k)>>3); } } }
            if(t->io_v&&t->io_r&&t->io_we&&!ios.empty()){     // what was stored before it is in the memory
                for(auto&d:due) if(d.second<ios.front()){ printf("run %d after %ld: an I/O store before the one to %x\n",run,cnt,d.first<<3); return 1; }
                if(!r->cpu__DOT__s__DOT__f2) ios.pop_front(); }
            if(t->io_v&&t->io_r){ u32 a=t->io_a<<2; if(t->io_we){ for(int k=0;k<4;k++) if(t->io_be>>(3-k)&1) Y[(a+k)&(XS-1)]=t->io_d>>(8*(3-k)); } else qi.push_back({cyc+3+rnd()%9,(u32)rd(Y,a,4)}); }
            tick(); idle++;
            auto fpw=[&]{ if(!r->cpu__DOT__u__DOT__f__DOT__u_we) return true; int d=r->cpu__DOT__u__DOT__f__DOT__u_rd; u64 v=r->cpu__DOT__u__DOT__f__DOT__u_d; if(fw[d].empty()||fw[d].front()!=v){ printf("run %d after %ld, clock %ld: f%d becomes %016llx, not %016llx (pc %x)\n",run,cnt,cyc,d,v,fw[d].empty()?0:fw[d].front(),pc); return false; } fw[d].pop_front(); return true; };
            if(!fpw()) return 1; if(r->cpu__DOT__s_we) due.insert({(r->cpu__DOT__s_addr&0x7fffff)>>3,cyc}); if(r->cpu__DOT__s_io) ios.push_back(cyc); if(dbg&&cnt>=dbg){ auto*q=r; printf("%ld: M2 %d %08x im%d x%d ld%d st%d ext%d ok%d c%d o%d again%d ma %08x r %016llx dc.. | rp %d%d%d%d m%d pc %08x va %08x hold%d%d s%d | f%d%d o%d ext_v%d | D %d %08x ihit%d ub%d | s_we%d io%d %x | C %d %08x r%d %016llx\n",cyc,q->cpu__DOT__u__DOT__vm2,q->cpu__DOT__u__DOT__pcm2,q->cpu__DOT__u__DOT__m2_im,q->cpu__DOT__u__DOT__m2_x,q->cpu__DOT__u__DOT__m2_ld,q->cpu__DOT__u__DOT__m2_st,q->cpu__DOT__u__DOT__m2_ext,q->cpu__DOT__u__DOT__m2_ok,q->cpu__DOT__u__DOT__m2_c,q->cpu__DOT__u__DOT__m2_o,q->cpu__DOT__u__DOT__again,q->cpu__DOT__u__DOT__m2_ma,(u64)q->cpu__DOT__u__DOT__m2_r,q->cpu__DOT__rp_r,q->cpu__DOT__rp_x,q->cpu__DOT__rp_w,q->cpu__DOT__rp_o,q->cpu__DOT__u__DOT__rp_miss,q->cpu__DOT__rp_pc,q->cpu__DOT__rp_va,q->cpu__DOT__u__DOT__hold,q->cpu__DOT__shold,q->cpu__DOT__s__DOT__s,q->cpu__DOT__f_v,q->cpu__DOT__f_i,q->cpu__DOT__o_v,q->cpu__DOT__u__DOT__ext_v,q->cpu__DOT__u__DOT__vd,q->cpu__DOT__u__DOT__pcd,q->cpu__DOT__u__DOT__ihit,q->cpu__DOT__u__DOT__d_ub,q->cpu__DOT__s_we,q->cpu__DOT__s_io,q->cpu__DOT__s_addr,t->t_v,t->t_pc,t->t_we?t->t_rd:0,(u64)t->t_d); }
            if(r->cpu__DOT__rp_r&&r->cpu__DOT__rp_x&&r->cpu__DOT__rp_xc==0){      // an interrupt: here, says the CPU
                fixds(); if(ds&&!r->cpu__DOT__rp_ds){ pc-=4; npc=pc+4; ds=false; }           // the branch was run again, and it came there
                u32 want=ds?pc-4:pc;
                if(r->cpu__DOT__rp_pc!=want||!(C[12]&1)||(C[12]&6)){ // the interpreter has an exception to take first
                    printf("run %d after %ld: an interrupt at %08x, not %08x, status %x\n",run,cnt,r->cpu__DOT__rp_pc,want,(u32)C[12]); return 1; }
                take(Exc{0,0,false,false,0}); t->ip=0; have=false; idle=0;
            }
            if(t->t_v){ idle=0;
                if(have&&last.br&&t->t_pc==last.pc){ if(t->t_we&&(t->t_rd!=last.rd||t->t_d!=last.v)){ printf("run %d: again differs at %x\n",run,t->t_pc); return 1; } mis++; continue; }
                St s; int g=0; tell=dbg&&cnt+1>=dbg; while(!step(s)) if(++g>3){ printf("run %d: exceptions without end at %x\n",run,pc); return 1; }
                if(dbg&&cnt>=dbg) printf("   %ld: %x op %08x fcsr %x f%d %016llx r%d %llx\n",cyc,s.pc,cur_op,fcsr,cur_op>>6&31,F[cur_op>>6&31],s.rd,s.v);
                cnt++; int rdd=t->t_we?t->t_rd:0; if(s.loose&&s.rd&&rdd==s.rd&&t->t_pc==s.pc){ if((cur_op>>11&31)==13&&((s.v^t->t_d)&~0xfc00ull)){ printf("run %d after %ld: Cause %llx, not %llx\n",run,cnt,(u64)t->t_d,s.v); return 1; } R[s.rd]=s.v=t->t_d; }
                bool bad=t->t_pc!=s.pc||rdd!=s.rd||(s.rd&&t->t_d!=s.v);
                if(bad){ printf("run %d after %ld, clock %ld: pc %08x/%08x r%d %016llx / r%d %016llx op %08x\n",run,cnt,cyc,t->t_pc,s.pc,rdd,(u64)t->t_d,s.rd,s.v,cur_op); return 1; }
                last=s; have=true; if((s.pc&0xfffff)==(u32)(len+5)*4){ done=true; break; }
            }
            if(idle>20000){ printf("run %d stuck after %ld, pc %x, sys %d\n",run,cnt,pc,r->cpu__DOT__s__DOT__s); return 1; }
        }
        for(int k=0;k<900;k++){ t->m_v=0; t->iv_v=0; t->c_r=1; t->io_rv=0; t->io_r=1; t->eval(); if(t->c_v&&t->c_we){ u32 a=t->c_a<<5; auto*p=(unsigned char*)&t->c_d; for(int k=0;k<32;k++) if(t->c_m>>(31-k)&1) N[(a+k)&(MS-1)]=p[31-k]; } if(t->io_v&&t->io_we){ u32 a=t->io_a<<2; for(int k=0;k<4;k++) if(t->io_be>>(3-k)&1) Y[(a+k)&(XS-1)]=t->io_d>>(8*(3-k)); } tick(); if(r->cpu__DOT__u__DOT__f__DOT__u_we&&!fw[r->cpu__DOT__u__DOT__f__DOT__u_rd].empty()&&fw[r->cpu__DOT__u__DOT__f__DOT__u_rd].front()==r->cpu__DOT__u__DOT__f__DOT__u_d) fw[r->cpu__DOT__u__DOT__f__DOT__u_rd].pop_front(); }
        if(done){ for(int k=0;k<32;k++){ auto*q=r; u64 a=(u64)q->cpu__DOT__u__DOT__f__DOT__ah[k]<<32|q->cpu__DOT__u__DOT__f__DOT__al[k], b=(u64)q->cpu__DOT__u__DOT__f__DOT__bh[k]<<32|q->cpu__DOT__u__DOT__f__DOT__bl[k]; if(a!=F[k]||b!=F[k]||!fw[k].empty()){ printf("run %d at the end: f%d is %016llx %016llx, not %016llx\n",run,k,a,b,F[k]); return 1; } }
            if(r->cpu__DOT__u__DOT__f_csr!=fcsr){ printf("run %d at the end: FCSR %x, not %x\n",run,r->cpu__DOT__u__DOT__f_csr,fcsr); return 1; } }
        if(!done) printf("run %d cut short\n",run); else if(M!=N||X!=Y){ V&a=M!=N?M:X,&b=M!=N?N:Y; int z=0; for(size_t k=0;k<a.size()&&z<12;k++) if(a[k]!=b[k]) printf("%zx: %02x, is %02x\n",k,a[k],b[k]),z++; printf("run %d: memory differs after %ld\n",run,cnt); return 1; }
        N0+=cnt; cy+=cyc; delete t;
    }
    printf("%d programs, %ld instructions, all the same; %.2f ticks each; %ld branches run twice; %ld floating point, %ld tried first; exceptions:",runs,N0,(double)cy/N0,mis,nf,nfs); for(int k=0;k<32;k++) if(nx[k]) printf(" %d:%llu",k,nx[k]); puts("");
}

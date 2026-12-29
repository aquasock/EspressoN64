// SPDX-License-Identifier: GPL-3.0-or-later
// the VR4300's floating point in whole numbers, for tb.cpp: what the exact result is, then how it is rounded.
// What the real one leaves to software (E in Cause): denormal operands, quiet NaNs, integers out of its range, and
// results too small unless FS is set. A NaN is a signalling one if its first bit is set.
#pragma once
#include <xmmintrin.h>
#include <emmintrin.h>
namespace fpu {
typedef unsigned long long u64; typedef unsigned u32; typedef long long s64; typedef unsigned __int128 u128;
enum { FI=1, FU=2, FO=4, FZ=8, FV=16, FE=32 };
struct N{ bool s; int e; u64 m; bool zero, inf, nan, snan, den; };                  // m * 2^e
static N un(u64 v,bool D){ N n; int e=D?v>>52&2047:v>>23&255; u64 m=D?v&0xfffffffffffffull:v&0x7fffff; int mx=D?2047:255; n.s=D?v>>63:v>>31&1; n.zero=!e&&!m; n.den=!e&&m; n.inf=e==mx&&!m; n.nan=e==mx&&m; n.snan=n.nan&&(D?m>>51:m>>22); n.m=m|(e?1ull<<(D?52:23):0); n.e=e-(D?1075:150); return n; }
static u64 pk(bool s,int e,u64 m,bool D){ return D?(u64)s<<63|(u64)e<<52|m:(u64)s<<31|(u64)e<<23|m; }
static int top(u128 m){ return (u64)(m>>64)?127-__builtin_clzll((u64)(m>>64)):63-__builtin_clzll((u64)m); }
static u64 rnd(bool s,u128 m,int e,bool st,bool D,int rm,int&x){                       // (m + a bit, if st) * 2^e
    int P=D?53:24, bias=D?1023:127, mx=D?2047:255, p=top(m), E=p+e+bias; bool g,r; u64 k;
    if(p>=P){ int c=p-P+1; k=(u64)(m>>c); g=m>>(c-1)&1; r=st||(m&(((u128)1<<(c-1))-1)); } else { k=(u64)m<<(P-1-p); g=false; r=st; }
    bool up=rm==0?g&&(r||(k&1)):rm==1?false:(g||r)&&s==(rm==3); bool away=(rm==2&&!s)||(rm==3&&s);
    if(E<=0){ x|=FU|FI; return away?pk(s,1,0,D):pk(s,0,0,D); }
    if(up&&++k>>P){ k>>=1; E++; } if(g||r) x|=FI;
    if(E>=mx){ x|=FO|FI; return rm==0||away?pk(s,mx,0,D):pk(s,mx-1,D?0xfffffffffffffull:0x7fffff,D); }
    return pk(s,E,k&~(1ull<<(P-1)),D);
}
static u64 bad(bool D){ return D?0x7ff7ffffffffffffull:0x7fbfffffull; }
// fn, the source's format (16 17 20 21); gives the result, or for a comparison the condition; x: flags, FE for what is left to software
static u64 run(int fn,int fm,u64 a,u64 b,int rm,int&x){
    bool D=fm&1; x=0;
    if(fm>=20){
        if(fn!=32&&fn!=33){ x=FE; return 0; } s64 v=D?(s64)a:(int)a; if(v>=(1ll<<55)||v<-(1ll<<55)){ x=FE; return 0; } if(!v) return 0; return rnd(v<0,v<0?-v:v,0,false,fn==33,rm,x); }
    if(fm>17||(fn>=16&&fn<48&&fn!=36&&fn!=37&&!(fn==32&&D)&&!(fn==33&&!D))){ x=FE; return 0; }
    N p=un(a,D),q=un(b,D);
    if(fn>=48){ bool n=p.nan||q.nan; if(p.snan||q.snan||((fn&8)&&n)) x=FV; if(n) return fn&1; double u,w; if(D){ memcpy(&u,&a,8); memcpy(&w,&b,8); } else { float f; u32 t=a; memcpy(&f,&t,4); u=f; t=b; memcpy(&f,&t,4); w=f; } return ((fn&2)&&u==w)||((fn&4)&&u<w); }
    if((fn>=8&&fn<16)||fn==36||fn==37){
        bool L=fn<16?fn<12:fn==37; if(fn<16) rm=fn&3; if(p.den||p.nan||p.inf){ x=FE; return 0; } if(p.zero) return 0;
        int t=top(p.m)+p.e; if(t>=(L?53:31)&&!(t==31&&!L&&p.s&&!(p.m&(p.m-1)))){ x=FE; return 0; } u64 k; bool g=false,r=false;
        if(p.e>=0) k=p.m<<p.e; else { int c=-p.e; if(c>63){ k=0; r=true; } else { k=p.m>>c; g=p.m>>(c-1)&1; r=p.m&((1ull<<(c-1))-1); } }
        if(rm==0?g&&(r||(k&1)):rm==1?false:(g||r)&&p.s==(rm==3)) k++; if(!L&&!p.s&&k>>31){ x=FE; return 0; } if(g||r) x|=FI; if(p.s) k=-k; return L?k:(u32)k; }
    bool two=fn<4; if(p.den||(p.nan&&!p.snan)||(two&&(q.den||(q.nan&&!q.snan)))){ x=FE; return 0; }
    bool O=fn==32?false:fn==33?true:D; if(p.nan||(two&&q.nan)){ x=FV; return bad(O); }
    switch(fn){
    case 0: case 1: { if(fn) q.s=!q.s; if(p.inf||q.inf){ if(p.inf&&q.inf&&p.s!=q.s){ x=FV; return bad(D); } return pk(p.inf?p.s:q.s,D?2047:255,0,D); }
        if(p.zero&&q.zero) return pk(p.s==q.s?p.s:rm==3,0,0,D); if(p.zero) return pk(q.s,0,0,D)|(q.m?rnd(q.s,q.m,q.e,false,D,rm,x):0); if(q.zero) return rnd(p.s,p.m,p.e,false,D,rm,x);
        if(q.e>p.e||(q.e==p.e&&q.m>p.m)){ N t=p; p=q; q=t; } int c=p.e-q.e; u128 A=(u128)p.m<<70,B=(u128)q.m<<70; bool st=false; if(c>126){ st=true; B=0; } else { st=(B&(((u128)1<<c)-1))!=0; B>>=c; }
        if(p.s==q.s) A+=B; else { A-=B; if(st) A--; if(!A&&!st) return pk(rm==3,0,0,D); } return rnd(p.s,A,p.e-70,st,D,rm,x); }
    case 2: if((p.inf&&q.zero)||(q.inf&&p.zero)){ x=FV; return bad(D); } p.s^=q.s; if(p.inf||q.inf) return pk(p.s,D?2047:255,0,D); if(p.zero||q.zero) return pk(p.s,0,0,D); return rnd(p.s,(u128)p.m*q.m,p.e+q.e,false,D,rm,x);
    case 3: { if((p.inf&&q.inf)||(p.zero&&q.zero)){ x=FV; return bad(D); } p.s^=q.s; if(p.inf) return pk(p.s,D?2047:255,0,D); if(q.zero){ x=FZ; return pk(p.s,D?2047:255,0,D); } if(p.zero||q.inf) return pk(p.s,0,0,D); u128 A=(u128)p.m<<64; return rnd(p.s,A/q.m,p.e-q.e-64,A%q.m!=0,D,rm,x); }
    case 4: { if(p.zero) return pk(p.s,0,0,D); if(p.s){ x=FV; return bad(D); } if(p.inf) return pk(false,D?2047:255,0,D); u128 A=(u128)p.m<<64; int e=p.e-64; if(e&1){ A<<=1; e--; } u128 r=0; for(int k=62;k>=0;k--){ u128 t=r|(u128)1<<k; if(t*t<=A) r=t; } return rnd(false,r,e/2,r*r!=A,D,rm,x); }
    case 5: p.s=false; break; case 7: p.s=!p.s; break; default: break; }
    if(p.inf) return pk(p.s,O?2047:255,0,O); if(p.zero) return pk(p.s,0,0,O); return rnd(p.s,p.m,p.e,false,O,rm,x);
}
// the same from this computer's own, where the two must agree
static long self(u64(*rn)(),long n){
    static const int md[]={0,3,2,1}; for(long k=0;k<n;k++){ u64 a=rn(),b=rn(); int fn=rn()%5, D=rn()&1, rm=rn()&3, x; if(rn()&1){ int e=rn()%60-30; if(D) b=(b&~(2047ull<<52))|((a>>52)+e&2047)<<52; else b=(b&~(255ull<<23))|((a>>23)+e&255)<<23; } if(!D){ a=(u32)a; b=(u32)b; }
        u64 r=run(fn,16+D,a,b,rm,x),w=0; if(x&(FE|FU|FV)) continue; _mm_setcsr(0x1f80|md[rm]<<13);
        if(D){ __m128d p=_mm_castsi128_pd(_mm_cvtsi64_si128(a)),q=_mm_castsi128_pd(_mm_cvtsi64_si128(b)); p=fn==0?_mm_add_sd(p,q):fn==1?_mm_sub_sd(p,q):fn==2?_mm_mul_sd(p,q):fn==3?_mm_div_sd(p,q):_mm_sqrt_sd(p,p); w=_mm_cvtsi128_si64(_mm_castpd_si128(p)); }
        else { __m128 p=_mm_castsi128_ps(_mm_cvtsi64_si128(a)),q=_mm_castsi128_ps(_mm_cvtsi64_si128(b)); p=fn==0?_mm_add_ss(p,q):fn==1?_mm_sub_ss(p,q):fn==2?_mm_mul_ss(p,q):fn==3?_mm_div_ss(p,q):_mm_sqrt_ss(p); w=(u32)_mm_cvtsi128_si64(_mm_castps_si128(p)); }
        int f=_mm_getcsr(), y=(f&32?FI:0)|(f&8?FO:0)|(f&4?FZ:0); _mm_setcsr(0x1f80); if(r!=w||x!=y){ printf("fpu.h: fn %d %c %llx %llx mode %d: %llx flags %x, here %llx %x\n",fn,D?'d':'s',a,b,rm,r,x,w,y); return -1; } }
    return n;
}
}

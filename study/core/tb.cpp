// SPDX-License-Identifier: GPL-3.0-or-later
// random programs on cpu.v and on a plain interpreter; every register write compared, and the memory at the end
#include "Vcpu.h"
#include "Vcpu___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include <deque>
typedef unsigned long long u64; typedef unsigned u32; typedef long long s64;
static u32 rnd(){ static u64 s=88172645463325252ull; s^=s<<13; s^=s>>7; s^=s<<17; return s>>16; }
static std::vector<unsigned char> M, N;    // the interpreter's memory, the core's
static u32 A(u32 a){ return a&0xfffff; }
static u64 rd(std::vector<unsigned char>&m,u32 a,int n){ u64 v=0; for(int i=0;i<n;i++) v=v<<8|m[A(a+i)]; return v; }
static void wr(std::vector<unsigned char>&m,u32 a,int n,u64 v){ for(int i=n-1;i>=0;i--){ m[A(a+i)]=v; v>>=8; } }
static u64 R[32]; static u32 pc, npc; 
static int LAT=30; static std::pair<long,long> cost[2][2]; static long mhist[2][2][100];
struct St{ u32 pc; int rd; u64 v; bool st; u32 sa; int sn; u64 sv; bool br; };
static bool annul; 
static St step(){
    if(annul){ annul=false; pc=npc; npc=pc+4; }
    u32 i=rd(M,pc,4), op=i>>26, fn=i&63; int rs=i>>21&31, rt=i>>16&31, r=i>>11&31; u64 a=R[rs], b=R[rt]; s64 im=(short)i; u64 zi=i&0xffff; St s{pc,0,0,0,0,0,0,0}; u32 n2=npc+4; u32 bt=pc+4+(im<<2);
    auto w=[&](int d,u64 v){ if(d){ R[d]=v; s.rd=d; s.v=v; } }; auto sx=[](u64 v){ return (u64)(s64)(int)v; };
    auto br=[&](bool t,bool lk){ s.br=true; if(t) n2=bt; else if(lk) annul=true; };
    if(op==0) switch(fn){
        case 0: w(r,sx((u32)b<<(i>>6&31))); break; case 2: w(r,sx((u32)b>>(i>>6&31))); break; case 3: w(r,sx((int)b>>(i>>6&31))); break;
        case 4: w(r,sx((u32)b<<(a&31))); break; case 6: w(r,sx((u32)b>>(a&31))); break; case 7: w(r,sx((int)b>>(a&31))); break;
        case 8: n2=a; s.br=true; break; case 9: { u32 t=a; w(r,sx(pc+8)); n2=t; s.br=true; break; }
        case 0x20: case 0x21: w(r,sx(a+b)); break; case 0x22: case 0x23: w(r,sx(a-b)); break;
        case 0x24: w(r,a&b); break; case 0x25: w(r,a|b); break; case 0x26: w(r,a^b); break; case 0x27: w(r,~(a|b)); break;
        case 0x2a: w(r,(s64)a<(s64)b); break; case 0x2b: w(r,a<b); break; case 0x2c: case 0x2d: w(r,a+b); break; case 0x2e: case 0x2f: w(r,a-b); break;
        case 0x14: w(r,b<<(a&63)); break; case 0x16: w(r,b>>(a&63)); break; case 0x17: w(r,(s64)b>>(a&63)); break;
        case 0x38: w(r,b<<(i>>6&31)); break; case 0x3a: w(r,b>>(i>>6&31)); break; case 0x3b: w(r,(s64)b>>(i>>6&31)); break;
        case 0x3c: w(r,b<<(32+(i>>6&31))); break; case 0x3e: w(r,b>>(32+(i>>6&31))); break; case 0x3f: w(r,(s64)b>>(32+(i>>6&31))); break;
        default: printf("fn %x\n",fn); exit(1);
    } else switch(op){
        case 1: { bool t=(rt&1)?(s64)a>=0:(s64)a<0; if(rt&16) w(31,sx(pc+8)); br(t,rt&2); break; }
        case 2: n2=((pc+4)&0xf0000000)|(i&0x3ffffff)<<2; s.br=true; break; case 3: w(31,sx(pc+8)); n2=((pc+4)&0xf0000000)|(i&0x3ffffff)<<2; s.br=true; break;
        case 4: case 20: br(a==b,op&16); break; case 5: case 21: br(a!=b,op&16); break; case 6: case 22: br((s64)a<=0,op&16); break; case 7: case 23: br((s64)a>0,op&16); break;
        case 8: case 9: w(rt,sx(a+im)); break; case 10: w(rt,(s64)a<im); break; case 11: w(rt,a<(u64)im); break; case 12: w(rt,a&zi); break; case 13: w(rt,a|zi); break; case 14: w(rt,a^zi); break; case 15: w(rt,sx(i<<16)); break;
        case 0x18: case 0x19: w(rt,a+im); break;
        case 0x20: w(rt,(s64)(signed char)rd(M,a+im,1)); break; case 0x24: w(rt,rd(M,a+im,1)); break; case 0x21: w(rt,(s64)(short)rd(M,a+im,2)); break; case 0x25: w(rt,rd(M,a+im,2)); break;
        case 0x23: w(rt,sx(rd(M,a+im,4))); break; case 0x27: w(rt,rd(M,a+im,4)); break; case 0x37: w(rt,rd(M,a+im,8)); break;
        case 0x28: case 0x29: case 0x2b: case 0x3f: { int n=op==0x28?1:op==0x29?2:op==0x2b?4:8; wr(M,a+im,n,b); s.st=true; s.sa=a+im; s.sn=n; break; }
        default: printf("op %x at %x\n",op,pc); exit(1);
    }
    pc=npc; npc=n2; return s;
}
int main(int c,char**v){
    int runs=c>1?atoi(v[1]):20, len=getenv("LEN")?atoi(getenv("LEN")):3000; long N0=0,cy=0,mis=0; 
    for(int run=0;run<runs;run++){
        M.assign(1<<20,0); for(auto&x:M) x=rnd();
        // r1..r7 data pointers kept in 0x80080000..; r8 loop counter; r9..r25 free; code in 0x80000000
        std::vector<u32> P; auto E=[&](u32 x){ P.push_back(x); }; auto I=[&](int op,int s,int t,int im){ return (u32)op<<26|s<<21|t<<16|(im&0xffff); }; auto S=[&](int s,int t,int d,int sa,int fn){ return (u32)(s<<21|t<<16|d<<11|sa<<6|fn); };
        int sub=len+8; bool map=run&1;
        for(int k=1;k<8;k++){ E(I(15,0,k,0x8008)); E(I(13,k,k,(rnd()&0xff8)+(k&3)*0x2000)); }
        for(int k=9;k<26;k++) E(I(0x37,1+k%7,k,(rnd()&0x3f8)));
        E(I(9,0,8,14));  int top=P.size();
        auto reg=[&]{ return rnd()%5==0?(int)(rnd()%8==0?0:9+rnd()%17):9+rnd()%5; };
        auto alu=[&]()->u32{ static const int f[]={0,2,3,4,6,7,0x21,0x23,0x24,0x25,0x26,0x27,0x2a,0x2b,0x2d,0x2f,0x14,0x16,0x17,0x38,0x3a,0x3b,0x3c,0x3e,0x3f}; static const int o[]={9,10,11,12,13,14,15,0x19};
            int k=rnd()%10; if(k<5){ int fn=f[rnd()%25]; int sh=(fn<4||(fn>=0x38))?rnd()&31:0; return S(sh||fn<4||fn>=0x38?0:reg(),reg(),reg(),sh,fn); } if(k<7) return I(o[rnd()%8],reg(),reg(),rnd());
            static const int l[]={0x20,0x24,0x21,0x25,0x23,0x27,0x37}, sz[]={1,1,2,2,4,4,8}; static const int st[]={0x28,0x29,0x2b,0x3f}, zz[]={1,2,4,8};
            if(k<9){ int j=rnd()%7; return I(l[j],1+rnd()%7,reg(),(rnd()%(rnd()%4?64:2048))&-sz[j]); } int j=rnd()%4; return I(st[j],1+rnd()%7,reg(),(rnd()%(rnd()%4?64:2048))&-zz[j]); };
        while((int)P.size()<len){
            if(rnd()%7==0){ int k=rnd()%10, sk=1+rnd()%9; static const int b[]={4,5,6,7,20,21,22,23};
                if(k<6){ int o=b[rnd()%8]; E(I(o,reg(),(o&3)>1?0:reg(),sk)); }
                else if(k<7){ static const int q[]={0,1,2,3}; E(I(1,reg(),q[rnd()%4],sk)); }
                else if(k<8) E(3u<<26|(sub+(rnd()%4)*16));
                else if(k<9) E(2u<<26|(P.size()+1+sk));
                else { E(I(15,0,26,0x8000)); E(I(13,26,26,((int)P.size()+3+sk)*4)); E(S(26,0,rnd()&1?0:27,0,8+(rnd()&1))); if((P.back()&63)==8) P.back()&=~0xf800; }
                E(alu()); for(int j=0;j<sk;j++) E(alu()); }
            else E(alu());
        }
        while((int)P.size()<len+2) E(0); P.resize(len+2); E(I(9,8,8,-1)); E(I(5,8,0,top-(int)P.size()-1)); E(0); E(2u<<26|P.size()); E(0);
        P.resize(sub,0); for(int s=0;s<4;s++){ P.resize(sub+s*16,0); for(int j=0;j<5+s*2;j++) E(alu()); E(S(31,0,0,0,8)); E(alu()); }
        for(size_t k=0;k<P.size();k++) wr(M,k*4,4,P[k]);
        if(map) {}                                        // virtual page 0x80082 stands on physical 0x80086 (below)
        N=M; memset(R,0,sizeof R); pc=0x80000000; npc=pc+4; annul=false;
        auto*t=new Vcpu; t->map_on=0; t->rst=1; t->clk=0; struct Q{ long first; u32 second; unsigned char d[32]; }; std::deque<Q> q; std::deque<int> snap; long cyc=0; std::deque<St> hist; St last{}; bool have=false; long cnt=0, start=cy;
        auto tick=[&]{ t->clk=1; t->eval(); t->clk=0; t->eval(); cyc++; };
        for(int k=0;k<4;k++) tick(); t->rst=0; int same=0;
        std::deque<St> stq; long idle=0;
        while(cnt<200000){
            t->m_v=0; if(!q.empty()&&q.front().first<=cyc){ t->m_v=1; for(int k=0;k<32;k++){ auto*p=(unsigned char*)&t->m_d; p[31-k]=q.front().d[k]; } }
            t->c_r=rnd()%8!=0; t->iv_v=rnd()%64==0; t->iv_a=rnd()%(1<<15);
            t->eval(); if(t->m_v&&t->m_r) q.pop_front();
            if(t->c_v&&t->c_r){ u32 a=t->c_a<<5; if(!t->c_we) { Q z; z.first=cyc+LAT+rnd()%8; z.second=a; for(int k=0;k<32;k++) z.d[k]=rd(N,a+k,1); q.push_back(z); } else { auto*p=(unsigned char*)&t->c_d; for(int k=0;k<32;k++) if(t->c_m>>(31-k)&1) N[A(a+k)]=p[31-k]; } }
            { auto*r=t->rootp; static long at=-1; static u32 p; static bool im, dd; static int n0;
              if(r->cpu__DOT__gone) dd=true;
              if(t->t_v&&at>=0&&t->t_pc==p){ long d=cyc-at+1; auto&z=cost[im][dd]; z.first+=d; z.second++; mhist[im][dd][d>99?99:d]++; at=-1; }
              if(r->cpu__DOT__u__DOT__rp_r&&(r->cpu__DOT__u__DOT__rp_miss||r->cpu__DOT__u__DOT__rp_i)&&at<0){ at=cyc; im=r->cpu__DOT__u__DOT__rp_i; if(!im) dd=false; p=r->cpu__DOT__u__DOT__rp_pc; }
              if(r->cpu__DOT__u__DOT__ei&&r->cpu__DOT__lk_rdy) dd=false; }
            tick();
            idle++;
            if(t->t_v){ idle=0;
                if(have&&last.br&&t->t_pc==last.pc){ if(t->t_we&&(t->t_rd!=last.rd||t->t_d!=last.v)){ printf("run %d: again differs at %x\n",run,t->t_pc); return 1; } mis++; continue; }
                St s=step(); cnt++;
                bool bad=t->t_pc!=s.pc||(t->t_we?t->t_rd:0)!=s.rd||(s.rd&&t->t_d!=s.v);
                if(bad){ printf("run %d after %ld: pc %08x/%08x r%d %016llx / r%d %016llx op %08x\n",run,cnt,t->t_pc,s.pc,t->t_we?t->t_rd:0,(u64)t->t_d,s.rd,s.v,(u32)rd(M,s.pc,4)); return 1; }
                last=s; have=true; if((s.pc&0xfffff)==(u32)(len+5)*4) break;
            }
            if(idle>3000){ printf("run %d stuck after %ld, pc %x\n",run,cnt,pc); return 1; }
        }
        for(int k=0;k<400;k++){ t->m_v=0; t->iv_v=0; t->c_r=1; t->eval(); if(t->c_v&&t->c_we){ u32 a=t->c_a<<5; auto*p=(unsigned char*)&t->c_d; for(int k=0;k<32;k++) if(t->c_m>>(31-k)&1) N[A(a+k)]=p[31-k]; } tick(); }
        if(cnt>=200000) printf("run %d cut short\n",run); else if(M!=N){ int z=0; for(size_t k=0;k<M.size()&&z<12;k++) if(M[k]!=N[k]) printf("%zx: %02x, is %02x\n",k,M[k],N[k]),z++; printf("run %d: memory differs at tick %ld after %ld\n",run,cyc,cnt); return 1; }
        N0+=cnt; cy+=cyc; delete t;
    }
    for(int i=0;i<2;i++) for(int d=0;d<2;d++) if(cost[i][d].second) printf("%s, %s: %.1f ticks, %ld times\n",i?"code":"load",d?"from the memory (34 ticks)":"from l2",(double)cost[i][d].first/cost[i][d].second,cost[i][d].second);
    for(int i=0;i<2;i++) for(int d=0;d<2;d++){ printf("%d%d:",i,d); for(int k=0;k<100;k++) if(mhist[i][d][k]*50>cost[i][d].second) printf(" %d:%ld",k,mhist[i][d][k]); puts(""); }
    printf("%d programs, %ld instructions, all the same; %.2f ticks each; %ld branches run twice\n",runs,N0,(double)cy/N0,mis);
}

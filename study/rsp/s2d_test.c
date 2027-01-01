// SPDX-License-Identifier: GPL-3.0-or-later
// s2d_test.sh: backgrounds of the 2D program, S2DEX, against what a game's own program makes of them. 3,000 lists, one background
// each, of random pictures, frames and scales; for every 100 a sum of the RDP's words, the waits among them. Without REAL the sums
// are compared with s2d_want.h. With it the game's own S2DEX runs beside it, word for word:
//   s2d_test CODE TEXT DATA CASES mupen64plus-rsp-cxd4.so
// CODE is the game's unpacked code, TEXT and DATA where S2DEX and its data are in it, in hexadecimal; Ocarina of Time Rev 2 has
// them at d4260 and 1039b0. Frames of which nothing is seen are left out: the game's program draws rubbish there, off the screen.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include "geo.h"
static uint8_t* ram; static uint32_t got[1 << 20]; static int ng;
#define M(a) (*(uint32_t*)(ram + ((a) & 0x7ffffc)))
#ifdef REAL
#include <dlfcn.h>
#include "m64p_types.h"
#include "m64p_plugin.h"
#define EX __attribute__((visibility("default")))
static uint32_t dmem[2048], r[32]; static uint8_t code[0x200000]; static unsigned (*go)(unsigned);
#define imem (dmem + 1024)                              // the plugin wants them like that
EX m64p_error CoreGetAPIVersions(int*a,int*b,int*c,int*d){*a=0x020100;*b=*c=0x020000;return 0;}
EX m64p_error ConfigOpenSection(const char*n,m64p_handle*h){*h=(void*)1;return 0;} EX m64p_error ConfigDeleteSection(const char*n){return 0;}
EX m64p_error ConfigSetParameter(m64p_handle h,const char*n,m64p_type t,const void*v){return 0;} EX m64p_error ConfigGetParameter(m64p_handle h,const char*n,m64p_type t,void*v,int z){*(float*)v=1;return 0;}
EX m64p_error ConfigSetDefaultFloat(m64p_handle h,const char*n,float f,const char*x){return 0;} EX m64p_error ConfigSetDefaultBool(m64p_handle h,const char*n,int f,const char*x){return 0;}
EX int ConfigGetParamBool(m64p_handle h,const char*n){return 0;} EX m64p_error CoreDoCommand(m64p_command c,int a,void*b){return 0;}
static void dbg(void*c,int l,const char*m){ if(l<3)fprintf(stderr, "%s\n", m);} static void nop(void){}
static void rdp(void){ uint32_t a=r[20],e=r[19]; for(;a<e;a+=4) got[ng++]= r[21]&1 ? dmem[(a&0xfff)/4] : M(a); r[18]=r[20]=r[19]; }
static void put(uint32_t a,int from,int n){ for(int i=0;i<n;i+=4) M(a+i)=__builtin_bswap32(*(uint32_t*)(code+from+i)); }
static void real(uint32_t list){ memset(dmem,0,4096);memset(imem,0,4096); ng=0; uint32_t*t=dmem+0x3f0;
  t[0]=1;t[1]=0;t[2]=0;t[3]=0xd0;t[4]=0x700000;t[5]=0x18c0;t[6]=0x702000;t[7]=0x390;t[8]=0x704000;t[9]=0x400;t[10]=0x710000;t[11]=0x730000;t[12]=list;t[13]=0x1000;t[14]=0x706000;t[15]=0xc00;
  for(int i=0;i<0x390/4;i++)dmem[i]=M(0x702000+4*i); for(int i=0;i<0xf80/4;i++)imem[0x20+i]=M(0x700000+4*i);
  memset(r,0,sizeof r); r[21]=0; r[8]=0x80; r[4]=0; r[12]=0x04001000; imem[0]=0x20010fc0; imem[1]=0x08000420; imem[2]=0; for(int i=0;i<200&&!(r[9]&2);i++){r[9]&=~1;go(1000000);} if(!(r[9]&2)) printf("did not end, status %x pc %x\n",r[9],r[12]); }
static void begin(char** v) {
    FILE* f = fopen(v[1], "rb"); if (!f || !fread(code, 1, sizeof code, f)) exit(1); void *h = dlopen(v[5], RTLD_NOW), *me = dlopen(0, RTLD_NOW); if (!h) { puts(dlerror()); exit(1); }
    ((m64p_error (*)(void*, void*, void*))dlsym(h, "PluginStartup"))(me, "rsp", dbg); go = dlsym(h, "DoRspCycles"); RSP_INFO q; memset(&q, 0, sizeof q); q.RDRAM = ram; q.DMEM = (void*)dmem; q.IMEM = (void*)imem;
    q.MI_INTR_REG = &r[1]; unsigned** s = &q.SP_MEM_ADDR_REG; for (int i = 0; i < 9; i++) s[i] = &r[i == 7 ? 12 : i == 8 ? 13 : 5 + i]; s = &q.DPC_START_REG; for (int i = 0; i < 8; i++) s[i] = &r[18 + i];
    q.CheckInterrupts = q.ProcessDlistList = q.ProcessAlistList = q.ShowCFB = nop; q.ProcessRdpList = rdp; ((void (*)(RSP_INFO, void*))dlsym(h, "InitiateRSP"))(q, &r[30]);
    put(0x700000, strtol(v[2], 0, 16), 0x18c0); put(0x702000, strtol(v[3], 0, 16), 0x390);
}
#else
#include "s2d_want.h"
#endif
// the commands as the RDP reads them: no empty ones, one wait for two, none before a change of modes or at the end, which are not the background's
static const int len[64]={[0 ... 63]=2,[0x24]=4,[0x25]=4};
static int clean(uint32_t*o,uint32_t*w,int n){ int k=0; for(int i=0;i<n;){ int op=w[i]>>24&63,l=len[op]; if(op==0||(op==0x27&&k&&(o[k-2]>>24&63)==0x27)){i+=2;continue;} if((op==0x2f||op==0x29)&&k&&(o[k-2]>>24&63)==0x27)k-=2; if(op==0x27&&k&&(o[k-2]>>24&63)==0x29){i+=2;continue;} w[i]|=0xc0000000; memcpy(o+k,w+i,l*4);if(op==0x29||(op>=0x26&&op<=0x28)){o[k+1]=0;o[k]&=0xff000000;}if(op==0x3d)o[k+1]&=0xffffff;k+=l;i+=l;} return k; }
// case k, a list at 1000 and the background at 2000
#define R(a, b) ((a) + (int)(rnd() % ((b) - (a) + 1)))
#define rnd() (seed = seed * 1664525u + 1013904223u, seed >> 8)
static void make(int k) {
    uint32_t seed = k * 2654435761u + 12345;
    uint32_t a=0x1000,bg=0x2000; int kind=k%3; 
    #define C(x,y) do{M(a)=x;M(a+4)=y;a+=8;}while(0)
    int siz=R(0,2),fmt=siz==2?0:R(2,4),iw=R(4,40)*8*(siz==0?2:1),ih=R(8,240),fx=R(-20,60),fy=R(-20,60),fw=R(8,300),fh=R(4,220),ix=0,iy=0,flip=0;
    if(k<3){siz=2;fmt=0;iw=320;ih=240;fx=fy=0;fw=320;fh=240;} else { if(R(0,2)==0) ix=R(0,iw-1),iy=R(0,ih-1); flip=R(0,4)==0; }
    int copy=kind!=2; if(copy){ if(fw>iw)fw=iw; fw&=~3;} 
    int load=kind==1?0x33:0xfff4, sw=R(0,1)?1024:R(300,3000), sh=R(0,1)?1024:R(300,3000);
    int px=siz==0?16:siz==1?8:4; int tw=load==0x33?iw/px:(fw/px)+1, szw=(iw/px)*2; int th=(fmt==2?256:512)/tw*4; if(load==0x33) szw=tw*2;
    int dxt=(2048+tw-1)/tw;
    M(bg)=(ix*32)<<16|iw*4;M(bg+4)=(uint32_t)(uint16_t)(fx*4)<<16|fw*4;M(bg+8)=(iy*32)<<16|ih*4;M(bg+12)=(uint32_t)(uint16_t)(fy*4)<<16|fh*4;M(bg+16)=0x06000000;M(bg+20)=load<<16|fmt<<8|siz;M(bg+24)=flip;
    if(copy){M(bg+28)=tw<<16|th;int size=szw*(th/4);M(bg+32)=(load==0x33?(size/2*4-1):tw*16-1)<<16|(load==0x33?dxt:th-1);M(bg+36)=szw<<16|size;}
    else {M(bg+28)=sw<<16|sh;M(bg+32)=(k>3&&R(0,2)==0)?iy*32:0;M(bg+36)=0;}
    C(0xdb060018,0x00300000);C(0xed000000|(k%5==4?(40<<12|60):0),0x005003c0);
    C(copy?0xef200000:0xef000000,0);C(0x0b000000,k&8);C(copy?0x0a000000:0x09000000,bg);C(0xe9000000,0);C(0xdf000000,0);
}
int main(int c, char** v) {
    static uint32_t A[1 << 20], B[1 << 20], out[1 << 20]; int cases = 3000, bad = 0, none = 0; ram = mmap(0, 1 << 25, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); mprotect(ram, 1 << 24, PROT_READ | PROT_WRITE);
#ifdef REAL
    if (c < 6) return 2; begin(v); cases = atoi(v[4]);
#endif
    uint32_t sum = 0;
    for (int k = 0; k < cases; k++) {
        make(k); geo_kind = 4; int n = clean(B, out, geo_list(ram, 0x1000, out, 1 << 20));
#ifdef REAL
        real(0x1000); int m = clean(A, got, ng);
        if (n < 10) none++; else if (n != m || memcmp(A, B, n * 4)) { if (bad++ < 9) printf("case %d: %d words for %d\n", k, n, m); }
#endif
        for (int i = 0; i < n; i++) sum = (sum << 5 | sum >> 27) ^ B[i] * 0x9e3779b1u;
        if (k % 100 == 99) {
#ifdef REAL
            if (k < 3000) fprintf(stderr, "0x%08x,%s", sum, k % 1000 == 999 ? "\n" : " ");
#else
            if (sum != want[k / 100]) { printf("  cases %d to %d are not what the game's program makes\n", k - 99, k); bad++; }
#endif
            sum = 0;
        }
    }
    printf("%s  %d backgrounds%s, %d wrong\n", bad ? "FAIL" : "PASS", cases, cases == 3000 ? "" : ", word for word", bad); return !!bad;
}

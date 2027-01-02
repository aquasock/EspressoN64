// SPDX-License-Identifier: GPL-3.0-or-later
// s2d_test.sh: the 2D program, S2DEX, against what a game's own program makes of the same lists: 3,000 with one background each, of
// random pictures, frames and scales, and 3,000 with up to four loads and sprites; for every 100 a sum of the RDP's words, the waits
// among the backgrounds'. Without REAL the sums are compared with s2d_want.h. With it the game's own S2DEX runs beside it, word for word,
// but that a turned sprite's two triangles are compared by their corners:
//   s2d_test CODE TEXT DATA CASES mupen64plus-rsp-cxd4.so
// CODE is the game's unpacked code, TEXT and DATA where S2DEX and its data are in it, in hexadecimal; Ocarina of Time Rev 2 has
// them at d4260 and 1039b0. A snapshot of a task, 8 MB of RAM and the DMEM, goes too, with - for both. Frames of which nothing is
// seen are left out: the game's program draws rubbish there, off the screen.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include "geo.h"
static uint8_t* ram; static uint32_t got[1 << 20]; static int ng, neu = 1;    // the numbers of S2DEX 2, or of S2DEX 1
#define M(a) (*(uint32_t*)(ram + ((a) & 0x7ffffc)))
#ifdef REAL
#include <dlfcn.h>
#include "m64p_types.h"
#include "m64p_plugin.h"
#define EX __attribute__((visibility("default")))
static uint32_t dmem[2048], r[32]; static uint8_t code[0x4000000]; static int dsize = 0x390; static unsigned (*go)(unsigned);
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
  t[0]=1;t[1]=0;t[2]=0;t[3]=0xd0;t[4]=0x700000;t[5]=0x18c0;t[6]=0x702000;t[7]=dsize;t[8]=0x704000;t[9]=0x400;t[10]=0x710000;t[11]=0x730000;t[12]=list;t[13]=0x1000;t[14]=0x706000;t[15]=0xc00;
  for(int i=0;i<dsize/4;i++)dmem[i]=M(0x702000+4*i); for(int i=0;i<0xf80/4;i++)imem[0x20+i]=M(0x700000+4*i);
  memset(r,0,sizeof r); r[21]=0; r[8]=0x80; r[4]=0; r[12]=0x04001000; imem[0]=0x20010fc0; imem[1]=0x08000420; imem[2]=0; for(int i=0;i<200&&!(r[9]&2);i++){r[9]&=~1;go(1000000);} if(!(r[9]&2)) printf("did not end, status %x pc %x\n",r[9],r[12]); }
static void begin(char** v) {
    FILE* f = fopen(v[1], "rb"); if (!f || !fread(code, 1, sizeof code, f)) exit(1); void *h = dlopen(v[5], RTLD_NOW), *me = dlopen(0, RTLD_NOW); if (!h) { puts(dlerror()); exit(1); }
    ((m64p_error (*)(void*, void*, void*))dlsym(h, "PluginStartup"))(me, "rsp", dbg); go = dlsym(h, "DoRspCycles"); RSP_INFO q; memset(&q, 0, sizeof q); q.RDRAM = ram; q.DMEM = (void*)dmem; q.IMEM = (void*)imem;
    q.MI_INTR_REG = &r[1]; unsigned** s = &q.SP_MEM_ADDR_REG; for (int i = 0; i < 9; i++) s[i] = &r[i == 7 ? 12 : i == 8 ? 13 : 5 + i]; s = &q.DPC_START_REG; for (int i = 0; i < 8; i++) s[i] = &r[18 + i];
    q.CheckInterrupts = q.ProcessDlistList = q.ProcessAlistList = q.ShowCFB = nop; q.ProcessRdpList = rdp; ((void (*)(RSP_INFO, void*))dlsym(h, "InitiateRSP"))(q, &r[30]);
    if (*v[2] == '-') { uint32_t *t = (uint32_t*)(code + 0x800fc0), *s = (uint32_t*)code; for (int i = 0; i < 0x800; i++) { M(0x700000 + 4*i) = s[((t[4] & 0x7fffff) >> 2) + i]; if (i < 0x200) M(0x702000 + 4*i) = s[((t[6] & 0x7fffff) >> 2) + i]; } dsize = 0x800; }
    else { put(0x700000, strtol(v[2], 0, 16), 0x18c0); put(0x702000, strtol(v[3], 0, 16), 0x390); }
    char t[0x391] = { 0 }, *n = 0; for (int i = 0; i < 0x390; i++) t[i] = M(0x702000 + i) >> (24 - (i & 3) * 8);
    for (int i = 0; i < 0x380 && !n; i++) if (!memcmp(t + i, "S2DEX", 5)) n = t + i; if (!n) { puts("no S2DEX there"); exit(1); } n[30] = 0; neu = strstr(n, " 2.") != 0; if (!neu) geo_106 = strstr(n, " 1.0")[4] < '7'; printf("%s\n", n);
}
#else
#include "s2d_want.h"
#endif
static const int len[64]={[0 ... 63]=2,[0x24]=4,[0x25]=4};
// without the waits, which each version has elsewhere; before 1.07 the line across the picture's edge comes through tile 7, later through a 6 of its own, which brings the same
static int clean(uint32_t* o, const uint32_t* w, int n) { int k = 0; for (int i = 0, l; i < n; i += l) { const int op = w[i] >> 24 & 63; l = len[op]; if (op == 0 || op >= 0x26 && op <= 0x28) continue; if (geo_106 && op == 0x35 && !(w[i] & 0xffff) && w[i + 1] == 0x06000000) continue; memcpy(o + k, w + i, l * 4); o[k] |= 0xc0000000; if (geo_106 && op == 0x33) o[k + 1] &= 0xffffff; if (op == 0x29) o[k + 1] = 0, o[k] = 0xe9000000; if (op == 0x3d) o[k + 1] &= 0xffffff; k += l; } return k; }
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
    C(neu?0xdb060018:0xbc001806,0x00300000);C(0xed000000|(k%5==4?(40<<12|60):0),0x005003c0);
    C(copy?0xef200000:0xef000000,0);C(neu?0x0b000000:0xb1000000,k&8);C((neu?copy?10:9:copy?2:1)<<24,bg);C(0xe9000000,0);C(neu?0xdf000000:0xb8000000,0);
}
// case k, up to four of the sprites' commands with what they load, a matrix or only its second half before them
static void make_sprites(int k) {
    enum { RECT, SPRITE, MATRIX, LOAD, LOAD_SPRITE, LOAD_RECT, LOAD_RECT_R, RECT_R, MODE }; static const int op[2][9] = { { 3, 4, 5, 0xc1, 0xc2, 0xc3, 0xc4, 0xb2, 0xb1 }, { 1, 2, 0xdc, 5, 6, 7, 8, 0xda, 11 } };
    uint32_t seed = k * 2654435761u + 777, a = 0x1000; const int mode = k % 5 ? R(0, 127) : R(0, 1) * 8, straight = R(0, 2) == 0, n = R(1, 4);
    C(neu ? 0xdb060018 : 0xbc001806, 0x300000); if (k % 3 == 2) { int x = R(0, 60) * 4, y = R(0, 60) * 4; C(0xed000000 | x << 12 | y, R(100, 320) * 4 << 12 | R(80, 240) * 4); } else C(0xed000000, 0x005003c0);
    C(k % 7 == 6 ? 0xef200000 : k % 7 < 3 ? 0xef080000 : 0xef000000, 0); C(op[neu][MODE] << 24, mode);
    int x = R(-65536, 65536), y = R(-65536, 65536); if (R(0, 3) == 0) y = 0; if (x > -0x1000 && x < 0x1000) x = 0x8000;
    M(0x3000) = x; M(0x3004) = y; M(0x3008) = -y; M(0x300c) = x; M(0x3010) = R(200, 900) << 16 | R(150, 700); M(0x3014) = (straight ? 1024 : R(300, 3000)) << 16 | (straight ? 1024 : R(300, 3000));
    M(0x3020) = R(200, 900) << 16 | R(150, 700); M(0x3024) = R(300, 3000) << 16 | R(300, 3000); if (R(0, 5)) C(op[neu][MATRIX] << 24 | 0x170000, 0x3000); if (R(0, 3) == 0) C(op[neu][MATRIX] << 24 | 0x070002, 0x3020);
    for (int i = 0; i < n; i++) {
        uint32_t p = 0x2000 + i * 0x40, q = p + 24; const int t = R(0, 2), c = R(0, 6), what = c == 2 ? RECT_R : c, turned = c == SPRITE || c == LOAD_SPRITE, far = R(0, 4) == 0 ? -300 : 0;
        M(p) = t == 0 ? 0x1033 : t == 1 ? 0xfc1034 : 0x30; M(p + 4) = (R(0, 1) ? 0x06000000 : 0) + 0x100000 + R(0, 4000) * 8;
        M(p + 8) = t == 0 ? R(0, 255) << 16 | R(0, 1023) : t == 1 ? R(0, 200) << 16 | (R(1, 40) * 4 - 1) : R(256, 400) << 16 | R(0, 255); M(p + 12) = (t == 0 ? R(0, 2047) : t == 1 ? R(1, 64) * 4 - 1 : 0) << 16 | R(0, 3) * 4; M(p + 16) = R(0, 3); M(p + 20) = R(0, 2) ? 0xffffffff : 3;
        for (int j = 0; j < 2; j++) { M(q + 8*j) = (uint32_t)(uint16_t)(turned ? R(-200, 200) : R(far, j ? 800 : 1000)) << 16 | (straight ? 1024 : R(200, 4000)); M(q + 8*j + 4) = R(8, 64) * 32 << 16; }
        M(q + 16) = R(1, 16) << 16 | R(0, 255); M(q + 20) = R(0, 4) << 24 | R(0, 3) << 16 | R(0, 7) << 8 | R(0, 1) | R(0, 1) << 4;
        C(op[neu][what] << 24 | (what >= LOAD_SPRITE && what <= LOAD_RECT_R ? 47 : 23), what >= LOAD && what <= LOAD_RECT_R ? p : q);
    }
    C(0xe9000000, 0); C(neu ? 0xdf000000 : 0xb8000000, 0);
}
// the RDP's commands without the waits, a triangle as its corners: place, S and T. geo.c's are setup.v's short ones, of which S and T go twice as far without perspective
struct cmd { int op; uint32_t w[4]; float v[3][4]; int thin; };
static int cut(const uint32_t* w, int n, struct cmd* o) {
    int m = 0, twice = 1; float top = 0, bottom = 0;
    for (int i = 0; i < n; ) {
        const int op = w[i] >> 24 & 63, near = (w[i] >> 24 & 0xc8) == 0x88; int l = near ? 16 : op == 10 ? 24 : len[op]; struct cmd* c = o + m; const uint32_t* u = w + i; i += l; if (op == 0 || op >= 0x26 && op <= 0x28) continue;
        memset(c, 0, sizeof *c); c->op = near ? 10 : op; if (op == 0x2d) { top = (u[0] & 0xfff) * .25f; bottom = (u[1] & 0xfff) * .25f; } if (op == 0x2f) twice = u[0] & 0x80000 ? 1 : 2;
        if (near) for (int k = 0; k < 3; k++) { c->v[k][0] = (int16_t)(u[1 + k] >> 16) * .25f; c->v[k][1] = (int16_t)u[1 + k] * .25f; c->v[k][2] = (int16_t)(u[7 + k] >> 16) / twice; c->v[k][3] = (int16_t)u[7 + k] / twice; }
        else if (op == 10) {
            #define Y(x) (((int)((x) << 18) >> 18) * .25)
            #define X(k) ((int)u[k] / 65536.)
            #define A(k, s) ((int)((u[8 + (k)] >> (s) & 0xffff) << 16 | (u[12 + (k)] >> (s) & 0xffff)) / 65536.)
            const double yl = Y(u[0]), ym = Y(u[1] >> 16), yh = Y(u[1]), y0 = (int)(yh + 4096) - 4096, p[3][2] = { { X(4) + X(5) * (yh - y0), yh }, { X(2), ym }, { X(4) + X(5) * (yl - y0), yl } };
            #define BIG(x, y) ((x) > (y) || (x) < -(y))
            c->thin = ym > yh && ym - yh < 3 || yl > ym && yl - ym < 3 || BIG(X(5), 6) || ym > yh && BIG(X(7), 6) || yl > ym && BIG(X(3), 6) || BIG(A(2, 16), 300) || BIG(A(2, 0), 300);
            for (int k = 0; k < 3; k++) { const double y = p[k][1] - y0, x = p[k][0] - X(4) - X(5) * y; c->v[k][0] = p[k][0]; c->v[k][1] = p[k][1]; c->v[k][2] = A(0, 16) + A(8, 16) * y + A(2, 16) * x; c->v[k][3] = A(0, 0) + A(8, 0) * y + A(2, 0) * x; }
            if (yl <= top || yh >= bottom || yh == yl) continue;                 // what geo.c leaves out
        } else { memcpy(c->w, u, l * 4); c->w[0] |= 0xc0000000; }
        m++;
    }
    return m;
}
static int differ(const struct cmd* a, const struct cmd* b) {
    if (a->op != b->op) return 1; if (a->op != 10) return memcmp(a->w, b->w, a->op == 0x29 ? 4 : 16);
    for (int i = 0; i < 3 && !a->thin; i++) { int ok = 0; for (int j = 0; j < 3; j++) { int near = 1; for (int k = 0; k < 4; k++) { float d = a->v[i][k] - b->v[j][k], may = k < 2 ? .3f : 16; if (d > may || d < -may) near = 0; } ok |= near; } if (!ok) return 1; } return 0;
}
// SELECT_DL and the status: eight parts a list, each passed over if the status says so, or gone on with for good; a fill colour in each says which were done
static void make_choices(int k) {
    uint32_t pc = 0x1000, seed = k * 977 + 5;
    for (int i = 0; i < 8; i++) {
        const uint32_t sub = 0x3000 + i * 0x40, mask = R(0, 2) ? 0xffffffff : R(0, 1) ? 0xff : 0xf0f0, flag = R(0, 2) * 0x11; const int id = R(0, 3), stay = i == 7 && R(0, 1);
        M(sub) = 0xf7000000; M(sub + 4) = 0x1000 + i; M(sub + 8) = neu ? 0xdf000000 : 0xb8000000; M(sub + 12) = 0;
        if (!R(0, 3)) { M(pc) = neu ? 0xdb080000 | id * 4 : 0xbc000008 | id * 4 << 8; M(pc + 4) = R(0, 2) * 0x11; pc += 8; }
        M(pc) = 0xe4000000 | id * 4 << 16 | (sub & 0xffff); M(pc + 4) = flag & mask; M(pc + 8) = (neu ? 0x04000000 : 0xb0000000) | stay << 16 | sub >> 16; M(pc + 12) = mask; M(pc + 16) = 0xf7000000; M(pc + 20) = 0x2000 + i; pc += 24;
    }
    M(pc) = 0xe9000000; M(pc + 4) = 0; M(pc + 8) = neu ? 0xdf000000 : 0xb8000000; M(pc + 12) = 0;
}
int main(int c, char** v) {
    static uint32_t A[1 << 20], B[1 << 20], out[1 << 20]; int cases = 3000, bad = 0, none = 0; ram = mmap(0, 1 << 25, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); mprotect(ram, 1 << 24, PROT_READ | PROT_WRITE);
#ifdef REAL
    if (c < 6) return 2; begin(v); cases = atoi(v[4]);
#endif
    uint32_t sum = 0;
    for (int k = 0; k < cases; k++) {
        make(k); geo_kind = neu ? 4 : 5; int n = clean(B, out, geo_list(ram, 0x1000, out, 1 << 20));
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
    printf("%s  %d backgrounds%s, %d wrong\n", bad ? "FAIL" : "PASS", cases, cases == 3000 ? "" : ", word for word", bad); int all = !!bad; bad = 0; sum = 0;
    for (int k = 0; k < cases; k++) {
        make_sprites(k); int n = geo_list(ram, 0x1000, out, 1 << 20);
#ifdef REAL
        static struct cmd a[100], b[100]; real(0x1000); int p = cut(got, ng, a), q = cut(out, n, b), at = 0; while (at < p && at < q && !differ(a + at, b + at)) at++;
        if (at < p || at < q) { if (bad++ < 9) printf("sprites %d: %d commands for %d, the same up to %d\n", k, q, p, at); }
#endif
        for (int i = 0; i < n; i++) sum = (sum << 5 | sum >> 27) ^ out[i] * 0x9e3779b1u;
        if (k % 100 == 99) {
#ifdef REAL
            if (k < 3000) fprintf(stderr, "0x%08x,%s", sum, k % 1000 == 999 ? "\n" : " ");
#else
            if (sum != want_sprites[k / 100]) { printf("  sprites %d to %d are not what the game's program makes\n", k - 99, k); bad++; }
#endif
            sum = 0;
        }
    }
    printf("%s  %d lists of sprites, %d wrong\n", bad ? "FAIL" : "PASS", cases, bad); all |= !!bad; bad = 0; sum = 0;
    for (int k = 0; k < 400; k++) {
        make_choices(k); int n = geo_list(ram, 0x1000, out, 1 << 20); uint32_t way = 0, theirs = 0; for (int i = 0; i < n; i += 2) if (out[i] >> 24 == 0xf7) way = way * 31 + out[i + 1];
#ifdef REAL
        real(0x1000); for (int i = 0; i < ng; i += 2) if (got[i] >> 24 == 0xf7) theirs = theirs * 31 + got[i + 1]; bad += way != theirs;
#endif
        sum = sum * 33 + way;
    }
#ifdef REAL
    fprintf(stderr, "choices 0x%08x\n", sum);
#else
    bad = sum != want_choices;
#endif
    printf("%s  400 lists with parts that are passed over, %d wrong\n", bad ? "FAIL" : "PASS", bad); return all | !!bad;
}

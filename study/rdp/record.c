/* SPDX-License-Identifier: GPL-3.0-or-later
   record ROM GAME.csv SECONDS KEYS: runs a game with no picture, its own microcode on an emulated RSP,
   and gathers what the RDP is handed until each full sync. GAME.csv gets a line of counts for a frame;
   the three heaviest frames, their commands and the memory before them, go to GAME.csv0.rdp to 2.
   KEYS: 0 none, 1 buttons and the stick, 2 the A button held too. Made from a cartridge: keep them out
   of the repository.
   In a directory with mupen64plus-core and mupen64plus-rsp-cxd4, both built:
     gcc -O2 -w -rdynamic -Imupen64plus-core/src -Imupen64plus-core/src/api -I. record.c \
       $(find mupen64plus-core/projects/unix/_obj -name '*.o') -o record $(sdl2-config --libs) -lpng -lz -lm -ldl -lpthread
   With the CPU's traffic too, the core having the calls of ../profile/: add -DTRACE -I../profile cpu_trace.c, leave
   the core's own prof.o out. The frames of the study were made with COP=1, 60 seconds and KEYS 1. */
#include <stdio.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <dlfcn.h>
#define M64P_CORE_PROTOTYPES 1
#include "m64p_types.h"
#include "m64p_plugin.h"
#include "m64p_common.h"
#include "m64p_frontend.h"
#include "m64p_config.h"
#define EX __attribute__((visibility("default")))
extern m64p_error CoreStartup(int,const char*,const char*,void*,ptr_DebugCallback,void*,ptr_StateCallback);
static FILE* out; static int vis, maxvi, mode;
static GFX_INFO g; static struct { unsigned dl, vtx, tri, mtx, cmd, unk, tex, clip, lit; double p1, p2, pf, pc, pz; } f; static char uc[80]; static int kind;
#include <time.h>
static double now(void) { struct timespec t; clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t); return t.tv_sec + t.tv_nsec * 1e-9; }

#define R32(a) (*(uint32_t*)(g.RDRAM + ((a) & 0x7ffffc)))
/* the real microcode runs; what it hands the RDP is gathered until a full sync, with the memory as it was at the start */
static uint32_t cmd[1 << 20]; static unsigned nc, pc_; static uint8_t* mem0; static const char* tag; static int lastv, nframe;
static struct best { double cost; int vi; uint8_t* d; uint32_t* c; unsigned n; char s[200]; } bs[3];
static const unsigned char len[64] = { 1,1,1,1,1,1,1,1, 4,6,12,14,12,14,20,22, 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1, 1,1,1,1,2,2,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1 };
static double px1, px2, pf, pcp, pz, pr, spans, ntri, nrect, tmem, tb; 
#ifdef TRACE
void trace_frame(int), trace_field(int), trace_save(const char*);
#endif
static int cyc, zc, zu, rdim, sx0, sy0, sx1, sy1, tsz; static unsigned cw, texw;
static void area(double p, int lines) { if (cyc == 3) pf += p; else if (cyc == 2) pcp += p; else { if (cyc) px2 += p; else px1 += p; if (zc || zu) pz += p; if (rdim) pr += p; } spans += lines; }
static void one_(uint32_t* w) {
    unsigned op = w[0] >> 24 & 63;
    if (op >= 8 && op < 16) {
        ntri++; int yl = (int)(w[0] << 18) >> 18, ym = (int)(w[1] << 2) >> 18, yh = (int)(w[1] << 18) >> 18;
        double xl = (int)w[2] / 65536., dl = (int)w[3] / 65536., xh = (int)w[4] / 65536., dh = (int)w[5] / 65536., xm = (int)w[6] / 65536., dm = (int)w[7] / 65536., a = 0; int n = 0;
        int y0 = yh >> 2, y1 = yl >> 2; for (int y = y0 < sy0 ? sy0 : y0; y <= y1 && y < sy1; y++) {
            double c = y + .5; if (c < yh / 4. || c > yl / 4.) c = c < yh / 4. ? yh / 4. : yl / 4.;
            double h = xh + dh * (c - (yh >> 2)), o = c < ym / 4. ? xm + dm * (c - (yh >> 2)) : xl + dl * (c - ym / 4.), l = fmin(h, o), r = fmax(h, o); if (l < sx0) l = sx0; if (r > sx1) r = sx1; if (r > l) a += r - l; n++; }
        area(a, n);
    } else if (op == 0x36 || op == 0x24 || op == 0x25) {
        nrect++; double x1 = (w[0] >> 12 & 4095) / 4., y1 = (w[0] & 4095) / 4., x0 = (w[1] >> 12 & 4095) / 4., y0 = (w[1] & 4095) / 4.; if (cyc >= 2) { x1++; y1++; }
        x0 = fmax(x0, sx0); x1 = fmin(x1, sx1); y0 = fmax(y0, sy0); y1 = fmin(y1, sy1); if (x1 > x0 && y1 > y0) area((x1 - x0) * (y1 - y0), y1 - y0);
    } else if (op == 0x2f) { cyc = w[0] >> 20 & 3; zc = w[1] >> 4 & 1; zu = w[1] >> 5 & 1; rdim = w[1] >> 6 & 1; }
    else if (op == 0x2d) { sx0 = (w[0] >> 12 & 4095) / 4; sy0 = (w[0] & 4095) / 4; sx1 = (w[1] >> 12 & 4095) / 4; sy1 = (w[1] & 4095) / 4; }
    else if (op == 0x3f) cw = (w[0] >> 19 & 3) << 16 | ((w[0] & 1023) + 1);
    else if (op == 0x3d) texw = w[0] >> 19 & 3;
    else if (op == 0x33) { tmem++; tb += ((w[1] >> 12 & 4095) + 1) * (texw == 3 ? 4 : texw == 2 ? 2 : 1); }
    else if (op == 0x34) { tmem++; double t = ((w[1] >> 14 & 1023) - (w[0] >> 14 & 1023) + 1.) * ((w[1] >> 2 & 1023) - (w[0] >> 2 & 1023) + 1.); tb += t * (texw == 3 ? 4 : texw == 2 ? 2 : 1); }
}
static void frame(void) {
    double cost = px1 + 2 * px2 + (pf + pcp) / 4 + pz + spans * 8;
    char s[200]; snprintf(s, 200, "%d,%d,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%u,%x", vis, vis - lastv, px1, px2, pf, pcp, pz, pr, spans, ntri, nrect, tmem, tb, nc, cw);
    fprintf(out, "%s\n", s); nframe++; lastv = vis;
    int lo = 0, k; for (k = 0; k < 3; k++) { if (bs[k].d && vis - bs[k].vi < 400) { lo = k; break; } if (bs[k].cost < bs[lo].cost) lo = k; }
    if (vis > 300 && cost > bs[lo].cost) { struct best* b = &bs[lo]; if (!b->d) { b->d = malloc(1 << 23); b->c = malloc(sizeof cmd); } uint8_t* t = b->d; b->d = mem0; mem0 = t; memcpy(b->c, cmd, nc * 4); b->n = nc; b->cost = cost; b->vi = vis; strcpy(b->s, s);
#ifdef TRACE
        trace_frame(lo);
#endif
    }
    px1 = px2 = pf = pcp = pz = pr = spans = ntri = nrect = tmem = tb = 0;
}
static void rdpl(void) {
    uint32_t a = *g.DPC_CURRENT_REG, e = *g.DPC_END_REG; int x = *g.DPC_STATUS_REG & 1;
    if (!mem0) mem0 = malloc(1 << 23); if (!nc && e > a) memcpy(mem0, g.RDRAM, 1 << 23);
    for (; a < e && nc < sizeof cmd / 4 - 2; a += 4) cmd[nc++] = x ? *(uint32_t*)(g.DMEM + (a & 0xffc)) : R32(a);
    *g.DPC_START_REG = *g.DPC_CURRENT_REG = *g.DPC_END_REG;
    while (pc_ + 2 <= nc) { unsigned op = cmd[pc_] >> 24 & 63, n = len[op] * 2; if (pc_ + n > nc) break; one_(cmd + pc_); pc_ += n;
        if (op == 0x29) { unsigned left = nc - pc_; nc = pc_; frame(); memmove(cmd, cmd + pc_, left * 4); nc = left; pc_ = 0; *g.MI_INTR_REG |= 0x20; g.CheckInterrupts(); } }
}
static void saves(void) {
    for (int i = 0; i < 3; i++) if (bs[i].d) { char n[200]; snprintf(n, 200, "%s%d.rdp", tag, i); FILE* p = fopen(n, "wb"); uint32_t h[2] = { bs[i].n, 0 }; fwrite(h, 4, 2, p); fwrite(bs[i].c, 4, bs[i].n, p); fwrite(bs[i].d, 1, 1 << 23, p); fclose(p); fprintf(stderr, "frame %d: %s\n", i, bs[i].s); }
}
static void vi(void) {
#ifdef TRACE
    trace_field(vis); if (vis + 1 >= maxvi) trace_save(tag);
#endif
    if (++vis >= maxvi) { fclose(out); saves(); fprintf(stderr, "%d frames in %d fields\n", nframe, vis); fflush(stderr); _Exit(0); } }
static CONTROL* ct;
static void ctl(CONTROL_INFO i) { ct = i.Controls; ct[0].Present = 1; ct[0].Plugin = PLUGIN_NONE; }
static void keys(int c, BUTTONS* k) {
    k->Value = 0; if (c || !mode) return;
    int t = vis % 120;
    if (t < 6 && (vis < 2400 || vis % 1200 > 1100)) k->START_BUTTON = 1;
    if (t >= 60 && t < 66) k->A_BUTTON = 1;
    if (vis > 2400) { k->Y_AXIS = 70; k->X_AXIS = (vis / 180) % 3 * 35 - 35; if (mode == 2) k->A_BUTTON = 1; }
}
static void nop(void) {}
static int one(void) { return 1; }
static int ig(GFX_INFO i) { g = i; return 1; }
static int ia(AUDIO_INFO i) { return 1; }
static void n2(int a, int b) {} static void n1(int a) {} static void rs(void* d, int* w, int* h, int f) { *w = *h = 0; }
static void cb(void (*c)(int)) {} static void cc(int a, unsigned char* b) {} static int lv(void) { return 0; } static const char* vs(void) { return ""; }
static void dbg(void* c, int l, const char* m) { if (l <= M64MSG_WARNING) fprintf(stderr, "%s: %s\n", (char*)c, m); }
/* the core loads plugins from a library's symbols: this program stands in for three of them */
#include "plugin/plugin.h"
static void install(void* h) {
    plugin_connect(M64PLUGIN_GFX, 0); gfx.initiateGFX = ig; gfx.processRDPList = rdpl; gfx.updateScreen = vi;
    plugin_connect(M64PLUGIN_AUDIO, 0); plugin_connect(M64PLUGIN_INPUT, 0); input.initiateControllers = ctl; input.getKeys = keys;
    int e = plugin_connect(M64PLUGIN_RSP, h); 
    for (int t = 1; t <= 4; t++) { int k = t == 1 ? M64PLUGIN_GFX : t == 2 ? M64PLUGIN_AUDIO : t == 3 ? M64PLUGIN_INPUT : M64PLUGIN_RSP; int s = plugin_start(k); if (e || s) fprintf(stderr, "plugin %d: %d %d\n", k, e, s); }
}
int main(int n, char** v) {
    out = fopen(v[2], "w"); maxvi = atoi(v[3]) * 60; tag = v[2]; mode = atoi(v[4]);
    fprintf(out, "vi,fields,p1,p2,pfill,pcopy,pz,pread,lines,tri,rect,loads,loadbytes,words,image\n");
    char d[300]; snprintf(d, 300, "%s.cfg", v[2]); 
    #define T(x) do { m64p_error e = x; if (e) { fprintf(stderr, #x " %d\n", e); return 1; } } while (0)
    T(CoreStartup(0x020001, d, "mupen64plus-core/data", (void*)"core", dbg, 0, 0));
    m64p_handle h; ConfigOpenSection("Core", &h); int i = 0; ConfigSetParameter(h, "R4300Emulator", M64TYPE_INT, &i);
    i = getenv("COP") ? atoi(getenv("COP")) : 0; ConfigSetParameter(h, "CountPerOp", M64TYPE_INT, &i); i = 0; ConfigSetParameter(h, "OnScreenDisplay", M64TYPE_BOOL, &i); ConfigSetParameter(h, "RandomizeInterrupt", M64TYPE_BOOL, &i);
    ConfigSetParameter(h, "SaveSRAMPath", M64TYPE_STRING, d);
    FILE* r = fopen(v[1], "rb"); fseek(r, 0, 2); long z = ftell(r); rewind(r); void* b = malloc(z); if (fread(b, 1, z, r) != z) return 1;
    T(CoreDoCommand(M64CMD_ROM_OPEN, z, b));
    void* rsp = dlopen("rsp-cxd4/projects/unix/mupen64plus-rsp-cxd4-sse2.so", RTLD_NOW); if (!rsp) { puts(dlerror()); return 1; }
    m64p_error (*ps)(void*, void*, void*) = dlsym(rsp, "PluginStartup"); void* core = dlopen(0, RTLD_NOW);
    T(ps(core, (void*)"rsp", dbg));
    install(rsp);
    int sp = 0; CoreDoCommand(M64CMD_CORE_STATE_SET, M64CORE_SPEED_LIMITER, &sp);
    T(CoreDoCommand(M64CMD_EXECUTE, 0, 0));
    return 0;
}

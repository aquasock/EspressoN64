// SPDX-License-Identifier: GPL-2.0-or-later
// A Nintendo 64 display list done by a CPU instead of the RSP: matrices, vertices, lighting, clipping, culling
// and the RDP's triangle commands with their edges and slopes. Written for this measurement.
#include "geo.h"
#include "s2d.h"
#include <string.h>
struct geo_count geo_n; int (*geo_program)(uint32_t text, uint32_t data); int geo_kind, geo_nolight, geo_near = 1, geo_byw, geo_early, geo_204, geo_106, geo_five, geo_points, geo_rare; uint32_t geo_missed[8]; void (*geo_draw)(const float *, const float *, const float *);
#ifdef COUNT
#define N(x) x
#else
#define N(x)
#endif
typedef struct { float x, y, z, w, sx, sy, sz, iw, s, t, r, g, b, a; uint32_t clip; } V;
static V vb[80];
static float P[4][4], M[16][4][4], C[4][4], vs[3], vt[3], ld[16][3], lc[16][3], ln[16][3], ts, tt, fm, fo;     // fm, fo: how fog goes with depth
static float look[2][3], ll[2][3];      // which ways a reflection's texture goes, S and T, and both in the model's space
static int sp, dirty /* 1: C, 2: ln and ll */, nl, texon, tile; static const V *flat;      /* the header's level and tile; whose colour all of a triangle has */ static uint32_t seg[16], mode, omh, oml, colours; static float sc[4];
static uint32_t rare_m, rare_v, rare_t, half2; static int rare_n, rare_k; static uint16_t rare_s[40];       // Rare's own program, see there
static uint8_t *R; static uint32_t *o, *oe, *o0; uint32_t geo_image[4], *geo_mark = (uint32_t *)~(uintptr_t)3, *(*geo_send)(uint32_t *); void (*geo_poll)(uint32_t *);
// BIG: the memory as the console has it, a word's high byte first. 2: with the A25's DSP instructions, SWAP8 and SWAP16
#if BIG == 2
#include "a25.h"
#endif
#ifndef BIG
#define BE(v) (v)
#else
static inline uint32_t BE(uint32_t v) {
#if BIG == 2
    A25_BSWAP32(v); return v;
#else
    v = v >> 16 | v << 16; return (v >> 8 & 0xff00ff) | (v & 0xff00ff) << 8;
#endif
}
#endif
#define W(a) BE(*(const uint32_t *)(R + ((a) & 0x7ffffc)))
static inline uint32_t phys(uint32_t a) { return (seg[(a >> 24) & 15] + (a & 0xffffff)) & 0x7fffff; }
static inline void emit(uint32_t v) { *o++ = BE(v); if (o == oe) o = o0; N(geo_n.words++); }
static void mul(float d[4][4], float a[4][4], float b[4][4]) {
    float t[4][4]; for (int i = 0; i < 4; i++) for (int j = 0; j < 4; j++) t[i][j] = a[i][0]*b[0][j] + a[i][1]*b[1][j] + a[i][2]*b[2][j] + a[i][3]*b[3][j];
    memcpy(d, t, 64);
}
static void loadm(float m[4][4], uint32_t p) {
    for (int i = 0; i < 4; i++) for (int j = 0; j < 4; j += 2) {
        uint32_t h = W(p + i*8 + j*2), l = W(p + 32 + i*8 + j*2);
        m[i][j] = (int32_t)((h & 0xffff0000) | l >> 16) * (1.f/65536); m[i][j+1] = (int32_t)(h << 16 | (l & 0xffff)) * (1.f/65536);
    }
}
static void matrix(uint32_t p, int proj, int load, int push) {
    float m[4][4]; loadm(m, p);
    if (proj) { if (load) memcpy(P, m, 64); else mul(P, m, P); }
    else { if (push && sp < 15) { memcpy(M[sp+1], M[sp], 64); sp++; } if (load) memcpy(M[sp], m, 64); else mul(M[sp], m, M[sp]); }
    dirty = 3;
}
static float rsqrt(float x) { union { float f; int32_t i; } u = { x }; u.i = 0x5f375a86 - (u.i >> 1); u.f *= 1.5f - .5f*x*u.f*u.f; u.f *= 1.5f - .5f*x*u.f*u.f; return u.f; }
static void inward(float d[3], const float *w) {        // a direction into the model's space, to spare every normal a matrix
    float v[3]; for (int k = 0; k < 3; k++) v[k] = M[sp][k][0]*w[0] + M[sp][k][1]*w[1] + M[sp][k][2]*w[2];
    float q = v[0]*v[0] + v[1]*v[1] + v[2]*v[2]; q = q > 0 ? rsqrt(q) * (1.f/128) : 0; for (int k = 0; k < 3; k++) d[k] = v[k]*q;
}
static void update(void) {
    if (geo_rare) { memcpy(C, M[sp], 64); dirty = 0; return; }
    if (dirty & 1) mul(C, M[sp], P);
    for (int i = 0; i < nl; i++) inward(ln[i], ld[i]);
    inward(ll[0], look[0]); inward(ll[1], look[1]); dirty = 0;
}
static inline void project(V *v) {
    float iw = 1.f / v->w; v->iw = iw; v->sx = vt[0] + v->x*iw*vs[0]; v->sy = vt[1] - v->y*iw*vs[1]; v->sz = vt[2] + v->z*iw*vs[2];
}
// lights that stand somewhere. Acclaim's (geo_points 1): eight, in the space of the corners on their way to the screen; what they give falls off
// evenly with the sum of the three distances, and the alpha has it too. Conker's (2, and with normals 3): in that space moved and scaled by
// bent's numbers, each corner's own colour times what all of them give it
static struct { int x, y, z, reach, slope, c[4]; } lamp[8]; static int lamps;
static struct { float x[4], reach; } spot[16]; static uint16_t bent[24]; static int8_t normal[256];
static inline float whole(float f) { f = f < -32768 ? -32768 : f > 32767 ? 32767 : f; return (int)(f + 32768) - 32768; }      // as the RSP has it: the part before the point
static void dark(void) {                                // as the programs start
    static const uint16_t b[24] = { 0, 0, 0xffff, 0, 0, 0, 0xffff, 0, 0x9598, 0x7760, 0x028d, 0, 0x9598, 0x7760, 0x028d, 0, 0, 0, 0xc9, 0, 0, 0, 0xc9, 0 };
    memset(lamp, 0, sizeof lamp); lamps = 0; memset(spot, 0, sizeof spot); memcpy(bent, b, sizeof b); memset(normal, 0, sizeof normal);
}
static void lamp_load(int i, uint32_t p) {
    const uint32_t a = W(p), b = W(p+4), c = W(p+8), d = W(p+12); if ((unsigned)i > 7) return;
    lamp[i].x = (int16_t)(a >> 16); lamp[i].y = (int16_t)a; lamp[i].z = (int16_t)(b >> 16); lamp[i].reach = (int16_t)c; lamp[i].slope = (int16_t)(d >> 16);
    lamp[i].c[0] = b >> 8 & 255; lamp[i].c[1] = b & 255; lamp[i].c[2] = c >> 24; lamp[i].c[3] = c >> 16 & 255;
    lamps &= ~(1 << i); if (lamp[i].reach > 0 && lamp[i].slope) lamps |= 1 << i;
}
static inline int far(int a, int b) { a -= b; if (a < 0) a = -a; return a > 32767 ? 32767 : a; }
static void lamp_light(V *v) {
    const int x = whole(v->x), y = whole(v->y), z = whole(v->z);
    for (int i = 0; lamps >> i; i++) if (lamps >> i & 1) {
        int d = far(x, lamp[i].x) + far(y, lamp[i].y) + far(z, lamp[i].z); if (d >= lamp[i].reach) continue;
        float f = ((lamp[i].reach - d) * lamp[i].slope & 0xffff) * (1.f/65536); v->r += f*lamp[i].c[0]; v->g += f*lamp[i].c[1]; v->b += f*lamp[i].c[2]; v->a += f*lamp[i].c[3];
    }
    if (v->r > 255) v->r = 255; if (v->g > 255) v->g = 255; if (v->b > 255) v->b = 255; if (v->a > 255) v->a = 255;
}
static void spot_light(V *v, const float *n, float out[3]) {
    float r = lc[nl][0], g = lc[nl][1], b = lc[nl][2], at[4]; int i = nl - 1;
    const float c[4] = { v->x, v->y, v->z, v->w }; for (int k = 0; k < 4; k++) at[k] = bent[k] | bent[8+k] ? whole((whole(c[k] + (int16_t)bent[16+k]) + (c[k] - whole(c[k]))) * ((int16_t)bent[k] + bent[8+k]*(1.f/65536))) : 0;
    if (geo_points == 3 && i >= 0) { float d = n[0]*ln[i][0] + n[1]*ln[i][1] + n[2]*ln[i][2]; if (d > 0 && d < 1) { r += d*lc[i][0]; g += d*lc[i][1]; b += d*lc[i][2]; } }      // the last one is far away, and without normals left out; over 1 it gives nothing, the program's own slip
    while (--i >= 0) {
        float q = 0, f; if (!spot[i].reach) continue; for (int k = 0; k < 4; k++) { float e = at[k] - spot[i].x[k]; q += e*e; }
        f = spot[i].reach >= q ? 1 : spot[i].reach / q;
        if (geo_points == 3 && mode & 0x400000) { float d = n[0]*ln[i][0] + n[1]*ln[i][1] + n[2]*ln[i][2]; if (d <= 0) continue; f *= d > 1 ? 1 : d; }
        r += f*lc[i][0]; g += f*lc[i][1]; b += f*lc[i][2];
    }
    out[0] = r > 255.99f ? 255.99f : r; out[1] = g > 255.99f ? 255.99f : g; out[2] = b > 255.99f ? 255.99f : b;
}
// a corner that has its place before the camera: what it is outside of, where it is on the screen, and the fog
static inline void placed(V *v, int fog) {
    float w = v->w; v->clip = (v->x < -w) | (v->x > w) << 1 | (v->y < -w) << 2 | (v->y > w) << 3 | (w < .01f || geo_near && v->z < -w) << 4 | (v->z > w) << 5
        | (v->x < -2*w || v->x > 2*w || v->y < -2*w || v->y > 2*w) << 6;
    if (w >= .01f) project(v);
    // behind the camera too, where the N64's program takes 1/w for very large: the clipping goes on from this corner's fog
    if (fog) { float f = v->z*(w >= .01f ? v->iw : 32768.f)*fm + fo; v->a = f < 0 ? 0 : f > 255 ? 255 : f; }
}
static void vertices(uint32_t p, int n, int at) {
    if (dirty) update();
    const int light = geo_kind == 2 ? mode & 0x20000 : mode & 0x20000, gen = mode & 0x40000, fog = mode & 0x10000;
    N(geo_n.vtx += n);
    for (V *v = vb + at; n > 0 && v < vb + 80; n--, v++, p += geo_kind == 3 ? 12 : 16) {
        uint32_t a = W(p), b = W(p+4), t = W(p+8), c = geo_kind == 3 ? W(colours + (b & 0xff)) : W(p+12);
        float x = (int16_t)(a >> 16), y = (int16_t)a, z = (int16_t)(b >> 16);
        v->x = x*C[0][0] + y*C[1][0] + z*C[2][0] + C[3][0]; v->y = x*C[0][1] + y*C[1][1] + z*C[2][1] + C[3][1];
        v->z = x*C[0][2] + y*C[1][2] + z*C[2][2] + C[3][2]; v->w = x*C[0][3] + y*C[1][3] + z*C[2][3] + C[3][3];
        v->s = (int16_t)(t >> 16)*ts; v->t = (int16_t)t*tt; v->a = c & 255;
        if (light && !geo_nolight) {
            float nx = (int8_t)(c >> 24), ny = (int8_t)(c >> 16), nz = (int8_t)(c >> 8), r = lc[nl][0], g = lc[nl][1], bl = lc[nl][2]; N(geo_n.lit++);
            if (geo_points > 1) {
                if (geo_points == 3) { nx = normal[2*(v - vb)]; ny = normal[2*(v - vb) + 1]; nz = (int8_t)b; }
                r = c >> 24; g = c >> 16 & 255; bl = c >> 8 & 255; if (!(b & 0x8000)) { const float n[3] = { nx, ny, nz }; float f[3]; spot_light(v, n, f); r *= f[0]*(1.f/256); g *= f[1]*(1.f/256); bl *= f[2]*(1.f/256); }
            } else for (int i = 0; i < nl; i++) { float d = nx*ln[i][0] + ny*ln[i][1] + nz*ln[i][2]; if (d > 0) { if (d > 1) d = 1; r += d*lc[i][0]; g += d*lc[i][1]; bl += d*lc[i][2]; } }
            v->r = r > 255 ? 255 : r; v->g = g > 255 ? 255 : g; v->b = bl > 255 ? 255 : bl;
            if (gen) {
                float x = nx*ll[0][0] + ny*ll[0][1] + nz*ll[0][2], y = nx*ll[1][0] + ny*ll[1][1] + nz*ll[1][2]; x = x < -1 ? -1 : x > 1 ? 1 : x; y = y < -1 ? -1 : y > 1 ? 1 : y;
                if (mode & 0x80000) {                        // the programs' own stand-in for an arc cosine, the older ones' another
                    const float p = geo_kind == 2 ? .53769f : .68057f, q = geo_kind == 2 ? 1.84921f : 1.45350f; x *= 127.f/256; y *= 127.f/256;
                    x = .5f + (geo_204 ? .5f : x)*p + q*x*x*x; y = .5f + (geo_204 ? .5f : y)*p + q*y*y*y; v->s = (x < 0 ? 0 : x > 1 ? 1 : x)*32767*ts; v->t = (y < 0 ? 0 : y > 1 ? 1 : y)*32767*tt;
                } else { v->s = (16384 + x*16256)*ts; v->t = (16384 + y*16256)*tt; }     // 127/128 is the RSP's one
            }
        } else { v->r = c >> 24; v->g = (c >> 16) & 255; v->b = (c >> 8) & 255; }
        if (lamps && mode & 0x80) lamp_light(v);
        placed(v, fog);
    }
}
static inline int32_t fx(float v) { v *= 65536.f; return v > 2.147e9f ? 0x7fffffff : v < -2.147e9f ? (int32_t)0x80000000 : (int32_t)v; }
static inline void pair(int32_t a, int32_t b, uint32_t *h, uint32_t *l) { *h = (a & 0xffff0000) | (uint32_t)b >> 16; *l = (uint32_t)a << 16 | (b & 0xffff); }
#ifdef COUNT
static double area(const V *a, const V *b, const V *c) {        // inside the scissor
    double p[12][2] = {{a->sx,a->sy},{b->sx,b->sy},{c->sx,c->sy}}, q[12][2]; int n = 3;
    for (int e = 0; e < 4; e++) { int m = 0, k = e & 1; double lim = sc[e], sg = e < 2 ? 1 : -1;
        for (int i = 0; i < n; i++) { double *u = p[i], *v = p[(i+1)%n], du = (u[k]-lim)*sg, dv = (v[k]-lim)*sg;
            if (du >= 0) { q[m][0] = u[0]; q[m++][1] = u[1]; }
            if ((du >= 0) != (dv >= 0)) { double t = du/(du-dv); q[m][0] = u[0]+(v[0]-u[0])*t; q[m++][1] = u[1]+(v[1]-u[1])*t; } }
        n = m; memcpy(p, q, sizeof p); }
    double s = 0; for (int i = 0; i < n; i++) { int j = (i+1)%n; s += p[i][0]*p[j][1] - p[j][0]*p[i][1]; } return (s < 0 ? -s : s) / 2;
}
static void pixels(double a) { int c = omh >> 20 & 3; if (c == 0) geo_n.px1 += a; else if (c == 1) geo_n.px2 += a; else if (c == 2) geo_n.pxcopy += a; else geo_n.pxfill += a; }
#endif
// the games' changes of some of the modes' bits, as the RDP takes them: all 56 at once
static void modes(int high, int at, int len, uint32_t v) {
    if (at < 0 || at > 31) return; uint32_t m = (len > 31 ? ~0u : (1u << len) - 1) << at; if (high) omh = (omh & ~m) | (v & m); else oml = (oml & ~m) | (v & m);
    emit(0xef000000 | (omh & 0xffffff)); emit(oml);
}
static void setup(const V *a, const V *b, const V *c) {
    const V *t;
    if (a->sy > b->sy) { t = a; a = b; b = t; } if (b->sy > c->sy) { t = b; b = c; c = t; } if (a->sy > b->sy) { t = a; a = b; b = t; }
    float hx = c->sx - a->sx, hy = c->sy - a->sy, mx = b->sx - a->sx, my = b->sy - a->sy, lx = c->sx - b->sx, ly = c->sy - b->sy;
    float d = hx*my - hy*mx; if (d == 0 || hy == 0) return;
    if (sc[3] <= a->sy || sc[1] >= c->sy) { N(geo_n.rejected++); return; }
#ifdef COUNT
    geo_n.drawn++; { double x = area(a, b, c); pixels(x); if (mode & 1) geo_n.pxz += x; } if (geo_draw) geo_draw(&a->sx, &b->sx, &c->sx);
#endif
#ifdef FABRIC       // the slopes are the FPGA's work: setup.v's short triangle
    { const V *q[3] = { a, b, c }; emit((uint32_t)(0x88 + (mode & 4) + texon*2 + (mode & 1)) << 24 | tile << 16);
      for (int i = 0; i < 3; i++) emit((uint32_t)((int)(q[i]->sx*4 + 65536) - 65536) << 16 | (((int)(q[i]->sy*4 + 65536) - 65536) & 0xffff));
      for (int i = 0; i < 3; i++) { const V *e = flat ? flat : q[i]; emit((uint32_t)(int)e->r << 24 | (uint32_t)(int)e->g << 16 | (uint32_t)(int)e->b << 8 | (uint32_t)(int)q[i]->a); }
      for (int i = 0; i < 3; i++) emit((uint32_t)(int)q[i]->s << 16 | ((int)q[i]->t & 0xffff));
      for (int i = 0; i < 3; i++) emit(q[i]->sz < 0 ? 0 : q[i]->sz > 32767 ? 32767 << 10 : (int)(q[i]->sz*1024));
      for (int i = 0; i < 3; i++) { union { float f; uint32_t u; } w = { q[i]->iw }; emit(w.u); } return; }
#endif
    const float id = 1.f/d, eh = hx/hy, em = my > 0 ? mx/my : 0, el = ly > 0 ? lx/ly : 0, y0 = (float)((int)(a->sy + 16384) - 16384), f = y0 - a->sy;
    const int z = mode & 1;
    emit((uint32_t)(0xcc + texon*2 + z) << 24 | (d < 0) << 23 | ((int)(c->sy*4) & 0x3fff)); emit(((int)(b->sy*4) & 0x3fff) << 16 | ((int)(a->sy*4) & 0x3fff));
    emit(fx(b->sx - ly*0)); emit(fx(el)); emit(fx(a->sx + f*eh)); emit(fx(eh)); emit(fx(a->sx + f*em)); emit(fx(em));
    int32_t v[8], dx[8], de[8], dy[8]; int n = 4;
#define A(i, va, vb_, vc) { float A0 = va, m = vb_ - A0, h = vc - A0, gx = (h*my - m*hy)*id, gy = (m*hx - h*mx)*id, ge = gy + gx*eh; v[i] = fx(A0 + f*ge); dx[i] = fx(gx); dy[i] = fx(gy); de[i] = fx(ge); }
    const V *ca = flat ? flat : a, *cb = flat ? flat : b, *cc = flat ? flat : c;
    A(0, ca->r, cb->r, cc->r) A(1, ca->g, cb->g, cc->g) A(2, ca->b, cb->b, cc->b) A(3, a->a, b->a, c->a)
    if (texon) { float k = a->iw; if (b->iw > k) k = b->iw; if (c->iw > k) k = c->iw; k = 1.f/k; const float wa = a->iw*k, wb = b->iw*k, wc = c->iw*k;
        A(4, a->s*wa, b->s*wb, c->s*wc) A(5, a->t*wa, b->t*wb, c->t*wc) A(6, wa*32767, wb*32767, wc*32767) v[7] = dx[7] = dy[7] = de[7] = 0; n = 8; }
    for (int i = 0; i < n; i += 4) { uint32_t w[16]; const int32_t *q[4] = { v, dx, de, dy };
        for (int k = 0; k < 4; k++) { int j = (k & 2)*4 + (k & 1)*2; pair(q[k][i], q[k][i+1], &w[j], &w[j+4]); pair(q[k][i+2], q[k][i+3], &w[j+1], &w[j+5]); }
        for (int k = 0; k < 16; k++) emit(w[k]); }
    if (z) { A(0, a->sz, b->sz, c->sz) emit(v[0]); emit(dx[0]); emit(de[0]); emit(dy[0]); }
}
static int clipto(V *p, int n, int plane) {
    V q[12]; int m = 0;
#define D(v) (plane == 0 ? (v).w - .01f : plane == 5 ? (v).z + (v).w : plane == 1 ? 2*(v).w + (v).x : plane == 2 ? 2*(v).w - (v).x : plane == 3 ? 2*(v).w + (v).y : 2*(v).w - (v).y)
    for (int i = 0; i < n; i++) { const V *u = p + i, *v = p + (i + 1 == n ? 0 : i + 1); float du = D(*u), dv = D(*v);
        if (du >= 0) q[m++] = *u;
        if ((du >= 0) != (dv >= 0)) { float t = du/(du-dv); const float *fu = &u->x, *fv = &v->x; float *fq = &q[m++].x; for (int k = 0; k < 14; k++) fq[k] = fu[k] + (fv[k]-fu[k])*t; } }
    memcpy(p, q, m*sizeof *p); return m;
}
static inline int facing(const V *a, const V *b, const V *c) {
    float s = (b->sx - a->sx)*(c->sy - a->sy) - (c->sx - a->sx)*(b->sy - a->sy);
    if (geo_rare) return !(mode & 0x2000 && (mode & 0x1000 ? s <= 0 : s >= 0));        // 1000 alone hides nothing: it says that the picture is mirrored
    const int back = geo_kind == 2 ? 0x400 : 0x2000, front = geo_kind == 2 ? 0x200 : 0x1000;
    return !((mode & back && s >= 0) || (mode & front && s <= 0));
}
static const V *both;                                  // whose colour the two halves of a shape of four corners have
static void tri(int i, int j, int k) {
#ifdef SEEN
    SEEN(i, j, k);
#endif
    if ((unsigned)i > 79 || (unsigned)j > 79 || (unsigned)k > 79) return;
    const V *a = vb + i, *b = vb + j, *c = vb + k; N(geo_n.tri++); flat = mode & (geo_kind == 2 ? 0x200000 : 0x200) || geo_five && !geo_kind ? 0 : both ? both : a;
    if (a->clip & b->clip & c->clip & 0x3f) { N(geo_n.rejected++); return; }
    if (!((a->clip | b->clip | c->clip) & 0x50)) { if (facing(a, b, c)) setup(a, b, c); else N(geo_n.culled++); return; }
    V p[12]; p[0] = *a; p[1] = *b; p[2] = *c; int n = 3; N(geo_n.clipped++);
    for (int e = 0; e < 5 + geo_near && n >= 3; e++) n = clipto(p, n, e);
    if (n < 3) return;
    for (int e = 0; e < n; e++) project(p + e);
    if (!facing(p, p+1, p+2)) { N(geo_n.culled++); return; }
    for (int e = 1; e + 1 < n; e++) setup(p, p+e, p+e+1);
}
static void viewport(uint32_t p) {
    uint32_t a = W(p), b = W(p+4), c = W(p+8), d = W(p+12);
    vs[0] = (int16_t)(a >> 16)*.25f; vs[1] = (int16_t)a*.25f; vs[2] = (int16_t)(b >> 16)*32.f; vt[0] = (int16_t)(c >> 16)*.25f; vt[1] = (int16_t)c*.25f; vt[2] = (int16_t)(d >> 16)*32.f;
}
static void light(int i, uint32_t p) {
    if ((unsigned)i > 15) return; uint32_t c = W(p), d = W(p+8);
    if (geo_points > 1) { uint32_t x = W(p+32), y = W(p+36); spot[i].x[0] = (int16_t)(x >> 16); spot[i].x[1] = (int16_t)x; spot[i].x[2] = (int16_t)(y >> 16); spot[i].x[3] = (int16_t)y; spot[i].reach = (W(p+12) >> 24)*2048; }
    lc[i][0] = c >> 24; lc[i][1] = (c >> 16) & 255; lc[i][2] = (c >> 8) & 255; ld[i][0] = (int8_t)(d >> 24); ld[i][1] = (int8_t)(d >> 16); ld[i][2] = (int8_t)(d >> 8); dirty |= 2;
}
// one light's colour, or the ambient one's behind them: the same word comes twice, 4 bytes apart
static void colour(uint32_t at, uint32_t size, uint32_t c) {
    uint32_t i = at / size; if (i > 15 || at % size) return; lc[i][0] = c >> 24; lc[i][1] = (c >> 16) & 255; lc[i][2] = (c >> 8) & 255;
}
static void lookat(int i, uint32_t p) { uint32_t d = W(p+8); look[i][0] = (int8_t)(d >> 24); look[i][1] = (int8_t)(d >> 16); look[i][2] = (int8_t)(d >> 8); dirty |= 2; }
// two entries of the product of the matrices written over, their whole parts or, 32 bytes on, their fractions: it stays until the next matrix
static void insert(uint32_t at, uint32_t v) {
    if (at > 60) return; float *c = &C[0][0] + (at & 28) / 2;
    for (int k = 0; k < 2; k++, v <<= 16) { uint32_t x = fx(c[k]); x = at & 32 ? (x & 0xffff0000) | v >> 16 : (v & 0xffff0000) | (x & 0xffff); c[k] = (int32_t)x * (1.f/65536); }
}
// the product given ready-made, 64 bytes or a quarter of them, in the matrices' own layout
static void ready(uint32_t at, uint32_t p, int n) { if (dirty) update(); for (int i = 0; i < n; i += 4) insert(at + i, W(p + i)); }
// a corner that is already loaded: its colour, its place in the texture, on the screen, or its depth
static void modify(unsigned i, int what, uint32_t x) {
    if (i > 79) return; V *v = vb + i;
    if (what == 0x10) { v->r = x >> 24; v->g = x >> 16 & 255; v->b = x >> 8 & 255; v->a = x & 255; } else if (what == 0x14) { v->s = (int16_t)(x >> 16); v->t = (int16_t)x; }
    else if (what == 0x18) { v->sx = (int16_t)(x >> 16)*.25f; v->sy = (int16_t)x*.25f; } else if (what == 0x1c) v->sz = (int32_t)x*(1.f/2048);
}
// a shape of four corners, cut where its diagonal is the less high one on the screen; without smooth shading all of it has the second one's colour
static void four(unsigned i, unsigned j, unsigned k, unsigned l) {
    if (i > 79 || j > 79 || k > 79 || l > 79) return; float p = vb[i].sy - vb[k].sy, q = vb[j].sy - vb[l].sy; if (p < 0) p = -p; if (q < 0) q = -q; both = vb + j;
    if (p > q) { tri(j, k, l); tri(i, j, l); } else if (geo_five) { tri(i, k, l); tri(i, j, k); } else { tri(i, j, k); tri(i, k, l); }
    both = 0;
}
// nearer than this? Then the list goes on elsewhere. Zelda's program looks at W, the others at the screen's depth
static int nearer(unsigned i, uint32_t x) { return i < 80 && (geo_byw ? (int)vb[i].w < (int32_t)x : (int32_t)(vb[i].sz*2048) < (int32_t)x); }
// a command that is passed over and would show: the program, the command and its index, kept once each, and the newest drawn as
// five digits into the corner of the next 150 pictures, as nothing else could say so while a game runs
static int note; static uint32_t newest;
void geo_tell(uint32_t x) { newest = x; note = 150; }    // something else to show there
static void missed(int op, int index) {
    uint32_t x = 0x1000000 | geo_kind << 16 | op << 8 | index; for (int i = 0; i < 8; i++) { if (geo_missed[i] == x) return; if (!geo_missed[i]) { geo_missed[i] = x; geo_tell(x); return; } }
}
void geo_skipped(int index) { missed(0xff, index); }
static uint32_t fill;
static void box(int x, int y, int w, int h) { emit(0xf6000000 | (x + w - 1) << 14 | (y + h - 1) << 2); emit(x << 14 | y << 2); }
static void noted(void) {
    static const uint16_t font[16] = { 0x7b6f, 0x2c97, 0x73e7, 0x73cf, 0x5bc9, 0x79cf, 0x79ef, 0x7249, 0x7bef, 0x7bcf, 0x7bed, 0x6bae, 0x7927, 0x6b6e, 0x79e7, 0x79e4 };
    note--; const uint32_t x = newest;
    emit(0xe7000000); emit(0); emit(0xef300000); emit(0); emit(0xf7000000); emit(0x00010001); box(16, 16, 44, 14); emit(0xe7000000); emit(0); emit(0xf7000000); emit(0xffffffff);
    for (int d = 0; d < 5; d++) for (int i = 0; i < 15; i++) if (font[x >> (16 - 4*d) & 15] >> (14 - i) & 1) box(18 + d*8 + i%3*2, 18 + i/3*2, 2, 2);
    emit(0xe7000000); emit(0); emit(0xf7000000); emit(fill); emit(0xef000000 | (omh & 0xffffff)); emit(oml);
}
// Rare's own program, F3D without lights: geo_rare 1 Diddy Kong Racing's, 2 Jet Force Gemini's and Mickey's Speedway USA's. A corner has 10 bytes,
// three places and its colour. A matrix is already the product, and there are some side by side of which one is chosen. All as their code has it
static inline uint32_t halves(uint32_t p) { return p & 2 ? W(p) << 16 | W(p + 2) >> 16 : W(p); }
static void rare_vertices(uint32_t a, uint32_t b) {
    // behind those of the last load that was none of that kind, however many such there were since; the other game names the first corner itself
    int n = (a >> 19 & 31) + (geo_rare == 1), at = geo_rare == 2 ? a >> 9 & 127 : a >> 16 & 1 ? rare_n : 0; uint32_t p = (phys(b + rare_v) & ~7) + (a >> 16 & 6); if (geo_rare == 1 && !(a >> 16 & 1)) rare_n = n;
    if (dirty) update(); const int fog = mode & 0x10000; const V by = vb[0]; N(geo_n.vtx += n);        // what faces the camera stands around corner 0
    for (V *v = vb + at; n > 0 && v < vb + 80; n--, v++, p += 10) {
        const uint32_t q = halves(p), e = halves(p+4), c = e << 16 | halves(p+8) >> 16; const float x = (int16_t)(q >> 16), y = (int16_t)q, z = (int16_t)(e >> 16);
        v->x = x*C[0][0] + y*C[1][0] + z*C[2][0] + C[3][0]; v->y = x*C[0][1] + y*C[1][1] + z*C[2][1] + C[3][1];
        v->z = x*C[0][2] + y*C[1][2] + z*C[2][2] + C[3][2]; v->w = x*C[0][3] + y*C[1][3] + z*C[2][3] + C[3][3];
        if (rare_k) { v->x += by.x; v->y += by.y; v->z += by.z; v->w += by.w; }
        v->r = c >> 24; v->g = c >> 16 & 255; v->b = c >> 8 & 255; v->a = c & 255; placed(v, fog);
    }
}
// 16 bytes each: whether its back is hidden, the corners, and their places in the texture
static void rare_triangles(uint32_t a, uint32_t b) {
    texon = a >> 16 & 1; mode = (mode & ~2) | texon << 1; uint32_t p = phys(b) & ~7;
    for (int n = (a >> 20 & 15) + 1; n--; p += 16) {
        const uint32_t w = W(p); if (o >= geo_mark) o = geo_send(o); mode = (mode & ~0x2000) | (w >> 30 & 1 ? 0 : 0x2000);
        for (int i = 0; i < 3; i++) { const int k = w >> (16 - 8*i) & 255; const uint32_t st = W(p + 4 + 4*i); if (k < 80) { vb[k].s = (int16_t)(st >> 16); vb[k].t = (int16_t)st; } }
        tri(w >> 16 & 255, w >> 8 & 255, w & 255);
    }
}
// words for the RDP as they are: the program does not look at them, so its own modes stay what they were
static void rare_words(uint32_t a, uint32_t b) {
    uint32_t p = phys(b) & ~7;
    for (int n = a >> 16 & 255; n > 0; n--, p += 8) {
        const uint32_t x = W(p), y = W(p+4), op = x >> 24 & 63; if (o >= geo_mark) o = geo_send(o); emit(x); emit(op >= 0x3d ? y & 0xffffff : y);
        if (op == 0x2d) { sc[0] = (x >> 12 & 0xfff)*.25f; sc[1] = (x & 0xfff)*.25f; sc[2] = (y >> 12 & 0xfff)*.25f; sc[3] = (y & 0xfff)*.25f; }
        if (op == 0x37) fill = y;
        if (op == 0x24 || op == 0x25) { if (!--n) return; p += 8; emit(W(p)); emit(W(p+4)); }
    }
}
static void rare_matrix(uint32_t a, uint32_t b) {
    float m[4][4]; loadm(m, phys(b + rare_m) & ~7); const int i = a >> 16 & 255; dirty = 1;
    if (geo_rare == 1) memcpy(M[sp = i >> 6 & 3], m, 64); else { sp = i & 7; if (i & 0x80) mul(M[sp], m, M[i >> 3 & 7]); else memcpy(M[sp], m, 64); }
}
static void rare_start(void) { rare_m = rare_v = rare_t = 0; rare_n = rare_k = 0; if (geo_rare) sp = 0; }
// whether it was one of its own
static int rare(int op, uint32_t a, uint32_t b) {
    switch (op) {
        case 1: rare_matrix(a, b); break;
        case 2: if (geo_rare == 2) { const uint32_t p = phys(b) & ~7; for (int i = 0; i < 40; i++) rare_s[i] = W(p + i*2) >> (i & 1 ? 0 : 16); rare_t = 1; } break;       // how much further on each of the next pictures is
        case 4: rare_vertices(a, b); break;
        case 5: rare_triangles(a, b); break;
        case 7: rare_words(a, b); break;
        case 0xb1: case 0xb2: emit(half2); emit(b); break;
        case 0xb3: half2 = b; break;
        case 0xbc: if ((a & 255) == 2) rare_k = b != 0; else if ((a & 255) == 10) { sp = b >> 6 & 7; dirty = 1; } else if (!(a & 255)) missed(op, 0); else return 0; break;
        case 0xb4: case 0xb5: case 0xbd: break;
        case 0xbf: if (geo_rare == 2) { rare_m = a & 0xffffff; rare_v = b; rare_t = 0; } break;
        default: return 0;
    }
    return 1;
}
// the 2D program: backgrounds and sprites
static uint32_t word(uint32_t a) { return W(a); }
static void rest(void) { if (o >= geo_mark) o = geo_send(o); }
static struct s2d two = { .word = word, .phys = phys, .emit = emit, .rest = rest };
static void edges(void) { two.x0 = sc[0]*4; two.y0 = sc[1]*4; two.x1 = sc[2]*4; two.y1 = sc[3]*4; two.copy = omh >> 21 & 1; }
static void background(uint32_t p, int copy) { edges(); two.late = !geo_106; (copy ? s2d_copy : s2d_1cyc)(&two, p); }
// another program takes the list over: what it finds where it was are the matrices, the segments, the scissor and the RDP's modes
// two triangles without depth or shade, whatever the modes of the 3D programs say
static void sprite(uint32_t p) {
#ifdef FABRIC
    const int k = omh & 0x80000 ? 1 : 2;                // setup.v halves S and T along with 1/w, which shows where the texture does not go by perspective
#else
    const int k = 1;
#endif
    struct s2d_corner c[4]; V q[4]; if (!s2d_sprite(&two, p, c)) return; memset(q, 0, sizeof q);
    for (int i = 0; i < 4; i++) { q[i].sx = c[i].x*.25f; q[i].sy = c[i].y*.25f; q[i].s = c[i].s*k; q[i].t = c[i].t*k; q[i].iw = 1; }
    const uint32_t m = mode; const int x = texon, t = tile; mode = 0; texon = 1; tile = two.tile; flat = 0;
    // the highest corner with its two neighbours, then the one opposite: which of them it can be the program takes from the signs of C and D
    int a = (two.m[2] ^ two.m[3]) < 0; if (two.m[3] < 0) a = 3 - a; if (q[a].sy >= q[3-a].sy) a = 3 - a; const int b = a == 0 || a == 3, d = 3 - b;
    setup(q+a, q+b, q+d); setup(q+3-a, q+b, q+d); mode = m; texon = x; tile = t;
}
static void program(uint32_t text, uint32_t data) { int k = geo_program ? geo_program(text, data) : -1; if (k < 0) { missed(0xff, 0); return; } geo_kind = k; mode = 0; nl = 1; dirty = 3; omh = 0x080cff; oml = 0; s2d_reset(&two); dark(); rare_start(); }      // what every program starts with
// a triangle that the game has made itself, for the RDP as it is: a word with each RDPHALF_1 and RDPHALF_CONT, the last with
// RDPHALF_2. GoldenEye draws its skies so. It goes out in one piece, and only if it is whole: the RDP would take what follows for its rest
static uint32_t own[44]; static int owns;
static void own_word(uint32_t w, int last) {
    if (owns < 44) own[owns] = w; owns++; if (!last) return;
    int t = own[0] >> 24 & 63, n = 8 + (t & 4 ? 16 : 0) + (t & 2 ? 16 : 0) + (t & 1 ? 4 : 0);
    if (t >= 8 && t < 16 && owns == n) for (int i = 0; i < n; i++) emit(own[i]);
    owns = 0;
}
unsigned geo_list(uint8_t *rdram, uint32_t pc, uint32_t *out, unsigned words) {
    uint32_t st[32], half = 0; int d = 0; R = rdram; o = o0 = out; oe = out + words; sp = 0; memset(seg, 0, sizeof seg); mode = 0; nl = 1; texon = 1; tile = 0; fm = fo = 0; ts = tt = 1.f/64; dirty = 3; sc[0] = sc[1] = 0; sc[2] = 320; sc[3] = 240; omh = oml = 0;
    memset(vb, 0, sizeof vb); memset(look, 0, sizeof look); omh = 0x080cff; oml = 0; s2d_reset(&two); dark(); rare_start(); owns = 0; if (geo_kind != 2) look[0][1] = look[1][0] = 127;     // what the programs start with: the older ones have S go up and T sideways
    unsigned left = 400000; pc &= 0x7fffff;
    while (left--) {
        if (o >= geo_mark) o = geo_send(o);
        if (geo_poll && !(left & 31)) geo_poll(o);
        uint32_t a = W(pc), b = W(pc+4), op = a >> 24; pc += 8; N(geo_n.cmd++);
        const int new = geo_kind == 2 || geo_kind == 4;
        if (geo_kind >= 4 && op == 0xe4 && (W(pc) >> 24) == (new ? 4 : 0xb0)) {             // S2DEX's SELECT_DL, with a rectangle's number: a list that loads something, unless the game says it is there
            const uint32_t m = W(pc + 4), to = (W(pc) & 0xffff) << 16 | (a & 0xffff); uint32_t* held = &two.held[a >> 18 & 3]; const int stay = W(pc) >> 16 & 1; pc += 8;
            if ((*held & m) != b) { *held = (*held & ~m) | (b & m); if (!stay && d < 32) st[d++] = pc; pc = phys(to); } continue;
        }
        if (op >= 0xe4 && op != 0xe6 && op != 0xe7 && op != 0xe8 && op != 0xe9 || op == 0xe2 || op == 0xe3) {     // the RDP's own
            if (new && (op == 0xe2 || op == 0xe3)) { int len = (a & 255) + 1; modes(op == 0xe3, 32 - ((a >> 8) & 255) - len, len, b); continue; }
            if (op == 0xe4 || op == 0xe5) { emit(a); emit(b); emit(W(pc+4)); emit(W(pc+12)); N(geo_n.rect++);
#ifdef COUNT
                double x1 = (a >> 12 & 0xfff)/4., y1 = (a & 0xfff)/4., x0 = (b >> 12 & 0xfff)/4., y0 = (b & 0xfff)/4.; if (x1 > sc[2]) x1 = sc[2]; if (y1 > sc[3]) y1 = sc[3]; if (x1 > x0 && y1 > y0) pixels((x1-x0)*(y1-y0));
#endif
                pc += 16; continue; }
            if (op == 0xed) { sc[0] = (a >> 12 & 0xfff)*.25f; sc[1] = (a & 0xfff)*.25f; sc[2] = (b >> 12 & 0xfff)*.25f; sc[3] = (b & 0xfff)*.25f; }
            if (op == 0xf7) fill = b;
            if (op == 0xef && !geo_rare) { omh = a; oml = b; }
            if (op == 0xf6) { N(geo_n.rect++);
#ifdef COUNT
                double x1 = (a >> 14 & 0x3ff)+1, y1 = (a >> 2 & 0x3ff)+1, x0 = b >> 14 & 0x3ff, y0 = b >> 2 & 0x3ff; if (x1 > sc[2]) x1 = sc[2]; if (y1 > sc[3]) y1 = sc[3]; if (x1 > x0 && y1 > y0) pixels((x1-x0)*(y1-y0));
#endif
            }
            if (op == 0xff) { uint32_t p = phys(b); int i = 0; while (i < 3 && geo_image[i] && geo_image[i] != p) i++; geo_image[i] = p; }
            if (op == 0xfd && rare_t && rare_t < 41) b += rare_s[rare_t++ - 1];
            emit(a); emit(op >= 0xfd ? phys(b) : b); continue;
        }
        if (op == 0xe9 && note) noted();
        if (op >= 0xe6 && op <= 0xe9) { emit(a); emit(b); continue; }
        if (geo_rare && rare(op, a, b)) continue;
        if ((geo_kind == 0 || geo_kind == 3 || geo_kind == 1 && geo_early) && op >= 0xb2 && op <= 0xb4) { if (!geo_five) own_word(b, op == 0xb3); else if (op != 0xb4) own_word(b, op == 0xb2); continue; }     // in the later programs b2 and b3 are others
        if (op == (new ? 0xe1 : 0xb4)) { half = b; continue; }
        if (op == (new ? 0xdd : 0xaf)) { program(phys(b), phys(half)); continue; }
        if (geo_kind >= 4) {                            // S2DEX: what it has in common with the others goes on below
            if (op == (new ? 9 : 1) || op == (new ? 10 : 2)) { background(phys(b), op == (new ? 10 : 2)); continue; }
            if (op == (new ? 11 : 0xb1)) { two.mode = b; continue; }
            if (op == (new ? 0xdc : 5) && ((a & 0xffff) == 0 || (a & 0xffff) == 2)) { s2d_matrix(&two, phys(b), !(a & 0xffff)); continue; }
            if (op == (new ? 0xdb : 0xbc) && (new ? a >> 16 & 255 : a & 255) == 8) { two.held[(new ? a : a >> 8) >> 2 & 3] = b; continue; }
            { int k = new ? (op >= 5 && op <= 8 ? op - 4 : op == 1 ? 11 : op == 2 ? 10 : op == 0xda ? 12 : 0) : op >= 0xc1 && op <= 0xc4 ? op - 0xc0 : op == 3 ? 11 : op == 4 ? 10 : op == 0xb2 ? 12 : 0;
              if (k) { uint32_t p = phys(b); if (k < 10) { s2d_load(&two, p); p += 24; if (k == 1) continue; } edges(); if (k % 8 == 2) sprite(p); else s2d_rect(&two, p, k % 8 == 4); continue; } }
            if (new ? op < 0xdb || op == 0xdc : op < 6 || op > 6 && op < 0xb8 || op == 0xbb || op == 0xbd || op >= 0xbe && op < 0xe0) { if (op && !(new ? op == 0xd9 : op >= 0xb5 && op < 0xc0)) missed(op, 0); continue; }      // it does nothing with the others' commands
        }
        if (new) switch (op) {
            case 1: { int n = (a >> 12) & 255, e = (a >> 1) & 127; if (e >= n) vertices(phys(b), n, e - n); break; }
            case 2: modify(a >> 1 & 0x7fff, a >> 16 & 255, b); break;
            case 3: case 0xd3: case 0xd4: case 0xd6: case 0xe0: case 0: break;      // the corners 3 names are all off the screen? It would only save time
            case 4: if (nearer((a & 0xfff) >> 1, b)) pc = phys(half); break;
            case 5: tri((a >> 17) & 127, (a >> 9) & 127, (a >> 1) & 127); break;
            case 6: case 7: tri((a >> 17) & 127, (a >> 9) & 127, (a >> 1) & 127); tri((b >> 17) & 127, (b >> 9) & 127, (b >> 1) & 127); break;
            case 0xd7: ts = (b >> 16)*(1.f/65536); tt = (b & 0xffff)*(1.f/65536); texon = (a >> 1 & 127) != 0; tile = a >> 8 & 63; break;
            case 0xd8: sp -= b / 64; if (sp < 0) sp = 0; dirty = 3; break;
            case 0xd9: mode = (mode & a & 0xffffff) | b; break;
            case 0xda: { int m = (a & 255) ^ 1; matrix(phys(b), m & 4, m & 2, m & 1); break; }
            case 0xdb: { int i = (a >> 16) & 255; if (i == 6) seg[((a & 0xffff) >> 2) & 15] = b & 0xffffff; else if (i == 8) { fm = (int16_t)(b >> 16); fo = (int16_t)b; } else if (i == 2) { nl = b / (geo_points > 1 ? 48 : 24); if (nl > (geo_points > 1 ? 15 : 8)) nl = geo_points > 1 ? 15 : 8; dirty |= 2; } else if (i == 10) colour(a & 0xffff, geo_points > 1 ? 48 : 24, b); else if (i == 16 && geo_points > 1) { uint32_t k = (a & 0xffff) / 2; if (k < 23) { bent[k] = b >> 16; bent[k+1] = b; } } else if (!i) insert(a & 0xffff, b); else if (i == 12) { if (!b) dirty |= 1; } else if (i != 4 && i != 14) missed(op, i); break; }
            case 0xd5: if (dirty & 1) update(); break;       // the product now, for what is written over it
            case 0xdc: if ((a & 255) == 8) viewport(phys(b)); else if ((a & 255) == 10) { int at = (a >> 8 & 255)*8, i = at / (geo_points > 1 ? 48 : 24);
                if (geo_points == 1 && at >= 96) { uint32_t p = phys(b); for (int k = (a >> 19 & 31)*8 + 8; k > 0; k -= 16, at += 16, p += 16) { lamp_load((at - 96) / 16, p); if (at == 96) light(2, p); } } else if (i < 2) lookat(i, phys(b)); else light(i - 2, phys(b)); } else if ((a & 255) == 14 && geo_points > 1) { uint32_t p = phys(b), k = (a >> 8 & 255)*8; for (int m = (a >> 19 & 31) + 1; m-- && k < 249; k += 8, p += 8) for (int i = 0; i < 8; i++) normal[k + i] = W(p + i) >> (24 - 8*(i & 3)); } else if ((a & 255) == 14) ready(0, phys(b), 64); else missed(op, a & 255); break;
            case 0xde: if (!((a >> 16) & 1) && d < 32) st[d++] = pc; pc = phys(b); break;
            case 0xdf: if (!d) return o - o0; pc = st[--d]; break;
            default: if (op >= 0x10 && op < 0x20 && geo_points > 1) {       // Conker's four triangles: the last one's third corner has its bits in both words
                const uint32_t t[4] = { b >> 15 & 0x7fff, b & 0x7fff, a & 0x7fff, (a >> 18 & 0x3ff) << 5 | (a >> 15 & 7) << 2 | b >> 30 }; for (int i = 0; i < 4; i++) if (t[i]) tri(t[i] >> 10, t[i] >> 5 & 31, t[i] & 31); } else missed(op, 0);
        } else switch (op) {
            case 1: { int m = (a >> 16) & 255; matrix(phys(b), m & 1, m & 2, m & 4); break; }
            case 3: { int i = (a >> 16) & 255; if (i == 0x80) viewport(phys(b)); else if (i == 0x82 || i == 0x84) lookat(i == 0x82, phys(b)); else if (i >= 0x86 && i <= 0x94) light((i - 0x86) / 2, phys(b)); else if (i == 0x9e) ready(0, phys(b), 16); else if (i == 0x98 || i == 0x9a || i == 0x9c) ready((i - 0x96) * 8, phys(b), 16); else missed(op, i); break; }
            case 4: if (geo_five && !geo_kind) vertices(phys(b), (a >> 9) & 127, (a >> 16 & 255)/5); else if (geo_kind == 1) vertices(phys(b), (a >> 10) & 63, (a >> 17) & 127); else vertices(phys(b), ((a >> 20) & 15) + 1, (a >> 16) & 15); break;
            case 6: if (!((a >> 16) & 1) && d < 32) st[d++] = pc; pc = phys(b); break;
            case 7: colours = phys(b); break;
            case 0xb1: if (geo_kind == 1) { tri((a >> 17) & 127, (a >> 9) & 127, (a >> 1) & 127); tri((b >> 17) & 127, (b >> 9) & 127, (b >> 1) & 127); }
                else if (!geo_five || geo_kind) for (int i = 0; i < 4; i++) { int x = b >> i*8 & 15, y = b >> (i*8+4) & 15, z = a >> i*4 & 15; if (x | y | z) tri(x, y, z); } break;
            case 0xb5: if (geo_five && !geo_kind) four((b >> 24)/5, (b >> 16 & 255)/5, (b >> 8 & 255)/5, (b & 255)/5); else if (geo_kind == 1 && geo_early) four(b >> 25, b >> 17 & 127, b >> 9 & 127, b >> 1 & 127); break;
            case 0xb6: mode &= ~b; texon = mode >> 1 & 1; break;       // here texture is one of the modes: whoever clears them all has none
            case 0xb7: mode |= b; texon = mode >> 1 & 1; break;
            case 0xb8: if (!d) return o - o0; pc = st[--d]; break;
            case 0xb9: case 0xba: modes(op == 0xba, (a >> 8) & 255, a & 255, b); break;
            case 0xbb: ts = (b >> 16)*(1.f/65536); tt = (b & 0xffff)*(1.f/65536); texon = a & 1; mode = (mode & ~2) | texon << 1; tile = a >> 8 & 63; break;
            case 0xbc: { int i = a & 255; if (i == 6) seg[(a >> 10) & 15] = b & 0xffffff; else if (i == 8) { fm = (int16_t)(b >> 16); fo = (int16_t)b; } else if (i == 2) { nl = (int)((b - 0x80000000u) >> 5) - 1; if (nl < 0) nl = 0; if (nl > 8) nl = 8; dirty |= 2; } else if (i == 10) colour((a >> 8) & 0xffff, 32, b); else if (!i) { if (dirty & 1) update(); insert((a >> 8) & 0xffff, b); } else if (i == 12) modify((a >> 8 & 0xffff)/40, (a >> 8 & 0xffff)%40, b); else if (i != 4 && i != 14) missed(op, i); break; }
            case 0xb0: if (geo_kind == 1 && !geo_early && nearer((a & 0xfff) >> 1, b)) pc = phys(half); break;
            case 0xb2: if (geo_kind == 1) modify(a >> 1 & 0x7fff, a >> 16 & 255, b); break;
            case 0: case 0xb3: case 0xbe: case 0xc0: break;
            case 0xbd: if (sp) sp--; dirty = 3; break;
            case 0xbf: { int k = geo_kind == 1 ? 2 : geo_five && !geo_kind ? 5 : 10; tri((b >> 16 & 255)/k, (b >> 8 & 255)/k, (b & 255)/k); break; }
            default: missed(op, 0);
        }
    }
    return o - o0;
}

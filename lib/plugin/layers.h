#pragma once
#include "dsp.h"
#ifdef __aarch64__
#include <arm_neon.h>
#endif

static const int VN = 6, LN = 14, POOL = 72, COLS = 128;
static const float K4 = 1.f / (1.f - 1.8315639e-2f);

INL float ease4(float x) { return (1.f - expf(-4.f * x)) * K4; }

INL float ring(float s) { return s * (.6f + .4f * s * s); }
INL float oct(float x) { union { float f; int32_t i; } u = {x}; return (u.i - 0x3f800000) * 1.1920929e-7f; }

INL f2 sides(float x) {
    const float a = x * (PI1 * .25f), z = a * a;
    const f2 v = ((f2){a, 1.f}) * (1.f + z * ((f2){-.16666651f, -.49999896f} + z * ((f2){.0083319787f, .041656293f} + z * (f2){-.00019495623f, -.0013597816f})));
    return (f2){v[1] - v[0], v[1] + v[0]} * .70710678f;
}

template <int CH> INL f4 quad(const float* s) {
#ifdef __aarch64__
    return CH == 1 ? ld(s) : (f4)vld2q_f32(s).val[0];
#else
    return CH == 1 ? ld(s) : even(ld(s), ld(s + 4));
#endif
}

template <int CH> __attribute__((noinline)) static void read(const float* s, float f0, float r, float* o, int n) {
    f4 p = f0 + r * (f4){0, 1, 2, 3};
    const float r4 = 4.f * r;
    pairs<4>(0, n, FN(int j) {
        const i4 i = __builtin_convertvector(p, i4);
        const f4 x = p - __builtin_convertvector(i, f4);
        const f4 a = quad<CH>(s + CH * i[0]), b = quad<CH>(s + CH * i[1]), c = quad<CH>(s + CH * i[2]), d = quad<CH>(s + CH * i[3]);
        const f4 u = zlo(a, c), v = zlo(b, d), w = zhi(a, c), z = zhi(b, d);
        p += r4;
        return cubic(x, zlo(u, v), zhi(u, v), zlo(w, z), zhi(w, z));
    }, FN(int j, f4 v) { st(o + j, v); });
}

__attribute__((noinline)) static void both(const float* s, float f0, float r, float* o, float* q, int n) {
    f4 p = f0 + r * (f4){0, 1, 2, 3};
    const float r4 = 4.f * r;
    EACH4 {
        const i4 i = __builtin_convertvector(p, i4);
        const f4 x = p - __builtin_convertvector(i, f4);
        const float *a = s + 2 * i[0], *b = s + 2 * i[1], *c = s + 2 * i[2], *d = s + 2 * i[3];
        const f4 a0 = ld(a), b0 = ld(b), c0 = ld(c), d0 = ld(d), a1 = ld(a + 4), b1 = ld(b + 4), c1 = ld(c + 4), d1 = ld(d + 4);
        const f4 u = zlo(a0, c0), v = zlo(b0, d0), w = zhi(a0, c0), z = zhi(b0, d0), e = zlo(a1, c1), f = zlo(b1, d1), g = zhi(a1, c1), h = zhi(b1, d1);
        st(o + j, cubic(x, zlo(u, v), zlo(w, z), zlo(e, f), zlo(g, h)));
        st(q + j, cubic(x, zhi(u, v), zhi(w, z), zhi(e, f), zhi(g, h)));
        p += r4;
    }
}

static void hop(const float* s, int e, float* o, int n) {
    if (e == 1) memcpy(o, s, n * 4);
    else if (e == 2) EACH4 st(o + j, even(ld(s + 2 * j), ld(s + 2 * j + 4)));
    else EACH o[j] = s[j * e];
}

struct Geo { const float* d; int F, ch; float e, u, mn, brs; };

struct Layer {
    int v, ly, buf, idx, sw, pmc, nl;
    bool on, hit, easy;
    float e0, e1, et, ed, ev, it, i1, i2, in;
    float kTune, kDir, slew;
    float dirp, dir, pm, pmt, pms, a, b, iw, rel, xf;
    float slot, px, off, pull, st, q0, q1, g;
    f2 ph, kp;
    Lag rate, lamp;
    double pos[2];
    Lag dk[2];
    f4 gn;
};

struct Vox {
    int buf, nl, live, mode;
    bool on, hot, turn;
    float ng, ph, lo, hi;
    f2 mp;
    Geo geo;
    Cut cut;
    Lag amp, pw, fl, g;
    Ramp out;
    f2 x[NB];
};

struct Rec {
    int v, buf, col, last;
    uint32_t p;
    Lag pre, mon;
    float am, mx, g, pk[COLS];
};

struct Layers {
    Rnd rng;
    Clk k;
    uint32_t t;
    int stride;
    float rn, glide;
    Ramp bm;
    Vox vo[VN];
    uint8_t use[POOL];
    Layer pool[POOL];
    Ear ear[POOL];
    Rec re;
    f2 tap[NB];
    float msg[4];

    static const SndBuf* buf(World* w, int b) {
        if (b < 0 || b >= (int)w->mNumSndBufs) return 0;
        const SndBuf* s = w->mSndBufs + b;
        return s->data && s->frames >= 4096 && (s->channels == 1 || s->channels == 2) ? s : 0;
    }
    Geo geo(World* w, int b) const {
        const SndBuf* s = buf(w, b);
        if (!s) return Geo{};
        const float F = s->frames, e = greater(lesser(k.sr * .2f, F * .02f), lesser(F * .005f, 256));
        return {s->data, s->frames, s->channels, e, F - 2 * e, lesser(F * .04f, 2048), s->samplerate > 0 ? (float)(s->samplerate * k.isr) : 1.f};
    }
    float P(const float* C, int key, int v) const { return C[key * VN + v]; }

    void reset(double sr, int n) {
        memset((void*)this, 0, sizeof *this);
        k.sr = sr; k.isr = 1. / sr; k.dt = n / sr; k.cr = sr / n;
        rng.s = 0x9E3779B9u ^ (uint32_t)(size_t)this;
        stride = LN;
        rn = 1.f / n;
        glide = expf(-k.dt / .1f);
        re.v = -1;
        for (int i = 0; i < VN; ++i) { Vox& v = vo[i]; v.buf = -1; v.nl = 1; v.ng = v.g.y = 1; v.ph = i * .17f; }
    }

    void seed(Layer& l) {
        l.kTune = k.dt / rng.r(1.5f, 5); l.kDir = k.dt / rng.r(3, 9); l.kp[0] = k.dt / rng.r(2.5f, 7); l.kp[1] = k.dt / rng.r(4, 12); l.slew = rng.r(.1f, .7f);
    }
    void env(Layer& l, float to, float d) { l.e0 = l.ev; l.e1 = to; l.et = 0; l.ed = d; }

    void drop(Layer& l, float rel) {
        if (!l.on) return;
        l.on = false;
        l.rel = rel;
        env(l, 0, rel);
    }

    void start(int v, int ly, float intro, float rel) {
        int f = -1, q = -1;
        for (int i = 0; i < POOL; ++i) {
            Layer& l = pool[i];
            if (!use[i]) { if (f < 0) f = i; continue; }
            if (l.v != v || l.ly != ly) continue;
            if (l.on) drop(l, rel);
            else if (rel == .3f && l.rel > 1.f && l.et < l.rel * .6f && l.buf == vo[v].buf) q = i;
        }
        if (q >= 0) { Layer& l = pool[q]; l.on = true; env(l, 1, 1); seed(l); return; }
        if (f < 0) for (int i = 0; i < POOL; ++i) if (!pool[i].on && (f < 0 || pool[i].ev < pool[f].ev)) f = i;
        if (f < 0) return;
        Layer& l = pool[f];
        memset((void*)&l, 0, sizeof l);
        memset((void*)&ear[f], 0, sizeof *ear);
        use[f] = 1;
        l.v = v; l.ly = ly; l.buf = vo[v].buf; l.idx = -1; l.on = true; l.dirp = 1;
        env(l, 1, 1);
        l.i1 = rng.r(.5f, 2) * intro;
        l.i2 = rng.r(1, 3) * intro;
        l.ph[1] = rng.u();
        l.ph[0] = rng.u();
        seed(l);
    }
    void stop(int v, int from, float rel) { for (int i = 0; i < POOL; ++i) if (use[i] && pool[i].v == v && pool[i].ly >= from) drop(pool[i], rel); }
    void fill(int v, float intro, float rel) { for (int i = 0; i < vo[v].nl; ++i) start(v, i, intro, rel); }
    bool has(int v, int ly) const { for (int i = 0; i < POOL; ++i) if (use[i] && pool[i].on && pool[i].v == v && pool[i].ly == ly) return true; return false; }

    void load(int v, int b, float rel, float intro) {
        Vox& o = vo[v];
        o.buf = b;
        o.ng = 1;
        o.live = 0;
        if (b < 0) { o.nl = 1; o.on = false; stop(v, 0, 1.2f); return; }
        if (o.on) { fill(v, intro, rel); stop(v, o.nl, 1.2f); }
    }
    void active(int v, bool on) {
        if (on == vo[v].on) return;
        vo[v].on = on;
        if (!on) stop(v, 0, 1.2f); else if (vo[v].buf >= 0) fill(v, 1, .3f);
    }
    void count(int v, int c) {
        Vox& o = vo[v];
        const int n = sc_max(1, sc_min(c, LN));
        o.nl = n;
        if (!o.on || o.buf < 0) return;
        for (int i = 0; i < n; ++i) if (!has(v, i)) start(v, i, 1, .3f);
        stop(v, n, 1.2f);
    }
    void reseed(int v) { for (int i = 0; i < POOL; ++i) if (use[i] && (v < 0 || pool[i].v == v)) seed(pool[i]); }
    template <class T> static void swp(T& a, T& b) { T c = a; a = b; b = c; }
    void move(int a, int b, float* C, float* W, float* S) {
        for (int i = 0; i < NV; ++i) swp(C[i * VN + a], C[i * VN + b]);
        for (int i = 0; i < 2 * LN; ++i) swp(W[a * 2 * LN + i], W[b * 2 * LN + i]);
        swp(S[a], S[b]);
        swp(vo[a], vo[b]);
        for (Layer& l : pool) l.v = l.v == a ? b : l.v == b ? a : l.v;
        re.v = re.v == a ? b : re.v == b ? a : re.v;
    }
    void live(World* w, int v, int b, bool keep, int pk) {
        const SndBuf *q = buf(w, pk);
        const bool same = vo[v].buf == b;
        re.v = v; re.buf = b; re.p = 0; re.am = re.mx = 0; re.col = -1; re.g = 1;
        for (int i = 0; i < COLS; ++i) re.pk[i] = keep && q ? q->data[i] : 0;
        if (!same || !vo[v].live) load(v, b, keep ? 1.5f : .3f, keep ? .02f : 1);
        vo[v].live = 1;
    }
    void unlive() { re.v = -1; }

    INL void render(const Geo& g, int c, double p, float r, float* o, float* q, int n) {
        const int F = g.F, ch = g.ch;
        const double z = p + (double)r * (n - 1), lo = r < 0 ? z : p, hi = r < 0 ? p : z;
        const int base = (int)lo - 1;
        if (lo >= 1 && hi < F - 3) {
            const float* s = g.d + (size_t)base * ch;
            const float f0 = (float)(p - (base + 1));
            if (r == (int)r && f0 == (int)f0) {
                s += ((int)f0 + 1) * ch;
                hop(s + c, (int)r * ch, o, n);
                if (q) hop(s + 1 - c, (int)r * ch, q, n);
            }
            else if (q) both(s, f0, r, c ? q : o, c ? o : q, n);
            else if (ch == 1) read<1>(s, f0, r, o, n);
            else read<2>(s + c, f0, r, o, n);
            return;
        }
        EACH {
            double x = p + (double)r * j;
            if (x < 0) x += F; else if (x >= F) x -= F;
            const int i1 = sc_min((int)x, F - 1), i0 = i1 ? i1 - 1 : F - 1, i2 = i1 + 1 < F ? i1 + 1 : 0, i3 = i2 + 1 < F ? i2 + 1 : 0;
            const float *s = g.d + (size_t)i0 * ch, *t = g.d + (size_t)i1 * ch, *u = g.d + (size_t)i2 * ch, *v = g.d + (size_t)i3 * ch;
            const float f = (float)(x - i1);
            o[j] = cubic(f, s[c], t[c], u[c], v[c]);
            if (q) { const int d = 1 - c; q[j] = cubic(f, s[d], t[d], u[d], v[d]); }
        }
    }

    float place(Layer& l, const Vox& vx, float s, bool first, float ra) const {
        float x = vx.mode ? ring(s) : s;
        if (vx.mode == 2) x *= clip(.55f + .35f * oct(ra), 0, 1);
        const float d = first ? 0 : l.px - x;
        l.px = x;
        if (fabsf(d) > .04f) { l.off += d; l.pull += d; l.easy = false; }
        if (l.easy) return x;
        x += l.off;
        l.pull *= glide;
        l.off += (l.pull - l.off) * (1.f - glide);
        if (fabsf(l.off) + fabsf(l.pull) < 1e-4f) { l.off = l.pull = 0; l.easy = true; }
        return clip(x, -1, 1);
    }

    __attribute__((noinline)) bool run(Layer& l, Vox& vx, Ear& ear, const Geo& g, const float* C, const float* q, float hd, float* pos, int n) {
        if (!g.d) return false;
        const float F = g.F;
        if (l.on) {
            if (q[0] != l.q0 || q[1] != l.q1 || l.idx < 0) {
                l.q0 = q[0]; l.q1 = q[1];
                l.a = clip(q[0] * g.u + g.e, g.e, F - g.e - g.mn);
                l.b = clip(q[1] * g.u + g.e, l.a + g.mn, F - g.e);
                l.iw = 4.f * k.sr / lesser(l.b - l.a, 2 * g.e);
            }
            if (l.nl != vx.nl) {
                const int m = l.nl = vx.nl, h = l.ly >> 1, i = m & 1 && l.ly == m - 1 ? m >> 1 : l.ly & 1 ? h : ((m + 1) >> 1) + h;
                l.slot = (i + (m & 1 || m == 2 ? .5f : .25f)) / m;
            }
        }

        const int o = l.idx;
        const float mr = C[V_mrate * VN];
        if (o < 0 || rng.u() < C[V_prate * VN] * l.kTune) {
            float s = 0, m[5];
            for (int i = 0; i < 5; ++i) s += m[i] = C[(V_weight1 + i) * VN];
            float x = rng.u() * s;
            l.idx = 0;
            for (int i = 0; i < 5; ++i) if (m[i] > 0) { l.idx = i; if ((x -= m[i]) < 0) break; }
        }
        if ((l.dirp += mr * l.kDir) >= 1.f) { l.dirp -= (int)l.dirp; l.dir = rng.u() >= C[V_revprob * VN] ? 1.f : -1.f; if (o < 0) l.dirp = 0; }
        const float tg = C[(V_lrate1 + l.idx) * VN] * l.dir * g.brs, pt = C[V_pm * VN] * C[(V_pq1 + l.idx) * VN], lt = C[(V_lamp1 + l.idx) * VN];
        if (o < 0) { l.pm = l.pmt = pt; l.rate.y = tg; l.lamp.y = lt; }
        if (pt != l.pmt) { l.pmt = pt; l.pmc = sc_max(1, (int)(C[V_plag * VN] * k.cr)); l.pms = (pt - l.pm) / l.pmc; }
        if (l.pmc > 0) l.pm = --l.pmc ? l.pm + l.pms : l.pmt;
        if (l.rate.y != tg || l.rate.t == 0) if (fabsf(l.rate.to(tg, C[V_rateSlew * VN], k) - tg) < 1e-5f * fabsf(tg)) l.rate.y = tg;
        if (l.lamp.y != lt || l.lamp.t == 0) l.lamp.to(lt, l.slew, k);
        const float r = clip(l.rate.y * l.pm, -48, 48), ra = fabsf(r);

        if (o < 0) { l.pos[0] = floor(r > 0 ? l.a : l.b); l.hit = false; }
        if (l.hit) {
            l.sw ^= 1;
            l.pos[l.sw] = floor(r > 0 ? l.a : l.b);
            l.dk[l.sw].t = 0;
        }
        const bool mix = l.xf != l.sw;
        float m0 = 0, md = 0;
        if (mix) {
            const float x = l.xf, sl = clip(ra * l.iw, 33.333333f, 333.33333f) * k.dt;
            l.xf += clip(l.sw - x, -sl, sl);
            m0 = x * x * (3.f - 2.f * x);
            md = (l.xf * l.xf * (3.f - 2.f * l.xf) - m0) * rn;
        }

        if (l.ev != l.e1) {
            l.et += k.dt;
            l.ev = l.et >= l.ed ? l.e1 : l.e0 + (l.e1 - l.e0) * ease4(l.et / l.ed);
        }
        if (l.in < 1.f) {
            l.it += k.dt;
            l.in = l.it < l.i1 ? .25f * (expf(4.f * l.it / l.i1) - 1.f) * .018657360f : l.it < l.i1 + l.i2 ? .25f + .75f * (1.f - expf(-3.f * (l.it - l.i1) / l.i2)) * 1.0523957f : 1.f;
        }
        const f2 ph = l.ph + l.kp * vx.mp;
        l.ph = ph - __builtin_convertvector(__builtin_convertvector(ph, i2), f2);
        const f4 lfo = sin1((f4){l.ph[0], vx.mode ? vx.ph + l.slot : l.ph[1], 0, 0});
        const float lv = (lfo[0] * vx.hi + vx.lo) * l.in * l.ev * l.lamp.y, l0 = l.g;
        const float x = vx.mode || vx.turn || !l.easy ? place(l, vx, lfo[1], o < 0, ra) : l.px = lfo[1];
        const float az = x * vx.pw.y;
        const f2 pan = sides(az) * lv;
        l.g = lv;
        f4 g0 = l.gn, g1 = {pan[0], pan[1], 0, 0};
        float h = 0;
        bool wide = false;
        if (g.ch > 1) {
            const float s0 = l.st, s1 = !l.on ? s0 : vx.nl & 1 && l.ly == vx.nl - 1 ? 1.f : 0.f;
            wide = s0 + s1 > 0;
            if (wide) {
                l.st = o < 0 ? s1 : s0 + clip(s1 - s0, -.01f, .01f);
                h = l.st * .5f;
                const float q = (l.ly & 1 ? -h : h) * (1.f - fabsf(az));
                g1 = (f4){pan[0], pan[1], pan[0], pan[1]} * (f4){1.f - h + q, 1.f - h - q, h - q, h + q};
            }
        }
        l.gn = g1;

        if (l0 + lv > 1e-6f && vx.out.a + vx.out.b > 1e-7f) {
            float y[2][NB] __attribute__((aligned(16))), z[2][NB] __attribute__((aligned(16)));
            const f4 jv = {0, 1, 2, 3};
            const bool seam = vx.live && l.buf == vx.buf;
            const int c = g.ch > 1 ? l.ly & 1 : 0;
            for (int i = mix ? 0 : l.sw; i <= (mix ? 1 : l.sw); ++i) {
                float (&q)[2][NB] = i && mix ? z : y;
                render(g, c, l.pos[i], r, q[0], wide ? q[1] : 0, n);
                if (seam) {
                    float d = fabsf((float)l.pos[i] - hd);
                    d = lesser(d, F - d);
                    Lag& s = l.dk[i];
                    const float want = clip(d / (k.sr * .01f * (ra + 1.f)) - .2f, 0, 1), a = s.t == 0 ? want : s.y, da = (s.to(want, .003f, k) - a) * rn;
                    if (a < 1.f || s.y < 1.f) for (int t = 0; t <= wide; ++t) EACH4 st(q[t] + j, ld(q[t] + j) * (a + da * (jv + (float)j)));
                }
            }
            if (mix) for (int t = 0; t <= wide; ++t) EACH4 { const f4 p = ld(y[t] + j); st(y[t] + j, p + (ld(z[t] + j) - p) * (m0 + md * (jv + (float)j))); }
            if (!vx.hot) { vx.hot = true; memset(vx.x, 0, n * 8); }
            if (bm.a + bm.b < 2) {
                const f4 a = g0 * (1.f - bm.a), d = (g1 * (1.f - bm.b) - a) * rn;
                lay(vx.x, y[0], lower(a), lower(d), n);
                if (wide) lay(vx.x, y[1], upper(a), upper(d), n);
            }
            if (bm.a + bm.b > 0) {
                const float da = (lv - l0) * rn, dm = bm.d(n);
                float fr[NB], nr[NB + 1];
                if (wide) EACH4 st(y[0] + j, ld(y[0] + j) + (ld(y[1] + j) - ld(y[0] + j)) * h);
                EACH4 st(y[0] + j, ld(y[0] + j) * (l0 + da * (jv + (float)j)));
                ear.run(t, y[0], fabsf(az), nr, fr, k, n);
                const float *a = az > 0 ? fr : nr, *b = az > 0 ? nr : fr;
                EACH4 {
                    const f4 m = bm.a + dm * (jv + (float)j), u = ld(a + j) * m, v = ld(b + j) * m;
                    st(vx.x + j, ld(vx.x + j) + zlo(u, v));
                    st(vx.x + j + 2, ld(vx.x + j + 2) + zhi(u, v));
                }
            }
        }

        const double step = (double)r * n;
        const auto go = [&](double& p) { p += step; if (p >= F) p -= F; else if (p < 0) p += F; };
        double& p = l.pos[l.sw];
        if (mix) go(l.pos[l.sw ^ 1]);
        go(p);
        l.hit = l.xf == l.sw && (p < l.a || p > l.b);
        if (pos && l.on && l.ly < stride) pos[l.v * stride + l.ly] = (float)((p - g.e) / g.u);
        return l.on || l.ev != l.e1;
    }

    int record(World* w, const float* a, const float* b, f2* mon, const float* G, float* H, int n) {
        if (re.v < 0) return 0;
        const SndBuf* q = buf(w, re.buf);
        if (!q || q->channels != 1) { re.v = -1; return 0; }
        const int F = q->frames, src = (int)G[G_live_src];
        const float g = G[G_live_gain], rn = G[G_live_run], pr = re.pre.to(G[G_live_pre], .1f, k);
        const bool rs = G[G_live_rs] > 0;
        const float m0 = re.mon.y, m1 = re.mon.to(rs ? 0 : G[G_live_mon], .05f, k), dm = (m1 - m0) / n;
        if (m0 + m1 > 1e-6f) EACH mon[j] += (f2){a[j], b[j]} * (g * (m0 + dm * j));
        if (rn <= 0) return 0;
        float* d = q->data;
        const float up = expf(-2.3025851f * k.isr / .001f), dn = expf(-2.3025851f * k.isr / .05f);
        float am = re.am, mx = re.mx;
        uint32_t p = re.p;
        EACH {
            const float x = rs ? tanhf(sum(tap[j]) * g * .5f) : (src == 2 ? a[j] : src == 3 ? b[j] : (a[j] + b[j]) * .5f) * g;
            const float y = d[p] * pr + x, h = fabsf(y);
            d[p] = y;
            am = h + (am - h) * (h > am ? up : dn);
            mx = greater(mx, am);
            if (++p >= (uint32_t)F) p = 0;
        }
        re.am = am; re.mx = mx; re.p = p;
        H[re.v] = p;
        const int c = (int)((float)p * COLS / F);
        int hit = 0;
        if (re.col < 0) re.col = c;
        else if (c != re.col) { msg[0] = re.v; msg[1] = re.col; msg[2] = re.pk[re.col] = mx; re.col = c; re.mx = am; hit = 1; }
        else if (mx > re.pk[c]) re.pk[c] = mx;
        const float nm = G[G_live_norm];
        if (nm <= 0) re.g = 1;
        else if (hit || (t & 1023) == 0) {
            float pk = 0;
            for (int i = 0; i < COLS; ++i) pk = greater(pk, re.pk[i]);
            const float z = pk > .002f ? clip(nm / pk, .25f, 16) : 1;
            if (fabsf(logf(z / re.g)) > .03f) re.g = z;
        }
        vo[re.v].ng = re.g;
        return hit;
    }

    void next(World* w, f2* x, const float* C, const float* W, const float* G, const float* H, float* pos, int n) {
        bm.to(G[G_binaural] > 0 ? 1 : 0, .05f, k);
        if (G[G_binaural] <= 0 && bm.b < 1e-4f) bm.b = 0; else if (bm.b > .9999f) bm.b = 1;
        for (int v = 0; v < VN; ++v) {
            Vox& o = vo[v];
            o.pw.to(P(C, V_panwidth, v), .25f, k);
            const int md = (int)P(C, V_panmode, v);
            const float mr = P(C, V_mrate, v);
            o.turn = md != o.mode;
            o.mode = md;
            o.mp = (f2){mr, md ? 0 : mr};
            o.ph = fold01(o.ph + (v & 1 ? -.125f : .125f) * mr * k.dt);
            if (o.buf >= 0) o.geo = geo(w, o.buf);
            o.fl.to(P(C, V_ampfloor, v), .25f, k);
            o.lo = (1.f + o.fl.y) * (1.f - bm.b * .2929f);
            o.hi = (1.f - o.fl.y) * (1.f - bm.b * .2929f);
            const float ng = o.ng < o.g.y ? o.g.to(o.ng, .02f, k) : o.g.to(o.ng, 1, k);
            o.out.a = o.out.b;
            o.out.b = o.amp.to(P(C, V_vamp, v), P(C, V_vampLag, v), k) * ng;
        }
        if (pos) memset(pos, 0, VN * stride * 4);
        for (int i = 0; i < POOL; ++i) if (use[i]) {
            Layer& l = pool[i];
            Vox& o = vo[l.v];
            use[i] = run(l, o, ear[i], l.buf == o.buf ? o.geo : geo(w, l.buf), C + l.v, W + (l.v * LN + l.ly) * 2, H[l.v], pos, n);
        }
        for (int v = 0; v < VN; ++v) {
            Vox& o = vo[v];
            if (!o.hot) { if (o.cut.ml.b != 0 || o.cut.mh.b != 0) memset((void*)&o.cut, 0, sizeof o.cut); continue; }
            o.hot = false;
            o.cut.run(o.x, n, P(C, V_cutoff, v), P(C, V_res, v), P(C, V_hpf, v), k);
            Fade g(o.out.a, o.out.d(n));
            pairs<4>(0, n, FN(int j) { const f4 a = ld(x + j) + ld(o.x + j) * g(), b = ld(x + j + 2) + ld(o.x + j + 2) * g(); return (f8){a, b}; }, FN(int j, const f8& v) { st(x + j, v.a); st(x + j + 2, v.b); });
        }
        t += n;
    }
};

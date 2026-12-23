#pragma once
#include "dsp.h"

static const int VN = 6, LN = 14, POOL = 72, COLS = 128;
static const float K4 = 1.f / (1.f - 1.8315639e-2f);

INL float ease4(float x) { return (1.f - expf(-4.f * x)) * K4; }

template <int CH> INL f4 quad(const float* s) {
    if (CH == 1) return ld(s);
    const f4 a = ld(s), b = ld(s + 3);
    return (f4){a[0], a[2], b[1], b[3]};
}

template <int CH, bool CUB> static void read(const float* s, float f0, float r, float* o, int n) {
    f4 p = f0 + r * (f4){0, 1, 2, 3};
    const float r4 = 4.f * r;
    EACH4 {
        const i4 i = __builtin_convertvector(p, i4);
        const f4 x = p - __builtin_convertvector(i, f4);
        if (CUB) {
            const f4 a = quad<CH>(s + CH * i[0]), b = quad<CH>(s + CH * i[1]), c = quad<CH>(s + CH * i[2]), d = quad<CH>(s + CH * i[3]);
            const i4 l = {0, 4, 1, 5}, h = {2, 6, 3, 7};
            const f4 ab0 = __builtin_shuffle(a, c, l), ab1 = __builtin_shuffle(b, d, l), cd0 = __builtin_shuffle(a, c, h), cd1 = __builtin_shuffle(b, d, h);
            st(o + j, cubic(x, __builtin_shuffle(ab0, ab1, l), __builtin_shuffle(ab0, ab1, h), __builtin_shuffle(cd0, cd1, l), __builtin_shuffle(cd0, cd1, h)));
        } else {
            const float *a = s + CH * (i[0] + 1), *b = s + CH * (i[1] + 1), *c = s + CH * (i[2] + 1), *d = s + CH * (i[3] + 1);
            const f4 u = {a[0], b[0], c[0], d[0]}, v = {a[CH], b[CH], c[CH], d[CH]};
            st(o + j, u + x * (v - u));
        }
        p += r4;
    }
}

struct Layer {
    int v, ly, buf, idx, sw;
    bool on, hit;
    float e0, e1, et, ed, ev, it, i1, i2;
    float kTune, kDir, kAmp, kPan, slew;
    float dirp, dir, pm, pmt, pms, panp, ampp, a, b, iw, rel;
    int pmc;
    Lag rate, lamp;
    double pos[2], at;
    float xf;
    Lag dk[2];
    Ramp mx, gl, gr, near, far, dly, lv;
    float hx, hy, hz;
};

struct Vox {
    int buf, nl, live;
    bool on, hot;
    float ng;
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
    float bin;
    Ramp bm;
    Vox vo[VN];
    uint8_t use[POOL];
    Layer pool[POOL];
    Line<256> bl[POOL];
    Rec re;
    f2 tap[NB];
    float msg[4];

    static const SndBuf* buf(World* w, int b) {
        if (b < 0 || b >= (int)w->mNumSndBufs) return 0;
        const SndBuf* s = w->mSndBufs + b;
        return s->data && s->frames >= 4096 && (s->channels == 1 || s->channels == 2) ? s : 0;
    }
    float P(const float* C, int key, int v) const { return C[key * VN + v]; }

    void reset(double sr, int n) {
        memset((void*)this, 0, sizeof *this);
        k.sr = sr; k.isr = 1. / sr; k.dt = n / sr; k.cr = sr / n;
        rng.s = 0x9E3779B9u ^ (uint32_t)(size_t)this;
        stride = LN;
        re.v = -1;
        for (Vox& v : vo) { v.buf = -1; v.nl = 1; v.ng = v.g.y = 1; }
    }

    void seed(Layer& l) {
        l.kTune = rng.r(1.5f, 5); l.kDir = rng.r(3, 9); l.kAmp = rng.r(2.5f, 7); l.kPan = rng.r(4, 12); l.slew = rng.r(.1f, .7f);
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
        use[f] = 1;
        l.v = v; l.ly = ly; l.buf = vo[v].buf; l.idx = -1; l.on = true; l.dirp = 1;
        env(l, 1, 1);
        l.i1 = rng.r(.5f, 2) * intro;
        l.i2 = rng.r(1, 3) * intro;
        l.panp = rng.u();
        l.ampp = rng.u();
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

    void render(Layer& l, const SndBuf* b, double p, float r, bool cub, float* o, int n) const {
        const int F = b->frames, ch = b->channels, c = ch > 1 ? l.ly & 1 : 0;
        const double q = p + (double)r * (n - 1), lo = r < 0 ? q : p, hi = r < 0 ? p : q;
        const int base = (int)lo - 1;
        if (lo >= 1 && hi < F - 3) {
            const float* s = b->data + (size_t)base * ch + c;
            const float f0 = (float)(p - (base + 1));
            if (r == 1.f && f0 == 0.f) { if (ch == 1) memcpy(o, s + 1, n * 4); else EACH o[j] = s[(j + 1) * 2]; return; }
            if (ch == 1) cub ? read<1, true>(s, f0, r, o, n) : read<1, false>(s, f0, r, o, n);
            else cub ? read<2, true>(s, f0, r, o, n) : read<2, false>(s, f0, r, o, n);
            return;
        }
        EACH {
            double x = p + (double)r * j;
            if (x < 0) x += F; else if (x >= F) x -= F;
            const int i1 = sc_min((int)x, F - 1), i0 = i1 ? i1 - 1 : F - 1, i2 = i1 + 1 < F ? i1 + 1 : 0, i3 = i2 + 1 < F ? i2 + 1 : 0;
            const float* s = b->data + c;
            const float f = (float)(x - i1);
            o[j] = cub ? cubic(f, s[(size_t)i0 * ch], s[(size_t)i1 * ch], s[(size_t)i2 * ch], s[(size_t)i3 * ch]) : s[(size_t)i1 * ch] + f * (s[(size_t)i2 * ch] - s[(size_t)i1 * ch]);
        }
    }

    void run(World* w, int id, const float* C, const float* W, const float* H, float* pos, bool cub, int n) {
        Layer& l = pool[id];
        const SndBuf* b = buf(w, l.buf);
        const int v = l.v;
        if (!b) { use[id] = 0; return; }
        Vox& vx = vo[v];
        const float F = b->frames, e = greater(lesser(k.sr * .2f, F * .02f), lesser(F * .005f, 256)), u = F - 2 * e;
        if (l.on) {
            const float *q = W + (v * LN + l.ly) * 2, mn = lesser(F * .04f, 2048);
            l.a = clip(q[0] * u + e, e, F - e - mn);
            l.b = clip(q[1] * u + e, l.a + mn, F - e);
            l.iw = 4.f * k.sr / lesser(l.b - l.a, 2 * e);
        }

        const int o = l.idx;
        if (o < 0 || rng.u() < P(C, V_prate, v) / l.kTune * k.dt) {
            float s = 0, m[5];
            for (int i = 0; i < 5; ++i) s += m[i] = P(C, V_weight1 + i, v);
            float x = rng.u() * s;
            l.idx = 0;
            for (int i = 0; i < 5; ++i) if (m[i] > 0) { l.idx = i; if ((x -= m[i]) < 0) break; }
        }
        const float mr = P(C, V_mrate, v);
        if ((l.dirp += mr / l.kDir * k.dt) >= 1.f) { l.dirp -= (int)l.dirp; l.dir = rng.u() >= P(C, V_revprob, v) ? 1.f : -1.f; if (o < 0) l.dirp = 0; }
        const float brs = b->samplerate > 0 ? (float)(b->samplerate * k.isr) : 1.f, tg = P(C, V_lrate1 + l.idx, v) * l.dir * brs, pt = P(C, V_pm, v) * P(C, V_pq1 + l.idx, v);
        if (o < 0) { l.pm = l.pmt = pt; l.rate.y = tg; l.lamp.y = P(C, V_lamp1 + l.idx, v); }
        if (pt != l.pmt) { l.pmt = pt; l.pmc = sc_max(1, (int)(P(C, V_plag, v) * k.cr)); l.pms = (pt - l.pm) / l.pmc; }
        if (l.pmc > 0) l.pm = --l.pmc ? l.pm + l.pms : l.pmt;
        float rt = l.rate.to(tg, P(C, V_rateSlew, v), k);
        if (fabsf(rt - tg) < 1e-5f * fabsf(tg)) rt = l.rate.y = tg;
        const float r = clip(rt * l.pm, -48, 48), ra = fabsf(r);

        if (o < 0) { l.at = l.pos[0] = floor(r > 0 ? l.a : l.b); l.hit = false; }
        if (l.hit) {
            l.sw ^= 1;
            l.at = l.pos[l.sw] = floor(r > 0 ? l.a : l.b);
            l.dk[l.sw].t = 0;
        }
        const float x0 = l.xf, sl = clip(ra * l.iw, 33.333333f, 333.33333f) * k.dt;
        l.xf += clip(l.sw - l.xf, -sl, sl);
        const bool h0 = x0 < 1.f || l.xf < 1.f, h1 = x0 > 0 || l.xf > 0;
        l.mx.a = x0 * x0 * (3.f - 2.f * x0);
        l.mx.b = l.xf * l.xf * (3.f - 2.f * l.xf);

        l.et += k.dt;
        l.ev = l.et >= l.ed ? l.e1 : l.e0 + (l.e1 - l.e0) * ease4(l.et / l.ed);
        l.it += k.dt;
        const float in = l.it < l.i1 ? .25f * (expf(4.f * l.it / l.i1) - 1.f) * .018657360f : l.it < l.i1 + l.i2 ? .25f + .75f * (1.f - expf(-3.f * (l.it - l.i1) / l.i2)) * 1.0523957f : 1.f;
        l.ampp = fold01(l.ampp + mr / l.kAmp * k.dt);
        l.panp = fold01(l.panp + mr / l.kPan * k.dt);
        const float fl = vx.fl.y, am = greater(sinf(TAU * l.ampp) * (1.f - fl) + 1.f + fl, 0) * in * l.ev * l.lamp.to(P(C, V_lamp1 + l.idx, v), l.slew, k);
        const float az = sinf(TAU * l.panp) * vx.pw.y, ph = (az * .5f + .5f) * (PI1 * .5f), g = am * (1.f - bm.b * .2929f);
        l.gl.set(cosf(ph) * g);
        l.gr.set(sinf(ph) * g);

        if (l.gl.a + l.gr.a + l.gl.b + l.gr.b > 1e-6f && vx.out.a + vx.out.b > 1e-7f) {
            float y[NB] __attribute__((aligned(16))), z[NB] __attribute__((aligned(16)));
            const f4 jv = {0, 1, 2, 3};
            const bool both = h0 && h1, seam = vx.live && l.buf == vx.buf;
            const float hd = H[v], den = 1.f / (k.sr * .01f * (ra + 1.f));
            for (int h = 0; h < 2; ++h) {
                if (!(h ? h1 : h0)) continue;
                float* q = h && both ? z : y;
                render(l, b, l.pos[h], r, cub, q, n);
                if (seam) {
                    float d = fabsf((float)l.pos[h] - hd);
                    d = lesser(d, F - d);
                    Lag& s = l.dk[h];
                    const float want = clip(d * den - .2f, 0, 1), s0 = s.t == 0 ? want : s.y, ds = (s.to(want, .003f, k) - s0) / n;
                    if (s0 < 1.f || s.y < 1.f) EACH4 st(q + j, ld(q + j) * (s0 + ds * (jv + (float)j)));
                }
            }
            if (both) {
                const float m = l.mx.a, d = l.mx.d(n);
                EACH4 { const f4 p = ld(y + j); st(y + j, p + (ld(z + j) - p) * (m + d * (jv + (float)j))); }
            }
            if (!vx.hot) { vx.hot = true; memset(vx.x, 0, n * 8); }
            f2* x = vx.x;
            const f2 g0 = {l.gl.a, l.gr.a}, dg = {l.gl.d(n), l.gr.d(n)};
            const float bm0 = bm.a, db = bm.d(n);
            if (bm0 + bm.b == 0) { EACH x[j] += y[j] * (g0 + dg * (float)j); }
            else {
                const float tk = k.sr / 3920.f, di = 1.f / (tk + 1.f), kk = 1.2566f * tk * di, cc = .3889f * tk * di, th = fabsf(az) * (PI1 * .5f), c1 = (tk - 1.f) * di;
                l.near.set(sinf(th * -1.2f + 1.1f * PI1) * kk + cc);
                l.far.set(sinf(th * 1.2f + 1.1f * PI1) * kk + cc);
                l.dly.set((th + sinf(th)) * .000255f * k.sr + 1.f);
                l.lv.set(g);
                if (l.dly.a == 0) { l.near.a = l.near.b; l.far.a = l.far.b; l.dly.a = l.dly.b; }
                const float da = l.lv.d(n), dn = l.near.d(n), df = l.far.d(n), dd = l.dly.d(n);
                float fr[NB], nr[NB];
                EACH {
                    const float i = y[j] * (l.lv.a + da * j);
                    l.hy = (i - l.hx) + c1 * l.hy;
                    l.hx = i;
                    nr[j] = l.hz;
                    l.hz = l.hy * (l.near.a + dn * j) + i;
                    fr[j] = l.hy * (l.far.a + df * j) + i;
                }
                bl[id].put(t, fr, n);
                const bool rt = az > 0;
                EACH {
                    const float f = bl[id].lin(t + j, l.dly.a + dd * j), m = bm0 + db * j;
                    const f2 q = y[j] * (g0 + dg * (float)j), h = rt ? (f2){f, nr[j]} : (f2){nr[j], f};
                    x[j] += q + (h - q) * m;
                }
            }
        }

        for (int h = 0; h < 2; ++h) if (h ? h1 : h0) {
            double p = l.pos[h] + (double)r * n;
            if (p >= F) p -= F; else if (p < 0) p += F;
            l.pos[h] = p;
        }
        double p = l.at + (double)r * n;
        if (p >= F) p -= F; else if (p < 0) p += F;
        l.at = p;
        l.hit = l.xf == l.sw && (p < l.a || p > l.b);
        if (pos && l.on && l.ly < stride) pos[v * stride + l.ly] = (float)((p - e) / u);
        if (!l.on && l.et >= l.ed) use[id] = 0;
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
        const bool cub = G[G_quality] <= 0;
        bm.to(G[G_binaural] > 0 ? 1 : 0, .05f, k);
        if (G[G_binaural] <= 0 && bm.b < 1e-4f) bm.b = 0; else if (bm.b > .9999f) bm.b = 1;
        for (int v = 0; v < VN; ++v) {
            Vox& o = vo[v];
            o.pw.to(P(C, V_panwidth, v), .25f, k);
            o.fl.to(P(C, V_ampfloor, v), .25f, k);
            const float ng = o.ng < o.g.y ? o.g.to(o.ng, .02f, k) : o.g.to(o.ng, 1, k);
            o.out.a = o.out.b;
            o.out.b = o.amp.to(P(C, V_vamp, v), P(C, V_vampLag, v), k) * ng;
        }
        if (pos) memset(pos, 0, VN * stride * 4);
        for (int i = 0; i < POOL; ++i) if (use[i]) run(w, i, C, W, H, pos, cub, n);
        for (int v = 0; v < VN; ++v) {
            Vox& o = vo[v];
            if (!o.hot) { if (o.cut.ml.b != 0 || o.cut.mh.b != 0) memset((void*)&o.cut, 0, sizeof o.cut); continue; }
            o.hot = false;
            o.cut.run(o.x, n, P(C, V_cutoff, v), P(C, V_res, v), P(C, V_hpf, v), k);
            const float a = o.out.a, d = o.out.d(n);
            EACH x[j] += o.x[j] * (a + d * j);
        }
        t += n;
    }
};

#pragma once
#include "fx.h"

INL float mix01(float x) { return clip(x, 0, 1); }
INL f2 soft(f2 y) {
    const f2 q = ab(y), h = {.5f, .5f};
    return q <= .5f ? y : y * (q - .25f) / (vmax(q, h) * vmax(q, h));
}
INL float follow(const float* x, float y, float up, float dn, const Clk& k, int n) {
    const float u = expf(-2.3025851f * k.dt / up), d = expf(-2.3025851f * k.dt / dn);
    EACH { const float a = fabsf(x[j]); y = a + (y - a) * (a < y ? d : u); }
    return y;
}

template <int S> INL void apn(Line<S>& l, uint32_t t, const float* in, float* out, uint32_t d, float g, int n) {
    const float* r = l.get(t, d);
    float* w = l.at(t);
    EACH4 { const f4 v = ld(r + j), q = ld(in + j) + g * v; st(w + j, q); st(out + j, v - g * q); }
    l.seal(t, n);
}

INL void split(Svf& a, f2 v, f2& l, f2& h) {
    const f2 z1 = a.z1, z2 = a.z2, u = (a.k1 * z1 - a.p * z2) + a.p * v;
    l = (a.a2 * z1 + (1.f - a.a3) * z2) + a.a3 * v;
    h = (v - 1.4142135f * (a.a1 * z1 - a.a2 * z2 + a.a2 * v)) - l;
    a.z2 = (a.p * z1 + a.k2 * z2) + a.r * v;
    a.z1 = u;
}

void Fx::crush(f2* x) {
    if (!open(F_CRUSH, G[G_bc_mix])) return;
    const float m = mixmod(cr.nm, G[G_bc_mod]), rt = cr.rate.to(G[G_bc_rate], .6f, k) * (cr.nr.to(.25f, rng, k) * .3f + .7f);
    const float ra = lesser(rt * k.isr, 1), bits = G[G_bc_bits], step = exp2f(.999f - bits), inv = 1.f / step;
    f2 w[NB];
    cr.lp.lp(10000, k);
    Keep<Svf> lp(cr.lp);
    EACH {
        if ((cr.cnt += ra) >= 1.f) {
            cr.cnt -= 1.f;
            for (int c = 0; c < 2; ++c) {
                const float v = x[j][c], q = (v + copysignf(step * .5f, v)) * inv;
                cr.last[c] = v - (q - (int)q) * step;
            }
        }
        w[j] = lp(cr.last);
    }
    const Ramp& r = gate[F_CRUSH].r;
    eqp(x, w, mix01(r.a * cr.mp), mix01(r.b * m));
    cr.mp = m;
}

void Fx::reso(f2* x) {
    if (!open(F_RESO, G[G_reso_mix])) return;
    const float dc = G[G_reso_decay];
    float m[NB], o[NB] = {};
    EACH m[j] = sum(x[j]) * .15f;
    EACH4 st(m + j, tanh4(ld(m + j)));
    for (int i = 0; i < 5; ++i) {
        const float f = G[G_reso_f1 + i], a = .5f * (1.f - .1f * i);
        if (f != re.f[i] || dc != re.dc) {
            const double R = exp(-6.907755279 / (dc * k.sr));
            re.f[i] = f;
            re.b1[i] = 4 * R * R * cos(6.283185307 * f * k.isr) / (1 + R * R);
            re.b2[i] = -R * R;
        }
        double y1 = re.y1[i], y2 = re.y2[i];
        const double b1 = re.b1[i], b2 = re.b2[i];
        EACH { const double y = m[j] + b1 * y1 + b2 * y2; o[j] += (float)(y - y2) * a; y2 = y1; y1 = y; }
        re.y1[i] = y1;
        re.y2[i] = y2;
    }
    re.dc = dc;
    const float g = .05f * powf(dc, -.75f);
    EACH4 st(o + j, tanh4(ld(o + j) * g));
    reL.put(t, o, n);
    const float *a = reL.get(t, (uint32_t)(k.sr * .006f)), *b = reL.get(t, (uint32_t)(k.sr * .011f));
    f2 w[NB];
    EACH w[j] = (f2){o[j] + a[j], o[j] + b[j]};
    eqp(F_RESO, x, w);
}

void Fx::eq(f2* x) {
    const float a = G[G_eq_low], b = G[G_eq_mid], c = G[G_eq_high];
    const bool on = gate[F_EQ].on;
    if (!open(F_EQ, a != 0 || b != 0 || c != 0)) return;
    const float l = eq_.l[0].to(a, .05f, k), m = eq_.l[1].to(b, .05f, k), h = eq_.l[2].to(c, .05f, k);
    Sweep* s = eq_.s;
    s[0].ls(110, greater(1.f - .6957f / coshf(l * .0575646f), .6f), l, k);
    s[1].pk(1600, 1.6f / (fabsf(m) * .05f + 1.f), m, k);
    s[2].hs(6500, 1.8f, h, k);
    for (int i = 0; i < 3; ++i) { if (!on) s[i].flat(); s[i].run(x, n); }
    f2 w[NB];
    Keep<Dc> d(eq_.d);
    EACH { const f2 y = clip(x[j] * .4f + .05f, 1); w[j] = x[j] + d(y * (1.f - y * y * .33333f) * 2.5f - .124896f - x[j], .9995f); }
    mix(F_EQ, x, w);
}

void Fx::fold(f2* x) {
    if (!open(F_FOLD, G[G_wf_mix])) return;
    const float pg = exp2f(6.f * G[G_wf_drive]) * .25f, sy = G[G_wf_sym] * .25f, g = powf(pg * 4.f, -.8f);
    f2 w[NB];
    float *p = (float*)x, *q = (float*)w;
    for (int j = 0; j < 2 * n; j += 4) st(q + j, sin1(ld(p + j) * pg + sy));
    Keep<Dc> d(fo.d);
    EACH w[j] = d(w[j], .995f) * g;
    eqp(F_FOLD, x, w);
}

void Fx::ring(f2* x) {
    if (!open(F_RING, G[G_ringmod_mix])) return;
    const float s = G[G_ringmod_sweep], r = G[G_ringmod_rate], s2 = s * s;
    float c[2][NB];
    for (int i = 0; i < 2; ++i) {
        const float f = r * (i ? 1.006f : 1.f) * (1.f + s * .75f * sinf(TAU * ri.sw[i].to(s2 * (i ? 9.96f : 12.f), k))) * k.isr;
        f4 p = {ri.p[i], ri.p[i] + f, ri.p[i] + 2 * f, ri.p[i] + 3 * f};
        EACH4 { st(c[i] + j, sin1(p)); p += 4 * f; }
        ri.p[i] = fold01(ri.p[i] + f * n);
    }
    f2 w[NB];
    EACH w[j] = x[j] * (f2){c[0][j], c[1][j]} * .5f;
    mix(F_RING, x, w);
}

void Fx::shape(f2* x) {
    if (!open(F_SHAPE, G[G_shaper_mix])) return;
    f2 w[NB];
    float *p = (float*)x, *q = (float*)w;
    for (int j = 0; j < 2 * n; j += 4) st(q + j, .5f * sin1(clip(ld(p + j) * 1.5f, 1)));
    eqp(F_SHAPE, x, w);
}

void Fx::glitch(f2* x) {
    const float ratio = G[G_gl_ratio];
    if (!open(F_GLITCH, ratio > 0 ? G[G_gl_mix] : 0)) return;
    glR.put(t, x, n);
    const float lo = G[G_gl_min], hi = G[G_gl_max];
    const int ms = (int)G[G_gl_stutters];
    if (!gl.on) {
        const float idle = (2 + ms) * (lo + hi) * .25f * greater(1.f - ratio, .01f) / greater(ratio, 1e-4f), cool = lesser(idle * .5f, 4);
        if (gl.cool > 0) gl.cool -= n;
        else if (rng.u() < k.dt / greater(idle - cool, 1e-3f)) {
            static const int R[4] = {G_gl_r1, G_gl_r2, G_gl_r3, G_gl_r4};
            const int len = (int)clip(rng.r(lo, hi) * k.sr, 64, 24000);
            gl.on = true;
            gl.len = len;
            gl.ps = rng.u() < G[G_gl_pitch] ? G[R[rng.i(0, 3)]] : 1.f;
            gl.rev = rng.u() < G[G_gl_rev];
            gl.dur = gl.left = (int)(rng.i(2, ms < 2 ? 2 : ms) * len / gl.ps);
            gl.el = 0;
            gl.ph = 0;
            for (int o = 0; o < len;) {
                const uint32_t p = (t + n - len + o) & 32767;
                const int m = sc_min(len - o, 32768 - (int)p);
                memcpy(glS + o, glR.b + p, m * 8);
                o += m;
            }
            glS[len] = glS[len + 1] = glS[len - 1];
            gl.cool = (int)(cool * k.sr);
        }
    }
    gl.g.set(gl.la.to(gl.on, .005f, k) * gate[F_GLITCH].r.b);
    if (gl.g.a + gl.g.b < 1e-5f) return;
    const float len = gl.len, ga = len * G[G_gl_gate], fi = 1.f / clip(ga * .25f, 1, k.sr * .005f), dc = G[G_gl_decay] / greater(gl.dur, 1), d = gl.g.d(n);
    EACH {
        const float r = gl.ph, p = gl.rev ? len - r : r;
        const int i = (int)p;
        const float e = lesser(mix01(r * fi), mix01((ga - r) * fi)) * (1.f - dc * lesser(gl.el, gl.dur)), g = gl.g.a + d * j;
        const f2 w = (glS[i] + (p - i) * (glS[i + 1] - glS[i])) * e;
        x[j] = x[j] * (1.f - g) + w * g;
        if ((gl.ph += gl.ps) >= len) gl.ph -= len;
        ++gl.el;
    }
    if (gl.on && (gl.left -= n) <= 0) gl.on = false;
}

struct DubK { float c, r, m, a, b, d, e, g; };
static DubK dubk(float f, float amt, float k1, float k2) {
    DubK q;
    q.c = 1.f - f;
    const float u = 255.f * q.c * k1;
    q.r = k2 / k1;
    q.m = 1.f / (q.c * k1);
    q.a = .0003518707f * u * u * u; q.b = .061636214f * u * u; q.g = .70576611f * u;
    q.d = .0024453558f * u * u; q.e = .22559948f * u;
    q.r = k2 / k1;
    const float s = amt * .0094440783f * k1 * q.c * f;
    q.a *= s; q.b *= s; q.g *= s;
    return q;
}

void Fx::tape(f2* x) {
    if (!open(F_TAPE, G[G_tape_mix], .005f)) return;
    const float os = k.sr / 44100.f, sh = .596f, g = .6309573f, fd = .046656f * .0011338f * k.sr, fh = .064f * 140.37f, ob = .647214625f * 19600.f * k.isr;
    const float sa = 1.2f / 2.25f * .0094440783f * 2.848f * 2.25f, f1 = (1.f - sh) / os, f3 = sh / os;
    static DubK A, B;
    static float ks = 0;
    if (ks != k.sr) { ks = k.sr; A = dubk(f1, 1.2f / 2.25f, 2.848f * 2.25f, 1.152f * 2.25f); B = dubk(f3, -.8f * g, 2.628f / g, 1.372f / g); }
    const float A1 = sa * A.c * f1 * 1.0019689f, B1 = -.8f * g * .0094440783f * (2.628f / g) * B.c * f3 * 1.0019689f;
    auto dub = [](Dub& s, const DubK& q, float one, f2 v) {
        s.y = (v - s.x1) + q.c * s.y;
        s.x1 = v;
        const f2 h = clip(s.p * q.r + s.y, q.m), m = ab(h);
        s.p = s.y;
        s.i = (m * (m * (m * q.a + q.b) + q.g) + one) / (m * (m * q.d + q.e) + 1.f) + q.c * s.i;
        return h * s.i + v;
    };
    f2 w[NB];
    {
        Keep<Dub> d(ta.d);
        EACH w[j] = dub(d, A, A1, x[j]);
    }
    taL.put(t, w, n);
    for (int c = 0; c < 2; ++c) {
        const float f = ta.n[c].to(fh * .5f, rng, k) * fh * .37f + fh * .61f;
        ta.dl[c].set(greater(fd + fd * sinf(TAU * (ta.o[c].to(f, k) + .5f)), 1));
        if (ta.dl[c].a == 0) ta.dl[c].a = ta.dl[c].b;
    }
    ta.s.b1.bp(60, 1.618f, k);
    ta.s.b2.bp(56.25f, 1.618f, k);
    const Ramp2 dl(ta.dl[0], ta.dl[1], n);
    const float kq = -2.0286058e-6f / (os * os * os), bg = .02178f / os;
    {
        Keep<TapeS> z(ta.s);
        const f2 vo = dup(ob), cap = dup(3.7037037f), k0 = dup(.1f), k1 = dup(.999999f);
        EACH {
            z.sl += vmax(-vo, vmin(vo, taL.cub(t + j, dl[j]) - z.sl));
            f2 s = z.sl;
            const f2 p = z.p1;
            f2 hs = vmin(ab((p + z.h1) * .5f - s), cap);
            hs = hs * (hs * -.03645f + .27f);
            z.h1 = p;
            z.p1 = s;
            s = clip((p - s) * hs + s, 1.0248573f);
            const f2 x2 = s * s;
            s = s * (x2 * (x2 * (x2 * (x2 * (x2 * -.00047305329f + .0041446515f) - .072802057f) + .52730693f) - 1.197833f) + 1.4196539f);
            const f2 q = (z.q1 - s) * hs + s;
            z.q1 = s;
            const f2 lw = ta.last[j];
            z.in = lw * lw + .998f * z.in;
            const f2 kk = vmax(k0, vmin(k1, z.in * kq + 1.f));
            ta.last[j] = z.w1 = kk * (q + z.w1);
            const f2 y = clip(dub(z.d, B, B1, z.b2(z.b1(z.w1)) * bg + q), .9085097f), e = ab((y - z.z1) * .5f);
            z.z1 = y;
            const f2 lim = .94f / (vmax(e, z.e1) * 2.7972026f + 1.f);
            z.e1 = e;
            w[j] = vmax(-lim, vmin(lim, y));
        }
    }
    mix(F_TAPE, x, w);
}

void Fx::reel(f2* x) {
    if (!open(F_REEL, G[G_reel_mix])) return;
    f2 w[NB];
    Keep<Pole> p(rl.p);
    EACH w[j] = p(csoft(x[j] * 4.24f + .1f) - .1495f, .58f) * .612f;
    mix(F_REEL, x, w);
}

void Fx::wobble(f2* x) {
    if (!open(F_WOB, G[G_wobble_mix], .22f)) return;
    woL.put(t, x, n);
    const float r = G[G_wobble_amp] * .2f * sinf(TAU * wo.o1.to(G[G_wobble_rpm] / 60.f, k)) + G[G_flutter_amp] * .1f * sinf(TAU * wo.o2.to(G[G_flutter_freq] + wo.n.to(G[G_flutter_var], rng, k), k));
    wo.x = (wo.x + r * n) * .9999f;
    wo.d.set(clip(.2f * k.sr - wo.x, 4, 32000));
    if (wo.d.a == 0) wo.d.a = wo.d.b;
    const float d = wo.d.d(n);
    f2 w[NB];
    EACH w[j] = woL.cub(t + j, wo.d.a + d * j);
    eqp(F_WOB, x, w);
}

void Fx::genloss(f2* x) {
    if (!open(F_LOSSG, G[G_genloss_mix], .025f)) return;
    const float s = k.sr / 44100.f;
    f2 v[NB];
    EACH v[j] = csoft(x[j] * 1.8f);
    loL.put(t, v, n);
    lo.m.set(132.f * sinf(TAU * lo.a.to(.7f, k)) + 30.f * sinf(TAU * lo.b.to(8, k)) + 529.f);
    if (lo.m.a == 0) lo.m.a = lo.m.b;
    const float dm = lo.m.d(n), m0 = lo.m.a;
    f2 w[NB];
    Keep<Pole> h(lo.h), l(lo.l);
    Keep<Rnd> g(rng);
    float z = lo.n;
    EACH {
        z = g.b() * .108f + .9988f * z;
        const f2 v = loL.lin(t + j, (z + m0 + dm * j) * s);
        w[j] = (l(v - h(v, .988f), .77f) + (f2){g.b(), g.b()} * .0006f) * 1.15f;
    }
    lo.n = z;
    mix(F_LOSSG, x, w);
}

void Fx::octaver(f2* x) {
    const float ms = G[G_sub_mix], mu = G[G_super_mix], dt = G[G_sub_detune], cm = dt * .6f;
    const bool a = open(F_SUB, ms, .09f), b = open(F_SUPER, mu, .09f);
    if (!a && !b) { if (gate[F_SUB].age > 0) { gate[F_SUB].age = 0; zero(ocL); } return; }
    f2 tap[NB];
    float m[NB];
    EACH { tap[j] = x[j]; m[j] = sum(x[j]) * .5f; }
    ocL.put(t, m, n);
    float k0 = 1, k1 = 1;
    static const float base[2] = {.5f, -1.f}, dep[2] = {.0075f, .03f}, gn[2] = {2.5f, 2.1f}, lp[2] = {.89f, .425f};
    for (int q = 0; q < 2; ++q) {
        if (!(q ? b : a)) continue;
        Oct& o = oc[q];
        o.t.to(ms + mu, .04f, k);
        const float s0 = base[q] + (.5f * sinf(TAU * o.o[0].to(.53f, k)) - 1.f) * dt * dep[q], s1 = base[q] + (.5f * sinf(TAU * o.o[1].to(.71f, k) + 1.f) + 1.f) * dt * dep[q];
        const float g = gn[q] / sqrtf(cm * cm + 1.f), c = powf(lp[q], 44100.f * k.isr), dt1 = o.t.d(n);
        const Ramp& r = gate[q ? F_SUPER : F_SUB].r;
        const float dr1 = r.d(n);
        k0 -= r.a * lesser(o.t.a, 1) / greater(o.t.a, 1e-6f);
        k1 -= r.b * lesser(o.t.b, 1) / greater(o.t.b, 1e-6f);
        EACH {
            const float d0 = o.p[0], d1 = o.p[1] >= 2048.f ? o.p[1] - 2048.f : o.p[1] + 2048.f;
            const float e0 = d0 >= 2048.f ? d0 - 2048.f : d0 + 2048.f, e1 = d1 >= 2048.f ? d1 - 2048.f : d1 + 2048.f;
            const float w0 = 1.f - fabsf(d0 - 2048.f) * 4.8828125e-4f, w1 = 1.f - fabsf(d1 - 2048.f) * 4.8828125e-4f;
            const float b0 = ocL.lin(t + j, e0), b1 = ocL.lin(t + j, e1);
            const f2 v = {(ocL.lin(t + j, d0) - b0) * w0 + b0, (ocL.lin(t + j, d1) - b1) * w1 + b1};
            const f2 y = o.lp(csoft((v + swap(v) * cm) * g), c);
            const float tt = o.t.a + dt1 * j;
            x[j] += (y - tap[j] * (lesser(tt, 1) / greater(tt, 1e-6f))) * (r.a + dr1 * j);
            o.p[0] += s0; if (o.p[0] >= 4096.f) o.p[0] -= 4096.f; else if (o.p[0] < 0) o.p[0] += 4096.f;
            o.p[1] += s1; if (o.p[1] >= 4096.f) o.p[1] -= 4096.f; else if (o.p[1] < 0) o.p[1] += 4096.f;
        }
    }
}

void Fx::shimmer(f2* x) {
    if (!open(F_SHIM, G[G_sh_mix])) return;
    const float m = mixmod(sh.nm, G[G_sh_mod]), fb = G[G_sh_fb], win = .5f;
    if (!sh.s[0].init) for (int c = 0; c < 2; ++c) sh.s[c].setup(win, k.sr);
    sh.hp.hp(G[G_sh_hipass], k);
    sh.lp.lp(G[G_sh_lowpass], k);
    float a[2][NB], o[2][NB];
    {
        Keep<Svf> hp(sh.hp);
        EACH { const f2 v = hp(x[j]); a[0][j] = v[0]; a[1][j] = v[1]; }
    }
    f2 p[NB];
    for (int c = 0; c < 2; ++c) {
        shL[c].put(t, a[c], n);
        sh.s[c].run(shL[c], t, o[c], G[G_sh_oct], G[G_sh_pitchv], win * k.sr, 10, rng, n);
        sh.d[c].set(clip((G[G_sh_fbdelay] + .002f * sinf(TAU * sh.o[c].to(c ? .09f : .07f, k) + (c ? PI1 * .5f : 0))) * k.sr, 2, 65000));
        if (sh.d[c].a == 0) sh.d[c].a = sh.d[c].b;
    }
    {
        Keep<Svf> lp(sh.lp);
        EACH p[j] = lp((f2){o[0][j], o[1][j]} + sh.fb[j] * fb);
    }
    shD.put(t, p, n);
    const Ramp& r = gate[F_SHIM].r;
    const Ramp2 d(sh.d[0], sh.d[1], n);
    const float g0 = r.a * sh.mp, dg1 = (r.b * m - g0) / n;
    sh.mp = m;
    EACH { sh.fb[j] = soft(shD.cub(t + j, d[j])); x[j] += p[j] * (g0 + dg1 * j); }
}

void Fx::prism(f2* x) {
    if (!open(F_PRISM, G[G_prism_mix], 0, .05f)) return;
    const float tn = G[G_prism_tone], ring = G[G_prism_ring], f = 400.f * powf(4.5f, tn);
    if (!pr.s[0].init) for (int c = 0; c < 2; ++c) pr.s[c].setup(.08f, k.sr);
    pr.hp.hp(f, k);
    pr.lp.lp(f * 3.f, k);
    pr.lg.lp(14000, k);
    float h[NB], o[2][NB], a[2][NB];
    {
        Keep<Svf> hp(pr.hp), lp(pr.lp);
        EACH h[j] = lp(hp(dup(sum(x[j]) * .5f)))[0];
    }
    pr.am = follow(h, pr.am, .004f, .08f, k, n);
    const float en = pr.en.to(pr.am, expf(-6.9077553f * k.dt / .005f), expf(-6.9077553f * k.dt / .25f));
    const float tr = pr.tr.to(clip(en / greater(pr.sl.to(en, .2f, k), 1e-4f) - 1.1f, 0, 1), expf(-6.9077553f * k.dt / .004f), expf(-6.9077553f * k.dt / .2f));
    prL.put(t, h, n);
    for (int c = 0; c < 2; ++c) pr.s[c].run(prL, t, o[c], c ? 4.f : 2.f, 0, .004f * k.sr, c ? .4f + tn * .6f : 1.f - tn * .6f, rng, n);
    pr.g.set(.75f + tr * .8f);
    {
        const float dg1 = pr.g.d(n), g1 = pr.g.a;
        Keep<Svf> lg(pr.lg);
        EACH h[j] = lg(dup(o[0][j] + o[1][j]))[0] * (g1 + dg1 * j);
    }
    for (int c = 0; c < 2; ++c) {
        const float s = c ? .0061f : .0047f;
        apn(prA[c], t, h, a[c], (uint32_t)(s * k.sr), powf(.001f, s / .05f), n);
    }
    static const float dt[4] = {.0413f, .0517f, .0631f, .0739f}, rt[4] = {.31f, .37f, .43f, .53f};
    float* w[4];
    f4 da, dd, g;
    for (int i = 0; i < 4; ++i) {
        w[i] = prD[i].at(t);
        pr.d[i].set((dt[i] + .0004f * sinf(TAU * pr.o[i].to(rt[i], k) + i)) * k.sr - n);
        if (pr.d[i].a == 0) pr.d[i].a = pr.d[i].b;
        da[i] = pr.d[i].a;
        dd[i] = pr.d[i].d(n);
        g[i] = powf(.001f, dt[i] / ring);
    }
    EACH {
        const f4 q = pr.q[j];
        const float s = q[0] + q[1], d = q[0] - q[1], u = q[2] + q[3], v = q[2] - q[3];
        w[0][j] = (s + u) * .5f + a[0][j]; w[1][j] = (d + v) * .5f + a[1][j]; w[2][j] = (s - u) * .5f - a[0][j]; w[3][j] = (d - v) * .5f - a[1][j];
    }
    for (int i = 0; i < 4; ++i) prD[i].seal(t, n);
    const Ramp& r = gate[F_PRISM].r;
    const float wg = sqrtf(sqrtf(1.f - powf(.001f, .06f / ring))), og = exp2f(tn * 1.2f) * 1.6f, m0 = r.a * r.a * og, dm = (r.b * r.b * og - m0) / n;
    f4 y = pr.z;
    EACH {
        const f4 d = da + dd * (float)j;
        const i4 i = __builtin_convertvector(d, i4);
        const float *p0 = prD[0].get(t + j, i[0] + 1), *p1 = prD[1].get(t + j, i[1] + 1), *p2 = prD[2].get(t + j, i[2] + 1), *p3 = prD[3].get(t + j, i[3] + 1);
        const f4 u = {p0[1], p1[1], p2[1], p3[1]}, v = {p0[0], p1[0], p2[0], p3[0]};
        y = .85f * (u + (d - __builtin_convertvector(i, f4)) * (v - u)) + .15f * y;
        const f4 q = pr.q[j] = y * g;
        x[j] += ((f2){a[0][j], a[1][j]} + (f2){q[0] + q[2], q[1] + q[3]} * wg) * (m0 + dm * j);
    }
    pr.z = y;
}

void Fx::rotate(f2* x) {
    const float s = G[G_rspeed];
    if (!open(F_ROT, s > 0 ? 1 : 0)) return;
    ro.p = fold01(ro.p + s * k.dt);
    ro.c.set(cosf(TAU * ro.p));
    ro.s.set(sinf(TAU * ro.p));
    if (ro.c.a == 0 && ro.s.a == 0) { ro.c.a = ro.c.b; ro.s.a = ro.s.b; }
    const float dc = ro.c.d(n), ds = ro.s.d(n);
    const Ramp& r = gate[F_ROT].r;
    const float r0 = r.a, dr = r.d(n);
    EACH { const float c = ro.c.a + dc * j, q = ro.s.a + ds * j; x[j] += (x[j] * c + swap(x[j]) * (f2){q, -q} - x[j]) * (r0 + dr * j); }
}

void Fx::chorus(f2* x) {
    if (!open(F_STCH, G[G_stchorus_mix], .02f)) return;
    sc.hp.hp(120, k);
    sc.lp.lp(10000, k);
    float m[NB];
    {
        Keep<Svf> hp(sc.hp), lp(sc.lp);
        EACH m[j] = lp(hp(dup(sum(x[j]) * .5f)))[0];
    }
    stL.put(t, m, n);
    float p = sc.o.to(.7f, k) * 4.f;
    sc.d.set(sc.l.to(p < 1 ? p : p < 3 ? 2.f - p : p - 4.f, .06f, k) * .005f * k.sr);
    const Ramp& r = gate[F_STCH].r;
    const float c = .0065f * k.sr, d = sc.d.d(n), m0 = sqrtf(r.a), m1 = sqrtf(r.b), dm = (m1 - m0) / n;
    EACH {
        const float l = sc.d.a + d * j;
        const f2 w = stL.cub(t + j, (f2){c + l, c - l});
        x[j] += (x[j] * -.38f + w * 1.25f) * (m0 + dm * j);
    }
}

void Fx::vibe(f2* x) {
    if (!open(F_VIBE, G[G_vibe_mix], .008f)) return;
    const float df = G[G_vibe_drift];
    if (vi.r == 0) vi.r = rng.r(.4294967f, .6949f);
    vi.p += vi.r * df * df * df * .001f * n;
    if (vi.p >= TAU) { vi.p -= TAU; vi.r = rng.r(.4294967f, .6949f); }
    vi.d[0].set(129.f - 127.f * sinf(vi.p + 3.f));
    vi.d[1].set(129.f - 127.f * cosf(vi.p + 3.f));
    if (vi.d[0].a == 0) { vi.d[0].a = vi.d[0].b; vi.d[1].a = vi.d[1].b; }
    viL.put(t, x, n);
    const Ramp2 d(vi.d[0], vi.d[1], n);
    f2 w[NB];
    EACH w[j] = viL.lin(t + j, d[j]);
    mix(F_VIBE, x, w);
}

void Fx::dimension(f2* x) {
    if (!open(F_DIM, G[G_dimension_mix], .03f)) return;
    di.hp.hp(140, k);
    di.lp.lp(11000, k);
    float m[NB];
    {
        Keep<Svf> hp(di.hp), lp(di.lp);
        EACH m[j] = lp(hp(dup(sum(x[j]) * .5f)))[0];
    }
    diL.put(t, m, n);
    const float a = TAU * di.o[0].to(.5f, k), b = TAU * di.o[1].to(5.5f, k);
    for (int i = 0; i < 3; ++i) {
        const float p = i * TAU / 3.f;
        di.d[i].set((.0105f + .005f * sinf(a + p) + .00045f * sinf(b + p + .5f)) * k.sr);
        if (di.d[i].a == 0) di.d[i].a = di.d[i].b;
    }
    const Ramp& r = gate[F_DIM].r;
    const f4 da = {di.d[0].a, di.d[1].a, di.d[2].a, 1}, dd = {di.d[0].d(n), di.d[1].d(n), di.d[2].d(n), 0};
    const float m0 = sqrtf(r.a), m1 = sqrtf(r.b), dm = (m1 - m0) / n;
    EACH {
        const f4 d = da + dd * (float)j;
        const i4 i = __builtin_convertvector(d, i4);
        const float *a0 = diL.get(t + j, i[0] + 2), *a1 = diL.get(t + j, i[1] + 2), *a2 = diL.get(t + j, i[2] + 2);
        const f4 w = cubic(d - __builtin_convertvector(i, f4), (f4){a0[3], a1[3], a2[3], 0}, (f4){a0[2], a1[2], a2[2], 0}, (f4){a0[1], a1[1], a2[1], 0}, (f4){a0[0], a1[0], a2[0], 0});
        const float w1 = w[1] * .7f;
        x[j] += (x[j] * -.44f + (f2){w[0] + w1 - w[2] * .45f, w[2] + w1 - w[0] * .45f} * 1.19f) * (m0 + dm * j);
    }
}

void Fx::haas(f2* x) {
    if (!open(F_HAAS, G[G_haas], .025f)) return;
    float a[NB];
    EACH a[j] = x[j][1];
    haL.put(t, a, n);
    const float* d = haL.get(t, (uint32_t)(k.sr * .02f));
    f2 w[NB];
    EACH w[j] = (f2){x[j][0], d[j]};
    mix(F_HAAS, x, w);
}

void Fx::ott(f2* x) {
    if (!open(F_OTT, G[G_ott_mix] > 0 ? 1 : 0)) return;
    static const float P[3][6] = {{-33.8f, -40.8f, .0478f, .282f, 10.3f, .15f}, {-30.2f, -41.8f, .0224f, .282f, 5.7f, .1f}, {-35.5f, -40.8f, .0135f, .132f, 10.3f, .02f}};
    Svf* f = ot.f;
    f[0].lp(88.3f, k); f[1].lp(88.3f, k); f[2].hp(88.3f, k);
    f[3].lp(2500, k); f[4].lp(2500, k); f[5].hp(2500, k);
    f[6].ap(2500, 1.4142f, k);
    const float amt = ot.amt.to(G[G_ott_mix], .1f, k);
    f2 b[3][NB], w[NB];
    float cf[3], q0 = ot.pw[0], q1 = ot.pw[1], q2 = ot.pw[2];
    for (int i = 0; i < 3; ++i) cf[i] = expf(-6.9077553f * k.isr / P[i][5]);
    {
        Keep<Svf> s0(f[0]), l0(f[1]), h0(f[2]), s1(f[3]), l1(f[4]), h1(f[5]), ap(f[6]);
        EACH {
            f2 l, r, m, h;
            split(s0, x[j], l, r);
            split(s1, h0(r), m, h);
            b[0][j] = l = ap(l0(l));
            b[1][j] = m = l1(m);
            b[2][j] = h = h1(h);
            q0 = q0 * cf[0] + sum(l * l) * (.5f - .5f * cf[0]);
            q1 = q1 * cf[1] + sum(m * m) * (.5f - .5f * cf[1]);
            q2 = q2 * cf[2] + sum(h * h) * (.5f - .5f * cf[2]);
        }
    }
    ot.pw[0] = q0; ot.pw[1] = q1; ot.pw[2] = q2;
    float ga[3], dg1[3];
    for (int i = 0; i < 3; ++i) {
        const float lv = 4.3429448f * logf(greater(ot.pw[i], 1e-10f)) + 3.f;
        const float g = lesser(P[i][0] - lv, 0) * .985f + clip(P[i][1] - lv, 0, 36) * clip((lv + 90.f) * .05f, 0, 1) * .76f;
        const float s = ot.g[i].to(g, expf(-6.9077553f * k.dt / P[i][3]), expf(-6.9077553f * k.dt / P[i][2]));
        ot.a[i].set(expf((s + P[i][4] + 6.f) * amt * .11512925f));
        ga[i] = ot.a[i].a;
        dg1[i] = ot.a[i].d(n);
    }
    EACH w[j] = b[0][j] * (ga[0] + dg1[0] * j) + b[1][j] * (ga[1] + dg1[1] * j) + b[2][j] * (ga[2] + dg1[2] * j);
    mix(F_OTT, x, w);
}

void Fx::spiral(f2* x) {
    if (!open(F_SPIRAL, G[G_spiral_mix])) return;
    const float d = clip(k.sr * 60.f / greater(G[G_spiral_bpm], 1) * G[G_spiral_div], k.sr * .0348f, k.sr * 2.7f), rise = G[G_spiral_rise], span = 1.f - G[G_spiral_span];
    float e1 = sp.e1, e2 = sp.e2;
    EACH { const float a = fabsf(sum(x[j])) * .5f; e1 = .98f * e1 + a * .02f; e2 = .9992f * e2 + a * .0008f; }
    sp.e1 = e1;
    sp.e2 = e2;
    sp.pk = sp.e1 >= sp.pk ? sp.e1 : sp.e1 + powf(.99995465f, n) * (sp.pk - sp.e1);
    if (sp.last) { sp.ff = true; sp.hold = (int)(.25f * k.cr); }
    if (sp.e1 < sp.pk * .08f) sp.ff = false;
    const bool tr = sp.e1 > sp.e2 * 1.7f + .008f && !sp.ff && sp.hold <= 0;
    if (sp.hold > 0) --sp.hold;
    sp.last = tr;
    sp.dec = tr + expf(-k.dt * (span * span * span * 1.13e-4f + 2.8e-6f) * 44100.f) * sp.dec;
    const float ramp = 1.f - lesser(sp.dec, 1), hi = rise >= .5f ? 1.f : -1.f;
    const float ratio = clip((rise >= .5f ? rise * 2.f : rise + .5f) * (G[G_spiral_glide] * .6f * ramp * hi + 1.f), .25f, clip(d / 1024.f, 1.05f, 4));
    const float fb = G[G_spiral_feedback] * .6f, tn = .97f - G[G_spiral_tone] * .5f;
    if (!sp.init) { sp.init = true; sp.gt[1] = 512; sp.base[0] = sp.base[1] = d; sp.rat[0] = sp.rat[1] = ratio; }
    f2 w[NB], z[NB];
    Keep<Pole> pa(sp.a), pb(sp.b);
    EACH {
        f2 s = dup(0);
        for (int g = 0; g < 2; ++g) {
            if (sp.gt[g] >= 1024) { sp.gt[g] = 0; sp.base[g] = d; }
            const float gt = sp.gt[g], e = lesser(gt, 1024.f - gt) * .001953125f;
            s += spL.lin(t + j, greater(sp.base[g] + gt * (1.f - ratio), NB + 2)) * (e * e * (3.f - 2.f * e));
            ++sp.gt[g];
        }
        const f2 lp = pa(s, tn);
        z[j] = csoft((lp - pb(lp, .987f)) * fb + x[j]);
        w[j] = csoft(x[j] + lp);
    }
    spL.put(t, z, n);
    mix(F_SPIRAL, x, w);
}

void Fx::halo(f2* x) {
    if (!open(F_HALO, G[G_halo_mix], 0, .05f)) return;
    const float w0 = -TAU * k.isr, sat = G[G_halo_sat], a = sat * sat * sat * 2.f + .6667f, ia = 1.f / a, fb = G[G_halo_fb], rate = G[G_halo_rate], dp = G[G_halo_depth];
    const float sn = sinf(logf(rate * 10.f) * 1.364376f - .8988f), dh = sn * sn * .7853982f, al = .0986f - dh, ar = .0986f + dh;
    const float hc = lesser(expf(w0 * G[G_halo_lowcut]), .99999f), lp = expf(w0 * G[G_halo_tone]), ci = expf(w0 * 8750.f * powf(.31143f, sat)), c6 = expf(w0 * 670.f);
    const float tm = ha.t.to(G[G_halo_time], .5f, k), ph = TAU * ha.o.to(rate, k), m0 = cosf(ph) * dp, m1 = sinf(ph) * dp;
    ha.d[0].set((tm * .75f + m0 * .005f) * k.sr);
    ha.d[1].set((tm * .75f + m1 * .005f) * k.sr);
    ha.d[2].set((tm + (m0 * cosf(al) + m1 * sinf(al)) * .0075f) * k.sr);
    ha.d[3].set((tm + (m0 * cosf(ar) + m1 * sinf(ar)) * .51f * .0075f) * k.sr);
    for (int i = 0; i < 4; ++i) { Ramp& r = ha.d[i]; r.b = greater(r.b, 1); if (r.a == 0) r.a = r.b; }
    const Ramp2 da(ha.d[0], ha.d[1], n), db(ha.d[2], ha.d[3], n);
    f2 s[NB], u[NB];
    const float i3 = ia * -.33333f;
    {
    Keep<Pole> p1(ha.s1), p2(ha.s2), p3(ha.s3);
    EACH {
        const f2 c = clip(x[j] * a, 1);
        const f2 v = p2(p1(c * (c * c * i3 + ia), ci), ci);
        s[j] = p3(v, c6) * .206f + v * .794f;
        u[j] = ha.fa[j] * fb + s[j];
    }
    }
    hA.put(t, u, n);
    Keep<Pole> p1(ha.a), p2(ha.b);
    Keep<Dc> d1(ha.da), d2(ha.db);
    EACH {
        ha.fa[j] = d1(p1(hA.lin(t + j, da[j]), lp), hc);
        u[j] = ha.fb[j] * fb - s[j] - ha.fa[j] * .5f;
    }
    hB.put(t, u, n);
    const Ramp& r = gate[F_HALO].r;
    const float g0 = r.a * r.a * 1.45f, dg1 = (r.b * r.b * 1.45f - g0) / n;
    EACH {
        ha.fb[j] = d2(p2(hB.lin(t + j, db[j]), lp), hc);
        const f2 w = (ha.fa[j] + ha.fb[j]) * (g0 + dg1 * j);
        dly[j] += w;
        x[j] += w;
    }
}

void Fx::delay(f2* x) {
    if (!open(F_DELAY, G[G_d_mix])) return;
    const float wr = G[G_d_wrate], tm = G[G_d_time], ster = G[G_d_stereo];
    const float r2 = wr * (1.f + de.n1.to(.13f, rng, k) * .18f), dr1 = de.n2.to(wr * .15f, rng, k) * .35f;
    const float bs = (sinf(TAU * de.o[0].to(wr * .6f, k)) + sinf(TAU * de.o[1].to(wr * .63f, k))) * .5f;
    const float wb = sinf(TAU * de.o[2].to(r2 + dr1 * .6f, k)) * (de.n3.to(wr * .1775f, rng, k) * .35f + .85f) * .25f;
    if (rng.u() < wr * 4.7f * k.dt) de.latch = rng.b();
    const float md = G[G_d_wdepth] * (bs * .4f + dr1 + wb + de.latch * .08f);
    for (int c = 0; c < 2; ++c) {
        de.d[c].set(clip((de.t[c].to(c ? tm * G[G_d_ratio] : tm, .7f, k) + md) * k.sr, 2, lesser(5 * k.sr, 262000)));
        if (de.d[c].a == 0) de.d[c].a = de.d[c].b;
    }
    de.hp.hp(G[G_d_hpf], k);
    de.lp.lp(G[G_d_lpf], k);
    const float fg = 1.35f * (1.f - ster * .35f) * G[G_d_fb];
    f2 v[NB];
    float m[NB];
    {
        Keep<Svf> hp(de.hp), lp(de.lp);
        EACH { v[j] = x[j] + soft(swap(lp(hp(de.fb[j]))) * fg); m[j] = sum(x[j]); }
    }
    deL.put(t, v, n);
    de.am = follow(m, de.am, .005f, .05f, k, n);
    const float duck = de.dk.to(1.f - clip(sqrtf(de.am) * G[G_d_duck] * 6.f, 0, 1), expf(-6.9077553f * k.dt / .15f), expf(-6.9077553f * k.dt / .02f));
    const float pn = (clip((sinf(TAU * de.o[3].to(.5f / greater(tm, .1f), k)) + de.n4.to(.4f, rng, k) * .3f) * (ster * .77f), -1, 1) + 1.f) * (PI1 * .25f);
    de.b[0].set(cosf(pn));
    de.b[1].set(sinf(pn));
    de.g.set(gate[F_DELAY].r.b * 1.8f * duck);
    const Ramp2 d(de.d[0], de.d[1], n), b(de.b[0], de.b[1], n);
    const float g0 = de.g.a, dg1 = de.g.d(n);
    EACH {
        const f2 y = deL.cub(t + j, d[j]) * b[j], w = y * (g0 + dg1 * j);
        de.fb[j] = y;
        dly[j] += w;
        x[j] += w;
    }
}

template <int S> INL void apl(Line<S>& l, uint32_t t, const float* in, float* out, const Ramp& r, float g, int n) {
    const float d = r.d(n), a = r.a;
    float w[NB];
    EACH { const float v = l.lin(t + j, a + d * j), y = in[j] + g * v; w[j] = y; out[j] = v - g * y; }
    l.put(t, w, n);
}

void Fx::plate(f2* x, float mx) {
    if (!open(F_PLATE, mx, 0, .05f)) return;
    const float r = k.sr / 29761.f, fz1 = pl.fz.to(G[G_rev_freeze], .1f, k), nf = 1.f - fz1, dc = G[G_rev_decay], dk = dc + (.9999f - dc) * fz1, dm = G[G_rev_damp] * nf, em = 1.f - dm;
    const float mr = G[G_rev_mrate], md = pl.md.to(lesser(G[G_rev_mdepth] * .005f / greater(mr, .05f), .03f), .5f, k), se = 1.f - pl.ser.to(G[G_rev_series], .05f, k);
    f2 v[NB];
    float a[4][NB], b[3][NB], c[2][NB];
    pl.hp.hp(80, k);
    {
        Keep<Svf> hp(pl.hp);
        EACH v[j] = hp(x[j] - dly[j] * se) * nf;
    }
    pre[0].put(t, v, n);
    const f2* p = pre[0].get(t, (uint32_t)(clip(G[G_rev_pre], 0, .25f) * k.sr));
    EACH { c[0][j] = p[j][0]; c[1][j] = p[j][1]; }
#define L(x) (uint32_t)((x) * r)
    for (int i = 0; i < 2; ++i) {
        apn(pi1[i], t, c[i], c[i], i ? L(151) : L(142), .75f, n);
        apn(pi1[2 + i], t, c[i], c[i], i ? L(113) : L(107), .75f, n);
        apn(pi2[i], t, c[i], c[i], i ? L(397) : L(379), .625f, n);
        apn(pi2[2 + i], t, c[i], c[i], i ? L(289) : L(277), .625f, n);
        pl.d[i].set((i ? 908 : 672) * r + md * (1.f + sinf(TAU * pl.o[i].to(mr * (i ? .89f : 1.f) * (pl.n[i].to(.13f, rng, k) * .4f + 1.f), k) + (i ? 1.6f : 0))) * k.sr);
        if (pl.d[i].a == 0) pl.d[i].a = pl.d[i].b;
    }
    const float *s0 = pa[1].get(t, L(4453)), *s1 = pb[1].get(t, L(4217)), *a4 = pa[3].get(t, L(3720)), *b4 = pb[3].get(t, L(3163));
    const Ramp2 d(pl.d[0], pl.d[1], n);
    f2 z = pl.z, q[NB];
    float *wa = pa[1].at(t), *wb = pb[1].at(t);
    EACH {
        z = em * (f2){s0[j], s1[j]} + dm * z;
        a[1][j] = z[0] * dk;
        b[1][j] = z[1] * dk;
        const f2 y = pc.cub(t + j, d[j]), u = (f2){c[1][j] + pl.fb[j] * dk, c[0][j] + a4[j] * dk} - .7f * y, o = y + .7f * u;
        q[j] = u;
        wa[j] = a[0][j] = o[0];
        wb[j] = b[0][j] = o[1];
    }
    pl.z = z;
    pc.put(t, q, n);
    pa[1].seal(t, n);
    pb[1].seal(t, n);
    memcpy(a[3], a4, n * 4);
    memcpy(pl.fb, b4, n * 4);
    apn(pa[2], t, a[1], a[2], L(1800), .5f, n);
    pa[3].put(t, a[2], n);
    apn(pb[2], t, b[1], b[2], L(2656), .5f, n);
    pb[3].put(t, b[2], n);
    const float *b27 = pb[1].get(t, L(2700)), *a19 = pa[1].get(t, L(1990)), *a33 = pa[1].get(t, L(3300)), *b21 = pb[1].get(t, L(2100)), *b02 = pb[3].get(t, L(200));
#undef L
    pl.g.set(gate[F_PLATE].r.b * .71f * sqrtf(1.f - dc * dc * dc * dc));
    const float g = pl.g.a, dg1 = pl.g.d(n);
    EACH x[j] += (f2){b[0][j] + b27[j] + pl.fb[j] - a19[j] - a[1][j] - b[2][j], a[0][j] + a33[j] + a[3][j] - a[2][j] - b21[j] - b02[j]} * (g + dg1 * j);
}

void Fx::bib(f2* x, float mx) {
    if (!open(F_BIB, mx, 0, .05f)) return;
    const float r = k.sr / 24000.f, fz1 = bi.fz.to(G[G_rev_freeze], .1f, k), nf = 1.f - fz1, g = lesser(powf(G[G_rev_decay], 1.2372f) * 1.0493f, 1), gd = (1.f - g) * fz1 + g, g3 = (1.f - g * .954f) * fz1 + g * .954f, dm = powf(G[G_rev_damp], .738f) * nf;
    const float mr = G[G_rev_mrate], md = bi.md.to(lesser(G[G_rev_mdepth] * .0022222f / greater(mr, .05f), .012f), .5f, k) * k.sr, se = 1.f - bi.ser.to(G[G_rev_series], .05f, k), sm = G[G_rev_shim];
    const float p0 = TAU * bi.o[0].to(mr * .33514f, k), p1 = TAU * bi.o[1].to(mr * 1.04914f, k);
    const float m[4] = {(cosf(p0) + 1.f) * md, (sinf(p0) + 1.f) * md, (cosf(p1) + 1.f) * md, (sinf(p1) + 1.f) * md};
    const float e = k.dt * 11.71875f, sg = lesser(sm * sm * 3.125f / (sqrtf(sqrtf(greater(1.f - g, 0))) * -4.f + 5.f), .85f) * nf / (1.f - e - e);
    if (!bi.init) { bi.init = true; bi.saw[1] = -1; bi.rnd[0] = rng.r(.0853542f, .1706462f); bi.rnd[1] = rng.r(.0853542f, .1706462f); }
    const bool ng = sm < 0;
    for (int i = 0; i < 2; ++i) {
        bool w = false;
        if ((bi.saw[i] += e) >= 1.f) { bi.saw[i] -= 2.f; bi.rnd[i] = rng.r(.0853542f, .1706462f); w = true; bi.low = bi.dn[0] | bi.dn[1]; }
        if (bi.dn[i] != ng && (w || bi.sw[i].b == 0)) { bi.dn[i] = ng; bi.low |= ng; w = true; }
        bi.sd[i].set(clip((bi.rnd[i] - k.dt + bi.saw[i] * (bi.dn[i] ? .0426667f : -.0853333f)) * k.sr, 1, 16000));
        if (w || bi.sd[i].a == 0) bi.sd[i].a = bi.sd[i].b;
        bi.sw[i].set(greater(1.f - e - fabsf(bi.saw[i]), 0) * sg);
    }
    const float base[4] = {672 * r, 908 * r, 1860 * r, 1581 * r - n};
    for (int i = 0; i < 4; ++i) { bi.d[i].set(base[i] - m[i]); if (bi.d[i].a == 0) bi.d[i].a = bi.d[i].b; }
    f2 v[NB];
    bi.lp.lp(10500, k);
    EACH v[j] = x[j] - dly[j] * se;
    pre[1].put(t, v, n);
    const f2* p = pre[1].get(t, (uint32_t)(clip(G[G_rev_pre], 0, .25f) * k.sr));
    float il[NB], ir[NB], T[NB], a1[NB], a2[NB], a3[NB], a4[NB], b1[NB], b2[NB], b3[NB], q[NB], T2[NB];
    {
        Keep<Svf> lp(bi.lp);
        EACH { const f2 y = lp(p[j]) * (nf * .125f); il[j] = y[0]; ir[j] = y[1]; T[j] = y[0] + y[1]; }
    }
#define L(x) (uint32_t)((x) * r)
    apn(bt[0], t, T, T, L(142), -.5f, n);
    EACH T[j] += il[j] - ir[j];
    apn(bt[1], t, T, T, L(107), -.5f, n);
    apn(bt[2], t, T, T, L(379), -.5f, n);
    apn(bt[3], t, T, T, L(277), -.5f, n);
    const float *w0 = bW[0].get(t, L(2226)), *w1 = bW[1].get(t, L(2108));
    const float dd3 = bi.d[3].d(n), dd2 = bi.d[2].d(n), dcf = fz1 * .0315f + .968f, up = expf(-2.3025851f * k.isr / .018f), dn = expf(-2.3025851f * k.isr / 8.f), em = 1.f - dm;
    float u[NB];
    {
        Keep<Rec> s(bi.r);
        const float e0 = bi.d[3].a;
        EACH {
            s.z = em * (f2){w1[j], w0[j]} + dm * s.z;
            q[j] = s.z[0] + ir[j] * .5f;
            u[j] = s.z[1] * gd + il[j] * .5f;
            b2[j] = bL[1].lin(t + j, e0 + dd3 * j);
            const float y = b2[j] * g3;
            s.dy = (y - s.dx) + dcf * s.dy;
            s.dx = y;
            const float h = fabsf(s.dy), m = h < s.am ? dn : up;
            s.am = (1.f - m) * h + m * s.am;
            T2[j] = T[j] + s.dy * (.25f / greater(s.am, .25f));
        }
    }
    apn(bL[0], t, q, b1, L(2656), -.5f, n);
    bL[1].put(t, b1, n);
    apl(bL[2], t, T2, a1, bi.d[0], -.5f, n);
    apn(bt[4], t, a1, a2, L(95), -.5f, n);
    apn(bL[3], t, u, a3, L(1800), -.5f, n);
    bL[4].put(t, a3, n);
    const float e1 = bi.d[2].a;
    EACH { a4[j] = bL[4].lin(t + j, e1 + dd2 * j); q[j] = a4[j] * gd + T[j]; }
    apl(bL[5], t, q, b3, bi.d[1], -.5f, n);
#undef L
    const Ramp2 sd(bi.sd[0], bi.sd[1], n), sw(bi.sw[0], bi.sw[1], n);
    const f2 lo = {(float)bi.dn[0], (float)bi.dn[1]}, hi = 1.f - lo;
    const bool low = bi.low;
    if (low) bi.hp.hp(60, k);
    float *y0 = bW[0].at(t), *y1 = bW[1].at(t);
    Keep<Svf> hp(bi.hp);
    EACH {
        const f2 d = sd[j] + (float)n, g = sw[j];
        const uint32_t i0 = (uint32_t)d[0], i1 = (uint32_t)d[1];
        const float *p0 = bW[0].get(t + j, i0 + 1), *p1 = bW[0].get(t + j, i1 + 1), *q0 = bW[1].get(t + j, i0 + 1), *q1 = bW[1].get(t + j, i1 + 1);
        const f2 fr = d - (f2){(float)i0, (float)i1}, u = {p0[1], p1[1]}, v = {q0[1], q1[1]};
        const f2 a = (u + fr * ((f2){p0[0], p1[0]} - u)) * g, b = (v + fr * ((f2){q0[0], q1[0]} - v)) * g;
        f2 z = low ? (f2){a2[j], b3[j]} + (f2){sum(a * hi), sum(b * hi)} + hp((f2){sum(a * lo), sum(b * lo)}) : (f2){a2[j] + a[0] + a[1], b3[j] + b[0] + b[1]};
        z = clip(z, 1.41421f);
        z = z * (1.f - z * z * .1666667f);
        y0[j] = z[0];
        y1[j] = z[1];
    }
    bW[0].seal(t, n);
    bW[1].seal(t, n);
    bi.g.set(gate[F_BIB].r.b * 3.9f * sqrtf(1.f - g * g * g * g * .85f));
    const float gg = bi.g.a, dg1 = bi.g.d(n);
    EACH x[j] += (f2){a1[j] + a3[j] + b2[j], a2[j] + a4[j] + b1[j]} * (gg + dg1 * j);
}

static const float kTap[36] = {19, 23, 24, 29, 41, 43, 47, 70, 73, 79, 113, 127, 131, 151, 181, 222, 239, 302, 384, 445, 460, 632, 635, 830, 1327, 1449, 1657, 1880, 1903, 2083, 2114, 2178, 2801, 2990, 3309, 3425};
static const float kCity[12][6] = {{1449, 1657, 2083, 113, 151, 181}, {830, 2178, 3309, 635, 1880, 3425}, {29, 1327, 79, 445, 70, 460}, {23, 47, 73, 239, 1495, 2801}, {19, 43, 384, 302, .5f, 24}, {1903, 41, 2114, 632, 127, 222}, {1903, 19, 23, 29, 830, 1449}, {41, 43, 47, 1327, 2178, 1657}, {2114, 384, 73, 79, 3309, 2083}, {632, 302, 239, 445, 635, 113}, {127, 131, 2990, 70, 1880, 151}, {222, 24, 2801, 460, 3425, 181}};

void Fx::city(f2* x, float mx) {
    if (!open(F_CITY, mx, 0, .05f)) return;
    const float r = k.sr / 24000.f;
    if (!ci.init) {
        ci.init = true;
        uint32_t o = 0;
        for (int b = 0; b < 12; ++b) for (int c = 0; c < 6; ++c) {
            Tight& q = cl[b][c];
            q.d = (uint32_t)(kCity[b][c] * r);
            uint32_t s = 128;
            while (s < q.d + NB) s <<= 1;
            if (o + s + NB > sizeof cp / 4) { s = 128; o = 0; q.d = 32; }
            q.o = o;
            q.m = s - 1;
            o += s + NB;
        }
    }
    const float fz1 = ci.fz.to(G[G_rev_freeze], .1f, k), nf = 1.f - fz1, gb = powf(G[G_rev_decay], 1.314f), se = 1.f - ci.ser.to(G[G_rev_series], .05f, k), ps = ci.pos.to(G[G_rev_pos], .5f, k) * 27.f;
    f2 v[NB];
    EACH v[j] = x[j] - dly[j] * se;
    pre[2].put(t, v, n);
    const f2* p = pre[2].get(t, (uint32_t)(clip(G[G_rev_pre], 0, .25f) * k.sr));
    float i0[2][NB], e[2][NB], u[2][NB];
    EACH { const f2 y = p[j] * nf; i0[0][j] = y[0]; i0[1][j] = y[1]; }
    for (int c = 0; c < 2; ++c) ci.am[c] = follow(i0[c], ci.am[c], .01f, .1f, k, n);
    const float am = 1.f - lesser(greater(ci.am[0], ci.am[1]), 1), tg = lesser(gb + (1.f - am * am * am) * .4228f, .97868f), sr1 = 23.f * k.dt;
    ci.sl += clip(tg - ci.sl, -sr1, sr1);
    ci.ns = rng.b() * .111f * .297f + .703f * ci.ns;
    ci.g.set((ci.sl + ci.ns) * nf + fz1 * .99995f);
    static const int off[9] = {3, 7, 8, 2, 4, 6, 0, 1, 5}, ix[2][3][3] = {{{0, 1, 2}, {3, 4, 5}, {6, 7, 8}}, {{2, 5, 8}, {1, 4, 7}, {0, 3, 6}}};
    for (int i = 0; i < 9; ++i) {
        const float q = ps + off[i];
        const int a = sc_min((int)q, 34);
        ci.tp[i].set((kTap[a] + (q - a) * (kTap[a + 1] - kTap[a])) * r);
        if (ci.tp[i].a == 0) ci.tp[i].a = ci.tp[i].b;
    }
    const float g = ci.g.a, dg1 = ci.g.d(n);
    const f4 jv = {0, 1, 2, 3};
    for (int c = 0; c < 2; ++c) {
        float h[3][NB], w[3][NB];
        for (int s = 0; s < 3; ++s) {
            for (int q = 0; q < 3; ++q) {
                Line<8192>& l = cE[c * 7 + (s ? 1 + (s - 1) * 3 + q : 0)];
                if (s) l.put(t, w[q], n); else if (!q) l.put(t, i0[c], n);
                const Ramp& tp = ci.tp[ix[c][s][q]];
                if (tp.a == tp.b) {
                    const uint32_t i = (uint32_t)tp.a;
                    const float f = tp.a - i, *z = l.get(t, i + 1);
                    EACH4 { const f4 a = ld(z + j + 1); st(h[q] + j, a + f * (ld(z + j) - a)); }
                } else { const float d = tp.d(n); EACH h[q][j] = l.lin(t + j, tp.a + d * j); }
            }
            if (s < 2) EACH4 { const f4 a = ld(h[0] + j), b = ld(h[1] + j), d = ld(h[2] + j), m = (a + b + d) * (-2.f / 3.f); st(w[0] + j, a + m); st(w[1] + j, b + m); st(w[2] + j, d + m); }
        }
        EACH4 { const f4 a = ld(h[0] + j) - 2.f * (ld(h[1] + j) + ld(h[2] + j)); st(e[c] + j, a); st(u[c] + j, ld(i0[c] + j) + a * .5625f); }
    }
    float o[2][NB];
    const float *R[6];
    float *W[6], *D[2] = {o[1], o[0]};
    for (int c = 0; c < 6; ++c) R[c] = cq[c].get(t, (uint32_t)(kCity[0][c] * r));
    const float *in[2] = {u[0], u[1]};
    for (int b = 1; b < 13; ++b) {
        const bool last = b == 12;
        for (int c = 0; c < 6; ++c) W[c] = last ? cq[c].at(t) : cp + cl[b][c].o + (t & cl[b][c].m);
        if (b == 6 || last) {
            const int s = last;
            float q[NB + 2];
            float* d = D[s];
            const float* w = in[s];
            q[0] = ci.o1[s][0]; q[1] = ci.o1[s][1];
            EACH4 {
                const f4 gn = g + dg1 * (jv + (float)j), a = ld(R[0] + j), y = ld(w + j), m = (a + ld(R[1] + j) + ld(R[2] + j) + ld(R[3] + j) + ld(R[4] + j) + ld(R[5] + j)) * (-1.f / 3.f), z = m * gn + y;
                st(d + j, a + m); st(q + 2 + j, a + m);
                for (int c = 0; c < 5; ++c) st(W[c] + j, ld(R[c + 1] + j) * gn + z);
            }
            EACH4 { const f4 gn = g + dg1 * (jv + (float)j); st(W[5] + j, (ld(d + j) + ld(q + j)) * (gn * .5f) + ld(w + j)); }
            ci.o1[s][0] = d[n - 2]; ci.o1[s][1] = d[n - 1];
        } else EACH4 {
            const f4 a = ld(R[0] + j), b = ld(R[1] + j), c = ld(R[2] + j), d = ld(R[3] + j), f = ld(R[4] + j), h = ld(R[5] + j), m = ((a + b) + (c + d) + (f + h)) * (-1.f / 3.f);
            st(W[0] + j, a + m); st(W[1] + j, b + m); st(W[2] + j, c + m); st(W[3] + j, d + m); st(W[4] + j, f + m); st(W[5] + j, h + m);
        }
        for (int c = 0; c < 6; ++c) {
            if (last) { cq[c].seal(t, n); continue; }
            const Tight& q = cl[b][c];
            float* l = cp + q.o;
            const uint32_t w = t & q.m;
            if (w < (uint32_t)NB) memcpy(l + q.m + 1 + w, l + w, n * 4);
            R[c] = l + ((t - q.d) & q.m);
        }
    }
    ci.lp.lp(7000, k);
    ci.gn.set(gate[F_CITY].r.b * sqrtf(greater(1.f - gb * gb, 0)));
    const float ga = ci.gn.a, dg2 = ci.gn.d(n);
    Keep<Svf> lp(ci.lp);
    EACH x[j] += lp((f2){o[0][j] * -.89f + e[0][j] * .3516f, o[1][j] * -.89f + e[1][j] * .3516f}) * (ga + dg2 * j);
}

void Fx::width(f2* x) {
    const float w = clip(G[G_m_width], 0, 2);
    Ramp& r = wid;
    r.to(w, .05f, k);
    if (w == 1.f && fabsf(r.b - 1.f) < 1e-4f) { r.b = 1; return; }
    const float d = r.d(n);
    EACH { const f2 m = (x[j] + swap(x[j])) * .5f; x[j] = m + (x[j] - m) * (r.a + d * j); }
}

void Fx::next(f2* x) {
    crush(x); reso(x); eq(x);
    const bool late = G[G_tilt_pos] > 0;
    if (tl[0].to(late ? 0 : G[G_tilt], k)) tl[0].run(x, n);
    fold(x); ring(x); shape(x); glitch(x); tape(x); reel(x); wobble(x); genloss(x); octaver(x);
    shimmer(x); prism(x); rotate(x); chorus(x); vibe(x); dimension(x); haas(x); ott(x);
    if (tl[1].to(late ? G[G_tilt] : 0, k)) tl[1].run(x, n);
    const bool f = G[G_filter_pos] > 0;
    cut.run(x, n, f ? G[G_f_cut] : 2e4f, G[G_f_res], f ? G[G_f_hpf] : 20, k);
    level.to(G[G_master], .05f, k);
    { const float a = level.a, d = level.d(n); EACH x[j] *= a + d * j; }
    zero(dly);
    spiral(x); halo(x); delay(x);
    const int s = (int)G[G_rev_sel];
    const float m = G[G_rev_mix];
    plate(x, s == 0 ? m : 0); bib(x, s == 1 ? m : 0); city(x, s == 2 ? m : 0);
    t += n;
}

#include "layers.h"
#include "effects.h"

static InterfaceTable* ft;
static const int NW = VN * LN * 2;

struct Core { Layers la; Fx fx; float rep; };
struct GrainsCore : Unit { Core* c; float *C, *W, *G, *H; };

static void silent(Unit* unit, int n) { ClearUnitOutputs(unit, n); }

static void GrainsCore_next(GrainsCore* unit, int N) {
    Core& c = *unit->c;
    const float *G = unit->G, *a = IN(0), *b = IN(1);
    float pos[VN * LN];
    f2 x[NB] __attribute__((aligned(16))), mon[NB];
    c.fx.G = G;
    const int n = c.fx.n;
    const bool rep = (c.rep += n * c.fx.k.isr * clip(G[G_report_rate], 1, 60)) >= 1.f;
    if (rep) c.rep = c.rep >= 2.f ? 0 : c.rep - 1.f;
    memset(x, 0, sizeof x);
    memset(mon, 0, sizeof mon);
    if (c.la.record(unit->mWorld, a, b, mon, G, unit->H, n)) SendNodeReply(&unit->mParent->mNode, 0, "/grlv", 3, c.la.msg);
    c.la.next(unit->mWorld, x, unit->C, unit->W, G, unit->H, rep ? pos : 0, n);
    if (rep) SendNodeReply(&unit->mParent->mNode, c.la.stride, "/grst", VN * c.la.stride, pos);
    c.fx.next(x);
    float *p = OUT(0), *q = OUT(1), *u = OUT(2), *v = OUT(3);
    EACH { c.la.tap[j] = x[j]; u[j] = x[j][0]; v[j] = x[j][1]; }
    c.fx.width(x);
    EACH x[j] += mon[j];
    c.fx.limit(x);
    EACH { p[j] = x[j][0]; q[j] = x[j][1]; }
}

static_assert(sizeof(Core) + 64 <= MEM * 4, "raise mem in engine_grains.sc");

static void GrainsCore_Ctor(GrainsCore* unit) {
    World* w = unit->mWorld;
    const int b = (int)IN0(3);
    unit->c = 0;
    if (b >= 0 && b < (int)w->mNumSndBufs) {
        const SndBuf& s = w->mSndBufs[b];
        if (s.data && (size_t)s.samples * 4 >= sizeof(Core) + 64) unit->c = (Core*)(((size_t)s.data + 63) & ~(size_t)63);
    }
    if (!unit->c || BUFLENGTH > NB) { unit->c = 0; SETCALC(silent); silent(unit, 1); return; }
    unit->C = w->mControlBus + (int)IN0(2);
    unit->W = unit->C + NV * VN;
    unit->G = unit->W + NW;
    unit->H = unit->G + NG;
    unit->c->la.reset(SAMPLERATE, BUFLENGTH);
    unit->c->fx.reset(SAMPLERATE, BUFLENGTH);
    SETCALC(GrainsCore_next);
    for (int i = 0; i < 4; ++i) OUT0(i) = 0;
}

#define CMD(name, ...) static void c_##name(Unit* q, sc_msg_iter* m) { \
    GrainsCore* unit = (GrainsCore*)q; \
    if (!unit->c) return; \
    Layers& L = unit->c->la; \
    const int v = m->geti(-1), a = m->geti(0); \
    __VA_ARGS__ }
#define VOX if (v < 0 || v >= VN) return;
CMD(buf, VOX L.load(v, a, .3f, 1);)
CMD(on, VOX L.active(v, a > 0);)
CMD(n, VOX L.count(v, a);)
CMD(seed, L.reseed(v);)
CMD(move, VOX if (a >= 0 && a < VN && a != v) L.move(v, a, unit->C, unit->W, unit->H);)
CMD(geom, L.stride = sc_max(1, sc_min(a, LN));)
CMD(live, if (v < 0) { L.unlive(); return; } VOX const int keep = m->geti(0), pk = m->geti(-1); L.live(unit->mWorld, v, a, keep > 0, pk);)

static void peaks(World* w, SndBuf* buf, sc_msg_iter* msg) {
    const int b = msg->geti();
    if (b < 0 || b >= (int)w->mNumSndBufs || !buf->data) return;
    const SndBuf& s = w->mSndBufsNonRealTimeMirror[b];
    for (int c = 0; c < COLS && c < buf->samples; ++c) {
        float m = 0;
        if (s.data) for (int64 i = (int64)c * s.frames / COLS * s.channels, e = (int64)(c + 1) * s.frames / COLS * s.channels; i < e; ++i) m = greater(m, fabsf(s.data[i]));
        buf->data[c] = m;
    }
}

static void fold(World* w, SndBuf* buf, sc_msg_iter* msg) {
    const int b = msg->geti();
    int64 p = msg->geti();
    if (b < 0 || b >= (int)w->mNumSndBufs || !buf->data) return;
    const SndBuf& s = w->mSndBufsNonRealTimeMirror[b];
    if (!s.data || s.frames < 1) return;
    p %= s.frames;
    if (p < 0) p += s.frames;
    for (int i = 0; i < buf->frames; ++i) {
        const float* d = s.data + p * s.channels;
        const float x = s.channels > 1 ? (d[0] + d[1]) * .5f : d[0];
        for (int c = 0; c < buf->channels; ++c) buf->data[(int64)i * buf->channels + c] = x;
        if (++p >= s.frames) p = 0;
    }
}

PluginLoad(Grains) {
    ft = inTable;
    DefineSimpleCantAliasUnit(GrainsCore);
#define REG(x) DefineUnitCmd("GrainsCore", #x, c_##x)
    REG(buf); REG(on); REG(n); REG(seed); REG(move); REG(geom); REG(live);
    DefineBufGen("grpeaks", peaks);
    DefineBufGen("grfold", fold);
}

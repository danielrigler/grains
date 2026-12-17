Engine_grains : CroneEngine {

    classvar <nv = 6;
    classvar <nlMax = 14;
    classvar <wfCols = 128;
    classvar <minFrames = 4096;
    classvar <memMax = 50331648;
    classvar <relLeave = 1.2;
    classvar <reportChunk = 4;
    classvar <recDir = "/home/we/dust/audio/grains/";
    classvar <recMinDur = 0.1;
    classvar <srcHash = 0;

    var <buffers, <bufR, <silent, nullBuf, <voices, pg, pgv, dg;
    var dying, dyingUntil;
    var stateBus, reporter, reportRate, oState, nornsAddr;
    var curStride, reportSlots, trashIndex, curReportK = -1;
    var busMain, busDly, dlyBuf, haloBuf, fxMain, fxDelay, fxShimmer, fxTilt, fxDimension;
    var fxEq, fxTape, fxShaper, fxWobble, fxBitcrush, fxWavefold;
    var fxResonator, fxGlitch, fxHaas, fxRotate, fxRingmod, fxStChorus, fxVibe, fxSpiral, fxGenloss, fxSub, fxSuper, fxOctTap, octBus, octMix, fxReel, fxOtt, fxVerb, fxBib, fxCity, revMix = 0, revSel = 0, fxLevel, fxHalo, fxPrism, spiralBuffer;
    var voiceBus, vfilt, vfg, vfTok, filtKeys, filtSet, vfDef, vfOn, vfPend, loopDef = \grainsloop, lq = 0, lb = 0, vctl, vcBus;
    var wobbleBuffer, glitchBuffer, bufSine;
    var eqLow = 0, eqMid = 0, eqHigh = 0, glRatio = 0, glMix = 1;
    var vparams, nls, actives, wins, wc, winBus, geos, loadTok, loadReq, loadCur, loadBusy;
    var recBuf, recSyn, recPath, recNorm = 0, recBegan, recOn = false, oRec, inL = 0, inR = 1;
    var fxTok, fxLive, liveSyn, liveSlot = -1, liveTok = 0, liveRun = true, liveIn, heads, seam, oLive, liveCols, liveG = 1, pks, muted, mpaused, muteTok;

    *initClass { srcHash = { File.use(this.filenameSymbol.asString, "r", { arg f; f.readAllString }).hash }.try({ 0 }) }

    *new { arg context, doneCallback; ^super.new(context, doneCallback); }

    updateEq { this.fxRun(fxEq, (eqLow != 0) || (eqMid != 0) || (eqHigh != 0), 0.06) }
    octSet { arg k, v;
        var me = [fxSub, fxSuper][k], other = [fxSuper, fxSub][k];
        octMix[k] = v;
        me.set(\mix, v);
        other.set(\other, v);
        this.fxRun(me, v != 0, 0.06);
        this.fxRun(fxOctTap, (octMix[0] != 0) or: { octMix[1] != 0 }, 0.2);
    }

    updateGlitch { this.fxRun(fxGlitch, (glRatio > 0) && (glMix > 0), 0.6) }

    revRun {
        [fxVerb, fxBib, fxCity].do({ arg s, k;
            if(k == revSel, { context.server.sendMsg(15, s.nodeID, \mix, revMix); this.fxRun(s, revMix != 0, 1.5) }, { if(fxLive[s] == true, { this.fxRun(s, false, 1.5) }) });
        });
    }

    fxRun { arg syn, on, tail = 0;
        var t;
        if(on and: { fxLive[syn] == true }, { ^this });
        t = (fxTok[syn] ? 0) + 1;
        fxTok[syn] = t;
        fxLive[syn] = on;
        if(on, { if(tail > 0, { syn.set(\flush, 0) }); ^syn.run(true) });
        if(tail <= 0, { ^syn.run(false) });
        syn.set(\flush, 1);
        fork { tail.wait; if(fxTok[syn] == t, { syn.run(false) }) };
    }

    bounce { arg dur, name, xf = 0.05, norm = 0;
        fork {
            var dir = recDir;
            var frames = (context.server.sampleRate * dur).round.asInteger;
            var buf = Buffer.alloc(context.server, frames, 2);
            var syn;
            File.mkdir(dir);
            context.server.sync;
            syn = Synth.new(\grainsbounce, [\buf, buf, \bus, busMain.index, \xf, xf], context.xg, 'addToTail');
            (dur + xf + 0.3).wait;
            if(norm > 0, { buf.normalize(norm); context.server.sync });
            buf.write(dir ++ name ++ ".wav", "WAV", "float");
            context.server.sync;
            syn.free;
            buf.free;
            nornsAddr.sendMsg("/grains/bounce", 1);
        };
    }

    recStart { arg name, maxDur, gain = 1, norm = 0, src = 1, mon = 0;
        if(recOn, { ^this });
        recOn = true;
        recPath = recDir ++ name ++ ".wav";
        recNorm = norm;
        recBegan = nil;
        fork {
            var b, frames = (context.server.sampleRate * maxDur.clip(1, 300)).round.asInteger;
            File.mkdir(recDir);
            b = Buffer.alloc(context.server, frames, 2);
            context.server.sync;
            if(recOn, {
                recBuf = b;
                recBegan = Main.elapsedTime;
                recSyn = Synth.new(\grainsrec,
                    [\buf, b, \inL, inL, \inR, inR, \gain, gain, \src, src,
                     \mon, mon, \out, context.out_b.index, \run, 1],
                    context.xg, 'addToHead');
            }, {
                b.free;
            });
        };
    }

    recStop { arg save = 1;
        var syn = recSyn, buf = recBuf, path = recPath, norm = recNorm;
        var dur = if(recBegan.notNil, { Main.elapsedTime - recBegan }, { 0 });
        if(recOn.not, { ^this });
        recOn = false;
        recSyn = nil; recBuf = nil; recBegan = nil;
        if(syn.isNil or: { buf.isNil }, {
            nornsAddr.sendMsg("/grains/rec_done", 0);
            ^this
        });
        fork {
            var frames = (dur * context.server.sampleRate).round.asInteger.clip(0, buf.numFrames);
            syn.set(\run, 0, \gate, 0);
            0.06.wait;
            syn.free;
            if((save > 0) and: { dur > recMinDur }, {
                if(norm > 0, { buf.normalize(norm) });
                context.server.sync;
                buf.write(path, "WAV", "float", frames, 0);
                context.server.sync;
                0.15.wait;
                nornsAddr.sendMsg("/grains/rec_done", 1);
            }, {
                nornsAddr.sendMsg("/grains/rec_done", 0);
            });
            buf.free;
        };
    }

    winFrozen { arg i, ly; var c = ((i * nlMax) + ly) * 3; ^[\posStart, wc[c], \posEnd, wc[c + 1], \iw, wc[c + 2]] }

    winMapped { arg i, ly; var b = winBus.index + (((i * nlMax) + ly) * 3); ^[\posStart, "c" ++ b, \posEnd, "c" ++ (b + 1), \iw, "c" ++ (b + 2)] }

    vcMapped { arg i; var b = vcBus[i].index; ^[\panwidth, "c" ++ b, \amul, "c" ++ (b + 1), \aadd, "c" ++ (b + 2)] }

    retire { arg s, rel, i, ly;
        if(s.notNil, { s.moveToHead(dg); s.set(\rel, rel, \gate, 0, *this.winFrozen(i, ly)) })
    }

    retireSlot { arg i, ly, rel;
        var s = voices[i][ly];
        if(s.notNil, {
            s.moveToHead(dg);
            s.set(\rel, rel, \gate, 0, *this.winFrozen(i, ly));
            dying[i][ly] = s;
            dyingUntil[i][ly] = Main.elapsedTime + (rel * 0.6);
            voices[i][ly] = nil;
        });
    }

    reviveSlot { arg i, ly;
        var s = dying[i][ly];
        if(s.isNil, { ^nil });
        dying[i][ly] = nil;
        if(Main.elapsedTime > dyingUntil[i][ly], { ^nil });
        s.moveToHead(pgv[i]);
        ^s
    }

    ldef { arg i; ^if(seam[i], { (loopDef ++ "lv").asSymbol }, { loopDef }) }

    bufFor { arg i, ly; ^if(ly.odd, { bufR[i] }, { buffers[i] }) }

    dropBufs { arg ... bs;
        fork {
            var done = IdentitySet.new;
            2.5.wait;
            bs.do({ arg b; if(b.notNil and: { b !== silent } and: { done.includes(b).not } and: { buffers.includes(b).not } and: { bufR.includes(b).not }, { done.add(b); b.free }) });
        };
    }

    forget { arg i; nlMax.do({ arg ly; dying[i][ly] = nil }) }

    geo { arg i;
        var b = buffers[i], g = geos[i], f, r, e;
        if(g.notNil and: { g[0] === b }, { ^g });
        f = (b.numFrames ? 48000).max(4096);
        r = context.server.sampleRate;
        e = (r * 0.2).min(f * 0.02).max((f * 0.005).min(256));
        g = [b, e, f - (e * 2), (f * 0.04).min(2048), f - e, e * 2, r * 4, f - e - (f * 0.04).min(2048)];
        if(b.numFrames.notNil, { geos[i] = g });
        ^g
    }

    winFrames { arg i, a, b;
        var g = this.geo(i);
        a = (a * g[2] + g[1]).clip(g[1], g[7]);
        b = (b * g[2] + g[1]).clip(a + g[3], g[4]);
        ^[a, b, g[6] / (b - a).min(g[5])]
    }

    liveSet { arg i, on;
        if(seam[i] != on, { nlMax.do({ arg ly; dying[i][ly] = nil }) });
        if(seam[i].not or: { on.not }, { this.setVoice(i, \ngain, 1) });
        seam[i] = on;
        pgv[i].set(\head, if(on, { heads[i].asMap }, -1));
    }

    redef { arg i, rel = 0.4, intro = 0.15;
        if(actives[i] and: { buffers[i] !== silent }, {
            nls[i].min(nlMax).do({ arg ly;
                this.retire(voices[i][ly], rel, i, ly);
                voices[i][ly] = Synth.head(pgv[i], this.ldef(i), this.layerArgs(i, ly) ++ [\i_intro, intro]);
            });
        });
    }

    liveRec { arg i, b;
        liveCols = pks[i];
        this.liveSet(i, true);
        liveG = vparams[i][\ngain] ? 1;
        this.liveNorm;
        liveSyn = Synth(\grainslive, [\buf, b, \head, heads[i].index, \inL, inL, \inR, inR, \out, context.out_b.index,
            \gain, liveIn[0], \src, liveIn[1], \mon, liveIn[2], \pre, liveIn[3], \rs, liveIn[5], \rbus, busMain.index, \run, liveRun.binaryValue], context.xg, 'addToHead');
    }

    liveNorm {
        var m = liveCols.maxItem, g = if((liveIn[4] > 0) and: { m > 0.002 }, { (liveIn[4] / m).clip(0.25, 16) }, { 1 });
        if((g / liveG).log.abs > 0.03, { liveG = g; this.setVoice(liveSlot, \ngain, g) });
    }

    liveStop {
        liveTok = liveTok + 1;
        if(liveSyn.notNil, { liveSyn.free; liveSyn = nil });
        liveSlot = -1;
    }

    liveStart { arg i, len, keep = 0, mid = 0.5;
        var t, old, op, n = (context.server.sampleRate * len.clip(2, 30)).round.asInteger;
        if((i < 0) or: { i >= nv }, { ^this });
        this.liveStop;
        loadTok[i] = loadTok[i] + 1;
        liveSlot = i;
        old = buffers[i];
        op = pks[i];
        keep = (keep > 0) and: { old !== silent };
        if(keep and: { old.numFrames == n }, {
            var was = seam[i];
            if(bufR[i] !== old, { this.dropBufs(bufR[i]); bufR[i] = old; was = false; this.forget(i) });
            this.liveRec(i, old);
            if(was.not, { this.redef(i, 1.5, 0.02) });
            ^this
        });
        t = liveTok;
        fork {
            var b = Buffer.alloc(context.server, n, 1), p, j, on, s0, src, k = 0;
            context.server.sync;
            if(keep, {
                on = old.numFrames;
                s0 = ((mid * on) - (mid * n)).round.asInteger % on;
                src = s0;
                while({ k < n }, { var m = min(on - src, n - k); old.copyData(b, k, src, m); k = k + m; src = 0 });
                context.server.sync;
                p = Array.fill(wfCols, { arg q;
                    var a = (s0 + (q * n / wfCols)) % on, c0 = (a * wfCols / on).floor.asInteger, c1 = ((a + (n / wfCols)) * wfCols / on).ceil.asInteger - 1;
                    (c0..c1.max(c0)).collect({ arg x; op[x % wfCols] }).maxItem
                });
            }, { p = Array.fill(wfCols, 0) });
            j = liveSlot;
            if((t == liveTok) and: { j >= 0 } and: { buffers[j] === old }, {
                var oldR = bufR[j];
                this.forget(j);
                buffers[j] = b;
                bufR[j] = b;
                pks[j] = p;
                this.liveRec(j, b);
                if(keep, {
                    this.redef(j, 1.5, 0.02);
                    nornsAddr.sendMsg(*(["/grains/waveform", j] ++ p ++ [0]));
                }, { this.startVoice(j) });
                this.dropBufs(old, oldR);
            }, { b.free });
        };
    }

    liveSave { arg i, name;
        var b = buffers[i], path = recDir ++ name ++ ".wav";
        if((i < 0) or: { i >= nv } or: { b === silent } or: { seam[i].not }, { ^nornsAddr.sendMsg("/grains/live_saved", i, 0) });
        fork {
            var c = Condition.new, h = 0, n = b.numFrames, tmp = Buffer.alloc(context.server, n, 1);
            heads[i].get({ arg v; h = v.asInteger.clip(0, n - 1); c.test = true; c.signal });
            c.wait;
            context.server.sync;
            b.copyData(tmp, 0, h, n - h);
            if(h > 0, { b.copyData(tmp, n - h, 0, h) });
            if(liveIn[4] > 0, { tmp.normalize(liveIn[4]) });
            File.mkdir(recDir);
            context.server.sync;
            tmp.write(path, "WAV", "float");
            context.server.sync;
            tmp.free;
            nornsAddr.sendMsg("/grains/live_saved", i, 1);
        };
    }

    stopVoice { arg i;
        var t = Main.elapsedTime + (relLeave * 0.6), gone = [], fz = [];
        nlMax.do({ arg ly;
            var s = voices[i][ly];
            if(s.notNil, {
                dying[i][ly] = s;
                dyingUntil[i][ly] = t;
                voices[i][ly] = nil;
                gone = gone.add(s);
                fz = fz.add([15, s.nodeID] ++ this.winFrozen(i, ly));
            });
        });
        if(gone.size > 0, {
            context.server.sendBundle(nil, *fz);
            pgv[i].set(\rel, relLeave, \gate, 0);
            gone.do({ arg s; s.moveToHead(dg) });
        });
        this.parkFilter(i);
    }

    runFilter { arg i;
        if(vfilt.isNil, { ^this });
        vfTok[i] = vfTok[i] + 1;
        vfOn[i] = true;
        if(vfilt[i].notNil and: { mpaused[i].not }, { vfilt[i].run(true) });
    }

    mute { arg i, on;
        var t;
        if(muted[i] == on, { ^this });
        muted[i] = on;
        t = muteTok[i] + 1;
        muteTok[i] = t;
        if(on, {
            fork { 1.5.wait; if((muteTok[i] == t) and: { muted[i] }, { mpaused[i] = true; pgv[i].run(false); vfilt[i].run(false) }) };
        }, {
            if(mpaused[i], { mpaused[i] = false; pgv[i].run(true); if(vfOn[i], { vfilt[i].run(true) }) });
        });
    }

    unmute { arg i;
        muteTok[i] = muteTok[i] + 1;
        muted[i] = false;
        if(mpaused[i], { mpaused[i] = false; pgv[i].run(true) });
    }

    dyingAt { arg i, ly;
        var s = dying[i][ly];
        if(s.notNil and: { Main.elapsedTime > (dyingUntil[i][ly] + 0.5) }, { dying[i][ly] = nil; ^nil });
        ^s
    }

    parkFilter { arg i;
        var tok;
        if(vfilt.isNil, { ^this });
        vfTok[i] = vfTok[i] + 1;
        tok = vfTok[i];
        fork {
            ((relLeave * 2) + 1).wait;
            if((tok == vfTok[i]) and: { actives[i].not }, {
                vfOn[i] = false;
                if(vfilt[i].notNil, { vfilt[i].run(false) });
            });
        };
    }

    filtValue { arg i, key; ^vparams[i].at(key) }

    filtArgs { arg i;
        var m = [\in, voiceBus[i].index, \out, busMain.index];
        filtKeys.do({ arg k;
            var v = this.filtValue(i, k);
            if(v.notNil, { m = m.add(k); m = m.add(v) });
        });
        ^m
    }

    filtWant { arg i;
        var c = ((this.filtValue(i, \cutoff) ? 20000) < 19990).binaryValue, h = ((this.filtValue(i, \hpf) ? 20) > 20.5).binaryValue;
        ^[\grainsvoicedry, \grainsvoicelp, \grainsvoicehp, \grainsvoice][c + (h * 2)]
    }

    checkFilter { arg i;
        if(vfilt.isNil or: { vfilt[i].isNil } or: { vfPend[i] } or: { this.filtWant(i) == vfDef[i] }, { ^this });
        vfPend[i] = true;
        fork { 0.05.wait; vfPend[i] = false; this.swapFilter(i) };
    }

    swapFilter { arg i;
        var d = this.filtWant(i), old;
        if(vfilt[i].isNil or: { d == vfDef[i] }, { ^this });
        vfDef[i] = d;
        old = vfilt[i];
        if(vfOn[i] and: { mpaused[i].not }, {
            vfilt[i] = Synth.after(old, d, this.filtArgs(i));
            old.set(\gate, 0);
        }, {
            vfilt[i] = Synth.newPaused(d, this.filtArgs(i), old, \addAfter);
            old.free;
        });
    }

    pushFilter { arg i;
        var m;
        if(vfilt.isNil or: { vfilt[i].isNil }, { ^this });
        m = this.filtArgs(i).drop(4);
        if(m.size > 0, { vfilt[i].set(*m) });
        this.checkFilter(i);
    }

    setWin { arg msg, pairs;
        var i = msg[1].asInteger, n, w, c, c0, g, v, a, b, e, u, lo, hi, mn, mw, r4, top = -1, ly = 0, k = 2;
        if((i < 0) or: { i >= nv }, { ^this });
        n = min(pairs, curStride);
        w = i * nlMax * 2;
        c = c0 = i * nlMax * 3;
        g = this.geo(i);
        e = g[1]; u = g[2]; mn = g[3]; hi = g[4]; mw = g[5]; r4 = g[6]; lo = g[7];
        v = voices[i];
        while({ ly < n }, {
            a = msg[k]; b = msg[k + 1];
            if(a.notNil and: { b.notNil }, {
                wins[w] = a;
                wins[w + 1] = b;
                if(v[ly].notNil, {
                    a = (a * u + e).clip(e, lo);
                    b = (b * u + e).clip(a + mn, hi);
                    wc[c] = a; wc[c + 1] = b; wc[c + 2] = r4 / (b - a).min(mw);
                    top = ly;
                });
            });
            ly = ly + 1; k = k + 2; w = w + 2; c = c + 3;
        });
        if(top >= 0, { context.server.sendMsg(\c_setn, winBus.index + c0, (top + 1) * 3, *wc.copyRange(c0, c0 + (top * 3) + 2)) });
    }

    stateIndex { arg i, ly;
        if(ly >= curStride, { ^trashIndex });
        ^stateBus.index + (i * curStride) + ly
    }

    setReport { arg chans;
        var k = (chans / reportChunk).ceil.asInteger.clip(0, reportSlots);

        if(k == curReportK and: { (k == 0) or: { reporter.notNil } }, { ^this });
        curReportK = k;
        if(reporter.notNil, { reporter.free; reporter = nil });
        if(k > 0, {
            reporter = Synth.new(("grainsreport" ++ k).asSymbol,
                [\bus, stateBus.index, \rate, reportRate], context.xg, 'addToTail');
        });
    }

    setGeom { arg n, stride;
        var s = stride.clip(1, nlMax), m = [];
        if(s != curStride, {
            curStride = s;
            nv.do({ arg i;
                nlMax.do({ arg ly;
                    var at = this.stateIndex(i, ly);
                    [voices[i][ly], this.dyingAt(i, ly)].do({ arg syn; if(syn.notNil, { m = m.add([15, syn.nodeID, \statebus, at]) }) });
                });
            });
            if(m.size > 0, { context.server.sendBundle(nil, *m) });
        });
        this.setReport(n.clip(0, nv) * curStride);
    }

    clearState { arg i;
        curStride.do({ arg ly; stateBus.setAt((i * curStride) + ly, 0) });
    }

    seeds {
        ^[\kTune, rrand(1.5, 5.0), \kDir, rrand(3.0, 9.0), \kAmp, rrand(2.5, 7.0),
          \kPan, rrand(4.0, 12.0), \lagAmp, rrand(0.1, 0.7)]
    }

    reseedAll {
        var m = Array.new(nv * nlMax);
        nv.do({ arg i;
            nlMax.do({ arg ly;
                var s = voices[i][ly];
                if(s.notNil, { m = m.add(s.setMsg(*this.seeds)) });
            });
        });
        if(m.size > 0, { context.server.sendBundle(nil, *m) });
    }

    reseedVoice { arg i;
        var m;
        if((i < 0) or: { i >= nv }, { ^this });
        m = Array.new(nlMax);
        nlMax.do({ arg ly;
            var s = voices[i][ly];
            if(s.notNil, { m = m.add(s.setMsg(*this.seeds)) });
        });
        if(m.size > 0, { context.server.sendBundle(nil, *m) });
    }

    layerArgs { arg i, ly;
        var w = ((i * nlMax) + ly) * 2, f = this.winFrames(i, wins[w], wins[w + 1]), c = ((i * nlMax) + ly) * 3;
        var a = Array.new(96);
        var put = { arg k, v; a = a.add(k); a = a.add(v) };
        wc[c] = f[0]; wc[c + 1] = f[1]; wc[c + 2] = f[2];
        context.server.sendMsg(\c_setn, winBus.index + c, 3, f[0], f[1], f[2]);
        put.(\bus, voiceBus[i].index);
        put.(\buf, this.bufFor(i, ly));
        put.(\i_nb, nullBuf.bufnum);
        vparams[i].keysValuesDo({ arg k, v;
            if(filtSet.includes(k).not, { put.(k, v) });
        });
        this.seeds.pairsDo({ arg k, v; put.(k, v) });
        a = a ++ this.winMapped(i, ly) ++ this.vcMapped(i);
        put.(\statebus, this.stateIndex(i, ly));
        put.(\head, if(seam[i], { heads[i].asMap }, -1));
        ^a
    }

    startLayer { arg i, ly;
        var s = this.reviveSlot(i, ly);
        if(s.notNil, {
            this.retire(voices[i][ly], 0.3, i, ly);
            voices[i][ly] = s;
            s.set(*(this.layerArgs(i, ly) ++ [\gate, 1]));
            ^this
        });
        this.retire(voices[i][ly], 0.3, i, ly);
        voices[i][ly] = Synth.head(pgv[i], this.ldef(i), this.layerArgs(i, ly));
    }

    setLoop {
        var d = [\grainsloop, \grainsloopeco, \grainsloopbin, \grainsloopecobin][lq + (lb * 2)];
        if(d == loopDef, { ^this });
        loopDef = d;
        nv.do({ arg i;
            nlMax.do({ arg ly; dying[i][ly] = nil });
            this.redef(i);
        });
    }

    startVoice { arg i;
        if(actives[i].not, { ^this.stopVoice(i) });
        this.runFilter(i);
        this.pushFilter(i);
        nlMax.do({ arg ly;
            if(ly < nls[i], {
                this.startLayer(i, ly);
            }, {
                this.retireSlot(i, ly, relLeave);
            });
        });
    }

    setLayers { arg i, n;
        var want = n.clip(1, nlMax);
        if(nls[i] == want, { ^this });
        nls[i] = want;
        if(actives[i].not or: { buffers[i] === silent }, { ^this });
        nlMax.do({ arg ly;
            if(ly < want, {
                if(voices[i][ly].isNil, { this.startLayer(i, ly) });
            }, {
                this.retireSlot(i, ly, relLeave);
            });
        });
    }

    voiceMsg { arg i, key, val;
        if(key == \ampfloor, { ^[15, vctl[i].nodeID, \fl, val] });
        if(key == \panwidth, { ^[15, vctl[i].nodeID, \pw, val] });
        vparams[i].put(key, val);
        if(filtSet.includes(key), {
            if((key == \cutoff) or: { key == \hpf }, { this.checkFilter(i) });
            ^[15, vfilt[i].nodeID, key, val]
        });
        ^[15, pgv[i].nodeID, key, val]
    }

    setVoice { arg i, key, val; context.server.sendMsg(*this.voiceMsg(i, key, val)) }

    setFive { arg msg, keys;
        var i = msg[1].asInteger, p, m, k = 0, v;
        if((i < 0) or: { i >= nv }, { ^this });
        p = vparams[i];
        m = Array.new(12).add(15).add(pgv[i].nodeID);
        while({ k < 5 }, { v = msg[k + 2]; p.put(keys[k], v); m = m.add(keys[k]).add(v); k = k + 1 });
        context.server.sendMsg(*m);
    }

    readFailed { arg i, token;
        if(token.notNil and: { token != loadTok[i] }, { ^this });
        loadTok[i] = loadTok[i] + 1;
        nornsAddr.sendMsg("/grains/fail", i);
    }

    readChunk { arg i, path, chunkDur = 12, randomStart = 1, startSec = 0;
        path = path.asString;
        if(File.exists(path).not, { ^this.readFailed(i) });
        loadTok[i] = loadTok[i] + 1;
        loadReq[i] = [path, chunkDur, randomStart, startSec, loadTok[i]];
        if(loadBusy[i].not, { this.loadLoop(i) });
    }

    loadLoop { arg i;
        loadBusy[i] = true;
        fork {
            0.02.wait;
            while({ loadReq[i].notNil }, {
                var r = loadReq[i];
                loadReq[i] = nil;
                loadCur[i] = r;
                { this.loadChunk(i, *r) }.try({ arg e; e.reportError; this.readFailed(i, r[4]) });
            });
            loadCur[i] = nil;
            loadBusy[i] = false;
        };
    }

    loadChunk { arg i, path, chunkDur, randomStart, startSec, token;
        var s = context.server, sf, frames, sr, ch, num, start, b, r, peaks, blk, old, oldR, n, k;
        if(token != loadTok[i], { ^this });
        sf = SoundFile.openRead(path);
        if(sf.isNil, { ^this.readFailed(i, token) });
        frames = sf.numFrames; sr = sf.sampleRate; ch = sf.numChannels.max(1);
        if((frames <= minFrames) or: { sr <= 0 }, { sf.close; ^this.readFailed(i, token) });
        k = buffers.collect({ arg x, j; loadBusy[j] or: { x !== silent } }).occurrencesOf(true).max(1);
        num = min(frames, (chunkDur * sr).asInteger).min(16777216).min(memMax div: (k * ch.min(2))).max(minFrames).min(frames);
        start = if((randomStart > 0) and: { frames > num }, { (frames - num).rand }, { (startSec * sr).asInteger.clip(0, max(frames - num, 0)) });
        b = Buffer.readChannel(s, path, start, num, [0]);
        r = if(ch > 1, { Buffer.readChannel(s, path, start, num, [1]) }, { b });
        n = max(1, num div: wfCols);
        blk = Signal.newClear(n.min(65536) * ch);
        peaks = Array.fill(wfCols, { arg c; sf.seek(start + (c * n), 0); sf.readData(blk); if(c % 16 == 15, { 0.wait }); blk.peak });
        sf.close;
        s.sync;
        if((token != loadTok[i]) or: { b.numFrames.isNil } or: { r.numFrames.isNil }, {
            b.free;
            if(r !== b, { r.free });
            ^if(token == loadTok[i], { this.readFailed(i, token) })
        });
        if(i == liveSlot, { this.liveStop });
        this.liveSet(i, false);
        this.forget(i);
        old = buffers[i];
        oldR = bufR[i];
        buffers[i] = b;
        bufR[i] = r;
        pks[i] = peaks;
        this.startVoice(i);
        this.dropBufs(old, oldR);
        nornsAddr.sendMsg(*(["/grains/waveform", i] ++ peaks ++ [start / sr, num, num / sr, ch.min(2)]));
    }

    moveVoice { arg src, dst;
        var p, old, bs, bd;
        if((src < 0) or: { src >= nv } or: { dst < 0 } or: { dst >= nv } or: { src == dst }, { ^this });
        p = loadReq[src] ? loadCur[src];
        if(p.notNil and: { p[4] != loadTok[src] }, { p = nil });
        loadTok[src] = loadTok[src] + 1;
        loadTok[dst] = loadTok[dst] + 1;
        [buffers, bufR, voices, dying, dyingUntil, vparams, nls, actives, pgv, vctl, vcBus, voiceBus, vfilt, vfDef, vfOn, vfPend, heads, seam, pks, muted, mpaused, muteTok].do({ arg a; a.swap(src, dst) });
        if(liveSlot == src, { liveSlot = dst }, { if(liveSlot == dst, { liveSlot = src }) });
        bs = src * nlMax * 2;
        bd = dst * nlMax * 2;
        (nlMax * 2).do({ arg k; wins.swap(bs + k, bd + k) });
        (nlMax * 3).do({ arg k; wc.swap((src * nlMax * 3) + k, (dst * nlMax * 3) + k) });
        [src, dst].do({ arg i;
            nlMax.do({ arg ly;
                var at = this.stateIndex(i, ly);
                if(voices[i][ly].notNil, { voices[i][ly].set(\statebus, at, *this.winFrozen(i, ly)) });
                if(this.dyingAt(i, ly).notNil, { dying[i][ly].set(\statebus, at) });
            });
        });
        nlMax.do({ arg ly;
            var s = voices[dst][ly], c = ((dst * nlMax) + ly) * 3;
            if(s.notNil, {
                context.server.sendMsg(\c_setn, winBus.index + c, 3, wc[c], wc[c + 1], wc[c + 2]);
                s.set(*this.winMapped(dst, ly));
            });
        });
        old = [buffers[src], bufR[src]];
        this.liveSet(src, false);
        buffers[src] = silent;
        bufR[src] = silent;
        nls[src] = 1;
        this.unmute(src);
        vparams[src] = IdentityDictionary.new;
        actives[src] = false;
        this.stopVoice(src);
        this.clearState(src);
        this.dropBufs(*old);
        if(actives[dst] and: { buffers[dst] !== silent }, { this.runFilter(dst) }, { this.parkFilter(dst) });
        if(p.notNil, { this.readChunk(dst, *p.keep(4)) });
    }

    alloc {
        var t9dub = { arg x, f, amt, k1, k2; var c = 1 - f, u = 255 * c * k1, l = LeakDC.ar(x, c), h = (Delay1.ar(l) * (k2 / k1) + l).clip2(1 / (c * k1)), m = h.abs; h * Integrator.ar((m * (m * (m * (0.0003518707 * u.cubed) + (0.061636214 * u.squared)) + (0.70576611 * u)) + 1.0019689) / (m * (m * (0.0024453558 * u.squared) + (0.22559948 * u)) + 1), c) * (amt * 0.0094440783 * k1 * c * f) + x };
        var csoft = { arg v; var c = v.clip2(1); c * (c.squared * -0.5 + 1.5) }, tri = { arg d; (d - 2048).abs * -0.00048828125 + 1 };
        var fin = { arg m, hold; var l = Lag.kr(m, 0.04); l.min(DelayN.kr(l, hold, hold)) };
        var defDir, stamp, cached, keep, stale;
        var bpan = { arg x, az, v;
            var tk = SampleRate.ir / 3920, d = (tk + 1).reciprocal, k = 1.2566 * tk * d, c = 0.3889 * tk * d;
            var th = az.abs * 0.5pi, g = x * v, h = LeakDC.ar(g, (tk - 1) * d);
            var n = Delay1.ar(h * (SinOsc.kr(0, th * -1.2 + 1.1pi) * k + c) + g), f = DelayL.ar(h * (SinOsc.kr(0, th * 1.2 + 1.1pi) * k + c) + g, 0.001, (th + SinOsc.kr(0, th)) * 0.000255 + SampleDur.ir);
            Select.ar(az > 0, [[n, f], [f, n]])
        };
        nornsAddr = NetAddr("127.0.0.1", 10111);

        inL = -1;
        try {
            if(context.in_b.isKindOf(Bus), {
                inL = context.in_b.index;
                inR = inL + 1;
            }, {
                inL = context.in_b[0].index;
                inR = context.in_b[1].index;
            });
        } { inL = -1 };
        if(inL < 0, {
            inL = context.server.options.numOutputBusChannels;
            inR = inL + 1;
        });

        fxTok = IdentityDictionary.new;
        fxLive = IdentityDictionary.new;
        filtKeys = [\cutoff, \res, \hpf, \vamp, \vampLag, \ngain];
        filtSet = IdentitySet.newFrom(filtKeys);
        silent = Buffer.alloc(context.server, context.server.sampleRate.asInteger, 1);
        nullBuf = Buffer.new(context.server, 0, 1);
        context.server.sendMsg(\b_free, nullBuf.bufnum);
        buffers = Array.fill(nv, { silent });
        bufR = Array.fill(nv, { silent });
        geos = Array.newClear(nv);
        vfTok = Array.fill(nv, { 0 });
        voices = Array.fill(nv, { Array.fill(nlMax, { nil }) });
        dying = Array.fill(nv, { Array.fill(nlMax, { nil }) });
        dyingUntil = Array.fill(nv, { Array.fill(nlMax, { 0 }) });
        vparams = Array.fill(nv, { IdentityDictionary.new });
        nls = Array.fill(nv, { 1 });
        muted = Array.fill(nv, { false });
        mpaused = Array.fill(nv, { false });
        muteTok = Array.fill(nv, { 0 });
        actives = Array.fill(nv, { false });
        wins = Array.fill(nv * nlMax * 2, { arg k; (k % 2) });
        wc = Array.fill(nv * nlMax * 3, 0);
        winBus = Bus.control(context.server, nv * nlMax * 3);
        loadTok = Array.fill(nv, { 0 });
        loadReq = Array.fill(nv, { nil });
        loadCur = Array.fill(nv, { nil });
        heads = Array.fill(nv, { Bus.control(context.server, 1) });
        seam = Array.fill(nv, { false });
        pks = Array.fill(nv, { Array.fill(wfCols, 0) });
        liveIn = [1, 1, 0, 0, 0, 0];
        loadBusy = Array.fill(nv, { false });

        stateBus = Bus.control(context.server, (nv * nlMax) + 1);
        trashIndex = stateBus.index + (nv * nlMax);
        curStride = nlMax;
        reportSlots = ((nv * nlMax) / reportChunk).ceil.asInteger;
        busMain = Bus.audio(context.server, 2);
        busDly = Bus.audio(context.server, 2);
        voiceBus = Array.fill(nv, { Bus.audio(context.server, 2) });
        vcBus = Array.fill(nv, { Bus.control(context.server, 3) });

        bufSine = Buffer.alloc(context.server, 4096, 1);
        bufSine.sine2([2], [0.5], false);
        wobbleBuffer = Buffer.alloc(context.server, context.server.sampleRate.asInteger, 2);
        glitchBuffer = Buffer.alloc(context.server, context.server.sampleRate.asInteger * 10, 2);
        spiralBuffer = Buffer.alloc(context.server, context.server.sampleRate * 3, 2);
        dlyBuf = Buffer.allocConsecutive(2, context.server, (context.server.sampleRate * 5).asInteger.nextPowerOfTwo, 1);
        haloBuf = Buffer.allocConsecutive(4, context.server, (context.server.sampleRate * 2.01).asInteger.nextPowerOfTwo, 1);

        context.server.sync;

        defDir = Platform.userHomeDir ++ "/dust/data/grains/defs/";
        stamp = if(srcHash != 0, { srcHash.asString ++ "_" ++ Main.version }, { "" });
        stale = srcHash != { File.use(this.class.filenameSymbol.asString, "r", { arg f; f.readAllString }).hash }.try({ srcHash });
        cached = (stamp.size > 0) and: { { File.use(defDir ++ "stamp", "r", { arg f; f.readAllString }) == stamp }.try({ false }) };
        keep = { arg d; d.add; if(stamp.size > 0, { { d.writeDefFile(defDir) }.try }) };
        if(cached, { context.server.sendMsg(\d_loadDir, defDir) }, {
            if(stamp.size > 0, { { File.mkdir(defDir); (defDir ++ "*").pathMatch.do({ arg f; File.delete(f) }) }.try });
            [\grainsloop, \grainsloopeco, \grainsloopbin, \grainsloopecobin, \grainslooplv, \grainsloopecolv, \grainsloopbinlv, \grainsloopecobinlv].do({ arg defName, n;
                var eco = n % 2, bin = (n div: 2) % 2, lv = n div: 4;
                keep.(SynthDef(defName, {
                    arg bus, buf, statebus = 0, posStart = 0, posEnd = 48000, iw = 10, mrate = 1, prate = 1, gate = 1, rel = 1, rateSlew = 1.5, weight1 = 14, weight2 = 8, weight3 = 3, weight4 = 6, weight5 = 4, lrate1 = 1, lrate2 = 0.5, lrate3 = 4, lrate4 = 2, lrate5 = 0.25, lamp1 = 1, lamp2 = 1.5849, lamp3 = 0.1259, lamp4 = 0.3981, lamp5 = 1.2589, pm = 1, pq1 = 1, pq2 = 1, pq3 = 1, pq4 = 1, pq5 = 1, plag = 0.03, revprob = 0.1, panwidth = 0.5, amul = 0.75, aadd = 1.25, kTune = 3, kDir = 6, kAmp = 4.5, kPan = 8, lagAmp = 0.4, i_intro = 1, i_nb = 0, head = -1;
                    var frames = BufFrames.ir(buf).max(4096), edge = (SampleRate.ir * 0.2).min(frames * 0.02).max((frames * 0.005).min(256)), iu = (frames - (edge * 2)).reciprocal, brs = BufRateScale.ir(buf);
                    var boot = Impulse.kr(0), idx = TWindex.kr(boot + Dust.kr(prate / kTune), [weight1, weight2, weight3, weight4, weight5], 1);
                    var rate = Lag.kr(Select.kr(idx, [lrate1, lrate2, lrate3, lrate4, lrate5]) * (TRand.kr(0, 1, Impulse.kr(mrate / kDir)) >= revprob).madd(brs * 2, brs.neg), rateSlew) * VarLag.kr(pm * Select.kr(idx, [pq1, pq2, pq3, pq4, pq5]), plag, 0, \linear);
                    var fb = LocalIn.kr(2, [0, 0]), sw = ToggleFF.kr(fb[0]), nsw = 1 - sw, resetTo = Select.kr(rate > 0, [posEnd, posStart]), kinc = rate * (SampleRate.ir * ControlDur.ir);
                    var pos = Phasor.kr(fb[0], kinc, 0, frames, resetTo), ra = rate.abs, sl = (ra * iw).clip(33.333333, 333.33333), xfr = Slew.kr(sw, sl, sl), xs = xfr + fb[1], s1, s2, sg, den;
                    var read = { arg trig, on;
                        var b = Select.kr(on, [i_nb, buf]);
                        if(eco > 0, { BufRd.ar(1, b, Phasor.ar(trig, rate, 0, frames, resetTo), 1, 2) }, { PlayBuf.ar(1, b, rate, trig, resetTo, 1) })
                    };
                    LocalOut.kr([BinaryOpUGen('==', xfr, sw) > InRange.kr(pos, posStart, posEnd), xfr]);
                    s1 = read.(nsw, xs < 2);
                    s2 = read.(sw, xs > 0);
                    if(lv > 0, {
                        den = SampleRate.ir * 0.01 * (ra + 1);
                        sg = { arg q; Lag.kr(((q - head).wrap(frames * -0.5, frames * 0.5).abs / den - 0.2).clip(0, 1), 0.003) };
                        s1 = s1 * sg.(Phasor.kr(nsw, kinc, 0, frames, resetTo));
                        s2 = s2 * sg.(Phasor.kr(sw, kinc, 0, frames, resetTo));
                    });
                    Out.kr(statebus, pos.madd(iu, edge.neg * iu));
                    s1 = [LinXFade2.ar(s1, s2, xfr.squared.madd(xfr.madd(-4, 6), -1)), SinOsc.kr(mrate / kPan, Rand(0, 2pi), panwidth),
                        SinOsc.kr(mrate / kAmp, Rand(0, 2pi)).madd(amul, aadd) * EnvGen.kr(Env.new([0, 0.25, 1], [Rand(0.5, 2) * i_intro, Rand(1, 3) * i_intro], [4, -3]))
                        * EnvGen.kr(Env.adsr(1, 1, 1, rel, [1, 0.707][bin]), gate + boot, doneAction: 2) * Lag.kr(Select.kr(idx, [lamp1, lamp2, lamp3, lamp4, lamp5]), lagAmp)];
                    Out.ar(bus, if(bin > 0, { bpan.(*s1) }, { Pan2.ar(*s1) }));
                }));
            });

            keep.(SynthDef(\grainsvoice, {
                arg in, out, cutoff = 20000, res = 0.3, hpf = 20, vamp = 0.25, vampLag = 1, ngain = 1, gate = 1;
                var sig = HPF.ar(In.ar(in, 2), Lag.kr(hpf, 0.1));
                sig = RLPF.ar(sig, Lag.kr(cutoff, 0.1), res);
                Out.ar(out, sig * (Lag.kr(vamp, vampLag) * LagUD.kr(ngain, 1, 0.02) * EnvGen.kr(Env.asr(0.05, 1, 0.05), gate, doneAction: 2)));
            }));

            keep.(SynthDef(\grainsvoicelp, {
                arg in, out, cutoff = 20000, res = 0.3, vamp = 0.25, vampLag = 1, ngain = 1, gate = 1;
                Out.ar(out, RLPF.ar(In.ar(in, 2), Lag.kr(cutoff, 0.1), res) * (Lag.kr(vamp, vampLag) * LagUD.kr(ngain, 1, 0.02) * EnvGen.kr(Env.asr(0.05, 1, 0.05), gate, doneAction: 2)));
            }));

            keep.(SynthDef(\grainsvoicehp, {
                arg in, out, hpf = 20, vamp = 0.25, vampLag = 1, ngain = 1, gate = 1;
                Out.ar(out, HPF.ar(In.ar(in, 2), Lag.kr(hpf, 0.1)) * (Lag.kr(vamp, vampLag) * LagUD.kr(ngain, 1, 0.02) * EnvGen.kr(Env.asr(0.05, 1, 0.05), gate, doneAction: 2)));
            }));

            keep.(SynthDef(\grainsvctl, { arg out, pw = 0.5, fl = 0.25; var l = Lag.kr([pw, fl], 0.25); Out.kr(out, [l[0], 1 - l[1], 1 + l[1]]) }));

            keep.(SynthDef(\grainsvoicedry, {
                arg in, out, vamp = 0.25, vampLag = 1, ngain = 1, gate = 1;
                Out.ar(out, In.ar(in, 2) * (Lag.kr(vamp, vampLag) * LagUD.kr(ngain, 1, 0.02) * EnvGen.kr(Env.asr(0.05, 1, 0.05), gate, doneAction: 2)));
            }));

            reportSlots.do({ arg k;
                keep.(SynthDef(("grainsreport" ++ (k + 1)).asSymbol, { arg bus = 0, rate = 30;
                    SendReply.kr(Impulse.kr(rate.clip(2, 60)), '/grains_state',
                        In.kr(bus, (k + 1) * reportChunk));
                }));
            });

            keep.(SynthDef(\grainseq, {
                arg bus, low = 0, mid = 0, high = 0, flush = 1;
                var sig = In.ar(bus, 2), lo = Lag.kr(low, 0.05), m = Lag.kr(mid, 0.05), t;
                sig = BLowShelf.ar(sig, 110, (1 - (0.6957 / (lo * 0.0575646).cosh)).max(0.6), lo);
                sig = BPeakEQ.ar(sig, 1600, 1.6 / ((m.abs * 0.05) + 1), m);
                sig = BHiShelf.ar(sig, 6500, 1.8, Lag.kr(high, 0.05));
                t = (sig * 0.4 + 0.05).clip2(1);
                ReplaceOut.ar(bus, LeakDC.ar(t * (t.squared * -0.33333 + 1) * 2.5 - 0.124896 - sig, 0.9995) * Lag.kr(1 - flush, 0.04) + sig);
            }));

            keep.(SynthDef(\grainstape, {
                arg bus, mix = 0;
                var os = SampleRate.ir / 44100, sh = 0.596, g = 0.6309573, fd = 0.6.pow(6) * 0.0011338, fhz = 0.4.cubed * 140.37, ob = 0.865.cubed * 19600, p, hs, x2, k, w;
                var sig = t9dub.(In.ar(bus, 2), (1 - sh) / os, 1.2 / 2.25, 2.848 * 2.25, 1.152 * 2.25);
                sig = Slew.ar(DelayC.ar(sig, 0.003, SinOsc.kr(LFNoise1.kr(fhz * 0.5 ! 2).range(fhz * 0.24, fhz * 0.98), pi, fd, fd)), ob, ob);
                p = Delay1.ar(sig);
                hs = (LPZ1.ar(p) - sig).abs.min(3.7037037);
                hs = hs * (hs * -0.03645 + 0.27);
                sig = ((p - sig) * hs + sig).clip2(1.0248573);
                x2 = sig.squared;
                sig = sig * (x2 * (x2 * (x2 * (x2 * (x2 * -0.00047305329 + 0.0041446515) + -0.072802057) + 0.52730693) + -1.197833) + 1.4196539);
                sig = (Delay1.ar(sig) - sig) * hs + sig;
                k = (Integrator.ar(LocalIn.ar(2).squared, 0.998) * (-0.0000020286058 / os.cubed) + 1).clip(0.1, 0.999999);
                w = FOS.ar(sig * k, DC.ar(1), DC.ar(0), k);
                LocalOut.ar(w);
                sig = t9dub.(BPF.ar(BPF.ar(w, 60, 1.618), 56.25, 1.618) * (0.02178 / os) + sig, sh / os, -0.8 * g, 2.628 / g, 1.372 / g).clip2(0.9085097);
                x2 = HPZ1.ar(sig).abs;
                XOut.ar(bus, fin.(mix, 0.005), sig.clip2(0.94 / (x2.max(Delay1.ar(x2)) * 2.7972026 + 1)));
            }));

            keep.(SynthDef(\grainsringmod, {
                arg bus, mix=0, rate=800, sweep=0.3;
                var x = In.ar(bus, 2), c = SinOsc.ar(rate * [1, 1.006] * SinOsc.kr(sweep.squared * [12, 9.96], 0, sweep * 0.75, 1));
                ReplaceOut.ar(bus, (x * c * 0.5 - x) * Lag.kr(mix, 0.04) + x);
            }));

            keep.(SynthDef(\grainsstchorus, {
                arg bus, mix = 0;
                var x = In.ar(bus, 2), m = LPF.ar(HPF.ar(x.sum * 0.5, 120), 10000), l = Lag.kr(LFTri.kr(0.7), 0.06);
                var w = DelayC.ar(m, 0.015, [0.0065 + (l * 0.005), 0.0065 - (l * 0.005)]);
                ReplaceOut.ar(bus, (((x * 0.62) + (w * 1.25)) - x) * fin.(mix, 0.02).sqrt + x);
            }));

            keep.(SynthDef(\grainsvibe, {
                arg bus, drift = 0.5, mix = 0;
                var x = In.ar(bus, 2), p = Phasor.kr(0, LocalIn.kr(1).max(0.4294967) * drift.cubed * 0.001 * SampleRate.ir * ControlDur.ir, 0, 2pi), ph = (p + 3) % 2pi;
                var wet = DelayL.ar(x, 260 * SampleDur.ir, (129 - (127 * [sin(ph), cos(ph)])) * SampleDur.ir);
                LocalOut.kr(TRand.kr(0.4294967, 0.6949, HPZ1.kr(p) < 0));
                ReplaceOut.ar(bus, x + ((wet - x) * fin.(mix, 0.008)));
            }));

            keep.(SynthDef(\grainsspiral, {
                arg bus, buf, mix=0, bpm=120, div=0.5, feedback=0.5, rise=0.75, glide=0, span=0.5, tone=0.5, flush=0;
                var x = In.ar(bus, 2), sr = SampleRate.ir, frames = BufFrames.ir(buf), soft = csoft;
                var mono = x.sum * 0.5, ax = mono.abs, d = (sr * 60 / bpm * div).clip(sr * 0.0348, sr * 2.72);
                var envF = A2K.kr(OnePole.ar(ax, 0.98)), envS = A2K.kr(OnePole.ar(ax, 0.9992)), peak = PeakFollower.kr(envF, 0.99995465 ** (sr * ControlDur.ir));
                var fbT = LocalIn.kr(1), t = (envF > (envS * 1.7 + 0.008)) * (1 - SetResetFF.kr(fbT, envF < (peak * 0.08))) * (1 - Trig1.kr(fbT, 0.25));
                var ramp = 1 - Decay.kr(t, 6.9078 / (((1 - span).cubed * 1.13e-4 + 2.8e-6) * 44100)).min(1);
                var ratio = (Select.kr(rise < 0.5, [rise * 2, rise + 0.5]) * (glide * 0.6 * ramp * ((rise >= 0.5) * 2 - 1) + 1)).clip(0.25, (d / 1024).clip(1.05, 4));
                var gtrig = Impulse.ar(sr / 1024, [0, 0.5]), gt = Sweep.ar(gtrig, sr), wp = Phasor.ar(0, 1, 0, frames), e, lp;
                LocalOut.kr(t);
                e = (gt.min(1024 - gt) * 0.001953125).clip(0, 1);
                lp = OnePole.ar((BufRd.ar(2, buf, (Latch.ar(wp - d, gtrig) + Sweep.ar(gtrig, ratio * sr)).wrap(0, frames), 1, 2) * (e * e * (3 - (2 * e)))).sum, 0.97 - (tone * 0.5));
                BufWr.ar(soft.((lp - OnePole.ar(lp, 0.987)) * (feedback * 0.6) + x) * (1 - flush), buf, wp);
                ReplaceOut.ar(bus, (soft.(x + lp) - x) * Lag.kr(mix, 0.04) + x);
            }));

            keep.(SynthDef(\grainsgenloss, {
                arg bus, mix=0;
                var x = In.ar(bus, 2), m = SinOsc.kr(0.7, 1.4pi * ControlDur.ir, 132) + SinOsc.kr(8, 16pi * ControlDur.ir, 30) + 529;
                var w = DelayL.ar(csoft.(x * 1.8), 0.025, (OnePole.ar(WhiteNoise.ar(90), 0.9988) + m) / 44100);
                w = OnePole.ar(w - OnePole.ar(w, 0.988), 0.77) + WhiteNoise.ar(0.0006 ! 2);
                ReplaceOut.ar(bus, (w * 1.15 - x) * fin.(mix, 0.025) + x);
            }));

            keep.(SynthDef(\grainsocttap, { arg bus, obus; Out.ar(obus, In.ar(bus, 2)) }));

            [\grainssub, \grainssuper].do({ arg name, k;
                keep.(SynthDef(name, {
                    arg bus, obus, mix = 0, other = 0, detune = 0.65;
                    var y = In.ar(bus, 2), x = In.ar(obus, 2), mono = x.sum * 0.5, s = SampleDur.ir, cm = detune * 0.6, t = Lag.kr(mix + other, 0.04);
                    var lfo = SinOsc.kr([0.53, 0.71], [0, 1], 0.5, [-1, 1]) * (detune * [0.0075, 0.03][k]);
                    var p = Phasor.ar(0, [0.5, -1][k] + lfo, 0, 4096), d1 = [p[0], (p[1] + 2048) % 4096], d2 = (d1 + 2048) % 4096;
                    var b = DelayL.ar(mono, 0.1, d2 * s), v = (DelayL.ar(mono, 0.1, d1 * s) - b) * tri.(d1) + b;
                    var w = OnePole.ar(csoft.((v + (v.reverse * cm)) * ((cm.squared + 1).sqrt.reciprocal * [2.5, 2.1][k])), [0.89, 0.425][k] ** (44100 * s));
                    ReplaceOut.ar(bus, (w - (x * (t.min(1) / t.max(1e-6)))) * fin.(mix, 0.09) + y);
                }));
            });

            keep.(SynthDef(\grainsreel, {
                arg bus, mix=0;
                var x = In.ar(bus, 2), c = (x * 4.24 + 0.1).clip2(1), w = OnePole.ar(c * (c.squared * -0.5 + 1.5) + -0.1495, 0.58) * 0.612;
                ReplaceOut.ar(bus, (w - x) * Lag.kr(mix, 0.04) + x);
            }));

            keep.(SynthDef(\grainsott, {
                arg bus, mix = 0;
                var x = In.ar(bus, 2), f1 = 88.3, f2 = 2500, amt = Lag.kr(mix, 0.1);
                var lo = LPF.ar(LPF.ar(x, f1), f1), rest = HPF.ar(HPF.ar(x, f1), f1);
                var mid = LPF.ar(LPF.ar(rest, f2), f2), hi = HPF.ar(HPF.ar(rest, f2), f2);
                var wet = [[BAllPass.ar(lo, f2, 1.4142), -33.8, -40.8, 0.0478, 0.282, 10.3, 0.15], [mid, -30.2, -41.8, 0.0224, 0.282, 5.7, 0.1], [hi, -35.5, -40.8, 0.0135, 0.132, 10.3, 0.02]].collect({ arg p;
                    var b = p[0], lvl = (A2K.kr(Lag.ar((b[0].squared + b[1].squared) * 0.5, p[6])).max(1e-10).log10 * 10) + 3;
                    var g = ((p[1] - lvl).min(0) * 0.985) + ((p[2] - lvl).clip(0, 36) * (((lvl + 90) * 0.05).clip(0, 1) * 0.76));
                    b * ((LagUD.kr(g, p[4], p[3]) + p[5] + 6) * amt).dbamp
                }).sum;
                ReplaceOut.ar(bus, (wet - x) * Lag.kr(mix > 0, 0.04) + x);
            }));

            keep.(SynthDef(\grainsshaper, {
                arg bus, buf, mix = 0;
                var orig = In.ar(bus, 2);
                var shaped = Shaper.ar(buf, orig * 1.5);
                ReplaceOut.ar(bus, SelectX.ar(Lag.kr(mix, 0.04), [orig, shaped]));
            }));

            keep.(SynthDef(\grainswobble, {
                arg bus, buf, mix = 0.0, wobble_amp = 0.05, wobble_rpm = 33, flutter_amp = 0.03, flutter_freq = 6, flutter_var = 2, flush = 0;
                var pr, pw, rate, wet, flutter, wow, dry;
                dry = In.ar(bus, 2);
                wow = wobble_amp * SinOsc.kr(wobble_rpm / 60, mul: 0.2);
                flutter = flutter_amp * SinOsc.kr(flutter_freq + LFNoise2.kr(flutter_var), mul: 0.1);
                rate = 1 + (wow + flutter);
                pw = Phasor.ar(0, BufRateScale.ir(buf), 0, BufFrames.ir(buf));
                BufWr.ar(dry * (1 - flush), buf, pw);
                pr = DelayL.ar(Phasor.ar(0, BufRateScale.ir(buf) * rate, 0, BufFrames.ir(buf)), 0.2, 0.2);
                wet = BufRd.ar(2, buf, pr, interpolation: 4);
                ReplaceOut.ar(bus, XFade2.ar(dry, wet, fin.(mix, 0.22) * 2 - 1));
            }));

            keep.(SynthDef(\grainsbitcrush, {
                arg bus, mix = 0.0, rate = 4500, bits = 14, mod_mix = 0;
                var sig = In.ar(bus, 2);
                var mod = LFNoise1.kr(0.25).range(0.4, 1);
                var actualMix = Lag.kr(mix, 0.04) * Select.kr(mod_mix, [1.0, LFNoise1.kr(0.25).range(0.0, 1.0)]);
                var bit = LPF.ar(Decimator.ar(sig, Lag.kr(rate, 0.6) * mod, bits), 10000);
                ReplaceOut.ar(bus, XFade2.ar(sig, bit, actualMix * 2 - 1));
            }));

            keep.(SynthDef(\grainswavefold, {
                arg bus, mix = 0, drive = 0.75, sym = 0;
                var sig = In.ar(bus, 2);
                var pregain = drive.linexp(0, 1, 1, 64);
                var makeup = pregain.pow(-0.8);
                var pre = sig * pregain + sym;
                var folded = LeakDC.ar(sin(pre * (pi/2))) * makeup;
                ReplaceOut.ar(bus, XFade2.ar(sig, folded, Lag.kr(mix, 0.04) * 2 - 1));
            }));

            keep.(SynthDef(\grainsresonator, {
                arg bus, mix = 0.0, decay = 2.0, f1 = 220, f2 = 277, f3 = 330, f4 = 440, f5 = 554, flush = 0;
                var sig, exc, freqs, amps, wet, detune;
                sig = In.ar(bus, 2);
                exc = tanh(sig.sum * 0.15) * (1 - flush);
                freqs = [f1, f2, f3, f4, f5];
                amps = [1.0, 0.9, 0.8, 0.7, 0.6];
                wet = DynKlank.ar(`[freqs, amps, Array.fill(5, decay)], exc);
                wet = tanh(0.05 * wet * decay.pow(-0.75));
                detune = DelayC.ar(wet, 0.02, [0.006, 0.011]);
                wet = wet + detune;
                ReplaceOut.ar(bus, XFade2.ar(sig, wet, Lag.kr(mix, 0.04) * 2 - 1));
            }));

            keep.(SynthDef(\grainsglitch, {
                arg bus, buf, glitch_ratio = 0.0, mix = 1, minLength = 0.075, maxLength = 0.2, reverse = 0, pitch = 0, maxStutters = 5, gate_amt = 1, decay = 0, flush = 0, r1 = 0.5, r2 = 0.7491535, r3 = 1.4983071, r4 = 2;
                var sig, sr, frames, busy, rest, writePos, idle, cool, trig, len, start, ps, dur, on, el, t, rel, pos, fade, env, wet, lg;
                sig = In.ar(bus, 2);
                sr = SampleRate.ir;
                frames = BufFrames.ir(buf);
                writePos = Phasor.ar(0, 1, 0, frames);
                BufWr.ar(sig * (1 - flush), buf, writePos);
                #busy, rest = LocalIn.kr(2);
                idle = (2 + maxStutters) * (minLength + maxLength) * 0.25 * (1 - glitch_ratio).max(0.01) / glitch_ratio.max(0.0001);
                cool = (idle * 0.5).min(4);
                trig = Dust.kr((idle - cool).reciprocal) * (1 - rest) * (1 - busy);
                len = TRand.kr(minLength, maxLength, trig) * sr;
                start = (Latch.kr(writePos, trig) - len).wrap(0, frames);
                ps = Select.kr(TRand.kr(0, 1, trig) < pitch, [1, Select.kr(TIRand.kr(0, 3, trig), [r1, r2, r3, r4])]);
                dur = (TIRand.kr(2, maxStutters, trig) * len / ps).min(frames - len - (sr * 0.02)) / sr;
                on = Trig1.kr(trig, dur);
                el = Sweep.kr(trig, 1);
                LocalOut.kr([on, Trig1.kr(busy * (1 - on), cool)]);
                t = T2A.ar(trig);
                len = Latch.ar(len, t);
                rel = Phasor.ar(t, ps, 0, len);
                pos = Latch.ar(start, t) + Select.ar(TRand.kr(0, 1, trig) < reverse, [rel, len - rel]);
                lg = len * gate_amt;
                fade = (lg * 0.25).clip(1, sr * 0.005);
                env = (rel / fade).clip(0, 1).min(((lg - rel) / fade).clip(0, 1));
                wet = BufRd.ar(2, buf, pos, 1, 2) * env * (1 - (decay * (el / dur.max(0.001)).clip(0, 1)));
                ReplaceOut.ar(bus, LinXFade2.ar(sig, wet, (Lag.kr(on, 0.005) * Lag.kr(mix, 0.04) * 2) - 1));
            }));

            keep.(SynthDef(\grainshaas, {
                arg bus, mix = 0;
                var sig = In.ar(bus, 2), r = sig[1];
                ReplaceOut.ar(bus, [sig[0], (DelayN.ar(r, 0.05, 0.02) - r) * fin.(mix, 0.025) + r]);
            }));

            keep.(SynthDef(\grainsrotate, {
                arg bus, rspeed = 0;
                var sig = In.ar(bus, 2);
                ReplaceOut.ar(bus, (Rotate2.ar(sig[0], sig[1], LFSaw.kr(rspeed)) - sig) * Lag.kr(rspeed > 0, 0.04) + sig);
            }));

            keep.(SynthDef(\grainslevel, {
                arg bus, amp = 1;
                ReplaceOut.ar(bus, In.ar(bus, 2) * Lag.kr(amp, 0.05));
            }));

            keep.(SynthDef(\grainsbounce, {
                arg buf, bus, xf = 0.05;
                var sig = In.ar(bus, 2);
                var frames = BufFrames.ir(buf);
                var xframes = (xf.clip(0.005, BufDur.ir(buf)) * SampleRate.ir).round;
                var idx = Phasor.ar(0, 1, 0, frames * 4);
                var wpos = Select.ar(idx >= frames, [idx, (idx - frames).min(xframes)]);
                var w = ((idx - frames) / xframes).clip(0, 1);
                var existing = BufRd.ar(2, buf, wpos, loop: 0, interpolation: 1);
                PauseSelf.kr(A2K.kr(idx >= (frames + xframes)));
                BufWr.ar((sig * (w * 0.5pi).cos) + (existing * (w * 0.5pi).sin), buf, wpos, loop: 0);
            }));

            keep.(SynthDef(\grainslive, {
                arg buf, head, inL, inR, out, gain = 1, src = 1, mon = 0, pre = 0, rs = 0, rbus = 0, run = 1;
                var l = In.ar(inL) * gain, r = In.ar(inR) * gain, f = BufFrames.ir(buf), p = Phasor.ar(0, run, 0, f);
                var m = l + r * 0.5, x = Select.ar(rs, [Select.ar(src, [m, m, l, r]), (InFeedback.ar(rbus, 2).sum * (gain * 0.5)).tanh]), k = Lag.kr(pre, 0.1);
                var w = BufRd.ar(1, buf, p, 1, 1) * (k * run + 1 - run) + (x * run);
                var c = A2K.kr(p * (128 / f)).floor, t = Changed.kr(c), pk = RunningMax.kr(A2K.kr(Amplitude.ar(w, 0.001, 0.05)), t);
                BufWr.ar(w, buf, p);
                Out.kr(head, A2K.kr(p));
                SendReply.kr(t, '/grains_live', [Delay1.kr(c), Delay1.kr(pk)], 0);
                SendReply.kr(Impulse.kr(20) * run, '/grains_live', [c, pk], 1);
                Out.ar(out, [l, r] * Lag.kr(mon * (1 - rs), 0.05));
            }));

            keep.(SynthDef(\grainsrec, {
                arg buf, inL = 0, inR = 1, gain = 1, run = 0, src = 1, mon = 0, out = 0, gate = 1;
                var l = In.ar(inL, 1) * gain, r = In.ar(inR, 1) * gain;
                var mono = (l + r) * 0.5;
                var sig = [Select.ar(src, [l, mono, l, r]),
                           Select.ar(src, [r, mono, l, r])];
                var fade = EnvGen.kr(Env.asr(0.02, 1, 0.03), gate);
                RecordBuf.ar(sig, buf, recLevel: 1, preLevel: 0, run: run, loop: 0, doneAction: 0);
                SendPeakRMS.kr([l, r], 20, 3, "/grains_rec");
                Out.ar(out, sig * mon * fade);
            }));

            keep.(SynthDef(\grainsshimmer, {
                arg bus, mix = 0.0, lowpass1 = 13000, hipass1 = 1400, pitchv1 = 0.02, fb1 = 0.0, fbDelay1 = 0.15, shimmer_oct1 = 2, mod_mix = 1, flush = 0;
                var input = In.ar(bus, 2), kf = 1 - flush;
                var hpf = HPF.ar(input * kf, hipass1);
                var pit = PitchShift.ar(hpf, 0.5, shimmer_oct1, pitchv1, 1, mul: 10);
                var fbSig = LocalIn.ar(2);
                var fbClean = fbSig * fb1 * kf;
                var actualMix = Lag.kr(mix, 0.04) * Select.kr(mod_mix, [1.0, LFNoise1.kr(0.25).range(0.0, 1.0)]);
                var modTime;
                pit = LPF.ar((pit + fbClean), lowpass1);
                modTime = fbDelay1 + SinOsc.kr([0.07, 0.09], [0, 0.5pi], 0.5 * 0.004);
                LocalOut.ar(DelayC.ar(pit, 1.0, modTime.clip(0.001, 1.0)).softclip);
                ReplaceOut.ar(bus, input + (pit * actualMix));
            }));

            keep.(SynthDef(\grainsprism, {
                arg bus, mix = 0, tone = 0.5, ring = 1, flush = 0;
                var x = In.ar(bus, 2), f = tone.linexp(0, 1, 400, 1800), k = 1 - flush, h = LPF.ar(HPF.ar(x.sum * 0.5, f), f * 3);
                var en = LagUD.kr(Amplitude.kr(h, 0.004, 0.08), 0.005, 0.25), tr = LagUD.kr(((en / Lag.kr(en, 0.2).max(0.0001)) - 1.1).clip(0, 1), 0.004, 0.2);
                var g = LPF.ar((PitchShift.ar(h, 0.08, [2, 4], 0, 0.004) * [1 - (tone * 0.6), 0.4 + (tone * 0.6)]).sum, 14000) * ((0.75 + (tr * 0.8)) * k);
                var a = AllpassN.ar(g, 0.02, [0.0047, 0.0061], 0.05), q = LocalIn.ar(4), dt = [0.0413, 0.0517, 0.0631, 0.0739];
                var s01 = q[0] + q[1], d01 = q[0] - q[1], s23 = q[2] + q[3], d23 = q[2] - q[3], z = [s01 + s23, d01 + d23, s01 - s23, d01 - d23] * 0.5;
                z = OnePole.ar(DelayL.ar(z + [a[0], a[1], a[0].neg, a[1].neg], 0.08, dt + SinOsc.kr([0.31, 0.37, 0.43, 0.53], [0, 1, 2, 3], 0.0004) - ControlDur.ir), 0.15) * (0.001 ** (dt / ring));
                LocalOut.ar(z * k);
                ReplaceOut.ar(bus, x + ((a + ([z[0] + z[2], z[1] + z[3]] * ((1 - (0.001 ** (0.06 / ring))) ** 0.25))) * (Lag.kr(mix, 0.05).squared * (2 ** (tone * 1.2)) * 1.6)));
            }));

            keep.(SynthDef(\grainsdelay, {
                arg bus, wbus, db, mix = 0.0, delay = 0.5, ratio = 1, fb_amt = 0.3, dhpf = 20, lpf = 20000, w_rate = 0.0, w_depth = 0.0, stereo = 0.2, duck_amt = 0.0, flush = 0;
                var input, local, fb, delayed, wet, combinedMod, lfo2Rate, lfo3Rate;
                var baseLFO, drift, wobble, steps, dryAmp, duck;
                lfo2Rate = w_rate * (1 + LFNoise1.kr(0.13, 0.18));
                lfo3Rate = w_rate * 0.71;
                baseLFO = SinOsc.kr(w_rate * [0.6, 0.63]).sum * 0.5;
                drift = LFNoise2.kr(w_rate * 0.15) * 0.35;
                wobble = SinOsc.kr(lfo2Rate + (drift * 0.6)) * LFNoise2.kr(lfo3Rate * 0.25).range(0.5, 1.2) * 0.25;
                steps = Latch.kr(LFNoise0.kr(w_rate * 6.3), Dust.kr(w_rate * 4.7)) * 0.08;
                combinedMod = w_depth * Mix([baseLFO * 0.4, drift, wobble, steps]);
                input = In.ar(bus, 2);
                local = LocalIn.ar(2);
                fb = LPF.ar(HPF.ar(local, dhpf), lpf);
                fb = (1.35 * (1 - (stereo * 0.35)) * fb_amt * [fb[1], fb[0]]).softclip;
                delayed = BufDelayC.ar(db + [0, 1], (input + fb) * (1 - flush), (Lag.kr(delay * [1, ratio], 0.7) + combinedMod).min(5));
                wet = Balance2.ar(delayed[0], delayed[1], (SinOsc.kr(delay.max(0.1).reciprocal * 0.5) + (LFNoise2.kr(0.4) * 0.3)) * (stereo * 0.77));
                LocalOut.ar(wet);
                dryAmp = Amplitude.kr(input.sum, 0.005, 0.05);
                duck = LagUD.kr((1 - (dryAmp.sqrt * duck_amt * 6).clip(0, 1)), 0.15, 0.02);
                wet = wet * (Lag.kr(mix, 0.04) * 1.8 * duck);
                Out.ar(wbus, wet);
                ReplaceOut.ar(bus, input + wet);
            }));

            keep.(SynthDef(\grainshalo, {
                arg bus, wbus, hb, mix = 0, time = 0.48, fb = 0.43, depth = 0.46, rate = 0.252, sat = 0.64, tone = 4350, lowcut = 40, flush = 0;
                var x = In.ar(bus, 2), w = -2pi * SampleDur.ir, k = 1 - flush, fk = fb * k, a = (sat.cubed * 2) + 0.6667, ia = a.reciprocal;
                var dh = ((((rate * 10).log * 1.364376) - 0.8988).sin.squared * 0.25pi), al = 0.0986 - dh, ar = 0.0986 + dh, hc = (w * lowcut).exp.min(0.99999);
                var t = Lag.kr(time, 0.5), m = SinOsc.kr(rate, [0.5pi, 0], depth), lp = (w * tone).exp, l = LocalIn.ar(4), c = (x * a).clip2(1), s, d1, d2, wet;
                var line = { arg v, b, dt; LeakDC.ar(OnePole.ar(BufDelayL.ar(b, v, dt), lp), hc) };
                var ci = (w * 8750 * (0.31143 ** sat)).exp;
                s = OnePole.ar(OnePole.ar(c * ((c.squared * (ia * -0.33333)) + ia), ci), ci);
                s = ((OnePole.ar(s, (w * 670).exp) * 0.206) + (s * 0.794)) * k;
                d1 = line.((l[0..1] * fk) + s, hb + [0, 1], (t * 0.75) + (m * 0.005));
                d2 = line.((l[2..3] * fk) - s - (d1 * (k * 0.5)), hb + [2, 3], t + ([(m[0] * al.cos) + (m[1] * al.sin), ((m[0] * ar.cos) + (m[1] * ar.sin)) * 0.51] * 0.0075));
                LocalOut.ar(d1 ++ d2);
                wet = (d1 + d2) * (Lag.kr(mix, 0.05).squared * 1.45);
                Out.ar(wbus, wet);
                ReplaceOut.ar(bus, x + wet);
            }));

            keep.(SynthDef(\grainsverb, {
                arg bus, dbus, mix = 0, ser = 0.25, decay = 0.9, damp = 0.3, pre = 0.02, mdepth = 0.3, mrate = 0.5, flush = 0, frz = 0;
                var x = In.ar(bus, 2), r = 29761.reciprocal, kill = 1 - flush, fz = Lag.kr(frz, 0.1), nfz = 1 - fz, dk = decay + ((0.9999 - decay) * fz), dm = damp * nfz;
                var g = { arg t, k; k.sign * (-3 * t / log10(k.abs)) };
                var ap = { arg s, t, k; AllpassN.ar(s, t * r, t * r, g.(t * r, k)) };
                var md = Lag.kr((mdepth * 0.005 / mrate.max(0.05)).min(0.03), 0.5);
                var m = md * (1 + SinOsc.kr(mrate * [1, 0.89] * LFDNoise3.kr(0.13 ! 2, 0.4, 1), [0, 1.6]));
                var d = DelayN.ar(HPF.ar(x - (In.ar(dbus, 2) * (1 - Lag.kr(ser, 0.05))), 80) * (kill * nfz), 0.25, pre);
                var a1, a2, a3, a4, b1, b2, b3, b4, wl, wr;
                d = ap.(d, [142, 151], 0.75);
                d = ap.(d, [107, 113], 0.75);
                d = ap.(d, [379, 397], 0.625);
                d = ap.(d, [277, 289], 0.625);
                a1 = AllpassC.ar(d[1] + (LocalIn.ar(1) * dk), 672 * r + 0.06, 672 * r + m[0], g.(672 * r, -0.7));
                a2 = OnePole.ar(DelayN.ar(a1, 4453 * r, 4453 * r), dm) * dk;
                a3 = ap.(a2, 1800, 0.5);
                a4 = DelayN.ar(a3, 3720 * r, 3720 * r);
                b1 = AllpassC.ar(d[0] + (a4 * dk), 908 * r + 0.06, 908 * r + m[1], g.(908 * r, -0.7));
                b2 = OnePole.ar(DelayN.ar(b1, 4217 * r, 4217 * r), dm) * dk;
                b3 = ap.(b2, 2656, 0.5);
                b4 = DelayN.ar(b3, 3163 * r, 3163 * r);
                LocalOut.ar(b4 * kill);
                wl = b1 + DelayN.ar(b1, 2700 * r, 2700 * r) + b4 - DelayN.ar(a1, 1990 * r, 1990 * r) - a2 - b3;
                wr = a1 + DelayN.ar(a1, 3300 * r, 3300 * r) + a4 - a3 - DelayN.ar(b1, 2100 * r, 2100 * r) - DelayN.ar(b3, 200 * r, 200 * r);
                ReplaceOut.ar(bus, x + ([wl, wr] * (Lag.kr(mix, 0.05) * 0.71 * (1 - decay.squared.squared).sqrt)));
            }));

            keep.(SynthDef(\grainsbib, {
                arg bus, dbus, mix = 0, ser = 0.25, decay = 0.9, damp = 0.3, pre = 0.02, mdepth = 0.3, mrate = 0.5, shim = 0.5, flush = 0, frz = 0;
                var x = In.ar(bus, 2), r = 24000.reciprocal, cd = ControlDur.ir, kill = 1 - flush, fz = Lag.kr(frz, 0.1), nfz = 1 - fz;
                var g = (decay ** 1.2372 * 1.0493).min(1), gd = (1 - g) * fz + g, g3 = (1 - (g * 0.954)) * fz + (g * 0.954), dm = damp ** 0.738 * nfz;
                var ap = { arg s, t; AllpassN.ar(s, t * r, t * r, t * r * -9.96578) };
                var apw = { arg s, t, m; var dt = (t * r) - m; AllpassL.ar(s, t * r, dt, dt * -9.96578) };
                var m = (SinOsc.kr(mrate * [0.33514, 0.33514, 1.04914, 1.04914], [0.5pi, 0, 0.5pi, 0]) + 1) * Lag.kr((mdepth * 0.0022222 / mrate.max(0.05)).min(0.012), 0.5);
                var saw = LFSaw.kr(5.859375, [0, -1]), e = cd * 11.71875, sd = (TRand.kr(0.0853542, 0.1706462, saw < (e * 0.5 - 1)) - cd - (saw * 0.0853333)).max(0);
                var sw = (1 - e - saw.abs).max(0) * ((shim.squared * 3.125 / ((1 - g).max(0) ** 0.25 * -4 + 5)).min(0.85) * nfz / (1 - e - e));
                var i = LPF.ar(DelayN.ar(x - (In.ar(dbus, 2) * (1 - Lag.kr(ser, 0.05))), 0.25, pre), 10500) * (kill * nfz * 0.125);
                var il = i[0], ir = i[1], wp = LocalIn.ar(2), t, fb, a1, a2, a3, a4, b1, b2, b3, w;
                t = ap.(ap.(ap.(ap.(il + ir, 142) + il - ir, 107), 379), 277);
                b1 = ap.(OnePole.ar(DelayN.ar(wp[1], 2108 * r, 2108 * r - cd), dm) + (ir * 0.5), 2656);
                b2 = DelayL.ar(b1, 1581 * r, 1581 * r - cd - m[3]);
                fb = LeakDC.ar(b2 * g3, fz * 0.0315 + 0.968);
                fb = fb * (Amplitude.ar(fb, 0.018, 8).max(0.25).reciprocal * 0.25);
                a1 = apw.(t + fb, 672, m[0]);
                a2 = ap.(a1, 95);
                a3 = ap.(OnePole.ar(DelayN.ar(wp[0], 2226 * r, 2226 * r - cd), dm) * gd + (il * 0.5), 1800);
                a4 = DelayL.ar(a3, 1860 * r, 1860 * r - m[2]);
                b3 = apw.(a4 * gd + t, 908, m[1]);
                w = [a2 + (DelayL.ar(wp[0], 0.26, sd) * sw).sum, b3 + (DelayL.ar(wp[1], 0.26, sd) * sw).sum].clip2(1.41421);
                LocalOut.ar(w * (w.squared * -0.1666667 + 1) * kill);
                ReplaceOut.ar(bus, x + ([a1 + a3 + b2, a2 + a4 + b1] * (Lag.kr(mix, 0.05) * 3.9 * (1 - (g.squared.squared * 0.85)).sqrt)));
            }));

            keep.(SynthDef(\grainscity, {
                arg bus, dbus, mix = 0, ser = 0.25, decay = 0.9, pre = 0.02, pos = 1, flush = 0, frz = 0;
                var x = In.ar(bus, 2), r = 24000.reciprocal, kill = 1 - flush, fz = Lag.kr(frz, 0.1), nfz = 1 - fz;
                var i = DelayN.ar(x - (In.ar(dbus, 2) * (1 - Lag.kr(ser, 0.05))), 0.25, pre) * (kill * nfz);
                var gb = decay ** 1.314, e = Amplitude.kr(i, 0.01, 0.1);
                var g = ((Slew.kr((gb + (1 - (1 - e[0].max(e[1]).min(1)).cubed * 0.4228)).min(0.97868), 23, 23) + OnePole.kr(WhiteNoise.kr(0.111), 0.703)) * nfz + (fz * 0.99995)) * kill;
                var t = IndexL.kr(LocalBuf.newFrom(#[19, 23, 24, 29, 41, 43, 47, 70, 73, 79, 113, 127, 131, 151, 181, 222, 239, 302, 384, 445, 460, 632, 635, 830, 1327, 1449, 1657, 1880, 1903, 2083, 2114, 2178, 2801, 2990, 3309, 3425]), Lag.kr(pos, 0.5) * 27 + #[3, 7, 8, 2, 4, 6, 0, 1, 5]) * r;
                var er = { arg v, ix; var h; ix.do({ arg k, n; h = DelayL.ar(v, 0.143, t[k]); if(n < 2, { v = MulAdd(h.sum, -2/3, h) }) }); h[0] - (h[1] + h[2] * 2) };
                var eL = er.(i[0], #[[0, 1, 2], [3, 4, 5], [6, 7, 8]]), eR = er.(i[1], #[[2, 5, 8], [1, 4, 7], [0, 3, 6]]), u = i + ([eL, eR] * 0.5625);
                var mx = { arg v; MulAdd(v.sum, -1/3, v) }, dl = { arg v, d; DelayN.ar(v, d * r, d * r) };
                var inj = { arg h, w; var s = h.sum, o = MulAdd(s, -1/3, h[0]), c = MulAdd(s, g * (-1/3), w); [o, MulAdd(h[1..5], g, c) ++ [MulAdd(o + Delay2.ar(o), g * 0.5, w)]] };
                var q = #[1449, 1657, 2083, 113, 151, 181] * r, v = mx.(DelayN.ar(LocalIn.ar(6), q, q - ControlDur.ir)), hl, hr;
                #[[830, 2178, 3309, 635, 1880, 3425], [29, 1327, 79, 445, 70, 460], [23, 47, 73, 239, 1495, 2801], [19, 43, 384, 302, 0.5, 24]].do({ arg d; v = mx.(dl.(v, d)) });
                hr = inj.(dl.(v, #[1903, 41, 2114, 632, 127, 222]), u[0]);
                v = hr[1];
                #[[1903, 19, 23, 29, 830, 1449], [41, 43, 47, 1327, 2178, 1657], [2114, 384, 73, 79, 3309, 2083], [632, 302, 239, 445, 635, 113], [127, 131, 2990, 70, 1880, 151]].do({ arg d; v = mx.(dl.(v, d)) });
                hl = inj.(dl.(v, #[222, 24, 2801, 460, 3425, 181]), u[1]);
                LocalOut.ar(hl[1]);
                ReplaceOut.ar(bus, x + (LPF.ar(MulAdd([hl[0], hr[0]], -0.89, [eL, eR] * 0.3516), 7000) * (Lag.kr(mix, 0.05) * (1 - gb.squared).sqrt)));
            }));

            keep.(SynthDef(\grainstilt, {
                arg bus, tilt = 0;
                var sig = In.ar(bus, 2);
                var g = Lag.kr(tilt, 0.05);
                sig = BLowShelf.ar(sig, 800, 1, g.neg);
                sig = BHiShelf.ar(sig, 800, 1, g);
                ReplaceOut.ar(bus, sig);
            }));

            keep.(SynthDef(\grainsdimension, {
                arg bus, mix = 0;
                var x = In.ar(bus, 2), m = LPF.ar(HPF.ar(x.sum * 0.5, 140), 11000), ph = [0, 2pi / 3, 4pi / 3];
                var w = DelayC.ar(m, 0.02, SinOsc.kr(0.5, ph, 0.005, 0.0105) + SinOsc.kr(5.5, ph + 0.5, 0.00045));
                var e = (x * 0.56) + ([w[0] + (w[1] * 0.7) - (w[2] * 0.45), w[2] + (w[1] * 0.7) - (w[0] * 0.45)] * 1.19);
                ReplaceOut.ar(bus, (e - x) * fin.(mix, 0.03).sqrt + x);
            }));

            keep.(SynthDef(\grainsmain, { arg bus, out = 0, width = 1;
                var sig = In.ar(bus, 2), m, s;
                m = (sig[0] + sig[1]) * 0.5;
                s = (sig[0] - sig[1]) * 0.5 * width.clip(0, 2);
                Out.ar(out, [m + s, m - s]);
            }));
            if(stamp.size > 0, { { File.use(defDir ++ "stamp", "w", { arg f; f.write(stamp) }) }.try });
        });

        context.server.sync;

        pg = ParGroup.head(context.xg);
        pgv = Array.fill(nv, { ParGroup.head(pg) });
        vctl = Array.fill(nv, { arg i; Synth.head(pgv[i], \grainsvctl, [\out, vcBus[i].index]) });
        dg = ParGroup.after(pg);
        vfg = ParGroup.after(dg);
        vfDef = Array.fill(nv, { \grainsvoicedry });
        vfOn = Array.fill(nv, { false });
        vfPend = Array.fill(nv, { false });
        vfilt = Array.fill(nv, { arg i;
            Synth.newPaused(\grainsvoicedry,
                [\in, voiceBus[i].index, \out, busMain.index], vfg, 'addToTail');
        });

        fxBitcrush = Synth.newPaused(\grainsbitcrush, [\bus, busMain.index, \mix, 0], context.xg, 'addToTail');
        fxResonator = Synth.newPaused(\grainsresonator, [\bus, busMain.index, \mix, 0], context.xg, 'addToTail');
        fxEq = Synth.newPaused(\grainseq, [\bus, busMain.index], context.xg, 'addToTail');
        fxTilt = Synth.newPaused(\grainstilt, [\bus, busMain.index, \tilt, 0], context.xg, 'addToTail');
        fxWavefold = Synth.newPaused(\grainswavefold, [\bus, busMain.index, \mix, 0], context.xg, 'addToTail');
        fxRingmod = Synth.newPaused(\grainsringmod, [\bus, busMain.index], context.xg, 'addToTail');
        fxShaper = Synth.newPaused(\grainsshaper, [\bus, busMain.index, \buf, bufSine, \mix, 0], context.xg, 'addToTail');
        fxGlitch = Synth.newPaused(\grainsglitch, [\bus, busMain.index, \buf, glitchBuffer, \mix, 0], context.xg, 'addToTail');
        fxTape = Synth.newPaused(\grainstape, [\bus, busMain.index], context.xg, 'addToTail');
        fxReel = Synth.newPaused(\grainsreel, [\bus, busMain.index], context.xg, 'addToTail');
        fxWobble = Synth.newPaused(\grainswobble, [\bus, busMain.index, \buf, wobbleBuffer, \mix, 0], context.xg, 'addToTail');
        fxGenloss = Synth.newPaused(\grainsgenloss, [\bus, busMain.index], context.xg, 'addToTail');
        octBus = Bus.audio(context.server, 2);
        octMix = [0, 0];
        fxOctTap = Synth.newPaused(\grainsocttap, [\bus, busMain.index, \obus, octBus.index], context.xg, 'addToTail');
        fxSub = Synth.newPaused(\grainssub, [\bus, busMain.index, \obus, octBus.index], context.xg, 'addToTail');
        fxSuper = Synth.newPaused(\grainssuper, [\bus, busMain.index, \obus, octBus.index], context.xg, 'addToTail');
        fxShimmer = Synth.newPaused(\grainsshimmer, [\bus, busMain.index, \mix, 0], context.xg, 'addToTail');
        fxPrism = Synth.newPaused(\grainsprism, [\bus, busMain.index], context.xg, 'addToTail');
        fxRotate = Synth.newPaused(\grainsrotate, [\bus, busMain.index, \rspeed, 0], context.xg, 'addToTail');
        fxStChorus = Synth.newPaused(\grainsstchorus, [\bus, busMain.index], context.xg, 'addToTail');
        fxVibe = Synth.newPaused(\grainsvibe, [\bus, busMain.index], context.xg, 'addToTail');
        fxDimension = Synth.newPaused(\grainsdimension, [\bus, busMain.index, \mix, 0], context.xg, 'addToTail');
        fxHaas = Synth.newPaused(\grainshaas, [\bus, busMain.index], context.xg, 'addToTail');
        fxOtt = Synth.newPaused(\grainsott, [\bus, busMain.index], context.xg, 'addToTail');
        fxLevel = Synth.new(\grainslevel, [\bus, busMain.index], context.xg, 'addToTail');
        fxSpiral = Synth.newPaused(\grainsspiral, [\bus, busMain.index, \buf, spiralBuffer], context.xg, 'addToTail');
        fxHalo = Synth.newPaused(\grainshalo, [\bus, busMain.index, \wbus, busDly.index, \hb, haloBuf[0].bufnum], context.xg, 'addToTail');
        fxDelay = Synth.newPaused(\grainsdelay, [\bus, busMain.index, \wbus, busDly.index, \db, dlyBuf[0].bufnum, \mix, 0], context.xg, 'addToTail');
        fxVerb = Synth.newPaused(\grainsverb, [\bus, busMain.index, \dbus, busDly.index], context.xg, 'addToTail');
        fxBib = Synth.newPaused(\grainsbib, [\bus, busMain.index, \dbus, busDly.index], context.xg, 'addToTail');
        fxCity = Synth.newPaused(\grainscity, [\bus, busMain.index, \dbus, busDly.index], context.xg, 'addToTail');
        fxMain = Synth.new(\grainsmain, [\bus, busMain.index, \out, context.out_b.index], context.xg, 'addToTail');

        reportRate = 30;
        this.setReport(nv * nlMax);

        [4, 5, 6, 10, 14].do({ arg pairs;
            this.addCommand(("set_win" ++ pairs).asSymbol,
                "i" ++ String.fill(pairs * 2, { $f }),
                { arg msg; this.setWin(msg, pairs) });
        });
        this.addCommand("set_one", "isf", { arg msg; this.setVoice(msg[1].asInteger, msg[2].asSymbol, msg[3]); });
        this.addCommand("set_pq", "ifffff", { arg msg; this.setFive(msg, #[\pq1, \pq2, \pq3, \pq4, \pq5]) });
        this.addCommand("set_lr", "ifffff", { arg msg; this.setFive(msg, #[\lrate1, \lrate2, \lrate3, \lrate4, \lrate5]) });
        this.addCommand("set_all", "siffffff", { arg msg; var key = msg[1].asSymbol, n = msg[2].asInteger.clip(0, nv), i = 0, m = Array.new(n); while({ i < n }, { m = m.add(this.voiceMsg(i, key, msg[i + 3])); i = i + 1 }); if(n > 0, { context.server.sendBundle(nil, *m) }) });
        this.addCommand("hello", "", { nornsAddr.sendMsg("/grains/hello", stale.binaryValue) });
        this.addCommand("reseed", "", { this.reseedAll });
        this.addCommand("quality", "i", { arg msg; lq = (msg[1] > 0).binaryValue; this.setLoop });
        this.addCommand("binaural", "i", { arg msg; lb = (msg[1] > 0).binaryValue; this.setLoop });
        this.addCommand("reseed_one", "i", { arg msg; this.reseedVoice(msg[1].asInteger) });
        this.addCommand("active", "ii", { arg msg; var i = msg[1].asInteger; var on = msg[2] > 0; if((i >= 0) and: { i < nv } and: { on != actives[i] }, { actives[i] = on; if(on, { if(buffers[i] !== silent, { this.startVoice(i) }); }, { this.stopVoice(i); this.clearState(i); }); }); });
        this.addCommand("mute", "ii", { arg msg; var i = msg[1].asInteger; if((i >= 0) and: { i < nv }, { this.mute(i, msg[2] > 0) }) });
        this.addCommand("layers", "ii", { arg msg; var i = msg[1].asInteger; if((i >= 0) and: { i < nv }, { this.setLayers(i, msg[2].asInteger); }); });
        this.addCommand("clear", "i", { arg msg; var i = msg[1].asInteger; if((i >= 0) and: { i < nv }, { var old = buffers[i], oldR = bufR[i]; loadTok[i] = loadTok[i] + 1; if(i == liveSlot, { this.liveStop }); this.liveSet(i, false); buffers[i] = silent; bufR[i] = silent; this.forget(i); nls[i] = 1; this.unmute(i); this.stopVoice(i); this.clearState(i); this.dropBufs(old, oldR) }); });
        this.addCommand("read", "isfff", { arg msg; this.readChunk(msg[1].asInteger, msg[2].asString, msg[3], msg[4], msg[5]); });
        this.addCommand("move", "ii", { arg msg; this.moveVoice(msg[1].asInteger, msg[2].asInteger); });
        this.addCommand("report_rate", "f", { arg msg; reportRate = msg[1]; if(reporter.notNil, { reporter.set(\rate, reportRate) }); });
        this.addCommand("report_geom", "ii", { arg msg; this.setGeom(msg[1].asInteger, msg[2].asInteger); });
        [
            [fxDelay, \d_time, \delay, \d_ratio, \ratio, \d_fb, \fb_amt, \d_hpf, \dhpf, \d_lpf, \lpf, \d_wrate, \w_rate, \d_stereo, \stereo, \d_duck, \duck_amt],
            [fxShimmer, \sh_oct, \shimmer_oct1, \sh_lowpass, \lowpass1, \sh_hipass, \hipass1, \sh_pitchv, \pitchv1, \sh_fb, \fb1, \sh_fbdelay, \fbDelay1, \sh_mod, \mod_mix],
            [fxWobble, \wobble_amp, \wobble_amp, \wobble_rpm, \wobble_rpm, \flutter_amp, \flutter_amp, \flutter_freq, \flutter_freq, \flutter_var, \flutter_var],
            [fxBitcrush, \bc_mod, \mod_mix, \bc_rate, \rate, \bc_bits, \bits],
            [fxResonator, \reso_decay, \decay],
            [fxWavefold, \wf_drive, \drive, \wf_sym, \sym],
            [fxGlitch, \gl_min, \minLength, \gl_max, \maxLength, \gl_stutters, \maxStutters, \gl_rev, \reverse, \gl_pitch, \pitch, \gl_gate, \gate_amt, \gl_decay, \decay],
            [fxRingmod, \ringmod_rate, \rate, \ringmod_sweep, \sweep],
            [fxSpiral, \spiral_bpm, \bpm, \spiral_div, \div, \spiral_feedback, \feedback, \spiral_rise, \rise, \spiral_glide, \glide, \spiral_span, \span, \spiral_tone, \tone],
            [fxVibe, \vibe_drift, \drift],
            [fxPrism, \prism_tone, \tone, \prism_ring, \ring],
            [fxHalo, \halo_time, \time, \halo_fb, \fb, \halo_depth, \depth, \halo_rate, \rate, \halo_sat, \sat, \halo_tone, \tone, \halo_lowcut, \lowcut],
            [[fxVerb, fxBib, fxCity], \rev_series, \ser, \rev_decay, \decay, \rev_damp, \damp, \rev_pre, \pre, \rev_mdepth, \mdepth, \rev_mrate, \mrate, \rev_freeze, \frz],
            [fxBib, \rev_shim, \shim],
            [fxCity, \rev_pos, \pos]
        ].do({ arg row; var ids = row[0].asArray.collect({ arg s; s.nodeID }); row.drop(1).pairsDo({ arg cmd, key; this.addCommand(cmd, "f", { arg msg; ids.do({ arg id; context.server.sendMsg(15, id, key, msg[1]) }) }) }) });
        this.addCommand("rev_mix", "f", { arg msg; revMix = msg[1]; this.revRun });
        this.addCommand("rev_sel", "i", { arg msg; revSel = msg[1].asInteger.clip(0, 2); this.revRun });
        this.addCommand(\d_wdepth, "f", { arg msg; fxDelay.set(\w_depth, msg[1] / 100); });
        [
            ["d_mix", fxDelay, \mix, 5.1], ["sh_mix", fxShimmer, \mix, 1.6], ["tilt", fxTilt, \tilt, 0.06],
            ["dimension_mix", fxDimension, \mix, 0.06], ["tape_mix", fxTape, \mix, 0.06], ["shaper_mix", fxShaper, \mix, 0.06],
            ["wobble_mix", fxWobble, \mix, 0.3], ["haas", fxHaas, \mix, 0.06], ["rspeed", fxRotate, \rspeed, 0.06],
            ["bc_mix", fxBitcrush, \mix, 0.06], ["reso_mix", fxResonator, \mix, 5.1], ["wf_mix", fxWavefold, \mix, 0.06],
            ["ringmod_mix", fxRingmod, \mix, 0.06], ["stchorus_mix", fxStChorus, \mix, 0.06], ["vibe_mix", fxVibe, \mix, 0.06],
            ["spiral_mix", fxSpiral, \mix, 2.8], ["genloss_mix", fxGenloss, \mix, 0.06],
            ["reel_mix", fxReel, \mix, 0.06], ["ott_mix", fxOtt, \mix, 0.06], ["halo_mix", fxHalo, \mix, 2.1], ["prism_mix", fxPrism, \mix, 4.1]
        ].do({ arg r; var id = r[1].nodeID; this.addCommand(r[0], "f", { arg msg; context.server.sendMsg(15, id, r[2], msg[1]); this.fxRun(r[1], msg[1] != 0, r[3]) }) });
        this.addCommand("sub_mix", "f", { arg msg; this.octSet(0, msg[1]) });
        this.addCommand("super_mix", "f", { arg msg; this.octSet(1, msg[1]) });
        this.addCommand("sub_detune", "f", { arg msg; fxSub.set(\detune, msg[1]); fxSuper.set(\detune, msg[1]) });
        this.addCommand("master", "f", { arg msg; fxLevel.set(\amp, msg[1]) });
        this.addCommand("m_width", "f", { arg msg; fxMain.set(\width, msg[1]) });
        this.addCommand("eq_low", "f", { arg msg; eqLow = msg[1]; fxEq.set(\low, msg[1]); this.updateEq });
        this.addCommand("eq_mid", "f", { arg msg; eqMid = msg[1]; fxEq.set(\mid, msg[1]); this.updateEq });
        this.addCommand("eq_high", "f", { arg msg; eqHigh = msg[1]; fxEq.set(\high, msg[1]); this.updateEq });
        this.addCommand("reso_freqs", "fffff", { arg msg; fxResonator.set(\f1, msg[1], \f2, msg[2], \f3, msg[3], \f4, msg[4], \f5, msg[5]) });
        this.addCommand("gl_ratio", "f", { arg msg; glRatio = msg[1]; fxGlitch.set(\glitch_ratio, msg[1]); this.updateGlitch });
        this.addCommand("gl_ratios", "ffff", { arg msg; fxGlitch.set(\r1, msg[1], \r2, msg[2], \r3, msg[3], \r4, msg[4]) });
        this.addCommand("gl_mix", "f", { arg msg; glMix = msg[1]; fxGlitch.set(\mix, msg[1]); this.updateGlitch });
        this.addCommand("bounce", "fsff", { arg msg; this.bounce(msg[1], msg[2].asString, msg[3], msg[4]) });
        this.addCommand("rec_start", "sfffff", { arg msg; this.recStart(msg[1].asString, msg[2], msg[3], msg[4], msg[5], msg[6]) });
        this.addCommand("rec_stop", "i", { arg msg; this.recStop(msg[1].asInteger) });
        this.addCommand("live_start", "ifif", { arg msg; this.liveStart(msg[1].asInteger, msg[2], msg[3], msg[4]) });
        this.addCommand("live_stop", "", { this.liveStop });
        this.addCommand("live_run", "i", { arg msg; liveRun = msg[1] > 0; if(liveSyn.notNil, { liveSyn.set(\run, liveRun.binaryValue) }) });
        this.addCommand("live_in", "ffffff", { arg msg;
            liveIn = msg.drop(1);
            if(liveSyn.notNil, { liveSyn.set(\gain, liveIn[0], \src, liveIn[1], \mon, liveIn[2], \pre, liveIn[3], \rs, liveIn[5]); this.liveNorm });
        });
        this.addCommand("live_save", "is", { arg msg; this.liveSave(msg[1].asInteger, msg[2].asString) });

        oState = OSCFunc({ |msg| if(msg.size > 3, { nornsAddr.sendMsg("/grains/state", curStride, *msg.copyToEnd(3)) }) }, '/grains_state', context.server.addr);
        oRec = OSCFunc({ |msg| nornsAddr.sendMsg("/grains/rec_level", msg[3], msg[5]); }, '/grains_rec', context.server.addr);
        oLive = OSCFunc({ |msg|
            var c = msg[3].asInteger.clip(0, wfCols - 1), pk = msg[4];
            if((liveSlot >= 0) and: { liveCols.notNil }, {
                if(msg[2] > 0, { liveCols[c] = max(liveCols[c], pk) }, { liveCols[c] = pk; nornsAddr.sendMsg("/grains/live", liveSlot, c, pk) });
                this.liveNorm;
            });
        }, '/grains_live', context.server.addr);
    }

    free {
        recOn = false;
        fxTok = IdentityDictionary.new;
        fxLive = IdentityDictionary.new;
        if(vfTok.notNil, { vfTok = vfTok + 1 });
        if(oState.notNil, { oState.free });
        if(oRec.notNil, { oRec.free });
        if(oLive.notNil, { oLive.free });
        if(liveSyn.notNil, { liveSyn.free });
        if(recSyn.notNil, { recSyn.free });
        if(recBuf.notNil, { recBuf.free });
        voices.do({ arg row; row.do({ arg x; if(x.notNil, { x.free }) }) });
        [reporter, fxMain, fxDelay, fxShimmer, fxTilt, fxDimension, fxEq, fxTape,
         fxShaper, fxWobble, fxBitcrush, fxWavefold, fxResonator, fxGlitch,
         fxHaas, fxRotate, fxRingmod, fxStChorus, fxVibe, fxSpiral, fxGenloss, fxSub, fxSuper, fxOctTap, fxReel, fxOtt, fxVerb, fxBib, fxCity, fxLevel, fxHalo, fxPrism, vfg, dg].do({ arg x; if(x.notNil, { x.free }); });
        if(pgv.notNil, { pgv.do({ arg g; if(g.notNil, { g.free }) }) });
        if(pg.notNil, { pg.free });
        (buffers ++ bufR).asSet.do({ arg b; if(b.notNil and: { b !== silent }, { b.free }) });
        [wobbleBuffer, glitchBuffer, spiralBuffer, bufSine, dlyBuf, haloBuf].flat.do({ arg b; if(b.notNil, { b.free }) });
        if(silent.notNil, { silent.free });
        if(nullBuf.notNil, { nullBuf.free });
        [voiceBus, vcBus].do({ arg a; if(a.notNil, { a.do({ arg b; if(b.notNil, { b.free }) }) }) });
        [stateBus, busMain, busDly, winBus, octBus].do({ arg b; if(b.notNil, { b.free }) });
        if(heads.notNil, { heads.do({ arg b; b.free }) });
    }
}

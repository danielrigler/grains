Engine_grains : CroneEngine {
	classvar <vk, <gk, srcHash = 0, nv = 6, nl = 14, cols = 128, mem = 3670016, memMax = 50331648, dir = "/home/we/dust/audio/grains/";
	var s, lua, bus, vb, wb, gb, hb, memBuf, tap, core, ix, bufs, tok, want, cur, busy, live = -1, liveGen = 0, rec, rx, stale;

	*initClass {
		vk = #[weight1, weight2, weight3, weight4, weight5, lrate1, lrate2, lrate3, lrate4, lrate5, lamp1, lamp2, lamp3, lamp4, lamp5, pq1, pq2, pq3, pq4, pq5,
			pm, plag, rateSlew, revprob, panwidth, panmode, ampfloor, mrate, prate, cutoff, res, hpf, vamp, vampLag];
		gk = #[report_rate, binaural, master, limiter, m_width, haas, rspeed,
			bc_mix, bc_mod, bc_rate, bc_bits,
			reso_mix, reso_type, reso_decay, reso_f1, reso_f2, reso_f3, reso_f4, reso_f5,
			eq_low, eq_mid, eq_high, tilt, tilt_pos, filter_pos, f_cut, f_res, f_hpf,
			wf_mix, wf_drive, wf_sym, ringmod_mix, ringmod_rate, ringmod_sweep, shaper_mix,
			dr_mix, dr_drive, dr_tone, dr_style, fz_mix, fz_gain, fz_bias, fz_sub, fz_up, fz_tone,
			gl_ratio, gl_mix, gl_min, gl_max, gl_stutters, gl_rev, gl_pitch, gl_gate, gl_decay, gl_r1, gl_r2, gl_r3, gl_r4,
			ws_mix, ws_size, ws_repeat, ws_shuffle, ws_flip, ws_pitch, ws_skip, ws_melt, ws_grit,
			spec_mix, spec_blur, spec_thin, spec_scatter, spec_freeze, remap_mix, remap_stretch, remap_center,
			tape_mix, tp_in, tp_tilt, tp_shape, tp_flut, tp_speed, tp_bias, tp_bump, tp_freq, tp_out, reel_mix, wobble_mix, wobble_amp, wobble_rpm, flutter_amp, flutter_freq, flutter_var, genloss_mix, tape_pos,
			sub_mix, super_mix, sub_detune,
			sh_mix, sh_mod, sh_oct, sh_pitchv, sh_lowpass, sh_hipass, sh_fbdelay, sh_fb,
			prism_mix, prism_tone, prism_color, prism_crisp, prism_motion, prism_ring, stchorus_mix, vibe_mix, vibe_drift, dimension_mix, ott_mix, max_high, max_low, bass_mix, bass_note, bass_range, bass_growl, bass_punch, bass_length, bass_glide,
			spiral_mix, spiral_bpm, spiral_div, spiral_feedback, spiral_rise, spiral_glide, spiral_span, spiral_tone, spiral_spin,
			halo_mix, halo_time, halo_fb, halo_depth, halo_rate, halo_sat, halo_tone, halo_lowcut,
			d_mix, d_time, d_ratio, d_fb, d_hpf, d_lpf, d_wrate, d_wdepth, d_stereo, d_duck,
			rev_mix, rev_sel, rev_series, rev_decay, rev_damp, rev_pre, rev_mdepth, rev_mrate, rev_freeze, rev_shim, rev_pos, rev_size,
			live_gain, live_src, live_mon, live_pre, live_norm, live_rs, live_run];
		srcHash = this.fileHash;
	}

	*fileHash { ^{ File.use(this.filenameSymbol.asString, "r", { |f| f.readAllString }).hash }.try({ 0 }) }

	*new { |context, doneCallback| ^super.new(context, doneCallback) }

	cmd { |...a| s.sendMsg("/u_cmd", core.nodeID, ix, *a) }

	ok { |i| ^(i >= 0) and: { i < nv } }

	drop { |b| if(b.notNil, { fork { 2.5.wait; if(bufs.includes(b).not, { b.free }) } }) }

	peaks { |b|
		var c = Condition.new, x = Buffer.alloc(s, cols), r;
		s.sendMsg("/b_gen", x.bufnum, "grpeaks", b.bufnum);
		s.sync;
		x.getn(0, cols, { |v| r = v; c.unhang });
		c.hang;
		^[r, x]
	}

	put { |i, b| var old = bufs[i]; bufs[i] = b; this.cmd(\buf, i, if(b.isNil, -1, { b.bufnum })); this.drop(old) }

	halt { |i| if(i == live, { liveGen = liveGen + 1; live = -1; this.cmd(\live, -1) }) }

	fail { |i, t, id| if(t == tok[i], { tok[i] = tok[i] + 1; lua.sendMsg("/grains/fail", id) }) }

	read { |i, path, dur, rnd, at, id|
		tok[i] = tok[i] + 1;
		if(File.exists(path).not, { ^this.fail(i, tok[i], id) });
		want[i] = [path, dur, rnd, at, id, tok[i]];
		if(busy[i], { ^this });
		busy[i] = true;
		fork {
			0.02.wait;
			while({ want[i].notNil }, {
				cur[i] = want[i];
				want[i] = nil;
				{ this.load(i, *cur[i]) }.try({ |e| e.reportError; this.fail(i, cur[i][5], cur[i][4]) });
			});
			cur[i] = nil;
			busy[i] = false;
		};
	}

	load { |i, path, dur, rnd, at, id, t|
		var sf, n, sr, ch, num, start, b, pk, x;
		if(t != tok[i], { ^nil });
		sf = SoundFile.openRead(path);
		if(sf.isNil, { ^this.fail(i, t, id) });
		n = sf.numFrames; sr = sf.sampleRate; ch = sf.numChannels.clip(1, 2);
		sf.close;
		if((n <= 4096) or: { sr <= 0 }, { ^this.fail(i, t, id) });
		num = (dur * sr).asInteger.min(16777216).min(memMax div: (nv.collect({ |j| busy[j] or: { bufs[j].notNil } }).occurrencesOf(true).max(1) * ch)).max(4096).min(n);
		start = if((rnd > 0) and: { n > num }, { (n - num).rand }, { (at * sr).asInteger.clip(0, n - num) });
		b = Buffer.new(s, num, ch);
		b.allocReadChannel(path, start, num, (0..(ch - 1)));
		s.sync;
		#pk, x = this.peaks(b);
		x.free;
		if(t != tok[i], { ^b.free });
		this.halt(i);
		this.put(i, b);
		lua.sendMsg("/grains/waveform", id, *(pk ++ [start / sr, num, num / sr, ch]));
	}

	liveStart { |i, len, keep, mid, id|
		var old = bufs[i], n = (s.sampleRate * len.clip(2, 30)).round.asInteger, g, had = (keep > 0) and: { bufs[i].notNil };
		this.halt(live);
		tok[i] = tok[i] + 1;
		live = i;
		g = liveGen = liveGen + 1;
		fork {
			var same = had and: { old.numFrames == n } and: { old.numChannels == 1 }, b = old, pk, x;
			if(same.not, {
				b = Buffer.alloc(s, n, 1);
				s.sync;
				if(had, { s.sendMsg("/b_gen", b.bufnum, "grfold", old.bufnum, ((mid * old.numFrames) - (mid * n)).round.asInteger); s.sync });
			});
			if(had, { #pk, x = this.peaks(b) });
			if((g == liveGen) and: { bufs[live] === old }, {
				bufs[live] = b;
				this.cmd(\live, live, b.bufnum, had.binaryValue, if(had, { x.bufnum }, -1));
				if(had and: { same.not }, { lua.sendMsg("/grains/waveform", id, *(pk ++ [0])) });
				if(same.not, { this.drop(old) });
			}, { if(same.not, { b.free }) });
			if(had, { x.free });
		};
	}

	liveSave { |i, name|
		var b = bufs[i];
		if(b.isNil or: { b.numChannels != 1 }, { ^lua.sendMsg("/grains/live_saved", i, 0) });
		fork {
			var c = Condition.new, h = 0, x = Buffer.alloc(s, b.numFrames, 1);
			hb.getn(nv, { |v| h = v[i].asInteger; c.unhang });
			c.hang;
			s.sync;
			s.sendMsg("/b_gen", x.bufnum, "grfold", b.bufnum, h);
			s.sync;
			Bus.new(\control, gb + gk.indexOf(\live_norm), 1, s).get({ |v| h = v; c.unhang });
			c.hang;
			if(h > 0, { x.normalize(h) });
			File.mkdir(dir);
			s.sync;
			x.write(dir ++ name ++ ".wav", "WAV", "float");
			s.sync;
			x.free;
			lua.sendMsg("/grains/live_saved", i, 1);
		};
	}

	move { |a, b|
		var p = want[a] ? cur[a];
		if(p.notNil and: { p[5] != tok[a] }, { p = nil });
		[a, b].do({ |i| tok[i] = tok[i] + 1 });
		bufs.swap(a, b);
		if(live == a, { live = b }, { if(live == b, { live = a }) });
		this.cmd(\move, a, b);
		this.halt(a);
		this.put(a, nil);
		if(p.notNil, { this.read(b, *p.keep(5)) });
	}

	bounce { |dur, name, xf, norm|
		fork {
			var b = Buffer.alloc(s, (s.sampleRate * dur).round.asInteger, 2), syn;
			File.mkdir(dir);
			s.sync;
			syn = Synth.tail(context.xg, \grainsbounce, [\buf, b, \bus, tap.index, \xf, xf]);
			(dur + xf + 0.3).wait;
			if(norm > 0, { b.normalize(norm); s.sync });
			b.write(dir ++ name ++ ".wav", "WAV", "float");
			s.sync;
			syn.free;
			b.free;
			lua.sendMsg("/grains/bounce", 1);
		};
	}

	recStart { |name, max, gain, norm, src, mon|
		var r;
		if(rec.notNil, { ^this });
		rec = r = (path: dir ++ name ++ ".wav", norm: norm);
		fork {
			var b = Buffer.alloc(s, (s.sampleRate * max.clip(1, 300)).round.asInteger, 2);
			File.mkdir(dir);
			s.sync;
			if(rec !== r, { b.free }, {
				r[\buf] = b;
				r[\t0] = Main.elapsedTime;
				r[\syn] = Synth.head(context.xg, \grainsrec, [\buf, b, \gain, gain, \src, src, \mon, mon, \out, context.out_b.index]);
			});
		};
	}

	recStop { |save|
		var r = rec, dur;
		rec = nil;
		if(r.isNil, { ^this });
		if(r[\syn].isNil, { ^lua.sendMsg("/grains/rec_done", 0) });
		dur = Main.elapsedTime - r[\t0];
		fork {
			var b = r[\buf], good = (save > 0) and: { dur > 0.1 };
			r[\syn].set(\run, 0, \gate, 0);
			0.06.wait;
			r[\syn].free;
			if(good, {
				if(r[\norm] > 0, { b.normalize(r[\norm]) });
				s.sync;
				b.write(r[\path], "WAV", "float", (dur * s.sampleRate).round.asInteger.clip(0, b.numFrames), 0);
				s.sync;
				0.15.wait;
			});
			lua.sendMsg("/grains/rec_done", good.binaryValue);
			b.free;
		};
	}

	alloc {
		var def, inb;
		s = context.server;
		lua = NetAddr("127.0.0.1", 10111);
		stale = srcHash != this.class.fileHash;
		if(\GrainsCore.asClass.isNil, { "grains: plugin class missing, restart norns".error; this.addCommand(\hello, "", { lua.sendMsg("/grains/hello", 1) }); ^this });
		#bufs, want, cur = { nil ! nv } ! 3;
		tok = 0 ! nv;
		busy = false ! nv;
		bus = Bus.control(s, (nv * vk.size) + (nv * nl * 2) + gk.size + nv);
		vb = bus.index;
		wb = vb + (nv * vk.size);
		gb = wb + (nv * nl * 2);
		hb = Bus.new(\control, gb + gk.size, nv, s);
		tap = Bus.audio(s, 2);
		memBuf = Buffer.alloc(s, mem, 1);
		s.sendMsg("/c_fill", vb, bus.numChannels, 0);
		(nv * nl).do({ |i| s.sendMsg("/c_set", wb + (i * 2) + 1, 1) });
		[\report_rate, 30, \master, 1, \m_width, 1, \gl_mix, 1, \live_gain, 1, \live_src, 1, \live_run, 1, \f_cut, 20000, \f_hpf, 20, \f_res, 0.56].pairsDo({ |k, x| s.sendMsg("/c_set", gb + gk.indexOf(k), x) });
		[\pm, 1, \panwidth, 0.9, \mrate, 1, \prate, 1, \cutoff, 20000, \hpf, 20, \res, 0.56, \vampLag, 1, \rateSlew, 1.5, \plag, 0.03, \weight1, 1, \lrate1, 1, \lamp1, 1, \pq1, 1].pairsDo({ |k, x| s.sendMsg("/c_fill", vb + (vk.indexOf(k) * nv), nv, x) });
		inb = [0, 1].collect({ |c| context.in_b.asArray.clipAt(c).index + if(context.in_b.isKindOf(Bus), c, 0) });
		def = SynthDef(\grainscore, { |out, tap, bus, mem| var x = GrainsCore.ar(In.ar(inb), bus, mem); Out.ar(out, x[0..1]); Out.ar(tap, x[2..3]) });
		ix = def.children.detectIndex({ |u| u.class.name == \GrainsCore });
		def.add;
		SynthDef(\grainsbounce, { |buf, bus, xf = 0.05|
			var n = BufFrames.ir(buf), x = (xf.clip(0.005, BufDur.ir(buf)) * SampleRate.ir).round;
			var i = Phasor.ar(0, 1, 0, n * 4), w = Select.ar(i >= n, [i, (i - n).min(x)]), f = ((i - n) / x).clip(0, 1) * 0.5pi;
			PauseSelf.kr(A2K.kr(i >= (n + x)));
			BufWr.ar((In.ar(bus, 2) * f.cos) + (BufRd.ar(2, buf, w, 0, 1) * f.sin), buf, w, 0);
		}).add;
		SynthDef(\grainsrec, { |buf, gain = 1, run = 1, src = 1, mon = 0, out = 0, gate = 1|
			var x = In.ar(inb) * gain, m = x.sum * 0.5;
			RecordBuf.ar(Select.ar(src, [x, [m, m], x[[0, 0]], x[[1, 1]]]), buf, run: run, loop: 0);
			SendPeakRMS.kr(x, 20, 3, "/grrec");
			Out.ar(out, x * mon * EnvGen.kr(Env.asr(0.02, 1, 0.03), gate));
		}).add;
		s.sync;
		core = Synth.tail(context.xg, \grainscore, [\out, context.out_b.index, \tap, tap.index, \bus, vb, \mem, memBuf.bufnum]);

		vk.do({ |k, i| this.addCommand(k, "ffffff", { |m| s.sendMsg("/c_setn", vb + (i * nv), nv, m[1], m[2], m[3], m[4], m[5], m[6]) }) });
		gk.do({ |k, i| this.addCommand(k, "f", { |m| s.sendMsg("/c_set", gb + i, m[1]) }) });
		[4, 5, 6, 10, 14].do({ |n| this.addCommand("win" ++ n, "i" ++ String.fill(n * 2, $f), { |m| s.sendMsg("/c_setn", wb + (m[1] * nl * 2), n * 2, *m[2..]) }) });
		this.addCommand(\reso_freqs, "fffff", { |m| s.sendMsg("/c_setn", gb + gk.indexOf(\reso_f1), 5, *m[1..]) });
		this.addCommand(\gl_ratios, "ffff", { |m| s.sendMsg("/c_setn", gb + gk.indexOf(\gl_r1), 4, *m[1..]) });
		this.addCommand(\active, "ii", { |m| this.cmd(\on, m[1], m[2]) });
		this.addCommand(\layers, "ii", { |m| this.cmd(\n, m[1], m[2]) });
		this.addCommand(\reseed, "i", { |m| this.cmd(\seed, m[1]) });
		this.addCommand(\geom, "i", { |m| this.cmd(\geom, 0, m[1]) });
		this.addCommand(\read, "isfffi", { |m| if(this.ok(m[1]), { this.read(m[1], m[2].asString, *m[3..]) }) });
		this.addCommand(\clear, "i", { |m| if(this.ok(m[1]), { tok[m[1]] = tok[m[1]] + 1; this.halt(m[1]); this.put(m[1], nil) }) });
		this.addCommand(\move, "ii", { |m| if(this.ok(m[1]) and: { this.ok(m[2]) } and: { m[1] != m[2] }, { this.move(m[1], m[2]) }) });
		this.addCommand(\live_start, "ififi", { |m| if(this.ok(m[1]), { this.liveStart(*m[1..]) }) });
		this.addCommand(\live_stop, "", { this.halt(live) });
		this.addCommand(\live_save, "is", { |m| if(this.ok(m[1]), { this.liveSave(m[1], m[2].asString) }) });
		this.addCommand(\bounce, "fsff", { |m| this.bounce(m[1], m[2].asString, m[3], m[4]) });
		this.addCommand(\rec_start, "sfffff", { |m| this.recStart(m[1].asString, *m[2..]) });
		this.addCommand(\rec_stop, "i", { |m| this.recStop(m[1]) });
		this.addCommand(\hello, "", { lua.sendMsg("/grains/hello", stale.binaryValue) });
		rx = [
			OSCFunc({ |m| lua.sendMsg("/grains/state", m[2], *m[3..]) }, '/grst', s.addr),
			OSCFunc({ |m| lua.sendMsg("/grains/live", m[3].asInteger, m[4].asInteger, m[5]) }, '/grlv', s.addr),
			OSCFunc({ |m| lua.sendMsg("/grains/rec_level", m[3], m[5]) }, '/grrec', s.addr)];
	}

	free {
		[core, rec !? { rec[\syn] }, rec !? { rec[\buf] }, rx, bufs, bus, tap, memBuf].flat.do({ |x| if(x.notNil, { x.free }) });
	}
}

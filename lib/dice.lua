local D = {}

local random, abs, exp = math.random, math.abs, math.exp
local function rnd(lo, hi) return lo + random() * (hi - lo) end
local function rndexp(lo, hi) return lo * (hi / lo) ^ random() end
local function pick(t) return t[random(#t)] end
local function chance(pct) return pct > 0 and random() * 100 < pct end
D.rnd, D.rndexp, D.pick, D.chance = rnd, rndexp, pick, chance

local last = {}
function D.fresh(t)
  local n, l = #t, last[t]
  local k = random(l and n > 1 and n - 1 or n)
  if l and n > 1 and k >= l then k = k + 1 end
  last[t] = k
  return t[k]
end

D.TUNING = {
  {set = {0, 0, -12, 12, -24}, favor = 0.35, spread = 0.12},
  {set = {0, -12, 12, -24, 24}, favor = 1.00, spread = 0.55},
  {set = {0, 7, -5, 12, -12}, favor = 1.00, spread = 0.60},
  {set = {0, 3, 7, -12, 10}, favor = 0.95, spread = 0.65},
  {set = {0, 4, 7, 12, -12}, favor = 0.95, spread = 0.65},
  {set = {0, 5, 7, -7, 12}, favor = 1.05, spread = 0.70},
  {set = {0, 3, 5, 7, 10}, favor = 1.20, spread = 0.85},
  {set = {0, 12, 19, 24, 7}, favor = 1.45, spread = 0.45},
  {set = {0, -12, -24, -7, -19}, favor = 1.15, spread = 0.45},
  {set = {0, 1, -1, 2, -2}, favor = 1.30, spread = 0.90},
  {set = {0, -24, 24, -12, 12}, favor = 0.60, spread = 0.35},
  {set = {0, 2, 6, 7, 11}, favor = 1.00, spread = 0.75}
}

D.MOTION = {
  {mr = {0.05, 0.8}, slew = {1.5, 9}, rev = {0, 0.1}, floor = {45, 95}},
  {mr = {1, 2}, slew = {1.0, 4.0}, rev = {0.05, 0.2}, floor = {20, 70}},
  {mr = {2.5, 4}, slew = {0.15, 1.2}, rev = {0.1, 0.3}, floor = {5, 45}},
  {mr = {4, 8}, slew = {0.05, 0.25}, rev = {0.15, 0.4}, floor = {0, 30}}
}

D.SPACE = {
  {pan = {85, 100}, cut = {4000, 20000},
   dly = {time = {0.1, 0.5}, fb = {10, 50}, lpf = {5000, 16000}, hpf = {50, 300}, stereo = {0, 25}, duck = {10, 25}, wrate = {0.5, 4}, wdepth = {5, 25}},
   shm = {oct = {4, 5}, fb = {0, 30}, pitchv = {0, 2}, fbdelay = {0.02, 0.1}, lpf = {8000, 18000}, hpf = {1200, 3500}}},
  {pan = {85, 100}, cut = {2500, 14000},
   dly = {time = {0.1, 0.7}, fb = {20, 60}, lpf = {4000, 16000}, hpf = {50, 250}, stereo = {10, 45}, duck = {10, 30}, wrate = {0.5, 3}, wdepth = {10, 35}},
   shm = {oct = {4, 5}, fb = {10, 45}, pitchv = {0, 2}, fbdelay = {0.08, 0.25}, lpf = {6000, 15000}, hpf = {800, 2500}}},
  {pan = {85, 100}, cut = {1200, 13000},
   dly = {time = {0.2, 1.5}, fb = {35, 75}, lpf = {3500, 9000}, hpf = {30, 150}, stereo = {30, 80}, duck = {5, 20}, wrate = {0.2, 1.5}, wdepth = {20, 50}},
   shm = {oct = {4, 5}, fb = {30, 50}, pitchv = {0, 2}, fbdelay = {0.15, 0.45}, lpf = {5000, 13000}, hpf = {600, 2000}}},
  {pan = {65, 100}, cut = {350, 6000},
   dly = {time = {0.5, 2.5}, fb = {42, 75}, lpf = {700, 3000}, hpf = {20, 120}, stereo = {10, 50}, duck = {10, 35}, wrate = {0.1, 2}, wdepth = {25, 60}},
   shm = {oct = {4, 5}, fb = {25, 48}, pitchv = {0, 2}, fbdelay = {0.2, 0.5}, lpf = {1500, 6000}, hpf = {200, 900}}},
  {pan = {75, 100}, cut = {2500, 12000},
   dly = {time = {0.25, 1.2}, fb = {45, 75}, lpf = {3000, 9000}, hpf = {100, 300}, stereo = {15, 100}, duck = {15, 25}, wrate = {0.3, 2}, wdepth = {5, 30}},
   shm = {oct = {4, 5}, fb = {15, 55}, pitchv = {0, 2}, fbdelay = {0.05, 0.3}, lpf = {4000, 14000}, hpf = {700, 2200}}}
}

D.SHAPE = {
  {start = {0, 0.1}, width = {0.85, 1.0}},
  {start = {0.1, 0.55}, width = {0.22, 0.5}},
  {start = {0.05, 0.8}, width = {0.03, 0.12}},
  {start = {0.0, 0.12}, width = {0.08, 0.3}},
  {start = {0.55, 0.85}, width = {0.1, 0.4}}
}

D.FX_MAX = 4
D.FX = {
  {"reverb_mix", "reverb", 45, -24, -6, -40}, {"d_mix", "delay", 40, 10, 45, 0}, {"halo_mix", "halo", 15, 30, 60, 0}, {"sh_mix", "shimmer", 20, 10, 40, 0}, {"prism_mix", "prism", 15, 25, 65, 0},
  {"tape_mix", "tape", 15, 2, nil, 1}, {"reel_mix", "tape", 15, 5, 25, 0}, {"wobble_mix", "tape", 15, 10, 50, 0},
  {"dimension_mix", "chorus", 15, 20, 70, 0}, {"stchorus_mix", "chorus", 12, 20, 70, 0}, {"vibe_mix", "chorus", 12, 20, 70, 0},
  {"spiral_mix", "spiral", 12, 15, 50, 0}, {"ott_mix", "ott", 12, 10, 50, 0}, {"max_high", "max", 10, 15, 50, 0}, {"max_low", "max", 8, 10, 45, 0}, {"reso_mix", "reso", 10, 10, 45, 0},
  {"sub_mix", "sub", 10, 10, 40, 0}, {"super_mix", "sub", 6, 10, 35, 0}, {"shaper_mix", "tape", 8, 3, 9, 0}, {"genloss_mix", "tape", 8, 10, 50, 0},
  {"bass_mix", "bass", 10, 10, 25, 0}, {"gl_ratio", "glitch", 8, 10, 45, 0}, {"bc_mix", "bitcrush", 6, 5, 35, 0}, {"wf_mix", "wavefold", 6, 5, 35, 0},
  {"ringmod_mix", "ringmod", 5, 5, 30, 0},
  {"ws_mix", "ws", 9, 20, 60, 0}, {"spec_mix", "spec", 9, 25, 70, 0}, {"remap_mix", "remap", 7, 25, 70, 0},
  {"dr_mix", "drive", 9, 10, 30, 0}, {"fz_mix", "fuzz", 6, 8, 30, 0}
}

D.FX_SET = {
  reverb = {{"rev_decay", 2, 6, exp = true}, {"rev_damp", 20, 45}, {"rev_pre", 0, 60}, {"rev_mdepth", 10, 60},
    {"rev_mrate", 0.2, 1.5, exp = true}, {"rev_series", 0, 60}, {"rev_shim", 0, 70}, {"rev_pos", 20, 100}, {"rev_size", 40, 100}},
  delay = {{"d_ratio", pick = {4, 5, 6, 6, 6, 7, 8}}},
  halo = {{"halo_time", 0.3, 0.7, exp = true}, {"halo_fb", 25, 60}, {"halo_depth", 20, 70}, {"halo_rate", 0.15, 1.2, exp = true},
    {"halo_sat", 30, 85}, {"halo_tone", 2500, 6500, exp = true}, {"halo_lowcut", 20, 120}},
  shimmer = {{"sh_mod", chance = 30, on = 2, off = 1}},
  prism = {{"prism_tone", 20, 90}, {"prism_color", 0, 100}, {"prism_crisp", 10, 80}, {"prism_motion", 10, 80}, {"prism_ring", 0.2, 2.5, exp = true}},
  ws = {{"ws_size", 5, 90}, {"ws_repeat", 2, 12, int = true}, {"ws_shuffle", 0, 80}, {"ws_flip", 0, 70}, {"ws_pitch", 0, 70}, {"ws_skip", 0, 25}, {"ws_melt", 0, 90}, {"ws_grit", 0, 70}},
  spec = {{"spec_blur", 10, 85}, {"spec_thin", 0, 85}, {"spec_scatter", 0, 90}},
  remap = {{"remap_stretch", pick = {-100, -100, -100, -100, 75, 115, 130, 150}}, {"remap_center", 50, 72, int = true}},
  drive = {{"dr_drive", 15, 90}, {"dr_tone", 30, 90}, {"dr_style", 0, 100}},
  fuzz = {{"fz_gain", 20, 90}, {"fz_bias", 0, 85}, {"fz_sub", 0, 60}, {"fz_up", 0, 60}, {"fz_tone", 15, 85}},
  tape = {{"wobble_amp", 5, 50}, {"wobble_rpm", 30, 60}, {"flutter_amp", 10, 60}, {"flutter_freq", 3, 12, exp = true},
    {"flutter_var", 0.5, 4, exp = true}},
  chorus = {{"vibe_drift", 20, 80}},
  bitcrush = {{"bc_mod", chance = 25, on = 2, off = 1}, {"bc_rate", 2000, 24000, exp = true}, {"bc_bits", 6, 16}},
  wavefold = {{"wf_drive", 30, 90}, {"wf_sym", 0, 50}},
  reso = {{"reso_type", 1, 2, int = true}, {"reso_decay", 0.3, 3, exp = true}, {"reso_root", pick = {28, 35, 40, 47, 52}}, {"reso_voicing", 1, 9, int = true}},
  ringmod = {{"ringmod_rate", 5, 1500, exp = true}, {"ringmod_sweep", 0, 60}},
  spiral = {{"spiral_div", 3, 7, int = true}, {"spiral_feedback", 20, 70}, {"spiral_rise", -100, 100},
    {"spiral_glide", 0, 40}, {"spiral_span", 20, 80}, {"spiral_tone", 30, 80}, {"spiral_spin", 20, 80}},
  sub = {{"sub_detune", 30, 90}},
  bass = {{"bass_range", 28, 45, int = true}, {"bass_punch", 0, 90}, {"bass_growl", 10, 85}, {"bass_length", 10, 60}, {"bass_glide", 0, 70}},
  glitch = {{"gl_min", 20, 100}, {"gl_max", 120, 400}, {"gl_stutters", 2, 8, int = true}, {"gl_rev", 0, 50},
    {"gl_pitch", 0, 40}, {"gl_gate", 50, 100}, {"gl_decay", 0, 40}}
}

D.FX_SET.eq = function(set, force)
  local on = force or chance(25)
  local tilt = on and chance(50)
  local band = on and not tilt
  set("tilt", tilt and rnd(-0.4, 0.4) or 0)
  set("eq_low", band and rnd(-6, 6) or 0)
  set("eq_mid", band and rnd(-3, 3) or 0)
  set("eq_high", band and rnd(-6, 6) or 0)
end

D.FX_SET.tone = function(set, force)
  if not force and chance(50) then
    set("cutoff", 20000) set("vhpf", 20)
  else
    local cut = pick(D.SPACE).cut
    set("cutoff", rndexp(cut[1], cut[2])) set("vhpf", rnd(20, 400)) set("res", rnd(5, 45))
  end
end

D.FX_SET.dimension = function(set, force)
  local on = force or chance(25)
  set("m_width", on and rnd(60, 150) or 100)
  set("haas", on and chance(30) and 2 or 1)
  set("rspeed", on and chance(15) and rndexp(0.02, 0.3) or 0)
end

function D.pick_contrast(t, cur)
  local ci
  for k = 1, #t do if t[k] == cur then ci = k end end
  if not ci then return pick(t) end
  local far, any = {}, {}
  for k = 1, #t do
    if k ~= ci then
      any[#any + 1] = t[k]
      if abs(k - ci) >= 2 then far[#far + 1] = t[k] end
    end
  end
  return #far > 0 and pick(far) or #any > 0 and pick(any) or cur
end

local ROOTS = {-24, -12, -12, -7, -5, 0, 0, 0, 0, 0, 5, 7, 12, 12, 24}
function D.roll_root() return pick(ROOTS) end

function D.tuning_rows(c)
  local decay, tilt, rows = rnd(0.5, 2.4) / math.max(c.favor, 0.05), rnd(0.12, 0.55), {}
  for i = 1, 5 do
    local iv = c.set[i]
    local mag = abs(iv)
    rows[i] = {interval = iv, weight = 16 * exp(-mag / 12 * decay) + rnd(0, 2), db = -mag * tilt + rnd(-3, 3)}
  end
  if rows[1].weight < 6 then rows[1].weight = rnd(6, 14) end
  return rows
end

function D.reso(type) return type == 1 and rnd(3, 9) or rnd(10, 45) end

function D.fx_roll(set, locked)
  local fx, n, order = D.FX, 0, {}
  for k = 1, #fx do order[k] = k end
  for k = #fx, 2, -1 do
    local j = random(k)
    order[k], order[j] = order[j], order[k]
  end
  for _, k in ipairs(order) do
    local f = fx[k]
    if not locked(f[2]) then
      if n < D.FX_MAX and chance(f[3]) then
        n = n + 1
        set(f[1], f[5] and rnd(f[4], f[5]) or f[4])
      else
        set(f[1], f[6])
      end
    end
  end
end

local function value(s)
  if s.pick then return pick(s.pick) end
  if s.on then return chance(s.chance) and s.on or s.off end
  if s.int then return random(s[2], s[3]) end
  if s.exp then return rndexp(s[2], s[3]) end
  return rnd(s[2], s[3])
end

local ORDER = {"reverb", "delay", "halo", "shimmer", "prism", "tape", "chorus", "bitcrush", "wavefold", "reso", "ringmod", "spiral", "sub", "bass", "glitch", "ws", "spec", "remap", "drive", "fuzz", "eq", "tone", "dimension"}
function D.fx_settings(set, locked)
  for _, g in ipairs(ORDER) do
    local specs = D.FX_SET[g]
    if not locked(g) then
      if type(specs) == "function" then specs(function(id, v) set(id, v, g) end) else for _, s in ipairs(specs) do set(s[1], value(s)) end end
    end
  end
end

local NO_MIX = {chorus = 3, sub = 2, ott = 1, max = 2, tape = 3}
local DECK = {{"tp_tilt", 30, 85}, {"tp_shape", 30, 85}, {"tp_flut", 20, 90}, {"tp_speed", 15, 80}, {"tp_bias", 35, 75}, {"tp_bump", 30, 95}, {"tp_freq", 40, 120, exp = true}}
function D.one(g, set)
  local specs = D.FX_SET[g]
  if type(specs) == "function" then specs(set, true) else for _, s in ipairs(specs or {}) do set(s[1], value(s)) end end
  if g == "tape" then for _, s in ipairs(DECK) do set(s[1], value(s)) end end
  if not NO_MIX[g] then return end
  local t = {}
  for _, f in ipairs(D.FX) do if f[2] == g then t[#t + 1] = f end end
  for k = #t, 2, -1 do local j = random(k) t[k], t[j] = t[j], t[k] end
  local on = random(NO_MIX[g])
  for k, f in ipairs(t) do set(f[1], k > on and f[6] or f[5] and rnd(f[4], f[5]) or f[4]) end
end

local SHP, PSHP = {1, 1, 2, 2, 3, 4, 5, 6, 6, 7, 7, 8}, {1, 2, 6, 6, 7, 7}
D.LFO = {
  {"vlfo", 15, {{"vlfo_shape", pick = SHP}, {"vlfo_depth", 6, 20}},
    {"vlfo_div", pick = {12, 14, 16, 18}}, {"vlfo_freq", 0.05, 1, exp = true}},
  {"rlfo", 15, {{"rlfo_mode", 1, 3, int = true}, {"rlfo_shape", pick = SHP}, {"rlfo_depth", 15, 70}, {"rlfo_spread", 0, 100}},
    {"rlfo_div", pick = {16, 18, 20, 22}}, {"rlfo_freq", 0.02, 0.25, exp = true}},
  {"plfo", 10, {{"plfo_mode", pick = {1, 1, 1, 2}}, {"plfo_shape", pick = PSHP}, {"plfo_depth", 0.05, 0.35, exp = true},
    {"plfo_steps", 1, 2, int = true}, {"plfo_spread", 0, 100}},
    {"plfo_div", pick = {9, 12, 14, 16}}, {"plfo_freq", 0.1, 1, exp = true}}
}

function D.lfo_roll(set, skip, force)
  local must = force and random(skip and 2 or 3)
  for k, l in ipairs(D.LFO) do
    local id = l[1]
    if id ~= skip then
      local on = k == must or chance(force and l[2] * 2 or l[2])
      if on then
        for _, s in ipairs(l[3]) do set(s[1], value(s)) end
        local s = params:get(id .. "_sync") == 2 and l[4] or l[5]
        set(s[1], value(s))
      end
      set(id, on and 2 or 1)
    end
  end
end

D.OFF = {tilt = 0, eq_low = 0, eq_mid = 0, eq_high = 0, rspeed = 0, m_width = 100, cutoff = 20000, vhpf = 20, haas = 1}
local GRP = {}
D.FXOFF, D.GATE, D.LEVEL = {}, {}, {}
for _, f in ipairs(D.FX) do
  local g = D.GATE[f[2]] or {}
  D.FXOFF[f[1]], D.OFF[f[1]], g[#g + 1], D.GATE[f[2]] = f[6], f[6], f[1], g
end
for g, specs in pairs(D.FX_SET) do if type(specs) == "table" then for _, s in ipairs(specs) do GRP[s[1]] = g end end end
for _, l in ipairs(D.LFO) do
  local id = l[1]
  D.OFF[id], D.GATE[id], D.LEVEL[id .. "_depth"], GRP[l[4][1]], GRP[l[5][1]] = 1, {id}, id, id, id
  for _, s in ipairs(l[3]) do if s[1] ~= id .. "_depth" then GRP[s[1]] = id end end
end

function D.group(id)
  return GRP[id] or not D.OFF[id] and (id:find("^d_") and "delay" or id:find("^sh_") and "shimmer") or nil
end

return D

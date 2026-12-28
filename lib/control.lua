local T = grains
local Keys, Undo, Shuffle, Scale, Morph, Voices, Source, Rec, Roll, Grid, Params = T.keys, T.undo, T.shuffle, T.scale, T.morph, T.voices, T.source, T.rec, T.roll, T.grid, T.params
local V, PID, NV, clamp, say = T.V, T.PID, T.NV, T.clamp, T.say
local fmt = string.format
local M = {}

local function get(id) return params:get(id) end
local function toggle(id) params:set(id, 1 - get(id)) end
local function dirty() T.dirty = true end

do
  local vol, tune = {}, {}
  for i = 1, NV do vol[i], tune[i] = PID[i].vol, PID[i].tune end
  Shuffle.init{
    vol_ids = vol, tune_ids = tune, scale = Scale, dirty = dirty,
    snap = function(x) return Scale.snap(x, get("scale")) end,
    move = function(x, d) return Scale.move(x, d, get("scale")) end,
    key = function() return get("scale") end,
    count = function() return T.n end
  }
end

local function select(d) T.sel, T.dirty = T.n < 1 and 0 or T.sel < 1 and 1 or (T.sel - 1 + d) % T.n + 1, true end
local function mine(id) if T.sel >= 1 then toggle(id .. T.sel) end end
local function dice() Undo.mark() Roll.dice() end
local function soft() Undo.mark() Roll.soft() end

local COMBOS = {
  ["1"] = {long = function() T.morphing, T.dirty = not T.morphing, true end},
  ["2"] = {short = function() select(-1) end, long = function() Rec.start() end},
  ["3"] = {short = function() select(1) end, long = function() Rec.start(true) end},
  ["12"] = {short = Source.reload, long = function() mine("freeze") end},
  ["13"] = {short = dice, long = function() toggle("freeze_all") end},
  ["23"] = {short = function() mine("lock_v") end, long = Params.undo},
  ["123"] = {short = soft, long = Params.redo}
}

local function original()
  if T.amt > 0 then return false end
  say("original pitch")
  return true
end

local TONE = {{"tilt", "tilt"}, {"vhpf", "hpf"}, {"cutoff", "filt"}}

local ENC = {
  ["23"] = function(n, d)
    local fx = Grid.FX[n]
    params:delta(fx[1], d)
    say(fx[2] .. ": " .. Params.text(fx[1]))
  end,
  ["123"] = function(n, d)
    if original() then return end
    Undo.mark("pitch_rel")
    if n == 1 then
      local step = Keys.coarse("scale", d)
      if step ~= 0 then params:set("scale", clamp(get("scale") + step, 1, Scale.CHROMATIC)) end
      say("scale: " .. Scale.NAMES[get("scale")])
    else
      local id = n == 2 and "spread" or "lspread"
      params:delta(id, d)
      say(fmt("%s spread: %d%%", n == 2 and "voice" or "layer", math.floor(get(id) + 0.5)))
    end
  end,
  ["12"] = function(n, d)
    params:delta(TONE[n][1], d)
    say(nil, TONE[n][2])
  end,
  ["13"] = function(n, d)
    if n == 1 then
      if original() then return end
      params:set("tuning", get("tuning") + d)
      return say(fmt("tuning: %+d st", math.floor(get("tuning"))))
    end
    local id, label = n == 2 and "motionrate" or "pitchrate", n == 2 and "energy" or "pitch"
    params:delta(id, d)
    local v = get(id)
    say(v <= T.RATE_OFF and label .. ": OFF" or fmt("%s: %.2fx", label, v))
  end,
  ["1"] = function(n, d)
    local step = Keys.coarse(n == 1 and "density" or n == 2 and "layers" or "voices", d)
    if step == 0 then return end
    if n == 1 then params:delta("density", step)
    elseif n == 3 then Source.nudge(step)
    elseif T.sel >= 1 then Voices.nudge_layers(T.sel, step) end
  end,
  [""] = function(n, d)
    if n > 1 then
      if T.sel < 1 then return end
      Voices.grab(T.sel)
      params:delta(PID[T.sel][n == 2 and "bstart" or "bwidth"], d)
    elseif T.morphing then
      params:delta("morph", d * 3)
    else
      local lo, hi = T.DB_FLOOR, T.LEVEL_MAX
      params:set("level", clamp(get("level") + d, lo, hi))
      T.volume(clamp((get("level") - lo) / (hi - lo), 0, 1))
    end
  end
}

local function shuffle(sh, name)
  return function(n, d)
    if n > 1 and T.sel < 1 or name == "pitch" and original() then return end
    Undo.mark((n == 1 and "shuffle_" or "nudge_") .. name)
    if n == 1 then sh:kick(d) else sh:nudge(T.sel, d, n == 3) end
  end
end
ENC["2"], ENC["3"] = shuffle(Shuffle.vol, "vol"), shuffle(Shuffle.pitch, "pitch")

function M.enc(n, d)
  if Rec.state then return end
  T.dirty = true
  local held = Keys.held()
  if held ~= "" then Keys.mark() end
  ENC[held](n, d)
end

function M.key(n, z)
  if z == 0 then Keys.release(n) elseif Rec.state then Rec.key(n) else Keys.press(n) end
end

local OUT = {"^lockfx_", "^morph", "^prog", "^[vrp]lfo", "^do_", "^lock_", "^freeze", "^rec_", "^bounce_", "^roll_"}
local FIXED = {source = true, src_norm = true, rev_freeze = true, spec_freeze = true, chunk = true, lseed = true, level = true, rev_kind = true, d_series = true, binaural = true, filter_pos = true, tilt_pos = true, tape_pos = true, reso_type = true, panmode = true}
local function fixed(id)
  if FIXED[id] then return true end
  for _, p in ipairs(OUT) do if id:find(p) then return true end end
  return false
end

local function lfo(id) return params:lookup_param(id), params:lookup_param(id .. "_depth") end

function M.init(first, last)
  Keys.init{combos = COMBOS, longpress = 1, coarse = {density = 5, layers = 5, voices = 5, scale = 4}}
  Morph.init(first, last, fixed, function(id) return not id:find("^%d") end)
  local last_d, P = 0, {}
  for _, id in ipairs({"rlfo", "vlfo"}) do P[id] = {lfo(id)} end
  Grid.init{
    V = V,
    count = function() return T.n end,
    densfrac = function() return T.dens.max > 0 and T.dens:get() / T.dens.max or 0 end,
    density = function(d, tap)
      local now = util.time()
      if d == 0 or not tap and now - last_d < 0.08 then return end
      last_d = now
      Undo.mark("density")
      params:delta("density", d)
      say("density: " .. params:string("density"))
    end,
    pop = function(label, id) say(label .. ": " .. Params.text(id)) end,
    grab = Voices.grab,
    bounds = function(i, a, w)
      local p = PID[i]
      Undo.mark("grid" .. i)
      V[i].rt = util.time()
      w = w and w * 100 or p.widthp:get()
      params:set(p.bstart, math.min(a * 100, 100 - w))
      params:set(p.bwidth, w)
      T.sel, T.dirty = i, true
    end,
    vol = function(d, tap, v)
      local i = v or T.sel
      if i < 1 then return end
      local id = PID[i].vol
      Undo.mark("nudge_vol")
      if d == 0 then params:set(id, T.VOL_DEF) else Shuffle.vol:nudge(i, d * (tap and 2 or 1)) end
      say("vol " .. i .. ": " .. params:string(id))
    end,
    hold = function(i, lk)
      local id = (lk and "lock_v" or "freeze") .. i
      toggle(id)
      say((lk and "lock " or "freeze ") .. i .. (get(id) == 1 and ": ON" or ": OFF"))
    end,
    lfofrac = function(p) return P[p][1]:get() == 2 and P[p][2]:get_raw() or 0 end,
    lfo = function(d, tap, p)
      local on, dp = P[p][1]:get() == 2, P[p][2]
      local mx = dp.controlspec.maxval
      local v = d == 0 and 0 or clamp((on and dp:get() or 0) + d * mx * (tap and 0.05 or 0.01), 0, mx)
      if v > 0 then params:set(p .. "_depth", v) end
      if on ~= (v > 0) then params:set(p, v > 0 and 2 or 1) end
      say((p == "rlfo" and "region LFO: " or "vol LFO: ") .. (v <= 0 and "OFF" or fmt(p == "rlfo" and "%.0f%%" or "%.1f dB", dp:get())))
    end,
    freeze = function()
      local on = get("rev_freeze") == 1
      if not on and get("rev_kind") == 1 then return say("freeze: not on system") end
      if not on and get("reverb_mix") <= -40 then return say("freeze: reverb is off") end
      toggle("rev_freeze")
      say("reverb freeze: " .. (on and "OFF" or "ON"))
    end,
    trig = function(top)
      if top then soft() else dice() end
      say(top and "reseed" or "randomize")
    end
  }
end

return M

local T = grains
local MusicUtil = require "musicutil"
local Sync, Scale, Shuffle, Morph, Undo, Prog, Voices, Source, Rec, Live, Roll, Menu, Icons = T.sync, T.scale, T.shuffle, T.morph, T.undo, T.prog, T.voices, T.source, T.rec, T.live, T.roll, T.fxmenu, T.icons
local V, PID, G, NV, FLOOR, AUDIO, amp, clamp = T.V, T.PID, T.G, T.NV, T.DB_FLOOR, T.AUDIO, T.amp, T.clamp
local floor, eng = math.floor, T.eng
local fmt = string.format
local OFFON, TB, NORM = {"OFF", "ON"}, {"free", "clock"}, {"OFF", "-6 dB"}
local M = {}

local function get(id) return params:get(id) end
local function act(id, a)
  if a == true then params:set_action(id, function(v) eng(id, v) end)
  elseif type(a) == "number" then params:set_action(id, function(v) eng(id, v * a) end)
  elseif a then params:set_action(id, a) end
end
local function ctl(id, name, lo, hi, warp, step, def, unit, a, q) params:add_control(id, name, controlspec.new(lo, hi, warp, step, def, unit, q)) act(id, a) end
local function pct(id, name, def, a) ctl(id, name, 0, 100, "lin", 1, def, "%", a or 0.01) end
local function opt(id, name, list, def, a) params:add_option(id, name, list, def or 1) act(id, a) end
local function switch(id, name, list, def) opt(id, name, list or OFFON, def, function(x) eng(id, x - 1) end) end
local function num(id, name, lo, hi, def, f, a) params:add_number(id, name, lo, hi, def, f) act(id, a) end
local function tap(id, name, lo, hi, def, k, unit, a) params:add_taper(id, name, lo, hi, def, k, unit) act(id, a) end
local function trig(id, name, f) params:add_binary(id, name, "trigger", 0) act(id, function(v) if v == 1 then f() end end) end
local function flag(id, name, a) params:add_binary(id, name, "toggle", 0) act(id, a) end
local function str(id, f) local p = params:lookup_param(id) p.string = function() return f(p:get()) end end
local function tail(g, d)
  params:add_separator("grains_sep_" .. g, " ")
  trig("do_rnd_" .. g, d == 2 and "RaNd0m1ze! (locked)" or "RaNd0m1ze!", function()
    if get("lockfx_" .. g) == 2 then return end
    Undo.mark()
    Roll.one(g)
  end)
  local go = params:lookup_param("do_rnd_" .. g)
  opt("lockfx_" .. g, "Lock Parameters", OFFON, d, function(v) go.name = v == 2 and "RaNd0m1ze! (locked)" or "RaNd0m1ze!" end)
end
local function group(id, name, n) params:add_group("grains_" .. id, name, n) end
local function whole(v) return fmt("%d%%", floor(v + 0.5)) end
local function retune() T.retune = true end

function M.db(v) return v <= -40 and "OFF" or fmt("%d dB", floor(v + 0.5)) end
function M.text(id)
  local v = get(id)
  return id == "reverb_mix" and M.db(v) or v <= 0 and "OFF" or whole(v)
end

local last_kind
local function reverb()
  local db, kind = get("reverb_mix"), get("rev_kind")
  local sys, on = kind == 1, db > -40
  if (sys or not on or last_kind ~= kind) and get("rev_freeze") == 1 then params:set("rev_freeze", 0) end
  last_kind = kind
  eng("rev_sel", math.max(kind - 2, 0))
  eng("rev_mix", on and not sys and amp(db) or 0)
  if T.sysrev == nil then return end
  params:set("reverb", sys and on and 2 or 1)
  if sys and on then params:set("rev_eng_input", db) end
end

local function vlfo()
  Sync.vset(get("vlfo_shape"), get("vlfo_freq"), get("vlfo_depth"))
  Sync.vlagdirty = false
  Voices.lag()
  if not Sync.von then T.retune = true end
end

local function plfo()
  Sync.pset()
  local on, sm = Sync.pon, Sync.psm
  for i = 1, NV do
    local v = V[i]
    if not on or not sm then T.put(i, "pm", 1) end
    if not on or sm then v.pd = 0 Voices.steps(i) end
    if not on and v.pst ~= 0 then v.pst, v.pitchf, T.dirty = 0, clamp(v.pb / Shuffle.PITCH_HI, -1, 1), true end
  end
end
local function plfo_vis() plfo() Sync.vis() end
local function rlfo_vis() Sync.rset() Sync.vis() end

local function short(v, dir, n)
  if type(v) ~= "string" or v == "" or v == "-" then return "-" end
  local s
  if dir then
    s = (v:sub(-1) == "/" and v or v:match("^(.*/)") or AUDIO):match("([^/]+)/$") or "/"
  else
    if v:sub(-1) == "/" then return "-" end
    s = v:match("[^/]+$") or v
    local stem, ext = s:match("^(.+)%.(%w+)$")
    if stem and #ext <= 4 then s = stem end
  end
  return #s > n and s:sub(1, n - 2) .. ".." or s
end

local function rjust(name, val)
  local px = math.max(4, 126 - screen.text_extents(name) - screen.text_extents(val))
  return name .. string.rep(" ", px // 4) .. string.rep("\u{200A}", px % 4) .. val
end

function M.setup()
  local HIDE = {"grains_tune", "level", "lseed", "morph_seed", "grains_hold", "source", "panmode"}
  local first = #params.params + 1
  params:add_separator("  ")
  for i = 1, NV do
    params:add_file(PID[i].file, "S" .. i, AUDIO)
    act(PID[i].file, function(path) if path and path ~= "" and path ~= "-" then Source.pending[i] = path end end)
    str(PID[i].file, function(p)
      local f = V[i].file
      return f == T.LIVE and "live input" or f == T.KEPT and "live (unsaved)" or short(p, false, 24)
    end)
  end

  Menu.open()
  params:add_separator("fx_active", " ")
  trig("do_fx_clear", "Clear All", function() Undo.mark() Morph.gesture(Icons.clear) Menu.refresh() end)
  params:add_separator(" ")

  group("main", "VOICES", 25)
  ctl("level", "Level", FLOOR, T.LEVEL_MAX, "lin", 0.5, -20, "dB", function(v) eng("master", v <= FLOOR + 0.5 and 0 or amp(v - T.LEVEL_REF)) end)
  num("density", "Density", 0, NV * T.NL, 0, nil, function(v)
    if not T.busy then T.frac = T.dens.max > 0 and clamp(v / T.dens.max, 0, 1) or 0 end
    T.redeal = true
  end)
  T.dens = params:lookup_param("density")
  ctl("pitch_amt", "Pitch Amount", 0, 100, "lin", 1, 100, "%", function(v)
    T.amt, T.retune = v * 0.01, true
    Voices.push(Voices.VP[1])
  end)
  str("pitch_amt", function(v) return v <= 0 and "OFF" or v >= 100 and "FULL" or whole(v) end)
  ctl("tuning", "Tuning", -48, 48, "lin", 1, 0, "st")
  opt("scale", "Scale", Scale.NAMES, Scale.DEFAULT)
  ctl("spread", "Voice Spread", 0, 100, "lin", 1, 75, "%")
  ctl("lspread", "Layer Spread", 0, 200, "lin", 1, 100, "%")
  ctl("variance", "Voice Variance", 0, 100, "lin", 1, 50, "%")
  for _, r in ipairs({{"motionrate", "Energy"}, {"pitchrate", "Pitch Change"}}) do
    ctl(r[1], r[2], 0.05, 8, "exp", 0, 1, "x")
    str(r[1], function(v) return v <= T.RATE_OFF and "OFF" or fmt("%.2f x", v) end)
  end
  ctl("reverse", "Reverse Chance", 0, 100, "lin", 1, 10, "%")
  ctl("rateslew", "Rate Slew", 0.005, 10, "exp", 0, 1.5, "s")
  ctl("panwidth", "Pan Width", 0, 100, "lin", 1, 90, "%")
  opt("panmode", "Pan Mode", {"drift", "orbit", "pitch"})
  ctl("ampfloor", "Level Floor", 0, 100, "lin", 1, 25, "%")
  flag("freeze_all", "Freeze All", Voices.freezes)
  local function prog() Prog.reset(true) Sync.vis() end
  opt("prog", "Progression", Prog.names, 1, prog)
  opt("prog_sync", "Prog Time Base", TB, 2, prog)
  num("prog_div", "Prog Every", 1, Sync.NDIV, Sync.DIV_4BAR, Sync.prfmt, Prog.retime)
  ctl("prog_time", "Prog Every", 1, 600, "exp", 0, 8, "s", Prog.retime)
  ctl("prog_chance", "Prog Chance", 0, 100, "lin", 1, 100, "%")
  str("prog_chance", function(v) return v >= 100 and "always" or whole(v) end)
  for k, d in ipairs({2, 7, 5, 6}) do opt("prog_c" .. k, "Prog Step " .. k, {"-", "I", "II", "III", "IV", "V", "VI", "VII"}, d, function() Prog.reset() end) end

  group("lfo", "LFO", 26)
  opt("vlfo", "Volume LFO", OFFON, 1, function(v)
    Sync.venable(v == 2)
    Shuffle.vol.step = Sync.von and 0.5 or 1
    T.retune = true
    vlfo()
    Sync.vis()
  end)
  opt("vlfo_shape", "Shape", Sync.SHAPES, 1, vlfo)
  ctl("vlfo_depth", "Depth", 0, 36, "lin", 0.5, 16, "dB", vlfo)
  ctl("vlfo_freq", "Free Cycle", 0.02, 10, "exp", 0, 0.2, "Hz", vlfo)
  opt("vlfo_sync", "Time Base", TB, 1, function() vlfo() Sync.vis() end)
  num("vlfo_div", "Division", 1, Sync.NDIV, Sync.DIV_BAR, Sync.vfmt, vlfo)
  opt("rlfo", "Region LFO", OFFON, 1, rlfo_vis)
  opt("rlfo_mode", "Mode", {"scan", "breathe", "orbit"}, 1, Sync.rset)
  opt("rlfo_shape", "Shape", Sync.SHAPES, 1, Sync.rset)
  ctl("rlfo_depth", "Depth", 0, 100, "lin", 1, 50, "%", Sync.rset)
  ctl("rlfo_spread", "Spread", 0, 100, "lin", 1, 50, "%", Sync.rset)
  ctl("rlfo_freq", "Free Cycle", 0.01, 4, "exp", 0, 0.05, "Hz", Sync.rset)
  opt("rlfo_sync", "Time Base", TB, 1, rlfo_vis)
  num("rlfo_div", "Division", 1, Sync.NDIV, 16, Sync.rfmt, Sync.rset)
  opt("plfo", "Pitch LFO", OFFON, 1, plfo_vis)
  opt("plfo_mode", "Mode", {"smooth", "scale"}, 1, plfo_vis)
  opt("plfo_shape", "Shape", Sync.SHAPES, 1, plfo)
  ctl("plfo_depth", "Depth", 0.01, 12, "exp", 0, 0.3, "st", plfo)
  str("plfo_depth", function(v) return v < 1 and fmt("%d ct", floor(v * 100 + 0.5)) or fmt("%.2f st", v) end)
  num("plfo_steps", "Steps", 1, 7, 2, nil, plfo)
  ctl("plfo_spread", "Spread", 0, 100, "lin", 1, 0, "%", plfo)
  ctl("plfo_freq", "Free Cycle", 0.02, 10, "exp", 0, 0.5, "Hz", plfo)
  opt("plfo_sync", "Time Base", TB, 1, plfo_vis)
  num("plfo_div", "Division", 1, Sync.NDIV, Sync.DIV_BAR, Sync.pfmt, plfo)
  tail("lfo", 2)

  group("tune", "TUNING", 15)
  for i, d in ipairs({{14, 0, 0}, {8, -12, 4}, {3, 24, -18}, {6, 12, -8}, {4, -24, 2}}) do
    ctl("weight" .. i, i .. ") weight", 0, 100, "lin", 1, d[1], "")
    ctl(T.MD[i], i .. ") tuning", -48, 48, "lin", 1, d[2], "st")
    ctl("vdb" .. i, i .. ") level", -48, 24, "lin", 0.5, d[3], "dB")
    for _, id in ipairs({"weight" .. i, T.MD[i], "vdb" .. i}) do HIDE[#HIDE + 1] = id end
  end

  local split = #params.params + 1
  local function series(other)
    return function(v)
      eng("rev_series", v * 0.01)
      params:set(other, v, true)
    end
  end
  local function series_text(v) return v <= 0 and "parallel" or v >= 100 and "series" or whole(v) end

  group("reverb", "REVERB", 15)
  opt("rev_kind", "Type", {"system", "dattorro", "bib", "cybercity", "galactic"}, 2, function() reverb() Sync.vis() T.store.settings() end)
  tap("reverb_mix", "Mix", -40, 18, -40, 0, "dB", reverb)
  str("reverb_mix", M.db)
  flag("rev_freeze", "Freeze", function(v)
    if v == 1 and (get("reverb_mix") <= -40 or get("rev_kind") == 1) then return params:set("rev_freeze", 0) end
    eng("rev_freeze", v)
  end)
  params:set_save("rev_freeze", false)
  ctl("rev_decay", "Decay", 0.3, 60, "exp", 0, 4, "s", function(v) eng("rev_decay", 10 ^ (-0.468 / v)) end)
  ctl("rev_damp", "Damping", 0, 100, "lin", 1, 40, "%", function(v) eng("rev_damp", math.exp(-2.356194 * (1 / 30) ^ (v * 0.01))) end)
  ctl("rev_pre", "Pre Delay", 0, 250, "lin", 1, 20, "ms", 0.001)
  pct("rev_mdepth", "Mod Depth", 30)
  ctl("rev_mrate", "Mod Rate", 0.05, 5, "exp", 0, 0.5, "Hz", true)
  ctl("rev_shim", "Shimmer", -100, 100, "lin", 1, 50, "%", 0.01, 0.005)
  pct("rev_pos", "Position", 100)
  pct("rev_size", "Size", 100)
  ctl("rev_series", "Delay > Reverb", 0, 100, "lin", 1, 25, "%", series("d_series"))
  str("rev_series", series_text)
  tail("reverb")

  group("delay", "DELAY", 16)
  pct("d_mix", "Mix", 0)
  ctl("d_time", "Time", 0.02, 5, "exp", 0, 0.5, "s", Sync.dly_refresh)
  opt("d_sync", "Time Base", TB, 1, function() Sync.dly_refresh() Sync.vis() end)
  num("d_div", "Division", 1, Sync.NDIV, Sync.DIV_QUART, Sync.dly_fmt, Sync.dly_refresh)
  local RATIO = {0.25, 1 / 3, 0.5, 2 / 3, 0.75, 1, 4 / 3, 1.5, 2, 3, 4}
  opt("d_ratio", "L/R Ratio", {"4:1", "3:1", "2:1", "3:2", "4:3", "1:1", "3:4", "2:3", "1:2", "1:3", "1:4"}, 6, function(x) eng("d_ratio", RATIO[x]) end)
  ctl("d_fb", "Feedback", 0, 120, "lin", 1, 40, "%", 0.01)
  ctl("d_lpf", "LPF", 20, 20000, "exp", 1, 7500, "Hz", true)
  ctl("d_hpf", "HPF", 20, 20000, "exp", 1, 200, "Hz", true)
  pct("d_wdepth", "Mod Depth", 25, 1e-4)
  ctl("d_wrate", "Mod Freq", 0, 20, "lin", 0.1, 2, "Hz", true)
  pct("d_stereo", "Ping-Pong", 20)
  pct("d_duck", "Ducking", 17)
  ctl("d_series", "Delay > Reverb", 0, 100, "lin", 1, 25, "%", series("rev_series"))
  str("d_series", series_text)
  tail("delay")

  group("halo", "HALO", 13)
  pct("halo_mix", "Mix", 0)
  ctl("halo_time", "Time", 0.05, 2, "exp", 0, 0.48, "s", Sync.halo_refresh)
  str("halo_time", Sync.ms)
  opt("halo_sync", "Time Base", TB, 1, function() Sync.halo_refresh() Sync.vis() end)
  num("halo_div", "Division", 1, Sync.NDIV, Sync.DIV_QUART, Sync.halo_fmt, Sync.halo_refresh)
  pct("halo_fb", "Feedback", 43)
  pct("halo_depth", "Depth", 46)
  ctl("halo_rate", "Rate", 0.1, 10, "exp", 0, 0.252, "Hz", true)
  pct("halo_sat", "Saturation", 64)
  ctl("halo_tone", "Tone", 1000, 8750, "exp", 1, 4350, "Hz", true)
  ctl("halo_lowcut", "Low Cut", 0, 300, "lin", 1, 40, "Hz", true)
  tail("halo")

  group("shimmer", "SHIMMER", 11)
  pct("sh_mix", "Mix", 0)
  switch("sh_mod", "Mix Mod")
  opt("sh_oct", "Pitch Shift", {"-2 oct", "-1 oct", "0", "+1 oct", "+2 oct"}, 4, function(x) eng("sh_oct", 2.0 ^ (x - 3)) end)
  pct("sh_pitchv", "Variance", 2)
  ctl("sh_lowpass", "LPF", 20, 20000, "lin", 1, 13000, "Hz", true)
  ctl("sh_hipass", "HPF", 20, 20000, "exp", 1, 1400, "Hz", true)
  ctl("sh_fbdelay", "Delay", 0.01, 0.5, "lin", 0.01, 0.2, "s", true)
  pct("sh_fb", "Feedback", 20)
  tail("shimmer")

  group("prism", "PRISM", 9)
  pct("prism_mix", "Mix", 0)
  pct("prism_tone", "Tone", 50)
  pct("prism_color", "Color", 50)
  pct("prism_crisp", "Crisp", 40)
  pct("prism_motion", "Motion", 30)
  ctl("prism_ring", "Ring", 0.05, 4, "exp", 0, 1, "s", true)
  tail("prism")

  group("drive", "DRIVE", 7)
  pct("dr_mix", "Mix", 0)
  pct("dr_drive", "Drive", 60)
  pct("dr_tone", "Tone", 65)
  pct("dr_style", "Style", 40)
  tail("drive")

  group("fuzz", "FUZZ", 9)
  pct("fz_mix", "Mix", 0)
  pct("fz_gain", "Gain", 60)
  pct("fz_bias", "Bias", 30)
  pct("fz_sub", "Sub Octave", 0)
  pct("fz_up", "Octave Up", 0)
  pct("fz_tone", "Tone", 50)
  tail("fuzz")

  group("tape", "TAPE", 23)
  opt("tape_mix", "Tape Sim", OFFON, 1, function(v) eng("tape_mix", v - 1) Sync.vis() end)
  ctl("tp_in", "Tape Input", -24, 12, "lin", 0.5, 4, "dB", function(v) eng("tp_in", 10 ^ (v / 20)) end)
  pct("tp_tilt", "Tape Tilt", 60)
  pct("tp_shape", "Tape Shape", 60)
  pct("tp_flut", "Tape Flutter", 60)
  pct("tp_speed", "Tape Flutter Speed", 40)
  pct("tp_bias", "Tape Bias", 57)
  pct("tp_bump", "Head Bump", 66)
  ctl("tp_freq", "Head Freq", 25, 200, "exp", 1, 60, "Hz", true)
  ctl("tp_out", "Tape Output", -24, 6, "lin", 0.5, -3, "dB", function(v) eng("tp_out", 10 ^ (v / 20)) end)
  pct("reel_mix", "Saturation", 0)
  pct("shaper_mix", "Shaper Drive", 0)
  local wobbly
  pct("wobble_mix", "Wobble", 0, function(v)
    eng("wobble_mix", v * 0.01)
    if v > 0 ~= wobbly then wobbly = v > 0 Sync.vis() end
  end)
  pct("wobble_amp", "Wow Depth", 20)
  ctl("wobble_rpm", "Wow Speed", 30, 90, "lin", 1, 33, "rpm", true)
  pct("flutter_amp", "Flutter Depth", 35)
  ctl("flutter_freq", "Flutter Speed", 3, 30, "lin", 0.01, 6, "Hz", true)
  ctl("flutter_var", "Flutter Var", 0.1, 10, "lin", 0.01, 2, "Hz", true)
  pct("genloss_mix", "More Tape", 0)
  switch("tape_pos", "Position", {"before reverb", "after reverb"})
  tail("tape")

  group("dimension", "STEREO", 7)
  ctl("m_width", "Width", 0, 200, "lin", 1, 100, "%", 0.01)
  switch("haas", "Haas Effect")
  switch("binaural", "Binaural Pan")
  tap("rspeed", "Rotation", 0, 1, 0, 1, "Hz", true)
  str("rspeed", function(v) return v <= 0 and "OFF" or fmt(v < 0.1 and "%.3f Hz" or "%.2f Hz", v) end)
  tail("dimension")

  group("chorus", "CHORUS", 7)
  pct("dimension_mix", "Dimension", 0)
  pct("stchorus_mix", "Stereo Chorus", 0)
  local vibing
  pct("vibe_mix", "Vibe", 0, function(v)
    eng("vibe_mix", v * 0.01)
    if v > 0 ~= vibing then vibing = v > 0 Sync.vis() end
  end)
  pct("vibe_drift", "Vibe Drift", 50)
  tail("chorus")

  local POS = {"before effects", "after effects"}
  group("eq", "EQ", 8)
  for _, b in ipairs({{"eq_low", "Bass"}, {"eq_mid", "Mid"}, {"eq_high", "Treble"}}) do ctl(b[1], b[2], -40, 40, "lin", 0.5, 0, "dB", true, 0.00625) end
  ctl("tilt", "Tilt", -1, 1, "lin", 0.01, 0, "", 12)
  switch("tilt_pos", "Tilt Position", POS)
  tail("eq")

  group("tone", "FILTER", 7)
  ctl("cutoff", "LPF", 20, 20000, "exp", 1, 20000, "Hz")
  ctl("res", "Resonance", 0, 100, "lin", 1, 20, "%")
  ctl("vhpf", "HPF", 20, 800, "exp", 1, 20, "hz")
  opt("filter_pos", "Position", POS, 1, function(v)
    T.late, T.retune = v == 2, true
    eng("filter_pos", v - 1)
    Voices.push_all()
  end)
  tail("tone")

  group("bitcrush", "BITCRUSH", 7)
  pct("bc_mix", "Mix", 0)
  switch("bc_mod", "Mix Mod")
  tap("bc_rate", "Rate", 1, 48000, 4500, 3, "Hz", true)
  tap("bc_bits", "Bits", 1, 24, 14, 1, "", true)
  tail("bitcrush")

  group("wavefold", "WAVEFOLD", 6)
  pct("wf_mix", "Mix", 0)
  pct("wf_drive", "Drive", 75)
  pct("wf_sym", "Symmetry", 0)
  tail("wavefold")

  group("reso", "RESONATE", 8)
  pct("reso_mix", "Mix", 0, function(v) eng("reso_mix", v * 0.01) Prog.reso() end)
  switch("reso_type", "Type", {"sines", "strings"})
  ctl("reso_decay", "Decay", 0.01, 5, "exp", 0, 2, "s", true)
  num("reso_root", "Root", 24, 128, 28, function() return MusicUtil.note_num_to_name(floor(Prog.root()), true) end, Prog.reso)
  opt("reso_voicing", "Voicing", {"5th+oct", "fifths", "major", "minor", "maj7", "min7", "harmonic", "octaves", "scale"}, 9, Prog.reso)
  tail("reso")

  group("ringmod", "RINGMOD", 6)
  pct("ringmod_mix", "Mix", 0)
  ctl("ringmod_rate", "Freq", 0.1, 4000, "exp", 0, 800, "Hz", true)
  pct("ringmod_sweep", "Sweep", 30)
  tail("ringmod")

  group("spiral", "SPIRAL", 11)
  pct("spiral_mix", "Mix", 0)
  local DIV = {0.125, 1 / 6, 0.25, 1 / 3, 0.5, 0.75, 1, 1.5}
  opt("spiral_div", "Division", {"1/32", "1/16T", "1/16", "1/8T", "1/8", "1/8.", "1/4", "1/4."}, 5, function(v) eng("spiral_bpm", clock.get_tempo()) eng("spiral_div", DIV[v]) end)
  pct("spiral_feedback", "Feedback", 50)
  ctl("spiral_rise", "Rise", -100, 100, "lin", 1, -67, "%", Prog.send_spiral)
  str("spiral_rise", function() return Prog.spiral()[2] end)
  pct("spiral_glide", "Glide", 50)
  pct("spiral_span", "Span", 50)
  pct("spiral_tone", "Tone", 50)
  pct("spiral_spin", "Spin", 40)
  clock.tempo_change_handler = function(bpm) eng("spiral_bpm", bpm) end
  tail("spiral")

  group("sub", "OCTAVER", 6)
  pct("super_mix", "Up", 0)
  pct("sub_mix", "Down", 0)
  pct("sub_detune", "Detune", 65)
  tail("sub")

  group("bass", "SUB BASS", 10)
  pct("bass_mix", "Mix", 0)
  switch("bass_note", "Note", {"follow", "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"})
  ctl("bass_range", "Range", 25, 60, "lin", 1, 34, "Hz", true)
  str("bass_range", function(v) return fmt("%d-%d Hz", floor(v + 0.5), floor(v * 2 + 0.5)) end)
  pct("bass_punch", "Punch", 40)
  pct("bass_growl", "Growl", 40)
  pct("bass_length", "Length", 30)
  pct("bass_glide", "Glide", 25)
  tail("bass")

  group("ott", "MULTIBAND", 4)
  pct("ott_mix", "Comp", 0)
  tail("ott")

  group("max", "MAXIMIZER", 5)
  pct("max_high", "Process", 0)
  pct("max_low", "Lo Contour", 0)
  tail("max")

  group("ws", "WAVESETS", 12)
  pct("ws_mix", "Mix", 0)
  pct("ws_size", "Size", 45)
  num("ws_repeat", "Repeat", 1, 16, 6, nil, true)
  pct("ws_shuffle", "Shuffle", 30)
  pct("ws_flip", "Flip", 25)
  pct("ws_pitch", "Pitch", 35)
  pct("ws_skip", "Skip", 0)
  pct("ws_melt", "Melt", 30)
  pct("ws_grit", "Grit", 20)
  tail("ws")

  group("spec", "SPECTRAL", 8)
  pct("spec_mix", "Mix", 0, function(v)
    eng("spec_mix", v * 0.01)
    if v <= 0 and get("spec_freeze") == 1 then params:set("spec_freeze", 0) end
  end)
  pct("spec_blur", "Blur", 50)
  pct("spec_thin", "Thin", 40)
  pct("spec_scatter", "Scatter", 30)
  flag("spec_freeze", "Freeze", function(v)
    if v == 1 and get("spec_mix") <= 0 then return params:set("spec_freeze", 0) end
    eng("spec_freeze", v)
  end)
  params:set_save("spec_freeze", false)
  tail("spec")

  group("remap", "REMAP", 6)
  pct("remap_mix", "Mix", 0)
  ctl("remap_stretch", "Stretch", -200, 200, "lin", 1, -100, "%", 0.01)
  str("remap_stretch", function(v) return ({[-100] = "mirror", [0] = "one note", [100] = "normal"})[floor(v + 0.5)] or fmt("%d %%", floor(v + 0.5)) end)
  ctl("remap_center", "Center", 36, 84, "lin", 0.5, 62, "", true)
  str("remap_center", function(v)
    local note, a = MusicUtil.note_num_to_name, floor(v + 0.25)
    return v - a < 0.25 and note(a, true) or note(a, true) .. "/" .. note(a + 1, true)
  end)
  tail("remap")

  group("glitch", "GLITCH", 12)
  pct("gl_ratio", "Glitch", 0, function(v) eng("gl_ratio", (v * 0.01) ^ 2) end)
  pct("gl_mix", "Mix", 100)
  ctl("gl_min", "Min Length", 10, 500, "lin", 1, 75, "ms", 0.001)
  ctl("gl_max", "Max Length", 20, 500, "lin", 1, 200, "ms", 0.001)
  num("gl_stutters", "Max Stutters", 2, 20, 5, nil, true)
  pct("gl_rev", "Reverse Chance", 0)
  pct("gl_pitch", "Pitch Chance", 0)
  ctl("gl_gate", "Gate", 5, 100, "lin", 1, 100, "%", 0.01)
  pct("gl_decay", "Decay", 0)
  tail("glitch")
  Menu.close(split)
  for _, id in ipairs({"d_mix", "halo_mix", "prism_mix", "ws_mix", "spec_mix", "remap_mix", "sh_mix", "dr_mix", "fz_mix", "reel_mix", "shaper_mix", "wobble_mix", "genloss_mix", "dimension_mix", "stchorus_mix", "vibe_mix", "bc_mix", "wf_mix", "reso_mix", "ringmod_mix", "spiral_mix", "sub_mix", "super_mix", "bass_mix", "ott_mix", "max_high", "max_low", "gl_ratio", "gl_mix"}) do
    local p = params:lookup_param(id)
    local s = p.string
    p.string = function(q) return q:get() <= 0 and "OFF" or s(q) end
  end

  group("bounds", "PER VOICE", NV * 4)
  for i = 1, NV do
    local p = PID[i]
    local function trim() Voices.trim(i) end
    ctl(p.bstart, i .. " start", 0, 100, "lin", 0, 0, "%", trim)
    ctl(p.bwidth, i .. " width", 0, 100, "lin", 0, 100, "%", trim)
    ctl(p.vol, i .. " volume", Shuffle.VOL_MIN_DB, Shuffle.VOL_MAX_DB, "lin", 0.5, T.VOL_DEF, "dB", retune)
    num(p.tune, i .. " pitch", Shuffle.PITCH_LO, Shuffle.PITCH_HI, 0, nil, retune)
    for k, id in pairs({volp = p.vol, tunep = p.tune, startp = p.bstart, widthp = p.bwidth}) do p[k] = params:lookup_param(id) end
  end

  group("morph", "MORPH", 12)
  ctl("morph", "Morph", 0, 100, "lin", 0.5, 0, "%", function(v)
    if not Sync.driving and Sync.mo_on() then params:set("morph_auto", 1) end
    Morph.set(v * 0.01, Sync.driving)
    T.dirty = true
  end)
  for k, l in ipairs({"A", "B"}) do trig("do_store_" .. l:lower(), "Store " .. l, function() params:set("morph_auto", 1) Morph.store(k) T.dirty = true end) end
  trig("do_store_clear", "Clear Morph", function() Morph.clear() T.dirty = true end)
  opt("morph_auto", "LFO", OFFON, 1, function(v)
    if v == 2 and get("morph_depth") <= 0 then params:set("morph_depth", 100) end
    if v == 1 then Morph.set(Morph.pos) end
    Sync.vis()
    T.dirty = true
  end)
  ctl("morph_depth", "Depth", 0, 100, "lin", 1, 100, "%")
  opt("morph_shape", "Shape", Sync.SHAPES, 2)
  opt("morph_sync", "Time Base", TB, 2, Sync.vis)
  num("morph_div", "Division", 1, Sync.NDIV, Sync.DIV_4BAR, Sync.mo_fmt)
  ctl("morph_rate", "Free Cycle", 0.25, 600, "exp", 0, 20, "s")
  ctl("morph_slew", "Smoothing", 0, 8, "lin", 0.01, 0.1, "s")
  num("morph_seed", "Motion Seed", 1, 9999, 1)

  group("bounce", "RECORD", 22)
  local input = Live.input
  local function mon(v) return v <= FLOOR and "OFF" or fmt("%.1f dB", v) end
  params:add_separator("Record Input")
  ctl("rec_gain", "Gain", -24, 24, "lin", 0.5, 0, "dB", input)
  ctl("rec_max", "Max Time", 2, 60, "lin", 1, 30, "s")
  opt("rec_norm", "Normalize", NORM, 2, input)
  opt("rec_src", "Source", {"stereo", "mono sum", "left", "right"}, 2, input)
  ctl("rec_mon", "Monitor", FLOOR, 12, "lin", 0.5, 0, "dB")
  str("rec_mon", mon)
  trig("do_clean_in", "Clean Input Recordings!", function() Rec.clean("in_", "recs") end)
  params:add_separator("Live Input")
  opt("rec_mode", "Hold K2/K3", {"record once", "go live"}, 1)
  opt("rec_lsrc", "Live Source", {"input", "resample"}, 1, input)
  ctl("rec_llen", "Live Length", 2, 30, "lin", 0.5, 8, "s")
  ctl("rec_lpre", "Live Overdub", 0, 95, "lin", 1, 0, "%", input)
  ctl("rec_lmon", "Live Monitor", FLOOR, 12, "lin", 0.5, FLOOR, "dB", input)
  str("rec_lmon", mon)
  trig("do_live_save", "Save Live!", Live.save)
  params:add_separator("Record Loop")
  ctl("bounce_len", "Loop Length", 1, 60, "lin", 0.5, 8, "s")
  ctl("bounce_xf", "Crossfade", 0.1, 5, "lin", 0.1, 1, "s")
  opt("rec_lnorm", "Normalize", NORM, 2)
  for _, b in ipairs({{"", "RECORD LOOP!"}, {"_a", "BOUNCE to Active", "active"}, {"_n", "BOUNCE to New", "new"}}) do trig("do_bounce" .. b[1], b[2], function() Rec.bounce(b[3]) T.close_menu() end) end
  trig("do_clean_loop", "Clean Loops!", function() Rec.clean("grains_", "loops") end)

  group("hold", "FREEZE / LOCK", NV * 2)
  for i = 1, NV do
    flag("freeze" .. i, i .. " freeze", Voices.freezes)
    flag("lock_v" .. i, i .. " lock", function(v)
      if v ~= 1 then V[i].pin = nil end
      Voices.locks()
      params:set("density", clamp(floor(T.frac * T.dens.max + 0.5), 0, T.dens.max), true)
      T.redeal = true
    end)
  end

  group("src", "SOURCE", NV + 8)
  trig("do_clear", "Unload All", function() Undo.mark() Source.clear_all() end)
  trig("do_reload", "Load Random", Source.reload)
  for n = 1, NV do trig("do_load" .. n, "Load " .. n .. " Random", function() Undo.mark() Source.load_n(n) end) end
  params:add_text("source", "Folder", AUDIO)
  trig("do_folder", "Folder", function() Source.browse() end)
  local fold = params:lookup_param("do_folder")
  act("source", function(v) Source.forget() fold.name = rjust("Folder", short(v, true, 16)) end)
  trig("do_rescan", "Re-scan Folder", function() Source.forget() Source.scan() end)
  ctl("chunk", "Slice Length", 0.1, 300, "exp", 0, 15, "s")
  str("chunk", Source.length)
  opt("src_norm", "Normalize", OFFON, 2, function(v) G.src_norm, T.retune = v, true end)
  trig("do_reslice", "Re-slice", function() Undo.mark() Source.reslice() end)

  local MASTER = {res = function(v) eng("f_res", (100 - v) * 0.007) end, vhpf = function(v) eng("f_hpf", v) end}
  for _, p in ipairs(Voices.VP) do
    local id, also = p[2], MASTER[p[2]]
    act(id, function(v)
      if not T.dicing then Voices.release(id) end
      if also then also(v) end
      Voices.push(p)
    end)
  end
  local ALSO = {tuning = Prog.reso, scale = Prog.rekey, cutoff = function(v) eng("f_cut", v) end}
  for _, id in ipairs({"lspread", table.unpack(Voices.SCALARS)}) do
    local also = ALSO[id]
    G[id] = get(id)
    act(id, function(v)
      G[id], T.retune = v, true
      if not T.dicing then Voices.release(id) end
      if also then also(v) end
    end)
  end
  group("gen", "RANDOMIZE", 14)
  trig("do_dice", "RaNd0m1ze!", function() Undo.mark() Roll.dice() end)
  trig("do_reseed", "Reseed Voices", function() Undo.mark() Roll.soft() end)
  trig("do_undo", "UNDO", M.undo)
  trig("do_redo", "REDO", M.redo)
  ctl("roll_amt", "Roll Amount", 1, 100, "lin", 1, 100, "%", function(v) Roll.amt = v * 0.01 end)
  str("roll_amt", function(v) return v >= 100 and "full" or whole(v) end)
  tap("roll_time", "Roll Time", 0, 120, 0, 4, "s", function(v) Roll.dur = v < 0.05 and 0 or v end)
  str("roll_time", function(v) return v < 0.05 and "instant" or v < 60 and fmt("%.1f s", v) or fmt("%d:%02d", floor(v / 60), floor(v % 60)) end)
  num("lseed", "layer order", 1, 9999, 1, nil, function() T.redeal, T.dirty = true, true end)
  params:add_separator("grains_sep_gen", " ")
  for _, k in ipairs({"tune", "motion", "space", "shape", "voice"}) do opt("lock_" .. k, k, {"roll", "hold"}) end
  opt("lock_fx", "effects", {"roll", "hold"})

  local last = #params.params

  group("other", "OTHER", 3)
  switch("limiter", "Output Limiter", nil, 2)
  trig("do_update", "Check for Updates", function() T.close_menu() T.installer.check(true) end)
  opt("auto_update", "Auto Update Check", OFFON, 1)
  params:set_save("limiter", false)
  params:set_save("auto_update", false)
  for _, id in ipairs(HIDE) do params:hide(id) end
  return first, last
end

function M.undo() T.say(Undo.undo() and "undo" or "nothing to undo") end
function M.redo() T.say(Undo.redo() and "redo" or "nothing to redo") end

return M

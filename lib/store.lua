local T = grains
local Undo, Morph, Voices, Source, Roll = T.undo, T.morph, T.voices, T.source, T.roll
local V, NV = T.V, T.NV
local floor, min = math.floor, math.min
local M = {}
local EXT = ".gstate"

local function get()
  local ord, vs = Voices.get_order(), {}
  for i = 1, NV do
    local v, sd, o = V[i], {}, V[i].ovr and {}
    for _, f in ipairs(T.SEEDS) do sd[f] = v.seedT[f] end
    if o then for id, x in pairs(v.ovr) do o[id] = x end end
    vs[i] = {f = v.file, at = v.at, len = v.len, sd = sd, p = v.pit:dump(), o = o, pin = v.lck and v.pin or nil, r = v.frz and {v.rlo, v.rhi, v.vd} or nil}
  end
  return {v = vs, ord = ord, dens = floor(T.dens:get()), m = Morph.save(), eq = 2}
end

local function set(t)
  Voices.restore(t.v)
  Voices.set_order(t.ord)
  local d = min(t.dens, T.dens.max)
  params:set("density", d, true)
  T.frac = T.dens.max > 0 and d / T.dens.max or 0
  if t.eq ~= 2 then
    for _, s in pairs({t.m.a, t.m.b, t.m.c}) do
      for _, id in ipairs({"eq_low", "eq_mid", "eq_high"}) do if s[id] then s[id] = s[id] * 0.5 + 0.25 end end
    end
    t.eq = 2
  end
  Morph.load(t.m)
  params:set("morph", Morph.pos * 100, true)
  Voices.push_all()
  T.sglide, T.glide, T.redeal, T.retune, T.dirty = 0, T.GLIDE_N, true, true, true
end

local function ser(x, o)
  local t = type(x)
  if t == "table" then
    o[#o + 1] = "{"
    for k = 1, #x do ser(x[k], o) o[#o + 1] = "," end
    for k, y in pairs(x) do
      if type(k) == "string" then o[#o + 1] = string.format("[%q]=", k) ser(y, o) o[#o + 1] = "," end
    end
    o[#o + 1] = "}"
  elseif t == "number" then
    o[#o + 1] = x ~= x and "0" or x == math.huge and "1e999" or x == -math.huge and "-1e999" or string.format("%.17g", x)
  else
    o[#o + 1] = t == "string" and string.format("%q", x) or tostring(x)
  end
end

local function write(path, t)
  local f, o = io.open(path, "w"), {"return "}
  if not f then return end
  ser(t, o)
  f:write(table.concat(o))
  f:close()
end

local function read(path)
  local ok, t = pcall(loadfile(path, "t", {}))
  return ok and type(t) == "table" and t or nil
end

local function save_preset(fn)
  local t = get()
  for _, s in ipairs(t.v) do if s.f == T.KEPT then s.f = nil end end
  t.sel, t.mo = T.sel, T.morphing
  write(fn .. EXT, t)
end

local FILL = {prog = 1, prog_sync = 2, prog_div = 18, prog_time = 8, prog_c1 = 2, prog_c2 = 7, prog_c3 = 5, prog_c4 = 6, prog_chance = 100, rec_lsrc = 1, super_mix = 0, prism_tone = 50, prism_color = 50, prism_crisp = 40, prism_motion = 30,
  ws_mix = 0, ws_size = 45, ws_repeat = 6, ws_shuffle = 30, ws_flip = 25, ws_pitch = 35, ws_skip = 0, ws_melt = 30, ws_grit = 20, spec_mix = 0, spec_blur = 50, spec_thin = 40, spec_scatter = 30, remap_mix = 0, remap_stretch = -100, remap_center = 62, max_high = 0, max_low = 0,
  bass_mix = 0, bass_note = 1, bass_range = 34, bass_punch = 40, bass_growl = 40, bass_length = 30, bass_glide = 25,
  dr_mix = 0, dr_drive = 60, dr_tone = 65, dr_style = 40, fz_mix = 0, fz_gain = 60, fz_bias = 30, fz_sub = 0, fz_up = 0, fz_tone = 50, spiral_spin = 40,
  rev_pos = 100, rev_size = 100, tp_in = 8, tp_tilt = 60, tp_shape = 60, tp_flut = 60, tp_speed = 40, tp_bias = 57, tp_bump = 66, tp_freq = 60, tp_out = -4, filter_pos = 1, tilt_pos = 1, tape_pos = 1, reso_type = 1, panmode = 1}
local KIND = {2, 1, 3}
local STICKY = {"lock_tune", "lock_motion", "lock_space", "lock_shape", "lock_voice", "lock_fx", "roll_amt", "roll_time"}
local LOCKS, kept, held = {}, nil, {}

local function load_preset(fn)
  Undo.clear()
  Roll.cancel()
  for _, id in ipairs(STICKY) do params:set(id, kept[id]) end
  for _, id in ipairs(LOCKS) do params:set(id, held[id]) end
  local f = io.open(fn, "r")
  if f then
    local s = f:read("a")
    f:close()
    for id, d in pairs(FILL) do if not s:find('"' .. id .. '"', 1, true) then params:set(id, d) end end
    local o = not s:find('"rev_kind"', 1, true) and s:match('"rev_type":%s*(%d+)')
    if o then params:set("rev_kind", KIND[tonumber(o)] or 2) end
    if s:find('"panspeed"', 1, true) then params:set("panmode", ({1, 2, 1, 3})[tonumber(s:match('"panmode":%s*(%d)'))] or 1) end
  end
  local t = read(fn .. EXT)
  if not t then return end
  Source.restore(t.v)
  set(t)
  T.sel, T.morphing = T.n < 1 and 0 or T.clamp(t.sel, 1, T.n), t.mo
end

local ids = {}
local SKIP = {source = true, src_norm = true, rev_freeze = true, spec_freeze = true, morph = true, density = true, rev_kind = true, d_series = true, binaural = true}

local function capture()
  local t = get()
  t.x = {}
  for k, id in ipairs(ids) do t.x[k] = params:get(id) end
  return t
end

local function restore(t)
  Roll.cancel()
  Morph.hold(function()
    for k, id in ipairs(ids) do if params:get(id) ~= t.x[k] then params:set(id, t.x[k]) end end
  end)
  Source.restore(t.v)
  set(t)
end

local PATH = norns.state.data .. "settings"
local KEEP = {"auto_update", "limiter", "rec_gain", "rec_max", "rec_norm", "rec_src", "rec_mon", "bounce_len", "bounce_xf", "rec_lnorm", "rec_mode", "rec_llen", "rec_lpre", "rec_lmon", "rec_lsrc", "source", "chunk", "src_norm", "rev_kind", "binaural"}

function M.settings()
  if not kept then return end
  local t, diff = {}, false
  for _, id in ipairs(KEEP) do
    t[id] = params:get(id)
    diff = diff or t[id] ~= kept[id]
  end
  if diff then write(PATH, t) kept = t end
  for _, id in ipairs(LOCKS) do held[id] = params:get(id) end
end

function M.init(first, last)
  local t = read(PATH) or {}
  for _, p in ipairs(params.params) do if p.id and p.id:find("^lockfx_") then LOCKS[#LOCKS + 1] = p.id params:set_save(p.id, false) end end
  for _, id in ipairs(STICKY) do KEEP[#KEEP + 1] = id params:set_save(id, false) end
  if t.rev_kind == nil and t.rev_type then t.rev_kind = KIND[t.rev_type] end
  for _, id in ipairs(KEEP) do if t[id] then params:set(id, t[id]) end end
  kept = t
  M.settings()
  local P = params
  for k = first, last do
    local p = P.params[k]
    local id = p.id
    if id and p.t ~= P.tSEPARATOR and p.t ~= P.tGROUP and p.t ~= P.tTRIGGER and p.t ~= P.tTEXT and not SKIP[id]
      and not id:find("^%dfile$") and not id:find("^do_") and not id:find("^rec_") and not id:find("^bounce_") and not id:find("^lockfx_") and not id:find("^roll_") and not id:find("^lock_%a%a") then
      ids[#ids + 1] = id
    end
  end
  Undo.init{capture = capture, restore = restore, depth = 10, hold = 0.7}
  P.action_write, P.action_read = save_preset, load_preset
  P.action_delete = function(fn) os.remove(fn .. EXT) end
end

return M
